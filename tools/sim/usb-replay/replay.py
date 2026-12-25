#!/usr/bin/env python3
"""Plays USB histories against hush-usb.sh and hush-usb-event.sh on a pretend Kindle (Linux: WSL is fine).

    python3 replay.py [-v] [--scale 5] [--udev serial|parallel] [part of a case's name ...]

The histories are real where there is one: the 25 December log (the line was reset every 155 ms for ten seconds), the
205 ms blink of 24 December, a cable that was really pulled (power gone at once, "line lost" two seconds later), and
"Safely remove" in the Windows taskbar (the line falls asleep, two seconds later the Kindle's kernel closes the drive)."""
import argparse, os, shutil, signal, subprocess, sys, time
from concurrent.futures import ThreadPoolExecutor
HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.abspath(HERE + "/../../../kindle-root/koreader")
OUT = os.path.expanduser("~/koemu-usb")

# What the Kindle's own notifyusb does (the original belongs to Amazon and is not copied here).
NOTIFYUSB = """#!/bin/sh
case "$ACTION" in
    add) lipc-send-event -r 3 com.lab126.hal usbPlugIn ;;
    remove) lipc-send-event -r 3 com.lab126.hal usbPlugOut ;;
    online) lipc-send-event -r 3 com.lab126.hal usbConfigured ;;
    offline) lipc-send-event -r 3 com.lab126.hal usbUnconfigured ${UNPLUG:+-s $UNPLUG} ;;
esac
"""

# A case: name, history, what must come out of it, options.
#   history: (seconds since the computer first had the drive, what happens, argument); below zero: 9 s + that after the
#   start (so -9 is at once). Option from_start: all of them are counted that way, whether the computer has the drive or not
#   what happens: "sleep" = the computer sleeps (argument "closed": the kernel closes the drive then), "tray" = safely removed
#   outcome: "ejected" / "released" / "unplugged" / "lost" / "nousb": KOReader comes back once, with this result
# Options: fine = the line works again from then on, and the computer must have the drive within `back` seconds of it;
#   hidden = the drive must never leave the computer before the eject; by = KOReader is back at the latest then;
#   patience = so long the helper waits for a computer that sleeps (two hours are a little long for a test)
def eject(t): return (t, "eject", None)
CASES = [
 ("normal-eject",       [eject(40)], "ejected", dict(hidden=True)),
 ("blink-0.2s",         [(40, "reset", 0.2), eject(60)], "ejected", dict(fine=40.2, back=4, hidden=True)),
 ("blink-2.5s",         [(40, "reset", 2.5), eject(60)], "ejected", dict(fine=42.5, back=4, hidden=True)),
 ("three-blinks",       [(40, "reset", 0.2), (46, "reset", 0.2), (52, "reset", 0.2), eject(75)], "ejected", dict(fine=52.2, back=4, hidden=True)),
 ("resets-10s",         [(40, "reset", 10.1), eject(75)], "ejected", dict(fine=50.1, back=8, hidden=True)),
 ("resets-20s",         [(40, "reset", 20.0), eject(95)], "ejected", dict(fine=60, back=20)),
 ("broken-cable",       [(40, "reset", 300)], "lost", dict(by=40 + 110)),
 ("broken-from-start",  [(-9, "reset", 300)], "nousb", dict(by=100)),
 ("dead-at-handover",   [(-9, "reset", 1), (-7.6, "dead", 1), eject(40)], "ejected", dict(from_start=True, fine=0, back=14)),
 ("dead-port",          [(40, "dead", 1), eject(75)], "ejected", dict(fine=43, back=10, hidden=True)),
 ("stubborn-port",      [(40, "dead", 2), eject(80)], "ejected", dict(fine=52, back=10, hidden=True)),
 ("very-stubborn-port", [(40, "dead", 3), eject(100)], "ejected", dict(fine=61, back=17)),
 ("stuck-port",         [(40, "dead", 9)], "lost", dict(by=40 + 35, stuck=True)),
 ("eject-in-a-blink",   [(40, "reset", 0.2), eject(40.3)], "ejected", dict(by=62)),
 ("nap",                [(30, "sleep", None), (45, "wake", None), eject(70)], "ejected", dict(fine=45, back=4, hidden=True)),
 ("nap-drive-closed",   [(30, "sleep", "closed"), (45, "wake", None), eject(75)], "ejected", dict(fine=45, back=8)),
 ("asleep-and-back",    [(30, "sleep", None), (80, "wake", None), (80.5, "reset", 0.2), eject(105)], "ejected", dict(fine=80.7, back=8)),
 ("asleep-for-long",    [(30, "sleep", None), (170, "wake", None), eject(195)], "ejected", dict(fine=170, back=8)),
 ("asleep-long-closed", [(30, "sleep", "closed"), (170, "wake", None), (170.4, "reset", 0.2), eject(195)], "ejected", dict(fine=170.6, back=8)),
 # The line goes while volumd is handing out the drive, and the kernel closes the drive because the computer sleeps:
 # nobody has it then, and nobody is told.
 ("asleep-at-handover", [(-3.56, "reset", 0.1), (-3.24, "reset", 0.2), (0.76, "sleep", "closed"), (3.76, "wake", None), eject(70)], "ejected", dict(from_start=True, fine=3.76, back=45)),
 ("asleep-twice-early", [(-2.79, "reset", 0.2), (0.73, "sleep", "closed"), (3.52, "wake", None), (3.73, "sleep", "closed"), (53.52, "wake", None), eject(110)], "ejected", dict(from_start=True, fine=53.52, back=45)),
 ("asleep-for-good",    [(30, "sleep", None)], "lost", dict(patience=60, by=30 + 95)),
 ("asleep-closed",      [(30, "sleep", "closed")], "lost", dict(patience=60, by=30 + 75)),
 ("asleep-then-pulled", [(30, "sleep", None), (80, "pull", None)], "lost", dict(by=80 + 12)),
 ("safely-removed",     [(40, "tray", None)], "released", dict(by=40 + 12)),
 ("removed-and-pulled", [(40, "tray", None), (44, "pull", None)], "released", dict(by=40 + 14)),
 ("removed-pulled-now", [(40, "tray", None), (40.7, "pull", None)], "released", dict(by=40 + 14)),
 ("removed-and-off",    [(40, "tray", None), (40.2, "off", 500)], "released", dict(by=40 + 14)),
 ("asleep-no-power",    [(30, "sleep", None), (32, "pull", None)], "unplugged", dict(by=32 + 22)),
 ("cable-pulled",       [(40, "pull", None)], "unplugged", dict(by=40 + 20)),
 ("pulled-back-1s",     [(40, "pull", None), (41, "plug", None), eject(65)], "ejected", dict(fine=41, back=8)),
 ("pulled-back-3s",     [(40, "pull", None), (43, "plug", None), eject(70)], "ejected", dict(fine=43, back=14)),
 ("computer-off",       [(40, "off", 500)], "lost", dict(by=40 + 110)),
 ("computer-restarts",  [(40, "off", 45), eject(130)], "ejected", dict(fine=85, back=25)),
 ("off-then-pulled",    [(40, "off", 500), (75, "pull", None)], "lost", dict(by=75 + 20)),
 ("charger",            [(-9, "charger", None)], "nousb", dict(by=45)),
 ("no-cable",           [(-9, "pull", None)], "nousb", dict(by=30)),
 ("storage-busy",       [eject(40)], "ejected", dict(start_fails=2)),
 ("unsafe-then-eject",  [(40, "reset", 1.0), eject(41.3)], "ejected", dict(by=62)),
 ("pull-unnoticed",     [(40, "pull", None)], "unplugged", dict(deaf=2, by=40 + 35)),
 ("slow-launcher",      [eject(40)], "ejected", dict(launcher=9, hidden=True)),
 ("volumd-left-paused", [eject(40)], "ejected", dict(paused=True, hidden=True)),
 ("no-stand-in",        [(40, "reset", 0.2), eject(80)], "ejected", dict(fine=40.2, back=25, standin=False)),
 ("at-boot",            [(40, "reset", 0.2), eject(60)], "ejected", dict(fine=40.2, back=4, hidden=True, boot=True)),
 ("at-boot-ejected",    [], "ejected", dict(boot=True, was_ejected=True)),
]
HOME_WITHIN = 14   # KOReader starts this long after an eject at the latest

def run_case(case, args):
    name, events, expect, opt = case
    K = args.scale
    T = OUT + "/" + args.udev + "/" + name
    shutil.rmtree(T, ignore_errors=True)
    for d in ("bin run proc us/koreader/hush var/tmp var/local lib/udev/bin dev sys/class/udc/ci_hdrc.0 "
              "sys/devices/ci_hdrc.0/gadget/lun0 sys/devices/ci_hdrc.0/power sys/class/power_supply/bd71827_ac").split():
        os.makedirs(T + "/" + d, exist_ok=True)
    def put(p, v):
        with open(T + "/" + p + "~", "w") as f: f.write(v + "\n")
        os.replace(T + "/" + p + "~", T + "/" + p)
    def get(p):
        try: return open(T + "/" + p).read().strip()
        except OSError: return ""
    UDC, LUN = "sys/class/udc/ci_hdrc.0/", "sys/devices/ci_hdrc.0/gadget/lun0/file"
    os.symlink(T + "/sys/devices/ci_hdrc.0", T + "/" + UDC + "device")
    os.mkfifo(T + "/" + UDC + "soft_connect")
    fifo = os.open(T + "/" + UDC + "soft_connect", os.O_RDWR | os.O_NONBLOCK)
    t0 = time.monotonic()
    def now(): return (time.monotonic() - t0) * K
    CHIP = "sys/devices/ci_hdrc.0/power/control"
    put(CHIP, "auto")
    put(LUN, ""); put("run/drivemode", "0"); open(T + "/events", "w").close()
    put("run/start.fails", str(opt.get("start_fails", 0))); put("run/deaf", str(opt.get("deaf", 0)))
    put("run/base", "/dev/loop/0 /mnt/base-us vfat rw,noexec,noatime 0 0")
    subprocess.check_call(["bash", HERE + "/tools.sh", T, str(K)])
    def refresh():
        put("proc/uptime", "%.2f 0.00" % (1000 + now()))
        put("proc/mounts", (get("run/base") + "\n" + get("run/binds")).strip())
    refresh()

    def rewrite(src, dst, text=None):
        s = text or open(src, encoding="utf-8").read().replace("\r\n", "\n")
        s = s.replace("PATH=/var/local/kmc/bin:", "PATH=" + T + "/bin:").replace("\nlipc-", "\n" + T + "/bin/lipc-")
        if "patience" in opt: s = s.replace("ASLEEP=7200 ", "ASLEEP=%d " % opt["patience"])
        for a in ("/mnt/us", "/var/tmp", "/var/local", "/sys/", "/proc/uptime", "/proc/mounts", "/lib/udev"):
            s = s.replace(a, "\0" + a.replace("/mnt/us", "/us"))
        open(dst, "w").write(s.replace("\0", T)); os.chmod(dst, 0o755)
    rewrite(None, T + "/lib/udev/bin/notifyusb", NOTIFYUSB)
    original = open(T + "/lib/udev/bin/notifyusb").read()
    for f in ("hush-usb.sh", "hush-usb-event.sh"):
        if f == "hush-usb-event.sh" and opt.get("standin") is False: continue
        rewrite(args.src + "/" + f, T + "/us/koreader/" + f)
    shutil.copy(T + "/us/koreader/hush-usb.sh", T + "/var/tmp/hush-usb.sh")
    # The recorder runs along, if there is a luajit for this computer.
    recorder = os.path.isfile(args.luajit)
    if recorder:
        shutil.copy(args.luajit, T + "/us/koreader/luajit"); os.chmod(T + "/us/koreader/luajit", 0o755)
        shutil.copy(args.src + "/hush-usb-line.lua", T + "/us/koreader/hush-usb-line.lua")
    # KOReader: notes when it started, pauses volumd three seconds later (as the real launcher does), then stays up.
    open(T + "/us/koreader/koreader.sh", "w").write(
        "read -r u r <'{0}/proc/uptime'; echo \"$u $(head -n 1 '{0}/var/tmp/hush-usb.result' 2>/dev/null)\" >>'{0}/run/starts'\n"
        "echo $$ >'{0}/run/koreader.pid'\n'{0}/bin/sleep' 3\nkill -STOP $(cat '{0}/run/volumd.pid')\n"
        "exec /bin/sleep 120\n".format(T))

    env = dict(os.environ, PATH=T + "/bin:/usr/bin:/bin")
    vol = subprocess.Popen([sys.executable, "-I", HERE + "/volumd.py", T, str(K)], start_new_session=True)
    put("run/volumd.pid", str(vol.pid))
    if opt.get("paused"): time.sleep(0.3); os.kill(vol.pid, signal.SIGSTOP)   # (the launcher did not wake it)

    # ---- the physical side: cable, line, computer
    power, soft, asleep, ejected, charger = True, True, False, False, False
    reset_until = off_until = -1.0
    dead, soft_off_at = 0, None
    state, link_at, announced = "configured", None, True
    lost_due = None          # a pulled cable: the port notices two seconds later
    anchor = None; pending = list(events); notes = []; starts_seen = 0; had = False; bad = []
    queue, running, done = [], [], []
    ejected_at = None; took_away = 0; deadline_never = 60
    def uevent(action, unplug=""): queue.append(dict(env, ACTION=action, UNPLUG=unplug, SEQNUM=str(100 + len(done) + len(running) + len(queue))))
    def rel(): return now() - (anchor if anchor is not None else 0)
    def note(m): notes.append("%6.1f %s" % (rel(), m))
    def klog(m):
        with open(T + "/run/dmesg", "a") as f: f.write("[ 1.0] " + m + "\n")
    def setstate(s):
        nonlocal state
        if s == state: return
        state = s; put(UDC + "state", s)
        klog("state=%d" % {"not attached": 0, "powered": 2, "default": 5, "addressed": 6, "configured": 7, "suspended": 8}[s])
        if s != "default": klog("usb_gadget_state_work: gadget state: " + s)
    put(UDC + "state", state); put("sys/class/power_supply/bd71827_ac/online", "1")
    if opt.get("launcher"): open(T + "/var/tmp/koreader.sh", "w").close()
    if opt.get("boot"): subprocess.check_call(["sh", T + "/us/koreader/hush-usb.sh", "prepare"], env=env)
    cmd = ["dash", T + "/var/tmp/hush-usb.d/helper", "boot"] if opt.get("boot") else ["dash", T + "/var/tmp/hush-usb.sh"]
    def kernel(m): klog(m + ", recovery_mode: 0")
    slept_at, closes, tray_at, poked = None, False, None, 0   # the computer sleeps, or has let go of the Kindle
    next_try = 0.0           # ... or tries to reach it again
    shared, fell_asleep, has_at = False, 0.0, 0.0
    kernel("send_online_uevent:1012 bitflags: 0x00")
    if opt.get("was_ejected"): # the computer had the drive, and ejected it, before the helper was there
        kernel("send_offline_uevent:996 bitflags: 0x02, unplug_state: 0"); ejected, announced, ejected_at, anchor = True, False, now(), now()
    elif opt.get("boot"): uevent("online")  # (at boot the Kindle hands out its drive by itself)
    helper = subprocess.Popen(cmd, cwd=T, env=env, start_new_session=True, stdout=open(T + "/helper.log", "w"), stderr=subprocess.STDOUT)
    early = [e for e in pending if e[0] < 0]; pending = [e for e in pending if e[0] >= 0]
    end = None
    while True:
        refresh(); n = now()
        if opt.get("launcher") and n > opt["launcher"] and os.path.exists(T + "/var/tmp/koreader.sh"): os.remove(T + "/var/tmp/koreader.sh")
        # what the scripts do with the line
        try: data = os.read(fifo, 4096).decode()
        except BlockingIOError: data = ""
        for w in data.split():
            note("script: " + w)
            if w == "disconnect":
                if not soft: bad.append("let go of a line that was let go")
                soft, soft_off_at = False, n
                if opt.get("stuck") and dead: # the kernel never comes back from the next order (nobody reads this pipe)
                    os.remove(T + "/" + UDC + "soft_connect"); os.mkfifo(T + "/" + UDC + "soft_connect")
            elif w == "connect":
                if soft: bad.append("took up a line that was up")
                # Tried on the real Kindle: off for three seconds (36 times), and up to four.
                if not 1.5 <= n - soft_off_at <= 6: bad.append("the line was let go for %.1f s" % (n - soft_off_at))
                soft = True; link_at = n; ejected = False
                if tray_at is not None: asleep = False; bad.append("the drive came back after Safely remove")
                elif asleep and shared and n >= off_until and soft_off_at - fell_asleep > 4: poked += 1; note("the sleeping computer was offered the line")
                if dead: dead -= 1; note("the port works again" if not dead else "the port is still dead")
        # the history
        due = [e for e in early if n >= e[0] + 9] + ([e for e in pending if rel() >= e[0]] if anchor is not None else [])
        for e in sorted(due, key=lambda e: e[0]):
            (early if e in early else pending).remove(e)
            _, act, arg = e
            if act == "eject":
                if not had and rel() < 100: pending.append((rel() + 0.3, "eject", None)); continue
                if not had: note("no eject: the computer has no drive"); continue
                ejected, ejected_at = True, n; put(LUN, ""); note("computer: eject"); uevent("offline", "safe"); announced = False
                kernel("send_offline_uevent:996 bitflags: 0x0a, unplug_state: 0")
            elif act == "reset": reset_until = n + arg; note("the line is reset for %.1f s" % arg)
            elif act == "dead": dead = arg; note("port dead until the line was let go %d times" % arg)
            elif act == "off" and asleep and tray_at is None: note("computer off: not while it sleeps")
            elif act == "sleep" and n < off_until: note("computer asleep: not while it is off")
            elif act == "off": off_until = n + arg; note("computer off, power on")
            elif act == "charger": charger = True
            elif act == "pull": power = False; note("cable pulled"); lost_due = n + 2.0
            elif act == "plug":
                power, ejected, link_at = True, False, n; note("cable back")
                if tray_at is not None: asleep = False   # (a computer finds a Kindle again only when it is plugged in anew)
                if lost_due is not None and announced:
                    announced = False
                    if get(LUN) != "": uevent("offline", "unsafe")
                lost_due = None
            elif act == "sleep":
                asleep, closes, slept_at, fell_asleep = True, arg == "closed", n, n; note("computer asleep")
                if dead or n < reset_until: fell_asleep = 1e9   # (nobody can tell this from a computer that has given up)
            elif act == "tray":
                if not had: note("not removed: the computer has no drive"); continue
                asleep, closes, slept_at, tray_at = True, True, n, n; note("computer: safely remove")
                if "te" in opt: opt["cable_in"], opt["cable_was"] = opt["cable_in"] and any(x[1] == "plug" and x[0] > e[0] for x in events), opt["cable_in"]
                klog("fsg_suspend:3470"); klog("g_mass_storage gadget: Guessing that we were ejected from the Windows taskbar")
            elif act == "wake":
                asleep = False; note("computer awake")
                if tray_at is not None: # (it looks at its ports again, and finds the Kindle)
                    tray_at = None
                    if "te" in opt: opt["cable_in"] = opt["cable_was"]
            put("sys/class/power_supply/bd71827_ac/online", "1" if power else "0")
        if anchor is None and opt.get("from_start"):
            if n >= 9: anchor = 9.0
        elif anchor is None:
            if get("run/drivemode") == "1":
                anchor = n; note("the computer has the drive")
                if had: note("the computer HAS the drive")
            elif n > deadline_never: anchor = n; note("the computer never got the drive")
        # the line
        fault = (dead or n < reset_until) and not asleep
        nobody = charger or n < off_until
        if not power: up = "suspended" if lost_due and n < lost_due else "not attached"
        elif not soft: up = "not attached"
        elif nobody: up = "powered"
        elif fault: up = "suspended" if int(n / 0.0775) % 2 == 0 else "default"
        elif link_at is not None and n - link_at < 1.2: up = "powered" if asleep or n - link_at < 0.9 else "addressed"
        else: up = "suspended" if asleep else "configured"
        if fault or nobody: link_at = None if fault else n
        if fault and power and soft and n >= next_try: next_try = n + 0.155; klog("state=5")   # (however busy this machine is)
        setstate(up)
        closed_now = False
        if lost_due is not None and n >= lost_due: lost = True; lost_due = None
        else: lost = (power and (not soft or nobody or (fault and not asleep)))
        if asleep and power and slept_at is not None and n - slept_at >= 2:   # (the kernel waits two seconds, then it is lost)
            slept_at = None; klog("Disconnect...."); lost = True
            if closes: closed_now = get(LUN) != ""; put(LUN, "")
        if lost and announced:
            # (The real kernel tells nobody when the computer did not have the drive, and what it notes then means nothing.)
            announced = False; out = get(LUN) != "" or closed_now
            if out: uevent("offline", "unsafe")
            kernel("send_offline_uevent:996 bitflags: 0x0%s, unplug_state: %d" % ("a" if out else "8", out))
        if up == "configured" and not announced and not ejected:
            announced = True; uevent("online"); kernel("send_online_uevent:1012 bitflags: 0x00")
        # udev: the events of one device one after the other (or, to be hard on the scripts, all at once)
        for p in running[:]:
            if p.poll() is not None: running.remove(p); done.append(p)
        while queue and (args.udev == "parallel" or not running):
            running.append(subprocess.Popen(["sh", T + "/lib/udev/bin/notifyusb"], env=queue.pop(0)))
        # what the computer sees, and the checks
        exported = get(LUN) != ""
        has = power and soft and not fault and not nobody and not ejected and exported and up in ("configured", "suspended")
        if has != had and anchor is not None: note("the computer %s the drive" % ("HAS" if has else "lost"))
        if had and not exported and not ejected: took_away += 1
        if has and not had: has_at = n
        had = has; shared = shared or (has and n - has_at > 2)   # (the helper looks once a second)
        starts = get("run/starts").splitlines()
        if len(starts) > starts_seen:
            starts_seen = len(starts); note("KOReader starts (%s)" % " ".join(starts[-1].split()[1:]))
            if exported: bad.append("KOReader started while the computer had the drive")
        if anchor is not None and end is None:
            end = max([e[0] for e in events] + [0]) + 26 if expect == "ejected" else opt["by"] + 6
            if "by" in opt: end = max(end, opt["by"] + 6)
        if expect == "nousb" and (starts_seen and n > float(starts[0].split()[0]) - 1000 + 8 or n > opt["by"] + 6): break
        if end is not None and rel() > end and not (expect == "ejected" and ejected_at is None and rel() < 125): break
        time.sleep(0.015)

    # ---- verdict
    def t_of(line): return float(line.split()[0])
    began = [t_of(x) for x in notes if "KOReader starts" in x]
    result = [x.split("(")[1][:-1] for x in notes if "KOReader starts" in x]
    why = sorted(set(bad))
    if len(began) != 1: why.append("KOReader started %d times" % len(began))
    elif result != [expect]: why.append("result %s instead of %s" % (result[0], expect))
    if expect == "ejected":
        if ejected_at is None: why.append("the computer could not eject")
        elif began:
            if began[0] < ejected_at - anchor: why.append("KOReader started before the eject")
            elif began[0] > ejected_at - anchor + HOME_WITHIN: why.append("KOReader too late after the eject (%.1f s)" % (began[0] - ejected_at + anchor))
        if "fine" in opt:
            seen = [x for x in notes if ("HAS the drive" in x or "lost the drive" in x) and t_of(x) < (ejected_at - anchor - 0.1 if ejected_at else end)]
            if not (seen and "HAS" in seen[-1]): why.append("the computer is left without the drive")
            elif t_of(seen[-1]) > opt["fine"] + opt["back"]: why.append("the drive is back too late (%.1f s)" % (t_of(seen[-1]) - opt["fine"]))
    elif began and began[0] > opt["by"]: why.append("KOReader too late (%.1f)" % began[0])
    if opt.get("was_ejected") and any("HAS the drive" in x for x in notes): why.append("the computer got the drive again")
    if expect == "released" and tray_at is None: why.append("the computer could not remove it")
    if poked: why.append("a sleeping computer was offered the line %d times" % poked)
    if opt.get("hidden") and ejected_at is not None:
        lines = get("volumd.log").splitlines()
        first = next((i for i, l in enumerate(lines) if "drive mode ON" in l), None)
        if first is None or any("unsafe" in l for l in lines[first:]): why.append("the Kindle's drive service heard of the blink")
    if get(CHIP) != "auto": why.append("touched the USB chip's own power switch")
    if open(T + "/lib/udev/bin/notifyusb").read() != original: why.append("the stand-in was left behind")
    if recorder:
        if not os.path.exists(T + "/var/tmp/hush-usb.d/luajit"): why.append("the recorder was not there")
        if began and subprocess.run(["pgrep", "-f", "--", T + "/var/tmp/hush-usb.d/hush-usb-line.lua"], stdout=subprocess.DEVNULL).returncode == 0:
            why.append("the recorder still runs next to KOReader")
    for p in [helper, vol] + running:
        try: os.killpg(p.pid, signal.SIGKILL)
        except (ProcessLookupError, PermissionError): p.kill() if p.poll() is None else None
    subprocess.call(["pkill", "-9", "-f", "--", T + "/"])
    for p in [helper, vol] + running: p.wait()
    os.close(fifo)
    open(T + "/timeline.log", "w").write("\n".join(notes) + "\n")
    return name, why, notes

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--src", default=SRC)
    ap.add_argument("--scale", type=float, default=5)
    ap.add_argument("--udev", choices=("serial", "parallel"), default="serial")
    ap.add_argument("--jobs", type=int, default=16)
    ap.add_argument("--luajit", default=os.path.expanduser("~/koemu/root/lib/koreader/luajit"), help="runs the recorder too")
    ap.add_argument("-v", action="store_true", help="print every timeline, not only the failed ones")
    ap.add_argument("cases", nargs="*")
    args = ap.parse_args(); args.src = os.path.abspath(args.src)
    todo = [c for c in CASES if not args.cases or any(p in c[0] for p in args.cases)]
    began = time.monotonic()
    with ThreadPoolExecutor(min(args.jobs, len(todo))) as ex:
        results = list(ex.map(lambda c: run_case(c, args), todo))
    failed = 0
    for name, why, notes in results:
        print("%-4s %s%s" % ("FAIL" if why else "ok", name, ": " + "; ".join(why) if why else ""))
        failed += bool(why)
        if args.v or why: print("\n".join("      " + n for n in notes))
    print("%d of %d passed in %.0f s (udev %s); logs in %s/%s/<case>/" % (len(todo) - failed, len(todo), time.monotonic() - began, args.udev, OUT, args.udev))
    sys.exit(1 if failed else 0)
main()
