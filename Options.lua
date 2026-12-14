--[[
Bag Buddy - the Settings tab of the Bag Buddy window (/bab options, or right-click the minimap
button). Everything is in our window; there is no page in the game's own settings.
]]

local ADDON, ns = ...

local SWORD, STAFF = "|TInterface\\Icons\\INV_Sword_04:14|t ", "|TInterface\\Icons\\INV_Staff_13:14|t "
local ROLES = { { "both", SWORD .. STAFF .. "Melee and caster" }, { "melee", SWORD .. "Melee" },
    { "caster", STAFF .. "Caster" } }
-- each setting from the level that uses it (Companion.lua)
local CHECKS = {
    { key = "showCoin", level = "advice", label = "Mark items in the bags by where they go" },
    { key = "showTooltip", level = "advice", label = "Say in item tooltips what to do with them" },
    { key = "lockSlots", level = "lists", below = "full", reload = true,
        label = "Lock bag slots (the game's cleanup button skips them)" },
    { key = "showLocks", level = "full", label = "Show a lock on locked slots" },
    { key = "autoSell", level = "full", label = "Sell what has a coin as soon as you talk to a vendor" },
    { key = "confirmSell", level = "full", label = "Show the list before the Sell button sells" },
    { key = "showMinimapButton", level = "lists", label = "Show the minimap button" },
}
-- the ribbon of levels: each step this wide, its bar this high with a point this long, STEP_H with
-- what is under it
local STEP_W, STEP_H, BAR_H, TIP = 124, 192, 44, 31

-- left of each setting's text: the mark or button it turns on (a game file, else the next one)
local function Coin(t)
    if not ns.SetAtlas(t, "bags-junkcoin") then t:SetTexture("Interface\\MoneyFrame\\UI-GoldIcon") end
end
local function Lock(t) if ns.SetLockLook then ns.SetLockLook(t) end end
local ICONS = {
    showCoin = Coin,
    showTooltip = { "Interface\\GossipFrame\\GossipGossipIcon", "Interface\\Icons\\INV_Misc_Note_02" },
    lockSlots = Lock,
    showLocks = Lock,
    autoSell = { "Interface\\GossipFrame\\VendorGossipIcon", Coin },
    confirmSell = { "Interface\\Icons\\INV_Misc_Note_01" },
    showMinimapButton = { "Interface\\AddOns\\BagBuddy\\icon.tga" },
}

local function SetIcon(tex, spec)
    if type(spec) == "function" then return spec(tex) end
    for i, choice in ipairs(spec) do
        if type(choice) == "function" then return choice(tex) end
        -- a game file the client may lack (our own files are not in its list)
        local known = i == #spec or not GetFileIDFromPath or choice:find("AddOns", 1, true)
            or GetFileIDFromPath(choice)
        if known then return tex:SetTexture(choice) end
    end
end

local window

local function Dropdown(f, y, label, fill, text)
    local caption = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    caption:SetPoint("TOPLEFT", 40, y)
    caption:SetText(label)
    local ok, dd = pcall(CreateFrame, "DropdownButton", nil, f, "WowStyle1DropdownTemplate")
    if not ok then return end
    dd:SetWidth(260)
    dd:SetPoint("TOPLEFT", 40, y - 18)
    dd:SetupMenu(fill)
    dd:SetSelectionText(text)
end

-- the art of the game's own breadcrumb bar (map, Adventure Guide: NavigationBar.xml); 30 px high
-- there, scaled up here with its proportions
local NAV = "Interface\\HelpFrame\\CS_HelpTextures"
local NAV_TILE = "Interface\\HelpFrame\\CS_HelpTextures_Tile"
local NAV_BAR = { 0, 1, 0.18750000, 0.25390625 }
local NAV_STEP = { 0, 1, 0.06250000, 0.12109375 }
local NAV_ARROW = { 0.88867188, 0.92968750, 0.29687500, 0.53125000 }
local NAV_SELECTED = { 0.00195313, 0.25195313, 0.37500000, 0.64062500 }

-- one piece of the bar, with a warm glow in the same shape for the steps you have
local function Art(parent, sub, file, coords)
    local t = parent:CreateTexture(nil, "ARTWORK", nil, sub)
    t:SetTexture(file)
    t:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
    t.glow = parent:CreateTexture(nil, "ARTWORK", nil, sub + 1)
    t.glow:SetTexture(file)
    t.glow:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
    t.glow:SetBlendMode("ADD")
    t.glow:SetVertexColor(1, 0.72, 0.2)
    t.glow:SetAlpha(0.35)
    t.glow:SetAllPoints(t)
    return t
end

local function Light(t, on)
    t:SetDesaturated(not on)
    local c = on and 1 or 0.55
    t:SetVertexColor(c, c, c)
    t.glow:SetShown(on)
end

-- the four levels in the order you can have them, as a ribbon pointing right: all up to yours are
-- lit. Under each step its icon and what it adds. pick(key) on a click. Returns paint(key)
local function Ribbon(parent, y, pick)
    local left = -(#ns.LEVELS * STEP_W + TIP) / 2
    local bar = parent:CreateTexture(nil, "BACKGROUND")
    bar:SetTexture(NAV_TILE)
    bar:SetTexCoord(NAV_BAR[1], NAV_BAR[2], NAV_BAR[3], NAV_BAR[4])
    bar:SetPoint("TOPLEFT", parent, "TOP", left - 4, y + 2)
    bar:SetSize(#ns.LEVELS * STEP_W + TIP + 8, BAR_H + 4)
    local steps = {}
    for i, l in ipairs(ns.LEVELS) do
        local b = CreateFrame("Button", nil, parent)
        b:SetSize(STEP_W, STEP_H)
        b:SetPoint("TOPLEFT", parent, "TOP", left + (i - 1) * STEP_W, y)
        -- each step's point lies over the start of the next one
        b:SetFrameLevel(parent:GetFrameLevel() + 2 + #ns.LEVELS - i)
        local step = Art(b, 0, NAV_TILE, NAV_STEP)
        step:SetPoint("TOPLEFT")
        step:SetSize(STEP_W, BAR_H)
        local point = Art(b, 2, NAV, NAV_ARROW)
        point:SetPoint("TOPLEFT", step, "TOPRIGHT")
        point:SetSize(TIP, BAR_H)
        local selected = b:CreateTexture(nil, "ARTWORK", nil, 4)
        selected:SetTexture(NAV)
        selected:SetTexCoord(NAV_SELECTED[1], NAV_SELECTED[2], NAV_SELECTED[3], NAV_SELECTED[4])
        selected:SetAllPoints(step)
        local hover = b:CreateTexture(nil, "HIGHLIGHT")
        hover:SetAllPoints(step)
        hover:SetColorTexture(1, 1, 1, 0.08)
        -- the content keeps clear of the point coming in from the left
        local middle = STEP_W / 2 + (i > 1 and TIP / 3 or 0)
        local name = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        name:SetPoint("CENTER", b, "TOPLEFT", middle, -BAR_H / 2)
        name:SetText(l.label)
        local icon = b:CreateTexture(nil, "ARTWORK", nil, 5)
        icon:SetSize(36, 36)
        icon:SetPoint("TOP", b, "TOPLEFT", middle, -BAR_H - 10)
        icon:SetTexture(l.icon)
        local text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        text:SetPoint("TOP", icon, "BOTTOM", 0, -8)
        text:SetWidth(STEP_W - 10)
        text:SetText(l.text)
        b:SetScript("OnClick", function() pick(l.key) end)
        steps[i] = { step = step, point = point, selected = selected, name = name, icon = icon, text = text }
    end

    local function Paint(key)
        local rank = 0
        for i, l in ipairs(ns.LEVELS) do
            if l.key == key then rank = i end
        end
        for i, s in ipairs(steps) do
            local on = i <= rank
            Light(s.step, on)
            Light(s.point, on)
            s.selected:SetShown(i == rank)
            s.name:SetFontObject(on and "GameFontNormal" or "GameFontDisable")
            s.icon:SetDesaturated(not on)
            s.icon:SetAlpha(on and 1 or 0.5)
            s.text:SetFontObject(on and "GameFontHighlightSmall" or "GameFontDisableSmall")
        end
    end
    Paint(ns.Level())
    return Paint
end

-- returns refresh(): a new level waits for the reload button, nothing reloads by itself
local function Levels(f)
    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOP", 0, -44)
    title:SetText("What is Bag Buddy to you?")
    local reload = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    reload:SetSize(150, 24)
    reload:SetPoint("BOTTOMRIGHT", -16, 14)
    reload:SetText("Reload to apply")
    reload:SetScript("OnClick", function() ns.SetLevel(ns.db.nextLevel or ns.Level()) end)
    local paint
    local function Refresh()
        paint(ns.db.nextLevel or ns.Level())
        reload:SetShown(ns.db.nextLevel ~= nil)
    end
    paint = Ribbon(f, -70, function(key)
        -- next to another bag addon, auto packing is explained first
        if key == "full" and ns.OtherBagAddon() then return ns.ShowWelcome() end
        ns.PickLevel(key)
        Refresh()
    end)
    Refresh()
    return Refresh
end

---------------------------------------------------------------------------
-- The same ribbon in a window of their own: the first time, and next to another bag addon
---------------------------------------------------------------------------

local welcome

local function CreateWelcome()
    local ok, f = pcall(CreateFrame, "Frame", "BagBuddyWelcomeWindow", UIParent, "BasicFrameTemplateWithInset")
    if not ok then f = CreateFrame("Frame", "BagBuddyWelcomeWindow", UIParent) end
    f:SetSize(560, 320)
    f:SetPoint("CENTER", 0, 80)
    f:SetFrameStrata("DIALOG")
    f:EnableMouse(true)
    if f.TitleText then f.TitleText:SetText("Bag Buddy") end
    table.insert(UISpecialFrames, "BagBuddyWelcomeWindow")

    local other = ns.OtherBagAddon()
    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOP", 0, -36)
    title:SetText("What is Bag Buddy to you?")
    local note = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    note:SetPoint("TOP", title, "BOTTOM", 0, -6)
    note:SetWidth(520)
    note:SetText(other and ("You also have " .. other .. " on. Auto packing works best on its own: picking it turns "
        .. other .. " off. Or step back and keep it.") or "Each step adds to the one before it. Click how far to go.")
    Ribbon(f, -90, function(key)
        if not ns.ChooseLevel(key) then f:Hide() end
    end)
    local later = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    later:SetPoint("BOTTOM", 0, 14)
    later:SetText("You can always change that in the settings later.")
    return f
end

function ns.ShowWelcome()
    if not welcome then
        local ok, result = pcall(CreateWelcome)
        if not ok then
            ns.Print("could not build the window: " .. tostring(result))
            return
        end
        welcome = result
    end
    welcome:Show()
end

local function Create()
    local f = ns.CreateWindow("BagBuddySettingsWindow", "Bag Buddy", "settings")
    local levels = Levels(f)
    local y = -266
    local boxes = {}
    for _, c in ipairs(CHECKS) do
        if ns.AtLeast(c.level) and not (c.below and ns.AtLeast(c.below)) then
            local box = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
            box:SetSize(28, 28)
            box:SetPoint("TOPLEFT", 36, y)
            local icon = f:CreateTexture(nil, "ARTWORK")
            icon:SetSize(18, 18)
            icon:SetPoint("LEFT", box, "RIGHT", 4, 0)
            if ICONS[c.key] then SetIcon(icon, ICONS[c.key]) end
            local label = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
            label:SetPoint("LEFT", icon, "RIGHT", 6, 0)
            label:SetText(c.label)
            box:SetChecked(ns.db[c.key])
            box:SetScript("OnClick", function(self)
                ns.db[c.key] = self:GetChecked() and true or false
                if c.reload then return ReloadUI() end
                ns.Fire("settings")
                ns.Fire("rulesChanged")
            end)
            boxes[c.key] = box
            y = y - 30
        end
    end

    if ns.AtLeast("advice") then
        Dropdown(f, y - 16, "Sell at the auction house if it pays more by", function(_, root)
            local money = GetMoney and GetMoney() or 0
            for _, n in ipairs(ns.AH_SHARES) do
                root:CreateRadio(n .. "% of your money (" .. ns.Money(ns.AHMinGain(money, n)) .. ")",
                    function() return ns.AHShare() == n end, function() ns.SetAHShare(n) end)
            end
        end, function()
            local money = GetMoney and GetMoney() or 0
            return ns.AHShare() .. "%  (" .. ns.Money(ns.AHMinGain(money, ns.AHShare())) .. ")"
        end)

        local _, class = UnitClass("player")
        if ns.HYBRID[class] then
            Dropdown(f, y - 70, "Which gear is yours", function(_, root)
                for _, r in ipairs(ROLES) do
                    root:CreateRadio(r[2], function() return (ns.db.gearRole or "both") == r[1] end,
                        function() ns.SetGearRole(r[1]) end)
                end
            end, function()
                for _, r in ipairs(ROLES) do
                    if r[1] == (ns.db.gearRole or "both") then return r[2] end
                end
            end)
        end
    end

    f:SetScript("OnShow", function()
        levels()
        for key, box in pairs(boxes) do box:SetChecked(ns.db[key]) end
    end)
    return f
end

function ns.OpenSettings()
    if not window then
        local ok, result = pcall(Create)
        if not ok then
            ns.Print("could not build the settings: " .. tostring(result))
            return
        end
        window = result
    end
    window:Show()
end
