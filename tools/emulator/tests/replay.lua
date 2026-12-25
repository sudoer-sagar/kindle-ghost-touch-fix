-- Replays the GhostLab recording through the real input pipeline; firewall on, then off.
local T = HUSHTEST
local Device = require("device")
local api = require("hush_touch")
local path = (os.getenv("HUSH_TESTS_DIR") or ".") .. "/recording.csv"
local phases, rows = {}, {}
for line in io.lines(path) do
    local k = line:sub(1, 1)
    local f = {}
    for v in line:gmatch("[^,]*") do table.insert(f, v) end
    -- gmatch with * yields empty matches between commas; compact
    local g = {}
    for part in (line .. ","):gmatch("([^,]*),") do table.insert(g, part) end
    if k == "P" then table.insert(phases, { t = tonumber(g[2]), name = g[3] })
    elseif k == "R" then
        local sec, usec = g[3]:match("(%d+)%.(%d+)")
        table.insert(rows, { m = tonumber(g[2]), sec = tonumber(sec), usec = tonumber(usec), type = tonumber(g[4]), code = tonumber(g[5]), value = tonumber(g[6]) })
    end
end
local function phaseAt(m)
    local cur = phases[1].name
    for _, p in ipairs(phases) do if p.t <= m then cur = p.name end end
    return cur
end
local function replay(label)
    local counts, list = {}, {}
    for _, r in ipairs(rows) do
        local ev = { type = r.type, code = r.code, value = r.value, time = { sec = r.sec, usec = r.usec } }
        Device.input:eventAdjustHook(ev)
        local out = Device.input:handleTouchEv(ev)
        if out then
            for _, e in ipairs(out) do
                local g = e.args[1]
                local ph = phaseAt(r.m)
                if g.ges ~= "touch" and not g.ges:match("pan") and not g.ges:match("release") then -- finished gestures
                    counts[ph] = (counts[ph] or 0) + 1
                    counts.all = (counts.all or 0) + 1
                    if ph == "intro" or ph:match("rest") then counts.idle = (counts.idle or 0) + 1 end
                end
                table.insert(list, string.format("%-16s %-8s %s (%d,%d)", ph, g.ges, g.direction or "", g.pos and g.pos.x or -1, g.pos and g.pos.y or -1))
            end
        end
    end
    T.log("==", label, "gestures:", #list)
    for _, l in ipairs(list) do T.log("  ", l) end
    local s = api.stats
    T.log("  passed", s.passed, "band", s.band, "weak", s.weak, "multi", s.multi, "short", s.short, "slide", s.slide, "stuck", s.stuck, "storms", s.storms)
    return counts
end
T.run{
  {2, function()
      T.log("safe area", api.viewport and (api.viewport.y .. "+" .. api.viewport.h) or "none", "screen", Device.screen:getWidth(), Device.screen:getHeight())
      local on = replay("FIREWALL ON")
      T.eq(on.all, 17, "the recording's own taps, holds and swipes come through")
      T.eq(on.idle or 0, 0, "nothing happens while no finger was there")
      api.enabled = false
      for k in pairs(api.stats) do if k ~= "since" then api.stats[k] = 0 end end
      local off = replay("FIREWALL OFF")
      T.check((off.idle or 0) > 40, "without the shield the ghosts act by themselves", off.idle)
      api.enabled = true
  end},
}
