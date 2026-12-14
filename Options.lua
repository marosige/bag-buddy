--[[
Bag Buddy - settings page (Settings > AddOns > Bag Buddy, or /bab).
Blizzard's own vertical settings list, so it looks like every other game setting.
]]

local ADDON, ns = ...

local category

-- section title, then { label, settings key } (all booleans in BagBuddyDB)
local SECTIONS = {
    { "Bags", {
        { "Open the reagent bag together with the combined backpack", "openReagentBag" },
    } },
    { "Locked slots", {
        { "Show a lock mark on locked slots", "showLocks" },
    } },
    { "Minimap", {
        { "Show the minimap button", "showMinimapButton" },
    } },
}

local function Build()
    assert(Settings.RegisterVerticalLayoutCategory and Settings.RegisterAddOnSetting and Settings.CreateCheckbox
        and CreateSettingsListSectionHeaderInitializer and Settings.VarType, "settings API missing")
    local cat, layout = Settings.RegisterVerticalLayoutCategory("Bag Buddy")
    for _, section in ipairs(SECTIONS) do
        layout:AddInitializer(CreateSettingsListSectionHeaderInitializer(section[1]))
        for _, item in ipairs(section[2]) do
            local label, key = item[1], item[2]
            local setting = Settings.RegisterAddOnSetting(cat, "BagBuddy_" .. key, key, ns.db,
                Settings.VarType.Boolean, label, ns.DEFAULTS[key] and true or false)
            Settings.CreateCheckbox(cat, setting)
            if setting.SetValueChangedCallback then
                setting:SetValueChangedCallback(function() ns.Fire("settings") end)
            end
        end
    end
    layout:AddInitializer(CreateSettingsListSectionHeaderInitializer("Bank: what Deposit stores"))
    for _, c in ipairs(ns.DEPOSIT_CATS) do
        local setting = Settings.RegisterAddOnSetting(cat, "BagBuddy_" .. c.key, c.key, ns.db,
            Settings.VarType.Boolean, c.label, c.on)
        Settings.CreateCheckbox(cat, setting)
    end
    -- a button that opens the review of unneeded items (the game's own button row, if this client has it)
    if CreateSettingsButtonInitializer then
        layout:AddInitializer(CreateSettingsListSectionHeaderInitializer("Free bag space"))
        layout:AddInitializer(CreateSettingsButtonInitializer("What to drop first when the bags are full",
            "Make room...", function()
                if SettingsPanel and SettingsPanel.Hide then HideUIPanel(SettingsPanel) end
                ns.OpenRoom()
            end, nil, true))
        layout:AddInitializer(CreateSettingsButtonInitializer("Quest items you no longer need",
            "Review...", function()
                if SettingsPanel and SettingsPanel.Hide then HideUIPanel(SettingsPanel) end
                ns.OpenCleanup()
            end, nil, true))
    end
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
