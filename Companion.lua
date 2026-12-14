--[[
Bag Buddy - how much of it you want (db.level), each level adding to the one before:
  "lists"  only the Bag Buddy window: quest items to throw away and making room
  "prices" + the auction house scan and "AH Sell Price" in item tooltips
  "advice" + where every item should go: the marks on your bags and the tooltip line
  "full"   + Bag Buddy packs: its button on the bags and the bank, the vendor's Sell, the Rules tab
Full ("Auto packing") works best on its own, so next to another bag addon it offers to turn that one
off or to step back. The choice is made on the cards (Options.lua): on the Settings tab, and in a
window of its own the first time.
]]

local ADDON, ns = ...

local OTHERS = { "Bagnon", "Baganator", "ArkInventory", "AdiBags", "Combuctor", "OneBag3", "BetterBags", "LiteBag" }

-- name and text: always shown under each card (Options.lua)
ns.LEVELS = {
    { key = "lists", label = "Clean-up", icon = "Interface\\Icons\\INV_Crate_01",
      text = "No vendor near? Throw out your least valuable things. At a vendor, sell them."
          .. "\n\nWatches for quest items that are now junk." },
    { key = "prices", label = "AH prices", icon = "Interface\\Icons\\INV_Misc_Coin_02",
      text = "Scans the auction house.\n\nShows the prices in item tooltips." },
    { key = "advice", label = "Advice", icon = "Interface\\Icons\\INV_Misc_Note_01",
      text = "Marks the items in your bags.\n\nTooltips say what to do with them." },
    { key = "full", label = "Auto packing", icon = "Interface\\Icons\\INV_Misc_Bag_08",
      text = "The bags' clean-up button becomes Pack Bags.\n\nPacks bags and bank, sells with one button." },
}

local RANK = {}
for i, l in ipairs(ns.LEVELS) do RANK[l.key] = i end

-- loaded, or on and about to load: Bagnon and Baganator load after Bag Buddy (alphabetical), so
-- when ours sets itself up they are not loaded yet
local function Loaded(name)
    local api = C_AddOns or {}
    local is = api.IsAddOnLoaded or IsAddOnLoaded
    if is and is(name) then return true end
    -- on for this character: the game's own check (AddOnUtil) asks by the player's GUID and wants
    -- "All"; a name, or "Some", is the state over all your characters (on for another one)
    local player = UnitGUID and UnitGUID("player")
    if not (player and api.GetAddOnEnableState) then return false end
    local ok, state = pcall(api.GetAddOnEnableState, name, player)
    local all = Enum and Enum.AddOnEnableState and Enum.AddOnEnableState.All or 2
    if not (ok and state == all) then return false end
    local onDemand = api.IsAddOnLoadOnDemand or IsAddOnLoadOnDemand
    if onDemand and onDemand(name) then return false end
    if api.IsAddOnLoadable then
        local fine, loadable = pcall(api.IsAddOnLoadable, name, player)
        if fine and loadable == false then return false end
    end
    return true
end

local function Others()
    local list = {}
    for _, name in ipairs(OTHERS) do
        if Loaded(name) then table.insert(list, name) end
    end
    return list
end

-- the names of the other bag addons running ("Bagnon"), or nil
function ns.OtherBagAddon()
    local list = Others()
    if #list > 0 then return table.concat(list, ", ") end
end

-- not chosen yet: everything, or only the lists next to another bag addon
function ns.Level()
    if RANK[ns.db.level] then return ns.db.level end
    return ns.OtherBagAddon() and "lists" or "full"
end

-- at: another level than yours to ask about (the Settings tab shows the picked one before a reload)
function ns.AtLeast(level, at)
    return RANK[at or ns.Level()] >= RANK[level]
end

-- does Bag Buddy run the bags (its buttons, sorting, the Rules tab)?
function ns.Full()
    return ns.AtLeast("full")
end

-- can you lock bag slots? (full always; below it, a setting)
function ns.CanLock()
    return ns.Full() or ns.db.lockSlots == true
end

-- takes a reload: the parts of each level are put on the game's windows when it loads
function ns.SetLevel(level)
    ns.db.level, ns.db.nextLevel = level, nil
    local disable = (C_AddOns and C_AddOns.DisableAddOn) or DisableAddOn
    if level == "full" and disable then
        local player = UnitGUID and UnitGUID("player") or UnitName("player")
        for _, name in ipairs(Others()) do disable(name, player) end
    end
    ReloadUI()
end

-- picked in the settings: it waits for a reload (the button there, or any later one)
function ns.PickLevel(level)
    if level == ns.Level() then
        ns.db.level, ns.db.nextLevel = level, nil
    else
        ns.db.nextLevel = level
    end
end

-- before the parts of each level go on the game's windows (this file's listener is the first)
ns.On("loaded", function()
    if RANK[ns.db.nextLevel] then ns.db.level = ns.db.nextLevel end
    ns.db.nextLevel = nil
end)

-- a click in the welcome window: false when nothing changes, so no reload is needed
function ns.ChooseLevel(level)
    if level == ns.Level() and not (level == "full" and ns.OtherBagAddon()) then
        ns.db.level = level
        return false
    end
    ns.SetLevel(level)
    return true
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function()
    -- the first time, and whenever another bag addon runs next to auto packing
    local db = ns.db
    if not (db and ns.ShowWelcome) then return end
    local chosen = RANK[db.level]
    if (not chosen and not db.welcomed) or (ns.OtherBagAddon() and (not chosen or db.level == "full")) then
        db.welcomed = true
        ns.ShowWelcome()
    end
end)
