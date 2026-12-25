--[[
Hush: makes the ready-made program file that patches/1-hush-code.lua starts KOReader from (see there).
All of it happens after the start, while nobody touches the screen; the file is written by a process of its own.
]]

local UIManager = require("ui/uimanager")
local ffiutil = require("ffi/util")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")

local Kit = require("hushkit")
local Speed = require("hushspeed")

local Code = {}

local function loader() return package.loaded["hush_code"] end

local for_home = {} -- the modules that were there when Home was on the screen: the file's first part

--- (In a process of its own.) Compiles every program file of KOReader that is in use now, into one file.
local function write(api)
    local names = {}
    for name in pairs(package.loaded) do
        if type(name) == "string" and not api.before[name] then names[#names + 1] = name end
    end
    table.sort(names)
    local rows, parts = {}, { {}, {} }
    for _, name in ipairs(names) do
        local path = package.searchpath(name, package.path)
        -- KOReader's own files only. (Plugins come and go, and Hush itself is a plugin.)
        if path and path:match("%.lua$") and not path:match("^/") and not path:match("^%.?/?plugins/") then
            local fn, a = loadfile(path), lfs.attributes(path)
            if fn and a then
                local code, part = string.dump(fn), for_home[name] and 1 or 2
                rows[#rows + 1] = table.concat({ name, path, a.size, a.modification, part, #code }, "\t")
                table.insert(parts[part], code)
            end
        end
    end
    local one = api.pack(table.concat(rows, "\n") .. "\n" .. table.concat(parts[1]))
    local two = api.pack(table.concat(parts[2]))
    local new = api.file .. ".new"
    local f = io.open(new, "wb")
    if not f then return end
    local ok = f:write("HUSHCODE2 ", api.key(), "\n",
        table.concat({ #rows, #one, api.sum(one), #two, api.sum(two) }, " "), "\n", one, two)
    ok = ok and f:flush()
    if ok then ffiutil.fsyncOpenedFile(f) end
    ok = f:close() and ok
    if ok and #rows > 0 then os.rename(new, api.file) else os.remove(new) end
end

local building
--- Makes the file for the next start.
function Code.build(done)
    local api = loader()
    if not api or building or api.stopped() then return end
    building = ffiutil.runInSubProcess(function() write(api) end)
    if not building then return end
    local function wait()
        if not building then return end
        if not ffiutil.isSubProcessDone(building) then return UIManager:scheduleIn(2, wait) end
        building = nil
        local size = lfs.attributes(api.file, "size")
        logger.info("Hush: program file for the next start:", size and math.floor(size / 1024) .. " KB" or "not made")
        if done then done(size) end
    end
    UIManager:scheduleIn(1, wait)
end

--- Is a file still the one that was compiled? (The drive keeps local time, so after a change of the time zone every
--- file seems to be some hours older or newer.)
local function same(entry)
    local a = lfs.attributes(entry[2])
    if not a or a.size ~= entry[3] then return false end
    local off = math.abs(a.modification - entry[4])
    return off <= 2 or off <= 100000 and off % 900 <= 2
end

local at = 0
local function check()
    local api, touch = loader(), Kit.touchApi()
    if touch and (touch.asleep or touch.sinceTouch and touch.sinceTouch() < 5000) then
        return UIManager:scheduleIn(10, check)
    end
    if not api.used then return Code.build() end
    for _ = 1, 5 do
        at = at + 1
        local entry = api.used[at]
        if not entry then return end -- all of them are as they were
        if not same(entry) then
            logger.info("Hush: a program file was changed:", entry[2])
            os.remove(api.file)
            return Code.build()
        end
    end
    UIManager:scheduleIn(0.1, check)
end
Code.check = check -- (for tests)

--- Called once when KOReader has started.
function Code.init()
    local api = loader()
    if not api then return end
    UIManager:scheduleIn(0.5, function() -- (Home is on the screen, the reading code is not loaded yet)
        for name in pairs(package.loaded) do for_home[name] = true end
    end)
    -- A regular end: the start was a good one, and nothing may be left writing (the drive may go to a computer).
    local quit = UIManager.quit
    UIManager.quit = function(this, ...)
        api.release()
        if building then
            ffiutil.terminateSubProcess(building)
            building = nil
            os.remove(api.file .. ".new")
        end
        return quit(this, ...)
    end
    local tries = 0
    local function release() -- when the reading code has been loaded, too
        tries = tries + 1
        local done, all = Speed.state()
        if done < all and tries < 12 then return UIManager:scheduleIn(10, release) end
        if api.used then
            logger.info("Hush: started from the program file,", api.taken, "of", #api.used, "parts, unpacked in", math.floor(api.ms), "ms")
        end
        api.release()
    end
    UIManager:scheduleIn(8, function() -- (KOReader has been running for a while: the start was a good one)
        api.good()
        release()
    end)
    UIManager:scheduleIn(30, check)
end

return Code
