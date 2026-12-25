-- Home, Library and book details: everything fits, everything can be tapped. Pictures p-*.png.
local T = HUSHTEST
local UIManager = require("ui/uimanager")
local Event = require("ui/event")
local function K() return require("hushkit") end
local function S() return require("hushscreens") end
local function R() return require("hushreader") end
T.run{
  { 4, function() T.eq(T.name(), "hush_home", "starts on Home") end }, T.show("home"),
  T.go(function() T.H():go("library", T.top()) end), T.show("library-list"),
  T.go(function() local l = T.top(); l.view = "grid"; l:reload(true, true) end), T.show("library-covers"),
  T.go(function() local l = T.top(); l.view = "list"; l.mode = "authors"; l:reload() end), T.show("library-authors"),
  T.go(function() local l = T.top(); T.press(l.items[1].name) end), T.show("library-author"),
  T.go(function() T.check(T.top().group ~= nil, "an author opens"); T.press("\u{2039} Back") end),
  T.go(function() T.check(T.top().group == nil and T.top().mode == "authors", "Back returns to the authors"); local l = T.top(); l.mode = "series"; l:reload() end), T.show("library-series"),
  T.go(function() local l = T.top(); l.mode = "collections"; l:reload() end), T.show("library-collections"),
  T.go(function() local l = T.top(); l.mode = "books"; l:reload(); l:pickSort() end), T.show("card-sort"),
  T.go(function() T.back(); T.top():pickFilter() end), T.show("card-filter"),
  T.go(function() T.back(); T.H():showDetails(K().book(T.book(3)), T.top()) end), T.show("details"),
  T.go(function() T.press("Collections") end), T.show("card-collections"),
  T.go(function() T.back(); T.press("Remove from this Kindle\u{2026}") end), T.show("card-remove"),
  T.go(function() T.eq(T.name(), "hush_confirm", "removing asks first"); T.press("Cancel") end),
  T.go(function() T.eq(T.name(), "hush_details", "Cancel keeps the book"); T.back() end),
  T.go(function() S().choose{ title = "Many", options = (function() local o = {}; for i = 1, 23 do o[i] = { id = i, text = "Collection number " .. i } end; return o end)(), on_pick = function(id) T.picked = id end } end),
  T.show("card-many"),
  T.go(function() T.press("More\u{2026}") end), T.show("card-many-2"),
  T.go(function() T.press("Collection number " .. tostring((T.top().page - 1) * 0 + 12)); end),
  T.go(function() T.eq(T.picked, 12, "a choice on the second page works") end),
}
