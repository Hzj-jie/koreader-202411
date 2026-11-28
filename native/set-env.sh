#!/bin/bash
set -euo pipefail

sudo apt install \
    gcc g++ make unzip wget zstd patch \
    gcc-arm-linux-gnueabi g++-arm-linux-gnueabi binutils-arm-linux-gnueabi \
    gcc-arm-linux-gnueabihf g++-arm-linux-gnueabihf binutils-arm-linux-gnueabihf \
    qemu-user

readonly KOX_DIR="${KOX_DIR:-$HOME/x-tools}"
readonly KOX_RELEASE="2026.08"
readonly KOX_BASE_URL="https://github.com/koreader/koxtoolchain/releases/download/${KOX_RELEASE}"

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

install_koxtoolchain() {
    local name="$1"
    local tuple="$2"
    local expected_sha256="$3"

    if [ -x "$KOX_DIR/$tuple/bin/$tuple-gcc" ]; then
        echo "koxtoolchain $name ($tuple) already installed in $KOX_DIR/$tuple"
        return 0
    fi

    echo "Installing koxtoolchain $KOX_RELEASE: $name ($tuple) into $KOX_DIR..."
    local archive="$TMP_DIR/${name}.tar.zst"
    wget "${KOX_BASE_URL}/${name}.tar.zst" -O "$archive"
    echo "${expected_sha256}  ${archive}" | sha256sum -c -
    mkdir -p "$KOX_DIR"
    tar --zstd --strip-components=1 -xf "$archive" -C "$KOX_DIR"
    rm -f "$archive"
}

install_koxtoolchain kindle    arm-kindle-linux-gnueabi    4aa5751f5e29268d91999d4754d14ce0d6db5510e46b26bd7b2a8ce25fe09ad8
install_koxtoolchain kindlepw2 arm-kindlepw2-linux-gnueabi 84bc8b4143796ba0c9e6306aefc596ca2e2685cf9174a285bb14f36425de8104
install_koxtoolchain kobo      arm-kobo-linux-gnueabihf    326dd2a2a5ca371073c4ebc783d578f93f4122d83c46b84ec85b9e3ed5ff2305
