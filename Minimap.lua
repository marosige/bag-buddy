--[[
Bag Buddy - minimap button: left-click opens a menu (make room, review unneeded items), right-click the settings,
drag to move it around the minimap. Handy when you use another bag addon (Bagnon ...): the review does
not depend on the game's bag windows. Hide it in the settings (Settings > AddOns > Bag Buddy).
]]

local ADDON, ns = ...

local ICON_PATH = "Interface\\AddOns\\BagBuddy\\icon.tga"
local button

local function Place()
    if not button then return end
    local angle = math.rad(ns.db.minimapAngle or 215)
    local radius = (Minimap:GetWidth() / 2) + 5
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

local function Drag(self)
    local atan2 = math.atan2 or math.atan
    local cx, cy = GetCursorPosition()
    local scale = Minimap:GetEffectiveScale()
    local mx, my = Minimap:GetCenter()
    ns.db.minimapAngle = math.deg(atan2(cy / scale - my, cx / scale - mx))
    Place()
end

local function Create()
    local b = CreateFrame("Button", "BagBuddyMinimapButton", Minimap)
    b:SetSize(31, 31)
    b:SetFrameStrata("MEDIUM")
    b:SetFrameLevel(8)
    b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")

    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    bg:SetSize(21, 21)
    bg:SetPoint("CENTER", 0, 1)

    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetTexture(ICON_PATH)
    icon:SetSize(21, 21)
    icon:SetPoint("CENTER", 0, 1)
    -- round, like the game's own minimap buttons
    if b.CreateMaskTexture then
        local mask = b:CreateMaskTexture()
        mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        mask:SetAllPoints(icon)
        icon:AddMaskTexture(mask)
    end

    local border = b:CreateTexture(nil, "OVERLAY")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetSize(54, 54)
    border:SetPoint("TOPLEFT")

    b:SetScript("OnClick", function(_, mouse)
        if mouse == "RightButton" then
            ns.OpenSettings()
        elseif MenuUtil and MenuUtil.CreateContextMenu then
            -- the game's own menu
            MenuUtil.CreateContextMenu(button, function(_, root)
                root:CreateTitle("Bag Buddy")
                root:CreateButton("Make room...", ns.OpenRoom)
                root:CreateButton("Review unneeded items...", ns.OpenCleanup)
                root:CreateButton("Settings", ns.OpenSettings)
            end)
        else
            ns.OpenRoom()
        end
    end)
    b:SetScript("OnDragStart", function(self)
        GameTooltip:Hide()
        self:SetScript("OnUpdate", Drag)
    end)
    b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText("Bag Buddy")
        GameTooltip:AddLine("Left-click: make room, review items", 1, 1, 1)
        GameTooltip:AddLine("Right-click: settings", 1, 1, 1)
        GameTooltip:AddLine("Drag: move this button", 0.7, 0.7, 0.7)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
end

local function Update()
    if not button then
        if not ns.db.showMinimapButton then return end
        button = Create()
    end
    button:SetShown(ns.db.showMinimapButton and true or false)
    Place()
end

ns.On("loaded", Update)
ns.On("settings", Update)
