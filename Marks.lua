--[[
Bag Buddy - the marks on the game's item buttons (full mode, setting): where each item goes, in its
top left corner. The marks sit on the game's own buttons; nothing of the game is replaced.
]]

local ADDON, ns = ...

local frames = {}   -- the game's container frames we watch

-- bag id and slot of one of the game's item buttons: a bag window's, or a bank window's
local function BagSlot(button)
    if button.GetBankTabID and button.GetContainerSlotID then
        return button:GetBankTabID(), button:GetContainerSlotID()
    end
    if button.GetBagID then return button:GetBagID(), button:GetID() end
    return nil
end

-- the bank the open bank window shows (the character's or the warband's)
function ns.ActiveBankType()
    local frame = _G.BankFrame
    if frame and frame.GetActiveBankType then
        local ok, t = pcall(frame.GetActiveBankType, frame)
        if ok and t ~= nil then return t end
    end
end

-- bag ids of the bought tabs of a bank
function ns.BankBags(bankType)
    local ids = {}
    if not (C_Bank and C_Bank.FetchPurchasedBankTabData and bankType ~= nil) then return ids, false end
    local ok, tabs = pcall(C_Bank.FetchPurchasedBankTabData, bankType)
    if not ok or type(tabs) ~= "table" then return ids, false end
    local seen, count = {}, 0
    for k in pairs(tabs) do
        if type(k) ~= "number" or k < 1 or k % 1 ~= 0 then return {}, false end
        count = count + 1
    end
    for i = 1, count do
        local tab = tabs[i]
        local id = type(tab) == "table" and tab.ID
        if type(id) ~= "number" or id % 1 ~= 0 or seen[id] then return {}, false end
        local size = C_Container.GetContainerNumSlots(id)
        if type(size) ~= "number" or size <= 0 or size % 1 ~= 0 then return {}, false end
        seen[id] = true
        ids[i] = id
    end
    return ids, true
end

local function BankAccess(method, bankType)
    if not (ns.BankOpen() and bankType ~= nil and C_Bank and C_Bank[method]) then return false end
    local ok, allowed = pcall(C_Bank[method], bankType)
    return ok and allowed == true
end

function ns.CanViewBank(bankType)
    return BankAccess("CanViewBank", bankType)
end

function ns.CanUseBank(bankType)
    return BankAccess("CanUseBank", bankType)
end

function ns.BankDecisionSignature()
    if not ns.BankOpen() then return "closed" end
    local types = Enum and Enum.BankType or {}
    if types.Character == nil or types.Account == nil then return nil end
    local parts, seen = {}, {}
    for _, bankType in ipairs({ types.Character, types.Account }) do
        local view, use = ns.CanViewBank(bankType), ns.CanUseBank(bankType)
        local bags, complete = {}, false
        if view then bags, complete = ns.BankBags(bankType) end
        table.insert(parts, tostring(bankType) .. ":" .. tostring(view) .. ":" .. tostring(use) .. ":" .. tostring(complete))
        if view and complete then
            for _, bag in ipairs(bags) do
                if seen[bag] then return nil end
                seen[bag] = true
                table.insert(parts, tostring(bag) .. ":" .. tostring(C_Container.GetContainerNumSlots(bag)))
            end
        end
    end
    return table.concat(parts, "|")
end

-- the top left corner: the game's junk coin on what you would sell to a vendor (the game itself
-- shows it on grey items only, and only while a vendor window is open); the auctioneer's gavel on
-- what you would sell at the auction house; the banker's bag on what goes to the bank, the backpack
-- in the bank on what goes back to the bags; a yellow "!" on items a quest in your log uses; a trash can
-- on quest items the clean-up is sure you can throw away
local function Mark(button)
    if button.bagBuddyMark then return button.bagBuddyMark end
    local holder = CreateFrame("Frame", nil, button)
    holder:SetAllPoints(button)
    holder:SetFrameLevel(button:GetFrameLevel() + 4)
    holder:EnableMouse(false)
    holder.coin = holder:CreateTexture(nil, "OVERLAY")
    holder.coin:SetPoint("TOPLEFT", 1, 0)
    if not ns.SetAtlas(holder.coin, "bags-junkcoin", true) then
        holder.coin:SetTexture("Interface\\MoneyFrame\\UI-GoldIcon")
        holder.coin:SetSize(14, 14)
    end
    -- the auction house: the game's auctioneer icon, a gavel (owner: a money sack looked like the banker's bag)
    holder.ah = holder:CreateTexture(nil, "OVERLAY")
    holder.ah:SetPoint("TOPLEFT", 0, 0)
    holder.ah:SetSize(17, 17)
    holder.ah:SetTexture("Interface\\Minimap\\Tracking\\Auctioneer")
    -- an item a quest in your log uses: the yellow "!", the "?" once the quest only waits to be handed in
    holder.quest = holder:CreateTexture(nil, "OVERLAY")
    holder.quest:SetPoint("TOPLEFT", 0, 0)
    holder.quest:SetSize(16, 16)
    holder.quest:SetTexture("Interface\\GossipFrame\\ActiveQuestIcon")
    holder.bank = holder:CreateTexture(nil, "OVERLAY")   -- goes to the bank: the game's banker icon
    holder.bank:SetPoint("TOPLEFT", 0, 0)
    holder.bank:SetSize(17, 17)
    holder.bank:SetTexture("Interface\\Minimap\\Tracking\\Banker")
    holder.back = holder:CreateTexture(nil, "OVERLAY")   -- in the bank but meant for the bags: the game's backpack
    holder.back:SetPoint("TOPLEFT", 0, 0)
    holder.back:SetSize(17, 17)
    holder.back:SetTexture("Interface\\Buttons\\Button-Backpack-Up")
    -- for another of your characters: a letter (owner, 0.1.267; 0.1.361: the icon's own white, the
    -- pink is only the Send list's colour)
    holder.mail = holder:CreateTexture(nil, "OVERLAY")
    holder.mail:SetPoint("TOPLEFT", 1, -1)
    holder.mail:SetSize(15, 15)
    holder.mail:SetTexture("Interface\\Icons\\INV_Letter_15")
    holder.mail:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    holder.x = holder:CreateTexture(nil, "OVERLAY")
    holder.x:SetPoint("TOPLEFT", 1, -1)
    holder.x:SetSize(15, 15)
    -- (owner, 0.1.353) to throw away: the game's trash can (the housing UI's), else its red cross
    if not ns.SetAtlas(holder.x, "common-icon-delete") then
        holder.x:SetTexture("Interface\\RaidFrame\\ReadyCheck-NotReady")
    end
    button.bagBuddyMark = holder
    return holder
end

-- the marks of one verdict (e: an entry Decide has seen, or nil) on any item button; inBank: no
-- banker mark (the bank view uses this too); carried: a view of someone's bags (no backpack mark)
function ns.ShowMarks(button, e, inBank, carried)
    local discard = e and e.discard or false
    local sell = not discard and e and e.place == "sell" and e.sellTo or nil
    local coin, ah = sell == "vendor", sell == "ah"
    local active = e and e.active or false
    if active then coin, ah = false, false end
    -- (in the bags only: in the bank's own window it is there already)
    -- (owner, 0.1.351) meant for someone, in the bags and the bank: the letter, even with no one picked
    local mail = e and (e.place == "send" or e.sendList) and not (active or discard) or false
    local bank = e and e.place == "bank" and not (active or discard or inBank or mail) or false
    -- (in the bank, not in a view of someone's bags: it would leave the bank with Pack Bags)
    local back = e and e.place == "bags" and inBank and not (carried or active or discard) or false
    local any = coin or ah or active or discard or bank or back or mail
    if not (any or button.bagBuddyMark) then return end
    local mark = Mark(button)
    mark.coin:SetShown(coin)
    mark.ah:SetShown(ah)
    mark.x:SetShown(discard)
    if active then
        mark.quest:SetTexture(active == "turnin" and "Interface\\GossipFrame\\ActiveQuestIcon"
            or "Interface\\GossipFrame\\AvailableQuestIcon")
    end
    mark.quest:SetShown(active and true or false)
    mark.bank:SetShown(bank)
    mark.back:SetShown(back)
    mark.mail:SetShown(mail)
    mark:SetShown(any)
end

-- a slot the search greys out: our marks grey with it (owner)
local function Dim(button)
    local alpha = button.matchesSearch == false and 0.2 or 1
    if button.bagBuddyMark then button.bagBuddyMark:SetAlpha(alpha) end
    -- the game's quest border is a pixel taller than its search shade: a yellow line showed under it
    local border = button.IconQuestTexture
    if type(border) == "table" then border:SetAlpha(alpha == 1 and 1 or 0) end
end

-- at the bank: a gold glow on what Pack Bags would move (owner, 0.1.250; Bank.lua's preview)
local function MoveGlow(button, on)
    local g = button.bagBuddyMove
    if not g then
        if not on then return end
        g = CreateFrame("Frame", nil, button)
        g:SetAllPoints(button)
        g:SetFrameLevel(button:GetFrameLevel() + 3)
        g:EnableMouse(false)
        local size = tonumber(button:GetWidth()) or 37
        g.tex = g:CreateTexture(nil, "OVERLAY")
        g.tex:SetPoint("CENTER")
        g.tex:SetSize(size * 1.75, size * 1.75)
        g.tex:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
        g.tex:SetBlendMode("ADD")
        g.tex:SetVertexColor(1, 0.82, 0.2, 0.9)
        button.bagBuddyMove = g
    end
    g:SetShown(on)
end

function ns.ShowMoveGlow(button, bag, slot)
    MoveGlow(button, ns.WillMove ~= nil and ns.WillMove(bag, slot))
end

-- Bank Buddy's open pocket kind (owner, 0.1.250: no marks swapped on hover, it flickered): a border
-- in the kind's colour around the items its pockets hold (an item or its category), faint when none
-- of them lives in your loadout. The other marks stay; the gold glow of Pack Bags sits outside it
function ns.ShowPocketBorder(button, e)
    local kind = ns.pocketKind
    local found, live
    if kind and e and ns.PocketOfKind then
        found, live = ns.PocketOfKind(e, kind)
    end
    local f = button.bagBuddyPocket
    if not f then
        if not found then return end
        f = CreateFrame("Frame", nil, button)
        f:SetAllPoints(button)
        f:SetFrameLevel(button:GetFrameLevel() + 3)
        f:EnableMouse(false)
        -- (owner, 0.1.256: the frame of 0.1.255 looked like a green / blue quality border) a solid
        -- ring outside the slot, where no quality border goes, a glow around it, a light wash over the
        -- icon and the kind's own picture small in the top right corner
        f.ring = {}
        local T = 2
        for i, side in ipairs({
            { "TOPLEFT", -T, T, "TOPRIGHT", T, 0 },          -- top
            { "BOTTOMLEFT", -T, 0, "BOTTOMRIGHT", T, -T },   -- bottom
            { "TOPLEFT", -T, 0, "BOTTOMLEFT", 0, 0 },        -- left
            { "TOPRIGHT", 0, 0, "BOTTOMRIGHT", T, 0 },       -- right
        }) do
            local t = f:CreateTexture(nil, "OVERLAY", nil, 3)
            t:SetPoint(side[1], button, side[1], side[2], side[3])
            t:SetPoint(side[4], button, side[4], side[5], side[6])
            f.ring[i] = t
        end
        f.wash = f:CreateTexture(nil, "OVERLAY", nil, 1)
        f.wash:SetAllPoints()
        f.wash:SetTexture("Interface\\Buttons\\ButtonHilight-Square")
        f.wash:SetBlendMode("ADD")
        local size = tonumber(button:GetWidth()) or 37
        f.glow = f:CreateTexture(nil, "OVERLAY", nil, 0)
        f.glow:SetPoint("CENTER")
        f.glow:SetSize(size * 1.65, size * 1.65)
        f.glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
        f.glow:SetBlendMode("ADD")
        f.back = f:CreateTexture(nil, "OVERLAY", nil, 4)
        f.back:SetPoint("TOPRIGHT", 1, 1)
        f.back:SetSize(15, 15)
        f.icon = f:CreateTexture(nil, "OVERLAY", nil, 5)
        f.icon:SetPoint("TOPLEFT", f.back, "TOPLEFT", 1, -1)
        f.icon:SetPoint("BOTTOMRIGHT", f.back, "BOTTOMRIGHT", -1, 1)
        button.bagBuddyPocket = f
    end
    if found then
        local c = ns.POCKET_KIND[kind].color
        local a = live and 1 or 0.55
        for _, t in ipairs(f.ring) do t:SetColorTexture(c[1], c[2], c[3], a) end
        f.wash:SetVertexColor(c[1], c[2], c[3], live and 0.3 or 0.12)
        f.glow:SetVertexColor(c[1], c[2], c[3], live and 1 or 0.4)
        f.back:SetColorTexture(c[1], c[2], c[3], a)
        f.icon:SetTexture(ns.PocketIcon(kind))
        f.icon:SetDesaturated(not live)
    end
    f:SetShown(found and true or false)
end

-- The game draws a quest item's big "!" (it begins a quest you are not on) or its border in the update of
-- its own item buttons; the slots of ours, filled by hand (Bank Buddy's "Your bags", the reagent and key
-- slots), asked for it in no place, so the Craftsman's Writ had its "!" in the bank and none in your bags
-- (owner, 0.1.418). The game's own method, with the facts it asks the game for: no quest log of ours
-- decides, and an emptied slot clears what the last item left.
function ns.UpdateQuestOverlay(button, bag, slot)
    if not (button.UpdateQuestItem and button.IconQuestTexture) then return end
    local ok, info = pcall(C_Container.GetContainerItemQuestInfo, bag, slot)
    if not ok or type(info) ~= "table" then info = {} end
    button:UpdateQuestItem(info.isQuestItem, info.questID, info.isActive)
end

local function RefreshButton(button)
    local bag, slot = BagSlot(button)
    if not bag then return end
    if ns.Full() then ns.ShowMoveGlow(button, bag, slot) end
    -- (owner, 2026-12-22) the bank's empty slots look like the game's combined bag's: the bag they lie in
    if ns.Full() and button.GetBankTabID and button.Background then
        local empty = not C_Container.GetContainerItemInfo(bag, slot)
        ns.UI.EmptyBagLook(button, button.Background, empty and ns.BankSlotPicture(bag) or nil)
    end
    -- the bank's buttons are recycled by the game: redo our marks whenever one is refreshed
    if button.GetBankTabID and not button.bagBuddyHooked and button.Refresh then
        button.bagBuddyHooked = true
        hooksecurefunc(button, "Refresh", function(self) ns.RefreshOneButton(self) end)
    end
    local e = ns.Full() and (ns.db.showCoin or ns.pocketKind) and ns.ShownPlace(bag, slot)
    ns.ShowMarks(button, ns.db.showCoin and e or nil, button.GetBankTabID ~= nil)
    if ns.Full() then ns.ShowPocketBorder(button, e or nil) end
    -- (owner, 0.1.336) a bag that holds items dropped on an empty slot: Bag Buddy takes it off
    -- (after the game's own handler, which refuses it and leaves it on the cursor)
    if not button.bagBuddyDropHooked and button.HookScript and not button.GetBankTabID then
        button.bagBuddyDropHooked = true
        local function Dropped(self, mouse)
            if mouse == "RightButton" then return end
            -- (an item of the saved bank was at the mouse: the click picked up what lies here, back with it)
            if ns.RefuseHeld and ns.RefuseHeld() then
                if CursorHasItem() then ClearCursor() end
                return
            end
            if not CursorHasItem() or not ns.TakeOffBagOnDrop then return end
            local b, s = BagSlot(self)
            if b then ns.TakeOffBagOnDrop(b, s) end
        end
        button:HookScript("OnReceiveDrag", Dropped)
        button:HookScript("OnClick", Dropped)
    end
    if not button.bagBuddyDimHooked and button.SetMatchesSearch then
        button.bagBuddyDimHooked = true
        hooksecurefunc(button, "SetMatchesSearch", Dim)
    end
    Dim(button)
    if button.GetBankTabID and ns.RefreshBankGearMark then ns.RefreshBankGearMark(button, bag, slot) end
end
ns.RefreshOneButton = RefreshButton

local function RefreshFrame(frame)
    if not (frame.EnumerateValidItems and frame:IsShown()) then return end
    for _, button in frame:EnumerateValidItems() do RefreshButton(button) end
end

local function RefreshBank()
    local panel = _G.BankPanel
    if not (panel and panel.EnumerateValidItems and panel:IsShown()) then return end
    local ok, iter, a, b = pcall(panel.EnumerateValidItems, panel)
    if not ok then return end
    -- the bank's list comes from a frame pool: the button is the key (the value is just "true"),
    -- unlike the bag windows' (index, button)
    for button in iter, a, b do RefreshButton(button) end
end

function ns.RefreshMarks()
    for _, frame in ipairs(frames) do RefreshFrame(frame) end
    RefreshBank()
end

---------------------------------------------------------------------------
-- Hook the game's bags
---------------------------------------------------------------------------

local function Watch(frame)
    if not frame or type(frame.UpdateItems) ~= "function" then return end
    table.insert(frames, frame)
    hooksecurefunc(frame, "UpdateItems", function(self) RefreshFrame(self) end)
end

-- the bank window: the game rebuilds its slot buttons when you change tab or page
local bankWatched = false
local function WatchBank()
    local bank = _G.BankFrame
    if not bank or bankWatched then return end
    bankWatched = true
    bank:HookScript("OnShow", function() C_Timer.After(0, RefreshBank) end)
    local panel = _G.BankPanel
    if panel then
        for _, name in ipairs({ "RefreshAllItems", "GenerateItemSlotsForSelectedTab", "Reset" }) do
            if type(panel[name]) == "function" then
                hooksecurefunc(panel, name, function() C_Timer.After(0, RefreshBank) end)
            end
        end
    end
    if EventRegistry and EventRegistry.RegisterCallback then
        for _, ev in ipairs({ "BankPanelMixin.TriggerSetTabEffects", "BankPanelMixin.PageInfoChanged" }) do
            EventRegistry:RegisterCallback(ev, function() C_Timer.After(0, RefreshBank) end, ns)
        end
    end
end

ns.On("loaded", function()
    -- (only when Bag Buddy runs the bags: the sidekick mode leaves the game's buttons alone)
    if not ns.Full() then return end
    Watch(_G.ContainerFrameCombinedBags)
    for i = 1, (NUM_CONTAINER_FRAMES or 13) do
        Watch(_G["ContainerFrame" .. i])
    end
    WatchBank()
    ns.On("settings", ns.RefreshMarks)
    ns.On("placesChanged", ns.RefreshMarks)
    -- (a pack or a sort has ended: what its last moves left to redraw)
    ns.On("inventoryAction", function() if not ns.InventoryBusy() then ns.RefreshMarks() end end)
    -- the bank window may be made later than we load
    local events = CreateFrame("Frame")
    events:RegisterEvent("BANKFRAME_OPENED")
    events:SetScript("OnEvent", function() C_Timer.After(0, WatchBank) end)
end)
