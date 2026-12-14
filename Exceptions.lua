--[[
Bag Buddy - the Exceptions tab: the items whose place you chose yourself. Drop an item from your
bags on the slot at the top (or click an item's icon on the Packing tab) and choose where it goes:
that counts in every loadout. The list has a cell per loadout to set them apart (store in the bank
for raids, keep in the bags while questing); "Auto" leaves that one to Bag Buddy, and its tooltip
says what that means. The cross puts the item back to automatic. Drag and drop is the game's own way
(the trade window, the auction house): a modified click on a bag item would clash with the game's.
]]

local ADDON, ns = ...

local ROW_H = 44
local CONTENT_W = 512
local COL = { 298, 366, 434 }      -- the centres of the loadout columns, in the list
local CELL_W = 64

local window
local rows = {}

local function ItemName(itemID)
    local f = ns.Facts(itemID)
    return f.name ~= "" and f.name or ("Item " .. itemID)
end

local function ItemIcon(itemID)
    if C_Item and C_Item.GetItemIconByID then return C_Item.GetItemIconByID(itemID) end
    return select(5, C_Item.GetItemInfoInstant(itemID))
end

-- what Bag Buddy would do with each of your items without your exceptions, per loadout
local function Automatic()
    local bags = ns.CarriedBags()
    local remembered
    if ns.BankOpen() then
        local types = Enum and Enum.BankType or {}
        for _, t in ipairs({ types.Character, types.Account }) do
            for _, b in ipairs(ns.BankBags(t)) do table.insert(bags, b) end
        end
    else
        remembered = ns.RememberedBank()
    end
    local auto = {}
    for _, l in ipairs(ns.LOADOUTS) do
        local ctx = ns.Context(l.key)
        ctx.items = {}
        local found = {}
        for _, e in ipairs(ns.Evaluate(bags, ctx, remembered)) do
            if ns.db.exceptions[e.itemID] and (not found[e.itemID] or e.place == "bags") then found[e.itemID] = e end
        end
        auto[l.key] = found
    end
    return auto
end

---------------------------------------------------------------------------
-- The drop slot
---------------------------------------------------------------------------

local function DropSlot(f)
    local slot = CreateFrame("Button", nil, f)
    slot:SetSize(44, 44)
    slot:SetPoint("TOPLEFT", 80, -44)
    local bg = slot:CreateTexture(nil, "BACKGROUND")
    bg:SetPoint("CENTER")
    if ns.SetAtlas(bg, "bags-item-slot64") then
        bg:SetSize(48, 48)
    else
        bg:SetTexture("Interface\\Buttons\\UI-EmptySlot-Disabled")
        bg:SetSize(64, 64)
    end
    local plus = slot:CreateTexture(nil, "ARTWORK")
    plus:SetSize(20, 20)
    plus:SetPoint("CENTER")
    plus:SetTexture("Interface\\PaperDollInfoFrame\\Character-Plus")
    plus:SetAlpha(0.6)
    slot:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    local function Take()
        local kind, itemID, link = GetCursorInfo()
        if kind ~= "item" or not itemID then return end
        ClearCursor()   -- (the item goes back where it came from)
        ns.PlaceMenu(slot, itemID, link or ItemName(itemID))
    end
    slot:SetScript("OnReceiveDrag", Take)
    slot:SetScript("OnClick", Take)
    slot:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Drop an item here")
        GameTooltip:AddLine("Drag it from your bags, then choose where it goes.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    slot:SetScript("OnLeave", function() GameTooltip:Hide() end)

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", slot, "TOPRIGHT", 12, -6)
    title:SetText("Drop an item here to choose its place yourself.")
    local text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    text:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
    text:SetWidth(380)
    text:SetJustifyH("LEFT")
    text:SetText("It counts in every loadout; a cell in the list sets one loadout apart.")
    return slot
end

---------------------------------------------------------------------------
-- The list
---------------------------------------------------------------------------

local function Row(i)
    if rows[i] then return rows[i] end
    local row = CreateFrame("Frame", nil, window.content)
    row:SetSize(CONTENT_W, ROW_H)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()

    local icon = CreateFrame("Button", nil, row)
    icon:SetSize(32, 32)
    icon:SetPoint("LEFT", 8, 0)
    icon.tex = icon:CreateTexture(nil, "ARTWORK")
    icon.tex:SetAllPoints()
    local function Tooltip(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetItemByID(row.itemID)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Click to choose its place in every loadout.", 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end
    icon:SetScript("OnEnter", Tooltip)
    icon:SetScript("OnLeave", function() GameTooltip:Hide() end)
    icon:SetScript("OnClick", function(self) ns.PlaceMenu(self, row.itemID, ItemName(row.itemID)) end)

    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.name:SetPoint("LEFT", icon, "RIGHT", 10, 0)
    row.name:SetWidth(COL[1] - CELL_W / 2 - 56)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)

    -- your place for it in each loadout: click to change
    row.cells = {}
    for n, l in ipairs(ns.LOADOUTS) do
        local cell = CreateFrame("Button", nil, row)
        cell:SetSize(CELL_W, 32)
        cell:SetPoint("CENTER", row, "LEFT", COL[n], 0)
        cell.icon = cell:CreateTexture(nil, "ARTWORK")
        cell.icon:SetSize(22, 22)
        cell.icon:SetPoint("CENTER")
        cell.auto = cell:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        cell.auto:SetPoint("CENTER")
        cell.auto:SetText("Auto")
        cell:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        cell:SetScript("OnClick", function(self)
            ns.PlaceMenu(self, row.itemID, l.label .. ": " .. ItemName(row.itemID), l.key)
        end)
        cell:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(l.label)
            local choice = ns.PlaceChoice(row.itemID, l.key)
            if choice then GameTooltip:AddLine("Your choice: " .. ns.PLACE_TEXT[choice], 1, 1, 1, true) end
            GameTooltip:AddLine(self.automatic, 0.8, 0.8, 0.8, true)
            GameTooltip:Show()
        end)
        cell:SetScript("OnLeave", function() GameTooltip:Hide() end)
        row.cells[n] = cell
    end

    local remove = CreateFrame("Button", nil, row)
    remove:SetSize(20, 20)
    remove:SetPoint("RIGHT", -10, 0)
    remove:SetNormalTexture("Interface\\Buttons\\UI-GroupLoot-Pass-Up")
    remove:SetHighlightTexture("Interface\\Buttons\\UI-GroupLoot-Pass-Highlight", "ADD")
    remove:SetScript("OnClick", function() ns.SetItemPlace(row.itemID, nil) end)
    remove:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Back to automatic")
        GameTooltip:Show()
    end)
    remove:SetScript("OnLeave", function() GameTooltip:Hide() end)

    row.icon = icon
    rows[i] = row
    return row
end

function ns.RefreshExceptions()
    if not (window and window:IsShown()) then return end
    local list = {}
    for itemID in pairs(ns.db.exceptions) do
        table.insert(list, { itemID = itemID, name = ItemName(itemID) })
    end
    table.sort(list, function(a, b) return a.name < b.name end)
    local auto = Automatic()
    for i, x in ipairs(list) do
        local row = Row(i)
        row.itemID = x.itemID
        row.bg:SetColorTexture(1, 1, 1, i % 2 == 0 and 0.04 or 0)
        row.icon.tex:SetTexture(ItemIcon(x.itemID))
        local f = ns.Facts(x.itemID)
        local color = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[f.quality or 1]
        row.name:SetText((color and color.hex or "") .. x.name .. (color and "|r" or ""))
        for n, l in ipairs(ns.LOADOUTS) do
            local cell, choice, e = row.cells[n], ns.PlaceChoice(x.itemID, l.key), auto[l.key][x.itemID]
            cell.icon:SetShown(choice ~= nil)
            if choice then cell.icon:SetTexture(ns.PLACE_ICON[choice]) end
            cell.auto:SetShown(choice == nil)
            if e then
                local why = (e.reason and e.reason ~= "") and (" " .. e.reason) or ""
                cell.automatic = "Automatic: " .. ns.PlaceKindText(ns.PlaceKind(e)) .. "." .. why
            else
                cell.automatic = "Automatic: not in your bags or bank now."
            end
        end
        row:Show()
    end
    for i = #list + 1, #rows do rows[i]:Hide() end
    window.content:SetHeight(math.max(1, #list * ROW_H))
    window.empty:SetShown(#list == 0)
end

local function Create()
    local f = ns.CreateWindow("BagBuddyExceptionsWindow", "Bag Buddy", "exceptions")
    window = f
    DropSlot(f)

    for n, l in ipairs(ns.LOADOUTS) do
        local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        title:SetPoint("TOP", f, "TOPLEFT", 12 + COL[n], -100)
        title:SetText(ns.LoadoutText(l, ns.LOADOUT_SHORT[l.key]))
    end

    local inset = f.Inset
    if inset then
        inset:ClearAllPoints()
        inset:SetPoint("TOPLEFT", 8, -116)
        inset:SetPoint("BOTTOMRIGHT", -6, 26)
    end
    local scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
    if inset then
        scroll:SetPoint("TOPLEFT", inset, "TOPLEFT", 4, -4)
        scroll:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -26, 4)
    else
        scroll:SetPoint("TOPLEFT", 12, -120)
        scroll:SetPoint("BOTTOMRIGHT", -34, 30)
    end
    f.content = CreateFrame("Frame", nil, scroll)
    f.content:SetSize(CONTENT_W, 1)
    scroll:SetScrollChild(f.content)

    f.empty = f:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    f.empty:SetPoint("CENTER", scroll, "CENTER", 0, 0)
    f.empty:SetText("No exceptions: Bag Buddy decides where everything goes.")

    f:SetScript("OnShow", ns.RefreshExceptions)
    return f
end

function ns.OpenExceptions()
    if not window then
        local ok, err = pcall(Create)
        if not ok then
            window = nil
            ns.Print("could not build the window: " .. tostring(err))
            return
        end
    end
    if window:IsShown() then ns.RefreshExceptions() else window:Show() end
end

ns.On("placesChanged", function() ns.RefreshExceptions() end)
ns.On("rulesChanged", function() ns.RefreshExceptions() end)
