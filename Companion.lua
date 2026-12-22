--[[
Bag Buddy - two modes, ns.Mode() (docs/vision.md):
  "full"       Bag Buddy runs your bags and the bank: marks, tooltip advice, Pack Bags, sorting, the
               vendor's Sell, auction prices (db.level = "full", the default)
  "sidekick"   the game's bags or another bag addon (Bagnon and the like, found by itself): only the
               clean-up lists (the minimap button); no selling, sorting or marks (db.level = "sidekick")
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

-- (owner, 2026-12-21: three levels) "sidekick" (the clean-up window, no more), "enchanted" (Enchanted Bag: Bag Buddy's windows,
-- sorting and bank view with two locked lists and a move-to-bank list, grey items sold) and "full" (Bag Buddy: the lists and
-- the packing for every loadout). ns.Mode() stays two-valued: "enchanted" runs the bags like "full" does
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

-- takes a reload: the buttons are put on the game's windows when they load. "full" next to another
-- bag addon turns that one off
function ns.SetLevel(level)
    ns.db.level, ns.db.nextLevel = level, nil
    local disable = (C_AddOns and C_AddOns.DisableAddOn) or DisableAddOn
    if level ~= "sidekick" and disable then
        local player = UnitGUID and UnitGUID("player") or UnitName("player")
        for _, name in ipairs(Others()) do disable(name, player) end
    end
    ReloadUI()
end

-- picked in the settings: between Enchanted Bag and Bag Buddy at once (both run the bags, each with its own lists, kept apart
-- when you go back and forth); to or from Sidekick it waits for a reload (the button there, or any later one)
function ns.PickLevel(level)
    local now = ns.Level()
    if level == now then
        ns.db.level, ns.db.nextLevel = level, nil
    elseif level ~= "sidekick" and now ~= "sidekick" then
        ns.db.nextLevel = nil
        if ns.SwitchLists then ns.SwitchLists(now, level) end
        ns.db.level = level
        if ns.ReseedLists then ns.ReseedLists() end
        ns.Fire("rulesChanged")
        ns.Fire("settings")
        ns.Fire("placesChanged")
    else
        ns.db.nextLevel = level
    end
end

local CHOICES = { full = true, sidekick = true, enchanted = true }

-- before the buttons go on the game's windows (this file's listener is the first)
ns.On("loaded", function()
    if CHOICES[ns.db.nextLevel] then ns.db.level = ns.db.nextLevel end
    ns.db.nextLevel = nil
end)

-- a click in the welcome window: false when nothing changes, so no reload is needed
function ns.ChooseLevel(level)
    if level == ns.Level() then
        ns.db.level = level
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
            ns.Print("works next to " .. other .. ": the minimap button has the clean-up lists. "
                .. "To try the full experience: /bab options.")
        end
    elseif not CHOICES[db.level] and not db.welcomed and ns.ShowWelcome then
        db.welcomed = true
        ns.ShowWelcome()
    end
end)
