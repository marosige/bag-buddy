--[[
Bag Buddy - locked slots.
A locked slot keeps what is in it: sorting (Bag Buddy's own, coming next) leaves it alone.
Lock mode (bag menu > Bag Buddy, or /bab lock): click a slot to lock or unlock it.
Locks are saved per character: BagBuddyDB.pins[Name-Realm]["bag:slot"] = itemID (0 = empty slot).
The marks and click catchers sit on the game's own item buttons; nothing of the game is replaced.
]]

local ADDON, ns = ...

ns.lockMode = false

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
        local parent = self:GetParent()
        Toggle(parent:GetBagID(), parent:GetID())
    end)
    catcher:Hide()
    button.bagBuddyCatcher = catcher
end

local function RefreshFrame(frame)
    if not (frame.EnumerateValidItems and frame:IsShown()) then return end
    for _, button in frame:EnumerateValidItems() do
        Decorate(button)
        local locked = ns.IsLocked(button:GetBagID(), button:GetID())
        button.bagBuddyLock:SetShown(locked and ns.db.showLocks)
        for _, part in ipairs(button.bagBuddyLock.editParts) do part:SetShown(ns.lockMode) end
        -- lock mode: the yellow marks the slots you can still lock; locked ones keep their gold frame
        button.bagBuddyCatcher:SetShown(ns.lockMode)
        button.bagBuddyCatcher.yellow:SetShown(not locked)
    end
end

function ns.RefreshLocks()
    for _, frame in ipairs(frames) do RefreshFrame(frame) end
end

function ns.SetLockMode(on)
    ns.lockMode = on and true or false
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

local function Watch(frame)
    if not frame or type(frame.UpdateItems) ~= "function" then return end
    table.insert(frames, frame)
    hooksecurefunc(frame, "UpdateItems", function(self) RefreshFrame(self) end)
    frame:HookScript("OnHide", function()
        -- lock mode ends with the last bag window
        C_Timer.After(0, function()
            if not ns.lockMode then return end
            for _, f in ipairs(frames) do
                if f:IsShown() then return end
            end
            ns.SetLockMode(false)
        end)
    end)
end

ns.On("loaded", function()
    Watch(_G.ContainerFrameCombinedBags)
    for i = 1, (NUM_CONTAINER_FRAMES or 13) do
        Watch(_G["ContainerFrame" .. i])
    end
    ns.On("settings", ns.RefreshLocks)
end)
