"""Draw docs/images/ghost-map.svg: where ghost touches and real taps started on the panel.

Usage: python ghost_map.py touch-20261212-171805.csv ../../docs/images/ghost-map.svg
"""
import os, sys, io, contextlib, runpy

csv_path, out = sys.argv[1], sys.argv[2]
sys.argv = ["analyze.py", csv_path]
with contextlib.redirect_stdout(io.StringIO()):
    g = runpy.run_path(os.path.join(os.path.dirname(os.path.abspath(__file__)), "analyze.py"))
ghost, real = g["ghost"], g["real"]

PW, PH = 1072, 1448        # panel pixels
TOP, BOT = 168, 104        # the shield's strips
s = 0.5                    # panel scale in the figure
W, H = 1240, 890
ox, oy = 70, 110           # panel origin
INK, INK2, STRIP, GHOST, REAL = "#191919", "#666666", "#efefef", "#257de0", "#f47230"
px = lambda x: round(ox + x * s, 1)
py = lambda y: round(oy + y * s, 1)
o = []
def text(x, y, t, size=21, fill=INK, anchor="start", weight="400"):
    o.append('<text x="%s" y="%s" font-size="%d" fill="%s" text-anchor="%s" font-weight="%s" dominant-baseline="central">%s</text>' % (x, y, size, fill, anchor, weight, t))
def dot(cx, cy, r, color, filled):
    if filled:
        o.append('<circle cx="%s" cy="%s" r="%s" fill="%s" stroke="#ffffff" stroke-width="2"/>' % (cx, cy, r + 1, color))
    else:
        o.append('<circle cx="%s" cy="%s" r="%s" fill="none" stroke="%s" stroke-width="3"/>' % (cx, cy, r, color))

text(ox, 58, "Where touches started on this Kindle's screen", 30, weight="700")
for y, h in ((0, TOP), (PH - BOT, BOT)):
    o.append('<rect x="%s" y="%s" width="%s" height="%s" fill="%s"/>' % (px(0), py(y), PW * s, h * s, STRIP))
for y in (TOP, PH - BOT):
    o.append('<path d="M%s %sH%s" stroke="%s" stroke-width="1"/>' % (px(0), py(y), px(PW), INK2))
o.append('<rect x="%s" y="%s" width="%s" height="%s" fill="none" stroke="%s" stroke-width="2"/>' % (px(0), py(0), PW * s, PH * s, INK2))
text(px(18), py(34), "top strip, %d pixels" % TOP, 17, INK2)
text(px(18), py(PH - BOT / 2), "bottom strip, %d pixels" % BOT, 17, INK2)
text(px(PW / 2), py(PH * 0.62), "everything you can tap", 21, INK2, "middle")
for c in real: dot(px(c["x0"]), py(c["y0"]), 6, REAL, False)
for c in ghost: dot(px(c["x0"]), py(c["y0"]), 6, GHOST, True)

lx, ly = px(PW) + 70, oy + 20
for y, color, filled, label, sub in (
        (ly, GHOST, True, "Ghost touch (%d)" % len(ghost), "recorded while nobody touched the screen"),
        (ly + 80, REAL, False, "Real tap or hold (%d)" % len(real), "made on purpose, near targets on the screen")):
    dot(lx + 8, y, 8, color, filled)
    text(lx + 32, y, label)
    text(lx + 32, y + 30, sub, 17, INK2)
y = ly + 200
for line in ("Every ghost started near the top or the", "bottom edge, on sensor lines that are", "broken or weak.", "",
             "The shield makes these two places into", "strips for the clock and your progress.", "A touch that starts there is ignored, and",
             "nothing that can be tapped lies there."):
    text(lx, y, line); y += 32
text(lx, y + 24, "Kindle Paperwhite 4, 1072 x 1448 pixels, 12 December 2026", 17, INK2)
os.makedirs(os.path.dirname(os.path.abspath(out)), exist_ok=True)
with open(out, "w", encoding="utf-8", newline="\n") as f:
    f.write('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 %d %d" width="%d" height="%d" font-family="system-ui, -apple-system, \'Segoe UI\', Helvetica, Arial, sans-serif">\n'
            '<title>Where ghost touches and real taps started on the screen</title>\n<rect width="%d" height="%d" fill="#ffffff"/>\n%s\n</svg>\n' % (W, H, W, H, W, H, "\n".join(o)))
print(out, len(ghost), "ghosts", len(real), "real")
