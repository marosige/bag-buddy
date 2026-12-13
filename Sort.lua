--[[
Bag Buddy - sort that respects locked slots.
No locked slots: the game's own sort runs, untouched. With locked slots Blizzard's sort cannot
help (it has no way to skip a slot), so Bag Buddy sorts the carried bags itself: locked slots
(and bags the game's "Ignore this bag > Cleanup" skips) are left alone, the rest is merged and ordered,
and a bag you assigned an item type to (bag menu > "Assign to": Equipment, Consumables, Profession
Goods, Junk, Quest Items, Reagents) gets those items first, like the game's own sort does.
The reagent bag takes crafting reagents, and only those; when reagents lie outside it while it has
room, ours runs even without locked slots.

How: every pass reads the real bags, plans a set of moves that touch different slots, does them
(pick up A, put down on B, put back what came along), waits for the server (BAG_UPDATE_DELAYED
and no locked slot), and starts again until nothing is left to do. Re-reading every pass makes it
self-correcting: a move the server refused is simply planned again.
]]

local ADDON, ns = ...

local THROTTLE = 0.05      -- seconds between steps
local PASS_TIMEOUT = 3     -- seconds to wait for the server after a pass
local MAX_PASSES = 300

-- order of the item classes (itemClassID); anything else after these
local CLASS_ORDER = { [2] = 1, [4] = 2, [1] = 3, [0] = 4, [9] = 5, [3] = 6, [7] = 7, [5] = 8, [12] = 9, [15] = 10 }

---------------------------------------------------------------------------
-- Planning (pure functions: cur[i] = false (empty) or an entry table)
---------------------------------------------------------------------------

local function Sig(e)
    return e and (e.itemID .. ":" .. e.count) or ""
end

-- junk last; then class, subclass, quality (best first), name, id, bigger stacks first
local function Less(x, y)
    local xj, yj = x.quality == 0 and 1 or 0, y.quality == 0 and 1 or 0
    if xj ~= yj then return xj < yj end
    if x.classRank ~= y.classRank then return x.classRank < y.classRank end
    if x.subClassID ~= y.subClassID then return x.subClassID < y.subClassID end
    if x.quality ~= y.quality then return x.quality > y.quality end
    if x.name ~= y.name then return x.name < y.name end
    if x.itemID ~= y.itemID then return x.itemID < y.itemID end
    return x.count > y.count
end

-- may this entry lie in position p? (the reagent bag takes crafting reagents only)
local function Fits(e, p)
    return not e or not p.reagentOnly or e.isReagent
end

-- Returns a list of moves { a = from index, b = to index, merge = bool }, all on different slots.
-- pos[i] describes the bag of position i (see below).
-- Merges (partial stacks of one item) come first; when there are none, the ordering moves.
function ns.PlanSort(cur, n, pos)
    -- 1) merge partial stacks: smallest onto biggest
    local partial = {}
    for i = 1, n do
        local e = cur[i]
        if e and e.maxStack > 1 and e.count < e.maxStack then
            partial[e.itemID] = partial[e.itemID] or {}
            table.insert(partial[e.itemID], i)
        end
    end
    local ops = {}
    for _, list in pairs(partial) do
        if #list >= 2 then
            table.sort(list, function(p, q)
                if cur[p].count ~= cur[q].count then return cur[p].count < cur[q].count end
                return p < q
            end)
            local lo, hi = 1, #list
            while lo < hi do
                table.insert(ops, { a = list[lo], b = list[hi], merge = true })
                lo, hi = lo + 1, hi - 1
            end
        end
    end
    if #ops > 0 then return ops end

    -- 2) order: target[i] is the entry that belongs in position i.
    -- pos[i] = { bag = bagID, cats = set of item categories the bag is assigned to, or nil,
    --            reagentOnly = true in the reagent bag }
    local items = {}
    for i = 1, n do
        if cur[i] then table.insert(items, cur[i]) end
    end
    table.sort(items, Less)

    local bags, order = {}, {}
    for i = 1, n do
        local b = pos[i].bag
        if not bags[b] then
            bags[b] = { idx = {}, cats = pos[i].cats, reagentOnly = pos[i].reagentOnly }
            table.insert(order, b)
        end
        table.insert(bags[b].idx, i)
    end

    local function Matches(e, cats)
        for c in pairs(e.cats) do
            if cats[c] then return true end
        end
        return false
    end

    local target = {}
    for i = 1, n do target[i] = false end
    local taken = {}
    -- the reagent bag is filled first
    for _, b in ipairs(order) do
        local bg = bags[b]
        if bg.reagentOnly then
            local filled = 0
            for k, e in ipairs(items) do
                if filled >= #bg.idx then break end
                if not taken[k] and e.isReagent then
                    filled = filled + 1
                    taken[k] = true
                    target[bg.idx[filled]] = e
                end
            end
        end
    end
    -- assigned bags take their kind of item first (best first, in bag order)
    for _, b in ipairs(order) do
        local bg = bags[b]
        if bg.cats and not bg.reagentOnly then
            local filled = 0
            for k, e in ipairs(items) do
                if filled >= #bg.idx then break end
                if not taken[k] and Matches(e, bg.cats) then
                    filled = filled + 1
                    taken[k] = true
                    target[bg.idx[filled]] = e
                end
            end
        end
    end
    -- the rest: ordinary bags first, then what is left of the assigned bags
    local rest = {}
    for k, e in ipairs(items) do
        if not taken[k] then table.insert(rest, e) end
    end
    local ri = 1
    for pass = 1, 2 do
        for _, b in ipairs(order) do
            local bg = bags[b]
            if not bg.reagentOnly and (pass == 1) == (bg.cats == nil) then
                for _, i in ipairs(bg.idx) do
                    if not target[i] and rest[ri] then
                        target[i] = rest[ri]
                        ri = ri + 1
                    end
                end
            end
        end
    end

    local used = {}
    for i = 1, n do
        local want = target[i]
        if want and not used[i] and Sig(cur[i]) ~= Sig(want) then
            local ws = Sig(want)
            for j = 1, n do
                -- take it from a slot where it does not belong yet
                -- (what lies in i goes back to j: it has to be allowed there)
                if j ~= i and not used[j] and cur[j] and Sig(cur[j]) == ws and Sig(cur[j]) ~= Sig(target[j])
                    and Fits(cur[i], pos[j]) then
                    table.insert(ops, { a = j, b = i })
                    used[i], used[j] = true, true
                    break
                end
            end
        end
    end
    return ops
end

---------------------------------------------------------------------------
-- Reading the bags
---------------------------------------------------------------------------

local metaCache = {}

local function Meta(itemID, link)
    local m = metaCache[itemID]
    if m then return m end
    local classID, subClassID = 99, 0
    if C_Item and C_Item.GetItemInfoInstant then
        local _, _, _, _, _, c, sc = C_Item.GetItemInfoInstant(itemID)
        classID, subClassID = c or 99, sc or 0
    end
    local name, maxStack, isReagent
    local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if getInfo then
        local n, _, _, _, _, _, _, stack, _, _, _, _, _, _, _, _, reagent = getInfo(link or itemID)
        name, maxStack, isReagent = n, stack, reagent
    end
    m = {
        classID = classID,
        classRank = CLASS_ORDER[classID] or 50,
        subClassID = subClassID,
        name = name or "",
        maxStack = maxStack or 1,
        isReagent = isReagent and true or false,
    }
    if name then metaCache[itemID] = m end   -- not cached by the game yet: ask again next pass
    return m
end

-- which "Assign to" filters of a bag an item fits (an item can fit several)
local function Categories(m, quality, bag, slot)
    local c = {}
    if quality == 0 then c.junk = true end
    local isQuest = m.classID == 12
    if not isQuest and C_Container.GetContainerItemQuestInfo then
        local q = C_Container.GetContainerItemQuestInfo(bag, slot)
        isQuest = q and q.isQuestItem or false
    end
    if isQuest then c.quest = true end
    if m.classID == 2 or m.classID == 4 then c.equip = true end
    if m.classID == 0 then c.consumable = true end
    if m.classID == 7 then c.profession = true end
    if m.classID == 5 then c.reagent = true end
    return c
end

-- the bag's own "Assign to" filters as a set of categories, or nil
local function BagCategories(bag)
    if not (C_Container.GetBagSlotFlag and Enum.BagSlotFlags) then return nil end
    local flags = Enum.BagSlotFlags
    local map = {
        { flags.ClassEquipment, "equip" }, { flags.ClassConsumables, "consumable" },
        { flags.ClassProfessionGoods, "profession" }, { flags.ClassJunk, "junk" },
        { flags.ClassQuestItems, "quest" }, { flags.ClassReagents, "reagent" },
    }
    local cats
    for _, pair in ipairs(map) do
        if pair[1] and C_Container.GetBagSlotFlag(bag, pair[1]) then
            cats = cats or {}
            cats[pair[2]] = true
        end
    end
    return cats
end

local function ReadSlot(bag, slot)
    local info = C_Container.GetContainerItemInfo(bag, slot)
    if not info or not info.itemID then return false end
    local m = Meta(info.itemID, info.hyperlink)
    return {
        cats = Categories(m, info.quality or 1, bag, slot),
        itemID = info.itemID,
        count = info.stackCount or 1,
        quality = info.quality or 1,
        classRank = m.classRank,
        subClassID = m.subClassID,
        name = m.name,
        maxStack = m.maxStack,
        isReagent = m.isReagent,
    }
end

local function AutoSortDisabled(bag)
    if bag == 0 then
        return C_Container.GetBackpackAutosortDisabled and C_Container.GetBackpackAutosortDisabled()
    end
    return C_Container.GetBagSlotFlag and Enum.BagSlotFlags and Enum.BagSlotFlags.DisableAutoSort
        and C_Container.GetBagSlotFlag(bag, Enum.BagSlotFlags.DisableAutoSort)
end

local REAGENT_BAG = (Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag) or 5

-- The carried bags, grouped by bag family (a quiver / herb bag sorts among its own kind);
-- locked slots are left out of the lists, so nothing is ever moved into or out of them.
local function ScopeBags(scope, bankType)
    if scope == "bank" then return ns.BankBags(bankType) end
    local list = {}
    for bag = 0, (NUM_BAG_SLOTS or 4) do table.insert(list, bag) end
    if (C_Container.GetContainerNumSlots(REAGENT_BAG) or 0) > 0 then table.insert(list, REAGENT_BAG) end
    return list
end

local function BuildGroups(scope, bankType)
    local groups, byFamily = {}, {}
    for _, bag in ipairs(ScopeBags(scope, bankType)) do
        local size = C_Container.GetContainerNumSlots(bag)
        if size and size > 0 and not AutoSortDisabled(bag) then
            local _, family = C_Container.GetContainerNumFreeSlots(bag)
            -- the reagent bag sorts together with the ordinary ones: reagents move between them
            local reagentOnly = scope ~= "bank" and bag == REAGENT_BAG
            family = reagentOnly and 0 or family or 0
            local g = byFamily[family]
            if not g then
                g = { slots = {}, pos = {} }
                byFamily[family] = g
                table.insert(groups, g)
            end
            local cats = BagCategories(bag)
            for slot = 1, size do
                if not ns.IsLocked(bag, slot) then
                    table.insert(g.slots, { bag = bag, slot = slot })
                    table.insert(g.pos, { bag = bag, cats = cats, reagentOnly = reagentOnly })
                end
            end
        end
    end
    return groups
end

local function AnyLocked(groups)
    for _, g in ipairs(groups) do
        for _, s in ipairs(g.slots) do
            local info = C_Container.GetContainerItemInfo(s.bag, s.slot)
            if info and info.isLocked then return true end
        end
    end
    return false
end

-- is there a crafting reagent in an ordinary bag while the reagent bag has a free slot?
local function ReagentsWaiting()
    for _, g in ipairs(BuildGroups("bags")) do
        local free, outside = false, false
        for i, s in ipairs(g.slots) do
            local e = ReadSlot(s.bag, s.slot)
            if g.pos[i].reagentOnly then
                free = free or not e
            elseif e and e.isReagent then
                outside = true
            end
        end
        if free and outside then return true end
    end
    return false
end

---------------------------------------------------------------------------
-- Running it
---------------------------------------------------------------------------

local run
local driver = CreateFrame("Frame")

local function Stop()
    driver:SetScript("OnUpdate", nil)
    run = nil
end

local function Abort(why)
    ClearCursor()
    ns.Print("sorting stopped: " .. why)
    Stop()
end

local function Finish()
    if run.moves == 0 then
        ns.Print(run.scope == "bank" and "your bank is already in order." or "your bags are already in order.")
    else
        ns.Print(string.format("sorted: %d moves in %.1f seconds.", run.moves, GetTime() - run.start))
    end
    Stop()
end

local function Exec(slots, op)
    local A, B = slots[op.a], slots[op.b]
    C_Container.PickupContainerItem(A.bag, A.slot)
    C_Container.PickupContainerItem(B.bag, B.slot)
    -- a swap leaves the other item on the cursor: put it where the first one came from
    if CursorHasItem() then C_Container.PickupContainerItem(A.bag, A.slot) end
    if CursorHasItem() then ClearCursor() end
end

local function Step()
    if run.state == "plan" then
        if run.passes >= MAX_PASSES then return Abort("too many passes") end
        local groups = BuildGroups(run.scope, run.bankType)
        local total = 0
        for _, g in ipairs(groups) do
            g.cur = {}
            for i, s in ipairs(g.slots) do g.cur[i] = ReadSlot(s.bag, s.slot) end
            g.ops = ns.PlanSort(g.cur, #g.slots, g.pos)
            total = total + #g.ops
        end
        if total == 0 then return Finish() end
        for _, g in ipairs(groups) do
            for _, op in ipairs(g.ops) do
                Exec(g.slots, op)
                run.moves = run.moves + 1
            end
        end
        run.groups = groups
        run.passes = run.passes + 1
        run.gotUpdate = false
        run.execAt = GetTime()
        run.state = "wait"
    else
        local waited = GetTime() - run.execAt
        if (run.gotUpdate or waited > PASS_TIMEOUT) and not AnyLocked(run.groups) then
            if run.gotUpdate then
                run.timeouts = 0
            else
                run.timeouts = run.timeouts + 1
                if run.timeouts > 2 then return Abort("the server did not answer") end
            end
            run.state = "plan"
        elseif waited > PASS_TIMEOUT * 3 then
            Abort("items stay locked")
        end
    end
end

local function OnUpdate(self, elapsed)
    if not run then return end
    run.acc = run.acc + elapsed
    if run.acc < THROTTLE then return end
    run.acc = 0
    Step()
end

driver:RegisterEvent("BAG_UPDATE_DELAYED")
driver:RegisterEvent("PLAYER_REGEN_DISABLED")
driver:SetScript("OnEvent", function(self, event)
    if not run then return end
    if event == "BAG_UPDATE_DELAYED" then
        run.gotUpdate = true
    elseif event == "PLAYER_REGEN_DISABLED" then
        Abort("combat started")
    end
end)

function ns.IsSorting()
    return run ~= nil
end

-- scope "bags" (default): the carried bags; "bank": the open bank (its character or warband tabs)
function ns.StartSort(scope, bankType)
    if run then return end
    scope = scope == "bank" and "bank" or "bags"
    if InCombatLockdown() then
        ns.Print("you can't sort in combat.")
        return
    end
    if CursorHasItem() then
        ns.Print("put down the item on your cursor first.")
        return
    end
    if scope == "bank" then
        if not (_G.BankFrame and _G.BankFrame:IsShown()) then
            ns.Print("open the bank first.")
            return
        end
        bankType = bankType or ns.ActiveBankType()
    end
    run = { start = GetTime(), moves = 0, passes = 0, timeouts = 0, state = "plan", acc = THROTTLE,
        scope = scope, bankType = bankType }
    driver:SetScript("OnUpdate", OnUpdate)
end

---------------------------------------------------------------------------
-- /bab dumporder (temporary, for development): run the GAME's sort (bags, and the bank if it is open),
-- then write the slot order with each item's facts into the saved variables
---------------------------------------------------------------------------

local gameSort = {}   -- the game's own functions, kept before we wrap them

local function WriteOrder()
    local function Dump(bags)
        local out = {}
        for _, bag in ipairs(bags) do
            for slot = 1, (C_Container.GetContainerNumSlots(bag) or 0) do
                local info = C_Container.GetContainerItemInfo(bag, slot)
                if info and info.itemID then
                    local name, _, quality, ilvl, req, _, _, _, equipLoc, _, sell, classID, subClassID, _, _, _, reagent
                        = C_Item.GetItemInfo(info.hyperlink or info.itemID)
                    table.insert(out, table.concat({ bag, slot, info.itemID, tostring(classID), tostring(subClassID),
                        tostring(equipLoc), tostring(info.quality or quality), tostring(ilvl), tostring(req),
                        tostring(info.stackCount), tostring(sell), tostring(reagent), tostring(name),
                        ns.IsLocked(bag, slot) and "locked" or "" }, "|"))
                end
            end
        end
        return out
    end
    local bankType = _G.BankFrame and _G.BankFrame:IsShown() and ns.ActiveBankType()
    ns.db.orderDump = {
        bags = Dump(ScopeBags("bags")),
        bank = bankType and Dump(ns.BankBags(bankType)) or nil,
    }
    ns.Print(string.format("order saved (%d bag items, %d bank items). Type /reload to write it to disk.",
        #ns.db.orderDump.bags, ns.db.orderDump.bank and #ns.db.orderDump.bank or 0))
end

function ns.DumpOrder()
    if ns.LockCount() > 0 then
        ns.Print("unlock every slot first: the game's sort would move the locked items.")
        return
    end
    if not gameSort.SortBags then return ns.Print("this client has no sort function.") end
    gameSort.SortBags()
    if _G.BankFrame and _G.BankFrame:IsShown() then
        local bankType = ns.ActiveBankType()
        if gameSort.SortBank then
            gameSort.SortBank(bankType)
        elseif Enum and Enum.BankType and bankType == Enum.BankType.Account and gameSort.SortAccountBankBags then
            gameSort.SortAccountBankBags()
        elseif gameSort.SortBankBags then
            gameSort.SortBankBags()
        end
    end
    ns.Print("sorting with the game's own sort, wait a few seconds...")
    C_Timer.After(8, WriteOrder)
end

---------------------------------------------------------------------------
-- The game's cleanup buttons call C_Container.SortBags (and, for the bank, SortBank / SortBankBags /
-- SortAccountBankBags, whichever this client has): with locked slots in that place it is ours
---------------------------------------------------------------------------

ns.On("loaded", function()
    if not C_Container then return end
    if C_Container.SortBags then
        local original = C_Container.SortBags
        gameSort.SortBags = original
        C_Container.SortBags = function(...)
            if ns.LockedIn(ScopeBags("bags")) > 0 or ReagentsWaiting() then
                ns.StartSort("bags")
            else
                return original(...)
            end
        end
    end
    local function WrapBank(name, typeOf)
        local original = C_Container[name]
        if type(original) ~= "function" then return end
        gameSort[name] = original
        C_Container[name] = function(...)
            local bankType = typeOf(...)
            if bankType ~= nil and ns.LockedIn(ns.BankBags(bankType)) > 0 then
                ns.StartSort("bank", bankType)
            else
                return original(...)
            end
        end
    end
    WrapBank("SortBank", function(bankType) return bankType end)
    WrapBank("SortBankBags", function() return Enum and Enum.BankType and Enum.BankType.Character end)
    WrapBank("SortAccountBankBags", function() return Enum and Enum.BankType and Enum.BankType.Account end)
end)
