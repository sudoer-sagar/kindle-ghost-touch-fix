"""A free-book catalog for the tests net.lua and net2.lua: some addresses answer at once, some late, some never, some break off.
python3 net-server.py PORT SECONDS BOOK.epub   (listens on this computer only, ends by itself)"""
import http.server, os, sys, threading, time

PORT, LIFE, BOOK = int(sys.argv[1]), float(sys.argv[2]), open(sys.argv[3], "rb").read()
asked = []

def entry(title, href, kind="application/atom+xml;profile=opds-catalog"):
    rel = 'rel="http://opds-spec.org/acquisition"' if "epub" in kind else 'rel="subsection"'
    return f'<entry><title>{title}</title><id>{href}</id><author><name>A. Tester</name></author><link type="{kind}" {rel} href="{href}"/>' \
        + ('<link type="image/png" rel="http://opds-spec.org/image" href="/cover.png"/>' if "epub" in kind else "") + "</entry>"

def feed(title, entries, more=""):
    return ('<?xml version="1.0" encoding="utf-8"?><feed xmlns="http://www.w3.org/2005/Atom"><id>x</id>'
            f"<title>{title}</title>{more}{''.join(entries)}</feed>").encode()

EPUB = "application/epub+zip"
PAGES = {
    "/root.xml": feed("Test catalog", [entry("Shelf", "/shelf.xml"), entry("Slow shelf", "/slow.xml"), entry("Silent shelf", "/never.xml"),
                                       entry("Torn shelf", "/torn.xml"), entry("Lost shelf", "/lost.xml"), entry("Good book", "/good.epub", EPUB),
                                       entry("Long book", "/long.epub", EPUB), entry("Cut book", "/cut.epub", EPUB)]),
    "/shelf.xml": feed("Shelf", [entry(f"Book {i}", "/good.epub", EPUB) for i in range(1, 30)], '<link rel="next" type="application/atom+xml" href="/next.xml"/>'),
    "/next.xml": feed("Shelf", [entry(f"Book {i}", "/good.epub", EPUB) for i in range(30, 45)], '<link rel="next" type="application/atom+xml" href="/never.xml"/>'),
    "/slow.xml": feed("Slow shelf", [entry("Patience", "/good.epub", EPUB)]),
    # how a catalog is searched stands in a file of its own; that of /find.xml is missing, like Project Gutenberg's
    "/find.xml": feed("Find", [entry("Shelf", "/shelf.xml")], '<link rel="search" type="application/opensearchdescription+xml" href="/gone.xml"/>'),
    "/seek.xml": feed("Seek", [entry("Shelf", "/shelf.xml")], '<link rel="search" type="application/opensearchdescription+xml" href="/osd.xml"/>'),
    "/osd.xml": b'<?xml version="1.0"?><OpenSearchDescription xmlns="http://a9.com/-/spec/opensearch/1.1/"><ShortName>x</ShortName><Description>y</Description>'
                b'<Url type="text/html" template="/no"/><Url type="application/atom+xml" template="/results?q={searchTerms}"/></OpenSearchDescription>',
    "/results?q=jane%20austen": feed("Results", [entry("Emma", "/good.epub", EPUB), entry("Persuasion", "/good.epub", EPUB)]),
    "/sync.xml": feed("News", [entry(f"Sync {i}", f"/good.epub?{i}", EPUB) for i in range(1, 5)]),
}

class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    def log_message(self, *a): pass
    def head(self, code, size, kind="application/atom+xml"):
        self.send_response(code); self.send_header("Content-Type", kind); self.send_header("Content-Length", str(size)); self.send_header("Connection", "close"); self.end_headers()
    def do_HEAD(self): self.answer(False)
    def do_GET(self): self.answer(True)
    def answer(self, body):
        p = self.path; asked.append(f"{self.command} {p}"); self.close_connection = True
        if p == "/asked": d = "\n".join(asked).encode(); self.head(200, len(d)); self.wfile.write(d); return
        if p == "/never.xml": time.sleep(LIFE); return
        if p == "/torn.xml": self.head(200, 5000); self.wfile.write(b"<?xml"); return
        if p == "/slow.xml": time.sleep(2.5)
        if p in PAGES: self.head(200, len(PAGES[p])); body and self.wfile.write(PAGES[p]); return
        if p == "/named":
            self.send_response(200); self.send_header("Content-Disposition", 'attachment; filename="A real name.epub"'); self.send_header("Content-Length", "0"); self.end_headers(); return
        if p.startswith("/late"): time.sleep(8)
        if p.partition("?")[0] == "/good.epub": self.head(200, len(BOOK), EPUB); body and self.wfile.write(BOOK); return
        if p == "/cut.epub": self.head(200, len(BOOK), EPUB); body and self.wfile.write(BOOK[:len(BOOK) // 2]); return
        if p == "/long.epub":
            self.head(200, 10 ** 8, EPUB)
            while body:
                try: self.wfile.write(b"x" * 20000); time.sleep(0.2)
                except OSError: return
            return
        d = b"nothing here"; self.head(404, len(d), "text/plain"); body and self.wfile.write(d)

server = http.server.ThreadingHTTPServer(("127.0.0.1", PORT), Handler)
server.daemon_threads = True
threading.Timer(LIFE, lambda: os._exit(0)).start()
server.serve_forever()
