-- Press and hold on a word, in real time and through the touch filter: look it up, and mark a sentence.
local T = HUSHTEST
local UIManager = require("ui/uimanager")
local time = require("ui/time")
local function S() return require("hushscreens") end
local wx, wy
-- the middle of a word on the page: the panel's position of the first word box KOReader finds near the centre
local function word(x, y)
    local d = T.rd().document
    local api = require("hush_touch")
    for dy = 0, 200, 12 do
        for dx = 0, 300, 20 do
            local w = d:getWordFromPosition(T.rd().view:screenToPageTransform({ x = x + dx, y = y + dy }), true)
            if w and w.word and #w.word > 4 and w.sbox then return w.sbox.x + math.floor(w.sbox.w / 2), w.sbox.y + math.floor(w.sbox.h / 2) + (api.viewport and api.top or 0), w.word end
        end
    end
end
local function names() local t = {}; for _, w in ipairs(UIManager._window_stack) do t[#t + 1] = w.widget.name or w.widget.id or "?" end; return table.concat(t, ",") end
local before
T.run{
  { 3, function() S().openBook(T.book(1), nil) end },
  { 5, function() T.rd().rolling:onGotoPage(12) end },
  { 2, function() local w; wx, wy, w = word(400, 500); T.check(wx, "there is a word on the page", w, wx, wy); before = #UIManager._window_stack
      local hl = T.rd().highlight
      local on_hold = hl.onHold
      hl.onHold = function(...) T.held = T.held or time.to_ms(time.now() - T.t0); return on_hold(...) end
      T.t0 = time.now(); T.down(wx, wy) end },
  { 0.25, function() end }, -- (the emulator only comes back here once KOReader's own hold timer has gone off)
  { 0.6, function() T.check(T.rd().highlight.hold_pos ~= nil and T.rd().highlight.selected_text ~= nil, "held: the word is marked", T.rd().highlight.selected_text and T.rd().highlight.selected_text.text)
      T.check(T.held and T.held >= 450 and T.held <= 750, "a hold begins after half a second", T.held); T.up() end },
  { 1.5, function() T.check(#UIManager._window_stack > before, "let go: it is looked up", names()); T.shot("hold-word")
      while #UIManager._window_stack > before do UIManager:close(UIManager._window_stack[#UIManager._window_stack].widget) end
      T.rd().highlight:clear() end },
  { 1.5, function() T.down(wx, wy) end },
  { 0.8, function() T.move(wx + 100, wy + 60) end },
  { 0.2, function() T.move(math.min(1000, wx + 220), wy + 120) end },
  { 0.3, function() local s = T.rd().highlight.selected_text; T.check(s and s.text and s.text:find("%s"), "dragging marks more than one word", s and s.text and #s.text); T.up() end },
  { 1.5, function() T.check(#UIManager._window_stack > before, "let go: the highlight menu opens", names()); T.shot("hold-sentence")
      while #UIManager._window_stack > before do UIManager:close(UIManager._window_stack[#UIManager._window_stack].widget) end
      T.rd().highlight:clear() end },
  { 1, function() T.p = T.page(); T.tap(900, 760) end },
  { 1, function() T.eq(T.page(), T.p + 1, "a tap afterwards still turns the page") end },
  -- a resting thumb at the edge while a word is held
  { 1, function() T.down(8, 900, 1) end },
  { 1.2, function() T.down(wx, wy, 0) end },
  { 0.9, function() T.check(T.rd().highlight.selected_text ~= nil, "a resting thumb does not stop a hold"); T.up(0) end },
  { 1, function() T.up(1) end },
  { 1, function() while #UIManager._window_stack > before do UIManager:close(UIManager._window_stack[#UIManager._window_stack].widget) end; T.rd().highlight:clear(); T.p = T.page(); T.tap(900, 760) end },
  { 1, function() T.eq(T.page(), T.p + 1, "and page turns go on") end },
}
