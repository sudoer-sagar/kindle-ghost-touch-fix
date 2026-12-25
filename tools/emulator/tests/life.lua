-- Everyday reading with the page information hidden: what the book menu, Navigate and hands-free pages say then.
local T = HUSHTEST
local UIManager = require("ui/uimanager")
local function K() return require("hushkit") end
local strip = {}
local api = require("hush_touch")
local paint = api.paintStrip
api.paintStrip = function(which, left, center, right) strip[which] = { left, center, right }; return paint(which, left, center, right) end
-- the first text on the top card that contains `pattern`
local function says(pattern)
    local seen, found = {}
    local function walk(w, depth)
        if found or type(w) ~= "table" or depth > 60 or seen[w] then return end
        seen[w] = true
        if type(w.text) == "string" and w.text:match(pattern) then found = w.text; return end
        for _, c in ipairs(w) do walk(c, depth + 1) end
        if w.frame then walk(w.frame, depth + 1) end
    end
    walk(T.top(), 0)
    return found
end
local function menu() T.closeCards(); T.tap(536, 760) end
local function back() local b = T.findButton(T.top(), "\u{21A9} Back"); return b and b.enabled ~= false end
T.run{
  { 2, function() K().settings().strips = "off"; require("hushscreens").openBook(T.book(3)) end },
  { 5, function() T.check(T.rd() and T.rd().document, "the book opens"); T.rd().rolling:onGotoPage(30); T.rd().statistics.avg_time = 40; T.H()._since_jump = 1000 end },
  { 1, function() menu() end },
  { 1, function()
      T.eq(T.name(), "hush_reader_menu", "the book menu"); T.audit("book menu, nothing shown on the page"); T.shot("life-menu-off")
      T.check(says("left in chapter"), "it says how long the chapter takes", says("left in chapter")); T.check(says("left in book"), "and the book")
      K().settings().strip_left = "pages"; menu() end },
  { 1, function() menu() end },
  { 1, function() T.check((says("left in chapter") or ""):match("^%d+ page"), "in pages, if that is what the reader chose", says("left in chapter")); K().settings().strip_left = nil
      K().settings().strips = "minimal"; T.closeCards() end },
  { 0.5, function() menu() end },
  { 1, function() T.check(says("left in chapter"), "also with just the page number"); K().settings().strips = "full"; T.closeCards() end },
  { 0.5, function() menu() end },
  { 1, function() T.check(says("left in book") and not says("left in chapter"), "not twice when the strip below says it"); K().settings().strips = "off"; T.closeCards(); T.H():showNavPanel() end },
  { 1, function() T.check(says("Back$") and not back(), "Navigate: nowhere to go back to"); T.closeCards()
      T.rd().link:addCurrentLocationToStack(); T.rd().rolling:onGotoPage(90) end }, -- (as Contents does)
  { 1, function() T.H():showNavPanel() end },
  { 1, function() T.audit("navigate after a jump"); T.shot("life-navigate"); T.check(back(), "after a jump through Contents it can go back"); T.press("\u{21A9} Back") end },
  { 1, function() T.eq(T.page(), 30, "back where the reader was"); T.eq(T.name(), "hush_nav_panel", "the panel stays"); T.press("Back to page 90") end },
  { 1, function() T.eq(T.page(), 90, "and forth again"); T.press("Done") end },
  { 0.6, function() T.rd().rolling:onGotoPage(31); T.H():handsFree() end },
  { 0.8, function() T.check((strip.bottom[1] or ""):match("Hands%-free"), "hands-free: the strip says so", strip.bottom[1]); T.check(not strip.bottom[3], "and nothing about the page"); T.shot("life-handsfree"); T.tap(100, 700) end },
  { 0.8, function() T.press("Stop") end },
  { 0.8, function() T.check(not strip.bottom[1] and not strip.bottom[3], "afterwards the strip is empty again"); T.shot("life-after"); T.rd():handleEvent(require("ui/event"):new("Home")) end },
  { 4, function()
      -- a book that is not in the index yet, but has been opened before: its series comes from its own settings
      local dir = os.getenv("KO_HOME") .. "/books"
      local path = dir .. "/zz-new.epub"
      require("ffi/util").copyFile(T.book(1), path)
      local ds = require("docsettings"):open(path)
      ds:saveSetting("doc_props", { title = "Second", authors = "Somebody", series = "Cycle", series_index = 2 }); ds:flush()
      local b = K().book(path)
      T.eq(b.series, "Cycle", "series of a book not indexed yet"); T.eq(b.series_index, 2, "and its number")
      os.remove(path); os.execute("rm -rf '" .. dir .. "/zz-new.sdr'")
  end },
}
