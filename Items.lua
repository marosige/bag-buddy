--[[
Bag Buddy - the Items tab: one line per group of everything in your bags and bank, with its items as
small icons and one column per loadout (Questing, Dungeons & Raids, Crafting) for the whole group.
Groups start closed: open one (or search) to choose for single items. An item you chose for yourself
shows even while its group is closed. A cell says "auto" while Bag Buddy decides; your own choice has
a gold frame or a gold number. Right-click a group to move it up or down (the sort follows). Free bag
space is under each column; the loadout in use is marked.
]]

local ADDON, ns = ...

local HEADER_H, ROW_H = 30, 34
local CONTENT_W = 512
local NAME_W = 220
local COL = { 306, 374, 442 }      -- the centres of the loadout columns, in the list
local ICONS_END = 270              -- the group's item icons stop here
local ICON_SIZE = 20
local CELL = 22
local CHOICES = { "bags", "bank", "vendor", "auction" }
local FREE_STEPS = { 0, 5, 10, 15, 20, 25, 30, 40, 50 }
local AMOUNTS = { best = { 0, 1, 2, 3, 4, 6, -1 }, each = { 0, 1, 2, 3, -1 } }
local SHORT = { quest = "Questing", raid = "Raid", craft = "Crafting" }
local ICON = {
    bags = "Interface\\Icons\\INV_Misc_Bag_08",
    bank = "Interface\\Minimap\\Tracking\\Banker",
    vendor = "Interface\\MoneyFrame\\UI-GoldIcon",
    auction = "Interface\\AddOns\\BagBuddy\\gavel.tga",
    stay = "Interface\\Buttons\\LockButton-Locked-Up",
}

local AUTO = "|cff808080auto|r"

local window
local headers, rows = {}, {}
local expanded = {}                -- the groups you opened

-- "bags" | "bank" | "vendor" | "auction" | "stay" of a decided entry
local function Kind(e)
    if e.place == "sell" then return e.sellTo == "ah" and "auction" or "vendor" end
    return e.place
end

local function AmountText(group, n)
    local g = ns.GROUP[group]
    if n < 0 then return "Carry all" end
    if n == 0 then return "Carry none" end
    if group == "camping" then return "Carry " .. n .. " each" end
    local stacks = n == 1 and "1 stack" or (n .. " stacks")
    return "Carry " .. stacks .. (g.amount == "each" and " each" or "")
end

---------------------------------------------------------------------------
-- The data: one row per item, with what each loadout does with it
---------------------------------------------------------------------------

local function Collect()
    local bags = ns.CarriedBags()
    local carried = {}
    for _, b in ipairs(bags) do carried[b] = true end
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
    local active = ns.LoadoutMode()
    for _, l in ipairs(ns.LOADOUTS) do
        for _, e in ipairs(ns.Evaluate(bags, ns.Context(l.key), remembered)) do
            local row = byID[e.itemID]
            if not row then
                row = { itemID = e.itemID, link = e.link, icon = e.icon, name = e.f.name or "",
                    modes = {}, count = 0, banked = 0 }
                byID[e.itemID] = row
                table.insert(order, row)
            end
            local m = row.modes[l.key]
            if not m then
                m = { slots = {}, entry = e }
                row.modes[l.key] = m
            end
            local kind = Kind(e)
            m.slots[kind] = (m.slots[kind] or 0) + 1
            if kind == "bags" then m.entry = e end
            if l.key == active then
                row.count = row.count + e.count
                if not carried[e.bag] then row.banked = row.banked + e.count end
            end
        end
    end
    for _, row in ipairs(order) do
        row.entry = (row.modes[active] or row.modes.quest).entry
        row.group = row.entry.group
    end
    return order, bankOpen, remembered ~= nil
end

---------------------------------------------------------------------------
-- Frames
---------------------------------------------------------------------------

local function Menu(owner, title, fill)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then return end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle(title)
        fill(root)
    end)
end

local function Places(root, get, set, first)
    root:CreateRadio(first, function() return get() == nil end, function() set(nil) end)
    for _, place in ipairs(CHOICES) do
        root:CreateRadio(ns.PLACE_TEXT[place], function() return get() == place end, function() set(place) end)
    end
end

-- a cell: an icon or a short text, with a gold frame when it is your own choice
local function Cell(parent)
    local c = CreateFrame("Button", nil, parent)
    c:SetSize(64, CELL + 4)
    c.icon = c:CreateTexture(nil, "ARTWORK")
    c.icon:SetSize(CELL - 4, CELL - 4)
    c.icon:SetPoint("CENTER")
    c.frame = c:CreateTexture(nil, "OVERLAY")
    c.frame:SetPoint("TOPLEFT", c.icon, "TOPLEFT", -3, 3)
    c.frame:SetPoint("BOTTOMRIGHT", c.icon, "BOTTOMRIGHT", 3, -3)
    c.frame:SetTexture("Interface\\Common\\WhiteIconFrame")
    c.frame:SetVertexColor(1, 0.82, 0)
    c.text = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    c.text:SetPoint("CENTER")
    c.auto = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    c.auto:SetText(AUTO)
    c:SetScript("OnEnter", function(self)
        if not self.tip then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        self.tip(GameTooltip)
        GameTooltip:Show()
    end)
    c:SetScript("OnLeave", function() GameTooltip:Hide() end)
    c:SetScript("OnClick", function(self) if self.click then self.click(self) end end)
    return c
end

-- the icon or number stays in the middle of its column either way; what Bag Buddy decides has a
-- small "auto" after it, your own choice a gold frame (or a gold number)
local function SetCell(c, kind, own, text, auto)
    c.auto:SetShown(auto or (kind and not own) or false)
    c.auto:ClearAllPoints()
    c.auto:SetPoint("LEFT", kind and c.icon or c.text, "RIGHT", 3, 0)
    if kind then
        c.icon:SetTexture(ICON[kind])
        c.icon:SetShown(true)
        c.text:SetText("")
    else
        c.icon:SetShown(false)
        c.text:SetText(text or "")
    end
    c.frame:SetShown(own and kind ~= nil or false)
end

local function Header(i)
    if headers[i] then return headers[i] end
    local ok, h = pcall(CreateFrame, "Button", nil, window.content, "ListHeaderVisualTemplate")
    if not ok then
        -- (a client without the game's list header: a plain one)
        h = CreateFrame("Button", nil, window.content)
        local bg = h:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(1, 1, 1, 0.08)
        local text = h:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        text:SetPoint("LEFT", 8, 0)
        h.SetHeaderText = function(_, t) text:SetText(t) end
    end
    h:SetSize(CONTENT_W, HEADER_H - 2)
    if h.RegisterForClicks then h:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
    h:SetScript("OnClick", function(self, button)
        if button ~= "RightButton" then
            ns.ToggleGroup(self.group)
        elseif self.group ~= "junk" then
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
        end
    end)
    h.icons = {}
    h.more = h:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    h.cells = {}
    for n = 1, #ns.LOADOUTS do
        h.cells[n] = Cell(h)
        h.cells[n]:SetPoint("CENTER", h, "LEFT", COL[n], 0)
    end
    headers[i] = h
    return h
end

local function FillHeader(h, group)
    local g = ns.GROUP[group]
    for n, l in ipairs(ns.LOADOUTS) do
        local mode, c = l.key, h.cells[n]
        local place = ns.db.loadout[mode].groups[group]
        local amount = g.amount and ns.Amount(group, mode)
        local set = ns.db.loadout[mode].amounts[group] ~= nil
        local number = amount and (amount < 0 and "all" or tostring(amount))
        SetCell(c, place, true, not number and AUTO or set and ("|cffffd100" .. number .. "|r") or number,
            number and not set and not place)
        c.tip = function(tip)
            tip:SetText(l.label .. ": " .. g.label)
            if place then
                tip:AddLine("Your choice for the whole group: " .. ns.PLACE_TEXT[place], 1, 0.82, 0, true)
            else
                if amount then tip:AddLine(AmountText(group, amount), 1, 1, 1) end
                tip:AddLine(set and "Your amount." or "Automatic.", 1, 1, 1)
            end
            tip:AddLine("Click to change.", 0.6, 0.6, 0.6)
        end
        c.click = function(owner)
            Menu(owner, l.label .. ": " .. g.label, function(root)
                if g.amount then
                    for _, num in ipairs(AMOUNTS[g.amount]) do
                        root:CreateRadio(AmountText(group, num), function() return ns.Amount(group, mode) == num end,
                            function() ns.SetAmount(group, num, mode) end)
                    end
                    root:CreateDivider()
                end
                -- "Automatic" also forgets your amount
                Places(root, function()
                        local l = ns.db.loadout[mode]
                        return l.groups[group] or (l.amounts[group] ~= nil and "amount") or nil
                    end,
                    function(p)
                        if not p then ns.db.loadout[mode].amounts[group] = nil end
                        ns.SetGroupPlace(group, p, mode)
                    end, "Automatic")
            end)
        end
    end
end

-- the small item icons on a group's line: what is in it, and on hover where each goes
local function HeaderIcon(h, i)
    if h.icons[i] then return h.icons[i] end
    local b = CreateFrame("Button", nil, h)
    b:SetSize(ICON_SIZE - 2, ICON_SIZE - 2)
    b.tex = b:CreateTexture(nil, "ARTWORK")
    b.tex:SetAllPoints()
    b:SetScript("OnEnter", function(self)
        local r = self.data
        if not r then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if r.link then GameTooltip:SetHyperlink(r.link) else GameTooltip:SetItemByID(r.itemID) end
        for _, l in ipairs(ns.LOADOUTS) do
            local m = r.modes[l.key]
            if m then
                local kind = Kind(m.entry)
                GameTooltip:AddDoubleLine(l.label, (ns.PLACE_TEXT[kind] or kind) .. (m.entry.yours and " (yours)" or ""),
                    1, 0.82, 0, 1, 1, 1)
            end
        end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b:SetScript("OnClick", function() ns.ToggleGroup(h.group) end)
    h.icons[i] = b
    return b
end

-- `group` = its rows, `from` = where the header's text ends; an open group needs no icons
local function FillIcons(h, group, from, open)
    local fit = open and 0 or math.max(0, math.floor((ICONS_END - from) / ICON_SIZE))
    local shown = math.min(fit, #group)
    if not open and shown < #group then shown = math.max(0, shown - 1) end   -- room for "+N"
    for i = 1, shown do
        local b = HeaderIcon(h, i)
        b.data = group[i]
        b.tex:SetTexture(group[i].icon)
        b:ClearAllPoints()
        b:SetPoint("LEFT", h, "LEFT", from + (i - 1) * ICON_SIZE, 0)
        b:Show()
    end
    for i = shown + 1, #h.icons do h.icons[i]:Hide() end
    h.more:ClearAllPoints()
    h.more:SetPoint("LEFT", h, "LEFT", from + shown * ICON_SIZE + 2, 0)
    h.more:SetText("+" .. (#group - shown))
    h.more:SetShown(not open and shown < #group)
end

-- have you chosen something for this item yourself, in any loadout?
local function Chosen(itemID)
    for _, l in ipairs(ns.LOADOUTS) do
        if ns.db.loadout[l.key].items[itemID] then return true end
    end
    return false
end

function ns.ToggleGroup(key)
    expanded[key] = not expanded[key] or nil
    ns.RefreshItems()
end

local function Row(i)
    if rows[i] then return rows[i] end
    local row = CreateFrame("Frame", nil, window.content)
    row:SetSize(CONTENT_W, ROW_H)
    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()

    local icon = CreateFrame("Button", nil, row)
    icon:SetSize(28, 28)
    icon:SetPoint("LEFT", 8, 0)
    icon.tex = icon:CreateTexture(nil, "ARTWORK")
    icon.tex:SetAllPoints()
    icon.count = icon:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    icon.count:SetPoint("BOTTOMRIGHT", -1, 1)
    icon:SetScript("OnEnter", function(self)
        local r = row.data
        if not r then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if r.link then GameTooltip:SetHyperlink(r.link) else GameTooltip:SetItemByID(r.itemID) end
        if r.banked > 0 then GameTooltip:AddLine(r.banked .. " in the bank.", 0.6, 0.6, 0.6) end
        GameTooltip:Show()
    end)
    icon:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row.icon = icon

    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.name:SetPoint("LEFT", icon, "RIGHT", 8, 0)
    row.name:SetWidth(NAME_W)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)

    row.cells = {}
    for n = 1, #ns.LOADOUTS do
        row.cells[n] = Cell(row)
        row.cells[n]:SetPoint("CENTER", row, "LEFT", COL[n], 0)
    end
    rows[i] = row
    return row
end

local function FillRow(row, data, odd)
    row.data = data
    row.bg:SetColorTexture(1, 1, 1, odd and 0.04 or 0)
    row.icon.tex:SetTexture(data.icon)
    row.icon.count:SetText(data.count > 1 and data.count or "")
    row.name:SetText(data.link or data.name)
    for n, l in ipairs(ns.LOADOUTS) do
        local mode, c = l.key, row.cells[n]
        local m = data.modes[mode]
        local e = m and m.entry
        local kind = e and Kind(e)
        SetCell(c, kind, e and e.yours)
        c.tip = e and function(tip)
            tip:SetText(l.label .. ": " .. (ns.PLACE_TEXT[kind] or kind))
            tip:AddLine(e.yours and "Your choice." or ("Automatic. " .. (e.reason or "")), 1, 1, 1, true)
            local split = {}
            for _, k in ipairs({ "bags", "bank", "vendor", "auction", "stay" }) do
                if m.slots[k] then table.insert(split, m.slots[k] .. " " .. (ns.PLACE_TEXT[k] or k):lower()) end
            end
            if #split > 1 then tip:AddLine("Stacks: " .. table.concat(split, ", ") .. ".", 0.8, 0.8, 0.8, true) end
            local ah = ns.AHPrice and ns.AHPrice(data.itemID)
            if ah then
                tip:AddLine("AH " .. ns.Money(ah) .. "   Vendor " .. ns.Money(e.f.price or 0) .. " each", 0.8, 0.8, 0.8)
            end
            tip:AddLine("Click to change.", 0.6, 0.6, 0.6)
        end
        c.click = function(owner)
            Menu(owner, l.label .. ": " .. data.name, function(root)
                Places(root, function() return ns.db.loadout[mode].items[data.itemID] end,
                    function(p) ns.SetItemPlace(data.itemID, p, data.group, mode) end, "Automatic")
            end)
        end
    end
    row:Show()
end

---------------------------------------------------------------------------
-- Refresh
---------------------------------------------------------------------------

local function Summary(bankOpen, remembered)
    local free, total = ns.FreeSlots()
    local text = string.format("Bags: %d of %d slots used.", total - free, total)
    if not bankOpen then
        text = text .. "  |cff808080" .. (remembered and "Bank as you last saw it." or
            "Visit your bank once to see it here too.") .. "|r"
    end
    return text
end

function ns.RefreshItems()
    if not (window and window:IsShown()) then return end
    local list, bankOpen, remembered = Collect()
    local search = (window.search:GetText() or ""):lower()
    local byGroup = {}
    for _, row in ipairs(list) do
        if search == "" or row.name:lower():find(search, 1, true) then
            byGroup[row.group] = byGroup[row.group] or {}
            table.insert(byGroup[row.group], row)
        end
    end
    -- the groups and their rows in the order your bags are sorted
    local order = {}
    for _, key in ipairs(ns.GroupList()) do
        if byGroup[key] and key ~= "junk" then table.insert(order, key) end
    end
    if byGroup.junk then table.insert(order, "junk") end
    local discard = ns.DiscardSet()
    local y, h, r = 0, 0, 0
    for i, key in ipairs(order) do
        local group = byGroup[key]
        ns.SortAsBags(group, function(row) return row.entry end, discard)
        h = h + 1
        local header = Header(h)
        header.group = key
        header.neighbour = { [-1] = order[i - 1], [1] = order[i + 1] ~= "junk" and order[i + 1] or nil }
        header:SetPoint("TOPLEFT", 0, -y)
        local open = expanded[key] or search ~= ""
        local title = ns.GROUP[key].label .. "  |cff808080" .. #group .. "|r"
        header:SetHeaderText(title)
        if header.CollapseButton then header.CollapseButton:UpdateCollapsedState(not open) end
        window.measure:SetText(title)
        FillIcons(header, group, (tonumber(window.measure:GetStringWidth()) or 100) + 22, open)
        FillHeader(header, key)
        header:Show()
        y = y + HEADER_H
        local k = 0
        for _, data in ipairs(group) do
            -- closed: only what you chose for yourself stays in sight
            if open or Chosen(data.itemID) then
                k, r = k + 1, r + 1
                local row = Row(r)
                row:SetPoint("TOPLEFT", 0, -y)
                FillRow(row, data, k % 2 == 0)
                y = y + ROW_H
            end
        end
        if k > 0 then y = y + 4 end
    end
    for i = h + 1, #headers do headers[i]:Hide() end
    for i = r + 1, #rows do rows[i]:Hide() end
    for n, l in ipairs(ns.LOADOUTS) do
        local col = window.columns[n]
        local on = ns.LoadoutMode() == l.key
        col.title:SetText((on and "|cffffd100" or "|cff9d9d9d") .. SHORT[l.key] .. "|r")
        col.mark:SetShown(on)
        col.free.text:SetText("Free " .. ns.FreePercent(l.key) .. "%")
    end
    window.content:SetHeight(math.max(1, y))
    window.empty:SetShown(h == 0)
    window.empty:SetText(search ~= "" and "No item matches your search." or "Your bags are empty.")
    window.summary:SetText(Summary(bankOpen, remembered))
end

-- the title of a loadout column: its name (the one in use marked) and its free bag space
local function Column(f, n, l)
    local x = 12 + COL[n]
    local col = {}
    col.mark = f:CreateTexture(nil, "ARTWORK")
    col.mark:SetSize(68, 40)
    col.mark:SetPoint("TOP", f, "TOPLEFT", x, -30)
    col.mark:SetColorTexture(1, 0.82, 0, 0.12)
    col.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    col.title:SetPoint("TOP", f, "TOPLEFT", x, -34)
    col.free = CreateFrame("Button", nil, f)
    col.free:SetSize(68, 16)
    col.free:SetPoint("TOP", f, "TOPLEFT", x, -52)
    col.free.text = col.free:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    col.free.text:SetPoint("CENTER")
    col.free:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    col.free:SetScript("OnClick", function(self)
        Menu(self, "Free bag space: " .. l.label, function(root)
            for _, p in ipairs(FREE_STEPS) do
                root:CreateRadio(p .. "%", function() return ns.FreePercent(l.key) == p end,
                    function() ns.SetFreePercent(p, l.key) end)
            end
        end)
    end)
    return col
end

local function CreateItemsWindow()
    local f = ns.CreateWindow("BagBuddyItemsWindow", "Bag Buddy", "items")
    window = f

    local search = CreateFrame("EditBox", nil, f, "SearchBoxTemplate")
    search:SetSize(160, 20)
    search:SetPoint("TOPLEFT", 76, -40)
    search:SetScript("OnTextChanged", function(self)
        if SearchBoxTemplate_OnTextChanged then SearchBoxTemplate_OnTextChanged(self) end
        ns.RefreshItems()
    end)
    f.search = search

    f.measure = f:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    f.measure:SetAlpha(0)
    f.measure:SetPoint("BOTTOMRIGHT")

    f.columns = {}
    for n, l in ipairs(ns.LOADOUTS) do f.columns[n] = Column(f, n, l) end

    local inset = f.Inset
    if inset then
        inset:ClearAllPoints()
        inset:SetPoint("TOPLEFT", 8, -74)
        inset:SetPoint("BOTTOMRIGHT", -6, 40)
    end
    local scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
    if inset then
        scroll:SetPoint("TOPLEFT", inset, "TOPLEFT", 4, -4)
        scroll:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -26, 4)
    else
        scroll:SetPoint("TOPLEFT", 12, -78)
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
