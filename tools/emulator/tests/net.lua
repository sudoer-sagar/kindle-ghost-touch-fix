-- The network never holds up the app: catalogs that answer late, never or half; downloads; "is there internet?"
local T = HUSHTEST
local UIManager = require("ui/uimanager")
local Device = require("device")
local Event = require("ui/event")
local lfs = require("libs/libkoreader-lfs")
local socket = require("socket")
local time = require("ui/time")
local function Net() return require("hushnet") end
local HERE, BOOKS = os.getenv("HUSH_TESTS_DIR"), os.getenv("KO_HOME") .. "/books"
local PORT = 20000 + math.random(1, 20000)
local browser, worst, last = nil, 0, nil
-- the longest time the app did not come round (by the clock that never jumps: the wall clock of a virtual machine does)
local function seconds() return time.to_number(time.monotonic()) end
local function beat()
    local now = seconds()
    if last then
        if now - last > 0.5 then T.log(string.format("gap of %.2f s", now - last)) end
        worst = math.max(worst, now - last)
    end
    last = now
    UIManager:scheduleIn(0.05, beat)
end
local function calm(what, most) T.check(worst < (most or 0.6), what .. ": the app never stood still", string.format("%.2f s", worst)); worst = 0 end
local function pick(title)
    for _, item in ipairs(browser.item_table) do if item.text and item.text:find(title, 1, true) then return browser:onMenuSelect(item) end end
    T.check(false, "entry " .. title .. " is there")
end
local function parts() local n = 0; for f in lfs.dir(BOOKS) do if f:match("%.part$") then n = n + 1 end end return n end
local function waiting() return T.name() == "hush_waiting" end
local function helpers() -- helper processes that are still there
    local f = io.popen("ps -o pid= --ppid " .. require("ffi").C.getpid()); local s = f:read("*a"); f:close()
    local _, n = s:gsub("%d+", ""); return n - 1 -- (ps itself comes with a shell)
end
local mgr = require("ui/network/manager")
local connected, lookup_s, there = true, 0, true
local ran = 0

T.run{
  { 2.5, function()
      os.execute(string.format("python3 '%s/net-server.py' %d 100 '%s' >/dev/null 2>&1 &", HERE, PORT, T.book(1)))
      for f in lfs.dir(BOOKS) do if f:match("^Good book") or f:match("^Cut book") or f:match("^Long book") or f:match("%.part$") then os.remove(BOOKS .. "/" .. f) end end
      G_reader_settings:saveSetting("download_dir", BOOKS)
      local opds = T.fm().opds
      opds:loadSettings()
      for i = #opds.servers, 1, -1 do if opds.servers[i].title == "Test catalog" then table.remove(opds.servers, i) end end
      table.insert(opds.servers, { title = "Test catalog", url = "http://127.0.0.1:" .. PORT .. "/root.xml" })
      -- (New books are read in a process of its own too. Here only the network's helpers are to be counted.)
      local kit = require("hushkit"); kit.stopIndexing(); kit.bookInfoManager().extractInBackground = function() return false end
      beat()
  end },
  { 1.5, function() T.H():openCatalog("Test catalog") end },
  { 1.5, function()
      browser = T.fm().opds.opds_browser
      T.eq(T.top(), browser, "the catalog is on the screen, without a message left over")
      T.check(browser.item_table[1].text:find("Shelf"), "its first entries are there"); T.shot("net-catalog")
      calm("opening a catalog"); pick("Slow shelf")
  end },
  { 1.2, function() T.check(waiting(), "a late answer: a message says so", T.name()); T.shot("net-waiting") end },
  { 6, function() T.eq(T.top(), browser, "it goes away by itself"); T.check(browser.item_table[1].text:find("Patience"), "the late list is there"); calm("a late answer"); browser:onReturn() end },
  -- never an answer: stopped by a tap
  { 1.5, function() pick("Silent shelf") end },
  { 0.2, function() T.tap(536, 1000) end },
  { 0.6, function() T.check(waiting(), "a second tap right behind the first does not stop it", T.name()) end },
  { 1.5, function() T.tap(536, 1000) end },
  { 0.8, function() T.eq(T.top(), browser, "a tap stops it"); T.check(browser.item_table[1].text:find("Shelf"), "the list before is still there"); calm("no answer, stopped"); Net().ANSWER = 3; pick("Silent shelf") end },
  -- never an answer: the time limit
  { 5, function() T.eq(T.name(), "hush_confirm", "no answer at all ends in a question"); calm("no answer"); T.shot("net-no-answer"); T.audit("net-no-answer"); T.press("Close") end },
  { 0.5, function() T.eq(T.top(), browser, "closed, the list is there"); worst = 0; pick("Torn shelf") end },
  { 2.5, function() T.eq(T.name(), "hush_confirm", "an answer that breaks off ends in the same question"); T.press("Try again") end },
  { 3, function() T.eq(T.name(), "hush_confirm", "'Try again' asks again"); T.press("Close") end },
  { 0.5, function() pick("Lost shelf") end },
  { 1.5, function() T.check(T.name() and T.name():find("not found"), "a page that is not there is called that", T.name()); UIManager:close(T.top()); T.eq(T.top(), browser, "no message left over") end },
  -- asleep while it waits
  { 0.3, function() Net().ANSWER = 2; pick("Silent shelf") end },
  { 0.8, function() Device.screen_saver_mode = true; UIManager:broadcastEvent(Event:new("Suspend")) end },
  { 3.5, function() T.check(T.name() ~= "hush_confirm", "nothing appears on the sleeping Kindle", T.name()); Device.screen_saver_mode = false; UIManager:broadcastEvent(Event:new("Resume")) end },
  { 3.5, function() T.eq(T.name(), "hush_confirm", "awake again: the question"); T.press("Close"); Net().ANSWER = 45; calm("asleep while waiting") end },
  -- a long list in parts: page turns wait for nothing as long as the next part is there
  { 0.5, function() pick("Shelf") end },
  { 2, function()
      T.check(not waiting(), "the first part is there"); T.eq(#browser.item_table, 29, "29 books"); T.shot("net-long-list")
      while browser.page < browser.page_num do browser:onNextPage() end
      T.last = browser.page
  end },
  { 1.5, function()
      T.check(not waiting(), "on the last page the next part comes without a word", T.name()); T.eq(#browser.item_table, 44, "44 books")
      T.eq(browser.page, T.last, "the page stays"); calm("a long list")
      browser:onNextPage(); T.eq(browser.page, T.last + 1, "the next page is there at once")
      while browser.page < browser.page_num do browser:onNextPage() end
      T.last = browser.page
  end },
  { 0.8, function() T.check(not waiting(), "nothing is said while the third part is on its way", T.name()); browser:onNextPage() end },
  { 0.8, function() T.check(waiting(), "only who goes on faster than the internet sees a message", T.name()); T.eq(browser.page, T.last, "the page stays as long") end },
  { 0.8, function() T.tap(536, 1000) end },
  { 0.8, function()
      T.eq(T.top(), browser, "a tap stops it"); T.eq(browser.page, T.last, "still on the last page")
      browser:onReturn()
      T.eq(T.top(), browser, "back needs no internet"); T.check(browser.item_table[1].text:find("Shelf"), "the list before is there at once", browser.item_table[1].text)
      T.eq(#browser.paths, 1, "one level up")
  end },
  -- books
  { 1, function() pick("Good book") end },
  { 0.8, function() T.shot("net-book"); T.press("EPUB\u{2B07}") end },
  { 3, function()
      T.check(lfs.attributes(BOOKS .. "/A. Tester - Good book.epub", "size") == lfs.attributes(T.book(1), "size"), "a book arrives, all of it")
      T.eq(parts(), 0, "nothing half left"); T.shot("net-downloaded"); UIManager:close(T.top()); calm("a download"); pick("Cut book")
  end },
  { 0.8, function() T.press("EPUB\u{2B07}") end },
  { 3, function() T.eq(T.name(), "hush_confirm", "a book that breaks off is not kept"); T.shot("net-cut"); T.eq(lfs.attributes(BOOKS .. "/A. Tester - Cut book.epub", "mode"), nil, "no broken book"); T.eq(parts(), 0, "nothing half left"); T.press("Close") end },
  { 0.5, function() worst = 0; pick("Long book") end },
  { 0.8, function() T.press("EPUB\u{2B07}") end },
  { 3, function() T.check(waiting(), "a long download shows its message", T.name()); T.shot("net-long"); T.eq(parts(), 1, "it comes in under another name"); T.tap(536, 1000) end },
  { 1, function() T.eq(T.top(), browser, "a tap stops it"); T.eq(parts(), 0, "and nothing is left"); calm("a long download") end },
  { 1, function() T.before = helpers(); pick("Silent shelf") end },
  { 1, function() T.check(waiting(), "asking again", T.name()); T.check(helpers() > T.before, "a helper process is at work"); UIManager:close(T.top()); browser:onClose() end },
  { 5, function()
      T.check(helpers() <= T.before, "no helper process stays behind", helpers() .. " / " .. T.before)
      -- "is there internet?" on a Kindle
      Device.hasWifiToggle = function() return true end
      mgr.canResolveHostnames = function() socket.sleep(lookup_s); return there end
      mgr.isConnected = function() return connected end
      mgr.isWifiOn = function() return true end
      mgr._hush_net = nil
      Net().init(); Net().forget()
      worst = 0; lookup_s = 2
      mgr:runWhenOnline(function() ran = ran + 1 end)
      T.eq(ran, 0, "the callback does not come at once")
  end },
  { 1, function() T.check(waiting(), "looking for the internet: a message", T.name()); T.shot("net-internet") end },
  { 2.2, function() T.eq(ran, 1, "there it is: the callback"); T.check(not waiting(), "the message is gone"); calm("looking for the internet"); T.eq(mgr:willRerunWhenOnline(function() end), false, "known for a minute: goes on at once"); T.check(mgr:isOnline(), "online"); Net().forget() end },
  { 0.2, function() there = false; lookup_s = 1; T.eq(mgr:willRerunWhenOnline(function() ran = ran + 1 end), true, "not known: comes back later") end },
  { 2.5, function() T.eq(T.name(), "hush_confirm", "no internet: a question"); T.eq(ran, 1, "and no callback"); there = true; T.press("Try again") end },
  { 2.5, function() T.eq(ran, 2, "'Try again' works"); Net().forget(); lookup_s = 20; Net().GLANCE = 1; local a = socket.gettime(); T.eq(mgr:isOnline(), false, "no answer in time counts as no"); T.check(socket.gettime() - a < 1.8, "and the app waits only a moment", socket.gettime() - a) end },
  -- just woken up: the Wi-Fi is on but not connected yet
  { 0.5, function() connected = false; Net().whenConnected(function() ran = ran + 10 end) end },
  { 1.2, function() T.check(waiting(), "waits for the Wi-Fi", T.name()); connected = true end },
  { 1, function() T.eq(ran, 12, "goes on when it is connected"); T.check(not waiting(), "message gone") end },
}
