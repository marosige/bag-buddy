--[[
Bag Buddy - the bag window (docs/vision.md, "The bag window"; full mode). The game's combined bag
is ours to dress, never to replace:
- its name is Bag Buddy (not changeable: the addon's small advert) and its icon our logo;
- it opens where the game opens it, bottom right above the bag icon. It is locked there by default;
  unlocked (the icon's menu) it moves by its title and stays where you leave it, until you lock it
  or put it back.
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

local function Portrait()
    if bag.SetPortraitToAsset then
        pcall(bag.SetPortraitToAsset, bag, ns.UI.PORTRAIT)
    else
        local tex = bag.GetPortrait and bag:GetPortrait()
        if tex and tex.SetTexture then tex:SetTexture(ns.UI.PORTRAIT) end
    end
end

---------------------------------------------------------------------------
-- Position: the game's, or where you left it
---------------------------------------------------------------------------

function ns.BagLocked() return ns.db.bagLocked ~= false end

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

function ns.SetBagLocked(on)
    ns.db.bagLocked = on and true or false
end

-- back where the game puts it
function ns.ResetBagPosition()
    ns.db.bagPoint = nil
    if bag and bag:IsShown() and UpdateContainerFrameAnchors then UpdateContainerFrameAnchors() end
end

-- the title (our button over it, BagButton.lua) drags the window while it is unlocked
function ns.BagDragStart()
    if not bag or ns.BagLocked() or InCombatLockdown() then return end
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

ns.On("loaded", function()
    if not ns.Full() then return end
    bag = _G.ContainerFrameCombinedBags
    if not bag then return end
    if bag.UpdateName then hooksecurefunc(bag, "UpdateName", Title) end
    if bag.UpdateMiscellaneousFrames then hooksecurefunc(bag, "UpdateMiscellaneousFrames", Portrait) end
    bag:HookScript("OnShow", function() Title() Portrait() Place() end)
    if UpdateContainerFrameAnchors then hooksecurefunc("UpdateContainerFrameAnchors", Place) end
end)
