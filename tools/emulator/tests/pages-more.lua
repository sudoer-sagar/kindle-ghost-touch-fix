-- Discover, More and all its pages: everything fits, everything can be tapped. Pictures p-*.png.
local T = HUSHTEST
local UIManager = require("ui/uimanager")
local Event = require("ui/event")
local function K() return require("hushkit") end
local function S() return require("hushscreens") end
local function R() return require("hushreader") end
T.run{
  { 4, function() T.H():go("discover", T.top()) end }, T.show("discover"),
  T.go(function() T.H():go("more", T.top()) end), T.show("more"),
  T.go(function() T.press("Reading stats") end), T.show("stats"),
  T.go(function() T.back(); T.press("Reading settings") end), T.show("settings-pages"),
  T.go(function() T.press("Kindle & books") end), T.show("settings-general"),
  T.go(function() T.press("At the end of a book") end),
  T.go(function() T.eq(K().settings().auto_finish, false, "end of a book: ask"); T.press("At the end of a book") end),
  T.go(function() T.eq(K().settings().auto_finish, true, "end of a book: mark"); T.back(); T.press("Ghost-touch shield") end), T.show("shield"),
  T.go(function() T.press("Firm") end),
  T.go(function() T.eq(require("hush_touch").sensitivity, "firm", "sensitivity: firm"); T.press("Normal") end),
  T.go(function() T.eq(require("hush_touch").sensitivity, "normal", "sensitivity: normal"); T.press("Turn the shield off until restart") end), T.show("card-shield-off"),
  T.go(function() T.press("Cancel") end),
  T.go(function() T.check(require("hush_touch").enabled, "shield still on"); T.back(); T.press("Device") end), T.show("device"),
  T.go(function() T.back(); T.press("Help") end), T.show("help-1"),
  T.go(function() T.press("Reading") end), T.show("help-2"),
  T.go(function() T.press("Ghost touches") end), T.show("help-3"),
  T.go(function() T.back(); T.H():showLight() end), T.show("card-light-home"),
  T.go(function() T.back(); T.H():wifiMenu(function() end) end), T.show("card-wifi"),
  T.go(function() T.back(); UIManager:broadcastEvent(Event:new("ToggleNightMode")) end),
  { 1, function() T.shot("p-more-night"); UIManager:broadcastEvent(Event:new("ToggleNightMode")) end },
}
