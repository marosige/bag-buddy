--[[
Bag Buddy - your bank, and your other characters' items, from anywhere: the menu under the combined bag's icon (BagButton.lua) or the bag menu
opens a copy of the game's bank window
(Blizzard_UIPanels_Game/Camelot/BankFrame.xml and the BankPanel it uses) with what the bank held when
you last saw it (or holds now, when it is open). Every item sits in its own slot as in the bank: eight
to a row, 88 to a page, the pages as side tabs (another character's bags, then the bank, then the
warband bank), the bags along the bottom, Bag Buddy's marks on your own items. Nothing moves from
here: no search, no sort button. (owner, 2026-12-22) A click or a drag brings an item to the mouse as at
the bank, for your lists only (PocketTab.lua, ns.HoldItem); anywhere else it is refused.
Your own bank (owner, 0.1.370: "it should look the same as at the bank"): Bank Buddy's middle and
right beside it (BankBuddy.lua, ns.HostBankBuddy), your bags usable there, and "View only" where the
bank's search box sits.
]]

local ADDON, ns = ...

-- the game's bank window (Camelot): 480 wide, 460 high up to six rows, one row more = 47 higher
local WIDTH, HEIGHT, ROW_H, MIN_ROWS = 480, 460, 47, 6
local GAP, POCKETS_W = 40, 300
local COLUMNS, PER_PAGE = 8, 88
local SIZE, STEP, LEFT, TOP = 37, 50, 47, 63
local PAGE_ICONS = {
    char = { "Interface\\Icons\\INV_SideTab_Bank_c60", "Interface\\Icons\\ACHIEVEMENT_GUILDPERK_MOBILEBANKING",
        "Interface\\Icons\\TRADE_ARCHAEOLOGY_CHESTOFTINYGLASSANIMALS", "Interface\\Icons\\Ability_Racial_PackHobgoblin" },
    warband = { "Interface\\Icons\\UI_Warbands" },
    bags = { "Interface\\Icons\\INV_Misc_Bag_08" },
}
local window, dungeonReview
local viewRevision, viewEpoch = 0, 0
-- whose items (a character key, nil = you), which place, which page
local view = { which = "char", page = 1, filters = { classes = {}, armor = {}, roles = {} } }
local Fill

-- (owner, 0.1.370) your own bank: beside Bank Buddy's middle and right, as at the bank; another
-- character's: the bank's part and their lists
local function Place(hub)
    local w = window
    w:SetWidth(WIDTH + (hub and ns.BANK_BUDDY_EXTRA or (ns.Full() and GAP + POCKETS_W or 0)))
    if w.pockets then
        w.pockets:SetShown(not hub)
        for _, tab in ipairs(w.pockets.tabs or {}) do tab:SetShown(not hub) end
        -- (the Packing tab is not among the kinds' tabs: left shown it lay over Bank Buddy's own and took its clicks)
        if w.pockets.packTab then w.pockets.packTab:SetShown(not hub) end
    end
    local pad = ns.BANK_BUDDY_PAD or 14
    w.character:ClearAllPoints()
    if hub then
        w.character:SetPoint("TOPLEFT", hub.mid, "TOPLEFT", pad, -2)
        w.character:SetWidth(hub.midWidth - 110)
    else
        w.character:SetPoint("TOPLEFT", w, "TOPLEFT", 64, -32)
        w.character:SetWidth(320)
    end
    if w.filters then
        w.filters:ClearAllPoints()
        if hub then
            w.filters:SetPoint("TOPRIGHT", hub.mid, "TOPRIGHT", -pad, -2)
        else
            w.filters:SetPoint("TOPRIGHT", w, "TOPLEFT", WIDTH - 10, -31)
        end
    end
    w.viewOnly:SetShown(hub ~= nil)
    -- your money: bottom right of the window, as at the bank (the game's own coin box goes there)
    w.moneyBorder:ClearAllPoints()
    if hub then
        w.moneyBorder:SetPoint("BOTTOMRIGHT", w, "BOTTOMRIGHT", -6, 7)
    else
        w.moneyBorder:SetPoint("BOTTOMLEFT", w, "BOTTOMLEFT", WIDTH - 184, 7)
    end
end

local function CharacterLabel(c)
    local label = ns.CharText and ns.CharText(c) or c.name
    return label .. (c.level and (" |cff999999" .. c.level .. "|r") or "")
end

function ns.BankCharacterHeader(parent, selectCharacter)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(320, 24)
    button.text = button:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    button.text:SetPoint("LEFT")
    button.text:SetPoint("RIGHT", button, "RIGHT", -18, 0)
    button.text:SetJustifyH("LEFT")
    button.text:SetWordWrap(false)
    button.arrow = button:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    button.arrow:SetPoint("RIGHT")
    button.arrow:SetText("|cffaaaaaa\226\150\190|r")
    function button:RefreshCharacter(key)
        local me = ns.CharKey()
        local other = key and key ~= me
        local character = ns.db.chars and ns.db.chars[key or me] or {}
        local _, class = UnitClass("player")
        local name = other and (character.name or key:match("^(.-)%-") or key) or ns.FullName()
        local text = CharacterLabel({ name = name, class = not other and class or character.class,
            level = (not other and UnitLevel and UnitLevel("player")) or character.level })
        local others = ns.OtherCharacters()
        local hasOthers = #others > 0
        local signature, choices = { key or me, text }, {}
        for _, c in ipairs(others) do
            table.insert(choices, c.key .. "\001" .. CharacterLabel(c))
        end
        table.sort(choices)
        for _, choice in ipairs(choices) do table.insert(signature, choice) end
        signature = table.concat(signature, "\001")
        if self.signature ~= signature then
            self.signature = signature
            self.revision = (self.revision or 0) + 1
        end
        self.text:SetText(text)
        self.arrow:SetShown(hasOthers)
        self:EnableMouse(hasOthers and MenuUtil and MenuUtil.CreateContextMenu and true or false)
        return text
    end
    button:SetScript("OnClick", function(self)
        if not (MenuUtil and MenuUtil.CreateContextMenu) then return end
        local revision = self.revision
        local function Select(key)
            if self:IsVisible() and self.revision == revision then selectCharacter(key) end
        end
        MenuUtil.CreateContextMenu(self, function(_, root)
            if root.SetScrollMode then root:SetScrollMode(math.min(500, UIParent:GetHeight() - 40)) end
            local _, class = UnitClass("player")
            local mine = ns.db.chars and ns.db.chars[ns.CharKey()] or {}
            root:CreateButton(CharacterLabel({ name = ns.FullName(), class = class or mine.class,
                level = (UnitLevel and UnitLevel("player")) or mine.level }), function() Select(nil) end)
            for _, character in ipairs(ns.OtherCharacters()) do
                local key = character.key
                root:CreateButton(CharacterLabel(character), function() Select(key) end)
            end
        end)
    end)
    button:HookScript("OnHide", function(self) self.revision = (self.revision or 0) + 1 end)
    return button
end

function ns.BankGearFilterMenu(button, filters, key, changed, review, valid)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then
        ns.Print("the gear filter menu is unavailable.")
        return
    end
    MenuUtil.CreateContextMenu(button, function(_, root)
        root:CreateTitle("Highlight matching gear")
        local function Add(group, label, value, text)
            group:CreateCheckbox(text, function() return filters[label][value] == true end, function()
                if not valid() then return end
                filters[label][value] = not filters[label][value] and true or nil
                changed()
            end)
        end
        local classes = root:CreateButton("Classes listed on item")
        for _, class in ipairs(ns.CLASS_TOKENS) do
            local token = class
            local name = LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[token] or token
            Add(classes, "classes", token, name)
        end
        local armor = root:CreateButton("Armor material")
        for _, material in ipairs({ {1, "Cloth"}, {2, "Leather"}, {3, "Mail"}, {4, "Plate"} }) do
            Add(armor, "armor", material[1], material[2])
        end
        local roles = root:CreateButton("Your gear roles")
        for _, role in ipairs(ns.GEAR_ROLES) do Add(roles, "roles", role.key, role.label) end
        if ns.db.chars and ns.db.chars[key] then
            local profile = root:CreateButton("Roles for selected character")
            for _, role in ipairs(ns.GEAR_ROLES) do
                local selected = role.key
                profile:CreateCheckbox(role.label, function() return ns.ProfileRoles(key)[selected] == true end,
                    function()
                        if not valid() then return end
                        ns.SetProfileRole(key, selected, not ns.ProfileRoles(key)[selected])
                        changed()
                    end)
            end
        end
        root:CreateDivider()
        root:CreateButton("Review highlighted gear on this page...", function() if valid() then review() end end)
        root:CreateButton("Clear filters", function()
            if not valid() then return end
            filters.classes, filters.armor, filters.roles = {}, {}, {}
            changed()
        end)
    end)
end

function ns.BankGearMatch(itemID, link, key, filters)
    if not ns.GearFiltersActive(filters) then return true, false end
    local facts = ns.Facts(itemID, link)
    local matches = ns.GearFilterMatches(facts, filters, ns.GearRoleTags(itemID, key))
    local gear = facts and (facts.classID == 2 or facts.classID == 4)
    return matches, matches and gear and true or false
end

local function InvalidateReview()
    viewRevision = viewRevision + 1
    if dungeonReview and dungeonReview:IsShown() then dungeonReview:Hide() end
end

function ns.CloseDungeonReview()
    InvalidateReview()
end

local function ChangeView()
    viewEpoch = viewEpoch + 1
    if ns.LetGo then ns.LetGo() end   -- (the item at the mouse was of the view before)
    InvalidateReview()
end

local function HideTooltip() GameTooltip:Hide() end

-- the slot whose item is at the mouse is grey, as one the game holds
local function ShowHeld()
    local item = ns.HeldItem and ns.HeldItem()
    for _, b in ipairs(window.slots) do
        local on = item ~= nil and item.home == window and b.itemID ~= nil and item.bag == b.bag and item.slot == b.slot
        b.icon:SetDesaturated(on)
        b.icon:SetAlpha(on and 0.5 or 1)
    end
end

-- why an item of this view goes nowhere but on a list: another character's is not yours to move at all
local function Refusal()
    if view.key and view.which ~= "warband" then return "That item is another character's: here it can only go on a list." end
end

-- a click or a drag on a slot. The game's own item at the mouse is refused: this bank is a memory
local function Lift(b)
    if CursorHasItem() then ns.NeedsBank(Refusal()) return end
    local item = ns.HeldItem()
    if item then
        -- (put back where it lay: nothing to say; on another slot: that is a move)
        if item.bag == b.bag and item.slot == b.slot then ns.LetGo() else ns.RefuseHeld() end
        return
    end
    if not b.itemID then return end
    ns.HoldItem({ itemID = b.itemID, link = b.link, icon = b.icon:GetTexture(), home = window,
        bag = b.bag, slot = b.slot, refuse = Refusal(), done = ShowHeld })
    ShowHeld()
end

-- one slot of the bank: the bank's empty slot, or the item with the bank's slot frame around it
local function Slot(i)
    local b = window.slots[i]
    if b then return b end
    b = ns.UI.ItemIcon(window.items, SIZE)
    b:SetPoint("TOPLEFT", window, "TOPLEFT", LEFT + ((i - 1) % COLUMNS) * STEP,
        -(TOP + math.floor((i - 1) / COLUMNS) * ROW_H))
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    if ns.SetAtlas(b.bg, "bags-item-bankslot64") or ns.SetAtlas(b.bg, "bags-item-slot64") then
        b.bg:SetAllPoints()
    else
        b.bg:SetTexture("Interface\\Buttons\\UI-EmptySlot-Disabled")
        b.bg:SetPoint("CENTER")
        b.bg:SetSize(SIZE * 1.6, SIZE * 1.6)
    end
    b.frame = b:CreateTexture(nil, "ARTWORK", nil, 1)
    b.frame:SetAllPoints()
    -- the game's blue light for the bag the mouse is on (what its item buttons' BagIndicator draws)
    -- the game's own light, made as the bank's item button makes it (BankFrameTemplates.xml: BagIndicator =
    -- Interface\\Store\\store-item-highlight, one CENTER point, no size: the picture's own, blue with its border;
    -- the atlas ItemSlotState_Focused is the bag window's and is yellow here)
    b.glow = b:CreateTexture(nil, "OVERLAY", nil, -1)
    b.glow:SetTexture("Interface\\Store\\store-item-highlight")
    b.glow:SetPoint("CENTER")
    b.glow:Hide()
    b.glowEdge = {}
    b.count:SetFontObject("NumberFontNormal")
    b:SetScript("OnEnter", function(self)
        if not self.itemID then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if self.link then GameTooltip:SetHyperlink(self.link) else GameTooltip:SetItemByID(self.itemID) end
        if ns.Full() then GameTooltip:AddLine("Drag it onto a list, or right-click to pick one.", 0.1, 1, 0.1, true) end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", HideTooltip)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    if ns.Full() then
        b.answersHeld = true
        b:RegisterForDrag("LeftButton")
        b:SetScript("OnDragStart", function(self) if not ns.HeldItem() then Lift(self) end end)
        b:SetScript("OnDragStop", function() ns.DropHeld() end)
        b:SetScript("OnReceiveDrag", Lift)
    end
    b:SetScript("OnClick", function(self, button)
        if button == "LeftButton" then
            -- (a link into the chat, as from any item slot)
            if self.link and IsModifiedClick and IsModifiedClick() and HandleModifiedItemClick
                and HandleModifiedItemClick(self.link) then return end
            if ns.Full() then Lift(self) end
        elseif button == "RightButton" and self.itemID and ns.Full() then
            local epoch, itemID, link, key = viewEpoch, self.itemID, self.link, view.key
            ns.PocketMenu(self, itemID, key, function()
                return window:IsShown() and not ns.BankOpen() and viewEpoch == epoch and view.key == key
                    and self.itemID == itemID and self.link == link
            end, link)
        end
    end)
    window.slots[i] = b
    return b
end

-- (owner, 0.1.404: "the bag's places lit, as in your bags") the slots of the bank bag the mouse is on
-- (window.lightBag, set by its bag slot) take the blue light, those this page shows; another page's, none
local function LightSlots()
    local bag = window.lightBag
    for _, b in ipairs(window.slots) do
        local on = bag ~= nil and b.bag == bag
        b.glow:SetShown(on)
        for _, e in ipairs(b.glowEdge) do e:SetShown(on) end
    end
end

-- one of the bank's bag slots along the bottom (the game draws them at three quarters size)
local function BagSlot(i)
    local b = window.bags[i]
    if b then return b end
    b = CreateFrame("Button", nil, window.items)
    b:SetSize(SIZE, SIZE)
    b:SetScale(0.75)
    if i == 1 then
        b:SetPoint("LEFT", window, "BOTTOMLEFT", 200, 115)
    else
        b:SetPoint("TOPLEFT", window.bags[i - 1], "TOPLEFT", STEP, 0)
    end
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints()
    if not ns.SetAtlas(b.bg, "bank-frame-bag-slot-bg") then
        b.bg:SetTexture("Interface\\Paperdoll\\UI-PaperDoll-Slot-Bag")
    end
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    b.frame = b:CreateTexture(nil, "ARTWORK", nil, 1)
    b.frame:SetAllPoints()
    ns.SetAtlas(b.frame, "bank-frame-bag-slotframe")
    b.lock = b:CreateTexture(nil, "ARTWORK", nil, 2)
    b.lock:SetAllPoints()
    if not ns.SetAtlas(b.lock, "bankslot-icon-lock") then b.lock:SetColorTexture(0, 0, 0, 0.6) end
    b:SetHighlightTexture("Interface\\Buttons\\CheckButtonHilight", "ADD")
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if self.link then
            GameTooltip:SetHyperlink(self.link)
        elseif self.carried then
            GameTooltip:SetText(_G.EMPTY or "Empty")
        else
            GameTooltip:SetText(self.bought and (_G.BANK_BAG or "Bank Bag")
                or (_G.BANK_BAG_PURCHASE or "Purchasable Bank Slot"))
        end
        GameTooltip:Show()
        window.lightBag = self.bag
        LightSlots()
    end)
    b:SetScript("OnLeave", function()
        GameTooltip:Hide()
        window.lightBag = nil
        LightSlots()
    end)
    window.bags[i] = b
    return b
end

-- a page of the bank as a side tab, like the bank's own
local function PageTab(i)
    local tab = window.tabs[i]
    if tab then return tab end
    local ok
    ok, tab = pcall(CreateFrame, "Frame", nil, window, "LargeSideTabButtonTemplate")
    if ok and tab and tab.Icon and tab.SetCustomOnMouseUpHandler then
        tab:SetCustomOnMouseUpHandler(function(self, button, upInside)
            if button == "LeftButton" and upInside ~= false then
                ChangeView()
                view.which, view.page = self.which, self.page
                Fill()
            end
        end)
    else
        -- (a client without the game's side tab: a plain icon button)
        tab = CreateFrame("Button", nil, window)
        tab:SetSize(34, 34)
        tab.Icon = tab:CreateTexture(nil, "ARTWORK")
        tab.Icon:SetAllPoints()
        tab:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
        tab:SetScript("OnClick", function(self)
            ChangeView()
            view.which, view.page = self.which, self.page
            Fill()
        end)
        tab:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(self.tooltipText)
            GameTooltip:Show()
        end)
        tab:SetScript("OnLeave", HideTooltip)
    end
    if i == 1 then
        tab:SetPoint("TOPLEFT", window, "TOPLEFT", WIDTH, -60)   -- (moved under Bank Buddy's lists: Fill)
    else
        tab:SetPoint("TOPLEFT", window.tabs[i - 1], "BOTTOMLEFT", 0, -2)
    end
    window.tabs[i] = tab
    return tab
end

-- Bag Buddy's verdict on every remembered bank item, by "bag:slot" (decided with the bags)
local function Verdicts()
    local by = {}
    local remembered = ns.RememberedBank()
    if not remembered then return by end
    local mine = {}
    for _, e in ipairs(remembered) do mine[e] = true end
    for _, e in ipairs(ns.Evaluate(ns.CarriedBags(), nil, remembered)) do
        if mine[e] then by[e.bag .. ":" .. e.slot] = e end
    end
    return by
end

-- money as the game draws it: its coin frame, or our text where the client lacks it
local function Money(parent, name)
    local ok, m = pcall(CreateFrame, "Frame", name, parent, "SmallMoneyFrameTemplate")
    if ok and m and MoneyFrame_Update and MoneyFrame_SetType then
        MoneyFrame_SetType(m, "STATIC")
        function m:Set(copper) MoneyFrame_Update(self, copper) end
        return m
    end
    m = CreateFrame("Frame", nil, parent)
    m:SetSize(120, 16)
    m.text = m:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    m.text:SetPoint("RIGHT")
    function m:Set(copper) self.text:SetText(ns.Money(copper)) end
    return m
end

local function Pages(layout)
    local slots = 0
    for _, tab in ipairs(layout and layout.tabs or {}) do slots = slots + (tab.size or 0) end
    return math.max(1, math.ceil(slots / PER_PAGE))
end

-- the side tabs: another character's bags, the bank, then the warband bank (when ever seen)
local function PageList(key, other)
    local list = {}
    for _, which in ipairs({ "bags", "char", "warband" }) do
        local l = ns.BankLayout(which, key)
        if (l and (which ~= "bags" or other)) or which == "char" then
            for page = 1, Pages(l) do table.insert(list, { which = which, page = page }) end
        end
    end
    return list
end

local TITLES = {
    bags = function() return "Bags" end,
    char = function() return _G.BANK or "Bank" end,
    warband = function() return _G.ACCOUNT_BANK_PANEL_TITLE or "Warband Bank" end,
}

local function ViewMatchesSnapshot(key, which, page, filters)
    local layout = ns.BankLayout(which, key)
    local slots = {}
    for _, tab in ipairs(layout and layout.tabs or {}) do
        for slot = 1, (tab.size or 0) do table.insert(slots, { bag = tab.bag, slot = slot }) end
    end
    local first = (page - 1) * PER_PAGE
    local shown = math.max(0, math.min(PER_PAGE, #slots - first))
    local snapshot, matchesSnapshot = { key, which, tostring(page), tostring(shown) }, {}
    local filtered = ns.GearFiltersActive(filters)
    for i = 1, shown do
        local s = slots[first + i]
        local e = layout.items[s.bag] and layout.items[s.bag][s.slot]
        for _, value in ipairs({ s.bag, s.slot, e and e.itemID or "", e and e.link or "",
            e and e.count or "", e and e.icon or "", e and e.quality or "" }) do
            table.insert(snapshot, string.format("%q", tostring(value)))
        end
        local matches, gear = true, false
        if e and filtered then matches, gear = ns.BankGearMatch(e.itemID, e.link, key, filters) end
        table.insert(matchesSnapshot, matches and "1" or "0")
        table.insert(matchesSnapshot, gear and tostring(e.itemID) or "")
    end
    return window.snapshot == table.concat(snapshot, "\001")
        and window.matchesSnapshot == table.concat(matchesSnapshot, "\001")
end

function Fill()
    ns.RememberBank()
    local me = ns.CharKey()
    local key = view.key or me
    local other = key ~= me
    local who = other and (ns.db.chars and ns.db.chars[key] and ns.db.chars[key].name or key:match("^(.-)%-") or key)
    local layout = ns.BankLayout(view.which, key)
    local list = PageList(key, other)
    if not layout or (view.which == "bags" and not other) then
        view.which, view.page = list[1].which, 1
        layout = ns.BankLayout(view.which, key)
    end
    local carried = view.which == "bags"
    local wantHub = ns.Full() and not other and not ns.BankOpen() and ns.HostBankBuddy ~= nil
    -- (the view's own lists away first: their hiding clears the open kind Bank Buddy's lists set)
    if wantHub and window.pockets then window.pockets:Hide() end
    local hub = wantHub and ns.HostBankBuddy(window, WIDTH) or nil
    if not hub and window.hub and ns.HostBankBuddy then ns.HostBankBuddy(nil) end
    window.hub = hub
    Place(hub)

    -- the slots in the bank's order: bag after bag, slot after slot
    local slots = {}
    for t, tab in ipairs(layout and layout.tabs or {}) do
        local picture = ns.Full() and ns.SlotPicture(view.which, t, tab) or nil
        for slot = 1, (tab.size or 0) do table.insert(slots, { bag = tab.bag, slot = slot, picture = picture }) end
    end
    view.page = math.min(math.max(1, view.page), Pages(layout))
    local first = (view.page - 1) * PER_PAGE
    local shown = math.max(0, math.min(PER_PAGE, #slots - first))
    local snapshot, matchesSnapshot = { key, view.which, tostring(view.page), tostring(shown) }, {}
    local filtered = ns.GearFiltersActive(view.filters)
    -- (Bag Buddy's marks: only on your own items, decided for you)
    local verdicts = other and {} or Verdicts()
    for i = 1, shown do
        local s = slots[first + i]
        local e = layout.items[s.bag] and layout.items[s.bag][s.slot]
        for _, value in ipairs({ s.bag, s.slot, e and e.itemID or "", e and e.link or "",
            e and e.count or "", e and e.icon or "", e and e.quality or "" }) do
            table.insert(snapshot, string.format("%q", tostring(value)))
        end
        local b = Slot(i)
        b.bag, b.slot = s.bag, s.slot
        b.itemID, b.link = e and e.itemID, e and e.link
        b.gearCandidate = nil
        ns.UI.SetItem(b, e and e.icon, e and e.quality, e and e.count)
        -- (owner, 2026-12-22) an empty slot shows the bag it lies in, as the game's combined bag does
        if not ns.UI.EmptyBagLook(b, b.bg, not e and s.picture or nil) then
            local _ = ns.SetAtlas(b.bg, "bags-item-bankslot64") or ns.SetAtlas(b.bg, "bags-item-slot64")
        end
        -- (0.1.361: the snapshots were joined inside the loop, at the first filtered item, and the
        -- next slot's insert hit a string) every shown slot's state, as ViewMatchesSnapshot builds it
        local matches, gear = true, false
        if e and filtered then
            matches, gear = ns.BankGearMatch(e.itemID, e.link, key, view.filters)
            if gear then
                b.gearCandidate = { itemID = e.itemID, link = e.link, icon = e.icon, quality = e.quality }
            end
        end
        table.insert(matchesSnapshot, matches and "1" or "0")
        table.insert(matchesSnapshot, gear and tostring(e.itemID) or "")

        b:SetAlpha(matches and 1 or 0.25)
        ns.SetAtlas(b.frame, e and "bank-frame-bag-slotframe" or "bank-frame-item-slotframe")
        local verdict = e and verdicts[s.bag .. ":" .. s.slot] or nil
        b.bagBuddyVerdict = verdict   -- (the tooltip's "Bag Buddy:" line)
        ns.ShowMarks(b, ns.Full() and ns.db.showCoin and verdict or nil, true, carried)
        b:Show()
    end
    for i = shown + 1, #window.slots do
        window.slots[i].bag = nil
        window.slots[i]:Hide()
    end
    LightSlots()
    snapshot = table.concat(snapshot, "\001")
    if window.snapshot and window.snapshot ~= snapshot then ChangeView() end
    ShowHeld()
    window.snapshot = snapshot
    matchesSnapshot = table.concat(matchesSnapshot, "\001")
    if window.matchesSnapshot and window.matchesSnapshot ~= matchesSnapshot then InvalidateReview() end
    window.matchesSnapshot = matchesSnapshot
    local rows = math.ceil(shown / COLUMNS)
    window:SetHeight(HEIGHT + math.max(0, rows - MIN_ROWS) * ROW_H)
    ns.UI.FitScreen(window, window.originalScale, 80)
    -- (after the scale: the point is in the window's own units)
    if not window.moving then
        -- (owner, 2026-12-20: Shift-B opened it in the middle; it opens where the game puts the bank at a banker, on the left)
        if ns.SetBankPoint then ns.SetBankPoint(window, true) end
        window.bankPointSet = ns.db.bankPoint ~= nil
    end

    -- the bags: the first is the bank (or the backpack) itself, the rest are bag slots
    local tabs = layout and layout.tabs or {}
    local bagSlots = math.max(0, (layout and layout.max or #tabs) - 1)
    for i = 1, bagSlots do
        local tab = tabs[i + 1]
        local b = BagSlot(i)
        b.carried = carried
        b.bought, b.link = tab ~= nil, tab and tab.link
        b.bag = tab and tab.bag
        b.icon:SetTexture(tab and tab.icon)
        b.lock:SetShown(tab == nil and not carried)
        b:Show()
    end
    for i = bagSlots + 1, #window.bags do window.bags[i]:Hide() end
    window.bagText:SetShown(bagSlots > 0)

    for i, p in ipairs(list) do
        local tab = PageTab(i)
        tab.which, tab.page = p.which, p.page
        local icons = PAGE_ICONS[p.which]
        tab.Icon:SetTexture(icons[p.page] or icons[1])
        if p.which == "warband" then
            tab.tooltipText = string.format(_G.ACCOUNT_BANK_PAGE_NUMBER or "Warband Bank Page %d", p.page)
        elseif p.which == "bags" then
            tab.tooltipText = p.page > 1 and ("Bags " .. p.page) or "Bags"
        else
            tab.tooltipText = string.format(_G.PAGE_NUMBER or "Page %d", p.page)
        end
        if tab.SetChecked then tab:SetChecked(p.which == view.which and p.page == view.page) end
        tab:SetShown(#list > 1)   -- (owner, 2026-12-18: no pager with one page)
    end
    for i = #list + 1, #window.tabs do window.tabs[i]:Hide() end
    -- (as at the bank: the bank's page tabs under the lists' kinds, a gap between)
    local firstTab = window.tabs[1]
    if firstTab then
        firstTab:ClearAllPoints()
        if hub and hub.lastTab then
            firstTab:SetPoint("TOPLEFT", hub.lastTab, "BOTTOMLEFT", 0, -32)
        else
            firstTab:SetPoint("TOPLEFT", window, "TOPLEFT", WIDTH, -60)
        end
    end

    -- the title: whose (as in the menu it was opened from; the warband bank is everyone's), what,
    -- and that it is a memory
    local title = "Bank Buddy - " .. TITLES[view.which]() .. " - As you last saw it"
    if window.SetTitle then window:SetTitle(title) elseif window.TitleText then window.TitleText:SetText(title) end
    local text = window.character:RefreshCharacter(view.key)
    if window.pockets and not hub then
        window.pockets.characterKey = view.key
        window.pockets.owner:SetText("Lists: " .. text)
        window.pockets:RefreshPockets()
    end
    window.empty:SetText(other and ("Visit the bank with " .. who .. " once to see it here.")
        or "Visit your bank once to see it here.")
    window.empty:SetShown(layout == nil)
    if window.bankCount then
        local info = ns.BankFree(view.key)
        window.bankCount:Set(nil)   -- (owner, 2026-12-21: no free count on the bank's icon)
    end
    -- the bottom: what selling would leave you (left), the money (right), of the one you look at
    local money = ns.Purse and ns.Purse(key)
    window.money:SetShown(money ~= nil)
    window.moneyBorder:SetShown(money ~= nil)
    if money then window.money:Set(money) end
    -- what the next bank bag costs (red when too dear); nothing to buy it with here
    local cost = view.which ~= "bags" and layout and layout.cost
    window.costText:SetShown(cost and true or false)
    window.cost:SetShown(cost and true or false)
    if cost then
        window.cost:Set(cost)
        if SetMoneyFrameColorByFrame and window.cost.GetName and window.cost:GetName() then
            SetMoneyFrameColorByFrame(window.cost, money and money < cost and "red" or "white")
        end
    end
    if window.worth then
        window.worth.key = key
        window.worth:SetShown(ns.Full())
        if ns.Full() then window.worth:Update() end
    end
end

local function OpenDungeonReview(expectedRevision, live)
    if live then
        if not live.valid() then return end
    elseif not (window and window:IsShown()) or ns.BankOpen()
        or (expectedRevision and expectedRevision ~= viewRevision) then return end
    if not live and not ViewMatchesSnapshot(view.key or ns.CharKey(), view.which, view.page, view.filters) then
        ns.Print("the bank view changed; review it again.")
        return
    end
    local filters = live and live.filters or view.filters
    if not ns.GearFiltersActive(filters) then
        ns.Print("choose a gear filter before reviewing this page.")
        return
    end
    local entries, seen = {}, {}
    local slots = live and live.entries or window.slots
    for _, slot in ipairs(slots) do
        local e = live and slot or (slot:IsShown() and slot.gearCandidate)
        if e and not seen[e.itemID] then
            seen[e.itemID] = true
            table.insert(entries, { itemID = e.itemID, link = e.link, icon = e.icon,
                quality = e.quality, selected = true })
        end
    end
    if #entries == 0 then ns.Print("no highlighted gear on this page to review."); return end
    local key = live and ns.CharKey() or view.key or ns.CharKey()
    local sourceRevision, which, page = viewRevision, view.which, view.page
    local function SourceCurrent()
        if live then return live.valid() end
        return window and window:IsShown() and sourceRevision == viewRevision
            and (view.key or ns.CharKey()) == key and view.which == which and view.page == page and not ns.BankOpen()
            and ViewMatchesSnapshot(key, which, page, view.filters)
    end
    if not dungeonReview then
        local f = ns.UI.Window("BagBuddyDungeonReview", "Dungeon gear", 430, 480)
        ns.UI.Page(f)
        f.note = ns.UI.Text(f.toolbar, "GameFontHighlightSmall")
        f.note:SetPoint("LEFT", 0, 0)
        f.note:SetWidth(350)
        f.note:SetJustifyH("LEFT")
        f.choose = ns.UI.Button(f.footer, "Choose Carry list", 150, 22)
        f.choose:SetPoint("RIGHT", 0, 0)
        f.rows = ns.UI.Pool(function()
            local row = ns.UI.Row(f.content, 34)
            row.check = ns.UI.Checkbox(row)
            row.check:SetPoint("LEFT", 0, 0)
            row.item = ns.UI.ItemIcon(row, 26)
            row.item:SetPoint("LEFT", row.check, "RIGHT", 4, 0)
            row.item:EnableMouse(false)
            row.name = ns.UI.Text(row, "GameFontHighlightSmall")
            row.name:SetPoint("LEFT", row.item, "RIGHT", 6, 0)
            row.name:SetWidth(f.listWidth - 68)
            row.name:SetJustifyH("LEFT")
            row.check:SetScript("OnClick", function(self)
                row.entry.selected = self:GetChecked() and true or false
                f.revision = f.revision + 1
            end)
            return row
        end)
        f.choose:SetScript("OnClick", function(self)
            local items = {}
            for _, e in ipairs(f.entries) do if e.selected then table.insert(items, e.itemID) end end
            if #items == 0 then ns.Print("select at least one gear item."); return end
            if not (MenuUtil and MenuUtil.CreateContextMenu) then ns.Print("the Carry list menu is unavailable."); return end
            local session, revision, owner, sourceRevision = f.session, f.revision, f.key, f.sourceRevision
            local function Current()
                return f:IsShown() and f.session == session and f.revision == revision
                    and f.sourceRevision == sourceRevision and f.sourceCurrent()
            end
            local function Apply(p)
                if not Current() or not ns.PocketAddDungeonItems(p, owner, items) then
                    ns.Print("the review or Carry list changed; nothing was added.")
                    return
                end
                f:Hide()
                ns.Print("added the selected item types to " .. p.name .. " for Dungeons & Raids.")
            end
            MenuUtil.CreateContextMenu(self, function(_, root)
                root:CreateTitle("Add selected item types and enable Dungeons & Raids")
                for _, p in ipairs(ns.PocketsOf("carry", owner)) do
                    local target = p
                    root:CreateButton(target.name, function() Apply(target) end)
                end
                root:CreateDivider()
                root:CreateButton("New Carry list...", function()
                    C_Timer.After(0, function()
                        if not Current() then ns.Print("the review changed; nothing was added."); return end
                        ns.AskPocketName("carry", function(name)
                            if not Current() then ns.Print("the review changed; nothing was added."); return end
                            Apply(ns.NewPocket("carry", name, owner))
                        end)
                    end)
                end)
            end)
        end)
        dungeonReview = f
    end
    local f = dungeonReview
    f.session, f.revision, f.key, f.entries = (f.session or 0) + 1, 0, key, entries
    f.sourceRevision, f.which, f.page = viewRevision, view.which, view.page
    f.sourceCurrent = SourceCurrent
    local character = ns.db.chars and ns.db.chars[key]
    f.note:SetText("For " .. (character and character.name or ns.FullName()) .. ": all copies of each selected item type.")
    local frames = {}
    for i, e in ipairs(entries) do
        local row = f.rows:Get(i)
        row.entry = e
        row.check:SetChecked(e.selected)
        ns.UI.SetItem(row.item, e.icon, e.quality)
        row.name:SetText(e.link or ("Item " .. e.itemID))
        table.insert(frames, row)
    end
    f.rows:HideFrom(#entries + 1)
    ns.UI.Stack(f.content, frames)
    f.empty:Hide()
    f:Show()
end

function ns.OpenLiveDungeonReview(filters, entries, valid)
    OpenDungeonReview(nil, { filters = filters, entries = entries, valid = valid })
end

local function Create()
    local f = ns.UI.Window("BagBuddyBankView", "Bank Buddy", WIDTH + (ns.Full() and GAP + POCKETS_W or 0), HEIGHT)
    f.originalScale = f:GetScale()
    f:HookScript("OnHide", ChangeView)
    -- (Bank Buddy's middle and right go back to the bank's window)
    f:HookScript("OnHide", function()
        f.hub = nil
        if ns.HostBankBuddy then ns.HostBankBuddy(nil) end
    end)
    -- (the bank bag beside the backpack is lit while it is open)
    f:HookScript("OnShow", function() if ns.RefreshBankButton then ns.RefreshBankButton() end end)
    f:HookScript("OnHide", function() if ns.RefreshBankButton then ns.RefreshBankButton() end end)
    f:ClearAllPoints()
    f:SetPoint("CENTER", -20, 0)
    -- (owner, 0.1.371) dragged: kept with the bank's window (db.bankPoint, BankBuddy.lua)
    f:SetScript("OnDragStart", function(self)
        self.moving = true
        self:StartMoving()
    end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        self.moving = nil
        if self.SetUserPlaced then pcall(self.SetUserPlaced, self, false) end
        if ns.BankPointOf then ns.db.bankPoint = ns.BankPointOf(self) end
        if ns.SetBankPoint then ns.SetBankPoint(self) end
    end)
    f:SetClampedToScreen(true)
    f:SetClampRectInsets(-40, 40, 0, 0)
    UIParent:HookScript("OnSizeChanged", function()
        if f:IsShown() then ns.UI.FitScreen(f, f.originalScale, 80) end
    end)
    for _, event in ipairs({ "UI_SCALE_CHANGED", "DISPLAY_SIZE_CHANGED" }) do pcall(f.RegisterEvent, f, event) end
    f:SetScript("OnEvent", function()
        if f:IsShown() then ns.UI.FitScreen(f, f.originalScale, 80) end
    end)
    -- (owner, 0.1.372) the icon you picked for Bank Buddy, as on the bank's window
    function f:Portrait()
        local icon = ns.UI.BuddyIcon("bank", "window")
        if self.SetPortraitToAsset then pcall(self.SetPortraitToAsset, self, icon) end
    end
    f:Portrait()
    ns.On("icons", function() f:Portrait() end)

    -- the bank's own look: its tiled background, an inset border, the shadows along its edges
    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetPoint("TOPLEFT", 0, -20)
    bg:SetPoint("BOTTOMRIGHT", 0, 30)
    if ns.SetAtlas(bg, "bank-frame-background") then
        bg:SetHorizTile(true)
        bg:SetVertTile(true)
    else
        bg:Hide()
    end
    local ok, inset = pcall(CreateFrame, "Frame", nil, f, "NineSlicePanelTemplate")
    if ok and inset then
        inset:SetPoint("TOPLEFT", 0, -20)
        inset:SetPoint("BOTTOMRIGHT", 0, 30)
        inset:SetFrameLevel(f:GetFrameLevel())
        if NineSliceUtil and NineSliceUtil.ApplyLayoutByName then
            pcall(NineSliceUtil.ApplyLayoutByName, inset, "InsetFrameTemplate")
        end
        local shadowOk, shadows = pcall(CreateFrame, "Frame", nil, f, "BankPanelEdgeShadowTemplate")
        if shadowOk and shadows then
            shadows:ClearAllPoints()
            shadows:SetPoint("TOPLEFT")
            shadows:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT")
        end
    end

    -- the items above all of that
    f.items = CreateFrame("Frame", nil, f)
    f.items:SetAllPoints()
    f.items:SetFrameLevel(f:GetFrameLevel() + 3)
    f.slots, f.bags, f.tabs = {}, {}, {}

    local character = ns.BankCharacterHeader(f.items, function(key) ns.ShowItems(key, "char") end)
    character:SetPoint("TOPLEFT", f, "TOPLEFT", 64, -32)
    f.character = character

    if ns.Full() then
        local filters = ns.UI.Button(f.items, "Filters", 72, 22)
        filters:SetPoint("TOPRIGHT", f, "TOPLEFT", WIDTH - 10, -31)
        f.filters = filters
        filters:SetScript("OnClick", function(self)
            local epoch, key = viewEpoch, view.key or ns.CharKey()
            ns.BankGearFilterMenu(self, view.filters, view.key or ns.CharKey(), function()
                InvalidateReview()
                Fill()
            end, function()
                    local revision = viewRevision
                    C_Timer.After(0, function() OpenDungeonReview(revision) end)
            end, function()
                return f:IsShown() and not ns.BankOpen() and epoch == viewEpoch and (view.key or ns.CharKey()) == key
            end)
        end)
        ns.UI.Tooltip(filters, { "Gear filters", "Highlight matches; other items are dimmed. Class filters match only classes listed on the item. Assign roles by right-clicking gear." })
        local p = CreateFrame("Frame", nil, f)
        p:SetPoint("TOPRIGHT")
        p:SetPoint("BOTTOMRIGHT")
        p:SetWidth(POCKETS_W)
        p.width = POCKETS_W
        p.owner = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        p.owner:SetPoint("TOPLEFT", 6, -7)
        p.owner:SetPoint("RIGHT", -8, 0)
        p.owner:SetJustifyH("LEFT")
        p.owner:SetWordWrap(false)
        ns.UI.Page(p, {})
        p.toolbar:Hide()
        p.body:ClearAllPoints()
        p.body:SetPoint("TOPLEFT", 0, -25)
        p.body:SetPoint("BOTTOMRIGHT", -2, 10)
        ns.PocketPanel(p, true, f)
        ns.HookPockets()
        p:SetScript("OnHide", function() ns.SetPocketKind(nil) end)
        f.pockets = p
    end

    -- the bottom: "Bag Slots:", the bags, the divider above them
    f.bagText = f.items:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    f.bagText:SetSize(120, 40)
    f.bagText:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 15, 67)
    f.bagText:SetJustifyH("RIGHT")
    f.bagText:SetText(_G.BAGSLOTTEXT_COLON or "Bag Slots:")
    local divider = f.items:CreateTexture(nil, "ARTWORK")
    if ns.SetAtlas(divider, "bank-divider", true) then
        divider:SetScale(0.48)
        -- (centred on the bank's part, as Bank Buddy puts the bank's own)
        divider:SetPoint("BOTTOM", f, "BOTTOMLEFT", WIDTH / 2 / 0.48, 220)
    end
    -- (owner, 0.1.370: "show on the bank that it cannot be changed now") where the bank's search box
    -- sits: a lock and two words; the why in its tooltip
    local lock = CreateFrame("Frame", nil, f.items)
    lock:SetSize(WIDTH - 160, 24)
    lock:SetPoint("TOP", f, "TOPLEFT", WIDTH / 2, -31)
    lock.text = lock:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    lock.text:SetPoint("CENTER", 10, 0)
    lock.text:SetText("View only: visit a banker to move items")
    lock.icon = lock:CreateTexture(nil, "ARTWORK")
    lock.icon:SetSize(16, 16)
    lock.icon:SetPoint("RIGHT", lock.text, "LEFT", -5, 0)
    if not ns.SetAtlas(lock.icon, "bankslot-icon-lock") then
        lock.icon:SetTexture("Interface\\Buttons\\LockButton-Locked-Up")
    end
    lock:EnableMouse(true)
    lock:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText("Your bank as you last saw it")
        GameTooltip:AddLine("Items in the bank move only at a banker. Your bags in the middle and your lists work as usual, and you can drag what is in the bank onto a list.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    lock:SetScript("OnLeave", HideTooltip)
    lock:Hide()
    f.viewOnly = lock

    if ns.SellAllWidget then
        f.worth = ns.SellAllWidget(f.items)
        f.worth:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 14, 8)
    end
    local ok2, border = pcall(CreateFrame, "Frame", nil, f.items, "ThinGoldEdgeTemplate")
    if not ok2 then border = CreateFrame("Frame", nil, f.items) end
    border:SetSize(178, 19)
    border:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", WIDTH - 184, 7)
    f.moneyBorder = border
    f.money = Money(f.items, "BagBuddyViewMoney")
    f.money:SetPoint("RIGHT", border, "RIGHT")
    f.money:SetFrameLevel(f.items:GetFrameLevel() + 5)
    f.costText = f.items:CreateFontString(nil, "ARTWORK", "GameFontNormalMed3")
    f.costText:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 101, 45)
    f.costText:SetText(_G.COSTS_LABEL or "Cost:")
    f.cost = Money(f.items, "BagBuddyViewCost")
    f.cost:SetPoint("LEFT", f.costText, "RIGHT", 8, 0)
    f.empty = f.items:CreateFontString(nil, "ARTWORK", "GameFontDisable")
    f.empty:SetPoint("CENTER", f, "LEFT", WIDTH / 2, 20)
    f.empty:SetText("Visit your bank once to see it here.")
    -- (owner, 0.1.369) the bank's free slots on the icon, grey: as last seen, not now
    local portrait = f.GetPortrait and f:GetPortrait()
    if portrait then
        f.bankCount = ns.UI.FreeCount(f, portrait)
        -- (owner, 0.1.372: a click on the icon picks the icon, as at the bank)
        local hover = CreateFrame("Button", nil, f)
        hover:SetAllPoints(portrait)
        hover:SetFrameLevel(f.items:GetFrameLevel() + 6)
        hover:RegisterForClicks("LeftButtonUp")
        hover:SetScript("OnClick", function()
            GameTooltip:Hide()
            if ns.Full() then ns.OpenIconPicker(f) end
        end)
        hover:SetScript("OnEnter", function(self)
            local line = ns.FreeSlotText("bank", ns.BankFree(view.key))
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            GameTooltip:SetText("Bank Buddy", 1, 1, 1)
            if line then GameTooltip:AddLine(line, 1, 1, 1) end
            if ns.Full() then GameTooltip:AddLine("<Click to change the icon>", 0.1, 1, 0.1) end
            GameTooltip:Show()
        end)
        hover:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end
    ns.On("settings", function() if f:IsShown() then pcall(Fill) end end)
    f:Hide()
    return f
end

local function Open()
    if not window then
        local ok, result = pcall(Create)
        if not ok then
            ns.Print("could not build the window: " .. tostring(result))
            return false
        end
        window = result
    end
    window:Show()
    window.lightBag = nil   -- (a bag slot hidden under the mouse never saw it leave)
    if window.pockets then window.pockets:RefreshPockets() end
    local ok, err = pcall(Fill)
    if not ok then ns.Print("could not fill the window: " .. tostring(err)) end
    return true
end

function ns.CloseBankView()
    if window then window:Hide() end
end

-- (Settings > On your screen > Moved windows) back in the middle of the screen
function ns.ResetBankViewPosition()
    if not window then return end
    if ns.SetBankPoint then ns.SetBankPoint(window, true) end
    window.bankPointSet = false
end

function ns.BankViewShown()
    return window ~= nil and window:IsShown() == true
end

-- a character's items (key: nil = yours) at a place ("bags", "char" = the bank, "warband")
function ns.ShowItems(key, which)
    if ns.BankOpen() then
        ns.Print("close the bank before opening a saved view.")
        return
    end
    ChangeView()
    view.key = key ~= ns.CharKey() and key or nil
    view.which = which or (view.key and "bags" or "char")
    view.page = 1
    Open()
end

-- your bank: open, or closed again
function ns.ToggleBankView()
    if window and window:IsShown() and not view.key then
        window:Hide()
        return
    end
    ns.ShowItems(nil, "char")
end

local refreshPending = false
ns.On("placesChanged", function()
    if refreshPending or not (window and window:IsShown()) then return end
    refreshPending = true
    C_Timer.After(0.1, function()
        refreshPending = false
        if window and window:IsShown() then Fill() end
    end)
end)
