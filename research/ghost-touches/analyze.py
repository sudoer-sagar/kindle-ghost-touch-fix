"""Reconstruct touch contacts from a GhostLab recording and summarise ghost vs. deliberate touches."""
import csv, math, sys
from collections import defaultdict

path = sys.argv[1]
W, H = 1072, 1448
ABS = {47: "slot", 48: "major", 49: "minor", 50: "wmajor", 53: "x", 54: "y", 57: "tid", 58: "pressure"}

phases = []  # (t_us, name, tx, ty)
raw = []     # (t_us_mono, ev_time_s, type, code, value)
for row in csv.reader(open(path)):
    k = row[0]
    if k == "P":
        phases.append((int(row[1]), row[2], int(row[3]) if row[3] else None, int(row[4]) if row[4] else None))
    elif k == "R":
        raw.append((int(row[1]), float(row[2]), int(row[3]), int(row[4]), int(row[5])))

# de-duplicate the repeated first intro marker
seen = set(); phases = [p for p in phases if not (p[1] in seen or seen.add(p[1]))]

def phase_at(t):
    cur = phases[0]
    for p in phases:
        if p[0] <= t:
            cur = p
    return cur

# Rebuild contacts (multitouch protocol B). Use kernel event time for accuracy, mono time for phase lookup.
slot = 0
state = defaultdict(dict)       # slot -> current values
open_c = {}                     # slot -> contact dict
contacts = []
pending = defaultdict(dict)
for (tm, te, typ, code, val) in raw:
    if typ == 3:
        name = ABS.get(code)
        if name == "slot":
            slot = val
        elif name == "tid":
            if val >= 0:
                open_c[slot] = {"slot": slot, "tid": val, "t0": te, "m0": tm, "pts": [], "major": [], "pressure": [], "wmajor": []}
            else:
                c = open_c.pop(slot, None)
                if c:
                    c["t1"] = te
                    contacts.append(c)
        elif name in ("x", "y"):
            pending[slot][name] = val
        elif name in ("major", "pressure", "wmajor"):
            if slot in open_c:
                open_c[slot][name].append(val)
    elif typ == 0 and code == 0:
        for s, d in list(pending.items()):
            st = state[s]; st.update(d)
            if s in open_c and "x" in st and "y" in st:
                open_c[s]["pts"].append((te, st["x"], st["y"]))
        pending.clear()

def summarize(c):
    pts = c["pts"]
    dur = (c.get("t1", pts[-1][0] if pts else c["t0"]) - c["t0"]) * 1000
    n = len(pts)
    if n == 0:
        return None
    x0, y0 = pts[0][1], pts[0][2]; x1, y1 = pts[-1][1], pts[-1][2]
    path = sum(math.dist(pts[i][1:], pts[i - 1][1:]) for i in range(1, n))
    maxjump = max([math.dist(pts[i][1:], pts[i - 1][1:]) for i in range(1, n)] or [0])
    spread = max(math.dist(p[1:], (x0, y0)) for p in pts)
    ph = phase_at(c["m0"])
    tgt = (ph[2], ph[3]) if ph[2] is not None else None
    return dict(phase=ph[1], t=(c["m0"] - phases[0][0]) / 1e6, dur=dur, n=n, x0=x0, y0=y0, x1=x1, y1=y1,
                path=path, disp=math.dist((x0, y0), (x1, y1)), spread=spread, maxjump=maxjump,
                major=max(c["major"] or [0]), wmajor=max(c["wmajor"] or [0]), pressure=max(c["pressure"] or [0]),
                dtarget=math.dist((x0, y0), tgt) if tgt else None, slot=c["slot"])

S = [s for s in (summarize(c) for c in contacts) if s]
print(f"contacts: {len(S)}  (phases: {len(phases)})")
by_phase = defaultdict(list)
for s in S:
    by_phase[s["phase"]].append(s)
dur_ph = {phases[i][1]: (phases[i + 1][0] - phases[i][0]) / 1e6 for i in range(len(phases) - 1)}
print("\nphase              secs  contacts  rate/min")
for p in [p[1] for p in phases]:
    n = len(by_phase[p]); d = dur_ph.get(p, 0)
    print(f"{p:18s} {d:5.0f} {n:8d}  {60 * n / d if d else 0:7.1f}")

def table(rows, title):
    print(f"\n== {title} ({len(rows)})")
    print(" phase              t(s)  dur(ms)  n  x0   y0   disp  path spread maxjmp major wmaj press dTgt slot")
    for s in rows:
        print(f" {s['phase']:17s} {s['t']:6.1f} {s['dur']:7.0f} {s['n']:3d} {s['x0']:4d} {s['y0']:4d} {s['disp']:5.0f} {s['path']:5.0f} {s['spread']:5.0f} {s['maxjump']:5.0f} {s['major']:5d} {s['wmajor']:4d} {s['pressure']:5d} "
              f"{'' if s['dtarget'] is None else f'{s[chr(100)+chr(116)+chr(97)+chr(114)+chr(103)+chr(101)+chr(116)]:4.0f}'} {s['slot']}")

ghost = [s for s in S if s["phase"] in ("intro", "rest1", "rest2")]
table(ghost, "GHOST (no one touching)")
table([s for s in S if s["phase"].startswith(("tap", "hold"))], "TAP / HOLD phases")
table([s for s in S if s["phase"].startswith("swipe")], "SWIPE phases")

def stats(rows, key):
    v = sorted(r[key] for r in rows)
    if not v: return "-"
    q = lambda f: v[min(len(v) - 1, int(f * len(v)))]
    return f"min {v[0]:.0f} p10 {q(.1):.0f} med {q(.5):.0f} p90 {q(.9):.0f} max {v[-1]:.0f}"

real = [s for s in S if (s["phase"].startswith(("tap", "hold")) and s["dtarget"] is not None and s["dtarget"] < 150)
        or (s["phase"].startswith("swipe") and s["disp"] > 250)]
print("\n== distributions")
for key in ("dur", "n", "major", "wmajor", "pressure", "spread", "maxjump"):
    print(f"{key:9s} ghost: {stats(ghost, key):45s} | real: {stats(real, key)}")
print("\nghost start positions (x,y):", [(s['x0'], s['y0']) for s in ghost])
