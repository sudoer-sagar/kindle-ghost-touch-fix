--[[
Hush Discover and More tabs, and the pages they open: reading stats (Activity), reading settings,
ghost-touch shield, device, help.
]]

local CenterContainer = require("ui/widget/container/centercontainer")
local Device = require("device")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local InfoMessage = require("ui/widget/infomessage")
local NetworkMgr = require("ui/network/manager")
local Notification = require("ui/widget/notification")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local logger = require("logger")

local Kit = require("hushkit")
local Screens = require("hushscreens")
local S = Kit.S
local spread = Kit.spread
local Tappable = Screens.Tappable
local Page = Screens.Page

local More = {}

--- A tappable list row: title and subtitle on the left, value and chevron on the right.
local function row(width, title, sub, value, callback, height)
    local left = VerticalGroup:new{ align = "left",
        Kit.text{ text = title, kind = "bold", size = 20, max_width = width - S(300) } }
    if sub and sub ~= "" then
        table.insert(left, Kit.vspace(4))
        table.insert(left, Kit.text{ text = sub, size = 15, gray = true, max_width = width - S(300) })
    end
    local right = Kit.text{ text = (value and value ~= "" and (value .. "   ") or "") .. "\u{203A}", size = 18, gray = true, max_width = S(420) }
    return Tappable:new{
        CenterContainer:new{ dimen = Geom:new{ w = width, h = height or S(108) }, spread(width, left, right) },
        callback = callback,
    }
end
More.row = row

-- Discover -------------------------------------------------------------------------------------------
local Discover = Page:extend{ name = "hush_discover", tab = "discover" }

function Discover:tile(w, h, title, desc, callback)
    local inner = w - 2 * S(24) - 2 * S(3)
    local head = Kit.text{ text = title, kind = "bold", size = 21, width = inner, lines = 2 }
    local body
    for lines = 5, 1, -1 do -- as much of the description as the tile has room for
        body = Kit.text{ text = desc, size = 16, gray = true, width = inner, lines = lines }
        if head:getSize().h + S(10) + body:getSize().h <= h - 2 * S(20) or lines == 1 then break end
        body:free()
    end
    return Tappable:new{
        Kit.card(VerticalGroup:new{ align = "left", head, Kit.vspace(10), body }, { width = w, height = h, padding = S(20), pad_h = S(24) }),
        callback = callback,
    }
end

function Discover:build()
    local CW = self.content_w
    local vg = VerticalGroup:new{ align = "left" }
    table.insert(vg, Kit.header("Discover", CW, nil, self, "Get books onto this Kindle"))
    table.insert(vg, Kit.vspace(22))
    local gap = S(24)
    local tw = math.floor((CW - gap) / 2)
    local th = math.floor((self.body_h - vg:getSize().h - 2 * gap - S(8)) / 3)
    th = math.min(th, S(300))
    local p = self.plugin
    local tiles = {
        { "Send books over Wi-Fi", "From any phone or computer on the same Wi-Fi. Open the address shown and drop books in. No cable, no app.",
            function() p:showTransfer(self) end },
        { "Connect to computer", "Use the USB cable and copy books into the Kindle like a USB drive.",
            function() require("hushusb").connectFromMenu(p.ui) end },
        { "Project Gutenberg", "Over 70,000 free classics to download. Needs Wi-Fi.",
            function() p:openCatalog("Project Gutenberg") end },
        { "Standard Ebooks", "Free classics, carefully typeset and proofread. Needs Wi-Fi.",
            function() p:openCatalog("Standard Ebooks") end },
        { "More free catalogs", "Internet Archive and others. The button at the top left there adds your own.",
            function() p:openCatalog(nil) end },
        { "Calibre", "Start \u{201C}Wireless device connection\u{201D} in Calibre on your computer, then tap here.",
            function() p:startCalibre() end },
    }
    for i = 1, #tiles, 2 do
        local a, b = tiles[i], tiles[i + 1]
        table.insert(vg, HorizontalGroup:new{
            align = "top",
            self:tile(tw, th, a[1], a[2], a[3]),
            Kit.hspace(24),
            b and self:tile(tw, th, b[1], b[2], b[3]) or Kit.hspace(1),
        })
        if i + 2 <= #tiles then table.insert(vg, VerticalSpan:new{ width = gap }) end
    end
    return vg
end

More.Discover = Discover

-- More tab ---------------------------------------------------------------------------------------------
local MorePage = Page:extend{ name = "hush_more", tab = "more" }

local function wifiState()
    local on, connected = false, false
    pcall(function() on = NetworkMgr:isWifiOn() end)
    pcall(function() connected = NetworkMgr:isConnected() end)
    if connected then return "Connected" end
    return on and "On" or "Off"
end

--- Everything the shield kept away since KOReader started.
local function blockedCount(api)
    local n = 0
    for _, k in ipairs({ "band", "weak", "slide", "multi", "short", "stuck" }) do n = n + (api.stats[k] or 0) end
    return n
end

function MorePage:build()
    local CW = self.content_w
    local p = self.plugin
    local vg = VerticalGroup:new{ align = "left" }
    table.insert(vg, Kit.header("More", CW, nil, self))
    table.insert(vg, Kit.vspace(12))
    local api = Kit.touchApi()
    local blocked = api and blockedCount(api) or 0
    local st = Kit.readingStats()
    local rows = {
        { "Reading stats", "Time read, streak, most-read books", Kit.duration(st.today) .. " today", function() p:showActivity(self) end },
        { "Wi-Fi", "Turn on or off, choose a network", wifiState(), function() p:wifiMenu(function() self:refresh() end) end },
        { "Dictionary", "Look up any word", nil, function() p:lookupWord() end },
        { "My words", "Words you looked up while reading", nil, function() p:showVocabulary() end },
        { "Reading settings", "Page turns, sleep, clock, daily goal", nil, function() p:showPage("ReadingSettings", self) end },
        { "Ghost-touch shield", api and "Keeps out touches nobody made" or "Not installed",
            api and (api.enabled and string.format("On, %d blocked", blocked) or "Paused") or nil, function() p:showPage("Shield", self) end },
        { "Device", "Storage, battery, USB, restart", Kit.battery(), function() p:showPage("DeviceInfo", self) end },
        { "Help", "Adding books, gestures, tips", nil, function() p:showPage("Help", self) end },
    }
    table.insert(vg, Kit.line(CW))
    for _, r in ipairs(rows) do
        table.insert(vg, row(CW, r[1], r[2], r[3], r[4], S(110)))
        table.insert(vg, Kit.line(CW))
    end
    return vg
end

More.More = MorePage

-- Activity (reading stats) -------------------------------------------------------------------------------
local Activity = Page:extend{ name = "hush_activity" }

function Activity:init()
    Kit.dropStats()
    self.stats = Kit.readingStats()
    Page.init(self)
end

function Activity:build()
    -- As tall a chart and as many books as the page has room for.
    local page, h
    for _, try in ipairs({ { 150, 3 }, { 120, 3 }, { 100, 3 }, { 90, 2 }, { 80, 1 }, { 60, 0 } }) do
        page, h = self:layout(try[1], try[2])
        if h <= self.full_h then break end
    end
    return page
end

function Activity:layout(chart, books)
    local CW = self.content_w
    local st = self.stats
    local inner = CW - 2 * S(24) - 2 * S(3)
    local vg = VerticalGroup:new{ align = "left" }
    table.insert(vg, Kit.header("Reading stats", CW, {
        { text = "\u{2039} Back", callback = function() self:back() end },
    }, self))
    table.insert(vg, Kit.vspace(20))

    local col_w = math.floor(inner / 3)
    local function col(label, value, note)
        return CenterContainer:new{ dimen = Geom:new{ w = col_w, h = S(112) }, VerticalGroup:new{
            align = "center",
            Kit.text{ text = label, size = 15, gray = true },
            Kit.vspace(6),
            Kit.text{ text = value, kind = "bold", size = 24, max_width = col_w - S(10) },
            Kit.vspace(4),
            Kit.text{ text = note or " ", size = 14, gray = true, max_width = col_w - S(10) },
        } }
    end
    table.insert(vg, Kit.card(HorizontalGroup:new{
        align = "center",
        col("Today", Kit.shortDuration(st.today), string.format("%d page%s", st.today_pages, st.today_pages == 1 and "" or "s")),
        col("Last 7 days", Kit.shortDuration(st.week)),
        col("Streak", st.streak == 1 and "1 day" or string.format("%d days", st.streak), "in a row"),
    }, { width = CW, padding = S(24) }))
    table.insert(vg, Kit.vspace(20))

    -- Bar chart of the last 7 days
    local chart_h = S(chart)
    local maxs = 60
    for _, d in ipairs(st.days) do maxs = math.max(maxs, d.secs) end
    local bar_gap = S(24)
    local bar_w = math.floor((inner - bar_gap * 6) / 7)
    local bars = HorizontalGroup:new{ align = "bottom" }
    for i, d in ipairs(st.days) do
        local h = d.secs > 0 and math.max(S(6), math.floor(chart_h * d.secs / maxs)) or S(3)
        local label = d.secs >= 60 and Kit.duration(d.secs):gsub(" min", "m"):gsub(" h", "h") or " "
        table.insert(bars, VerticalGroup:new{
            align = "center",
            Kit.text{ text = label, size = 12, gray = true, max_width = bar_w + bar_gap - S(4) },
            Kit.vspace(4),
            Kit.block(bar_w, h, d.secs > 0 and Kit.BLACK or Kit.LINE),
            Kit.vspace(8),
            Kit.text{ text = i == 7 and "Today" or d.label, size = 14, kind = i == 7 and "bold" or "sans" },
        })
        if i < 7 then table.insert(bars, Kit.hspace(24)) end
    end
    local goal = (Kit.settings().daily_goal or 0) * 60
    local goal_text = " "
    if goal > 0 then
        local met = 0
        for _, d in ipairs(st.days) do if d.secs >= goal then met = met + 1 end end
        goal_text = string.format("Goal of %d min met on %d of 7 days", goal / 60, met)
    end
    table.insert(vg, Kit.card(VerticalGroup:new{
        align = "left",
        spread(inner, Kit.text{ text = "Last 7 days", kind = "bold", size = 18 }, Kit.text{ text = goal_text, size = 15, gray = true }),
        Kit.vspace(14),
        CenterContainer:new{ dimen = Geom:new{ w = inner, h = bars:getSize().h }, bars },
    }, { width = CW, padding = S(24) }))
    table.insert(vg, Kit.vspace(20))

    local finished = 0
    for _, b in ipairs(Kit.allBooks()) do if b.status == "complete" then finished = finished + 1 end end
    local lines = VerticalGroup:new{ align = "left",
        Kit.text{ text = "All time", kind = "bold", size = 18 },
        Kit.vspace(8),
        Kit.text{ text = string.format("%s read  \u{00B7}  %d pages  \u{00B7}  %d book%s opened  \u{00B7}  %d finished",
            Kit.duration(st.total), st.total_pages, st.books, st.books == 1 and "" or "s", finished), size = 16, width = inner },
    }
    if #st.top > 0 and books > 0 then
        table.insert(lines, Kit.vspace(18))
        table.insert(lines, Kit.text{ text = "Most read in the last 30 days", kind = "bold", size = 18 })
        for i, t in ipairs(st.top) do
            if i > books then break end
            table.insert(lines, Kit.vspace(8))
            table.insert(lines, spread(inner, Kit.text{ text = t.title, size = 16, max_width = inner - S(200) },
                Kit.text{ text = Kit.duration(t.secs), size = 16, gray = true }))
        end
    end
    table.insert(vg, Kit.card(lines, { width = CW, padding = S(24) }))
    local buttons = Kit.buttonRow({
        { text = "Calendar", size = 18, enabled = self.plugin.ui.statistics ~= nil and self.plugin.ui.statistics.onShowCalendarView ~= nil,
            callback = function() self.plugin.ui.statistics:onShowCalendarView() end },
        { text = "Done", primary = true, callback = function() self:back() end },
    }, CW, S(20), S(96), self)
    return Kit.pinBottom(vg, self.full_h, buttons, 12), vg:getSize().h + S(12) + buttons:getSize().h
end

More.Activity = Activity

-- Reading settings -------------------------------------------------------------------------------------
local ReadingSettings = Page:extend{ name = "hush_reading_settings", part = "pages" }

local TAP_LAYOUTS = {
    { id = "thirds", text = "Left back \u{00B7} right forward" },
    { id = "lefty", text = "Left forward \u{00B7} right back" },
    { id = "forward", text = "Mostly forward (left edge goes back)" },
}
More.TAP_LAYOUTS = TAP_LAYOUTS

local SLEEP = { { id = 300, text = "5 minutes" }, { id = 600, text = "10 minutes" }, { id = 900, text = "15 minutes" },
    { id = 1800, text = "30 minutes" }, { id = 3600, text = "1 hour" } }

local SLEEP_SCREEN = { { id = "cover", text = "Book cover" }, { id = "bookstatus", text = "Book cover and details (while reading)" },
    { id = "readingprogress", text = "Reading progress" } }

local GOALS = { { id = 0, text = "Off" }, { id = 10, text = "10 minutes" }, { id = 15, text = "15 minutes" },
    { id = 20, text = "20 minutes" }, { id = 30, text = "30 minutes" }, { id = 45, text = "45 minutes" },
    { id = 60, text = "1 hour" }, { id = 90, text = "1.5 hours" } }

local START_WITH = { { id = "filemanager", text = "Show Home" }, { id = "last", text = "Open the last book" } }

local function labelFor(list, id, fallback)
    for _, o in ipairs(list) do if o.id == id then return o.text end end
    return fallback or tostring(id)
end

function ReadingSettings:items()
    local s = Kit.settings()
    local p = self.plugin
    local sleep = G_reader_settings:readSetting("auto_suspend_timeout_seconds") or 900
    local pages = {
        { "Performance mode", s.performance, function() p:setPerformance(not s.performance, self) end,
            sub = s.performance and "Faster. Faint marks of earlier pages may stay." or "The screen is cleaned every time it changes." },
        { "Page turn taps", labelFor(TAP_LAYOUTS, s.tap_layout), function()
            Screens.choose{ title = "Page turn taps", info = "The middle of the page always opens the menu.",
                options = TAP_LAYOUTS, current = s.tap_layout, on_pick = function(id) s.tap_layout = id; self:refresh() end }
        end },
        { "Bookmark corner", s.corner_bookmark and "Tap top-right corner" or "Off", function()
            Screens.choose{ title = "Bookmark corner", info = "Tap the top-right corner of the text to bookmark the page, like a dog-ear.",
                options = { { id = true, text = "On" }, { id = false, text = "Off" } }, current = s.corner_bookmark,
                on_pick = function(id) s.corner_bookmark = id; self:refresh() end }
        end },
        { "Page info", ({ full = "Time, chapter, pages", minimal = "Page number only", off = "Hidden" })[s.strips or "full"], function()
            Screens.choose{ title = "Page info", info = "What the top and bottom edges of the page show while reading. Menu \u{2192} More \u{2192} Page info switches it off and on again.",
                options = { { id = "full", text = "Time, chapter and pages" }, { id = "minimal", text = "Page number only" }, { id = "off", text = "Hidden" } },
                current = s.strips or "full", on_pick = function(id)
                    s.strips = id
                    if id ~= "off" then s.strips_on = id end
                    self:refresh()
                end }
        end },
        { "Bottom-left corner shows", s.strip_left == "pages" and "Pages left in chapter" or "Time left in chapter", function()
            Screens.choose{ title = "Bottom-left corner shows", info = "Time left is worked out from your own reading speed.",
                options = { { id = "time", text = "Time left in chapter" }, { id = "pages", text = "Pages left in chapter" } },
                current = s.strip_left, on_pick = function(id) s.strip_left = id; self:refresh(); p:schedulePaint() end }
        end },
        { "Simple word answers", s.simple_words ~= false, function() s.simple_words = s.simple_words == false; self:refresh() end,
            sub = "A held word gets a short meaning." },
        { "Footnotes", G_reader_settings:isTrue("footnote_link_in_popup") and "Show in a pop-up" or "Jump to the note", function()
            G_reader_settings:flipNilOrFalse("footnote_link_in_popup")
            self:refresh()
        end },
    }
    local general = {
        { "Welcome back and Finished cards", s.book_cards == false and "Off" or "On", function()
            Screens.choose{ title = "Book cards", info = "\u{201C}Welcome back\u{201D} reminds you where you were when you open a book after a week or more. \u{201C}Finished\u{201D} appears at the end of a book, with a rating and the next book in the series.",
                options = { { id = true, text = "On" }, { id = false, text = "Off (KOReader's end-of-book menu)" } },
                current = s.book_cards ~= false, on_pick = function(id) s.book_cards = id; self:refresh() end }
        end },
        { "Sleep after", labelFor(SLEEP, sleep, Kit.duration(sleep)), function()
            Screens.choose{ title = "Go to sleep after", info = "When nothing is touched for this long.", options = SLEEP, current = sleep,
                on_pick = function(id) p:setSleepTimeout(id); self:refresh() end }
        end },
        { "Sleep screen", labelFor(SLEEP_SCREEN, G_reader_settings:readSetting("screensaver_type"), "Book cover"), function()
            Screens.choose{ title = "Sleep screen", options = SLEEP_SCREEN, current = G_reader_settings:readSetting("screensaver_type"),
                on_pick = function(id) G_reader_settings:saveSetting("screensaver_type", id); self:refresh() end }
        end },
        { "Clock", G_reader_settings:isTrue("twelve_hour_clock") and "12-hour" or "24-hour", function()
            G_reader_settings:flipNilOrFalse("twelve_hour_clock")
            self:refresh()
            p:schedulePaint()
        end },
        { "At the end of a book", s.auto_finish == false and "Ask what to do" or "Mark it as finished", function()
            s.auto_finish = s.auto_finish == false
            G_reader_settings:saveSetting("end_document_auto_mark", s.auto_finish) -- (for KOReader's own menu)
            self:refresh()
        end },
        { "Daily reading goal", s.daily_goal > 0 and string.format("%d minutes", s.daily_goal) or "Off", function()
            Screens.choose{ title = "Daily reading goal", info = "Shown on Home. Reaching it every day builds your streak.",
                options = GOALS, current = s.daily_goal, columns = 2,
                on_pick = function(id) s.daily_goal = id; self:refresh() end }
        end },
        { "When the Kindle starts", G_reader_settings:readSetting("start_with") == "last" and "Open the last book" or "Show Home", function()
            Screens.choose{ title = "When the Kindle starts", options = START_WITH,
                current = G_reader_settings:readSetting("start_with") == "last" and "last" or "filemanager",
                on_pick = function(id) G_reader_settings:saveSetting("start_with", id); self:refresh() end }
        end },
        require("hushusb").settingsRow(function() self:refresh() end),
    }
    return self.part == "general" and general or pages
end

function ReadingSettings:build()
    local CW = self.content_w
    local vg = VerticalGroup:new{ align = "left" }
    table.insert(vg, Kit.header("Reading settings", CW, {
        { text = "\u{2039} Back", callback = function() self:back() end },
    }, self))
    table.insert(vg, Kit.vspace(6))
    table.insert(vg, Screens.textTabs({ { "pages", "Pages" }, { "general", "Kindle & books" } }, self.part, CW, function(id)
        self.part = id
        self:refresh()
    end))
    table.insert(vg, Kit.line(CW))
    local note = self.part == "general" and Kit.vspace(0)
        or Kit.text{ text = "Font, size, spacing, margins: open a book, tap the middle, then Aa.", size = 15, gray = true, width = CW }
    local items = self:items()
    local avail = self.full_h - vg:getSize().h - S(14) - note:getSize().h
    local row_h = math.min(S(120), math.floor(avail / #items) - S(2))
    for _, it in ipairs(items) do
        table.insert(vg, type(it[2]) == "boolean" and Screens.switchRow(CW, it[1], it.sub, it[2], it[3], row_h)
            or row(CW, it[1], nil, it[2], it[3], row_h))
        table.insert(vg, Kit.line(CW))
    end
    table.insert(vg, Kit.vspace(14))
    table.insert(vg, note)
    vg._size = nil
    return vg
end

More.ReadingSettings = ReadingSettings

-- Shield -------------------------------------------------------------------------------------------------
local Shield = Page:extend{ name = "hush_shield" }

local SENSITIVITY = { { id = "light", text = "Light" }, { id = "normal", text = "Normal" }, { id = "firm", text = "Firm" } }

function Shield:build()
    local CW = self.content_w
    local inner = CW - 2 * S(28) - 2 * S(3)
    local vg = VerticalGroup:new{ align = "left" }
    table.insert(vg, Kit.header("Ghost-touch shield", CW, {
        { text = "\u{2039} Back", callback = function() self:back() end },
    }, self))
    table.insert(vg, Kit.vspace(18))
    local api = Kit.touchApi()
    if not api or api.version ~= 3 then
        table.insert(vg, Kit.text{ text = "The ghost-touch shield is not installed.", size = 19, width = CW })
        return vg
    end
    local s = api.stats
    local card = VerticalGroup:new{ align = "left",
        Kit.text{ text = api.enabled and string.format("%d ghost touches blocked", blockedCount(api)) or "Paused until the next restart",
            kind = "bold", size = 22, max_width = inner },
        Kit.vspace(4),
        Kit.text{ text = string.format("%d real touches let through since KOReader started", s.passed or 0), size = 16, gray = true, max_width = inner },
        Kit.vspace(16),
    }
    local function fact(label, n)
        table.insert(card, spread(inner, Kit.text{ text = label, size = 17 }, Kit.text{ text = tostring(n), size = 17, kind = "bold" }))
        table.insert(card, Kit.vspace(8))
    end
    fact("In the dead zones above and below the page", s.band or 0)
    fact("Too weak to be a finger", s.weak or 0)
    fact("Too short, sliding, stuck or a second finger", (s.short or 0) + (s.slide or 0) + (s.stuck or 0) + (s.multi or 0))
    fact("Touch panel resets", s.resets or 0)
    table.insert(vg, Kit.card(card, { width = CW }))
    table.insert(vg, Kit.vspace(22))
    table.insert(vg, Kit.text{ text = "How firm a touch has to be", kind = "bold", size = 19 })
    table.insert(vg, Kit.vspace(12))
    local items = {}
    for _, o in ipairs(SENSITIVITY) do
        local on = api.sensitivity == o.id
        table.insert(items, { text = (on and "\u{2713}  " or "") .. o.text, thick = on, bold = on, size = 19, callback = function()
            api.setSensitivity(o.id)
            self:refresh()
        end })
    end
    table.insert(vg, Kit.buttonRow(items, CW, S(14), S(96), self))
    table.insert(vg, Kit.vspace(12))
    table.insert(vg, Kit.text{ text = "Pages turn by themselves? Choose Firm. Taps are missed? Choose Light.", size = 16, gray = true, width = CW })
    local buttons = VerticalGroup:new{ align = "left",
        Kit.buttonRow({
            { text = "Reset the touch panel", size = 18, enabled = api.canReset(), callback = function()
                api.clearSpots()
                api.panelReset("by hand", true)
                UIManager:show(Notification:new{ text = "Touch panel reset" })
                UIManager:scheduleIn(1, function() if not self._closed then self:refresh() end end)
            end },
            { text = "Automatic reset: " .. (api.autoReset() and "On" or "Off"), size = 18, bold = false, callback = function()
                api.setAutoReset(not api.autoReset())
                self:refresh()
            end },
        }, CW, S(20), S(96), self),
        Kit.vspace(16),
        Kit.button{ text = api.enabled and "Turn the shield off until restart" or "Turn the shield on again", size = 18, bold = false, width = CW, show_parent = self,
            callback = function()
                if not api.enabled then api.enabled = true; self:refresh(); return end
                Screens.confirm{
                    title = "Turn the shield off?",
                    text = "Ghost touches will reach the screen again until the Kindle or KOReader restarts.",
                    ok_text = "Turn shield off until restart",
                    on_ok = function() api.enabled = false; self:refresh() end,
                }
            end },
    }
    return Kit.pinBottom(vg, self.full_h, buttons, 16)
end

More.Shield = Shield

-- Device -------------------------------------------------------------------------------------------------
local DeviceInfo = Page:extend{ name = "hush_device" }

function DeviceInfo:build()
    local CW = self.content_w
    local inner = CW - 2 * S(28) - 2 * S(3)
    local p = self.plugin
    local vg = VerticalGroup:new{ align = "left" }
    table.insert(vg, Kit.header("Device", CW, {
        { text = "\u{2039} Back", callback = function() self:back() end },
    }, self))
    table.insert(vg, Kit.vspace(22))
    local facts = {}
    local function add(k, v) table.insert(facts, spread(inner, Kit.text{ text = k, size = 17, gray = true }, Kit.text{ text = v or "?", size = 17, kind = "bold", max_width = inner - S(260) })) end
    add("Model", (Device.model or "Kindle"):gsub("Kindle", "Kindle "):gsub("%s+", " "))
    local okv, Version = pcall(require, "version")
    add("KOReader", okv and Version:getShortVersion() or "?")
    local du = require("util").diskUsage(Kit.homeDir())
    if du and du.available and du.total then
        add("Storage", string.format("%.1f GB free of %.1f GB", du.available / 1024 ^ 3, du.total / 1024 ^ 3))
    end
    add("Battery", Kit.battery())
    add("Wi-Fi", wifiState())
    add("Books", tostring(#Kit.bookPaths()))
    local list = VerticalGroup:new{ align = "left" }
    for i, f in ipairs(facts) do
        table.insert(list, f)
        if i < #facts then table.insert(list, Kit.vspace(14)) end
    end
    table.insert(vg, Kit.card(list, { width = CW }))
    local buttons = VerticalGroup:new{ align = "left",
        Kit.buttonRow({
            { text = "Connect to computer", callback = function() require("hushusb").connectFromMenu(p.ui) end },
            { text = "Restart KOReader", callback = function()
                Screens.confirm{ title = "Restart KOReader now?", text = "You come back to where you were.",
                    ok_text = "Restart KOReader", on_ok = function() UIManager:restartKOReader() end }
            end },
        }, CW, S(20), S(100), self),
        Kit.vspace(18),
        Kit.buttonRow({
            { text = "KOReader files", bold = false, callback = function() p:showFileBrowser(self) end },
            { text = "KOReader menu", bold = false, callback = function() p:showKOReaderMenu(self) end },
        }, CW, S(20), S(100), self),
        Kit.vspace(18),
        Kit.button{ text = "Exit to Kindle home", bold = false, width = CW, show_parent = self, callback = function()
            Screens.confirm{
                title = "Exit to Kindle home?",
                text = "The Kindle's own screen has no ghost-touch shield. To come back, hold the power button for 15 seconds, let go, and wait two minutes.",
                ok_text = "Exit to Kindle home",
                on_ok = function() UIManager:quit() end }
        end },
    }
    return Kit.pinBottom(vg, self.full_h, buttons, 16)
end

More.DeviceInfo = DeviceInfo

-- Help ---------------------------------------------------------------------------------------------------
local Help = Page:extend{ name = "hush_help", part = 1 }

local HELP = {
    { "Adding books", [[With a cable: plug the Kindle into a computer and tap Connect. Copy books into the "documents" folder, then eject the Kindle on the computer. Hush opens again by itself.

Over Wi-Fi: Discover → Send books over Wi-Fi. Open the address it shows on a phone or computer on the same Wi-Fi and pick books.

Free books: Discover → Project Gutenberg or Standard Ebooks.

EPUB works best. Kindle files bought from Amazon (AZW, KFX) are locked and can't be opened; convert other MOBI/AZW3 files to EPUB with Calibre first.]] },
    { "Reading", [[Tap the right side of the page to go forward, the left side to go back (you can swap them in Reading settings). Swipes turn pages too.

Tap the middle of the page for the menu: contents, text settings (Aa), light, navigation, notes and more.

Hold a word to look it up in the dictionary. Hold and drag to highlight; you can add a note to a highlight.

Tap the top-right corner of the text to bookmark a page.

Faint marks of earlier pages? Turn Performance mode off (on Home, or tap the middle of a page): the screen is then cleaned every time. Turned on, pages and menus come faster.]] },
    { "Ghost touches", [[The top of this Kindle's touch panel is worn out: it can't feel a finger there, and it makes touches up by itself. The bottom edge is weak too.

So the strips above and below the page only show the clock, chapter and progress, and nothing there can be tapped.

On the page, touches that are too weak, too short or frozen in place are ignored. If the panel gets stuck, it is switched off and on again by itself, which takes a quarter of a second.

If pages still turn by themselves: More → Ghost-touch shield → Firm.]] },
}

function Help:build()
    local CW = self.content_w
    local vg = VerticalGroup:new{ align = "left" }
    table.insert(vg, Kit.header("Help", CW, {
        { text = "\u{2039} Back", callback = function() self:back() end },
    }, self))
    table.insert(vg, Kit.vspace(16))
    local chips = {}
    for i, h in ipairs(HELP) do
        table.insert(chips, { text = h[1], thick = i == self.part, bold = i == self.part, size = 17,
            callback = function() self.part = i; self:refresh() end })
    end
    table.insert(vg, Kit.buttonRow(chips, CW, S(14), S(80), self))
    table.insert(vg, Kit.vspace(24))
    table.insert(vg, Kit.text{ text = HELP[self.part][2], size = 19, width = CW })
    return vg
end

More.Help = Help

return More
