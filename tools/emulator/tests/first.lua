-- The very first start after tools/prepare.ps1: only the settings that go on a Kindle, no databases, no history.
-- (RESET=new in emu.sh.) Nothing may be in the way: whoever sees this has a screen that touches itself.
local T = HUSHTEST
local lfs = require("libs/libkoreader-lfs")
local Event = require("ui/event")
local Kit = setmetatable({}, { __index = function(_, k) return require("hushkit")[k] end })
local stats = require("datastorage"):getSettingsDir() .. "/statistics.sqlite3"
T.run{
  { 1, function() -- (KOReader says for three seconds that it has made its list of books)
      local w = T.top(); T.check(w.name == "hush_home" or w.timeout, "Home, or a message that goes away by itself", T.name()); T.shot("first-start")
  end },
  { 4, function() T.eq(T.name(), "hush_home", "Home, and nothing in the way"); T.audit("first-home"); T.shot("first-home")
      T.check((lfs.attributes(stats, "size") or 0) > 0, "KOReader has made its reading statistics")
      require("hushscreens").openBook(T.book(1), T.top()) end },
  { 6, function() T.eq(T.name(), "hush_tips", "the first book: where to tap"); T.audit("first-tips"); T.shot("first-tips"); T.top():close() end },
  { 1, function() T.eq(T.top(), T.rd(), "only the page is left"); T.tap(900, 760) end },
  { 6.5, function() T.tap(900, 760) end },
  { 6.5, function() T.tap(900, 760) end },
  { 6.5, function() T.eq(T.page(), 4, "three taps, three pages"); T.shot("first-page"); T.tap(536, 760) end },
  { 1.5, function() T.eq(T.name(), "hush_reader_menu", "a tap in the middle: the menu"); T.audit("first-menu"); T.top():close(); T.rd():handleEvent(Event:new("Home")) end },
  { 3, function() T.eq(T.name(), "hush_home", "Home again"); T.audit("first-home-2"); T.shot("first-home-2")
      local st = Kit.readingStats(); T.check(st.today >= 10 and st.today_pages >= 2, "today's reading is counted", st.today, st.today_pages) end },
}
