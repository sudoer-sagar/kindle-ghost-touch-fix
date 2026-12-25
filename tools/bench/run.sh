#!/bin/bash
# Runs the touch filter bench in the emulator's KOReader folder: tools/bench/run.sh [scenario.lua | recording.csv ...]
# (no arguments: every scenario, basic.lua and hard.lua). EMU picks another emulator copy.
P="$(cd "$(dirname "$0")/../.." && pwd)"
[ $# -eq 0 ] && set -- "$P"/tools/bench/basic.lua "$P"/tools/bench/hard.lua
A=(); for f in "$@"; do A+=("$(realpath "$f")"); done
export BENCH_TMP="${BENCH_TMP:-$(mktemp -d)}"
cd "${EMU:-$HOME/koemu}/root/lib/koreader" || exit 1
timeout "${LIMIT:-60}" ./luajit "$P/tools/bench/touchbench.lua" "$P" "${A[@]}" 2>&1 | grep -v "^ffi\.\|^lib_\|^has monolib\|^$"
exit "${PIPESTATUS[0]}"
