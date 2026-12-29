#!/bin/bash
set -euo pipefail

readonly SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
readonly KOX_DIR="${KOX_DIR:-$HOME/x-tools}"
readonly NOBLE_RISCV64_SYSROOT_DIR="${NOBLE_RISCV64_SYSROOT_DIR:-$HOME/.cache/koreader-native/noble-riscv64-sysroot}"
source "$SCRIPT_DIR/../common.sh"

readonly LUAJIT_FORK_URL="${LUAJIT_FORK_URL:-https://github.com/Hzj-jie/LuaJIT-2.1/archive/v2.1.zip}"
readonly SMOKE_LUA="local ffi = require('ffi'); assert(ffi.libc == 'GNU'); local p = table.pack(1, nil, 3, nil); assert(p.n == 4 and p[1] == 1 and p[2] == nil and p[3] == 3 and p[4] == nil); local a, b, c, d = table.unpack(p, 1, p.n); assert(a == 1 and b == nil and c == 3 and d == nil); ffi.cdef('int getpid(void); int snprintf(char *s, size_t n, const char *fmt, ...);'); assert(ffi.C.getpid() > 0); local buf = ffi.new('char[32]'); ffi.C.snprintf(buf, 32, 'pid: %d', ffi.C.getpid()); assert(ffi.string(buf):find('^pid: ')); local cb = ffi.cast('int (*)(int, int)', function(x, y) return x + y end); assert(cb(10, 20) == 30); cb:free(); assert(ffi.cast('void (*)()', 0) == nil); local s = 0; for i = 1, 10000 do s = s + i end; assert(s == 50005000)"

TARGETS=("$@")
if [ ${#TARGETS[@]} -eq 0 ]; then
    TARGETS=("linux" "pw2" "kobo" "legacy")
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

SRC_DIR="$TMP_DIR/luajit-src"
mkdir -p "$SRC_DIR"

if [ -n "${LUAJIT_SRC_DIR:-}" ]; then
    echo "Staging LuaJIT from local git repo: $LUAJIT_SRC_DIR ($(git -C "$LUAJIT_SRC_DIR" rev-parse --short HEAD))"
    git -C "$LUAJIT_SRC_DIR" archive HEAD | tar -x -C "$SRC_DIR"
else
    wget "$LUAJIT_FORK_URL" -O "$TMP_DIR/LuaJIT-2.1.zip"
    echo "LuaJIT archive commit: $(unzip -z "$TMP_DIR/LuaJIT-2.1.zip" | tail -n 1)"
    EXTRACT_DIR="$TMP_DIR/extract"
    mkdir -p "$EXTRACT_DIR"
    unzip -q "$TMP_DIR/LuaJIT-2.1.zip" -d "$EXTRACT_DIR"
    TOP_DIR="$(find "$EXTRACT_DIR" -mindepth 1 -maxdepth 1 -type d | head -n 1)"
    if [ -z "$TOP_DIR" ]; then
        echo "Error: Failed to locate extracted LuaJIT directory" >&2
        exit 1
    fi
    cp -a "$TOP_DIR"/. "$SRC_DIR/"
fi

JIT_SYNCED=0
REF_VMDEF=""

verify_exported_lua_api() {
    local bin="$1"
    local syms
    syms="$(nm -D --defined-only "$bin")"
    if ! grep -q "lua_newstate" <<< "$syms"; then
        echo "Error: lua_newstate not exported in $bin" >&2
        exit 1
    fi
}

sync_or_verify_jit_lua() {
    local built_jit_dir="$1"
    if [ "$JIT_SYNCED" -eq 0 ]; then
        mkdir -p "$REPO_ROOT/koreader/jit"
        cp "$built_jit_dir"/*.lua "$REPO_ROOT/koreader/jit/"
        REF_VMDEF="$REPO_ROOT/koreader/jit/vmdef.lua"
        JIT_SYNCED=1
    elif ! cmp -s "$REF_VMDEF" "$built_jit_dir/vmdef.lua"; then
        echo "Error: vmdef.lua mismatch between targets ($REF_VMDEF vs $built_jit_dir/vmdef.lua)" >&2
        exit 1
    fi
}

for TARGET in "${TARGETS[@]}"; do
    echo "========================================="
    echo "Building luajit for target: $TARGET"
    echo "========================================="
    BUILD_DIR="$TMP_DIR/build-$TARGET"
    cp -a "$SRC_DIR" "$BUILD_DIR"

    if [ "$TARGET" = "linux" ]; then
        if ! command -v bwrap >/dev/null 2>&1 || [ ! -x "$JAMMY_ROOTFS_DIR/usr/bin/gcc" ]; then
            echo "Error: bwrap or Ubuntu 22.04 jammy rootfs ($JAMMY_ROOTFS_DIR) missing. Run native/set-env.sh first." >&2
            exit 1
        fi
        bwrap --ro-bind "$JAMMY_ROOTFS_DIR" / \
            --dev /dev --proc /proc --tmpfs /tmp \
            --bind "$BUILD_DIR" /work --chdir /work \
            --unshare-pid --die-with-parent \
            --setenv PATH /usr/bin:/bin \
            make -j"$(nproc)" amalg \
            LJ_LIBC_NAME=GNU \
            TARGET_LDFLAGS="-Wl,-rpath,'\$\$ORIGIN:\$\$ORIGIN/libs' -Wl,--disable-new-dtags"

        cp "$BUILD_DIR/src/luajit" "$REPO_ROOT/linux/luajit"
        LUAJIT_BIN="$REPO_ROOT/linux/luajit"
        verify_executable "linux" "$LUAJIT_BIN" "2.35" "0" "0"
        verify_needed_libs "linux" "$LUAJIT_BIN" libm.so.6 libgcc_s.so.1 libc.so.6
        verify_exported_lua_api "$LUAJIT_BIN"
        "$LUAJIT_BIN" -v
        "$LUAJIT_BIN" -e "$SMOKE_LUA"
        "$LUAJIT_BIN" -joff -e "$SMOKE_LUA"
        sync_or_verify_jit_lua "$BUILD_DIR/src/jit"
        echo "Target linux luajit built and verified successfully."
        continue
    fi

    if [ "$TARGET" = "linux.riscv" ]; then
        require_noble_riscv64_toolchain
        if ! command -v qemu-riscv64 >/dev/null 2>&1 || \
           [ ! -e "$NOBLE_RISCV64_SYSROOT_DIR/lib/ld-linux-riscv64-lp64d.so.1" ]; then
            echo "Error: qemu-riscv64 or noble riscv64 sysroot ($NOBLE_RISCV64_SYSROOT_DIR) missing. Run native/set-env.sh --noble-riscv64-only first." >&2
            exit 1
        fi

        bwrap_run_in_work "$BUILD_DIR" \
            make -j"$(nproc)" amalg \
            CC=false \
            HOST_CC="gcc" \
            HOST_CFLAGS="-O2" \
            HOST_LDFLAGS="" \
            STATIC_CC="riscv64-linux-gnu-gcc" \
            DYNAMIC_CC="riscv64-linux-gnu-gcc -fPIC" \
            TARGET_LD="riscv64-linux-gnu-gcc" \
            TARGET_AR="riscv64-linux-gnu-ar rcus" \
            TARGET_RANLIB="riscv64-linux-gnu-ranlib" \
            TARGET_STRIP="riscv64-linux-gnu-strip" \
            TARGET_CFLAGS="-march=rv64gc -mabi=lp64d -O2 -DLUAJIT_SECURITY_STRHASH=0 -DLUAJIT_SECURITY_STRID=0" \
            TARGET_LDFLAGS="-Wl,-rpath,'\$\$ORIGIN:\$\$ORIGIN/libs' -Wl,--disable-new-dtags" \
            LJ_LIBC_NAME=GNU

        mkdir -p "$REPO_ROOT/linux.riscv"
        cp "$BUILD_DIR/src/luajit" "$REPO_ROOT/linux.riscv/luajit"
        LUAJIT_BIN="$REPO_ROOT/linux.riscv/luajit"
        verify_executable "linux.riscv" "$LUAJIT_BIN" "2.39" "0" "0"
        if ! readelf -l "$LUAJIT_BIN" | grep -F "program interpreter" | grep -qF "/lib/ld-linux-riscv64-lp64d.so.1"; then
            echo "Error: Interpreter check failed for linux.riscv/luajit" >&2
            exit 1
        fi
        verify_needed_libs "linux.riscv" "$LUAJIT_BIN" libm.so.6 libgcc_s.so.1 libc.so.6
        verify_exported_lua_api "$LUAJIT_BIN"

        DISASM="$(bwrap_run_in_work "$BUILD_DIR" riscv64-linux-gnu-objdump -M no-aliases -d /work/src/luajit)"
        BAD_INSNS="$(awk '/^[[:space:]]+[0-9a-f]+:/ {print $3}' <<< "$DISASM" | grep -E '^(sh1add|sh2add|sh3add|add\.uw|slli\.uw|andn|orn|xnor|clz|ctz|cpop|clzw|ctzw|cpopw|min|max|minu|maxu|orc\.b|rev8|rol|ror|rolw|rorw|rori|roriw|sext\.b|sext\.h|zext\.h|bclr|bext|binv|bset|bclri|bexti|binvi|bseti|czero\.eqz|czero\.nez|fround|froundnx|fleq|fltq|fli|fmvh|fmvp|fcvtmod|th\..*)$' || true)"
        if [ -n "$BAD_INSNS" ]; then
            echo "Error: Non-RVA20 static instructions found in linux.riscv/luajit:" >&2
            echo "$BAD_INSNS" | head -n 20 >&2
            exit 1
        fi

        qemu-riscv64 -L "$NOBLE_RISCV64_SYSROOT_DIR" "$LUAJIT_BIN" -v
        qemu-riscv64 -L "$NOBLE_RISCV64_SYSROOT_DIR" "$LUAJIT_BIN" -e "local ffi = require('ffi'); assert(ffi.os == 'Linux' and ffi.arch == 'riscv64' and jit.arch == 'riscv64'); $SMOKE_LUA"
        qemu-riscv64 -L "$NOBLE_RISCV64_SYSROOT_DIR" "$LUAJIT_BIN" -joff -e "local ffi = require('ffi'); assert(ffi.os == 'Linux' and ffi.arch == 'riscv64' and jit.arch == 'riscv64'); $SMOKE_LUA"
        RVA20_STATUS="$(qemu-riscv64 -cpu rv64,zba=false,zbb=false,zbs=false,zicond=false,zfa=false -L "$NOBLE_RISCV64_SYSROOT_DIR" "$LUAJIT_BIN" -e "local ffi = require('ffi'); assert(ffi.os == 'Linux' and ffi.arch == 'riscv64' and jit.arch == 'riscv64'); $SMOKE_LUA; local st = {jit.status()}; print(table.concat(st, ',', 2))")"
        echo "Strict RVA20 jit features: $RVA20_STATUS"
        if grep -qiE '\b(zba|zbb|zicond|zfa)\b' <<< "$RVA20_STATUS"; then
            echo "Error: Strict RVA20 run reported forbidden extension: $RVA20_STATUS" >&2
            exit 1
        fi
        qemu-riscv64 -cpu rv64,zba=false,zbb=false,zbs=false,zicond=false,zfa=false -L "$NOBLE_RISCV64_SYSROOT_DIR" "$LUAJIT_BIN" -joff -e "local ffi = require('ffi'); assert(ffi.os == 'Linux' and ffi.arch == 'riscv64' and jit.arch == 'riscv64'); $SMOKE_LUA"
        sync_or_verify_jit_lua "$BUILD_DIR/src/jit"
        echo "Target linux.riscv luajit built and verified successfully."
        continue
    fi

    case "$TARGET" in
        pw2)
            TUPLE="arm-kindlepw2-linux-gnueabi"
            ARCH_FLAGS="-march=armv7-a -mfpu=neon -mfloat-abi=softfp"
            INTERP="/lib/ld-linux.so.3"
            SYSROOT="/usr/arm-linux-gnueabi"
            ;;
        kobo)
            TUPLE="arm-kobo-linux-gnueabihf"
            ARCH_FLAGS="-march=armv7-a -mfpu=neon -mfloat-abi=hard"
            INTERP="/lib/ld-linux-armhf.so.3"
            SYSROOT="/usr/arm-linux-gnueabihf"
            ;;
        legacy)
            TUPLE="arm-kindle-linux-gnueabi"
            ARCH_FLAGS="-march=armv6j -mtune=arm1136jf-s -mfpu=vfp -marm -mfloat-abi=softfp -mno-unaligned-access"
            INTERP="/lib/ld-linux.so.3"
            SYSROOT="/usr/arm-linux-gnueabi"
            ;;
        *)
            echo "Unknown target: $TARGET" >&2
            exit 1
            ;;
    esac

    PREFIX="$KOX_DIR/$TUPLE/bin/$TUPLE"
    if [ ! -x "${PREFIX}-gcc" ]; then
        echo "Error: koxtoolchain compiler ${PREFIX}-gcc missing. Run native/set-env.sh first." >&2
        exit 1
    fi

    make -C "$BUILD_DIR" -j"$(nproc)" amalg \
        CC=false \
        HOST_CC="gcc -m32" \
        HOST_CFLAGS="-O2" \
        HOST_LDFLAGS="" \
        STATIC_CC="${PREFIX}-gcc" \
        DYNAMIC_CC="${PREFIX}-gcc -fPIC" \
        TARGET_LD="${PREFIX}-gcc" \
        TARGET_AR="${PREFIX}-ar rcus" \
        TARGET_RANLIB="${PREFIX}-ranlib" \
        TARGET_STRIP="${PREFIX}-strip" \
        TARGET_CFLAGS="$ARCH_FLAGS -O2 -DLUAJIT_SECURITY_STRHASH=0 -DLUAJIT_SECURITY_STRID=0" \
        TARGET_LDFLAGS="-Wl,-rpath,'\$\$ORIGIN:\$\$ORIGIN/libs' -Wl,--disable-new-dtags" \
        LJ_LIBC_NAME=GNU

    cp "$BUILD_DIR/src/luajit" "$REPO_ROOT/$TARGET/luajit"
    LUAJIT_BIN="$REPO_ROOT/$TARGET/luajit"
    if ! readelf -h "$LUAJIT_BIN" | grep -qE 'Type:[[:space:]]+EXEC'; then
        echo "Error: Expected ET_EXEC binary for $TARGET/luajit" >&2
        exit 1
    fi
    verify_executable "$TARGET" "$LUAJIT_BIN" "2.4" "0" "0"
    if ! readelf -l "$LUAJIT_BIN" | grep -F "program interpreter" | grep -qF "$INTERP"; then
        echo "Error: Interpreter check failed for $TARGET/luajit. Expected $INTERP" >&2
        exit 1
    fi
    verify_needed_libs "$TARGET" "$LUAJIT_BIN" libm.so.6 libdl.so.2 libgcc_s.so.1 libc.so.6
    verify_exported_lua_api "$LUAJIT_BIN"
    qemu-arm -L "$SYSROOT" "$LUAJIT_BIN" -v
    qemu-arm -L "$SYSROOT" "$LUAJIT_BIN" -e "$SMOKE_LUA"
    qemu-arm -L "$SYSROOT" "$LUAJIT_BIN" -joff -e "$SMOKE_LUA"
    sync_or_verify_jit_lua "$BUILD_DIR/src/jit"
    echo "Target $TARGET luajit built and verified successfully."
done
