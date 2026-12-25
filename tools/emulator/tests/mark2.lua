-- Highlight card: where it stands, over the page end, sleep, night, names, no contents, PDF.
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
local Event = require("ui/event")
local function S() return require("hushscreens") end
local function hl() return T.rd().highlight end
local function ann() return T.rd().annotation.annotations end
local function windows() local n = 0; for _, w in ipairs(UIManager._window_stack) do if not w.widget.toast then n = n + 1 end end; return n end
local function card() local t = T.top(); return t and t.name == "hush_mark_card" and t end
local function close() if card() then card():close() end end
local function place()
    local c, n = card(), 0
    local p = c:positions()[1]; local y, h = p[3], p[1]:getSize().h
    for _, b in ipairs(c:boxes()) do n = n + math.max(0, math.min(b.y + b.h, y + h) - math.max(b.y, y)) end
    return c.side, n
end
local steps = {}
local function add(...) for _, s in ipairs({ ... }) do steps[#steps + 1] = s end end
local function step(d, f) add({ d, f }) end
local function drag(x1, y1, x2, y2)
    add({ 0.5, function() T.down(x1, y1) end }, { 0.7, function() T.move((x1 + x2) / 2, (y1 + y2) / 2) end },
        { 0.1, function() T.move(x2, y2) end }, { 0.2, function() T.up() end })
end
local function placed(label, side, free)
    step(0.7, function()
        if not T.check(card() ~= nil, label .. ": card", T.name()) then return end
        local s, n = place()
        if side then T.eq(s, side, label .. ": side") end
        if free then T.eq(n, 0, label .. ": hides nothing") else T.log(label, "side", s, "hidden px", n) end
        T.audit(label, 88); T.shot(label); close()
    end)
end
step(2, function() S().openBook(T.book(3), nil) end)
step(4, function() T.rd().rolling:onGotoPage(30) end)
step(0.8, function() T.base = windows() end)
drag(150, 260, 800, 380); placed("top", "bottom", true)
drag(150, 1180, 800, 1300); placed("bottom", "top", true)
add({ 0.5, function() T.down(100, 260) end }, { 0.8, function() T.move(200, 500) end }, { 0.1, function() T.move(400, 750) end }, { 0.1, function() T.move(600, 950) end }, { 0.1, function() T.move(750, 1100) end }, { 0.1, function() T.move(850, 1200) end }, { 0.1, function() T.move(900, 1262) end }, { 0.2, function() T.up() end }); placed("whole-page", "top", false)
drag(150, 600, 800, 720)
step(0.7, function() UIManager:broadcastEvent(Event:new("ToggleNightMode")) end)
step(0.7, function() T.shot("night"); T.H():onSuspend(); T.H():onResume() end)
step(0.5, function() T.check(card() ~= nil, "card survives sleep"); UIManager:broadcastEvent(Event:new("ToggleNightMode"))
    T.check(T.findButton(T.top(), "Who is this?") == nil, "no Who button for a sentence")
    package.loaded.hushwho = { show = function(_, t) T.who = t end }
    hl().selected_text.text = "\u{201C}Ada Linden,"; card():update() end)
step(0.7, function() T.check(T.findButton(T.top(), "Who is this?") ~= nil, "a name gets Who is this?"); T.audit("who", 88); T.shot("who"); press("Who is this?") end)
step(0.7, function() T.eq(T.who, "Ada Linden", "the name is handed over clean"); T.eq(windows(), T.base, "card gone"); package.loaded.hushwho = nil end)
-- over the end of the page
drag(150, 1150, 800, 1300)
step(0.7, function() T.n = #ann(); press("More...") end)
step(0.5, function() press("Continue on the next page") end)
step(0.7, function() T.shot("continue"); T.check(hl().select_mode, "waiting for the last word"); T.p = T.page(); T.tap(900, 760) end)
step(0.8, function() T.eq(T.page(), T.p + 1, "page turns while waiting"); T.down(400, 400) end)
step(0.9, function() T.up() end)
step(0.9, function() T.check(card() ~= nil, "card after the last word", T.name()); T.shot("continued"); press("Highlight") end)
step(0.7, function() local a; for _, x in ipairs(ann()) do if x.drawer and T.rd().document:getPageFromXPointer(x.pos1) == T.p + 1 and T.rd().document:getPageFromXPointer(x.pos0) == T.p then a = x end end
    T.check(a ~= nil and not a.is_tmp, "one highlight over two pages"); T.eq(#ann(), T.n + 1, "only one was added"); T.eq(windows(), T.base, "nothing left") end)
drag(150, 600, 800, 720)
step(0.7, function() T.rd():handleEvent(Event:new("Home")) end)
step(3, function() T.eq(T.name(), "hush_home", "leaving the book takes the card with it") end)
-- no contents, then PDF
local function extra(name) -- a book from tests/books
    local path = os.getenv("KO_HOME") .. "/books/zz-" .. name
    os.execute(string.format("cp '%s/books/%s' '%s'", os.getenv("HUSH_TESTS_DIR"), name, path))
    return path
end
step(0.3, function() S().openBook(extra("no-contents.epub"), nil) end)
step(3, function() T.closeCards(); T.check(T.rd() and #(T.rd().toc.toc or {}) <= 1, "book without contents"); T.base = windows() end)
drag(150, 500, 800, 600)
step(0.7, function() press("Highlight") end)
step(0.7, function() T.check(#ann() >= 1, "highlight without contents"); T.rd():handleEvent(Event:new("Home")) end)
step(2, function() S().openBook(extra("one-page.pdf"), nil) end)
step(3, function() T.closeCards(); T.base = windows(); T.n = #ann() end)
drag(150, 500, 700, 500)
placed("pdf-new", nil, true)
drag(150, 500, 700, 500)
step(0.7, function() press("Highlight") end)
step(0.7, function() T.eq(#ann(), T.n + 1, "PDF highlight"); T.text = ann()[#ann()].text; local b = hl().view.highlight.visible_boxes[1]
    if T.check(b ~= nil, "PDF highlight is drawn") then local r = hl().view:pageToScreenTransform(1, b.rect) or b.rect; local api = require("hush_touch"); T.tap(math.floor(r.x + r.w / 2), math.floor(r.y + r.h / 2) + api.top) end end)
step(0.8, function() T.check(card() ~= nil, "PDF: saved card", T.name()); T.audit("pdf-saved", 88); T.shot("pdf-saved"); press("Longer") end)
step(0.7, function() T.check(#ann()[#ann()].text > #T.text, "PDF Longer", ann()[#ann()].text); press("Shorter") end)
step(0.7, function() T.eq(ann()[#ann()].text, T.text, "PDF Shorter"); press("Remove") end)
step(0.7, function() T.eq(#ann(), T.n, "PDF Remove"); T.eq(windows(), T.base, "nothing left") end)
T.run(steps)
