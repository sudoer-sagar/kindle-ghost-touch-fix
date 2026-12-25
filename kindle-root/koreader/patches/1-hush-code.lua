--[[
Hush: KOReader's own program as one ready-made file.

A start reads and compiles about 250 small program files, each through the Kindle's slow file layer: 0.9 seconds,
1.7 when the drive was just handed back by a computer or the Kindle was restarted. Hush keeps the compiled form
of all of them in one packed file, hush/code.bin (made by plugins/hush.koplugin/hushcode.lua, in the background),
and the next start takes them from there in a fraction of that time. The file has two parts: what KOReader needs
until Home is on the screen, and the reading code, which is unpacked when it is first asked for.

The file is used only when it is certain to be right:
- it was made from this version of KOReader (git-rev) by this very LuaJIT, and its checksums are right,
- the last start with it worked: hush/code.try is written here, and removed when KOReader is up.
Otherwise it is thrown away, KOReader starts from its own files as always, and a new one is made later. After two
failed starts in a row it is left alone (hush/code.failed). After 3 good starts it gets one more chance; if that
fails too, the wait doubles each time (6, 12 ... 96 good starts). Program files that were changed by hand are
noticed after the start, and count from the next start on.
To do without it for good, create an empty file koreader/hush/no-code.
]]

local ffi, bit = require("ffi"), require("bit")
local C = ffi.C
require("ffi/posix_h")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local zstd = require("ffi/zstd")

local dir = require("datastorage"):getDataDir() .. "/hush"
local api = {
    file = dir .. "/code.bin", try = dir .. "/code.try", off = dir .. "/no-code", failed = dir .. "/code.failed",
    used = nil,   -- the modules in the file: { { name, path, size, time of the last change }, ... }
    taken = 0,    -- how many were taken from it
    ms = 0,       -- how long reading and unpacking took
    before = {},  -- modules that were there before this patch: no use for them in the file
}
package.loaded["hush_code"] = api
for name in pairs(package.loaded) do api.before[name] = true end

local ts = ffi.new("struct timespec")
local function now()
    C.clock_gettime(C.CLOCK_MONOTONIC, ts)
    return tonumber(ts.tv_sec) * 1000 + tonumber(ts.tv_nsec) / 1e6
end

--- What compiled code depends on.
function api.key()
    local f = io.open("git-rev", "r")
    local version = f and f:read("*l") or "?"
    if f then f:close() end
    local size = lfs.attributes("luajit", "size") or 0
    return (table.concat({ version, jit.version, jit.arch, size }, " "):gsub("%s+", "_"))
end

--- With this version of KOReader: how many starts with it failed, the good starts since, and how many of those
--- it takes before it is tried again.
local function failures()
    local f = io.open(api.failed, "r")
    local s = f and f:read("*a") or ""
    if f then f:close() end
    local n, key = s:match("^(%d+) (%S+)")
    if key ~= api.key() then return 0, 0, 3 end
    local good, wait = s:match("^%d+ %S+ (%d+) (%d+)")
    return tonumber(n), tonumber(good) or 0, tonumber(wait) or 3
end

local function record(n, good, wait)
    local f = io.open(api.failed, "w")
    if f then f:write(n, " ", api.key(), " ", good, " ", wait, "\n"); f:close() end
end

--- Is it switched off, or given up (for now)?
function api.stopped()
    local n, good, wait = failures()
    return lfs.attributes(api.off, "mode") ~= nil or n >= 2 and good < wait
end

--- A checksum of a string, four bytes at a time.
function api.sum(s)
    local tobit = bit.tobit
    local p, n = ffi.cast("const int32_t *", s), math.floor(#s / 4)
    local a, b = 1, 0
    for i = 0, n - 1 do
        a = tobit(a + p[i])
        b = tobit(b + a)
    end
    for i = n * 4 + 1, #s do
        a = tobit(a + s:byte(i))
        b = tobit(b + a)
    end
    return bit.tohex(a) .. bit.tohex(b)
end

--- Packs a string (for hushcode.lua).
function api.pack(s)
    local buf, n = zstd.zstd_compress(s, #s, 9)
    local packed = ffi.string(buf, n)
    C.free(buf)
    return packed
end

local function unpacked(s, sum)
    if api.sum(s) ~= sum then return nil end
    local buf, n = zstd.zstd_uncompress(s, #s)
    local body = ffi.string(buf, n)
    C.free(buf)
    return body
end

local bodies, index = {}, {} -- [part] = its compiled code; [module] = { part, first byte, last byte, path }
local second                 -- { where it begins, size, checksum }, until it is asked for

local function read()
    if api.stopped() then return nil end
    local f = io.open(api.file, "rb")
    if not f then return nil end
    if lfs.attributes(api.try, "mode") then
        f:close()
        local n, _, wait = failures()
        record(n + 1, 0, n >= 2 and math.min(wait * 2, 96) or 3) -- (a second chance that failed: wait longer)
        return nil, "the last start with it did not work"
    end
    local head, line = f:read("*l"), f:read("*l")
    if head ~= "HUSHCODE2 " .. api.key() then
        f:close()
        return nil, "made for another version"
    end
    local count, size, sum, size2, sum2 = (line or ""):match("^(%d+) (%d+) (%x+) (%d+) (%x+)$")
    size, size2 = tonumber(size), tonumber(size2)
    local from = f:seek()
    local whole = size and f:seek("end") == from + size + size2
    f:seek("set", from)
    local packed = whole and f:read(size)
    f:close()
    local body = packed and unpacked(packed, sum)
    if not body then return nil, "damaged" end
    local list, at, places = {}, 1, { 1, 1 }
    for i = 1, tonumber(count) do
        local stop = body:find("\n", at, true)
        local name, path, bytes, changed, part, length = body:sub(at, stop - 1):match("^([^\t]+)\t([^\t]+)\t(%d+)\t(%d+)\t([12])\t(%d+)$")
        part, length = tonumber(part), tonumber(length)
        list[i] = { name, path, tonumber(bytes), tonumber(changed) }
        index[name] = { part, places[part], places[part] + length - 1, path }
        places[part] = places[part] + length
        at = stop + 1
    end
    for _, place in pairs(index) do -- (the code of the first part follows the list)
        if place[1] == 1 then place[2], place[3] = place[2] + at - 1, place[3] + at - 1 end
    end
    -- From here on a start that fails is this file's fault until proven otherwise.
    f = io.open(api.try, "w")
    if not f then return nil end
    f:close()
    bodies[1], second = body, { from + size, size2, sum2 }
    return list
end

local function readSecond()
    local s = second
    second = nil
    local f = s and io.open(api.file, "rb")
    if not f then return end
    f:seek("set", s[1])
    local packed = f:read(s[2])
    f:close()
    bodies[2] = packed and #packed == s[2] and unpacked(packed, s[3]) or nil
    if not bodies[2] then -- (the reading code then comes from its own files, and the next start makes a new file)
        logger.warn("Hush: the ready-made program's second part is damaged")
        os.remove(api.file)
    end
end

local from = now()
local ok, list, why = pcall(read)
if not ok then list, why = nil, list end
if list then
    api.used = list
    table.insert(package.loaders, 2, function(name)
        local place = index[name]
        if not place then return end
        if place[1] == 2 and second then
            local t = now()
            pcall(readSecond)
            api.ms = api.ms + now() - t
        end
        local body = bodies[place[1]]
        local fn = body and loadstring(body:sub(place[2], place[3]), "@" .. place[4])
        if fn then api.taken = api.taken + 1 end
        return fn
    end)
elseif why then
    index = {}
    logger.warn("Hush: the ready-made program is not used:", why)
    os.remove(api.file)
    os.remove(api.try)
end
api.ms = now() - from

--- KOReader is up, or ended the way it should: the file is a good one. A start without it, after it was given
--- up, counts towards its next chance.
function api.good()
    if api.is_good then return end
    api.is_good = true
    if api.used then
        os.remove(api.try)
        os.remove(api.failed)
        return
    end
    local n, good, wait = failures()
    if n >= 2 and good < wait then record(n, good + 1, wait) end
end

--- Nothing more is needed from it.
function api.release()
    api.good()
    bodies, index, second = {}, {}, nil
end
