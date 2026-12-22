#!/bin/bash
set -euo pipefail
export LC_ALL=C

readonly SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"

source "$SCRIPT_DIR/../common.sh"

WAVE_M3A1=1
WAVE_M3A2=1
WAVE_M3B1=1
WAVE_M3B2=1
WAVE_M3C=1
WAVE_EXPLICIT=0
ONLY_LIB=""
TARGETS=()
for arg in "$@"; do
    case "$arg" in
        --m3a1|--m3a2|--m3b1|--m3b2|--m3c)
            if [ "$WAVE_EXPLICIT" -eq 0 ]; then
                WAVE_M3A1=0
                WAVE_M3A2=0
                WAVE_M3B1=0
                WAVE_M3B2=0
                WAVE_M3C=0
                WAVE_EXPLICIT=1
            fi
            case "$arg" in
                --m3a1) WAVE_M3A1=1 ;;
                --m3a2) WAVE_M3A2=1 ;;
                --m3b1) WAVE_M3B1=1 ;;
                --m3b2) WAVE_M3B2=1 ;;
                --m3c) WAVE_M3C=1 ;;
            esac
            ;;
        --only=*)
            ONLY_LIB="${arg#--only=}"
            case "$ONLY_LIB" in
                zlib|zstd|xxhash|utf8proc|sqlite|lpeg|rapidjson|luasocket|\
                freetype|harfbuzz|fribidi|jpeg|png|gif|webp|lodepng|nnsvg|\
                libressl|luasec|turbo|archive|zmq|czmq|\
                mupdf|leptonica|k2pdfopt|djvu|\
                dropbear|sdcv) ;;
                *)
                    echo "Error: Unknown library '$ONLY_LIB' for --only (expected: zlib, zstd, xxhash, utf8proc, sqlite, lpeg, rapidjson, luasocket, freetype, harfbuzz, fribidi, jpeg, png, gif, webp, lodepng, nnsvg, libressl, luasec, turbo, archive, zmq, czmq, mupdf, leptonica, k2pdfopt, djvu, dropbear, sdcv)" >&2
                    exit 1
                    ;;
            esac
            ;;
        linux.riscv)
            TARGETS+=("$arg")
            ;;
        *)
            echo "Error: Unknown argument '$arg' (expected: [--m3a1] [--m3a2] [--m3b1] [--m3b2] [--m3c] [--only=name] linux.riscv)" >&2
            exit 1
            ;;
    esac
done
if [ ${#TARGETS[@]} -eq 0 ]; then
    TARGETS=("linux.riscv")
fi
if [ -n "$ONLY_LIB" ]; then
    case "$ONLY_LIB" in
        zlib|zstd|xxhash|utf8proc|sqlite|lpeg|rapidjson|luasocket)
            [ "$WAVE_M3A1" -eq 1 ] || { echo "Error: Library '$ONLY_LIB' is excluded by selected wave flags" >&2; exit 1; }
            ;;
        freetype|harfbuzz|fribidi|jpeg|png|gif|webp|lodepng|nnsvg)
            [ "$WAVE_M3A2" -eq 1 ] || { echo "Error: Library '$ONLY_LIB' is excluded by selected wave flags" >&2; exit 1; }
            ;;
        libressl|luasec|turbo|archive|zmq|czmq)
            [ "$WAVE_M3B1" -eq 1 ] || { echo "Error: Library '$ONLY_LIB' is excluded by selected wave flags" >&2; exit 1; }
            ;;
        mupdf|leptonica|k2pdfopt|djvu)
            [ "$WAVE_M3B2" -eq 1 ] || { echo "Error: Library '$ONLY_LIB' is excluded by selected wave flags" >&2; exit 1; }
            ;;
        dropbear|sdcv)
            [ "$WAVE_M3C" -eq 1 ] || { echo "Error: Library '$ONLY_LIB' is excluded by selected wave flags" >&2; exit 1; }
            ;;
    esac
fi

readonly ZLIB_ARCHIVE="zlib-1.3.2.tar.xz"
readonly ZLIB_URL="https://github.com/madler/zlib/releases/download/v1.3.2/zlib-1.3.2.tar.xz"
readonly ZLIB_SHA256="d7a0654783a4da529d1bb793b7ad9c3318020af77667bcae35f95d0e42a792f3"

readonly ZSTD_ARCHIVE="zstd-1.5.7.tar.gz"
readonly ZSTD_URL="https://github.com/facebook/zstd/releases/download/v1.5.7/zstd-1.5.7.tar.gz"
readonly ZSTD_SHA256="eb33e51f49a15e023950cd7825ca74a4a2b43db8354825ac24fc1b7ee09e6fa3"

readonly XXHASH_ARCHIVE="xxHash-0.8.4.tar.gz"
readonly XXHASH_URL="https://github.com/Cyan4973/xxHash/archive/refs/tags/v0.8.4.tar.gz"
readonly XXHASH_SHA256="5738270935e7c3d38a79b3adf7c9692566ce7895a25f67de43ad52ab504acd32"

readonly SQLITE_ARCHIVE="sqlite-amalgamation-3540100.zip"
readonly SQLITE_URL="https://www.sqlite.org/2026/sqlite-amalgamation-3540100.zip"
readonly SQLITE_SHA256="0a9c8e34352dad46006aa82836d5383bff9dc6bc9ce5a60553c05aa30e6ad1f9"

readonly LPEG_ARCHIVE="lpeg-1.1.0.tar.gz"
readonly LPEG_URL="https://github.com/roberto-ieru/LPeg/archive/refs/tags/v1.1.0.tar.gz"
readonly LPEG_SHA256="89bcd56c6cb7d001c12fd2c0c486c06ca8283f8b58986f593d62cc26e1458de4"

readonly RAPIDJSON_ARCHIVE="lua-rapidjson-e84973356.tar.gz"
readonly RAPIDJSON_URL="https://github.com/NiLuJe/lua-rapidjson/archive/e84973356255bde06a70ce6263a3a0ef5c8f4ad4.tar.gz"
readonly RAPIDJSON_SHA256="77278c5f4fce05f82ceef3ab23a4cd2a078a601188e38a32b83a54dee5e49b72"

readonly LUASOCKET_ARCHIVE="luasocket-a3bcaed18.tar.gz"
readonly LUASOCKET_URL="https://github.com/lunarmodules/luasocket/archive/a3bcaed18cb6d69e6e2ae711c93dbe99c7a220bb.tar.gz"
readonly LUASOCKET_SHA256="000f740ccc257a2307e0d6d9f12d9280adfd58a7dbcc34b396ea4812ace61f6f"

readonly BROTLI_ARCHIVE="brotli-1.2.1.tar.gz"
readonly BROTLI_URL="https://github.com/google/brotli/archive/refs/tags/v1.2.1.tar.gz"
readonly BROTLI_SHA256="98d35d11a78dc453aebb7d10c3748f3f73ff78c8267c0dc697b8631f67bf7e8f"

readonly FREETYPE_ARCHIVE="freetype-2.15.0.tar.gz"
readonly FREETYPE_URL="https://github.com/freetype/freetype/archive/refs/tags/VER-2-15-0.tar.gz"
readonly FREETYPE_SHA256="87c7f1f8699b91e89f773f7dcfa505b044e1dae67f62a55d4e29c3afdcac4fb8"

readonly HARFBUZZ_ARCHIVE="harfbuzz-14.5.1.tar.xz"
readonly HARFBUZZ_URL="https://github.com/harfbuzz/harfbuzz/releases/download/14.5.1/harfbuzz-14.5.1.tar.xz"
readonly HARFBUZZ_SHA256="7e2fa4e8c7c98e8d8140671f5772542afaaa6acccfbd746506886b6d85f7f8d6"

readonly FRIBIDI_ARCHIVE="fribidi-1.0.17.tar.xz"
readonly FRIBIDI_URL="https://github.com/fribidi/fribidi/releases/download/v1.0.17/fribidi-1.0.17.tar.xz"
readonly FRIBIDI_SHA256="6949dcde27d41cebad1fd741fcafc36d55a1020d2d872d4a6eb3914caabbada2"

readonly LIBJPEG_TURBO_ARCHIVE="libjpeg-turbo-3.2.0.tar.gz"
readonly LIBJPEG_TURBO_URL="https://github.com/libjpeg-turbo/libjpeg-turbo/releases/download/3.2.0/libjpeg-turbo-3.2.0.tar.gz"
readonly LIBJPEG_TURBO_SHA256="6f30092cef9fb839779646608f4ee14ae3cbac989c47fa05e841b0841f09878e"

readonly LIBPNG_ARCHIVE="libpng-1.6.59.tar.gz"
readonly LIBPNG_URL="https://github.com/pnggroup/libpng/archive/refs/tags/v1.6.59.tar.gz"
readonly LIBPNG_SHA256="2540302a1844ad2b2b501977abecfa850f265f97b78f065a712ab4074a89f5b5"

readonly GIFLIB_ARCHIVE="giflib-6.1.3.tar.gz"
readonly GIFLIB_URL="https://ftp.osuosl.org/pub/blfs/conglomeration/giflib/giflib-6.1.3.tar.gz"
readonly GIFLIB_SHA256="b65b66b99f0424b93525f987386f22fc5efb9da2bfc92ad4a532249aaffbab0e"

readonly LIBWEBP_ARCHIVE="libwebp-1.6.0.tar.gz"
readonly LIBWEBP_URL="https://storage.googleapis.com/downloads.webmproject.org/releases/webp/libwebp-1.6.0.tar.gz"
readonly LIBWEBP_SHA256="e4ab7009bf0629fd11982d4c2aa83964cf244cffba7347ecd39019a9e38c4564"

readonly LODEPNG_ARCHIVE="lodepng-0b1d9ccfc.tar.gz"
readonly LODEPNG_URL="https://github.com/lvandeve/lodepng/archive/0b1d9ccfc2093e5d6620cd9a11d03ee6ff6705f5.tar.gz"
readonly LODEPNG_SHA256="d3efafbd2c938f834aa9ff764e93425fdf7f78e9f74e92285ff991b45708c72a"

readonly NANOSVG_ARCHIVE="nanosvg-ea6a6aca0.tar.gz"
readonly NANOSVG_URL="https://github.com/memononen/nanosvg/archive/ea6a6aca009422bba0dbad4c80df6e6ba0c82183.tar.gz"
readonly NANOSVG_SHA256="a6965458ab26a05bb396be2bdc409c71ab19efb493502d961f28d7845954ecc3"

readonly LIBRESSL_ARCHIVE="libressl-4.4.0.tar.gz"
readonly LIBRESSL_URL="https://github.com/libressl/portable/releases/download/v4.4.0/libressl-4.4.0.tar.gz"
readonly LIBRESSL_SHA256="7d02522ad5070b9adb32eb253ecabce181184a3750cf65abac0675ee908687c1"

readonly LUASEC_ARCHIVE="luasec-bf4770833.tar.gz"
readonly LUASEC_URL="https://github.com/lunarmodules/luasec/archive/bf4770833c0f1b3a45f116f2f29168d67d0ce7a0.tar.gz"
readonly LUASEC_SHA256="fed6844d9a939a0fb0f8198166674c5705dec949c4f67dc015e7986d90528f11"

readonly TURBO_ARCHIVE="turbo-2.1.5.tar.gz"
readonly TURBO_URL="https://github.com/kernelsauce/turbo/archive/refs/tags/v2.1.5.tar.gz"
readonly TURBO_SHA256="65b602ae0638bd14405567de999ef57e8d49f0c8ebfa3561952f4ae7242e9d0c"

readonly XZ_ARCHIVE="xz-5.8.4.tar.xz"
readonly XZ_URL="https://github.com/tukaani-project/xz/releases/download/v5.8.4/xz-5.8.4.tar.xz"
readonly XZ_SHA256="4ce24038fd4221e0d13bc1a2de7a4db56e90b92b3bf75321f6c14be73f65de4b"

readonly LIBARCHIVE_ARCHIVE="libarchive-3.8.10.tar.xz"
readonly LIBARCHIVE_URL="https://github.com/libarchive/libarchive/releases/download/v3.8.10/libarchive-3.8.10.tar.xz"
readonly LIBARCHIVE_SHA256="56cad765459d5ee25a3b761f90c47d99379d28297fbfb72d908880d6b875fb96"

readonly LIBZMQ_ARCHIVE="zeromq-4.3.5.tar.gz"
readonly LIBZMQ_URL="https://github.com/zeromq/libzmq/releases/download/v4.3.5/zeromq-4.3.5.tar.gz"
readonly LIBZMQ_SHA256="6653ef5910f17954861fe72332e68b03ca6e4d9c7160eb3a8de5a5a913bfab43"

readonly CZMQ_ARCHIVE="czmq-4.2.1.tar.gz"
readonly CZMQ_URL="https://github.com/zeromq/czmq/releases/download/v4.2.1/czmq-4.2.1.tar.gz"
readonly CZMQ_SHA256="5d720a204c2a58645d6f7643af15d563a712dad98c9d32c1ed913377daa6ac39"

readonly MINIZIP_ARCHIVE="minizip-aa4758bae.tar.gz"
readonly MINIZIP_URL="https://github.com/zlib-ng/minizip-ng/archive/aa4758baea16e9dc03583340e62b370ea1140df9.tar.gz"
readonly MINIZIP_SHA256="30e54b0a0745fd93026db5a9f229e137783d8c28a93b1ad5a820cf779254d06b"

readonly MUPDF_ARCHIVE="mupdf-1.27.2-source.tar.lz"
readonly MUPDF_URL="https://github.com/ArtifexSoftware/mupdf-downloads/releases/download/1.27.2/mupdf-1.27.2-source.tar.lz"
readonly MUPDF_SHA256="35049dcd0b1a541be2cca1eb4bbd6b41a51e0ed44799333b7bde4528461e2848"

readonly LEPTONICA_ARCHIVE="leptonica-1.87.0.tar.gz"
readonly LEPTONICA_URL="https://github.com/DanBloomberg/leptonica/archive/refs/tags/1.87.0.tar.gz"
readonly LEPTONICA_SHA256="fa2b40c5caea96d1bb93a97486262aed8731b69ce25a84a6bf5d25323e33f631"

readonly TESSERACT_ARCHIVE="tesseract-5.5.3.tar.gz"
readonly TESSERACT_URL="https://github.com/tesseract-ocr/tesseract/archive/refs/tags/5.5.3.tar.gz"
readonly TESSERACT_SHA256="9218e62793116d42a9f6d14cd9348518b27f382096eea3d0f2d1a24616bb5884"

readonly LIBK2PDFOPT_ARCHIVE="libk2pdfopt-64aa9ccfc.tar.gz"
readonly LIBK2PDFOPT_URL="https://github.com/koreader/libk2pdfopt/archive/64aa9ccfcd55921c596458cb8a7197339d5f32c3.tar.gz"
readonly LIBK2PDFOPT_SHA256="1abe325dc5710e3800407f2a5a25ad91ad326f5d5ed45e8f06094e2db41749a5"

readonly DJVULIBRE_ARCHIVE="djvulibre-69935aa3e.tar.gz"
readonly DJVULIBRE_URL="https://gitlab.com/koreader/djvulibre/-/archive/69935aa3e82bc47623e10c4833d5044939e75474/djvulibre-69935aa3e82bc47623e10c4833d5044939e75474.tar.gz"
readonly DJVULIBRE_SHA256="227514290cc2f6a6f405a0ae4841011442d7028452a90472299833ff472aed0b"

readonly DROPBEAR_ARCHIVE="dropbear-2026.94.tar.gz"
readonly DROPBEAR_URL="https://github.com/mkj/dropbear/archive/refs/tags/DROPBEAR_2026.94.tar.gz"
readonly DROPBEAR_SHA256="827d3f6e510e7554ee18d5c6a00dfee1a6a555559495e65e2e8f8d41c79eed84"

readonly GLIB_ARCHIVE="glib-2.82.1.tar.xz"
readonly GLIB_URL="https://download.gnome.org/sources/glib/2.82/glib-2.82.1.tar.xz"
readonly GLIB_SHA256="478634440bf52ee4ec4428d558787398c0be6b043c521beb308334b3db4489a6"

readonly SDCV_ARCHIVE="sdcv-0.5.5-24-ga4ab0d4.tar.gz"
readonly SDCV_URL="https://github.com/Dushistov/sdcv/archive/v0.5.5-24-ga4ab0d4.tar.gz"
readonly SDCV_SHA256="c35e66a6d71eca9adf5168486fac6ee8d50bc67ba27ebf2e9324acfcbc07afdb"

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

setup_target_toolchain() {
    local target="$1"
    case "$target" in
        linux.riscv)
            require_noble_riscv64_toolchain
            TARGET_CC="riscv64-linux-gnu-gcc"
            TARGET_CXX="riscv64-linux-gnu-g++"
            TARGET_AR="riscv64-linux-gnu-ar"
            TARGET_LD="riscv64-linux-gnu-ld"
            TARGET_STRIP="riscv64-linux-gnu-strip"
            TARGET_ARCH_FLAGS=(-march=rv64gc -mabi=lp64d)
            TARGET_MAX_GLIBC="2.39"
            TARGET_MAX_GLIBCXX="3.4.32"
            TARGET_MAX_CXXABI="1.3.14"
            ;;
    esac
}

prepare_base_patches() {
    local dest="$1"
    fetch_archive "$KOREADER_BASE_ARCHIVE" "$KOREADER_BASE_URL" "$KOREADER_BASE_SHA256"
    rm -rf "$dest"
    mkdir -p "$dest"
    tar -xzf "$SRC_CACHE_DIR/$KOREADER_BASE_ARCHIVE" -C "$dest" \
        "$KOREADER_BASE_DIR/thirdparty"
    mv "$dest/$KOREADER_BASE_DIR/thirdparty"/* "$dest/"
    rmdir "$dest/$KOREADER_BASE_DIR/thirdparty" "$dest/$KOREADER_BASE_DIR"
}

prepare_lua_headers() {
    local inc_dir="$1"
    local extract_dir="$TMP_DIR/lua_hdr_extract"
    rm -rf "$inc_dir" "$extract_dir"
    mkdir -p "$inc_dir" "$extract_dir"
    fetch_archive "$LUAJIT_ARCHIVE" "$LUAJIT_URL" "$LUAJIT_SHA256"
    tar -xzf "$SRC_CACHE_DIR/$LUAJIT_ARCHIVE" -C "$extract_dir"
    cp "$extract_dir"/LuaJIT-a4c064539ea931274d407e1249b4bb575424a0f4/src/{lua.h,lauxlib.h,lualib.h,luaconf.h} \
        "$inc_dir/"
    cat > "$inc_dir/lua.hpp" <<'EOF'
extern "C" {
#include "lua.h"
#include "lauxlib.h"
#include "lualib.h"
}
EOF
    rm -rf "$extract_dir"
}

compile_c_objs() {
    local work_root="$1"
    local compiler="$2"
    local extra_cflags_str="$3"
    local prefix="$4"
    shift 4
    local srcs=("$@")

    local extra_cflags=()
    read -r -a extra_cflags <<< "$extra_cflags_str"

    mkdir -p "$work_root/objs"

    local jobs
    jobs="$(nproc 2>/dev/null || echo 4)"
    local pids=()
    local idx=0
    local src obj
    for src in "${srcs[@]}"; do
        obj="objs/${prefix}$(printf '%03d_%s' "$idx" "$(basename "${src%.*}.o")")"
        idx=$((idx + 1))
        bwrap_run_in_work "$work_root" "$compiler" \
            -O3 -pipe -fomit-frame-pointer -DNDEBUG -fdata-sections -ffunction-sections -fPIC \
            "${TARGET_ARCH_FLAGS[@]}" \
            "-ffile-prefix-map=/work=." \
            "${extra_cflags[@]}" \
            -c "$src" -o "$obj" &
        pids+=($!)
        if [ "${#pids[@]}" -ge "$jobs" ]; then
            for p in "${pids[@]}"; do wait "$p"; done
            pids=()
        fi
    done
    for p in "${pids[@]}"; do wait "$p"; done
}

link_shared_objs() {
    local work_root="$1"
    local compiler="$2"
    local out_rel="$3"
    local soname="$4"
    local extra_ldflags_str="$5"
    shift 5
    local objs=("$@")

    local extra_ldflags=()
    read -r -a extra_ldflags <<< "$extra_ldflags_str"
    mkdir -p "$(dirname "$work_root/$out_rel")"

    local soname_flag=()
    if [ -n "$soname" ]; then
        soname_flag=("-Wl,-soname,$soname")
    fi

    bwrap_run_in_work "$work_root" "$compiler" \
        -shared "${soname_flag[@]}" \
        -Wl,-O1 -Wl,--as-needed -Wl,--gc-sections \
        -Wl,--disable-new-dtags '-Wl,-rpath,$ORIGIN' '-Wl,-rpath,$ORIGIN/libs' \
        -Wl,--build-id=none \
        "${objs[@]}" \
        "${extra_ldflags[@]}" \
        -o "$out_rel"
    bwrap_run_in_work "$work_root" "$TARGET_STRIP" --strip-unneeded "$out_rel"
}

compile_and_link_c_objs() {
    local work_root="$1"
    local compiler="$2"
    local out_rel="$3"
    local soname="$4"
    local extra_cflags_str="$5"
    local extra_ldflags_str="$6"
    shift 6
    rm -rf "$work_root/objs"
    compile_c_objs "$work_root" "$compiler" "$extra_cflags_str" "" "$@"
    local objs=()
    local f
    for f in "$work_root"/objs/*.o; do
        objs+=("objs/$(basename "$f")")
    done
    link_shared_objs "$work_root" "$compiler" "$out_rel" "$soname" "$extra_ldflags_str" "${objs[@]}"
}

_install_verified_elf() {
    local kind="$1"
    local target="$2"
    local src_elf="$3"
    local dest_rel="$4"
    local soname="$5"
    local max_glibcxx="$6"
    local max_cxxabi="$7"
    local needed_csv="$8"
    shift 8

    if [ "$kind" = "exec" ]; then
        verify_executable "$target" "$src_elf" \
            "$TARGET_MAX_GLIBC" "$max_glibcxx" "$max_cxxabi"
    else
        verify_shared_lib "$target" "$src_elf" "$soname" \
            "$TARGET_MAX_GLIBC" "$max_glibcxx" "$max_cxxabi" "$@"
    fi
    local needed_arr=()
    IFS=',' read -r -a needed_arr <<< "$needed_csv"
    verify_needed_libs "$target" "$src_elf" "${needed_arr[@]}"

    mkdir -p "$REPO_ROOT/$target/$(dirname "$dest_rel")"
    install -m 755 "$src_elf" "$REPO_ROOT/$target/$dest_rel"
    echo "Target $target $dest_rel built and verified successfully."
}

install_verified_lib() {
    _install_verified_elf "lib" "$@"
}

install_verified_exec() {
    local target="$1"
    local src_bin="$2"
    local dest_rel="$3"
    shift 3
    _install_verified_elf "exec" "$target" "$src_bin" "$dest_rel" "" "$@"
}

write_cmake_toolchain() {
    local work_root="$1"
    local extra_cxx_flags="${2:-}"
    local linker_flags="-Wl,-O1 -Wl,--as-needed -Wl,--gc-sections -Wl,--disable-new-dtags -Wl,--build-id=none"
    cat > "$work_root/toolchain.cmake" <<CMAKE_EOF
set(CMAKE_SYSTEM_NAME Linux)
set(CMAKE_SYSTEM_PROCESSOR riscv64)
set(CMAKE_C_COMPILER /usr/bin/$TARGET_CC)
set(CMAKE_CXX_COMPILER /usr/bin/$TARGET_CXX)
set(CMAKE_AR /usr/bin/$TARGET_AR)
set(CMAKE_RANLIB /usr/bin/riscv64-linux-gnu-ranlib)
set(CMAKE_STRIP /usr/bin/$TARGET_STRIP)
set(CMAKE_C_FLAGS_INIT "-O3 -pipe -fomit-frame-pointer -DNDEBUG -fdata-sections -ffunction-sections ${TARGET_ARCH_FLAGS[*]} -fPIC -ffile-prefix-map=/work=.")
set(CMAKE_CXX_FLAGS_INIT "-O3 -pipe -fomit-frame-pointer -DNDEBUG -fdata-sections -ffunction-sections ${TARGET_ARCH_FLAGS[*]} -fPIC -ffile-prefix-map=/work=. ${extra_cxx_flags}")
set(CMAKE_SHARED_LINKER_FLAGS_INIT "${linker_flags}")
set(CMAKE_EXE_LINKER_FLAGS_INIT "${linker_flags}")
set(CMAKE_SKIP_BUILD_RPATH FALSE)
set(CMAKE_BUILD_WITH_INSTALL_RPATH TRUE)
set(CMAKE_INSTALL_RPATH "\\\$ORIGIN:\\\$ORIGIN/libs")
set(CMAKE_INSTALL_RPATH_USE_LINK_PATH FALSE)
set(CMAKE_FIND_ROOT_PATH /work/stage)
set(CMAKE_PREFIX_PATH /work/stage)
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE ONLY)
CMAKE_EOF
}

run_cmake_build() {
    local work_root="$1"
    local src_rel="$2"
    local build_rel="$3"
    local prefix_rel="$4"
    shift 4

    local jobs
    jobs="$(nproc 2>/dev/null || echo 4)"
    bwrap_run_in_work "$work_root" env \
        PKG_CONFIG_LIBDIR="/work/${prefix_rel}/lib/pkgconfig" \
        PKG_CONFIG_SYSROOT_DIR="" \
        cmake -S "$src_rel" -B "$build_rel" -G "Unix Makefiles" \
        -DCMAKE_TOOLCHAIN_FILE=/work/toolchain.cmake \
        -DCMAKE_INSTALL_PREFIX="/work/${prefix_rel}" \
        -DCMAKE_INSTALL_LIBDIR=lib \
        -DCMAKE_BUILD_TYPE=Release \
        "$@"
    bwrap_run_in_work "$work_root" cmake --build "$build_rel" -j"$jobs"
    bwrap_run_in_work "$work_root" cmake --install "$build_rel"
}

stage_zlib_dep() {
    local target="$1"
    local stage_dir="$2"
    local lib_path="$REPO_ROOT/$target/libs/libz.so.1"
    if [ ! -f "$lib_path" ]; then
        echo "Error: Missing prerequisite $lib_path (build zlib first)" >&2
        exit 1
    fi
    local ext_dir="$TMP_DIR/zlib_hdr_stage"
    rm -rf "$ext_dir"
    mkdir -p "$stage_dir/lib/pkgconfig" "$stage_dir/include" "$ext_dir"
    fetch_archive "$ZLIB_ARCHIVE" "$ZLIB_URL" "$ZLIB_SHA256"
    tar -xJf "$SRC_CACHE_DIR/$ZLIB_ARCHIVE" --strip-components=1 -C "$ext_dir" \
        zlib-1.3.2/zlib.h zlib-1.3.2/zconf.h
    cp "$ext_dir"/{zlib.h,zconf.h} "$stage_dir/include/"
    cp "$lib_path" "$stage_dir/lib/libz.so.1"
    cat > "$stage_dir/lib/pkgconfig/zlib.pc" <<'PC_EOF'
prefix=/work/stage
libdir=${prefix}/lib
includedir=${prefix}/include

Name: zlib
Description: zlib compression library
Version: 1.3.2
Libs: -L${libdir} -lz
Cflags: -I${includedir}
PC_EOF
    rm -rf "$ext_dir"
}

stage_libressl_dep() {
    local target="$1"
    local stage_dir="$2"
    local crypto_lib="$REPO_ROOT/$target/libs/libcrypto.so.57"
    local ssl_lib="$REPO_ROOT/$target/libs/libssl.so.60"
    if [ ! -f "$crypto_lib" ] || [ ! -f "$ssl_lib" ]; then
        echo "Error: Missing prerequisite libressl libraries in $REPO_ROOT/$target/libs (build libressl first)" >&2
        exit 1
    fi
    mkdir -p "$stage_dir/lib" "$stage_dir/include/openssl"
    fetch_archive "$LIBRESSL_ARCHIVE" "$LIBRESSL_URL" "$LIBRESSL_SHA256"
    tar -xzf "$SRC_CACHE_DIR/$LIBRESSL_ARCHIVE" --strip-components=3 -C "$stage_dir/include/openssl" \
        "libressl-4.4.0/include/openssl"
    cp "$crypto_lib" "$stage_dir/lib/libcrypto.so.57"
    cp "$ssl_lib" "$stage_dir/lib/libssl.so.60"
}

stage_png_dep() {
    local target="$1"
    local work_root="$2"
    local png_lib="$REPO_ROOT/$target/libs/libpng16.so.16"
    if [ ! -f "$png_lib" ]; then
        echo "Error: Missing prerequisite $png_lib (build png first)" >&2
        exit 1
    fi
    stage_zlib_dep "$target" "$work_root/stage"
    mkdir -p "$work_root/png_src" "$work_root/stage/include/libpng16" "$work_root/stage/lib/pkgconfig"
    fetch_archive "$LIBPNG_ARCHIVE" "$LIBPNG_URL" "$LIBPNG_SHA256"
    tar -xzf "$SRC_CACHE_DIR/$LIBPNG_ARCHIVE" --strip-components=1 -C "$work_root/png_src"
    bwrap_run_in_work "$work_root" cmake -S png_src -B png_cfg -G "Unix Makefiles" \
        -DCMAKE_TOOLCHAIN_FILE=/work/toolchain.cmake \
        -DCMAKE_INSTALL_PREFIX=/work/stage \
        -DCMAKE_INSTALL_LIBDIR=lib \
        -DCMAKE_BUILD_TYPE=Release \
        -DPNG_DEBUG_POSTFIX= \
        -DPNG_FRAMEWORK=FALSE \
        -DPNG_HARDWARE_OPTIMIZATIONS=OFF \
        -DPNG_SHARED=ON \
        -DPNG_STATIC=OFF \
        -DPNG_TESTS=FALSE \
        -DPNG_TOOLS=FALSE \
        -DZLIB_LIBRARY=/work/stage/lib/libz.so.1 \
        -DZLIB_INCLUDE_DIR=/work/stage/include
    bwrap_run_in_work "$work_root" cmake --build png_cfg --target png_genfiles
    cp "$work_root/png_src"/{png.h,pngconf.h} "$work_root/png_cfg/pnglibconf.h" "$work_root/stage/include/"
    cp "$work_root/png_src"/{png.h,pngconf.h} "$work_root/png_cfg/pnglibconf.h" "$work_root/stage/include/libpng16/"
    cp "$work_root/png_cfg/libpng.pc" "$work_root/stage/lib/pkgconfig/"
    cp "$png_lib" "$work_root/stage/lib/libpng16.so.16"
    rm -rf "$work_root/png_src" "$work_root/png_cfg"
}

stage_jpeg_dep() {
    local target="$1"
    local work_root="$2"
    local patches_dir="$3"
    local jpeg_lib="$REPO_ROOT/$target/libs/libjpeg.so.8"
    if [ ! -f "$jpeg_lib" ]; then
        echo "Error: Missing prerequisite $jpeg_lib (build jpeg first)" >&2
        exit 1
    fi
    mkdir -p "$work_root/jpeg_src" "$work_root/stage/include" "$work_root/stage/lib/pkgconfig"
    fetch_archive "$LIBJPEG_TURBO_ARCHIVE" "$LIBJPEG_TURBO_URL" "$LIBJPEG_TURBO_SHA256"
    tar -xzf "$SRC_CACHE_DIR/$LIBJPEG_TURBO_ARCHIVE" --strip-components=1 -C "$work_root/jpeg_src"
    local p
    for p in no_cmake_rpath_shenanigans.patch no_12_or_16_bits_precision.patch \
             no_simdcoverage_exe.patch no_other_image_formats_except_bmp.patch; do
        patch -s --fuzz=0 --no-backup-if-mismatch -d "$work_root/jpeg_src" -p1 < "$patches_dir/libjpeg-turbo/$p"
    done
    bwrap_run_in_work "$work_root" cmake -S jpeg_src -B jpeg_cfg -G "Unix Makefiles" \
        -DCMAKE_TOOLCHAIN_FILE=/work/toolchain.cmake \
        -DCMAKE_INSTALL_PREFIX=/work/stage \
        -DCMAKE_INSTALL_LIBDIR=lib \
        -DCMAKE_BUILD_TYPE=Release \
        -DENABLE_SHARED=ON \
        -DENABLE_STATIC=OFF \
        -DWITH_JPEG8=ON \
        -DWITH_TESTS=OFF \
        -DWITH_TOOLS=OFF \
        -DREQUIRE_SIMD=OFF \
        -DWITH_SIMD=OFF \
        -DBUILD=20240508
    cp "$work_root/jpeg_src/src"/{jpeglib.h,jmorecfg.h,jerror.h} "$work_root/jpeg_cfg/jconfig.h" \
        "$work_root/stage/include/"
    cp "$work_root/jpeg_cfg/pkgscripts/libjpeg.pc" "$work_root/stage/lib/pkgconfig/"
    cp "$jpeg_lib" "$work_root/stage/lib/libjpeg.so.8"
    rm -rf "$work_root/jpeg_src" "$work_root/jpeg_cfg"
}

generate_linker_exports() {
    local work_root="$1"
    local name="$2"
    local cdecl_file="$3"
    fetch_archive "$KOREADER_BASE_ARCHIVE" "$KOREADER_BASE_URL" "$KOREADER_BASE_SHA256"
    tar -xzf "$SRC_CACHE_DIR/$KOREADER_BASE_ARCHIVE" --strip-components=2 -C "$work_root" \
        "$KOREADER_BASE_DIR/utils/gen_linker_exports.sh" "$KOREADER_BASE_DIR/ffi-cdecl/$cdecl_file"
    bwrap_run_in_work "$work_root" bash /work/gen_linker_exports.sh \
        "/usr/bin/$TARGET_LD" "/work/${name}.link_args" "/work/${name}.link_exports" "/work/$cdecl_file"
}

compile_leptonica() {
    local target="$1"
    local patches_dir="$2"
    local work_root="$3"
    local mode="${4:-build}"
    mkdir -p "$work_root/lept_src"
    write_cmake_toolchain "$work_root"
    stage_png_dep "$target" "$work_root"
    fetch_archive "$LEPTONICA_ARCHIVE" "$LEPTONICA_URL" "$LEPTONICA_SHA256"
    tar -xzf "$SRC_CACHE_DIR/$LEPTONICA_ARCHIVE" --strip-components=1 -C "$work_root/lept_src"
    patch -s --fuzz=0 --no-backup-if-mismatch -d "$work_root/lept_src" -p1 < "$patches_dir/leptonica/cmake_tweaks.patch"
    patch -s --fuzz=0 --no-backup-if-mismatch -d "$work_root/lept_src" -p1 < "$patches_dir/leptonica/no_messing_with_debug_flags.patch"

    local lept_args=(
        -DBUILD_SHARED_LIBS=ON
        -DBUILD_PROG=FALSE
        -DSTRICT_CONF=TRUE
        -DENABLE_PNG=TRUE
        -DENABLE_ZLIB=TRUE
        -DENABLE_GIF=FALSE
        -DENABLE_JPEG=FALSE
        -DENABLE_OPENJPEG=FALSE
        -DENABLE_TIFF=FALSE
        -DENABLE_WEBP=FALSE
        -DZLIB_LIBRARY=/work/stage/lib/libz.so.1
        -DZLIB_INCLUDE_DIR=/work/stage/include
        -DPNG_LIBRARY=/work/stage/lib/libpng16.so.16
        -DPNG_PNG_INCLUDE_DIR=/work/stage/include
    )
    if [ "$mode" = "headers_only" ]; then
        bwrap_run_in_work "$work_root" env \
            PKG_CONFIG_LIBDIR="/work/stage/lib/pkgconfig" \
            PKG_CONFIG_SYSROOT_DIR="" \
            cmake -S lept_src -B lept_build -G "Unix Makefiles" \
            -DCMAKE_TOOLCHAIN_FILE=/work/toolchain.cmake \
            -DCMAKE_INSTALL_PREFIX=/work/stage \
            -DCMAKE_INSTALL_LIBDIR=lib \
            -DCMAKE_BUILD_TYPE=Release \
            "${lept_args[@]}"
        mkdir -p "$work_root/stage/include/leptonica"
        cp "$work_root"/lept_src/src/*.h "$work_root/lept_build/src/endianness.h" \
            "$work_root/stage/include/leptonica/"
        rm -rf "$work_root/lept_src" "$work_root/lept_build"
    else
        run_cmake_build "$work_root" "lept_src" "lept_build" "stage" "${lept_args[@]}"
    fi
}

_strip_and_install_verified_elf() {
    local kind="$1"
    local target="$2"
    local work_root="$3"
    local rel_elf="$4"
    shift 4
    bwrap_run_in_work "$work_root" "$TARGET_STRIP" --strip-unneeded "$rel_elf"
    if [ "$kind" = "exec" ]; then
        install_verified_exec "$target" "$work_root/$rel_elf" "$@"
    else
        install_verified_lib "$target" "$work_root/$rel_elf" "$@"
    fi
}

strip_and_install_verified_lib() {
    _strip_and_install_verified_elf "lib" "$@"
}

strip_and_install_verified_exec() {
    _strip_and_install_verified_elf "exec" "$@"
}

build_zlib() {
    local target="$1"
    local work="$TMP_DIR/zlib_${target}"
    rm -rf "$work"
    mkdir -p "$work"
    fetch_archive "$ZLIB_ARCHIVE" "$ZLIB_URL" "$ZLIB_SHA256"
    tar -xJf "$SRC_CACHE_DIR/$ZLIB_ARCHIVE" --strip-components=1 -C "$work"

    local srcs=(
        adler32.c compress.c crc32.c deflate.c gzclose.c gzlib.c
        gzread.c gzwrite.c infback.c inffast.c inflate.c inftrees.c
        trees.c uncompr.c zutil.c
    )
    compile_and_link_c_objs "$work" "$TARGET_CC" "libz.so.1" "libz.so.1" \
        "-DHAVE_UNISTD_H -DHAVE_STDARG_H -D_LARGEFILE64_SOURCE=1 -I." \
        "-Wl,--version-script,zlib.map" \
        "${srcs[@]}"
    install_verified_lib "$target" "$work/libz.so.1" "libs/libz.so.1" "libz.so.1" \
        "" "" "libc.so.6" zlibVersion compress2 inflate uncompress
}

build_zstd() {
    local target="$1"
    local work="$TMP_DIR/zstd_${target}"
    rm -rf "$work"
    mkdir -p "$work"
    fetch_archive "$ZSTD_ARCHIVE" "$ZSTD_URL" "$ZSTD_SHA256"
    tar -xzf "$SRC_CACHE_DIR/$ZSTD_ARCHIVE" --strip-components=1 -C "$work"

    local srcs=()
    local f
    for f in "$work"/lib/common/*.c "$work"/lib/compress/*.c "$work"/lib/decompress/*.c "$work"/lib/dictBuilder/*.c; do
        srcs+=("${f#"$work/"}")
    done
    compile_and_link_c_objs "$work" "$TARGET_CC" "libzstd.so.1" "libzstd.so.1" \
        "-DZSTD_DISABLE_ASM -DZSTD_LEGACY_SUPPORT=0 -Ilib -Ilib/common" \
        "" \
        "${srcs[@]}"
    install_verified_lib "$target" "$work/libzstd.so.1" "libs/libzstd.so.1" "libzstd.so.1" \
        "" "" "libc.so.6" ZSTD_versionString ZSTD_compress ZSTD_decompress
}

build_xxhash() {
    local target="$1"
    local work="$TMP_DIR/xxhash_${target}"
    rm -rf "$work"
    mkdir -p "$work"
    fetch_archive "$XXHASH_ARCHIVE" "$XXHASH_URL" "$XXHASH_SHA256"
    tar -xzf "$SRC_CACHE_DIR/$XXHASH_ARCHIVE" --strip-components=1 -C "$work"

    compile_and_link_c_objs "$work" "$TARGET_CC" "libxxhash.so.0" "libxxhash.so.0" \
        "-I." "" "xxhash.c"
    install_verified_lib "$target" "$work/libxxhash.so.0" "libs/libxxhash.so.0" "libxxhash.so.0" \
        "" "" "libc.so.6" XXH_versionNumber XXH64 XXH3_64bits
}

build_utf8proc() {
    local target="$1"
    local work="$TMP_DIR/utf8proc_${target}"
    rm -rf "$work"
    mkdir -p "$work"
    fetch_archive "$UTF8PROC_ARCHIVE" "$UTF8PROC_URL" "$UTF8PROC_SHA256"
    tar -xzf "$SRC_CACHE_DIR/$UTF8PROC_ARCHIVE" --strip-components=1 -C "$work"

    compile_and_link_c_objs "$work" "$TARGET_CC" "libutf8proc.so.3" "libutf8proc.so.3" \
        "-DUTF8PROC_EXPORTS -I." "" "utf8proc.c"
    install_verified_lib "$target" "$work/libutf8proc.so.3" "libs/libutf8proc.so.3" "libutf8proc.so.3" \
        "" "" "libc.so.6" utf8proc_version utf8proc_NFC utf8proc_map
}

build_sqlite() {
    local target="$1"
    local work="$TMP_DIR/sqlite_${target}"
    local ext_dir="$TMP_DIR/sqlite_ext_${target}"
    rm -rf "$work" "$ext_dir"
    mkdir -p "$work" "$ext_dir"
    fetch_archive "$SQLITE_ARCHIVE" "$SQLITE_URL" "$SQLITE_SHA256"
    python3 -m zipfile -e "$SRC_CACHE_DIR/$SQLITE_ARCHIVE" "$ext_dir"
    mv "$ext_dir"/sqlite-amalgamation-*/* "$work/"
    rm -rf "$ext_dir"

    local defs=(
        -D_GNU_SOURCE -D_REENTRANT
        -DHAVE_INTTYPES_H -DHAVE_STDINT_H -DHAVE_FDATASYNC
        -DHAVE_GMTIME_R -DHAVE_LOCALTIME_R -DHAVE_POSIX_FALLOCATE
        -DHAVE_STRCHRNUL -DHAVE_STRERROR_R -DHAVE_USLEEP
        -DSQLITE_DEFAULT_MEMSTATUS=0 -DSQLITE_DEFAULT_WAL_SYNCHRONOUS=1
        -DSQLITE_DQS=0 -DSQLITE_ENABLE_FTS5 -DSQLITE_ENABLE_MATH_FUNCTIONS
        -DSQLITE_LIKE_DOESNT_MATCH_BLOBS -DSQLITE_MAX_EXPR_DEPTH=0
        -DSQLITE_OMIT_COMPLETE -DSQLITE_OMIT_DECLTYPE -DSQLITE_OMIT_DEPRECATED
        -DSQLITE_OMIT_DESERIALIZE -DSQLITE_OMIT_EXPLAIN
        -DSQLITE_OMIT_LOAD_EXTENSION=1 -DSQLITE_OMIT_PROGRESS_CALLBACK
        -DSQLITE_OMIT_SHARED_CACHE -DSQLITE_OMIT_TCL_VARIABLE
        -DSQLITE_OMIT_TRACE -DSQLITE_OMIT_UTF16
        -DSQLITE_STRICT_SUBTYPE=1 -DSQLITE_THREADSAFE=1 -DSQLITE_USE_ALLOCA
        -I.
    )
    compile_and_link_c_objs "$work" "$TARGET_CC" "libsqlite3.so.0" "libsqlite3.so.0" \
        "${defs[*]}" "-lm -lpthread" "sqlite3.c"
    install_verified_lib "$target" "$work/libsqlite3.so.0" "libs/libsqlite3.so.0" "libsqlite3.so.0" \
        "" "" "libc.so.6,libm.so.6" sqlite3_libversion sqlite3_open_v2 sqlite3_prepare_v2 sqlite3_step
}

build_lpeg() {
    local target="$1"
    local patches_dir="$2"
    local lua_inc="$3"
    local work="$TMP_DIR/lpeg_${target}"
    rm -rf "$work"
    mkdir -p "$work/lua_inc"
    cp -a "$lua_inc/." "$work/lua_inc/"
    fetch_archive "$LPEG_ARCHIVE" "$LPEG_URL" "$LPEG_SHA256"
    tar -xzf "$SRC_CACHE_DIR/$LPEG_ARCHIVE" --strip-components=1 -C "$work"
    patch -s --fuzz=0 --no-backup-if-mismatch -d "$work" -p1 < "$patches_dir/lpeg/luajit.patch"

    compile_and_link_c_objs "$work" "$TARGET_CC" "lpeg.so" "" \
        "-std=c99 -Ilua_inc" "" \
        lpcap.c lpcode.c lpcset.c lpprint.c lptree.c lpvm.c
    install_verified_lib "$target" "$work/lpeg.so" "common/lpeg.so" "" \
        "" "" "libc.so.6" luaopen_lpeg
}

build_rapidjson() {
    local target="$1"
    local lua_inc="$2"
    local work="$TMP_DIR/rapidjson_${target}"
    rm -rf "$work"
    mkdir -p "$work/lua_inc"
    cp -a "$lua_inc/." "$work/lua_inc/"
    fetch_archive "$RAPIDJSON_ARCHIVE" "$RAPIDJSON_URL" "$RAPIDJSON_SHA256"
    tar -xzf "$SRC_CACHE_DIR/$RAPIDJSON_ARCHIVE" --strip-components=1 -C "$work"

    compile_and_link_c_objs "$work" "$TARGET_CXX" "rapidjson.so" "" \
        "-std=c++11 -Wall -Ilua_inc -Irapidjson/include" "-lm" \
        src/Document.cpp src/Schema.cpp src/rapidjson.cpp src/values.cpp
    install_verified_lib "$target" "$work/rapidjson.so" "common/rapidjson.so" "" \
        "$TARGET_MAX_GLIBCXX" "$TARGET_MAX_CXXABI" \
        "libc.so.6,libgcc_s.so.1,libm.so.6,libstdc++.so.6" luaopen_rapidjson
}

build_luasocket() {
    local target="$1"
    local patches_dir="$2"
    local lua_inc="$3"
    local work="$TMP_DIR/luasocket_${target}"
    rm -rf "$work"
    mkdir -p "$work/lua_inc"
    cp -a "$lua_inc/." "$work/lua_inc/"
    fetch_archive "$LUASOCKET_ARCHIVE" "$LUASOCKET_URL" "$LUASOCKET_SHA256"
    tar -xzf "$SRC_CACHE_DIR/$LUASOCKET_ARCHIVE" --strip-components=1 -C "$work"

    local p
    for p in namespace.patch luajit-compat.patch export-api-for-luasec.patch \
             http_headers_callback.patch enforce-cloexec.patch; do
        patch -s --fuzz=0 --no-backup-if-mismatch -d "$work" -p1 < "$patches_dir/luasocket/$p"
    done

    local common_srcs=(
        src/auxiliar.c src/buffer.c src/compat.c src/except.c
        src/inet.c src/io.c src/options.c src/select.c
        src/tcp.c src/timeout.c src/udp.c src/usocket.c
    )
    compile_and_link_c_objs "$work" "$TARGET_CC" "score.so" "" \
        "-fvisibility=hidden -Ilua_inc" "" \
        "${common_srcs[@]}" src/luasocket.c
    install_verified_lib "$target" "$work/score.so" "common/socket/score.so" "" \
        "" "" "libc.so.6" luaopen_socket_score

    compile_and_link_c_objs "$work" "$TARGET_CC" "mcore.so" "" \
        "-fvisibility=hidden -Ilua_inc" "" \
        src/compat.c src/mime.c
    install_verified_lib "$target" "$work/mcore.so" "common/mime/mcore.so" "" \
        "" "" "libc.so.6" luaopen_mime_mcore
}

build_freetype() {
    local target="$1"
    local patches_dir="$2"
    local work="$TMP_DIR/freetype_${target}"
    rm -rf "$work"
    mkdir -p "$work/brotli_src" "$work/ft_src" "$work/stage"

    stage_zlib_dep "$target" "$work/stage"

    fetch_archive "$BROTLI_ARCHIVE" "$BROTLI_URL" "$BROTLI_SHA256"
    tar -xzf "$SRC_CACHE_DIR/$BROTLI_ARCHIVE" --strip-components=1 -C "$work/brotli_src"
    patch -s --fuzz=0 --no-backup-if-mismatch -d "$work/brotli_src" -p1 < "$patches_dir/brotli/cmake_tweaks.patch"

    write_cmake_toolchain "$work"
    run_cmake_build "$work" "brotli_src" "brotli_build" "stage" \
        -DBUILD_SHARED_LIBS=FALSE \
        -DBROTLI_BUILD_TOOLS=FALSE \
        -DBROTLI_DISABLE_TESTS=TRUE

    fetch_archive "$FREETYPE_ARCHIVE" "$FREETYPE_URL" "$FREETYPE_SHA256"
    tar -xzf "$SRC_CACHE_DIR/$FREETYPE_ARCHIVE" --strip-components=1 -C "$work/ft_src"

    run_cmake_build "$work" "ft_src" "ft_build" "stage" \
        -DBUILD_SHARED_LIBS=ON \
        -DFT_DISABLE_HARFBUZZ=TRUE \
        -DFT_DISABLE_BZIP2=TRUE \
        -DFT_DISABLE_PNG=TRUE \
        -DFT_REQUIRE_ZLIB=TRUE \
        -DFT_REQUIRE_BROTLI=TRUE \
        -DZLIB_LIBRARY=/work/stage/lib/libz.so.1 \
        -DZLIB_INCLUDE_DIR=/work/stage/include \
        -DBROTLIDEC_FOUND=TRUE \
        -DBROTLIDEC_INCLUDE_DIRS=/work/stage/include \
        '-DBROTLIDEC_LIBRARIES=/work/stage/lib/libbrotlidec.a;/work/stage/lib/libbrotlicommon.a'

    strip_and_install_verified_lib "$target" "$work" "stage/lib/libfreetype.so.6" \
        "libs/libfreetype.so.6" "libfreetype.so.6" "" "" \
        "libc.so.6,libz.so.1" FT_Init_FreeType FT_Library_Version BrotliDecoderDecompress
}

build_harfbuzz() {
    local target="$1"
    local patches_dir="$2"
    local ft_lib="$REPO_ROOT/$target/libs/libfreetype.so.6"
    if [ ! -f "$ft_lib" ]; then
        echo "Error: Missing prerequisite $ft_lib (build freetype first)" >&2
        exit 1
    fi
    local work="$TMP_DIR/harfbuzz_${target}"
    rm -rf "$work"
    mkdir -p "$work/src" "$work/stage/include/freetype2" "$work/stage/lib"

    fetch_archive "$FREETYPE_ARCHIVE" "$FREETYPE_URL" "$FREETYPE_SHA256"
    tar -xzf "$SRC_CACHE_DIR/$FREETYPE_ARCHIVE" --strip-components=2 -C "$work/stage/include/freetype2" \
        "freetype-VER-2-15-0/include"
    cp "$ft_lib" "$work/stage/lib/libfreetype.so.6"

    fetch_archive "$HARFBUZZ_ARCHIVE" "$HARFBUZZ_URL" "$HARFBUZZ_SHA256"
    tar -xJf "$SRC_CACHE_DIR/$HARFBUZZ_ARCHIVE" --strip-components=1 -C "$work/src"
    patch -s --fuzz=0 --no-backup-if-mismatch -d "$work/src" -p1 < "$patches_dir/harfbuzz/android.patch"
    printf '\nset_target_properties(harfbuzz PROPERTIES SOVERSION 0)\n' >> "$work/src/CMakeLists.txt"

    local hb_defs=(
        -DHB_DISABLE_DEPRECATED
        -DHB_NO_BUFFER_MESSAGE
        -DHB_NO_BUFFER_SERIALIZE
        -DHB_NO_BUFFER_VERIFY
        -DHB_NO_COLOR
        -DHB_NO_LAYOUT_COLLECT_GLYPHS
        -DHB_NO_LAYOUT_FEATURE_PARAMS
        -DHB_NO_LAYOUT_RARELY_USED
        -DHB_NO_LAYOUT_UNUSED
        -DHB_NO_META
        -DHB_NO_OT_FETCH
        -DHB_NO_OT_FONT_GLYPH_NAMES
        -DHB_NO_PAINT
        -DHB_NO_STYLE
        -DHB_NO_VAR_COMPOSITES
    )
    write_cmake_toolchain "$work" "${hb_defs[*]}"
    run_cmake_build "$work" "src" "build" "stage" \
        -DBUILD_SHARED_LIBS=ON \
        -DHB_HAVE_FREETYPE=ON \
        -DHB_BUILD_SUBSET=OFF \
        -DHB_BUILD_RASTER=OFF \
        -DHB_BUILD_VECTOR=OFF \
        -DHB_BUILD_GPU=OFF \
        -DHB_HAVE_GLIB=OFF \
        -DHB_HAVE_ICU=OFF \
        -DHB_HAVE_GRAPHITE2=OFF \
        -DHB_BUILD_UTILS=OFF \
        -DFREETYPE_FOUND=TRUE \
        -DFREETYPE_LIBRARY=/work/stage/lib/libfreetype.so.6 \
        -DFREETYPE_INCLUDE_DIRS=/work/stage/include/freetype2

    strip_and_install_verified_lib "$target" "$work" "stage/lib/libharfbuzz.so.0" \
        "libs/libharfbuzz.so.0" "libharfbuzz.so.0" "" "" \
        "libc.so.6,libfreetype.so.6,libm.so.6" hb_version_string hb_shape hb_ft_font_create hb_buffer_create
}

build_fribidi() {
    local target="$1"
    local work="$TMP_DIR/fribidi_${target}"
    rm -rf "$work"
    mkdir -p "$work"
    fetch_archive "$FRIBIDI_ARCHIVE" "$FRIBIDI_URL" "$FRIBIDI_SHA256"
    tar -xJf "$SRC_CACHE_DIR/$FRIBIDI_ARCHIVE" --strip-components=1 -C "$work"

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
        "$work/lib/fribidi-config.h.in" > "$work/lib/fribidi-config.h"

    local srcs=(
        lib/fribidi.c lib/fribidi-arabic.c lib/fribidi-bidi.c lib/fribidi-bidi-types.c
        lib/fribidi-char-sets.c lib/fribidi-char-sets-cap-rtl.c lib/fribidi-char-sets-cp1255.c
        lib/fribidi-char-sets-cp1256.c lib/fribidi-char-sets-iso8859-6.c
        lib/fribidi-char-sets-iso8859-8.c lib/fribidi-char-sets-utf8.c
        lib/fribidi-deprecated.c lib/fribidi-joining.c lib/fribidi-joining-types.c
        lib/fribidi-mirroring.c lib/fribidi-brackets.c lib/fribidi-run.c lib/fribidi-shape.c
    )
    compile_and_link_c_objs "$work" "$TARGET_CC" "libfribidi.so.0" "libfribidi.so.0" \
        "-fvisibility=hidden -DFRIBIDI_BUILD -DSTDC_HEADERS=1 -DHAVE_STDLIB_H=1 -DHAVE_STRING_H=1 -DHAVE_STRINGS_H=1 -DHAVE_MEMORY_H=1 -DHAVE_STRINGIZE=1 -Ilib" \
        "" "${srcs[@]}"
    install_verified_lib "$target" "$work/libfribidi.so.0" "libs/libfribidi.so.0" "libfribidi.so.0" \
        "" "" "libc.so.6" fribidi_version_info fribidi_log2vis fribidi_get_bidi_types fribidi_get_par_direction
}

build_jpeg() {
    local target="$1"
    local patches_dir="$2"
    local work="$TMP_DIR/jpeg_${target}"
    rm -rf "$work"
    mkdir -p "$work/src" "$work/stage"
    fetch_archive "$LIBJPEG_TURBO_ARCHIVE" "$LIBJPEG_TURBO_URL" "$LIBJPEG_TURBO_SHA256"
    tar -xzf "$SRC_CACHE_DIR/$LIBJPEG_TURBO_ARCHIVE" --strip-components=1 -C "$work/src"

    local p
    for p in no_cmake_rpath_shenanigans.patch no_12_or_16_bits_precision.patch \
             no_simdcoverage_exe.patch no_other_image_formats_except_bmp.patch; do
        patch -s --fuzz=0 --no-backup-if-mismatch -d "$work/src" -p1 < "$patches_dir/libjpeg-turbo/$p"
    done

    write_cmake_toolchain "$work"
    run_cmake_build "$work" "src" "build" "stage" \
        -DENABLE_SHARED=ON \
        -DENABLE_STATIC=OFF \
        -DWITH_JPEG8=ON \
        -DWITH_TESTS=OFF \
        -DWITH_TOOLS=OFF \
        -DREQUIRE_SIMD=OFF \
        -DWITH_SIMD=OFF \
        -DBUILD=20240508

    strip_and_install_verified_lib "$target" "$work" "stage/lib/libjpeg.so.8" \
        "libs/libjpeg.so.8" "libjpeg.so.8" "" "" \
        "libc.so.6" jpeg_CreateDecompress jpeg_std_error
    strip_and_install_verified_lib "$target" "$work" "stage/lib/libturbojpeg.so.0.5.0" \
        "libs/libturbojpeg.so.0.5.0" "libturbojpeg.so.0" "" "" \
        "libc.so.6" tj3Init tj3Decompress8 tjInitDecompress
}

build_png() {
    local target="$1"
    local work="$TMP_DIR/png_${target}"
    rm -rf "$work"
    mkdir -p "$work/src" "$work/stage"
    stage_zlib_dep "$target" "$work/stage"
    fetch_archive "$LIBPNG_ARCHIVE" "$LIBPNG_URL" "$LIBPNG_SHA256"
    tar -xzf "$SRC_CACHE_DIR/$LIBPNG_ARCHIVE" --strip-components=1 -C "$work/src"

    write_cmake_toolchain "$work"
    run_cmake_build "$work" "src" "build" "stage" \
        -DPNG_DEBUG_POSTFIX= \
        -DPNG_FRAMEWORK=FALSE \
        -DPNG_HARDWARE_OPTIMIZATIONS=OFF \
        -DPNG_SHARED=ON \
        -DPNG_STATIC=OFF \
        -DPNG_TESTS=FALSE \
        -DPNG_TOOLS=FALSE \
        -DZLIB_LIBRARY=/work/stage/lib/libz.so.1 \
        -DZLIB_INCLUDE_DIR=/work/stage/include

    strip_and_install_verified_lib "$target" "$work" "stage/lib/libpng16.so.16" \
        "libs/libpng16.so.16" "libpng16.so.16" "" "" \
        "libc.so.6,libm.so.6,libz.so.1" png_get_libpng_ver png_create_read_struct
}

build_gif() {
    local target="$1"
    local work="$TMP_DIR/gif_${target}"
    rm -rf "$work"
    mkdir -p "$work"
    fetch_archive "$GIFLIB_ARCHIVE" "$GIFLIB_URL" "$GIFLIB_SHA256"
    tar -xzf "$SRC_CACHE_DIR/$GIFLIB_ARCHIVE" --strip-components=1 -C "$work"

    compile_and_link_c_objs "$work" "$TARGET_CC" "libgif.so.7" "libgif.so.7" "-I." "" \
        dgif_lib.c egif_lib.c gifalloc.c gif_err.c gif_font.c gif_hash.c openbsd-reallocarray.c quantize.c
    install_verified_lib "$target" "$work/libgif.so.7" "libs/libgif.so.7" "libgif.so.7" \
        "" "" "libc.so.6" DGifOpenFileName DGifSlurp DGifCloseFile
}

build_webp() {
    local target="$1"
    local patches_dir="$2"
    local work="$TMP_DIR/webp_${target}"
    rm -rf "$work"
    mkdir -p "$work/src" "$work/stage"
    fetch_archive "$LIBWEBP_ARCHIVE" "$LIBWEBP_URL" "$LIBWEBP_SHA256"
    tar -xzf "$SRC_CACHE_DIR/$LIBWEBP_ARCHIVE" --strip-components=1 -C "$work/src"
    patch -s --fuzz=0 --no-backup-if-mismatch -d "$work/src" -p1 < "$patches_dir/libwebp/cmake_tweaks.patch"

    write_cmake_toolchain "$work"
    run_cmake_build "$work" "src" "build" "stage" \
        -DBUILD_SHARED_LIBS=ON \
        -DWEBP_BUILD_ANIM_UTILS=FALSE \
        -DWEBP_BUILD_CWEBP=FALSE \
        -DWEBP_BUILD_DWEBP=FALSE \
        -DWEBP_BUILD_EXTRAS=FALSE \
        -DWEBP_BUILD_GIF2WEBP=FALSE \
        -DWEBP_BUILD_IMG2WEBP=FALSE \
        -DWEBP_BUILD_LIBWEBPMUX=FALSE \
        -DWEBP_BUILD_VWEBP=FALSE \
        -DWEBP_BUILD_WEBPINFO=FALSE \
        -DWEBP_BUILD_WEBPMUX=FALSE \
        -DWEBP_ENABLE_SIMD=FALSE

    strip_and_install_verified_lib "$target" "$work" "stage/lib/libsharpyuv.so.0" \
        "libs/libsharpyuv.so.0" "libsharpyuv.so.0" "" "" \
        "libc.so.6,libm.so.6" SharpYuvGetVersion SharpYuvConvert
    strip_and_install_verified_lib "$target" "$work" "stage/lib/libwebp.so.7" \
        "libs/libwebp.so.7" "libwebp.so.7" "" "" \
        "libc.so.6,libm.so.6,libsharpyuv.so.0" WebPGetDecoderVersion WebPDecodeRGBA
    strip_and_install_verified_lib "$target" "$work" "stage/lib/libwebpdemux.so.2" \
        "libs/libwebpdemux.so.2" "libwebpdemux.so.2" "" "" \
        "libc.so.6,libwebp.so.7" WebPGetDemuxVersion WebPDemuxInternal
}

build_lodepng() {
    local target="$1"
    local work="$TMP_DIR/lodepng_${target}"
    rm -rf "$work"
    mkdir -p "$work"
    fetch_archive "$LODEPNG_ARCHIVE" "$LODEPNG_URL" "$LODEPNG_SHA256"
    tar -xzf "$SRC_CACHE_DIR/$LODEPNG_ARCHIVE" --strip-components=1 -C "$work"
    printf '#include "lodepng.cpp"\n' > "$work/lodepng.c"

    compile_and_link_c_objs "$work" "$TARGET_CC" "liblodepng.so" "liblodepng.so" \
        "-DLODEPNG_NO_COMPILE_ANCILLARY_CHUNKS -I." "" "lodepng.c"
    install_verified_lib "$target" "$work/liblodepng.so" "libs/liblodepng.so" "liblodepng.so" \
        "" "" "libc.so.6" LODEPNG_VERSION_STRING lodepng_decode32 lodepng_encode32
}

build_nnsvg() {
    local target="$1"
    local lua_inc="$2"
    local work="$TMP_DIR/nnsvg_${target}"
    rm -rf "$work"
    mkdir -p "$work/lua_inc" "$work/nanosvg"
    cp -a "$lua_inc/." "$work/lua_inc/"
    fetch_archive "$KOREADER_BASE_ARCHIVE" "$KOREADER_BASE_URL" "$KOREADER_BASE_SHA256"
    tar -xzf "$SRC_CACHE_DIR/$KOREADER_BASE_ARCHIVE" --strip-components=1 -C "$work" \
        "$KOREADER_BASE_DIR/nnsvg.c" "$KOREADER_BASE_DIR/nnsvg.h" "$KOREADER_BASE_DIR/blitbuffer.h"
    fetch_archive "$NANOSVG_ARCHIVE" "$NANOSVG_URL" "$NANOSVG_SHA256"
    tar -xzf "$SRC_CACHE_DIR/$NANOSVG_ARCHIVE" --strip-components=1 -C "$work/nanosvg"

    compile_and_link_c_objs "$work" "$TARGET_CC" "libkoreader-nnsvg.so" "libkoreader-nnsvg.so" \
        "-fvisibility=hidden -Ilua_inc -I. -Inanosvg/src" "-lm" "nnsvg.c"
    install_verified_lib "$target" "$work/libkoreader-nnsvg.so" "libs/libkoreader-nnsvg.so" \
        "libkoreader-nnsvg.so" "" "" "libc.so.6,libm.so.6" luaopen_nnsvg
}

build_libressl() {
    local target="$1"
    local patches_dir="$2"
    local work="$TMP_DIR/libressl_${target}"
    rm -rf "$work"
    mkdir -p "$work/src" "$work/stage"
    fetch_archive "$LIBRESSL_ARCHIVE" "$LIBRESSL_URL" "$LIBRESSL_SHA256"
    tar -xzf "$SRC_CACHE_DIR/$LIBRESSL_ARCHIVE" --strip-components=1 -C "$work/src"
    patch -s --fuzz=0 --no-backup-if-mismatch -d "$work/src" -p1 < "$patches_dir/libressl/cmake_tweaks.patch"

    write_cmake_toolchain "$work"
    run_cmake_build "$work" "src" "build" "stage" \
        -DBUILD_SHARED_LIBS=ON \
        -DLIBRESSL_APPS=OFF \
        -DLIBRESSL_TESTS=OFF \
        -DENABLE_ASM=OFF

    strip_and_install_verified_lib "$target" "$work" "stage/lib/libcrypto.so.57" \
        "libs/libcrypto.so.57" "libcrypto.so.57" "" "" \
        "libc.so.6" OpenSSL_version ERR_get_error EVP_sha256 X509_free
    strip_and_install_verified_lib "$target" "$work" "stage/lib/libssl.so.60" \
        "libs/libssl.so.60" "libssl.so.60" "" "" \
        "libc.so.6,libcrypto.so.57" TLS_method SSL_CTX_new SSL_new
}

build_luasec() {
    local target="$1"
    local patches_dir="$2"
    local lua_inc="$3"
    local work="$TMP_DIR/luasec_${target}"
    rm -rf "$work"
    mkdir -p "$work/lua_inc" "$work/luasocket" "$work/luasec" "$work/stage/include/luasocket"
    cp -a "$lua_inc/." "$work/lua_inc/"
    stage_libressl_dep "$target" "$work/stage"

    fetch_archive "$LUASOCKET_ARCHIVE" "$LUASOCKET_URL" "$LUASOCKET_SHA256"
    tar -xzf "$SRC_CACHE_DIR/$LUASOCKET_ARCHIVE" --strip-components=1 -C "$work/luasocket"
    local p
    for p in namespace.patch luajit-compat.patch export-api-for-luasec.patch \
             http_headers_callback.patch enforce-cloexec.patch; do
        patch -s --fuzz=0 --no-backup-if-mismatch -d "$work/luasocket" -p1 < "$patches_dir/luasocket/$p"
    done
    cp "$work"/luasocket/src/{buffer,compat,io,luasocket,socket,timeout,usocket}.h "$work/stage/include/luasocket/"

    fetch_archive "$LUASEC_ARCHIVE" "$LUASEC_URL" "$LUASEC_SHA256"
    tar -xzf "$SRC_CACHE_DIR/$LUASEC_ARCHIVE" --strip-components=1 -C "$work/luasec"
    patch -s --fuzz=0 --no-backup-if-mismatch -d "$work/luasec" -p1 < "$patches_dir/luasec/visibility.patch"

    compile_c_objs "$work" "$TARGET_CC" "-fvisibility=hidden -Ilua_inc -Iluasocket/src" "ls_" \
        luasocket/src/auxiliar.c luasocket/src/buffer.c luasocket/src/compat.c luasocket/src/except.c \
        luasocket/src/inet.c luasocket/src/io.c luasocket/src/options.c luasocket/src/select.c \
        luasocket/src/tcp.c luasocket/src/timeout.c luasocket/src/udp.c luasocket/src/usocket.c
    local ls_objs=()
    local f
    for f in "$work"/objs/ls_*.o; do
        ls_objs+=("objs/$(basename "$f")")
    done
    bwrap_run_in_work "$work" "$TARGET_AR" rcsD libluasocket.a "${ls_objs[@]}"

    compile_c_objs "$work" "$TARGET_CC" "-fvisibility=hidden -DWITH_LUASOCKET -Ilua_inc -Iluasec/src -Istage/include" "sec_" \
        luasec/src/options.c luasec/src/x509.c luasec/src/context.c \
        luasec/src/ssl.c luasec/src/config.c luasec/src/ec.c
    local objs=()
    for f in "$work"/objs/sec_*.o; do
        objs+=("objs/$(basename "$f")")
    done
    link_shared_objs "$work" "$TARGET_CC" "ssl.so" "" \
        "libluasocket.a -Wl,-rpath-link,/work/stage/lib stage/lib/libssl.so.60 stage/lib/libcrypto.so.57" "${objs[@]}"
    install_verified_lib "$target" "$work/ssl.so" "common/ssl.so" "" \
        "" "" "libc.so.6,libcrypto.so.57,libssl.so.60" \
        luaopen_ssl_core luaopen_ssl_context luaopen_ssl_x509 luaopen_ssl_config lsec_get_ssl_options
}

build_turbo() {
    local target="$1"
    local work="$TMP_DIR/turbo_${target}"
    rm -rf "$work"
    mkdir -p "$work/src" "$work/stage"
    stage_libressl_dep "$target" "$work/stage"
    fetch_archive "$TURBO_ARCHIVE" "$TURBO_URL" "$TURBO_SHA256"
    tar -xzf "$SRC_CACHE_DIR/$TURBO_ARCHIVE" --strip-components=1 -C "$work/src"

    compile_and_link_c_objs "$work" "$TARGET_CC" "libtffi_wrap.so" "libtffi_wrap.so" \
        "-Isrc/deps/http-parser -Istage/include" \
        "-Wl,-rpath-link,/work/stage/lib stage/lib/libssl.so.60 stage/lib/libcrypto.so.57" \
        src/deps/http-parser/http_parser.c src/deps/turbo_ffi_wrap.c
    install_verified_lib "$target" "$work/libtffi_wrap.so" "libs/libtffi_wrap.so" "libtffi_wrap.so" \
        "" "" "libc.so.6,libcrypto.so.57,libssl.so.60" \
        http_parser_version http_parser_init http_parser_execute turbo_parser_wrapper_init
}

build_archive() {
    local target="$1"
    local patches_dir="$2"
    local zstd_lib="$REPO_ROOT/$target/libs/libzstd.so.1"
    if [ ! -f "$zstd_lib" ]; then
        echo "Error: Missing prerequisite $zstd_lib (build zstd first)" >&2
        exit 1
    fi
    local work="$TMP_DIR/archive_${target}"
    local ext_dir="$TMP_DIR/zstd_hdr_${target}"
    rm -rf "$work" "$ext_dir"
    mkdir -p "$work/xz_src" "$work/src" "$work/stage/include" "$work/stage/lib" "$ext_dir"

    stage_zlib_dep "$target" "$work/stage"
    fetch_archive "$ZSTD_ARCHIVE" "$ZSTD_URL" "$ZSTD_SHA256"
    tar -xzf "$SRC_CACHE_DIR/$ZSTD_ARCHIVE" --strip-components=1 -C "$ext_dir" \
        zstd-1.5.7/lib/zstd.h zstd-1.5.7/lib/zstd_errors.h
    cp "$ext_dir"/lib/{zstd.h,zstd_errors.h} "$work/stage/include/"
    cp "$zstd_lib" "$work/stage/lib/libzstd.so.1"
    rm -rf "$ext_dir"

    fetch_archive "$XZ_ARCHIVE" "$XZ_URL" "$XZ_SHA256"
    tar -xJf "$SRC_CACHE_DIR/$XZ_ARCHIVE" --strip-components=1 -C "$work/xz_src"
    patch -s --fuzz=0 --no-backup-if-mismatch -d "$work/xz_src" -p1 < "$patches_dir/xz/cmake_tweaks.patch"
    rm -rf "$work/xz_src/tests"

    write_cmake_toolchain "$work"
    run_cmake_build "$work" "xz_src" "xz_build" "stage" \
        -DBUILD_SHARED_LIBS=FALSE \
        -DXZ_DOC=FALSE \
        '-DXZ_ENCODERS=lzma1;lzma2;delta' \
        -DXZ_MICROLZMA_ENCODER=FALSE \
        '-DXZ_DECODERS=lzma1;lzma2;delta' \
        -DXZ_LZIP_DECODER=FALSE \
        -DXZ_MICROLZMA_DECODER=FALSE \
        -DCMAKE_DISABLE_FIND_PACKAGE_Gettext=TRUE \
        -DCMAKE_DISABLE_FIND_PACKAGE_Intl=TRUE \
        -DXZ_NLS=FALSE \
        -DXZ_SANDBOX=no \
        -DXZ_TOOL_LZMADEC=FALSE \
        -DXZ_TOOL_LZMAINFO=FALSE \
        -DXZ_TOOL_XZ=FALSE \
        -DXZ_TOOL_XZDEC=FALSE

    fetch_archive "$LIBARCHIVE_ARCHIVE" "$LIBARCHIVE_URL" "$LIBARCHIVE_SHA256"
    tar -xJf "$SRC_CACHE_DIR/$LIBARCHIVE_ARCHIVE" --strip-components=1 -C "$work/src"
    patch -s --fuzz=0 --no-backup-if-mismatch -d "$work/src" -p1 < "$patches_dir/libarchive/ignore_locale_and_use_utf8.patch"
    patch -s --fuzz=0 --no-backup-if-mismatch -d "$work/src" -p1 < "$patches_dir/libarchive/avoid_mode_t.patch"

    run_cmake_build "$work" "src" "build" "stage" \
        -DBUILD_SHARED_LIBS=ON \
        -DENABLE_ACL=FALSE \
        -DENABLE_BSDXML=FALSE \
        -DENABLE_BZip2=FALSE \
        -DENABLE_CAT=FALSE \
        -DENABLE_CNG=FALSE \
        -DENABLE_CPIO=FALSE \
        -DENABLE_EXPAT=FALSE \
        -DENABLE_ICONV=FALSE \
        -DENABLE_LIBB2=FALSE \
        -DENABLE_LIBXML2=FALSE \
        -DENABLE_LZ4=FALSE \
        -DENABLE_LZMA=ON \
        -DENABLE_LZO=FALSE \
        -DENABLE_MBEDTLS=FALSE \
        -DENABLE_MD=FALSE \
        -DENABLE_NETTLE=FALSE \
        -DENABLE_OPENSSL=FALSE \
        -DENABLE_PCRE2POSIX=FALSE \
        -DENABLE_PCREPOSIX=FALSE \
        -DENABLE_TAR=FALSE \
        -DENABLE_TEST=FALSE \
        -DENABLE_UNZIP=FALSE \
        -DENABLE_WERROR=FALSE \
        -DENABLE_XATTR=FALSE \
        -DENABLE_ZLIB=ON \
        -DENABLE_ZSTD=ON \
        -DLIBMD_FOUND=FALSE \
        -DZLIB_LIBRARY=/work/stage/lib/libz.so.1 \
        -DZLIB_INCLUDE_DIR=/work/stage/include \
        -DZSTD_LIBRARY=/work/stage/lib/libzstd.so.1 \
        -DZSTD_INCLUDE_DIR=/work/stage/include \
        -DLIBLZMA_LIBRARY=/work/stage/lib/liblzma.a \
        -DLIBLZMA_INCLUDE_DIR=/work/stage/include

    strip_and_install_verified_lib "$target" "$work" "stage/lib/libarchive.so.13" \
        "libs/libarchive.so.13" "libarchive.so.13" "" "" \
        "libc.so.6,libz.so.1,libzstd.so.1" \
        archive_version_string archive_read_new archive_liblzma_version archive_read_support_filter_lzma
}

build_zmq() {
    local target="$1"
    local patches_dir="$2"
    local work="$TMP_DIR/zmq_${target}"
    rm -rf "$work"
    mkdir -p "$work/src" "$work/stage"
    fetch_archive "$LIBZMQ_ARCHIVE" "$LIBZMQ_URL" "$LIBZMQ_SHA256"
    tar -xzf "$SRC_CACHE_DIR/$LIBZMQ_ARCHIVE" --strip-components=1 -C "$work/src"
    patch -s --fuzz=0 --no-backup-if-mismatch -d "$work/src" -p1 < "$patches_dir/libzmq/cmake_tweaks.patch"

    write_cmake_toolchain "$work"
    run_cmake_build "$work" "src" "build" "stage" \
        -DBUILD_SHARED=ON \
        -DBUILD_STATIC=OFF \
        -DENABLE_DRAFTS=FALSE \
        -DWITH_DOC=FALSE \
        -DWITH_LIBBSD=FALSE \
        -DZMQ_BUILD_FRAMEWORK=FALSE \
        -DZMQ_BUILD_TESTS=FALSE \
        -DCMAKE_DISABLE_FIND_PACKAGE_AsciiDoc=TRUE

    strip_and_install_verified_lib "$target" "$work" "stage/lib/libzmq.so.5" \
        "libs/libzmq.so.5" "libzmq.so.5" "$TARGET_MAX_GLIBCXX" "$TARGET_MAX_CXXABI" \
        "libc.so.6,libgcc_s.so.1,libstdc++.so.6" zmq_version zmq_ctx_new zmq_socket
}

build_czmq() {
    local target="$1"
    local patches_dir="$2"
    local zmq_lib="$REPO_ROOT/$target/libs/libzmq.so.5"
    if [ ! -f "$zmq_lib" ]; then
        echo "Error: Missing prerequisite $zmq_lib (build zmq first)" >&2
        exit 1
    fi
    local work="$TMP_DIR/czmq_${target}"
    local ext_dir="$TMP_DIR/zmq_hdr_${target}"
    rm -rf "$work" "$ext_dir"
    mkdir -p "$work/src" "$work/stage/include" "$work/stage/lib" "$ext_dir"
    fetch_archive "$LIBZMQ_ARCHIVE" "$LIBZMQ_URL" "$LIBZMQ_SHA256"
    tar -xzf "$SRC_CACHE_DIR/$LIBZMQ_ARCHIVE" --strip-components=1 -C "$ext_dir" \
        zeromq-4.3.5/include/zmq.h zeromq-4.3.5/include/zmq_utils.h
    cp "$ext_dir"/include/{zmq.h,zmq_utils.h} "$work/stage/include/"
    cp "$zmq_lib" "$work/stage/lib/libzmq.so.5"
    rm -rf "$ext_dir"

    fetch_archive "$CZMQ_ARCHIVE" "$CZMQ_URL" "$CZMQ_SHA256"
    tar -xzf "$SRC_CACHE_DIR/$CZMQ_ARCHIVE" --strip-components=1 -C "$work/src"
    rm -f "$work/src/src/platform.h"
    patch -s --fuzz=0 --no-backup-if-mismatch -d "$work/src" -p1 < "$patches_dir/czmq/cmake_tweaks.patch"
    patch -s --fuzz=0 --no-backup-if-mismatch -d "$work/src" -p1 < "$patches_dir/czmq/fix_prefix_handling.patch"

    write_cmake_toolchain "$work"
    run_cmake_build "$work" "src" "build" "stage" \
        -DCZMQ_BUILD_SHARED=ON \
        -DCZMQ_BUILD_STATIC=OFF \
        -DENABLE_DRAFTS=FALSE \
        -DLIBZMQ_FOUND=TRUE \
        -DLIBZMQ_INCLUDE_DIRS=/work/stage/include \
        -DLIBZMQ_LIBRARIES=/work/stage/lib/libzmq.so.5 \
        -DCMAKE_DISABLE_FIND_PACKAGE_libcurl=TRUE \
        -DCMAKE_DISABLE_FIND_PACKAGE_libmicrohttpd=TRUE \
        -DCMAKE_DISABLE_FIND_PACKAGE_lz4=TRUE \
        -DCMAKE_DISABLE_FIND_PACKAGE_nss=TRUE \
        -DCMAKE_DISABLE_FIND_PACKAGE_systemd=TRUE \
        -DCMAKE_DISABLE_FIND_PACKAGE_uuid=TRUE

    strip_and_install_verified_lib "$target" "$work" "stage/lib/libczmq.so.4" \
        "libs/libczmq.so.4" "libczmq.so.4" "" "" \
        "libc.so.6,libzmq.so.5" zsys_version zsock_new
}

build_mupdf() {
    local target="$1"
    local patches_dir="$2"
    if ! command -v lzip >/dev/null 2>&1; then
        echo "Error: Missing required host tool 'lzip' to extract $MUPDF_ARCHIVE" >&2
        exit 1
    fi
    local work="$TMP_DIR/mupdf_${target}"
    local ext_dir="$TMP_DIR/mupdf_hdr_${target}"
    rm -rf "$work" "$ext_dir"
    mkdir -p "$work/minizip_src" "$work/mupdf_src" "$work/stage/include/contrib/minizip" \
        "$work/stage/include/freetype2" "$work/stage/include/harfbuzz" "$work/stage/include/webp" \
        "$work/stage/lib" "$ext_dir"

    local lib
    for lib in libarchive.so.13 libfreetype.so.6 libharfbuzz.so.0 libsharpyuv.so.0 \
               libwebp.so.7 libwebpdemux.so.2 libzstd.so.1; do
        if [ ! -f "$REPO_ROOT/$target/libs/$lib" ]; then
            echo "Error: Missing prerequisite $REPO_ROOT/$target/libs/$lib (build M3a/M3b-1 first)" >&2
            exit 1
        fi
        cp "$REPO_ROOT/$target/libs/$lib" "$work/stage/lib/$lib"
    done

    write_cmake_toolchain "$work"
    stage_zlib_dep "$target" "$work/stage"
    stage_jpeg_dep "$target" "$work" "$patches_dir"

    fetch_archive "$FREETYPE_ARCHIVE" "$FREETYPE_URL" "$FREETYPE_SHA256"
    tar -xzf "$SRC_CACHE_DIR/$FREETYPE_ARCHIVE" --strip-components=2 -C "$work/stage/include/freetype2" \
        "freetype-VER-2-15-0/include"

    fetch_archive "$HARFBUZZ_ARCHIVE" "$HARFBUZZ_URL" "$HARFBUZZ_SHA256"
    tar -xJf "$SRC_CACHE_DIR/$HARFBUZZ_ARCHIVE" --strip-components=2 -C "$ext_dir" "harfbuzz-14.5.1/src"
    cp "$ext_dir"/*.h "$work/stage/include/harfbuzz/"
    rm -rf "$ext_dir"

    fetch_archive "$LIBARCHIVE_ARCHIVE" "$LIBARCHIVE_URL" "$LIBARCHIVE_SHA256"
    tar -xJf "$SRC_CACHE_DIR/$LIBARCHIVE_ARCHIVE" --strip-components=2 -C "$work/stage/include" \
        "libarchive-3.8.10/libarchive/archive.h" "libarchive-3.8.10/libarchive/archive_entry.h"

    fetch_archive "$LIBWEBP_ARCHIVE" "$LIBWEBP_URL" "$LIBWEBP_SHA256"
    tar -xzf "$SRC_CACHE_DIR/$LIBWEBP_ARCHIVE" --strip-components=3 -C "$work/stage/include/webp" \
        "libwebp-1.6.0/src/webp"

    fetch_archive "$MINIZIP_ARCHIVE" "$MINIZIP_URL" "$MINIZIP_SHA256"
    tar -xzf "$SRC_CACHE_DIR/$MINIZIP_ARCHIVE" --strip-components=1 -C "$work/minizip_src"
    cp -a "$patches_dir/minizip/overlay/." "$work/minizip_src/"
    patch -s --fuzz=0 --no-backup-if-mismatch -d "$work/minizip_src" -p1 < "$patches_dir/minizip/no_aes_ace.patch"
    cp "$work/minizip_src/crypt.h" "$work/stage/include/contrib/minizip/"
    run_cmake_build "$work" "minizip_src" "minizip_build" "stage"

    fetch_archive "$MUPDF_ARCHIVE" "$MUPDF_URL" "$MUPDF_SHA256"
    tar --lzip -xf "$SRC_CACHE_DIR/$MUPDF_ARCHIVE" --strip-components=1 -C "$work/mupdf_src"
    local p
    for p in external_fonts.patch encrypted_zip.patch no_arm_asm.patch honor_cflags.patch \
             webp-upstream-697749.patch mupdf_cbz_chapter_support.patch \
             free-html-doc-fonts-on-close.patch relink_on_xlibs_change.patch \
             visibility.patch passthrough_device.patch; do
        patch -s --fuzz=0 --no-backup-if-mismatch -d "$work/mupdf_src" -p1 < "$patches_dir/mupdf/$p"
    done
    rm -rf "$work/mupdf_src"/thirdparty/{brotli,curl,freeglut,freetype,harfbuzz,leptonica,libjpeg,tesseract,zint,zlib,zxing-cpp}

    local make_args=(
        -j"$(nproc 2>/dev/null || echo 4)" -C /work/mupdf_src
        "AR=$TARGET_AR"
        "CC=$TARGET_CC"
        "CXX=$TARGET_CXX"
        "LDFLAGS="
        "XCFLAGS=-O3 -pipe -fomit-frame-pointer -fdata-sections -ffunction-sections ${TARGET_ARCH_FLAGS[*]} -fPIC -ffile-prefix-map=/work=. -fvisibility=hidden -DNOBUILTINFONT -DFZ_ENABLE_HYPHEN=0 -DFZ_PLOTTERS_CMYK=0 -DHAVE_LIBAES=1 -DHAVE_LIBARCHIVE=1 -DHAVE_WEBP=1 -I/work/stage/include"
        USE_ARGUMENT_FILE=no
        barcode=no
        brotli=no
        mujs=no
        tesseract=no
        USE_SYSTEM_CURL=yes
        HAVE_SYS_CURL=no
        HAVE_SYS_LEPTONICA=no
        HAVE_SYS_TESSERACT=no
        HAVE_SYS_ZXINGCPP=no
        USE_SYSTEM_FREETYPE=yes
        SYS_FREETYPE_CFLAGS=-I/work/stage/include/freetype2
        SYS_FREETYPE_LIBS=
        USE_SYSTEM_HARFBUZZ=yes
        SYS_HARFBUZZ_CFLAGS=-I/work/stage/include/harfbuzz
        SYS_HARFBUZZ_LIBS=
        USE_SYSTEM_LIBARCHIVE=yes
        HAVE_SYS_LIBARCHIVE=yes
        SYS_LIBARCHIVE_CFLAGS=-I/work/stage/include
        SYS_LIBARCHIVE_LIBS=
        USE_SYSTEM_LIBJPEG=yes
        SYS_LIBJPEG_CFLAGS=-I/work/stage/include
        SYS_LIBJPEG_LIBS=
        USE_SYSTEM_ZLIB=yes
        SYS_ZLIB_CFLAGS=-I/work/stage/include
        SYS_ZLIB_LIBS=
        ZLIB_CFLAGS=-I/work/stage/include
        OUT=/work/mupdf_build
        OS=Other
        build=release
        shared=no
        verbose=no
    )
    bwrap_run_in_work "$work" make "${make_args[@]}" libs
    bwrap_run_in_work "$work" make "${make_args[@]}" DESTDIR=/work/stage prefix=/ install-libs

    fetch_archive "$KOREADER_BASE_ARCHIVE" "$KOREADER_BASE_URL" "$KOREADER_BASE_SHA256"
    tar -xzf "$SRC_CACHE_DIR/$KOREADER_BASE_ARCHIVE" --strip-components=1 -C "$work" \
        "$KOREADER_BASE_DIR/wrap-mupdf.c" "$KOREADER_BASE_DIR/wrap-mupdf.h"
    generate_linker_exports "$work" "wrap-mupdf" "wrap-mupdf_cdecl.c"
    compile_and_link_c_objs "$work" "$TARGET_CC" "libwrap-mupdf.so" "libwrap-mupdf.so" \
        "-Wall -fvisibility=hidden -I. -Istage/include -Istage/include/freetype2 -Istage/include/harfbuzz" \
        "-Wl,@/work/wrap-mupdf.link_args -Wl,-rpath-link,/work/stage/lib stage/lib/libmupdf.a stage/lib/libmupdf-third.a stage/lib/libaes.a stage/lib/libarchive.so.13 stage/lib/libfreetype.so.6 stage/lib/libharfbuzz.so.0 stage/lib/libjpeg.so.8 stage/lib/libwebp.so.7 stage/lib/libwebpdemux.so.2 stage/lib/libz.so.1 -lm" \
        "wrap-mupdf.c"
    install_verified_lib "$target" "$work/libwrap-mupdf.so" "libs/libwrap-mupdf.so" "libwrap-mupdf.so" \
        "" "" \
        "libarchive.so.13,libc.so.6,libfreetype.so.6,libharfbuzz.so.0,libjpeg.so.8,libm.so.6,libwebp.so.7,libwebpdemux.so.2,libz.so.1" \
        mupdf_open_document fz_new_context_imp fz_register_document_handlers mupdf_load_page
}

build_leptonica() {
    local target="$1"
    local patches_dir="$2"
    local work="$TMP_DIR/leptonica_${target}"
    rm -rf "$work"
    compile_leptonica "$target" "$patches_dir" "$work"
    strip_and_install_verified_lib "$target" "$work" "stage/lib/libleptonica.so.6" \
        "libs/libleptonica.so.6" "libleptonica.so.6" "" "" \
        "libc.so.6,libm.so.6,libpng16.so.16,libz.so.1" \
        getLeptonicaVersion pixCreate pixDestroy
}

build_k2pdfopt() {
    local target="$1"
    local patches_dir="$2"
    local lept_lib="$REPO_ROOT/$target/libs/libleptonica.so.6"
    if [ ! -f "$lept_lib" ]; then
        echo "Error: Missing prerequisite $lept_lib (build leptonica first)" >&2
        exit 1
    fi
    local work="$TMP_DIR/k2pdfopt_${target}"
    rm -rf "$work"
    compile_leptonica "$target" "$patches_dir" "$work"
    cp "$lept_lib" "$work/stage/lib/libleptonica.so.6"

    mkdir -p "$work/tess_src" "$work/src"
    fetch_archive "$TESSERACT_ARCHIVE" "$TESSERACT_URL" "$TESSERACT_SHA256"
    tar -xzf "$SRC_CACHE_DIR/$TESSERACT_ARCHIVE" --strip-components=1 -C "$work/tess_src"
    local p
    for p in cmake_tweaks.patch no_debug_fonts.patch trim_the_fat.patch simd_kill_switch.patch; do
        patch -s --fuzz=0 --no-backup-if-mismatch -d "$work/tess_src" -p1 < "$patches_dir/tesseract/$p"
    done
    run_cmake_build "$work" "tess_src" "tess_build" "stage" \
        -DBUILD_SHARED_LIBS=OFF \
        -DANDROID=OFF \
        -DBUILD_TRAINING_TOOLS=FALSE \
        -DDISABLE_ARCHIVE=TRUE \
        -DDISABLE_CURL=TRUE \
        -DDISABLE_TIFF=TRUE \
        -DENABLE_CCACHE=FALSE \
        -DENABLE_NINJA_POOL=FALSE \
        -DENABLE_PRECOMPILED_HEADERS=FALSE \
        -DENABLE_SIMD=FALSE \
        -DGRAPHICS_DISABLED=TRUE \
        -DINSTALL_CONFIGS=FALSE

    fetch_archive "$LIBK2PDFOPT_ARCHIVE" "$LIBK2PDFOPT_URL" "$LIBK2PDFOPT_SHA256"
    tar -xzf "$SRC_CACHE_DIR/$LIBK2PDFOPT_ARCHIVE" --strip-components=1 -C "$work/src"
    generate_linker_exports "$work" "k2pdfopt" "koptcontext_cdecl.c"
    cat > "$work/k2pdfopt_exports.cmake" <<'EOF'
target_link_options(k2pdfopt PRIVATE -Wl,@/work/k2pdfopt.link_args)
set_target_properties(k2pdfopt PROPERTIES LINK_DEPENDS "/work/k2pdfopt.link_args;/work/k2pdfopt.link_exports")
EOF
    run_cmake_build "$work" "src/lib" "build" "stage" \
        -DBUILD_SHARED_LIBS=ON \
        -DANDROID=OFF \
        -DLEPTONICA_PATCH=FALSE \
        -DPROJECT_PATCH=/work/k2pdfopt_exports.cmake \
        -DCMAKE_SHARED_LINKER_FLAGS="-Wl,-O1 -Wl,--as-needed -Wl,--gc-sections -Wl,--disable-new-dtags -Wl,--build-id=none -Wl,-rpath-link,/work/stage/lib"

    strip_and_install_verified_lib "$target" "$work" "stage/lib/libk2pdfopt.so.2" \
        "libs/libk2pdfopt.so.2" "libk2pdfopt.so.2" "$TARGET_MAX_GLIBCXX" "$TARGET_MAX_CXXABI" \
        "libc.so.6,libgcc_s.so.1,libleptonica.so.6,libm.so.6,libstdc++.so.6" \
        k2pdfopt_optimize_bmp k2pdfopt_reflow_bmp k2pdfopt_crop_bmp k2pdfopt_tocr_single_word
}

build_djvu() {
    local target="$1"
    local patches_dir="$2"
    local lua_inc="$3"
    local work="$TMP_DIR/djvu_${target}"
    local ext_dir="$TMP_DIR/djvu_k2_${target}"
    rm -rf "$work" "$ext_dir"
    mkdir -p "$work/djvu_src" "$work/lua_inc" "$work/stage/include/k2pdfopt" "$work/stage/lib" "$ext_dir"
    cp -a "$lua_inc/." "$work/lua_inc/"

    local lib
    for lib in libblitbuffer.so libk2pdfopt.so.2 libleptonica.so.6; do
        if [ ! -f "$REPO_ROOT/$target/libs/$lib" ]; then
            echo "Error: Missing prerequisite $REPO_ROOT/$target/libs/$lib (build prior waves first)" >&2
            exit 1
        fi
        cp "$REPO_ROOT/$target/libs/$lib" "$work/stage/lib/$lib"
    done

    compile_leptonica "$target" "$patches_dir" "$work" "headers_only"
    stage_jpeg_dep "$target" "$work" "$patches_dir"

    fetch_archive "$LIBK2PDFOPT_ARCHIVE" "$LIBK2PDFOPT_URL" "$LIBK2PDFOPT_SHA256"
    tar -xzf "$SRC_CACHE_DIR/$LIBK2PDFOPT_ARCHIVE" --strip-components=1 -C "$ext_dir"
    cp "$ext_dir"/lib/{context,koptcrop,koptimize,koptocr,koptreflow,leptonica,setting,tesseract}.h \
        "$ext_dir/k2pdfoptlib/k2pdfopt.h" "$ext_dir/willuslib/willus.h" \
        "$work/stage/include/k2pdfopt/"
    rm -rf "$ext_dir"

    fetch_archive "$DJVULIBRE_ARCHIVE" "$DJVULIBRE_URL" "$DJVULIBRE_SHA256"
    tar -xzf "$SRC_CACHE_DIR/$DJVULIBRE_ARCHIVE" --strip-components=1 -C "$work/djvu_src"
    cp -a "$patches_dir/djvulibre/overlay/." "$work/djvu_src/"
    patch -s --fuzz=0 --no-backup-if-mismatch -d "$work/djvu_src" -p1 < "$patches_dir/djvulibre/no-locale-mangling.patch"
    patch -s --fuzz=0 --no-backup-if-mismatch -d "$work/djvu_src" -p1 < "$patches_dir/djvulibre/no_references_to_install_dir.patch"
    run_cmake_build "$work" "djvu_src" "djvu_build" "stage" \
        -DBUILD_SHARED_LIBS=FALSE

    fetch_archive "$KOREADER_BASE_ARCHIVE" "$KOREADER_BASE_URL" "$KOREADER_BASE_SHA256"
    tar -xzf "$SRC_CACHE_DIR/$KOREADER_BASE_ARCHIVE" --strip-components=1 -C "$work" \
        "$KOREADER_BASE_DIR/djvu.c" "$KOREADER_BASE_DIR/djvu.h" \
        "$KOREADER_BASE_DIR/blitbuffer.h" "$KOREADER_BASE_DIR/drawcontext.h" "$KOREADER_BASE_DIR/koptcontext.h"
    compile_c_objs "$work" "$TARGET_CC" "-Wall -fvisibility=hidden -Ilua_inc -I. -Istage/include -Istage/include/k2pdfopt -Istage/include/leptonica" "" "djvu.c"
    link_shared_objs "$work" "$TARGET_CXX" "libkoreader-djvu.so" "libkoreader-djvu.so" \
        "stage/lib/libdjvulibre.a stage/lib/libblitbuffer.so stage/lib/libk2pdfopt.so.2 stage/lib/libjpeg.so.8 -lm -pthread -Wl,-rpath-link,/work/stage/lib" \
        "objs/000_djvu.o"
    install_verified_lib "$target" "$work/libkoreader-djvu.so" "libs/libkoreader-djvu.so" "libkoreader-djvu.so" \
        "$TARGET_MAX_GLIBCXX" "$TARGET_MAX_CXXABI" \
        "libblitbuffer.so,libc.so.6,libgcc_s.so.1,libjpeg.so.8,libk2pdfopt.so.2,libm.so.6,libstdc++.so.6" \
        luaopen_djvu
}

build_dropbear() {
    local target="$1"
    local patches_dir="$2"
    local work="$TMP_DIR/dropbear_${target}"
    rm -rf "$work"
    mkdir -p "$work/src" "$work/build" "$work/stage"

    stage_zlib_dep "$target" "$work/stage"
    ln -sf libz.so.1 "$work/stage/lib/libz.so"

    fetch_archive "$DROPBEAR_ARCHIVE" "$DROPBEAR_URL" "$DROPBEAR_SHA256"
    tar -xzf "$SRC_CACHE_DIR/$DROPBEAR_ARCHIVE" --strip-components=1 -C "$work/src"
    local p
    for p in dbscp-path.patch nochdir-hack.patch nopasswd-hack.patch \
             pubkey-hack.patch reduce_build_verbosity.patch fix__GNU_SOURCE_warnings.patch; do
        patch -s --fuzz=0 --no-backup-if-mismatch -d "$work/src" -p1 < "$patches_dir/dropbear/$p"
    done

    sed \
        -e 's|^#cmakedefine DEBUG_TRACE @DEBUG_TRACE@|#define DEBUG_TRACE 1|' \
        -e 's|^#cmakedefine DROPBEAR_DEFPORT "@DROPBEAR_DEFPORT@"|#define DROPBEAR_DEFPORT "2222"|' \
        -e 's|^#cmakedefine01 DROPBEAR_SMALL_CODE|#define DROPBEAR_SMALL_CODE 1|' \
        -e 's|^#cmakedefine01 DROPBEAR_X11FWD|#define DROPBEAR_X11FWD 1|' \
        -e 's|^#cmakedefine01 INETD_MODE|#define INETD_MODE 0|' \
        -e 's|^#cmakedefine01 LOG_COMMANDS|#define LOG_COMMANDS 0|' \
        -e 's|^#cmakedefine DBSCP_PATH .*|/* #undef DBSCP_PATH */|' \
        -e 's|^#cmakedefine DEFAULT_PATH .*|#define DEFAULT_PATH "/sbin:/usr/sbin:/bin:/usr/bin"|' \
        -e 's|^#cmakedefine DROPBEAR_PATH_SSH_PROGRAM .*|/* #undef DROPBEAR_PATH_SSH_PROGRAM */|' \
        -e 's|^#cmakedefine DROPBEAR_PIDFILE .*|#define DROPBEAR_PIDFILE "settings/SSH/dropbear.pid"|' \
        -e 's|^#cmakedefine SFTPSERVER_PATH .*|/* #undef SFTPSERVER_PATH */|' \
        -e 's|^#cmakedefine DSS_PRIV_FILENAME .*|#define DSS_PRIV_FILENAME "settings/SSH/dropbear_dss_host_key"|' \
        -e 's|^#cmakedefine RSA_PRIV_FILENAME .*|#define RSA_PRIV_FILENAME "settings/SSH/dropbear_rsa_host_key"|' \
        -e 's|^#cmakedefine ECDSA_PRIV_FILENAME .*|#define ECDSA_PRIV_FILENAME "settings/SSH/dropbear_ecdsa_host_key"|' \
        -e 's|^#cmakedefine ED25519_PRIV_FILENAME .*|#define ED25519_PRIV_FILENAME "settings/SSH/dropbear_ed25519_host_key"|' \
        "$patches_dir/dropbear/localoptions.h.cmake" > "$work/build/localoptions.h"

    local cflags="-O3 -pipe -fomit-frame-pointer -DNDEBUG -fdata-sections -ffunction-sections ${TARGET_ARCH_FLAGS[*]} -fPIE -ffile-prefix-map=/work=."
    local jobs
    jobs="$(nproc 2>/dev/null || echo 4)"
    bwrap_run_in_work "$work" env \
        PKG_CONFIG_LIBDIR="/work/stage/lib/pkgconfig" \
        PKG_CONFIG_PATH="" \
        CC="/usr/bin/$TARGET_CC" \
        AR="/usr/bin/$TARGET_AR" \
        RANLIB="/usr/bin/riscv64-linux-gnu-ranlib" \
        STRIP="true" \
        CFLAGS="$cflags" \
        CPPFLAGS="-I/work/stage/include" \
        LDFLAGS="-pie -L/work/stage/lib -Wl,-O1 -Wl,--as-needed -Wl,--gc-sections -Wl,--build-id=none" \
        bash -c 'cd /work/build && ../src/configure --host=riscv64-linux-gnu --disable-harden --disable-lastlog --enable-openpty --enable-shadow --enable-syslog --enable-zlib --with-zlib=/work/stage --enable-bundled-libtom'
    bwrap_run_in_work "$work" make -C /work/build -j"$jobs" PROGRAMS=dropbear \
        LDFLAGS="-pie -L/work/stage/lib -Wl,-O1 -Wl,--as-needed -Wl,--gc-sections -Wl,--disable-new-dtags -Wl,-rpath,'\$\$ORIGIN:\$\$ORIGIN/libs' -Wl,--build-id=none"

    strip_and_install_verified_exec "$target" "$work" "build/dropbear" \
        "dropbear" "" "" "libc.so.6,libz.so.1"
}

build_sdcv() {
    local target="$1"
    local patches_dir="$2"
    local work="$TMP_DIR/sdcv_${target}"
    rm -rf "$work"
    mkdir -p "$work/glib_src" "$work/glib_build" "$work/src" "$work/stage"

    stage_zlib_dep "$target" "$work/stage"

    fetch_archive "$GLIB_ARCHIVE" "$GLIB_URL" "$GLIB_SHA256"
    tar -xJf "$SRC_CACHE_DIR/$GLIB_ARCHIVE" --strip-components=1 -C "$work/glib_src"
    patch -s --forward --no-backup-if-mismatch -d "$work/glib_src" -p1 < "$patches_dir/glib/libglib-only.patch"
    patch -s --forward --no-backup-if-mismatch -d "$work/glib_src" -p1 < "$patches_dir/glib/no_regex_support.patch"

    cat > "$work/meson_cross.ini" <<MESON_EOF
[constants]
CPPFLAGS = ['-I/work/stage/include']

[binaries]
c = '/usr/bin/$TARGET_CC'
cpp = '/usr/bin/$TARGET_CXX'
ar = '/usr/bin/$TARGET_AR'
nm = '/usr/bin/riscv64-linux-gnu-nm'
pkgconfig = '/usr/bin/pkg-config'
pkg-config = '/usr/bin/pkg-config'
ranlib = '/usr/bin/riscv64-linux-gnu-ranlib'
strip = 'true'

[built-in options]
buildtype = 'release'
c_args = ['-O3', '-pipe', '-fomit-frame-pointer', '-DNDEBUG', '-fdata-sections', '-ffunction-sections', '-march=rv64gc', '-mabi=lp64d', '-fPIC', '-ffile-prefix-map=/work=.'] + CPPFLAGS
c_link_args = ['-L/work/stage/lib', '-Wl,-O1', '-Wl,--as-needed', '-Wl,--gc-sections', '-Wl,--build-id=none']

[host_machine]
system = 'linux'
cpu_family = 'riscv64'
cpu = 'rv64gc'
endian = 'little'
MESON_EOF

    local jobs
    jobs="$(nproc 2>/dev/null || echo 4)"
    bwrap_run_in_work "$work" env \
        PKG_CONFIG_LIBDIR="/work/stage/lib/pkgconfig" \
        PKG_CONFIG_PATH="" \
        PKG_CONFIG_SYSROOT_DIR="" \
        meson setup /work/glib_build /work/glib_src \
        --cross-file /work/meson_cross.ini \
        --prefix=/usr \
        --libdir=lib \
        --default-library=static \
        -Dglib_assert=false \
        -Dglib_debug=disabled \
        -Dtests=false \
        -Dxattr=false
    bwrap_run_in_work "$work" ninja -C /work/glib_build -j"$jobs" glib/libglib-2.0.a
    bwrap_run_in_work "$work" meson install -C /work/glib_build --tags devel --no-rebuild --destdir /work/glib_dest
    cp -a "$work/glib_dest/usr/." "$work/stage/"
    rm -f "$work/stage/lib/pkgconfig/glib-2.0.pc"

    fetch_archive "$SDCV_ARCHIVE" "$SDCV_URL" "$SDCV_SHA256"
    tar -xzf "$SRC_CACHE_DIR/$SDCV_ARCHIVE" --strip-components=1 -C "$work/src"
    local p
    for p in sdcv-no-unknown-dict-warning.patch sdcv-locale-hack.patch \
             ignore_hidden.patch skip_res_dirs.patch; do
        patch -s --fuzz=0 --no-backup-if-mismatch -d "$work/src" -p1 < "$patches_dir/sdcv/$p"
    done

    write_cmake_toolchain "$work"
    run_cmake_build "$work" "src" "build" "stage" \
        -DENABLE_NLS=False \
        -DWITH_READLINE=False \
        -DBUILD_TESTS=False \
        '-DGLIB2_INCLUDE_DIRS=/work/stage/include/glib-2.0;/work/stage/lib/glib-2.0/include' \
        '-DGLIB2_LIBRARIES=/work/stage/lib/libglib-2.0.a;-pthread' \
        -DZLIB_LIBRARY_RELEASE=/work/stage/lib/libz.so.1 \
        -DZLIB_LIBRARY=/work/stage/lib/libz.so.1 \
        -DZLIB_INCLUDE_DIR=/work/stage/include

    strip_and_install_verified_exec "$target" "$work" "stage/bin/sdcv" \
        "sdcv" "$TARGET_MAX_GLIBCXX" "$TARGET_MAX_CXXABI" \
        "libc.so.6,libgcc_s.so.1,libstdc++.so.6,libz.so.1"
}

should_run() {
    [ -z "$ONLY_LIB" ] || [ "$ONLY_LIB" = "$1" ]
}

BASE_PATCHES="$TMP_DIR/base_patches"
LUA_INC="$TMP_DIR/lua_inc"
prepare_base_patches "$BASE_PATCHES"
prepare_lua_headers "$LUA_INC"

for TARGET in "${TARGETS[@]}"; do
    setup_target_toolchain "$TARGET"
    if [ "$WAVE_M3A1" -eq 1 ]; then
        if should_run "zlib";      then build_zlib "$TARGET"; fi
        if should_run "zstd";      then build_zstd "$TARGET"; fi
        if should_run "xxhash";    then build_xxhash "$TARGET"; fi
        if should_run "utf8proc";  then build_utf8proc "$TARGET"; fi
        if should_run "sqlite";    then build_sqlite "$TARGET"; fi
        if should_run "lpeg";      then build_lpeg "$TARGET" "$BASE_PATCHES" "$LUA_INC"; fi
        if should_run "rapidjson"; then build_rapidjson "$TARGET" "$LUA_INC"; fi
        if should_run "luasocket"; then build_luasocket "$TARGET" "$BASE_PATCHES" "$LUA_INC"; fi
    fi
    if [ "$WAVE_M3A2" -eq 1 ]; then
        if should_run "freetype";  then build_freetype "$TARGET" "$BASE_PATCHES"; fi
        if should_run "harfbuzz";  then build_harfbuzz "$TARGET" "$BASE_PATCHES"; fi
        if should_run "fribidi";   then build_fribidi "$TARGET"; fi
        if should_run "jpeg";      then build_jpeg "$TARGET" "$BASE_PATCHES"; fi
        if should_run "png";       then build_png "$TARGET"; fi
        if should_run "gif";       then build_gif "$TARGET"; fi
        if should_run "webp";      then build_webp "$TARGET" "$BASE_PATCHES"; fi
        if should_run "lodepng";   then build_lodepng "$TARGET"; fi
        if should_run "nnsvg";     then build_nnsvg "$TARGET" "$LUA_INC"; fi
    fi
    if [ "$WAVE_M3B1" -eq 1 ]; then
        if should_run "libressl";  then build_libressl "$TARGET" "$BASE_PATCHES"; fi
        if should_run "luasec";    then build_luasec "$TARGET" "$BASE_PATCHES" "$LUA_INC"; fi
        if should_run "turbo";     then build_turbo "$TARGET"; fi
        if should_run "archive";   then build_archive "$TARGET" "$BASE_PATCHES"; fi
        if should_run "zmq";       then build_zmq "$TARGET" "$BASE_PATCHES"; fi
        if should_run "czmq";      then build_czmq "$TARGET" "$BASE_PATCHES"; fi
    fi
    if [ "$WAVE_M3B2" -eq 1 ]; then
        if should_run "mupdf";     then build_mupdf "$TARGET" "$BASE_PATCHES"; fi
        if should_run "leptonica"; then build_leptonica "$TARGET" "$BASE_PATCHES"; fi
        if should_run "k2pdfopt";  then build_k2pdfopt "$TARGET" "$BASE_PATCHES"; fi
        if should_run "djvu";      then build_djvu "$TARGET" "$BASE_PATCHES" "$LUA_INC"; fi
    fi
    if [ "$WAVE_M3C" -eq 1 ]; then
        if should_run "dropbear";  then build_dropbear "$TARGET" "$BASE_PATCHES"; fi
        if should_run "sdcv";      then build_sdcv "$TARGET" "$BASE_PATCHES"; fi
    fi
done
