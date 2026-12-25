#!/usr/bin/env python3
# Small stand-in for the Kindle's drive service (volumd). Usage: volumd.py T SCALE
# Reads "name value" lines from T/events, in order, also the ones that came while it was paused.
# T/run/start.fails: so many times the drive cannot be handed out (something keeps it busy).
# T/run/deaf: so many "line lost" events are missed.
import os, sys, time
T, K = sys.argv[1], float(sys.argv[2])
US = T + "/us"
LUN = "sys/devices/ci_hdrc.0/gadget/lun0/file"
def put(p, v):
    with open(T + "/" + p, "w") as f: f.write(v + "\n")
def wait(s): time.sleep(s / K)
def up(): return open(T + "/proc/uptime").read().split()[0]
def log(m):
    with open(T + "/volumd.log", "a") as f: f.write("%s %s\n" % (up(), m))
def mode(n, name):
    put("run/drivemode", str(n)); log("drive mode " + name)
def count(p):
    try: n = int(open(T + "/" + p).read() or 0)
    except (OSError, ValueError): n = 0
    if n > 0: put(p, str(n - 1))
    return n > 0
def mounted(on):
    a, b = US + "/koreader", T + "/us.hidden"
    if on and os.path.isdir(b): os.rename(b, a)
    if not on and os.path.isdir(a): os.rename(a, b)
    put("run/base", "/dev/loop/0 /mnt/base-us vfat rw,noexec,noatime 0 0" if on else "rootfs / rootfs ro 0 0")
state, pos, buf = "OFF", 0, []
while True:
    with open(T + "/events") as f:
        f.seek(pos); data = f.read()
        data = data[:data.rfind("\n") + 1]; pos += len(data.encode())
    buf += data.split("\n")[:-1]
    if not buf:
        time.sleep(0.02); continue
    ev = buf.pop(0); name = ev.split()[0]
    log("event " + ev)
    if name == "usbConfigured":
        if state != "OFF": log("already on"); continue
        mode(2, "STARTING"); wait(0.8)          # "Waiting: 800ms"
        wait(2.0)                               # unmounting the storage
        if count("run/start.fails"):
            state = "OFF"; mode(0, "OFF (unmount failed)"); continue
        mounted(False); put(LUN, "/dev/loop/0"); state = "ON"; mode(1, "ON")
    elif name == "usbUnconfigured":
        if state != "ON": log("ignoring drive mode stop: already off"); continue
        if count("run/deaf"): log("missed"); continue
        mode(3, "STOPPING"); put(LUN, ""); wait(0.4); mounted(True)
        wait(0.7); state = "OFF"; mode(0, "OFF")
