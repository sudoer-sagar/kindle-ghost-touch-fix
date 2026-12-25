-- A computer on the cable while a book is open: the notice comes, and without an answer Hush leaves for USB drive mode.
-- (KOReader ends here with exit code 86, so there is no RESULT line: look for "exit code 86".)
local T = HUSHTEST
local UIManager = require("ui/uimanager")
local Event = require("ui/event")
local home = os.getenv("KO_HOME")
local function put(path, s) os.execute("mkdir -p \"$(dirname '" .. path .. "')\"; echo '" .. s .. "' > '" .. path .. "'") end
local function rd() return require("apps/reader/readerui").instance end
local book = T.book(4)
T.run{
  {4, function() require("hushscreens").openBook(book, nil) end},
  {6, function() rd().rolling:onGotoPage(77); T.log("at page", rd().document:getCurrentPage()) end},
  {2, function()
      local USB = package.loaded["hushusb"]
      USB.GADGETS, USB.SUPPLIES = home .. "/fake/udc", home .. "/fake/power"
      put(USB.GADGETS .. "/ci/state", "configured"); put(USB.SUPPLIES .. "/bd71827_ac/online", "1")
      USB.NOTICE_S = 4
      UIManager:broadcastEvent(Event:new("Charging"))
  end},
  {5, function() T.eq(T.name(), "hush_choice", "the notice, inside a book"); T.shot("usb-in-book") end},
  {6, function() T.check(false, "Hush should have left for USB drive mode") end},
}
