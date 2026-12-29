#!/bin/bash
set -euo pipefail

sudo apt install \
    gcc gcc-multilib g++ make unzip wget zstd patch xz-utils bubblewrap python3 \
    gcc-arm-linux-gnueabi g++-arm-linux-gnueabi binutils-arm-linux-gnueabi \
    gcc-arm-linux-gnueabihf g++-arm-linux-gnueabihf binutils-arm-linux-gnueabihf \
    qemu-user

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

install_koxtoolchain kindle    arm-kindle-linux-gnueabi    4aa5751f5e29268d91999d4754d14ce0d6db5510e46b26bd7b2a8ce25fe09ad8
install_koxtoolchain kindlepw2 arm-kindlepw2-linux-gnueabi 84bc8b4143796ba0c9e6306aefc596ca2e2685cf9174a285bb14f36425de8104
install_koxtoolchain kobo      arm-kobo-linux-gnueabihf    326dd2a2a5ca371073c4ebc783d578f93f4122d83c46b84ec85b9e3ed5ff2305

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
    python3 - "$stage" "$JAMMY_MIRROR" "$JAMMY_PACKAGES_SHA256" <<'PYEOF'
import gzip, hashlib, os, re, subprocess, sys, tempfile, urllib.request

rootfs, mirror, expected_pkg_sha = sys.argv[1], sys.argv[2], sys.argv[3]
pkg_url = f"{mirror}/dists/jammy/main/binary-amd64/Packages.gz"

with tempfile.TemporaryDirectory(prefix="jammy_debs_") as deb_dir:
    req = urllib.request.Request(pkg_url, headers={"User-Agent": "koreader-native-set-env/1"})
    with urllib.request.urlopen(req, timeout=60) as resp:
        raw_gz = resp.read()
    actual_pkg_sha = hashlib.sha256(raw_gz).hexdigest()
    if actual_pkg_sha != expected_pkg_sha:
        raise RuntimeError(
            f"Packages.gz SHA-256 mismatch: {actual_pkg_sha} != {expected_pkg_sha}"
        )
    data = gzip.decompress(raw_gz).decode("utf-8", errors="replace")

    pkgs = {}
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
        if name and fn and sha:
            pkgs[name] = (fn, sha, ", ".join(deps))

    roots = [
        "gcc-11", "g++-11", "binutils", "libc6-dev", "libstdc++-11-dev",
        "make", "bash", "dash", "coreutils", "grep", "sed", "libtinfo6",
    ]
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

    os.makedirs(rootfs, exist_ok=True)
    print(f"Downloading and verifying {len(resolved)} jammy release packages...")
    for pkg in sorted(resolved):
        rel, expected_sha, _ = pkgs[pkg]
        deb_path = os.path.join(deb_dir, os.path.basename(rel))
        urllib.request.urlretrieve(f"{mirror}/{rel}", deb_path)
        with open(deb_path, "rb") as f:
            actual_sha = hashlib.sha256(f.read()).hexdigest()
        if actual_sha != expected_sha:
            raise RuntimeError(f"SHA-256 mismatch for {pkg}: {actual_sha} != {expected_sha}")
        subprocess.check_call(["dpkg-deb", "-x", deb_path, rootfs])

    for d in ("bin", "usr/bin", "dev", "proc", "tmp", "work"):
        os.makedirs(os.path.join(rootfs, d), exist_ok=True)
    for dst, src in [
        ("usr/bin/gcc", "gcc-11"),
        ("usr/bin/g++", "g++-11"),
        ("usr/bin/cc", "gcc-11"),
        ("usr/bin/c++", "g++-11"),
        ("usr/bin/x86_64-linux-gnu-gcc", "gcc-11"),
        ("usr/bin/x86_64-linux-gnu-g++", "g++-11"),
        ("bin/sh", "dash"),
    ]:
        full = os.path.join(rootfs, dst)
        if not os.path.lexists(full):
            os.symlink(src, full)
PYEOF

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
    mv "$stage" "$JAMMY_ROOTFS_DIR"
}

install_jammy_rootfs
