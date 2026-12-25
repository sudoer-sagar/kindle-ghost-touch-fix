--[[
Hush reading overlays (cards over the page; tapping outside a card closes it):
  ReaderMenu  tap the middle of the page: Home, search, progress, time left, and the tools below
  NavPanel    Kobo's "Navigation": chapter jumps, +-10 pages, tap-to-jump bar, back to where you were
  NotesPanel  bookmarks, highlights and notes; tap one to go there
  TextPanel   "Aa": font, size, spacing, margins, boldness, alignment, book's own fonts, presets
  FontPicker  every reading font, each shown in its own face
  LightPanel  front light and dark mode
  Finished    at the end of a book: what you read, a rating, the next book in the series
  WelcomeBack opening a book after a week or more: where you are and the last thing you highlighted
  Tips        the first time a book is opened: what each part of the page does
]]

local CenterContainer = require("ui/widget/container/centercontainer")
local Device = require("device")
local Event = require("ui/event")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local Notification = require("ui/widget/notification")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local logger = require("logger")
local time = require("ui/time")
local util = require("util")

local Kit = require("hushkit")
local Screens = require("hushscreens")
local S = Kit.S
local spread = Kit.spread
local Panel = Screens.Panel
local Tappable = Screens.Tappable

local Overlays = { Panel = Panel }

-- Shared reading facts ------------------------------------------------------------------------------
--- page, total pages, chapter title, pages left in chapter
function Overlays.pageInfo(ui)
    local doc = ui.document
    local page = ui.paging and ui.paging.current_page or doc:getCurrentPage()
    local total = doc:getPageCount()
    local chapter, left
    if ui.toc then
        pcall(function()
            chapter = ui.toc:getTocTitleByPage(page)
            left = ui.toc:getChapterPagesLeft(page)
        end)
    end
    if chapter == "" then chapter = nil end
    return page, total, chapter, left
end

--- Seconds to read `pages` pages at this reader's measured speed, or nil when unknown.
function Overlays.timeFor(ui, pages)
    local st = ui.statistics
    local avg = st and st.avg_time
    -- (not > 0: it is "not a number" before the first page has been counted)
    if not pages or not avg or not (avg > 0) or (st.settings and st.settings.is_enabled == false) then return nil end
    return pages * avg
end

function Overlays.timeLeftText(ui, pages, where)
    local secs = Overlays.timeFor(ui, pages)
    if not secs then return nil end
    if secs < 60 then return "Less than a minute left in " .. where end
    return Kit.duration(secs) .. " left in " .. where
end

--- What is left of the chapter, in time or in pages, as the reader has chosen for the bottom line.
function Overlays.chapterLeft(ui, left)
    if not left then return nil end
    local text = Kit.settings().strip_left ~= "pages" and Overlays.timeLeftText(ui, left + 1, "chapter")
    return text or (left > 0 and string.format("%d page%s left in chapter", left, left == 1 and "" or "s") or "Last page in chapter")
end

--- Whether there is a table of contents to show.
function Overlays.hasContents(ui)
    local ok, n = pcall(function() ui.toc:fillToc(); return #ui.toc.toc end)
    return not ok or n > 0
end

local function isBookmarked(ui)
    local ok, v = pcall(function() return ui.bookmark:isPageBookmarked() end)
    return ok and v
end

-- Reading menu ------------------------------------------------------------------------------------------
local ReaderMenu = Panel:extend{ name = "hush_reader_menu" }

function ReaderMenu:go(fn)
    return function()
        self:close()
        UIManager:nextTick(fn)
    end
end

--- Saves highlights and notes as a Markdown file in koreader/clipboard (KOReader's exporter).
--- scope "book": the open book; "all": every book in the library that has notes.
function Overlays.exportNotes(ui, scope)
    local ex = ui and ui.exporter
    if not ex or not ex.targets then
        UIManager:show(Notification:new{ text = "Saving notes isn't available" })
        return
    end
    -- KOReader exports only through formats switched on in its menu, and none is on by default:
    -- without this, its export does nothing at all.
    local md = ex.targets.markdown
    if md and not md:isEnabled() then
        md.settings.enabled = true
        pcall(md.saveSettings, md)
    end
    if scope == "all" then
        pcall(ui.saveSettings, ui) -- so that the newest notes of the open book are in its file
        local DocSettings = require("docsettings")
        local files = {}
        for _, path in ipairs(Kit.bookPaths()) do
            if DocSettings:hasSidecarFile(path) then files[path] = true end
        end
        ex:exportFilesNotes(files)
        return
    end
    local has = false
    pcall(function() has = ui.annotation:hasAnnotations() end)
    if not has then
        UIManager:show(Notification:new{ text = "No highlights or notes in this book yet" })
        return
    end
    ex:onExportCurrentNotes()
end

function ReaderMenu:more()
    local ui, p = self.ui, self.plugin
    local finished = false
    pcall(function() finished = ui.doc_settings:readSetting("summary").status == "complete" end)
    Screens.choose{
        title = "More",
        cancel_text = "Close",
        current = { dark = G_reader_settings:isTrue("night_mode"),
            info = (Kit.settings().strips or "full") ~= "off" },
        options = {
            { id = "bookmark", text = isBookmarked(ui) and "Remove the bookmark" or "Bookmark this page" },
            { id = "dark", text = "Dark mode" },
            { id = "info", text = (Kit.settings().strips or "full") ~= "off" and "Page info (time, chapter, pages)" or "Page info (hidden)" },
            { id = "goto", text = "Go to page\u{2026}" },
            { id = "lookup", text = "Look up a word\u{2026}" },
            { id = "finished", text = finished and "Mark as not finished" or "Mark as finished" },
            { id = "export", text = "Save my notes\u{2026}", enabled = ui.exporter ~= nil },
            { id = "refresh", text = "Clean the screen now" },
            { id = "koreader", text = "KOReader menu (all settings)" },
        },
        on_pick = function(id)
            if id == "bookmark" then p:toggleBookmark()
            elseif id == "dark" then UIManager:broadcastEvent(Event:new("ToggleNightMode"))
            elseif id == "info" then
                local st = Kit.settings()
                st.strips = (st.strips or "full") == "off" and (st.strips_on or "full") or "off"
                p:paintStrips()
            elseif id == "goto" then ui:handleEvent(Event:new("ShowGotoDialog"))
            elseif id == "lookup" then p:lookupWord()
            elseif id == "finished" then
                pcall(function() ui.status:markBook(false) end)
                Kit.refresh(ui.document.file)
                UIManager:show(Notification:new{ text = finished and "Marked as not finished" or "Marked as finished" })
            elseif id == "export" then
                Screens.choose{
                    title = "Save my notes",
                    info = "Highlights and the notes on them are saved as a Markdown file in the koreader/clipboard folder. Find it over the cable, or on the Send books over Wi-Fi page.",
                    options = { { id = "book", text = "From this book" }, { id = "all", text = "From all books" } },
                    on_pick = function(scope) Overlays.exportNotes(ui, scope) end,
                }
            elseif id == "refresh" then UIManager:setDirty(nil, "full")
            elseif id == "koreader" then ui:handleEvent(Event:new("ShowMenu"))
            end
        end,
    }
end

function ReaderMenu:build()
    local ui, p = self.ui, self.plugin
    local W = self.inner_w
    local props = ui.doc_props or {}
    local title = props.display_title or props.title or ""
    if Kit.isBroken(title) then title = Kit.book(ui.document.file).title end
    local page, total, chapter, left = Overlays.pageInfo(ui)

    local bw = S(160)
    local mid_w = W - 2 * bw - 2 * S(20)
    local top = HorizontalGroup:new{
        align = "center",
        Kit.button{ text = "\u{2039}  Home", width = bw, height = S(88), size = 17, show_parent = self,
            callback = self:go(function() ui:handleEvent(Event:new("Home")) end) },
        Kit.hspace(20),
        CenterContainer:new{ dimen = Geom:new{ w = mid_w, h = S(88) }, VerticalGroup:new{
            align = "center",
            Kit.text{ text = title, kind = "serifbold", size = 19, max_width = mid_w },
            Kit.vspace(4),
            Kit.text{ text = props.authors or "", size = 15, gray = true, max_width = mid_w },
        } },
        Kit.hspace(20),
        Kit.button{ text = "Search", width = bw, height = S(88), size = 17, show_parent = self,
            callback = self:go(function()
                pcall(function() ui.link:addCurrentLocationToStack() end)
                ui:handleEvent(Event:new("ShowFulltextSearchInput"))
            end) },
    }

    -- The strip below usually shows page and time left in the chapter, so this card adds what it doesn't:
    -- the chapter, time left in the whole book, and one tap into Navigate.
    local pct = total > 0 and page / total or 0
    local caption = string.format("Page %d of %d", page, total)
    local book_secs = Overlays.timeFor(ui, total - page + 1)
    if book_secs then
        caption = caption .. "  \u{00B7}  " .. (book_secs < 60 and "less than a minute" or Kit.duration(book_secs)) .. " left in book"
    else
        caption = caption .. string.format("  \u{00B7}  %d%%", math.floor(pct * 100 + 0.5))
    end
    local nav_label = Kit.text{ text = "Navigate  \u{203A}", kind = "bold", size = 16 }
    local next_line = VerticalGroup:new{ align = "left" }
    -- (With the page information hidden, or just the page number, there is no strip that says it.)
    local chapter_left = (Kit.settings().strips or "full") ~= "full" and chapter and Overlays.chapterLeft(ui, left)
    local next_name, next_time = require("hushpages").nextLine(ui, page)
    if next_name then -- the title gives way, never the time
        local time_w = Kit.text{ text = next_time, size = 15, gray = true }
        next_line[1] = Kit.vspace(6)
        next_line[2] = HorizontalGroup:new{
            Kit.text{ text = next_name, size = 15, gray = true, max_width = W - time_w:getSize().w }, time_w }
    end
    if chapter_left then
        table.insert(next_line, 1, Kit.vspace(6))
        table.insert(next_line, 2, Kit.text{ text = chapter_left, size = 15, gray = true, max_width = W })
    end
    local progress = Tappable:new{
        VerticalGroup:new{
            align = "left",
            spread(W, Kit.text{ text = chapter or title, kind = "bold", size = 19, max_width = W - nav_label:getSize().w - S(24) }, nav_label),
            Kit.vspace(14),
            Kit.progress(W, pct, S(14)),
            Kit.vspace(12),
            Kit.text{ text = caption, size = 15, gray = true, max_width = W },
            next_line,
        },
        callback = function() self:close(); p:showNavPanel() end, -- (in one refresh)
    }
    local fast = Kit.settings().performance
    local bottom = VerticalGroup:new{
        align = "left",
        progress,
        Kit.vspace(16),
        Kit.line(W),
        Screens.switchRow(W, "Performance mode", fast and "Faster. Faint marks of earlier pages may stay." or "The screen is cleaned every time it changes.", fast,
            function() p:setPerformance(not fast, self) end, S(124)),
        Kit.line(W),
        Kit.vspace(22),
        Kit.buttonRow({
            { text = "Contents", size = 18, enabled = Overlays.hasContents(ui), callback = self:go(function() ui:handleEvent(Event:new("ShowToc")) end) },
            { text = "Notes", size = 18, callback = self:go(function() p:showNotesPanel() end) },
            { text = "Aa", size = 24, callback = self:go(function() p:showTextPanel() end) },
            { text = "Light", size = 18, callback = self:go(function() p:showLight() end) },
            { text = "More", size = 18, callback = function() self:close(); UIManager:nextTick(function() self:more() end) end },
        }, W, S(14), S(96), self),
    }
    -- After a jump (contents, a note, a search result, a link): the way back, while it is still fresh.
    local stack = ui.link and ui.link.location_stack
    if stack and #stack > 0 and (p._since_jump or 1000) <= 15 then
        table.insert(bottom, 1, Kit.button{ text = "\u{21A9}  Back to where you were", width = W, height = S(84), size = 18,
            show_parent = self, callback = self:go(function() ui.link:onGoBackLink() end) })
        table.insert(bottom, 2, Kit.vspace(22))
    end
    return top, bottom
end

Overlays.ReaderMenu = ReaderMenu

-- Navigation -----------------------------------------------------------------------------------------------
local NavPanel = Panel:extend{ name = "hush_nav_panel" }

function NavPanel:init()
    local ui = self.ui
    self.start_page = Overlays.pageInfo(ui)
    self.start_xp = ui.rolling and ui.document:getXPointer() or nil
    pcall(function() require("hushpages").recall(self) end) -- after a jump from "See pages"
    Panel.init(self)
end

--- Forgets the places to go back to above the nth. (KOReader adds one for every chapter on the way: from here,
--- one way back, to where the reader was before opening this panel, is enough.)
function NavPanel:trimStack(n)
    local stack = self.ui.link and self.ui.link.location_stack
    if not stack or not n then return end
    while #stack > n do table.remove(stack) end
    if self.plugin then self.plugin._jumps = #stack end
end

function NavPanel:jump(fn)
    if not self.moved then
        pcall(function() self.ui.link:addCurrentLocationToStack() end)
        self.moved = true
        self.depth = self.ui.link and self.ui.link.location_stack and #self.ui.link.location_stack
    end
    UIManager:nextTick(function()
        fn()
        self:trimStack(self.depth)
        UIManager:nextTick(function() if not self._closed then self:update() end end)
    end)
end

--- Moves n whole pages, never past the end. (In a PDF, KOReader's relative move means screens, and going past
-- the last page would count as finishing the book.)
function NavPanel:skip(n)
    local page, total = Overlays.pageInfo(self.ui)
    self.ui:handleEvent(Event:new("GotoPage", math.max(1, math.min(total, page + n))))
end

function NavPanel:returnBack()
    local ui = self.ui
    self.moved = false
    UIManager:nextTick(function()
        if self.start_xp and ui.rolling then
            ui.rolling:onGotoXPointer(self.start_xp)
        else
            ui:handleEvent(Event:new("GotoPage", self.start_page))
        end
        self:trimStack(self.depth and self.depth - 1) -- back where we were: nothing to go back to
        self.depth = nil
        UIManager:nextTick(function() if not self._closed then self:update() end end)
    end)
end

--- Back from a jump that was made before this panel was opened (contents, a link, a search result).
function NavPanel:undoJump()
    UIManager:nextTick(function()
        self.ui.link:onGoBackLink()
        UIManager:nextTick(function() if not self._closed then self:update() end end)
    end)
end

function NavPanel:build()
    local ui = self.ui
    local W = self.inner_w
    local page, total, chapter = Overlays.pageInfo(ui)
    local pct = total > 0 and page / total or 0
    local bar = Kit.progress(W, pct, S(34))
    local bar_tap
    bar_tap = Tappable:new{
        CenterContainer:new{ dimen = Geom:new{ w = W, h = S(70) }, bar },
        callback = function(ges)
            local x = ges and ges.pos and (ges.pos.x - bar_tap.dimen.x) or 0
            local target = math.max(0, math.min(1, x / W))
            self:jump(function() ui:handleEvent(Event:new("GotoPercent", target * 100)) end)
        end,
    }
    local moved = page ~= self.start_page
    local stack = ui.link and ui.link.location_stack
    local jumped = not moved and stack and #stack > 0 and (self.plugin and self.plugin._since_jump or 1000) <= 15
    local has_toc = false
    pcall(function() ui.toc:fillToc(); has_toc = #ui.toc.toc > 0 end)
    return nil, VerticalGroup:new{
        align = "left",
        Kit.text{ text = chapter or "Navigation", kind = "bold", size = 19, max_width = W },
        Kit.vspace(8),
        spread(W, Kit.text{ text = string.format("Page %d of %d", page, total), size = 17, gray = true },
            Kit.text{ text = string.format("%d%%", math.floor(pct * 100 + 0.5)), size = 17, gray = true }),
        Kit.vspace(6),
        bar_tap,
        Kit.text{ text = "Tap the bar to jump there.", size = 14, gray = true },
        Kit.vspace(20),
        Kit.buttonRow({
            { text = "\u{21E4} Chapter", size = 18, enabled = has_toc, callback = function() self:jump(function() ui:handleEvent(Event:new("GotoPrevChapter")) end) end },
            { text = "\u{2212}10 pages", size = 17, callback = function() self:jump(function() self:skip(-10) end) end },
            { text = "+10 pages", size = 17, callback = function() self:jump(function() self:skip(10) end) end },
            { text = "Chapter \u{21E5}", size = 18, enabled = has_toc, callback = function() self:jump(function() ui:handleEvent(Event:new("GotoNextChapter")) end) end },
        }, W, S(14), S(100), self),
        Kit.vspace(16),
        Kit.buttonRow({
            { text = "See pages", size = 18, callback = function()
                self:close()
                UIManager:nextTick(function() require("hushpages").open(ui, self.plugin) end)
            end },
            { text = "Go to page\u{2026}", size = 18, callback = function()
                self:close()
                UIManager:nextTick(function() ui:handleEvent(Event:new("ShowGotoDialog")) end)
            end },
        }, W, S(14), S(100), self),
        Kit.vspace(16),
        Kit.button{ text = "Turn pages by itself", width = W, height = S(92), size = 18, show_parent = self,
            callback = function() self:close(); UIManager:nextTick(function() self.plugin:handsFree() end) end },
        Kit.vspace(16),
        Kit.buttonRow({
            { text = moved and string.format("Back to page %d", self.start_page) or "\u{21A9} Back", size = 18, enabled = moved or jumped,
                callback = function() if jumped then self:undoJump() else self:returnBack() end end },
            { text = "Done", primary = true, callback = function() self:close() end },
        }, W, S(14), S(100), self),
    }
end

Overlays.NavPanel = NavPanel

-- Notes: bookmarks, highlights, notes ----------------------------------------------------------------------
local NotesPanel = Panel:extend{ name = "hush_notes_panel", page = 1, per_page = 5 }

function NotesPanel:init()
    local list = {}
    pcall(function()
        for _, a in ipairs(self.ui.annotation.annotations or {}) do table.insert(list, a) end
    end)
    self.items = list
    self.pages = math.max(1, math.ceil(#list / self.per_page))
    Panel.init(self)
end

function NotesPanel:pageOf(item)
    local ui = self.ui
    local ok, n = pcall(function()
        if ui.paging then return item.page end
        return ui.document:getPageFromXPointer(item.page)
    end)
    return ok and n or nil
end

function NotesPanel:open(item)
    local ui = self.ui
    self:close()
    UIManager:nextTick(function()
        pcall(function() ui.link:addCurrentLocationToStack() end)
        local ok = pcall(function() ui.bookmark:gotoBookmark(item.page, item.pos0) end)
        if not ok then
            if ui.rolling then ui.rolling:onGotoXPointer(item.page) else ui:handleEvent(Event:new("GotoPage", item.page)) end
        end
    end)
end

function NotesPanel:build()
    local W = self.inner_w
    local vg = VerticalGroup:new{ align = "left" }
    local n = #self.items
    table.insert(vg, spread(W, Kit.text{ text = "Notes", kind = "bold", size = 22 },
        Kit.text{ text = n == 0 and "" or string.format("%d item%s", n, n == 1 and "" or "s"), size = 16, gray = true }))
    table.insert(vg, Kit.vspace(12))
    table.insert(vg, Kit.line(W))
    if n == 0 then
        table.insert(vg, Kit.vspace(30))
        table.insert(vg, Kit.text{ text = "No bookmarks or highlights in this book yet.\n\nTap the top-right corner of the text to bookmark it. Hold a word and drag to highlight; you can then add a note.", size = 17, gray = true, width = W })
        table.insert(vg, Kit.vspace(30))
    end
    local first = (self.page - 1) * self.per_page + 1
    for i = first, math.min(n, first + self.per_page - 1) do
        local item = self.items[i]
        local kind = not item.drawer and "Bookmark" or (item.note and item.note ~= "" and "Note" or "Highlight")
        local pg = self:pageOf(item)
        local head = kind .. (pg and ("  \u{00B7}  page " .. pg) or "")
        if item.drawer and item.chapter then head = head .. "  \u{00B7}  " .. item.chapter end
        local body = item.text and item.text ~= "" and item.text or (item.chapter or "")
        local cell = VerticalGroup:new{ align = "left",
            Kit.text{ text = head, size = 14, gray = true, max_width = W },
            Kit.vspace(6),
            Kit.text{ text = body, kind = "serif", size = 17, width = W, lines = 2 },
        }
        if item.note and item.note ~= "" then
            table.insert(cell, Kit.vspace(4))
            table.insert(cell, Kit.text{ text = "\u{270E}  " .. item.note, size = 15, width = W, lines = 1 })
        end
        table.insert(vg, Tappable:new{
            CenterContainer:new{ dimen = Geom:new{ w = W, h = math.max(S(118), cell:getSize().h + S(24)) }, cell },
            callback = function() self:open(item) end,
        })
        table.insert(vg, Kit.line(W))
    end
    table.insert(vg, Kit.vspace(18))
    local ui = self.ui
    table.insert(vg, Kit.buttonRow({
        { text = "\u{2039}", size = 22, enabled = self.page > 1, callback = function() self.page = self.page - 1; self:update() end },
        { text = "All notes", size = 17, bold = false, callback = function()
            self:close(); UIManager:nextTick(function() ui:handleEvent(Event:new("ShowBookmark")) end)
        end },
        { text = "Done", primary = true, callback = function() self:close() end },
        { text = "\u{203A}", size = 22, enabled = self.page < self.pages, callback = function() self.page = self.page + 1; self:update() end },
    }, W, S(14), S(96), self))
    return nil, vg
end

Overlays.NotesPanel = NotesPanel

-- Fonts -------------------------------------------------------------------------------------------------
-- Curated order: Kindle's own fonts, then the fonts Hush installs, then KOReader's.
local PREFERRED_FONTS = {
    "Bookerly", "Literata", "Caecilia", "Palatino", "Baskerville", "Georgia", "Source Serif 4", "EB Garamond",
    "Merriweather", "Lora", "Charis SIL", "Gentium Book Plus", "Crimson Pro", "Spectral", "PT Serif", "Vollkorn",
    "Alegreya", "Newsreader", "Andada Pro", "Libre Baskerville", "Bitter", "Noto Serif",
    "Amazon Ember", "Helvetica", "Futura", "Atkinson Hyperlegible", "Noto Sans", "OpenDyslexic",
}
local DENY_PATTERNS = {
    "CJK", "Mono", "Symbol", "Emoji", "Arabic", "Hebrew", "Devanagari", "Bengali", "Thai", "Tamil", "Fallback",
    "^ST", "^MY", "^HY", "^MS ", "Code", "Math", "Dingbat", "Wingding", "Braille", "Japan", "Chinese", "Korean",
    " SC$", " TC$", " JP$", " KR$", " HK$", "Kannada", "Telugu", "Gujarati", "Gurmukhi", "Malayalam", "Sinhala",
    "Khmer", "Lao", "Myanmar", "Tibetan", "Ethiopic", "Armenian", "Georgian", "Hangul", "Kai", "Ming", "Song",
    "Hei", "Gothic", "Mincho", "Icons", "Nerd", "Inter UI", "Display",
}

local function denied(name)
    for _, p in ipairs(DENY_PATTERNS) do
        if name:find(p) then return true end
    end
    return false
end

local face_paths
--- crengine family name -> a regular-style font file for drawing its name.
local function facePaths()
    if face_paths then return face_paths end
    face_paths = {}
    local ok, FontList = pcall(require, "fontlist")
    if ok and FontList.fontinfo then
        for path, infos in pairs(FontList.fontinfo) do
            for _, fi in ipairs(infos) do
                if fi.name and not fi.bold and not fi.italic and (fi.index or 0) == 0 then
                    if not face_paths[fi.name] or path:find("Regular") then face_paths[fi.name] = path end
                elseif fi.name and not face_paths[fi.name] then
                    face_paths[fi.name] = path
                end
            end
        end
    end
    return face_paths
end

--- Reading fonts available to this book: curated first, then everything else that looks like a text face.
function Overlays.fontList(ui)
    local available = {}
    pcall(function() available = require("document/credocument"):engineInit().getFontFaces() or {} end)
    local have, list, seen = {}, {}, {}
    for _, f in ipairs(available) do have[f] = true end
    for _, pref in ipairs(PREFERRED_FONTS) do
        if have[pref] then
            table.insert(list, pref)
            seen[pref] = true
        else
            for _, f in ipairs(available) do
                if not seen[f] and f:sub(1, #pref) == pref and not denied(f) then
                    table.insert(list, f)
                    seen[f] = true
                    break
                end
            end
        end
    end
    local rest = {}
    for _, f in ipairs(available) do
        if not seen[f] and not denied(f) then table.insert(rest, f) end
    end
    table.sort(rest)
    for _, f in ipairs(rest) do table.insert(list, f) end
    local cur = ui.font and ui.font.font_face
    if cur and not seen[cur] then
        local found = false
        for _, f in ipairs(list) do if f == cur then found = true end end
        if not found then table.insert(list, 1, cur) end
    end
    return list
end

local FontPicker = Panel:extend{ name = "hush_font_picker", page = 1 }

function FontPicker:init()
    self.fonts = Overlays.fontList(self.ui)
    self.per_page = 12
    self.pages = math.max(1, math.ceil(#self.fonts / self.per_page))
    local cur = self.ui.font and self.ui.font.font_face
    for i, f in ipairs(self.fonts) do
        if f == cur then self.page = math.ceil(i / self.per_page) end
    end
    Panel.init(self)
end

function FontPicker:pick(face)
    UIManager:nextTick(function()
        self.ui:handleEvent(Event:new("SetFont", face))
        UIManager:nextTick(function() if not self._closed then self:update() end end)
    end)
end

function FontPicker:tile(face, w, h, current)
    local path = facePaths()[face]
    local fface = path and Font:getFace(path, 20) or Kit.face("sans", 20)
    local ih = h - 2 * S(4)
    -- Every name sits on the same baseline, whatever its font's own metrics.
    -- (The thick frame marks the current one: a check mark looks different in every font.)
    local label = TextWidget:new{ text = face, face = fface, max_width = w - S(24),
        forced_height = ih, forced_baseline = math.floor(ih * 0.62) }
    return Tappable:new{
        FrameContainer:new{
            width = w, height = h, bordersize = current and S(4) or S(2), radius = S(14),
            padding = 0, margin = 0, background = Kit.WHITE,
            CenterContainer:new{ dimen = Geom:new{ w = w - 2 * S(4), h = ih }, label },
        },
        callback = function() self:pick(face) end,
    }
end

function FontPicker:build()
    local W = self.inner_w
    local cur = self.ui.font and self.ui.font.font_face
    local vg = VerticalGroup:new{ align = "left" }
    table.insert(vg, spread(W, Kit.text{ text = "Font", kind = "bold", size = 22 },
        Kit.text{ text = string.format("%d fonts  \u{00B7}  page %d of %d", #self.fonts, self.page, self.pages), size = 15, gray = true }))
    table.insert(vg, Kit.vspace(16))
    local gap = S(16)
    local tw = math.floor((W - gap) / 2)
    local th = S(86)
    local first = (self.page - 1) * self.per_page + 1
    local last = math.min(#self.fonts, first + self.per_page - 1)
    for i = first, last, 2 do
        local a, b = self.fonts[i], i + 1 <= last and self.fonts[i + 1] or nil
        table.insert(vg, HorizontalGroup:new{
            align = "top",
            self:tile(a, tw, th, a == cur),
            Kit.hspace(16),
            b and self:tile(b, tw, th, b == cur) or Kit.hspace(1),
        })
        table.insert(vg, Kit.vspace(12))
    end
    table.insert(vg, Kit.vspace(8))
    table.insert(vg, Kit.buttonRow({
        { text = "\u{2039}", size = 22, enabled = self.page > 1, callback = function() self.page = self.page - 1; self:update() end },
        { text = self.back_to_text and "Back to Aa" or "Done", primary = true, callback = function()
            self:close()
            if self.back_to_text then UIManager:nextTick(function() self.plugin:showTextPanel() end) end
        end },
        { text = "\u{203A}", size = 22, enabled = self.page < self.pages, callback = function() self.page = self.page + 1; self:update() end },
    }, W, S(14), S(96), self))
    return nil, vg
end

Overlays.FontPicker = FontPicker

-- Aa: text panel --------------------------------------------------------------------------------------------
-- Two short pages anchored to the bottom, so most of the page stays visible while it changes.
-- Choices are segments, not +/- steppers: one tap is one re-layout of the book (the slow part on e-ink).
local TextPanel = Panel:extend{ name = "hush_text_panel", tab = 1 }

local SPACINGS = { { 100, "Tight" }, { 115, "Normal" }, { 130, "Relaxed" }, { 145, "Loose" } }
local MARGIN_SET = { { 15, "Narrow" }, { 30, "Medium" }, { 50, "Wide" } }
local WEIGHT_SET = { { -0.5, "Light" }, { 0, "Regular" }, { 0.5, "Medium" }, { 1, "Bold" } }
local PRESETS = {
    { name = "Comfort", size = 22, spacing = 115, margin = 30, weight = 0.5 },
    { name = "Compact", size = 20, spacing = 100, margin = 15, weight = 0.5 },
    { name = "Large", size = 28, spacing = 130, margin = 30, weight = 1 },
}
local ROW_H, CTRL_W = 80, 640

function TextPanel:conf() return self.ui.document.configurable end

function TextPanel:apply(fn)
    -- Every change re-lays out the book; do it after this tap's highlight is gone.
    UIManager:nextTick(function()
        fn()
        if not self._closed then self:update() end
    end)
end

function TextPanel:setSize(v)
    v = math.max(12, math.min(60, v))
    self:apply(function()
        self:conf().font_size = v
        self.ui:handleEvent(Event:new("SetFontSize", v))
    end)
end
function TextPanel:setSpacing(v)
    self:apply(function()
        self:conf().line_spacing = v
        self.ui:handleEvent(Event:new("SetLineSpace", v))
    end)
end
function TextPanel:setMargin(v)
    self:apply(function()
        self:conf().h_page_margins = { v, v }
        self.ui:handleEvent(Event:new("SetPageHorizMargins", { v, v }))
    end)
end
function TextPanel:setWeight(v)
    self:apply(function()
        self:conf().font_base_weight = v
        self.ui:handleEvent(Event:new("SetFontBaseWeight", v))
    end)
end
-- Darker text: KOReader's font gamma (15 = as designed). Thin book fonts look grey on e-ink; this fixes that.
local CONTRAST_SET = { { 15, "Normal" }, { 25, "Dark" }, { 30, "Darker" }, { 36, "Darkest" } }
TextPanel.CONTRAST_SET = CONTRAST_SET
function TextPanel:setContrast(v)
    self:apply(function()
        -- The same as KOReader's SetFontGamma, without its "Font gamma set to 1.45" message
        self:conf().font_gamma = v
        self.ui.document:setGammaIndex(v)
        self.ui:handleEvent(Event:new("RedrawCurrentView"))
    end)
end
function TextPanel:setBookFonts(on)
    self:apply(function()
        if self.ui.typeset then self.ui.typeset:onToggleEmbeddedFonts(on) end
    end)
end
function TextPanel:setHyphenation(on)
    local ty = self.ui.typography
    if not ty then return end
    self:apply(function()
        ty.hyphenation = on
        self.ui.document:setTextHyphenation(on)
        self.ui:handleEvent(Event:new("UpdatePos"))
    end)
end

-- Style tweaks are switched in one go, then the book is laid out once.
local function tweakOn(st, id)
    local ok, on = pcall(st.isTweakEnabled, st, id)
    return ok and on or false
end
local function setTweaks(st, on_list, off_list)
    for _, id in ipairs(off_list) do
        local ok, on, global = pcall(st.isTweakEnabled, st, id)
        if ok and on then
            if global then st.doc_tweaks[id] = false else st.doc_tweaks[id] = nil end -- (false: off in this book)
        end
    end
    for _, id in ipairs(on_list) do st.doc_tweaks[id] = true end
    st:updateCssText(true)
end

local ALIGN_TWEAKS = { left = "text_align_most_left", justify = "text_align_most_justify" }
function TextPanel:alignment()
    local st = self.ui.styletweak
    if not st then return nil end
    if tweakOn(st, ALIGN_TWEAKS.left) then return "left" end
    if tweakOn(st, ALIGN_TWEAKS.justify) then return "justify" end
    return "book"
end
function TextPanel:setAlignment(mode)
    local st = self.ui.styletweak
    if not st then return end
    self:apply(function()
        local off = {}
        for m, id in pairs(ALIGN_TWEAKS) do if m ~= mode then table.insert(off, id) end end
        setTweaks(st, ALIGN_TWEAKS[mode] and { ALIGN_TWEAKS[mode] } or {}, off)
    end)
end

local PARA = {
    book = { on = {}, off = { "paragraph_indent", "paragraph_no_indent", "paragraph_whitespace_half" } },
    indent = { on = { "paragraph_indent" }, off = { "paragraph_no_indent", "paragraph_whitespace_half" } },
    spaced = { on = { "paragraph_no_indent", "paragraph_whitespace_half" }, off = { "paragraph_indent" } },
}
function TextPanel:paragraphs()
    local st = self.ui.styletweak
    if not st then return nil end
    if tweakOn(st, "paragraph_whitespace_half") then return "spaced" end
    if tweakOn(st, "paragraph_indent") then return "indent" end
    return "book"
end
function TextPanel:setParagraphs(mode)
    local st = self.ui.styletweak
    if not st then return end
    self:apply(function() setTweaks(st, PARA[mode].on, PARA[mode].off) end)
end

function TextPanel:applyPreset(p)
    self:apply(function()
        local c = self:conf()
        c.font_size, c.line_spacing, c.h_page_margins, c.font_base_weight = p.size, p.spacing, { p.margin, p.margin }, p.weight
        self.ui:handleEvent(Event:new("BatchedUpdate")) -- lay the book out once, not four times
        pcall(function()
            self.ui:handleEvent(Event:new("SetFontSize", p.size))
            self.ui:handleEvent(Event:new("SetLineSpace", p.spacing))
            self.ui:handleEvent(Event:new("SetPageHorizMargins", { p.margin, p.margin }))
            self.ui:handleEvent(Event:new("SetFontBaseWeight", p.weight))
        end)
        self.ui:handleEvent(Event:new("BatchedUpdateDone"))
    end)
end

function TextPanel:makeDefault()
    local c = self:conf()
    G_reader_settings:saveSetting("copt_font_size", c.font_size)
    G_reader_settings:saveSetting("copt_line_spacing", c.line_spacing)
    G_reader_settings:saveSetting("copt_h_page_margins", c.h_page_margins)
    G_reader_settings:saveSetting("copt_font_base_weight", c.font_base_weight)
    G_reader_settings:saveSetting("copt_embedded_fonts", c.embedded_fonts or 0)
    G_reader_settings:saveSetting("copt_font_gamma", c.font_gamma or 15)
    if self.ui.font and self.ui.font.font_face then
        G_reader_settings:saveSetting("cre_font", self.ui.font.font_face)
    end
    if self.ui.typography then
        G_reader_settings:saveSetting("hyphenation", self.ui.typography.hyphenation and true or false)
    end
    local st = self.ui.styletweak
    if st and st.global_tweaks then
        local mode = self:paragraphs() or "book"
        for _, id in ipairs(PARA[mode].off) do st.global_tweaks[id] = nil end
        for _, id in ipairs(PARA[mode].on) do st.global_tweaks[id] = true end
        local align = self:alignment()
        for m, id in pairs(ALIGN_TWEAKS) do st.global_tweaks[id] = (m == align) or nil end
        G_reader_settings:saveSetting("style_tweaks", st.global_tweaks)
    end
    UIManager:show(Notification:new{ text = "Saved: books you open for the first time look like this" })
end

--- label on the left; segments (one per value) on the right, the current one bold with a check mark
function TextPanel:segments(label, list, current, on_pick)
    local items = {}
    for _, it in ipairs(list) do
        local on = current ~= nil and it[1] == current
        table.insert(items, { text = (on and "\u{2713} " or "") .. it[2], thick = on, bold = on, size = #list > 3 and 15 or 16,
            callback = function() if not on then on_pick(it[1]) end end })
    end
    return spread(self.inner_w, Kit.text{ text = label, size = 18, gray = true },
        Kit.buttonRow(items, S(CTRL_W), S(10), S(ROW_H), self))
end

local function nearestValue(list, v, tolerance)
    for _, it in ipairs(list) do
        if math.abs(it[1] - v) <= tolerance then return it[1] end
    end
    return nil
end

function TextPanel:pageOne(add)
    local c = self:conf()
    local cur_font = self.ui.font.font_face or ""
    local size = c.font_size or 22
    local spacing = c.line_spacing or 100
    local margin = (c.h_page_margins and c.h_page_margins[1]) or 15
    local ctrl_w = S(CTRL_W)
    local path = facePaths()[cur_font]
    add(spread(self.inner_w, Kit.text{ text = "Font", size = 18, gray = true }, Tappable:new{
        FrameContainer:new{
            width = ctrl_w, height = S(ROW_H), bordersize = S(2), radius = S(16), padding = 0, margin = 0, background = Kit.WHITE,
            CenterContainer:new{ dimen = Geom:new{ w = ctrl_w - S(4), h = S(ROW_H) - S(4) },
                TextWidget:new{ text = cur_font .. "   \u{203A}", face = path and Font:getFace(path, 20) or Kit.face("bold", 19), max_width = ctrl_w - S(30) } },
        },
        callback = function()
            self:close()
            UIManager:nextTick(function() self.plugin:showFontPicker(true) end)
        end,
    }))
    local bw = S(180)
    add(spread(self.inner_w, Kit.text{ text = "Size", size = 18, gray = true }, HorizontalGroup:new{
        align = "center",
        Kit.button{ text = "A\u{2212}", width = bw, height = S(ROW_H), size = 20, show_parent = self,
            callback = function() self:setSize(size - 1) end, hold_callback = function() self:setSize(size - 4) end },
        CenterContainer:new{ dimen = Geom:new{ w = ctrl_w - 2 * bw, h = S(ROW_H) },
            Kit.text{ text = string.format("%g", size), kind = "bold", size = 21 } },
        Kit.button{ text = "A+", width = bw, height = S(ROW_H), size = 24, show_parent = self,
            callback = function() self:setSize(size + 1) end, hold_callback = function() self:setSize(size + 4) end },
    }))
    add(self:segments("Line spacing", SPACINGS, nearestValue(SPACINGS, spacing, 2), function(v) self:setSpacing(v) end))
    add(self:segments("Margins", MARGIN_SET, nearestValue(MARGIN_SET, margin, 0), function(v) self:setMargin(v) end))
    local presets, current_preset = {}, nil
    for i, p in ipairs(PRESETS) do
        table.insert(presets, { i, p.name })
        if p.size == size and p.spacing == spacing and p.margin == margin and p.weight == (c.font_base_weight or 0) then current_preset = i end
    end
    add(self:segments("Presets", presets, current_preset, function(i) self:applyPreset(PRESETS[i]) end))
    return Kit.buttonRow({
        { text = "More options  \u{203A}", size = 17, bold = false, callback = function() self.tab = 2; self:update() end },
        { text = "Done", primary = true, callback = function() self:close() end },
    }, self.inner_w, S(18), S(88), self)
end

function TextPanel:pageTwo(add)
    local c = self:conf()
    local weight = c.font_base_weight or 0
    add(self:segments("Boldness", WEIGHT_SET, nearestValue(WEIGHT_SET, weight, 0.01), function(v) self:setWeight(v) end))
    local align = self:alignment()
    if align then
        add(self:segments("Alignment", { { "left", "Left" }, { "justify", "Justified" }, { "book", "Original" } }, align,
            function(v) self:setAlignment(v) end))
    end
    local para = self:paragraphs()
    if para then
        add(self:segments("Paragraphs", { { "book", "Original" }, { "indent", "Indented" }, { "spaced", "Spaced" } }, para,
            function(v) self:setParagraphs(v) end))
    end
    if self.ui.typography then
        add(self:segments("Hyphenation", { { true, "On" }, { false, "Off" } }, self.ui.typography.hyphenation and true or false,
            function(v) self:setHyphenation(v) end))
    end
    add(self:segments("Contrast", CONTRAST_SET, nearestValue(CONTRAST_SET, c.font_gamma or 15, 0), function(v) self:setContrast(v) end))
    local book_fonts = (c.embedded_fonts or 0) == 1
    add(self:segments("Publisher font", { { false, "Off" }, { true, "On" } }, book_fonts, function(v) self:setBookFonts(v) end))
    return Kit.buttonRow({
        { text = "\u{2039}  Back", size = 17, bold = false, callback = function() self.tab = 1; self:update() end },
        { text = "Use for new books", size = 17, bold = false, callback = function() self:makeDefault() end },
        { text = "Done", primary = true, callback = function() self:close() end },
    }, self.inner_w, S(14), S(88), self)
end

function TextPanel:build()
    local W = self.inner_w
    if not self.ui.rolling then
        return nil, VerticalGroup:new{
            align = "left",
            Kit.text{ text = "Text settings are for ebooks (EPUB, MOBI, FB2). This document has fixed pages.", size = 18, width = W },
            Kit.vspace(24),
            Kit.buttonRow({
                { text = "Page options", callback = function() self:close(); UIManager:nextTick(function() self.ui:handleEvent(Event:new("ShowConfigMenu")) end) end },
                { text = "Done", primary = true, callback = function() self:close() end },
            }, W, S(18), S(104), self),
        }
    end
    local vg = VerticalGroup:new{ align = "left" }
    local function add(w) table.insert(vg, w); table.insert(vg, Kit.vspace(12)) end
    local footer = self.tab == 2 and self:pageTwo(add) or self:pageOne(add)
    table.insert(vg, Kit.vspace(6))
    table.insert(vg, footer)
    return nil, vg
end

Overlays.TextPanel = TextPanel

-- Light panel ----------------------------------------------------------------------------------------------
local LightPanel = Panel:extend{ name = "hush_light_panel" }

function LightPanel:powerd() return Device:getPowerDevice() end

function LightPanel:level()
    local p = self:powerd()
    local ok, v = pcall(p.frontlightIntensity, p)
    return ok and v or 0, p.fl_min or 0, p.fl_max or 24
end

function LightPanel:setLevel(v)
    local p = self:powerd()
    local _, lo, hi = self:level()
    v = math.max(lo, math.min(hi, v))
    if v <= lo then
        pcall(p.turnOffFrontlight, p)
    else
        pcall(p.setIntensity, p, v)
    end
    self:update()
end

function LightPanel:build()
    local W = self.inner_w
    if not Device:hasFrontlight() then
        return nil, VerticalGroup:new{
            align = "left",
            Kit.text{ text = "This device has no front light.", size = 19 },
            Kit.vspace(24),
            Kit.buttonRow({
                { text = G_reader_settings:isTrue("night_mode") and "\u{2713} Dark mode" or "Dark mode", bold = G_reader_settings:isTrue("night_mode"), callback = function()
                    self:close()
                    UIManager:nextTick(function() UIManager:broadcastEvent(Event:new("ToggleNightMode")) end)
                end },
                { text = "Done", primary = true, callback = function() self:close() end },
            }, W, S(18), S(100), self),
        }
    end
    local v, lo, hi = self:level()
    local p = self:powerd()
    local on = true
    pcall(function() on = p:isFrontlightOn() end)
    if not on then v = lo end
    local night = G_reader_settings:isTrue("night_mode")
    local bw, bh = S(150), S(96)
    local bar_w = W - 2 * bw - 2 * S(24)
    return nil, VerticalGroup:new{
        align = "left",
        spread(W, Kit.text{ text = "Light", kind = "bold", size = 21 },
            Kit.text{ text = on and string.format("%d of %d", v, hi) or "Off", size = 18, gray = true }),
        Kit.vspace(22),
        HorizontalGroup:new{
            align = "center",
            Kit.button{ text = "\u{2212}", width = bw, height = bh, size = 24, show_parent = self,
                callback = function() self:setLevel(v - 1) end, hold_callback = function() self:setLevel(v - 5) end },
            Kit.hspace(24),
            Kit.progress(bar_w, (v - lo) / math.max(1, hi - lo), S(28)),
            Kit.hspace(24),
            Kit.button{ text = "+", width = bw, height = bh, size = 24, show_parent = self,
                callback = function() self:setLevel(v + 1) end, hold_callback = function() self:setLevel(v + 5) end },
        },
        Kit.vspace(20),
        (function()
            local levels = { { "Off", lo }, { "Low", lo + math.floor((hi - lo) * 0.2) },
                { "Medium", lo + math.floor((hi - lo) * 0.5) }, { "High", hi } }
            local items = {}
            for _, l in ipairs(levels) do
                local cur = (l[2] == lo and not on) or (on and l[2] ~= lo and v == l[2])
                table.insert(items, { text = (cur and "\u{2713} " or "") .. l[1], size = 17, bold = cur, thick = cur,
                    callback = function() self:setLevel(l[2]) end })
            end
            return Kit.buttonRow(items, W, S(14), S(88), self)
        end)(),
        Kit.vspace(20),
        Kit.buttonRow({
            { text = night and "\u{2713} Dark mode" or "Dark mode", size = 17, thick = night, bold = night, callback = function()
                self:close()
                UIManager:nextTick(function() UIManager:broadcastEvent(Event:new("ToggleNightMode")) end)
            end },
            { text = "Done", primary = true, callback = function() self:close() end },
        }, W, S(18), S(100), self),
    }
end

Overlays.LightPanel = LightPanel

-- Finished ----------------------------------------------------------------------------------------
-- Shown instead of KOReader's "end of document" menu. The book is marked as finished.
local Finished = Panel:extend{ name = "hush_finished" }

--- Time spent on one book, from KOReader's reading statistics: { secs, days, pages } or nil.
function Overlays.bookTime(ui)
    local st = ui.statistics
    if not st or not st.id_curr_book then return nil end
    pcall(st.insertDB, st) -- write the pages read in this sitting first
    local out
    local conn
    pcall(function()
        local SQ3 = require("lua-ljsqlite3/init")
        conn = SQ3.open(require("datastorage"):getSettingsDir() .. "/statistics.sqlite3")
        local r = conn:exec(string.format([[SELECT count(DISTINCT page), sum(duration),
            count(DISTINCT date(start_time, 'unixepoch', 'localtime')) FROM page_stat_data WHERE id_book = %d]],
            tonumber(st.id_curr_book)))
        if r and r[1] then
            out = { pages = tonumber(r[1][1]) or 0, secs = tonumber(r[2][1]) or 0, days = tonumber(r[3][1]) or 0 }
        end
    end)
    if conn then pcall(conn.close, conn) end
    if out and out.secs > 0 then return out end
end

--- The next book of the same series in the library (lowest number above this one's).
function Overlays.nextInSeries(path)
    local me = Kit.book(path)
    local mine = me.series and tonumber(me.series_index)
    if not mine then return nil end
    local best, best_i
    for _, b in ipairs(Kit.allBooks()) do
        local i = tonumber(b.series_index)
        if b.path ~= path and b.series == me.series and i and i > mine and (not best_i or i < best_i) then
            best, best_i = b, i
        end
    end
    return best
end

function Finished:init()
    self.book = Kit.book(self.ui.document.file)
    self.stats = Overlays.bookTime(self.ui)
    self.next = Overlays.nextInSeries(self.ui.document.file)
    Panel.init(self)
    -- Taps meant for the last page turn must not land on a button of this card. (Counted from here: the
    -- lines above can take a while, and taps made meanwhile are only read now.)
    self.guard_until = time.now() + time.ms(600)
end

function Finished:handleEvent(event)
    if event.handler == "onGesture" and time.now() < self.guard_until then return true end
    return Panel.handleEvent(self, event)
end

function Finished:rating()
    local summary = self.ui.doc_settings:readSetting("summary") or {}
    return summary.rating or 0
end

function Finished:rate(n)
    local summary = self.ui.doc_settings:readSetting("summary") or {}
    if summary.rating == n then n = nil end -- tapping the same star again clears it
    summary.rating = n
    self.ui.doc_settings:saveSetting("summary", summary)
    self:update()
end

function Finished:build()
    local W = self.inner_w
    local b = self.book
    local vg = VerticalGroup:new{ align = "center" }
    local done = false
    pcall(function() done = self.ui.doc_settings:readSetting("summary").status == "complete" end)
    table.insert(vg, Kit.text{ text = done and "\u{2713}  Finished" or "The end", kind = "bold", size = 16, gray = true })
    table.insert(vg, Kit.vspace(14))
    table.insert(vg, Kit.text{ text = b.title, kind = "serif", size = 28, width = W, align = "center", lines = 3 })
    if b.author ~= "" then
        table.insert(vg, Kit.vspace(6))
        table.insert(vg, Kit.text{ text = b.author, size = 17, gray = true, max_width = W })
    end
    if self.stats then
        local st = self.stats
        local parts = { Kit.duration(st.secs) .. " of reading" }
        if st.days > 1 then table.insert(parts, string.format("over %d days", st.days)) end
        table.insert(vg, Kit.vspace(18))
        table.insert(vg, Kit.text{ text = table.concat(parts, " "), size = 17, max_width = W })
    end
    -- Rating: five stars, saved where KOReader keeps it (Book status)
    table.insert(vg, Kit.vspace(26))
    table.insert(vg, Kit.text{ text = "How was it?", size = 15, gray = true })
    local stars = HorizontalGroup:new{ align = "center" }
    local r = self:rating()
    for i = 1, 5 do
        table.insert(stars, Tappable:new{
            CenterContainer:new{ dimen = Geom:new{ w = S(84), h = S(76) },
                Kit.text{ text = i <= r and "\u{2605}" or "\u{2606}", size = 36 } },
            callback = function() self:rate(i) end,
        })
    end
    table.insert(vg, stars)
    table.insert(vg, Kit.vspace(22))
    local ui = self.ui
    if not done then
        table.insert(vg, Kit.button{ text = "Mark as finished", size = 18, width = W, height = S(92), show_parent = self,
            callback = function()
                pcall(function() ui.status:markBook(true) end)
                self:update()
            end })
        table.insert(vg, Kit.vspace(18))
    end
    if self.next then
        local nb = self.next
        table.insert(vg, Kit.text{ text = string.format("Next: book %s of %s", (tostring(nb.series_index):gsub("%.0$", "")), nb.series),
            size = 15, gray = true, max_width = W })
        table.insert(vg, Kit.vspace(8))
        table.insert(vg, Kit.button{ text = "Read " .. nb.title, primary = true, size = 19, width = W, height = S(96),
            show_parent = self, callback = function()
                self:close()
                G_reader_settings:saveSetting("hush_opening", nb.path)
                G_reader_settings:flush()
                UIManager:nextTick(function() ui:switchDocument(nb.path) end)
            end })
        table.insert(vg, Kit.vspace(18))
    end
    table.insert(vg, Kit.buttonRow({
        { text = "Home", primary = not self.next, bold = not self.next, size = 18, callback = function()
            self:close()
            UIManager:nextTick(function() ui:handleEvent(Event:new("Home")) end)
        end },
        { text = "Stay on this page", size = 18, bold = false, callback = function()
            self.plugin._stay_at_end = true
            self:close()
        end },
    }, W, S(18), S(92), self))
    return nil, nil, vg
end
Overlays.Finished = Finished

-- Welcome back ------------------------------------------------------------------------------------
-- Opening a book after a while: where you are, and the last thing you highlighted.
local WelcomeBack = Panel:extend{ name = "hush_welcome_back", days = 7 }

--- The most recent highlight (with text) in this book, or nil.
function Overlays.lastHighlight(ui)
    local list = ui.annotation and ui.annotation.annotations
    if not list then return nil end
    local best
    for _, a in ipairs(list) do
        if a.text and a.text ~= "" and a.pos0 then
            if not best or (a.datetime or "") > (best.datetime or "") then best = a end
        end
    end
    return best
end

function WelcomeBack:build()
    local ok, top, bottom = pcall(require("hushrecap").build, self) -- "Where you left off", when there are lines to show
    if ok and bottom then return top, bottom end
    local W = self.inner_w
    local ui = self.ui
    local page, total, chapter = Overlays.pageInfo(ui)
    local vg = VerticalGroup:new{ align = "left" }
    table.insert(vg, spread(W, Kit.text{ text = "Welcome back", kind = "bold", size = 21 },
        Kit.text{ text = self.days == 1 and "last read yesterday" or string.format("last read %d days ago", self.days), size = 15, gray = true }))
    table.insert(vg, Kit.vspace(10))
    local where = {}
    if chapter and chapter ~= "" then table.insert(where, chapter) end
    if total and total > 0 then table.insert(where, string.format("%d%% through", math.floor(page / total * 100 + 0.5))) end
    local left = total and page and Overlays.timeLeftText(ui, total - page, "book")
    if left then table.insert(where, left) end
    table.insert(vg, Kit.text{ text = table.concat(where, "  \u{00B7}  "), size = 17, width = W, lines = 2 })
    local hl = Overlays.lastHighlight(ui)
    if hl then
        local text = util.cleanupSelectedText and util.cleanupSelectedText(hl.text) or hl.text
        if #text > 260 then text = text:sub(1, 260):gsub("[\192-\255][\128-\191]*$", ""):gsub("%s+%S*$", "") .. "\u{2026}" end
        table.insert(vg, Kit.vspace(18))
        table.insert(vg, Kit.text{ text = "Your last highlight", size = 15, gray = true })
        table.insert(vg, Kit.vspace(6))
        table.insert(vg, Kit.text{ text = "\u{201C}" .. text .. "\u{201D}", kind = "serif", size = 18, width = W, lines = 4 })
    end
    table.insert(vg, Kit.vspace(22))
    table.insert(vg, Kit.buttonRow({
        { text = "Contents", size = 18, bold = false, enabled = Overlays.hasContents(ui), callback = function()
            self:close()
            UIManager:nextTick(function() ui:handleEvent(Event:new("ShowToc")) end)
        end },
        { text = "Keep reading", primary = true, size = 19, callback = function() self:close() end },
    }, W, S(18), S(92), self))
    return nil, vg
end
Overlays.WelcomeBack = WelcomeBack

-- Tips --------------------------------------------------------------------------------------------
-- The first time a book is opened with Hush: a small map of the page.
local Tips = Panel:extend{ name = "hush_tips" }

function Tips:init()
    self.guard_until = time.now() + time.ms(500)
    Panel.init(self)
end

function Tips:handleEvent(event)
    if event.handler == "onGesture" and time.now() < self.guard_until then return true end
    return Panel.handleEvent(self, event)
end

function Tips:close()
    Kit.settings().tips_v1 = true
    G_reader_settings:flush()
    Panel.close(self)
end

--- A miniature page with the tap areas of the current layout.
function Tips:pageMap(w, h)
    local s = Kit.settings()
    local layout = s.tap_layout or "thirds"
    local zones -- { width share, label, filled }
    if layout == "lefty" then
        zones = { { 1 / 3, "Next \u{203A}" }, { 1 / 3, "Menu", true }, { 1 / 3, "\u{2039} Back" } }
    elseif layout == "forward" then
        zones = { { 0.2, "\u{2039}" }, { 0.8, "Next \u{203A}\n\n(middle: Menu)" } }
    else
        zones = { { 1 / 3, "\u{2039} Back" }, { 1 / 3, "Menu", true }, { 1 / 3, "Next \u{203A}" } }
    end
    local row = HorizontalGroup:new{ align = "top" }
    local used = 0
    for i, z in ipairs(zones) do
        local zw = i == #zones and (w - used) or math.floor(w * z[1])
        used = used + zw
        table.insert(row, FrameContainer:new{
            bordersize = S(2), color = Kit.BLACK, padding = 0, margin = 0,
            background = Kit.WHITE,
            CenterContainer:new{ dimen = Geom:new{ w = zw - S(4), h = h - S(4) },
                Kit.text{ text = z[2], kind = "bold", size = 17, width = zw - S(20), align = "center" } },
        })
    end
    return row
end

function Tips:build()
    local W = self.inner_w
    local s = Kit.settings()
    local vg = VerticalGroup:new{ align = "left" }
    table.insert(vg, Kit.text{ text = "Turning pages", kind = "bold", size = 22 })
    table.insert(vg, Kit.vspace(16))
    table.insert(vg, CenterContainer:new{ dimen = Geom:new{ w = W, h = S(300) }, self:pageMap(math.floor(W * 0.8), S(300)) })
    table.insert(vg, Kit.vspace(20))
    local tips = {
        "Hold a word to look it up or highlight it.",
        "Swiping down over the first lines, or up over the last ones, opens the menu too.",
    }
    if s.corner_bookmark then table.insert(tips, 2, "Tap the top-right corner of the text to bookmark a page.") end
    table.insert(tips, "To change which side turns forward: Home \u{2192} More \u{2192} Reading settings \u{2192} Page turn taps.")
    for _, t in ipairs(tips) do
        table.insert(vg, Kit.text{ text = "\u{2022}  " .. t, size = 17, width = W })
        table.insert(vg, Kit.vspace(10))
    end
    table.insert(vg, Kit.vspace(14))
    table.insert(vg, Kit.button{ text = "Got it", primary = true, size = 19, width = W, height = S(92), show_parent = self,
        callback = function() self:close() end })
    return nil, nil, vg
end
Overlays.Tips = Tips

return Overlays
