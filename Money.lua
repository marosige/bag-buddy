--[[
Bag Buddy - "what you would have": at the bottom left of the bags and the bank (the game shows your
money bottom right), your money plus what Bag Buddy would sell, twice: from your bags, and with the
bank too (as you last saw it). Vendor prices in full; auction prices 20% less, to be safe.
]]

local ADDON, ns = ...

local AH_SAFETY = 0.8

-- what selling this entry would bring (0: not something Bag Buddy would sell)
function ns.SaleValue(e, ahPrice)
    local count = e.count or 1
    local vendor = (e.f.price or 0) * count
    if e.sellTo == "vendor" then return vendor end
    if e.sellTo == "ah" then
        return ahPrice and math.floor(ahPrice * count * AH_SAFETY) or vendor
    end
    return 0
end

local cache
ns.On("placesChanged", function() cache = nil end)

-- money you would have: selling from the bags, and from the bags and the bank
function ns.Worth()
    if not cache then
        local carried = ns.CarriedBags()
        local mine = {}
        for _, b in ipairs(carried) do mine[b] = true end
        local bags, bank = 0, 0
        for _, e in ipairs(ns.Evaluate(carried, nil, ns.RememberedBank())) do
            local v = ns.SaleValue(e, ns.AHPrice and ns.AHPrice(e.itemID))
            if mine[e.bag] then bags = bags + v else bank = bank + v end
        end
        cache = { bags = bags, bank = bank }
    end
    local money = GetMoney and GetMoney() or 0
    return money + cache.bags, money + cache.bags + cache.bank, cache
end

---------------------------------------------------------------------------
-- The two numbers on the game's windows
---------------------------------------------------------------------------

local shown = {}

local function Fill(w)
    local bags, all = ns.Worth()
    w.text:SetText("|cff808080Sold:|r " .. ns.Money(bags) .. "  |cff808080+ bank:|r " .. ns.Money(all))
    w:SetWidth(math.max(1, w.text:GetStringWidth() or 200))
end

local function Tooltip(self)
    local bags, all, parts = ns.Worth()
    GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
    GameTooltip:SetText("What you would have")
    GameTooltip:AddLine("Your money plus what Bag Buddy would sell. Vendor prices in full, auction prices 20% less.",
        1, 1, 1, true)
    GameTooltip:AddDoubleLine("From your bags", ns.Money(parts.bags), 1, 0.82, 0, 1, 1, 1)
    GameTooltip:AddDoubleLine("From your bank", ns.Money(parts.bank), 1, 0.82, 0, 1, 1, 1)
    GameTooltip:AddDoubleLine("Selling your bags", ns.Money(bags), 1, 0.82, 0, 1, 1, 1)
    GameTooltip:AddDoubleLine("And your bank", ns.Money(all), 1, 0.82, 0, 1, 1, 1)
    GameTooltip:Show()
end

local function Widget(parent)
    local w = CreateFrame("Frame", nil, parent)
    w:SetSize(200, 16)
    w:EnableMouse(true)
    w.text = w:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    w.text:SetPoint("LEFT")
    if parent ~= _G.BankPanel and ns.ToggleBankView then
        local b = CreateFrame("Button", nil, w)
        b:SetSize(18, 18)
        b:SetPoint("LEFT", w.text, "RIGHT", 4, 0)
        b:SetNormalTexture("Interface\\Minimap\\Tracking\\Banker")
        b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
        b:SetScript("OnClick", ns.ToggleBankView)
        b:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText("Your bank")
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end
    w:SetScript("OnEnter", Tooltip)
    w:SetScript("OnLeave", function() GameTooltip:Hide() end)
    table.insert(shown, w)
    return w
end

local function OnBagWindow(frame)
    local combined = frame == _G.ContainerFrameCombinedBags
    if not combined and not (frame.GetBagID and frame:GetBagID() == 0) then
        if frame.bagBuddyWorth then frame.bagBuddyWorth:Hide() end
        return
    end
    local w = frame.bagBuddyWorth
    if not w then
        w = Widget(frame)
        frame.bagBuddyWorth = w
        if combined and frame.MoneyFrame then
            w:SetPoint("LEFT", frame, "LEFT", 12, 0)
            w:SetPoint("BOTTOM", frame.MoneyFrame, "BOTTOM", 0, 1)
        else
            -- the single backpack is too narrow for both: under it
            w:SetPoint("TOPRIGHT", frame, "BOTTOMRIGHT", -4, -2)
        end
    end
    w:Show()
    Fill(w)
end

local bankWidget
local function OnBankWindow()
    local panel = _G.BankPanel
    if not panel then return end
    if not bankWidget then
        bankWidget = Widget(panel)
        bankWidget:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", 10, 8)
    end
    Fill(bankWidget)
end

local function Refresh()
    for _, w in ipairs(shown) do
        if w:IsShown() then Fill(w) end
    end
end

ns.On("loaded", function()
    if not ns.Full() then return end
    local function Watch(frame)
        if frame and frame.HookScript then frame:HookScript("OnShow", OnBagWindow) end
    end
    Watch(_G.ContainerFrameCombinedBags)
    for i = 1, (NUM_CONTAINER_FRAMES or 13) do Watch(_G["ContainerFrame" .. i]) end
    ns.On("placesChanged", Refresh)
    local events = CreateFrame("Frame")
    events:RegisterEvent("BANKFRAME_OPENED")
    events:RegisterEvent("PLAYER_MONEY")
    events:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_MONEY" then Refresh() else C_Timer.After(0.3, OnBankWindow) end
    end)
end)
