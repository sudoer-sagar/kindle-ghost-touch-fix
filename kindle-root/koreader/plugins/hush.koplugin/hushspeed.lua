--[[
Hush: less waiting.
- KOReader's file browser lies under Home all the time. Its list is only made when somebody gets to see it.
- The first book after a start waits for KOReader's reading code and its fonts. Once Home is on the screen and
  nobody touches it, they are loaded piece by piece, so that the first book opens almost like any other.
- Off the cable, KOReader asks the Kindle's power service for more time whenever a book opens and every five
  minutes, and stands still until it answers. That took 9 seconds once. Here it is asked in the background.
- The battery's level and whether a cable is in come from the kernel's files instead of the power service.
]]

local Device = require("device")

local UIManager = require("ui/uimanager")
local logger = require("logger")
local time = require("ui/time")

local Kit = require("hushkit")

local Speed = {}

-- The file browser's list ------------------------------------------------------------------------------
local hidden = false

local function hookFileChooser()
    local FileChooser = require("ui/widget/filechooser")
    if rawget(FileChooser, "_hush_refresh") then return end
    local refresh = FileChooser.refreshPath
    FileChooser._hush_refresh = refresh
    FileChooser.refreshPath = function(this, ...)
        if hidden and this.name == "filemanager" then
            this._hush_stale = true
            return
        end
        this._hush_stale = nil
        return refresh(this, ...)
    end
    -- Should it ever be seen without notice, it is filled then.
    local paint = FileChooser.paintTo
    FileChooser.paintTo = function(this, ...)
        if this._hush_stale then
            hidden = false
            pcall(this.refreshPath, this)
        end
        return paint(this, ...)
    end
end

--- Home is about to cover the file browser.
function Speed.hideBrowser()
    local ok, err = pcall(hookFileChooser)
    if ok then hidden = true else logger.warn("Hush: file list:", err) end
end

--- The file browser is about to be seen.
function Speed.showBrowser(ui)
    hidden = false
    local list = ui and ui.file_chooser
    if list and list._hush_stale then
        local ok, err = pcall(list.refreshPath, list)
        if not ok then logger.warn("Hush: file list:", err) end
    end
end

-- The power service ---------------------------------------------------------------------------------------
local function askPower()
    local api = Kit.touchApi()
    if api and api.asleep then return end
    if api and api.sinceTouch and api.sinceTouch() < 1000 then return UIManager:scheduleIn(1, askPower) end
    os.execute("lipc-set-prop -i com.lab126.powerd touchScreenSaverTimeout 1 >/dev/null 2>&1 &")
end

local function number(file)
    local f = file and io.open(file, "r")
    if not f then return end
    local n = f:read("*n")
    f:close()
    return n
end

--- KOReader asks the power service for the battery's level and the cable, every minute and whenever a cable goes in or
-- out, and stands still until it answers. After a cable was plugged in, it did not answer for 9 seconds.
-- The kernel has both in files that can be read at once. Without them the service is asked as before.
function Speed.batteryFiles(powerd)
    local level, cable = powerd.batt_capacity_file, powerd.is_charging_file
    if not powerd.lipc_handle or rawget(powerd, "_hush_files") or not number(level) or not number(cable) then return end
    powerd._hush_files = true
    local ask_level, ask_cable = powerd.getCapacityHW, powerd.isChargingHW
    powerd.getCapacityHW = function(this) return number(level) or ask_level(this) end
    powerd.isChargingHW = function(this)
        local n = number(cable)
        if n == nil then return ask_cable(this) end
        return n == 1
    end
end

--- Called once at the start.
function Speed.init()
    local powerd = Device:isKindle() and Device:getPowerDevice()
    if powerd then Speed.batteryFiles(powerd) end
    if powerd and powerd.resetT1Timeout and not rawget(powerd, "_hush_t1") then
        powerd._hush_t1 = powerd.resetT1Timeout
        powerd.resetT1Timeout = function()
            UIManager:unschedule(askPower)
            UIManager:scheduleIn(2, askPower)
        end
    end
    -- 15 seconds after every wake-up KOReader asks the power service whether an alarm did it. Without an alarm of its
    -- own there is nothing to ask.
    if powerd and powerd.checkUnexpectedWakeup and not rawget(powerd, "_hush_wakeup") then
        powerd._hush_wakeup = powerd.checkUnexpectedWakeup
        powerd.checkUnexpectedWakeup = function(this)
            local alarms = this.device and this.device.wakeup_mgr
            if not Device.screen_saver_mode or not alarms or not alarms:isWakeupAlarmScheduled() then return end
            return this:_hush_wakeup()
        end
    end
    -- Leaves a line in crash.log when a plugin holds up the opening of a book.
    local PluginLoader = require("pluginloader")
    if not rawget(PluginLoader, "_hush_create") then
        local create = PluginLoader.createPluginInstance
        PluginLoader._hush_create = create
        PluginLoader.createPluginInstance = function(this, plugin, ...)
            local from = time.now()
            local ok, instance = create(this, plugin, ...)
            local ms = time.to_ms(time.now() - from)
            if ms >= 500 then logger.warn("Hush: slow plugin:", plugin and plugin.name, ms, "ms") end
            return ok, instance
        end
    end
end

-- Reading code, ahead of time ----------------------------------------------------------------------------
local PIECES = {
    "ui/data/creoptions", "document/koptinterface", "ui/data/koptoptions", "ui/widget/fontchooser",
    "ui/widget/configdialog", "ui/widget/dictquicklookup",
    "apps/reader/modules/readerfooter", "apps/reader/modules/readerhighlight", "apps/reader/modules/readertypography",
    "apps/reader/modules/readerview", "apps/reader/modules/readerannotation", "apps/reader/modules/readerbookmark",
    "apps/reader/modules/readerconfig", "apps/reader/modules/readerlink", "apps/reader/modules/readerstyletweak",
    "apps/reader/modules/readerrolling", "apps/reader/modules/readertoc", "apps/reader/modules/readersearch",
    "apps/reader/readerui",
}
local QUIET_MS = 1500 -- nothing is loaded while the screen is in use
local FONTS_MS = 40   -- fonts are read for this long at a time
local at, task
local fonts, next_font -- the engine's list of fonts, read one after the other
local longest, longest_name = 0, ""

--- The engine reads every font once, 1.5 seconds on the Kindle: that must not hold up a tap. So the fonts are read
-- in small helpings, and the engine's own start then finds nothing left to read.
-- @return true when the engine is ready
local function fontStep()
    local cre = require("libs/libkoreader-cre")
    local FontList = require("fontlist")
    if not fonts then
        fonts, next_font = {}, 1
        for _, file in ipairs(FontList:getFontList()) do
            if not file:find("/urw/") and not file:find("/nerdfonts/symbols.ttf") then fonts[#fonts + 1] = file end
        end
        return false
    end
    local from = time.now()
    while fonts[next_font] do
        pcall(cre.registerFont, fonts[next_font])
        next_font = next_font + 1
        if time.to_ms(time.now() - from) >= FONTS_MS then return false end
    end
    local list = FontList.getFontList
    FontList.getFontList = function() return {} end
    local ok, err = pcall(function() require("document/credocument"):engineInit() end)
    FontList.getFontList = list
    if not ok then logger.warn("Hush: reading engine:", err) end
    return true
end

local function step()
    task = nil
    local api = Kit.touchApi()
    if api and api.asleep then return Speed.preload(2) end
    if api and api.sinceTouch and api.sinceTouch() < QUIET_MS then return Speed.preload(1) end
    local from, name = time.now(), PIECES[at + 1]
    local done = true
    if name then
        local ok, err = pcall(require, name)
        if not ok then logger.warn("Hush: could not load", name, err) end
    else
        name = "fonts"
        local ok, ready = pcall(fontStep)
        if not ok then logger.warn("Hush: reading engine:", ready) end
        done = not ok or ready
    end
    local ms = time.to_ms(time.now() - from)
    if ms > longest then longest, longest_name = ms, name end
    if done then at = at + 1 end
    if at > #PIECES then
        logger.info("Hush: ready for the first book; the longest step took", longest, "ms:", longest_name)
    else
        Speed.preload(0.03)
    end
end

--- Loads the next piece in a while. Does nothing when everything is there.
function Speed.preload(seconds)
    at = at or 0
    if task or at > #PIECES then return end
    task = step
    UIManager:scheduleIn(seconds or 1, step)
end

--- A book is being opened: that loads the rest by itself.
function Speed.stop()
    if task then UIManager:unschedule(step); task = nil end
    at = #PIECES + 1
end

function Speed.state() return at or 0, #PIECES + 1 end -- (for tests)

return Speed
