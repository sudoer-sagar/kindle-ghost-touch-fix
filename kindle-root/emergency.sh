#!/bin/sh
# Run as root at boot by the SpiderCat/KindleModding hotfix job (/etc/upstart/kmc.conf)
# whenever /mnt/us/emergency.sh exists. Does nothing on a stock (not jailbroken) Kindle.
#
# It only starts the one-time KOReader auto-setup in the background and returns at once,
# so boot is not held up. autosetup2.sh deletes this file when it has finished.
# (autosetup2.sh = v2, installs KOReader without Wi-Fi; v1 autosetup.sh is no longer used.)

WORKER=/mnt/us/autosetup/autosetup2.sh
[ -f "$WORKER" ] || exit 0

if command -v setsid >/dev/null 2>&1; then
    setsid /bin/sh "$WORKER" </dev/null >/dev/null 2>&1 &
else
    nohup /bin/sh "$WORKER" </dev/null >/dev/null 2>&1 &
fi
exit 0
