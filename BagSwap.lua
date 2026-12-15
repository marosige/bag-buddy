--[[
Bag Buddy - swapping a bag (owner, 0.1.335; docs/vision.md "Swapping a bag"), and taking one off
(0.1.336: drag a bag that holds items onto an empty slot of your bags).

Drop a new bag on a bag slot whose bag still holds items (Bank Buddy's row, the bag window's "Show
bag slots"): the game would refuse it. Bag Buddy moves the old bag's items into your other bags (and
the open bank's free slots when the bags are too full), swaps the bags, brings back what went to the
bank, and sorts. Nothing moves when the items do not fit: it says how many.
]]

local ADDON, ns = ...

local STEP, SETTLE, TIMEOUT = 0.1, 0.4, 6

local function Band(a, b)
    if bit and bit.band then return bit.band(a, b) end
    local r, p = 0, 1
    while a > 0 and b > 0 do
        if a % 2 == 1 and b % 2 == 1 then r = r + p end
        a, b, p = math.floor(a / 2), math.floor(b / 2), p * 2
    end
    return r
end

-- (pure) can this item go into that free slot? dest: family (the bag's, 0 = anything), reagent (the
-- reagent bag: reagents only); item: family (GetItemFamily), reagent
function ns.SwapFits(item, dest)
    if dest.reagent then return item.reagent == true end
    if (dest.family or 0) ~= 0 then return Band(item.family or 0, dest.family) ~= 0 end
    return true
end

-- (pure) where the old bag's items go: each item a free slot it fits, special bags and the bank
-- last. Returns { {item, to} }, how many found no place
function ns.PlanBagEmpty(items, free)
    local order = {}
    for i, d in ipairs(free) do
        local rank = (d.bank and 3) or (((d.family or 0) ~= 0 or d.reagent) and 2) or 1
        table.insert(order, { d = d, rank = rank, i = i })
    end
    table.sort(order, function(a, b)
        if a.rank ~= b.rank then return a.rank < b.rank end
        return a.i < b.i
    end)
    local used, moves, left = {}, {}, 0
    for _, item in ipairs(items) do
        local placed = false
        for k, o in ipairs(order) do
            if not used[k] and ns.SwapFits(item, o.d) then
                used[k] = true
                table.insert(moves, { item = item, to = o.d })
                placed = true
                break
            end
        end
        if not placed then left = left + 1 end
    end
    return moves, left
end

---------------------------------------------------------------------------
-- Reading the bags
---------------------------------------------------------------------------

local REAGENT_BAG = (Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag) or 5

local function GUID(bag, slot)
    if not (C_Item and C_Item.GetItemGUID and ItemLocation) then return nil end
    local ok, guid = pcall(C_Item.GetItemGUID, ItemLocation:CreateFromBagAndSlot(bag, slot))
    return ok and type(guid) == "string" and guid or nil
end

local function Item(bag, slot)
    local info = C_Container.GetContainerItemInfo(bag, slot)
    if not info or not info.itemID then return nil end
    local reagent = select(17, C_Item.GetItemInfo(info.itemID))
    return { bag = bag, slot = slot, itemID = info.itemID, guid = GUID(bag, slot),
        family = C_Item.GetItemFamily and C_Item.GetItemFamily(info.itemID) or 0,
        reagent = reagent == true, locked = info.isLocked }
end

local function Slots(bag)
    return C_Container.GetContainerNumSlots(bag) or 0
end

local function BankBags()
    if not (ns.BankOpen and ns.BankOpen() and Enum and Enum.BankType) then return {} end
    return ns.BankBags(Enum.BankType.Character)
end

-- free slots outside the bag being swapped
local function FreeSlots(skip, withBank)
    local free = {}
    local function Add(bag, bank)
        local _, family = C_Container.GetContainerNumFreeSlots(bag)
        for slot = 1, Slots(bag) do
            if not C_Container.GetContainerItemInfo(bag, slot) then
                table.insert(free, { bag = bag, slot = slot, family = tonumber(family) or 0,
                    reagent = bag == REAGENT_BAG, bank = bank })
            end
        end
    end
    for _, bag in ipairs(ns.CarriedBags()) do
        if bag ~= skip then Add(bag, false) end
    end
    if withBank then
        for _, bag in ipairs(BankBags()) do Add(bag, true) end
    end
    return free
end

local function Find(guid, itemID)
    local bags = {}
    for _, bag in ipairs(ns.CarriedBags()) do table.insert(bags, bag) end
    for _, bag in ipairs(BankBags()) do table.insert(bags, bag) end
    for _, bag in ipairs(bags) do
        for slot = 1, Slots(bag) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.itemID == itemID and (not guid or GUID(bag, slot) == guid) then
                return bag, slot, info.isLocked
            end
        end
    end
end

local function Used(bag)
    local n = 0
    for slot = 1, Slots(bag) do
        if C_Container.GetContainerItemInfo(bag, slot) then n = n + 1 end
    end
    return n
end

---------------------------------------------------------------------------
-- The run: empty the old bag, swap, bring back from the bank, sort
---------------------------------------------------------------------------

local run
local driver = CreateFrame("Frame")

local function Stop(why)
    driver:SetScript("OnUpdate", nil)
    if why then
        ClearCursor()
        ns.Print("bag swap stopped: " .. why)
    end
    run = nil
end

-- one move from a queue: the item (found again by its GUID) into its free slot
local function MoveOne(queue)
    local m = queue[1]
    if not m then return true end
    local bag, slot, locked = Find(m.item.guid, m.item.itemID)
    if not bag then table.remove(queue, 1) return false end
    if locked then return false end
    if C_Container.GetContainerItemInfo(m.to.bag, m.to.slot) then table.remove(queue, 1) return false end
    C_Container.PickupContainerItem(bag, slot)
    C_Container.PickupContainerItem(m.to.bag, m.to.slot)
    if CursorHasItem() then ClearCursor() end
    table.remove(queue, 1)
    return false
end

local function Finish()
    local left = run.left or 0
    Stop()
    if left > 0 then
        ns.Print(left .. (left == 1 and " item stays" or " items stay") .. " in the bank: no room in your bags.")
    end
    if ns.StartSort then ns.StartSort("bags") end
end

-- (a queue done: true once the game has had a moment to settle)
local function Settled()
    run.doneAt = run.doneAt or run.time
    return run.time - run.doneAt >= SETTLE
end

local function Step()
    if InCombatLockdown() then return Stop("combat started") end
    if run.time > run.limit then return Stop("the game did not answer in time") end
    if run.phase == "empty" then
        if MoveOne(run.queue) and Settled() and Used(run.bag) == 0 then
            run.phase, run.limit, run.doneAt = run.target and "off" or "swap", run.time + TIMEOUT, nil
        end
    elseif run.phase == "off" then
        -- (owner, 0.1.336) the emptied bag into the slot it was dropped on
        if not run.put then
            if C_Container.GetContainerItemInfo(run.target.bag, run.target.slot) then
                return Stop("that slot is taken now")
            end
            if PickupBagFromSlot then PickupBagFromSlot(run.inv) end
            C_Container.PickupContainerItem(run.target.bag, run.target.slot)
            if CursorHasItem() then
                ClearCursor()
                return Stop("the game did not take the bag off")
            end
            run.put = true
        elseif not GetInventoryItemID("player", run.inv) then
            local banked = 0
            for _, m in ipairs(run.moved) do
                if m.to.bank then banked = banked + 1 end
            end
            ns.Print("bag taken off: " .. (run.oldName or "the bag") .. "."
                .. (banked > 0 and (" " .. banked .. (banked == 1 and " item went" or " items went") .. " to the bank.") or ""))
            Stop()
            if ns.StartSort then ns.StartSort("bags") end
        end
    elseif run.phase == "swap" then
        if not run.put then
            local bag, slot, locked = Find(run.newGUID, run.newID)
            if not bag then return Stop("the new bag is gone") end
            if locked then return end
            C_Container.PickupContainerItem(bag, slot)
            if PutItemInBag then PutItemInBag(run.inv) end
            if CursorHasItem() then
                ClearCursor()
                ns.Print("the game did not take that bag there: your items come back.")
                run.failed = true
            end
            run.put = true
        elseif run.failed or GetInventoryItemID("player", run.inv) == run.newID then
            -- what went to the bank comes back into the bags (the new one included)
            local items = {}
            for _, m in ipairs(run.moved) do
                if m.to.bank then table.insert(items, m.item) end
            end
            local moves, left = ns.PlanBagEmpty(items, FreeSlots(nil, false))
            run.queue, run.left, run.phase = moves, left, "back"
            run.limit = run.time + TIMEOUT + #moves * STEP
            if not run.failed then
                ns.Print("bag swapped: " .. (run.oldName or "the old bag") .. " for " .. (run.newName or "the new one") .. ".")
            end
        end
    elseif run.phase == "back" then
        if MoveOne(run.queue) and Settled() then Finish() end
    end
end

local function OnUpdate(_, elapsed)
    if not run then return end
    run.time = run.time + elapsed
    run.wait = (run.wait or 0) - elapsed
    if run.wait > 0 then return end
    run.wait = STEP
    Step()
end

-- start a swap: bag = the bag id whose slot takes the new bag (the cursor holds it)
local function Start(bag, inv, newBag, newSlot)
    local new = Item(newBag, newSlot)
    if not new then return false end
    local items = {}
    for slot = 1, Slots(bag) do
        local it = Item(bag, slot)
        if it then table.insert(items, it) end
    end
    local moves, left = ns.PlanBagEmpty(items, FreeSlots(bag, true))
    if left > 0 then
        ns.Print("bag swap: " .. left .. (left == 1 and " item does not" or " items do not")
            .. " fit anywhere else" .. ((ns.BankOpen and ns.BankOpen()) and "" or " (at the bank they would go there)")
            .. ". Make room first.")
        return true
    end
    ClearCursor()
    run = {
        bag = bag, inv = inv, phase = "empty", queue = {}, moved = moves, time = 0,
        limit = TIMEOUT + #moves * STEP, newGUID = new.guid, newID = new.itemID,
        oldName = C_Container.GetBagName and C_Container.GetBagName(bag),
        newName = C_Item.GetItemInfo(new.itemID),
    }
    for _, m in ipairs(moves) do table.insert(run.queue, m) end
    driver:SetScript("OnUpdate", OnUpdate)
    return true
end

-- a bag slot received what is on the cursor: true when Bag Buddy takes over (a bag dropped on a bag
-- that still holds items), false to let the game do it
function ns.SwapBagOnDrop(bag, inv)
    if not (ns.Full and ns.Full()) or run or not bag or bag == 0 then return false end
    if InCombatLockdown() or (ns.PackBusy and ns.PackBusy()) then return false end
    if not (C_Cursor and C_Cursor.GetCursorItem) then return false end
    local loc = C_Cursor.GetCursorItem()
    if not (loc and loc.IsBagAndSlot and loc:IsBagAndSlot()) then return false end
    local fromBag, fromSlot = loc:GetBagAndSlot()
    local info = C_Container.GetContainerItemInfo(fromBag, fromSlot)
    if not (info and info.itemID) then return false end
    local classID = select(6, C_Item.GetItemInfoInstant(info.itemID))
    if classID ~= (Enum.ItemClass and Enum.ItemClass.Container or 1) then return false end
    if not GetInventoryItemID("player", inv) or Used(bag) == 0 then return false end
    return Start(bag, inv, fromBag, fromSlot)
end

-- (owner, 0.1.336) an equipped bag dragged off its slot and dropped on an empty slot of your bags:
-- the game refuses a bag that holds items. Bag Buddy moves them into your other bags (the open bank
-- too), not into the slot it was dropped on, then puts the bag there and sorts. Called after the
-- game's own handler, with the bag still on the cursor
function ns.TakeOffBagOnDrop(toBag, toSlot, inv)
    if not (ns.Full and ns.Full()) or run or not toBag then return false end
    if InCombatLockdown() or (ns.PackBusy and ns.PackBusy()) then return false end
    if not inv then
        if not (CursorHasItem() and C_Cursor and C_Cursor.GetCursorItem) then return false end
        local loc = C_Cursor.GetCursorItem()
        if not (loc and loc.IsEquipmentSlot and loc:IsEquipmentSlot()) then return false end
        inv = loc:GetEquipmentSlot()
    end
    local bag
    for _, b in ipairs(ns.CarriedBags()) do
        if b ~= 0 and C_Container.ContainerIDToInventoryID and C_Container.ContainerIDToInventoryID(b) == inv then bag = b end
    end
    if not bag or bag == toBag or Used(bag) == 0 then return false end
    if C_Container.GetContainerItemInfo(toBag, toSlot) then return false end
    local items = {}
    for slot = 1, Slots(bag) do
        local it = Item(bag, slot)
        if it then table.insert(items, it) end
    end
    local free = {}
    for _, d in ipairs(FreeSlots(bag, true)) do
        if not (d.bag == toBag and d.slot == toSlot) then table.insert(free, d) end
    end
    local moves, left = ns.PlanBagEmpty(items, free)
    ClearCursor()
    if left > 0 then
        ns.Print("taking the bag off: " .. left .. (left == 1 and " item does not" or " items do not")
            .. " fit anywhere else" .. ((ns.BankOpen and ns.BankOpen()) and "" or " (at the bank they would go there)")
            .. ". Make room first.")
        return true
    end
    run = { bag = bag, inv = inv, target = { bag = toBag, slot = toSlot }, phase = "empty", queue = {},
        moved = moves, time = 0, limit = TIMEOUT + #moves * STEP,
        oldName = C_Container.GetBagName and C_Container.GetBagName(bag) }
    for _, m in ipairs(moves) do table.insert(run.queue, m) end
    driver:SetScript("OnUpdate", OnUpdate)
    return true
end

-- (owner, 0.1.337: the game says "Can't put non-empty bags in other bags" and takes the bag back
-- before our hooks run) the bag dragged last from one of our bag slots, and the item slot under the
-- mouse when that error comes
local dragged
function ns.BagDragged(inv)
    dragged = inv and { inv = inv, at = GetTime() } or nil
end

local function SlotUnderMouse()
    local focus
    if GetMouseFoci then
        local list = GetMouseFoci()
        focus = list and list[1]
    elseif GetMouseFocus then
        focus = GetMouseFocus()
    end
    for _ = 1, 3 do
        if not focus then return nil end
        if focus.GetBagID and focus.GetID and not focus.GetBankTabID then
            local ok, bag = pcall(focus.GetBagID, focus)
            if ok and bag then return bag, focus:GetID() end
        end
        focus = focus.GetParent and focus:GetParent()
    end
end

local function BagInBagError(message)
    if type(message) ~= "string" then return false end
    if _G.ERR_BAG_IN_BAG and message == _G.ERR_BAG_IN_BAG then return true end
    return message:lower():find("non%-empty bag") ~= nil
end

local errors = CreateFrame("Frame")
errors:RegisterEvent("UI_ERROR_MESSAGE")
errors:SetScript("OnEvent", function(_, _, _, message)
    if not BagInBagError(message) then return end
    local inv
    if CursorHasItem() and C_Cursor and C_Cursor.GetCursorItem then
        local loc = C_Cursor.GetCursorItem()
        if loc and loc.IsEquipmentSlot and loc:IsEquipmentSlot() then inv = loc:GetEquipmentSlot() end
    end
    if not inv and dragged and GetTime() - dragged.at < 10 then inv = dragged.inv end
    local bag, slot = SlotUnderMouse()
    if inv and bag and ns.TakeOffBagOnDrop(bag, slot, inv) then
        dragged = nil
        if UIErrorsFrame and UIErrorsFrame.Clear then UIErrorsFrame:Clear() end
    end
end)

function ns.BagSwapBusy() return run ~= nil end
