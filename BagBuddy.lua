--[[
Bag Buddy - core: saved variables, events, slash commands.
Makes the game's own bags better (it does not replace them): items locked to
fixed slots, and "make room" by dropping the least valuable items.
]]

local ADDON, ns = ...

local PREFIX = "|cff66ccffBag Buddy|r: "

-- account-wide saved variables; every key a setting or data table has a default here
ns.DEFAULTS = {
    showLocks = true,   -- draw the lock mark on locked slots
    showMinimapButton = true,   -- the minimap button (Minimap.lua)
    minimapAngle = 215, -- where it sits around the minimap, in degrees
}

-- Forever detection (Blizzard's "Camelot" client)
ns.isForever = WOW_PROJECT_CAMELOT ~= nil and WOW_PROJECT_ID == WOW_PROJECT_CAMELOT

function ns.Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. msg)
end

---------------------------------------------------------------------------
-- Tiny event bus: ns.On("settings", fn) / ns.Fire("settings")
---------------------------------------------------------------------------

local listeners = {}

function ns.On(name, fn)
    listeners[name] = listeners[name] or {}
    table.insert(listeners[name], fn)
end

function ns.Fire(name, ...)
    for _, fn in ipairs(listeners[name] or {}) do fn(...) end
end

---------------------------------------------------------------------------
-- Saved variables
---------------------------------------------------------------------------

local function InitDB()
    BagBuddyDB = BagBuddyDB or {}
    for key, value in pairs(ns.DEFAULTS) do
        if BagBuddyDB[key] == nil then BagBuddyDB[key] = value end
    end
    -- pins[Name-Realm] = { ["bag:slot"] = itemID (0 = empty slot) } : see Locks.lua
    BagBuddyDB.pins = BagBuddyDB.pins or {}
    -- keep[itemID] = true : items you told "Keep" in the review of unneeded items
    BagBuddyDB.keep = BagBuddyDB.keep or {}
    ns.db = BagBuddyDB
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:SetScript("OnEvent", function(self, event, name)
    if name ~= ADDON then return end
    self:UnregisterEvent("ADDON_LOADED")
    InitDB()
    ns.Fire("loaded")
end)

---------------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------------

local HELP = {
    { "/bab", "open the settings" },
    { "/bab lock", "lock mode: click a bag slot to lock or unlock it" },
    { "/bab room", "make room: what to drop first when the bags are full, with the vendor value" },
    { "/bab clean", "review the items you most likely don't need any more, and delete them" },
    { "/bab forget", "show the items you told \"Keep\" in the review again" },
    { "/bab why <item>", "what Bag Buddy knows about an item and why it is (not) in the review list" },
    { "/bab sort", "sort the bags around your locked slots (the game's cleanup button does this too)" },
    { "/bab help", "list all commands" },
}

SLASH_BAGBUDDY1 = "/bab"
SLASH_BAGBUDDY2 = "/bagbuddy"
SlashCmdList["BAGBUDDY"] = function(msg)
    local cmd = (msg or ""):lower():match("^%s*(%S*)")
    local rest = (msg or ""):match("^%s*%S+%s+(.*)$")
    if cmd == "help" or cmd == "?" then
        ns.Print("commands:")
        for _, row in ipairs(HELP) do
            DEFAULT_CHAT_FRAME:AddMessage("  |cffffd100" .. row[1] .. "|r  " .. row[2])
        end
    elseif cmd == "forget" then
        ns.ForgetKept()
    elseif cmd == "why" then
        ns.ExplainItem(rest)
    elseif cmd == "room" then
        ns.OpenRoom()
    elseif cmd == "clean" then
        ns.OpenCleanup()
    elseif cmd == "sort" then
        ns.StartSort()
    elseif cmd == "lock" then
        ns.SetLockMode(not ns.lockMode)
    else
        ns.OpenSettings()
    end
end
