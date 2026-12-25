-- Book cards: first-open tips, Contrast, the Finished card (rating, next in series), Welcome back.
local T = HUSHTEST
local UIManager = require("ui/uimanager")
local Event = require("ui/event")
local lfs = require("libs/libkoreader-lfs")
local function rd() return require("apps/reader/readerui").instance end
local function top() return T.top() end
local path
for _, p in ipairs(T.books()) do if p:find("Quiet Hours", 1, true) then path = p end end
path = path or T.book(1)
local fails = 0
local function check(ok, what) T.log(ok and "PASS" or "FAIL", what); if not ok then fails = fails + 1 end end
T.run{
  {3, function() require("hushkit").settings().tips_v1 = nil; require("hushscreens").openBook(path, nil) end},
  {6, function() check(top().name == "hush_tips", "tips on first open: " .. tostring(top().name)); T.shot("tips") end},
  {1, function() T.press("Got it") end},
  {2, function() check(top().name ~= "hush_tips" and require("hushkit").settings().tips_v1, "tips closed and remembered") end},
  {1, function() rd().hush:showTextPanel() end},
  {2, function() top().tab = 2; top():update() end},
  {2, function() T.shot("aa2"); top():setContrast(25) end},
  {3, function() check(rd().document.configurable.font_gamma == 25, "contrast set: " .. tostring(rd().document.configurable.font_gamma)); top():close() end},
  {2, function() rd():handleEvent(Event:new("GotoPercent", 100)) end},
  {3, function() rd():handleEvent(Event:new("GotoViewRel", 1)) end},
  {3, function()
      check(top().name == "hush_finished", "finished card: " .. tostring(top().name))
      check((rd().doc_settings:readSetting("summary") or {}).status == "complete", "marked finished")
      T.shot("finished")
  end},
  {1, function() -- (the last run may have left a rating)
    local sum = rd().doc_settings:readSetting("summary") or {}
    sum.rating = nil
    rd().doc_settings:saveSetting("summary", sum)
    top():rate(4)
  end},
  {2, function() check((rd().doc_settings:readSetting("summary") or {}).rating == 4, "rated 4"); T.shot("finished-rated") end},
  {1, function() top():rate(4) end},
  {1, function() check((rd().doc_settings:readSetting("summary") or {}).rating == nil, "the same star again: no rating"); top():rate(4) end},
  {1, function() rd():handleEvent(Event:new("GotoViewRel", 1)) end},
  {2, function()
      local n = 0
      for _, w in ipairs(UIManager._window_stack) do if w.widget.name == "hush_finished" then n = n + 1 end end
      check(n == 1, "only one finished card: " .. n)
      for i = #UIManager._window_stack, 1, -1 do
          local w = UIManager._window_stack[i].widget
          T.log("stack", i, w.name or w.id or "?")
          if w.name == "hush_finished" then w:close() end
      end
  end},
  -- Welcome back: pretend the book was last read 12 days ago
  {2, function()
      local ds = rd().doc_settings
      local s = ds:readSetting("summary"); s.status = "reading"; ds:saveSetting("summary", s)
      rd():handleEvent(Event:new("GotoPercent", 40))
  end},
  {3, function() rd():handleEvent(Event:new("Home")) end},
  {3, function()
      local sc = require("docsettings"):findSidecarFile(path)
      check(sc ~= nil, "sidecar exists")
      if sc then lfs.touch(sc, os.time() - 12 * 86400) end
      require("hushscreens").openBook(path, nil)
  end},
  {6, function() check(top().name == "hush_welcome_back", "welcome back: " .. tostring(top().name)); T.shot("welcome") end},
  {1, function() T.press("Keep reading") end},
  {2, function() check(top().name ~= "hush_welcome_back", "welcome closed"); T.log("RESULT", fails == 0 and "ALL PASS" or (fails .. " FAILED")) end},
}
