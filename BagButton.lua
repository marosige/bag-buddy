--[[
Bag Buddy - the Pack Bags button: our icon in the place of the game's cleanup button, on the bags and
on the bank. Click: Pack Bags (with the bank open) or Sort Bags (without it: what goes to the bank
ends up at the bottom). Right-click: the Bag Buddy window, or the bank's menu.
On the combined bag the row reads: search box, loadout picker, Pack Bags. The row starts a bit
earlier, in the gap the game leaves after the portrait (separate bags have no room for the picker:
there it is in the bag menu). Owner: with Bag Buddy running the bags the game's bag menu has nothing
left that makes sense (which bag takes what, what the cleanup skips), so the combined bag's icon and
title open our menu instead: settings, lock slots, then you and your other characters with their
bags and banks. And Bag Buddy wants the combined bag.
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

-- is the loadout picker on the combined bag? (then the bag menu leaves it out)
function ns.BagPickerShown()
    return picker ~= nil and picker:IsVisible()
end

local function HideTooltip() GameTooltip:Hide() end

-- a character's name in its class colour, with its class icon (and its realm when not yours)
local function CharText(c)
    local name = c.name
    if c.realm and c.realm ~= GetRealmName() then name = name .. " - " .. c.realm end
    local color = c.class and C_ClassColor and C_ClassColor.GetClassColor and C_ClassColor.GetClassColor(c.class)
    if color then name = color:WrapTextInColorCode(name) end
    local atlas = c.class and ("classicon-" .. c.class:lower())
    if atlas and C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas) then
        name = "|A:" .. atlas .. ":16:16|a " .. name
    end
    return name
end

local BAGS_TEXT = "|TInterface\\Icons\\INV_Misc_Bag_08:14|t Bags"
local BANK_TEXT = "|TInterface\\Minimap\\Tracking\\Banker:16|t Bank"

-- the menu under the combined bag's icon: settings, lock slots, then every character with what you
-- can look into (no submenus: owner)
function ns.BagMenuOpen(owner)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then return ns.OpenWindow("settings") end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        if root.SetScrollMode then root:SetScrollMode(500) end
        root:CreateButton("Bag Buddy settings", function() ns.OpenWindow("settings") end)
        root:CreateCheckbox("Lock slots",
            function() return ns.lockMode end,
            function() ns.SetLockMode(not ns.lockMode) end):SetResponse(MenuResponse.Close)
        local locked = ns.LockCount()
        if locked > 0 then root:CreateButton("Unlock all slots (" .. locked .. ")", ns.UnlockAll) end
        root:CreateDivider()
        local _, class = UnitClass("player")
        root:CreateTitle(CharText({ name = ns.FullName(), class = class }))
        root:CreateButton(BANK_TEXT, function() ns.ShowItems(nil, "char") end)
        if ns.BankLayout("warband") then
            root:CreateButton(_G.ACCOUNT_BANK_PANEL_TITLE or "Warband Bank", function() ns.ShowItems(nil, "warband") end)
        end
        for _, c in ipairs(ns.OtherCharacters()) do
            root:CreateDivider()
            root:CreateTitle(CharText(c))
            if ns.BankLayout("bags", c.key) then
                root:CreateButton(BAGS_TEXT, function() ns.ShowItems(c.key, "bags") end)
            end
            if ns.BankLayout("char", c.key) then
                root:CreateButton(BANK_TEXT, function() ns.ShowItems(c.key, "char") end)
            end
        end
    end)
end

local menuButtons

-- the combined bag's icon and title (a button that passes its clicks to the icon) open the game's
-- bag menu: they take no clicks (only EnableMouse: nothing of the game's is written, so nothing is
-- tainted), and buttons of ours in their place open our menu
local function TakeBagMenu(frame)
    if menuButtons or not frame.PortraitButton then return end
    frame.PortraitButton:EnableMouse(false)
    for _, child in ipairs({ frame:GetChildren() }) do
        if child.routeToSibling == "PortraitButton" then child:EnableMouse(false) end
    end
    menuButtons = {}
    local function Over(region, lit)
        if not region then return end
        local b = CreateFrame("Button", nil, frame)
        b:SetAllPoints(region)
        local title = frame.TitleContainer
        b:SetFrameLevel((title and title:GetFrameLevel() or frame:GetFrameLevel()) + 2)
        if lit then b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight", "ADD") end
        b:SetScript("OnClick", function(self) ns.BagMenuOpen(self) end)
        b:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText("Bag Buddy")
            GameTooltip:AddLine("Settings, lock slots, your characters.", 1, 1, 1)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", HideTooltip)
        table.insert(menuButtons, b)
    end
    Over(frame.PortraitButton, true)
    Over(frame.TitleContainer)
end

-- after the game has placed its search box: the search box, then the picker
local function WidenSearch(frame)
    local box = _G.BagItemSearchBox
    if not (box and box.anchorBag == frame and box:IsShown()) then return end
    if InputUtil and InputUtil.IsGamepadUIEnabled and InputUtil.IsGamepadUIEnabled() then
        if picker then picker:Hide() end
        return
    end
    local width = box:GetWidth()
    local point, relativeTo, relativePoint, x, y = box:GetPoint(1)
    -- only the combined bag has room on the left; the backpack's box already starts under the portrait
    if not (point and width and x > 50) then return end
    -- the game sets the point again before every call, so the shift never adds up
    local start, stop = x - LEFT, x + width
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

-- the combined bag when Bag Buddy runs it: our menu under its icon and title
function ns.SetupCombinedBag(frame)
    TakeBagMenu(frame)
end

ns.On("loaded", function()
    if not ns.Full() then return end
    local sort = _G.BagItemAutoSortButton
    if _G.ContainerFrameCombinedBags then ns.SetupCombinedBag(_G.ContainerFrameCombinedBags) end
    -- separate bags: one line, the first time the backpack opens, how to combine them (the game's own
    -- menu entry: setting its "combinedBags" from here would run the game's bag code tainted)
    local backpack, told = _G.ContainerFrame1, false
    if backpack then
        backpack:HookScript("OnShow", function()
            local manager = _G.ContainerFrameSettingsManager
            if told or not (manager and manager.IsUsingCombinedBags) or manager:IsUsingCombinedBags() then return end
            told = true
            ns.Print("Bag Buddy runs the combined bag. Click the backpack's icon (top left) and choose "
                .. (_G.BAG_COMMAND_CONVERT_TO_COMBINED or "Convert to combined bag") .. ".")
        end)
    end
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
