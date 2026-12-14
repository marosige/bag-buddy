--[[
Bag Buddy - the Settings tab of the Bag Buddy window (/bab options, or right-click the minimap
button), and the first-run window. Everything is in our window; there is no page in the game's own
settings. The page follows docs/ui.md (UI.lua): the levels on a ribbon, then a section per place
with the game's Settings rows (icon and label on the left, the control on the right). Nothing
reloads by itself: "Reload to apply" in the footer.
]]

local ADDON, ns = ...

local SWORD, STAFF = "|TInterface\\Icons\\INV_Sword_04:14|t ", "|TInterface\\Icons\\INV_Staff_13:14|t "
local ROLES = { { "both", SWORD .. STAFF .. "Melee and caster" }, { "melee", SWORD .. "Melee" },
    { "caster", STAFF .. "Caster" } }
-- each setting from the level that uses it (Companion.lua); a section per place
local SETTINGS = {
    showCoin = { level = "advice", label = "Mark items in the bags by where they go" },
    showTooltip = { level = "advice", label = "Say in item tooltips what to do with them" },
    lockSlots = { level = "lists", below = "full", reload = true, label = "Lock bag slots: the cleanup button skips them" },
    showLocks = { level = "full", label = "Show a lock on locked slots" },
    autoSell = { level = "full", label = "Sell what has a coin when a vendor opens" },
    confirmSell = { level = "full", label = "Show the list before the Sell button sells" },
    ahShare = { level = "advice", label = "Sell at the auction house if it pays more by" },
    gearRole = { level = "advice", hybrid = true, label = "Which gear is yours" },
    showMinimapButton = { level = "lists", label = "Show the minimap button" },
}
local SECTIONS = {
    { title = "In your bags", keys = { "showCoin", "showTooltip", "lockSlots", "showLocks" } },
    { title = "At the vendor", keys = { "autoSell", "confirmSell", "ahShare" } },
    { title = "Your gear", keys = { "gearRole" } },
    { title = "Other", keys = { "showMinimapButton" } },
}
-- the ribbon of levels: each step this wide, its bar this high with a point this long, STEP_H with
-- what is under it
local STEP_W, STEP_H, BAR_H, TIP = 120, 192, 44, 31

-- left of each setting's text: the mark or button it turns on (a game file, else the next one)
local function Coin(t)
    if not ns.SetAtlas(t, "bags-junkcoin") then t:SetTexture("Interface\\MoneyFrame\\UI-GoldIcon") end
end
local function Lock(t) if ns.SetLockLook then ns.SetLockLook(t) end end
local ICONS = {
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

-- is the setting used at `level` (the one picked on the ribbon)
local function Shown(key, level)
    local c = SETTINGS[key]
    if not ns.AtLeast(c.level, level) or (c.below and ns.AtLeast(c.below, level)) then return false end
    if c.hybrid then
        local _, class = UnitClass("player")
        return ns.HYBRID[class] == true
    end
    return true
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
    local frames, boxes, sections = {}, {}, {}

    -- the footer: a change that needs a reload waits for this button
    local reload = ns.UI.Button(f.footer, "Reload to apply", 150, 22)
    reload:SetPoint("RIGHT", 0, 0)
    reload:SetScript("OnClick", function()
        if ns.db.nextLevel then ns.SetLevel(ns.db.nextLevel) else ReloadUI() end
    end)
    -- the rows of the level picked on the ribbon, before a reload too
    local function Layout(level)
        local list = { frames[1], frames[2] }   -- the question and the ribbon
        for _, section in ipairs(sections) do
            section.header:Hide()
            local first = true
            for _, row in ipairs(section.rows) do
                row:Hide()
                if Shown(row.key, level) then
                    if first then table.insert(list, section.header) end
                    first = false
                    table.insert(list, row)
                end
            end
        end
        ns.UI.Stack(f.content, list)
    end
    local paint
    local function Pending()
        local waiting = ns.db.nextLevel ~= nil or ns.db.lockSlots ~= startLock
        reload:SetShown(waiting)
        f.status:SetText(waiting and "Some changes apply after a reload." or "")
        if paint then paint(ns.db.nextLevel or ns.Level()) end
        Layout(ns.db.nextLevel or ns.Level())
    end

    f.toolbar.text = ns.UI.Text(f.toolbar, "GameFontHighlight")
    f.toolbar.text:SetPoint("LEFT", 6, 0)
    f.toolbar.text:SetText("Each step adds to the one before it.")

    -- how much Bag Buddy does: the ribbon
    local header = ns.UI.SectionHeader(f.content)
    header:Set("What is Bag Buddy to you?")
    table.insert(frames, header)
    local holder = CreateFrame("Frame", nil, f.content)
    holder.height = STEP_H + 14
    holder:SetHeight(holder.height)
    paint = Ribbon(holder, -10, function(key)
        -- next to another bag addon, auto packing is explained first
        if key == "full" and ns.OtherBagAddon() then return ns.ShowWelcome() end
        ns.PickLevel(key)
        Pending()
    end)
    table.insert(frames, holder)

    -- a section per place, the game's Settings rows
    for _, section in ipairs(SECTIONS) do
        local rows = {}
        for _, key in ipairs(section.keys) do
            -- built for every level; Layout shows the ones the picked level uses
            if not SETTINGS[key].hybrid or Shown(key, "full") then
                local c = SETTINGS[key]
                local row = ns.UI.SettingRow(f.content, c.label, ICONS[key] and function(t) SetIcon(t, ICONS[key]) end)
                if key == "ahShare" then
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
        for key, box in pairs(boxes) do box:SetChecked(ns.db[key]) end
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
-- The same ribbon in a window of its own: the first time, and next to another bag addon. A pick
-- here applies at once (reload)
---------------------------------------------------------------------------

local welcome

local function CreateWelcome()
    local f = ns.UI.Window("BagBuddyWelcomeWindow", "Bag Buddy", 560, 350)
    f:SetPoint("CENTER", 0, 80)
    f:SetFrameStrata("DIALOG")
    ns.UI.Page(f, { scroll = false })

    local title = ns.UI.Text(f.toolbar, "GameFontNormalLarge")
    title:SetPoint("LEFT", 6, 0)
    title:SetText("What is Bag Buddy to you?")

    local other = ns.OtherBagAddon()
    local note = ns.UI.Text(f.body, "GameFontHighlight")
    note:SetPoint("TOPLEFT", 16, -12)
    note:SetPoint("TOPRIGHT", -16, -12)
    note:SetJustifyH("CENTER")
    note:SetWordWrap(true)
    note:SetText(other and ("You also have " .. other .. " on: Auto packing turns it off. Or step back and keep it.")
        or "Each step adds to the one before it. Click how far to go.")
    local holder = CreateFrame("Frame", nil, f.body)
    holder:SetPoint("TOPLEFT", 0, -40)
    holder:SetPoint("TOPRIGHT", 0, -40)
    holder:SetHeight(STEP_H)
    Ribbon(holder, 0, function(key)
        if not ns.ChooseLevel(key) then f:Hide() end
    end)
    f.status:SetText("You can always change that in the settings later.")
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
