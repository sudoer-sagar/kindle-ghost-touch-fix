-- Looked-up words are kept ("My words"), a second look-up opens nothing over the answer, and Home after the last page.
local T = HUSHTEST
local function K() return require("hushkit") end
local function S() return require("hushscreens") end
local function count(word)
    local SQ3 = require("lua-ljsqlite3/init")
    local db = SQ3.open(require("datastorage"):getSettingsDir() .. "/vocabulary_builder.sqlite3")
    local n = tonumber(db:rowexec("SELECT count(*) FROM vocabulary WHERE word = '" .. word .. "'"))
    db:close()
    return n
end
local was, top, saved
T.run{
  { 3, function()
      local b = K().book(T.book(3)); was = { b.status, b.pct, G_reader_settings:readSetting("lastfile"), b.series }
      b.status, b.pct, b.series = "complete", 1, nil
      G_reader_settings:saveSetting("lastfile", b.path); saved = K().settings().filter
      T.H():showHome() end },
  { 1.5, function()
      T.check(not T.findButton(T.top(), "Continue"), "a finished book: no Continue on Home")
      T.check(T.findButton(T.top(), "Choose your next book"), "a finished book: the way to the next one"); T.audit("home-finished"); T.shot("p-home-finished")
      T.press("Choose your next book") end },
  { 1.5, function()
      T.eq(T.name(), "hush_library", "it opens the library"); T.eq(T.top().filter, "unread", "with the unread books"); T.eq(K().settings().filter, saved, "the reader's own filter stays")
      local b = K().book(T.book(3)); b.status, b.pct, b.series = "complete", 0.4, was[4]; T.H():showHome() end },
  { 1.5, function()
      T.check(T.findButton(T.top(), "Continue"), "finished once, being read again: Continue")
      local b = K().book(T.book(3)); b.status, b.pct = was[1], was[2]; G_reader_settings:saveSetting("lastfile", was[3])
      S().openBook(T.book(1), nil) end },
  { 5, function()
      T.check(T.rd() and T.rd().vocabbuilder, "the vocabulary builder is there")
      T.rd().vocabbuilder:onWordLookedUp("harbour", "A Test"); T.eq(count("harbour"), 1, "a looked-up word is kept")
      top = T.top(); T.rd().vocabbuilder:onWordLookedUp("harbour", "A Test") end },
  { 0.5, function()
      T.check(T.top() == top, "looked up again: no window over the answer"); T.eq(count("harbour"), 1, "it is in the list once")
      local seen; local w = require("ui/widget/infomessage"):new{ text = "x" }; require("ui/uimanager"):show(w); seen = T.top() == w; require("ui/uimanager"):close(w)
      T.check(seen, "windows open as before")
      T.H():showVocabulary() end },
  { 2, function() T.check(T.top() ~= top and not (T.top().text or ""):find("turned off"), "My words opens"); T.shot("p-my-words") end },
}
