--[[
Bag Buddy - three ways to use it, ns.Mode():
  "full"   Bag Buddy runs your bags: rules, marks, tooltip advice, Pack Bags, sorting, the vendor's
           Sell, the Rules tab (db.level = "full", the default)
  "game"   the game's own bags with Bag Buddy's extras: slot locks (the game's sort skips them), the
           remembered bank (db.level = "game")
  "other"  next to another bag addon (Bagnon and the like), found by itself: nothing on the bags
In every mode: the clean-up lists (Make Room, Quest Items) on the minimap button, and auction prices
in tooltips unless a price addon (Auctionator, TradeSkillMaster) is there: then its prices are used
and nothing is scanned twice. Owner (0.1.152): no ladder of levels, no advice without rules.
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

function ns.Mode()
    if ns.OtherBagAddon() then return "other" end
    return ns.db.level == "game" and "game" or "full"
end

-- does Bag Buddy run the bags (its buttons, sorting, marks, advice, the Rules tab)?
function ns.Full()
    return ns.Mode() == "full"
end

-- can you lock bag slots? (not next to another bag addon: it has its own)
function ns.CanLock()
    return ns.Mode() ~= "other"
end

-- the price addon you have, by name, or nil: its prices are used, and it shows them itself
function ns.PriceAddon()
    local a = _G.Auctionator and _G.Auctionator.API and _G.Auctionator.API.v1
    if a and a.GetAuctionPriceByItemID then return "Auctionator" end
    if _G.TSM_API and _G.TSM_API.GetCustomPriceValue then return "TradeSkillMaster" end
end

-- its price for one of this item, or nil
function ns.PriceAddonPrice(itemID)
    local name = ns.PriceAddon()
    local ok, price
    if name == "Auctionator" then
        ok, price = pcall(_G.Auctionator.API.v1.GetAuctionPriceByItemID, ADDON, itemID)
    elseif name == "TradeSkillMaster" then
        ok, price = pcall(_G.TSM_API.GetCustomPriceValue, "DBMarket", "i:" .. itemID)
    end
    return ok and type(price) == "number" and price > 0 and price or nil
end

-- our "Vendor" / "Auction" tooltip lines: your setting, and only when no price addon shows its own
function ns.ShowAHPrice()
    return ns.db.showAHPrice ~= false and not ns.PriceAddon()
end

-- takes a reload: the buttons are put on the game's windows when they load. "full" next to another
-- bag addon turns that one off
function ns.SetLevel(level)
    ns.db.level, ns.db.nextLevel = level, nil
    local disable = (C_AddOns and C_AddOns.DisableAddOn) or DisableAddOn
    if level == "full" and disable then
        local player = UnitGUID and UnitGUID("player") or UnitName("player")
        for _, name in ipairs(Others()) do disable(name, player) end
    end
    ReloadUI()
end

-- picked in the settings ("full" or "game"): it waits for a reload (the button there, or any later one)
function ns.PickLevel(level)
    if level == ns.Mode() then
        ns.db.level, ns.db.nextLevel = level, nil
    else
        ns.db.nextLevel = level
    end
end

local CHOICES = { full = true, game = true }

-- before the buttons go on the game's windows (this file's listener is the first)
ns.On("loaded", function()
    if CHOICES[ns.db.nextLevel] then ns.db.level = ns.db.nextLevel end
    ns.db.nextLevel = nil
end)

-- a click in the welcome window: false when nothing changes, so no reload is needed
function ns.ChooseLevel(level)
    if level == ns.Mode() then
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
                .. "To let Bag Buddy run your bags instead: /bab options.")
        end
    elseif not CHOICES[db.level] and not db.welcomed and ns.ShowWelcome then
        db.welcomed = true
        ns.ShowWelcome()
    end
end)
