--[[ "Where was I?": back after a longer pause, the reader is told where the story stood.

The bottom card (WelcomeBack in hushreader.lua) with the last lines before this page. It comes when a book is opened, or
the Kindle wakes inside one, after a day and a half: who reads every evening remembers, and should not have to tap a
card away every evening. EPUB only: where no lines can be had (PDF, first page),
there is no card, except the old "Welcome back" after a week.
]]

local Event = require("ui/event")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local time = require("ui/time")

local Kit = require("hushkit")
local S = Kit.S

local Recap = {}
Recap.AFTER = 36 * 3600
local LINES = 5
local CABLE_JUST = 60 -- seconds in which a cable counts as "just gone in"

-- The text ------------------------------------------------------------------------------------------

local function pageText(doc, from, to)
    local a, b = doc:getPageXPointer(from), to
    if not a or not b then return "" end
    local text = doc:getTextFromXPointers(a, b)
    if type(text) ~= "string" then return "" end
    text = text:gsub("\194\173", "")            -- soft hyphens
        :gsub("[ \t\r]+", " "):gsub(" ?\n[ \n]*", "\n")
    return (text:gsub("^%s+", ""):gsub("%s+$", ""))
end

local NOT_AN_END = { Mr = true, Mrs = true, Ms = true, Dr = true, St = true, Mt = true, Prof = true, Capt = true, Col = true, Sgt = true, Rev = true }

--- Byte positions where a sentence or a paragraph begins. (All of them follow ASCII space: safe for UTF-8.)
function Recap.starts(text)
    local list = { 1 }
    local i = 1
    while true do
        local a, b = text:find("[ \n]+", i)
        if not a then break end
        i = b + 1
        local new = text:sub(a, b):find("\n") ~= nil
        if not new then
            -- the end of a sentence before the space, perhaps with closing quotes or brackets after it
            local before = text:sub(math.max(1, a - 16), a - 1):gsub("\226\128[\153\157]", ""):gsub("[\"')%]]+$", "")
            local ended = before:find("[.!?]$") or before:find("\226\128\166$")
            local word = before:match("(%a+)%.$")
            new = ended and not (word and (NOT_AN_END[word] or #word == 1 and word ~= "I"))
                and not text:find("^%l", b + 1)
        end
        if new and b < #text then list[#list + 1] = b + 1 end
    end
    return list
end

local function fits(text, width, lines)
    local box = Kit.text{ text = text, kind = "serif", size = 18, width = width }
    local n = box:getAllLineCount()
    box:free()
    return n <= lines
end

--- The end of `text` that fits in the card: from the start of a sentence; one very long sentence from a word.
function Recap.tail(text, width, lines)
    if text == "" then return nil end
    -- (a page can be cut in the middle of a sentence)
    local last = text:gsub("\226\128[\153\157]", ""):gsub("[\"')%]]+$", "")
    if not (last:find("[.!?:]$") or last:find("\226\128\166$")) then text = text .. "\u{2026}" end
    for _, at in ipairs(Recap.starts(text)) do
        if #text - at < 600 then
            local part = text:sub(at)
            if fits(part, width, lines) then return part end
        end
    end
    local i = math.max(1, #text - 400)
    while true do
        local a, b = text:find("[ \n]+", i)
        if not a then return nil end
        local part = "\u{2026}" .. text:sub(b + 1)
        if fits(part, width, lines) then return part end
        i = b + 1
    end
end

--- The text just before the current page, or nil (PDF, first page, pictures only).
function Recap.before(ui)
    local text
    pcall(function()
        local doc = ui.document
        if not ui.rolling then return end
        local page = doc:getCurrentPage()
        if page <= 1 then return end
        local to = ui.view.view_mode == "page" and doc:getPageXPointer(page) or doc:getXPointer()
        text = pageText(doc, page - 1, to)
        if #text < 80 and page > 2 then text = pageText(doc, page - 2, to) end -- an almost empty page before this one
    end)
    return text ~= "" and text or nil
end

-- The card ------------------------------------------------------------------------------------------

function Recap.ago(sec)
    local hours, days = math.floor(sec / 3600), math.floor(sec / 86400)
    if days >= 2 then return string.format("%d days ago", days) end
    if days == 1 then return "yesterday" end
    return string.format("%d hour%s ago", hours, hours == 1 and "" or "s")
end

--- WelcomeBack:build() asks here first. Returns nothing when there are no lines to show.
function Recap.build(card)
    local quote = card.quote
    if not quote then return end
    local Overlays = require("hushreader")
    local ui, W = card.ui, card.inner_w
    local page, total, chapter = Overlays.pageInfo(ui)
    local vg = VerticalGroup:new{ align = "left" }
    table.insert(vg, Kit.spread(W, Kit.text{ text = "Where you left off", kind = "bold", size = 21 },
        Kit.text{ text = Recap.ago(card.away), size = 15, gray = true }))
    table.insert(vg, Kit.vspace(10))
    local where = {}
    if chapter and chapter ~= "" then table.insert(where, chapter) end
    if total and total > 0 then table.insert(where, string.format("%d%% through", math.floor(page / total * 100 + 0.5))) end
    table.insert(vg, Kit.text{ text = table.concat(where, "  \u{00B7}  "), size = 17, width = W, lines = 2 })
    local hl = card.days >= Overlays.WelcomeBack.days and Overlays.lastHighlight(ui) -- kept from "Welcome back"
    if hl then
        table.insert(vg, Kit.vspace(18))
        table.insert(vg, Kit.text{ text = "Your last highlight", size = 15, gray = true })
        table.insert(vg, Kit.vspace(6))
        table.insert(vg, Kit.text{ text = "\u{201C}" .. hl.text .. "\u{201D}", kind = "serif", size = 18, width = W, lines = 3 })
    end
    table.insert(vg, Kit.vspace(18))
    table.insert(vg, Kit.text{ text = "Just before this page", size = 15, gray = true })
    table.insert(vg, Kit.vspace(6))
    table.insert(vg, Kit.text{ text = quote, kind = "serif", size = 18, width = W })
    table.insert(vg, Kit.vspace(22))
    table.insert(vg, Kit.buttonRow({
        { text = "Previous page", size = 18, bold = false, callback = function()
            card:close()
            UIManager:nextTick(function() ui:handleEvent(Event:new("GotoViewRel", -1)) end)
        end },
        { text = "Keep reading", primary = true, size = 19, callback = function() card:close() end },
    }, W, S(18), S(92), card))
    return nil, vg
end

-- When ----------------------------------------------------------------------------------------------

local function cancel(plugin)
    if plugin._recap_task then
        UIManager:unschedule(plugin._recap_task)
        plugin._recap_task = nil
    end
end

--- Shows the card after `away` seconds, if nothing speaks against it.
function Recap.show(plugin, away)
    local ui, s = plugin.ui, Kit.settings()
    if away < Recap.AFTER or s.book_cards == false or not s.tips_v1 or not ui.document then return end
    if Recap.cable_at and os.time() - Recap.cable_at < CABLE_JUST then return end
    if require("apps/reader/readerui").instance ~= ui then return end
    local top = UIManager:getTopmostVisibleWidget()
    if top and top ~= ui then return end -- never above another window
    local Overlays = require("hushreader")
    local page, total = Overlays.pageInfo(ui)
    if total <= 0 or page <= 1 or page >= total then return end
    local card = Overlays.WelcomeBack:new{ ui = ui, plugin = plugin, away = away, days = math.floor(away / 86400) }
    card.quote = Recap.tail(Recap.before(ui) or "", card.inner_w, LINES)
    if not card.quote and card.days < Overlays.WelcomeBack.days then return end
    card:rebuild()
    -- The tap that was meant to turn the page must not press a button that has only just appeared.
    local guard, handle = time.now() + time.ms(500), card.handleEvent
    card.handleEvent = function(this, event)
        if event.handler == "onGesture" and time.now() < guard then return true end
        return handle(this, event)
    end
    card:show()
end

function Recap.sleep(plugin)
    cancel(plugin)
    plugin._slept_at = plugin._slept_at or os.time()
end

function Recap.wake(plugin, cable)
    local since = plugin._slept_at
    if not since or not plugin.ui.document then return end
    if cable or os.time() - since < Recap.AFTER then
        plugin._slept_at = nil
        return
    end
    cancel(plugin)
    local tries = 0
    plugin._recap_task = function()
        tries = tries + 1
        -- (the sleep picture may still be going away)
        local top = UIManager:getTopmostVisibleWidget()
        if top and top.name == "ScreenSaver" and tries < 5 then return UIManager:scheduleIn(1, plugin._recap_task) end
        plugin._recap_task, plugin._slept_at = nil, nil
        local ok, err = pcall(Recap.show, plugin, os.time() - since)
        if not ok then require("logger").warn("Hush: where was I:", err) end
    end
    UIManager:scheduleIn(1, plugin._recap_task)
end

function Recap.cable(plugin)
    Recap.cable_at = os.time()
    plugin._slept_at = nil
    cancel(plugin)
end

Recap.close = cancel

return Recap
