-- Signs of life for hush-watch.sh, and the place in the book: written down while reading, in quiet moments.
local T = HUSHTEST
local UIManager = require("ui/uimanager")
local Event = require("ui/event")
local lfs = require("libs/libkoreader-lfs")
local ffi = require("ffi")
local Alive
local function RUI() return require("apps/reader/readerui").instance end
local function life() -- process, number, book
    local f = io.open(os.getenv("HUSH_WATCH_DIR") .. "/hush-alive"); if not f then return end
    local s = f:read("*a"); f:close()
    local pid, n, book = s:match("^(%d+) (%d+)\n(.-)\n$")
    return tonumber(pid), tonumber(n), book
end
local function saved() -- what the file of the open book says
    local file = require("docsettings"):findSidecarFile(RUI().document.file)
    local ok, t = pcall(dofile, file or "")
    return ok and t or {}
end
local place, writes = nil, 0

T.run{
  { 2.5, function()
      Alive = require("hushalive")
      local pid, n, book = life()
      T.eq(pid, tonumber(ffi.C.getpid()), "the process is the right one"); T.eq(n, 1, "the first sign of life"); T.eq(book, "", "no book is open")
      T.check(not lfs.attributes(os.getenv("HUSH_WATCH_DIR") .. "/hush-stuck"), "nothing about a standstill"); T.eq(T.name(), "hush_home", "an ordinary start: Home, no message")
      Alive.EVERY = 1; Alive.KEEP = 4
      require("hushscreens").openBook(T.book(1))
  end },
  { 11, function()
      local _, n, book = life()
      T.check(n and n > 1, "the number goes up", n); T.eq(book, T.book(1), "the open book is noted")
      T.closeCards()
      -- count the writes of the book's file
      local ds = RUI().doc_settings; local flush = ds.flush
      ds.flush = function(...) writes = writes + 1; return flush(...) end
      RUI():handleEvent(Event:new("GotoPage", 5))
  end },
  { 0.5, function() RUI():handleEvent(Event:new("GotoViewRel", 1)); place = RUI().rolling.xpointer; T.check(place, "a place") end },
  { 5.5, function()
      T.eq(saved().last_xpointer, place, "the place is on the disk a few seconds later"); T.check((saved().percent_finished or 0) > 0, "with the percentage", saved().percent_finished)
      T.check(writes <= 2, "without writing at every page turn", writes); writes = 0
      -- while the screen is in use nothing is written
      local api = require("hush_touch"); T.since = api.sinceTouch; api.sinceTouch = function() return 100 end
      RUI():handleEvent(Event:new("GotoViewRel", 1)); place = RUI().rolling.xpointer
  end },
  { 6, function() T.eq(writes, 0, "a busy screen: nothing is written"); require("hush_touch").sinceTouch = T.since end },
  { 2, function() T.eq(writes, 1, "as soon as it is quiet: written"); T.eq(saved().last_xpointer, place, "the newer place"); writes = 0 end },
  { 5, function() T.eq(writes, 0, "nothing new: nothing written"); RUI():handleEvent(Event:new("ToggleBookmark")) end },
  { 2, function()
      T.eq(#(saved().annotations or {}), 1, "a bookmark is on the disk within two seconds")
      for _ = 1, 3 do RUI():handleEvent(Event:new("GotoViewRel", 1)); RUI():handleEvent(Event:new("ToggleBookmark")) end
  end },
  { 2, function() T.eq(#(saved().annotations or {}), 4, "three more, one right after the other"); RUI():handleEvent(Event:new("Home")) end },
  { 3, function() local _, n, book = life(); T.eq(book, "", "the book is closed: noted too"); T.n = n; T.eq(T.name(), "hush_home", "Home") end },
  { 2.5, function() local _, n = life(); T.check(n > T.n, "signs of life on Home as well") end },
}
