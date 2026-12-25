local T = HUSHTEST
local Device = require("device")
local UIManager = require("ui/uimanager")
local time = require("ui/time")
local C = T.C
local inp = Device.input
local api = require("hush_touch")
local function ev(typ, code, value, t)
    return { type = typ, code = code, value = value, time = { sec = math.floor(t / 1e6), usec = t % 1e6 } }
end
-- feed raw events through adjust hooks + touch handler, without dispatching gestures to the UI
local function feed(list)
    local n = 0
    for _, e in ipairs(list) do
        inp:eventAdjustHook(e)
        local ok, r = pcall(inp.handleTouchEv, inp, e)
        if not ok then T.log("CRASH in handleTouchEv:", r); T.crashes = (T.crashes or 0) + 1 end
        if ok and r then n = n + #r end
    end
    return n
end
local function scenarioA()
    -- finger down, KOReader blocks input (book opening), finger keeps moving, input restored, more moves, lift
    local t = time.to_us(time.now())
    local g = 0
    g = g + feed{ ev(3, C.SLOT, 0, t), ev(3, C.TID, 501, t), ev(3, C.X, 500, t), ev(3, C.Y, 700, t), ev(0, 0, 0, t) }
    inp:inhibitInput(true)
    feed{ ev(3, C.SLOT, 0, t + 1e5), ev(3, C.X, 510, t + 1e5), ev(0, 0, 0, t + 1e5) }
    inp:inhibitInput(false)
    -- a second ghost contact appears in slot 1 with only an x, then the original finger moves and lifts
    g = g + feed{ ev(3, C.SLOT, 1, t + 2e5), ev(3, C.X, 300, t + 2e5), ev(0, 0, 0, t + 2e5) }
    g = g + feed{ ev(3, C.SLOT, 0, t + 3e5), ev(3, C.X, 520, t + 3e5), ev(0, 0, 0, t + 3e5) }
    g = g + feed{ ev(3, C.SLOT, 1, t + 4e5), ev(3, C.TID, 502, t + 4e5), ev(3, C.Y, 900, t + 4e5), ev(0, 0, 0, t + 4e5) }
    g = g + feed{ ev(3, C.SLOT, 0, t + 5e5), ev(3, C.TID, -1, t + 5e5), ev(0, 0, 0, t + 5e5) }
    g = g + feed{ ev(3, C.SLOT, 1, t + 6e5), ev(3, C.TID, -1, t + 6e5), ev(0, 0, 0, t + 6e5) }
    return g
end
local function fuzz(frames, seed)
    math.randomseed(seed)
    local t = time.to_us(time.now())
    local g, tid = 0, 1000
    for i = 1, frames do
        t = t + math.random(5, 40) * 1000
        local list = {}
        local nslots = math.random(1, 2)
        for _ = 1, nslots do
            local slot = math.random(0, 2)
            table.insert(list, ev(3, C.SLOT, slot, t))
            local r = math.random()
            if r < 0.12 then tid = tid + 1; table.insert(list, ev(3, C.TID, tid, t))
            elseif r < 0.22 then table.insert(list, ev(3, C.TID, -1, t)) end
            local r2 = math.random()
            if r2 < 0.6 then table.insert(list, ev(3, C.X, math.random(0, 1071), t)) end
            if r2 > 0.3 then table.insert(list, ev(3, C.Y, math.random(0, 1447), t)) end
        end
        table.insert(list, ev(0, 0, 0, t))
        g = g + feed(list)
        local r3 = math.random()
        if r3 < 0.004 then inp:resetState()
        elseif r3 < 0.008 then inp:inhibitInput(true)
        elseif r3 < 0.016 then inp:inhibitInput(false) end
    end
    inp:inhibitInput(false)
    return g
end
local function stats(label)
    local s = api.stats
    T.log(label, "passed", s.passed, "band", s.band, "multi", s.multi, "weak", s.weak, "orphan", s.orphan,
        "desync", s.desync, "recovered", s.recovered, "crashes", T.crashes or 0)
end
T.run{
  {3, function()
      T.log("scenario A gestures:", scenarioA()); stats("after A:")
  end},
  {0.5, function() T.log("fuzz ON gestures:", fuzz(30000, 7)); stats("after fuzz ON:") end},
  {1, function()
      api.enabled = false
      local before = api.stats.recovered
      T.log("fuzz OFF gestures:", fuzz(30000, 7)); T.log("stock KOReader errors caught by safety net:", api.stats.recovered - before)
      api.enabled = true
      inp:resetState()
  end},
  {1, function() api.clearSpots(); local g = T.touch(536, 760, 150); T.check(#g > 0 and g[#g].args[1].ges == "tap", "clean tap after fuzz") end},
  {1, function() local g = T.touch(900, 700, 200, 200, 710); T.check(#g > 0, "clean swipe after fuzz", #g); T.eq(T.crashes or 0, 0, "no crash in KOReader's gesture code") end},
}
