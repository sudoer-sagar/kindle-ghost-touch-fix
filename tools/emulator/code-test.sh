#!/bin/bash
# KOReader's program as one file (patches/1-hush-code.lua): made, used, and refused when it is damaged, from another
# version, or when the last start with it failed. Sixteen starts of the emulator; the cases that don't depend on each
# other run side by side, each in an emulator folder of its own. About a minute.
HERE=$(cd "$(dirname "$0")" && pwd)
OUT=$(mktemp -d); trap 'rm -rf "$OUT"' EXIT
place() { # an emulator folder of its own: $E, and Hush's folder in it: $H
    E=$HOME/koemu-run/code-$1; H=$E/home/hush
    if [ ! -d "$E/home/books" ]; then mkdir -p "$E/home" "$E/shots"; ln -sfn "$HOME/koemu/root" "$E/root"; cp -r "${FROM:-$HOME/koemu-demo}/home/." "$E/home/"; fi
    # (bookmarks and places of an earlier run are in the books' folders)
    rm -rf "$E/home/books"; cp -r "${FROM:-$HOME/koemu-demo}/home/books" "$E/home/"
    mkdir -p "$H"; rm -f "$H"/code.* "$H/no-code"
}
run() { # what it is, expected, make a file?
    local out
    out=$(EMU=$E RESET=1 CODE_WANT=$2 CODE_BUILD=$3 bash "$HERE/emu.sh" "$HERE/tests/code.lua" 60 2>&1)
    echo "=== $1: $(grep -o 'RESULT.*' <<<"$out" | tail -1)"; grep "FAIL\|rror" <<<"$out" | head -5 | cut -c1-300
    grep -a "Hush: the ready\|Hush: started\|Hush: program file\|Hush: a program" "$E/last.log" | cut -c1-160
    grep -q "RESULT PASS" <<<"$out" || touch "$OUT/fail"
}
good() { cp "$OUT/keep.bin" "$H/code.bin"; }
spoil() { good; printf 'X' | dd of="$H/code.bin" bs=1 seek="$1" conv=notrunc 2>/dev/null; }

place make; run "no file yet" none all
cp "$H/code.bin" "$OUT/keep.bin" || { echo "no file was made: code-test FAIL"; exit 1; }

used() { good; run "started from it" used; }
wrong() { spoil 400000; run "one byte is wrong" none 1; }
short() { head -c 700000 "$OUT/keep.bin" >"$H/code.bin"; run "cut off" none; }
second() { spoil $(($(stat -c %s "$OUT/keep.bin") - 2000)); run "a byte in the reading code is wrong" half; }
other() { sed '1s/v20/v19/' "$OUT/keep.bin" >"$H/code.bin"; run "from another version" none; }
failed() {
    good; touch "$H/code.try"; run "the last start with it failed" none
    [ -e "$H/code.failed" ] || { echo "the failed start was not counted"; touch "$OUT/fail"; }
    good; run "the next one works" used
    [ -e "$H/code.failed" ] && { echo "code.failed is still there after a good start"; touch "$OUT/fail"; }
}
twice() {
    good; touch "$H/code.try"; run "a start failed" none
    good; touch "$H/code.try"; run "and once more: given up" given-up
    good; run "still given up" given-up
    good; run "the third good start since" given-up
    rm -f "$H/code.bin" # (as on the Kindle: thrown away when it failed)
    run "a new chance: a file is made again" none all
    run "and it is used" used
    [ -e "$H/code.failed" ] && { echo "code.failed is still there after the new chance worked"; touch "$OUT/fail"; }
}
again() { # the new chance fails as well: off at once, and twice as long
    good; echo "2 $(head -1 "$OUT/keep.bin" | cut -d' ' -f2) 3 3" >"$H/code.failed"; touch "$H/code.try"; run "the new chance failed" given-up
    grep -q "^3 [^ ]* 1 6$" "$H/code.failed" || { echo "not waiting longer: $(cat "$H/code.failed")"; touch "$OUT/fail"; }
}
off() {
    local out
    good; touch "$H/no-code"; out=$(EMU=$E RESET=1 CODE_WANT=x bash "$HERE/emu.sh" "$HERE/tests/taps.lua" 60 2>&1)
    echo "=== switched off: $(grep -o 'RESULT.*' <<<"$out" | tail -1)"; grep -q "RESULT PASS" <<<"$out" || touch "$OUT/fail"
    grep -a "Hush: started from" "$E/last.log" && touch "$OUT/fail"
}
CASES=(used wrong short second other failed twice again off)
for c in "${CASES[@]}"; do ( place "$c"; "$c" >"$OUT/$c.txt" 2>&1; rm -f "$H"/code.* "$H/no-code" ) & done
wait
for c in "${CASES[@]}"; do cat "$OUT/$c.txt"; done
[ ! -e "$OUT/fail" ] && echo "code-test PASS" || { echo "code-test FAIL"; exit 1; }
