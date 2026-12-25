#!/bin/sh
# Hush: stands in for the Kindle's /lib/udev/bin/notifyusb while a computer has the drive (put there by hush-usb.sh
# with a bind mount: nothing on the Kindle's system partition changes, and a restart undoes it).
#
# Why: when the USB line blinks (a loose plug, a tired cable, a computer waking up), the Kindle's own software takes
# the drive away from the computer at once, checks nothing, mounts it, and hands it over again seconds later or not at
# all. A computer that was copying a book finds its drive gone. So "the line was lost" is held back for a while here:
#   - the line works again: nobody hears about the blink, and the drive never left the computer;
#   - the cable is out (no power on it), or the line stays dead for HOLD_CS: the event goes to the original script;
#   - everything else (the computer ejects the drive, plugs) goes to the original script at once.
# It also tells hush-usb.sh when the computer has ejected the drive.
DIR="${HB_DIR:-/var/tmp/hush-usb.d}"
ORIG="$DIR/orig"
LOG="${HB_LOG:-/var/tmp/hush-usb.log}"
TARGET="${HB_TARGET:-/lib/udev/bin/notifyusb}"
UDC="${HB_UDC:-/sys/class/udc/ci_hdrc.0}"
AC="${HB_AC:-/sys/class/power_supply/bd71827_ac/online}"
PROC="${HB_PROC:-/proc}"
UPTIME="${HB_UPTIME:-/proc/uptime}"
HOLD_CS="${HB_HOLD_CS:-2000}" # 20 s, in hundredths: the longest dropout that healed by itself took 10
TOKEN_CS=500                  # how long the "works again" of a hidden blink is waited for

[ "$1" = "--selftest" ] && exit 0

say() { echo "$(date '+%H:%M:%S') line: $*" >>"$LOG" 2>/dev/null; }
now() { read -r up _ <"$UPTIME"; s=${up%.*}; f=${up#*.}; f=${f#0}; echo $((s * 100 + ${f:-0})); }
nap() { usleep 100000 2>/dev/null || sleep 0.1 2>/dev/null || sleep 1; }
configured() { st=; read -r st 2>/dev/null <"$UDC/state"; [ "$st" = configured ]; }
powered() { p=1; read -r p 2>/dev/null <"$AC"; [ "$p" != 0 ]; }
exported() { [ -n "$(cat "$UDC/device/gadget/lun0/file" 2>/dev/null)" ]; }

# Run the original with the environment udev gave us.
pass() {
    if [ -r "$ORIG" ]; then sh "$ORIG"
    else # the copy is gone: the events that matter
        case "$ACTION" in
            online) lipc-send-event -r 3 com.lab126.hal usbConfigured ;;
            offline) lipc-send-event -r 3 com.lab126.hal usbUnconfigured ${UNPLUG:+-s $UNPLUG} ;;
            add) lipc-send-event -r 3 com.lab126.hal usbPlugIn ;;
            remove) lipc-send-event -r 3 com.lab126.hal usbPlugOut ;;
        esac
    fi
}

lock() {
    n=0 w=0
    until mkdir "$DIR/lock" 2>/dev/null; do
        n=$((n + 1))
        if [ "$n" -ge 30 ]; then
            n=0 w=$((w + 1))
            # Still passing on an event: wait for it, or the events would arrive in the wrong order.
            l=; read -r l 2>/dev/null <"$DIR/lock/pid"
            [ "$w" -le 3 ] && [ -n "$l" ] && kill -0 "$l" 2>/dev/null && continue
            # Its owner was killed, or something is very wrong: go on rather than lose an event.
            say "breaking a stale lock"
            rm -rf "$DIR/lock"
            [ -d "$DIR" ] && [ "$w" -le 5 ] || return 0
        fi
        nap
    done
    echo $$ 2>/dev/null >"$DIR/lock/pid"
}
unlock() { rm -rf "$DIR/lock"; }

hidden() { # a blink nobody hears about
    c=0; read -r c 2>/dev/null <"$DIR/blinks"
    echo $((${c:-0} + 1)) >"$DIR/blinks"
    say "blink hidden after $1"
}

# Pass on what was held back (call with the lock).
flush() {
    [ -f "$DIR/pending" ] || return 0
    say "lost: $1"
    # (Forgotten only when it has been passed on: whoever stops us in between must not lose it.)
    (trap '' TERM INT HUP; ACTION=offline; UNPLUG=unsafe; export ACTION UNPLUG; pass; rm -f "$DIR/pending")
}

# Is the helper that put us here still there?
owner_alive() {
    o=; read -r o 2>/dev/null <"$DIR/owner"
    # (tr: the words in there are separated by zero bytes, and some versions of grep stop at the first one)
    [ -n "$o" ] && tr '\0' ' ' 2>/dev/null <"$PROC/$o/cmdline" | grep -q hush-usb
}

[ -d "$DIR" ] || { pass; exit 0; }
say "event $ACTION $UNPLUG"
if ! owner_alive; then
    say "the helper is gone, giving up"
    lock; flush "no helper"; rm -f "$DIR/token"; unlock
    umount -l "$TARGET" 2>/dev/null
    pass
    exit 0
fi

seq=${SEQNUM:-0}
if [ "$ACTION" = offline ] && [ "$UNPLUG" = unsafe ] && exported; then
    lock
    rm -f "$DIR/token"
    if ! powered; then rm -f "$DIR/pending"; pass; unlock; exit 0; fi
    if [ -f "$DIR/pending" ]; then
        # Somebody holds one back already, and that covers this event too. (Unless he was killed: then it is ours.)
        p0=; read -r _ _ p0 <"$DIR/pending"
        if [ -n "$p0" ] && kill -0 "$p0" 2>/dev/null; then unlock; exit 0; fi
    fi
    t0=$(now); me="$t0 $seq $$"
    echo "$me" >"$DIR/pending" 2>/dev/null
    # Nowhere to write it down: then nobody could cancel it either.
    [ "$(cat "$DIR/pending" 2>/dev/null)" = "$me" ] || { rm -f "$DIR/pending"; pass; unlock; exit 0; }
    trap 'lock; [ "$(cat "$DIR/pending" 2>/dev/null)" = "$me" ] && flush "stopped"; unlock; exit 0' TERM INT HUP
    unlock
    while :; do
        lock
        # cancelled by an "online", passed on by a later event, or replaced
        [ "$(cat "$DIR/pending" 2>/dev/null)" = "$me" ] || { unlock; exit 0; }
        if ! powered; then flush "no power"; unlock; exit 0; fi
        # (After "Safely remove" the Kindle's kernel closes the drive itself: nothing is left to protect.)
        if ! exported; then flush "the drive is closed"; unlock; exit 0; fi
        if configured; then
            rm -f "$DIR/pending"
            echo "$(now) $seq" >"$DIR/token"
            hidden "$(($(now) - t0))0 ms"
            unlock; exit 0
        fi
        if [ $(($(now) - t0)) -ge "$HOLD_CS" ]; then flush "still dead after $((HOLD_CS / 100)) s"; unlock; exit 0; fi
        unlock
        nap
    done
fi

lock
[ "$ACTION" = offline ] && [ "$UNPLUG" = safe ] && echo "$seq" >"$DIR/ejected" # (hush-usb.sh: this session is over)
if [ "$ACTION" = online ]; then
    if [ -f "$DIR/pending" ]; then
        # udev ran us beside the one that waits. Not configured = the next blink is on: keep waiting.
        if configured; then
            read -r t0 _ <"$DIR/pending"
            rm -f "$DIR/pending"
            hidden "$(($(now) - t0))0 ms"
        fi
        unlock; exit 0
    fi
    if [ -f "$DIR/token" ]; then
        read -r t0 s0 <"$DIR/token"
        rm -f "$DIR/token"
        # only the "online" that belongs to the hidden blink, and soon
        if [ $(($(now) - t0)) -le "$TOKEN_CS" ] && { [ "$seq" = 0 ] || [ "$seq" -gt "$s0" ]; }; then unlock; exit 0; fi
    fi
    # (Older than the eject, and only run after it? Then the computer must not get the drive again.)
    e=; read -r e 2>/dev/null <"$DIR/ejected"
    if [ -n "$e" ] && [ "$seq" -gt 0 ] && [ "$seq" -lt "$e" ]; then unlock; exit 0; fi
    rm -f "$DIR/ejected" # a new connection
else
    # an eject, the plug, anything else: never delayed; what was held back goes first
    # (but a computer that ejects the drive is there: then the line works again, and nothing was lost)
    if [ "$ACTION $UNPLUG" = "offline safe" ] && configured; then rm -f "$DIR/pending"; else flush "$ACTION follows"; fi
    rm -f "$DIR/token"
fi
pass
unlock
exit 0
