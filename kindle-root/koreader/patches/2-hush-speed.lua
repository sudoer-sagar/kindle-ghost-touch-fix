--[[
Hush: a faster start for KOReader.

KOReader's list of actions (frontend/dispatcher.lua) loads most of the book reader's code. Every plugin asks for
it while KOReader starts, only to add its own actions to the list: 1.7 of the 6.4 seconds a start takes on a
Kindle Paperwhite 4. Here the plugins get a stand-in that notes what they add. The real list is loaded the moment
anything else is wanted from it, with everything that was noted.
]]

if package.loaded["dispatcher"] then return end

local real
local notes, wants_init = {}, false
local stand_in = {}

local function load()
    if real then return real end
    package.loaded["dispatcher"] = nil
    local ok, mod = pcall(require, "dispatcher")
    package.loaded["dispatcher"] = stand_in
    if not ok then error(mod, 0) end
    real = mod
    stand_in.registerAction, stand_in.removeAction, stand_in.init = nil, nil, nil -- from now on the real ones
    for _, n in ipairs(notes) do real[n[1]](real, n[2], n[3]) end
    notes = nil
    if wants_init then real:init() end
    return real
end

local last = {} -- [name] = what was noted last (every opened book registers the same names again)
local function note(kind, name, value)
    if last[name] ~= kind then
        last[name] = kind
        notes[#notes + 1] = { kind, name, value }
    end
    return true
end
function stand_in.registerAction(_, name, value) return note("registerAction", name, value) end
function stand_in.removeAction(_, name) return note("removeAction", name) end
function stand_in.init() wants_init = true end

setmetatable(stand_in, {
    __index = function(_, key) return load()[key] end,
    __newindex = function(_, key, value) load()[key] = value end,
})
package.loaded["dispatcher"] = stand_in
