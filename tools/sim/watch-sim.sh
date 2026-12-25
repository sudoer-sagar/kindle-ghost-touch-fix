#!/bin/bash
# Checks hush-watch.sh, the watcher that brings KOReader back when it does not react any more, against made-up apps:
# one that is fine, one that hangs, one that is only busy, one that somebody holds, a sleeping Kindle, and so on.
#   bash tools/sim/watch-sim.sh      (Linux or WSL, about 45 seconds; everything happens in a temporary folder)
cd "$(dirname "$0")/../.." || exit 1
W="$PWD/kindle-root/koreader/hush-watch.sh"
SH="$(command -v dash || echo sh)"
ROOT="$(mktemp -d)"; trap 'rm -rf "$ROOT"' EXIT
export HUSH_WATCH_EVERY=0.4 HUSH_WATCH_ROUNDS=5     # looks every 0.4 s, acts after 5 of them
# The app: $1 seconds with signs of life, then $2 = hang | busy | child (a helper of a helper is busy) | gone | deaf (does not end when told to)
cat >"$ROOT/app.py" <<'P'
import os, signal, subprocess, sys, time
T, life, then, book = sys.argv[1], float(sys.argv[2]), sys.argv[3], sys.argv[4]
if then == "deaf": signal.signal(signal.SIGTERM, signal.SIG_IGN)
n, end = 0, time.monotonic() + life
while time.monotonic() < end or life == 0.1 and n < 1: # (0.1 = one sign of life, not more)
    n += 1
    with open(T + "/hush-alive", "w") as f: f.write(f"{os.getpid()} {n}\n{book}\n")
    time.sleep(0.3)
if then == "gone": sys.exit(0)
if then == "busy":
    while True: pass
if then == "child": subprocess.call(["sh", "-c", "sh -c 'while :; do :; done'; true"])
time.sleep(100)
P
cat >"$ROOT/run.sh" <<'R'
sleep 100 & launcher=$!
"$8" "$1" $launcher "$2/ko" & watch=$!
python3 -I "$3/app.py" "$2/t" "$4" "$5" "/mnt/us/documents/A book (1), it's ok.epub" & app=$!
there() { [ -d /proc/$1 ] && ! grep -q "^State:.Z" /proc/$1/status; }
[ "$7" = held ] && { sleep 1.2; kill -STOP $app; }
sleep "$6"
if there $app; then echo left; else echo ended; fi >"$2/result"
[ "$7" = launcher ] && { kill $launcher; wait $launcher; sleep 1; }
if there $watch; then echo watching; else echo over; fi >"$2/watch"
for p in $(ps -o pid= -s $$); do [ "$p" = $$ ] || kill -9 "$p"; done
R
one() { # NAME  LIFE THEN  SECONDS  EXPECTED(ended|left)  [STATE of the Kindle]  [PREPARE command]  [held | launcher (it ends)]
    (
        D="$ROOT/$1"; mkdir -p "$D/t" "$D/ko" "$D/bin"
        printf '#!/bin/sh\n%s\n' "${6:-echo active}" >"$D/bin/lipc-get-prop"; chmod +x "$D/bin/lipc-get-prop"
        export HUSH_WATCH_DIR="$D/t" PATH="$D/bin:$PATH"
        [ -n "$7" ] && (cd "$D" && eval "$7")
        setsid bash "$ROOT/run.sh" "$W" "$D" "$ROOT" "$2" "$3" "$4" "$8" "$SH" >/dev/null 2>&1
        r="$(cat "$D/result")"
        if [ "$r" = "$5" ]; then echo "ok   $1"; else echo "FAIL $1: $r, expected $5"; cat "$D/ko/hush/stuck.log" 2>/dev/null | head -5; fi
    ) >"$ROOT/out-$1" 2>&1 &
}
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: '$2', expected '$3'"; fi; }
one healthy        60  hang 8  left
one hangs          2   hang 8  ended
one busy           2   busy 8  left
one busy-helper    2   child 8 left
one held           60  hang 8  left  "" "" held
one deaf           2   deaf 11 ended
one asleep         2   hang 8  left  "echo screenSaver"
one wakes-up       2   hang 9  ended 'n=$(cat "$HUSH_WATCH_DIR/n" 2>/dev/null || echo 0); echo $((n + 1)) >"$HUSH_WATCH_DIR/n"; [ $n -lt 3 ] && echo screenSaver || echo active'
one no-power-service 2 hang 13 ended "sleep 60"
one never-alive    0   hang 6  left
one new-and-slow   0.1 hang 6  left
one hangs-at-start 0.1 hang 18 ended
one busy-for-ever  2   busy 42 ended
one busy-asleep    2   busy 42 left "echo screenSaver"
one goes-away      1   gone 4  ended
one second-time    2   hang 8  ended "" 'echo $(($(cut -d. -f1 /proc/uptime) - 100)) >t/hush-stuck.last'
one long-ago       2   hang 8  ended "" 'echo 1 >t/hush-stuck.last; [ $(cut -d. -f1 /proc/uptime) -gt 901 ] || export HUSH_WATCH_AGAIN=1'
one launcher-gone  60  hang 2  left  "" "" launcher
one half-written   60  hang 5  left  "" 'printf "12" >t/hush-alive'
wait
{
    cat "$ROOT"/out-*
    S="$ROOT/hangs/t/hush-stuck"
    check "what it leaves for KOReader: the book" "$(sed -n 's/^book=//p' "$S")" "/mnt/us/documents/A book (1), it's ok.epub"
    check "... and nothing about a second time" "$(grep -c again "$S")" 0
    check "the second time within 15 minutes is marked" "$(grep -c '^again=yes' "$ROOT/second-time/t/hush-stuck")" 1
    check "one that was long ago is not" "$(grep -c '^again=yes' "$ROOT/long-ago/t/hush-stuck")" 0
    check "a healthy app leaves nothing" "$(ls "$ROOT/healthy/t" | tr '\n' ' ')" "hush-alive "
    check "what it was waiting for is written down" "$(grep -c 'has not reacted' "$ROOT/hangs/ko/hush/stuck.log")" 1
    check "it goes on watching afterwards" "$(cat "$ROOT/hangs/watch")" watching
    check "it ends together with the launcher" "$(cat "$ROOT/launcher-gone/watch")" over
} | tee "$ROOT/all"
if grep -q FAIL "$ROOT/all"; then echo "RESULT FAIL"; exit 1; fi
echo "RESULT PASS $(grep -c '^ok' "$ROOT/all")"
