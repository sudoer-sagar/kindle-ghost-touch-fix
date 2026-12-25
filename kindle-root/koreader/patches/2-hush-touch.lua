--[[
Hush touch layer v3 (KOReader user patch, "late" stage) for a Kindle Paperwhite with ghost touches.

What the measurements on this Kindle show (details in docs/ghost-touch-shield.md):
  - The panel has 26 sensor lines from top to bottom. The first three (y 0 to 167) are dead: they give no
    signal, float, and make big ghosts exactly on their centre line, y = 74. A finger can't be sensed there.
  - The last two lines (y 1336 to 1447) are weak and make small ghosts at y 1377 to 1445.
  - The panel can only follow two contacts. Two ghosts at the edges hide every real finger.
  - Ghosts come in bursts, often just after the panel was switched on (that is: after every wake).

1. Safe area. KOReader's screen is shrunk to the part of the panel that works, using KOReader's own
   viewport support. Every screen, menu, dialog and keyboard is laid out inside it. The two strips above
   and below can only show text (see paintStrip), and contacts that begin there are ignored.
2. Contact filter. KOReader's gesture detector only ever sees contacts that pass:
     starts in a strip                               -> ignored until it lifts (but a swipe up from the lower
                                                        edge counts from where it is well inside the page)
     weaker than a finger has to be at that place    -> watched; counts as a touch the moment it gets
                                                        strong enough, and is dropped if it never does
     a second contact while a finger is down         -> waits; a tap made with it still counts when the
                                                        first finger is gone (fast typing), and it takes
                                                        over from a contact that only sits there
     a tap shorter than 40 ms                        -> ignored (70 ms during a burst)
     sliding along one exact sensor line near an edge-> released
     leaping from the page into a strip              -> the finger has lifted, its gesture is finished
     frozen in one place for 20 s                    -> released
     taps at exactly one height, all over the width  -> a line that begins to fail: ignored for a while
   "Strong enough" depends on the place and the moment: a base value (Settings > Ghost-touch shield >
   Sensitivity), more near the strips, just after waking and during a burst, and always clearly more than
   the ghosts seen at that place in the last minutes. Nothing is blocked for good: places heal in minutes.
3. Panel settings. The touch chip gets higher thresholds, the ones its maker uses while a noisy charger is
   connected, so ghosts don't become a contact at all and the panel stays free for fingers. (Measured on this
   Kindle, 5 s at a time: 7 ghosts in 145 s with the chip's own 78, 6 in 110 s with 108, 1 in 110 s with 117,
   none in 255 s with 126.) Should ghosts turn up on the dead lines again, the threshold goes up a step by
   itself. The chip forgets all this at every power-up, so it is checked and sent again after each wake.
4. Panel reset. When ghosts pile up, get stuck, or occupy the panel (it can only follow two contacts, so
   two ghosts hide a real finger), the touch chip is switched off and on again, which makes it measure the
   screen afresh. This is what the Kindle itself does at every sleep and wake. It takes a quarter of a
   second and nothing on the screen changes.
5. Flight recorder. One line per contact goes to koreader/hush/touchlog.csv (positions, sizes, times and
   the verdict; nothing else, and it never leaves the Kindle), so the filter can be tuned on real days.

Settings (settings.reader.lua): hush_touch = { top = 168, bottom = 104, safe_area = true, sensitivity = "normal" }
The shield is on at every start; Hush's Settings can pause it until the next start only.
Emergency off switch: create an empty file koreader/hush-off from the PC.
Other code reaches this layer through require("hush_touch").
]]

local DataStorage = require("datastorage")
local lfs = require("libs/libkoreader-lfs")
if lfs.attributes(DataStorage:getDataDir() .. "/hush-off", "mode") then
    return
end

local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local GestureDetector = require("device/gesturedetector")
local TextWidget = require("ui/widget/textwidget")
local logger = require("logger")
local time = require("ui/time")

local Screen = Device.screen
local input = Device.input
local cfg = G_reader_settings:readSetting("hush_touch") or {}

local native = Screen.screen_size or { w = Screen:getWidth(), h = Screen:getHeight() }
local PW, PH = native.w, native.h
local abs, max, min, floor = math.abs, math.max, math.min, math.floor

local api = {
    version = 3,
    PW = PW,
    PH = PH,
    top = cfg.top or floor(PH * 168 / 1448 + 0.5),
    bottom = cfg.bottom or floor(PH * 104 / 1448 + 0.5),
    enabled = true, -- always on at start; pausing it lasts one session (cfg.enabled is ignored on purpose)
    viewport = nil,
    sensitivity = cfg.sensitivity or "normal",
    stats = { passed = 0, band = 0, weak = 0, slide = 0, multi = 0, short = 0, stuck = 0,
        orphan = 0, desync = 0, recovered = 0, storms = 0, resets = 0, since = os.time() },
}
package.loaded["hush_touch"] = api

-- 1. Safe area ------------------------------------------------------------------------------------
if cfg.safe_area ~= false and (api.top > 0 or api.bottom > 0) then
    if Screen.viewport then
        logger.warn("Hush: this device already uses a viewport, safe area not applied")
    else
        local vp = Geom:new{ x = 0, y = api.top, w = PW, h = PH - api.top - api.bottom }
        -- KOReader comes back the way it was closed. The safe area is measured on the upright panel: built on a
        -- screen that is already turned, it would lie in the wrong place, in landscape even outside the memory.
        local turned = Screen:getRotationMode()
        if turned ~= 0 then Screen:setRotationMode(0) end
        -- KOReader flashes the whole panel white here. That is left out: what is on the panel stays there until the
        -- first page is ready, and that one flashes the whole panel anyway. (Every refresh waits for the one before.)
        local flash = rawget(Screen, "refreshFullImp")
        Screen.refreshFullImp = function() end
        local ok, err = pcall(Screen.setViewport, Screen, vp)
        Screen.refreshFullImp = flash
        if not ok then error(err, 0) end
        Device.viewport = vp
        if api.top > 0 then
            -- Runs after the device's own touch fix-ups, so coordinates become viewport-relative.
            input:registerEventAdjustHook(input.adjustTouchTranslate, { x = 0, y = -api.top })
        end
        api.viewport = vp
        if Screen.full_bb then Screen.full_bb:fill(Blitbuffer.COLOR_WHITE) end
        if turned ~= 0 then Screen:setRotationMode(turned) end
    end
end

-- What goes to the screen. A refresh of the whole safe area is widened to the whole panel when it flashes
-- (so the strips don't keep old traces) or when a strip was redrawn and waits for it. (UIManager keeps its own
-- references to the outer refresh functions; these inner ones get panel coordinates.)
--
-- Two ways to show things, the reader chooses ("Performance mode"):
--  ON (api.quick): text and menus appear with the fast black-and-white refresh (a quarter of a second, nothing
--    waits), and a gentle one follows in the background and smooths the letters. No page turn, menu or card flashes,
--    whatever KOReader's own settings for a flash say. (Opening and leaving a book does, once: that takes a moment
--    anyway, and the book begins on a clean page.) Faint marks of earlier pages can stay: after the fast refresh the
--    panel takes old letters for white already, so the gentle one has nothing to remove. Pictures and covers get the
--    gentle one at once. Dark mode is the same.
--  OFF: every new view (a page, a tab, a card that opens or closes) appears with the one refresh that drives every
--    dot of the panel (a short flash, half a second), so nothing of the earlier view is left. Small changes in place
--    (a step of the light, a tick, a marked word, a message) stay gentle, otherwise the screen would blink under the
--    finger; the area they touched is cleaned once when things have calmed down, or together with the next new view.
local REFINE_CALM_S, REFINE_FLIP_S = 0.3, 1.0 -- how long after; later while somebody leafs through the book, so
local FLIPPING_MS = 2500                      -- that the gentle refresh is not in the way of the next page
local SETTLE_MS = 1500        -- calm for this long: clean what was changed in place
local SETTLE_GAP_MS = 10000   -- something keeps changing by itself (a transfer): not more often than this
local SETTLE_MIN = 0.006      -- smaller than this part of the panel (a tick, a marked word): with the next new view
local WHOLE = 0.5             -- larger than this: the whole panel, with the strips
local RIM = 8                 -- a card is cleaned with this much around it, so that no trace of its frame stays
local PAGE_MS = 1000          -- a flash that comes this soon after a page turn belongs to it
local waiting = api.viewport and { top = true, bottom = true } or {} -- [which] = a strip was drawn but not refreshed yet
local ok_ui, UIManager = pcall(require, "ui/uimanager")
if not ok_ui then UIManager = nil end
local inner_partial, inner_full, inner_ui
local rough             -- the area shown with the fast refresh only, so far: { x0, y0, x1, y1 }
local image_t = -math.huge
local turn_t, flipping = -math.huge, false
local opening = false   -- a book is about to be shown: this one flash comes in Performance mode too
local scene             -- a new view is about to be painted: "screen" (all of it), "card", "closed" (a card went away)
local pending           -- its area: { x0, y0, x1, y1, dither }
local held              -- the area of a card that went away, until it is clear that no other card follows
local debt              -- changed in place and not cleaned yet: { x0, y0, x1, y1 }
local clean_t, settle_t = -math.huge, -math.huge -- the last clean refresh of everything; the last late one
local inside = false    -- (a screen without some kind of refresh sends the call back as another kind)

--- Hush: a cover or another picture was drawn just now.
function api.imagePainted() image_t = api.now() end
--- Hush replaces this one: does the reader want Performance mode?
function api.quick() return false end

local function join(r, x, y, w, h)
    if not r then return { x, y, x + w, y + h } end
    r[1], r[2], r[3], r[4] = min(r[1], x), min(r[2], y), max(r[3], x + w), max(r[4], y + h)
    return r
end
local function joinArea(r, a)
    if not a then return r end
    local d = r and r.dither or a.dither
    r = join(r, a[1], a[2], a[3] - a[1], a[4] - a[2])
    r.dither = d
    return r
end
local function send(kind, fn, this, x, y, w, h, d)
    if api.trace then api.trace(kind, x, y, w, h) end
    inside = true
    local ok, err = pcall(fn, this, x, y, w, h, d)
    inside = false
    if not ok then logger.warn("Hush: refresh failed", kind, err) end
end

-- Sends it and goes on, instead of standing still until it is done: the next tap is answered at once.
local function sendOnly(...)
    local wait = rawget(Screen, "mech_wait_update_complete")
    Screen.mech_wait_update_complete = nil
    send(...)
    Screen.mech_wait_update_complete = wait
end

local function refine()
    local r = rough
    rough = nil
    if not r or api.asleep or not inner_partial or Screen:getRotationMode() ~= 0 then return end
    sendOnly("refine", inner_partial, Screen, r[1], r[2], r[3] - r[1], r[4] - r[2])
end
local function cancelRefine()
    rough = nil
    if UIManager and UIManager.unschedule then UIManager:unschedule(refine) end
end
local function fastFirst(this, x, y, w, h)
    send("fast", this.refreshFastImp, this, x, y, w, h)
    rough = join(rough, x, y, w, h)
    UIManager:unschedule(refine)
    UIManager:scheduleIn(flipping and api.now() - turn_t < FLIPPING_MS and REFINE_FLIP_S or REFINE_CALM_S, refine)
end
-- Only letters and lines on the screen? (PDF files and comics count as pictures.)
local function onlyText()
    if api.now() - image_t < 400 then return false end
    local Reader = package.loaded["apps/reader/readerui"]
    local ui = Reader and Reader.instance
    return not ui or ui.rolling ~= nil and (ui.view and ui.view.img_coverage or 0) < 0.075
end

-- The clean refresh of an area, and of everything still in debt. It waits for the refresh before it, but KOReader
-- does not stand still until this one is done: the next tap is answered at once.
local function clean(kind, area, whole)
    local r = joinArea(joinArea(joinArea(nil, area), held), debt)
    held, debt = nil, nil
    if not r or not inner_full then return end
    local x, y = max(0, r[1]), max(0, r[2])
    local w, h = min(PW, r[3]) - x, min(PH, r[4]) - y
    if w <= 0 or h <= 0 then return end
    if whole or w * h > WHOLE * PW * PH then
        x, y, w, h = 0, 0, PW, PH
        waiting = {}
        clean_t = api.now()
    else
        local right, low = min(PW, x + w + RIM), min(PH, y + h + RIM)
        x, y = max(0, x - RIM), max(0, y - RIM)
        w, h = right - x, low - y
    end
    cancelRefine()
    local wait, before = rawget(Screen, "mech_wait_update_complete"), Screen.marker
    if wait then
        Screen.mech_wait_update_complete = function(fb, marker, ...)
            if marker == before then return wait(fb, marker, ...) end
            return 0
        end
    end
    send(kind, inner_full, Screen, x, y, w, h, r.dither)
    if wait then
        Screen.mech_wait_update_complete = wait
        Screen.dont_wait_for_marker = nil -- (nobody waited for this one yet: the next clean refresh has to)
    end
end

-- What lies on top, leaving out messages that go away by themselves?
local function topWidget()
    local stack = UIManager and UIManager._window_stack or {}
    for i = #stack, 1, -1 do
        local w = stack[i].widget
        if not (w.toast or w.invisible) then return w, i < #stack end
    end
end
local function isOpen(name)
    for _, w in ipairs(UIManager._window_stack or {}) do
        if w.widget.name == name then return true end
    end
end

-- What was changed in place gets its clean refresh when things have calmed down.
local settle
settle = function()
    if not debt or api.asleep then return end
    if api.quick() then debt = nil return end
    if isOpen("VirtualKeyboard") then return end -- its closing is a new view
    if isOpen("hush_pages") then debt = nil return end -- (its little pages arrive on white; its closing is a new view)
    if scene then return UIManager:scheduleIn(0.1, settle) end -- a new view is on its way: it cleans this too
    local now = api.now()
    local _, message = topWidget()
    local touched = now - api.sinceTouch() > settle_t -- the reader did something: no need to hold back
    local rest = max(SETTLE_MS - ((message or api.fingerDown()) and 0 or api.sinceTouch()), touched and 0 or settle_t + SETTLE_GAP_MS - now)
    if rest > 0 then return UIManager:scheduleIn(max(rest, 100) / 1000, settle) end
    if (debt[3] - debt[1]) * (debt[4] - debt[2]) < SETTLE_MIN * PW * PH then return end
    settle_t = now
    clean("settle")
end
local function owe(x, y, w, h)
    debt = join(debt, x, y, w, h)
    UIManager:unschedule(settle)
    UIManager:scheduleIn(SETTLE_MS / 1000, settle)
end
-- A page was drawn anew in place (a switch on it, another font size). If the reader did it, it is as good as a new
-- view. What changes by itself (covers that arrive, a transfer) or under a moving finger waits for settle.
local function byReader()
    if api.fingerDown() then return false end
    local now = api.now()
    return now - api.sinceTouch() > clean_t or now - clean_t > SETTLE_GAP_MS
end

--- Hush: the reader goes to another page of a book.
function api.pageTurn()
    local now = api.now()
    flipping = now - turn_t < FLIPPING_MS
    turn_t = now
    local top = topWidget() -- (behind a card, while its slider moves, the page changes in place)
    if top and top.name == "ReaderUI" and not api.quick() then scene = "screen" end
end

if api.viewport then
    for _, name in ipairs({ "refreshFullImp", "refreshFlashUIImp", "refreshFlashPartialImp", "refreshPartialImp", "refreshUIImp" }) do
        local inner = Screen[name]
        local flash = name == "refreshFullImp" or name:find("Flash") ~= nil
        if name == "refreshPartialImp" then inner_partial = inner end
        if name == "refreshFullImp" then inner_full = inner end
        if name == "refreshUIImp" then inner_ui = inner end
        if inner then
            Screen[name] = function(this, x, y, w, h, d)
                if inside or not x or not w or not UIManager then return inner(this, x, y, w, h, d) end
                local quick = api.quick()
                if this:getRotationMode() ~= 0 then
                    return (scene and not quick and inner_full or inner)(this, x, y, w, h, d)
                end
                local whole = x <= 0 and x + w >= PW and y <= api.top and y + h >= PH - api.bottom
                local strip = y + h <= api.top or y >= PH - api.bottom
                if api.asleep or Device.screen_saver_mode then -- the cover has to be complete before the Kindle sleeps
                    if whole then x, y, w, h = 0, 0, PW, PH; waiting = {}; cancelRefine() end
                    return send(name, inner, this, x, y, w, h, d)
                end
                if quick and flash and whole and not opening and api.now() - turn_t < PAGE_MS and Screen.refreshPartialImp then
                    -- KOReader's own settings: every so many pages, at a new chapter, at a page with a picture.
                    return this:refreshPartialImp(x, y, w, h, d)
                end
                if flash and whole then opening = false end
                if scene and not quick and not strip then -- one clean refresh for all of it, see UIManager._repaint below
                    pending = join(pending, x, y, w, h)
                    pending.dither = pending.dither or d
                    return
                end
                if flash and whole or not quick and not strip and w * h > WHOLE * PW * PH and byReader() then
                    return clean("clean", { x, y, x + w, y + h, dither = d }, true)
                end
                if whole and next(waiting) then x, y, w, h = 0, 0, PW, PH; waiting = {} end
                if quick and not strip and not d and not flash and this.refreshFastImp and onlyText() then
                    return fastFirst(this, x, y, w, h)
                end
                if whole then cancelRefine() end
                if not quick and not strip and not flash then owe(x, y, w, h) end
                return (quick and not flash and sendOnly or send)(name, inner, this, x, y, w, h, d) -- (quick: a page with a picture)
            end
        end
    end
end
if api.viewport and UIManager and UIManager._repaint and UIManager.show and UIManager.close then
    local repaint, show, close = UIManager._repaint, UIManager.show, UIManager.close
    local function isInfo(widget)
        local Info = package.loaded["ui/widget/infomessage"]
        return Info ~= nil and widget ~= nil and getmetatable(widget) == Info
    end
    local function later(area) owe(area[1], area[2], area[3] - area[1], area[4] - area[2]) end
    local function closed() -- no other card came in the place of the one that went away
        if not held or scene or api.asleep then return end
        local top = topWidget()
        if isInfo(top) then -- a message that changes ("10 %... 20 %...") does not flash each time
            local area = held
            held = nil
            return later(area)
        end
        clean("clean")
    end
    UIManager._repaint = function(self, ...)
        repaint(self, ...)
        local s, area = scene, pending
        scene, pending = nil, nil
        if not area then return end
        local top = topWidget()
        local box = isInfo(top) and top.timeout == 0 and top.movable and top.movable.dimen
        if box and inner_ui and Screen:getRotationMode() == 0 then
            -- "Opening...": the page of the book comes in a moment. Only this box now, over what is on the panel; then
            -- one clean refresh instead of two in a row.
            later(area)
            return send("opening", inner_ui, Screen, box.x, box.y + api.top, box.w, box.h)
        end
        if s == "closed" then
            held = joinArea(held, area)
            return self:tickAfterNext(closed)
        end
        clean("clean", area, s == "screen")
    end
    local rank = { closed = 1, card = 2, screen = 3 }
    local function mark(widget, what)
        if not widget or widget.toast or widget.invisible or widget.name == "VirtualKeyboard" or api.quick() then return end
        if what == "card" and isInfo(widget) then return end -- a message comes gently: what it tells of often follows at once
        if widget.covers_fullscreen then what = "screen" end
        if not scene or rank[what] > rank[scene] then scene = what end
    end
    UIManager.show = function(self, widget, ...)
        if widget and widget.name == "ReaderUI" then opening = true end
        mark(widget, "card")
        return show(self, widget, ...)
    end
    UIManager.close = function(self, widget, ...)
        mark(widget, "closed")
        return close(self, widget, ...)
    end
end

-- Contact coordinates as the gesture detector sees them (viewport-relative when the safe area is on).
local XMAX = PW
local YMIN, YMAX
if api.viewport then
    YMIN, YMAX = 0, api.viewport.h
else
    YMIN, YMAX = api.top, PH - api.bottom
end
local Y_OFF = api.viewport and api.top or 0 -- add to a contact's y for the panel's own (native) y

-- 2. Contact filter ---------------------------------------------------------------------------------
-- Contact sizes: the chip reports one number per contact (12 is a faint one, 30 an ordinary fingertip).
-- The kernel only sends it when it changes, so it is remembered per slot.
-- So are positions: a finger that comes down in the very column or row of the one before it brings only half of
-- its position, and KOReader has forgotten the other half after it reset its touch state (opening a book).
local EV_ABS, ABS_MT_SLOT, ABS_MT_TOUCH_MAJOR, ABS_MT_POSITION_X, ABS_MT_POSITION_Y = 3, 47, 48, 53, 54
local sizes = {}      -- [slot] = last size the panel reported for that slot
local last_x, last_y = {}, {} -- [slot] = and its last position
local sizes_known = false -- this panel reports sizes at all
local hw_slot = 0     -- the slot the kernel is talking about (KOReader forgets it when it resets its state)
if input and input.registerEventAdjustHook then
    input:registerEventAdjustHook(function(_, ev)
        if ev.type == EV_ABS then
            if ev.code == ABS_MT_SLOT then
                hw_slot = ev.value
            elseif ev.code == ABS_MT_TOUCH_MAJOR then
                sizes[hw_slot] = ev.value
                sizes_known = true
            elseif ev.code == ABS_MT_POSITION_X then
                last_x[hw_slot] = ev.value
            elseif ev.code == ABS_MT_POSITION_Y then
                last_y[hw_slot] = ev.value
            end
        end
    end)
end

-- Size a contact needs to count as a finger: with the panel's own settings, and with the higher thresholds
-- (section 3), which make every contact look smaller and stop the weak ghosts by themselves.
-- (Measured on this panel: fingers 20 to 68, taps at the very edge of the glass 22 to 24, ghosts that hopped into
-- the page 4 to 12.)
local BASE = { light = 12, normal = 16, firm = 20 }
local BASE_TUNED = { light = 8, normal = 10, firm = 12 }
-- The bar also follows the reader's own finger, up to 40 % of its usual size, as far as these:
local FINGER_SHARE, FINGER_BAR_MAX = 0.4, { own = 20, tuned = 14 }
local NEAR_EDGE, NEAR_EDGE_PX = 4, 64    -- more within about one sensor line of a strip
local AFTER_WAKE, WAKE_MS = 4, 2500      -- more just after the Kindle woke up
local IN_STORM = 2                       -- a little more while ghosts are firing
-- However many of these come together, the lightest finger still counts ("firm" is as strict as it says). In front
-- of the lower strip a little more: that is where the ghosts of up to 22 are.
local NEED_MAX, NEED_MAX_LOW = { own = 20, tuned = 14 }, { own = 22, tuned = 16 }
local OVER_GHOST = 4                     -- and this much more than the ghosts seen at the same place,
local GHOST_BAR_MAX = { own = 22, tuned = 16 } -- but small ghosts never lock out a light tap
local GHOST_LIFE_MS, SMALL_LIFE_MS = 180000, 60000 -- a ghost is remembered for 3 minutes, a small one for 1
local GHOST_MAX = 60
local MIN_TAP_MS, MIN_TAP_STORM_MS = 40, 70 -- real taps measured at 150-230 ms, ghost blips at 15-60 ms
local STUCK_MS = 20000                   -- a finger does not rest perfectly still for 20 s
local TAKEOVER_MS = 800                  -- a contact this long in one place gives way to a new finger
local LATE_TAP_MS = 600                  -- a waiting second finger still counts as a tap up to this long
local RESTING_MS = 450                   -- a finger that has not moved for this long is not tapping
local EDGE_REST_PX = 44                  -- a contact that rests this close to the side of the glass is the holding thumb
local STILL_PX = 15
local JUMP_PX = 120                      -- a finger that jumps this far into a strip in one step has lifted
local EDGE_SWIPE_SIZE, EDGE_SWIPE_MS, EDGE_SWIPE_STEP = { own = 24, tuned = 24 }, 1200, 120 -- see edgeSwipe
local SWIPE_MS = 1200                    -- KOReader ignores swipes that take longer than 900 ms: too strict on paper

local MULTITOUCH = cfg.multitouch == true -- two-finger gestures (pinch, rotate...) are off by default

local function isNum(v) return type(v) == "number" end
local function count(key) api.stats[key] = (api.stats[key] or 0) + 1 end
--- Milliseconds now. A function of the api so that tests can run on recorded time.
function api.now() return time.to_ms(time.now()) end

local contacts = {} -- [slot] = the filter's own view of each contact, see newContact
local wake_t = -math.huge
local relaxLevel -- see section 3
--- Hush calls this when the Kindle wakes up: ghosts are most likely in the next seconds.
function api.wake()
    wake_t = api.now()
    api.asleep = nil
    contacts = {}
    api.dirtyStrips()
    relaxLevel(wake_t)
    if api.touched then api.touched() end
    -- The panel was just powered up and has its own settings again. (Checked more than once: it may still be
    -- starting.)
    api.tuneSoon(0.8)
    api.tuneSoon(3)
    api.tuneSoon(10)
end

--- Hush calls this when the Kindle goes to sleep: the panel is switched off, leave it alone.
function api.sleep()
    api.asleep = true
    api.tuned = false
    cancelRefine()
    api.flushLog()
end

function api.setSensitivity(id)
    if not BASE[id] then return end
    api.sensitivity = id
    cfg.sensitivity = id
    G_reader_settings:saveSetting("hush_touch", cfg)
    if api.tuneSoon then api.tuneSoon(0.1) end
end

-- Bursts of ghosts (contacts in the strips count too: they are the early warning).
local STORM_COUNT, STORM_WINDOW_MS, STORM_HOLD_MS = 6, 10000, 15000
local TROUBLE_COUNT, TROUBLE_WINDOW_MS = 12, 30000
local noise, storm_until = {}, -math.huge
function api.inStorm(t) return (t or api.now()) < storm_until end

local function noteNoise(t)
    table.insert(noise, t)
    while noise[1] and t - noise[1] > TROUBLE_WINDOW_MS do table.remove(noise, 1) end
    local recent = 0
    for i = #noise, 1, -1 do
        if t - noise[i] > STORM_WINDOW_MS then break end
        recent = recent + 1
    end
    if recent >= STORM_COUNT then
        if t >= storm_until then
            count("storms")
            logger.info("Hush: a burst of ghost touches")
        end
        storm_until = t + STORM_HOLD_MS
    end
    api.checkChip(t)
    if #noise >= TROUBLE_COUNT then
        noise = {}
        api.panelReset("storm")
    end
end

-- Ghosts seen inside the page lately, in the coordinates the detector uses.
local ghosts = {}
api.ghosts = ghosts
local function noteGhost(x, y, size, t)
    table.insert(ghosts, { x = x, y = y, size = size or 0, t = t })
    if #ghosts > GHOST_MAX then table.remove(ghosts, 1) end
end

-- Heights inside the page where a sensor line made ghosts lately (see failingLine): { y =, t = when last }
local bad_lines, BAD_LINE_PX = {}, 4
local function badLine(y, t)
    for i = #bad_lines, 1, -1 do
        local l = bad_lines[i]
        if t - l.t > GHOST_LIFE_MS then
            table.remove(bad_lines, i)
        elseif abs(y - l.y) <= BAD_LINE_PX then
            return l
        end
    end
end

function api.clearSpots()
    for i = #ghosts, 1, -1 do ghosts[i] = nil end
    for i = #bad_lines, 1, -1 do bad_lines[i] = nil end
    noise, storm_until = {}, -math.huge
end

-- What the reader's finger looks like to the panel: the sizes of the last contacts that counted.
local finger_sizes, finger_bar = { own = {}, tuned = {} }, {}
local function learnFinger(size)
    if not size then return end
    local key = api.tuned and "tuned" or "own"
    local list = finger_sizes[key]
    list[#list + 1] = size
    if #list > 15 then table.remove(list, 1) end
    if #list >= 5 then
        local sorted = { unpack(list) }
        table.sort(sorted)
        finger_bar[key] = min(FINGER_BAR_MAX[key], floor(sorted[floor((#sorted + 1) / 2)] * FINGER_SHARE))
    end
end

--- Size a contact needs to count as a finger when nothing else speaks against it.
function api.base()
    local bases = api.tuned and BASE_TUNED or BASE
    return max(bases[api.sensitivity] or bases.normal, finger_bar[api.tuned and "tuned" or "own"] or 0)
end

--- Size a contact at x, y needs right now to count as a finger.
function api.need(x, y, t)
    if badLine(y, t) then return 255 end -- (a swipe that begins there counts as soon as it has left the line)
    local n = api.base()
    if y - YMIN < NEAR_EDGE_PX or YMAX - y < NEAR_EDGE_PX then n = n + NEAR_EDGE end
    if t - wake_t < WAKE_MS and t >= wake_t then n = n + AFTER_WAKE end
    if t < storm_until then n = n + IN_STORM end
    if api.sensitivity ~= "firm" then
        n = min(n, (YMAX - y < NEAR_EDGE_PX and NEED_MAX_LOW or NEED_MAX)[api.tuned and "tuned" or "own"])
    end
    -- Ghosts at this place: nearby, or a little further along the same sensor line. One small ghost is
    -- enough to ask for more than its size; big ones must come back (three times) before they raise the
    -- bar, because a single big "ghost" may have been a hurried finger.
    local small, big, big_n = 0, 0, 0
    for i = #ghosts, 1, -1 do
        local g = ghosts[i]
        if t - g.t > (g.size < 24 and SMALL_LIFE_MS or GHOST_LIFE_MS) then
            table.remove(ghosts, i)
        else
            local dx, dy = abs(g.x - x), abs(g.y - y)
            if (dx <= 60 and dy <= 60) or (dy <= 16 and dx <= 250) then
                if g.size < 24 then
                    small = max(small, g.size)
                else
                    big_n = big_n + 1
                    big = max(big, g.size)
                end
            end
        end
    end
    if small > 0 then n = max(n, min(small + OVER_GHOST, GHOST_BAR_MAX[api.tuned and "tuned" or "own"])) end
    if big_n >= 3 then n = max(n, big + OVER_GHOST) end
    return n
end

-- Flight recorder
local LOG_FILE = DataStorage:getDataDir() .. "/hush/touchlog.csv"
local LOG_KEEP = 200        -- contacts kept in memory before they are written
local LOG_BYTES = 300000    -- the file is turned over at this size (one older file is kept)
local log_lines = {}
local function record(c, t, verdict)
    if api.no_log then return end
    log_lines[#log_lines + 1] = string.format("%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%s,%d", os.time(),
        wake_t > -math.huge and min(99999999, floor(t - wake_t)) or -1, floor(c.x0), floor(c.y0 + Y_OFF),
        c.s0 or -1, c.smax or -1, c.n, floor(t - c.t0 + 0.5), floor(c.x - c.x0), floor(c.y - c.y0), verdict, c.need or 0)
    if #log_lines >= LOG_KEEP then api.flushLog() end
end

--- Writes the recorder's lines to the drive. Hush calls it when the Kindle sleeps and when KOReader closes.
function api.flushLog()
    if #log_lines == 0 then return end
    local lines = log_lines
    log_lines = {}
    pcall(function()
        lfs.mkdir(DataStorage:getDataDir() .. "/hush")
        local size = lfs.attributes(LOG_FILE, "size")
        if size and size > LOG_BYTES then
            os.remove(LOG_FILE .. ".old")
            os.rename(LOG_FILE, LOG_FILE .. ".old")
            size = nil
        end
        local f = io.open(LOG_FILE, "a")
        if not f then return end
        if not size then f:write("time,ms_since_wake,x,y,first_size,max_size,samples,ms,dx,dy,verdict,needed\n") end
        f:write(table.concat(lines, "\n"), "\n")
        f:close()
    end)
end

-- 3. Panel settings -----------------------------------------------------------------------------------
-- The driver of the touch chip (Goodix GT967) has a service node for reading and writing the chip's
-- registers. Its 228 settings bytes start at 0x8047 and end with a checksum. Only the two thresholds are
-- changed, only when everything else is exactly as expected, and the chip goes back to its own settings by
-- itself whenever it is powered up.
local CFG, CFG_LEN, REG_TOUCH, REG_LEAVE = 0x8047, 228, 0x8053, 0x8054
-- { a touch begins above, and ends below }; the chip's own are 78 and 50, and "light" keeps those. The later
-- pairs are used once ghosts got through the earlier ones.
local THRESHOLDS = {
    normal = { { 126, 98 }, { 140, 110 }, { 154, 122 } },
    firm = { { 150, 120 }, { 165, 133 }, { 180, 146 } },
}
local level, level_t, set_t = 1, 0, 0
local dead_line = {} -- when ghosts showed up on the dead lines although the thresholds were raised
local ffi = require("ffi")
local bit = require("bit")
local chip_node
local function chipNode()
    if chip_node == nil then
        chip_node = false
        if Device:isKindle() then
            pcall(function()
                for name in lfs.dir("/proc") do
                    if name:match("^gmnode%x+$") then chip_node = "/proc/" .. name end
                end
            end)
            for _, def in ipairs({ "int open(const char *, int, ...);", "int close(int);",
                    "ssize_t write(int, const void *, size_t);", "ssize_t pread(int, void *, size_t, long);" }) do
                pcall(ffi.cdef, def) -- (KOReader has some of these already)
            end
        end
    end
    return chip_node
end

local function chipHeader(write, reg, len)
    return string.char(write and 1 or 0, 0, 0, 0, 0, 0, 0, 0, 0, 3, 0, 0, bit.band(len, 255), bit.rshift(len, 8), 2,
        bit.rshift(reg, 8), bit.band(reg, 255), 0, 0, 0)
end
local function chipRead(fd, reg, len)
    local h = chipHeader(false, reg, len)
    if tonumber(ffi.C.write(fd, h, #h)) ~= #h then return end
    local buf = ffi.new("uint8_t[?]", len)
    if tonumber(ffi.C.pread(fd, buf, len, 0)) ~= len then return end
    return ffi.string(buf, len)
end
local function chipWrite(fd, reg, data)
    local h = chipHeader(true, reg, #data) .. data
    return tonumber(ffi.C.write(fd, h, #h)) == #h
end
local function checksum(c)
    local sum = 0
    for i = 1, CFG_LEN - 2 do sum = sum + c:byte(i) end
    return bit.band(-sum, 255)
end
--- The settings with other thresholds, or nil if these are not the settings this code knows.
function api.patchChipConfig(c, touch, leave)
    if not c or #c ~= CFG_LEN or c:byte(1) ~= 99 or c:byte(CFG_LEN - 1) ~= checksum(c)
            or c:byte(2) + 256 * c:byte(3) ~= PW or c:byte(4) + 256 * c:byte(5) ~= PH
            or leave >= touch or touch < 60 or touch > 200 then
        return
    end
    local i, j = REG_TOUCH - CFG, REG_LEAVE - CFG
    c = c:sub(1, i) .. string.char(touch) .. c:sub(i + 2, j) .. string.char(leave) .. c:sub(j + 2)
    return c:sub(1, CFG_LEN - 2) .. string.char(checksum(c)) .. "\1" -- the last byte: "take these over"
end

-- Is the panel switched off just now (asleep, or in the middle of a reset)?
local function panelOff()
    local f = io.open("/proc/touch", "r")
    if not f then return false end
    local s = f:read("*l")
    f:close()
    return s ~= nil and s:find("unlocked", 1, true) == nil and s:find("locked", 1, true) ~= nil
end

--- Gives the chip the thresholds for the chosen sensitivity, if it doesn't have them already.
local retrying, retries = false, 0
function api.tuneChip()
    if api.asleep or cfg.tune_chip == false or not chipNode() then return end
    local steps = THRESHOLDS[api.sensitivity]
    local want = steps and steps[min(level, #steps)]
    if not want and not api.tuned then return end
    for _, c in pairs(contacts) do
        -- The panel measures its idle state afresh when it takes new settings: not with a finger on it. (For a
        -- thumb that rests at the side there is no point in waiting long.)
        if c.state == "ok" or c.state == "wait" or c.why == "rest" and retries < 8 then
            if not retrying and api.later then
                retrying, retries = true, retries + 1
                api.later(min(0.7 * retries, 10), function() -- (rarer and rarer, should a ghost stay for long)
                    retrying = false
                    api.tuneChip()
                end)
            end
            return
        end
    end
    retries = 0
    if panelOff() then return end -- (switching it on again asks for a check)
    local ok, res = pcall(function()
        local fd = ffi.C.open(chip_node, 2)
        if fd < 0 then return end
        local done, had, had_leave
        local ok2, err = pcall(function()
            local c = chipRead(fd, CFG, CFG_LEN)
            had, had_leave = c and c:byte(REG_TOUCH - CFG + 1), c and c:byte(REG_LEAVE - CFG + 1)
            if not api.chip_own and had == 78 then api.chip_own = { had, had_leave } end
            local t = want or api.chip_own or { 78, 50 }
            if had == t[1] and had_leave == t[2] then
                done = "kept"
            else
                local new = api.patchChipConfig(c, t[1], t[2])
                if new and chipWrite(fd, CFG, new) then done = "set" end
            end
        end)
        ffi.C.close(fd)
        if not ok2 then error(err, 0) end
        return done
    end)
    if not ok then logger.warn("Hush: panel settings:", res) end
    if ok and res then
        api.tuned = want ~= nil
        api.threshold = want and want[1] or nil
        if res == "set" then
            count("tuned")
            set_t = api.now()
            logger.info("Hush: panel threshold", want and want[1] or "own")
        end
        return res
    end
    api.tuned, api.threshold = false, nil
end

-- A ghost on the dead lines although the thresholds are up: two of them within two minutes, and the next step is
-- used. After a day without, one step back. (The panel wears on; this keeps up with it.)
function api.deadLineGhost(t)
    if not api.tuned or t - set_t < 1500 then return end -- (new settings can shake one loose)
    table.insert(dead_line, t)
    while dead_line[1] and t - dead_line[1] > 120000 do table.remove(dead_line, 1) end
    local steps = THRESHOLDS[api.sensitivity]
    if #dead_line >= 2 and steps and level < #steps then api.stepUp(t) end
end
function api.stepUp(t)
    local steps = THRESHOLDS[api.sensitivity]
    if not api.tuned or not steps or level >= #steps then return end
    level, level_t, dead_line = level + 1, t, {}
    logger.info("Hush: ghosts got through, panel threshold goes up to", steps[level][1])
    api.tuneSoon(0.05)
end
function relaxLevel(t)
    if level > 1 and t - level_t > 86400000 then level, level_t = level - 1, t end
end

function api.tuneSoon(seconds)
    if api.later then api.later(seconds, function() api.tuneChip() end) end
end

-- Ghosts are firing: has the chip lost its settings? (Its driver resets it now and then.)
local checked_t = -math.huge
function api.checkChip(t)
    if t - checked_t < 10000 then return end
    checked_t = t
    api.tuneSoon(0.05)
end

-- 4. Panel reset: the same switch-off, switch-on the Kindle does when it sleeps and wakes.
local RESET_NODE = "/proc/touch"
local reset_t, reset_gap = -math.huge, 60000
function api.canReset()
    return Device:isKindle() and lfs.attributes(RESET_NODE, "mode") ~= nil
end

--- Makes the touch chip measure the screen afresh. Takes about a quarter of a second in the background.
-- by_hand: asked for by the reader (always done). Otherwise not while a finger is down, not when the reader
-- switched it off (hush_touch.auto_reset = false), and less and less often while it does not help.
function api.panelReset(reason, by_hand)
    if api.asleep or not api.canReset() then return false end
    local now = api.now()
    if not by_hand then
        if cfg.auto_reset == false or now - reset_t < reset_gap then return false end
        for _, c in pairs(contacts) do
            if c.state == "ok" then return false end
        end
        if panelOff() then return false end -- the Kindle is going to sleep: don't switch the panel on again
        reset_gap = now - reset_t < 600000 and min(reset_gap * 2, 1800000) or 60000
    end
    reset_t = now
    count("resets")
    logger.info("Hush: touch panel reset:", reason)
    os.execute("(echo lock > " .. RESET_NODE .. "; usleep 60000; echo unlock > " .. RESET_NODE .. ") >/dev/null 2>&1 &")
    contacts = {} -- whatever is down after this is judged afresh
    noise = {}
    api.tuned, api.threshold = false, nil -- the chip has its own settings again until tuneChip has been there
    api.tuneSoon(0.7)
    api.tuneSoon(2.5)
    return true
end

function api.setAutoReset(on)
    cfg.auto_reset = on and true or false
    G_reader_settings:saveSetting("hush_touch", cfg)
end
function api.autoReset() return cfg.auto_reset ~= false end

--- Forgets every contact. Called when KOReader resets its touch state (e.g. while a book loads): a finger
-- that is still down then only counts again after it lifts and touches down afresh.
function api.resetContacts()
    contacts = {}
end

-- A ghost that never lifts sends no more events, so it needs a clock: both of the panel's two places taken
-- for 5 s, or one for 20 s, and the panel is reset.
local watching = false
local function watch()
    watching = false
    local now, held, longest = api.now(), 0, 0
    for slot, c in pairs(contacts) do
        local age = now - c.seen
        if c.state == "ok" and age >= STUCK_MS and c.spread < 24 and input and input.gesture_detector then
            api.letGo(input.gesture_detector, slot, c, "stuck") -- (it may not have sent a single event since)
        end
        if c.state ~= "ok" then
            if age >= 5000 then held = held + 1 end
            if c.why ~= "rest" then longest = max(longest, age) end -- (the holding thumb may stay)
        end
    end
    if held >= 2 or longest >= STUCK_MS then
        api.panelReset(held >= 2 and "two ghosts hold the panel" or "a ghost holds the panel")
    end
    if next(contacts) then api.startWatch() end
end
function api.startWatch()
    if watching or not api.later then return end
    watching = true
    api.later(5, watch)
end
if UIManager and UIManager.scheduleIn then
    api.later = function(seconds, fn) UIManager:scheduleIn(seconds, fn) end
end

local inner_feed = GestureDetector.feedEvent
if not G_reader_settings:readSetting("ges_swipe_interval_ms") then
    GestureDetector.ges_swipe_interval = time.ms(SWIPE_MS)
end

-- Recovery if KOReader's gesture code fails anyway: forget all touch state instead of crashing.
local function recover(detector, err)
    count("recovered")
    logger.warn("Hush: touch error caught, touch state reset:", err)
    if detector then pcall(detector.dropContacts, detector) end
    for _, c in pairs(contacts) do c.state = "dead" end -- fingers still down stay ignored until they lift
end

-- Ends KOReader's view of a contact without the finger having lifted. Its gestures are dropped on purpose.
-- (The detector reads the slot's table by reference, so the lift is signalled on that same table.)
local function forceLift(detector, slot)
    local gc = detector:getContact(slot)
    if not gc then return end
    local tev = gc.current_tev
    local ok = false
    if tev and isNum(tev.x) and isNum(tev.y) then
        local id = tev.id
        tev.id = -1
        ok = pcall(inner_feed, detector, { tev })
        tev.id = id
    end
    local left = detector:getContact(slot)
    if left and (not ok or left.down) then pcall(detector.dropContact, detector, left) end
end

-- The gesture detector must only ever hold fingers the filter admitted, each with a known starting point.
-- Anything else (left over from a reset, or a half-seen contact) is dropped before it can be used.
local function syncDetector(detector)
    local active = detector.active_contacts
    if type(active) ~= "table" then return end
    for slot, gc in pairs(active) do
        local c = contacts[slot]
        local start = gc.initial_tev
        if not start or not isNum(start.x) or not isNum(start.y) or (gc.down and not (c and c.state == "ok")) then
            pcall(detector.dropContact, detector, gc)
            count("desync")
        end
    end
end

-- The finger behind this contact is gone although the panel goes on with the same contact: finishes the
-- gesture where the finger was last seen.
local function liftAt(detector, slot, x, y)
    local gc = detector:getContact(slot)
    local tev = gc and gc.current_tev
    if not tev then return {} end
    local id, tx, ty = tev.id, tev.x, tev.y
    tev.id, tev.x, tev.y = -1, x, y
    local ok, out = pcall(inner_feed, detector, { tev })
    tev.id, tev.x, tev.y = id, tx, ty
    local left = detector:getContact(slot)
    if left then pcall(detector.dropContact, detector, left) end
    return ok and out or {}
end

-- KOReader has already told the book about a long press there: take that back, or the next tap would only end it
-- (and open a dictionary window) instead of turning the page.
local function forgetHold()
    local Reader = package.loaded["apps/reader/readerui"]
    local highlight = Reader and Reader.instance and Reader.instance.highlight
    if highlight and highlight.hold_pos then pcall(highlight.clear, highlight) end
end

-- A contact that began earlier and elsewhere than where it is let in. (The detector goes on reading the table it got
-- at the beginning, which is the slot's own, so the beginning is sent in that one too.)
local function beginAt(detector, tev, c)
    local x, y, timev = tev.x, tev.y, tev.timev
    tev.x, tev.y, tev.timev = c.x0, c.y0, c.timev0
    local ok, out = pcall(inner_feed, detector, { tev })
    tev.x, tev.y, tev.timev = x, y, timev
    if not ok then error(out, 0) end
    return out
end

local function release(detector, slot, c, t, why)
    forceLift(detector, slot)
    forgetHold()
    c.state = "dead"
    c.why = why
    count(why)
end
function api.letGo(detector, slot, c, why) release(detector, slot, c, nil, why) end

--- May this contact come in now? Sets its state to "ok", "wait" (a finger is down already) or "weak".
local function judge(detector, slot, c, t, now)
    c.need = api.need(c.x, c.y, now)
    -- (No size yet on a panel that reports sizes: the same as the slot's last contact had before KOReader
    -- started. A finger's size changes within a few hundredths of a second, so wait for that.)
    if c.size and c.size < c.need or not c.size and sizes_known then
        c.state = "weak"
        return
    end
    if not MULTITOUCH then
        for other_slot, other in pairs(contacts) do
            if other.state == "ok" and other_slot ~= slot then
                if t - other.moved_t >= TAKEOVER_MS and (not c.size or c.size >= min(other.smax or 0, 28)) then
                    release(detector, other_slot, other, t, "multi") -- something that only sits there gives way
                else
                    c.state = "wait"
                    return
                end
            end
        end
    end
    c.state = "ok"
    count("passed")
end

-- A second finger that touched and lifted while it had to wait: its tap still counts. l = { slot =, c = its
-- contact, t =, timev = when it lifted, seen = the same on our clock }
local function lateTap(detector, l)
    local c = l.c
    record(c, l.t, "ok")
    count("passed")
    local ev = { slot = l.slot, id = c.id, x = c.x0, y = c.y0, timev = c.timev0 }
    local out = inner_feed(detector, { ev })
    ev.id, ev.timev = -1, l.timev
    for _, g in ipairs(inner_feed(detector, { ev })) do out[#out + 1] = g end
    return out
end

-- The finger that keeps the others waiting.
local function firstFinger()
    for slot, c in pairs(contacts) do
        if c.state == "ok" then return slot, c end
    end
end

-- What to do with a tap that was made while another finger was down (fast typing with two thumbs: the second
-- often lifts first). Returns its gestures, or nil when it has to wait until the first finger lifts.
local function settle(detector, l)
    local slot, first = firstFinger()
    if first and first.spread < STILL_PX and l.t - first.moved_t < RESTING_MS then
        first.followers = first.followers or {}
        table.insert(first.followers, l)
        return
    elseif first and first.spread >= STILL_PX then
        count("multi") -- next to a finger that swipes or selects text
        record(l.c, l.t, "wait")
        return
    elseif first then
        release(detector, slot, first, l.t, "multi") -- that one only rests there
    end
    return lateTap(detector, l)
end

-- A long press is about to begin. At the very side of the glass it is the thumb that holds the Kindle: it is put
-- aside, so that the other hand can go on turning pages. Returns true if so, and a tap that waited for it.
local function putAside(detector, slot)
    local c = contacts[slot]
    if not c or c.state ~= "ok" or c.spread >= STILL_PX or c.x0 >= EDGE_REST_PX and c.x0 < XMAX - EDGE_REST_PX then
        return false
    end
    release(detector, slot, c, nil, "rest")
    for _, l in ipairs(c.followers or {}) do
        for _, g in ipairs(lateTap(detector, l)) do
            if g.ges == "tap" then return true, g end
        end
    end
    return true
end

local function inStrip(x, y)
    return y < YMIN or y >= YMAX or x < 0 or x >= XMAX
end

local function newContact(tev, id, t, now, size)
    return { id = id, t0 = t, timev0 = tev.timev, seen = now, moved_t = t, x0 = tev.x, y0 = tev.y,
        x = tev.x, y = tev.y, s0 = size, smax = size, size = size, n = 1, spread = 0, state = "new" }
end

-- A finger swiping up from the lower edge begins in the strip. It is told from a ghost there (sizes up to 22, hops
-- in steps of 200 px) by its size and by coming into the page step by step, always upwards.
local function edgeSwipe(c, tev, t, size, now)
    if c.why ~= "band" or c.y0 < YMAX or c.hopped then return false end
    if abs(tev.y - c.y) > EDGE_SWIPE_STEP or abs(tev.x - c.x) > EDGE_SWIPE_STEP or tev.y > c.y + 8 then
        c.hopped = true
        return false
    end
    return tev.y <= YMAX - NEAR_EDGE_PX and tev.y > YMAX - 500 and t - c.t0 <= EDGE_SWIPE_MS and c.n >= 4
        and size ~= nil and size >= max(EDGE_SWIPE_SIZE[api.tuned and "tuned" or "own"], api.need(tev.x, tev.y, now) + 4)
end

-- A sensor line inside the page that begins to fail: its ghosts look like taps, but they come at exactly the same
-- height, anywhere from left to right. Nobody taps like that, and nobody hits the very same point six times.
-- (Two thirds of all taps have to be like that: among many page turns, or along one row of the keyboard, a few
-- always share a height by chance. Simulated: in less than 1 % of sessions with a hand steady to half a
-- millimetre, never with a usual one.)
-- What begins on such a line (9 px of the page) is then ignored until it has been quiet for 3 minutes, and the
-- panel's threshold goes up a step.
local LINE_TAPS, LINE_MS, LINE_PX, LINE_WIDE_PX, POINT_TAPS = 6, 180000, 1, 200, 6
local taps = {}
local function failingLine(c, now)
    while taps[1] and (now - taps[1].t > LINE_MS or now < taps[1].t or #taps >= 40) do table.remove(taps, 1) end
    table.insert(taps, { x = c.x0, y = c.y0, size = c.smax or 0, t = now })
    local line, point, left, right = 0, 0, c.x0, c.x0
    for _, p in ipairs(taps) do
        if abs(p.y - c.y0) <= LINE_PX then
            line, left, right = line + 1, min(left, p.x), max(right, p.x)
            if abs(p.x - c.x0) <= 1 and abs(p.size - (c.smax or 0)) <= 1 then point = point + 1 end
        end
    end
    local wide = line >= LINE_TAPS and right - left >= LINE_WIDE_PX and line * 3 >= #taps * 2
    if not wide and point < POINT_TAPS then return false end
    for i = #taps, 1, -1 do
        local p = taps[i]
        if abs(p.y - c.y0) <= LINE_PX then
            if not wide then noteGhost(p.x, p.y, p.size, now) end
            table.remove(taps, i)
        end
    end
    if wide then table.insert(bad_lines, { y = c.y0, t = now }) end
    count("line")
    logger.info("Hush: ghosts inside the page on one line, y =", c.y0)
    if wide then api.stepUp(now) end
    return true
end

local function onLift(c, t, now)
    local dur = t - c.t0
    if c.state == "ok" then
        if c.spread < STILL_PX and dur < (now < storm_until and MIN_TAP_STORM_MS or MIN_TAP_MS) then
            count("short")
            noteGhost(c.x0, c.y0, c.smax, now)
            noteNoise(now)
            record(c, t, "short")
            return "no tap"
        end
        if c.spread < STILL_PX and failingLine(c, now) then
            noteNoise(now)
            record(c, t, "line")
            return "no tap"
        end
        record(c, t, "ok")
        learnFinger(c.smax)
        return "lift"
    elseif c.state == "weak" then
        count("weak")
        -- (Refused only because the bar was up at that moment or place: may well have been a finger.)
        if (c.smax or 0) < api.base() then noteGhost(c.x0, c.y0, c.smax, now) end
        local line = badLine(c.y0, now)
        if line then line.t = now end
        noteNoise(now)
        record(c, t, "weak")
    elseif c.state == "wait" then
        if c.spread < STILL_PX and dur >= MIN_TAP_MS and dur <= LATE_TAP_MS then return "late" end
        count("multi")
        record(c, t, "wait")
    else
        record(c, t, c.why or "dead")
    end
end

--[[
What reaches KOReader's gesture detector, per slot: one touch-down (tracking id >= 0 with a full position)
for a finger the filter admitted, that finger's moves, and exactly one lift. Every other frame is dropped:
ghosts, fingers whose touch-down was not seen (e.g. still down after KOReader reset its touch state while
opening a book), and frames without a position.
]]
local function filter(self, tevs)
    syncDetector(self)
    local now = api.now()
    local pass, early, late, no_tap = {}, {}, nil, false
    -- Lifts first, so that a finger that comes down in the same frame finds the screen free.
    for _, tev in ipairs(tevs) do
        if tev.id == -1 then
            local slot = tev.slot
            local c = contacts[slot]
            contacts[slot] = nil
            if c then
                local t = tev.timev and time.to_ms(tev.timev) or c.t0
                local what = onLift(c, t, now)
                if what == "lift" and c.spread >= 2 * STILL_PX then
                    -- After a swipe: another finger that came down meanwhile was not a tap of its own.
                    for _, other in pairs(contacts) do
                        if other.state == "wait" then other.state, other.why = "dead", "multi" end
                    end
                    for _ = 1, #(c.followers or {}) do count("multi") end
                elseif c.followers then
                    for _, l in ipairs(c.followers) do
                        if now - l.seen <= 700 then
                            late = late or {}
                            late[#late + 1] = l
                        end
                    end
                end
                if what == "lift" or what == "no tap" then
                    if isNum(tev.x) and isNum(tev.y) and self:getContact(slot) then
                        pass[#pass + 1] = tev
                        no_tap = no_tap or what == "no tap"
                    end
                elseif what == "late" then
                    late = late or {}
                    late[#late + 1] = { slot = slot, c = c, t = t, timev = tev.timev, seen = now }
                end
            end
        end
    end
    for _, tev in ipairs(tevs) do
        local slot, id = tev.slot, tev.id
        local c = contacts[slot]
        if isNum(id) and id >= 0 then
            if not isNum(tev.x) then tev.x = last_x[slot] end
            if not isNum(tev.y) then tev.y = last_y[slot] end
            if isNum(tev.x) and isNum(tev.y) then -- (no position yet: decided once it arrives)
                local t = tev.timev and time.to_ms(tev.timev) or 0
                local size = sizes[slot]
                if c and c.id ~= id then
                    -- The panel reused the slot for a new contact without a lift in between.
                    if c.state == "ok" then forceLift(self, slot) end
                    record(c, t, "reused")
                    c = nil
                end
                -- A finger's contact that leaps into a strip: the panel gave it to a ghost there when the finger
                -- lifted. (The other way round, a strip contact that turns up inside the page, stays ignored:
                -- in the recordings those were weak ghosts hopping from line to line, not fingers.)
                if c and c.state == "ok" and inStrip(tev.x, tev.y)
                        and (abs(tev.y - c.y) >= JUMP_PX or abs(tev.x - c.x) >= JUMP_PX) then
                    local what = onLift(c, t, now)
                    for _, g in ipairs(liftAt(self, slot, c.x, c.y)) do
                        if what == "lift" or g.ges ~= "tap" then early[#early + 1] = g end
                    end
                    c = nil
                end
                local edge = c and c.state == "dead" and edgeSwipe(c, tev, t, size, now) and c
                if edge then c = nil end
                if not c then
                    c = newContact(tev, id, t, now, size)
                    contacts[slot] = c
                    if edge then
                        -- The swipe counts from where the finger touched down: the lower edge of the page.
                        c.t0, c.timev0, c.x0, c.y0 = edge.t0, edge.timev0, edge.x0, YMAX - 1
                        c.spread, c.ymoved, c.edge = abs(tev.y - c.y0), true, true
                        api.touched()
                    elseif inStrip(tev.x, tev.y) then
                        c.state, c.why = "dead", "band"
                        count("band")
                        noteNoise(now)
                        if tev.y + Y_OFF < PH * 0.1 then api.deadLineGhost(now) end
                        api.startWatch()
                    else
                        api.touched()
                    end
                else
                    if abs(tev.x - c.x) > 2 or abs(tev.y - c.y) > 2 then c.moved_t = t end
                    c.x, c.y, c.n, c.size = tev.x, tev.y, c.n + 1, size
                    if size and size > (c.smax or 0) then c.smax = size end
                    c.spread = max(c.spread, abs(tev.x - c.x0), abs(tev.y - c.y0))
                    if tev.y ~= c.y0 then c.ymoved = true end
                end
                if c.state == "ok" then
                    if t - c.t0 > STUCK_MS and c.spread < 24 then
                        release(self, slot, c, t, "stuck")
                        for _ = 1, 3 do noteGhost(c.x0, c.y0, c.smax, now) end
                        api.panelReset("a touch that never lifts")
                    elseif not c.ymoved and c.n >= 3 and abs(c.x - c.x0) >= 30
                            and (c.y0 - YMIN < 2 * NEAR_EDGE_PX or YMAX - c.y0 < 2 * NEAR_EDGE_PX) then
                        release(self, slot, c, t, "slide") -- along one exact sensor line: not a finger
                        for _ = 1, 3 do noteGhost(c.x0, c.y0, c.smax, now) end
                        noteNoise(now)
                    end
                elseif c.state ~= "dead" then
                    judge(self, slot, c, t, now)
                    api.startWatch()
                end
            end
        elseif id ~= -1 and (not c or c.state == "ok") then
            -- No tracking id: KOReader lost this finger's touch-down (reset); ignored until it lifts.
            if c then c.state, c.why = "dead", "orphan" end
            count("orphan")
        end
    end
    for _, tev in ipairs(tevs) do
        local c = contacts[tev.slot]
        if tev.id ~= -1 and c and c.state == "ok" and isNum(tev.x) and isNum(tev.y) and c.id == tev.id then
            if c.edge then -- a swipe from the lower edge: its beginning first
                c.edge = nil
                for _, g in ipairs(beginAt(self, tev, c)) do early[#early + 1] = g end
            end
            pass[#pass + 1] = tev
        end
    end
    local gestures = #pass > 0 and inner_feed(self, pass) or {}
    if no_tap and #gestures > 0 then
        local kept = {}
        for _, g in ipairs(gestures) do
            if g.ges ~= "tap" then kept[#kept + 1] = g end
        end
        gestures = kept
    end
    if #early > 0 then
        for _, g in ipairs(gestures) do early[#early + 1] = g end
        gestures = early
    end
    if late then
        for _, l in ipairs(late) do
            for _, g in ipairs(settle(self, l) or {}) do gestures[#gestures + 1] = g end
        end
    end
    return gestures
end

GestureDetector.feedEvent = function(self, tevs)
    local ok, gestures
    if api.enabled then
        ok, gestures = pcall(filter, self, tevs)
    else
        ok, gestures = pcall(inner_feed, self, tevs)
    end
    if ok then return gestures or {} end
    recover(self, gestures)
    return {}
end

-- KOReader resets its touch state when it blocks input (e.g. while a book opens); the filter follows. It
-- also starts over at slot 0 then, while the kernel goes on with the slot it used last: put that right.
if input and input.resetState then
    local inner_reset = input.resetState
    input.resetState = function(this, ...)
        api.resetContacts()
        local res = inner_reset(this, ...)
        if this.setupSlotData and hw_slot ~= this.cur_slot then
            pcall(function()
                this:setupSlotData(hw_slot)
                this:newFrame()
            end)
        end
        return res
    end
end

-- Hold and double-tap timers run gesture code too: guard them the same way.
if input and input.setTimeout then
    local inner_set = input.setTimeout
    input.setTimeout = function(this, slot, ges, cb, ...)
        local guarded = function(...)
            if ges == "hold" and api.enabled then
                local ok, aside, tap = pcall(putAside, this.gesture_detector, slot)
                if not ok then recover(this.gesture_detector, aside) end
                if aside then return tap end
            end
            local ok, res = pcall(cb, ...)
            if ok then return res end
            recover(this.gesture_detector, res)
            return nil
        end
        return inner_set(this, slot, ges, guarded, ...)
    end
end

-- The processor's speed is the Kindle's own business. (Its touch and screen drivers ask for full speed by themselves,
-- at every touch and every screen update. An earlier version of this file did that too, through scaling_governor. Never
-- again: when two programs write there at the same moment, this kernel blocks both of them for good, and with them
-- everything that touches or draws on the screen. The Kindle then stands still until it is restarted by force.)
local touch_t = -math.huge
--- Milliseconds since the screen was last touched. (Hush does its housekeeping when nobody is.)
function api.sinceTouch() return api.now() - touch_t end
--- Is a finger that counts on the glass right now?
function api.fingerDown()
    for _, c in pairs(contacts) do if c.state == "ok" then return true end end
    return false
end
--- A finger landed, or the Kindle woke up.
function api.touched() touch_t = api.now() end

-- 5. Status text in the strips (display only) ------------------------------------------------------
local strip_face
local strip_shown = {}  -- [which] = what the strip shows now; an unchanged strip is not drawn again

--- The strips have to be drawn again even if their text stays the same (after sleep, another app...).
function api.dirtyStrips() strip_shown = {} end
local holding = false
--- While true, strips are drawn but not refreshed: the page that is about to be shown takes them along.
function api.holdStrips(on) holding = on end

--- Shows strips that were drawn for a page that then did not come.
function api.flushStrips()
    if holding or Screen:getRotationMode() ~= 0 then return end
    for which in pairs(waiting) do
        local h = which == "top" and api.top or api.bottom
        waiting[which] = nil
        pcall(Screen.refreshUIImp, Screen, 0, which == "top" and 0 or (PH - api.bottom), PW, h)
    end
end

--- Paints up to three short texts into the top or bottom strip and refreshes just that strip.
-- @param which "top" or "bottom"; texts may be nil. Returns false when there is no strip to paint.
function api.paintStrip(which, left, center, right)
    if not api.viewport or not Screen.full_bb or Screen:getRotationMode() ~= 0 then
        strip_shown = {}
        return false
    end
    local h = which == "top" and api.top or api.bottom
    if h <= 0 then return false end
    local key = table.concat({ left or "", center or "", right or "", tostring(Screen.night_mode) }, "\1")
    local y = which == "top" and 0 or (PH - api.bottom)
    if strip_shown[which] == key then
        if waiting[which] and not holding then -- the page did not take it along
            waiting[which] = nil
            pcall(Screen.refreshUIImp, Screen, 0, y, PW, h)
        end
        return true
    end
    strip_shown[which] = key
    local bb = Screen.full_bb
    bb:paintRect(0, y, PW, h, Blitbuffer.COLOR_WHITE)
    strip_face = strip_face or Font:getFace("ffont", 15)
    local pad = Screen:scaleBySize(16)
    local function put(text, align, max_w)
        if not text or text == "" then return end
        local tw = TextWidget:new{ text = text, face = strip_face, max_width = max_w, fgcolor = Blitbuffer.COLOR_GRAY_5 }
        local size = tw:getSize()
        local x
        if align == "left" then
            x = pad
        elseif align == "right" then
            x = PW - pad - size.w
        else
            x = floor((PW - size.w) / 2)
        end
        tw:paintTo(bb, x, y + floor((h - size.h) / 2))
        tw:free()
    end
    local side_w = center and floor(PW * 0.3) or floor(PW * 0.46)
    put(left, "left", side_w)
    put(center, "center", floor(PW * 0.36))
    put(right, "right", side_w)
    if holding then
        waiting[which] = true
    else
        waiting[which] = nil
        pcall(Screen.refreshUIImp, Screen, 0, y, PW, h)
    end
    return true
end

function api.clearStrip(which) return api.paintStrip(which) end

-- 6. "Open the last book at start" must never become a crash loop: if the previous start died while
--    opening a book (Hush clears hush_opening once a book is ready), start on Home this once.
do
    local s = G_reader_settings
    if s and s:readSetting("start_with") == "last" then
        local last = s:readSetting("lastfile")
        if s:has("hush_opening") or lfs.attributes("/var/tmp/hush-stuck", "mode") then
            -- (After a standstill Home decides as well: hush-watch.sh knows whether that book is safe to open again.)
            s:saveSetting("start_with", "filemanager")
            s:makeTrue("hush_restore_start_last")
            logger.warn("Hush: last start died opening", s:readSetting("hush_opening") or "or stood still", "- starting on Home")
        elseif last and lfs.attributes(last, "mode") == "file" then
            s:saveSetting("hush_opening", last)
        end
        s:flush()
    end
end

api.tuneSoon(1)
api.tuneSoon(8)
api.touched()
logger.info("Hush: touch layer 3 ready; safe area", api.viewport and api.viewport.h or "off",
    "strips", api.top, api.bottom)
