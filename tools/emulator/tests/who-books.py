# Books for who.lua: python3 -I who-books.py <folder>. A story with a name in known places, one without contents, a PDF.
import sys, zipfile, os

out = sys.argv[1]
filler = "The tide moved slowly under the pier and the gulls kept their distance from the men who mended nets. "

def pad(n):
    return "".join("<p>%s</p>" % (filler * 3) for _ in range(n))

chapters = [
    ("The Arrival", pad(3) + "<p>The boat came in at noon. Her sister met the new harbour master, Mrs. Calloway, who wore a grey coat. Nobody spoke.</p>" + pad(5)),
    ("The Office", pad(3) + "<p>\u201cWill you wait?\u201d Calloway\u2019s office was cold and the Calloways had moved twice. I will, she said.</p>" + pad(5)),
    ("The Question", pad(3) + "<p>\u201cAsk Calloway,\u201d said Maren. Tomorrow would do.</p>" + pad(5)),
    ("The Departure", "<p>Calloway had left for ever, and the Lantern went with her.</p>" + pad(4)),
]

def epub(path, title, parts, contents):
    with zipfile.ZipFile(path, "w") as z:
        z.writestr("mimetype", "application/epub+zip")
        z.writestr("META-INF/container.xml", '<?xml version="1.0"?><container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles><rootfile full-path="c.opf" media-type="application/oebps-package+xml"/></rootfiles></container>')
        items, spine, nav = "", "", ""
        for i, (head, body) in enumerate(parts):
            h = "<h1>%s</h1>" % head if contents else ""
            z.writestr("c%d.xhtml" % i, '<?xml version="1.0" encoding="utf-8"?><html xmlns="http://www.w3.org/1999/xhtml"><head><title>x</title></head><body>%s%s</body></html>' % (h, body))
            items += '<item id="c%d" href="c%d.xhtml" media-type="application/xhtml+xml"/>' % (i, i)
            spine += '<itemref idref="c%d"/>' % i
            nav += '<navPoint id="n%d" playOrder="%d"><navLabel><text>%s</text></navLabel><content src="c%d.xhtml"/></navPoint>' % (i, i + 1, head, i)
        toc = ""
        if contents:
            z.writestr("toc.ncx", '<?xml version="1.0"?><ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1"><navMap>%s</navMap></ncx>' % nav)
            items += '<item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>'
        z.writestr("c.opf", '<?xml version="1.0"?><package xmlns="http://www.idpf.org/2007/opf" version="2.0" unique-identifier="u"><metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title>%s</dc:title><dc:identifier id="u">%s</dc:identifier><dc:language>en</dc:language></metadata><manifest>%s</manifest><spine%s>%s</spine></package>' % (title, title, items, ' toc="ncx"' if contents else "", spine))

os.makedirs(out, exist_ok=True)
epub(os.path.join(out, "who.epub"), "Who Test", chapters, True)
epub(os.path.join(out, "plain.epub"), "No Contents", chapters, False)

objs = [b"<</Type/Catalog/Pages 2 0 R>>", b"<</Type/Pages/Kids[3 0 R]/Count 1>>",
        b"<</Type/Page/Parent 2 0 R/MediaBox[0 0 300 400]/Resources<</Font<</F 5 0 R>>>>/Contents 4 0 R>>",
        None, b"<</Type/Font/Subtype/Type1/BaseFont/Helvetica>>"]
text = b"BT /F 14 Tf 30 340 Td (Calloway came in.) Tj ET"
objs[3] = b"<</Length %d>>stream\n%s\nendstream" % (len(text), text)
pdf, at = b"%PDF-1.4\n", []
for i, o in enumerate(objs):
    at.append(len(pdf))
    pdf += b"%d 0 obj\n%s\nendobj\n" % (i + 1, o)
x = len(pdf)
pdf += b"xref\n0 6\n0000000000 65535 f \n" + b"".join(b"%010d 00000 n \n" % a for a in at)
pdf += b"trailer\n<</Size 6/Root 1 0 R>>\nstartxref\n%d\n%%%%EOF\n" % x
open(os.path.join(out, "who.pdf"), "wb").write(pdf)
