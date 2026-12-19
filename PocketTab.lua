--[[
Bag Buddy - the pockets (full mode): the right side of live and remembered Bank Buddy.
Side tabs down the window's right edge switch between the kinds (each its own icon and colour); the
list starts with the kind's line of what it is for, then its pockets. Each list has a name,
loadouts, one drop area and its contents.
]]

local ADDON, ns = ...

local panels = {}   -- every place that shows the pockets (Bank Buddy's right side)
local DROP_H_BIG = 46
local INTRO_H, HEADER_H, ROW_H, DROP_H = 46, 30, 26, 26   -- (owner, 2026-12-19: the drop area is one slim strip)

local function CountItems(owner)
    local counts = {}
    if owner == ns.CharKey() then
        return function(itemID)
            if counts[itemID] == nil then
                local count = (C_Item and C_Item.GetItemCount) and C_Item.GetItemCount(itemID, true)
                    or (GetItemCount and GetItemCount(itemID, true))
                counts[itemID] = tonumber(count) or false
            end
            return counts[itemID] or nil
        end
    end
    local bags = ns.db.bags and ns.db.bags[owner]
    local bank = ns.db.bank and ns.db.bank[owner]
    if not (bags and bank) then return function() return nil end end
    for _, list in ipairs({ bags, bank }) do
        for _, item in ipairs(list) do
            if item.itemID then
                if type(item.count) ~= "number" then
                    counts[item.itemID] = false
                elseif counts[item.itemID] ~= false then
                    counts[item.itemID] = (counts[item.itemID] or 0) + item.count
                end
            end
        end
    end
    return function(itemID)
        if counts[itemID] == false then return nil end
        return counts[itemID] or 0
    end
end

-- the item on the cursor, taken back to where it came from
local function CursorItem()
    local what, itemID, link = GetCursorInfo()
    if what ~= "item" or not itemID then return nil end
    ClearCursor()
    return itemID, link
end

---------------------------------------------------------------------------
-- The pieces of the list
---------------------------------------------------------------------------

local function Intro(parent)
    local f = CreateFrame("Frame", nil, parent)
    f.height = INTRO_H
    f:SetHeight(f.height)
    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetSize(34, 34)
    f.icon:SetPoint("LEFT", 6, 0)
    f.name = ns.UI.Text(f, "GameFontNormalLarge")
    f.name:SetPoint("TOPLEFT", f.icon, "TOPRIGHT", 10, -1)
    -- (owner, 0.1.248: the whole line, never cut with "...": it wraps, and the intro grows with it)
    f.about = ns.UI.Text(f, "GameFontHighlight")
    f.about:SetPoint("TOPLEFT", f.name, "BOTTOMLEFT", 0, -3)
    f.about:SetWordWrap(true)
    if f.about.SetMaxLines then f.about:SetMaxLines(0) end
    return f
end

local Refresh    -- (below)
local Badge      -- (below)

local function PanelRequest(panel, p, anchor)
    local owner, active = ns.PocketOwner(p), ns.CharKey()
    local stamp = panel and panel.pocketEpoch
    return function()
        return panel and panel:IsVisible() and panel.pocketEpoch == stamp
            and ns.CharKey() == active and (panel.characterKey or active) == owner
            and ns.PocketExists(p, owner) and (not anchor or (anchor:IsVisible() and anchor.pocket == p))
    end
end

local function ArrowButton(parent, way, point, rel, relPoint, x, y)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(14, 14)
    b:SetPoint(point, rel, relPoint, x, y or 0)
    local name = way == "up" and "UI-ScrollBar-ScrollUpButton" or "UI-ScrollBar-ScrollDownButton"
    b:SetNormalTexture("Interface\\Buttons\\" .. name .. "-Up")
    b:SetPushedTexture("Interface\\Buttons\\" .. name .. "-Down")
    b:SetHighlightTexture("Interface\\Buttons\\" .. name .. "-Highlight", "ADD")
    return b
end

local function Header(parent)
    local h = CreateFrame("Button", nil, parent)
    h.height = HEADER_H
    h:SetHeight(h.height)
    h:RegisterForClicks()   -- (owner, 0.1.291: no menu; the name and the X do it)
    -- (owner, 2026-12-19) the header, its controls and its drop strip are one unit: a dark card, its edge
    -- tinted in the list's colour
    h.card = h:CreateTexture(nil, "BACKGROUND")
    h.card:SetPoint("TOPLEFT", 0, -2)
    h.card:SetPoint("BOTTOMRIGHT", 0, 4)
    h.card:SetColorTexture(0, 0, 0, 0.32)
    h.rim = h:CreateTexture(nil, "BACKGROUND", nil, 1)
    h.rim:SetPoint("TOPLEFT", h.card, "TOPLEFT", 0, 0)
    h.rim:SetPoint("BOTTOMLEFT", h.card, "BOTTOMLEFT", 0, 0)
    h.rim:SetWidth(3)
    h.rim:SetColorTexture(1, 1, 1, 0.8)
    h.icon = h:CreateTexture(nil, "ARTWORK")
    h.icon:SetSize(22, 22)
    h.icon:SetPoint("TOPLEFT", 32, -5)
    h.name = ns.UI.Text(h, "GameFontNormal")
    h.name:SetPoint("LEFT", h.icon, "RIGHT", 6, 0)
    h.owner = ns.UI.Text(h, "GameFontDisableSmall")
    h.owner:SetWidth(52)
    h.owner:SetText("Carry list")
    -- (owner, 0.1.291: the "..." menu is gone) a click on the name renames, the X deletes
    h.rename = CreateFrame("Button", nil, h)
    h.rename:SetPoint("TOPLEFT", h.name, "TOPLEFT", -2, 3)
    h.rename:SetPoint("BOTTOMRIGHT", h.name, "BOTTOMRIGHT", 2, -3)
    h.rename:SetHighlightTexture("Interface\\Buttons\\UI-Listbox-Highlight2", "ADD")
    h.rename:SetScript("OnClick", function()
        local p = h.pocket
        if p and not p.fixed then
            local request = { pocket = p, valid = PanelRequest(h.panel, p, h) }
            StaticPopup_Show("BAGBUDDY_RENAME_POCKET", nil, nil, request)
        end
    end)
    h.edit = CreateFrame("Button", nil, h)
    h.edit:SetSize(16, 16)
    h.edit:SetPoint("TOPRIGHT", -8, -8)
    h.edit:SetNormalTexture("Interface\\Buttons\\UI-StopButton")
    h.edit:SetHighlightTexture("Interface\\Buttons\\UI-StopButton", "ADD")
    h.edit:SetScript("OnClick", function()
        local p = h.pocket
        if p and not p.fixed then
            local request = { pocket = p, valid = PanelRequest(h.panel, p, h) }
            StaticPopup_Show("BAGBUDDY_DISSOLVE_POCKET", p.name, nil, request)
        end
    end)
    ns.UI.Tooltip(h.edit, { "Delete the list", "Its items stay where they are; Bag Buddy decides for them again." })
    -- (owner, 2026-12-19) from the left: fold, up and down (the order of the lists is the order of the bags);
    -- the right edge only deletes
    h.fold = CreateFrame("Button", nil, h)
    h.fold:SetSize(16, 16)
    h.fold:SetPoint("TOPLEFT", 10, -8)
    h.fold:SetHighlightTexture("Interface\\Buttons\\UI-PlusButton-Hilight", "ADD")
    h.fold:SetScript("OnClick", function()
        local p = h.pocket
        if p then p.collapsed = not p.collapsed or nil ns.RefreshPockets() end
    end)
    ns.UI.Tooltip(h.fold, function(tip)
        tip:SetText(h.pocket and h.pocket.collapsed and "Open the list" or "Fold the list")
    end)
    -- (the second row: the arrows, then the drop strip)
    h.up = ArrowButton(h, "up", "BOTTOMLEFT", h, "BOTTOMLEFT", 8, 9)
    h.down = ArrowButton(h, "down", "LEFT", h.up, "RIGHT", 0)
    h.up:SetScript("OnClick", function() if h.pocket then ns.MovePocket(h.pocket, -1) end end)
    h.down:SetScript("OnClick", function() if h.pocket then ns.MovePocket(h.pocket, 1) end end)
    ns.UI.Tooltip(h.up, { "Earlier in your bags" })
    ns.UI.Tooltip(h.down, { "Later in your bags" })
    -- the loadouts it lives in: lit icons, a click switches one
    h.loadouts = {}
    local previous
    for i = #ns.LOADOUTS, 1, -1 do
        local l = ns.LOADOUTS[i]
        local b = CreateFrame("Button", nil, h)
        b:SetSize(20, 20)
        b:SetPoint("RIGHT", previous or h.edit, "LEFT", previous and -4 or -10, 0)
        b.tex = b:CreateTexture(nil, "ARTWORK")
        b.tex:SetAllPoints()
        b.tex:SetTexture(l.icon)
        b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
        b:SetScript("OnClick", function()
            local p = h.pocket
            if p then ns.SetPocketLive(p, l.key, not p.live[l.key]) end
        end)
        ns.UI.Tooltip(b, function(tip)
            local p = h.pocket
            if not p then return end
            tip:SetText(ns.LoadoutText(l))
            -- (owner, 0.1.322: lists for the bags and the bank are usually each other's mirror) a
            -- Carry list says both sides: lit = in your bags, unlit = in the bank
            local on = p.live[l.key]
            if p.kind == "pouch" then
                tip:AddLine(on and "In your bags in this loadout. Click: in the bank."
                    or "In the bank in this loadout. Click: in your bags.", 1, 1, 1, true)
            else
                tip:AddLine(on and "On for this loadout. Click: off."
                    or "Off for this loadout: Bag Buddy decides. Click: on.", 1, 1, 1, true)
            end
            ns.UI.Tooltip(h.rename, function(tip)
                if h.pocket then
                    tip:SetText(h.pocket.name)
                    tip:AddLine(h.mirror and "Carry list. Edit it on the Carry page."
                        or "Click to rename the list.", 1, 1, 1, true)
                end
            end)
            ns.UI.Tooltip(h, function(tip)
                if h.pocket then
                    tip:SetText(h.pocket.name)
                    if h.mirror then tip:AddLine("Carry list. Edit it on the Carry page.", 1, 1, 1, true) end
                end
            end)
        end)
        b.key = l.key
        h.loadouts[i] = b
        previous = b
    end
    return h
end

-- (owner, 0.1.288: a Send list should say who gets it) under a Send list's name: whom it goes to,
-- each with class icon, colour and level; a click picks
local function Recipients(parent)
    local r = ns.UI.Row(parent, 26)
    r.label = ns.UI.Text(r, "GameFontNormalSmall")
    r.label:SetPoint("TOPLEFT", 30, -6)
    r.label:SetText("Goes to")
    r.names = ns.UI.Text(r, "GameFontHighlight")
    r.names:SetPoint("TOPLEFT", r.label, "TOPRIGHT", 8, 1)
    r.names:SetPoint("RIGHT", -8, 0)
    r.names:SetWordWrap(true)
    if r.names.SetNonSpaceWrap then r.names:SetNonSpaceWrap(true) end
    if r.names.SetMaxLines then r.names:SetMaxLines(0) end
    r.note = ns.UI.Text(r, "GameFontDisableSmall")
    r.note:SetPoint("TOPLEFT", r.names, "BOTTOMLEFT", 0, -3)
    if r.RegisterForClicks then r:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
    local function Pick(self)
        if self.pocket then ns.PickRecipients(self, self.pocket, PanelRequest(self.panel, self.pocket, self)) end
    end
    r:SetScript("OnClick", Pick)
    -- (owner, 2026-12-19) a button to choose whom, not a line to guess a click on
    r.choose = ns.UI.Button(r, "Choose who", 96, 22)
    r.choose:SetPoint("TOPRIGHT", -8, -4)
    r.choose:SetScript("OnClick", function() Pick(r) end)
    r.names:ClearAllPoints()
    r.names:SetPoint("TOPLEFT", r.label, "TOPRIGHT", 8, 1)
    r.names:SetPoint("RIGHT", r.choose, "LEFT", -8, 0)
    function r:Fill(p)
        self.pocket = p
        local to = {}
        for _, key in ipairs(ns.PocketRecipients(p)) do table.insert(to, ns.RecipientText(key)) end
        if #to == 0 then
            self.names:SetText("|cffff9a3cNo one yet.|r")
            self.note:SetText("Until then it waits in the bank.")
        else
            self.names:SetText(table.concat(to, "\n"))
            self.note:SetText(#to > 1 and "They take turns: each gets a share." or "")
        end
        local h = 12 + (tonumber((self.names:GetStringHeight())) or 14)
        if self.note:GetText() ~= "" then h = h + 3 + (tonumber((self.note:GetStringHeight())) or 10) end
        self.choose:SetText(#to == 0 and "Choose who" or "Change")
        self.height = math.max(h + 4, 30)
        self:SetHeight(self.height)
    end
    return r
end

-- (owner, 0.1.303) dragging a row onto another list's drop slot: the row's picture follows the
-- mouse; on release the drop area under it takes it (ns.PocketMove).
local slots = {}
local dragging, ghost

local function Ghost()
    if ghost then return ghost end
    ghost = CreateFrame("Frame", nil, UIParent)
    ghost:SetSize(28, 28)
    ghost:SetFrameStrata("TOOLTIP")
    ghost.icon = ghost:CreateTexture(nil, "ARTWORK")
    ghost.icon:SetAllPoints()
    ghost:SetScript("OnUpdate", function(self)
        local x, y = GetCursorPosition()
        local scale = UIParent:GetEffectiveScale()
        self:ClearAllPoints()
        self:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x / scale + 8, y / scale - 8)
    end)
    ghost:Hide()
    return ghost
end

local function Fits() return dragging ~= nil end

function ns.ChoosePocketContent(anchor, pocket, itemID, from, valid, link, after)
    if valid and not valid() then return end
    local owner, active = ns.PocketOwner(pocket), ns.CharKey()
    local function Current()
        return ns.CharKey() == active and ns.PocketExists(pocket, owner) and (not valid or valid())
            and (not from or ns.PocketExists(from, owner))
    end
    if not Current() then return end
    if not (MenuUtil and MenuUtil.CreateContextMenu) then
        ns.Print("the item and category menu is unavailable; nothing was added.")
        return
    end
    MenuUtil.CreateContextMenu(anchor, function(_, root)
        local function Choose(group)
            if not Current() then ns.Print("the item view changed; nothing was added.") return end
            if from then
                if not ns.PocketMove(from, pocket, { itemID = itemID, link = link }, group ~= nil, group) then
                    ns.Print("the list changed; nothing was moved.")
                    return
                end
            elseif group then
                ns.PocketAddGroup(pocket, group)
            else
                ns.PocketAdd(pocket, itemID)
            end
            if after then after() end
        end
        local facts = ns.Facts(itemID, link)
        local name = facts and facts.name or ("item " .. itemID)
        -- (owner, 0.1.361) one system: the item, Bag Buddy's category and its broader one, then for
        -- gear the game's gear type and filters, and the roles you tagged (ns.PocketChoices)
        local subName
        if C_Item and C_Item.GetItemInfoInstant then
            local _, _, sub = C_Item.GetItemInfoInstant(link or itemID)
            subName = sub
        end
        local saved = ns.db.chars and ns.db.chars[owner]
        local tags = ns.db.gearRoles and ns.db.gearRoles[owner]
        local choices = ns.PocketChoices({ name = name, facts = facts, subName = subName,
            group = owner == active and ns.GroupOf(itemID, link) or nil,
            tool = ns.IsTool and ns.IsTool(itemID, facts), roles = tags and tags[itemID] })
        local function All(label) return "All " .. label:lower() end
        root:CreateTitle(name)
        root:CreateButton("All variants of " .. name, function() Choose(nil) end)
        if not (facts and facts.classID) then
            root:CreateTitle("Item details are not loaded yet: try again in a moment.")
            return
        end
        if #choices.categories > 0 then
            root:CreateDivider()
            root:CreateTitle("Bag Buddy category")
            for _, c in ipairs(choices.categories) do
                local key = c.key
                local b = root:CreateButton(All(c.label), function() Choose(key) end)
                if c.broad and b and b.SetTooltip then
                    local children = c.children
                    b:SetTooltip(function(tip)
                        tip:SetText(c.label)
                        tip:AddLine("Includes: " .. table.concat(children, ", ") .. ".", 1, 1, 1, true)
                    end)
                end
            end
        end
        if not choices.gear then return end
        root:CreateDivider()
        root:CreateTitle("Gear type")
        for _, c in ipairs(choices.gearType) do
            local key = c.key
            root:CreateButton(All(c.label), function() Choose(key) end)
        end
        local filters = root:CreateButton("Gear filters")
        if filters then
            filters:CreateTitle("For this item; a filter applies to all matching gear.")
            local ctx = owner == active and ns.Context() or {
                gearFacts = true, gearClass = saved and saved.class, gearLevel = saved and saved.level,
                gearTags = tags,
            }
            for _, rule in ipairs(ns.GEAR_POCKET_RULES) do
                local key = rule.key
                if not key:match("^gear:role:") then
                    local matches = ns.GearPocketRuleMatches(key, itemID, facts, ctx, link)
                    local status = matches == nil and "|cff999999(not known yet)|r"
                        or (matches and "|cff66dd66(matches)|r" or "|cff999999(does not match)|r")
                    filters:CreateButton(rule.label .. " " .. status, function() Choose(key) end)
                end
            end
        end
        if #choices.roles > 0 then
            root:CreateDivider()
            root:CreateTitle("Your role tags")
            for _, r in ipairs(choices.roles) do
                local key = r.key
                root:CreateButton("Gear you tagged " .. r.label, function() Choose(key) end)
            end
        end
    end)
end

-- (owner, 0.1.408) a Carry list's category: all of it, or a number of bag slots of the best (the
-- number is a rule, not a move: the items stay where they are until you pack)
function ns.PocketAmountMenu(anchor, p, group, valid)
    local g = group and ns.GROUP[group]
    if not (p and p.kind == "pouch" and g and g.amount) then return end
    if valid and not valid() then return end
    if not (MenuUtil and MenuUtil.CreateContextMenu) then
        ns.Print("the menu is unavailable; nothing was changed.")
        return
    end
    local owner, active = ns.PocketOwner(p), ns.CharKey()
    local each = g.amount == "each"
    local function Set(slots)
        if ns.CharKey() ~= active or not ns.PocketExists(p, owner) or (valid and not valid()) then
            ns.Print("the list changed; nothing was changed.")
            return
        end
        ns.PocketSetAmount(p, group, slots)
    end
    MenuUtil.CreateContextMenu(anchor, function(_, root)
        root:CreateTitle(g.label)
        root:CreateRadio("All of it", function() return p.groups[group] == true end, function() Set("all") end)
        for _, n in ipairs(ns.POCKET_AMOUNTS) do
            local slots = n
            root:CreateRadio(ns.AmountWord(slots, each),
                function() return p.amounts ~= nil and p.amounts[group] == slots end,
                function() Set(slots) end)
        end
    end)
end

local function LightSlots(on)
    for _, slot in ipairs(slots) do
        if slot:IsVisible() then
            if on and Fits(slot) then slot:LockHighlight() else slot:UnlockHighlight() end
            slot:SetAlpha((on and not Fits(slot)) and 0.35 or 1)
        end
    end
end

local function DragStart(row)
    if not (row.pocket and row.content) then return end
    -- (slots of a category belong to their list: only an item or a whole category moves)
    local reorderOnly = row.content.amount ~= nil
    dragging = { from = row.pocket, content = row.content, row = row, reorderOnly = reorderOnly,
        valid = PanelRequest(row.panel, row.pocket, row) }
    GameTooltip:Hide()
    local g = Ghost()
    g.icon:SetTexture(row.content.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
    g:Show()
    if not reorderOnly then LightSlots(true) end
end

local function CancelDrag()
    LightSlots(false)
    dragging = nil
    if ghost then ghost:Hide() end
end

local function DragStop()
    if not dragging then return end
    local drag = dragging
    CancelDrag()
    if not drag.valid() or drag.row.content ~= drag.content then return end
    -- (owner, 2026-12-19) dropped on another row of the same list: it takes that row's place in the order
    local rows = drag.row.panel and drag.row.panel.rows and drag.row.panel.rows.frames
    for _, other in ipairs(rows or {}) do
        if drag.from.kind == "pouch" and other ~= drag.row and other.shown and other.pocket == drag.from and other.content
            and other:IsMouseOver() then
            ns.PocketReorder(drag.from, drag.content.key, other.content.key)
            return
        end
    end
    if drag.reorderOnly then return end
    for _, slot in ipairs(slots) do
        local to = slot:GetParent().pocket
        if slot:IsVisible() and slot:IsMouseOver() and to then
            local validTarget = PanelRequest(slot:GetParent().panel, to, slot:GetParent())
            local function Valid()
                return drag.valid() and drag.row.content == drag.content and validTarget()
            end
            if not Valid() then return end
            if drag.content.group then
                ns.PocketMove(drag.from, to, drag.content, true)
            else
                ns.ChoosePocketContent(slot, to, drag.content.itemID, drag.from, Valid, drag.content.link)
            end
            return
        end
    end
end

-- (owner, 0.1.408) a Carry list's category as slots: the number small in the picture's corner, the
-- words in the row; a click picks all of it or a number of slots
local function SlotsText(n) return n == 1 and "1 bag slot" or (n .. " bag slots") end

local function AmountLine(c)
    local g = ns.GROUP[c.group]
    if g and g.amount == "each" then return SlotsText(c.amount) .. " of each item of this category." end
    return "The best items of this category, in " .. SlotsText(c.amount) .. "."
end

local function CanAsk(p, c)
    local g = c and c.group and ns.GROUP[c.group]
    return p ~= nil and p.kind == "pouch" and g ~= nil and g.amount ~= nil
end

local function Row(parent, narrow)
    local row = ns.UI.Row(parent, ROW_H)
    row.narrow = narrow
    row.item = ns.UI.ItemIcon(row, 22)
    row.item:SetPoint("LEFT", 34, 0)
    row:Track(row.item)
    row.name = ns.UI.Text(row, "GameFontHighlight")
    row.name:SetPoint("LEFT", row.item, "RIGHT", 8, 0)
    row.have = ns.UI.Text(row, "GameFontDisableSmall")
    row.have:SetJustifyH("RIGHT")
    row.have:SetWidth(narrow and 55 or 80)
    row.have:SetPoint("RIGHT", -34, 0)
    row.name:SetPoint("RIGHT", row.have, "LEFT", -6, 0)
    row.remove = CreateFrame("Button", nil, row)
    row.remove:SetSize(16, 16)
    row.remove:SetPoint("RIGHT", -8, 0)
    row.remove:SetNormalTexture("Interface\\Buttons\\UI-StopButton")
    row.remove:SetHighlightTexture("Interface\\Buttons\\UI-StopButton", "ADD")
    row:Track(row.remove)
    row.remove:SetScript("OnClick", function()
        local p, c = row.pocket, row.content
        if not (p and c) then return end
        if c.group then ns.PocketRemoveGroup(p, c.group) else ns.PocketRemoveItem(p, c.itemID) end
    end)
    ns.UI.Tooltip(row.remove, { "Take it off the list" })
    -- (owner, 2026-12-19) the order on the list is the order of the bags: up and down
    row.up = ArrowButton(row, "up", "LEFT", row, "LEFT", 2)
    row.down = ArrowButton(row, "down", "LEFT", row.up, "RIGHT", 0)
    row.up:SetScript("OnClick", function()
        if row.pocket and row.content then ns.MovePocketEntry(row.pocket, row.content.key, -1) end
    end)
    row.down:SetScript("OnClick", function()
        if row.pocket and row.content then ns.MovePocketEntry(row.pocket, row.content.key, 1) end
    end)
    ns.UI.Tooltip(row.up, { "Earlier in your bags" })
    ns.UI.Tooltip(row.down, { "Later in your bags" })
    row:Track(row.up)
    row:Track(row.down)
    ns.UI.Tooltip(row, function(tip)
        local c = row.content
        if not c then return end
        tip:SetText(c.label)
        if c.itemID then
            tip:AddLine(row.haveText or "", 1, 1, 1, true)
        elseif c.amount then
            tip:AddLine(AmountLine(c), 1, 1, 1, true)
            tip:AddLine("Click for all of it or another number of slots.", 1, 1, 1, true)
        else
            tip:AddLine("Every matching item of this category.", 1, 1, 1, true)
            if CanAsk(row.pocket, c) then tip:AddLine("Click for a number of bag slots instead.", 1, 1, 1, true) end
        end
    end)
    -- drag it onto another list's slot to move it there
    row:RegisterForDrag("LeftButton")
    row:SetScript("OnDragStart", DragStart)
    row:SetScript("OnDragStop", DragStop)
    row:HookScript("OnHide", function() if dragging and dragging.row == row then CancelDrag() end end)
    row.item:RegisterForDrag("LeftButton")
    row.item:SetScript("OnDragStart", function() DragStart(row) end)
    row.item:SetScript("OnDragStop", DragStop)
    -- a category row (owner, 0.1.242): the picture of an item of it, the rule's note small in the corner
    -- (like a form's icon on a spell)
    row.badge = Badge(row.item, 13)
    ns.UI.Tooltip(row.item, function(tip)
        local c = row.content
        if not c then return end
        if c.itemID then
            tip:SetItemByID(c.itemID)
        else
            tip:SetText(c.label)
            tip:AddLine(c.amount and AmountLine(c) or "Every item of this category.", 1, 1, 1, true)
        end
    end)
    -- a category of a Carry list asks for all of it or a number of slots
    local function Ask()
        local p, c = row.pocket, row.content
        if not CanAsk(p, c) then return end
        ns.PocketAmountMenu(row, p, c.group, PanelRequest(row.panel, p, row))
    end
    row:SetScript("OnClick", Ask)
    row.item:SetScript("OnClick", Ask)
    return row
end

-- a category's picture (owner, 0.1.241: pictures, not words, say which is which): four small items
-- in a square, where an item shows one
local GRID = { "Interface\\Icons\\INV_Potion_51", "Interface\\Icons\\INV_Fabric_Linen_01",
    "Interface\\Icons\\INV_Misc_LeatherScrap_03", "Interface\\Icons\\INV_Misc_Herb_10" }

local function Grid(parent, size, alpha)
    local half = size / 2 - 1
    local t = {}
    for i, icon in ipairs(GRID) do
        local tex = parent:CreateTexture(nil, "ARTWORK", nil, 1)
        tex:SetSize(half, half)
        tex:SetPoint("TOPLEFT", ((i - 1) % 2) * (half + 2), -math.floor((i - 1) / 2) * (half + 2))
        tex:SetTexture(icon)
        tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        tex:SetAlpha(alpha or 1)
        t[i] = tex
    end
    return t
end
ns.PocketGrid = Grid

-- "a whole category": the rule's note, small in the bottom right corner of a picture
Badge = function(parent, size)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(size, size)
    f:SetPoint("BOTTOMRIGHT", 3, -3)
    f:SetFrameLevel(parent:GetFrameLevel() + 3)
    local edge = f:CreateTexture(nil, "ARTWORK")
    edge:SetPoint("TOPLEFT", -1, 1)
    edge:SetPoint("BOTTOMRIGHT", 1, -1)
    edge:SetColorTexture(0, 0, 0, 1)
    local icon = f:CreateTexture(nil, "OVERLAY")
    icon:SetAllPoints()
    icon:SetTexture("Interface\\Icons\\INV_Misc_Note_01")
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    return f
end

-- One drop area for an item or an existing category.
local function Slot(parent, title, sub)
    local b = CreateFrame("Button", nil, parent)
    b:SetHeight(20)
    b:SetPoint("RIGHT", parent, "RIGHT", -8, 0)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints()
    b.bg:SetColorTexture(0, 0, 0, 0.5)
    local one = b:CreateTexture(nil, "ARTWORK", nil, 1)
    b.one = one
    one:SetSize(16, 16)
    one:SetPoint("LEFT", 3, 0)
    one:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
    one:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    one:SetAlpha(0.55)
    b.border = b:CreateTexture(nil, "OVERLAY")
    b.border:SetSize(22, 22)
    b.border:SetPoint("LEFT", 0, 0)
    b.border:SetTexture("Interface\\Common\\WhiteIconFrame")
    b:SetHighlightTexture("Interface\\Buttons\\UI-Listbox-Highlight2", "ADD")
    b.title = ns.UI.Text(b, "GameFontHighlight")
    b.title:SetPoint("LEFT", b, "LEFT", 30, 0)
    b.title:SetPoint("RIGHT", b, "RIGHT", -4, 0)
    b.title:SetJustifyH("LEFT")
    b.title:SetText(title)
    b.sub = ns.UI.Text(b, "GameFontDisableSmall")
    b.sub:SetPoint("RIGHT", b, "RIGHT", -6, 0)
    b.sub:SetText("")   -- (the tooltip says the rest)
    -- (owner, 2026-12-19) Bank and Sell have no categories to choose from: the big drop area stays there
    function b:SetBig(big)
        self:SetHeight(big and 36 or 20)
        self.one:SetSize(big and 28 or 16, big and 28 or 16)
        self.one:SetPoint("LEFT", big and 4 or 3, 0)
        self.border:SetSize(big and 40 or 22, big and 40 or 22)
        self.border:SetPoint("LEFT", big and -2 or 0, 0)
        self.title:ClearAllPoints()
        if big then
            self.title:SetPoint("TOPLEFT", self, "TOPLEFT", 46, -2)
            self.title:SetPoint("TOPRIGHT", self, "TOPRIGHT", -4, -2)
            self.sub:ClearAllPoints()
            self.sub:SetPoint("TOPLEFT", self.title, "BOTTOMLEFT", 0, -3)
            self.sub:SetPoint("TOPRIGHT", self.title, "BOTTOMRIGHT", 0, -3)
            self.sub:SetText("Choose an item or category")
        else
            self.title:SetPoint("LEFT", self, "LEFT", 30, 0)
            self.title:SetPoint("RIGHT", self, "RIGHT", -4, 0)
            self.sub:ClearAllPoints()
            self.sub:SetPoint("RIGHT", self, "RIGHT", -6, 0)
            self.sub:SetText("")
        end
    end
    -- the pocket's colour on the frame
    function b:Tint(c)
        self.border:SetVertexColor(c[1], c[2], c[3], 1)
    end
    local function Take()
        local p = parent.pocket
        if not p then return end
        local valid = PanelRequest(parent.panel, p, parent)
        if not valid() then return end
        local itemID, link = CursorItem()
        if itemID then ns.ChoosePocketContent(b, p, itemID, nil, valid, link) end
    end
    b:SetScript("OnReceiveDrag", Take)
    b:SetScript("OnClick", Take)
    table.insert(slots, b)
    ns.UI.Tooltip(b, { title, "Drop an item, then choose the item itself or a category. A category from another list moves here." })
    return b
end

local function Drop(parent, narrow)
    local f = CreateFrame("Frame", nil, parent)
    f.height = DROP_H
    f:SetHeight(f.height)
    f.item = Slot(f, "Drop an item here", "")
    f.item:SetPoint("LEFT", narrow and 8 or 28, 0)
    return f
end

---------------------------------------------------------------------------
-- The menu of a pocket, and its popups
---------------------------------------------------------------------------

-- a new pocket asks for its name first (owner, 0.1.239); make(name) makes it. Okay waits for a name
local making

local function Box(dialog)
    return dialog.editBox or dialog.EditBox or (dialog.GetEditBox and dialog:GetEditBox())
end

local function Button1(dialog)
    return dialog.button1 or (dialog.GetButton1 and dialog:GetButton1()) or (dialog.ButtonContainer and dialog.ButtonContainer.Button1)
end

local function Make(name, request)
    name = name and strtrim and strtrim(name) or name
    if not (request and making == request and name and name ~= "") then return false end
    local make = request.done
    making = nil
    make(name)
    return true
end

StaticPopupDialogs["BAGBUDDY_NEW_POCKET"] = {
    text = "Name of the new %s list:",
    button1 = OKAY or "Okay",
    button2 = CANCEL or "Cancel",
    hasEditBox = 1,
    maxLetters = 32,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    OnShow = function(self)
        local box = Box(self)
        if box then box:SetText("") box:SetFocus() end
        local b = Button1(self)
        if b then b:Disable() end
    end,
    OnAccept = function(self)
        local box = Box(self)
        Make(box and box:GetText(), self.data)
    end,
    OnHide = function(self) if making == self.data then making = nil end end,
    EditBoxOnTextChanged = function(self)
        -- (the box's dialog: its parent, or one up in newer clients)
        local parent = self:GetParent()
        local b = Button1(parent) or (parent and parent.GetParent and Button1(parent:GetParent()))
        local text = self:GetText() or ""
        if b then b:SetEnabled((strtrim and strtrim(text) or text) ~= "") end
    end,
    EditBoxOnEnterPressed = function(self)
        local dialog = self:GetParent()
        if Make(self:GetText(), dialog.data) then dialog:Hide() end
    end,
    EditBoxOnEscapePressed = function(self) self:GetParent():Hide() end,
}

-- ask for the name, then make(name)
function ns.AskPocketName(kindKey, make)
    local request = { done = make }
    making = request
    if not StaticPopup_Show("BAGBUDDY_NEW_POCKET", ns.POCKET_KIND[kindKey].label:lower(), nil, request) then
        if making == request then making = nil end
    end
end

StaticPopupDialogs["BAGBUDDY_RENAME_POCKET"] = {
    text = "Name of the list:",
    button1 = OKAY or "Okay",
    button2 = CANCEL or "Cancel",
    hasEditBox = 1,
    maxLetters = 32,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    OnShow = function(self)
        local box = self.editBox or self.EditBox or (self.GetEditBox and self:GetEditBox())
        local request = self.data
        if box and request and request.valid() then
            box:SetText(request.pocket.name or "")
            box:HighlightText()
        end
    end,
    OnAccept = function(self)
        local box = self.editBox or self.EditBox or (self.GetEditBox and self:GetEditBox())
        local request = self.data
        if box and request and request.valid() then ns.RenamePocket(request.pocket, box:GetText()) end
    end,
    EditBoxOnEnterPressed = function(self)
        local dialog = self:GetParent()
        local request = dialog.data
        if request and request.valid() then ns.RenamePocket(request.pocket, self:GetText()) end
        dialog:Hide()
    end,
    EditBoxOnEscapePressed = function(self) self:GetParent():Hide() end,
}

StaticPopupDialogs["BAGBUDDY_DISSOLVE_POCKET"] = {
    text = "Delete the list \"%s\"? Its items stay where they are; Bag Buddy decides for them again.",
    button1 = YES or "Yes",
    button2 = NO or "No",
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    OnAccept = function(self)
        local request = self.data
        if request and request.valid() then ns.DeletePocket(request.pocket) end
    end,
}

-- whom a Send list goes to (owner, 0.1.269: picked when it is made): your other characters, or a
-- friend's name typed in. done(key, name): key is the character key, or the friend's name
StaticPopupDialogs["BAGBUDDY_SEND_TO"] = {}
for k, v in pairs(StaticPopupDialogs["BAGBUDDY_NEW_POCKET"]) do StaticPopupDialogs["BAGBUDDY_SEND_TO"][k] = v end
StaticPopupDialogs["BAGBUDDY_SEND_TO"].text = "Send to (any name):"
-- (owner, 0.1.284) the game's own name suggestions, as on a letter: your characters, friends, guild
if GetAutoCompleteResults and AUTOCOMPLETE_LIST and AUTOCOMPLETE_LIST.MAIL then
    StaticPopupDialogs["BAGBUDDY_SEND_TO"].autoCompleteSource = GetAutoCompleteResults
    StaticPopupDialogs["BAGBUDDY_SEND_TO"].autoCompleteArgs = { AUTOCOMPLETE_LIST.MAIL.include, AUTOCOMPLETE_LIST.MAIL.exclude }
end

-- (owner, 0.1.281) your friends list: { name, class (token), level, online }; what we saw of them is
-- kept (db.friendInfo) for the list's header when they are no longer on it
function ns.Friends()
    local list = {}
    if not (C_FriendList and C_FriendList.GetNumFriends and C_FriendList.GetFriendInfoByIndex) then return list end
    local byName = {}
    for _, names in ipairs({ LOCALIZED_CLASS_NAMES_MALE or {}, LOCALIZED_CLASS_NAMES_FEMALE or {} }) do
        for token, name in pairs(names) do byName[name] = token end
    end
    ns.db.friendInfo = ns.db.friendInfo or {}
    for i = 1, (C_FriendList.GetNumFriends() or 0) do
        local info = C_FriendList.GetFriendInfoByIndex(i)
        if info and info.name then
            local f = { name = info.name, class = byName[info.className or ""], level = info.level,
                online = info.connected }
            if f.class or (f.level or 0) > 0 then
                ns.db.friendInfo[f.name] = { class = f.class, level = (f.level or 0) > 0 and f.level or nil }
            end
            table.insert(list, f)
        end
    end
    -- (owner, 0.1.286: the friends list alone was empty) Battle.net friends playing WoW, by the
    -- character they are on; the ones seen before stay listed (db.bnetSeen), offline
    local listed = {}
    for _, f in ipairs(list) do listed[f.name] = true end
    local me = GetRealmName and GetRealmName()
    ns.db.bnetSeen = ns.db.bnetSeen or {}
    local count = BNGetNumFriends and BNGetNumFriends() or 0
    for i = 1, count do
        local account = C_BattleNet and C_BattleNet.GetFriendAccountInfo and C_BattleNet.GetFriendAccountInfo(i)
        local game = account and account.gameAccountInfo
        if game and game.isOnline and game.characterName and game.characterName ~= ""
            and (not BNET_CLIENT_WOW or game.clientProgram == BNET_CLIENT_WOW)
            and (not WOW_PROJECT_ID or not game.wowProjectID or game.wowProjectID == WOW_PROJECT_ID) then
            local name = game.characterName
            if game.realmName and game.realmName ~= "" and me and game.realmName ~= me then
                name = name .. "-" .. game.realmName:gsub("%s", "")
            end
            ns.db.bnetSeen[name] = { class = byName[game.className or ""], level = game.characterLevel,
                faction = game.factionName }
            if not listed[name] then
                listed[name] = true
                local seen = ns.db.bnetSeen[name]
                table.insert(list, { name = name, class = seen.class, level = seen.level, online = true })
            end
        end
    end
    for name, seen in pairs(ns.db.bnetSeen) do
        if not listed[name] then
            listed[name] = true
            table.insert(list, { name = name, class = seen.class, level = seen.level, online = false })
        end
    end
    for _, f in ipairs(list) do
        if f.class or (f.level or 0) > 0 then
            ns.db.friendInfo[f.name] = { class = f.class, level = (f.level or 0) > 0 and f.level or nil }
        end
    end
    table.sort(list, function(a, b)
        if (a.online and true or false) ~= (b.online and true or false) then return a.online end
        return a.name < b.name
    end)
    return list
end

-- whom a Send list goes to, for menus and headers: class icon, name in class colour, last level seen
function ns.RecipientText(key, short)
    if not key then return "no one yet" end
    local saved = ns.db.chars and ns.db.chars[key]
    local c = saved and { name = saved.name or key, class = saved.class, level = saved.level }
    if not c then
        local seen = ns.db.friendInfo and ns.db.friendInfo[key] or {}
        c = { name = key, class = seen.class, level = seen.level }
    end
    local text = ns.CharText and ns.CharText({ name = c.name, class = c.class }) or c.name
    if c.level and not short then text = text .. " |cff999999" .. (LEVEL or "Level") .. " " .. c.level .. "|r" end
    return text
end

-- the three ways to pick whom (owner, 0.1.281): your characters, your friends list, any name.
-- add(text, key, name) adds one entry; asks for a typed name via done
local function RecipientEntries(root, add, done, more, owner, current)
    local others = ns.OtherCharacters()
    owner = owner or ns.CharKey()
    if owner ~= ns.CharKey() then
        local me = ns.db.chars and ns.db.chars[ns.CharKey()] or {}
        table.insert(others, { key = ns.CharKey(), name = me.name or ns.FullName() })
    end
    local filtered = {}
    for _, c in ipairs(others) do if c.key ~= owner then table.insert(filtered, c) end end
    others = filtered
    if #others > 0 then
        root:CreateTitle("Your characters")
        for _, c in ipairs(others) do add(ns.RecipientText(c.key), c.key, c.name) end
    end
    local friends = ns.Friends()
    if #friends > 0 then
        root:CreateTitle(FRIENDS or "Friends")
        for _, f in ipairs(friends) do
            local text = ns.RecipientText(f.name)
            if not f.online then text = "|cff808080" .. text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") .. "|r" end
            add(text, f.name, f.name)
        end
    end
    if more then more(add) end
    root:CreateDivider()
    root:CreateButton("Any name...", function()
        C_Timer.After(0, function()
            if not current or current() then ns.AskFriend(function(name) done(name, name) end) end
        end)
    end)
end

function ns.AskFriend(done)
    local request = { done = done }
    making = request
    if not StaticPopup_Show("BAGBUDDY_SEND_TO", nil, nil, request) then
        if making == request then making = nil end
    end
end

local function CurrentRecipientList(p, owner, anchor)
    if not p or ns.PocketOwner(p) ~= owner then return false end
    if anchor and anchor.pocket then
        if anchor.pocket ~= p or (anchor.IsVisible and not anchor:IsVisible()) then return false end
    end
    for _, candidate in ipairs(ns.Pockets(owner)) do if candidate == p then return true end end
    return false
end

-- whom a Send list goes to, as ticks (owner, 0.1.284: one or more; with several they share): your
-- characters, your friends, and the names you typed
function ns.RecipientChecks(root, p, anchor, valid)
    local owner = ns.PocketOwner(p) or ns.CharKey()
    local function Current() return (not valid or valid()) and CurrentRecipientList(p, owner, anchor) end
    local listed = {}
    RecipientEntries(root, function(text, key)
        listed[key] = true
        root:CreateCheckbox(text, function() return ns.HasPocketRecipient(p, key) end,
            function() if Current() and key ~= owner then ns.SetPocketRecipient(p, key, not ns.HasPocketRecipient(p, key)) end end)
    end, function(key) if Current() and key ~= owner then ns.SetPocketRecipient(p, key, true) end end, function(add)
        local titled = false
        for _, key in ipairs(ns.PocketRecipients(p)) do
            if not listed[key] then
                if not titled then root:CreateTitle("Others") titled = true end
                listed[key] = true
                add(ns.RecipientText(key), key)
            end
        end
    end, owner, Current)
end

StaticPopupDialogs["BAGBUDDY_FRIEND_LEVEL"] = {
    text = "Approximate level for %s:",
    button1 = OKAY or "Okay",
    button2 = CANCEL or "Cancel",
    hasEditBox = 1,
    maxLetters = 3,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    OnShow = function(self)
        local box = Box(self)
        local request = self.data
        local profile = request and ns.FriendGearProfile(request.name, request.owner)
        if box then box:SetText(profile and profile.level and tostring(profile.level) or "") box:SetFocus() end
    end,
    OnAccept = function(self, request)
        if not (request and (not request.valid or request.valid())
            and CurrentRecipientList(request.pocket, request.owner, request.anchor)
            and ns.HasPocketRecipient(request.pocket, request.name)
            and ns.FriendGearProfile(request.name, request.owner) == request.profile) then return end
        local box = Box(self)
        if not (box and ns.SetFriendGearProfile(request.name, "level", tonumber(box:GetText()), request.owner)) then
            ns.Print("enter a whole level from 1 to 999.")
        end
    end,
    EditBoxOnEscapePressed = function(self) self:GetParent():Hide() end,
}

local function FriendGearMenus(root, p, anchor, valid)
    local owner = ns.PocketOwner(p) or ns.CharKey()
    local function Current(name)
        return (not valid or valid()) and CurrentRecipientList(p, owner, anchor) and ns.HasPocketRecipient(p, name)
    end
    local names = {}
    for _, name in ipairs(ns.PocketRecipients(p)) do
        if not (ns.db.chars and ns.db.chars[name]) then table.insert(names, name) end
    end
    if #names == 0 then return end
    local profiles = root:CreateButton("Friend gear profiles")
    for _, name in ipairs(names) do
        local person = profiles:CreateButton(ns.RecipientText(name))
        local classMenu = person:CreateButton("Class")
        for _, token in ipairs(ns.CLASS_TOKENS) do
            local class = token
            local label = (LOCALIZED_CLASS_NAMES_MALE or {})[class] or class
            classMenu:CreateRadio(label, function()
                local profile = ns.FriendGearProfile(name, owner)
                return profile and profile.class == class
            end, function() if Current(name) then ns.SetFriendGearProfile(name, "class", class, owner) end end)
        end
        local profile = ns.FriendGearProfile(name, owner)
        local level = profile and profile.level
        person:CreateButton(level and ("Approximate level: " .. level) or "Set approximate level...", function()
            if Current(name) then
                StaticPopup_Show("BAGBUDDY_FRIEND_LEVEL", name, nil,
                    { name = name, owner = owner, pocket = p, anchor = anchor,
                        profile = ns.FriendGearProfile(name, owner), valid = valid })
            end
        end)
        local roles = person:CreateButton("Roles")
        for _, role in ipairs(ns.GEAR_ROLES) do
            local selected = role.key
            roles:CreateCheckbox(role.label, function()
                local current = ns.FriendGearProfile(name, owner)
                return current and current.roles[selected] == true
            end, function()
                if not Current(name) then return end
                local current = ns.FriendGearProfile(name, owner)
                if current then
                    ns.SetFriendGearRole(name, selected, not current.roles[selected], owner)
                else
                    ns.Print("set a class or approximate level first.")
                end
            end)
        end
        person:CreateButton("Forget profile", function()
            if Current(name) then ns.ForgetFriendGearProfile(name, owner) end
        end)
    end
end

-- the ticks on their own, under an anchor (a new Send list asks right after its name)
function ns.PickRecipients(anchor, p, valid)
    local owner = ns.PocketOwner(p) or ns.CharKey()
    if valid and not valid() then return end
    if not (MenuUtil and MenuUtil.CreateContextMenu) then
        return ns.AskFriend(function(name)
            if name ~= owner and (not valid or valid()) and CurrentRecipientList(p, owner, anchor) then
                ns.SetPocketRecipient(p, name, true)
            end
        end)
    end
    MenuUtil.CreateContextMenu(anchor, function(_, root)
        root:CreateTitle("Send " .. p.name .. " to")
        ns.RecipientChecks(root, p, anchor, valid)
        FriendGearMenus(root, p, anchor, valid)
    end)
end

function ns.AskRecipient(anchor, done, later)
    if not (MenuUtil and MenuUtil.CreateContextMenu)
        or (#ns.OtherCharacters() == 0 and #ns.Friends() == 0 and not later) then
        return ns.AskFriend(function(name) done(name, name) end)
    end
    MenuUtil.CreateContextMenu(anchor, function(_, root)
        root:CreateTitle("Send to")
        RecipientEntries(root, function(text, key, name)
            root:CreateButton(text, function() done(key, name) end)
        end, done)
        if later then
            root:CreateDivider()
            root:CreateButton("I'll decide later", function() C_Timer.After(0, later) end)
        end
    end)
end

-- a new list of a kind; then after(p). (owner, 0.1.284) a Send list has a name of its own ("Mage
-- things"), then asks whom
function ns.NewPocketFor(kind, anchor, after, key, valid)
    if valid and not valid() then return end
    if ns.POCKET_KIND[kind].picks and anchor then
        -- (owner, 2026-12-19) a Send list starts with whom: a character of yours, a friend or any name; the list
        -- is named after them. "I'll decide later" makes a list with a name of its own and no one on it
        local owner = key or ns.CharKey()
        local function Ready()
            if valid and not valid() then ns.Print("the item view changed; no list was created.") return false end
            return true
        end
        ns.AskRecipient(anchor, function(who, name)
            if not Ready() then return end
            local saved = ns.db.chars and ns.db.chars[who]
            local p = ns.NewPocket(kind, (saved and saved.name) or name or who, key)
            ns.SetPocketRecipient(p, who, true)
            if after then after(p) end
        end, function()
            ns.AskPocketName(kind, function(name)
                if not Ready() then return end
                local p = ns.NewPocket(kind, name, key)
                if after then after(p) end
            end)
        end)
        return
    end
    ns.AskPocketName(kind, function(name)
        if valid and not valid() then ns.Print("the item view changed; no list was created.") return end
        local p = ns.NewPocket(kind, name, key)
        local deferred = after and after(p)
        if false then
            C_Timer.After(0, function()
                if (not valid or valid()) and ns.PocketExists(p, key or ns.CharKey()) then
                    ns.PickRecipients(anchor, p, valid)
                end
            end)
        end
    end)
end

-- "Put into a pocket" (the Clean Up window's right-click): every pocket, then a new one of each kind
function ns.PocketMenu(owner, itemID, key, valid, link, continuedValid)
    if not (MenuUtil and MenuUtil.CreateContextMenu and itemID) then return end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle("Put on a list")
        for _, k in ipairs(ns.POCKET_KINDS) do
            for _, p in ipairs(ns.PocketsOf(k.key, key)) do
                local pocket = p
                root:CreateButton("|T" .. ns.PocketIcon(k.key) .. ":14|t " .. ns.PocketKindText(k.key, p.name),
                    function() C_Timer.After(0, function() ns.ChoosePocketContent(owner, pocket, itemID, nil, valid, link) end) end)
            end
        end
        root:CreateDivider()
        for _, k in ipairs(ns.POCKET_KINDS) do
            root:CreateButton("|T" .. ns.PocketIcon(k.key) .. ":14|t New " .. ns.PocketKindText(k.key) .. " list", function()
                C_Timer.After(0, function()
                    if valid and not valid() then return end
                    ns.NewPocketFor(k.key, owner, function(p)
                        C_Timer.After(0, function()
                            local current = continuedValid or valid
                            ns.ChoosePocketContent(owner, p, itemID, nil, current, link, function()
                            end)
                        end)
                        return k.picks
                    end, key, valid)
                end)
            end)
        end
        local facts = ns.Facts(itemID, link)
        if ns.GEAR_ROLES and facts and (facts.classID == 2 or facts.classID == 4) then
            root:CreateDivider()
            root:CreateButton("New dungeon gear list", function()
                C_Timer.After(0, function()
                    if valid and not valid() then return end
                    ns.NewPocketFor("pouch", owner, function(p)
                        ns.PocketAdd(p, itemID)
                        ns.SetPocketLive(p, "raid", true)
                    end, key, valid)
                end)
            end)
            local roles = root:CreateButton("Gear roles (all variants)")
            for _, role in ipairs(ns.GEAR_ROLES) do
                local chosen = role.key
                roles:CreateCheckbox(role.label, function() return ns.GearRoleTags(itemID, key)[chosen] == true end,
                    function()
                        if not valid or valid() then
                            ns.SetGearRoleTag(itemID, chosen, not ns.GearRoleTags(itemID, key)[chosen], key)
                        end
                    end)
            end
        end
    end)
end

---------------------------------------------------------------------------
-- The page
---------------------------------------------------------------------------

-- a category's picture: an item of it you carry (or have in the pocket), else one the game has
local GROUP_ICON = {
    hearthstone = "INV_Misc_Rune_01", camping = "INV_Misc_Bag_09", gathering = "INV_Pick_02",
    food = "INV_Misc_Food_15", drink = "INV_Drink_07", bandage = "INV_Misc_Bandage_15",
    healing = "INV_Potion_51", power = "INV_Potion_76", buff = "INV_Potion_32", scroll = "INV_Scroll_01",
    classitem = "INV_Ammo_Arrow_02", crafting = "INV_Hammer_20", campmats = "INV_Fabric_Linen_01",
    quest = "INV_Misc_Note_02", open = "INV_Box_01", waylaid = "INV_Crate_07", weapon = "INV_Sword_04", armor = "INV_Chest_Chain",
    recipe = "INV_Scroll_03", cloth = "INV_Fabric_Linen_01", leather = "INV_Misc_LeatherScrap_03",
    metal = "INV_Ore_Copper_01", herb = "INV_Misc_Herb_10", meat = "INV_Misc_Food_14",
    elemental = "INV_Elemental_Primal_Fire", enchanting = "INV_Enchant_DustStrange", parts = "INV_Gizmo_01",
    gem = "INV_Misc_Gem_01", mats = "INV_Misc_Gear_01", container = "INV_Misc_Bag_07",
    mount = "Ability_Mount_RidingHorse", other = "INV_Misc_QuestionMark", junk = "INV_Misc_Bone_01",
}

local function GroupIcon(group)
    if ns.AUTO_GROUP[group] then return ns.AUTO_GROUP[group].icon end
    if group:match("^gear:") then return "Interface\\Icons\\INV_Chest_Chain" end
    local parent = ns.CategoryParentOf(group)
    if parent then group = parent.children[1] end
    local class = group:match("^class:(%d+)$") or group:match("^subclass:(%d+):%d+$")
    if class then
        local icon = ({ ["2"] = "INV_Sword_04", ["4"] = "INV_Chest_Chain", ["7"] = "INV_Fabric_Linen_01" })[class]
        return "Interface\\Icons\\" .. (icon or "INV_Misc_QuestionMark")
    end
    local path = "Interface\\Icons\\" .. (GROUP_ICON[group] or "INV_Misc_QuestionMark")
    if GetFileIDFromPath and not GetFileIDFromPath(path) then return "Interface\\Icons\\INV_Misc_QuestionMark" end
    return path
end

local function GroupLabel(group)
    if ns.AUTO_GROUP[group] then return ns.AUTO_GROUP[group].label end
    for _, rule in ipairs(ns.GEAR_POCKET_RULES or {}) do
        if rule.key == group then return rule.label end
    end
    local g = ns.GROUP[group]
    if g then return g.label end
    local parent = ns.CategoryParentOf(group)
    if parent then return parent.label end
    local class, sub = group:match("^subclass:(%d+):(%d+)$")
    if class then
        local api = C_Item and C_Item.GetItemSubClassInfo
        local name = api and api(tonumber(class), tonumber(sub))
        if name then return ns.GearTypeLabel(tonumber(class), tonumber(sub), name) end
        return "item subtype " .. class .. ":" .. sub
    end
    class = group:match("^class:(%d+)$")
    if class then
        local api = C_Item and C_Item.GetItemClassInfo
        return (api and api(tonumber(class))) or ("item type " .. class)
    end
    return group
end

local function Contents(p)
    -- (owner, 2026-12-19) in the order they were added: it is the order of the sort
    local out = {}
    for _, key in ipairs(ns.PocketEntries(p)) do
        local kind, value = key:match("^(%a):(.+)$")
        if kind == "i" then
            local itemID = tonumber(value)
            local name, link, quality, _, _, _, _, _, _, icon = C_Item.GetItemInfo(itemID)
            table.insert(out, { itemID = itemID, key = key, label = name or ("item " .. itemID), link = link, quality = quality,
                icon = icon or (C_Item.GetItemIconByID and C_Item.GetItemIconByID(itemID)) })
        elseif kind == "g" then
            local group = value
            local amount = p.amounts and p.amounts[group]
            if amount then
                table.insert(out, { group = group, key = key, amount = amount, label = GroupLabel(group), icon = GroupIcon(group) })
            else
                local label = GroupLabel(group)
                if not group:match("^gear:") and not ns.AUTO_GROUP[group] then label = "All " .. label:lower() end
                table.insert(out, { group = group, key = key, label = label, icon = GroupIcon(group) })
            end
        end
    end
    return out
end

local function ListWidth(window)
    local width = tonumber((window.content:GetWidth())) or 0
    if width < 100 then width = window.narrow and 256 or 470 end
    return width
end

-- the intro at the top: icon, name, the line under it (wrapped, never cut)
local function SetIntro(window, kind, name, about)
    local intro = window.intro
    ns.SetPocketIcon(intro.icon, kind)
    intro.name:SetText(name)
    intro.about:SetWidth(ListWidth(window) - 58 - 24)
    -- (owner, 0.1.257: the Coffers' line is shorter, the page jumped) as tall as the longest line of
    -- any kind, the same height on every tab
    local aboutH = 0
    for _, entry in ipairs(ns.POCKET_KINDS) do
        intro.about:SetText(entry.about)
        aboutH = math.max(aboutH, tonumber((intro.about:GetStringHeight())) or 14)
    end
    intro.about:SetText(about)
    local textH = (tonumber((intro.name:GetStringHeight())) or 16) + 3 + aboutH
    intro.height = math.max(INTRO_H, textH + 14)
    intro:SetHeight(intro.height)
    intro.icon:ClearAllPoints()
    intro.icon:SetPoint("TOPLEFT", 6, -6)
    intro.name:ClearAllPoints()
    intro.name:SetPoint("TOPLEFT", intro.icon, "TOPRIGHT", 10, -1)
end

-- a ribbon on a frame (owner, 0.1.280): clear on the left, the colour towards the right (the tab), a
-- line above and below; a = how strong at the right end
-- (owner, 2026-12-18, an experiment, may be reverted: "the colours and the flags are not WoW, they look futuristic; as if Blizzard had made
-- them") the flags in the old rustic look: a dark warm leather body, aged-gold trim lines like the game's own frames, and the
-- kind's colour only as a muted, browned accent; the words in the game's gold
ns.FLAG_TRIM = { 0.78, 0.62, 0.30 }
ns.FLAG_TRIM_DARK = { 0.36, 0.27, 0.13 }
ns.FLAG_BODY = { 0.11, 0.08, 0.05 }
function ns.FlagAccent(c)
    local brown = { 0.42, 0.31, 0.18 }
    return { (c[1] * 0.55 + brown[1] * 0.45) * 0.9, (c[2] * 0.55 + brown[2] * 0.45) * 0.9, (c[3] * 0.55 + brown[3] * 0.45) * 0.9 }
end
-- a gradient from clear on the left to colour c at alpha a on the right (the tab's side)
local function Band(tex, c, a)
    if tex.SetGradient and CreateColor then
        tex:SetColorTexture(1, 1, 1, 1)
        tex:SetGradient("HORIZONTAL", CreateColor(c[1], c[2], c[3], 0), CreateColor(c[1], c[2], c[3], a))
    else
        tex:SetColorTexture(c[1], c[2], c[3], a / 2)
    end
end
ns.FlagBand = Band
local function Ribbon(frame, c)
    local r = frame:CreateTexture(nil, "BACKGROUND")
    r:SetPoint("TOPLEFT", 0, -3)
    r:SetPoint("BOTTOMRIGHT", 0, 3)
    local tint = frame:CreateTexture(nil, "BACKGROUND", nil, 1)
    tint:SetAllPoints(r)
    local lines = {}
    for _, side in ipairs({ "TOP", "BOTTOM" }) do
        local line = frame:CreateTexture(nil, "BORDER")
        line:SetHeight(1)
        line:SetPoint(side .. "LEFT", r, side .. "LEFT")
        line:SetPoint(side .. "RIGHT", r, side .. "RIGHT")
        table.insert(lines, line)
    end
    Band(r, ns.FLAG_BODY, 0.92)
    Band(tint, ns.FlagAccent(c), 0.38)
    Band(lines[1], ns.FLAG_TRIM, 0.9)
    Band(lines[2], ns.FLAG_TRIM_DARK, 0.9)
    return lines
end

-- (owner, 2026-12-18) the Packing tab under the kinds, after a gap: where Bank Buddy's pack options live. It is Home:
-- no kind open. Its picture is the game's own bag-sorting broom (owner: "not the Carry one, and not always yellow
-- around it"): the game's art in a neutral rim, lit only while it is the open one.
local PACK_ENTRY = { key = "pack", home = true, label = "Packing", atlas = "bags-button-autosort-up",
    icon = "Interface\\Icons\\INV_Pet_Broom",
    tint = ns.PACK_COLOR,   -- (violet, as the pack panel's banner and frame: none of the kinds' colours; the game's own gold rim looked selected all the time)
    about = "Pack your bags for what you are about to do. Press a kind's tab again to come back here." }
-- (owner, 2026-12-19: the Keep tab is gone, the Packing tab stays where it was: one tab (34 + 2) more room above it)
local PACK_GAP = 16 + 34 + 2
-- (owner, 2026-12-18: "take the Re-add default packages button out for now"; how a deleted default list is added again
-- is decided with the lists' creation task, board) the button and its menu stay built, never shown
local READD_VISIBLE = false

-- The launcher (owner, 0.1.252: when no kind is open; 0.1.408: no Home tab and no title of its own):
-- each kind with a line and how much it holds (a click opens it). (0.1.266: no settings here, the eyes
-- do it) (owner, 0.1.280: with the tabs on the window's edge each row sits level with its tab, no icon
-- of its own, on a ribbon in the kind's colour that runs into the tab)
local function KindRow(window, entry)
    local beside = window.tabsOn ~= nil
    local row = ns.UI.Row(beside and window or window.content, 50)
    local c = entry.color or ns.POCKET_KIND[entry.key].color
    if beside then
        row:SetFrameLevel(window:GetFrameLevel() + 20)
        row.lines = Ribbon(row, c)
        -- (owner, 2026-12-18: the pack flag has no line under it: the block under it carries on from it)
        if entry.static and row.lines[2] then row.lines[2]:Hide() end
        -- (owner, 2026-12-18: the game's blue auction row highlight was far too loud on these flags) the mouse on a flag warms it:
        -- aged gold, soft, strongest towards the tab, inside the flag's own edges; the pack flag, which opens nothing, has none
        row.hover:ClearAllPoints()
        row.hover:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -3)
        row.hover:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 0, 3)
        row.hover:SetBlendMode("ADD")
        ns.FlagBand(row.hover, ns.FLAG_TRIM, 0.22)
        if entry.static then row:SetScript("OnEnter", nil) end
    else
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(28, 28)
        row.icon:SetPoint("TOPLEFT", 8, -6)
        row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        ns.SetPocketIcon(row.icon, entry.key)
    end
    row.name = ns.UI.Text(row, "GameFontNormal")
    if beside then
        row.name:SetPoint("TOPLEFT", 10, -7)
    else
        row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 8, 0)
    end
    row.name:SetText(entry.title or entry.plural or ns.POCKET_KIND[entry.key].label)   -- (plain: the game's gold, not the kind's colour)
    local tc = entry.text   -- (the kinds' words are the game's gold: no colour of their own)
    if tc then row.name:SetTextColor(tc[1], tc[2], tc[3]) end
    row.count = ns.UI.Text(row, "GameFontDisableSmall")
    row.count:SetPoint("LEFT", row.name, "RIGHT", 8, 0)
    row.about = ns.UI.Text(row, "GameFontHighlightSmall")
    row.about:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -3)
    row.about:SetWordWrap(true)
    if row.about.SetMaxLines then row.about:SetMaxLines(0) end
    row.about:SetText(entry.about)
    if row.RegisterForClicks then row:RegisterForClicks("LeftButtonUp") end
    if not entry.static then
        row:SetScript("OnClick", function()
            window.kind = entry.key
            Refresh(window)
        end)
    end
    row.entry = entry
    return row
end

-- a launcher row level with its tab, from the list's left edge up to the tab
local function Beside(window, row, tab, width)
    local left, tabLeft = tonumber((window.content:GetLeft())), tonumber((tab:GetLeft()))
    local w = (left and tabLeft) and (tabLeft - left) or (width + 24)
    row:SetWidth(w)
    row.about:SetWidth(w - 20)
    local textH = 14 + (tonumber((row.name:GetStringHeight())) or 14) + 3 + (tonumber((row.about:GetStringHeight())) or 12)
    row:SetHeight(math.max((tonumber((tab:GetHeight())) or 50) - 4, textH))
    row:ClearAllPoints()
    row:SetPoint("RIGHT", tab, "LEFT", 0, 0)   -- (owner, 2026-12-18: every flag ends at the window's edge, none reaches into the tab)
    row:Show()
end

-- "Re-add default packages" (owner, 0.1.408): the default Carry lists, one by one, by category or all
-- at once. Only what is missing is made; a list that is there is never changed or removed.
local function ReAddMenu(anchor, window)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then
        ns.Print("the menu is unavailable; nothing was added.")
        return
    end
    local key, active, epoch = window.characterKey or ns.CharKey(), ns.CharKey(), window.pocketEpoch
    local function Current()
        return window:IsVisible() and window.pocketEpoch == epoch and ns.CharKey() == active
            and (window.characterKey or active) == key
    end
    local function Add(def)
        if not Current() then ns.Print("the view changed; nothing was added.") return end
        local made = ns.AddDefaultPackage(def.id, key)
        if made then ns.Print("added the Carry list \"" .. made.name .. "\".") end
    end
    local function AddAll(category)
        if not Current() then ns.Print("the view changed; nothing was added.") return end
        local count = ns.AddDefaultPackages(key, category)
        if count > 0 then ns.Print("added " .. count .. (count == 1 and " Carry list." or " Carry lists.")) end
    end
    MenuUtil.CreateContextMenu(anchor, function(_, root)
        root:CreateTitle("Default packages")
        local categories, order = {}, {}
        for _, def in ipairs(ns.DEFAULT_PACKAGES) do
            if not categories[def.category] then
                categories[def.category] = {}
                table.insert(order, def.category)
            end
            table.insert(categories[def.category], def)
        end
        local anyMissing = false
        for _, category in ipairs(order) do
            root:CreateTitle(category)
            local missing = false
            for _, def in ipairs(categories[category]) do
                local pack = def
                if not ns.HasDefaultPackage(pack.id, key) then missing = true end
                -- ticked = it is there: clicking it changes nothing, an unticked one is made
                local b = root:CreateCheckbox(pack.name, function() return ns.HasDefaultPackage(pack.id, key) end,
                    function() if not ns.HasDefaultPackage(pack.id, key) then Add(pack) end end)
                if b and b.SetTooltip then
                    b:SetTooltip(function(tip)
                        tip:SetText(pack.name)
                        tip:AddLine(pack.about, 1, 1, 1, true)
                    end)
                end
            end
            anyMissing = anyMissing or missing
            if missing and #order > 1 then
                local name = category
                root:CreateButton("Re-add all " .. name, function() AddAll(name) end)
            end
        end
        if anyMissing then
            root:CreateDivider()
            root:CreateButton("Re-add all", function() AddAll(nil) end)
        end
    end)
end

-- the button, beside the tabs under the last kind's row (else the last frame of the list)
local function ReAdd(window, below, frames)
    local holder = window.reAdd
    if not holder then
        holder = CreateFrame("Frame", nil, window.tabsOn and window or window.content)
        holder.height = 34
        holder:SetHeight(holder.height)
        if window.tabsOn then holder:SetFrameLevel(window:GetFrameLevel() + 20) end
        holder.button = ns.UI.Button(holder, "Re-add default packages", 180, 22)
        holder.button:SetPoint("LEFT", 10, 0)
        holder.button:SetScript("OnClick", function(self) ReAddMenu(self, window) end)
        ns.UI.Tooltip(holder.button, { "Re-add default packages",
            "Brings back a default list you deleted, one by one or all at once. A list that is there is not changed." })
        window.reAdd = holder
    end
    if below then
        holder:ClearAllPoints()
        holder:SetPoint("TOPLEFT", below, "BOTTOMLEFT", 0, -6)
        holder:SetPoint("TOPRIGHT", below, "BOTTOMRIGHT", 0, -6)
        holder:SetShown(READD_VISIBLE)
    else
        table.insert(frames, holder)
    end
end

local function Launcher(window)
    window.intro:Hide()
    window.intro.eye:Hide()
    if window.intro.new then window.intro.new:Hide() end
    local frames = {}
    window.kindRows = window.kindRows or {}
    local width = ListWidth(window)
    local last
    for i, entry in ipairs(ns.POCKET_KINDS) do
        local row = window.kindRows[i] or KindRow(window, entry)
        window.kindRows[i] = row
        local pockets, items = 0, 0
        for _, p in ipairs(ns.PocketsOf(entry.key, window.characterKey)) do
            local n = 0
            for _ in pairs(p.items) do n = n + 1 end
            for _ in pairs(p.groups) do n = n + 1 end
            for _ in pairs(p.amounts or {}) do n = n + 1 end
            if n > 0 or not p.fixed then pockets = pockets + 1 end
            items = items + n
        end
        row.count:SetText(items > 0 and string.format("%d in %d", items, pockets) or "empty")
        local tab = window.tabsOn and window.tabs[i]
        if tab then
            Beside(window, row, tab, width)
            last = row
        else
            row.about:SetWidth(width - 52)
            row.height = math.max(44, 10 + (tonumber((row.name:GetStringHeight())) or 14) + 3
                + (tonumber((row.about:GetStringHeight())) or 12) + 8)
            row:SetHeight(row.height)
            table.insert(frames, row)
        end
    end
    -- (owner, 2026-12-18: "the pack flag the same as Send's and Keep's") a flag of the same make beside the Packing tab, its
    -- words set by Bank Buddy; its options lie under it
    if window.tabsOn and window.packTab and window.packEntry then
        local row = window.packRow or KindRow(window, window.packEntry)
        window.packRow = row
        row.count:Hide()
        Beside(window, row, window.packTab, width)
    end
    window.headers:HideFrom(1)
    window.rows:HideFrom(1)
    window.drops:HideFrom(1)
    window.recips:HideFrom(1)
    window.gap:Hide()
    if window.sendBar then window.sendBar:Hide() end
    ReAdd(window, last, frames)
    ns.UI.Stack(window.content, frames)
    if window.onRows then window.onRows() end
end

-- (owner, 0.1.287-288 a framed card; 0.1.407 a banner) at the top, the kind's colour hangs from the
-- top edge and fades out down the line, gone under it: a dark tint and a light in the colour that
-- are strongest at the top, and a line along the top. No frame.
local function Fade(tex, r, g, b, top)
    if tex.SetGradient and CreateColor then
        tex:SetColorTexture(1, 1, 1, 1)
        tex:SetGradient("VERTICAL", CreateColor(r, g, b, 0), CreateColor(r, g, b, top))
    else
        tex:SetColorTexture(r, g, b, top / 2)
    end
end

local function Card(window, c)
    local intro = window.intro
    local banner = intro.banner
    if not banner then
        banner = {
            tint = intro:CreateTexture(nil, "BACKGROUND"),
            shine = intro:CreateTexture(nil, "BORDER"),
            top = intro:CreateTexture(nil, "BORDER"),
        }
        for _, tex in ipairs({ banner.tint, banner.shine }) do
            tex:SetPoint("TOPLEFT", intro, "TOPLEFT", 0, 0)
            tex:SetPoint("BOTTOMRIGHT", intro, "BOTTOMRIGHT", 0, 0)
        end
        banner.top:SetHeight(1)
        banner.top:SetPoint("TOPLEFT", intro, "TOPLEFT", 0, 0)
        banner.top:SetPoint("TOPRIGHT", intro, "TOPRIGHT", 0, 0)
        intro.banner = banner
    end
    local a, t = ns.FlagAccent(c), ns.FLAG_TRIM
    Fade(banner.tint, ns.FLAG_BODY[1], ns.FLAG_BODY[2], ns.FLAG_BODY[3], 0.95)
    Fade(banner.shine, a[1], a[2], a[3], 0.30)
    banner.top:SetColorTexture(t[1], t[2], t[3], 0.9)
end

Refresh = function(window)
    if not window:IsVisible() then return end
    local kind = window.kind
    -- (owner, 2026-12-18: Bank Buddy's pack options are the Home screen's lower half; an open kind has the column)
    if window.onKind then window.onKind(kind) end
    if window.pocketLastKind ~= kind or window.pocketLastOwner ~= window.characterKey then
        window.pocketEpoch = (window.pocketEpoch or 0) + 1
        window.pocketLastKind, window.pocketLastOwner = kind, window.characterKey
    end
    if window.tabsOn then
        ns.SetPocketKind((not window.characterKey or window.characterKey == ns.CharKey()) and kind or nil)
    end
    for _, tab in ipairs(window.tabs) do tab:Paint() end
    if window.packTab then window.packTab:Paint() end
    if not kind then return Launcher(window) end
    for _, row in ipairs(window.kindRows or {}) do row:Hide() end
    if window.packRow then window.packRow:Hide() end
    if window.reAdd then window.reAdd:Hide() end
    window.intro.eye:Show()
    window.intro.eye:Paint()
    local k = ns.POCKET_KIND[kind]

    local frames = {}
    SetIntro(window, kind, k.plural or k.label, k.about)
    Card(window, k.color)
    table.insert(frames, window.intro)
    if window.sendBar then window.sendBar:SetShown(kind == "hoard") end
    if kind == "hoard" and window.sendBar then table.insert(frames, window.sendBar) end

    local nh, nr, nd, nt = 0, 0, 0, 0
    local countItem = CountItems(window.characterKey or ns.CharKey())
    -- One list's header, drop area and contents. mirror: a Carry list shown on the Bank page (owner,
    -- 0.1.324: its unlit loadouts bank it), lit where it is banked; renamed, deleted and filled on
    -- its own page
    local function List(p, mirror)
        local own = mirror and "pouch" or kind
        -- (owner, 2026-12-19) Bank and Sell are one plain list: no header, no section name
        if not (k.single and not mirror) then
            nh = nh + 1
            local h = window.headers:Get(nh)
            h.pocket, h.panel = p, window
            ns.SetPocketIcon(h.icon, own)
            h.rim:SetColorTexture(k.color[1], k.color[2], k.color[3], 0.9)
            h.mirror = mirror
            -- (owner, 2026-12-19) two rows: the name and its controls, then the arrows and the drop strip; a
            -- Carry list's, not Send's, not a mirror's, not a folded one's
            local dropHere = not mirror and p.kind ~= "hoard" and not p.collapsed
            if dropHere and not h.drop then
                h.drop = Slot(h, "Drop an item here", "")
                h.drop:ClearAllPoints()
                h.drop:SetPoint("BOTTOMLEFT", 44, 7)
                h.drop:SetPoint("BOTTOMRIGHT", -8, 7)
            end
            if h.drop then
                h.drop:SetShown(dropHere)
                h.drop:SetBig(false)
                h.drop:Tint(k.color)
            end
            h.height = dropHere and 64 or 36
            h:SetHeight(h.height)
            h.name:SetText(ns.PocketKindText(own, p.name))
            h.edit:SetShown(not p.fixed and not mirror)
        h.fold:SetNormalTexture(p.collapsed and "Interface\\Buttons\\UI-PlusButton-Up" or "Interface\\Buttons\\UI-MinusButton-Up")
        h.fold:SetPushedTexture(p.collapsed and "Interface\\Buttons\\UI-PlusButton-Down" or "Interface\\Buttons\\UI-MinusButton-Down")
            h.up:SetShown(dropHere and not p.fixed and p.kind == "pouch")
            h.down:SetShown(dropHere and not p.fixed and p.kind == "pouch")
            h.rename:EnableMouse(not p.fixed and not mirror)
            local always = ns.PocketAlways(p)
            local right = always and h.edit or h.loadouts[1]
            h.owner:SetPoint("RIGHT", right, "LEFT", -4, 0)
            h.owner:SetShown(mirror)
            h.name:SetPoint("RIGHT", mirror and h.owner or right, "LEFT", -6, 0)
            for _, b in ipairs(h.loadouts) do
                b:SetShown(not always)
                local on = p.live[b.key] == true
                if mirror then on = not on end
                b.tex:SetDesaturated(not on)
                b.tex:SetAlpha(on and 1 or 0.35)
            end
            table.insert(frames, h)
        end
        if p.kind == "hoard" then
            nt = nt + 1
            local r = window.recips:Get(nt)
            r.panel = window
            r:Fill(p)
            table.insert(frames, r)
        end
        -- The drop area stays under the header as contents change.
        if p.collapsed and not (k.single and not mirror) then
            -- (folded: the header only)
        else
        if not mirror and k.single then   -- (Bank and Sell: no header, the big drop area alone; the others have it in the header)
            nd = nd + 1
            local d = window.drops:Get(nd)
            d.pocket, d.panel = p, window
            d.item:Tint(k.color)
            d.item:SetBig(k.single)
            d.height = k.single and DROP_H_BIG or DROP_H
            d:SetHeight(d.height)
            table.insert(frames, d)
        end
        for _, c in ipairs(Contents(p)) do
            nr = nr + 1
            local row = window.rows:Get(nr)
            row.pocket, row.content, row.panel = p, c, window
            ns.UI.SetItem(row.item, c.icon, c.quality, nil)
            row.badge:SetShown(c.group ~= nil and not c.amount)
            row.up:SetShown(p.kind == "pouch")
            row.down:SetShown(p.kind == "pouch")
            row.name:SetText(c.link or c.label)
            local have = c.itemID and countItem(c.itemID)
            local each = c.amount and ns.GROUP[c.group] and ns.GROUP[c.group].amount == "each"
            -- (the slots asked: the number in the corner of the picture, even a 1, and in words)
            row.item.count:SetText(c.amount and tostring(c.amount) or "")
            row.have:SetText(c.amount and ns.AmountWord(c.amount, each)
                or (c.itemID and (have and ("x" .. have) or "?") or ""))
            row.haveText = c.itemID and (have and ("Saved or carried: " .. have) or "Amount not known.") or nil
            table.insert(frames, row)
        end
        end   -- (not folded)
    end
    for _, p in ipairs(ns.PocketsOf(kind, window.characterKey)) do List(p) end
    -- (owner, 0.1.324) the Carry lists that bank something somewhere: only those with an unlit
    -- loadout and something in them
    local gapped = false
    window.gap:Hide()
    if kind == "stash" then
        for _, p in ipairs(ns.PocketsOf("pouch", window.characterKey)) do
            local off = false
            for _, l in ipairs(ns.LOADOUTS) do
                if not p.live[l.key] then off = true end
            end
            if off and (next(p.items) or next(p.groups)) then
                -- (owner, 2026-12-19) a gap between the bank's own list and the Carry lists it also banks
                if not gapped then
                    gapped = true
                    window.gap:SetHeight(24)
                    window.gap.height = 24
                    table.insert(frames, window.gap)
                end
                List(p, true)
            end
        end
    end
    window.headers:HideFrom(nh + 1)
    window.rows:HideFrom(nr + 1)
    window.drops:HideFrom(nd + 1)
    window.recips:HideFrom(nt + 1)
    -- (owner, 0.1.303: a + in the kind's card, above the lists; its tooltip says what it makes)
    window.intro.new.label = "New " .. k.label .. " list"
    window.intro.new:SetShown(not k.single and kind ~= "hoard")   -- (Bank and Sell are one list each)
    ns.UI.Stack(window.content, frames)
end

function ns.RefreshPockets()
    for _, panel in ipairs(panels) do Refresh(panel) end
end

-- open a kind (nil: the launcher) wherever the pockets are shown
function ns.ShowPocketKind(kind)
    for _, panel in ipairs(panels) do
        panel.kind = kind
        Refresh(panel)
    end
end

-- (owner, 0.1.288: the list did not reach the right edge) the list takes the scroll bar's room while
-- there is nothing to scroll; laid out again when that changes
do
    local Layout = Refresh
    Refresh = function(window)
        -- (0.1.291: a size change during the layout came back in here)
        if window.laying then return end
        window.laying = true
        local ok, err = pcall(Layout, window)
        window.laying = nil
        if not ok then error(err, 0) end
        local scroll, content = window.scroll, window.content
        if not (scroll and content and scroll.SetPoint) then return end
        local viewH = tonumber((scroll:GetHeight())) or 0
        local bodyW = tonumber((scroll:GetParent():GetWidth())) or 0
        if viewH < 20 or bodyW < 100 then return end
        local fits = (tonumber((content:GetHeight())) or 0) <= viewH
        -- (0.1.289: the width came from the page's usual inset, not this body's: still a gap)
        local right = fits and 8 or 22
        local w = math.floor(bodyW - 8 - right)
        if window.fullWidth == fits and math.abs((tonumber((content:GetWidth())) or 0) - w) < 1 then return end
        window.fullWidth = fits
        window.laying = true
        scroll:SetPoint("BOTTOMRIGHT", -right, 6)
        content:SetWidth(w)
        local ok, err = pcall(Layout, window)
        window.laying = nil
        if not ok then error(err, 0) end
    end
end

-- a kind's tab down the window's right edge (the game's side tab, as the bank's own pages; its checked
-- look says which is open: owner, 0.1.247, no colour bar)
local function SideTab(f, parent, entry)
    local kind = entry.key
    local title = entry.home and entry.label or entry.plural or ns.POCKET_KIND[kind].label   -- (plain: the tooltip's title in the game's gold)
    local ok, tab = pcall(CreateFrame, "Frame", nil, parent, "LargeSideTabButtonTemplate")
    if ok and tab and tab.Icon then
        -- (owner, 0.1.290: big looked bad) the picture small, on black; only the rim in the kind's
        -- colour (the game's art, tinted), and the selected glow in it
        tab.Icon:SetSize(30, 30)
        tab.Icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        if entry.home then
            if not (entry.atlas and ns.SetAtlas(tab.Icon, entry.atlas)) then tab.Icon:SetTexture(entry.icon) end
        else
            ns.SetPocketIcon(tab.Icon, kind, true)
        end
        local k = (not entry.home) and ns.POCKET_KIND[kind] or nil
        local black = tab:CreateTexture(nil, "BORDER")
        if tab.Mask and black.AddMaskTexture then
            black:SetAllPoints(tab.Mask)
            black:AddMaskTexture(tab.Mask)
        else
            black:SetPoint("TOPLEFT", 5, -5)
            black:SetPoint("BOTTOMRIGHT", -5, 5)
        end
        black:SetColorTexture(0, 0, 0, 0.9)
        -- (owner, 2026-12-18: the rustic look: the rim and the glow in the kind's colour browned and softened, not the bright one)
        local c = (k and k.color) or entry.tint
        c = c and ns.FlagAccent(c)
        if c and tab.Background then
            if tab.Background.SetDesaturated then tab.Background:SetDesaturated(true) end
            tab.Background:SetVertexColor(math.min(1, c[1] * 1.1), math.min(1, c[2] * 1.1), math.min(1, c[3] * 1.1))
        end
        for _, glow in ipairs(c and { tab.SelectedTexture, tab.TabGlow } or {}) do
            if glow.SetDesaturated then glow:SetDesaturated(true) end
            glow:SetVertexColor(math.min(1, c[1] * 1.15), math.min(1, c[2] * 1.15), math.min(1, c[3] * 1.15))
        end
        tab:SetCustomOnMouseUpHandler(function(_, button)
            if button == "LeftButton" then
                -- (owner, 0.1.408: the open one again: the launcher; 2026-12-18: Home, with the pack options)
                f.kind = (not entry.home and f.kind ~= kind) and kind or nil
                Refresh(f)
            end
        end)
        if entry.home then
            -- (owner, 2026-12-18: "pressing Packing with a kind open must close it, as Home did") Home is idempotent, so a
            -- second way in does no harm if the template's own handler is not the one that runs
            tab:HookScript("OnMouseUp", function(self, button)
                if button == "LeftButton" and f.kind ~= nil and (not self.IsMouseOver or self:IsMouseOver()) then
                    f.kind = nil
                    Refresh(f)
                end
            end)
        end
    else
        tab = CreateFrame("Button", nil, parent)
        tab:SetSize(34, 34)
        tab:SetNormalTexture(entry.home and entry.icon or ns.PocketIcon(kind))
        if not entry.home then ns.SetPocketIcon(tab:GetNormalTexture(), kind) end
        tab:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
        tab:SetScript("OnClick", function()
            f.kind = (not entry.home and f.kind ~= kind) and kind or nil
            Refresh(f)
        end)
    end
    tab.tooltipText = nil
    tab:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(title, 1, 0.82, 0)
        GameTooltip:AddLine(entry.about, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    tab:HookScript("OnLeave", function() GameTooltip:Hide() end)
    function tab:Paint()
        local on = entry.home and f.kind == nil or f.kind == kind
        if self.SetChecked then self:SetChecked(on) else self:SetAlpha(on and 1 or 0.7) end
    end
    return tab
end

-- (owner, 0.1.370: Bank Buddy away from the bank lives in the saved view) the kinds' tabs move to
-- another window's right edge
function ns.PocketTabsOn(f, host)
    if not (f and host and f.tabs and f.tabs[1]) then return end
    f.tabsOn = host
    for _, tab in ipairs(f.tabs) do
        tab:SetParent(host)
        if tab.SetFrameStrata then tab:SetFrameStrata(host:GetFrameStrata()) end
        tab:SetFrameLevel((tonumber((host:GetFrameLevel())) or 0) + 1)
    end
    if f.packTab then
        f.packTab:SetParent(host)
        if f.packTab.SetFrameStrata then f.packTab:SetFrameStrata(host:GetFrameStrata()) end
        f.packTab:SetFrameLevel((tonumber((host:GetFrameLevel())) or 0) + 1)
    end
    f.tabs[1]:ClearAllPoints()
    f.tabs[1]:SetPoint("TOPLEFT", host, "TOPRIGHT", 0, -44)
end

-- the pockets in a page (f: content and footer, as ns.UI.Page makes them); narrow: Bank Buddy's
-- right side (shorter words, smaller buttons); tabsOn: the window whose right edge gets the kinds'
-- tabs, from the top (owner, 0.1.247: ours first, the bank's own page tabs under them; f.lastTab)
function ns.PocketPanel(f, narrow, tabsOn)
    f.kind, f.narrow, f.tabsOn = nil, narrow, tabsOn   -- (nil: the launcher)
    f.pocketEpoch = 0
    f:HookScript("OnHide", function(self)
        self.pocketEpoch = self.pocketEpoch + 1
        if dragging and dragging.row.panel == self then CancelDrag() end
    end)
    f.tabs = {}
    local above
    -- the kinds' tabs, from the top (owner, 0.1.408: Carry, Bank, Keep, Send, Sell; no Home tab and
    -- no Packing tab)
    for i, entry in ipairs(ns.POCKET_KINDS) do
        local tab = SideTab(f, tabsOn, entry)
        if above then
            tab:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, -2)
        else
            tab:SetPoint("TOPLEFT", tabsOn, "TOPRIGHT", 0, -44)   -- (owner, 0.1.249: a little higher)
        end
        above = tab
        f.tabs[i] = tab
        tab:Paint()
    end
    -- the Packing tab, after a gap (owner, 2026-12-18); the bank's own page tabs hang from it
    if tabsOn and above then
        local pack = SideTab(f, tabsOn, PACK_ENTRY)
        pack:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, -PACK_GAP)
        f.packTab = pack
        above = pack
        pack:Paint()
    end
    f.lastTab = above
    -- (owner, 2026-12-18: away from the bank the saved view builds a pocket panel of its own, hidden while Bank Buddy's is
    -- hosted there; its tabs stayed on top of Bank Buddy's and took the clicks for a panel nobody sees) the tabs follow
    -- their panel's showing
    local function TabsShown(on)
        for _, tab in ipairs(f.tabs) do tab:SetShown(on) end
        if f.packTab then f.packTab:SetShown(on) end
    end
    f:HookScript("OnHide", function() TabsShown(false) end)
    f:HookScript("OnShow", function() TabsShown(true) end)
    if not f:IsShown() then TabsShown(false) end
    f.intro = Intro(f.content)
    -- the eye: show which of your items are in this kind's pockets (a border in its colour)
    local eye = CreateFrame("Button", nil, f.intro)
    eye:SetSize(20, 20)
    eye:SetPoint("TOPRIGHT", -6, -6)
    eye.tex = eye:CreateTexture(nil, "ARTWORK")
    eye.tex:SetAllPoints()
    eye.tex:SetTexture("Interface\\Icons\\Spell_Holy_MindVision")
    eye.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    eye:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    function eye:Paint()
        local on = ns.db.showPocketItems
        self.tex:SetDesaturated(not on)
        self.tex:SetAlpha(on and 1 or 0.5)
    end
    eye:SetScript("OnClick", function(self)
        ns.db.showPocketItems = not ns.db.showPocketItems
        ns.Fire("settings")
        Refresh(f)
        self:GetScript("OnEnter")(self)
    end)
    eye:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Show what is on these lists")
        GameTooltip:AddLine(ns.db.showPocketItems and "On: your items in them get a border in this colour. Click: off."
            or "Off. Click: your items in them get a border in this colour.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    eye:SetScript("OnLeave", function() GameTooltip:Hide() end)
    f.intro.eye = eye
    f.headers = ns.UI.Pool(function() return Header(f.content) end)
    f.rows = ns.UI.Pool(function() return Row(f.content, narrow) end)
    f.drops = ns.UI.Pool(function() return Drop(f.content, narrow) end)
    f.recips = ns.UI.Pool(function() return Recipients(f.content) end)
    f.gap = CreateFrame("Frame", nil, f.content)
    f.gap.height = 24
    f.gap:SetHeight(24)
    f.gap:Hide()
    -- (the first layout may come before the list has a size: again once it has one)
    if f.scroll and f.scroll.HookScript then
        f.scroll:HookScript("OnSizeChanged", function() if f:IsVisible() then Refresh(f) end end)
    end

    -- Send (owner, 2026-12-19): a button of its own to send things to someone new
    local bar = CreateFrame("Frame", nil, f.content)
    bar.height = 36
    bar:SetHeight(36)
    bar.button = ns.UI.Button(bar, "Send to someone new...", 200, 24)
    bar.button:SetPoint("LEFT", narrow and 8 or 28, 0)
    bar.button:SetScript("OnClick", function(self)
        local key, kind, epoch, active = f.characterKey, f.kind, f.pocketEpoch, ns.CharKey()
        ns.NewPocketFor("hoard", self, nil, key, function()
            return f.characterKey == key and f.kind == kind and f:IsVisible()
                and f.pocketEpoch == epoch and ns.CharKey() == active
        end)
    end)
    bar:Hide()
    f.sendBar = bar

    -- a new list: the + left of the eye
    local new = CreateFrame("Button", nil, f.intro)
    new:SetSize(20, 20)
    new:SetPoint("RIGHT", eye, "LEFT", -6, 0)
    new:SetNormalTexture("Interface\\Buttons\\UI-PlusButton-Up")
    new:SetPushedTexture("Interface\\Buttons\\UI-PlusButton-Down")
    new:SetHighlightTexture("Interface\\Buttons\\UI-PlusButton-Hilight", "ADD")
    new:SetScript("OnClick", function(self)
        local key, kind, epoch, active = f.characterKey, f.kind, f.pocketEpoch, ns.CharKey()
        ns.NewPocketFor(kind, self, nil, key, function()
            return f.characterKey == key and f.kind == kind and f:IsVisible()
                and f.pocketEpoch == epoch and ns.CharKey() == active
        end)
    end)
    new:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.label or "New list")
        GameTooltip:AddLine("Name it, then drop items or categories on it.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    new:SetScript("OnLeave", function() GameTooltip:Hide() end)
    new:Hide()
    f.intro.new = new
    if f.footer then f.footer:Hide() end
    if f.empty then f.empty:Hide() end
    table.insert(panels, f)
    function f:RefreshPockets() Refresh(self) end
    return f
end

local hooked
local function Hook()
    if hooked then return end
    hooked = true
    ns.On("rulesChanged", function() ns.RefreshPockets() end)
    ns.On("itemsChanged", function() ns.RefreshPockets() end)
end
ns.HookPockets = Hook

-- the open kind (Bank Buddy): its pockets' items get a border in its colour (Marks.lua); nil = none.
-- Only when it changes (owner, 0.1.250: not on every move of the mouse), and only with the eye open
function ns.SetPocketKind(kind)
    if kind and not ns.db.showPocketItems then kind = nil end
    if ns.pocketKind == kind then return end
    ns.pocketKind = kind
    ns.RefreshMarks()
    if ns.RefreshBankBuddy then ns.RefreshBankBuddy() end
end
