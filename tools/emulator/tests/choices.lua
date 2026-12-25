-- Real taps through every kind of choice card and the book details page.
local T = HUSHTEST
local UIManager = require("ui/uimanager")
local function fm() return require("apps/filemanager/filemanager").instance end
local function rd() return require("apps/reader/readerui").instance end
local function top() local s = UIManager._window_stack; return s[#s] and s[#s].widget end
local function H() return fm() and fm().hush or rd().hush end
local function K() return package.loaded["hushkit"] end
local book = T.book(2)
T.run{
  {4, function() H():go("library", top()) end},
  {2, function() T.press("Sort: Recent  \u{25BE}") end},
  {1.5, function() T.log("sort card:", top().name, top().title); T.press("Title") end},
  {2, function() T.log("sort now:", top().sort, K().settings().sort, "first:", top().items[1].title) end},
  {0.5, function() T.press("All books  \u{25BE}") end},
  {1.5, function() T.log("filter card:", top().title); T.shot("ch-01-filter"); T.press("Unread") end},
  {2, function() T.log("filter now:", top().filter, "items", #top().items) end},
  {0.5, function() T.press("Unread  \u{25BE}") end},
  {1.5, function() T.press("All books") end},
  {2, function() T.log("filter back:", top().filter, "items", #top().items) end},
  {0.5, function() H():showDetails(K().book(book), top()) end},
  {2, function() T.log("details:", top().name); T.shot("ch-02-details"); T.press("Mark as finished") end},
  {2, function() T.log("status after mark:", K().book(book).status) end},
  {0.5, function() T.press("Collections") end},
  {1.5, function() T.log("coll card:", top().name, top().title); T.shot("ch-03-collections"); T.press("Favorites") end},
  {1.5, function()
      local RC = require("readcollection")
      local n = 0; for _ in pairs(RC.coll[RC.default_collection_name] or {}) do n = n + 1 end
      T.log("favorites count", n, "card still open:", top().name)
      top():close()
  end},
  {1, function() T.press("Remove from this Kindle\u{2026}") end},
  {1.5, function() T.log("confirm:", top().name); T.press("Cancel") end},
  {1, function() T.log("book still there:", require("libs/libkoreader-lfs").attributes(book, "mode")); top():back() end},
  {1, function() H():go("more", top()) end},
  {1.5, function() H():showPage("ReadingSettings", top()) end},
  {1.5, function()
      local list = top()
      local tappables = {}
      T.log("settings page:", list.name)
      -- open "Page turn taps" via its row text
      list.plugin = list.plugin
      require("hushscreens").choose{ title = "probe", options = { { id = 1, text = "One" } }, on_pick = function(id) T.log("probe picked", id) end }
  end},
  {1, function() T.press("One") end},
  {1.5, function() T.log("after probe:", top().name) end},
  {0.5, function() K().settings().tap_layout = "thirds"; T.press("Page turn taps") end},
  {1.5, function() T.log("tap layout card:", top().title); T.press("Left forward \u{00B7} right back") end},
  {1.5, function() T.eq(K().settings().tap_layout, "lefty", "tap layout chosen"); K().settings().tap_layout = "thirds"; T.press("Kindle & books") end},
  {1.5, function() T.press("Daily reading goal") end},
  {1.5, function() T.log("goal card:", top().title); T.shot("ch-04-goal"); T.press("30 minutes") end},
  {1.5, function() T.eq(K().settings().daily_goal, 30, "goal chosen"); T.press("When the Kindle starts") end},
  {1.5, function() T.press("Open the last book") end},
  {1.5, function() T.eq(G_reader_settings:readSetting("start_with"), "last", "start with the last book"); G_reader_settings:saveSetting("start_with", "filemanager"); K().settings().daily_goal = 20 end},
  {0.5, function() top():back(); H():wifiMenu() end},
  {1.5, function() T.log("wifi card:", top().title, top().info); T.shot("ch-05-wifi"); T.press("Cancel") end},
  {1, function() T.log("after cancel:", top().name) end},
}
