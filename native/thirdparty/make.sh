#!/bin/bash
set -euo pipefail
export LC_ALL=C

readonly SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"

source "$SCRIPT_DIR/../common.sh"

WAVE_M3A1=1
ONLY_LIB=""
TARGETS=()
for arg in "$@"; do
    case "$arg" in
        --m3a1)
            WAVE_M3A1=1
            ;;
        --only=*)
            ONLY_LIB="${arg#--only=}"
            case "$ONLY_LIB" in
                zlib|zstd|xxhash|utf8proc|sqlite|lpeg|rapidjson|luasocket) ;;
                *)
                    echo "Error: Unknown library '$ONLY_LIB' for --only (expected: zlib, zstd, xxhash, utf8proc, sqlite, lpeg, rapidjson, luasocket)" >&2
                    exit 1
                    ;;
            esac
            ;;
        linux.riscv)
            TARGETS+=("$arg")
            ;;
        *)
            echo "Error: Unknown argument '$arg' (expected: [--m3a1] [--only=name] linux.riscv)" >&2
            exit 1
            ;;
    esac
done
if [ ${#TARGETS[@]} -eq 0 ]; then
    TARGETS=("linux.riscv")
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

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

setup_target_toolchain() {
    local target="$1"
    case "$target" in
        linux.riscv)
            require_noble_riscv64_toolchain
            TARGET_CC="riscv64-linux-gnu-gcc"
            TARGET_CXX="riscv64-linux-gnu-g++"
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

compile_and_link_c_objs() {
    local work_root="$1"
    local compiler="$2"
    local out_rel="$3"
    local soname="$4"
    local extra_cflags_str="$5"
    local extra_ldflags_str="$6"
    shift 6
    local srcs=("$@")

    local extra_cflags=()
    local extra_ldflags=()
    read -r -a extra_cflags <<< "$extra_cflags_str"
    read -r -a extra_ldflags <<< "$extra_ldflags_str"

    mkdir -p "$work_root/objs" "$(dirname "$work_root/$out_rel")"

    local objs=()
    local jobs
    jobs="$(nproc 2>/dev/null || echo 4)"
    local pids=()
    local idx=0
    local src obj
    for src in "${srcs[@]}"; do
        obj="objs/$(printf '%03d_%s' "$idx" "$(basename "${src%.*}.o")")"
        idx=$((idx + 1))
        objs+=("$obj")
        bwrap_run_in_work "$work_root" "$compiler" \
            -O3 -pipe -fomit-frame-pointer -DNDEBUG -fPIC \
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

    local soname_flag=()
    if [ -n "$soname" ]; then
        soname_flag=("-Wl,-soname,$soname")
    fi

    bwrap_run_in_work "$work_root" "$compiler" \
        -shared "${soname_flag[@]}" \
        -Wl,-O1 -Wl,--as-needed \
        -Wl,--disable-new-dtags '-Wl,-rpath,$ORIGIN' '-Wl,-rpath,$ORIGIN/libs' \
        -Wl,--build-id=none \
        "${objs[@]}" \
        "${extra_ldflags[@]}" \
        -o "$out_rel"
    bwrap_run_in_work "$work_root" "$TARGET_STRIP" --strip-unneeded "$out_rel"
}

install_verified_lib() {
    local target="$1"
    local src_so="$2"
    local dest_rel="$3"
    local soname="$4"
    local max_glibcxx="$5"
    local max_cxxabi="$6"
    local needed_csv="$7"
    shift 7

    verify_shared_lib "$target" "$src_so" "$soname" \
        "$TARGET_MAX_GLIBC" "$max_glibcxx" "$max_cxxabi" "$@"
    local needed_arr=()
    IFS=',' read -r -a needed_arr <<< "$needed_csv"
    verify_needed_libs "$target" "$src_so" "${needed_arr[@]}"

    mkdir -p "$REPO_ROOT/$target/$(dirname "$dest_rel")"
    install -m 755 "$src_so" "$REPO_ROOT/$target/$dest_rel"
    echo "Target $target $dest_rel built and verified successfully."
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

    rm -rf "$work/objs"
    compile_and_link_c_objs "$work" "$TARGET_CC" "mcore.so" "" \
        "-fvisibility=hidden -Ilua_inc" "" \
        src/compat.c src/mime.c
    install_verified_lib "$target" "$work/mcore.so" "common/mime/mcore.so" "" \
        "" "" "libc.so.6" luaopen_mime_mcore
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
done
