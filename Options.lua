--[[
Bag Buddy - settings page (Settings > AddOns > Bag Buddy, or /bab options).
Blizzard's own vertical settings list, so it looks like every other game setting. Only how Bag Buddy
shows itself; where items go and how Pack Bags packs (loadout, free space, the auction house, gear)
are all in the Bag Buddy window's Items tab, next to the items.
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

local function Build()
    assert(Settings.RegisterVerticalLayoutCategory and Settings.RegisterAddOnSetting and Settings.CreateCheckbox
        and CreateSettingsListSectionHeaderInitializer and Settings.VarType, "settings API missing")
    local cat, layout = Settings.RegisterVerticalLayoutCategory("Bag Buddy")

    if CreateSettingsButtonInitializer then
        layout:AddInitializer(CreateSettingsButtonInitializer("Where every item belongs and how Pack Bags packs",
            "Open Bag Buddy", function()
                if SettingsPanel then HideUIPanel(SettingsPanel) end
                ns.OpenWindow("items")
            end, nil, true))
    end

    layout:AddInitializer(CreateSettingsListSectionHeaderInitializer("Bags"))
    Checkbox(cat, "showCoin", "Mark craft materials and items to sell or throw away")
    Checkbox(cat, "showTooltip", "Say in item tooltips what to do with them")
    Checkbox(cat, "showLocks", "Show a lock on locked slots")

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
