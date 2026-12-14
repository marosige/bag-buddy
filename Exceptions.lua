--[[
Bag Buddy - the Exceptions tab: the items whose place you chose yourself. Drop an item from your
bags on the slot at the top (or click an item's icon on the Packing tab) and choose where it goes:
that counts in every loadout. The list has a cell per loadout to set them apart (store in the bank
for raids, keep in the bags while questing); "Auto" leaves that one to Bag Buddy, and its tooltip
says what that means. The cross puts the item back to automatic. Drag and drop is the game's own way
(the trade window, the auction house): a modified click on a bag item would clash with the game's.
The page follows docs/ui.md (UI.lua).
]]

local ADDON, ns = ...

local ROW_H = 40
local COL = { 298, 366, 434 }      -- the centres of the loadout columns, in the list
local CELL_W = 64

local window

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
-- The drop slot, in the toolbar
---------------------------------------------------------------------------

local function DropSlot(f)
    local slot = CreateFrame("Button", nil, f.toolbar)
    slot:SetSize(32, 32)
    slot:SetPoint("LEFT", 4, 0)
    local bg = slot:CreateTexture(nil, "BACKGROUND")
    bg:SetPoint("CENTER")
    if ns.SetAtlas(bg, "bags-item-slot64") then
        bg:SetSize(36, 36)
    else
        bg:SetTexture("Interface\\Buttons\\UI-EmptySlot-Disabled")
        bg:SetSize(56, 56)
    end
    local plus = slot:CreateTexture(nil, "ARTWORK")
    plus:SetSize(16, 16)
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
    ns.UI.Tooltip(slot, { "Drop an item here", "Drag it from your bags, then choose where it goes. It counts in every loadout; the cells in the list set one loadout apart." })

    local text = ns.UI.Text(f.toolbar, "GameFontHighlight")
    text:SetPoint("LEFT", slot, "RIGHT", 10, 0)
    text:SetText("Drop an item here to choose its place yourself.")
    return slot
end

---------------------------------------------------------------------------
-- The list
---------------------------------------------------------------------------

local function Row()
    local row = ns.UI.Row(window.content, ROW_H)

    local icon = ns.UI.ItemIcon(row, 32)
    icon:SetPoint("LEFT", 6, 0)
    row:Track(icon)
    ns.UI.Tooltip(icon, function(tip)
        tip:SetItemByID(row.itemID)
        tip:AddLine(" ")
        tip:AddLine("Click to choose its place in every loadout.", 0.6, 0.6, 0.6, true)
    end)
    icon:SetScript("OnClick", function(self) ns.PlaceMenu(self, row.itemID, ItemName(row.itemID)) end)

    row.name = ns.UI.Text(row, "GameFontHighlight")
    row.name:SetPoint("LEFT", icon, "RIGHT", 10, 0)
    row.name:SetWidth(COL[1] - CELL_W / 2 - 54)

    -- your place for it in each loadout: click to change
    row.cells = {}
    for n, l in ipairs(ns.LOADOUTS) do
        local cell = CreateFrame("Button", nil, row)
        cell:SetSize(CELL_W, 32)
        cell:SetPoint("CENTER", row, "LEFT", COL[n], 0)
        row:Track(cell)
        cell.icon = cell:CreateTexture(nil, "ARTWORK")
        cell.icon:SetSize(20, 20)
        cell.icon:SetPoint("CENTER")
        cell.auto = cell:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        cell.auto:SetPoint("CENTER")
        cell.auto:SetText("Auto")
        cell:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        cell:SetScript("OnClick", function(self)
            ns.PlaceMenu(self, row.itemID, l.label .. ": " .. ItemName(row.itemID), l.key)
        end)
        cell:HookScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(l.label)
            local choice = ns.PlaceChoice(row.itemID, l.key)
            if choice then GameTooltip:AddLine("Your choice: " .. ns.PLACE_TEXT[choice], 1, 1, 1, true) end
            GameTooltip:AddLine(self.automatic, 0.8, 0.8, 0.8, true)
            GameTooltip:Show()
        end)
        cell:HookScript("OnLeave", function() GameTooltip:Hide() end)
        row.cells[n] = cell
    end

    local remove = CreateFrame("Button", nil, row)
    remove:SetSize(18, 18)
    remove:SetPoint("RIGHT", -8, 0)
    remove:SetNormalTexture("Interface\\Buttons\\UI-GroupLoot-Pass-Up")
    remove:SetHighlightTexture("Interface\\Buttons\\UI-GroupLoot-Pass-Highlight", "ADD")
    remove:SetScript("OnClick", function() ns.SetItemPlace(row.itemID, nil) end)
    row:Track(remove)
    ns.UI.Tooltip(remove, { "Back to automatic" })

    row.icon = icon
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
    local frames = {}
    for i, x in ipairs(list) do
        local row = window.rows:Get(i)
        row.itemID = x.itemID
        local f = ns.Facts(x.itemID)
        ns.UI.SetItem(row.icon, ItemIcon(x.itemID), f.quality)
        row.name:SetText(ns.UI.ItemName(x.itemID, f.quality, x.name))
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
        table.insert(frames, row)
    end
    window.rows:HideFrom(#list + 1)
    ns.UI.Stack(window.content, frames)
    window.empty:SetShown(#list == 0)
    window.status:SetText(#list == 0 and "" or (#list == 1 and "1 exception" or (#list .. " exceptions")))
end

local function Create()
    local f = ns.CreateWindow("BagBuddyExceptionsWindow", "Bag Buddy", "exceptions", { columns = true })
    window = f
    f.rows = ns.UI.Pool(Row)
    DropSlot(f)

    ns.UI.ColumnTitle(f, "Item", 8, "LEFT")
    for n, l in ipairs(ns.LOADOUTS) do
        ns.UI.ColumnTitle(f, ns.LoadoutText(l, ns.LOADOUT_SHORT[l.key]), COL[n])
    end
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
