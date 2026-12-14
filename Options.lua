--[[
Bag Buddy - the Settings tab of the Bag Buddy window (/bab options, or right-click the minimap
button). Everything is in our window; there is no page in the game's own settings.
]]

local ADDON, ns = ...

local ROLES = { { "both", "Melee and caster" }, { "melee", "Melee" }, { "caster", "Caster" } }
local CHECKS = {
    { key = "showCoin", label = "Mark items in the bags by where they go" },
    { key = "showTooltip", label = "Say in item tooltips what to do with them" },
    { key = "showLocks", label = "Show a lock on locked slots" },
    { key = "confirmSell", label = "Show the list before the vendor button sells" },
    { key = "showMinimapButton", label = "Show the minimap button" },
}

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

local function Create()
    local f = ns.CreateWindow("BagBuddySettingsWindow", "Bag Buddy", "settings")
    local y = -76
    local boxes = {}
    for _, c in ipairs(CHECKS) do
        local box = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
        box:SetSize(28, 28)
        box:SetPoint("TOPLEFT", 36, y)
        local label = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        label:SetPoint("LEFT", box, "RIGHT", 6, 0)
        label:SetText(c.label)
        box:SetChecked(ns.db[c.key])
        box:SetScript("OnClick", function(self)
            ns.db[c.key] = self:GetChecked() and true or false
            ns.Fire("settings")
            ns.Fire("rulesChanged")
        end)
        boxes[c.key] = box
        y = y - 32
    end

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

    local other = ns.OtherBagAddon()
    if other then
        Dropdown(f, y - 124, "Who runs your bags (" .. other .. " is installed)", function(_, root)
            root:CreateRadio("All of Bag Buddy", function() return ns.Full() end,
                function() ns.SetBagMode("full", other) end)
            root:CreateRadio("Keep " .. other, function() return not ns.Full() end,
                function() ns.SetBagMode("companion", other) end)
        end, function() return ns.Full() and "All of Bag Buddy" or ("Keep " .. other) end)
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
