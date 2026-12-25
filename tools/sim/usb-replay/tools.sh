#!/bin/bash
# Writes the pretend Kindle's commands into T/bin.  Usage: tools.sh T SCALE
T=$1 K=$2 B=$1/bin
w() { { echo '#!/bin/sh'; echo "T='$T' K='$K'"; cat; } >"$B/$1"; chmod +x "$B/$1"; }
w sleep <<'X'
exec /bin/sleep "$(awk -v a="${1%s}" -v k="$K" 'BEGIN{printf "%.3f", a/k}')"
X
w usleep <<'X'
exec /bin/sleep "$(awk -v a="$1" -v k="$K" 'BEGIN{printf "%.4f", a/1000000/k}')"
X
w timeout <<'X'
while :; do case "$1" in -s|-k) shift 2;; -t) shift;; -*) shift;; *) break;; esac; done
d=$(awk -v a="${1%s}" -v k="$K" 'BEGIN{printf "%.3f", a/k}'); shift
exec /usr/bin/timeout "$d" "$@"
X
w date <<'X'
read -r u rest <"$T/proc/uptime"; s=$((1798179000 + ${u%.*}))
case "$1" in
  '') exec /bin/date -u -d "@$s";;
  +*) exec /bin/date -u -d "@$s" "$1";;
  *) exec /bin/date "$@";;
esac
X
w lipc-send-event <<'X'
while [ "${1#-}" != "$1" ]; do shift 2; done   # -r 3
shift; name=$1; shift; val=
while [ $# -gt 0 ]; do case "$1" in -s|-d) val=$2; shift 2;; *) shift;; esac; done
echo "$name $val" >>"$T/events"
X
w lipc-get-prop <<'X'
while [ "${1#-}" != "$1" ]; do shift; done
case "$1:$2" in
  com.lab126.powerd:isCharging) cat "$T/sys/class/power_supply/bd71827_ac/online";;
  com.lab126.volumd:*)
    p=$(cat "$T/run/volumd.pid")
    if grep -q '^State:.*T' /proc/$p/status; then "$T/bin/sleep" 10; echo "lipc timeout" >&2; exit 1; fi
    case "$2" in driveModeState) cat "$T/run/drivemode";; userstoreIsAvailable) [ -d "$T/us/koreader" ] && echo 1 || echo 0;; *) echo 0;; esac;;
  *) cat "$T/run/prop.$1.$2" 2>/dev/null || echo 0;;
esac
X
w lipc-set-prop <<'X'
while [ "${1#-}" != "$1" ]; do shift; done
echo "$3" >"$T/run/prop.$1.$2"
X
w lipc-wait-event <<'X'
exec python3 -I -c '
import sys,time,os
T,K,a=sys.argv[1],float(sys.argv[2]),sys.argv[3:]
many=False; limit=0
while a and a[0].startswith("-"):
    o=a.pop(0)
    if o=="-m": many=True
    elif o=="-s": limit=float(a.pop(0))
names=a[1].split(",") if len(a)>1 else ["*"]
pos=os.path.getsize(T+"/events"); end=time.time()+limit/K if limit else 1e18
while time.time()<end:
    f=open(T+"/events"); f.seek(pos); d=f.read(); d=d[:d.rfind("\n")+1]; pos+=len(d)
    for l in d.splitlines():
        p=l.split()
        if "*" in names or p[0] in names:
            print(p[0]+(" \""+p[1]+"\"" if len(p)>1 else ""),flush=True)
            if not many: sys.exit(0)
    time.sleep(0.02)
sys.exit(1)
' "$T" "$K" "$@"
X
w pidof <<'X'
case "$1" in
  volumd) cat "$T/run/volumd.pid";;
  reader.lua) [ -s "$T/run/koreader.pid" ] && cat "$T/run/koreader.pid" || exit 1;;
  *) exit 1;;
esac
X
w killall <<'X'
sig=TERM; while [ "${1#-}" != "$1" ]; do [ "$1" = -q ] || sig=${1#-}; shift; done
[ "$1" = volumd ] && kill -"$sig" "$(cat "$T/run/volumd.pid")"
exit 0
X
w kdb <<'X'
echo "$T/run/no-such-flag"
X
w mount <<'X'
echo "mount $*" >>"$T/run/calls"
if [ "$1" = -o ] && [ "$2" = bind ]; then
  [ -f "$4" ] || exit 1; cp "$4" "$4.orig" && cp "$3" "$4.tmp" && chmod +x "$4.tmp" && mv "$4.tmp" "$4"
  echo "tmpfs $4 tmpfs rw 0 0" >>"$T/run/binds"
fi
exit 0
X
w umount <<'X'
echo "umount $*" >>"$T/run/calls"
while [ "${1#-}" != "$1" ]; do shift; done
[ -f "$1.orig" ] && mv "$1.orig" "$1"
grep -v " $1 " "$T/run/binds" >"$T/run/binds.new"; mv "$T/run/binds.new" "$T/run/binds"
exit 0
X
w dmesg <<'X'
cat "$T/run/dmesg" 2>/dev/null
X
w setsid <<'X'
exec "$@"
X
# The Kindle's grep may stop at a zero byte, and /proc/PID/cmdline has them between the words.
w grep <<'X'
for a; do case "$a" in /proc/[0-9]*/cmdline) /usr/bin/head -z -n 1 "$a" 2>/dev/null | tr -d '\0' >"$T/run/cmdline.$$"
  set -- "$1" "$2"; /usr/bin/grep "$@" "$T/run/cmdline.$$"; r=$?; rm -f "$T/run/cmdline.$$"; exit $r;; esac; done
exec /usr/bin/grep "$@"
X
: >"$T/run/binds"
