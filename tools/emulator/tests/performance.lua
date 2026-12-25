-- The switch for Performance mode: on Home, in the book's menu and in Reading settings, always the same one.
local R = dofile(os.getenv("HUSH_TESTS_DIR") .. "/refresh-help.lua")
local T, Event, K, S = R.T, R.Event, R.K, R.S
local clear, n, all, flashes = R.clear, R.n, R.all, R.flashes
local function on() return K().settings().performance end

T.run{
  { 4, function() T.audit("home, off"); T.shot("perf-off-home"); clear(); T.press("Performance") end },
  { 1, function() T.eq(on(), true, "the switch on Home turns it on"); T.eq(flashes(), 0, "... without a flash"); T.shot("perf-on-home") end },
  { 3.5, function() T.audit("home, on"); clear(); T.press("Performance") end },
  { 1, function() T.eq(on(), false, "... and off"); T.eq(n("clean"), 1, "... with one clean refresh", all()); T.shot("perf-off-home2"); T.H():go("more", T.top()) end },
  { 1.5, function() T.press("Reading settings") end },
  { 1.5, function() T.audit("settings, off"); T.shot("perf-off-settings"); clear(); T.press("Performance mode") end },
  { 1, function() T.eq(on(), true, "the switch in Settings turns it on"); T.eq(flashes(), 0, "... without a flash"); T.audit("settings, on"); T.shot("perf-on-settings"); clear(); T.press("Performance mode") end },
  { 1.5, function() T.eq(on(), false, "... and off"); T.eq(n("clean"), 1, "... with one clean refresh", all()); S().openBook(T.book(1), nil) end },
  { 4, function() T.tap(536, 760) end },
  { 1, function() T.eq(T.name(), "hush_reader_menu", "the menu in the book"); T.audit("reader menu, off"); T.shot("perf-off-menu"); clear(); T.press("Performance mode") end },
  { 1, function() T.eq(on(), true, "the switch in the book turns it on"); T.eq(T.name(), "hush_reader_menu", "... and the menu stays open"); T.eq(flashes(), 0, "... without a flash"); T.audit("reader menu, on"); T.shot("perf-on-menu"); clear(); T.press("Performance mode") end },
  { 1, function() T.eq(on(), false, "... and off"); T.eq(n("clean"), 1, "... with one clean refresh", all()); T.eq(n("settle"), 0, "... only one"); T.H():setPerformance(true); T.closeCards(); T.rd():handleEvent(Event:new("Home")) end },
  { 4, function() T.eq(on(), true, "it stays as it is from the book to Home"); T.shot("perf-on-home2")
      local saved = dofile(require("datastorage"):getSettingsDir():gsub("settings$", "") .. "settings.reader.lua")
      T.eq(saved.hush and saved.hush.performance, true, "... and is saved"); T.eq(saved.hush and saved.hush.page_turns, nil, "the old setting is gone") end },
}
