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
-- managed = only when Bag Buddy runs the bags, plain = only when it does not. about(full, other):
-- the grey line under the label, and true when the setting is not available (other: the other bag
-- addon's name)
local SETTINGS = {
    cleanup = { label = "Clean-up lists", fixed = "Always on",
        about = function() return "Make room, and quest items you can throw away" end },
    showTooltip = { label = "Advice in tooltips",
        about = function() return "What to do with each item, and why" end },
    showCoin = { label = "Marks on your bags",
        about = function(full, other)
            if other and not full then return "Needs the game's own bags: you use " .. other, true end
            return "Where each item goes, in its corner"
        end },
    lockSlots = { plain = true, reload = true, label = "Lock bag slots",
        about = function(_, other)
            if other then return other .. " has its own locking", true end
            return "The cleanup button skips locked slots"
        end },
    showLocks = { managed = true, label = "Show a lock on locked slots",
        about = function() return "Locked slots stay where they are when sorting" end },
    showAHPrice = { label = "AH price in tooltips",
        about = function()
            if ns.Auctionator() then return "Prices from Auctionator: no second scan (it shows its own too)" end
            return "From Scan Prices at the auction house"
        end },
    ahShare = { label = "Sell at auction from",
        about = function() return "How much more than a vendor it has to pay" end },
    autoSell = { managed = true, label = "Sell on vendor open",
        about = function() return "Sells what has a coin, without asking" end },
    confirmSell = { managed = true, label = "Show the list first",
        about = function() return "Before the Sell button sells" end },
    gearRole = { hybrid = true, label = "Which gear is yours",
        about = function() return "Your class can do both" end },
    showMinimapButton = { label = "Show the minimap button" },
}
local SECTIONS = {
    { title = "What it does", keys = { "cleanup", "showTooltip", "showCoin", "lockSlots", "showLocks",
        "showAHPrice", "ahShare" } },
    { title = "At the vendor", keys = { "autoSell", "confirmSell" } },
    { title = "Your gear", keys = { "gearRole" } },
    { title = "Other", keys = { "showMinimapButton" } },
}

-- left of each setting's text: the mark or button it turns on (a game file, else the next one)
local function Coin(t)
    if not ns.SetAtlas(t, "bags-junkcoin") then t:SetTexture("Interface\\MoneyFrame\\UI-GoldIcon") end
end
local function Lock(t) if ns.SetLockLook then ns.SetLockLook(t) end end
local ICONS = {
    cleanup = { "Interface\\Icons\\INV_Crate_01" },
    showAHPrice = { "Interface\\Icons\\INV_Misc_Coin_02" },
    showCoin = Coin,
    ahShare = { "Interface\\Icons\\INV_Misc_Coin_02" },
    gearRole = { "Interface\\Icons\\INV_Sword_04" },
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
local startLock   -- lockSlots when the game loaded: changing it needs a reload

-- is the setting used at `level` (the one picked, maybe before a reload)
local function Shown(key, level)
    local c = SETTINGS[key]
    if (c.managed and level ~= "full") or (c.plain and level == "full") then return false end
    if c.hybrid then
        local _, class = UnitClass("player")
        return ns.HYBRID[class] == true
    end
    return true
end

-- one of the two cards on top: a radio button, a title and two lines; the picked one has a gold edge
local function Card(parent, title, text, onClick)
    local card = CreateFrame("Button", nil, parent)
    card:SetHeight(72)
    local back = card:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints()
    back:SetColorTexture(1, 1, 1, 0.05)
    local edges = {}
    for i, side in ipairs({ { "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" },
        { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }) do
        local edge = card:CreateTexture(nil, "BORDER")
        edge:SetPoint(side[1])
        edge:SetPoint(side[2])
        if i <= 2 then edge:SetHeight(1) else edge:SetWidth(1) end
        edges[i] = edge
    end
    local hover = card:CreateTexture(nil, "HIGHLIGHT")
    hover:SetAllPoints()
    hover:SetColorTexture(1, 1, 1, 0.05)
    local radio = card:CreateTexture(nil, "ARTWORK")
    radio:SetSize(16, 16)
    radio:SetPoint("TOPLEFT", 8, -8)
    radio:SetTexture("Interface\\Buttons\\UI-RadioButton")
    local name = ns.UI.Text(card, "GameFontNormal")
    name:SetPoint("TOPLEFT", 30, -10)
    name:SetText(title)
    local body = ns.UI.Text(card, "GameFontHighlightSmall")
    body:SetPoint("TOPLEFT", 10, -30)
    body:SetPoint("BOTTOMRIGHT", -10, 6)
    body:SetJustifyV("TOP")
    body:SetWordWrap(true)
    card:SetScript("OnClick", onClick)
    -- warn: an orange line under the text (nil = none)
    function card:Set(picked, warn)
        for _, edge in ipairs(edges) do
            if picked then edge:SetColorTexture(1, 0.82, 0, 0.9) else edge:SetColorTexture(1, 1, 1, 0.15) end
        end
        -- the game's radio button art: empty, then filled
        if picked then radio:SetTexCoord(0.25, 0.5, 0, 1) else radio:SetTexCoord(0, 0.25, 0, 1) end
        body:SetText(warn and (text .. "\n|cffff9a3c" .. warn .. "|r") or text)
    end
    return card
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
    startLock = ns.db.lockSlots
    local boxes, sections = {}, {}

    -- the footer: a change that needs a reload waits for this button
    local reload = ns.UI.Button(f.footer, "Reload to apply", 150, 22)
    reload:SetPoint("RIGHT", 0, 0)
    reload:SetScript("OnClick", function()
        if ns.db.nextLevel then ns.SetLevel(ns.db.nextLevel) else ReloadUI() end
    end)
    -- the two cards: does Bag Buddy run your bags?
    local top = CreateFrame("Frame", nil, f.content)
    top.height = 84
    top:SetHeight(top.height)
    local Pending
    local function Pick(level)
        ns.PickLevel(level)
        Pending()
    end
    local helper = Card(top, "Helper for your bags", "Keep your bags. Add only what you want.",
        function() Pick("advice") end)
    helper:SetPoint("TOPLEFT", 6, -6)
    helper:SetPoint("TOPRIGHT", top, "TOP", -4, -6)
    local full = Card(top, "Full Bag Buddy", "Sorts, packs and sells by your rules.", function() Pick("full") end)
    full:SetPoint("TOPRIGHT", -6, -6)
    full:SetPoint("TOPLEFT", top, "TOP", 4, -6)

    -- the rows that apply to what is picked, before a reload too
    local function Layout(level)
        local other = ns.OtherBagAddon()
        local list = { top }
        for _, section in ipairs(sections) do
            section.header:Hide()
            local first = true
            for _, row in ipairs(section.rows) do
                row:Hide()
                if Shown(row.key, level) then
                    if first then table.insert(list, section.header) end
                    first = false
                    local about = SETTINGS[row.key].about
                    if about then row:About(about(level == "full", other)) end
                    table.insert(list, row)
                end
            end
        end
        ns.UI.Stack(f.content, list)
    end
    Pending = function()
        local level = ns.db.nextLevel or ns.Level()
        local other = ns.OtherBagAddon()
        local waiting = ns.db.nextLevel ~= nil or ns.db.lockSlots ~= startLock
        reload:SetShown(waiting)
        f.status:SetText(waiting and "Some changes apply after a reload." or "")
        helper:Set(level ~= "full")
        full:Set(level == "full", other and ("Turns " .. other .. " off."))
        Layout(level)
    end

    f.toolbar.text = ns.UI.Text(f.toolbar, "GameFontHighlight")
    f.toolbar.text:SetPoint("LEFT", 6, 0)
    f.toolbar.text:SetText("How should Bag Buddy help?")

    -- the game's Settings rows, by what they are about
    for _, section in ipairs(SECTIONS) do
        local rows = {}
        for _, key in ipairs(section.keys) do
            -- built for either card; Layout shows the ones the picked one uses
            if not SETTINGS[key].hybrid or Shown(key, "full") then
                local c = SETTINGS[key]
                local row = ns.UI.SettingRow(f.content, c.label, ICONS[key] and function(t) SetIcon(t, ICONS[key]) end)
                if c.fixed then
                    local words = ns.UI.Text(row, "GameFontDisable")
                    words:SetPoint("LEFT", row, "LEFT", ns.UI.CONTROL_X, 0)
                    words:SetText(c.fixed)
                elseif key == "ahShare" then
                    local dd = AHShareDropdown(row)
                    if dd then row:Control(dd) end
                elseif key == "gearRole" then
                    local dd = GearDropdown(row)
                    if dd then row:Control(dd) end
                else
                    local box = row:Control(ns.UI.Checkbox(row))
                    if key == "showAHPrice" then
                        box:SetChecked(ns.ShowAHPrice())
                    else
                        box:SetChecked(ns.db[key])
                    end
                    box:SetScript("OnClick", function(self)
                        ns.db[key] = self:GetChecked() and true or false
                        if c.reload then return Pending() end
                        ns.Fire("settings")
                        ns.Fire("rulesChanged")
                    end)
                    boxes[key] = box
                end
                row.key = key
                table.insert(rows, row)
            end
        end
        local h = ns.UI.SectionHeader(f.content)
        h:Set(section.title)
        table.insert(sections, { header = h, rows = rows })
    end
    if f.empty then f.empty:Hide() end

    f:SetScript("OnShow", function()
        for key, box in pairs(boxes) do
            if key == "showAHPrice" then box:SetChecked(ns.ShowAHPrice()) else box:SetChecked(ns.db[key]) end
        end
        Pending()
    end)
    Pending()
    return f
end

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
-- The one question in a window of its own: the first time, and next to another bag addon. A pick
-- here applies at once (reload)
---------------------------------------------------------------------------

local welcome

local function CreateWelcome()
    local f = ns.UI.Window("BagBuddyWelcomeWindow", "Bag Buddy", 460, 230)
    f:SetPoint("CENTER", 0, 80)
    f:SetFrameStrata("DIALOG")
    ns.UI.Page(f, { scroll = false })

    local title = ns.UI.Text(f.toolbar, "GameFontNormalLarge")
    title:SetPoint("LEFT", 6, 0)
    title:SetText("Should Bag Buddy run your bags?")

    local other = ns.OtherBagAddon()
    local note = ns.UI.Text(f.body, "GameFontHighlight")
    note:SetPoint("TOPLEFT", 16, -14)
    note:SetPoint("TOPRIGHT", -16, -14)
    note:SetJustifyH("CENTER")
    note:SetWordWrap(true)
    note:SetText("Yes: Pack Bags, sorting by rules, bank and vendor buttons."
        .. (other and (" This turns " .. other .. " off.") or "")
        .. "\n\nNo: your bags stay as they are. You still get the advice, prices and clean-up lists.")

    for i, choice in ipairs({ { "full", "Yes, run my bags" }, { "advice", "No, just help" } }) do
        local button = ns.UI.Button(f.body, choice[2], 160, 24)
        button:SetPoint("BOTTOM", (i == 1 and -90 or 90), 14)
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
