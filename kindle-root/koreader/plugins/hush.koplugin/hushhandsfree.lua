--[[
Hands-free pages: the pages turn by themselves, for reading while eating or lying down.

Started from Navigate inside a book. Any touch pauses and brings a card (Keep reading, Slower, Faster, Stop). It stops
by itself after 15 turns without a touch (a sleeping reader), on the last page, on sleep, on leaving the book and when
any window opens (so also when a computer is connected and Hush asks; a charger changes nothing).

The Kindle stays awake only while pages are turning: KOReader's own sleep timer is paused, and the Kindle's 10 minute
timer is set back at every turn (the way KOReader itself does it). Nothing is switched off in the system, so there is
nothing that could stay switched off after a crash.
]]

local Device = require("device")
local Event = require("ui/event")
local PluginShare = require("pluginshare")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local logger = require("logger")
local time = require("ui/time")

local Kit = require("hushkit")
local Screens = require("hushscreens")
local Overlays = require("hushreader")
local S = Kit.S

local MAX_ALONE = 15 -- turns without a touch
local DEFAULT_SECS, MIN_SECS, MEASURED_MIN, MAX_SECS = 60, 10, 15, 180

local HandsFree = {}
HandsFree.__index = HandsFree

local active -- the one that is on, if any

-- What ends a gesture. Anything else (the start of a swipe or a hold) is only swallowed.
local ENDS = { tap = true, double_tap = true, two_finger_tap = true, hold = true, swipe = true, two_finger_swipe = true,
    multiswipe = true, pan_release = true, two_finger_pan_release = true, pinch = true, spread = true, rotate = true,
    inward_pan = true, outward_pan = true }

local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end

-- A window that opens over the book ends it. (Messages that go away by themselves don't count.)
local watching = false
local function watchWindows()
    if watching then return end
    watching = true
    local show = UIManager.show
    UIManager.show = function(um, widget, ...)
        show(um, widget, ...)
        local hf = active
        if hf and widget and not widget.toast and not widget.invisible and widget ~= hf.card then
            local ok, err = pcall(hf.stop, hf, "window")
            if not ok then logger.warn("Hush: hands-free:", err) end
        end
    end
end

local function stayAwake()
    local ok, err = pcall(function()
        local powerd = Device:getPowerDevice()
        if powerd.resetT1Timeout then powerd:resetT1Timeout() end
    end)
    if not ok then logger.warn("Hush: hands-free:", err) end
end

function HandsFree:holdSleep()
    if self.holding then return end
    self.holding = true
    self.slept_before = PluginShare.pause_auto_suspend
    PluginShare.pause_auto_suspend = true
    stayAwake()
end

--- Lets the Kindle sleep again. `rearm`: start KOReader's sleep timers anew, so that the full time counts from now
--- (and not from the last touch, a quarter of an hour ago).
function HandsFree:releaseSleep(rearm)
    if not self.holding then return end
    self.holding = false
    PluginShare.pause_auto_suspend = self.slept_before
    local as = rearm and self.ui.autosuspend
    if not as then return end
    pcall(function()
        as.last_action_time = UIManager:getElapsedTimeSinceBoot()
        as:_unschedule()
        as:_start()
        if as._unschedule_kindle then
            as:_unschedule_kindle()
            as:_start_kindle()
        end
    end)
end

-- Pace ------------------------------------------------------------------------------------------------------
function HandsFree:pace()
    local own = self.ui.doc_settings and self.ui.doc_settings:readSetting("hush_handsfree_secs")
    if own then return clamp(own, MIN_SECS, MAX_SECS) end
    local measured = Overlays.timeFor(self.ui, 1)
    if not measured then return DEFAULT_SECS end
    return clamp(math.floor(measured + 0.5), MEASURED_MIN, MAX_SECS)
end

--- dir 1 = slower, -1 = faster: about a fifth at a time, in steps of 5 seconds.
function HandsFree:nextPace(dir)
    local now = self.secs
    local step = math.max(5, 5 * math.floor(now * 0.2 / 5 + 0.5))
    return clamp(5 * math.floor((now + dir * step) / 5 + 0.5), MIN_SECS, MAX_SECS)
end

function HandsFree:setPace(secs)
    self.secs = secs
    if self.ui.doc_settings then self.ui.doc_settings:saveSetting("hush_handsfree_secs", secs) end
end

local function paceText(secs)
    local m, s = math.floor(secs / 60), secs % 60
    if m == 0 then return string.format("One page every %d seconds", s) end
    if s == 0 then return m == 1 and "One page every minute" or string.format("One page every %d minutes", m) end
    return string.format("One page every %d min %d s", m, s)
end

-- Turning ---------------------------------------------------------------------------------------------------
function HandsFree:schedule()
    UIManager:unschedule(self.task)
    if not self.paused then UIManager:scheduleIn(self.secs, self.task) end
end

local function lastPage(ui)
    local page, total = Overlays.pageInfo(ui)
    return page >= total
end

function HandsFree:tick()
    local ui = self.ui
    local top = UIManager:getTopmostVisibleWidget()
    if not ui.document or (top and top ~= ui) then return self:stop("window") end
    if lastPage(ui) then return self:stop("end") end
    if self.alone >= MAX_ALONE then return self:stop("alone") end
    self.alone = self.alone + 1
    self.turning = true
    ui:handleEvent(Event:new("GotoViewRel", 1))
    self.turning = false
    if lastPage(ui) then return self:stop("end") end
    stayAwake()
    self:schedule()
end

--- A page change that was not ours: the page gets its full time.
function HandsFree:onPageUpdate()
    if not self.turning and not self.paused then self:schedule() end
end

function HandsFree:onGesture(ges)
    if self.paused then return false end
    if ges and ENDS[ges.ges] then self:pause() end
    return true -- the touch that pauses does nothing else
end

-- The card ----------------------------------------------------------------------------------------------------
local Card = Screens.Panel:extend{ name = "hush_handsfree", hf = nil }

function Card:init()
    self.guard_until = time.now() + time.ms(400) -- a second touch right after the first presses nothing
    self.card_w = S(780)
    Screens.Panel.init(self)
end

function Card:handleEvent(event)
    if event.handler == "onGesture" and time.now() < self.guard_until then return true end
    return Screens.Panel.handleEvent(self, event)
end

function Card:build()
    local W, hf = self.inner_w, self.hf
    local slower, faster = hf:nextPace(1), hf:nextPace(-1)
    local function step(secs)
        return function()
            hf:setPace(secs)
            self:update()
        end
    end
    local vg = VerticalGroup:new{
        align = "center",
        Kit.text{ text = "Paused", kind = "bold", size = 22, max_width = W },
        Kit.vspace(8),
        Kit.text{ text = paceText(hf.secs), size = 17, gray = true, max_width = W },
        Kit.vspace(26),
        Kit.button{ text = "Keep reading", primary = true, width = W, height = S(104), size = 20, show_parent = self,
            callback = function() hf:resume() end },
        Kit.vspace(20),
        Kit.buttonRow({
            { text = "Slower", size = 18, enabled = slower ~= hf.secs, callback = step(slower) },
            { text = "Faster", size = 18, enabled = faster ~= hf.secs, callback = step(faster) },
        }, W, S(20), S(96), self),
        Kit.vspace(32),
        Kit.button{ text = "Stop", width = W, height = S(92), size = 18, show_parent = self,
            callback = function() hf:stop("card") end },
    }
    return nil, nil, vg
end

-- Beside the card: go on.
function Card:onTapOut(_, ges)
    if not self:inCard(ges.pos) then self.hf:resume() end
    return true
end
Card.onSwipeOut = Card.onTapOut

-- Something else took the card away: never go on by itself after that.
function Card:onCloseWidget()
    self._closed = true
    if self.hf.card == self then self.hf:stop("closed") end
end

function HandsFree:closeCard()
    local card = self.card
    self.card = nil
    if card then card:close() end
end

function HandsFree:pause()
    self.paused = true
    self.alone = 0
    UIManager:unschedule(self.task)
    self:releaseSleep(true) -- while it waits, the Kindle may sleep as usual
    self.card = Card:new{ hf = self, ui = self.ui }
    self.card:show()
end

function HandsFree:resume()
    if active ~= self then return end
    self:closeCard()
    self.paused = false
    self.alone = 0
    self:holdSleep()
    self:schedule()
end

--- why: "card", "closed", "window", "end", "alone", "sleep", "leave"
function HandsFree:stop(why)
    if active ~= self then return end
    active = nil
    self.plugin._handsfree = nil
    UIManager:unschedule(self.task)
    local quiet = why == "sleep" or why == "leave"
    self:releaseSleep(not quiet)
    if self.card then
        if why == "window" then -- (we are inside UIManager:show: close the card right after)
            local card = self.card
            self.card = nil
            UIManager:nextTick(function() card:close() end)
        else
            self:closeCard()
        end
    end
    logger.info("Hush: hands-free off:", why)
    if quiet then return end
    self.plugin._strips_fresh = nil
    self.plugin:schedulePaint() -- take the sign away
    if why == "alone" then
        Screens.toast("Pages stopped: no touch for a while.")
    elseif why == "end" then
        Screens.toast("Last page. Pages no longer turn.")
    end
end

local M = {}

--- Turns the pages of the open book by themselves, from now on.
function M.start(plugin)
    local ui = plugin.ui
    if not ui.document or active and active.ui == ui then return end
    if active then active:stop("leave") end
    if lastPage(ui) then
        Screens.toast("This is the last page.")
        return
    end
    watchWindows()
    local hf = setmetatable({ plugin = plugin, ui = ui, alone = 0, paused = false }, HandsFree)
    hf.task = function()
        local ok, err = xpcall(hf.tick, debug.traceback, hf)
        if not ok then
            logger.err("Hush: hands-free:", err)
            hf:stop("leave")
        end
    end
    hf.secs = hf:pace()
    active = hf
    plugin._handsfree = hf
    hf:holdSleep()
    hf:schedule()
    plugin._strips_fresh = nil -- (painted already for a page that has just come? The sign is not on them.)
    plugin:schedulePaint()
    return hf
end

return M
