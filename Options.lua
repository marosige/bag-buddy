--[[
Bag Buddy - settings page (Settings > AddOns > Bag Buddy, or /bab options).
Blizzard's own vertical settings list, so it looks like every other game setting. Only what a player
would change once; everything item by item is in the Bag Buddy window.
]]

local ADDON, ns = ...

local category

local function Changed(event)
    return function() ns.Fire(event) end
end

local function Checkbox(cat, key, label, event)
    local setting = Settings.RegisterAddOnSetting(cat, "BagBuddy_" .. key, key, ns.db,
        Settings.VarType.Boolean, label, ns.DEFAULTS[key] and true or false)
    Settings.CreateCheckbox(cat, setting)
    if setting.SetValueChangedCallback then setting:SetValueChangedCallback(Changed(event or "settings")) end
end

local function Dropdown(cat, key, tbl, label, default, choices, tooltip)
    local setting = Settings.RegisterAddOnSetting(cat, "BagBuddy_" .. key, key, tbl, Settings.VarType.String, label, default)
    Settings.CreateDropdown(cat, setting, function()
        local box = Settings.CreateControlTextContainer()
        for _, c in ipairs(choices) do box:Add(c[1], c[2]) end
        return box:GetData()
    end, tooltip)
    if setting.SetValueChangedCallback then setting:SetValueChangedCallback(Changed("rulesChanged")) end
end

local function Slider(cat, name, key, tbl, label, default, tooltip)
    local setting = Settings.RegisterAddOnSetting(cat, "BagBuddy_" .. name, key, tbl, Settings.VarType.Number, label, default)
    local options = Settings.CreateSliderOptions(0, 50, 5)
    if options.SetLabelFormatter and MinimalSliderWithSteppersMixin then
        options:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right, function(value) return value .. "%" end)
    end
    Settings.CreateSlider(cat, setting, options, tooltip)
end

local function Build()
    assert(Settings.RegisterVerticalLayoutCategory and Settings.RegisterAddOnSetting and Settings.CreateCheckbox
        and CreateSettingsListSectionHeaderInitializer and Settings.VarType, "settings API missing")
    local cat, layout = Settings.RegisterVerticalLayoutCategory("Bag Buddy")

    if CreateSettingsButtonInitializer then
        layout:AddInitializer(CreateSettingsButtonInitializer("Where every item belongs, and your own choices",
            "Open Bag Buddy", function()
                if SettingsPanel then HideUIPanel(SettingsPanel) end
                ns.OpenWindow("items")
            end, nil, true))
    end

    layout:AddInitializer(CreateSettingsListSectionHeaderInitializer("Bags"))
    Checkbox(cat, "showCoin", "Mark items to sell or throw away")
    Checkbox(cat, "showTooltip", "Say in item tooltips what to do with them")
    Checkbox(cat, "showLocks", "Show a lock on locked slots")

    if Settings.CreateDropdown and Settings.CreateSliderOptions then
        layout:AddInitializer(CreateSettingsListSectionHeaderInitializer("Loadout"))
        local choices = {}
        for _, l in ipairs(ns.LOADOUTS) do table.insert(choices, { l.key, l.label }) end
        Dropdown(cat, "loadoutMode", ns.db, "Loadout", ns.DEFAULTS.loadoutMode, choices,
            "What you carry: more potions, food and elixirs for dungeons and raids.")
        for _, l in ipairs(ns.LOADOUTS) do
            Slider(cat, "free_" .. l.key, "free", ns.db.loadout[l.key], "Free bag space: " .. l.label, ns.FreePercent(l.key),
                "How much of your bags Pack Bags leaves empty.")
        end
        local _, class = UnitClass("player")
        if ns.HYBRID[class] then
            Dropdown(cat, "gearRole", ns.db, "Gear for", ns.DEFAULTS.gearRole,
                { { "both", "Melee and caster" }, { "melee", "Melee" }, { "caster", "Caster" } },
                "Which stats on gear are yours.")
        end
    end

    layout:AddInitializer(CreateSettingsListSectionHeaderInitializer("Minimap"))
    Checkbox(cat, "showMinimapButton", "Show the minimap button")

    ns.BuildSortOrderPage(cat)
    Settings.RegisterAddOnCategory(cat)
    return cat
end

function ns.OpenSettings()
    if category and Settings.OpenToCategory then
        Settings.OpenToCategory(category:GetID())
    else
        ns.Print("the settings page is not available in this client.")
    end
end

ns.On("loaded", function()
    local ok, result = pcall(Build)
    if ok then
        category = result
    else
        ns.Print("could not build the settings page: " .. tostring(result))
    end
end)
