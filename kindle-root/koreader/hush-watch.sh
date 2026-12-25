#!/bin/sh
# Hush: brings KOReader back when it has stopped reacting.
# KOReader gives a sign of life every 10 seconds: a number that goes up in /var/tmp/hush-alive, with its process
# number and the open book. When that number stands still for a minute in which the Kindle was awake, and KOReader and
# its helpers did not use the processor either (opening a very big book does), only a new start helps. A KOReader that
# has only just started gets five minutes, and one that is busy all the time a quarter of an hour. The launcher
# (koreader.sh) starts KOReader again whenever it ends, and Hush opens the same book.
# While the Kindle sleeps nothing is counted. What KOReader was waiting for is written to koreader/hush/stuck.log.
# Started and stopped by koreader.sh.   Off switch: create koreader/hush-no-watch on the Kindle drive.
# hush-watch.sh LAUNCHER KOREADER_DIR
LAUNCHER="${1:-0}"
KO="${2:-/mnt/us/koreader}"
T="${HUSH_WATCH_DIR:-/var/tmp}"      # (another folder only in tests)
EVERY="${HUSH_WATCH_EVERY:-10}"      # seconds from one look to the next
ROUNDS="${HUSH_WATCH_ROUNDS:-6}"     # looks without any change
IDLE=5                               # hundredths of a second of processor time per look that still count as nothing
AGAIN="${HUSH_WATCH_AGAIN:-900}"     # a second standstill within this many seconds: do not open that book again
PROC="${HUSH_WATCH_PROC:-/proc}"
cd / || exit 0                       # (nothing here may keep the shared drive busy)

uptime_s() { read -r up rest <"$PROC/uptime"; echo "${up%.*}"; }

# Runs a command for a few seconds at most.  within SECONDS command...
within() {
    limit=$1; shift
    "$@" & job=$!
    (
        n=0
        while kill -0 "$job"; do
            [ $n -ge $((limit * 5)) ] && { kill -9 "$job"; break; }
            usleep 200000 || sleep 0.2
            n=$((n + 1))
        done
    ) >/dev/null 2>&1 &
    wait "$job" 2>/dev/null
}

# The fields of /proc/N/stat after the name (which may contain anything): S PPID ...
fields() { read -r line <"$PROC/$1/stat" 2>/dev/null || return 1; echo "${line##*) }"; }

# Processor time of KOReader and of everything it has started, in hundredths of a second. (Helpers of helpers too: they
# belong to the same session. The launcher's own part of it, this watcher, is left out.)
used() {
    f="$(fields "$1")" || return 1
    # shellcheck disable=SC2086
    set -- "$1" $f
    main="$1" session="$5" sum=0
    for s in "$PROC"/[0-9]*/stat; do
        read -r line <"$s" 2>/dev/null || continue
        p="${s%/stat}"; p="${p##*/}"
        # shellcheck disable=SC2086
        set -- ${line##*) }
        [ "$4" = "$session" ] || [ "$2" = "$main" ] || [ "$p" = "$main" ] || continue
        [ "$p" = "$$" ] || [ "$2" = "$$" ] || sum=$((sum + ${12} + ${13} + ${14} + ${15}))
    done
    echo "$sum"
}

# Is the Kindle awake? (No answer from the power service within 5 seconds does not count as sleep.)
awake() {
    within 5 lipc-get-prop com.lab126.powerd state >"$T/hush-watch.state" 2>/dev/null
    state=""; read -r state <"$T/hush-watch.state"
    case "$state" in ""|active*|charging*) return 0 ;; esac
    return 1
}

note() {
    log="$KO/hush/stuck.log"
    mkdir -p "$KO/hush" 2>/dev/null
    [ "$(wc -c <"$log" 2>/dev/null || echo 0)" -gt 200000 ] && tail -c 100000 "$log" >"$log.new" && mv -f "$log.new" "$log"
    {
        echo "=== $(date '+%Y-%m-%d %H:%M:%S'): KOReader (process $1) has not reacted for about $2 seconds"
        for t in "$PROC/$1"/task/*; do
            echo "$(cat "$t/comm") $(sed -n 's/^State:[[:space:]]*//p' "$t/status") waits in: $(cat "$t/wchan") call: $(cat "$t/syscall")"
        done
        echo "its helpers: $(for s in "$PROC"/[0-9]*/stat; do read -r l <"$s" && r="${l##*) }" && r="${r#* }" && [ "${r%% *}" = "$1" ] && p="${s%/stat}" && tr '\0' ' ' <"$p/cmdline" && echo '; '; done)"
    } >>"$log" 2>/dev/null
    [ -x /bin/gdb ] && within 12 /bin/gdb -nx -batch -p "$1" -ex "set pagination off" -ex "thread apply all bt 25" </dev/null 2>/dev/null \
        | grep -E "^(#|Thread)" >>"$log" 2>/dev/null
}

seen="" beats=0 quiet=0 before=0 looks=0
while sleep "$EVERY"; do
    kill -0 "$LAUNCHER" 2>/dev/null || exit 0
    pid="" beat="" book=""
    [ -f "$T/hush-alive" ] && { read -r pid beat; read -r book; } <"$T/hush-alive"
    case "$pid$beat" in ''|*[!0-9]*) quiet=0; continue ;; esac  # (nothing there yet, or just being written)
    if [ "$pid $beat" != "$seen" ]; then
        [ "${seen%% *}" = "$pid" ] && beats=$((beats + 1)) || beats=0
        seen="$pid $beat"; quiet=0; before=""; looks=0
        continue
    fi
    state="$(fields "$pid")" || { quiet=0; continue; }          # it has ended: the launcher sees to that
    case "$state" in [TtZX]*) quiet=0; looks=0; continue ;; esac  # somebody is holding it on purpose
    now="$(used "$pid")" || continue
    looks=$((looks + 1)); need=$ROUNDS
    [ "$beats" -gt 0 ] || need=$((ROUNDS * 5))                  # it is still starting
    if [ $((now - ${before:-$now})) -gt "$IDLE" ]; then quiet=0; else quiet=$((quiet + 1)); fi  # is it busy?
    before="$now"
    [ "$quiet" -lt "$need" ] && [ "$looks" -lt $((ROUNDS * 15)) ] && continue
    awake || { [ "$quiet" -lt "$need" ] || quiet=$((need - 1)); looks=$((looks - 1)); continue; }  # on a sleeping Kindle nobody waits
    { read -r pid2 beat2; } <"$T/hush-alive"
    [ "$pid2 $beat2" = "$seen" ] || continue
    seconds=$((looks * ${EVERY%%.*}))
    at="$(uptime_s)"; last=0; [ -f "$T/hush-stuck.last" ] && read -r last <"$T/hush-stuck.last"
    note "$pid" "$seconds"
    {
        echo "seconds=$seconds"
        [ "${last:-0}" -gt 0 ] && [ $((at - last)) -lt "$AGAIN" ] && echo "again=yes"
        echo "book=$book"
    } >"$T/hush-stuck"
    echo "$at" >"$T/hush-stuck.last"
    kill -TERM "$pid" 2>/dev/null
    n=0; while [ -d "$PROC/$pid" ] && [ $n -lt 3 ]; do sleep 1; n=$((n + 1)); done
    [ -d "$PROC/$pid" ] && kill -KILL "$pid" 2>/dev/null
    n=0; while [ -d "$PROC/$pid" ] && [ $n -lt 10 ]; do sleep 1; n=$((n + 1)); done
    if [ -d "$PROC/$pid" ]; then
        case "$(fields "$pid")" in
            Z*) ;;
            *)  # It hangs inside the system: only the power button helps (hold it for 15 seconds, let go, wait 2 minutes).
                echo "    it could not be ended" >>"$KO/hush/stuck.log"
                rm -f "$T/hush-stuck"
                exit 0 ;;
        esac
    fi
    echo "    ended, the launcher starts it again" >>"$KO/hush/stuck.log"
    seen=""; beats=0; quiet=0; looks=0
done
# hush-watch: end
