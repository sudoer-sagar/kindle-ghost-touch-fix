-- Sorting a messy library (accents, numbers, no author), thumbnails without a picture, and a broken PDF.
-- BEFORE: B="$HOMED/books"; rm -rf "$B"; mkdir -p "$B"
-- BEFORE: for n in "Émile and the Detectives - Érich Kästner" "Zebra Crossing - Zed Young" "apple orchard - ada Linden" "Éclair - Ada Linden" "Chapter 10 Book - Bo Ruiz" "Chapter 2 Book - Bo Ruiz" "Chapter 1 Book - Bo Ruiz" "The Bell - Cy Moss" "A Cat - Cy Moss" "An Owl - Cy Moss" "Ångström - Åsa Öberg" "Nameless 1" "Aardvark alone" "Zulu alone"; do echo "Once upon a time." > "$B/$n.txt"; done
-- BEFORE: for i in $(seq 11 33); do echo "Once." > "$B/Filler $i - Mid Writer.txt"; done
-- BEFORE: P='1 0 obj<</Type/Catalog/Pages 2 0 R>>endobj\n2 0 obj<</Type/Pages/Kids[3 0 R]/Count 1>>endobj\n3 0 obj<</Type/Page/Parent 2 0 R/MediaBox[0 0 200 300]>>endobj\ntrailer<</Root 1 0 R>>\n%%%%EOF\n'; printf "%%PDF-1.4\n$P" > "$B/Good Paper - Pia Dunn.pdf"; { printf '%500s\n' x; printf "%%PDF-1.4\n$P"; } > "$B/Late Header - Pia Dunn.pdf"; head -c 3000 /dev/zero > "$B/Broken Scan - Pia Dunn.pdf"
local T = HUSHTEST
local UIManager = require("ui/uimanager")
local Event = require("ui/event")
local function K() return require("hushkit") end
local function S() return require("hushscreens") end
local dir = os.getenv("KO_HOME") .. "/books/"
local function titles(how)
    local out = {}
    for i, b in ipairs(K().sortBooks(K().allBooks(), how)) do out[i] = b.title end
    return out
end
local function before(list, a, b, what)
    local ia, ib
    for i, t in ipairs(list) do if t:sub(1, #a) == a then ia = i end; if t:sub(1, #b) == b then ib = i end end -- (a text file may keep " - Author" in its title)
    T.check(ia and ib and ia < ib, what, tostring(ia), tostring(ib))
end
local function texts(w, out, seen)
    if type(w) ~= "table" or seen[w] then return out end
    seen[w] = true
    if type(w.text) == "string" then out[#out + 1] = w.text end
    for _, c in ipairs(w) do texts(c, out, seen) end
    return out
end
-- 300 made-up books: how long one sort takes. New names every round, so the first sort pays for its keys.
local function timing()
    local sum = { 0, 0, 0, 0, 0 }
    local function ms(f) collectgarbage(); local t = os.clock(); f(); return (os.clock() - t) * 1000 end
    for round = 1, 20 do
        local list = {}
        for i = 1, 300 do
            local j = (i * 137) % 300
            local n = j .. " " .. round
            list[i] = { path = "/x/" .. j, title = (j % 4 == 0 and "\u{C9}t\u{E9} " or "The Long Road ") .. n, author = j % 9 == 0 and "" or ("Writer \u{D6} " .. (j % 80) .. " " .. round), size = 1, mtime = 1 }
        end
        local function sorted(how) local c = {}; for i = 1, #list do c[i] = list[i] end; return ms(function() K().sortBooks(c, how) end) end
        local r = { sorted("title"), sorted("title"), sorted("author"), sorted("author"), ms(function() K().groupBooks(list, "author") end) }
        for i = 1, 5 do sum[i] = sum[i] + r[i] / 20 end
    end
    T.log(string.format("300 books ms (mean of 20): title first %.1f, again %.1f; author first %.1f, again %.1f; authors page %.1f", unpack(sum)))
end
T.run{
  { 4, function()
      timing()
      local t = titles("title")
      T.check(#t >= 40, "the made-up books are listed", #t)
      before(t, "\u{C9}mile and the Detectives", "Zebra Crossing", "accented E is not after Z")
      before(t, "\u{C5}ngstr\u{F6}m", "apple orchard", "accent and capitals ignored")
      before(t, "Chapter 2 Book", "Chapter 10 Book", "2 before 10")
      before(t, "Good Paper", "The Bell", "a leading The stays as before (under T)")
      local a = titles("author")
      before(a, "\u{C9}mile and the Detectives", "Zebra Crossing", "accented author is not after Z")
      before(a, "Zebra Crossing", "Aardvark alone", "books without an author come last")
      before(a, "Aardvark alone", "Zulu alone", "and among themselves by title")
      local g = K().groupBooks(K().allBooks(), "author")
      T.eq(g[#g].name, "Unknown author", "Authors page: unknown last")
      T.eq(g[1].name:lower(), "ada linden", "Authors page starts with ada Linden")
      local c = K().cover({ path = "/x/q", title = "\u{201C}\u{E9}clair\u{201D}", author = "A", cover_state = "none" }, 80, 120)
      local found = table.concat(texts(c, {}, {}), "|")
      T.check(found == "\u{E9}" or found == "\u{C9}", "a thumbnail shows one letter, no dots", found)
  end },
  T.go(function() T.H():go("library", T.top()) end),
  T.go(function() local l = T.top(); l.view = "list"; l.sort = "title"; l:reload(true, true) end), T.show("thumbs-light"),
  T.go(function() UIManager:broadcastEvent(Event:new("ToggleNightMode")) end), { 1, function() T.shot("thumbs-dark") end },
  T.go(function() S().openBook(dir .. "Broken Scan - Pia Dunn.pdf", T.top()) end),
  { 1, function() T.eq(T.name(), "hush_confirm", "a broken PDF is called damaged"); T.shot("broken-pdf") end },
  T.go(function() T.press("OK") end),
  { 1, function() T.eq(T.name(), "hush_library", "the reader stays in the Library"); S().openBook(dir .. "Late Header - Pia Dunn.pdf", T.top()) end },
  { 3, function() T.check(T.rd() ~= nil, "a PDF with its header after 500 bytes opens"); T.rd():onHome() end },
  { 3, function() S().openBook(dir .. "Good Paper - Pia Dunn.pdf", T.top()) end },
  { 3, function() T.check(T.rd() ~= nil, "a good PDF opens") end },
}
