-- The simple answer card (hushword.lua). Needs the shipped dictionaries in $KO_HOME/data/dict.
local T = HUSHTEST
local UIManager = require("ui/uimanager")
local Geom = require("ui/geometry")
local time = require("ui/time")
local function S() return require("hushscreens") end
local function K() return require("hushkit") end
local who
package.preload["hushwho"] = function()
    return { show = function(ui, word) who = { ui, word } end, wanted = function() return false end, cancel = function() end }
end
local function depth() return #UIManager._window_stack end
local base, closed
local function look(word, y)
    return function()
        T.rd().dictionary:onLookupWord(word, false, { Geom:new{ x = 300, y = y or 300, w = 120, h = 40 } }, T.rd().highlight,
            nil, function() closed = (closed or 0) + 1 end)
    end
end
local function card() local w = T.top(); return w and w.name == "hush_word" and w or nil end
local function show(name, expect)
    return function()
        local c = card()
        if not T.check(c, name .. ": the card is up", T.name()) then return end
        local a = c.answer
        T.log("answer", c.word, a and (a.base or "-"), a and a.senses[1].text or "none", a and a.senses[2] and a.senses[2].text or "", c.seen)
        if expect then T.check(expect(a, c), name .. ": what it says") end
        local r = c:region()
        T.check(r.h <= K().S(560), name .. ": height", r.h)
        T.audit(name); T.shot("w-" .. name)
    end
end
local function close() local c = card(); if c then c:close() end end
local function has(a, i, s) return a and a.senses[i] and a.senses[i].text:find(s, 1, true) ~= nil end
local t0
-- a one-page PDF with a line of words
local function pdf()
    local path = os.getenv("KO_HOME") .. "/books/zz-words.pdf"
    local stream = "BT /F1 36 Tf 60 700 Td (The figure loomed out of the harbour fog) Tj ET"
    local objs = { "<</Type/Catalog/Pages 2 0 R>>", "<</Type/Pages/Kids[3 0 R]/Count 1>>",
        "<</Type/Page/Parent 2 0 R/MediaBox[0 0 800 800]/Contents 4 0 R/Resources<</Font<</F1 5 0 R>>>>>>",
        "<</Length " .. #stream .. ">>stream\n" .. stream .. "\nendstream", "<</Type/Font/Subtype/Type1/BaseFont/Helvetica>>" }
    local out, at = "%PDF-1.4\n", {}
    for i, o in ipairs(objs) do at[i] = #out; out = out .. i .. " 0 obj" .. o .. "endobj\n" end
    local x = #out
    out = out .. "xref\n0 6\n0000000000 65535 f \n"
    for i = 1, 5 do out = out .. string.format("%010d 00000 n \n", at[i]) end
    out = out .. "trailer<</Size 6/Root 1 0 R>>\nstartxref\n" .. x .. "\n%%EOF\n"
    local f = io.open(path, "wb"); f:write(out); f:close()
    return path
end
T.run{
  { 2, function() S().openBook(T.book(1), nil) end },
  { 4, function() T.rd().rolling:onGotoPage(12); base = depth() end },
  -- the real way: a finger held on a word
  { 1, function()
      local d, api = T.rd().document, require("hush_touch")
      for y = 300, 600, 12 do for x = 150, 800, 25 do
          local w = not T.wx and d:getWordFromPosition(T.rd().view:screenToPageTransform({ x = x, y = y }), true)
          if w and w.word and #w.word > 5 and w.sbox then T.wx, T.wy = w.sbox.x + math.floor(w.sbox.w / 2), w.sbox.y + math.floor(w.sbox.h / 2) + api.top end
      end end
      T.down(T.wx, T.wy) end },
  { 0.25, function() end },
  { 0.6, function() T.up() end },
  { 1.2, show("held") },
  { 0.3, function() T.press("Close") end },
  { 0.8, function() T.eq(depth(), base, "Close: nothing left"); T.check(not T.rd().highlight.selected_text, "the mark is gone") end },
  { 0.3, look("loomed") },
  { 1, show("loomed", function(a) return a.base == "loom" and has(a, 1, "come into view") and has(a, 2, "appear very large") end) },
  { 0.3, function() T.tap(540, 1250) end }, -- outside (the card is at the bottom; top half is free)
  { 0.6, function() if card() then T.tap(540, 500) end end },
  { 0.5, function() T.eq(depth(), base, "a tap outside closes"); T.eq(closed, 1, "KOReader is told the look-up is over") end },
  { 0.3, look("loomed", 900) },
  { 1, show("seen-top", function(a, c) return c.seen and c.on_top and c:region().y + K().S(0) < 100 end) },
  { 0.3, function() T.H():onSuspend(); T.H():onResume() end },
  { 0.8, function() T.check(card(), "sleep and wake: the card is still there"); T.press("All dictionaries") end },
  { 1.5, function() T.eq(T.top().word, "loomed", "All dictionaries opens KOReader's window"); T.check(T.top().results and #T.top().results > 1, "with all results"); T.shot("w-all"); T.top():onClose() end },
  { 0.8, function() T.eq(depth(), base, "nothing left after the full window"); T.eq(closed, 2, "told once") end },
  { 0.3, look("gave") },
  { 1, show("gave", function(a) return a.base == "give" and a.senses[1].pos == "verb" end) },
  { 0.1, close },
  { 0.3, look("wrought") },
  { 1, show("wrought", function(a) return not a.base and a.senses[1].pos == "adjective" end) },
  { 0.1, close },
  { 0.3, look("rehearsed") },
  { 1, show("rehearsed", function(a) return a.base == "rehearse" and not has(a, 1, "Contrived") end) },
  { 0.1, close },
  { 0.3, function() G_reader_settings:makeTrue("night_mode"); UIManager:ToggleNightMode(true); look("set off")() end },
  { 1.2, show("night-phrase", function(a) return a and a.senses[1].pos == "verb" end) },
  { 0.1, function() close(); G_reader_settings:makeFalse("night_mode"); UIManager:ToggleNightMode(false) end },
  { 0.3, look("Marta") },
  { 1, show("name", function(a, c) return a == nil and c.on_who end) },
  { 0.3, function() T.press("Who is this?") end },
  { 0.8, function() T.check(who and who[2] == "Marta" and who[1] == T.rd(), "Who is this? gets ui and the word"); T.eq(depth(), base, "the card is gone") end },
  { 0.3, look("qzxvbnm") },
  { 1.2, show("nothing", function(a, c) return a == nil and not c.on_who end) },
  { 0.1, close },
  { 0.3, function() K().settings().simple_words = false; look("loomed")() end },
  { 1, function() T.check(not card() and T.top().results, "switched off: KOReader's window", T.name()); if T.top().onClose then T.top():onClose() end; K().settings().simple_words = true end },
  { 0.5, function() T.rd():onClose(); S().openBook(pdf(), nil) end },
  { 3, function() base = depth(); look("loomed")() end },
  { 1, show("pdf", function(a) return a.base == "loom" end) },
  { 0.3, function() T.press("Close") end },
  { 0.5, function() T.eq(depth(), base, "PDF: nothing left") end },
  { 0.3, look("running") },
  { 1, function()
      local c = card()
      if T.check(c, "a long entry: the card is up") then
          c:close()
          local d = T.rd().dictionary
          local res = d:startSdcv("run", d.enabled_dict_names, true)
          local W, at = require("hushword"), time.now()
          for _ = 1, 20 do W.answer("run", res) end
          T.log("ms per answer for 'run'", time.to_ms(time.now() - at) / 20)
      end end },
  { 1.5, function() T.H():showPage("ReadingSettings") end },
  { 1, function() T.check(T.findButton(T.top(), "Simple word answers"), "the switch is in Reading settings"); T.audit("settings"); T.shot("w-settings"); T.press("Simple word answers") end },
  { 1, function() T.eq(K().settings().simple_words, false, "the switch turns it off"); T.press("Simple word answers") end },
  { 1, function() T.eq(K().settings().simple_words, true, "and on again"); T.top():back() end },
}
