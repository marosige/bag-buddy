--[[
Bag Buddy - gear: what a weapon or a piece of armor is good for, and whether it is better than yours.

Three steps, each a function of its own:
  ns.GearStats    the stats, read from the item's own tooltip with the client's own texts (any language)
  ns.GearRoles    the roles they suit: tank, healer, caster, melee, ranged damage; one item can suit several
  ns.CompareGear  against the best you own for that role in the same place, worn or not: a druid's bear gear in the
                  bank is what a tank's helmet is held against, not the cat gear worn

Only a rough direction, on purpose: no score is shown, and "better" or "worse" is said only when it is so whichever way
you look at it (all for the role's main job, or health as well). Everything else is "your call", with the differences.
What Bag Buddy cannot weigh (a proc, a use effect, a set) never makes your item better or worse by itself.
Nothing here moves or sells anything: only a filter you put on a list does (Filters.lua).
]]

local ADDON, ns = ...

ns.GEAR_ROLES = {
    { key = "tank", label = "Tank", short = "Tank", gear = "Tank gear", icon = "INV_Shield_06",
      main = "toughness", second = "threat" },
    { key = "healer", label = "Healer", short = "Healer", gear = "Healer gear", icon = "Spell_Holy_FlashHeal",
      main = "healing", second = "health" },
    { key = "caster", label = "Caster damage", short = "Caster", gear = "Caster gear", icon = "Spell_Fire_FlameBolt",
      main = "damage", second = "health" },
    { key = "melee", label = "Melee damage", short = "Melee", gear = "Melee gear", icon = "INV_Sword_27",
      main = "damage", second = "health" },
    { key = "ranged", label = "Ranged damage", short = "Ranged", gear = "Ranged gear", icon = "INV_Weapon_Bow_07",
      main = "damage", second = "health" },
}
ns.GEAR_ROLE = {}
for _, r in ipairs(ns.GEAR_ROLES) do ns.GEAR_ROLE[r.key] = r end

function ns.ProfileRoles(key)
    return ns.db.profileRoles and ns.db.profileRoles[key] or {}
end

function ns.FriendGearProfile(name, owner)
    local profiles = ns.db.friendProfiles and ns.db.friendProfiles[owner or ns.CharKey()]
    return profiles and profiles[name]
end

function ns.SetFriendGearProfile(name, field, value, owner)
    if type(name) ~= "string" or name == "" or (ns.db.chars and ns.db.chars[name]) then return false end
    if field == "class" then
        local valid = false
        for _, token in ipairs(ns.CLASS_TOKENS) do if token == value then valid = true break end end
        if not valid then return false end
    elseif field == "level" then
        if type(value) ~= "number" or value % 1 ~= 0 or value < 1 or value > 999 then return false end
    else
        return false
    end
    ns.db.friendProfiles = ns.db.friendProfiles or {}
    local key = owner or ns.CharKey()
    ns.db.friendProfiles[key] = ns.db.friendProfiles[key] or {}
    local profiles = ns.db.friendProfiles[key]
    profiles[name] = profiles[name] or { roles = {} }
    profiles[name][field] = value
    ns.Fire("rulesChanged")
    return true
end

function ns.SetFriendGearRole(name, role, on, owner)
    local profile = ns.FriendGearProfile(name, owner)
    local valid = false
    for _, r in ipairs(ns.GEAR_ROLES) do if r.key == role then valid = true break end end
    if not valid or not profile then return end
    profile.roles[role] = on and true or nil
    ns.Fire("rulesChanged")
end

function ns.ForgetFriendGearProfile(name, owner)
    local profiles = ns.db.friendProfiles and ns.db.friendProfiles[owner or ns.CharKey()]
    if profiles and profiles[name] then profiles[name] = nil ns.Fire("rulesChanged") end
end

function ns.SetProfileRole(key, role, on)
    local valid = false
    for _, r in ipairs(ns.GEAR_ROLES) do if r.key == role then valid = true break end end
    if not valid or not key or not (ns.db.chars and ns.db.chars[key]) then return end
    ns.db.profileRoles = ns.db.profileRoles or {}
    ns.db.profileRoles[key] = ns.db.profileRoles[key] or {}
    ns.db.profileRoles[key][role] = on and true or nil
    if not next(ns.db.profileRoles[key]) then ns.db.profileRoles[key] = nil end
    ns.Fire("rulesChanged")
end

function ns.GearRoleTags(itemID, key)
    local byCharacter = ns.db.gearRoles and ns.db.gearRoles[key or ns.CharKey()]
    return byCharacter and byCharacter[itemID] or {}
end

function ns.SetGearRoleTag(itemID, role, on, key)
    local valid = false
    for _, r in ipairs(ns.GEAR_ROLES) do if r.key == role then valid = true break end end
    if not valid or type(itemID) ~= "number" then return end
    key = key or ns.CharKey()
    ns.db.gearRoles = ns.db.gearRoles or {}
    ns.db.gearRoles[key] = ns.db.gearRoles[key] or {}
    local byItem = ns.db.gearRoles[key]
    byItem[itemID] = byItem[itemID] or {}
    byItem[itemID][role] = on and true or nil
    if not next(byItem[itemID]) then byItem[itemID] = nil end
    ns.Fire("rulesChanged")
end

---------------------------------------------------------------------------
-- The roles you play
---------------------------------------------------------------------------

-- what each class can play on Forever (a survival hunter fights in melee); your own pick goes before it
local CLASS_ROLES = {
    WARRIOR = { melee = true, tank = true }, PALADIN = { healer = true, tank = true, melee = true },
    HUNTER = { ranged = true, melee = true }, ROGUE = { melee = true }, PRIEST = { healer = true, caster = true },
    SHAMAN = { caster = true, healer = true, melee = true }, MAGE = { caster = true }, WARLOCK = { caster = true },
    DRUID = { tank = true, healer = true, caster = true, melee = true },
}
ns.CLASS_ROLES = CLASS_ROLES

-- { [role] = true } of a character: the ones ticked for it, else all its class can play; the second result: ticked
function ns.PlayedRoles(key, class)
    local own = ns.ProfileRoles(key)
    if next(own) then return own, true end
    return CLASS_ROLES[class or ""] or {}, false
end

-- a tick on your own character: the first change starts from what the class can play, and at least one role stays
function ns.TogglePlayedRole(role)
    local key = ns.CharKey()
    local _, class = UnitClass("player")
    local now, own = ns.PlayedRoles(key, class)
    if not ns.GEAR_ROLE[role] or not (ns.db.chars and ns.db.chars[key]) then return false end
    local roles, left = {}, 0
    for r in pairs(now) do roles[r] = true end
    roles[role] = not roles[role] or nil
    for _ in pairs(roles) do left = left + 1 end
    if left == 0 then return false end
    -- (exactly what the class can play is no pick)
    local same = true
    for _, r in ipairs(ns.GEAR_ROLES) do
        if (roles[r.key] or false) ~= ((CLASS_ROLES[class] or {})[r.key] or false) then same = false end
    end
    ns.db.profileRoles = ns.db.profileRoles or {}
    ns.db.profileRoles[key] = not same and roles or nil
    ns.Fire("rulesChanged")
    return true
end

---------------------------------------------------------------------------
-- The stats: the lines of the item's tooltip, by the client's own texts
---------------------------------------------------------------------------

local SCHOOLS = { "ARCANE", "FIRE", "FROST", "HOLY", "NATURE", "SHADOW" }

-- name: the game's word for it (a global string), its English; unit "%" = a share, which is worth less rating the lower
-- your level is
local STAT, ORDER = {}, {}
local function Stat(key, global, english, unit)
    STAT[key] = { key = key, global = global, english = english, unit = unit }
    table.insert(ORDER, key)
end
Stat("dps", nil, "damage per second")
Stat("armor", "ARMOR", "Armor")
Stat("shield", "BLOCK", "Block")
Stat("str", "ITEM_MOD_STRENGTH_SHORT", "Strength")
Stat("agi", "ITEM_MOD_AGILITY_SHORT", "Agility")
Stat("sta", "ITEM_MOD_STAMINA_SHORT", "Stamina")
Stat("int", "ITEM_MOD_INTELLECT_SHORT", "Intellect")
Stat("spi", "ITEM_MOD_SPIRIT_SHORT", "Spirit")
Stat("ap", "ITEM_MOD_ATTACK_POWER_SHORT", "Attack Power")
Stat("rap", "ITEM_MOD_RANGED_ATTACK_POWER_SHORT", "Ranged Attack Power")
Stat("sp", "ITEM_MOD_SPELL_POWER_SHORT", "Spell Power")
Stat("sdmg", "ITEM_MOD_SPELL_DAMAGE_DONE_SHORT", "Spell Damage")
Stat("heal", "ITEM_MOD_SPELL_HEALING_DONE_SHORT", "Spell Healing")
for _, school in ipairs(SCHOOLS) do
    Stat("d" .. school, "ITEM_MOD_" .. school .. "_DAMAGE_DONE_SHORT", school:sub(1, 1) .. school:sub(2):lower() .. " Damage")
end
Stat("crit", "ITEM_MOD_CRIT_RATING_SHORT", "Critical Strike", "%")
Stat("hit", "ITEM_MOD_HIT_RATING_SHORT", "Hit", "%")
Stat("haste", "ITEM_MOD_HASTE_RATING_SHORT", "Haste", "%")
Stat("expertise", "ITEM_MOD_EXPERTISE_RATING_SHORT", "Expertise", "%")
Stat("mp5", "ITEM_MOD_POWER_REGEN0_SHORT", "Mana Per 5 Sec.")
Stat("hp5", "ITEM_MOD_HEALTH_REGEN_SHORT", "Health Per 5 Sec.")
Stat("def", "ITEM_MOD_DEFENSE_SKILL_RATING_SHORT", "Defense")
Stat("dodge", "ITEM_MOD_DODGE_RATING_SHORT", "Dodge", "%")
Stat("parry", "ITEM_MOD_PARRY_RATING_SHORT", "Parry", "%")
Stat("block", "ITEM_MOD_BLOCK_RATING_SHORT", "Block", "%")
Stat("blockv", "ITEM_MOD_BLOCK_VALUE_SHORT", "Block Value")
Stat("wdmg", nil, "Weapon Damage")
Stat("pen", "ITEM_MOD_SPELL_PENETRATION_SHORT", "Spell Piercing")
Stat("arp", "ITEM_MOD_ARMOR_PENETRATION_RATING_SHORT", "Armor Piercing")
Stat("res", nil, "Resistance")
Stat("skill", nil, "Weapon Skill")

ns.GEAR_STATS = ORDER

local PREFIX = "TOOLTIP_ITEM_STAT_"
-- { the stats its numbers are, the global string, its English }: the first that fits a line is the one
local LINES = {
    { { "armor" }, "ARMOR_TEMPLATE", "%s Armor" },
    -- (green "+31 Armor": the same armor, on top)
    { { "armor" }, PREFIX .. "ARMOR_INCREASE", "+%1$d Armor" },
    { { "dps" }, "DPS_TEMPLATE", "(%s damage per second)", point = true },
    { { "shield" }, "SHIELD_BLOCK_TEMPLATE", "%s Block" },
    { { "ap" }, PREFIX .. "ATTACK_POWER_INCREASE", "Equip: +%1$d Attack Power." },
    { { "rap" }, PREFIX .. "RANGED_ATTACK_POWER_INCREASE", "Equip: +%1$d Ranged Attack Power." },
    { { "sp" }, PREFIX .. "SPELL_POWER_INCREASE",
        "Equip: Increases damage and healing done by magical spells and effects by up to %1$d." },
    { { "heal", "sdmg" }, PREFIX .. "SPELL_HEALING_INCREASE_DAMAGE_INCREASE",
        "Equip: Increases healing done by up to %1$d and damage done by up to %2$d for all magical spells and effects." },
    { { "heal" }, PREFIX .. "SPELL_HEALING_INCREASE", "Equip: Increases healing done by magical spells and effects by up to %1$d." },
    { { "sdmg" }, PREFIX .. "SPELL_DAMAGE_INCREASE", "Equip: Increases damage done by magical spells and effects by up to %1$d." },
    { { "crit" }, PREFIX .. "CRIT_PERCENT_INCREASE", "Equip: Improves your chance to get a critical strike by %1$.1f%%." },
    { { "hit" }, PREFIX .. "HIT_PERCENT_INCREASE", "Equip: Improves your chance to hit by %1$.1f%%." },
    { { "haste" }, PREFIX .. "HASTE_PCT_INCREASE", "Equip: Increases your attack speed and casting speed by %1$.1f%%." },
    { { "expertise" }, PREFIX .. "EXPERTISE_PCT_INCREASE", "Equip: Reduces chance to be Dodged or Parried by %1$.1f%%." },
    { { "mp5" }, PREFIX .. "MANA_REGEN_INCREASE", "Equip: Restores %1$d Mana per 5 sec." },
    { { "mp5" }, "ITEM_MOD_MANA_REGENERATION", "Restores %s mana per 5 sec." },
    { { "hp5" }, PREFIX .. "HEALTH_REGEN_INCREASE", "Equip: Restores %1$d Health per 5 sec." },
    { { "hp5" }, "ITEM_MOD_HEALTH_REGENERATION", "Restores %s health per 5 sec." },
    { { "def" }, PREFIX .. "DEFENSE_INCREASE", "Equip: Increased Defense +%1$d." },
    { { "dodge" }, PREFIX .. "DODGE_PCT_INCREASE", "Equip: Increases your chance to Dodge an attack by %1$.1f%%." },
    { { "parry" }, PREFIX .. "PARRY_PCT_INCREASE", "Equip: Increases your chance to Parry an attack by %1$.1f%%." },
    { { "block" }, PREFIX .. "BLOCK_CHANCE_INCREASE",
        "Equip: Increases your chance to Block attacks with a shield by %1$.1f%%." },
    { { "blockv" }, PREFIX .. "BLOCK_VALUE_INCREASE", "Equip: Increases the Block Value of your shield by %1$d." },
    { { "wdmg" }, PREFIX .. "WEAPON_DAMAGE_INCREASE", "Equip: +%1$d Weapon Damage." },
    { { "pen" }, PREFIX .. "SPELL_PENETRATION_INCREASE", "Equip: Your spells pierce %1$d Magical Resistance." },
    { { "arp" }, PREFIX .. "ARMOR_PENETRATION_INCREASE", "Equip: Your attacks pierce up to %1$d Armor." },
    { { "resall" }, PREFIX .. "SPELL_RESISTANCE_ALL_SCHOOLS_INCREASE", "+%1$d to All Resistances" },
    { { "res" }, "ITEM_RESIST_SINGLE", "%c%d %s Resistance" },
}
for _, key in ipairs({ "str", "agi", "sta", "int", "spi" }) do
    local long = STAT[key].global:gsub("_SHORT$", "")
    table.insert(LINES, { { key }, long, "%c%s " .. STAT[key].english })
end
for _, school in ipairs(SCHOOLS) do
    local name = school:sub(1, 1) .. school:sub(2):lower()
    table.insert(LINES, { { "d" .. school }, PREFIX .. school .. "_DAMAGE_INCREASE",
        "Equip: Increases damage done by " .. name .. " spells and effects by up to %1$d." })
    table.insert(LINES, { { "pen" }, PREFIX .. school .. "_PENETRATION_INCREASE",
        "Equip: Your spells pierce %1$d " .. name .. " Resistance." })
end
for _, skill in ipairs({ "AXES", "BOWS", "CROSSBOWS", "DAGGERS", "DUAL_WIELDING", "FIST_WEAPONS", "GUNS", "MACES", "POLEARMS",
    "STAVES", "SWORDS", "THROWN_WEAPONS", "TWO-HANDED_AXES", "TWO-HANDED_MACES", "TWO-HANDED_SWORDS", "WANDS" }) do
    local name = skill:lower():gsub("_", " "):gsub("(%a)(%a*)", function(a, b) return a:upper() .. b end)
    table.insert(LINES, { { "skill" }, PREFIX .. "SKILL_" .. skill .. "_INCREASE", "Equip: Increased " .. name .. " +%1$d." })
end
-- read, but nothing to weigh: more damage against one kind of creature, a weapon's second damage (it is in its damage per
-- second), a profession's skill
local KNOWN = { { "PLUS_DAMAGE_TEMPLATE", "+ %s - %s Damage" }, { "PLUS_DAMAGE_TEMPLATE_WITH_SCHOOL", "+%s - %s %s Damage" } }
for _, kind in ipairs({ "BEAST", "DEMON", "DRAGONKIN", "ELEMENTAL", "GIANT", "HUMANOID", "MECHANICAL", "UNDEAD" }) do
    local many = ({ DRAGONKIN = "Dragonkin", MECHANICAL = "Mechanical units", UNDEAD = "Undead" })[kind]
        or kind:sub(1, 1) .. kind:sub(2):lower() .. "s"
    table.insert(KNOWN, { PREFIX .. "AP_VS_" .. kind .. "_INCREASE", "Equip: +%1$d Attack Power against " .. many .. "." })
    table.insert(KNOWN, { PREFIX .. "SD_VS_" .. kind .. "_INCREASE",
        "Equip: Increases damage done to " .. many .. " by magical spells and effects by up to %1$d." })
end
for _, prof in ipairs({ "ALCHEMY", "BLACKSMITHING", "COOKING", "ENCHANTING", "ENGINEERING", "FIRST_AID", "FISHING", "HERBALISM",
    "JEWELCRAFTING", "LEATHERWORKING", "MINING", "SKINNING", "TAILORING" }) do
    local name = prof:lower():gsub("_", " "):gsub("(%a)(%a*)", function(a, b) return a:upper() .. b end)
    table.insert(KNOWN, { PREFIX .. "SKILL_" .. prof .. "_INCREASE", "Equip: Increased " .. name .. " +%1$d." })
end

-- a text of the game with its numbers as captures: the pattern, and which value each capture is (by "%2$d" the second)
local function Compile(format)
    local out, order, at, nth = {}, {}, 1, 0
    local function Plain(text) table.insert(out, (text:lower():gsub("%p", "%%%0"))) end
    while true do
        local s, e, index, kind = format:find("%%(%d*)%$?[%d%.]*([%a%%])", at)
        if not s then break end
        Plain(format:sub(at, s - 1))
        if kind == "%" then
            table.insert(out, "%%")
        else
            nth = nth + 1
            table.insert(order, { value = tonumber(index) or nth, kind = kind })
            -- (%s is a number the client has already written, or a word)
            table.insert(out, kind == "c" and "([%+%-])" or kind == "s" and "(.-)" or "([%d%.,]+)")
        end
        at = e + 1
    end
    Plain(format:sub(at))
    return "^" .. table.concat(out) .. "$", order
end

-- "1,234" (a whole number) or "2.0" / "2,0" (with a decimal place, by the client's language)
local function Number(text, point)
    if not text:find("^[%d%.,]+$") then return nil end
    if not point then return tonumber((text:gsub("[%.,]", ""))) end
    local whole, part = text:match("^(.*)[%.,](%d+)$")
    if not whole then return tonumber(text) end
    return tonumber((whole:gsub("[%.,]", "")) .. "." .. part)
end

local patterns, triggers

local function Prepare()
    triggers = { equip = (ITEM_SPELL_TRIGGER_ONEQUIP or "Equip:"):lower(), use = (ITEM_SPELL_TRIGGER_ONUSE or "Use:"):lower(),
        proc = (ITEM_SPELL_TRIGGER_ONPROC or "Chance on hit:"):lower(),
        enchant = (ENCHANTED_TOOLTIP_LINE or "Enchanted: %s"):match("^[^%%]*"):lower(),
        random = (ITEM_RANDOM_ENCHANT or "<Random additional stats>"):lower(),
        loading = (RETRIEVING_ITEM_INFO or "Retrieving item information"):lower(),
        set = (ITEM_SET_BONUS or "Set: %s"):match("^[^%%]*"):lower(), setName = (Compile(ITEM_SET_NAME or "%s (%d/%d)")) }
    patterns = {}
    local function Bare(text)
        -- (a line is read with or without its "Equip:")
        if text:lower():find(triggers.equip, 1, true) == 1 then text = text:sub(#triggers.equip + 1) end
        return (text:gsub("^Equip:", ""):match("^%s*(.-)%s*$"))
    end
    local function Add(line, global, english)
        local seen
        for _, format in ipairs({ _G[global] or "", english }) do
            if type(format) == "string" and format ~= "" and format ~= seen then
                seen = format
                local pattern, order = Compile(Bare(format))
                table.insert(patterns, { pattern = pattern, order = order, stats = line, point = line and line.point
                    or format:find("%.1f") ~= nil })
            end
        end
    end
    for _, line in ipairs(LINES) do Add(line, line[2], line[3]) end
    for _, line in ipairs(KNOWN) do Add(nil, line[1], line[2]) end
end

-- one line: adds its stats to `into`. Returns whether it was understood
local function ReadLine(text, into)
    for _, p in ipairs(patterns) do
        local found = { text:match(p.pattern) }
        if found[1] then
            if not p.stats then return true end
            local values, sign, ok = {}, 1, true
            for i, o in ipairs(p.order) do
                if o.kind == "c" then sign = found[i] == "-" and -1 or 1
                else table.insert(values, { at = o.value, n = Number(found[i], p.point) }) end
            end
            table.sort(values, function(a, b) return a.at < b.at end)
            local keys = p.stats[1]
            for i in ipairs(keys) do if not (values[i] and values[i].n) then ok = false end end
            if ok then
                for i, key in ipairs(keys) do
                    -- (resistance: every school alike, "to all" counts for three)
                    local times = key == "resall" and 3 or 1
                    key = key == "resall" and "res" or key
                    into[key] = (into[key] or 0) + sign * times * values[i].n
                end
                return true
            end
        end
    end
    return false
end

-- (pure) the lines of an item's tooltip -> its stats: { [stat] = amount }, and what cannot be weighed: extra.special (a use,
-- a proc, an effect in words), extra.set, extra.random (its stats are not decided yet), extra.unread (not all there yet)
function ns.ReadGearLines(lines)
    if not patterns then Prepare() end
    local stats, extra = {}, {}
    for i, line in ipairs(lines) do
        local text = i > 1 and type(line.leftText) == "string" and line.leftText or ""
        text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[^:]*:", ""):gsub("|r", ""):gsub("|T.-|t", ""):gsub("|A.-|a", "")
            :gsub("\n.*", ""):match("^%s*(.-)%s*$"):lower()
        if text ~= "" then
            -- (from the set's name on: its pieces and what they give together)
            if text:find(triggers.setName) or text:find(triggers.set, 1, true) == 1 then extra.set = true break end
            -- (an effect the client is still fetching)
            if text == triggers.loading or text == triggers.equip then extra.unread = true end
            if text == triggers.random or text == "<random enchantment>" then
                extra.random = true
            elseif text:find(triggers.use, 1, true) == 1 or text:find(triggers.proc, 1, true) == 1 then
                extra.special = true
            elseif text:find(triggers.enchant, 1, true) ~= 1 then   -- (your enchant is not the item's)
                local equip = text:find(triggers.equip, 1, true) == 1
                if equip then text = text:sub(#triggers.equip + 1):match("^%s*(.-)%s*$") end
                if not ReadLine(text, stats) and (equip or text:find("^[%+%-]%s?%d")) then extra.special = true end
            end
        end
    end
    return stats, extra
end

function ns.ForgetGearTexts() patterns = nil end   -- (the smoke test: another language)

local WORN_LOC = { INVTYPE_HEAD = "head", INVTYPE_NECK = "neck", INVTYPE_SHOULDER = "shoulder", INVTYPE_CLOAK = "cloak",
    INVTYPE_CHEST = "chest", INVTYPE_ROBE = "chest", INVTYPE_WRIST = "wrist", INVTYPE_HAND = "hand", INVTYPE_WAIST = "waist",
    INVTYPE_LEGS = "legs", INVTYPE_FEET = "feet", INVTYPE_FINGER = "finger", INVTYPE_TRINKET = "trinket",
    INVTYPE_WEAPON = "one", INVTYPE_WEAPONMAINHAND = "one", INVTYPE_WEAPONOFFHAND = "one", INVTYPE_2HWEAPON = "two",
    INVTYPE_SHIELD = "off", INVTYPE_HOLDABLE = "off", INVTYPE_RANGED = "ranged", INVTYPE_RANGEDRIGHT = "ranged",
    INVTYPE_THROWN = "ranged", INVTYPE_RELIC = "relic" }

ns.GEAR_PLACE = WORN_LOC

local read, readCount = {}, 0   -- [link or itemID] = what ns.GearStats gives, for as long as its facts hold (ns.Facts)

function ns.ForgetGearStats() wipe(read) readCount = 0 end

-- a link as the item came: without the enchant and temporary stones you put on it
local function Bare(link) return (link:gsub("(item:%-?%d+):%d+", "%1:", 1)) end

-- what a weapon or a piece of armor gives: { itemID, link, name, quality, classID, sub, loc, place, ilvl, stats, special, set,
-- random }; false for what is no gear (shirts and tabards; owner, 2026-12-30: a Mining Pick, a Skinning Knife, a fishing pole:
-- a tool is no weapon to weigh, nor one to weigh against), nil while the game has not loaded it or cannot say
function ns.GearStats(itemID, link)
    local f = ns.Facts(itemID, link)
    if not f.name or f.name == "" then return nil end
    local place = WORN_LOC[f.equipLoc or ""]
    if not place or (f.classID ~= 2 and f.classID ~= 4) or ns.ToolProfession(itemID, f) then return false end
    local linked = type(link) == "string" and link:find("item:%-?%d") ~= nil
    local key = linked and link or itemID
    if read[key] and read[key].f == f then return read[key] end
    local tip = C_TooltipInfo and (linked and C_TooltipInfo.GetHyperlink or C_TooltipInfo.GetItemByID)
    if not tip then return nil end
    -- (in a fight the client can hand out texts an addon may not look into: the read fails as a whole then)
    local ok, stats, extra = pcall(function()
        local data = tip(linked and Bare(link) or itemID)
        if not (data and data.lines and #data.lines > 1) then return nil end
        if TooltipUtil and TooltipUtil.SurfaceArgs then
            pcall(TooltipUtil.SurfaceArgs, data)
            for _, line in ipairs(data.lines) do pcall(TooltipUtil.SurfaceArgs, line) end
        end
        return ns.ReadGearLines(data.lines)
    end)
    if not (ok and stats) or extra.unread then ns.AwaitItem(itemID) return nil end
    local s = { itemID = itemID, link = link, f = f, name = f.name, quality = f.quality or 1, classID = f.classID, sub = f.subClassID,
        loc = f.equipLoc, place = place, ilvl = f.ilvl or 0, stats = stats, special = extra.special, set = extra.set,
        random = extra.random }
    if readCount >= 1024 then ns.ForgetGearStats() end
    read[key], readCount = s, readCount + 1
    return s
end

---------------------------------------------------------------------------
-- What each stat is worth to each role: coarse on purpose, three or four steps, no sim. COST = about what the game
-- charges for one point of it (one Strength = 1), the roles say how much of that they get out of it: { for the main job,
-- for the second thing }
---------------------------------------------------------------------------

local COST = { str = 1, agi = 1, sta = 1, int = 1, spi = 1, ap = 0.5, rap = 0.4, sp = 0.85, sdmg = 0.7, heal = 0.45,
    crit = 14, hit = 10, haste = 10, expertise = 10, mp5 = 2.5, hp5 = 2.5, def = 1.2, dodge = 12, parry = 14, block = 5,
    blockv = 0.5, wdmg = 2, pen = 0.8, arp = 0.12, res = 0.7, skill = 2 }
for _, school in ipairs(SCHOOLS) do COST["d" .. school] = 0.6 end

local HEALTH = { sta = { 0, 1 }, def = { 0, 0.5 }, dodge = { 0, 0.5 }, parry = { 0, 0.5 }, res = { 0, 0.3 }, hp5 = { 0, 0.3 } }
local function Role(main, second)
    local t = {}
    for key, v in pairs(second) do t[key] = v end
    for key, v in pairs(main) do t[key] = { v, 0 } end
    return t
end
local function Magic(main)
    for _, school in ipairs(SCHOOLS) do main["d" .. school] = 0.8 end
    return main
end
local ROLE = {
    tank = { sta = { 1, 0 }, def = { 1, 0 }, dodge = { 1, 0 }, parry = { 1, 0 }, block = { 0.8, 0 }, blockv = { 0.8, 0 },
        agi = { 0.5, 0.3 }, res = { 0.4, 0 }, hp5 = { 0.3, 0 }, str = { 0, 0.7 }, ap = { 0, 0.6 }, hit = { 0, 0.9 },
        expertise = { 0, 0.9 }, crit = { 0, 0.5 }, haste = { 0, 0.4 }, wdmg = { 0, 0.6 }, skill = { 0, 0.6 } },
    healer = Role({ heal = 1, sp = 1, int = 0.9, spi = 0.8, mp5 = 1, crit = 0.6, haste = 0.6 }, HEALTH),
    caster = Role(Magic({ sp = 1, sdmg = 1, int = 0.8, crit = 0.8, hit = 1, haste = 0.9, pen = 0.8, mp5 = 0.5, spi = 0.4 }), HEALTH),
    melee = Role({ str = 1, agi = 1, ap = 1, crit = 1, hit = 1, haste = 0.9, expertise = 1, wdmg = 1, arp = 0.8, skill = 0.7 }, HEALTH),
    ranged = Role({ agi = 1, ap = 1, rap = 1, crit = 1, hit = 1, haste = 0.9, int = 0.5, wdmg = 1, arp = 0.8, mp5 = 0.3,
        spi = 0.2, skill = 0.4 }, HEALTH),
}
-- where a class gets more or less out of a stat than the role in general (Forever: a hunter's Intellect is Attack Power,
-- a paladin and an enhancement shaman hit with spells too)
local CLASS = {
    HUNTER = { ranged = { int = { 1, 0 } }, melee = { int = { 1, 0 }, str = { 0.3, 0 } } },
    PALADIN = { melee = Magic({ sp = 0.9, sdmg = 0.9, int = 0.5, agi = 0.6 }), tank = { sp = { 0, 0.7 }, sdmg = { 0, 0.7 }, int = { 0, 0.2 } } },
    SHAMAN = { melee = { sp = 0.5, sdmg = 0.5, int = 0.5, agi = 0.7 } },
    DRUID = { tank = { agi = { 0.8, 0.2 } } },
    ROGUE = { melee = { str = 0.6 } },
    WARRIOR = { melee = { agi = 0.6 } },
}
-- one point of armor; one point of a weapon's damage per second (a druid's paws hit with it too on Forever)
local ARMOR_WORTH = { tank = 0.1, healer = 0.02, caster = 0.02, melee = 0.025, ranged = 0.025 }
local DRUID_ARMOR = 0.2   -- (a bear multiplies it)
local SHIELD_WORTH = 0.3  -- what a shield itself blocks, a tank's
local DPS_WORTH = { tank = { 0, 2.5 }, melee = { 4, 0 }, ranged = { 4, 0 }, caster = { 1, 0 }, healer = { 0.5, 0 } }

local function Worth(role, class, key)
    local own = CLASS[class or ""] and CLASS[class][role] and CLASS[class][role][key]
    if type(own) == "number" then return own, 0 end
    local w = own or ROLE[role][key]
    if not w then return 0, 0 end
    return w[1], w[2]
end

local function Round(n) return math.floor(n * 1000 + 0.5) / 1000 end   -- (so equal is equal, whatever the order it was added in)

-- does a role swing (or shoot) with this weapon, or only wear its stats? A bow is a hunter's, a wand a caster's
local BOW = { [2] = true, [3] = true, [18] = true }
local WAND, THROWN = 19, 16
local function Fights(s, role)
    if BOW[s.sub] then return role == "ranged" end
    if s.sub == WAND then return role == "caster" or role == "healer" end
    return role == "tank" or role == "melee" and s.sub ~= THROWN
end

-- a share ("2.0%") costs less rating the lower your level is
local function Cost(key, level)
    local cost = COST[key] or 0
    if STAT[key].unit ~= "%" then return cost end
    return cost * math.max(0.1, math.min(1, ((level or 60) - 8) / 52))
end

-- (pure) what a piece is worth to a role: for its main job, for the second thing
function ns.GearWorth(s, role, class, level)
    local main, second = 0, 0
    for key, amount in pairs(s.stats) do
        if key == "armor" then
            local v = amount * (role == "tank" and class == "DRUID" and DRUID_ARMOR or ARMOR_WORTH[role])
            if role == "tank" then main = main + v else second = second + v end
        elseif key == "shield" then
            if role == "tank" then main = main + amount * SHIELD_WORTH end
        elseif key == "dps" then
            local w = DPS_WORTH[role]
            if Fights(s, role) then main, second = main + amount * w[1], second + amount * w[2] end
        else
            local a, b = Worth(role, class, key)
            local cost = Cost(key, level)
            main, second = main + amount * cost * a, second + amount * cost * b
        end
    end
    return main, second
end

---------------------------------------------------------------------------
-- What it is good for
---------------------------------------------------------------------------

-- a role needs one of its own stats: critical strikes alone make no caster's plate helmet
local SIGNATURE = {
    tank = { "sta", "def", "dodge", "parry", "block", "blockv" }, healer = { "heal", "sp", "int", "mp5", "spi" },
    caster = { "sp", "sdmg", "int", "pen", "dARCANE", "dFIRE", "dFROST", "dHOLY", "dNATURE", "dSHADOW" },
    melee = { "str", "agi", "ap", "expertise", "wdmg" }, ranged = { "agi", "ap", "rap" },
}
local GOOD, NEAR_BEST = 0.55, 0.7   -- so much of it counts for the role, and not much less than for its best one
local MINE = 0.4                    -- under this much of it is of use to you: it is for somebody else

-- can a class wear or wield it at all, at any level
local function CanUse(s, class)
    if s.classID == 2 then
        return not next(ns.WEAPONS[class]) or ns.WEAPONS[class][s.sub] or s.sub == 14 or s.sub == 20
    end
    if s.place == "cloak" then return true end
    local from = ns.ARMOR_FROM and ns.ARMOR_FROM[s.sub]
    return not from or from[class] ~= nil
end

local PHYSICAL = { "str", "agi", "ap", "rap" }
local AVOIDS = { "def", "dodge", "parry", "block", "blockv" }
local BLADES = { [0] = true, [1] = true, [6] = true, [8] = true, [13] = true }   -- axes, polearms, two-handed swords, fists
local function Any(s, keys)
    for _, key in ipairs(keys) do if (s.stats[key] or 0) > 0 then return true end end
    return false
end

-- (pure) does a kind of item speak against a role, whatever its stats
local function RuledOut(s, role)
    if s.classID == 4 then
        if role == "tank" then return s.sub == 1 and s.place ~= "cloak" end   -- (nobody tanks in cloth)
        return s.loc == "INVTYPE_SHIELD" and (role == "melee" or role == "ranged")
    end
    -- (an axe with Spell Power is a paladin's or a shaman's to hit with)
    if role == "caster" or role == "healer" then return BLADES[s.sub] and Any(s, PHYSICAL) end
    -- (a bow with Stamina is a hunter's; a thrown weapon is no hunter's)
    if s.place == "ranged" and role == "tank" then return not Any(s, AVOIDS) end
    return role == "ranged" and s.sub == 16
end

-- does it have what the role is about
local SPELLS = { "heal", "sp", "sdmg", "int", "mp5", "spi", "pen", "dARCANE", "dFIRE", "dFROST", "dHOLY", "dNATURE", "dSHADOW" }
local function Signed(s, role)
    -- (critical strikes and hit are everyone's: a fighter's where nothing on it is for spells)
    if (role == "melee" or role == "ranged") and Any(s, { "crit", "hit", "haste" }) and not Any(s, SPELLS) then return true end
    if role == "healer" and not Any(s, { "heal", "sp", "int", "mp5" }) and Any(s, PHYSICAL) then return false end
    return Any(s, SIGNATURE[role])
end

-- (pure) the share of its stats that counts for a role: strictly (health is the tank's first, half of it anyone's), and
-- at the most; nil without any stats. Resistance says nothing about a role: everyone needs it somewhere
function ns.GearShare(s, role, class, level)
    local all, strict, most = 0, 0, 0
    for key, amount in pairs(s.stats) do
        if COST[key] and key ~= "res" and amount > 0 then
            local value = amount * Cost(key, level)
            local a, b = Worth(role, class, key)
            all, strict, most = all + value, strict + value * math.max(a, 0.6 * b), most + value * math.max(a, b)
        end
    end
    if all <= 0 then return nil end
    return strict / all, most / all, all
end

-- (pure) the roles a piece suits, the best first: { role, ... }; empty when its stats say nothing (plain armor, only a
-- special effect), nil while its stats are not decided ("of the ..."). A role counts when a class that can wear the piece
-- gets enough out of it
function ns.GearRoles(s, level)
    if not s or s.random then return nil end
    local shares, best = {}, 0
    local bow, wand = s.classID == 2 and BOW[s.sub], s.classID == 2 and s.sub == WAND
    for i, r in ipairs(ns.GEAR_ROLES) do
        local share
        if not RuledOut(s, r.key) then
            for class, roles in pairs(CLASS_ROLES) do
                if roles[r.key] and CanUse(s, class) then
                    local strict, most = ns.GearShare(s, r.key, class, level)
                    local own = Signed(s, r.key)
                    -- (a weapon is for hitting: Stamina alone on a sword is no reason to leave it to the tanks)
                    if strict and s.classID == 2 and (bow and r.key == "ranged" or not bow and not wand and r.key == "melee")
                        and most >= 0.75 then
                        own, strict = true, math.max(strict, most)
                    end
                    if strict and own then share = math.max(share or 0, strict) end
                end
            end
        end
        if share then
            share = Round(share)
            table.insert(shares, { key = r.key, share = share, order = i })
            best = math.max(best, share)
        end
    end
    -- a weapon without stats: what its kind is for
    if #shares == 0 and s.classID == 2 and (s.stats.dps or 0) > 0 and not s.special then
        if bow then return { "ranged" } end
        if wand then return { "caster", "healer" } end
        if s.sub == 20 then return {} end   -- (a fishing pole)
        return s.place == "one" and { "melee", "tank" } or { "melee" }
    end
    table.sort(shares, function(a, b)
        if a.share ~= b.share then return a.share > b.share end
        return a.order < b.order
    end)
    local out, has = {}, {}
    for _, r in ipairs(shares) do
        if r.share >= math.min(GOOD, best) and r.share >= NEAR_BEST * best then
            table.insert(out, r.key)
            has[r.key] = true
        end
    end
    -- (a wand is every caster's)
    if wand and has.caster ~= has.healer then table.insert(out, has.caster and "healer" or "caster") end
    return out
end

---------------------------------------------------------------------------
-- Against what you own
---------------------------------------------------------------------------

-- "better" and "worse" need so much of the piece's worth between them, whichever way you look: HEAVY = the second thing (a
-- fighter's health, a tank's threat) hardly counts, LIGHT = half as much as the main job (what a quest or a fight against
-- players asks for). More than half, and a healer's hood would lose to a bear's for its Stamina
local CLEAR, HEAVY, LIGHT = 0.2, 0.2, 0.55
local LEANS = 0.08          -- a difference worth naming ("more damage, less health")
local FLOOR = 5             -- (a piece with next to nothing on it: one point more is no upgrade worth the name)
-- a one-hander and a two-hander fight in ways a tooltip cannot weigh: for who hits with them the verdict needs half of the worth
-- between them. HAND = a one-hander against a caster's staff with nothing of yours to hold beside it: a third of the staff's
-- stats is usual for it, less than that and nothing in the free hand makes up for it
local APART, HAND = 0.5, 0.65
ns.GEAR_RULES = { clear = CLEAR, heavy = HEAVY, light = LIGHT, leans = LEANS, floor = FLOOR, good = GOOD, nearBest = NEAR_BEST,
    mine = MINE, apart = APART, hand = HAND }

local DUAL = { WARRIOR = 20, ROGUE = 10, HUNTER = 20 }   -- from which level they can hold a second weapon
local STATS_ONLY = { healer = true, caster = true, ranged = true }   -- what the hands hold gives them stats, not swings

local function Sum(pieces)
    local stats = {}
    for _, s in ipairs(pieces) do
        for key, amount in pairs(s.stats) do stats[key] = (stats[key] or 0) + amount end
    end
    return stats
end

local function Flawed(pieces)
    for _, s in ipairs(pieces) do if s.special or s.set then return true end end
    return false
end

-- one role: the pieces with the new one against the pieces it would replace
local function Weigh(with, without, role, class, level)
    local function Worths(pieces)
        local main, second = 0, 0
        for _, s in ipairs(pieces) do
            local a, b = ns.GearWorth(s, role, class, level)
            main, second = main + a, second + b
        end
        return main, second
    end
    local ma, sa = Worths(with)
    local mb, sb = Worths(without)
    local function View(weight)
        local a, b = ma + weight * sa, mb + weight * sb
        return (a - b) / math.max(a, b, FLOOR)
    end
    local heavy, light = View(HEAVY), View(LIGHT)
    local size = math.max(ma + sa, mb + sb, FLOOR)
    local r = { role = role, main = (ma - mb) / size, second = (sa - sb) / size, heavy = heavy, light = light }
    if heavy >= CLEAR and light >= CLEAR then r.verdict = "better"
    elseif heavy <= -CLEAR and light <= -CLEAR then r.verdict = "worse"
    else r.verdict = "same" end
    -- the differences that count for the role, the weightiest first
    local a, b = Sum(with), Sum(without)
    r.changes = {}
    for _, key in ipairs(ORDER) do
        local change = (a[key] or 0) - (b[key] or 0)
        if math.abs(change) > 0.049 then
            local kind = key == "dps" and (with[1] or without[1]) or nil
            local one = { classID = kind and kind.classID or 4, sub = kind and kind.sub, stats = { [key] = math.abs(change) } }
            local m, s = ns.GearWorth(one, role, class, level)
            if m + s > 0 then table.insert(r.changes, { key = key, change = change, weight = Round(m + 0.5 * s) }) end
        end
    end
    table.sort(r.changes, function(x, y)
        if x.weight ~= y.weight then return x.weight > y.weight end
        return x.key < y.key
    end)
    return r
end

-- your pieces of each place, the best for a role first; kept with what you own, for all that is compared with it
local function Ranked(owned, role, class, level)
    owned.ranked = owned.ranked or {}
    local key = role .. ":" .. tostring(class) .. ":" .. tostring(level)
    if owned.ranked[key] then return owned.ranked[key], owned.dualWorn end
    local kinds = {}
    for _, o in ipairs(owned) do
        local p = o.s
        if o.worn == 17 and p.classID == 2 then owned.dualWorn = true end
        if not p.random then
            local main, second = ns.GearWorth(p, role, class, level)
            local list = kinds[p.place] or {}
            kinds[p.place] = list
            table.insert(list, { s = p, o = o, worth = Round(main + 0.5 * second) })
        end
    end
    for _, list in pairs(kinds) do
        table.sort(list, function(a, b)
            if a.worth ~= b.worth then return a.worth > b.worth end
            if (a.o.where == "worn") ~= (b.o.where == "worn") then return a.o.where == "worn" end
            return (a.s.link or "") < (b.s.link or "")
        end)
    end
    owned.ranked[key] = kinds
    return kinds, owned.dualWorn
end

-- a weapon in the second hand hits for half
local function Beside(p, role, class, level)
    if p.s.classID ~= 2 or not p.s.stats.dps then return p end
    if not p.beside then
        local s = {}
        for key, v in pairs(p.s) do s[key] = v end
        s.stats = {}
        for key, v in pairs(p.s.stats) do s.stats[key] = key == "dps" and v / 2 or v end
        local main, second = ns.GearWorth(s, role, class, level)
        p.beside = { s = s, o = p.o, worth = Round(main + 0.5 * second) }
    end
    return p.beside
end

-- (owner, 2026-12-30: "never the staff I have on") one-handers or a two-hander: which of the two do you use for a role? What
-- you hold, unless the other kind you own is clearly worth more. mine, other = { worth, worn }, or nil
local function UsesOther(mine, other)
    if not (mine and other) then return other ~= nil end
    if other.worn and not mine.worn then return other.worth >= (1 - CLEAR) * mine.worth end
    if mine.worn and not other.worn then return mine.worth < (1 - CLEAR) * other.worth end
    return other.worth > mine.worth
end

local function Itself(o, at, link)
    if not at or o.s.link ~= link then return false end
    return at.guid ~= nil and o.guid == at.guid or at.bag ~= nil and o.bag == at.bag and o.slot == at.slot and not o.worn
end

-- (pure) a piece against what you own, for one role: { role, verdict = "better" | "same" | "worse", why = "special" (an
-- effect or a set stands against it) | "empty" (you have nothing there) | "alone" (nothing of its kind to hold it
-- against), against = the pieces it was held against, changes, main, second (which way each goes, a share) }.
-- owned = { { s = ns.GearStats, where = "worn" | "bags" | "bank" }, ... }; at = the piece itself among them ({ bag, slot } or
-- { guid }): it is not compared with itself
function ns.CompareGear(s, owned, role, class, level, at)
    local kinds, dualWorn = Ranked(owned, role, class, level)
    local function Best(place, nth)
        nth = nth or 1
        for _, p in ipairs(kinds[place] or {}) do
            if not Itself(p.o, at, s.link) then
                nth = nth - 1
                if nth == 0 then return p end
            end
        end
    end

    local with, without, why = { s }, {}, nil
    local place = s.place
    if place == "relic" then return nil end
    local dual = dualWorn or DUAL[class or ""] and (level or 0) >= DUAL[class] or false
    local stats = STATS_ONLY[role]
    local apart = false   -- (a one-hander against a two-hander, or the other way round)
    if place == "one" or place == "two" or place == "off" and stats then
        -- your two ways to fill the hands: a two-hander, or a one-hander and what goes beside it
        local one, two = Best("one"), Best("two")
        local off = (stats or role == "tank") and Best("off") or nil
        local second = dual and Best("one", 2) or nil
        if second and (not off or Beside(second, role, class, level).worth > off.worth) then off = second end
        local pair = one and { worth = one.worth + (off and Beside(off, role, class, level).worth or 0),
            worn = one.o.where == "worn" }
        local single = two and { worth = two.worth, worn = two.o.where == "worn" }
        if place == "off" then
            if not one and two then
                return { role = role, verdict = "same", why = "alone", against = {}, changes = {} }
            end
            if UsesOther(pair, single) then without = { two } elseif one then without = { one, off } end
            table.insert(with, one)
        else
            local mine, other = pair, single
            if place == "two" then mine, other = single, pair end
            apart = UsesOther(mine, other)
            if place == "two" and not apart then without = { two }
            elseif place == "two" then
                without = { one, off and Beside(off, role, class, level) }
            else
                -- (beside the new one-hander: what you would hold there, the better of your own if that is a weapon)
                local held = off == second and second and one or off
                if apart and not held and dual then held = one end
                if apart then
                    without = { two }
                    table.insert(with, held and Beside(held, role, class, level))
                elseif stats then
                    without = { one, off }
                    table.insert(with, held)
                elseif dual and second then without = { second }
                elseif dual and one then without, why = { one }, "second"   -- (one sword is no reason to want any second one)
                else without = { one } end
            end
        end
    else
        local places = (place == "finger" or place == "trinket") and 2 or 1
        local rival = Best(place, places)
        if rival then without = { rival }
        elseif places == 2 and Best(place) then why = "free" end   -- (a finger without a ring is a place for this one)
    end
    -- (what stays in the other hand is no difference)
    local held, against = {}, {}
    local new, was = {}, {}
    for _, p in ipairs(with) do
        if p == s then table.insert(new, s) else table.insert(new, p.s) held[p.s] = true end
    end
    for _, b in ipairs(without) do
        table.insert(was, b.s)
        if held[b.s] then held[b.s] = nil else table.insert(against, b.o) end
    end
    local r = Weigh(new, was, role, class, level)
    r.against = against
    -- (what it would be held with, where that is not in your hands together with the one it is against)
    for _, p in ipairs(with) do if p ~= s and held[p.s] then r.with = p.o end end
    if #against == 0 then r.why = why or "empty" end
    -- (what cannot be weighed counts for the piece that has it)
    local others = {}
    for _, o in ipairs(against) do table.insert(others, o.s) end
    if r.verdict == "worse" then
        if Flawed({ s }) then r.verdict, r.why = "same", "special"
        elseif why == "second" then r.verdict, r.why = "same", "second"
        elseif apart and place == "one" and #new == 1 and math.max(r.heavy, r.light) > -(stats and HAND or APART) then
            r.verdict, r.why = "same", "hand"
        elseif apart and not stats and math.max(r.heavy, r.light) > -APART then r.verdict = "same" end
    elseif r.verdict == "better" then
        if Flawed(others) then r.verdict, r.why = "same", "special"
        elseif apart and not stats and math.min(r.heavy, r.light) < APART then r.verdict = "same" end
    end
    return r
end

---------------------------------------------------------------------------
-- What you own: worn, in the bags, in the bank (as last seen when it is closed)
---------------------------------------------------------------------------

local function PieceGUID(location)
    local ok, guid = pcall(function() return C_Item.GetItemGUID(location()) end)
    return ok and type(guid) == "string" and guid ~= "" and guid or nil
end

-- the pieces your character can use now: { s, where, bag, slot, worn, guid }. A piece you put on a Sell or Send list
-- yourself is on its way out: nothing is held against it (what you wear always counts)
local function ReadOwned(ctx)
    local list = {}
    local leaving = {}
    for _, p in ipairs(ctx.pockets or ns.Pockets()) do
        if p.kind == "sell" or p.kind == "send" then
            for itemID in pairs(p.items or {}) do leaving[itemID] = true end
        end
    end
    local function Add(itemID, link, o)
        if not o.worn and leaving[itemID] then return end
        local s = ns.GearStats(itemID, link)
        if s == nil or s and s.random then
            -- (not loaded yet: until it is, nothing is said about what goes in the same place)
            local _, _, _, loc = C_Item.GetItemInfoInstant(link or itemID)
            local place = WORN_LOC[loc or ""]
            if place then
                list.unread = list.unread or {}
                list.unread[place] = true
                ns.AwaitItem(itemID)
            end
        end
        if not s or s.random then return end
        if not o.worn then
            local e = { itemID = itemID, link = link, f = ns.Facts(itemID, link), base = s.classID == 2 and "weapon" or "armor" }
            local fit = ns.FitOf("level", e, ctx)
            if fit ~= "mine" and fit ~= "below" then return end
        end
        o.s = s
        table.insert(list, o)
    end
    for slot = 1, 18 do
        local link = GetInventoryItemLink and GetInventoryItemLink("player", slot)
        local itemID = link and tonumber(link:match("item:(%d+)"))
        if itemID then
            Add(itemID, link, { where = "worn", worn = slot,
                guid = PieceGUID(function() return ItemLocation:CreateFromEquipmentSlot(slot) end) })
        end
    end
    for _, bag in ipairs(ns.CarriedBags()) do
        for slot = 1, (C_Container.GetContainerNumSlots(bag) or 0) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.itemID then Add(info.itemID, info.hyperlink, { where = "bags", bag = bag, slot = slot }) end
        end
    end
    for _, e in ipairs(ns.DecisionBank and ns.DecisionBank() or {}) do
        Add(e.itemID, e.link, { where = "bank", bag = e.bag, slot = e.slot })
    end
    return list
end

function ns.OwnedGear(ctx)
    ctx.ownedGear = ctx.ownedGear or ReadOwned(ctx)
    return ctx.ownedGear
end

---------------------------------------------------------------------------
-- All of it for one piece
---------------------------------------------------------------------------

-- the roles a piece suits: the ones you tagged it with yourself, else what its stats say (nil: not decided yet)
function ns.GearSuits(s, tags, level)
    if tags and next(tags) then
        local out = {}
        for _, r in ipairs(ns.GEAR_ROLES) do if tags[r.key] then table.insert(out, r.key) end end
        return out, true
    end
    if s.suitsAt ~= (level or 0) then s.suits, s.suitsAt = ns.GearRoles(s, level), level or 0 end
    return s.suits
end

-- (pure) which of the roles you play a piece concerns: the ones it suits, and those that still get something out of it.
-- Plain gear and what has only a special effect concerns them all; none = it is for somebody else
function ns.GearConcerns(s, suits, tagged, played, class, level)
    local out, has = {}, {}
    for _, role in ipairs(suits) do has[role] = true end
    local shares, best = {}, 0
    for _, r in ipairs(ns.GEAR_ROLES) do
        if played[r.key] and not tagged and not RuledOut(s, r.key) then
            local share = ns.GearShare(s, r.key, class, level) or 1
            -- (what a weapon hits for counts too, for who hits with it: a plain bow with a resistance on it is a hunter's)
            if s.classID == 2 and Fights(s, r.key) then
                local all, dps = select(3, ns.GearShare(s, r.key, class, level)) or 0, s.stats.dps or 0
                share = (share * all + dps) / math.max(all + dps, 0.001)
            end
            if share >= MINE then shares[r.key], best = share, math.max(best, share) end
        end
    end
    for _, r in ipairs(ns.GEAR_ROLES) do
        local share = shares[r.key]
        if played[r.key] and (tagged and has[r.key] or share and (has[r.key] or share >= NEAR_BEST * best)) then
            table.insert(out, r.key)
        end
    end
    return out
end

-- what a weapon or armor is good for and how it compares (at: ns.CompareGear): { s, suits = { roles }, tagged, mine = { the
-- roles of yours it concerns }, results = { ns.CompareGear, ... }, barred = your class never can use it, fit = "better" |
-- "same" | "worse" | "other" (nil: something of yours is not read yet) }. nil: not known (yet); false: no gear
function ns.GearAdvice(itemID, link, ctx, at)
    ctx = ctx or ns.Context()
    local s = ns.GearStats(itemID, link)
    if not s then return s end
    local class, level = ctx.class, ctx.level
    local tags = ctx.gearTags and ctx.gearTags[itemID]
    local suits, tagged = ns.GearSuits(s, tags, level)
    if not (suits and class and level) then return nil end
    local a = { s = s, suits = suits, tagged = tagged, mine = {}, results = {} }
    local e = { itemID = itemID, link = link, f = ns.Facts(itemID, link), base = s.classID == 2 and "weapon" or "armor" }
    local fit = ns.FitOf("level", e, ctx)
    if fit == nil then return nil end
    a.barred = fit == "other"   -- (your class never can)
    if s.place == "relic" then
        a.fit = fit == "other" and "other" or "same"
        return a
    end
    local played = ctx.playedRoles or ns.PlayedRoles(ns.CharKey(), class)
    if fit ~= "other" then a.mine = ns.GearConcerns(s, suits, tagged, played, class, level) end
    if #a.mine == 0 then
        a.fit = "other"
        return a
    end
    -- (what another character of yours wears is not known)
    if ctx.other then return a end
    local owned = ns.OwnedGear(ctx)
    local hand = s.place == "one" or s.place == "two" or s.place == "off"
    for place in pairs(owned.unread or {}) do
        if place == s.place or hand and (place == "one" or place == "two" or place == "off") then return a end
    end
    local worse = 0
    for _, role in ipairs(a.mine) do
        local r = ns.CompareGear(s, owned, role, class, level, at)
        table.insert(a.results, r)
        if r.verdict == "better" then a.fit = "better" elseif r.verdict == "worse" then worse = worse + 1 end
    end
    a.fit = a.fit or (worse == #a.mine and "worse" or "same")
    return a
end

-- the roles a judged entry suits: false for what is no gear, nil while that is not known
function ns.EntrySuits(e, ctx)
    local s = ns.GearStats(e.itemID, e.link)
    if not s then return s end
    return (ns.GearSuits(s, ctx and ctx.gearTags and ctx.gearTags[e.itemID], ctx and ctx.level))
end

-- all of it for a judged entry, kept on it (the filters: Filters.lua)
function ns.GearOf(e, ctx)
    if e.gearFor == ctx and e.gearAdvice ~= nil then return e.gearAdvice end
    local a = ns.GearAdvice(e.itemID, e.link, ctx, e.bag and { bag = e.bag, slot = e.slot } or nil)
    if a ~= nil then e.gearAdvice, e.gearFor = a, ctx end
    return a
end

---------------------------------------------------------------------------
-- In words: the tooltip
---------------------------------------------------------------------------

local GREEN, RED, GOLD, GREY = "|cff40ff40", "|cffff6060", "|cffffd100", "|cff9d9d9d"
local WHERE = { worn = "worn", bags = "in your bags", bank = "in the bank" }
local MOST_CHANGES = 6
local LINE = 36   -- letters: the tooltip breaks a longer line where it likes (owner, 2026-12-30: "it wraps things oddly")

function ns.GearStatName(key)
    if key == "dps" then return _G.ITEM_MOD_DAMAGE_PER_SECOND_SHORT or STAT.dps.english end
    local name = STAT[key].global and _G[STAT[key].global]
    return type(name) == "string" and name ~= "" and name or STAT[key].english
end

-- "+12 Stamina", "-2.0% Hit"; the second: how many letters it shows
function ns.GearChangeText(c)
    local decimal = STAT[c.key].unit == "%" or c.key == "dps"
    local number = decimal and ("%.1f"):format(math.abs(c.change)) or tostring(math.floor(math.abs(c.change) + 0.5))
    local text = (c.change > 0 and "+" or "-") .. number .. (STAT[c.key].unit or "") .. " " .. ns.GearStatName(c.key)
    return (c.change > 0 and GREEN or RED) .. text .. "|r", strlenutf8 and strlenutf8(text) or #text
end

local function PieceName(o)
    local color = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[o.s.quality]
    local hex = color and color.hex or "|cffffffff"
    return hex .. o.s.name .. "|r"
end

local WHY = { special = "An effect or a set can't be weighed.", hand = "It leaves a hand free.", second = "You have no second one.",
    free = "You have a free place for it.", empty = "You own nothing for that place.", alone = "You own nothing of its kind." }

-- which way it goes for these roles: { "more health", "less damage" }; a tank's threat is damage where another role is told
-- of it too, and nothing where the roles do not agree
local function Leans(results)
    local list, way = {}, {}
    for _, r in ipairs(results) do
        local role = ns.GEAR_ROLE[r.role]
        for _, l in ipairs({ { r.main or 0, role.main }, { r.second or 0, role.second } }) do
            local word = #results > 1 and l[2] == "threat" and "damage" or l[2]
            local dir = l[1] >= LEANS and "more " or l[1] <= -LEANS and "less " or nil
            if dir and not way[word] then
                way[word] = dir
                table.insert(list, dir .. word)
            elseif dir and way[word] ~= dir then return {} end
        end
    end
    return #list <= 2 and list or {}
end

-- (pure) what comparisons with one verdict (roles that say the same) come to: the verdict, and a line under it or nil
function ns.GearVerdictText(results)
    local r = results[1]
    if #r.against > 0 and #r.changes == 0 then return "the same" end
    local why = WHY[r.why]
    if r.verdict == "better" then return GREEN .. "better|r", why end
    if r.verdict == "worse" then return RED .. "worse|r", why end
    if r.why == "alone" or r.why == "empty" or r.why == "free" then return GOLD .. "your call|r", why end
    local says = ""
    if why then
        if r.heavy >= LEANS and r.light >= LEANS then says = "better stats"
        elseif r.heavy <= -LEANS and r.light <= -LEANS then says = "weaker stats" end
    else
        says = table.concat(Leans(results), ", ")
        if says == "" and #results == 1 then says = "about as good" end
    end
    return GOLD .. "your call|r" .. (says ~= "" and ", " .. says or ""), why
end

-- (pure) the lines of the tooltip: { { left, right } | { text } }. None is longer than the tooltip is wide
function ns.GearLines(a)
    local lines = {}
    if not a then return lines end
    local mine = {}
    for _, role in ipairs(a.mine) do mine[role] = true end
    if #a.suits > 0 then
        local names = {}
        for _, role in ipairs(a.suits) do
            table.insert(names, (mine[role] and "|cffffffff" or GREY) .. ns.GEAR_ROLE[role].label .. "|r")
        end
        table.insert(lines, { "Good for:" .. (a.tagged and " " .. GREY .. "(your tag)|r" or ""), table.concat(names, ", ") })
    end
    if a.fit == "other" then
        table.insert(lines, { "  \226\128\162 " .. GREY .. (a.barred and "Your class can't use it.|r" or "Not for your roles.|r") })
        return lines
    end
    -- (owner, 2026-12-30: "it says the Skinning Knife twice") each thing of yours is named once, and under it what the roles
    -- held against it say; roles that say the same are one line, and if that is all of them it is "For you"
    local groups, byRival, verdicts = {}, {}, 0
    for _, r in ipairs(a.results) do
        local key = { r.with and "with:" .. tostring(r.with.s.link or r.with.s.itemID) or "" }
        for _, o in ipairs(r.against) do table.insert(key, o.where .. ":" .. tostring(o.s.link or o.s.itemID)) end
        key = table.concat(key, "|")
        local g = byRival[key]
        if not g then
            g = { first = r, verdicts = {}, by = {}, changes = {}, seen = {} }
            byRival[key] = g
            table.insert(groups, g)
        end
        local says = r.verdict .. ":" .. (r.why or "") .. ":" .. (#r.changes == 0 and "none" or "")
        if not g.by[says] then
            g.by[says] = {}
            table.insert(g.verdicts, g.by[says])
            verdicts = verdicts + 1
        end
        table.insert(g.by[says], r)
        for _, c in ipairs(r.changes) do
            if g.seen[c.key] then g.seen[c.key].weight = math.max(g.seen[c.key].weight, c.weight)
            else
                g.seen[c.key] = { key = c.key, change = c.change, weight = c.weight }
                table.insert(g.changes, g.seen[c.key])
            end
        end
    end
    for _, g in ipairs(groups) do
        for _, o in ipairs(g.first.against) do table.insert(lines, { "Yours, " .. WHERE[o.where] .. ":", PieceName(o) }) end
        if g.first.with then table.insert(lines, { "Held with your:", PieceName(g.first.with) }) end
        for _, results in ipairs(g.verdicts) do
            local who = {}
            for _, r in ipairs(results) do table.insert(who, ns.GEAR_ROLE[r.role].short) end
            local says, why = ns.GearVerdictText(results)
            table.insert(lines, { (verdicts == 1 and "For you" or table.concat(who, ", ")) .. ":", says })
            if why then table.insert(lines, { "  " .. GREY .. why .. "|r" }) end
        end
        table.sort(g.changes, function(x, y)
            if x.weight ~= y.weight then return x.weight > y.weight end
            return x.key < y.key
        end)
        -- (three points of armor are no news)
        local shown, line, long = 0, nil, 0
        for _, c in ipairs(#g.first.against > 0 and g.changes or {}) do
            if shown < MOST_CHANGES and c.weight >= 0.2 then
                local text, letters = ns.GearChangeText(c)
                shown = shown + 1
                if line and long + 2 + letters <= LINE then
                    line[1], long = line[1] .. ", " .. text, long + 2 + letters
                else
                    line, long = { "  " .. text }, 2 + letters
                    table.insert(lines, line)
                end
            end
        end
    end
    return lines
end

-- the setting, where Bag Buddy runs the bags
function ns.ShowGear()
    return ns.Full() and ns.db.showGear ~= false
end

local lookedAt   -- the context of the tooltips, with what you own in it, until something of it changes

-- for the item under the mouse: the lines, {} where there is nothing to say
function ns.GearTooltip(itemID, link, at)
    if not itemID then return {} end
    local _, _, _, _, _, classID = C_Item.GetItemInfoInstant(link or itemID)
    if classID ~= 2 and classID ~= 4 then return {} end
    lookedAt = lookedAt or ns.Context()
    local ok, a = pcall(ns.GearAdvice, itemID, link, lookedAt, at)
    return ok and a and ns.GearLines(a) or {}
end

---------------------------------------------------------------------------
-- When it has to be read again
---------------------------------------------------------------------------

function ns.ForgetOwnedGear() lookedAt = nil end

local watch = CreateFrame("Frame")
for _, event in ipairs({ "BAG_UPDATE_DELAYED", "PLAYER_EQUIPMENT_CHANGED", "PLAYERBANKSLOTS_CHANGED", "BANKFRAME_OPENED",
    "BANKFRAME_CLOSED", "PLAYER_LEVEL_UP" }) do
    pcall(watch.RegisterEvent, watch, event)
end
watch:SetScript("OnEvent", function(_, event)
    -- (a share on a tooltip, "2.0%", is worked out for your level)
    if event == "PLAYER_LEVEL_UP" then ns.ForgetGearStats() end
    ns.ForgetOwnedGear()
end)
ns.On("placesChanged", ns.ForgetOwnedGear)
ns.On("rulesChanged", ns.ForgetOwnedGear)
