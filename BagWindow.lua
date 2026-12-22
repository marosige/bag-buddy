--[[
Bag Buddy - the bag window (docs/vision.md, "The bag window"; full mode). The game's combined bag
is ours to dress, never to replace:
- its name is Bag Buddy (not changeable: the addon's small advert), where and as the game writes a
  bag's name (top centre, its own font and colour); its icon our logo, or the one you pick (a click
  on it);
- a gear in the header opens the settings;
- it opens where the game opens it, bottom right above the bag icon; dragged by its title it stays
  where you leave it, until Settings puts it back (owner, 0.1.368: no lock).
Only post-hooks and our own writes to the frame's position and texts: nothing of the game's is
replaced, and the game's anchoring still runs first.
]]

local ADDON, ns = ...

local NAME = "Bag Buddy"

local bag

local function Title()
    local text = bag.GetTitleText and bag:GetTitleText() or (bag.TitleContainer and bag.TitleContainer.TitleText)
    if text and text:GetText() ~= NAME then text:SetText(NAME) end
end

-- (owner, 0.1.354) the icon you picked, else our logo (0.1.402: the pair you chose)
local function Portrait()
    if not bag then return end
    local icon = ns.UI.BuddyIcon("bag", "window")
    if bag.SetPortraitToAsset then
        pcall(bag.SetPortraitToAsset, bag, icon)
    else
        local tex = bag.GetPortrait and bag:GetPortrait()
        if tex and tex.SetTexture then tex:SetTexture(icon) end
    end
end

-- (owner, 0.1.357-367) the bag window's icon on Bag Buddy's own bag bar too (Widget.lua), never on
-- the game's backpack button
local function BackpackIcon()
    if ns.RefreshBarIcons then ns.RefreshBarIcons() end
end

-- (owner, 0.1.372) Bag Buddy's own icon window, opened from the bag window's icon
function ns.PickBagIcon()
    if not bag then return end
    ns.OpenIconPicker(bag)
end

ns.On("icons", function()
    Portrait()
    BackpackIcon()
end)

---------------------------------------------------------------------------
-- Position: the game's, or where you left it
---------------------------------------------------------------------------

-- after the game anchors the bags (UpdateContainerFrameAnchors), ours goes where you left it
local function Place()
    local p = ns.db.bagPoint
    if not (bag and p) then return end
    -- kept in UIParent's units, set in the bag's own (the game scales the bags to the screen)
    local k = (tonumber((UIParent:GetEffectiveScale())) or 1) / (tonumber((bag:GetEffectiveScale())) or 1)
    bag:ClearAllPoints()
    bag:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", p.x * k, p.y * k)
end

local function Save()
    local scale = tonumber((bag:GetEffectiveScale())) or 1
    local parent = tonumber((UIParent:GetEffectiveScale())) or 1
    local left, bottom = tonumber((bag:GetLeft())), tonumber((bag:GetBottom()))
    if not (left and bottom) then return end
    -- in UIParent's units: the game sets the bag's own scale
    ns.db.bagPoint = { x = left * scale / parent, y = bottom * scale / parent }
    Place()
end

-- back where the game puts it
function ns.ResetBagPosition()
    ns.db.bagPoint = nil
    if bag and bag:IsShown() and UpdateContainerFrameAnchors then UpdateContainerFrameAnchors() end
end

-- the title (our button over it, BagButton.lua) drags the window
function ns.BagDragStart()
    if not bag or InCombatLockdown() then return end
    bag:StartMoving()
    bag.bagBuddyMoving = true
end

function ns.BagDragStop()
    if not (bag and bag.bagBuddyMoving) then return end
    bag.bagBuddyMoving = nil
    bag:StopMovingOrSizing()
    -- the game's layout cache would keep it otherwise; we keep it in our settings
    if bag.SetUserPlaced then pcall(bag.SetUserPlaced, bag, false) end
    Save()
end

---------------------------------------------------------------------------
-- The gear: the settings (as the game's own gear buttons, e.g. the quest log's)
---------------------------------------------------------------------------

local function Gear()
    local g = CreateFrame("Button", "BagBuddyBagSettingsButton", bag)
    local tex, hover = g:CreateTexture(nil, "ARTWORK"), g:CreateTexture(nil, "HIGHLIGHT")
    if ns.SetAtlas(tex, "questlog-icon-setting", true) and ns.SetAtlas(hover, "questlog-icon-setting", true) then
        g:SetSize(15, 16)
        hover:SetBlendMode("ADD")
        hover:SetAlpha(0.4)
    else
        g:SetSize(16, 16)
        tex:SetTexture("Interface\\Buttons\\UI-OptionsButton")
        tex:SetAllPoints()
        hover:SetTexture("Interface\\Buttons\\UI-Common-MouseHilight")
        hover:SetBlendMode("ADD")
        hover:SetAllPoints()
    end
    tex:SetPoint("CENTER")
    hover:SetPoint("CENTER")
    local close = bag.CloseButton
    if close then
        g:SetPoint("RIGHT", close, "LEFT", -2, 0)
    else
        g:SetPoint("TOPRIGHT", bag, "TOPRIGHT", -28, -5)
    end
    local title = bag.TitleContainer
    g:SetFrameLevel((tonumber((title or bag):GetFrameLevel()) or 1) + 6)
    g:RegisterForClicks("LeftButtonUp")
    g:SetScript("OnClick", function() GameTooltip:Hide() ns.OpenSettings() end)
    g:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(_G.SETTINGS or "Settings", 1, 1, 1)
        GameTooltip:Show()
    end)
    g:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return g
end

-- (owner, 0.1.369) your bags' free slots on the icon (Settings > Your bags > Free slots)
local counter
local function Count()
    if not (counter and bag:IsShown()) then return end
    local free, total = ns.FreeSlots()
    counter:Set(ns.db.showBagFree ~= false and free or nil, total, true)
end

---------------------------------------------------------------------------

function ns.SetupBagWindow(frame)
    if bag or not frame then return end
    bag = frame
    if bag.UpdateName then hooksecurefunc(bag, "UpdateName", Title) end
    if bag.UpdateMiscellaneousFrames then hooksecurefunc(bag, "UpdateMiscellaneousFrames", Portrait) end
    bag:HookScript("OnShow", function() Title() Portrait() Place() Count() end)
    Gear()
    -- (owner, 2026-12-21: no count on the bag's icon) the combined bag may have no GetPortrait: its icon button is the place then
    local portrait = (bag.GetPortrait and bag:GetPortrait()) or bag.PortraitButton
    if portrait then
        counter = ns.UI.FreeCount(bag, portrait)
        local events = CreateFrame("Frame")
        events:RegisterEvent("BAG_UPDATE_DELAYED")
        events:SetScript("OnEvent", Count)
        ns.On("settings", Count)
    end
    if UpdateContainerFrameAnchors then hooksecurefunc("UpdateContainerFrameAnchors", Place) end
    BackpackIcon()
end

ns.On("loaded", function()
    if ns.Full() then ns.SetupBagWindow(_G.ContainerFrameCombinedBags) end
end)
