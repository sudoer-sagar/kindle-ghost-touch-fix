#!/bin/bash
# Tries out the setup that runs by itself after the jailbreak (kindle-root/autosetup/autosetup2.sh) on a pretend Kindle, in
# the state in which tools/prepare.ps1 leaves it.
#   bash tools/sim/autosetup-sim.sh [the KOReader package, or ""] [a folder that prepare.ps1 has filled]
# Without the package (downloads/koreader_*.kpkg) a small stand-in is used. Linux: WSL is fine. A few seconds.
P=$(cd "$(dirname "$0")/../.." && pwd); PKG=${1:-$(ls "$P"/downloads/koreader_*.kpkg 2>/dev/null | head -1)}; PREPARED=${2:-}
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
good=0 bad=0
check() { if [ "$1" = 0 ]; then good=$((good + 1)); echo "ok   $2"; else bad=$((bad + 1)); echo "FAIL $2"; fi; }
if [ -z "$PKG" ]; then
    mkdir -p "$T/p/koreader" "$T/p/scriptlets"; echo "stock launcher" >"$T/p/koreader/koreader.sh"; echo x >"$T/p/koreader/reader.lua"; echo icon >"$T/p/scriptlets/KOReader.sh"
    printf '#!/bin/sh\ncp -rf ./koreader /mnt/us/\ncp -ar ./scriptlets/KOReader.sh /mnt/us/documents/KOReader.sh\n' >"$T/p/install.sh"
    PKG=$T/stand-in.kpkg; tar -czf "$PKG" -C "$T/p" .; echo "(with a stand-in for KOReader's package)"
fi
kindle() { # as prepare.ps1 leaves it
    rm -rf "$T/us" "$T/etc" "$T/tmp" "$T/log" "$T/launched"; mkdir -p "$T/us/autosetup/hush" "$T/us/documents" "$T/us/fill_disk" "$T/etc/upstart" "$T/tmp" "$T/bin"
    if [ -n "$PREPARED" ]; then
        cp -r "$PREPARED/." "$T/us/"; echo mine >"$T/us/documents/mine.epub"; echo u >"$T/us/update_x.bin"; return
    fi
    cp "$P/kindle-root/emergency.sh" "$T/us/"; cp "$P/kindle-root/autosetup/"*.* "$T/us/autosetup/" 2>/dev/null; cp "$PKG" "$T/us/autosetup/koreader.kpkg"
    cp -r "$P/kindle-root/koreader" "$P/kindle-root/fonts" "$T/us/autosetup/hush/"
    echo book >"$T/us/documents/spidercat.azw3"; echo x >"$T/us/documents/Install KOReader.sh"; echo mine >"$T/us/documents/mine.epub"; echo f >"$T/us/fill_disk/fill1.bin"; echo u >"$T/us/update_x.bin"
}
for c in sleep lipc-set-prop lipc-get-prop; do mkdir -p "$T/bin"; printf '#!/bin/sh\nexit 0\n' >"$T/bin/$c"; done
printf '#!/bin/sh\necho "mntroot $1" >>%s/log\n' "$T" >"$T/bin/mntroot"; echo >"$T/ld"; chmod +x "$T/bin/"*
sed -e "s#^LAUNCH=.*#LAUNCH='echo started >>$T/launched'#" -e "s#sh ./install.sh)#sed -i s,/mnt/[u]s,$T/us,g install.sh; sh ./install.sh)#" \
    -e "s#/lib/ld-linux-armhf.so.3#$T/ld#; s#/tmp/koreader#$T/tmp/koreader#g; s#/etc/upstart#$T/etc/upstart#g; s#/var/local/kmc#$T/kmc#g; s#/mnt/us#$T/us#g" \
    -e "s#^export PATH=#&$T/bin:#" "$P/kindle-root/autosetup/autosetup2.sh" >"$T/setup.sh"
run() { dash "$T/setup.sh"; }
U=$T/us
kindle; run; code=$?
[ $code = 0 ] && [ -f "$T/launched" ]; check $? "KOReader is started at the end"
[ -f "$U/koreader/reader.lua" ]; check $? "KOReader is installed"
cmp -s "$U/koreader/koreader.sh" "$P/kindle-root/koreader/koreader.sh" && [ -f "$U/koreader/plugins/hush.koplugin/main.lua" ] && [ -f "$U/koreader/patches/2-hush-touch.lua" ]; check $? "Hush is in it, with its shield"
[ -f "$U/koreader/koreader.sh.pre-hush" ] && ! cmp -s "$U/koreader/koreader.sh.pre-hush" "$U/koreader/koreader.sh"; check $? "KOReader's own launcher is kept"
[ "$(ls "$U"/fonts/*.ttf | wc -l)" -ge 40 ] && [ "$(ls "$U"/koreader/data/dict/*/*.ifo | wc -l)" = 3 ] && grep -q copt_font_size "$U/koreader/settings.reader.lua"; check $? "fonts, dictionaries and reading settings are there"
cmp -s "$T/etc/upstart/koreader_autostart.conf" "$U/autosetup/koreader_autostart.conf" && [ "$(tr '\n' ' ' <"$T/log")" = "mntroot rw mntroot ro " ]; check $? "it starts at boot, and the system partition is closed again"
[ ! -e "$U/fill_disk" ] && [ ! -e "$U/emergency.sh" ] && [ ! -e "$U/autosetup/hush" ] && [ ! -e "$U/autosetup/koreader.kpkg" ] && [ ! -e "$U/documents/spidercat.azw3" ] && [ ! -e "$U/update_x.bin" ]; check $? "what was only needed for the setup is gone"
[ "$(cat "$U/documents/mine.epub")" = mine ]; check $? "the books are left alone"
# Half way: the second part cannot be copied the first time.
kindle; printf '#!/bin/sh\ncase "$*" in *hush/.*) exit 1;; esac\nexec /bin/cp "$@"\n' >"$T/bin/cp"; chmod +x "$T/bin/cp"
run; code=$?; rm -f "$T/bin/cp"
[ $code != 0 ] && [ -e "$U/emergency.sh" ] && [ ! -e "$T/launched" ] && [ -d "$U/autosetup/hush" ]; check $? "when copying fails, it is tried again at the next start"
run; [ -f "$T/launched" ] && [ -f "$U/koreader/plugins/hush.koplugin/main.lua" ] && [ ! -e "$U/emergency.sh" ]; check $? "and then it works"
[ "$bad" = 0 ] && echo "RESULT PASS $good" || { echo "RESULT FAIL $bad of $((good + bad))"; tail -5 "$U/autosetup/autosetup.log"; }
exit "$bad"
