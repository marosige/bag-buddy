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
local CARD_W, ARROW_W = 112, 22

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

-- the four levels in the order you can have them, left to right: all up to yours are lit. Each has
-- its name and a line of what it adds. pick(key) on a click
local function Cards(parent, y, pick)
    local rank = 0
    for i, l in ipairs(ns.LEVELS) do
        if ns.Level() == l.key then rank = i end
    end
    local width = #ns.LEVELS * CARD_W + (#ns.LEVELS - 1) * ARROW_W
    for i, l in ipairs(ns.LEVELS) do
        local on = i <= rank
        local x = -width / 2 + (i - 1) * (CARD_W + ARROW_W) + CARD_W / 2
        local b = CreateFrame("Button", nil, parent)
        b:SetSize(48, 48)
        b:SetPoint("TOP", x, y)
        b:SetNormalTexture(l.icon)
        b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
        local name = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        name:SetPoint("TOP", b, "BOTTOM", 0, -8)
        name:SetWidth(CARD_W)
        name:SetText(on and l.label or ("|cff808080" .. l.label .. "|r"))
        local text = parent:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        text:SetPoint("TOP", name, "BOTTOM", 0, -4)
        text:SetWidth(CARD_W)
        text:SetText(l.text)
        if on then
            local frame = b:CreateTexture(nil, "OVERLAY")
            frame:SetPoint("TOPLEFT", -4, 4)
            frame:SetPoint("BOTTOMRIGHT", 4, -4)
            frame:SetTexture("Interface\\Common\\WhiteIconFrame")
            frame:SetVertexColor(1, 0.82, 0)
        else
            b:GetNormalTexture():SetDesaturated(true)
            b:SetAlpha(0.6)
        end
        if i < #ns.LEVELS then
            local arrow = parent:CreateTexture(nil, "ARTWORK")
            arrow:SetSize(20, 20)
            arrow:SetPoint("TOP", x + (CARD_W + ARROW_W) / 2, y - 14)
            arrow:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")
            if i < rank then arrow:SetVertexColor(1, 0.82, 0) else arrow:SetVertexColor(0.4, 0.4, 0.4) end
        end
        b:SetScript("OnClick", function() pick(l.key) end)
    end
end

local function Levels(f)
    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOP", 0, -48)
    title:SetText("What is Bag Buddy to you?")
    Cards(f, -76, function(key)
        -- next to another bag addon, auto packing is explained first
        if key == "full" and ns.OtherBagAddon() then ns.ShowWelcome() else ns.ChooseLevel(key) end
    end)
end

---------------------------------------------------------------------------
-- The same cards in a window of their own: the first time, and next to another bag addon
---------------------------------------------------------------------------

local welcome

local function CreateWelcome()
    local ok, f = pcall(CreateFrame, "Frame", "BagBuddyWelcomeWindow", UIParent, "BasicFrameTemplateWithInset")
    if not ok then f = CreateFrame("Frame", "BagBuddyWelcomeWindow", UIParent) end
    f:SetSize(560, 270)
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
    Cards(f, -92, function(key)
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
    Levels(f)
    local y = -222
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
            y = y - 32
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
