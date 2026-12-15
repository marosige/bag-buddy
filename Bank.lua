--[[
Bag Buddy - at the bank: Pack Bags (the Bag Buddy button, BagButton.lua) and the mode picker left of
the bank's search box.
  Pack Bags  what belongs in the bank (and what you'd sell at the auction house) goes in, what your
             loadout wants comes out, as much as the free space you keep allows; then both are sorted.
  Selling    (the picker) everything to sell comes out, what you carry goes in; the bags are sorted
             with auction items from the top and vendor items from the bottom.
  After a sell run or a Crafting pack your Hearthstone, camp things, tools and active quest items lie
  at the top left of the bank.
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
    -- a quest item of a quest in your log: "Leave where it is", except that a sell run and a Crafting
    -- pack bank it, and the next other pack takes it back out
    local function ActiveQuest(e) return e.group == "quest" and e.place == "stay" and e.active and not e.discard end
    local list = {}
    for _, e in ipairs(items) do
        local go
        if phase == "stash" then
            go = not e.inBank and (e.place == "bank" or e.sellTo == "ah" or (raid and Rubbish(e))
                or (mode == "craft" and ActiveQuest(e)))
        elseif phase == "take" then
            go = e.inBank and ((e.place == "bags" and not (raid and e.discard)) or (not raid and Rubbish(e))
                or (mode ~= "craft" and ActiveQuest(e)))
        elseif phase == "clear" then
            go = not e.inBank and (e.place == "bags" or e.place == "bank" or ActiveQuest(e))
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
    for _, e in ipairs(entries) do
        e.discard = discard[e.itemID]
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

local function Done()
    local action, bankType, out, back = run.action, run.bankType, run.out, run.back
    Stop()
    if out + back > 0 then
        ns.Print(string.format("%d into the bank, %d into your bags.", out, back))
    end
    if action == "pack" then
        ns.StartSort("bags", nil, nil, function() ns.StartSort("bank", bankType, nil, nil, true) end, true)
    else
        ns.StartSort("bags", nil, "sell", function() ns.StartSort("bank", bankType, nil, nil, true) end, true)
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

-- the mode picker: the three loadouts (Pack Bags) or Selling (a sell run). Selling is for this
-- visit only; the loadout is the saved one.
local selling = false
local SELLING = "|TInterface\\Icons\\INV_Misc_Coin_01:14|t Selling"
local SELL_RUN = "|TInterface\\Icons\\INV_Misc_Coin_01:14|t Sell Run"
local picker

-- the top of the bank in two rows (owner): "Pack for: <loadout>" on the left and a button that says
-- what it does on the right; under them the search box, then the items
local PACK_W, PICKER_W, EDGE, PORTRAIT, ROW = 120, 180, 12, 74, 30
-- the search box is as wide as the six middle columns of items (owner): 6 x 37 and 5 gaps of 13,
-- centred; its left border is drawn 5 outside the box
local SEARCH_W, BORDER = 6 * 37 + 5 * 13, 5

local function ShowMode()
    if picker then picker:GenerateMenu() end
    local button = _G.BagBuddyBankButton
    if button then button:SetText(selling and "Sell Run" or "Pack Bags") end
end

-- the button's right-click menu (owner): picking a loadout switches to it and does the work at once:
-- with the bank open it packs, else it sorts. A sell run needs the bank.
local function Use(key)
    selling = false
    ns.SetLoadoutMode(key)
    ShowMode()
    if ns.BankOpen() then ns.Pack("pack") else ns.StartSort("bags") end
end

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
        else
            root:CreateDivider()
            root:CreateButton("Make room", ns.OpenBest)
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
        ns.Pack(selling and "sell" or "pack")
    end
end

function ns.PackTooltip()
    if selling then return "Takes out everything to sell and puts what you keep into the bank." end
    return string.format("Puts away what belongs in the bank, takes out what you carry for %s, then sorts both.",
        ns.LoadoutLabel())
end

local function CreatePicker(bank)
    local ok, dd = pcall(CreateFrame, "DropdownButton", nil, bank, "WowStyle1DropdownTemplate")
    if not ok then return end
    dd:SetWidth(PICKER_W)
    local search = _G.BankItemSearchBox
    local panel = _G.BankPanel
    local sort = panel and panel.AutoSortButton
    local y
    if search then y = select(5, search:GetPoint(1)) end
    local height = bank.GetHeight and bank:GetHeight()
    if sort and type(y) == "number" and type(height) == "number" then
        -- the items' panel moves down a row and the window grows by it. The game sizes both again
        -- every time it draws the slots, so this follows each draw
        local function MakeRoomForSearch()
            local panelHeight = panel.GetHeight and panel:GetHeight()
            if type(panelHeight) ~= "number" then return end
            panel:ClearAllPoints()
            panel:SetPoint("TOPLEFT", bank, "TOPLEFT", 0, -ROW)
            bank:SetHeight(panelHeight + ROW)
        end
        MakeRoomForSearch()
        if panel.GenerateItemSlotsForSelectedTab then
            hooksecurefunc(panel, "GenerateItemSlotsForSelectedTab", MakeRoomForSearch)
        end
        -- our button lies on the game's cleanup button, its right edge there
        sort:ClearAllPoints()
        sort:SetPoint("RIGHT", bank, "TOPRIGHT", -EDGE, y - 10)
        local label = bank:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        label:SetPoint("LEFT", bank, "TOPLEFT", PORTRAIT, y - 10)
        label:SetText("Pack for:")
        dd:SetPoint("LEFT", label, "RIGHT", 8, 0)
        search:ClearAllPoints()
        search:SetWidth(SEARCH_W - BORDER)
        search:SetPoint("CENTER", bank, "TOP", BORDER / 2, y - 10 - ROW)
    else
        dd:SetPoint("TOPLEFT", bank, "TOPLEFT", PORTRAIT, -30)
    end
    ns.PACK_WIDTH = PACK_W
    dd:SetupMenu(function(_, root)
        for _, l in ipairs(ns.LOADOUTS) do
            root:CreateRadio(ns.LoadoutText(l),
                function() return not selling and ns.LoadoutMode() == l.key end,
                function()
                    selling = false
                    ns.SetLoadoutMode(l.key)
                    ShowMode()
                end)
        end
        root:CreateRadio(SELLING, function() return selling end, function()
            selling = true
            ShowMode()
        end)
    end)
    dd:SetSelectionText(function() if selling then return SELLING end
        for _, l in ipairs(ns.LOADOUTS) do
            if l.key == ns.LoadoutMode() then return ns.LoadoutText(l) end
        end
    end)
    return dd
end

local function Setup()
    local bank = _G.BankFrame
    if picker or not bank then return end
    picker = CreatePicker(bank)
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
            ShowMode()
        else
            C_Timer.After(0, Setup)
        end
    end)
    ns.On("rulesChanged", ShowMode)
end)
