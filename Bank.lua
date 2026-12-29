--[[
Bag Buddy - at the bank: Pack Bags and the sell run (Bank Buddy's picker and button, BankBuddy.lua),
  Pack Bags  what belongs in the bank (and what you'd sell at the auction house) goes in, what your
             loadout wants comes out, as much as the free space you keep allows; then both are sorted.
  Selling    (the picker) everything to sell comes out, and only what then lacks room goes in.
  Sending    the same with what you send.
  Town run   (the widget) both at once: what you sell and what you send, but not what you left out of the run.
  Both first swap what goes in with what comes out (a full side does not stop them; with full bags
  what you only take along to sell makes way for what the loadout carries), then use empty slots,
  and go round again while anything moved. A full bank or full bags are no error: what has no room stays
  where it is, and the chat says how many, of what and why.
Items move into empty slots, onto a stack of the same item or by checked swaps, never sold or deleted. What
Bag Buddy has no rule for ("Leave where it is") is never moved, except that Selling parks it in the
bank and the next pack brings it back (owner, 0.1.340).
]]

local ADDON, ns = ...

local STEP = 0.05      -- seconds between two looks at the moves under way
local TIMEOUT = 4      -- seconds to wait for a locked item
-- (owner, 2026-12-20: speed) moves sent together: each is checked on its own, they share no slot, and the next ones go
-- only when every one of these is confirmed. As the sort does, the server is waited for once a batch, not once a move
local BATCH = 12

-- (owner, 0.1.276) what you send waits in the bank; the send run takes it out
-- (owner, 2026-12-29: one town run, one unpack) "town" takes out what you sell and what you send
local PHASES = { pack = { "deposit", "take" }, sell = { "clear", "fetch" }, mail = { "keep", "post" }, town = { "empty", "gather" } }
-- (2026-12-29: a full bank took no cloth though a half stack of it lay there, and Selling put things away for room that
-- the sort then made anyway) where room is short, partial stacks are put together first;
-- (0.1.264: a sell run with a full bank banked only a few things, then took the items to sell out
-- and left bank slots empty) then what can swap places directly (a full side does not matter),
-- then each way into empty slots; the round again while anything moved
local STEPS = { "stack", "swap", 1, 2 }
local ROUNDS = 12   -- (each round moves something for good; this only keeps a mistake from going round for ever)

-- (owner, 0.1.340) what Selling put away from the bags that Bag Buddy otherwise leaves where it is:
-- Exact stack identities are kept per character; old item-ID-only records are not sufficient.
function ns.Parked()
    local db = ns.db
    db.parked = db.parked or {}
    local key = ns.CharKey()
    db.parked[key] = db.parked[key] or {}
    return db.parked[key]
end

-- the parked stacks as they are, without making the saved table (the planners only read them)
local NO_PARKED = {}
local function ParkedView()
    local all = ns.db.parked
    return all and all[ns.CharKey()] or NO_PARKED
end

local function Moved(e, identity, action)
    if e.place ~= "stay" then return end
    local parked = ns.Parked()
    if not e.inBank and (action == "sell" or action == "town") then
        parked[identity.guid] = { link = identity.link, count = identity.count }
    elseif e.inBank and e.parked then
        parked[identity.guid] = nil
    end
end

-- whether this slot holds a parked stack exactly as Selling put it away (a sort leaves it alone: a merge
-- or a redistribution would change the stack the next pack looks for, Sort.lua)
function ns.IsParkedStack(bag, slot)
    local records = ParkedView()
    if next(records) == nil then return false end
    local identity = ns.SlotIdentity(bag, slot)
    local record = type(identity) == "table" and records[identity.guid]
    return record and record.link == identity.link and record.count == identity.count or false
end

-- (read-only, /bab parked) every stack Selling put away and where it is now. where: "bank" = the exact
-- stack lies in an open bank, "bags" = in your bags, "changed" = a stack with that identity lies in a bank
-- but as another count or variant, "gone" = in neither (the banks are open and read), "unknown" = not in
-- your bags and a bank is closed or could not be read (unread: what could not be, nil with the bank shut)
function ns.ParkedStatus()
    local records = ParkedView()
    local list = {}
    for guid, record in pairs(records) do
        if type(guid) == "string" and type(record) == "table" then
            table.insert(list, { guid = guid, link = record.link, count = record.count })
        end
    end
    table.sort(list, function(a, b)
        if (a.link or "") ~= (b.link or "") then return (a.link or "") < (b.link or "") end
        return a.guid < b.guid
    end)
    if #list == 0 then return list end
    local found, open = {}, ns.BankOpen() and true or false
    local unread = {}
    local function Scan(bags, side)
        for _, bag in ipairs(bags) do
            for slot = 1, (C_Container.GetContainerNumSlots(bag) or 0) do
                local identity = ns.SlotIdentity(bag, slot)
                if identity == nil then
                    unread["some slots"] = true
                elseif identity and records[identity.guid] then
                    found[identity.guid] = { side = side, link = identity.link, count = identity.count }
                end
            end
        end
    end
    Scan(ns.CarriedBags(), "bags")
    if open then
        local types = Enum and Enum.BankType or {}
        for _, bankType in ipairs({ types.Character, types.Account }) do
            if bankType ~= nil then
                local bags, complete = ns.BankBags(bankType)
                if ns.CanViewBank(bankType) and complete then
                    Scan(bags, "bank")
                else
                    unread[bankType == types.Account and "the warband bank" or "the character bank"] = true
                end
            end
        end
    end
    local names = {}
    for _, name in ipairs({ "the character bank", "the warband bank", "some slots" }) do
        if unread[name] then table.insert(names, name) end
    end
    for _, r in ipairs(list) do
        local at = found[r.guid]
        if at then
            local exact = at.link == r.link and at.count == r.count
            r.where = (at.side == "bags" or exact) and at.side or "changed"
            r.nowCount = at.count
        elseif open and #names == 0 then
            r.where = "gone"
        else
            r.where, r.unread = "unknown", open and names or nil
        end
    end
    return list
end

-- /bab parked: the same, in the chat (reads only, moves nothing)
local PARKED_WHERE = {
    bank = "in the bank, as parked.",
    bags = "in your bags.",
    gone = "in neither your bags nor the open banks.",
    unknown = "not in your bags; open the bank to look in it.",
}
function ns.PrintParked()
    local list = ns.ParkedStatus()
    if #list == 0 then
        ns.Print("no stack is parked.")
        return
    end
    ns.Print(string.format("%d parked %s (Selling put %s away; a pack brings back each one that is as it was):",
        #list, #list == 1 and "stack" or "stacks", #list == 1 and "it" or "them"))
    local stuck
    for _, r in ipairs(list) do
        local where = PARKED_WHERE[r.where]
        if r.where == "changed" then
            where = string.format("in the bank, but now x%d: a pack cannot return it.", r.nowCount or 0)
        elseif r.unread then
            where = "not in your bags or the places that could be read (not read: " .. table.concat(r.unread, ", ") .. ")."
        end
        if r.where ~= "bank" and r.where ~= "bags" then stuck = true end
        DEFAULT_CHAT_FRAME:AddMessage(string.format("  %s x%d: %s", r.link or "?", r.count or 1, where))
    end
    if stuck then
        ns.Print("a stack that is changed or missing stops every pack; /bab forgetparked ends the tracking of all of them (it moves nothing).")
    end
end

-- a run (Selling or Sending) instead of a loadout's pack: the one clicked last, this visit only
-- (Bank Buddy's options)
local selling = false

---------------------------------------------------------------------------
-- The plan of one phase (pure). items: entries decided together (ns.Decide) with inBank set;
-- room = { bags = empty bag slots, bank = empty bank slots, keepFree = bag slots to leave empty }.
-- Returns the entries to move, each to the other side.
-- What you'd sell to a vendor or throw away never goes into the bank: every pack takes it along as far as it
-- fits, after what the loadout carries, because you can get rid of it on the way.
---------------------------------------------------------------------------
-- which of your things a phase takes along (pure). leave: what the player left out of the town run, { auction, vendor, mail = true }
local function Wanted(phase, e, leave)
    if phase == "clear" or phase == "fetch" then return e.place == "sell" end
    if phase == "keep" or phase == "post" then return e.place == "send" end
    local kind = e.place == "send" and "mail" or e.place == "sell" and (e.sellTo == "ah" and "auction" or "vendor") or nil
    return kind ~= nil and not (leave and leave[kind])
end

function ns.PlanPack(phase, items, room)
    local function Rubbish(e) return e.place == "sell" and e.sellTo ~= "ah" end
    local list = {}
    for _, e in ipairs(items) do
        local go
        if phase == "deposit" then
            -- (owner, 0.1.348: what you send and already carry goes at the next mailbox, not into the bank)
            -- (owner, 2026-12-18: what a vendor takes never goes into the bank by plan, in no loadout; only auction items do)
            go = not e.inBank and (e.place == "bank" or e.sellTo == "ah")
        elseif phase == "keep" then
            -- (the send run makes room as Pack Bags does, without banking what is to be sent)
            go = not e.inBank and (e.place == "bank" or e.sellTo == "ah")
        elseif phase == "post" then
            go = e.inBank and e.place == "send"
        elseif phase == "take" then
            go = e.inBank and (e.place == "bags" or (Rubbish(e) and not room.needOnly) or (e.place == "stay" and e.parked))
        elseif phase == "clear" then
            -- (owner, 0.1.340) Selling empties the bags of everything not sold, "Leave where it is"
            -- too; those are parked and the next pack takes them back out
            go = not e.inBank and (e.place == "bags" or e.place == "bank" or e.place == "stay")
        elseif phase == "empty" then
            -- (auction things left out of the run wait in the bank, as after any pack)
            go = not e.inBank and (e.place == "bags" or e.place == "bank" or e.place == "stay"
                or (e.sellTo == "ah" and not Wanted(phase, e, items.leave)))
        elseif phase == "fetch" or phase == "gather" then
            go = e.inBank and Wanted(phase, e, items.leave)
        end
        if go and not e.refused and not e.decisionOnly then table.insert(list, e) end
    end
    -- what matters most first: the loadout's groups in order; for a sell run, auction items first
    table.sort(list, function(a, b)
        if (phase == "fetch" or phase == "gather") and (a.sellTo == "ah") ~= (b.sellTo == "ah") then return a.sellTo == "ah" end
        -- what the loadout carries comes out before what you only take along to get rid of
        if phase == "take" and Rubbish(a) ~= Rubbish(b) then return Rubbish(b) end
        local x, y = ns.GROUP[a.group].index, ns.GROUP[b.group].index
        if x ~= y then return x < y end
        return (a.order or 0) < (b.order or 0)
    end)
    -- (owner, 2026-12-19: Selling takes out everything to sell and you can go on questing at once: what you carry goes into the
    -- bank only when it would not fit, the least important first. Owner, 2026-12-25: what belongs in the bank goes there
    -- anyway, as its bank mark says)
    -- (Sending the same with what you send, a town run with both)
    if phase == "clear" or phase == "keep" or phase == "empty" then
        -- (nor does one stack of an item make way for another of the same: that changes nothing, and could go on for ever)
        local fetch, fetched = 0, {}
        for _, e in ipairs(items) do
            if e.inBank and Wanted(phase, e, items.leave) and not e.refused and not e.decisionOnly then
                fetch = fetch + 1
                if e.itemID then fetched[e.itemID] = true end
            end
        end
        local belongs, carried = {}, {}
        for _, e in ipairs(list) do
            if e.place == "bank" or (phase == "empty" and e.sellTo == "ah") then table.insert(belongs, e)
            elseif not (e.itemID and fetched[e.itemID]) then table.insert(carried, e) end
        end
        local shortage = math.max(0, fetch - room.bags - #belongs)
        for i = math.max(1, #carried - shortage + 1), #carried do table.insert(belongs, carried[i]) end
        list = belongs
    end
    local free = (phase == "take" and room.bags - room.keepFree)
        or ((phase == "fetch" or phase == "post" or phase == "gather") and room.bags) or room.bank
    local moves = {}
    for i = 1, math.max(0, math.min(free, #list)) do moves[i] = list[i] end
    return moves
end

-- the pairs that swap places (pure): what goes into the bank with what comes out of it, the most
-- important of each first; only items in plain bags (a bank item may not fit a special one)
-- (needOnly: what a pack must move, not the vendor items it fills the rest of the bags with, from the back, as far as they fit)
local ENDLESS = { bags = math.huge, bank = math.huge, keepFree = 0, needOnly = true }
local EVERY = { bags = math.huge, bank = math.huge, keepFree = 0 }   -- (those vendor items too)
-- free: the empty bag slots there are to use (those beyond what is kept free); given, what you only take along makes way only for
-- what does not fit in them (owner, 2026-12-18: one herb back in the bank counted two moves, a vendor item out and the herb in,
-- with a slot free for it); nil: as before, every one
-- bankFree: the empty bank slots; given, what has no room in the bank changes places with what a vendor takes from there
function ns.PlanSwaps(action, items, free, bankFree)
    local phases = PHASES[action] or PHASES.pack
    local into, out = {}, {}
    -- (Selling clears only what the room it has lacks)
    local firstRoom = action ~= "pack" and { bags = math.max(0, free or 0), bank = math.huge, keepFree = 0, needOnly = true } or ENDLESS
    for _, e in ipairs(ns.PlanPack(phases[1], items, firstRoom)) do
        if e.plain ~= false then table.insert(into, e) end
    end
    for _, e in ipairs(ns.PlanPack(phases[2], items, ENDLESS)) do
        if e.plain ~= false then table.insert(out, e) end
    end
    local pairs_, used, assigned = {}, {}, {}
    local function Compatible(a, b)
        return a.itemID ~= b.itemID
    end
    local function Match(a, seen)
        for i, b in ipairs(out) do
            if not seen[i] and not assigned[i] and Compatible(a, b) then
                seen[i], assigned[i] = true, a
                return true
            end
        end
        for i, b in ipairs(out) do
            if not seen[i] and Compatible(a, b) then
                seen[i] = true
                if Match(assigned[i], seen) then
                    assigned[i] = a
                    return true
                end
            end
        end
    end
    for _, a in ipairs(into) do Match(a, {}) end
    for i, b in ipairs(out) do
        if assigned[i] then
            used[i] = true
            table.insert(pairs_, { assigned[i], b })
        end
    end
    -- Pack Bags with full bags: what you only take along to get rid of makes way for what the
    -- loadout carries, still in the bank
    if action == "pack" and #out > #into then
        local spare, going = {}, {}
        for _, e in ipairs(into) do going[e] = true end
        for _, e in ipairs(items) do
            local rubbish = e.place == "sell" and e.sellTo ~= "ah"
            if not e.inBank and rubbish and not going[e] and e.plain ~= false and not e.refused and not e.decisionOnly then
                table.insert(spare, e)
            end
        end
        local n = #pairs_
        local matched = n
        -- (what needs a place beyond the free slots)
        local allowed = free and math.max(0, (#out - matched) - math.max(0, free)) or math.huge
        for i = 1, #out do
            local wanted = out[i]
            if n - matched < allowed and not used[i] and not (wanted.place == "sell" and wanted.sellTo ~= "ah") then
                for j = #spare, 1, -1 do
                    if Compatible(spare[j], wanted) then
                        n = n + 1
                        pairs_[n] = { table.remove(spare, j), wanted }
                        break
                    end
                end
            end
        end
    end
    -- (2026-12-29) a full bank that holds things for a vendor: they never belonged there, so what does takes their place
    if action == "pack" and bankFree then
        local paired, waiting, junk = {}, {}, {}
        for _, pair in ipairs(pairs_) do paired[pair[1]], paired[pair[2]] = true, true end
        for _, e in ipairs(into) do if not paired[e] then table.insert(waiting, e) end end
        for _, e in ipairs(ns.PlanPack("take", items, EVERY)) do
            if e.place == "sell" and e.plain ~= false and not paired[e] then table.insert(junk, e) end
        end
        for i = math.max(0, bankFree) + 1, #waiting do
            for j, b in ipairs(junk) do
                if Compatible(waiting[i], b) then
                    table.insert(pairs_, { waiting[i], table.remove(junk, j) })
                    break
                end
            end
        end
    end
    return pairs_
end

-- the partial stacks to put together where something has no room (pure): { { from, onto, amount }, ... }, no slot in two of
-- them. First what is to go to the other side, onto a stack of it that stays there and takes all of it (its slot is free then,
-- and none is needed over there); then two stacks of the same side, the smaller onto the bigger, as the sort does.
-- Never a parked stack, nor the bags the game is told to leave alone; what Bag Buddy leaves where it is changes no side
function ns.PlanStacks(action, items)
    local phases = PHASES[action] or PHASES.pack
    local going = {}
    for _, phase in ipairs(phases) do
        for _, e in ipairs(ns.PlanPack(phase, items, EVERY)) do going[e] = true end
    end
    local stacks, used = {}, {}
    local function Size(e) return e.f and e.f.maxStack or 1 end
    local function Partial(e) return e.itemID and Size(e) > 1 and (e.count or 1) < Size(e) and not e.parked and not e.decisionOnly end
    local function Open(e) return Partial(e) and e.plain ~= false and not e.ignored end
    local function Same(a, b) return a.itemID == b.itemID and a.link == b.link end
    for _, e in ipairs(items) do
        if going[e] and Partial(e) and e.place ~= "stay" and not used[e] then
            local onto
            for _, t in ipairs(items) do
                if Open(t) and not going[t] and not used[t] and (t.inBank and true or false) ~= (e.inBank and true or false) and Same(e, t)
                    and e.count + t.count <= Size(e) and (not onto or t.count > onto.count) then onto = t end
            end
            if onto then
                used[e], used[onto] = true, true
                table.insert(stacks, { from = e, onto = onto, amount = e.count })
            end
        end
    end
    local kinds, order = {}, {}
    for _, e in ipairs(items) do
        if Open(e) and not used[e] then
            local key = (e.inBank and "bank:" or "bags:") .. tostring(e.link or e.itemID)
            if not kinds[key] then kinds[key] = {} table.insert(order, key) end
            table.insert(kinds[key], e)
        end
    end
    for _, key in ipairs(order) do
        local list = kinds[key]
        for i, e in ipairs(list) do used[e] = i end
        table.sort(list, function(a, b)
            if a.count ~= b.count then return a.count < b.count end
            return used[a] < used[b]
        end)
        local low, high = 1, #list
        while low < high do
            local from, onto = list[low], list[high]
            table.insert(stacks, { from = from, onto = onto, amount = math.min(from.count, Size(onto) - onto.count) })
            low, high = low + 1, high - 1
        end
    end
    return stacks
end

---------------------------------------------------------------------------
-- Reading and moving
---------------------------------------------------------------------------

-- every item of the bags and of this bank, decided together (for a loadout: the current one unless asked),
-- and the empty slots of both sides
-- remembered (owner, 2026-12-18: the numbers on the pack options away from the bank were not the ones at it): the bank as you last
-- saw it stands in for the open one, its stacks where they were and as many empty slots as it had, and everything else is
-- read and decided exactly as at the bank, so the same plan comes out of it; read only, nothing is moved by it
local function Read(bankType, mode, remembered)
    local entries, status = ns.DecisionEntries()
    if remembered then
        local mine = {}
        for _, e in ipairs(entries) do
            if e.decisionBankType == nil or e.decisionBankType == bankType then table.insert(mine, e) end
        end
        entries = mine
    elseif not status[bankType] then
        error("the active bank could not be read completely")
    end
    local empty = { [false] = {}, [true] = {} }
    local total, bySlot = 0, {}
    for _, e in ipairs(entries) do
        if not e.decisionBankType or e.bankLive then bySlot[e.bag .. ":" .. e.slot] = e end
        e.inBank = e.decisionBankType ~= nil
        e.decisionOnly = e.inBank and (not e.bankLive or e.decisionBankType ~= bankType) or nil
        if remembered then
            e.decisionOnly = nil   -- (the remembered stacks stand in for slots)
            if e.inBank then e.plain = true end
        end
    end
    local sides = { { false, ns.CarriedBags() }, { true, not remembered and ns.BankBags(bankType) or {} } }
    if remembered then
        local free = ns.BankFree and ns.BankFree()
        for i = 1, free and free.free or 0 do table.insert(empty[true], { bag = -100, slot = i }) end
    end
    for _, side in ipairs(sides) do
        local bank, bags = side[1], side[2]
        for _, bag in ipairs(bags) do
            local size = C_Container.GetContainerNumSlots(bag)
            if type(size) ~= "number" or size < 0 then
                error(string.format("a bag's capacity could not be read (bag %s)", tostring(bag)))
            end
            -- (owner, 2026-12-18: "a bag's capacity or family could not be read" at the start of a pack) a bag slot with
            -- no bag in it has no slots and gives no family; the sort skips it the same way
            local family = 0
            if size > 0 then
                local _, kind = C_Container.GetContainerNumFreeSlots(bag)
                if type(kind) ~= "number" then
                    error(string.format("a bag's family could not be read (bag %s, %d slots)", tostring(bag), size))
                end
                family = kind
            end
            -- quivers, herb bags, the reagent bag: nothing is put into them here
            local plain = family == 0 and (bank or bag <= (NUM_BAG_SLOTS or 4))
            local ignored = size > 0 and ns.AutoSortDisabled(bag) and true or nil
            if not bank and plain then total = total + size end
            for slot = 1, size do
                do
                    local e = bySlot[bag .. ":" .. slot]
                    if e then
                        e.inBank = bank
                        e.plain = plain
                        e.ignored = ignored
                    elseif plain then
                        table.insert(empty[bank], { bag = bag, slot = slot })
                    end
                end
            end
        end
    end
    ns.Decide(entries, ns.Context(mode))
    local parked = ParkedView()
    local hasParked = next(parked) ~= nil
    for _, e in ipairs(entries) do
        local identity
        if hasParked and e.inBank and not e.decisionOnly and not remembered then
            identity = ns.SlotIdentity(e.bag, e.slot)
            if not identity then error("a bank item's identity could not be verified") end
        end
        local saved = identity and parked[identity.guid]
        e.parked = saved and saved.link == identity.link and saved.count == identity.count or nil
        e.parkedGUID = e.parked and identity.guid or nil
        -- a parked stack that lies in your bags: it was taken out, so it is not parked any more
        e.parkedHeld = nil
        if hasParked and not e.inBank then
            local held = ns.SlotIdentity(e.bag, e.slot)
            if type(held) == "table" and parked[held.guid] then e.parkedHeld = held.guid end
        end
    end
    -- the warband bank takes only items that are not bound to you
    for _, e in ipairs(entries) do
        if not e.inBank then
            if C_Bank and C_Bank.IsItemAllowedInBankType and ItemLocation and ItemLocation.CreateFromBagAndSlot then
                local ok, allowed = pcall(function()
                    return C_Bank.IsItemAllowedInBankType(bankType,
                        ItemLocation:CreateFromBagAndSlot(e.bag, e.slot))
                end)
                -- (away from the bank the game may not answer: that is not a refusal)
                e.refused = (remembered and ok and allowed == false) or (not remembered and (not ok or allowed ~= true)) or nil
            else
                e.refused = true
            end
        end
    end
    return entries, empty, total
end

-- the empty bag slots a run may fill: a pack keeps some free for what you find; Selling and Sending use them all (2026-12-29:
-- they swapped by the pack's count, and Selling put things into the bank beside two empty bag slots)
local function Usable(action, room)
    return room.bags - (action == "pack" and room.keepFree or 0)
end

-- is there less room than a run has things to move: only then are stacks put together first
local function Short(action, entries, room)
    local phases = PHASES[action]
    local into, out = #ns.PlanPack(phases[1], entries, EVERY), #ns.PlanPack(phases[2], entries, EVERY)
    return into > room.bank or out > Usable(action, room)
end

-- what a run would still move had it the room: the items of its first way (into the bank), of its second, and those the bank
-- does not take
local function Remaining(entries, action)
    local refused = {}
    for _, e in ipairs(entries) do
        refused[e] = e.refused
        e.refused = nil
    end
    local phases = PHASES[action]
    local first = ns.PlanPack(phases[1], entries, ENDLESS)
    local second = ns.PlanPack(phases[2], entries, ENDLESS)
    local into, barred = {}, {}
    for _, e in ipairs(first) do table.insert(refused[e] and barred or into, e) end
    for _, e in ipairs(entries) do e.refused = refused[e] end
    return into, second, barred
end

-- how many of what: "Cloth 3, Herbs 2, Gems 1 and more"
local function Words(list)
    local by, order = {}, {}
    for _, e in ipairs(list) do
        local g = ns.GROUP[e.group]
        local label = g and (g.short or g.label) or tostring(e.group)
        if not by[label] then by[label] = 0; table.insert(order, label) end
        by[label] = by[label] + 1
    end
    table.sort(order, function(a, b) if by[a] ~= by[b] then return by[a] > by[b] end return a < b end)
    local out = {}
    for i = 1, math.min(3, #order) do out[i] = order[i] .. " " .. by[order[i]] end
    return table.concat(out, ", ") .. (#order > 3 and " and more" or "")
end

-- (pure; 2026-12-29: "no stop, no wrong number, a clear note of what stays") what a finished run left where it was, and why:
-- a line for each reason. into, out, barred: what Remaining gives; room: the empty slots there are now ({ bags, bank, keepFree })
function ns.PackLeftLines(into, out, barred, room)
    local lines = {}
    local function Add(list, where, why)
        if #list == 0 then return end
        table.insert(lines, string.format("%d %s in %s%s: %s.", #list, #list == 1 and "item stays" or "items stay", where, why, Words(list)))
    end
    Add(into, "your bags", room.bank <= 0 and ", the bank is full" or "")
    Add(barred, "your bags", ", this bank does not take " .. (#barred == 1 and "it" or "them"))
    local kept = math.min(room.bags, room.keepFree)
    Add(out, "the bank", room.bags > room.keepFree and "" or kept > 0
        and string.format(", %d bag %s free for what you find", kept, kept == 1 and "slot is kept" or "slots are kept") or ", your bags are full")
    return lines
end

-- the parked stacks a pack cannot find again (nil: none). Settled: lying in your bags already, or in the open bank as it
-- was put there (it comes back when there is room, or its rule is not "Leave where it is" any more)
local function ParkedLeft(action, entries)
    if action ~= "pack" then return nil end
    local settled = {}
    for _, e in ipairs(entries) do
        if e.parkedHeld then settled[e.parkedHeld] = true end
        -- (one that lies in the open bank as it was put there only lacks room: the next pack brings it, Remaining counts it)
        if e.parkedGUID then settled[e.parkedGUID] = true end
    end
    local left
    for guid, record in pairs(ParkedView()) do
        if type(guid) == "string" and type(record) == "table" and not settled[guid] then
            left = left or {}
            table.insert(left, { guid = guid, link = record.link, count = record.count })
        end
    end
    if left then
        table.sort(left, function(a, b)
            if (a.link or "") ~= (b.link or "") then return (a.link or "") < (b.link or "") end
            return a.guid < b.guid
        end)
    end
    return left
end

-- a record is finished once its stack is yours again (it lies in your bags) or its rule moved on (it lies in
-- the bank, but no longer under "Leave where it is": a pack puts it where the rule says)
local function ForgetEnded(action, entries)
    if action ~= "pack" then return end
    for _, e in ipairs(entries) do
        if e.parkedHeld then ns.Parked()[e.parkedHeld] = nil end
        if e.parkedGUID and e.place ~= "stay" then ns.Parked()[e.parkedGUID] = nil end
    end
end

local function ParkedMessage(left)
    local names = {}
    for i = 1, math.min(#left, 3) do
        names[i] = string.format("%s x%d", left[i].link or "?", left[i].count or 1)
    end
    return "a parked stack remains or cannot be identified: " .. table.concat(names, ", ")
        .. (#left > 3 and string.format(" and %d more", #left - 3) or "")
        .. "; check both banks (/bab parked lists them), then use /bab forgetparked if needed"
end

local run
local driver = CreateFrame("Frame")

-- (owner, 2026-12-18: while it packs the options say what is going on, step by step, and when it has
-- finished they say so for a moment) the last thing a pack or a sort ended with, for Bank Buddy's picker:
-- { ok, key, nochange, why, at }; and the pack in its sorting stages (the packing run is over by then)
local outcome, chain
function ns.NotePackOutcome(o)
    o.at = GetTime()
    outcome = o
    chain = nil
    -- (the debug export, "what the game really did") the last runs as they ended: kept over a reload
    if ns.db then
        local log = ns.db.runLog or {}
        ns.db.runLog = log
        table.insert(log, { when = time and time() or 0, ok = o.ok and true or false, key = o.key, sort = o.sort and true or nil,
            scope = o.scope, nochange = o.nochange and true or nil, moved = o.moved, why = o.why, left = o.left,
            character = ns.CharKey and ns.CharKey() or nil })
        while #log > 12 do table.remove(log, 1) end
    end
end
function ns.PackOutcome() return outcome end

-- pure (owner, 2026-12-18: "like the quest log: what is done, what is going on, what is left"): the steps
-- of a pack or a sort, each { text, state = "done" | "active" | "pending" }. kind "pack": move the items
-- (no count: a pack is over in a moment, owner 2026-12-20), sort your bags (2), sort the bank (3); kind "sort":
-- the one sort. stage "done": all done
local STEPS_TEXT = { "Calculating", "Move items", "Sort your bags", "Sort the bank" }
function ns.PackSteps(kind, stage, scope)
    if kind == "sort" then
        local sorting = scope == "bank" and STEPS_TEXT[4] or STEPS_TEXT[3]
        return {
            { text = STEPS_TEXT[1], state = (stage == "done" or stage ~= 1) and "done" or "active" },
            { text = sorting, state = (stage == "done" and "done") or (stage == 1 and "pending") or "active" },
        }
    end
    local list = {}
    for i, text in ipairs(STEPS_TEXT) do
        local state = (stage == "done" and "done") or (i < stage and "done") or (i == stage and "active") or "pending"
        list[i] = { text = text, state = state }
    end
    return list
end

-- what is going on, or nil: { key = a loadout, "sell" or "mail", kind = "pack" | "sort", steps }
function ns.PackStatus()
    -- (the gaps between the stages are synchronous, so a chain with nothing running for a second is dead)
    if chain and not run and not ns.IsSorting() and GetTime() - chain.at > 1 then chain = nil end
    if run then
        return { key = run.action == "pack" and run.mode or run.action, kind = "pack",
            steps = ns.PackSteps("pack", run.estimate == nil and 1 or 2) }
    end
    if chain then
        return { key = chain.key, kind = "pack", steps = ns.PackSteps("pack", chain.stage) }
    end
    if not ns.IsSorting() then return nil end
    return { key = ns.LoadoutMode(), kind = "sort",
        steps = ns.PackSteps("sort", ns.SortPlanning and ns.SortPlanning() and 1 or 2, ns.SortScope and ns.SortScope()) }
end

local function Stop(why)
    local old = run
    run = nil
    local stopped, err = pcall(driver.SetScript, driver, "OnUpdate", nil)
    if old then ns.ReleaseInventoryAction(old.actionToken) end
    if not stopped then
        ns.Print("the packing update could not be stopped; check your inventory.")
        if geterrorhandler then pcall(geterrorhandler(), err) end
    end
    if why then
        chain = nil
        ns.Print("packing stopped: " .. why)
        ns.NotePackOutcome({ ok = false, why = why, key = old and (old.action == "pack" and old.mode or old.action) })
    end
end

-- (owner, 0.1.326) what your bags were last packed for: a loadout, "sell", "mail" or "town". The widget warns
-- when you leave town with them packed for Crafting, Selling, Sending or a town run
function ns.PackedFor()
    local t = ns.db and ns.db.packedFor
    return t and t[ns.CharKey()]
end

-- (owner, 2026-12-18) the option Bank Buddy marks: the one picked or packed last, whatever has been moved since.
-- Whether it is in order (yellow) or has moves left (green) is told by the count, not by this
function ns.PackedLast()
    local last = ns.db.packedLast
    return last and last[ns.CharKey()] or nil
end

local function KeepLast(key)
    ns.db.packedLast = ns.db.packedLast or {}
    ns.db.packedLast[ns.CharKey()] = key
end

local function Done()
    local action, bankType, out, back, leave = run.action, run.bankType, run.out, run.back, run.leave
    local mode, owner = run.mode, ns.CharKey()
    local entries, empty, total = Read(bankType)
    entries.leave = run.leave
    -- (a full bank or full bags stop nothing: all that had room has gone, the rest is said when all is done)
    local into, back_, barred = Remaining(entries, action)
    local noRoom = #into + #back_   -- (what this bank does not take lacks no room: only the chat line says it)
    local notes = ns.PackLeftLines(into, back_, barred,
        { bags = #empty[false], bank = #empty[true], keepFree = math.ceil(total * ns.FreePercent(mode) / 100) })
    ForgetEnded(action, entries)
    local left = ParkedLeft(action, entries)
    if left then return Stop(ParkedMessage(left)) end
    -- (the chain first: Stop() lets go of the inventory, and the picker looks at once; it must not see a gap)
    local key = action == "pack" and mode or action
    local moved = out + back
    chain = { key = key, stage = 3, moved = moved, at = GetTime() }
    local first = moved
    Stop()
    local function Complete()
        moved = moved + (ns.sortMoves or 0)
        chain = nil
        ns.NotePackOutcome({ ok = true, key = key, nochange = moved == 0, moved = first, left = noRoom > 0 and noRoom or nil })
        ns.db.packedFor = ns.db.packedFor or {}
        ns.db.packedFor[owner] = action == "pack" and mode or action
        ns.RememberBank()
        KeepLast(key)
        if ns.NoteTownPack then ns.NoteTownPack(key, leave) end
        ns.Fire("placesChanged")
        if out + back > 0 then
            ns.Print(string.format("%d into the bank, %d into your bags.", out, back))
        end
        for _, line in ipairs(notes) do ns.Print(line) end
        if action == "mail" then
            ns.Print("Sending: what you send is in your bags. At a mailbox, use Fill letter.")
        elseif action == "sell" then
            ns.Print("Selling: what you sell is at the back of your bags, the useful things in front. Pack Bags when you come back.")
        elseif action == "town" then
            ns.Print("Town run: what you sell and send is in your bags, the useful things in front. The list by your bags says what is next.")
        end
    end
    ns.StartSort("bags", nil, function()
        moved = moved + (ns.sortMoves or 0)
        if chain then chain.stage, chain.at = 4, GetTime() end
        ns.StartSort("bank", bankType, Complete, true, bankType, mode)
    end, true, bankType, mode)
end

-- the bank Pack Bags works with: the open one, when it can be read and used
local function ActiveBank()
    local bankType = ns.ActiveBankType()
    local _, complete = ns.BankBags(bankType)
    if bankType == nil or not complete or not ns.CanViewBank(bankType) or not ns.CanUseBank(bankType)
        or not ns.BankDecisionSignature() then error("the active bank is not available") end
    return bankType
end

-- a pack or a run, planned and not run: round after round as the real one goes (stacks where room is short, swaps, the
-- first phase, the second with the first's items on their new side), until nothing moves any more. `moves` lists the first round's
-- in order with the side each leaves (what the debug export shows); `before` keeps what the planners read of each entry as it
-- was (the planning flips inBank); the entries end where the run would leave them
local PLAN_READS = { "bag", "slot", "itemID", "count", "group", "place", "sellTo", "discard", "active", "parked",
    "plain", "refused", "decisionOnly", "inBank", "order" }
local function PlanRound(action, mode, bankType, remembered, leave)
    local entries, empty, total = Read(bankType, mode, remembered)
    entries.leave = leave
    local before = {}
    for i, e in ipairs(entries) do
        local row = {}
        for _, k in ipairs(PLAN_READS) do row[k] = e[k] end
        before[i] = row
    end
    local percent = ns.FreePercent(mode)
    local room = { bags = #empty[false], bank = #empty[true], keepFree = math.ceil(total * percent / 100) }
    local phases = PHASES[action]
    local moves = {}
    -- (owner, 2026-12-18: "the number is how many items you carry that belong in the bank and how many are in the bank that belong with
    -- you: how critical a bank trip is") the items out of place for this run, before anything is planned to move: not the moves
    -- (a swap is two, a stack may be split)
    local misBank = #ns.PlanPack(phases[1], entries, action ~= "pack" and { bags = room.bags, bank = math.huge, keepFree = 0, needOnly = true } or ENDLESS)     -- (the first phase puts yours into the bank)
    local misBags = #ns.PlanPack(phases[2], entries, ENDLESS)     -- (the second brings the bank's to you)
    local free = { bags = room.bags, bank = room.bank, keepFree = room.keepFree }
    local after, listing, count = nil, true, 0
    local function Move(e, step, pair)
        count = count + 1
        if listing then
            table.insert(moves, { step = step, pair = pair, bag = e.bag, slot = e.slot, itemID = e.itemID, count = e.count,
                group = e.group, place = e.place, sellTo = e.sellTo, fromBank = e.inBank and true or false })
        end
    end
    local function Cross(e, into)
        -- (a slot of a herb bag or a quiver is no room for just anything; the one it goes to is an ordinary one)
        if e.plain ~= false then free[e.inBank and "bank" or "bags"] = free[e.inBank and "bank" or "bags"] + 1 end
        e.inBank = not e.inBank
        if into ~= false then free[e.inBank and "bank" or "bags"] = free[e.inBank and "bank" or "bags"] - 1 end
        e.plain = true
    end
    -- one lot of stacks put together: whether there was any
    local function Stack()
        local stacks = Short(action, entries, free) and ns.PlanStacks(action, entries) or {}
        for _, s in ipairs(stacks) do
            Move(s.from, "stack")
            s.onto.count, s.from.count = s.onto.count + s.amount, s.from.count - s.amount
            if s.from.count <= 0 then
                -- (its slot is free, and what was in it is part of the other stack now)
                if (s.from.inBank and true or false) ~= (s.onto.inBank and true or false) then
                    Cross(s.from, false)
                elseif s.from.plain ~= false then
                    local side = s.from.inBank and "bank" or "bags"
                    free[side] = free[side] + 1
                end
                s.from.decisionOnly = true
            end
        end
        -- (the lists count stacks, so the run, which decides again after each step, may find one more or one less that belongs with
        -- you; deciding again here too made each number three times as slow for that one in a hundred)
        return #stacks > 0
    end
    for _ = 1, ROUNDS do
        count = 0
        local lots = 0
        while lots < ROUNDS and Stack() do lots = lots + 1 end
        for n, pair in ipairs(ns.PlanSwaps(action, entries, Usable(action, free), free.bank)) do
            for _, e in ipairs(pair) do
                Move(e, "swap", n)
                Cross(e)
            end
        end
        local bagsThen, bankThen, toBank = free.bags, free.bank, 0
        for _, e in ipairs(ns.PlanPack(phases[1], entries, free)) do
            Move(e, phases[1])
            toBank = toBank + 1
            Cross(e)
        end
        after = after or { bags = bagsThen + toBank, bank = bankThen - toBank, keepFree = room.keepFree }
        for _, e in ipairs(ns.PlanPack(phases[2], entries, free)) do
            Move(e, phases[2])
            Cross(e)
        end
        listing = false
        if count == 0 then break end
    end
    local into, back, barred = Remaining(entries, action)
    local remaining = #into + #back + #barred > 0 or (not remembered and ParkedLeft(action, entries) ~= nil)
    local toBank, toBags = math.max(0, misBank - #into), math.max(0, misBags - #back)
    return { action = action, mode = mode, bankType = bankType, phases = phases, before = before, room = room,
        bagSlots = total, freePercent = percent, after = after, moves = moves, remaining = remaining,
        misplaced = toBank + toBags, toBank = toBank, toBags = toBags, stuck = #into + #back }, entries
end

-- (the debug export) the same first round for any run and loadout: action "pack", "sell", "mail" or "town" (leave: what is
-- left out of it). Read only. Returns the plan, or nil and why (the bank closed or not readable)
function ns.PackPlan(action, mode, leave)
    if not PHASES[action] then return nil, "no such run" end
    if not ns.BankOpen() then
        return nil, "The bank is not open: a pack is planned from the bank's slots as they are then."
    end
    local ok, plan = pcall(function() return (PlanRound(action, mode or ns.LoadoutMode(), ActiveBank(), nil, leave)) end)
    if not ok then return nil, tostring(plan) end
    return plan
end

-- the items out of place for one option ("quest" ... "sell", "mail"; yours that belong in the bank plus the bank's that
-- belong with you) that a click would put right: how many, how many each way { toBank, toBags, stuck = and how many more have
-- no room }, and whether from the bank as you last saw it. nil
-- while something runs, or when it cannot be told. (One option a call: each is a whole plan, and all five in one frame
-- were a hitch.)
function ns.PackMoveCount(key)
    if run then return nil end
    local action = (key == "sell" or key == "mail") and key or "pack"
    local mode = action == "pack" and key or ns.LoadoutMode()
    local plan
    if ns.BankOpen() then
        plan = ns.PackPlan(action, mode)
    else
        -- (the same plan from the bank as you last saw it; parked stacks are not known then, so Selling can read a little low)
        local character = Enum and Enum.BankType and Enum.BankType.Character
        if character ~= nil and ns.db.bank and ns.db.bank[ns.CharKey()] then
            local ok, result = pcall(PlanRound, action, mode, character, true)
            plan = ok and result or nil
        end
    end
    if not plan then return nil end
    return plan.misplaced, { toBank = plan.toBank, toBags = plan.toBags, stuck = plan.stuck }, not ns.BankOpen()
end

-- the slots whose items that option's pack has you carry (as the run would leave them; lit under the mouse). Not all that merely
-- stays in your bags (owner, 2026-12-26: throw-aways and what is meant for the bank lit too): for a loadout what its
-- lists put with you, for Selling what you sell, for Sending what you send:
-- { ["bag:slot"] = true }, from the bank as you last saw it when it is shut; nil when it cannot be told
function ns.PackKeeps(key)
    if run or ns.IsSorting() then return nil end
    local action = (key == "sell" or key == "mail") and key or "pack"
    local mode = action == "pack" and key or ns.LoadoutMode()
    local bankType, remembered = nil, not ns.BankOpen()
    if remembered then
        local character = Enum and Enum.BankType and Enum.BankType.Character
        if character == nil or not (ns.db.bank and ns.db.bank[ns.CharKey()]) then return nil end
        bankType = character
    end
    -- (a bank that cannot be read just now: nothing is lit)
    local ok, plan, entries = pcall(function() return PlanRound(action, mode, bankType or ActiveBank(), remembered) end)
    if not ok or not plan then return nil end
    local keeps = {}
    local wanted = key == "sell" and "sell" or key == "mail" and "send" or "bags"
    for _, e in ipairs(entries) do
        if not e.inBank and e.place == wanted and not e.discard and e.bag and e.slot then keeps[e.bag .. ":" .. e.slot] = true end
    end
    return keeps
end

local function CaptureInventory()
    local inventory, bankBags = {}, {}
    local sides = { { ns.CarriedBags(), false } }
    local types = Enum and Enum.BankType or {}
    for _, t in ipairs({ types.Character, types.Account }) do
        if ns.CanViewBank(t) then
            local bags, complete = ns.BankBags(t)
            if complete then table.insert(sides, { bags, true }) end
        end
    end
    for _, side in ipairs(sides) do
        for _, bag in ipairs(side[1]) do
            if inventory[bag] then return nil end
            inventory[bag] = {}
            if side[2] then bankBags[bag] = true end
            for slot = 1, (C_Container.GetContainerNumSlots(bag) or 0) do
                local identity = ns.SlotIdentity(bag, slot)
                if identity == nil then return nil end
                inventory[bag][slot] = identity
            end
        end
    end
    return inventory, bankBags
end

local function Plan()
    local step = STEPS[run.phase]
    if not step then
        -- the round again while it still moved something (what freed a slot on one side)
        if run.moves > 0 and run.round < ROUNDS then
            run.round, run.phase, run.moves = run.round + 1, 1, 0
            step = STEPS[1]
        else
            return Done()
        end
    end
    local entries, empty, total = Read(run.bankType)
    entries.leave = run.leave
    local room = { bags = #empty[false], bank = #empty[true], keepFree = math.ceil(total * ns.FreePercent() / 100) }
    run.queue = {}
    if step == "stack" then
        local stacks = Short(run.action, entries, room) and ns.PlanStacks(run.action, entries) or {}
        for _, s in ipairs(stacks) do
            table.insert(run.queue, { from = s.from, to = { bag = s.onto.bag, slot = s.onto.slot }, onto = s.onto, amount = s.amount,
                toBank = s.onto.inBank })
        end
        -- (nothing to put together, or room enough: the next step at once; else again, until there is nothing left to)
        if #stacks > 0 and (run.lots or 0) < ROUNDS then
            run.lots, run.phase = (run.lots or 0) + 1, run.phase - 1
        else
            run.queue, run.lots, run.phase = {}, nil, run.phase + 1
            step = STEPS[run.phase]
        end
    end
    if step == "swap" then
        for _, pair in ipairs(ns.PlanSwaps(run.action, entries, Usable(run.action, room), room.bank)) do
            local a, b = pair[1], pair[2]
            table.insert(run.queue, { from = a, to = { bag = b.bag, slot = b.slot }, with = b, toBank = b.inBank })
        end
    elseif step ~= "stack" then
        local moves = ns.PlanPack(PHASES[run.action][step], entries, room)
        for _, e in ipairs(moves) do
            local to = table.remove(empty[not e.inBank], 1)
            if not to then break end
            table.insert(run.queue, { from = e, to = to, toBank = not e.inBank })
        end
    end
    run.inventory, run.bankBags = nil, nil
    if #run.queue > 0 then
        run.inventory, run.bankBags = CaptureInventory()
        if not run.inventory then return Stop("the inventory could not be verified") end
    end
    run.dirty = {}
    for _, move in ipairs(run.queue) do
        move.source = run.inventory[move.from.bag][move.from.slot]
        move.target = run.inventory[move.to.bag][move.to.slot]
        local filled = move.with or move.onto
        if not move.source or move.target == nil or (filled and not move.target) or (not filled and move.target ~= false) then
            return Stop("an item or destination could not be verified")
        end
        -- what the two slots hold once it has arrived
        move.afterFrom, move.afterTo = move.with and move.target or false, move.source
        if move.onto then
            local a, b = move.source, move.target
            if a.link ~= b.link or a.count < move.amount then return Stop("two stacks could not be verified") end
            move.afterFrom = a.count > move.amount and { itemID = a.itemID, link = a.link, guid = a.guid, count = a.count - move.amount } or false
            move.afterTo = { itemID = b.itemID, link = b.link, guid = b.guid, count = b.count + move.amount }
        end
    end
    run.nextMove = 1
end

-- one of the moves under way: whether it has arrived, and then what it changes
local function Arrived(move)
    local source = C_Container.GetContainerItemInfo(move.from.bag, move.from.slot)
    local target = C_Container.GetContainerItemInfo(move.to.bag, move.to.slot)
    if (source and source.isLocked) or (target and target.isLocked) then return false end
    if not ns.SameSlot(move.afterFrom, move.from.bag, move.from.slot)
        or not ns.SameSlot(move.afterTo, move.to.bag, move.to.slot) then return false end
    local e = move.from
    -- (two stacks of one side put together: nothing went anywhere)
    local crossed = (e.inBank and true or false) ~= (move.toBank and true or false)
    if crossed then Moved(e, move.source, run.action) end
    if not crossed then
        run.stacked = (run.stacked or 0) + 1
    elseif move.with then
        Moved(move.with, move.target, run.action)
        run.out, run.back = run.out + 1, run.back + 1
    elseif e.inBank then
        run.back = run.back + 1
    else
        run.out = run.out + 1
    end
    run.inventory[move.from.bag][move.from.slot] = move.afterFrom
    run.inventory[move.to.bag][move.to.slot] = move.afterTo
    run.moves = run.moves + 1
    -- what your bags were last packed for is no longer so once a run changes them, finished or not
    if not run.voided then
        run.voided = true
        local packed = ns.db.packedFor
        if packed then packed[ns.CharKey()] = nil end
    end
    return true
end

-- the moves under way that have arrived are done; with none left, run.pending is nil
local function Confirm()
    local left = {}
    for _, move in ipairs(run.pending) do
        if not Arrived(move) then table.insert(left, move) end
    end
    if #left < #run.pending then run.locked = 0 end
    run.pending = #left > 0 and left or nil
    if run.pending then
        run.locked = (run.locked or 0) + STEP
        if run.locked > TIMEOUT then return Stop("a move could not be confirmed") end
    end
end

-- a slot as the run left it, or as a move under way will leave it
local function Unchanged(active, bag, slot, identity)
    if ns.SameSlot(identity, bag, slot) then return true end
    for _, move in ipairs(active.pending or {}) do
        if move.from.bag == bag and move.from.slot == slot then
            return ns.SameSlot(move.afterFrom, bag, slot)
        elseif move.to.bag == bag and move.to.slot == slot then
            return ns.SameSlot(move.afterTo, bag, slot)
        end
    end
    return false
end

local function OtherInventoryUnchanged(active, move)
    for bag in pairs(active.dirty) do
        if bag ~= move.from.bag and bag ~= move.to.bag then
            local slots = active.inventory[bag]
            if (C_Container.GetContainerNumSlots(bag) or 0) ~= #slots then return false end
            for slot, identity in ipairs(slots) do
                local same = Unchanged(active, bag, slot, identity)
                if run ~= active or not same then return false end
            end
            active.dirty[bag] = nil
        end
    end
    return true
end

-- one move, with everything about it checked again: true when it is under way, nil when an item is still locked (or the
-- run was stopped)
local function Send(active, move)
    local e = move.from
    local info = C_Container.GetContainerItemInfo(e.bag, e.slot)
    local other = (move.with or move.onto) and C_Container.GetContainerItemInfo(move.to.bag, move.to.slot)
    if (info and info.isLocked) or (other and other.isLocked) then
        return
    end
    local unchanged = ns.SameSlot(move.source, e.bag, e.slot) and ns.SameSlot(move.target, move.to.bag, move.to.slot)
    if run ~= active then return end
    if not unchanged then
        return Stop("an item or destination changed")
    end
    local goingIn = move.toBank and not e.inBank and e or (move.with and not move.with.inBank and move.with)
    if goingIn then
        if not (C_Bank and C_Bank.IsItemAllowedInBankType and ItemLocation and ItemLocation.CreateFromBagAndSlot) then
            return Stop("the bank's item restrictions could not be verified")
        end
        local ok, allowed = pcall(C_Bank.IsItemAllowedInBankType, run.bankType,
            ItemLocation:CreateFromBagAndSlot(goingIn.bag, goingIn.slot))
        if run ~= active then return end
        if not ok or allowed ~= true then return Stop("the bank does not accept an item") end
    end
    C_Container.PickupContainerItem(e.bag, e.slot)
    if run ~= active then return end
    if not OtherInventoryUnchanged(active, move) then
        if run == active then Stop("the other inventory changed; check your cursor") end
        return
    end
    local picked = ns.CursorFromSlot(move.source, e.bag, e.slot)
        and ns.SameSlot(move.target, move.to.bag, move.to.slot)
    if run ~= active then return end
    if not picked then
        return Stop("the pickup or destination could not be verified")
    end
    if not ns.CanViewBank(run.bankType) or not ns.CanUseBank(run.bankType)
        or ns.BankDecisionSignature() ~= run.bankSignature then
        return Stop("bank access or tabs changed; check your cursor")
    end
    if run ~= active then return end
    C_Container.PickupContainerItem(move.to.bag, move.to.slot)
    if run ~= active then return end
    if not OtherInventoryUnchanged(active, move) then
        if run == active then Stop("the other inventory changed; check your cursor") end
        return
    end
    if not ns.CursorEmpty() then
        -- (what came up in exchange, or what the other stack had no room for: both go where this one came from)
        local exchanged = (move.with and ns.CursorFromSlot(move.target, move.to.bag, move.to.slot, move.source)
                or move.onto and move.afterFrom and ns.CursorFromSlot(move.source, e.bag, e.slot))
            and ns.SameSlot(move.afterTo, move.to.bag, move.to.slot)
            and ns.SameSlot(false, e.bag, e.slot)
        if run ~= active then return end
        if not exchanged then
            return Stop("the exchange could not be verified; check your cursor")
        end
        if run ~= active then return end
        C_Container.PickupContainerItem(e.bag, e.slot)
        if run ~= active then return end
    end
    if not ns.CursorEmpty() then return Stop("a move left something on the cursor") end
    return true
end

local function Step()
    local active = run
    if not ns.BankOpen() then return Stop("the bank was closed") end
    if ns.ActiveBankType() ~= run.bankType then return Stop("the active bank changed") end
    if not ns.CanViewBank(run.bankType) or not ns.CanUseBank(run.bankType)
        or ns.BankDecisionSignature() ~= run.bankSignature then
        return Stop("bank access or tabs changed")
    end
    if ns.LoadoutMode() ~= run.mode then return Stop("the loadout changed") end
    if InCombatLockdown() then return Stop("combat started") end
    if not ns.CursorEmpty() then return Stop("the cursor is occupied or unavailable") end
    -- (owner, 2026-12-18: a "Calculating" step first) the first tick works out how many moves there will be; it comes
    -- 0.1 s after the click, so the picker has shown the step before the work is done
    if run.estimate == nil then
        local planned, plan = pcall(PlanRound, run.action, run.mode, run.bankType, nil, run.leave)
        run.estimate = planned and #plan.moves or 0
    end
    if run.pending then
        Confirm()
        if run ~= active or run.pending then return end   -- (the next ones go at once when these are there)
    end
    if not run.queue then return Plan() end
    for bag in pairs(run.dirty) do
        local slots = run.inventory[bag]
        if (C_Container.GetContainerNumSlots(bag) or 0) ~= #slots then
            return Stop("the inventory changed")
        end
        for slot, identity in ipairs(slots) do
            if not ns.SameSlot(identity, bag, slot) then return Stop("the inventory changed") end
        end
        run.dirty[bag] = nil
    end
    if not run.queue[run.nextMove] then
        run.queue = nil
        run.phase = run.phase + 1
        run.wait = 0
        return
    end
    run.pending = {}
    repeat
        local move = run.queue[run.nextMove]
        -- (a stack to be parked goes alone: its record is written the moment it has arrived)
        local alone = move.from.place == "stay" or (move.with and move.with.place == "stay")
        if alone and #run.pending > 0 then break end
        local sent = Send(active, move)
        if run ~= active then return end
        if not sent then break end   -- (locked: it waits for the next look)
        table.insert(run.pending, move)
        run.nextMove = run.nextMove + 1
    until alone or #run.pending >= BATCH or not run.queue[run.nextMove]
    if #run.pending > 0 then
        run.locked = 0
        return Confirm()
    end
    run.pending = nil
    run.locked = (run.locked or 0) + STEP
    if run.locked > TIMEOUT then return Stop("items stay locked") end
end

local function OnUpdate(self, elapsed)
    if not run then return end
    local active = run
    local ok, err = pcall(function()
        active.wait = active.wait - elapsed
        if active.wait > 0 then return end
        active.wait = STEP
        Step()
    end)
    if not ok then
        if run == active then Stop("an item operation failed; check your cursor") end
        if geterrorhandler then geterrorhandler()(err) end
    end
end

driver:RegisterEvent("BANKFRAME_CLOSED")
driver:RegisterEvent("PLAYER_REGEN_DISABLED")
driver:RegisterEvent("BAG_UPDATE")
driver:RegisterEvent("PLAYERBANKSLOTS_CHANGED")
driver:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
driver:RegisterEvent("PLAYER_LEVEL_UP")
driver:RegisterEvent("SKILL_LINES_CHANGED")
driver:RegisterEvent("QUEST_LOG_UPDATE")
driver:RegisterEvent("QUEST_ACCEPTED")
driver:RegisterEvent("QUEST_REMOVED")
driver:RegisterEvent("QUEST_TURNED_IN")
driver:SetScript("OnEvent", function(_, event, bag)
    if not run then return end
    if event == "BANKFRAME_CLOSED" then
        Stop("the bank was closed")
    elseif event == "PLAYER_REGEN_DISABLED" then
        Stop("combat started")
    elseif run.inventory and event == "BAG_UPDATE" then
        if run.inventory[bag] then
            run.dirty[bag] = true
        elseif bag == nil or bag == -1 then
            for id in pairs(run.inventory) do run.dirty[id] = true end
        end
    elseif run.inventory and event == "PLAYERBANKSLOTS_CHANGED" then
        for id in pairs(run.bankBags) do run.dirty[id] = true end
    elseif event == "QUEST_LOG_UPDATE" then
        local current = ns.QuestFingerprint(true)
        if not current or not run.questState or current ~= run.questState then
            Stop(ns.DecisionsChangedText(event, current, run.questState))
        end
    elseif event == "PLAYER_EQUIPMENT_CHANGED" or event == "PLAYER_LEVEL_UP"
        or event == "SKILL_LINES_CHANGED" or event == "QUEST_ACCEPTED"
        or event == "QUEST_REMOVED" or event == "QUEST_TURNED_IN" then
        Stop(ns.DecisionsChangedText(event))
    end
end)

-- (owner, 2026-12-25: "I pack, notice something, change a list and pack again: that must not be in the way") a change of
-- the lists during a run is no error: the run starts over with the lists as they are now. The click that started it
-- counts; a change that keeps coming ends it after AGAIN tries, so it can never go round for ever
local AGAIN, AGAIN_WAIT = 3, 0.5
local lastAction, lastLeave, restarts, waiting = nil, nil, 0, false

function ns.PackAgain()
    chain = nil
    if waiting or not lastAction then return end
    restarts = restarts + 1
    if restarts > AGAIN then
        ns.Print("packing stopped: the lists keep changing")
        ns.NotePackOutcome({ ok = false, why = "the lists keep changing" })
        return
    end
    waiting = true
    -- (the moves already sent have to arrive first)
    C_Timer.After(AGAIN_WAIT, function()
        if not waiting then return end
        waiting = false
        if ns.BankOpen() then ns.Pack(lastAction, true, lastLeave) end
    end)
end

ns.On("rulesChanged", function()
    if not run then return end
    Stop()
    ns.PackAgain()
end)
ns.On("decisionsChanged", function() if run then Stop(ns.DecisionsChangedText("decisionsChanged")) end end)

local tipShown = false

-- packing or the sort after it still going (owner, 0.1.327: Pack Bags is greyed out meanwhile)
function ns.PackBusy()
    return run ~= nil or ns.IsSorting()
end

-- action "pack" (default), "sell", "mail" or "town" (leave: the kinds left out of the town run, see Wanted)
function ns.Pack(action, again, leave)
    -- (a click starts the count of starting over anew, and no restart still on its way counts)
    if not again then restarts, waiting = 0, false end
    action = PHASES[action] and action or "pack"
    if run or ns.IsSorting() then return end
    if not ns.BankOpen() then
        ns.Print("open the bank first.")
        return
    end
    local bankType = ns.ActiveBankType()
    local _, complete = ns.BankBags(bankType)
    if bankType == nil or not complete or not ns.CanViewBank(bankType) or not ns.CanUseBank(bankType)
        or not ns.BankDecisionSignature() then
        ns.Print("the active bank is not available for packing.")
        return
    end
    if InCombatLockdown() then
        ns.Print("you can't do this in combat.")
        return
    end
    local actionToken = ns.AcquireInventoryAction("packing")
    if not actionToken then return end
    local ok, err = pcall(function()
        if not tipShown and not ns.ProfessionsScanned() then
            tipShown = true
            ns.Print("tip: open your profession windows once, so Bag Buddy knows which materials your recipes still need.")
        end
        local state = { action = action, phase = 1, round = 1, moves = 0, bankType = bankType,
            mode = ns.LoadoutMode(), wait = 0.1, out = 0, back = 0, questState = ns.QuestFingerprint(true),
            actionToken = actionToken, bankSignature = ns.BankDecisionSignature(), leave = action == "town" and leave or nil }
        if not ns.OwnsInventoryAction(actionToken) then return end
        chain = nil
        run = state
        lastAction, lastLeave = action, state.leave
        driver:SetScript("OnUpdate", OnUpdate)
    end)
    if not ok then
        if run and run.actionToken == actionToken then Stop("packing could not start")
        else ns.ReleaseInventoryAction(actionToken); ns.Print("packing could not start.") end
        if geterrorhandler then geterrorhandler()(err) end
    end
end

---------------------------------------------------------------------------
-- What a click on one of Bank Buddy's options does (BankBuddy.lua)
---------------------------------------------------------------------------

local function ShowMode()
    if ns.RefreshBankBuddyTop then ns.RefreshBankBuddyTop() end
end

function ns.SetBankSelling(on)
    selling = on   -- (false, "sell" or "mail")
    ShowMode()
end

-- picking a loadout switches to it and does the work at once: with the bank open it packs, else it sorts
local function Use(key)
    selling = false
    ns.SetLoadoutMode(key)
    ShowMode()
    if ns.BankOpen() then
        ns.Pack("pack")
    else
        -- (owner, 2026-12-18: "I chose Sort your bags for Crafting away from the bank, it sorted, but Sending stayed yellow") the
        -- option picked last is the marked one, though only the bags were sorted: the count tells yellow from green
        KeepLast(key)
        ns.Fire("placesChanged")
        ns.StartSort("bags")
    end
end

-- (owner, 0.1.421: "every option is the click that starts the pack") a click on an option of Bank Buddy's
-- picker does it at once, on the conditions the Pack Bags button had: with the bank open a loadout packs
-- and Selling or Sending take their items out (ns.Pack); away from the bank a loadout sorts your bags and
-- a run says it needs the bank. While a packing or a sort still runs a click does nothing: switching the
-- loadout would stop it ("the lists changed")
function ns.PackFor(key)
    if ns.PackBusy() or ns.InventoryBusy() then return end
    -- (owner, 2026-12-18: Sending was not set up, and the click only marked it) with nothing on its lists the
    -- option has nothing to pack (owner, 2026-12-21: and its button is grey): a click does nothing at all
    if ns.PackNeedsList and ns.PackNeedsList(key) then return end
    -- (owner, 2026-12-21) simple lists: every pack would be the same, the options are off
    if ns.SimpleLists and ns.SimpleLists() then return end
    if key == "sell" or key == "mail" then
        if not ns.BankOpen() then
            ns.Print("open the bank first.")
            return
        end
        ns.SetBankSelling(key)
        ns.Pack(key)
    else
        Use(key)
    end
end

-- what a click on an option does at the bank (key: a loadout, "sell" or "mail"; none: the one in use)
function ns.PackTooltip(key)
    key = key or selling or ns.LoadoutMode()
    if key == "sell" then return "Takes out everything to sell and puts in what belongs in the bank." end
    if key == "mail" then return "Takes out what you send and puts in what belongs in the bank." end
    return string.format("Puts away what belongs in the bank, takes out what you carry for %s, then sorts both.",
        ns.LoadoutLabel(key))
end

ns.On("loaded", function()
    if not ns.Full() then return end
    local events = CreateFrame("Frame")
    events:RegisterEvent("BANKFRAME_CLOSED")
    events:SetScript("OnEvent", function(_, event)
        if event == "BANKFRAME_CLOSED" then
            selling = false
            ShowMode()
        end
    end)
    ns.On("rulesChanged", ShowMode)
end)
