--[[
Bag Buddy - Bank Buddy (docs/vision.md, full mode): at the bank one window (owner, 0.1.245: one thing,
grown out of the bank). The game's bank frame is made wider; its own part stays on the left (slots,
bag slots, cost; the search box over its items, Bank.lua) and ours fills the rest: in the middle
your bags (the reagent bag under them) and your bag slots in one row with the bank's; on the right
the pockets, their kinds as side tabs down the window's right edge (ours from the top, the bank's
own page tabs under them after a gap), and under them, level with the bag slots, the loadout picker
and Pack Bags (owner, 0.1.259). The bottom bar lists every way to
sell; your money sits bottom right.
While it is open the game's own bag windows are out of sight (their parent is a hidden frame, as the
reagent bag's own window is; ReagentBag.lua), and they come back when the bank closes.

The bag slots are the game's item buttons (ContainerFrameItemButtonTemplate): bag from the parent's
ID, slot from their own, so using an item runs the game's code untainted. Never set button.bagID,
never open or close a bag from here.
]]

local ADDON, ns = ...

local SIZE, SPACING, COLUMNS = 37, 4, 10
local REAGENT_GAP = 14           -- the reagent bag's rows sit a little apart (as in the bags)
local PAD = 14                   -- the middle's side margins
local BAGS_W = PAD * 2 + COLUMNS * SIZE + (COLUMNS - 1) * SPACING
local POCKETS_W = 300
local EXTRA = BAGS_W + POCKETS_W
local TOP, BOTTOM = 58, 116      -- the bags' area: under the title, above the bag slots
local PACK_H = 76                -- the picker and Pack Bags, bottom right (owner, 0.1.259; 0.1.262: lower)
local BAR = 28                   -- the bottom bar (money)

local bank, frame, mid, area, box, packArea
local BankTabsBelow
local base, wide                  -- the bank's own width (as the game sets it), and ours
local holders, buttons, bagSlots, loadouts = {}, {}, {}, {}
local away                        -- a hidden parent for the game's bag windows while we show the bags
local moved = {}                  -- the game's frames we gave that parent, and the parent they had

---------------------------------------------------------------------------
-- Your bags in the middle
---------------------------------------------------------------------------

local function Holder(bag)
    local h = holders[bag]
    if h then return h end
    h = CreateFrame("Frame", nil, area)
    h:SetID(bag)
    h:SetAllPoints(area)
    holders[bag] = h
    buttons[bag] = {}
    return h
end

local function Button(bag, slot)
    local list = buttons[bag]
    local b = list and list[slot]
    if b then return b end
    local holder = Holder(bag)
    b = CreateFrame("ItemButton", "BagBuddyBankBuddyBag" .. bag .. "Slot" .. slot, holder, "ContainerFrameItemButtonTemplate")
    b:SetID(slot)
    if b.BattlepayItemTexture then b.BattlepayItemTexture:Hide() end
    if b.NewItemTexture then b.NewItemTexture:Hide() end
    if b.BagIndicator then b.BagIndicator:Hide() end
    local empty = b:CreateTexture(nil, "BACKGROUND")
    empty:SetAllPoints()
    if not ns.SetAtlas(empty, "bags-item-slot64") then empty:SetColorTexture(0, 0, 0, 0.4) end
    buttons[bag][slot] = b
    return b
end

local function Fill(b, bag, slot)
    local info = C_Container.GetContainerItemInfo(bag, slot)
    local icon = info and info.iconFileID
    if b.SetHasItem then b:SetHasItem(icon) end
    if SetItemButtonTexture then SetItemButtonTexture(b, icon) end
    if SetItemButtonQuality then SetItemButtonQuality(b, info and info.quality, info and info.hyperlink) end
    if SetItemButtonCount then SetItemButtonCount(b, info and info.stackCount or 0) end
    if SetItemButtonDesaturated then SetItemButtonDesaturated(b, info and info.isLocked) end
    if b.UpdateCooldown then b:UpdateCooldown(icon) end
    if b.SetMatchesSearch then b:SetMatchesSearch(not (info and info.isFiltered)) end
    if ns.RefreshOneButton then ns.RefreshOneButton(b) end
end

local function Reagent()
    return (Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag) or 5
end

-- the slots in reading order from the top left (as the bags start by default), the reagent bag's
-- on rows of their own under the others; everything shrinks a little when it would not fit
local function Layout()
    local row, col, y = 0, 0, 0
    local used = {}
    local reagent = Reagent()
    for _, bag in ipairs(ns.CarriedBags()) do
        if bag == reagent then
            if col > 0 then row, col = row + 1, 0 end
            y = y + REAGENT_GAP
        end
        local size = C_Container.GetContainerNumSlots(bag) or 0
        used[bag] = size
        for slot = 1, size do
            local b = Button(bag, slot)
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", area, "TOPLEFT", col * (SIZE + SPACING), -(row * (SIZE + SPACING) + y))
            b:Show()
            Fill(b, bag, slot)
            col = col + 1
            if col == COLUMNS then row, col = row + 1, 0 end
        end
    end
    for bag, list in pairs(buttons) do
        for slot = (used[bag] or 0) + 1, #list do list[slot]:Hide() end
    end
    local rows = row + (col > 0 and 1 or 0)
    local height = math.max(1, rows * (SIZE + SPACING) - SPACING + y)
    area:SetSize(COLUMNS * (SIZE + SPACING) - SPACING, height)
    local room = tonumber(box:GetHeight()) or 0
    if room <= 1 then room = height end
    area:SetScale(math.min(1, room / height))
end

-- only the items (a lock, a count, a search): no new layout
local function Update()
    for bag, list in pairs(buttons) do
        for slot, b in ipairs(list) do
            if b:IsShown() then Fill(b, bag, slot) end
        end
    end
end

---------------------------------------------------------------------------
-- your bag slots under them, in one row with the bank's (to see your bags, and to swap one)
---------------------------------------------------------------------------

local function InvSlot(bag)
    if C_Container and C_Container.ContainerIDToInventoryID then
        local ok, id = pcall(C_Container.ContainerIDToInventoryID, bag)
        if ok then return id end
    end
end

local function BagSlot(i, bag)
    local b = bagSlots[i]
    if not b then
        b = CreateFrame("Button", nil, mid)
        b:SetSize(SIZE, SIZE)
        b:SetScale(0.75)   -- (the game draws the bank's at three quarters size)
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
        b:SetHighlightTexture("Interface\\Buttons\\CheckButtonHilight", "ADD")
        b:RegisterForDrag("LeftButton")
        b:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            if not (self.inv and GameTooltip:SetInventoryItem("player", self.inv)) then
                GameTooltip:SetText(_G.EQUIP_CONTAINER or "Equip Container")
            end
            GameTooltip:Show()
            -- the game's blue light on that bag's slots
            for _, s in ipairs(buttons[self.bag] or {}) do
                if s.BagIndicator and s:IsShown() then s.BagIndicator:Show() end
            end
        end)
        b:SetScript("OnLeave", function(self)
            GameTooltip:Hide()
            for _, s in ipairs(buttons[self.bag] or {}) do
                if s.BagIndicator then s.BagIndicator:Hide() end
            end
        end)
        b:SetScript("OnDragStart", function(self)
            if self.inv and PickupBagFromSlot then PickupBagFromSlot(self.inv) end
        end)
        local function Put(self)
            if self.inv and CursorHasItem() and PutItemInBag then PutItemInBag(self.inv) end
        end
        b:SetScript("OnReceiveDrag", Put)
        b:SetScript("OnClick", Put)
        bagSlots[i] = b
    end
    b.bag = bag
    b.inv = InvSlot(bag)
    local icon = b.inv and GetInventoryItemTexture and GetInventoryItemTexture("player", b.inv)
    b.icon:SetTexture(icon)
    b.icon:SetShown(icon ~= nil)
    return b
end

local function LayoutBagSlots()
    local list = {}
    for bag = 1, (NUM_BAG_SLOTS or 4) do table.insert(list, bag) end
    table.insert(list, Reagent())
    -- (owner, 0.1.246: no label; in one row with the bank's bag slots, centred under your bags)
    local width = (#list - 1) * 40 + SIZE * 0.75
    local x = (BAGS_W - width) / 2
    for i, bag in ipairs(list) do
        local b = BagSlot(i, bag)
        b:ClearAllPoints()
        -- (offsets in the slot's own, three quarter, units)
        b:SetPoint("LEFT", mid, "BOTTOMLEFT", (x + (i - 1) * 40) / 0.75, 87 / 0.75)
        b:Show()
    end
end

---------------------------------------------------------------------------
-- The picker and Pack Bags (owner, 0.1.245: a nicer look; 0.1.259: bottom right, under the pockets,
-- level with the bag slots; 0.1.261: like the stance bar): the loadouts and the sell run as a row of
-- action buttons, one checked; the name of that one above the row; Pack Bags beside it
---------------------------------------------------------------------------

local SELL = { key = "sell", label = "Sell Run", icon = "Interface\\Icons\\INV_Misc_Coin_01" }
local STANCE, STANCE_GAP = 28, 4

local function Current()
    return ns.BankSelling and ns.BankSelling() and "sell" or ns.LoadoutMode()
end

local function Loadout(i, l)
    local b = CreateFrame("CheckButton", nil, packArea)
    b:SetSize(STANCE, STANCE)
    b:SetPoint("LEFT", packArea, "TOPLEFT", 14 + (i - 1) * (STANCE + STANCE_GAP), -48)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    b.icon:SetTexture(l.icon)
    b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    -- the stance bar's look: the quick slot frame, pushed, the checked light, the hover square
    b:SetNormalTexture("Interface\\Buttons\\UI-Quickslot2")
    local normal = b:GetNormalTexture()
    if normal then
        normal:ClearAllPoints()
        normal:SetPoint("CENTER")
        normal:SetSize(STANCE * 64 / 36, STANCE * 64 / 36)
    end
    b:SetPushedTexture("Interface\\Buttons\\UI-Quickslot-Depress")
    b:SetCheckedTexture("Interface\\Buttons\\CheckButtonHilight")
    local checked = b:GetCheckedTexture()
    if checked then checked:SetBlendMode("ADD") end
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    b:SetScript("OnClick", function()
        if l.key == "sell" then
            ns.SetBankSelling(true)
        else
            ns.SetBankSelling(false)
            ns.SetLoadoutMode(l.key)
        end
        ns.RefreshBankBuddyTop()   -- (one is always checked: a click on it again keeps it)
    end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(l.label)
        GameTooltip:AddLine(l.key == "sell" and "Pack Bags becomes a sell run: everything to sell comes out, what you keep goes in."
            or ("Pack Bags packs for " .. l.label .. "."), 1, 1, 1, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    function b:Paint(on) self:SetChecked(on) end
    b.key = l.key
    return b
end

function ns.RefreshBankBuddyTop()
    if not frame then return end
    local now = Current()
    for _, b in ipairs(loadouts) do b:Paint(b.key == now) end
    frame.mode:SetText((now == "sell" and SELL.label or ns.LoadoutLabel(now)) or "")
    frame.pack:SetText("Pack Bags")   -- (owner, 0.1.263: also for the sell run; the name above says which)
end

local function Picker()
    for i, l in ipairs(ns.LOADOUTS) do loadouts[i] = Loadout(i, l) end
    table.insert(loadouts, Loadout(#loadouts + 1, SELL))
    -- the one in use, by name, above the row (changes with a click)
    -- (owner, 0.1.262: larger, white)
    frame.mode = packArea:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    frame.mode:SetPoint("BOTTOMLEFT", loadouts[1], "TOPLEFT", 0, 6)
    frame.mode:SetJustifyH("LEFT")
    local ok, pack = pcall(CreateFrame, "Button", nil, packArea, "UIPanelGoldButtonTemplate")
    if not ok or not pack then pack = CreateFrame("Button", nil, packArea, "UIPanelButtonTemplate") end
    pack:SetSize(110, 30)
    pack:SetPoint("RIGHT", packArea, "TOPRIGHT", -12, -48)
    pack:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    pack:SetScript("OnClick", function(self, mouse) ns.PackClick(self, mouse) end)
    pack:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(self:GetText())
        GameTooltip:AddLine(ns.PackTooltip(), 1, 1, 1, true)
        GameTooltip:AddLine("Right-click: switch loadout and pack, or Sell Run.", 0.7, 0.7, 0.7, true)
        GameTooltip:Show()
    end)
    pack:SetScript("OnLeave", function() GameTooltip:Hide() end)
    frame.pack = pack
end

---------------------------------------------------------------------------
-- The bottom bar: every way to sell (owner, 0.1.245)
---------------------------------------------------------------------------

-- (owner, 0.1.246: told apart at a glance) each "only" with the picture the bag items carry for it:
-- the backpack, the banker, the vendor's coin, the auctioneer's gavel; where and how in two groups
local ONLY = {
    bags = { icon = "Interface\\Buttons\\Button-Backpack-Up", line = "Only what is in your bags." },
    bank = { icon = "Interface\\Minimap\\Tracking\\Banker", line = "Only what is in your bank (as you last saw it)." },
    vendor = { atlas = "bags-junkcoin", icon = "Interface\\MoneyFrame\\UI-GoldIcon", line = "Only what goes to a vendor (bags and bank)." },
    ah = { icon = "Interface\\Minimap\\Tracking\\Auctioneer", line = "Only what goes to auction (bags and bank). Auction prices counted 20% less." },
}

-- (owner, 0.1.251: the amounts ran into each other) the icon and the text lie on the bar, each
-- anchored after the one before; their sizes come from the text itself; a frame over them takes
-- the mouse for the tooltip
local function Part(bar, o)
    local part = {}
    local only = ONLY[o.key]
    if only then
        part.icon = bar.top:CreateTexture(nil, "ARTWORK")
        part.icon:SetSize(16, 16)
        if not (only.atlas and ns.SetAtlas(part.icon, only.atlas)) then part.icon:SetTexture(only.icon) end
    end
    part.text = bar.top:CreateFontString(nil, "OVERLAY", o.all and "GameFontHighlight" or "GameFontHighlightSmall")
    if part.icon then part.text:SetPoint("LEFT", part.icon, "RIGHT", 3, 0) end
    part.first = part.icon or part.text
    local hover = CreateFrame("Frame", nil, bar.top)
    hover:SetPoint("TOPLEFT", part.first, "TOPLEFT", -2, 3)
    hover:SetPoint("BOTTOMRIGHT", part.text, "BOTTOMRIGHT", 2, -3)
    hover:EnableMouse(true)
    hover:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(o.label)
        GameTooltip:AddLine(only and only.line
            or "Your money after selling everything Bag Buddy would sell, from your bags and your bank, each at a vendor or at auction as planned. Auction prices counted 20% less.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    hover:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return part
end

-- (owner, 0.1.254: like ones together, so the eye takes it in) a box around each group: the total,
-- where (bags, bank), how (vendor, auction); the game's thin gold box, as the money's at the bank
local GROUP_OF = { all = 1, bags = 2, bank = 2, vendor = 3, ah = 3 }
local BOX_PAD, BOX_GAP = 6, 10

local function Box(bar)
    local ok, box = pcall(CreateFrame, "Frame", nil, bar, "ThinGoldEdgeTemplate")
    if not ok or not box then
        box = CreateFrame("Frame", nil, bar)
        box.bg = box:CreateTexture(nil, "BACKGROUND")
        box.bg:SetAllPoints()
        box.bg:SetColorTexture(0, 0, 0, 0.35)
    end
    box:SetFrameLevel(bar:GetFrameLevel())
    return box
end

local function SellBar()
    local bar = CreateFrame("Frame", nil, frame)
    bar:SetHeight(18)
    bar:SetPoint("BOTTOMLEFT", bank, "BOTTOMLEFT", 16, 6)
    bar:SetPoint("BOTTOMRIGHT", bank, "BOTTOMRIGHT", -200, 6)
    bar.parts, bar.boxes = {}, {}
    -- (the boxes fill their inside: the text lies on a layer above them)
    bar.top = CreateFrame("Frame", nil, bar)
    bar.top:SetAllPoints()
    bar.top:SetFrameLevel(bar:GetFrameLevel() + 5)
    function bar:Update()
        local ok, options = pcall(ns.SellOptions)
        if not ok then return end
        local previous, group, first = nil, nil, nil
        local function Close(last)
            local box = self.boxes[group] or Box(self)
            self.boxes[group] = box
            box:ClearAllPoints()
            box:SetPoint("LEFT", first, "LEFT", -BOX_PAD, 0)
            box:SetPoint("RIGHT", last, "RIGHT", BOX_PAD, 0)
            box:SetHeight(20)
            box:Show()
        end
        for i, o in ipairs(options) do
            local f = self.parts[i]
            if not f then
                f = Part(self, o)
                self.parts[i] = f
            end
            f.text:SetText((o.all and "|cffffd100" .. o.label .. ":|r " or "") .. ns.Money(o.money))
            f.first:ClearAllPoints()
            local g = GROUP_OF[o.key] or 3
            local gap = 12
            if g ~= group then
                if group then Close(previous) end
                group, first = g, f.first
                gap = BOX_PAD * 2 + BOX_GAP
            end
            if previous then f.first:SetPoint("LEFT", previous, "RIGHT", gap, 0) else f.first:SetPoint("LEFT", BOX_PAD, 0) end
            previous = f.text
        end
        if group then Close(previous) end
    end
    return bar
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------

local function FreeText()
    local free, total = ns.FreeSlots()
    frame.free:SetText(string.format("|cffffd100Free:|r %d / %d", free, total))
end

-- what Pack Bags would move: worked out again, then the glows on both sides
local function Preview()
    if ns.UpdatePackPreview then ns.UpdatePackPreview() end
    if ns.RefreshMarks then ns.RefreshMarks() end
end

local function Refresh()
    if not (frame and frame:IsVisible()) then return end
    if ns.UpdatePackPreview then ns.UpdatePackPreview() end
    if ns.RefreshMarks then ns.RefreshMarks() end
    Layout()
    LayoutBagSlots()
    FreeText()
    frame.sell:Update()
    ns.RefreshBankBuddyTop()
end

ns.RefreshBankBuddy = function()
    if frame and frame:IsVisible() then Update() end
end

-- the bank grows by our part; the game sets its width again (switching between the bank and the
-- warband bank, a page tab), so this follows every resize (only the frame's width: the panel layout
-- keeps the game's)
-- (0.1.259: 0.1.251 read our own width back as the bank's after a page tab, and the bank's part
-- doubled) the width the game sets comes from its call; read from the frame only when it is not ours
local widening
local function Widen(given)
    if widening then return end
    local w = tonumber(given) or tonumber(bank:GetWidth()) or 0
    if not wide or math.abs(w - wide) > 1 then base = w end
    if not base or base <= 0 then return end
    wide = base + EXTRA
    widening = true
    bank:SetWidth(wide)
    widening = false
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", bank, "TOPLEFT", base, 0)
    frame:SetPoint("BOTTOMRIGHT", bank, "BOTTOMRIGHT", 0, 0)
    -- the bank's own pieces that sat in its middle or on its right edge: back over its own part
    for _, region in ipairs({ bank:GetRegions() }) do
        if region.GetAtlas and region:GetAtlas() == "bank-divider" then
            local scale = tonumber(region:GetScale()) or 1
            region:ClearAllPoints()
            region:SetPoint("BOTTOM", bank, "BOTTOMLEFT", base / 2 / scale, 220)
        end
    end
    if ns.PlaceBankSearch then ns.PlaceBankSearch(base) end
    local money = _G.BankPanel and _G.BankPanel.MoneyFrame
    if money then
        money:ClearAllPoints()
        money:SetPoint("BOTTOMRIGHT", bank, "BOTTOMRIGHT", -3, 3)
    end
end

-- the bank's own page tabs under the pockets' kinds, a gap between (owner, 0.1.247): the game hangs
-- its first one on the window's top right corner, the others on it
local TAB_GAP = 32   -- (owner, 0.1.249: ours start 16 higher, the bank's stay where they were)
BankTabsBelow = function()
    local pool = bank.bankPageTabPool
    local last = frame and frame.pockets and frame.pockets.lastTab
    if not (pool and pool.EnumerateActive and last) then return end
    for tab in pool:EnumerateActive() do
        local _, relative = tab:GetPoint(1)
        if relative == bank then
            tab:ClearAllPoints()
            tab:SetPoint("TOPLEFT", last, "BOTTOMLEFT", 0, -TAB_GAP)
        end
    end
end

-- the title: Bank Buddy (owner: not changeable); our logo in the portrait ring
local function Title()
    local text = bank.GetTitleText and bank:GetTitleText() or bank.TitleText or _G.BankFrameTitleText
    if not text then return end
    local game = text:GetText()
    if game == "Bank Buddy" or (game and game:find("^Bank Buddy %- ")) then return end
    text:SetText((not game or game == "" or game == _G.BANK) and "Bank Buddy" or ("Bank Buddy - " .. game))
end

local function Portrait()
    local tex = (bank.PortraitContainer and bank.PortraitContainer.portrait) or bank.portrait
        or (bank.GetPortrait and bank:GetPortrait())
    if tex and tex.SetTexture then
        tex:SetTexture(ns.UI.PORTRAIT)
        if tex.SetTexCoord then tex:SetTexCoord(0, 1, 0, 1) end
    end
end

-- the game's bag windows out of sight while the bags are here (and back afterwards)
local function HideGameBags(on)
    if on then
        if not away then
            away = CreateFrame("Frame")
            away:Hide()
        end
        local list = { _G.ContainerFrameCombinedBags }
        for i = 1, (NUM_CONTAINER_FRAMES or 13) do
            local f = _G["ContainerFrame" .. i]
            -- (the reagent bag's own window lives hidden already, ReagentBag.lua)
            if f and i ~= 6 then table.insert(list, f) end
        end
        for _, f in ipairs(list) do
            if f and f.SetParent and not moved[f] then
                moved[f] = f:GetParent() or UIParent
                f:SetParent(away)
            end
        end
    else
        for f, parent in pairs(moved) do f:SetParent(parent) end
        wipe(moved)
    end
end

-- an inset like the bank's own (its border and the shadows along its edges)
local function Inset(parent)
    local ok, inset = pcall(CreateFrame, "Frame", nil, parent, "NineSlicePanelTemplate")
    if not ok or not inset then return CreateFrame("Frame", nil, parent) end
    -- (0.1.260: the template fills its parent; the picker's inset kept that top and its icons sat at
    -- the top of the pockets) the caller anchors it
    inset:ClearAllPoints()
    if NineSliceUtil and NineSliceUtil.ApplyLayoutByName then
        pcall(NineSliceUtil.ApplyLayoutByName, inset, "InsetFrameTemplate")
    end
    local shadowOk, shadows = pcall(CreateFrame, "Frame", nil, inset, "BankPanelEdgeShadowTemplate")
    if shadowOk and shadows then
        shadows:ClearAllPoints()
        shadows:SetAllPoints()
    end
    return inset
end

local function Create()
    local f = CreateFrame("Frame", "BagBuddyBankBuddy", bank)
    frame = f
    f:SetFrameLevel(bank:GetFrameLevel() + 2)

    -- the middle: "Your bags", the slots, your bag slots
    mid = CreateFrame("Frame", nil, f)
    mid:SetPoint("TOPLEFT", 0, 0)
    mid:SetPoint("BOTTOMLEFT", 0, 0)
    mid:SetWidth(BAGS_W)
    local inset = Inset(mid)
    inset:SetPoint("TOPLEFT", 0, -21)
    inset:SetPoint("BOTTOMRIGHT", 0, BAR)
    inset:SetFrameLevel(mid:GetFrameLevel())
    local label = mid:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    label:SetPoint("TOPLEFT", PAD, -36)
    label:SetText("Your bags")
    -- the eye: show what Pack Bags would move (the setting, Settings > At the bank)
    local eye = CreateFrame("Button", nil, mid)
    eye:SetSize(20, 20)
    eye:SetPoint("LEFT", label, "RIGHT", 8, 0)
    eye.tex = eye:CreateTexture(nil, "ARTWORK")
    eye.tex:SetAllPoints()
    eye.tex:SetTexture("Interface\\Icons\\Spell_Holy_MindVision")
    eye.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    eye:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    function eye:Paint()
        local on = ns.db.showMoves
        self.tex:SetDesaturated(not on)
        self.tex:SetAlpha(on and 1 or 0.5)
    end
    eye:SetScript("OnClick", function(self)
        ns.db.showMoves = not ns.db.showMoves
        ns.Fire("settings")
        self:GetScript("OnEnter")(self)
    end)
    eye:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Show what Pack Bags moves")
        GameTooltip:AddLine(ns.db.showMoves and "On: a gold glow on what would go between your bags and the bank. Click: off."
            or "Off. Click: a gold glow on what would go between your bags and the bank.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    eye:SetScript("OnLeave", function() GameTooltip:Hide() end)
    eye:Paint()
    f.eye = eye
    f.free = mid:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.free:SetPoint("TOPRIGHT", mid, "TOPRIGHT", -PAD, -39)
    box = CreateFrame("Frame", nil, mid)
    box:SetPoint("TOPLEFT", PAD, -TOP)
    box:SetPoint("BOTTOMRIGHT", -PAD, BOTTOM)
    area = CreateFrame("Frame", nil, box)
    area:SetPoint("TOP", box, "TOP", 0, 0)
    local divider = mid:CreateTexture(nil, "ARTWORK")
    if ns.SetAtlas(divider, "bank-divider", true) then
        divider:SetScale(0.48)
        divider:SetPoint("BOTTOM", mid, "BOTTOM", 0, 220)
    end

    -- the right: the pockets, their kinds as side tabs on the window's edge
    local p = CreateFrame("Frame", nil, f)
    p:SetPoint("TOPRIGHT", 0, 0)
    p:SetPoint("BOTTOMRIGHT", 0, 0)
    p:SetWidth(POCKETS_W)
    p.width = POCKETS_W
    ns.UI.Page(p, {})
    p.toolbar:Hide()
    p.body:ClearAllPoints()
    p.body:SetPoint("TOPLEFT", 0, -21)
    p.body:SetPoint("BOTTOMRIGHT", -2, BAR + PACK_H + 40)
    p.footer:ClearAllPoints()
    p.footer:SetPoint("BOTTOMLEFT", 6, BAR + PACK_H + 9)   -- (0.1.265: off the box under it)
    p.footer:SetPoint("BOTTOMRIGHT", -8, BAR + PACK_H + 9)
    -- under them: the picker and Pack Bags, an inset of their own
    packArea = Inset(p)
    packArea:SetPoint("BOTTOMLEFT", 0, BAR)
    packArea:SetPoint("BOTTOMRIGHT", -2, BAR)
    packArea:SetHeight(PACK_H)
    Picker()
    ns.PocketPanel(p, true, bank)
    ns.HookPockets()
    f.pockets = p
    -- (the open kind's items get a border, PocketTab.lua; none once the bank closes)
    p:SetScript("OnHide", function() ns.SetPocketKind(nil) end)

    f.sell = SellBar()

    for _, event in ipairs({ "BAG_UPDATE_DELAYED", "ITEM_LOCK_CHANGED", "BAG_UPDATE_COOLDOWN",
        "INVENTORY_SEARCH_UPDATE", "BAG_CONTAINER_UPDATE", "PLAYERBANKSLOTS_CHANGED", "PLAYER_MONEY" }) do
        pcall(f.RegisterEvent, f, event)
    end
    f:SetScript("OnEvent", function(_, event)
        if event == "ITEM_LOCK_CHANGED" or event == "BAG_UPDATE_COOLDOWN" or event == "INVENTORY_SEARCH_UPDATE" then
            Update()
        elseif event == "PLAYER_MONEY" then
            f.sell:Update()
        else
            Refresh()
        end
    end)
    ns.On("placesChanged", function()
        if f:IsVisible() then
            Preview()
            Update()
            f.sell:Update()
        end
    end)
    ns.On("settings", function()
        if f:IsVisible() then
            Preview()
            Update()
            f.eye:Paint()
            p:RefreshPockets()
        end
    end)
    ns.On("rulesChanged", function()
        if f:IsVisible() then
            Preview()
            Update()
            ns.RefreshBankBuddyTop()
        end
    end)
    return f
end

function ns.OpenBankBuddy()
    bank = _G.BankFrame
    if not bank then return end
    if not frame then
        local ok, err = pcall(Create)
        if not ok then
            frame = nil
            ns.Print("could not build Bank Buddy: " .. tostring(err))
            return
        end
        if bank.SetTitle then hooksecurefunc(bank, "SetTitle", Title) end
        -- (owner, 0.1.251: a click on a bank page tab gave the bank its own width back) whatever sets
        -- its size, ours follows
        hooksecurefunc(bank, "SetWidth", function(_, w) Widen(w) end)
        hooksecurefunc(bank, "SetSize", function(_, w) Widen(w) end)
        if bank.RefreshPageTabs then hooksecurefunc(bank, "RefreshPageTabs", BankTabsBelow) end
        bank:HookScript("OnShow", function() Portrait() Title() end)
    end
    -- the game's sort button: Pack Bags is ours now (it stays in place, invisible and not clickable)
    local sort = _G.BankPanel and _G.BankPanel.AutoSortButton
    if sort then
        sort:SetAlpha(0)
        sort:EnableMouse(false)
    end
    Widen()
    BankTabsBelow()
    Portrait()
    Title()
    HideGameBags(true)
    frame:Show()
    Refresh()
    frame.pockets:RefreshPockets()
end

ns.On("loaded", function()
    if not ns.Full() then return end
    local events = CreateFrame("Frame")
    events:RegisterEvent("BANKFRAME_OPENED")
    events:RegisterEvent("BANKFRAME_CLOSED")
    events:SetScript("OnEvent", function(_, event)
        if event == "BANKFRAME_OPENED" then
            -- after the game has opened its bank (and its bags)
            C_Timer.After(0, ns.OpenBankBuddy)
        else
            HideGameBags(false)
        end
    end)
end)
