#!/bin/bash
set -euo pipefail

NOBLE_RISCV64_ONLY=0
for arg in "$@"; do
    case "$arg" in
        --noble-riscv64-only)
            NOBLE_RISCV64_ONLY=1
            ;;
        *)
            echo "Usage: $0 [--noble-riscv64-only]" >&2
            exit 1
            ;;
    esac
done

if [ "$NOBLE_RISCV64_ONLY" -eq 0 ]; then
    sudo apt install \
        gcc gcc-multilib g++ make unzip wget zstd patch xz-utils bubblewrap python3 \
        gcc-arm-linux-gnueabi g++-arm-linux-gnueabi binutils-arm-linux-gnueabi \
        gcc-arm-linux-gnueabihf g++-arm-linux-gnueabihf binutils-arm-linux-gnueabihf \
        qemu-user
fi

readonly KOX_DIR="${KOX_DIR:-$HOME/x-tools}"
readonly KOX_RELEASE="2026.08"
readonly KOX_BASE_URL="https://github.com/koreader/koxtoolchain/releases/download/${KOX_RELEASE}"

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

install_koxtoolchain() {
    local name="$1"
    local tuple="$2"
    local expected_sha256="$3"

    if [ -x "$KOX_DIR/$tuple/bin/$tuple-gcc" ]; then
        echo "koxtoolchain $name ($tuple) already installed in $KOX_DIR/$tuple"
        return 0
    fi

    echo "Installing koxtoolchain $KOX_RELEASE: $name ($tuple) into $KOX_DIR..."
    local archive="$TMP_DIR/${name}.tar.zst"
    wget "${KOX_BASE_URL}/${name}.tar.zst" -O "$archive"
    echo "${expected_sha256}  ${archive}" | sha256sum -c -
    mkdir -p "$KOX_DIR"
    tar --zstd --strip-components=1 -xf "$archive" -C "$KOX_DIR"
    rm -f "$archive"
}

if [ "$NOBLE_RISCV64_ONLY" -eq 0 ]; then
    install_koxtoolchain kindle    arm-kindle-linux-gnueabi    4aa5751f5e29268d91999d4754d14ce0d6db5510e46b26bd7b2a8ce25fe09ad8
    install_koxtoolchain kindlepw2 arm-kindlepw2-linux-gnueabi 84bc8b4143796ba0c9e6306aefc596ca2e2685cf9174a285bb14f36425de8104
    install_koxtoolchain kobo      arm-kobo-linux-gnueabihf    326dd2a2a5ca371073c4ebc783d578f93f4122d83c46b84ec85b9e3ed5ff2305
fi

# Extract a release-pocket Ubuntu rootfs using SHA-256-verified Packages.gz + dpkg-deb.
# pkg_sources_csv is a comma-separated list of "<pkg_index_rel>@<expected_sha256>".
fetch_ubuntu_rootfs() {
    local label="$1"
    local stage="$2"
    local mirror="$3"
    local pkg_sources_csv="$4"
    local roots_csv="$5"
    local symlinks_csv="$6"
    local create_sandbox_dirs="${7:-1}"

    rm -rf "$stage"
    python3 - "$label" "$stage" "$mirror" "$pkg_sources_csv" "$roots_csv" "$symlinks_csv" "$create_sandbox_dirs" <<'PYEOF'
import concurrent.futures, gzip, hashlib, os, re, shutil, subprocess, sys, tempfile, urllib.request

label, rootfs, mirror, pkg_sources_csv, roots_csv, symlinks_csv, create_sandbox_dirs = sys.argv[1:8]

def download_bytes(url, dest_path=None):
    last_err = None
    for _ in range(3):
        try:
            req = urllib.request.Request(url, headers={"User-Agent": "koreader-native-set-env/1"})
            with urllib.request.urlopen(req, timeout=60) as resp:
                if dest_path is None:
                    return resp.read()
                with open(dest_path, "wb") as out:
                    shutil.copyfileobj(resp, out)
                return None
        except Exception as exc:
            last_err = exc
    raise last_err

with tempfile.TemporaryDirectory(prefix="ubuntu_debs_") as deb_dir:
    pkgs = {}
    for entry in (e for e in pkg_sources_csv.split(",") if e):
        pkg_index_rel, expected_pkg_sha = entry.split("@", 1)
        pkg_url = f"{mirror}/{pkg_index_rel}"
        raw_gz = download_bytes(pkg_url)
        actual_pkg_sha = hashlib.sha256(raw_gz).hexdigest()
        if actual_pkg_sha != expected_pkg_sha:
            raise RuntimeError(
                f"{label} {pkg_index_rel} Packages.gz SHA-256 mismatch: {actual_pkg_sha} != {expected_pkg_sha}"
            )
        data = gzip.decompress(raw_gz).decode("utf-8", errors="replace")

        for block in data.split("\n\n"):
            name = fn = sha = None
            deps = []
            for line in block.splitlines():
                if line.startswith("Package: "):
                    name = line[9:].strip()
                elif line.startswith("Filename: "):
                    fn = line[10:].strip()
                elif line.startswith("SHA256: "):
                    sha = line[8:].strip()
                elif line.startswith("Depends: "):
                    deps.append(line[9:].strip())
                elif line.startswith("Pre-Depends: "):
                    deps.append(line[13:].strip())
            if name and fn and sha and name not in pkgs:
                pkgs[name] = (fn, sha, ", ".join(deps))

    roots = [r for r in roots_csv.split(",") if r]
    resolved = set()

    def resolve(pkg):
        if pkg in resolved or pkg not in pkgs:
            return
        resolved.add(pkg)
        for dep in pkgs[pkg][2].split(","):
            first = dep.strip().split("|")[0].strip()
            m = re.match(r"^([a-zA-Z0-9.+_-]+)", first)
            if m:
                resolve(m.group(1))

    for r in roots:
        resolve(r)

    missing = [r for r in roots if r not in pkgs]
    if missing:
        raise RuntimeError(f"{label} missing root packages in Packages.gz: {missing}")

    os.makedirs(rootfs, exist_ok=True)
    ordered = sorted(resolved)
    print(f"Downloading and verifying {len(ordered)} {label} packages...", flush=True)

    def fetch_and_verify(pkg):
        rel, expected_sha, _ = pkgs[pkg]
        deb_path = os.path.join(deb_dir, os.path.basename(rel))
        download_bytes(f"{mirror}/{rel}", deb_path)
        with open(deb_path, "rb") as f:
            actual_sha = hashlib.sha256(f.read()).hexdigest()
        if actual_sha != expected_sha:
            raise RuntimeError(f"SHA-256 mismatch for {pkg}: {actual_sha} != {expected_sha}")
        return deb_path

    with concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:
        deb_paths = list(pool.map(fetch_and_verify, ordered))

    for deb_path in deb_paths:
        subprocess.check_call(["dpkg-deb", "-x", deb_path, rootfs])

    # Ubuntu 24.04 (noble) packages ship binaries/libs under /usr/{bin,lib,lib64}; add top-level
    # usrmerge links if a directory was not created directly by the extracted packages.
    for top, usr_rel in (("bin", "usr/bin"), ("lib", "usr/lib"), ("lib64", "usr/lib64"), ("sbin", "usr/sbin")):
        top_path = os.path.join(rootfs, top)
        if os.path.isdir(os.path.join(rootfs, usr_rel)) and not os.path.lexists(top_path):
            os.symlink(usr_rel, top_path)

    if create_sandbox_dirs == "1":
        for d in ("bin", "usr/bin", "dev", "proc", "tmp", "work"):
            os.makedirs(os.path.join(rootfs, d), exist_ok=True)
    for pair in (p for p in symlinks_csv.split(",") if p):
        dst, src = pair.split("=", 1)
        full = os.path.join(rootfs, dst)
        if not os.path.lexists(full):
            os.symlink(src, full)
PYEOF
}

# Ubuntu 22.04 (jammy) release-pocket rootfs for glibc 2.35 / GCC 11.2.0 Linux C++ builds.
# After Ubuntu 22.04 EOL, set JAMMY_MIRROR=http://old-releases.ubuntu.com/ubuntu.
readonly JAMMY_ROOTFS_DIR="${JAMMY_ROOTFS_DIR:-$HOME/.cache/koreader-native/jammy-rootfs}"
readonly JAMMY_MIRROR="${JAMMY_MIRROR:-http://archive.ubuntu.com/ubuntu}"
readonly JAMMY_PACKAGES_SHA256="712ee19b50fa5a5963b82b8dd00438f59ef1f088db8e3e042f4306d2b7c89c69"

install_jammy_rootfs() {
    if [ -x "$JAMMY_ROOTFS_DIR/usr/bin/g++" ]; then
        echo "Ubuntu 22.04 jammy rootfs already installed in $JAMMY_ROOTFS_DIR"
        return 0
    fi

    echo "Installing Ubuntu 22.04 jammy release-pocket rootfs into $JAMMY_ROOTFS_DIR..."
    local stage="$TMP_DIR/jammy-rootfs"
    fetch_ubuntu_rootfs \
        "jammy release" \
        "$stage" \
        "$JAMMY_MIRROR" \
        "dists/jammy/main/binary-amd64/Packages.gz@${JAMMY_PACKAGES_SHA256}" \
        "gcc-11,g++-11,binutils,libc6-dev,libstdc++-11-dev,make,bash,dash,coreutils,grep,sed,libtinfo6" \
        "usr/bin/gcc=gcc-11,usr/bin/g++=g++-11,usr/bin/cc=gcc-11,usr/bin/c++=g++-11,usr/bin/x86_64-linux-gnu-gcc=gcc-11,usr/bin/x86_64-linux-gnu-g++=g++-11,bin/sh=dash"

    local gcc_ver
    gcc_ver="$(bwrap --ro-bind "$stage" / --dev /dev --proc /proc --tmpfs /tmp \
        --unshare-pid --die-with-parent --setenv PATH /usr/bin:/bin \
        /bin/bash -c 'mkdir --version >/dev/null && basename --version >/dev/null && nproc >/dev/null && strip --version >/dev/null && g++ --version >/dev/null && gcc --version | head -n 1')"
    if [[ "$gcc_ver" != *"Ubuntu 11.2.0-19ubuntu1"* ]]; then
        echo "Error: Unexpected gcc version in jammy rootfs: $gcc_ver" >&2
        exit 1
    fi
    echo "Verified jammy rootfs compiler: $gcc_ver"

    mkdir -p "$(dirname "$JAMMY_ROOTFS_DIR")"
    rm -rf "$JAMMY_ROOTFS_DIR"
    mv "$stage" "$JAMMY_ROOTFS_DIR"
}

# Ubuntu 24.04 (noble) release-pocket riscv64 cross-toolchain and runtime sysroot (glibc 2.39 / GCC 13.2.0).
readonly NOBLE_RISCV64_TOOLCHAIN_DIR="${NOBLE_RISCV64_TOOLCHAIN_DIR:-$HOME/.cache/koreader-native/noble-riscv64-toolchain}"
readonly NOBLE_MIRROR="${NOBLE_MIRROR:-http://archive.ubuntu.com/ubuntu}"
readonly NOBLE_AMD64_PACKAGES_SHA256="e0d7e4cbb09d2aa7f9e104a1488817417bc9d85f3e5d9a21156a52ec641ae531"
readonly NOBLE_AMD64_UNIVERSE_PACKAGES_SHA256="ce57756edcce0a5f7993ceb89057e1510148e04e3b85a066d780e4bc00485c8a"

readonly NOBLE_RISCV64_SYSROOT_DIR="${NOBLE_RISCV64_SYSROOT_DIR:-$HOME/.cache/koreader-native/noble-riscv64-sysroot}"
readonly NOBLE_PORTS_MIRROR="${NOBLE_PORTS_MIRROR:-http://ports.ubuntu.com/ubuntu-ports}"
readonly NOBLE_RISCV64_PACKAGES_SHA256="ca2f4136fb44ffa513d3dfa8306760a07531d9ab9dcc2f05c6b4969198f23353"
readonly NOBLE_RISCV64_UNIVERSE_PACKAGES_SHA256="eb99a11d3d87b3db1e786306b280e844362fe090ff6d552e8271cac805149adc"

install_noble_riscv64_toolchain() {
    if [ -x "$NOBLE_RISCV64_TOOLCHAIN_DIR/usr/bin/riscv64-linux-gnu-g++" ] && \
       [ -x "$NOBLE_RISCV64_TOOLCHAIN_DIR/usr/bin/gcc" ] && \
       [ -x "$NOBLE_RISCV64_TOOLCHAIN_DIR/usr/bin/cmake" ] && \
       [ -x "$NOBLE_RISCV64_TOOLCHAIN_DIR/usr/bin/meson" ] && \
       [ -x "$NOBLE_RISCV64_TOOLCHAIN_DIR/usr/bin/ninja" ] && \
       [ -x "$NOBLE_RISCV64_TOOLCHAIN_DIR/usr/bin/awk" ] && \
       [ -x "$NOBLE_RISCV64_TOOLCHAIN_DIR/usr/bin/patch" ] && \
       [ -x "$NOBLE_RISCV64_TOOLCHAIN_DIR/usr/bin/pkg-config" ] && \
       [ -f "$NOBLE_RISCV64_TOOLCHAIN_DIR/usr/riscv64-linux-gnu/include/crypt.h" ] && \
       [ -f "$NOBLE_RISCV64_TOOLCHAIN_DIR/usr/riscv64-linux-gnu/lib/libcrypt.a" ]; then
        echo "Ubuntu 24.04 noble riscv64 toolchain already installed in $NOBLE_RISCV64_TOOLCHAIN_DIR"
        return 0
    fi

    echo "Installing Ubuntu 24.04 noble riscv64 cross-toolchain into $NOBLE_RISCV64_TOOLCHAIN_DIR..."
    local stage="$TMP_DIR/noble-riscv64-toolchain"
    fetch_ubuntu_rootfs \
        "noble riscv64 toolchain" \
        "$stage" \
        "$NOBLE_MIRROR" \
        "dists/noble/main/binary-amd64/Packages.gz@${NOBLE_AMD64_PACKAGES_SHA256},dists/noble/universe/binary-amd64/Packages.gz@${NOBLE_AMD64_UNIVERSE_PACKAGES_SHA256}" \
        "gcc-13,libc6-dev,gcc-13-riscv64-linux-gnu,g++-13-riscv64-linux-gnu,binutils-riscv64-linux-gnu,libc6-dev-riscv64-cross,libstdc++-13-dev-riscv64-cross,cmake,meson,ninja-build,make,patch,pkgconf,pkg-config,bash,dash,coreutils,grep,sed,gawk,diffutils,findutils,file,libtinfo6" \
        "usr/bin/gcc=gcc-13,usr/bin/cc=gcc-13,usr/bin/riscv64-linux-gnu-gcc=riscv64-linux-gnu-gcc-13,usr/bin/riscv64-linux-gnu-g++=riscv64-linux-gnu-g++-13,usr/bin/strip=riscv64-linux-gnu-strip,bin/sh=dash,usr/bin/awk=gawk"

    # Stage static libcrypt.a + crypt.h (without libcrypt.so so -lcrypt links statically).
    local crypt_stage="$TMP_DIR/noble-riscv64-libcrypt-dev"
    fetch_ubuntu_rootfs \
        "noble riscv64 libcrypt-dev" \
        "$crypt_stage" \
        "$NOBLE_PORTS_MIRROR" \
        "dists/noble/main/binary-riscv64/Packages.gz@${NOBLE_RISCV64_PACKAGES_SHA256}" \
        "libcrypt-dev" \
        "" \
        "0"
    cp "$crypt_stage/usr/include/crypt.h" "$stage/usr/riscv64-linux-gnu/include/crypt.h"
    cp "$crypt_stage/usr/lib/riscv64-linux-gnu/libcrypt.a" "$stage/usr/riscv64-linux-gnu/lib/libcrypt.a"
    rm -rf "$crypt_stage"

    local gcc_ver
    gcc_ver="$(bwrap --ro-bind "$stage" / --dev /dev --proc /proc --tmpfs /tmp \
        --unshare-pid --die-with-parent --setenv PATH /usr/bin:/bin \
        /bin/bash -c 'mkdir --version >/dev/null && basename --version >/dev/null && nproc >/dev/null && cmake --version >/dev/null && meson --version >/dev/null && ninja --version >/dev/null && make --version >/dev/null && patch --version >/dev/null && pkg-config --version >/dev/null && awk --version >/dev/null && gawk --version >/dev/null && diff --version >/dev/null && find --version >/dev/null && file --version >/dev/null && strip --version >/dev/null && test -f /usr/riscv64-linux-gnu/include/crypt.h && test -f /usr/riscv64-linux-gnu/lib/libcrypt.a && gcc --version >/dev/null && riscv64-linux-gnu-strip --version >/dev/null && riscv64-linux-gnu-g++ --version >/dev/null && riscv64-linux-gnu-gcc --version | head -n 1')"
    if [[ "$gcc_ver" != *"Ubuntu 13.2.0"* ]]; then
        echo "Error: Unexpected riscv64 gcc version in noble toolchain: $gcc_ver" >&2
        exit 1
    fi
    echo "Verified noble riscv64 toolchain compiler: $gcc_ver"

    mkdir -p "$(dirname "$NOBLE_RISCV64_TOOLCHAIN_DIR")"
    rm -rf "$NOBLE_RISCV64_TOOLCHAIN_DIR"
    mv "$stage" "$NOBLE_RISCV64_TOOLCHAIN_DIR"
}

install_noble_riscv64_sysroot() {
    if [ -e "$NOBLE_RISCV64_SYSROOT_DIR/lib/ld-linux-riscv64-lp64d.so.1" ] && \
       [ ! -e "$NOBLE_RISCV64_SYSROOT_DIR/tmp" ] && \
       [ -f "$NOBLE_RISCV64_SYSROOT_DIR/usr/share/lua/5.1/busted/runner.lua" ] && \
       [ -e "$NOBLE_RISCV64_SYSROOT_DIR/usr/lib/riscv64-linux-gnu/lua/5.1/system/core.so" ] && \
       [ -e "$NOBLE_RISCV64_SYSROOT_DIR/usr/lib/riscv64-linux-gnu/libSDL2-2.0.so.0" ]; then
        echo "Ubuntu 24.04 noble riscv64 sysroot (with Busted and SDL2) already installed in $NOBLE_RISCV64_SYSROOT_DIR"
        return 0
    fi

    echo "Installing Ubuntu 24.04 noble riscv64 runtime sysroot (with Busted and SDL2) into $NOBLE_RISCV64_SYSROOT_DIR..."
    local stage="$TMP_DIR/noble-riscv64-sysroot"
    fetch_ubuntu_rootfs \
        "noble riscv64 sysroot" \
        "$stage" \
        "$NOBLE_PORTS_MIRROR" \
        "dists/noble/main/binary-riscv64/Packages.gz@${NOBLE_RISCV64_PACKAGES_SHA256},dists/noble/universe/binary-riscv64/Packages.gz@${NOBLE_RISCV64_UNIVERSE_PACKAGES_SHA256}" \
        "libc6,libgcc-s1,libstdc++6,libsdl2-2.0-0,lua-busted,lua-cliargs,lua-dkjson,lua-filesystem,lua-luassert,lua-mediator,lua-penlight,lua-say,lua-system,lua-term" \
        "" \
        "0"

    if [ ! -e "$stage/lib/ld-linux-riscv64-lp64d.so.1" ]; then
        echo "Error: Missing lib/ld-linux-riscv64-lp64d.so.1 in noble riscv64 sysroot" >&2
        exit 1
    fi
    if [ -e "$stage/tmp" ]; then
        echo "Error: Unexpected /tmp directory in noble riscv64 sysroot (shadows host /tmp under QEMU_LD_PREFIX)" >&2
        exit 1
    fi
    if [ ! -f "$stage/usr/share/lua/5.1/busted/runner.lua" ] || \
       [ ! -e "$stage/usr/lib/riscv64-linux-gnu/lua/5.1/system/core.so" ] || \
       [ ! -e "$stage/usr/lib/riscv64-linux-gnu/libSDL2-2.0.so.0" ]; then
        echo "Error: Missing Busted, SDL2, or riscv64 Lua modules in noble riscv64 sysroot" >&2
        exit 1
    fi
    echo "Verified noble riscv64 sysroot dynamic linker, SDL2, and Busted modules in $NOBLE_RISCV64_SYSROOT_DIR"

    mkdir -p "$(dirname "$NOBLE_RISCV64_SYSROOT_DIR")"
    rm -rf "$NOBLE_RISCV64_SYSROOT_DIR"
    mv "$stage" "$NOBLE_RISCV64_SYSROOT_DIR"
}

if [ "$NOBLE_RISCV64_ONLY" -eq 0 ]; then
    install_jammy_rootfs
fi
install_noble_riscv64_toolchain
install_noble_riscv64_sysroot
