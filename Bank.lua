--[[
Bag Buddy - at the bank: the "Pack Bags" button, left of the bank's search box.
  Pack Bags  what belongs in the bank (and what you'd sell at the auction house) goes in, what your
             loadout wants comes out, as much as the free space you keep allows; then both are sorted.
  Sell Run   (right-click) everything to sell comes out, what you carry goes in; the bags are sorted
             with auction items from the top and vendor items from the bottom. Pack Bags afterwards.
Items are only moved into empty slots, never sold or deleted. Locked slots are left alone; what
Bag Buddy has no rule for ("Leave where it is") is never moved.
]]

local ADDON, ns = ...

local STEP = 0.12      -- seconds between moves
local TIMEOUT = 4      -- seconds to wait for a locked item
local SETTLE = 0.8     -- seconds for the server between two phases

local PHASES = { pack = { "stash", "take" }, sell = { "clear", "fetch" } }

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
    local list = {}
    for _, e in ipairs(items) do
        local go
        if phase == "stash" then
            go = not e.inBank and (e.place == "bank" or e.sellTo == "ah" or (raid and Rubbish(e)))
        elseif phase == "take" then
            go = e.inBank and ((e.place == "bags" and not (raid and e.discard)) or (not raid and Rubbish(e)))
        elseif phase == "clear" then
            go = not e.inBank and (e.place == "bags" or e.place == "bank") and e.group ~= "hearthstone"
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
    local free = (phase == "take" and room.bags - room.keepFree) or (phase == "fetch" and room.bags) or room.bank
    local moves = {}
    for i = 1, math.max(0, math.min(free, #list)) do moves[i] = list[i] end
    return moves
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
                if not ns.IsLocked(bag, slot) then
                    local e = ns.ReadEntry(bag, slot)
                    if e then
                        e.inBank = bank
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
    for _, e in ipairs(entries) do e.discard = discard[e.itemID] end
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

local function Done()
    local action, bankType, out, back = run.action, run.bankType, run.out, run.back
    Stop()
    if out + back > 0 then
        ns.Print(string.format("%d into the bank, %d into your bags.", out, back))
    end
    if action == "pack" then
        ns.StartSort("bags", nil, nil, function() ns.StartSort("bank", bankType, nil, nil, true) end, true)
    else
        ns.StartSort("bags", nil, "sell", nil, true)
        ns.Print("sell run: auction items are at the top of your bags, vendor items at the bottom. Pack Bags when you come back.")
    end
end

local function Plan()
    local phase = PHASES[run.action][run.phase]
    if not phase then return Done() end
    local entries, empty, total = Read(run.bankType)
    local moves = ns.PlanPack(phase, entries, {
        bags = #empty[false], bank = #empty[true],
        keepFree = math.ceil(total * ns.FreePercent() / 100),
    }, ns.LoadoutMode())
    run.queue = {}
    for _, e in ipairs(moves) do
        local to = table.remove(empty[not e.inBank], 1)
        if not to then break end
        table.insert(run.queue, { from = e, to = to })
    end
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
    elseif e.inBank then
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
    run = { action = action, phase = 1, bankType = ns.ActiveBankType(), wait = 0, out = 0, back = 0 }
    driver:SetScript("OnUpdate", OnUpdate)
end

---------------------------------------------------------------------------
-- The button on the bank window, and its menu
---------------------------------------------------------------------------

local function ShowMenu(owner)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then return end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle("Bag Buddy")
        root:CreateButton("Pack Bags", function() ns.Pack("pack") end)
        root:CreateButton("Sell Run", function() ns.Pack("sell") end)
        root:CreateDivider()
        for _, l in ipairs(ns.LOADOUTS) do
            root:CreateRadio(l.label,
                function() return ns.LoadoutMode() == l.key end,
                function() ns.SetLoadoutMode(l.key) end)
        end
        root:CreateDivider()
        root:CreateCheckbox("Lock slots",
            function() return ns.lockMode end,
            function() ns.SetLockMode(not ns.lockMode) end):SetResponse(MenuResponse.Close)
        root:CreateButton("Open Bag Buddy", function() ns.OpenWindow("items") end)
    end)
end

-- the mode picker next to the button: the three loadouts (Pack Bags) or Selling (a sell run).
-- Selling is for this visit only; the loadout is the saved one.
local selling = false
local button, picker

local function ShowMode()
    if button then button:SetText(selling and "Sell Run" or "Pack Bags") end
    if picker then picker:GenerateMenu() end
end

local function CreatePicker(bank)
    local ok, dd = pcall(CreateFrame, "DropdownButton", nil, bank, "WowStyle1DropdownTemplate")
    if not ok then return end
    dd:SetWidth(140)
    dd:SetPoint("RIGHT", button, "LEFT", -6, 0)
    dd:SetupMenu(function(_, root)
        for _, l in ipairs(ns.LOADOUTS) do
            root:CreateRadio(l.label,
                function() return not selling and ns.LoadoutMode() == l.key end,
                function()
                    selling = false
                    ns.SetLoadoutMode(l.key)
                    ShowMode()
                end)
        end
        root:CreateRadio("Selling", function() return selling end, function()
            selling = true
            ShowMode()
        end)
    end)
    dd:SetSelectionText(function() return selling and "Selling" or ns.LoadoutLabel() end)
    return dd
end

local made = false
local function Setup()
    local bank = _G.BankFrame
    if made or not bank then return end
    made = true
    local b = CreateFrame("Button", "BagBuddyPackButton", bank, "UIPanelButtonTemplate")
    button = b
    b:SetSize(100, 22)
    b:SetText("Pack Bags")
    local search = _G.BankItemSearchBox
    if search then
        b:SetPoint("RIGHT", search, "LEFT", -12, 0)
    else
        b:SetPoint("TOPRIGHT", bank, "TOPRIGHT", -260, -30)
    end
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:SetScript("OnClick", function(self, mouse)
        if mouse == "RightButton" then ShowMenu(self) else ns.Pack(selling and "sell" or "pack") end
    end)
    picker = CreatePicker(bank)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        if selling then
            GameTooltip:SetText("Sell Run")
            GameTooltip:AddLine("Takes out everything to sell and puts what you keep into the bank.", 1, 1, 1, true)
        else
            GameTooltip:SetText("Pack Bags")
            GameTooltip:AddLine(string.format("Puts away what belongs in the bank, takes out what you carry for %s, then sorts both.",
                ns.LoadoutLabel()), 1, 1, 1, true)
        end
        GameTooltip:AddLine("Right-click: lock slots and more.", 0.7, 0.7, 0.7, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

ns.On("loaded", function()
    Setup()
    local events = CreateFrame("Frame")
    events:RegisterEvent("BANKFRAME_OPENED")
    events:RegisterEvent("BANKFRAME_CLOSED")
    events:SetScript("OnEvent", function(_, event)
        if event == "BANKFRAME_CLOSED" then
            selling = false
            ShowMode()
        else
            C_Timer.After(0, Setup)
        end
    end)
    ns.On("rulesChanged", ShowMode)
end)
