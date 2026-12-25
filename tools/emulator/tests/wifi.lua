-- Switching the Wi-Fi on and off: the Kindle's services may take their time, the app does not wait for them.
-- BEFORE: mkdir -p "$HUSH_WATCH_DIR/bin"; printf '#!/bin/sh\necho "$2 $3 $4" >>"%s/told"; sleep 1.5\n' "$HUSH_WATCH_DIR" >"$HUSH_WATCH_DIR/bin/lipc-set-prop"; chmod +x "$HUSH_WATCH_DIR/bin/lipc-set-prop"; export PATH="$HUSH_WATCH_DIR/bin:$PATH"
local T = HUSHTEST
local UIManager = require("ui/uimanager")
local Device = require("device")
local time = require("ui/time")
local mgr = require("ui/network/manager")
local function Net() return require("hushnet") end
local worst, last, on, connected, lists, ran = 0, nil, false, false, 0, 0
local function beat()
    local now = time.to_number(time.monotonic())
    if last then worst = math.max(worst, now - last) end
    last = now
    UIManager:scheduleIn(0.05, beat)
end
local function calm(what) T.check(worst < 0.6, what .. ": the app never stood still", string.format("%.2f s", worst)); worst = 0 end
local function told()
    local f = io.open(os.getenv("HUSH_WATCH_DIR") .. "/told"); if not f then return "" end
    local s = f:read("*a"); f:close(); os.remove(os.getenv("HUSH_WATCH_DIR") .. "/told")
    return (s:gsub("com%.lab126%.", ""):gsub("%s*\n", "; "))
end
local function waiting() return T.name() == "hush_waiting" end

T.run{
  { 2.5, function()
      -- a Kindle, as far as the network goes
      Device.hasWifiToggle = function() return true end
      Device.hasSeamlessWifiToggle = function() return true end
      Device.isKindle = function() return true end
      mgr.isWifiOn = function() return on end
      mgr.isConnected = function() return connected end
      mgr.getCurrentNetwork = function() return { ssid = "Home net" } end
      mgr.getNetworkList = function() lists = lists + 1; return { { ssid = "Cafe", signal_quality = 50, signal_level = "3/5", flags = "WPA" } } end
      mgr._hush_net = nil
      Net().init()
      Device.isKindle = function() return false end
      beat()
      T.H():wifiMenu(function() ran = ran + 1 end)
  end },
  { 0.8, function() T.shot("wifi-menu"); worst = 0; T.press("Turn Wi-Fi on") end },
  { 1, function() T.check(waiting(), "a message while it connects", T.name()); T.shot("wifi-connecting"); on = true end },
  { 2.5, function() T.eq(told(), "cmd wirelessEnable 1; wifid enable 1; ", "both services are told"); connected = true end },
  { 0.8, function() T.check(not waiting(), "connected: the message goes away", T.name()); T.eq(mgr.pending_connection, false, "KOReader knows"); T.check(ran > 0, "the page is brought up to date"); calm("switching on") end },
  { 4, function() mgr:toggleWifiOff(nil, true) end },
  { 0.3, function() on, connected = false, false; calm("switching off"); T.shot("wifi-off") end },
  { 4, function() T.eq(told(), "wifid enable 0; cmd wirelessEnable 0; ", "off: the other way round") end },
  -- on, off and on again before the services have answered: the last wish counts
  { 0.1, function() mgr:toggleWifiOn(nil, false, true); mgr:toggleWifiOff(nil, true); mgr:toggleWifiOn(nil, false, true) end },
  { 1, function() mgr:toggleWifiOff(nil, true) end },
  { 9, function() T.eq(told(), "cmd wirelessEnable 1; wifid enable 1; wifid enable 0; cmd wirelessEnable 0; ", "four wishes in a second: the first and the last are carried out"); T.check(not waiting(), "no message left over", T.name()); calm("four wishes") end },
  -- the message can be hidden, the connection goes on
  { 0.1, function() ran = 0; on = true; mgr:toggleWifiOn(function() ran = ran + 1 end, false, true) end },
  { 1.8, function() T.check(waiting(), "connecting again", T.name()); T.tap(536, 1000) end },
  { 1, function() T.check(not waiting(), "a tap hides the message", T.name()); T.eq(ran, 0, "not connected yet"); connected = true end },
  { 1, function() T.eq(ran, 1, "what was waiting for it goes on all the same"); mgr:toggleWifiOff(nil, false); connected = false end },
  -- nothing in reach that the Kindle knows
  { 4, function() told(); on = true; mgr:toggleWifiOn(function() ran = ran + 1 end, false, true) end },
  { 28, function() T.eq(T.name(), "hush_confirm", "after 25 seconds: a question"); T.shot("wifi-none"); T.audit("wifi-none"); calm("waiting for a network"); T.press("Choose a network") end },
  { 1.5, function() T.eq(lists, 1, "the networks are looked for"); T.shot("wifi-list"); T.check(not mgr.pending_connectivity_check, "nothing switches it off meanwhile"); UIManager:close(T.top()) end },
  -- somebody else asks for the Wi-Fi ("Do you want to turn on Wi-Fi?"), then the call goes on
  { 1, function() on, connected, ran = false, false, 0; mgr:runWhenConnected(function() ran = ran + 1 end) end },
  { 0.8, function() T.shot("wifi-prompt"); T.press("Turn on") end },
  { 2, function() T.check(waiting(), "connecting", T.name()); on, connected = true, true end },
  { 1.2, function() T.eq(ran, 1, "the call goes on"); T.check(not waiting(), "no message left over", T.name()); calm("a call that needs the Wi-Fi") end },
}
