import csv, math, sys
exec(open("analyze.py").read().split("S = [s for s")[0].replace("path = sys.argv[1]", "path = sys.argv[1]"))
TOP, BOT = 100, 1370
def inband(x, y): return y <= TOP or y >= BOT
print("contacts with any frame outside the edge bands (y<=%d or y>=%d):" % (TOP, BOT))
for c in contacts:
    pts = c["pts"]
    if not pts: continue
    out = [p for p in pts if not inband(p[1], p[2])]
    if not out: continue
    ph = phase_at(c["m0"])[1]
    dur = (c.get("t1", pts[-1][0]) - c["t0"]) * 1000
    first_out_i = next(i for i, p in enumerate(pts) if not inband(p[1], p[2]))
    st = pts[0]; fo = out[0]; en = pts[-1]
    tail = pts[first_out_i:]
    sp = max(math.dist(p[1:], fo[1:]) for p in tail)
    print(f" {ph:16s} t={(c['m0']-phases[0][0])/1e6:6.1f} dur={dur:5.0f}ms n={len(pts):3d} start=({st[1]},{st[2]}){'*BAND*' if inband(st[1],st[2]) else ''} first_out=({fo[1]},{fo[2]}) after {1000*(fo[0]-c['t0']):.0f}ms end=({en[1]},{en[2]}) spread_after={sp:.0f} maj={max(c['major'] or [0])}")
