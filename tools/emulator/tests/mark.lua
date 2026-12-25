-- Highlight card: every button, new selection and saved highlight.
local T = HUSHTEST
-- (Real fingers never hit a row at one exact height; the touch filter ignores a "line" that does.)
local jit = 0
local function press(text)
    local b = T.findButton(T.top(), text)
    if not b then return T.log("press: no button", text) end
    jit = (jit + 1) % 7
    return T.tap(b.dimen.x + math.floor(b.dimen.w / 2) + (jit - 3) * 9, b.dimen.y + math.floor(b.dimen.h / 2) + require("hush_touch").top + (jit - 3) * 11)
end
local UIManager = require("ui/uimanager")
local function S() return require("hushscreens") end
local function hl() return T.rd().highlight end
local function ann() return T.rd().annotation.annotations end
local function windows() local n = 0; for _, w in ipairs(UIManager._window_stack) do if not w.widget.toast then n = n + 1 end end; return n end
local function closeAll() while windows() > T.base do UIManager:close(UIManager._window_stack[#UIManager._window_stack].widget) end; hl():clear() end
local function card() local t = T.top(); return t and t.name == "hush_mark_card" and t end
local function hidden()
    local c, n = card(), 0
    local p = c:positions()[1]; local y, h = p[3], p[1]:getSize().h
    for _, b in ipairs(c:boxes()) do n = n + math.max(0, math.min(b.y + b.h, y + h) - math.max(b.y, y)) end
    return n, y, #c:boxes()
end
-- hold at one place, drag to another, let go (panel coordinates)
local function drag(x1, y1, x2, y2)
    return { 0.6, function() T.down(x1, y1) end }, { 0.8, function() T.move((x1 + x2) / 2, (y1 + y2) / 2) end },
        { 0.1, function() T.move(x2, y2) end }, { 0.2, function() T.up() end }
end
local steps = {}
local function add(...) for _, s in ipairs({ ... }) do steps[#steps + 1] = s end end
local function step(d, f) add({ d, f }) end
local function sel() add(drag(150, 600, 800, 720)) end
local function onHighlight() local b = T.rd().document:getScreenBoxesFromPositions(ann()[T.i].pos0, ann()[T.i].pos1, true)[1]
    local api = require("hush_touch"); T.tap(math.floor(b.x + b.w / 2), math.floor(b.y + b.h / 2) + api.top) end

step(2, function() S().openBook(T.book(3), nil) end)
step(5, function() T.rd().rolling:onGotoPage(30) end)
step(1, function() T.base = windows(); T.n = #ann() end)
sel()
step(0.8, function() T.check(card() ~= nil, "dragging over words opens the Hush card", T.name()); local n, y, boxes = hidden()
    T.check(n == 0 and boxes > 0, "the card hides no marked word", boxes, "boxes, card y", y); T.audit("new", 88); T.shot("new") end)
step(0.3, function() press("More...") end)
step(0.8, function() T.audit("more", 88); T.shot("more"); press("Back") end)
step(0.6, function() T.check(T.findButton(T.top(), "Highlight") ~= nil, "Back returns"); T.tap(500, 300) end)
step(0.6, function() T.eq(windows(), T.base, "a tap outside closes the card"); T.check(hl().hold_pos == nil, "and lets go of the words"); T.eq(#ann(), T.n, "nothing was marked"); T.p = T.page(); T.tap(900, 760) end)
step(0.8, function() T.eq(T.page(), T.p + 1, "the next tap turns the page"); T.rd().rolling:onGotoPage(30) end)
sel()
step(0.8, function() press("Highlight") end)
step(0.8, function() T.eq(#ann(), T.n + 1, "Highlight keeps the passage"); T.eq(windows(), T.base, "and the card is gone")
    for i, a in ipairs(ann()) do if a.drawer and T.rd().document:isXPointerInCurrentPage(a.pos0) and (not T.i or a.datetime > ann()[T.i].datetime) then T.i = i end end
    T.text = ann()[T.i].text; onHighlight() end)
step(0.8, function() T.check(card() ~= nil, "tapping a highlight opens the card", T.name()); T.eq((hidden()), 0, "saved: nothing hidden"); T.audit("saved", 88); T.shot("saved"); press("Longer") end)
step(0.8, function() T.check(#ann()[T.i].text > #T.text, "Longer adds a word", ann()[T.i].text); press("Shorter") end)
step(0.8, function() T.eq(ann()[T.i].text, T.text, "Shorter takes it away"); press("Done") end)
step(0.6, function() T.eq(windows(), T.base, "Done closes"); onHighlight() end)
step(0.8, function() press("Note") end)
step(1.2, function() T.eq(T.top().title, "Edit note", "Note opens the note"); T.top():addTextToInput("Compare with chapter two."); press("Save") end)
step(0.8, function() T.eq(ann()[T.i].note, "Compare with chapter two.", "note saved"); closeAll(); onHighlight() end)
step(0.8, function() T.check(card() ~= nil, "a noted highlight opens the same card"); T.audit("noted", 88); T.shot("noted"); press("Remove") end)
step(0.8, function() T.eq(T.name(), "hush_confirm", "removing a noted highlight asks first"); T.shot("remove-ask"); press("Cancel") end)
step(0.6, function() T.eq(#ann(), T.n + 1, "Cancel keeps it"); press("Remove") end)
step(0.8, function() press("Remove") end)
step(0.8, function() T.eq(#ann(), T.n, "Remove removes it"); T.eq(windows(), T.base, "no window left") end)
sel()
step(0.8, function() press("Add note") end)
step(1.2, function() T.eq(T.top().title, "Edit note", "Add note opens the note"); press("Cancel") end)
step(0.8, function() T.eq(#ann(), T.n, "cancelled note leaves no highlight"); closeAll() end)
sel()
step(0.8, function() press("Look up") end)
step(1.2, function() T.check(windows() > T.base and not card(), "Look up opens the dictionary", T.name()); closeAll() end)
sel()
step(0.8, function() press("More...") end)
step(0.5, function() press("Search the book") end)
step(1.5, function() T.check(not card(), "Search runs", T.name()); T.shot("search"); closeAll(); T.rd().document:clearSelection(); T.rd().rolling:onGotoPage(30) end)
step(0.5, function() T.check(hl().hold_pos == nil, "no hold left after search") end)
sel()
step(0.8, function() press("More...") end)
step(0.5, function() press("Wikipedia") end)
step(1.2, function() T.check(not card(), "Wikipedia runs (no Wi-Fi here)", T.name()); closeAll() end)
T.run(steps)
