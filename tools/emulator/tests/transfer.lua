-- Send books over Wi-Fi: the code in the address, refused files, uploads, leaving while a book arrives.
local T = HUSHTEST
local UIManager = require("ui/uimanager")
local Event = require("ui/event")
local function K() return require("hushkit") end
local function S() return require("hushscreens") end
local function R() return require("hushreader") end
local function rf(p) local f = io.open(p); if not f then return "<none>" end; local s = f:read("*a"); f:close(); return s end
local dir = os.getenv("KO_HOME") .. "/up"
local function curl(args, out) return string.format("curl -s -m 20 -w ' %%{http_code}' %s > %s/%s 2>&1; ", args, dir, out) end
local url
T.run{
  { 3, function() os.execute("rm -rf '" .. dir .. "'; mkdir -p '" .. dir .. "'; rm -f '" .. os.getenv("KO_HOME") .. "/books/Up Test'*"); T.H():showTransfer(T.top()) end },
  { 2, function()
      T.audit("transfer"); T.shot("p-transfer")
      local srv = require("hushtransfer").Server
      T.check(srv.sock ~= nil and srv.code:match("^%d%d%d%d$"), "server is up with a code")
      url = "http://127.0.0.1:8080/" .. srv.code
      os.execute("(printf hello > " .. dir .. "/a.txt; cp '" .. T.book(2) .. "' " .. dir .. "/b.epub; "
          .. curl("http://127.0.0.1:8080/", "nocode") .. curl("http://127.0.0.1:8080/00000/", "wrong") .. curl("-o /dev/null " .. url, "page")
          .. curl("-T " .. dir .. "/a.txt '" .. url .. "/upload?name=evil.sh'", "sh") .. curl("-T " .. dir .. "/a.txt '" .. url .. "/upload?name=..%2F..%2Fx.txt'", "dots")
          .. curl("-T " .. dir .. "/b.epub '" .. url .. "/upload?name=Up%20Test.epub'", "one") .. curl("-T " .. dir .. "/b.epub '" .. url .. "/upload?name=Up%20Test.epub'", "two")
          .. "echo done > " .. dir .. "/finished) >/dev/null 2>&1 &")
  end },
  { 9, function()
      T.check(rf(dir .. "/finished"):match("done"), "all requests answered")
      T.check(rf(dir .. "/nocode"):match(" 403$"), "no code: refused", rf(dir .. "/nocode"))
      T.check(rf(dir .. "/wrong"):match(" 403$"), "wrong code: refused")
      T.check(rf(dir .. "/page"):match("200$"), "right code: page")
      T.check(rf(dir .. "/sh"):match(" 415$"), "a script is refused", rf(dir .. "/sh"))
      T.check(rf(dir .. "/one"):match(" 200$"), "a book arrives", rf(dir .. "/one"))
      T.check(rf(dir .. "/two"):match("Up Test %(2%)") , "the same name again gets a number", rf(dir .. "/two"))
      local lfs = require("libs/libkoreader-lfs")
      T.eq(lfs.attributes(os.getenv("KO_HOME") .. "/x.txt", "mode"), nil, "nothing is written outside the books folder")
      T.shot("p-transfer-received")
      require("hushtransfer").Server.uploading = { sock = { close = function() end } }
      T.press("Done")
  end },
  { 1, function() T.eq(T.name(), "hush_confirm", "leaving while a book arrives asks"); T.press("Cancel") end },
  { 1, function() require("hushtransfer").Server.uploading = nil; require("hushtransfer").Server.busy_t = -5000 end },
  { 1, function() T.check(require("hushtransfer").Server.sock == nil and T.top().stopped, "stops after a long idle time"); T.shot("p-transfer-idle"); UIManager:broadcastEvent(Event:new("Suspend")) end },
  { 0.5, function() UIManager:broadcastEvent(Event:new("Resume")) end },
  { 7, function() T.check(require("hushtransfer").Server.sock == nil and T.top().stopped, "waking up does not start a page that was stopped"); T.press("Start again") end },
  { 1, function()
      local srv = require("hushtransfer").Server
      T.check(srv.sock ~= nil, "starts again")
      -- a refused file must never make the Kindle wait, and a silent connection must not stay
      local socket = require("socket")
      local c = socket.connect("127.0.0.1", 8080); T.quiet = socket.connect("127.0.0.1", 8080); T.quiet:send("G")
      c:send("PUT /" .. srv.code .. "/upload?name=a.jpg HTTP/1.1\r\nHost: k\r\nContent-Length: 500000\r\n\r\nhello")
      local time = require("ui/time"); local worst = 0
      for _ = 1, 12 do local t = time.now(); srv.poll(); worst = math.max(worst, time.to_ms(time.now() - t)); socket.sleep(0.01) end
      T.check(worst < 200, "a refused file does not hold up the Kindle", worst .. " ms"); c:close()
      -- somebody who opens every connection there is and says nothing must not lock the owner out
      T.silent = {}
      for i = 1, 8 do T.silent[i] = socket.connect("127.0.0.1", 8080) end
      local most = 0
      for _ = 1, 12 do srv.poll(); most = math.max(most, #srv.clients); socket.sleep(0.02) end
      T.check(most >= 5, "silent connections take every free place", most)
      os.execute(curl("-o /dev/null " .. "http://127.0.0.1:8080/" .. srv.code .. "/", "crowded"):gsub("; $", " &"))
      T.busy = srv.busy_t
  end },
  { 17, function()
      local srv = require("hushtransfer").Server
      T.check(rf(dir .. "/crowded"):match("200$"), "the owner still gets the page", rf(dir .. "/crowded"))
      for i = 1, 8 do T.silent[i]:close() end
      srv.poll(); T.eq(#srv.clients, 0, "a silent connection is dropped after 15 s"); T.quiet:close()
      T.check(os.time() - srv.busy_t >= 15, "... and does not keep the Kindle awake")
      local cmd = {}; for i = 1, 45 do cmd[i] = "curl -s -m 5 -o /dev/null http://127.0.0.1:8080/99999/" end
      os.execute("(" .. table.concat(cmd, "; ") .. ") >/dev/null 2>&1 &")
  end },
  { 6, function() T.check(require("hushtransfer").Server.sock == nil and T.top().stopped, "somebody guesses the number: the page is switched off", T.top().status); T.shot("p-transfer-blocked"); T.press("Start again") end },
  { 1, function() T.check(require("hushtransfer").Server.sock ~= nil, "and can be started again"); T.press("Done") end },
  { 1, function() T.check(require("hushtransfer").Server.sock == nil, "stops when leaving"); T.eq(T.name(), "hush_home", "back on Home")
      os.execute("rm -rf '" .. dir .. "' '" .. os.getenv("KO_HOME") .. "/books/Up Test'* '" .. os.getenv("KO_HOME") .. "/books/'*_x.txt") end },
}
