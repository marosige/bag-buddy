--[[
Bag Buddy - Bank Buddy (docs/vision.md, full mode): at the bank one window (owner, 0.1.245: one thing,
grown out of the bank). The game's bank frame is made wider; its own part stays on the left (slots,
bag slots, cost; the search box over its items, Bank.lua) and ours fills the rest: in the middle
your bags (the reagent bag under them) and your bag slots in one row with the bank's; on the right
the pockets, their kinds as side tabs down the window's right edge (ours from the top, the bank's
own page tabs under them after a gap), and under them, level with the bag slots, the loadout picker
and Pack Bags (owner, 0.1.259). Bottom left the money after selling (as on the bags); your money
sits bottom right.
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
    local room = tonumber((box:GetHeight())) or 0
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
-- (owner, 0.1.276) what you send waits in the bank; this takes it out
local MAIL = { key = "mail", label = "Send Run", icon = "Interface\\Icons\\INV_Letter_15" }
local RUNS = { sell = SELL, mail = MAIL }
local STANCE, STANCE_GAP = 28, 4

local function Current()
    return ns.BankSelling and ns.BankSelling() or ns.LoadoutMode()
end

local function Loadout(i, l)
    local b = CreateFrame("CheckButton", nil, packArea)
    b:SetSize(STANCE, STANCE)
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
        if RUNS[l.key] then
            ns.SetBankSelling(l.key)
        else
            ns.SetBankSelling(false)
            ns.SetLoadoutMode(l.key)
        end
        ns.RefreshBankBuddyTop()   -- (one is always checked: a click on it again keeps it)
    end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(l.label)
        GameTooltip:AddLine((l.key == "sell" and "Pack Bags becomes a sell run: everything to sell comes out, what you keep goes in.")
            or (l.key == "mail" and "Pack Bags takes out what you send, for the mailbox.")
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
    frame.mode:SetText((RUNS[now] and RUNS[now].label or ns.LoadoutLabel(now)) or "")
    frame.pack:SetText("Pack Bags")   -- (owner, 0.1.263: also for the sell run; the name above says which)
    if frame.LayoutPack then frame.LayoutPack() end
end

-- (owner, 0.1.289: it always looked off) laid out from the box's own size: the same margin on every
-- side and between the buttons and Pack Bags; the name and the row as one block, centred top to
-- bottom; Pack Bags on the row, as tall as the buttons, filling the rest of the width
local MARGIN, NAME_GAP = 12, 5
local function LayoutPack()
    local w, h = tonumber((packArea:GetWidth())) or 0, tonumber((packArea:GetHeight())) or 0
    if w < 100 or h < 40 then return end
    -- (owner, 0.1.293: still high) the font's size, not the string's box (taller than the letters),
    -- and the name placed by its bottom line, a fixed gap over the row
    local _, size = frame.mode:GetFont()
    local nameH = math.floor((tonumber(size) or 16) + 0.5)
    local top = math.floor((h - (nameH + NAME_GAP + STANCE)) / 2 + 0.5)
    local rowY = -(top + nameH + NAME_GAP)
    frame.mode:ClearAllPoints()
    frame.mode:SetPoint("BOTTOMLEFT", packArea, "TOPLEFT", MARGIN + 1, rowY + NAME_GAP)
    local x = MARGIN
    for _, b in ipairs(loadouts) do
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", packArea, "TOPLEFT", x, rowY)
        x = x + STANCE + STANCE_GAP
    end
    x = x - STANCE_GAP + MARGIN
    frame.pack:ClearAllPoints()
    frame.pack:SetPoint("TOPLEFT", packArea, "TOPLEFT", x, rowY + 1)
    frame.pack:SetPoint("BOTTOMRIGHT", packArea, "TOPRIGHT", -MARGIN, rowY - STANCE - 1)
end

local function Picker()
    for i, l in ipairs(ns.LOADOUTS) do loadouts[i] = Loadout(i, l) end
    table.insert(loadouts, Loadout(#loadouts + 1, SELL))
    table.insert(loadouts, Loadout(#loadouts + 1, MAIL))
    -- the one in use, by name, above the row (changes with a click)
    -- (owner, 0.1.262: larger, white)
    frame.mode = packArea:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    frame.mode:SetJustifyH("LEFT")
    local ok, pack = pcall(CreateFrame, "Button", nil, packArea, "UIPanelGoldButtonTemplate")
    if not ok or not pack then pack = CreateFrame("Button", nil, packArea, "UIPanelButtonTemplate") end
    pack:SetSize(110, STANCE + 2)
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
    frame.LayoutPack = LayoutPack
    packArea:SetScript("OnSizeChanged", LayoutPack)
    LayoutPack()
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
    local w = tonumber(given) or tonumber((bank:GetWidth())) or 0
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
            local scale = tonumber((region:GetScale())) or 1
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
    label:SetText("Your bags")   -- (placed on the slots below, once they are there)
    -- the eye: show what Pack Bags would move (the setting, Settings > At the bank)
    local eye = CreateFrame("Button", nil, mid)
    eye:SetSize(20, 20)
    -- (owner, 0.1.293: it sat higher than the words) on the words' bottom line
    eye:SetPoint("BOTTOMLEFT", label, "BOTTOMRIGHT", 8, -2)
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
    -- (owner, 0.1.270: on the title's line, the same baseline)
    f.free:SetPoint("BOTTOMRIGHT", label, "BOTTOMLEFT", BAGS_W - 2 * PAD, 1)
    box = CreateFrame("Frame", nil, mid)
    box:SetPoint("TOPLEFT", PAD, -TOP)
    box:SetPoint("BOTTOMRIGHT", -PAD, BOTTOM)
    -- (owner, 0.1.293: crowded on the slots) a fixed gap above the slots, from the words' bottom
    label:SetPoint("BOTTOMLEFT", box, "TOPLEFT", 0, 8)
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
    p.body:SetPoint("BOTTOMRIGHT", -2, BAR + PACK_H + 4)   -- (0.1.291: no footer: New list is in the list)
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

    -- bottom left: the money after selling, as on the bags (owner, 0.1.266: no boxes, the rest in
    -- its tooltip)
    f.sell = ns.SellAllWidget(f)
    f.sell:SetPoint("BOTTOMLEFT", bank, "BOTTOMLEFT", 18, 9)
    f.sell:SetFrameLevel(f:GetFrameLevel() + 10)
    f.sell:Update()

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
