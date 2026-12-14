--[[
Bag Buddy - at a vendor: a "Sell" button next to the vendor's filter, for everything Bag Buddy marked
with a coin (grey junk, and what you would sell to a vendor). One item every 0.12 s, only what is still
in its slot; first it shows the list with what you get (db.confirmSell). With db.autoSell it sells
them by itself as soon as the vendor window opens.
]]

local ADDON, ns = ...

local BUYBACK_SLOTS = 12
local ROW_H = 24
local button, window

-- what in the carried bags goes to the vendor
local function ToSell()
    local list, worth = {}, 0
    for _, e in ipairs(ns.Evaluate(ns.CarriedBags())) do
        if e.sellTo == "vendor" and not ns.IsLocked(e.bag, e.slot) and (e.f.price or 0) > 0 then
            local value = e.f.price * e.count
            table.insert(list, { bag = e.bag, slot = e.slot, itemID = e.itemID, value = value,
                link = e.link, icon = e.icon, count = e.count, name = e.f.name })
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
    if not buying then
        if window then window:Hide() end
        return
    end
    local list = ToSell()
    button:SetText(#list > 0 and ("Sell (" .. #list .. ")") or "Sell")
    button:SetEnabled(#list > 0 and not ns.IsDeleting())
end

---------------------------------------------------------------------------
-- The list you agree to before anything is sold (selling is our rule, not the game's)
---------------------------------------------------------------------------

local function Row(i)
    local row = window.rows[i]
    if row then return row end
    row = CreateFrame("Frame", nil, window.content)
    row:SetSize(300, ROW_H)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    row:EnableMouse(true)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(20, 20)
    row.icon:SetPoint("LEFT", 2, 0)
    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
    row.name:SetWidth(170)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)
    row.value = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.value:SetPoint("RIGHT", -2, 0)
    row:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if self.link then GameTooltip:SetHyperlink(self.link) else GameTooltip:SetItemByID(self.itemID) end
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    window.rows[i] = row
    return row
end

-- the first three times you sell with the button: say that Bag Buddy can do it by itself
local TIPS = 3
local function Tip()
    if ns.db.autoSell or (ns.db.autoSellTips or 0) >= TIPS then return end
    ns.db.autoSellTips = (ns.db.autoSellTips or 0) + 1
    ns.Print("tip: I can sell these by myself as soon as you talk to a vendor."
        .. " Turn it on on the Settings tab (/bab options).")
end

local function CreateSellWindow()
    local ok, f = pcall(CreateFrame, "Frame", "BagBuddySellWindow", UIParent, "BasicFrameTemplateWithInset")
    if not ok then f = CreateFrame("Frame", "BagBuddySellWindow", UIParent) end
    f:SetSize(350, 420)
    f:SetPoint("LEFT", _G.MerchantFrame, "RIGHT", 10, 0)
    f:SetFrameStrata("DIALOG")
    f:EnableMouse(true)
    if f.TitleText then f.TitleText:SetText("Sell these?") end
    table.insert(UISpecialFrames, "BagBuddySellWindow")
    local scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 10, -30)
    scroll:SetPoint("BOTTOMRIGHT", -30, 92)
    f.content = CreateFrame("Frame", nil, scroll)
    f.content:SetSize(300, 1)
    scroll:SetScrollChild(f.content)
    f.rows = {}

    f.total = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.total:SetPoint("BOTTOMLEFT", 14, 70)

    f.ask = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
    f.ask:SetSize(24, 24)
    f.ask:SetPoint("BOTTOMLEFT", 10, 38)
    local label = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetPoint("LEFT", f.ask, "RIGHT", 2, 0)
    label:SetText("Show this list before selling")
    f.ask:SetScript("OnClick", function(self) ns.db.confirmSell = self:GetChecked() and true or false end)

    local sell = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    sell:SetSize(110, 22)
    sell:SetPoint("BOTTOMRIGHT", -12, 12)
    sell:SetText("Sell")
    sell:SetScript("OnClick", function()
        f:Hide()
        ns.DeleteEntries(ToSell(), "sell")
        Tip()
    end)
    local cancel = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    cancel:SetSize(110, 22)
    cancel:SetPoint("RIGHT", sell, "LEFT", -6, 0)
    cancel:SetText(CANCEL or "Cancel")
    cancel:SetScript("OnClick", function() f:Hide() end)
    return f
end

local function ShowList(list, worth)
    window = window or CreateSellWindow()
    for i, item in ipairs(list) do
        local row = Row(i)
        row.link, row.itemID = item.link, item.itemID
        row.icon:SetTexture(item.icon)
        row.name:SetText((item.link or item.name or "") .. (item.count > 1 and (" x" .. item.count) or ""))
        row.value:SetText(ns.Money(item.value))
        row:Show()
    end
    for i = #list + 1, #window.rows do window.rows[i]:Hide() end
    window.content:SetHeight(math.max(1, #list * ROW_H))
    window.total:SetText(#list .. " items, you get " .. ns.Money(worth)
        .. (#list > BUYBACK_SLOTS and "  |cffff8040(only 12 can be bought back)|r" or ""))
    window.ask:SetChecked(ns.db.confirmSell)
    window:Show()
end

local function Sell()
    local list, worth = ToSell()
    if #list == 0 then return end
    if ns.db.confirmSell then
        ShowList(list, worth)
    else
        ns.DeleteEntries(list, "sell")
        Tip()
    end
end

-- the vendor window just opened: sell without asking (the Settings tab turns this on)
local function AutoSell()
    if not (ns.db.autoSell and ns.MerchantOpen()) or ns.IsDeleting() then return end
    local list = ToSell()
    if #list > 0 then ns.DeleteEntries(list, "sell") end
end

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
    -- a moment later: the vendor's window and the bags are ready
    frame:HookScript("OnShow", function() C_Timer.After(0.3, AutoSell) end)
    frame:HookScript("OnHide", function() if window then window:Hide() end end)
end

ns.On("loaded", function()
    if not ns.Full() then return end
    Setup()
    ns.On("placesChanged", Update)
    ns.On("itemsChanged", Update)
end)
