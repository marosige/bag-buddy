--[[
Bag Buddy - the loot swap (docs/vision.md, both modes). When the loot window has items your bags have
no room for, a small window beside it offers a swap: on the left what the mob has, on the right what
you would throw away for it (your cheapest things: quest items you surely don't need, then junk, then
what you would sell, then what belongs in the bank; never anything you keep, and nothing rare).
The best choice is ticked: an item goes for loot that is worth more, a quest item always. Untick a
loot row and the right side follows (loot one, throw one, skip the rest). "Delete and loot" processes
the selected pairs in order; a deletion cannot be undone and loot may still fail.
]]

local ADDON, ns = ...

local LOOT_ITEM = (Enum and Enum.LootSlotType and Enum.LootSlotType.Item) or 1
local REAGENT_BAG = (Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag) or 5
local MAX_THROW_QUALITY = 2   -- (rare and better are never offered)
ns.LOOT_MAX_THROW_QUALITY = MAX_THROW_QUALITY

---------------------------------------------------------------------------
-- Pure logic (tested in the smoke test)
---------------------------------------------------------------------------

-- Which loot does not fit. loot = { { slot, itemID, count, maxStack, family, reagent }, ... };
-- space = { free = n (ordinary slots), reagent = n (reagent bag slots), special = { [family] = n },
-- room = { [itemID] = what partial stacks still take } }. Returns the loot entries left without room.
function ns.LootFit(loot, space)
    local free, reagent = space.free or 0, space.reagent or 0
    local special, room = {}, {}
    for k, v in pairs(space.special or {}) do special[k] = v end
    for k, v in pairs(space.room or {}) do room[k] = v end
    local out = {}
    for _, l in ipairs(loot) do
        local count = l.count or 1
        -- first onto stacks you have
        local key = l.link or l.itemID
        local onto = math.min(room[key] or 0, count)
        room[key] = (room[key] or 0) - onto
        count = count - onto
        while count > 0 do
            -- a special bag of its kind (quiver, soul bag, ...), the reagent bag, then any bag
            local family
            for fam, n in pairs(special) do
                if n > 0 and l.family and bit and bit.band and bit.band(l.family, fam) ~= 0 then family = fam break end
            end
            if family then
                special[family] = special[family] - 1
            elseif l.reagent and reagent > 0 then
                reagent = reagent - 1
            elseif free > 0 then
                free = free - 1
            else
                break
            end
            -- a new stack takes up to its size, the rest of it fills the next slot
            local stack = math.max(l.maxStack or 1, 1)
            room[key] = (room[key] or 0) + math.max(stack - count, 0)
            count = count - stack
        end
        if count > 0 then table.insert(out, l) end
    end
    return out
end

-- The swap: rows = what does not fit, worth the most first, each ticked when the swap is worth it
-- (pairing the loot with the cheapest things in order). cands = what you could throw away, cheapest
-- first: { value, sure, ... }.
function ns.PlanSwap(need, cands)
    local rows = {}
    for _, l in ipairs(need) do table.insert(rows, { loot = l }) end
    table.sort(rows, function(a, b)
        if (a.loot.quest or false) ~= (b.loot.quest or false) then return a.loot.quest end
        if (a.loot.value or 0) ~= (b.loot.value or 0) then return (a.loot.value or 0) > (b.loot.value or 0) end
        return a.loot.slot < b.loot.slot
    end)
    for i, row in ipairs(rows) do
        local c = cands[i]
        row.ticked = c ~= nil and (row.loot.quest or c.sure or (row.loot.value or 0) > (c.value or 0)) or false
    end
    ns.AssignSwap(rows, cands)
    return rows
end

-- The right side follows the ticks: the ticked rows take the cheapest things in order
function ns.AssignSwap(rows, cands)
    local k = 0
    for _, row in ipairs(rows) do
        row.throw = nil
        if row.ticked then
            k = k + 1
            row.throw = cands[k]
            if not row.throw then row.ticked = false end
        end
    end
end

---------------------------------------------------------------------------
-- Reading the game
---------------------------------------------------------------------------

local function MaxStack(itemID)
    local size = (C_Item.GetItemMaxStackSizeByID and C_Item.GetItemMaxStackSizeByID(itemID))
        or select(8, C_Item.GetItemInfo(itemID))
    if type(size) == "number" and size > 0 then return size end
end

local function Space()
    local space = { free = 0, reagent = 0, special = {}, room = {} }
    for bag = 0, REAGENT_BAG do
        local n = C_Container.GetContainerNumSlots(bag)
        if type(n) ~= "number" then return nil end
        if n > 0 then
            local free, family = C_Container.GetContainerNumFreeSlots(bag)
            if type(free) ~= "number" or type(family) ~= "number" then return nil end
            if bag == REAGENT_BAG then
                space.reagent = free
            elseif family and family ~= 0 then
                space.special[family] = (space.special[family] or 0) + free
            else
                space.free = space.free + free
            end
            for slot = 1, n do
                local info = C_Container.GetContainerItemInfo(bag, slot)
                if info then
                    if not info.itemID then return nil end
                    local max = MaxStack(info.itemID)
                    if not max or type(info.stackCount) ~= "number" or info.stackCount < 1
                        or type(info.hyperlink) ~= "string" or info.hyperlink == "" then return nil end
                    if info.isLocked then return nil end
                    local left = max - info.stackCount
                    if left > 0 then space.room[info.hyperlink] = (space.room[info.hyperlink] or 0) + left end
                end
            end
        end
    end
    return space
end

-- what it would bring: a vendor's price or the auction's after the cut, the better one. The loot and what makes room for
-- it are measured alike, each by its own name ("of the Bear" is not "of the Owl"); a bound one only by the vendor's
local function Worth(itemID, link, count, bound)
    local vendor = (select(11, C_Item.GetItemInfo(itemID)) or 0) * (count or 1)
    local auction = not bound and ns.Full() and ns.AuctionPays and ns.AuctionPays(ns.PriceKey(itemID, link), count)
    return math.max(vendor, auction or 0)
end

-- (binds when picked up, or a quest item)
local BINDS = { [(Enum and Enum.ItemBind and Enum.ItemBind.OnAcquire) or 1] = true, [(Enum and Enum.ItemBind and Enum.ItemBind.Quest) or 4] = true }
local function LootWorth(itemID, link, count)
    return Worth(itemID, link, count, BINDS[(select(14, C_Item.GetItemInfo(itemID)))] or false)
end

local function LootFacts(itemID)
    if not (C_Item.GetItemFamily and C_Item.GetItemInfo) then return nil end
    local ok, family, reagent = pcall(function()
        return C_Item.GetItemFamily(itemID), select(17, C_Item.GetItemInfo(itemID))
    end)
    if not ok or type(family) ~= "number" or type(reagent) ~= "boolean"
        or (family ~= 0 and not (bit and bit.band)) then return nil end
    return family, reagent
end

local function LootItems()
    local loot, unreadable = {}, false
    for slot = 1, (GetNumLootItems() or 0) do
        if GetLootSlotType(slot) == LOOT_ITEM then
            local texture, name, quantity, currencyID, quality, locked, isQuestItem = GetLootSlotInfo(slot)
            local link = GetLootSlotLink(slot)
            local itemID = link and C_Item.GetItemInfoInstant(link)
            local maxStack = itemID and MaxStack(itemID)
            local family, reagent
            if itemID then family, reagent = LootFacts(itemID) end
            if itemID and type(link) == "string" and type(quantity) == "number" and quantity > 0
                and maxStack and maxStack > 0 and family ~= nil and reagent ~= nil and not locked and not currencyID then
                table.insert(loot, {
                    slot = slot, itemID = itemID, link = link, name = name, icon = texture,
                    count = quantity or 1, quality = quality, quest = isQuestItem or false,
                    maxStack = maxStack,
                    family = family, reagent = reagent,
                    value = LootWorth(itemID, link, quantity),
                })
            elseif not currencyID then
                unreadable = true
            end
        end
    end
    return loot, unreadable
end

-- your cheapest things, cheapest first (the Clean Up window's sure quest items, then Make Room's order)
local function Candidates()
    local list, seen, unavailable = {}, {}, 0
    local function Add(e, sure)
        local key = e.bag .. ":" .. e.slot
        if seen[key] or (e.quality or 1) > MAX_THROW_QUALITY then return end
        local snapshot = ns.VendorSnapshot and ns.VendorSnapshot(e, true)
        if not snapshot then unavailable = unavailable + 1; return end
        seen[key] = true
        snapshot.reason, snapshot.sure = e.reason, sure
        local info = C_Container.GetContainerItemInfo(e.bag, e.slot)
        snapshot.value = math.max(snapshot.value or 0, Worth(e.itemID, snapshot.link, snapshot.count, info and info.isBound))
        table.insert(list, snapshot)
    end
    local ok, quests = pcall(ns.FindUnneeded)
    for _, e in ipairs(ok and quests or {}) do
        if e.confidence == "high" then Add(e, true) end
    end
    local ok2, room = pcall(ns.FindRoom)
    if not ok or not ok2 then return {}, unavailable, true end
    for _, e in ipairs(ok2 and room or {}) do Add(e, false) end
    return list, unavailable
end

---------------------------------------------------------------------------
-- The window beside the loot window: a row per loot without room, Swap / Cancel
---------------------------------------------------------------------------

local ROW_H, WIDTH, MAX_ROWS = 44, 480, 6
local THROW_X = 236   -- the right half: what goes for it
local window, rows, cands, unavailable = nil, {}, {}, 0
local dismissed = false   -- Cancel: not again until the next loot window
local reviewed = false
local reportedUnreadable = false
local lastSwap   -- (the debug export) the last swap planned this session

local function ReportUnreadable()
    if reportedUnreadable then return end
    reportedUnreadable = true
    ns.Print("some loot or bag information could not be verified; review it again before deleting anything.")
end

local function SameCandidate(a, b)
    return a and b and a.guid == b.guid and a.character == b.character and a.player == b.player
        and a.bag == b.bag and a.slot == b.slot
        and a.itemID == b.itemID and a.link == b.link and a.count == b.count
        and a.place == b.place and a.sellTo == b.sellTo and a.yours == b.yours and a.active == b.active
end

local function PreserveSelection(previous, fresh, candidates)
    local old = {}
    for _, row in ipairs(previous) do
        local l = row.loot
        old[l.slot .. ":" .. l.link .. ":" .. l.count] = row
    end
    for _, row in ipairs(fresh) do
        local l = row.loot
        local prior = old[l.slot .. ":" .. l.link .. ":" .. l.count]
        row.prior = prior
        row.ticked = prior and prior.ticked or false
    end
    local changed
    repeat
        changed = false
        ns.AssignSwap(fresh, candidates)
        for _, row in ipairs(fresh) do
            if row.ticked and not SameCandidate(row.prior.throw, row.throw) then
                row.ticked, changed = false, true
            end
        end
    until not changed
    for _, row in ipairs(fresh) do row.prior = nil end
end

local function Half(row, x, width)
    local icon = ns.UI.ItemIcon(row, 32)
    icon:SetPoint("LEFT", x, 0)
    row:Track(icon)
    local name = ns.UI.Text(row, "GameFontHighlightSmall")
    name:SetPoint("TOPLEFT", icon, "TOPRIGHT", 6, -1)
    name:SetWidth(width)
    local line = ns.UI.Text(row, "GameFontDisableSmall")
    line:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -3)
    line:SetWidth(width)
    return icon, name, line
end

local function BuildRow(i)
    local row = ns.UI.Row(window.content, ROW_H)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    row:SetPoint("RIGHT")
    row.check = ns.UI.Checkbox(row)
    row.check:SetPoint("LEFT", 0, 0)
    row:Track(row.check)
    row.lootIcon, row.lootName, row.lootLine = Half(row, 30, 138)
    row.arrow = row:CreateTexture(nil, "ARTWORK")
    row.arrow:SetSize(20, 20)
    row.arrow:SetPoint("LEFT", THROW_X - 24, 0)
    row.arrow:SetTexture("Interface\\Buttons\\UI-SpellbookIcon-NextPage-Up")
    row.throwIcon, row.throwName, row.throwLine = Half(row, THROW_X, 156)
    row.check:SetScript("OnClick", function(self)
        if window.busy then self:SetChecked(row.data and row.data.ticked); return end
        if row.data then row.data.ticked = self:GetChecked() and true or false end
        ns.AssignSwap(rows, cands)
        ns.RefreshLootSwap(true)
    end)
    row:SetScript("OnClick", function() if not window.busy then row.check:Click() end end)
    ns.UI.Tooltip(row.lootIcon, function(tip)
        if row.data then tip:SetLootItem(row.data.loot.slot) end
    end)
    ns.UI.Tooltip(row.throwIcon, function(tip)
        local t = row.data and row.data.throw
        if t then tip:SetBagItem(t.bag, t.slot) end
    end)
    return row
end

local function Fill(row, data)
    row.data = data
    local l, t = data.loot, data.throw
    row.check:SetChecked(data.ticked)
    ns.UI.SetItem(row.lootIcon, l.icon, l.quality, l.count)
    row.lootName:SetText(ns.UI.NameOf(l))
    row.lootLine:SetText(l.quest and "Quest item" or (l.value > 0 and ns.Money(l.value) or ""))
    row.arrow:SetShown(t ~= nil)
    row.throwIcon:SetShown(t ~= nil)
    if t then
        ns.UI.SetItem(row.throwIcon, t.icon, t.quality, t.count)
        row.throwName:SetText(ns.UI.NameOf(t))
        row.throwLine:SetText(t.reason or (t.value > 0 and ns.Money(t.value)) or "")
    else
        row.throwName:SetText(data.ticked and "" or "|cff808080Leave it|r")
        row.throwLine:SetText("")
    end
    row:Show()
end

local Swap, Stop   -- (below)

local function Close()
    if not window then return end
    window.auto = true
    window:Hide()
    window.auto = nil
end

local function CreateWindow()
    local f = ns.UI.Companion("BagBuddyLootSwap", "Bag Buddy - Bags Full", WIDTH, 200, LootFrame, function(aside)
        if window and not window.auto and not aside then dismissed = true end
        if Stop then Stop() end
    end)
    f.onRoom = function() ns.RefreshLootSwap() end
    window = f
    ns.UI.Page(f, { columns = true })
    f.question = ns.UI.Text(f.toolbar, "GameFontHighlightSmall")
    f.question:SetAllPoints()
    f.question:SetWordWrap(true)
    ns.UI.ColumnTitle(f, "Loot", 30, "LEFT")
    ns.UI.ColumnTitle(f, "Throw away for it", THROW_X, "LEFT")
    f.scroll:EnableMouseWheel(true)
    f.scroll:SetScript("OnMouseWheel", function(self, delta)
        local offset = (tonumber((self:GetVerticalScroll())) or 0) - delta * ROW_H
        local range = tonumber((self:GetVerticalScrollRange())) or 0
        self:SetVerticalScroll(math.max(0, math.min(range, offset)))
    end)
    f.rowFrames = {}
    f.swap = ns.UI.Button(f.footer, "Delete and loot", 150, 22)
    f.swap:SetPoint("RIGHT", 0, 0)
    f.swap:SetScript("OnClick", function() Swap() end)
    f.cancel = ns.UI.Button(f.footer, CANCEL or "Cancel", 80, 22)
    f.cancel:SetPoint("LEFT", 0, 0)
    f.cancel:SetScript("OnClick", function() dismissed = true; f:Hide() end)
    return f
end

local function WindowHeight(frame, count)
    local parentScale = tonumber((UIParent:GetEffectiveScale())) or 1
    if parentScale <= 0 then parentScale = 1 end
    local scale = (tonumber((frame:GetEffectiveScale())) or 1) / parentScale
    if scale <= 0 then scale = 1 end
    local available = math.max(0, (tonumber((UIParent:GetHeight())) or 600) - 16) / scale
    return math.min(available, 138 + math.min(count, MAX_ROWS) * ROW_H)   -- (the bands and the column names)
end

-- keep = only redraw (a tick changed), else read the loot and the bags again
function ns.RefreshLootSwap(keep)
    if not keep then
        if dismissed or not LootFrame or not LootFrame:IsShown() or (window and window.busy) then return end
        local space = Space()
        if not space then ReportUnreadable(); return Close() end
        local loot, unreadable = LootItems()
        if unreadable then ReportUnreadable() end
        local need = ns.LootFit(loot, space)
        if #need == 0 then return Close() end
        local failed
        cands, unavailable, failed = Candidates()
        if failed then ReportUnreadable() end
        local fresh = ns.PlanSwap(need, cands)
        if reviewed then PreserveSelection(rows, fresh, cands) end
        rows = fresh
        lastSwap = { at = time and time() or 0, space = space, loot = loot, need = need, cands = cands,
            unavailable = unavailable, rows = rows }
    end
    if not window then
        local ok, err = pcall(CreateWindow)
        if not ok then
            window = nil
            ns.Print("could not build the window: " .. tostring(err))
            return
        end
    end
    for i, data in ipairs(rows) do
        window.rowFrames[i] = window.rowFrames[i] or BuildRow(i)
        Fill(window.rowFrames[i], data)
    end
    for i = #rows + 1, #window.rowFrames do window.rowFrames[i]:Hide() end
    local n = 0
    for _, r in ipairs(rows) do if r.ticked then n = n + 1 end end
    -- one item: the question says it all
    if #cands == 0 then
        window.question:SetText(unavailable > 0 and "No verified items can be swapped."
            or "No room, and nothing to throw away.")
    else
        window.question:SetText("Permanently deletes " .. (n > 1 and "one item for each click" or "the selected item")
            .. ". Loot is not guaranteed.")
    end
    window.swap:SetText(n > 1 and ("Delete and loot (1 of " .. n .. ")") or "Delete and loot")
    window.swap:SetEnabled(n > 0)
    window.content:SetHeight(math.max(1, #rows * ROW_H))
    window:SetHeight(WindowHeight(window, #rows))
    if not window:Place() then return end
    window:Show()
    reviewed = true
end

local LOOT_KEYS = { "slot", "itemID", "count", "link", "quality", "quest", "maxStack", "family", "reagent", "value" }
local THROW_KEYS = { "bag", "slot", "itemID", "count", "link", "quality", "value", "reason", "sure", "place", "sellTo",
    "yours", "active" }
local function Picked(x, keys)
    if not x then return nil end
    local out = {}
    for _, k in ipairs(keys) do out[k] = x[k] end
    return out
end

-- (the debug export) the room your bags have for loot now, and what would be offered to throw away for
-- it, cheapest first: read only. Returns the room, the list, how many items could not be verified, and
-- whether it failed
function ns.LootRoom()
    local space = Space()
    local list, unavailableCount, failed = Candidates()
    local out = {}
    for _, c in ipairs(list) do table.insert(out, Picked(c, THROW_KEYS)) end
    return space, out, unavailableCount, failed
end

-- (the debug export) the last loot window that needed a swap this session, as it was planned (the ticks
-- follow what the player clicked since): the loot, the room, what was offered and the pairs. nil: none yet
-- (a reload or logout keeps it: ns.db.lastLootSwap, written by PLAYER_LOGOUT below; this session's wins over it)
function ns.LastLootSwap()
    local s = lastSwap
    if not s then return nil end
    local out = { at = s.at, space = s.space, unavailable = s.unavailable, need = {}, loot = {}, candidates = {}, rows = {},
        shown = window and window:IsShown() and true or false }
    for _, l in ipairs(s.loot) do table.insert(out.loot, Picked(l, LOOT_KEYS)) end
    for _, l in ipairs(s.need) do table.insert(out.need, l.slot) end
    for _, c in ipairs(s.cands) do table.insert(out.candidates, Picked(c, THROW_KEYS)) end
    for _, row in ipairs(s.rows) do
        table.insert(out.rows, { lootSlot = row.loot.slot, ticked = row.ticked and true or false,
            throw = Picked(row.throw, THROW_KEYS) })
    end
    return out
end

---------------------------------------------------------------------------
-- Each deletion and loot must be observed before the next pair starts. The game deletes only inside a click, one item
-- for each click (see Cleanup.lua), so a click does one pair: it deletes, the timer waits until that is seen and loots.
-- Loot that has room by then goes on by itself; the next one to throw away waits for the next click.
---------------------------------------------------------------------------

local runner = CreateFrame("Frame")
local run
local TIMEOUT = 8
local lootSession = 0

Stop = function()
    local old = run
    run = nil
    local stopped, err = pcall(runner.SetScript, runner, "OnUpdate", nil)
    if window then window.busy = nil end
    if old then ns.ReleaseInventoryAction(old.actionToken) end
    if not stopped then
        ns.Print("the loot update could not be stopped; check your inventory.")
        if geterrorhandler then pcall(geterrorhandler(), err) end
    end
end

local function Abort()
    dismissed = true
    Stop()
    ns.Print("the loot swap stopped; check your bags and loot before trying again.")
    if not run then Close() end
end

local function DialogOpen()
    for i = 1, (STATICPOPUP_NUMDIALOGS or 4) do
        local dialog = _G["StaticPopup" .. i]
        if dialog and dialog.IsShown and dialog:IsShown() then return true end
    end
    return false
end

local function LootMatches(loot)
    if not loot or GetLootSlotType(loot.slot) ~= LOOT_ITEM or GetLootSlotLink(loot.slot) ~= loot.link then return false end
    local _, _, quantity, currencyID, _, locked = GetLootSlotInfo(loot.slot)
    return not locked and not currencyID and type(quantity) == "number" and quantity == loot.count
end

local function RefreshLootFacts(loot)
    local family, reagent = LootFacts(loot.itemID)
    if family == nil or reagent == nil then return false end
    loot.family, loot.reagent = family, reagent
    return true
end

local function PlayerIdentity()
    if not UnitGUID or not ns.CharKey then return nil end
    local ok, guid = pcall(UnitGUID, "player")
    local keyOK, key = pcall(ns.CharKey)
    if not ok or type(guid) ~= "string" or guid == ""
        or not keyOK or type(key) ~= "string" or key == "" then return nil end
    return guid, key
end

local function DeletedStackAbsent(t)
    if not ns.SlotIdentity or type(t.guid) ~= "string" or t.guid == "" then return nil end
    for bag = 0, REAGENT_BAG do
        local n = C_Container.GetContainerNumSlots(bag)
        if type(n) ~= "number" then return nil end
        for slot = 1, n do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info then
                local ok, identity = pcall(ns.SlotIdentity, bag, slot)
                if not ok or type(identity) ~= "table" or type(identity.guid) ~= "string"
                    or identity.guid == "" then return nil end
                if identity.guid == t.guid then
                    if bag ~= t.bag or slot ~= t.slot then return false end
                    return nil
                end
                if bag == t.bag and slot == t.slot then return nil end
            end
        end
    end
    return true
end

local function CountLink(link)
    local count = 0
    for bag = 0, REAGENT_BAG do
        local n = C_Container.GetContainerNumSlots(bag)
        if type(n) ~= "number" then return nil end
        for slot = 1, n do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info then
                if type(info.hyperlink) ~= "string" or info.hyperlink == ""
                    or type(info.stackCount) ~= "number" or info.stackCount < 1 then return nil end
                if info.hyperlink == link then count = count + info.stackCount end
            end
        end
    end
    return count
end

-- Simulate exactly the slot that would be freed, including the lost partial stack.
local function FitsAfterDelete(loot, t, space)
    local max = MaxStack(t.itemID)
    local _, family = C_Container.GetContainerNumFreeSlots(t.bag)
    if not max or type(family) ~= "number" then return false end
    local remaining = math.max(max - t.count, 0)
    space.room[t.link] = math.max((space.room[t.link] or 0) - remaining, 0)
    if t.bag == REAGENT_BAG then
        space.reagent = space.reagent + 1
    elseif family ~= 0 then
        space.special[family] = (space.special[family] or 0) + 1
    else
        space.free = space.free + 1
    end
    return #ns.LootFit({ loot }, space) == 0
end

local function StartLoot(loot)
    local active = run
    local matches = LootMatches(loot) and RefreshLootFacts(loot)
    if run ~= active then return end
    if not matches then return Abort() end
    local space = Space()
    if run ~= active then return end
    if not space or #ns.LootFit({ loot }, space) ~= 0 then return Abort() end
    local before = CountLink(loot.link)
    if not before then return Abort() end
    if run ~= active then return end
    run.phase, run.elapsed, run.before, run.cleared = "loot", 0, before, false
    LootSlot(loot.slot)
    if run == active and DialogOpen() then Abort() end
end

Swap = function()
    if run or not window or not LootFrame or not LootFrame:IsShown() then return end
    local player, character = PlayerIdentity()
    if not player then return Abort() end
    local selected = {}
    for _, r in ipairs(rows) do
        if r.ticked and r.throw then
            table.insert(selected, { loot = r.loot, throw = r.throw })
        end
    end
    if #selected == 0 then return end
    local actionToken = ns.AcquireInventoryAction("swapping loot")
    if not actionToken then return end
    run = { pairs = selected, index = 1, phase = "next", elapsed = 0,
        player = player, character = character, session = lootSession, actionToken = actionToken }
    local active = run
    local started, startError = pcall(function()
    window.busy = true
    window.swap:SetEnabled(false)
    if run ~= active then return end
    -- clicked = this is the click itself, which may delete
    local function Step(elapsed, clicked)
        if not LootFrame or not LootFrame:IsShown() then
            dismissed = true
            Stop()
            if not run then Close() end
            return
        end
        local playerNow, characterNow = PlayerIdentity()
        if playerNow ~= run.player or characterNow ~= run.character or run.session ~= lootSession then return Abort() end
        if InCombatLockdown() or DialogOpen() or not ns.CursorEmpty() then return Abort() end
        run.elapsed = run.elapsed + elapsed
        if run.elapsed > TIMEOUT then return Abort() end
        local pair = run.pairs[run.index]
        if not pair then dismissed = true; Stop(); if not run then Close() end; return end
        local loot, t = pair.loot, pair.throw
        if run.phase == "next" then
            if not LootMatches(loot) or not RefreshLootFacts(loot) then return Abort() end
            local space = Space()
            if not space then return Abort() end
            if #ns.LootFit({ loot }, space) == 0 then return StartLoot(loot) end
            if not clicked then
                Stop()
                if not run then ns.RefreshLootSwap() end
                return
            end
            ns.MarkDirty()
            if not (ns.VendorMatches and ns.VendorMatches(t))
                or not ns.CheckedQuestInUse
                or ns.CheckedQuestInUse(t.bag, t.slot, t.itemID, t.name) ~= false then return Abort() end
            if not FitsAfterDelete(loot, t, space) then return Abort() end
            if run ~= active then return end
            C_Container.PickupContainerItem(t.bag, t.slot)
            if run ~= active then return end
            local picked = ns.CursorFromSlot(t, t.bag, t.slot)
            if run ~= active then return end
            if not picked then return Abort() end
            if run ~= active then return end
            run.phase, run.elapsed, run.bagUpdated = "delete", 0, false
            DeleteCursorItem()
            if run == active and DialogOpen() then return Abort() end
        elseif run.phase == "delete" then
            if not LootMatches(loot) or not RefreshLootFacts(loot) then return Abort() end
            if run.bagUpdated then
                if DeletedStackAbsent(t) ~= true then return Abort() end
                local space = Space()
                if not space or #ns.LootFit({ loot }, space) ~= 0 then return Abort() end
                StartLoot(loot)
            end
        elseif run.phase == "loot" and run.cleared then
            local count = CountLink(loot.link)
            if count and count >= run.before + loot.count then
                run.index, run.phase, run.elapsed = run.index + 1, "next", 0
            end
        end
    end
    local function Guarded(elapsed, clicked)
        if run ~= active then return end
        local ok, err = pcall(Step, elapsed, clicked)
        if not ok then
            if run == active then Abort() end
            if geterrorhandler then geterrorhandler()(err) end
        end
    end
    runner:SetScript("OnUpdate", function(_, elapsed) Guarded(elapsed) end)
    Guarded(0, true)
    end)
    if not started then
        if run == active then Abort() end
        if geterrorhandler then geterrorhandler()(startError) end
    end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------

local saver = CreateFrame("Frame")
saver:RegisterEvent("PLAYER_LOGOUT")
saver:SetScript("OnEvent", function()
    if ns.db and lastSwap then
        local ok, last = pcall(ns.LastLootSwap)
        if ok and last then
            last.shown = nil
            ns.db.lastLootSwap = last
        end
    end
end)

local events = CreateFrame("Frame")
events:RegisterEvent("LOOT_OPENED")
events:RegisterEvent("LOOT_SLOT_CLEARED")
events:RegisterEvent("LOOT_CLOSED")
events:RegisterEvent("BAG_UPDATE_DELAYED")
events:RegisterEvent("GET_ITEM_INFO_RECEIVED")
events:SetScript("OnEvent", function(_, event, ...)
    if not ns.db then return end
    if event == "LOOT_OPENED" then
        if run then Abort() end
        lootSession = lootSession + 1
        local session = lootSession
        dismissed = false
        reviewed = false
        reportedUnreadable = false
        ns.RefreshLootSwap()
        if C_Timer and C_Timer.After then
            C_Timer.After(0, function()
                if session == lootSession then ns.RefreshLootSwap() end
            end)
        end
    elseif event == "LOOT_CLOSED" then
        lootSession = lootSession + 1
        dismissed = true
        Stop()
        Close()
    elseif run then
        if event == "BAG_UPDATE_DELAYED" and run.phase == "delete" then run.bagUpdated = true end
        if event == "LOOT_SLOT_CLEARED" and run.phase == "loot" then
            local slot = select(1, ...)
            if slot == run.pairs[run.index].loot.slot then run.cleared = true end
        end
    elseif GetNumLootItems and (GetNumLootItems() or 0) > 0 then
        ns.RefreshLootSwap()
    end
end)
