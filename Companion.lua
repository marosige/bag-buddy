--[[
Bag Buddy - how much Bag Buddy does: two levels of the same addon, ns.Mode() (docs/vision.md)
  "full"      Full, the default and what the addon is for: Bag Buddy runs your bags and bank
  "sidekick"  Light: your bags stay the game's, or another bag addon's (Bagnon and the like, found by itself);
              only the Clean Up window (the minimap button) and the loot swap
The names the player sees are in ns.LEVELS alone; the keys are what is saved (db.level).
]]

local ADDON, ns = ...

-- short: what it is in a few words; plus: what its list starts from; does: what it can do
ns.LEVELS = {
    { key = "sidekick", name = "Light", short = "Helps you make room", plus = "It has",
        does = { "Clean Up window", "Loot swap", "Your bags stay the game's" },
        icon = "Interface\\Icons\\INV_Misc_Bag_08" },
    { key = "full", name = "Full", short = "Runs your bags and bank", plus = "Everything in Light, plus",
        does = { "One-click sorting", "Packing lists for every adventure", "Detailed filters", "Sell and send runs",
            "Auction or vendor, by price", "To-do list" },
        icon = "Interface\\AddOns\\BagBuddy\\icon.tga" },
}

function ns.LevelInfo(key)
    for _, level in ipairs(ns.LEVELS) do
        if level.key == key then return level end
    end
end

local OTHERS = { "Bagnon", "Baganator", "ArkInventory", "AdiBags", "Combuctor", "OneBag3", "BetterBags", "LiteBag" }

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

-- next to another bag addon always Light
function ns.Mode()
    if ns.OtherBagAddon() or ns.db.level == "sidekick" then return "sidekick" end
    return "full"
end

-- does Bag Buddy run the bags (its buttons, sorting, marks, advice)?
function ns.Full()
    return ns.Mode() == "full"
end

-- our "Vendor" / "Auction" tooltip lines: only when Bag Buddy runs the bags, and your setting
function ns.ShowAHPrice()
    return ns.AuctionOn() and ns.db.showAHPrice ~= false
end

-- (owner, 2026-12-21: "whoever has another auction addon") Bag Buddy's auction logic, off: no auction window, no scan, no
-- auction price on a tooltip, and what is for sale is for sale: a vendor window or the auction house decides what happens
function ns.AuctionOn()
    return ns.Full() and ns.db ~= nil and ns.db.auctionOn ~= false
end

-- takes a reload: the buttons are put on the game's windows when they load. Full next to another bag addon turns that one off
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
    if level == ns.Mode() then
        ns.db.level, ns.db.nextLevel = level, nil
    else
        ns.db.nextLevel = level
    end
end

-- before the buttons go on the game's windows (this file's listener is the first)
ns.On("loaded", function()
    if ns.LevelInfo(ns.db.nextLevel) then ns.db.level = ns.db.nextLevel end
    ns.db.nextLevel = nil
end)

-- picked in the welcome window: false when it needs no reload
function ns.ChooseLevel(level)
    if level == ns.Mode() then
        ns.PickLevel(level)
        return false
    end
    ns.SetLevel(level)
    return true
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function()
    local db = ns.db
    if not db then return end
    local other = ns.OtherBagAddon()
    if other then
        -- next to another bag addon: no window, one line the first time (and when it changes)
        if db.otherNoted ~= other then
            db.otherNoted = other
            ns.Print("works next to " .. other .. ": the minimap button opens Clean Up. "
                .. "To let Bag Buddy run your bags: /bab options.")
        end
    elseif not ns.LevelInfo(db.level) and not db.welcomed and ns.ShowWelcome then
        db.welcomed = true
        ns.ShowWelcome()
    end
end)
