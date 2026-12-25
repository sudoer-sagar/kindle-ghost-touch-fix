-- Screenshots of every main screen for the README. From the project's folder, about three minutes:
--   tools/emulator/setup.sh ~/koemu-demo
--   python tools/demo/make_library.py ~/koemu-demo/home/books kindle-root/fonts
--   EMU=~/koemu-demo RESET=1 tools/emulator/emu.sh "$PWD/tools/demo/prepare.lua" 200
--   python3 tools/demo/make_stats.py ~/koemu-demo/home/settings
--   EMU=~/koemu-demo tools/emulator/emu.sh "$PWD/tools/demo/shots.lua" 300        (they are in ~/koemu-demo/shots)
--   python tools/demo/frame.py one ~/koemu-demo/shots/home.png docs/images/home.png
-- Start with a new folder each time: books that were opened before look different.
local T = HUSHTEST
local UIManager = require("ui/uimanager")
local Event = require("ui/event")
local lfs = require("libs/libkoreader-lfs")
local function rd() return require("apps/reader/readerui").instance end
local function hush() local w = T.top(); return w and w.plugin end
local function book(name) for _, p in ipairs(T.books()) do if p:find(name, 1, true) then return p end end end
local function closeTop() local w = T.top(); if w and w.name and w.name:find("^hush_") then w:close() end end
local QUIET = book("The Quiet Hours")
local function status(s)
    local ds = rd().doc_settings
    local sum = ds:readSetting("summary") or {}
    sum.status = s; ds:saveSetting("summary", sum)
end
T.run{
  {4, function() require("hushkit").settings().tips_v1 = true; T.shot("home") end},
  {1, function() hush():go("library", T.top()) end},
  {3, function() T.shot("library") end},
  {1, function() T.top():toggleView() end},
  {4, function() T.shot("covers"); T.top():toggleView() end},
  {2, function() hush():showDetails(require("hushkit").book(QUIET), T.top()) end},
  {3, function() T.shot("details") end},
  {1, function() hush():go("more", T.top()) end},
  {2, function() T.shot("more") end},
  {1, function() hush():showActivity(T.top()) end},
  {3, function() T.shot("stats") end},
  {1, function() hush():showPage("Shield", T.top()) end},
  {2, function() T.shot("shield") end},
  {1, function() hush():showTransfer(T.top()) end},
  {3, function() T.shot("transfer") end},
  {1, function()
      local sc = require("docsettings"):findSidecarFile(QUIET)
      if sc then lfs.touch(sc, os.time() - 9 * 86400) end
      require("hushscreens").openBook(QUIET, T.top())
  end},
  {7, function() T.shot("welcome"); closeTop() end},
  {2, function() rd():handleEvent(Event:new("GotoPercent", 34)) end},
  {3, function() T.shot("reading") end},
  {1, function() rd().hush:showReaderMenu() end},
  {2, function() T.shot("menu"); closeTop() end},
  {1, function() rd().hush:showTextPanel() end},
  {2, function() T.shot("aa"); closeTop() end},
  {1, function() rd().hush:showFontPicker() end},
  {3, function() T.shot("fonts"); closeTop() end},
  {1, function() rd().hush:showNavPanel() end},
  {2, function() T.shot("navigate"); closeTop() end},
  {2, function() UIManager:broadcastEvent(Event:new("ToggleNightMode")) end},
  {3, function() T.shot("reading-night") end},
  {1, function() rd().hush:showReaderMenu() end},
  {2, function() T.shot("menu-night"); closeTop() end},
  {1, function() UIManager:broadcastEvent(Event:new("ToggleNightMode")) end},
  {2, function() rd():handleEvent(Event:new("GotoPercent", 100)) end},
  {3, function() rd():handleEvent(Event:new("GotoViewRel", 1)) end},
  {3, function() local w = T.top(); if w.rate then w:rate(5) end end},
  {2, function() T.shot("finished"); closeTop() end},
  {1, function() status("reading"); rd():handleEvent(Event:new("GotoPercent", 34)) end},
  {3, function() rd():handleEvent(Event:new("Home")) end},
  {5, function() T.shot("home-after") end},
}
