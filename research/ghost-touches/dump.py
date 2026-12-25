import csv, sys
rows = [r for r in csv.reader(open(sys.argv[1])) if r[0] in ("R", "P")]
t0 = [int(r[1]) for r in rows if r[0] == "P"][0]
lo, hi = float(sys.argv[2]), float(sys.argv[3])
names = {47: "SLOT", 48: "MAJ", 50: "WMAJ", 53: "X", 54: "Y", 57: "TID", 58: "PRES"}
line = []
for r in rows:
    t = (int(r[1]) - t0) / 1e6
    if not (lo <= t <= hi): continue
    if r[0] == "P": print(f"--- {t:.2f} PHASE {r[2]}"); continue
    typ, code, val = int(r[3]), int(r[4]), int(r[5])
    if typ == 0:
        print(f"{t:7.3f} " + " ".join(line)); line = []
    else:
        line.append(f"{names.get(code, code)}={val}")
