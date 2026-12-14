--[[
Bag Buddy - how much of it you want (db.level), each level adding to the one before:
  "lists"  only the Bag Buddy window: quest items to throw away and making room
  "prices" + the auction house scan and "AH Price" in item tooltips
  "advice" + where every item should go: the marks on your bags and the tooltip line
  "full"   + Bag Buddy packs: its button on the bags and the bank, the vendor's Sell, the Packing tab
Full works best on its own, so next to another bag addon it offers to turn that one off.
]]

local ADDON, ns = ...

local OTHERS = { "Bagnon", "Baganator", "ArkInventory", "AdiBags", "Combuctor", "OneBag3", "BetterBags", "LiteBag" }

ns.LEVELS = {
    { key = "lists", label = "Clean-up only", icon = "Interface\\Icons\\INV_Crate_01",
      text = "Quest items you can throw away, and Make Room when your bags are full. Nothing else changes." },
    { key = "prices", label = "+ AH prices", icon = "Interface\\Icons\\INV_Misc_Coin_02",
      text = "Also scans the auction house and shows the AH Price in item tooltips." },
    { key = "advice", label = "+ Advice", icon = "Interface\\Icons\\INV_Misc_Note_01",
      text = "Also says what to do with every item: marks on your bags (auction, vendor, bank ...) and a line in the tooltip." },
    { key = "full", label = "Full Bag Buddy", icon = "Interface\\Icons\\INV_Misc_Bag_08",
      text = "Also packs for you: one button sorts your bags and bank, one sells at the vendor, and you set the rules per item." },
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

function ns.AtLeast(level)
    return RANK[ns.Level()] >= RANK[level]
end

-- does Bag Buddy run the bags (its buttons, sorting, the Packing tab)?
function ns.Full()
    return ns.AtLeast("full")
end

-- can you lock bag slots? (full always; below it, a setting)
function ns.CanLock()
    return ns.Full() or ns.db.lockSlots == true
end

-- takes a reload: the parts of each level are put on the game's windows when it loads
function ns.SetLevel(level)
    ns.db.level = level
    local disable = (C_AddOns and C_AddOns.DisableAddOn) or DisableAddOn
    if level == "full" and disable then
        local player = UnitGUID and UnitGUID("player") or UnitName("player")
        for _, name in ipairs(Others()) do disable(name, player) end
    end
    ReloadUI()
end

-- (only add our entry: assigning a global of the game, even to itself, taints it, and the game then
-- blocks things like using an item from the bags)
StaticPopupDialogs["BAGBUDDY_WHICH_BAGS"] = {
    text = "Full Bag Buddy works best on its own.\n\nTurn %s off? Or step down: keep it, and let Bag Buddy only advise (change this any time in Bag Buddy's settings).",
    button1 = "Turn it off",
    button2 = "Step down",
    OnAccept = function() ns.SetLevel("full") end,
    OnCancel = function(_, _, reason)
        if reason == "clicked" then ns.SetLevel("advice") end
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = false,
}

-- a click on a level in the settings
function ns.ChooseLevel(level)
    if level == "full" and ns.OtherBagAddon() then
        StaticPopup_Show("BAGBUDDY_WHICH_BAGS", ns.OtherBagAddon())
    elseif level ~= ns.Level() then
        ns.SetLevel(level)
    end
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function()
    local other = ns.OtherBagAddon()
    if ns.db and other and (not RANK[ns.db.level] or ns.db.level == "full") then
        StaticPopup_Show("BAGBUDDY_WHICH_BAGS", other)
    end
end)
