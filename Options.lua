--[[
Bag Buddy - the settings page (in the game's own options, Options > AddOns > Bag Buddy; /bab options, the bag window's
gear or a right-click on the minimap button open it), and the first-run window.
The page is a canvas of the game's Settings panel, laid out as the game's own settings lists: the title with what waits
for a reload beside it, and under it one list that scrolls as a whole (owner, 2026-12-22): how much Bag Buddy does (three
cards, ns.LEVELS), the settings of the level picked, Developer Options last. Nothing reloads by itself.
]]

local ADDON, ns = ...

local NAME = {}   -- a level's name as the player sees it, by its key
for _, level in ipairs(ns.LEVELS) do NAME[level.key] = level.name end

---------------------------------------------------------------------------
-- Questions
---------------------------------------------------------------------------

local function Question(name, text, yes, no, accept)
    StaticPopupDialogs[name] = {
        text = text,
        button1 = yes,
        button2 = no,
        timeout = 0,
        whileDead = true,
        hideOnEscape = true,
        OnAccept = accept,
    }
end

-- (owner, 2026-12-22) Light has no defaults to go back to: its button empties the lists
Question("BAGBUDDY_CLEAR_LISTS", "Empty every list of this character? The lists you have in " .. NAME.full .. " stay.", OKAY or "Okay", CANCEL or "Cancel", function()
    ns.ResetLists()
    ns.Print("the lists are empty.")
end)

Question("BAGBUDDY_RESET_LISTS",
    "Delete every list of this character and start from the default lists? The lists you have in " .. NAME.enchanted .. " stay.",
    OKAY or "Okay", CANCEL or "Cancel", function()
        ns.ResetLists()
        ns.Print("the lists are the defaults again.")
    end)

-- next to another bag addon: Bag Buddy takes over at the level picked (that addon is turned off, the game reloads)
Question("BAGBUDDY_TAKE_OVER", "Turn %s off and let Bag Buddy run your bags? The game reloads.", YES or "Yes", NO or "No",
    function(_, level) ns.SetLevel(level) end)

---------------------------------------------------------------------------
-- The controls: each makes what stands on the right of a row and gives the row its Update (read again from the game)
---------------------------------------------------------------------------

local function Changed()
    ns.Fire("settings")
    ns.Fire("rulesChanged")
end

-- on or off, db[row.key]
local function Check(row)
    local box = ns.UI.Checkbox(row)
    box:SetScript("OnClick", function(self)
        ns.db[row.key] = self:GetChecked() and true or false
        if row.key == "farewell" and ns.StartFarewell then ns.StartFarewell(ns.db.farewell) end
        Changed()
    end)
    function row:Update() box:SetChecked(ns.db[self.key]) end
    return box
end

local function Push(text, press)
    return function(row)
        local button = ns.UI.Button(row, text, 140, 22)
        button:SetScript("OnClick", press)
        return button
    end
end

-- one of a few: choices = { { key, text }, ... }
local function Pick(choices, get, set)
    return function(row)
        local dd = ns.UI.Dropdown(row, 190, function(_, root)
            for _, choice in ipairs(choices) do
                root:CreateRadio(choice[2], function() return get() == choice[1] end, function()
                    set(choice[1])
                    ns.Fire("settings")
                end)
            end
        end, function()
            for _, choice in ipairs(choices) do
                if choice[1] == get() then return choice[2] end
            end
        end)
        function row:Update() if dd and dd.GenerateMenu then dd:GenerateMenu() end end
        return dd
    end
end

-- the roles you play, ticks: what your class can play until you change it (Gear.lua)
local function Roles(row)
    local function Played()
        local _, class = UnitClass("player")
        return (ns.PlayedRoles(ns.CharKey(), class))
    end
    local dd = ns.UI.Dropdown(row, 190, function(_, root)
        for _, r in ipairs(ns.GEAR_ROLES) do
            root:CreateCheckbox(r.label, function() return Played()[r.key] == true end, function()
                ns.TogglePlayedRole(r.key)
                ns.Fire("settings")
            end)
        end
    end, function()
        local played, names = Played(), {}
        for _, r in ipairs(ns.GEAR_ROLES) do if played[r.key] then table.insert(names, r.short) end end
        return table.concat(names, ", ")
    end)
    function row:Update() if dd and dd.GenerateMenu then dd:GenerateMenu() end end
    return dd
end

-- what you moved, each put back by itself (the points are where it stands now, nil = its own place)
local MOVED = {
    { "bagPoint", "Bag Buddy window", function() ns.ResetBagPosition() end },
    { "bankPoint", "Bank Buddy window", function() ns.ResetBankPosition() end },
    { "widgetPoint", "To-do list", function() ns.ResetWidgetPosition() end },
}

local function AnyMoved()
    for _, m in ipairs(MOVED) do
        if ns.db[m[1]] ~= nil then return true end
    end
    return false
end

local function PutBack(row)
    local dd = ns.UI.Dropdown(row, 190, function(_, root)
        for _, m in ipairs(MOVED) do
            local button = root:CreateButton(m[2], function()
                m[3]()
                row:Update()
            end)
            button:SetEnabled(ns.db[m[1]] ~= nil)
        end
    end, function() return AnyMoved() and "Put back..." or "Nothing moved" end)
    function row:Update()
        if not dd then return end
        if dd.GenerateMenu then dd:GenerateMenu() end
        dd:SetEnabled(AnyMoved())
    end
    return dd
end

---------------------------------------------------------------------------
-- The settings
---------------------------------------------------------------------------

local OURS = "Interface\\AddOns\\BagBuddy\\"

-- from: the first level that has it (none: all three); only: that level alone; when(): shown only then; about: the grey
-- line, 60 letters at most; icon: the mark or button it turns on (game files, the first the client has; or a function);
-- control: a checkbox unless it says otherwise
local SETTINGS = {
    bagStart = { from = "enchanted", label = "Your bags start", about = "Where the first slot is",
        icon = { "Interface\\Icons\\INV_Misc_Bag_10", "Interface\\Icons\\INV_Misc_Bag_08" },
        control = Pick({ { "topleft", "Bag Buddy: top left" }, { "game", "Blizzard: bottom right" } },
            function() return ns.db.bagStart or "topleft" end,
            function(value) ns.db.bagStart = value end) },
    freeSlots = { from = "enchanted", label = "Free slots", about = "How many are left, on the bag and bank icons",
        icon = { OURS .. "backpack.tga" },
        control = Pick({ { "game", "Blizzard: (27)" }, { "buddy", "Bag Buddy: 27" }, { "hidden", "Not shown" } },
            function() return ns.db.showBagFree == false and "hidden" or ns.db.freeStyle or "game" end,
            function(value)
                ns.db.showBagFree = value ~= "hidden"
                if value ~= "hidden" then ns.db.freeStyle = value end
            end) },
    showBagSlots = { from = "enchanted", label = "Bag slots", about = "Under your bags: to swap a bag, and for the keyring",
        icon = { "Interface\\Icons\\INV_Misc_Bag_10_Blue", "Interface\\Icons\\INV_Misc_Bag_08" } },
    showCoin = { from = "enchanted", label = "Marks on items", about = "Where each item goes, in its corner",
        icon = function(t)
            if not ns.SetAtlas(t, "bags-junkcoin") then t:SetTexture("Interface\\MoneyFrame\\UI-GoldIcon") end
        end },
    showHighlight = { from = "enchanted", label = "Highlight on hover", about = "A list or a pack under the mouse lights its items",
        icon = { "Interface\\Icons\\INV_Misc_Spyglass_03", "Interface\\Icons\\INV_Misc_Spyglass_02" } },
    showTooltip = { from = "enchanted", label = "Advice in tooltips", about = "What to do with each item, and why",
        icon = { "Interface\\GossipFrame\\GossipGossipIcon", "Interface\\Icons\\INV_Misc_Note_02" } },
    showGear = { from = "enchanted", label = "Gear in tooltips", about = "What gear is good for, better or worse than yours",
        icon = { "Interface\\Icons\\INV_Chest_Chain_05", "Interface\\Icons\\INV_Chest_Chain" } },
    gearRoles = { from = "enchanted", label = "Your roles", about = "Gear is weighed for these, on this character",
        icon = { "Interface\\Icons\\INV_Helmet_01", "Interface\\Icons\\INV_Chest_Chain" }, control = Roles },
    bestIsMine = { from = "full", label = "Best supply is mine", about = "The best food or potion you own counts as your level",
        icon = { "Interface\\Icons\\INV_Misc_Food_15", "Interface\\Icons\\INV_Misc_Bag_08" } },
    clearLists = { from = "enchanted", only = true, label = "Your lists", about = "Empty them all and start again",
        icon = { "Interface\\Icons\\INV_Misc_Note_02", "Interface\\Icons\\INV_Misc_Note_01" },
        control = Push("Clear lists", function() StaticPopup_Show("BAGBUDDY_CLEAR_LISTS") end) },
    resetLists = { from = "full", label = "Your lists", about = "Delete them all and start from the defaults",
        icon = { "Interface\\Icons\\INV_Misc_Note_02", "Interface\\Icons\\INV_Misc_Note_01" },
        control = Push("Reset to defaults", function() StaticPopup_Show("BAGBUDDY_RESET_LISTS") end) },
    -- (owner, 2026-12-27) also here: with it on, everything is sold and the vendor's window is gone before you reach its settings
    -- (Light always does it)
    autoSell = { from = "full", label = "Auto-sell", about = "At a vendor: sells the kinds you approved before, at once",
        icon = { "Interface\\MoneyFrame\\UI-GoldIcon" } },
    auctionOn = { from = "enchanted", label = "Auction", about = "Scans, prices, what to auction. Off: use another addon",
        icon = { "Interface\\Minimap\\Tracking\\Auctioneer" } },
    showAHPrice = { from = "enchanted", label = "Prices in tooltips", about = "A vendor and an auction line on every item",
        when = function() return ns.db.auctionOn ~= false end,
        icon = { "Interface\\MoneyFrame\\UI-GoldIcon" } },
    showMinimapButton = { label = "Minimap button", about = "Opens Clean Up; a right-click opens these settings",
        icon = { OURS .. "icon.tga" } },
    moved = { from = "enchanted", label = "Moved windows", about = "Drag a window's title; click the to-do list, then drag it",
        icon = { OURS .. "bankbuddy.tga" }, control = PutBack },
    farewell = { from = "enchanted", label = "Farewell", about = "The to-do list helps you put the game's settings back",
        when = function() return ns.db.farewell or (ns.GameChanges and next(ns.GameChanges()) ~= nil) end,
        icon = { "Interface\\Icons\\INV_Letter_15" } },
    devAlwaysCompanions = { from = "enchanted", label = "Always open side windows",
        about = "For testing: also with nothing in them", icon = { "Interface\\Icons\\INV_Letter_15" } },
    devOpenTogether = { from = "enchanted", label = "Open both windows together",
        about = "For testing: Bag Buddy beside Bank Buddy", icon = { OURS .. "bankbuddy.tga" } },
    debugExport = { label = "Debug export", about = "Your data and calculations, to check",
        icon = { "Interface\\Icons\\INV_Misc_Note_06", "Interface\\Icons\\INV_Misc_Note_01" },
        control = Push("Export", function() ns.DebugExport() end) },
    debugLast = { label = "Last export", about = function() return ns.DebugLastText and ns.DebugLastText() or "" end,
        when = function() return ns.DebugLast and ns.DebugLast() ~= nil end,
        icon = { "Interface\\Icons\\INV_Misc_Note_01" },
        control = Push("Show", function() ns.ShowDebugExport() end) },
    debugCalc = { label = "List calculations", about = "What Bag Buddy works out, and why",
        icon = { "Interface\\Icons\\INV_Misc_Book_09", "Interface\\Icons\\INV_Misc_Note_01" },
        control = Push("Open", function() ns.OpenCalculations() end) },
}

-- (owner, 2026-12-28) how each window beside the game's opens: as you left it, or always one of its two views
local START = { { "last", "As you left it" }, { "all", "Always List" }, { "one", "Always Detail" } }
for key, w in pairs({ startAuction = { "auction", "Auction window", "Interface\\Icons\\INV_Misc_Coin_01" },
    startVendor = { "vendor", "Vendor window", "Interface\\Icons\\INV_Misc_Coin_03" },
    startTrade = { "trade", "Trade window", "Interface\\Icons\\INV_Misc_Bag_08" },
    startMail = { "mail", "Mail window", "Interface\\Icons\\INV_Letter_15" } }) do
    local view = w[1]
    SETTINGS[key] = { from = "enchanted", label = w[2], about = "Opens with the list, or with one item", icon = { w[3] },
        control = Pick(START, function() return ns.db.pageStart and ns.db.pageStart[view] or "last" end, function(value)
            ns.db.pageStart = ns.db.pageStart or {}
            ns.db.pageStart[view] = value ~= "last" and value or nil
        end) }
end

local SECTIONS = {
    { title = "Your bags", keys = { "bagStart", "freeSlots", "showBagSlots" } },
    { title = "Your items", keys = { "showCoin", "showTooltip", "showHighlight" } },
    { title = "Your gear", keys = { "showGear", "gearRoles" } },
    { title = "Lists", keys = { "bestIsMine", "clearLists", "resetLists" } },
    { title = "Vendor", keys = { "autoSell" } },
    { title = "Auction house", keys = { "auctionOn", "showAHPrice" } },
    { title = "Side windows", keys = { "startAuction", "startVendor", "startTrade", "startMail" } },
    { title = "On your screen", keys = { "showMinimapButton", "moved", "farewell" } },
    -- (owner, 0.1.385) closed at first; opened or closed it stays so (saved)
    { title = "Developer Options", keys = { "devOpenTogether", "devAlwaysCompanions", "debugExport", "debugLast", "debugCalc" },
        collapse = "devOptionsOpen" },
}

local function SetIcon(tex, spec)
    if type(spec) == "function" then return spec(tex) end
    for i, file in ipairs(spec) do
        -- a game file the client may lack (our own files are not in its list)
        if i == #spec or not GetFileIDFromPath or file:find("AddOns", 1, true) or GetFileIDFromPath(file) then
            return tex:SetTexture(file)
        end
    end
end

-- is the setting there at `level` (the one picked, maybe before a reload)
local function Shown(key, level)
    local c = SETTINGS[key]
    if c.from then
        local _, first = ns.LevelInfo(c.from)
        local _, now = ns.LevelInfo(level)
        if now < first or (c.only and now ~= first) then return false end
    end
    return not c.when or c.when() and true or false
end

---------------------------------------------------------------------------
-- How much Bag Buddy does: three cards side by side in the frame of the game's dialogs, each with what it adds to the one
-- before it; the one that is on has the quest log's gold glow, a tick and a gold name. In the settings and in the
-- first-run window
---------------------------------------------------------------------------

local CARDS_H, NOTE_H = 236, 26

-- a frame `CARDS_H` high (NOTE_H more with a note under the cards); pick(level) on a click, frame:Paint(level, note)
local function LevelCards(parent, pick)
    local holder = CreateFrame("Frame", nil, parent)
    holder.height = CARDS_H
    holder:SetHeight(holder.height)
    local box = CreateFrame("Frame", nil, holder)
    box:SetPoint("TOPLEFT", 2, 0)
    box:SetPoint("TOPRIGHT", -2, 0)
    box:SetHeight(CARDS_H)
    local bg = box:CreateTexture(nil, "BACKGROUND")
    bg:SetPoint("TOPLEFT", 4, -4)
    bg:SetPoint("BOTTOMRIGHT", -4, 4)
    bg:SetTexture("Interface\\DialogFrame\\UI-DialogBox-Background-Dark")
    if NineSliceUtil and NineSliceUtil.ApplyLayoutByName then
        pcall(NineSliceUtil.ApplyLayoutByName, box, "Dialog")
    end

    local cards, lines = {}, {}
    for i, level in ipairs(ns.LEVELS) do
        local b = CreateFrame("Button", nil, box)
        b.key = level.key
        b.glow = b:CreateTexture(nil, "BACKGROUND", nil, 2)
        b.glow:SetAllPoints()
        b.glow:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
        b.glow:SetBlendMode("ADD")
        b.glow:SetVertexColor(1, 0.75, 0.25)
        local hover = b:CreateTexture(nil, "HIGHLIGHT")
        hover:SetAllPoints()
        hover:SetColorTexture(1, 1, 1, 0.06)
        b.icon = b:CreateTexture(nil, "ARTWORK")
        b.icon:SetSize(36, 36)
        b.icon:SetPoint("TOP", 0, -8)
        b.icon:SetTexture(level.icon)
        b.name = b:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        b.name:SetPoint("TOP", b.icon, "BOTTOM", 0, -4)
        b.name:SetText(level.name)
        b.tick = b:CreateTexture(nil, "OVERLAY")
        b.tick:SetSize(16, 16)
        b.tick:SetPoint("LEFT", b.name, "RIGHT", 4, 0)
        b.tick:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready")
        b.short = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        b.short:SetPoint("TOP", b.name, "BOTTOM", 0, -4)
        b.short:SetText(level.short)
        b.plus = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        b.plus:SetPoint("TOP", b.short, "BOTTOM", 0, -10)
        b.plus:SetJustifyH("LEFT")
        b.plus:SetText(i > 1 and ("Everything in " .. ns.LEVELS[i - 1].name .. ", plus") or "It has")
        b.does = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        b.does:SetPoint("TOPLEFT", b.plus, "BOTTOMLEFT", 0, -7)
        b.does:SetJustifyH("LEFT")
        b.does:SetWordWrap(true)
        b.does:SetSpacing(5)
        b.does:SetText(table.concat(level.does, "\n"))
        b:SetScript("OnClick", function(self) pick(self.key) end)
        cards[i] = b
        if i > 1 then
            lines[i] = box:CreateTexture(nil, "ARTWORK")
            lines[i]:SetWidth(1)
            lines[i]:SetColorTexture(1, 0.82, 0, 0.35)
        end
    end
    holder.cards = cards
    -- a third of the box each, whatever its width
    local function Place()
        local each = ((tonumber((box:GetWidth())) or 0) - 12) / #cards
        if each <= 0 then return end
        for i, b in ipairs(cards) do
            local x = 6 + (i - 1) * each
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", box, "TOPLEFT", x, -6)
            b:SetSize(each, CARDS_H - 12)
            for _, text in ipairs({ b.short, b.plus, b.does }) do text:SetWidth(each - 24) end
            if lines[i] then
                lines[i]:ClearAllPoints()
                lines[i]:SetPoint("TOP", box, "TOPLEFT", x, -10)
                lines[i]:SetPoint("BOTTOM", box, "BOTTOMLEFT", x, 10)
            end
        end
    end
    box:SetScript("OnSizeChanged", Place)
    Place()

    holder.note = ns.UI.Text(holder, "GameFontHighlightSmall")
    holder.note:SetPoint("TOPLEFT", box, "BOTTOMLEFT", 6, -8)
    holder.note:SetPoint("RIGHT", box, "RIGHT", -6, 0)

    function holder:Paint(level, note)
        for _, b in ipairs(cards) do
            local on = b.key == level
            b.glow:SetShown(on)
            b.tick:SetShown(on)
            b.name:SetFontObject(on and "GameFontNormalLarge" or "GameFontHighlightLarge")
            b.icon:SetAlpha(on and 1 or 0.6)
            local shade = on and 1 or 0.75
            b.does:SetTextColor(shade, shade, shade)
        end
        self.note:SetText(note or "")
        self.height = CARDS_H + (note and NOTE_H or 0)
        self:SetHeight(self.height)
    end
    return holder
end

---------------------------------------------------------------------------
-- The settings page: a canvas of the game's options (Options > AddOns > Bag Buddy)
---------------------------------------------------------------------------

local CANVAS_WIDTH = 640   -- what the options' right side measures at first; the list follows its size
local HEADER_H = 50        -- the title and the divider under it, as over the game's own settings lists

-- a section's header that opens and closes it: a + / - at its right end (owner, 0.1.387; the quest log's, else the game's
-- old plus and minus buttons)
local function Collapsible(h, press)
    h.toggle = CreateFrame("Button", nil, h)
    h.toggle:SetAllPoints()
    local light = h.toggle:CreateTexture(nil, "HIGHLIGHT")
    light:SetAllPoints()
    light:SetColorTexture(1, 1, 1, 0.06)
    h.toggle:SetScript("OnClick", press)
    h.expand = h.toggle:CreateTexture(nil, "ARTWORK")
    h.expand:SetSize(14, 14)
    h.expand:SetPoint("BOTTOMRIGHT", -6, 8)
    function h:Paint(open)
        if not ns.SetAtlas(self.expand, open and "QuestLog-icon-shrink" or "QuestLog-icon-expand") then
            self.expand:SetTexture(open and "Interface\\Buttons\\UI-MinusButton-Up" or "Interface\\Buttons\\UI-PlusButton-Up")
        end
    end
end

-- builds the page into f, the frame the options show; returns the function that brings it up to date
local function Build(f)
    local logo = f:CreateTexture(nil, "ARTWORK")
    logo:SetSize(26, 26)
    logo:SetPoint("TOPLEFT", 7, -14)
    logo:SetTexture(OURS .. "icon.tga")
    local title = ns.UI.Text(f, "GameFontHighlightHuge")
    title:SetPoint("LEFT", logo, "RIGHT", 8, 0)
    title:SetText("Bag Buddy")
    local line = ns.UI.Divider(f)
    line:SetPoint("TOPLEFT", 7, -HEADER_H)
    line:SetPoint("TOPRIGHT", -22, -HEADER_H)
    -- where the game's lists have their Defaults button: what waits for a reload (only a level to or from Make Room does)
    f.reload = ns.UI.Button(f, "Reload to apply", 140, 22)
    f.reload:SetPoint("TOPRIGHT", -22, -16)
    f.reload:SetScript("OnClick", function() ns.SetLevel(ns.db.nextLevel) end)
    f.status = ns.UI.Text(f, "GameFontNormalSmall")
    f.status:SetPoint("RIGHT", f.reload, "LEFT", -10, 0)

    f.scroll = ns.UI.Scroll(f, CANVAS_WIDTH - 30)
    f.scroll:SetPoint("TOPLEFT", 0, -(HEADER_H + 4))
    f.scroll:SetPoint("BOTTOMRIGHT", -22, 4)
    f.content = f.scroll.content
    -- the rows are as wide as the list, whatever size the options give the page
    f.scroll:HookScript("OnSizeChanged", function(_, width) f.content:SetWidth(width) end)

    local Refresh
    local question = ns.UI.Heading(f.content)
    question.label:SetText("How much should Bag Buddy do?")
    f.cards = LevelCards(f.content, function(level)
        local other = ns.OtherBagAddon()
        if other and level ~= "sidekick" then
            StaticPopup_Show("BAGBUDDY_TAKE_OVER", other, nil, level)
        elseif not other then
            ns.PickLevel(level)
            Refresh()
        end
    end)
    f.settings = ns.UI.Heading(f.content)

    local sections = {}
    for _, section in ipairs(SECTIONS) do
        local header = ns.UI.SectionHeader(f.content)
        header:Set(section.title)
        if section.collapse then
            Collapsible(header, function()
                ns.db[section.collapse] = not ns.db[section.collapse]
                Refresh()
            end)
        end
        local rows = {}
        for i, key in ipairs(section.keys) do
            local c = SETTINGS[key]
            local row = ns.UI.SettingRow(f.content, c.label, function(tex) SetIcon(tex, c.icon) end)
            row.key = key
            local control = (c.control or Check)(row)
            if control then row:Control(control) end
            rows[i] = row
        end
        table.insert(sections, { header = header, rows = rows, collapse = section.collapse })
    end

    -- everything as it is now, for the level picked (before a reload too); a closed section is its header alone
    function Refresh()
        local picked = ns.db.nextLevel or ns.Level()
        local info, other = ns.LevelInfo(picked), ns.OtherBagAddon()
        f.cards:Paint(picked, other and (other .. " runs your bags. " .. NAME.enchanted .. " and " .. NAME.full .. " turn it off, after asking you."))
        f.settings.label:SetText("Settings for " .. info.name)
        f.reload:SetShown(ns.db.nextLevel ~= nil)
        f.status:SetText(ns.db.nextLevel and (info.name .. " starts after a reload.") or "")
        local list = { question, f.cards, f.settings }
        for _, section in ipairs(sections) do
            local open = not section.collapse or ns.db[section.collapse] == true
            if section.collapse then section.header:Paint(open) end
            section.header:Hide()
            local any = false
            for _, row in ipairs(section.rows) do
                row:Hide()
                if Shown(row.key, picked) then
                    if not any then table.insert(list, section.header) end
                    any = true
                    if open then
                        local about = SETTINGS[row.key].about
                        row:About(type(about) == "function" and about() or about)
                        if row.Update then row:Update() end
                        table.insert(list, row)
                    end
                end
            end
        end
        ns.UI.Stack(f.content, list)
    end

    for _, event in ipairs({ "rulesChanged", "debugExport" }) do
        ns.On(event, function()
            if f:IsShown() then Refresh() end
        end)
    end
    return Refresh
end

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

-- the game's options, on Bag Buddy's page (/bab options, the bag window's gear, the minimap button). Not in combat:
-- the game's documentation marks the call as restricted, and a refused one shows an error or nothing at all
function ns.OpenSettings()
    if InCombatLockdown() then ns.Print("you can't open the settings in combat.") return end
    local made = Category()
    if not made then
        ns.Print("the game's options are not available, so the settings cannot be shown.")
        return
    end
    local ok = pcall(Settings.OpenToCategory, made:GetID())
    if not ok then ns.Print("could not open the game's options.") end
end

---------------------------------------------------------------------------
-- The one question in a window of its own: the first time (not next to another bag addon)
---------------------------------------------------------------------------

local welcome

local function CreateWelcome()
    local f = ns.UI.Window("BagBuddyWelcomeWindow", "Bag Buddy", 640, 360)
    f:SetPoint("CENTER", 0, 80)
    f:SetFrameStrata("DIALOG")
    ns.UI.Page(f, { scroll = false })

    local title = ns.UI.Text(f.toolbar, "GameFontNormalLarge")
    title:SetPoint("LEFT", 6, 0)
    title:SetText("How much should Bag Buddy do?")

    local picked = ns.Level()
    local cards
    cards = LevelCards(f.body, function(level)
        picked = level
        cards:Paint(picked)
    end)
    cards:SetPoint("TOPLEFT", 8, -10)
    cards:SetPoint("TOPRIGHT", -8, -10)
    cards:Paint(picked)
    f.cards = cards

    f.start = ns.UI.Button(f.footer, "Start", 120, 22)
    f.start:SetPoint("RIGHT", 0, 0)
    f.start:SetScript("OnClick", function()
        if not ns.ChooseLevel(picked) then f:Hide() end
    end)
    f.status:SetText("You can change it in the settings any time.")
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
