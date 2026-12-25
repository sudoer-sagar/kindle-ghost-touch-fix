local T = HUSHTEST
local UIManager = require("ui/uimanager")
local function stack() local t = {} for _, w in ipairs(UIManager._window_stack) do t[#t+1] = tostring(w.widget.name or (w.widget.text and ("text:" .. w.widget.text)) or "?") end return table.concat(t, " | ") end
T.run{
  {3.5, function() T.log("stack:", stack()); T.log("flag after start:", tostring(G_reader_settings:readSetting("hush_opening"))); T.shot("50-crashnote") end},
  {0.5, function() T.press("Library") end},
  {2, function() T.tap(500, 432) end},
  {8, function() T.log("opened, flag:", tostring(G_reader_settings:readSetting("hush_opening")), "stack:", stack()) end},
}
