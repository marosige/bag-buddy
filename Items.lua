--[[
Bag Buddy - the Items tab: everything in your bags (and the bank, while it is open) under its group,
with where it belongs and why. Every group header has the game's own dropdown: Automatic (the rows
show the rules' choice and can't be changed), Custom (choose for each row, automatic by default),
or Keep in bags / Store in bank / Sell to vendor / Sell at auction for the whole group (rows can still
differ). Groups you carry an amount of (food, potions ...) also say how many stacks, for the loadout
chosen at the top. Under it the rest of how Pack Bags packs: free bag space, when the auction house is
worth it, and (hybrids) which gear is yours. One place for all of it, none in the settings.
]]

local ADDON, ns = ...

local HEADER_H, ROW_H = 30, 40
local CONTENT_W = 512
local CHOICES = { "bags", "bank", "vendor", "auction" }
local PLACE_COLOR = { bags = "ffffffff", stay = "ffc8c8c8", bank = "ffffd100", sell = "ffff8040" }
-- the same, dimmed, in a row you can't change (its group is on Automatic)
local PLACE_DIM = { bags = "ff9d9d9d", stay = "ff9d9d9d", bank = "ffa38a2a", sell = "ffa3603a" }

-- how many stacks a group's dropdown offers (-1 = all)
local AMOUNTS = { best = { 0, 1, 2, 3, 4, 6, -1 }, each = { 0, 1, 2, 3, -1 } }
local FREE_STEPS = { 0, 5, 10, 15, 20, 25, 30, 40, 50 }
local ROLES = { { "both", "Melee and caster" }, { "melee", "Melee" }, { "caster", "Caster" } }
-- the game's own icons for the settings
local ICONS = "Interface\\Icons\\"
local LOADOUT_ICON = { quest = "Interface\\GossipFrame\\AvailableQuestIcon", raid = ICONS .. "INV_Misc_Head_Dragon_01",
    craft = ICONS .. "Trade_BlackSmithing" }
local function Inline(icon) return "|T" .. icon .. ":14:14|t " end

-- an icon in a thin gold frame
local function Icon(parent, size, texture)
    local tex = parent:CreateTexture(nil, "ARTWORK")
    tex:SetSize(size, size)
    tex:SetTexture(texture)
    if texture:find("Icons", 1, true) then tex:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
    local border = parent:CreateTexture(nil, "OVERLAY")
    border:SetPoint("TOPLEFT", tex, "TOPLEFT", -1, 1)
    border:SetPoint("BOTTOMRIGHT", tex, "BOTTOMRIGHT", 1, -1)
    border:SetTexture("Interface\\Common\\WhiteIconFrame")
    border:SetVertexColor(0.82, 0.66, 0.22)
    return tex
end

local window
local headers, rows = {}, {}
local collapsed = {}

local function PlaceText(place, e, dim)
    local text = ns.PLACE_TEXT[place] or place
    if place == "sell" and e and e.sellTo then text = ns.PLACE_TEXT[e.sellTo == "ah" and "auction" or "vendor"] end
    if place == "vendor" or place == "auction" then place = "sell" end
    return "|c" .. ((dim and PLACE_DIM or PLACE_COLOR)[place] or "ffffffff") .. text .. "|r"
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
-- The list: one row per item and place, under its group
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
    local inBank, carried = {}, #ns.CarriedBags()
    for i, b in ipairs(bags) do
        if i > carried then inBank[b] = true end
    end
    -- bank closed: what it held when you last saw it
    local remembered = not bankOpen and ns.RememberedBank() or nil
    for _, e in ipairs(remembered or {}) do inBank[e.bag] = true end
    local entries = ns.Evaluate(bags, nil, remembered)
    local byKey, groups = {}, {}
    for _, e in ipairs(entries) do
        local where = inBank[e.bag] and "bank" or "bags"
        local key = e.itemID .. ":" .. e.place .. ":" .. where
        local row = byKey[key]
        if row then
            row.count = row.count + e.count
        else
            row = { itemID = e.itemID, link = e.link, icon = e.icon, count = e.count, place = e.place,
                reason = e.reason, yours = e.yours, group = e.group, sellTo = e.sellTo, inBank = where == "bank",
                bag = e.bag, slot = e.slot, name = e.f.name or "", quality = e.quality,
                value = e.f.price or 0, ah = ns.AHPrice and ns.AHPrice(e.itemID), entry = e }
            byKey[key] = row
            groups[e.group] = groups[e.group] or {}
            table.insert(groups[e.group], row)
        end
    end
    return groups, entries, bankOpen, inBank, remembered ~= nil
end

local function Matches(row, search)
    return search == "" or row.name:lower():find(search, 1, true) ~= nil
end

---------------------------------------------------------------------------
-- Frames
---------------------------------------------------------------------------

local function Dropdown(parent, width)
    local ok, dd = pcall(CreateFrame, "DropdownButton", nil, parent, "WowStyle1DropdownTemplate")
    if not ok then return nil end
    dd:SetWidth(width)
    return dd
end

-- the place dropdown of a row or a header: get() = your choice or nil, set(place or nil),
-- shown() = the text to show; first = the label of "no choice", custom = offer Custom (headers)
local function SetupPlaceMenu(dd, get, set, shown, first, custom)
    dd:SetupMenu(function(_, root)
        root:CreateRadio(first(), function() return get() == nil end, function() set(nil) end)
        if custom then
            root:CreateRadio("Custom", function() return get() == "custom" end, function() set("custom") end)
            if root.CreateDivider then root:CreateDivider() end
        end
        for _, place in ipairs(CHOICES) do
            root:CreateRadio(ns.PLACE_TEXT[place], function() return get() == place end, function() set(place) end)
        end
    end)
    dd:SetSelectionText(function() return shown() end)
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
        h.SetHeaderText = function(self, t) text:SetText(t) end
    end
    h:SetSize(CONTENT_W, HEADER_H - 2)
    if h.SetTitleColor and NORMAL_FONT_COLOR and HIGHLIGHT_FONT_COLOR then
        h:SetTitleColor(false, NORMAL_FONT_COLOR)
        h:SetTitleColor(true, HIGHLIGHT_FONT_COLOR)
    end
    h:SetScript("OnClick", function(self)
        collapsed[self.group] = not collapsed[self.group]
        ns.RefreshItems()
    end)
    h:SetScript("OnEnter", function(self) if self.CheckHighlightTitle then self:CheckHighlightTitle(true) end end)
    h:SetScript("OnLeave", function(self) if self.CheckHighlightTitle then self:CheckHighlightTitle(false) end end)

    h.place = Dropdown(h, 136)
    if h.place then
        h.place:SetPoint("RIGHT", h, "RIGHT", -32, -1)
        SetupPlaceMenu(h.place,
            function() return ns.db.groups[h.group] end,
            function(place) ns.SetGroupPlace(h.group, place) end,
            function()
                local own = ns.db.groups[h.group]
                if own == "custom" then return "Custom" end
                return own and PlaceText(own) or "Automatic"
            end,
            function() return "Automatic" end, true)
    end
    h.amount = Dropdown(h, 120)
    if h.amount then
        h.amount:SetPoint("RIGHT", h.place or h, h.place and "LEFT" or "RIGHT", -8, 0)
        h.amount:SetupMenu(function(_, root)
            local g = ns.GROUP[h.group]
            if not (g and g.amount) then return end
            root:CreateTitle(ns.LoadoutLabel())
            for _, n in ipairs(AMOUNTS[g.amount]) do
                root:CreateRadio(AmountText(h.group, n), function() return ns.Amount(h.group) == n end,
                    function() ns.SetAmount(h.group, n) end)
            end
        end)
        h.amount:SetSelectionText(function() return AmountText(h.group, ns.Amount(h.group)) end)
    end
    headers[i] = h
    return h
end

local function Row(i)
    if rows[i] then return rows[i] end
    local row = CreateFrame("Frame", nil, window.content)
    row:SetSize(CONTENT_W, ROW_H)
    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()

    local icon = CreateFrame("Button", nil, row)
    icon:SetSize(30, 30)
    icon:SetPoint("LEFT", 10, 0)
    icon.tex = icon:CreateTexture(nil, "ARTWORK")
    icon.tex:SetAllPoints()
    icon.count = icon:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    icon.count:SetPoint("BOTTOMRIGHT", -1, 1)
    icon:SetScript("OnEnter", function(self)
        local r = row.data
        if not r then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if r.link then GameTooltip:SetHyperlink(r.link) else GameTooltip:SetItemByID(r.itemID) end
        GameTooltip:Show()
    end)
    icon:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row.icon = icon

    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.name:SetPoint("TOPLEFT", icon, "TOPRIGHT", 8, -1)
    row.name:SetWidth(300)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)
    row.reason = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    row.reason:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -3)
    row.reason:SetWidth(300)
    row.reason:SetJustifyH("LEFT")
    row.reason:SetWordWrap(false)

    row.place = Dropdown(row, 150)
    if row.place then
        row.place:SetPoint("RIGHT", row, "RIGHT", -8, 0)
        SetupPlaceMenu(row.place,
            function() return row.data and ns.db.items[row.data.itemID] end,
            function(place) if row.data then ns.SetItemPlace(row.data.itemID, place, row.data.group) end end,
            function() return row.data and PlaceText(row.data.place, row.data, not row.place:IsEnabled()) or "" end,
            function()
                local whole = row.data and ns.db.groups[row.data.group]
                return (whole == nil or whole == "custom") and "Automatic" or "Same as the group"
            end)
    end
    rows[i] = row
    return row
end

local function FillRow(row, r, odd)
    row.data = r
    row.bg:SetColorTexture(1, 1, 1, odd and 0.04 or 0)
    row.icon.tex:SetTexture(r.icon)
    row.icon.count:SetText(r.count > 1 and r.count or "")
    row.name:SetText(r.link or r.name)
    local reason = r.reason or ""
    -- what it fetches, both ways, when the auction house was scanned
    if r.place == "sell" and r.ah then
        reason = "AH " .. ns.Money(math.floor(r.ah * r.count + 0.5)) .. "   Vendor " .. ns.Money(r.value * r.count)
            .. (r.yours and ("   " .. reason) or "")
    end
    if r.inBank then reason = reason .. "  |cff808080(in the bank)|r" end
    row.reason:SetText(reason)
    if row.place then
        -- a group on Automatic: the rows show the rules' choice, unchangeable
        row.place:SetEnabled(ns.db.groups[r.group] ~= nil)
        row.place:GenerateMenu()
    end
    row:Show()
end

---------------------------------------------------------------------------
-- Refresh
---------------------------------------------------------------------------

local function Summary(entries, bankOpen, inBank, remembered)
    local toBank, toBags, sell, worth = 0, 0, 0, 0
    for _, e in ipairs(entries) do
        local banked = inBank[e.bag]
        if not banked and (e.place == "bank" or e.sellTo == "ah") then toBank = toBank + 1 end
        if banked and e.place == "bags" then toBags = toBags + 1 end
        if not banked and e.sellTo == "vendor" then
            sell = sell + 1
            worth = worth + (e.f.price or 0) * e.count
        end
    end
    local free, total = ns.FreeSlots()
    local parts = { string.format("Bags: %d of %d slots used.", total - free, total) }
    if toBank > 0 then table.insert(parts, string.format("%d for the bank.", toBank)) end
    if (bankOpen or remembered) and toBags > 0 then table.insert(parts, string.format("%d to take out.", toBags)) end
    if sell > 0 then table.insert(parts, string.format("%d to sell (%s).", sell, ns.Money(worth))) end
    if not bankOpen then
        table.insert(parts, remembered and "|cff808080Bank as you last saw it.|r"
            or "|cff808080Visit your bank once to see it here too.|r")
    end
    return table.concat(parts, "  ")
end

function ns.RefreshItems()
    if not (window and window:IsShown()) then return end
    local groups, entries, bankOpen, inBank, remembered = Collect()
    local search = (window.search:GetText() or ""):lower()
    local y, h, r = 0, 0, 0
    -- the groups and their rows in the order your bags are sorted
    local order = {}
    for _, g in ipairs(ns.GROUPS) do table.insert(order, g) end
    table.sort(order, function(a, b)
        local x = a.key == "junk" and math.huge or ns.GroupRank(a.key)
        local y = b.key == "junk" and math.huge or ns.GroupRank(b.key)
        return x < y
    end)
    local discard = ns.DiscardSet()
    for _, g in ipairs(order) do
        local list = {}
        for _, row in ipairs(groups[g.key] or {}) do
            if Matches(row, search) then table.insert(list, row) end
        end
        if #list > 0 then
            ns.SortAsBags(list, function(row) return row.entry end, discard)
            h = h + 1
            local header = Header(h)
            header.group = g.key
            header:SetPoint("TOPLEFT", 0, -y)
            header:SetHeaderText(g.label .. "  |cff808080" .. #list .. "|r")
            if header.CollapseButton then header.CollapseButton:UpdateCollapsedState(collapsed[g.key]) end
            if header.place then header.place:GenerateMenu() end
            if header.amount then
                header.amount:SetShown(g.amount ~= nil)
                header.amount:GenerateMenu()
            end
            header:Show()
            y = y + HEADER_H
            if not collapsed[g.key] then
                for k, data in ipairs(list) do
                    r = r + 1
                    local row = Row(r)
                    row:SetPoint("TOPLEFT", 0, -y)
                    FillRow(row, data, k % 2 == 0)
                    y = y + ROW_H
                end
            end
            y = y + 4
        end
    end
    for i = h + 1, #headers do headers[i]:Hide() end
    for i = r + 1, #rows do rows[i]:Hide() end
    window.content:SetHeight(math.max(1, y))
    window.empty:SetShown(h == 0)
    window.empty:SetText(search ~= "" and "No item matches your search." or "Your bags are empty.")
    window.summary:SetText(Summary(entries, bankOpen, inBank, remembered))
    for _, dd in ipairs(window.dropdowns) do dd:GenerateMenu() end
end

local function Percent(n) return tostring(n) .. "%" end

local function CreateItemsWindow()
    local f = ns.CreateWindow("BagBuddyItemsWindow", "Bag Buddy", "items")
    window = f

    f.dropdowns = {}
    -- the settings of Pack Bags, in a box of their own: a label over each dropdown, two to a row
    local box = CreateFrame("Frame", nil, f)
    box:SetPoint("TOPLEFT", 70, -28)
    box:SetSize(478, 118)
    local ok, border = pcall(CreateFrame, "Frame", nil, box, "InsetFrameTemplate")
    if ok and border then
        border:SetAllPoints()
        border:SetFrameLevel(box:GetFrameLevel())
    else
        local bg = box:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0, 0, 0, 0.25)
    end
    local logo = Icon(box, 18, ICONS .. "INV_Misc_Bag_08")
    logo:SetPoint("TOPLEFT", 12, -8)
    local title = box:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("LEFT", logo, "RIGHT", 7, 0)
    title:SetText("Pack Bags")
    local line = box:CreateTexture(nil, "ARTWORK")
    line:SetPoint("LEFT", title, "RIGHT", 10, -1)
    line:SetPoint("RIGHT", box, "RIGHT", -12, 0)
    line:SetHeight(1)
    line:SetColorTexture(0.82, 0.66, 0.22, 0.5)

    local function Add(col, row, icon, label, menu, text)
        local x, y = 14 + col * 232, -32 - row * 42
        local tex = Icon(box, 30, icon)
        tex:SetPoint("TOPLEFT", x, y - 4)
        local caption = box:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        caption:SetPoint("TOPLEFT", x + 38, y)
        caption:SetText(label)
        local dd = Dropdown(box, 180)
        if not dd then return nil end
        dd:SetPoint("TOPLEFT", x + 37, y - 12)
        dd:SetupMenu(menu)
        dd:SetSelectionText(text)
        table.insert(f.dropdowns, dd)
        return dd
    end

    Add(0, 0, ICONS .. "INV_Misc_Map_01", "Loadout", function(_, root)
        for _, l in ipairs(ns.LOADOUTS) do
            root:CreateRadio(Inline(LOADOUT_ICON[l.key]) .. l.label, function() return ns.LoadoutMode() == l.key end,
                function() ns.SetLoadoutMode(l.key) end)
        end
    end, function() return Inline(LOADOUT_ICON[ns.LoadoutMode()]) .. ns.LoadoutLabel() end)

    Add(1, 0, ICONS .. "INV_Misc_Bag_10", "Keep this much of your bags free", function(_, root)
        for _, n in ipairs(FREE_STEPS) do
            root:CreateRadio(n .. "%", function() return ns.FreePercent() == n end, function() ns.SetFreePercent(n) end)
        end
    end, function() return ns.FreePercent() .. "%" end)

    Add(0, 1, ICONS .. "INV_Misc_Coin_01", "Sell at auction if it pays more by", function(_, root)
        local money = GetMoney and GetMoney() or 0
        for _, n in ipairs(ns.AH_SHARES) do
            root:CreateRadio(Percent(n) .. " of your money |cff808080(" .. ns.Money(ns.AHMinGain(money, n)) .. ")|r",
                function() return ns.AHShare() == n end, function() ns.SetAHShare(n) end)
        end
    end, function()
        local money = GetMoney and GetMoney() or 0
        return Percent(ns.AHShare()) .. "  |cffffffff(" .. ns.Money(ns.AHMinGain(money, ns.AHShare())) .. ")|r"
    end)

    local _, class = UnitClass("player")
    if ns.HYBRID[class] then
        Add(1, 1, ICONS .. "INV_Chest_Chain", "Gear for", function(_, root)
            for _, r in ipairs(ROLES) do
                root:CreateRadio(r[2], function() return (ns.db.gearRole or "both") == r[1] end,
                    function() ns.SetGearRole(r[1]) end)
            end
        end, function()
            for _, r in ipairs(ROLES) do
                if r[1] == (ns.db.gearRole or "both") then return r[2] end
            end
        end)
    end

    local search = CreateFrame("EditBox", nil, f, "SearchBoxTemplate")
    search:SetSize(200, 20)
    search:SetPoint("TOPLEFT", 18, -152)
    search:SetScript("OnTextChanged", function(self)
        if SearchBoxTemplate_OnTextChanged then SearchBoxTemplate_OnTextChanged(self) end
        ns.RefreshItems()
    end)
    f.search = search

    local intro = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    intro:SetPoint("LEFT", search, "RIGHT", 12, 0)
    intro:SetPoint("RIGHT", f, "RIGHT", -14, 0)
    intro:SetJustifyH("LEFT")
    intro:SetText("Where each item belongs, and why. Set a group to Custom to choose for each item.")

    local inset = f.Inset
    if inset then
        inset:ClearAllPoints()
        inset:SetPoint("TOPLEFT", 8, -180)
        inset:SetPoint("BOTTOMRIGHT", -6, 40)
    end
    local scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
    if inset then
        scroll:SetPoint("TOPLEFT", inset, "TOPLEFT", 4, -4)
        scroll:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -26, 4)
    else
        scroll:SetPoint("TOPLEFT", 14, -184)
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
