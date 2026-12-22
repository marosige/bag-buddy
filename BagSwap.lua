-- Moving a full equipped bag requires confirmed, instance-specific item moves.
local ADDON, ns = ...

local STEP, TIMEOUT = 0.1, 6
local REAGENT_BAG = (Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag) or 5

local function Band(a, b)
    if bit and bit.band then return bit.band(a, b) end
    local r, p = 0, 1
    while a > 0 and b > 0 do
        if a % 2 == 1 and b % 2 == 1 then r = r + p end
        a, b, p = math.floor(a / 2), math.floor(b / 2), p * 2
    end
    return r
end

function ns.SwapFits(item, dest)
    if dest.bank and item.bankAllowed == false then return false end
    if dest.reagent then return item.reagent == true end
    if (dest.family or 0) ~= 0 then return Band(item.family or 0, dest.family) ~= 0 end
    return true
end

-- Maximum matching, preferring carried slots without sacrificing a feasible special-bag placement.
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
    local assigned = {}
    local function Assign(index, bank, visited)
        for _, occupied in ipairs({ false, true }) do
            for k, o in ipairs(order) do
                if not visited[k] and (bank or not o.d.bank) and ns.SwapFits(items[index], o.d)
                    and (assigned[k] ~= nil) == occupied then
                    visited[k] = true
                    if not assigned[k] or Assign(assigned[k], bank, visited) then
                        assigned[k] = index
                        return true
                    end
                end
            end
        end
        return false
    end
    local left = 0
    for i in ipairs(items) do
        if not Assign(i, false, {}) and not Assign(i, true, {}) then left = left + 1 end
    end
    local destinations, moves = {}, {}
    for k, i in pairs(assigned) do destinations[i] = order[k].d end
    for i, item in ipairs(items) do
        if destinations[i] then table.insert(moves, { item = item, to = destinations[i] }) end
    end
    return moves, left
end

local function Cursor()
    if not (CursorHasItem and GetCursorInfo) then return nil end
    local ok, kind, id, link = pcall(GetCursorInfo)
    if not ok then return nil end
    if ns.CursorEmpty() then return false end
    if kind == nil then return nil end
    return { kind = kind, itemID = id, link = link }
end

local function CursorIs(item)
    local c = Cursor()
    return type(c) == "table" and c.kind == "item" and c.itemID == item.itemID and c.link == item.link
end

local function CursorLocation()
    if not (C_Cursor and C_Cursor.GetCursorItem) then return nil end
    local ok, loc = pcall(C_Cursor.GetCursorItem)
    if ok then return loc end
end

local function CursorBagSlot(bag, slot)
    local loc = CursorLocation()
    if not (loc and loc.IsBagAndSlot and loc.GetBagAndSlot) then return false end
    local ok, match = pcall(function()
        if not loc:IsBagAndSlot() then return false end
        local b, s = loc:GetBagAndSlot()
        return b == bag and s == slot
    end)
    return ok and match
end

local function CursorEquipment(inv)
    local loc = CursorLocation()
    if not (loc and loc.IsEquipmentSlot and loc.GetEquipmentSlot) then return false end
    local ok, match = pcall(function() return loc:IsEquipmentSlot() and loc:GetEquipmentSlot() == inv end)
    return ok and match
end

local function Equipped(inv)
    if not (GetInventoryItemID and GetInventoryItemLink and C_Item and C_Item.GetItemGUID
        and ItemLocation and ItemLocation.CreateFromEquipmentSlot) then return nil end
    local ok, id, link, guid = pcall(function()
        local itemID = GetInventoryItemID("player", inv)
        local itemLink = GetInventoryItemLink("player", inv)
        if not itemID then
            assert(not itemLink)
            return nil
        end
        local location = ItemLocation:CreateFromEquipmentSlot(inv)
        return itemID, itemLink, C_Item.GetItemGUID(location)
    end)
    if not ok then return nil end
    if not id then return false end
    if type(link) ~= "string" or link == "" or type(guid) ~= "string" or guid == "" then return nil end
    return { itemID = id, link = link, guid = guid, count = 1 }
end

local function SameEquipped(expected, inv)
    local actual = Equipped(inv)
    if actual == false then return expected == false end
    return type(actual) == "table" and type(expected) == "table" and actual.guid == expected.guid
        and actual.itemID == expected.itemID and actual.link == expected.link
end

local CONTAINER = (Enum and Enum.ItemClass and Enum.ItemClass.Container) or 1
local QUIVER = (Enum and Enum.ItemClass and Enum.ItemClass.Quiver) or 11

-- which special bags an item goes into, and whether the reagent bag takes it. A fact the game does not
-- give (an item it has not loaded) only keeps it out of those: an ordinary slot takes anything. A bag's own
-- family is what it holds, not where it goes
local function Kind(link)
    local family, reagent = C_Item.GetItemFamily(link), select(17, C_Item.GetItemInfo(link))
    local classID = C_Item.GetItemInfoInstant and select(6, C_Item.GetItemInfoInstant(link))
    if classID == CONTAINER or classID == QUIVER then family = 0 end
    return tonumber(family) or 0, reagent == true
end

local function Item(bag, slot)
    local info = C_Container.GetContainerItemInfo(bag, slot)
    if not info then return false end
    local identity = ns.SlotIdentity(bag, slot)
    if not identity or not C_Item.GetItemFamily or not C_Item.GetItemInfo then return nil end
    local ok, family, reagent = pcall(Kind, identity.link)
    if not ok then return nil end
    identity.bag, identity.slot, identity.family, identity.reagent = bag, slot, family, reagent
    return identity
end

local function Slots(bag)
    local n = C_Container.GetContainerNumSlots(bag)
    if type(n) == "number" and n >= 0 then return n end
end

local function CharacterBank()
    if not (ns.BankOpen and ns.BankOpen() and ns.ActiveBankType and Enum and Enum.BankType
        and ns.ActiveBankType() == Enum.BankType.Character and ns.BankBags
        and ns.CanViewBank(Enum.BankType.Character) and ns.CanUseBank(Enum.BankType.Character)) then return {} end
    local bags, complete = ns.BankBags(Enum.BankType.Character)
    return complete and bags or {}
end

local function SourceBank(bag)
    for _, carried in ipairs(ns.CarriedBags()) do
        if carried == bag then return false end
    end
    if not (ns.BankOpen() and ns.ActiveBankType and ns.BankBags) then return nil end
    local bank = ns.ActiveBankType()
    local bags, complete = ns.BankBags(bank)
    if not (complete and ns.CanViewBank(bank) and ns.CanUseBank(bank)) then return nil end
    for _, id in ipairs(bags) do
        if id == bag then return bank end
    end
end

local function FreeSlots(skip, withBank, reserved)
    local free = {}
    local function Add(bag, bank)
        local count = Slots(bag)
        if count == 0 then return true end   -- (a bag slot with no bag in it: the game gives it no family)
        local _, family = C_Container.GetContainerNumFreeSlots(bag)
        if not count or type(family) ~= "number" then return false end
        for slot = 1, count do
            if not (reserved and reserved.bag == bag and reserved.slot == slot)
                and not C_Container.GetContainerItemInfo(bag, slot) then
                table.insert(free, { bag = bag, slot = slot, family = family,
                    reagent = bag == REAGENT_BAG, bank = bank })
            end
        end
        return true
    end
    for _, bag in ipairs(ns.CarriedBags()) do
        if bag ~= skip and not Add(bag, false) then return nil end
    end
    if withBank then
        for _, bag in ipairs(CharacterBank()) do if not Add(bag, true) then return nil end end
    end
    return free
end

local run
local driver = CreateFrame("Frame")

local function BankStillValid(active)
    return not active.bank or (ns.BankOpen() and ns.ActiveBankType() == active.bank
        and ns.CanViewBank(active.bank) and ns.CanUseBank(active.bank)
        and ns.BankDecisionSignature() == active.bankSignature)
end

local function Stop(why)
    local old = run
    run = nil
    local stopped, err = pcall(driver.SetScript, driver, "OnUpdate", nil)
    if old then ns.ReleaseInventoryAction(old.actionToken) end
    if not stopped then
        ns.Print("the bag swap update could not be stopped; check your inventory.")
        if geterrorhandler then pcall(geterrorhandler(), err) end
    end
    if why then ns.Print("bag swap stopped: " .. why .. ". Check your bags and cursor.") end
    if old then
        for _, m in ipairs(old.banked) do
            local replacementPending = old.put and old.phase == "swap" and old.newAtBank
                and old.new and m.item.guid == old.new.guid
            if not m.returned and not replacementPending then
                if ns.BankOpen() and ns.SameSlot(m.item, m.to.bag, m.to.slot) then
                    ns.Print("still in the bank: " .. m.item.link .. " x" .. m.item.count
                        .. " (tab " .. m.to.bag .. ", slot " .. m.to.slot .. ").")
                else
                    ns.Print("check the bank for " .. m.item.link .. " x" .. m.item.count
                        .. " (last seen at tab " .. m.to.bag .. ", slot " .. m.to.slot .. ").")
                end
            end
            if why and old.put and old.phase == "swap" and old.newAtBank then
                ns.Print("the bag change was not confirmed; check the equipped bag and " .. old.old.link
                    .. " at bank tab " .. old.new.bag .. ", slot " .. old.new.slot .. ".")
            end
        end
        if why and old.pending and old.pending.to.bank then
            ns.Print("the last move to the bank was not confirmed; check " .. old.pending.item.link .. ".")
        end
    end
end

local function BeginBack()
    if run.new and run.bank and SourceBank(run.new.bag) == run.bank then
        local oldBag = Item(run.new.bag, run.new.slot)
        if not oldBag or oldBag.guid ~= run.old.guid then return Stop("the replaced bag could not be verified") end
        local recorded
        for _, m in ipairs(run.banked) do
            if m.item.guid == run.new.guid then
                m.item, recorded = oldBag, true
                break
            end
        end
        if not recorded then
            table.insert(run.banked, {item=oldBag, to={bag=oldBag.bag, slot=oldBag.slot, bank=true}})
        end
    end
    local items = {}
    for _, m in ipairs(run.banked) do
        if not ns.SameSlot(m.item, m.to.bag, m.to.slot) then return Stop("a banked item changed") end
        table.insert(items, m.item)
    end
    local free = FreeSlots(nil, false)
    if not free then return Stop("bag space could not be read") end
    local moves, left = ns.PlanBagEmpty(items, free)
    run.phase, run.queue, run.next, run.left = "back", moves, 1, left
    run.since = run.clock
end

local function Complete()
    local left = run.left
    local takingOff = run.target ~= nil
    Stop()
    ns.Print(takingOff and "bag taken off." or "bag swapped.")
    if left > 0 then ns.Print(left .. " item stack(s) remain in the bank.") end
    if ns.StartSort then ns.StartSort("bags") end
end

local function MoveOne()
    local active = run
    local m = run.queue[run.next]
    if not m then return true end
    if run.pending then
        local source = ns.SameSlot(false, m.item.bag, m.item.slot)
        local target = ns.SameSlot(m.item, m.to.bag, m.to.slot)
        if source and target then
            m.item.bag, m.item.slot = m.to.bag, m.to.slot
            if run.new and run.new.guid == m.item.guid then
                run.new.bag, run.new.slot = m.to.bag, m.to.slot
                run.newAtBank = m.to.bank and run.bank or nil
            end
            if run.phase == "empty" and m.to.bank then table.insert(run.banked, m) end
            if run.phase == "back" then
                for _, banked in ipairs(run.banked) do if banked.item.guid == m.item.guid then banked.returned = true end end
            end
            run.pending, run.next, run.since = nil, run.next + 1, run.clock
        elseif run.clock - run.since >= TIMEOUT then
            Stop("the item move was not confirmed")
        elseif not ns.SameSlot(m.item, m.item.bag, m.item.slot) and not source then
            Stop("the source item changed")
        elseif not ns.SameSlot(false, m.to.bag, m.to.slot) and not target then
            Stop("the destination changed")
        end
        return false
    end
    local info = C_Container.GetContainerItemInfo(m.item.bag, m.item.slot)
    if info and info.isLocked then
        if run.clock - run.since >= TIMEOUT then Stop("an item stayed locked") end
        return false
    end
    local unchanged = ns.SameSlot(m.item, m.item.bag, m.item.slot) and ns.SameSlot(false, m.to.bag, m.to.slot)
    if run ~= active then return false end
    if not unchanged then
        Stop("an item or destination changed")
        return false
    end
    if m.to.bank then
        local ok, allowed = pcall(function()
            return C_Bank.IsItemAllowedInBankType(run.bank, ItemLocation:CreateFromBagAndSlot(m.item.bag, m.item.slot))
        end)
        if run ~= active then return false end
        if not ok or allowed ~= true then Stop("the bank cannot accept an item"); return false end
    end
    C_Container.PickupContainerItem(m.item.bag, m.item.slot)
    if run ~= active then return false end
    local picked = ns.CursorFromSlot(m.item, m.item.bag, m.item.slot)
        and ns.SameSlot(false, m.to.bag, m.to.slot)
    if run ~= active then return false end
    if not picked then
        Stop("the pickup or destination could not be verified"); return false
    end
    local bankValid = BankStillValid(active)
    if run ~= active then return false end
    if not bankValid then Stop("the bank closed or changed"); return false end
    if run ~= active then return false end
    C_Container.PickupContainerItem(m.to.bag, m.to.slot)
    if run ~= active then return false end
    if Cursor() ~= false then Stop("the game did not place the item"); return false end
    run.pending, run.since = m, run.clock
    return false
end

local function Step()
    local active = run
    if InCombatLockdown() then return Stop("combat started") end
    if Cursor() ~= false then return Stop("the cursor is occupied or unavailable") end
    if not UnitGUID or UnitGUID("player") ~= run.player or ns.CharKey() ~= run.character then
        return Stop("the character changed")
    end
    local bankValid = BankStillValid(active)
    if run ~= active then return end
    if not bankValid then return Stop("the bank closed or changed") end
    if run.phase == "empty" or run.phase == "back" then
        if run.phase == "empty" and not SameEquipped(run.old, run.inv) then return Stop("the equipped bag changed") end
        if not MoveOne() or not run then return end
        if run.phase == "back" then return Complete() end
        for slot = 1, Slots(run.bag) do
            if C_Container.GetContainerItemInfo(run.bag, slot) then return Stop("the old bag is not empty") end
        end
        run.phase, run.since = run.target and "off" or "swap", run.clock
    elseif run.phase == "swap" or run.phase == "off" then
        if run.put then
            local installed = run.phase == "swap" and SameEquipped(run.new, run.inv)
                or run.phase == "off" and SameEquipped(false, run.inv)
            local target = run.phase == "swap" and run.new or run.target
            if installed and ns.SameSlot(run.old, target.bag, target.slot) then return BeginBack() end
            if run.clock - run.since >= TIMEOUT then return Stop("the bag change was not confirmed") end
            return
        end
        if not SameEquipped(run.old, run.inv) then return Stop("the equipped bag changed") end
        if run.phase == "swap" then
            if not ns.SameSlot(run.new, run.new.bag, run.new.slot) then return Stop("the new bag changed") end
            local info = C_Container.GetContainerItemInfo(run.new.bag, run.new.slot)
            if info.isLocked then
                if run.clock - run.since >= TIMEOUT then return Stop("the new bag stayed locked") end
                return
            end
            C_Container.PickupContainerItem(run.new.bag, run.new.slot)
            if run ~= active then return end
            local picked = ns.CursorFromSlot(active.new, active.new.bag, active.new.slot)
            if run ~= active then return end
            if not picked then
                return Stop("the new bag could not be verified on the cursor")
            end
            local bankValid = BankStillValid(active)
            if run ~= active then return end
            if not bankValid then return Stop("the bank closed or changed") end
            if run ~= active then return end
            run.put = true
            PutItemInBag(run.inv)
        else
            if not ns.SameSlot(false, run.target.bag, run.target.slot) then return Stop("the destination changed") end
            PickupBagFromSlot(run.inv)
            if run ~= active then return end
            local picked = CursorIs(active.old) and CursorEquipment(active.inv)
                and ns.SameSlot(false, active.target.bag, active.target.slot)
            if run ~= active then return end
            if not picked then
                return Stop("the old bag or destination could not be verified")
            end
            if run ~= active then return end
            C_Container.PickupContainerItem(run.target.bag, run.target.slot)
        end
        if run ~= active then return end
        if Cursor() ~= false then return Stop("the game did not place the bag") end
        run.put, run.since = true, run.clock
    end
end

local function OnUpdate(_, elapsed)
    if not run then return end
    run.clock, run.wait = run.clock + elapsed, run.wait - elapsed
    if run.wait > 0 then return end
    run.wait = STEP
    local active = run
    local ok, err = pcall(Step)
    if not ok then
        if run == active then Stop("an item operation failed") end
        if geterrorhandler then geterrorhandler()(err) end
    end
end

-- where the items of a bag would go if it were emptied (the other bags, bags for their kind, then the
-- open character bank), from the slots as they are; `target` is a slot kept free for the old bag.
-- Returns { items, free, moves, left } or nil and why. Read only
local function EmptyPlan(bag, target)
    local size = Slots(bag)
    if not size then return nil, "the bag could not be read" end
    local items = {}
    for slot = 1, size do
        local item = Item(bag, slot)
        if item == nil then return nil, "an item could not be verified" end
        if item then table.insert(items, item) end
    end
    local free = FreeSlots(bag, true, target)
    if not free then return nil, "available space could not be verified" end
    local bankSpace = false
    for _, slot in ipairs(free) do if slot.bank then bankSpace = true; break end end
    if bankSpace then
        for _, item in ipairs(items) do
            local ok, allowed = pcall(function()
                return C_Bank.IsItemAllowedInBankType(Enum.BankType.Character,
                    ItemLocation:CreateFromBagAndSlot(item.bag, item.slot))
            end)
            item.bankAllowed = ok and allowed == true
        end
    end
    local moves, left = ns.PlanBagEmpty(items, free)
    return { items = items, free = free, moves = moves, left = left }
end

-- back: the game has taken the dragged bag back from the cursor already (ns.BagLifted)
local function Start(bag, inv, new, target, back)
    if InCombatLockdown() or ns.InventoryBusy() then return true end
    if not (UnitGUID and ns.CharKey and ClearCursor and (target and PickupBagFromSlot or not target and PutItemInBag)) then
        ns.Print("bag swap is unavailable: identity verification is missing.")
        return true
    end
    local player, old, size = UnitGUID("player"), Equipped(inv), Slots(bag)
    if type(player) ~= "string" or player == "" or type(old) ~= "table" or not size then
        ns.Print("bag swap is unavailable: the equipped bag could not be verified.")
        return true
    end
    local sourceBank = new and SourceBank(new.bag)
    if new and sourceBank == nil then
        ns.Print("bag swap: the dragged bag's inventory is unavailable.")
        return true
    end
    if target then
        local carried = SourceBank(target.bag) == false
        local count = Slots(target.bag)
        local _, family = C_Container.GetContainerNumFreeSlots(target.bag)
        local ok, itemFamily, reagent = pcall(Kind, old.link)
        if not carried or not count or target.slot < 1 or target.slot > count or type(family) ~= "number"
            or not ok or not ns.SwapFits({family=itemFamily, reagent=reagent},
                {family=family, reagent=target.bag == REAGENT_BAG}) then
            ns.Print("bag swap: the destination cannot hold the old bag.")
            return true
        end
    end
    local plan, why = EmptyPlan(bag, target)
    if not plan then ns.Print("bag swap: " .. why .. "."); return true end
    local moves, left = plan.moves, plan.left
    if left > 0 then ns.Print("bag swap: " .. left .. " item stack(s) do not fit elsewhere."); return true end
    local bank = sourceBank or nil
    for _, move in ipairs(moves) do if move.to.bank then bank = Enum.BankType.Character end end
    local bankSignature = bank and ns.BankDecisionSignature()
    if bank and not bankSignature then
        ns.Print("bag swap: the bank tabs could not be verified.")
        return true
    end
    local token = ns.AcquireInventoryAction("swapping a bag")
    if not token then return true end
    local ok, err = pcall(function()
        local dragged = back and Cursor() == false
            or new and CursorIs(new) and CursorBagSlot(new.bag, new.slot)
            or target and not back and CursorIs(old) and CursorEquipment(inv)
        if not ns.OwnsInventoryAction(token) then return end
        if not dragged then
            ns.ReleaseInventoryAction(token)
            ns.Print("bag swap: the dragged bag changed; check your cursor.")
            return
        end
        if not back then ClearCursor() end
        if not ns.OwnsInventoryAction(token) then return end
        if Cursor() ~= false or not SameEquipped(old, inv) or (new and not ns.SameSlot(new, new.bag, new.slot)) then
            ns.ReleaseInventoryAction(token)
            ns.Print("bag swap: the dragged bag could not be restored; check your cursor.")
            return
        end
        local state = { bag=bag, inv=inv, old=old, new=new, target=target, player=player, character=ns.CharKey(),
            newAtBank=sourceBank or nil,
            phase="empty", queue=moves, next=1, banked={}, bank=bank, bankSignature=bankSignature,
            actionToken=token, clock=0, wait=0, since=0 }
        if not ns.OwnsInventoryAction(token) then return end
        run = state
        driver:SetScript("OnUpdate", OnUpdate)
    end)
    if not ok then
        if run and run.actionToken == token then Stop("the bag swap could not start")
        else ns.ReleaseInventoryAction(token); ns.Print("bag swap could not start; check your cursor.") end
        if geterrorhandler then geterrorhandler()(err) end
    end
    return true
end

function ns.SwapBagOnDrop(bag, inv)
    if not (ns.Full and ns.Full()) or not bag or bag == 0 then return false end
    if not GetInventoryItemID("player", inv) or not Slots(bag) or Slots(bag) == 0 then return false end
    local occupied = false
    for slot = 1, Slots(bag) do if C_Container.GetContainerItemInfo(bag, slot) then occupied = true break end end
    if not occupied then return false end
    local loc = CursorLocation()
    if not (loc and loc.IsBagAndSlot and loc.GetBagAndSlot) then
        ns.Print("bag swap: the dragged bag's location is unavailable.")
        return true
    end
    -- (one of your bags dragged onto another's slot, or put back on its own: the game's business)
    if loc.IsEquipmentSlot and loc:IsEquipmentSlot() then return false end
    local ok, fromBag, fromSlot = pcall(function()
        if not loc:IsBagAndSlot() then return nil end
        return loc:GetBagAndSlot()
    end)
    if not ok or not fromBag or not fromSlot then
        ns.Print("bag swap: the dragged bag's location could not be verified.")
        return true
    end
    local info = C_Container.GetContainerItemInfo(fromBag, fromSlot)
    if not (info and info.itemID and C_Item and C_Item.GetItemInfoInstant) then
        ns.Print("bag swap: the dragged item's data is unavailable.")
        return true
    end
    local classID = select(6, C_Item.GetItemInfoInstant(info.hyperlink or info.itemID))
    if not classID then
        ns.Print("bag swap: the dragged item's type is unavailable.")
        return true
    end
    if classID ~= CONTAINER and classID ~= QUIVER then return false end
    local item = Item(fromBag, fromSlot)
    if not item then
        ns.Print("bag swap: the dragged bag's identity or data is unavailable.")
        return true
    end
    if not CursorIs(item) or not CursorBagSlot(fromBag, fromSlot) then
        ns.Print("bag swap: the dragged bag could not be verified.")
        return true
    end
    return Start(bag, inv, item)
end

-- Where a bag that comes off goes: the empty slot it was dropped on. Your bags are one window, so that
-- slot may lie in the very bag that comes off: then the first free slot of another ordinary bag
local function Landing(bag, toBag, toSlot)
    if C_Container.GetContainerItemInfo(toBag, toSlot) then return nil end
    if toBag ~= bag then return { bag = toBag, slot = toSlot } end
    for _, d in ipairs(FreeSlots(bag, false) or {}) do
        if d.family == 0 and not d.reagent then return { bag = d.bag, slot = d.slot } end
    end
    ns.Print("bag swap: your other bags have no free slot for the bag.")
    return nil
end

-- An equipped bag that holds items dropped on an empty slot of your bags: its items go into your other
-- bags (the open bank too), the bag into that slot, then the bags are sorted. back: the bag as it was
-- lifted (ns.BagLifted) when the game has taken it back from the cursor; else it is still there
function ns.TakeOffBagOnDrop(toBag, toSlot, back)
    if not (ns.Full and ns.Full()) or not toBag or not toSlot then return false end
    local inv = back and back.inv
    if not inv then
        local loc = CursorLocation()
        if not (loc and loc.IsEquipmentSlot and loc:IsEquipmentSlot()) then return false end
        inv = loc:GetEquipmentSlot()
    end
    local bag
    for _, b in ipairs(ns.CarriedBags()) do
        if b ~= 0 and C_Container.ContainerIDToInventoryID
            and C_Container.ContainerIDToInventoryID(b) == inv then bag = b end
    end
    if not bag or not Slots(bag) or Slots(bag) == 0 then return false end
    local old = Equipped(inv)
    if type(old) ~= "table" then return false end
    if back then
        if Cursor() ~= false or not SameEquipped(back.old, inv) then return false end
    elseif not CursorIs(old) or not CursorEquipment(inv) then
        return false
    end
    local target = Landing(bag, toBag, toSlot)
    if not target then return false end
    return Start(bag, inv, nil, target, back ~= nil)
end

-- (owner, 0.1.337; lost in 0.1.360, back 2026-12-22) The game says "Can't put non-empty bags in other bags"
-- and takes the bag back from the cursor before the item button's hooks run, so the drop is seen through
-- that message: the bag lifted last from one of our bag slots (UI.BagSlot), if it is the very same one and
-- in its place again, and the empty item slot under the mouse
local lifted
function ns.BagLifted(inv)
    local old = Equipped(inv)
    lifted = type(old) == "table" and { inv = inv, old = old, at = GetTime() } or nil
end

local function SlotUnderMouse()
    local focus = GetMouseFoci and GetMouseFoci()
    focus = focus and focus[1]
    for _ = 1, 3 do
        if not focus or (focus.IsForbidden and focus:IsForbidden()) then return nil end
        if focus.GetBagID and focus.GetID and not focus.GetBankTabID then
            local ok, bag = pcall(focus.GetBagID, focus)
            if ok and bag then return bag, focus:GetID() end
        end
        focus = focus.GetParent and focus:GetParent()
    end
end

local function FullBagRefused(message)
    if type(message) ~= "string" then return false end
    if message == _G.ERR_BAG_IN_BAG or message == _G.ERR_DESTROY_NONEMPTY_BAG then return true end
    return message:lower():find("empty bag", 1, true) ~= nil
end

local refused = CreateFrame("Frame")
refused:RegisterEvent("UI_ERROR_MESSAGE")
refused:SetScript("OnEvent", function(_, _, _, message)
    if not lifted or run or not FullBagRefused(message) then return end
    local bag, slot = SlotUnderMouse()
    if not bag or GetTime() - lifted.at > 60 then return end
    local back = lifted
    local function Try()
        if lifted ~= back or run or not ns.TakeOffBagOnDrop(bag, slot, back) then return end
        lifted = nil
        -- (the game's red line is not true any more)
        if run and UIErrorsFrame and UIErrorsFrame.Clear then UIErrorsFrame:Clear() end
    end
    -- (still at the mouse while the game says so: once more when it has let go)
    if Cursor() == false then Try() else C_Timer.After(0, Try) end
end)

driver:RegisterEvent("BANKFRAME_CLOSED")
driver:RegisterEvent("PLAYER_REGEN_DISABLED")
driver:SetScript("OnEvent", function(_, event)
    if not run then return end
    if event == "PLAYER_REGEN_DISABLED" then Stop("combat started")
    elseif event == "BANKFRAME_CLOSED" and run.bank then Stop("the bank closed") end
end)

function ns.BagSwapBusy() return run ~= nil end

-- (the debug export) for each of your bags that holds items: could it be emptied for a swap now, and
-- where each stack would go. Read only; the bank counts while its character tabs are open
function ns.BagSwapPlans()
    local plans = {}
    for _, bag in ipairs(ns.CarriedBags()) do
        local size = bag ~= 0 and Slots(bag)
        if size and size > 0 then
            local held = 0
            for slot = 1, size do
                if C_Container.GetContainerItemInfo(bag, slot) then held = held + 1 end
            end
            if held > 0 then
                local plan, why = EmptyPlan(bag, nil)
                local row = { bag = bag, size = size, held = held }
                if plan then
                    local spare = { bags = 0, special = 0, reagent = 0, bank = 0 }
                    for _, d in ipairs(plan.free) do
                        local kind = (d.bank and "bank") or (d.reagent and "reagent") or ((d.family or 0) ~= 0 and "special") or "bags"
                        spare[kind] = spare[kind] + 1
                    end
                    row.spare, row.left, row.moves = spare, plan.left, {}
                    for _, m in ipairs(plan.moves) do
                        table.insert(row.moves, { slot = m.item.slot, itemID = m.item.itemID, count = m.item.count,
                            family = m.item.family, reagent = m.item.reagent, bankAllowed = m.item.bankAllowed,
                            toBag = m.to.bag, toSlot = m.to.slot, toBank = m.to.bank and true or false })
                    end
                else
                    row.unverified = why
                end
                table.insert(plans, row)
            end
        end
    end
    return plans
end
