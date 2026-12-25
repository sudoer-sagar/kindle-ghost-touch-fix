--[[
Hush: the network never holds up the Kindle.
KOReader looks for the internet, reads the free catalogs and downloads books inside the thread that also handles
taps and the power button. While a server or the name service does not answer, nothing else happens: 20 seconds for
one look at the network, more than a minute for one catalog. It looks like a Kindle that has frozen.
Here that work is done by a helper process. Meanwhile a message says what is going on, a tap on it stops the wait,
the power button works, and no answer at all ends in a question instead of a standstill.
]]

local Device = require("device")
local Geom = require("ui/geometry")
local InfoMessage = require("ui/widget/infomessage")
local Notification = require("ui/widget/notification")
local UIManager = require("ui/uimanager")
local buffer = require("string.buffer")
local ffi = require("ffi")
local ffiutil = require("ffi/util")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local time = require("ui/time")

local Kit = require("hushkit")
local Screens = require("hushscreens")

local Net = {
    ANSWER = 45,  -- seconds a server or the name service gets for one answer
    ONLINE = 60,  -- this long after a good answer nobody asks again whether there is internet
    GLANCE = 3,   -- seconds the app itself may wait where KOReader needs the answer at once
    GUTENBERG = "https://www.gutenberg.org",
}

local APP = ffi.C.getpid()                        -- the app's own process; in every other one things are done directly
local jobs = setmetatable({}, { __mode = "k" })   -- coroutine -> job
local online_until                                -- (time) the internet was there a moment ago

local function current()
    local co = coroutine.running()
    return co and jobs[co] or nil
end

--- In a helper process, one of these or one that KOReader has started ("Download all")?
local function apart() return ffi.C.getpid() ~= APP end

local function asleep() return Device.screen_saver_mode == true end

-- The message ---------------------------------------------------------------------------------------------
-- It only appears when the answer takes a moment. The tap that started it, given twice, does not stop it.
local Waiting = InfoMessage:extend{ name = "hush_waiting", show_delay = 0.4 }

function Waiting:onTapClose()
    if time.now() - self.born < time.s(1) then return true end
    return InfoMessage.onTapClose(self)
end
Waiting.onAnyKeyPressed = Waiting.onTapClose

local function tell(job)
    if job.info or job.quiet then return end
    job.info = Waiting:new{ text = job.text, born = time.now() }
    job.info.dismiss_callback = function()
        job.info = nil
        job.stopped = true
        if job.waiting then job.waiting() end
    end
    UIManager:show(job.info)
end

local function untell(job)
    local info = job.info
    job.info = nil
    if info then
        info.dismiss_callback = nil
        UIManager:close(info)
    end
end

-- Jobs ------------------------------------------------------------------------------------------------------
--- Runs run(job) so that it can wait for helper processes (Net.child) while the app goes on. text: the message.
function Net.job(text, run)
    local job = { text = text }
    local co = coroutine.create(function()
        local ok, err = xpcall(run, debug.traceback, job)
        untell(job)
        job.over = true
        if not ok then logger.warn("Hush: network:", err) end
    end)
    jobs[co] = job
    job.co = co
    coroutine.resume(co)
    return job
end

local function rest(job, seconds)
    local wake = function()
        job.waiting = nil
        coroutine.resume(job.co)
    end
    job.waiting = function()
        UIManager:unschedule(wake)
        -- (Not from inside the message's own closing.)
        UIManager:nextTick(wake)
        job.waiting = nil
    end
    UIManager:scheduleIn(seconds, wake)
    coroutine.yield()
end

-- A helper process that was told to go has to be collected, or it stays in the list of processes.
local function collect(pid, fd)
    if fd then ffi.C.close(fd) end
    local pause = 0.25
    local function look()
        if ffiutil.isSubProcessDone(pid) then return end
        UIManager:scheduleIn(pause, look)
        pause = math.min(pause * 2, 10)
    end
    look()
end

--- (Inside a job.) Does task() in a helper process and waits for what it returns.
-- sign(): a number that goes on changing while things move (a growing file); without it the time limit counts from the start.
-- @return true and the task's results; or false and "stopped" (by the reader) or "late" or "failed"
function Net.child(job, task, sign, limit)
    if job.stopped then return false, "stopped" end
    local pid, fd = ffiutil.runInSubProcess(function(_, out)
        local ok, data = pcall(function() return buffer.encode(table.pack(task())) end)
        ffiutil.writeToFD(out, ok and data or "", true)
        if not ok then logger.warn("Hush: network helper:", data) end
    end, true)
    if not pid then
        logger.warn("Hush: no helper process:", fd)
        return false, "failed"
    end
    tell(job)
    local since, last, pause = time.now(), sign and sign(), 0.05
    while true do
        rest(job, pause)
        pause = math.min(pause * 1.5, 0.5)
        if job.wanted and not job.wanted() then job.stopped = true end -- (the reader has closed what it was for)
        if job.stopped then
            ffiutil.terminateSubProcess(pid)
            collect(pid, fd)
            return false, "stopped"
        end
        if asleep() then
            since = time.now() -- (nothing is shown on a sleeping Kindle: the answer, or the lack of one, waits)
        else
            local there = ffiutil.getNonBlockingReadSize(fd)
            local over = (not there or there == 0) and ffiutil.isSubProcessDone(pid)
            if over then there = ffiutil.getNonBlockingReadSize(fd) end -- (it may have answered between the two looks)
            if there and there > 0 then
                local ok, t = pcall(buffer.decode, ffiutil.readAllFromFD(fd))
                if not over then collect(pid) end
                if ok and type(t) == "table" then return true, unpack(t, 1, t.n) end
                return false, "failed"
            elseif over then
                ffi.C.close(fd)
                return false, "failed"
            end
        end
        if sign then
            local now = sign()
            if now ~= last then last, since = now, time.now() end
        end
        if time.now() - since > time.s(limit or Net.ANSWER) then
            ffiutil.terminateSubProcess(pid)
            collect(pid, fd)
            return false, "late"
        end
    end
end

-- "No answer" -------------------------------------------------------------------------------------------------
local function noAnswer(who, again, why)
    logger.info("Hush: no answer from", who, why or "")
    why = tostring(why or "")
    local refused = why:find("refused", 1, true) or why:find("certificate", 1, true) or why:find("handshake", 1, true) or why:find("unreachable", 1, true)
    Screens.confirm{
        title = who .. (refused and " could not be reached" or " did not answer"),
        text = refused and "The internet is there, but this server does not let the Kindle in just now (" .. why .. ").\nTry again later, or check its address."
            or "The Wi-Fi is on, but nothing came back from the internet. If the Kindle has just woken up, wait half a minute and try again.",
        ok_text = "Try again",
        cancel_text = "Close",
        on_ok = again,
    }
end

--- Goes on when the Wi-Fi is connected. After waking up the Kindle needs some seconds to join it again:
-- those are waited for, instead of asking whether to turn on what is on already.
function Net.whenConnected(callback)
    local mgr = require("ui/network/manager")
    if mgr:isConnected() then return callback() end
    if not mgr:isWifiOn() then return mgr:runWhenConnected(callback) end
    Net.job("Waiting for the Wi-Fi\u{2026}\nTap to stop.", function(job)
        tell(job)
        for _ = 1, 50 do
            rest(job, 0.5)
            if job.stopped then return end
            if not asleep() and mgr:isConnected() then
                untell(job)
                return UIManager:nextTick(callback)
            end
        end
        untell(job)
        mgr:runWhenConnected(callback)
    end)
end

-- "Is there internet?" -----------------------------------------------------------------------------------------
local lookup -- KOReader's own way: asks the name service for an address

local function known(mgr)
    return online_until ~= nil and time.now() < online_until and mgr:isConnected() and true or false
end

local function found(yes)
    online_until = yes and time.now() + time.s(Net.ONLINE) or nil
    return yes
end

--- The Kindle goes to sleep: what was known about the network is worth nothing afterwards.
function Net.forget() online_until = nil end

--- For callers that need the answer at once: a helper process asks, the app waits a few seconds at most.
-- @return what task() returned (text), or nil
function Net.soon(task)
    local pid, fd = ffiutil.runInSubProcess(function(_, out)
        local ok, answer = pcall(task)
        ffiutil.writeToFD(out, ok and type(answer) == "string" and answer or "", true)
    end, true)
    if not pid then return end
    for _ = 1, Net.GLANCE * 50 do
        local there = ffiutil.getNonBlockingReadSize(fd)
        if there and there > 0 then
            local answer = ffiutil.readAllFromFD(fd)
            collect(pid)
            return answer
        end
        ffiutil.usleep(20000)
    end
    ffiutil.terminateSubProcess(pid)
    collect(pid, fd)
end

local function glance(mgr)
    return mgr:isConnected() and Net.soon(function() return lookup(mgr) and "1" or "0" end) == "1"
end

-- Switching the Wi-Fi --------------------------------------------------------------------------------------------
-- KOReader tells two of the Kindle's services to do it and stands still until both have answered. They can take 10
-- seconds each. Here they are told in the background, one order after the other; only the last one counts.
local wanted, telling
local function switch(on)
    wanted = on
    if telling then return end
    telling = true
    local first, second = "lipc-set-prop -i com.lab126.cmd wirelessEnable ", "lipc-set-prop -i com.lab126.wifid enable "
    if not on then first, second = second, first end
    local n = on and 1 or 0
    local pid = ffiutil.runInSubProcess(function()
        os.execute(first .. n .. " >/dev/null 2>&1; " .. second .. n .. " >/dev/null 2>&1")
    end)
    local function look()
        if pid and not ffiutil.isSubProcessDone(pid) then return UIManager:scheduleIn(0.5, look) end
        telling = nil
        if wanted ~= on then switch(wanted) end
    end
    look()
end

local joining -- the job that shows "Connecting to the Wi-Fi"

--- KOReader has found out that the Wi-Fi is connected.
function Net.connected()
    if joining then untell(joining) end
end

--- The networks in reach, to choose one. callback: when a connection was asked for.
function Net.showNetworks(callback)
    local mgr = require("ui/network/manager")
    local info = InfoMessage:new{ text = "Looking for networks\u{2026}" }
    UIManager:show(info)
    UIManager:forceRePaint()
    local list, err = mgr:getNetworkList()
    UIManager:close(info)
    if not list then return UIManager:show(InfoMessage:new{ text = err or "No networks found." }) end
    table.sort(list, function(a, b) return (a.signal_quality or 0) > (b.signal_quality or 0) end)
    UIManager:show(require("ui/widget/networksetting"):new{ network_list = list, connect_callback = callback })
end

local function hookSwitch(mgr)
    local on, toggle_on, wait_for_it = mgr.turnOnWifi, mgr.toggleWifiOn, mgr.turnOnWifiAndWaitForConnection
    local own_message -- KOReader shows one itself in this case
    mgr.toggleWifiOn = function(this, callback, long_press, interactive)
        if long_press then return toggle_on(this, callback, long_press, interactive) end
        this.wifi_toggle_long_press = nil
        return this:enableWifi(callback, interactive)
    end
    mgr.toggleWifiOff = function(this, callback, interactive)
        this:disableWifi(callback, interactive)
        if interactive then UIManager:show(Notification:new{ text = "The Wi-Fi is off" }) end
    end
    mgr.turnOnWifiAndWaitForConnection = function(this, callback)
        own_message = true
        local ok, info = pcall(wait_for_it, this, callback)
        own_message = nil
        return ok and info or nil
    end
    mgr.turnOnWifi = function(this, callback, interactive)
        -- (With a long press the list of networks is to come first: KOReader's own way, step by step.)
        if this.wifi_toggle_long_press then return on(this, callback, interactive) end
        switch(true)
        -- The Kindle joins a network that it knows by itself. From here on KOReader looks four times a second
        -- whether it has, for 45 seconds.
        if callback then callback() end
        if joining and not joining.over then joining.stopped = true; untell(joining) end
        if own_message then return true end
        joining = Net.job("Connecting to the Wi-Fi\u{2026}\nTap to hide this.", function(job)
            tell(job)
            for _ = 1, 50 do
                rest(job, 0.5)
                if job.stopped or this:isConnected() then return end
            end
            if not this.pending_connectivity_check or asleep() then return end
            untell(job)
            Screens.confirm{
                title = "No connection yet",
                text = "The Wi-Fi is on, but none of the networks that this Kindle knows has answered.",
                ok_text = "Choose a network",
                cancel_text = "Close",
                on_ok = function()
                    this:unscheduleConnectivityCheck() -- (it would turn the Wi-Fi off while a password is being typed)
                    this.pending_connection = false
                    Net.showNetworks(callback)
                end,
            }
        end)
        return true
    end
    mgr.turnOffWifi = function(_, callback)
        if joining then joining.stopped = true; untell(joining) end
        online_until = nil
        switch(false)
        if callback then UIManager:scheduleIn(2, callback) end
    end
    mgr.restoreWifiAsync = function() switch(true) end
end

local function hookManager()
    local mgr = require("ui/network/manager")
    if rawget(mgr, "_hush_net") or not Device:hasWifiToggle() then return end
    mgr._hush_net = true
    if Device:isKindle() then hookSwitch(mgr) end
    lookup = mgr.canResolveHostnames
    local online, when, rerun = mgr.isOnline, mgr.runWhenOnline, mgr.willRerunWhenOnline
    mgr.isOnline = function(this)
        if apart() then return online(this) end
        return known(this) or found(glance(this))
    end
    -- These two bring something along that is to be done once there is internet: it can wait without the app waiting.
    mgr.runWhenOnline = function(this, callback)
        if apart() then return when(this, callback) end
        if known(this) then return callback() end
        if not this:isConnected() then
            return this:beforeWifiAction(function() this:runWhenOnline(callback) end)
        end
        Net.job("Looking for the internet\u{2026}\nTap to stop.", function(job)
            local ok, yes = Net.child(job, function() return lookup(this) and true or false end)
            untell(job)
            if ok and yes then
                found(true)
                UIManager:nextTick(callback)
            elseif not job.stopped then
                noAnswer("The internet", function() this:runWhenOnline(callback) end, yes)
            end
        end)
    end
    mgr.willRerunWhenOnline = function(this, callback)
        if apart() then return rerun(this, callback) end
        if known(this) then return false end
        this:runWhenOnline(callback)
        return true
    end
end

-- Web requests --------------------------------------------------------------------------------------------------
local request -- LuaSocket's own
local fetched -- an answer that is there already, for code that wants to ask by itself

--- http.request, for code that runs in a job: the same answer, from a helper process.
local function hookRequests()
    local http = require("socket.http")
    if rawget(http, "_hush_net") then return end
    http._hush_net = true
    request = http.request
    http.request = function(req, ...)
        if type(req) ~= "table" or apart() then return request(req, ...) end
        if fetched and fetched.url == req.url then
            if req.sink then req.sink(fetched.body); req.sink(nil) end
            return 1, fetched.code, fetched.headers, fetched.status
        end
        local job = current()
        if not job then return request(req, ...) end
        -- One silence is enough: whatever this job asks next gets the same (empty) answer, without another wait.
        if job.silent or job.stopped then return 1, 200, {}, "" end
        local sink = req.sink
        local ok, one, code, headers, status, body = Net.child(job, function()
            local parts = {}
            req.sink = sink and require("ltn12").sink.table(parts)
            local r, c, h, s = request(req)
            return r, c, h, s, table.concat(parts)
        end)
        if not ok or type(code) ~= "number" then
            job.silent = ok and tostring(code) or one
            return 1, 200, {}, ""
        end
        found(true)
        if sink then
            if body ~= "" then sink(body) end
            sink(nil)
        end
        return one, code, headers, status
    end
end

-- The free catalogs ------------------------------------------------------------------------------------------------
local WHY = { timeout = "There was no answer for a while.", closed = "The connection was lost.", wantread = "There was no answer for a while." }

--- Books come in under another name: half a book must never look like one.
local function tidy(folder)
    pcall(function()
        for f in lfs.dir(folder) do
            if f:match("^%.hush%-upload%-.*%.part$") and os.time() - (lfs.attributes(folder .. "/" .. f, "modification") or os.time()) > 3600 then
                os.remove(folder .. "/" .. f)
            end
        end
    end)
end

local function download(browser, path, remote, user, password, done)
    local name = path:match("([^/]+)$") or path
    local folder = path:match("^(.*)/[^/]*$") or "."
    tidy(folder) -- (what a flat battery has left behind)
    local part = string.format("%s/.hush-upload-%d-%d.part", folder, os.time(), math.random(1, 999999))
    Net.job("Downloading\u{2026}\n" .. name .. "\n\nTap to stop.", function(job)
        local ok, code, status = Net.child(job, function()
            local socketutil = require("socketutil")
            local f = io.open(part, "wb")
            if not f then return nil, "The file could not be written." end
            local wrote = true
            socketutil:set_timeout(socketutil.FILE_BLOCK_TIMEOUT, socketutil.FILE_TOTAL_TIMEOUT)
            local _, c, headers, s = request{
                url = remote, user = user, password = password,
                headers = { ["Accept-Encoding"] = "identity" },
                sink = function(chunk, err)
                    if chunk then wrote = wrote and f:write(chunk) and true or false end
                    if not wrote then return nil, "the Kindle is full" end
                    return chunk and 1 or not err and 1 or nil, err
                end,
            }
            if not f:flush() then wrote = false end
            ffiutil.fsyncOpenedFile(f)
            f:close()
            if not wrote then return nil, "The Kindle is full." end
            local size = headers and tonumber(headers["content-length"])
            if c == 200 and size and size ~= lfs.attributes(part, "size") then return nil, "Only a part of it came." end
            return c, s
        end, function() return lfs.attributes(part, "size") or 0 end)
        untell(job)
        if ok and code == 200 and os.rename(part, path) then
            found(true)
            logger.info("Hush: downloaded a book")
            if done then done(path) end
            return
        end
        os.remove(part)
        if job.stopped then return end
        local why = not ok and "There was no answer for a while." or status and tostring(status)
            or WHY[code] or "The internet could not be reached (" .. tostring(code) .. ")."
        logger.info("Hush: download failed:", ok, code, status)
        Screens.confirm{
            title = "The download did not work",
            text = name .. "\n\n" .. why,
            ok_text = "Try again",
            cancel_text = "Close",
            on_ok = function() download(browser, path, remote, user, password, done) end,
        }
    end)
end

local function catalogName(browser)
    local name = browser.root_catalog_title
    return name and name ~= "" and name or "The catalog"
end

--- Called when KOReader's catalog plugin is there. (Its code is a module of its own.)
function Net.hookCatalog()
    local Browser = package.loaded["opdsbrowser"]
    if type(Browser) ~= "table" or rawget(Browser, "_hush_net") then return end
    Browser._hush_net = true
    hookRequests()
    local Menu = require("ui/widget/menu")
    -- KOReader asks for every list twice: first whether it has changed, then for the list itself. Every question is a new
    -- secure connection, about a second on this Kindle; the lists that were there are kept below anyway.
    local parse = Browser.parseFeed
    Browser.parseFeed = function(this, url)
        return parse(setmetatable({ fetchFeed = function(_, address, headers_only)
            if not headers_only then return this:fetchFeed(address) end
        end }, { __index = this }), url)
    end
    -- How a catalog is searched stands in a file of its own. Project Gutenberg's has gone (error 404): KOReader said
    -- "Catalog not found" on top of a good list, and every search showed that same list again. Its address is known,
    -- and what other catalogs do not tell is no reason for a message.
    local template = Browser.getSearchTemplate
    Browser.getSearchTemplate = function(this, url)
        if tostring(url):match("^https?://[%w%.]*gutenberg%.org/") then return Net.GUTENBERG .. "/ebooks/search.opds/?query=%s" end
        return (template(setmetatable({ fetchFeed = function(_, address)
            local parts = {}
            local _, code = require("socket.http").request{
                url = address, user = this.root_catalog_username, password = this.root_catalog_password,
                headers = { ["Accept-Encoding"] = "identity" }, sink = require("ltn12").sink.table(parts),
            }
            local text = code == 200 and table.concat(parts) or ""
            return text ~= "" and text or nil
        end }, { __index = this }), url))
    end
    local listed = Browser.genItemTableFromCatalog
    Browser.genItemTableFromCatalog = function(this, ...)
        local list = listed(this, ...)
        if this.search_url and not this.search_url:find("%%s") then this.search_url = nil end -- (no search, no button for it)
        return list
    end
    -- The search was to be found behind the sign in the corner only. Now it is the first entry of the list.
    local make = Browser.genItemTableFromURL
    Browser.genItemTableFromURL = function(this, url)
        local list = make(this, url)
        if url:match("^https?://standardebooks%.org/") and not this.root_catalog_username then this.search_url = nil end -- (its patrons only)
        if this.search_url and #list > 0 and not this.sync and not rawget(this, "_hush_part") and not apart() then
            table.insert(list, 1, { text = "\u{f002}  Search\u{2026}", url = this.search_url, searchable = true })
        end
        return list
    end
    Browser.searchCatalog = function(this, address)
        Screens.ask("Search " .. catalogName(this), nil, "Search", function(words)
            this.catalog_title = "\u{201C}" .. words .. "\u{201D}"
            this:updateCatalog((address:gsub("%%s", function() return (require("util").urlEncode(words)) end)))
        end, "Title or author")
    end
    local fetch = Browser.updateCatalog
    -- A list that was there a moment ago is shown again at once, where the reader left it.
    local function back(this, url)
        local kept = this._hush_lists and this._hush_lists[url]
        if not kept then return false end
        this.facet_groups, this.search_url, this.catalog_title = kept.facets, kept.search, kept.title
        this:setTitleBarLeftIcon(kept.icon)
        this.onLeftButtonTap = kept.tap
        this:switchItemTable(kept.title, kept.list, ((kept.list._hush_page or 1) - 1) * (this.perpage or 1) + 1)
        return true
    end
    Browser.updateCatalog = function(this, url, returning)
        url = url:gsub("^https?://m%.gutenberg%.org/", Net.GUTENBERG .. "/") -- (moved for good: a detour for every page)
        if apart() or current() then return fetch(this, url, returning) end
        if returning and back(this, url) then return end
        local from = this.item_table
        if from then from._hush_page = this.page end
        local shown = UIManager:isWidgetShown(this)
        Net.job("Asking " .. catalogName(this) .. "\u{2026}\nTap to stop.", function(job)
            if shown then job.wanted = function() return UIManager:isWidgetShown(this) end end
            fetch(this, url, returning)
            untell(job)
            if this.item_table ~= from then
                this._hush_lists = this._hush_lists or {}
                this._hush_lists[url] = { list = this.item_table, title = this.catalog_title, facets = this.facet_groups, search = this.search_url,
                    icon = (this.facet_groups or this.search_url) and "appbar.menu" or "plus", tap = this.onLeftButtonTap }
            elseif job.silent and not job.stopped then
                noAnswer(catalogName(this), function() this:updateCatalog(url, returning) end, job.silent)
            end
        end)
    end
    -- Long lists come in parts. The next part is fetched while the reader is on the last page that is there;
    -- only who turns the page before it has come gets to see a message.
    local function ahead(this, turn)
        local list = this.item_table
        local more = list and list.hrefs and list.hrefs.next
        if not more or (not turn and this.page < this.page_num) then return end
        local coming = list._hush_job
        if coming and not coming.over then
            if turn then coming.turn, coming.quiet = true, nil; tell(coming) end
            return
        end
        list._hush_job = Net.job("Getting more from " .. catalogName(this) .. "\u{2026}\nTap to stop.", function(job)
            job.quiet, job.turn = not turn, turn
            job.wanted = function() return this.item_table == list and UIManager:isWidgetShown(this) end
            -- (The reader may look at something else by now: what the fetching notes down goes to a stand-in.)
            local part = setmetatable({ _hush_part = true }, { __index = this }):genItemTableFromURL(more)
            untell(job)
            job.over = true
            if this.item_table ~= list or not UIManager:isWidgetShown(this) then return end
            if #part == 0 then
                if job.turn and job.silent and not job.stopped then
                    noAnswer(catalogName(this), function() ahead(this, true) end, job.silent)
                end
                return
            end
            local full = #list % math.max(this.perpage or 1, 1) == 0
            for _, item in ipairs(part) do table.insert(list, item) end
            list.hrefs = part.hrefs
            if job.turn then
                this:switchItemTable(this.catalog_title, list, -1)
                Menu.onNextPage(this)
            elseif not full then
                this:switchItemTable(this.catalog_title, list, -1) -- (the page on the screen has room left)
            else
                this:_recalculateDimen()
                this:updatePageInfo()
                UIManager:setDirty(this.show_parent or this, function()
                    local d = this.dimen
                    return "ui", Geom:new{ x = d.x, y = d.y + d.h - Kit.S(130), w = d.w, h = Kit.S(130) }
                end)
            end
        end)
    end
    local next_page = Browser.onNextPage
    Browser.onNextPage = function(this, fill_only)
        if apart() then return next_page(this, fill_only) end
        if fill_only then
            UIManager:nextTick(function() ahead(this) end)
        elseif this.page < this.page_num then
            Menu.onNextPage(this)
            ahead(this)
        elseif this.item_table.hrefs and this.item_table.hrefs.next then
            ahead(this, true)
        else
            Menu.onNextPage(this)
        end
        return true
    end
    local original = Browser.downloadFile
    Browser.downloadFile = function(this, path, remote, user, password, done)
        if apart() or current() or not tostring(remote):match("^https?://") then
            return original(this, path, remote, user, password, done)
        end
        download(this, path, remote, user, password, done)
        return true
    end
    -- "Sync": the lists are looked through in the background; the books come in a process of KOReader's own.
    local sync = Browser.checkSyncDownload
    if sync and Browser.fillPendingSyncs then
        Browser.checkSyncDownload = function(this, idx)
            if apart() or current() or not this.settings.sync_dir then return sync(this, idx) end
            local servers = {}
            for i, server in ipairs(this.servers) do
                if idx and i == idx - 1 or not idx and server.sync then table.insert(servers, server) end
            end
            Net.job("Looking for new books\u{2026}\nTap to stop.", function(job)
                local silent
                for _, server in ipairs(servers) do
                    local before, last = #this.pending_syncs, server.last_download
                    job.silent = nil -- (another server, another chance)
                    this.sync = true -- (KOReader's sign that the books go to another folder)
                    local ok, err = pcall(this.fillPendingSyncs, this, server)
                    this.sync = false
                    if job.stopped or job.silent or not ok then
                        -- Only a part of the list came. What was noted down about it would hide the rest for ever.
                        for i = #this.pending_syncs, before + 1, -1 do table.remove(this.pending_syncs, i) end
                        this:updateFieldInCatalog(server, "last_download", last)
                        if not ok then logger.warn("Hush: catalog list:", err) end
                    end
                    if job.stopped then return end
                    silent = silent or (job.silent or not ok) and { name = server.title or "The catalog", why = job.silent }
                end
                untell(job)
                job.over = true
                if #this.pending_syncs > 0 then
                    UIManager:nextTick(function() require("ui/trapper"):wrap(function() this:downloadPendingSyncs() end) end)
                elseif silent then
                    noAnswer(silent.name, function() this:checkSyncDownload(idx) end, silent.why)
                else
                    UIManager:show(InfoMessage:new{ text = "No new books.", timeout = 4 })
                end
            end)
        end
    end
    -- "Use server filenames": the app needs the name at once, so it waits a few seconds for it. After that, or without
    -- an answer, the name in the address has to do (as in KOReader when a server does not tell one).
    local called = Browser.getServerFileName
    if called then
        Browser.getServerFileName = function(this, url, filetype)
            local util = require("util")
            local name
            if apart() or current() then
                name = called(this, url, filetype)
            else
                name = Net.soon(function() return called(this, url, filetype) end)
            end
            if not name or name == "" then name = util.urlDecode((url:gsub("[?#].*", ""):gsub(".*/", ""))) end
            -- (KOReader means to add the ending as well, but a book without one could not be opened.)
            if filetype and (util.getFileNameSuffix(name) or "") == "" then name = name .. "." .. filetype:lower() end
            return name
        end
    end
    -- A book's cover, looked at from its page in the catalog: fetched first, shown then.
    local Pages = package.loaded["opdspse"]
    if type(Pages) ~= "table" or not Pages.streamPages then return end
    local show = Pages.streamPages
    Pages.streamPages = function(this, remote, count, ...)
        if apart() or current() or count ~= 1 then return show(this, remote, count, ...) end
        local args = table.pack(...)
        Net.job("Getting the cover\u{2026}\nTap to stop.", function(job)
            local parts = {}
            local _, code, headers, status = require("socket.http").request{
                url = remote, user = args[2], password = args[3],
                headers = { ["Accept-Encoding"] = "identity" }, sink = require("ltn12").sink.table(parts),
            }
            untell(job)
            if job.stopped then return end
            if job.silent then
                return noAnswer(catalogName(package.loaded["opdsbrowser"]), function() this:streamPages(remote, count, unpack(args, 1, args.n)) end, job.silent)
            end
            fetched = { url = remote, body = table.concat(parts), code = code, headers = headers, status = status }
            job.over = true
            UIManager:nextTick(function()
                show(this, remote, count, unpack(args, 1, args.n))
                fetched = nil
            end)
        end)
    end
end

--- Called once at the start.
function Net.init() hookManager() end

return Net
