-- The power button while words are dragged over, and the mark that says Home may have crashed KOReader.
local T = HUSHTEST
local UIManager = require("ui/uimanager")
local Event = require("ui/event")
local time = require("ui/time")
G_reader_settings:makeTrue("night_mode")
local hush = G_reader_settings:readSetting("hush", {}); hush.strips, hush.page_turns = "off", "fast"

local set_at, off_at
local make, del = G_reader_settings.makeTrue, G_reader_settings.delSetting
G_reader_settings.makeTrue = function(this, key)
    if key == "hush_home_starting" then set_at = time.now() end
    return make(this, key)
end
G_reader_settings.delSetting = function(this, key)
    if key == "hush_home_starting" and this:has(key) then off_at = time.now() end
    return del(this, key)
end

local function hl() return T.rd().highlight end
local function ann() return #T.rd().annotation.annotations end
local function card() return T.name() == "hush_mark_card" end
local function sleep() UIManager:broadcastEvent(Event:new("Suspend")); UIManager:broadcastEvent(Event:new("Resume")) end
local page, n
local function hold() T.down(150, 600) end
local function move() T.move(800, 720) end

T.run{
  { 5, function()
      T.eq(T.name(), "hush_home", "Home")
      T.check(set_at, "the start was marked")
      T.check(not G_reader_settings:has("hush_home_starting"), "the mark is off a few seconds after Home was painted")
      local s = set_at and off_at and time.to_s(off_at - set_at)
      T.check(s and s >= 1.9 and s < 5, "... after about two seconds, not at once", s)
      require("hushscreens").openBook(T.book(3), nil) end },
  { 5, function() T.rd().rolling:onGotoPage(30) end },
  { 1, function() page, n = T.page(), ann(); hold() end },
  { 0.8, move },
  { 0.3, function() T.check(hl().hold_pos, "words are being dragged over"); sleep() end },
  { 0.8, function() T.up() end },
  { 0.8, function() T.closeCards() end },
  { 0.5, function() T.check(not hl().hold_pos and not hl().selected_text, "after waking no words are held"); T.tap(900, 760) end },
  { 1, function() T.check(not card(), "no card", T.name()); T.eq(T.page(), page + 1, "the tap turns the page"); T.rd().rolling:onGotoPage(30) end },
  -- the lift is never reported
  { 1, hold }, { 0.8, move },
  { 0.3, sleep },
  { 0.8, function() T.check(not hl().hold_pos, "let go without a lift, too"); T.up() end },
  { 0.5, function() T.closeCards(); T.tap(900, 760) end },
  { 1, function() T.eq(T.page(), page + 1, "and the tap turns the page"); T.rd().rolling:onGotoPage(30) end },
  -- an open card keeps its words
  { 1, hold }, { 0.8, move }, { 0.2, function() T.up() end },
  { 0.8, function() T.check(card(), "the card is open", T.name()); sleep() end },
  { 0.8, function() T.check(card() and hl().selected_text, "it still has its words after waking"); T.press("Highlight") end },
  { 0.8, function() T.eq(ann(), n + 1, "and can keep them"); sleep() end },
  { 0.8, function() T.eq(ann(), n + 1, "a saved highlight stays"); T.check(not card(), "no card left") end },
}
