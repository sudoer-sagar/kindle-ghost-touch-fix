import zipfile,sys
paras=["She wouldn\u2019t go and he didn\u2019t ask.","It isn\u2019t here; it doesn\u2019t matter.","They couldn't stay, we weren\u2019t ready.",
"Alas, I can\u2019t and I won\u2019t; you shan\u2019t.","We\u2019ll see, you\u2019re late, they\u2019ve gone, she\u2019d left, I\u2019m here.",
"The don sat in his haven with a can of won.","\u2019Twas o\u2019er, ne\u2019er again at six o\u2019clock, ma\u2019am.",
"Later that day old Rose came in.","Rose early, they left."]
z=zipfile.ZipFile(sys.argv[1],'w')
z.writestr('mimetype','application/epub+zip')
z.writestr('META-INF/container.xml','<?xml version="1.0"?><container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles><rootfile full-path="c.opf" media-type="application/oebps-package+xml"/></rootfiles></container>')
z.writestr('c.opf','<?xml version="1.0"?><package xmlns="http://www.idpf.org/2007/opf" version="2.0" unique-identifier="i"><metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title>Zz Words</dc:title><dc:identifier id="i">zz</dc:identifier><dc:language>en</dc:language></metadata><manifest><item id="p" href="p.xhtml" media-type="application/xhtml+xml"/></manifest><spine><itemref idref="p"/></spine></package>')
z.writestr('p.xhtml','<?xml version="1.0" encoding="utf-8"?><html xmlns="http://www.w3.org/1999/xhtml"><head><title>w</title></head><body>'+''.join('<p>%s</p>'%p for p in paras)+'</body></html>')
