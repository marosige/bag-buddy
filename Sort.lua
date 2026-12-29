--[[
Bag Buddy - the sort: bags the game's "Ignore this bag > Cleanup" skips are left alone, partial
stacks are merged, and a bag you assigned an item type to (bag menu > "Assign to") gets those items
first. The reagent bag takes crafting reagents only.

Bag Buddy's order (docs/design.md): what you keep, by group, from the top; from the bottom, in
reading order: what goes to the bank, what you sell at the auction house, what a vendor buys, grey junk.

Speed: the target layout is computed once. Moving everything into it is a permutation, and every
permutation is two rounds of swaps that each touch every slot at most once (a cycle is the product
of two reflections). So a sort is a merge round (when there are partial stacks) and two rounds of
moves, one server round trip each, however messy the bags are.
]]

local ADDON, ns = ...

local THROTTLE = 0.05      -- seconds between steps
local PASS_TIMEOUT = 3     -- seconds to wait for the server after a round
local MAX_PASSES = 40

-- the front of the bags (owner, 0.1.279): the Hearthstone, the sleeping bag, the campfire kits (best
-- first), the camp objects, then the gathering tools
local CAMP_RANK = { [211527] = 1, [279974] = 3, [279961] = 4, [279981] = 5 }
local GATHERING_RANK = 7

-- by item class, in the game's own class order (docs/blizzard-sort.md)
local CLASS_ORDER = { [0] = 1, [2] = 2, [4] = 3, [3] = 4, [7] = 5, [6] = 6, [11] = 7, [9] = 8, [1] = 9,
    [5] = 10, [12] = 11, [13] = 12, [15] = 13 }
local HEARTHSTONE = 6948

-- gear goes by the slot it is worn in (two-handers before one-handers)
local SLOT_ORDER = {}
for i, loc in ipairs({ "HEAD", "NECK", "SHOULDER", "BODY", "CHEST", "ROBE", "WAIST", "LEGS", "FEET", "WRIST",
    "HAND", "FINGER", "TRINKET", "CLOAK", "2HWEAPON", "WEAPON", "WEAPONMAINHAND", "WEAPONOFFHAND", "SHIELD",
    "HOLDABLE", "RANGED", "RANGEDRIGHT", "THROWN", "RELIC", "TABARD" }) do
    SLOT_ORDER["INVTYPE_" .. loc] = i
end

---------------------------------------------------------------------------
-- Planning (pure). cur[i] = false (empty) or an entry: itemID, count, maxStack, quality, classRank,
-- subClassID, ilvl, slotRank, isReagent, cats, tier (0 = from the top, 1-4 = from the bottom).
-- pos[i] = { bag, cats = the bag's "Assign to" set or nil, reagentOnly = true in the reagent bag }
---------------------------------------------------------------------------

local function Sig(e)
    return e and ((e.link or e.itemID) .. ":" .. e.count) or ""
end

-- group, then gear: worn slot, item level, quality; anything else: subclass (high first), rare and
-- better first, item level. Ties: higher item id, bigger stack.
local function Less(x, y)
    if x.classRank ~= y.classRank then return x.classRank < y.classRank end
    local xs, ys = x.slotRank or 0, y.slotRank or 0
    local xl, yl = x.ilvl or 0, y.ilvl or 0
    if xs > 0 or ys > 0 then
        if xs ~= ys then return xs < ys end
        if xl ~= yl then return xl > yl end
        if x.quality ~= y.quality then return x.quality > y.quality end
    else
        if x.subClassID ~= y.subClassID then return x.subClassID > y.subClassID end
        local xr, yr = x.quality >= 3 and x.quality or 0, y.quality >= 3 and y.quality or 0
        if xr ~= yr then return xr > yr end
        if xl ~= yl then return xl > yl end
    end
    if x.itemID ~= y.itemID then return x.itemID > y.itemID end
    if x.count ~= y.count then return x.count > y.count end
    return (x.link or "") < (y.link or "")
end

-- may this entry lie in position p? (the reagent bag takes crafting reagents only)
local function Fits(e, p)
    return not e or not p.reagentOnly or e.isReagent
end

local function Tier(e)
    return e.tier or (e.quality == 0 and 4 or 0)
end

-- target[i]: the entry that belongs in position i
local function Target(cur, n, pos)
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
        for c in pairs(e.cats or {}) do
            if cats[c] then return true end
        end
        return false
    end

    local target = {}
    for i = 1, n do target[i] = false end
    local taken = {}
    -- the reagent bag first, then the bags you assigned an item type to (in bag order)
    for pass = 1, 2 do
        for _, b in ipairs(order) do
            local bg = bags[b]
            if (pass == 1 and bg.reagentOnly) or (pass == 2 and bg.cats and not bg.reagentOnly) then
                local filled = 0
                for k, e in ipairs(items) do
                    if filled >= #bg.idx then break end
                    if not taken[k] and ((pass == 1 and e.isReagent) or (pass == 2 and Matches(e, bg.cats))) then
                        filled = filled + 1
                        taken[k] = true
                        target[bg.idx[filled]] = e
                    end
                end
            end
        end
    end
    -- the rest: from the top of the ordinary bags (then the assigned ones), and the tiers from the bottom
    local top, bottom = {}, {}
    for k, e in ipairs(items) do
        if not taken[k] then table.insert(Tier(e) > 0 and bottom or top, e) end
    end
    table.sort(bottom, function(a, b)
        local x, y = Tier(a), Tier(b)
        if x ~= y then return x < y end
        -- the junk the game's way: backwards from the last slot
        if x == 4 then return Less(b, a) end
        return Less(a, b)
    end)
    local ti, bi = 1, #bottom
    for pass = 1, 2 do
        for _, b in ipairs(order) do
            local bg = bags[b]
            if not bg.reagentOnly and (pass == 1) == (bg.cats == nil) then
                for _, i in ipairs(bg.idx) do
                    if not target[i] and top[ti] then
                        target[i] = top[ti]
                        ti = ti + 1
                    end
                end
            end
        end
    end
    -- backwards from the last slot: the last tier ends the bags, like the game's junk
    for pass = 1, 2 do
        for b = #order, 1, -1 do
            local bg = bags[order[b]]
            if not bg.reagentOnly and (pass == 1) == (bg.cats == nil) then
                for k = #bg.idx, 1, -1 do
                    local i = bg.idx[k]
                    if not target[i] and bottom[bi] then
                        target[i] = bottom[bi]
                        bi = bi - 1
                    end
                end
            end
        end
    end
    return target
end

-- Returns the swaps of this round ({ a, b }: every slot at most once) and, when the second round can
-- be planned now, that round too, with what its slots must hold by then ({ a, b, sa, sb }).
function ns.PlanSort(cur, n, pos)
    -- 1) merge partial stacks: smallest onto biggest
    local partial = {}
    for i = 1, n do
        local e = cur[i]
        if e and e.maxStack > 1 and e.count < e.maxStack then
            local stack = e.link or e.itemID
            partial[stack] = partial[stack] or {}
            table.insert(partial[stack], i)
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

    -- 2) where everything goes, and where it comes from (what is already in place stays)
    local target = Target(cur, n, pos)
    local placed, free = {}, {}
    for i = 1, n do
        if Sig(cur[i]) == Sig(target[i]) then placed[i] = true end
    end
    for j = 1, n do
        if not placed[j] then
            local s = Sig(cur[j])
            free[s] = free[s] or {}
            table.insert(free[s], j)
        end
    end
    local go = {}   -- go[j] = i: what lies in j goes to i
    for i = 1, n do
        if not placed[i] then
            local list = free[Sig(target[i])]
            local j = list and table.remove(list, 1)
            if j then go[j] = i end
        end
    end

    -- 3) every cycle c[1] -> c[2] -> ... -> c[1] in two rounds: t <-> s-t, then t <-> s+1-t
    local first, second, seen, after = {}, {}, {}, {}
    for i = 1, n do after[i] = cur[i] end
    local function Swap(a, b)
        if Sig(after[a]) == Sig(after[b]) then return end
        if not after[a] then a, b = b, a end               -- pick up the one with an item
        table.insert(first, { a = a, b = b })
        after[a], after[b] = after[b], after[a]
    end
    for start = 1, n do
        if go[start] and not seen[start] then
            local c, j = {}, start
            while j and not seen[j] do
                seen[j] = true
                table.insert(c, j)
                j = go[j]
            end
            local k = #c
            if j == start and k >= 2 then
                -- a reflection whose first round puts nothing where it may not lie
                local axis
                for s = 0, k - 1 do
                    local ok = true
                    for t = 0, k - 1 do
                        if not Fits(cur[c[t + 1]], pos[c[(s - t) % k + 1]]) then
                            ok = false
                            break
                        end
                    end
                    if ok then
                        axis = s
                        break
                    end
                end
                if axis then
                    for t = 0, k - 1 do
                        local u = (axis - t) % k
                        if t < u then Swap(c[t + 1], c[u + 1]) end
                    end
                    for t = 0, k - 1 do
                        local u = (axis + 1 - t) % k
                        if t < u then table.insert(second, { a = c[t + 1], b = c[u + 1] }) end
                    end
                else
                    -- (a cycle through the reagent bag) one swap that is allowed now, the rest next round
                    for t = 1, k do
                        local a, b = c[t], c[t % k + 1]
                        if Fits(cur[b], pos[a]) then
                            Swap(a, b)
                            break
                        end
                    end
                end
            end
        end
    end
    -- the second round, against what the slots hold after the first
    local nextRound = {}
    for _, op in ipairs(second) do
        local a, b = op.a, op.b
        if Sig(after[a]) ~= Sig(after[b]) then
            if not after[a] then a, b = b, a end
            table.insert(nextRound, { a = a, b = b, sa = Sig(after[a]), sb = Sig(after[b]) })
        end
    end
    if #first == 0 then
        -- (cycles of two: the first reflection is the identity)
        for _, op in ipairs(nextRound) do table.insert(first, { a = op.a, b = op.b }) end
        return first
    end
    return first, (#nextRound > 0 and nextRound or nil)
end

---------------------------------------------------------------------------
-- Reading the bags
---------------------------------------------------------------------------

-- which "Assign to" filters of a bag an item fits (an item can fit several)
local function Categories(e)
    local c, f = {}, e.f
    if e.quality == 0 then c.junk = true end
    if e.quest then c.quest = true end
    if f.classID == 2 or f.classID == 4 then c.equip = true end
    if f.classID == 0 then c.consumable = true end
    if f.classID == 7 then c.profession = true end
    if f.classID == 5 then c.reagent = true end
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
    local e = ns.ReadEntry(bag, slot)
    if not e then return false end
    local f = e.f
    e.cats = Categories(e)
    e.maxStack, e.isReagent, e.ilvl, e.subClassID = f.maxStack, f.isReagent, f.ilvl, f.subClassID
    -- the game's order; ApplyPlaces puts Bag Buddy's over it
    e.classRank = e.itemID == HEARTHSTONE and 0 or CLASS_ORDER[f.classID] or 50
    e.slotRank = (f.classID == 2 or f.classID == 4) and SLOT_ORDER[f.equipLoc] or 0
    return e
end

-- where the game's order differs from the plain class order (compared with the game's sort on real bags, 0.1.148): consumables
-- go by vendor price, not item level; in "miscellaneous" the low subclass comes first; a fishing pole comes after the other
-- weapons (owner, 2026-12-22: Light sorts what no list names in this order)
local function AsTheGame(e)
    local f = e.f
    if f.classID == 0 then
        e.ilvl = f.price or 0
    elseif f.classID == 15 then
        e.subClassID = -(f.subClassID or 0)
    elseif f.classID == 2 and f.subClassID == 20 then
        e.slotRank = 99
    end
end

-- (a bag the game is told not to clean up: neither the sort nor a pack puts its stacks together, Bank.lua)
local function AutoSortDisabled(bag)
    if bag == 0 then
        return C_Container.GetBackpackAutosortDisabled and C_Container.GetBackpackAutosortDisabled()
    end
    return C_Container.GetBagSlotFlag and Enum.BagSlotFlags and Enum.BagSlotFlags.DisableAutoSort
        and C_Container.GetBagSlotFlag(bag, Enum.BagSlotFlags.DisableAutoSort)
end
ns.AutoSortDisabled = AutoSortDisabled

local REAGENT_BAG = (Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag) or 5

local function ScopeBags(scope, bankType)
    if scope == "bank" then return ns.BankBags(bankType) end
    return ns.CarriedBags()
end

-- the bags, grouped by bag family (a quiver / herb bag sorts among its own kind)
local function BuildGroups(scope, bankType)
    local groups, byFamily = {}, {}
    for _, bag in ipairs(ScopeBags(scope, bankType)) do
        local size = C_Container.GetContainerNumSlots(bag)
        if size and size > 0 and not AutoSortDisabled(bag) then
            local _, family = C_Container.GetContainerNumFreeSlots(bag)
            if type(family) ~= "number" then error("a bag's family could not be read") end
            -- the reagent bag sorts together with the ordinary ones: reagents move between them
            local reagentOnly = scope ~= "bank" and bag == REAGENT_BAG
            family = reagentOnly and 0 or family
            local g = byFamily[family]
            if not g then
                g = { slots = {}, pos = {} }
                byFamily[family] = g
                table.insert(groups, g)
            end
            local cats = BagCategories(bag)
            for slot = 1, size do
                -- (a bank sort leaves what Selling parked exactly as it lies: a merge or a redistribution
                -- would change the stack the next pack looks for, and every pack would then stop)
                if not (scope == "bank" and ns.IsParkedStack(bag, slot)) then
                    table.insert(g.slots, { bag = bag, slot = slot })
                    table.insert(g.pos, { bag = bag, cats = cats, reagentOnly = reagentOnly })
                end
            end
        end
    end
    return groups
end

-- Bag Buddy's and your own order: the place decides top or bottom, the group the rank
-- (owner, 2026-12-19: from the back of the bags: junk to a vendor, junk for the auction house, what is sent, the bank)
local TIER = { bags = 0, stay = 0, bank = 1, send = 1.5 }

-- quest items (owner): the ones to hand in ("?") first, then the ones in progress ("!"), then the rest
local QUEST_RANK = { turnin = 1, progress = 2 }
local function QuestRank(e)
    local state = ns.QuestInUse and ns.QuestInUse(e.bag, e.slot, e.itemID, e.f and e.f.name)
    return QUEST_RANK[state] or 3
end

-- a decided entry's rank and tier in Bag Buddy's order
local function Rank(e)
    local tier = TIER[e.place] or (e.sellTo == "ah" and 2 or 3)
    if e.quality == 0 and (e.place == "sell" or (e.place == "stay" and not e.yours)) then tier = 4 end
    -- what you can throw away: the very end, after the junk
    if e.discard then tier = 5 end
    local rank = ns.GroupRank(e.group) * 10
    if e.listRank then
        -- (owner, 2026-12-19) what is on a Carry list lit in this loadout comes first, the lists in their order and
        -- what is on a list in the order it was added; everything else after it, as before
        local sub = 0
        if e.group == "camping" then sub = CAMP_RANK[e.itemID] or 6
        elseif e.group == "gathering" then sub = GATHERING_RANK
        elseif e.group == "quest" then sub = QuestRank(e) end
        return e.listRank - 100000 + sub / 100000, tier
    end
    if e.group == "camping" then
        rank = rank + (CAMP_RANK[e.itemID] or 6)
    elseif e.group == "gathering" then
        rank = ns.GroupRank("camping") * 10 + GATHERING_RANK
    elseif e.group == "waylaid" or (e.f and (e.f.book or e.f.crate)) then
        -- library books and Waylaid Crates (owner): together, after the quest items
        rank = ns.GroupRank("quest") * 10 + 6
    elseif e.group == "quest" then
        rank = rank + QuestRank(e)
    end
    if e.sellRank and (tier == 2 or tier == 3) then
        -- (owner, 2026-12-19) the Sell list's order: what is first on it goes furthest to the back
        return 2000000 - e.sellRank, tier
    end
    return rank + 1000000, tier   -- (after everything a list put first)
end

local BANK_FIRST = { hearthstone = -40, camping = -30, gathering = -30, quest = -20 }

-- (owner, 0.1.344: a bandage the bank's better ones made a sale sorted with the bags' keepers) the
-- other side counts too, as Pack Bags decides: for the bags the open bank (else the remembered one),
-- for the bank the bags. Only decided, never moved
local function ApplyPlaces(groups, scope)
    local all, overrides = {}, {}
    for _, g in ipairs(groups) do
        for i = 1, #g.slots do
            local slot = g.slots[i]
            overrides[slot.bag .. ":" .. slot.slot] = g.cur[i] or false
            if g.cur[i] then table.insert(all, g.cur[i]) end
        end
    end
    ns.Decide(ns.DecisionEntries(overrides), ns.Context())
    local simple = ns.Enchanted()
    for _, e in ipairs(all) do
        local game = e.classRank
        local rank, tier = Rank(e)
        if simple then
            -- (Light: what a Carry list names first, in the list's order; the rest as the game sorts, junk and
            -- what goes to the bank at the back)
            AsTheGame(e)
            if not e.listRank then rank = 1000000 + game end
            tier = (e.discard and 5) or (scope ~= "bank" and e.place == "bank" and 1) or (e.quality == 0 and 4) or 0
        elseif scope == "bank" then
            if tier == 1 then tier = 0 end
            -- top left of the bank: what you come back for
            local first = BANK_FIRST[e.group]
            local sub = e.group == "quest" and QuestRank(e) or (e.group == "gathering" and GATHERING_RANK)
                or CAMP_RANK[e.itemID] or 6
            if first and not e.discard then rank, tier = first + sub / 10 - 1000000, 0 end   -- (before what a list put first)
        end
        -- (owner, 2026-12-19: Selling and Sending fill your bags from the back with what they take out, auction, vendor or mailbox alike,
        -- the useful things stay in front in their order: no layout of their own any more)
        e.classRank, e.tier = rank, tier
    end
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

local function ContextSlots(groups, moving)
    local bags, seen, sorted = {}, {}, {}
    for _, slot in ipairs(moving or {}) do sorted[slot.bag .. ":" .. slot.slot] = true end   -- (a parked stack this pass moves itself)
    for _, group in ipairs(groups) do
        for _, slot in ipairs(group.slots) do sorted[slot.bag .. ":" .. slot.slot] = true end
    end
    local function Add(list)
        for _, bag in ipairs(list) do
            if not seen[bag] then seen[bag] = true; table.insert(bags, bag) end
        end
    end
    Add(ns.CarriedBags())
    if ns.BankOpen() then
        local types = Enum and Enum.BankType or {}
        for _, bankType in ipairs({ types.Character, types.Account }) do
            if ns.CanViewBank(bankType) then
                local ids, complete = ns.BankBags(bankType)
                if complete then Add(ids) end
            end
        end
    end
    local slots, contextBags = {}, {}
    for _, bag in ipairs(bags) do
        for slot = 1, (C_Container.GetContainerNumSlots(bag) or 0) do
            if not sorted[bag .. ":" .. slot] then
                local identity = ns.SlotIdentity(bag, slot)
                if identity == nil then return nil end
                table.insert(slots, { bag = bag, slot = slot, identity = identity })
                contextBags[bag] = true
            end
        end
    end
    return slots, contextBags
end

---------------------------------------------------------------------------
-- Running it
---------------------------------------------------------------------------

local run
local driver = CreateFrame("Frame")

local function Stop()
    local old = run
    run = nil
    local stopped, err = pcall(driver.SetScript, driver, "OnUpdate", nil)
    if old then ns.ReleaseInventoryAction(old.actionToken) end
    if not stopped then
        ns.Print("the sorting update could not be stopped; check your inventory.")
        if geterrorhandler then pcall(geterrorhandler(), err) end
    end
end

local function Abort(why)
    ns.Print("sorting stopped: " .. why)
    Stop()
    if ns.NotePackOutcome then ns.NotePackOutcome({ ok = false, why = why, sort = true }) end
end

function ns.SortScope() return run and run.scope or nil end
function ns.SortPlanning() return run ~= nil and (run.passes or 0) == 0 end

local function Finish()
    local done, quiet = run.onDone, run.quiet
    if not quiet then
        if run.moves == 0 then
            ns.Print(run.scope == "bank" and "your bank is already in order." or "your bags are already in order.")
        else
            ns.Print(string.format("sorted: %d moves in %.1f seconds.", run.moves, GetTime() - run.start))
        end
    end
    local moved, scope = run.moves, run.scope
    Stop()
    ns.sortMoves = moved   -- (a pack asks how much its sorts moved)
    if done then done()
    elseif ns.NotePackOutcome then ns.NotePackOutcome({ ok = true, nochange = moved == 0, sort = true, scope = scope, key = ns.LoadoutMode() }) end
end

local function ContextUnchanged(active)
    if not active or not active.contextDirty then return true end
    for _, slot in ipairs(active.contextSlots) do
        local same = ns.SameSlot(slot.identity, slot.bag, slot.slot)
        if run ~= active then return false end
        if not same then return false end
    end
    active.contextDirty = false
    return true
end

local function Exec(op)
    local active = run
    local A, B = op.A, op.B
    if not ns.SameSlot(op.source, A.bag, A.slot) or not ns.SameSlot(op.target, B.bag, B.slot) then
        return false, "an item or destination changed"
    end
    if run ~= active then return false, "sorting was interrupted" end
    C_Container.PickupContainerItem(A.bag, A.slot)
    if run ~= active then return false, "sorting was interrupted" end
    if not ContextUnchanged(active) or (active and ns.BankDecisionSignature() ~= active.bankSignature) then
        return false, "the other inventory changed; check your cursor"
    end
    if not ns.CursorFromSlot(op.source, A.bag, A.slot) or not ns.SameSlot(op.target, B.bag, B.slot) then
        return false, "the pickup or destination could not be verified"
    end
    if run ~= active then return false, "sorting was interrupted" end
    C_Container.PickupContainerItem(B.bag, B.slot)
    if run ~= active then return false, "sorting was interrupted" end
    if not ContextUnchanged(active) or (active and ns.BankDecisionSignature() ~= active.bankSignature) then
        return false, "the other inventory changed; check your cursor"
    end
    if not ns.CursorEmpty() then
        local returnsSource = op.merge or op.redistribute
        local expected = returnsSource and op.source or op.target
        local origin = returnsSource and A or B
        local replacement = not returnsSource and op.source or nil
        if not (expected and ns.CursorFromSlot(expected, origin.bag, origin.slot, replacement)
            and ns.SameSlot(op.afterTarget, B.bag, B.slot) and ns.SameSlot(false, A.bag, A.slot)) then
            return false, "the remaining cursor item could not be verified"
        end
        if run ~= active then return false, "sorting was interrupted" end
        C_Container.PickupContainerItem(A.bag, A.slot)
        if run ~= active then return false, "sorting was interrupted" end
    end
    if not ns.CursorEmpty() then return false, "a move left something on the cursor" end
    return true
end

-- one pass planned and not run: the moves of this round and, for a cycle, the second round's, from the
-- bags as they are. Returns queue, pending, groups; or nil, nil, groups, why ("locked": an item is still
-- moving; else why no plan is safe)
-- (owner, 2026-12-19) a bank sort leaves a parked stack where Selling put it (above), which can be a lone item
-- in the middle of the empty slots once its neighbours are gone: when nothing else is left to move, it goes
-- into the first empty slot before it (a plain move into an empty slot: the stack, its count and its
-- identity stay, so the record still names it; never onto another stack, never between bag kinds)
local function TidyMove(groups, scope, bankType)
    if scope ~= "bank" then return nil end
    local firstEmpty = {}
    for _, bag in ipairs(ScopeBags(scope, bankType)) do
        local size = C_Container.GetContainerNumSlots(bag)
        if size and size > 0 and not AutoSortDisabled(bag) then
            local _, family = C_Container.GetContainerNumFreeSlots(bag)
            if type(family) ~= "number" then return nil end
            for slot = 1, size do
                if ns.IsParkedStack(bag, slot) then
                    local to = firstEmpty[family]
                    local identity = to and ns.SlotIdentity(bag, slot)
                    if to and type(identity) == "table" then
                        for _, g in ipairs(groups) do
                            for i, s in ipairs(g.slots) do
                                if s.bag == to.bag and s.slot == to.slot then
                                    local move = { A = { bag = bag, slot = slot }, B = s, source = identity, target = false,
                                        afterSource = false, afterTarget = identity, group = g, b = i, tidy = true }
                                    return move
                                end
                            end
                        end
                    end
                elseif not firstEmpty[family] and ns.SlotIdentity(bag, slot) == false then
                    firstEmpty[family] = { bag = bag, slot = slot }
                end
            end
        end
    end
    return nil
end

local function PlanPass(scope, bankType)
    local groups = BuildGroups(scope, bankType)
    if AnyLocked(groups) then return nil, nil, groups, "locked" end
    for _, g in ipairs(groups) do
        g.cur, g.expected = {}, {}
        for i, s in ipairs(g.slots) do
            g.cur[i] = ReadSlot(s.bag, s.slot)
            g.expected[i] = ns.SlotIdentity(s.bag, s.slot)
            if g.expected[i] == nil or (g.cur[i] and not g.expected[i])
                or (not g.cur[i] and g.expected[i]) then
                return nil, nil, groups, "an item could not be verified"
            end
        end
    end
    ApplyPlaces(groups, scope)
    local queue, pending = {}, nil
    for _, g in ipairs(groups) do
        local ops, nextRound = ns.PlanSort(g.cur, #g.slots, g.pos)
        local maxStacks = {}
        for _, item in pairs(g.cur) do
            if item then maxStacks[item.link or item.itemID] = item.maxStack end
        end
        local function Prepare(op)
            local a, b = op.a, op.b
            local source, target = g.expected[a], g.expected[b]
            local redistribute = not op.merge and source and target and source.link == target.link
                and source.itemID == target.itemID and source.count ~= target.count
            if redistribute and source.count < target.count then
                a, b, source, target = b, a, target, source
            end
            if redistribute and source.count ~= maxStacks[source.link or source.itemID] then return nil end
            local move = { A = g.slots[a], B = g.slots[b], source = source, target = target,
                merge = op.merge, redistribute = redistribute, group = g, a = a, b = b }
            if op.merge then
                local amount = math.min(source.count, maxStacks[target.link or target.itemID] - target.count)
                local left = source.count - amount
                move.afterSource = left > 0 and { itemID = source.itemID, count = left,
                    link = source.link, guid = source.guid } or false
                move.afterTarget = { itemID = target.itemID, count = target.count + amount,
                    link = target.link, guid = target.guid }
            elseif redistribute then
                move.afterSource = { itemID = source.itemID, count = target.count, link = source.link, guid = source.guid }
                move.afterTarget = { itemID = target.itemID, count = source.count, link = target.link, guid = target.guid }
            else
                move.afterSource, move.afterTarget = target, source
            end
            return move
        end
        for _, op in ipairs(ops) do
            local move = Prepare(op)
            if not move then return nil, nil, groups, "stack movement could not be planned safely" end
            table.insert(queue, move)
            g.expected[move.a], g.expected[move.b] = move.afterSource, move.afterTarget
        end
        for _, op in ipairs(nextRound or {}) do
            local move = Prepare(op)
            if not move then return nil, nil, groups, "stack movement could not be planned safely" end
            pending = pending or {}
            table.insert(pending, move)
        end
    end
    if #queue == 0 and not pending then
        local tidy = TidyMove(groups, scope, bankType)
        if tidy then
            table.insert(queue, tidy)
            tidy.group.expected[tidy.b] = tidy.afterTarget
        end
    end
    return queue, pending, groups
end

local function Plan()
    if run.passes >= MAX_PASSES then return Abort("too many passes") end
    local queue, pending, groups, why = PlanPass(run.scope, run.bankType)
    if why == "locked" then
        run.groups, run.state, run.execAt = groups, "locked", GetTime()
        return
    elseif why then
        return Abort(why)
    end
    run.groups = groups
    if #queue > 0 then
        local moving = {}
        for _, op in ipairs(queue) do if op.tidy then table.insert(moving, op.A) end end
        run.contextSlots, run.contextBags = ContextSlots(groups, moving)
        if not run.contextSlots then return Abort("the other inventory could not be verified") end
    end
    return queue, pending
end

local function Execute(queue)
    local active = run
    for _, op in ipairs(queue) do
        if not ContextUnchanged(active) then
            if run == active then Abort("the other inventory changed") end
            return
        end
        local ok, why = Exec(op)
        if run ~= active then return end
        if not ok then return Abort(why) end
    end
    run.roundMoves = #queue
    run.passes = run.passes + 1
    run.execAt = GetTime()
    run.state = "wait"
end

local function Step()
    if InCombatLockdown() then return Abort("combat started") end
    if not ns.CursorEmpty() then return Abort("the cursor is occupied or unavailable") end
    if run.requiredMode and ns.LoadoutMode() ~= run.requiredMode then return Abort("the loadout changed") end
    if run.requiredBank and (not ns.BankOpen() or ns.ActiveBankType() ~= run.requiredBank) then
        return Abort("the active bank changed or closed")
    end
    if run.bankWasClosed and ns.BankOpen() then return Abort("the bank opened") end
    if ns.BankDecisionSignature() ~= run.bankSignature then return Abort("bank access or tabs changed") end
    if run.state == "locked" then
        if not AnyLocked(run.groups) then
            run.state = "plan"
        elseif GetTime() - run.execAt > PASS_TIMEOUT * 3 then
            Abort("items stay locked")
        end
        return
    end
    if run.state == "plan" then
        local queue, pending = Plan()
        if not run then return end
        if not queue then return end
        if #queue == 0 then return Finish() end
        run.pending = pending
        Execute(queue)
        return
    end
    local waited = GetTime() - run.execAt
    if not AnyLocked(run.groups) then
        for _, slot in ipairs(run.contextSlots) do
            if not ns.SameSlot(slot.identity, slot.bag, slot.slot) then
                return Abort("the other inventory changed")
            end
        end
        local matches = true
        for _, g in ipairs(run.groups) do
            for i, slot in ipairs(g.slots) do
                if not ns.SameSlot(g.expected[i], slot.bag, slot.slot) then
                    matches = false
                    break
                end
            end
            if not matches then break end
        end
        if not matches then
            if waited > PASS_TIMEOUT * 3 then return Abort("a move could not be confirmed") end
            return
        end
        run.moves = run.moves + run.roundMoves
        local pending = run.pending
        run.pending = nil
        if pending then
            for _, op in ipairs(pending) do
                op.group.expected[op.a], op.group.expected[op.b] = op.afterSource, op.afterTarget
            end
            Execute(pending)
        else
            run.state = "plan"
        end
    elseif waited > PASS_TIMEOUT * 3 then
        Abort("items stay locked")
    end
end

local function OnUpdate(self, elapsed)
    if not run then return end
    local active = run
    local ok, err = pcall(function()
        active.acc = active.acc + elapsed
        if active.acc < THROTTLE then return end
        active.acc = 0
        Step()
    end)
    if not ok then
        if run == active then Abort("an item operation failed; check your cursor") end
        if geterrorhandler then geterrorhandler()(err) end
    end
end

driver:RegisterEvent("PLAYER_REGEN_DISABLED")
driver:RegisterEvent("BANKFRAME_CLOSED")
driver:RegisterEvent("BAG_UPDATE")
driver:RegisterEvent("PLAYERBANKSLOTS_CHANGED")
driver:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
driver:RegisterEvent("PLAYER_LEVEL_UP")
driver:RegisterEvent("SKILL_LINES_CHANGED")
driver:RegisterEvent("QUEST_LOG_UPDATE")
driver:RegisterEvent("QUEST_ACCEPTED")
driver:RegisterEvent("QUEST_REMOVED")
driver:RegisterEvent("QUEST_TURNED_IN")
driver:SetScript("OnEvent", function(self, event, bag)
    if not run then return end
    if event == "PLAYER_REGEN_DISABLED" then
        Abort("combat started")
    elseif event == "BANKFRAME_CLOSED" and run.requiredBank then
        Abort("the bank was closed")
    elseif event == "BAG_UPDATE" and run.contextBags then
        if bag == nil or bag == -1 or run.contextBags[bag] then run.contextDirty = true end
    elseif event == "PLAYERBANKSLOTS_CHANGED" and run.contextBags then
        run.contextDirty = true
    elseif event == "QUEST_LOG_UPDATE" then
        local current = ns.QuestFingerprint(true)
        if not current or not run.questState or current ~= run.questState then
            Abort(ns.DecisionsChangedText(event, current, run.questState))
        end
    elseif event == "PLAYER_EQUIPMENT_CHANGED" or event == "PLAYER_LEVEL_UP"
        or event == "SKILL_LINES_CHANGED" or event == "QUEST_ACCEPTED"
        or event == "QUEST_REMOVED" or event == "QUEST_TURNED_IN" then
        Abort(ns.DecisionsChangedText(event))
    end
end)

-- (owner, 2026-12-25) a change of the lists is no error: a pack's sort hands back to the pack, which starts over; your
-- own sort starts over itself
ns.On("rulesChanged", function()
    if not run then return end
    local packs, scope, bankType = run.quiet, run.scope, run.requiredBank
    Stop()
    if packs then
        ns.PackAgain()
    else
        C_Timer.After(0.5, function() ns.StartSort(scope, scope == "bank" and bankType or nil) end)
    end
end)
ns.On("decisionsChanged", function() if run then Abort(ns.DecisionsChangedText("decisionsChanged")) end end)

function ns.IsSorting()
    return run ~= nil
end

-- (the debug export) the first pass of a sort of the bags or of the open bank, planned and not run, from
-- the slots as they are: what each slot holds with the ranks it is ordered by, then the moves of this
-- round and the second round of a cycle. Returns the plan, or nil and why there is none now. Read only
function ns.SortPlan(scope, bankType)
    scope = scope == "bank" and "bank" or "bags"
    if scope == "bank" then
        if not ns.BankOpen() then return nil, "The bank is not open." end
        bankType = bankType or ns.ActiveBankType()
        local _, complete = ns.BankBags(bankType)
        if bankType == nil or not complete or not ns.CanViewBank(bankType) or not ns.CanUseBank(bankType) then
            return nil, "The active bank is not available for sorting."
        end
    end
    local ok, queue, pending, groups, why = pcall(PlanPass, scope, bankType)
    if not ok then return nil, tostring(queue) end
    if why == "locked" then return nil, "An item is still moving: a sort waits until the slots are unlocked." end
    if why then return nil, why end
    local plan = { scope = scope, bankType = bankType, loadout = ns.LoadoutMode(),
        groups = {}, moves = {}, nextRound = {} }
    for _, g in ipairs(groups) do
        local bags, seen, items = {}, {}, {}
        for _, p in ipairs(g.pos) do
            if not seen[p.bag] then
                seen[p.bag] = true
                local assigned = {}
                for c in pairs(p.cats or {}) do table.insert(assigned, c) end
                table.sort(assigned)
                table.insert(bags, { bag = p.bag, assigned = assigned, reagentOnly = p.reagentOnly and true or false })
            end
        end
        for i, e in ipairs(g.cur) do
            if e then
                local cats = {}
                for c in pairs(e.cats or {}) do table.insert(cats, c) end
                table.sort(cats)
                table.insert(items, { bag = g.slots[i].bag, slot = g.slots[i].slot, itemID = e.itemID, count = e.count,
                    link = e.link, maxStack = e.maxStack, quality = e.quality, classRank = e.classRank, tier = e.tier,
                    slotRank = e.slotRank, ilvl = e.ilvl, subClassID = e.subClassID, isReagent = e.isReagent and true or false,
                    cats = cats })
            end
        end
        table.insert(plan.groups, { slots = #g.slots, bags = bags, items = items })
    end
    local function Moves(list, round, out)
        for _, m in ipairs(list or {}) do
            local kind = m.merge and "merge" or m.redistribute and "redistribute" or (m.target and "swap" or "move")
            table.insert(out, { round = round, kind = kind, bag = m.A.bag, slot = m.A.slot, toBag = m.B.bag, toSlot = m.B.slot,
                itemID = m.source and m.source.itemID, count = m.source and m.source.count,
                otherItemID = m.target and m.target.itemID or nil, otherCount = m.target and m.target.count or nil })
        end
    end
    Moves(queue, 1, plan.moves)
    Moves(pending, 2, plan.nextRound)
    return plan
end

-- scope "bags" (default): the carried bags; "bank": the open bank (its character or warband tabs).
-- onDone: called when it is done; quiet: no chat line.
function ns.StartSort(scope, bankType, onDone, quiet, requiredBank, requiredMode)
    if run then return end
    scope = scope == "bank" and "bank" or "bags"
    requiredMode = requiredMode or ns.LoadoutMode()
    if InCombatLockdown() then
        ns.Print("you can't sort in combat.")
        return
    end
    if not ns.CursorEmpty() then
        ns.Print("put down the item on your cursor first.")
        return
    end
    -- (owner, 2026-12-21: "with no list at all Sort Bags is the game's own order") nothing on any list: Bag Buddy decides
    -- nothing, the game sorts
    if ns.HasAnyList and not ns.HasAnyList() then
        if scope == "bank" and ns.BankOpen() then
            local ok = C_Container.SortBank and pcall(C_Container.SortBank, bankType or ns.ActiveBankType())
            if not ok then ns.Print("the game could not sort the bank.") end
        elseif scope ~= "bank" and C_Container.SortBags then
            pcall(C_Container.SortBags)
        end
        return
    end
    if scope == "bank" then
        if not ns.BankOpen() then
            ns.Print("open the bank first.")
            return
        end
        bankType = bankType or ns.ActiveBankType()
        local _, complete = ns.BankBags(bankType)
        if bankType == nil or not complete or not ns.CanViewBank(bankType) or not ns.CanUseBank(bankType) then
            ns.Print("the active bank is not available for sorting.")
            return
        end
        requiredBank = bankType
    elseif ns.BankOpen() then
        requiredBank = requiredBank or ns.ActiveBankType()
    end
    if not ns.BankDecisionSignature() then
        ns.Print("the bank tabs could not be verified.")
        return
    end
    if requiredBank and (not ns.BankOpen() or ns.ActiveBankType() ~= requiredBank) then
        ns.Print("the active bank changed or closed.")
        return
    end
    local actionToken = ns.AcquireInventoryAction("sorting")
    if not actionToken then return end
    local ok, err = pcall(function()
        local state = { start = GetTime(), moves = 0, passes = 0, state = "plan", acc = THROTTLE,
            scope = scope, bankType = bankType, requiredBank = requiredBank, bankWasClosed = not ns.BankOpen(),
            requiredMode = requiredMode, onDone = onDone, quiet = quiet, questState = ns.QuestFingerprint(true),
            actionToken = actionToken, bankSignature = ns.BankDecisionSignature() }
        if not ns.OwnsInventoryAction(actionToken) then return end
        run = state
        driver:SetScript("OnUpdate", OnUpdate)
    end)
    if not ok then
        if run and run.actionToken == actionToken then Abort("sorting could not start")
        else ns.ReleaseInventoryAction(actionToken); ns.Print("sorting could not start.") end
        if geterrorhandler then geterrorhandler()(err) end
    end
end
