#!/bin/sh
# Does the launcher keep the installed boot job up to date? sh bootjob-sync-sim.sh <full path of koreader.sh>
K="$1"
[ -f "$K" ] && [ "${K#/}" != "$K" ] || { echo "give the launcher's full path"; exit 1; }
R=$(mktemp -d); mkdir -p $R/bin $R/etc $R/us/autosetup; cd $R
printf "description x\nscript\nend script\n" > $R/us/autosetup/koreader_autostart.conf
printf "old\n" > $R/etc/koreader_autostart.conf
printf '#!/bin/sh\necho 0\n' > $R/bin/id
printf '#!/bin/sh\necho "mntroot $1" >> %s/log\n' "$R" > $R/bin/mntroot
chmod +x $R/bin/*
export PATH=$R/bin:$PATH
{ echo 'hush_mark() { :; }'; sed -n "/^HUSH_JOB_SRC=/,/^fi$/p" "$K" | sed "s#/mnt/us#$R/us#; s#/etc/upstart#$R/etc#"; } > blk.sh
sh blk.sh
echo "run1: $(tr '\n' ' ' < $R/log) | installed=$(cmp -s $R/us/autosetup/koreader_autostart.conf $R/etc/koreader_autostart.conf && echo yes) | perms=$(stat -c %a $R/etc/koreader_autostart.conf) | crash.log: $(cat crash.log)"
rm -f $R/log; sh blk.sh; echo "run2 (unchanged): mntroot calls=$(cat $R/log 2>/dev/null | wc -l)"
printf "broken\n" > $R/us/autosetup/koreader_autostart.conf; sh blk.sh; echo "run3 (broken source): installed copy still valid=$(grep -c '^end script' $R/etc/koreader_autostart.conf)"
# The first time: only when the computer has asked for it (install.ps1 -Everything).
printf "description x\nscript\nend script\n" > $R/us/autosetup/koreader_autostart.conf; rm -f $R/etc/koreader_autostart.conf $R/log
sh blk.sh; echo "run4 (no job, not asked for): installed=$([ -f $R/etc/koreader_autostart.conf ] && echo yes || echo no) mntroot calls=$(cat $R/log 2>/dev/null | wc -l)"
echo asked > $R/us/autosetup/START_AT_BOOT
sh blk.sh; echo "run5 (no job, asked for): installed=$(cmp -s $R/us/autosetup/koreader_autostart.conf $R/etc/koreader_autostart.conf && echo yes || echo no) $(tr '\n' ' ' < $R/log)"
