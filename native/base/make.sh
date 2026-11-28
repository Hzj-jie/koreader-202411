#!/bin/bash
set -euo pipefail

readonly SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
readonly KOX_DIR="${KOX_DIR:-$HOME/x-tools}"

TARGETS=("$@")
if [ ${#TARGETS[@]} -eq 0 ]; then
    TARGETS=("linux" "pw2" "kobo" "legacy")
fi

for TARGET in "${TARGETS[@]}"; do
    case "$TARGET" in
        linux|pw2|kobo|legacy) ;;
        *)
            echo "Error: Unknown target '$TARGET' (expected: linux, pw2, kobo, legacy)" >&2
            exit 1
            ;;
    esac
done

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

check_glibc_floor() {
    local bin="$1"
    local max_ver="$2"
    local versions
    versions="$(readelf -V "$bin" | grep -oE 'Name: [^ ]+' | awk '{print $2}' | sort -u || true)"
    local ver
    for ver in $versions; do
        if [[ "$ver" != GLIBC_* ]]; then
            echo "Error: Unexpected symbol version '$ver' in $bin" >&2
            exit 1
        fi
        local num="${ver#GLIBC_}"
        if [ "$(printf '%s\n%s\n' "$max_ver" "$num" | sort -V | tail -n 1)" != "$max_ver" ]; then
            echo "Error: Symbol version $ver exceeds floor GLIBC_$max_ver in $bin" >&2
            exit 1
        fi
    done
}

verify_blitbuffer() {
    local target="$1"
    local so="$2"
    local max_glibc="$3"
    local header="$4"

    if ! readelf -h "$so" | grep -qE 'Type:[[:space:]]+DYN'; then
        echo "Error: Expected ET_DYN shared library for $so" >&2
        exit 1
    fi
    if ! readelf -d "$so" | grep -F '(SONAME)' | grep -qF '[libblitbuffer.so]'; then
        echo "Error: Expected SONAME [libblitbuffer.so] in $so" >&2
        exit 1
    fi
    if ! readelf -d "$so" | grep -F '(RPATH)' | grep -qF '[$ORIGIN:$ORIGIN/libs]'; then
        echo "Error: Expected RPATH [\$ORIGIN:\$ORIGIN/libs] in $so" >&2
        exit 1
    fi
    if readelf -d "$so" | grep -qF '(RUNPATH)'; then
        echo "Error: Unexpected RUNPATH in $so" >&2
        exit 1
    fi
    local needed
    needed="$(readelf -d "$so" | grep -F '(NEEDED)' | sed -E 's/.*\[(.*)\]/\1/' | sort)"
    if [ "$needed" != "libc.so.6" ]; then
        echo "Error: Unexpected NEEDED libraries in $so: $needed" >&2
        exit 1
    fi

    check_glibc_floor "$so" "$max_glibc"

    if [ "$target" = "legacy" ]; then
        local attrs
        attrs="$(readelf -A "$so")"
        if ! grep -qF 'Tag_CPU_arch: v6' <<< "$attrs" || ! grep -qF 'Tag_FP_arch: VFPv2' <<< "$attrs"; then
            echo "Error: Unexpected ARM architecture attributes in $so" >&2
            exit 1
        fi
        if grep -qF 'Tag_CPU_unaligned_access: v6' <<< "$attrs"; then
            echo "Error: Unexpected v6 unaligned-access attribute in $so" >&2
            exit 1
        fi
    fi

    local declared exported
    declared="$(grep -oE 'DLL_PUBLIC[[:space:]]+[^;(]+[[:space:]]+BB_[A-Za-z0-9_]+\(' "$header" | sed -E 's/.*[[:space:]](BB_[A-Za-z0-9_]+)\(/\1/' | sort -u)"
    exported="$(nm -D --defined-only "$so" | awk '$2 == "T" && $3 !~ /^_(init|fini)$/ {print $3}' | sort -u)"
    if [ "$declared" != "$exported" ]; then
        echo "Error: Exported symbols in $so do not match $header:" >&2
        diff -u <(printf '%s\n' "$declared") <(printf '%s\n' "$exported") >&2 || true
        exit 1
    fi
}

prepare_blitbuffer() {
    local src_dir="$1"
    local bb_work="$2"
    rm -rf "$bb_work"
    mkdir -p "$bb_work"
    cp "$src_dir/blitbuffer.c" "$src_dir/blitbuffer.h" "$bb_work/"
    patch -s --fuzz=0 --no-backup-if-mismatch -d "$bb_work" -p1 < "$SCRIPT_DIR/blitbuffer.patch"
}

build_blitbuffer() {
    local target="$1"
    local bb_work="$2"
    local cc strip_bin max_glibc
    local target_cflags=()
    local target_ldflags=()

    case "$target" in
        linux)
            cc="gcc"
            strip_bin="strip"
            target_cflags=(-mtune=generic -march=x86-64)
            max_glibc="2.35"
            ;;
        pw2)
            local tuple="arm-kindlepw2-linux-gnueabi"
            cc="$KOX_DIR/$tuple/bin/$tuple-gcc"
            strip_bin="$KOX_DIR/$tuple/bin/$tuple-strip"
            target_cflags=(-march=armv7-a -mtune=cortex-a9 -mfpu=neon -mthumb -mfloat-abi=softfp)
            target_ldflags=(-Wl,--fix-cortex-a8)
            max_glibc="2.4"
            ;;
        kobo)
            local tuple="arm-kobo-linux-gnueabihf"
            cc="$KOX_DIR/$tuple/bin/$tuple-gcc"
            strip_bin="$KOX_DIR/$tuple/bin/$tuple-strip"
            target_cflags=(-march=armv7-a -mtune=cortex-a8 -mfpu=neon -mthumb -mfloat-abi=hard)
            target_ldflags=(-Wl,--fix-cortex-a8)
            max_glibc="2.4"
            ;;
        legacy)
            local tuple="arm-kindle-linux-gnueabi"
            cc="$KOX_DIR/$tuple/bin/$tuple-gcc"
            strip_bin="$KOX_DIR/$tuple/bin/$tuple-strip"
            target_cflags=(-march=armv6j -mtune=arm1136jf-s -mfpu=vfp -marm -mfloat-abi=softfp -fno-stack-protector -U_FORTIFY_SOURCE -D_GNU_SOURCE -mno-unaligned-access)
            max_glibc="2.4"
            ;;
    esac

    if ! command -v "$cc" >/dev/null 2>&1 || ! command -v "$strip_bin" >/dev/null 2>&1; then
        echo "Error: Toolchain '$cc' not found. Run native/set-env.sh (or set KOX_DIR) first." >&2
        exit 1
    fi

    echo "========================================="
    echo "Building libblitbuffer.so for target: $target"
    echo "========================================="

    local common_cflags=(
        -O3 -pipe -fomit-frame-pointer -frename-registers -fweb
        -ftree-vectorize -funroll-loops -DNDEBUG -Dblitbuffer_EXPORTS
        -fPIC -fvisibility=hidden -Wno-maybe-uninitialized -Wall
    )
    local common_ldflags=(
        -shared -Wl,-soname,libblitbuffer.so -Wl,-O1 -Wl,--as-needed
        -Wl,--disable-new-dtags '-Wl,-rpath,$ORIGIN' '-Wl,-rpath,$ORIGIN/libs'
        -Wl,--build-id=none
    )

    local tmp_so="$TMP_DIR/libblitbuffer_${target}.so"
    "$cc" "${common_cflags[@]}" "${target_cflags[@]}" \
        "-fmacro-prefix-map=${bb_work}=origin/base" \
        "$bb_work/blitbuffer.c" \
        "${common_ldflags[@]}" "${target_ldflags[@]}" \
        -o "$tmp_so"
    "$strip_bin" --strip-unneeded "$tmp_so"

    verify_blitbuffer "$target" "$tmp_so" "$max_glibc" "$bb_work/blitbuffer.h"
    local out_so="$REPO_ROOT/$target/libs/libblitbuffer.so"
    install -m 755 "$tmp_so" "$out_so"
    echo "Target $target libblitbuffer.so built and verified successfully."
}

BB_WORK="$TMP_DIR/blitbuffer"
prepare_blitbuffer "$REPO_ROOT/origin/base" "$BB_WORK"
for TARGET in "${TARGETS[@]}"; do
    build_blitbuffer "$TARGET" "$BB_WORK"
done
