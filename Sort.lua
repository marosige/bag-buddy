--[[
Bag Buddy - sort that respects locked slots and your sort order (SortOrder.lua).
No locked slots and the Blizzard preset: the game's own sort runs, untouched. Blizzard's sort cannot
skip a slot or take another order, so otherwise Bag Buddy sorts the carried bags itself: locked slots
(and bags the game's "Ignore this bag > Cleanup" skips) are left alone, the rest is merged and ordered,
and a bag you assigned an item type to (bag menu > "Assign to": Equipment, Consumables, Profession
Goods, Junk, Quest Items, Reagents) gets those items first, like the game's own sort does.
The reagent bag takes crafting reagents, and only those.

How: every pass reads the real bags, plans a set of moves that touch different slots, does them
(pick up A, put down on B, put back what came along), waits for the server (BAG_UPDATE_DELAYED
and no locked slot), and starts again until nothing is left to do. Re-reading every pass makes it
self-correcting: a move the server refused is simply planned again.
]]

local ADDON, ns = ...

local THROTTLE = 0.05      -- seconds between steps
local PASS_TIMEOUT = 3     -- seconds to wait for the server after a pass
local MAX_PASSES = 300

-- gear goes by the slot it is worn in (two-handers before one-handers)
local SLOT_ORDER = {}
for i, loc in ipairs({ "HEAD", "NECK", "SHOULDER", "BODY", "CHEST", "ROBE", "WAIST", "LEGS", "FEET", "WRIST",
    "HAND", "FINGER", "TRINKET", "CLOAK", "2HWEAPON", "WEAPON", "WEAPONMAINHAND", "WEAPONOFFHAND", "SHIELD",
    "HOLDABLE", "RANGED", "RANGEDRIGHT", "THROWN", "RELIC", "TABARD" }) do
    SLOT_ORDER["INVTYPE_" .. loc] = i
end

---------------------------------------------------------------------------
-- Planning (pure functions: cur[i] = false (empty) or an entry table)
---------------------------------------------------------------------------

local function Sig(e)
    return e and (e.itemID .. ":" .. e.count) or ""
end

-- junk last; then category (SortOrder.lua). Gear: worn slot, item level, quality. Everything else: subclass (high
-- first), rare and better first, item level. Ties: higher item id, bigger stack.
local function Less(x, y)
    local xj, yj = x.quality == 0 and 1 or 0, y.quality == 0 and 1 or 0
    if xj ~= yj then return xj < yj end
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
    local rest, junk, bottom = {}, {}, {}
    for k, e in ipairs(items) do
        if not taken[k] then table.insert(e.quality == 0 and junk or e.notMine and bottom or rest, e) end
    end
    -- what is not yours (ns.MarkMine) lies just before it, in reading order
    -- in reading order: what could be auctioned, then what a vendor takes, then the grey junk
    table.sort(bottom, function(a, b)
        local x, y = a.sell == "vendor" and 2 or 1, b.sell == "vendor" and 2 or 1
        if x ~= y then return x < y end
        return Less(a, b)
    end)
    for k = #bottom, 1, -1 do table.insert(junk, bottom[k]) end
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

    -- junk fills the last free slots, backwards, like the game's own sort does
    local ji = 1
    for pass = 1, 2 do
        for b = #order, 1, -1 do
            local bg = bags[order[b]]
            if not bg.reagentOnly and (pass == 1) == (bg.cats == nil) then
                for k = #bg.idx, 1, -1 do
                    local i = bg.idx[k]
                    if not target[i] and junk[ji] then
                        target[i] = junk[ji]
                        ji = ji + 1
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
    local name, maxStack, isReagent, ilvl, equipLoc, reqLevel, price
    local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if getInfo then
        local n, _, _, level, minLevel, _, _, stack, loc, _, sell, _, _, _, _, _, reagent = getInfo(link or itemID)
        name, maxStack, isReagent, ilvl, equipLoc = n, stack, reagent, level, loc
        reqLevel, price = minLevel, sell
    end
    m = {
        classID = classID,
        subClassID = subClassID,
        name = name or "",
        maxStack = maxStack or 1,
        isReagent = isReagent and true or false,
        ilvl = ilvl or 0,
        reqLevel = reqLevel or 0,
        price = price or 0,
        equipLoc = equipLoc,
        slotRank = (classID == 2 or classID == 4) and SLOT_ORDER[equipLoc] or 0,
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

local function ReadSlot(bag, slot, facts)
    local info = C_Container.GetContainerItemInfo(bag, slot)
    if not info or not info.itemID then return false end
    local m = Meta(info.itemID, info.hyperlink)
    local e = {
        cats = Categories(m, info.quality or 1, bag, slot),
        itemID = info.itemID,
        count = info.stackCount or 1,
        quality = info.quality or 1,
        classRank = ns.SortRank(info.itemID, m.classID, m.name, m.subClassID),
        subClassID = m.subClassID,
        name = m.name,
        maxStack = m.maxStack,
        isReagent = m.isReagent,
        ilvl = m.ilvl,
        reqLevel = m.reqLevel,
        kind = ns.StockKind(info.itemID, m.classID, m.name, m.subClassID),
        classID = m.classID,
        equipLoc = m.equipLoc,
        price = m.price,
        bound = info.isBound and true or false,
        camping = ns.ItemCategory(info.itemID, m.classID, m.name, m.subClassID) == "camping",
        isQuest = m.classID == 12,
        slotRank = m.slotRank,
    }
    if e.cats.quest then e.isQuest = true end
    if facts then ns.AddFacts(e, bag, slot, info.hyperlink) end
    return e
end
ns.ReadSlot = ReadSlot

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
    local done = run.onDone
    if run.moves == 0 then
        ns.Print(run.scope == "bank" and "your bank is already in order." or "your bags are already in order.")
    else
        ns.Print(string.format("sorted: %d moves in %.1f seconds.", run.moves, GetTime() - run.start))
    end
    Stop()
    if done then done() end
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
            ns.layout = run.layout
            local two = ns.SortPreset() == "bagbuddy"
            for i, s in ipairs(g.slots) do g.cur[i] = ReadSlot(s.bag, s.slot, two) end
            if two then
                ns.MarkMine(g.cur, #g.slots, ns.MineContext())
                for _, e in pairs(g.cur) do
                    if e then
                        e.sell = ns.SellKind(e)
                        -- sell run: auction items from the top, the rest of what is not yours from the bottom
                        if run.layout == "sell" then
                            e.classRank = e.sell == "ah" and 0 or e.classRank + 1
                            e.notMine = e.sell == "vendor" and e.notMine
                        end
                    end
                end
            end
            g.ops = ns.PlanSort(g.cur, #g.slots, g.pos)
            ns.layout = nil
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
function ns.StartSort(scope, bankType, layout, onDone)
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
        scope = scope, bankType = bankType, layout = layout, onDone = onDone }
    driver:SetScript("OnUpdate", OnUpdate)
end

---------------------------------------------------------------------------
-- The game's cleanup buttons call C_Container.SortBags (and, for the bank, SortBank / SortBankBags /
-- SortAccountBankBags, whichever this client has): with another sort preset, or locked slots in
-- that place, it is ours
---------------------------------------------------------------------------

ns.On("loaded", function()
    if not C_Container then return end
    if C_Container.SortBags then
        local original = C_Container.SortBags
        C_Container.SortBags = function(...)
            if ns.SortPreset() ~= "blizzard" or ns.LockedIn(ScopeBags("bags")) > 0 then
                ns.StartSort("bags")
            else
                return original(...)
            end
        end
    end
    local function WrapBank(name, typeOf)
        local original = C_Container[name]
        if type(original) ~= "function" then return end
        C_Container[name] = function(...)
            local bankType = typeOf(...)
            if bankType ~= nil and (ns.SortPreset() ~= "blizzard" or ns.LockedIn(ns.BankBags(bankType)) > 0) then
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
