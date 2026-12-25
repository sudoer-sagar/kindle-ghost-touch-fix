--[[
Finding one's way:
  See pages      KOReader's page browser, set up for this Kindle: four pages, big buttons of its own
                 (the title bar's menu and X sit where the panel hardly feels a finger)
  Next chapter   how long the coming chapter takes, shown as the present one ends
]]

local Kit = require("hushkit")

local M = {}

-- Next chapter ----------------------------------------------------------------------------------------------
--- "14 min" (or "18 pages") and the title of the chapter after the one on `page`; nil when there is none.
local function nextChapter(ui, page, in_pages)
    local nc = ui.toc and ui.toc:getNextChapter(page)
    if not nc then return nil end
    local left = ui.toc:getChapterPagesLeft(nc)
    local len = left and left + 1 or ui.document:getPageCount() - nc + 1
    if len < 1 then return nil end
    local secs = not in_pages and require("hushreader").timeFor(ui, len)
    local amount = secs and Kit.duration(secs) or string.format("%d page%s", len, len == 1 and "" or "s")
    return amount, ui.toc:getTocTitleByPage(nc)
end

--- For the bottom strip.
function M.nextStrip(ui, page)
    local ok, amount = pcall(nextChapter, ui, page, Kit.settings().strip_left == "pages")
    return ok and amount and "Next chapter: " .. amount or nil
end

--- For the menu inside a book: the parts of one grey line, or nil.
function M.nextLine(ui, page)
    local ok, amount, title = pcall(nextChapter, ui, page)
    if not ok or not amount then return nil end
    return title and title ~= "" and "Next: " .. title or "Next chapter", "  \u{00B7}  " .. amount
end

-- See pages -------------------------------------------------------------------------------------------------
local Pages -- built the first time it is asked for

local function build()
    local CenterContainer = require("ui/widget/container/centercontainer")
    local Geom = require("ui/geometry")
    local VerticalGroup = require("ui/widget/verticalgroup")
    local Base = require("ui/widget/pagebrowserwidget")
    local S = Kit.S
    local P = Base:extend{ name = "hush_pages" }

    -- Our bar goes where the title bar was.
    local function bar(self)
        local W = self.dimen.w
        local function move(n)
            return function()
                if self:updateFocusPage(n * self.nb_grid_items, true) then self:update() end
            end
        end
        self.label = Kit.text{ text = " ", size = 17, gray = true, max_width = W - S(48) }
        self.label_box = CenterContainer:new{ dimen = Geom:new{ w = W, h = S(44) }, self.label }
        local group = VerticalGroup:new{
            align = "center",
            Kit.vspace(30), -- a finger is first felt a little below the top
            Kit.buttonRow({
                { text = "\u{2039} Earlier", size = 18, callback = move(-1) },
                { text = "Close", primary = true, callback = function() self:onClose() end },
                { text = "Later \u{203A}", size = 18, callback = move(1) },
            }, W - S(48), S(14), S(96), self),
            Kit.vspace(10),
            self.label_box,
            Kit.vspace(14),
        }
        group.getHeight = function(g) return g:getSize().h end
        return group
    end

    function P:updateLayout()
        if not self.bar then
            self.bar = bar(self)
            if self.title_bar then self.title_bar:free() end
            self.title_bar = self.bar
            self.title_bar_h = self.bar:getHeight()
        end
        -- Four pages (smaller ones cannot be read), one line of chapters below, numbers in our bar instead.
        local ds = self.ui.doc_settings
        ds:saveSetting("page_browser_nb_rows", 2)
        ds:saveSetting("page_browser_nb_cols", 2)
        ds:saveSetting("page_browser_thumbnails_pagenums", 0)
        -- (chapters of a page or two leave room for one letter each)
        local n = #(self.ui.toc and self.ui.toc.toc or {})
        local tiny = n > 0 and (self.nb_pages or 0) / n < 3
        ds:saveSetting("page_browser_toc_depth", tiny and 0 or math.min(1, self.max_toc_depth or 0))
        Base.updateLayout(self)
    end

    function P:update()
        if not self.focus_page then self.focus_page = self.cur_page or 1 end
        local first = self.focus_page - self.focus_page_shift
        local last = math.min(self.nb_pages, first + self.nb_grid_items - 1)
        first = math.max(1, first)
        local range = first == last and string.format("Page %d", first) or string.format("Pages %d to %d", first, last)
        self.label:setText(string.format("%s  \u{00B7}  you are on %d", range, self.cur_page))
        Base.update(self)
    end

    function P:onTap(arg, ges)
        for i = 1, self.nb_grid_items do
            local item = self.grid[i]
            local page = item.dimen and ges.pos:intersectWith(item.dimen) and item.page_idx
            if page then
                -- The page one is on: nothing to jump to, and nothing to go back to.
                if page == self.cur_page then return self:onClose() end
                local ui, plugin = self.ui, self.hush
                local from = { page = self.cur_page, xp = ui.rolling and ui.document:getXPointer() or nil }
                Base.onTap(self, arg, ges)
                local stack = ui.link and ui.link.location_stack
                from.loc, from.n = stack and stack[#stack], stack and #stack
                if plugin then plugin._pages_from = from end
                return true
            end
        end
        return Base.onTap(self, arg, ges)
    end

    -- KOReader asks for a flash of the whole screen here. With Performance mode on nothing flashes. (With it off the
    -- touch patch cleans the screen in any case.)
    function P:onClose(...)
        local api = Kit.touchApi()
        if not (api and api.quick and api.quick()) then return Base.onClose(self, ...) end
        local UIManager = require("ui/uimanager")
        local setDirty = UIManager.setDirty
        UIManager.setDirty = function(um, widget, kind, ...)
            return setDirty(um, widget, kind == "full" and "ui" or kind, ...)
        end
        local ok, res = pcall(Base.onClose, self, ...)
        UIManager.setDirty = setDirty
        if not ok then error(res, 0) end
        return res
    end

    -- A held finger would add or remove a bookmark (note and all), or open the book map with its small buttons;
    -- swipes along the edges would change the number of pages shown.
    function P:onHold() return true end
    function P:updateNbRows() return false end
    function P:updateNbCols() return false end
    function P:updateNbTocSpans() return false end
    function P:onShowMenu() return true end

    return P
end

function M.open(ui, plugin)
    local ok, err = pcall(function()
        Pages = Pages or build()
        require("ui/uimanager"):show(Pages:new{ ui = ui, hush = plugin })
    end)
    if not ok then -- KOReader's own, as it comes
        require("logger").warn("Hush: page view failed:", err)
        ui:handleEvent(require("ui/event"):new("ShowPageBrowser"))
    end
end

--- Navigate, opened soon after a jump made from the pages: its "Back to page N" still leads to where that began.
function M.recall(panel)
    local plugin = panel.plugin
    local from = plugin and plugin._pages_from
    local stack = panel.ui.link and panel.ui.link.location_stack
    if not from or not stack or not from.loc then return end
    if #stack ~= from.n or stack[from.n] ~= from.loc or (plugin._since_jump or 1000) > 15 then return end
    panel.start_page, panel.start_xp, panel.depth, panel.moved = from.page, from.xp, from.n, true
end

return M
