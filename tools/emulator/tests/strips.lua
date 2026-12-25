-- The layout with strips of another size, for other broken panels:
--   HUSH_SET='["hush_touch"] = { top = 56, bottom = 56 },' RESET=1 sh emu.sh tests/strips.lua
local T = HUSHTEST
local function S() return require("hushscreens") end
local function A() return require("hush_touch") end
local function inside(what) -- nothing that can be tapped lies outside the safe area, and the page fills it
    local vp, top = A().viewport, T.top()
    T.check(vp.y == A().top and vp.h == A().PH - A().top - A().bottom, what .. ": the safe area is where the settings say", vp.y, vp.h)
    if top and top.dimen then
        T.check(top.dimen.y >= 0 and top.dimen.y + top.dimen.h <= vp.h, what .. ": fits in", top.dimen.y, top.dimen.h, vp.h)
    end
end
local turned
T.run{
  { 3, function() T.log("strips", A().top, A().bottom); inside("Home") end },
  T.show("home"),
  T.go(function() T.press("Library") end), T.show("library"),
  { 0.5, function() inside("Library"); T.press("Discover") end }, T.show("discover"),
  T.go(function() T.press("More") end), T.show("more"),
  { 0.5, function() inside("More"); S().openBook(T.book(3), nil) end },
  { 7, function() T.rd().rolling:onGotoPage(30) end },
  { 1.5, function() T.shot("strips-page"); T.tap(900, 760) end },
  { 1, function() T.eq(T.page(), 31, "tap right: forward"); T.tap(100, A().top + 40) end },
  { 1, function() T.eq(T.page(), 30, "tap left, right below the strip: back"); T.tap(900, A().PH - A().bottom - 40) end },
  { 1, function() T.eq(T.page(), 31, "tap right, right above the lower strip: forward"); turned = T.page(); T.tap(900, 20); T.tap(100, A().PH - 20) end },
  { 1, function() T.eq(T.page(), turned, "taps in the strips do nothing"); T.tap(536, 760) end },
  T.show("menu"),
  { 0.5, function() T.eq(T.name(), "hush_reader_menu", "tap in the middle: menu"); inside("menu"); T.press("Aa") end },
  T.show("aa"),
  { 0.5, function() inside("Aa"); T.press("Done") end },
}
