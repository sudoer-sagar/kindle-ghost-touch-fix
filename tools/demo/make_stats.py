"""Fill KOReader's reading statistics with two weeks of made-up reading, so the Home goal, streak and
Reading stats screens have something to show in screenshots. Only for an emulator demo home.

Usage: python3 make_stats.py <KOReader settings folder>   (e.g. ~/koemu-demo/home/settings)
Run KOReader once first, so the statistics plugin has created statistics.sqlite3.
"""
import sqlite3, sys, time, random, os
db = sqlite3.connect(os.path.join(sys.argv[1], "statistics.sqlite3"))
rng = random.Random(7)
books = [("The Quiet Hours", "Ada Linden", 412), ("Notes on Stillness", "Hana Ishida", 236),
         ("A Field Guide to Small Weather", "Tomas Ferro", 300), ("Salt and Lantern", "Ada Linden", 380)]
ids = {}
for t, a, p in books:
    row = db.execute("SELECT id FROM book WHERE title = ?", (t,)).fetchone()
    if not row:
        db.execute("INSERT INTO book (title, authors, notes, last_open, highlights, pages, series, language, md5, total_read_time, total_read_pages) VALUES (?,?,0,?,0,?,'','en',?,0,0)",
                   (t, a, int(time.time()), p, "demo-" + t))
        row = db.execute("SELECT id FROM book WHERE title = ?", (t,)).fetchone()
    ids[t] = (row[0], p)
db.execute("DELETE FROM page_stat_data")
now = time.time()
day0 = int(time.mktime(time.localtime(now)[:3] + (0, 0, 0, 0, 0, -1)))
minutes = [34, 22, 41, 0, 28, 55, 19, 26, 38, 31, 47, 24, 36, 17]  # oldest first, today last
page = {t: 1 for t in ids}
for i, m in enumerate(minutes):
    d = day0 - (len(minutes) - 1 - i) * 86400
    t = 21 * 3600 + d if i < len(minutes) - 1 else min(int(now) - m * 60 - 60, d + 8 * 3600)
    title = "The Quiet Hours" if i >= 8 else rng.choice(list(ids))
    bid, pages = ids[title]
    left = m * 60
    while left > 0:
        dur = min(left, rng.randrange(45, 110))
        db.execute("INSERT OR IGNORE INTO page_stat_data (id_book, page, start_time, duration, total_pages) VALUES (?,?,?,?,?)",
                   (bid, page[title], t, dur, pages))
        page[title] += 1; t += dur; left -= dur
db.commit()
print("demo stats written:", sum(minutes), "minutes over", len(minutes), "days")
