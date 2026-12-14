--[[
Bag Buddy - locked slots.
A locked slot keeps what is in it: sorting (Bag Buddy's own, coming next) leaves it alone.
Lock mode (bag menu > Bag Buddy, or /bab lock): click a slot to lock or unlock it.
Locks are saved per character: BagBuddyDB.pins[Name-Realm]["bag:slot"] = itemID (0 = empty slot).
The marks and click catchers sit on the game's own item buttons; nothing of the game is replaced.
]]

local ADDON, ns = ...

ns.lockMode = false   -- click a slot to lock / unlock it
ns.pickMode = false   -- click an item to put it on the bank's always / never lists (BankDeposit.lua)
ns.ruleMode = false   -- click an item to say it is yours / not yours (Loadout.lua)

local frames = {}   -- the game's container frames we watch

local function CharKey()
    return (UnitName("player") or "?") .. "-" .. (GetRealmName() or "?")
end

local function Pins()
    local all = ns.db.pins
    all[CharKey()] = all[CharKey()] or {}
    return all[CharKey()]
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

-- pick mode: none -> always deposit -> never deposit -> none
local function Pick(bag, slot)
    local info = C_Container.GetContainerItemInfo(bag, slot)
    if not (info and info.itemID) then return end
    local id, link = info.itemID, info.hyperlink or ("item " .. info.itemID)
    local always, never = ns.db.bankAlways, ns.db.bankNever
    if always[id] then
        always[id], never[id] = nil, true
        ns.Print(link .. ": never deposited.")
    elseif never[id] then
        never[id] = nil
        ns.Print(link .. ": back to the default rules.")
    else
        always[id] = true
        ns.Print(link .. ": always deposited.")
    end
    ns.RefreshLocks()
end

-- rule mode: automatic -> mine -> not mine -> automatic
local function Rule(bag, slot)
    local info = C_Container.GetContainerItemInfo(bag, slot)
    if not (info and info.itemID) then return end
    local id, link, rules = info.itemID, info.hyperlink or ("item " .. info.itemID), ns.db.itemRule
    if rules[id] == "mine" then
        rules[id] = "notmine"
        ns.Print(link .. ": never yours.")
    elseif rules[id] then
        rules[id] = nil
        ns.Print(link .. ": automatic again.")
    else
        rules[id] = "mine"
        ns.Print(link .. ": always yours.")
    end
    ns.RefreshLocks()
end

local RULE_MARK = {
    mine = "|TInterface\\RaidFrame\\ReadyCheck-Ready:16|t",
    notmine = "|TInterface\\RaidFrame\\ReadyCheck-NotReady:16|t",
}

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

    -- pick mode: a green + (always deposit) or a red x (never deposit) in the corner
    local listFrame = CreateFrame("Frame", nil, button)
    listFrame:SetAllPoints(button)
    listFrame:SetFrameLevel(button:GetFrameLevel() + 6)
    listFrame:EnableMouse(false)
    listFrame.text = listFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    listFrame.text:SetPoint("BOTTOMLEFT", 3, 1)
    listFrame:Hide()
    button.bagBuddyList = listFrame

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
        if ns.ruleMode then Rule(bag, slot) elseif ns.pickMode then Pick(bag, slot) else Toggle(bag, slot) end
    end)
    catcher:Hide()
    button.bagBuddyCatcher = catcher
end

-- the game's junk coin in the top left corner of grey items worth selling (the game itself only
-- shows it while a vendor window is open)
local function RefreshCoin(button, bag, slot)
    local info = ns.db.showJunkCoin and C_Container.GetContainerItemInfo(bag, slot)
    local junk = info and info.quality == 0 and not info.hasNoValue or false
    if junk and not button.bagBuddyCoin then
        local holder = CreateFrame("Frame", nil, button)
        holder:SetAllPoints(button)
        holder:SetFrameLevel(button:GetFrameLevel() + 4)
        holder:EnableMouse(false)
        local coin = holder:CreateTexture(nil, "OVERLAY")
        coin:SetPoint("TOPLEFT", 1, 0)
        if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("bags-junkcoin") then
            coin:SetAtlas("bags-junkcoin", true)
        else
            coin:SetTexture("Interface\\MoneyFrame\\UI-GoldIcon")
            coin:SetSize(14, 14)
        end
        button.bagBuddyCoin = holder
    end
    if button.bagBuddyCoin then button.bagBuddyCoin:SetShown(junk) end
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
    local locked = ns.IsLocked(bag, slot)
    button.bagBuddyLock:SetShown(locked and ns.db.showLocks)
    for _, part in ipairs(button.bagBuddyLock.editParts) do part:SetShown(ns.lockMode) end
    -- lock mode: the yellow marks the slots you can still lock; locked ones keep their gold frame
    button.bagBuddyCatcher:SetShown(ns.lockMode or ns.pickMode or ns.ruleMode)
    button.bagBuddyCatcher.yellow:SetShown(ns.lockMode and not locked)
    local info = (ns.pickMode or ns.ruleMode) and C_Container.GetContainerItemInfo(bag, slot)
    local id = info and info.itemID
    local text = ns.ruleMode and RULE_MARK[id and ns.db.itemRule[id] or ""] or ns.pickMode and id and (ns.db.bankAlways[id] and "|cff40ff40+|r" or ns.db.bankNever[id] and "|cffff5050x|r") or nil
    button.bagBuddyList.text:SetText(text or "")
    button.bagBuddyList:SetShown(text ~= nil)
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

function ns.SetLockMode(on)
    ns.lockMode = on and true or false
    if on then ns.pickMode, ns.ruleMode = false, false end
    if on then
        ns.Print("lock mode on: click a slot to lock or unlock it. Turn it off in the bag menu or with /bab lock.")
    end
    ns.RefreshLocks()
end

function ns.SetPickMode(on)
    ns.pickMode = on and true or false
    if on then
        ns.lockMode, ns.ruleMode = false, false
        ns.Print("pick mode on: click an item to cycle it: always deposit (+), never deposit (x), default. Turn it off the same way, or with /bab pick.")
    end
    ns.RefreshLocks()
end

function ns.SetRuleMode(on)
    ns.ruleMode = on and true or false
    if on then
        ns.lockMode, ns.pickMode = false, false
        ns.Print("item rules on: click an item to cycle it: always yours / never yours / automatic. Turn it off the same way, or with /bab rules.")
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

-- lock / pick mode end with the last bag or bank window
local function EndModesWhenClosed()
    C_Timer.After(0, function()
        if not (ns.lockMode or ns.pickMode or ns.ruleMode) or AnyWindowShown() then return end
        ns.SetLockMode(false)
        ns.SetPickMode(false)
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

ns.WatchBank = WatchBank   -- the bank window may load later than we do

ns.On("loaded", function()
    Watch(_G.ContainerFrameCombinedBags)
    for i = 1, (NUM_CONTAINER_FRAMES or 13) do
        Watch(_G["ContainerFrame" .. i])
    end
    WatchBank()
    ns.On("settings", ns.RefreshLocks)
end)
