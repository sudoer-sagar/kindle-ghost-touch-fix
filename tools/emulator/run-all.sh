#!/bin/bash
# Runs emulator tests side by side, each in its own emulator folder: run-all.sh [test names...]
# Emulator folders are made as needed in ~/koemu-run (programs shared with ~/koemu, books copied). JOBS = how many.
# FROM = another emulator folder to take the books from.
HERE=$(cd "$(dirname "$0")" && pwd)
TESTS=("$@"); [ ${#TESTS[@]} -eq 0 ] && TESTS=(first pages-library pages-more pages-reader taps transfer reader2 reader3 cards choices stress replay refresh refresh-on refresh-more performance hold fixes words usbconnect start recap who handsfree seepages mark mark2 simpleword wordcard repairs net wifi transfer2 alive standstill standstill2 override life net2 robust sorting)
n=${JOBS:-${#TESTS[@]}}; [ "$n" -gt 16 ] && n=16
EMUS=()
for ((w = 0; w < n; w++)); do
    e=$HOME/koemu-run/$w
    if [ ! -d "$e/home/books" ]; then
        mkdir -p "$e/home" "$e/shots"; ln -sfn "$HOME/koemu/root" "$e/root"
        cp -r "${FROM:-$HOME/koemu}/home/." "$e/home/"
    fi
    EMUS+=("$e")
done
for ((w = 0; w < n; w++)); do
    (
        for ((i = w; i < ${#TESTS[@]}; i += n)); do
            t=${TESTS[$i]}
            # (highlights and places of the test before are in the books' folders)
            rm -rf "${EMUS[$w]}/home/books"; cp -r "${FROM:-$HOME/koemu}/home/books" "${EMUS[$w]}/home/"
            # (these two need the same port, so one waits for the other)
            exec 8>/tmp/hush-port.lock; [[ $t == transfer* ]] && flock 8
            out=$(EMU=${EMUS[$w]} RESET=$([ "$t" = first ] && echo new || echo 1) bash "$HERE/emu.sh" "$HERE/tests/$t.lua" "$([ "$t" = wordcard ] && echo 280 || echo "${LIMIT:-150}")" 2>&1 8>&-)
            exec 8>&-
            {
                flock 9
                echo "=== $t (${EMUS[$w]##*/})  $(grep -o 'RESULT.*' <<<"$out" | tail -1)  $(grep -c 'FAIL' <<<"$out") FAIL lines, $(grep -ciE 'error|traceback' <<<"$out") error lines"
                grep -E "FAIL|rror|traceback" <<<"$out" | head -${LINES_MAX:-12} | cut -c1-400
            } 9>/tmp/hush-run-all.lock
        done
    ) &
done
wait
