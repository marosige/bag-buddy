--[[
Bag Buddy - the settings page (owner, 0.1.406: in the game's own options, Options > AddOns > Bag Buddy;
/bab options, the bag window's gear or a right-click on the minimap button open it), and the first-run
window. The page is a canvas of the game's Settings panel and follows docs/ui.md (UI.lua): a section
per place with the game's Settings rows (icon and label on the left, the control on the right). Nothing
reloads by itself: "Reload to apply" in the footer.
The category order (owner, 0.1.408: back here from Bank Buddy's Packing page, which is gone; what Pack
Bags carries now comes from the Carry lists): a window of its own, the same for all your characters.
What you keep is on a Carry or Bank list now (Pockets.lua).
]]

local ADDON, ns = ...

-- (owner, 2026-12-22) Enchanted Bag has no defaults to go back to: its button empties the lists; the other level's lists stay
StaticPopupDialogs["BAGBUDDY_CLEAR_LISTS"] = {
    text = "Empty every list of this character in Enchanted Bag?",
    button1 = OKAY or "Okay",
    button2 = CANCEL or "Cancel",
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    OnAccept = function()
        ns.ResetLists()
        ns.Print("the lists are empty.")
    end,
}

StaticPopupDialogs["BAGBUDDY_RESET_LISTS"] = {
    text = "Delete every list of this character and start from the default lists?",
    button1 = OKAY or "Okay",
    button2 = CANCEL or "Cancel",
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    OnAccept = function()
        ns.ResetLists()
        ns.Print("the lists are the defaults again.")
    end,
}

-- full = only when Bag Buddy runs the bags (Enchanted Bag and Bag Buddy); detail = only in Bag Buddy; when(): shown only then; about(mode): the grey line
local SETTINGS = {
    showCoin = { full = true, label = "Marks on your bags",
        about = function() return "Where each item goes, in its corner" end },
    bagStart = { full = true, label = "Your bags start",
        about = function() return "Where the first slot is" end },
    showWidget = { full = true, label = "To-do beside the backpack",
        about = function() return "In place of the game's bag slots: what your bags need" end },
    showBagSlots = { full = true, label = "Bag slots",
        about = function() return "Under the bag window's bags: your bags to swap one, and the keyring" end },
    auctionOn = { full = true, detail = true, label = "Auction",
        about = function() return "Auction window and scan, auction prices, auction or vendor for each item. Off: for another auction addon" end },
    showAHPrice = { full = true, detail = true, label = "Auction price in tooltips",
        when = function() return ns.db.auctionOn ~= false end,
        about = function() return "Vendor and auction price lines on items" end },
    showTooltip = { full = true, label = "Advice in tooltips",
        about = function() return "What to do with each item, and why" end },
    farewell = { full = true, label = "Farewell",
        when = function() return ns.db.farewell or (ns.GameChanges and next(ns.GameChanges()) ~= nil) end,
        about = function() return "The to-do lists the game settings Bag Buddy changed, to put back" end },
    showBagFree = { full = true, label = "Free bag slots",
        about = function() return "On the bag window's icon: your bags only" end },
    showBankFree = { full = true, label = "Free bank slots",
        about = function() return "On Bank Buddy's icon: your bank only, not the warband bank" end },
    freeStyle = { full = true, label = "How free slots look",
        when = function() return ns.db.showBagFree ~= false end,
        about = function() return "The game's (27) under the icon, or Bag Buddy's 27 in its corner" end },
    bagPoint = { full = true, label = "Bag Buddy window",
        about = function() return "Drag its title to move it; Reset puts it back" end },
    bankPoint = { full = true, label = "Bank Buddy window",
        about = function() return "Drag its title to move it, at the bank or away; Reset puts it back" end },
    widgetPoint = { full = true, label = "To-do list",
        about = function() return "Click the open list to keep it and drag it; Reset puts it back" end },
    bestIsMine = { full = true, detail = true, label = "Best supply is mine",
        about = function() return "Use the best you own as \"my level\", even when low; weaker ones fill the slots left" end },
    clearLists = { full = true, simpleOnly = true, label = "Lists",
        about = function() return "Empty your lists and start again" end },
    resetLists = { full = true, detail = true, label = "Lists",
        about = function() return "Delete every list and start from the defaults" end },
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
-- the page: the sentence at the top and its sections
local TOP_TEXT = "Who runs your bags? Everything below follows it."
local SECTIONS = {
    { title = "Your bags", keys = { "bagStart", "showBagSlots", "showCoin", "showTooltip",
        "showWidget" } },
    { title = "Free slots", keys = { "showBagFree", "freeStyle" } },
    { title = "Windows", keys = { "bagPoint", "bankPoint", "widgetPoint" } },
    { title = "Other", keys = { "auctionOn", "showAHPrice", "bestIsMine", "resetLists", "clearLists", "showMinimapButton", "farewell" } },
    -- (owner, 0.1.385) closed at first; opened or closed it stays so (saved)
    { title = "Developer Options", keys = { "devOpenTogether", "debugExport", "debugLast", "debugCalc" },
        collapse = "devOptionsOpen" },
}

-- left of each setting's text: the mark or button it turns on (a game file, else the next one)
local function Coin(t)
    if not ns.SetAtlas(t, "bags-junkcoin") then t:SetTexture("Interface\\MoneyFrame\\UI-GoldIcon") end
end
local ICONS = {
    auctionOn = { "Interface\\Minimap\\Tracking\\Auctioneer" },
    showAHPrice = { "Interface\\MoneyFrame\\UI-GoldIcon" },
    showCoin = Coin,
    bagStart = { "Interface\\Icons\\INV_Misc_Bag_10", "Interface\\Icons\\INV_Misc_Bag_08" },
    showTooltip = { "Interface\\GossipFrame\\GossipGossipIcon", "Interface\\Icons\\INV_Misc_Note_02" },
    showMinimapButton = { "Interface\\AddOns\\BagBuddy\\icon.tga" },
    showWidget = { "Interface\\GossipFrame\\AvailableQuestIcon" },
    showBagSlots = { "Interface\\Icons\\INV_Misc_Bag_10_Blue", "Interface\\Icons\\INV_Misc_Bag_08" },
    farewell = { "Interface\\Icons\\INV_Letter_15" },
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
    if c.full and mode == "sidekick" then return false end
    if c.detail and mode ~= "full" then return false end
    if c.simpleOnly and mode ~= "enchanted" then return false end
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
local BOX_H, RIBBON_H = 196, 206

local STEPS = {
    { key = "sidekick", label = "Make Room", plus = "Includes", about = "Clean Up window\nLoot swap\nYour bags stay the game's", icon = "Interface\\Icons\\INV_Misc_Bag_08" },
    { key = "enchanted", label = "Enchanted Bag", plus = "Everything in Make Room, plus", about = "Bag Buddy runs your bags\nLocked places\nMove to bank\nGrey items sold", icon = "Interface\\Icons\\INV_Misc_Bag_EnchantedMageweave" },
    { key = "full", label = "Bag Buddy", plus = "Everything in Enchanted Bag, plus", about = "Packing lists for every loadout\nSell and send runs\nAuction prices\nDetailed filters", icon = "Interface\\AddOns\\BagBuddy\\icon.tga" },
}

local function ModeText(mode)
    local other = ns.OtherBagAddon()
    if mode == "full" then
        return other and ("Click Bag Buddy to turn " .. other .. " off and let Bag Buddy pack, sort and sell your bags.")
            or "Bag Buddy packs, sorts and sells your bags with detailed lists, made for your class, level and professions."
    elseif mode == "enchanted" then
        return other and ("Click Enchanted Bag to turn " .. other .. " off and let Bag Buddy run your bags.")
            or "Simple bags and bank: lock what stays where, move things to the bank, and grey items are sold."
    end
    return (other and (other .. " runs your bags.") or "The game's bags, or another bag addon.")
        .. " Bag Buddy adds the Make Room window (Clean Up) and the loot swap."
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
    -- the lines between the sides, the sides a third of the box each (laid out again when the box changes size)
    local lines = {}
    for i = 1, 2 do
        lines[i] = box:CreateTexture(nil, "ARTWORK")
        lines[i]:SetWidth(1)
        lines[i]:SetColorTexture(1, 0.82, 0, 0.35)
    end

    local sides = {}
    local function Place()
        local third = ((tonumber((box:GetWidth())) or 0) - 12) / 3
        if third <= 0 then return end
        for i, side in ipairs(sides) do
            side.button:ClearAllPoints()
            side.button:SetPoint("TOPLEFT", box, "TOPLEFT", 6 + (i - 1) * third, -6)
            side.button:SetSize(third, BOX_H - 12)
        end
        for i, line in ipairs(lines) do
            line:ClearAllPoints()
            line:SetPoint("TOP", box, "TOPLEFT", 6 + i * third, -10)
            line:SetPoint("BOTTOM", box, "BOTTOMLEFT", 6 + i * third, 10)
        end
    end
    for i, l in ipairs(STEPS) do
        local b = CreateFrame("Button", nil, box)
        local glow = b:CreateTexture(nil, "BACKGROUND", nil, 2)
        glow:SetAllPoints()
        glow:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
        glow:SetBlendMode("ADD")
        glow:SetVertexColor(1, 0.75, 0.25)
        local hover = b:CreateTexture(nil, "HIGHLIGHT")
        hover:SetAllPoints()
        hover:SetColorTexture(1, 1, 1, 0.06)
        -- picture, name and a small line, each side its own card
        local icon = b:CreateTexture(nil, "ARTWORK")
        icon:SetSize(36, 36)
        icon:SetPoint("TOP", b, "TOP", 0, -8)
        icon:SetTexture(l.icon)
        local name = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        name:SetPoint("TOP", icon, "BOTTOM", 0, -4)
        name:SetText(l.label)
        -- a plan card: what it adds to the one before, then the list of what it does
        local plus = b:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        plus:SetPoint("TOP", name, "BOTTOM", 0, -4)
        plus:SetWidth(150)
        plus:SetText(l.plus)
        local about = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        about:SetPoint("TOPLEFT", plus, "BOTTOMLEFT", 0, -10)
        about:SetWidth(150)
        about:SetJustifyH("LEFT")
        about:SetWordWrap(true)
        about:SetSpacing(4)
        local lines = {}
        for line in string.gmatch(l.about, "[^\n]+") do
            lines[#lines + 1] = "|TInterface\\RaidFrame\\ReadyCheck-Ready:12|t " .. line
        end
        about:SetText(table.concat(lines, "\n"))
        local tick = b:CreateTexture(nil, "OVERLAY")
        tick:SetSize(16, 16)
        tick:SetPoint("LEFT", name, "RIGHT", 4, 0)
        tick:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready")
        b:SetScript("OnClick", function() pick(l.key) end)
        sides[i] = { key = l.key, button = b, glow = glow, name = name, icon = icon, tick = tick, about = about }
    end
    box:SetScript("OnSizeChanged", Place)
    Place()
    -- what the one that is on means
    local text = holder:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    text:SetPoint("TOPLEFT", box, "BOTTOMLEFT", 6, -7)
    text:SetPoint("RIGHT", box, "RIGHT", -6, 0)
    text:SetJustifyH("CENTER")
    text:SetWordWrap(true)
    return function(mode)
        for _, side in ipairs(sides) do
            local on = side.key == mode
            side.glow:SetShown(on)
            side.tick:SetShown(on)
            side.name:SetFontObject(on and "GameFontNormal" or "GameFontDisable")
            side.icon:SetDesaturated(not on)
            side.icon:SetAlpha(on and 1 or 0.45)
            side.about:SetTextColor(on and 1 or 0.6, on and 1 or 0.6, on and 1 or 0.6)
        end
        text:SetText(ns.OtherBagAddon() and ModeText(mode) or "")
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
        paint(ns.db.nextLevel or ns.Level())
        local waiting = ns.db.nextLevel ~= nil
        reload:SetShown(waiting)
        f.status:SetText(waiting and "Applies after a reload." or "")
        Layout(ns.db.nextLevel or ns.Level())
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
        if mode ~= "sidekick" and ns.OtherBagAddon() then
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
            elseif key == "clearLists" then
                local button = ns.UI.Button(row, "Clear lists", 120, 22)
                button:SetScript("OnClick", function() StaticPopup_Show("BAGBUDDY_CLEAR_LISTS") end)
                row:Control(button)
            elseif key == "resetLists" then
                local button = ns.UI.Button(row, "Reset to defaults", 120, 22)
                button:SetScript("OnClick", function() StaticPopup_Show("BAGBUDDY_RESET_LISTS") end)
                row:Control(button)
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
    title:SetText("How should Bag Buddy help?")

    local note = ns.UI.Text(f.body, "GameFontHighlight")
    note:SetPoint("TOPLEFT", 16, -14)
    note:SetPoint("TOPRIGHT", -16, -14)
    note:SetJustifyH("CENTER")
    note:SetWordWrap(true)
    note:SetText("Bag Buddy: detailed lists that pack, sort and sell for your class, level and professions."
        .. "\n\nEnchanted Bag: simple bags and bank with locked places and a move-to-bank list; grey items are sold."
        .. "\n\nMake Room only: your bags stay the game's, and Bag Buddy only tells you what you can throw away.")

    for i, choice in ipairs({ { "full", "Bag Buddy" }, { "enchanted", "Enchanted Bag" }, { "sidekick", "Make Room only" } }) do
        local button = ns.UI.Button(f.body, choice[2], 130, 24)
        button:SetPoint("BOTTOM", (i - 2) * 140, 14)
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
