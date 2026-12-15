--[[
Bag Buddy - the Rules tab: what Bag Buddy does with each group of items, in plain words, and your
own rule for a group (owner, 0.1.124: rules by group, items as exceptions). One loadout at a time
(the picker top right): one row per group, a sentence on what happens to it there, and on the right
the choice: Automatic (Bag Buddy's rule), or bags / bank / vendor / auction / leave where it is (for
every loadout, or only this one), and how many stacks you carry where the group has an amount. Click
a row to see your items in it (bags and bank); click an item for an exception, which beats the rule.
Right-click a row to move the group up or down (the sort follows). The first row is the free bag
space Pack Bags keeps. The page follows docs/ui.md (UI.lua).
]]

local ADDON, ns = ...

local ROW_H, ITEM_H = 48, 28
local CHOICE_W = 170
local FREE_STEPS = { 0, 5, 10, 15, 20, 25, 30, 40, 50 }
local AMOUNTS = { 0, 1, 2, 3, 4, 6, -1 }
local PLACES = { "bags", "bank", "vendor", "auction", "stay" }
local SHORT = { quest = "Questing", raid = "Raid", craft = "Crafting" }
ns.LOADOUT_SHORT = SHORT

ns.PLACE_ICON = {
    bags = "Interface\\Icons\\INV_Misc_Bag_08",
    bank = "Interface\\Minimap\\Tracking\\Banker",
    vendor = "Interface\\MoneyFrame\\UI-GoldIcon",
    auction = "Interface\\Minimap\\Tracking\\Auctioneer",
}
local PLACE_COLOR = ns.UI.PLACE_COLOR

-- a group's icon when you have none of its items (the first of yours otherwise)
local GROUP_ICON = {
    hearthstone = "INV_Misc_Rune_01", camping = "Spell_Fire_Fire", gathering = "INV_Pick_02",
    food = "INV_Misc_Food_14", drink = "INV_Drink_07", bandage = "INV_Misc_Bandage_15",
    healing = "INV_Potion_51", power = "INV_Potion_72", buff = "INV_Potion_32", scroll = "INV_Scroll_02",
    classitem = "INV_Misc_Ammo_Arrow_01", crafting = "Trade_BlackSmithing", campmats = "INV_TradeskillItem_01",
    quest = "INV_Misc_Note_01", open = "INV_Box_01", weapon = "INV_Sword_04", armor = "INV_Chest_Chain",
    recipe = "INV_Scroll_03", cloth = "INV_Fabric_Linen_01", leather = "INV_Misc_LeatherScrap_03",
    metal = "INV_Ore_Copper_01", herb = "INV_Misc_Herb_10", meat = "INV_Misc_Fish_02",
    elemental = "Spell_Fire_Fire", enchanting = "INV_Enchant_DustStrange", parts = "INV_Misc_Gear_01",
    gem = "INV_Misc_Gem_Ruby_01", mats = "INV_Misc_Dust_02", container = "INV_Misc_Bag_08",
    mount = "Ability_Mount_RidingHorse", other = "INV_Misc_QuestionMark", junk = "INV_Misc_Coin_02",
}

local SECTION = {}
for _, s in ipairs(ns.SORT_GROUPS) do SECTION[s.key] = s.label end

local window
local view            -- the loadout shown
local open = {}       -- [group] = true: its items are shown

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

local function Colored(kind, text)
    return "|c" .. (PLACE_COLOR[kind] or "ffffffff") .. (text or PlaceText(kind)) .. "|r"
end

local function LoadoutLabel(mode) return ns.LoadoutLabel(mode) or mode end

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

-- the rule popup of one item (owner, 0.1.212: the rules differ per loadout, a menu is too small): the
-- item with its place in each loadout, then the same for its whole category. Your rule for the item
-- beats your rule for the category, which beats Bag Buddy's.
local POPUP_PLACES = { "bags", "bank", "vendor", "auction" }
local popup

local function PlaceWord(place)
    if not place then return "Automatic" end
    local icon = ns.PLACE_ICON[place]
    return (icon and ("|T" .. icon .. ":14|t ") or "") .. Colored(place)
end

local function PopupFrame()
    if popup then return popup end
    local f = ns.UI.Window("BagBuddyRulePopup", "Bag Buddy - Rules", 440, 400)
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)

    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetSize(36, 36)
    f.icon:SetPoint("TOPLEFT", 18, -66)
    f.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    f.name = ns.UI.Text(f, "GameFontNormalLarge")
    f.name:SetPoint("TOPLEFT", f.icon, "TOPRIGHT", 10, -2)
    f.name:SetWidth(360)
    f.sub = ns.UI.Text(f, "GameFontHighlightSmall")
    f.sub:SetTextColor(0.8, 0.8, 0.8)
    f.sub:SetPoint("TOPLEFT", f.name, "BOTTOMLEFT", 0, -4)
    f.sub:SetWidth(360)

    -- two blocks of three rows (one per loadout)
    local function Block(top)
        local head = ns.UI.Text(f, "GameFontNormal")
        head:SetPoint("TOPLEFT", 16, top)
        local line = ns.UI.Divider(f)
        line:SetPoint("TOPLEFT", 16, top - 18)
        line:SetPoint("TOPRIGHT", -16, top - 18)
        local rows = {}
        for i, l in ipairs(ns.LOADOUTS) do
            local label = ns.UI.Text(f, "GameFontHighlight")
            label:SetPoint("TOPLEFT", 20, top - 32 - (i - 1) * 28)
            label:SetText(ns.LoadoutText(l))
            rows[i] = { loadout = l.key, label = label }
        end
        return head, rows, line
    end
    f.itemHead, f.itemRows = Block(-116)
    f.groupHead, f.groupRows, f.groupLine = Block(-116 - 28 * 3 - 40)

    local function Choice(row, places, get, set)
        local dd = ns.UI.Dropdown(f, 230, function(_, root)
            root:CreateRadio("Automatic", function() return get(row.loadout) == nil end,
                function() set(nil, row.loadout) end)
            for _, place in ipairs(places) do
                root:CreateRadio(PlaceWord(place), function() return get(row.loadout) == place end,
                    function() set(place, row.loadout) end)
            end
        end, function() return PlaceWord(get(row.loadout)) end)
        if dd then
            dd:SetPoint("LEFT", row.label, "LEFT", 170, 0)
            row.dd = dd
        end
    end
    for _, row in ipairs(f.itemRows) do
        Choice(row, POPUP_PLACES, function(mode) return ns.PlaceChoice(f.itemID, mode) end,
            function(place, mode) ns.SetItemPlace(f.itemID, place, mode) end)
    end
    for _, row in ipairs(f.groupRows) do
        Choice(row, { "bags", "bank", "vendor", "auction", "stay" },
            function(mode) return f.group and ns.GroupRule(f.group, mode) end,
            function(place, mode) if f.group then ns.SetGroupRule(f.group, place, mode) end end)
    end
    f.Refresh = function()
        for _, rows in ipairs({ f.itemRows, f.groupRows }) do
            for _, row in ipairs(rows) do
                if row.dd then row.dd:GenerateMenu() end
            end
        end
    end
    f.note = ns.UI.Text(f, "GameFontDisableSmall")
    f.note:SetPoint("BOTTOMLEFT", 16, 14)
    f.note:SetWidth(408)
    f.note:SetText("Your rule for the item beats your rule for its category, which beats Bag Buddy's.")
    popup = f
    return f
end

ns.On("rulesChanged", function()
    if popup and popup:IsShown() then popup.Refresh() end
end)

function ns.RulePopup(itemID, group)
    if not itemID then return end
    local f = PopupFrame()
    f.itemID, f.group = itemID, group
    local name, _, quality, _, _, _, _, _, _, icon = C_Item.GetItemInfo(itemID)
    f.icon:SetTexture(icon or "Interface\\Icons\\INV_Misc_QuestionMark")
    f.name:SetText(ns.UI.ItemName(itemID, quality, name or ("Item " .. itemID)))
    local g = group and ns.GROUP[group]
    f.sub:SetText(g and ("Category: " .. g.label) or "")
    f.itemHead:SetText("This item")
    f.groupHead:SetText(g and ("Every item in " .. g.label) or "")
    f.groupLine:SetShown(g ~= nil)
    for _, w in ipairs(f.groupRows) do
        w.label:SetShown(g ~= nil)
        if w.dd then w.dd:SetShown(g ~= nil) end
    end
    f.Refresh()
    f:Show()
    f:Raise()
end

local function Menu(owner, title, fill)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then return end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle(title)
        fill(root)
    end)
end

local function SetIcon(tex, file)
    local path = file:find("\\", 1, true) and file or ("Interface\\Icons\\" .. file)
    if GetFileIDFromPath and not GetFileIDFromPath(path) then path = "Interface\\Icons\\INV_Misc_QuestionMark" end
    tex:SetTexture(path)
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
-- What a group does in the loadout shown, and your choice for it
---------------------------------------------------------------------------

local function AmountWord(n)
    if n < 0 then return "All" end
    if n == 0 then return "None" end
    return tostring(n)
end

-- the text of a group's choice: your rule, else the stacks you changed, else Automatic; custom?
local function ChoiceText(group)
    local rule = ns.GroupRule(group, view)
    if rule then return PlaceText(rule), true end
    local n = ns.GROUP[group].amount and ns.CustomAmount(group, view)
    if n then return (n < 0 and "Carry all") or (n == 0 and "Carry none") or ("Carry " .. n), true end
    return "Automatic", false
end

-- the sentence under the group's name
local function RuleLine(group, profs)
    local rule = ns.GroupRule(group, view)
    if not rule then return ns.RuleText(group, view, profs) end
    local where = { bags = "In your bags", bank = "In the bank", vendor = "Sold to a vendor",
        auction = "Sold at the auction house", stay = "Left where they are" }
    local only = ns.RuleDiffers(group) and (" (only in " .. LoadoutLabel(view) .. ")") or ""
    return "Your rule: " .. (where[rule] or PlaceText(rule)) .. only .. "."
end

-- the choice menu: the place for every loadout, the place only in this one, the stacks you carry
local function ChoiceMenu(group)
    return function(_, root)
        local g = ns.GROUP[group]
        local every = ns.db.groupRules[group]
        local differs = type(every) == "table"
        root:CreateTitle(g.label)
        root:CreateRadio("Automatic", function() return every == nil end,
            function() ns.SetGroupRule(group, nil) end)
        for _, place in ipairs(PLACES) do
            root:CreateRadio(PlaceText(place), function() return not differs and every == place end,
                function() ns.SetGroupRule(group, place) end)
        end
        root:CreateDivider()
        local only = root:CreateButton("Only in " .. LoadoutLabel(view))
        only:CreateRadio("Automatic", function() return ns.GroupRule(group, view) == nil end,
            function() ns.SetGroupRule(group, nil, view) end)
        for _, place in ipairs(PLACES) do
            only:CreateRadio(PlaceText(place), function() return ns.GroupRule(group, view) == place end,
                function() ns.SetGroupRule(group, place, view) end)
        end
        if g.amount then
            local stacks = root:CreateButton((group == "camping" and "How many of each you carry" or "Stacks you carry")
                .. " (" .. LoadoutLabel(view) .. ")")
            local default = g[view] or 0
            stacks:CreateRadio("Automatic (" .. AmountWord(default) .. ")",
                function() return ns.CustomAmount(group, view) == nil end,
                function() ns.SetAmount(group, view, nil) end)
            for _, n in ipairs(AMOUNTS) do
                if n ~= default then
                    stacks:CreateRadio(AmountWord(n), function() return ns.CustomAmount(group, view) == n end,
                        function() ns.SetAmount(group, view, n) end)
                end
            end
        end
    end
end

---------------------------------------------------------------------------
-- Frames (docs/ui.md: toolbar = search + loadout, body = the list, footer = your rules + reset)
---------------------------------------------------------------------------

local function Choice(row, fill, text)
    local dd = ns.UI.Dropdown(row, CHOICE_W, fill, text)
    if dd then
        dd:SetPoint("RIGHT", -6, 0)
        row:Track(dd)
    end
    return dd
end

-- one group: icon, name, how many of yours, the sentence; the choice on the right
local function RuleRow()
    local row = ns.UI.Row(window.content, ROW_H)
    row.arrow = row:CreateTexture(nil, "ARTWORK")
    row.arrow:SetSize(12, 12)
    row.arrow:SetPoint("LEFT", 4, 0)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(28, 28)
    row.icon:SetPoint("LEFT", 20, 0)
    row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    row.name = ns.UI.Text(row, "GameFontNormal")
    row.name:SetPoint("TOPLEFT", 56, -7)
    row.count = ns.UI.Text(row, "GameFontDisableSmall")
    row.count:SetPoint("LEFT", row.name, "RIGHT", 6, 0)
    row.line = ns.UI.Text(row, "GameFontHighlightSmall")
    row.line:SetTextColor(0.8, 0.8, 0.8)
    row.line:SetPoint("TOPLEFT", 56, -23)
    row.line:SetWidth(window.listWidth - 56 - CHOICE_W - 16)
    row.line:SetWordWrap(true)
    if row.line.SetMaxLines then row.line:SetMaxLines(2) end
    row.choice = Choice(row, function(owner, root)
        if row.group then ChoiceMenu(row.group)(owner, root) end
    end, function()
        return row.group and (ChoiceText(row.group)) or ""
    end)
    -- click: your items in it; right-click: the group's place in the sort order
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:SetScript("OnClick", function(self, button)
        if button == "RightButton" then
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
        elseif self.items and #self.items > 0 then
            open[self.group] = not open[self.group] or nil
            ns.RefreshItems()
        end
    end)
    ns.UI.Tooltip(row, function(tip, self)
        local g = self.group and ns.GROUP[self.group]
        if not g then return end
        tip:SetText(g.label)
        local _, custom = ChoiceText(self.group)
        if custom then
            tip:AddLine("Bag Buddy's rule: " .. ns.RuleText(self.group, view), 1, 1, 1, true)
        end
        if self.items and #self.items > 0 then
            tip:AddLine((open[self.group] and "Click to hide your items." or "Click to see your items.")
                .. " Right-click to move it in the sort.", 0.6, 0.6, 0.6, true)
        else
            tip:AddLine("You have none of these now. Right-click to move it in the sort.", 0.6, 0.6, 0.6, true)
        end
    end)
    return row
end

local function FillRow(row, key, items, profs)
    local g = ns.GROUP[key]
    row.group, row.items = key, items
    if items[1] and items[1].icon then row.icon:SetTexture(items[1].icon) else SetIcon(row.icon, GROUP_ICON[key] or "INV_Misc_QuestionMark") end
    row.name:SetText(g.label)
    row.count:SetText(#items > 0 and (#items == 1 and "1 of yours" or (#items .. " of yours")) or "")
    row.line:SetText(RuleLine(key, profs))
    local expandable = #items > 0
    row.arrow:SetShown(expandable)
    if expandable then
        local atlas = open[key] and "Options_ListExpand_Down" or "Options_ListExpand_Right"
        if not ns.SetAtlas(row.arrow, atlas) then
            row.arrow:SetTexture(open[key] and "Interface\\Buttons\\UI-MinusButton-Up" or "Interface\\Buttons\\UI-PlusButton-Up")
        end
    end
    row.selected:SetShown(open[key] and expandable or false)
    if row.choice then
        local _, custom = ChoiceText(key)
        if row.choice.GenerateMenu then row.choice:GenerateMenu() end
        local text = row.choice.Text
        if text and text.SetTextColor then
            if custom then text:SetTextColor(1, 0.82, 0) else text:SetTextColor(1, 1, 1) end
        end
    end
end

-- one of your items in an open group: where it goes in the loadout shown; click for an exception
local function ItemLine()
    local row = ns.UI.Row(window.content, ITEM_H)
    row.item = ns.UI.ItemIcon(row, 20)
    row.item:SetPoint("LEFT", 56, 0)
    row.item:EnableMouse(false)
    row.name = ns.UI.Text(row, "GameFontHighlightSmall")
    row.name:SetPoint("LEFT", row.item, "RIGHT", 8, 0)
    row.name:SetWidth(window.listWidth - 84 - CHOICE_W - 16)
    row.where = ns.UI.Text(row, "GameFontHighlightSmall")
    row.where:SetPoint("RIGHT", -12, 0)
    row.where:SetJustifyH("RIGHT")
    row:SetScript("OnClick", function(self)
        local it = self.data
        if it then ns.RulePopup(it.itemID, it.group) end
    end)
    ns.UI.Tooltip(row, function(tip, self)
        local it = self.data
        if not it then return end
        if it.link then tip:SetHyperlink(it.link) else tip:SetItemByID(it.itemID) end
        local m = it.modes[view]
        if m and m.entry.reason and m.entry.reason ~= "" then
            tip:AddLine(" ")
            tip:AddLine(LoadoutLabel(view) .. ": " .. PlaceText(Kind(m.entry)), 1, 0.82, 0)
            tip:AddLine(m.entry.reason, 1, 1, 1, true)
        end
        tip:AddLine(ns.db.exceptions[it.itemID] and "Your exception. Click to change."
            or "Click to choose its place yourself.", 0.6, 0.6, 0.6, true)
    end)
    return row
end

local function FillItem(row, it)
    row.data = it
    local e = it.modes[view].entry
    ns.UI.SetItem(row.item, it.icon, e.quality, nil)
    row.name:SetText(ns.UI.ItemName(it.itemID, e.quality, it.name))
    local kind = Kind(e)
    row.where:SetText(Colored(kind) .. (ns.PlaceChoice(it.itemID, view) and " |cff9d9d9d(exception)|r" or ""))
end

-- the first row: the bag space Pack Bags leaves empty in this loadout
local function FreeRow()
    local row = window.freeRow
    if not row then
        row = ns.UI.Row(window.content, ROW_H)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(28, 28)
        row.icon:SetPoint("LEFT", 20, 0)
        row.icon:SetTexture("Interface\\PaperDoll\\UI-Backpack-EmptySlot")
        row.name = ns.UI.Text(row, "GameFontNormal")
        row.name:SetPoint("TOPLEFT", 56, -7)
        row.name:SetText("Free bag space")
        row.line = ns.UI.Text(row, "GameFontHighlightSmall")
        row.line:SetTextColor(0.8, 0.8, 0.8)
        row.line:SetPoint("TOPLEFT", 56, -23)
        row.choice = Choice(row, function(_, root)
            for _, p in ipairs(FREE_STEPS) do
                local slots, total = ns.KeptSlots(p)
                root:CreateRadio(p .. "%  (" .. slots .. " of " .. total .. " slots)",
                    function() return ns.FreePercent(view) == p end,
                    function() ns.SetFreePercent(p, view) end)
            end
        end, function()
            local slots = ns.KeptSlots(ns.FreePercent(view))
            return ns.FreePercent(view) .. "%  (" .. slots .. " slots)"
        end)
        window.freeRow = row
    end
    local slots, total = ns.KeptSlots(ns.FreePercent(view))
    row.line:SetText("Pack Bags leaves " .. slots .. " of your " .. total .. " slots empty.")
    if row.choice and row.choice.GenerateMenu then row.choice:GenerateMenu() end
    return row
end

---------------------------------------------------------------------------
-- Refresh
---------------------------------------------------------------------------

local function Matches(text, search) return search == "" or (text or ""):lower():find(search, 1, true) ~= nil end

function ns.RefreshItems()
    if not (window and window:IsShown()) then return end
    view = view or ns.LoadoutMode()
    local list = Collect()
    local search = (window.search:GetText() or ""):lower()
    local profs = ns.Professions()
    -- your items by group, in the loadout shown
    local byGroup = {}
    for _, item in ipairs(list) do
        local m = item.modes[view]
        if m then
            local group = m.entry.group or "other"
            byGroup[group] = byGroup[group] or {}
            table.insert(byGroup[group], item)
        end
    end
    -- every group in the order your bags are sorted (junk last), with a section title where the
    -- kind changes
    local order = {}
    for _, key in ipairs(ns.GroupList()) do
        if key ~= "junk" then table.insert(order, key) end
    end
    table.insert(order, "junk")
    local discard = ns.DiscardSet()
    local frames, rows, lines, heads = {}, 0, 0, 0
    if search == "" and ns.HasFreeSpace(view) then
        table.insert(frames, FreeRow())
    elseif window.freeRow then
        window.freeRow:Hide()
    end
    local section
    for i, key in ipairs(order) do
        local g = ns.GROUP[key]
        local items = byGroup[key] or {}
        ns.SortAsBags(items, function(item) return item.modes[view].entry end, discard)
        -- searching: the group by its name, or by the items of yours that match (shown open)
        local shown, found = items, nil
        if search ~= "" and not Matches(g.label, search) then
            found = {}
            for _, item in ipairs(items) do
                if Matches(item.name, search) then table.insert(found, item) end
            end
            shown = found
        end
        if search == "" or Matches(g.label, search) or #found > 0 then
            if g.sort ~= section and search == "" then
                section = g.sort
                heads = heads + 1
                local h = window.heads:Get(heads)
                h:Set(SECTION[g.sort] or "")
                table.insert(frames, h)
            end
            rows = rows + 1
            local row = window.rows:Get(rows)
            row.neighbour = { [-1] = order[i - 1], [1] = order[i + 1] ~= "junk" and order[i + 1] or nil }
            FillRow(row, key, items, profs)
            table.insert(frames, row)
            if open[key] or (found and #found > 0) then
                for _, item in ipairs(shown) do
                    lines = lines + 1
                    local line = window.lines:Get(lines)
                    FillItem(line, item)
                    table.insert(frames, line)
                end
            end
        end
    end
    window.rows:HideFrom(rows + 1)
    window.lines:HideFrom(lines + 1)
    window.heads:HideFrom(heads + 1)
    ns.UI.Stack(window.content, frames)
    window.empty:SetShown(#frames == 0)
    window.empty:SetText("Nothing matches your search.")

    local rules, exceptions = ns.RuleCount(), 0
    for _ in pairs(ns.db.exceptions) do exceptions = exceptions + 1 end
    local parts = {}
    if rules > 0 then table.insert(parts, rules == 1 and "1 rule of yours" or (rules .. " rules of yours")) end
    if exceptions > 0 then
        table.insert(parts, exceptions == 1 and "1 item exception" or (exceptions .. " item exceptions"))
    end
    window.status:SetText(#parts > 0 and table.concat(parts, ", ") or "Bag Buddy's rules for everything.")
    window.reset:SetShown(rules > 0)
    if window.loadout and window.loadout.GenerateMenu then window.loadout:GenerateMenu() end
end

local function CreateItemsWindow()
    local f = ns.CreateWindow("BagBuddyItemsWindow", "Bag Buddy", "items")
    window = f
    f.rows = ns.UI.Pool(RuleRow)
    f.lines = ns.UI.Pool(ItemLine)
    f.heads = ns.UI.Pool(function() return ns.UI.SectionHeader(f.content) end)

    local search = CreateFrame("EditBox", nil, f.toolbar, "SearchBoxTemplate")
    search:SetSize(180, 20)
    search:SetPoint("LEFT", 8, 0)
    search:SetScript("OnTextChanged", function(self)
        if SearchBoxTemplate_OnTextChanged then SearchBoxTemplate_OnTextChanged(self) end
        ns.RefreshItems()
    end)
    f.search = search

    -- the loadout shown (not the one in use: that is chosen on the bags)
    f.loadout = ns.UI.Dropdown(f.toolbar, 170, function(_, root)
        for _, l in ipairs(ns.LOADOUTS) do
            root:CreateRadio(ns.LoadoutText(l), function() return view == l.key end, function()
                view = l.key
                ns.RefreshItems()
            end)
        end
    end, function()
        for _, l in ipairs(ns.LOADOUTS) do
            if l.key == view then return ns.LoadoutText(l) end
        end
        return ""
    end)
    if f.loadout then
        f.loadout:SetPoint("RIGHT", -4, 0)
        local label = ns.UI.Text(f.toolbar, "GameFontNormalSmall")
        label:SetPoint("RIGHT", f.loadout, "LEFT", -8, 0)
        label:SetText("Rules for")
    end

    f.reset = ns.UI.Button(f.footer, "Reset to automatic", 150, 22)
    f.reset:SetPoint("RIGHT", 0, 0)
    f.reset:SetScript("OnClick", function()
        if StaticPopup_Show then StaticPopup_Show("BAGBUDDY_RESET_RULES") else ns.ResetRules() end
    end)
    ns.UI.Tooltip(f.reset, { "Reset to automatic",
        "Every group back to Bag Buddy's rules and amounts. Your item exceptions stay." })

    f:SetScript("OnShow", function()
        view = ns.LoadoutMode()
        ns.RefreshItems()
    end)
    return f
end

StaticPopupDialogs["BAGBUDDY_RESET_RULES"] = {
    text = "Put every group back to Bag Buddy's rules? Your item exceptions stay.",
    button1 = YES or "Yes",
    button2 = NO or "No",
    OnAccept = function() ns.ResetRules() end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
}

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
