--[[
Bag Buddy - the Pack Bags button: our icon in the place of the game's cleanup button, on the bags and
on the bank. Click: Pack Bags (with the bank open) or Sort Bags (without it: what goes to the bank
ends up at the bottom). Right-click: the Bag Buddy window, or the bank's menu.
On the combined bag the row reads: your bank, search box, loadout picker, Pack Bags. The row starts a
bit earlier, in the gap the game leaves after the portrait (separate bags have no room for the banker
button and the picker: there both are in the bag menu).
]]

local ADDON, ns = ...

local ICON_PATH = "Interface\\AddOns\\BagBuddy\\icon.tga"
local SIZE = 28
local LEFT = 18   -- how much of the gap after the portrait the search row takes back (combined bag)
local PICKER_W, GAP, MIN_SEARCH = 150, 6, 110

local function Tooltip(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    -- (Pack Bags only does that with the bank open: without it the button sorts)
    GameTooltip:SetText(ns.BankOpen() and "Pack Bags" or "Sort Bags")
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

local picker

local function Picker(frame)
    if picker then return picker end
    local ok, dd = pcall(CreateFrame, "DropdownButton", "BagBuddyBagLoadout", frame, "WowStyle1DropdownTemplate")
    if not ok then return nil end
    dd:SetWidth(PICKER_W)
    dd:SetupMenu(function(_, root)
        for _, l in ipairs(ns.LOADOUTS) do
            root:CreateRadio(ns.LoadoutText(l), function() return ns.LoadoutMode() == l.key end,
                function() ns.SetLoadoutMode(l.key) end)
        end
    end)
    ns.On("rulesChanged", function() dd:GenerateMenu() end)
    picker = dd
    return dd
end

-- is the banker button on the combined bag? (then the bag menu leaves it out)
function ns.BankButtonShown()
    return banker ~= nil and banker:IsVisible()
end

-- is the loadout picker on the combined bag? (then the bag menu leaves it out)
function ns.BagPickerShown()
    return picker ~= nil and picker:IsVisible()
end

local banker

-- "your bank": what it held when you last saw it (BankView.lua)
local function Banker(frame)
    if banker then return banker end
    local b = CreateFrame("Button", "BagBuddyBankViewButton", frame)
    b:SetSize(SIZE, SIZE)
    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetTexture("Interface\\Minimap\\Tracking\\Banker")
    icon:SetPoint("TOPLEFT", 1, -1)
    icon:SetPoint("BOTTOMRIGHT", -1, 1)
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    b:SetScript("OnClick", ns.ToggleBankView)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Your bank")
        GameTooltip:AddLine("What it held when you last saw it.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    banker = b
    return b
end

-- after the game has placed its search box: the banker button, the search box, then the picker
local function WidenSearch(frame)
    local box = _G.BagItemSearchBox
    if not (box and box.anchorBag == frame and box:IsShown()) then return end
    if InputUtil and InputUtil.IsGamepadUIEnabled and InputUtil.IsGamepadUIEnabled() then
        if picker then picker:Hide() end
        if banker then banker:Hide() end
        return
    end
    local width = box:GetWidth()
    local point, relativeTo, relativePoint, x, y = box:GetPoint(1)
    -- only the combined bag has room on the left; the backpack's box already starts under the portrait
    if not (point and width and x > 50) then return end
    -- the game sets the point again before every call, so the shift never adds up
    local start, stop = x - LEFT, x + width
    local b = stop - start >= SIZE + GAP + MIN_SEARCH and ns.ToggleBankView and Banker(frame) or nil
    if b then
        b:SetParent(frame)
        b:ClearAllPoints()
        -- (the search box's art reaches a little left of the box)
        b:SetPoint("LEFT", box, "LEFT", -SIZE - GAP - 2, 0)
        b:Show()
        start = start + SIZE + GAP
    elseif banker then
        banker:Hide()
    end
    local dd = stop - start >= PICKER_W + GAP + MIN_SEARCH and Picker(frame) or nil
    if dd then
        box:SetPoint(point, relativeTo, relativePoint, start, y)
        box:SetWidth(stop - start - PICKER_W - GAP)
        dd:SetParent(frame)
        dd:ClearAllPoints()
        dd:SetPoint("LEFT", box, "RIGHT", GAP, 0)
        dd:Show()
    else
        box:SetPoint(point, relativeTo, relativePoint, start, y)
        box:SetWidth(stop - start)
        if picker then picker:Hide() end
    end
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
