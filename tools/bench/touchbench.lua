--[[
Touch filter bench: runs KOReader's real input and gesture code plus patches/2-hush-touch.lua on made-up or
recorded contacts, in simulated time, without a screen. Thousands of contacts per second.

  cd <koreader folder> && ./luajit <repo>/tools/bench/touchbench.lua <repo> [scenario.lua | recording.csv ...]

A scenario file returns function(B). B offers (coordinates are the panel's own: x 0-1071, y 0-1447; times in ms):
  B.finger{ at=, x=, y=, size=30, ms=120, to={x,y}, steps=8, want="tap"|"hold"|"swipe"|"any"|false, slot= }
  B.ghost{ at=, x=, y=, size=14, ms=100, to={x,y}, steps=, grow=, slot= }      -- must never cause a gesture
  B.path{ at=, slot=, want=, points={ {dt, x, y, size}, ... , {dt} } }         -- full control; the last entry lifts
  B.wake(at)          the Kindle wakes up           B.reset(at)   KOReader drops its touch state (book loading)
  B.set("light"|"normal"|"firm")                    B.expect(name, cond)       extra checks after the run
  B.run()             -> { fingers_ok, fingers_lost, ghosts_leaked, gestures = {...}, api = the filter's api }
The slot is picked like the panel does it (lowest free one of two); a contact finds no slot when two are down.
]]
local REPO = arg[1]
package.path = "common/?.lua;frontend/?.lua;" .. package.path
package.cpath = "common/?.so;" .. package.cpath
require("setupkoenv")
require("ffi/loadlib")
local ffi = require("ffi")
local C = ffi.C
require("ffi/posix_h"); require("ffi/linux_input_h")
local quiet = { }
for _, n in ipairs{ "dbg", "info", "warn", "err" } do quiet[n] = function() end end
quiet.setLevel = function() end; quiet.levels = {}
package.loaded["logger"] = quiet
local TMP = os.getenv("BENCH_TMP") or "/tmp/touchbench"
os.execute("mkdir -p " .. TMP .. "/hush")
package.loaded["datastorage"] = { getDataDir = function() return TMP end, getSettingsDir = function() return TMP end }
local time = require("ui/time")
local Geom = require("ui/geometry")

local function newWorld(settings)
    local store = settings or {}
    G_reader_settings = {
        readSetting = function(_, k, d) if store[k] == nil then return d end return store[k] end,
        saveSetting = function(_, k, v) store[k] = v end, delSetting = function(_, k) store[k] = nil end,
        isTrue = function(_, k) return store[k] == true end, nilOrTrue = function(_, k) return store[k] == nil or store[k] == true end,
        has = function(_, k) return store[k] ~= nil end, makeTrue = function(_, k) store[k] = true end, flush = function() end,
    }
    for _, m in ipairs{ "device/gesturedetector", "device/input", "hush_touch", "device" } do package.loaded[m] = nil end
    package.loaded["ui/uimanager"] = {
        scheduleIn = function(_, s, fn) table.insert(newWorld_timers, { at = newWorld_now + s * 1000, fn = fn }) end,
        unschedule = function(_, fn) for i = #newWorld_timers, 1, -1 do if newWorld_timers[i].fn == fn then table.remove(newWorld_timers, i) end end end,
    }
    package.loaded["ui/font"] = { getFace = function() return {} end }
    package.loaded["ui/widget/textwidget"] = { new = function() return {} end }
    local Screen = { viewport = nil, scaleByDPI = function(_, px) return math.floor(px * 300 / 160 + 0.5) end, scaleBySize = function(_, px) return px end,
        getWidth = function() return 1072 end, getHeight = function() return 1448 end, setViewport = function(s, v) s.viewport = v end,
        getRotationMode = function() return 0 end, screen_size = { w = 1072, h = 1448 }, getTouchRotation = function() return 0 end,
        DEVICE_ROTATED_UPRIGHT = 0, DEVICE_ROTATED_CLOCKWISE = 1, DEVICE_ROTATED_UPSIDE_DOWN = 2, DEVICE_ROTATED_COUNTER_CLOCKWISE = 3 }
    local Input = require("device/input")
    local GestureDetector = require("device/gesturedetector")
    local input = setmetatable({ main_finger_slot = 0, pen_slot = 4, disable_double_tap = true, timers = {}, event_map = {}, fake_event_set = {} }, { __index = Input })
    input.setTimeout = function(this, slot, ges, cb, origin, delay)
        table.insert(this.timers, { slot = slot, ges = ges, cb = cb, at = time.to_ms(origin + delay) }) end
    input.clearTimeout = function(this, slot, ges) for i = #this.timers, 1, -1 do local t = this.timers[i]; if t.slot == slot and (not ges or t.ges == ges) then table.remove(this.timers, i) end end end
    input.clearTimeouts = function(this) this.timers = {} end
    input.routeStylusEvents = function() end
    input.gestureAdjustHook = function() end
    local dev = { screen = Screen, input = input, isKindle = function() return true end }
    package.loaded["device"] = dev
    input.device = dev
    input.ev_slots = { [0] = { slot = 0 } }; input.cur_slot = 0; Input.newFrame(input)
    input.gesture_detector = GestureDetector:new{ screen = Screen, input = input }
    input.gesture_detector.active_contacts = {}; input.gesture_detector.contact_count = 0; input.gesture_detector.previous_tap = {}
    input.gesture_detector.adjustGesCoordinate = function(_, g) return g end
    dofile(REPO .. "/kindle-root/koreader/patches/2-hush-touch.lua")
    local api = package.loaded["hush_touch"]
    api.no_log = os.getenv("BENCH_LOG") == nil
    api.now = function() return newWorld_now end
    api.canReset = function() return false end -- (B.resets makes them happen)
    return input, api
end

local B, state = {}, nil
function B.new(settings)
    newWorld_timers, newWorld_now = {}, 1000000
    state = { ev = {}, contacts = {}, checks = {}, n = 0 }
    state.input, state.api = newWorld(settings)
    B.api = state.api
    math.randomseed(7)
end
local BASE_T = 1000000
local function add(at, f) state.n = state.n + 1; table.insert(state.ev, { at = at, n = state.n, f = f }) end
function B.path(p)
    local c = { p = p, kind = p.ghost and "ghost" or "finger", want = p.want, points = {} }
    local t = p.at
    for _, q in ipairs(p.points) do t = t + (q[1] or 0); c.points[#c.points + 1] = { t = t, x = q[2], y = q[3], size = q[4] } end
    c.t0, c.t1 = c.points[1].t, c.points[#c.points].t
    table.insert(state.contacts, c)
    return c
end
local function line(o, ghost)
    local pts, n = {}, o.to and (o.steps or 8) or (o.jitter and math.max(2, math.floor((o.ms or 120) / 20)) or 1)
    local ms, size = o.ms or (ghost and 100 or 120), o.size or (ghost and 14 or 30)
    pts[1] = { 0, o.x, o.y, o.grow and math.floor(size / 2) or size }
    if o.grow then pts[#pts + 1] = { math.min(20, ms / 3), o.x, o.y, size } end
    local used = o.grow and math.min(20, ms / 3) or 0
    if n > 1 then
        local dt = (ms - used) / n
        for i = 1, n - 1 do
            local x, y = o.x, o.y
            if o.to then x, y = o.x + (o.to[1] - o.x) * i / (n - 1), o.y + (o.to[2] - o.y) * i / (n - 1) end
            if o.jitter then x, y = x + math.random(-o.jitter, o.jitter), y + math.random(-o.jitter, o.jitter) end
            pts[#pts + 1] = { dt, math.floor(x + 0.5), math.floor(y + 0.5), size }
        end
        pts[#pts + 1] = { dt }
    else
        pts[#pts + 1] = { ms - used }
    end
    return { at = o.at, points = pts, slot = o.slot, want = o.want, ghost = ghost, name = o.name }
end
-- A real finger never lands on exactly the same spot twice: B.finger moves each tap a little (about 6 px, half a
-- millimetre; exact = true: not), away from the strips where it is close to one.
local function wobble(o, salt)
    local h, sum = (o.at or 0) * 31 + o.x * 7 + o.y * 13 + salt * 101 + 17, 0
    for _ = 1, 3 do
        h = (h * 48271) % 2147483647
        sum = sum + math.floor(h / 8) % 13 - 6
    end
    return sum
end
function B.finger(o)
    if not o.to and not o.exact then
        local dx, dy = wobble(o, 1), wobble(o, 2)
        if o.y < 230 then dy = math.abs(dy) elseif o.y > 1270 then dy = -math.abs(dy) end
        o.x, o.y = o.x + (o.x >= 60 and o.x <= 1010 and dx or 0), o.y + dy
    end
    if o.want == nil then
        o.want = o.to and (math.abs(o.to[1] - o.x) >= 70 or math.abs(o.to[2] - o.y) >= 70) and "swipe" or ((o.ms or 120) >= 520 and "hold" or "tap") end
    return B.path(line(o, false))
end
function B.ghost(o) return B.path(line(o, true)) end
function B.wake(at) add(at, function() newWorld_now = BASE_T + at; state.api.wake() end) end
function B.reset(at) add(at, function() state.input:resetState() end) end
function B.set(id) state.api.setSensitivity(id) end
function B.call(at, f) add(at, f) end
function B.expect(name, f) table.insert(state.checks, { name = name, f = f }) end

local tid = 0
local function send(code, value, etype) -- one kernel event, exactly as KOReader's loop would hand it over
    local t = BASE_T + state.t
    local ev = { type = etype or 3, code = code, value = value, time = { sec = math.floor(t / 1000), usec = math.floor((t % 1000) * 1000) } }
    state.input:eventAdjustHook(ev)
    return state.input:handleTouchEv(ev)
end
function B.run()
    local gestures, slots = {}, {}
    local last = {} -- kernel side state per slot: only changes are sent
    local cur_slot = 0
    local function got(list, t)
        for _, e in ipairs(list or {}) do
            local g = e.args and e.args[1] or e
            if g.ges ~= "touch" then gestures[#gestures + 1] = { t = t, ges = g.ges, x = g.pos and g.pos.x or 0, y = (g.pos and g.pos.y or 0) + (state.api.viewport and state.api.top or 0), dir = g.direction } end
        end
    end
    for _, c in ipairs(state.contacts) do
        for i, q in ipairs(c.points) do
            add(q.t, function()
                if i == 1 then
                    local s = c.p.slot
                    if not s then s = not slots[0] and 0 or not slots[1] and 1 or nil end
                    if not s then c.no_slot = true; return end
                    slots[s] = c; c.slot = s; tid = tid + 1; c.tid = tid
                elseif c.no_slot then return end
                local s = c.slot; local l = last[s] or {}; last[s] = l
                if s ~= cur_slot then send(47, s); cur_slot = s end
                if i == 1 then send(57, c.tid) end
                if q.x then
                    local changed = i == 1
                    if l.x ~= q.x then send(53, q.x); l.x = q.x; changed = true end
                    if l.y ~= q.y then send(54, q.y); l.y = q.y; changed = true end
                    if q.size and l.size ~= q.size then send(48, q.size); l.size = q.size; changed = true end
                    if not changed then return end
                else
                    send(57, -1); slots[s] = nil
                end
                got(send(0, 0, 0), state.t)
            end)
        end
    end
    table.sort(state.ev, function(a, b) return a.at == b.at and a.n < b.n or a.at < b.at end)
    local function timers(upto)
        while true do
            local bi, src, bt = nil, nil, upto
            for i, tm in ipairs(state.input.timers) do if tm.at - BASE_T <= bt then bi, src, bt = i, state.input.timers, tm.at - BASE_T end end
            for i, tm in ipairs(newWorld_timers) do if tm.at - BASE_T <= bt then bi, src, bt = i, newWorld_timers, tm.at - BASE_T end end
            if not bi then return end
            local tm = table.remove(src, bi); newWorld_now = BASE_T + bt
            local g = (tm.cb or tm.fn)(); if g and g.ges then got({ { args = { g } } }, bt) end
        end
    end
    for _, e in ipairs(state.ev) do
        timers(e.at); state.t = e.at; newWorld_now = BASE_T + e.at; e.f()
    end
    timers((state.ev[#state.ev] and state.ev[#state.ev].at or 0) + 30000)
    -- Score: every wanted finger gesture must appear during or right after its contact, near it; everything else is a leak.
    local res = { fingers_ok = 0, fingers_lost = 0, ghosts_leaked = 0, extra = 0, lost = {}, leaks = {}, gestures = gestures, api = state.api }
    local MAIN = { tap = "tap", double_tap = "tap", hold = "hold", swipe = "swipe", multiswipe = "swipe" }
    local FOLLOW = { pan = true, pan_release = true, hold_release = true, hold_pan = true }
    for _, c in ipairs(state.contacts) do
        if c.kind == "finger" and c.want then
            local hit
            for _, g in ipairs(gestures) do
                local kind = MAIN[g.ges]
                if not g.used and kind and (c.want == "any" or kind == c.want) and g.t >= c.t0 and g.t <= c.t1 + 700 then
                    local near = false
                    for _, q in ipairs(c.points) do if q.x and math.abs(q.x - g.x) <= 40 and math.abs(q.y - g.y) <= 40 then near = true end end
                    if near then hit = g; break end
                end
            end
            if hit then hit.used = true; res.fingers_ok = res.fingers_ok + 1
            else res.fingers_lost = res.fingers_lost + 1; res.lost[#res.lost + 1] = c end
        end
    end
    for _, g in ipairs(gestures) do
        if not g.used and not FOLLOW[g.ges] then
            local by_finger = false
            for _, c in ipairs(state.contacts) do
                if c.kind == "finger" and g.t >= c.t0 and g.t <= c.t1 + 700 then
                    for _, q in ipairs(c.points) do if q.x and math.abs(q.x - g.x) <= 40 and math.abs(q.y - g.y) <= 40 then by_finger = true end end
                end
            end
            if by_finger then res.extra = res.extra + 1 else res.ghosts_leaked = res.ghosts_leaked + 1; res.leaks[#res.leaks + 1] = g end
        end
    end
    for _, ck in ipairs(state.checks) do local ok, r = pcall(ck.f, res); res.checks = res.checks or {}; res.checks[#res.checks + 1] = { ck.name, ok and r } end
    return res
end
--- Loads a recording (GhostLab "R" or lab "E" csv). Contacts that begin inside the page are fingers, the rest ghosts.
function B.recording(path)
    local slot, slots, first = 0, {}, nil
    local function flush(s, t) local c = slots[s]; if c and #c.points > 0 then c.points[#c.points + 1] = { t - c.last }; B.path(c) end; slots[s] = nil end
    local val = {}
    for l in io.lines(path) do
        local k, a, b, ty, co, v = l:match("^([RE]),([%d.]+),([%d.-]+),([%d-]+),([%d-]+),?([%d-]*)")
        local t
        if k == "R" then t, ty, co, v = tonumber(b), tonumber(ty), tonumber(co), tonumber(v)
        elseif k == "E" then local p = {}; for w in l:gmatch("[^,]+") do p[#p + 1] = w end; t, ty, co, v = tonumber(p[2]), tonumber(p[3]), tonumber(p[4]), tonumber(p[5]) end
        if t then
            first = first or t; local ms = (t - first) * 1000; val[slot] = val[slot] or {}
            if ty == 3 and co == 47 then slot = v; val[slot] = val[slot] or {}
            elseif ty == 3 and co == 57 then
                if v >= 0 then flush(slot, ms); slots[slot] = { at = ms, slot = slot, points = {}, last = ms, id = v } else flush(slot, ms) end
            elseif ty == 3 and co == 53 then val[slot].x = v elseif ty == 3 and co == 54 then val[slot].y = v elseif ty == 3 and co == 48 then val[slot].size = v
            elseif ty == 0 then for s, c in pairs(slots) do local w = val[s]
                if w and w.x and w.y and (#c.points == 0 or c.px ~= w.x or c.py ~= w.y or c.ps ~= w.size) then
                    c.points[#c.points + 1] = { ms - c.last, w.x, w.y, w.size }; c.last, c.px, c.py, c.ps = ms, w.x, w.y, w.size end end end
        end
    end
    for _, c in ipairs(state.contacts) do local q = c.points[1]; local inside = q.y >= 168 and q.y < 1344
        c.kind = inside and "finger" or "ghost"; c.want = nil end
end

local function report(name, r)
    local bad = 0
    for _, ck in ipairs(r.checks or {}) do if not ck[2] then bad = bad + 1; print("   CHECK FAILED: " .. ck[1]) end end
    local ok = r.fingers_lost == 0 and r.ghosts_leaked == 0 and bad == 0
    print(string.format("%s  %-40s fingers %d/%d  leaked %d  extra %d", ok and "ok  " or "FAIL", name, r.fingers_ok, r.fingers_ok + r.fingers_lost, r.ghosts_leaked, r.extra))
    for i = 1, math.min(6, #r.lost) do local c = r.lost[i]; print(string.format("      lost %s at t=%d x=%d y=%d size=%s ms=%d%s", tostring(c.want), c.t0, c.points[1].x, c.points[1].y, tostring(c.points[1].size), c.t1 - c.t0, c.no_slot and " (panel had no free slot)" or "")) end
    for i = 1, math.min(6, #r.leaks) do local g = r.leaks[i]; print(string.format("      leaked %s at t=%d x=%d y=%d", g.ges, g.t, g.x, g.y)) end
    return ok
end
B.report = report

local all_ok = true
for i = 2, #arg do
    local f = arg[i]
    if f:match("%.csv$") then
        B.new(); B.recording(f); local r = B.run()
        local by = {}; for _, g in ipairs(r.gestures) do by[g.ges] = (by[g.ges] or 0) + 1 end
        local s = {}; for k, v in pairs(by) do s[#s + 1] = k .. "=" .. v end; table.sort(s)
        print(f:match("[^/]+$"), "contacts", #state.contacts, "gestures:", table.concat(s, " "))
        local st = {}; for k, v in pairs(r.api.stats) do if k ~= "since" then st[#st + 1] = k .. "=" .. v end end; table.sort(st); print("   filter:", table.concat(st, " "))
        for _, g in ipairs(r.gestures) do if g.ges ~= "pan" and g.ges ~= "hold_pan" then io.write(string.format("   %.1fs %s %d,%d;", g.t / 1000, g.ges, g.x, g.y)) end end; print()
    else
        local list = dofile(f)
        if type(list) == "function" then list = { { f:match("([^/]+)%.lua$"), list } } end
        for _, sc in ipairs(list) do
            B.new(sc.settings); sc[2](B)
            local ok = report(sc[1], B.run())
            all_ok = all_ok and ok
        end
    end
end
if #arg >= 2 then os.exit(all_ok and 0 or 1) end
return B
