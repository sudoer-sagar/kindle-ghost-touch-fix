-- Gives the demo library some history: books in progress, one finished, bookmarks and a highlight.
-- Run with: EMU=~/koemu-demo RESET=1 tools/emulator/emu.sh tools/demo/prepare.lua 200
local T = HUSHTEST
local UIManager = require("ui/uimanager")
local DocSettings = require("docsettings")
local function rd() return require("apps/reader/readerui").instance end
local function book(name) for _, p in ipairs(T.books()) do if p:find(name, 1, true) then return p end end end
local function open(name) require("hushscreens").openBook(book(name), nil) end
local function close() if rd() then rd():onClose() end end
local function at(pct) rd():handleEvent(require("ui/event"):new("GotoPercent", pct)) end
local function finish(name)
    local ds = DocSettings:open(book(name))
    local s = ds:readSetting("summary") or {}
    s.status = "complete"; s.modified = os.date("%Y-%m-%d")
    ds:saveSetting("summary", s); ds:saveSetting("percent_finished", 1); ds:flush()
end
local steps = {}
local function add(d, f) table.insert(steps, { d, f }) end
for _, b in ipairs({ { "Winter Letters", 22 }, { "Notes on Stillness", 61 }, { "Salt and Lantern", 9 }, { "The Glass Observatory", 47 } }) do
    add(3, function() open(b[1]) end)
    add(6, function() at(b[2]) end)
    add(2, close)
end
add(3, function() open("The Quiet Hours") end)
add(6, function() rd().rolling:onGotoPage(8) end)
add(2, function() rd().bookmark:onToggleBookmark() end)
add(1, function() rd().rolling:onGotoPage(23) end)
add(2, function() rd().bookmark:onToggleBookmark() end)
add(1, function() at(34) end)
add(3, function()
    -- a highlight on the current page: its first sentence
    local doc = rd().document
    local xp = doc:getXPointer()
    local text, pos0, pos1
    pcall(function()
        local r = doc:getTextFromXPointers(xp, doc:getNextVisibleWordEnd(xp, 14) or xp, true)
        text = r and r.text
    end)
    T.log("highlight text", text)
end)
add(2, close)
add(2, function() finish("A Field Guide to Small Weather"); finish("The Cartographer"); T.log("prepared") end)
T.run(steps)
