--[[
Hush: what goes on inside the Kindle when the line to the computer drops.
The helper (hush-usb.sh) heals such a dropout within a second or two. What makes the line drop is not known yet: two real
ones began exactly 2253.000 s apart by the Kindle's own clock, and no log had a word about it. So this small recorder
looks 20 times a second at the state of the line and at the counters of the Kindle's parts, and every other second at how
often each program has woken up. It only reads, and it only writes when the line drops: the four seconds before and the
three after go to OUT (the helper puts them into koreader/hush/line.log).
luajit hush-usb-line.lua OUT STATE-FILE     runs from /var/tmp and keeps no file open on the shared drive
]]
local ffi = require("ffi")
ffi.cdef[[
typedef struct { long s; long ns; } hush_ts;
int clock_gettime(int, hush_ts *);
int usleep(unsigned);
int getppid(void);
void *opendir(const char *);
int closedir(void *);
struct hush_dirent { unsigned long long ino; long long off; unsigned short len; unsigned char type; char name[256]; };
struct hush_dirent *readdir64(void *);
]]
local OUT, STATE = arg[1], arg[2]
local DIR = OUT:match("^.*/") or ""
local KEEP, PEOPLE, MOST = 140, 6, 6 -- looks and lists of programs kept; dropouts written down per session
local ts = ffi.new("hush_ts")
local function now()
    ffi.C.clock_gettime(1, ts)
    return tonumber(ts.s) + tonumber(ts.ns) / 1e9
end
local function read(path)
    local f = io.open(path, "rb")
    if not f then return "" end
    local s = f:read("*a")
    f:close()
    return s or ""
end
local lines = {}
local function note(...) lines[#lines + 1] = string.format(...) end
local function write()
    local f = io.open(OUT, "a")
    if f then
        f:write(table.concat(lines, "\n"), "\n")
        f:close()
    end
    lines = {}
end

-- The Kindle's parts: how often each has asked for attention since the start.
local parts = {}
local function counters(text)
    local list = {}
    for id, count, what in text:gmatch("\n%s*(%d+):%s+(%d+)%s+([^\n]+)") do
        list[id] = tonumber(count)
        if not parts[id] then
            parts[#parts + 1] = id
            parts[id] = what:gsub("%s+", " ")
        end
    end
    return list
end
-- The helper lets go of the line itself when it offers the drive anew (hush-usb.sh, let_go). That is no dropout.
local function on_purpose()
    local up = tonumber(read("/proc/uptime"):match("^%d+")) or 0
    local when = tonumber(read(DIR .. "off"):match("^%d+") or read(DIR .. "off.done"):match("^%d+"))
    return when and up - when < 12
end
-- The programs: how often each has woken up so far.
local who = {}
local function programs()
    local list, dir = { t = now() }, ffi.C.opendir("/proc")
    if dir == nil then return list end
    while true do
        local e = ffi.C.readdir64(dir)
        if e == nil then break end
        local pid = ffi.string(e.name):match("^%d+$")
        if pid then
            local s, n = read("/proc/" .. pid .. "/status"), 0
            for c in s:gmatch("ctxt_switches:%s+(%d+)") do n = n + tonumber(c) end
            who[pid] = s:match("Name:%s+(%S+)") or who[pid]
            list[pid] = n
        end
    end
    ffi.C.closedir(dir)
    return list
end

local looks, turns, at = {}, {}, 0
local first, began = counters(read("/proc/interrupts")), now()
local function dump(why)
    for _, look in pairs(looks) do look.c = look.c or counters(look.raw) end
    local last = looks[at % KEEP]
    note("== %s: %s", os.date("%Y-%m-%d %H:%M:%S"), why)
    local d = {}
    for _, id in ipairs(parts) do
        d[#d + 1] = string.format("%s %s = %d", id, parts[id], (last.c[id] or 0) - (first[id] or 0))
    end
    note("in %d s: %s", last.t - began, table.concat(d, " | "))
    for i = math.max(2, at - KEEP + 2), at do
        local a, b = looks[(i - 1) % KEEP], looks[i % KEEP]
        d = {}
        for _, id in ipairs(parts) do
            local more = (b.c[id] or 0) - (a.c[id] or 0)
            if more > 0 then d[#d + 1] = id .. "+" .. more end
        end
        note("%.4f %s %s", b.t, b.s, table.concat(d, " "))
    end
    for i = 2, #turns do
        local a, b = turns[i - 1], turns[i]
        d = {}
        for pid, n in pairs(b) do
            if pid ~= "t" and n > (a[pid] or 0) then d[#d + 1] = { n - (a[pid] or 0), (who[pid] or "?") .. "(" .. pid .. ")" } end
        end
        table.sort(d, function(x, y) return x[1] > y[1] end)
        for k, v in ipairs(d) do d[k] = v[2] .. "+" .. v[1] end
        note("%.3f-%.3f %s", a.t, b.t, table.concat(d, " ", 1, math.min(#d, 40)))
    end
    write()
end

local before, due, dumps = nil, nil, 0
local helper = ffi.C.getppid()
while dumps < MOST and ffi.C.getppid() == helper do
    local state = read(STATE):gsub("%s+$", "")
    at = at + 1
    looks[at % KEEP] = { t = now(), s = state, raw = read("/proc/interrupts") }
    if at % 40 == 0 then
        turns[#turns + 1] = programs()
        if #turns > PEOPLE then table.remove(turns, 1) end
    end
    if before == "configured" and state ~= before and not due and not on_purpose() then
        due = now() + 3
        note("-- %.4f the line went from %s to %s; the timers a moment later:", now(), before, state)
        note("%s", (read("/proc/timer_list"):sub(1, 12000):gsub("%s*\n%s*#? *expires", " expires")))
    end
    before = state
    if due and now() >= due then
        due, dumps = nil, dumps + 1
        dump("the line dropped")
    end
    ffi.C.usleep(48000)
end
