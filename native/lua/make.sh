#!/bin/bash
set -euo pipefail

readonly SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
readonly WRAP_C="$(realpath "$SCRIPT_DIR/../arm_glibc_wrap.c")"
readonly COMPAT_H="$(realpath "$SCRIPT_DIR/../arm_glibc_compat.h")"
readonly NOBLE_RISCV64_TOOLCHAIN_DIR="${NOBLE_RISCV64_TOOLCHAIN_DIR:-$HOME/.cache/koreader-native/noble-riscv64-toolchain}"
readonly NOBLE_RISCV64_SYSROOT_DIR="${NOBLE_RISCV64_SYSROOT_DIR:-$HOME/.cache/koreader-native/noble-riscv64-sysroot}"
cd "$SCRIPT_DIR"

readonly FFI_SMOKE_LUA="local ffi = require('ffi'); ffi.cdef('int getpid(void); int snprintf(char *s, size_t n, const char *fmt, ...);'); assert(ffi.C.getpid() > 0); local buf = ffi.new('char[32]'); ffi.C.snprintf(buf, 32, 'pid: %d', ffi.C.getpid()); assert(ffi.string(buf):find('^pid: ')); local cb = ffi.cast('int (*)(int, int)', function(a, b) return a + b end); assert(cb(10, 20) == 30); cb:free(); assert(ffi.cast('void (*)()', 0) == nil); assert(ffi.cast('void (*)()', 0) == ffi.nullptr)"

verify_common_elf() {
    local bin="$1"
    local require_lua_api="${2:-1}"

    if ! readelf -h "$bin" | grep -qE "Type:[[:space:]]+EXEC"; then
        echo "Error: Expected ET_EXEC binary for $bin"
        exit 1
    fi
    if readelf -d "$bin" | grep -F "NEEDED" | grep -qE "libffi|libstdc\+\+"; then
        echo "Error: Unexpected forbidden library in NEEDED for $bin"
        exit 1
    fi
    if [ "$(nm -D --defined-only "$bin" | grep -cE ' (ffi_|_Z)')" -ne 0 ]; then
        echo "Error: Forbidden symbols exported in $bin"
        exit 1
    fi
    if [ "$require_lua_api" -eq 1 ] && ! nm -D --defined-only "$bin" | grep -q "lua_newstate"; then
        echo "Error: lua_newstate not exported in $bin"
        exit 1
    fi
}

check_glibc_max_version() {
    local bin="$1"
    local max_ver="$2"
    local versions ver
    versions="$(readelf -V "$bin" | grep -oE 'Name: [^ ]+' | awk '{print $2}' | sort -u || true)"
    if [ -z "$versions" ]; then
        echo "Error: No symbol versions found in $bin"
        exit 1
    fi
    for ver in $versions; do
        if [[ "$ver" != GLIBC_* ]]; then
            echo "Error: Unexpected symbol version '$ver' in $bin"
            exit 1
        fi
        local num="${ver#GLIBC_}"
        if [ "$(printf '%s\n%s\n' "$max_ver" "$num" | sort -V | tail -n 1)" != "$max_ver" ]; then
            echo "Error: Symbol version $ver exceeds GLIBC_$max_ver in $bin"
            exit 1
        fi
    done
}

verify_riscv_elf() {
    local bin="$1"
    local require_lua_api="$2"
    local hdr
    hdr="$(readelf -h "$bin")"
    if ! grep -qE "Class:[[:space:]]+ELF64" <<< "$hdr"; then
        echo "Error: Expected ELF64 binary for $bin"
        exit 1
    fi
    if ! grep -qE "Machine:[[:space:]]+RISC-V" <<< "$hdr"; then
        echo "Error: Expected RISC-V binary for $bin"
        exit 1
    fi
    if ! grep -qE "Flags:.*RVC" <<< "$hdr" || ! grep -qE "Flags:.*double-float ABI" <<< "$hdr"; then
        echo "Error: Expected RVA20 RVC lp64d ABI flags for $bin"
        exit 1
    fi
    local arch_str ext
    arch_str="$(readelf -A "$bin" | sed -nE 's/^[[:space:]]*Tag_RISCV_arch:[[:space:]]*"([^"]+)"$/\1/p' | head -n 1)"
    if [ -z "$arch_str" ]; then
        echo "Error: Missing Tag_RISCV_arch attribute in $bin"
        exit 1
    fi
    for ext in ${arch_str//_/ }; do
        if [[ ! "$ext" =~ ^(rv64i|m|a|f|d|c|zicsr|zifencei|zmmul|zaamo|zalrsc)[0-9]+p[0-9]+$ ]]; then
            echo "Error: Unexpected non-RVA20 RISC-V extension '$ext' ($arch_str) in $bin"
            exit 1
        fi
    done
    verify_common_elf "$bin" "$require_lua_api"
    if ! readelf -l "$bin" | grep -F "program interpreter" | grep -q "/lib/ld-linux-riscv64-lp64d.so.1"; then
        echo "Error: Interpreter check failed for $bin. Expected /lib/ld-linux-riscv64-lp64d.so.1"
        exit 1
    fi
    if ! readelf -d "$bin" | grep -F "(RPATH)" | grep -qF '[$ORIGIN:$ORIGIN/libs]'; then
        echo "Error: Expected RPATH [\$ORIGIN:\$ORIGIN/libs] in $bin"
        exit 1
    fi
    if readelf -d "$bin" | grep -qF "(RUNPATH)"; then
        echo "Error: Unexpected RUNPATH in $bin"
        exit 1
    fi
    check_glibc_max_version "$bin" "2.39"
}

TARGETS=("$@")
if [ ${#TARGETS[@]} -eq 0 ]; then
    TARGETS=("linux" "pw2" "kobo" "legacy")
fi

rm -rf "lua-jit-5.5.1-master" lua-jit-5.5.1.zip
wget "https://github.com/hzj-jie/lua-jit-5.5.1/archive/master.zip" -O lua-jit-5.5.1.zip
echo "Lua archive commit: $(unzip -z lua-jit-5.5.1.zip | tail -n 1)"
unzip lua-jit-5.5.1.zip
rm lua-jit-5.5.1.zip
make -C lua-jit-5.5.1-master fetch

for TARGET in "${TARGETS[@]}"; do
    echo "========================================="
    echo "Building lua for target: $TARGET"
    echo "========================================="
    BUILD_DIR="lua-jit-5.5.1-master-$TARGET"
    rm -rf "$BUILD_DIR"
    cp -a "lua-jit-5.5.1-master" "$BUILD_DIR"
    pushd "$BUILD_DIR"

    if [ "$TARGET" = "linux" ]; then
        make MYLDFLAGS="-Wl,-E -Wl,-rpath,'\$\$ORIGIN:\$\$ORIGIN/libs' -Wl,--disable-new-dtags" all
        cp lua ../../../linux/lua
        cp luac ../../../linux/luac
        popd

        LUA_BIN="$(realpath "$SCRIPT_DIR/../../linux/lua")"
        verify_common_elf "$LUA_BIN" 1
        "$LUA_BIN" -e "$FFI_SMOKE_LUA"
        echo "Target linux lua built and verified successfully."
        continue
    fi

    if [ "$TARGET" = "linux.riscv" ]; then
        if ! command -v bwrap >/dev/null 2>&1 || ! command -v qemu-riscv64 >/dev/null 2>&1 || \
           [ ! -x "$NOBLE_RISCV64_TOOLCHAIN_DIR/usr/bin/riscv64-linux-gnu-gcc" ] || \
           [ ! -e "$NOBLE_RISCV64_SYSROOT_DIR/lib/ld-linux-riscv64-lp64d.so.1" ]; then
            echo "Error: bwrap, qemu-riscv64, or noble riscv64 toolchain/sysroot missing. Run native/set-env.sh --noble-riscv64-only first." >&2
            exit 1
        fi

        ARCH_FLAGS="-march=rv64gc -mabi=lp64d"
        bwrap --ro-bind "$NOBLE_RISCV64_TOOLCHAIN_DIR" / \
            --dev /dev --proc /proc --tmpfs /tmp \
            --bind "$PWD" /work --chdir /work \
            --unshare-pid --die-with-parent \
            --setenv PATH /usr/bin:/bin \
            make -j"$(nproc)" \
            CC="riscv64-linux-gnu-gcc -std=gnu99" \
            CXX="riscv64-linux-gnu-g++" \
            HOST="riscv64-linux-gnu" \
            AR="riscv64-linux-gnu-ar rcu" \
            RANLIB="riscv64-linux-gnu-ranlib" \
            FFI_CFLAGS="$ARCH_FLAGS -O2" \
            MYCFLAGS="-std=c99 -DLUA_USE_LINUX $ARCH_FLAGS" \
            MYCXXFLAGS="$ARCH_FLAGS" \
            MYLDFLAGS="-Wl,-E -Wl,-rpath,'\$\$ORIGIN:\$\$ORIGIN/libs' -Wl,--disable-new-dtags" \
            MYLIBS="-ldl" \
            lua luac

        mkdir -p "$REPO_ROOT/linux.riscv"
        cp lua "$REPO_ROOT/linux.riscv/lua"
        cp luac "$REPO_ROOT/linux.riscv/luac"
        popd

        LUA_BIN="$REPO_ROOT/linux.riscv/lua"
        LUAC_BIN="$REPO_ROOT/linux.riscv/luac"
        verify_riscv_elf "$LUA_BIN" 1
        verify_riscv_elf "$LUAC_BIN" 0

        qemu-riscv64 -L "$NOBLE_RISCV64_SYSROOT_DIR" "$LUA_BIN" -v
        qemu-riscv64 -L "$NOBLE_RISCV64_SYSROOT_DIR" "$LUA_BIN" \
            -e "local ffi = require('ffi'); assert(ffi.os == 'Linux'); assert(ffi.arch == 'riscv64'); assert(jit.arch == 'riscv64'); $FFI_SMOKE_LUA"

        LUAC_TMP_DIR="$(mktemp -d)"
        (
            trap 'rm -rf "$LUAC_TMP_DIR"' EXIT
            cat > "$LUAC_TMP_DIR/smoke.lua" <<'EOF'
local sum = 0LL
for i = 1, 5 do
    i = i + 1
    sum = sum + i
end
assert(sum == 20LL and type(sum) == "number")
EOF
            qemu-riscv64 -L "$NOBLE_RISCV64_SYSROOT_DIR" "$LUAC_BIN" -o "$LUAC_TMP_DIR/smoke.luac" "$LUAC_TMP_DIR/smoke.lua"
            qemu-riscv64 -L "$NOBLE_RISCV64_SYSROOT_DIR" "$LUA_BIN" "$LUAC_TMP_DIR/smoke.luac"
        )
        echo "Target linux.riscv lua and luac built and verified successfully."
        continue
    fi

    case "$TARGET" in
        pw2)
            CC="arm-linux-gnueabi-gcc"
            ARCH_FLAGS="-march=armv7-a -mfpu=neon -mfloat-abi=softfp"
            INTERP="/lib/ld-linux.so.3"
            SYSROOT="/usr/arm-linux-gnueabi"
            ;;
        kobo)
            CC="arm-linux-gnueabihf-gcc"
            ARCH_FLAGS="-march=armv7-a -mfpu=neon -mfloat-abi=hard"
            INTERP="/lib/ld-linux-armhf.so.3"
            SYSROOT="/usr/arm-linux-gnueabihf"
            ;;
        legacy)
            CC="arm-linux-gnueabi-gcc"
            ARCH_FLAGS="-march=armv6 -mfpu=vfp -mfloat-abi=softfp"
            INTERP="/lib/ld-linux.so.3"
            SYSROOT="/usr/arm-linux-gnueabi"
            ;;
        *)
            echo "Unknown target: $TARGET"
            exit 1
            ;;
    esac

    $CC -std=gnu99 -c $ARCH_FLAGS -O2 -U_TIME_BITS -U_FILE_OFFSET_BITS \
        -include "$COMPAT_H" "$WRAP_C" -o arm_glibc_wrap.o

    make CC="$CC -std=gnu99" \
         CXX="${CC%-gcc}-g++" \
         HOST="${CC%-gcc}" \
         AR="${CC%-gcc}-ar rcu" \
         RANLIB="${CC%-gcc}-ranlib" \
         FFI_CFLAGS="$ARCH_FLAGS -O2 -U_TIME_BITS -U_FILE_OFFSET_BITS -include $COMPAT_H" \
         MYCFLAGS="-DLUA_USE_LINUX $ARCH_FLAGS -U_TIME_BITS -U_FILE_OFFSET_BITS -include $COMPAT_H" \
         MYCXXFLAGS="$ARCH_FLAGS -U_TIME_BITS -U_FILE_OFFSET_BITS -include $COMPAT_H" \
         MYLDFLAGS="-Wl,-E -Wl,-rpath,'\$\$ORIGIN:\$\$ORIGIN/libs' -Wl,--disable-new-dtags -Wl,--wrap=__libc_start_main -Wl,--no-as-needed" \
         MYLIBS="arm_glibc_wrap.o -l:libdl.so.2" \
         lua

    cp lua "../../../$TARGET/lua"
    popd

    # Fail-fast validation checks
    LUA_BIN="$(realpath "$SCRIPT_DIR/../../$TARGET/lua")"
    verify_common_elf "$LUA_BIN" 1

    # 2. Interpreter check
    if ! readelf -l "$LUA_BIN" | grep -F "program interpreter" | grep "$INTERP" > /dev/null; then
        echo "Error: Interpreter check failed for $TARGET/lua. Expected $INTERP"
        exit 1
    fi

    # 3. NEEDED libdl.so.2 check
    if ! readelf -d "$LUA_BIN" | grep -F "NEEDED" | grep "\[libdl\.so\.2\]" > /dev/null; then
        echo "Error: libdl.so.2 missing from NEEDED in $TARGET/lua"
        exit 1
    fi

    # 5. RPATH check
    if ! readelf -d "$LUA_BIN" | grep -E "RPATH|RUNPATH" | grep "\[\\\$ORIGIN:\\\$ORIGIN/libs\]" > /dev/null; then
        echo "Error: Expected RPATH [$ORIGIN:$ORIGIN/libs] in $TARGET/lua"
        exit 1
    fi

    # 6. Symbol versions check (GLIBC <= 2.4 and GCC <= 3.5)
    BAD_VERSIONS=$(readelf -V "$LUA_BIN" | grep -oE 'Name: [^ ]+' | grep -vE '^Name: (GLIBC_2\.4|GCC_3\.[0-5])$' || true)
    if [ -n "$BAD_VERSIONS" ]; then
        echo "Error: Unexpected symbol versions found in $TARGET/lua:"
        echo "$BAD_VERSIONS"
        exit 1
    fi

    # 8. QEMU smoke test
    qemu-arm -L "$SYSROOT" "$LUA_BIN" -v
    qemu-arm -L "$SYSROOT" "$LUA_BIN" -e "$FFI_SMOKE_LUA"
    echo "Target $TARGET lua built and verified successfully."
done

rm -rf "lua-jit-5.5.1-master"*
