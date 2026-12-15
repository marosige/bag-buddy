--[[
Bag Buddy - the sort: locked slots (and bags the game's "Ignore this bag > Cleanup" skips) are left
alone, partial stacks are merged, and a bag you assigned an item type to (bag menu > "Assign to") gets
those items first. The reagent bag takes crafting reagents only.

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

-- the front of the bags, items that never move: the Hearthstone, the sleeping bag, the gathering
-- tools; then the campfire kits (best first) and the camp objects
local CAMP_RANK = { [211527] = 1, [279974] = 3, [279961] = 4, [279981] = 5 }

-- the game's own order (docs/blizzard-sort.md), for the plain bags with locked slots: by item class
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
    return e and (e.itemID .. ":" .. e.count) or ""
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
    return x.count > y.count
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
        if not after[a] and not after[b] then return end   -- two empty slots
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
        if after[a] or after[b] then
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

-- where the game's order differs from Bag Buddy's own (compared with the game's sort on real bags,
-- 0.1.148): consumables go by vendor price, not item level; in "miscellaneous" the low subclass comes
-- first; a fishing pole comes after the other weapons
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

local function SlotSig(s)
    local info = C_Container.GetContainerItemInfo(s.bag, s.slot)
    return info and info.itemID and (info.itemID .. ":" .. (info.stackCount or 1)) or ""
end

local function AutoSortDisabled(bag)
    if bag == 0 then
        return C_Container.GetBackpackAutosortDisabled and C_Container.GetBackpackAutosortDisabled()
    end
    return C_Container.GetBagSlotFlag and Enum.BagSlotFlags and Enum.BagSlotFlags.DisableAutoSort
        and C_Container.GetBagSlotFlag(bag, Enum.BagSlotFlags.DisableAutoSort)
end

local REAGENT_BAG = (Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag) or 5

local function ScopeBags(scope, bankType)
    if scope == "bank" then return ns.BankBags(bankType) end
    return ns.CarriedBags()
end

-- the bags, grouped by bag family (a quiver / herb bag sorts among its own kind); locked slots are
-- left out of the lists, so nothing is ever moved into or out of them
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

-- Bag Buddy's and your own order: the place decides top or bottom, the group the rank
local TIER = { bags = 0, stay = 0, bank = 1 }

-- quest items (owner): the ones to hand in ("?") first, then the ones in progress ("!"), then the rest
local QUEST_RANK = { turnin = 1, progress = 2 }
local function QuestRank(e)
    local state = ns.QuestInUse and ns.QuestInUse(e.bag, e.slot, e.itemID, e.f and e.f.name)
    return QUEST_RANK[state] or 3
end

-- a decided entry's rank and tier in Bag Buddy's order
local function Rank(e, discard)
    local tier = TIER[e.place] or (e.sellTo == "ah" and 2 or 3)
    if e.quality == 0 then tier = 4 end
    -- quest items you can throw away: the very end, after the junk
    if discard[e.itemID] then tier = 5 end
    local rank = ns.GroupRank(e.group) * 10
    if e.group == "camping" then
        rank = rank + (CAMP_RANK[e.itemID] or 6)
    elseif e.group == "gathering" then
        rank = ns.GroupRank("camping") * 10 + 2
    elseif e.check then
        -- gear to look at (owner): top left, right after what never moves
        rank = ns.GroupRank("camping") * 10 + 8
    elseif e.f and (e.f.book or e.f.crate) then
        -- library books and supply crates (owner): together, top left
        rank = ns.GroupRank("camping") * 10 + 9
    elseif e.group == "quest" then
        rank = rank + QuestRank(e)
    end
    return rank, tier
end

-- sorts decided entries (ns.Evaluate) the way they lie in your bags, for lists
-- (discard = ns.DiscardSet(), read once for the whole window)
function ns.SortAsBags(list, entryOf, discard)
    discard = discard or ns.DiscardSet()
    for _, row in ipairs(list) do
        local e = entryOf(row)
        local f = e.f
        e.classRank, e.tier = Rank(e, discard)
        e.ilvl, e.subClassID = f.ilvl, f.subClassID
        e.slotRank = (f.classID == 2 or f.classID == 4) and SLOT_ORDER[f.equipLoc] or 0
    end
    table.sort(list, function(a, b)
        local x, y = entryOf(a), entryOf(b)
        if x.tier ~= y.tier then return x.tier < y.tier end
        return Less(x, y)
    end)
end

local BANK_FIRST = { hearthstone = -40, camping = -30, gathering = -30, quest = -20 }

local function ApplyPlaces(groups, scope, layout)
    local all = {}
    for _, g in ipairs(groups) do
        for i = 1, #g.slots do
            if g.cur[i] then table.insert(all, g.cur[i]) end
        end
    end
    ns.Decide(all, ns.Context())
    local discard = scope == "bags" and ns.DiscardSet() or {}
    for _, e in ipairs(all) do
        local rank, tier = Rank(e, discard)
        if scope == "bank" then
            if tier == 1 then tier = 0 end
            -- top left of the bank: what you come back for
            local first = BANK_FIRST[e.group]
            local sub = e.group == "quest" and QuestRank(e) or CAMP_RANK[e.itemID] or 6
            if first and not discard[e.itemID] then rank, tier = first + sub / 10, 0 end
        end
        if layout == "sell" and tier == 2 then
            -- a sell run: auction items from the top (after the Hearthstone), vendor items from the bottom
            rank, tier = ns.GroupRank("hearthstone") * 10 + 9, 0
        end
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
    local done, quiet = run.onDone, run.quiet
    if not quiet then
        if run.moves == 0 then
            ns.Print(run.scope == "bank" and "your bank is already in order." or "your bags are already in order.")
        else
            ns.Print(string.format("sorted: %d moves in %.1f seconds.", run.moves, GetTime() - run.start))
        end
    end
    Stop()
    if done then done() end
end

local function Exec(op)
    local A, B = op.A, op.B
    C_Container.PickupContainerItem(A.bag, A.slot)
    C_Container.PickupContainerItem(B.bag, B.slot)
    -- a swap leaves the other item on the cursor: put it where the first one came from
    if CursorHasItem() then C_Container.PickupContainerItem(A.bag, A.slot) end
    if CursorHasItem() then ClearCursor() end
end

local function Plan()
    if run.passes >= MAX_PASSES then return Abort("too many passes") end
    local groups = BuildGroups(run.scope, run.bankType)
    for _, g in ipairs(groups) do
        g.cur = {}
        for i, s in ipairs(g.slots) do g.cur[i] = ReadSlot(s.bag, s.slot) end
    end
    if run.layout ~= "blizzard" then
        ApplyPlaces(groups, run.scope, run.layout)
    else
        for _, g in ipairs(groups) do
            for _, e in pairs(g.cur) do
                if e then AsTheGame(e) end
            end
        end
    end
    local queue, pending = {}, nil
    for _, g in ipairs(groups) do
        local ops, nextRound = ns.PlanSort(g.cur, #g.slots, g.pos)
        for _, op in ipairs(ops) do
            table.insert(queue, { A = g.slots[op.a], B = g.slots[op.b] })
        end
        for _, op in ipairs(nextRound or {}) do
            pending = pending or {}
            table.insert(pending, { A = g.slots[op.a], B = g.slots[op.b], sa = op.sa, sb = op.sb })
        end
    end
    run.groups = groups
    return queue, pending
end

local function Execute(queue)
    for _, op in ipairs(queue) do Exec(op) end
    run.moves = run.moves + #queue
    run.passes = run.passes + 1
    run.gotUpdate = false
    run.execAt = GetTime()
    run.state = "wait"
end

local function Step()
    if run.state == "plan" then
        local queue, pending = Plan()
        if not run then return end
        if #queue == 0 then return Finish() end
        run.pending = pending
        Execute(queue)
        return
    end
    local waited = GetTime() - run.execAt
    if (run.gotUpdate or waited > PASS_TIMEOUT) and not AnyLocked(run.groups) then
        if run.gotUpdate then
            run.timeouts = 0
        else
            run.timeouts = run.timeouts + 1
            if run.timeouts > 2 then return Abort("the server did not answer") end
        end
        -- the planned second round goes ahead when the first did what it should; else plan again
        local pending = run.pending
        run.pending = nil
        if pending then
            for _, op in ipairs(pending) do
                if SlotSig(op.A) ~= op.sa or SlotSig(op.B) ~= op.sb then
                    pending = nil
                    break
                end
            end
        end
        if pending then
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

-- scope "bags" (default): the carried bags; "bank": the open bank (its character or warband tabs).
-- layout "sell": the sell run's layout; "blizzard": the game's order. onDone: called when it is done; quiet: no chat line.
function ns.StartSort(scope, bankType, layout, onDone, quiet)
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
        if not ns.BankOpen() then
            ns.Print("open the bank first.")
            return
        end
        bankType = bankType or ns.ActiveBankType()
    end
    run = { start = GetTime(), moves = 0, passes = 0, timeouts = 0, state = "plan", acc = THROTTLE,
        scope = scope, bankType = bankType, layout = layout, onDone = onDone, quiet = quiet }
    driver:SetScript("OnUpdate", OnUpdate)
end

---------------------------------------------------------------------------
-- Plain bags with lockable slots (Bag Buddy not running the bags, a setting): the game's cleanup buttons
-- stay the game's, except where you locked a slot - its sort can't skip one, so ours runs there,
-- in the game's order
---------------------------------------------------------------------------

function ns.WrapGameSort()
    if not C_Container then return end
    local function Wrap(name, scopeOf)
        local original = C_Container[name]
        if type(original) ~= "function" then return end
        C_Container[name] = function(...)
            local scope, bankType = scopeOf(...)
            local bags = scope == "bags" and ns.CarriedBags() or (bankType and ns.BankBags(bankType))
            if bags and ns.LockedIn(bags) > 0 then
                ns.StartSort(scope, bankType, "blizzard")
            else
                return original(...)
            end
        end
    end
    Wrap("SortBags", function() return "bags" end)
    Wrap("SortBank", function(bankType) return "bank", bankType end)
    Wrap("SortBankBags", function() return "bank", Enum and Enum.BankType and Enum.BankType.Character end)
    Wrap("SortAccountBankBags", function() return "bank", Enum and Enum.BankType and Enum.BankType.Account end)
end

ns.On("loaded", function()
    if not ns.Full() and ns.CanLock() then ns.WrapGameSort() end
end)
