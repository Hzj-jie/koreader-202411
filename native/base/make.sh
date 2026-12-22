#!/bin/bash
set -euo pipefail

readonly SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
readonly KOX_DIR="${KOX_DIR:-$HOME/x-tools}"

source "$SCRIPT_DIR/../common.sh"

LFS_ONLY=0
UTF8PROC_LUA_ONLY=0
RAPIDJSON_ONLY=0
BLITBUFFER_ONLY=0
TARGETS=()
for arg in "$@"; do
    case "$arg" in
        --lfs-only)
            LFS_ONLY=1
            ;;
        --utf8proc-lua-only)
            UTF8PROC_LUA_ONLY=1
            ;;
        --rapidjson-only)
            RAPIDJSON_ONLY=1
            ;;
        --blitbuffer-only)
            BLITBUFFER_ONLY=1
            ;;
        linux|linux.riscv|pw2|kobo|legacy)
            TARGETS+=("$arg")
            ;;
        *)
            echo "Error: Unknown target '$arg' (expected: linux, linux.riscv, pw2, kobo, legacy)" >&2
            exit 1
            ;;
    esac
done
if [ ${#TARGETS[@]} -eq 0 ]; then
    TARGETS=("linux" "pw2" "kobo" "legacy")
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

verify_blitbuffer() {
    local target="$1"
    local so="$2"
    local max_glibc="$3"
    local header="$4"

    verify_shared_lib "$target" "$so" "libblitbuffer.so" "$max_glibc" "" ""
    verify_needed_libs "$target" "$so" "libc.so.6"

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
    local use_noble_bwrap=0

    case "$target" in
        linux)
            cc="gcc"
            strip_bin="strip"
            target_cflags=(-mtune=generic -march=x86-64)
            max_glibc="2.35"
            ;;
        linux.riscv)
            require_noble_riscv64_toolchain
            cc="riscv64-linux-gnu-gcc"
            strip_bin="riscv64-linux-gnu-strip"
            target_cflags=(-march=rv64gc -mabi=lp64d)
            max_glibc="2.39"
            use_noble_bwrap=1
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

    if [ "$use_noble_bwrap" -eq 0 ]; then
        if ! command -v "$cc" >/dev/null 2>&1 || ! command -v "$strip_bin" >/dev/null 2>&1; then
            echo "Error: Toolchain '$cc' not found. Run native/set-env.sh (or set KOX_DIR) first." >&2
            exit 1
        fi
    fi

    echo "========================================="
    echo "Building libblitbuffer.so for target: $target"
    echo "========================================="

    local work_dir="$bb_work"
    if [ "$use_noble_bwrap" -eq 1 ]; then
        work_dir="/work"
    fi
    local tmp_so="$bb_work/libblitbuffer_${target}.so"
    local compile_cmd=(
        "$cc" -O3 -pipe -fomit-frame-pointer -frename-registers -fweb
        -ftree-vectorize -funroll-loops -DNDEBUG -Dblitbuffer_EXPORTS
        -fPIC -fvisibility=hidden -Wno-maybe-uninitialized -Wall
        "${target_cflags[@]}"
        "-fmacro-prefix-map=${work_dir}=origin/base"
        "${work_dir}/blitbuffer.c"
        -shared -Wl,-soname,libblitbuffer.so -Wl,-O1 -Wl,--as-needed
        -Wl,--disable-new-dtags '-Wl,-rpath,$ORIGIN' '-Wl,-rpath,$ORIGIN/libs'
        -Wl,--build-id=none "${target_ldflags[@]}"
        -o "${work_dir}/libblitbuffer_${target}.so"
    )
    if [ "$use_noble_bwrap" -eq 1 ]; then
        bwrap_run_in_work "$bb_work" "${compile_cmd[@]}"
        bwrap_run_in_work "$bb_work" "$strip_bin" --strip-unneeded "${work_dir}/libblitbuffer_${target}.so"
    else
        "${compile_cmd[@]}"
        "$strip_bin" --strip-unneeded "$tmp_so"
    fi

    verify_blitbuffer "$target" "$tmp_so" "$max_glibc" "$bb_work/blitbuffer.h"
    mkdir -p "$REPO_ROOT/$target/libs"
    local out_so="$REPO_ROOT/$target/libs/libblitbuffer.so"
    install -m 755 "$tmp_so" "$out_so"
    echo "Target $target libblitbuffer.so built and verified successfully."
}

# =========================================================================
# Stage 2 libraries (new-libs): libunibreak.so.8, liblunasvg.so,
# libkoreader-xtext.so, and libkoreader-cre.so
# =========================================================================

readonly LUA_RAPIDJSON_URL="https://github.com/Hzj-jie/lua-rapidjson/archive/koreader-prod.zip"
LUA_RAPIDJSON_VERSION="0.7.1"

readonly LUAFILESYSTEM_ARCHIVE="luafilesystem-1_9_0.tar.gz"
readonly LUAFILESYSTEM_URL="https://github.com/lunarmodules/luafilesystem/archive/refs/tags/v1_9_0.tar.gz"
readonly LUAFILESYSTEM_SHA256="1142c1876e999b3e28d1c236bf21ffd9b023018e336ac25120fb5373aade1450"

generate_crsetup_h() {
    local template="$1"
    local out="$2"
    mkdir -p "$(dirname "$out")"
    sed \
        -e 's/@USE_ZLIB@/1/g' \
        -e 's/@USE_ZSTD@/1/g' \
        -e 's/@USE_CHMLIB@/1/g' \
        -e 's/@USE_ANTIWORD@/1/g' \
        -e 's/@USE_MD4C@/1/g' \
        -e 's/@USE_GIF@/1/g' \
        -e 's/@USE_LIBJPEG@/1/g' \
        -e 's/@USE_LIBPNG@/1/g' \
        -e 's/@USE_LIBWEBP@/1/g' \
        -e 's/@USE_LUNASVG@/1/g' \
        -e 's/@USE_NANOSVG@/0/g' \
        -e 's/@USE_STB_IMAGE@/0/g' \
        -e 's/@USE_MATHML@/1/g' \
        -e 's/@USE_SRELL@/1/g' \
        -e 's/@USE_OWN_MEM_MAN@/1/g' \
        -e 's/@USE_FONTCONFIG@/0/g' \
        -e 's/@USE_FREETYPE@/1/g' \
        -e 's/@USE_FRIBIDI@/1/g' \
        -e 's/@USE_HARFBUZZ@/1/g' \
        -e 's/@USE_LIBUNIBREAK@/1/g' \
        -e 's/@USE_UTF8PROC@/1/g' \
        -e 's/^#cmakedefine DISABLE_CLOEXEC.*/\/* #undef DISABLE_CLOEXEC *\//' \
        -e 's/^#cmakedefine HAVE_OFF64_T.*/#define HAVE_OFF64_T 1/' \
        "$template" > "$out"
}

stage_3p_headers() {
    local stage_dir="$1"
    local extract_dir="$TMP_DIR/hdr_extract"
    rm -rf "$stage_dir" "$extract_dir"
    mkdir -p "$stage_dir" "$extract_dir"

    fetch_archive "$LUAJIT_ARCHIVE" "$LUAJIT_URL" "$LUAJIT_SHA256"
    fetch_archive "freetype-2.15.0.tar.gz" \
        "https://github.com/freetype/freetype/archive/refs/tags/VER-2-15-0.tar.gz" \
        "87c7f1f8699b91e89f773f7dcfa505b044e1dae67f62a55d4e29c3afdcac4fb8"
    fetch_archive "harfbuzz-14.5.1.tar.xz" \
        "https://github.com/harfbuzz/harfbuzz/releases/download/14.5.1/harfbuzz-14.5.1.tar.xz" \
        "7e2fa4e8c7c98e8d8140671f5772542afaaa6acccfbd746506886b6d85f7f8d6"
    fetch_archive "fribidi-1.0.17.tar.xz" \
        "https://github.com/fribidi/fribidi/releases/download/v1.0.17/fribidi-1.0.17.tar.xz" \
        "6949dcde27d41cebad1fd741fcafc36d55a1020d2d872d4a6eb3914caabbada2"
    fetch_archive "libjpeg-turbo-3.2.0.tar.gz" \
        "https://github.com/libjpeg-turbo/libjpeg-turbo/releases/download/3.2.0/libjpeg-turbo-3.2.0.tar.gz" \
        "6f30092cef9fb839779646608f4ee14ae3cbac989c47fa05e841b0841f09878e"
    fetch_archive "libpng-1.6.59.tar.gz" \
        "https://github.com/pnggroup/libpng/archive/refs/tags/v1.6.59.tar.gz" \
        "2540302a1844ad2b2b501977abecfa850f265f97b78f065a712ab4074a89f5b5"
    fetch_archive "libwebp-1.6.0.tar.gz" \
        "https://storage.googleapis.com/downloads.webmproject.org/releases/webp/libwebp-1.6.0.tar.gz" \
        "e4ab7009bf0629fd11982d4c2aa83964cf244cffba7347ecd39019a9e38c4564"
    fetch_archive "$UTF8PROC_ARCHIVE" "$UTF8PROC_URL" "$UTF8PROC_SHA256"
    fetch_archive "zlib-1.3.2.tar.xz" \
        "https://github.com/madler/zlib/releases/download/v1.3.2/zlib-1.3.2.tar.xz" \
        "d7a0654783a4da529d1bb793b7ad9c3318020af77667bcae35f95d0e42a792f3"
    fetch_archive "zstd-1.5.7.tar.gz" \
        "https://github.com/facebook/zstd/releases/download/v1.5.7/zstd-1.5.7.tar.gz" \
        "eb33e51f49a15e023950cd7825ca74a4a2b43db8354825ac24fc1b7ee09e6fa3"

    tar -xzf "$SRC_CACHE_DIR/LuaJIT-a4c064539.tar.gz" -C "$extract_dir"
    cp "$extract_dir"/LuaJIT-a4c064539ea931274d407e1249b4bb575424a0f4/src/{lua.h,lauxlib.h,lualib.h,luaconf.h,lua.hpp} \
        "$stage_dir/"

    tar -xzf "$SRC_CACHE_DIR/freetype-2.15.0.tar.gz" -C "$extract_dir"
    mkdir -p "$stage_dir/freetype2"
    cp -a "$extract_dir/freetype-VER-2-15-0/include/." "$stage_dir/freetype2/"

    tar -xJf "$SRC_CACHE_DIR/harfbuzz-14.5.1.tar.xz" -C "$extract_dir"
    mkdir -p "$stage_dir/harfbuzz"
    cp "$extract_dir"/harfbuzz-14.5.1/src/*.h "$stage_dir/harfbuzz/"

    tar -xJf "$SRC_CACHE_DIR/fribidi-1.0.17.tar.xz" -C "$extract_dir"
    mkdir -p "$stage_dir/fribidi"
    cp "$extract_dir"/fribidi-1.0.17/lib/*.h "$stage_dir/fribidi/"
    sed \
        -e 's/@configure_input@/Generated from fribidi-config.h.in/' \
        -e 's/@PACKAGE@/fribidi/g' \
        -e 's/@PACKAGE_NAME@/GNU FriBidi/g' \
        -e 's|@PACKAGE_BUGREPORT@|https://github.com/fribidi/fribidi/issues/new|g' \
        -e 's/@FRIBIDI_VERSION@/1.0.17/g' \
        -e 's/@FRIBIDI_MAJOR_VERSION@/1/g' \
        -e 's/@FRIBIDI_MINOR_VERSION@/0/g' \
        -e 's/@FRIBIDI_MICRO_VERSION@/17/g' \
        -e 's/@FRIBIDI_INTERFACE_VERSION@/4/g' \
        -e 's/@SIZEOF_INT@/4/g' \
        -e 's/@FRIBIDI_MSVC_BUILD_PLACEHOLDER@/#undef FRIBIDI_BUILT_WITH_MSVC/' \
        "$extract_dir/fribidi-1.0.17/lib/fribidi-config.h.in" > "$stage_dir/fribidi/fribidi-config.h"

    tar -xzf "$SRC_CACHE_DIR/libjpeg-turbo-3.2.0.tar.gz" -C "$extract_dir"
    cp "$extract_dir"/libjpeg-turbo-3.2.0/src/{jpeglib.h,jerror.h,jmorecfg.h} "$stage_dir/"
    sed \
        -e 's/@JPEG_LIB_VERSION@/80/g' \
        -e 's/@VERSION@/3.2.0/g' \
        -e 's/@LIBJPEG_TURBO_VERSION_NUMBER@/3002000/g' \
        -e 's/^#cmakedefine C_ARITH_CODING_SUPPORTED 1/#define C_ARITH_CODING_SUPPORTED 1/' \
        -e 's/^#cmakedefine D_ARITH_CODING_SUPPORTED 1/#define D_ARITH_CODING_SUPPORTED 1/' \
        -e 's/^#cmakedefine WITH_SIMD 1/#define WITH_SIMD 1/' \
        -e 's/^#cmakedefine RIGHT_SHIFT_IS_UNSIGNED 1/\/* #undef RIGHT_SHIFT_IS_UNSIGNED *\//' \
        "$extract_dir/libjpeg-turbo-3.2.0/src/jconfig.h.in" > "$stage_dir/jconfig.h"

    tar -xzf "$SRC_CACHE_DIR/libpng-1.6.59.tar.gz" -C "$extract_dir"
    mkdir -p "$stage_dir/libpng16"
    cp "$extract_dir"/libpng-1.6.59/{png.h,pngconf.h} "$stage_dir/"
    cp "$extract_dir/libpng-1.6.59/scripts/pnglibconf.h.prebuilt" "$stage_dir/pnglibconf.h"
    cp "$stage_dir"/{png.h,pngconf.h,pnglibconf.h} "$stage_dir/libpng16/"

    tar -xzf "$SRC_CACHE_DIR/libwebp-1.6.0.tar.gz" -C "$extract_dir"
    mkdir -p "$stage_dir/webp"
    cp -a "$extract_dir/libwebp-1.6.0/src/webp/." "$stage_dir/webp/"

    tar -xzf "$SRC_CACHE_DIR/utf8proc-2.12.0.tar.gz" -C "$extract_dir"
    cp "$extract_dir/utf8proc-2.12.0/utf8proc.h" "$stage_dir/"

    tar -xJf "$SRC_CACHE_DIR/zlib-1.3.2.tar.xz" -C "$extract_dir"
    cp "$extract_dir"/zlib-1.3.2/{zlib.h,zconf.h} "$stage_dir/"

    tar -xzf "$SRC_CACHE_DIR/zstd-1.5.7.tar.gz" -C "$extract_dir"
    cp "$extract_dir"/zstd-1.5.7/lib/{zstd.h,zstd_errors.h} "$stage_dir/"

    rm -rf "$extract_dir"
}

prepare_stage2_sources() {
    local work="$1"
    mkdir -p "$work/src" "$work/cre_gen"

    fetch_archive "$KOREADER_BASE_ARCHIVE" "$KOREADER_BASE_URL" "$KOREADER_BASE_SHA256"
    fetch_archive "crengine-f335f7a97.tar.gz" \
        "https://github.com/koreader/crengine/archive/f335f7a97e240f505bb8a0dfb721fcb7912a7824.tar.gz" \
        "ed485ef96d971667c3bf688f8d73a12c1a0684c06629dd1dad1b93ea7de78900"
    fetch_archive "libunibreak-8.0.tar.gz" \
        "https://github.com/adah1972/libunibreak/releases/download/libunibreak_8_0/libunibreak-8.0.tar.gz" \
        "9c4fad6e517338a098373acc9f35579ae2c325e6446666fb9ac2666ba15ceba4"
    fetch_archive "lunasvg-3.5.0.tar.gz" \
        "https://github.com/sammycage/lunasvg/archive/refs/tags/v3.5.0.tar.gz" \
        "1abf1472ee6c4d19797916e8cc3c2e4b628e0d81178ffac60bdb0d457e32c690"
    fetch_archive "plutovg-1.3.1.tar.gz" \
        "https://github.com/sammycage/plutovg/archive/refs/tags/v1.3.1.tar.gz" \
        "bea672eb96ee36c2cbeb911b9bac66dfe989b3ad9a9943101e00aeb2df2aefdb"
    fetch_archive "md4c-0.5.3.tar.gz" \
        "https://github.com/mity/md4c/archive/refs/tags/release-0.5.3.tar.gz" \
        "353c346f376b87c954a13f3415ede2d51264cc61dc5abcd38ff1d2aa0d059b9e"
    fetch_archive "xxHash-0.8.4.tar.gz" \
        "https://github.com/Cyan4973/xxHash/archive/refs/tags/v0.8.4.tar.gz" \
        "5738270935e7c3d38a79b3adf7c9692566ce7895a25f67de43ad52ab504acd32"

    tar -xzf "$SRC_CACHE_DIR/koreader-base-007ac6a.tar.gz" -C "$work"
    mv "$work/koreader-base-007ac6a81e2de4822c8df7ce57b8dbb06aa3b8ea" "$work/koreader-base"

    tar -xzf "$SRC_CACHE_DIR/crengine-f335f7a97.tar.gz" -C "$work"
    mv "$work/crengine-f335f7a97e240f505bb8a0dfb721fcb7912a7824" "$work/crengine"

    tar -xzf "$SRC_CACHE_DIR/libunibreak-8.0.tar.gz" -C "$work"
    patch -s -d "$work/libunibreak-8.0" -p1 < "$SCRIPT_DIR/thirdparty/libunibreak/trim_the_fat.patch"

    tar -xzf "$SRC_CACHE_DIR/lunasvg-3.5.0.tar.gz" -C "$work"
    tar -xzf "$SRC_CACHE_DIR/plutovg-1.3.1.tar.gz" -C "$work"
    rm -rf "$work/lunasvg-3.5.0/plutovg"
    mv "$work/plutovg-1.3.1" "$work/lunasvg-3.5.0/plutovg"
    patch -s -d "$work/lunasvg-3.5.0" -p1 < "$SCRIPT_DIR/thirdparty/lunasvg/extended.patch"
    mkdir -p "$work/lunasvg-3.5.0/xtended"
    cp "$SCRIPT_DIR"/thirdparty/lunasvg/xtended/* "$work/lunasvg-3.5.0/xtended/"

    tar -xzf "$SRC_CACHE_DIR/md4c-0.5.3.tar.gz" -C "$work"
    tar -xzf "$SRC_CACHE_DIR/xxHash-0.8.4.tar.gz" -C "$work"

    cp "$work"/koreader-base/{cre.cpp,cre.h,drawcontext.h,xtext.cpp,xtext.h} "$work/src/"
    patch -s --fuzz=0 --no-backup-if-mismatch -d "$work/src" -p1 < "$SCRIPT_DIR/cre.patch"

    generate_crsetup_h "$work/crengine/crengine/include/crsetup.h.cmake" "$work/cre_gen/crsetup.h"
    stage_3p_headers "$work/3p_headers"
}

write_stage2_compile_script() {
    local script_path="$1"
    cat > "$script_path" <<'COMPILE_EOF'
#!/bin/bash
set -euo pipefail
export LC_ALL=C

ROOT="$1"
PLAT="$2"
CC="$3"
CXX="$4"
STRIP_BIN="$5"
ARCH_FLAGS="$6"
COMPAT_CFLAGS="$7"
COMPAT_CXXFLAGS="$8"

WORKDIR="$ROOT/build_${PLAT}"
DISTDIR="$ROOT/dist_${PLAT}"
TARGET_LIBS="$WORKDIR/target_libs"
mkdir -p "$WORKDIR/unibreak" "$WORKDIR/lunasvg" "$WORKDIR/cre_objs" "$DISTDIR"

RPATH_FLAGS=(-Wl,-O1 -Wl,--as-needed -Wl,--disable-new-dtags '-Wl,-rpath,$ORIGIN' '-Wl,-rpath,$ORIGIN/libs' "-Wl,-rpath-link,$TARGET_LIBS")
BASE_CFLAGS="-O2 -pipe -fomit-frame-pointer -DNDEBUG ${ARCH_FLAGS} ${COMPAT_CFLAGS} -fPIC -ffile-prefix-map=${ROOT}=."
BASE_CXXFLAGS="-O2 -pipe -fomit-frame-pointer -DNDEBUG ${ARCH_FLAGS} ${COMPAT_CFLAGS} ${COMPAT_CXXFLAGS} -std=gnu++17 -fPIC -ffile-prefix-map=${ROOT}=."

# 1. libunibreak.so.8
echo "[$PLAT] Building libunibreak.so.8..."
for src in unibreakbase.c unibreakdef.c linebreak.c linebreakdata.c linebreakdef.c eastasianwidthdef.c emojidef.c graphemebreak.c wordbreak.c; do
    "$CC" $BASE_CFLAGS -I"$ROOT/libunibreak-8.0/src" \
        -c "$ROOT/libunibreak-8.0/src/$src" -o "$WORKDIR/unibreak/${src%.c}.o"
done
"$CC" -shared -Wl,-soname,libunibreak.so.8 "${RPATH_FLAGS[@]}" \
    "$WORKDIR/unibreak/"*.o -o "$DISTDIR/libunibreak.so.8"
"$STRIP_BIN" --strip-unneeded "$DISTDIR/libunibreak.so.8"

# 2. liblunasvg.so (v3.5.0 + embedded plutovg 1.3.1 + xtended)
echo "[$PLAT] Building liblunasvg.so..."
for src in "$ROOT/lunasvg-3.5.0/plutovg/source/"*.c; do
    bname="$(basename "$src" .c)"
    "$CC" $BASE_CFLAGS -fvisibility=hidden -DPLUTOVG_BUILD_STATIC -DPLUTOVG_DISABLE_FONT_FACE_CACHE_LOAD \
        -I"$ROOT/lunasvg-3.5.0/plutovg/include" \
        -c "$src" -o "$WORKDIR/lunasvg/plutovg_${bname}.o"
done
LUNASVG_SRCS=(
    "$ROOT/lunasvg-3.5.0/source/lunasvg.cpp"
    "$ROOT/lunasvg-3.5.0/source/graphics.cpp"
    "$ROOT/lunasvg-3.5.0/source/svgelement.cpp"
    "$ROOT/lunasvg-3.5.0/source/svggeometryelement.cpp"
    "$ROOT/lunasvg-3.5.0/source/svglayoutstate.cpp"
    "$ROOT/lunasvg-3.5.0/source/svgpaintelement.cpp"
    "$ROOT/lunasvg-3.5.0/source/svgparser.cpp"
    "$ROOT/lunasvg-3.5.0/source/svgproperty.cpp"
    "$ROOT/lunasvg-3.5.0/source/svgrenderstate.cpp"
    "$ROOT/lunasvg-3.5.0/xtended/ximageelement.cpp"
    "$ROOT/lunasvg-3.5.0/xtended/xtextelement.cpp"
    "$ROOT/lunasvg-3.5.0/xtended/xtspanelement.cpp"
)
for src in "${LUNASVG_SRCS[@]}"; do
    bname="$(basename "$src" .cpp)"
    "$CXX" $BASE_CXXFLAGS -fvisibility=hidden -DLUNASVG_BUILD -DLUNASVG_DISABLE_LOAD_SYSTEM_FONTS -DPLUTOVG_BUILD_STATIC \
        -I"$ROOT/lunasvg-3.5.0/include" \
        -I"$ROOT/lunasvg-3.5.0/source" \
        -I"$ROOT/lunasvg-3.5.0/xtended" \
        -I"$ROOT/lunasvg-3.5.0/plutovg/include" \
        -I"$ROOT/3p_headers" \
        -c "$src" -o "$WORKDIR/lunasvg/lunasvg_${bname}.o"
done
"$CXX" -shared -Wl,-soname,liblunasvg.so "${RPATH_FLAGS[@]}" \
    "$WORKDIR/lunasvg/"*.o -lm -o "$DISTDIR/liblunasvg.so"
"$STRIP_BIN" --strip-unneeded "$DISTDIR/liblunasvg.so"

# 3. libkoreader-xtext.so
echo "[$PLAT] Building libkoreader-xtext.so..."
"$CXX" $BASE_CXXFLAGS -shared -Wl,-soname,libkoreader-xtext.so "${RPATH_FLAGS[@]}" \
    -I"$ROOT/src" \
    -I"$ROOT/libunibreak-8.0/src" \
    -I"$ROOT/3p_headers" \
    -I"$ROOT/3p_headers/freetype2" \
    -I"$ROOT/3p_headers/harfbuzz" \
    -I"$ROOT/3p_headers/fribidi" \
    "$ROOT/src/xtext.cpp" \
    "$DISTDIR/libunibreak.so.8" \
    "$TARGET_LIBS/libfreetype.so.6" \
    "$TARGET_LIBS/libfribidi.so.0" \
    "$TARGET_LIBS/libharfbuzz.so.0" \
    -o "$DISTDIR/libkoreader-xtext.so"
"$STRIP_BIN" --strip-unneeded "$DISTDIR/libkoreader-xtext.so"

# 4. libkoreader-cre.so
echo "[$PLAT] Building libkoreader-cre.so..."
ANTIWORD_SRCS=(
    asc85enc.c blocklist.c chartrans.c datalist.c depot.c dib2eps.c doclist.c
    fail.c finddata.c findtext.c fontlist.c fonts.c fonts_u.c hdrftrlist.c
    imgexam.c listlist.c misc.c notes.c options.c out2window.c pdf.c pictlist.c
    prop0.c prop2.c prop6.c prop8.c properties.c propmod.c rowlist.c sectlist.c
    stylelist.c stylesheet.c summary.c tabstop.c unix.c utf8.c word2text.c
    worddos.c wordlib.c wordmac.c wordole.c wordwin.c xmalloc.c
)
for src in "${ANTIWORD_SRCS[@]}"; do
    bname="$(basename "$src" .c)"
    "$CC" $BASE_CFLAGS -fvisibility=hidden -DCR3_ANTIWORD_PATCH=1 \
        -I"$ROOT/crengine/thirdparty/antiword" \
        -c "$ROOT/crengine/thirdparty/antiword/$src" -o "$WORKDIR/cre_objs/aw_${bname}.o"
done
for src in chm_lib.c lzx.c; do
    bname="$(basename "$src" .c)"
    "$CC" $BASE_CFLAGS -fvisibility=hidden \
        -I"$ROOT/crengine/thirdparty/chmlib/src" \
        -c "$ROOT/crengine/thirdparty/chmlib/src/$src" -o "$WORKDIR/cre_objs/chm_${bname}.o"
done
for src in md4c.c md4c-html.c entity.c; do
    bname="$(basename "$src" .c)"
    "$CC" $BASE_CFLAGS -fvisibility=hidden \
        -I"$ROOT/md4c-release-0.5.3/src" \
        -c "$ROOT/md4c-release-0.5.3/src/$src" -o "$WORKDIR/cre_objs/md4c_${bname}.o"
done

CRE_INC=(
    -I"$ROOT/cre_gen"
    -I"$ROOT/crengine/crengine/include"
    -I"$ROOT/crengine/crengine/src"
    -I"$ROOT/crengine/crengine/src/locale_data"
    -I"$ROOT/crengine/crengine/qimagescale"
    -I"$ROOT/crengine/thirdparty/antiword"
    -I"$ROOT/crengine/thirdparty/chmlib/src"
    -I"$ROOT/koreader-base"
    -I"$ROOT/koreader-base/thirdparty/srell/single-header"
    -I"$ROOT/md4c-release-0.5.3/src"
    -I"$ROOT/xxHash-0.8.4"
    -I"$ROOT/libunibreak-8.0/src"
    -I"$ROOT/lunasvg-3.5.0/include"
    -I"$ROOT/lunasvg-3.5.0/xtended"
    -I"$ROOT/3p_headers"
    -I"$ROOT/3p_headers/freetype2"
    -I"$ROOT/3p_headers/harfbuzz"
    -I"$ROOT/3p_headers/fribidi"
    -I"$ROOT/3p_headers/libpng16"
)
CRE_CPP_SRCS=(
    "$ROOT/crengine/crengine/qimagescale/qimagescale.cpp"
    "$ROOT/crengine/crengine/src/chmfmt.cpp"
    "$ROOT/crengine/crengine/src/cp_stats.cpp"
    "$ROOT/crengine/crengine/src/crtxtenc.cpp"
    "$ROOT/crengine/crengine/src/docxfmt.cpp"
    "$ROOT/crengine/crengine/src/drawutil.cpp"
    "$ROOT/crengine/crengine/src/epubfmt.cpp"
    "$ROOT/crengine/crengine/src/fb3fmt.cpp"
    "$ROOT/crengine/crengine/src/hist.cpp"
    "$ROOT/crengine/crengine/src/hyphman.cpp"
    "$ROOT/crengine/crengine/src/lstridmap.cpp"
    "$ROOT/crengine/crengine/src/lvdocview.cpp"
    "$ROOT/crengine/crengine/src/lvdrawbuf.cpp"
    "$ROOT/crengine/crengine/src/lvfnt.cpp"
    "$ROOT/crengine/crengine/src/lvfntman.cpp"
    "$ROOT/crengine/crengine/src/lvimg.cpp"
    "$ROOT/crengine/crengine/src/lvmemman.cpp"
    "$ROOT/crengine/crengine/src/lvopc.cpp"
    "$ROOT/crengine/crengine/src/lvpagesplitter.cpp"
    "$ROOT/crengine/crengine/src/lvrend.cpp"
    "$ROOT/crengine/crengine/src/lvstream.cpp"
    "$ROOT/crengine/crengine/src/lvstring.cpp"
    "$ROOT/crengine/crengine/src/lvstsheet.cpp"
    "$ROOT/crengine/crengine/src/lvstyles.cpp"
    "$ROOT/crengine/crengine/src/lvtextfm.cpp"
    "$ROOT/crengine/crengine/src/lvtinydom.cpp"
    "$ROOT/crengine/crengine/src/lvxml.cpp"
    "$ROOT/crengine/crengine/src/mathml.cpp"
    "$ROOT/crengine/crengine/src/mdfmt.cpp"
    "$ROOT/crengine/crengine/src/odtfmt.cpp"
    "$ROOT/crengine/crengine/src/odxutil.cpp"
    "$ROOT/crengine/crengine/src/pdbfmt.cpp"
    "$ROOT/crengine/crengine/src/props.cpp"
    "$ROOT/crengine/crengine/src/renderutil.cpp"
    "$ROOT/crengine/crengine/src/rtfimp.cpp"
    "$ROOT/crengine/crengine/src/textlang.cpp"
    "$ROOT/crengine/crengine/src/txtselector.cpp"
    "$ROOT/crengine/crengine/src/wordfmt.cpp"
    "$ROOT/src/cre.cpp"
)

JOBS="$(nproc 2>/dev/null || echo 4)"
if [ "$JOBS" -gt 16 ]; then
    JOBS=16
fi
PIDS=()
for src in "${CRE_CPP_SRCS[@]}"; do
    bname="$(basename "$src" .cpp)"
    vis="-fvisibility=hidden -fvisibility-inlines-hidden -ftabstop=4 -DCR3_ANTIWORD_PATCH=1"
    if [ "$bname" = "cre" ]; then
        vis=""
    fi
    (
        "$CXX" $BASE_CXXFLAGS $vis "${CRE_INC[@]}" -I"$ROOT/src" \
            -c "$src" -o "$WORKDIR/cre_objs/cre_${bname}.o"
    ) &
    PIDS+=($!)
    if [ "${#PIDS[@]}" -ge "$JOBS" ]; then
        for p in "${PIDS[@]}"; do wait "$p"; done
        PIDS=()
    fi
done
for p in "${PIDS[@]}"; do wait "$p"; done

"$CXX" -shared -Wl,-soname,libkoreader-cre.so "${RPATH_FLAGS[@]}" \
    "$WORKDIR/cre_objs/"*.o \
    "$TARGET_LIBS/libfreetype.so.6" \
    "$TARGET_LIBS/libharfbuzz.so.0" \
    "$DISTDIR/libunibreak.so.8" \
    "$TARGET_LIBS/libfribidi.so.0" \
    "$TARGET_LIBS/libjpeg.so.8" \
    "$TARGET_LIBS/libpng16.so.16" \
    "$TARGET_LIBS/libwebp.so.7" \
    "$TARGET_LIBS/libwebpdemux.so.2" \
    "$DISTDIR/liblunasvg.so" \
    "$TARGET_LIBS/libutf8proc.so.3" \
    "$TARGET_LIBS/libxxhash.so.0" \
    "$TARGET_LIBS/libz.so.1" \
    "$TARGET_LIBS/libzstd.so.1" \
    -lm \
    -o "$DISTDIR/libkoreader-cre.so"
"$STRIP_BIN" --strip-unneeded "$DISTDIR/libkoreader-cre.so"
COMPILE_EOF
    chmod 755 "$script_path"
}

build_stage2_target() {
    local target="$1"
    local work="$2"
    local cc cxx strip_bin arch_flags compat_cflags compat_cxxflags
    local max_glibc max_glibcxx max_cxxabi

    case "$target" in
        linux)
            if ! command -v bwrap >/dev/null 2>&1 || [ ! -x "$JAMMY_ROOTFS_DIR/usr/bin/g++" ]; then
                echo "Error: bwrap or Ubuntu 22.04 jammy rootfs ($JAMMY_ROOTFS_DIR) not found. Run native/set-env.sh (or set JAMMY_ROOTFS_DIR) first." >&2
                exit 1
            fi
            cc="gcc"
            cxx="g++"
            strip_bin="strip"
            arch_flags="-mtune=generic -march=x86-64"
            compat_cflags=""
            compat_cxxflags=""
            max_glibc="2.35"
            max_glibcxx="3.4.30"
            max_cxxabi="1.3.13"
            ;;
        linux.riscv)
            require_noble_riscv64_toolchain
            cc="riscv64-linux-gnu-gcc"
            cxx="riscv64-linux-gnu-g++"
            strip_bin="riscv64-linux-gnu-strip"
            arch_flags="-march=rv64gc -mabi=lp64d"
            compat_cflags=""
            compat_cxxflags=""
            max_glibc="2.39"
            max_glibcxx="3.4.32"
            max_cxxabi="1.3.14"
            ;;
        pw2)
            local tuple="arm-kindlepw2-linux-gnueabi"
            cc="$KOX_DIR/$tuple/bin/$tuple-gcc"
            cxx="$KOX_DIR/$tuple/bin/$tuple-g++"
            strip_bin="$KOX_DIR/$tuple/bin/$tuple-strip"
            arch_flags="-march=armv7-a -mtune=cortex-a9 -mfpu=neon -mthumb -mfloat-abi=softfp"
            compat_cflags=""
            compat_cxxflags=""
            max_glibc="2.12"
            max_glibcxx="3.4.33"
            max_cxxabi="1.3.15"
            ;;
        kobo)
            local tuple="arm-kobo-linux-gnueabihf"
            cc="$KOX_DIR/$tuple/bin/$tuple-gcc"
            cxx="$KOX_DIR/$tuple/bin/$tuple-g++"
            strip_bin="$KOX_DIR/$tuple/bin/$tuple-strip"
            arch_flags="-march=armv7-a -mtune=cortex-a8 -mfpu=neon -mthumb -mfloat-abi=hard"
            compat_cflags=""
            compat_cxxflags=""
            max_glibc="2.12"
            max_glibcxx="3.4.33"
            max_cxxabi="1.3.15"
            ;;
        legacy)
            local tuple="arm-kindle-linux-gnueabi"
            cc="$KOX_DIR/$tuple/bin/$tuple-gcc"
            cxx="$KOX_DIR/$tuple/bin/$tuple-g++"
            strip_bin="$KOX_DIR/$tuple/bin/$tuple-strip"
            arch_flags="-march=armv6j -mtune=arm1136jf-s -mfpu=vfp -marm -mfloat-abi=softfp"
            compat_cflags="-fno-stack-protector -U_FORTIFY_SOURCE -D_GNU_SOURCE -mno-unaligned-access"
            compat_cxxflags="-fno-threadsafe-statics"
            max_glibc="2.7"
            max_glibcxx="3.4.33"
            max_cxxabi="1.3.15"
            ;;
    esac

    if [ "$target" != "linux" ] && [ "$target" != "linux.riscv" ]; then
        if ! command -v "$cc" >/dev/null 2>&1 || ! command -v "$cxx" >/dev/null 2>&1 || ! command -v "$strip_bin" >/dev/null 2>&1; then
            echo "Error: Toolchain '$cc' not found. Run native/set-env.sh (or set KOX_DIR) first." >&2
            exit 1
        fi
    fi

    echo "========================================="
    echo "Building Stage 2 libraries for target: $target"
    echo "========================================="

    local target_libs="$work/build_${target}/target_libs"
    mkdir -p "$target_libs"
    local lib
    for lib in libfreetype.so.6 libharfbuzz.so.0 libfribidi.so.0 libjpeg.so.8 \
               libpng16.so.16 libsharpyuv.so.0 libwebp.so.7 libwebpdemux.so.2 libutf8proc.so.3 \
               libxxhash.so.0 libz.so.1 libzstd.so.1; do
        cp "$REPO_ROOT/$target/libs/$lib" "$target_libs/$lib"
    done

    if [ "$target" = "linux" ]; then
        bwrap --ro-bind "$JAMMY_ROOTFS_DIR" / \
            --dev /dev --proc /proc --tmpfs /tmp \
            --bind "$work" /work --chdir /work \
            --unshare-pid --die-with-parent \
            --setenv PATH /usr/bin:/bin \
            /bin/bash /work/compile_stage2.sh \
            /work "$target" "$cc" "$cxx" "$strip_bin" \
            "$arch_flags" "$compat_cflags" "$compat_cxxflags"
    elif [ "$target" = "linux.riscv" ]; then
        bwrap_run_in_work "$work" /bin/bash /work/compile_stage2.sh \
            /work "$target" "$cc" "$cxx" "$strip_bin" \
            "$arch_flags" "$compat_cflags" "$compat_cxxflags"
    else
        "$work/compile_stage2.sh" \
            "$work" "$target" "$cc" "$cxx" "$strip_bin" \
            "$arch_flags" "$compat_cflags" "$compat_cxxflags"
    fi

    local dist="$work/dist_${target}"
    verify_shared_lib "$target" "$dist/libunibreak.so.8" "libunibreak.so.8" \
        "$max_glibc" "$max_glibcxx" "$max_cxxabi" \
        lb_init_break_context lb_process_next_char lb_get_char_class \
        init_wordbreak set_wordbreaks_utf32 set_linebreaks_utf32
    verify_shared_lib "$target" "$dist/liblunasvg.so" "liblunasvg.so" \
        "$max_glibc" "$max_glibcxx" "$max_cxxabi" \
        lunasvg_version lunasvg_version_string lunasvg_add_font_face_from_data
    verify_shared_lib "$target" "$dist/libkoreader-xtext.so" "libkoreader-xtext.so" \
        "$max_glibc" "$max_glibcxx" "$max_cxxabi" \
        luaopen_xtext
    verify_shared_lib "$target" "$dist/libkoreader-cre.so" "libkoreader-cre.so" \
        "$max_glibc" "$max_glibcxx" "$max_cxxabi" \
        luaopen_cre

    for lib in libunibreak.so.8 liblunasvg.so libkoreader-xtext.so libkoreader-cre.so; do
        install -m 755 "$dist/$lib" "$REPO_ROOT/$target/libs/$lib"
    done
    echo "Target $target Stage 2 libraries built and verified successfully."
}

prepare_luajit_headers() {
    local inc_dir="$1"
    local extract_dir="$TMP_DIR/luajit_hdr_extract"
    rm -rf "$inc_dir" "$extract_dir"
    mkdir -p "$inc_dir" "$extract_dir"

    fetch_archive "$LUAJIT_ARCHIVE" "$LUAJIT_URL" "$LUAJIT_SHA256"
    tar -xzf "$SRC_CACHE_DIR/$LUAJIT_ARCHIVE" -C "$extract_dir"
    cp "$extract_dir"/LuaJIT-a4c064539ea931274d407e1249b4bb575424a0f4/src/{lua.h,lauxlib.h,lualib.h,luaconf.h} \
        "$inc_dir/"
    rm -rf "$extract_dir"
}

prepare_utf8proc_lua_headers() {
    local inc_dir="$1"
    local extract_dir="$TMP_DIR/utf8proc_hdr_extract"
    rm -rf "$extract_dir"
    mkdir -p "$extract_dir"

    prepare_luajit_headers "$inc_dir"
    fetch_archive "$UTF8PROC_ARCHIVE" "$UTF8PROC_URL" "$UTF8PROC_SHA256"

    tar -xzf "$SRC_CACHE_DIR/$UTF8PROC_ARCHIVE" -C "$extract_dir"
    cp "$extract_dir/utf8proc-2.12.0/utf8proc.h" "$inc_dir/"
    rm -rf "$extract_dir"
}

fetch_rapidjson() {
    local work="$1"
    local zip_path="$TMP_DIR/lua-rapidjson-koreader-prod.zip"
    local unzip_dir="$TMP_DIR/rj_unzip"
    rm -rf "$work" "$unzip_dir"
    mkdir -p "$work" "$unzip_dir"

    echo "Fetching $LUA_RAPIDJSON_URL..."
    wget -q "$LUA_RAPIDJSON_URL" -O "$zip_path"
    local zip_commit
    zip_commit="$(unzip -z "$zip_path" | tail -n 1 | tr -d '[:space:]')"
    echo "lua-rapidjson archive commit: $zip_commit"
    if [[ "$zip_commit" =~ ^[0-9a-fA-F]{7,}$ ]]; then
        LUA_RAPIDJSON_VERSION="0.7.1-${zip_commit:0:7}"
    fi
    unzip -q "$zip_path" -d "$unzip_dir"
    mv "$unzip_dir"/lua-rapidjson-*/* "$work/"
    rm -rf "$zip_path" "$unzip_dir"
}

build_rapidjson() {
    local target="$1"
    local work="$2"
    local inc_dir="$3"
    local cxx strip_bin arch_flags compat_cflags compat_cxxflags
    local max_glibc max_glibcxx max_cxxabi
    local extra_ldflags=()

    case "$target" in
        linux)
            if ! command -v bwrap >/dev/null 2>&1 || [ ! -x "$JAMMY_ROOTFS_DIR/usr/bin/g++" ] || [ ! -x "$JAMMY_ROOTFS_DIR/usr/bin/make" ]; then
                echo "Error: bwrap or Ubuntu 22.04 jammy rootfs ($JAMMY_ROOTFS_DIR) not found. Run native/set-env.sh (or set JAMMY_ROOTFS_DIR) first." >&2
                exit 1
            fi
            cxx="g++"
            strip_bin="strip"
            arch_flags="-mtune=generic -march=x86-64"
            compat_cflags=""
            compat_cxxflags=""
            max_glibc="2.35"
            max_glibcxx="3.4.30"
            max_cxxabi="1.3.13"
            ;;
        linux.riscv)
            require_noble_riscv64_toolchain
            cxx="riscv64-linux-gnu-g++"
            strip_bin="riscv64-linux-gnu-strip"
            arch_flags="-march=rv64gc -mabi=lp64d"
            compat_cflags=""
            compat_cxxflags=""
            max_glibc="2.39"
            max_glibcxx="3.4.32"
            max_cxxabi="1.3.14"
            ;;
        pw2)
            local tuple="arm-kindlepw2-linux-gnueabi"
            cxx="$KOX_DIR/$tuple/bin/$tuple-g++"
            strip_bin="$KOX_DIR/$tuple/bin/$tuple-strip"
            arch_flags="-march=armv7-a -mtune=cortex-a9 -mfpu=neon -mthumb -mfloat-abi=softfp"
            compat_cflags=""
            compat_cxxflags=""
            extra_ldflags=(-Wl,--fix-cortex-a8)
            max_glibc="2.12"
            max_glibcxx="3.4.33"
            max_cxxabi="1.3.15"
            ;;
        kobo)
            local tuple="arm-kobo-linux-gnueabihf"
            cxx="$KOX_DIR/$tuple/bin/$tuple-g++"
            strip_bin="$KOX_DIR/$tuple/bin/$tuple-strip"
            arch_flags="-march=armv7-a -mtune=cortex-a8 -mfpu=neon -mthumb -mfloat-abi=hard"
            compat_cflags=""
            compat_cxxflags=""
            extra_ldflags=(-Wl,--fix-cortex-a8)
            max_glibc="2.12"
            max_glibcxx="3.4.33"
            max_cxxabi="1.3.15"
            ;;
        legacy)
            local tuple="arm-kindle-linux-gnueabi"
            cxx="$KOX_DIR/$tuple/bin/$tuple-g++"
            strip_bin="$KOX_DIR/$tuple/bin/$tuple-strip"
            arch_flags="-march=armv6j -mtune=arm1136jf-s -mfpu=vfp -marm -mfloat-abi=softfp"
            compat_cflags="-fno-stack-protector -U_FORTIFY_SOURCE -D_GNU_SOURCE -mno-unaligned-access"
            compat_cxxflags="-fno-threadsafe-statics"
            max_glibc="2.4"
            max_glibcxx="3.4.33"
            max_cxxabi="1.3.15"
            ;;
    esac

    if [ "$target" != "linux" ] && [ "$target" != "linux.riscv" ]; then
        if ! command -v "$cxx" >/dev/null 2>&1 || ! command -v "$strip_bin" >/dev/null 2>&1; then
            echo "Error: Toolchain '$cxx' not found. Run native/set-env.sh (or set KOX_DIR) first." >&2
            exit 1
        fi
    fi

    echo "========================================="
    echo "Building rapidjson.so for target: $target"
    echo "========================================="

    local tmp_so="$work/rapidjson_${target}.so"
    local my_ldflags="-Wl,--disable-new-dtags -Wl,-rpath,'\$\$ORIGIN' -Wl,-rpath,'\$\$ORIGIN/libs' -Wl,--build-id=none"
    if [ ${#extra_ldflags[@]} -gt 0 ]; then
        my_ldflags="${my_ldflags} ${extra_ldflags[*]}"
    fi

    if [ "$target" = "linux" ]; then
        bwrap --ro-bind "$JAMMY_ROOTFS_DIR" / \
            --dev /dev --proc /proc --tmpfs /tmp \
            --ro-bind "$inc_dir" /tmp/lua_inc \
            --bind "$work" /work --chdir /work \
            --unshare-pid --die-with-parent \
            --setenv PATH /usr/bin:/bin \
            make CXX="$cxx" \
                LUA_INC=/tmp/lua_inc \
                TARGET="/work/rapidjson_${target}.so" \
                LUA_RAPIDJSON_VERSION="$LUA_RAPIDJSON_VERSION" \
                MYCXXFLAGS="$arch_flags -ffile-prefix-map=/work=origin/base" \
                MYLDFLAGS="$my_ldflags"
    elif [ "$target" = "linux.riscv" ]; then
        rm -rf "$work/.lua_inc"
        cp -a "$inc_dir" "$work/.lua_inc"
        bwrap_run_in_work "$work" \
            make CXX="$cxx" \
                LUA_INC=/work/.lua_inc \
                TARGET="/work/rapidjson_${target}.so" \
                LUA_RAPIDJSON_VERSION="$LUA_RAPIDJSON_VERSION" \
                MYCXXFLAGS="$arch_flags -ffile-prefix-map=/work=origin/base" \
                MYLDFLAGS="$my_ldflags"
        bwrap_run_in_work "$work" \
            "$strip_bin" --strip-unneeded "/work/rapidjson_${target}.so"
        rm -rf "$work/.lua_inc"
    else
        make -C "$work" \
            CXX="$cxx" \
            LUA_INC="$inc_dir" \
            TARGET="$tmp_so" \
            LUA_RAPIDJSON_VERSION="$LUA_RAPIDJSON_VERSION" \
            MYCXXFLAGS="$arch_flags $compat_cflags $compat_cxxflags -ffile-prefix-map=${work}=origin/base" \
            MYLDFLAGS="$my_ldflags"
    fi
    if [ "$target" != "linux.riscv" ]; then
        "$strip_bin" --strip-unneeded "$tmp_so"
    fi

    verify_shared_lib "$target" "$tmp_so" "rapidjson.so" \
        "$max_glibc" "$max_glibcxx" "$max_cxxabi" luaopen_rapidjson

    local exported needed bad_needed
    exported="$(nm -D --defined-only "$tmp_so" | awk '$2 == "T" && $3 !~ /^_(init|fini)$/ {print $3}' | sort -u)"
    if [ "$exported" != "luaopen_rapidjson" ]; then
        echo "Error: Unexpected T exports in $tmp_so: $exported" >&2
        exit 1
    fi
    needed="$(readelf -d "$tmp_so" | grep -F '(NEEDED)' | sed -E 's/.*\[(.*)\]/\1/' | sort -u)"
    if [ "$target" = "linux.riscv" ]; then
        needed="$(grep -vxF 'ld-linux-riscv64-lp64d.so.1' <<< "$needed" || true)"
    fi
    bad_needed="$(grep -vxE 'libc\.so\.6|libgcc_s\.so\.1|libm\.so\.6|libstdc\+\+\.so\.6' <<< "$needed" || true)"
    if [ -n "$bad_needed" ]; then
        echo "Error: Unexpected NEEDED libraries in $tmp_so: $bad_needed" >&2
        exit 1
    fi

    install -m 755 "$tmp_so" "$REPO_ROOT/$target/common/rapidjson.so"
    echo "Target $target rapidjson.so built and verified successfully."
}

build_utf8proc_lua() {
    local target="$1"
    local inc_dir="$2"
    local cc strip_bin max_glibc
    local target_cflags=()
    local target_ldflags=()
    local use_noble_bwrap=0

    case "$target" in
        linux)
            cc="gcc"
            strip_bin="strip"
            target_cflags=(-mtune=generic -march=x86-64)
            max_glibc="2.35"
            ;;
        linux.riscv)
            require_noble_riscv64_toolchain
            cc="riscv64-linux-gnu-gcc"
            strip_bin="riscv64-linux-gnu-strip"
            target_cflags=(-march=rv64gc -mabi=lp64d)
            max_glibc="2.39"
            use_noble_bwrap=1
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

    if [ "$use_noble_bwrap" -eq 0 ]; then
        if ! command -v "$cc" >/dev/null 2>&1 || ! command -v "$strip_bin" >/dev/null 2>&1; then
            echo "Error: Toolchain '$cc' not found. Run native/set-env.sh (or set KOX_DIR) first." >&2
            exit 1
        fi
    fi

    echo "========================================="
    echo "Building libkoreader-utf8proc.so for target: $target"
    echo "========================================="

    local work_root="$TMP_DIR/utf8proc_lua_work_${target}"
    rm -rf "$work_root"
    mkdir -p "$work_root/inc" "$work_root/deps"
    cp -a "$inc_dir/." "$work_root/inc/"
    cp "$SCRIPT_DIR/utf8proc_lua.c" "$work_root/"
    cp "$REPO_ROOT/$target/libs/libutf8proc.so.3" "$work_root/deps/libutf8proc.so.3"

    local work_dir="$work_root"
    if [ "$use_noble_bwrap" -eq 1 ]; then
        work_dir="/work"
    fi
    local tmp_so="$work_root/libkoreader-utf8proc_${target}.so"
    local compile_cmd=(
        "$cc" -O3 -pipe -fomit-frame-pointer -DNDEBUG -fPIC -fvisibility=hidden -Wall -Wextra
        "${target_cflags[@]}"
        "-fmacro-prefix-map=${work_dir}=origin/base"
        "-I${work_dir}/inc"
        "${work_dir}/utf8proc_lua.c"
        "${work_dir}/deps/libutf8proc.so.3"
        -shared -Wl,-soname,libkoreader-utf8proc.so -Wl,-O1 -Wl,--as-needed
        -Wl,--disable-new-dtags '-Wl,-rpath,$ORIGIN' '-Wl,-rpath,$ORIGIN/libs'
        -Wl,--build-id=none "${target_ldflags[@]}"
        -o "${work_dir}/libkoreader-utf8proc_${target}.so"
    )
    if [ "$use_noble_bwrap" -eq 1 ]; then
        bwrap_run_in_work "$work_root" "${compile_cmd[@]}"
        bwrap_run_in_work "$work_root" "$strip_bin" --strip-unneeded "${work_dir}/libkoreader-utf8proc_${target}.so"
    else
        "${compile_cmd[@]}"
        "$strip_bin" --strip-unneeded "$tmp_so"
    fi

    verify_shared_lib "$target" "$tmp_so" "libkoreader-utf8proc.so" \
        "$max_glibc" "" "" luaopen_utf8proc
    verify_needed_libs "$target" "$tmp_so" "libc.so.6" "libutf8proc.so.3"

    install -m 755 "$tmp_so" "$REPO_ROOT/$target/libs/libkoreader-utf8proc.so"
    echo "Target $target libkoreader-utf8proc.so built and verified successfully."
}

prepare_lfs_sources() {
    local lfs_work="$1"
    local extract_dir="$TMP_DIR/lfs_extract"
    rm -rf "$lfs_work" "$extract_dir"
    mkdir -p "$lfs_work/inc" "$lfs_work/lfs" "$extract_dir"

    fetch_archive "$LUAJIT_ARCHIVE" "$LUAJIT_URL" "$LUAJIT_SHA256"
    fetch_archive "$KOREADER_BASE_ARCHIVE" "$KOREADER_BASE_URL" "$KOREADER_BASE_SHA256"
    fetch_archive "$LUAFILESYSTEM_ARCHIVE" "$LUAFILESYSTEM_URL" "$LUAFILESYSTEM_SHA256"

    tar -xzf "$SRC_CACHE_DIR/$LUAJIT_ARCHIVE" -C "$extract_dir"
    cp "$extract_dir"/LuaJIT-a4c064539ea931274d407e1249b4bb575424a0f4/src/{lua.h,lauxlib.h,lualib.h,luaconf.h} \
        "$lfs_work/inc/"

    tar -xzf "$SRC_CACHE_DIR/$LUAFILESYSTEM_ARCHIVE" -C "$extract_dir"
    cp -a "$extract_dir/luafilesystem-1_9_0/." "$lfs_work/lfs/"

    tar -xzf "$SRC_CACHE_DIR/$KOREADER_BASE_ARCHIVE" -C "$extract_dir" \
        "koreader-base-007ac6a81e2de4822c8df7ce57b8dbb06aa3b8ea/thirdparty/koreader-lfs/"
    local patch_dir="$extract_dir/koreader-base-007ac6a81e2de4822c8df7ce57b8dbb06aa3b8ea/thirdparty/koreader-lfs"
    patch -s --fuzz=0 --no-backup-if-mismatch -d "$lfs_work/lfs" -p1 < "$patch_dir/lfs-visibility.patch"
    patch -s --fuzz=0 --no-backup-if-mismatch -d "$lfs_work/lfs" -p1 < "$patch_dir/lfs-pushnumber-for-wide-types.patch"
    rm -rf "$extract_dir"
}

build_lfs() {
    local target="$1"
    local lfs_work="$2"
    local cc strip_bin max_glibc
    local target_cflags=()
    local target_ldflags=()
    local use_noble_bwrap=0

    case "$target" in
        linux)
            cc="gcc"
            strip_bin="strip"
            target_cflags=(-mtune=generic -march=x86-64)
            max_glibc="2.35"
            ;;
        linux.riscv)
            require_noble_riscv64_toolchain
            cc="riscv64-linux-gnu-gcc"
            strip_bin="riscv64-linux-gnu-strip"
            target_cflags=(-march=rv64gc -mabi=lp64d)
            max_glibc="2.39"
            use_noble_bwrap=1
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

    if [ "$use_noble_bwrap" -eq 0 ]; then
        if ! command -v "$cc" >/dev/null 2>&1 || ! command -v "$strip_bin" >/dev/null 2>&1; then
            echo "Error: Toolchain '$cc' not found. Run native/set-env.sh (or set KOX_DIR) first." >&2
            exit 1
        fi
    fi

    echo "========================================="
    echo "Building libkoreader-lfs.so for target: $target"
    echo "========================================="

    local work_dir="$lfs_work"
    if [ "$use_noble_bwrap" -eq 1 ]; then
        work_dir="/work"
    fi
    local out_name="libkoreader-lfs_${target}.so"
    local tmp_so="$lfs_work/$out_name"
    local compile_cmd=(
        "$cc" -O2 -pipe -fomit-frame-pointer -DNDEBUG -fPIC -fvisibility=hidden -Wall -Wextra
        "${target_cflags[@]}"
        "-ffile-prefix-map=${work_dir}=."
        "-I${work_dir}/inc" "-I${work_dir}/lfs/src"
        "${work_dir}/lfs/src/lfs.c"
        -shared -Wl,-soname,libkoreader-lfs.so -Wl,-O1 -Wl,--as-needed
        -Wl,--disable-new-dtags '-Wl,-rpath,$ORIGIN' '-Wl,-rpath,$ORIGIN/libs'
        -Wl,--build-id=none "${target_ldflags[@]}"
        -o "${work_dir}/${out_name}"
    )
    if [ "$use_noble_bwrap" -eq 1 ]; then
        bwrap_run_in_work "$lfs_work" "${compile_cmd[@]}"
        bwrap_run_in_work "$lfs_work" "$strip_bin" --strip-unneeded "${work_dir}/${out_name}"
    else
        "${compile_cmd[@]}"
        "$strip_bin" --strip-unneeded "$tmp_so"
    fi

    verify_shared_lib "$target" "$tmp_so" "libkoreader-lfs.so" \
        "$max_glibc" "" "" luaopen_lfs
    verify_needed_libs "$target" "$tmp_so" "libc.so.6"

    mkdir -p "$REPO_ROOT/$target/libs"
    install -m 755 "$tmp_so" "$REPO_ROOT/$target/libs/libkoreader-lfs.so"
    echo "Target $target libkoreader-lfs.so built and verified successfully."
}

if [ "$LFS_ONLY" -eq 1 ]; then
    LFS_WORK="$TMP_DIR/lfs"
    prepare_lfs_sources "$LFS_WORK"
    for TARGET in "${TARGETS[@]}"; do
        build_lfs "$TARGET" "$LFS_WORK"
    done
    exit 0
fi

if [ "$BLITBUFFER_ONLY" -eq 1 ]; then
    fetch_archive "$KOREADER_BASE_ARCHIVE" "$KOREADER_BASE_URL" "$KOREADER_BASE_SHA256"
    tar -xzf "$SRC_CACHE_DIR/$KOREADER_BASE_ARCHIVE" -C "$TMP_DIR" \
        "$KOREADER_BASE_DIR/blitbuffer.c" "$KOREADER_BASE_DIR/blitbuffer.h"
    BB_WORK="$TMP_DIR/blitbuffer"
    prepare_blitbuffer "$TMP_DIR/$KOREADER_BASE_DIR" "$BB_WORK"
    for TARGET in "${TARGETS[@]}"; do
        build_blitbuffer "$TARGET" "$BB_WORK"
    done
    exit 0
fi

if [ "$RAPIDJSON_ONLY" -eq 1 ]; then
    LUAJIT_INC="$TMP_DIR/luajit_inc"
    prepare_luajit_headers "$LUAJIT_INC"
    RJ_WORK="$TMP_DIR/rapidjson"
    fetch_rapidjson "$RJ_WORK"
    for TARGET in "${TARGETS[@]}"; do
        build_rapidjson "$TARGET" "$RJ_WORK" "$LUAJIT_INC"
    done
    exit 0
fi

UTF8PROC_INC="$TMP_DIR/utf8proc_inc"
prepare_utf8proc_lua_headers "$UTF8PROC_INC"
if [ "$UTF8PROC_LUA_ONLY" -eq 1 ]; then
    for TARGET in "${TARGETS[@]}"; do
        build_utf8proc_lua "$TARGET" "$UTF8PROC_INC"
    done
    exit 0
fi

RJ_WORK="$TMP_DIR/rapidjson"
fetch_rapidjson "$RJ_WORK"

STAGE2_WORK="$TMP_DIR/stage2"
prepare_stage2_sources "$STAGE2_WORK"
write_stage2_compile_script "$STAGE2_WORK/compile_stage2.sh"
BB_WORK="$TMP_DIR/blitbuffer"
prepare_blitbuffer "$STAGE2_WORK/koreader-base" "$BB_WORK"
cp "$BB_WORK/blitbuffer.h" "$STAGE2_WORK/src/blitbuffer.h"
for TARGET in "${TARGETS[@]}"; do
    build_blitbuffer "$TARGET" "$BB_WORK"
    build_stage2_target "$TARGET" "$STAGE2_WORK"
    build_utf8proc_lua "$TARGET" "$UTF8PROC_INC"
    build_rapidjson "$TARGET" "$RJ_WORK" "$UTF8PROC_INC"
done
