-- The More list in a book with real taps: bookmark, notes export, and the restart question.
local T = HUSHTEST
local UIManager = require("ui/uimanager")
local function K() return require("hushkit") end
local function S() return require("hushscreens") end
local function conf() return T.rd().document.configurable end
local function tweak(id) return T.rd().styletweak:isTweakEnabled(id) and true or false end
local dir = require("datastorage"):getFullDataDir() .. "/clipboard"
local function mds()
    local lfs, n = require("libs/libkoreader-lfs"), 0
    if lfs.attributes(dir, "mode") then for f in lfs.dir(dir) do if f:match("%.md$") then n = n + 1 end end end
    return n
end
T.run{
  { 2, function() S().openBook(T.book(1), nil) end },
  { 5, function() T.rd().rolling:onGotoPage(12); T.n = mds(); T.had = T.rd().bookmark:isPageBookmarked() and true or false; T.tap(536, 760) end },
  { 1, function() T.press("More") end },
  { 1, function() T.press(T.had and "Remove the bookmark" or "Bookmark this page") end },
  { 1.5, function() T.eq(T.rd().bookmark:isPageBookmarked() and true or false, not T.had, "the bookmark is switched"); T.closeCards(); T.H():toggleBookmark(); T.eq(T.rd().bookmark:isPageBookmarked() and true or false, T.had, "and back"); T.H():toggleBookmark() end },
  { 1, function() T.closeCards(); T.tap(536, 760) end },
  { 1, function() T.press("More") end },
  { 1, function() T.press("Save my notes\u{2026}") end },
  { 1, function() T.shot("r3-save"); T.press("From this book") end },
  { 3, function() T.check(mds() >= 1, "notes are written to a file", mds()); T.shot("r3-exported")
      local s = UIManager._window_stack
      for i = #s, 1, -1 do local w = s[i].widget; if w.name ~= "ReaderUI" then UIManager:close(w) end end
      T.rd():handleEvent(require("ui/event"):new("Home")) end },
  { 3, function() T.eq(T.name(), "hush_home", "back on Home"); T.H():showPage("DeviceInfo", T.top()) end },
  { 1, function() T.press("Restart KOReader") end },
  { 0.1, function() T.eq(T.name(), "hush_confirm", "restart asks first"); T.press("Restart KOReader") end }, -- within 0.4 s: ignored
  { 1, function() T.eq(T.name(), "hush_confirm", "a ghost's instant second tap does not confirm"); T.press("Cancel") end },
  { 1, function() T.eq(T.name(), "hush_device", "Cancel goes back") end },
}
