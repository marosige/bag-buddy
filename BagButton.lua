--[[
Bag Buddy - a button left of the game's search box on the main bag window. It opens the review
windows: the quest items you no longer need, and what to drop or sell first to make room.
The game's search box starts a little further right (and is that much narrower) to give it room.
]]

local ADDON, ns = ...

local ICON_PATH = "Interface\\AddOns\\BagBuddy\\icon.tga"
local SHRINK = 34   -- the button (26) plus the search box's left border
local button

local function Create(sortButton)
    local b = CreateFrame("Button", "BagBuddyBagButton", sortButton)   -- follows the sort button: shown with it, moved with it
    b:SetSize(26, 26)
    b:SetPoint("RIGHT", sortButton, "LEFT", -2, 0)
    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetTexture(ICON_PATH)
    icon:SetPoint("TOPLEFT", 1, -1)
    icon:SetPoint("BOTTOMRIGHT", -1, 1)
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    b:SetScript("OnMouseDown", function() icon:SetPoint("TOPLEFT", 2, -2) icon:SetPoint("BOTTOMRIGHT", 0, 0) end)
    b:SetScript("OnMouseUp", function() icon:SetPoint("TOPLEFT", 1, -1) icon:SetPoint("BOTTOMRIGHT", -1, 1) end)
    b:SetScript("OnClick", function()
        if PlaySound and SOUNDKIT and SOUNDKIT.IG_BACKPACK_OPEN then PlaySound(SOUNDKIT.IG_BACKPACK_OPEN) end
        ns.OpenLast()
    end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Free up space")
        GameTooltip:AddLine("Quest items you no longer need, and what to drop or sell first.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
end

-- after the game has placed its search box: the button takes its left end
local function MakeRoom(frame)
    local box = _G.BagItemSearchBox
    if not (box and box.anchorBag == frame and box:IsShown()) then return end
    if InputUtil and InputUtil.IsGamepadUIEnabled and InputUtil.IsGamepadUIEnabled() then return end
    local width = box:GetWidth()
    local point, relativeTo, relativePoint, x, y = box:GetPoint(1)
    if not (point and width and width > SHRINK + 40) then return end
    -- the game sets the point again before every call, so the shift never adds up
    box:SetPoint(point, relativeTo, relativePoint, x + SHRINK, y)
    box:SetWidth(width - SHRINK)
    button:ClearAllPoints()
    button:SetPoint("LEFT", box, "LEFT", -SHRINK, 0)
end

local function Watch(frame)
    if not frame or type(frame.UpdateSearchBox) ~= "function" then return end
    hooksecurefunc(frame, "UpdateSearchBox", MakeRoom)
end

ns.On("loaded", function()
    local sort = _G.BagItemAutoSortButton
    if not sort then return end
    button = Create(sort)
    Watch(_G.ContainerFrameCombinedBags)
    for i = 1, (NUM_CONTAINER_FRAMES or 13) do
        Watch(_G["ContainerFrame" .. i])
    end
end)
