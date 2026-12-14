--[[
Bag Buddy - at a vendor: a "Sell" button next to the vendor's filter, for everything Bag Buddy marked
with a coin (grey junk, and what you would sell to a vendor). One item every 0.12 s, only what is still
in its slot; asks first when it is more than the vendor can buy back (12).
]]

local ADDON, ns = ...

local BUYBACK_SLOTS = 12
local button

-- what in the carried bags goes to the vendor
local function ToSell()
    local list, worth = {}, 0
    for _, e in ipairs(ns.Evaluate(ns.CarriedBags())) do
        if e.sellTo == "vendor" and not ns.IsLocked(e.bag, e.slot) and (e.f.price or 0) > 0 then
            local value = e.f.price * e.count
            table.insert(list, { bag = e.bag, slot = e.slot, itemID = e.itemID, value = value })
            worth = worth + value
        end
    end
    return list, worth
end

local function Update()
    if not button then return end
    local frame = _G.MerchantFrame
    local buying = frame and frame:IsShown() and (frame.selectedTab or 1) == 1
    button:SetShown(buying and true or false)
    if not buying then return end
    local list = ToSell()
    button:SetText(#list > 0 and ("Sell (" .. #list .. ")") or "Sell")
    button:SetEnabled(#list > 0 and not ns.IsDeleting())
end

local function Sell()
    local list = ToSell()
    if #list == 0 then return end
    if #list > BUYBACK_SLOTS then
        StaticPopup_Show("BAGBUDDY_SELL_MARKED", #list)
    else
        ns.DeleteEntries(list, "sell")
    end
end

StaticPopupDialogs["BAGBUDDY_SELL_MARKED"] = {
    text = "Sell %d items? The vendor can only buy back the last 12.",
    button1 = "Sell",
    button2 = CANCEL or "Cancel",
    timeout = 0,
    whileDead = false,
    hideOnEscape = true,
    OnAccept = function() ns.DeleteEntries(ToSell(), "sell") end,
}

local function Setup()
    local frame = _G.MerchantFrame
    if button or not frame then return end
    button = CreateFrame("Button", "BagBuddySellButton", frame, "UIPanelButtonTemplate")
    button:SetSize(90, 22)
    if frame.FilterDropdown then
        button:SetPoint("RIGHT", frame.FilterDropdown, "LEFT", -10, 0)
    else
        button:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -140, -31)
    end
    button:SetScript("OnClick", Sell)
    button:SetScript("OnEnter", function(self)
        local list, worth = ToSell()
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText("Sell")
        GameTooltip:AddLine("What Bag Buddy marked with a coin: junk, and what you would sell anyway.", 1, 1, 1, true)
        if #list > 0 then GameTooltip:AddLine(#list .. " items, " .. ns.Money(worth), 1, 0.82, 0) end
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    if type(_G.MerchantFrame_Update) == "function" then hooksecurefunc("MerchantFrame_Update", Update) end
    frame:HookScript("OnShow", Update)
end

ns.On("loaded", function()
    Setup()
    ns.On("placesChanged", Update)
    ns.On("itemsChanged", Update)
end)
