#!/bin/sh

show_help() {
    echo "Usage: $0 [-h|--help] [-d|--delete] [path]"
    echo "Remove Kindle /mnt/us/system directory and replace it with a text file"
    echo "to block native OS updates, indexing, and background resource usage."
    echo ""
    echo "Warning: Removing /mnt/us/system permanently deletes native Kindle OS"
    echo "data (search indexes, thumbnails, OTA logs, .assets). Stop the native"
    echo "framework or run while the framework is stopped to avoid open files."
    echo ""
    echo "Options:"
    echo "  -h, --help    Show this help message"
    echo "  -d, --delete  Remove the directory and create the blocking text file"
    echo "                (default is dry-run)"
}

DRY_RUN=true
TARGET="/mnt/us/system"
HAS_TARGET=false

while [ "$#" -gt 0 ]; do
    case "$1" in
        -h|--help)
            show_help
            exit 0
            ;;
        -d|--delete)
            DRY_RUN=false
            shift
            ;;
        -*)
            echo "Unknown option: $1" >&2
            show_help >&2
            exit 1
            ;;
        *)
            if [ "$HAS_TARGET" = true ]; then
                echo "Error: Unexpected extra argument '$1'." >&2
                exit 1
            fi
            TARGET="$1"
            HAS_TARGET=true
            shift
            ;;
    esac
done

while case "$TARGET" in */) [ "$TARGET" != "/" ] ;; *) false ;; esac; do
    TARGET="${TARGET%/}"
done

case "$TARGET" in
    ""|"/"|"."|".."|*/.|*/..)
        echo "Error: Invalid target '$TARGET'." >&2
        exit 1
        ;;
esac

case "$TARGET" in
    */*)
        PARENT_DIR="${TARGET%/*}"
        while case "$PARENT_DIR" in */) [ "$PARENT_DIR" != "/" ] ;; *) false ;; esac; do
            PARENT_DIR="${PARENT_DIR%/}"
        done
        [ -n "$PARENT_DIR" ] || PARENT_DIR="/"
        ;;
    *)
        PARENT_DIR="."
        ;;
esac

if [ ! -d "$PARENT_DIR" ]; then
    echo "Error: Parent directory '$PARENT_DIR' does not exist." >&2
    exit 1
fi

if [ -L "$TARGET" ]; then
    echo "Error: '$TARGET' is a symlink; refusing to remove." >&2
    exit 1
fi

if [ -f "$TARGET" ]; then
    echo "'$TARGET' is already a regular file; nothing to do."
    exit 0
fi

if [ -d "$TARGET" ]; then
    if [ "$DRY_RUN" = true ]; then
        echo "[DRY-RUN] Warning: removing '$TARGET' permanently deletes native Kindle OS data."
        echo "[DRY-RUN] Would remove directory '$TARGET' and create regular text file '$TARGET'."
        echo "Use -d or --delete to apply changes."
        exit 0
    fi
    echo "Removing directory: $TARGET"
    if ! rm -rf "$TARGET"; then
        echo "Error: Failed to remove directory '$TARGET'." >&2
        exit 1
    fi
    if [ -e "$TARGET" ] || [ -L "$TARGET" ]; then
        echo "Error: '$TARGET' still exists after removal." >&2
        exit 1
    fi
elif [ -e "$TARGET" ]; then
    echo "Error: '$TARGET' exists and is neither a directory nor a regular file." >&2
    exit 1
elif [ "$DRY_RUN" = true ]; then
    echo "[DRY-RUN] '$TARGET' does not exist."
    echo "[DRY-RUN] Would create regular text file '$TARGET'."
    echo "Use -d or --delete to apply changes."
    exit 0
fi

if ! echo "Blocked by KOReader remove-system.sh to prevent native Kindle OS updates and indexing." > "$TARGET"; then
    echo "Error: Failed to create file '$TARGET'." >&2
    exit 1
fi
sync
echo "Created blocking file: $TARGET"
