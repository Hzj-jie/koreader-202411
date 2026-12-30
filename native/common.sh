#!/bin/bash

# Shared download, ELF/RVA20 verification, and bwrap cross-build helpers for native/*.

readonly NATIVE_CACHE_DIR="${NATIVE_CACHE_DIR:-$HOME/.cache/koreader-native}"
readonly SRC_CACHE_DIR="$NATIVE_CACHE_DIR/src"
readonly JAMMY_ROOTFS_DIR="${JAMMY_ROOTFS_DIR:-$NATIVE_CACHE_DIR/jammy-rootfs}"
readonly NOBLE_RISCV64_TOOLCHAIN_DIR="${NOBLE_RISCV64_TOOLCHAIN_DIR:-$NATIVE_CACHE_DIR/noble-riscv64-toolchain}"

readonly LUAJIT_ARCHIVE="LuaJIT-2.1-6594d5412.tar.gz"
readonly LUAJIT_URL="https://github.com/Hzj-jie/LuaJIT-2.1/archive/6594d5412627deb7ccbb6edd968d49f882680b40.tar.gz"
readonly LUAJIT_SHA256="f2978dce7766d642132894cc9d548a7d97a7cd0c2d48649cd1c3caa176155b2c"
readonly LUAJIT_DIR="LuaJIT-2.1-6594d5412627deb7ccbb6edd968d49f882680b40"
readonly KOREADER_BASE_ARCHIVE="koreader-base-007ac6a.tar.gz"
readonly KOREADER_BASE_URL="https://github.com/koreader/koreader-base/archive/007ac6a81e2de4822c8df7ce57b8dbb06aa3b8ea.tar.gz"
readonly KOREADER_BASE_SHA256="71f38eef719479b9be3b769b84fd5be8584e2dfb42e4b8cb0df616fd98631325"
readonly KOREADER_BASE_DIR="koreader-base-007ac6a81e2de4822c8df7ce57b8dbb06aa3b8ea"
readonly UTF8PROC_ARCHIVE="utf8proc-2.12.0.tar.gz"
readonly UTF8PROC_URL="https://github.com/JuliaStrings/utf8proc/archive/refs/tags/v2.12.0.tar.gz"
readonly UTF8PROC_SHA256="f564011d38b2888d583d510b08e69ffa15aa117155db1b9b49ef1dfe1fa25111"

fetch_archive() {
    local fname="$1"
    local url="$2"
    local expected_sha256="$3"
    local dest="$SRC_CACHE_DIR/$fname"

    mkdir -p "$SRC_CACHE_DIR"
    if [ ! -f "$dest" ]; then
        echo "Fetching $fname..."
        wget -q "$url" -O "$dest.tmp"
        echo "${expected_sha256}  ${dest}.tmp" | sha256sum -c - >/dev/null
        mv "$dest.tmp" "$dest"
    else
        echo "${expected_sha256}  ${dest}" | sha256sum -c - >/dev/null
    fi
}

check_version_le() {
    local actual="$1"
    local max_ver="$2"
    [ -n "$max_ver" ] && [ "$(printf '%s\n%s\n' "$max_ver" "$actual" | sort -V | tail -n 1)" = "$max_ver" ]
}

verify_riscv_rva20() {
    local so="$1"
    local hdr arch_str ext
    hdr="$(readelf -h "$so")"
    if ! grep -qE 'Class:[[:space:]]+ELF64' <<< "$hdr" || \
       ! grep -qE 'Machine:[[:space:]]+RISC-V' <<< "$hdr" || \
       ! grep -qE 'Flags:.*RVC' <<< "$hdr" || \
       ! grep -qE 'Flags:.*double-float ABI' <<< "$hdr"; then
        echo "Error: Unexpected RISC-V ELF header/ABI flags in $so" >&2
        exit 1
    fi
    arch_str="$(readelf -A "$so" | sed -nE 's/^[[:space:]]*Tag_RISCV_arch:[[:space:]]*"([^"]+)"$/\1/p' | head -n 1)"
    if [ -z "$arch_str" ]; then
        echo "Error: Missing Tag_RISCV_arch attribute in $so" >&2
        exit 1
    fi
    for ext in ${arch_str//_/ }; do
        if [[ ! "$ext" =~ ^(rv64i|m|a|f|d|c|zicsr|zifencei|zmmul|zaamo|zalrsc)[0-9]+p[0-9]+$ ]]; then
            echo "Error: Unexpected non-RVA20 RISC-V extension '$ext' ($arch_str) in $so" >&2
            exit 1
        fi
    done
}

_verify_elf_common() {
    local target="$1"
    local elf="$2"
    local max_glibc="$3"
    local max_glibcxx="$4"
    local max_cxxabi="$5"
    local extra_ver="$6"

    if readelf -S "$elf" | grep -qE '[[:space:]]\.symtab[[:space:]]'; then
        echo "Error: Expected stripped ELF binary (found .symtab) in $elf" >&2
        exit 1
    fi
    if readelf -l "$elf" | grep -qE '^[[:space:]]+DYNAMIC[[:space:]]'; then
        if ! readelf -d "$elf" | grep -F '(RPATH)' | grep -qF '[$ORIGIN:$ORIGIN/libs]'; then
            echo "Error: Expected RPATH [\$ORIGIN:\$ORIGIN/libs] in $elf" >&2
            exit 1
        fi
        if readelf -d "$elf" | grep -qF '(RUNPATH)'; then
            echo "Error: Unexpected RUNPATH in $elf" >&2
            exit 1
        fi

        local versions ver
        versions="$(readelf -V "$elf" | grep -oE 'Name: [^ ]+' | awk '{print $2}' | sort -u || true)"
        if [ -z "$versions" ]; then
            echo "Error: No symbol versions found in $elf" >&2
            exit 1
        fi
        for ver in $versions; do
            case "$ver" in
                GLIBC_*)
                    if ! check_version_le "${ver#GLIBC_}" "$max_glibc"; then
                        echo "Error: Symbol version $ver exceeds GLIBC_$max_glibc in $elf" >&2
                        exit 1
                    fi
                    ;;
                GLIBCXX_*)
                    if ! check_version_le "${ver#GLIBCXX_}" "$max_glibcxx"; then
                        echo "Error: Symbol version $ver exceeds GLIBCXX_$max_glibcxx in $elf" >&2
                        exit 1
                    fi
                    ;;
                CXXABI_ARM_1.3.3)
                    ;;
                CXXABI_*)
                    if ! check_version_le "${ver#CXXABI_}" "$max_cxxabi"; then
                        echo "Error: Symbol version $ver exceeds CXXABI_$max_cxxabi in $elf" >&2
                        exit 1
                    fi
                    ;;
                GCC_*)
                    local max_gcc="3.5"
                    if [ "$target" = "linux.riscv" ]; then
                        max_gcc="14.0.0"
                    fi
                    if ! check_version_le "${ver#GCC_}" "$max_gcc"; then
                        echo "Error: Symbol version $ver exceeds GCC_$max_gcc in $elf" >&2
                        exit 1
                    fi
                    ;;
                LIBJPEG_8.0|LIBJPEGTURBO_8.0|TURBOJPEG_*|PNG16_0|ZLIB_*|"$extra_ver")
                    ;;
                *)
                    echo "Error: Unexpected symbol version '$ver' in $elf" >&2
                    exit 1
                    ;;
            esac
        done
    fi

    if [ "$target" = "legacy" ]; then
        local attrs
        attrs="$(readelf -A "$elf")"
        if ! grep -qF 'Tag_CPU_arch: v6' <<< "$attrs" || ! grep -qF 'Tag_FP_arch: VFPv2' <<< "$attrs"; then
            echo "Error: Unexpected ARM architecture attributes in $elf" >&2
            exit 1
        fi
        if grep -qF 'Tag_CPU_unaligned_access: v6' <<< "$attrs"; then
            echo "Error: Unexpected v6 unaligned-access attribute in $elf" >&2
            exit 1
        fi
    elif [ "$target" = "linux.riscv" ]; then
        verify_riscv_rva20 "$elf"
    fi
}

verify_shared_lib() {
    local target="$1"
    local so="$2"
    local expected_soname="$3"
    local max_glibc="$4"
    local max_glibcxx="$5"
    local max_cxxabi="$6"
    shift 6
    local req_syms=("$@")

    if ! readelf -h "$so" | grep -qE 'Type:[[:space:]]+DYN'; then
        echo "Error: Expected ET_DYN shared library for $so" >&2
        exit 1
    fi
    if readelf -l "$so" | grep -qE '^[[:space:]]+INTERP[[:space:]]'; then
        echo "Error: Unexpected PT_INTERP program header in shared library $so" >&2
        exit 1
    fi
    if [ -n "$expected_soname" ] && \
       ! readelf -d "$so" | grep -F '(SONAME)' | grep -qF "[$expected_soname]"; then
        echo "Error: Expected SONAME [$expected_soname] in $so" >&2
        exit 1
    fi

    _verify_elf_common "$target" "$so" "$max_glibc" "$max_glibcxx" "$max_cxxabi" "$expected_soname"

    if [ ${#req_syms[@]} -gt 0 ]; then
        local exported sym
        exported="$(nm -D --defined-only "$so" | awk '$2 ~ /^[TWDRB]$/ {sub(/@.*/, "", $3); print $3}' | sort -u)"
        for sym in "${req_syms[@]}"; do
            if ! grep -qxF "$sym" <<< "$exported"; then
                echo "Error: Required symbol '$sym' missing from $so" >&2
                exit 1
            fi
        done
    fi
}

verify_executable() {
    local target="$1"
    local bin="$2"
    local max_glibc="$3"
    local max_glibcxx="$4"
    local max_cxxabi="$5"

    local hdr
    hdr="$(readelf -h "$bin")"
    if grep -qE 'Type:[[:space:]]+DYN' <<< "$hdr"; then
        if ! readelf -l "$bin" | grep -qE '^[[:space:]]+INTERP[[:space:]]'; then
            echo "Error: Expected PIE PT_INTERP program header in executable $bin" >&2
            exit 1
        fi
    elif ! grep -qE 'Type:[[:space:]]+EXEC' <<< "$hdr"; then
        echo "Error: Expected ET_EXEC or PIE ET_DYN executable for $bin" >&2
        exit 1
    fi
    if readelf -d "$bin" 2>/dev/null | grep -qF '(SONAME)'; then
        echo "Error: Unexpected SONAME in executable $bin" >&2
        exit 1
    fi

    _verify_elf_common "$target" "$bin" "$max_glibc" "$max_glibcxx" "$max_cxxabi" ""
}

verify_needed_libs() {
    local target="$1"
    local so="$2"
    shift 2
    local actual expected
    actual="$(readelf -d "$so" | grep -F '(NEEDED)' | sed -E 's/.*\[(.*)\]/\1/' | LC_ALL=C sort)"
    if [ "$target" = "linux.riscv" ]; then
        # RISC-V gcc sometimes emits ld-linux-riscv64-lp64d.so.1 in DT_NEEDED alongside libc.so.6.
        actual="$(grep -vxF 'ld-linux-riscv64-lp64d.so.1' <<< "$actual" || true)"
    fi
    expected="$(printf '%s\n' "$@" | sed '/^$/d' | LC_ALL=C sort)"
    if [ "$actual" != "$expected" ]; then
        echo "Error: Unexpected NEEDED libraries in $so (got: '$actual', expected: '$expected')" >&2
        exit 1
    fi
}

require_noble_riscv64_toolchain() {
    if ! command -v bwrap >/dev/null 2>&1 || \
       [ ! -x "$NOBLE_RISCV64_TOOLCHAIN_DIR/usr/bin/riscv64-linux-gnu-gcc" ] || \
       [ ! -x "$NOBLE_RISCV64_TOOLCHAIN_DIR/usr/bin/gcc" ] || \
       [ ! -x "$NOBLE_RISCV64_TOOLCHAIN_DIR/usr/bin/riscv64-linux-gnu-g++" ] || \
       [ ! -x "$NOBLE_RISCV64_TOOLCHAIN_DIR/usr/bin/riscv64-linux-gnu-ar" ] || \
       [ ! -x "$NOBLE_RISCV64_TOOLCHAIN_DIR/usr/bin/riscv64-linux-gnu-ld" ] || \
       [ ! -x "$NOBLE_RISCV64_TOOLCHAIN_DIR/usr/bin/cmake" ] || \
       [ ! -x "$NOBLE_RISCV64_TOOLCHAIN_DIR/usr/bin/meson" ] || \
       [ ! -x "$NOBLE_RISCV64_TOOLCHAIN_DIR/usr/bin/ninja" ] || \
       [ ! -x "$NOBLE_RISCV64_TOOLCHAIN_DIR/usr/bin/awk" ] || \
       [ ! -x "$NOBLE_RISCV64_TOOLCHAIN_DIR/usr/bin/make" ] || \
       [ ! -x "$NOBLE_RISCV64_TOOLCHAIN_DIR/usr/bin/patch" ] || \
       [ ! -x "$NOBLE_RISCV64_TOOLCHAIN_DIR/usr/bin/pkg-config" ] || \
       [ ! -f "$NOBLE_RISCV64_TOOLCHAIN_DIR/usr/riscv64-linux-gnu/include/crypt.h" ] || \
       [ ! -f "$NOBLE_RISCV64_TOOLCHAIN_DIR/usr/riscv64-linux-gnu/lib/libcrypt.a" ]; then
        echo "Error: bwrap or Ubuntu 24.04 noble riscv64 toolchain ($NOBLE_RISCV64_TOOLCHAIN_DIR) not found or incomplete. Run native/set-env.sh --noble-riscv64-only first." >&2
        exit 1
    fi
}

bwrap_run_in_work() {
    local work_dir="$1"
    shift
    bwrap --ro-bind "$NOBLE_RISCV64_TOOLCHAIN_DIR" / \
        --dev /dev --proc /proc --tmpfs /tmp \
        --bind "$work_dir" /work --chdir /work \
        --unshare-pid --die-with-parent \
        --setenv PATH /usr/bin:/bin \
        "$@"
}
