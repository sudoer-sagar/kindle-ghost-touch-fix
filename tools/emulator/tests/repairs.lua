-- Smaller repairs: the computer card and a page-turn tap, notes written to the disk at once, damaged files, texts.
local T = HUSHTEST
local UIManager, Event = require("ui/uimanager"), require("ui/event")
local function S() return require("hushscreens") end
local function K() return require("hushkit") end
local function O() return require("hushreader") end
local home = os.getenv("KO_HOME")
local function put(path, s) os.execute("mkdir -p \"$(dirname '" .. path .. "')\"; echo '" .. s .. "' > '" .. path .. "'") end
local USB, connects = nil, 0
local function texts(w, found) -- every text in a window
    found = found or {}
    if type(w) ~= "table" or found[w] then return found end
    found[w] = true
    if type(w.text) == "string" then found[#found + 1] = w.text end
    for _, c in ipairs(w) do texts(c, found) end
    for _, k in ipairs{ "top_card", "bottom_card", "center_card", "label_widget" } do if type(w[k]) == "table" then texts(w[k], found) end end
    return found
end
local function shows(what, name) local all = table.concat(texts(T.top()), " | "); T.check(all:find(what, 1, true), name, all:sub(1, 300)) end
local function button(text) -- a button of the window on top
    local hit
    local function look(w, seen)
        if type(w) ~= "table" or seen[w] or hit then return end
        seen[w] = true
        if w.text == text and w.callback and w.enabled ~= nil then hit = w return end
        for _, c in ipairs(w) do look(c, seen) end
    end
    local seen = {}
    for _, k in ipairs{ "top_card", "bottom_card", "center_card" } do look(T.top()[k], seen) end
    look(T.top(), seen)
    return hit
end
local path, sidecar
T.run{
  { 2, function() S().openBook(T.book(1), nil) end },
  { 4, function()
      T.rd().rolling:onGotoPage(10)
      USB = require("hushusb")
      USB.GADGETS, USB.SUPPLIES, USB.RESULT_FILE = home .. "/fake/udc", home .. "/fake/power", home .. "/fake/result"
      USB.POLL_S, USB.HELD_POLL_S = 0.2, 0.2
      USB.connect = function() connects = connects + 1 end
      put(home .. "/fake/udc/ci/state", "configured"); put(home .. "/fake/power/bd71827_ac/online", "1"); G_reader_settings:delSetting("hush_usb")
      local show = USB.dialog
      local wait
      wait = function() -- the tap comes in the very moment the card is there
          if USB.dialog then T.tap(800, 640) else UIManager:scheduleIn(0.02, wait) end
      end
      T.check(not show, "no card yet"); wait(); USB.onCharging() end },
  { 3.5, function() T.check(USB.dialog and connects == 0, "a tap that comes with the card presses nothing", connects); T.eq(T.name(), "hush_choice", "the card stays")
      T.press("Keep reading") end },
  { 1, function() T.eq(T.name(), "ReaderUI", "Keep reading works a moment later"); USB.stop() end },
  -- notes
  { 0.5, function()
      path = T.rd().document.file
      local hl, Geom, time = T.rd().highlight, require("ui/geometry"), require("ui/time")
      local function g(n, x, y) return { ges = n, pos = Geom:new{ x = x, y = y, w = 0, h = 0 }, time = time.now() } end
      hl:onHold(nil, g("hold", 200, 500)); hl:onHoldPan(nil, g("hold_pan", 700, 560)); hl:onHoldRelease(nil, g("hold_release", 700, 560)) end },
  { 1, function() T.press("Highlight") end },
  { 2.5, function() T.closeCards()
      sidecar = require("docsettings"):findSidecarFile(path)
      local f = sidecar and io.open(sidecar); local text = f and f:read("*a") or ""; if f then f:close() end
      T.check(text:find('["annotations"]', 1, true) and text:find('["pos0"]', 1, true), "a highlight is on the disk while the book is open") end },
  -- time left before anything was counted
  { 0.2, function() local st = T.rd().statistics
      if st then local was = st.avg_time; st.avg_time = 0 / 0; T.eq(O().timeFor(T.rd(), 10), nil, "no time before the first page was counted")
          T.H():handsFree(); local hf = T.H()._handsfree; T.eq(hf and hf.secs, 60, "... and pages turn by themselves once a minute then"); if hf then hf:stop("card") end; st.avg_time = was end
      T.eq(K().isBroken("ERROR: Error reading EPUB format"), true, "a damaged file is known by its title"); T.eq(K().isBroken("Errors"), false, "... and another book is not") end },
  -- the menu inside a book without contents
  { 0.2, function() T.rd().toc.toc = {}; T.rd().toc.fillToc = function() end; T.tap(536, 760) end },
  { 1, function() T.eq(T.name(), "hush_reader_menu", "the menu"); local b = button("Contents"); T.check(b and b.enabled == false, "no contents: the button is grey"); shows("The screen is cleaned every time it changes.", "the switch says what it does")
      T.audit("reader menu"); T.shot("repairs-menu"); T.back() end },
  { 0.5, function() -- the end of a damaged book
      T.rd().doc_props.display_title = "ERROR: Error reading EPUB format"; T.rd().status:onEndOfBook() end },
  { 0.8, function() shows("damaged", "the end of a damaged book: a message, no Finished card"); T.check(T.name() ~= "hush_finished", "not finished"); UIManager:close(T.top()) end },
  -- a long title on the black button of the Finished card
  { 0.5, function() T.rd().doc_props.display_title = "Test"
      O().Finished:new{ ui = T.rd(), plugin = T.H(), next = { title = ("A very long title that goes on and on "):rep(4), series = ("A long series name "):rep(5), series_index = 13, path = path } }:show() end },
  { 1, function() T.eq(T.name(), "hush_finished", "the Finished card")
      local c = T.top(); c.next = { title = ("A very long title that goes on and on "):rep(4), series = ("A long series name "):rep(5), series_index = 13, path = path }; c:update() end },
  { 0.8, function() shows("Next: book 13 of", "the number of the next book comes first"); T.audit("finished"); T.shot("repairs-finished"); T.back() end },
}
