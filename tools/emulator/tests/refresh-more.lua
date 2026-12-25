-- More of what goes to the panel with Performance mode off: a held word, "See pages", messages, dark mode. And with it on:
-- dark mode is as fast as light, "See pages" closes without a flash.
local R = dofile(os.getenv("HUSH_TESTS_DIR") .. "/refresh-help.lua")
local T, UIManager, Event, api, K, S = R.T, R.UIManager, R.Event, R.api, R.K, R.S
local clear, n, all, flashes, oneClean, turn = R.clear, R.n, R.all, R.flashes, R.oneClean, R.turn
local InfoMessage = require("ui/widget/infomessage")
local info
local function hold(x, y) -- a finger that rests on the page, as the reader sees it
    local hl, Geom, time = T.rd().highlight, require("ui/geometry"), require("ui/time")
    hl:onHold(nil, { ges = "hold", pos = Geom:new{ x = x, y = y, w = 0, h = 0 }, time = time.now() })
    hl:onHoldRelease(nil, { ges = "hold_release", pos = Geom:new{ x = x, y = y, w = 0, h = 0 }, time = time.now() })
end
local function say(text) info = InfoMessage:new{ text = text }; UIManager:show(info) end
T.run{
  { 4, function() S().openBook(T.book(1), nil) end },
  { 4, function() T.rd().rolling:onGotoPage(12) end },
  -- a word
  { 2.5, function() clear(); hold(400, 500) end },
  { 1.5, function() T.eq(T.name(), "hush_word", "a held word: its card"); T.check(n("clean") == 1, "... in one clean refresh", all()) end },
  { 3, function() T.eq(flashes(), 1, "... and nothing after it"); clear(); T.press("Close") end },
  { 3, function() T.eq(T.name(), "ReaderUI", "closed"); T.check(flashes() == 1, "card and mark go in one clean refresh", all())
      T.check(not T.rd().highlight.hold_pos and not T.rd().highlight.selected_text, "the word is not marked any more") end },
  -- See pages
  { 0.5, function() clear(); require("hushpages").open(T.rd(), T.H()) end },
  { 6, function() T.eq(T.name(), "hush_pages", "See pages"); T.check(n("clean") == 1 and n("settle") == 0, "one clean refresh, none when the little pages have come", all()); clear(); T.top():onClose() end },
  { 3, function() oneClean("closing them: one clean refresh") end },
  -- messages
  { 0.5, function() clear(); say("Just a moment") end },
  { 0.8, function() T.check(flashes() == 0 and #R.log() == 1, "a message comes gently", all()); UIManager:close(info) end },
  { 0.8, function() T.check(n("clean") == 1, "closing it: one clean refresh", all()) end },
  { 2.5, function() T.eq(flashes(), 1, "... and nothing after it"); clear(); say("10 %") end },
  { 0.3, function() UIManager:close(info); say("20 %") end },
  { 0.3, function() UIManager:close(info); say("30 %") end },
  { 0.3, function() UIManager:close(info); say("40 %") end },
  { 0.3, function() T.eq(flashes(), 0, "a message that changes does not flash each time"); UIManager:close(info) end },
  { 3, function() T.eq(flashes(), 1, "... but once when it has gone") end },
  -- dark mode, off
  { 0.5, function() UIManager:broadcastEvent(Event:new("SetNightMode", true)) end },
  { 3, function() T.check(require("device").screen.night_mode, "dark mode"); clear(); turn() end },
  { 2.5, function() oneClean("dark: a page turn is one clean refresh too"); T.H():setPerformance(true) end },
  -- Performance mode on
  { 4, function() T.closeCards(); clear(); turn() end },
  { 0.2, function() T.check(n("fast") == 1 and flashes() == 0 and #R.log() == 1, "dark, Performance mode on: one fast refresh", all()) end },
  { 1, function() T.check(n("refine") == 1 and flashes() == 0, "... then a gentle one", all()); require("hushpages").open(T.rd(), T.H()) end },
  { 5, function() T.eq(T.name(), "hush_pages", "See pages"); clear(); T.top():onClose() end },
  { 2.5, function() T.eq(T.name(), "ReaderUI", "closed"); T.check(flashes() == 0 and #R.log() > 0, "no flash with Performance mode on", all())
      UIManager:broadcastEvent(Event:new("SetNightMode", false)) end },
  { 2, function() clear(); turn() end },
  { 0.2, function() T.check(n("fast") == 1, "light again: still fast", all()) end },
}
