--[[
Bag Buddy - at a vendor (owner, 0.1.230): the game's own "Sell All Junk" button sells what Bag Buddy
marked (ours in its place, same look; the game's stays, invisible and without the mouse), and
bottom left "You get: <money>", what that sells for now, for everything Bag Buddy marked
with a coin (grey junk, and what you would sell to a vendor). One item every 0.12 s, only what is still
in its slot; first it shows the list with what you get (db.confirmSell). With db.autoSell it sells
them by itself as soon as the vendor window opens.
]]

local ADDON, ns = ...

local BUYBACK_SLOTS = 12
local ROW_H = 32
local button, window, worthText

-- what in the carried bags goes to the vendor
local function ToSell()
    local list, worth = {}, 0
    for _, e in ipairs(ns.Evaluate(ns.CarriedBags())) do
        if e.sellTo == "vendor" and (e.f.price or 0) > 0 then
            local value = e.f.price * e.count
            table.insert(list, { bag = e.bag, slot = e.slot, itemID = e.itemID, value = value,
                link = e.link, icon = e.icon, count = e.count, name = e.f.name, quality = e.quality })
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
        worthText:Hide()
        if window then window:Hide() end
        return
    end
    local list, worth = ToSell()
    local can = #list > 0 and not ns.IsDeleting()
    button:SetEnabled(can)
    button.Icon:SetDesaturated(not can)
    worthText:SetText("|cff808080You get:|r " .. ns.Money(worth))
    -- (that corner holds a vendor's extra currencies when it asks for some)
    local currencies = _G.MerchantExtraCurrencyInset
    worthText:SetShown(not (currencies and currencies:IsShown()))
end

---------------------------------------------------------------------------
-- The list you agree to before anything is sold (selling is our rule, not the game's). The Bag
-- Buddy frame without tabs (docs/ui.md): toolbar = what you get, body = the items, footer = the
-- setting to skip this list, Cancel and Sell
---------------------------------------------------------------------------

local function Row()
    local row = ns.UI.Row(window.content, ROW_H)
    row.item = ns.UI.ItemIcon(row, 24)
    row.item:SetPoint("LEFT", 6, 0)
    row.item:EnableMouse(false)
    row.name = ns.UI.Text(row, "GameFontHighlight")
    row.name:SetPoint("LEFT", row.item, "RIGHT", 8, 0)
    row.name:SetWidth(window.listWidth - 130)
    row.value = ns.UI.Text(row, "GameFontHighlightSmall")
    row.value:SetPoint("RIGHT", -8, 0)
    row.value:SetJustifyH("RIGHT")
    ns.UI.Tooltip(row, function(tip, self)
        if self.link then tip:SetHyperlink(self.link) else tip:SetItemByID(self.itemID) end
    end)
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
    local f = ns.UI.Window("BagBuddySellWindow", "Bag Buddy - Sell these?", 380, 460)
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", _G.MerchantFrame, "TOPRIGHT", 16, 0)
    f:SetFrameStrata("DIALOG")
    ns.UI.Page(f)
    f.rows = ns.UI.Pool(Row)
    f.total = ns.UI.Text(f.toolbar, "GameFontHighlight")
    f.total:SetPoint("LEFT", 6, 0)

    f.ask = ns.UI.Checkbox(f.footer)
    f.ask:SetPoint("LEFT", -6, 0)
    f.ask:SetScale(0.85)
    f.status:ClearAllPoints()
    f.status:SetPoint("LEFT", f.ask, "RIGHT", 0, 0)
    f.status:SetFontObject("GameFontHighlightSmall")
    f.status:SetText("Always show this list")
    f.ask:SetScript("OnClick", function(self) ns.db.confirmSell = self:GetChecked() and true or false end)

    local sell = ns.UI.Button(f.footer, "Sell", 90, 22)
    sell:SetPoint("RIGHT", 0, 0)
    sell:SetScript("OnClick", function()
        f:Hide()
        ns.DeleteEntries(ToSell(), "sell")
        Tip()
    end)
    local cancel = ns.UI.Button(f.footer, CANCEL or "Cancel", 90, 22)
    cancel:SetPoint("RIGHT", sell, "LEFT", -6, 0)
    cancel:SetScript("OnClick", function() f:Hide() end)
    return f
end

local function ShowList(list, worth)
    if not window then
        local ok, result = pcall(CreateSellWindow)
        if not ok then
            window = nil
            ns.Print("could not build the window: " .. tostring(result))
            return
        end
    end
    local frames = {}
    for i, item in ipairs(list) do
        local row = window.rows:Get(i)
        row.link, row.itemID = item.link, item.itemID
        ns.UI.SetItem(row.item, item.icon, item.quality, item.count)
        row.name:SetText(item.link or item.name or "")
        row.value:SetText(ns.Money(item.value))
        table.insert(frames, row)
    end
    window.rows:HideFrom(#list + 1)
    ns.UI.Stack(window.content, frames)
    window.empty:Hide()
    window.total:SetText((#list == 1 and "1 item" or (#list .. " items")) .. ", you get " .. ns.Money(worth)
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
    -- the game's Sell All Junk button, with our sell (owner): ours in its place, the game's unseen
    local junk = _G.MerchantSellAllJunkButton
    button = CreateFrame("Button", "BagBuddySellButton", frame)
    button:SetSize(36, 36)
    if junk then
        button:SetAllPoints(junk)
        junk:SetAlpha(0)
        junk:EnableMouse(false)
    else
        button:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -148, 33)
    end
    local slot = button:CreateTexture(nil, "BACKGROUND")
    slot:SetTexture("Interface\\Buttons\\UI-EmptySlot")
    slot:SetSize(64, 64)
    slot:SetPoint("TOPLEFT", -13, 14)
    button.Icon = button:CreateTexture(nil, "BORDER")
    button.Icon:SetAllPoints()
    if not ns.SetAtlas(button.Icon, "SpellIcon-256x256-SellJunk") then
        button.Icon:SetTexture("Interface\\Icons\\INV_Misc_Coin_02")
    end
    button:SetPushedTexture("Interface\\Buttons\\UI-Quickslot-Depress")
    button:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")

    -- what it sells for, bottom left (like "After selling:" on the bags)
    worthText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    worthText:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 14, 12)
    button:SetScript("OnClick", Sell)
    button:SetScript("OnEnter", function(self)
        local list, worth = ToSell()
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(_G.SELL_ALL_JUNK_ITEMS or "Sell All Junk Items")
        GameTooltip:AddLine("What Bag Buddy marked with a coin: junk, and what you would sell anyway.", 1, 1, 1, true)
        if #list > 0 then
            -- what you get, the coins as on the game's Repair All tooltip (owner, 0.1.230)
            local ok = _G.SetTooltipMoney and pcall(_G.SetTooltipMoney, GameTooltip, worth, nil, "")
            if not ok then GameTooltip:AddLine(ns.Money(worth), 1, 1, 1) end
            GameTooltip:AddLine(#list == 1 and "1 item" or (#list .. " items"), 0.5, 0.5, 0.5)
        else
            GameTooltip:AddLine("Nothing to sell.", 0.5, 0.5, 0.5)
        end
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
