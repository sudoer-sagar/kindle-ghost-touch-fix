-- Reading with real touches: tap zones, swipes, strips, the menu, text size.
local T = HUSHTEST
local UIManager = require("ui/uimanager")
local Event = require("ui/event")
local function K() return require("hushkit") end
local function S() return require("hushscreens") end
local function R() return require("hushreader") end
T.run{
  { 3, function() S().openBook(T.book(3), nil) end },
  { 7, function() T.rd().rolling:onGotoPage(30) end },
  { 1.5, function() T.tap(900, 760) end },
  { 1, function() T.eq(T.page(), 31, "tap right: forward"); T.tap(100, 760) end },
  { 1, function() T.eq(T.page(), 30, "tap left: back"); T.touch(900, 760, 220, 150, 770) end },
  { 1, function() T.eq(T.page(), 31, "swipe left: forward"); T.touch(150, 760, 220, 900, 770) end },
  { 1, function() T.eq(T.page(), 30, "swipe right: back"); T.tap(500, 50); T.tap(800, 74); T.tap(838, 1390); T.tap(240, 1437) end },
  { 1, function() T.eq(T.page(), 30, "taps in the strips do nothing"); T.eq(T.name(), "ReaderUI", "and open nothing"); T.size = 8; T.tap(900, 760); T.tap(900, 900); T.size = 30 end },
  { 1, function() T.eq(T.page(), 30, "weak touches on the page do nothing"); T.touch(900, 700, 20) end },
  { 1, function() T.eq(T.page(), 30, "a blink of a touch does nothing"); for i = 1, 5 do T.tap(900, 500 + 50 * i) end end },
  { 2.5, function() T.eq(T.page(), 35, "five quick taps: five pages"); T.tap(536, 760) end },
  { 1, function() T.eq(T.name(), "hush_reader_menu", "tap in the middle: menu"); T.press("Aa") end },
  { 1, function() T.eq(T.name(), "hush_text_panel", "Aa opens"); T.fs = T.rd().document.configurable.font_size; T.press("A+") end },
  { 3, function() T.check(T.rd().document.configurable.font_size > T.fs, "A+ makes the text bigger"); T.press("Done") end },
  { 1, function() T.eq(T.name(), "ReaderUI", "Done closes the card"); T.touch(536, 180 + 20, 200, 540, 700) end },
  { 1, function() T.log("swipe down from the top opens:", T.name()); T.closeCards(); T.touch(536, 1320, 200, 540, 700) end },
  { 1, function() T.log("swipe up from the bottom opens:", T.name()); T.closeCards(); T.tap(1000, 200) end },
  { 1.5, function() T.check(T.rd().bookmark:isPageBookmarked(), "top right corner: bookmark"); T.touch(500, 700, 900) end },
  { 2, function() T.log("hold on a word opens:", T.name()); T.shot("t-hold") end },
}
