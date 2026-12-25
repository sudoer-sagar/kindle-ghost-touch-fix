#!/bin/bash
# Sets up the KOReader Linux build used by emu.sh (Linux or WSL, x86_64).
# Usage: setup.sh [emulator folder, default ~/koemu]
set -eu
VER=${KOREADER_VERSION:-v2026.07.1}
EMU=${1:-$HOME/koemu}
mkdir -p "$EMU/root" "$EMU/home/books" "$EMU/shots"
TAR="$EMU/koreader-linux-x86_64-$VER.tar.xz"
[ -f "$TAR" ] || curl -fL -o "$TAR" "https://github.com/koreader/koreader/releases/download/$VER/koreader-linux-x86_64-$VER.tar.xz"
tar -xJf "$TAR" -C "$EMU/root"
# The headless run needs SDL2 (offscreen video driver) and a few common libraries.
command -v apt-get >/dev/null && echo "If KOReader fails to start: sudo apt-get install libsdl2-2.0-0 curl"
echo "Emulator ready in $EMU. Books for it: python tools/demo/make_library.py $EMU/home/books kindle-root/fonts. Then: bash tools/emulator/run-all.sh pages-reader"
