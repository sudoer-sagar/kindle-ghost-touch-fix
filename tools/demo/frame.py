"""Put emulator screenshots into a simple e-reader frame and lay them out for the README.

Usage:
  python frame.py one  <screen.png> <out.png> [--night]
  python frame.py row  <out.png> <screen.png> [<screen.png> ...] [--caption "A|B|C"]
Needs: pip install pillow
"""
import sys, os
from PIL import Image, ImageDraw, ImageFont, ImageOps

BEZEL, RADIUS, SCALE = 70, 64, 0.42
FONT_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "kindle-root", "fonts")

def font(size):
    p = os.path.join(FONT_DIR, "AtkinsonHyperlegible-Regular.ttf")
    return ImageFont.truetype(p, size) if os.path.exists(p) else ImageFont.load_default(size)

def device(path, night=False):
    scr = Image.open(path).convert("L")
    if night:  # the Kindle inverts the panel in hardware; the emulator does not
        scr = ImageOps.invert(scr)
    # e-ink paper is not pure white
    scr = scr.point(lambda v: int(18 + v * (236 - 18) / 255)).convert("RGB")
    w, h = scr.size
    W, H = w + 2 * BEZEL, h + 2 * BEZEL + 40
    body = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(body)
    d.rounded_rectangle((0, 0, W - 1, H - 1), RADIUS, fill=(28, 28, 30), outline=(60, 60, 64), width=3)
    d.rounded_rectangle((BEZEL - 6, BEZEL - 6, BEZEL + w + 5, BEZEL + h + 5), 10, fill=(10, 10, 10))
    body.paste(scr, (BEZEL, BEZEL))
    out = body.resize((int(W * SCALE), int(H * SCALE)), Image.LANCZOS)
    return out

def shadowed(img, pad=30):
    W, H = img.size
    canvas = Image.new("RGBA", (W + 2 * pad, H + 2 * pad), (0, 0, 0, 0))
    canvas.paste(img, (pad, pad), img)
    return canvas

if __name__ == "__main__":
    mode = sys.argv[1]
    args = [a for a in sys.argv[2:] if not a.startswith("--")]
    night = "--night" in sys.argv
    if mode == "one":
        shadowed(device(args[0], night)).save(args[1], optimize=True)
    elif mode == "row":
        out, shots = args[0], args[1:]
        caps = []
        if "--caption" in sys.argv:
            caps = sys.argv[sys.argv.index("--caption") + 1].split("|")
            shots = [s for s in shots if s != sys.argv[sys.argv.index("--caption") + 1]]
        devs = [device(s[:-6], True) if s.endswith(":night") else device(s) for s in shots]
        gap, pad, cap_h = 36, 40, (64 if caps else 0)
        W = sum(d.size[0] for d in devs) + gap * (len(devs) - 1) + 2 * pad
        H = max(d.size[1] for d in devs) + 2 * pad + cap_h
        canvas = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        x = pad
        dr = ImageDraw.Draw(canvas)
        f = font(30)
        for i, dv in enumerate(devs):
            canvas.paste(dv, (x, pad), dv)
            if i < len(caps):
                dr.text((x + dv.size[0] // 2, pad + dv.size[1] + 22), caps[i], font=f, fill=(110, 110, 110), anchor="ma")
            x += dv.size[0] + gap
        canvas.save(out, optimize=True)
    print("wrote", args[1] if mode == "one" else args[0])
