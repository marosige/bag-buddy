--[[
Bag Buddy - your bank, and your other characters' items, from anywhere: the menu under the combined bag's icon (BagButton.lua) or the bag menu
opens a copy of the game's bank window
(Blizzard_UIPanels_Game/Camelot/BankFrame.xml and the BankPanel it uses) with what the bank held when
you last saw it (or holds now, when it is open). Every item sits in its own slot as in the bank: eight
to a row, 88 to a page, the pages as side tabs (another character's bags, then the bank, then the
warband bank), the bags along the bottom, Bag Buddy's marks on your own items. Look only: no search,
no sort button, nothing can be moved.
]]

local ADDON, ns = ...

-- the game's bank window (Camelot): 480 wide, 460 high up to six rows, one row more = 47 higher
local WIDTH, HEIGHT, ROW_H, MIN_ROWS = 480, 460, 47, 6
local COLUMNS, PER_PAGE = 8, 88
local SIZE, STEP, LEFT, TOP = 37, 50, 47, 63
local PAGE_ICONS = {
    char = { "Interface\\Icons\\INV_SideTab_Bank_c60", "Interface\\Icons\\ACHIEVEMENT_GUILDPERK_MOBILEBANKING",
        "Interface\\Icons\\TRADE_ARCHAEOLOGY_CHESTOFTINYGLASSANIMALS", "Interface\\Icons\\Ability_Racial_PackHobgoblin" },
    warband = { "Interface\\Icons\\UI_Warbands" },
    bags = { "Interface\\Icons\\INV_Misc_Bag_08" },
}
local window
-- whose items (a character key, nil = you), which place, which page
local view = { which = "char", page = 1 }
local Fill

local function HideTooltip() GameTooltip:Hide() end

-- one slot of the bank: the bank's empty slot, or the item with the bank's slot frame around it
local function Slot(i)
    local b = window.slots[i]
    if b then return b end
    b = ns.UI.ItemIcon(window.items, SIZE)
    b:SetPoint("TOPLEFT", window, "TOPLEFT", LEFT + ((i - 1) % COLUMNS) * STEP,
        -(TOP + math.floor((i - 1) / COLUMNS) * ROW_H))
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    if ns.SetAtlas(b.bg, "bags-item-bankslot64") or ns.SetAtlas(b.bg, "bags-item-slot64") then
        b.bg:SetAllPoints()
    else
        b.bg:SetTexture("Interface\\Buttons\\UI-EmptySlot-Disabled")
        b.bg:SetPoint("CENTER")
        b.bg:SetSize(SIZE * 1.6, SIZE * 1.6)
    end
    b.frame = b:CreateTexture(nil, "ARTWORK", nil, 1)
    b.frame:SetAllPoints()
    b.count:SetFontObject("NumberFontNormal")
    b:SetScript("OnEnter", function(self)
        if not self.itemID then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if self.link then GameTooltip:SetHyperlink(self.link) else GameTooltip:SetItemByID(self.itemID) end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", HideTooltip)
    window.slots[i] = b
    return b
end

-- one of the bank's bag slots along the bottom (the game draws them at three quarters size)
local function BagSlot(i)
    local b = window.bags[i]
    if b then return b end
    b = CreateFrame("Button", nil, window.items)
    b:SetSize(SIZE, SIZE)
    b:SetScale(0.75)
    if i == 1 then
        b:SetPoint("LEFT", window, "BOTTOMLEFT", 200, 115)
    else
        b:SetPoint("TOPLEFT", window.bags[i - 1], "TOPLEFT", STEP, 0)
    end
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints()
    if not ns.SetAtlas(b.bg, "bank-frame-bag-slot-bg") then
        b.bg:SetTexture("Interface\\Paperdoll\\UI-PaperDoll-Slot-Bag")
    end
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    b.frame = b:CreateTexture(nil, "ARTWORK", nil, 1)
    b.frame:SetAllPoints()
    ns.SetAtlas(b.frame, "bank-frame-bag-slotframe")
    b.lock = b:CreateTexture(nil, "ARTWORK", nil, 2)
    b.lock:SetAllPoints()
    if not ns.SetAtlas(b.lock, "bankslot-icon-lock") then b.lock:SetColorTexture(0, 0, 0, 0.6) end
    b:SetHighlightTexture("Interface\\Buttons\\CheckButtonHilight", "ADD")
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if self.link then
            GameTooltip:SetHyperlink(self.link)
        elseif self.carried then
            GameTooltip:SetText(_G.EMPTY or "Empty")
        else
            GameTooltip:SetText(self.bought and (_G.BANK_BAG or "Bank Bag")
                or (_G.BANK_BAG_PURCHASE or "Purchasable Bank Slot"))
        end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", HideTooltip)
    window.bags[i] = b
    return b
end

-- a page of the bank as a side tab, like the bank's own
local function PageTab(i)
    local tab = window.tabs[i]
    if tab then return tab end
    local ok
    ok, tab = pcall(CreateFrame, "Frame", nil, window, "LargeSideTabButtonTemplate")
    if ok and tab and tab.Icon and tab.SetCustomOnMouseUpHandler then
        tab:SetCustomOnMouseUpHandler(function(self, button, upInside)
            if button == "LeftButton" and upInside ~= false then
                view.which, view.page = self.which, self.page
                Fill()
            end
        end)
    else
        -- (a client without the game's side tab: a plain icon button)
        tab = CreateFrame("Button", nil, window)
        tab:SetSize(34, 34)
        tab.Icon = tab:CreateTexture(nil, "ARTWORK")
        tab.Icon:SetAllPoints()
        tab:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
        tab:SetScript("OnClick", function(self)
            view.which, view.page = self.which, self.page
            Fill()
        end)
        tab:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(self.tooltipText)
            GameTooltip:Show()
        end)
        tab:SetScript("OnLeave", HideTooltip)
    end
    if i == 1 then
        tab:SetPoint("TOPLEFT", window, "TOPRIGHT", 0, -60)
    else
        tab:SetPoint("TOPLEFT", window.tabs[i - 1], "BOTTOMLEFT", 0, -2)
    end
    window.tabs[i] = tab
    return tab
end

-- Bag Buddy's verdict on every remembered bank item, by "bag:slot" (decided with the bags)
local function Verdicts()
    local by = {}
    local remembered = ns.RememberedBank()
    if not remembered then return by end
    local mine = {}
    for _, e in ipairs(remembered) do mine[e] = true end
    for _, e in ipairs(ns.Evaluate(ns.CarriedBags(), nil, remembered)) do
        if mine[e] then by[e.bag .. ":" .. e.slot] = e end
    end
    return by
end

-- money as the game draws it: its coin frame, or our text where the client lacks it
local function Money(parent, name)
    local ok, m = pcall(CreateFrame, "Frame", name, parent, "SmallMoneyFrameTemplate")
    if ok and m and MoneyFrame_Update and MoneyFrame_SetType then
        MoneyFrame_SetType(m, "STATIC")
        function m:Set(copper) MoneyFrame_Update(self, copper) end
        return m
    end
    m = CreateFrame("Frame", nil, parent)
    m:SetSize(120, 16)
    m.text = m:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    m.text:SetPoint("RIGHT")
    function m:Set(copper) self.text:SetText(ns.Money(copper)) end
    return m
end

local function Pages(layout)
    local slots = 0
    for _, tab in ipairs(layout and layout.tabs or {}) do slots = slots + (tab.size or 0) end
    return math.max(1, math.ceil(slots / PER_PAGE))
end

-- the side tabs: another character's bags, the bank, then the warband bank (when ever seen)
local function PageList(key, other)
    local list = {}
    for _, which in ipairs({ "bags", "char", "warband" }) do
        local l = ns.BankLayout(which, key)
        if (l and (which ~= "bags" or other)) or which == "char" then
            for page = 1, Pages(l) do table.insert(list, { which = which, page = page }) end
        end
    end
    return list
end

local TITLES = {
    bags = function() return "Bags" end,
    char = function() return _G.BANK or "Bank" end,
    warband = function() return _G.ACCOUNT_BANK_PANEL_TITLE or "Warband Bank" end,
}

function Fill()
    ns.RememberBank()
    local me = ns.CharKey()
    local key = view.key or me
    local other = key ~= me
    local who = other and (ns.db.chars and ns.db.chars[key] and ns.db.chars[key].name or key:match("^(.-)%-") or key)
    local layout = ns.BankLayout(view.which, key)
    local list = PageList(key, other)
    if not layout or (view.which == "bags" and not other) then
        view.which, view.page = list[1].which, 1
        layout = ns.BankLayout(view.which, key)
    end
    local carried = view.which == "bags"

    -- the slots in the bank's order: bag after bag, slot after slot
    local slots = {}
    for _, tab in ipairs(layout and layout.tabs or {}) do
        for slot = 1, (tab.size or 0) do table.insert(slots, { bag = tab.bag, slot = slot }) end
    end
    view.page = math.min(math.max(1, view.page), Pages(layout))
    local first = (view.page - 1) * PER_PAGE
    local shown = math.max(0, math.min(PER_PAGE, #slots - first))
    -- (Bag Buddy's marks: only on your own items, decided for you)
    local verdicts = other and {} or Verdicts()
    for i = 1, shown do
        local s = slots[first + i]
        local e = layout.items[s.bag] and layout.items[s.bag][s.slot]
        local b = Slot(i)
        b.itemID, b.link = e and e.itemID, e and e.link
        ns.UI.SetItem(b, e and e.icon, e and e.quality, e and e.count)
        ns.SetAtlas(b.frame, e and "bank-frame-bag-slotframe" or "bank-frame-item-slotframe")
        local verdict = e and verdicts[s.bag .. ":" .. s.slot] or nil
        b.bagBuddyVerdict = verdict   -- (the tooltip's "Bag Buddy:" line)
        ns.ShowMarks(b, ns.Full() and (ns.db.showCoin or ns.pocketView) and verdict or nil, true, carried)
        b:Show()
    end
    for i = shown + 1, #window.slots do window.slots[i]:Hide() end
    local rows = math.ceil(shown / COLUMNS)
    window:SetHeight(HEIGHT + math.max(0, rows - MIN_ROWS) * ROW_H)

    -- the bags: the first is the bank (or the backpack) itself, the rest are bag slots
    local tabs = layout and layout.tabs or {}
    local bagSlots = math.max(0, (layout and layout.max or #tabs) - 1)
    for i = 1, bagSlots do
        local tab = tabs[i + 1]
        local b = BagSlot(i)
        b.carried = carried
        b.bought, b.link = tab ~= nil, tab and tab.link
        b.icon:SetTexture(tab and tab.icon)
        b.lock:SetShown(tab == nil and not carried)
        b:Show()
    end
    for i = bagSlots + 1, #window.bags do window.bags[i]:Hide() end
    window.bagText:SetShown(bagSlots > 0)

    for i, p in ipairs(list) do
        local tab = PageTab(i)
        tab.which, tab.page = p.which, p.page
        local icons = PAGE_ICONS[p.which]
        tab.Icon:SetTexture(icons[p.page] or icons[1])
        if p.which == "warband" then
            tab.tooltipText = string.format(_G.ACCOUNT_BANK_PAGE_NUMBER or "Warband Bank Page %d", p.page)
        elseif p.which == "bags" then
            tab.tooltipText = p.page > 1 and ("Bags " .. p.page) or "Bags"
        else
            tab.tooltipText = string.format(_G.PAGE_NUMBER or "Page %d", p.page)
        end
        if tab.SetChecked then tab:SetChecked(p.which == view.which and p.page == view.page) end
        tab:Show()
    end
    for i = #list + 1, #window.tabs do window.tabs[i]:Hide() end

    -- the title: whose (as in the menu it was opened from; the warband bank is everyone's), what,
    -- and that it is a memory
    local title = TITLES[view.which]()
    if view.which ~= "warband" then
        local c = other and ns.db.chars and ns.db.chars[key]
        local _, class = UnitClass("player")
        if other then class = c and c.class end
        local name = other and who or ns.FullName()
        title = (ns.CharText and ns.CharText({ name = name, class = class }) or name) .. " - " .. title
    end
    if layout and (other or not ns.BankOpen()) then title = title .. " - As you last saw it" end
    if window.SetTitle then window:SetTitle(title) elseif window.TitleText then window.TitleText:SetText(title) end
    window.empty:SetText(other and ("Visit the bank with " .. who .. " once to see it here.")
        or "Visit your bank once to see it here.")
    window.empty:SetShown(layout == nil)
    -- the bottom: what selling would leave you (left), the money (right), of the one you look at
    local money = ns.Purse and ns.Purse(key)
    window.money:SetShown(money ~= nil)
    window.moneyBorder:SetShown(money ~= nil)
    if money then window.money:Set(money) end
    -- what the next bank bag costs (red when too dear); nothing to buy it with here
    local cost = view.which ~= "bags" and layout and layout.cost
    window.costText:SetShown(cost and true or false)
    window.cost:SetShown(cost and true or false)
    if cost then
        window.cost:Set(cost)
        if SetMoneyFrameColorByFrame and window.cost.GetName and window.cost:GetName() then
            SetMoneyFrameColorByFrame(window.cost, money and money < cost and "red" or "white")
        end
    end
    if window.worth then
        window.worth.key = key
        window.worth:SetShown(ns.Full())
        if ns.Full() then window.worth:Update() end
    end
end

local function Create()
    local f = ns.UI.Window("BagBuddyBankView", _G.BANK or "Bank", WIDTH, HEIGHT)
    f:SetPoint("CENTER", -200, 0)

    -- the bank's own look: its tiled background, an inset border, the shadows along its edges
    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetPoint("TOPLEFT", 0, -20)
    bg:SetPoint("BOTTOMRIGHT", 0, 30)
    if ns.SetAtlas(bg, "bank-frame-background") then
        bg:SetHorizTile(true)
        bg:SetVertTile(true)
    else
        bg:Hide()
    end
    local ok, inset = pcall(CreateFrame, "Frame", nil, f, "NineSlicePanelTemplate")
    if ok and inset then
        inset:SetPoint("TOPLEFT", 0, -20)
        inset:SetPoint("BOTTOMRIGHT", 0, 30)
        inset:SetFrameLevel(f:GetFrameLevel())
        if NineSliceUtil and NineSliceUtil.ApplyLayoutByName then
            pcall(NineSliceUtil.ApplyLayoutByName, inset, "InsetFrameTemplate")
        end
        local shadowOk, shadows = pcall(CreateFrame, "Frame", nil, f, "BankPanelEdgeShadowTemplate")
        if shadowOk and shadows then
            shadows:ClearAllPoints()
            shadows:SetPoint("TOPLEFT")
            shadows:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT")
        end
    end

    -- the items above all of that
    f.items = CreateFrame("Frame", nil, f)
    f.items:SetAllPoints()
    f.items:SetFrameLevel(f:GetFrameLevel() + 3)
    f.slots, f.bags, f.tabs = {}, {}, {}

    -- the bottom: "Bag Slots:", the bags, the divider above them
    f.bagText = f.items:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    f.bagText:SetSize(120, 40)
    f.bagText:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 15, 67)
    f.bagText:SetJustifyH("RIGHT")
    f.bagText:SetText(_G.BAGSLOTTEXT_COLON or "Bag Slots:")
    local divider = f.items:CreateTexture(nil, "ARTWORK")
    if ns.SetAtlas(divider, "bank-divider", true) then
        divider:SetScale(0.48)
        divider:SetPoint("BOTTOM", f, "BOTTOM", 0, 220)
    end

    if ns.SellAllWidget then
        f.worth = ns.SellAllWidget(f.items)
        f.worth:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 14, 8)
    end
    local ok2, border = pcall(CreateFrame, "Frame", nil, f.items, "ThinGoldEdgeTemplate")
    if not ok2 then border = CreateFrame("Frame", nil, f.items) end
    border:SetSize(178, 19)
    border:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -6, 7)
    f.moneyBorder = border
    f.money = Money(f.items, "BagBuddyViewMoney")
    f.money:SetPoint("RIGHT", border, "RIGHT")
    f.money:SetFrameLevel(f.items:GetFrameLevel() + 5)
    f.costText = f.items:CreateFontString(nil, "ARTWORK", "GameFontNormalMed3")
    f.costText:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 101, 45)
    f.costText:SetText(_G.COSTS_LABEL or "Cost:")
    f.cost = Money(f.items, "BagBuddyViewCost")
    f.cost:SetPoint("LEFT", f.costText, "RIGHT", 8, 0)
    f.empty = f.items:CreateFontString(nil, "ARTWORK", "GameFontDisable")
    f.empty:SetPoint("CENTER", f, "CENTER", 0, 20)
    f.empty:SetText("Visit your bank once to see it here.")
    f:Hide()
    return f
end

local function Open()
    if not window then
        local ok, result = pcall(Create)
        if not ok then
            ns.Print("could not build the window: " .. tostring(result))
            return false
        end
        window = result
    end
    window:Show()
    local ok, err = pcall(Fill)
    if not ok then ns.Print("could not fill the window: " .. tostring(err)) end
    return true
end

-- a character's items (key: nil = yours) at a place ("bags", "char" = the bank, "warband")
function ns.ShowItems(key, which)
    view.key = key ~= ns.CharKey() and key or nil
    view.which = which or (view.key and "bags" or "char")
    view.page = 1
    Open()
end

-- your bank: open, or closed again
function ns.ToggleBankView()
    if window and window:IsShown() and not view.key then
        window:Hide()
        return
    end
    ns.ShowItems(nil, "char")
end

ns.On("placesChanged", function()
    if window and window:IsShown() then Fill() end
end)
