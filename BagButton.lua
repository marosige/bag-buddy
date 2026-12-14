--[[
Bag Buddy - the Pack Bags button: our icon in the place of the game's cleanup button, on the bags and
on the bank. Click: Pack Bags (with the bank open) or sort the bags (what goes to the bank ends up at
the bottom). Right-click: the Bag Buddy window, or the bank's menu.
The game's search box starts further left (the game leaves a wide gap after the portrait).
]]

local ADDON, ns = ...

local ICON_PATH = "Interface\\AddOns\\BagBuddy\\icon.tga"
local SIZE = 28
local LEFT = 18   -- how much of the gap after the portrait the search box takes back (combined bag)

local function Tooltip(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText("Pack Bags")
    if ns.BankOpen() then
        GameTooltip:AddLine(ns.PackTooltip(), 1, 1, 1, true)
        GameTooltip:AddLine("Right-click: lock slots and more.", 0.7, 0.7, 0.7, true)
    else
        GameTooltip:AddLine("Sorts your bags. What belongs in the bank goes to the bottom.", 1, 1, 1, true)
        GameTooltip:AddLine("Right-click: throw away or make room.", 0.7, 0.7, 0.7, true)
    end
    GameTooltip:Show()
end

-- our button lies on the game's cleanup button and follows it (shown with it, moved with it); the
-- game's own is left in place, invisible and not clickable
local function Replace(sortButton, name)
    local b = CreateFrame("Button", name, sortButton)
    sortButton:SetAlpha(0)
    sortButton:EnableMouse(false)
    b:SetIgnoreParentAlpha(true)
    b:SetSize(SIZE, SIZE)
    b:SetPoint("CENTER", sortButton, "CENTER")
    b:SetFrameLevel(sortButton:GetFrameLevel() + 2)
    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetTexture(ICON_PATH)
    icon:SetPoint("TOPLEFT", 1, -1)
    icon:SetPoint("BOTTOMRIGHT", -1, 1)
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:SetScript("OnMouseDown", function() icon:SetPoint("TOPLEFT", 2, -2) icon:SetPoint("BOTTOMRIGHT", 0, 0) end)
    b:SetScript("OnMouseUp", function() icon:SetPoint("TOPLEFT", 1, -1) icon:SetPoint("BOTTOMRIGHT", -1, 1) end)
    b:SetScript("OnClick", function(self, mouse) ns.PackClick(self, mouse) end)
    b:SetScript("OnEnter", Tooltip)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
end

-- after the game has placed its search box: less gap on the left
local function WidenSearch(frame)
    local box = _G.BagItemSearchBox
    if not (box and box.anchorBag == frame and box:IsShown()) then return end
    if InputUtil and InputUtil.IsGamepadUIEnabled and InputUtil.IsGamepadUIEnabled() then return end
    local width = box:GetWidth()
    local point, relativeTo, relativePoint, x, y = box:GetPoint(1)
    -- only the combined bag has room on the left; the backpack's box already starts under the portrait
    if not (point and width and x > 50) then return end
    -- the game sets the point again before every call, so the shift never adds up
    box:SetPoint(point, relativeTo, relativePoint, x - LEFT, y)
    box:SetWidth(width + LEFT)
end

local function Watch(frame)
    if not frame or type(frame.UpdateSearchBox) ~= "function" then return end
    hooksecurefunc(frame, "UpdateSearchBox", WidenSearch)
end

local bagButton, bankButton

local function SetupBank()
    local panel = _G.BankPanel
    if bankButton or not (panel and panel.AutoSortButton) then return end
    bankButton = Replace(panel.AutoSortButton, "BagBuddyBankButton")
end

ns.On("loaded", function()
    if not ns.Full() then return end
    local sort = _G.BagItemAutoSortButton
    if sort then
        bagButton = Replace(sort, "BagBuddyBagButton")
        Watch(_G.ContainerFrameCombinedBags)
        for i = 1, (NUM_CONTAINER_FRAMES or 13) do
            Watch(_G["ContainerFrame" .. i])
        end
    end
    SetupBank()
    local events = CreateFrame("Frame")
    events:RegisterEvent("BANKFRAME_OPENED")
    events:SetScript("OnEvent", function() C_Timer.After(0, SetupBank) end)
end)
