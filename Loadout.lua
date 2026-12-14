--[[
Bag Buddy - what is "mine" and what is not, per loadout (questing / raid night), and the Loadouts
settings page. The idea and the rules: docs/loadouts.md.
The Bag Buddy sort order puts what is not mine at the bottom of the bags; the bank's Pack button
(Haul.lua) moves it out and fetches what the loadout is missing.
]]

local ADDON, ns = ...

ns.LOADOUTS = { { key = "quest", label = "Questing" }, { key = "raid", label = "Raid night" } }

-- stacks you carry of each (camp: items of each camp object; free: percent of the bags left empty)
ns.LOADOUT_FIELDS = {
    { key = "health", label = "Health potions (stacks)", quest = 1, raid = 4, max = 20 },
    { key = "mana", label = "Mana / rage / energy potions (stacks)", quest = 1, raid = 4, max = 20 },
    { key = "food", label = "Food (stacks)", quest = 1, raid = 2, max = 20 },
    { key = "drink", label = "Drink (stacks)", quest = 1, raid = 2, max = 20 },
    { key = "bandage", label = "Bandages (stacks)", quest = 1, raid = 2, max = 20 },
    { key = "buff", label = "Each elixir, flask, scroll, other potion (stacks)", quest = 0, raid = 2, max = 10 },
    { key = "camp", label = "Each camp object (pieces)", quest = 2, raid = 1, max = 10 },
    { key = "free", label = "Bag space to leave free (%)", quest = 25, raid = 10, max = 80, step = 5 },
}

local HEARTHSTONE = 6948
local TOOLS = { [2901] = true, [5956] = true, [6219] = true, [7005] = true }   -- pick, hammer, spanner, skinning knife
local CAMP_ALWAYS = { [211527] = true, [279974] = true, [279961] = true, [279981] = true,
    [4471] = true, [4470] = true, [11291] = true, [272941] = true }
local BUFF_SUB = { [2] = true, [3] = true, [4] = true, [6] = true }   -- elixir, flask, scroll, enhancement
local NO_MANA = { WARRIOR = true, ROGUE = true }
local ARMOR = {   -- armor subclass you wear (1 cloth, 2 leather, 3 mail, 4 plate): below level 40, from 40
    MAGE = { 1, 1 }, PRIEST = { 1, 1 }, WARLOCK = { 1, 1 }, ROGUE = { 2, 2 }, DRUID = { 2, 2 },
    HUNTER = { 2, 3 }, SHAMAN = { 2, 3 }, WARRIOR = { 3, 4 }, PALADIN = { 3, 4 },
}
local ILVL_SLACK = 5   -- gear this much below what you wear is still yours

function ns.InitLoadouts()
    ns.db.loadout = ns.db.loadout or {}
    for _, l in ipairs(ns.LOADOUTS) do
        ns.db.loadout[l.key] = ns.db.loadout[l.key] or {}
        for _, f in ipairs(ns.LOADOUT_FIELDS) do
            if ns.db.loadout[l.key][f.key] == nil then ns.db.loadout[l.key][f.key] = f[l.key] end
        end
    end
    ns.db.itemRule = ns.db.itemRule or {}   -- [itemID] = "mine" | "notmine"
    ns.db.profMats = ns.db.profMats or {}   -- [Name-Realm][profession] = { [itemID] = true }
end

ns.On("loaded", ns.InitLoadouts)

function ns.LoadoutMode()
    return ns.db.loadoutMode == "raid" and "raid" or "quest"
end

function ns.SetLoadoutMode(mode)
    ns.db.loadoutMode = mode == "raid" and "raid" or "quest"
    ns.Print("loadout: " .. (ns.LoadoutMode() == "raid" and "Raid night." or "Questing."))
end

local function CharKey()
    return (UnitName("player") or "?") .. "-" .. (GetRealmName() or "?")
end

-- reagents of your recipes, or nil while no profession window was opened yet
function ns.ProfessionMats()
    local mine = ns.db.profMats[CharKey()]
    if not mine or not next(mine) then return nil end
    local all = {}
    for _, set in pairs(mine) do
        for id in pairs(set) do all[id] = true end
    end
    return all
end

function ns.MineContext()
    local _, class = UnitClass("player")
    return {
        level = UnitLevel("player") or 60,
        class = class,
        role = ns.db.statRole,
        loadout = ns.db.loadout[ns.LoadoutMode()],
        rules = ns.db.itemRule,
        mats = ns.ProfessionMats(),
    }
end

---------------------------------------------------------------------------
-- The verdict (pure). it = { itemID, classID, subClassID, quality, name, kind (ns.StockKind),
-- camping, ilvl, reqLevel, count, maxStack, equipLoc, unusable, equippedIlvl, physical, caster, isQuest }
-- Returns "mine", "notmine", or a group that is mine only up to the loadout's number:
-- "health", "mana", "food", "drink", "bandage", "buff:<itemID>", "camp:<itemID>".
---------------------------------------------------------------------------
function ns.JudgeMine(it, ctx)
    local rule = ctx.rules[it.itemID]
    if rule then return rule end
    local id, class, sub = it.itemID, it.classID, it.subClassID
    if id == HEARTHSTONE or TOOLS[id] or it.isQuest then return "mine" end
    if it.quality == 0 then return "notmine" end
    if it.camping then
        if CAMP_ALWAYS[id] then return "mine" end
        return "camp:" .. id
    end
    if class == 0 then
        local kind = it.kind
        if kind == "potion" then return "buff:" .. id end
        if kind and (it.reqLevel or 0) > ctx.level then return "notmine" end
        if kind == "mana" then
            local name = it.name or ""
            if name:find("Rage") then return ctx.class == "WARRIOR" and "mana" or "notmine" end
            if name:find("Energy") then return (ctx.class == "ROGUE" or ctx.class == "DRUID") and "mana" or "notmine" end
            if NO_MANA[ctx.class] then return "notmine" end
            return "mana"
        end
        if kind == "drink" then return NO_MANA[ctx.class] and "notmine" or "drink" end
        if kind then return kind end
        if BUFF_SUB[sub] then return "buff:" .. id end
        return sub == 8 and "notmine" or "mine"   -- subclass 8: crates, writs
    end
    if class == 2 and sub == 20 then return "mine" end   -- fishing poles
    if class == 2 or class == 4 then
        if it.unusable then return "notmine" end
        local armor = ARMOR[ctx.class]
        if class == 4 and armor and sub >= 1 and sub <= 4 and it.equipLoc ~= "INVTYPE_CLOAK"
            and sub ~= armor[ctx.level >= 40 and 2 or 1] then
            return "notmine"
        end
        if ctx.role == "physical" and it.caster and not it.physical then return "notmine" end
        if ctx.role == "caster" and it.physical and not it.caster then return "notmine" end
        if it.equippedIlvl and it.ilvl and it.ilvl > 0 and it.ilvl < it.equippedIlvl - ILVL_SLACK then
            return "notmine"
        end
        return "mine"
    end
    if class == 7 or class == 3 then
        if not ctx.mats then return "mine" end
        return ctx.mats[id] and "mine" or "notmine"
    end
    if class == 9 then return it.unusable and "notmine" or "mine" end
    return "mine"
end

-- Sets e.notMine on every entry; cur[i] = false or a fact table (see above). Of the groups with a
-- number, the strongest come first (on a tie: the earlier one in cur) until the number is filled.
function ns.MarkMine(cur, n, ctx)
    local groups = {}
    for i = 1, n do
        local e = cur[i]
        if e then
            local verdict = ns.JudgeMine(e, ctx)
            e.notMine = verdict == "notmine"
            e.group = nil
            if verdict ~= "mine" and verdict ~= "notmine" then
                e.group = verdict
                groups[verdict] = groups[verdict] or {}
                table.insert(groups[verdict], { e = e, i = i })
            end
        end
    end
    for group, list in pairs(groups) do
        local field = group:match("^(%a+)")
        table.sort(list, function(a, b)
            if (a.e.ilvl or 0) ~= (b.e.ilvl or 0) then return (a.e.ilvl or 0) > (b.e.ilvl or 0) end
            return a.i < b.i
        end)
        local want = ctx.loadout[field] or 0
        if field ~= "camp" then want = want * math.max(list[1].e.maxStack or 1, 1) end
        local have = 0
        for _, row in ipairs(list) do
            row.e.notMine = have >= want
            have = have + (row.e.count or 1)
        end
    end
end

---------------------------------------------------------------------------
-- Facts from the game about one bag slot, added to a sort entry
---------------------------------------------------------------------------

function ns.AddFacts(e, bag, slot, link)
    if e.classID == 2 or e.classID == 4 then
        e.unusable = ns.UnusableText(bag, slot)
        e.equippedIlvl = ns.EquippedIlvl(e.equipLoc)
        local getStats = (C_Item and C_Item.GetItemStats) or GetItemStats
        local stats = getStats and link and getStats(link) or {}
        e.physical = (stats.ITEM_MOD_STRENGTH_SHORT or stats.ITEM_MOD_AGILITY_SHORT) and true or false
        e.caster = (stats.ITEM_MOD_INTELLECT_SHORT or stats.ITEM_MOD_SPIRIT_SHORT) and true or false
    elseif e.classID == 9 then
        e.unusable = ns.UnusableText(bag, slot)
    end
end

-- "ah" or "vendor" for something that can be sold, nil when it can't
function ns.SellKind(e)
    if e.quality == 0 then return (e.price or 0) > 0 and "vendor" or nil end
    if not e.bound and (e.quality >= 2 or e.classID == 0 or e.classID == 3 or e.classID == 7 or e.classID == 9) then
        return "ah"
    end
    return (e.price or 0) > 0 and "vendor" or nil
end

---------------------------------------------------------------------------
-- Learning what your recipes need, when a profession window is open
---------------------------------------------------------------------------

local function ScanProfession()
    local api = C_TradeSkillUI
    if not (api and api.GetAllRecipeIDs and api.GetRecipeInfo and api.GetRecipeSchematic) then return end
    if (api.IsTradeSkillLinked and api.IsTradeSkillLinked()) or (api.IsTradeSkillGuild and api.IsTradeSkillGuild()) then return end
    local info = api.GetBaseProfessionInfo and api.GetBaseProfessionInfo()
    local name = info and info.professionName
    if not name or name == "" then return end
    local trivial = Enum and Enum.TradeskillRelativeDifficulty and Enum.TradeskillRelativeDifficulty.Trivial
    local set, learned = {}, 0
    for _, id in ipairs(api.GetAllRecipeIDs() or {}) do
        local recipe = api.GetRecipeInfo(id)
        if recipe and recipe.learned then
            learned = learned + 1
            if recipe.relativeDifficulty ~= trivial then
                local schematic = api.GetRecipeSchematic(id, false)
                for _, s in ipairs(schematic and schematic.reagentSlotSchematics or {}) do
                    for _, r in ipairs(s.reagents or {}) do
                        if r.itemID then set[r.itemID] = true end
                    end
                end
            end
        end
    end
    if learned == 0 then return end
    local key = CharKey()
    ns.db.profMats[key] = ns.db.profMats[key] or {}
    ns.db.profMats[key][name] = set
end

local scanner = CreateFrame("Frame")
pcall(scanner.RegisterEvent, scanner, "TRADE_SKILL_SHOW")
pcall(scanner.RegisterEvent, scanner, "TRADE_SKILL_LIST_UPDATE")
local pending = false
scanner:SetScript("OnEvent", function()
    if pending then return end
    pending = true
    C_Timer.After(0.5, function()
        pending = false
        pcall(ScanProfession)
    end)
end)

---------------------------------------------------------------------------
-- Settings > AddOns > Bag Buddy > Loadouts
---------------------------------------------------------------------------

function ns.BuildLoadoutPage(category)
    if not (Settings.RegisterVerticalLayoutSubcategory and Settings.CreateSlider and Settings.CreateSliderOptions) then return end
    local cat, layout = Settings.RegisterVerticalLayoutSubcategory(category, "Loadouts")

    local function Dropdown(key, label, default, choices, tooltip)
        if not (Settings.CreateDropdown and Settings.CreateControlTextContainer) then return end
        local setting = Settings.RegisterAddOnSetting(cat, "BagBuddy_" .. key, key, ns.db, Settings.VarType.String, label, default)
        Settings.CreateDropdown(cat, setting, function()
            local box = Settings.CreateControlTextContainer()
            for _, c in ipairs(choices) do box:Add(c[1], c[2]) end
            return box:GetData()
        end, tooltip)
    end
    Dropdown("loadoutMode", "Current loadout", "quest", { { "quest", "Questing" }, { "raid", "Raid night" } })
    Dropdown("statRole", "Gear stats that are yours", "any",
        { { "any", "All" }, { "physical", "Strength / Agility" }, { "caster", "Intellect / Spirit" } })

    for _, l in ipairs(ns.LOADOUTS) do
        layout:AddInitializer(CreateSettingsListSectionHeaderInitializer(l.label))
        for _, f in ipairs(ns.LOADOUT_FIELDS) do
            local setting = Settings.RegisterAddOnSetting(cat, "BagBuddy_" .. l.key .. "_" .. f.key, f.key,
                ns.db.loadout[l.key], Settings.VarType.Number, f.label, f[l.key])
            local options = Settings.CreateSliderOptions(0, f.max, f.step or 1)
            if options.SetLabelFormatter and MinimalSliderWithSteppersMixin then
                options:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right)
            end
            Settings.CreateSlider(cat, setting, options)
        end
    end
end
