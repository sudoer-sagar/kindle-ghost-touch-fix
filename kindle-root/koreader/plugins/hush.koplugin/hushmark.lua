-- Highlight card: Hush's calm replacement for KOReader's two highlight windows (hold several words; tap a highlight).
-- main.lua hooks it onto the reader's highlight module; anything that fails here falls back to KOReader's window.
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local logger = require("logger")
local util = require("util")

local Kit = require("hushkit")
local Screens = require("hushscreens")
local S = Kit.S

local Card = Screens.Panel:extend{ name = "hush_mark_card", hl = nil, index = nil, more = false }

function Card:item()
    return self.index and self.hl.ui.annotation.annotations[self.index]
end

local function selection(hl)
    return util.cleanupSelectedText(hl.selected_text and hl.selected_text.text or "")
end

-- Where the marked words are on the screen, top to bottom.
function Card:boxes()
    local hl, ui = self.hl, self.hl.ui
    local out = {}
    pcall(function()
        local src, item = hl.selected_text, self:item()
        if self.index then src = item end
        local boxes, page
        if ui.paging then
            page = src.pos0.page
            local cur = ui.paging.current_page
            if src.ext and src.ext[cur] then page, src = cur, src.ext[cur] end
            boxes = src.sboxes or src.pboxes
        elseif self.index then
            boxes = ui.document:getScreenBoxesFromPositions(item.pos0, item.pos1, true)
        else
            boxes = src.sboxes or src.pboxes
        end
        for _, b in ipairs(boxes or {}) do
            if page then b = hl.view:pageToScreenTransform(page, b) end
            if b and b.y + b.h > 0 and b.y < Kit.H() then out[#out + 1] = b end
        end
    end)
    table.sort(out, function(a, b) return a.y < b.y end)
    return out
end

-- At the bottom, unless that hides marked words and the top hides fewer. A card that is already up stays where
-- it is as long as it hides nothing (Longer and Shorter must not make it jump).
function Card:place(h)
    local boxes = self:boxes()
    local ys = { top = self.margin, bottom = self.dimen.h - h - self.margin }
    local function hidden(side)
        local n = 0
        for _, b in ipairs(boxes) do
            n = n + math.max(0, math.min(b.y + b.h, ys[side] + h) - math.max(b.y, ys[side]))
        end
        return n
    end
    local side = self.side or "bottom"
    if hidden(side) > 0 then
        local other = side == "bottom" and "top" or "bottom"
        local a, b = hidden(side), hidden(other)
        if a > 0 and b > 0 and boxes[#boxes] then -- a passage that fills the page: leave its end in sight
            local last = boxes[#boxes]
            side = last.y + last.h / 2 > self.dimen.h / 2 and "top" or "bottom"
        elseif b < a then
            side = other
        end
    end
    self.side = side
    return ys[side]
end

function Card:positions()
    if not self.bottom_card then return {} end
    local y = self:place(self.bottom_card:getSize().h)
    return { { self.bottom_card, math.floor((self.dimen.w - self.card_w) / 2), y } }
end

-- Closes the card for an action: the selection stays for the action to use.
function Card:dismiss()
    self.acted = true
    if self.hl.highlight_dialog == self then self.hl.highlight_dialog = nil end
    self:close()
end

function Card:row(items)
    return Kit.buttonRow(items, self.inner_w, S(14), S(96), self)
end

function Card:button(text, fn, opts)
    opts = opts or {}
    local b = { text = text, size = 18, enabled = opts.enabled, callback = function()
        local ok, err = pcall(fn)
        if not ok then
            logger.warn("hushmark:", err)
            self:close()
            Screens.toast("That did not work. Please try again.")
        end
    end }
    return b
end

function Card:rebuildInPlace()
    self:update()
    UIManager:setDirty("all", "ui")
end

function Card:newButtons(vg)
    local hl = self.hl
    if self.more then
        table.insert(vg, self:row{ self:button("Continue on the next page", function()
            self:dismiss()
            hl:startSelection()
            hl:onClose()
            Screens.toast("Turn the page, then hold the last word.")
            Screens.toast("Changed your mind? Tap the marked words.")
        end) })
        table.insert(vg, Kit.vspace(16))
        table.insert(vg, self:row{
            self:button("Search the book", function()
                self:dismiss()
                local text = selection(hl)
                hl:clear()
                hl.ui.search:searchText(text)
            end),
            self:button("Wikipedia", function()
                self:dismiss()
                hl:lookupWikipedia()
                hl:onClose()
            end),
        })
        table.insert(vg, Kit.vspace(16))
        table.insert(vg, self:row{ self:button("Back", function() self.more = false; self:rebuildInPlace() end) })
        return
    end
    table.insert(vg, self:row{
        self:button("Highlight", function()
            self:dismiss()
            hl:saveHighlight()
            hl:clear()
        end),
        self:button("Add note", function()
            self:dismiss()
            local index = hl:saveHighlight()
            hl:clear()
            if index then hl:editNote(index, true) end
        end),
        self:button("Look up", function()
            self:dismiss()
            hl:lookupDict()
            hl:onClose(true)
        end),
        self:button("More...", function() self.more = true; self:rebuildInPlace() end),
    })
    local name = self:name_held()
    if name then
        table.insert(vg, Kit.vspace(16))
        table.insert(vg, self:row{ self:button("Who is this?", function()
            self:dismiss()
            hl:clear()
            require("hushwho").show(hl.ui, name)
        end) })
    end
end

-- One or two capitalised words, when Hush can say who that is.
function Card:name_held()
    local text = selection(self.hl):gsub("^[%p%s]+", ""):gsub("[%p%s]+$", "")
    for _, q in ipairs({ "\u{201C}", "\u{201D}", "\u{2018}", "\u{2019}", "\u{2014}" }) do
        text = text:gsub("^" .. q, ""):gsub(q .. "$", "")
    end
    local n = 0
    for word in text:gmatch("%S+") do
        n = n + 1
        if not (word:match("^%u") or word:match("^\195[\128-\158]")) then return end
    end
    if n < 1 or n > 2 then return end
    local ok, who = pcall(require, "hushwho")
    return ok and (not who.available or who.available(self.hl.ui)) and text or nil
end

function Card:savedButtons(vg)
    local hl, item = self.hl, self:item()
    if item.note then
        table.insert(vg, Kit.text{ text = "Your note", size = 15, gray = true })
        table.insert(vg, Kit.vspace(4))
        table.insert(vg, Kit.text{ text = item.note, size = 18, width = self.inner_w,
            lines = select(2, item.note:gsub("\n", "")) == 0 and #item.note < 45 and 1 or 3 })
        table.insert(vg, Kit.vspace(20))
    end
    local function resize(direction)
        hl:updateHighlight(self.index, 1, direction, false)
        self:rebuildInPlace()
    end
    local can_resize = not item.text_edited
    table.insert(vg, self:row{
        self:button("Note", function()
            self:dismiss()
            hl:editNote(self.index)
        end),
        self:button("Shorter", function() resize(-1) end, { enabled = can_resize }),
        self:button("Longer", function() resize(1) end, { enabled = can_resize }),
        self:button("Remove", function()
            local function remove()
                self:dismiss()
                hl:deleteHighlight(self.index)
            end
            if not item.note then return remove() end
            Screens.confirm{ title = "Remove this highlight?", text = "Your note on it is removed too.",
                ok_text = "Remove", on_ok = remove }
        end),
        self:button("Done", function() self:close() end),
    })
end

function Card:build()
    local vg = VerticalGroup:new{ align = "left" }
    if self.index then self:savedButtons(vg) else self:newButtons(vg) end
    return nil, vg
end

local M = {}

--- `name`: which of KOReader's three windows was asked for. False: show KOReader's own.
function M.show(hl, name, index)
    local new = name == "onShowHighlightMenu"
    if new and index then return false end
    if new and not hl.selected_text then return false end
    if not new and not hl.ui.annotation.annotations[index] then return false end
    local card = Card:new{ hl = hl, index = not new and index or nil }
    card.close_callback = function()
        if hl.highlight_dialog == card then hl.highlight_dialog = nil end
        if not card.acted and new then hl:clear() end
    end
    hl.highlight_dialog = card -- so that closing the book takes the card with it
    card:show()
    return true
end

return M
