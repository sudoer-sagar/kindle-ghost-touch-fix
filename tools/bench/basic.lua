-- Basic scenarios for the touch filter. Each entry: { name, function(B) ... end }
return {
    { "plain taps all over the page", function(B)
        local t = 0
        for y = 190, 1330, 95 do for x = 40, 1040, 125 do B.finger{ at = t, x = x, y = y, size = 26, ms = 110 }; t = t + 400 end end
    end },
    { "lightest taps ever recorded (size 22)", function(B)
        local t = 0
        for y = 300, 1200, 100 do for x = 60, 1000, 188 do B.finger{ at = t, x = x, y = y, size = 22, ms = 150 }; t = t + 500 end end
    end },
    { "swipes and holds", function(B)
        B.finger{ at = 0, x = 800, y = 700, to = { 200, 720 }, ms = 200 }
        B.finger{ at = 1000, x = 200, y = 700, to = { 800, 690 }, ms = 200 }
        B.finger{ at = 2000, x = 500, y = 200, to = { 510, 1000 }, ms = 250 }
        B.finger{ at = 3000, x = 500, y = 800, ms = 900 }
        B.finger{ at = 5000, x = 500, y = 800, ms = 900, jitter = 2 }
    end },
    { "ghosts in both strips while reading", function(B)
        for i = 0, 60 do B.ghost{ at = i * 300, x = 240 + i % 5, y = 1437, size = 14, ms = 120 } end
        for i = 0, 15 do B.ghost{ at = 100 + i * 1200, x = 600, y = 74, to = { 900, 74 }, size = 88, ms = 700 } end
        for i = 0, 8 do B.finger{ at = 950 + i * 1200 * 2, x = 800, y = 700, size = 24, ms = 90, want = "any" } end
    end },
    { "weak ghosts inside the page", function(B)
        for i = 0, 80 do B.ghost{ at = i * 250, x = 100 + (i * 137) % 900, y = 200 + (i * 211) % 1100, size = 10 + i % 8, ms = 60 + i % 5 * 40 } end
    end },
    { "a weak ghost hops from the bottom edge into the page (recorded)", function(B)
        B.path{ at = 0, ghost = true, points = { { 0, 246, 1435, 12 }, { 46, 237, 1339, 12 }, { 15, 220, 1131, 12 }, { 16, 203, 922, 12 }, { 16, 198, 810, 12 }, { 60, 205, 808, 12 }, { 300 } } }
        B.path{ at = 2000, ghost = true, points = { { 0, 836, 74, 100 }, { 40, 836, 300, 100 }, { 20, 836, 640, 100 }, { 100 } } }
    end },
    { "the panel hands a finger's contact to a ghost at the edge when it lifts", function(B)
        B.path{ at = 0, want = "tap", points = { { 0, 500, 700, 30 }, { 100, 240, 1437, 12 }, { 900 } } }
        B.path{ at = 3000, want = "swipe", points = { { 0, 800, 700, 34 }, { 40, 650, 702, 34 }, { 40, 450, 704, 34 }, { 30, 240, 1437, 12 }, { 900 } } }
    end },
    { "swipes up that begin on the lower edge", function(B)
        for i = 0, 7 do
            B.finger{ at = i * 1500, x = 100 + i * 125, y = 1430, to = { 110 + i * 125, 900 }, ms = 140 + i * 30, steps = 7 + i, size = 30, want = "swipe" }
        end
    end },
    { "fast typing: the second key lands before the first lifts", function(B)
        for i = 0, 9 do
            B.finger{ at = i * 400, x = 200, y = 1000, ms = 130 }
            B.finger{ at = i * 400 + 90, x = 700, y = 1100, ms = 130 }
        end
    end },
}
