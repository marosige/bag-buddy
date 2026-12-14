--[[
Bag Buddy - one big choice, "does Bag Buddy run your bags?" (db.level):
  "full"    its Pack Bags button on the bags and the bank, sorting, the vendor's Sell, the Rules tab
  "advice"  your bags stay as they are (another bag addon, or just the way you like them)
Everything else works either way and has its own switch on the Settings tab (Options.lua): the
tooltip advice, the marks, the auction house prices; the clean-up lists are always there. Running
your bags works on its own only, so next to another bag addon it turns that one off.
Auctionator, when you have it, is where the auction prices come from: no second scan.
]]

local ADDON, ns = ...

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

-- not chosen yet: everything, unless another bag addon is there
function ns.Level()
    local level = ns.db.level
    if level == "full" or level == "advice" then return level end
    return ns.OtherBagAddon() and "advice" or "full"
end

-- does Bag Buddy run the bags (its buttons, sorting, the Rules tab)?
function ns.Full()
    return ns.Level() == "full"
end

-- can you lock bag slots? (when Bag Buddy runs the bags; else a setting, on the game's own bags)
function ns.CanLock()
    return ns.Full() or (ns.db.lockSlots == true and not ns.OtherBagAddon())
end

-- Auctionator's public prices, when you have it
function ns.Auctionator()
    local api = _G.Auctionator and _G.Auctionator.API and _G.Auctionator.API.v1
    return api and api.GetAuctionPriceByItemID and api or nil
end

-- our price line in tooltips: your choice; unasked, on unless Auctionator already shows prices
function ns.ShowAHPrice()
    if ns.db.showAHPrice == nil then return not ns.Auctionator() end
    return ns.db.showAHPrice
end

-- takes a reload: the buttons are put on the game's windows when they load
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

local CHOICES = { full = true, advice = true }

-- before the buttons go on the game's windows (this file's listener is the first)
ns.On("loaded", function()
    if CHOICES[ns.db.nextLevel] then ns.db.level = ns.db.nextLevel end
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
    -- the first time, and whenever another bag addon runs while Bag Buddy runs the bags
    local db = ns.db
    if not (db and ns.ShowWelcome) then return end
    local chosen = CHOICES[db.level]
    if (not chosen and not db.welcomed) or (ns.OtherBagAddon() and (not chosen or db.level == "full")) then
        db.welcomed = true
        ns.ShowWelcome()
    end
end)
