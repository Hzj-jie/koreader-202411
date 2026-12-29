#!/bin/bash
set -euo pipefail

readonly SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

for TARGET in "$@"; do
    case "$TARGET" in
        linux|pw2|kobo|legacy) ;;
        *)
            echo "Error: Unknown target '$TARGET' (expected: linux, pw2, kobo, legacy)" >&2
            exit 1
            ;;
    esac
done

"$SCRIPT_DIR/luajit/make.sh" "$@"
"$SCRIPT_DIR/lua/make.sh" "$@"
"$SCRIPT_DIR/base/make.sh" "$@"
