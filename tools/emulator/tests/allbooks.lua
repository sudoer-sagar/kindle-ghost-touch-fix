local T = HUSHTEST
local UIManager = require("ui/uimanager")
local lfs = require("libs/libkoreader-lfs")
local dir = (os.getenv("KO_HOME") .. "/books")
local books = {}
for f in lfs.dir(dir) do
    if f:match("%.epub$") or f:match("%.mobi$") or f:match("%.azw3$") then table.insert(books, dir .. "/" .. f) end
end
table.sort(books)
local function rd() return require("apps/reader/readerui").instance end
local steps = { {4, function() T.log("books:", #books) end} }
for i, path in ipairs(books) do
    table.insert(steps, {0.5, function()
        if rd() then rd():handleEvent(require("ui/event"):new("Home")) end
    end})
    table.insert(steps, {2, function()
        T.log("OPEN", i, path:match("[^/]+$"))
        local t = T.top()
        T.log("  from", t and t.name)
        if t and t.name and t.name:match("^hush_") then UIManager:close(t) end
        require("apps/reader/readerui"):showReader(path)
    end})
    table.insert(steps, {12, function()
        local r = rd()
        T.log("  ->", r and r.document and ("pages " .. tostring(r.document:getPageCount())) or "NOT OPEN",
            "font", r and r.font and r.font.font_face, "lua KB", math.floor(collectgarbage("count")))
        if r and r.document then r.hush:showReaderMenu() end
    end})
    table.insert(steps, {1.5, function() T.shot(string.format("40-book%d", i)); local t = T.top(); if t and t.close then t:close() end end})
end
T.run(steps)
