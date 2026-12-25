-- The start after hush-watch.sh has ended a KOReader that did not react: the same book again, and a word about it.
-- BEFORE: printf 'seconds=60\nbook=%s\n' "$(ls "$HOMED"/books/*.epub | head -1)" >"$HUSH_WATCH_DIR/hush-stuck"
local T = HUSHTEST
local lfs = require("libs/libkoreader-lfs")
local function RUI() return require("apps/reader/readerui").instance end
T.run{
  { 7, function()
      T.check(RUI() and RUI().document, "a book is open"); T.check(RUI() and RUI().document.file:match("%.epub$"), "the one that was open", RUI() and RUI().document.file)
      T.check(not lfs.attributes(os.getenv("HUSH_WATCH_DIR") .. "/hush-stuck"), "used up"); T.shot("standstill")
      local said = false
      for _, w in ipairs(require("ui/uimanager")._window_stack) do if type(w.widget.text) == "string" and w.widget.text:find("stopped responding") then said = w.widget.text end end
      T.check(said and said:find("where you left it"), "the reader is told", tostring(said))
  end },
  { 9, function()
      for _, w in ipairs(require("ui/uimanager")._window_stack) do T.check(not (type(w.widget.text) == "string" and w.widget.text:find("stopped responding")), "the message goes away by itself") end
      T.closeCards(); RUI():handleEvent(require("ui/event"):new("Home"))
  end },
  { 3, function() T.eq(T.name(), "hush_home", "back to Home as always"); T.check(not require("hushalive").afterStandstill(), "nothing is left over") end },
}
