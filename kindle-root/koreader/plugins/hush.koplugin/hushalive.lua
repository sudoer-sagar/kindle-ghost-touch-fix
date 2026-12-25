--[[
Hush: signs of life, and the place in the book.
- Every 10 seconds a number goes up in /var/tmp/hush-alive. hush-watch.sh, which runs beside KOReader, starts KOReader
  again when that number stands still for a minute although the Kindle is awake. Then the same book opens again.
- The place in the book is written to the disk while reading: about a minute after a page turn at the latest, and in a
  quiet moment, so that no tap has to wait for it. Whatever happens to the Kindle, no more than that is lost.
]]

local Device = require("device")
local InfoMessage = require("ui/widget/infomessage")
local UIManager = require("ui/uimanager")
local ffi = require("ffi")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local time = require("ui/time")

local Kit = require("hushkit")

local Alive = {
    EVERY = 10,  -- seconds between two signs of life
    KEEP = 60,   -- the place in a book is written down this long after the last time
}

local dir = os.getenv("HUSH_WATCH_DIR") or Device:isKindle() and "/var/tmp" or nil -- (no watcher anywhere else)
local count, reader = 0, nil

--- `ui`: the open book's reader, or nil while there is none.
local function beat()
    UIManager:scheduleIn(Alive.EVERY, beat) -- (first: nothing below can stop it)
    count = count + 1
    local f = io.open(dir .. "/hush-alive", "w")
    if not f then return end
    local book = reader and reader.document and reader.document.file or ""
    f:write(string.format("%d %d\n%s\n", ffi.C.getpid(), count, book:find("\n", 1, true) and "" or book))
    f:close()
end

--- Called once at the start.
function Alive.start()
    if not dir then return end
    UIManager:unschedule(beat)
    beat()
end

--- The book that is open now (its ReaderUI), or nil.
function Alive.book(ui) reader = ui end

--- After hush-watch.sh has ended a KOReader that did not react any more.
-- @return the book that was open then, if it is to be opened again
function Alive.afterStandstill()
    if not dir then return end
    local path = dir .. "/hush-stuck"
    local f = io.open(path, "r")
    if not f then return end
    local s = f:read("*a")
    f:close()
    os.remove(path)
    local book = s:match("\nbook=([^\n]+)")
    local back = book and not s:find("\nagain=yes", 1, true) and lfs.attributes(book, "mode") == "file" and book or nil
    logger.warn("Hush: KOReader had stopped reacting and was started again", s:match("seconds=(%d+)") or "?", back and "with the book" or "")
    UIManager:scheduleIn(2, function()
        UIManager:show(InfoMessage:new{
            text = "KOReader had stopped responding and was started again."
                .. (back and "\nYour book is open where you left it." or ""),
            timeout = 8,
        })
    end)
    return back
end

-- The place in the book -----------------------------------------------------------------------------------
local kept_at, waiting, notes_too

local function quietNow()
    local api = Kit.touchApi()
    return not (api and api.sinceTouch) or api.sinceTouch() >= 1500
end

local function keep()
    waiting = nil
    local ui = reader
    if not ui or not ui.document or not ui.doc_settings then return end
    if not quietNow() then
        waiting = true
        return UIManager:scheduleIn(1, keep)
    end
    kept_at = time.now()
    local with_notes = notes_too
    notes_too = nil
    local ok, err = pcall(function()
        if with_notes and ui.annotation then
            ui.annotation:updatePageNumbers()
            ui.doc_settings:saveSetting("annotations", ui.annotation.annotations)
        end
        local place = ui.rolling or ui.paging
        if place and place.onSaveSettings then place:onSaveSettings() end
        ui.doc_settings:flush()
    end)
    if not ok then logger.warn("Hush: could not write down the place in the book:", err) end
end

--- A page was turned.
function Alive.placeChanged()
    if waiting or not reader then return end
    local since = kept_at and time.to_s(time.now() - kept_at) or Alive.KEEP
    waiting = true
    UIManager:scheduleIn(math.max(3, Alive.KEEP - since), keep)
end

--- A highlight, a note or a bookmark is new: written down within two seconds, together with the place.
function Alive.notesChanged()
    notes_too = true
    UIManager:unschedule(keep)
    waiting = true
    UIManager:scheduleIn(0.5, keep)
end

--- A book was opened (`ui`), or is being closed (nil; KOReader writes everything down itself then).
function Alive.open(ui)
    UIManager:unschedule(keep)
    waiting, notes_too = nil, nil
    kept_at = time.now()
    reader = ui
end

return Alive
