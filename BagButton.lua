--[[
Bag Buddy - the Pack Bags button: our icon in the place of the game's cleanup button, on the bags and
on the bank. Click: Pack Bags (with the bank open) or Sort Bags (without it: what goes to the bank
ends up at the bottom). Right-click: the Bag Buddy window, or the bank's menu.
On the combined bag the row reads: search box, loadout picker, Pack Bags. The row starts a bit
earlier, in the gap the game leaves after the portrait (separate bags have no room for the picker:
there it is in the bag menu). Its title bar gets three buttons on the left, after the bag's round
icon (owner, like Bagnon's): your character (a menu: your bank, the warband bank, your other characters' items), a
lock (lock mode) and a gear (Bag Buddy's settings). Owner: with Bag Buddy running the bags the
game's bag menu has nothing left that makes sense (which bag takes what, what the cleanup skips), so
the combined bag's icon and title open no menu; and Bag Buddy wants the combined bag.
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

local titleBar

-- are the title bar's buttons on the combined bag? (then the bag menu leaves "Your bank" out)
function ns.BankButtonShown()
    return titleBar ~= nil and titleBar:IsVisible()
end

-- (and the lock mode's chat line says to click the lock again)
function ns.LockButtonShown()
    return ns.BankButtonShown()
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

-- the character button's menu: your bank, the warband bank, your other characters
function ns.ItemsMenu(owner)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then return ns.ToggleBankView() end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle(ns.FullName())
        root:CreateButton(_G.BANK or "Bank", function() ns.ShowItems(nil, "char") end)
        if ns.BankLayout("warband") then
            root:CreateButton(_G.ACCOUNT_BANK_PANEL_TITLE or "Warband Bank", function() ns.ShowItems(nil, "warband") end)
        end
        local others = ns.OtherCharacters()
        if #others > 0 then
            root:CreateDivider()
            root:CreateTitle("Other characters")
            for _, c in ipairs(others) do
                root:CreateButton(CharText(c), function() ns.ShowItems(c.key) end)
            end
        end
    end)
end

-- a small button in the title bar, as high as the close X: the frame's border (with the title bar's
-- art) is drawn at level 500 and the title at 510 (PortraitFrameBaseTemplate), and the title's click
-- area opens the bag menu
local function TitleButton(parent, size, close)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(size, size)
    local title = parent.TitleContainer
    b:SetFrameLevel(math.max(close:GetFrameLevel(), title and title:GetFrameLevel() or 0) + 2)
    b:SetScript("OnLeave", HideTooltip)
    return b
end

-- the combined bag's icon and its title (a button that passes its clicks to the icon) open the game's
-- bag menu: with Bag Buddy running the bags they take no clicks (only EnableMouse: nothing of the
-- game's is written, so nothing is tainted)
local function NoBagMenu(frame)
    if frame.PortraitButton then frame.PortraitButton:EnableMouse(false) end
    for _, child in ipairs({ frame:GetChildren() }) do
        if child.routeToSibling == "PortraitButton" then child:EnableMouse(false) end
    end
end

-- the title bar's buttons sit on the left, after the bag's round icon (owner), this far apart
local TITLE_X, TITLE_GAP = 64, 8

local function TitleBar(frame)
    local close = frame and frame.CloseButton
    if titleBar or not close then return end
    -- a row from the bag's icon onwards, its bottom at the height of the close X's middle (the title's)
    titleBar = CreateFrame("Frame", nil, frame)
    titleBar:SetPoint("TOPLEFT", frame, "TOPLEFT", TITLE_X, 0)
    titleBar:SetPoint("BOTTOM", close, "CENTER")

    -- your character: the menu of your bank and your other characters' items
    local who = TitleButton(frame, 18, close)
    who:SetPoint("LEFT", titleBar, "BOTTOMLEFT", 0, 0)
    local face = who:CreateTexture(nil, "ARTWORK")
    face:SetAllPoints()
    local ok, mask = pcall(who.CreateMaskTexture, who)
    if ok and mask then
        mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        mask:SetAllPoints(face)
        face:AddMaskTexture(mask)
    end
    local function Portrait()
        if SetPortraitTexture then SetPortraitTexture(face, "player") end
    end
    Portrait()
    who:SetScript("OnShow", Portrait)
    who:RegisterUnitEvent("UNIT_PORTRAIT_UPDATE", "player")
    who:SetScript("OnEvent", Portrait)
    who:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight", "ADD")
    who:SetScript("OnClick", function(self) ns.ItemsMenu(self) end)
    who:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Your bank and characters")
        GameTooltip:AddLine("As you last saw them.", 1, 1, 1)
        GameTooltip:Show()
    end)

    -- the lock: lock mode on and off; while on, a gold frame like the slots' in lock mode
    local lock = TitleButton(frame, 18, close)
    lock:SetPoint("LEFT", who, "RIGHT", TITLE_GAP, 0)
    local padlock = lock:CreateTexture(nil, "ARTWORK")
    padlock:SetAllPoints()
    if ns.SetLockLook then ns.SetLockLook(padlock) end
    lock:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    local edges = {}
    for i, side in ipairs({ { "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" },
        { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }) do
        local edge = lock:CreateTexture(nil, "OVERLAY")
        edge:SetColorTexture(1, 0.82, 0, 1)
        for _, point in ipairs(side) do
            edge:SetPoint(point, lock, point, point:find("LEFT") and -3 or 3, point:find("TOP") and 3 or -3)
        end
        if i <= 2 then edge:SetHeight(2) else edge:SetWidth(2) end
        edges[i] = edge
    end
    local function Lit()
        for _, edge in ipairs(edges) do edge:SetShown(ns.lockMode) end
        padlock:SetDesaturated(not ns.lockMode)
    end
    Lit()
    ns.On("lockMode", Lit)
    lock:SetScript("OnClick", function() ns.SetLockMode(not ns.lockMode) end)
    lock:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Lock slots")
        GameTooltip:AddLine(ns.lockMode and "Click slots to lock or unlock them. Click here to finish."
            or "Locked slots keep their items when you sort.", 1, 1, 1, true)
        GameTooltip:Show()
    end)

    -- the gear: Bag Buddy's settings (the game's own gear, as on the raid frame manager)
    local gear = TitleButton(frame, 18, close)
    gear:SetPoint("LEFT", lock, "RIGHT", TITLE_GAP, 0)
    local icon = gear:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints()
    if not ns.SetAtlas(icon, "GM-icon-settings") then icon:SetTexture("Interface\\Buttons\\UI-OptionsButton") end
    local glow = gear:CreateTexture(nil, "HIGHLIGHT")
    glow:SetAllPoints()
    if not ns.SetAtlas(glow, "GM-icon-settings-hover") then
        glow:SetTexture("Interface\\Buttons\\UI-Common-MouseHilight")
        glow:SetBlendMode("ADD")
    end
    gear:SetScript("OnMouseDown", function() icon:SetPoint("TOPLEFT", 1, -1) icon:SetPoint("BOTTOMRIGHT", 1, -1) end)
    gear:SetScript("OnMouseUp", function() icon:SetPoint("TOPLEFT", 0, 0) icon:SetPoint("BOTTOMRIGHT", 0, 0) end)
    gear:SetScript("OnClick", function() ns.OpenWindow("settings") end)
    gear:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Bag Buddy settings")
        GameTooltip:Show()
    end)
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

-- the combined bag when Bag Buddy runs it: the title bar's buttons, no game menu
function ns.SetupCombinedBag(frame)
    TitleBar(frame)
    NoBagMenu(frame)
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
