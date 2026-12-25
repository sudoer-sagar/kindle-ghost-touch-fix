-- KOReader's program as one file. Started several times by tools/emulator/code-test.sh, which says what it expects.
local T = HUSHTEST
local lfs = require("libs/libkoreader-lfs")
local Event = require("ui/event")
local want = os.getenv("CODE_WANT")
local api = package.loaded["hush_code"]
local function size() return lfs.attributes(api.file, "size") end
local function home() -- (a new folder's very first start: KOReader says for three seconds that it has made its list of books)
    local w = T.top()
    if w and w.name ~= "hush_home" and w.text and w.timeout then require("ui/uimanager"):close(w) end
    return T.name()
end
if want == "none" then -- nothing there, or not to be used: KOReader starts from its own files
    T.run{
      { 1, function()
          T.eq(home(), "hush_home", "Home"); T.check(not api.used and api.taken == 0, "started from KOReader's own files")
          T.check(not size() and not lfs.attributes(api.try, "mode"), "no old program file is left")
          if os.getenv("CODE_BUILD") == "" then return T.quit() end
          if os.getenv("CODE_BUILD") == "1" then require("hushcode").build(function(s) T.made = s end) end
      end },
      { 7, function() -- as on the Kindle: when the reading code has been loaded, too
          local at, all = require("hushspeed").state()
          if os.getenv("CODE_BUILD") == "all" then T.eq(at, all, "the reading code is there"); require("hushcode").build(function(s) T.made = s end) end
      end },
      { 6, function() T.check(T.made and T.made > 5e5, "a program file for the next start", T.made); T.eq(size(), T.made, "... is in place") end },
    }
elseif want == "given-up" then
    T.run{
      { 1, function() T.eq(home(), "hush_home", "Home"); T.check(not api.used and api.taken == 0, "started from KOReader's own files"); T.check(api.stopped(), "given up")
          T.size = size(); require("hushcode").build(function() T.made = true end) end },
      { 6, function() T.check(not T.made and size() == T.size, "no new file is made", size()) end },
    }
else
    T.run{
      { 1, function()
          T.eq(home(), "hush_home", "Home"); T.check(api.used and #api.used > 200, "started from the program file", api.used and #api.used)
          T.check(api.taken > (want == "used" and 200 or 150), "most of the program came from it", api.taken); T.check(lfs.attributes(api.try, "mode"), "on trial")
          require("hushscreens").openBook(T.book(1), nil) end },
      { 5, function() T.rd().rolling:onGotoPage(20); T.tap(900, 760) end },
      { 1, function() T.eq(T.page(), 21, "a book opens and its pages turn"); T.rd():handleEvent(Event:new("Home")) end },
      { 3, function() T.check(not lfs.attributes(api.try, "mode"), "KOReader runs: the trial is over")
          T.check(debug.getinfo(require("ui/uimanager").scheduleIn, "S").source:match("uimanager%.lua$"), "messages still name the file", debug.getinfo(require("ui/uimanager").scheduleIn, "S").source)
          if want == "half" then T.check(not size(), "the file with the damaged part is gone"); T.quit() end
          require("hushcode").check() end },
      { 12, function() T.check(size(), "nothing was changed: the file stays"); T.size = size(); api.used[7][3] = 1; T.log("changed", api.used[7][2])
          local fresh = package.loaded["hushcode"]; package.loaded["hushcode"] = nil; T.code = require("hushcode"); package.loaded["hushcode"] = fresh; T.code.check() end },
      { 9, function() T.check(size() and size() > 5e5 and size() ~= T.size, "a program file was changed by hand: a new one is made", T.size, size()) end },
    }
end
