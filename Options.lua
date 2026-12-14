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
-- when a setting is shown: managed = only when Bag Buddy runs the bags, plain = only when it does
-- not, gameBags = only on the game's own bags (no other bag addon)
local SETTINGS = {
    managed = { label = "Let Bag Buddy run your bags" },
    showCoin = { gameBags = true, label = "Mark items in the bags by where they go" },
    showTooltip = { label = "Say in item tooltips what to do with them" },
    lockSlots = { plain = true, gameBags = true, reload = true, label = "Lock bag slots: the cleanup button skips them" },
    showLocks = { managed = true, label = "Show a lock on locked slots" },
    autoSell = { managed = true, label = "Sell what has a coin when a vendor opens" },
    confirmSell = { managed = true, label = "Show the list before the Sell button sells" },
    showAHPrice = { label = "Show the AH price in item tooltips" },
    ahShare = { label = "Sell at the auction house if it pays more by" },
    gearRole = { hybrid = true, label = "Which gear is yours" },
    showMinimapButton = { label = "Show the minimap button" },
}
-- a note: a grey line under the section's rows (level: the one picked, not yet applied)
local SECTIONS = {
    { title = "Your bags", keys = { "managed", "showCoin", "showTooltip", "lockSlots", "showLocks" },
      note = function(level)
          local other = ns.OtherBagAddon()
          if level == "full" then
              return other and ("Turns " .. other .. " off when applied.")
                  or "Pack Bags, sorting by your rules, bank and vendor buttons, the Rules tab."
          end
          return other and ("Your bags stay with " .. other .. ": marks and slot locks need the game's own bags.")
              or "Your bags stay as they are. Quest item and make-room lists are always there."
      end },
    { title = "At the vendor", keys = { "autoSell", "confirmSell" } },
    { title = "Auction house", keys = { "showAHPrice", "ahShare" },
      note = function()
          return ns.Auctionator() and "Prices come from Auctionator: no second scan."
              or "Prices come from Scan Prices at the auction house."
      end },
    { title = "Your gear", keys = { "gearRole" } },
    { title = "Other", keys = { "showMinimapButton" } },
}

-- left of each setting's text: the mark or button it turns on (a game file, else the next one)
local function Coin(t)
    if not ns.SetAtlas(t, "bags-junkcoin") then t:SetTexture("Interface\\MoneyFrame\\UI-GoldIcon") end
end
local function Lock(t) if ns.SetLockLook then ns.SetLockLook(t) end end
local ICONS = {
    managed = { "Interface\\Icons\\INV_Misc_Bag_08" },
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
    if c.gameBags and ns.OtherBagAddon() and level ~= "full" then return false end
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
    -- the rows that apply to what is picked, before a reload too
    local function Layout(level)
        local list = {}
        for _, section in ipairs(sections) do
            section.header:Hide()
            section.note:Hide()
            local first = true
            for _, row in ipairs(section.rows) do
                row:Hide()
                if Shown(row.key, level) then
                    if first then table.insert(list, section.header) end
                    first = false
                    table.insert(list, row)
                end
            end
            if not first and section.words then
                section.note.text:SetText(section.words(level))
                table.insert(list, section.note)
            end
        end
        ns.UI.Stack(f.content, list)
    end
    local function Pending()
        local waiting = ns.db.nextLevel ~= nil or ns.db.lockSlots ~= startLock
        reload:SetShown(waiting)
        f.status:SetText(waiting and "Some changes apply after a reload." or "")
        if boxes.managed then boxes.managed:SetChecked((ns.db.nextLevel or ns.Level()) == "full") end
        Layout(ns.db.nextLevel or ns.Level())
    end

    f.toolbar.text = ns.UI.Text(f.toolbar, "GameFontHighlight")
    f.toolbar.text:SetPoint("LEFT", 6, 0)
    f.toolbar.text:SetText("Use as much of Bag Buddy as you like.")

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
                    if key == "showAHPrice" then
                        box:SetChecked(ns.ShowAHPrice())
                    else
                        box:SetChecked(ns.db[key])
                    end
                    box:SetScript("OnClick", function(self)
                        if key == "managed" then
                            ns.PickLevel(self:GetChecked() and "full" or "advice")
                            return Pending()
                        end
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
        local note = CreateFrame("Frame", nil, f.content)
        note.height = 34
        note:SetHeight(note.height)
        note.text = ns.UI.Text(note, "GameFontDisableSmall")
        note.text:SetPoint("LEFT", 34, 0)
        note.text:SetPoint("RIGHT", -8, 0)
        note.text:SetWordWrap(true)
        table.insert(sections, { header = h, rows = rows, note = note, words = section.note })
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
