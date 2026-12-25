-- "Who is this?": the card, its buttons, nothing from this page or later, and the ways it must not break.
local T = HUSHTEST
local UIManager = require("ui/uimanager")
local Event = require("ui/event")
local function S() return require("hushscreens") end
local function W() return require("hushwho") end
local dir = (os.getenv("KO_HOME") or ".") .. "/who"
os.execute("python3 -I '" .. os.getenv("HUSH_TESTS_DIR") .. "/who-books.py' '" .. dir .. "'")
local function card() for _, w in ipairs(UIManager._window_stack) do if w.widget.name == "hush_who" then return w.widget end end end
local function names() local t = {}; for _, w in ipairs(UIManager._window_stack) do t[#t + 1] = w.widget.name or "?" end; return table.concat(t, ",") end
local function chapter(n) local ui = T.rd(); ui.toc:fillToc(); return ui.toc.toc[n].page end
local function clear() T.closeCards(); while #UIManager._window_stack > 1 do UIManager:close(T.top()) end end
local function sentences(hit) if not hit then return "" end; local a, b, c = W().sentence(hit); return a .. "[" .. b .. "]" .. c end
local from
T.run{
  { 2, function() S().openBook(dir .. "/who.epub", nil) end },
  { 5, function() clear(); T.check(T.rd(), "the book opens"); T.rd().rolling:onGotoPage(chapter(4)) end },
  { 1.5, function()
      T.eq(W().clean("\u{201C}Calloway\u{2019}s,"), "Calloway", "quotes, comma and 's are stripped")
      from = T.rd().document:getXPointer()
      T.rd().dictionary:onLookupWord("Calloway\u{2019}s", false) end },
  { 2, function() T.shot("who-dictionary"); T.check(T.findButton(T.top(), "Who is this?"), "the dictionary window has the button"); T.press("Who is this?") end },
  { 2.5, function() local c = card(); T.check(c, "the card opens", names())
      local r = c.result
      T.eq(r.count, 3, "three mentions before this page (not the Calloways, not chapter 4)")
      T.log("first", sentences(r.first)); T.log("last", sentences(r.last))
      T.eq(sentences(r.first), "Her sister met the new harbour master, Mrs. [Calloway], who wore a grey coat.", "first sentence, whole")
      T.check(sentences(r.last):find("Ask [Calloway", 1, true) and sentences(r.last):find("said Maren", 1, true), "last sentence")
      T.check(#T.rd().dictionary.ui.document.file > 0 and #UIManager._window_stack == 2, "dictionary window is gone", names())
      T.audit("who", 80); T.shot("who-card") end },
  { 0.5, function() T.press("Go there") end },
  { 1.5, function() T.check(not card(), "Go there closes the card"); T.eq(T.page(), T.rd().document:getPageFromXPointer(W().search(T.rd().document, "Calloway", from).first.start), "it is at the first mention")
      T.eq(#T.rd().link.location_stack, 1, "there is a way back"); T.rd().link:onGoBackLink() end },
  { 1.5, function() T.eq(T.page(), chapter(4), "and back"); W().show(T.rd(), "Mrs Calloway") end },
  { 2.5, function() local c = card(); T.check(c, "two words: card"); T.audit("who-two", 80); T.shot("who-two"); T.press("Only \u{201C}Calloway\u{201D}") end },
  { 2.5, function() local c = card(); T.check(c and c.word == "Calloway" and c.result.count == 3, "surname button searches the surname"); T.press("Close") end },
  { 0.8, function() T.check(not card() and #UIManager._window_stack == 1, "Close leaves nothing", names()); W().show(T.rd(), "Lantern") end },
  { 2.5, function() T.eq(card() and card().result.count, 0, "a name that comes later is not given away"); T.audit("who-none", 80); T.shot("who-none"); T.tap(536, 240) end },
  { 0.8, function() T.check(not card(), "a tap outside closes")
      UIManager:broadcastEvent(Event:new("ToggleNightMode")); W().show(T.rd(), "Maren") end },
  { 2.5, function() T.eq(card() and card().result.count, 1, "once"); T.check(card() and not card().result.last, "one mention, shown once")
      T.audit("who-night", 80); T.shot("who-night"); T.press("Close"); UIManager:broadcastEvent(Event:new("ToggleNightMode")) end },
  -- asleep in the middle of a search
  { 1, function() W().show(T.rd(), "gulls"); T.check(W().searching, "searching"); T.H():onSuspend(); T.H():onResume() end },
  { 1.5, function() T.check(not W().searching and not card() and #UIManager._window_stack == 1, "sleep stops the search", names()); W().show(T.rd(), "gulls") end },
  { 0.05, function() end },
  { 2.5, function() T.check(card() and card().result.count > 5, "it can be asked again"); T.press("Close") end },
  { 0.8, function() local ui = T.rd()
      T.eq(W().clean("Mrs. Calloway."), "Mrs. Calloway", "Mrs. keeps its full stop before a name")
      local a, b, c = W().sentence{ prev_text = string.rep("word ", 60), matched_text = "Ann", next_text = string.rep(" word", 60) }
      T.check(#a < 130 and #c < 130 and a:find("^\u{2026}word") and c:find("word\u{2026}$"), "a very long sentence is cut at words")
      ui.rolling:onGotoPage(chapter(3))
      local here = ui.document:getXPointer()
      local r = W().search(ui.document, "gulls", here)
      local _, mid, tail = W().sentence(r.last)
      local upto = ui.document:getTextFromXPointers(r.last.start, here):gsub("%s+", " ")
      T.check(upto:find((mid .. tail):gsub("\u{2026}$", ""), 1, true), "the sentence stops where this page starts", mid .. tail)
      W().show(ui, "Mrs. Calloway") end },
  { 2.5, function() T.eq(card() and card().result.count, 1, "Mrs. Calloway is found"); T.shot("who-mrs"); T.press("Close") end },
  -- no contents
  { 0.8, function() T.rd():handleEvent(Event:new("Home")) end },
  { 2, function() clear(); S().openBook(dir .. "/plain.epub", nil) end },
  { 4, function() clear(); T.rd().rolling:onGotoPage(T.rd().document:getPageCount()) end },
  { 1, function() W().show(T.rd(), "Calloway") end },
  { 2.5, function() T.check(card() and card().result.count >= 3, "no contents: card"); T.audit("who-plain", 80); T.shot("who-plain"); T.press("Close") end },
  { 0.8, function() T.rd():handleEvent(Event:new("Home")) end },
  { 2, function() clear(); S().openBook(dir .. "/who.pdf", nil) end },
  { 3, function() clear(); local ui = T.rd(); T.check(ui and ui.paging, "a PDF opens")
      T.check(not W().wanted(ui, { word = "Calloway" }), "PDF: no button in the dictionary window")
      T.check(W().show(ui, "Calloway") == false and not card(), "PDF: no card") end },
}
