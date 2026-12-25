-- What is sent to the panel with Performance mode on: text and menus fast first and gently smoothed a moment later,
-- never a flash; pictures are shown gently at once.
local R = dofile(os.getenv("HUSH_TESTS_DIR") .. "/refresh-help.lua")
local T, UIManager, Event, api, K, S = R.T, R.UIManager, R.Event, R.api, R.K, R.S
local clear, n, all, flashes, turn = R.clear, R.n, R.all, R.flashes, R.turn

local steps = {
  { 4, function() T.H():setPerformance(true); T.eq(UIManager.FULL_REFRESH_COUNT, 0, "no flash every so many pages") end },
  { 1, function() clear(); T.H():go("library", T.top()) end },
  { 1.5, function() T.check(n("fast") == 0 and #R.log() > 0 and flashes() == 0, "covers are shown with the gentle refresh", all()); clear(); T.H():go("more", T.top()) end },
  { 0.2, function() T.eq(n("fast"), 1, "a page of text comes fast"); T.eq(n("refine"), 0, "... and is not smoothed at once") end },
  { 1, function() T.eq(n("refine"), 1, "... but a moment later, once"); T.eq(flashes(), 0, "... without a flash"); S().openBook(T.book(1), nil) end },
  { 4, function() T.rd().rolling:onGotoPage(12) end },
  { 2.5, function() clear(); turn() end },
  { 0.2, function() T.check(n("fast") == 1 and flashes() == 0, "a page turn is one fast refresh", all()); local e = R.log()[1] or {}; T.check(e[2] == 0 and e[3] == 0 and e[4] == 1072 and e[5] == 1448, "... of the whole panel, strips included", all()) end },
  { 0.5, function() T.check(n("refine") == 1 and #R.log() == 2, "... then a gentle one in the background", all()); clear() end },
}
for i = 1, 14 do steps[#steps + 1] = { 0.25, turn } end
for _, s in ipairs{
  { 0.3, function() T.check(n("fast") == 14 and flashes() == 0 and n("refine") <= 1, "leafing through 14 pages: no flash, no waiting", all()) end },
  { 1.5, function() T.check(n("refine") >= 1 and n("refine") <= 2, "... and one gentle refresh when it stops", n("refine")); clear(); T.tap(536, 760) end },
  { 0.2, function() T.check(n("fast") >= 1 and flashes() == 0, "the menu comes fast", all()) end },
  { 1, function() T.eq(n("refine"), 1, "... and is smoothed"); clear(); T.press("Aa") end },
  { 1.5, function() T.eq(T.name(), "hush_text_panel", "the text settings"); T.eq(flashes(), 0, "... without a flash"); clear(); T.back() end },
  { 1.5, function() T.eq(flashes(), 0, "closing them: no flash")
      -- a page with a picture (the panel's own wait is played here: the emulator has none)
      local Screen, waits = require("device").screen, 0
      local was, full = rawget(Screen, "mech_wait_update_complete"), Screen.refreshFullImp
      Screen.mech_wait_update_complete = function() return 0 end
      Screen.refreshFullImp = function(...) if rawget(Screen, "mech_wait_update_complete") then waits = waits + 1 end; return full(...) end
      clear(); api.imagePainted(); UIManager:setDirty(T.rd().dialog, "partial"); UIManager:forceRePaint()
      Screen.refreshFullImp, Screen.mech_wait_update_complete = full, was
      T.check(n("fast") == 0 and #R.log() > 0, "a picture is not shown in plain black and white first", all()); T.eq(waits, 0, "... and the next tap does not wait for it") end },
  { 1.5, function() api.sleep(); clear(); T.rd():handleEvent(Event:new("GotoViewRel", 1)) end },
  { 1, function() T.eq(n("refine"), 0, "asleep: nothing is refreshed behind the cover"); api.wake() end },
} do steps[#steps + 1] = s end
T.run(steps)
