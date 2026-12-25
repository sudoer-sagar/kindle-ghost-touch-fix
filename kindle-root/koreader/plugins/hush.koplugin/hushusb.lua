--[[
Hush "Connect to computer": the Kobo-style USB drive mode for a Kindle running KOReader.

KOReader runs from the Kindle's own drive, so it cannot stay open while a computer has that drive.
Connect closes KOReader with exit code 86. koreader.sh then starts hush-usb.sh from /var/tmp (outside
the drive) and lets the Kindle's USB drive mode start; hush-usb.sh starts KOReader again afterwards and
says in /var/tmp/hush-usb.result how the session ended:
    ejected    the computer ejected the drive      -> never connect again until the cable was out
    released   "Safely remove" on the computer     -> nothing to do; a computer that is there later is a new one
    unplugged  the power went: cable pulled        -> connect again if it comes back within two minutes
    lost       the computer went away              -> connect again when a computer is back
    nousb      drive mode never started            -> no computer answered: go on waiting for one;
                                                      there was one: leave it until the cable was out
    blinks=N      short drops that hush-usb.sh kept from everybody
    cable=out     the cable is out by now
    stuck=yes     the USB port did not answer any more: only a restart of the Kindle helps
    readonly=yes  the Kindle's drive has errors and cannot be written

Everything here reads small files in /sys and uses timers: no lipc and no waiting on the interface thread.
The state that must survive a restart of KOReader is in the setting "hush_usb":
    hold  true: do nothing on this cable (ejected, or "Keep reading") until the cable was out
    want  when a session ended without an eject
    drops when the last ones did, to notice a bad cable
Times are seconds since the Kindle was started, so that a clock that is set does not matter; "boot" says which
start that was, and a new one ends all of this.
]]

local Device = require("device")
local InfoMessage = require("ui/widget/infomessage")
local UIManager = require("ui/uimanager")
local logger = require("logger")

local Kit = require("hushkit")

local USB = {
    EXIT_CODE = 86,
    GADGETS = "/sys/class/udc",
    SUPPLIES = "/sys/class/power_supply",
    RESULT_FILE = "/var/tmp/hush-usb.result",
    BOOT_ID = "/proc/sys/kernel/random/boot_id",
    NOTICE_S = 10,       -- "Connect right away": time to say no
    POLL_S = 2,
    HELD_POLL_S = 5,
    OFFLINE_READS = 3,   -- so many readings without power, a second apart, mean: the cable is out
    WANT_S = 12 * 3600,  -- a lost session is forgotten after this
    PULLED_S = 120,      -- ... and one that ended with the cable pulled out after this
    DROPS_MAX = 3,       -- so many lost sessions within DROPS_S: stop, the cable is bad
    DROPS_S = 600,
    dialog = nil,
}

local MODES = {
    { id = "auto", text = "Connect right away" },
    { id = "ask", text = "Ask first" },
    { id = "nothing", text = "Do nothing" },
}

local function uptime()
    local f = io.open("/proc/uptime", "r")
    local s = f and tonumber((f:read("*l") or ""):match("^[%d.]+"))
    if f then f:close() end
    return math.floor(s or os.time())
end

--- Less than so many seconds ago?
local function recent(t, seconds)
    return type(t) == "number" and t <= uptime() and uptime() - t < seconds
end

local function readLine(path)
    local f = io.open(path, "r")
    if not f then return end
    local line = f:read("*l")
    f:close()
    return line
end

local function state()
    local s = G_reader_settings:readSetting("hush_usb")
    if type(s) ~= "table" then
        s = {}
        G_reader_settings:saveSetting("hush_usb", s)
    end
    USB.boot = USB.boot or readLine(USB.BOOT_ID)
    if USB.boot and s.boot ~= USB.boot then -- the Kindle was restarted: nobody knows what the cable did meanwhile
        s.boot, s.hold, s.want, s.pulled, s.drops = USB.boot, nil, nil, nil, nil
    end
    return s
end

local function save(changes)
    local s = state()
    for k, v in pairs(changes) do s[k] = v or nil end
    G_reader_settings:flush()
end

--- "auto", "ask" or "nothing". (Whoever had switched off the question of earlier versions is left alone.)
function USB.mode()
    local s = Kit.settings()
    if s.usb_mode then return s.usb_mode end
    return s.ask_usb == false and "nothing" or "auto"
end

function USB.setMode(mode)
    Kit.settings().usb_mode = mode
    save{ hold = false }
    USB.kick(1)
end

--- The row for the settings page: { label, value, callback }.
function USB.settingsRow(refresh)
    local current, value = USB.mode(), ""
    for _, m in ipairs(MODES) do
        if m.id == current then value = m.text end
    end
    return { "When a computer is connected", value, function()
        require("hushscreens").choose{
            title = "When a computer is connected",
            info = "A phone charger is never affected.",
            options = MODES, current = current,
            on_pick = function(id) USB.setMode(id); refresh() end,
        }
    end }
end

local function eachEntry(dir, fn)
    pcall(function()
        for name in require("libs/libkoreader-lfs").dir(dir) do
            if not name:match("^%.") then fn(name) end
        end
    end)
end

--- Is there a computer on the other end of the cable? (A charger never gets as far as "configured".)
function USB.computer()
    local found = false
    eachEntry(USB.GADGETS, function(name)
        found = found or (readLine(USB.GADGETS .. "/" .. name .. "/state") or ""):match("^configured") ~= nil
    end)
    return found
end

--- Is there power on the cable? Read from the kernel; asks KOReader only where the kernel says nothing.
function USB.powered()
    local known, on = false, false
    eachEntry(USB.SUPPLIES, function(name)
        if name:match("bat") then return end
        local v = readLine(USB.SUPPLIES .. "/" .. name .. "/online")
        if v then
            known = true
            on = on or v:match("^1") ~= nil
        end
    end)
    if known then return on end
    return Kit.charging()
end

local function currentUI()
    local reader = package.loaded["apps/reader/readerui"]
    if reader and reader.instance then return reader.instance end
    local fm = package.loaded["apps/filemanager/filemanager"]
    return fm and fm.instance
end

--- Would closing KOReader destroy something right now: words being typed, or books coming in over Wi-Fi?
local function busy()
    local transfer = package.loaded["hushtransfer"]
    if transfer and transfer.Server.uploading then return true end
    for _, w in ipairs(UIManager._window_stack) do
        local page = w.widget
        if page and (page._input_widget or (page.name == "hush_transfer" and not page._closed)) then return true end
    end
    return false
end

--- Closes KOReader so the Kindle's USB drive mode can start.
function USB.connect(ui)
    if USB.leaving then return end
    USB.leaving = true
    ui = ui or currentUI()
    USB.stop()
    save{ hold = false, want = false }
    logger.info("Hush: leaving KOReader for USB drive mode")
    local transfer = package.loaded["hushtransfer"]
    if transfer then pcall(transfer.Server.stop) end
    UIManager:show(InfoMessage:new{
        text = "Connecting\u{2026} This takes up to half a minute.\n\nWhen you have copied your books, eject the Kindle on the computer.",
    })
    UIManager:forceRePaint()
    UIManager:scheduleIn(0.3, function()
        pcall(Kit.saveIndex)
        pcall(function() G_reader_settings:saveSetting("hush_usb_books", #Kit.bookPaths()) end)
        if ui and ui.onClose then
            local ok, err = pcall(ui.onClose, ui)
            if not ok then logger.warn("Hush: closing before USB failed:", err) end
        end
        G_reader_settings:flush()
        UIManager:quit(USB.EXIT_CODE)
    end)
end

--- From a menu: ask first, and warn when no cable seems to be plugged in.
function USB.connectFromMenu(ui)
    local Screens = require("hushscreens")
    Screens.confirm{
        title = "Connect to computer",
        text = (USB.powered() and "" or "Plug the Kindle into the computer with its USB cable first.\n\n")
            .. "Hush closes while you copy books. Put them in the \u{201C}documents\u{201D} folder, then eject the Kindle on the computer: Hush opens again by itself.",
        ok_text = "Connect",
        on_ok = function() USB.connect(ui) end,
    }
end

--- Closes the question without it counting as an answer.
local function dismiss()
    local dialog = USB.dialog
    USB.dialog = nil
    if dialog then dialog:close() end
end

--- The question ("ask") or the short notice before connecting by itself (auto).
local function card(auto, again)
    local dialog
    local info
    if auto then
        info = string.format("%sConnecting in %d seconds. Only charging? Tap Keep reading.",
            again and "The computer is back. " or "", USB.NOTICE_S)
    else
        info = "Copy books now? Only charging? Tap Keep reading."
    end
    dialog = require("hushscreens").choose{
        title = "Connected to a computer",
        info = info,
        options = { { id = "stay", text = "Keep reading" }, { id = "connect", text = "Connect", primary = true } },
        columns = 2,
        cancel_text = false,
        on_pick = function(id)
            dialog.answered = true
            if id == "connect" then USB.connect() end
        end,
        close_callback = function()
            if USB.dialog ~= dialog then return end -- closed by Hush itself
            USB.dialog = nil
            save{ hold = true, want = false } -- the owner said no: until the cable was out
            UIManager:nextTick(function()
                -- A tap beside the card (turning a page, say) means no as well. Say so, and how to change one's mind.
                if dialog.answered then return end
                UIManager:show(InfoMessage:new{ timeout = 4,
                    text = "Not connected.\n\nTo connect: Discover, then Connect to computer." })
            end)
        end,
    }
    USB.dialog = dialog
    -- A tap that was meant to turn the page must not press a button that has only just appeared.
    local time = require("ui/time")
    local guard, handle = time.now() + time.ms(700), dialog.handleEvent
    dialog.handleEvent = function(this, event)
        if event.handler == "onGesture" and time.now() < guard then return true end
        return handle(this, event)
    end
    if not auto then return end
    UIManager:scheduleIn(USB.NOTICE_S, function()
        if USB.dialog ~= dialog or USB.asleep then return end
        dismiss()
        if USB.powered() and USB.computer() and not busy() then USB.connect() else USB.kick(USB.POLL_S) end
    end)
end

--- The watcher. It runs only while the cable has power (and a few seconds after, to be sure it is out).
function USB.tick()
    USB.polling = false
    if USB.leaving or USB.asleep then return end
    if Device.screen_saver_mode then return USB.kick(USB.HELD_POLL_S) end -- (on its way to sleep, or waking up)
    if not USB.powered() then
        USB.offline = (USB.offline or 0) + 1
        USB.seen = 0
        if USB.offline < USB.OFFLINE_READS then return USB.kick(1) end
        dismiss()
        if state().hold then save{ hold = false } end
        return -- the next "Charging" starts it again
    end
    USB.offline = 0
    local s, mode = state(), USB.mode()
    if s.hold or mode == "nothing" or USB.dialog then return USB.kick(USB.HELD_POLL_S) end
    if not USB.computer() then
        USB.seen = 0
        return USB.kick(USB.POLL_S)
    end
    USB.seen = (USB.seen or 0) + 1
    if USB.seen < 2 or busy() then return USB.kick(USB.POLL_S) end
    USB.seen = 0
    local again = recent(s.want, s.pulled and USB.PULLED_S or USB.WANT_S)
    local ok, err = pcall(card, again or mode == "auto", again)
    if not ok then logger.warn("Hush: usb question failed:", err) end
    USB.kick(USB.HELD_POLL_S)
end

function USB.stop()
    UIManager:unschedule(USB.tick)
    USB.polling = false
end

function USB.kick(delay)
    UIManager:unschedule(USB.tick)
    USB.polling = true
    UIManager:scheduleIn(delay, USB.tick)
end

--- The Kindle was plugged in.
function USB.onCharging()
    USB.asleep = false
    USB.offline, USB.seen = 0, 0
    USB.kick(1.5) -- (the computer needs a moment to say hello)
end

function USB.onNotCharging()
    -- (Believed only when the kernel says so too: a full battery is not a pulled cable.)
    if USB.asleep then -- nobody watches the cable now, and it may be in again before the Kindle wakes up
        if not USB.powered() then save{ hold = false } end
        return
    end
    USB.kick(0.5)
end

--- The Kindle goes to sleep: nothing may count down or connect now.
function USB.onSleep()
    USB.asleep = true
    USB.stop()
    dismiss()
end

--- It woke up: look at the cable again, whatever happened to it meanwhile.
function USB.onWake()
    USB.asleep = false
    USB.offline, USB.seen = 0, 0
    USB.kick(1.5)
end

--- What to say about the last session, and whether that has to stay on the screen until a tap.
local function welcome(result, info)
    local before = G_reader_settings:readSetting("hush_usb_books")
    G_reader_settings:delSetting("hush_usb_books")
    if result == "ejected" or result == "ok" or result == "released" then
        save{ hold = result ~= "released", want = false, drops = false }
        local added = before and #Kit.bookPaths() - before or 0
        return (added > 0 and string.format("Welcome back. %d new book%s.", added, added == 1 and "" or "s") or "Welcome back.")
            .. "\nYou can unplug the cable."
            .. ((tonumber(info.blinks) or 0) >= 3 and "\n\nThe cable is weak. Another cable or USB port would help." or "")
    elseif info.stuck == "yes" then
        save{ hold = true, want = false, drops = false }
        return "The Kindle's USB port has stopped working.\n\nTo use it again, hold the power button for 15 seconds, let go, and wait two minutes. Reading works as always.", true
    elseif result == "unplugged" then
        save{ hold = false, want = uptime(), pulled = true }
        return "The cable came out before the computer had ejected the Kindle.\n\nIf you were copying a book, copy it again.", true
    elseif result == "lost" then
        local drops = {}
        for _, t in ipairs(state().drops or {}) do
            if recent(t, USB.DROPS_S) then drops[#drops + 1] = t end
        end
        drops[#drops + 1] = uptime()
        if #drops >= USB.DROPS_MAX then
            save{ hold = true, want = false, drops = false }
            return "The connection keeps dropping, so Hush has stopped trying.\n\nTry another cable or USB port. Or use Wi-Fi: Discover, then Send books over Wi-Fi.", true
        elseif info.cable == "out" then
            save{ hold = false, want = false, drops = drops }
            return "Back to your books.\n\nIf you were copying one when the computer went away, copy it again.", true
        end
        save{ hold = false, want = uptime(), pulled = false, drops = drops }
        return "The computer stopped answering." .. (USB.mode() == "nothing" and "" or " Hush connects again when it is back.")
            .. "\n\nIf you were copying a book, copy it again.", true
    elseif result == "nousb" and info.computer == "yes" then
        save{ hold = true, want = false }
        return "The computer could not open the Kindle.\n\nUnplug the cable, wait a moment and plug it in again.", true
    elseif result == "nousb" then
        save{ hold = false, want = false }
        return "No computer found.\n\nIs it switched on? Some cables only charge."
    end
    save{ hold = true, want = false } -- (nobody knows what happened: at least do not do it again and again)
end

--- Once per start of KOReader: say how the last session went, and start watching the cable.
function USB.checkResult()
    local f = io.open(USB.RESULT_FILE, "r")
    if f then
        local result = (f:read("*l") or ""):gsub("%s", "")
        local info = {}
        for k, v in (f:read("*a") or ""):gmatch("(%w+)=(%w+)") do info[k] = v end
        f:close()
        os.remove(USB.RESULT_FILE)
        logger.info("Hush: back from USB drive mode:", result, "blinks", info.blinks or "?", "replugs", info.replugs or "?")
        local text, stay = welcome(result, info)
        if info.readonly == "yes" then
            text, stay = (text and text .. "\n\n" or "") .. "The Kindle's drive has an error: books open, but nothing can be saved. Restart the Kindle, so that it checks its drive.", true
        end
        if text then
            UIManager:scheduleIn(1, function()
                UIManager:show(InfoMessage:new{ text = text, timeout = not stay and 8 or nil })
            end)
        end
    end
    USB.kick(3)
end

return USB
