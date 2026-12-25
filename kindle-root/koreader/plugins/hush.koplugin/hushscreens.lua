--[[
Hush full-screen pages (Home, Library, Book details) and the building blocks shared by every Hush screen:
Tappable, Panel (cards over the current screen), Choice (a list of big buttons) and Page (a full screen with
the Kobo-style tab bar: Home, Library, Discover, More).
All controls are large and sit inside KOReader's safe area (the ghost-prone strips are outside it).
]]

local CenterContainer = require("ui/widget/container/centercontainer")
local DocSettings = require("docsettings")
local Event = require("ui/event")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local InfoMessage = require("ui/widget/infomessage")
local InputContainer = require("ui/widget/container/inputcontainer")
local LeftContainer = require("ui/widget/container/leftcontainer")
local Notification = require("ui/widget/notification")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local ffiUtil = require("ffi/util")
local logger = require("logger")
local time = require("ui/time")
local util = require("util")

local Kit = require("hushkit")
local S = Kit.S
local spread = Kit.spread

local Screens = {}
Screens.spread = spread

-- Tappable -----------------------------------------------------------------------------------------
-- A widget that reacts to tap (and optionally hold), with a brief inverted flash as touch feedback.
local Tappable = InputContainer:extend{
    callback = nil,
    hold_callback = nil,
}

function Tappable:init()
    local size = self[1]:getSize()
    self.dimen = Geom:new{ x = 0, y = 0, w = size.w, h = size.h }
    self.ges_events = {
        TapIt = { GestureRange:new{ ges = "tap", range = function() return self.dimen end } },
        HoldIt = { GestureRange:new{ ges = "hold", range = function() return self.dimen end } },
    }
end

function Tappable:onTapIt(_, ges)
    if not self.callback then return false end
    local d = self.dimen
    -- Touch feedback: show the tapped area inverted at once (on e-ink, no feedback means a second tap),
    -- then put it back and run the action, whose own refresh normally covers this spot.
    UIManager:widgetInvert(self, d.x, d.y, d.w, d.h)
    UIManager:setDirty(nil, "fast", d)
    UIManager:forceRePaint()
    UIManager:tickAfterNext(function()
        UIManager:widgetInvert(self, d.x, d.y, d.w, d.h)
        UIManager:setDirty(nil, "ui", d)
        self.callback(ges)
    end)
    return true
end

function Tappable:onHoldIt()
    if not self.hold_callback then return false end
    UIManager:tickAfterNext(self.hold_callback)
    return true
end

Screens.Tappable = Tappable

--- A message that goes away by itself. `y`: how far below the top of the page (so that it doesn't hide what it is about).
function Screens.toast(text, y)
    local n = Notification:new{ text = text, timeout = 3 }
    if y and n[1] and n[1][1] and n[1][1].height then
        n[1][1].height = n[1][1].height + y
        if n[1].resetLayout then n[1]:resetLayout() end
    end
    UIManager:show(n)
end

--- A whole row that is one switch: what it does on the left, On or Off on the right.
function Screens.switchRow(width, title, sub, on, callback, height)
    local switch = Kit.switch(on)
    local left_w = width - switch:getSize().w - S(24)
    local left = VerticalGroup:new{ align = "left", Kit.text{ text = title, kind = "bold", size = 20, max_width = left_w } }
    if sub then
        table.insert(left, Kit.vspace(4))
        table.insert(left, Kit.text{ text = sub, size = 15, gray = true, max_width = left_w })
    end
    return Tappable:new{
        CenterContainer:new{ dimen = Geom:new{ w = width, h = height or S(108) }, spread(width, left, switch) },
        callback = callback,
    }
end

--- The switch for Performance mode on Home: looks like the buttons next to it, with the switch inside.
function Screens.performanceButton(callback)
    return Tappable:new{
        Kit.box(S(236), S(96), VerticalGroup:new{ align = "center",
            -- (a line of text is taller than its letters: without the fixed height the switch would touch the frame)
            CenterContainer:new{ dimen = Geom:new{ w = S(220), h = S(30) },
                Kit.text{ text = "Performance", kind = "bold", size = 16 } },
            Kit.vspace(4), Kit.switch(Kit.settings().performance, true) },
            Kit.WHITE, S(2), S(16)),
        callback = callback,
    }
end

-- A book whose file is empty or was cut off while it was being copied: KOReader would show it as a blank page.
-- (Most book formats are zip files, and those have their list of contents at the very end.)
-- A PDF says what it is within its first 1024 bytes.
local ZIPPED = { epub = true, cbz = true, docx = true, odt = true }
local function damaged(path)
    local f = io.open(path, "rb")
    if not f then return end
    local size, bad = f:seek("end") or 0, nil
    local ext = (path:match("%.(%w+)$") or ""):lower()
    if size == 0 then
        bad = "empty"
    elseif ext == "pdf" then
        f:seek("set", 0)
        if not (f:read(1028) or ""):find("%PDF-", 1, true) then bad = "cut off" end
    elseif ZIPPED[ext] then
        f:seek("set", 0)
        local head = f:read(2)
        f:seek("set", math.max(0, size - 22))
        local whole = f:read(4) == "PK\5\6"
        if not whole then -- there may be a comment behind it
            f:seek("set", math.max(0, size - 65557))
            whole = (f:read("*a") or ""):find("PK\5\6", 1, true) ~= nil
        end
        if head ~= "PK" or not whole then bad = "cut off" end
    end
    f:close()
    return bad
end

local function openBook(path, close_widget, anyway)
    if not path then return end
    if require("libs/libkoreader-lfs").attributes(path, "mode") ~= "file" then
        Kit.forget(path)
        Kit.refresh()
        if close_widget and close_widget.reload then
            close_widget:reload(true)
        elseif close_widget and close_widget.back then
            close_widget:back() -- the page about a book that is gone
        end
        UIManager:show(InfoMessage:new{ text = "This book is no longer on the Kindle." })
        return
    end
    local bad = not anyway and damaged(path)
    if bad == "empty" then
        UIManager:show(InfoMessage:new{ text = "The file of this book is empty. Copy the book to the Kindle again." })
        return
    elseif bad then
        Screens.confirm{
            title = "This book is damaged",
            text = "Its file is not complete. That happens when the cable is pulled out while a book is still being copied.\n\nCopy the book to the Kindle again.",
            ok_text = "Open it anyway",
            cancel_text = "OK",
            quiet_ok = true,
            on_ok = function() Screens.openBook(path, close_widget, true) end,
        }
        return
    end
    Kit.stopIndexing()
    require("hushspeed").stop()
    -- Every Hush page goes: their covers would otherwise stay in memory for the whole reading session.
    Screens.closeAllPages()
    if close_widget then
        UIManager:close(close_widget)
    end
    -- Written to disk first: if this book takes KOReader down, Home says so after the restart.
    G_reader_settings:saveSetting("hush_opening", path)
    G_reader_settings:flush()
    local ReaderUI = require("apps/reader/readerui")
    ReaderUI:showReader(path)
    -- If KOReader gave up on the book without crashing (for example a damaged file), drop the mark.
    UIManager:scheduleIn(10, function()
        if not ReaderUI.instance and G_reader_settings:has("hush_opening") then
            G_reader_settings:delSetting("hush_opening")
            G_reader_settings:flush()
        end
    end)
end
Screens.openBook = openBook

-- Panel: cards over the current screen -------------------------------------------------------------
-- build() returns up to three widgets: top card, bottom card, centre card.
-- Tapping outside the cards closes the panel.
local Panel = InputContainer:extend{
    covers_fullscreen = false,
    modal = true,
    name = "hush_panel",
    ui = nil,
    plugin = nil,
}

function Panel:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = Kit.W(), h = Kit.H() }
    self.margin = S(24)
    self.card_w = self.card_w or (self.dimen.w - 2 * self.margin)
    self.inner_w = self.card_w - 2 * S(28) - 2 * S(3)
    self.ges_events = {
        TapOut = { GestureRange:new{ ges = "tap", range = self.dimen } },
        SwipeOut = { GestureRange:new{ ges = "swipe", range = self.dimen } },
        HoldOut = { GestureRange:new{ ges = "hold", range = self.dimen } },
    }
    self:rebuild()
end

function Panel:rebuild()
    local top, bottom, center = self:build()
    self.top_card = top and Kit.card(top, { width = self.card_w })
    self.bottom_card = bottom and Kit.card(bottom, { width = self.card_w })
    self.center_card = center and Kit.card(center, { width = self.card_w })
    -- Children must be consecutive: KOReader hands taps to children with ipairs, which stops at a gap.
    self[1], self[2], self[3] = nil, nil, nil
    local n = 0
    for _, c in ipairs({ self.bottom_card or false, self.top_card or false, self.center_card or false }) do
        if c then
            n = n + 1
            self[n] = c
        end
    end
end

function Panel:positions()
    local list = {}
    local x = math.floor((self.dimen.w - self.card_w) / 2)
    if self.top_card then
        table.insert(list, { self.top_card, x, self.margin })
    end
    if self.bottom_card then
        local h = self.bottom_card:getSize().h
        table.insert(list, { self.bottom_card, x, self.dimen.h - h - self.margin })
    end
    if self.center_card then
        local h = self.center_card:getSize().h
        table.insert(list, { self.center_card, x, math.max(self.margin, math.floor((self.dimen.h - h) / 2)) })
    end
    return list
end

function Panel:region()
    local r
    for _, p in ipairs(self:positions()) do
        local s = p[1]:getSize()
        local g = Geom:new{ x = p[2], y = p[3], w = s.w, h = s.h }
        r = r and r:combine(g) or g
    end
    return r or self.dimen
end

function Panel:paintTo(bb, x, y)
    for _, p in ipairs(self:positions()) do
        p[1]:paintTo(bb, x + p[2], y + p[3])
    end
end

function Panel:inCard(pos)
    for _, c in ipairs({ self.top_card, self.bottom_card, self.center_card }) do
        if c and c.dimen and pos:intersectWith(c.dimen) then return true end
    end
    return false
end

function Panel:show()
    UIManager:show(self, "ui", self:region())
end

function Panel:close()
    if self._closed then return end
    self._closed = true
    UIManager:close(self, "ui", self:region())
    self:runCloseCallback()
end

function Panel:runCloseCallback()
    if self.close_callback and not self._cb_done then
        self._cb_done = true
        self.close_callback()
    end
end

function Panel:update()
    if self._closed then return end
    local old = self:region()
    self:rebuild()
    local new = self:region()
    local r = old:combine(new)
    -- When the card got smaller, what is under the old card must be painted again too.
    UIManager:setDirty(new:contains(old) and self or "all", function() return "ui", r end)
end

function Panel:onTapOut(_, ges)
    if not self:inCard(ges.pos) then self:close() end
    return true
end
function Panel:onSwipeOut(_, ges)
    if not self:inCard(ges.pos) then self:close() end
    return true
end
function Panel:onHoldOut() return true end
function Panel:onCloseWidget()
    self._closed = true
    self:runCloseCallback() -- also when something else closed the card (e.g. going Home)
end

--- label on the left, [-] value [+] on the right
function Panel:stepper(label, value, minus, plus, opts)
    opts = opts or {}
    local bw, vw, bh = S(150), S(250), S(88)
    local controls = HorizontalGroup:new{
        align = "center",
        Kit.button{ text = opts.minus_text or "\u{2212}", width = bw, height = bh, size = 22, callback = minus,
            hold_callback = opts.minus_hold, enabled = minus ~= nil, show_parent = self },
        CenterContainer:new{ dimen = Geom:new{ w = vw, h = bh }, Kit.text{ text = value, kind = "bold", size = 19, max_width = vw - S(10) } },
        Kit.button{ text = opts.plus_text or "+", width = bw, height = bh, size = 22, callback = plus,
            hold_callback = opts.plus_hold, enabled = plus ~= nil, show_parent = self },
    }
    return spread(self.inner_w, Kit.text{ text = label, size = 18, gray = true }, controls)
end

--- label on the left, a set of choice buttons on the right
function Panel:choices(label, items, width)
    local row = Kit.buttonRow(items, width or (S(150) * 2 + S(250)), S(14), S(88), self)
    return spread(self.inner_w, Kit.text{ text = label, size = 18, gray = true }, row)
end

Screens.Panel = Panel

-- Choice: a centred card with one big button per option ---------------------------------------------
-- options: list of { id = ..., text = ..., enabled = bool }; on_pick(id) runs after the card closes.
-- keep_open: the card stays (for toggles); then on_pick gets (id, choice) and may call choice:update().
local Choice = Panel:extend{
    name = "hush_choice",
    title = nil,
    info = nil,
    options = nil,
    current = nil,
    on_pick = nil,
    keep_open = false,
    columns = 1,
    cancel_text = "Cancel",
}

--- One option as a list row: label on the left, a check mark on the right when it is the current one.
function Choice:row(o, on, W, h)
    local enabled = o.enabled ~= false
    local label = Kit.text{ text = o.text, kind = (on or o.bold) and "bold" or "sans", size = o.size or 19,
        color = enabled and Kit.BLACK or Kit.GRAY, max_width = W - S(o.words and 220 or 80) }
    local mark
    if o.words then -- a switch: a word says what the row is, or what a tap does
        mark = Kit.text{ text = on and "\u{2713}  " .. o.words[1] or o.words[2], kind = on and "bold" or "sans", size = 17, gray = not on }
    elseif on then
        mark = Kit.text{ text = "\u{2713}", kind = "bold", size = 22 }
    end
    return Tappable:new{
        Kit.spread(W, label, mark, h),
        callback = enabled and function() self:pick(o.id) end or nil,
    }
end

function Choice:build()
    local W = self.inner_w
    local vg = VerticalGroup:new{ align = "left" }
    if self.title then
        table.insert(vg, Kit.text{ text = self.title, kind = "bold", size = 22, width = W })
        table.insert(vg, Kit.vspace(10))
    end
    if self.info then
        table.insert(vg, Kit.text{ text = self.info, size = 16, gray = true, width = W })
        table.insert(vg, Kit.vspace(18))
    elseif self.title then
        table.insert(vg, Kit.vspace(8))
    end
    local opts = self.options or {}
    local per_row = self.columns or 1
    local function isOn(o)
        return self.current ~= nil and (o.id == self.current or (type(self.current) == "table" and self.current[o.id])) or false
    end
    if per_row == 1 then
        -- A list, like Kobo's and Kindle's settings: one row per option, the current one bold with a check mark.
        local h = #opts > 7 and S(84) or S(96)
        local step = h + Kit.line(W):getSize().h
        table.insert(vg, Kit.line(W))
        local room = self.dimen.h - 2 * self.margin - 2 * S(28) - 2 * S(3) - vg:getSize().h - S(18)
            - (self.cancel_text and S(88) or 0)
        vg._size = nil
        local fit = math.max(3, math.floor(room / step))
        local first, last = 1, #opts
        if #opts > fit then -- too many for one card: pages, with a row that leads to the next one
            local per = fit - 1
            local pages = math.ceil(#opts / per)
            self.page = math.min(self.page or 1, pages)
            first = (self.page - 1) * per + 1
            last = first + per - 1
            self.next_page = function()
                self.page = self.page % pages + 1
                self:update()
            end
        end
        for i = first, last do
            if opts[i] then
                table.insert(vg, self:row(opts[i], isOn(opts[i]), W, h))
                table.insert(vg, Kit.line(W))
            else
                table.insert(vg, VerticalSpan:new{ width = step }) -- the last page is as tall as the others
            end
        end
        if #opts > fit then
            local pages = math.ceil(#opts / (fit - 1))
            table.insert(vg, Tappable:new{
                Kit.spread(W, Kit.text{ text = "More\u{2026}", size = 19 },
                    Kit.text{ text = string.format("%d of %d  \u{203A}", self.page, pages), size = 16, gray = true }, h),
                callback = self.next_page,
            })
            table.insert(vg, Kit.line(W))
        end
        table.insert(vg, Kit.vspace(18))
    else
        -- A grid of buttons, for short values such as numbers.
        local h = #opts > 7 and S(84) or S(96)
        local i = 1
        while i <= #opts do
            local items = {}
            for j = i, math.min(#opts, i + per_row - 1) do
                local o = opts[j]
                local on = isOn(o)
                table.insert(items, {
                    text = (on and "\u{2713}  " or "") .. o.text,
                    thick = on,
                    primary = o.primary,
                    bold = on or o.bold,
                    size = o.size or 18,
                    enabled = o.enabled ~= false,
                    callback = function() self:pick(o.id) end,
                })
            end
            while #items < per_row do table.insert(items, { text = " ", enabled = false, bold = false }) end
            table.insert(vg, Kit.buttonRow(items, W, S(14), h, self))
            table.insert(vg, Kit.vspace(12))
            i = i + per_row
        end
        table.insert(vg, Kit.vspace(6))
    end
    if self.cancel_text then
        table.insert(vg, Kit.button{ text = self.cancel_text, width = W, height = S(88), bold = false, size = 18,
            callback = function() self:close() end, show_parent = self })
    end
    return nil, nil, vg
end

function Choice:pick(id)
    if self.keep_open then
        self.on_pick(id, self)
        return
    end
    self:close()
    self.on_pick(id) -- in the same go, so that the card's goodbye and the result are one refresh
end

Screens.Choice = Choice
function Screens.choose(opts)
    local c = Choice:new(opts)
    c:show()
    return c
end

-- Confirm: a card for actions that can't be undone or that lower the shield ------------------------
-- Ghost touches repeat on the same spots, so: Cancel comes first and the action sits well below it,
-- and taps in the first 400 ms after the card appears are ignored.
-- quiet_ok: the action is the one that is not recommended, so the other button gets the weight.
local Confirm = Panel:extend{ name = "hush_confirm", title = nil, text = nil, ok_text = "OK", on_ok = nil,
    cancel_text = "Cancel", quiet_ok = false }

function Confirm:init()
    self.guard_until = time.now() + time.ms(400)
    Panel.init(self)
end

function Confirm:handleEvent(event)
    if event.handler == "onGesture" and time.now() < self.guard_until then return true end
    return Panel.handleEvent(self, event)
end

function Confirm:build()
    local W = self.inner_w
    local vg = VerticalGroup:new{ align = "left" }
    if self.title then
        table.insert(vg, Kit.text{ text = self.title, kind = "bold", size = 22, width = W })
        table.insert(vg, Kit.vspace(12))
    end
    if self.text then
        table.insert(vg, Kit.text{ text = self.text, size = 17, width = W })
        table.insert(vg, Kit.vspace(28))
    end
    table.insert(vg, Kit.button{ text = self.cancel_text, width = W, height = S(88), size = 18,
        bold = self.quiet_ok, thick = self.quiet_ok, callback = function() self:close() end, show_parent = self })
    table.insert(vg, Kit.vspace(32))
    table.insert(vg, Kit.button{ text = self.ok_text, width = W, height = S(96), size = 19,
        bold = not self.quiet_ok, thick = not self.quiet_ok,
        callback = function()
            self:close()
            if self.on_ok then UIManager:nextTick(self.on_ok) end
        end, show_parent = self })
    return nil, nil, vg
end

Screens.Confirm = Confirm
--- Screens.confirm{ title = ..., text = ..., ok_text = "Remove book", on_ok = function() ... end }
function Screens.confirm(opts)
    local c = Confirm:new(opts)
    c:show()
    return c
end

--- Text input with the keyboard; on_done(text) is called with the trimmed text when it isn't empty (with
-- empty_ok also when it is).
function Screens.ask(title, value, ok_text, on_done, hint, empty_ok)
    local InputDialog = require("ui/widget/inputdialog")
    local dlg
    dlg = InputDialog:new{
        title = title,
        input = value or "",
        input_hint = hint,
        buttons = { {
            { text = "Cancel", id = "close", callback = function() UIManager:close(dlg) end },
            { text = ok_text or "OK", is_enter_default = true, callback = function()
                local t = util.trim(dlg:getInputText() or "")
                UIManager:close(dlg)
                if t ~= "" or empty_ok then UIManager:nextTick(function() on_done(t) end) end
            end },
        } },
    }
    UIManager:show(dlg)
    dlg:onShowKeyboard()
end

-- Tab bar ---------------------------------------------------------------------------------------------
Screens.TABS = { { "home", "Home" }, { "library", "Library" }, { "discover", "Discover" }, { "more", "More" } }

function Screens.tabBar(active, width, on_select)
    local n = #Screens.TABS
    local tw = math.floor(width / n)
    local row = HorizontalGroup:new{ align = "top" }
    for _, t in ipairs(Screens.TABS) do
        local on = t[1] == active
        local cell = VerticalGroup:new{
            align = "center",
            CenterContainer:new{ dimen = Geom:new{ w = tw, h = S(78) },
                Kit.text{ text = t[2], kind = on and "bold" or "sans", size = on and 20 or 19, color = on and Kit.BLACK or Kit.GRAY } },
            CenterContainer:new{ dimen = Geom:new{ w = tw, h = S(10) },
                on and Kit.line(tw - S(60), S(8), Kit.BLACK) or VerticalSpan:new{ width = S(8) } },
        }
        table.insert(row, Tappable:new{ cell, callback = function() on_select(t[1]) end })
    end
    return VerticalGroup:new{ align = "left", Kit.line(width, S(2)), Kit.vspace(6), row }
end

-- Base page ----------------------------------------------------------------------------------------
local Page = InputContainer:extend{
    covers_fullscreen = true,
    name = "hush_page",
    plugin = nil, -- the Hush plugin instance (for strips, navigation)
    tab = nil,    -- which tab is highlighted; nil: no tab bar (sub-pages)
}

function Page:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = Kit.W(), h = Kit.H() }
    self.content_w = self.dimen.w - S(96)
    self.full_h = self.dimen.h - S(56)
    self.tabbar_h = self.tab and S(96) or 0
    self.body_h = self.full_h - (self.tab and (self.tabbar_h + S(14)) or 0)
    self.ges_events = {
        Swipe = { GestureRange:new{ ges = "swipe", range = self.dimen } },
    }
    self:rebuild()
end

function Page:rebuild()
    local content = self:build()
    content._size = nil -- builders may measure a group before adding its last rows
    if self.tab then
        content = Kit.pinBottom(content, self.full_h, Screens.tabBar(self.tab, self.content_w, function(id)
            if id == self.tab then
                if self.onTabAgain then self:onTabAgain() end
                return
            end
            self.plugin:go(id, self)
        end), 8)
    end
    self[1] = FrameContainer:new{
        width = self.dimen.w,
        height = self.dimen.h,
        background = Kit.WHITE,
        bordersize = 0,
        padding = 0,
        padding_left = S(48),
        padding_right = S(48),
        padding_top = S(28),
        content,
    }
end

function Page:refresh(mode)
    if self._closed then return end
    self:rebuild()
    UIManager:setDirty(self, mode or "ui")
end

function Page:onShow()
    if self.plugin then self.plugin:paintHomeStrips(true) end
end

function Page:onSwipe(_, ges)
    if self.turn then
        if ges.direction == "west" then self:turn(1)
        elseif ges.direction == "east" then self:turn(-1) end
    end
    return true
end
function Page:onClose() UIManager:close(self); return true end
function Page:onCloseWidget() self._closed = true end

--- Closes a sub-page and shows what is under it again.
function Page:back()
    UIManager:close(self, "ui")
    if self.on_back then self.on_back() end
end

Screens.Page = Page

--- Closes every Hush page and card (without a refresh of its own: the next page paints the screen).
function Screens.closeAllPages()
    local list = {}
    for _, w in ipairs(UIManager._window_stack) do
        local widget = w.widget
        if widget and type(widget.name) == "string" and widget.name:sub(1, 5) == "hush_" then
            table.insert(list, widget)
        end
    end
    for i = #list, 1, -1 do
        UIManager:close(list[i])
    end
end

--- Standard pager row: [‹ Previous]  page x of y  [Next ›]; with one page only the text in the middle.
local function pager(page, pages, width, turn, show_parent, info)
    if pages <= 1 then
        return CenterContainer:new{ dimen = Geom:new{ w = width, h = S(84) }, Kit.text{ text = info or " ", size = 16, gray = true } }
    end
    local bw = S(220)
    local mid = width - 2 * bw
    return HorizontalGroup:new{
        align = "center",
        Kit.button{ text = "\u{2039}  Previous", width = bw, height = S(84), size = 17, enabled = page > 1,
            callback = function() turn(-1) end, show_parent = show_parent },
        CenterContainer:new{ dimen = Geom:new{ w = mid, h = S(84) },
            Kit.text{ text = info or (pages > 1 and string.format("Page %d of %d", page, pages) or " "), size = 16, gray = true } },
        Kit.button{ text = "Next  \u{203A}", width = bw, height = S(84), size = 17, enabled = page < pages,
            callback = function() turn(1) end, show_parent = show_parent },
    }
end
Screens.pager = pager

-- Home ---------------------------------------------------------------------------------------------
local Home = Page:extend{ name = "hush_home", tab = "home" }

function Home:init()
    self.books = Kit.sortBooks(Kit.allBooks(), "recent")
    self.stats = Kit.readingStats()
    self.kit_version = Kit.version
    Page.init(self)
    self:indexCovers()
end

--- Coming back from a page on top of Home: read the books again if anything changed there.
function Home:reload(only_if_changed)
    if only_if_changed and self.kit_version == Kit.version and not Kit.expectingBooks() then return end
    self.kit_version = Kit.version
    self.books = Kit.sortBooks(Kit.allBooks(), "recent")
    self.stats = Kit.readingStats()
    self:indexCovers()
    self:refresh("ui")
end

function Home:indexCovers()
    local todo = Kit.needsIndexing(self.books)
    if #todo == 0 then return end
    logger.info("Hush: extracting covers for", #todo, "books")
    Kit.indexInBackground(todo, function()
        if self._closed then return end
        self.books = Kit.sortBooks(Kit.allBooks(), "recent")
        self:refresh("ui")
    end)
end

function Home:statsCard(CW)
    local st = self.stats
    local arrow_w = S(40)
    local col_w = math.floor((CW - 2 * S(14) - 2 * S(3) - arrow_w) / 3)
    local goal = (Kit.settings().daily_goal or 0) * 60
    local bar_h = S(8)
    -- Every column has the same slots (label, value, bar), so the three values line up.
    local col_h = 0
    local function col(label, value, bar)
        local column = VerticalGroup:new{
            align = "center",
            Kit.text{ text = label, size = 14, gray = true },
            Kit.vspace(4),
            Kit.text{ text = value, kind = "bold", size = 20, max_width = col_w - S(10) },
            Kit.vspace(6),
            bar or VerticalSpan:new{ width = bar_h },
        }
        col_h = math.max(col_h, column:getSize().h)
        return CenterContainer:new{ dimen = Geom:new{ w = col_w, h = col_h }, column }
    end
    local today = Kit.shortDuration(st.today)
    local bar
    if goal > 0 then
        if st.today >= goal then
            today = "\u{2713} " .. today
        else
            today = string.format("%d of %d min", math.floor(st.today / 60), goal / 60)
        end
        bar = Kit.progress(col_w - S(60), st.today / goal, bar_h)
    end
    local row = HorizontalGroup:new{
        align = "center",
        col(goal > 0 and "Today's goal" or "Today", today, bar),
        col("This week", Kit.shortDuration(st.week)),
        col("Streak", st.streak == 1 and "1 day" or string.format("%d days", st.streak)),
        CenterContainer:new{ dimen = Geom:new{ w = arrow_w, h = col_h }, Kit.text{ text = "\u{203A}", size = 24, gray = true } },
    }
    return Tappable:new{
        Kit.card(row, { padding = S(10), width = CW }),
        callback = function() self.plugin:showActivity(self) end,
    }
end

function Home:build()
    local CW = self.content_w
    local vg = VerticalGroup:new{ align = "left" }

    table.insert(vg, Kit.header("Home", CW, {
        { widget = Screens.performanceButton(function()
            local on = not Kit.settings().performance
            self.plugin:setPerformance(on, self)
            Screens.toast(on and "Faster now. Faint marks of earlier pages may stay." or "The screen is cleaned every time now. A little slower.", S(146))
        end) },
        { text = "Search", width = S(146), callback = function() self.plugin:showLibrary(self, { search = true }) end },
        { text = "Light", width = S(146), callback = function() self.plugin:showLight() end },
        gap = 12,
    }, self, (os.date("%A %d %B"):gsub(" 0", " "))))
    table.insert(vg, Kit.vspace(22))

    local current_path = Kit.currentBookPath()
    local current
    for _, b in ipairs(self.books) do
        if b.path == current_path then current = b end
    end
    current = current or (self.books[1] and self.books[1].last_read and self.books[1]) or nil

    -- Continue reading card (not bigger: the covers under "Recent" live on what is left)
    local cover_w, cover_h = S(208), S(312)
    local pad = S(24)
    local inner = CW - 2 * pad - 2 * S(3)
    if current then
        local col_w = inner - cover_w - S(32)
        local open = function() openBook(current.path, self) end
        local top = VerticalGroup:new{
            align = "left",
            Kit.text{ text = current.title, kind = "serifbold", size = 24, width = col_w, lines = 2 },
            Kit.vspace(4),
            Kit.text{ text = current.author, size = 17, gray = true, max_width = col_w },
        }
        local pct = current.pct or 0
        local status
        if current.status == "complete" then
            status = "Finished"
        else
            status = string.format("%d%% read", math.floor(pct * 100 + 0.5))
            local st = self.stats
            if current.pages and st.total_pages > 30 and st.total > 0 then
                local left = (1 - pct) * current.pages * st.total / st.total_pages
                if left >= 60 then status = status .. "  \u{00B7}  about " .. Kit.duration(left) .. " left" end
            end
        end
        local label, action = "Continue", open
        -- At the end of a book the way on is another one. (KOReader keeps calling a book finished while it is read again.)
        if current.status == "complete" and (current.pct or 1) >= 0.98 then
            local nb = require("hushreader").nextInSeries(current.path)
            if nb and nb.status ~= "complete" then
                label, action = "Next in the series", function() openBook(nb.path, self) end
            else
                local fresh = #Kit.filterBooks(self.books, "unread") > 0
                label, action = "Choose your next book", function() self.plugin:showLibrary(self, { show_only = fresh and "unread" or "all" }) end
            end
        end
        local bottom = VerticalGroup:new{
            align = "left",
            Kit.progress(col_w, pct),
            Kit.vspace(6),
            Kit.text{ text = status, size = 16, gray = true, max_width = col_w },
            Kit.vspace(12),
            Kit.button{ text = label, width = col_w, height = S(88), primary = true, size = 21, callback = action, show_parent = self },
        }
        local filler = math.max(S(12), cover_h - top:getSize().h - bottom:getSize().h)
        local col = VerticalGroup:new{ align = "left", top, VerticalSpan:new{ width = filler }, bottom }
        table.insert(vg, Kit.card(HorizontalGroup:new{
            align = "top",
            Tappable:new{ Kit.cover(current, cover_w, cover_h), callback = open,
                hold_callback = function() self.plugin:showDetails(current, self) end },
            Kit.hspace(32),
            col,
        }, { padding = pad }))
    else
        local any = #self.books > 0
        table.insert(vg, Kit.card(VerticalGroup:new{
            align = "left",
            Kit.text{ text = any and "Start a book" or "No books yet", kind = "serifbold", size = 25 },
            Kit.vspace(14),
            Kit.text{ text = any and "Tap a cover below, or open your library." or
                "Send books from your phone or computer over Wi-Fi, or plug the Kindle into a computer.", size = 18, gray = true, width = inner },
            Kit.vspace(30),
            Kit.button{ text = any and "Open library" or "Send books over Wi-Fi", width = inner, primary = true, callback = function()
                if any then self.plugin:showLibrary(self) else self.plugin:showTransfer(self) end
            end, show_parent = self },
        }, { padding = pad }))
    end

    if current or self.stats.total > 0 then -- (before the first book there is nothing to count)
        table.insert(vg, Kit.vspace(16))
        table.insert(vg, self:statsCard(CW))
    end

    -- Recent
    local recent = {}
    for _, b in ipairs(self.books) do
        if not current or b.path ~= current.path then table.insert(recent, b) end
        if #recent == (current and 5 or 4) then break end
    end
    if #recent > 0 then
        local head = spread(CW, Kit.text{ text = current and "Recent" or "On this Kindle", kind = "bold", size = 18 },
            Tappable:new{ CenterContainer:new{ dimen = Geom:new{ w = S(200), h = S(56) },
                Kit.text{ text = "See all  \u{203A}", kind = "bold", size = 16 } },
                callback = function() self.plugin:go("library", self) end })
        local n = current and 5 or 4 -- (smaller covers when a book is open, so one more fits)
        local gap = S(40)
        local tw = math.floor((CW - gap * (n - 1)) / n)
        -- Covers take whatever height is left above the tab bar (less when a book is open).
        vg._size = nil
        local label_h = Kit.STATUS_H() + S(8)
        local th = math.min(math.floor(tw * 1.45), self.body_h - vg:getSize().h - S(12) - head:getSize().h - S(4) - label_h - S(8))
        if th >= S(110) then
            table.insert(vg, Kit.vspace(12))
            table.insert(vg, head)
            table.insert(vg, Kit.vspace(4))
            local row = HorizontalGroup:new{ align = "top" }
            for i, b in ipairs(recent) do
                table.insert(row, Tappable:new{ Kit.coverTile(b, tw, th), callback = function() openBook(b.path, self) end,
                    hold_callback = function() self.plugin:showDetails(b, self) end })
                if i < #recent then table.insert(row, Kit.hspace(40)) end
            end
            table.insert(vg, row)
        end
    end
    vg._size = nil
    return vg
end

Screens.Home = Home

-- Library ------------------------------------------------------------------------------------------
local Library = Page:extend{ name = "hush_library", tab = "library", page = 1 }

local MODES = { { "books", "Books" }, { "authors", "Authors" }, { "series", "Series" }, { "collections", "Collections" } }

local function ReadCollection() return require("readcollection") end

local function collectionLabel(name)
    if name == ReadCollection().default_collection_name then return "Favorites" end
    return name
end

function Library:init()
    local s = Kit.settings()
    self.sort = s.sort
    self.view = s.view
    self.filter = self.show_only or s.filter
    self.mode = self.mode or "books"
    self:load()
    Page.init(self)
    local todo = Kit.needsIndexing(self.all)
    if #todo > 0 then
        Kit.indexInBackground(todo, function()
            if self._closed then return end
            self:load()
            self:refresh("ui")
        end)
    end
    if self.search then
        self.search = nil
        UIManager:nextTick(function() self:askSearch() end)
    end
end

function Library:showingBooks()
    return self.mode == "books" or self.group ~= nil or self.query ~= nil
end

function Library:perPage()
    if not self:showingBooks() then return 7 end
    return self.view == "grid" and 8 or 6
end

function Library:collectionBooks(name)
    local coll = ReadCollection().coll[name] or {}
    local out = {}
    for _, b in ipairs(self.all) do
        local real = ffiUtil.realpath(b.path) or b.path
        if coll[real] or coll[b.path] then table.insert(out, b) end
    end
    return out
end

function Library:load()
    self.kit_version = Kit.version
    self.all = Kit.allBooks()
    if self:showingBooks() then
        local base = self.all
        local sort = self.sort
        if self.group then
            if self.group.kind == "collection" then
                base = self:collectionBooks(self.group.name)
            else
                base = {}
                for _, g in ipairs(Kit.groupBooks(self.all, self.group.kind)) do
                    if g.name == self.group.name then base = g.books end
                end
                if self.group.kind == "series" then sort = "series" end
            end
        end
        self.items = Kit.sortBooks(Kit.filterBooks(base, self.filter, self.query), sort)
    elseif self.mode == "collections" then
        local RC = ReadCollection()
        self.items = {}
        for name in pairs(RC.coll) do
            table.insert(self.items, { name = name, label = collectionLabel(name), books = self:collectionBooks(name),
                order = RC.coll_settings[name] and RC.coll_settings[name].order or 0 })
        end
        table.sort(self.items, function(a, b) return a.order < b.order end)
    else
        self.items = Kit.groupBooks(self.all, self.mode == "authors" and "author" or "series")
    end
    self.pages = math.max(1, math.ceil(#self.items / self:perPage()))
    self.page = math.max(1, math.min(self.page, self.pages))
end

--- keep_page: also means "coming back from another page", which needs nothing when nothing changed there.
function Library:reload(keep_page, force)
    if keep_page and not force and self.kit_version == Kit.version then return end
    if not keep_page then self.page = 1 end
    self:load()
    self:refresh("ui")
end

function Library:turn(delta)
    local p = math.max(1, math.min(self.pages, self.page + delta))
    if p ~= self.page then
        self.page = p
        self:refresh("ui")
    end
end

function Library:onTabAgain()
    if self.group or self.query or self.mode ~= "books" then
        self.group, self.query, self.mode = nil, nil, "books"
        self:reload()
    end
end

--- One author, series or collection; Back returns to the same page of the list.
function Library:openGroup(group)
    self.list_page = self.page
    self.group = group
    self:reload()
end

function Library:closeGroup()
    self.group = nil
    self.page = self.list_page or 1
    self:reload(true, true)
end

function Library:askSearch()
    Screens.ask("Search your books", self.query, "Search", function(text)
        if text == "" and not self.query then return end
        self.group = nil -- the search is over the whole library
        self.query = text ~= "" and text or nil -- (nothing: all books again)
        self:reload()
    end, "Title, author or series", true)
end

function Library:pickFilter()
    local opts = {}
    for _, f in ipairs(Kit.FILTERS) do table.insert(opts, { id = f[1], text = f[2] }) end
    Screens.choose{ title = "Show", options = opts, current = self.filter, on_pick = function(id)
        self.filter = id
        Kit.settings().filter = id
        G_reader_settings:flush()
        self:reload()
    end }
end

function Library:pickSort()
    local opts = {}
    for _, f in ipairs(Kit.SORTS) do table.insert(opts, { id = f[1], text = f[2] }) end
    Screens.choose{ title = "Sort by", options = opts, current = self.sort, on_pick = function(id)
        self.sort = id
        Kit.settings().sort = id
        G_reader_settings:flush()
        self:reload()
    end }
end

function Library:toggleView()
    local old_per = self:perPage()
    self.view = self.view == "grid" and "list" or "grid"
    Kit.settings().view = self.view
    G_reader_settings:flush()
    self.page = math.floor(((self.page - 1) * old_per) / self:perPage()) + 1
    self:reload(true, true)
end

local function labelOf(list, id)
    for _, f in ipairs(list) do if f[1] == id then return f[2] end end
    return id
end

function Library:newCollection()
    Screens.ask("New collection", "", "Create", function(name)
        local RC = ReadCollection()
        if RC.coll[name] then
            UIManager:show(Notification:new{ text = "That collection already exists" })
            return
        end
        RC:addCollection(name)
        RC:write({ [name] = true })
        self:reload(true, true)
    end, "Name")
end

function Library:collectionActions(item)
    local RC = ReadCollection()
    Screens.choose{
        title = item.label,
        info = string.format("%d book%s", #item.books, #item.books == 1 and "" or "s"),
        options = {
            { id = "open", text = "Open" },
            { id = "rename", text = "Rename", enabled = item.name ~= RC.default_collection_name },
            { id = "delete", text = "Delete collection", enabled = item.name ~= RC.default_collection_name },
        },
        on_pick = function(id)
            if id == "open" then
                self:openGroup({ kind = "collection", name = item.name, label = item.label })
            elseif id == "rename" then
                Screens.ask("Rename collection", item.name, "Rename", function(name)
                    if name == item.name then return end
                    if RC.coll[name] then
                        UIManager:show(Notification:new{ text = "That collection already exists" })
                        return
                    end
                    RC:renameCollection(item.name, name)
                    RC:write()
                    self:reload(true, true)
                end)
            elseif id == "delete" then
                Screens.confirm{
                    title = string.format("Delete \u{201C}%s\u{201D}?", item.label),
                    text = "The collection goes; its books stay in your library.",
                    ok_text = "Delete collection",
                    on_ok = function()
                        RC:removeCollection(item.name)
                        RC:write()
                        self:reload(true, true)
                    end,
                }
            end
        end,
    }
end

function Library:bookRow(b, CW, row_h)
    local thumb_h = math.min(S(120), row_h - S(16))
    local thumb_w = math.floor(thumb_h * 2 / 3)
    local more_w = S(96)
    local text_w = CW - thumb_w - S(28) - more_w
    local sub, kind = b.author, self.group and self.group.kind
    local number = b.series and b.series_index and "#" .. (tostring(b.series_index):gsub("%.0$", ""))
    if kind == "series" and number then
        sub = number .. "  \u{00B7}  " .. b.author
    elseif kind == "author" then -- (the author is the title of the page)
        sub = b.series and b.series .. (number and " " .. number or "") or ""
    end
    local state = Kit.statusText(b)
    if state == "Finished" then state = "\u{2713} Finished" end
    local info = VerticalGroup:new{
        align = "left",
        Kit.text{ text = b.title, kind = "bold", size = 19, max_width = text_w },
        Kit.text{ text = (sub ~= "" and (sub .. "  \u{00B7}  ") or "") .. state, size = 16, gray = true, max_width = text_w },
    }
    local main = Tappable:new{
        HorizontalGroup:new{
            align = "center",
            CenterContainer:new{ dimen = Geom:new{ w = thumb_w, h = row_h }, (Kit.cover(b, thumb_w, thumb_h)) },
            Kit.hspace(28),
            LeftContainer:new{ dimen = Geom:new{ w = text_w, h = row_h }, info },
        },
        callback = function() openBook(b.path, self) end,
        hold_callback = function() self.plugin:showDetails(b, self) end,
    }
    local more = Tappable:new{
        CenterContainer:new{ dimen = Geom:new{ w = more_w, h = row_h }, Kit.text{ text = "\u{2022}\u{2022}\u{2022}", size = 20, gray = true } },
        callback = function() self.plugin:showDetails(b, self) end,
    }
    return HorizontalGroup:new{ align = "center", main, more }
end

function Library:bookTile(b, tw, th)
    return Tappable:new{
        Kit.coverTile(b, tw, th),
        callback = function() openBook(b.path, self) end,
        hold_callback = function() self.plugin:showDetails(b, self) end,
    }
end

--- Plain text tabs (like the tab bar at the bottom): the current one bold and underlined.
function Screens.textTabs(items, active, width, on_select)
    local tw = math.floor(width / #items)
    local row = HorizontalGroup:new{ align = "top" }
    for _, t in ipairs(items) do
        local on = t[1] == active
        table.insert(row, Tappable:new{
            VerticalGroup:new{
                align = "center",
                CenterContainer:new{ dimen = Geom:new{ w = tw, h = S(64) },
                    Kit.text{ text = t[2], kind = on and "bold" or "sans", size = 18, color = on and Kit.BLACK or Kit.GRAY } },
                CenterContainer:new{ dimen = Geom:new{ w = tw, h = S(6) },
                    on and Kit.line(tw - S(40), S(4), Kit.BLACK) or VerticalSpan:new{ width = S(4) } },
            },
            callback = function() if not on then on_select(t[1]) end end,
        })
    end
    return row
end

--- A row of text links (no boxes), e.g. "All books ▾   Sort: Recent ▾          Covers"
local function linkRow(width, left_items, right_item, h)
    local function link(it)
        return Tappable:new{
            CenterContainer:new{ dimen = Geom:new{ w = Kit.text{ text = it.text, size = 16 }:getSize().w + S(36), h = h },
                Kit.text{ text = it.text, size = 16, kind = it.bold and "bold" or "sans" } },
            callback = it.callback,
        }
    end
    local left = HorizontalGroup:new{ align = "center" }
    for i, it in ipairs(left_items) do
        if i > 1 then table.insert(left, Kit.hspace(8)) end
        table.insert(left, link(it))
    end
    return spread(width, left, right_item and link(right_item) or nil, h)
end

function Library:build()
    local CW = self.content_w
    local vg = VerticalGroup:new{ align = "left" }
    local title, subtitle = "Library", nil
    local buttons = { { text = "Search", callback = function() self:askSearch() end } }
    local n = #self.items
    if self.group then
        title = self.group.label or self.group.name
        subtitle = ({ author = "Author", series = "Series", collection = "Collection" })[self.group.kind]
            .. string.format("  \u{00B7}  %d book%s", n, n == 1 and "" or "s")
        table.insert(buttons, 1, { text = "\u{2039} Back", callback = function() self:closeGroup() end })
    elseif self.query then
        title = "\u{201C}" .. self.query .. "\u{201D}"
        subtitle = string.format("%d result%s", n, n == 1 and "" or "s")
        table.insert(buttons, 1, { text = "\u{2715} Clear", callback = function() self.query = nil; self:reload() end })
    end
    table.insert(vg, Kit.header(title, CW, buttons, self, subtitle))
    table.insert(vg, Kit.vspace(10))

    if not self.group and not self.query then
        table.insert(vg, Screens.textTabs(MODES, self.mode, CW, function(id) self.mode = id; self:reload() end))
        table.insert(vg, Kit.line(CW))
    end

    if self:showingBooks() then
        local links = { { text = labelOf(Kit.FILTERS, self.filter) .. "  \u{25BE}", callback = function() self:pickFilter() end } }
        if not (self.group and self.group.kind == "series") then -- (a series is always in reading order)
            table.insert(links, { text = "Sort: " .. labelOf(Kit.SORTS, self.sort) .. "  \u{25BE}", callback = function() self:pickSort() end })
        end
        table.insert(vg, linkRow(CW, links, { text = self.view == "grid" and "List view" or "Cover view", bold = true, callback = function() self:toggleView() end }, S(72)))
        table.insert(vg, Kit.line(CW))
    elseif self.mode == "collections" then
        table.insert(vg, linkRow(CW, { { text = "+  New collection", bold = true, callback = function() self:newCollection() end } }, nil, S(72)))
        table.insert(vg, Kit.line(CW))
    end

    -- Size rows and tiles from the space that is really left above the pager.
    vg._size = nil
    local count_text = string.format("%d %s", n, self:showingBooks() and (n == 1 and "book" or "books")
        or self.mode == "authors" and (n == 1 and "author" or "authors") or self.mode == "series" and "series"
        or (n == 1 and "collection" or "collections"))
    local pager_row = pager(self.page, self.pages, CW, function(d) self:turn(d) end, self,
        self.pages > 1 and string.format("Page %d of %d  \u{00B7}  %s", self.page, self.pages, count_text) or count_text)
    local avail = self.body_h - vg:getSize().h - pager_row:getSize().h - S(14)
    local per = self:perPage()
    local first = (self.page - 1) * per + 1
    local last = math.min(n, first + per - 1)
    if self:showingBooks() then
        if self.view == "grid" then
            local cols, gap = 4, S(40)
            local tw = math.floor((CW - gap * (cols - 1)) / cols)
            local label_h = Kit.STATUS_H() + S(8)
            local rows = math.ceil(per / cols)
            local th = math.min(math.floor(tw * 1.42), math.floor((avail - S(16) - S(14) * (rows - 1)) / rows) - label_h)
            table.insert(vg, Kit.vspace(16))
            local row
            for i = first, last do
                local k = i - first
                if k % cols == 0 then
                    if row then table.insert(vg, row); table.insert(vg, Kit.vspace(14)) end
                    row = HorizontalGroup:new{ align = "top" }
                else
                    table.insert(row, Kit.hspace(40))
                end
                table.insert(row, self:bookTile(self.items[i], tw, th))
            end
            if row then table.insert(vg, row) end
        else
            local row_h = math.min(S(130), math.floor(avail / per) - S(2))
            for i = first, last do
                table.insert(vg, self:bookRow(self.items[i], CW, row_h))
                table.insert(vg, Kit.line(CW))
            end
        end
        if n == 0 then
            table.insert(vg, Kit.vspace(60))
            local msg
            if #self.all == 0 then
                msg = "No books yet.\n\nPlug the Kindle into a computer: it asks if you want to connect. Or use Discover \u{2192} Send books over Wi-Fi."
            elseif self.query then
                msg = "Nothing matches \u{201C}" .. self.query .. "\u{201D}."
            elseif self.group and self.group.kind == "collection" then
                msg = "This collection is empty.\n\nOpen a book's details and tap Collections to add it."
            else
                msg = "No " .. labelOf(Kit.FILTERS, self.filter):lower() .. " books here."
            end
            table.insert(vg, Kit.text{ text = msg, size = 19, gray = true, width = CW, align = "center" })
        end
    else
        local row_h = math.min(S(104), math.floor(avail / per) - S(2))
        for i = first, last do
            local item = self.items[i]
            local count = #item.books
            local label = item.label or item.name
            local row = CenterContainer:new{ dimen = Geom:new{ w = CW, h = row_h },
                spread(CW, Kit.text{ text = label, kind = "bold", size = 20, max_width = CW - S(220) },
                    Kit.text{ text = string.format("%d book%s  \u{203A}", count, count == 1 and "" or "s"), size = 16, gray = true }) }
            table.insert(vg, Tappable:new{
                row,
                callback = function()
                    if self.mode == "collections" then
                        self:openGroup({ kind = "collection", name = item.name, label = label })
                    else
                        self:openGroup({ kind = self.mode == "authors" and "author" or "series", name = item.name })
                    end
                end,
                hold_callback = self.mode == "collections" and function() self:collectionActions(item) end or nil,
            })
            table.insert(vg, Kit.line(CW))
        end
        local empty = self.mode == "collections"
        for _, item in ipairs(self.items) do empty = empty and #item.books == 0 end
        if n == 0 or empty then
            table.insert(vg, Kit.vspace(60))
            table.insert(vg, Kit.text{ text = self.mode == "series" and "None of your books have series information."
                or "To put a book into a collection, hold the book in the list, then tap Collections.",
                size = 19, gray = true, width = CW, align = "center" })
        end
    end
    return Kit.pinBottom(vg, self.body_h, pager_row, 10)
end

Screens.Library = Library

-- Book details -------------------------------------------------------------------------------------
local Details = Page:extend{ name = "hush_details", book = nil, on_change = nil }

local function cleanDescription(s)
    if not s or s == "" then return nil end
    s = s:gsub("<[Bb][Rr]%s*/?>", "\n"):gsub("</[Pp]>", "\n\n"):gsub("<[^>]+>", "")
    s = util.htmlEntitiesToUtf8(s)
    s = s:gsub("\r", ""):gsub("[ \t]+", " "):gsub("\n%s*\n%s*\n+", "\n\n")
    s = util.trim(s)
    return s ~= "" and s or nil
end

function Details:init()
    self.info = Kit.bookDetails(self.book)
    if self.info.has_meta and not self.book.indexed then -- its title was read only after Hush last looked
        Kit.forget(self.book.path)
        self.book = Kit.book(self.book.path) or self.book
    end
    Page.init(self)
end

function Details:changed()
    Kit.forget(self.book.path)
    self.book = Kit.book(self.book.path)
    if self.on_change then self.on_change() end
    self:refresh("ui")
end

function Details:toggleFinished()
    local b = self.book
    local finished = b.status == "complete"
    local ds = DocSettings:open(b.path)
    local summary = ds:readSetting("summary") or {}
    summary.status = finished and "reading" or "complete"
    summary.modified = os.date("%Y-%m-%d", os.time())
    ds:saveSetting("summary", summary)
    ds:flush()
    pcall(function() require("ui/widget/booklist").setBookInfoCacheProperty(b.path, "status", summary.status) end)
    UIManager:show(Notification:new{ text = finished and "Marked as not finished" or "Marked as finished" })
    self:changed()
end

--- "Read again": from the first page, not from where the last reading ended.
function Details:readAgain()
    local b = self.book
    pcall(function()
        local ds = DocSettings:open(b.path)
        for _, k in ipairs({ "last_xpointer", "last_page", "percent_finished" }) do ds:delSetting(k) end
        local summary = ds:readSetting("summary") or {}
        summary.status = "reading"
        summary.modified = os.date("%Y-%m-%d", os.time())
        ds:saveSetting("summary", summary)
        ds:flush()
    end)
    pcall(function() require("ui/widget/booklist").setBookInfoCacheProperty(b.path, "status", "reading") end)
    Kit.forget(b.path)
    openBook(b.path, self)
end

function Details:collections()
    local RC = ReadCollection()
    local function options()
        local names = {}
        for name in pairs(RC.coll) do table.insert(names, name) end
        table.sort(names, function(a, b)
            return (RC.coll_settings[a] and RC.coll_settings[a].order or 0) < (RC.coll_settings[b] and RC.coll_settings[b].order or 0)
        end)
        local opts = {}
        for _, name in ipairs(names) do table.insert(opts, { id = name, text = collectionLabel(name), words = { "Added", "Add" } }) end
        table.insert(opts, { id = "\0new", text = "+  New collection", bold = false })
        return opts
    end
    local real = ffiUtil.realpath(self.book.path) or self.book.path
    local function current()
        local cur = {}
        for name, coll in pairs(RC.coll) do if coll[real] then cur[name] = true end end
        return cur
    end
    Screens.choose{
        title = "Collections",
        info = "Where \u{201C}" .. self.book.title .. "\u{201D} belongs. Tap to add or remove it.",
        options = options(),
        current = current(),
        keep_open = true,
        cancel_text = "Done",
        on_pick = function(id, choice)
            if id == "\0new" then
                choice:close()
                Screens.ask("New collection", "", "Create", function(name)
                    if not RC.coll[name] then RC:addCollection(name) end
                    RC:addItem(self.book.path, name)
                    RC:write({ [name] = true })
                    UIManager:show(Notification:new{ text = "Added to " .. name })
                    Kit.touch()
                    if self.on_change then self.on_change() end
                end, "Name")
                return
            end
            if RC.coll[id][real] then
                RC:removeItem(self.book.path, id)
            else
                RC:addItem(self.book.path, id)
                RC:write({ [id] = true })
            end
            Kit.touch()
            choice.options = options()
            choice.current = current()
            choice:update()
            if self.on_change then self.on_change() end
        end,
    }
end

function Details:delete()
    local b = self.book
    Screens.confirm{
        title = string.format("Remove \u{201C}%s\u{201D}?", b.title),
        text = "The book is deleted from this Kindle, with its highlights, notes and reading position.",
        ok_text = "Remove book",
        on_ok = function()
            local FileManager = require("apps/filemanager/filemanager")
            local ok = pcall(FileManager.deleteFile, FileManager, b.path, true)
            if not ok or require("libs/libkoreader-lfs").attributes(b.path, "mode") then
                UIManager:show(InfoMessage:new{ text = "Could not remove the book." })
                return
            end
            if G_reader_settings:readSetting("lastfile") == b.path then G_reader_settings:delSetting("lastfile") end
            Kit.forget(b.path)
            Kit.refresh()
            UIManager:show(Notification:new{ text = "Book removed" })
            self:back()
        end,
    }
end

function Details:build()
    local CW = self.content_w
    local b = self.book
    local info = self.info or {}
    local vg = VerticalGroup:new{ align = "left" }
    table.insert(vg, Kit.header("Book details", CW, {
        { text = "\u{2039} Back", callback = function() self:back() end },
    }, self))
    table.insert(vg, Kit.vspace(22))

    local cover_w, cover_h = S(300), S(450)
    local col_w = CW - cover_w - S(36)
    local col = VerticalGroup:new{ align = "left" }
    table.insert(col, Kit.text{ text = b.title, kind = "serifbold", size = 25, width = col_w, lines = 4 })
    table.insert(col, Kit.vspace(10))
    if b.author ~= "" then
        table.insert(col, Kit.text{ text = b.author, size = 18, gray = true, width = col_w, lines = 2 })
        table.insert(col, Kit.vspace(8))
    end
    if b.series then
        local idx = b.series_index and ("Book " .. (tostring(b.series_index):gsub("%.0$", "")) .. " of ") or ""
        table.insert(col, Kit.text{ text = idx .. b.series, size = 16, gray = true, width = col_w, lines = 1 })
        table.insert(col, Kit.vspace(8))
    end
    table.insert(col, Kit.vspace(14))
    local state = Kit.state(b)
    if state == "reading" then
        table.insert(col, Kit.progress(col_w, b.pct or 0))
        table.insert(col, Kit.vspace(10))
    end
    table.insert(col, Kit.text{ text = state == "finished" and "Finished" or (state == "reading" and string.format("%d%% read", math.floor((b.pct or 0) * 100 + 0.5)) or "Not started"), size = 17, kind = "bold" })
    table.insert(col, Kit.vspace(16))
    local facts = { b.ext:upper(), Kit.fileSize(b.size) }
    if b.pages then table.insert(facts, 1, string.format("%d pages", b.pages)) end
    table.insert(col, Kit.text{ text = table.concat(facts, "  \u{00B7}  "), size = 15, gray = true, width = col_w })
    if b.author == "" then -- (nothing else tells which file this is)
        table.insert(col, Kit.vspace(6))
        table.insert(col, Kit.text{ text = b.path:match("([^/]+)$"), size = 13, gray = true, width = col_w, lines = 2 })
    end

    table.insert(vg, HorizontalGroup:new{ align = "top", Kit.cover(b, cover_w, cover_h), Kit.hspace(36), col })
    table.insert(vg, Kit.vspace(26))

    local desc = cleanDescription(info.description)
    -- KOReader keeps calling a book finished while it is read a second time: only start over at its end.
    local again = state == "finished" and (b.pct or 1) >= 0.98
    local buttons = VerticalGroup:new{
        align = "center",
        Kit.button{ text = state == "unread" and "Start reading" or again and "Read again" or "Continue reading",
            primary = true, size = 21, width = CW, height = S(100), show_parent = self,
            callback = function() if again then self:readAgain() else openBook(b.path, self) end end },
        Kit.vspace(16),
        Kit.buttonRow({
            { text = state == "finished" and "Mark as not finished" or "Mark as finished", size = 18, callback = function() self:toggleFinished() end },
            { text = "Collections", size = 18, callback = function() self:collections() end },
        }, CW, S(20), S(96), self),
        Kit.vspace(8),
        -- Kept apart from the everyday buttons, and quiet: it deletes a file (with a confirmation).
        Tappable:new{ CenterContainer:new{ dimen = Geom:new{ w = CW, h = S(72) },
            Kit.text{ text = "Remove from this Kindle\u{2026}", size = 16, gray = true } },
            callback = function() self:delete() end },
    }
    if desc then
        local avail = self.full_h - vg:getSize().h - buttons:getSize().h - S(40)
        local face = Kit.face("serif", 17)
        local line_h = math.floor(face.size * 1.35)
        local lines = math.max(2, math.floor((avail - S(60)) / line_h))
        table.insert(vg, Kit.text{ text = desc, kind = "serif", size = 17, width = CW, lines = lines })
        if #desc > lines * 60 then
            table.insert(vg, Kit.vspace(6))
            table.insert(vg, Tappable:new{ Kit.text{ text = "Read the full description \u{203A}", size = 16, kind = "bold" },
                callback = function()
                    UIManager:show(require("ui/widget/textviewer"):new{ title = b.title, text = desc })
                end })
        end
    else
        table.insert(vg, Kit.text{ text = "No description in this book.", size = 16, gray = true })
    end
    return Kit.pinBottom(vg, self.full_h, buttons, 16)
end

Screens.Details = Details
Screens.InfoMessage = InfoMessage
Screens.Event = Event

return Screens
