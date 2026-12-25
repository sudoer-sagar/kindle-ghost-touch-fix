#!/bin/bash
# Usage: emu.sh <test.lua> [timeout_s] [start path]
# Runs the KOReader Linux build headless (no window) with this repo's Hush plugin and patch copied in.
# Set up the emulator once with setup.sh. EMU picks another emulator folder (default ~/koemu).
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
PROJ="$(cd "$HERE/../.." && pwd)/kindle-root/koreader"
EMU=${EMU:-$HOME/koemu}; HOMED=$EMU/home
mkdir -p "$HOMED/patches" "$HOMED/plugins" "$HOMED/books" "$EMU/shots"
# RESET=1 starts from the test settings in tests/settings.reader.lua (a fresh install).
if [ "${RESET:-0}" = 1 ]; then sed "s#@BOOKS@#$HOMED/books#g" "$HERE/tests/settings.reader.lua" > "$HOMED/settings.reader.lua"; fi
# RESET=new starts from nothing but the settings that go on a Kindle, as after tools/prepare.ps1.
if [ "${RESET:-0}" = new ]; then
    rm -rf "$HOMED"/{settings,cache,hush,history.lua,defaults.custom.lua,settings.reader.lua,settings.reader.lua.old} "$HOMED"/books/*.sdr
    # (a computer has a colour screen, about which KOReader says something once; this Kindle has none)
    sed "s#/mnt/us/documents#$HOMED/books#g; 0,/^return {/s//return {\n    [\"color_rendering\"] = false,/" "$PROJ/settings.reader.lua" > "$HOMED/settings.reader.lua"
fi
# HUSH_SET='["hush_touch"] = { top = 56, bottom = 56 },' adds a line to them.
if [ -n "${HUSH_SET:-}" ]; then sed -i "0,/^return {/s//return {\n    $HUSH_SET/" "$HOMED/settings.reader.lua"; fi
rm -f "$HOMED/patches/"[0-9]-hush-*.lua
cp "$PROJ/patches/"[0-9]-hush-*.lua "$HOMED/patches/" 2>/dev/null
rm -rf "$HOMED/plugins/hush.koplugin"; [ -d "$PROJ/plugins/hush.koplugin" ] && cp -r "$PROJ/plugins/hush.koplugin" "$HOMED/plugins/"
cp "$HERE/tests/2-zz-hushtest.lua" "$HOMED/patches/"
# The dictionaries (tools/dicts/fetch.sh), where they are there and the emulator has none of its own
if [ -d "$PROJ/data/dict" ] && [ -z "$(ls -A "$HOMED/data/dict/" 2>/dev/null)" ]; then mkdir -p "$HOMED/data"; rm -rf "$HOMED/data/dict"; ln -sfn "$PROJ/data/dict" "$HOMED/data/dict"; fi
# The reading fonts in the same way (KOReader on Linux looks for them in this place)
if [ ! -e "$HOMED/xdg/fonts" ] && [ -d "$PROJ/../fonts" ]; then mkdir -p "$HOMED/xdg"; ln -sfn "$PROJ/../fonts" "$HOMED/xdg/fonts"; fi
cd $EMU/root/lib/koreader
export XDG_DATA_HOME=$HOMED/xdg EXT_FONT_DIR=$HOMED/fonts KO_HOME=$HOMED EMULATE_READER_W=1072 EMULATE_READER_H=1448 EMULATE_READER_DPI=300 SDL_VIDEODRIVER=${SDL_VIDEODRIVER:-offscreen}
export HUSH_TEST="$1" HUSH_SHOTS=$EMU/shots HUSH_TESTS_DIR="$HERE/tests"
# Signs of life and what a watcher (hush-watch.sh) would leave go to a folder of their own.
export HUSH_WATCH_DIR=$EMU/watch; rm -rf "$HUSH_WATCH_DIR"; mkdir -p "$HUSH_WATCH_DIR"
# A test may prepare something before the start: its lines that begin with "-- BEFORE: " are shell commands.
while IFS= read -r line; do eval "$line"; done < <(tr -d '\r' <"$1" | sed -n 's/^-- BEFORE: //p')
timeout ${2:-90} ./luajit reader.lua ${3:-$HOMED/books} > $EMU/last.log 2>&1
echo "exit=$?"
grep -E "HUSHTEST|ERROR|Error|error|traceback|stack" $EMU/last.log | grep -v "fontlist\|font_list" | awk 'NR <= 900 || /HUSHTEST RESULT/'
