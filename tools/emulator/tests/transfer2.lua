-- Send books over Wi-Fi: slow and lost senders, wrong addresses, and a new number after too many of them.
local T = HUSHTEST
local UIManager = require("ui/uimanager")
local lfs = require("libs/libkoreader-lfs")
local time = require("ui/time")
local HOME = os.getenv("KO_HOME")
local dir = HOME .. "/up2"
local function rf(p) local f = io.open(dir .. "/" .. p); if not f then return "<none>" end; local s = f:read("*a"); f:close(); return s end
local function parts() local n = 0; for f in lfs.dir(HOME .. "/books") do if f:match("%.part$") then n = n + 1 end end return n end
local worst, last = 0, nil
local function beat()
    local now = time.to_number(time.monotonic())
    if last then worst = math.max(worst, now - last) end
    last = now
    UIManager:scheduleIn(0.05, beat)
end
local code
T.run{
  { 3, function() os.execute("rm -rf '" .. dir .. "'; mkdir -p '" .. dir .. "'; rm -f '" .. HOME .. "/books/later.epub' '" .. HOME .. "/books/early.epub'"); T.H():showTransfer(T.top()) end },
  { 2, function()
      code = require("hushtransfer").Server.code
      os.execute(string.format("python3 -I '%s/transfer-client.py' %s '%s' >/dev/null 2>&1 &", os.getenv("HUSH_TESTS_DIR"), code, dir))
      beat()
  end },
  { 28, function()
      T.check(rf("finished"):match("done"), "all senders are through")
      T.check(rf("slow-refused"):match(" 415 ") and rf("slow-refused"):match("^1300000/1300000"), "a refused file that takes 13 seconds gets its answer", rf("slow-refused"))
      T.check(rf("wrong-code"):match(" 403 ") and not rf("wrong-code"):match("ERROR"), "a wrong address gets its answer, however big the book", rf("wrong-code"))
      T.check(rf("comes-early"):match(" 503 "), "while a book arrives nobody else gets in", rf("comes-early"))
      T.check(rf("comes-later"):match(" 200 "), "a sender that has gone silent gives way after ten seconds", rf("comes-later"))
      T.eq(lfs.attributes(HOME .. "/books/later.epub", "size"), 50000, "the second book is there, all of it")
      T.eq(parts(), 0, "nothing half left"); T.check(not lfs.attributes(HOME .. "/books/silent.epub"), "the first one is not kept")
      T.check(worst < 0.6, "the app never stood still", string.format("%.2f s", worst))
      require("hushtransfer").Server.wrong = 41
  end },
  { 1, function() T.check(T.top().stopped, "too many wrong addresses: stopped"); T.shot("transfer-blocked"); T.press("Start again") end },
  { 1, function()
      local now = require("hushtransfer").Server.code
      T.check(require("hushtransfer").Server.sock ~= nil and now ~= code, "started again with another number", code .. " " .. now)
      os.remove(HOME .. "/books/later.epub")
  end },
}
