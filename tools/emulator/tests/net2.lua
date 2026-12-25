-- Catalogs, the rarer ways: "Download all", "Sync", names that only the server knows, a server that refuses, leftovers.
local T = HUSHTEST
local UIManager = require("ui/uimanager")
local lfs = require("libs/libkoreader-lfs")
local time = require("ui/time")
local Trapper = require("ui/trapper")
local HERE, BOOKS = os.getenv("HUSH_TESTS_DIR"), os.getenv("KO_HOME") .. "/books"
local PORT = 20000 + math.random(1, 20000)
local BASE = "http://127.0.0.1:" .. PORT
local browser, opds, worst, last = nil, nil, 0, nil
local function seconds() return time.to_number(time.monotonic()) end
local function beat()
    local now = seconds()
    if last then worst = math.max(worst, now - last) end
    last = now
    UIManager:scheduleIn(0.05, beat)
end
local function calm(what, most) T.check(worst < (most or 0.6), what .. ": the app never stood still", string.format("%.2f s", worst)); worst = 0 end
local function size(name) return lfs.attributes(BOOKS .. "/" .. name, "size") end
local function parts() local n = 0; for f in lfs.dir(BOOKS) do if f:match("%.part$") then n = n + 1 end end return n end
local function waiting() return T.name() == "hush_waiting" end
local function text() local t = T.top(); return tostring(t.text or t.title or "") end
local function server(title, path, last_one) return { title = title, url = BASE .. path, sync = true, last_download = last_one } end
local function clean() for f in lfs.dir(BOOKS) do if f:match("^Queue") or f:match("^A%. Tester") or f:match("%.part$") then os.remove(BOOKS .. "/" .. f) end end end
local real

local function asked() local f = io.popen("curl -s -m 5 " .. BASE .. "/asked"); local s = f:read("*a"); f:close() return s end

T.run{
  { 2.5, function()
      os.execute(string.format("python3 '%s/net-server.py' %d 100 '%s' >/dev/null 2>&1 &", HERE, PORT, T.book(1)))
      clean()
      real = lfs.attributes(T.book(1), "size")
      G_reader_settings:saveSetting("download_dir", BOOKS)
      opds = T.fm().opds
      opds:loadSettings()
      for i = #opds.servers, 1, -1 do table.remove(opds.servers, i) end
      table.insert(opds.servers, { title = "Test catalog", url = BASE .. "/root.xml" })
      local kit = require("hushkit"); kit.stopIndexing(); kit.bookInfoManager().extractInBackground = function() return false end
      -- what a flat battery has left behind, and one that is still being sent
      for name, age in pairs{ [".hush-upload-1-1.part"] = 7200, [".hush-upload-2-2.part"] = 10 } do
          local f = io.open(BOOKS .. "/" .. name, "w"); f:write("half"); f:close()
          local t = os.time() - age; lfs.touch(BOOKS .. "/" .. name, t, t)
      end
      beat()
  end },
  { 1.5, function() T.H():openCatalog("Test catalog") end },
  -- "Download all" (KOReader does that in a process of its own)
  { 1.5, function()
      browser = T.fm().opds.opds_browser
      for i = 1, 2 do browser.downloads[i] = { file = BOOKS .. "/Queue " .. i .. ".epub", url = BASE .. "/good.epub", title = "Queue " .. i, catalog = "Test catalog" } end
      browser.downloads[3] = { file = BOOKS .. "/Queue 3.epub", url = BASE .. "/nothing.epub", title = "Queue 3", catalog = "Test catalog" }
      browser:showDownloadList()
      Trapper:wrap(function() browser:downloadDownloadList() end)
  end },
  { 4, function()
      T.eq(size("Queue 1.epub"), real, "Download all: the first book is there, whole"); T.eq(size("Queue 2.epub"), real, "... and the second")
      T.eq(#browser.downloads, 1, "the one that is not to be had stays in the list"); T.check(not size("Queue 3.epub"), "... and leaves no empty book")
      T.check(text():find("2 books downloaded"), "the message says how many came", text()); T.shot("net2-all"); calm("Download all"); T.closeCards()
  end },
  -- one book: the leftover of long ago goes, the young one stays
  { 0.5, function() T.eq(parts(), 2, "two halves lie around"); browser:downloadFile(BOOKS .. "/Queue 4.epub", BASE .. "/good.epub") end },
  { 2.5, function() T.eq(size("Queue 4.epub"), real, "a single book comes as before"); T.eq(parts(), 1, "the old half is gone, a young one is left alone"); T.closeCards(); clean() end },
  -- "Sync": a late catalog and one with news
  { 0.5, function()
      browser.settings.sync_dir = BOOKS; browser.settings.sync_max_dl = 3
      for i = #opds.servers, 1, -1 do table.remove(opds.servers, i) end
      opds.servers[1] = server("Late", "/slow.xml"); opds.servers[2] = server("News", "/sync.xml", BASE .. "/good.epub?3")
      browser.servers = opds.servers; worst = 0
      browser:checkSyncDownload()
  end },
  { 1.2, function() T.check(waiting(), "Sync: a message while the lists are looked through", T.name()); T.shot("net2-sync"); calm("Sync") end },
  { 6, function()
      T.eq(size("A. Tester - Sync 1.epub"), real, "the new books are there"); T.eq(size("A. Tester - Sync 2.epub"), real, "... both"); T.check(not size("A. Tester - Sync 3.epub"), "but not the one from last time")
      T.eq(opds.servers[2].last_download, BASE .. "/good.epub?1", "the newest one is noted down"); T.check(not browser.sync, "books that are fetched by hand go to their own folder again")
      T.shot("net2-synced"); calm("Sync, all of it"); T.closeCards()
  end },
  { 0.5, function() browser:checkSyncDownload(3) end },
  { 1.5, function() T.check(text():find("No new books"), "nothing new: said so", text()); T.closeCards() end },
  -- a catalog that breaks off: nothing is noted down, or the books would be missed for ever
  { 0.5, function() opds.servers[2].last_download = "old"; opds.servers[2].url = BASE .. "/never.xml"; browser:checkSyncDownload(3) end },
  { 1.5, function() T.check(waiting(), "a silent catalog", T.name()); T.tap(536, 1000) end },
  { 1.5, function() T.check(not waiting(), "a tap stops it", T.name()); T.eq(opds.servers[2].last_download, "old", "stopped: nothing is noted down"); T.eq(#browser.pending_syncs, 0, "... and nothing is waiting"); calm("a silent catalog"); T.closeCards() end },
  { 0.5, function() opds.servers[2].url = "http://127.0.0.1:1/x"; browser:checkSyncDownload(3) end },
  { 2, function() T.eq(T.name(), "hush_confirm", "a catalog that refuses"); T.eq(opds.servers[2].last_download, "old", "nothing is noted down"); T.shot("net2-sync-refused"); T.closeCards() end },
  -- names that only the server knows
  { 0.5, function()
      browser.sync = false; worst = 0
      local a = seconds()
      T.eq(browser:getServerFileName(BASE .. "/named", "EPUB"), "A real name.epub", "the server's own name")
      T.eq(browser:getServerFileName(BASE .. "/late%20name?x=/y", "EPUB"), "late name.epub", "a late server: the name in the address")
      T.check(seconds() - a < 4, "the app waits three seconds at most", string.format("%.1f s", seconds() - a))
  end },
  -- searching a catalog, and one that does not say how
  { 0.5, function() while T.top() ~= browser do UIManager:close(T.top()) end; worst = 0; T.asked = asked(); browser.root_catalog_title = "Test catalog"; browser:updateCatalog(BASE .. "/find.xml") end },
  { 2, function()
      T.eq(T.top(), browser, "a catalog whose search is missing: no message about it"); T.check(browser.item_table[1].text:find("Shelf"), "its list is there", browser.item_table[1].text)
      T.eq(browser.search_url, nil, "nobody is offered a search that shows the same list again")
      T.eq(asked():sub(#T.asked + 1):gsub("GET /asked", ""):gsub("%s+", " "), " GET /find.xml GET /gone.xml ", "every list is asked for once")
      browser:updateCatalog(BASE .. "/seek.xml")
  end },
  { 2, function() T.check(browser.item_table[1].text:find("Search"), "a catalog with a search: it is the first entry", browser.item_table[1].text); T.shot("net2-search"); browser:onMenuSelect(browser.item_table[1]) end },
  { 0.8, function()
      local d = T.top(); T.check(d.setInputText, "a tap asks for the words", T.name()); T.check(tostring(d.title):find("Test catalog"), "it says where", d.title)
      d:setInputText("jane austen"); T.shot("net2-search-words"); T.audit("net2-search-words"); T.press("Search")
  end },
  { 2, function()
      T.eq(T.top(), browser, "the answer is on the screen"); T.check(browser.item_table[1].text:find("Emma"), "what was found", browser.item_table[1].text); T.eq(#browser.item_table, 2, "nothing else")
      T.check(tostring(browser.catalog_title):find("jane austen"), "the title says what was looked for", browser.catalog_title); T.shot("net2-found"); calm("searching a catalog")
      local a = browser:getSearchTemplate("https://www.gutenberg.org/catalog/osd-books.xml"); T.eq(a, "https://www.gutenberg.org/ebooks/search.opds/?query=%s", "Project Gutenberg's search is known"); browser:onReturn()
  end },
  { 0.5, function() T.check(browser.item_table[1].text:find("Search"), "back: the list before", browser.item_table[1].text) end },
  -- nobody listens there
  { 0.5, function() worst = 0; browser:updateCatalog("http://127.0.0.1:1/x") end },
  { 2, function()
      T.eq(T.name(), "hush_confirm", "a server that refuses: a card"); T.check(T.top().title:find("could not be reached"), "it does not talk of slowness", T.top().title)
      T.shot("net2-refused"); T.audit("net2-refused"); calm("a server that refuses"); T.closeCards(); clean()
  end },
}
