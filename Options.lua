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
local LEVEL_W = 126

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

-- the big icons at the top: how much of Bag Buddy you want
local function Levels(f)
    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOP", 0, -52)
    title:SetText("What is Bag Buddy to you?")
    local current
    for i, l in ipairs(ns.LEVELS) do
        local x = (i - 2.5) * LEVEL_W
        local b = CreateFrame("Button", nil, f)
        b:SetSize(56, 56)
        b:SetPoint("TOP", x, -82)
        b:SetNormalTexture(l.icon)
        b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
        local label = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        label:SetPoint("TOP", b, "BOTTOM", 0, -6)
        label:SetWidth(LEVEL_W - 6)
        label:SetText(l.label)
        if ns.Level() == l.key then
            current = l
            local frame = b:CreateTexture(nil, "OVERLAY")
            frame:SetPoint("TOPLEFT", -4, 4)
            frame:SetPoint("BOTTOMRIGHT", 4, -4)
            frame:SetTexture("Interface\\Common\\WhiteIconFrame")
            frame:SetVertexColor(1, 0.82, 0)
            label:SetText("|cffffd100" .. l.label .. "|r")
        else
            b:GetNormalTexture():SetDesaturated(true)
        end
        b:SetScript("OnClick", function() ns.ChooseLevel(l.key) end)
        b:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
            GameTooltip:SetText(l.label)
            GameTooltip:AddLine(l.text, 1, 1, 1, true)
            if ns.Level() ~= l.key then
                GameTooltip:AddLine("Click to choose. Reloads the interface.", 0.6, 0.6, 0.6, true)
            end
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end
    local text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    text:SetPoint("TOP", 0, -172)
    text:SetWidth(480)
    text:SetText(current.text)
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
