-- Hands-free pages: start from Navigate, turn, pause by touch, the card's buttons, and every way it stops.
local T = HUSHTEST
local UIManager = require("ui/uimanager")
local Event = require("ui/event")
local PluginShare = require("pluginshare")
local function HF() return T.H()._handsfree end
local function fast(s) local h = HF(); h.secs = s; h:schedule() end
local function start(s) T.H():handsFree(); if HF() and s then fast(s) end end
local function swipe() return T.touch(850, 800, 150, 250, 800) end
local resets, page0 = 0
T.run{
  { 2, function() require("hushscreens").openBook(T.book(3), nil) end },
  { 5, function()
      T.check(T.rd() and T.rd().document, "the book opens"); T.rd().rolling:onGotoPage(30)
      local p = require("device"):getPowerDevice(); p.resetT1Timeout = function() resets = resets + 1 end
      T.H():showNavPanel() end },
  { 0.8, function() T.audit("navigate"); T.shot("hf-navigate"); T.press("Turn pages by itself") end },
  { 0.8, function() T.eq(T.name(), "ReaderUI", "Navigate is gone"); T.check(HF(), "it is on")
      T.eq(PluginShare.pause_auto_suspend, true, "KOReader's sleep timer is paused")
      T.log("pace", HF() and HF().secs); T.shot("hf-on"); page0 = T.page(); fast(1) end },
  { 1.4, function() T.eq(T.page(), page0 + 1, "a page turned by itself"); T.check(resets >= 2, "Kindle's timer set back", resets)
      fast(30); page0 = T.page(); T.tap(850, 700) end },
  { 0.8, function() T.eq(T.name(), "hush_handsfree", "a touch brings the card"); T.eq(T.page(), page0, "and turns nothing")
      T.eq(PluginShare.pause_auto_suspend, nil, "paused: may sleep"); T.audit("card", 80); T.shot("hf-card")
      HF().secs = 40; HF().card:update() end },
  { 0.5, function() T.press("Slower") end },
  { 0.5, function() T.eq(HF() and HF().secs, 50, "Slower"); T.press("Faster") end },
  { 0.5, function() T.eq(HF() and HF().secs, 40, "Faster"); T.eq(T.rd().doc_settings:readSetting("hush_handsfree_secs"), 40, "pace kept for the book")
      T.press("Keep reading") end },
  { 0.5, function() T.eq(T.name(), "ReaderUI", "Keep reading closes the card"); T.check(HF() and not HF().paused, "goes on")
      T.eq(PluginShare.pause_auto_suspend, true, "awake again"); swipe() end },
  { 0.8, function() T.eq(T.name(), "hush_handsfree", "a swipe pauses too"); T.eq(T.page(), page0, "swipe turned nothing"); T.tap(536, 330) end },
  { 0.5, function() T.check(HF() and not HF().paused and T.name() == "ReaderUI", "a tap beside the card goes on"); T.tap(100, 700) end },
  { 0.8, function() T.press("Stop") end },
  { 0.8, function() T.check(not HF() and T.name() == "ReaderUI", "Stop"); T.eq(PluginShare.pause_auto_suspend, nil, "sleep timer back")
      T.shot("hf-off"); start(0.1) page0 = T.page() end },
  { 3, function() T.check(not HF(), "stops by itself"); T.eq(T.page(), page0 + 15, "after 15 turns"); T.shot("hf-alone")
      start(20); T.H():onSuspend() end },
  { 0.4, function() T.check(not HF(), "off on sleep"); T.eq(PluginShare.pause_auto_suspend, nil, "not held asleep"); T.H():onResume()
      T.check(not HF(), "stays off after waking"); start(20); T.tap(536, 700) end },
  { 0.8, function() T.H():onSuspend(); T.check(not HF() and T.name() == "ReaderUI", "sleep while paused: card gone"); T.H():onResume()
      start(20); T.H():onCharging() end },
  { 0.8, function() T.check(HF() and not HF().paused, "a charger changes nothing"); if HF() then HF():stop("card") end; require("hushscreens").closeAllPages()
      while T.name() ~= "ReaderUI" do UIManager:close(T.top()) end
      start(20); T.H():showLight() end },
  { 0.5, function() T.check(not HF(), "off when a window opens"); T.closeCards(); start(20); T.tap(536, 700) end },
  { 0.8, function() T.H():showTextPanel() end },
  { 0.5, function() T.check(not HF(), "window over the paused card"); T.eq(T.name(), "hush_text_panel", "card closed under it")
      T.closeCards(); T.eq(T.name(), "ReaderUI", "nothing left")
      T.rd().toc.toc = {}; T.rd().toc.fillToc = function() end
      UIManager:broadcastEvent(Event:new("ToggleNightMode")); start(20); T.check(HF(), "a book without contents") T.tap(536, 700) end },
  { 0.8, function() T.shot("hf-card-night"); T.press("Stop") end },
  { 0.5, function() UIManager:broadcastEvent(Event:new("ToggleNightMode"))
      local total = T.rd().document:getPageCount(); T.log("before", T.name(), T.page(), total, HF()); T.rd().rolling:onGotoPage(total - 2); T.log("after", T.page()); start(0.2); T.log("started", HF() and HF().secs) end },
  { 1.2, function() T.check(not HF(), "stops at the end"); T.eq(T.page(), T.rd().document:getPageCount(), "on the last page")
      T.eq(T.name() ~= "hush_finished", true, "no Finished card"); T.closeCards(); start(); T.check(not HF(), "not on the last page")
      T.rd().rolling:onGotoPage(30); start(20); T.rd():handleEvent(Event:new("Home")) end },
  { 4, function() T.eq(T.name(), "hush_home", "Home"); T.check(not PluginShare.pause_auto_suspend, "off after leaving the book") end },
}
