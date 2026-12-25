--[[
GhostLab touch recorder (KOReader user patch).

A one-shot, fully timed recording session used to measure ghost touches, so a better
touch filter can be designed from real data. Nothing on screen needs a tap: every step
advances on a timer.

Runs only when koreader/ghostlab/RECORD exists. That file is renamed to RECORD.started
when the session begins and removed when it ends, so it runs once per request.
While recording, every touch is swallowed (nothing in KOReader reacts) and logged to
koreader/ghostlab/touch-<date>-<time>.csv:
  H,...                       header (screen size, model)
  P,<mono_us>,<phase>,<tx>,<ty>   phase start (+ on-screen target, in screen pixels)
  R,<mono_us>,<sec.usec>,<type>,<code>,<value>   raw evdev event (after KOReader's rotation fix-up)
  F,<mono_us>,<slot>,<id>,<x>,<y>                contact state fed to the gesture detector
  E,<mono_us>                 end of session
]]

local lfs = require("libs/libkoreader-lfs")
local DataStorage = require("datastorage")

local LAB = DataStorage:getDataDir() .. "/ghostlab"
local FLAG = LAB .. "/RECORD"
if lfs.attributes(FLAG, "mode") ~= "file" then
    return
end
os.rename(FLAG, FLAG .. ".started")

local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local GestureDetector = require("device/gesturedetector")
local TextBoxWidget = require("ui/widget/textboxwidget")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local logger = require("logger")
local time = require("ui/time")

local Screen = Device.screen
local W, H = Screen:getWidth(), Screen:getHeight()

local logf = io.open(string.format("%s/touch-%s.csv", LAB, os.date("%Y%m%d-%H%M%S")), "w")
if not logf then
    logger.err("[GhostLab] cannot open log file in", LAB)
    return
end

local function now_us()
    return time.to_us(time.now())
end

local function out(line)
    if logf then
        logf:write(line, "\n")
    end
end

local recording = false -- log touches
local swallow = false   -- hide touches from KOReader

out(string.format("H,model=%s,w=%d,h=%d,rotation=%s,dpi=%s,koreader_dir=%s",
    tostring(Device.model), W, H, tostring(Screen:getRotationMode()),
    tostring(Device.display_dpi), tostring(lfs.currentdir())))

-- 1. Raw evdev events (instance hook; KOReader calls self:handleTouchEv(ev) for EV_ABS/EV_SYN).
local input = Device.input
local orig_touch = input.handleTouchEv
input.handleTouchEv = function(self, ev)
    if recording then
        local ok, line = pcall(string.format, "R,%.0f,%d.%06d,%d,%d,%d",
            now_us(), ev.time.sec, ev.time.usec, ev.type, ev.code, ev.value)
        if ok then out(line) end
    end
    return orig_touch(self, ev)
end

-- 2. Contact frames as KOReader sees them; swallow them so no gesture is produced.
local inner_feed = GestureDetector.feedEvent
GestureDetector.feedEvent = function(self, tevs)
    if recording and type(tevs) == "table" then
        local t = now_us()
        for _, s in ipairs(tevs) do
            if type(s) == "table" then
                out(string.format("F,%.0f,%s,%s,%s,%s", t,
                    tostring(s.slot), tostring(s.id), tostring(s.x), tostring(s.y)))
            end
        end
    end
    if swallow then
        return {}
    end
    return inner_feed(self, tevs)
end

-- 3. Full-screen instruction widget.
local function T(nx, ny)
    return { math.floor(W * nx), math.floor(H * ny) }
end

local TAP = "Part 2 of 4\n\nTAP the circle 2 or 3 times\n(normal quick taps)\n\n%d"
local HOLD = "Part 3 of 4\n\nPRESS AND HOLD the circle for about 1 second, then lift.\nDo it twice.\n\n%d"
local phases = {
    { name = "intro", secs = 20, text = "TOUCH RECORDING\n\nThis measures how your screen's ghost touches behave, so a better interface can be built.\n\nEverything moves on by itself. You never need to tap to continue.\n\nStarting in %d s" },
    { name = "rest1", secs = 90, text = "Part 1 of 4\n\nPut the Kindle down on a table.\n\nDO NOT TOUCH the screen.\n\n%d s left" },
    { name = "tap_center",       secs = 7, target = T(0.50, 0.50), text = TAP },
    { name = "tap_top_left",     secs = 7, target = T(0.15, 0.12), text = TAP },
    { name = "tap_top_right",    secs = 7, target = T(0.85, 0.12), text = TAP },
    { name = "tap_bottom_left",  secs = 7, target = T(0.15, 0.88), text = TAP },
    { name = "tap_bottom_right", secs = 7, target = T(0.85, 0.88), text = TAP },
    { name = "tap_left_edge",    secs = 7, target = T(0.08, 0.50), text = TAP },
    { name = "tap_right_edge",   secs = 7, target = T(0.92, 0.50), text = TAP },
    { name = "hold_center",      secs = 9, target = T(0.50, 0.50), text = HOLD },
    { name = "hold_lower_left",  secs = 9, target = T(0.25, 0.72), text = HOLD },
    { name = "hold_upper_right", secs = 9, target = T(0.75, 0.28), text = HOLD },
    { name = "swipe_left",  secs = 12, text = "Part 3 of 4\n\nSWIPE LEFT across the middle of the screen\n(right to left), 3 times\n\n%d" },
    { name = "swipe_right", secs = 12, text = "Part 3 of 4\n\nSWIPE RIGHT across the middle of the screen\n(left to right), 3 times\n\n%d" },
    { name = "swipe_down",  secs = 10, text = "Part 3 of 4\n\nSWIPE DOWN from the top half of the screen, 3 times\n\n%d" },
    { name = "rest2", secs = 45, text = "Part 4 of 4\n\nPut the Kindle down again.\n\nDO NOT TOUCH the screen.\n\n%d s left" },
    { name = "done", text = "Finished - thank you!\n\nPlug the Kindle into the PC,\nthen hold the power button for about 40 seconds to restart it.\n\n(The screen ignores touches until then.)" },
}

local Lab = WidgetContainer:extend{
    name = "GhostLab",
    covers_fullscreen = true,
    text = "",
    target = nil,
    text_y = 0,
}

function Lab:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = W, h = H }
    self.face = Font:getFace("cfont", 22)
end

function Lab:paintTo(bb, x, y)
    bb:paintRect(x, y, W, H, Blitbuffer.COLOR_WHITE)
    local margin = math.floor(W * 0.07)
    local tb = TextBoxWidget:new{
        text = self.text,
        face = self.face,
        width = W - 2 * margin,
        alignment = "center",
    }
    tb:paintTo(bb, x + margin, y + self.text_y)
    tb:free()
    if self.target then
        local r = math.floor(W * 0.07)
        bb:paintCircle(self.target[1], self.target[2], r, Blitbuffer.COLOR_BLACK, math.floor(r * 0.3))
        bb:paintCircle(self.target[1], self.target[2], math.floor(r * 0.25), Blitbuffer.COLOR_BLACK)
    end
end

local lab = Lab:new{}
local idx = 0
local phase_end = 0
local last_shown = -1

local function phase_text()
    local p = phases[idx]
    if not p.secs then
        return p.text
    end
    local left = math.max(0, math.ceil((phase_end - now_us()) / 1e6))
    return string.format(p.text, left), left
end

local function set_phase(i)
    idx = i
    local p = phases[i]
    lab.target = p.target
    if p.target then
        lab.text_y = (p.target[2] > H / 2) and math.floor(H * 0.06) or math.floor(H * 0.58)
    else
        lab.text_y = math.floor(H * 0.25)
    end
    phase_end = now_us() + (p.secs or 0) * 1e6
    out(string.format("P,%.0f,%s,%s,%s", now_us(), p.name,
        p.target and tostring(p.target[1]) or "", p.target and tostring(p.target[2]) or ""))
    if logf then logf:flush() end
end

local function finish()
    recording = false
    out(string.format("E,%.0f", now_us()))
    if logf then
        logf:close()
        logf = nil
    end
    os.remove(FLAG .. ".started")
    os.execute("lipc-set-prop com.lab126.powerd preventScreenSaver 0 >/dev/null 2>&1")
    -- swallow stays on: the done screen asks for a restart.
end

local function tick()
    local changed = false
    if phases[idx].secs and now_us() >= phase_end and idx < #phases then
        set_phase(idx + 1)
        changed = true
    end
    local text, left = phase_text()
    lab.text = text
    if changed then
        UIManager:setDirty(lab, "full")
    elseif left and left ~= last_shown and (left % 5 == 0 or left <= 3) then
        UIManager:setDirty(lab, "ui")
    end
    last_shown = left or -1
    if phases[idx].name == "done" then
        finish()
        return
    end
    if logf then logf:flush() end
    UIManager:scheduleIn(1, tick)
end

UIManager:scheduleIn(4, function()
    os.execute("lipc-set-prop com.lab126.powerd preventScreenSaver 1 >/dev/null 2>&1")
    recording = true
    swallow = true
    set_phase(1)
    lab.text = phase_text()
    UIManager:show(lab, "full")
    UIManager:scheduleIn(1, tick)
end)

logger.info("[GhostLab] recorder armed, log in", LAB)
