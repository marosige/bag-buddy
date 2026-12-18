--[[
Bag Buddy - where every item belongs: Bags, Bank or Sell (docs/design.md).
Facts come from the game and are cached per item. ns.Decide (pure) turns them into a place and a
one-line reason, from your class, level, professions, what you wear and the loadout's amounts. Your
pockets (Pockets.lua, docs/vision.md) beat all of it.
The item and spell ids below were checked on Wowhead's Forever data (see docs/design.md).
]]

local ADDON, ns = ...

local HEARTHSTONE = 6948
local WAYLAID   -- (below: the Waylaid Crate items)
local OUTDATED = 15   -- a consumable needing a level this far below yours is outdated
local OUTDATED_SKILL = 75   -- one with no level but a skill (bandages): this far below your best one

ns.PLACE_TEXT = { bags = "Keep in bags", bank = "Keep in bank", sell = "Sell", stay = "Leave where it is", send = "Send",
    vendor = "Sell to vendor", auction = "Sell at auction" }

-- the auction house: what you get after its cut; worth it when that is 20% more than a vendor pays
-- and, for all you have of it, more by a share of your money (your choice, ns.AH_SHARES) but at
-- least 1 silver (the deposit of an unsold auction is lost)
local AH_CUT, AH_MARGIN, AH_FLOOR = 0.95, 1.2, 100
ns.AH_SHARES = { 0.05, 0.1, 0.2, 0.5, 1, 2 }

-- the least an auction must pay more than a vendor, for your money now
function ns.AHMinGain(money, share)
    return math.max(AH_FLOOR, math.floor((money or 0) * (share or 0) / 100))
end

-- the rows of the custom sort order, in Bag Buddy's order
-- (owner, 0.1.279: top left, what you reach for: the Hearthstone, the sleeping bag, the campfire, the
-- camp, then food, drink, healing and mana potions, then quest items: ready to hand in, in progress)
ns.SORT_GROUPS = {
    { key = "hearthstone", label = "Hearthstone" },
    { key = "camping", label = "Sleeping bag, campfire, camp, gathering tools", short = "Camp and gathering tools" },
    { key = "food", label = "Food and drink" },
    { key = "potions", label = "Potions and bandages" },
    { key = "quest", label = "Quest items, crates and writs" },
    { key = "buffs", label = "Elixirs and scrolls" },
    { key = "class", label = "Class reagents and crafting tools" },
    { key = "gear", label = "Weapons and armor" },
    { key = "recipes", label = "Recipes" },
    { key = "mats", label = "Materials" },
    { key = "other", label = "Everything else" },
}

-- the groups, in Bag Buddy's order. amount = "best": the best items of the group in N bag slots
-- (stacks of one item count as merged); "each": N slots of every item (camping: N pieces). N comes from
-- the Carry lists lit in the loadout (ns.PocketAmount); craft = -1 is Bag Buddy's own: all of the camp
-- materials in Crafting, until the Crafting lists hold them.
ns.GROUPS = {
    { key = "hearthstone", label = "Hearthstone", sort = "hearthstone" },
    { key = "camping", label = "Sleeping bag and camp", sort = "camping", amount = "each" },
    { key = "gathering", label = "Gathering tools", sort = "camping" },
    { key = "food", label = "Food", sort = "food", amount = "best" },
    { key = "drink", label = "Drink", sort = "food", amount = "best" },
    { key = "healing", label = "Healing potions and healthstones", sort = "potions", amount = "best" },
    { key = "power", label = "Mana, rage and energy potions", sort = "potions", amount = "best" },
    { key = "bandage", label = "Bandages", sort = "potions", amount = "best" },
    { key = "buff", label = "Elixirs, flasks and other potions", sort = "buffs", amount = "each" },
    { key = "scroll", label = "Scrolls", sort = "buffs", amount = "each" },
    { key = "classitem", label = "Class reagents and ammo", sort = "class" },
    { key = "crafting", label = "Crafting tools", sort = "class" },
    -- (the order of the per-class groups below: one row in the Category Order window)
    { key = "otherclass", label = "Items for other classes", sort = "class", order = true },
    { key = "campmats", label = "Camp materials", sort = "mats", amount = "each", craft = -1 },
    { key = "quest", label = "Quest items", sort = "quest" },
    { key = "open", label = "Crates and writs", sort = "quest" },
    -- (owner, MVP list) Forever's Waylaid Crates, one category: the crate before its label is read,
    -- the supply crates to fill, the sealed ones for the trade representative
    { key = "waylaid", label = "Waylaid Crates", sort = "quest" },
    -- (owner, 0.1.272: a category of their own, for a rogue)
    { key = "lockbox", label = "Lockboxes", sort = "quest" },
    { key = "weapon", label = "Weapons", sort = "gear" },
    { key = "armor", label = "Armor", sort = "gear" },
    { key = "recipe", label = "Recipes", sort = "recipes" },
    { key = "cloth", label = "Cloth", sort = "mats" },
    { key = "leather", label = "Leather and hides", sort = "mats" },
    { key = "metal", label = "Ore, bars and stone", sort = "mats" },
    { key = "herb", label = "Herbs", sort = "mats" },
    { key = "meat", label = "Meat and fish", sort = "mats" },
    { key = "elemental", label = "Elemental", sort = "mats" },
    { key = "enchanting", label = "Enchanting materials", sort = "mats" },
    { key = "parts", label = "Engineering parts", sort = "mats" },
    { key = "gem", label = "Gems", sort = "mats" },
    { key = "mats", label = "Other trade goods", sort = "mats" },
    { key = "container", label = "Bags", sort = "other" },
    { key = "mount", label = "Mounts and pets", sort = "other" },
    { key = "other", label = "Everything else", sort = "other" },
    { key = "junk", label = "Junk", sort = "other" },
}
-- (owner, 0.1.272) what only another class can use ("Classes: Mage"): a category per class, so a list
-- can send a friend's class everything for them
ns.CLASS_TOKENS = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }
local CLASS_TOKEN = {}
for _, token in ipairs(ns.CLASS_TOKENS) do CLASS_TOKEN[token] = true end

function ns.CompleteClassRestriction(f)
    if not (f and f.classes and #f.classes > 0) or f.classesComplete == false then return false end
    for _, token in ipairs(f.classes) do if not CLASS_TOKEN[token] then return false end end
    return true
end

do
    local at
    for i, g in ipairs(ns.GROUPS) do if g.key == "otherclass" then at = i end end
    for k, token in ipairs(ns.CLASS_TOKENS) do
        local name = (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[token])
            or (token:sub(1, 1) .. token:sub(2):lower())
        table.insert(ns.GROUPS, at + k, { key = "for_" .. token, label = name .. " items", sort = "class", class = token,
            orderAs = "otherclass" })
    end
end
ns.GROUP = {}
for i, g in ipairs(ns.GROUPS) do
    g.index = i
    ns.GROUP[g.key] = g
end

-- Crafting: only what you craft with: your crafting tools, the materials your professions use, recipes
ns.LOADOUTS = {
    { key = "quest", label = "Questing", icon = "Interface\\GossipFrame\\AvailableQuestIcon" },
    { key = "raid", label = "Dungeons & Raids", icon = "Interface\\Icons\\INV_Misc_Head_Dragon_01" },
    { key = "craft", label = "Crafting", icon = "Interface\\Icons\\Trade_BlackSmithing" } }
-- percent of the bags Pack Bags leaves empty; Crafting has none (it fills up)
local FREE = { quest = 20, raid = 10 }

-- (the debug export records the numbers the decisions follow, next to their inputs)
ns.DECISION_RULES = { outdatedLevels = OUTDATED, outdatedSkill = OUTDATED_SKILL, ahCut = AH_CUT, ahMargin = AH_MARGIN,
    ahFloor = AH_FLOOR, ahShares = ns.AH_SHARES, freePercent = FREE }

-- a loadout's name with its picture, for menus and titles
function ns.LoadoutText(l, label)
    return "|T" .. l.icon .. ":14|t " .. (label or l.label)
end

---------------------------------------------------------------------------
-- Game data (checked on Wowhead's Forever data set)
---------------------------------------------------------------------------

local PROF = { ALCHEMY = 171, BLACKSMITHING = 164, ENCHANTING = 333, ENGINEERING = 202, HERBALISM = 182,
    LEATHERWORKING = 165, MINING = 186, SKINNING = 393, TAILORING = 197, FIRST_AID = 129, FISHING = 356,
    COOKING = 185 }
local CRAFTING = { 171, 164, 333, 202, 165, 197 }

-- class reagents (space separated class tokens)
local CLASS_ITEMS = {
    [17031] = "MAGE", [17032] = "MAGE", [17020] = "MAGE", [17056] = "MAGE PRIEST",
    [17028] = "PRIEST", [17029] = "PRIEST",
    [17033] = "PALADIN", [21177] = "PALADIN",
    [17030] = "SHAMAN", [17057] = "SHAMAN", [17058] = "SHAMAN",
    [17021] = "DRUID", [17026] = "DRUID", [17034] = "DRUID", [17035] = "DRUID", [17036] = "DRUID",
    [17037] = "DRUID", [17038] = "DRUID",
    [6265] = "WARLOCK", [5565] = "WARLOCK", [16583] = "WARLOCK",
    [5140] = "ROGUE", [5530] = "ROGUE", [5060] = "ROGUE",
}
for _, id in ipairs({ 6947, 6949, 6950, 8926, 8927, 8928, 2892, 2893, 8984, 8985, 20844, 3775, 3776, 5237,
    6951, 9186, 10918, 10920, 10921, 10922 }) do
    CLASS_ITEMS[id] = "ROGUE"   -- poisons
end

-- tools -> skill line. Gathering tools are always carried (fishing poles too: weapon subclass 20);
-- crafting tools only in the Crafting loadout (Flint and Tinder: for the Cooking recipes of the
-- campfire kits)
local GATHERING = { [2901] = 186, [7005] = 393 }
local CRAFTING_TOOLS = { [5956] = 164, [6219] = 202, [10498] = 202, [6218] = 333, [6339] = 333, [11130] = 333,
    [11145] = 333, [16207] = 333, [9149] = 171, [4471] = 185 }

-- camping: always carried (sleeping bag, campfire kits, banner); the camp objects
-- (279938-279990) need a profession and are carried up to the loadout's amount
local CAMP_KEEP = { [211527] = true, [279981] = true, [279961] = true, [279974] = true, [278030] = true }
local CAMP_FIRST, CAMP_LAST = 279938, 279990

-- use spells of what restores health or power; unknown ones match by these spells' names
local HEALING = { [439] = 1, [440] = 1, [441] = 1, [2024] = 1, [4042] = 1, [17534] = 1, [21393] = 1, [21394] = 1,
    [2370] = 1, [22729] = 1, [6262] = 1, [6263] = 1, [5720] = 1, [5723] = 1, [11732] = 1, [23468] = 1,
    [15822] = 1, [24360] = 1, [1244863] = 1 }
local MANA = { [437] = 1, [438] = 1, [2023] = 1, [11903] = 1, [17530] = 1, [17531] = 1, [21395] = 1, [21396] = 1 }
local RAGE = { [6612] = 1, [6613] = 1, [17528] = 1 }
local ENERGY = { [9512] = 1 }
local REFERENCE = { drink = 430, heal = 439, mana = 437, stone = 5720 }

-- weapon subclasses each class can learn on Forever (Warcraft Tavern's "Weapon Skill by Class"):
-- 0/1 axes, 2 bows, 3 guns, 4/5 maces, 6 polearms (level 20), 7/8 swords, 10 staves, 13 fist
-- weapons, 15 daggers, 16 thrown, 18 crossbows, 19 wands
local WEAPONS = {}
for class, list in pairs({ WARRIOR = "0 1 2 3 4 5 6 7 8 10 13 15 16 18", HUNTER = "0 1 2 3 6 7 8 10 13 15 16 18",
    ROGUE = "0 2 3 4 7 13 15 16 18", PALADIN = "0 1 4 5 6 7 8", SHAMAN = "0 1 4 5 10 13 15",
    DRUID = "4 5 6 10 13 15", PRIEST = "4 10 15 19", MAGE = "7 10 15 19", WARLOCK = "7 10 15 19" }) do
    WEAPONS[class] = {}
    for sub in list:gmatch("%d+") do WEAPONS[class][tonumber(sub)] = true end
end
local MANA_USER = { WARRIOR = false, ROGUE = false }
function ns.UsesMana(class) return MANA_USER[class] ~= false end
local POWER_USERS = { rage = { WARRIOR = true, DRUID = true }, energy = { ROGUE = true, DRUID = true } }

-- trade goods subclass -> group, and the professions that use it
local MAT_GROUP = { [5] = "cloth", [6] = "leather", [7] = "metal", [8] = "meat", [9] = "herb", [10] = "elemental",
    [12] = "enchanting", [1] = "parts", [2] = "parts", [3] = "parts", [11] = "mats" }
local MAT_USERS = { cloth = { 197, 129 }, leather = { 165 }, metal = { 164, 202, 186 }, meat = { 185 },
    herb = { 171 }, elemental = CRAFTING, enchanting = { 333 }, parts = { 202 }, gem = CRAFTING,
    mats = { 171, 164, 333, 202, 165, 197, 185, 129 } }

local SLOTS = {
    INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_CHEST = { 5 }, INVTYPE_ROBE = { 5 },
    INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 }, INVTYPE_FEET = { 8 }, INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 },
    INVTYPE_FINGER = { 11, 12 }, INVTYPE_TRINKET = { 13, 14 }, INVTYPE_CLOAK = { 15 },
    INVTYPE_WEAPON = { 16, 17 }, INVTYPE_2HWEAPON = { 16 }, INVTYPE_WEAPONMAINHAND = { 16 },
    INVTYPE_WEAPONOFFHAND = { 17 }, INVTYPE_SHIELD = { 17 }, INVTYPE_HOLDABLE = { 17 },
    INVTYPE_RANGED = { 18 }, INVTYPE_RANGEDRIGHT = { 18 }, INVTYPE_THROWN = { 18 }, INVTYPE_RELIC = { 18 },
}

function ns.RawStatChanges(candidate, worn)
    if type(candidate) ~= "table" or type(worn) ~= "table" then return nil end
    local keys, seen, out = {}, {}, {}
    for key, value in pairs(candidate) do
        if type(key) ~= "string" or type(value) ~= "number" then return nil end
        seen[key] = true
    end
    for key, value in pairs(worn) do
        if type(key) ~= "string" or type(value) ~= "number" then return nil end
        seen[key] = true
    end
    for key in pairs(seen) do table.insert(keys, key) end
    table.sort(keys)
    for _, key in ipairs(keys) do
        local a, b = candidate[key], worn[key]
        if (a == nil or type(a) == "number") and (b == nil or type(b) == "number") then
            local delta = (a or 0) - (b or 0)
            if delta ~= 0 then table.insert(out, { key = key, value = delta }) end
        end
    end
    return out
end

local gearComparisons, gearComparisonCount = {}, 0

function ns.ForgetGearComparisons()
    wipe(gearComparisons)
    gearComparisonCount = 0
end

-- The item's own stats against what it would replace (cached per exact link until your gear or the
-- item data changes). Where it goes: its slots; a two-hander takes the main and the off hand; a
-- one-hander or off-hand item against a worn two-hander takes that off; an empty slot is empty
function ns.RawGearComparisons(link)
    if gearComparisons[link] then return gearComparisons[link] end
    local info = C_Item and C_Item.GetItemInfoInstant
    local stats = (C_Item and C_Item.GetItemStats) or GetItemStats
    if not (link and info and GetInventoryItemLink) then return nil end
    local _, _, _, loc, _, classID = info(link)
    local slots = (classID == 2 or classID == 4) and SLOTS[loc]
    if not slots then return nil end
    if InCombatLockdown and InCombatLockdown() then return {}, "Item stats show out of combat." end
    local loading = "Item stats: the item's details are still loading."
    if not stats then return {}, loading end
    local function ReadStats(itemLink)
        if C_Item and C_Item.IsItemDataCachedByID then
            local ok, id = pcall(info, itemLink)
            if not ok or not id then return nil end
            local available, cached = pcall(C_Item.IsItemDataCachedByID, id)
            if not available or cached ~= true then return nil end
        end
        local ok, result = pcall(stats, itemLink)
        if ok and type(result) == "table" then return result end
    end
    local candidate = ReadStats(link)
    if not candidate then return {}, loading end
    local function Worn(slot) return GetInventoryItemLink("player", slot) end
    local function TwoHanded(wornLink)
        local ok, _, _, _, wornLoc = pcall(info, wornLink)
        return ok and wornLoc == "INVTYPE_2HWEAPON"
    end
    local targets = {}
    local hands = slots[1] == 16 or slots[1] == 17
    if loc == "INVTYPE_2HWEAPON" then
        targets[1] = { slot = 16, links = { Worn(16), Worn(17) } }
    elseif hands and Worn(16) and TwoHanded(Worn(16)) then
        targets[1] = { slot = 16, links = { Worn(16) } }
    else
        local empty = false
        for _, slot in ipairs(slots) do
            local worn = Worn(slot)
            if worn then
                table.insert(targets, { slot = slot, links = { worn } })
            elseif not empty then
                empty = true
                table.insert(targets, { slot = slot, links = {} })
            end
        end
    end
    local out, complete = {}, true
    for _, target in ipairs(targets) do
        local sum, known = {}, true
        for _, wornLink in ipairs(target.links) do
            local wornStats = ReadStats(wornLink)
            if not wornStats then known = false break end
            for key, value in pairs(wornStats) do
                if type(value) == "number" then sum[key] = (sum[key] or 0) + value else sum[key] = value end
            end
        end
        local changes = known and ns.RawStatChanges(candidate, sum) or nil
        if not changes then complete = false end
        table.insert(out, { slot = target.slot, link = target.links[1], links = target.links, changes = changes })
    end
    if complete then
        if gearComparisonCount >= 256 then ns.ForgetGearComparisons() end
        gearComparisons[link] = out
        gearComparisonCount = gearComparisonCount + 1
    end
    return out
end

-- (owner, 0.1.366: "Item stats", and what they do for this character: not "+5 Stamina" but the
-- Health it brings) your stats now, read when a tooltip asks (a few calls, no scan)
local STAT_INDEX = { ITEM_MOD_STRENGTH_SHORT = 1, ITEM_MOD_AGILITY_SHORT = 2, ITEM_MOD_STAMINA_SHORT = 3,
    ITEM_MOD_INTELLECT_SHORT = 4 }
local ARMOR_PER_AGILITY = 2   -- (the game's character sheet, Camelot PaperDollFrameStats.lua)
function ns.StatState()
    local _, class = UnitClass("player")
    local s = { class = class, mana = class ~= "WARRIOR" and class ~= "ROGUE", effective = {} }
    if UnitStat then
        for index = 1, 4 do
            local ok, _, effective = pcall(UnitStat, "player", index)
            if ok and type(effective) == "number" then s.effective[index] = effective end
        end
    end
    if UnitHPPerStamina then
        local ok, per = pcall(UnitHPPerStamina, "player")
        if ok and type(per) == "number" then s.hpPerStamina = per end
    end
    s.staminaBreak, s.intellectBreak, s.manaPerIntellect = _G.STAMINA_BREAK, _G.INTELLECT_BREAK, _G.MANA_PER_INTELLECT
    s.attackPower, s.rangedAttackPower = _G.GetAttackPowerForStat, _G.GetRangedAttackPowerForStat
    s.crit, s.spellCrit = _G.GetCritChanceFromStat, _G.GetSpellCritChanceFromStat
    return s
end

-- (owner, 0.1.409) what the character sheet counts of a stat but gives no value per point for: its
-- Spirit and Dodge lines read the totals you have now (GetHealthRegenFromSpirit(),
-- GetDodgeChanceFromAttribute(), no stat or amount to ask with), so another number of points cannot be
-- worked out; the tooltip says so instead of guessing. Strength's Block value (one per 20 points) is
-- left out too: which classes the sheet says it for is in the game's strings, not in its code
local NOT_WORKED_OUT = { ITEM_MOD_SPIRIT_SHORT = "Spirit's health and mana regeneration",
    ITEM_MOD_AGILITY_SHORT = "the Dodge chance Agility adds" }
-- (the debug export) the constants the stat lines are worked out with
ns.GEAR_RULES = { statIndex = STAT_INDEX, armorPerAgility = ARMOR_PER_AGILITY, notWorkedOut = NOT_WORKED_OUT }

-- pure: each changed stat as one line, with what the game's own formulas make of it at your stats
-- now (the character sheet's: Health and Mana past the first 20 points, Attack Power, crit chance,
-- Armor from Agility); returns the lines, whether any stat was worked out, and what of the stats shown
-- is not worked out (NOT_WORKED_OUT: sentences for the tooltip's end)
function ns.ItemStatLines(changes, s)
    local lines, derived, gaps = {}, false, {}
    local function Signed(n) return (n > 0 and "+" or "") .. n end
    local function Round(n) return n >= 0 and math.floor(n + 0.5) or -math.floor(-n + 0.5) end
    local function Breaks(value, brk, per) return math.min(brk, value) + math.max(0, value - brk) * per end
    local function Diff(fn, index, now, delta)
        if type(fn) ~= "function" or not now then return nil end
        local ok1, after = pcall(fn, index, now + delta)
        local ok2, before = pcall(fn, index, now)
        if ok1 and ok2 and type(after) == "number" and type(before) == "number" then return after - before end
    end
    local function Add(parts, value, label)
        if value and Round(value) ~= 0 then table.insert(parts, Signed(Round(value)) .. " " .. label) end
    end
    local function Percent(parts, value, label)
        if value and math.abs(value * 100) >= 0.005 then
            table.insert(parts, string.format("%+.2f%% ", value * 100) .. label)
        end
    end
    for _, c in ipairs(changes or {}) do
        local raw = Signed(c.value) .. " " .. (_G[c.key] or c.key)
        local index = STAT_INDEX[c.key]
        if NOT_WORKED_OUT[c.key] then table.insert(gaps, NOT_WORKED_OUT[c.key]) end
        local now = index and s and s.effective and s.effective[index]
        local parts = {}
        if index == 3 and now and s.hpPerStamina and s.staminaBreak then
            Add(parts, Breaks(now + c.value, s.staminaBreak, s.hpPerStamina) - Breaks(now, s.staminaBreak, s.hpPerStamina),
                "Health")
        elseif index == 4 and now and s.mana then
            if s.intellectBreak and s.manaPerIntellect then
                Add(parts, Breaks(now + c.value, s.intellectBreak, s.manaPerIntellect)
                    - Breaks(now, s.intellectBreak, s.manaPerIntellect), "Mana")
            end
            Percent(parts, Diff(s.spellCrit, 4, now, c.value), "Spell crit chance")
        elseif index == 1 and now then
            Add(parts, Diff(s.attackPower, 1, now, c.value), "Attack Power")
        elseif index == 2 and now then
            Add(parts, Diff(s.attackPower, 2, now, c.value), "Attack Power")
            Add(parts, Diff(s.rangedAttackPower, 2, now, c.value), "Ranged Attack Power")
            Percent(parts, Diff(s.crit, 2, now, c.value), "Crit chance")
            Add(parts, c.value * ARMOR_PER_AGILITY, "Armor")
        end
        if #parts > 0 then
            derived = true
            table.insert(lines, table.concat(parts, ", ") .. " |cff999999(" .. raw .. ")|r")
        else
            table.insert(lines, raw)
        end
    end
    return lines, derived, gaps
end

-- at the end of Bag Buddy's part of a gear tooltip: per slot it would take, the differences
function ns.AddItemStats(tooltip, link)
    -- (owner, 0.1.409: Settings > Your bags > Gear comparison; own switch, for another gear addon)
    if ns.db and ns.db.showItemStats == false then return end
    local comparisons, unavailable = ns.RawGearComparisons(link)
    if unavailable then
        tooltip:AddLine(unavailable, 0.6, 0.6, 0.6, true)
        return
    end
    if not comparisons or #comparisons == 0 then return end
    local state = ns.StatState()
    local derived, gaps, gapSeen = false, {}, {}
    for _, comparison in ipairs(comparisons) do
        local what = #comparison.links > 0 and ("vs " .. table.concat(comparison.links, " + ")) or "vs an empty slot"
        if tooltip.AddDoubleLine then
            tooltip:AddDoubleLine("Item stats", what, 1, 0.82, 0, 0.8, 0.8, 0.8)
        else
            tooltip:AddLine("Item stats " .. what, 1, 0.82, 0, true)
        end
        if not comparison.changes then
            tooltip:AddLine("  Not known yet: the worn item's details are still loading.", 0.6, 0.6, 0.6, true)
        elseif #comparison.changes == 0 then
            tooltip:AddLine("  The same stats as what you wear.", 0.6, 0.6, 0.6, true)
        else
            local lines, any, notWorkedOut = ns.ItemStatLines(comparison.changes, state)
            derived = derived or any
            for _, line in ipairs(lines) do tooltip:AddLine("  " .. line, 1, 1, 1, true) end
            for _, gap in ipairs(notWorkedOut) do
                if not gapSeen[gap] then
                    gapSeen[gap] = true
                    table.insert(gaps, gap)
                end
            end
        end
    end
    tooltip:AddLine((derived and "Worked out from your stats now, as your character sheet counts them. " or "")
        .. (#gaps > 0 and ("Not worked out: " .. table.concat(gaps, "; ") .. ". ") or "")
        .. "Not counted: effects the game does not list as stats (Equip effects, procs, set bonuses, percentage changes).",
        0.6, 0.6, 0.6, true)
end

-- (the debug export) what the item stats part of a gear tooltip shows, as data: for each slot the item
-- would take, what is worn there, the raw stat changes and the lines worked out from `state` (your stats
-- now: ns.StatState(), made once for a list). nil: not gear (or nothing to compare); { unavailable = text }
-- when it cannot be read now
function ns.GearEffects(link, state)
    local comparisons, unavailable = ns.RawGearComparisons(link)
    if unavailable then return { unavailable = unavailable } end
    if not comparisons or #comparisons == 0 then return nil end
    state = state or ns.StatState()
    local out = { comparisons = {} }
    for _, comparison in ipairs(comparisons) do
        local row = { slot = comparison.slot, worn = comparison.links }
        if comparison.changes then
            row.changes = {}
            for _, c in ipairs(comparison.changes) do
                table.insert(row.changes, { key = c.key, label = _G[c.key] or c.key, value = c.value })
            end
            if #row.changes > 0 then row.lines, row.derived, row.notWorkedOut = ns.ItemStatLines(comparison.changes, state) end
        end
        table.insert(out.comparisons, row)
    end
    return out
end

---------------------------------------------------------------------------
-- Facts about an item, cached (ns.ForgetFacts clears them)
---------------------------------------------------------------------------

local facts, factCount, refNames = {}, 0, nil

function ns.ForgetFacts()
    wipe(facts)
    factCount = 0
end

local function SpellName(id)
    if C_Spell and C_Spell.GetSpellName then return C_Spell.GetSpellName(id) end
    if GetSpellInfo then return (GetSpellInfo(id)) end
end

local function Has(text, part)
    return text and part and part ~= "" and text:find(part, 1, true) ~= nil
end

local function Kind(classID, sub, spellID, spellName)
    if classID ~= 0 then return nil end
    if not refNames then
        refNames = {}
        for key, id in pairs(REFERENCE) do refNames[key] = SpellName(id) end
    end
    if sub == 7 then return "bandage" end
    if sub == 5 then
        return (spellID == REFERENCE.drink or Has(spellName, refNames.drink)) and "drink" or "food"
    end
    if HEALING[spellID] or Has(spellName, refNames.heal) or Has(spellName, refNames.stone) then return "healing" end
    if MANA[spellID] or Has(spellName, refNames.mana) then return "mana" end
    if RAGE[spellID] then return "rage" end
    if ENERGY[spellID] then return "energy" end
    if sub == 4 then return "scroll" end
    if sub == 1 or sub == 2 or sub == 3 or sub == 6 then return "buff" end
    if sub == 8 then return "open" end
    return nil
end
ns.ConsumableKind = Kind

-- format string of the game ("Requires %s (%d)") -> a pattern with captures
local function Pattern(format)
    if type(format) ~= "string" then return nil end
    local p = format:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
    p = p:gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)")
    return "^" .. p .. "$"
end

-- the red lines of the item's tooltip (what the game itself shows as "you can't use this"), and the
-- slot count of a bag
local LIBRARY_LINE = "A fine addition to any library"   -- (the start of the line on every library book)

local function ScanTooltip(itemID, link, f)
    local data
    local getTooltip = C_TooltipInfo and (link and C_TooltipInfo.GetHyperlink or not link and C_TooltipInfo.GetItemByID)
    if getTooltip then
        local ok, result = pcall(getTooltip, link or itemID)
        if ok then data = result end
    end
    local red = {}
    f.red = red
    if not (data and data.lines and #data.lines > 0) then return not getTooltip end
    if TooltipUtil and TooltipUtil.SurfaceArgs then pcall(TooltipUtil.SurfaceArgs, data) end
    local slotsPattern = Pattern(CONTAINER_SLOTS or "%d Slot %s")
    local levelPrefix = ITEM_MIN_LEVEL and ITEM_MIN_LEVEL:match("^(.-)%%") or "Requires Level"
    local skill = Pattern(ITEM_MIN_SKILL or "Requires %s (%d)")
    local known = ITEM_SPELL_KNOWN or "Already known"
    for i, line in ipairs(data.lines) do
        if TooltipUtil and TooltipUtil.SurfaceArgs then pcall(TooltipUtil.SurfaceArgs, line) end
        local text, color = line.leftText, line.leftColor
        local slots = f.classID == 1 and type(text) == "string" and slotsPattern and text:match(slotsPattern)
        if slots then f.slots = tonumber(slots) end
        -- gear that does something is never "clearly" worse
        if type(text) == "string" then
            for _, trigger in ipairs({ ITEM_SPELL_TRIGGER_ONUSE or "Use:", ITEM_SPELL_TRIGGER_ONEQUIP or "Equip:",
                ITEM_SPELL_TRIGGER_ONPROC or "Chance on hit:" }) do
                if text:find(trigger, 1, true) == 1 then f.effect = true end
            end
        end
        if type(text) == "string" and text:find(LIBRARY_LINE, 1, true) then f.book = true end
        -- a lockbox: "Locked" (owner, 0.1.272: a category for a rogue)
        if i > 1 and text == (LOCKED or "Locked") then f.locked = true end
        -- "Classes: Mage, Warlock", red or not: who can use it
        if i > 1 and type(text) == "string" and not f.classes then
            local prefix = (ITEM_CLASSES_ALLOWED or "Classes: %s"):match("^[^%%]*")
            if prefix ~= "" and text:find(prefix, 1, true) == 1 then
                local tokens, byName, complete = {}, {}, true
                for _, names in ipairs({ LOCALIZED_CLASS_NAMES_MALE or {}, LOCALIZED_CLASS_NAMES_FEMALE or {} }) do
                    for token, name in pairs(names) do byName[name] = token end
                end
                for part in text:sub(#prefix + 1):gmatch("[^,]+") do
                    local name = part:match("^%s*(.-)%s*$")
                    local token = byName[name]
                    if not token or not CLASS_TOKEN[token] then complete = false end
                    table.insert(tokens, token or name:upper())
                end
                if #tokens > 0 then f.classes, f.classesComplete = tokens, complete end
            end
        end
        -- an empty supply crate ("Waylaid Crate: ..."): its use line says to fill it
        if type(text) == "string" and text:find("Fill the crate with", 1, true) then f.crate = true end
        -- the skill it needs, red or not: on Forever bandages have no level and all have item level 1,
        -- so this is what tells a better one from a worse one
        -- (an if, not "a and text:match()": that would keep the first capture only)
        if i > 1 and type(text) == "string" and skill then
            local _, points = text:match(skill)
            if points then f.skillReq = tonumber(points) end
        end
        if i > 1 and type(text) == "string" and color and type(color.r) == "number"
            and type(color.g) == "number" and type(color.b) == "number"
            and color.r > 0.9 and color.g < 0.3 and color.b < 0.3 then
            local name = skill and text:match(skill)
            if text == known then
                red.known = true
            elseif text:find(levelPrefix, 1, true) == 1 then
                red.level = true
            elseif name then
                red.skill = red.skill or name
            else
                red.other = red.other or text
                -- "Classes: ..." / "Races: ...": no trainer changes that
                for _, only in ipairs({ ITEM_CLASSES_ALLOWED or "Classes: %s", ITEM_RACES_ALLOWED or "Races: %s" }) do
                    if text:find(only:match("^[^%%]*"), 1, true) == 1 then red.restricted = true end
                end
            end
        end
        -- the weapon's type, on the right, is red while you lack the skill
        local right, rc = line.rightText, line.rightColor
        if i > 1 and f.classID == 2 and type(right) == "string" and rc and type(rc.r) == "number"
            and type(rc.g) == "number" and type(rc.b) == "number"
            and rc.r > 0.9 and rc.g < 0.3 and rc.b < 0.3 then
            red.weapon = right
        end
    end
    return true
end

-- f = { itemID, name, quality, classID, subClassID, equipLoc, ilvl, reqLevel, price, maxStack,
--       isReagent, spellID, kind, red, stats, slots (bag size), skillReq ("Requires First Aid (150)") }
function ns.Facts(itemID, link)
    local cacheKey = link or itemID
    local f = facts[cacheKey]
    if f then return f end
    f = { itemID = itemID, name = "", quality = 1, classID = 99, subClassID = 0, equipLoc = "", ilvl = 0,
        reqLevel = 0, price = 0, maxStack = 1, red = {}, stats = {} }
    if C_Item and C_Item.GetItemInfoInstant then
        local _, _, _, loc, _, classID, sub = C_Item.GetItemInfoInstant(link or itemID)
        f.classID, f.subClassID, f.equipLoc = classID or 99, sub or 0, loc or ""
    end
    local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local name, _, quality, ilvl, minLevel, _, _, stack, loc, _, price, _, _, _, _, _, reagent = getInfo(link or itemID)
    if not name then return f end   -- not loaded yet: asked again next time
    f.name, f.quality, f.ilvl, f.reqLevel, f.maxStack = name, quality or 1, ilvl or 0, minLevel or 0, stack or 1
    f.reqLevelKnown = type(minLevel) == "number"
    f.price, f.vendorPriceKnown, f.isReagent, f.equipLoc = price or 0, type(price) == "number",
        reagent and true or false, loc or f.equipLoc
    local getSpell = (C_Item and C_Item.GetItemSpell) or GetItemSpell
    if getSpell then
        local spellName, spellID = getSpell(link or itemID)
        f.spellID, f.spellName = spellID, spellName
    end
    f.kind = Kind(f.classID, f.subClassID, f.spellID, f.spellName)
    -- every item's: a library book is a "reagent" to the game (0.1.197 read only some kinds)
    local tooltipReady = ScanTooltip(itemID, link, f)
    if not link and (f.classID == 2 or f.classID == 4) then f.classesComplete = false end
    if tooltipReady then
        if factCount >= 2048 then ns.ForgetFacts() end
        facts[cacheKey] = f
        factCount = factCount + 1
    end
    return f
end

---------------------------------------------------------------------------
-- You: class, level, professions, what you wear, the loadout, your choices
---------------------------------------------------------------------------

function ns.Professions()
    local list, byName = {}, {}
    if GetProfessions and GetProfessionInfo then
        local indexes = { GetProfessions() }
        for i = 1, 6 do
            if indexes[i] then
                local name, _, rank, maxRank, _, _, skillLine = GetProfessionInfo(indexes[i])
                if skillLine then
                    list[skillLine] = { name = name, rank = rank or 0, max = maxRank or 0 }
                    if name then byName[name] = skillLine end
                end
            end
        end
    end
    return list, byName
end

local function ItemLevel(link)
    local level = C_Item.GetDetailedItemLevelInfo and C_Item.GetDetailedItemLevelInfo(link)
    if not level then level = select(4, C_Item.GetItemInfo(link)) end
    return type(level) == "number" and level > 0 and level or nil
end

-- with a two-handed weapon in your hand, your off hand is not an empty slot
local function TwoHanded()
    local link = GetInventoryItemLink("player", 16)
    local loc = link and C_Item.GetItemInfoInstant and select(4, C_Item.GetItemInfoInstant(link))
    return loc == "INVTYPE_2HWEAPON"
end

-- the lowest item level you wear in the slots this item goes to; nil when one of them is empty
function ns.EquippedIlvl(equipLoc)
    local slots = SLOTS[equipLoc]
    if not slots then return nil end
    local lowest
    for _, slot in ipairs(slots) do
        local link = GetInventoryItemLink("player", slot)
        if not link and slot == 17 and TwoHanded() then link = GetInventoryItemLink("player", 16) end
        local level = link and ItemLevel(link)
        if not level then return nil end
        lowest = lowest and math.min(lowest, level) or level
    end
    return lowest
end

local function SmallestBag()
    local smallest
    for bag = 1, (NUM_BAG_SLOTS or 4) do
        local n = C_Container.GetContainerNumSlots(bag) or 0
        smallest = smallest and math.min(smallest, n) or n
    end
    return smallest or 0
end

local function ValidMode(mode)
    for _, l in ipairs(ns.LOADOUTS) do
        if l.key == mode then return mode end
    end
    return "quest"
end

function ns.LoadoutMode()
    return ValidMode(ns.db.loadoutMode)
end

-- the next loadout (/bab mode)
function ns.NextLoadout()
    for i, l in ipairs(ns.LOADOUTS) do
        if l.key == ns.LoadoutMode() then return ns.LOADOUTS[i % #ns.LOADOUTS + 1].key end
    end
end

function ns.LoadoutLabel(mode)
    mode = mode or ns.LoadoutMode()
    for _, l in ipairs(ns.LOADOUTS) do
        if l.key == mode then return l.label end
    end
end

function ns.SetLoadoutMode(mode)
    ns.db.loadoutMode = ValidMode(mode)
    ns.Fire("rulesChanged")
end

-- the amount of a group in a loadout (stacks, pieces for camping; -1 = all): the larger demand of the
-- Carry lists lit in it (owner, 0.1.408: the Packing tab is gone), or Bag Buddy's own (the camp materials
-- in Crafting). pockets: another set of lists, else this character's
function ns.Amount(group, mode, pockets)
    mode = mode or ns.LoadoutMode()
    local g = ns.GROUP[group]
    local own = g and g[mode] or 0
    if own < 0 then return own end
    return math.max(own, ns.PocketAmount(pockets or ns.Pockets(), group, mode))
end

function ns.FreePercent(mode)
    mode = mode or ns.LoadoutMode()
    if not FREE[mode] then return 0 end
    return ns.db.loadout[mode].free or FREE[mode]
end

-- the slots of your carried bags that hold anything (no quivers, herb bags or the reagent bag)
function ns.BagSlots()
    local total = 0
    for bag = 0, (NUM_BAG_SLOTS or 4) do
        local _, family = C_Container.GetContainerNumFreeSlots(bag)
        if (family or 0) == 0 then total = total + (C_Container.GetContainerNumSlots(bag) or 0) end
    end
    return total
end

-- how much more than a vendor an auction must pay, in percent of your money
function ns.AHShare() return ns.db.ahShare or ns.DEFAULTS.ahShare end

function ns.SetAHShare(value)
    ns.db.ahShare = value
    ns.Fire("rulesChanged")
end

local moneySeen = 0   -- your money when the places were last worked out

function ns.Context(mode)
    mode = mode or ns.LoadoutMode()
    local _, class = UnitClass("player")
    local level = UnitLevel("player")
    local profs, byName = ns.Professions()
    local cache, itemLevels, requiredLevels = {}, {}, {}
    moneySeen = GetMoney and GetMoney() or 0
    local pockets = ns.Pockets()
    return {
        money = moneySeen,
        ahShare = ns.AHShare(),
        class = class or "WARRIOR",
        level = level or 1,
        gearFacts = true,
        gearClass = class,
        gearLevel = level,
        profs = profs,
        profByName = byName,
        mode = mode,
        pockets = pockets,
        others = ns.SendTargets(),
        gearTags = ns.db.gearRoles and ns.db.gearRoles[ns.CharKey()],
        gearTagsByChar = ns.db.gearRoles,
        mats = ns.db.profMats[ns.CharKey()],
        campMats = ns.CampMats(ns.db.recipes and ns.db.recipes[ns.CharKey()], function(prof) return byName[prof] ~= nil end),
        smallestBag = SmallestBag(),
        ItemLevel = function(link)
            if itemLevels[link] == nil then itemLevels[link] = ItemLevel(link) or false end
            return itemLevels[link] or nil
        end,
        RequiredLevel = function(link)
            if requiredLevels[link] == nil then
                local getInfo = C_Item and C_Item.GetItemInfo or GetItemInfo
                local level = getInfo and select(5, getInfo(link))
                requiredLevels[link] = type(level) == "number" and level or false
            end
            return requiredLevels[link] or nil
        end,
        Equipped = function(loc)
            if cache[loc] == nil then cache[loc] = ns.EquippedIlvl(loc) or false end
            return cache[loc] or nil
        end,
        Amount = function(group) return ns.Amount(group, mode, pockets) end,
        Name = function(key)
            local c = ns.db.chars and ns.db.chars[key]
            return c and c.name or (key and key:match("^(.-)%-")) or key
        end,
        AHPrice = function(itemID) return ns.AHPrice and ns.AHPrice(itemID) end,
    }
end

---------------------------------------------------------------------------
-- The verdict on one item (pure): group, place ("bags" | "bank" | "sell" | "amount"), reason
---------------------------------------------------------------------------

local function ClassName(token)
    return (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[token]) or token:sub(1, 1) .. token:sub(2):lower()
end

local function ProfName(ctx, skillLine)
    local p = ctx.profs[skillLine]
    if p and p.name then return p.name end
    for name, id in pairs(PROF) do
        if id == skillLine then return name:sub(1, 1) .. name:sub(2):lower():gsub("_(%a)", function(c) return " " .. c:upper() end) end
    end
    return "a profession"
end

-- the profession named in a red "Requires X (N)" line: one you have (skill too low) or not
local function SkillLine(ctx, e)
    local name = e.f.red.skill
    if not name then return nil end
    return ctx.profByName[name] and "low" or "missing", name
end

local function Gear(e, ctx)
    local f = e.f
    local group = f.classID == 2 and "weapon" or "armor"
    local red = f.red
    local class, level = ctx.class, ctx.level
    if ctx.gearFacts then class, level = ctx.gearClass, ctx.gearLevel end
    if f.equipLoc == "INVTYPE_BODY" or f.equipLoc == "INVTYPE_TABARD" then return group, "stay", "A shirt or tabard." end
    if not f.equipLoc or f.equipLoc == "" then return group, "stay", "Equipment details unavailable." end
    if not SLOTS[f.equipLoc] then return group, "stay", "Not something you wear." end
    local learn = f.classID == 2 and red.weapon and not red.restricted
        and WEAPONS[class] and WEAPONS[class][f.subClassID]
    local need, skillName = SkillLine(ctx, e)
    if need then return group, "bank", "Requires " .. skillName .. " skill." end
    if red.level or (level and (f.reqLevel or 0) > level) then
        local reason = f.reqLevel and f.reqLevel > 0 and ("Requires level " .. f.reqLevel .. ".") or "Requires a higher level."
        return group, "bank", reason
    end
    if learn then
        if f.subClassID == 6 and level and level < 20 then return group, "bank", "You can learn polearms at level 20." end
        return group, "bank", "Learn it at a weapon master."
    end
    return group, "bags", "Check this equipment.", true
end

-- what your camp recipes (camp chair, first aid kit ...) need, however grey they are: their
-- reagents, and what you make those from with your own recipes. recipes = { [id] = { out, reagents,
-- camp, prof } }; have(prof) = do you still have it
function ns.CampMats(recipes, have)
    local made, queue, set = {}, {}, {}
    for _, rec in pairs(recipes or {}) do
        if not rec.prof or not have or have(rec.prof) then
            if rec.out then made[rec.out] = rec end
            if rec.camp then table.insert(queue, rec) end
        end
    end
    local i = 1
    while queue[i] do
        for _, id in ipairs(queue[i].reagents) do
            if not set[id] then
                set[id] = true
                if made[id] then table.insert(queue, made[id]) end
            end
        end
        i = i + 1
    end
    return set
end

local function Mats(e, ctx, group, users)
    local mine = {}
    for _, id in ipairs(users) do
        if ctx.profs[id] then table.insert(mine, id) end
    end
    if #mine == 0 then return group, "sell", "None of your professions use it." end
    -- crafting: in the bags, else in the bank
    local place = ctx.mode == "craft" and "bags" or "bank"
    local unknown, scanned, later = false, false, nil
    for _, id in ipairs(mine) do
        local set = ctx.mats and ctx.mats[ProfName(ctx, id)]
        if set then
            scanned = true
            if set[e.itemID] == true then return group, place, "Your " .. ProfName(ctx, id) .. " recipes still use it." end
            if set[e.itemID] then later = id end
        else
            unknown = true
        end
    end
    if later then return group, "bank", "For a " .. ProfName(ctx, later) .. " recipe you haven't learned yet." end
    if scanned and not unknown then return group, "sell", "No skill points from it any more." end
    return group, place, ProfName(ctx, mine[1]) .. " uses it."
end

local function Tool(e, ctx)
    local f = e.f
    if f.classID == 2 and f.subClassID == 20 then
        if ctx.profs[PROF.FISHING] then return "gathering", "bags", "A fishing pole, and you fish." end
        return "gathering", "sell", "A fishing pole, and you don't fish."
    end
    local prof = GATHERING[e.itemID]
    if prof then
        if ctx.profs[prof] then return "gathering", "bags", ProfName(ctx, prof) .. " needs it." end
        return "gathering", "sell", "A tool for " .. ProfName(ctx, prof) .. ", which you don't have."
    end
    prof = CRAFTING_TOOLS[e.itemID]
    if prof then
        if not ctx.profs[prof] then
            return "crafting", "sell", "A tool for " .. ProfName(ctx, prof) .. ", which you don't have."
        end
        if ctx.mode == "craft" then return "crafting", "bags", ProfName(ctx, prof) .. " needs it." end
        return "crafting", "bank", "Only needed when you craft."
    end
end

-- (context-free) a gathering or crafting tool, whatever the game's type says (a fishing pole is a
-- weapon to the game): never offered as gear
function ns.IsTool(itemID, f)
    if f and f.classID == 2 and f.subClassID == 20 then return true end
    return GATHERING[itemID] ~= nil or CRAFTING_TOOLS[itemID] ~= nil
end

-- Library books (owner): every one says so on its tooltip. Any class hands them in to the
-- librarian; until then they wait in the bank. In the librarian's city you are asked whether to
-- take them out (nothing moves silently)
local LIBRARIANS = {
    Alliance = { name = "Garion Wendell", city = "Stormwind", map = 1453 },
    Horde = { name = "Owen Thadd", city = "Undercity", map = 1458 },
}
local function Librarian()
    return UnitFactionGroup and LIBRARIANS[UnitFactionGroup("player") or ""] or nil
end

local function AtLibrary(who)
    if not (who and C_Map and C_Map.GetBestMapForUnit) then return false end
    -- (0.1.350: a part of the city with a map of its own counts too)
    local id = C_Map.GetBestMapForUnit("player")
    for _ = 1, 4 do
        if not id then return false end
        if id == who.map then return true end
        local info = C_Map.GetMapInfo and C_Map.GetMapInfo(id)
        id = info and info.parentMapID
    end
    return false
end

local asked, take = false, false   -- this visit to the city: asked already, your answer

local function Book()
    local who = Librarian()
    if not who then return "other", "bank", "Library book: turn it in to a librarian." end
    if take and AtLibrary(who) then return "other", "bags", "Library book: " .. who.name .. " is here in " .. who.city .. "." end
    return "other", "bank", "Library book for " .. who.name .. " in " .. who.city .. "."
end

-- your books: how many are in your bags, how many in the bank (as last seen)
local function Books()
    local bags, bank = 0, 0
    for _, bag in ipairs(ns.CarriedBags()) do
        for slot = 1, (C_Container.GetContainerNumSlots(bag) or 0) do
            local e = ns.ReadEntry(bag, slot)
            if e and e.f.book then bags = bags + 1 end
        end
    end
    for _, e in ipairs(ns.RememberedBank() or {}) do
        if e.f.book then bank = bank + 1 end
    end
    return bags, bank
end

-- (owner, 0.1.350, the widget) in the librarian's city: who, and your books in the bags / the bank
function ns.LibraryHere()
    local who = Librarian()
    if not AtLibrary(who) then return nil end
    local bags, bank = Books()
    return { name = who.name, city = who.city, bags = bags, bank = bank }
end

function ns.TakeBooks(yes)
    take = yes and true or false
    ns.MarkDirty()
    ns.Fire("placesChanged")
    if take and ns.BankOpen() and ns.Pack then ns.Pack("pack") end
end

-- once per visit: what you can hand in here
function ns.CheckLibrary()
    local who = Librarian()
    if not AtLibrary(who) then
        if take then
            take = false
            ns.MarkDirty()
        end
        asked = false
        return
    end
    if asked or not (ns.db and ns.Full()) then return end
    local bags, bank = Books()
    if bags + bank == 0 then return end
    asked = true
    local function Count(n) return n .. (n == 1 and " library book" or " library books") end
    if bank == 0 then
        ns.Print("you can hand " .. Count(bags) .. " to " .. who.name .. " here in " .. who.city .. ".")
    elseif StaticPopupDialogs and StaticPopup_Show then
        StaticPopupDialogs["BAGBUDDY_LIBRARY"] = {
            text = "%s", button1 = "Take them out", button2 = "Leave in bank",
            OnAccept = function() ns.TakeBooks(true) end,
            OnCancel = function() ns.TakeBooks(false) end,
            timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
        }
        StaticPopup_Show("BAGBUDDY_LIBRARY", "Bag Buddy: " .. who.name .. " here in " .. who.city
            .. " takes library books.\n\nYou have " .. Count(bank) .. " in your bank"
            .. (bags > 0 and (" and " .. bags .. " in your bags") or "") .. ". Pack Bags takes them out.")
    end
end

-- (Wowhead Forever, dataEnv=16) Waylaid Crate (248549, "Read the label"); the supply crates it becomes,
-- "Waylaid Crate: Apprentice Herbs" to "Artisan Parts" (248682-248699, 248702-248713, "Fill the crate
-- with"); the sealed crates, Apprentice to Elite (248765-248779, "Deliver the completed crate")
WAYLAID = { [248549] = "label" }
for id = 248682, 248699 do WAYLAID[id] = "fill" end
for id = 248702, 248713 do WAYLAID[id] = "fill" end
for id = 248765, 248779 do WAYLAID[id] = "sealed" end
ns.WAYLAID = WAYLAID

ns.On("loaded", function()
    local events = CreateFrame("Frame")
    for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "BANKFRAME_OPENED" }) do
        pcall(events.RegisterEvent, events, event)
    end
    events:SetScript("OnEvent", function() C_Timer.After(2, ns.CheckLibrary) end)
end)

function ns.Judge(e, ctx)
    local f = e.f
    local id, class, sub = e.itemID, f.classID, f.subClassID
    if id == HEARTHSTONE then return "hearthstone", "bags", "Takes you home." end
    -- (some sealed crates are quest items: the crate's own words, never a quest item to throw away)
    local waylaid = WAYLAID[id]
    if waylaid == "label" then return "waylaid", "stay", "Read its label: it says which materials it takes." end
    if waylaid == "sealed" then return "waylaid", "stay", "Deliver it to your faction's trade representative." end
    if f.crate or waylaid then return "waylaid", "bank", "A supply crate: fill it when you have the materials." end
    if e.quest then return "quest", "stay", "A quest item." end
    if e.quality == 0 then return "junk", "sell", "Grey: only good for the vendor." end
    if f.book then return Book() end
    if f.locked then
        if ctx.class == "ROGUE" then return "lockbox", "bags", "Pick the lock." end
        return "lockbox", "stay", "Locked: a rogue can open it."
    end
    -- only for another class: its class's category
    local currentClass = ctx.class
    if ctx.gearFacts then currentClass = ctx.gearClass end
    if currentClass and ns.CompleteClassRestriction(f) then
        local mine = false
        for _, token in ipairs(f.classes) do if token == currentClass then mine = true end end
        if not mine and ns.GROUP["for_" .. f.classes[1]] then
            local names = {}
            for _, token in ipairs(f.classes) do table.insert(names, ClassName(token)) end
            return "for_" .. f.classes[1], "sell", "Only for " .. table.concat(names, " and ") .. "."
        end
    end
    local tool, toolPlace, toolReason = Tool(e, ctx)
    if tool then return tool, toolPlace, toolReason end
    if CAMP_KEEP[id] or (id >= CAMP_FIRST and id <= CAMP_LAST) then
        local need, name = SkillLine(ctx, e)
        if need == "missing" then return "camping", "sell", "Needs " .. name .. ", which you don't have." end
        if need == "low" then return "camping", "bank", "Needs more " .. name .. " skill." end
        if CAMP_KEEP[id] then return "camping", "bags", "For your camp." end
        return "camping", "amount"
    end
    if CLASS_ITEMS[id] or class == 6 or class == 11 then
        local classes = CLASS_ITEMS[id] or "HUNTER"
        if (" " .. classes .. " "):find(" " .. ctx.class .. " ", 1, true) then
            return "classitem", "bags", "Your class uses it."
        end
        local names = {}
        for token in classes:gmatch("%S+") do table.insert(names, ClassName(token)) end
        return "classitem", "sell", "Only for " .. table.concat(names, " and ") .. "."
    end
    if (class == 7 or class == 3 or class == 15) and ctx.campMats and ctx.campMats[id] then
        return "campmats", "amount"
    end
    if class == 2 or class == 4 then return Gear(e, ctx) end
    if class == 0 then
        local kind = f.kind
        if kind == "open" then return "open", "stay", "Open it, or turn it in." end
        if kind == "drink" and MANA_USER[ctx.class] == false then return "drink", "sell", "You don't use mana." end
        if kind == "mana" and MANA_USER[ctx.class] == false then return "power", "sell", "You don't use mana." end
        if (kind == "rage" or kind == "energy") and not POWER_USERS[kind][ctx.class] then
            return "power", "sell", "Your class doesn't use " .. kind .. "."
        end
        if kind == "bandage" then
            if not ctx.profs[PROF.FIRST_AID] then return "bandage", "sell", "Bandages need First Aid." end
            if f.red.skill then return "bandage", "bank", "Needs more First Aid skill." end
        end
        local group = ({ food = "food", drink = "drink", bandage = "bandage", healing = "healing", mana = "power",
            rage = "power", energy = "power", buff = "buff", scroll = "scroll" })[kind or ""]
        if group and f.red.other then return group, "sell", "You can't use it: " .. f.red.other .. "." end
        if group then return group, "amount" end
        return "other", "stay", "No rule for this kind of item."
    end
    if class == 9 then
        if f.red.known then return "recipe", "sell", "Already known." end
        local need, name = SkillLine(ctx, e)
        if need == "missing" then return "recipe", "sell", "For " .. name .. ", which you don't have." end
        if need == "low" then return "recipe", "bank", "Needs more " .. name .. " skill." end
        if f.red.other or f.red.level then return "recipe", "bank", "You can't learn it yet." end
        return "recipe", "bags", "You can learn it now."
    end
    if class == 1 then
        if sub ~= 0 then return "container", "stay", "A bag for one kind of item." end
        if (e.slots or 0) > ctx.smallestBag then return "container", "bags", "Bigger than one of your bags." end
        return "container", "sell", "Not bigger than the bags you use."
    end
    if class == 7 or class == 3 then
        if class == 7 and sub == 11 and f.spellID and not f.isReagent then return "other", "stay", "An item you use." end
        local group = class == 3 and "gem" or MAT_GROUP[sub] or "mats"
        local users = MAT_USERS[group]
        if group == "herb" and f.spellID then users = { PROF.HERBALISM } end   -- seeds for a Greenhouse
        return Mats(e, ctx, group, users)
    end
    if class == 15 and (sub == 2 or sub == 5) then
        if f.red.known then return "mount", "sell", "Already known." end
        return "mount", "bags", "Yours to use."
    end
    return "other", "stay", "No rule for this kind of item."
end

---------------------------------------------------------------------------
-- All entries at once: the amounts, then your own choices. e = { itemID, f = ns.Facts, count,
-- quality, bound, quest, slots } ; sets e.group, e.place, e.reason, e.sellTo, e.yours
---------------------------------------------------------------------------

-- "vendor" | "ah" | nil, and why that one (owner, 0.1.302: always, also on your Sell list)
local function SellTo(e, ctx)
    local f = e.f
    local vendor = f.price or 0
    if e.bound then return vendor > 0 and "vendor" or nil, vendor > 0 and "Bound to you: only a vendor takes it." or nil end
    if e.quality == 0 then return vendor > 0 and "vendor" or nil, vendor > 0 and "Junk: a vendor takes it." or nil end
    -- scanned prices decide
    local ah = ctx.AHPrice and ctx.AHPrice(e.itemID)
    if ah then
        if vendor <= 0 then return "ah", "No vendor buys it." end
        local net = ah * AH_CUT
        if net <= vendor then return "vendor", "A vendor pays more." end
        local gain = math.floor((net - vendor) * (e.total or e.count or 1))
        if gain < 1 then return "vendor", "Same at auction." end
        local more = ns.Money(gain) .. " more at auction."
        if net >= vendor * AH_MARGIN and gain >= ns.AHMinGain(ctx.money, ctx.ahShare) then return "ah", more end
        return "vendor", "Only " .. more
    end
    -- no prices yet: by kind
    local unknown = "No auction prices for it yet"
    if f.classID == 7 or f.classID == 3 or f.classID == 9 then
        return "ah", unknown .. ": things like it sell well at auction."
    end
    if e.quality >= 2 and (f.classID == 2 or f.classID == 4) then
        return "ah", unknown .. ": gear of this quality sells well at auction."
    end
    if vendor <= 0 then return nil end
    return "vendor", unknown .. ": a vendor, to be safe."
end

-- the groups the Crafting loadout keeps in the bags
local CRAFT_GROUPS = { hearthstone = true, campmats = true, crafting = true, recipe = true, cloth = true, leather = true, metal = true, herb = true,
    meat = true, elemental = true, enchanting = true, parts = true, gem = true, mats = true }

-- far below you (needs a level 15 below yours): sold, whether or not you have better
local function FarBelow(e, ctx)
    local level = e.f.reqLevel or 0
    return level > 0 and level + OUTDATED <= ctx.level
end

-- with no level but a skill (bandages): 75 skill points under the best one you carry
local function FarWeaker(e, best)
    local f = e.f
    return (f.reqLevel or 0) == 0 and f.skillReq ~= nil and best.f.skillReq ~= nil
        and f.skillReq + OUTDATED_SKILL <= best.f.skillReq
end

function ns.Decide(entries, ctx)
    local pools, totals = {}, {}
    ctx.sendTurn = {}   -- (a Send list's people take turns: ns.ApplyPockets)
    for _, e in ipairs(entries) do totals[e.itemID] = (totals[e.itemID] or 0) + (e.count or 1) end
    for i, e in ipairs(entries) do
        e.total = totals[e.itemID]
        e.order = i
        local group, place, reason, check = ns.Judge(e, ctx)
        if ctx.mode == "craft" and place == "bags" and not CRAFT_GROUPS[group] then
            place, reason = "bank", "Not needed for crafting."
        end
        e.group, e.place, e.reason, e.yours = group, place, reason, nil
        e.check = (check and place == "bags") or nil
        -- your pockets first; else Bag Buddy's rules
        if ns.ApplyPockets(e, ctx, ctx.Name) then
            -- (a pocket spoke)
        elseif place == "amount" then
            if (e.f.reqLevel or 0) > ctx.level then
                e.place, e.reason = "bank", "Usable from level " .. e.f.reqLevel .. "."
            else
                local key = ns.GROUP[group].amount == "each" and (group .. ":" .. e.itemID) or group
                pools[key] = pools[key] or { group = group }
                table.insert(pools[key], e)
            end
        end
    end
    -- a druid's potions: mana first (rage and energy only fill the slots left)
    local function Preferred(e)
        return e.f.kind ~= "mana" and MANA_USER[ctx.class] ~= false and POWER_USERS.rage[ctx.class] and 1 or 0
    end
    for _, pool in pairs(pools) do
        local group = pool.group
        local want = ctx.Amount(group)
        table.sort(pool, function(a, b)
            if Preferred(a) ~= Preferred(b) then return Preferred(a) < Preferred(b) end
            if (a.f.ilvl or 0) ~= (b.f.ilvl or 0) then return (a.f.ilvl or 0) > (b.f.ilvl or 0) end
            if (a.f.reqLevel or 0) ~= (b.f.reqLevel or 0) then return (a.f.reqLevel or 0) > (b.f.reqLevel or 0) end
            if (a.f.skillReq or 0) ~= (b.f.skillReq or 0) then return (a.f.skillReq or 0) > (b.f.skillReq or 0) end
            if (a.count or 1) ~= (b.count or 1) then return (a.count or 1) > (b.count or 1) end
            return a.order < b.order
        end)
        -- the amount is bag slots: stacks of one item merge when the bags are sorted, so an item
        -- takes ceil(count / stack size) slots (camping: pieces)
        local used, kept = 0, {}
        for _, e in ipairs(pool) do
            local count = e.count or 1
            local extra
            if group == "camping" then
                extra = count
            else
                local size = math.max(e.f.maxStack or 1, 1)
                local before = kept[e.itemID] or 0
                extra = math.ceil((before + count) / size) - math.ceil(before / size)
            end
            local supply = group ~= "camping" and group ~= "campmats"
            if supply and FarBelow(e, ctx) then
                e.place, e.reason = "sell", "Far below your level."
            elseif want < 0 or used + extra <= want then
                used = used + extra
                kept[e.itemID] = (kept[e.itemID] or 0) + count
                e.place = "bags"
                e.reason = want < 0 and "You carry all of these." or (group == "camping" and "You carry this many."
                    or group == "campmats" and "For your camp recipes." or "One of your best.")
            elseif supply and FarWeaker(e, pool[1]) then
                e.place, e.reason = "sell", "You have better ones."
            else
                e.place = "bank"
                e.reason = want == 0 and "Not carried in this loadout." or "Spare: your bag limit is reached."
            end
        end
    end
    for _, e in ipairs(entries) do
        -- what another of your characters can use goes to them instead of being sold (owner, 0.1.267)
        local to, name, sendWhy = ns.SendTo(e, ctx)
        if to then
            e.place, e.reason, e.sendTo, e.sendName = "send", sendWhy, to, name
        elseif e.place ~= "send" then
            e.sendTo, e.sendName = nil, nil
        end
        local why
        if e.place == "sell" then e.sellTo, why = SellTo(e, ctx) else e.sellTo = nil end
        -- (owner, 0.1.302: on your Sell list too: why a vendor or the auction house)
        -- (owner, 0.1.345: a grey item said "Grey: only good for the vendor." and "Junk: a vendor takes
        -- it.") not when the reason says it already
        if why and not (e.quality == 0 and (e.reason or ""):find("^Grey")) then e.reason = (e.reason or "") .. " " .. why end
    end
    return entries
end

---------------------------------------------------------------------------
-- Send to another of your characters (owner, 0.1.267): what you would sell, when one of your
-- characters you can mail (same realm, same faction) has a use for it: a material their recipes
-- need (one that still gives skill first), a recipe of a profession they have and you lack.
-- Never what is bound to you, quest items, grey items, or what a pocket of yours decides.
---------------------------------------------------------------------------

-- your other characters you can send mail to: { key, name, profs = { [name] = rank }, mats }
function ns.SendTargets()
    local db, me, list = ns.db, ns.CharKey(), {}
    local mine = db.chars and db.chars[me]
    local realm = mine and mine.realm or (GetRealmName and GetRealmName())
    local faction = mine and mine.faction or (UnitFactionGroup and UnitFactionGroup("player"))
    for key, c in pairs(db.chars or {}) do
        if key ~= me and c.realm == realm and c.faction and c.faction == faction then
            local gear = {}
            for role in pairs(ns.ProfileRoles(key)) do
                gear[role] = { class = c.class, level = c.level }
            end
            table.insert(list, { key = key, name = c.name or key, class = c.class, profs = c.profs,
                mats = db.profMats and db.profMats[key], gear = gear })
        end
    end
    for _, target in ipairs(ns.CooperationTargets and ns.CooperationTargets() or {}) do
        table.insert(list, target)
    end
    local profiles = db.friendProfiles and db.friendProfiles[me] or {}
    for name, profile in pairs(profiles) do
        if profile.class and profile.level then
            local gear = {}
            for role in pairs(profile.roles or {}) do
                gear[role] = { class = profile.class, level = profile.level }
            end
            if next(gear) then table.insert(list, { key = name, name = name, gear = gear }) end
        end
    end
    table.sort(list, function(a, b) return a.name < b.name end)
    return list
end

-- (pure) the character to send an entry to: key, name, why; nil when none
function ns.SendTo(e, ctx)
    local lockbox = e.group == "lockbox" and e.place == "stay"
    if (e.place ~= "sell" and not lockbox) or e.yours or e.bound or e.quest or e.discard or (e.quality or 1) == 0 then return nil end
    local f = e.f
    local equipment = f and (f.classID == 2 or f.classID == 4)
    if equipment and e.check then return nil end
    local best, bestRank, bestWhy
    for _, o in ipairs(ctx.others or {}) do
        local rank, why
        for prof, set in pairs(o.mats or {}) do
            local use = set[e.itemID]
            local r = use == true and 2 or use == "later" and 1 or nil
            if r and (not rank or r > rank) then
                rank = r
                why = o.requested and (o.name .. " requested it for " .. prof .. ".")
                    or o.name .. (use == true and " uses it for " .. prof .. "."
                        or " needs it for " .. prof .. " recipes to learn.")
            end
        end
        local skill = f and f.classID == 9 and f.red and f.red.skill
        if skill and o.profs and o.profs[skill] then
            rank, why = 3, o.name .. " can learn it: " .. skill .. "."
        end
        -- only for their class (owner, 0.1.272), a lockbox for a rogue
        for _, token in ipairs(ns.CompleteClassRestriction(f) and f.classes or {}) do
            if o.class == token and not equipment then rank, why = 3, o.name .. "'s class is listed." end
        end
        local tags = ctx.gearTags and ctx.gearTags[e.itemID]
        local targetTags = ctx.gearTagsByChar and ctx.gearTagsByChar[o.key]
        targetTags = targetTags and targetTags[e.itemID]
        local required
        if (tags or targetTags) and equipment then
            if ctx.RequiredLevel then
                required = e.link and ctx.RequiredLevel(e.link)
            elseif f.reqLevelKnown then
                required = f.reqLevel
            end
        end
        if (tags or targetTags) and equipment and f.name and f.name ~= ""
            and type(required) == "number" then
            for role, request in pairs(o.gear or {}) do
                local tagged = (tags and tags[role]) or (targetTags and targetTags[role])
                if tagged and type(request.level) == "number" and required <= request.level then
                    for _, token in ipairs(ns.CompleteClassRestriction(f) and f.classes or {}) do
                        if token == request.class and (not rank or rank < 2) then
                            local context = o.requested and " requested gear tagged " or " matches gear tagged "
                            rank, why = 2, o.name .. context .. role .. "; check usability."
                        end
                    end
                end
            end
        end
        if lockbox and o.class == "ROGUE" then rank, why = 3, o.name .. " can pick the lock." end
        if rank and (not bestRank or rank > bestRank) then best, bestRank, bestWhy = o, rank, why end
    end
    if best then return best.key, best.name, bestWhy end
end

---------------------------------------------------------------------------
-- Reading the bags and the bank
---------------------------------------------------------------------------

-- one bag slot -> entry, or nil when it is empty
function ns.ReadEntry(bag, slot, info)
    info = info or C_Container.GetContainerItemInfo(bag, slot)
    if not (info and info.itemID) then return nil end
    local f = ns.Facts(info.itemID, info.hyperlink)
    local q = C_Container.GetContainerItemQuestInfo and C_Container.GetContainerItemQuestInfo(bag, slot)
    local e = {
        f = f, itemID = info.itemID, bag = bag, slot = slot, link = info.hyperlink, icon = info.iconFileID,
        count = info.stackCount or 1, quality = info.quality or f.quality or 1,
        bound = info.isBound and true or false, locked = info.isLocked and true or false,
        quest = f.classID == 12 or (q ~= nil and (q.isQuestItem or q.isActive or q.questID ~= nil)) or false,
        slots = f.slots,
    }
    if not e.quest and e.quality == 0 and ns.QuestInUse then
        e.quest = ns.QuestInUse(bag, slot, info.itemID, f.name) and true or false
    end
    return e
end

local function SlotGUID(bag, slot)
    return C_Item.GetItemGUID(ItemLocation:CreateFromBagAndSlot(bag, slot))
end

function ns.SlotIdentity(bag, slot)
    local info = C_Container.GetContainerItemInfo(bag, slot)
    if not info then return false end
    if not (info.itemID and type(info.stackCount) == "number" and info.stackCount > 0
        and type(info.hyperlink) == "string" and info.hyperlink ~= "") then return nil end
    if not (C_Item and C_Item.GetItemGUID and ItemLocation and ItemLocation.CreateFromBagAndSlot) then return nil end
    local ok, guid = pcall(SlotGUID, bag, slot)
    if not (ok and type(guid) == "string" and guid ~= "") then return nil end
    return { itemID = info.itemID, count = info.stackCount, link = info.hyperlink, guid = guid }
end

function ns.SameSlot(identity, bag, slot)
    local info = C_Container.GetContainerItemInfo(bag, slot)
    if identity == false then return info == nil end
    if not identity or not info or identity.itemID ~= info.itemID or identity.count ~= info.stackCount
        or identity.link ~= info.hyperlink then return false end
    if not (info.itemID and type(info.stackCount) == "number" and info.stackCount > 0
        and type(info.hyperlink) == "string" and info.hyperlink ~= "") then return false end
    if not (C_Item and C_Item.GetItemGUID and ItemLocation and ItemLocation.CreateFromBagAndSlot) then return false end
    local ok, guid = pcall(SlotGUID, bag, slot)
    return ok and type(guid) == "string" and guid ~= "" and identity.guid == guid
end

function ns.CursorEmpty()
    if not (GetCursorInfo and CursorHasItem) then return false end
    local ok, kind = pcall(GetCursorInfo)
    local checked, hasItem = pcall(CursorHasItem)
    if not ok or not checked or kind ~= nil or hasItem then return false end
    if C_Cursor and C_Cursor.GetCursorItem then
        local read, location = pcall(C_Cursor.GetCursorItem)
        if not read or location ~= nil then return false end
    end
    return true
end

function ns.CursorFromSlot(identity, bag, slot, replacement)
    if not (type(identity) == "table" and type(identity.guid) == "string" and identity.guid ~= ""
        and type(identity.count) == "number" and identity.count > 0
        and type(identity.link) == "string" and identity.link ~= ""
        and identity.itemID and GetCursorInfo and C_Cursor and C_Cursor.GetCursorItem) then return false end
    local ok, kind, id, link = pcall(GetCursorInfo)
    if not ok or kind ~= "item" or id ~= identity.itemID or link ~= identity.link then return false end
    local read, location = pcall(C_Cursor.GetCursorItem)
    if not read or not location then return false end
    local located, matches = pcall(function()
        if not (location.IsBagAndSlot and location.GetBagAndSlot and location:IsBagAndSlot()) then return false end
        local sourceBag, sourceSlot = location:GetBagAndSlot()
        return sourceBag == bag and sourceSlot == slot
    end)
    if not located or not matches then return false end
    local info = C_Container.GetContainerItemInfo(bag, slot)
    return info == nil or (info.isLocked and ns.SameSlot(identity, bag, slot))
        or (replacement and ns.SameSlot(replacement, bag, slot)) or false
end

function ns.CarriedBags()
    local list = {}
    for bag = 0, (NUM_BAG_SLOTS or 4) do table.insert(list, bag) end
    local reagent = (Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag) or 5
    if (C_Container.GetContainerNumSlots(reagent) or 0) > 0 then table.insert(list, reagent) end
    return list
end

function ns.BankOpen()
    return _G.BankFrame ~= nil and _G.BankFrame:IsShown()
end

-- what was in your bank the last time it was open: your own per character, the warband bank shared
local KEPT = { "itemID", "bag", "slot", "link", "icon", "count", "quality", "bound", "quest" }

local function CompleteBankItem(info)
    return info and type(info.itemID) == "number" and info.itemID > 0
        and type(info.stackCount) == "number" and info.stackCount > 0
        and type(info.hyperlink) == "string" and info.hyperlink ~= ""
end

-- and its shape (db.bankTabs: the bags in order, their sizes, the bag slots; the bank view draws it)
local function BankStores()
    local db, types = ns.db, Enum and Enum.BankType or {}
    db.bank = db.bank or {}
    db.bankTabs = db.bankTabs or {}
    return {
        { type = types.Character, table = db.bank, key = ns.CharKey(), name = "char" },
        { type = types.Account, table = db, key = "warband", name = "warband" },
    }
end

-- the bag in one of the bank's bag slots (on Forever the bank's bags are items of a container of
-- their own, as the game's bank window reads them)
local function BankBag(bankType, index)
    local ok, icon, link = pcall(function()
        local bagIndex = Enum.BagIndex
        local container = bankType == Enum.BankType.Account and bagIndex.Accountbanktab or bagIndex.Characterbanktab
        local loc = ItemLocation:CreateFromBagAndSlot(container, index)
        if not C_Item.DoesItemExist(loc) then return end
        return C_Item.GetItemIcon(loc), C_Item.GetItemLink(loc)
    end)
    if ok then return icon, link end
end

function ns.RememberBank()
    if not (ns.db and ns.BankOpen() and ns.BankBags) then return end
    for _, store in ipairs(BankStores()) do
        local list, slots, tabs, readable = {}, 0, {}, true
        local bags, complete = {}, false
        if ns.CanViewBank(store.type) then bags, complete = ns.BankBags(store.type) end
        if not complete then readable = false end
        for i, bag in ipairs(readable and bags or {}) do
            local n = C_Container.GetContainerNumSlots(bag) or 0
            slots = slots + n
            local tab = { bag = bag, size = n }
            if i > 1 then tab.icon, tab.link = BankBag(store.type, i) end
            tabs[i] = tab
            for slot = 1, n do
                local info = C_Container.GetContainerItemInfo(bag, slot)
                local e = CompleteBankItem(info) and ns.ReadEntry(bag, slot, info)
                if e then
                    local rec = {}
                    for _, k in ipairs(KEPT) do rec[k] = e[k] end
                    table.insert(list, rec)
                elseif info then
                    readable = false
                end
            end
        end
        -- (no slots: that bank has no tabs, or is not readable now: keep what was seen)
        if readable and slots > 0 then
            store.table[store.key] = list
            local max = C_Bank and C_Bank.FetchMaxNumBankTabs and C_Bank.FetchMaxNumBankTabs(store.type)
            -- (what the next bank bag costs, for the remembered view)
            local nxt = C_Bank and C_Bank.FetchNextPurchasableBankTabData
                and C_Bank.FetchNextPurchasableBankTabData(store.type)
            ns.db.bankTabs[store.key] = { tabs = tabs, max = max, cost = nxt and nxt.tabCost }
            ns.NoteSeen("bank", store.key)
        end
    end
end

-- the bag in one of your bag slots (bags 1-4 and the reagent bag)
local function EquippedBag(bag)
    local ok, icon, link = pcall(function()
        local inv = C_Container.ContainerIDToInventoryID(bag)
        return GetInventoryItemTexture("player", inv), GetInventoryItemLink("player", inv)
    end)
    if ok then return icon, link end
end

-- your bags too, per character: the other characters' items in the bank view (BankView.lua), and
-- who you are (name, realm, class) for the list of characters
function ns.RememberBags()
    local db = ns.db
    if not db then return end
    local key, list, tabs = ns.CharKey(), {}, {}
    for _, bag in ipairs(ns.CarriedBags()) do
        local n = C_Container.GetContainerNumSlots(bag) or 0
        local tab = { bag = bag, size = n }
        if bag > 0 then tab.icon, tab.link = EquippedBag(bag) end
        table.insert(tabs, tab)
        for slot = 1, n do
            local e = ns.ReadEntry(bag, slot)
            if e then
                local rec = {}
                for _, k in ipairs(KEPT) do rec[k] = e[k] end
                table.insert(list, rec)
            end
        end
    end
    if #tabs == 0 or (tabs[1].size or 0) == 0 then return end
    db.bags, db.bagTabs, db.chars = db.bags or {}, db.bagTabs or {}, db.chars or {}
    db.bags[key] = list
    db.bagTabs[key] = { tabs = tabs, max = (NUM_BAG_SLOTS or 4) + 1 }
    ns.NoteSeen("bags", key)
    local _, class = UnitClass("player")
    -- (what you can mail them and what they can use: Send to, ns.SendTargets)
    local profs = {}
    for _, p in pairs(ns.Professions()) do
        if p.name then profs[p.name] = p.rank or 0 end
    end
    db.chars[key] = { name = ns.FullName(), short = (UnitName("player")), realm = GetRealmName(), class = class,
        faction = UnitFactionGroup and UnitFactionGroup("player") or nil, level = UnitLevel("player"), profs = profs }
end

-- your other characters whose items were ever seen: { key, name, realm, class }, by name
function ns.OtherCharacters()
    local db, me, list, seen = ns.db, ns.CharKey(), {}, {}
    if not db then return list end
    for _, store in ipairs({ db.bags or {}, db.bank or {} }) do
        for key in pairs(store) do
            if key ~= me and not seen[key] then
                seen[key] = true
                local c = db.chars and db.chars[key] or {}
                local name, realm = key:match("^(.-)%-(.*)$")
                table.insert(list, { key = key, name = c.name or name or key, realm = c.realm or realm, class = c.class,
                    level = c.level, faction = c.faction })
            end
        end
    end
    table.sort(list, function(a, b) return a.name < b.name end)
    return list
end

-- a remembered place as the bank window shows it: "bags" (a character's bags), "char" (their bank)
-- or "warband" -> { tabs = { {bag, size, icon, link} }, max = bag slots, items = { [bag] = { [slot]
-- = entry } } }, nil if never seen. key: the character (default: you). Seen before its shape was
-- kept: the bags it had items in, each as big as its last item
function ns.BankLayout(which, key)
    local db = ns.db
    if not db then return end
    key = key or ns.CharKey()
    local list, shape
    if which == "bags" then
        list, shape = db.bags and db.bags[key], db.bagTabs and db.bagTabs[key]
    elseif which == "warband" then
        list, shape = db.warband, db.bankTabs and db.bankTabs.warband
    else
        list, shape = db.bank and db.bank[key], db.bankTabs and db.bankTabs[key]
    end
    if not list then return end
    local items, tabs = {}, shape and shape.tabs
    for _, rec in ipairs(list) do
        items[rec.bag] = items[rec.bag] or {}
        items[rec.bag][rec.slot] = rec
    end
    if not tabs then
        tabs = {}
        for bag, slots in pairs(items) do
            local size = 0
            for slot in pairs(slots) do size = math.max(size, slot) end
            table.insert(tabs, { bag = bag, size = size })
        end
        table.sort(tabs, function(a, b) return a.bag < b.bag end)
    end
    return { tabs = tabs, max = shape and shape.max, items = items, cost = shape and shape.cost }
end

-- (owner, 0.1.421: "if the bags are changed by hand, none is marked") what the remembered bank of one
-- type holds, as one line: each item once, with how many of it lie there in all, by item number. Where
-- they lie is not in it, nor which tab, nor anything about your bags: loot, use and sales never change
-- it, only a move between your bags and the bank does (Bank.lua, ns.PackedNow). nil: never seen
function ns.BankSignature(bankType)
    if bankType == nil then return nil end
    for _, store in ipairs(BankStores()) do
        if store.type == bankType then
            local list = store.table[store.key]
            if not list then return nil end
            local totals, ids = {}, {}
            for _, rec in ipairs(list) do
                local id = rec.itemID
                if id then
                    if not totals[id] then
                        totals[id] = 0
                        ids[#ids + 1] = id
                    end
                    totals[id] = totals[id] + (rec.count or 1)
                end
            end
            table.sort(ids)
            local parts = {}
            for i, id in ipairs(ids) do parts[i] = id .. "x" .. totals[id] end
            return table.concat(parts, ",")
        end
    end
end

-- the remembered bank as entries, or nil when it was never seen
function ns.RememberedBank()
    local entries, seen = {}, false
    for _, store in ipairs(BankStores()) do
        local list = store.table[store.key]
        if list then seen = true end
        for _, rec in ipairs(list or {}) do
            local e = {}
            for _, k in ipairs(KEPT) do e[k] = rec[k] end
            e.f = ns.Facts(rec.itemID, rec.link)
            e.slots, e.locked = e.f.slots, false
            table.insert(entries, e)
        end
    end
    return seen and entries or nil
end

function ns.DecisionBank(overrides)
    local entries, seen, status = {}, {}, {}
    for _, store in ipairs(BankStores()) do
        local bags, complete = {}, false
        if ns.CanViewBank(store.type) then bags, complete = ns.BankBags(store.type) end
        local live = complete and not (#bags == 0 and store.table[store.key] ~= nil)
        local bank = {}
        if live then
            for _, bag in ipairs(bags) do
                if seen[bag] then live = false; break end
                seen[bag] = true
                for slot = 1, C_Container.GetContainerNumSlots(bag) do
                    local key = bag .. ":" .. slot
                    local entry = overrides and overrides[key]
                    local info
                    if entry == nil then
                        info = C_Container.GetContainerItemInfo(bag, slot)
                        if CompleteBankItem(info) then entry = ns.ReadEntry(bag, slot, info) end
                    end
                    if entry and type(entry.link) == "string" and entry.link ~= "" and entry.count > 0 then
                        entry.decisionBankType, entry.bankLive = store.type, true
                        table.insert(bank, entry)
                    elseif info then
                        live = false
                        break
                    end
                end
                if not live then break end
            end
        end
        if not live then
            bank = {}
            for _, rec in ipairs(store.table[store.key] or {}) do
                local e = {}
                for _, k in ipairs(KEPT) do e[k] = rec[k] end
                e.f = ns.Facts(rec.itemID, rec.link)
                e.slots, e.locked, e.decisionBankType = e.f.slots, false, store.type
                table.insert(bank, e)
            end
        end
        if store.type ~= nil then status[store.type] = live end
        for _, e in ipairs(bank) do table.insert(entries, e) end
    end
    return entries, status
end

function ns.DecisionEntries(overrides)
    local entries = {}
    for _, bag in ipairs(ns.CarriedBags()) do
        for slot = 1, (C_Container.GetContainerNumSlots(bag) or 0) do
            local key = bag .. ":" .. slot
            local entry = overrides and overrides[key]
            if entry == nil then
                local info = C_Container.GetContainerItemInfo(bag, slot)
                if info and not CompleteBankItem(info) then error("a carried item could not be read completely") end
                if info then entry = ns.ReadEntry(bag, slot, info) end
            end
            if entry then table.insert(entries, entry) end
        end
    end
    local bank, status = ns.DecisionBank(overrides)
    for _, entry in ipairs(bank) do table.insert(entries, entry) end
    return entries, status
end

-- every item of these bags (and of `extra`), decided together
function ns.Evaluate(bags, ctx, extra)
    local entries = {}
    for _, bag in ipairs(bags) do
        for slot = 1, (C_Container.GetContainerNumSlots(bag) or 0) do
            local e = ns.ReadEntry(bag, slot)
            if e then table.insert(entries, e) end
        end
    end
    for _, e in ipairs(extra or {}) do table.insert(entries, e) end
    return ns.Decide(entries, ctx or ns.Context())
end

-- (owner, 0.1.349) the carried bags' entries, decided with the bank as last seen (as the tooltips
-- and Pack Bags decide): the vendor's list, Make Room
function ns.EvaluateCarried()
    local carried = {}
    local bags = ns.CarriedBags()
    for _, b in ipairs(bags) do carried[b] = true end
    local list = {}
    for _, e in ipairs(ns.Evaluate(bags, nil, ns.DecisionBank())) do
        if e.bag and carried[e.bag] then table.insert(list, e) end
    end
    return list
end

-- what the Clean Up window says about the items in your bags: [itemID] = its entry
-- (owner, 0.1.285: a finished quest's item in the bank read "Leave where it is") the open bank too
function ns.QuestVerdicts()
    local set = {}
    if not ns.FindUnneeded then return set end
    local bags
    if ns.BankOpen and ns.BankOpen() and ns.BankBags then
        bags = {}
        for bag = 0, (NUM_BAG_SLOTS or 4) do table.insert(bags, bag) end
        local types = Enum and Enum.BankType or {}
        for _, t in ipairs({ types.Character, types.Account }) do
            for _, b in ipairs(ns.BankBags(t)) do table.insert(bags, b) end
        end
    end
    local ok, list = pcall(ns.FindUnneeded, bags)
    if not ok then return set end
    for _, u in ipairs(list) do
        set[u.itemID] = set[u.itemID] or u   -- the list has the surest first
    end
    return set
end

-- the ones it is sure you can throw away: [itemID] = true
function ns.DiscardSet()
    local set = {}
    for itemID, u in pairs(ns.QuestVerdicts()) do
        if u.confidence == "high" then set[itemID] = true end
    end
    return set
end

-- what the bags (and the open bank) decide, per "bag:slot", kept until something changes
local places, dirty, decided, discard = {}, true

-- (owner, 0.1.343: the tooltip said "one of your best" of a bandage Selling sold, the better ones
-- being in the bank) the bags are decided together with the bank, as Pack Bags decides them: the
-- open bank, else the bank as last seen
local function Rebuild()
    wipe(places)
    local bags = ns.CarriedBags()
    local carried, live = {}, {}
    for _, b in ipairs(bags) do carried[b], live[b] = true, true end
    local open = ns.BankOpen() and ns.BankBags
    local bank = ns.DecisionBank()
    if open then
        for _, e in ipairs(bank or {}) do if e.bankLive and e.bag then live[e.bag] = true end end
    end
    local verdicts = ns.QuestVerdicts()
    decided, discard = ns.Evaluate(bags, nil, bank), {}
    for itemID, verdict in pairs(verdicts) do
        if verdict.confidence == "high" then discard[itemID] = true end
    end
    for _, e in ipairs(decided) do
        if e.bag and live[e.bag] and (not e.decisionBankType or e.bankLive) then
            e.verdict = verdicts[e.itemID]
            e.discard = (e.verdict and e.verdict.confidence == "high") or nil
            if carried[e.bag] then
                e.active = (e.quest and not e.verdict and ns.QuestInUse and ns.QuestInUse(e.bag, e.slot, e.itemID, e.f.name)) or nil
            end
            local key = e.bag .. ":" .. e.slot
            if not places[key] then places[key] = e end
        end
    end
    dirty = false
end

-- Read-only shared view for displays that use the same bags-and-bank context as PlaceOf.
function ns.DecisionSnapshot()
    if dirty then Rebuild() end
    return decided, discard
end

function ns.PlaceOf(bag, slot)
    if dirty then Rebuild() end
    return places[bag .. ":" .. slot]
end

function ns.MarkDirty()
    dirty = true
end

-- "bags" | "bank" | "vendor" | "auction" | "stay" of a decided entry
function ns.PlaceKind(e)
    if e.place == "sell" then return e.sellTo == "ah" and "auction" or "vendor" end
    return e.place
end

function ns.PlaceKindText(kind)
    if kind == "stay" then return "Leave where it is" end
    return ns.PLACE_TEXT[kind] or kind
end

ns.PLACE_ICON = {
    bags = "Interface\\Icons\\INV_Misc_Bag_08",
    bank = "Interface\\Minimap\\Tracking\\Banker",
    vendor = "Interface\\MoneyFrame\\UI-GoldIcon",
    auction = "Interface\\Minimap\\Tracking\\Auctioneer",
    send = "Interface\\Icons\\INV_Letter_15",
}

---------------------------------------------------------------------------
-- Learning what your recipes need, when a profession window is open: the reagents of recipes that
-- still give skill points (and of the ones not learned yet)
---------------------------------------------------------------------------

-- is this recipe one for your camp: it makes a camp item, or sits in a camp category
local function CampRecipe(api, recipe, out)
    if out and (CAMP_KEEP[out] or (out >= CAMP_FIRST and out <= CAMP_LAST)) then return true end
    local category, depth = recipe and recipe.categoryID, 0
    while category and api.GetCategoryInfo and depth < 4 do
        local info = api.GetCategoryInfo(category)
        if not info then break end
        if info.name and info.name:lower():find("camp", 1, true) then return true end
        category, depth = info.parentCategoryID, depth + 1
    end
    return false
end

local function Remember(api, id, recipe, schematic, prof)
    local reagents = {}
    for _, s in ipairs(schematic and schematic.reagentSlotSchematics or {}) do
        for _, r in ipairs(s.reagents or {}) do
            if r.itemID then table.insert(reagents, r.itemID) end
        end
    end
    local out = schematic and schematic.outputItemID
    ns.db.recipes = ns.db.recipes or {}
    local key = ns.CharKey()
    ns.db.recipes[key] = ns.db.recipes[key] or {}
    ns.db.recipes[key][id] = { out = out, reagents = reagents, camp = CampRecipe(api, recipe, out) or nil, prof = prof }
end

-- a recipe just learned counts at once, the profession window closed or not
local function LearnedRecipe(id)
    local api = C_TradeSkillUI
    if not (id and api and api.GetRecipeSchematic) then return end
    Remember(api, id, api.GetRecipeInfo and api.GetRecipeInfo(id), api.GetRecipeSchematic(id, false))
end

local function ScanProfession()
    local api = C_TradeSkillUI
    if not (api and api.GetRecipeInfo and api.GetRecipeSchematic and api.GetBaseProfessionInfo) then return end
    if (api.IsTradeSkillLinked and api.IsTradeSkillLinked()) or (api.IsTradeSkillGuild and api.IsTradeSkillGuild())
        or (api.IsNPCCrafting and api.IsNPCCrafting()) then
        return
    end
    local info = api.GetBaseProfessionInfo()
    local name = info and info.professionName
    if not name or name == "" then return end
    local ids = (api.GetAllRecipeIDs and api.GetAllRecipeIDs()) or (api.GetFilteredRecipeIDs and api.GetFilteredRecipeIDs()) or {}
    local trivial = Enum and Enum.TradeskillRelativeDifficulty and Enum.TradeskillRelativeDifficulty.Trivial
    local set = {}
    for _, id in ipairs(ids) do
        local recipe = api.GetRecipeInfo(id)
        if recipe and recipe.learned then Remember(api, id, recipe, api.GetRecipeSchematic(id, false), name) end
        -- true = you can craft with it for skill (not grey); "later" = a recipe not learned yet
        local use = recipe and (not recipe.learned and "later" or recipe.relativeDifficulty ~= trivial)
        if use then
            local schematic = api.GetRecipeSchematic(id, false)
            for _, s in ipairs(schematic and schematic.reagentSlotSchematics or {}) do
                for _, r in ipairs(s.reagents or {}) do
                    if r.itemID and set[r.itemID] ~= true then set[r.itemID] = use end
                end
            end
        end
    end
    if #ids == 0 then return end
    local key = ns.CharKey()
    ns.db.profMats[key] = ns.db.profMats[key] or {}
    ns.db.profMats[key][name] = set
    ns.NoteSeen("professions", key, name)
    ns.Fire("rulesChanged")
end

-- has every profession you have that uses materials been looked at once?
-- the professions you have that use materials and whose window was never looked at: their names
function ns.ProfessionsUnscanned()
    local scanned, list = ns.db.profMats[ns.CharKey()] or {}, {}
    for id, p in pairs(ns.Professions()) do
        if id ~= PROF.FISHING and id ~= PROF.HERBALISM and id ~= PROF.MINING and id ~= PROF.SKINNING
            and not scanned[p.name] then
            table.insert(list, p.name or tostring(id))
        end
    end
    table.sort(list)
    return list
end

function ns.ProfessionsScanned()
    return #ns.ProfessionsUnscanned() == 0
end

---------------------------------------------------------------------------
-- Keeping it fresh
---------------------------------------------------------------------------

local events = CreateFrame("Frame")
for _, event in ipairs({ "BAG_UPDATE", "BAG_UPDATE_DELAYED", "ITEM_LOCK_CHANGED", "PLAYER_LEVEL_UP", "SKILL_LINES_CHANGED", "NEW_RECIPE_LEARNED",
    "ZONE_CHANGED_NEW_AREA",
    "LEARNED_SPELL_IN_TAB", "PLAYER_EQUIPMENT_CHANGED", "BANKFRAME_OPENED", "BANKFRAME_CLOSED",
    "PLAYERBANKSLOTS_CHANGED", "QUEST_LOG_UPDATE", "QUEST_ACCEPTED", "QUEST_REMOVED", "QUEST_TURNED_IN", "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "GET_ITEM_INFO_RECEIVED", "ITEM_DATA_LOAD_RESULT", "PLAYER_MONEY" }) do
    pcall(events.RegisterEvent, events, event)
end
local scanQueued, refreshQueued, bagsChanged, bankOpened = false, false, true, false
local questSeen
events:SetScript("OnEvent", function(self, event, arg1)
    if event == "PLAYER_EQUIPMENT_CHANGED" or event == "PLAYER_LEVEL_UP"
        or event == "GET_ITEM_INFO_RECEIVED" or event == "ITEM_DATA_LOAD_RESULT" then ns.ForgetGearComparisons() end
    if event == "BAG_UPDATE" or event == "ITEM_LOCK_CHANGED" then
        dirty = true   -- the game redraws its buttons now; the refresh follows the delayed event
        return
    end
    if event == "TRADE_SKILL_SHOW" or event == "TRADE_SKILL_LIST_UPDATE" then
        if scanQueued then return end
        scanQueued = true
        C_Timer.After(0.5, function()
            scanQueued = false
            pcall(ScanProfession)
        end)
        return
    end
    if event == "QUEST_LOG_UPDATE" then
        local current = ns.QuestFingerprint()
        if current and current == questSeen then return end
        questSeen = current
        ns.ForgetQuestLog()
    elseif event == "QUEST_ACCEPTED" or event == "QUEST_REMOVED" or event == "QUEST_TURNED_IN" then
        questSeen = nil
        ns.ForgetQuestLog()
    end
    if event == "NEW_RECIPE_LEARNED" then pcall(LearnedRecipe, arg1) end
    if event == "PLAYER_MONEY" then
        -- the auction house's bar moves with your money: only a change of a tenth counts
        local now = GetMoney and GetMoney() or 0
        if math.abs(now - moneySeen) <= moneySeen * 0.1 then return end
    end
    if event == "PLAYER_LEVEL_UP" or event == "SKILL_LINES_CHANGED" or event == "NEW_RECIPE_LEARNED"
        or event == "LEARNED_SPELL_IN_TAB" or event == "GET_ITEM_INFO_RECEIVED" or event == "ITEM_DATA_LOAD_RESULT" then
        ns.ForgetFacts()
    end
    if event == "BANKFRAME_OPENED" then bankOpened = true end
    if event == "BAG_UPDATE_DELAYED" or event == "PLAYERBANKSLOTS_CHANGED" then ns.RememberBank() end
    if event == "BAG_UPDATE_DELAYED" then bagsChanged = true end
    dirty = true
    if refreshQueued then return end
    refreshQueued = true
    C_Timer.After(0.2, function()
        refreshQueued = false
        if bankOpened then
            bankOpened = false
            ns.RememberBank()   -- newly opened bank tabs can become readable later
        end
        if bagsChanged then
            bagsChanged = false
            ns.RememberBags()
        end
        ns.Fire("placesChanged")
    end)
end)

ns.On("rulesChanged", function()
    dirty = true
    ns.Fire("placesChanged")
end)

ns.On("loaded", function()
    local db = ns.db
    db.profMats = db.profMats or {} -- [Name-Realm][profession name] = { [itemID] = true }
    db.loadout = db.loadout or {}
    for _, l in ipairs(ns.LOADOUTS) do
        db.loadout[l.key] = db.loadout[l.key] or {}
        if db.loadout[l.key].free == nil then db.loadout[l.key].free = FREE[l.key] end
    end
end)

---------------------------------------------------------------------------
-- One tooltip line for items Bag Buddy would bank, sell or throw away
---------------------------------------------------------------------------

local PLACE_COLOR = { bags = "ff40ff40", bank = "ffffd100", sell = "ffff8040", stay = "ff9d9d9d", send = "ff66ccff" }

-- why a quest item can go, in words
local function QuestWhy(u)
    local name = u.quest and u.quest.name
    if name and u.state == "done" then return "Quest already done: " .. name .. "." end
    if name and u.state == "notinlog" then return "Quest not in your log: " .. name .. "." end
    return u.reason or ""
end

-- money the way the game writes its "Sell Price" line (coin icons)
local function MoneyText(money)
    if MoneyFormatterUtil and MoneyFormatterUtil.FormatMoney and _G.GameTooltipMoneyFormat then
        local ok, text = pcall(MoneyFormatterUtil.FormatMoney, money, _G.GameTooltipMoneyFormat)
        if ok and text then return text end
    end
    return ns.Money(money)
end

-- owner: our own two lines in place of the game's "Sell Price:", the name on the left and the money on
-- the right: "Vendor" (what a vendor pays) and "Auction" (what you get after the auction
-- house's 5% cut, when there is an auction price), for the whole stack like the game's line ("x5";
-- with Shift for one item). Returns { { label, money } }
function ns.PriceLines(itemID, count)
    if not itemID then return {} end
    local unit = ns.AHPrice and ns.AHPrice(itemID)
    local n = (count and count > 1) and count or 1
    local suffix = (n > 1 and (" |cff66ccffx" .. n .. "|r") or "") .. ":"
    local lines = {}
    local vendor = C_Item and C_Item.GetItemInfo and select(11, C_Item.GetItemInfo(itemID))
    if vendor and vendor > 0 then table.insert(lines, { "Vendor" .. suffix, vendor * n }) end
    if unit then table.insert(lines, { "Auction" .. suffix, math.floor(unit * n * AH_CUT + 0.5) }) end
    return lines
end

-- (owner, 0.1.333: "Vendor:" came out small) a tooltip's lines keep the font another tooltip left on
-- them: ours from line `from` on get the tooltip's own
local function EvenFont(tooltip, from)
    local name, font = tooltip.GetName and tooltip:GetName(), _G.GameTooltipText
    if not (name and font) then return end
    for i = from, (tonumber((tooltip:NumLines())) or 0) do
        for _, side in ipairs({ "TextLeft", "TextRight" }) do
            local line = _G[name .. side .. i]
            if line and line.SetFontObject then line:SetFontObject(font) end
        end
    end
end

local function AddPrices(tooltip, itemID, count)
    if IsShiftKeyDown and IsShiftKeyDown() then count = 1 end   -- (owner: Shift for one item)
    local from = (tonumber((tooltip:NumLines())) or 0) + 1
    for _, line in ipairs(ns.PriceLines(itemID, count)) do
        tooltip:AddDoubleLine(line[1], MoneyText(line[2]), 1, 1, 1, 1, 1, 1)
    end
    EvenFont(tooltip, from)
end

-- the game's "Sell Price:" line is left out where ours say it (true = leave it out)
function ns.HideSellPrice(tooltip)
    if not (ns.db and tooltip == GameTooltip and ns.ShowAHPrice()) then return false end
    local data = tooltip.GetPrimaryTooltipData and tooltip:GetPrimaryTooltipData()
    local lines = data and ns.PriceLines(data.id)
    return lines ~= nil and lines[1] ~= nil and lines[1][1]:find("^Vendor") ~= nil   -- (ours says it)
end

-- "Bag Buddy: Sell to vendor - why": one reason stays on that line; several go under it, one
-- bullet each (the reasons are sentences: Decide adds the price one to the rule's)
function ns.ReasonLines(reason)
    local lines = {}
    for line in ((reason or ""):gsub("([%.!%?])%s+", "%1\n")):gmatch("[^\n]+") do
        table.insert(lines, line)
    end
    return lines
end

-- "Bag Buddy: what to do", then the reasons under it, one bullet each (owner: always, even one)
local function AddVerdict(tooltip, what, reason)
    local from = (tonumber((tooltip:NumLines())) or 0) + 1
    tooltip:AddLine("|cff66ccffBag Buddy:|r " .. what, 1, 1, 1, true)
    for _, line in ipairs(ns.ReasonLines(reason)) do tooltip:AddLine("  \226\128\162 " .. line, 1, 1, 1, true) end
    EvenFont(tooltip, from)
end

local function OnItemTooltip(tooltip, data)
    if not ns.db or tooltip ~= GameTooltip then return end
    local owner = tooltip:GetOwner()
    local bag, slot
    if owner and owner.GetBankTabID and owner.GetContainerSlotID then
        bag, slot = owner:GetBankTabID(), owner:GetContainerSlotID()
    elseif owner and owner.GetBagID and owner.GetID then
        bag, slot = owner:GetBagID(), owner:GetID()
    end
    local count, info = 1, nil
    if bag and slot then
        info = C_Container.GetContainerItemInfo(bag, slot)
        count = info and info.stackCount or 1
    end
    if ns.ShowAHPrice() then AddPrices(tooltip, data and data.id, count) end
    if not ns.Full() then return end
    if ns.db.showTooltip then
        -- every item of yours gets one: in the bags, the bank, and the remembered bank (BankView.lua)
        local e = owner and owner.bagBuddyVerdict
        if not e and bag and slot then e = ns.PlaceOf(bag, slot) end
        if e and e.verdict then
            local what = e.discard and "|cffff4040Throw away|r" or "|cffff9a3cMaybe not needed|r"
            AddVerdict(tooltip, what, QuestWhy(e.verdict))
        elseif e then
            local where = e.place == "sell" and (e.sellTo == "ah" and ns.PLACE_TEXT.auction or ns.PLACE_TEXT.vendor)
                or e.place == "send" and ("Send to " .. (e.sendName or "?"))
                or ns.PLACE_TEXT[e.place]
            AddVerdict(tooltip, "|c" .. (PLACE_COLOR[e.place] or "ffffffff") .. where .. "|r", e.reason)
        end
    end
    -- (owner, 0.1.366) the item's stats last, after Bag Buddy's verdict (0.1.409: they have their own
    -- switch, ns.AddItemStats asks it, and do not wait for the advice)
    if info and info.itemID == (data and data.id) and info.hyperlink then
        for _, carriedBag in ipairs(ns.CarriedBags()) do
            if bag == carriedBag then
                local from = (tonumber((tooltip:NumLines())) or 0) + 1
                ns.AddItemStats(tooltip, info.hyperlink)
                EvenFont(tooltip, from)
                break
            end
        end
    end
end

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, OnItemTooltip)
    local types = Enum.TooltipDataLineType
    if TooltipDataProcessor.AddLinePreCall and types and types.SellPrice then
        TooltipDataProcessor.AddLinePreCall(types.SellPrice, ns.HideSellPrice)
    end
end

-- Shift pressed or let go over an item: the tooltip again, the whole stack or one item
local shift = CreateFrame("Frame")
shift:RegisterEvent("MODIFIER_STATE_CHANGED")
shift:SetScript("OnEvent", function(_, _, key)
    if not (key == "LSHIFT" or key == "RSHIFT") then return end
    if GameTooltip and GameTooltip:IsShown() and GameTooltip.RefreshData and ns.db and ns.ShowAHPrice() then
        pcall(GameTooltip.RefreshData, GameTooltip)
    end
end)
