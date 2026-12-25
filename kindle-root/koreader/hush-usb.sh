#!/bin/sh
# Hush "Connect to computer": looks after the connection to a computer, and brings KOReader back afterwards.
#
#   hush-usb.sh          started by koreader.sh from /var/tmp, detached, when KOReader exits with code 86
#   hush-usb.sh boot     started by the boot job when a computer is attached while the Kindle starts
#   hush-usb.sh prepare  copies what a session needs to /var/tmp (the drive is away during a session)
#
# A session is over only when
#   - the computer ejects the drive, or lets go of the whole Kindle ("Safely remove" in the Windows taskbar),
#   - the cable has had no power for a few seconds (it was pulled out), or
#   - a lost computer does not come back for a minute, although the line was offered to it again and again.
# A computer that only sleeps does not end it, nor does a line that blinks:
#   - hush-usb-event.sh stands in for the Kindle's notifyusb script and keeps blinks from the Kindle's own drive
#     service (volumd), so the drive never leaves the computer;
#   - a line that stays dead is let go and taken up again, which is to both sides the cable pulled and plugged in;
#   - a line that is only quiet is left alone: the computer sleeps. It gets its drive back when it wakes up.
# Three rules keep the books safe: only volumd hands out and mounts the storage, never this script; KOReader starts
# only while the storage is the Kindle's alone; nothing here keeps a file open on the shared drive.
#
# How it ended is left for Hush in /var/tmp/hush-usb.result: line 1 ejected | released | unplugged | lost | nousb, then
# blinks= replugs= seconds= computer= cable= stuck= readonly=. Log: /var/tmp/hush-usb.log; one line per session: koreader/hush/usb.log.

cd / || exit 1
export PATH=/var/local/kmc/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:$PATH
KO=/mnt/us/koreader
DIR=/var/tmp/hush-usb.d
RESULT=/var/tmp/hush-usb.result
PID=/var/tmp/hush-usb.pid
NOTIFY=/lib/udev/bin/notifyusb
AC=/sys/class/power_supply/bd71827_ac/online
LAUNCH='cd /mnt/us && UNPACK_DIR=/mnt/us exec sh koreader/koreader.sh --asap'

PULLED=5       # s without power: the cable is out
LOST=60        # s without a computer: it is not coming back
ASLEEP=7200    # s a computer that sleeps is waited for
CHARGER=25     # s without any sign of a computer at the start: a charger
TOO_LONG=180   # s the drive is not on the computer, whatever the reason: enough
OFF=3          # s the line is let go for (tried dozens of times on the real Kindle)

say() { echo "$(date '+%H:%M:%S') $*"; }

prepare() {
    mkdir -p "$DIR" && cp -f "$KO/hush-usb.sh" "$DIR/helper" || return 1
    for f in hush-usb-event.sh hush-usb-line.lua luajit fbink; do
        cp -f "$KO/$f" "$DIR/$f" 2>/dev/null && chmod 755 "$DIR/$f"
    done
    return 0
}
[ "$1" = prepare ] && { prepare; exit; }
MODE="${1:-connect}"

UDC="$(ls -d /sys/class/udc/* 2>/dev/null | head -1)"
LUN="$UDC/device/gadget/lun0/file"

# No program that is called here may hang the helper.
if timeout 1 true >/dev/null 2>&1; then within() { timeout "$@"; }
elif timeout -t 1 true >/dev/null 2>&1; then within() { timeout -t "$@"; } # (an old BusyBox)
else within() { shift; "$@"; }; fi
# The same for what the kernel itself might never finish: such a process cannot be ended, only left behind.
no_longer_than() { # seconds, command...
    left=$(($1 * 5))
    shift
    rm -f "$DIR/code"
    (
        "$@"
        echo $? >"$DIR/code"
    ) </dev/null &
    while [ ! -s "$DIR/code" ]; do
        [ "$left" -le 0 ] && return 124
        left=$((left - 1))
        usleep 200000
    done
    read -r code <"$DIR/code"
    return "$code"
}

# ------------------------------------------------------------------------------------- what is going on
clock() { read -r NOW _ </proc/uptime; NOW=${NOW%.*}; }

look() {
    clock
    LINE=unknown
    [ -r "$UDC/state" ] && read -r LINE <"$UDC/state"
    P=1
    [ -r "$AC" ] && read -r P <"$AC"
    # (A pulled cable shows here within 0.2 s, two seconds before the port notices. Unknown counts as "on".)
    if [ "$P" != 0 ]; then OUT=; elif [ -z "$OUT" ]; then OUT=$NOW; fi
}

# The computer has the drive: volumd has given it to the USB port.
exported() {
    if [ -r "$LUN" ]; then
        F=
        read -r F <"$LUN"
        [ -n "$F" ]
    else
        [ ! -f "$KO/koreader.sh" ]
    fi
}

# KOReader runs, or is being started by somebody else (its launcher needs some seconds until reader.lua is there).
running() {
    pidof reader.lua >/dev/null 2>&1 && return 0
    launcher
    [ -n "$L" ] && [ "$L" != "$CLOSING" ] && is_a koreader.sh "$L"
}
launcher() { L=; [ -r /var/tmp/hush-start ] && read -r L _ </var/tmp/hush-start; }
# (The words in cmdline are separated by zero bytes, and some versions of grep stop at the first one.)
is_a() { tr '\0' ' ' 2>/dev/null <"/proc/$2/cmdline" | grep -q "$1"; }

# The storage is the Kindle's alone, mounted and writable. (A storage with errors is mounted read-only. After a minute
# that has to do: better a KOReader that cannot save than none.)
ours() {
    exported && return 1
    [ -f "$KO/koreader.sh" ] && [ ! -e /tmp/shutdown_in_progress ] || return 1
    [ "$ANYHOW" = yes ] || grep -q -e ' /mnt/base-us vfat rw[, ]' -e ' /mnt/us vfat rw[, ]' /proc/mounts
}

# Did the computer eject the drive (or was the line lost)? The stand-in writes it down; without it the kernel knows:
# the last thing it said is then "offline" with an unplug_state of 0 (1 is a lost line). That counts only with the bit 2 in
# its flags: the computer had the drive. (Without it, it also says 0 when this script lets go of the line.)
ejected() {
    if [ "$STANDIN" = yes ]; then
        [ -f "$DIR/ejected" ]
    else
        [ "$(dmesg 2>/dev/null | sed -n 's/.*send_online_uevent.*/online/p
            s/.*bitflags: 0x[0-9a-f]*[2367abef],.*unplug_state: *\([01]\).*/\1/p' | tail -n 1)" = 0 ]
    fi
}

# What the kernel has noted about the line since it last worked:
#   trying    the computer resets it again and again: it wants the Kindle back, and cannot reach it
#   released  the computer has let go of the Kindle. (The Kindle's kernel notices this by itself: the line falls asleep
#             after the drive was given up. Two seconds later it closes the drive and says that the line is lost.)
#   quiet     nothing at all: the computer sleeps, or the plug has no contact
lately() {
    dmesg 2>/dev/null | awk '
        /gadget state: configured/ { released = resets = 0 }
        /ejected from the Windows taskbar/ { released = 1 }
        /state=5$/ { resets++ }
        END { print (resets > 1 ? "trying" : (released ? "released" : "quiet")) }'
}

# The computer is done with the Kindle: says how in WHY.
finished() {
    if { [ "$SHARED" = yes ] || [ "$STANDIN" = yes ]; } && ejected; then # (an eject may come sooner than we have looked)
        WHY=ejected
    elif [ "$SHARED" = yes ] && [ "$LINE" != configured ] && [ "$(lately)" = released ]; then
        WHY=released
    else return 1; fi
}

# ------------------------------------------------------------------------------------- the stand-in for notifyusb
standin_off() {
    n=0
    while grep -q " $NOTIFY " /proc/mounts && [ "$n" -lt 5 ]; do umount -l "$NOTIFY" || break; n=$((n + 1)); done
    rm -f "$DIR/owner"
    # An event it was still holding back must not get lost (nor passed on twice: hence its lock).
    if [ -f "$DIR/pending" ] && [ -f "$DIR/orig" ]; then
        n=0
        until mkdir "$DIR/lock" 2>/dev/null || [ "$n" -ge 20 ]; do usleep 100000; n=$((n + 1)); done
        if [ -f "$DIR/pending" ]; then
            rm -f "$DIR/pending"
            say "passing on what was held back"
            (ACTION=offline; UNPLUG=unsafe; export ACTION UNPLUG; within 10 sh "$DIR/orig")
        fi
        rm -rf "$DIR/lock"
    fi
}
standin_on() {
    standin_off
    STANDIN=no
    [ -x "$DIR/hush-usb-event.sh" ] && [ -f "$NOTIFY" ] && ! grep -q HB_DIR "$NOTIFY" || return 1
    cp -f "$NOTIFY" "$DIR/orig" || return 1
    rm -f "$DIR/token" "$DIR/ejected"
    rm -rf "$DIR/lock"
    echo $$ >"$DIR/owner"
    mount -o bind "$DIR/hush-usb-event.sh" "$NOTIFY" || return 1
    if within 5 "$NOTIFY" --selftest; then STANDIN=yes; return 0; fi
    standin_off
    return 1
}

# ------------------------------------------------------------------------------------- the line
# To both sides this is the cable being pulled out and plugged in again. "disconnect" and "connect" must alternate
# (the driver counts them); $DIR/off says that the line is let go. Only the kernel's own switch is used for it. Writing
# to the USB chip directly (to make it use the slower full speed) stopped the whole Kindle in a test on 25 Dec 2026.
let_go() {
    [ -e "$UDC/soft_connect" ] && [ ! -f "$DIR/off" ] && [ ! -f "$DIR/stuck" ] || return 0
    clock
    echo "$NOW $$" >"$DIR/off"
    # Should this script die now, somebody still takes the line up again.
    (
        me="$NOW $$"
        sleep 90
        [ "$(cat "$DIR/off" 2>/dev/null)" = "$me" ] && mv "$DIR/off" "$DIR/off.late" 2>/dev/null && echo connect >"$UDC/soft_connect"
    ) </dev/null >/dev/null 2>&1 &
    port disconnect
}
take_up() {
    mv "$DIR/off" "$DIR/off.done" 2>/dev/null || return 0 # (whoever moves the file does it, and nobody else)
    port connect
}
# Tells the port something. A port that never answers is left alone from then on.
port() {
    # shellcheck disable=SC2016
    no_longer_than 8 sh -c 'echo "$1" >"$2"' sh "$1" "$UDC/soft_connect"
    [ $? -eq 124 ] || return 0
    say "the USB port does not answer any more"
    : >"$DIR/stuck"
}

# volumd (it hands out the drive) is paused while KOReader runs. The launcher wakes it when it closes; make sure of it:
# a paused one would leave the computer without a drive, however often the line is offered.
wake_volumd() { killall -CONT volumd 2>/dev/null; }
# What the Kindle's notifyusb script would say to it.
tell_lost() { wake_volumd; within 10 lipc-send-event -r 3 com.lab126.hal usbUnconfigured -s unsafe; }

replug() {
    REPLUGS=$((REPLUGS + 1))
    say "soft replug $REPLUGS (USB line: $LINE)"
    let_go
    sleep "$OFF"
    take_up
    clock
    since=$NOW
}

# What the computer writes is in the Kindle's memory first: see that it reaches the flash soon. Never two at once.
flush() {
    [ $((NOW - ${FLUSHED:-0})) -ge 5 ] || return 0
    FLUSHED=$NOW
    [ -n "$FLUSHER" ] && kill -0 "$FLUSHER" 2>/dev/null && return 0
    sync &
    FLUSHER=$!
}

show() { [ -x "$DIR/fbink" ] && within 5 "$DIR/fbink" -q -c -m -M -S 3 "$1" >/dev/null 2>&1; }

# Ends this script without starting KOReader.
bye() {
    say "$1"
    recorder off
    standin_off
    take_up
    rm -f "$PID"
    exit 0
}

# What goes on inside the Kindle when the line drops is noted down (hush-usb-line.lua). Nothing depends on it, nothing
# waits for it, and it ends by itself when this script is gone.
recorder() {
    [ -n "$RECORDER" ] && kill -9 "$RECORDER" 2>/dev/null
    RECORDER=''
    [ "$1" = on ] && [ -x "$DIR/luajit" ] && [ -f "$DIR/hush-usb-line.lua" ] || return 0
    "$DIR/luajit" "$DIR/hush-usb-line.lua" "$DIR/line" "$UDC/state" </dev/null >/dev/null 2>&1 &
    RECORDER=$!
}

# ------------------------------------------------------------------------------------- a session
# Comes back when it is over, with the reason in WHY.
guard() {
    at=home     # who has the drive: computer | home
    from=$NOW   # the drive is at home since
    alone=$NOW  # ... and without a computer on the line since
    since=$NOW  # the line works, or does not, since
    up=         # does it work: yes | no
    here=0      # so many times in a row the storage was the Kindle's alone
    nobody=     # neither the computer nor the Kindle has the storage since
    tries=0     # soft replugs since the line was lost, or since the drive came home
    dead=       # the line is lost since (while the computer has the drive)
    quiet=      # the computer sleeps since, or is done with the Kindle
    awake=$NOW  # it does not, since
    resent=0 told='' before='' marked='' note=''
    [ -f "$DIR/stuck" ] && marked=yes # the port did not answer in an earlier session
    while :; do
        look
        [ -e /tmp/shutdown_in_progress ] && bye "the Kindle is shutting down"
        [ "$LINE" != "$before" ] && say "USB line: $LINE" && before=$LINE
        case "$LINE" in
            configured) COMPUTER=yes is=yes ;;
            default | addressed) COMPUTER=yes is=no ;; # (a charger does not greet anybody)
            *) is=no ;;
        esac
        [ "$is" != "$up" ] && up=$is since=$NOW
        # A computer that sleeps is left alone, and gets all its time again once it wakes up.
        if [ "$LINE" != suspended ]; then
            note=
        elif [ -z "$quiet" ] || [ $((NOW - quiet)) -lt 30 ] || [ $((NOW % 10)) -lt 2 ]; then
            note="$(lately)" # (not every second for hours)
        fi
        case "$SHARED $note" in
            "yes quiet" | "yes released")
                [ -z "$quiet" ] && quiet=$NOW && say "the line is quiet ($note)"
                since=$NOW alone=$NOW awake=$NOW
                ;;
            *) quiet= ;;
        esac
        if exported; then
            if [ "$at" = home ]; then
                at=computer SHARED=yes COMPUTER=yes tries=0 dead='' resent=0 told='' nobody=''
                [ -z "$FIRST" ] && FIRST=$NOW
                say "the computer has the drive"
            fi
            flush
            if [ -n "$OUT" ]; then
                # The cable is out, but volumd has not taken the drive back: it missed that. Tell it again.
                if [ $((NOW - OUT)) -ge $((8 + 5 * resent)) ] && [ "$resent" -lt 5 ]; then
                    resent=$((resent + 1))
                    say "no power, and the drive is still given away: telling the Kindle again"
                    rm -f "$DIR/pending"
                    tell_lost
                fi
            elif { [ "$STANDIN" = yes ] && [ -f "$DIR/pending" ]; } || { [ "$up" = no ] && [ $((NOW - since)) -ge 2 ]; }; then
                # (The second: lost in the seconds before the drive was handed over. Nobody is told about that.)
                [ -z "$dead" ] && dead=$NOW awake=$NOW tries=0 && say "the line is lost"
                gone=$((NOW - awake))
                # (Most dropouts heal by themselves within a second or two. The computer needs about 4 s after each try.)
                if [ "$tries" -lt 3 ] && [ "$gone" -ge $((4 + 9 * tries)) ] && [ "$LINE" != configured ]; then
                    tries=$((tries + 1))
                    replug
                elif [ "$gone" -ge 30 ]; then
                    say "the drive is still given away: telling the Kindle that the line is lost"
                    [ -f "$DIR/pending" ] || tell_lost
                    [ "$STANDIN" = yes ] && standin_on # (passes on what it was holding back)
                    dead=$NOW awake=$NOW
                fi
            elif [ -n "$dead" ]; then
                say "the line is back after $((NOW - dead)) s"
                dead='' tries=0
            fi
        else
            if [ "$at" = computer ]; then
                at=home from=$NOW alone=$NOW since=$NOW awake=$NOW tries=0 here=0
                say "the drive is back on the Kindle"
                FLUSHED=0
                flush
            fi
            if ours; then here=$((here + 1)) nobody=''; else here=0; [ -z "$nobody" ] && nobody=$NOW; fi
            [ "$up" = yes ] && alone=$NOW
            # The line went while volumd was handing out the drive, and the computer fell asleep: the kernel takes the drive
            # back then, and tells nobody. volumd believes that the computer has it, and would never mount it again.
            # (Handing it out or taking it back needs some seconds as well: nobody has it then either.)
            if [ -n "$nobody" ] && [ $((NOW - nobody)) -ge $((10 + 10 * resent)) ] && [ "$resent" -lt 5 ]; then
                resent=$((resent + 1))
                say "nobody has the drive: telling the Kindle that the line is lost"
                rm -f "$DIR/pending"
                tell_lost
                since=$((NOW - 60)) # (and then offer the drive again)
            fi
            # (The mark stays until the next restart. With an old one the computer still gets a moment.)
            if [ -f "$DIR/stuck" ] && [ "$here" -ge 2 ] && { [ -z "$marked" ] || [ $((NOW - from)) -ge 15 ]; }; then
                if [ "$SHARED" = yes ]; then WHY=lost; else WHY=nousb; fi
                return
            fi
            if [ "$here" -ge 2 ]; then
                running && bye "KOReader is running already"
                finished && return
            fi
            if [ -n "$OUT" ]; then
                # (volumd may still be busy taking the drive back)
                if [ $((NOW - OUT)) -ge "$PULLED" ] && { [ "$here" -ge 2 ] || [ $((NOW - OUT)) -ge 40 ]; }; then
                    # (Pulled out after the computer had been lost: that is what the text on the screen says.)
                    if [ "$SHARED" != yes ]; then WHY=nousb; elif [ -n "$told" ]; then WHY=lost; else WHY=unplugged; fi
                    return
                fi
            else
                # Waiting for the computer. Offer it the line again now and then, and give up at some point.
                if [ "$COMPUTER" = yes ]; then limit=$LOST; else limit=$CHARGER; fi
                if [ $((NOW - alone)) -ge "$limit" ] || [ $((NOW - awake)) -ge "$TOO_LONG" ] ||
                    { [ -n "$quiet" ] && [ $((NOW - quiet)) -ge "$ASLEEP" ]; }; then
                    if [ "$SHARED" = yes ]; then WHY=lost; else WHY=nousb; fi
                    return
                fi
                if [ "$SHARED" = yes ] && [ -z "$told" ] && [ $((NOW - from)) -ge 8 ]; then
                    told=yes
                    show "Waiting for the computer.  To read now, unplug the cable."
                fi
                # On a line that works, volumd needs up to six seconds to give the computer the drive. At the start it
                # has known of the computer for long: then it takes one or two.
                if [ "$up" = yes ]; then
                    if [ "$MODE$tries$SHARED" = connect0no ]; then pause=5; else pause=10; fi
                else pause=6; fi
                if [ $((NOW - since)) -ge $((pause + 5 * tries)) ] && ! finished; then
                    tries=$((tries + 1))
                    wake_volumd
                    replug
                fi
            fi
        fi
        sleep 1
    done
}

# ------------------------------------------------------------------------------------- back to KOReader
report() {
    clock
    B=0 T=0
    [ -r "$DIR/blinks" ] && read -r B <"$DIR/blinks"
    [ -n "$FIRST" ] && T=$((NOW - FIRST))
    S=no
    [ -f "$DIR/stuck" ] && S=yes
    C=in
    [ -n "$OUT" ] && C=out
    printf '%s\nblinks=%s\nreplugs=%s\nseconds=%s\ncomputer=%s\ncable=%s\nstuck=%s\n' "$WHY" "${B:-0}" "$REPLUGS" "$T" "$COMPUTER" "$C" "$S" >"$DIR/report"
    line="$(tr '\n' ' ' <"$DIR/report")"
    say "over: $line"
    echo "$(date '+%Y-%m-%d %H:%M:%S') $line" >>"$DIR/sessions"
}
# One line per session, so that a connection that keeps dropping can be told from a single bad day.
# (A session after which the computer took the drive again at once is written down with the next one.)
keep_log() {
    if [ -s "$DIR/line" ] && [ -d "$KO/hush" ]; then
        cat "$DIR/line" >>"$KO/hush/line.log" && rm -f "$DIR/line"
        if [ "$(wc -c <"$KO/hush/line.log")" -gt 400000 ]; then
            tail -c 200000 "$KO/hush/line.log" >"$KO/hush/line.log.new" && mv -f "$KO/hush/line.log.new" "$KO/hush/line.log"
        fi
    fi
    [ -s "$DIR/sessions" ] && [ -d "$KO/hush" ] || return 0
    cat "$DIR/sessions" >>"$KO/hush/usb.log" && rm -f "$DIR/sessions"
    if [ "$(wc -l <"$KO/hush/usb.log")" -gt 200 ]; then
        tail -n 100 "$KO/hush/usb.log" >"$KO/hush/usb.log.new" && mv -f "$KO/hush/usb.log.new" "$KO/hush/usb.log"
    fi
}

# Starts KOReader and ends together with it. Comes back only when a computer has taken the drive meanwhile.
back_to_koreader() {
    ANYHOW=no
    starts=0
    while [ "$starts" -lt 50 ]; do
        starts=$((starts + 1))
        # The drive must be here, and stay: it can come and go while Kindle and computer sort out who has it.
        here=0 away=0
        while [ "$here" -lt 2 ]; do
            [ -e /tmp/shutdown_in_progress ] && bye "the Kindle is shutting down"
            if ours; then here=$((here + 1)) away=0; else here=0 away=$((away + 1)); fi
            [ "$away" -ge 5 ] && exported && say "a computer has taken the drive" && return
            [ "$away" -eq 60 ] && ANYHOW=yes && say "the storage cannot be written" && echo readonly=yes >>"$DIR/report"
            [ "$away" -ge 600 ] && bye "koreader.sh is gone, or the storage does not come back"
            sleep 1
        done
        running && bye "KOReader is running already"
        [ -f "$KO/AUTOSTART_OFF" ] && bye "AUTOSTART_OFF is there: leaving KOReader alone"
        # (koreader.sh does this too, some seconds later. Too late, should a computer appear right now.)
        killall -STOP volumd 2>/dev/null
        if ours; then
            # After a session that was cut off, let the Kindle check the storage the next time it starts. (Its own
            # start-up script looks for this flag file.)
            if [ "$WHY" = unplugged ] || [ "$WHY" = lost ] || [ "$ANYHOW" = yes ]; then
                # shellcheck source=/dev/null
                (. /etc/sysconfig/paths && [ -n "$FLAG_VFAT_FSCK" ] && touch "$FLAG_VFAT_FSCK") >/dev/null 2>&1
            fi
            keep_log
            cp -f "$DIR/report" "$RESULT"
            say "starting KOReader"
            trap - TERM
            rm -f /var/tmp/hush-usb.sh "$PID"
            clock
            began=$NOW
            if env -i true >/dev/null 2>&1; then
                env -i PATH=/var/local/kmc/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin TERM=linux sh -l -c "$LAUNCH"
            else
                sh -l -c "$LAUNCH"
            fi
            case $? in
                86) exit 0 ;; # it ran, and the next helper has taken over
                87) exit 0 ;; # it keeps crashing: the launcher has brought back the Kindle's own home screen
            esac
            clock
            [ $((NOW - began)) -ge 12 ] && exit 0      # it ran
            running && exit 0                          # somebody else started it
            say "it did not start"
            on_duty
        fi
        wake_volumd
        sleep 3
    done
    exit 1
}

# ------------------------------------------------------------------------------------- start
on_duty() {
    echo $$ >"$PID"
    trap 'recorder off; standin_off; take_up; exit 0' TERM
}
clock
say "Hush USB helper started (pid $$, $MODE)"
rm -f "$RESULT"
# One helper at a time: an earlier one may still be waiting for a computer that never came.
OLD="$(cat "$PID" 2>/dev/null)"
if [ -n "$OLD" ] && [ "$OLD" != "$$" ] && is_a hush-usb "$OLD"; then
    say "ending the helper before this one (pid $OLD)"
    kill "$OLD" 2>/dev/null
    i=0
    while kill -0 "$OLD" 2>/dev/null && [ "$i" -lt 6 ]; do sleep 1; i=$((i + 1)); done
    kill -9 "$OLD" 2>/dev/null
fi
RECORDER='' OUT='' SHARED=no COMPUTER=no FIRST='' REPLUGS=0 FLUSHER='' WHY='' STANDIN=no ANYHOW=no CLOSING=''
# (Somebody started KOReader by hand while the boot job was waiting: nothing to look after then.)
[ "$MODE" = boot ] && running && { say "KOReader is running already"; exit 0; }
on_duty
[ -f "$KO/hush-usb.sh" ] && prepare
mkdir -p "$DIR"
rm -f "$DIR/blinks" "$DIR/ejected" "$DIR/events"
within 10 lipc-set-prop com.lab126.powerd preventScreenSaver 0 >/dev/null 2>&1

look
if [ "$MODE" = connect ]; then
    # Wait until the launcher has closed. It wakes volumd, which then works off what it missed: the computer.
    # koreader.sh deletes its /var/tmp copy as its very last step.
    launcher
    CLOSING=$L
    i=0
    while [ -e /var/tmp/koreader.sh ] && [ "$i" -lt 30 ]; do sleep 1; i=$((i + 1)); done
    sleep 1
    say "launcher closed after ${i} s"
elif ours && ejected; then
    # The computer had the drive, and ejected it, before the boot job could put this script in place.
    say "the computer has ejected the drive already"
    WHY=ejected COMPUTER=yes
    report
    back_to_koreader
    on_duty
    clock
fi
while :; do
    standin_on || say "no stand-in: a blink will cost the computer the drive for some seconds"
    wake_volumd
    take_up
    look
    recorder on
    guard
    recorder off
    standin_off
    report
    back_to_koreader
    on_duty
    clock
done
# hush-usb: end (the boot job looks for this line: a file that was only half copied is not used)
