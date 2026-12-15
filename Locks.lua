--[[
Bag Buddy - locked slots, and the marks on the game's item buttons.
A locked slot keeps what is in it: no sort, Pack Bags or sell run touches it.
Lock mode (bag menu > Lock slots, or /bab lock): click a slot to lock or unlock it.
Locks are saved per character: BagBuddyDB.pins[Name-Realm]["bag:slot"] = itemID (0 = empty slot).
Items to sell get a mark in the corner (setting): the junk coin (vendor) or the auctioneer's coins
(auction house).
The marks and click catchers sit on the game's own item buttons; nothing of the game is replaced.
]]

local ADDON, ns = ...

ns.lockMode = false   -- click a slot to lock / unlock it
ns.ruleMode = false   -- click an item to choose its place

local frames = {}   -- the game's container frames we watch

local function Pins()
    local all, key = ns.db.pins, ns.CharKey()
    all[key] = all[key] or {}
    return all[key]
end

function ns.IsLocked(bag, slot)
    return Pins()[bag .. ":" .. slot] ~= nil
end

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
    return Enum and Enum.BankType and Enum.BankType.Character
end

-- bag ids of the bought tabs of a bank
function ns.BankBags(bankType)
    local ids = {}
    if C_Bank and C_Bank.FetchPurchasedBankTabData and bankType ~= nil then
        for _, tab in ipairs(C_Bank.FetchPurchasedBankTabData(bankType) or {}) do
            if tab.ID then table.insert(ids, tab.ID) end
        end
    end
    return ids
end

-- how many locked slots lie in these bags
function ns.LockedIn(bags)
    local set, n = {}, 0
    for _, b in ipairs(bags) do set[b] = true end
    for key in pairs(Pins()) do
        if set[tonumber(key:match("^(-?%d+):"))] then n = n + 1 end
    end
    return n
end

function ns.LockCount()
    local n = 0
    for _ in pairs(Pins()) do n = n + 1 end
    return n
end

---------------------------------------------------------------------------
-- Look: the game's own art when it has it, else a plain texture
---------------------------------------------------------------------------

local LOCK_ATLASES = { "AdventureMapIcon-Lock", "Garr_LockedBuilding", "VignetteLoot-locked" }
local LOCK_FILE = "Interface\\PetBattles\\PetBattle-LockIcon"

local function SetLockLook(tex)
    if C_Texture and C_Texture.GetAtlasInfo then
        for _, name in ipairs(LOCK_ATLASES) do
            if C_Texture.GetAtlasInfo(name) then
                tex:SetAtlas(name)
                return
            end
        end
    end
    tex:SetTexture(LOCK_FILE)
end
ns.SetLockLook = SetLockLook   -- (the Settings tab shows it too)

---------------------------------------------------------------------------
-- Marks and click catchers
---------------------------------------------------------------------------

local function Toggle(bag, slot)
    local pins = Pins()
    local key = bag .. ":" .. slot
    if pins[key] ~= nil then
        pins[key] = nil
    else
        local info = C_Container.GetContainerItemInfo(bag, slot)
        pins[key] = info and info.itemID or 0
    end
    ns.RefreshLocks()
end

local GOLD = { 1, 0.82, 0 }

local function Decorate(button)
    if button.bagBuddyLock then return end

    -- a locked slot always shows a lock on a dark disc; the gold frame and tint only in lock mode
    local mark = CreateFrame("Frame", nil, button)
    mark:SetAllPoints(button)
    mark:SetFrameLevel(button:GetFrameLevel() + 5)
    mark:EnableMouse(false)

    local editParts = {}
    mark.editParts = editParts

    local tint = mark:CreateTexture(nil, "OVERLAY", nil, 5)
    tint:SetAllPoints()
    tint:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.18)
    table.insert(editParts, tint)

    local function Edge(p1, p2, w, h)
        local t = mark:CreateTexture(nil, "OVERLAY", nil, 6)
        t:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 1)
        t:SetPoint(p1); t:SetPoint(p2)
        if w then t:SetWidth(w) end
        if h then t:SetHeight(h) end
        table.insert(editParts, t)
    end
    Edge("TOPLEFT", "TOPRIGHT", nil, 2)
    Edge("BOTTOMLEFT", "BOTTOMRIGHT", nil, 2)
    Edge("TOPLEFT", "BOTTOMLEFT", 2, nil)
    Edge("TOPRIGHT", "BOTTOMRIGHT", 2, nil)

    local disc = mark:CreateTexture(nil, "OVERLAY", nil, 6)
    disc:SetSize(20, 20)
    disc:SetPoint("TOPRIGHT", mark, "TOPRIGHT", 3, 3)
    disc:SetColorTexture(0, 0, 0, 0.75)
    local mask = mark:CreateMaskTexture()
    mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    mask:SetAllPoints(disc)
    disc:AddMaskTexture(mask)

    local lock = mark:CreateTexture(nil, "OVERLAY", nil, 7)
    lock:SetSize(16, 16)
    lock:SetPoint("CENTER", disc, "CENTER", 0, 0)
    SetLockLook(lock)

    mark:Hide()
    button.bagBuddyLock = mark

    -- a plain button over the slot, only shown in lock mode: the click never reaches the item
    local catcher = CreateFrame("Button", nil, button)
    catcher:SetAllPoints(button)
    catcher:SetFrameLevel(button:GetFrameLevel() + 10)
    catcher:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    local yellow = catcher:CreateTexture(nil, "OVERLAY")
    yellow:SetAllPoints()
    yellow:SetColorTexture(1, 0.82, 0, 0.22)
    catcher.yellow = yellow
    catcher:SetScript("OnClick", function(self)
        local bag, slot = BagSlot(self:GetParent())
        if not bag then return end
        if ns.ruleMode then
            local id = C_Container.GetContainerItemID(bag, slot)
            if id then
                local e = ns.PlaceOf(bag, slot)
                ns.RulePopup(id, e and e.group)
            end
            return
        end
        Toggle(bag, slot)
    end)
    catcher:Hide()
    button.bagBuddyCatcher = catcher
end

-- the top left corner: the game's junk coin on what you would sell to a vendor (the game itself
-- shows it on grey items only, and only while a vendor window is open); the auctioneer's coin stack on
-- what you would sell at the auction house; a yellow "!" on items a quest in your log uses; a red X on quest items
-- the Quest Items to Throw Away tab is sure you can throw away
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
    holder.x = holder:CreateTexture(nil, "OVERLAY")
    holder.x:SetPoint("TOPLEFT", 1, -1)
    holder.x:SetSize(15, 15)
    holder.x:SetTexture("Interface\\RaidFrame\\ReadyCheck-NotReady")   -- the game's red cross
    button.bagBuddyMark = holder
    return holder
end

-- the marks of one verdict (e: an entry Decide has seen, or nil) on any item button; inBank: no
-- banker mark (the bank view uses this too)
function ns.ShowMarks(button, e, inBank, carried)
    local discard = e and e.discard or false
    local sell = not discard and e and e.place == "sell" and e.sellTo or nil
    local coin, ah = sell == "vendor", sell == "ah"
    local active = e and e.active or false
    if active then coin, ah = false, false end
    -- (in the bags only: in the bank's own window it is there already)
    local bank = e and e.place == "bank" and not (active or discard or inBank) or false
    -- (in the bank, not in a view of someone's bags: it would leave the bank with Pack Bags)
    local back = e and e.place == "bags" and inBank and not (carried or active or discard) or false
    local any = coin or ah or active or discard or bank or back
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
    mark:SetShown(any)
end

local function RefreshCoin(button, bag, slot)
    local e = ns.Full() and ns.db.showCoin and ns.PlaceOf(bag, slot)
    ns.ShowMarks(button, e or nil, button.GetBankTabID ~= nil)
end

-- a slot the search greys out: our marks grey with it (owner)
local function Dim(button)
    local alpha = button.matchesSearch == false and 0.2 or 1
    if button.bagBuddyMark then button.bagBuddyMark:SetAlpha(alpha) end
    if button.bagBuddyLock then button.bagBuddyLock:SetAlpha(alpha) end
    -- the game's quest border is a pixel taller than its search shade: a yellow line showed under it
    local border = button.IconQuestTexture
    if type(border) == "table" then border:SetAlpha(alpha == 1 and 1 or 0) end
end

local function RefreshButton(button)
    local bag, slot = BagSlot(button)
    if not bag then return end
    Decorate(button)
    -- the bank's buttons are recycled by the game: redo our marks whenever one is refreshed
    if button.GetBankTabID and not button.bagBuddyHooked and button.Refresh then
        button.bagBuddyHooked = true
        hooksecurefunc(button, "Refresh", function(self) ns.RefreshOneButton(self) end)
    end
    RefreshCoin(button, bag, slot)
    if not button.bagBuddyDimHooked and button.SetMatchesSearch then
        button.bagBuddyDimHooked = true
        hooksecurefunc(button, "SetMatchesSearch", Dim)
    end
    Dim(button)
    local locked = ns.IsLocked(bag, slot)
    button.bagBuddyLock:SetShown(locked and ns.CanLock())
    for _, part in ipairs(button.bagBuddyLock.editParts) do part:SetShown(ns.lockMode) end
    -- lock mode: the yellow marks the slots you can still lock; locked ones keep their gold frame
    button.bagBuddyCatcher:SetShown(ns.lockMode or ns.ruleMode)
    local yellow = button.bagBuddyCatcher.yellow
    yellow:SetShown(ns.ruleMode or (ns.lockMode and not locked))
    -- (blue: set rules, yellow: lock slots)
    if ns.ruleMode then yellow:SetColorTexture(0.3, 0.6, 1, 0.22) else yellow:SetColorTexture(1, 0.82, 0, 0.22) end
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

function ns.RefreshLocks()
    for _, frame in ipairs(frames) do RefreshFrame(frame) end
    RefreshBank()
end

function ns.SetRuleMode(on)
    ns.ruleMode = on and true or false
    if on then
        ns.lockMode = false
        ns.Print("set rules on: click an item to choose where it goes. Turn it off in the bag menu or with /bab rules.")
    end
    ns.RefreshLocks()
end

function ns.SetLockMode(on)
    ns.lockMode = on and true or false
    if on then ns.ruleMode = false end
    if on then
        ns.Print("lock mode on: click a slot to lock or unlock it. Turn it off in the bag menu or with /bab lock.")
    end
    ns.RefreshLocks()
end

function ns.UnlockAll()
    wipe(Pins())
    ns.RefreshLocks()
end

---------------------------------------------------------------------------
-- Hook the game's bags
---------------------------------------------------------------------------

local function AnyWindowShown()
    for _, f in ipairs(frames) do
        if f:IsShown() then return true end
    end
    return _G.BankFrame ~= nil and _G.BankFrame:IsShown()
end

-- lock mode ends with the last bag or bank window
local function EndModesWhenClosed()
    C_Timer.After(0, function()
        if not (ns.lockMode or ns.ruleMode) or AnyWindowShown() then return end
        ns.SetLockMode(false)
        ns.SetRuleMode(false)
    end)
end

local function Watch(frame)
    if not frame or type(frame.UpdateItems) ~= "function" then return end
    table.insert(frames, frame)
    hooksecurefunc(frame, "UpdateItems", function(self) RefreshFrame(self) end)
    frame:HookScript("OnHide", EndModesWhenClosed)
end

-- the bank window: the game rebuilds its slot buttons when you change tab or page
local bankWatched = false
local function WatchBank()
    local bank = _G.BankFrame
    if not bank or bankWatched then return end
    bankWatched = true
    bank:HookScript("OnShow", function() C_Timer.After(0, RefreshBank) end)
    bank:HookScript("OnHide", EndModesWhenClosed)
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
    Watch(_G.ContainerFrameCombinedBags)
    for i = 1, (NUM_CONTAINER_FRAMES or 13) do
        Watch(_G["ContainerFrame" .. i])
    end
    WatchBank()
    ns.On("settings", ns.RefreshLocks)
    ns.On("placesChanged", ns.RefreshLocks)
    -- the bank window may be made later than we load
    local events = CreateFrame("Frame")
    events:RegisterEvent("BANKFRAME_OPENED")
    events:SetScript("OnEvent", function() C_Timer.After(0, WatchBank) end)
end)
