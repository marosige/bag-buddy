--[[
Bag Buddy - at the bank: Pack Bags and the sell run (Bank Buddy's picker and button, BankBuddy.lua),
and the bank's search box over its items.
  Pack Bags  what belongs in the bank (and what you'd sell at the auction house) goes in, what your
             loadout wants comes out, as much as the free space you keep allows; then both are sorted.
  Selling    (the picker) everything to sell comes out, what you carry goes in; the bags are sorted
             with auction items from the top and vendor items from the bottom.
  Both first swap what goes in with what comes out (a full side does not stop them; with full bags
  what you only take along to sell makes way for what the loadout carries), then use empty slots,
  and go round again while anything moved.
  After a sell run or a Crafting pack your Hearthstone, camp things, tools and active quest items lie
  at the top left of the bank.
Items move into empty slots or by checked swaps, never sold or deleted. What
Bag Buddy has no rule for ("Leave where it is") is never moved, except that Selling parks it in the
bank and the next pack brings it back (owner, 0.1.340).
]]

local ADDON, ns = ...

local STEP = 0.12      -- seconds between moves
local TIMEOUT = 4      -- seconds to wait for a locked item
local SETTLE = 0.8     -- seconds for the server between two phases

-- (owner, 0.1.276) what you send waits in the bank; the send run takes it out
local PHASES = { pack = { "stash", "take" }, sell = { "clear", "fetch" }, mail = { "keep", "post" } }
-- (0.1.264: a sell run with a full bank banked only a few things, then took the items to sell out
-- and left bank slots empty) first what can swap places directly (a full side does not matter),
-- then each way into empty slots; the round again while anything moved
local STEPS = { "swap", 1, 2 }
local ROUNDS = 3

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
    if not e.inBank and action == "sell" then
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
-- What you'd sell to a vendor or throw away goes by the loadout (owner): Dungeons & Raids takes none
-- of it (into the bank, the more room the better); Questing and Crafting take it along, as far as it
-- fits, because you can get rid of it on the way.
---------------------------------------------------------------------------
function ns.PlanPack(phase, items, room, mode)
    local raid = mode == "raid"
    local function Rubbish(e) return e.discard or (e.place == "sell" and e.sellTo ~= "ah") end
    -- a quest item of a quest in your log: "Leave where it is", except that a sell run and a Crafting
    -- pack bank it, and the next other pack takes it back out
    local function ActiveQuest(e) return e.group == "quest" and e.place == "stay" and e.active and not e.discard end
    local list = {}
    for _, e in ipairs(items) do
        local go
        if phase == "stash" then
            -- (owner, 0.1.348: what you send and already carry goes at the next mailbox, not into the bank)
            -- (owner, 2026-12-18: what a vendor takes never goes into the bank by plan, in no loadout; only auction items do)
            go = not e.inBank and (e.place == "bank" or e.sellTo == "ah" or (mode == "craft" and ActiveQuest(e)))
        elseif phase == "keep" then
            -- (the send run makes room as Pack Bags does, without banking what is to be sent)
            go = not e.inBank and (e.place == "bank" or e.sellTo == "ah")
        elseif phase == "post" then
            go = e.inBank and e.place == "send"
        elseif phase == "take" then
            go = e.inBank and ((e.place == "bags" and not (raid and e.discard)) or (Rubbish(e) and not room.needOnly)
                or (mode ~= "craft" and ActiveQuest(e)) or (e.place == "stay" and e.parked))
        elseif phase == "clear" then
            -- (owner, 0.1.340) Selling empties the bags of everything not sold, "Leave where it is"
            -- too; those are parked and the next pack takes them back out
            go = not e.inBank and (e.place == "bags" or e.place == "bank" or (e.place == "stay" and not e.discard) or ActiveQuest(e))
        elseif phase == "fetch" then
            go = e.inBank and e.place == "sell"
        end
        if go and not e.refused and not e.decisionOnly then table.insert(list, e) end
    end
    -- what matters most first: the loadout's groups in order; for a sell run, auction items first
    table.sort(list, function(a, b)
        if phase == "fetch" and (a.sellTo == "ah") ~= (b.sellTo == "ah") then return a.sellTo == "ah" end
        -- what the loadout carries comes out before what you only take along to get rid of
        if phase == "take" and Rubbish(a) ~= Rubbish(b) then return Rubbish(b) end
        local x, y = ns.GROUP[a.group].index, ns.GROUP[b.group].index
        if x ~= y then return x < y end
        return (a.order or 0) < (b.order or 0)
    end)
    -- (owner, 2026-12-19: Selling takes out everything to sell and puts nothing into the bank unless it would not fit: you can go on
    -- questing at once) the clearing is only the shortage, the least important first to go
    if phase == "clear" or phase == "keep" then
        local want = phase == "clear" and "sell" or "send"   -- (Sending the same: it takes out what you send)
        local fetch = 0
        for _, e in ipairs(items) do
            if e.inBank and e.place == want and not e.refused and not e.decisionOnly then fetch = fetch + 1 end
        end
        local shortage = math.max(0, fetch - room.bags)
        local keep = {}
        for i = math.max(1, #list - shortage + 1), #list do table.insert(keep, list[i]) end
        list = keep
    end
    local free = (phase == "take" and room.bags - room.keepFree) or ((phase == "fetch" or phase == "post") and room.bags) or room.bank
    local moves = {}
    for i = 1, math.max(0, math.min(free, #list)) do moves[i] = list[i] end
    return moves
end

-- the pairs that swap places (pure): what goes into the bank with what comes out of it, the most
-- important of each first; only items in plain bags (a bank item may not fit a special one)
-- (needOnly: what a pack must move, not the vendor items it fills the rest of the bags with, from the back, as far as they fit)
local ENDLESS = { bags = math.huge, bank = math.huge, keepFree = 0, needOnly = true }
-- free: the empty bag slots there are to use (those beyond what is kept free); given, what you only take along makes way only for
-- what does not fit in them (owner, 2026-12-18: one herb back in the bank counted two moves, a vendor item out and the herb in,
-- with a slot free for it); nil: as before, every one
function ns.PlanSwaps(action, items, mode, free)
    local phases = PHASES[action] or PHASES.pack
    local into, out = {}, {}
    -- (Selling clears only what the room it has lacks)
    local firstRoom = (action == "sell" or action == "mail") and { bags = math.max(0, free or 0), bank = math.huge, keepFree = 0, needOnly = true } or ENDLESS
    for _, e in ipairs(ns.PlanPack(phases[1], items, firstRoom, mode)) do
        if e.plain ~= false then table.insert(into, e) end
    end
    for _, e in ipairs(ns.PlanPack(phases[2], items, ENDLESS, mode)) do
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
            local rubbish = e.discard or (e.place == "sell" and e.sellTo ~= "ah")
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
            if n - matched < allowed and not used[i] and not (wanted.discard or (wanted.place == "sell" and wanted.sellTo ~= "ah")) then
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
    return pairs_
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
            if not bank and plain then total = total + size end
            for slot = 1, size do
                do
                    local e = bySlot[bag .. ":" .. slot]
                    if e then
                        e.inBank = bank
                        e.plain = plain
                    elseif plain then
                        table.insert(empty[bank], { bag = bag, slot = slot })
                    end
                end
            end
        end
    end
    ns.Decide(entries, ns.Context(mode))
    local discard = ns.DiscardSet()
    local parked = ParkedView()
    local hasParked = next(parked) ~= nil
    for _, e in ipairs(entries) do
        e.discard = discard[e.itemID]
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
        e.active = (not (remembered and e.inBank) and e.quest and not e.discard and ns.QuestInUse
            and ns.QuestInUse(e.bag, e.slot, e.itemID, e.f.name)) or nil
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

local function Remaining(entries, action, mode)
    local refused = {}
    for _, e in ipairs(entries) do
        refused[e] = e.refused
        e.refused = nil
    end
    local phases = PHASES[action]
    local first = ns.PlanPack(phases[1], entries, ENDLESS, mode)
    local second = ns.PlanPack(phases[2], entries, ENDLESS, mode)
    for _, e in ipairs(entries) do e.refused = refused[e] end
    -- (owner, 2026-12-18: "23 items still need moving", then "26", and nothing to say why) what is left, by direction and
    -- by category, so the stop line can say it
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
        return table.concat(out, ", ") .. (#order > 3 and ", ..." or "")
    end
    local detail = {}
    if #first > 0 then table.insert(detail, string.format("%d from %s: %s", #first, phases[1] == "stash" and "your bags" or "the first step", Words(first))) end
    if #second > 0 then table.insert(detail, string.format("%d from %s: %s", #second, phases[2] == "take" and "the bank" or "the second step", Words(second))) end
    return #first + #second, table.concat(detail, "; ")
end

-- the parked stacks a pack leaves behind (nil: none). Settled: planned to come out of the bank (moved, the
-- planning only), lying in your bags already, or lying in the bank under a rule that is not "Leave where it
-- is" any more (no pack brings that back: it goes where its rule says)
local function ParkedLeft(action, entries, moved)
    if action ~= "pack" then return nil end
    local settled = {}
    for _, e in ipairs(entries) do
        if e.parkedGUID and moved and moved[e] and not e.inBank then settled[e.parkedGUID] = true end
        if e.parkedHeld then settled[e.parkedHeld] = true end
        if e.parkedGUID and e.place ~= "stay" then settled[e.parkedGUID] = true end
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
end
function ns.PackOutcome() return outcome end

-- pure (owner, 2026-12-18: "like the quest log: what is done, what is going on, what is left"): the steps
-- of a pack or a sort, each { text, state = "done" | "active" | "pending" }. kind "pack": move the items
-- (stage 1, with how many of the planned moves are done), sort your bags (2), sort the bank (3); kind "sort":
-- the one sort. stage "done": all done
local STEPS_TEXT = { "Calculating", "Move items", "Sort your bags", "Sort the bank" }
function ns.PackSteps(kind, stage, moved, planned, scope)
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
        if i == 2 and state ~= "pending" then
            local total = math.max(planned or 0, moved or 0)
            if total > 0 then
                text = string.format("%s (%d/%d)", text, math.min(moved or 0, total), total)
            end
        end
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
            steps = ns.PackSteps("pack", run.estimate == nil and 1 or 2, run.moves, run.estimate or 0) }
    end
    if chain then
        return { key = chain.key, kind = "pack", steps = ns.PackSteps("pack", chain.stage, chain.moved, chain.moved) }
    end
    if not ns.IsSorting() then return nil end
    return { key = ns.LoadoutMode(), kind = "sort",
        steps = ns.PackSteps("sort", ns.SortPlanning and ns.SortPlanning() and 1 or 2, 0, 0, ns.SortScope and ns.SortScope()) }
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

-- (owner, 0.1.326) what your bags were last packed for: a loadout, "sell" or "mail". The widget warns
-- when you leave town with them packed for Crafting, Selling or Sending
function ns.PackedFor()
    local t = ns.db and ns.db.packedFor
    return t and t[ns.CharKey()]
end

-- (owner, 0.1.421: "the marked one is the one packed last; if the bags are changed by hand, none") what your
-- bags are packed for as far as it can be told: the last pack that finished (ns.PackedFor), and only while
-- the bank holds what that pack left in it (ns.BankSignature, kept with it by Done). Taking something out of
-- the bank or putting something in, by hand or by anything else, ends it. Loot, use and sales change only
-- the bags, so they do not (the owner: quest and dungeon loot is not a mess). With no record of what the
-- pack left (one made before it was kept) or a bank that cannot be read, nothing is claimed
function ns.PackedNow()
    local mode = ns.PackedFor()
    local kept = mode and ns.db.packedBank and ns.db.packedBank[ns.CharKey()]
    if not (kept and kept.sig) then return nil end
    return ns.BankSignature(kept.type) == kept.sig and mode or nil
end

-- (owner, 2026-12-18: Crafting went grey when one herb was put back into the bank; it should stay the packed-for option, green,
-- with the moves that put things right) the option Bank Buddy marks: the last pack that finished, whatever has been moved
-- since. Whether it is in order (yellow) or has moves left (green) is told by the count, not by this
function ns.PackedLast()
    local kept = ns.db.packedBank and ns.db.packedBank[ns.CharKey()]
    if not kept then return nil end
    -- (owner, 2026-12-18: a loadout picked away from the bank, which only sorts the bags, is the last one too)
    return kept.pick or (kept.sig and ns.PackedFor()) or nil
end

local function Done()
    local action, bankType, out, back = run.action, run.bankType, run.out, run.back
    local mode, owner = run.mode, ns.CharKey()
    local entries, empty, total = Read(bankType)
    local remaining, detail = Remaining(entries, action, mode)
    local note
    if remaining > 0 then
        -- (owner, 2026-12-18: "26 items still need moving" stopped a pack that had done all the room allowed) with the slots there
        -- really are, is anything left that a move could do? If not, what stays has no room (or is not allowed in the bank): the
        -- pack is as done as it can be, and says what stays and why
        local room = { bags = #empty[false], bank = #empty[true], keepFree = math.ceil(total * ns.FreePercent(mode) / 100) }
        local could = #ns.PlanPack(PHASES[action][1], entries, room, mode) + #ns.PlanPack(PHASES[action][2], entries, room, mode)
        -- (a pack that could move nothing at all still stops, as before: that is a problem to look at, not a full bank)
        if could > 0 or out + back == 0 then
            return Stop(string.format("%d items still need moving (%s); check space and bank restrictions [%d moved, %d could still move, %d free in the bank, %d in your bags]",
                remaining, detail, out + back, could, room.bank, room.bags))
        end
        note = string.format("%d items stay where they are: no room for them (%d free in the bank, %d in your bags) or the bank does not take them (%s).",
            remaining, room.bank, room.bags, detail)
    end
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
        ns.NotePackOutcome({ ok = true, key = key, nochange = moved == 0, moved = first })
        ns.db.packedFor = ns.db.packedFor or {}
        ns.db.packedFor[owner] = action == "pack" and mode or action
        -- (what the bank holds now, to tell later whether it was touched: ns.PackedNow)
        ns.RememberBank()
        ns.db.packedBank = ns.db.packedBank or {}
        ns.db.packedBank[owner] = { type = bankType, sig = ns.BankSignature(bankType), pick = key }
        ns.Fire("placesChanged")
        if note then ns.Print(note) end
        if out + back > 0 then
            ns.Print(string.format("%d into the bank, %d into your bags.", out, back))
        end
        if action == "mail" then
            ns.Print("Sending: what you send is in your bags. At a mailbox, use Fill letter.")
        elseif action == "sell" then
            ns.Print("Selling: what you sell is at the back of your bags, the useful things in front. Pack Bags when you come back.")
        end
    end
    ns.StartSort("bags", nil, action == "sell" and "sell" or nil, function()
        moved = moved + (ns.sortMoves or 0)
        if chain then chain.stage, chain.at = 4, GetTime() end
        ns.StartSort("bank", bankType, nil, Complete, true, bankType, mode)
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

-- the first round of a pack or a run, planned and not run: the swaps, then the first phase, then the
-- second one with the first's items on their new side (what the real run plans first, and what the
-- preview and the debug export show). `before` keeps what the planners read of each entry as it was
-- (the planning flips inBank); `moves` lists each move in order with the side it leaves
local PLAN_READS = { "bag", "slot", "itemID", "count", "group", "place", "sellTo", "discard", "active", "parked",
    "plain", "refused", "decisionOnly", "inBank", "order" }
local function PlanRound(action, mode, bankType, remembered)
    local entries, empty, total = Read(bankType, mode, remembered)
    local before = {}
    for i, e in ipairs(entries) do
        local row = {}
        for _, k in ipairs(PLAN_READS) do row[k] = e[k] end
        before[i] = row
    end
    local percent = ns.FreePercent(mode)
    local room = { bags = #empty[false], bank = #empty[true], keepFree = math.ceil(total * percent / 100) }
    local phases = PHASES[action]
    local moved, out, moves = {}, {}, {}
    -- (owner, 2026-12-18: "the number is how many items you carry that belong in the bank and how many are in the bank that belong with
    -- you: how critical a bank trip is") the items out of place for this run, before anything is planned to move: not the moves
    -- (a swap is two, a stack may be split), not what fits
    local misBank = #ns.PlanPack(phases[1], entries, (action == "sell" or action == "mail") and { bags = room.bags, bank = math.huge, keepFree = 0, needOnly = true } or ENDLESS, mode)     -- (the first phase puts yours into the bank)
    local misBags = #ns.PlanPack(phases[2], entries, ENDLESS, mode)     -- (the second brings the bank's to you)
    local misplaced = misBank + misBags
    local function Move(e, step, pair)
        moved[e] = true
        out[e.bag .. ":" .. e.slot] = true
        table.insert(moves, { step = step, pair = pair, bag = e.bag, slot = e.slot, itemID = e.itemID, count = e.count,
            group = e.group, place = e.place, sellTo = e.sellTo, fromBank = e.inBank and true or false })
    end
    for n, pair in ipairs(ns.PlanSwaps(action, entries, mode, room.bags - room.keepFree)) do
        for _, e in ipairs(pair) do
            Move(e, "swap", n)
            e.inBank = not e.inBank
        end
    end
    local first = ns.PlanPack(phases[1], entries, room, mode)
    local toBank = 0
    for _, e in ipairs(first) do
        Move(e, phases[1])
        toBank = toBank + (e.inBank and -1 or 1)
        e.inBank = not e.inBank
    end
    local after = { bags = room.bags + toBank, bank = room.bank - toBank, keepFree = room.keepFree }
    for _, e in ipairs(ns.PlanPack(phases[2], entries, after, mode)) do
        if not moved[e] then
            Move(e, phases[2])
            e.inBank = not e.inBank
        end
    end
    local remaining = Remaining(entries, action, mode) > 0 or (not remembered and ParkedLeft(action, entries, moved) ~= nil)
    return { action = action, mode = mode, bankType = bankType, phases = phases, before = before, room = room,
        bagSlots = total, freePercent = percent, after = after, moves = moves, out = out, remaining = remaining,
        misplaced = misplaced, toBank = misBank, toBags = misBags }
end

-- what Pack Bags (or the sell run) would move now, without moving anything (owner, 0.1.250: Bank
-- Buddy shows it): the two phases planned one after the other, the first one's items on their new
-- side for the second. Returns { ["bag:slot"] = true } or nil
local preview, previewError, previewNote
function ns.UpdatePackPreview()
    preview, previewNote = nil, nil
    if run or not ns.BankOpen() or not (ns.db and ns.db.showMoves) then return end
    local ok, err = pcall(function()
        local plan = PlanRound(selling or "pack", ns.LoadoutMode(), ActiveBank())
        if plan.remaining then
            previewNote = "Some items may remain; check space, bank restrictions and parked stacks."
        end
        preview = plan.out
    end)
    if not ok then
        preview = nil
        previewNote = "Preview unavailable; check bank access."
        if not previewError then
            ns.Print("the packing preview is unavailable; check bank access and try again.")
            if geterrorhandler then pcall(geterrorhandler(), err) end
        end
        previewError = true
    else
        previewError = false
    end
end

-- (the debug export) the same first round for any run and loadout: action "pack", "sell" or "mail". Read
-- only. Returns the plan, or nil and why (the bank closed or not readable)
function ns.PackPlan(action, mode)
    if not PHASES[action] then return nil, "no such run" end
    if not ns.BankOpen() then
        return nil, "The bank is not open: a pack is planned from the bank's slots as they are then."
    end
    local ok, plan = pcall(function() return PlanRound(action, mode or ns.LoadoutMode(), ActiveBank()) end)
    if not ok then return nil, tostring(plan) end
    return plan
end

-- { quest = n, raid = n, craft = n, sell = n, mail = n }: the items out of place for each option (yours that belong in the bank
-- plus the bank's that belong with you); nil while something runs, or when it cannot be told
function ns.PackMoveCounts()
    if run then return nil end
    local counts, any = {}, false
    local mode = ns.LoadoutMode()
    local atBank = ns.BankOpen()
    local function Count(action, loadout)
        local n, split
        if atBank then
            local plan = ns.PackPlan(action, loadout)
            n = plan and plan.misplaced or nil
            split = plan and { toBank = plan.toBank, toBags = plan.toBags } or nil
        else
            -- (the same plan from the bank as you last saw it; parked stacks are not known then, so Selling can read a little low)
            local character = Enum and Enum.BankType and Enum.BankType.Character
            local ok, plan = false, nil
            if character ~= nil and ns.db.bank and ns.db.bank[ns.CharKey()] then
                ok, plan = pcall(PlanRound, action, loadout, character, true)
            end
            n = ok and plan and plan.misplaced or nil
            split = ok and plan and { toBank = plan.toBank, toBags = plan.toBags } or nil
        end
        if n then any = true end
        return n, split
    end
    -- (owner, 2026-12-19: the tooltip says how many go each way) counts.split[key] = { toBank, toBags }
    counts.split = {}
    for _, l in ipairs(ns.LOADOUTS) do counts[l.key], counts.split[l.key] = Count("pack", l.key) end
    counts.sell, counts.split.sell = Count("sell", mode)
    counts.mail, counts.split.mail = Count("mail", mode)
    if not any then return nil end
    counts.away = not atBank
    return counts
end

function ns.PackPreviewNote()
    return previewNote
end

function ns.WillMove(bag, slot)
    return preview ~= nil and bag ~= nil and preview[bag .. ":" .. tostring(slot)] == true
end

local function CaptureInventory(bankType)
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
    run.queue = {}
    if step == "swap" then
        for _, pair in ipairs(ns.PlanSwaps(run.action, entries, run.mode, #empty[false] - math.ceil(total * ns.FreePercent() / 100))) do
            local a, b = pair[1], pair[2]
            table.insert(run.queue, { from = a, to = { bag = b.bag, slot = b.slot }, with = b })
        end
    else
        local moves = ns.PlanPack(PHASES[run.action][step], entries, {
            bags = #empty[false], bank = #empty[true],
            keepFree = math.ceil(total * ns.FreePercent() / 100),
        }, run.mode)
        for _, e in ipairs(moves) do
            local to = table.remove(empty[not e.inBank], 1)
            if not to then break end
            table.insert(run.queue, { from = e, to = to })
        end
    end
    run.inventory, run.bankBags = nil, nil
    if #run.queue > 0 then
        run.inventory, run.bankBags = CaptureInventory(run.bankType)
        if not run.inventory then return Stop("the inventory could not be verified") end
    end
    run.dirty = {}
    for _, move in ipairs(run.queue) do
        move.source = run.inventory[move.from.bag][move.from.slot]
        move.target = run.inventory[move.to.bag][move.to.slot]
        if not move.source or move.target == nil or (move.with and not move.target)
            or (not move.with and move.target ~= false) then
            return Stop("an item or destination could not be verified")
        end
    end
    run.nextMove, run.planned = 1, 0
end

local function ConfirmMove()
    local move = run.pending
    local source = C_Container.GetContainerItemInfo(move.from.bag, move.from.slot)
    local target = C_Container.GetContainerItemInfo(move.to.bag, move.to.slot)
    local locked = (source and source.isLocked) or (target and target.isLocked)
    local sourceExpected = move.with and move.target or false
    if not locked and ns.SameSlot(sourceExpected, move.from.bag, move.from.slot)
        and ns.SameSlot(move.source, move.to.bag, move.to.slot) then
        local e = move.from
        Moved(e, move.source, run.action)
        if move.with then
            Moved(move.with, move.target, run.action)
            run.out, run.back = run.out + 1, run.back + 1
        elseif e.inBank then
            run.back = run.back + 1
        else
            run.out = run.out + 1
        end
        run.inventory[move.from.bag][move.from.slot] = sourceExpected
        run.inventory[move.to.bag][move.to.slot] = move.source
        run.moves, run.planned = run.moves + 1, run.planned + 1
        run.pending, run.locked = nil, 0
        -- what your bags were last packed for is no longer so once a run changes them, finished or not
        if not run.voided then
            run.voided = true
            local packed = ns.db.packedFor
            if packed then packed[ns.CharKey()] = nil end
        end
    else
        run.locked = (run.locked or 0) + STEP
        if run.locked > TIMEOUT then return Stop("a move could not be confirmed") end
    end
end

local function OtherInventoryUnchanged(active, move)
    for bag in pairs(active.dirty) do
        if bag ~= move.from.bag and bag ~= move.to.bag then
            local slots = active.inventory[bag]
            if (C_Container.GetContainerNumSlots(bag) or 0) ~= #slots then return false end
            for slot, identity in ipairs(slots) do
                local same = ns.SameSlot(identity, bag, slot)
                if run ~= active or not same then return false end
            end
            active.dirty[bag] = nil
        end
    end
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
        local planned, plan = pcall(PlanRound, run.action, run.mode, run.bankType)
        run.estimate = planned and #plan.moves or 0
    end
    if run.pending then return ConfirmMove() end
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
    local move = run.queue[run.nextMove]
    if not move then
        run.queue = nil
        run.phase = run.phase + 1
        run.wait = (run.planned or 0) > 0 and SETTLE or 0
        return
    end
    local e = move.from
    local info = C_Container.GetContainerItemInfo(e.bag, e.slot)
    local other = move.with and C_Container.GetContainerItemInfo(move.to.bag, move.to.slot)
    if (info and info.isLocked) or (other and other.isLocked) then
        run.locked = (run.locked or 0) + STEP
        if run.locked > TIMEOUT then return Stop("items stay locked") end
        return
    end
    local unchanged = ns.SameSlot(move.source, e.bag, e.slot) and ns.SameSlot(move.target, move.to.bag, move.to.slot)
    if run ~= active then return end
    if not unchanged then
        return Stop("an item or destination changed")
    end
    local goingIn = not e.inBank and e or (move.with and not move.with.inBank and move.with)
    if goingIn then
        if not (C_Bank and C_Bank.IsItemAllowedInBankType and ItemLocation and ItemLocation.CreateFromBagAndSlot) then
            return Stop("the bank's item restrictions could not be verified")
        end
        local ok, allowed = pcall(C_Bank.IsItemAllowedInBankType, run.bankType,
            ItemLocation:CreateFromBagAndSlot(goingIn.bag, goingIn.slot))
        if run ~= active then return end
        if not ok or allowed ~= true then return Stop("the bank does not accept an item") end
    end
    run.locked = 0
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
        local exchanged = move.with and ns.CursorFromSlot(move.target, move.to.bag, move.to.slot, move.source)
            and ns.SameSlot(move.source, move.to.bag, move.to.slot)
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
    run.pending, run.nextMove = move, run.nextMove + 1
    ConfirmMove()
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

ns.On("rulesChanged", function() if run then Stop("the lists changed") end end)
ns.On("decisionsChanged", function() if run then Stop(ns.DecisionsChangedText("decisionsChanged")) end end)

local tipShown = false

-- action "pack" (default) or "sell"
-- packing or the sort after it still going (owner, 0.1.327: Pack Bags is greyed out meanwhile)
function ns.PackBusy()
    return run ~= nil or ns.IsSorting()
end

function ns.Pack(action)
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
            actionToken = actionToken, bankSignature = ns.BankDecisionSignature() }
        if not ns.OwnsInventoryAction(actionToken) then return end
        chain = nil
        run = state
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

-- the search box over the bank's items (owner: as wide as their six middle columns, 6 x 37 and 5
-- gaps of 13, centred; its left border is drawn 5 outside the box). The window is wider than the
-- bank now (Bank Buddy, BankBuddy.lua): centred on the bank's own part
local SEARCH_W, BORDER = 6 * 37 + 5 * 13, 5

local function ShowMode()
    if ns.RefreshBankBuddyTop then ns.RefreshBankBuddyTop() end
end

function ns.BankSelling() return selling end
function ns.SetBankSelling(on)
    -- false, "sell" or "mail" (true = "sell")
    selling = (on == true and "sell") or on or false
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
        local owner = ns.CharKey()
        ns.db.packedBank = ns.db.packedBank or {}
        local kept = ns.db.packedBank[owner] or {}
        kept.pick = key
        ns.db.packedBank[owner] = kept
        ns.Fire("placesChanged")
        ns.StartSort("bags")
    end
end
-- (the bag window's header strip picks a loadout the same way, BagWindow.lua)
ns.UseLoadout = Use

-- (owner, 0.1.421: "every option is the click that starts the pack") a click on an option of Bank Buddy's
-- picker does it at once, on the conditions the Pack Bags button had: with the bank open a loadout packs
-- and Selling or Sending take their items out (ns.Pack); away from the bank a loadout sorts your bags and
-- a run says it needs the bank. While a packing or a sort still runs a click does nothing: switching the
-- loadout would stop it ("the lists changed")
function ns.PackFor(key)
    if ns.PackBusy() or ns.InventoryBusy() then return end
    -- (owner, 2026-12-18: Sending was not set up, and the click only marked it) with nothing on its lists the
    -- option has nothing to pack: it opens the tab of that kind of list instead
    local need = ns.PackNeedsList and ns.PackNeedsList(key)
    if need then
        if ns.ShowPocketKind then ns.ShowPocketKind(need) end
        return
    end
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
    if key == "sell" then return "Takes out everything to sell. Puts something into the bank only if it does not fit." end
    if key == "mail" then return "Takes out what you send. Puts something into the bank only if it does not fit." end
    return string.format("Puts away what belongs in the bank, takes out what you carry for %s, then sorts both.",
        ns.LoadoutLabel(key))
end

local searchY
-- width: the bank's own part (Bank Buddy makes the window wider)
function ns.PlaceBankSearch(width)
    local bank, search = _G.BankFrame, _G.BankItemSearchBox
    if not (bank and search) then return end
    if not searchY then
        searchY = select(5, search:GetPoint(1))
        if type(searchY) ~= "number" then searchY = -33 end
    end
    width = width or tonumber(bank:GetWidth()) or 560
    search:ClearAllPoints()
    search:SetWidth(SEARCH_W - BORDER)
    search:SetPoint("CENTER", bank, "TOPLEFT", width / 2 + BORDER / 2, searchY - 10)
end

ns.On("loaded", function()
    if not ns.Full() then return end
    local events = CreateFrame("Frame")
    events:RegisterEvent("BANKFRAME_CLOSED")
    events:SetScript("OnEvent", function(_, event)
        if event == "BANKFRAME_CLOSED" then
            selling = false
            preview = nil
            ShowMode()
        end
    end)
    ns.On("rulesChanged", ShowMode)
end)
