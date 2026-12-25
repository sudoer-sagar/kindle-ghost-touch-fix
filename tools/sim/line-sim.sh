#!/bin/bash
# Tries out the recorder for a line that drops (hush-usb-line.lua) with a pretend state file.
# Usage: bash tools/sim/line-sim.sh [LUAJIT]      (Linux: WSL is fine)
J=${1:-$HOME/koemu/root/lib/koreader/luajit}
HERE=$(cd "$(dirname "$0")" && pwd); T=$(mktemp -d); trap 'pkill -9 -f "$T/line.lua"; rm -rf "$T"' EXIT
tr -d '\r' <"$HERE/../../kindle-root/koreader/hush-usb-line.lua" >"$T/line.lua"
good=0 bad=0
check() { if [ "$1" = 0 ]; then good=$((good + 1)); echo "ok   $2"; else bad=$((bad + 1)); echo "FAIL $2"; fi; }
line() { printf '%s\n' "$1" >"$T/new"; mv -f "$T/new" "$T/state"; }
line configured
sh -c "'$J' '$T/line.lua' '$T/out' '$T/state' 2>'$T/err' & echo \$! >'$T/pid'; sleep 60" &
PARENT=$!
sleep 3
P=$(cat "$T/pid")
kill -0 "$P"; check $? "it runs"
[ ! -e "$T/out" ]; check $? "nothing is written while the line is fine"
line suspended; sleep 0.4; line configured; sleep 4
[ "$(grep -c '^== ' "$T/out")" = 1 ]; check $? "a dropout is written down, once"
grep -q -- '-- .* from configured to suspended' "$T/out"; check $? "with the moment and what the line changed to"
[ "$(grep -cE '^[0-9.]+ (configured|suspended)' "$T/out")" -ge 100 ]; check $? "with at least 100 looks around it"
[ "$(grep -cE '^[0-9.]+-[0-9.]+ .*\(' "$T/out")" -ge 2 ]; check $? "with the programs that were awake"
grep -qE '^in [0-9]+ s: [0-9]+ .* = [0-9]+' "$T/out"; check $? "and what each part has done since the start"
line suspended; sleep 0.4; line configured; sleep 4
[ "$(grep -c '^== ' "$T/out")" = 2 ]; check $? "the next one too"
echo "$(cut -d. -f1 /proc/uptime) 1" >"$T/off.done"
line powered; sleep 0.4; line configured; sleep 4
[ "$(grep -c '^== ' "$T/out")" = 2 ]; check $? "but not when the helper has let go of the line itself"
CPU=$(awk '{ print $14 + $15 }' "/proc/$P/stat"); echo "     (processor time so far: ${CPU} ticks)"
kill "$PARENT"; pkill -P "$PARENT" sleep; sleep 1
kill -0 "$P" 2>/dev/null; [ $? != 0 ]; check $? "it ends when the script that started it is gone"
[ ! -s "$T/err" ]; check $? "no error message"; cat "$T/err"
[ "$bad" = 0 ] && echo "RESULT PASS $good" || echo "RESULT FAIL $bad of $((good + bad))"
exit "$bad"
