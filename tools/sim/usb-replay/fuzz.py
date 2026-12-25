#!/usr/bin/env python3
"""Random USB histories for hush-usb.sh, played by replay.py (Linux: WSL is fine).

    python3 fuzz.py KOREADER_DIR gen FIRST COUNT serial|parallel      histories number FIRST ... (from 500 on: close together,
                                                                      from 5000 on: the trouble begins before the computer has the drive,
                                                                      from 30000 on: with computers that nap, and "Safely remove")
    python3 fuzz.py KOREADER_DIR run serial|parallel SCALE 'JSON' [N] one list of histories, each N times

Whatever happens: KOReader starts exactly once and never while the computer has the drive; the drive is back with a computer
that is there 45 s after the trouble has ended; after an eject KOReader is back in time; nothing is left behind."""
import sys, os, json, random, types, re
from concurrent.futures import ThreadPoolExecutor
SNAP = sys.argv[1]; HERE = os.path.dirname(os.path.abspath(__file__))
src = open(HERE + "/replay.py", encoding="utf-8").read().rstrip()
assert src.endswith("main()"); src = src[:-6]
def sub(a, b):
    global src
    assert a in src, a
    src = src.replace(a, b)
sub('note("cable back")', 'note("cable back"); opt["plugged"] = n')
sub('if not had and rel() < 100: pending.append', 'if not had and arg == "final-retry": pending.append')
a = src.index("        if anchor is not None and end is None:"); b = src.index("        time.sleep(0.015)")
src = src[:a] + '''        if anchor is not None:
            te, cable_in = opt["te"], opt["cable_in"]
            r = rel()
            if has and not starts_seen and ejected_at is not None and opt.get("plugged", 0) > ejected_at: ejected_at = None
            if cable_in and r > te and has and not starts_seen and "back" not in opt and ejected_at is None: opt["back"] = r - te
            if cable_in and ejected_at is None and "final" not in opt and r > te + 46:
                if not starts_seen:
                    if has: opt["final"] = r; pending.append((r + 0.1, "eject", None)); events.append((r, "eject", None))
                    elif "noback" not in opt: opt["noback"] = True
            if starts_seen and "started" not in opt: opt["started"] = r
            last = max(te, ejected_at - anchor if ejected_at is not None else 0)
            if "started" in opt and r > max(opt["started"], last) + 12: break
            if r > te + 240: break
        elif n > deadline_never + 1: break
''' + src[b:]
a = src.index("    if len(began) != 1:"); b = src.index('    if get(CHIP) != "auto"')
src = src[:a] + '''    if len(began) != 1: why.append("KOReader started %d times" % len(began))
    te = opt["te"]; res = result[0] if result else "-"
    ej = ejected_at - anchor if ejected_at is not None and anchor is not None else None
    if ej is not None and began:
        if began[0] > ej + HOME_WITHIN and res == "ejected": why.append("KOReader late after eject (%.0f s)" % (began[0]-ej))
        if res != "ejected" and began[0] > ej: why.append("after an eject: result " + res)
    if ej is not None and not began: why.append("ejected, KOReader never came")
    gone = res == "unplugged" and not opt["short"]   # (pulled long enough)
    if res == "nousb" and opt["may_end"] and ej is None: opt["cable_in"] = False
    if res == "released": # (the computer is done with the Kindle; what is plugged in later is a new connection)
        opt["cable_in"] = False
        if not any("safely remove" in x for x in notes): why.append("released, but nobody has removed it")
    if poked: why.append("a sleeping computer was offered the line %d times" % poked)
    if opt["cable_in"] and ej is None and not gone:
        if opt.get("noback") and not (began and began[0] <= te + 46): why.append("drive not back 45 s after the trouble")
        elif began and began[0] > te and opt.get("back") is None: why.append("gave up (%s) after trouble ended" % res)
        elif began and res == "ejected": why.append("result ejected without an eject")
    if opt["cable_in"] and began and res in ("lost","nousb") and ej is None and opt["short"]: why.append("gave up (%s) although each trouble was short" % res)
    if opt["cable_in"] and ej is None and began and began[0] <= te: why.append("KOReader (%s) during the trouble, no eject" % res) if opt["short"] else None
''' + src[b:]
R = types.ModuleType("R"); R.__file__ = HERE + "/replay.py"
exec(compile(src, "replay_fz", "exec"), R.__dict__)

def gen(i):
    r = random.Random(1000 + i); close = i >= 500; ev = []; t = r.choice([2, 8, 20, 40]) + r.random()
    if i >= 5000 or r.random() < 0.08: t = -9 + r.choice([0, 0, r.uniform(0, 9)])
    pulled = False
    for k in range(r.choice([2,3,3,4]) if i >= 500 else r.choice([1, 2, 2, 3, 3, 4])):
        if i >= 30000: close = i % 2 == 0; kind = r.choice(["reset","dead","pull","off","sleep","sleep","tray","tray","eject"])
        else: kind = r.choice(["reset","reset","dead","pull","off","sleep","eject"] + (["eject","eject"] if close else []))
        if kind in ("eject", "tray") and t < 0: kind = "reset"
        d = 0
        if kind == "reset": d = r.choice([0.1,0.2,0.2,1,2.5,5,10,20,30]); ev.append([t,"reset",d])
        elif kind == "dead": d = 0; ev.append([t,"dead",r.choice([1,1,2])])
        elif kind == "off": d = r.choice([3,10,30,45]); ev.append([t,"off",d])
        elif kind == "sleep":
            d = r.choice([3,15,50]); ev += [[t,"sleep",r.choice([None,"closed"]) if i >= 30000 else None],[t+d,"wake",None]]
        elif kind == "pull":
            d = r.choice([0.3,1,2,3,4.5,5.5,8,15]); ev.append([t,"pull",None])
            if r.random() < 0.8: ev.append([t+d,"plug",None])
            else: break
        else: ev.append([t,kind,None])
        gap = r.choice([r.uniform(0.05,0.6), r.uniform(0.6,4), r.uniform(4,15), r.uniform(15,30)])
        # close together: the next one may begin while this one still lasts
        t += r.uniform(0.05, 2) if close else (gap if (r.random() < 0.5 and kind != "pull") else d + gap)
    return [[round(a,2),b,c] for a,b,c in ev]

def opts(ev):
    ev = sorted(ev, key=lambda e: e[0])
    te = 0; cable = True; short = True
    for t, k, a in ev:
        d = a if k in ("reset","off") else 10 * a if k == "dead" else 0   # (a dead port costs two or three tries)
        te = max(te, t + d)
        if k == "pull": cable = False
        if k == "plug": cable = True
    # "short": all the trouble together is well under the helper's patience of a minute
    start = min([e[0] for e in ev if e[1] != "eject"] + [te])
    short = te - start < 40
    last = None
    for t, k, a in sorted(ev, key=lambda e: e[0]):
        if k == "pull": last = t
        if k == "plug" and last is not None and t - last >= 4: short = False   # (a real unplug: the session may end)
    # Before the computer had the drive: nobody there for 25 s is taken for a charger, and a cable that is out for 5 s ends it.
    # (KOReader comes back, and offers the connection again as soon as a computer is there.)
    away = []; out = None; may_end = False
    for t, k, a in ev:
        if k == "off": away.append((t, t + a))
        elif k == "sleep": away.append((t, min(x[0] for x in ev if x[1] == "wake" and x[0] > t)))
        elif k == "pull" and out is None: out = t
        elif k == "plug" and out is not None:
            away.append((out, t)); may_end = may_end or (out < 0 and t - out >= 4); out = None
    since = upto = None
    for a, b in sorted(away):
        if upto is None or a > upto + 6: since, upto = a, b # (a computer needs some seconds to come up again)
        else: upto = max(upto, b)
        may_end = may_end or (since < 0 and upto - since >= 18)
    # (The helper looks once a second: a contact shorter than that does not end a time without the cable. And a computer
    # that could not be reached for a minute, whatever the reason, is given up.)
    def longest(spans, gap):
        most = 0; since = upto = None
        for a, b in sorted(spans):
            if upto is None or a > upto + gap: since, upto = a, b
            else: upto = max(upto, b)
            most = max(most, upto - since)
        return most
    pulls = []; out = None
    for t, k, a in ev:
        if k == "pull" and out is None: out = t
        elif k == "plug" and out is not None: pulls.append((out, t)); out = None
    resets = [(t, t + a) for t, k, a in ev if k == "reset"]
    may_end = may_end or (ev[0][0] < 0 and (longest(pulls, 1.5) >= 4 or longest(away + resets, 6) >= 55))
    return dict(te=te, cable_in=cable, short=short, from_start=ev[0][0] < 0, may_end=may_end)

def run(name, ev, udev, scale):
    args = types.SimpleNamespace(src=SNAP, scale=scale, udev=udev, v=False)
    o = opts(ev)
    try: _, why, notes = R.run_case((name, [tuple(e) for e in ev], "fuzz", o), args)
    except Exception as e:
        import traceback; why, notes = ["harness: " + traceback.format_exc()[-300:]], []
    return why, notes

R.OUT = os.path.expanduser("~/koemu-usb/fuzz")
os.makedirs(R.OUT, exist_ok=True)
if sys.argv[2] == "gen":
    first, count, udev = int(sys.argv[3]), int(sys.argv[4]), sys.argv[5]
    def one(i):
        ev = gen(i); why, _ = run("h%d" % i, ev, udev, 5)
        return i, ev, why
    with ThreadPoolExecutor(12) as x: res = list(x.map(one, range(first, first + count)))
    with open(R.OUT + "/results.jsonl", "a") as f:
        for i, ev, why in res:
            f.write(json.dumps(dict(i=i, udev=udev, ev=ev, why=why)) + "\n")
            if why: print(i, udev, json.dumps(ev), why)
    print("batch done", first, count, sum(bool(w) for _,_,w in res), "fail")
else:
    udev, scale = sys.argv[3], float(sys.argv[4]); hs = json.loads(sys.argv[5]); n = int(sys.argv[6]) if len(sys.argv) > 6 else 3
    jobs = [(k, j, h) for k, h in enumerate(hs) for j in range(n)]
    def one(x):
        k, j, h = x
        why, notes = run("r%d_%d" % (k, j), h, udev, scale); return k, j, why
    with ThreadPoolExecutor(min(12, len(jobs))) as x: res = list(x.map(one, jobs))
    for k, j, why in res: print(k, j, why or "ok")
