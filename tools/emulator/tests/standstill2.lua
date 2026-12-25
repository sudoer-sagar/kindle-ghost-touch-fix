-- The second standstill within a quarter of an hour: not the same book again, Home.
-- BEFORE: printf 'seconds=60\nagain=yes\nbook=%s\n' "$(ls "$HOMED"/books/*.epub | head -1)" >"$HUSH_WATCH_DIR/hush-stuck"
local T = HUSHTEST
T.run{
  { 5, function()
      T.check(not (require("apps/reader/readerui").instance or {}).document, "no book is opened"); T.shot("standstill2")
      local home, said
      for _, w in ipairs(require("ui/uimanager")._window_stack) do
          if w.widget.name == "hush_home" then home = true end
          if type(w.widget.text) == "string" and w.widget.text:find("stopped responding") then said = w.widget.text end
      end
      T.check(home, "Home is there"); T.check(said and not said:find("where you were"), "the reader is told", tostring(said))
  end },
}
