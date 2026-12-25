-- "See pages" in Navigate, and "Next chapter: ..." in the bottom strip and the menu inside a book.
local T = HUSHTEST
local UIManager = require("ui/uimanager")
local Event = require("ui/event")
local function S() return require("hushscreens") end
local strip = {}
local function watchStrips()
    local api = require("hush_touch")
    local paint = api.paintStrip
    api.paintStrip = function(which, l, c, r) if which == "bottom" then strip.left = l end; return paint(which, l, c, r) end
end
local function stack() return #T.rd().link.location_stack end
local function tile(i) local d = T.top().grid[i].dimen; T.stap(d.x + d.w / 2, d.y + d.h / 2) end
local function cards() local n = 0; for _, w in ipairs(UIManager._window_stack) do if (w.widget.name or ""):match("^hush_") then n = n + 1 end end; return n end
local function loaded() local w = T.top(); local n = 0; for i = 1, 4 do if w.grid[i][1][1] and w.grid[i][1][1].is_page_thumbnail then n = n + 1 end end; return n end
local function line() -- the grey line in the menu
    local found
    local function walk(w, d) if type(w) ~= "table" or d > 30 then return end
        if type(w.text) == "string" and (w.text:match("^Next: ") or w.text == "Next chapter") then found = w.text end
        for _, c in ipairs(w) do walk(c, d + 1) end end
    walk(T.top(), 0)
    return found
end
local nc, from
local function pdf()
    local path = (os.getenv("KO_HOME") or ".") .. "/seepages-test.pdf"
    local n, kids, objs = 9, {}, {}
    for i = 1, n do
        kids[#kids + 1] = (2 + 2 * i) .. " 0 R"
        local text = "BT /F1 60 Tf 100 600 Td (Page " .. i .. ") Tj ET"
        objs[#objs + 1] = string.format("%d 0 obj<</Type/Page/Parent 2 0 R/MediaBox[0 0 600 800]/Resources<</Font<</F1 3 0 R>>>>/Contents %d 0 R>>endobj", 2 + 2 * i, 3 + 2 * i)
        objs[#objs + 1] = string.format("%d 0 obj<</Length %d>>stream\n%s\nendstream endobj", 3 + 2 * i, #text, text)
    end
    local f = io.open(path, "w")
    f:write("%PDF-1.4\n1 0 obj<</Type/Catalog/Pages 2 0 R>>endobj\n2 0 obj<</Type/Pages/Count ", n, "/Kids[", table.concat(kids, " "),
        "]>>endobj\n3 0 obj<</Type/Font/Subtype/Type1/BaseFont/Helvetica>>endobj\n", table.concat(objs, "\n"), "\ntrailer<</Root 1 0 R>>\n%%EOF\n")
    f:close()
    return path
end
T.run{
  { 2, function() S().openBook(T.book(3), nil) end },
  { 3, function() watchStrips(); T.rd().rolling:onGotoPage(30) end },
  { 0.8, function() nc = T.rd().toc:getNextChapter(30); T.log("next chapter at", nc); T.rd().rolling:onGotoPage(nc - 3) end },
  { 0.6, function() T.check(not (strip.left or ""):match("^Next chapter"), "3 pages before the end: the usual text", strip.left); T.rd().rolling:onGotoPage(nc - 2) end },
  { 0.6, function() T.check((strip.left or ""):match("^Next chapter: "), "second to last page: next chapter", strip.left); T.rd().rolling:onGotoPage(nc - 1) end },
  { 0.8, function() T.check((strip.left or ""):match("^Next chapter: "), "last page: next chapter", strip.left); T.shot("s-strip"); T.tap(536, 760) end },
  { 0.8, function() T.check(line(), "the menu has the grey line", line()); T.audit("menu"); T.shot("s-menu"); T.closeCards()
      local ticks = T.rd().toc:getTocTicksFlattened(true); T.rd().rolling:onGotoPage(ticks[#ticks]) end },
  { 0.6, function() T.H():showReaderMenu() end },
  { 0.6, function() T.check(not line(), "last chapter: no line"); T.closeCards(); T.rd().rolling:onGotoPage(30) end },
  { 0.6, function() T.H():showNavPanel() end },
  { 0.8, function() T.audit("navigate"); T.shot("s-navigate"); T.press("See pages") end },
  { 2.8, function() T.eq(T.name(), "hush_pages", "See pages opens"); T.eq(cards(), 1, "Navigate closed"); T.eq(loaded(), 4, "four pages drawn")
      T.audit("pages", 88); T.shot("s-pages")
      local api = require("hush_touch"); local b = T.findButton(T.top(), "Close")
      T.check(b.dimen.y + api.top >= 190, "buttons below y=190", b.dimen.y + api.top)
      local first = T.top().grid[1].page_idx; T.press("Later \u{203A}"); T.eq(T.top().grid[1].page_idx, first + 4, "Later moves four pages") end },
  { 0.8, function() local first = T.top().grid[1].page_idx; T.press("\u{2039} Earlier"); T.eq(T.top().grid[1].page_idx, first - 4, "Earlier moves back") end },
  { 0.8, function() local d = T.top().grid[1].dimen; local marks = #T.rd().annotation.annotations
      T.down(d.x + d.w / 2, d.y + d.h / 2 + 168)
      UIManager:scheduleIn(0.8, function() T.up(); T.eq(#T.rd().annotation.annotations, marks, "holding a page sets no bookmark") end) end },
  { 1.3, function() T.H():onSuspend(); T.H():onResume(); T.eq(T.name(), "hush_pages", "still there after sleep"); T.press("Close") end },
  { 0.8, function() T.eq(T.name(), "ReaderUI", "Close leaves nothing behind"); T.eq(T.page(), 30, "same page"); T.eq(stack(), 0, "nothing to go back to") end },
  { 0.3, function() T.H():showNavPanel() end },
  { 0.5, function() T.press("See pages") end },
  { 2, function() tile(2) end }, -- the page one is on
  { 0.6, function() T.eq(T.name(), "ReaderUI", "tap on the current page closes"); T.eq(stack(), 0, "and adds no way back")
      T.H():showNavPanel() end },
  { 0.5, function() T.press("See pages") end },
  { 2, function() from = T.page(); tile(4) end },
  { 1, function() T.eq(T.name(), "ReaderUI", "tap on a page closes the view"); T.eq(T.page(), from + 2, "and goes there"); T.H():showNavPanel() end },
  { 0.8, function() T.shot("s-navigate-back"); T.audit("navigate-back"); T.press("Back to page " .. from) end },
  { 1, function() T.eq(T.page(), from, "Back to page N returns"); T.eq(stack(), 0, "way back used up"); T.closeCards()
      UIManager:broadcastEvent(Event:new("ToggleNightMode")); T.H():showNavPanel() end },
  { 0.5, function() T.press("See pages") end },
  { 2.5, function() T.shot("s-pages-night"); T.press("Close"); UIManager:broadcastEvent(Event:new("ToggleNightMode")) end },
  { 0.5, function() local toc = T.rd().toc; toc:resetToc(); toc.fillToc = function(t) t.toc = {} end
      T.rd().rolling:onGotoPage(31); T.H():showReaderMenu() end },
  { 0.8, function() T.check(not line(), "no contents: no line"); T.check(not (strip.left or ""):match("^Next chapter"), "no contents: strip as usual", strip.left)
      T.closeCards(); T.H():showNavPanel() end },
  { 0.5, function() T.press("See pages") end },
  { 2, function() T.eq(T.name(), "hush_pages", "no contents: pages still open"); T.audit("pages-notoc", 88); T.press("Close"); T.rd():handleEvent(Event:new("Home")) end },
  { 2, function() S().openBook(pdf(), nil) end },
  { 3, function() T.check(T.rd() and T.rd().paging, "PDF opens"); T.closeCards(); T.H():showNavPanel() end },
  -- (the button itself: after so many taps on one spot the touch filter takes this one for a ghost)
  { 0.5, function() T.findButton(T.top(), "See pages").callback() end },
  { 2.5, function() T.eq(T.name(), "hush_pages", "PDF: pages open"); T.audit("pages-pdf", 88); T.shot("s-pages-pdf"); tile(3) end },
  { 1, function() T.eq(T.rd().paging.current_page, 2, "PDF: tap goes there"); T.eq(cards(), 0, "nothing left on top") end },
}
