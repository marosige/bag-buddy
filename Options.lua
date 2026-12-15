--[[
Bag Buddy - the Settings and Packing tabs of the Bag Buddy window (/bab options, or right-click the
minimap button), and the first-run window. Everything is in our window; there is no page in the game's own
settings. The page follows docs/ui.md (UI.lua): a section per place with the game's Settings rows
(icon and label on the left, the control on the right). Nothing reloads by itself: "Reload to apply"
in the footer.
The Packing tab (owner, 0.1.229: a tab of its own; docs/vision.md: these tune Bag Buddy's own choice,
they are not rules; only when Bag Buddy runs the bags): per loadout the free bag space and the slots
of each consumable group; the category order (a window of its own); the items you keep.
]]

local ADDON, ns = ...

local SWORD, STAFF = "|TInterface\\Icons\\INV_Sword_04:14|t ", "|TInterface\\Icons\\INV_Staff_13:14|t "
local ROLES = { { "both", SWORD .. STAFF .. "Melee and caster" }, { "melee", SWORD .. "Melee" },
    { "caster", STAFF .. "Caster" } }
local FREE_STEPS = { 0, 5, 10, 15, 20, 25, 30, 40, 50 }
local AMOUNTS = { 0, 1, 2, 3, 4, 6, -1 }
-- the groups with an amount, in the Packing tab's order
local AMOUNT_GROUPS = { "food", "drink", "bandage", "healing", "power", "buff", "scroll", "camping", "campmats" }

local view   -- the loadout the Packing tab shows

-- full = only when Bag Buddy runs the bags; when(view): shown only then; about(mode): the grey line
local SETTINGS = {
    showCoin = { full = true, label = "Marks on your bags",
        about = function() return "Where each item goes, in its corner" end },
    bagStart = { full = true, label = "Your bags start",
        about = function() return "Where the first slot is. Open your bags again to see it" end },
    showTooltip = { full = true, label = "Advice in tooltips",
        about = function() return "What to do with each item, and why" end },
    packFor = { full = true, label = "Settings for",
        about = function() return "Each way of packing has its own" end },
    free = { full = true, label = "Free bag space",
        when = function() return ns.HasFreeSpace(view) end,
        about = function() return "Pack Bags leaves this much empty" end },
    order = { full = true, label = "Category order",
        about = function() return "From the top left of your bags" end },
    kept = { full = true, label = "Items you keep",
        about = function() return "Never sold or thrown away, left where they are" end },
    autoSell = { full = true, label = "Sell on vendor open",
        about = function() return "Sells what has a coin, without asking" end },
    confirmSell = { full = true, label = "Show the list first",
        about = function() return "Before the Sell button sells" end },
    ahShare = { full = true, label = "Sell at auction from",
        about = function() return "How much more than a vendor it has to pay" end },
    showAHPrice = { full = true, label = "Auction price in tooltips",
        about = function() return "Scan Prices stays either way: selling uses the prices" end },
    gearRole = { full = true, hybrid = true, label = "Which gear is yours",
        about = function() return "Your class can do both" end },
    showMinimapButton = { label = "Minimap button",
        about = function() return "Click it for the clean-up lists" end },
}
for _, group in ipairs(AMOUNT_GROUPS) do
    SETTINGS["amount:" .. group] = { full = true, label = ns.GROUP[group].label, amount = group }
end

local AMOUNT_KEYS = {}
for _, group in ipairs(AMOUNT_GROUPS) do table.insert(AMOUNT_KEYS, "amount:" .. group) end

-- the two pages: their window, the sentence at the top and their sections
local PAGES = {
    settings = { window = "BagBuddySettingsWindow", top = "Who runs your bags? Everything below follows it.", sections = {
        { title = "Your bags", keys = { "bagStart", "showCoin", "showTooltip" } },
        { title = "At the vendor", keys = { "autoSell", "confirmSell", "ahShare" } },
        { title = "Auction house", keys = { "showAHPrice" } },
        { title = "Your gear", keys = { "gearRole" } },
        { title = "Other", keys = { "showMinimapButton" } },
    } },
    packing = { window = "BagBuddyPackingWindow", top = "What Pack Bags carries for each loadout.", sections = {
        { title = "Loadout", keys = { "packFor", "free" } },
        { title = "Bag slots for each", keys = AMOUNT_KEYS },
        { title = "Your items", keys = { "order", "kept" } },
    } },
}

-- left of each setting's text: the mark or button it turns on (a game file, else the next one)
local function Coin(t)
    if not ns.SetAtlas(t, "bags-junkcoin") then t:SetTexture("Interface\\MoneyFrame\\UI-GoldIcon") end
end
local GROUP_ICON = {
    food = "INV_Misc_Food_14", drink = "INV_Drink_07", bandage = "INV_Misc_Bandage_15", healing = "INV_Potion_51",
    power = "INV_Potion_72", buff = "INV_Potion_32", scroll = "INV_Scroll_02", camping = "INV_Misc_Bag_08",
    campmats = "INV_TradeskillItem_01",
}
local ICONS = {
    showAHPrice = { "Interface\\Icons\\INV_Misc_Coin_02" },
    showCoin = Coin,
    bagStart = { "Interface\\Icons\\INV_Misc_Bag_10", "Interface\\Icons\\INV_Misc_Bag_08" },
    ahShare = { "Interface\\Icons\\INV_Misc_Coin_02" },
    gearRole = { "Interface\\Icons\\INV_Sword_04" },
    showTooltip = { "Interface\\GossipFrame\\GossipGossipIcon", "Interface\\Icons\\INV_Misc_Note_02" },
    autoSell = { "Interface\\GossipFrame\\VendorGossipIcon", Coin },
    confirmSell = { "Interface\\Icons\\INV_Misc_Note_01" },
    showMinimapButton = { "Interface\\AddOns\\BagBuddy\\icon.tga" },
    packFor = { "Interface\\GossipFrame\\AvailableQuestIcon" },
    free = { "Interface\\Icons\\INV_Misc_Bag_08" },
    order = { "Interface\\Icons\\INV_Misc_Note_01" },
    kept = { "Interface\\Icons\\INV_Misc_Key_03" },
}
for group, icon in pairs(GROUP_ICON) do ICONS["amount:" .. group] = { "Interface\\Icons\\" .. icon } end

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

local windows = {}   -- page -> its window

-- is the setting used in `mode` (the one picked, maybe before a reload)
local function Shown(key, mode)
    local c = SETTINGS[key]
    if c.full and mode ~= "full" then return false end
    if c.when and not c.when() then return false end
    if c.hybrid then
        local _, class = UnitClass("player")
        return ns.HYBRID[class] == true
    end
    return true
end

---------------------------------------------------------------------------
-- The controls that are not a checkbox
---------------------------------------------------------------------------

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

-- who runs your bags (owner, 0.1.235: everything depends on it, so not a row of the list but a
-- ribbon over it, the game's breadcrumb bar as on 0.1.147's): two steps, the one that is on lit,
-- under it what that means. Next to another bag addon Sidekick is on by itself, and Bag Buddy's
-- step offers to turn that addon off
local NAV = "Interface\\HelpFrame\\CS_HelpTextures"
local NAV_TILE = "Interface\\HelpFrame\\CS_HelpTextures_Tile"
local NAV_BAR = { 0, 1, 0.18750000, 0.25390625 }
local NAV_STEP = { 0, 1, 0.06250000, 0.12109375 }
local NAV_ARROW = { 0.88867188, 0.92968750, 0.29687500, 0.53125000 }
local NAV_SELECTED = { 0.00195313, 0.25195313, 0.37500000, 0.64062500 }
local BAR_H, TIP, RIBBON_H = 44, 31, 76

-- one piece of the bar, with a warm glow in the same shape for the step that is on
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

local STEPS = {
    { key = "full", label = "Bag Buddy", icon = "Interface\\AddOns\\BagBuddy\\icon.tga" },
    { key = "sidekick", label = "Sidekick", icon = "Interface\\Icons\\INV_Misc_Bag_08" },
}

local function ModeText(mode)
    local other = ns.OtherBagAddon()
    if mode == "full" then
        return other and ("Click Bag Buddy to turn " .. other .. " off and let Bag Buddy pack, sort and sell your bags.")
            or "Bag Buddy packs, sorts and sells your bags, made for your class, level and professions."
    end
    return (other and (other .. " runs your bags.") or "The game's bags, or another bag addon.")
        .. " Bag Buddy adds the Clean Up list and the loot swap."
end

-- the ribbon in `holder` (as wide as it); returns paint(mode)
local function Ribbon(holder, pick)
    local width = holder:GetWidth()
    if type(width) ~= "number" or width < 100 then width = 530 end
    local stepW = math.floor((width - TIP) / #STEPS)
    local bar = holder:CreateTexture(nil, "BACKGROUND")
    bar:SetTexture(NAV_TILE)
    bar:SetTexCoord(NAV_BAR[1], NAV_BAR[2], NAV_BAR[3], NAV_BAR[4])
    bar:SetPoint("TOPLEFT", -4, 2)
    bar:SetSize(#STEPS * stepW + TIP + 8, BAR_H + 4)
    local steps = {}
    for i, l in ipairs(STEPS) do
        local b = CreateFrame("Button", nil, holder)
        b:SetSize(stepW, BAR_H)
        b:SetPoint("TOPLEFT", (i - 1) * stepW, 0)
        -- each step's point lies over the start of the next one
        b:SetFrameLevel(holder:GetFrameLevel() + 2 + #STEPS - i)
        local step = Art(b, 0, NAV_TILE, NAV_STEP)
        step:SetAllPoints()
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
        local middle = stepW / 2 + (i > 1 and TIP / 3 or 0)
        local name = b:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        name:SetPoint("CENTER", b, "LEFT", middle + 14, 0)
        name:SetText(l.label)
        local icon = b:CreateTexture(nil, "ARTWORK", nil, 5)
        icon:SetSize(26, 26)
        icon:SetPoint("RIGHT", name, "LEFT", -8, 0)
        icon:SetTexture(l.icon)
        b:SetScript("OnClick", function() pick(l.key) end)
        steps[i] = { key = l.key, step = step, point = point, selected = selected, name = name, icon = icon }
    end
    -- what the one that is on means
    local text = holder:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    text:SetPoint("TOPLEFT", 6, -BAR_H - 8)
    text:SetPoint("RIGHT", -6, 0)
    text:SetJustifyH("CENTER")
    text:SetWordWrap(true)
    return function(mode)
        for _, s in ipairs(steps) do
            local on = (s.key == "full") == (mode == "full")
            Light(s.step, on)
            Light(s.point, on)
            s.selected:SetShown(on)
            s.name:SetFontObject(on and "GameFontNormalLarge" or "GameFontDisableLarge")
            s.icon:SetDesaturated(not on)
            s.icon:SetAlpha(on and 1 or 0.5)
        end
        text:SetText(ModeText(mode))
    end
end

local STARTS = { { "topleft", "Top left (Bag Buddy)" }, { "game", "Bottom right (the game's)" } }
local function BagStartDropdown(parent)
    return ns.UI.Dropdown(parent, 170, function(_, root)
        for _, m in ipairs(STARTS) do
            root:CreateRadio(m[2], function() return (ns.db.bagStart or "topleft") == m[1] end, function()
                ns.db.bagStart = m[1]
                ns.Fire("settings")
            end)
        end
    end, function()
        for _, m in ipairs(STARTS) do
            if m[1] == (ns.db.bagStart or "topleft") then return m[2] end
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

local function PackForDropdown(parent, changed)
    return ns.UI.Dropdown(parent, 170, function(_, root)
        for _, l in ipairs(ns.LOADOUTS) do
            root:CreateRadio(ns.LoadoutText(l), function() return view == l.key end,
                function()
                    view = l.key
                    changed()
                end)
        end
    end, function()
        for _, l in ipairs(ns.LOADOUTS) do
            if l.key == view then return ns.LoadoutText(l) end
        end
    end)
end

local function FreeText(p)
    local slots, total = ns.KeptSlots(p)
    if p == 0 then return "None" end
    return p .. "%  (" .. slots .. " of " .. total .. " slots)"
end

local function FreeDropdown(parent)
    return ns.UI.Dropdown(parent, 170, function(_, root)
        for _, p in ipairs(FREE_STEPS) do
            root:CreateRadio(FreeText(p), function() return ns.FreePercent(view) == p end,
                function() ns.SetFreePercent(p, view) end)
        end
    end, function() return FreeText(ns.FreePercent(view)) end)
end

local function AmountWord(n, each)
    if n < 0 then return "All" end
    if n == 0 then return "None" end
    if each then return n .. " of each" end
    return n == 1 and "1 slot" or (n .. " slots")
end

local function AmountDropdown(parent, group)
    local each = ns.GROUP[group].amount == "each"
    return ns.UI.Dropdown(parent, 170, function(_, root)
        local default = ns.GROUP[group][view] or 0
        root:CreateRadio("Automatic (" .. AmountWord(default, each) .. ")",
            function() return ns.CustomAmount(group, view) == nil end,
            function() ns.SetAmount(group, view, nil) end)
        for _, n in ipairs(AMOUNTS) do
            if n ~= default then
                root:CreateRadio(AmountWord(n, each), function() return ns.CustomAmount(group, view) == n end,
                    function() ns.SetAmount(group, view, n) end)
            end
        end
    end, function()
        local custom = ns.CustomAmount(group, view)
        if custom then return AmountWord(custom, each) end
        return "Automatic (" .. AmountWord(ns.GROUP[group][view] or 0, each) .. ")"
    end)
end

---------------------------------------------------------------------------
-- The category order: a window of its own, a row per group with the game's chat arrows
---------------------------------------------------------------------------

local orderWindow

local function Arrow(parent, up)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(24, 24)
    local name = up and "ScrollUp" or "ScrollDown"
    b:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIcon-" .. name .. "-Up")
    b:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIcon-" .. name .. "-Down")
    b:SetDisabledTexture("Interface\\ChatFrame\\UI-ChatIcon-" .. name .. "-Disabled")
    b:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    return b
end

local function FillOrder()
    local f = orderWindow
    local list = ns.GroupList()
    local frames = {}
    for i, key in ipairs(list) do
        local row = f.pool:Get(i)
        row.key = key
        row.label:SetText(ns.GROUP[key].label)
        row.up:SetEnabled(i > 1)
        row.down:SetEnabled(i < #list)
        frames[i] = row
    end
    f.pool:HideFrom(#list + 1)
    ns.UI.Stack(f.content, frames)
end

local function Move(key, by)
    local list = ns.GroupList()
    for i, k in ipairs(list) do
        if k == key and list[i + by] then
            ns.MoveGroup(key, list[i + by])
            break
        end
    end
    ns.Fire("rulesChanged")
    FillOrder()
end

local function CreateOrder()
    local f = ns.UI.Window("BagBuddyOrderWindow", "Bag Buddy - Category Order", 380, 560)
    ns.UI.Page(f)
    orderWindow = f
    local note = ns.UI.Text(f.toolbar, "GameFontHighlight")
    note:SetPoint("LEFT", 6, 0)
    note:SetText("Top first: what you keep starts top left.")
    f.pool = ns.UI.Pool(function()
        local row = ns.UI.Row(f.content, 28)
        row.label = ns.UI.Text(row, "GameFontHighlight")
        row.label:SetPoint("LEFT", 8, 0)
        row.down = Arrow(row, false)
        row.down:SetPoint("RIGHT", -6, 0)
        row.up = Arrow(row, true)
        row.up:SetPoint("RIGHT", row.down, "LEFT", -2, 0)
        row:Track(row.up)
        row:Track(row.down)
        row.up:SetScript("OnClick", function() Move(row.key, -1) end)
        row.down:SetScript("OnClick", function() Move(row.key, 1) end)
        return row
    end)
    local reset = ns.UI.Button(f.footer, "Reset", 100, 22)
    reset:SetPoint("RIGHT", 0, 0)
    reset:SetScript("OnClick", function()
        ns.db.groupOrder = nil
        ns.Fire("rulesChanged")
        FillOrder()
    end)
    f:SetScript("OnShow", FillOrder)
    return f
end

function ns.OpenOrder()
    if not orderWindow then
        local ok, result = pcall(CreateOrder)
        if not ok then
            orderWindow = nil
            ns.Print("could not build the window: " .. tostring(result))
            return
        end
    end
    orderWindow:Show()
    FillOrder()
end

---------------------------------------------------------------------------
-- The Settings tab
---------------------------------------------------------------------------

local function KeptCount()
    local n = 0
    for _ in pairs(ns.db.coffer or {}) do n = n + 1 end
    return n
end

local function Create(page)
    local spec = PAGES[page]
    local f = ns.CreateWindow(spec.window, "Bag Buddy", page)
    windows[page] = f
    local boxes, sections, dropdowns = {}, {}, {}
    view = view or ns.LoadoutMode()

    -- the footer: a change that needs a reload waits for this button (only the mode needs one)
    local reload
    if page == "settings" then
        reload = ns.UI.Button(f.footer, "Reload to apply", 150, 22)
        reload:SetPoint("RIGHT", 0, 0)
        reload:SetScript("OnClick", function()
            if ns.db.nextLevel then ns.SetLevel(ns.db.nextLevel) else ReloadUI() end
        end)
    end

    local forget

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
        for _, dd in ipairs(dropdowns) do
            if dd.GenerateMenu then dd:GenerateMenu() end
        end
        if forget then
            local n = KeptCount()
            forget:SetText(n > 0 and ("Forget all (" .. n .. ")") or "None yet")
            forget:SetEnabled(n > 0)
        end
    end
    local paint
    local function Pending()
        if paint then paint(ns.db.nextLevel or ns.Mode()) end
        local waiting = reload and ns.db.nextLevel ~= nil
        if reload then reload:SetShown(waiting) end
        f.status:SetText(waiting and "Applies after a reload." or "")
        Layout(ns.db.nextLevel or ns.Mode())
    end

    f.toolbar.text = ns.UI.Text(f.toolbar, "GameFontHighlight")
    f.toolbar.text:SetPoint("LEFT", 6, 0)
    f.toolbar.text:SetText(spec.top)

    -- the Settings page: the mode ribbon between the toolbar and the list, the list moved down
    if page == "settings" then
        local holder = CreateFrame("Frame", nil, f)
        holder:SetPoint("TOPLEFT", 14, -64)
        holder:SetPoint("TOPRIGHT", -14, -64)
        holder:SetHeight(RIBBON_H)
        f.body:SetPoint("TOPLEFT", 8, -64 - RIBBON_H)
        paint = Ribbon(holder, function(mode)
            if mode == "full" and ns.OtherBagAddon() then
                return StaticPopup_Show("BAGBUDDY_TAKE_OVER", ns.OtherBagAddon())
            end
            if mode == "sidekick" and ns.OtherBagAddon() then return end
            ns.PickLevel(mode)
            Pending()
        end)
    end

    local function Add(row, dd)
        if dd then
            row:Control(dd)
            table.insert(dropdowns, dd)
        end
    end

    -- the game's Settings rows, by what they are about
    for _, section in ipairs(spec.sections) do
        local rows = {}
        for _, key in ipairs(section.keys) do
            local c = SETTINGS[key]
            local row = ns.UI.SettingRow(f.content, c.label, ICONS[key] and function(t) SetIcon(t, ICONS[key]) end)
            if key == "ahShare" then
                Add(row, AHShareDropdown(row))
            elseif key == "bagStart" then
                Add(row, BagStartDropdown(row))
            elseif key == "gearRole" then
                Add(row, GearDropdown(row))
            elseif key == "packFor" then
                Add(row, PackForDropdown(row, Pending))
            elseif key == "free" then
                Add(row, FreeDropdown(row))
            elseif c.amount then
                Add(row, AmountDropdown(row, c.amount))
            elseif key == "order" then
                local open = ns.UI.Button(row, "Change", 120, 22)
                open:SetScript("OnClick", ns.OpenOrder)
                row:Control(open)
            elseif key == "kept" then
                forget = ns.UI.Button(row, "None yet", 150, 22)
                forget:SetScript("OnClick", function()
                    wipe(ns.db.coffer)
                    ns.Fire("rulesChanged")
                    Pending()
                end)
                row:Control(forget)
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
    ns.On("rulesChanged", function()
        if f:IsShown() then Pending() end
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

local function OpenPage(page)
    if not windows[page] then
        local ok, result = pcall(Create, page)
        if not ok then
            windows[page] = nil
            ns.Print("could not build the " .. page .. " page: " .. tostring(result))
            return
        end
    end
    windows[page]:Show()
end

function ns.OpenSettings() OpenPage("settings") end
function ns.OpenPacking() OpenPage("packing") end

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
    note:SetText("Yes: it packs, sorts and sells, made for your class, level and professions."
        .. "\n\nNo: your bags stay the game's, and Bag Buddy only tells you what you can throw away.")

    for i, choice in ipairs({ { "full", "Yes, run my bags" }, { "sidekick", "No, just the clean-up" } }) do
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
