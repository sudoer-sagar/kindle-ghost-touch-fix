-- One check for each bug the reviewers found in the pages and panels.
local T = HUSHTEST
local UIManager = require("ui/uimanager")
local Event = require("ui/event")
local function K() return require("hushkit") end
local function S() return require("hushscreens") end
local function stack() return T.rd().link.location_stack end
local rec, cut, empty, lib
T.run{
  -- the battery's level and the cable come from files; the power service, which can take seconds, only without them
  { 0.3, function()
      local dir, asked = os.getenv("KO_HOME"), 0
      local function put(name, text) local f = io.open(dir .. "/" .. name, "w"); f:write(text); f:close() end
      put("t-level", "57\n"); put("t-cable", "1\n")
      local p = { lipc_handle = {}, batt_capacity_file = dir .. "/t-level", is_charging_file = dir .. "/t-cable",
          getCapacityHW = function() asked = asked + 1; return 12 end, isChargingHW = function() asked = asked + 1; return false end }
      local files = require("hushspeed").batteryFiles
      files(p)
      T.check(p:getCapacityHW() == 57 and p:isChargingHW() == true and asked == 0, "battery and cable: the power service is not asked", asked)
      put("t-cable", "0\n"); T.eq(p:isChargingHW(), false, "cable out")
      os.remove(p.batt_capacity_file); os.remove(p.is_charging_file)
      T.check(p:getCapacityHW() == 12 and p:isChargingHW() == false and asked == 2, "files gone: it is asked after all", asked)
      local q = { lipc_handle = {}, batt_capacity_file = dir .. "/none", is_charging_file = dir .. "/none", getCapacityHW = 1, isChargingHW = 2 }
      files(q); T.check(q.getCapacityHW == 1 and q.isChargingHW == 2, "a Kindle without these files stays as it is") end },
  -- a finished book that is read again: "Read again" (which starts at page 1) only at its end
  { 3, function() local b = K().book(T.book(3)); rec = { b.status, b.pct }; b.status, b.pct = "complete", 0.4; T.H():showDetails(b, T.top()) end },
  { 1, function() T.check(T.findButton(T.top(), "Continue reading") and not T.findButton(T.top(), "Read again"), "finished once, now at 40 %: Continue reading"); T.back() end },
  { 0.6, function() local b = K().book(T.book(3)); b.status, b.pct = "complete", 1; T.H():showDetails(b, T.top()) end },
  { 1, function() T.check(T.findButton(T.top(), "Read again"), "at its end: Read again"); local b = K().book(T.book(3)); b.status, b.pct = rec[1], rec[2]; T.back() end },
  -- the page about a book that is gone closes
  { 0.6, function() local b = {}; for k, v in pairs(K().book(T.book(3))) do b[k] = v end; b.path = b.path .. ".gone"; T.H():showDetails(b, T.top()) end },
  { 1, function() T.eq(T.name(), "hush_details", "details of a book"); S().openBook(T.top().book.path, T.top()) end },
  { 1, function() UIManager:close(T.top()); T.eq(T.name(), "hush_home", "a book that is gone: message, then Home") end },
  -- books downloaded from a catalog show up when it closes
  { 0.5, function() os.execute("mkdir -p '" .. os.getenv("KO_HOME") .. "/books/sub'; cp '" .. T.book(2) .. "' '" .. os.getenv("KO_HOME") .. "/books/sub/Catalog Test.epub'"); T.n = #T.top().books; T.H():booksChanged() end },
  { 1, function() T.eq(#T.top().books, T.n + 1, "a book from a catalog is on Home at once"); os.execute("rm -rf '" .. os.getenv("KO_HOME") .. "/books/sub'"); T.H():booksChanged() end },
  -- Navigate: chapter by chapter, then one way back
  { 1, function() S().openBook(T.book(1), nil) end },
  { 5, function() T.rd().link.location_stack = {}; T.rd().rolling:onGotoPage(5) end },
  { 1, function() T.H():showNavPanel() end },
  { 1, function() T.press("Chapter \u{21E5}") end }, { 1, function() T.press("Chapter \u{21E5}") end }, { 1, function() T.press("Chapter \u{21E5}") end },
  { 1, function() T.check(T.page() > 20, "three chapters on", T.page()); T.eq(#stack(), 1, "one place to go back to"); T.press("Done") end },
  { 1, function() T.tap(900, 760) end },
  { 1, function() T.tap(536, 760) end },
  { 1, function() T.press("\u{21A9}  Back to where you were") end },
  { 1.5, function() T.eq(T.page(), 5, "back to where you were"); T.rd().rolling:onGotoPage(30) end },
  { 1, function() T.H():showNavPanel() end },
  { 1, function() T.press("+10 pages") end },
  { 1, function() T.eq(T.page(), 40, "ten pages on"); T.press("Back to page 30") end },
  { 1, function() T.eq(T.page(), 30, "and back"); T.eq(#stack(), 0, "nothing left to go back to"); T.press("Done") end },
  { 1, function() T.tap(536, 760) end },
  { 1, function() T.check(not T.findButton(T.top(), "\u{21A9}  Back to where you were"), "the menu offers no way back then"); T.closeCards() end },
  -- a search that was called off is not a place to go back to
  { 1, function() T.rd().link.location_stack = {}; T.rd().rolling:onGotoPage(30) end },
  { 1, function() T.tap(536, 760) end },
  { 1, function() T.press("Search") end },
  { 1, function() for _, row in ipairs(T.top().buttons or {}) do for _, b in ipairs(row) do if b.id == "close" then b.callback() return end end end; T.check(false, "the search box has a Cancel button", T.name()) end },
  { 1, function() T.closeCards(); T.tap(900, 760) end },
  { 1, function() T.eq(T.page(), 31, "search called off, next page"); T.tap(536, 760) end },
  { 1, function() T.eq(T.name(), "hush_reader_menu", "the menu is open"); T.check(not T.findButton(T.top(), "\u{21A9}  Back to where you were"), "a search that was called off is no way back"); T.closeCards() end },
  -- the bookmark sign is a solid corner inside the margin
  { 1, function() T.rd().hush:toggleBookmark(true) end },
  { 1, function()
      local ear = T.rd().view.dogear
      T.check(T.rd().view.dogear_visible, "the page has a bookmark"); T.eq(ear.icon.size, 48, "its sign is 48 pixels wide")
      local bb = require("device").screen.bb
      local x, y = ear.icon.dimen.x, ear.icon.dimen.y
      T.eq(x + 48, bb:getWidth(), "... in the corner")
      T.check(bb:getPixel(x + 44, y + 2):getColor8().a < 40 and bb:getPixel(x + 2, y + 44):getColor8().a > 200, "... black above, page below")
      T.rd().hush:toggleBookmark(true)
  end },
  -- "Stay on this page" at the end of a book holds until you leave the page
  { 1, function() T.auto = K().settings().auto_finish; K().settings().auto_finish = false; T.rd().rolling:onGotoPage(T.rd().document:getPageCount()) end },
  { 1, function() T.tap(900, 760) end },
  { 1.5, function() T.eq(T.name(), "hush_finished", "the end of a book: the Finished card"); T.press("Stay on this page") end },
  { 1, function() T.tap(900, 760) end },
  { 1.5, function() T.check(T.name() ~= "hush_finished", "Stay on this page: another tap does not bring the card back", T.name()); T.tap(100, 760) end },
  { 1, function() T.tap(900, 760) end },
  { 1, function() T.tap(900, 760) end },
  { 1.5, function() T.eq(T.name(), "hush_finished", "it comes again when you come back to the end"); T.press("Stay on this page"); K().settings().auto_finish = T.auto; T.rd().rolling:onGotoPage(30) end },
  -- the "KOReader closed while opening" message only after a crash
  { 1, function() G_reader_settings:saveSetting("hush_opening", T.book(1)); T.rd():handleEvent(Event:new("Home")) end },
  { 3, function() T.eq(T.name(), "hush_home", "going Home right after opening a book: no crash message") end },
  -- clearing the search text brings all books back
  { 2, function() T.H():showLibrary() end },
  { 1, function() lib = T.top(); lib.query = "zzz"; lib:reload() end },
  { 1, function() T.eq(T.top().query, "zzz", "a search is on"); lib:askSearch() end },
  { 1, function() T.top():setInputText(""); for _, row in ipairs(T.top().buttons) do for _, b in ipairs(row) do if b.text == "Search" then b.callback() return end end end end },
  { 1, function() T.check(T.top() == lib and lib.query == nil, "an empty search shows all books", lib.query); T.back() end },
  -- a file that was cut off while it was being copied, and an empty one: no blank page
  { 1, function()
      local f = io.open(T.book(1), "rb")
      local all = f:read("*a")
      f:close()
      cut, empty = T.book(1):gsub("[^/]*$", "zz cut.epub"), T.book(1):gsub("[^/]*$", "zz empty.epub")
      f = io.open(cut, "wb") f:write(all:sub(1, math.floor(#all / 2))) f:close()
      io.open(empty, "wb"):close()
      S().openBook(empty)
  end },
  { 1, function() T.check(not T.rd() and T.name() ~= "hush_home", "an empty file: a message", T.name()); UIManager:close(T.top()); S().openBook(cut) end },
  { 1, function() T.check(not T.rd() and T.findButton(T.top(), "Open it anyway"), "half a file: a question"); T.shot("p-damaged"); T.back() end },
  { 1, function() T.check(not T.rd() and not T.findButton(T.top(), "Open it anyway"), "and back where you were"); S().openBook(cut) end },
  { 1, function() T.press("Open it anyway") end },
  { 4, function() T.check(T.rd(), "it opens when you insist"); T.rd():handleEvent(Event:new("Home")); os.remove(cut); os.remove(empty) end },
}
