--[[
Bag Buddy - core: saved variables, events, slash commands.
Improves the game's bags with item decisions, sorting, Pack Bags and reviewed vendor sales.
]]

local ADDON, ns = ...

local PREFIX = "|cff66ccffBag Buddy|r: "

-- account-wide saved variables; every setting has a default here
ns.DEFAULTS = {
    loadoutMode = "quest",      -- "quest" (Questing), "raid" (Dungeons & Raids) or "craft" (Crafting), Rules.lua
    auctionOn = true,           -- (owner, 2026-12-21) Bag Buddy's auction logic at all: the companion, the scan, the prices, the choice of auction or vendor
    ahPriceMode = "smart",      -- what an auction is listed for: "auto" (the usual price), "plus5", "plus10", "smart"
    ahDuration = 1,             -- how long: 1, 2 or 3, the game's own three (the shortest first)
    ahShare = 0.1,              -- sell at auction when it pays this % of your money more than a vendor
    autoSell = false,           -- sell previously approved vendor items when a vendor window opens
    showCoin = true,            -- the game's junk coin on items to sell to a vendor
    showMoves = true,           -- at the bank: a glow on what Pack Bags would move (owner, 0.1.250)
    showPocketItems = true,     -- at the bank: a border around the items of the open pocket kind
    bestIsMine = true,          -- the best supply you own is "my level" even when low, and weaker ones fill the slots left (Filters.lua)
    showTooltip = true,         -- "Bag Buddy: what to do" in the tooltips of your items
    showAHPrice = true,         -- "Vendor" / "Auction" prices in tooltips (full mode)
    showMinimapButton = true,
    showWidget = true,
    farewell = false,           -- the to-do lists the game settings Bag Buddy changed, to put back
    showBagFree = true,         -- the bag window's free slots on its icon (owner, 0.1.369)
    showBankFree = true,        -- Bank Buddy's free bank slots on its icon
    freeStyle = "game",         -- how they look: "game" "(27)" at the icon's foot, "buddy" "27" in its corner
    showKeyring = false,        -- the keys under your bags: the keyring at the end of a bag slot row shows them
    showBagSlots = true,        -- (owner, 0.1.383) your bags' slots and the keyring under the bag window's bags
    bagPoint = nil,             -- where you moved the bag window: { x, y } bottom left in UIParent's units
    widgetPinned = false,       -- (owner, 0.1.395) the widget's open list kept open: a click on it keeps it or lets it go
    widgetPoint = nil,          -- where you moved the kept list: { x, y } its top left in UIParent's units
    bagStart = "topleft",       -- where the combined bag starts: "topleft" (Bag Buddy) or "game" (bottom right)
    startConfig = "full",      -- what a character's lists start from: full, locked or empty (ns.START_CONFIGS)
    wantFree = 10,              -- Clean Up lists your cheapest things until this many bag slots would be free
    minimapAngle = 215,         -- where the minimap button sits, in degrees
    devOpenTogether = false,    -- (Developer Options) Bag Buddy and Bank Buddy open together, for testing
    devOptionsOpen = false,     -- (owner, 0.1.385) the Developer Options section opened in Settings (closed at first)
}

-- the last lines printed this session, for /bab debug (window build errors end up here)
ns.printLog = {}
local LOG_SIZE = 40

function ns.Print(msg)
    table.insert(ns.printLog, tostring(msg))
    if #ns.printLog > LOG_SIZE then table.remove(ns.printLog, 1) end
    DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. msg)
end

-- copper -> "1[gold] 2[silver] 3[copper]" with the game's coin icons. Our own, because the
-- client's GetCoinTextureString throws ("attempt to call a nil value") in Forever.
local COIN = "|TInterface\\MoneyFrame\\UI-%sIcon:12:12:2:0|t"

-- an item's Wowhead page, opened at its comments (what players say it is good for)
function ns.WowheadURL(itemID)
    return "https://www.wowhead.com/classic/item=" .. itemID .. "#comments"
end

-- an atlas when the client has it; false lets the caller fall back to a plain texture
function ns.SetAtlas(tex, name, useAtlasSize)
    if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(name) then
        tex:SetAtlas(name, useAtlasSize)
        return true
    end
    return false
end

function ns.Money(copper)
    copper = math.floor(copper or 0)
    local gold, silver, rest = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
    local parts = {}
    if gold > 0 then table.insert(parts, gold .. COIN:format("Gold")) end
    if silver > 0 then table.insert(parts, silver .. COIN:format("Silver")) end
    if rest > 0 or #parts == 0 then table.insert(parts, rest .. COIN:format("Copper")) end
    return table.concat(parts, " ")
end

-- what your own things are saved under: the whole name, so characters sharing a first name stay apart
function ns.CharKey()
    return ns.FullName() .. "-" .. (GetRealmName() or "?")
end

-- your name as the game shows it: on Forever a first name and a surname (UnitName's second return
-- is the surname there, not the realm), joined by the game's own NameUtil
function ns.FullName()
    if NameUtil and NameUtil.FormatUnitNameForDisplay then
        local ok, name = pcall(NameUtil.FormatUnitNameForDisplay, "player")
        if ok and type(name) == "string" and name ~= "" then return name end
    end
    return UnitName("player") or "?"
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

-- fn, however often it is asked for, once on the next frame (a pack or a sort brings dozens of the game's events in one)
function ns.Once(fn)
    local waiting = false
    return function()
        if waiting then return end
        waiting = true
        C_Timer.After(0, function()
            waiting = false
            fn()
        end)
    end
end

local inventoryAction

local function ActionListenerError(err)
    ns.Print("an inventory update failed; check the current operation.")
    if geterrorhandler then pcall(geterrorhandler(), err) end
end

function ns.InventoryBusy()
    return inventoryAction ~= nil
end

function ns.OwnsInventoryAction(token)
    return token ~= nil and inventoryAction == token
end

function ns.AcquireInventoryAction(label)
    if inventoryAction then
        ns.Print("finish " .. inventoryAction.label .. " before starting " .. label .. ".")
        return nil
    end
    local token = { label = label }
    inventoryAction = token
    local ok, err = pcall(ns.Fire, "inventoryAction")
    if not ok then
        if inventoryAction == token then inventoryAction = nil end
        ActionListenerError(err)
        return nil
    end
    return inventoryAction == token and token or nil
end

function ns.ReleaseInventoryAction(token)
    if token and inventoryAction == token then
        inventoryAction = nil
        local ok, err = pcall(ns.Fire, "inventoryAction")
        if not ok then ActionListenerError(err) end
    end
end

---------------------------------------------------------------------------
-- Saved variables
---------------------------------------------------------------------------

-- what was learned or remembered, not chosen, and your pockets (your own work): kept when the
-- settings start over
local SCHEMA = 3
local DATA = { "auction", "bank", "warband", "profMats", "recipes", "vendorSold", "auctionAsked", "auctionScan",
    "bankTabs", "bags", "bagTabs", "chars", "pockets", "packedFor", "packedLast", "gameChanges", "gameDeclined", "supplySeen", "parked", "vendorApproved", "ahApproved", "cooperation", "gearRoles", "profileRoles", "friendProfiles", "seen" }

-- when something was last read from the game (db.seen[what][key] = time()): the debug export says
-- how fresh each saved thing is. what: "bags", "bank" (key: a character or "warband"), "professions"
-- (key: a character, sub: the profession)
function ns.NoteSeen(what, key, sub)
    local db = ns.db
    if not (db and what and key) then return end
    db.seen = db.seen or {}
    db.seen[what] = db.seen[what] or {}
    local now = time and time() or nil
    if sub then
        local t = type(db.seen[what][key]) == "table" and db.seen[what][key] or {}
        t[sub] = now
        db.seen[what][key] = t
    else
        db.seen[what][key] = now
    end
end

local function InitDB()
    BagBuddyDB = BagBuddyDB or {}
    if BagBuddyDB.schema ~= SCHEMA then
        -- (not released: no migrations, old settings and choices are dropped)
        local fresh = { schema = SCHEMA }
        for _, key in ipairs(DATA) do fresh[key] = BagBuddyDB[key] end
        BagBuddyDB = fresh
    end
    for key, value in pairs(ns.DEFAULTS) do
        if BagBuddyDB[key] == nil then BagBuddyDB[key] = value end
    end
    -- (what earlier test versions saved and nothing reads any more)
    for _, key in ipairs({ "gearRole", "packedBank", "loadout", "groupOrder", "confirmSell", "autoSellTips" }) do BagBuddyDB[key] = nil end
    ns.db = BagBuddyDB
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:SetScript("OnEvent", function(self, _, name)
    if name ~= ADDON then return end
    self:UnregisterEvent("ADDON_LOADED")
    InitDB()
    ns.Fire("loaded")
end)

---------------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------------

local HELP = {
    { "/bab", "open the Clean Up list" },
    { "/bab options", "open Bag Buddy's settings in the game's options" },
    { "/bab sort [bank]", "sort the bags (or the open bank); the game's cleanup button does the same" },
    { "/bab pack", "at the bank: pack for your loadout (a click on a loadout in Bank Buddy does the same)" },
    { "/bab sellrun", "at the bank: pack for Selling (everything to sell into your bags, the rest into the bank)" },
    { "/bab scancheck", "at the auction house: read the auctions the game already holds and say whether a scan could save them; asks the server for nothing" },
    { "/bab parked", "list the stacks Selling put away and where each one is now; moves nothing" },
    { "/bab forgetparked", "forget parked stack tracking after checking both banks; moves nothing" },
    { "/bab mode", "the next loadout: Questing, Dungeons & Raids, Crafting" },
    { "/bab why <item>", "what Bag Buddy knows about a quest item" },
    { "/bab debug", "export Bag Buddy's data and calculations for checking (then /reload)" },
}

SLASH_BAGBUDDY1 = "/bab"
SLASH_BAGBUDDY2 = "/bagbuddy"
SlashCmdList["BAGBUDDY"] = function(msg)
    local cmd = (msg or ""):lower():match("^%s*(%S*)")
    local rest = (msg or ""):match("^%s*%S+%s+(.*)$")
    local needsFull = cmd == "sort" or cmd == "pack" or cmd == "sellrun" or cmd == "scancheck"
    if needsFull and not ns.Full() then
        ns.Print("for that, let Bag Buddy run your bags (/bab options).")
    elseif cmd == "help" or cmd == "?" then
        ns.Print("commands:")
        for _, row in ipairs(HELP) do
            DEFAULT_CHAT_FRAME:AddMessage("  |cffffd100" .. row[1] .. "|r  " .. row[2])
        end
    elseif cmd == "options" or cmd == "settings" or cmd == "config" then
        ns.OpenSettings()
    elseif cmd == "sort" then
        ns.StartSort((rest or ""):lower():find("^bank") and "bank" or "bags")
    elseif cmd == "pack" then
        ns.Pack("pack")
    elseif cmd == "sellrun" then
        ns.Pack("sell")
    elseif cmd == "scancheck" then
        ns.ScanAuctions(true)
    elseif cmd == "parked" then
        ns.PrintParked()
    elseif cmd == "forgetparked" then
        if ns.InventoryBusy() then
            ns.Print("finish the current inventory operation first.")
        else
            wipe(ns.Parked())
            ns.Print("parked stack tracking cleared; no items were moved.")
        end
    elseif cmd == "mode" then
        ns.SetLoadoutMode(ns.NextLoadout())
        ns.Print("loadout: " .. ns.LoadoutLabel() .. ".")
    elseif cmd == "debug" then
        ns.DebugExport()
    elseif cmd == "why" then
        ns.ExplainItem(rest)
    elseif cmd == "" then
        ns.ToggleCleanup()
    else
        ns.Print("unknown command. /bab help lists them.")
    end
end
