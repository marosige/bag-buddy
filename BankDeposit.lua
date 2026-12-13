--[[
Bag Buddy - "Deposit" button on the bank window: stores the crafting materials you carry (cloth, leather,
ore, herbs ... as set in the settings) in the open bank. Right-click it for the game's own menu: the
categories, lock mode, pick mode, sorting the bank around your locked slots.

What goes (the settings page lists the categories):
  trade goods by kind (class 7: cloth, leather, metal & stone, herb, elemental, enchanting, meat, other),
  gems (class 3), recipes (class 9) - each one only when its box is ticked.
Your own lists (pick mode: click an item in a bag to cycle it) beat the categories:
  always - deposited whatever it is; never - stays in the bags.
Never moved: quest items, the Hearthstone, locked slots.
]]

local ADDON, ns = ...

local HEARTHSTONE = 6948

-- trade goods subclass -> setting key and name
local TRADE = {
    [5] = { "bankCloth", "Cloth" }, [6] = { "bankLeather", "Leather" }, [7] = { "bankMetal", "Metal & Stone" },
    [8] = { "bankMeat", "Meat" }, [9] = { "bankHerb", "Herbs" }, [10] = { "bankElemental", "Elemental" },
    [12] = { "bankEnchanting", "Enchanting" },
}

---------------------------------------------------------------------------
-- The verdict on one item (pure): it = { itemID, classID, subClassID, isQuest }
-- Returns the name of its group ("Leather", "Your list" ...) or nil when it stays.
---------------------------------------------------------------------------
function ns.JudgeDeposit(it)
    if it.isQuest or it.itemID == HEARTHSTONE then return nil end
    local db = ns.db
    if db.bankNever[it.itemID] then return nil end
    if db.bankAlways[it.itemID] then return "Your list" end
    if it.classID == 7 then
        local t = TRADE[it.subClassID] or { "bankOther", "Trade goods" }
        if db[t[1]] then return t[2] end
    elseif it.classID == 3 then
        if db.bankGems then return "Gems" end
    elseif it.classID == 9 then
        if db.bankRecipes then return "Recipes" end
    end
    return nil
end

-- what in your bags would go
local function Collect(bankType)
    local list = {}
    for bag = 0, (NUM_BAG_SLOTS or 4) do
        for slot = 1, (C_Container.GetContainerNumSlots(bag) or 0) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.itemID and not info.isLocked and not ns.IsLocked(bag, slot) then
                local classID, subClassID = select(6, C_Item.GetItemInfoInstant(info.itemID))
                local q = C_Container.GetContainerItemQuestInfo and C_Container.GetContainerItemQuestInfo(bag, slot) or {}
                local group = ns.JudgeDeposit({
                    itemID = info.itemID, classID = classID, subClassID = subClassID,
                    isQuest = classID == 12 or q.isQuestItem,
                })
                if group then
                    -- the warband bank takes only items that are not bound to you
                    local allowed = true
                    if C_Bank and C_Bank.IsItemAllowedInBankType and ItemLocation then
                        local ok, result = pcall(C_Bank.IsItemAllowedInBankType, bankType, ItemLocation:CreateFromBagAndSlot(bag, slot))
                        if ok and result == false then allowed = false end
                    end
                    if allowed then
                        table.insert(list, { bag = bag, slot = slot, itemID = info.itemID, count = info.stackCount or 1, group = group })
                    end
                end
            end
        end
    end
    return list
end

---------------------------------------------------------------------------
-- Doing it: one item every 0.1 s, then a check of what did not fit
---------------------------------------------------------------------------

local mover = CreateFrame("Frame")
local queue, moved

local function Report(entries)
    local done, stayed, by = 0, 0, {}
    for _, e in ipairs(entries) do
        local info = C_Container.GetContainerItemInfo(e.bag, e.slot)
        if info and info.itemID == e.itemID and (info.stackCount or 1) == e.count then
            stayed = stayed + 1
        else
            done = done + 1
            by[e.group] = (by[e.group] or 0) + 1
        end
    end
    local parts = {}
    for group, n in pairs(by) do table.insert(parts, group .. " " .. n) end
    table.sort(parts)
    if done == 0 and stayed == 0 then
        ns.Print("nothing to deposit with the current rules.")
        return
    end
    local text = string.format("deposited %d item%s", done, done == 1 and "" or "s")
    if #parts > 0 then text = text .. " (" .. table.concat(parts, ", ") .. ")" end
    if stayed > 0 then text = text .. string.format("; %d did not fit", stayed) end
    ns.Print(text .. ".")
end

function ns.DepositNow()
    if queue then return end
    if not (_G.BankFrame and _G.BankFrame:IsShown()) then
        ns.Print("open the bank first.")
        return
    end
    if InCombatLockdown() then
        ns.Print("you can't do this in combat.")
        return
    end
    local bankType = ns.ActiveBankType()
    local entries = Collect(bankType)
    if #entries == 0 then
        ns.Print("nothing to deposit with the current rules.")
        return
    end
    queue = {}
    for _, e in ipairs(entries) do table.insert(queue, e) end
    local acc = 0
    mover:SetScript("OnUpdate", function(self, elapsed)
        acc = acc + elapsed
        if acc < 0.1 then return end
        acc = 0
        local e = table.remove(queue, 1)
        if not e then
            self:SetScript("OnUpdate", nil)
            -- give the server a moment, then see what moved
            C_Timer.After(0.8, function()
                Report(entries)
                queue = nil
            end)
            return
        end
        local info = C_Container.GetContainerItemInfo(e.bag, e.slot)
        if info and info.itemID == e.itemID and not info.isLocked then
            C_Container.UseContainerItem(e.bag, e.slot, nil, bankType)
        end
    end)
end

---------------------------------------------------------------------------
-- The button on the bank window, and its menu
---------------------------------------------------------------------------

local function ShowMenu(owner)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then return end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle("Deposit these")
        for _, c in ipairs(ns.DEPOSIT_CATS) do
            local item = root:CreateCheckbox(c.label,
                function() return ns.db[c.key] end,
                function() ns.db[c.key] = not ns.db[c.key] end)
            if MenuResponse and MenuResponse.Refresh then item:SetResponse(MenuResponse.Refresh) end
        end
        root:CreateDivider()
        root:CreateCheckbox("Pick items to always / never deposit",
            function() return ns.pickMode end,
            function() ns.SetPickMode(not ns.pickMode) end):SetResponse(MenuResponse.Close)
        root:CreateCheckbox("Lock slots (click a slot to lock it)",
            function() return ns.lockMode end,
            function() ns.SetLockMode(not ns.lockMode) end):SetResponse(MenuResponse.Close)
        root:CreateButton("Sort this bank around locked slots", function() ns.StartSort("bank") end)
        local lists = 0
        for _ in pairs(ns.db.bankAlways) do lists = lists + 1 end
        for _ in pairs(ns.db.bankNever) do lists = lists + 1 end
        if lists > 0 then
            root:CreateButton("Clear my always / never lists (" .. lists .. ")", function()
                wipe(ns.db.bankAlways)
                wipe(ns.db.bankNever)
                ns.RefreshLocks()
            end)
        end
    end)
end

local function Create(bank)
    local b = CreateFrame("Button", "BagBuddyDepositButton", bank, "UIPanelButtonTemplate")
    b:SetSize(96, 22)
    b:SetText("Deposit")
    if bank.CloseButton then
        b:SetPoint("RIGHT", bank.CloseButton, "LEFT", -2, 0)
    else
        b:SetPoint("TOPRIGHT", bank, "TOPRIGHT", -30, -4)
    end
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:SetScript("OnClick", function(self, mouse)
        if mouse == "RightButton" then ShowMenu(self) else ns.DepositNow() end
    end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText("Bag Buddy")
        GameTooltip:AddLine("Click: store your crafting materials in this bank.", 1, 1, 1, true)
        GameTooltip:AddLine("Right-click: what to store, lock slots, sort.", 0.7, 0.7, 0.7, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
end

local made = false
local function Setup()
    if made or not _G.BankFrame then return end
    made = true
    Create(_G.BankFrame)
    ns.WatchBank()
end

ns.On("loaded", function()
    Setup()
    -- if the bank window is not there yet, make the button when the bank is first opened
    local events = CreateFrame("Frame")
    events:RegisterEvent("BANKFRAME_OPENED")
    events:RegisterEvent("PLAYER_INTERACTION_MANAGER_FRAME_SHOW")
    events:SetScript("OnEvent", function() C_Timer.After(0, Setup) end)
end)
