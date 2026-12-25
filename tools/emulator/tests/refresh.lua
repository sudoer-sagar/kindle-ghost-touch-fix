-- What is sent to the panel with Performance mode off: every new view is one clean refresh of everything; small changes
-- in place are cleaned a moment later. (refresh-on.lua: with it on. performance.lua: the switch itself.)
local R = dofile(os.getenv("HUSH_TESTS_DIR") .. "/refresh-help.lua")
local T, UIManager, Event, api, K, S = R.T, R.UIManager, R.Event, R.api, R.K, R.S
local clear, n, all, flashes, oneClean, turn = R.clear, R.n, R.all, R.flashes, R.oneClean, R.turn

local steps = {
  { 4, function()
      T.eq(K().settings().performance, false, "Performance mode is off by default")
      T.eq(UIManager.FULL_REFRESH_COUNT, 0, "KOReader's own page count is not used"); clear(); T.H():go("more", T.top()) end },
  { 0.5, function() oneClean("another tab: one clean refresh of everything") end },
  { 2.5, function() T.eq(flashes(), 1, "... and nothing after it"); T.press("Reading settings") end },
  { 1.5, function() clear(); T.press("Page turn taps") end },
  { 1, function() T.check(n("clean") == 1 and n("settle") == 0, "a card opens: one clean refresh", all()); clear(); T.back() end },
  { 1, function() T.check(n("clean") == 1 and n("settle") == 0, "a card closes: one clean refresh", all()); clear(); T.press("Kindle & books") end },
  { 1, function() T.check(n("clean") == 1 and n("settle") == 0, "a tab on the page: one clean refresh", all()); clear(); T.top():refresh() end },
  { 0.4, function() T.top():refresh() end },
  { 0.4, function() T.top():refresh(); T.eq(flashes(), 0, "a page that changes by itself doesn't flash each time") end },
  { 2.5, function() T.eq(flashes(), 1, "... but once, when it is quiet") ; clear(); T.top():refresh() end },
  { 2.5, function() T.eq(flashes(), 0, "... and not again and again"); clear(); S().openBook(T.book(1), nil) end },
  { 4, function() T.check(n("opening") == 1 and n("clean") == 1 and n("settle") == 0, "opening a book: a small box, then one clean refresh", all()); T.rd().rolling:onGotoPage(12) end },
  { 2, function() clear(); turn() end },
  { 0.5, function() oneClean("a page turn: one clean refresh of the whole panel, strips included") end },
  { 2.5, function() T.eq(flashes(), 1, "... and nothing after it"); clear(); T.rd():handleEvent(Event:new("GotoViewRel", 1)) end },
  { 1, function() oneClean("a page turned by a key or by itself: the same"); clear() end },
}
for i = 1, 10 do steps[#steps + 1] = { 0.5, turn } end
for _, s in ipairs{
  { 1, function() T.check(n("clean") == 10 and flashes() == 10 and n("fast") == 0, "ten pages: ten clean refreshes", flashes(), n("fast")); clear(); T.tap(536, 760) end },
  { 1, function() T.eq(T.name(), "hush_reader_menu", "the menu is open"); T.check(n("clean") == 1 and n("settle") == 0, "the menu: one clean refresh", all()); clear(); T.press("Aa") end },
  { 1.5, function() T.eq(T.name(), "hush_text_panel", "from the menu to the text settings"); T.eq(flashes(), 1, "... in one clean refresh"); clear(); T.back() end },
  { 1, function() T.eq(flashes(), 1, "closing them: one clean refresh"); T.H():showLight() end },
  { 1.5, function() clear(); local w = T.top(); if w.update then w:update() end end },
  { 0.5, function() T.check(#R.log() >= 1 and flashes() == 0, "a step in a card stays gentle", all()); T.back() end },
  { 1, function() clear(); UIManager:setDirty(T.rd().dialog, "ui", require("ui/geometry"):new{ x = 100, y = 300, w = 200, h = 40 }) end },
  { 3, function() T.eq(flashes(), 0, "a marked word: no flash of its own"); clear(); turn() end },
  { 1, function() oneClean("... cleaned with the next page"); clear(); UIManager:show(require("ui/widget/notification"):new{ text = "Just a message", timeout = 1 }) end },
  { 0.5, function() T.check(#R.log() == 1 and flashes() == 0, "a message comes gently", all()) end },
  { 4, function() T.check(n("settle") == 1 and n("clean") == 0, "... and its traces are cleaned once, after it has gone", all()); clear(); api.sleep(); T.rd():handleEvent(Event:new("GotoViewRel", 1)) end },
  { 2, function() T.eq(n("settle") + n("clean"), 0, "asleep: nothing is refreshed behind the cover"); api.wake() end },
} do steps[#steps + 1] = s end
T.run(steps)
