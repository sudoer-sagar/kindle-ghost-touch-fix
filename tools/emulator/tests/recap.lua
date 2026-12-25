-- "Where was I?": the card after a long pause, on waking and on opening.
local T = HUSHTEST
local UIManager = require("ui/uimanager")
local Event = require("ui/event")
local lfs = require("libs/libkoreader-lfs")
local Kit = setmetatable({}, { __index = function(_, k) return require("hushkit")[k] end })
local H = 3600
local function R() return require("hushrecap") end
local function top() return T.top() end
local function name() local w = T.top(); return w and w.name end
local function page() return T.rd().document:getCurrentPage() end
local function find(part) for _, p in ipairs(T.books()) do if p:find(part, 1, true) then return p end end end
local function sleepFor(sec)
    T.H():onSuspend()
    T.H()._slept_at = os.time() - sec
    T.H():onResume()
end
local function utf8ok(s) return require("util").splitToChars(s) and not s:find("^[\128-\191]") end
local path, before

local pdf = (os.getenv("KO_HOME") or ".") .. "/books/zz recap.pdf"
local function writePdf()
    local objs = { "<</Type/Catalog/Pages 2 0 R>>", "<</Type/Pages/Kids[3 0 R 4 0 R 5 0 R]/Count 3>>" }
    for i = 3, 5 do objs[i] = "<</Type/Page/Parent 2 0 R/MediaBox[0 0 300 400]>>" end
    local out, offs = "%PDF-1.4\n", {}
    for i, o in ipairs(objs) do offs[i] = #out; out = out .. i .. " 0 obj" .. o .. "endobj\n" end
    local xref = #out
    out = out .. "xref\n0 " .. (#objs + 1) .. "\n0000000000 65535 f \n"
    for _, o in ipairs(offs) do out = out .. string.format("%010d 00000 n \n", o) end
    out = out .. "trailer<</Size " .. (#objs + 1) .. "/Root 1 0 R>>\nstartxref\n" .. xref .. "\n%%EOF\n"
    local f = io.open(pdf, "wb"); f:write(out); f:close()
end

T.run{
  {0.1, function() T.eq(R().AFTER, 36 * H, "not every evening"); R().AFTER = 4 * H end},
  {1.6, function() path = find("Quiet Hours"); require("hushscreens").openBook(path, nil) end},
  {4, function() T.closeCards(); T.rd():handleEvent(Event:new("GotoPage", 30)) end}, -- (an old library: the card may be up already)
  {1, function()
      -- the sentence cutter, on text with curly quotes and accents
      local s = "Mr. Gr\195\169goire waited. \226\128\156Why?\226\128\157 she asked. Then J. R. left the caf\195\169 and nobody saw him again"
      local t = R().tail(s, T.rd().hush and Kit.S(900), 5)
      T.check(t == s .. "\226\128\166", "short text kept whole, open end marked", t)
      local long = string.rep("A quiet line about the sea and the old caf\195\169. ", 20)
      t = R().tail(long, Kit.S(900), 5)
      T.check(t and t:find("^A quiet") and #t < 320 and utf8ok(t), "long text starts at a sentence", #t)
      t = R().tail(string.rep("\195\169t\195\169 ", 200), Kit.S(900), 5)
      T.check(t and t:find("^\226\128\166\195\169t\195\169") and utf8ok(t), "one endless sentence: from a word")
      T.eq(#R().starts("Dr. Who met Mr. Fox. He left."), 2, "no break after Dr. and Mr.")
      sleepFor(1 * H)
  end},
  {1.7, function() T.check(name() ~= "hush_welcome_back", "1 h asleep: no card"); sleepFor(5 * H) end},
  {0.3, function() T.H():onSuspend(); T.H():onResume() end}, -- asleep again before the card came: still comes
  {1.7, function()
      T.eq(name(), "hush_welcome_back", "5 h asleep: card")
      local q = top().quote or ""
      local prev = T.rd().document:getTextFromXPointers(T.rd().document:getPageXPointer(29), T.rd().document:getPageXPointer(30))
      local flat = function(x) return (x:gsub("\194\173", ""):gsub("%s+", " "):gsub("\226\128\166$", ""):gsub("^%s+", ""):gsub("%s+$", "")) end
      T.check(#q > 40 and flat(prev):find(flat(q), 1, true) ~= nil, "the lines are from the page before", q)
      T.audit("recap"); T.shot("recap")
      T.tap(900, 500) -- outside, right third
  end},
  {1, function() T.check(name() ~= "hush_welcome_back" and page() == 30, "tap outside closes, page stays", page()); sleepFor(30 * H) end},
  {1.7, function() T.shot("recap-yesterday"); before = page(); T.press("Previous page") end},
  {1, function() T.check(name() ~= "hush_welcome_back" and page() == before - 1, "Previous page", page()); sleepFor(5 * H) end},
  {1.7, function() T.press("Keep reading") end},
  {1, function()
      T.check(name() ~= "hush_welcome_back" and page() == before - 1, "Keep reading closes")
      Kit.settings().book_cards = false; sleepFor(9 * H)
  end},
  {1.7, function()
      T.check(name() ~= "hush_welcome_back", "setting off: no card"); Kit.settings().book_cards = true
      R().cable_at = os.time(); sleepFor(9 * H)
  end},
  {1.7, function()
      T.check(name() ~= "hush_welcome_back", "cable just in: no card"); R().cable_at = nil
      T.rd().hush:showTextPanel()
  end},
  {1, function() sleepFor(9 * H) end},
  {1.7, function()
      T.check(name() ~= "hush_welcome_back", "never above another window", name()); T.closeCards()
      T.rd():handleEvent(Event:new("SetNightMode", true)); table.insert(T.rd().annotation.annotations, { text = string.rep("A marked line worth keeping. ", 8), pos0 = "x", datetime = "2026-01-01 10:00:00" })
      sleepFor(8 * 86400) -- a week or more: the last highlight stays on the card
  end},
  {1.7, function()
      T.eq(name(), "hush_welcome_back", "night mode card"); T.check(T.findButton(top(), "Previous page") ~= nil, "8 days: card with highlight"); table.remove(T.rd().annotation.annotations); T.audit("recap-night"); T.shot("recap-night"); top():close()
      T.rd():handleEvent(Event:new("SetNightMode", false))
  end},
  {1, function() T.rd().rolling:onGotoViewRel(-200) end},
  {0.5, function() T.eq(page(), 1, "on page 1"); sleepFor(5 * H) end},
  {1.7, function() T.check(name() ~= "hush_welcome_back", "page 1: no card"); T.rd():handleEvent(Event:new("GotoPage", 30)) end},
  {1, function() T.rd():handleEvent(Event:new("Home")) end},
  {1.7, function()
      local sc = require("docsettings"):findSidecarFile(path); lfs.touch(sc, os.time() - 6 * H)
      require("hushscreens").openBook(path, nil)
  end},
  {4, function() T.eq(name(), "hush_welcome_back", "opening after 6 h: card"); T.shot("recap-open"); top():close(); T.rd():handleEvent(Event:new("Home")) end},
  {1.7, function() require("hushscreens").openBook(find("Uploaded Book.epub") or find("Uploaded"), nil) end},
  {3, function() T.rd():handleEvent(Event:new("GotoPage", 3)) end},
  {1, function() T.rd().toc.toc = {}; sleepFor(5 * H) end}, -- as in a book without contents
  {1.7, function() T.eq(name(), "hush_welcome_back", "no contents: card"); T.audit("recap-notoc"); T.shot("recap-notoc"); top():close(); T.rd():handleEvent(Event:new("Home")) end},
  {1.7, function() writePdf(); require("hushscreens").openBook(pdf, nil) end},
  {3, function() T.rd():handleEvent(Event:new("GotoPage", 2)) end},
  {1, function() T.check(T.rd().paging ~= nil, "a PDF is open"); sleepFor(5 * H) end},
  {1.7, function()
      T.check(name() ~= "hush_welcome_back", "PDF: no card", name())
      local n = 0
      for _, w in ipairs(UIManager._window_stack) do if w.widget.name == "hush_welcome_back" then n = n + 1 end end
      T.eq(n, 0, "nothing left on the stack")
      os.remove(pdf)
  end},
}
