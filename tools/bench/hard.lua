--[[ The hard cases: every weakness that the attacks on the filter turned up, as a test each (see docs/testing.md).
A scenario file: returns { { name, function(B) ... end }, ... }; every one runs with the panel's own settings and with
the raised thresholds ("tuned", where contacts look smaller). ]]
local list = {}
local function add(name, f)
    list[#list + 1] = { name, f }
    list[#list + 1] = { name .. " (tuned)", function(B)
        B.api.tuneChip = function() end -- (there is no chip here; keep the state as set)
        B.api.tuned = true
        f(B)
    end }
end
add("second thumb lifts first, 60 pairs", function(B)
    for i = 0, 59 do
        B.finger{ at = i * 900, x = 838, y = 656 + i, size = 31, ms = 226, want = "tap" }
        B.finger{ at = i * 900 + 40, x = 222, y = 491 + i, size = 33, ms = 120 + i, want = "tap" }
    end
end)
add("two-thumb typing keeps the order", function(B)
    B.finger{ at = 0, x = 838, y = 1056, size = 31, ms = 226, want = "tap", exact = true }
    B.finger{ at = 40, x = 222, y = 1091, size = 33, ms = 150, want = "tap", exact = true }
    B.expect("first finger's tap first", function(r)
        local t = {}
        for _, g in ipairs(r.gestures) do if g.ges == "tap" then t[#t + 1] = g.x end end
        return t[1] == 838 and t[2] == 222
    end)
end)
add("thumb rests at the side, other hand turns pages", function(B)
    B.finger{ at = 0, x = 30, y = 700, size = 70, ms = 20000, want = false }
    for i = 0, 11 do B.finger{ at = 200 + i * 1500, x = 900, y = 700, size = 26, ms = 180, want = "tap" } end
    B.expect("no long press from the thumb", function(r) for _, g in ipairs(r.gestures) do if g.ges == "hold" then return false end end return true end)
end)
add("thumb rests on the text, other hand turns pages", function(B)
    B.finger{ at = 0, x = 150, y = 900, size = 40, ms = 9000, want = "any" }
    for i = 0, 4 do B.finger{ at = 1000 + i * 1500, x = 850, y = 700, size = 30, ms = 180, want = "tap" } end
end)
add("tap in the same place after KOReader reset itself", function(B)
    for i = 0, 9 do
        B.finger{ at = i * 2000, x = 500, y = 700, size = 30, ms = 150, want = "tap" }
        B.reset(i * 2000 + 700)
        B.finger{ at = i * 2000 + 1000, x = 500, y = 700, size = 30, ms = 150, want = "tap" }
    end
end)
add("reset or wake while a finger is down", function(B)
    B.finger{ at = 0, x = 500, y = 700, size = 30, ms = 200, want = false }
    B.wake(100)
    for i = 1, 5 do B.finger{ at = 100 + i * 400, x = 500, y = 700 + i, size = 30, ms = 150, want = "tap" } end
    B.finger{ at = 5000, x = 500, y = 700, size = 30, ms = 200, want = false }
    B.reset(5060)
    for i = 1, 5 do B.finger{ at = 5000 + i * 450, x = 500, y = 700 + i, size = 30, ms = 150, want = "tap" } end
end)
add("light taps after a small ghost at the same place", function(B)
    B.wake(10)
    B.ghost{ at = 1000, x = 800, y = 1080, size = 12, ms = 100, slot = 0 }
    for i = 0, 5 do B.finger{ at = 4000 + i * 1000, x = 800, y = 1060, size = 22, ms = 180, want = "tap" } end
end)
add("a refused light tap does not lock the place", function(B)
    B.finger{ at = 0, x = 500, y = 1300, size = 9, ms = 150, want = false }
    B.finger{ at = 1500, x = 500, y = 1300, size = 11, ms = 150, want = false }
    B.finger{ at = 3000, x = 500, y = 1300, size = 22, ms = 150, want = "tap" }
    B.finger{ at = 4500, x = 500, y = 1300, size = 24, ms = 150, want = "tap" }
end)
add("slow swipe turns the page", function(B)
    B.finger{ at = 0, x = 800, y = 700, to = { 400, 700 }, steps = 20, size = 30, ms = 1000, want = "swipe" }
end)
add("swipes up from the lower edge", function(B)
    for i, ms in ipairs{ 150, 250, 400, 700, 1000 } do
        B.finger{ at = i * 3000, x = 200 + i * 100, y = 1420, to = { 220 + i * 100, 900 }, steps = 14, size = 34, ms = ms, want = "swipe" }
        B.finger{ at = i * 3000 + 1500, x = 200 + i * 100, y = 1360, to = { 220 + i * 100, 1160 }, steps = 10, size = 34, ms = ms, want = "swipe" }
    end
end)
add("ghosts that climb out of the lower strip", function(B)
    for i = 0, 5 do B.ghost{ at = i * 2500, x = 200 + i * 100, y = 1440, to = { 200 + i * 100, 900 + i * 60 }, steps = 3 + i * 2, size = i % 2 == 0 and 12 or 14, ms = 300 } end
    B.ghost{ at = 20000, x = 240, y = 1435, to = { 200, 806 }, steps = 28, size = 12, ms = 482 }
    B.ghost{ at = 22000, x = 835, y = 1441, to = { 858, 805 }, steps = 48, size = 4, ms = 981 }
end)
add("a finger lands while another one swipes", function(B)
    B.finger{ at = 0, x = 200, y = 900, to = { 800, 900 }, size = 30, ms = 300, want = "swipe" }
    B.ghost{ at = 150, x = 500, y = 500, size = 28, ms = 300, slot = 1 }
end)
add("swipe while a small ghost hops into the page", function(B)
    B.finger{ at = 1000, x = 300, y = 700, to = { 300, 560 }, size = 30, ms = 140, steps = 8, want = "swipe", slot = 0 }
    B.ghost{ at = 1000, x = 800, y = 1377, to = { 800, 1300 }, size = 9, ms = 150, slot = 1 }
end)
-- The first second after waking: the panel has its own settings again. The lightest finger (20) counts, a ghost
-- in the page does not.
add("just awake: a light tap near the upper strip", function(B)
    B.wake(0)
    B.finger{ at = 300, x = 500, y = 195, size = 20, ms = 150, want = "tap" }
end)
add("just awake: a light tap while the lower strip fires", function(B)
    B.wake(0)
    for i = 0, 20 do B.ghost{ at = i * 100, x = 300 + i * 20, y = 1420, size = 14, ms = 100 } end
    B.finger{ at = 800, x = 500, y = 700, size = 20, ms = 160, want = "tap" }
end)
add("just awake: ghosts in the page", function(B)
    local tuned = B.api.tuned -- (everything looks smaller with the higher threshold)
    B.wake(0)
    B.ghost{ at = 300, x = 500, y = 700, size = tuned and 12 or 18, ms = 150 }
    B.ghost{ at = 700, x = 200, y = 1000, size = tuned and 9 or 14, ms = 250 }
end)
add("just awake, threshold set: light fingers and small ghosts", function(B)
    B.api.tuned = true
    B.wake(0)
    B.api.tuned = true
    for i = 0, 20 do B.ghost{ at = i * 100, x = 300 + i * 20, y = 1420, size = 12, ms = 90 } end
    B.finger{ at = 900, x = 500, y = 195, size = 14, ms = 150, want = "tap" }
    B.finger{ at = 1700, x = 800, y = 700, size = 14, ms = 150, want = "tap" }
    B.ghost{ at = 3300, x = 500, y = 700, size = 9, ms = 150 }
end)
add("strong ghosts leap out of the lower strip", function(B)
    local n = 0
    for _, size in ipairs{ 14, 18, 22 } do
        for _, steps in ipairs{ 5, 10, 30 } do
            for _, up in ipairs{ 300, 600, 1000 } do
                B.ghost{ at = n * 1500, x = 100 + n * 30, y = 1400, to = { 100 + n * 30, 1400 - up }, steps = steps, size = size, ms = steps * 20 }
                n = n + 1
            end
        end
    end
end)
-- (The first ones can't be told from a finger; from the sixth on they can.)
add("a line in the page begins to fail", function(B)
    local xs = { 210, 840, 455, 1010, 90, 620, 330, 770, 150, 930 }
    for i = 1, 5 do B.finger{ at = i * 3000, x = xs[i], y = 899 + i % 2, size = 34, ms = 160, want = "tap", exact = true } end
    for i = 6, 10 do B.ghost{ at = i * 3000, x = xs[i], y = 899 + i % 2, size = 34, ms = 160 } end
    B.finger{ at = 34000, x = 800, y = 700, size = 30, ms = 160, want = "tap" }
    B.finger{ at = 36000, x = 800, y = 912, size = 24, ms = 160, want = "tap", exact = true } -- just below it
    B.finger{ at = 38000, x = 800, y = 900, to = { 300, 880 }, size = 30, ms = 250, want = "swipe" } -- begins on it
    B.finger{ at = 250000, x = 800, y = 900, size = 30, ms = 160, want = "tap", exact = true } -- and healed again
end)
add("ghosts on the very same point", function(B)
    for i = 1, 5 do B.finger{ at = i * 2000, x = 640, y = 500, size = 30, ms = 160, want = "tap", exact = true } end
    for i = 6, 12 do B.ghost{ at = i * 2000, x = 640, y = 500, size = 30, ms = 160 } end
    B.finger{ at = 27000, x = 800, y = 700, size = 24, ms = 160, want = "tap" }
end)
-- A reader with a steady thumb, quick and slow, both sides: every tap counts.
for seed = 1, 6 do
    add("300 steady taps, reader " .. seed, function(B)
        local r = seed * 7919
        local function rnd(n) r = (r * 1103515245 + 12345) % 2147483648; return math.floor(r / 65536) % n end
        local function near(v, sd) return v + math.floor((rnd(1000) + rnd(1000) + rnd(1000) + rnd(1000) - 1998) / 577 * sd) end
        local at, sd = 0, 6 + seed * 3
        for i = 1, 300 do
            at = at + (seed % 2 == 0 and 450 or 6000) + rnd(600)
            B.finger{ at = at, x = near(rnd(10) == 0 and 150 or 900, sd), y = near(760, sd), size = 26 + rnd(20), ms = 110 + rnd(90), want = "tap" }
        end
    end)
end
return list
