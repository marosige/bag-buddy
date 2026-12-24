--[[
Bag Buddy - how much Bag Buddy does: three levels of the same addon, ns.Level() = db.level (docs/vision.md)
  "sidekick"   Make Room: your bags stay the game's, or another bag addon's (Bagnon and the like, found by itself);
               only the Clean Up window (the minimap button) and the loot swap
  "enchanted"  Light: Bag Buddy runs your bags and bank, with simple lists
  "full"       Full: the detailed lists, packing, selling and sending, auction prices (the default)
The names the player sees are in ns.LEVELS alone; the keys are what is saved.
]]

local ADDON, ns = ...

-- each level adds to the one before it. short: what it is in a few words; does: what it adds. (owner, 2026-12-22: the middle
-- one was "Standard", which reads like the one to use; Full is the goal, so its name must not sound like the default)
ns.LEVELS = {
    { key = "sidekick", name = "Make Room", short = "Frees space, nothing more",
        does = { "Finds leftover quest items", "Offers to throw out your cheapest", "Your bags stay the game's" },
        icon = "Interface\\Icons\\INV_Misc_Bag_08" },
    { key = "enchanted", name = "Light", short = "Runs your bags and bank",
        does = { "Locked bag slots", "Locked bank slots", "Move to bank filter", "Grey items sold", "To-do list",
            "Auction prices" },
        icon = "Interface\\Icons\\INV_Misc_Bag_EnchantedMageweave" },
    { key = "full", name = "Full", short = "Packs for what you do next",
        does = { "Packing lists for every adventure", "Sell and send runs", "Auction or vendor, by price",
            "Detailed filters" },
        icon = "Interface\\AddOns\\BagBuddy\\icon.tga" },
}

-- a level by its key, and its place: 1 does the least
function ns.LevelInfo(key)
    for i, level in ipairs(ns.LEVELS) do
        if level.key == key then return level, i end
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

-- (owner, 2026-12-21: three levels) next to another bag addon always Make Room. ns.Mode() stays two-valued: Light runs the
-- bags like Full does
function ns.Level()
    if ns.OtherBagAddon() or ns.db.level == "sidekick" then return "sidekick" end
    if ns.db.level == "enchanted" then return "enchanted" end
    return "full"
end

function ns.Mode()
    return ns.Level() == "sidekick" and "sidekick" or "full"
end

function ns.Enchanted()
    return ns.Level() == "enchanted"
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

-- takes a reload: the buttons are put on the game's windows when they load. Light or Full next to another bag addon
-- turns that one off
function ns.SetLevel(level)
    ns.db.level, ns.db.nextLevel = level, nil
    local disable = (C_AddOns and C_AddOns.DisableAddOn) or DisableAddOn
    if level ~= "sidekick" and disable then
        local player = UnitGUID and UnitGUID("player") or UnitName("player")
        for _, name in ipairs(Others()) do disable(name, player) end
    end
    ReloadUI()
end

-- picked in the settings: between Light and Full at once (both run the bags); to or from Make Room it waits for a reload
-- (the button there, or any later one)
function ns.PickLevel(level)
    local now = ns.Level()
    if level == now then
        ns.db.level, ns.db.nextLevel = level, nil
    elseif level ~= "sidekick" and now ~= "sidekick" then
        ns.db.nextLevel = nil
        ns.db.level = level
        if ns.SwitchLists then ns.SwitchLists(level) end
        if ns.ReseedLists then ns.ReseedLists() end
        ns.Fire("rulesChanged")
        ns.Fire("settings")
        ns.Fire("placesChanged")
    else
        ns.db.nextLevel = level
    end
end

-- before the buttons go on the game's windows (this file's listener is the first)
ns.On("loaded", function()
    if ns.LevelInfo(ns.db.nextLevel) then ns.db.level = ns.db.nextLevel end
    ns.db.nextLevel = nil
    -- (Make Room has no lists of its own: what it came from, or goes to, may be the other level's)
    if ns.Full() and ns.SwitchLists then ns.SwitchLists(ns.Level()) end
end)

-- picked in the welcome window: false when it needs no reload
function ns.ChooseLevel(level)
    if level == ns.Level() or (level ~= "sidekick" and ns.Full()) then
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
