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
Items are only moved into empty slots, never sold or deleted. What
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
-- { [itemID] = true } per character, taken back out by the next pack
function ns.Parked()
    local db = ns.db
    db.parked = db.parked or {}
    local key = ns.CharKey()
    db.parked[key] = db.parked[key] or {}
    return db.parked[key]
end

local function Moved(e, action)
    if e.place ~= "stay" then return end
    local parked = ns.Parked()
    if not e.inBank and action == "sell" then parked[e.itemID] = true
    elseif e.inBank and e.parked then parked[e.itemID] = nil end
end

-- a sell run instead of Pack Bags (this visit only; Bank Buddy's picker)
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
            go = not e.inBank and (e.place == "bank" or e.sellTo == "ah" or (raid and Rubbish(e))
                or (mode == "craft" and ActiveQuest(e)))
        elseif phase == "keep" then
            -- (the send run makes room as Pack Bags does, without banking what is to be sent)
            go = not e.inBank and (e.place == "bank" or e.sellTo == "ah" or (raid and Rubbish(e)))
        elseif phase == "post" then
            go = e.inBank and e.place == "send"
        elseif phase == "take" then
            go = e.inBank and ((e.place == "bags" and not (raid and e.discard)) or (not raid and Rubbish(e))
                or (mode ~= "craft" and ActiveQuest(e)) or (e.place == "stay" and e.parked))
        elseif phase == "clear" then
            -- (owner, 0.1.340) Selling empties the bags of everything not sold, "Leave where it is"
            -- too; those are parked and the next pack takes them back out
            go = not e.inBank and (e.place == "bags" or e.place == "bank" or (e.place == "stay" and not e.discard) or ActiveQuest(e))
        elseif phase == "fetch" then
            go = e.inBank and e.place == "sell"
        end
        if go and not e.refused then table.insert(list, e) end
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
    local free = (phase == "take" and room.bags - room.keepFree) or ((phase == "fetch" or phase == "post") and room.bags) or room.bank
    local moves = {}
    for i = 1, math.max(0, math.min(free, #list)) do moves[i] = list[i] end
    return moves
end

-- the pairs that swap places (pure): what goes into the bank with what comes out of it, the most
-- important of each first; only items in plain bags (a bank item may not fit a special one)
local ENDLESS = { bags = math.huge, bank = math.huge, keepFree = 0 }
function ns.PlanSwaps(action, items, mode)
    local phases = PHASES[action] or PHASES.pack
    local into, out = {}, {}
    for _, e in ipairs(ns.PlanPack(phases[1], items, ENDLESS, mode)) do
        if e.plain ~= false then table.insert(into, e) end
    end
    for _, e in ipairs(ns.PlanPack(phases[2], items, ENDLESS, mode)) do
        if e.plain ~= false then table.insert(out, e) end
    end
    local pairs_ = {}
    for i = 1, math.min(#into, #out) do pairs_[i] = { into[i], out[i] } end
    -- Pack Bags with full bags: what you only take along to get rid of makes way for what the
    -- loadout carries, still in the bank
    if action == "pack" and #out > #into then
        local spare, going = {}, {}
        for _, e in ipairs(into) do going[e] = true end
        for _, e in ipairs(items) do
            local rubbish = e.discard or (e.place == "sell" and e.sellTo ~= "ah")
            if not e.inBank and rubbish and not going[e] and e.plain ~= false and not e.refused then
                table.insert(spare, e)
            end
        end
        local n = #pairs_
        for i = #into + 1, #out do
            local wanted = out[i]
            if wanted.discard or (wanted.place == "sell" and wanted.sellTo ~= "ah") then break end
            local give = table.remove(spare)
            if not give then break end
            n = n + 1
            pairs_[n] = { give, wanted }
        end
    end
    return pairs_
end

---------------------------------------------------------------------------
-- Reading and moving
---------------------------------------------------------------------------

-- every item of the bags and of this bank, decided together, and the empty slots of both sides
local function Read(bankType)
    local entries, empty = {}, { [false] = {}, [true] = {} }
    local total = 0
    for _, side in ipairs({ { false, ns.CarriedBags() }, { true, ns.BankBags(bankType) } }) do
        local bank, bags = side[1], side[2]
        for _, bag in ipairs(bags) do
            local size = C_Container.GetContainerNumSlots(bag) or 0
            local _, family = C_Container.GetContainerNumFreeSlots(bag)
            -- quivers, herb bags, the reagent bag: nothing is put into them here
            local plain = (family or 0) == 0 and (bank or bag <= (NUM_BAG_SLOTS or 4))
            if not bank and plain then total = total + size end
            for slot = 1, size do
                do
                    local e = ns.ReadEntry(bag, slot)
                    if e then
                        e.inBank = bank
                        e.plain = plain
                        table.insert(entries, e)
                    elseif plain then
                        table.insert(empty[bank], { bag = bag, slot = slot })
                    end
                end
            end
        end
    end
    ns.Decide(entries, ns.Context())
    local discard = ns.DiscardSet()
    local parked = ns.Parked()
    for _, e in ipairs(entries) do
        e.discard = discard[e.itemID]
        e.parked = e.inBank and parked[e.itemID] or nil
        e.active = (e.quest and not e.discard and ns.QuestInUse
            and ns.QuestInUse(e.bag, e.slot, e.itemID, e.f.name)) or nil
    end
    -- the warband bank takes only items that are not bound to you
    if C_Bank and C_Bank.IsItemAllowedInBankType and ItemLocation then
        for _, e in ipairs(entries) do
            if not e.inBank then
                local ok, allowed = pcall(C_Bank.IsItemAllowedInBankType, bankType,
                    ItemLocation:CreateFromBagAndSlot(e.bag, e.slot))
                e.refused = ok and allowed == false
            end
        end
    end
    return entries, empty, total
end

local run
local driver = CreateFrame("Frame")

local function Stop(why)
    driver:SetScript("OnUpdate", nil)
    run = nil
    if why then
        ClearCursor()
        ns.Print("packing stopped: " .. why)
    end
end

-- (owner, 0.1.326) what your bags were last packed for: a loadout, "sell" or "mail". The widget warns
-- when you leave town with them packed for Crafting, Selling or Sending
function ns.PackedFor()
    local t = ns.db and ns.db.packedFor
    return t and t[ns.CharKey()]
end

local function Done()
    local action, bankType, out, back = run.action, run.bankType, run.out, run.back
    Stop()
    ns.db.packedFor = ns.db.packedFor or {}
    ns.db.packedFor[ns.CharKey()] = action == "pack" and ns.LoadoutMode() or action
    ns.Fire("placesChanged")
    if out + back > 0 then
        ns.Print(string.format("%d into the bank, %d into your bags.", out, back))
    end
    if action == "pack" or action == "mail" then
        ns.StartSort("bags", nil, nil, function() ns.StartSort("bank", bankType, nil, nil, true) end, true)
        if action == "mail" then ns.Print("Sending: what you send is in your bags. At a mailbox, Bag Buddy fills the letters.") end
    else
        ns.StartSort("bags", nil, "sell", function() ns.StartSort("bank", bankType, nil, nil, true) end, true)
        ns.Print("Selling: auction items are at the top of your bags, vendor items at the bottom. Pack Bags when you come back.")
    end
end

-- what Pack Bags (or the sell run) would move now, without moving anything (owner, 0.1.250: Bank
-- Buddy shows it): the two phases planned one after the other, the first one's items on their new
-- side for the second. Returns { ["bag:slot"] = true } or nil
local preview
function ns.UpdatePackPreview()
    preview = nil
    if run or not ns.BankOpen() or not (ns.db and ns.db.showMoves) then return end
    local ok, err = pcall(function()
        local action = selling or "pack"
        local entries, empty, total = Read(ns.ActiveBankType())
        local room = { bags = #empty[false], bank = #empty[true],
            keepFree = math.ceil(total * ns.FreePercent() / 100) }
        local mode = ns.LoadoutMode()
        local phases = PHASES[action]
        local moved, out = {}, {}
        for _, pair in ipairs(ns.PlanSwaps(action, entries, mode)) do
            for _, e in ipairs(pair) do
                moved[e] = true
                out[e.bag .. ":" .. e.slot] = true
                e.inBank = not e.inBank
            end
        end
        local first = ns.PlanPack(phases[1], entries, room, mode)
        local toBank = 0
        for _, e in ipairs(first) do
            moved[e] = true
            out[e.bag .. ":" .. e.slot] = true
            toBank = toBank + (e.inBank and -1 or 1)
            e.inBank = not e.inBank
        end
        local after = { bags = room.bags + toBank, bank = room.bank - toBank, keepFree = room.keepFree }
        for _, e in ipairs(ns.PlanPack(phases[2], entries, after, mode)) do
            if not moved[e] then out[e.bag .. ":" .. e.slot] = true end
        end
        preview = out
    end)
    if not ok then preview = nil end
end

function ns.WillMove(bag, slot)
    return preview ~= nil and bag ~= nil and preview[bag .. ":" .. tostring(slot)] == true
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
        for _, pair in ipairs(ns.PlanSwaps(run.action, entries, ns.LoadoutMode())) do
            local a, b = pair[1], pair[2]
            table.insert(run.queue, { from = a, to = { bag = b.bag, slot = b.slot }, with = b })
        end
    else
        local moves = ns.PlanPack(PHASES[run.action][step], entries, {
            bags = #empty[false], bank = #empty[true],
            keepFree = math.ceil(total * ns.FreePercent() / 100),
        }, ns.LoadoutMode())
        for _, e in ipairs(moves) do
            local to = table.remove(empty[not e.inBank], 1)
            if not to then break end
            table.insert(run.queue, { from = e, to = to })
        end
    end
    run.planned = #run.queue
    run.moves = run.moves + #run.queue
end

local function Step()
    if not ns.BankOpen() then return Stop("the bank was closed") end
    if InCombatLockdown() then return Stop("combat started") end
    if CursorHasItem() then return Stop("there is an item on the cursor") end
    if not run.queue then return Plan() end
    local move = table.remove(run.queue, 1)
    if not move then
        run.queue = nil
        run.phase = run.phase + 1
        run.wait = (run.planned or 0) > 0 and SETTLE or 0
        return
    end
    local e = move.from
    local info = C_Container.GetContainerItemInfo(e.bag, e.slot)
    if not info or info.itemID ~= e.itemID then return end
    local other = move.with and C_Container.GetContainerItemInfo(move.to.bag, move.to.slot)
    if move.with and (not other or other.itemID ~= move.with.itemID) then return end
    if info.isLocked or (other and other.isLocked) then
        run.locked = (run.locked or 0) + STEP
        if run.locked > TIMEOUT then return Stop("items stay locked") end
        table.insert(run.queue, 1, move)
        return
    end
    run.locked = 0
    C_Container.PickupContainerItem(e.bag, e.slot)
    C_Container.PickupContainerItem(move.to.bag, move.to.slot)
    if move.with then
        -- (a swap: the other item is on the cursor now, into the first one's slot)
        if CursorHasItem() then C_Container.PickupContainerItem(e.bag, e.slot) end
        if CursorHasItem() then
            ClearCursor()
        else
            run.out, run.back = run.out + 1, run.back + 1
            Moved(e, run.action)
            Moved(move.with, run.action)
        end
        return
    end
    if CursorHasItem() then
        ClearCursor()
        return
    end
    Moved(e, run.action)
    if e.inBank then
        run.back = run.back + 1
    else
        run.out = run.out + 1
    end
end

local function OnUpdate(self, elapsed)
    if not run then return end
    run.wait = run.wait - elapsed
    if run.wait > 0 then return end
    run.wait = STEP
    Step()
end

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
    if InCombatLockdown() then
        ns.Print("you can't do this in combat.")
        return
    end
    if not tipShown and not ns.ProfessionsScanned() then
        tipShown = true
        ns.Print("tip: open your profession windows once, so Bag Buddy knows which materials your recipes still need.")
    end
    run = { action = action, phase = 1, round = 1, moves = 0, bankType = ns.ActiveBankType(), wait = 0, out = 0, back = 0 }
    driver:SetScript("OnUpdate", OnUpdate)
end

---------------------------------------------------------------------------
-- The button on the bank window, and its menu
---------------------------------------------------------------------------

-- the mode picker: the three loadouts (Pack Bags) or Selling (a sell run). Selling is for this
-- visit only; the loadout is the saved one. (`selling` is declared at the top)
local SELL_RUN = "|TInterface\\Icons\\INV_Misc_Coin_01:14|t Selling"
local MAIL_RUN = "|TInterface\\Icons\\INV_Letter_15:14|t Sending"
local picker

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

-- the button's right-click menu (owner): picking a loadout switches to it and does the work at once:
-- with the bank open it packs, else it sorts. A sell run needs the bank.
local function Use(key)
    selling = false
    ns.SetLoadoutMode(key)
    ShowMode()
    if ns.BankOpen() then ns.Pack("pack") else ns.StartSort("bags") end
end
-- (the bag window's header strip picks a loadout the same way, BagWindow.lua)
ns.UseLoadout = Use

local function ShowMenu(owner)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then return end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle("Bag Buddy")
        for _, l in ipairs(ns.LOADOUTS) do
            root:CreateRadio(ns.LoadoutText(l),
                function() return ns.LoadoutMode() == l.key end,
                function() Use(l.key) end):SetResponse(MenuResponse.Close)
        end
        if ns.BankOpen() then
            root:CreateButton(SELL_RUN, function() ns.Pack("sell") end)
            root:CreateButton(MAIL_RUN, function() ns.Pack("mail") end)
        else
            root:CreateDivider()
            root:CreateButton("Clean up", ns.OpenBest)
        end
    end)
end

-- the Pack Bags button (on the bags and on the bank)
function ns.PackClick(owner, mouse)
    if not ns.BankOpen() then
        if mouse == "RightButton" then ShowMenu(owner) else ns.StartSort("bags") end
    elseif mouse == "RightButton" then
        ShowMenu(owner)
    else
        ns.Pack(selling or "pack")
    end
end

function ns.PackTooltip()
    if selling == "sell" then return "Takes out everything to sell and puts what you keep into the bank." end
    if selling == "mail" then return "Takes out what you send, for the mailbox." end
    return string.format("Puts away what belongs in the bank, takes out what you carry for %s, then sorts both.",
        ns.LoadoutLabel())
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

local function Setup()
    if picker or not _G.BankFrame then return end
    picker = true
    ns.PlaceBankSearch()
end

ns.On("loaded", function()
    if not ns.Full() then return end
    Setup()
    local events = CreateFrame("Frame")
    events:RegisterEvent("BANKFRAME_OPENED")
    events:RegisterEvent("BANKFRAME_CLOSED")
    events:SetScript("OnEvent", function(_, event)
        if event == "BANKFRAME_CLOSED" then
            selling = false
            preview = nil
            ShowMode()
        else
            C_Timer.After(0, Setup)
        end
    end)
    ns.On("rulesChanged", ShowMode)
end)
