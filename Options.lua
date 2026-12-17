--[[
Bag Buddy - the settings page (owner, 0.1.406: in the game's own options, Options > AddOns > Bag Buddy;
/bab options, the bag window's gear or a right-click on the minimap button open it), Bank Buddy's
Packing page, and the first-run window. The page is a canvas of the game's Settings panel and follows
docs/ui.md (UI.lua): a section per place with the game's Settings rows (icon and label on the left,
the control on the right). Nothing reloads by itself: "Reload to apply" in the footer.
Packing (owner, 0.1.229: a tab of its own; 0.1.376: Bank Buddy's, a tab beside the lists; docs/vision.md:
these tune Bag Buddy's own choice, they are not rules; only when Bag Buddy runs the bags): per loadout
the free bag space and the slots of each consumable group; the category order (a window of its own).
What you keep is a Coffer now (Pockets.lua).
]]

local ADDON, ns = ...

local FREE_STEPS = { 0, 5, 10, 15, 20, 25, 30, 40, 50 }
local AMOUNTS = { 0, 1, 2, 3, 4, 6, -1 }
-- the groups with an amount, in the Packing page's order
local AMOUNT_GROUPS = { "food", "drink", "bandage", "healing", "power", "buff", "scroll", "camping", "campmats" }

local view   -- the loadout the Packing page shows

-- full = only when Bag Buddy runs the bags; when(view): shown only then; about(mode): the grey line
local SETTINGS = {
    showCoin = { full = true, label = "Marks on your bags",
        about = function() return "Where each item goes, in its corner" end },
    bagStart = { full = true, label = "Your bags start",
        about = function() return "Where the first slot is" end },
    showWidget = { full = true, label = "To-do beside the backpack",
        about = function() return "In place of the game's bag slots: what your bags need" end },
    showBagSlots = { full = true, label = "Bag slots",
        about = function() return "Under the bag window's bags: your bags to swap one, and the keyring" end },
    showTooltip = { full = true, label = "Advice in tooltips",
        about = function() return "What to do with each item, and why" end },
    packFor = { full = true, label = "Settings for",
        about = function() return "Each way of packing has its own" end },
    free = { full = true, label = "Free bag space",
        when = function() return ns.HasFreeSpace(view) end,
        about = function() return "Pack Bags leaves this much empty" end },
    order = { full = true, label = "Category order",
        about = function() return "From the top left of your bags" end },
    farewell = { full = true, label = "Farewell",
        when = function() return ns.db.farewell or (ns.GameChanges and next(ns.GameChanges()) ~= nil) end,
        about = function() return "The to-do lists the game settings Bag Buddy changed, to put back" end },
    showBagFree = { full = true, label = "Free bag slots",
        about = function() return "On the bag window's icon: your bags only" end },
    showBankFree = { full = true, label = "Free bank slots",
        about = function() return "On Bank Buddy's icon: your bank only, not the warband bank" end },
    freeStyle = { full = true, label = "How free slots look",
        when = function() return ns.db.showBagFree ~= false or ns.db.showBankFree ~= false end,
        about = function() return "The game's (27) under the icon, or Bag Buddy's 27 in its corner" end },
    bagPoint = { full = true, label = "Bag Buddy window",
        about = function() return "Drag its title to move it; Reset puts it back" end },
    bankPoint = { full = true, label = "Bank Buddy window",
        about = function() return "Drag its title to move it, at the bank or away; Reset puts it back" end },
    widgetPoint = { full = true, label = "To-do list",
        about = function() return "Click the open list to keep it and drag it; Reset puts it back" end },
    showMinimapButton = { label = "Minimap button",
        about = function() return "Click it for the clean-up lists" end },
    devOpenTogether = { full = true, label = "Open both windows together",
        about = function() return "For testing: Bag Buddy beside Bank Buddy" end },
    debugExport = { label = "Debug export",
        about = function() return "Your data and calculations, to check" end },
    debugLast = { label = "Last export",
        when = function() return ns.DebugLast and ns.DebugLast() ~= nil end,
        about = function() return ns.DebugLastText and ns.DebugLastText() or "" end },
    debugCalc = { label = "List calculations",
        about = function() return "What Bag Buddy works out, and why" end },
}
for _, group in ipairs(AMOUNT_GROUPS) do
    SETTINGS["amount:" .. group] = { full = true, label = ns.GROUP[group].label, amount = group }
end

local AMOUNT_KEYS = {}
for _, group in ipairs(AMOUNT_GROUPS) do table.insert(AMOUNT_KEYS, "amount:" .. group) end

-- the page: the sentence at the top and its sections
local TOP_TEXT = "Who runs your bags? Everything below follows it."
local SECTIONS = {
    { title = "Your bags", keys = { "bagStart", "showBagSlots", "showCoin", "showTooltip", "showWidget" } },
    { title = "Free slots", keys = { "showBagFree", "showBankFree", "freeStyle" } },
    { title = "Windows", keys = { "bagPoint", "bankPoint", "widgetPoint" } },
    { title = "Other", keys = { "showMinimapButton", "farewell" } },
    -- (owner, 0.1.385) closed at first; opened or closed it stays so (saved)
    { title = "Developer Options", keys = { "devOpenTogether", "debugExport", "debugLast", "debugCalc" },
        collapse = "devOptionsOpen" },
}

-- Bank Buddy's Packing page (ns.PackingPage)
local PACKING_SECTIONS = {
    { title = "Loadout", keys = { "packFor", "free" } },
    { title = "Bag slots for each", keys = AMOUNT_KEYS },
    { title = "Your items", keys = { "order" } },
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
    showCoin = Coin,
    bagStart = { "Interface\\Icons\\INV_Misc_Bag_10", "Interface\\Icons\\INV_Misc_Bag_08" },
    showTooltip = { "Interface\\GossipFrame\\GossipGossipIcon", "Interface\\Icons\\INV_Misc_Note_02" },
    showMinimapButton = { "Interface\\AddOns\\BagBuddy\\icon.tga" },
    showWidget = { "Interface\\GossipFrame\\AvailableQuestIcon" },
    showBagSlots = { "Interface\\Icons\\INV_Misc_Bag_10_Blue", "Interface\\Icons\\INV_Misc_Bag_08" },
    farewell = { "Interface\\Icons\\INV_Letter_15" },
    packFor = { "Interface\\GossipFrame\\AvailableQuestIcon" },
    free = { "Interface\\Icons\\INV_Misc_Bag_08" },
    order = { "Interface\\Icons\\INV_Misc_Note_01" },
    bagPoint = { "Interface\\AddOns\\BagBuddy\\backpack.tga" },
    bankPoint = { "Interface\\AddOns\\BagBuddy\\bankbuddy.tga" },
    widgetPoint = { "Interface\\GossipFrame\\AvailableQuestIcon" },
    showBagFree = { "Interface\\AddOns\\BagBuddy\\backpack.tga" },
    showBankFree = { "Interface\\AddOns\\BagBuddy\\bankbuddy.tga" },
    freeStyle = { "Interface\\Icons\\INV_Misc_Bag_08" },
    devOpenTogether = { "Interface\\AddOns\\BagBuddy\\bankbuddy.tga" },
    debugExport = { "Interface\\Icons\\INV_Misc_Note_06", "Interface\\Icons\\INV_Misc_Note_01" },
    debugLast = { "Interface\\Icons\\INV_Misc_Note_01" },
    debugCalc = { "Interface\\Icons\\INV_Misc_Book_09", "Interface\\Icons\\INV_Misc_Note_01" },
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

-- is the setting used in `mode` (the one picked, maybe before a reload)
local function Shown(key, mode)
    local c = SETTINGS[key]
    if c.full and mode ~= "full" then return false end
    if c.when and not c.when() then return false end
    return true
end

---------------------------------------------------------------------------
-- The controls that are not a checkbox
---------------------------------------------------------------------------

-- who runs your bags (owner, 0.1.235: everything depends on it, so not a row of the list but a header
-- over it; 0.1.236: Sidekick left, Bag Buddy right, no arrow but something nobler): one box in the
-- frame of the game's dialogs (the diamond metal nine-slice), split in two; the side that is on has
-- the quest log's gold glow, a full colour icon and a gold name, the other is grey. Under the box,
-- what the one that is on means. Next to another bag addon Sidekick is on by itself, and Bag Buddy's
-- side offers to turn that addon off
local BOX_H, RIBBON_H = 54, 84

local STEPS = {
    { key = "sidekick", label = "Sidekick", icon = "Interface\\Icons\\INV_Misc_Bag_08" },
    { key = "full", label = "Bag Buddy", icon = "Interface\\AddOns\\BagBuddy\\icon.tga" },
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

-- the header in `holder`; returns paint(mode)
local function Ribbon(holder, pick)
    local box = CreateFrame("Frame", nil, holder)
    box:SetPoint("TOPLEFT", 2, -2)
    box:SetPoint("TOPRIGHT", -2, -2)
    box:SetHeight(BOX_H)
    local bg = box:CreateTexture(nil, "BACKGROUND")
    bg:SetPoint("TOPLEFT", 4, -4)
    bg:SetPoint("BOTTOMRIGHT", -4, 4)
    bg:SetTexture("Interface\\DialogFrame\\UI-DialogBox-Background-Dark")
    if NineSliceUtil and NineSliceUtil.ApplyLayoutByName then
        pcall(NineSliceUtil.ApplyLayoutByName, box, "Dialog")
    end
    -- the line between the two sides
    local line = box:CreateTexture(nil, "ARTWORK")
    line:SetWidth(1)
    line:SetPoint("TOP", 0, -10)
    line:SetPoint("BOTTOM", 0, 10)
    line:SetColorTexture(1, 0.82, 0, 0.35)

    local sides = {}
    for i, l in ipairs(STEPS) do
        local b = CreateFrame("Button", nil, box)
        if i == 1 then
            b:SetPoint("TOPLEFT", 6, -6)
            b:SetPoint("BOTTOMRIGHT", box, "BOTTOM", -1, 6)
        else
            b:SetPoint("TOPLEFT", box, "TOP", 1, -6)
            b:SetPoint("BOTTOMRIGHT", -6, 6)
        end
        local glow = b:CreateTexture(nil, "BACKGROUND", nil, 2)
        glow:SetAllPoints()
        glow:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
        glow:SetBlendMode("ADD")
        glow:SetVertexColor(1, 0.75, 0.25)
        local hover = b:CreateTexture(nil, "HIGHLIGHT")
        hover:SetAllPoints()
        hover:SetColorTexture(1, 1, 1, 0.06)
        local name = b:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        name:SetPoint("CENTER", 16, 0)
        name:SetText(l.label)
        local icon = b:CreateTexture(nil, "ARTWORK")
        icon:SetSize(30, 30)
        icon:SetPoint("RIGHT", name, "LEFT", -10, 0)
        icon:SetTexture(l.icon)
        local tick = b:CreateTexture(nil, "OVERLAY")
        tick:SetSize(16, 16)
        tick:SetPoint("LEFT", name, "RIGHT", 8, 0)
        tick:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready")
        b:SetScript("OnClick", function() pick(l.key) end)
        sides[i] = { key = l.key, glow = glow, name = name, icon = icon, tick = tick }
    end
    -- what the one that is on means
    local text = holder:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    text:SetPoint("TOPLEFT", box, "BOTTOMLEFT", 6, -7)
    text:SetPoint("RIGHT", box, "RIGHT", -6, 0)
    text:SetJustifyH("CENTER")
    text:SetWordWrap(true)
    return function(mode)
        for _, side in ipairs(sides) do
            local on = (side.key == "full") == (mode == "full")
            side.glow:SetShown(on)
            side.tick:SetShown(on)
            side.name:SetFontObject(on and "GameFontNormalLarge" or "GameFontDisableLarge")
            side.icon:SetDesaturated(not on)
            side.icon:SetAlpha(on and 1 or 0.45)
        end
        text:SetText(ModeText(mode))
    end
end

local STARTS = { { "topleft", "Top left (Bag Buddy)" }, { "game", "Bottom right (Blizzard)" } }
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

local FREE_STYLES = { { "game", "Blizzard: (27)" }, { "buddy", "Bag Buddy: 27" } }
local function FreeStyleDropdown(parent)
    return ns.UI.Dropdown(parent, 170, function(_, root)
        for _, m in ipairs(FREE_STYLES) do
            root:CreateRadio(m[2], function() return (ns.db.freeStyle or "game") == m[1] end, function()
                ns.db.freeStyle = m[1]
                ns.Fire("settings")
            end)
        end
    end, function()
        for _, m in ipairs(FREE_STYLES) do
            if m[1] == (ns.db.freeStyle or "game") then return m[2] end
        end
    end)
end

local function PackForDropdown(parent, changed, width)
    return ns.UI.Dropdown(parent, width or 170, function(_, root)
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

local function FreeDropdown(parent, width)
    return ns.UI.Dropdown(parent, width or 170, function(_, root)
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

local function AmountDropdown(parent, group, width)
    local each = ns.GROUP[group].amount == "each"
    return ns.UI.Dropdown(parent, width or 170, function(_, root)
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
-- The settings page: a canvas of the game's options (Options > AddOns > Bag Buddy)
---------------------------------------------------------------------------

-- what the options' right side measures at first (the list follows whatever size the panel has later);
-- from the top: the title, the sentence (its band starts at PAGE_TOP), the mode ribbon, the list
local CANVAS_WIDTH = 640
local PAGE_TOP = 40

-- builds the page into f, the frame the options show; returns the function that brings it up to date
local function Build(f)
    ns.UI.Page(f, { top = PAGE_TOP, left = 8 })
    local boxes, sections, dropdowns = {}, {}, {}

    local logo = f:CreateTexture(nil, "ARTWORK")
    logo:SetSize(26, 26)
    logo:SetPoint("TOPLEFT", 14, -10)
    logo:SetTexture("Interface\\AddOns\\BagBuddy\\icon.tga")
    local title = ns.UI.Text(f, "GameFontNormalLarge")
    title:SetPoint("LEFT", logo, "RIGHT", 8, 0)
    title:SetText("Bag Buddy")

    -- the footer: a change that needs a reload waits for this button (only the mode needs one)
    local reload = ns.UI.Button(f.footer, "Reload to apply", 150, 22)
    reload:SetPoint("RIGHT", 0, 0)
    reload:SetScript("OnClick", function()
        if ns.db.nextLevel then ns.SetLevel(ns.db.nextLevel) else ReloadUI() end
    end)

    -- the rows that apply to the mode picked, before a reload too (a closed section: its header only,
    -- its rows hidden)
    local function Layout(mode)
        local list = {}
        for _, section in ipairs(sections) do
            section.header:Hide()
            local open = not section.collapse or ns.db[section.collapse] == true
            if section.Paint then section.Paint(open) end
            local first = true
            for _, row in ipairs(section.rows) do
                row:Hide()
                if Shown(row.key, mode) then
                    if first then table.insert(list, section.header) end
                    first = false
                    if open then
                        local about = SETTINGS[row.key].about
                        if about then row:About(about(mode)) end
                        table.insert(list, row)
                    end
                end
            end
        end
        ns.UI.Stack(f.content, list)
        for _, dd in ipairs(dropdowns) do
            if dd.GenerateMenu then dd:GenerateMenu() end
        end
    end
    local paint
    local function Pending()
        paint(ns.db.nextLevel or ns.Mode())
        local waiting = ns.db.nextLevel ~= nil
        reload:SetShown(waiting)
        f.status:SetText(waiting and "Applies after a reload." or "")
        Layout(ns.db.nextLevel or ns.Mode())
    end

    f.toolbar.text = ns.UI.Text(f.toolbar, "GameFontHighlight")
    f.toolbar.text:SetPoint("LEFT", 6, 0)
    f.toolbar.text:SetText(TOP_TEXT)

    -- the mode ribbon between the toolbar and the list, the list moved down
    local holder = CreateFrame("Frame", nil, f)
    holder:SetPoint("TOPLEFT", 14, -(PAGE_TOP + 37))
    holder:SetPoint("TOPRIGHT", -14, -(PAGE_TOP + 37))
    holder:SetHeight(RIBBON_H)
    f.body:SetPoint("TOPLEFT", 8, -(PAGE_TOP + 37 + RIBBON_H))
    paint = Ribbon(holder, function(mode)
        if mode == "full" and ns.OtherBagAddon() then
            return StaticPopup_Show("BAGBUDDY_TAKE_OVER", ns.OtherBagAddon())
        end
        if mode == "sidekick" and ns.OtherBagAddon() then return end
        ns.PickLevel(mode)
        Pending()
    end)
    -- the rows are as wide as the list, whatever size the options give the page
    f.scroll:HookScript("OnSizeChanged", function(_, width) f.content:SetWidth(width) end)

    local function Add(row, dd)
        if dd then
            row:Control(dd)
            table.insert(dropdowns, dd)
        end
    end

    -- the game's Settings rows, by what they are about
    for _, section in ipairs(SECTIONS) do
        local rows = {}
        for _, key in ipairs(section.keys) do
            local c = SETTINGS[key]
            local row = ns.UI.SettingRow(f.content, c.label, ICONS[key] and function(t) SetIcon(t, ICONS[key]) end)
            if key == "bagStart" then
                Add(row, BagStartDropdown(row))
            elseif key == "freeStyle" then
                Add(row, FreeStyleDropdown(row))
            elseif key == "debugExport" or key == "debugLast" or key == "debugCalc" then
                local labels = { debugExport = "Export", debugLast = "Show", debugCalc = "Open" }
                local button = ns.UI.Button(row, labels[key], 120, 22)
                button:SetScript("OnClick", function()
                    if key == "debugExport" then ns.DebugExport()
                    elseif key == "debugLast" then ns.ShowDebugExport()
                    else ns.OpenCalculations() end
                end)
                row:Control(button)
            elseif key == "bagPoint" or key == "bankPoint" or key == "widgetPoint" then
                local reset = ns.UI.Button(row, _G.RESET or "Reset", 120, 22)
                reset:SetScript("OnClick", function(self)
                    if key == "bagPoint" then ns.ResetBagPosition()
                    elseif key == "bankPoint" then ns.ResetBankPosition()
                    else ns.ResetWidgetPosition() end
                    self:SetEnabled(false)
                end)
                row:Control(reset)
                row.reset = reset
            else
                local box = row:Control(ns.UI.Checkbox(row))
                box:SetChecked(ns.db[key])
                box:SetScript("OnClick", function(self)
                    ns.db[key] = self:GetChecked() and true or false
                    if key == "farewell" and ns.StartFarewell then ns.StartFarewell(ns.db[key]) end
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
        local entry = { header = h, rows = rows, collapse = section.collapse }
        if section.collapse then
            -- the header opens and closes it: its name at the start as every section's, a + / - at its
            -- right end (owner, 0.1.387; the quest log's, else the game's old plus and minus buttons)
            local toggle = CreateFrame("Button", nil, h)
            toggle:SetAllPoints()
            local light = toggle:CreateTexture(nil, "HIGHLIGHT")
            light:SetAllPoints()
            light:SetColorTexture(1, 1, 1, 0.06)
            toggle:SetScript("OnClick", function()
                ns.db[section.collapse] = not ns.db[section.collapse]
                Pending()
            end)
            h.toggle = toggle
            h.expand = toggle:CreateTexture(nil, "ARTWORK")
            h.expand:SetSize(14, 14)
            h.expand:SetPoint("BOTTOMRIGHT", -6, 8)
            function entry.Paint(open)
                if not ns.SetAtlas(h.expand, open and "QuestLog-icon-shrink" or "QuestLog-icon-expand") then
                    h.expand:SetTexture(open and "Interface\\Buttons\\UI-MinusButton-Up" or "Interface\\Buttons\\UI-PlusButton-Up")
                end
            end
        end
        table.insert(sections, entry)
    end
    if f.empty then f.empty:Hide() end

    ns.On("rulesChanged", function()
        if f:IsShown() then Pending() end
    end)
    ns.On("debugExport", function()
        if f:IsShown() then Pending() end
    end)
    -- (what was changed elsewhere meanwhile, the bag menu's checkboxes for one, is read again)
    return function()
        for key, box in pairs(boxes) do box:SetChecked(ns.db[key]) end
        for _, section in ipairs(sections) do
            for _, row in ipairs(section.rows) do
                if row.reset then row.reset:SetEnabled(ns.db[row.key] ~= nil) end
            end
        end
        Pending()
    end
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

local canvas, built, refresh   -- the page's frame, whether it is built, and what brings it up to date
local category                   -- its place under AddOns in the game's options

-- the options show the page: built the first time, read again each time
local function ShowPage()
    if not built then
        built = true
        local ok, result = pcall(Build, canvas)
        if not ok then
            ns.Print("could not build the settings page: " .. tostring(result))
            return
        end
        refresh = result
    end
    if refresh then refresh() end
end

local function Canvas()
    if not canvas then
        canvas = CreateFrame("Frame", "BagBuddyOptions", UIParent)
        canvas:Hide()
        canvas.width = CANVAS_WIDTH
        canvas:SetScript("OnShow", ShowPage)
    end
    return canvas
end

-- the page, built (the game builds it by showing it when Bag Buddy is picked in its options)
function ns.SettingsPage()
    local f = Canvas()
    ShowPage()
    return f
end

-- the page's place in the game's options, made once; nil when the client has no such options
local function Category()
    if category then return category end
    local api = Settings
    local hasApi = api and api.RegisterCanvasLayoutCategory and api.RegisterAddOnCategory and api.OpenToCategory
    if not hasApi then return nil end
    local ok, made = pcall(api.RegisterCanvasLayoutCategory, Canvas(), "Bag Buddy")
    if not ok or not made then return nil end
    category = made
    api.RegisterAddOnCategory(category)
    return category
end
ns.On("loaded", Category)

-- the game's options, on Bag Buddy's page (/bab options, the bag window's gear, the minimap button)
function ns.OpenSettings()
    local made = Category()
    if not made then
        ns.Print("the game's options are not available, so the settings cannot be shown.")
        return
    end
    local ok = pcall(Settings.OpenToCategory, made:GetID())
    if not ok then ns.Print("could not open the game's options.") end
end

---------------------------------------------------------------------------
-- Bank Buddy's Packing page (owner, 0.1.376: beside the lists, out of the Bag Buddy window): in the
-- pockets' narrow column, each row's label over its control
---------------------------------------------------------------------------

local PACKING_DROPDOWN_W = 180

-- a frame with .height for the pockets panel (PocketTab.lua); page:Refresh(width) lays it out again.
-- changed(): a loadout was picked here (the free space row comes and goes)
function ns.PackingPage(parent, changed)
    view = view or ns.LoadoutMode()
    local page = CreateFrame("Frame", nil, parent)
    page.height = 1
    local sections, dropdowns = {}, {}
    for _, section in ipairs(PACKING_SECTIONS) do
        local rows = {}
        for _, key in ipairs(section.keys) do
            local c = SETTINGS[key]
            local row = ns.UI.SettingRow(page, c.label, ICONS[key] and function(t) SetIcon(t, ICONS[key]) end,
                { stacked = true })
            local control
            if key == "packFor" then
                control = PackForDropdown(row, changed, PACKING_DROPDOWN_W)
            elseif key == "free" then
                control = FreeDropdown(row, PACKING_DROPDOWN_W)
            elseif c.amount then
                control = AmountDropdown(row, c.amount, PACKING_DROPDOWN_W)
            elseif key == "order" then
                control = ns.UI.Button(row, "Change", 120, 22)
                control:SetScript("OnClick", ns.OpenOrder)
            end
            if control then
                row:Control(control)
                if key ~= "order" then table.insert(dropdowns, control) end
            end
            if c.about then row:About(c.about("full")) end
            row.key = key
            table.insert(rows, row)
        end
        local h = ns.UI.SectionHeader(page)
        h:Set(section.title)
        table.insert(sections, { header = h, rows = rows })
    end
    function page:Refresh(width)
        local list = {}
        for _, section in ipairs(sections) do
            section.header:Hide()
            local first = true
            for _, row in ipairs(section.rows) do
                row:Hide()
                if Shown(row.key, "full") then
                    if first then table.insert(list, section.header) end
                    first = false
                    row:Fit(width)
                    table.insert(list, row)
                end
            end
        end
        self.height = ns.UI.Stack(self, list)
        self:SetHeight(self.height)
        for _, dd in ipairs(dropdowns) do
            if dd.GenerateMenu then dd:GenerateMenu() end
        end
    end
    return page
end

-- Bank Buddy on its Packing page (at the bank the live one, else as you last saw it)
function ns.OpenPacking()
    if not ns.Full() then return end
    if not (ns.BankBuddyShown and ns.BankBuddyShown()) and ns.ToggleBankBuddy then ns.ToggleBankBuddy() end
    if ns.ShowPocketKind then ns.ShowPocketKind("packing") end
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
