--[[
Bag Buddy - the Packing tab: how Bag Buddy packs, to read, not to set up. One line per group of what
is in your bags and bank, your own items as examples, and per loadout (Questing, Dungeons & Raids,
Crafting) what the group does: how many stacks you carry, and where the items go (bags, bank,
auction house, vendor). Groups can't be changed (owner: so nobody undoes the automatic sorting
wholesale); an item that should go elsewhere becomes an exception: click its icon here, or drop it on
the Exceptions tab. Right-click a group to move it up or down (the sort follows). The first line is
the free bag space Pack Bags keeps, per loadout (click to change); the loadout in use is marked.
]]

local ADDON, ns = ...

local ROW_H = 46
local CONTENT_W = 512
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
local PLACE_COLOR = { bags = "ffffffff", bank = "ff66ccff", vendor = "ffffd100", auction = "ffff9a3c", stay = "ff9d9d9d" }

local window
local rows = {}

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
-- Frames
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
    c:SetScript("OnEnter", function(self)
        if not self.tip then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        self.tip(GameTooltip)
        GameTooltip:Show()
    end)
    c:SetScript("OnLeave", function() GameTooltip:Hide() end)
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

-- one of the group's items, as an example: hover for where it goes, click for an exception
local function ItemIcon(row, i)
    if row.icons[i] then return row.icons[i] end
    local b = CreateFrame("Button", nil, row)
    b:SetSize(ICON, ICON)
    b:SetPoint("TOPLEFT", 8 + (i - 1) * ICON_STEP, -22)
    b.tex = b:CreateTexture(nil, "ARTWORK")
    b.tex:SetAllPoints()
    b.own = b:CreateTexture(nil, "OVERLAY")
    b.own:SetPoint("TOPLEFT", -3, 3)
    b.own:SetPoint("BOTTOMRIGHT", 3, -3)
    b.own:SetTexture("Interface\\Common\\WhiteIconFrame")
    b.own:SetVertexColor(1, 0.82, 0)
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    b:SetScript("OnEnter", function(self)
        local item = self.item
        if not item then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if item.link then GameTooltip:SetHyperlink(item.link) else GameTooltip:SetItemByID(item.itemID) end
        GameTooltip:AddLine(" ")
        for _, l in ipairs(ns.LOADOUTS) do
            local m = item.modes[l.key]
            if m then
                local kind = Kind(m.entry)
                GameTooltip:AddDoubleLine(l.label, "|c" .. (PLACE_COLOR[kind] or "ffffffff") .. PlaceText(kind) .. "|r",
                    1, 0.82, 0, 1, 1, 1)
            end
        end
        if ns.db.exceptions[item.itemID] then
            GameTooltip:AddLine("Your exception. Click to change.", 0.6, 0.6, 0.6, true)
        else
            if item.entry.reason and item.entry.reason ~= "" then
                GameTooltip:AddLine(item.entry.reason, 0.8, 0.8, 0.8, true)
            end
            GameTooltip:AddLine("Click to choose its place yourself.", 0.6, 0.6, 0.6, true)
        end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b:SetScript("OnClick", function(self)
        if self.item then ns.PlaceMenu(self, self.item.itemID, self.item.link or self.item.name) end
    end)
    row.icons[i] = b
    return b
end

local function Row(i)
    if rows[i] then return rows[i] end
    local row = CreateFrame("Button", nil, window.content)
    row:SetSize(CONTENT_W, ROW_H)
    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.name:SetPoint("TOPLEFT", 8, -5)
    row.name:SetWidth(ICONS_END - 8)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)
    row.more = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    row.icons = {}
    row.cells = {}
    for n = 1, #ns.LOADOUTS do
        row.cells[n] = Cell(row)
        row.cells[n]:SetPoint("CENTER", row, "LEFT", COL[n], 0)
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
    rows[i] = row
    return row
end

local function FillRow(row, key, items, odd)
    local g = ns.GROUP[key]
    row.group = key
    row.bg:SetColorTexture(1, 1, 1, odd and 0.04 or 0)
    row.name:SetText(g.label)
    -- the examples: as many as fit, then "+N"
    local fit = math.floor((ICONS_END - 8) / ICON_STEP)
    local shown = #items > fit and fit - 1 or #items
    for i = 1, shown do
        local b = ItemIcon(row, i)
        b.item = items[i]
        b.tex:SetTexture(items[i].icon)
        b.own:SetShown(ns.db.exceptions[items[i].itemID] ~= nil)
        b:Show()
    end
    for i = shown + 1, #row.icons do row.icons[i]:Hide() end
    row.more:ClearAllPoints()
    row.more:SetPoint("LEFT", row, "TOPLEFT", 8 + shown * ICON_STEP + 2, -22 - ICON / 2)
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
    row:Show()
end

-- the first line of the list: the slots Pack Bags leaves empty, per loadout (click to change)
local function FreeCell(row, n, l)
    local c = CreateFrame("Button", nil, row)
    c:SetSize(CELL_W, 30)
    c:SetPoint("CENTER", row, "LEFT", COL[n], 0)
    c.text = c:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    if not ns.HasFreeSpace(l.key) then
        c.text:SetPoint("CENTER")
        c.text:SetText("|cff9d9d9d-|r")
        return c
    end
    c.text:SetPoint("TOP", 0, -2)
    c.slots = c:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    c.slots:SetPoint("TOP", c.text, "BOTTOM", 0, -2)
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
    c:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(l.label .. ": Free slots")
        local slots, total = ns.KeptSlots(ns.FreePercent(l.key))
        GameTooltip:AddLine("Pack Bags leaves " .. slots .. " of your " .. total .. " slots empty.", 1, 1, 1, true)
        GameTooltip:AddLine("Click to change.", 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    c:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return c
end

local function FreeRow()
    local row = window.freeRow
    if not row then
        row = CreateFrame("Frame", nil, window.content)
        row:SetSize(CONTENT_W, ROW_H)
        row:SetPoint("TOPLEFT", 0, 0)
        local name = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        name:SetPoint("TOPLEFT", 8, -5)
        name:SetText("Free slots")
        local icon = row:CreateTexture(nil, "ARTWORK")
        icon:SetSize(ICON, ICON)
        icon:SetPoint("TOPLEFT", 8, -22)
        icon:SetTexture("Interface\\PaperDoll\\UI-Backpack-EmptySlot")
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
    local top = search == "" and 1 or 0
    FreeRow():SetShown(top == 1)
    for i, key in ipairs(order) do
        local items = byGroup[key]
        ns.SortAsBags(items, function(item) return item.entry end, discard)
        local row = Row(i)
        row.neighbour = { [-1] = order[i - 1], [1] = order[i + 1] ~= "junk" and order[i + 1] or nil }
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 0, -(i - 1 + top) * ROW_H)
        FillRow(row, key, items, (i + top) % 2 == 0)
    end
    for i = #order + 1, #rows do rows[i]:Hide() end
    for n, l in ipairs(ns.LOADOUTS) do
        local col = window.columns[n]
        local on = ns.LoadoutMode() == l.key
        col.title:SetText(ns.LoadoutText(l, (on and "|cffffd100" or "|cff9d9d9d") .. SHORT[l.key] .. "|r"))
        col.mark:SetShown(on)
    end
    window.content:SetHeight(math.max(1, (#order + top) * ROW_H))
    window.empty:SetShown(#order == 0)
    window.empty:SetText(search ~= "" and "No item matches your search." or "Your bags are empty.")
    local note = "Something in the wrong place? Click its icon."
    if not bankOpen then
        note = note .. "  |cff808080" .. (remembered and "Bank as you last saw it." or
            "Visit your bank once to see it here too.") .. "|r"
    end
    window.summary:SetText(note)
end

-- the title of a loadout column: its name, the one in use marked
local function Column(f, n, l)
    local x = 12 + COL[n]
    local col = {}
    col.mark = f:CreateTexture(nil, "ARTWORK")
    col.mark:SetSize(68, 24)
    col.mark:SetPoint("TOP", f, "TOPLEFT", x, -48)
    col.mark:SetColorTexture(1, 0.82, 0, 0.12)
    col.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    col.title:SetPoint("CENTER", col.mark, "CENTER")
    return col
end

local function CreateItemsWindow()
    local f = ns.CreateWindow("BagBuddyItemsWindow", "Bag Buddy", "items")
    window = f

    local search = CreateFrame("EditBox", nil, f, "SearchBoxTemplate")
    search:SetSize(160, 20)
    search:SetPoint("TOPLEFT", 76, -50)
    search:SetScript("OnTextChanged", function(self)
        if SearchBoxTemplate_OnTextChanged then SearchBoxTemplate_OnTextChanged(self) end
        ns.RefreshItems()
    end)
    f.search = search

    f.columns = {}
    for n, l in ipairs(ns.LOADOUTS) do f.columns[n] = Column(f, n, l) end

    local inset = f.Inset
    if inset then
        inset:ClearAllPoints()
        inset:SetPoint("TOPLEFT", 8, -76)
        inset:SetPoint("BOTTOMRIGHT", -6, 40)
    end
    local scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
    if inset then
        scroll:SetPoint("TOPLEFT", inset, "TOPLEFT", 4, -4)
        scroll:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -26, 4)
    else
        scroll:SetPoint("TOPLEFT", 12, -80)
        scroll:SetPoint("BOTTOMRIGHT", -34, 44)
    end
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(CONTENT_W, 1)
    scroll:SetScrollChild(content)
    f.content = content

    f.empty = f:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    f.empty:SetPoint("CENTER", scroll, "CENTER", 0, 0)

    f.summary = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    f.summary:SetPoint("BOTTOMLEFT", 16, 16)
    f.summary:SetPoint("RIGHT", f, "RIGHT", -16, 0)
    f.summary:SetJustifyH("LEFT")
    f.summary:SetWordWrap(false)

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
