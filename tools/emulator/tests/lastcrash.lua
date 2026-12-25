-- start_with=last with a book that died while opening: must start on Home, warn, and restore the setting.
local T = HUSHTEST
local UIManager = require("ui/uimanager")
local function top() local s = UIManager._window_stack; return s[#s] and s[#s].widget end
T.run{
  {4, function()
      local names = {}
      for _, w in ipairs(UIManager._window_stack) do table.insert(names, tostring(w.widget.name)) end
      T.log("stack", table.concat(names, ","))
      T.log("reader open?", require("apps/reader/readerui").instance ~= nil)
      T.log("start_with now", G_reader_settings:readSetting("start_with"), "opening", tostring(G_reader_settings:readSetting("hush_opening")))
      T.shot("lastcrash-01")
  end},
}
