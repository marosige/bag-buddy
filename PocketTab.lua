--[[
Bag Buddy - the pockets (full mode): the right side of Bank Buddy (owner, 0.1.245: only at the bank).
Side tabs down the window's right edge switch between the kinds (each its own icon and colour); the
list starts with the kind's line of what it is for, then its pockets. A pocket: its name (right-click
or Edit: rename, a Hoard's owner, dissolve) and the loadouts it lives in (click an icon to light it),
two slots to drop an item on (the item itself, or its category), then its contents (an item, or
"All <category>", each with a cross). The footer makes a new one ("What you wear" for a Pouch).
]]

local ADDON, ns = ...

local panels = {}   -- every place that shows the pockets (Bank Buddy's right side)
local INTRO_H, HEADER_H, ROW_H, DROP_H = 46, 34, 30, 56

local function HaveCount(itemID)
    local count = (C_Item and C_Item.GetItemCount) and C_Item.GetItemCount(itemID, true) or (GetItemCount and GetItemCount(itemID, true))
    return tonumber(count) or 0
end

-- the item on the cursor, taken back to where it came from
local function CursorItem()
    local what, itemID = GetCursorInfo()
    if what ~= "item" or not itemID then return nil end
    ClearCursor()
    return itemID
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

local OpenMenu   -- (below)
local Refresh    -- (below)
local Badge      -- (below)

local function Header(parent)
    local h = CreateFrame("Button", nil, parent)
    h.height = HEADER_H
    h:SetHeight(h.height)
    h:RegisterForClicks("RightButtonUp")
    local line = ns.UI.Divider(h)
    line:SetPoint("BOTTOMLEFT", 0, 2)
    line:SetPoint("BOTTOMRIGHT", 0, 2)
    h.icon = h:CreateTexture(nil, "ARTWORK")
    h.icon:SetSize(20, 20)
    h.icon:SetPoint("BOTTOMLEFT", 4, 6)
    h.name = ns.UI.Text(h, "GameFontNormal")
    h.name:SetPoint("LEFT", h.icon, "RIGHT", 6, 0)
    h.owner = ns.UI.Text(h, "GameFontDisableSmall")
    h.owner:SetPoint("LEFT", h.name, "RIGHT", 8, 0)
    h.edit = ns.UI.Button(h, "Edit", 54, 20)
    h.edit:SetPoint("BOTTOMRIGHT", -2, 5)
    h.edit:SetScript("OnClick", function(self) if h.pocket then OpenMenu(self, h.pocket) end end)
    h:SetScript("OnClick", function(self) if self.pocket then OpenMenu(self, self.pocket) end end)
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
            tip:AddLine(p.live[l.key] and "This pocket lives in this loadout. Click: not any more."
                or "Not in this loadout. Click: it lives here too.", 1, 1, 1, true)
        end)
        b.key = l.key
        h.loadouts[i] = b
        previous = b
    end
    return h
end

local function Row(parent, narrow)
    local row = ns.UI.Row(parent, ROW_H)
    row.narrow = narrow
    row.item = ns.UI.ItemIcon(row, 24)
    row.item:SetPoint("LEFT", 28, 0)
    row:Track(row.item)
    row.name = ns.UI.Text(row, "GameFontHighlight")
    row.name:SetPoint("LEFT", row.item, "RIGHT", 8, 0)
    row.name:SetPoint("RIGHT", narrow and -64 or -90, 0)
    row.have = ns.UI.Text(row, "GameFontDisableSmall")
    row.have:SetJustifyH("RIGHT")
    row.have:SetPoint("RIGHT", -34, 0)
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
    ns.UI.Tooltip(row.remove, { "Take it out of the pocket" })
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
            tip:AddLine("Every item of this category.", 1, 1, 1, true)
        end
    end)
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

-- a slot to drop an item on (asGroup: its category): a frame in the pocket's colour around one faint
-- item, or around four small ones; beside it a white title and a grey line of what it does
local function Slot(parent, title, sub, asGroup)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(36, 36)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints()
    b.bg:SetColorTexture(0, 0, 0, 0.5)
    if asGroup then
        Grid(b, 36, 0.55)
        Badge(b, 14)
    else
        local one = b:CreateTexture(nil, "ARTWORK", nil, 1)
        one:SetPoint("TOPLEFT", 4, -4)
        one:SetPoint("BOTTOMRIGHT", -4, 4)
        one:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
        one:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        one:SetAlpha(0.55)
    end
    b.border = b:CreateTexture(nil, "OVERLAY")
    b.border:SetPoint("TOPLEFT", -2, 2)
    b.border:SetPoint("BOTTOMRIGHT", 2, -2)
    b.border:SetTexture("Interface\\Common\\WhiteIconFrame")
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    b.title = ns.UI.Text(parent, "GameFontHighlight")
    b.title:SetPoint("TOPLEFT", b, "TOPRIGHT", 10, -2)
    b.title:SetText(title)
    b.sub = ns.UI.Text(parent, "GameFontDisableSmall")
    b.sub:SetPoint("TOPLEFT", b.title, "BOTTOMLEFT", 0, -3)
    b.sub:SetText(sub)
    -- the pocket's colour on the frame
    function b:Tint(c)
        self.border:SetVertexColor(c[1], c[2], c[3], 1)
    end
    local function Take()
        local itemID = CursorItem()
        local p = parent.pocket
        if itemID and p then ns.PocketAdd(p, itemID, asGroup) end
    end
    b:SetScript("OnReceiveDrag", Take)
    b:SetScript("OnClick", Take)
    ns.UI.Tooltip(b, { title, asGroup and "Drop an item here: every item of its category goes into the pocket (all leather, all potions...)."
        or "Drop an item here: just this item goes into the pocket." })
    return b
end

local function Drop(parent, narrow)
    local f = CreateFrame("Frame", nil, parent)
    f.height = DROP_H
    f:SetHeight(f.height)
    f.item = Slot(f, narrow and "An item" or "Drop an item", "Just this item", false)
    f.item:SetPoint("LEFT", narrow and 8 or 28, 0)
    f.group = Slot(f, narrow and "Its category" or "Drop for its category", "Every item like it", true)
    f.group:SetPoint("LEFT", f, "CENTER", narrow and 0 or -4, 0)
    return f
end

---------------------------------------------------------------------------
-- The menu of a pocket, and its popups
---------------------------------------------------------------------------

local editing

-- a new pocket asks for its name first (owner, 0.1.239); make(name) makes it. Okay waits for a name
local making

local function Box(dialog)
    return dialog.editBox or dialog.EditBox or (dialog.GetEditBox and dialog:GetEditBox())
end

local function Button1(dialog)
    return dialog.button1 or (dialog.GetButton1 and dialog:GetButton1()) or (dialog.ButtonContainer and dialog.ButtonContainer.Button1)
end

local function Make(name)
    name = name and strtrim and strtrim(name) or name
    if not (making and name and name ~= "") then return false end
    local make = making
    making = nil
    make(name)
    return true
end

StaticPopupDialogs["BAGBUDDY_NEW_POCKET"] = {
    text = "Name of the new %s:",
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
        Make(box and box:GetText())
    end,
    OnHide = function() making = nil end,
    EditBoxOnTextChanged = function(self)
        -- (the box's dialog: its parent, or one up in newer clients)
        local parent = self:GetParent()
        local b = Button1(parent) or (parent and parent.GetParent and Button1(parent:GetParent()))
        local text = self:GetText() or ""
        if b then b:SetEnabled((strtrim and strtrim(text) or text) ~= "") end
    end,
    EditBoxOnEnterPressed = function(self)
        if Make(self:GetText()) then self:GetParent():Hide() end
    end,
    EditBoxOnEscapePressed = function(self) self:GetParent():Hide() end,
}

-- ask for the name, then make(name)
function ns.AskPocketName(kindKey, make)
    making = make
    if not StaticPopup_Show("BAGBUDDY_NEW_POCKET", ns.POCKET_KIND[kindKey].label:lower()) then making = nil end
end

StaticPopupDialogs["BAGBUDDY_RENAME_POCKET"] = {
    text = "Name of the pocket:",
    button1 = OKAY or "Okay",
    button2 = CANCEL or "Cancel",
    hasEditBox = 1,
    maxLetters = 32,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    OnShow = function(self)
        local box = self.editBox or self.EditBox or (self.GetEditBox and self:GetEditBox())
        if box and editing then
            box:SetText(editing.name or "")
            box:HighlightText()
        end
    end,
    OnAccept = function(self)
        local box = self.editBox or self.EditBox or (self.GetEditBox and self:GetEditBox())
        if box and editing then ns.RenamePocket(editing, box:GetText()) end
    end,
    EditBoxOnEnterPressed = function(self)
        local dialog = self:GetParent()
        if editing then ns.RenamePocket(editing, self:GetText()) end
        dialog:Hide()
    end,
    EditBoxOnEscapePressed = function(self) self:GetParent():Hide() end,
}

StaticPopupDialogs["BAGBUDDY_DISSOLVE_POCKET"] = {
    text = "Dissolve the pocket \"%s\"? Its items stay where they are; Bag Buddy decides for them again.",
    button1 = YES or "Yes",
    button2 = NO or "No",
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    OnAccept = function() if editing then ns.DeletePocket(editing) end end,
}

OpenMenu = function(owner, p)
    editing = p
    if not (MenuUtil and MenuUtil.CreateContextMenu) then
        return StaticPopup_Show("BAGBUDDY_RENAME_POCKET")
    end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle(p.name)
        if not p.fixed then
            root:CreateButton("Rename", function() StaticPopup_Show("BAGBUDDY_RENAME_POCKET") end)
        end
        if p.kind == "hoard" then
            root:CreateDivider()
            root:CreateTitle("Collect for")
            root:CreateRadio("Later (yourself)", function() return p.owner == nil end,
                function() ns.SetPocketOwner(p, nil) end)
            for _, c in ipairs(ns.OtherCharacters()) do
                root:CreateRadio(c.name, function() return p.owner == c.key end,
                    function() ns.SetPocketOwner(p, c.key) end)
            end
        end
        if not p.fixed then
            root:CreateDivider()
            root:CreateButton("Dissolve", function() StaticPopup_Show("BAGBUDDY_DISSOLVE_POCKET", p.name) end)
        end
    end)
end

-- "Put into a pocket" (the Clean Up window's right-click): every pocket, then a new one of each kind
function ns.PocketMenu(owner, itemID)
    if not (MenuUtil and MenuUtil.CreateContextMenu and itemID) then return end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle("Put into a pocket")
        for _, k in ipairs(ns.POCKET_KINDS) do
            for _, p in ipairs(ns.PocketsOf(k.key)) do
                root:CreateButton("|T" .. ns.PocketIcon(k.key) .. ":14|t " .. ns.PocketKindText(k.key, p.name),
                    function() ns.PocketAdd(p, itemID) end)
            end
        end
        root:CreateDivider()
        for _, k in ipairs(ns.POCKET_KINDS) do
            root:CreateButton("|T" .. ns.PocketIcon(k.key) .. ":14|t New " .. ns.PocketKindText(k.key), function()
                ns.AskPocketName(k.key, function(name) ns.PocketAdd(ns.NewPocket(k.key, name), itemID) end)
            end)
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
    quest = "INV_Misc_Note_02", open = "INV_Box_01", weapon = "INV_Sword_04", armor = "INV_Chest_Chain",
    recipe = "INV_Scroll_03", cloth = "INV_Fabric_Linen_01", leather = "INV_Misc_LeatherScrap_03",
    metal = "INV_Ore_Copper_01", herb = "INV_Misc_Herb_10", meat = "INV_Misc_Food_14",
    elemental = "INV_Elemental_Primal_Fire", enchanting = "INV_Enchant_DustStrange", parts = "INV_Gizmo_01",
    gem = "INV_Misc_Gem_01", mats = "INV_Misc_Gear_01", container = "INV_Misc_Bag_07",
    mount = "Ability_Mount_RidingHorse", other = "INV_Misc_QuestionMark", junk = "INV_Misc_Bone_01",
}

local function GroupIcon(group, p)
    for itemID in pairs(p.items) do
        if ns.GroupOf(itemID) == group then return C_Item.GetItemIconByID and C_Item.GetItemIconByID(itemID) end
    end
    if C_Container and C_Container.GetContainerNumSlots then
        for bag = 0, 5 do
            for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
                local itemID = C_Container.GetContainerItemID(bag, slot)
                if itemID and ns.GroupOf(itemID) == group then
                    local icon = C_Item.GetItemIconByID and C_Item.GetItemIconByID(itemID)
                    if icon then return icon end
                end
            end
        end
    end
    local path = "Interface\\Icons\\" .. (GROUP_ICON[group] or "INV_Misc_QuestionMark")
    if GetFileIDFromPath and not GetFileIDFromPath(path) then return "Interface\\Icons\\INV_Misc_QuestionMark" end
    return path
end

local function Contents(p)
    local out = {}
    for itemID in pairs(p.items) do
        local name, link, quality, _, _, _, _, _, _, icon = C_Item.GetItemInfo(itemID)
        table.insert(out, { itemID = itemID, label = name or ("item " .. itemID), link = link, quality = quality,
            icon = icon or (C_Item.GetItemIconByID and C_Item.GetItemIconByID(itemID)) })
    end
    table.sort(out, function(a, b) return a.label < b.label end)
    local groups = {}
    for group in pairs(p.groups) do
        local g = ns.GROUP[group]
        table.insert(groups, { group = group, label = "All " .. (g and g.label or group):lower(),
            icon = GroupIcon(group, p) })
    end
    table.sort(groups, function(a, b) return a.label < b.label end)
    for _, g in ipairs(groups) do table.insert(out, g) end
    return out
end

local function ListWidth(window)
    local width = tonumber(window.content:GetWidth()) or 0
    if width < 100 then width = window.narrow and 256 or 470 end
    return width
end

local HOME_ICON = "Interface\\Icons\\INV_Misc_Bag_EnchantedMageweave"
local HOME_ABOUT = "Tell Bag Buddy what you want, item by item or a whole category. Without a pocket, Bag Buddy decides by itself."

-- the intro at the top: icon, name, the line under it (wrapped, never cut)
local function SetIntro(window, icon, name, about)
    local intro = window.intro
    intro.icon:SetTexture(icon)
    intro.name:SetText(name)
    intro.about:SetWidth(ListWidth(window) - 58 - 24)
    -- (owner, 0.1.257: the Coffers' line is shorter, the page jumped) as tall as the longest line of
    -- any kind and of the home screen, the same height on every tab
    local aboutH = 0
    local texts = { HOME_ABOUT }
    for _, entry in ipairs(ns.POCKET_KINDS) do table.insert(texts, entry.about) end
    for _, text in ipairs(texts) do
        intro.about:SetText(text)
        aboutH = math.max(aboutH, tonumber(intro.about:GetStringHeight()) or 14)
    end
    intro.about:SetText(about)
    local textH = (tonumber(intro.name:GetStringHeight()) or 16) + 3 + aboutH
    intro.height = math.max(INTRO_H, textH + 14)
    intro:SetHeight(intro.height)
    intro.icon:ClearAllPoints()
    intro.icon:SetPoint("TOPLEFT", 6, -6)
    intro.name:ClearAllPoints()
    intro.name:SetPoint("TOPLEFT", intro.icon, "TOPRIGHT", 10, -1)
end

-- The home screen (owner, 0.1.252: when no kind is open): what pockets are, each kind with a line
-- and how much it holds (a click opens it), and the two things Bank Buddy can show
local function KindRow(window, entry)
    local row = ns.UI.Row(window.content, 50)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(28, 28)
    row.icon:SetPoint("TOPLEFT", 8, -6)
    row.icon:SetTexture(ns.PocketIcon(entry.key))
    row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    row.name = ns.UI.Text(row, "GameFontNormal")
    row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 8, 0)
    row.name:SetText(ns.PocketKindText(entry.key, entry.plural))
    row.count = ns.UI.Text(row, "GameFontDisableSmall")
    row.count:SetPoint("LEFT", row.name, "RIGHT", 8, 0)
    row.about = ns.UI.Text(row, "GameFontHighlightSmall")
    row.about:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -3)
    row.about:SetWordWrap(true)
    if row.about.SetMaxLines then row.about:SetMaxLines(0) end
    row.about:SetText(entry.about)
    if row.RegisterForClicks then row:RegisterForClicks("LeftButtonUp") end
    row:SetScript("OnClick", function()
        window.kind = entry.key
        Refresh(window)
    end)
    row.entry = entry
    return row
end

local function Settings(window)
    local f = CreateFrame("Frame", nil, window.content)
    f.header = ns.UI.SectionHeader(f)
    f.header:SetPoint("TOPLEFT", 0, -4)
    f.header:SetPoint("TOPRIGHT", 0, -4)
    f.header:Set("Show at the bank")
    f.boxes = {}
    local LINES = {
        { key = "showMoves", text = "What Pack Bags moves", sub = "A gold glow on it" },
        { key = "showPocketItems", text = "What is in a pocket", sub = "A border in its colour" },
    }
    for i, l in ipairs(LINES) do
        local box = ns.UI.Checkbox(f)
        box:SetPoint("TOPLEFT", 6, -14 - (tonumber(f.header.height) or 28) - (i - 1) * 36)
        local text = ns.UI.Text(f, "GameFontHighlight")
        text:SetPoint("TOPLEFT", box, "TOPRIGHT", 6, -1)
        text:SetText(l.text)
        local sub = ns.UI.Text(f, "GameFontDisableSmall")
        sub:SetPoint("TOPLEFT", text, "BOTTOMLEFT", 0, -2)
        sub:SetText(l.sub)
        box:SetScript("OnClick", function(self)
            ns.db[l.key] = self:GetChecked() and true or false
            ns.Fire("settings")
        end)
        box.key = l.key
        f.boxes[i] = box
    end
    f.height = 14 + (tonumber(f.header.height) or 28) + #LINES * 36 + 6
    f:SetHeight(f.height)
    return f
end

local function Home(window)
    SetIntro(window, HOME_ICON, "|cffffd100Pockets|r", HOME_ABOUT)
    window.intro.eye:Hide()
    local frames = { window.intro }
    window.kindRows = window.kindRows or {}
    local width = ListWidth(window)
    for i, entry in ipairs(ns.POCKET_KINDS) do
        local row = window.kindRows[i] or KindRow(window, entry)
        window.kindRows[i] = row
        local pockets, items = 0, 0
        for _, p in ipairs(ns.PocketsOf(entry.key)) do
            local n = 0
            for _ in pairs(p.items) do n = n + 1 end
            for _ in pairs(p.groups) do n = n + 1 end
            if n > 0 or not p.fixed then pockets = pockets + 1 end
            items = items + n
        end
        row.count:SetText(items > 0 and string.format("%d in %d", items, pockets) or "empty")
        row.about:SetWidth(width - 52)
        row.height = math.max(44, 10 + (tonumber(row.name:GetStringHeight()) or 14) + 3
            + (tonumber(row.about:GetStringHeight()) or 12) + 8)
        row:SetHeight(row.height)
        table.insert(frames, row)
    end
    window.home = window.home or Settings(window)
    for _, box in ipairs(window.home.boxes) do box:SetChecked(ns.db[box.key] and true or false) end
    table.insert(frames, window.home)
    window.headers:HideFrom(1)
    window.rows:HideFrom(1)
    window.drops:HideFrom(1)
    ns.UI.Stack(window.content, frames)
    window.new:Hide()
    window.worn:Hide()
end

Refresh = function(window)
    if not window:IsVisible() then return end
    local kind = window.kind
    if window.tabsOn then ns.SetPocketKind(kind) end
    for _, tab in ipairs(window.tabs) do tab:Paint() end
    if not kind then return Home(window) end
    for _, row in ipairs(window.kindRows or {}) do row:Hide() end
    if window.home then window.home:Hide() end
    window.new:Show()
    window.intro.eye:Show()
    window.intro.eye:Paint()
    local k = ns.POCKET_KIND[kind]

    local frames = {}
    SetIntro(window, ns.PocketIcon(kind), ns.PocketKindText(kind, k.plural), k.about)
    table.insert(frames, window.intro)

    local nh, nr, nd = 0, 0, 0
    local pockets = ns.PocketsOf(kind)
    for _, p in ipairs(pockets) do
        nh = nh + 1
        local h = window.headers:Get(nh)
        h.pocket = p
        h.icon:SetTexture(ns.PocketIcon(kind))
        h.name:SetText(ns.PocketKindText(kind, p.name))
        local owner = p.kind == "hoard" and p.owner and ns.Context().Name(p.owner)
        h.owner:SetText(p.kind == "hoard" and ("for " .. (owner or "later")) or "")
        for _, b in ipairs(h.loadouts) do
            local on = p.live[b.key] == true
            b.tex:SetDesaturated(not on)
            b.tex:SetAlpha(on and 1 or 0.35)
        end
        table.insert(frames, h)
        -- the drop slots first (owner, 0.1.241: under the contents they moved down with every drop)
        nd = nd + 1
        local d = window.drops:Get(nd)
        d.pocket = p
        d.item:Tint(k.color)
        d.group:Tint(k.color)
        table.insert(frames, d)
        for _, c in ipairs(Contents(p)) do
            nr = nr + 1
            local row = window.rows:Get(nr)
            row.pocket, row.content = p, c
            ns.UI.SetItem(row.item, c.icon, c.quality, nil)
            row.badge:SetShown(c.group ~= nil)
            row.name:SetText(c.link or c.label)
            local have = c.itemID and HaveCount(c.itemID)
            row.have:SetText(have and (row.narrow and ("x" .. have) or ("You have " .. have)) or "")
            table.insert(frames, row)
        end
    end
    window.headers:HideFrom(nh + 1)
    window.rows:HideFrom(nr + 1)
    window.drops:HideFrom(nd + 1)
    ns.UI.Stack(window.content, frames)
    window.new:SetText("New " .. k.label)
    window.worn:SetShown(kind == "pouch")
end

function ns.RefreshPockets()
    for _, panel in ipairs(panels) do Refresh(panel) end
end

-- open a kind (nil: the home screen) wherever the pockets are shown
function ns.ShowPocketKind(kind)
    for _, panel in ipairs(panels) do
        panel.kind = kind
        Refresh(panel)
    end
end

-- the home screen's tab, above the kinds (owner, 0.1.253): the pockets' own picture
local HOME_TAB = { key = "home", plural = "Pockets", icon = HOME_ICON,
    about = "What each kind of pocket is for, and what Bank Buddy shows." }

-- a kind's tab down the window's right edge (the game's side tab, as the bank's own pages; its checked
-- look says which is open: owner, 0.1.247, no colour bar)
local function SideTab(f, parent, entry)
    local kind = entry ~= HOME_TAB and entry.key or nil   -- (the home tab: no kind)
    local icon = entry.icon or ns.PocketIcon(entry.key)
    local title = kind and ns.PocketKindText(kind, entry.plural) or ("|cffffd100" .. entry.plural .. "|r")
    local ok, tab = pcall(CreateFrame, "Frame", nil, parent, "LargeSideTabButtonTemplate")
    if ok and tab and tab.Icon then
        tab.Icon:SetTexture(icon)
        tab.Icon:SetSize(30, 30)
        tab.Icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        tab:SetCustomOnMouseUpHandler(function(_, button)
            if button == "LeftButton" then
                -- (the open one again, or the home tab: the home screen)
                f.kind = f.kind ~= kind and kind or nil
                Refresh(f)
            end
        end)
    else
        tab = CreateFrame("Button", nil, parent)
        tab:SetSize(34, 34)
        tab:SetNormalTexture(icon)
        tab:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
        tab:SetScript("OnClick", function()
            f.kind = f.kind ~= kind and kind or nil
            Refresh(f)
        end)
    end
    tab.tooltipText = nil
    tab:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(title)
        GameTooltip:AddLine(entry.about, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    tab:HookScript("OnLeave", function() GameTooltip:Hide() end)
    function tab:Paint()
        local on = f.kind == kind
        if self.SetChecked then self:SetChecked(on) else self:SetAlpha(on and 1 or 0.7) end
    end
    return tab
end

-- the pockets in a page (f: content and footer, as ns.UI.Page makes them); narrow: Bank Buddy's
-- right side (shorter words, smaller buttons); tabsOn: the window whose right edge gets the kinds'
-- tabs, from the top (owner, 0.1.247: ours first, the bank's own page tabs under them; f.lastTab)
function ns.PocketPanel(f, narrow, tabsOn)
    f.kind, f.narrow, f.tabsOn = nil, narrow, tabsOn   -- (nil: the home screen)
    f.tabs = {}
    local above
    -- the home screen's tab first (owner, 0.1.253), then the kinds
    local list = { HOME_TAB }
    for _, entry in ipairs(ns.POCKET_KINDS) do table.insert(list, entry) end
    for i, entry in ipairs(list) do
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
    f.lastTab = above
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
        GameTooltip:SetText("Show what is in these pockets")
        GameTooltip:AddLine(ns.db.showPocketItems and "On: your items in them get a border in this colour. Click: off."
            or "Off. Click: your items in them get a border in this colour.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    eye:SetScript("OnLeave", function() GameTooltip:Hide() end)
    f.intro.eye = eye
    f.headers = ns.UI.Pool(function() return Header(f.content) end)
    f.rows = ns.UI.Pool(function() return Row(f.content, narrow) end)
    f.drops = ns.UI.Pool(function() return Drop(f.content, narrow) end)

    f.new = ns.UI.Button(f.footer, "New Pouch", narrow and 120 or 140, 22)
    f.new:SetPoint("RIGHT", 0, 0)
    f.new:SetScript("OnClick", function()
        local k = f.kind
        ns.AskPocketName(k, function(name) ns.NewPocket(k, name) end)
    end)
    f.worn = ns.UI.Button(f.footer, narrow and "What you wear" or "What you wear now", narrow and 130 or 160, 22)
    f.worn:SetPoint("RIGHT", f.new, "LEFT", -6, 0)
    f.worn:SetScript("OnClick", function()
        ns.AskPocketName("pouch", function(name) ns.PocketFromWorn(name) end)
    end)
    ns.UI.Tooltip(f.worn, { "What you wear now", "A new pouch with the gear you are wearing: tick a loadout and Pack Bags takes it out for it." })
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
