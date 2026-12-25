--[[
Hush: a minimal, Kobo-style interface for KOReader, built around a touch screen with ghost touches.

  File browser side: four tabs instead of KOReader's file list. Home (continue reading, stats, recent books),
                    Library (books, authors, series, collections; filters, sort, covers or list, search),
                    Discover (Wi-Fi transfer, USB, free book catalogs, Calibre) and More (stats, Wi-Fi,
                    dictionary, settings, shield, device, help).
  Reader side:      tap the middle of a page for the reading menu; the sides turn pages (layout in
                    Reading settings); the top-right corner bookmarks; swipes also turn pages.
  Both sides:       time, battery, chapter, time left and progress are drawn in the strips above and below
                    the safe area (2-hush-touch.lua), which cannot be touched, so the page itself stays clean.
  Plugging in:      a computer gets the Kindle's drive after a short notice (hushusb.lua, hush-usb.sh).
]]

local Device = require("device")
local Event = require("ui/event")
local InfoMessage = require("ui/widget/infomessage")
local NetworkMgr = require("ui/network/manager")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local logger = require("logger")

-- Load our modules now: KOReader only adds this folder to package.path while loading main.lua.
local Kit = require("hushkit")
local Screens = require("hushscreens")
local Overlays = require("hushreader")
local More = require("hushmore")
local USB = require("hushusb")
local Transfer = require("hushtransfer")
local Speed = require("hushspeed")
local Net = require("hushnet")
local Alive = require("hushalive")

local Screen = Device.screen

--- Runs fn and logs instead of crashing. Code that runs from timers and events has no safety net in
--- KOReader: an error there closes KOReader, and a few crashes in a row drop the Kindle to its own screen.
local function ReaderUIInstance()
    return package.loaded["apps/reader/readerui"] and package.loaded["apps/reader/readerui"].instance
end

local function safe(tag, fn, ...)
    local ok, err = xpcall(fn, debug.traceback, ...)
    if not ok then logger.err("Hush:", tag, "failed:", err) end
    return ok
end

local Hush = WidgetContainer:extend{
    name = "hush",
    is_doc_only = false,
}

-- Reading defaults tuned for a 300 dpi e-ink page (applied once; the Aa panel changes them per book).
local READING_DEFAULTS = {
    copt_font_size = 22,
    copt_line_spacing = 115,
    copt_h_page_margins = { 30, 30 },
    copt_t_page_margin = 10,
    copt_b_page_margin = 10,
    copt_font_base_weight = 0.5,
    copt_embedded_fonts = 0,
    reader_footer_mode = 0,      -- the strips show progress instead
    multiswipes_enabled = false, -- ghost strokes must never trigger actions
}

-- Plugins Hush does not use. Fewer plugins: faster start, faster book opening, less memory.
local UNUSED_PLUGINS = {
    "autodim", "autoturn", "autowarmth", "batterystat", "bookshortcuts", "coverimage", "docsettingtweak",
    "externalkeyboard", "hello", "hotkeys", "httpinspector", "japanese", "movetoarchive", "perceptionexpander",
    "profiles", "qrclipboard", "readtimer", "systemstat", "terminal", "texteditor",
}

-- More of the same: online services Hush never calls.
local UNUSED_PLUGINS_V3 = { "kosync", "newsdownloader", "wallabag", "cloudstorage", "keepalive", "archiveviewer" }

-- Gestures: all it did here was the diagonal swipe, which Hush does itself (see initReader).
local UNUSED_PLUGINS_V4 = { "gestures" }

local function applyDefaultsOnce()
    local changed = false
    if not G_reader_settings:isTrue("hush_defaults_v1") then
        for k, v in pairs(READING_DEFAULTS) do
            G_reader_settings:saveSetting(k, v)
        end
        G_reader_settings:makeTrue("hush_defaults_v1")
        changed = true
    end
    if not G_reader_settings:isTrue("hush_defaults_v2") then
        G_reader_settings:saveSetting("footnote_link_in_popup", true)
        if not G_reader_settings:has("download_dir") then
            G_reader_settings:saveSetting("download_dir", Kit.homeDir())
        end
        local disabled = G_reader_settings:readSetting("plugins_disabled") or {}
        for _, name in ipairs(UNUSED_PLUGINS) do
            if disabled[name] == nil then disabled[name] = true end
        end
        disabled.hush = nil
        G_reader_settings:saveSetting("plugins_disabled", disabled)
        G_reader_settings:makeTrue("hush_defaults_v2")
        changed = true
    end
    if not G_reader_settings:isTrue("hush_defaults_v3") then
        local disabled = G_reader_settings:readSetting("plugins_disabled") or {}
        for _, name in ipairs(UNUSED_PLUGINS_V3) do
            if disabled[name] == nil then disabled[name] = true end
        end
        G_reader_settings:saveSetting("plugins_disabled", disabled)
        -- The strips above and below the page are margins already, so the page itself needs very little.
        for _, k in ipairs({ "copt_t_page_margin", "copt_b_page_margin" }) do
            if G_reader_settings:readSetting(k) == 10 then G_reader_settings:saveSetting(k, 3) end
        end
        -- KOReader's own menus: no extra blink on every tap, no flash for every pop-up.
        G_reader_settings:saveSetting("flash_ui", false)
        G_reader_settings:saveSetting("avoid_flashing_ui", true)
        G_reader_settings:delSetting("hush_touch_rows") -- learned by an older touch filter
        G_reader_settings:delSetting("hush_touch_resets")
        G_reader_settings:makeTrue("hush_defaults_v3")
        changed = true
    end
    if not G_reader_settings:isTrue("hush_defaults_v4") then
        -- Every page gets a clean refresh in the background now: the flash is needed half as often.
        if not G_reader_settings:has("full_refresh_count") then
            G_reader_settings:saveSetting("full_refresh_count", 12)
            UIManager.FULL_REFRESH_COUNT = 12
        end
        local disabled = G_reader_settings:readSetting("plugins_disabled") or {}
        for _, name in ipairs(UNUSED_PLUGINS_V4) do
            if disabled[name] == nil then disabled[name] = true end
        end
        G_reader_settings:saveSetting("plugins_disabled", disabled)
        G_reader_settings:makeTrue("hush_defaults_v4")
        changed = true
    end
    if not G_reader_settings:isTrue("hush_defaults_v5") then
        -- One switch, Performance mode, took the place of "Page turns and menus" and "Full refresh".
        local s = Kit.settings()
        s.page_turns = nil
        s.performance = false
        Hush.savePerformance()
        -- "My words" lists the words that were looked up: KOReader only keeps them when it is told to. (The list is
        -- changed in place, because the vocabulary builder may have read it already.)
        local words = G_reader_settings:readSetting("vocabulary_builder", { with_context = true })
        words.enabled = true
        -- The place in the book is written down while reading too, not only when the book is closed. (A battery that
        -- runs empty, or a restart by the power button, then costs a few pages at most.)
        G_reader_settings:saveSetting("auto_save_settings_interval_minutes", 5)
        G_reader_settings:makeTrue("hush_defaults_v5")
        changed = true
    end
    if changed then
        G_reader_settings:flush()
        logger.info("Hush: defaults applied")
    end
end

--- What KOReader itself has to know about Performance mode. (Its own way to clean the screen is a flash every so many
--- pages. The touch patch does better, see there; without it, off means a flash for every page.)
function Hush.savePerformance()
    local on = Kit.settings().performance
    local api = Kit.touchApi()
    local rate = (on or api and api.viewport) and 0 or 1
    UIManager:setRefreshRate(rate, rate)
    G_reader_settings:delSetting("refresh_on_chapter_boundaries")
    if on then G_reader_settings:makeFalse("refresh_on_pages_with_images") else G_reader_settings:delSetting("refresh_on_pages_with_images") end
end

--- Performance mode: on = fast, faint marks of earlier pages may stay; off = the screen is cleaned every time.
--- `from`: the page or card with the switch, which shows its new state.
function Hush:setPerformance(on, from)
    Kit.settings().performance = on == true
    Hush.savePerformance()
    G_reader_settings:flush()
    local show = from and (from.update or from.refresh)
    if show then show(from) end
    if not on then UIManager:setDirty("all", "full") end -- nothing of earlier pages is left, from this moment on
end

function Hush:init()
    applyDefaultsOnce()
    if not Hush.boot_done then -- once per start, whether it opens on Home or in the last book
        Hush.boot_done = true
        safe("usb result", USB.checkResult)
        safe("transfer cleanup", Transfer.Server.cleanupAfterCrash)
        safe("speed", Speed.init)
        safe("performance", Hush.savePerformance) -- (KOReader's own menus have settings for the same thing: this switch decides)
        safe("network", Net.init)
        safe("signs of life", Alive.start)
        safe("program file", function() require("hushcode").init() end)
    end
    local api = Kit.touchApi()
    if api then api.quick = function() return Kit.settings().performance == true end end
    if self.ui and self.ui.menu and self.ui.menu.registerToMainMenu then
        self.ui.menu:registerToMainMenu(self)
    end
    if self.ui.document then
        self:initReader()
    else
        self:initFileManager()
    end
    UIManager:nextTick(function() -- (when all plugins are there)
        safe("my words", self.quietWords, self)
        safe("catalogs", Net.hookCatalog)
    end)
end

function Hush:addToMainMenu(menu_items)
    menu_items.hush = {
        text = "Hush home",
        sorting_hint = "main",
        callback = function()
            if self.ui.document then
                self.ui:handleEvent(Event:new("Home"))
            else
                self:showHome()
            end
        end,
    }
end

-- File browser side ----------------------------------------------------------------------------------
function Hush:initFileManager()
    local failed = G_reader_settings:readSetting("hush_opening")
    if failed then
        G_reader_settings:delSetting("hush_opening")
        G_reader_settings:flush()
        if Hush.started_once or Hush.reader_ready then
            failed = nil -- the book failed to open without a crash (KOReader showed its own message), or was just left again
        end
    end
    if failed then
        UIManager:scheduleIn(1.5, function()
            local title = Kit.book(failed).title or failed:match("[^/]+$")
            UIManager:show(InfoMessage:new{
                text = string.format("KOReader closed while opening \u{201C}%s\u{201D} and was started again.", title),
                timeout = 8,
            })
        end)
    end
    if G_reader_settings:isTrue("hush_restore_start_last") then
        G_reader_settings:delSetting("hush_restore_start_last")
        G_reader_settings:saveSetting("start_with", "last")
    end
    local first_start = not Hush.started_once
    local resume
    if first_start then
        safe("standstill", function() resume = Alive.afterStandstill() end)
        resume = resume or G_reader_settings:readSetting("hush_resume_book")
    end
    if resume then
        G_reader_settings:delSetting("hush_resume_book")
        G_reader_settings:flush()
        if require("libs/libkoreader-lfs").attributes(resume, "mode") == "file" then
            Hush.started_once = true
            Speed.hideBrowser()
            UIManager:nextTick(function() safe("resume book", Screens.openBook, resume) end)
            self:startClock()
            return
        end
    end
    Hush.started_once = true
    Speed.showBrowser() -- (until Home is about to cover it)
    Speed.preload(1.5)
    if Hush.skip_home_once then
        Hush.skip_home_once = nil
    elseif first_start and G_reader_settings:isTrue("hush_home_starting") then
        -- The last start died while showing Home: stay on KOReader's file browser this once.
        G_reader_settings:delSetting("hush_home_starting")
        G_reader_settings:flush()
        UIManager:scheduleIn(1, function()
            UIManager:show(InfoMessage:new{ text = "Hush's Home closed KOReader last time, so this is KOReader's file browser.\n\nOpen the menu and choose Hush home to try again.", timeout = 12 })
        end)
    elseif Kit.settings().home ~= false then
        if first_start then
            G_reader_settings:makeTrue("hush_home_starting")
            G_reader_settings:flush()
            self._home_mark = true -- (taken off when Home has been painted, see showPendingHome)
        end
        -- Shown from the file browser's Show event, before the browser is ever painted, so there is one
        -- clean refresh instead of two flashes and a glimpse of the browser (see onShow). The tick is a fallback.
        self._home_pending = true
        Speed.hideBrowser()
        UIManager:nextTick(function() self:showPendingHome() end)
    end
    -- (With Home the strips come together with the page. A refresh of their own would keep the page waiting.)
    if not self._home_pending then UIManager:nextTick(function() safe("strips", self.paintHomeStrips, self) end) end
    self:startClock()
end

function Hush:showPendingHome()
    if not self._home_pending or self.ui.document then return end
    self._home_pending = nil
    safe("home", self.showHome, self, nil, "full")
    if not self._home_mark then return end
    self._home_mark = nil
    -- Screen painting comes after the waiting tasks. So the two seconds start one round later, and end only if
    -- Home was painted and the app is still going round: then the mark is not needed any more.
    UIManager:nextTick(function()
        UIManager:scheduleIn(2, function()
            G_reader_settings:delSetting("hush_home_starting")
            G_reader_settings:flush()
        end)
    end)
end

function Hush:onShow()
    self:showPendingHome()
end

local TAB_PAGES = {
    home = function() return Screens.Home end,
    library = function() return Screens.Library end,
    discover = function() return More.Discover end,
    more = function() return More.More end,
}

--- Shows one of the four tabs, closing every other Hush page.
function Hush:go(tab, from, opts, refresh)
    if self.ui.document then
        self.ui:handleEvent(Event:new("Home"))
        return
    end
    Screens.closeAllPages()
    local args = { plugin = self }
    for k, v in pairs(opts or {}) do args[k] = v end
    UIManager:show(TAB_PAGES[tab]():new(args), refresh or "ui") -- (how it is shown: see 2-hush-touch.lua)
    self:paintHomeStrips(true)
end

function Hush:showHome(from, refresh) self:go("home", from, nil, refresh) end
function Hush:showLibrary(from, opts) self:go("library", from, opts) end

--- Opens a page on top of the current one; its Back button returns there.
function Hush:showSub(page, from)
    page.on_back = page.on_back or function()
        if from and not from._closed and from.reload then from:reload(true) end
    end
    UIManager:show(page, "ui")
end

function Hush:showDetails(book, from)
    self:showSub(Screens.Details:new{ plugin = self, book = book }, from)
end

function Hush:showActivity(from)
    self:showSub(More.Activity:new{ plugin = self }, from)
end

function Hush:showPage(name, from)
    self:showSub(More[name]:new{ plugin = self }, from)
end

function Hush:showTransfer(from)
    self:showSub(Transfer.Page:new{ plugin = self }, from)
end

function Hush:showFileBrowser()
    Screens.closeAllPages()
    Speed.showBrowser(self.ui)
    UIManager:setDirty(nil, "full")
end

function Hush:showKOReaderMenu()
    Screens.closeAllPages()
    Speed.showBrowser(self.ui)
    UIManager:nextTick(function()
        if self.ui.menu and self.ui.menu.onShowMenu then
            self.ui.menu:onShowMenu()
        end
    end)
end

function Hush:showLight()
    Overlays.LightPanel:new{ ui = self.ui, plugin = self }:show()
end

function Hush:openCatalog(title)
    local opds = self.ui.opds
    if not opds then
        UIManager:show(InfoMessage:new{ text = "The OPDS catalog plugin is turned off." })
        return
    end
    Net.whenConnected(function()
        opds:onShowOPDSCatalog()
        local browser = opds.opds_browser
        if browser and browser.title_bar and not title then browser.title_bar:setTitle("Free books") end
        if browser and browser.close_callback then -- what was downloaded is on the page underneath right away
            local close = browser.close_callback
            browser.close_callback = function(...)
                close(...)
                safe("catalog closed", self.booksChanged, self)
            end
        end
        if title and browser then
            for _, item in ipairs(browser.item_table or {}) do
                if item.text == title then
                    UIManager:nextTick(function() pcall(browser.onMenuSelect, browser, item) end)
                    break
                end
            end
        end
    end)
end

function Hush:startCalibre()
    local calibre = self.ui.calibre
    if not calibre then
        UIManager:show(InfoMessage:new{ text = "The Calibre plugin is turned off." })
        return
    end
    Kit.expectBooks()
    Net.whenConnected(function() calibre:onStartWirelessConnection() end)
end

--- Books may have been added: read the folder again and bring the page on the screen up to date.
function Hush:booksChanged()
    Kit.refresh()
    for i = #UIManager._window_stack, 1, -1 do
        local page = UIManager._window_stack[i].widget
        if page and page.plugin == self and page.reload and not page._closed then return page:reload(true) end
    end
end

function Hush:wifiMenu(done)
    local on, connected = false, false
    pcall(function() on = NetworkMgr:isWifiOn() end)
    pcall(function() connected = NetworkMgr:isConnected() end)
    local ssid
    pcall(function()
        local n = NetworkMgr:getCurrentNetwork()
        ssid = n and n.ssid
    end)
    local function finished()
        if done then done() end
    end
    Screens.choose{
        title = "Wi-Fi",
        info = connected and ("Connected" .. (ssid and (" to " .. ssid) or "") .. ".") or (on and "On, but not connected." or "Off."),
        options = {
            { id = "toggle", text = on and "Turn Wi-Fi off" or "Turn Wi-Fi on" },
            { id = "networks", text = "Choose a network" },
        },
        on_pick = function(id)
            if id == "toggle" then
                if on then NetworkMgr:toggleWifiOff(finished, true) else NetworkMgr:toggleWifiOn(finished, false, true) end
            elseif on then
                Net.showNetworks(finished)
            else
                NetworkMgr:toggleWifiOn(finished, true, true) -- shows the list once Wi-Fi is up
            end
            UIManager:scheduleIn(6, finished)
        end,
    }
end

function Hush:lookupWord()
    if self.ui.dictionary then
        self.ui.dictionary:onShowDictionaryLookup()
    else
        UIManager:show(InfoMessage:new{ text = "The dictionary is not available here." })
    end
end

function Hush:showVocabulary()
    local vb = self.ui.vocabbuilder
    if vb and vb.onShowVocabBuilder then
        vb:onShowVocabBuilder()
    else
        UIManager:show(InfoMessage:new{ text = "My words (vocabulary builder) is turned off." })
    end
end

function Hush:setSleepTimeout(secs)
    G_reader_settings:saveSetting("auto_suspend_timeout_seconds", secs)
    local as = self.ui.autosuspend
    if as then
        as.auto_suspend_timeout_seconds = secs
        pcall(as._unschedule, as)
        pcall(as._start, as)
    end
end

-- Reader side -----------------------------------------------------------------------------------------
--- What a tap at `pos` (screen coordinates) does: "back", "forward", "menu" or "bookmark".
function Hush:tapAction(pos)
    local W, H = Screen:getWidth(), Screen:getHeight()
    local rx, ry = pos.x / W, pos.y / H
    local s = Kit.settings()
    -- (A finger is felt from about 20 px below the upper strip on.)
    if s.corner_bookmark and rx > 0.86 and ry < 0.11 then return "bookmark" end
    local layout = s.tap_layout
    if layout == "lefty" then
        if rx < 1 / 3 then return "forward" elseif rx < 2 / 3 then return "menu" end
        return "back"
    elseif layout == "forward" then
        if rx < 0.2 then return "back" end
        if rx >= 1 / 3 and rx < 2 / 3 and ry > 0.15 and ry < 0.85 then return "menu" end
        return "forward"
    end
    if rx < 1 / 3 then return "back" elseif rx < 2 / 3 then return "menu" end
    return "forward"
end

-- A word that is looked up a second time: KOReader puts a window over the answer to say that the word is in the list
-- already. Do what its "update" button does, and leave the answer alone.
function Hush:quietWords()
    local vb = self.ui.vocabbuilder
    if not vb or not vb.onWordLookedUp or vb.hush_quiet then return end
    vb.hush_quiet = true
    local orig = vb.onWordLookedUp
    vb.onWordLookedUp = function(this, word, title, is_manual)
        if is_manual then return orig(this, word, title, is_manual) end
        local known
        local show = UIManager.show
        UIManager.show = function(um, w, ...)
            if type(w) == "table" and w.update_callback then known = w else return show(um, w, ...) end
        end
        local ok, res = pcall(orig, this, word, title, is_manual)
        UIManager.show = show
        if not ok then logger.warn("Hush: My words:", res) return end
        self.hush_seen = known and word or nil -- (for the simple answer card)
        if known then safe("my words", known.update_callback) end
        return res
    end
end

function Hush:initReader()
    local ui = self.ui
    -- KOReader takes the mark on a word away half a second after the window has closed: that is a second refresh.
    pcall(function() G_defaults.ro.DELAY_CLEAR_HIGHLIGHT_S = 0 end)
    -- A held word gets the simple answer card (hushword.lua, loaded at the first look-up).
    local dict = ui.dictionary
    if dict and dict.showDict then
        local showDict = dict.showDict
        dict.showDict = function(d, ...)
            if Kit.settings().simple_words ~= false then
                local ok, shown = pcall(function(...) return require("hushword").show(self, d, showDict, ...) end, ...)
                if ok and shown then return end
                if not ok then logger.warn("Hush: simple answer:", shown) end
            end
            return showDict(d, ...)
        end
    end
    -- For a held word the card searches in its own, quicker way (Word.search).
    if dict and dict.stardictLookup and dict.startSdcv and dict.rawSdcv then
        local stardict, sdcv = dict.stardictLookup, dict.startSdcv
        dict.stardictLookup = function(d, word, names, fuzzy, boxes, link, ...)
            d.hush_held = Kit.settings().simple_words ~= false and boxes and boxes[1] and not link and not d.is_wiki
                and not d.hush_full or nil
            return stardict(d, word, names, fuzzy, boxes, link, ...)
        end
        dict.startSdcv = function(d, word, names, ...)
            local held = d.hush_held
            d.hush_held = nil
            if d.hush_quiet then d.hush_quiet() end
            if held then
                local ok, results = pcall(function() return require("hushword").search(d, word, names) end)
                if ok and results then return results end
                if not ok then logger.warn("Hush: word search:", results) end
            end
            return sdcv(d, word, names, ...)
        end
    end
    -- A held "wouldn" or "t" becomes "wouldn't" (EPUB and the like).
    local doc = ui.rolling and ui.document
    if doc and doc.getWordFromPosition then
        for _, name in ipairs({ "getWordFromPosition", "getTextFromPositions" }) do
            local orig = doc[name]
            doc[name] = function(d, a, b, c)
                local found = orig(d, a, b, c)
                if found then
                    local quiet = b
                    if name == "getTextFromPositions" then quiet = c end
                    local ok, err = pcall(function() require("hushword").whole(d, found, not quiet) end)
                    if not ok then logger.warn("Hush: contraction:", err) end
                end
                return found
            end
        end
    end
    pcall(function() -- "Who is this?" in the dictionary window (hushwho.lua, loaded when first needed)
        self.ui.dictionary:addToDictButtons{ id = "hush_who", text = "Who is this?",
            show_func = function(popup)
                local ok, wanted = pcall(function() return require("hushwho").wanted(self.ui, popup) end)
                return ok and wanted
            end,
            callback = function(popup) safe("who", function() require("hushwho").fromDictionary(self.ui, popup) end) end }
    end)
    -- When was this book last read? (Its settings file is written when a book is closed.)
    self._last_read = nil
    pcall(function()
        local sc = require("docsettings"):findSidecarFile(ui.document.file)
        self._last_read = sc and require("libs/libkoreader-lfs").attributes(sc, "modification")
    end)
    -- The end of a book shows Hush's "Finished" card instead of KOReader's menu.
    if ui.status and ui.status.onEndOfBook then
        local orig = ui.status.onEndOfBook
        ui.status.onEndOfBook = function(status, ...)
            if Kit.settings().book_cards == false or not ui.document then
                -- KOReader's own end-of-book menu; it marks the book as finished if this says so.
                G_reader_settings:saveSetting("end_document_auto_mark", Kit.settings().auto_finish ~= false)
                return orig(status, ...)
            end
            local quick = false
            pcall(function()
                quick = G_reader_settings:readSetting("lastfile") == require("ui/quickstart").quickstart_filename
            end)
            if quick then return orig(status, ...) end
            for _, w in ipairs(UIManager._window_stack) do
                if w.widget and w.widget.name == "hush_finished" then return true end
            end
            -- "Stay on this page" was chosen here: more taps on the last page don't bring the card back.
            if self._stay_at_end then return true end
            local props = ui.doc_props
            if props and Kit.isBroken(props.display_title) then
                UIManager:show(InfoMessage:new{ text = "The file of this book is damaged. Copy the book to the Kindle again." })
                return true
            end
            local ok = safe("finished card", function()
                if Kit.settings().auto_finish ~= false then status:markBook(true) end
                Overlays.Finished:new{ ui = ui, plugin = self }:show()
            end)
            if not ok then return orig(status, ...) end
            return true
        end
    end
    -- KOReader re-lays out a book quickly after a text change, then finishes it in the background and
    -- marks that with a small icon in the top-left corner of the page. Keep the speed, drop the icon.
    if ui.view and ui.view.flipping then ui.view.flipping.rolling_rendering_state_icons = {} end
    -- The sign of a bookmark: a solid black corner. (KOReader's is a thin outline of 3 mm that is easily missed.)
    -- KOReader keeps it inside the book's margin, as before.
    local ear = ui.view and ui.view.dogear
    if ear and ear.setupDogear and ear.vgroup then
        safe("bookmark sign", function()
            local setup = ear.setupDogear
            function ear.setupDogear(this, size)
                local before = this.icon
                setup(this, size)
                if this.icon ~= before then
                    this.icon = Kit.corner(this.dogear_size)
                    this.vgroup[2] = this.icon
                    this.vgroup:resetLayout()
                end
            end
            ear.dogear_max_size = Kit.S(48)
            ear:setupDogear()
        end)
    end
    -- Holding several words, or tapping a highlight: Hush's own small card (KOReader's window if that fails).
    for _, name in ipairs(ui.highlight and { "onShowHighlightMenu", "showHighlightDialog", "showHighlightNoteOrDialog" } or {}) do
        local orig = ui.highlight[name]
        ui.highlight[name] = function(this, index)
            local ok, shown = pcall(function() return require("hushmark").show(this, name, index) end)
            if ok and shown then return true end
            if not ok then logger.warn("Hush highlight card:", shown) end
            return orig(this, index)
        end
    end
    -- A tap on a link (footnote) or an existing highlight keeps KOReader's meaning.
    local function special(ges)
        if ui.link and ui.link.onTap and ui.link:onTap(nil, ges) then return true end
        if ui.highlight and ui.highlight.onTap and ui.highlight:onTap(nil, ges) then return true end
        return false
    end
    local function menu(ges)
        if ges and ges.ges == "tap" and special(ges) then return true end
        self:showReaderMenu()
        return true
    end
    -- One zone over the whole page; the layout (Reading settings) decides what each part does.
    -- It replaces KOReader's own tap zones (menus at the top/bottom edge, corner actions).
    local replaced = { "tap_forward", "tap_backward", "readermenu_tap", "readermenu_ext_tap",
        "readerconfigmenu_tap", "readerconfigmenu_ext_tap", "readerfooter_tap",
        "tap_top_left_corner", "tap_top_right_corner", "tap_left_bottom_corner", "tap_right_bottom_corner" }
    -- (As tall as KOReader's own swipe zones, or a swipe that begins a little lower opens KOReader's menu.)
    local top = { ratio_x = 0, ratio_y = 0, ratio_w = 1, ratio_h = 0.2 }
    local bottom = { ratio_x = 0, ratio_y = 0.8, ratio_w = 1, ratio_h = 0.2 }
    ui:registerTouchZones({
        {
            id = "hush_tap",
            ges = "tap",
            screen_zone = { ratio_x = 0, ratio_y = 0, ratio_w = 1, ratio_h = 1 },
            overrides = replaced,
            handler = function(ges)
                if special(ges) then return true end
                local action = self:tapAction(ges.pos)
                if action == "menu" then
                    self:showReaderMenu()
                elseif action == "bookmark" then
                    self:toggleBookmark()
                else
                    local step = action == "back" and -1 or 1
                    if ui.view and ui.view.inverse_reading_order then step = -step end
                    ui:handleEvent(Event:new("GotoViewRel", step))
                end
                return true
            end,
        },
        {
            -- A swipe at an angle: a long one is a page turn that went a little askew, a short one cleans the screen.
            id = "hush_swipe_askew",
            ges = "swipe",
            screen_zone = { ratio_x = 0, ratio_y = 0, ratio_w = 1, ratio_h = 1 },
            overrides = { "rolling_swipe", "paging_swipe" },
            handler = function(ges)
                local side = ges.direction and ges.direction:match("^%a%a%a%a%a(%a+)$") -- northwest -> west
                if not side then return false end
                if (ges.distance or 0) >= Screen:getWidth() * 0.25 then
                    local step = side == "west" and 1 or -1
                    if ui.view and ui.view.inverse_reading_order then step = -step end
                    ui:handleEvent(Event:new("GotoViewRel", step))
                else
                    UIManager:setDirty("all", "full")
                end
                return true
            end,
        },
        {
            id = "hush_swipe_top",
            ges = "swipe",
            screen_zone = top,
            overrides = { "readermenu_swipe", "readermenu_ext_swipe" },
            handler = function(ges) if ges.direction == "south" then return menu() end end,
        },
        {
            id = "hush_swipe_bottom",
            ges = "swipe",
            screen_zone = bottom,
            overrides = { "readerconfigmenu_swipe", "readerconfigmenu_ext_swipe" },
            handler = function(ges) if ges.direction == "north" then return menu() end end,
        },
        {
            id = "hush_pan_top",
            ges = "pan",
            screen_zone = top,
            overrides = { "readermenu_pan", "readermenu_ext_pan" },
            handler = function() return true end,
        },
        {
            id = "hush_pan_bottom",
            ges = "pan",
            screen_zone = bottom,
            overrides = { "readerconfigmenu_pan", "readerconfigmenu_ext_pan" },
            handler = function() return true end,
        },
    })
end

function Hush:showReaderMenu()
    Overlays.ReaderMenu:new{ ui = self.ui, plugin = self }:show()
end

function Hush:showTextPanel()
    Overlays.TextPanel:new{ ui = self.ui, plugin = self }:show()
end

function Hush:showFontPicker(back_to_text)
    Overlays.FontPicker:new{ ui = self.ui, plugin = self, back_to_text = back_to_text }:show()
end

function Hush:showNavPanel()
    Overlays.NavPanel:new{ ui = self.ui, plugin = self }:show()
end

function Hush:showNotesPanel()
    Overlays.NotesPanel:new{ ui = self.ui, plugin = self }:show()
end

function Hush:toggleBookmark(sure)
    local ui = self.ui
    -- Removing a bookmark also removes the note written on it: ask first.
    local note
    pcall(function()
        local i = ui.bookmark:getDogearBookmarkIndex(ui.bookmark:getCurrentPageNumber())
        note = i and ui.annotation.annotations[i].note
    end)
    if note and note ~= "" and not sure then
        Screens.confirm{ title = "Remove this bookmark?", text = "Your note on it is deleted too:\n\n" .. note,
            ok_text = "Remove bookmark", on_ok = function() self:toggleBookmark(true) end }
        return
    end
    local before = ui.annotation and ui.annotation.annotations and #ui.annotation.annotations
    ui:handleEvent(Event:new("ToggleBookmark"))
    local after = ui.annotation and ui.annotation.annotations and #ui.annotation.annotations
    local text = "Bookmark updated"
    if before and after then
        text = after > before and "Bookmark added" or "Bookmark removed"
    end
    UIManager:show(require("ui/widget/notification"):new{ text = text })
end

function Hush:onReaderReady()
    Hush.reader_ready = true
    Alive.open(self.ui)
    if G_reader_settings:has("hush_resume_book") then G_reader_settings:delSetting("hush_resume_book") end
    -- The first page is drawn after ReaderReady: keep the "opening" mark until it surely has been,
    -- so a book that crashes KOReader while drawing it is caught too.
    UIManager:scheduleIn(3, function()
        if G_reader_settings:has("hush_opening") then
            G_reader_settings:delSetting("hush_opening")
            G_reader_settings:flush()
        end
    end)
    safe("typography", self.firstRunTypography, self)
    UIManager:scheduleIn(1, function() safe("book cards", self.showOpeningCard, self) end)
    self:schedulePaint() -- after the page: both at once would make the page wait
    self:startClock()
    -- KOReader writes the reading statistics when a book closes, and once more right after, with nothing new.
    local st = self.ui.statistics
    if st and st.onSaveSettings and not st._hush_save then
        st._hush_save = st.onSaveSettings
        st.onSaveSettings = function(this, ...) if this.ui.document then return st._hush_save(this, ...) end end
    end
end

--- Just after a book opens: the tips the very first time, otherwise "Where you left off" after some time away.
function Hush:showOpeningCard()
    local ui = self.ui
    if not ui.document or ReaderUIInstance() ~= ui then return end
    local top = UIManager:getTopmostVisibleWidget()
    if top and top ~= ui then return end -- something else is already on screen
    local s = Kit.settings()
    if not s.tips_v1 then
        Overlays.Tips:new{ ui = ui, plugin = self }:show()
        return
    end
    if s.book_cards == false or not self._last_read then return end
    safe("where was I", require("hushrecap").show, self, os.time() - self._last_read)
end

--- On the first book opened with Hush, switch to Bookerly (the Kindle's reading font) when present.
function Hush:firstRunTypography()
    local s = Kit.settings()
    if s.typography_v1 or not self.ui.rolling then return end
    s.typography_v1 = true
    local faces = {}
    pcall(function() faces = require("document/credocument"):engineInit().getFontFaces() or {} end)
    for _, f in ipairs(faces) do
        if f == "Bookerly" then
            G_reader_settings:saveSetting("cre_font", f)
            if self.ui.font and self.ui.font.font_face ~= f then
                self.ui:handleEvent(Event:new("SetFont", f))
            end
            logger.info("Hush: default reading font set to", f)
            break
        end
    end
end

-- Hands-free pages (hushhandsfree.lua, read when first used) ---------------------------------------------
function Hush:handsFree()
    safe("hands-free", function() require("hushhandsfree").start(self) end)
end

function Hush:endHandsFree(why)
    if self._handsfree then safe("hands-free", self._handsfree.stop, self._handsfree, why) end
end

--- While pages turn by themselves, a touch pauses them and does nothing else.
function Hush:onGesture(ges)
    if self._handsfree then return self._handsfree:onGesture(ges) end
end

-- Strips ----------------------------------------------------------------------------------------------
function Hush:paintReaderStrips()
    local api = Kit.touchApi()
    if not api or not api.viewport or not self.ui.document or self._suspended then return end
    local mode = Kit.settings().strips or "full"
    if mode == "off" and not self._handsfree then
        safe("strips", function() api.paintStrip("top"); api.paintStrip("bottom") end)
        return
    end
    local ok, err = pcall(function()
        local page, total, chapter, left = Overlays.pageInfo(self.ui)
        local sign = self._handsfree and page < total and "Hands-free  \u{00B7}  tap to pause" or nil
        if mode == "off" then -- (nothing about the page, but this has to be said somewhere)
            api.paintStrip("top")
            api.paintStrip("bottom", sign)
            return
        end
        if mode == "minimal" then
            api.paintStrip("top")
            api.paintStrip("bottom", sign, nil, total > 0 and string.format("%d / %d", page, total) or nil)
            return
        end
        api.paintStrip("top", Kit.clock(), chapter, Kit.battery())
        local left_text = Overlays.chapterLeft(self.ui, left)
        if left and left <= 1 then left_text = require("hushpages").nextStrip(self.ui, page) or left_text end
        local pct = total > 0 and math.floor(page / total * 100 + 0.5) or 0
        api.paintStrip("bottom", sign or left_text, nil, string.format("%d / %d  \u{00B7}  %d%%", page, total, pct))
    end)
    if not ok then logger.warn("Hush: strip paint failed:", err) end
end

--- @param with_page true when a whole page is about to be drawn: the strips then go to the screen together with it.
-- (On their own just before it, they would hold up a page that is shown with a flash for half a second.)
function Hush:paintHomeStrips(with_page)
    local api = Kit.touchApi()
    if not api or not api.viewport or self._suspended then return end
    if self.ui.document then return self:paintReaderStrips() end
    if with_page then api.holdStrips(true) end
    safe("strips", function()
        api.paintStrip("top", Kit.clock(), nil, Kit.battery())
        api.paintStrip("bottom")
    end)
    if with_page then
        api.holdStrips(false)
        self._strips_fresh = true
        self:schedulePaint()
    end
end

function Hush:paintStrips()
    if self.ui.document then self:paintReaderStrips() else self:paintHomeStrips() end
end

function Hush:schedulePaint()
    if not self._paint_task then
        self._paint_task = function()
            self._paint_task_pending = false
            local api, fresh = Kit.touchApi(), self._strips_fresh
            self._strips_fresh = nil
            if fresh and api and api.flushStrips then api.flushStrips() else safe("strips", self.paintStrips, self) end
        end
    end
    if self._paint_task_pending then return end
    self._paint_task_pending = true
    UIManager:scheduleIn(0.15, self._paint_task)
end

function Hush:onPageUpdate(page)
    -- (KOReader also sends this for the page that is already there, for example at the end of a book.)
    local moved = math.abs((tonumber(page) or 0) - (tonumber(self._page) or 0))
    self._page = page
    if moved > 0 then self._stay_at_end = nil end
    if moved > 0 and self._handsfree then self._handsfree:onPageUpdate() end
    -- For the menu's "Back to where you were": how many pages ago was the last jump?
    local jumps = self.ui.link and self.ui.link.location_stack and #self.ui.link.location_stack or 0
    local before = self._jumps or 0
    if moved > 0 or jumps < before then
        self._jumps = jumps
        self._since_jump = jumps > before and moved > 1 and 0  -- just now
            or jumps ~= before and 1000                        -- the way back was taken, or a search was called off
            or (self._since_jump or 1000) + 1
    end
    local api = Kit.touchApi()
    if api and api.pageTurn and self.ui.document and not self._suspended then
        -- The strips are drawn now and go out with the page, in one refresh.
        api.pageTurn()
        api.holdStrips(true)
        self:paintReaderStrips()
        api.holdStrips(false)
        self._strips_fresh = true -- (nothing new to write: only see to it that they really got onto the screen)
    end
    Alive.placeChanged()
    self:schedulePaint()
end
function Hush:onPosUpdate()
    Alive.placeChanged()
    self:schedulePaint()
end
function Hush:onUpdatePos() self:schedulePaint() end
-- The full refresh after a night-mode switch already covers the strips (2-hush-touch.lua); repaint their text too.
function Hush:onToggleNightMode() self:schedulePaint() end
function Hush:onSetNightMode() self:schedulePaint() end

function Hush:startClock()
    self:stopClock()
    self._clock = function()
        UIManager:scheduleIn(60 - os.date("*t").sec, self._clock) -- first, so one bad paint can't stop the clock
        safe("clock", self.paintStrips, self)
    end
    UIManager:scheduleIn(60 - os.date("*t").sec, self._clock)
end

function Hush:stopClock()
    if self._clock then UIManager:unschedule(self._clock) end
    if self._paint_task then UIManager:unschedule(self._paint_task); self._paint_task_pending = false end
end

function Hush:onSuspend()
    self._suspended = true
    if self._transfer_restart then UIManager:unschedule(self._transfer_restart) end
    self:endHandsFree("sleep")
    -- Words still being dragged over are let go: the first tap after waking should turn the page. Not under a card
    -- or a dictionary window, which still need them.
    local h = self.ui.highlight
    local top
    for i = #UIManager._window_stack, 1, -1 do -- (a short notice over the page doesn't count)
        top = UIManager._window_stack[i].widget
        if not top.toast and not top.invisible then break end
    end
    if h and h.hold_pos and top == self.ui then
        safe("selection", function() h:_resetHoldTimer(true); h:clear() end)
    end
    self:stopClock()
    safe("where was I", function() require("hushrecap").sleep(self) end)
    if package.loaded.hushwho then safe("who", package.loaded.hushwho.cancel) end
    USB.onSleep()
    Net.forget()
    safe("transfer stop", Transfer.Server.stop)
    local api = Kit.touchApi()
    if api and api.sleep then safe("touch sleep", api.sleep) end
    if api and api.viewport then
        safe("strips", function()
            api.paintStrip("top")
            api.paintStrip("bottom")
        end)
    end
end

function Hush:onResume()
    self._suspended = false
    local api = Kit.touchApi()
    if api and api.wake then safe("touch wake", api.wake) end
    safe("where was I", function() require("hushrecap").wake(self, USB.computer()) end)
    USB.onWake()
    safe("strips", self.paintStrips, self)
    self:startClock()
    -- The Wi-Fi page stays open over sleep, but its server was stopped: start it again.
    for _, w in ipairs(UIManager._window_stack) do
        local page = w.widget
        if page and page.name == "hush_transfer" and not page._closed and not page.stopped and page.start then
            -- (Not at once: the Kindle needs some seconds to join the Wi-Fi again.)
            self._transfer_restart = function() if not page._closed then safe("transfer restart", page.start, page) end end
            UIManager:scheduleIn(6, self._transfer_restart)
        end
    end
end

function Hush:onCharging()
    if self._suspended or Screen.screen_saver_mode or Device.screen_saver_mode then return end -- (USB.onWake looks)
    safe("where was I", function() require("hushrecap").cable(self) end)
    safe("usb prompt", USB.onCharging)
    self:schedulePaint()
end

function Hush:onNotCharging()
    safe("usb prompt", USB.onNotCharging)
    self:schedulePaint()
end

--- A new highlight, note or bookmark is written to the disk at once, not only when the book is closed.
function Hush:onAnnotationsModified() Alive.notesChanged() end

function Hush:onNetworkConnected() Net.connected() end

--- KOReader saves everything (sleep, exit, now and then): keep the touch log too.
function Hush:onFlushSettings()
    local api = Kit.touchApi()
    if api and api.flushLog then api.flushLog() end
end

function Hush:onCloseWidget()
    self:stopClock()
    if not self.ui.document and G_reader_settings:has("hush_home_starting") then
        G_reader_settings:delSetting("hush_home_starting") -- a clean exit is not a crash
        G_reader_settings:flush()
    end
end

function Hush:onCloseDocument()
    Alive.open(nil) -- (KOReader saves everything now)
    self:endHandsFree("leave")
    self:stopClock()
    safe("where was I", function() require("hushrecap").close(self) end)
    if self.ui.document and self.ui.document.file then
        Kit.refresh(self.ui.document.file)
    end
    Kit.dropStats()
end

return Hush
