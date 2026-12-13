--[[
Bag Buddy - a button next to the game's own cleanup (sort) button on the main bag window. It opens the
review windows: the quest items you no longer need, and what to drop or sell first to make room.
The game's search box starts further left (the game leaves a wide gap after the portrait) and ends
before the button.
]]

local ADDON, ns = ...

local ICON_PATH = "Interface\\AddOns\\BagBuddy\\icon.tga"
local SIZE = 26
local LEFT = 18   -- how much of the gap after the portrait the search box takes back (combined bag)
local GAP = 8     -- between the search box and the button
local button

local function Create(sortButton)
    local b = CreateFrame("Button", "BagBuddyBagButton", sortButton)   -- follows the sort button: shown with it, moved with it
    b:SetSize(SIZE, SIZE)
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
        ns.OpenBest()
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

-- after the game has placed its search box: less gap on the left, and it ends before our button
local function MakeRoom(frame)
    local box = _G.BagItemSearchBox
    if not (box and box.anchorBag == frame and box:IsShown()) then return end
    if InputUtil and InputUtil.IsGamepadUIEnabled and InputUtil.IsGamepadUIEnabled() then return end
    local width, frameWidth = box:GetWidth(), frame:GetWidth()
    local point, relativeTo, relativePoint, x, y = box:GetPoint(1)
    if not (point and width and frameWidth) then return end
    -- the game puts the sort button 9 from the right edge; ours sits 2 left of it
    local limit = frameWidth - 9 - _G.BagItemAutoSortButton:GetWidth() - 2 - SIZE - GAP
    -- only the combined bag has room on the left; the backpack's box already starts under the portrait
    local newX = x > 50 and x - LEFT or x
    local newWidth = math.min(x + width, limit) - newX
    if newWidth < 40 then return end
    -- the game sets the point again before every call, so the shift never adds up
    box:SetPoint(point, relativeTo, relativePoint, newX, y)
    box:SetWidth(newWidth)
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

---------------------------------------------------------------------------
-- The reagent bag opens and closes with the combined backpack (the game only does that on
-- shift, "open all bags"). Setting "openReagentBag"; off = the game's own behaviour.
---------------------------------------------------------------------------

local REAGENT_BAG = (Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag) or 5

-- one frame later: the game's "toggle all bags" counts the open bags while it closes them, and
-- closing the reagent bag in the middle of that would make it open everything again
local function Follow(combined)
    C_Timer.After(0, function()
        if not ns.db.openReagentBag or not (IsBagOpen and OpenBag and CloseBag) then return end
        local open = IsBagOpen(REAGENT_BAG)
        if combined:IsShown() then
            if not open and (C_Container.GetContainerNumSlots(REAGENT_BAG) or 0) > 0 then OpenBag(REAGENT_BAG) end
        elseif open then
            CloseBag(REAGENT_BAG)
        end
    end)
end

ns.On("loaded", function()
    local combined = _G.ContainerFrameCombinedBags
    if not (combined and combined.HookScript) then return end
    combined:HookScript("OnShow", Follow)
    combined:HookScript("OnHide", Follow)
end)
