-- Shared by refresh.lua, refresh-on.lua and performance.lua: a record of what goes to the panel.
local R = { T = HUSHTEST, UIManager = require("ui/uimanager"), Event = require("ui/event"), api = require("hush_touch") }
local T = R.T
function R.K() return require("hushkit") end
function R.S() return require("hushscreens") end
local log = {}
R.api.trace = function(kind, x, y, w, h) log[#log + 1] = { kind, x, y, w, h } end
function R.clear() log = {} end
function R.log() return log end
function R.n(kind) local c = 0; for _, e in ipairs(log) do if e[1] == kind then c = c + 1 end end; return c end
function R.all() local t = {}; for _, e in ipairs(log) do t[#t + 1] = string.format("%s %d,%d %dx%d", e[1], e[2], e[3], e[4], e[5]) end; return table.concat(t, " | ") end
function R.strips() local c = 0; for _, e in ipairs(log) do if e[5] <= 170 and e[4] == 1072 and e[1] == "refreshUIImp" then c = c + 1 end end; return c end
function R.flashes() return R.n("clean") + R.n("settle") + R.n("refreshFullImp") + R.n("refreshFlashUIImp") + R.n("refreshFlashPartialImp") end
-- one clean refresh of the whole panel, and nothing else apart from the strips' own small ones
function R.oneClean(what)
    local e
    for _, l in ipairs(log) do if l[1] == "clean" then e = l end end
    T.check(R.n("clean") == 1 and #log - R.strips() == 1 and e[2] == 0 and e[3] == 0 and e[4] == 1072 and e[5] == 1448, what, R.all())
end
function R.turn() T.tap(900, 760) end
return R
