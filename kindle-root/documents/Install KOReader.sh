#!/bin/sh
# Name: Install KOReader
# Author: one-tap installer
#
# Appears in the library only after the SpiderCat jailbreak. One tap does what the
# KindleModding guide asks you to type in the search bar, plus the post-jailbreak cleanup:
#   1. delete any downloaded update files and the fill_disk placeholder folder
#      (SpiderCat blocks OTA updates itself, so the filler is no longer needed)
#   2. ;kpm update
#   3. ;kpm install koreader
# Wi-Fi must be ON. Output is printed on screen.

KPM=/var/local/kmc/bin/kpm

echo "1/3 Removing update files and storage filler..."
rm -f /mnt/us/update*.bin /mnt/us/update.bin.tmp.partial
rm -rf /mnt/us/fill_disk
sync

if [ ! -x "$KPM" ]; then
    echo "KPM not found at $KPM - is the jailbreak finished?"
    sleep 15
    exit 1
fi

echo "2/3 Updating package list (needs Wi-Fi)..."
"$KPM" -y update

echo "3/3 Installing KOReader..."
if "$KPM" -y install koreader; then
    echo "DONE. Open 'KOReader' from your library."
else
    echo "Install failed. Check Wi-Fi and tap this again,"
    echo "or type  ;kpm install koreader  in the search bar."
fi
sleep 15
