--[[
Bag Buddy - the Packing tab: how Bag Buddy packs, to read, not to set up. One line per group of what
is in your bags and bank, your own items as examples, and per loadout (Questing, Dungeons & Raids,
Crafting) what the group does: how many stacks you carry, and where the items go (bags, bank,
auction house, vendor). Groups can't be changed (owner: so nobody undoes the automatic sorting
wholesale); an item that should go elsewhere becomes an exception: click its icon here, or drop it on
the Exceptions tab. Right-click a group to move it up or down (the sort follows). The first line is
the free bag space Pack Bags keeps, per loadout (click to change); the loadout in use has its column
title in gold. The page follows docs/ui.md (UI.lua).
]]

local ADDON, ns = ...

local ROW_H = 48
local COL = { 330, 400, 470 }      -- the centres of the loadout columns, in the list
local CELL_W = 66
local ICON, ICON_STEP, ICONS_END = 20, 22, 270
local FREE_STEPS = { 0, 5, 10, 15, 20, 25, 30, 40, 50 }
local SHORT = { quest = "Questing", raid = "Raid", craft = "Crafting" }
ns.LOADOUT_SHORT = SHORT
local KINDS = { "bags", "bank", "auction", "vendor" }

ns.PLACE_ICON = {
    bags = "Interface\\Icons\\INV_Misc_Bag_08",
    bank = "Interface\\Minimap\\Tracking\\Banker",
    vendor = "Interface\\MoneyFrame\\UI-GoldIcon",
    auction = "Interface\\AddOns\\BagBuddy\\gavel.tga",
}
local PLACE_COLOR = ns.UI.PLACE_COLOR

local window

-- "bags" | "bank" | "vendor" | "auction" | "stay" of a decided entry
local function Kind(e)
    if e.place == "sell" then return e.sellTo == "ah" and "auction" or "vendor" end
    return e.place
end
ns.PlaceKind = Kind

local function PlaceText(kind)
    if kind == "stay" then return "Leave where it is" end
    return ns.PLACE_TEXT[kind] or kind
end
ns.PlaceKindText = PlaceText

local function AmountText(group, n)
    local g = ns.GROUP[group]
    if n < 0 then return "Carry all of them." end
    if n == 0 then return "Carry none." end
    if group == "camping" then return "Carry " .. n .. " of each." end
    local stacks = n == 1 and "1 stack" or (n .. " stacks")
    if g.amount == "each" then return "Carry " .. stacks .. " of each." end
    return "Carry " .. stacks .. " of the best."
end

-- the place menu of one item: Automatic, or an exception; for loadout `mode`, else for all
function ns.PlaceMenu(owner, itemID, title, mode)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then return end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle(title or ("Item " .. itemID))
        local function Now()
            if mode then return ns.PlaceChoice(itemID, mode) end
            return ns.db.exceptions[itemID]
        end
        root:CreateRadio("Automatic", function() return Now() == nil end,
            function() ns.SetItemPlace(itemID, nil, mode) end)
        for _, place in ipairs({ "bags", "bank", "vendor", "auction" }) do
            root:CreateRadio(ns.PLACE_TEXT[place], function() return Now() == place end,
                function() ns.SetItemPlace(itemID, place, mode) end)
        end
    end)
end

local function Menu(owner, title, fill)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then return end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle(title)
        fill(root)
    end)
end

---------------------------------------------------------------------------
-- The data: one entry per item, with what each loadout does with it
---------------------------------------------------------------------------

local function Collect()
    local bags = ns.CarriedBags()
    local bankOpen = ns.BankOpen()
    if bankOpen then
        local types = Enum and Enum.BankType or {}
        for _, t in ipairs({ types.Character, types.Account }) do
            for _, b in ipairs(ns.BankBags(t)) do table.insert(bags, b) end
        end
    end
    -- bank closed: what it held when you last saw it
    local remembered = not bankOpen and ns.RememberedBank() or nil
    local byID, order = {}, {}
    for _, l in ipairs(ns.LOADOUTS) do
        for _, e in ipairs(ns.Evaluate(bags, ns.Context(l.key), remembered)) do
            local item = byID[e.itemID]
            if not item then
                item = { itemID = e.itemID, link = e.link, icon = e.icon, name = e.f.name or "", modes = {} }
                byID[e.itemID] = item
                table.insert(order, item)
            end
            local m = item.modes[l.key]
            if not m then
                m = { kinds = {}, entry = e }
                item.modes[l.key] = m
            end
            local kind = Kind(e)
            m.kinds[kind] = true
            if kind == "bags" then m.entry = e end   -- (split stacks: the reason of the part you carry)
        end
    end
    local active = ns.LoadoutMode()
    for _, item in ipairs(order) do
        item.entry = (item.modes[active] or item.modes.quest).entry
        item.group = item.entry.group
    end
    return order, bankOpen, remembered ~= nil
end

---------------------------------------------------------------------------
-- Frames (docs/ui.md: toolbar = search, body = column titles + list, footer = one line)
---------------------------------------------------------------------------

local function Width(fs, default)
    local w = tonumber(fs:GetStringWidth())
    return w and w > 0 and w or default
end

-- a loadout cell: the amount (for consumables) and the icons of the places the group's items go to
local function Cell(parent)
    local c = CreateFrame("Frame", nil, parent)
    c:SetSize(CELL_W, 24)
    c:EnableMouse(true)
    c.text = c:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    c.icons = {}
    for i = 1, #KINDS do
        c.icons[i] = c:CreateTexture(nil, "ARTWORK")
        c.icons[i]:SetSize(16, 16)
    end
    ns.UI.Tooltip(c, function(tip, self) if self.tip then self.tip(tip) end end)
    return c
end

local function FillCell(c, number, kinds)
    local used = {}
    for _, k in ipairs(KINDS) do
        if kinds[k] then table.insert(used, k) end
    end
    local text = number or (#used == 0 and "|cff9d9d9d-|r") or nil
    c.text:SetText(text or "")
    local textW = text and Width(c.text, 10) + 3 or 0
    local x = (CELL_W - textW - #used * 18 + 2) / 2
    c.text:ClearAllPoints()
    c.text:SetPoint("LEFT", c, "LEFT", x, 0)
    x = x + textW
    for i, tex in ipairs(c.icons) do
        local k = used[i]
        tex:SetShown(k ~= nil)
        if k then
            tex:SetTexture(ns.PLACE_ICON[k])
            tex:ClearAllPoints()
            tex:SetPoint("LEFT", c, "LEFT", x, 0)
            x = x + 18
        end
    end
end

-- one of the group's items, as an example: hover for where it goes, click for an exception. Your
-- exceptions have a gold border
local function Example(row, i)
    if row.icons[i] then return row.icons[i] end
    local b = ns.UI.ItemIcon(row, ICON)
    b:SetPoint("TOPLEFT", 8 + (i - 1) * ICON_STEP, -24)
    b.border:SetVertexColor(1, 0.82, 0)
    row:Track(b)
    ns.UI.Tooltip(b, function(tip, self)
        local item = self.item
        if not item then return end
        if item.link then tip:SetHyperlink(item.link) else tip:SetItemByID(item.itemID) end
        tip:AddLine(" ")
        for _, l in ipairs(ns.LOADOUTS) do
            local m = item.modes[l.key]
            if m then
                local kind = Kind(m.entry)
                tip:AddDoubleLine(l.label, "|c" .. (PLACE_COLOR[kind] or "ffffffff") .. PlaceText(kind) .. "|r",
                    1, 0.82, 0, 1, 1, 1)
            end
        end
        if ns.db.exceptions[item.itemID] then
            tip:AddLine("Your exception. Click to change.", 0.6, 0.6, 0.6, true)
        else
            if item.entry.reason and item.entry.reason ~= "" then
                tip:AddLine(item.entry.reason, 0.8, 0.8, 0.8, true)
            end
            tip:AddLine("Click to choose its place yourself.", 0.6, 0.6, 0.6, true)
        end
    end)
    b:SetScript("OnClick", function(self)
        if self.item then ns.PlaceMenu(self, self.item.itemID, self.item.link or self.item.name) end
    end)
    row.icons[i] = b
    return b
end

local function GroupRow()
    local row = ns.UI.Row(window.content, ROW_H)
    row.name = ns.UI.Text(row, "GameFontNormal")
    row.name:SetPoint("TOPLEFT", 8, -7)
    row.name:SetWidth(ICONS_END - 8)
    row.more = ns.UI.Text(row, "GameFontDisableSmall")
    row.icons = {}
    row.cells = {}
    for n = 1, #ns.LOADOUTS do
        row.cells[n] = Cell(row)
        row.cells[n]:SetPoint("CENTER", row, "LEFT", COL[n], 0)
        row:Track(row.cells[n])
    end
    -- right-click: the group's place in the sort order
    row:RegisterForClicks("RightButtonUp")
    row:SetScript("OnClick", function(self)
        if self.group == "junk" then return end
        Menu(self, ns.GROUP[self.group].label, function(root)
            for _, move in ipairs({ { -1, "Move up" }, { 1, "Move down" } }) do
                local other = self.neighbour and self.neighbour[move[1]]
                if other then
                    root:CreateButton(move[2], function()
                        ns.MoveGroup(self.group, other)
                        ns.Fire("rulesChanged")
                    end)
                end
            end
        end)
    end)
    return row
end

local function FillRow(row, key, items)
    local g = ns.GROUP[key]
    row.group = key
    row.name:SetText(g.label)
    -- the examples: as many as fit, then "+N"
    local fit = math.floor((ICONS_END - 8) / ICON_STEP)
    local shown = #items > fit and fit - 1 or #items
    for i = 1, shown do
        local b = Example(row, i)
        b.item = items[i]
        b.icon:SetTexture(items[i].icon)
        b.border:SetShown(ns.db.exceptions[items[i].itemID] ~= nil)
        b:Show()
    end
    for i = shown + 1, #row.icons do row.icons[i]:Hide() end
    row.more:ClearAllPoints()
    row.more:SetPoint("LEFT", row, "TOPLEFT", 8 + shown * ICON_STEP + 2, -24 - ICON / 2)
    row.more:SetText("+" .. (#items - shown))
    row.more:SetShown(shown < #items)
    for n, l in ipairs(ns.LOADOUTS) do
        local mode, c = l.key, row.cells[n]
        local kinds, lines = {}, {}
        for _, item in ipairs(items) do
            local m = item.modes[mode]
            if m then
                for k in pairs(m.kinds) do kinds[k] = true end
                table.insert(lines, { item.link or item.name, Kind(m.entry), ns.PlaceChoice(item.itemID, mode) ~= nil })
            end
        end
        local amount = g.amount and ns.Amount(key, mode)
        FillCell(c, amount and (amount < 0 and "all" or tostring(amount)), kinds)
        c.tip = function(tip)
            tip:SetText(l.label .. ": " .. g.label)
            if amount then tip:AddLine(AmountText(key, amount), 1, 1, 1, true) end
            for i, line in ipairs(lines) do
                if i > 14 then
                    tip:AddLine("and " .. (#lines - 14) .. " more", 0.6, 0.6, 0.6)
                    break
                end
                tip:AddDoubleLine(line[1], "|c" .. (PLACE_COLOR[line[2]] or "ffffffff") .. PlaceText(line[2])
                    .. (line[3] and " (exception)" or "") .. "|r")
            end
        end
    end
end

-- the first line of the list: the slots Pack Bags leaves empty, per loadout (click to change)
local function FreeCell(row, n, l)
    local c = CreateFrame("Button", nil, row)
    c:SetSize(CELL_W, 32)
    c:SetPoint("CENTER", row, "LEFT", COL[n], 0)
    row:Track(c)
    c.text = c:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    if not ns.HasFreeSpace(l.key) then
        c.text:SetPoint("CENTER")
        c.text:SetText("|cff9d9d9d-|r")
        return c
    end
    c.text:SetPoint("TOP", 0, -2)
    c.slots = c:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    c.slots:SetPoint("TOP", c.text, "BOTTOM", 0, -3)
    c:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    c:SetScript("OnClick", function(self)
        Menu(self, "Free slots: " .. l.label, function(root)
            for _, p in ipairs(FREE_STEPS) do
                local slots, total = ns.KeptSlots(p)
                root:CreateRadio(p .. "%  (" .. slots .. " of " .. total .. " slots)",
                    function() return ns.FreePercent(l.key) == p end,
                    function() ns.SetFreePercent(p, l.key) end)
            end
        end)
    end)
    c:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(l.label .. ": Free slots")
        local slots, total = ns.KeptSlots(ns.FreePercent(l.key))
        GameTooltip:AddLine("Pack Bags leaves " .. slots .. " of your " .. total .. " slots empty.", 1, 1, 1, true)
        GameTooltip:AddLine("Click to change.", 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    c:HookScript("OnLeave", function() GameTooltip:Hide() end)
    return c
end

local function FreeRow()
    local row = window.freeRow
    if not row then
        row = ns.UI.Row(window.content, ROW_H)
        local name = ns.UI.Text(row, "GameFontNormal")
        name:SetPoint("TOPLEFT", 8, -7)
        name:SetText("Free slots")
        local icon = ns.UI.ItemIcon(row, ICON)
        icon:SetPoint("TOPLEFT", 8, -24)
        icon.icon:SetTexture("Interface\\PaperDoll\\UI-Backpack-EmptySlot")
        icon:EnableMouse(false)
        row.cells = {}
        for n, l in ipairs(ns.LOADOUTS) do row.cells[n] = FreeCell(row, n, l) end
        window.freeRow = row
    end
    for n, l in ipairs(ns.LOADOUTS) do
        local c = row.cells[n]
        if c.slots then
            local percent = ns.FreePercent(l.key)
            local slots, total = ns.KeptSlots(percent)
            c.text:SetText(percent .. "%")
            c.slots:SetText(slots .. "/" .. total .. " slots")
        end
    end
    return row
end

---------------------------------------------------------------------------
-- Refresh
---------------------------------------------------------------------------

function ns.RefreshItems()
    if not (window and window:IsShown()) then return end
    local list, bankOpen, remembered = Collect()
    local search = (window.search:GetText() or ""):lower()
    local byGroup = {}
    for _, item in ipairs(list) do
        if search == "" or item.name:lower():find(search, 1, true) then
            byGroup[item.group] = byGroup[item.group] or {}
            table.insert(byGroup[item.group], item)
        end
    end
    -- the groups and their items in the order your bags are sorted
    local order = {}
    for _, key in ipairs(ns.GroupList()) do
        if byGroup[key] and key ~= "junk" then table.insert(order, key) end
    end
    if byGroup.junk then table.insert(order, "junk") end
    local discard = ns.DiscardSet()
    -- the free slots come first (not an item: out of the way while you search)
    local frames = {}
    if search == "" then table.insert(frames, FreeRow()) elseif window.freeRow then window.freeRow:Hide() end
    for i, key in ipairs(order) do
        local items = byGroup[key]
        ns.SortAsBags(items, function(item) return item.entry end, discard)
        local row = window.rows:Get(i)
        row.neighbour = { [-1] = order[i - 1], [1] = order[i + 1] ~= "junk" and order[i + 1] or nil }
        FillRow(row, key, items)
        table.insert(frames, row)
    end
    window.rows:HideFrom(#order + 1)
    ns.UI.Stack(window.content, frames)
    for n, l in ipairs(ns.LOADOUTS) do
        local on = ns.LoadoutMode() == l.key
        local title = window.titles[n]
        title:SetFontObject(on and "GameFontNormalSmall" or "GameFontDisableSmall")
        title:SetText(ns.LoadoutText(l, SHORT[l.key]))
    end
    window.empty:SetShown(#order == 0)
    window.empty:SetText(search ~= "" and "No item matches your search." or "Your bags are empty.")
    window.note:SetText(bankOpen and "" or (remembered and "Bank as you last saw it." or "Visit your bank once to see it here too."))
end

local function CreateItemsWindow()
    local f = ns.CreateWindow("BagBuddyItemsWindow", "Bag Buddy", "items", { columns = true })
    window = f
    f.rows = ns.UI.Pool(GroupRow)

    local search = CreateFrame("EditBox", nil, f.toolbar, "SearchBoxTemplate")
    search:SetSize(200, 20)
    search:SetPoint("LEFT", 8, 0)
    search:SetScript("OnTextChanged", function(self)
        if SearchBoxTemplate_OnTextChanged then SearchBoxTemplate_OnTextChanged(self) end
        ns.RefreshItems()
    end)
    f.search = search

    -- the columns: the group, then the loadouts (the one in use in gold)
    ns.UI.ColumnTitle(f, "Group", 8, "LEFT")
    f.titles = {}
    for n in ipairs(ns.LOADOUTS) do f.titles[n] = ns.UI.ColumnTitle(f, "", COL[n]) end

    f.status:SetText("Something in the wrong place? Click its icon.")
    f.note = ns.UI.Text(f.footer, "GameFontDisableSmall")
    f.note:SetPoint("RIGHT", 0, 0)
    f.note:SetJustifyH("RIGHT")

    f:SetScript("OnShow", ns.RefreshItems)
    return f
end

function ns.OpenItems()
    if not window then
        local ok, err = pcall(CreateItemsWindow)
        if not ok then
            window = nil
            ns.Print("could not build the window: " .. tostring(err))
            return
        end
    end
    if window:IsShown() then ns.RefreshItems() else window:Show() end
end

ns.On("placesChanged", function() ns.RefreshItems() end)
