--[[
Bag Buddy - Bank Buddy (docs/vision.md, full mode): at the bank one big window. Left the game's own
bank (its slots, tabs and bag slots, with Bag Buddy's Pack for / Pack Bags row, Bank.lua), in the
middle your bags (the reagent bag under them) with your bag slots below, on the right the pockets.
The middle and the right are a panel of ours glued to the bank's right edge, drawn as one window
with it (the bank's right border and ours left one are hidden), so it opens, closes and moves with
the bank. While it is open the game's own bag windows are out of sight (their parent is a hidden
frame, as the reagent bag's own window is; ReagentBag.lua), and they come back when the bank closes.

The bag slots are the game's item buttons (ContainerFrameItemButtonTemplate): bag from the parent's
ID, slot from their own, so using an item runs the game's code untainted. Never set button.bagID,
never open or close a bag from here.
]]

local ADDON, ns = ...

local SIZE, SPACING, COLUMNS = 37, 4, 10
local REAGENT_GAP = 14           -- the reagent bag's rows sit a little apart (as in the bags)
local PAD = 14                   -- the bags' side margins
local BAGS_W = PAD * 2 + COLUMNS * SIZE + (COLUMNS - 1) * SPACING
local POCKETS_W = 300
local TOP, BOTTOM = 66, 64       -- the bags' area: under the title row, above the bag slots

local frame, area, box
local holders, buttons, bagSlots = {}, {}, {}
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
        if bag == reagent and col > 0 then
            row, col = row + 1, 0
        end
        if bag == reagent then y = y + REAGENT_GAP end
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
-- Your bag slots under them (to see your bags, and to swap one: drag a bag on it)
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
        b = CreateFrame("Button", nil, frame)
        b:SetSize(30, 30)
        b.bg = b:CreateTexture(nil, "BACKGROUND")
        b.bg:SetAllPoints()
        if not ns.SetAtlas(b.bg, "bags-item-slot64") then b.bg:SetColorTexture(0, 0, 0, 0.4) end
        b.icon = b:CreateTexture(nil, "ARTWORK")
        b.icon:SetAllPoints()
        b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
        b:RegisterForDrag("LeftButton")
        b:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            if not (self.inv and GameTooltip:SetInventoryItem("player", self.inv)) then
                GameTooltip:SetText(self.bag == 0 and (_G.BACKPACK_TOOLTIP or "Backpack") or (_G.EQUIP_CONTAINER or "Equip Container"))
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
    b.inv = bag ~= 0 and InvSlot(bag) or nil
    local icon = bag == 0 and "Interface\\Buttons\\Button-Backpack-Up"
        or (b.inv and GetInventoryItemTexture and GetInventoryItemTexture("player", b.inv))
    b.icon:SetTexture(icon)
    b.icon:SetShown(icon ~= nil)
    return b
end

local function LayoutBagSlots()
    local list = { 0 }
    for bag = 1, (NUM_BAG_SLOTS or 4) do table.insert(list, bag) end
    table.insert(list, Reagent())
    local width = #list * 30 + (#list - 1) * 6
    for i, bag in ipairs(list) do
        local b = BagSlot(i, bag)
        b:ClearAllPoints()
        b:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", (BAGS_W - width) / 2 + (i - 1) * 36, 22)
        b:Show()
    end
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------

local function FreeText()
    local free, total = ns.FreeSlots()
    frame.free:SetText(string.format("|cffffd100Free:|r %d / %d", free, total))
end

local function Refresh()
    if not (frame and frame:IsVisible()) then return end
    Layout()
    LayoutBagSlots()
    FreeText()
end
ns.RefreshBankBuddy = function()
    if frame and frame:IsVisible() then Update() end
end

-- one window with the bank: its right border and ours left one away, the bank's close button on ours
local function Join(bank)
    local slice = bank.NineSlice
    if slice then
        for _, key in ipairs({ "TopRightCorner", "RightEdge", "BottomRightCorner" }) do
            if slice[key] then slice[key]:SetAlpha(0) end
        end
    end
    local mine = frame.NineSlice or frame
    for _, key in ipairs({ "TopLeftCorner", "LeftEdge", "BottomLeftCorner" }) do
        if mine[key] then mine[key]:SetAlpha(0) end
    end
    -- (owner, 0.1.244: the corners left holes in the top and bottom bar) our edges start where the
    -- bank's end, over the room of the hidden corners
    if slice and slice.TopEdge and mine.TopEdge then
        mine.TopEdge:ClearAllPoints()
        mine.TopEdge:SetPoint("TOPLEFT", slice.TopEdge, "TOPRIGHT", 0, 0)
        mine.TopEdge:SetPoint("BOTTOMRIGHT", mine.TopRightCorner or frame, mine.TopRightCorner and "BOTTOMLEFT" or "TOPRIGHT", 0, 0)
    end
    if slice and slice.BottomEdge and mine.BottomEdge then
        mine.BottomEdge:ClearAllPoints()
        mine.BottomEdge:SetPoint("BOTTOMLEFT", slice.BottomEdge, "BOTTOMRIGHT", 0, 0)
        mine.BottomEdge:SetPoint("TOPRIGHT", mine.BottomRightCorner or frame, mine.BottomRightCorner and "TOPLEFT" or "BOTTOMRIGHT", 0, 0)
    end
    local close = bank.CloseButton or _G.BankFrameCloseButton
    if close then
        close:ClearAllPoints()
        close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 1, 0)
    end
end

-- the title: Bank Buddy (owner: not changeable); our logo in the portrait ring
local function Title(bank)
    local text = bank.GetTitleText and bank:GetTitleText() or bank.TitleText or _G.BankFrameTitleText
    if not text then return end
    local game = text:GetText()
    if game == "Bank Buddy" or (game and game:find("^Bank Buddy %- ")) then return end
    text:SetText((not game or game == "" or game == _G.BANK) and "Bank Buddy" or ("Bank Buddy - " .. game))
end

local function Portrait(bank)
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

local function Create(bank)
    local ok, f = pcall(CreateFrame, "Frame", "BagBuddyBankBuddy", bank, "PortraitFrameTemplate")
    if not ok or not f then f = CreateFrame("Frame", "BagBuddyBankBuddy", bank) end
    frame = f
    if f.PortraitContainer then f.PortraitContainer:Hide() end
    if f.CloseButton then f.CloseButton:Hide() end
    if f.TitleContainer then f.TitleContainer:Hide() end
    f:SetPoint("TOPLEFT", bank, "TOPRIGHT", 0, 0)
    f:SetPoint("BOTTOMLEFT", bank, "BOTTOMRIGHT", 0, 0)
    f:SetWidth(BAGS_W + POCKETS_W)
    f:EnableMouse(true)

    -- the bank's own background, so the three parts read as one
    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetPoint("TOPLEFT", 0, -20)
    bg:SetPoint("BOTTOMRIGHT", 0, 4)
    if ns.SetAtlas(bg, "bank-frame-background") then
        bg:SetHorizTile(true)
        bg:SetVertTile(true)
    else
        bg:SetColorTexture(0.05, 0.05, 0.05, 0.9)
    end
    -- a line between the bank and your bags, and between your bags and the pockets
    for _, x in ipairs({ 1, BAGS_W }) do
        local line = f:CreateTexture(nil, "ARTWORK")
        line:SetWidth(2)
        line:SetPoint("TOP", f, "TOPLEFT", x, -22)
        line:SetPoint("BOTTOM", f, "BOTTOMLEFT", x, 6)
        line:SetColorTexture(0, 0, 0, 0.6)
    end

    -- the middle: "Your bags", free slots, the slots, your bag slots
    f.label = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    f.label:SetPoint("TOPLEFT", PAD, -36)
    f.label:SetText("Your bags")
    f.free = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.free:SetPoint("TOPRIGHT", f, "TOPLEFT", BAGS_W - PAD, -40)
    box = CreateFrame("Frame", nil, f)
    box:SetPoint("TOPLEFT", PAD, -TOP)
    box:SetPoint("BOTTOMRIGHT", f, "BOTTOMLEFT", BAGS_W - PAD, BOTTOM)
    area = CreateFrame("Frame", nil, box)
    area:SetPoint("TOP", box, "TOP", 0, 0)
    local divider = f:CreateTexture(nil, "ARTWORK")
    divider:SetHeight(2)
    divider:SetPoint("BOTTOMLEFT", PAD, BOTTOM - 8)
    divider:SetPoint("BOTTOMRIGHT", f, "BOTTOMLEFT", BAGS_W - PAD, BOTTOM - 8)
    divider:SetColorTexture(0.6, 0.5, 0.3, 0.4)

    -- the right: the pockets, as on the Pockets tab
    local p = CreateFrame("Frame", nil, f)
    p:SetPoint("TOPRIGHT", 0, 0)
    p:SetPoint("BOTTOMRIGHT", 0, 0)
    p:SetWidth(POCKETS_W)
    p.width = POCKETS_W
    ns.UI.Page(p, {})
    p.toolbar:ClearAllPoints()
    p.toolbar:SetPoint("TOPLEFT", 10, -27)
    p.toolbar:SetPoint("TOPRIGHT", -14, -27)
    p.body:ClearAllPoints()
    p.body:SetPoint("TOPLEFT", 4, -62)
    p.body:SetPoint("BOTTOMRIGHT", -6, 40)
    p.footer:ClearAllPoints()
    p.footer:SetPoint("BOTTOMLEFT", 6, 9)
    p.footer:SetPoint("BOTTOMRIGHT", -10, 9)
    ns.PocketPanel(p, true)
    ns.HookPockets()
    f.pockets = p
    -- with the mouse over the pockets, the bags and the bank show the pockets' colours
    local elapsed = 0
    p:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed < 0.2 then return end
        elapsed = 0
        local tab = _G.BagBuddyPocketsWindow
        ns.SetPocketView((p.body:IsMouseOver() and not GetCursorInfo()) or (tab and tab:IsShown()))
    end)
    p:SetScript("OnHide", function()
        local tab = _G.BagBuddyPocketsWindow
        ns.SetPocketView(tab and tab:IsShown())
    end)

    for _, event in ipairs({ "BAG_UPDATE_DELAYED", "ITEM_LOCK_CHANGED", "BAG_UPDATE_COOLDOWN",
        "INVENTORY_SEARCH_UPDATE", "BAG_CONTAINER_UPDATE", "PLAYERBANKSLOTS_CHANGED" }) do
        pcall(f.RegisterEvent, f, event)
    end
    f:SetScript("OnEvent", function(_, event)
        if event == "ITEM_LOCK_CHANGED" or event == "BAG_UPDATE_COOLDOWN" or event == "INVENTORY_SEARCH_UPDATE" then
            Update()
        else
            Refresh()
        end
    end)
    f:SetScript("OnShow", function()
        Join(bank)
        Refresh()
        p:RefreshPockets()
    end)
    ns.On("placesChanged", function() if f:IsVisible() then Update() end end)
    ns.On("settings", function() if f:IsVisible() then Update() end end)
    return f
end

function ns.OpenBankBuddy()
    local bank = _G.BankFrame
    if not bank then return end
    if not frame then
        local ok, err = pcall(Create, bank)
        if not ok then
            frame = nil
            ns.Print("could not build Bank Buddy: " .. tostring(err))
            return
        end
        if bank.SetTitle then hooksecurefunc(bank, "SetTitle", Title) end
        bank:HookScript("OnShow", function() Portrait(bank) Title(bank) end)
    end
    Portrait(bank)
    Title(bank)
    Join(bank)
    HideGameBags(true)
    frame:Show()
    Refresh()
    -- (owner, 0.1.244: the first time OnShow had run before, the pockets stayed empty until a click)
    if frame.pockets then frame.pockets:RefreshPockets() end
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
