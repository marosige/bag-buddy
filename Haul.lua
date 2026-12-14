--[[
Bag Buddy - packing at the bank (the "Pack" button next to Deposit; docs/loadouts.md):
  pack   drop off what is not yours, top up to the loadout, sort bags and bank
  drop   only the drop off
  topup  only the top up
  sell   a sell run: what you keep goes into the bank, what is not yours and can be sold comes out
Items are only moved (into empty slots), never sold or deleted. Locked slots are left alone.
]]

local ADDON, ns = ...

local STEP = 0.15      -- seconds between moves
local TIMEOUT = 4      -- seconds to wait for a locked item
local SETTLE = 0.8     -- seconds for the server between two phases

local HEARTHSTONE = 6948
local PHASES = {
    pack = { "drop", "fill", "drop" },
    drop = { "drop" },
    topup = { "fill" },
    sell = { "stash", "take", "stash", "take" },
}

---------------------------------------------------------------------------
-- The plan of one phase (pure). items = { { bank = bool, itemID, notMine, group, sell, classID,
-- isQuest } ... } already judged (bags and bank together), room = { bags = empty slots,
-- bank = empty slots, keepFree = bag slots to leave empty }, mats = profession scan done.
-- Returns the items to move, each to the other side.
---------------------------------------------------------------------------
function ns.PlanHaul(phase, items, room, mats)
    local moves = {}
    local function Stays(e) return e.itemID == HEARTHSTONE or e.isQuest or e.classID == 1 or e.classID == 13 end
    local function ForSale(e)
        if not (e.notMine and e.sell) or ns.db.keep[e.itemID] then return false end   -- "Keep" is never sold
        return mats or (e.classID ~= 7 and e.classID ~= 3)   -- never sell materials blind
    end
    local free = phase == "fill" and room.bags - room.keepFree
        or phase == "take" and room.bags
        or room.bank
    for _, e in ipairs(items) do
        if #moves >= free then break end
        local go
        if phase == "drop" then
            go = not e.bank and e.notMine and not Stays(e)
        elseif phase == "fill" then
            go = e.bank and not e.notMine and (e.group or e.camping)
        elseif phase == "stash" then
            go = not e.bank and not Stays(e) and not ForSale(e)
        elseif phase == "take" then
            go = e.bank and ForSale(e)
        end
        if go then table.insert(moves, e) end
    end
    return moves
end

---------------------------------------------------------------------------
-- Reading and moving
---------------------------------------------------------------------------

local function CarriedBags()
    local list = {}
    for bag = 0, (NUM_BAG_SLOTS or 4) do table.insert(list, bag) end
    local reagent = (Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag) or 5
    table.insert(list, reagent)
    return list
end

-- every item (bags first) and every empty slot of the ordinary bags on both sides
local function Read(bankType)
    local items, empty = {}, { [false] = {}, [true] = {} }
    local total = 0
    for _, side in ipairs({ { false, CarriedBags() }, { true, ns.BankBags(bankType) } }) do
        local bank, bags = side[1], side[2]
        for _, bag in ipairs(bags) do
            local size = C_Container.GetContainerNumSlots(bag) or 0
            local _, family = C_Container.GetContainerNumFreeSlots(bag)
            -- quivers, herb bags, the reagent bag: nothing is put into them here
            local plain = (family or 0) == 0 and (bank or bag <= (NUM_BAG_SLOTS or 4))
            if not bank and plain then total = total + size end
            for slot = 1, size do
                if not ns.IsLocked(bag, slot) then
                    local e = ns.ReadSlot(bag, slot, true)
                    if e then
                        e.bank, e.bag, e.slot = bank, bag, slot
                        table.insert(items, e)
                    elseif plain then
                        table.insert(empty[bank], { bag = bag, slot = slot })
                    end
                end
            end
        end
    end
    return items, empty, total
end

local function Judge(items, bankType)
    local ctx = ns.MineContext()
    ns.MarkMine(items, #items, ctx)
    for _, e in ipairs(items) do
        e.sell = ns.SellKind(e)
        -- the warband bank takes only items that are not bound to you
        if not e.bank and C_Bank and C_Bank.IsItemAllowedInBankType and ItemLocation then
            local ok, allowed = pcall(C_Bank.IsItemAllowedInBankType, bankType, ItemLocation:CreateFromBagAndSlot(e.bag, e.slot))
            e.refused = ok and allowed == false
        end
    end
    return ctx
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

local function Done()
    local action, bankType, out, back = run.action, run.bankType, run.out, run.back
    Stop()
    ns.Print(string.format("%d stacks into the bank, %d into your bags.", out, back))
    if action == "pack" then
        ns.StartSort("bags", nil, "bagbuddy", function() ns.StartSort("bank", bankType, "bagbuddy") end)
    elseif action == "sell" then
        ns.StartSort("bags", nil, "sell")
        ns.Print("sell run: auction items from the top, vendor items from the bottom. Afterwards: Pack my bags.")
    end
end

local function Plan()
    local phase = PHASES[run.action][run.phase]
    if not phase then return Done() end
    local items, empty, total = Read(run.bankType)
    local ctx = Judge(items, run.bankType)
    local allowed = {}
    for _, e in ipairs(items) do
        if not e.refused then table.insert(allowed, e) end
    end
    local moves = ns.PlanHaul(phase, allowed, {
        bags = #empty[false], bank = #empty[true],
        keepFree = math.ceil(total * (ctx.loadout.free or 0) / 100),
    }, ctx.mats ~= nil)
    run.queue = {}
    for _, e in ipairs(moves) do
        local to = table.remove(empty[not e.bank], 1)
        if not to then break end
        table.insert(run.queue, { from = e, to = to })
    end
end

local function Step()
    if not (_G.BankFrame and _G.BankFrame:IsShown()) then return Stop("the bank was closed") end
    if InCombatLockdown() then return Stop("combat started") end
    if CursorHasItem() then return Stop("there is an item on the cursor") end
    if not run.queue then return Plan() end
    local move = table.remove(run.queue, 1)
    if not move then
        run.queue = nil
        run.phase = run.phase + 1
        run.wait = SETTLE
        return
    end
    local e = move.from
    local info = C_Container.GetContainerItemInfo(e.bag, e.slot)
    if not info or info.itemID ~= e.itemID then return end
    if info.isLocked then
        run.locked = (run.locked or 0) + STEP
        if run.locked > TIMEOUT then return Stop("items stay locked") end
        table.insert(run.queue, 1, move)
        return
    end
    run.locked = 0
    C_Container.PickupContainerItem(e.bag, e.slot)
    C_Container.PickupContainerItem(move.to.bag, move.to.slot)
    if CursorHasItem() then
        ClearCursor()
    elseif e.bank then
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

function ns.Haul(action)
    if not PHASES[action] then action = "pack" end
    if run or ns.IsSorting() then return end
    if not (_G.BankFrame and _G.BankFrame:IsShown()) then
        ns.Print("open the bank first.")
        return
    end
    if not ns.ProfessionMats() then
        ns.Print("tip: open your profession windows once, so Bag Buddy learns which materials are yours.")
    end
    run = { action = action, phase = 1, bankType = ns.ActiveBankType(), wait = 0, out = 0, back = 0 }
    driver:SetScript("OnUpdate", OnUpdate)
end

---------------------------------------------------------------------------
-- The button on the bank window (left of Deposit), and its menu
---------------------------------------------------------------------------

local function ShowMenu(owner)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then return end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle("Bag Buddy")
        root:CreateButton("Pack my bags", function() ns.Haul("pack") end)
        root:CreateButton("Drop off what is not mine", function() ns.Haul("drop") end)
        root:CreateButton("Top up from the bank", function() ns.Haul("topup") end)
        root:CreateButton("Sell run", function() ns.Haul("sell") end)
        root:CreateDivider()
        for _, l in ipairs(ns.LOADOUTS) do
            root:CreateRadio(l.label .. " loadout",
                function() return ns.LoadoutMode() == l.key end,
                function() ns.SetLoadoutMode(l.key) end)
        end
        root:CreateCheckbox("Item rules (click an item: yours / not yours)",
            function() return ns.ruleMode end,
            function() ns.SetRuleMode(not ns.ruleMode) end):SetResponse(MenuResponse.Close)
    end)
end

local made = false
local function Setup()
    local deposit = _G.BagBuddyDepositButton
    if made or not (_G.BankFrame and deposit) then return end
    made = true
    local b = CreateFrame("Button", "BagBuddyPackButton", _G.BankFrame, "UIPanelButtonTemplate")
    b:SetSize(72, 22)
    b:SetText("Pack")
    b:SetPoint("RIGHT", deposit, "LEFT", -4, 0)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:SetScript("OnClick", function(self, mouse)
        if mouse == "RightButton" then ShowMenu(self) else ns.Haul("pack") end
    end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText("Pack my bags (" .. (ns.LoadoutMode() == "raid" and "Raid night" or "Questing") .. ")")
        GameTooltip:AddLine("Right-click: drop off, top up, sell run, loadout.", 0.7, 0.7, 0.7, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

ns.On("loaded", function()
    Setup()
    local events = CreateFrame("Frame")
    events:RegisterEvent("BANKFRAME_OPENED")
    events:RegisterEvent("PLAYER_INTERACTION_MANAGER_FRAME_SHOW")
    events:SetScript("OnEvent", function() C_Timer.After(0, Setup) end)
end)
