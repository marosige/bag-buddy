--[[
Bag Buddy - the Pack Bags button: our icon in the place of the game's cleanup button, on the bags and
on the bank. Click: Pack Bags (with the bank open) or Sort Bags (without it: what goes to the bank
ends up at the bottom). Right-click: the Bag Buddy window, or the bank's menu.
The search box stays the game's, where and as wide as the game puts it (owner). The loadout is
picked in the button's right-click menu (owner: it is what the sorting is for).
Owner: with Bag Buddy running the bags the game's bag menu has nothing
left that makes sense (which bag takes what, what the cleanup skips), so the combined bag's icon and
title open our menu instead: settings, lock slots, then you and your other characters with their
bags and banks. And Bag Buddy wants the combined bag.
]]

local ADDON, ns = ...

local ICON_PATH = "Interface\\AddOns\\BagBuddy\\icon.tga"
local SIZE = 28

local function Tooltip(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    -- (Pack Bags only does that with the bank open: without it the button sorts)
    GameTooltip:SetText(ns.BankOpen() and "Pack Bags" or "Sort Bags")
    if ns.BankOpen() then
        GameTooltip:AddLine(ns.PackTooltip(), 1, 1, 1, true)
        GameTooltip:AddLine("Right-click: switch loadout and pack, or Sell Run.", 0.7, 0.7, 0.7, true)
    else
        GameTooltip:AddLine("Sorts your bags. What belongs in the bank goes to the bottom.", 1, 1, 1, true)
        GameTooltip:AddLine("Right-click: switch loadout and sort, make room.", 0.7, 0.7, 0.7, true)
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
    b:SetSize(SIZE, SIZE)   -- where the game's button is, only the picture is ours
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

-- at the bank (owner): a red button with our icon and the words, so it is plain which one to press
local function Labelled(sortButton, name)
    local b = CreateFrame("Button", name, sortButton, "UIPanelButtonTemplate")
    sortButton:SetAlpha(0)
    sortButton:EnableMouse(false)
    b:SetIgnoreParentAlpha(true)
    b:SetSize(ns.PACK_WIDTH or 112, 24)
    b:SetPoint("RIGHT", sortButton, "RIGHT")
    b:SetFrameLevel(sortButton:GetFrameLevel() + 2)
    b:SetText("Pack Bags")
    local text = b:GetFontString()
    if text then
        text:ClearAllPoints()
        text:SetPoint("CENTER", 9, 0)
    end
    local icon = b:CreateTexture(nil, "OVERLAY")
    icon:SetTexture(ICON_PATH)
    icon:SetSize(18, 18)
    icon:SetPoint("LEFT", 6, 0)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:SetScript("OnClick", function(self, mouse) ns.PackClick(self, mouse) end)
    b:SetScript("OnEnter", Tooltip)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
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

-- as the game's tooltip on a bag's icon: the backpack, its key, "<Click for Bag Settings>"
local function MenuTooltip(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:SetText(_G.BACKPACK_TOOLTIP or "Backpack", 1, 1, 1)
    local key = GetBindingKey and GetBindingKey("TOGGLEBACKPACK")
    if key then GameTooltip:AppendText(" |cffffd100(" .. key .. ")|r") end
    GameTooltip:AddLine(_G.CLICK_BAG_SETTINGS or "<Click for Bag Settings>", 0.1, 1, 0.1)
    GameTooltip:Show()
end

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
        b:SetScript("OnEnter", MenuTooltip)
        b:SetScript("OnLeave", HideTooltip)
        table.insert(menuButtons, b)
    end
    Over(frame.PortraitButton, true)
    Over(frame.TitleContainer)
end

local bagButton, bankButton

local function SetupBank()
    local panel = _G.BankPanel
    if bankButton or not (panel and panel.AutoSortButton) then return end
    bankButton = Labelled(panel.AutoSortButton, "BagBuddyBankButton")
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
    end
    SetupBank()
    local events = CreateFrame("Frame")
    events:RegisterEvent("BANKFRAME_OPENED")
    events:SetScript("OnEvent", function() C_Timer.After(0, SetupBank) end)
end)
