"""Make a small demo library of EPUBs for screenshots and tests.

The books, authors and text are made up for this project (no real books are needed to try Hush or to
reproduce the screenshots). Covers are drawn in grayscale, the way an e-ink screen shows them.

Usage: python make_library.py <output folder> [font folder]
       python make_library.py ~/koemu-demo/home/books ../../kindle-root/fonts
Needs: pip install pillow
"""
import os, sys, random, time, zipfile, io, html

OUT = sys.argv[1]
FONTS = sys.argv[2] if len(sys.argv) > 2 else ""
os.makedirs(OUT, exist_ok=True)

from PIL import Image, ImageDraw, ImageFont

BOOKS = [
    # title, author, series, index, motif, tone (background gray), days since added, description
    ("The Quiet Hours", "Ada Linden", "Harbour Light", 1, "sun", 232, 2,
     "A lighthouse keeper's daughter keeps a record of every ship that passes, until one of them stops."),
    ("Salt and Lantern", "Ada Linden", "Harbour Light", 2, "waves", 70, 9,
     "The second Harbour Light novel: a winter of storms, a missing logbook, and a town that remembers."),
    ("A Field Guide to Small Weather", "Tomas Ferro", None, 0, "rain", 245, 14,
     "Essays on fog, drizzle, frost and the other weather nobody forecasts."),
    ("The Cartographer's Daughter", "Mira Okafor", None, 0, "grid", 40, 20,
     "Maps lie, her father said. She sets out to find out which ones."),
    ("Notes on Stillness", "Hana Ishida", None, 0, "circle", 250, 26,
     "Short chapters on attention, boredom and the lost art of doing one thing at a time."),
    ("The Orchard Year", "Clara Venn", None, 0, "tree", 120, 33,
     "Twelve months in a failing apple orchard, told month by month."),
    ("Ink and Tide", "Rowan Hale", None, 0, "waves", 210, 41,
     "A printer's apprentice, a flooded city and the last press still running."),
    ("The Glass Observatory", "Felix Mardell", None, 0, "stars", 30, 47,
     "On a mountain above the clouds, two astronomers stop speaking to each other."),
    ("A Short History of Paper", "Imogen Reyes", None, 0, "lines", 238, 55,
     "From mulberry bark to the page you are holding: a history of the most patient invention."),
    ("Winter Letters", "Sofia Lund", None, 0, "snow", 90, 63,
     "Letters between two sisters, one in the far north and one who never left home."),
    ("The Lamplighter's Almanac", "Owen Thale", None, 0, "lamp", 55, 70,
     "Facts, rules and superstitions collected by the last lamplighter of a small city."),
    ("Harbour Light: Stories", "Ada Linden", "Harbour Light", 3, "sun", 150, 80,
     "Seven short stories set in the town of the Harbour Light novels."),
]

OPENING = [
    "The ships came past the point at all hours, but Nell liked the ones that came at dawn best. In the grey before sunrise they were only lights, a green one and a red one and a white one high on the mast, and she could pretend they were anything at all.",
    "Her father kept the official log in a black book with a cracked spine. Hers was a school exercise book with a tide table glued inside the cover. She wrote down every ship, the hour, the weather and one more thing that nobody had asked for: what she thought each ship was carrying.",
    "Oranges, she wrote, on the morning of the first frost. A piano for a church in the north. Letters that should have been sent a long time ago.",
    "The lamp turned above them, patient as a clock. Every eleven seconds the beam crossed the kitchen window and laid a pale stripe across the table, across the bread, across her father's hands as he cut it. She had stopped noticing the light years ago, the way you stop hearing a river.",
    "It was the stripe that told her something was wrong. It crossed the table, and then, for the first time she could remember, it came back.",
    "Her father had put down the knife. He was looking past her, out to the water, where a ship that should have been halfway to the horizon was standing perfectly still.",
    "“Get the glass,” he said. Not the way he said it when a seal was on the rocks, or when the mail boat was late. He said it quietly, as if the ship might hear.",
    "She ran up the iron stairs two at a time, past the oil store and the room where the old lenses were kept wrapped in felt, and took the brass telescope down from its hooks. When she came back he had opened the door, and the cold came in, and with it the smell of salt and something else she could not name.",
]
SENTENCES = [
    "The wind came round to the east in the afternoon and stayed there.",
    "Nobody in the town could remember a winter like it, though everyone claimed to.",
    "She wrote it down, because writing it down was what she did.",
    "The harbour wall was older than the town, and in some places older than the sea.",
    "There is a kind of silence that only happens after snow, and another that only happens after an argument.",
    "He folded the map along its old creases, as if the paper remembered the way better than he did.",
    "By the time the kettle boiled, the fog had taken the far side of the bay.",
    "The letter had been opened and closed again so many times that the envelope was soft as cloth.",
    "It is easy to love a place in summer; the test is the second week of February.",
    "The boats came in one by one, low in the water, and the gulls followed them like gossip.",
    "She counted the steps to the top of the tower, as she always did, and got a different number, as she always did.",
    "Somewhere below, a door banged in the wind and nobody went to close it.",
    "The lamp had to be wound every four hours, and in all the years he kept it he never once forgot.",
    "There were things her mother had known about the sea that were not written down anywhere.",
    "In the morning the beach was covered with things the storm had decided it did not want.",
    "He spoke slowly, as people do when they have rehearsed something and then decided to say it differently.",
    "The tide table said low water at a quarter past six, and the tide, for once, agreed.",
    "She read until the candle guttered, then lay awake listening to the house settle around her.",
    "Every town has a story it tells about itself, and a different one it believes.",
    "The ferry was late, then very late, then suddenly, impossibly, early.",
]

def font(name, size):
    for f in (name, "Literata-Regular.ttf"):
        p = os.path.join(FONTS, f)
        if FONTS and os.path.exists(p):
            return ImageFont.truetype(p, size)
    return ImageFont.load_default(size)

def wrap(draw, text, fnt, width):
    lines, line = [], ""
    for w in text.split():
        t = (line + " " + w).strip()
        if draw.textlength(t, font=fnt) <= width:
            line = t
        else:
            lines.append(line); line = w
    lines.append(line)
    return lines

def cover(title, author, motif, tone, rng):
    W, H = 600, 900
    im = Image.new("L", (W, H), tone)
    d = ImageDraw.Draw(im)
    ink = 20 if tone > 128 else 245
    soft = (tone + ink) // 2
    if motif == "sun":
        d.ellipse((180, 420, 420, 660), fill=soft)
        for i in range(6):
            y = 600 + i * 26
            d.rectangle((0, y, W, y + 10), fill=tone if i % 2 else soft)
    elif motif == "waves":
        for i in range(9):
            y = 430 + i * 42
            pts = [(x, y + 14 * __import__("math").sin(x / 38 + i)) for x in range(0, W + 10, 10)]
            d.line(pts, fill=soft, width=6)
    elif motif == "rain":
        for _ in range(140):
            x, y = rng.randrange(W), rng.randrange(380, H - 60)
            d.line((x, y, x - 8, y + 30), fill=soft, width=3)
    elif motif == "grid":
        for i in range(0, W, 50):
            d.line((i, 380, i, H), fill=soft, width=2)
        for j in range(380, H, 50):
            d.line((0, j, W, j), fill=soft, width=2)
        d.line((80, 820, 220, 520, 360, 700, 520, 430), fill=ink, width=7)
    elif motif == "circle":
        d.ellipse((150, 430, 450, 730), outline=soft, width=10)
    elif motif == "tree":
        d.rectangle((285, 560, 315, 800), fill=soft)
        d.ellipse((160, 400, 440, 640), fill=soft)
    elif motif == "stars":
        for _ in range(90):
            x, y, r = rng.randrange(W), rng.randrange(360, H - 40), rng.choice((2, 2, 3, 5))
            d.ellipse((x - r, y - r, x + r, y + r), fill=soft)
        d.pieslice((140, 640, 460, 960), 180, 360, fill=soft)
    elif motif == "lines":
        for i in range(14):
            y = 420 + i * 30
            d.line((60, y, W - 60 - rng.randrange(0, 200), y), fill=soft, width=5)
    elif motif == "snow":
        for _ in range(120):
            x, y, r = rng.randrange(W), rng.randrange(360, H - 40), rng.choice((3, 4, 6))
            d.ellipse((x - r, y - r, x + r, y + r), fill=soft)
    elif motif == "lamp":
        d.rectangle((290, 520, 310, 860), fill=soft)
        d.polygon([(250, 520), (350, 520), (330, 440), (270, 440)], fill=soft)
        d.ellipse((280, 455, 320, 495), fill=tone)
    tf = font("EBGaramond-Regular.ttf", 64)
    y = 90
    for line in wrap(d, title, tf, W - 100):
        d.text((W // 2, y), line, font=tf, fill=ink, anchor="ma")
        y += 74
    af = font("EBGaramond-Italic.ttf", 34)
    d.text((W // 2, y + 24), author, font=af, fill=ink, anchor="ma")
    buf = io.BytesIO()
    im.save(buf, "JPEG", quality=88)
    return buf.getvalue()

def chapter_html(title, paras):
    body = "\n".join("<p>%s</p>" % html.escape(p) for p in paras)
    return ('<?xml version="1.0" encoding="utf-8"?>\n<!DOCTYPE html>\n<html xmlns="http://www.w3.org/1999/xhtml" xml:lang="en">'
            '<head><title>%s</title><link rel="stylesheet" type="text/css" href="style.css"/></head>'
            '<body><h2>%s</h2>\n%s\n</body></html>' % (html.escape(title), html.escape(title), body))

def make(book, n):
    title, author, series, idx, motif, tone, days, desc = book
    rng = random.Random(title)
    chapters = []
    nchap = rng.randrange(14, 24)
    for c in range(nchap):
        paras = []
        if c == 0 and title == "The Quiet Hours":
            paras = list(OPENING)
        for _ in range(rng.randrange(28, 44)):
            paras.append(" ".join(rng.sample(SENTENCES, rng.randrange(3, 7))))
        chapters.append(("Chapter %d" % (c + 1), paras))
    uid = "urn:hush-demo:%d" % n
    fname = "%s - %s.epub" % (title.replace(":", ""), author)
    path = os.path.join(OUT, fname)
    with zipfile.ZipFile(path, "w") as z:
        z.writestr(zipfile.ZipInfo("mimetype"), "application/epub+zip", compress_type=zipfile.ZIP_STORED)
        z.writestr("META-INF/container.xml", '<?xml version="1.0"?><container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles></container>', compress_type=zipfile.ZIP_DEFLATED)
        z.writestr("OEBPS/style.css", "p{margin:0;text-indent:1.2em;text-align:justify}h2{text-align:center;margin:2em 0 1em}", compress_type=zipfile.ZIP_DEFLATED)
        z.writestr("OEBPS/cover.jpg", cover(title, author, motif, tone, rng), compress_type=zipfile.ZIP_STORED)
        manifest, spine, navpts, navli = [], [], [], []
        for i, (ct, paras) in enumerate(chapters, 1):
            z.writestr("OEBPS/c%d.xhtml" % i, chapter_html(ct, paras), compress_type=zipfile.ZIP_DEFLATED)
            manifest.append('<item id="c%d" href="c%d.xhtml" media-type="application/xhtml+xml"/>' % (i, i))
            spine.append('<itemref idref="c%d"/>' % i)
            navpts.append('<navPoint id="n%d" playOrder="%d"><navLabel><text>%s</text></navLabel><content src="c%d.xhtml"/></navPoint>' % (i, i, ct, i))
            navli.append('<li><a href="c%d.xhtml">%s</a></li>' % (i, ct))
        series_meta = ('<meta name="calibre:series" content="%s"/><meta name="calibre:series_index" content="%d"/>' % (series, idx)) if series else ""
        opf = ('<?xml version="1.0" encoding="utf-8"?><package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="uid">'
               '<metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:identifier id="uid">%s</dc:identifier><dc:title>%s</dc:title>'
               '<dc:creator>%s</dc:creator><dc:language>en</dc:language><dc:description>%s</dc:description>'
               '<meta property="dcterms:modified">2026-12-01T00:00:00Z</meta><meta name="cover" content="cover"/>%s</metadata>'
               '<manifest><item id="cover" href="cover.jpg" media-type="image/jpeg" properties="cover-image"/>'
               '<item id="css" href="style.css" media-type="text/css"/><item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>'
               '<item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>%s</manifest><spine toc="ncx">%s</spine></package>'
               % (uid, html.escape(title), html.escape(author), html.escape(desc), series_meta, "".join(manifest), "".join(spine)))
        z.writestr("OEBPS/content.opf", opf, compress_type=zipfile.ZIP_DEFLATED)
        z.writestr("OEBPS/toc.ncx", '<?xml version="1.0" encoding="utf-8"?><ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1"><head><meta name="dtb:uid" content="%s"/></head><docTitle><text>%s</text></docTitle><navMap>%s</navMap></ncx>' % (uid, html.escape(title), "".join(navpts)), compress_type=zipfile.ZIP_DEFLATED)
        z.writestr("OEBPS/nav.xhtml", '<?xml version="1.0" encoding="utf-8"?><!DOCTYPE html><html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"><head><title>Contents</title></head><body><nav epub:type="toc"><ol>%s</ol></nav></body></html>' % "".join(navli), compress_type=zipfile.ZIP_DEFLATED)
    t = time.time() - days * 86400
    os.utime(path, (t, t))
    return fname

for n, b in enumerate(BOOKS, 1):
    print(make(b, n))
