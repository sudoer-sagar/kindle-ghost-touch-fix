#!/bin/sh
# One-time KOReader and Hush setup after the SpiderCat jailbreak, so nothing has to be tapped.
# (The computer puts all of this on the drive: tools/prepare.ps1.)
# Started in the background by /mnt/us/emergency.sh on the first boot after the jailbreak.
# No Wi-Fi needed: KOReader is installed from autosetup/koreader.kpkg on the Kindle itself.
# Steps:
#   1. delete the storage filler and any downloaded update files (SpiderCat blocks OTA)
#   2. install KOReader from the local package (falls back to KPM over Wi-Fi if that fails)
#   3. put Hush into it, with its fonts, dictionaries and reading settings (from autosetup/hush)
#   4. install an upstart job that starts KOReader on every boot
#   5. tidy the library, remove the emergency.sh hook, launch KOReader
# Progress: /mnt/us/autosetup/autosetup.log (and short messages on screen).
# If it fails it retries on the next restart, up to 6 times.

DIR=/mnt/us/autosetup
LOG="$DIR/autosetup.log"
PKG="$DIR/koreader.kpkg"
KPM=/var/local/kmc/bin/kpm
LAUNCH='cd /mnt/us && UNPACK_DIR=/mnt/us exec sh koreader/koreader.sh --asap'
export PATH=/var/local/kmc/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:$PATH

# Only one copy at a time (/tmp is cleared on every boot).
mkdir /tmp/koreader-autosetup.lock 2>/dev/null || exit 0

FBINK=""
for f in /mnt/us/libkh/bin/fbink /var/local/kmc/bin/fbink /usr/local/bin/fbink /usr/bin/fbink; do
    if [ -x "$f" ]; then FBINK="$f"; break; fi
done

say() {
    echo "$(date '+%Y-%m-%d %H:%M:%S') $*" >> "$LOG"
    [ -n "$FBINK" ] && "$FBINK" -q -m -p -y -6 "$*" >/dev/null 2>&1
}

cleanup() {
    lipc-set-prop com.lab126.powerd preventScreenSaver 0 >/dev/null 2>&1
    rmdir /tmp/koreader-autosetup.lock 2>/dev/null
}
trap cleanup EXIT

n=$(cat "$DIR/attempts" 2>/dev/null)
n=$(( ${n:-0} + 1 ))
echo "$n" > "$DIR/attempts"
echo "===== autosetup v2 attempt $n, $(date), uid=$(id -u)" >> "$LOG"
if [ "$n" -gt 6 ]; then
    say "KOReader setup gave up after 6 tries - see autosetup.log"
    rm -f /mnt/us/emergency.sh
    exit 1
fi

# Let the home screen and services finish starting.
sleep 30
say "KOReader setup: starting (try $n of 6)"

# 1. Post-jailbreak cleanup.
rm -f /mnt/us/update*.bin /mnt/us/update.bin.tmp.partial
if [ -d /mnt/us/fill_disk ]; then
    say "Freeing storage..."
    rm -rf /mnt/us/fill_disk
    sync
fi

# 2. Install KOReader if it is not there yet. Keep the Kindle awake only while installing.
if [ ! -f /mnt/us/koreader/koreader.sh ]; then
    lipc-set-prop com.lab126.powerd preventScreenSaver 1 >/dev/null 2>&1

    if [ -f "$PKG" ] && [ -e /lib/ld-linux-armhf.so.3 ]; then
        say "Installing KOReader (no Wi-Fi needed)..."
        rm -rf "$DIR/pkg"
        mkdir -p "$DIR/pkg"
        tar -xzf "$PKG" -C "$DIR/pkg" >> "$LOG" 2>&1
        if [ ! -f "$DIR/pkg/koreader/koreader.sh" ]; then
            echo "tar -z failed, trying gzip -dc | tar" >> "$LOG"
            gzip -dc "$PKG" | tar -xf - -C "$DIR/pkg" >> "$LOG" 2>&1
        fi
        if [ -f "$DIR/pkg/koreader/koreader.sh" ]; then
            (cd "$DIR/pkg" && sh ./install.sh) >> "$LOG" 2>&1
        else
            echo "package extraction failed" >> "$LOG"
        fi
        rm -rf "$DIR/pkg"
        sync
    fi

    # Fallback: KPM over Wi-Fi (waits up to 3 minutes for a connection).
    if [ ! -f /mnt/us/koreader/koreader.sh ] && [ -x "$KPM" ]; then
        say "Trying KOReader download over Wi-Fi..."
        lipc-set-prop com.lab126.cmd wirelessEnable 1 >/dev/null 2>&1
        t=0
        while [ "$(lipc-get-prop com.lab126.wifid cmState 2>/dev/null)" != "CONNECTED" ] && [ "$t" -lt 36 ]; do
            sleep 5
            t=$((t + 1))
        done
        echo "wifi cmState: $(lipc-get-prop com.lab126.wifid cmState 2>/dev/null)" >> "$LOG"
        sh -l -c "$KPM -y update; $KPM -y install koreader" </dev/null >> "$LOG" 2>&1
    fi

    lipc-set-prop com.lab126.powerd preventScreenSaver 0 >/dev/null 2>&1
    if [ ! -f /mnt/us/koreader/koreader.sh ]; then
        say "KOReader install failed - will retry after next restart"
        exit 1
    fi
fi
say "KOReader installed"

# Library icon that launches KOReader directly (works with or without KPM).
[ -f "$DIR/KOReader.sh" ] && cp "$DIR/KOReader.sh" /mnt/us/documents/KOReader.sh

# 3. Hush, if the computer has left it here. KOReader's own launcher and settings are kept as *.pre-hush.
if [ -f "$DIR/hush/koreader/koreader.sh" ]; then
    say "Installing Hush..."
    for f in koreader.sh settings.reader.lua; do
        if [ -f "/mnt/us/koreader/$f" ] && [ ! -f "/mnt/us/koreader/$f.pre-hush" ]; then
            cp "/mnt/us/koreader/$f" "/mnt/us/koreader/$f.pre-hush" >> "$LOG" 2>&1
        fi
    done
    if cp -rf "$DIR/hush/." /mnt/us/ >> "$LOG" 2>&1 && sync \
        && cmp -s "$DIR/hush/koreader/koreader.sh" /mnt/us/koreader/koreader.sh; then
        rm -rf "$DIR/hush"
        say "Hush installed"
    else
        say "Hush could not be copied - will retry after next restart"
        exit 1
    fi
fi

# 4. Auto-start KOReader on every boot (replace any older copy of the job).
if ! cmp -s "$DIR/koreader_autostart.conf" /etc/upstart/koreader_autostart.conf 2>/dev/null; then
    say "Enabling KOReader auto-start..."
    if mntroot rw >> "$LOG" 2>&1; then
        cp "$DIR/koreader_autostart.conf" /etc/upstart/koreader_autostart.conf >> "$LOG" 2>&1
        chmod 0644 /etc/upstart/koreader_autostart.conf 2>/dev/null
        sync
        mntroot ro >> "$LOG" 2>&1
    fi
    if [ -f /etc/upstart/koreader_autostart.conf ]; then
        echo "auto-start job installed" >> "$LOG"
    else
        echo "auto-start job NOT installed (mntroot failed)" >> "$LOG"
    fi
fi

# 5. Tidy up and finish. (koreader_autostart.conf stays: KOReader's launcher keeps the boot job in step with it.)
rm -f "$PKG" /mnt/us/documents/spidercat.azw3 "/mnt/us/documents/Install KOReader.sh"
rm -rf /mnt/us/documents/spidercat.sdr
rm -f /mnt/us/emergency.sh
date > "$DIR/DONE"
sync

say "All done - starting KOReader"
sleep 3
sh -l -c "$LAUNCH" </dev/null >> "$LOG" 2>&1
exit 0
