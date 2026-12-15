--[[
Bag Buddy - the Settings tab of the Bag Buddy window (/bab options, or right-click the minimap
button), and the first-run window. Everything is in our window; there is no page in the game's own
settings. The page follows docs/ui.md (UI.lua): a section per place
with the game's Settings rows (icon and label on the left, the control on the right). Nothing
reloads by itself: "Reload to apply" in the footer.
]]

local ADDON, ns = ...

local SWORD, STAFF = "|TInterface\\Icons\\INV_Sword_04:14|t ", "|TInterface\\Icons\\INV_Staff_13:14|t "
local ROLES = { { "both", SWORD .. STAFF .. "Melee and caster" }, { "melee", SWORD .. "Melee" },
    { "caster", STAFF .. "Caster" } }
-- full = only when Bag Buddy runs the bags; prices = only when no price addon shows prices.
-- about(mode): the grey line under the label
local SETTINGS = {
    bags = { label = "Your bags",
        about = function(mode)
            if mode == "full" then return "Bag Buddy packs, sorts and sells by its rules" end
            if mode == "game" then return "The game's bags. Lock slots from the bag's menu" end
            return ns.OtherBagAddon() .. " runs them. Bag Buddy adds the clean-up lists"
        end },
    showCoin = { full = true, label = "Marks on your bags",
        about = function() return "Where each item goes, in its corner" end },
    showTooltip = { full = true, label = "Advice in tooltips",
        about = function() return "What to do with each item, and why" end },
    autoSell = { full = true, label = "Sell on vendor open",
        about = function() return "Sells what has a coin, without asking" end },
    confirmSell = { full = true, label = "Show the list first",
        about = function() return "Before the Sell button sells" end },
    ahShare = { full = true, label = "Sell at auction from",
        about = function()
            local name = ns.PriceAddon()
            return name and ("Prices from " .. name) or "How much more than a vendor it has to pay"
        end },
    showAHPrice = { prices = true, label = "Auction price in tooltips",
        about = function(mode)
            if mode == "full" then return "Scan Prices stays either way: selling uses the prices" end
            return "And the Scan Prices button at the auction house"
        end },
    gearRole = { full = true, hybrid = true, label = "Which gear is yours",
        about = function() return "Your class can do both" end },
    showMinimapButton = { label = "Minimap button",
        about = function() return "Click it for the clean-up lists" end },
}
local SECTIONS = {
    { title = "Your bags", keys = { "bags", "showCoin", "showTooltip" } },
    { title = "At the vendor", keys = { "autoSell", "confirmSell", "ahShare" } },
    { title = "Auction house", keys = { "showAHPrice" } },
    { title = "Your gear", keys = { "gearRole" } },
    { title = "Other", keys = { "showMinimapButton" } },
}
local MODES = { { "full", "Bag Buddy" }, { "game", "The game" } }

-- left of each setting's text: the mark or button it turns on (a game file, else the next one)
local function Coin(t)
    if not ns.SetAtlas(t, "bags-junkcoin") then t:SetTexture("Interface\\MoneyFrame\\UI-GoldIcon") end
end
local ICONS = {
    bags = { "Interface\\Icons\\INV_Misc_Bag_08" },
    showAHPrice = { "Interface\\Icons\\INV_Misc_Coin_02" },
    showCoin = Coin,
    ahShare = { "Interface\\Icons\\INV_Misc_Coin_02" },
    gearRole = { "Interface\\Icons\\INV_Sword_04" },
    showTooltip = { "Interface\\GossipFrame\\GossipGossipIcon", "Interface\\Icons\\INV_Misc_Note_02" },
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

-- is the setting used in `mode` (the one picked, maybe before a reload)
local function Shown(key, mode)
    local c = SETTINGS[key]
    if c.full and mode ~= "full" then return false end
    if c.prices and ns.PriceAddon() then return false end
    if c.hybrid then
        local _, class = UnitClass("player")
        return ns.HYBRID[class] == true
    end
    return true
end

-- the controls of the settings that are not a checkbox
local function AHShareDropdown(parent)
    return ns.UI.Dropdown(parent, 170, function(_, root)
        local money = GetMoney and GetMoney() or 0
        for _, n in ipairs(ns.AH_SHARES) do
            root:CreateRadio(n .. "% of your money (" .. ns.Money(ns.AHMinGain(money, n)) .. ")",
                function() return ns.AHShare() == n end, function() ns.SetAHShare(n) end)
        end
    end, function()
        local money = GetMoney and GetMoney() or 0
        return ns.AHShare() .. "%  (" .. ns.Money(ns.AHMinGain(money, ns.AHShare())) .. ")"
    end)
end

-- who runs your bags: Bag Buddy or the game (next to another bag addon, a button instead)
local function BagsDropdown(parent, pick)
    return ns.UI.Dropdown(parent, 170, function(_, root)
        for _, m in ipairs(MODES) do
            root:CreateRadio(m[2], function() return (ns.db.nextLevel or ns.Mode()) == m[1] end,
                function() pick(m[1]) end)
        end
    end, function()
        for _, m in ipairs(MODES) do
            if m[1] == (ns.db.nextLevel or ns.Mode()) then return m[2] end
        end
    end)
end

local function GearDropdown(parent)
    return ns.UI.Dropdown(parent, 170, function(_, root)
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

local function Create()
    local f = ns.CreateWindow("BagBuddySettingsWindow", "Bag Buddy", "settings")
    window = f
    local boxes, sections = {}, {}

    -- the footer: a change that needs a reload waits for this button
    local reload = ns.UI.Button(f.footer, "Reload to apply", 150, 22)
    reload:SetPoint("RIGHT", 0, 0)
    reload:SetScript("OnClick", function()
        if ns.db.nextLevel then ns.SetLevel(ns.db.nextLevel) else ReloadUI() end
    end)

    -- the rows that apply to the mode picked, before a reload too
    local function Layout(mode)
        local list = {}
        for _, section in ipairs(sections) do
            section.header:Hide()
            local first = true
            for _, row in ipairs(section.rows) do
                row:Hide()
                if Shown(row.key, mode) then
                    if first then table.insert(list, section.header) end
                    first = false
                    local about = SETTINGS[row.key].about
                    if about then row:About(about(mode)) end
                    table.insert(list, row)
                end
            end
        end
        ns.UI.Stack(f.content, list)
    end
    local function Pending()
        local waiting = ns.db.nextLevel ~= nil
        reload:SetShown(waiting)
        f.status:SetText(waiting and "Applies after a reload." or "")
        Layout(ns.db.nextLevel or ns.Mode())
    end

    f.toolbar.text = ns.UI.Text(f.toolbar, "GameFontHighlight")
    f.toolbar.text:SetPoint("LEFT", 6, 0)
    f.toolbar.text:SetText("Only what applies to you is shown.")

    -- the game's Settings rows, by what they are about
    for _, section in ipairs(SECTIONS) do
        local rows = {}
        for _, key in ipairs(section.keys) do
            local c = SETTINGS[key]
            local row = ns.UI.SettingRow(f.content, c.label, ICONS[key] and function(t) SetIcon(t, ICONS[key]) end)
            if key == "bags" then
                if ns.Mode() == "other" then
                    local take = ns.UI.Button(row, "Use Bag Buddy", 150, 22)
                    take:SetScript("OnClick", function() StaticPopup_Show("BAGBUDDY_TAKE_OVER", ns.OtherBagAddon()) end)
                    row:Control(take)
                else
                    local dd = BagsDropdown(row, function(mode)
                        ns.PickLevel(mode)
                        Pending()
                    end)
                    if dd then row:Control(dd) end
                end
            elseif key == "ahShare" then
                local dd = AHShareDropdown(row)
                if dd then row:Control(dd) end
            elseif key == "gearRole" then
                local dd = GearDropdown(row)
                if dd then row:Control(dd) end
            else
                local box = row:Control(ns.UI.Checkbox(row))
                box:SetChecked(ns.db[key])
                box:SetScript("OnClick", function(self)
                    ns.db[key] = self:GetChecked() and true or false
                    ns.Fire("settings")
                    ns.Fire("rulesChanged")
                end)
                boxes[key] = box
            end
            row.key = key
            table.insert(rows, row)
        end
        local h = ns.UI.SectionHeader(f.content)
        h:Set(section.title)
        table.insert(sections, { header = h, rows = rows })
    end
    if f.empty then f.empty:Hide() end

    f:SetScript("OnShow", function()
        for key, box in pairs(boxes) do box:SetChecked(ns.db[key]) end
        Pending()
    end)
    Pending()
    return f
end

-- next to another bag addon: Bag Buddy takes over (that one is turned off, the game reloads)
StaticPopupDialogs["BAGBUDDY_TAKE_OVER"] = {
    text = "Turn %s off and let Bag Buddy run your bags? The game reloads.",
    button1 = YES or "Yes",
    button2 = NO or "No",
    OnAccept = function() ns.SetLevel("full") end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
}

function ns.OpenSettings()
    if not window then
        local ok, result = pcall(Create)
        if not ok then
            window = nil
            ns.Print("could not build the settings: " .. tostring(result))
            return
        end
    end
    window:Show()
end

---------------------------------------------------------------------------
-- The one question in a window of its own: the first time (not next to another bag addon). A pick
-- here applies at once (reload)
---------------------------------------------------------------------------

local welcome

local function CreateWelcome()
    local f = ns.UI.Window("BagBuddyWelcomeWindow", "Bag Buddy", 460, 240)
    f:SetPoint("CENTER", 0, 80)
    f:SetFrameStrata("DIALOG")
    ns.UI.Page(f, { scroll = false })

    local title = ns.UI.Text(f.toolbar, "GameFontNormalLarge")
    title:SetPoint("LEFT", 6, 0)
    title:SetText("Should Bag Buddy run your bags?")

    local note = ns.UI.Text(f.body, "GameFontHighlight")
    note:SetPoint("TOPLEFT", 16, -14)
    note:SetPoint("TOPRIGHT", -16, -14)
    note:SetJustifyH("CENTER")
    note:SetWordWrap(true)
    note:SetText("Yes: it packs, sorts and sells by rules made for your class, level and professions."
        .. "\n\nNo: your bags stay the game's, with slot locks, auction prices and the clean-up lists.")

    for i, choice in ipairs({ { "full", "Yes, run my bags" }, { "game", "No, just the extras" } }) do
        local button = ns.UI.Button(f.body, choice[2], 170, 24)
        button:SetPoint("BOTTOM", (i == 1 and -95 or 95), 14)
        button:SetScript("OnClick", function()
            if not ns.ChooseLevel(choice[1]) then f:Hide() end
        end)
    end
    f.status:SetText("You can change that in the settings later.")
    f.status:SetFontObject("GameFontDisableSmall")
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
