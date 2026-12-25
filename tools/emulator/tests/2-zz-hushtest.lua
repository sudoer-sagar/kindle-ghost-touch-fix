-- Emulator-only test driver: runs the Lua file named by $HUSH_TEST after startup.
local script = os.getenv("HUSH_TEST")
if not script or script == "" then return end
local UIManager = require("ui/uimanager")
local logger = require("logger")
local T = {}
T.shots = os.getenv("HUSH_SHOTS") or "/tmp"
local Device = require("device")
local Screen = Device.screen
local time = require("ui/time")
function T.log(...) local t = {...}; for i = 1, select("#", ...) do t[i] = tostring(t[i]) end; io.stderr:write("HUSHTEST ", table.concat(t, " "), "\n") end
function T.shot(name)
    UIManager:forceRePaint()
    local bb = Screen.full_bb or Screen.bb
    bb:writePNG(T.shots .. "/" .. name .. ".png")
    T.log("shot", name)
end
local function ev(typ, code, value, t)
    return { type = typ, code = code, value = value, time = { sec = math.floor(t / 1e6), usec = t % 1e6 } }
end
-- Inject one raw multitouch frame list through the real input pipeline (adjust hooks + touch handler + gesture dispatch).
function T.raw(events)
    local out = {}
    for _, e in ipairs(events) do
        Device.input:eventAdjustHook(e)
        local r = Device.input:handleTouchEv(e)
        if r then for _, g in ipairs(r) do table.insert(out, g); UIManager:sendEvent(g) end end
    end
    return out
end
local C = { EV_SYN = 0, EV_ABS = 3, SYN_REPORT = 0, SLOT = 47, MAJOR = 48, X = 53, Y = 54, TID = 57 }
T.C = C
local tid = 100
-- physical-screen coordinates (like the real panel); returns after lift. dur in ms. T.size: the contact's size
-- as the panel reports it (30 is an ordinary fingertip).
T.size = 30
function T.touch(x, y, dur, x2, y2, slot)
    slot = slot or 0; tid = tid + 1
    local t = time.to_us(time.now())
    local g = {}
    local function add(list) for _, x in ipairs(T.raw(list)) do table.insert(g, x) end end
    add{ ev(3, C.SLOT, slot, t), ev(3, C.TID, tid, t), ev(3, C.MAJOR, T.size, t), ev(3, C.X, x, t), ev(3, C.Y, y, t), ev(0, 0, 0, t) }
    if x2 then
        for i = 1, 6 do
            local tt = t + i * dur * 1000 / 7
            add{ ev(3, C.SLOT, slot, tt), ev(3, C.X, math.floor(x + (x2 - x) * i / 6), tt), ev(3, C.Y, math.floor(y + (y2 - y) * i / 6), tt), ev(0, 0, 0, tt) }
        end
    end
    local te = t + dur * 1000
    add{ ev(3, C.SLOT, slot, te), ev(3, C.TID, -1, te), ev(0, 0, 0, te) }
    local names = {}
    for _, e in ipairs(g) do table.insert(names, e.args and e.args[1] and e.args[1].ges or "?") end
    T.log("touch", x, y, x2 or "", y2 or "", "->", #g > 0 and table.concat(names, ",") or "nothing")
    return g
end
-- (Nobody hits the same pixel twice in a row, and the filter knows that: a second tap at one place lands beside it.)
local WOBBLE = { { 0, 0 }, { 5, -3 }, { -4, 6 }, { 7, 3 }, { -6, -5 }, { 2, 8 }, { -8, 1 }, { 4, -7 }, { -2, 4 }, { 8, -1 }, { -5, 9 } }
local tap_x, tap_y, tap_n = nil, nil, 0
function T.tap(x, y)
    tap_n = x == tap_x and y == tap_y and tap_n % #WOBBLE + 1 or 1
    tap_x, tap_y = x, y
    return T.touch(x + WOBBLE[tap_n][1], y + WOBBLE[tap_n][2], 120)
end
-- A finger in real time: down now, up whenever the test says so (for press-and-hold).
function T.down(x, y, slot)
    tid = tid + 1
    local t = time.to_us(time.now())
    T.raw{ ev(3, C.SLOT, slot or 0, t), ev(3, C.TID, tid, t), ev(3, C.MAJOR, T.size, t), ev(3, C.X, x, t), ev(3, C.Y, y, t), ev(0, 0, 0, t) }
end
function T.move(x, y, slot)
    local t = time.to_us(time.now())
    T.raw{ ev(3, C.SLOT, slot or 0, t), ev(3, C.X, x, t), ev(3, C.Y, y, t), ev(0, 0, 0, t) }
end
function T.up(slot)
    local t = time.to_us(time.now())
    T.raw{ ev(3, C.SLOT, slot or 0, t), ev(3, C.TID, -1, t), ev(0, 0, 0, t) }
end
-- Books in the emulator library ($KO_HOME/books), sorted by file name. T.book(n) gives the n-th one.
function T.books()
    local lfs = require("libs/libkoreader-lfs")
    local dir = (os.getenv("KO_HOME") or ".") .. "/books"
    local list = {}
    for f in lfs.dir(dir) do
        if f:match("%.epub$") then table.insert(list, dir .. "/" .. f) end
    end
    table.sort(list)
    return list
end
function T.book(n) return T.books()[n or 1] end
function T.quit()
    if T.passed + T.failed > 0 then T.log("RESULT", T.failed == 0 and "PASS" or "FAIL", T.passed, "passed,", T.failed, "failed") end
    T.log("quit")
    UIManager:nextTick(function() UIManager:quit() end)
end
-- Checks: every test should say what it expects, so that a run ends in PASS or FAIL.
T.passed, T.failed = 0, 0
function T.check(ok, what, ...)
    if ok then T.passed = T.passed + 1 else T.failed = T.failed + 1 end
    T.log(ok and "ok  " or "FAIL", what, ...)
    return ok
end
function T.eq(got, want, what) return T.check(got == want, what, got == want and "" or ("got " .. tostring(got) .. ", wanted " .. tostring(want))) end
function T.fm() return require("apps/filemanager/filemanager").instance end
function T.rd() return require("apps/reader/readerui").instance end
function T.H() return T.fm() and T.fm().hush or T.rd() and T.rd().hush end
function T.page() local r = T.rd(); return r and r.document and r.document:getCurrentPage() end
function T.name() local t = T.top(); return t and (t.name or t.text or "?") end
-- Everything that can be tapped on the top page or card must be on the screen and big enough for a finger.
function T.audit(label, min_h)
    local W, H = Screen:getWidth(), Screen:getHeight()
    UIManager:forceRePaint()
    local root, seen, n, bad = T.top(), {}, 0, {}
    local function walk(w, depth)
        if type(w) ~= "table" or depth > 60 or seen[w] then return end
        seen[w] = true
        local d = w.dimen
        if w.callback and d and d.w and w ~= root and w.enabled ~= false then
            n = n + 1
            if d.x < 0 or d.y < 0 or d.x + d.w > W or d.y + d.h > H then
                bad[#bad + 1] = string.format("off screen %s (%d,%d %dx%d)", tostring(w.text or w.name or "?"), d.x, d.y, d.w, d.h)
            elseif d.h < (min_h or 56) or d.w < 56 then
                bad[#bad + 1] = string.format("small %s (%d,%d %dx%d)", tostring(w.text or w.name or "?"), d.x, d.y, d.w, d.h)
            end
        end
        for _, c in ipairs(w) do walk(c, depth + 1) end
        if w.frame then walk(w.frame, depth + 1) end
    end
    walk(root, 0)
    local content = root and root[1] and root[1][1]
    local ch = content and content.getSize and content:getSize().h or 0
    if root and root.full_h and ch > root.full_h then bad[#bad + 1] = string.format("content %d is taller than the page %d", ch, root.full_h) end
    if root and root.region then
        local r = root:region()
        if r.x < 0 or r.y < 0 or r.x + r.w > W or r.y + r.h > H then bad[#bad + 1] = string.format("card %d,%d %dx%d leaves the screen", r.x, r.y, r.w, r.h) end
    end
    T.check(#bad == 0, "layout " .. label, n, "targets", table.concat(bad, "; "))
end
-- Shorthands for steps: T.go(fn) does something, T.show(label) then checks the layout and takes a picture.
function T.go(fn) return { 0.3, fn } end
function T.show(label) return { 1.1, function() T.audit(label); T.shot("p-" .. label) end } end
function T.back() local w = T.top(); if w.back then w:back() elseif w.close then w:close() end end
function T.closeCards() -- closes everything above the reader or the page
    local st = UIManager._window_stack
    for i = #st, 1, -1 do
        local w = st[i].widget
        if w.name and w.name:match("^hush_") and w.region then w:close() end
    end
end
-- taps in the coordinates widgets use (the safe area)
function T.stap(x, y) local ok, api = pcall(require, "hush_touch"); return T.tap(x, y + (ok and api.viewport and api.top or 0)) end
-- run steps: list of {delay_s, fn}
function T.run(steps)
    local i = 0
    local function nxt()
        i = i + 1
        local s = steps[i]
        if not s then return T.quit() end
        UIManager:scheduleIn(s[1], function()
            local ok, err = xpcall(s[2], debug.traceback)
            if not ok then T.log("STEP", i, "FAILED", err) end
            nxt()
        end)
    end
    nxt()
end
_G.HUSHTEST = T
local ok, err = xpcall(function() dofile(script) end, debug.traceback)
if not ok then T.log("script load FAILED", err) end
-- (appended) find a Button by its text in the top window and tap its centre through the real touch pipeline
function T.top() local s = require("ui/uimanager")._window_stack; return s[#s] and s[#s].widget end
function T.findButton(root, text)
    -- a Button with this text, or the nearest tappable widget (Tappable list row, tile) around a text with it
    local found
    local seen = {}
    local function walk(w, depth, tap)
        if found or type(w) ~= "table" or depth > 60 or seen[w] then return end
        seen[w] = true
        if w.callback and w.dimen then tap = w end
        if w.text == text and tap and tap.dimen then found = tap; return end
        for _, c in ipairs(w) do walk(c, depth + 1, tap) end
        if w.frame then walk(w.frame, depth + 1, tap) end
    end
    walk(root, 0, nil)
    return found
end
function T.press(text)
    local b = T.findButton(T.top(), text)
    local stack = require("ui/uimanager")._window_stack
    for i = #stack, 1, -1 do -- (a message that goes away by itself doesn't stop a finger either)
        if b or not stack[i].widget.toast then break end
        b = stack[i - 1] and T.findButton(stack[i - 1].widget, text)
    end
    if not b then T.log("press: no button", text); return end
    local ok, api = pcall(require, "hush_touch")
    local off = (ok and api.viewport) and api.top or 0
    local x = b.dimen.x + math.floor(b.dimen.w / 2)
    local y = b.dimen.y + math.floor(b.dimen.h / 2) + off
    T.log("press", text, "at", x, y)
    return T.tap(x, y)
end
