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

-- (owner, 0.1.354) the icon you picked, else our logo
local function Portrait()
    if not bag then return end
    local icon = ns.db.bagIcon or ns.UI.PORTRAIT
    if bag.SetPortraitToAsset then
        pcall(bag.SetPortraitToAsset, bag, icon)
    else
        local tex = bag.GetPortrait and bag:GetPortrait()
        if tex and tex.SetTexture then tex:SetTexture(icon) end
    end
end

-- (owner, 0.1.357-358) the bag window's icon on the action bar's backpack too, our logo included.
-- Only its icon texture, after the game's UpdateTextures: its bagIcon key stays the game's
local backpackHooked = false
local function BackpackIcon()
    local button = _G.MainMenuBarBackpackButton
    local icon = button and (button.icon or _G.MainMenuBarBackpackButtonIconTexture)
    if not (icon and icon.SetTexture) then return end
    if not backpackHooked and button.UpdateTextures then
        backpackHooked = true
        hooksecurefunc(button, "UpdateTextures", BackpackIcon)
    end
    -- (owner, 0.1.359: the round portrait was too small there) our logo as the bag alone
    local pick = ns.db.bagIcon
    icon:SetTexture((not pick or pick == ns.UI.PORTRAIT) and ns.UI.BACKPACK or pick)
end
ns.BackpackIcon = BackpackIcon

function ns.PickBagIcon()
    if not bag then return end
    ns.UI.PickIcon(bag, "The bag window's icon", ns.UI.IconChoices({ "Interface\\Buttons\\Button-Backpack-Up" }),
        ns.db.bagIcon, function(icon)
            ns.db.bagIcon = icon
            Portrait()
            BackpackIcon()
        end)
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
    if ns.RefreshBagStrip then ns.RefreshBagStrip() end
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
-- The header strip (vision: like the macOS menu bar: the icon, the name, then a strip of icons, the
-- X at the right end). The player picks the icons in the bag menu ("In the header").
---------------------------------------------------------------------------

local ICON = 18

-- the first picture the client has (every picture of ours falls back)
local function Pick(...)
    for i = 1, select("#", ...) do
        local path = select(i, ...)
        if not GetFileIDFromPath or GetFileIDFromPath(path) then return path end
    end
    return (select(1, ...))
end

local function CurrentLoadout()
    for _, l in ipairs(ns.LOADOUTS) do
        if l.key == ns.LoadoutMode() then return l end
    end
    return ns.LOADOUTS[1]
end

ns.BAG_STRIP = {
    { key = "loadout", label = "Loadout",
      icon = function() return CurrentLoadout().icon end,
      tip = function(t)
          t:SetText("Loadout: " .. CurrentLoadout().label)
          t:AddLine("Click to switch: Bag Buddy sorts for it at once.", 1, 1, 1, true)
      end,
      click = function(self)
          if not (MenuUtil and MenuUtil.CreateContextMenu) then return end
          MenuUtil.CreateContextMenu(self, function(_, root)
              root:CreateTitle("Loadout")
              for _, l in ipairs(ns.LOADOUTS) do
                  root:CreateRadio(ns.LoadoutText(l), function() return ns.LoadoutMode() == l.key end,
                      function() ns.UseLoadout(l.key) end):SetResponse(MenuResponse.Close)
              end
          end)
      end },
    { key = "cleanup", label = "Clean Up",
      icon = function() return "Interface\\Icons\\INV_Crate_01" end,
      tip = function(t)
          t:SetText("Clean Up")
          t:AddLine("What you can throw away or sell to make room.", 1, 1, 1, true)
      end,
      click = function() ns.OpenBest() end },
    { key = "bank", label = "Your bank",
      icon = function() return Pick("Interface\\Minimap\\Tracking\\Banker", "Interface\\Icons\\INV_Misc_Bag_10") end,
      tip = function(t)
          t:SetText("Your bank")
          t:AddLine("As you last saw it. The bag menu has your other characters too.", 1, 1, 1, true)
      end,
      click = function() ns.ShowItems(nil, "char") end },
    { key = "lock", label = "Lock the window",
      icon = function() return Pick("Interface\\PetBattles\\PetBattle-LockIcon", "Interface\\Icons\\INV_Misc_Key_03") end,
      lit = function() return ns.BagLocked() end,
      tip = function(t)
          t:SetText(ns.BagLocked() and "Locked" or "Unlocked")
          t:AddLine(ns.BagLocked() and "Click to unlock: then drag the title to move the window."
              or "Drag the title to move the window. Click to lock it.", 1, 1, 1, true)
      end,
      click = function() ns.SetBagLocked(not ns.BagLocked()) end },
}

function ns.InBagStrip(key)
    local strip = ns.db.bagStrip
    return strip and strip[key] and true or false
end

local strip, buttons = nil, {}

-- the name sits left, next to the icon (as the menu bar's), the strip right after it
local function PlaceTitle()
    local text = bag.GetTitleText and bag:GetTitleText() or (bag.TitleContainer and bag.TitleContainer.TitleText)
    local title, portrait = bag.TitleContainer, bag.GetPortrait and bag:GetPortrait()
    if not (text and title) then return end
    local left = tonumber((title:GetLeft()))
    local right = portrait and tonumber((portrait:GetRight()))
    local x = (left and right) and math.max(4, right - left + 6) or 4
    text:ClearAllPoints()
    text:SetPoint("LEFT", title, "LEFT", x, 0)
    if text.SetJustifyH then text:SetJustifyH("LEFT") end
    return text
end

function ns.RefreshBagStrip()
    if not bag then return end
    local text = PlaceTitle()
    if not strip then
        strip = CreateFrame("Frame", nil, bag)
        strip:SetSize(1, ICON)
    end
    local title = bag.TitleContainer
    strip:SetFrameLevel((title and title:GetFrameLevel() or bag:GetFrameLevel()) + 6)
    strip:ClearAllPoints()
    if text then
        strip:SetPoint("LEFT", text, "RIGHT", 10, 0)
    else
        strip:SetPoint("TOPLEFT", bag, "TOPLEFT", 160, -2)
    end
    local previous, shown = nil, 0
    for i, e in ipairs(ns.BAG_STRIP) do
        local b = buttons[i]
        if not b then
            b = CreateFrame("Button", nil, strip)
            b:SetSize(ICON, ICON)
            b.tex = b:CreateTexture(nil, "ARTWORK")
            b.tex:SetAllPoints()
            b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
            b:RegisterForClicks("LeftButtonUp")
            b:SetScript("OnClick", function(self) GameTooltip:Hide() e.click(self) ns.RefreshBagStrip() end)
            b:SetScript("OnEnter", function(self)
                GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
                e.tip(GameTooltip)
                GameTooltip:Show()
            end)
            b:SetScript("OnLeave", function() GameTooltip:Hide() end)
            buttons[i] = b
        end
        local on = ns.InBagStrip(e.key)
        b:SetShown(on)
        if on then
            local path = e.icon()
            b.tex:SetTexture(path)
            if path:find("\\Icons\\") then b.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92) else b.tex:SetTexCoord(0, 1, 0, 1) end
            local lit = not e.lit or e.lit()
            b.tex:SetDesaturated(not lit)
            b.tex:SetAlpha(lit and 1 or 0.6)
            b:ClearAllPoints()
            if previous then b:SetPoint("LEFT", previous, "RIGHT", 4, 0) else b:SetPoint("LEFT", strip, "LEFT", 0, 0) end
            previous, shown = b, shown + 1
        end
    end
    strip:SetShown(shown > 0)
end

function ns.SetInBagStrip(key, on)
    ns.db.bagStrip = ns.db.bagStrip or {}
    ns.db.bagStrip[key] = on and true or nil
    ns.RefreshBagStrip()
end

---------------------------------------------------------------------------

function ns.SetupBagWindow(frame)
    if bag or not frame then return end
    bag = frame
    if bag.UpdateName then hooksecurefunc(bag, "UpdateName", Title) end
    if bag.UpdateMiscellaneousFrames then hooksecurefunc(bag, "UpdateMiscellaneousFrames", Portrait) end
    bag:HookScript("OnShow", function() Title() Portrait() Place() ns.RefreshBagStrip() end)
    ns.On("rulesChanged", function() if bag:IsShown() then ns.RefreshBagStrip() end end)
    if UpdateContainerFrameAnchors then hooksecurefunc("UpdateContainerFrameAnchors", Place) end
    BackpackIcon()
end

ns.On("loaded", function()
    if ns.Full() then ns.SetupBagWindow(_G.ContainerFrameCombinedBags) end
end)
