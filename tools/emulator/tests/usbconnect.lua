-- USB redesign: when Hush connects by itself and when it never does. Fake udc and power files; connect is stubbed.
local T = HUSHTEST
local UIManager = require("ui/uimanager")
local Device = require("device")
local USB
local home = os.getenv("KO_HOME")
local function put(path, s) os.execute("mkdir -p \"$(dirname '" .. path .. "')\"; echo '" .. s .. "' > '" .. path .. "'") end
local function pc(s) put(home .. "/fake/udc/ci/state", s) end
local function power(on) put(home .. "/fake/power/bd71827_ac/online", on and "1" or "0") end
local function S() return G_reader_settings:readSetting("hush_usb") or {} end
local n = 0
local function connected(want, what) T.eq(n, want, what) end
local function result(s) put(USB.RESULT_FILE, s); USB.leaving = false; USB.checkResult() end
local function message() local w = T.top(); return w and w.show_icon ~= nil and w.text or nil end -- the InfoMessage on top
local function closeAll() for _ = 1, 4 do if T.name() == "hush_choice" then USB.dialog = nil; T.top():close() elseif message() then UIManager:close(T.top()) end end end
local function says(words, what) local m = message(); T.check(m and m:find(words, 1, true), what .. ": " .. tostring(m):gsub("\n", " ")) end
local typing, page
T.run{
  { 1, function()
      USB = require("hushusb")
      USB.GADGETS, USB.SUPPLIES, USB.RESULT_FILE = home .. "/fake/udc", home .. "/fake/power", home .. "/fake/result"
      USB.NOTICE_S, USB.POLL_S, USB.HELD_POLL_S = 2, 0.3, 0.3
      USB.connect = function() n = n + 1; local s = S(); s.hold, s.want = nil, nil end -- (what the real one records)
      T.eq(USB.mode(), "auto", "default: connect right away")
      pc("not attached"); power(true); G_reader_settings:delSetting("hush_usb"); USB.onCharging() end },
  { 2.5, function() connected(0, "charger: nothing"); T.check(not USB.dialog, "charger: no card"); pc("configured") end },
  { 1, function() T.eq(T.name(), "hush_choice", "computer: notice"); T.audit("usb notice"); T.shot("usb-notice") end },
  { 2.5, function() connected(1, "auto: connects by itself") ; closeAll(); result("ejected\nblinks=2") end },
  { 1.5, function() T.shot("usb-ejected"); says("unplug the cable", "ejected"); T.check(not message():find("weak"), "two blinks: no fuss"); closeAll(); T.check(S().hold, "eject: held") end },
  { 4.5, function() connected(1, "eject: never, computer still there"); T.check(not USB.dialog, "eject: no card")
      USB.onNotCharging() end }, -- a false "not charging" (battery full)
  { 2, function() T.check(S().hold, "false NotCharging keeps the hold"); power(false); USB.onNotCharging() end },
  { 4, function() T.check(not S().hold, "cable out: hold gone"); T.check(not USB.polling, "cable out: no polling"); power(true); USB.onCharging() end },
  { 5.5, function() connected(2, "plugged in again: connects"); closeAll(); USB.setMode("ask"); pc("not attached"); result("lost") end },
  { 1.5, function() T.shot("usb-lost"); says("connects again", "lost"); T.check(not T.top().timeout, "lost: stays until a tap"); closeAll(); connected(2, "lost: waits for the computer"); pc("configured") end },
  { 4, function() connected(3, "lost: reconnects, even with Ask first"); closeAll(); USB.leaving = false; USB.onCharging() end },
  { 4, function() T.eq(T.name(), "hush_choice", "ask: asks"); connected(3, "ask: waits for the answer"); T.press("Keep reading") end },
  { 1, function() T.check(S().hold, "Keep reading: held"); result("lost") end },
  { 1, function() closeAll(); result("lost") end },
  { 1.5, function() T.shot("usb-badcable"); says("keeps dropping", "bad cable"); closeAll(); T.check(S().hold, "three drops: stops") end },
  { 3, function() connected(3, "bad cable: no more connecting"); USB.setMode("nothing"); USB.leaving = false end },
  { 3, function() connected(3, "do nothing: nothing"); T.check(not USB.dialog, "do nothing: no card"); USB.setMode("auto") end },
  { 1.8, function() T.eq(T.name(), "hush_choice", "auto again: notice"); Device.screen_saver_mode = true; USB.onSleep() end },
  { 3, function() connected(3, "asleep: does not connect"); Device.screen_saver_mode = false; USB.onWake() end },
  { 5.5, function() connected(4, "awake: connects") ; closeAll(); USB.leaving = false
      local row = USB.settingsRow(function() end); T.eq(row[2], "Connect right away", "row value"); row[3]() end },
  { 0.8, function() T.audit("usb setting"); T.shot("usb-setting"); closeAll(); T.closeCards()
      -- Ejected, put to sleep, the cable pulled out while it sleeps, awake again: the next cable connects.
      result("ejected") end },
  { 1.5, function() closeAll(); T.check(S().hold, "ejected again: held"); USB.onSleep(); power(false); USB.onNotCharging(); T.check(not S().hold, "cable out while asleep: hold gone") end },
  { 0.5, function() power(true); USB.onWake() end },
  { 5.5, function() connected(5, "plugged in while asleep: connects after waking up"); closeAll(); result("ejected") end },
  { 1.5, function() closeAll(); USB.onSleep(); power(false); USB.onWake() end }, -- ... and nobody told Hush about the cable
  { 4.5, function() T.check(not S().hold, "awake without a cable: hold gone"); T.check(not USB.polling, "... and nothing polls"); closeAll()
      -- Words being typed, and books coming in over Wi-Fi, are not cut off.
      USB.leaving = false; power(true)
      typing = require("ui/widget/inputdialog"):new{ title = "Note", buttons = { { { text = "Save", callback = function() end } } } }
      UIManager:show(typing); USB.onCharging() end },
  { 4.5, function() T.check(not USB.dialog, "typing: no card"); connected(5, "typing: does not connect"); UIManager:close(typing)
      page = { name = "hush_transfer", dimen = require("ui/geometry"):new{ x = 0, y = 0, w = 1, h = 1 }, handleEvent = function() end, paintTo = function() end }
      UIManager:show(page) end },
  { 3, function() T.check(not USB.dialog, "Wi-Fi page open: no card"); UIManager:close(page) end },
  { 1.6, function() T.eq(T.name(), "hush_choice", "Wi-Fi page closed: the card comes"); package.loaded["hushtransfer"].Server.uploading = {} end },
  { 2.5, function() connected(5, "a book is coming in: does not connect"); T.check(not USB.dialog, "... and the card is gone"); package.loaded["hushtransfer"].Server.uploading = nil end },
  { 1.6, function() T.eq(T.name(), "hush_choice", "the book is there: the card comes"); T.tap(530, 230) end },
  { 1, function() T.check(S().hold, "a tap beside the card means no"); says("Not connected", "tap beside the card"); T.shot("usb-tap-beside") end },
  { 3, function() connected(5, "after that tap: does not connect"); closeAll(); result("lost\ncable=out") end },
  { 1.5, function() says("Back to your books", "lost, then unplugged"); T.check(not S().want, "... does not wait for the computer"); closeAll(); result("") end },
  { 1.5, function() T.check(not message(), "an empty result: no message"); T.check(S().hold, "... and no second try"); result("nousb\ncomputer=yes") end },
  { 1.5, function() says("could not open", "computer without the drive"); T.shot("usb-could-not-open"); T.check(S().hold, "... held"); closeAll(); result("nousb\ncomputer=no") end },
  { 1.5, function() says("No computer found", "no computer"); T.shot("usb-none"); T.check(not S().hold, "... goes on waiting"); closeAll(); result("lost\nstuck=yes") end },
  { 1.5, function() says("power button", "dead port"); T.shot("usb-stuck"); closeAll(); result("ejected\nblinks=4\nreadonly=yes") end },
  { 1.5, function() says("cable is weak", "four blinks"); says("nothing can be saved", "read-only drive"); T.shot("usb-readonly"); closeAll()
      -- "Safely remove" on the computer: the line is quiet from then on. A computer that is there later is a new one.
      pc("suspended"); result("released") end },
  { 1.5, function() says("unplug the cable", "released"); T.shot("usb-released"); T.check(not S().hold, "... not held"); closeAll() end },
  { 3, function() T.check(not USB.dialog, "... no card on a quiet line"); connected(5, "... and no connecting"); pc("configured") end },
  { 4, function() connected(6, "... a computer is there again: connects"); closeAll(); result("ejected") end },
  { 1.5, function() closeAll()
      -- A restart of the Kindle ends all of it.
      T.check(S().hold, "held before the restart"); put(home .. "/fake/boot", "another-start"); USB.BOOT_ID, USB.boot = home .. "/fake/boot", nil; USB.leaving = false; USB.onCharging() end },
  { 3, function() T.check(not S().hold, "after a restart: hold gone"); T.eq(T.name(), "hush_choice", "... and the card comes"); USB.stop(); closeAll() end },
}
