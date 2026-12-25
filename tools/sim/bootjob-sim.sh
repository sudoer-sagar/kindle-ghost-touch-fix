#!/bin/bash
# The boot job (koreader_autostart.conf) in made-up time: when does it start KOReader, and when does it hand over to the
# USB helper?
# usage: bash tools/sim/bootjob-sim.sh     (prints one line per case, PASS or FAIL at its end)
HERE="$(cd "$(dirname "$0")" && pwd)"
CONF="${1:-$HERE/../../kindle-root/autosetup/koreader_autostart.conf}"
FAILED=0
run() { # name, expected start times (seconds after the job begins; "boot@20": the helper was called), scenario
    local R; R=$(mktemp -d); mkdir -p "$R/bin" "$R/us/koreader" "$R/vt" "$R/udc/ci"; touch "$R/us/koreader/koreader.sh"
    local K="$3" line="not attached" charging=0
    [ "$K" = off ] && touch "$R/us/koreader/AUTOSTART_OFF"
    # The USB helper, where the case has one: "prepare" puts it in place, "boot" is what the job hands over to.
    case "$K" in helper*)
        cat >"$R/us/koreader/hush-usb.sh" <<S
#!/bin/sh
[ "\$1" = prepare ] && { mkdir -p "$R/vt/hush-usb.d"; cp "\$0" "$R/vt/hush-usb.d/helper"; exit; }
read -r t _ <"$R/uptime"; echo "\$1@\${t%%.*}" >>"$R/starts"
$([ "$K" = helper-fails ] && echo "exit 2")
exit 0
$([ "$K" = helper-cut ] || echo "# hush-usb: end")
$([ "$K" = helper-broken ] && echo "if then")
S
    esac
    case "$K" in helper-late | helper-fails | helper-cut | helper-broken | helper-first | helper-running | helper-off-away) line=configured ;; helper-charger) line=powered ;; esac
    case "$K" in charger | pc | helper-pc | helper-slow | helper-late | helper-charger | helper-first) charging=1 ;; esac
    [ "$K" = helper-off-away ] && touch "$R/us/koreader/AUTOSTART_OFF"
    case "$K" in helper-first | helper-off-away) mv "$R/us/koreader" "$R/us/away" ;; esac # the computer has it already
    echo "$line" >"$R/udc/ci/state"
    awk '/^script$/{f=1;next}/^end script$/{f=0}f' "$CONF" |
        sed "s#/mnt/us#$R/us#g; s#/var/tmp#$R/vt#g; s#/proc/uptime#$R/uptime#g; s#/sys/class/udc/#$R/udc/#g; s#^    export PATH=.*#    export PATH=$R/bin:\$PATH#; s#sh -l -c \"cd .* --asap\"#launch#" >"$R/job.sh"
    echo "0.00 0.00" >"$R/uptime"
    cat >"$R/bin/sleep" <<S
#!/bin/bash
read -r t _ <"$R/uptime"; t=\$(( \${t%.*} + \$1 )); echo "\$t.00 0.00" >"$R/uptime"
away() { [ -d "$R/us/koreader" ] && mv "$R/us/koreader" "$R/us/away"; }
home() { [ -d "$R/us/away" ] && mv "$R/us/away" "$R/us/koreader"; }
case "$K" in
    helper-slow) [ \$t -ge 24 ] && echo configured >"$R/udc/ci/state" ;;
    # the computer has the drive from second 8 to second 600
    pc | helper-pc) if [ \$t -ge 600 ]; then home; elif [ \$t -ge 8 ]; then away; fi ;;
    helper-first | helper-off-away | race) [ \$t -ge 600 ] && home ;;
esac
exit 0
S
    cat >"$R/bin/launch" <<S
#!/bin/bash
read -r t _ <"$R/uptime"; t=\${t%.*}
[ -d "$R/us/koreader" ] || { echo "nothing-there@\$t" >>"$R/starts"; exit 127; }
[ -f "$R/paused" ] || echo "volumd-awake@\$t" >>"$R/starts"
echo "\$t" >>"$R/starts"
n=\$(wc -l <"$R/starts")
case "$K" in
    never) exit 1 ;;
    second) [ "\$n" -lt 2 ] && exit 1 ;;
    code86) echo "\$((t + 6)).00 0.00" >"$R/uptime"; rm -f "$R/paused"; exit 86 ;; # "Connect to computer", at once
esac
echo "\$((t + 500)).00 0.00" >"$R/uptime"; exit 0
S
    # The home screen is there after 17 seconds (never in the case "nohome"). In the case "race" a computer takes the
    # drive right after the job has looked for the last time.
    cat >"$R/bin/lipc-get-prop" <<S
#!/bin/bash
read -r t _ <"$R/uptime"
case "\$2" in
    activeApp) [ "$K" != nohome ] && [ "\${t%.*}" -ge 17 ] && echo com.lab126.KPPMainApp ;;
    *) case "$K" in race | helper-race) mv "$R/us/koreader" "$R/us/away"; echo configured >"$R/udc/ci/state" ;; esac
       echo $charging ;;
esac
exit 0
S
    cat >"$R/bin/killall" <<S
#!/bin/sh
case "\$1" in -STOP) : >"$R/paused" ;; -CONT) rm -f "$R/paused" ;; esac
S
    printf '#!/bin/sh\nexit %s\n' "$([ "$K" = helper-running ] && echo 0 || echo 1)" >"$R/bin/pidof"
    chmod +x "$R/bin/"*
    sh -e "$R/job.sh" >"$R/out" 2>&1; local code=$?
    local got; got=$(tr '\n' ' ' 2>/dev/null <"$R/starts"); got=${got% }
    # (after "Connect to computer" the launcher itself has woken the drive service, and the helper needs it)
    [ -f "$R/paused" ] && got="$got volumd-left-paused"
    if [ "$got" = "$2" ] && [ "$code" = 0 ]; then echo "PASS $1: ${got:-never}"; else FAILED=1; echo "FAIL $1: started at '${got}', wanted '$2', exit $code $(head -3 "$R/out")"; fi
    rm -rf "$R"
}
run "on battery" "20" battery
run "on a charger" "30" charger
run "on a computer that ejects after 10 minutes, cable stays in" "613" pc
run "auto-start switched off" "" off
run "first start fails" "20 25" second
run "KOReader never starts" "20 25 30" never
run "the home screen never reports" "48" nohome
run "a computer takes the drive while the Kindle starts: over to the USB helper" "boot@20" helper-pc
run "a computer is there, the drive not given out yet: over to the USB helper" "boot@20" helper-late
run "a charger, with the USB helper in place" "30" helper-charger
run "on battery, with the USB helper in place" "20" helper-battery
run "a slow computer, there after 24 seconds: over to the USB helper" "boot@25" helper-slow
run "the drive is away from the first second: over to the helper when it is back (which sees that it was ejected)" "boot@600" helper-first
run "the same with auto-start switched off, seen when the drive is back" "" helper-off-away
run "the helper ends with an error: KOReader starts all the same" "boot@20 20" helper-fails
run "the helper was only half copied: not used" "20" helper-cut
run "the helper does not parse: not used" "20" helper-broken
run "a computer takes the drive right after the last look" "boot@20" helper-race
run "the same without a helper: waits for the drive" "600" race
run "KOReader leaves for the computer within ten seconds: no second start" "20" code86
run "KOReader is running already" "" helper-running
exit $FAILED
