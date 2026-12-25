-- A faster start: the action list and the file list wait until they are needed, reading code loads while nobody touches.
local T = HUSHTEST
local UIManager = require("ui/uimanager")
local Event = require("ui/event")
local function S() return require("hushscreens") end
local function loaded(name) return package.loaded[name] ~= nil end
local early = loaded("apps/reader/modules/readerfooter")
-- The processor's speed setting: a write to it at the wrong moment can freeze this Kindle for good.
local function governorWrites()
    local root, found = os.getenv("HUSH_TESTS_DIR") .. "/../../../kindle-root", {}
    local list = io.popen("cd '" .. root .. "' && grep -rnE 'scaling_governor|scaling_m[ai][xn]_freq|perfdFifo' autosetup koreader/koreader.sh koreader/hush-usb.sh koreader/patches koreader/plugins")
    for line in list:lines() do if not line:match("^[^:]+:%d+:%s*[-#]") then found[#found + 1] = line end end
    list:close()
    return found
end
-- The Kindle's own programs that the launcher pauses, and those of them that would stay paused when KOReader closes.
local function pausedPrograms()
    local f = io.open(os.getenv("HUSH_TESTS_DIR") .. "/../../../kindle-root/koreader/koreader.sh", "r")
    local text = f and f:read("*a") or ""
    if f then f:close() end
    local paused, left = {}, {}
    for line in text:gmatch("[^\n]+") do
        local name = line:match("^%s*killall %-STOP (%S+)")
        if name then paused[name] = true end
    end
    for name in pairs(paused) do
        if not text:find("\n%s*killall %-CONT " .. name) then left[#left + 1] = name end
    end
    return paused, left
end
T.run{
  { 0.1, function()
      T.check(require("libs/libkoreader-lfs").attributes(os.getenv("HUSH_TESTS_DIR") .. "/../../../kindle-root/koreader/koreader.sh", "size"), "the launcher is there to be read")
      local w = governorWrites(); T.check(#w == 0, "nothing sets the processor's speed", w[1])
      local paused, left = pausedPrograms()
      T.check(paused.awesome and paused.volumd and paused.JunoStatusBarDriver, "the Kindle's own clock is paused, like its window manager")
      T.check(#left == 0, "every program that is paused goes on when KOReader closes", left[1]) end },
  { 0.5, function()
      T.check(not early and not loaded("apps/reader/readerui"), "the reading code is not loaded before Home is there")
      local fc = T.fm().file_chooser
      T.check(fc._hush_stale and #(fc.item_table or {}) == 0, "the hidden file list is not made")
      T.eq(T.name(), "hush_home", "Home") end },
  { 6, function()
      local at, all = require("hushspeed").state()
      T.eq(at, all, "everything for the first book is loaded by now")
      T.check(loaded("apps/reader/readerui"), "... the reader too")
      local cre = require("libs/libkoreader-cre")
      local n = #cre.getFontFaces()
      for _, f in ipairs(require("fontlist"):getFontList()) do if not f:find("/urw/") and not f:find("/nerdfonts/symbols.ttf") then pcall(cre.registerFont, f) end end
      T.check(n > 5 and #cre.getFontFaces() == n, "every font is known to the engine", n, #cre.getFontFaces())
      T.H():showFileBrowser() end },
  { 1, function() local fc = T.fm().file_chooser; T.check(not fc._hush_stale and #fc.item_table > 5, "the file browser has its list when it is shown", #fc.item_table); T.shot("start-files"); T.H():showHome() end },
  { 1, function() -- the action list still works, with the plugins' own actions in it
      local D = require("dispatcher")
      T.check(D:menuTextFunc({ full_refresh = true }) ~= nil, "KOReader's action list answers", D:menuTextFunc({ full_refresh = true }))
      T.check(D:getNameFromItem("stats_calendar_view", { stats_calendar_view = true }):lower():find("calendar") ~= nil, "a plugin's action is in it", D:getNameFromItem("stats_calendar_view", { stats_calendar_view = true }))
      T.H():showKOReaderMenu() end },
  { 1.5, function() T.shot("start-menu"); UIManager:close(T.top()); T.H():showHome() end },
  { 1, function() S().openBook(T.book(1), nil) end },
  { 4, function() T.rd().rolling:onGotoPage(20); T.p = T.page(); T.touch(800, 700, 200, 400, 1000) end },
  { 1, function() T.eq(T.page(), T.p + 1, "a long swipe at an angle turns the page"); T.touch(300, 700, 200, 760, 420) end },
  { 1, function() T.eq(T.page(), T.p, "... and back"); T.touch(500, 700, 150, 620, 800) end },
  { 1, function() T.eq(T.page(), T.p, "a short one does not"); T.rd():handleEvent(Event:new("Home")) end },
  { 3, function() T.eq(T.name(), "hush_home", "Home again"); T.check(T.fm().file_chooser._hush_stale, "the file list waits again") end },
}
