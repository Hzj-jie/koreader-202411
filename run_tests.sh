#!/usr/bin/env bash
# KOReader Test Suite Sandboxed Execution Entry.
# usage: ./run_tests.sh [platform_directory] [test_file]

set -eo pipefail

# Export the absolute path to the workspace root so sandboxed workers can resolve
# absolute paths to host resources (like linux/test_helper.lua).
export KO_WORKSPACE_DIR="$(pwd)"

# Unset developer-specific emulator and font environment variables to guarantee a
# standardized and deterministic test environment on all host workstations.
unset EMULATE_READER_DPI
unset EMULATE_READER_VIEWPORT
unset EMULATE_READER_FORCE_PORTRAIT
unset DISABLE_TOUCH
unset EMULATE_BB_TYPE
unset EXT_FONT_DIR

# Parse command line arguments to extract the target platform directory and optional test file/directory
PLATFORM_DIR="linux"
TEST_FILE=""

if [ -n "$1" ]; then
    if [ -d "$1" ]; then
        # First arg is a platform directory (e.g. ./run_tests.sh linux)
        PLATFORM_DIR="$1"
        if [ -n "$2" ]; then
            TEST_FILE="$2"
        fi
    else
        # First arg is not a directory. Maybe it's a file path like linux/spec/unit/device_spec.lua or spec/unit/device_spec.lua
        first_segment="${1%%/*}"
        if [ -d "$first_segment" ]; then
            PLATFORM_DIR="$first_segment"
            TEST_FILE="${1#$first_segment/}"
        else
            # No platform prefix, e.g. ./run_tests.sh spec/unit/device_spec.lua
            TEST_FILE="$1"
        fi
    fi
fi

# Validate that the selected execution platform folder actually exists
if [ ! -d "$PLATFORM_DIR" ]; then
    echo "[!] Error: Selected platform environment directory '$PLATFORM_DIR' does not exist."
    exit 1
fi

# Clean up host screenshots directory from previous runs to prevent stale images
rm -rf "$PLATFORM_DIR/screenshots"

# Verify that the specified test file exists if provided
if [ -n "$TEST_FILE" ]; then
    if [ ! -e "$PLATFORM_DIR/$TEST_FILE" ]; then
        echo "[!] Error: Test file or directory '$TEST_FILE' does not exist inside $PLATFORM_DIR/."
        exit 1
    fi
fi

# Prepare and enter sandbox
source ./prepare_sandbox_env.sh "$PLATFORM_DIR"

# Default to ./luajit when available, otherwise fall back to ./lua
if [ -z "${LUA:-}" ]; then
    if [ -x ./luajit ]; then
        LUA="./luajit"
    else
        LUA="./lua"
    fi
fi

RUNNER_CMD="$LUA"
if [ "$(basename "$PLATFORM_PATH")" = "linux.riscv" ] && [ "$(uname -m)" != "riscv64" ]; then
    SYSROOT_RISCV64="${NOBLE_RISCV64_SYSROOT_DIR:-$HOME/.cache/koreader-native/noble-riscv64-sysroot}"
    if ! command -v qemu-riscv64 >/dev/null 2>&1 || \
       [ ! -e "$SYSROOT_RISCV64/lib/ld-linux-riscv64-lp64d.so.1" ] || \
       [ -e "$SYSROOT_RISCV64/tmp" ] || \
       [ ! -f "$SYSROOT_RISCV64/usr/share/lua/5.1/busted/runner.lua" ] || \
       [ ! -e "$SYSROOT_RISCV64/usr/lib/riscv64-linux-gnu/lua/5.1/system/core.so" ] || \
       [ ! -e "$SYSROOT_RISCV64/usr/lib/riscv64-linux-gnu/libSDL2-2.0.so.0" ]; then
        echo "[!] Error: qemu-riscv64 and noble riscv64 busted sysroot ($SYSROOT_RISCV64) are required to run linux.riscv tests on $(uname -m). Run native/set-env.sh --noble-riscv64-only first." >&2
        exit 1
    fi
    export QEMU_LD_PREFIX="$SYSROOT_RISCV64"
    case "$LUA" in
        qemu-riscv64*) ;;
        *) RUNNER_CMD="qemu-riscv64 $LUA" ;;
    esac
fi
export KO_TEST_LUA="$RUNNER_CMD"

# Run the test runner
export SDL_VIDEODRIVER=dummy
if [ -n "$TEST_FILE" ]; then
    exit_code=0
    $RUNNER_CMD $LUAFLAGS test_runner.lua "$TEST_FILE" || exit_code=$?
    exit $exit_code
else
    exit_code=0
    start_time=$(date +%s)
    $RUNNER_CMD $LUAFLAGS test_runner.lua || exit_code=$?
    end_time=$(date +%s)
    elapsed=$((end_time - start_time))
    echo "========================================================================="
    echo "    Total time:       ${elapsed}s"
    echo "========================================================================="
    exit $exit_code
fi
