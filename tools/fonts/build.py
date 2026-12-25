"""Make the book fonts in kindle-root/fonts: Regular, Bold, Italic and Bold Italic of 17 families.

KOReader's crengine does not use variable fonts well, so ten families are cut into four static styles
with proper names and weights. The other seven have a reserved font name: a changed version may not
carry it, so they are taken as their makers built them, byte for byte. All families are under the SIL
Open Font License; their licence files are copied to OUT/licenses.

Usage: python build.py <download cache folder> <output folder> [family dir ...]
       python build.py cache ../../kindle-root/fonts      (then: python check.py ../../kindle-root/fonts)
Needs: pip install fonttools (not for the seven that are taken as they are)
"""
import os, sys, urllib.request, urllib.parse

SRC, OUT = sys.argv[1], sys.argv[2]
os.makedirs(OUT, exist_ok=True)
RAW = "https://raw.githubusercontent.com/google/fonts/main/ofl/"
VAR = {  # dir: (family, upright file, italic file, extra pinned axes)
    "literata": ("Literata", "Literata[opsz,wght].ttf", "Literata-Italic[opsz,wght].ttf", {"opsz": 12}),
    "ebgaramond": ("EB Garamond", "EBGaramond[wght].ttf", "EBGaramond-Italic[wght].ttf", {}),
    "bitter": ("Bitter", "Bitter[wght].ttf", "Bitter-Italic[wght].ttf", {}),
    "crimsonpro": ("Crimson Pro", "CrimsonPro[wght].ttf", "CrimsonPro-Italic[wght].ttf", {}),
    "vollkorn": ("Vollkorn", "Vollkorn[wght].ttf", "Vollkorn-Italic[wght].ttf", {}),
    "alegreya": ("Alegreya", "Alegreya[wght].ttf", "Alegreya-Italic[wght].ttf", {}),
    "newsreader": ("Newsreader", "Newsreader[opsz,wght].ttf", "Newsreader-Italic[opsz,wght].ttf", {"opsz": 12}),
    "andadapro": ("Andada Pro", "AndadaPro[wght].ttf", "AndadaPro-Italic[wght].ttf", {}),
}
STATIC = {  # dir: (family, {style: file})
    "atkinsonhyperlegible": ("Atkinson Hyperlegible", {"Regular": "AtkinsonHyperlegible-Regular.ttf", "Bold": "AtkinsonHyperlegible-Bold.ttf", "Italic": "AtkinsonHyperlegible-Italic.ttf", "Bold Italic": "AtkinsonHyperlegible-BoldItalic.ttf"}),
    "spectral": ("Spectral", {"Regular": "Spectral-Regular.ttf", "Bold": "Spectral-Bold.ttf", "Italic": "Spectral-Italic.ttf", "Bold Italic": "Spectral-BoldItalic.ttf"}),
}

GH = "https://raw.githubusercontent.com/"
def styles(regular, bold, italic, bold_italic):
    return {"Regular": regular, "Bold": bold, "Italic": italic, "Bold Italic": bold_italic}
AS_IS = {  # dir: (family, folder, {style: file}): reserved font names, so not a byte is changed
    "sourceserif4": ("Source Serif 4", GH + "adobe-fonts/source-serif/release/TTF/",
                     styles("SourceSerif4-Regular.ttf", "SourceSerif4-Bold.ttf", "SourceSerif4-It.ttf", "SourceSerif4-BoldIt.ttf")),
    "merriweather": ("Merriweather", GH + "SorkinType/Merriweather/master/fonts/ttf/",
                     styles("Merriweather-Regular.ttf", "Merriweather-Bold.ttf", "Merriweather-Italic.ttf", "Merriweather-BoldItalic.ttf")),
    "lora": ("Lora", GH + "cyrealtype/Lora-Cyrillic/main/fonts/ttf/",
             styles("Lora-Regular.ttf", "Lora-Bold.ttf", "Lora-Italic.ttf", "Lora-BoldItalic.ttf")),
    # (In the newer release, 2.005, the italic calls itself a regular font: crengine would show it for all text.)
    "librebaskerville": ("Libre Baskerville", GH + "impallari/Libre-Baskerville/master/",
                         styles(*("legacy/version-1.051 - African Pri/fonts/ttf/LibreBaskerville-%s.ttf" % s for s in ("Regular", "Bold", "Italic")),
                                "fonts/ttf/LibreBaskerville-BoldItalic.ttf")),
    "charissil": ("Charis SIL", RAW + "charissil/",
                  styles("CharisSIL-Regular.ttf", "CharisSIL-Bold.ttf", "CharisSIL-Italic.ttf", "CharisSIL-BoldItalic.ttf")),
    "gentiumbookplus": ("Gentium Book Plus", RAW + "gentiumbookplus/",
                        styles("GentiumBookPlus-Regular.ttf", "GentiumBookPlus-Bold.ttf", "GentiumBookPlus-Italic.ttf", "GentiumBookPlus-BoldItalic.ttf")),
    "ptserif": ("PT Serif", RAW + "ptserif/",
                styles("PT_Serif-Web-Regular.ttf", "PT_Serif-Web-Bold.ttf", "PT_Serif-Web-Italic.ttf", "PT_Serif-Web-BoldItalic.ttf")),
}

def fetch(d, name, folder=None):
    path = os.path.join(SRC, d, name)
    if not os.path.exists(path):
        os.makedirs(os.path.dirname(path), exist_ok=True)
        url = (folder or RAW + d + "/") + urllib.parse.quote(name)
        with urllib.request.urlopen(url, timeout=120) as r, open(path + ".part", "wb") as f:
            f.write(r.read())
        os.replace(path + ".part", path)
    return path

def rename(font, family, style):
    bold, italic = "Bold" in style, "Italic" in style
    ps = (family + "-" + style).replace(" ", "")
    name = font["name"]
    for nid in (16, 17, 21, 22, 25):
        name.removeNames(nameID=nid)
    for nid, val in ((1, family), (2, style), (4, family + " " + style if style != "Regular" else family), (6, ps)):
        name.setName(val, nid, 3, 1, 0x409)
        name.setName(val, nid, 1, 0, 0)
    os2 = font["OS/2"]
    os2.usWeightClass = 700 if bold else 400
    sel = os2.fsSelection & ~(0x01 | 0x20 | 0x40 | 0x200)  # clear italic, bold, regular, oblique
    sel |= (0x20 if bold else 0) | (0x01 if italic else 0)
    if not bold and not italic:
        sel |= 0x40
    os2.fsSelection = sel
    font["head"].macStyle = (1 if bold else 0) | (2 if italic else 0)

def save(font, family, style):
    rename(font, family, style)
    out = os.path.join(OUT, (family + "-" + style).replace(" ", "") + ".ttf")
    font.save(out)
    return out

only = set(sys.argv[3:])
def licence(d, family):
    os.makedirs(os.path.join(OUT, "licenses"), exist_ok=True)
    try:
        src = fetch(d, "OFL.txt")
        with open(src, "rb") as a, open(os.path.join(OUT, "licenses", family.replace(" ", "") + "-OFL.txt"), "wb") as b:
            b.write(a.read())
    except Exception as e:
        print("licence for", family, "not found:", e)

for d, (family, folder, files) in AS_IS.items():
    if only and d not in only: continue
    licence(d, family)
    for style, file in files.items():
        out = os.path.join(OUT, (family + "-" + style).replace(" ", "") + ".ttf")
        with open(fetch(d, file, folder), "rb") as a, open(out, "wb") as b:
            b.write(a.read())
        print(out, "(as it is)", flush=True)
if only and only <= set(AS_IS): sys.exit()

from fontTools.ttLib import TTFont
from fontTools.varLib import instancer
for d, (family, up, it, pins) in VAR.items():
    if only and d not in only: continue
    licence(d, family)
    for file, italic in ((up, False), (it, True)):
        src = fetch(d, file)
        for wght, bold in ((400, False), (700, True)):
            vf = TTFont(src)
            axes = {a.axisTag: a for a in vf["fvar"].axes}
            loc = {}
            for tag, a in axes.items():
                if tag == "wght":
                    loc[tag] = max(a.minValue, min(a.maxValue, wght))
                elif tag in pins:
                    loc[tag] = max(a.minValue, min(a.maxValue, pins[tag]))
                else:
                    loc[tag] = a.defaultValue
            st = instancer.instantiateVariableFont(vf, loc)
            style = ("Bold " if bold else "") + ("Italic" if italic else "")
            style = style.strip() or "Regular"
            print(save(st, family, style), loc, flush=True)
for d, (family, files) in STATIC.items():
    if only and d not in only: continue
    licence(d, family)
    for style, file in files.items():
        f = TTFont(fetch(d, file))
        print(save(f, family, style), flush=True)
