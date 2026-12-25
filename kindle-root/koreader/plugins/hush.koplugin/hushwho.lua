--[[
"Who is this?": where a name (or a thing) was met before this page, without giving anything away.
show(ui, word) opens a Hush card: how often so far, the first and the last mention before this page, each with
"Go there". Text on this page and after it is never counted or shown. EPUB and other reflowable books only.
]]

local InfoMessage = require("ui/widget/infomessage")
local TextBoxWidget = require("ui/widget/textboxwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local logger = require("logger")

local Kit = require("hushkit")
local Screens = require("hushscreens")
local S = Kit.S

local Who = {}

local MAX_HITS = 5000
local CONTEXT_WORDS = 24

-- Cleaning up what was held -------------------------------------------------------------------------
local EDGES = { "\u{2018}", "\u{2019}", "\u{201C}", "\u{201D}", "\u{2014}", "\u{2013}", "\u{2026}", "\u{00AB}", "\u{00BB}", "\u{00A0}", "\u{00AD}" }

local function trimEdges(w)
    local before
    repeat
        before = w
        w = w:gsub("^[%s%p]+", ""):gsub("[%s%p]+$", "")
        for _, e in ipairs(EDGES) do
            if w:sub(1, #e) == e then w = w:sub(#e + 1) end
            if w:sub(-#e) == e then w = w:sub(1, -#e - 1) end
        end
    until w == before
    return w
end

local ABBREVIATIONS = { Mr = true, Mrs = true, Ms = true, Dr = true, St = true, Mt = true, Prof = true, Capt = true,
    Col = true, Gen = true, Lt = true, Sgt = true, Rev = true, Fr = true, Mme = true, Mlle = true, Messrs = true }

--- The words to look for: no punctuation around them, no "'s".
function Who.clean(text)
    local words = {}
    for w in tostring(text or ""):gsub("\u{00AD}", ""):gsub("\u{00A0}", " "):gmatch("%S+") do
        local dot = trimEdges((w:gsub("%.$", ""))) -- "Mrs." keeps its full stop in front of a name
        dot = ABBREVIATIONS[dot] and w:find("%.$") and dot .. "."
        w = trimEdges(w)
        w = w:gsub("'[sS]$", ""):gsub("\u{2019}[sS]$", "")
        w = trimEdges(w)
        if w ~= "" then table.insert(words, dot or w) end
    end
    if #words > 0 then words[#words] = trimEdges(words[#words]) end
    return table.concat(words, " "), words
end

function Who.available(ui)
    return ui ~= nil and ui.rolling ~= nil and ui.document ~= nil
end

--- Whether the dictionary window gets the button: a capitalised word, in a book that can be searched this way.
function Who.wanted(ui, popup)
    if not Who.available(ui) or popup.is_wiki then return false end
    local w = Who.clean(popup.word)
    return w ~= "" and #w <= 60 and not w:find("^[%l%d]")
end

-- Sentences ----------------------------------------------------------------------------------------
--- Positions (first byte after the sentence) of every sentence end in s.
local function sentenceEnds(s)
    local ends = {}
    local i = 1
    while true do
        local a, b = s:find("[%.!%?\n]", i)
        local c, d = s:find("\u{2026}", i, true)
        if c and (not a or c < a) then a, b = c, d end
        if not a then break end
        local j = b + 1
        while true do -- closing quotes and brackets belong to the sentence
            if s:find("^[\"'%)%]%.!%?]", j) then j = j + 1
            elseif s:find("^\u{201D}", j) or s:find("^\u{2019}", j) then j = j + 3
            else break end
        end
        local word = s:sub(1, a - 1):match("(%a+)$")
        local abbreviation = s:sub(a, a) == "." and word and (ABBREVIATIONS[word] or #word == 1)
        -- the next sentence starts with a space and not with a small letter ("Why?" she said)
        if s:sub(a, a) == "\n" or (not abbreviation and (j > #s or (s:find("^%s", j) and not s:find("^%s+%l", j)))) then
            table.insert(ends, j)
        end
        i = math.max(j, b + 1)
    end
    return ends
end

-- Cut at a space, so that no word or letter is broken in two.
local function keepEnd(s, n)
    if #s <= n then return s end
    local cut = s:sub(-n):match("^%S*%s+(.*)$")
    return cut and "\u{2026}" .. cut or ""
end
local function keepStart(s, n)
    if #s <= n then return s end
    local cut = s:sub(1, n):match("^(.*%S)%s+%S*$")
    return cut and cut .. "\u{2026}" or ""
end

--- The sentence around a hit: what is before the name, the name's own word, what is after it.
function Who.sentence(hit)
    local prev = (hit.prev_text or ""):gsub("\u{00AD}", "")
    local next_ = (hit.next_text or ""):gsub("\u{00AD}", "")
    local mid = (hit.matched_word_prefix or "") .. (hit.matched_text or "") .. (hit.matched_word_suffix or "")
    local starts = sentenceEnds(prev .. "X") -- (the X: the name follows, whatever prev ends with)
    local from = 1
    for _, e in ipairs(starts) do
        if e <= #prev then from = e end
    end
    local head = prev:sub(from):gsub("^%s+", "")
    local first_end = sentenceEnds(next_)[1]
    local tail = first_end and next_:sub(1, first_end - 1) or next_
    tail = tail:gsub("%s+$", "")
    if not first_end and tail ~= "" and not tail:find("[%.!%?\"]$") and not tail:find("\u{201D}$") then tail = tail .. "\u{2026}" end
    head = keepEnd(head, 110) -- (the spaces next to the name stay as the book has them)
    tail = keepStart(tail, 110)
    return (head:gsub("%s+", " ")), mid, (tail:gsub("%s+", " "))
end

-- Searching ----------------------------------------------------------------------------------------
local function wholeWord(hit, capital)
    local prefix, suffix = hit.matched_word_prefix or "", hit.matched_word_suffix or ""
    if trimEdges(prefix) ~= "" then return false end
    suffix = suffix:gsub("^\u{2019}", "'")
    if not (trimEdges(suffix) == "" or suffix:find("^'[sS]?%f[%A]")) then return false end
    -- "Will" is not "will".
    if capital and (hit.matched_text or ""):find("^%l") then return false end
    return true
end

--- Runs in a subprocess: only what lies before `here` leaves it.
function Who.search(document, word, here)
    local hits = document:findAllText(word, true, CONTEXT_WORDS, MAX_HITS, false) or {}
    local capital = not word:find("^%l")
    local count, first, last = 0, nil, nil
    local reached_here = false
    for _, hit in ipairs(hits) do
        if document:compareXPointers(hit.start, here) ~= 1 then
            reached_here = true
        elseif wholeWord(hit, capital) then
            count = count + 1
            first = first or hit
            last = hit
        end
    end
    local function keep(hit)
        if not hit then return end
        -- The words after it may reach into this page: cut them at the sentence, and at this page.
        local next_ = hit.next_text
        if next_ and document:getPageFromXPointer(hit.start) >= document:getPageFromXPointer(here) - 2 then
            local upto = document:getTextFromXPointers(hit["end"], here)
            if upto and #upto < #next_ then next_ = upto end
        end
        return { start = hit.start, prev_text = hit.prev_text, matched_text = hit.matched_text, next_text = next_,
            matched_word_prefix = hit.matched_word_prefix, matched_word_suffix = hit.matched_word_suffix }
    end
    return { count = count, first = keep(first), last = count > 1 and keep(last) or nil,
        -- more hits than the search returns, all of them before this page: the count and the last one are not known
        capped = #hits >= MAX_HITS and not reached_here }
end

-- The card -----------------------------------------------------------------------------------------
local Card = Screens.Panel:extend{ name = "hush_who" }

local function where(ui, hit)
    local page, chapter
    pcall(function()
        page = ui.document:getPageFromXPointer(hit.start)
        ui.toc:fillToc()
        chapter = ui.toc:getTocTitleByPage(page)
    end)
    if chapter and chapter ~= "" then return chapter end
    return page and ("page " .. page) or nil
end

function Card:mention(vg, label, hit)
    local W = self.inner_w
    local place = where(self.ui, hit)
    local head, mid, tail = Who.sentence(hit)
    local text = TextBoxWidget.PTF_HEADER .. head .. TextBoxWidget.PTF_BOLD_START .. mid .. TextBoxWidget.PTF_BOLD_END .. tail
    table.insert(vg, Kit.vspace(18))
    table.insert(vg, Kit.text{ text = place and (label .. "  \u{00B7}  " .. place) or label, size = 15, gray = true, max_width = W })
    table.insert(vg, Kit.vspace(6))
    table.insert(vg, Kit.text{ text = text, kind = "serif", size = 18, width = W })
    table.insert(vg, Kit.vspace(12))
    table.insert(vg, Kit.button{ text = "Go there", width = W, height = S(92), size = 18, show_parent = self,
        callback = function() self:go(hit) end })
end

--- Closes what else is open over the book: the dictionary, a footnote (the name may have been held in there).
local function closeOthers()
    local Dict, Note = package.loaded["ui/widget/dictquicklookup"], package.loaded["ui/widget/footnotewidget"]
    local open = {}
    for _, w in ipairs(UIManager._window_stack) do
        local class = getmetatable(w.widget)
        if class and (class == Dict or class == Note) then open[#open + 1] = w.widget end
    end
    for i = #open, 1, -1 do pcall(function() open[i]:onClose() end) end
end

function Card:go(hit)
    local ui = self.ui
    self:close()
    closeOthers()
    UIManager:nextTick(function()
        if not ui.document then return end
        pcall(function() ui.link:addCurrentLocationToStack() end)
        local ok, err = pcall(function() ui.rolling:onGotoXPointer(hit.start, hit.start) end)
        if not ok then logger.warn("Hush: who: jump failed:", err) return end
        Screens.toast("To go back: tap the middle of the page.")
    end)
end

function Card:build()
    local W = self.inner_w
    local r = self.result
    local vg = VerticalGroup:new{ align = "left" }
    table.insert(vg, Kit.text{ text = self.word, kind = "serifbold", size = 22, max_width = W })
    table.insert(vg, Kit.vspace(6))
    local often
    if r.capped then
        often = string.format("More than %d times before this page", r.count)
    elseif r.count == 0 then
        often = "Not mentioned before this page."
    elseif r.count == 1 then
        often = "Once before this page"
    else
        often = string.format("%d times before this page", r.count)
    end
    table.insert(vg, Kit.text{ text = often, size = 17, width = W })
    table.insert(vg, Kit.vspace(10))
    table.insert(vg, Kit.line(W))
    if r.first then self:mention(vg, "First met", r.first) end
    if r.last and not r.capped then self:mention(vg, "Last before this page", r.last) end
    table.insert(vg, Kit.vspace(22))
    local buttons = {}
    if #self.words == 2 then
        local surname = self.words[2]
        table.insert(buttons, { text = "Only \u{201C}" .. surname .. "\u{201D}", size = 18, callback = function()
            self:close()
            UIManager:nextTick(function() Who.show(self.ui, surname) end)
        end })
    end
    table.insert(buttons, { text = "Close", primary = true, size = 19, callback = function() self:close() end })
    table.insert(vg, Kit.buttonRow(buttons, W, S(18), S(92), self))
    return nil, vg
end

local function open(ui, word, words, result)
    Who.card = Card:new{ ui = ui, word = word, words = words, result = result,
        close_callback = function() Who.card = nil end }
    Who.card:show()
end

local last -- the answer to the last question, as long as the page is the same

--- Stops a search that is running (the Kindle goes to sleep).
function Who.cancel()
    local info = Who.searching
    if not info then return end
    if info.dismiss_callback then
        local stop = info.dismiss_callback
        info.dismiss_callback = nil
        UIManager:close(info)
        stop()
    end
end

--- Opens the card for `text` (one or two words held in the book). Returns false where it cannot work.
function Who.show(ui, text)
    if not Who.available(ui) or Who.searching then return false end
    local ok, err = pcall(function()
        local word, words = Who.clean(text)
        if word == "" then return end
        local here = ui.document:getXPointer()
        local key = table.concat({ ui.document.file, word, here, tostring(ui.document:getPageCount()) }, "\n")
        if last and last.key == key then return open(ui, word, words, last.result) end
        local Trapper = require("ui/trapper")
        Trapper:wrap(function()
            local info = InfoMessage:new{ text = "Looking back through the book\u{2026}\nTap to stop." }
            Who.searching = info
            UIManager:show(info)
            UIManager:forceRePaint()
            local completed, result = Trapper:dismissableRunInSubprocess(function()
                return Who.search(ui.document, word, here)
            end, info)
            Who.searching = nil
            if not completed then return end -- stopped; the tap has closed the message
            UIManager:close(info)
            if not ui.document then return end
            if not result then
                Screens.toast("The book could not be searched.")
                return
            end
            last = { key = key, result = result }
            local shown, why = pcall(open, ui, word, words, result)
            if not shown then logger.warn("Hush: who: card failed:", why) end
        end)
    end)
    if not ok then
        Who.searching = nil
        logger.warn("Hush: who failed:", err)
    end
    return ok
end

--- The dictionary window's button: the window goes, the card comes.
function Who.fromDictionary(ui, popup)
    local word = popup.word
    popup:onClose()
    UIManager:nextTick(function() Who.show(ui, word) end)
end

return Who
