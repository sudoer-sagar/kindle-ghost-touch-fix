-- The word card's answers: contractions held on a real page, small words, plurals, accents, odd forms, "All dictionaries".
-- BEFORE: python3 "$HERE/tests/wordcard-book.py" "$HOMED/books/zz-wordcard.epub"
local T = HUSHTEST
local UIManager = require("ui/uimanager")
local Geom = require("ui/geometry")
local function K() return require("hushkit") end
local function card() local w = T.top(); return w and w.name == "hush_word" and w or nil end
local function close() local c = card(); if c then c:close() end end
local passed, spots = 0, {}
-- where each word of the text engine is (before any joining), by paragraph order
local function scan()
    local d, view = T.rd().document, T.rd().view
    local seen = {}
    for y = 20, view.dimen.h - 100, 14 do for x = 20, view.dimen.w - 10, 9 do
        local p = view:screenToPageTransform({ x = x, y = y })
        local r = p and d._document:getTextFromPositions(p.x, p.y, p.x, p.y, false, false)
        if r and r.text and r.text ~= "" and not seen[r.pos0] then
            seen[r.pos0] = true
            local b = d:getScreenBoxesFromPositions(r.pos0, r.pos1, true)[1]
            if b then spots[#spots + 1] = { text = r.text, x = b.x + math.floor(b.w / 2), y = b.y + math.floor(b.h / 2) } end
        end
    end end
    d:clearSelection()
    local list = {}
    for _, s in ipairs(spots) do list[#list + 1] = s.text end
    T.log("engine words:", table.concat(list, "|"))
end
local function spot(raw, nth)
    for _, s in ipairs(spots) do
        if s.text == raw then nth = (nth or 1) - 1; if nth == 0 then return s end end
    end
end
local function said(c)
    local t = {}
    for _, s in ipairs(c.answer and c.answer.senses or {}) do t[#t + 1] = (s.pos and s.pos .. ": " or "") .. s.text end
    return t
end
-- expect: beginnings of the first and second line ("" = no answer at all, false = not asked)
local function verify(label, word, first, second)
    local c = card()
    if not T.check(c, label .. ": the card is up", T.name()) then return end
    local t = said(c)
    local ok = T.eq(c.word:gsub("\u{2019}", "'"), word, label .. ": the word")
    local function starts(s, b) return s ~= nil and s:sub(1, #b) == b end
    if first == "" then ok = T.check(not c.answer, label .. ": no answer", t[1]) and ok
    elseif first then ok = T.check(starts(t[1], first), label .. ": says", t[1]) and ok end
    if second then ok = T.check(starts(t[2], second), label .. ": second line", t[2]) and ok end
    for _, line in ipairs(t) do T.check(not line:find("\u{2026}$"), label .. ": not cut") end
    T.check(c:region().h <= K().S(620), label .. ": height", c:region().h)
    if ok then passed = passed + 1 end
    T.log("card", label, c.word, t[1] or "-", t[2] or "")
end
local steps = {
    { 2, function() require("hushscreens").openBook(os.getenv("KO_HOME") .. "/books/zz-wordcard.epub", nil) end },
    { 4, scan },
}
local function add(delay, fn) steps[#steps + 1] = { delay, fn } end
-- as soon as the card (or the window) asked for is there, at the latest after 10 s
local function when(ready, fn)
    local tries, me = 0, nil
    me = { 0.1, function()
        tries = tries + 1
        if tries < 100 and not ready() then
            for i, s in ipairs(steps) do if s == me then table.insert(steps, i + 1, me) return end end
        end
        fn()
    end }
    steps[#steps + 1] = me
end
local function up() return card() ~= nil end
local function hold(raw, word, first, nth, second)
    add(0.1, function()
        close()
        local s = spot(raw, nth)
        if not T.check(s, "on the page: " .. raw) then return end
        T.rd().highlight:onHold(nil, { pos = Geom:new{ x = s.x, y = s.y, w = 0, h = 0 } })
        T.rd().highlight:onHoldRelease()
    end)
    when(up, function() verify("held " .. raw, word, first, second) end)
end
local function look(word, first, second)
    add(0.1, function()
        close()
        T.rd().dictionary:onLookupWord(word, false, { Geom:new{ x = 300, y = 300, w = 120, h = 40 } }, T.rd().highlight)
    end)
    when(up, function() verify(word, (word:gsub("\u{2019}", "'"):gsub("^'", "")), first, second) end)
end
local function short(long) return "Short for \u{201C}" .. long .. "\u{201D}" end
local function old(long) return "Old or spoken short form of \u{201C}" .. long .. "\u{201D}" end
hold("wouldn", "wouldn't", short("would not"))
hold("t", "wouldn't", short("would not"))
hold("didn", "didn't", short("did not"))
hold("isn", "isn't", short("is not"))
hold("doesn", "doesn't", short("does not"))
hold("couldn", "couldn't", short("could not"))
hold("weren", "weren't", short("were not"))
hold("can", "can't", short("cannot"))
hold("won", "won't", short("will not"))
hold("shan", "shan't", short("shall not"))
hold("ll", "We'll", short("we will"))
hold("re", "you're", short("you are"))
hold("ve", "they've", short("they have"))
hold("d", "she'd", short("she had"))
hold("m", "I'm", short("I am"))
hold("don", "don", false) -- the professor, not "don't"
hold("haven", "haven", "noun: ")
hold("can", "can", false, 2)
hold("won", "won", false, 2)
hold("o", "o'er", old("over"))
hold("ne", "ne'er", old("never"))
hold("clock", "o'clock", "\u{201C}Of the clock")
hold("ma", "ma'am", "\u{201C}Madam")
hold("Twas", "Twas", old("it was"))
hold("Rose", "Rose", "adjective: having a dusty") -- in a sentence: not "rise"
hold("Rose", "Rose", "rise: ", 2) -- beginning a sentence, as before
add(0.1, close)
-- a finger, and a finger that slips within the word (KOReader then selects anew)
for _, slip in ipairs({ false, true }) do
    add(0.3, function() close(); local s, api = spot("wouldn"), require("hush_touch"); T.wx, T.wy = s.x, s.y + api.top; T.down(T.wx, T.wy) end)
    add(0.9, function() if slip then T.move(T.wx + 30, T.wy) end end)
    add(0.4, function() T.up() end)
    when(up, function()
        if not slip then verify("finger", "wouldn't", short("would not")) return end
        local sel = T.rd().highlight.selected_text
        T.eq(sel and sel.text, "wouldn\u{2019}t", "slipping finger: the whole word stays selected")
        T.shot("wc-slip"); T.rd().highlight:clear(); T.closeCards()
    end)
end
look("a", "Goes before one thing")
look("an", "Used for")
look("I", "The speaker")
look("am", "A form of")
look("is", "A form of")
look("are", "A form of")
look("was", "The past of")
look("were", "The past of")
look("be", "To exist")
look("as", "While or when")
look("or", "Joins choices")
look("The", "Goes before a particular")
look("cannot", "The same as")
look("\u{2019}tis", old("it is"))
look("em", old("them"))
look("WOULDN\u{2019}T", short("would not"))
look("ain't", "Spoken short form")
look("criteria", "noun: ")
look("phenomena", "noun: ")
look("cacti", "noun: ")
look("na\u{00EF}ve", "adjective: ")
look("r\u{00F4}le", "noun: ")
look("fa\u{00E7}ade", "noun: ")
look("r\u{00E9}sum\u{00E9}", "noun: ")
look("caf\u{00E9}", "noun: ")
look("hooks", "noun: large strong hand", "hook: ")
look("stopped", "stop: ", "adjective: brought to a halt")
look("physics", "noun: the science of matter")
add(0.1, function() T.check(#said(card()) < 2 or not said(card())[2]:find("^physic:"), "physics: no line about physic") end)
for _, w in ipairs({ "species", "means", "pants", "news", "evening", "wicked", "spectacles", "glasses", "stocking", "shilling" }) do
    look(w, false)
    add(0.1, function()
        for _, line in ipairs(card() and said(card()) or {}) do
            T.check(not line:find("^" .. w:sub(1, 3) .. "%a*:  ") and not line:find("^specie:") and not line:find("^new:") and not line:find("^mean:")
                and not line:find("^pant:") and not line:find("^glass:") and not line:find("^spectacle:"), w .. ": no misleading line", line)
        end
    end)
end
look("loomed", "verb: come into view")
look("gave", "verb: ")
look("Nell", "")
add(0.1, function() T.shot("wc-nell") end)
-- nothing found: "All dictionaries" runs the full search, and the word is counted once
local counted, fuzzy = 0, {}
add(0.1, function()
    close()
    local v = T.rd().vocabbuilder
    local orig = v.onWordLookedUp
    v.onWordLookedUp = function(...) counted = counted + 1; return orig(...) end
    local d = T.rd().dictionary
    local raw = d.rawSdcv
    d.rawSdcv = function(self, words, names, fz, msg) fuzzy[#fuzzy + 1] = fz and true or false; return raw(self, words, names, fz, msg) end
    T.rd().dictionary:onLookupWord("harbourz", false, { Geom:new{ x = 300, y = 300, w = 120, h = 40 } }, T.rd().highlight)
end)
when(up, function() verify("harbourz", "harbourz", ""); T.eq(counted, 1, "counted once"); T.check(#fuzzy == 1 and fuzzy[1] == false, "one exact search, no slow one", #fuzzy); T.press("All dictionaries") end)
when(function() local w = T.top(); return w and w.results and w.name ~= "hush_word" end, function()
    local w = T.top()
    T.check(w and w.results and not w.results[1].no_result and w.name ~= "hush_word", "All dictionaries: the full search", T.name())
    T.eq(counted, 1, "still counted once")
    T.check(rawget(T.rd(), "handleEvent") == nil and not T.rd().dictionary.disable_lookup_history, "nothing left changed")
    T.shot("wc-all"); if w.onClose then w:onClose() end
end)
add(0.5, function() T.check(not card() and not T.top().results, "closed", T.name()); T.log("cards as expected:", passed) end)
T.run(steps)
