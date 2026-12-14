--[[
Bag Buddy - core: saved variables, events, slash commands.
Makes the game's own bags better (it does not replace them): items locked to
fixed slots, and "make room" by dropping the least valuable items.
]]

local ADDON, ns = ...

local PREFIX = "|cff66ccffBag Buddy|r: "

-- account-wide saved variables; every key a setting or data table has a default here
ns.DEFAULTS = {
    loadoutMode = "quest",   -- or "raid" (Loadout.lua)
    statRole = "any",   -- or "physical", "caster": which gear stats are yours
    sortPreset = "blizzard",   -- or "bagbuddy", "custom" (SortOrder.lua)
    showLocks = true,   -- draw the lock mark on locked slots
    showJunkCoin = true,   -- a coin on grey items that a vendor buys (Locks.lua)
    showMinimapButton = true,   -- the minimap button (Minimap.lua)
    minimapAngle = 215, -- where it sits around the minimap, in degrees
}

-- what "Deposit" in the bank window stores (class 7 = trade goods, 3 = gems, 9 = recipes); key = setting
ns.DEPOSIT_CATS = {
    { key = "bankCloth", label = "Cloth", on = true },
    { key = "bankLeather", label = "Leather", on = true },
    { key = "bankMetal", label = "Metal & Stone (ore, bars, stone)", on = true },
    { key = "bankHerb", label = "Herbs", on = true },
    { key = "bankElemental", label = "Elemental", on = true },
    { key = "bankEnchanting", label = "Enchanting materials", on = true },
    { key = "bankOther", label = "Other trade goods and parts", on = true },
    { key = "bankMeat", label = "Meat", on = false },
    { key = "bankGems", label = "Gems", on = false },
    { key = "bankRecipes", label = "Recipes", on = false },
}
for _, c in ipairs(ns.DEPOSIT_CATS) do ns.DEFAULTS[c.key] = c.on end

-- Forever detection (Blizzard's "Camelot" client)
ns.isForever = WOW_PROJECT_CAMELOT ~= nil and WOW_PROJECT_ID == WOW_PROJECT_CAMELOT

function ns.Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. msg)
end

-- copper -> "1[gold] 2[silver] 3[copper]" with the game's coin icons. Our own, because the
-- client's GetCoinTextureString throws ("attempt to call a nil value") in Forever.
local COIN = "|TInterface\\MoneyFrame\\UI-%sIcon:12:12:2:0|t"

function ns.Money(copper)
    copper = math.floor(copper or 0)
    local gold, silver, rest = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
    local parts = {}
    if gold > 0 then table.insert(parts, gold .. COIN:format("Gold")) end
    if silver > 0 then table.insert(parts, silver .. COIN:format("Silver")) end
    if rest > 0 or #parts == 0 then table.insert(parts, rest .. COIN:format("Copper")) end
    return table.concat(parts, " ")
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
    -- bankAlways[itemID] / bankNever[itemID] = true : your own deposit lists (BankDeposit.lua)
    BagBuddyDB.bankAlways = BagBuddyDB.bankAlways or {}
    BagBuddyDB.bankNever = BagBuddyDB.bankNever or {}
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
    { "/bab bank", "bank open: store crafting materials (the Deposit button of the bank window does the same)" },
    { "/bab mode", "switch between the Questing and Raid night loadouts" },
    { "/bab rules", "item rules: click an item to say it is yours / not yours" },
    { "/bab pack [drop|topup|sell]", "bank open: pack your bags for the loadout, drop off, top up, or set up a sell run" },
    { "/bab pick", "pick mode: click an item to cycle it: always deposit / never deposit / default" },
    { "/bab clean", "review the items you most likely don't need any more, and delete them" },
    { "/bab forget", "show the items you told \"Keep\" in the review again" },
    { "/bab why <item>", "what Bag Buddy knows about an item and why it is (not) in the review list" },
    { "/bab sort [bank]", "sort the bags (or the open bank) around your locked slots (the game's cleanup button does this too)" },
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
    elseif cmd == "bank" then
        ns.DepositNow()
    elseif cmd == "mode" then
        ns.SetLoadoutMode(ns.LoadoutMode() == "raid" and "quest" or "raid")
    elseif cmd == "rules" then
        ns.SetRuleMode(not ns.ruleMode)
    elseif cmd == "pack" then
        ns.Haul((rest or ""):lower():match("^(%a+)") or "pack")
    elseif cmd == "pick" then
        ns.SetPickMode(not ns.pickMode)
    elseif cmd == "room" then
        ns.OpenRoom()
    elseif cmd == "clean" then
        ns.OpenCleanup()
    elseif cmd == "sort" then
        ns.StartSort((rest or ""):lower():find("^bank") and "bank" or "bags")
    elseif cmd == "lock" then
        ns.SetLockMode(not ns.lockMode)
    else
        ns.OpenSettings()
    end
end
