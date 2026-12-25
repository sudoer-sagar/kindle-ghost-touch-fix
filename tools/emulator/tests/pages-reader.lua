-- A book and every card that opens over it: everything fits, everything can be tapped. Pictures p-*.png.
local T = HUSHTEST
local UIManager = require("ui/uimanager")
local Event = require("ui/event")
local function K() return require("hushkit") end
local function S() return require("hushscreens") end
local function R() return require("hushreader") end
T.run{
  { 3, function() S().openBook(T.book(3), nil) end },
  { 7, function() T.check(T.rd() and T.rd().document, "the book opens"); T.rd().rolling:onGotoPage(30) end },
  { 1.5, function() T.shot("p-reader"); T.tap(536, 760) end }, T.show("reader-menu"),
  T.go(function() T.eq(T.name(), "hush_reader_menu", "a tap in the middle opens the menu"); T.press("More") end), T.show("reader-more"),
  T.go(function() T.back(); T.H():showTextPanel() end), T.show("aa-1"),
  T.go(function() T.top().tab = 2; T.top():update() end), T.show("aa-2"),
  T.go(function() T.back(); T.H():showFontPicker(false) end), T.show("fonts"),
  T.go(function() T.back(); T.H():showNavPanel() end), T.show("navigate"),
  T.go(function() T.press("+10 pages") end),
  { 1.5, function() T.eq(T.page(), 40, "+10 pages"); T.press("Back to page 30") end },
  { 1.5, function() T.eq(T.page(), 30, "back to where it was"); T.closeCards(); T.H():toggleBookmark() end },
  { 2.5, function() T.H():showNotesPanel() end }, T.show("notes"),
  T.go(function() T.back(); T.H():showLight() end), T.show("light"),
  T.go(function() T.back(); R().WelcomeBack:new{ ui = T.rd(), plugin = T.H(), days = 9 }:show() end), T.show("welcome-back"),
  T.go(function() T.back(); R().Finished:new{ ui = T.rd(), plugin = T.H() }:show() end), T.show("finished"),
  T.go(function() T.back(); R().Tips:new{ ui = T.rd(), plugin = T.H() }:show() end), T.show("tips"),
  T.go(function() T.back(); UIManager:broadcastEvent(Event:new("ToggleNightMode")) end),
  { 1, function() T.shot("p-reader-night"); UIManager:broadcastEvent(Event:new("ToggleNightMode")) end },
  T.go(function() T.rd():handleEvent(Event:new("Home")) end),
  { 4, function() T.eq(T.name(), "hush_home", "back on Home"); T.audit("home-with-book"); T.shot("p-home-book") end },
}
