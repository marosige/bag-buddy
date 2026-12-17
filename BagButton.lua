--[[
Bag Buddy - the bag window's buttons (owner, 0.1.368). Beside the search box, in the place of the
game's cleanup button: "Sort Bags" in the game's own look (its picture, its size) sorts your bags as
Bag Buddy does, bags only, bank open or not; left of it "Clean Up" opens the Clean Up window (what
you can throw away or sell to make room: nothing goes until you choose). The search box ends left of
them. The combined bag's icon and title take no clicks of the game's (its bag menu has nothing that
makes sense with Bag Buddy): ours over them. The icon opens the icon picker; the title drags the
window. No right-click menus: the gear in the header opens the settings (BagWindow.lua). And Bag
Buddy wants the combined bag.
]]

local ADDON, ns = ...

local W, H = 28, 26   -- (the game's cleanup button)

local function Tip(self, title, line)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(title, 1, 1, 1)
    GameTooltip:AddLine(line, nil, nil, nil, true)
    GameTooltip:Show()
end

local function Hilight(b)
    local hover = b:CreateTexture(nil, "HIGHLIGHT")
    hover:SetTexture("Interface\\Buttons\\ButtonHilight-Square")
    hover:SetBlendMode("ADD")
    hover:SetSize(24, 23)
    hover:SetPoint("CENTER")
end

-- Sort Bags: the game's cleanup button's own pictures on our button, on top of it; the game's stays
-- in place, invisible and not clickable
local function SortButton(game)
    local b = CreateFrame("Button", "BagBuddySortButton", game)
    game:SetAlpha(0)
    game:EnableMouse(false)
    b:SetIgnoreParentAlpha(true)
    b:SetSize(W, H)
    b:SetPoint("CENTER", game, "CENTER")
    b:SetFrameLevel((tonumber((game:GetFrameLevel())) or 1) + 2)
    local up, down = b:CreateTexture(nil, "ARTWORK"), b:CreateTexture(nil, "ARTWORK")
    up:SetAllPoints()
    down:SetAllPoints()
    if ns.SetAtlas(up, "bags-button-autosort-up") and ns.SetAtlas(down, "bags-button-autosort-down") then
        b:SetNormalTexture(up)
        b:SetPushedTexture(down)
    else
        up:SetTexture("Interface\\Icons\\INV_Pet_Broom")
        up:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        down:Hide()
    end
    Hilight(b)
    b:RegisterForClicks("LeftButtonUp")
    b:SetScript("OnClick", function()
        if SOUNDKIT and SOUNDKIT.UI_BAG_SORTING_01 then PlaySound(SOUNDKIT.UI_BAG_SORTING_01) end
        ns.StartSort("bags")
    end)
    b:SetScript("OnEnter", function(self)
        Tip(self, "Sort Bags", "Bag Buddy sorts your bags: what you reach for first top left, what goes to the bank, the vendor or the trash at the end.")
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
end

-- Clean Up: an item's square as the game's action buttons draw it, the crate in it
local function CleanUpButton(parent, sort)
    local b = CreateFrame("Button", "BagBuddyCleanUpButton", parent)
    b:SetSize(W, H)
    b:SetPoint("RIGHT", sort, "LEFT", -2, 0)
    b:SetFrameLevel(tonumber((sort:GetFrameLevel())) or 3)
    b:SetIgnoreParentAlpha(true)
    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetSize(20, 20)
    icon:SetPoint("CENTER")
    icon:SetTexture("Interface\\Icons\\INV_Crate_01")
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local rim = b:CreateTexture(nil, "OVERLAY")
    rim:SetTexture("Interface\\Buttons\\UI-Quickslot2")
    rim:SetSize(36, 36)
    rim:SetPoint("CENTER")
    Hilight(b)
    b:SetScript("OnMouseDown", function() icon:SetPoint("CENTER", 1, -1) end)
    b:SetScript("OnMouseUp", function() icon:SetPoint("CENTER", 0, 0) end)
    b:RegisterForClicks("LeftButtonUp")
    b:SetScript("OnClick", function() ns.ToggleCleanup() end)
    b:SetScript("OnEnter", function(self)
        Tip(self, "Clean Up", "What you can throw away or sell when you need room, for example to pack at the bank. Nothing goes until you choose.")
    end)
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

ns.CharText = CharText

-- the combined bag's icon and title (a button that passes its clicks to the icon) open the game's
-- bag menu: they take no clicks (only EnableMouse: nothing of the game's is written, so nothing is
-- tainted), and buttons of ours lie over them: the icon picks the icon, the title moves the window
local header = {}

local function TakeBagMenu(frame)
    if header.portrait or not frame.PortraitButton then return end
    frame.PortraitButton:EnableMouse(false)
    for _, child in ipairs({ frame:GetChildren() }) do
        if child.routeToSibling == "PortraitButton" then child:EnableMouse(false) end
    end
    local title = frame.TitleContainer
    local level = (tonumber((title or frame):GetFrameLevel()) or 1) + 2
    local portrait = CreateFrame("Button", nil, frame)
    portrait:SetAllPoints(frame.PortraitButton)
    portrait:SetFrameLevel(level)
    portrait:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight", "ADD")
    portrait:RegisterForClicks("LeftButtonUp")
    portrait:SetScript("OnClick", function() GameTooltip:Hide() if ns.PickBagIcon then ns.PickBagIcon() end end)
    portrait:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText("Bag Buddy", 1, 1, 1)
        local free, total = ns.FreeSlots()
        GameTooltip:AddLine(ns.FreeSlotText("bags", { free = free, total = total }), 1, 1, 1)
        GameTooltip:AddLine("<Click to change the icon>", 0.1, 1, 0.1)
        GameTooltip:Show()
    end)
    portrait:SetScript("OnLeave", HideTooltip)
    header.portrait = portrait
    if title then
        local drag = CreateFrame("Button", nil, frame)
        drag:SetAllPoints(title)
        drag:SetFrameLevel(level)
        drag:RegisterForDrag("LeftButton")
        drag:SetScript("OnDragStart", function() ns.BagDragStart() end)
        drag:SetScript("OnDragStop", function() ns.BagDragStop() end)
        drag:SetScript("OnHide", function() ns.BagDragStop() end)
        header.title = drag
    end
end

-- the search box ends left of Clean Up (the game sets its place again each time: after it)
local function FitSearch(box)
    if not (box and header.cleanup) then return end
    -- (with a gamepad the game shows no cleanup button and widens the box itself)
    if InputUtil and InputUtil.IsGamepadUIEnabled and InputUtil.IsGamepadUIEnabled() then return end
    -- (its top is 3 below the cleanup button's, as the game places them)
    box:SetPoint("TOPRIGHT", header.cleanup, "TOPLEFT", -8, -3)
end

-- the combined bag when Bag Buddy runs it: our buttons on its icon, title and cleanup button
function ns.SetupCombinedBag(frame, sort)
    TakeBagMenu(frame)
    if sort and not header.sort then
        header.sort = SortButton(sort)
        header.cleanup = CleanUpButton(sort, header.sort)
        if frame.SetSearchBoxPoint then hooksecurefunc(frame, "SetSearchBoxPoint", function(_, box) FitSearch(box) end) end
        FitSearch(_G.BagItemSearchBox)
    end
end

-- (for the smoke test)
function ns.BagHeaderButtons() return header end

ns.On("loaded", function()
    if not ns.Full() then return end
    if _G.ContainerFrameCombinedBags then
        ns.SetupCombinedBag(_G.ContainerFrameCombinedBags, _G.BagItemAutoSortButton)
    end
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
end)
