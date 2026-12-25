import sys, os, glob
from fontTools.ttLib import TTFont
bad = 0
for p in sorted(glob.glob(os.path.join(sys.argv[1], "*.ttf"))):
    f = TTFont(p, lazy=True)
    n = f["name"]
    fam, sty = n.getDebugName(1), n.getDebugName(2)
    w, sel, mac = f["OS/2"].usWeightClass, f["OS/2"].fsSelection, f["head"].macStyle
    var = "fvar" in f
    ok = (("Bold" in sty) == (w == 700)) and not var and n.getDebugName(16) is None
    if not ok: bad += 1
    print(f"{os.path.basename(p):40s} {fam:24s} {sty:12s} w={w} sel={sel:#x} mac={mac} {'VAR!' if var else ''} {'' if ok else 'BAD'}")
print("bad", bad)
