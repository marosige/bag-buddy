--[[
Bag Buddy - next to another bag addon (Bagnon ...). On the first start it asks which one runs your
bags. "All of Bag Buddy" turns the other addon off; keeping it leaves Bag Buddy with the two lists
(quest items you can throw away, and make room), nothing on your bags.
db.bagMode = "full" | "companion" (nil: not asked)
]]

local ADDON, ns = ...

local OTHERS = { "Bagnon", "Baganator", "ArkInventory", "AdiBags", "Combuctor", "OneBag3", "BetterBags", "LiteBag" }

local function Loaded(name)
    local is = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
    return is ~= nil and is(name) and true or false
end

function ns.OtherBagAddon()
    for _, name in ipairs(OTHERS) do
        if Loaded(name) then return name end
    end
end

-- does Bag Buddy run the bags (marks, buttons, sorting, the Items tab)?
function ns.Full()
    if ns.db.bagMode then return ns.db.bagMode == "full" end
    return ns.OtherBagAddon() == nil
end

-- the choice takes a reload: the other addon goes (full) or our bag parts stay away (companion)
function ns.SetBagMode(mode, other)
    ns.db.bagMode = mode
    local disable = (C_AddOns and C_AddOns.DisableAddOn) or DisableAddOn
    if mode == "full" and other and disable then disable(other, UnitName("player")) end
    ReloadUI()
end

StaticPopupDialogs = StaticPopupDialogs or {}
StaticPopupDialogs["BAGBUDDY_WHICH_BAGS"] = {
    text = "You also have %s. Who runs your bags?\n\nAll of Bag Buddy turns %s off. Or keep it, and use Bag Buddy only for its lists: quest items to throw away and making room.",
    button1 = "All of Bag Buddy",
    button2 = "Keep it",
    OnAccept = function(_, other) ns.SetBagMode("full", other) end,
    OnCancel = function(_, other, reason)
        if reason == "clicked" then ns.SetBagMode("companion", other) end
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = false,
}

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function()
    local other = ns.OtherBagAddon()
    if ns.db and not ns.db.bagMode and other then
        local popup = StaticPopup_Show("BAGBUDDY_WHICH_BAGS", other, other)
        if popup then popup.data = other end
    end
end)
