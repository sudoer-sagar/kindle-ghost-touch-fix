--[[
Hush "Send books over Wi-Fi": a tiny web server on the Kindle. While its page is open, any phone or
computer on the same Wi-Fi can open http://<kindle-ip>:8080/<code> and drop books in. The code is new every
time and only shown on the Kindle's screen, so nobody else on the network can add files or read the notes.

The server runs inside KOReader's event loop (no threads): each loop turn it accepts connections and
copies whatever upload data has arrived, so the screen stays responsive while books come in.
Files are written to a hidden temporary name and renamed when complete; only book files are accepted,
names are cleaned, and nothing outside the books folder can be written. After 15 minutes without a visitor
the server stops, so a forgotten page does not empty the battery.
]]

local Device = require("device")
local Geom = require("ui/geometry")
local NetworkMgr = require("ui/network/manager")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local time = require("ui/time")
local util = require("util")

local Kit = require("hushkit")
local Screens = require("hushscreens")
local S = Kit.S

local PORT = 8080
local IDLE_STOP_S = 900
local MAX_WRONG_CODES = 40 -- then the page is switched off: somebody is guessing
local SILENT_S = 10        -- a sender that has said nothing for this long gives way to the next one
local DRAIN_S, DRAIN_MAX_S = 10, 600 -- a refused book: this long without anything new, and this long in all

-- Seconds, by the clock that never jumps. (The Kindle sets its clock when it has joined a network: just then.)
local function clock() return math.floor(time.to_s(time.now())) end

-- Books only. (KOReader itself also opens scripts, and a script in the books folder can be run on the Kindle.)
local BOOK_TYPES = {}
for ext in ("epub epub3 pdf mobi azw azw3 prc pdb fb2 fbz cbz cbt cbr djvu djv txt rtf doc docx odt htm html xhtml md chm zip"):gmatch("%S+") do
    BOOK_TYPES[ext] = true
end

-- Server ---------------------------------------------------------------------------------------------
local Server = { sock = nil, clients = {}, dir = nil, on_event = nil }
local MAX_CLIENTS = 6

local RULE_IN = "INPUT -p tcp --dport %d -m conntrack --ctstate NEW,ESTABLISHED -j ACCEPT"
local RULE_OUT = "OUTPUT -p tcp --sport %d -m conntrack --ctstate ESTABLISHED -j ACCEPT"

--- Opens or closes port 8080 in the Kindle's firewall. Every copy of the rules is removed first, so
--- rules left behind by a crash never pile up.
local function firewall(open)
    if not Device:isKindle() then return end
    for _, rule in ipairs({ RULE_IN, RULE_OUT }) do
        local r = string.format(rule, PORT)
        for _ = 1, 8 do
            local rc = os.execute("iptables -D " .. r .. " 2>/dev/null")
            if rc ~= 0 and rc ~= true then break end
        end
        if open then os.execute("iptables -A " .. r .. " 2>/dev/null") end
    end
end

local prev_keepalive
--- Keeps the Kindle awake while the page is open. KOReader's AutoSuspend must be told too (keepalive):
--- it would otherwise reset the system timer while the screensaver is off, which can crash KOReader.
local function keepAwake(on)
    local ok, PluginShare = pcall(require, "pluginshare")
    if ok then
        if on then
            prev_keepalive = PluginShare.keepalive
            PluginShare.keepalive = true
        else
            PluginShare.keepalive = prev_keepalive
            prev_keepalive = nil
        end
        PluginShare.pause_auto_suspend = on or nil
    end
    if Device:isKindle() then
        os.execute("lipc-set-prop com.lab126.powerd preventScreenSaver " .. (on and 1 or 0) .. " 2>/dev/null")
    end
end

local function urldecode(s)
    return (s:gsub("+", " "):gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
end

local function htmlEscape(s)
    return (tostring(s or ""):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"):gsub("\"", "&quot;"))
end

local function cleanName(name)
    name = name:gsub("[%c/\\:%*%?\"<>|]", "_")
    name = util.trim(name):gsub("^%.+", "")
    if #name > 150 then
        local ext = name:match("%.[^.]+$") or ""
        -- cut at 150 bytes, then drop a character the cut split in two (the Kindle's drive refuses those)
        name = name:sub(1, 150 - #ext):gsub("[\192-\255][\128-\191]*$", "") .. ext
    end
    return name
end

local function uniquePath(dir, name)
    local path = dir .. "/" .. name
    if not lfs.attributes(path, "mode") then return path end
    local stem, ext = name:match("^(.*)(%.[^.]+)$")
    stem, ext = stem or name, ext or ""
    for i = 2, 999 do
        path = string.format("%s/%s (%d)%s", dir, stem, i, ext)
        if not lfs.attributes(path, "mode") then return path end
    end
    return dir .. "/" .. os.time() .. "-" .. name
end

local REASONS = { [200] = "OK", [400] = "Bad Request", [403] = "Forbidden", [404] = "Not Found", [411] = "Length Required",
    [413] = "Payload Too Large", [415] = "Unsupported Media Type", [500] = "Internal Server Error",
    [503] = "Service Unavailable", [507] = "Insufficient Storage" }

local function respond(cl, code, ctype, body)
    body = body or ""
    pcall(function()
        cl.sock:settimeout(2)
        cl.sock:send(string.format("HTTP/1.1 %d %s\r\nContent-Type: %s\r\nContent-Length: %d\r\nConnection: close\r\nCache-Control: no-store\r\n\r\n",
            code, REASONS[code] or "OK", ctype, #body) .. body)
    end)
    cl.done = true
end

--- Refuses an upload but reads (and throws away) what the browser is still sending, so it sees the
--- message instead of "connection dropped".
local function reject(cl, code, msg, len)
    respond(cl, code, "text/plain", msg)
    if len and len > 0 then
        cl.sock:settimeout(0) -- (never wait for the browser: the whole Kindle would stand still)
        cl.done = false
        cl.state, cl.left, cl.drain_until, cl.drain_max = "drain", len, clock() + DRAIN_S, clock() + (cl.known and DRAIN_MAX_S or DRAIN_S)
    end
end

local function closeClient(cl)
    if cl.fh then
        pcall(cl.fh.close, cl.fh)
        cl.fh = nil
        if cl.tmp then os.remove(cl.tmp) end
        if Server.on_event and cl.name then pcall(Server.on_event, "failed", cl) end
    end
    if Server.uploading == cl then Server.uploading = nil end
    pcall(cl.sock.close, cl.sock)
end

local PAGE = [[<!DOCTYPE html>
<html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Send books to the Kindle</title>
<style>
body{font-family:-apple-system,Segoe UI,Roboto,sans-serif;max-width:640px;margin:0 auto;padding:24px;color:#111;background:#fafafa}
h1{font-size:26px;margin:0 0 4px}p{color:#555;line-height:1.45}
#drop{border:3px dashed #999;border-radius:18px;padding:36px 16px;text-align:center;background:#fff;margin:20px 0;cursor:pointer}
#drop.over{border-color:#111;background:#f0f0f0}
#drop b{font-size:20px;display:block;margin-bottom:8px}
button{font-size:18px;padding:12px 22px;border-radius:12px;border:2px solid #111;background:#111;color:#fff}
.f{background:#fff;border:1px solid #ddd;border-radius:12px;padding:12px 14px;margin:8px 0}
.f .n{font-weight:600;word-break:break-all}.f .s{color:#666;font-size:14px;margin-top:4px}
.bar{height:6px;background:#eee;border-radius:3px;margin-top:8px;overflow:hidden}.bar i{display:block;height:100%;width:0;background:#111}
ul{padding-left:20px;color:#333}li{margin:4px 0}a{color:#111}
.notes{background:#fff;border:1px solid #ddd;border-radius:12px;padding:4px 16px 12px;margin:20px 0}
</style></head><body>
<h1>Send books to the Kindle</h1>
<p>Pick EPUB, PDF, MOBI, FB2, CBZ, DjVu or TXT files. They appear in the Kindle's library as soon as they arrive. Keep the Kindle's &ldquo;Send books over Wi-Fi&rdquo; page open while sending.</p>
<div id="drop"><b>Tap to choose books</b>or drop files here<input id="pick" type="file" multiple hidden></div>
<div id="list"></div>
%NOTES%
<h3>Already on this Kindle (%COUNT%)</h3><ul>%BOOKS%</ul>
<script>
var drop=document.getElementById('drop'),pick=document.getElementById('pick'),list=document.getElementById('list'),queue=[],busy=false;
drop.onclick=function(){pick.click()};
pick.onchange=function(){add(pick.files);pick.value=''};
drop.ondragover=function(e){e.preventDefault();drop.className='over'};
drop.ondragleave=function(){drop.className=''};
drop.ondrop=function(e){e.preventDefault();drop.className='';add(e.dataTransfer.files)};
function add(files){for(var i=0;i<files.length;i++){var f=files[i],d=document.createElement('div');d.className='f';
d.innerHTML='<div class="n"></div><div class="s">Waiting…</div><div class="bar"><i></i></div>';d.firstChild.textContent=f.name;
list.appendChild(d);queue.push([f,d])}next()}
function next(){if(busy||!queue.length)return;busy=true;var it=queue.shift(),f=it[0],d=it[1],s=d.querySelector('.s'),b=d.querySelector('i');
var x=new XMLHttpRequest();x.open('PUT','/%CODE%/upload?name='+encodeURIComponent(f.name));
x.upload.onprogress=function(e){if(e.lengthComputable){var p=Math.round(e.loaded*100/e.total);b.style.width=p+'%';s.textContent='Sending… '+p+'%'}};
x.onload=function(){if(x.status==200){b.style.width='100%';s.textContent='On the Kindle ✓'}else{s.textContent='Not sent: '+x.responseText}busy=false;next()};
x.onerror=function(){s.textContent='Not sent: the connection dropped. Is the Kindle page still open?';busy=false;next()};
x.send(f)}
</script></body></html>]]

--- Highlights and notes saved with "Save my notes" (Markdown files in KOReader's clipboard folder).
local function notesDir()
    return require("datastorage"):getFullDataDir() .. "/clipboard"
end

local NOTE_TYPES = { md = "text/markdown; charset=utf-8", txt = "text/plain; charset=utf-8",
    html = "text/html; charset=utf-8", json = "application/json" }

local function noteFiles()
    local out = {}
    local dir = notesDir()
    if lfs.attributes(dir, "mode") ~= "directory" then return out end
    for f in lfs.dir(dir) do
        local ext = f:match("%.(%w+)$")
        if ext and NOTE_TYPES[ext:lower()] and f:sub(1, 1) ~= "." then
            local a = lfs.attributes(dir .. "/" .. f)
            if a and a.mode == "file" then table.insert(out, { name = f, mtime = a.modification or 0, size = a.size or 0 }) end
        end
    end
    table.sort(out, function(a, b) return a.mtime > b.mtime end)
    return out
end

local function urlencode(s)
    return (s:gsub("[^%w%-%._~]", function(c) return string.format("%%%02X", c:byte()) end))
end

local function pageHtml()
    local items = {}
    local books = Kit.sortBooks(Kit.allBooks(), "title")
    for _, b in ipairs(books) do
        table.insert(items, "<li>" .. htmlEscape(b.title) .. (b.author ~= "" and (" &mdash; " .. htmlEscape(b.author)) or "") .. "</li>")
    end
    local notes = {}
    for i, f in ipairs(noteFiles()) do
        if i > 30 then break end
        table.insert(notes, string.format('<li><a href="/%s/notes/%s" download>%s</a> <span style="color:#777">%s</span></li>',
            Server.code, urlencode(f.name), htmlEscape(f.name), os.date("%d %b %Y", f.mtime)))
    end
    local notes_html = #notes > 0
        and ('<div class="notes"><h3>Your highlights &amp; notes</h3><p>Saved on the Kindle with Menu &rarr; More &rarr; Save my notes. Tap one to download it.</p><ul>' .. table.concat(notes) .. "</ul></div>")
        or ""
    local html = PAGE:gsub("%%COUNT%%", tostring(#books)):gsub("%%CODE%%", Server.code)
    html = html:gsub("%%NOTES%%", function() return notes_html end)
    return (html:gsub("%%BOOKS%%", function() return table.concat(items) end))
end

--- Serves one saved notes file. Only names from the folder listing are served (no paths).
local function serveNote(cl, target)
    local want = urldecode(target:match("^/notes/([^?]*)") or "")
    for _, f in ipairs(noteFiles()) do
        if f.name == want then
            local fh = io.open(notesDir() .. "/" .. f.name, "rb")
            if not fh then break end
            local body = fh:read("*a") or ""
            fh:close()
            local ext = f.name:match("%.(%w+)$"):lower()
            pcall(function()
                cl.sock:settimeout(5)
                cl.sock:send(string.format("HTTP/1.1 200 OK\r\nContent-Type: %s\r\nContent-Length: %d\r\nContent-Disposition: attachment; filename=\"%s\"\r\nConnection: close\r\nCache-Control: no-store\r\n\r\n",
                    NOTE_TYPES[ext], #body, (f.name:gsub("[^%w%-%._ ]", "_"))) .. body)
            end)
            cl.done = true
            return
        end
    end
    respond(cl, 404, "text/plain", "Not found.")
end

local function startUpload(cl, target, headers, rest)
    local name = cleanName(urldecode(target:match("[?&]name=([^&]*)") or ""))
    if name == "" then return respond(cl, 400, "text/plain", "No file name.") end
    local raw = util.trim(headers["content-length"] or "")
    local len = raw:match("^%d+$") and tonumber(raw)
    if not len or len == 0 then return respond(cl, 411, "text/plain", "Missing size.") end
    if not BOOK_TYPES[(name:match("%.([^.]+)$") or ""):lower()] then
        return reject(cl, 415, "This kind of file can't be read on the Kindle. EPUB works best.", len)
    end
    local other = Server.uploading
    if other and other ~= cl and clock() - other.t >= SILENT_S then -- its sender has gone, without a word
        closeClient(other)
        other.done, Server.uploading = true, nil
    end
    if Server.uploading and Server.uploading ~= cl then
        return reject(cl, 503, "Another book is arriving. Try again in a moment.", len)
    end
    local ok, du = pcall(util.diskUsage, Server.dir)
    if ok and du and du.available and len > du.available - 20 * 1024 * 1024 then
        return reject(cl, 507, "Not enough free space on the Kindle.", len)
    end
    if (headers["expect"] or ""):lower() == "100-continue" then
        pcall(cl.sock.send, cl.sock, "HTTP/1.1 100 Continue\r\n\r\n")
    end
    cl.tmp = string.format("%s/.hush-upload-%d-%d.part", Server.dir, os.time(), math.random(1, 999999))
    cl.fh = io.open(cl.tmp, "wb")
    if not cl.fh then return reject(cl, 500, "Could not write to the Kindle.", len) end
    Server.uploading = cl
    cl.name, cl.len, cl.got, cl.state = name, len, 0, "body"
    cl.final = uniquePath(Server.dir, name)
    if #rest > 0 then
        local part = rest:sub(1, len)
        if not cl.fh:write(part) then return Server.noSpace(cl) end
        cl.got = #part
    end
    if Server.on_event then Server.on_event("start", cl) end
end

--- The disk filled up mid-book: throw the partial file away and say so.
function Server.noSpace(cl)
    if cl.fh then pcall(cl.fh.close, cl.fh); cl.fh = nil end
    if cl.tmp then os.remove(cl.tmp) end
    if Server.uploading == cl then Server.uploading = nil end
    if Server.on_event and cl.name then pcall(Server.on_event, "failed", cl) end
    cl.name = nil
    reject(cl, 507, "The Kindle ran out of space.", cl.len and (cl.len - (cl.got or 0)) or 0)
end

local function readBody(cl)
    local deadline = time.now() + time.ms(150)
    while cl.got < cl.len do
        local data, err, partial = cl.sock:receive(math.min(65536, cl.len - cl.got))
        local chunk = data or partial
        if chunk and #chunk > 0 then
            if not cl.fh:write(chunk) then return Server.noSpace(cl) end
            cl.got = cl.got + #chunk
            cl.t = clock()
        end
        if err == "closed" then cl.done = true; return end
        if not data or time.now() > deadline then break end
    end
    if cl.got >= cl.len then
        local closed = cl.fh:close() -- a full disk often shows up only here
        cl.fh = nil
        if Server.uploading == cl then Server.uploading = nil end
        if not closed then
            os.remove(cl.tmp)
            if Server.on_event then pcall(Server.on_event, "failed", cl) end
            cl.name = nil
            return respond(cl, 507, "text/plain", "The Kindle ran out of space.")
        end
        local ok = os.rename(cl.tmp, cl.final)
        if not ok then
            os.remove(cl.tmp)
            if Server.on_event then pcall(Server.on_event, "failed", cl) end
            cl.name = nil
            return respond(cl, 500, "text/plain", "Could not save the book. Try a simpler file name.")
        end
        logger.info("Hush: received", cl.final, cl.len, "bytes")
        respond(cl, 200, "application/json", string.format("{\"ok\":true,\"name\":\"%s\"}", htmlEscape(cl.final:match("[^/]+$"))))
        if Server.on_event then Server.on_event("done", cl) end
    elseif Server.on_event then
        Server.on_event("progress", cl)
    end
end

--- Takes in (and throws away) the rest of a refused book: a browser shows the reason only after it has sent all.
local function drain(cl)
    local deadline = time.now() + time.ms(150)
    repeat
        local data, err, partial = cl.sock:receive(math.min(65536, cl.left))
        local chunk = data or partial
        if chunk and #chunk > 0 then
            cl.left = cl.left - #chunk
            cl.t = clock()
            cl.drain_until = cl.t + DRAIN_S
        end
        if err == "closed" or cl.left <= 0 then cl.done = true end
    until not data or cl.done or time.now() > deadline
    if clock() > math.min(cl.drain_until, cl.drain_max) then cl.done = true end
end

local function service(cl)
    if cl.state == "body" then return readBody(cl) end
    if cl.state == "drain" then return drain(cl) end
    local data, err, partial = cl.sock:receive(8192)
    local chunk = data or partial
    if chunk and #chunk > 0 then cl.buf = cl.buf .. chunk; cl.t = clock() end
    if err == "closed" then cl.done = true; return end
    local hend = cl.buf:find("\r\n\r\n", 1, true)
    if not hend then
        if #cl.buf > 32768 then respond(cl, 400, "text/plain", "Bad request.") end
        return
    end
    local head, rest = cl.buf:sub(1, hend - 1), cl.buf:sub(hend + 4)
    cl.buf = ""
    local method, target = head:match("^(%u+)%s+(%S+)")
    local headers = {}
    for k, v in head:gmatch("\r\n([^:\r\n]+):%s*([^\r\n]*)") do headers[k:lower()] = v end
    -- Every address starts with the code on the Kindle's screen.
    local code, path = (target or ""):match("^/(%d+)(.*)$")
    if code ~= Server.code then
        if target == "/favicon.ico" then return respond(cl, 404, "text/plain", "Not found.") end
        Server.wrong = (Server.wrong or 0) + 1
        return reject(cl, 403, "Please type the whole address shown on the Kindle, with the number at the end.",
            (tonumber(headers["content-length"]) or 0) - #rest)
    end
    target = path == "" and "/" or path
    cl.known = true
    if method == "GET" and (target == "/" or target:match("^/%?") or target == "/index.html") then
        return respond(cl, 200, "text/html; charset=utf-8", pageHtml())
    elseif method == "GET" and target:match("^/notes/") then
        return serveNote(cl, target)
    elseif (method == "PUT" or method == "POST") and target:match("^/upload") then
        startUpload(cl, target, headers, rest)
        if cl.state == "body" and not cl.done then return readBody(cl) end
        return
    end
    return respond(cl, 404, "text/plain", "Not found.")
end

function Server.newCode()
    Server.wrong = 0
    Server.code = string.format("%04d", math.random(0, 9999))
    if Server.on_event then pcall(Server.on_event, "code") end
end

function Server.poll()
    if not Server.sock then return end
    local busy = false -- only somebody with the right number keeps the page (and the Kindle) awake
    for _, cl in ipairs(Server.clients) do busy = busy or cl.known end
    if Server.clients[1] then Server.asked_t = clock() end
    if busy then
        Server.busy_t = clock()
    elseif clock() - Server.busy_t > IDLE_STOP_S then
        local tell = Server.on_event
        Server.stop()
        if tell then pcall(tell, "idle") end
        return
    end
    while true do
        local c = Server.sock:accept()
        if not c then break end
        Server.asked_t = clock()
        if #Server.clients >= MAX_CLIENTS then -- full: the longest silent connection makes room
            for i, cl in ipairs(Server.clients) do
                if not cl.known and cl.state == "head" then
                    closeClient(cl)
                    table.remove(Server.clients, i)
                    break
                end
            end
        end
        if #Server.clients >= MAX_CLIENTS then
            pcall(c.close, c)
        else
            c:settimeout(0)
            table.insert(Server.clients, { sock = c, buf = "", state = "head", t = clock(), born = clock() })
        end
    end
    for i = #Server.clients, 1, -1 do
        local cl = Server.clients[i]
        local ok, err = pcall(service, cl)
        if not ok then
            logger.warn("Hush: transfer error:", err)
            cl.done = true
        end
        if cl.done or clock() - cl.t > 60 or cl.state == "head" and clock() - cl.born > 15 then
            closeClient(cl)
            table.remove(Server.clients, i)
        end
    end
    if (Server.wrong or 0) > MAX_WRONG_CODES then
        local tell = Server.on_event
        Server.stop()
        if tell then pcall(tell, "blocked") end
    end
end

--- code: the number this page had before (after sleep an address that is open on a phone stays good).
function Server.start(dir, on_event, code)
    if Server.sock then
        Server.on_event = on_event
        return true
    end
    local socket = require("socket")
    local srv, err = socket.bind("*", PORT)
    if not srv then return false, err end
    srv:settimeout(0)
    Server.sock, Server.dir, Server.on_event, Server.clients = srv, dir, on_event, {}
    Server.uploading, Server.busy_t, Server.asked_t = nil, clock(), nil
    math.randomseed(os.time() + math.floor(os.clock() * 1e6) + (tonumber(tostring({}):match("0x(%x+)") or "0", 16) or 0) % 1e6)
    if code then Server.wrong, Server.code = 0, code else Server.newCode() end
    -- Partial files from a transfer that was cut off (KOReader closed mid-book)
    pcall(function()
        for f in lfs.dir(dir) do
            if f:match("^%.hush%-upload%-.*%.part$") then os.remove(dir .. "/" .. f) end
        end
    end)
    firewall(true)
    keepAwake(true)
    -- (KOReader looks 20 times a second. While nobody has asked for anything for ten seconds, 4 times will do.)
    local often = UIManager.ZMQ_TIMEOUT
    Server.zmq = {
        waitEvent = function()
            local ok, err = pcall(Server.poll)
            if often and Server.sock then -- (poll may have ended it all: then the old value is back already)
                UIManager.ZMQ_TIMEOUT = Server.asked_t and clock() - Server.asked_t < 10 and often or 250 * 1000
            end
            if not ok then logger.warn("Hush: transfer poll failed:", err) end
            return nil
        end,
        stop = function() -- KOReader is closing (for example for the USB cable)
            local quit = Server.on_quit
            Server.stop()
            if quit then pcall(quit) end
        end,
    }
    Server.zmq.often = often
    UIManager:insertZMQ(Server.zmq)
    logger.info("Hush: book transfer server listening on port", PORT)
    return true
end

function Server.stop()
    if not Server.sock then return end
    for _, cl in ipairs(Server.clients) do closeClient(cl) end
    Server.clients = {}
    pcall(Server.sock.close, Server.sock)
    Server.sock = nil
    Server.on_event, Server.on_quit = nil, nil
    if Server.zmq then
        local z = Server.zmq
        Server.zmq = nil
        pcall(UIManager.removeZMQ, UIManager, z)
        if z.often then UIManager.ZMQ_TIMEOUT = z.often end
    end
    Server.uploading = nil
    firewall(false)
    keepAwake(false)
    logger.info("Hush: book transfer server stopped")
end

--- After a crash the server never stopped: close the firewall port and let the Kindle sleep again.
--- Called once when KOReader starts.
function Server.cleanupAfterCrash()
    if Server.sock then return end
    local ok, PluginShare = pcall(require, "pluginshare")
    if ok and PluginShare.keepalive then return end -- something else keeps the Kindle awake on purpose
    firewall(false)
    if Device:isKindle() then
        os.execute("lipc-set-prop com.lab126.powerd preventScreenSaver 0 2>/dev/null")
    end
end

local function localIp()
    local ok, ip = pcall(function()
        local u = require("socket").udp()
        u:setpeername("192.0.2.1", 80)
        local addr = u:getsockname()
        u:close()
        return addr
    end)
    if ok and ip and ip ~= "0.0.0.0" and ip ~= "127.0.0.1" then return ip end
    local ok2, NetInfo = pcall(require, "ffi/netinfo")
    if ok2 then
        local ni = NetInfo:new()
        local found
        for _, iface in ipairs(ni:retrieve()) do
            if iface.ipv4 and iface.name ~= "lo" and not found then found = iface.ipv4 end
        end
        ni:free()
        return found
    end
end

-- Page -----------------------------------------------------------------------------------------------
local TransferPage = Screens.Page:extend{ name = "hush_transfer" }

function TransferPage:init()
    self.received = {}
    -- Wi-Fi drains the battery; if it was off before, switch it off again when leaving.
    self.wifi_was_on = true
    pcall(function() self.wifi_was_on = NetworkMgr:isWifiOn() end)
    self.status = "Starting\u{2026}"
    Screens.Page.init(self)
    UIManager:nextTick(function() self:start() end)
end

function TransferPage:start()
    if self._closed or self.plugin and self.plugin._suspended then return end
    if not NetworkMgr:isConnected() then
        self.status = "Connecting to Wi-Fi\u{2026}"
        self:refresh()
        NetworkMgr:runWhenConnected(function() if not self._closed then self:start() end end)
        UIManager:scheduleIn(20, function()
            if not self._closed and not Server.sock then
                self.status = "Wi-Fi is not connected. Turn it on (More \u{2192} Wi-Fi), then tap Start again."
                self.stopped = true
                self:refresh()
            end
        end)
        return
    end
    local ok, err = Server.start(Kit.homeDir(), function(ev, cl) self:onTransfer(ev, cl) end, self.had_code and Server.code)
    self.had_code = ok
    if not ok then
        logger.warn("Hush: transfer did not start:", err)
        self.status = "Sending could not start. Tap Start again. If that does not help, restart the Kindle."
        self.stopped = true -- offers "Start again"
        self:refresh()
        return
    end
    Server.on_quit = function() self:wifiSaver(true) end
    self.ip = localIp()
    self.stopped = nil
    self.status = "Waiting for books\u{2026}"
    self:refresh()
end

function TransferPage:onTransfer(ev, cl)
    if ev == "start" then
        self.status = string.format("Receiving \u{201C}%s\u{201D}\u{2026}", cl.name)
    elseif ev == "progress" then
        local now = os.time()
        if self.last_progress == now then return end
        self.last_progress = now
        self.status = string.format("Receiving \u{201C}%s\u{201D}  %d%%", cl.name, math.floor(cl.got * 100 / math.max(1, cl.len)))
    elseif ev == "done" then
        table.insert(self.received, 1, cl.final:match("[^/]+$"))
        self.status = "Waiting for more books\u{2026}"
        Kit.refresh()
    elseif ev == "failed" then
        self.status = string.format("\u{201C}%s\u{201D} did not arrive completely.", cl.name)
    elseif ev == "idle" then
        self.stopped = true
        self.status = "Stopped after 15 minutes without a book, to save the battery."
        self:wifiSaver()
        self._wifi_done = nil
    elseif ev == "blocked" then
        self.stopped = true
        self.status = "Stopped: too many wrong addresses were tried. Tap Start again for a new number."
        self.had_code = nil
        self:wifiSaver()
        self._wifi_done = nil
    end
    self:refresh()
end

--- Leaves the page, but asks first while a book is still arriving.
function TransferPage:leave(go)
    if not Server.uploading then return go() end
    Screens.confirm{ title = "A book is still arriving", text = "If you leave now, it is not saved.",
        ok_text = "Leave anyway", on_ok = go }
end

function TransferPage:wifiSaver(now)
    if self.wifi_was_on or self._wifi_done then return end
    self._wifi_done = true
    local on = false
    pcall(function() on = NetworkMgr:isWifiOn() end)
    if on then
        local function off() pcall(NetworkMgr.toggleWifiOff, NetworkMgr, nil, false) end
        if now then off() else UIManager:nextTick(off) end
    end
end

function TransferPage:back()
    self:wifiSaver()
    Server.stop()
    Kit.refresh()
    Screens.Page.back(self)
end

function TransferPage:onCloseWidget()
    self:wifiSaver()
    Server.stop()
    Screens.Page.onCloseWidget(self)
end

function TransferPage:build()
    local CW = self.content_w
    local inner = CW - 2 * S(28) - 2 * S(3)
    local vg = VerticalGroup:new{ align = "left" }
    table.insert(vg, Kit.header("Send books over Wi-Fi", CW, {
        { text = "\u{2039} Back", callback = function() self:leave(function() self:back() end) end },
    }, self))
    table.insert(vg, Kit.vspace(24))
    if not self.stopped then
        local addr = Server.sock and self.ip and string.format("%s:%d/%s", self.ip, PORT, Server.code) or nil
        table.insert(vg, Kit.card(VerticalGroup:new{
            align = "left",
            Kit.text{ text = "On your phone or computer, open this address in a web browser:", size = 18, width = inner },
            Kit.vspace(20),
            Kit.text{ text = addr or "\u{2026}", kind = "bold", size = 32, width = inner, align = "center" },
            Kit.vspace(20),
            Kit.text{ text = "It must be on the same Wi-Fi as this Kindle. Keep this page open while sending; the Kindle stays awake until you leave it.", size = 16, gray = true, width = inner },
        }, { width = CW }))
        table.insert(vg, Kit.vspace(24))
    end
    local st = VerticalGroup:new{ align = "left",
        Kit.text{ text = self.status, kind = "bold", size = 19, width = inner },
    }
    if #self.received > 0 then
        table.insert(st, Kit.vspace(16))
        table.insert(st, Kit.text{ text = string.format("Received %d book%s:", #self.received, #self.received == 1 and "" or "s"), size = 16, gray = true })
        for i = 1, math.min(6, #self.received) do
            table.insert(st, Kit.vspace(6))
            table.insert(st, Kit.text{ text = "\u{2713}  " .. self.received[i], size = 17, width = inner, lines = 1 })
        end
    end
    table.insert(vg, Kit.card(st, { width = CW }))
    local buttons = Kit.buttonRow({
        { text = "Done", bold = false, callback = function() self:leave(function() self:back() end) end },
        self.stopped and { text = "Start again", primary = true, callback = function() self:start() end }
        or { text = "Open library", primary = #self.received > 0, callback = function()
            self:leave(function()
                Server.stop()
                Kit.refresh()
                self.plugin:go("library", self)
            end)
        end },
    }, CW, S(20), S(100), self)
    return Kit.pinBottom(vg, self.full_h, buttons, 16)
end

return { Server = Server, Page = TransferPage, PORT = PORT }
