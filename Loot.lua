--[[
Bag Buddy - the loot swap (docs/vision.md, both modes). When the loot window has items your bags have
no room for, a small window beside it offers a swap: on the left what the mob has, on the right what
you would throw away for it (your cheapest things: quest items you surely don't need, then junk, then
what you would sell, then what belongs in the bank; never anything you keep, and nothing rare).
The best choice is ticked: an item goes for loot that is worth more, a quest item always. Untick a
loot row and the right side follows (loot one, throw one, skip the rest). "Swap" throws the ticked
ones' partners away and loots them; nothing happens without the press. No rules: you think there.
]]

local ADDON, ns = ...

local LOOT_ITEM = (Enum and Enum.LootSlotType and Enum.LootSlotType.Item) or 1
local REAGENT_BAG = (Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag) or 5
local MAX_THROW_QUALITY = 2   -- (rare and better are never offered)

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
        local onto = math.min(room[l.itemID] or 0, count)
        room[l.itemID] = (room[l.itemID] or 0) - onto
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
            room[l.itemID] = (room[l.itemID] or 0) + math.max(stack - count, 0)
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
    return (C_Item.GetItemMaxStackSizeByID and C_Item.GetItemMaxStackSizeByID(itemID))
        or select(8, C_Item.GetItemInfo(itemID)) or 1
end

local function Space()
    local space = { free = 0, reagent = 0, special = {}, room = {} }
    for bag = 0, REAGENT_BAG do
        local n = C_Container.GetContainerNumSlots(bag) or 0
        if n > 0 then
            local free, family = C_Container.GetContainerNumFreeSlots(bag)
            free = free or 0
            if bag == REAGENT_BAG then
                space.reagent = free
            elseif family and family ~= 0 then
                space.special[family] = (space.special[family] or 0) + free
            else
                space.free = space.free + free
            end
            for slot = 1, n do
                local info = C_Container.GetContainerItemInfo(bag, slot)
                if info and info.itemID then
                    local left = MaxStack(info.itemID) - (info.stackCount or 1)
                    if left > 0 then space.room[info.itemID] = (space.room[info.itemID] or 0) + left end
                end
            end
        end
    end
    return space
end

local function LootValue(itemID, count)
    local price = select(11, C_Item.GetItemInfo(itemID)) or 0
    local ah = ns.Full() and ns.AHPrice and ns.AHPrice(itemID)
    return math.max(price, ah or 0) * (count or 1)
end

local function LootItems()
    local loot = {}
    for slot = 1, (GetNumLootItems() or 0) do
        if GetLootSlotType(slot) == LOOT_ITEM then
            local texture, name, quantity, currencyID, quality, locked, isQuestItem = GetLootSlotInfo(slot)
            local link = GetLootSlotLink(slot)
            local itemID = link and C_Item.GetItemInfoInstant(link)
            if itemID and not locked and not currencyID then
                table.insert(loot, {
                    slot = slot, itemID = itemID, link = link, name = name, icon = texture,
                    count = quantity or 1, quality = quality, quest = isQuestItem or false,
                    maxStack = MaxStack(itemID),
                    family = C_Item.GetItemFamily and C_Item.GetItemFamily(itemID) or 0,
                    reagent = select(17, C_Item.GetItemInfo(itemID)) or false,
                    value = LootValue(itemID, quantity),
                })
            end
        end
    end
    return loot
end

-- your cheapest things, cheapest first (the Clean Up window's sure quest items, then Make Room's order)
local function Candidates()
    local list, seen = {}, {}
    local function Add(e, sure)
        local key = e.bag .. ":" .. e.slot
        if seen[key] or (e.quality or 1) > MAX_THROW_QUALITY then return end
        seen[key] = true
        table.insert(list, {
            bag = e.bag, slot = e.slot, itemID = e.itemID, link = e.link, icon = e.icon,
            count = e.count or 1, quality = e.quality, value = e.value or e.sell or 0,
            reason = e.reason, sure = sure,
        })
    end
    local ok, quests = pcall(ns.FindUnneeded)
    for _, e in ipairs(ok and quests or {}) do
        if e.confidence == "high" then Add(e, true) end
    end
    local ok2, room = pcall(ns.FindRoom)
    for _, e in ipairs(ok2 and room or {}) do Add(e, false) end
    return list
end

---------------------------------------------------------------------------
-- The window beside the loot window: a row per loot without room, Swap / Cancel
---------------------------------------------------------------------------

local ROW_H, WIDTH = 44, 460
local window, rows, cands = nil, {}, {}
local dismissed = false   -- Cancel: not again until the next loot window

local function Half(row, x)
    local icon = ns.UI.ItemIcon(row, 32)
    icon:SetPoint("LEFT", x, 0)
    row:Track(icon)
    local name = ns.UI.Text(row, "GameFontHighlightSmall")
    name:SetPoint("TOPLEFT", icon, "TOPRIGHT", 6, -1)
    name:SetWidth(150)
    local line = ns.UI.Text(row, "GameFontDisableSmall")
    line:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -3)
    line:SetWidth(150)
    return icon, name, line
end

local function BuildRow(i)
    local row = ns.UI.Row(window.body, ROW_H)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    row:SetPoint("RIGHT")
    row.check = ns.UI.Checkbox(row)
    row.check:SetPoint("LEFT", 0, 0)
    row:Track(row.check)
    row.lootIcon, row.lootName, row.lootLine = Half(row, 28)
    row.arrow = row:CreateTexture(nil, "ARTWORK")
    row.arrow:SetSize(20, 20)
    row.arrow:SetPoint("LEFT", 224, 0)
    row.arrow:SetTexture("Interface\\Buttons\\UI-SpellbookIcon-NextPage-Up")
    row.throwIcon, row.throwName, row.throwLine = Half(row, 250)
    row.check:SetScript("OnClick", function(self)
        if row.data then row.data.ticked = self:GetChecked() and true or false end
        ns.AssignSwap(rows, cands)
        ns.RefreshLootSwap(true)
    end)
    row:SetScript("OnClick", function() row.check:Click() end)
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
    row.lootName:SetText(l.link or l.name or "")
    row.lootLine:SetText(l.quest and "Quest item" or (l.value > 0 and ns.Money(l.value) or ""))
    row.arrow:SetShown(t ~= nil)
    row.throwIcon:SetShown(t ~= nil)
    if t then
        ns.UI.SetItem(row.throwIcon, t.icon, t.quality, t.count)
        row.throwName:SetText(t.link or "")
        row.throwLine:SetText(t.reason or (t.value > 0 and ns.Money(t.value)) or "")
    else
        row.throwName:SetText(data.ticked and "" or "|cff808080Leave it|r")
        row.throwLine:SetText("")
    end
    row:Show()
end

local Swap   -- (below)

local function Close()
    if not window then return end
    window.auto = true
    window:Hide()
    window.auto = nil
end

local function CreateWindow()
    local f = ns.UI.Window("BagBuddyLootSwap", "Bags Full", WIDTH, 140)
    window = f
    f.question = ns.UI.Text(f, "GameFontHighlight")
    f.question:SetPoint("TOPLEFT", 64, -34)
    f.question:SetPoint("RIGHT", -16, 0)
    f.question:SetJustifyH("LEFT")
    f.left = ns.UI.Text(f, "GameFontNormalSmall")
    f.left:SetPoint("TOPLEFT", 46, -64)
    f.left:SetText("Loot")
    f.right = ns.UI.Text(f, "GameFontNormalSmall")
    f.right:SetPoint("TOPLEFT", 268, -64)
    f.right:SetText("Throw away")
    f.body = CreateFrame("Frame", nil, f)
    f.body:SetPoint("TOPLEFT", 12, -80)
    f.body:SetPoint("RIGHT", -12, 0)
    f.rowFrames = {}
    f.swap = ns.UI.Button(f, "Swap", 110, 22)
    f.swap:SetPoint("BOTTOMRIGHT", -130, 12)
    f.swap:SetScript("OnClick", function() Swap() end)
    f.cancel = ns.UI.Button(f, CANCEL or "Cancel", 110, 22)
    f.cancel:SetPoint("BOTTOMRIGHT", -14, 12)
    f.cancel:SetScript("OnClick", function() dismissed = true; f:Hide() end)
    -- (Esc counts as Cancel; our own hiding does not)
    f:SetScript("OnHide", function() if not f.auto then dismissed = true end end)
    return f
end

-- keep = only redraw (a tick changed), else read the loot and the bags again
function ns.RefreshLootSwap(keep)
    if not keep then
        if dismissed or (window and window.busy) then return end
        local need = ns.LootFit(LootItems(), Space())
        if #need == 0 then return Close() end
        cands = Candidates()
        rows = ns.PlanSwap(need, cands)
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
    local first = rows[1]
    if #rows == 1 and first.throw then
        window.question:SetText("Swap it for " .. (first.throw.link or "your cheapest item") .. "?")
    elseif #cands == 0 then
        window.question:SetText("No room, and nothing to throw away.")
    else
        window.question:SetText(#rows == 1 and "No room for this." or ("No room for " .. #rows .. " items."))
    end
    window.swap:SetText(n > 1 and ("Swap (" .. n .. ")") or "Swap")
    window.swap:SetEnabled(n > 0)
    window:SetHeight(80 + #rows * ROW_H + 44)
    window:ClearAllPoints()
    if LootFrame and LootFrame:IsShown() then
        window:SetPoint("TOPLEFT", LootFrame, "TOPRIGHT", 8, 0)
    else
        window:SetPoint("CENTER")
    end
    window:Show()
end

---------------------------------------------------------------------------
-- The swap: throw the partners away one by one, then loot
---------------------------------------------------------------------------

local runner = CreateFrame("Frame")

local function Stop()
    runner:SetScript("OnUpdate", nil)
    if window then window.busy = nil end
    Close()
end

Swap = function()
    local throws, loots = {}, {}
    for _, r in ipairs(rows) do
        if r.ticked and r.throw then
            table.insert(throws, r.throw)
            table.insert(loots, r.loot.slot)
        end
    end
    if #throws == 0 then return end
    window.busy = true
    window.swap:SetEnabled(false)
    local acc, wait = 0, 0
    runner:SetScript("OnUpdate", function(_, elapsed)
        acc = acc + elapsed
        if acc < 0.25 then return end
        acc = 0
        if GetNumLootItems() == 0 then return Stop() end   -- (the loot window closed)
        local t = throws[1]
        if t then
            -- only what is still in that slot
            local info = C_Container.GetContainerItemInfo(t.bag, t.slot)
            if info and info.itemID == t.itemID and not info.isLocked and not CursorHasItem() then
                C_Container.PickupContainerItem(t.bag, t.slot)
                if CursorHasItem() then DeleteCursorItem() end
                table.remove(throws, 1)
            elseif not info or info.itemID ~= t.itemID then
                table.remove(throws, 1)   -- (gone already)
            end
            return
        end
        -- the slots are free once the server says so
        wait = wait + 1
        if wait < 2 then return end
        local slot = table.remove(loots, 1)
        if slot then
            LootSlot(slot)
        else
            dismissed = true   -- (what you left unticked stays left)
            return Stop()
        end
    end)
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------

local events = CreateFrame("Frame")
events:RegisterEvent("LOOT_OPENED")
events:RegisterEvent("LOOT_SLOT_CLEARED")
events:RegisterEvent("LOOT_CLOSED")
events:RegisterEvent("BAG_UPDATE_DELAYED")
events:SetScript("OnEvent", function(_, event)
    if not ns.db then return end
    if event == "LOOT_OPENED" then
        dismissed = false
        ns.RefreshLootSwap()
    elseif event == "LOOT_CLOSED" then
        Stop()
        dismissed = false
    elseif GetNumLootItems and (GetNumLootItems() or 0) > 0 then
        ns.RefreshLootSwap()
    end
end)
