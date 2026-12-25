--[[
Hush kit: shared look (sizes, fonts, buttons, cards, tab bar) and data (library index, covers, reading stats).
Everything is sized relative to a 1072 px wide screen, so it lays out the same in the emulator and on the PW4.

Speed notes:
  * The library index (koreader/hush/library.lua) keeps each book's title, author, series and progress.
    A book is only re-read when its file or its reading-data file changed, so Home and Library open
    without parsing every book's sidecar or querying the cover database.
  * Covers are scaled once per size and kept in a small cache.
  * The folder scan is reused for a short while, so switching tabs does not walk the disk again.
]]

local Blitbuffer = require("ffi/blitbuffer")
local Button = require("ui/widget/button")
local CenterContainer = require("ui/widget/container/centercontainer")
local DataStorage = require("datastorage")
local Device = require("device")
local DocSettings = require("docsettings")
local DocumentRegistry = require("document/documentregistry")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local ImageWidget = require("ui/widget/imagewidget")
local LeftContainer = require("ui/widget/container/leftcontainer")
local LineWidget = require("ui/widget/linewidget")
local OverlapGroup = require("ui/widget/overlapgroup")
local ProgressWidget = require("ui/widget/progresswidget")
local TextBoxWidget = require("ui/widget/textboxwidget")
local TextWidget = require("ui/widget/textwidget")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local Widget = require("ui/widget/widget")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local util = require("util")

local Screen = Device.screen

local Kit = {}

-- Sizes --------------------------------------------------------------------------------------------
function Kit.W() return Screen:getWidth() end
function Kit.H() return Screen:getHeight() end
--- Pixels on a 1072 px wide reference screen, scaled to this screen.
function Kit.S(n) return math.floor(n * Screen:getWidth() / 1072 + 0.5) end
local S = Kit.S

Kit.BLACK = Blitbuffer.COLOR_BLACK
Kit.WHITE = Blitbuffer.COLOR_WHITE
Kit.GRAY = Blitbuffer.COLOR_GRAY_5      -- secondary text
Kit.LIGHT = Blitbuffer.COLOR_GRAY_E     -- fills
Kit.LINE = Blitbuffer.COLOR_GRAY_B      -- separators

-- Fonts (KOReader size units; about 1.8 px each on this screen)
local faces = {}
function Kit.face(kind, size)
    local file = ({
        sans = "NotoSans-Regular.ttf",
        bold = "NotoSans-Bold.ttf",
        serif = "NotoSerif-Regular.ttf",
        serifbold = "NotoSerif-Bold.ttf",
    })[kind] or kind
    local key = file .. size
    if not faces[key] then
        faces[key] = Font:getFace(file, size) or Font:getFace("cfont", size)
    end
    return faces[key]
end

-- Building blocks ----------------------------------------------------------------------------------
function Kit.vspace(n) return VerticalSpan:new{ width = S(n) } end
function Kit.hspace(n) return HorizontalSpan:new{ width = S(n) } end

--- Text block. opts: text, size, kind (sans/bold/serif/serifbold or a font file), width, gray, align, lines
function Kit.text(opts)
    local face = opts.face or Kit.face(opts.kind or "sans", opts.size or 20)
    local color = opts.color or (opts.gray and Kit.GRAY or Kit.BLACK)
    if opts.width then
        return TextBoxWidget:new{
            text = opts.text or "",
            face = face,
            width = opts.width,
            alignment = opts.align or "left",
            fgcolor = color,
            height = opts.lines and (opts.lines * math.floor(face.size * 1.35)) or nil,
            height_adjust = opts.lines and true or nil,
            height_overflow_show_ellipsis = opts.lines and true or nil,
        }
    end
    return TextWidget:new{ text = opts.text or "", face = face, fgcolor = color, max_width = opts.max_width }
end

--- Appends `bottom` to the VerticalGroup `vg` so that it ends exactly `total_h` px below the group's top.
function Kit.pinBottom(vg, total_h, bottom, min_gap)
    vg._size = nil -- may have been measured before its last children were added
    local used = vg:getSize().h
    local avail = total_h - used - bottom:getSize().h
    table.insert(vg, VerticalSpan:new{ width = math.max(S(min_gap or 16), avail) })
    table.insert(vg, bottom)
    vg._size = nil -- VerticalGroup caches its layout; children were added after it was measured
    return vg
end

--- Separator colour. The Kindle inverts the whole panel in dark mode, where light grays turn into
--- near-black lines that vanish, so lines get darker then.
function Kit.lineColor()
    return G_reader_settings:isTrue("night_mode") and Blitbuffer.COLOR_GRAY_7 or Kit.LINE
end

function Kit.line(width, thick, color)
    return LineWidget:new{
        dimen = Geom:new{ w = width, h = thick or S(2) },
        background = color or Kit.lineColor(),
    }
end

--- Big rounded button. opts: text, callback, width, height, size, enabled, hold_callback, bold, thick,
--- primary (black with white text: the one main action on a screen)
function Kit.button(opts)
    local b = Button:new{
        text = opts.text,
        text_func = opts.text_func,
        callback = opts.callback,
        hold_callback = opts.hold_callback,
        enabled = opts.enabled ~= false,
        width = opts.width,
        height = opts.height or S(104),
        radius = S(16),
        bordersize = opts.thick and S(4) or S(2),
        padding = S(6),
        text_font_face = opts.bold == false and "NotoSans-Regular.ttf" or "NotoSans-Bold.ttf",
        text_font_size = opts.size or 19,
        text_font_bold = false,
        background = opts.primary and Kit.BLACK or nil,
        -- (KOReader sets a long text in two lines, but always in black)
        avoid_text_truncation = not opts.primary,
        show_parent = opts.show_parent,
    }
    if opts.primary and b.label_widget then
        b.label_widget.fgcolor = Kit.WHITE
    elseif opts.enabled == false and b.frame then
        b.frame.color = Blitbuffer.COLOR_GRAY_B -- a disabled button should not look like a live one
    end
    return b
end

local function box(w, h, inner, background, border, radius)
    return FrameContainer:new{
        background = background, color = Kit.BLACK, bordersize = border, radius = radius, padding = 0, margin = 0,
        CenterContainer:new{ dimen = Geom:new{ w = w - 2 * border, h = h - 2 * border }, inner },
    }
end
Kit.box = box

--- An on/off switch, as phones have it. The side of the knob, the fill and the word next to it all say the same:
--- one glance is enough, in night mode and on a page with faint marks too.
function Kit.switch(on, small)
    local w, h, border, gap = small and S(74) or S(84), small and S(32) or S(38), S(3), small and S(4) or S(5)
    local knob_w = h - 2 * border - 2 * gap
    local free = w - 2 * border - 2 * gap - knob_w
    local knob = box(knob_w, knob_w, VerticalSpan:new{ width = 0 }, on and Kit.WHITE or Kit.BLACK, 0, math.floor(knob_w / 2))
    local word = Kit.text{ text = on and "On" or "Off", kind = "bold", size = small and 16 or 17 }
    local other = Kit.text{ text = on and "Off" or "On", kind = "bold", size = small and 16 or 17 }
    local word_w = math.max(word:getSize().w, other:getSize().w) -- (the switch itself must not move when it is tapped)
    other:free()
    return HorizontalGroup:new{
        align = "center",
        box(w, h, HorizontalGroup:new{
            HorizontalSpan:new{ width = on and free or 0 }, knob, HorizontalSpan:new{ width = on and 0 or free },
        }, on and Kit.BLACK or Kit.WHITE, border, math.floor(h / 2)),
        HorizontalSpan:new{ width = S(10) },
        LeftContainer:new{ dimen = Geom:new{ w = word_w, h = h }, word },
    }
end

--- A row of equal-width big buttons filling `width`. items: list of button opts (text, callback...)
function Kit.buttonRow(items, width, gap, height, show_parent)
    gap = gap or S(20)
    local n = #items
    local bw = math.floor((width - gap * (n - 1)) / n)
    local row = HorizontalGroup:new{ align = "center" }
    for i, it in ipairs(items) do
        it.width = it.width or bw
        it.height = it.height or height
        it.show_parent = it.show_parent or show_parent
        table.insert(row, Kit.button(it))
        if i < n then
            table.insert(row, HorizontalSpan:new{ width = gap })
        end
    end
    return row
end

--- Rounded card around a widget.
--- opts.width / opts.height make the card at least that big. (FrameContainer paints at a fixed size
--- but reports only its content's size, which breaks layout and tap areas; this card reports both.)
function Kit.card(widget, opts)
    opts = opts or {}
    local f = FrameContainer:new{
        widget,
        background = Kit.WHITE,
        bordersize = opts.border or S(3),
        radius = opts.radius or S(24),
        padding = opts.padding or S(28),
        padding_left = opts.pad_h,
        padding_right = opts.pad_h,
        margin = 0,
    }
    if opts.width or opts.height then
        local natural = FrameContainer.getSize(f)
        local w = math.max(opts.width or 0, natural.w)
        local h = math.max(opts.height or 0, natural.h)
        f.width, f.height = w, h
        f.getSize = function(this)
            FrameContainer.getSize(this) -- sets the padding fields paintTo needs
            return Geom:new{ w = w, h = h }
        end
    end
    return f
end

--- A solid rectangle (bars, swatches) that reports its real size.
function Kit.block(w, h, color)
    return LineWidget:new{ dimen = Geom:new{ w = w, h = h }, background = color or Kit.BLACK }
end

--- A folded page corner, the sign of a bookmark: a solid triangle in the top right corner.
local Corner = Widget:extend{ size = 0 }
function Corner:getSize() return Geom:new{ w = self.size, h = self.size } end
function Corner:paintTo(bb, x, y)
    self.dimen = Geom:new{ x = x, y = y, w = self.size, h = self.size }
    for i = 0, self.size - 1 do bb:paintRect(x + i, y + i, self.size - i, 1, Kit.BLACK) end
end
function Kit.corner(size) return Corner:new{ size = size } end

function Kit.progress(width, pct, height)
    return ProgressWidget:new{
        width = width,
        height = height or S(12),
        percentage = math.max(0, math.min(1, pct or 0)),
        margin_h = 0,
        margin_v = 0,
        radius = S(6),
        -- An outlined white track with a black fill reads the same in light and dark mode
        -- (a light-gray track turns near-black under the Kindle's night inversion and disappears).
        bordersize = S(2),
        bordercolor = Blitbuffer.COLOR_GRAY_7,
        bgcolor = Kit.WHITE,
        fillcolor = (pct or 0) > 0 and Kit.BLACK or Kit.WHITE, -- (at zero KOReader still draws a few pixels)
    }
end

--- Row with `left` at the left edge and `right` at the right edge of `width`.
function Kit.spread(width, left, right, height)
    local h = height or math.max(left and left:getSize().h or 0, right and right:getSize().h or 0)
    local g = OverlapGroup:new{ dimen = Geom:new{ w = width, h = h } }
    if left then
        table.insert(g, CenterContainer:new{ dimen = Geom:new{ w = left:getSize().w, h = h }, left })
    end
    if right then
        local rc = CenterContainer:new{ dimen = Geom:new{ w = right:getSize().w, h = h }, right }
        rc.overlap_align = "right"
        table.insert(g, rc)
    end
    return g
end

--- Page header: big title on the left, small buttons on the right. buttons: list of button opts.
function Kit.header(title, width, buttons, show_parent, subtitle)
    local right
    if buttons and #buttons > 0 then
        right = HorizontalGroup:new{ align = "center" }
        for i, b in ipairs(buttons) do
            b.width = b.width or S(170)
            b.height = b.height or S(80)
            b.size = b.size or 17
            b.show_parent = show_parent
            table.insert(right, b.widget or Kit.button(b))
            if i < #buttons then table.insert(right, Kit.hspace(buttons.gap or 16)) end
        end
    end
    local right_w = right and right:getSize().w or 0
    local left = Kit.text{ text = title, kind = "bold", size = 30, max_width = width - right_w - S(24) }
    if subtitle and subtitle ~= "" then
        left = VerticalGroup:new{ align = "left", left,
            Kit.text{ text = subtitle, size = 15, gray = true, max_width = width - right_w - S(24) } }
    end
    return Kit.spread(width, left, right, math.max(S(80), left:getSize().h))
end

-- Books ---------------------------------------------------------------------------------------------
local SKIP_DIRS = { ["dictionaries"] = true, ["Downloads"] = true }
local SKIP_FILES = { ["My Clippings.txt"] = true, ["JAILBROKEN.txt"] = true }

function Kit.homeDir()
    return G_reader_settings:readSetting("home_dir") or Device.home_dir or "/mnt/us/documents"
end

--- KOReader's title for a file it could not read (a copy that was cut off).
function Kit.isBroken(title) return tostring(title):find("^ERROR:") ~= nil end

local function looksLikeJunkTitle(t)
    if not t or t == "" then return true end
    if t:match("^Microsoft Word") or t:match("%.docx?$") or t:match("%.rtf$") or t:match("%.pdf$") then
        return true
    end
    if t:lower() == "unknown" or t:lower() == "untitled" then return true end
    if Kit.isBroken(t) then return true end
    return false
end

local function fromFilename(path)
    local _, name = util.splitFilePathName(path)
    local stem = name:gsub("%.[^.]+$", "")
    local title, author = stem:match("^(.-)%s+%-%s+(.+)$")
    if title then
        return title, author
    end
    return (stem:gsub("_", " ")), nil
end

local bim, bim_tried
--- CoverBrowser's book info cache (titles, authors, covers), if available.
function Kit.bookInfoManager()
    if bim_tried then return bim end
    bim_tried = true
    local ok, mod = pcall(require, "bookinfomanager")
    if not ok then
        local saved = package.path
        for _, dir in ipairs({ "plugins/coverbrowser.koplugin", DataStorage:getDataDir() .. "/plugins/coverbrowser.koplugin" }) do
            if lfs.attributes(dir .. "/bookinfomanager.lua", "mode") == "file" then
                package.path = dir .. "/?.lua;" .. saved
                ok, mod = pcall(require, "bookinfomanager")
                package.path = saved
                if ok then break end
            end
        end
    end
    if ok then
        bim = mod
    else
        logger.warn("Hush: no CoverBrowser book info cache:", mod)
    end
    return bim
end

-- Library index, kept on disk between runs ---------------------------------------------------------
local INDEX_VERSION = 3
local index, index_dirty, index_save_pending
local function indexPath() return DataStorage:getDataDir() .. "/hush/library.lua" end

local function loadIndex()
    if index then return index end
    index = {}
    local p = indexPath()
    if lfs.attributes(p, "mode") == "file" then
        local ok, t = pcall(dofile, p)
        if ok and type(t) == "table" and t.v == INDEX_VERSION and type(t.books) == "table" then
            index = t.books
        end
    end
    return index
end

function Kit.saveIndex()
    index_save_pending = false
    if not index_dirty or not index then return end
    index_dirty = false
    lfs.mkdir(DataStorage:getDataDir() .. "/hush")
    local p = indexPath()
    local f = io.open(p .. ".tmp", "w")
    if not f then return end
    local wrote = f:write("return ", require("dump")({ v = INDEX_VERSION, books = index }), "\n")
    local closed = f:close()
    if wrote and closed then
        os.rename(p .. ".tmp", p)
    else
        os.remove(p .. ".tmp") -- disk full: keep the last good index
        index_dirty = true
    end
end

local function scheduleIndexSave()
    if index_save_pending then return end
    index_save_pending = true
    require("ui/uimanager"):scheduleIn(3, Kit.saveIndex)
end

local function sidecarMtime(path)
    local ok, sc = pcall(DocSettings.findSidecarFile, DocSettings, path)
    if ok and sc then
        return lfs.attributes(sc, "modification") or 0, sc
    end
    return 0
end

local COVER_OK, COVER_NEEDED, COVER_NONE = 1, 0, 2
Kit.COVER_W, Kit.COVER_H = 340, 510 -- largest cover drawn (reference px)

--- Reads everything we show about a book (slow path: sidecar + cover database).
local function computeRecord(path, attr, smtime, has_sidecar)
    local rec = { m = attr.modification or 0, s = smtime, sz = attr.size or 0, cv = COVER_NEEDED }
    local fn_title, fn_author = fromFilename(path)
    local title, author
    local B = Kit.bookInfoManager()
    if B then
        local ok, bi = pcall(B.getBookInfo, B, path, false)
        if ok and bi and bi.filesize and attr.size and tonumber(bi.filesize) ~= attr.size then
            pcall(B.deleteBookInfo, B, path) -- another file under the same name: read it afresh
            bi = nil
        end
        if ok and bi then
            if bi.has_meta then
                title, author = bi.title, bi.authors
                rec.se = bi.series
                rec.si = bi.series_index
                rec.pg = bi.pages
                rec.i = true
            end
            if bi.unsupported then
                rec.i, rec.cv = true, COVER_NONE
            elseif bi.ignore_cover or not bi.has_cover then
                rec.cv = bi.has_meta and COVER_NONE or COVER_NEEDED
            else
                rec.cv = COVER_OK
                local want_w, want_h = S(Kit.COVER_W), S(Kit.COVER_H)
                local ow, oh = (bi.cover_sizetag or ""):match("^(%d+)x(%d+)$")
                ow, oh = tonumber(ow), tonumber(oh)
                if bi.cover_w and bi.cover_h and bi.cover_w < want_w * 0.9 and bi.cover_h < want_h * 0.9
                        and ow and oh and (ow > bi.cover_w or oh > bi.cover_h) then
                    rec.cv = COVER_NEEDED -- cached too small for the big cover on Home
                end
            end
        end
    else
        rec.i = true
        rec.cv = COVER_NONE
    end
    if has_sidecar then
        local ok, ds = pcall(DocSettings.open, DocSettings, path)
        if ok and ds then
            rec.p = ds:readSetting("percent_finished")
            local summary = ds:readSetting("summary")
            rec.st = summary and summary.status
            local props = ds:readSetting("doc_props")
            if (not title or title == "") and props then
                title, author = props.title, props.authors
                rec.se = rec.se or props.series
                rec.si = rec.si or props.series_index
            end
            rec.pg = rec.pg or ds:readSetting("doc_pages")
        end
    end
    if looksLikeJunkTitle(title) then
        title, author = fn_title, fn_author or author
    end
    if author then
        author = author:gsub("\n", "; ") -- (a comma belongs to names like "Le Guin, Ursula K.")
        if author:lower() == (title or ""):lower() then author = fn_author end
    end
    rec.t = title or fn_title
    rec.a = author or fn_author or ""
    if rec.se == "" then rec.se = nil end
    return rec
end

local info_cache = {} -- path -> book (valid until Kit.forget / Kit.refresh)

--- Book record for a file: { path, title, author, series, series_index, pct, status, mtime, size, ext, last_read }
function Kit.book(path)
    local b = info_cache[path]
    if b then return b end
    local attr = lfs.attributes(path) or {}
    local smtime, sc = sidecarMtime(path)
    local idx = loadIndex()
    local rec = idx[path]
    if not (rec and rec.m == (attr.modification or 0) and rec.s == smtime and rec.sz == (attr.size or 0)) then
        rec = computeRecord(path, attr, smtime, sc ~= nil)
        idx[path] = rec
        index_dirty = true
        scheduleIndexSave()
    end
    b = {
        path = path,
        title = rec.t,
        author = rec.a or "",
        series = rec.se,
        series_index = rec.si,
        pages = rec.pg,
        pct = rec.p,
        status = rec.st,
        mtime = attr.modification or 0,
        size = attr.size or 0,
        ext = (path:match("%.([^./]+)$") or ""):lower(),
        indexed = rec.i,
        cover_state = rec.cv,
    }
    info_cache[path] = b
    return b
end

local scan_cache

-- Goes up whenever something about the books changes, so that a page can tell whether it is still right.
Kit.version = 0
function Kit.touch() Kit.version = Kit.version + 1 end

-- Covers scaled for the screen, by "path|WxH" (see Kit.scaledCover).
local scaled, scaled_order = {}, {}
local function dropScaled(path)
    for i = #scaled_order, 1, -1 do
        local k = scaled_order[i]
        if k:sub(1, #path + 1) == path .. "|" then
            scaled[k] = nil
            table.remove(scaled_order, i)
        end
    end
end

--- Drops what we know about one book (or all books) so it is read again.
function Kit.forget(path)
    Kit.touch()
    if path then
        info_cache[path] = nil
        dropScaled(path)
        if index and index[path] then index[path] = nil; index_dirty = true; scheduleIndexSave() end
    else
        info_cache = {}
        scan_cache = nil
    end
    Kit.dropStats()
end

--- Forget only the in-memory copy (the on-disk index revalidates itself by file times).
function Kit.refresh(path)
    Kit.touch()
    if path then info_cache[path] = nil else info_cache = {}; scan_cache = nil end
end

function Kit.state(b)
    if b.status == "complete" then return "finished" end
    if b.pct and b.pct > 0 then return "reading" end
    return "unread"
end

--- "34%" / "New" / "Finished"
function Kit.statusText(b)
    if b.status == "complete" then return "Finished" end
    if b.pct and b.pct > 0 then
        return string.format("%d%%", math.floor(b.pct * 100 + 0.5))
    end
    return "New"
end

local function scanDir(dir, depth, out)
    local ok, iter, obj = pcall(lfs.dir, dir)
    if not ok then return end
    for name in iter, obj do
        if name ~= "." and name ~= ".." and name:sub(1, 1) ~= "." then
            local path = dir .. "/" .. name
            local mode = lfs.attributes(path, "mode")
            if mode == "directory" then
                if depth > 0 and not SKIP_DIRS[name] and not name:match("%.sdr$") then
                    scanDir(path, depth - 1, out)
                end
            elseif mode == "file" and not SKIP_FILES[name] and DocumentRegistry:hasProvider(path) then
                table.insert(out, path)
            end
        end
    end
end

local SCAN_TTL = 600
--- Books may arrive in any folder at any time from now on (Calibre is connected): look again each time.
function Kit.expectBooks() SCAN_TTL = 0; scan_cache = nil end
function Kit.expectingBooks() return SCAN_TTL == 0 end

--- All book files under the home folder. The scan is reused until the folder changes; whatever adds books
-- further down (a Wi-Fi transfer, a catalog download) calls Kit.refresh() or Kit.expectBooks().
function Kit.bookPaths()
    local home = Kit.homeDir()
    local dm = lfs.attributes(home, "modification")
    local now = os.time()
    if not scan_cache or scan_cache.home ~= home or scan_cache.dm ~= dm or now - scan_cache.at > SCAN_TTL then
        local paths = {}
        scanDir(home, 3, paths)
        scan_cache = { home = home, dm = dm, at = now, paths = paths }
        -- Drop index entries for books that are gone
        local idx = loadIndex()
        local present = {}
        for _, p in ipairs(paths) do present[p] = true end
        for p in pairs(idx) do
            if not present[p] and p:sub(1, #home) == home then idx[p] = nil; index_dirty = true end
        end
        if index_dirty then scheduleIndexSave() end
    end
    return scan_cache.paths
end

--- All books under the home folder.
function Kit.allBooks()
    local paths = Kit.bookPaths()
    local last_read = {}
    local ok, ReadHistory = pcall(require, "readhistory")
    if ok and ReadHistory.hist then
        for _, h in ipairs(ReadHistory.hist) do
            last_read[h.file] = h.time
        end
    end
    local books = {}
    for _, p in ipairs(paths) do
        local b = Kit.book(p)
        b.last_read = last_read[p]
        table.insert(books, b)
    end
    return books
end

-- Letters a reader may type instead of the exact ones: "emile" finds "\u{C9}mile", "ender's" finds "Ender\u{2019}s".
local PLAIN = {}
for plain, letters in pairs({
    a = "\u{E0}\u{E1}\u{E2}\u{E3}\u{E4}\u{E5}\u{101}\u{103}\u{105}", ae = "\u{E6}", c = "\u{E7}\u{107}\u{10D}", d = "\u{10F}\u{111}\u{F0}",
    e = "\u{E8}\u{E9}\u{EA}\u{EB}\u{113}\u{117}\u{119}\u{11B}", g = "\u{11F}", i = "\u{EC}\u{ED}\u{EE}\u{EF}\u{12B}\u{131}", l = "\u{142}",
    n = "\u{F1}\u{144}\u{148}", o = "\u{F2}\u{F3}\u{F4}\u{F5}\u{F6}\u{F8}\u{14D}\u{151}", oe = "\u{153}", r = "\u{159}",
    s = "\u{15B}\u{15F}\u{161}\u{219}", ss = "\u{DF}", t = "\u{165}\u{21B}", u = "\u{F9}\u{FA}\u{FB}\u{FC}\u{16B}\u{16F}\u{171}",
    y = "\u{FD}\u{FF}", z = "\u{17A}\u{17C}\u{17E}", ["'"] = "\u{2018}\u{2019}\u{2BC}", ['"'] = "\u{201C}\u{201D}",
    ["-"] = "\u{2010}\u{2011}\u{2013}\u{2014}",
}) do
    for ch in letters:gmatch("[\194-\244][\128-\191]*") do PLAIN[ch] = plain end
end
local utf8_lower
local function plainText(text)
    text = text or ""
    if not text:find("[\128-\255]") then return text:lower() end
    if utf8_lower == nil then
        local ok, U = pcall(require, "ffi/utf8proc")
        utf8_lower = ok and U.lowercase or false
    end
    if utf8_lower then
        local ok, low = pcall(utf8_lower, text)
        text = ok and low or text
    end
    return (text:lower():gsub("[\194-\244][\128-\191]*", PLAIN))
end

-- What a name is sorted by: no accents, no capitals, numbers by their value ("Chapter 2" before "Chapter 10").
local sort_keys = {} -- made once per name: sorting asks again and again
local function sortKey(s)
    s = s or ""
    local k = sort_keys[s]
    if not k then
        k = plainText(s):gsub("%d+", function(n)
            n = n:match("^0*(%d+)$")
            return ("0"):rep(8 - #n) .. n
        end)
        sort_keys[s] = k
    end
    return k
end

Kit.SORTS = {
    { "recent", "Recent" }, { "title", "Title" }, { "author", "Author" }, { "progress", "Progress" }, { "added", "Date added" }, { "size", "File size" },
}

function Kit.sortBooks(books, how)
    local function byTitle(a, b)
        local x, y = sortKey(a.title), sortKey(b.title)
        if x ~= y then return x < y end
        return (a.path or "") < (b.path or "") -- same name: the same order every time
    end
    if how == "title" then
        table.sort(books, byTitle)
    elseif how == "author" then
        table.sort(books, function(a, b)
            local x, y = sortKey(a.author), sortKey(b.author)
            if x == y then return byTitle(a, b) end
            if x == "" or y == "" then return y == "" end -- no author: at the end
            return x < y
        end)
    elseif how == "progress" then
        local function rank(b)
            if b.status == "complete" then return 2 end
            return 1 - (b.pct or 0)
        end
        table.sort(books, function(a, b)
            local ra, rb = rank(a), rank(b)
            if ra ~= rb then return ra < rb end
            return byTitle(a, b)
        end)
    elseif how == "size" then
        table.sort(books, function(a, b)
            if a.size ~= b.size then return a.size > b.size end
            return byTitle(a, b)
        end)
    elseif how == "added" then
        table.sort(books, function(a, b)
            if a.mtime ~= b.mtime then return (a.mtime or 0) > (b.mtime or 0) end
            return byTitle(a, b)
        end)
    elseif how == "series" then
        table.sort(books, function(a, b)
            local ia, ib = tonumber(a.series_index) or 0, tonumber(b.series_index) or 0
            if ia ~= ib then return ia < ib end
            return byTitle(a, b)
        end)
    else -- recent: last opened first, then newest files
        table.sort(books, function(a, b)
            if (a.last_read ~= nil) ~= (b.last_read ~= nil) then return a.last_read ~= nil end
            if a.last_read and b.last_read and a.last_read ~= b.last_read then return a.last_read > b.last_read end
            if a.mtime ~= b.mtime then return a.mtime > b.mtime end
            return byTitle(a, b)
        end)
    end
    return books
end

Kit.FILTERS = { { "all", "All books" }, { "reading", "Reading" }, { "unread", "Unread" }, { "finished", "Finished" } }

--- Books matching a filter ("all"/"reading"/"unread"/"finished") and an optional search text.
function Kit.filterBooks(books, filter, query)
    local out = {}
    local q = query and query ~= "" and plainText(query) or nil
    for _, b in ipairs(books) do
        local keep = filter == nil or filter == "all" or Kit.state(b) == filter
        if keep and q then
            keep = plainText(b.title):find(q, 1, true) or plainText(b.author):find(q, 1, true)
                or plainText(b.series):find(q, 1, true) or plainText(b.path:match("[^/]+$")):find(q, 1, true)
        end
        if keep then table.insert(out, b) end
    end
    return out
end

--- Groups: list of { name, books } by "author" or "series", sorted by name.
function Kit.groupBooks(books, by)
    local map, list = {}, {}
    for _, b in ipairs(books) do
        local keys, nameless = {}, nil
        if by == "author" then
            for a in (b.author or ""):gmatch("[^;]+") do
                a = util.trim(a)
                if a ~= "" then table.insert(keys, a) end
            end
            if #keys == 0 then keys = { "Unknown author" }; nameless = true end
        elseif by == "series" then
            if b.series and b.series ~= "" then keys = { b.series } end
        end
        for _, k in ipairs(keys) do
            if not map[k] then
                map[k] = { name = k, books = {}, last = nameless }
                table.insert(list, map[k])
            end
            table.insert(map[k].books, b)
        end
    end
    table.sort(list, function(a, b)
        if a.last ~= b.last then return b.last == true end
        local x, y = sortKey(a.name), sortKey(b.name)
        if x ~= y then return x < y end
        return a.name < b.name
    end)
    return list
end

--- The book to continue: KOReader's last opened file, if it still exists.
function Kit.currentBookPath()
    local f = G_reader_settings:readSetting("lastfile")
    if f and lfs.attributes(f, "mode") == "file" then
        return f
    end
    -- That book is gone: the one read before it.
    local ok, history = pcall(require, "readhistory")
    for _, h in ipairs(ok and history.hist or {}) do
        if h.file and lfs.attributes(h.file, "mode") == "file" then return h.file end
    end
end

--- Full metadata for the details page (description etc.), straight from the cover database.
function Kit.bookDetails(b)
    local B = Kit.bookInfoManager()
    if not B then return {} end
    local ok, bi = pcall(B.getBookInfo, B, b.path, false)
    return ok and bi or {}
end

-- Covers ----------------------------------------------------------------------------------------------
local SCALED_MAX = 60

--- The book's cover scaled to fit w x h (cached), or nil when it has none.
function Kit.scaledCover(book, w, h)
    if book.cover_state == COVER_NONE then return nil end
    local key = book.path .. "|" .. w .. "x" .. h
    local bb = scaled[key]
    if bb then return bb end
    local B = Kit.bookInfoManager()
    if not B then return nil end
    local ok, bi = pcall(B.getBookInfo, B, book.path, true)
    local src = ok and bi and bi.cover_bb
    if not src then
        return nil -- not extracted yet; tried again on the next visit
    end
    local sw, sh = src:getWidth(), src:getHeight()
    local scale = math.min(w / sw, h / sh)
    local tw, th = math.max(1, math.floor(sw * scale + 0.5)), math.max(1, math.floor(sh * scale + 0.5))
    local RenderImage = require("ui/renderimage")
    local ok2, out = pcall(RenderImage.scaleBlitBuffer, RenderImage, src, tw, th, false)
    -- The full-size cover is big and Lua's garbage collector can't see its memory. (When nothing had to be
    -- scaled, KOReader hands the same picture back: that one is still needed.)
    if out ~= src then pcall(src.free, src) end
    if not ok2 or not out then return nil end
    scaled[key] = out
    table.insert(scaled_order, key)
    if #scaled_order > SCALED_MAX then
        scaled[table.remove(scaled_order, 1)] = nil -- garbage collected once no page shows it
    end
    return out
end

--- A book cover at w x h: the real cover when known, otherwise a typeset placeholder.
--- shelf = true stands the cover on the bottom-left of the box (covers in a row line up like on a shelf).
--- Also returns the width the cover really takes.
function Kit.cover(book, w, h, shelf)
    local bb = book and Kit.scaledCover(book, w - S(2), h - S(2))
    if bb then
        local image = ImageWidget:new{ image = bb, image_disposable = false }
        image.paintTo = function(this, ...)
            local api = Kit.touchApi()
            if api and api.imagePainted then api.imagePainted() end -- pictures get the panel's clean refresh
            return ImageWidget.paintTo(this, ...)
        end
        local framed = FrameContainer:new{
            bordersize = S(1),
            color = Kit.LINE,
            padding = 0,
            margin = 0,
            image,
        }
        local fs = framed:getSize()
        if shelf then
            return LeftContainer:new{ dimen = Geom:new{ w = w, h = h },
                VerticalGroup:new{ align = "left", VerticalSpan:new{ width = h - fs.h }, framed } }, fs.w
        end
        return CenterContainer:new{ dimen = Geom:new{ w = w, h = h }, framed }, fs.w
    end
    -- A thumbnail has no room for a title (it showed "b..."): its first letter says more.
    if w < S(100) then
        -- (past quotes and brackets)
        local t = (book and book.title or ""):gsub("^[%p%s]+", ""):gsub("^\226\128[\128-\191]", "")
        local letter = (t:match("^[^\128-\191][\128-\191]*") or ""):upper()
        return FrameContainer:new{
            width = w,
            height = h,
            bordersize = S(2),
            color = Kit.BLACK,
            background = Kit.LIGHT,
            padding = 0,
            margin = 0,
            CenterContainer:new{ dimen = Geom:new{ w = w - S(4), h = h - S(4) },
                Kit.text{ text = letter, size = 22, kind = "serifbold" } },
        }, w
    end
    -- No cover: the title set in type, as much of it as the box has room for.
    local small = w <= S(200)
    local inner_w = w - (small and S(16) or S(36))
    local title_size, author_size = small and 13 or 22, small and 10 or 15
    local line_h = Kit.text{ text = "Ag", size = title_size, kind = "serifbold" }:getSize().h
    local author_h = Kit.text{ text = "Ag", size = author_size, kind = "serif" }:getSize().h
    local room = h - S(20)
    local with_author = book and (book.author or "") ~= "" and room >= 3 * line_h + S(12) + 2 * author_h
    if with_author then room = room - S(12) - 2 * author_h end
    local text = VerticalGroup:new{
        Kit.text{ text = book and book.title or "", size = title_size, kind = "serifbold",
            width = inner_w, align = "center", lines = math.max(1, math.min(5, math.floor(room / (line_h * 1.12)))) },
    }
    if with_author then
        table.insert(text, Kit.vspace(12))
        table.insert(text, Kit.text{ text = book.author, size = author_size, kind = "serif",
            width = inner_w, align = "center", lines = 2, gray = true })
    end
    return FrameContainer:new{
        width = w,
        height = h,
        bordersize = S(2),
        color = Kit.BLACK,
        background = Kit.LIGHT,
        padding = 0,
        margin = 0,
        CenterContainer:new{ dimen = Geom:new{ w = w - S(4), h = h - S(4) }, text },
    }, w
end

--- A cover with its reading state underneath: a thin progress bar while reading, otherwise "New" or
--- "Finished". Every tile has the same height, so rows of tiles stay aligned.
function Kit.coverTile(book, w, h)
    local cover, cw = Kit.cover(book, w, h, true)
    local slot_h = Kit.STATUS_H()
    local status
    if book.status ~= "complete" and book.pct and book.pct > 0 then
        status = Kit.progress(cw, book.pct, S(8))
    else
        status = Kit.text{ text = book.status == "complete" and "\u{2713} Finished" or "New", size = 14, gray = true, max_width = w }
    end
    return VerticalGroup:new{
        align = "left",
        cover,
        Kit.vspace(8),
        LeftContainer:new{ dimen = Geom:new{ w = w, h = slot_h }, status },
    }
end
function Kit.STATUS_H() return Kit.text{ text = "Ag", size = 14 }:getSize().h end

--- Books whose cover/metadata are not cached yet, or cached too small for the big cover.
function Kit.needsIndexing(books)
    local B = Kit.bookInfoManager()
    if not B then return {} end
    local want_w, want_h = S(Kit.COVER_W), S(Kit.COVER_H)
    local todo = {}
    for _, b in ipairs(books) do
        if not b.indexed or b.cover_state == COVER_NEEDED then
            table.insert(todo, { filepath = b.path, cover_specs = { max_cover_w = want_w, max_cover_h = want_h } })
        end
    end
    return todo
end

local indexing
local function bookIsOpen()
    local ok, ReaderUI = pcall(require, "apps/reader/readerui")
    return ok and ReaderUI.instance ~= nil
end

--- Stops extracting covers (a book is being opened: page turns get the whole processor). What is left is
-- done on a later visit to Home or the Library.
function Kit.stopIndexing()
    if not indexing then return end
    indexing.stopped = true
    local B = Kit.bookInfoManager()
    if B then pcall(B.terminateBackgroundJobs, B) end
end

--- Extracts covers/metadata in a background process; calls on_done() when finished.
function Kit.indexInBackground(todo, on_done)
    local B = Kit.bookInfoManager()
    if not B or #todo == 0 then return false end
    local UIManager = require("ui/uimanager")
    if indexing then
        table.insert(indexing.callbacks, on_done)
        indexing.hurry()
        return true
    end
    local ok, launched = pcall(B.extractInBackground, B, todo)
    if not ok or launched == false then return false end
    indexing = { callbacks = { on_done } }
    local tries, at, waits = 0, 1, 0
    local function take(t)
        Kit.forget(t.filepath)
        local b = Kit.book(t.filepath)
        if b.indexed and b.cover_state ~= COVER_NEEDED then return end
        -- Give up on a book only when the extractor really got to it and could not do better.
        -- Books it never reached (it was stopped, e.g. by opening a book) are tried again next visit.
        local okb, bi = pcall(B.getBookInfo, B, t.filepath, false)
        if okb and bi and (bi.has_meta or bi.unsupported or bi.in_progress) then
            local state
            if bi.has_cover then
                -- A smaller cover than wished for is still a cover, unless the extractor was stopped before it got there.
                state = not indexing.stopped and COVER_OK or nil
            elseif bi.cover_fetched or bi.unsupported then
                state = COVER_NONE
            end
            if state then
                local rec = loadIndex()[t.filepath]
                if rec then rec.i = true; rec.cv = state; index_dirty = true end
                b.indexed, b.cover_state = true, state
            end
        end
    end
    local function step()
        -- A few books at a time, and none while a book is open: this reads each book's files.
        if bookIsOpen() then
            waits = math.min(waits + 1, 12)
            UIManager:scheduleIn(5 * waits, step) -- less and less often: a long evening of reading needs no battery for this
            return
        end
        waits = 0
        for _ = 1, 4 do
            if not todo[at] then break end
            pcall(take, todo[at])
            at = at + 1
        end
        if todo[at] then
            UIManager:scheduleIn(0.05, step)
            return
        end
        scheduleIndexSave()
        local job = indexing
        indexing = nil
        local function tell() for _, cb in ipairs(job.callbacks) do pcall(cb) end end
        -- Stopped halfway (a book was opened)? Then carry on with the rest now that the book is closed.
        if job.stopped and Kit.indexInBackground(Kit.needsIndexing(Kit.allBooks()), tell) then return end
        tell()
    end
    -- Home or the library is on the screen again: go on now, not at the next try.
    function indexing.hurry()
        if waits == 0 then return end
        waits = 0
        UIManager:unschedule(step)
        UIManager:scheduleIn(0.5, step)
    end
    local function poll()
        tries = tries + 1
        if B:isExtractingInBackground() and tries < 900 then
            UIManager:scheduleIn(1, poll)
        else
            step()
        end
    end
    UIManager:scheduleIn(1, poll)
    return true
end

-- Reading statistics (KOReader's statistics database) ----------------------------------------------------
local stats_cache
function Kit.dropStats() stats_cache = nil end

local function dayStart(t)
    local d = os.date("*t", t)
    d.hour, d.min, d.sec = 0, 0, 0
    return os.time(d)
end

--- { today, today_pages, week, total, total_pages, days = {7 x {label, secs}}, streak, top = {{title, secs}} }
function Kit.readingStats()
    if stats_cache and os.time() - stats_cache.at < 60 and dayStart(stats_cache.at) == dayStart(os.time()) then return stats_cache end
    local db = DataStorage:getSettingsDir() .. "/statistics.sqlite3"
    local st = { at = os.time(), today = 0, today_pages = 0, week = 0, total = 0, total_pages = 0, streak = 0, days = {}, top = {}, books = 0 }
    local today0 = dayStart(os.time())
    for i = 6, 0, -1 do
        local t = today0 - i * 86400 + 3600
        table.insert(st.days, { label = os.date("%a", t):sub(1, 2), key = os.date("%Y-%m-%d", t), secs = 0 })
    end
    if lfs.attributes(db, "mode") ~= "file" then
        stats_cache = st
        return st
    end
    local conn
    local ok, err = pcall(function()
        local SQ3 = require("lua-ljsqlite3/init")
        conn = SQ3.open(db)
        local function one(sql)
            local a, b = conn:rowexec(sql)
            return tonumber(a) or 0, tonumber(b) or 0
        end
        st.today, st.today_pages = one(string.format(
            "SELECT sum(duration), count(*) FROM page_stat_data WHERE start_time >= %d", today0))
        st.week = one(string.format("SELECT sum(duration) FROM page_stat_data WHERE start_time >= %d", today0 - 6 * 86400))
        st.total, st.total_pages = one("SELECT sum(duration), count(*) FROM page_stat_data")
        st.books = one("SELECT count(*) FROM book")
        local res = conn:exec(string.format([[
            SELECT strftime('%%Y-%%m-%%d', start_time, 'unixepoch', 'localtime') AS d, sum(duration)
            FROM page_stat_data WHERE start_time >= %d GROUP BY d]], today0 - 6 * 86400))
        if res and res[1] then
            local by = {}
            for i = 1, #res[1] do by[tostring(res[1][i])] = tonumber(res[2][i]) or 0 end
            for _, d in ipairs(st.days) do d.secs = by[d.key] or 0 end
        end
        -- Streak: consecutive days with reading, counting back from today (or from yesterday). Looks at the
        -- last six weeks first, and further back only when every one of those days was a reading day.
        local span = 42
        repeat
            local days = conn:exec(string.format([[
                SELECT DISTINCT strftime('%%Y-%%m-%%d', start_time, 'unixepoch', 'localtime') AS d
                FROM page_stat_data WHERE start_time >= %d]], today0 - span * 86400))
            local have, n = {}, 0
            for i = 1, days and days[1] and #days[1] or 0 do have[tostring(days[1][i])] = true end
            local t = today0 + 3600
            if not have[os.date("%Y-%m-%d", t)] then t = t - 86400 end
            while have[os.date("%Y-%m-%d", t)] do
                n = n + 1
                t = t - 86400
            end
            st.streak = n
            local all = n >= span - 1
            span = span * 4
        until not all or span > 3000
        local top = conn:exec(string.format([[
            SELECT b.title, sum(p.duration) AS s FROM page_stat_data p JOIN book b ON b.id = p.id_book
            WHERE p.start_time >= %d GROUP BY p.id_book ORDER BY s DESC LIMIT 4]], today0 - 29 * 86400))
        if top and top[1] then
            for i = 1, #top[1] do table.insert(st.top, { title = tostring(top[1][i]), secs = tonumber(top[2][i]) or 0 }) end
        end
    end)
    if conn then pcall(conn.close, conn) end -- also when a query failed
    if not ok then logger.warn("Hush: reading stats failed:", err) end
    stats_cache = st
    return st
end

--- "45 min", "2 h 5 min", "under a minute"
function Kit.duration(sec)
    sec = math.floor(tonumber(sec) or 0)
    if sec < 60 then return sec > 0 and "under a minute" or "0 min" end
    local h = math.floor(sec / 3600)
    local m = math.floor((sec % 3600) / 60)
    if h > 0 then
        return m > 0 and string.format("%d h %d min", h, m) or string.format("%d h", h)
    end
    return string.format("%d min", m)
end

--- The same for narrow places.
function Kit.shortDuration(sec)
    sec = tonumber(sec) or 0
    return sec > 0 and sec < 60 and "< 1 min" or Kit.duration(sec)
end

function Kit.fileSize(n)
    n = tonumber(n) or 0
    if n >= 1024 * 1024 then return string.format("%.1f MB", n / 1024 / 1024) end
    return string.format("%d KB", math.max(1, math.floor(n / 1024 + 0.5)))
end

-- Misc --------------------------------------------------------------------------------------------------
function Kit.battery()
    local powerd = Device:getPowerDevice()
    local ok, cap = pcall(powerd.getCapacity, powerd)
    if not ok or not cap then return "" end
    return string.format("%s%d%%", Kit.charging() and "+ " or "", cap)
end

function Kit.charging()
    local powerd = Device:getPowerDevice()
    local charging = false
    pcall(function() charging = powerd:isCharging() end)
    return charging
end

function Kit.clock()
    local twelve = G_reader_settings:isTrue("twelve_hour_clock")
    return (os.date(twelve and "%I:%M %p" or "%H:%M"):gsub("^0(%d:)", "%1"))
end

local SETTING_DEFAULTS = {
    daily_goal = 20, -- minutes; 0 = no goal
    sort = "recent",
    view = "list",
    filter = "all",
    tap_layout = "thirds",
    corner_bookmark = true,
    strip_left = "time",
    performance = false, -- on: fast, faint marks may stay; off: the screen is cleaned every time (see 2-hush-touch.lua)
    auto_finish = true, -- mark a book as finished on its last page
    ask_usb = true,
    simple_words = true, -- a held word gets a short answer card (hushword.lua)
}

function Kit.settings()
    local s = G_reader_settings:readSetting("hush")
    if not s then
        s = {}
        G_reader_settings:saveSetting("hush", s)
    end
    for k, v in pairs(SETTING_DEFAULTS) do
        if s[k] == nil then s[k] = v end
    end
    return s
end

local touch_api
function Kit.touchApi()
    if touch_api == nil then
        local ok, api = pcall(require, "hush_touch")
        touch_api = ok and type(api) == "table" and api or false -- not searched for again on every paint
    end
    return touch_api or nil
end

return Kit
