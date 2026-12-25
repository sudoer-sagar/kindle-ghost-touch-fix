-- KOReader has settings of its own for a flash (every so many pages, at a new chapter). Performance mode decides, not they.
-- BEFORE: sed -i '0,/{/s//{ ["full_refresh_count"] = 3, ["night_full_refresh_count"] = 3, ["refresh_on_chapter_boundaries"] = true,/' "$HOMED/settings.reader.lua"
local R = dofile(os.getenv("HUSH_TESTS_DIR") .. "/refresh-help.lua")
local T, Event, UIManager, S = R.T, R.Event, R.UIManager, R.S
local clear, n, all, flashes = R.clear, R.n, R.all, R.flashes
local function koreaders() -- somebody goes through KOReader's menus
    UIManager:setRefreshRate(3, 3)
    G_reader_settings:makeTrue("refresh_on_chapter_boundaries"); G_reader_settings:makeTrue("refresh_on_pages_with_images")
end
local function chapter(i) local toc = T.rd().toc.toc; T.rd():handleEvent(Event:new("GotoPage", toc[i].page)) end
local steps = {
  { 3, function()
      T.eq(UIManager.FULL_REFRESH_COUNT, 0, "a start puts KOReader's settings in line with the switch"); T.eq(G_reader_settings:isTrue("refresh_on_chapter_boundaries"), false, "... the one for chapters too")
      T.H():setPerformance(true); clear(); S().openBook(T.book(2) or T.book(1), nil)
  end },
  { 5, function() T.check(flashes() >= 1, "opening a book cleans the screen once", all()); T.closeCards(); koreaders(); clear() end },
}
for i = 1, 7 do steps[#steps + 1] = { 0.7, function() R.turn() end } end
steps[#steps + 1] = { 1.5, function() T.check(n("fast") >= 7, "seven page turns, all fast", all()); T.eq(flashes(), 0, "on: no page turn flashes, although KOReader is told to"); clear(); chapter(3) end }
steps[#steps + 1] = { 1.2, function() chapter(4) end }
steps[#steps + 1] = { 1.2, function() T.eq(flashes(), 0, "on: a new chapter does not flash either"); T.check(n("fast") >= 2, "but it is on the screen", all()); clear(); T.H():setPerformance(false) end }
steps[#steps + 1] = { 1.5, function() koreaders(); clear(); R.turn() end }
steps[#steps + 1] = { 1.2, function() R.oneClean("off: one clean refresh for a page turn"); clear(); R.turn() end }
steps[#steps + 1] = { 1.2, function() R.oneClean("... and for the next"); clear(); R.turn() end }
steps[#steps + 1] = { 1.2, function() R.oneClean("... and for the third, which KOReader wants to flash too"); clear(); chapter(3) end }
steps[#steps + 1] = { 1.2, function() R.oneClean("... and for a new chapter") end }
T.run(steps)
