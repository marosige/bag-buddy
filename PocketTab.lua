--[[
Bag Buddy - the pockets (full mode): the right side of live and remembered Bank Buddy.
Side tabs down the window's right edge switch between the kinds (each its own icon and colour); the
list starts with the kind's line of what it is for, then its pockets. (owner, 2026-12-20: the rows of
names, arrows and Xs looked like an old menu) each list is a small bag: a card with its name on top and
its contents as item slots, in the order your bags get them; the empty slots take more.
]]

local ADDON, ns = ...

local panels = {}   -- every place that shows the pockets (Bank Buddy's right side)
local INTRO_H, INTRO_X = 46, 14
-- a list's card: its title line, a slot, the air around and between the slots, the air under the card
local HEAD, CELL, PAD, GAP, UNDER = 28, 36, 9, 4, 8
local TOP = 8   -- (the air over a list's head line, as a Bank / Sell group has)

-- how many slots fit a card of this width, and the gap that ends the last one at the card's edge
function ns.PocketColumns(width)
    local room = width - 2 * PAD
    local cols = math.max(1, math.floor((room + GAP) / (CELL + GAP)))
    local gap = cols > 1 and math.floor((room - cols * CELL) / (cols - 1)) or 0
    return cols, math.max(GAP, math.min(gap, 10))
end

-- the rows of slots a list shows: like a bag there is always an empty one for the next thing
function ns.PocketRows(count, cols, least, readOnly)
    return math.max(least or 1, math.ceil((count + (readOnly and 0 or 1)) / cols))
end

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

-- (owner, 2026-12-25: "I cannot tell why it is in my bank") the mouse on a list, its title, a group or one slot lights the
-- items that list has taken (ApplyLists' e.claim: not one another list took first), in the kind's colour (Settings >
-- Your items turns it off). Only your own lists can be shown on your items.
local function Light(owner, kind, match)
    if owner and owner ~= ns.CharKey() then return end
    ns.Spotlight({ color = ns.POCKET_KIND[kind].color, icon = ns.PocketIcon(kind), match = function(e)
        return e.claim ~= nil and match(e.claim, e.hits)
    end })
end

local function Unlight() ns.Spotlight(nil) end

-- what(): the list and, for a slot or a group, the test of a claim; nil for the whole list
local function Lights(frame, what)
    frame:HookScript("OnEnter", function()
        local p, match = what()
        if not p then return end
        Light(ns.PocketOwner(p), p.kind, function(claim, hits)
            local mine = claim.p == p
            -- (owner, 2026-12-26: Supplies and Dungeon supplies both keep the bank's potions there, so both light them,
            -- the reserve too: lists that name a thing the same way share it)
            for _, hit in ipairs(not mine and hits or {}) do
                if hit.p == p and hit.key == claim.key then mine = true end
            end
            return mine and (not match or match(claim)) or false
        end)
    end)
    frame:HookScript("OnLeave", Unlight)
end

-- The open kind's heading (owner, 2026-12-20: "more modern: the picture in it is the one on the tab"): no picture,
-- the name large, its line quiet under it, on a plate like the lists' cards with the kind's colour at its left
local function Intro(parent)
    local f = CreateFrame("Frame", nil, parent)
    f.height = INTRO_H
    f:SetHeight(f.height)
    f.plate = f:CreateTexture(nil, "BACKGROUND")
    f.plate:SetAllPoints()
    f.plate:SetColorTexture(0, 0, 0, 0.45)
    f.wash = f:CreateTexture(nil, "BACKGROUND", nil, 1)
    f.wash:SetAllPoints()
    f.bar = f:CreateTexture(nil, "ARTWORK")
    f.bar:SetWidth(3)
    f.bar:SetPoint("TOPLEFT")
    f.bar:SetPoint("BOTTOMLEFT")
    f.name = ns.UI.Text(f, _G.GameFontNormalHuge and "GameFontNormalHuge" or "GameFontNormalLarge")
    f.name:SetPoint("TOPLEFT", INTRO_X, -8)
    -- (owner, 0.1.248: the whole line, never cut with "...": it wraps, and the heading grows with it)
    f.about = ns.UI.Text(f, "GameFontHighlightSmall")
    f.about:SetPoint("TOPLEFT", f.name, "BOTTOMLEFT", 0, -4)
    f.about:SetWordWrap(true)
    if f.about.SetMaxLines then f.about:SetMaxLines(0) end
    return f
end

local Refresh    -- (below)
local TakeCursor, CardMenu, ListDragStart, DragStop, CancelDrag, dragging   -- (below)

local function PanelRequest(panel, p, anchor)
    local owner, active = ns.PocketOwner(p), ns.CharKey()
    local stamp = panel and panel.pocketEpoch
    return function()
        return panel and panel:IsVisible() and panel.pocketEpoch == stamp
            and ns.CharKey() == active and (panel.characterKey or active) == owner
            and ns.PocketExists(p, owner) and (not anchor or (anchor:IsVisible() and anchor.pocket == p))
    end
end

-- (owner, 2026-12-20: a Carry list and a Bank / Sell group are the same thing: a line with a fold arrow, a name, a gear, a
-- thin line under it and the kind's colour at its left; Carry adds the loadouts) the one look of a head line
local HEAD_FONT = "GameFontNormal"
local function HeadLook(f)
    local trim = ns.FLAG_TRIM
    f.line = f:CreateTexture(nil, "ARTWORK")
    f.line:SetHeight(1)
    f.line:SetPoint("BOTTOMLEFT", 0, 1)
    f.line:SetPoint("BOTTOMRIGHT", 0, 1)
    f.line:SetColorTexture(trim[1], trim[2], trim[3], 0.55)
    f.light = f:CreateTexture(nil, "HIGHLIGHT")
    f.light:SetAllPoints()
    f.light:SetColorTexture(trim[1], trim[2], trim[3], 0.13)
    f.fold = f:CreateTexture(nil, "ARTWORK")
    f.fold:SetSize(14, 14)
    f.fold:SetPoint("LEFT", 10, 0)
    f.name = ns.UI.Text(f, HEAD_FONT)
    f.name:SetPoint("LEFT", f.fold, "RIGHT", 6, 0)
    f.count = ns.UI.Text(f, "GameFontDisableSmall")
    f.menu = CreateFrame("Button", nil, f)
    f.menu:SetSize(16, 16)
    f.menu:SetPoint("RIGHT", -8, 0)
    f.menu.tex = f.menu:CreateTexture(nil, "ARTWORK")
    f.menu.tex:SetAllPoints()
    if not ns.SetAtlas(f.menu.tex, "questlog-icon-setting") then
        f.menu.tex:SetTexture("Interface\\Buttons\\UI-OptionsButton")
    end
    f.menu.tex:SetAlpha(0.6)
    f.menu:SetScript("OnEnter", function(self) self.tex:SetAlpha(1) end)
    f.menu:SetScript("OnLeave", function(self) self.tex:SetAlpha(0.6) end)
    -- kind: its colour at the left edge and in the tint; collapsed: the plus; count: how many it holds when folded
    -- (Light: nothing folds, so the fold sign is a lock, or an arrow back for what moves to the bank)
    function f:Fixed(arrow)
        local ok = false
        if not rawget(self, "fold2") then
            self.fold2 = self:CreateTexture(nil, "ARTWORK")
            self.fold2:SetSize(16, 16)
            self.fold2:SetPoint("LEFT", self.fold, "RIGHT", 2, 0)
        end
        self.fold2:Hide()
        self.name:SetPoint("LEFT", self.fold, "RIGHT", 6, 0)
        if arrow then
            -- (what goes to the bank: the bank's own picture)
            self.fold:SetTexture(ns.PocketIcon("bank"))
        else
            ok = ns.SetAtlas(self.fold, "UI-LFG-PadLock") or ns.SetAtlas(self.fold, "VignetteLoot-locked")
            if not ok then self.fold:SetTexture("Interface\\PetBattles\\PetBattle-LockIcon") end
        end
        self.fold:SetTexCoord(0, 1, 0, 1)
        self.fold:Show()
    end
    function f:Look(kind, collapsed, count)
        if rawget(self, "fold2") then self.fold2:Hide() end
        if not ns.SetAtlas(self.fold, collapsed and "QuestLog-icon-expand" or "QuestLog-icon-shrink") then
            self.fold:SetTexture(collapsed and "Interface\\Buttons\\UI-PlusButton-Up" or "Interface\\Buttons\\UI-MinusButton-Up")
        end
        self.count:SetText(collapsed and tostring(count or 0) or "")
    end
end

-- One list: a title line; its slots lie under it (Cell, Empty). Bank and Sell are one list each
-- and have no title line.
local function Header(parent)
    local h = CreateFrame("Button", nil, parent)
    h.height = HEAD
    h:SetHeight(h.height)
    local trim = ns.FLAG_TRIM
    -- (the card has no plate or edge of its own now: the head line carries the look)
    h.card = h:CreateTexture(nil, "BACKGROUND")
    h.card:SetPoint("TOPLEFT", 0, 0)
    h.card:SetPoint("BOTTOMRIGHT", 0, UNDER)
    h.card:SetColorTexture(0, 0, 0, 0)
    -- a drop is welcome here: the whole card warms
    h.glow = h:CreateTexture(nil, "BACKGROUND", nil, 2)
    h.glow:SetAllPoints(h.card)
    h.glow:SetColorTexture(trim[1], trim[2], trim[3], 0.22)
    h.glow:Hide()
    h.answersHeld = true
    h:SetScript("OnReceiveDrag", function() TakeCursor(h) end)
    h:SetScript("OnClick", function() TakeCursor(h) end)

    -- the title line: a click folds the list, a drag moves it among the lists, a right click is its menu
    local t = CreateFrame("Button", nil, h)
    h.title = t
    t:SetPoint("TOPLEFT", h, "TOPLEFT", PAD, -TOP)
    t:SetPoint("TOPRIGHT", h, "TOPRIGHT", -PAD, -TOP)
    t:SetHeight(HEAD)
    HeadLook(t)
    h.fold, h.name, h.count, h.menu = t.fold, t.name, t.count, t.menu
    if t.RegisterForClicks then t:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
    t:RegisterForDrag("LeftButton")
    t:SetScript("OnClick", function(_, button)
        if h.mirror or TakeCursor(h) or not h.pocket then return end
        if ns.Enchanted() then return end   -- (Light: nothing folds, nothing has a menu)
        if button == "RightButton" then CardMenu(h) return end
        h.pocket.collapsed = not h.pocket.collapsed or nil
        ns.RefreshPockets()
    end)
    t.answersHeld = true
    t:SetScript("OnReceiveDrag", function() TakeCursor(h) end)
    t:SetScript("OnDragStart", function() if not ns.Enchanted() then ListDragStart(h) end end)
    t:SetScript("OnDragStop", function() DragStop() end)
    ns.UI.Tooltip(t, function(tip)
        local p = h.pocket
        if not p or ns.Enchanted() then return false end
        tip:SetText(p.name)
        if h.mirror then
            tip:AddLine("Edit it on the Carry page.", 1, 1, 1, true)
        elseif p.kind == "carry" and not p.fixed then
            tip:AddLine("The first list is the first in your bags: drag it up or down.", 1, 1, 1, true)
        end
    end)

    local function Whole() return h.pocket end
    Lights(t, Whole)
    if h.EnableMouse then h:EnableMouse(true) end
    Lights(h, Whole)

    -- its menu: rename, move, delete
    h.menu:SetScript("OnClick", function() CardMenu(h) end)
    Lights(h.menu, Whole)
    ns.UI.Tooltip(h.menu, function(tip) tip:SetText((h.pocket and h.pocket.kind == "carry") and "Rename, move or delete the group" or "Rename, move or delete the list") end)
    function h:Rename()
        local p = self.pocket
        if not p or p.fixed then return end
        StaticPopup_Show("BAGBUDDY_RENAME_POCKET", nil, nil, { pocket = p, valid = PanelRequest(self.panel, p, self) })
    end
    function h:Delete()
        local p = self.pocket
        if not p or p.fixed then return end
        StaticPopup_Show("BAGBUDDY_DISSOLVE_POCKET", p.name, nil, { pocket = p, valid = PanelRequest(self.panel, p, self) })
    end

    -- the loadouts it lives in: lit pictures, a click switches one
    h.loadouts = {}
    local previous
    for i = #ns.LOADOUTS, 1, -1 do
        local l = ns.LOADOUTS[i]
        local b = CreateFrame("Button", nil, t)
        b:SetSize(18, 18)
        b:SetPoint("RIGHT", previous or h.menu, "LEFT", previous and -3 or -8, 0)
        b.tex = b:CreateTexture(nil, "ARTWORK")
        b.tex:SetAllPoints()
        b.tex:SetTexture(l.icon)
        b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
        b:SetScript("OnClick", function()
            local p = h.pocket
            if p and not h.mirror then ns.SetPocketLive(p, l.key, not p.live[l.key]) end
        end)
        Lights(b, Whole)
        ns.UI.Tooltip(b, function(tip)
            local p = h.pocket
            if not p then return end
            tip:SetText(ns.LoadoutText(l))
            -- (owner, 0.1.322: lists for the bags and the bank are usually each other's mirror) a
            -- Carry list says both sides: lit = in your bags, unlit = in the bank
            local on = p.live[l.key]
            if h.mirror then
                tip:AddLine((on and "In your bags in this loadout." or "In the bank in this loadout.")
                    .. " Edit it on the Carry page.", 1, 1, 1, true)
            elseif p.kind == "carry" then
                tip:AddLine(on and "In your bags in this loadout. Click: in the bank."
                    or "In the bank in this loadout. Click: in your bags.", 1, 1, 1, true)
            else
                tip:AddLine(on and "On for this loadout. Click: off."
                    or "Off for this loadout: Bag Buddy decides. Click: on.", 1, 1, 1, true)
            end
        end)
        b.key = l.key
        h.loadouts[i] = b
        previous = b
    end

    -- plain: no title line; mirror: a Carry list on the Bank page, read only, lit where it is banked
    function h:Fill(window, p, plain, mirror, count)
        self.pocket, self.panel, self.mirror = p, window, mirror
        self.glow:Hide()
        self.title:SetShown(not plain)
        if plain then return end
        self.title:Look(p.kind, p.collapsed and not ns.Enchanted() and not mirror, count)
        if ns.Enchanted() or mirror then self.title:Fixed(false) end
        local own = not p.fixed and not mirror
        self.menu:SetShown(own and not ns.Enchanted())
        self.name:SetText(p.name)
        local always = ns.PocketAlways(p)
        local right = always and self.menu or self.loadouts[1]
        self.count:ClearAllPoints()
        self.count:SetPoint("RIGHT", right, "LEFT", -10, 0)
        -- (owner, 2026-12-20: "Dungeon suppli..." was cut) the name has the room up to the icons unless the count shows
        self.name:ClearAllPoints()
        self.name:SetPoint("LEFT", self.fold, "RIGHT", 6, 0)
        if p.collapsed and not mirror then
            self.name:SetPoint("RIGHT", self.count, "LEFT", -6, 0)
        else
            self.name:SetPoint("RIGHT", right, "LEFT", -6, 0)
        end
        for _, b in ipairs(self.loadouts) do
            b:SetShown(not always and not ns.Enchanted())
            local on = p.live[b.key] == true
            if mirror then on = not on end
            b.tex:SetDesaturated(not on)
            b.tex:SetAlpha(on and 1 or 0.3)
        end
    end
    return h
end

-- (owner, 0.1.288: a Send list should say who gets it) under a Send list's name: whom it goes to,
-- each with class icon, colour and level; a click picks
local function Recipients(parent)
    local r = ns.UI.Row(parent, 26)
    r.label = ns.UI.Text(r, "GameFontNormalSmall")
    r.label:SetPoint("TOPLEFT", PAD, -8)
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
        self.card = p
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
    local function Whose() return r.card end
    Lights(r, Whose)
    Lights(r.choose, Whose)

    return r
end

-- Dragging: a slot onto a slot of its list takes that place in the order, onto another list it moves
-- there; a list's title onto another list takes its place. The picture follows the mouse and the list
-- under it warms.
local ghost, aimed
local held   -- an item of a saved bank at the mouse (ns.HoldItem, below)

-- the card under the mouse that may take what is dragged
local function Target(panel)
    local headers = panel and panel.headers and panel.headers.frames
    for _, h in ipairs(headers or {}) do
        if h:IsVisible() and h.pocket and not h.mirror and h:IsMouseOver() then return h end
    end
end

local function Aim(h)
    if aimed == h then return end
    if aimed then aimed.glow:Hide() end
    aimed = h
    if h then h.glow:Show() end
end

-- Where a dragged slot would land in its list (owner, 2026-12-20: the slot it takes the place of was lit, but in the game a
-- lit slot means a swap): a line between two slots, upright for an item, flat for a category. The slots do not light while
-- one is dragged.
local mark
local function Mark(drag)
    local target
    if drag and drag.content and drag.row and drag.panel and drag.panel.rows then
        for _, other in ipairs(drag.panel.rows.frames) do
            if other ~= drag.row and other:IsVisible() and other.pocket == drag.from and other.content and other:IsMouseOver() then
                target = other
                break
            end
        end
    end
    if drag and drag.panel and drag.panel.rows then
        for _, cell in ipairs(drag.panel.rows.frames) do
            local light = cell.GetHighlightTexture and cell:GetHighlightTexture()
            if light then light:SetAlpha(0) end
        end
    end
    drag.over, drag.side = nil, nil
    if not target then
        if mark then mark:Hide() end
        return
    end
    -- the cursor in the left half of a slot: the line is before it, in the right half: after it
    local x = GetCursorPosition() / (target:GetEffectiveScale() or 1)
    local center = (tonumber((target:GetLeft())) or 0) + CELL / 2
    drag.over, drag.side = target, x < center and "before" or "after"
    if not mark then
        mark = CreateFrame("Frame", nil, target:GetParent())
        mark.tex = mark:CreateTexture(nil, "OVERLAY")
        mark.tex:SetAllPoints()
        mark.tex:SetColorTexture(1, 0.85, 0.35, 1)
    end
    mark:SetParent(target:GetParent())
    mark:SetFrameLevel((tonumber((target:GetFrameLevel())) or 1) + 6)
    -- (items and categories alike: the slots lie side by side in a row, so the line stands upright between two of them)
    local before = drag.side == "before"
    mark:ClearAllPoints()
    mark:SetSize(3, CELL)
    mark:SetPoint("CENTER", target, before and "LEFT" or "RIGHT", before and -2 or 2, 0)
    mark:Show()
end

local function Ghost()
    if ghost then return ghost end
    ghost = CreateFrame("Frame", nil, UIParent)
    ghost:SetSize(CELL, CELL)
    ghost:SetFrameStrata("TOOLTIP")
    ghost:SetAlpha(0.85)
    ghost.icon = ghost:CreateTexture(nil, "ARTWORK")
    ghost.icon:SetAllPoints()
    ghost.text = ns.UI.Text(ghost, "GameFontNormal")
    ghost.text:SetPoint("LEFT", 8, 0)
    ghost:SetScript("OnUpdate", function(self)
        local x, y = GetCursorPosition()
        local scale = UIParent:GetEffectiveScale()
        self:ClearAllPoints()
        self:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x / scale + 8, y / scale - 8)
        if dragging and dragging.list then
            ns.ListMark(dragging)
        elseif dragging then
            Aim(Target(dragging.panel))
            Mark(dragging)
        elseif held then
            local card
            for _, panel in ipairs(panels) do card = card or (panel:IsVisible() and Target(panel)) or nil end
            Aim(card)
        end
    end)
    ghost:Hide()
    return ghost
end

-- "my level" -> "My level"
local function Capital(text) return text:sub(1, 1):upper() .. text:sub(2) end

-- a fit's words with its badge in front, as the slots show it (owner, 2026-12-20: so the signs are learnt where you choose)
local ALL_SIGN = "Interface\\AddOns\\BagBuddy\\fit-all.tga"
local function Signed(fit)
    local text = Capital(fit.label)
    return fit.icon and ("|T" .. fit.icon .. ":16|t " .. text) or text
end

local function MenuTip(button, title, about)
    if not (button and button.SetTooltip and about) then return end
    button:SetTooltip(function(tip)
        tip:SetText(title)
        tip:AddLine(about, 1, 1, 1, true)
    end)
end

-- What a dropped item goes on the list as (owner: "not only this potion or all potions: the ones for me, smaller
-- and bigger than mine"): the item alone, then the filters it can go by (ns.PocketChoices), the narrowest first and
-- open, the wider ones a step further; each with which of them, the one this item is marked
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
        local choices = ns.PocketChoices(itemID, link, owner)
        local name = choices.item or ("item " .. itemID)
        -- (owner, 2026-12-20: every kind gets its own section, each with its picture in front: the item, then the
        -- narrowest filter, then the wider ones)
        local function Picture(icon) return icon and ("|T" .. icon .. ":18|t ") or "" end
        local itemIcon = C_Item.GetItemIconByID and C_Item.GetItemIconByID(itemID)
        root:CreateTitle(Picture(itemIcon) .. name)
        root:CreateButton("Only " .. name, function() Choose(nil) end)
        if not choices.item then
            root:CreateTitle("Item details are not loaded yet: try again in a moment.")
            return
        end
        local function Fits(parent, f)
            local all = parent:CreateButton("|T" .. ALL_SIGN .. ":16|t All " .. ns.FilterWords(f.key), function() Choose(f.key) end)
            MenuTip(all, f.label, ns.Filter(f.key).about)
            for _, fit in ipairs(f.fits or {}) do
                local key = f.key .. "@" .. fit.key
                local b = parent:CreateButton(Signed(fit) .. (f.fit == fit.key and " |cff66dd66(this one)|r" or ""),
                    function() Choose(key) end)
                MenuTip(b, f.label .. ": " .. fit.label, fit.about)
            end
        end
        for _, f in ipairs(choices.filters) do
            root:CreateDivider()
            root:CreateTitle(Picture(f.icon) .. f.label)
            Fits(root, f)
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

-- how many an entry asks for, in words
local function HowMany(p, c)
    local n = ns.PocketAmountOf(p, c.key)
    if not n then return "all" end
    local filter = c.group and ns.Filter(c.group)
    return ns.AmountWord(n, filter and filter.amount == "each", c.itemID and ns.Facts(c.itemID).maxStack == 1)
end

-- what a click on a slot opens: which ones of it, how many (a rule, not a move: the items stay where they are
-- until you pack), another list to move it to, off the list
function ns.PocketEntryMenu(anchor, p, c, valid)
    if not (p and c) or (valid and not valid()) then return end
    if not (MenuUtil and MenuUtil.CreateContextMenu) then
        ns.Print("the menu is unavailable; nothing was changed.")
        return
    end
    local owner, active = ns.PocketOwner(p), ns.CharKey()
    local key = c.key
    local function Do(change)
        if ns.CharKey() ~= active or not ns.PocketExists(p, owner) or (valid and not valid()) then
            ns.Print("the list changed; nothing was changed.")
            return
        end
        change()
    end
    MenuUtil.CreateContextMenu(anchor, function(_, root)
        root:CreateTitle(c.label)
        local filter = c.group and ns.Filter(c.group)
        local fits = c.group and ns.FilterFits(c.group)
        if fits then
            local function Is(fit) local f = ns.Filter(key:sub(3)) return f ~= nil and f.fit == fit end
            local function Set(fit) Do(function() key = ns.PocketSetFit(p, key, fit) or key end) end
            root:CreateRadio("All of them", function() return Is(nil) end, function() Set(nil) end)
            for _, fit in ipairs(fits) do
                local b = root:CreateRadio(Signed(fit), function() return Is(fit.key) end, function() Set(fit.key) end)
                MenuTip(b, filter.node.label .. ": " .. fit.label, fit.about)
            end
            root:CreateDivider()
        end
        if ns.PocketCanAsk(p, key) then
            local each = filter and filter.amount == "each"
            local pieces = c.itemID and ns.Facts(c.itemID).maxStack == 1
            local many = root:CreateButton("Quantity: " .. HowMany(p, c))
            if many then
                many:CreateRadio("All", function() return ns.PocketAmountOf(p, key) == nil end,
                    function() Do(function() ns.PocketSetAmount(p, key, "all") end) end)
                for _, n in ipairs(ns.POCKET_AMOUNTS) do
                    local count = n
                    many:CreateRadio(ns.AmountWord(count, each, pieces), function() return ns.PocketAmountOf(p, key) == count end,
                        function() Do(function() ns.PocketSetAmount(p, key, count) end) end)
                end
            end
        end
        -- (owner, 2026-12-20: one "Move to", in parts) a group of this list, then any other list, of any kind
        local move
        local function Move()
            move = move or root:CreateButton("Move to")
            return move
        end
        -- (owner: "then move it out of Sell"; 2026-12-20: a section per kind in its colour, its lists, and a new one) any
        -- other list, of any kind
        local content = { itemID = c.itemID, group = c.group and key:sub(3) }
        local first = true
        local entryKey = c.group and ("g:" .. key:sub(3)) or ("i:" .. tostring(c.itemID))
        for _, k in ipairs(ns.POCKET_KINDS) do
            if not (filter and filter.node.sendOnly and k.key ~= "send") and Move() then
                if not first then move:CreateDivider() end
                first = false
                move:CreateTitle(ns.PocketKindText(k.key, k.label))
                local one = k.single and ns.PocketsOf(k.key, owner)[1]
                local groups = {}
                if one and one.sections and next(one.sections) then
                    for _, g in ipairs(ns.PocketSections(one)) do if g.id then table.insert(groups, g) end end
                end
                if #groups > 0 then
                    -- (owner, 2026-12-20: the groups of Bank and Sell under their own name, no "no group": what has none lies in Other)
                    local here = one == p and ns.PocketSectionOf(p, key) or nil
                    for _, g in ipairs(groups) do
                        local id = g.id
                        local function Go()
                            Do(function()
                                if not ns.PocketExists(one, owner) then return end
                                if one ~= p then ns.PocketMove(p, one, content, c.group ~= nil) end
                                ns.PocketToSection(one, entryKey, id)
                            end)
                        end
                        if one == p then
                            move:CreateRadio(g.name, function() return here == id end, Go)
                        else
                            move:CreateButton("|T" .. ns.PocketIcon(k.key) .. ":14|t " .. g.name, Go)
                        end
                    end
                else
                    for _, q in ipairs(ns.PocketsOf(k.key, owner)) do
                        if q ~= p then
                            local to = q
                            move:CreateButton("|T" .. ns.PocketIcon(k.key) .. ":14|t " .. to.name, function()
                                Do(function()
                                    if ns.PocketExists(to, owner) then ns.PocketMove(p, to, content, c.group ~= nil) end
                                end)
                            end)
                        end
                    end
                end
                if k.single then
                    -- (one list: a new group in it)
                    local list = ns.PocketsOf(k.key, owner)[1]
                    if list then
                        move:CreateButton(ns.PocketKindText(k.key, "+  New group"), function()
                            Do(function()
                                ns.AskGroupName(function(name)
                                    if not ns.PocketExists(list, owner) then return end
                                    local id = ns.PocketAddSection(list, name)
                                    if list ~= p then ns.PocketMove(p, list, content, c.group ~= nil) end
                                    if id then ns.PocketToSection(list, c.group and ("g:" .. key:sub(3)) or ("i:" .. c.itemID), id) end
                                end)
                            end)
                        end)
                    end
                else
                    move:CreateButton(ns.PocketKindText(k.key, k.key == "carry" and "+  New group" or "+  New list"), function()
                        Do(function()
                            ns.NewPocketFor(k.key, anchor, function(newList)
                                if newList and ns.PocketExists(p, owner) then ns.PocketMove(p, newList, content, c.group ~= nil) end
                            end, owner, valid)
                        end)
                    end)
                end
            end
        end
        -- (owner, 2026-12-20: the X on the slot is gone; this is the one way, last, in a red that fits the game)
        root:CreateButton("|cffd9604cTake it off the list|r", function()
            Do(function()
                if c.group then ns.PocketRemoveGroup(p, key:sub(3)) else ns.PocketRemoveItem(p, c.itemID) end
            end)
        end)
    end)
end

-- a list's own menu
CardMenu = function(h)
    local p = h.pocket
    if not p or p.fixed or h.mirror or not (MenuUtil and MenuUtil.CreateContextMenu) then return end
    local valid = PanelRequest(h.panel, p, h)
    local function Do(change)
        return function()
            if not valid() then ns.Print("the list changed; nothing was changed.") return end
            change()
        end
    end
    MenuUtil.CreateContextMenu(h.menu, function(_, root)
        root:CreateTitle(p.name)
        root:CreateButton("Rename", Do(function() h:Rename() end))
        if p.kind == "carry" then
            root:CreateButton("Move up", Do(function() ns.MovePocket(p, -1) end))
            root:CreateButton("Move down", Do(function() ns.MovePocket(p, 1) end))
        end
        root:CreateDivider()
        root:CreateButton("Delete", Do(function() h:Delete() end))
    end)
end

-- a click on an empty slot: the filters, without an item at hand: what it is, then which of them. A tick is on the
-- list; the menu stays open for the next one
function ns.PocketCategoryMenu(anchor, p, valid)
    if not p or (valid and not valid()) or not (MenuUtil and MenuUtil.CreateContextMenu) then return end
    local function Tick(parent, key, text)
        local filter = ns.Filter(key)
        local b = parent:CreateCheckbox(text or filter.label,
            function() return p.groups[key] == true or (p.amounts ~= nil and p.amounts[key] ~= nil) end,
            function()
                if valid and not valid() then ns.Print("the list changed; nothing was changed.") return end
                if p.groups[key] or (p.amounts and p.amounts[key]) then ns.PocketRemoveGroup(p, key) else ns.PocketAddGroup(p, key) end
            end)
        MenuTip(b, filter.label, filter.about)
    end
    local function Node(parent, key, text)
        local node = ns.FILTER_NODES[key]
        local fits = node.fits and ns.FIT_SETS[node.fits]
        if not fits then return Tick(parent, key, text) end
        local sub = parent:CreateButton(text or node.label)
        if not sub then return end
        Tick(sub, key, "All of them")
        for _, fit in ipairs(fits) do Tick(sub, key .. "@" .. fit.key, Signed(fit)) end
    end
    MenuUtil.CreateContextMenu(anchor, function(_, root)
        root:CreateTitle("Add to this list")
        if p.kind == "send" then
            Tick(root, "use")
            root:CreateDivider()
        end
        for _, family in ipairs(ns.FAMILIES) do
            local sub = root:CreateButton(family.label)
            if sub then
                if family.key then
                    Node(sub, family.key, "All of these")
                    sub:CreateDivider()
                end
                for _, key in ipairs(family.cats) do if key ~= "junk" then Node(sub, key) end end
                if family.types and #family.types > 0 then
                    sub:CreateDivider()
                    for _, key in ipairs(family.types) do Node(sub, key) end
                end
            end
        end
        root:CreateDivider()
        Tick(root, "junk")
    end)
end

---------------------------------------------------------------------------
-- An item of a saved bank at the mouse (owner, 2026-12-22: "a click on a bank item brings it to the
-- mouse as at an open bank, to make filters of it away from a banker"). There is no such item to pick
-- up away from the bank, so it is ours: a picture at the mouse (Ghost), taken by the lists only. Put
-- anywhere else (your bags, a bag slot, the world) it is let go with the reason in the game's red
-- line; nothing of yours moves.
-- item: { itemID, link, icon, home = the window it came from (a click on nothing in it lets nothing
-- go), refuse = the red line instead of the usual one, done = called when it is let go }
---------------------------------------------------------------------------

local AT_A_BANK = "You must be at a bank to move that item."

function ns.NeedsBank(text)
    text = text or AT_A_BANK
    if UIErrorsFrame and UIErrorsFrame.AddMessage then
        UIErrorsFrame:AddMessage(text, 1, 0.1, 0.1)
    else
        ns.Print(text)
    end
end

function ns.HeldItem() return held end

local watch   -- sees the clicks that land on something that knows nothing of the held item
function ns.LetGo()
    if not held then return end
    local item = held
    held = nil
    if watch then watch:UnregisterEvent("GLOBAL_MOUSE_DOWN") end
    Aim(nil)
    if ghost and not dragging then ghost:Hide() end
    if item.done then item.done() end
end

-- it was put somewhere only a real item goes. Returns whether one was held
function ns.RefuseHeld()
    if not held then return false end
    local text = held.refuse
    ns.LetGo()
    ns.NeedsBank(text)
    return true
end

-- what is under the mouse: "answers" (a list, a bag slot, an item of the saved bank: it takes or refuses
-- the held item itself), "bag" (an item slot of your bags: Marks.lua refuses it there), "home" (the window
-- it came from), nil (anything else)
local function UnderMouse()
    local foci = GetMouseFoci and GetMouseFoci() or {}
    local f = foci[1]
    while f do
        if f.IsForbidden and f:IsForbidden() then return nil end
        if rawget(f, "answersHeld") then return "answers", f end
        if rawget(f, "GetBagID") and not rawget(f, "GetBankTabID") then return "bag", f end
        if held and f == held.home then return "home", f end
        f = f.GetParent and f:GetParent()
    end
end

function ns.HoldItem(item)
    ns.LetGo()
    if dragging then CancelDrag() end
    held = item
    GameTooltip:Hide()
    local g = Ghost()
    g.icon:SetTexture(item.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
    g.icon:Show()
    g.text:SetText("")
    g:Show()
    if not watch then
        watch = CreateFrame("Frame")
        watch:SetScript("OnEvent", function(_, _, button)
            if button == "RightButton" then return ns.LetGo() end   -- (as the game: a right click drops it)
            if button == "LeftButton" and not UnderMouse() then ns.RefuseHeld() end
        end)
    end
    watch:RegisterEvent("GLOBAL_MOUSE_DOWN")
end

-- the mouse button let go after a drag: the game sends no drop for an item of ours, so it is sent from here
-- (a frame later, when the mouse is over what it was dropped on)
function ns.DropHeld()
    local item = held
    if not item then return end
    C_Timer.After(0, function()
        if held ~= item then return end
        local where, f = UnderMouse()
        if where == "home" then return end   -- (stays at the mouse, as an item dropped beside a slot does)
        local drop = where == "answers" and f.GetScript and f:GetScript("OnReceiveDrag")
        if drop then drop(f) else ns.RefuseHeld() end
    end)
end

-- the item at the mouse (the game's, or one of a saved bank) goes on this card's list (as itself or a
-- category of it: asked). Returns whether there was one
TakeCursor = function(h)
    local p, item = h.pocket, held
    if not p or h.mirror or not (item or GetCursorInfo() == "item") then return false end
    local valid = PanelRequest(h.panel, p, h)
    if not valid() then return false end
    local itemID, link
    if item then
        itemID, link = item.itemID, item.link
        ns.LetGo()
    else
        itemID, link = CursorItem()
    end
    if itemID then ns.ChoosePocketContent(h, p, itemID, nil, valid, link) end
    return true
end

local function StartDrag(drag, icon, text)
    ns.LetGo()
    dragging = drag
    GameTooltip:Hide()
    local g = Ghost()
    g.icon:SetTexture(icon)
    g.icon:SetShown(icon ~= nil)
    g.text:SetText(text or "")
    g:Show()
end

local function DragStart(cell)
    if not (cell.pocket and cell.content) or cell.card.mirror then return end
    StartDrag({ from = cell.pocket, content = cell.content, row = cell, panel = cell.panel,
        valid = PanelRequest(cell.panel, cell.pocket, cell) }, cell.content.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
end

ListDragStart = function(h)
    local p = h.pocket
    if not p or p.fixed or h.mirror or p.kind ~= "carry" then return end
    StartDrag({ list = p, row = h, panel = h.panel, valid = PanelRequest(h.panel, p, h) }, nil, p.name)
end

-- the flat line of a drag: on its own top frame
local sectionMark

-- (owner, 2026-12-20: the same flat line for a list as for a group, not a yellow card) a list dragged by its title: the line
-- above the list it is dropped on when moving up, under it when moving down, and no light on the card
function ns.ListMark(drag)
    local target = Target(drag.panel)
    if target and (target == drag.row or target.pocket.kind ~= drag.list.kind or target.pocket.fixed) then target = nil end
    if not sectionMark then
        sectionMark = CreateFrame("Frame", nil, UIParent)
        sectionMark:SetFrameStrata("TOOLTIP")
        sectionMark.tex = sectionMark:CreateTexture(nil, "OVERLAY")
        sectionMark.tex:SetAllPoints()
        sectionMark.tex:SetColorTexture(1, 0.85, 0.35, 1)
    end
    if not target then
        sectionMark:Hide()
        return
    end
    local up = (tonumber((drag.row:GetTop())) or 0) > (tonumber((target:GetTop())) or 0)
    sectionMark:ClearAllPoints()
    sectionMark:SetHeight(3)
    sectionMark:SetPoint("LEFT", target, up and "TOPLEFT" or "BOTTOMLEFT", 0, up and 2 or 0)
    sectionMark:SetPoint("RIGHT", target, up and "TOPRIGHT" or "BOTTOMRIGHT", 0, up and 2 or 0)
    sectionMark:Show()
end

CancelDrag = function()
    Aim(nil)
    if mark then mark:Hide() end
    if sectionMark then sectionMark:Hide() end
    if dragging and dragging.panel and dragging.panel.rows then
        for _, cell in ipairs(dragging.panel.rows.frames) do
            local light = cell.GetHighlightTexture and cell:GetHighlightTexture()
            if light then light:SetAlpha(1) end
        end
    end
    dragging = nil
    if ghost then ghost:Hide() end
end

DragStop = function()
    if not dragging then return end
    local drag = dragging
    CancelDrag()
    if not drag.valid() then return end
    local h = Target(drag.panel)
    if not h then return end
    local to = h.pocket
    if not PanelRequest(h.panel, to, h)() then return end
    if drag.list then
        ns.PocketListReorder(drag.list, to)
        return
    end
    if drag.row.content ~= drag.content then return end
    if to ~= drag.from then
        ns.PocketMove(drag.from, to, drag.content, drag.content.group ~= nil)
        return
    end
    for _, other in ipairs(drag.panel.rows.frames) do
        if other ~= drag.row and other:IsVisible() and other.pocket == to and other.content and other:IsMouseOver() then
            ns.PocketReorder(to, drag.content.key, other.content.key, drag.side)
            return
        end
    end
end

-- what you have now that goes by this entry: { name, count, quality, here = this list decides it }, yours only
local MATCHES = 8
local function Matches(p, key)
    local out, byID = {}, {}
    if ns.PocketOwner(p) ~= ns.CharKey() then return nil end
    for _, e in ipairs((ns.DecisionSnapshot()) or {}) do
        local hits = e.hits or {}
        if e.fillHit then
            -- (taken for a slot "my level" could not fill: it is this entry's, and first)
            hits = { e.fillHit }
        end
        for i, hit in ipairs(hits) do
            if hit.p == p and hit.key == key then
                local row = byID[e.itemID]
                if not row then
                    row = { name = e.f.name, count = 0, quality = e.quality }
                    byID[e.itemID] = row
                    table.insert(out, row)
                end
                row.count = row.count + (e.count or 1)
                row.here = row.here or i == 1
            end
        end
    end
    table.sort(out, function(a, b)
        if a.here ~= b.here then return a.here == true end
        return a.name < b.name
    end)
    return out
end

local function MatchLines(tip, p, key)
    local list = Matches(p, key)
    if not list then return end
    tip:AddLine(" ")
    tip:AddLine("You have now", 1, 0.82, 0)
    if #list == 0 then tip:AddLine("None.", 0.5, 0.5, 0.5, true) return end
    for i = 1, math.min(#list, MATCHES) do
        local row = list[i]
        local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[row.quality or 1]
        tip:AddLine(row.name .. (row.count > 1 and " x" .. row.count or "")
            .. (row.here and "" or " |cff808080(another list decides)|r"), c and c.r or 1, c and c.g or 1, c and c.b or 1)
    end
    if #list > MATCHES then tip:AddLine("and " .. (#list - MATCHES) .. " more", 0.5, 0.5, 0.5) end
end

-- (owner, 2026-12-20: "the information runs together") a slot's tooltip in parts with a blank line between: what it is and
-- which of them (in the badge's colour), what that means, the quantity, what you have now, the hint
local FIT_COLOR = { all = { 0.7, 0.78, 0.9 }, mine = { 0.93, 0.84, 0.21 }, above = { 0.89, 0.5, 0.15 }, below = { 0.27, 0.72, 0.25 }, other = { 0.77, 0.2, 0.15 } }   -- (the owner's level colours, as in the badges)

local function FitLine(tip, filter)
    local fit
    for _, f in ipairs(filter.node.fits and ns.FIT_SETS[filter.node.fits] or {}) do
        if f.key == filter.fit then fit = f end
    end
    if not fit then
        if filter.node.fits then tip:AddLine("|T" .. ALL_SIGN .. ":16|t All of them", 0.7, 0.78, 0.9) end
        return
    end
    local color = FIT_COLOR[(fit.icon or ""):match("fit%-(%a+)$") or ""] or { 1, 1, 1 }
    tip:AddLine((fit.icon and ("|T" .. fit.icon .. ":16|t ") or "") .. Capital(fit.label), color[1], color[2], color[3])
end

local function QuantityLines(tip, p, c)
    local filter = c.group and ns.Filter(c.group)
    tip:AddLine(" ")
    tip:AddLine("Quantity", 1, 0.82, 0)
    tip:AddLine(Capital(HowMany(p, c)) .. (filter and filter.amount == "best" and ", the best ones" or ""), 1, 1, 1, true)
    tip:AddLine("The rest goes where your other lists say, else into the bank.", 0.6, 0.6, 0.6, true)
end

-- One thing on a list, as an item slot. A filter is a pile: plates behind its picture, and which of them as a small
-- sign in the left corner (a tick: for you, an arrow: below or above you, a cross: not for you). How many stacks is
-- in the right corner, where a stack has its count
local function Cell(parent)
    local b = ns.UI.ItemIcon(parent, CELL)
    b.plates = {}
    for i = 2, 1, -1 do
        local edge = b:CreateTexture(nil, "BACKGROUND", nil, (2 - i) * 2)
        edge:SetPoint("TOPLEFT", i * 2, -(2 - i) * 2)
        edge:SetPoint("BOTTOMRIGHT", -(2 - i) * 2, i * 2)
        edge:SetColorTexture(0, 0, 0, 1)
        local plate = b:CreateTexture(nil, "BACKGROUND", nil, (2 - i) * 2 + 1)
        plate:SetPoint("TOPLEFT", edge, "TOPLEFT", 1, -1)
        plate:SetPoint("BOTTOMRIGHT", edge, "BOTTOMRIGHT", -1, 1)
        local t = i == 1 and 0.75 or 0.5
        plate:SetColorTexture(ns.FLAG_TRIM[1] * t, ns.FLAG_TRIM[2] * t, ns.FLAG_TRIM[3] * t, 1)
        table.insert(b.plates, edge)
        table.insert(b.plates, plate)
    end
    b.border:ClearAllPoints()
    b.border:SetAllPoints(b.icon)
    b.count:ClearAllPoints()
    b.count:SetPoint("BOTTOMRIGHT", b.icon, "BOTTOMRIGHT", -2, 2)
    if b.count.SetFontObject then b.count:SetFontObject("NumberFontNormal") end
    b.signBack = b:CreateTexture(nil, "OVERLAY", nil, 2)
    b.signBack:SetSize(1, 1)   -- (the signs are round badges now: no backing of ours)
    b.sign = b:CreateTexture(nil, "OVERLAY", nil, 3)
    b.sign:SetSize(16, 16)
    b.sign:SetPoint("BOTTOMLEFT", b.icon, "BOTTOMLEFT", 0, 0)
    -- the X comes with the mouse, in the corner
    b.remove = CreateFrame("Button", nil, b)
    b.remove:SetSize(14, 14)
    b.remove:SetPoint("TOPRIGHT", 0, 0)
    b.remove:SetNormalTexture("Interface\\Buttons\\UI-StopButton")
    b.remove:SetHighlightTexture("Interface\\Buttons\\UI-StopButton", "ADD")
    b.remove:Hide()
    b.remove:SetScript("OnClick", function()
        local p, c = b.pocket, b.content
        if not (p and c) then return end
        if c.group then ns.PocketRemoveGroup(p, c.group) else ns.PocketRemoveItem(p, c.itemID) end
    end)
    ns.UI.Tooltip(b.remove, { "Take it off the list" })
    local function Leave() if not b:IsMouseOver() then b.remove:Hide() end end
    -- (no X on the slot: the menu has it; Light has no menu, so the X comes back there)
    b:HookScript("OnEnter", function() b.remove:SetShown(ns.Enchanted() and not b.card.mirror) end)
    b:HookScript("OnLeave", Leave)
    b.remove:HookScript("OnLeave", Leave)
    -- (one item: that item; a category's pile: all this list took by it)
    local function Mine()
        local c = b.content
        if not c then return nil end
        return b.pocket, function(claim) return claim.key == c.key end
    end
    Lights(b, Mine)
    Lights(b.remove, Mine)
    ns.UI.Tooltip(b, function(tip)
        local c = b.content
        if not c then return end
        if c.itemID then
            tip:SetItemByID(c.itemID)
            if b.haveText then
                tip:AddLine(" ")
                tip:AddLine(b.haveText, 0.75, 0.9, 0.75, true)
            end
        else
            local filter = ns.Filter(c.group)
            tip:SetText(filter and filter.node.label or c.label)
            if filter then FitLine(tip, filter) end
            tip:AddLine(" ")
            tip:AddLine(c.about, 1, 1, 1, true)
        end
        if c.amount and not ns.Enchanted() then QuantityLines(tip, b.pocket, c) end
        if c.group then MatchLines(tip, b.pocket, c.key) end
        if not b.card.mirror and not ns.Enchanted() then
            tip:AddLine(" ")
            tip:AddLine("Click to change it.", 0.5, 0.5, 0.5, true)
        end
    end)
    if b.RegisterForClicks then b:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
    b:SetScript("OnClick", function()
        if b.card.mirror or TakeCursor(b.card) then return end   -- (nothing is changed from the Bank page)
        if ns.Enchanted() then return end   -- (no menu here: the X takes it off the list)
        ns.PocketEntryMenu(b, b.pocket, b.content, PanelRequest(b.panel, b.pocket, b))
    end)
    b.answersHeld = true
    b:SetScript("OnReceiveDrag", function() TakeCursor(b.card) end)
    b:RegisterForDrag("LeftButton")
    b:SetScript("OnDragStart", DragStart)
    b:SetScript("OnDragStop", DragStop)
    b:HookScript("OnHide", function() if dragging and dragging.row == b then CancelDrag() end end)

    function b:Fill(card, p, c, have)
        self.card, self.pocket, self.content, self.panel = card, p, c, card.panel
        ns.UI.SetItem(self, c.icon, c.quality, nil)
        local pile = c.group ~= nil
        for _, t in ipairs(self.plates) do t:SetShown(pile) end
        self.icon:ClearAllPoints()
        self.icon:SetPoint("TOPLEFT", 0, pile and -4 or 0)
        self.icon:SetPoint("BOTTOMRIGHT", pile and -4 or 0, 0)
        self.count:SetText(c.amount and tostring(c.amount) or "")
        self.sign:SetShown(c.sign ~= nil)
        self.signBack:Hide()
        if c.sign then self.sign:SetTexture(c.sign) end
        -- (an item you have none of is faint, as on an action bar)
        self.icon:SetDesaturated(have == 0)
        self.icon:SetAlpha(have == 0 and 0.5 or 1)
        self.haveText = c.itemID and (have and ("You have " .. have .. ".") or "How many you have is not known.") or nil
        self.remove:Hide()
    end
    return b
end

-- an empty slot of a list's card: the next thing goes here
local function Empty(parent)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(CELL, CELL)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints()
    if not ns.SetAtlas(b.bg, "bags-item-slot64") then b.bg:SetColorTexture(0, 0, 0, 0.4) end
    b.plus = b:CreateTexture(nil, "ARTWORK")
    b.plus:SetSize(2, 12)
    b.plus:SetPoint("CENTER")
    b.plus2 = b:CreateTexture(nil, "ARTWORK")
    b.plus2:SetSize(12, 2)
    b.plus2:SetPoint("CENTER")
    for _, t in ipairs({ b.plus, b.plus2 }) do
        t:SetColorTexture(ns.FLAG_TRIM[1], ns.FLAG_TRIM[2], ns.FLAG_TRIM[3], 0.8)
    end
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    b.answersHeld = true
    b:SetScript("OnReceiveDrag", function() b.card.pocket.addTo = b.section or false TakeCursor(b.card) end)
    b:SetScript("OnClick", function()
        b.card.pocket.addTo = b.section or false
        if TakeCursor(b.card) then return end
        ns.PocketCategoryMenu(b, b.card.pocket, PanelRequest(b.card.panel, b.card.pocket, b.card))
    end)
    -- (owner, 2026-12-20: the tooltip and the light only on the slot with the plus; every empty slot still takes a drop)
    b:HookScript("OnEnter", function(self)
        if not self.first then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Add to this list")
        GameTooltip:AddLine("Drag an item here from your bags or your bank, or click to pick what kind of items.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    b:HookScript("OnLeave", function() GameTooltip:Hide() end)
    function b:Fill(card, first, section)
        self.card, self.first, self.section = card, first, section
        local light = self:GetHighlightTexture()
        if light then light:SetAlpha(first and 1 or 0) end
        self:SetAlpha(first and 1 or 0.55)
        self.plus:SetShown(first)
        self.plus2:SetShown(first)
    end
    Lights(b, function() return b.card and b.card.pocket end)
    return b
end

-- A group's head line in a plain list (Bank, Sell): the same look as a Carry list's (HeadLook): a click folds it, the gear
-- or a right click renames or removes it. The entries stay on the list.
local SEC_H = HEAD
local function SectionLabel(parent)
    local b = CreateFrame("Button", nil, parent)
    b:SetHeight(SEC_H)
    HeadLook(b)
    b.text = b.name
    if b.RegisterForClicks then b:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
    b.count:SetPoint("RIGHT", b.menu, "LEFT", -10, 0)
    b.name:SetPoint("RIGHT", b.count, "LEFT", -6, 0)
    ns.UI.Tooltip(b, function(tip)
        if ns.Enchanted() then return false end
        tip:SetText("Group")
        tip:AddLine("Click to fold it. Right click: rename it or take it away. The entries stay on the list.", 1, 1, 1, true)
    end)

    local function Group()
        local p, g = b.pocket, b.group
        if not (p and g) then return nil end
        local keys = {}
        for _, key in ipairs(g.keys or {}) do keys[key] = true end
        return p, function(claim) return keys[claim.key] == true end
    end
    Lights(b, Group)
    Lights(b.menu, Group)

    local function Menu(self)
        local p, g, card = self.pocket, self.group, self.card
        if not (p and g and MenuUtil and MenuUtil.CreateContextMenu) then return end
        local valid = PanelRequest(card.panel, p, card)
        MenuUtil.CreateContextMenu(self, function(_, root)
            root:CreateTitle(g.name)
            root:CreateButton("Rename", function()
                ns.AskGroupName(function(name)
                    if valid() then ns.PocketRenameSection(p, g.id, name) end
                end)
            end)
            root:CreateButton("Remove the group", function()
                if valid() then ns.PocketRemoveSection(p, g.id) end
            end)
        end)
    end
    b:SetScript("OnClick", function(self, button)
        local p, g = self.pocket, self.group
        if not (p and g) or ns.Enchanted() then return end
        if button == "RightButton" then Menu(self) return end
        p.foldedGroups = p.foldedGroups or {}
        p.foldedGroups[g.id] = not p.foldedGroups[g.id] or nil
        ns.RefreshPockets()
    end)
    b.menu:SetScript("OnClick", function() Menu(b) end)
    ns.UI.Tooltip(b.menu, function(tip)
        if ns.Enchanted() then return false end
        tip:SetText("Rename the group or take it away")
    end)
    function b:Fill(card, p, g, count)
        self.card, self.pocket, self.group = card, p, g
        self.name:SetText(g.name)
        local simple = ns.Enchanted()
        local folded = p.foldedGroups and p.foldedGroups[g.id] and not simple
        self.name:ClearAllPoints()
        self.name:SetPoint("LEFT", self.fold, "RIGHT", 6, 0)
        self.name:SetPoint("RIGHT", folded and self.count or self.menu, "LEFT", folded and -6 or -10, 0)
        self:Look(p.kind, folded, count)
        -- (Light: a group neither folds nor has a menu)
        if simple then self:Fixed(g.name == "Move to bank") end
        self.menu:SetShown(not simple and not folded)
    end
    return b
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

-- a group's name (Bank and Sell lists)
StaticPopupDialogs["BAGBUDDY_GROUP_NAME"] = {}
for k, v in pairs(StaticPopupDialogs["BAGBUDDY_NEW_POCKET"]) do StaticPopupDialogs["BAGBUDDY_GROUP_NAME"][k] = v end
StaticPopupDialogs["BAGBUDDY_GROUP_NAME"].text = "Name of the group:"

function ns.AskGroupName(make)
    local request = { done = make }
    making = request
    if not StaticPopup_Show("BAGBUDDY_GROUP_NAME", nil, nil, request) then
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

-- what your other characters play: gear you tagged for a role is suggested for them (Rules.lua, ns.SendTargets)
local function CharacterRoleMenus(root, p, anchor, valid)
    local owner = ns.PocketOwner(p) or ns.CharKey()
    local keys = {}
    for key in pairs(ns.db.chars or {}) do if key ~= owner then table.insert(keys, key) end end
    if #keys == 0 then return end
    table.sort(keys)
    local characters = root:CreateButton("Your characters' roles")
    for _, key in ipairs(keys) do
        local person = characters:CreateButton(ns.RecipientText(key))
        for _, role in ipairs(ns.GEAR_ROLES) do
            local selected = role.key
            person:CreateCheckbox(role.label, function() return ns.ProfileRoles(key)[selected] == true end, function()
                if (not valid or valid()) and CurrentRecipientList(p, owner, anchor) then
                    ns.SetProfileRole(key, selected, not ns.ProfileRoles(key)[selected])
                end
            end)
        end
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
        CharacterRoleMenus(root, p, anchor, valid)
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
            -- (one of your characters: what they can use is the reason for most lists; a click takes it off)
            if saved then ns.PocketAddGroup(p, "use") end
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
        if after then after(p) end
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
            root:CreateButton("|T" .. ns.PocketIcon(k.key) .. ":14|t New " .. ns.PocketKindText(k.key) .. (k.key == "carry" and " group" or " list"), function()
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
                    ns.NewPocketFor("carry", owner, function(p)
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

local function Contents(p)
    -- (owner, 2026-12-19) in the order they were added: it is the order of the sort
    local out = {}
    for _, key in ipairs(ns.PocketEntries(p)) do
        local kind, value = key:match("^(%a):(.+)$")
        if kind == "i" then
            local itemID = tonumber(value)
            local name, link, quality, _, _, _, _, _, _, icon = C_Item.GetItemInfo(itemID)
            if not name then ns.AwaitItem(itemID) end
            table.insert(out, { itemID = itemID, key = key, label = name or ("item " .. itemID), link = link, quality = quality,
                amount = ns.PocketAmountOf(p, key), icon = icon or (C_Item.GetItemIconByID and C_Item.GetItemIconByID(itemID)) })
        else
            local filter = ns.Filter(value)
            if filter then
                local icon = filter.icon
                -- (a number is a file id already)
                if GetFileIDFromPath and type(icon) == "string" and not GetFileIDFromPath(icon) then icon = "Interface\\Icons\\INV_Misc_QuestionMark" end
                table.insert(out, { group = value, key = key, label = filter.label, icon = icon, sign = filter.sign,
                    about = filter.about, amount = ns.PocketAmountOf(p, key) })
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

-- the open kind's heading: its colour, its name, the line under it (wrapped, never cut)
local function SetIntro(window, k)
    local intro = window.intro
    local c, r = ns.FlagAccent(k.color), k.color
    intro.bar:SetColorTexture(r[1] * 0.9, r[2] * 0.9, r[3] * 0.9, 1)
    if intro.wash.SetGradient and CreateColor then
        intro.wash:SetColorTexture(1, 1, 1, 1)
        intro.wash:SetGradient("HORIZONTAL", CreateColor(c[1], c[2], c[3], 0.45), CreateColor(c[1], c[2], c[3], 0))
    else
        intro.wash:SetColorTexture(c[1], c[2], c[3], 0.2)
    end
    intro.name:SetText(k.plural or k.label)
    intro.about:SetWidth(ListWidth(window) - INTRO_X - 36)
    -- (owner, 0.1.257: the Coffers' line is shorter, the page jumped) as tall as the longest line of
    -- any kind, the same height on every tab
    local aboutH = 0
    for _, entry in ipairs(k.own and { k } or ns.POCKET_KINDS) do
        intro.about:SetText(entry.about)
        aboutH = math.max(aboutH, tonumber((intro.about:GetStringHeight())) or 12)
    end
    intro.about:SetText(k.about)
    local textH = (tonumber((intro.name:GetStringHeight())) or 20) + 4 + aboutH
    intro.height = math.max(INTRO_H, textH + 18)
    intro:SetHeight(intro.height)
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
-- (owner, 2026-12-20: the Packing tab on top with its flag, the pictures under it, then the lists: the kinds' tabs start
-- below the block (its height, the air under the flag, a title "Your lists"))
ns.PACK_BLOCK = 172
local PACK_GAP = 4 + 22 + ns.PACK_BLOCK + 14   -- (owner, 2026-12-20: the lists under the block, a little air more than before)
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
        if entry.static then
            -- (owner, 2026-12-20: the pack header made like an open list's heading: a plate, the colour washing in from a bar
            -- on the left, the name large and its line quiet under it)
            local a, r = ns.FlagAccent(c), c
            row.plate = row:CreateTexture(nil, "BACKGROUND")
            row.plate:SetAllPoints()
            row.plate:SetColorTexture(0, 0, 0, 0.45)
            row.wash = row:CreateTexture(nil, "BACKGROUND", nil, 1)
            row.wash:SetAllPoints()
            if row.wash.SetGradient and CreateColor then
                row.wash:SetColorTexture(1, 1, 1, 1)
                row.wash:SetGradient("HORIZONTAL", CreateColor(a[1], a[2], a[3], 0.45), CreateColor(a[1], a[2], a[3], 0))
            else
                row.wash:SetColorTexture(a[1], a[2], a[3], 0.2)
            end
            row.bar = row:CreateTexture(nil, "ARTWORK")
            row.bar:SetWidth(3)
            row.bar:SetPoint("TOPLEFT")
            row.bar:SetPoint("BOTTOMLEFT")
            row.bar:SetColorTexture(r[1] * 0.9, r[2] * 0.9, r[3] * 0.9, 1)
        else
            row.lines = Ribbon(row, c)
        end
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
    row.name = ns.UI.Text(row, entry.static and (_G.GameFontNormalHuge and "GameFontNormalHuge" or "GameFontNormalLarge") or "GameFontNormal")
    if beside and entry.static then
        row.name:SetPoint("TOPLEFT", 14, -8)
    elseif beside then
        row.name:SetPoint("TOPLEFT", 10, -7)
    else
        row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 8, 0)
    end
    row.name:SetText(entry.title or entry.plural or ns.POCKET_KIND[entry.key].label)   -- (plain: the game's gold, not the kind's colour)
    local tc = entry.text   -- (the kinds' words are the game's gold: no colour of their own)
    if tc and not entry.static then row.name:SetTextColor(tc[1], tc[2], tc[3]) end
    row.count = ns.UI.Text(row, "GameFontDisableSmall")
    row.count:SetPoint("LEFT", row.name, "RIGHT", 8, 0)
    row.about = ns.UI.Text(row, "GameFontHighlightSmall")
    row.about:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, entry.static and -4 or -3)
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
    if not entry.static then
        row:HookScript("OnEnter", function()
            Light(window.characterKey, entry.key, function(claim) return claim.p.kind == entry.key end)
        end)
        row:HookScript("OnLeave", Unlight)
    end
    row.entry = entry
    return row
end

-- a launcher row level with its tab, from the list's left edge up to the tab
local function Beside(window, row, tab, width)
    local left, tabLeft = tonumber((window.content:GetLeft())), tonumber((tab:GetLeft()))
    local w = (left and tabLeft) and (tabLeft - left) or (width + 24)
    row:SetWidth(w)
    row.about:SetWidth(w - (row.bar and 36 or 20))
    local textH = 14 + (tonumber((row.name:GetStringHeight())) or 14) + 3 + (tonumber((row.about:GetStringHeight())) or 12)
    if row.bar then textH = 26 + (tonumber((row.name:GetStringHeight())) or 20) + (tonumber((row.about:GetStringHeight())) or 12) end
    row:SetHeight(math.max((tonumber((tab:GetHeight())) or 50) - 4, textH))
    row:ClearAllPoints()
    row:SetPoint("RIGHT", tab, "LEFT", 0, 0)   -- (owner, 2026-12-18: every flag ends at the window's edge, none reaches into the tab)
    row:Show()
end

local function Launcher(window)
    window.intro:Hide()
    local frames = {}
    window.kindRows = window.kindRows or {}
    local width = ListWidth(window)
    for i, entry in ipairs(ns.POCKET_KINDS) do
        local row = window.kindRows[i] or KindRow(window, entry)
        window.kindRows[i] = row
        local pockets, items = 0, 0
        for _, p in ipairs(ns.PocketsOf(entry.key, window.characterKey)) do
            local n = #ns.PocketEntries(p)
            if n > 0 or not p.fixed then pockets = pockets + 1 end
            items = items + n
        end
        row.count:SetText(items > 0 and string.format("%d in %d", items, pockets) or "empty")
        local tab = window.tabsOn and window.tabs[i]
        if tab then
            Beside(window, row, tab, width)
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
    window.empties:HideFrom(1)
    window.recips:HideFrom(1)
    window.gap:Hide()
    if window.sendBar then window.sendBar:Hide() end
    if window.newBar then window.newBar:Hide() end
    ns.UI.Stack(window.content, frames)
    if window.onRows then window.onRows() end
end

-- (owner, 2026-12-21: the Sell page has tabs, and a gear on the ones that are settings) the strip under the Sell page's heading
local SELL_TABS = { { key = "lists", label = "Sell list" }, { key = "vendor", label = "Vendor", gear = true },
    { key = "auction", label = "Auction", gear = true } }
local function SellTabs(window)
    if window.sellBar then return window.sellBar end
    local bar = CreateFrame("Frame", nil, window.content)
    bar.height = 30
    bar:SetHeight(30)
    bar.tabs = {}
    local previous
    local trim = ns.FLAG_TRIM
    for _, def in ipairs(SELL_TABS) do
        local b = CreateFrame("Button", nil, bar)
        b:SetHeight(26)
        b.text = ns.UI.Text(b, "GameFontNormal")
        b.text:SetText(def.label)
        local x = 8
        if def.gear then
            b.gear = b:CreateTexture(nil, "ARTWORK")
            b.gear:SetSize(14, 14)
            b.gear:SetPoint("LEFT", 8, 0)
            if not ns.SetAtlas(b.gear, "questlog-icon-setting") then b.gear:SetTexture("Interface\\Buttons\\UI-OptionsButton") end
            x = 26
        end
        b.text:SetPoint("LEFT", x, 0)
        b:SetWidth(x + math.max(30, tonumber((b.text:GetStringWidth())) or 40) + 10)
        b.under = b:CreateTexture(nil, "ARTWORK")
        b.under:SetHeight(2)
        b.under:SetPoint("BOTTOMLEFT", 0, 0)
        b.under:SetPoint("BOTTOMRIGHT", 0, 0)
        b.under:SetColorTexture(trim[1], trim[2], trim[3], 1)
        b.light = b:CreateTexture(nil, "HIGHLIGHT")
        b.light:SetAllPoints()
        b.light:SetColorTexture(trim[1], trim[2], trim[3], 0.13)
        b:SetPoint("BOTTOMLEFT", previous or bar, previous and "BOTTOMRIGHT" or "BOTTOMLEFT", previous and 2 or 0, 0)
        b:SetScript("OnClick", function()
            window.sellTab = def.key
            Refresh(window)
        end)
        b.key = def.key
        bar.tabs[#bar.tabs + 1] = b
        previous = b
    end
    function bar:Paint(current)
        for _, b in ipairs(self.tabs) do
            local on = b.key == current
            b.under:SetShown(on)
            b.text:SetFontObject(on and "GameFontNormal" or "GameFontHighlight")
            if b.gear then b.gear:SetDesaturated(not on) end
        end
    end
    window.sellBar = bar
    return bar
end

local function SellPage(window, which)
    window.sellPages = window.sellPages or {}
    local page = window.sellPages[which]
    if not page then
        local make = which == "vendor" and ns.VendorSettingsPage or ns.AuctionSettingsPage
        page = make(window.content, ListWidth(window))
        window.sellPages[which] = page
    end
    return page
end

-- a gap between the blocks of the Rules page
local function AddSpacer(window, frames, i)
    window.spacers = window.spacers or {}
    local sp = window.spacers[i]
    if not sp then
        sp = CreateFrame("Frame", nil, window.content)
        sp.height = 8
        sp:SetHeight(8)
        window.spacers[i] = sp
    end
    sp:Show()
    table.insert(frames, sp)
end

-- (owner, 2026-12-21) Light's home: no kinds, no tabs; its banner, then the lists
local ENCHANTED_K = { color = ns.PACK_COLOR, plural = "Your rules", own = true,
    about = "Drag items, or a whole category like leather, onto the lists." }

Refresh = function(window)
    if not window:IsVisible() then return end
    local enchanted = ns.Enchanted()
    local kind = not enchanted and window.kind or nil
    if not enchanted then
        -- (what the Rules page left behind when the level changes: its banners and gaps)
        for _, c in ipairs(window.captions or {}) do c:Hide() end
        for _, c in ipairs(window.spacers or {}) do c:Hide() end
        if window.intro.try then window.intro.try:Hide() end
        -- (and the side tabs it hid)
        if window.tabsOn then
            for _, tab in ipairs(window.tabs) do tab:Show() end
            if window.packTab then window.packTab:Show() end
        end
    end
    if not enchanted and window.promo then
        -- (the card and its room belong to Light only)
        window.promo:Hide()
        if (window.foot or 0) ~= 0 then
            window.foot = 0
            if window.scroll and window.scroll.SetPoint then window.scroll:SetPoint("BOTTOMRIGHT", -(window.scrollRight or 8), 6) end
        end
    end
    -- (owner, 2026-12-18: Bank Buddy's pack options are the Home screen's lower half; an open kind has the column)
    if window.onKind then window.onKind(kind) end
    if window.pocketLastKind ~= kind or window.pocketLastOwner ~= window.characterKey then
        window.pocketEpoch = (window.pocketEpoch or 0) + 1
        if ns.Spotlight then ns.Spotlight(nil) end   -- (what was under the mouse is gone with the page)
        window.pocketLastKind, window.pocketLastOwner = kind, window.characterKey
    end
    -- (owner, 2026-12-20: the air under the last list half as high: the lists sit lower by half of what was left)
    if window.tabsOn and window.packTab and window.tabs[1] and window.tabs[#window.tabs] then
        local first, last = window.tabs[1], window.tabs[#window.tabs]
        first:ClearAllPoints()
        first:SetPoint("TOPLEFT", window.packTab, "BOTTOMLEFT", 0, -PACK_GAP)
        local foot, bottom = tonumber((window.tabsOn:GetBottom())), tonumber((last:GetBottom()))
        local spare = foot and bottom and (bottom - foot - 34) or 0
        if spare > 8 then
            first:ClearAllPoints()
            first:SetPoint("TOPLEFT", window.packTab, "BOTTOMLEFT", 0, -PACK_GAP - math.floor(spare / 2))
        end
    end
    for _, tab in ipairs(window.tabs) do tab:Paint() end
    if window.packTab then window.packTab:Paint() end
    if enchanted then
        -- (no tabs on the edge: two lists and the bank's two groups, nothing to open)
        for _, tab in ipairs(window.tabs) do tab:Hide() end
        if window.packTab then window.packTab:Hide() end
    end
    if window.sellBar then window.sellBar:Hide() end
    for _, page in pairs(window.sellPages or {}) do page:Hide() end
    if not kind and not enchanted then
        -- (owner, 2026-12-21: the groups of the page just left stayed over the Home screen after some ways of getting here)
        for _, pool in ipairs({ window.headers, window.rows, window.empties, window.recips, window.sections }) do
            if pool and pool.HideFrom then pool:HideFrom(1) end
        end
        return Launcher(window)
    end
    for _, row in ipairs(window.kindRows or {}) do row:Hide() end
    if window.packRow then window.packRow:Hide() end
    if window.reAdd then window.reAdd:Hide() end
    window.intro:Show()
    local k = enchanted and ENCHANTED_K or ns.POCKET_KIND[kind]

    local frames = {}
    SetIntro(window, k)
    window.intro.name:SetFontObject(enchanted and "GameFontNormalLarge" or (_G.GameFontNormalHuge and "GameFontNormalHuge" or "GameFontNormalLarge"))
    if window.intro.try then window.intro.try:Hide() end
    if enchanted then window.intro:Hide() else table.insert(frames, window.intro) end
    if window.sendBar then window.sendBar:SetShown(kind == "send") end
    if kind == "send" and window.sendBar then table.insert(frames, window.sendBar) end
    -- the Sell page: its lists, or the settings of the vendor and of the auction house (not another character's)
    if kind == "sell" and not window.characterKey or kind == "sell" and window.characterKey == ns.CharKey() then
        local bar = SellTabs(window)
        local tab = window.sellTab or "lists"
        bar:Paint(tab)
        table.insert(frames, bar)
        if tab ~= "lists" then
            local page = SellPage(window, tab)
            window.headers:HideFrom(1)
            window.rows:HideFrom(1)
            window.empties:HideFrom(1)
            window.recips:HideFrom(1)
            window.sections:HideFrom(1)
            if page.Update then page:Update() end
            table.insert(frames, page)
            ns.UI.Stack(window.content, frames)
            return
        end
    end

    local nh, nr, ne, nt, nsec = 0, 0, 0, 0, 0
    local countItem = CountItems(window.characterKey or ns.CharKey())
    local cols, gap = ns.PocketColumns(ListWidth(window))
    -- One list's card with its slots on it. mirror: a Carry list shown on the Bank page (owner, 0.1.324:
    -- its unlit loadouts bank it), lit where it is banked; changed on its own page
    local function List(p, mirror)
        local plain = ns.POCKET_KIND[p.kind].single and not mirror   -- (owner, 2026-12-19: Bank and Sell are one plain list, no name)
        local contents = Contents(p)
        nh = nh + 1
        local h = window.headers:Get(nh)
        h:Fill(window, p, plain, mirror, #contents)
        table.insert(frames, h)
        local level = (tonumber((h:GetFrameLevel())) or 1) + 2
        h.title:SetFrameLevel(level)
        local y = plain and 0 or (HEAD + TOP)
        if p.collapsed and not plain and not enchanted and not mirror then
            h.height = y + 1 + UNDER
            h:SetHeight(h.height)
            return
        end
        if p.kind == "send" then
            nt = nt + 1
            local r = window.recips:Get(nt)
            r.panel = window
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", h, "TOPLEFT", 0, -y)
            r:SetPoint("TOPRIGHT", h, "TOPRIGHT", 0, -y)
            r:SetFrameLevel(level)
            r:Fill(p)
            r:Show()
            y = y + r.height
        end
        y = y + PAD
        if plain and p.sections and next(p.sections) then
            -- (owner, 2026-12-20) named groups in a plain list: a line with the name, the slots of the group under it,
            -- the plus in each; the order of the list is the order of the groups
            local byKey = {}
            for _, c in ipairs(contents) do byKey[c.key] = c end
            for _, g in ipairs(ns.PocketSections(p)) do
                local mine = {}
                for _, key in ipairs(g.keys) do if byKey[key] then table.insert(mine, byKey[key]) end end
                if g.id or #mine > 0 then
                    local folded = g.id and p.foldedGroups and p.foldedGroups[g.id] and not enchanted
                    if g.id then
                        nsec = nsec + 1
                        local s = window.sections:Get(nsec)
                        s:Fill(h, p, g, #mine)
                        s:ClearAllPoints()
                        s:SetPoint("TOPLEFT", h, "TOPLEFT", PAD, -y)
                        s:SetPoint("TOPRIGHT", h, "TOPRIGHT", -PAD, -y)
                        s:SetFrameLevel(level)
                        s:Show()
                        y = y + SEC_H + 8
                    end
                    if folded then mine = {} end
                    local grows = folded and 0 or ns.PocketRows(#mine, cols, 1, false)
                    for i = 1, grows * cols do
                        local c, cell = mine[i], nil
                        if c then
                            nr = nr + 1
                            cell = window.rows:Get(nr)
                            cell:Fill(h, p, c, c.itemID and countItem(c.itemID))
                        else
                            ne = ne + 1
                            cell = window.empties:Get(ne)
                            cell:Fill(h, i == #mine + 1, g.id)
                        end
                        cell:ClearAllPoints()
                        cell:SetPoint("TOPLEFT", h, "TOPLEFT", PAD + ((i - 1) % cols) * (CELL + gap),
                            -(y + math.floor((i - 1) / cols) * (CELL + GAP)))
                        cell:SetFrameLevel(level)
                        cell:Show()
                    end
                    y = y + grows * (CELL + GAP) + 6
                end
            end
            h.height = y - GAP - 6 + PAD + UNDER
            h:SetHeight(h.height)
            return
        end
        -- (Bank and Sell: two rows at least, a bag to drop things in)
        local rows = ns.PocketRows(#contents, cols, plain and 2 or 1, mirror)
        for i = 1, mirror and #contents or rows * cols do
            local c, cell = contents[i], nil
            if c then
                nr = nr + 1
                cell = window.rows:Get(nr)
                cell:Fill(h, p, c, c.itemID and countItem(c.itemID))
            else
                ne = ne + 1
                cell = window.empties:Get(ne)
                cell:Fill(h, i == #contents + 1)
            end
            cell:ClearAllPoints()
            cell:SetPoint("TOPLEFT", h, "TOPLEFT", PAD + ((i - 1) % cols) * (CELL + gap),
                -(y + math.floor((i - 1) / cols) * (CELL + GAP)))
            cell:SetFrameLevel(level)
            cell:Show()
        end
        h.height = y + rows * (CELL + GAP) - GAP + PAD + UNDER
        h:SetHeight(h.height)
    end
    if enchanted then
        -- (one list for your bags, two groups for the bank: a line over each says which)
        local captions = window.captions or {}
        window.captions = captions
        local function Spacer(i) AddSpacer(window, frames, i) end
        local function Caption(i, kindKey, text, line)
            if i > 1 then Spacer(i) end
            local c = captions[i]
            if not c then
                c = CreateFrame("Frame", nil, window.content)
                c.height = 42
                c:SetHeight(42)
                c.back = c:CreateTexture(nil, "BACKGROUND")
                c.back:SetAllPoints()
                c.back:SetColorTexture(0, 0, 0, 0.35)
                c.bar = c:CreateTexture(nil, "BORDER")
                c.bar:SetWidth(4)
                c.bar:SetPoint("TOPLEFT")
                c.bar:SetPoint("BOTTOMLEFT")
                c.wash = c:CreateTexture(nil, "BORDER")
                c.wash:SetPoint("TOPLEFT", 4, 0)
                c.wash:SetPoint("BOTTOMRIGHT")
                c.rule = c:CreateTexture(nil, "BORDER")
                c.rule:SetHeight(1)
                c.rule:SetPoint("BOTTOMLEFT")
                c.rule:SetPoint("BOTTOMRIGHT")
                c.icon = c:CreateTexture(nil, "ARTWORK")
                c.icon:SetSize(28, 28)
                c.icon:SetPoint("LEFT", 14, 0)
                c.text = ns.UI.Text(c, "GameFontNormalLarge")
                c.text:SetPoint("TOPLEFT", c, "TOPLEFT", 54, -6)
                c.line = ns.UI.Text(c, "GameFontDisableSmall")
                c.line:SetPoint("BOTTOMLEFT", c, "BOTTOMLEFT", 54, 6)
                c.line:SetPoint("RIGHT", c, "RIGHT", -10, 0)
                c.line:SetJustifyH("LEFT")
                captions[i] = c
            end
            local kc = ns.POCKET_KIND[kindKey].color
            local ac = ns.FlagAccent(kc)
            c.bar:SetColorTexture(kc[1] * 0.9, kc[2] * 0.9, kc[3] * 0.9, 1)
            if c.wash.SetGradient and CreateColor then
                c.wash:SetColorTexture(1, 1, 1, 1)
                c.wash:SetGradient("HORIZONTAL", CreateColor(ac[1], ac[2], ac[3], 0.4), CreateColor(ac[1], ac[2], ac[3], 0))
            else
                c.wash:SetColorTexture(ac[1], ac[2], ac[3], 0.18)
            end
            c.rule:SetColorTexture(ns.FLAG_TRIM[1], ns.FLAG_TRIM[2], ns.FLAG_TRIM[3], 0.5)
            c.icon:SetTexture(ns.PocketIcon(kindKey))
            c.text:SetText(text)
            c.line:SetText(line)
            c:Show()
            table.insert(frames, c)
        end
        Caption(1, "carry", "Backpack", "Stays with you.")
        for _, p in ipairs(ns.PocketsOf("carry", window.characterKey)) do
            if not p.fixed or #ns.PocketEntries(p) > 0 then List(p) end
        end
        Caption(2, "bank", "Bank", "Stays in the bank, or moves there.")
        for _, p in ipairs(ns.PocketsOf("bank", window.characterKey)) do List(p) end
    else
        for _, p in ipairs(ns.PocketsOf(kind, window.characterKey)) do List(p) end
    end
    -- a new list under the last one (Send asks for a person on top); Bank and Sell are one list each: a new group in it,
    -- right under it and over "Also banked by" (owner, 2026-12-20)
    local more = not enchanted and kind ~= "send"
    window.newBar.text:SetText((k.single or kind == "carry") and "+  New group" or "+  New list")
    window.newBar:SetShown(more)
    if more and k.single then table.insert(frames, window.newBar) end
    -- (owner, 0.1.324) the Carry lists that bank something somewhere: only those with an unlit
    -- loadout and something in them
    local gapped = false
    window.gap:Hide()
    if kind == "bank" then
        for _, p in ipairs(ns.PocketsOf("carry", window.characterKey)) do
            local off = false
            for _, l in ipairs(ns.LOADOUTS) do
                if not p.live[l.key] then off = true end
            end
            if off and #ns.PocketEntries(p) > 0 then
                -- (owner, 2026-12-19) a gap between the bank's own list and the Carry lists it also banks
                if not gapped then
                    gapped = true
                    table.insert(frames, window.gap)
                end
                List(p, true)
            end
        end
    end
    if not enchanted then
        for _, c in ipairs(window.captions or {}) do c:Hide() end
        for _, c in ipairs(window.spacers or {}) do c:Hide() end
    end
    window.headers:HideFrom(nh + 1)
    window.rows:HideFrom(nr + 1)
    window.empties:HideFrom(ne + 1)
    window.recips:HideFrom(nt + 1)
    window.sections:HideFrom(nsec + 1)
    if more and not k.single then table.insert(frames, window.newBar) end
    -- (owner, 2026-12-21) at the foot of Light: the way to the detailed lists; the X says no thanks, for good
    if window.promo then window.promo:Hide() end
    local foot = 0
    -- (it comes back after a while, once the lists have filled up)
    local function WantsPromo()
        if not ns.db.getMoreHidden then return true end
        local n = 0
        for _, k2 in ipairs({ "carry", "bank" }) do
            for _, p in ipairs(ns.PocketsOf(k2, window.characterKey)) do n = n + #ns.PocketEntries(p) end
        end
        return n >= 6 and (time() - (tonumber(ns.db.getMoreHidden) or 0)) > 3 * 86400
    end
    if enchanted and WantsPromo() then
        local promo = window.promo
        if not promo then
            promo = CreateFrame("Frame", nil, window.scroll and window.scroll:GetParent() or window.content)
            promo.back = promo:CreateTexture(nil, "BACKGROUND")
            promo.back:SetAllPoints()
            promo.back:SetColorTexture(0, 0, 0, 0.35)
            promo.bar = promo:CreateTexture(nil, "BORDER")
            promo.bar:SetWidth(4)
            promo.bar:SetPoint("TOPLEFT")
            promo.bar:SetPoint("BOTTOMLEFT")
            local kc = ns.PACK_COLOR
            promo.bar:SetColorTexture(kc[1] * 0.9, kc[2] * 0.9, kc[3] * 0.9, 1)
            promo.wash = promo:CreateTexture(nil, "BORDER")
            promo.wash:SetPoint("TOPLEFT", 4, 0)
            promo.wash:SetPoint("BOTTOMRIGHT")
            local ac = ns.FlagAccent(kc)
            if promo.wash.SetGradient and CreateColor then
                promo.wash:SetColorTexture(1, 1, 1, 1)
                promo.wash:SetGradient("HORIZONTAL", CreateColor(ac[1], ac[2], ac[3], 0.4), CreateColor(ac[1], ac[2], ac[3], 0))
            else
                promo.wash:SetColorTexture(ac[1], ac[2], ac[3], 0.18)
            end
            promo.logo = promo:CreateTexture(nil, "ARTWORK")
            promo.logo:SetSize(32, 32)
            promo.logo:SetPoint("TOPLEFT", 14, -12)
            promo.logo:SetTexture(ns.PORTRAIT or "Interface\\AddOns\\BagBuddy\\icon.tga")
            promo.title = ns.UI.Text(promo, "GameFontNormal")
            promo.title:SetPoint("LEFT", promo.logo, "RIGHT", 12, 0)
            promo.title:SetPoint("RIGHT", promo, "RIGHT", -34, 0)
            promo.title:SetJustifyH("LEFT")
            promo.title:SetText("Get more from Bag Buddy")
            promo.about = ns.UI.Text(promo, "GameFontHighlightSmall")
            promo.about:SetPoint("TOPLEFT", promo.logo, "BOTTOMLEFT", 0, -10)
            promo.about:SetJustifyH("LEFT")
            promo.about:SetWordWrap(true)
            promo.about:SetText("Bag Buddy Full packs your bags for you, with detailed lists. Your rules here are kept.")
            promo.try = ns.UI.Button(promo, "Try Full", 120, 22)
            promo.close = CreateFrame("Button", nil, promo)
            promo.close:SetSize(18, 18)
            promo.close:SetPoint("TOPRIGHT", -8, -8)
            promo.close.tex = promo.close:CreateTexture(nil, "ARTWORK")
            promo.close.tex:SetAllPoints()
            if not ns.SetAtlas(promo.close.tex, "common-icon-redx") then
                promo.close.tex:SetTexture("Interface\\Buttons\\UI-StopButton")
            end
            promo.close.tex:SetAlpha(0.7)
            promo.try:SetScript("OnClick", function() ns.PickLevel("full") end)
            promo.close:SetScript("OnEnter", function(self)
                self.tex:SetAlpha(1)
                GameTooltip:SetOwner(self, "ANCHOR_LEFT")
                GameTooltip:SetText("Not interested")
                GameTooltip:AddLine("Hide this. It may come back later, once your lists have grown.", 1, 1, 1, true)
                GameTooltip:Show()
            end)
            promo.close:SetScript("OnLeave", function(self) self.tex:SetAlpha(0.7) GameTooltip:Hide() end)
            promo.close:SetScript("OnClick", function()
                ns.db.getMoreHidden = time()
                ns.RefreshPockets()
            end)
            window.promo = promo
        end
        local width = ListWidth(window)
        promo.about:SetWidth(width - 14 - 24)
        promo.try:ClearAllPoints()
        promo.try:SetPoint("BOTTOMLEFT", 14, 12)
        promo:ClearAllPoints()
        promo:SetPoint("BOTTOMLEFT", 8, 6)
        promo:SetPoint("BOTTOMRIGHT", -8, 6)
        local h = 12 + 32 + 10 + (tonumber((promo.about:GetStringHeight())) or 36) + 10 + 22 + 12
        promo.height = h
        promo:SetHeight(h)
        promo:Show()
        foot = h + 12
    end
    -- (the card stays at the foot of the page; the lists scroll above it)
    if window.foot ~= foot then
        window.foot = foot
        if window.scroll and window.scroll.SetPoint then
            window.scroll:SetPoint("BOTTOMRIGHT", -(window.scrollRight or 8), 6 + foot)
        end
    end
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
        window.scrollRight = right
        window.laying = true
        scroll:SetPoint("BOTTOMRIGHT", -right, 6 + (window.foot or 0))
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
    -- (owner, 2026-12-20: Shift-B gave a bank "fallen apart": the Packing tab kept hanging from the game's bank, which the
    -- saved view does not use, so its block and flag floated at the top of the screen)
    if f.packTab then
        f.packTab:ClearAllPoints()
        f.packTab:SetPoint("TOPLEFT", host, "TOPRIGHT", 0, -44)
    end
    f.tabs[1]:ClearAllPoints()
    f.tabs[1]:SetPoint("TOPLEFT", f.packTab or host, f.packTab and "BOTTOMLEFT" or "TOPRIGHT", 0, f.packTab and -PACK_GAP or -44)
    f.tabsOn = host
    if f.packTab and f.packTab.Paint then f.packTab:Paint() end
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
    -- the Packing tab on top (owner, 2026-12-20), its block under it
    if tabsOn then
        local pack = SideTab(f, tabsOn, PACK_ENTRY)
        pack:SetPoint("TOPLEFT", tabsOn, "TOPRIGHT", 0, -44)   -- (owner, 0.1.249: a little higher)
        f.packTab = pack
        above = pack
        pack:Paint()
    end
    -- the kinds' tabs under the block (0.1.408: Carry, Bank, Send, Sell; no Home tab); the bank's own page tabs hang from the last
    for i, entry in ipairs(ns.POCKET_KINDS) do
        local tab = SideTab(f, tabsOn, entry)
        if i == 1 and above then
            tab:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, -PACK_GAP)
        elseif above then
            tab:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, -2)
        else
            tab:SetPoint("TOPLEFT", tabsOn, "TOPRIGHT", 0, -44)
        end
        above = tab
        f.tabs[i] = tab
        tab:Paint()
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
    if f.intro.EnableMouse then f.intro:EnableMouse(true) end
    f.intro:HookScript("OnEnter", function()
        local kind = f.kind
        if kind then
            -- (owner, 2026-12-26: a kind lights all that is its, the reserve in the bank too)
            Light(f.characterKey, kind, function(claim) return claim.p.kind == kind end)
        end
    end)
    f.intro:HookScript("OnLeave", Unlight)
    f.headers = ns.UI.Pool(function() return Header(f.content) end)
    f.rows = ns.UI.Pool(function() return Cell(f.content) end)
    f.empties = ns.UI.Pool(function() return Empty(f.content) end)
    f.recips = ns.UI.Pool(function() return Recipients(f.content) end)
    f.sections = ns.UI.Pool(function() return SectionLabel(f.content) end)
    f.gap = CreateFrame("Frame", nil, f.content)
    f.gap.height = 30
    f.gap:SetHeight(30)
    f.gap.text = ns.UI.Text(f.gap, "GameFontDisableSmall")
    f.gap.text:SetPoint("BOTTOMLEFT", 2, 8)
    f.gap.text:SetText("Also banked by your Carry lists")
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
    bar.button:SetPoint("LEFT", 0, 0)
    bar.button:SetScript("OnClick", function(self)
        local key, kind, epoch, active = f.characterKey, f.kind, f.pocketEpoch, ns.CharKey()
        ns.NewPocketFor("send", self, nil, key, function()
            return f.characterKey == key and f.kind == kind and f:IsVisible()
                and f.pocketEpoch == epoch and ns.CharKey() == active
        end)
    end)
    bar:Hide()
    f.sendBar = bar

    -- a new list: a quiet plate under the lists, as wide as they are
    local new = CreateFrame("Button", nil, f.content)
    new.height = 34
    new:SetHeight(34)
    new.plate = new:CreateTexture(nil, "BACKGROUND")
    new.plate:SetPoint("TOPLEFT", 0, 0)
    new.plate:SetPoint("BOTTOMRIGHT", 0, 6)
    new.plate:SetColorTexture(0, 0, 0, 0.3)
    new.hover = new:CreateTexture(nil, "HIGHLIGHT")
    new.hover:SetAllPoints(new.plate)
    new.hover:SetColorTexture(ns.FLAG_TRIM[1], ns.FLAG_TRIM[2], ns.FLAG_TRIM[3], 0.15)
    new.text = ns.UI.Text(new, "GameFontNormal")
    new.text:SetPoint("CENTER", new.plate, "CENTER", 0, 0)
    new.text:SetText("+  New list")
    new:SetScript("OnClick", function(self)
        local key, kind, epoch, active = f.characterKey, f.kind, f.pocketEpoch, ns.CharKey()
        local function Valid()
            return f.characterKey == key and f.kind == kind and f:IsVisible()
                and f.pocketEpoch == epoch and ns.CharKey() == active
        end
        if ns.POCKET_KIND[kind].single then
            -- (owner, 2026-12-20) a group in the one list
            local list = ns.PocketsOf(kind, key)[1]
            if list and Valid() then
                ns.AskGroupName(function(name) if Valid() then ns.PocketAddSection(list, name) end end)
            end
            return
        end
        ns.NewPocketFor(kind, self, nil, key, Valid)
    end)
    new:Hide()
    f.newBar = new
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
