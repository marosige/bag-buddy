--[[
Bag Buddy - what every item is, and where your lists put it: Bags, Bank, Send or Sell.
Facts come from the game and are cached per item. ns.Judge (pure) says what an item is, the filters
(Filters.lua) whether it is for you, and ns.Decide (pure) asks your lists (Pockets.lua) where it goes.
There is no rule of Bag Buddy's own: what is on none of your lists is left where it is.
The item and spell ids below were checked on Wowhead's Forever data (see docs/design.md).
]]

local ADDON, ns = ...

local HEARTHSTONE = 6948
local WAYLAID   -- (below: the Waylaid Crate items)

ns.PLACE_TEXT = { bags = "Keep in bags", bank = "Keep in bank", sell = "Sell", stay = "Leave where it is", send = "Send",
    trash = "Throw away", vendor = "Sell to vendor", auction = "Sell at auction" }

-- the auction house: what you get after its cut; worth it when that is 20% more than a vendor pays
-- and, for all you have of it, more by a share of your money (your choice, ns.AH_SHARES) but at
-- least 1 silver (the deposit of an unsold auction is lost)
local AH_CUT, AH_MARGIN, AH_FLOOR = 0.95, 1.2, 100
ns.AH_SHARES = { 0.025, 0.05, 0.1, 0.2, 0.5, 1, 2 }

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

-- (owner, 2026-12-21) quest series with a lot of items (pages, chapters bound from pages, the whole book): one category each,
-- above "Quest items", so the player can gather them, in the bank for example, and never meets them as finished quest items.
-- Ids from Wowhead Forever (dataEnv=16): only the ones the database has. icon: the finished book's picture, from the game's
-- own item. To add a series: one entry here, nothing else.
local function Range(from, to, into)
    for id = from, to do table.insert(into, id) end
    return into
end
ns.QUEST_SERIES = {
    { key = "greenhills", label = "Green Hills of Stranglethorn", icon = "INV_Misc_Book_08",
      -- pages 1, 4, 6, 8, 10, 11, 14, 16, 18, 20, 21, 24-27; the book; chapters I-IV (bound from the pages)
      ids = { 2725, 2728, 2730, 2732, 2734, 2735, 2738, 2740, 2742, 2744, 2745, 2748, 2749, 2750, 2751, 2755,
          2756, 2757, 2758, 2759 } },
    { key = "shredder", label = "Shredder Operating Manual", icon = "INV_Misc_Book_09",
      -- chapters 1-3 (16642-16644), pages 1-12 (16645-16656)
      ids = Range(16642, 16656, {}) },
}
ns.SERIES_OF = {}
for _, s in ipairs(ns.QUEST_SERIES) do
    for _, id in ipairs(s.ids) do ns.SERIES_OF[id] = s.key end
end

-- (owner, 2026-12-28) battlegrounds: the Marks of Honor, and what each one gives that is only of use there (its own
-- food and bandages, Alterac Valley's turn-ins). Ids from the client's item tables (build 1.60.1.71542)
ns.BG_ITEMS = {}
for key, ids in pairs({
    mark = "20558-20560 274895",
    bg_wsg = "19060-19062 19066-19068",
    bg_ab = "20062-20067 20222-20227 20232 20234 20235 20237 20243 20244",
    bg_av = "17306 17323-17328 17353 17362 17363 17422 17423 17442 17502-17507 17522 17542 17626 17642 17643 17689 "
        .. "19045 19046 19301 19307 19316-19318",
    bg_dsi = "272053-272058",
}) do
    for from, to in ids:gmatch("(%d+)%-?(%d*)") do
        for id = tonumber(from), tonumber(to) or tonumber(from) do ns.BG_ITEMS[id] = key end
    end
end

-- the categories, in Bag Buddy's order (Filters.lua has the tree they sit in). amount: a Carry list can ask
-- for a number of stacks: "best" of the best ones of the category, "each" of every item of it
ns.GROUPS = {
    { key = "hearthstone", label = "Hearthstone", sort = "hearthstone" },
    { key = "camping", label = "Campfires and camp things", sort = "camping", amount = "each" },
    { key = "gathering", label = "Gathering tools", sort = "camping" },
    { key = "lure", label = "Fishing lures", sort = "camping", amount = "each" },
    { key = "food", label = "Food", sort = "food", amount = "best" },
    { key = "drink", label = "Drink", sort = "food", amount = "best" },
    { key = "healing", label = "Healing potions", sort = "potions", amount = "best" },
    { key = "stone", label = "Healthstones, mana gems and runes", sort = "potions", amount = "each" },
    { key = "mana", label = "Mana potions", sort = "potions", amount = "best" },
    { key = "rage", label = "Rage and energy potions", sort = "potions", amount = "best" },
    { key = "bandage", label = "Bandages", sort = "potions", amount = "best" },
    { key = "cure", label = "Antidotes and cures", sort = "potions", amount = "each" },
    { key = "buff", label = "Elixirs and flasks", sort = "buffs", amount = "each" },
    { key = "scroll", label = "Scrolls", sort = "buffs", amount = "each" },
    { key = "potion", label = "Other potions", sort = "buffs", amount = "each" },
    { key = "oil", label = "Sharpening stones and weapon oils", sort = "buffs", amount = "each" },
    { key = "explosive", label = "Explosives", sort = "buffs", amount = "each" },
    { key = "gadget", label = "Gadgets", sort = "buffs", amount = "each" },
    { key = "kit", label = "Enchants, armor kits and scopes", sort = "buffs", amount = "each" },
    { key = "ammo", label = "Arrows and bullets", sort = "class", amount = "each" },
    { key = "classitem", label = "Class reagents and poisons", sort = "class", amount = "each" },
    { key = "crafting", label = "Crafting tools", sort = "class" },
    -- (the order of the per-class groups below)
    { key = "otherclass", label = "Items for other classes", sort = "class", order = true },
    { key = "quest", label = "Quest items", sort = "quest" },
    { key = "writ", label = "Craftsman's Writs", sort = "quest" },
    -- (owner, MVP list) Forever's Waylaid Crates: the crate before its label is read, the supply crates to
    -- fill, the sealed ones for the trade representative
    { key = "waylaid", label = "Waylaid Crates", sort = "quest" },
    { key = "book", label = "Library books", sort = "quest" },
    { key = "mark", label = "Marks of Honor", sort = "quest" },
    { key = "bg_wsg", label = "Warsong Gulch supplies", sort = "potions", amount = "each" },
    { key = "bg_ab", label = "Arathi Basin supplies", sort = "potions", amount = "each" },
    { key = "bg_av", label = "Alterac Valley items", sort = "potions", amount = "each" },
    { key = "bg_dsi", label = "Darkspear Islands supplies", sort = "potions", amount = "each" },
    { key = "open", label = "Things to open", sort = "quest" },
    -- (owner, 0.1.272: a category of their own, for a rogue)
    { key = "lockbox", label = "Lockboxes", sort = "quest" },
    { key = "weapon", label = "Weapons", sort = "gear" },
    { key = "armor", label = "Armor", sort = "gear" },
    { key = "recipe", label = "Recipes", sort = "recipes" },
    { key = "cloth", label = "Cloth", sort = "mats", amount = "each" },
    { key = "leather", label = "Leather and hides", sort = "mats", amount = "each" },
    { key = "metal", label = "Ore, bars and stone", sort = "mats", amount = "each" },
    { key = "herb", label = "Herbs", sort = "mats", amount = "each" },
    { key = "meat", label = "Meat, fish and spices", sort = "mats", amount = "each" },
    { key = "elemental", label = "Elemental", sort = "mats", amount = "each" },
    { key = "enchanting", label = "Enchanting materials", sort = "mats", amount = "each" },
    { key = "parts", label = "Engineering parts", sort = "mats", amount = "each" },
    { key = "gem", label = "Gems", sort = "mats", amount = "each" },
    { key = "mats", label = "Vials, dyes and other materials", sort = "mats", amount = "each" },
    { key = "container", label = "Bags and quivers", sort = "other" },
    { key = "key", label = "Keys", sort = "other" },
    { key = "mount", label = "Mounts and pets", sort = "other" },
    { key = "other", label = "Other things", sort = "other" },
    { key = "junk", label = "Junk (grey items)", sort = "other" },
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
do
    local at
    for i, g in ipairs(ns.GROUPS) do if g.key == "quest" then at = i end end
    for k, s in ipairs(ns.QUEST_SERIES) do
        table.insert(ns.GROUPS, at + k - 1, { key = s.key, label = s.label, sort = "quest" })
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
    { key = "craft", label = "Crafting", icon = "Interface\\Icons\\Trade_BlackSmithing" },
    { key = "pvp", label = "PvP", icon = "Interface\\Icons\\INV_BannerPVP_02" } }
-- percent of the bags Pack Bags leaves empty; Crafting has none (it fills up)
local FREE = { quest = 20, raid = 10, pvp = 10 }

-- (the debug export records the numbers the decisions follow, next to their inputs)
ns.DECISION_RULES = { ahCut = AH_CUT, ahMargin = AH_MARGIN,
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

-- "2862-2863 2871" -> every number of it, as a set (or with a value of its own)
local function Ids(text, value, into)
    into = into or {}
    for from, to in text:gmatch("(%d+)%-?(%d*)") do
        for id = tonumber(from), tonumber(to) or tonumber(from) do into[id] = value end
    end
    return into
end

-- what the game's own types do not tell: its "Other" consumables and trade goods hold all of these
-- (from the Forever client's item tables, build 1.60.1.71542, and Wowhead's Forever data)
local KIND = {}
Ids("2862 2863 2871 3239-3241 3824 3829 7964 7965 12404 12643 18262 20744-20750 23122 23123 211845 228980 232611 "
    .. "287978-287980", "oil", KIND)                                             -- sharpening stones, weightstones, oils
Ids("6529 6530 6532 6533 6811 7307 268880 291005", "lure", KIND)
Ids("4405-4407 10546 10548 18283 279272", "kit", KIND)                           -- scopes
Ids("5509-5514 9421 8007 8008 19004-19013 5232 16892 16893 16895 16896", "stone", KIND)   -- healthstones, mana gems, soulstones
Ids("18606 18607", "gadget", KIND)                                             -- Battle Standards
Ids("12662 20520 255663", "stone", KIND)                                         -- Demonic and Dark Runes, Windstones
Ids("2633 6452 6453 19440 255715-255722", "cure", KIND)                          -- anti-venoms, poultices, tourniquets
Ids("241650 247239-247242 282011", "healing", KIND)                              -- (the discolored ones, the restored one)
Ids("282013", "mana", KIND)
Ids("12190 20002", "potion", KIND)                                               -- Dreamless Sleep: no help in a fight
Ids("8956", "buff", KIND)                                                        -- Oil of Immolation, drunk
Ids("18984 18986 260823 260825", "gadget", KIND)                                 -- transporters, the glider
Ids("11474 12264 12529 23712 23713", "mount", KIND)                              -- pets the game calls junk
Ids("251524", "meat", KIND)
Ids("251525", "food", KIND)
Ids("264011-264160", "writ", KIND)
Ids("248206 262887-262890", "open", KIND)                                        -- sealed writs
Ids("8444 15869-15872", "key", KIND)                                             -- Executioner's, skeleton keys
Ids("774 818 1206 1210 1529 1705 3864 4611 5498 5500 7909 7910 7971 11382 11754 12361 12363 12364 12799 12800 "
    .. "13926 18335 248819 248820", "gem", KIND)
Ids("268415-268418", "seed", KIND)                                               -- for a Greenhouse

-- class reagents (space separated class tokens)
local CLASS_ITEMS = {
    [17031] = "MAGE", [17032] = "MAGE", [17020] = "MAGE", [17056] = "MAGE PRIEST",
    [17028] = "PRIEST", [17029] = "PRIEST",
    [17033] = "PALADIN", [21177] = "PALADIN",
    [5175] = "SHAMAN", [5176] = "SHAMAN", [5177] = "SHAMAN", [5178] = "SHAMAN",   -- the totems
    [17030] = "SHAMAN", [17057] = "SHAMAN", [17058] = "SHAMAN",
    [17021] = "DRUID", [17026] = "DRUID", [17034] = "DRUID", [17035] = "DRUID", [17036] = "DRUID",
    [17037] = "DRUID", [17038] = "DRUID",
    [6265] = "WARLOCK", [5565] = "WARLOCK", [16583] = "WARLOCK",
    [5140] = "ROGUE", [5530] = "ROGUE", [5060] = "ROGUE",
}
for _, id in ipairs({ 6947, 6949, 6950, 8926, 8927, 8928, 2892, 2893, 8984, 8985, 20844, 3775, 3776, 5237,
    6951, 9186, 10918, 10920, 10921, 10922, 217345, 217346, 217347, 226374, 234444 }) do
    CLASS_ITEMS[id] = "ROGUE"   -- poisons
end
for _, id in ipairs({ 2928, 2930, 5173, 8923, 8924 }) do CLASS_ITEMS[id] = "ROGUE" end   -- what they brew them from
ns.CLASS_ITEMS = CLASS_ITEMS

-- tools -> skill line. Gathering tools are always carried (fishing poles too: weapon subclass 20);
-- crafting tools only in the Crafting loadout (Flint and Tinder: for the Cooking recipes of the
-- campfire kits)
local GATHERING = { [2901] = 186, [7005] = 393, [273636] = 356 }   -- (a Chef's Knife prepares fish)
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
ns.WEAPONS = WEAPONS
local MANA_USER = { WARRIOR = false, ROGUE = false }
function ns.UsesMana(class) return MANA_USER[class] ~= false end
local POWER_USERS = { rage = { WARRIOR = true, DRUID = true }, energy = { ROGUE = true, DRUID = true } }
ns.POWER_USERS = POWER_USERS

-- trade goods subclass -> group, and the professions that use it
local MAT_GROUP = { [5] = "cloth", [6] = "leather", [7] = "metal", [8] = "meat", [9] = "herb", [10] = "elemental",
    [12] = "enchanting", [1] = "parts", [2] = "parts", [3] = "parts", [11] = "mats" }
local MAT_USERS = { cloth = { 197, 129 }, leather = { 165 }, metal = { 164, 202, 186 }, meat = { 185 },
    herb = { 171 }, elemental = CRAFTING, enchanting = { 333 }, parts = { 202 }, gem = CRAFTING,
    mats = { 171, 164, 333, 202, 165, 197, 185, 129 } }

---------------------------------------------------------------------------
-- Facts about an item, cached (ns.ForgetFacts clears them)
---------------------------------------------------------------------------

local facts, factCount, refNames = {}, 0, nil
local factKeys, unread = {}, {}   -- [itemID] = the keys its facts are kept under; [itemID] = asked for, not loaded yet

-- all of them, or one item's (its data just came in); says whether there was anything to forget or to read again
function ns.ForgetFacts(itemID)
    if not itemID then
        wipe(facts)
        wipe(factKeys)
        wipe(unread)
        factCount = 0
        return true
    end
    local known = unread[itemID] or false
    unread[itemID] = nil
    for key in pairs(factKeys[itemID] or {}) do
        known = true
        facts[key] = nil
        factCount = factCount - 1
    end
    factKeys[itemID] = nil
    return known
end

-- an item a window shows and whose data the game has not loaded: its arrival is a reason to look again
function ns.AwaitItem(itemID)
    unread[itemID] = true
end

local function SpellName(id)
    if C_Spell and C_Spell.GetSpellName then return C_Spell.GetSpellName(id) end
    if GetSpellInfo then return (GetSpellInfo(id)) end
end

local function Has(text, part)
    return text and part and part ~= "" and text:find(part, 1, true) ~= nil
end

-- what kind of consumable it is (nil: not one)
local function Kind(classID, sub, spellID, spellName, itemID)
    if classID ~= 0 then return nil end
    local known = KIND[itemID or 0]
    if known then return known end
    if not refNames then
        refNames = {}
        for key, id in pairs(REFERENCE) do refNames[key] = SpellName(id) end
    end
    if sub == 7 then return "bandage" end
    if sub == 5 then
        return (spellID == REFERENCE.drink or Has(spellName, refNames.drink)) and "drink" or "food"
    end
    if Has(spellName, refNames.stone) then return "stone" end
    if HEALING[spellID] or Has(spellName, refNames.heal) then return "healing" end
    if MANA[spellID] or Has(spellName, refNames.mana) then return "mana" end
    if RAGE[spellID] then return "rage" end
    if ENERGY[spellID] then return "energy" end
    if sub == 4 then return "scroll" end
    if sub == 1 then return "potion" end
    if sub == 2 or sub == 3 then return "buff" end
    if sub == 6 then return "kit" end
    if sub == 15 then return "oil" end
    if sub == 0 then return "explosive" end
    if sub == 14 then return "gadget" end
    return nil
end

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
    -- ("Requires Engineering" with no points: a blueprint, a tool)
    local skillOnly = Pattern(ITEM_REQ_SKILL or "Requires %s")
    local known = ITEM_SPELL_KNOWN or "Already known"
    for i, line in ipairs(data.lines) do
        if TooltipUtil and TooltipUtil.SurfaceArgs then pcall(TooltipUtil.SurfaceArgs, line) end
        local text, color = line.leftText, line.leftColor
        local slots = f.classID == 1 and type(text) == "string" and slotsPattern and text:match(slotsPattern)
        if slots then f.slots = tonumber(slots) end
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
        if ITEM_STARTS_QUEST and text == ITEM_STARTS_QUEST then f.startsQuest = true end
        -- the skill it needs, red or not: on Forever bandages have no level and all have item level 1,
        -- so this is what tells a better one from a worse one
        -- (an if, not "a and text:match()": that would keep the first capture only)
        if i > 1 and type(text) == "string" and skill then
            local name, points = text:match(skill)
            if points then f.skillName, f.skillReq = name, tonumber(points) end
            if not points and skillOnly then
                local only = text:match(skillOnly)
                if only and ns.ProfessionLine(only) then f.skillName = only end
            end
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
    end
    return true
end

-- f = { itemID, name, quality, classID, subClassID, equipLoc, ilvl, reqLevel, price, maxStack,
--       isReagent, spellID, kind, red, slots (bag size), skillReq ("Requires First Aid (150)") }
function ns.Facts(itemID, link)
    local cacheKey = link or itemID
    local f = facts[cacheKey]
    if f then return f end
    f = { itemID = itemID, name = "", quality = 1, classID = 99, subClassID = 0, equipLoc = "", ilvl = 0,
        reqLevel = 0, price = 0, maxStack = 1, red = {} }
    if C_Item and C_Item.GetItemInfoInstant then
        local _, _, _, loc, _, classID, sub = C_Item.GetItemInfoInstant(link or itemID)
        f.classID, f.subClassID, f.equipLoc = classID or 99, sub or 0, loc or ""
    end
    local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local name, _, quality, ilvl, minLevel, _, _, stack, loc, _, price, _, _, _, _, _, reagent = getInfo(link or itemID)
    if not name then   -- not loaded yet: asked again next time
        unread[itemID] = true
        return f
    end
    f.name, f.quality, f.ilvl, f.reqLevel, f.maxStack = name, quality or 1, ilvl or 0, minLevel or 0, stack or 1
    f.reqLevelKnown = type(minLevel) == "number"
    f.price, f.vendorPriceKnown, f.isReagent, f.equipLoc = price or 0, type(price) == "number",
        reagent and true or false, loc or f.equipLoc
    local getSpell = (C_Item and C_Item.GetItemSpell) or GetItemSpell
    if getSpell then
        local spellName, spellID = getSpell(link or itemID)
        f.spellID, f.spellName = spellID, spellName
    end
    f.kind = Kind(f.classID, f.subClassID, f.spellID, f.spellName, itemID)
    -- every item's: a library book is a "reagent" to the game (0.1.197 read only some kinds)
    local tooltipReady = ScanTooltip(itemID, link, f)
    if not link and (f.classID == 2 or f.classID == 4) then f.classesComplete = false end
    if tooltipReady then
        if factCount >= 2048 then ns.ForgetFacts() end
        facts[cacheKey] = f
        factCount = factCount + 1
        factKeys[itemID] = factKeys[itemID] or {}
        factKeys[itemID][cacheKey] = true
    else
        unread[itemID] = true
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

-- the skill line of a profession by its name in the game's language (yours by GetProfessionInfo, the others by
-- the client's own names, English where it has none)
local lines
function ns.ProfessionLine(name)
    if not lines then
        lines = {}
        for key, id in pairs(PROF) do
            local english = key:sub(1, 1) .. key:sub(2):lower():gsub("_(%a)", function(c) return " " .. c:upper() end)
            lines[english] = id
            local ok, own = pcall(function() return C_TradeSkillUI.GetTradeSkillDisplayName(id) end)
            if ok and type(own) == "string" and own ~= "" then lines[own] = id end
        end
    end
    if lines[name] then return lines[name] end
    local _, byName = ns.Professions()
    return byName[name]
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

function ns.FreePercent(mode)
    mode = mode or ns.LoadoutMode()
    return FREE[mode] or 0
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
    local requiredLevels = {}
    moneySeen = GetMoney and GetMoney() or 0
    local pockets = ns.Pockets()
    return {
        money = moneySeen,
        ahShare = ns.AHShare(),
        auction = ns.AuctionOn() and not ns.Enchanted(),   -- (Light keeps the scan, but decides nothing by auction prices)
        class = class,
        level = level,
        profs = profs,
        profByName = byName,
        mode = mode,
        pockets = pockets,
        others = ns.SendTargets(),
        gearTags = ns.db.gearRoles and ns.db.gearRoles[ns.CharKey()],
        gearTagsByChar = ns.db.gearRoles,
        mats = ns.db.profMats[ns.CharKey()],
        learned = ns.db.recipes and ns.db.recipes[ns.CharKey()],
        reagentBag = C_Container.GetContainerNumSlots((NUM_BAG_SLOTS or 4) + 1) or 0,
        QuestState = function(e) return ns.QuestState and ns.QuestState(e) or nil end,
        IndexQuests = ns.IndexItems,
        campMats = ns.CampMats(ns.db.recipes and ns.db.recipes[ns.CharKey()], function(prof) return byName[prof] ~= nil end),
        smallestBag = SmallestBag(),
        RequiredLevel = function(link)
            if requiredLevels[link] == nil then
                local getInfo = C_Item and C_Item.GetItemInfo or GetItemInfo
                local level = getInfo and select(5, getInfo(link))
                requiredLevels[link] = type(level) == "number" and level or false
            end
            return requiredLevels[link] or nil
        end,
        Name = function(key)
            local c = ns.db.chars and ns.db.chars[key]
            return c and c.name or (key and key:match("^(.-)%-")) or key
        end,
        AHPrice = function(itemID) return ns.AHPrice and ns.AHPrice(itemID) end,
        AuctionSeen = function(itemID, link) return ns.AuctionSeen and ns.AuctionSeen(itemID, link) end,
    }
end

---------------------------------------------------------------------------
-- What an item is (pure)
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

-- does a profession of yours need this material: "mine" | "other" (its recipes, once its window was open; else
-- what the profession is known to use), and why
function ns.MaterialFit(e, ctx)
    local users = KIND[e.itemID] == "seed" and { PROF.HERBALISM } or MAT_USERS[e.base] or {}
    if ctx.campMats and ctx.campMats[e.itemID] then return "mine", "For your camp recipes." end
    local mine = {}
    for _, id in ipairs(users) do
        if ctx.profs and ctx.profs[id] then table.insert(mine, id) end
    end
    -- (a recipe of any profession of yours that names it counts, whatever kind of material it is)
    local unknown, later = false, nil
    local names = {}
    for name in pairs(ctx.mats or {}) do table.insert(names, name) end
    table.sort(names)
    for _, name in ipairs(names) do
        local set, id = ctx.mats[name], ctx.profByName and ctx.profByName[name]
        if id and set[e.itemID] == true then return "mine", "Your " .. name .. " recipes still use it." end
        if id and set[e.itemID] then later = name end
    end
    if later then return "mine", "For a " .. later .. " recipe you haven't learned yet." end
    -- (owner, 2026-12-25: Leaded Vial "not my profession" with two First Aid recipes known that take it, both grey)
    -- vials, dyes, thread and the like: what a recipe you know takes stays yours, skill points or not
    if e.base == "mats" then
        for _, recipe in pairs(ctx.learned or {}) do
            if ctx.profByName and ctx.profByName[recipe.prof] then
                for _, reagent in ipairs(recipe.reagents or {}) do
                    if reagent == e.itemID then return "mine", "A " .. recipe.prof .. " recipe you know takes it." end
                end
            end
        end
    end
    -- (owner, 2026-12-20: what Forever's recipes use, whoever teaches them: a recipe taught by an item or a drop is not in
    -- your profession window until you learn it) a profession of yours with a recipe that still gives a skill point
    local range, have = ns.MATERIAL_SKILLS and ns.MATERIAL_SKILLS[e.itemID], nil
    if range and ctx.profs then
        local lines = {}
        for line in pairs(range) do table.insert(lines, line) end
        table.sort(lines)
        for _, line in ipairs(lines) do
            local p = ctx.profs[line]
            if p then
                have = true
                if (p.rank or 0) < range[line][2] then
                    return "mine", ProfName(ctx, line) .. " recipes use it up to skill " .. range[line][2] .. "."
                end
            end
        end
        if have then return "other", "No skill points from it any more." end
    end
    if #mine == 0 then return "other", "None of your professions use it." end
    for _, id in ipairs(mine) do
        if not (ctx.mats and ctx.mats[ProfName(ctx, id)]) then unknown = true end
    end
    if unknown then return "mine", ProfName(ctx, mine[1]) .. " uses it." end
    return "other", "No skill points from it any more."
end

-- the profession a gathering or crafting tool is for, nil for anything else
function ns.ToolProfession(itemID, f)
    if f and f.classID == 2 and f.subClassID == 20 then return PROF.FISHING end
    return GATHERING[itemID] or CRAFTING_TOOLS[itemID]
end

-- Library books (owner): every one says so on its tooltip. Any class hands them in to the
-- librarian; until then the Bank list keeps them. In the librarian's city you are asked whether to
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

-- what a library book is for, and whether you said to take them out, here in the librarian's city
local function Book()
    local who = Librarian()
    if not who then return "Library book: turn it in to a librarian.", false end
    if take and AtLibrary(who) then return "Library book: " .. who.name .. " is here in " .. who.city .. ".", true end
    return "Library book for " .. who.name .. " in " .. who.city .. ".", false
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

-- what it is, by the game's facts alone: its category, and a word the tooltip can add
local function Category(e)
    local f = e.f
    local id, class, sub = e.itemID, f.classID, f.subClassID
    local kind = KIND[id]
    if id == HEARTHSTONE then return "hearthstone" end
    -- (some sealed crates and the writs are quest items: their own words, never a quest item to throw away)
    local waylaid = WAYLAID[id] or (f.crate and "fill")
    -- (owner, 2026-12-20: "that is not what the addon is about") what an item is for is not told in its tooltip
    if waylaid then return "waylaid" end
    if kind == "writ" then return "writ" end
    -- (owner, 2026-12-21) a page or a book of a quest series: its own category, whether or not a quest wants it
    if ns.SERIES_OF[id] then return ns.SERIES_OF[id] end
    -- (before the quest items: Alterac Valley's turn-ins are quest items to the game)
    if ns.BG_ITEMS[id] then return ns.BG_ITEMS[id] end
    -- (owner, 2026-12-20) "This Item Begins a Quest": a quest item, before its quest is taken too
    if f.startsQuest then return "quest" end
    local note = ns.NOTES and ns.NOTES[id]
    if e.quest or class == 12 or (note and note.verdict == "junk") then return "quest" end
    if f.locked then return "lockbox" end
    if kind == "open" or e.loot then return "open" end
    if f.book then return "book", (Book()) end   -- (where to hand it in: that is the addon's own business)
    if e.quality == 0 then return "junk" end
    local tool = ns.ToolProfession(id, f)
    if tool then return (tool == PROF.FISHING or GATHERING[id]) and "gathering" or "crafting" end
    if CAMP_KEEP[id] or (id >= CAMP_FIRST and id <= CAMP_LAST) then return "camping" end
    if CLASS_ITEMS[id] then return "classitem" end
    if kind == "seed" then return "herb" end
    if kind and ns.GROUP[kind] then return kind end
    if class == 13 then return "key" end
    if class == 6 then return "ammo" end
    if class == 1 or class == 11 then return "container" end
    if class == 2 then return "weapon" end
    if class == 4 then return "armor" end
    if class == 9 then return "recipe" end
    if class == 0 then
        local use = f.kind
        if use == "energy" then use = "rage" end
        return ns.GROUP[use or ""] and use or "other"
    end
    if class == 3 then return "gem" end
    if class == 7 then
        if sub == 11 and f.spellID and not f.isReagent then return "other" end
        return MAT_GROUP[sub] or "mats"
    end
    if class == 15 and (sub == 2 or sub == 5) then return "mount" end
    if (class == 15 or class == 5) and f.isReagent then return "mats" end
    return "other"
end

-- (pure) an entry's group, what it is whoever it is for, and a word about it. The group is the same, but
-- something only other classes can use is theirs ("Mage items")
function ns.Judge(e, ctx)
    local base, why = Category(e)
    local f, class = e.f, ctx and ctx.class
    if class and base ~= "quest" and base ~= "junk" and ns.CompleteClassRestriction(f) then
        local mine, names = false, {}
        for _, token in ipairs(f.classes) do
            if token == class then mine = true end
            table.insert(names, ClassName(token))
        end
        if not mine then return "for_" .. f.classes[1], base, "Only for " .. table.concat(names, " and ") .. "." end
    end
    return base, base, why
end

---------------------------------------------------------------------------
-- All entries at once: what each is, then your lists. e = { itemID, f = ns.Facts, count, quality, bound,
-- quest, loot, slots }; sets e.group, e.base, e.place, e.reason, e.sellTo, e.yours, e.discard
---------------------------------------------------------------------------

-- "vendor" | "ah" | nil, and why that one (owner, 0.1.302: always, also on your Sell list)
local function SellTo(e, ctx)
    local f = e.f
    local vendor = f.price or 0
    -- (owner, 2026-12-27) your Sell list's group says where; the third result: it can't be sold there
    if e.sellOnly == "vendor" then
        if vendor > 0 then return "vendor", "Your Sell list: a vendor only." end
        return nil, "No vendor buys it, and your list says a vendor only: left alone.", true
    elseif e.sellOnly == "ah" then
        if ctx.auction ~= false and not e.bound and e.quality ~= 0 then return "ah", "Your Sell list: the auction house only." end
        return nil, "Your list says auction only, and it can't go there: left alone.", true
    end
    -- (the auction logic off: for sale is for sale, the vendor window or the auction house says what happens)
    if ctx.auction == false then return "vendor" end
    if e.bound then return vendor > 0 and "vendor" or nil, vendor > 0 and "Bound to you: only a vendor takes it." or nil end
    if e.quality == 0 then return vendor > 0 and "vendor" or nil, vendor > 0 and "Junk: a vendor takes it." or nil end
    -- scanned prices decide
    local ah = ctx.AHPrice and ctx.AHPrice(ns.PriceKey and ns.PriceKey(e.itemID, e.link) or e.itemID)
    if ah then
        if vendor <= 0 then return "ah", "No vendor buys it." end
        local net = ah * AH_CUT
        if net <= vendor then return "vendor", "A vendor pays more." end
        local gain = math.floor((net - vendor) * (e.total or e.count or 1))
        if gain < 1 then return "vendor", "Same at auction." end
        local more = ns.Money(gain) .. " more at auction."
        e.ahMore = more   -- (the tooltip says it again with your own price at the auction house)
        if net >= vendor * AH_MARGIN and gain >= ns.AHMinGain(ctx.money, ctx.ahShare) then return "ah", more end
        return "vendor", "Only " .. more
    end
    -- (owner, 2026-12-27: "what I never saw there is probably worth just that, but it may be very rare") not once in enough
    -- scans: a plain thing goes to the vendor, a rare one or a recipe stays for you to decide. Neither is ticked by itself
    if vendor > 0 and ctx.AuctionSeen and ctx.AuctionSeen(e.itemID, e.link) == "never" then
        e.neverSeen = true
        if e.quality >= 3 or f.classID == 9 then return "ah", "Never seen at auction: rare, or nobody wants it. You decide." end
        return "vendor", "Never seen at auction: a vendor, most likely."
    end
    -- no prices yet: by kind
    local unknown = "No auction prices for it yet"
    if f.classID == 7 or f.classID == 3 or f.classID == 9 then
        return "ah", unknown .. ": things like it sell well at auction."
    end
    if e.quality >= 2 and (f.classID == 2 or f.classID == 4) then
        return "ah", unknown .. ": gear of this quality sells well at auction."
    end
    if vendor <= 0 then
        if e.quality >= 2 and not e.quest then return "ah", "No vendor buys it." end
        return nil
    end
    return "vendor", unknown .. ": a vendor, to be safe."
end

local QUEST_STATE = { old = 1, inactive = 2, active = 3 }

function ns.Decide(entries, ctx)
    local totals, quests = {}, {}
    ctx.sendTurn = {}   -- (a Send list's people take turns: ns.ApplyLists)
    for _, e in ipairs(entries) do totals[e.itemID] = (totals[e.itemID] or 0) + (e.count or 1) end
    local ids = {}
    for i, e in ipairs(entries) do
        e.total, e.order = totals[e.itemID], i
        e.fits, e.fitsFor, e.gearAdvice, e.gearFor = nil, nil, nil, nil
        e.group, e.base, e.why = ns.Judge(e, ctx)
        if e.base == "quest" then table.insert(ids, e.itemID) end
    end
    if ctx.QuestState then
        if ctx.IndexQuests and #ids > 0 then ctx.IndexQuests(ids) end
        for _, e in ipairs(entries) do
            -- (every stack of an item is in the same quest: the one that says most speaks for all)
            local state = e.base == "quest" and ctx.QuestState(e)
            if state and (QUEST_STATE[state] or 0) > (QUEST_STATE[quests[e.itemID] or ""] or 0) then quests[e.itemID] = state end
        end
        for _, e in ipairs(entries) do e.questState = e.base == "quest" and quests[e.itemID] or nil end
    end
    -- the best supply of each kind that you own: where "my level" has nothing, it is yours (Filters.lua)
    ctx.bestSupply = nil
    if ns.RawSupplyFit and ns.db and ns.db.bestIsMine ~= false then
        local best = {}
        for _, e in ipairs(entries) do
            local family = ns.FamilyOfBase and ns.FamilyOfBase(e.base)
            if family and family.fits == "level" and e.base ~= "weapon" and e.base ~= "armor" and ns.FilterLoaded(e.f) then
                local fit = ns.RawSupplyFit(e, ctx)
                if fit == "mine" or fit == "below" then best[e.base] = math.max(best[e.base] or 0, ns.SupplyRank(e)) end
            end
        end
        ctx.bestSupply = best
    end
    ns.ApplyLists(entries, ctx, ctx.Name)
    for _, e in ipairs(entries) do
        if e.base == "book" and select(2, Book()) then
            e.place, e.reason, e.yours, e.sendTo, e.sendName = "bags", e.why, true, nil, nil   -- (you said so, here in the city)
        elseif e.why then
            e.reason = e.reason .. " " .. e.why
        end
        e.sellTo, e.discard, e.neverSeen = nil, nil, nil
        if e.place == "sell" and e.questState == "active" then
            -- (nothing a quest in your log uses is sold or thrown away, whatever list it is on)
            e.place = "stay"
            e.reason = e.reason .. " A quest in your log uses it: left alone until that is done."
        elseif e.place == "sell" then
            -- (owner, 0.1.302: on your Sell list too: why a vendor or the auction house)
            local why, blocked
            e.sellTo, why, blocked = SellTo(e, ctx)
            -- (owner, 2026-12-20: an old quest item on the Sell list is to be destroyed) what nobody buys is marked to throw
            -- away; nothing is ever deleted without your click
            if blocked then
                e.place = "stay"
            elseif not e.sellTo and e.f.name and e.f.name ~= "" then
                e.discard = true
                why = "Nobody buys it: throw it away, or put it on another list."
            end
            e.reason = e.reason .. " " .. (why or "")
        end
    end
    return entries
end

---------------------------------------------------------------------------
-- What they can use (owner, 0.1.267): the filter of a Send list. What your Sell list would sell goes to
-- the list's people instead when one of them has a use for it: a material their recipes need (one that
-- still gives skill first), a recipe of a profession they have, something for their class, gear tagged for
-- them; a lockbox for a rogue. Never what is bound to you, quest items or grey items.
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

-- (pure) which of these people (their keys; nil = anyone you can mail) has a use for an entry: key, name,
-- why; nil when none
function ns.SendTo(e, ctx, people)
    local lockbox = e.group == "lockbox"
    if e.bound or e.quest or (e.quality or 1) == 0 then return nil end
    local f = e.f
    local equipment = f and (f.classID == 2 or f.classID == 4)
    local among
    if people then
        among = {}
        for _, key in ipairs(people) do among[key] = true end
    end
    local best, bestRank, bestWhy
    for _, o in ipairs(ctx.others or {}) do
        local rank, why
        local here = not among or among[o.key]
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
        if here and rank and (not bestRank or rank > bestRank) then best, bestRank, bestWhy = o, rank, why end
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
        slots = f.slots, loot = info.hasLoot and true or nil,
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
local KEPT = { "itemID", "bag", "slot", "link", "icon", "count", "quality", "bound", "quest", "loot" }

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
-- = entry } } }, nil if never seen. key: the character (default: you)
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
    if not (list and shape) then return end
    local items = {}
    for _, rec in ipairs(list) do
        items[rec.bag] = items[rec.bag] or {}
        items[rec.bag][rec.slot] = rec
    end
    return { tabs = shape.tabs, max = shape.max, items = items, cost = shape.cost }
end

-- The picture an empty slot shows of the bag it lies in, as the game's combined bag does (UI.EmptyBagLook).
-- which: "bags" / "char"; i: the bag's place in the layout (the first is the backpack or the bank itself);
-- tab: it. nil: the bag is not known, or the warband bank, whose slots have a look of their own
function ns.SlotPicture(which, i, tab)
    if which == "warband" or not tab then return nil end
    if i > 1 then return tab.icon end
    return which == "bags" and ns.UI.BACKPACK_SLOT or ns.UI.BlizzardIcon("bank")
end

-- the same for a slot of your open bank, by its bag id
function ns.BankSlotPicture(bag)
    local shape = ns.db.bankTabs and ns.db.bankTabs[ns.CharKey()]
    for i, tab in ipairs(shape and shape.tabs or {}) do
        if tab.bag == bag then return ns.SlotPicture("char", i, tab) end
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

-- what the bags (and the open bank) decide, per "bag:slot", kept until something changes
local places, dirty, decided, discard = {}, true
local rebuiltAt   -- when they were last decided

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
    decided, discard = ns.Evaluate(bags, nil, bank), {}
    for _, e in ipairs(decided) do
        if e.discard then discard[e.itemID] = true end
        if e.bag and live[e.bag] and (not e.decisionBankType or e.bankLive) then
            local key = e.bag .. ":" .. e.slot
            if not places[key] then places[key] = e end
        end
    end
    dirty, rebuiltAt = false, GetTime()
    -- (the quest marks: how far the quest of a carried item is)
    for _, e in pairs(places) do
        if carried[e.bag] then
            e.active = e.quest and not e.discard and ns.QuestInUse(e.bag, e.slot, e.itemID, e.f.name) or nil
        end
    end
end

-- (owner, 2026-12-19: during a scan some coin marks vanished) while an auction scan runs the game is busy
-- loading the item data of every auction, and what it still knows of your own items can be missing for a
-- moment: the decisions made before the scan stay as they are, and are made again when it ends
local function Stale()
    return dirty and ns.ScanRunning() and next(places) ~= nil
end

-- Read-only shared view for displays that use the same bags-and-bank context as PlaceOf.
function ns.DecisionSnapshot()
    if dirty and not Stale() then Rebuild() end
    return decided, discard
end

function ns.PlaceOf(bag, slot)
    if dirty and not Stale() then Rebuild() end
    return places[bag .. ":" .. slot]
end

-- the same for what is drawn on the slots. The game redraws them after every single lock and bag event, a dozen in one
-- frame while a pack or a sort runs, and each made all the decisions again: here once a frame is enough, and four times a
-- second while items are being moved (the refresh after the last event puts right what was left)
local SHOWN_EVERY = 0.25
function ns.ShownPlace(bag, slot)
    if dirty and not Stale() then
        local since = rebuiltAt and GetTime() - rebuiltAt or math.huge
        if since >= SHOWN_EVERY or (since > 0 and not ns.InventoryBusy()) then Rebuild() end
    end
    return places[bag .. ":" .. slot]
end

function ns.MarkDirty()
    dirty, rebuiltAt = true, nil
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
    "LEARNED_SPELL_IN_SKILL_LINE", "PLAYER_EQUIPMENT_CHANGED", "BANKFRAME_OPENED", "BANKFRAME_CLOSED",
    "PLAYERBANKSLOTS_CHANGED", "QUEST_LOG_UPDATE", "QUEST_ACCEPTED", "QUEST_REMOVED", "QUEST_TURNED_IN", "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "GET_ITEM_INFO_RECEIVED", "ITEM_DATA_LOAD_RESULT", "PLAYER_MONEY" }) do
    pcall(events.RegisterEvent, events, event)
end
local scanQueued, refreshQueued, bagsChanged, bankOpened = false, false, true, false
local questSeen
events:SetScript("OnEvent", function(self, event, arg1, loaded)
    local itemData = event == "GET_ITEM_INFO_RECEIVED" or event == "ITEM_DATA_LOAD_RESULT"
    -- (a running auction scan: the game sends item data for every auction it reads; the bags are redrawn once when it ends)
    if itemData and ns.ScanRunning() then return end
    -- (the game loads item data all the time, an auction house page or a vendor's goods: only an item Bag Buddy has
    -- read, or waits for, is a reason to decide again)
    if itemData and (loaded == false or not ns.ForgetFacts(arg1)) then return end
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
        or event == "LEARNED_SPELL_IN_SKILL_LINE" then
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
    ns.MarkDirty()
    ns.Fire("placesChanged")
end)

ns.On("loaded", function()
    local db = ns.db
    db.profMats = db.profMats or {} -- [Name-Realm][profession name] = { [itemID] = true }
end)

---------------------------------------------------------------------------
-- One tooltip line for items Bag Buddy would bank, sell or throw away
---------------------------------------------------------------------------

local PLACE_COLOR = { bags = "ff40ff40", bank = "ffffd100", sell = "ffff8040", stay = "ff9d9d9d", send = "ff66ccff" }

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
local vendorSeen = {}

-- (owner, 2026-12-27: "show the price it decides auction or vendor by") what the auction house pays you for count of an
-- item, after its cut: the number held against the vendor's (SellTo), and the one the tooltip and the cards show
function ns.AuctionPays(itemID, count)
    local unit = ns.AHPrice and ns.AHPrice(itemID)
    return unit and math.floor(unit * (count or 1) * AH_CUT + 0.5) or nil
end

function ns.PriceLines(itemID, count, link)
    if not itemID then return {} end
    local n = (count and count > 1) and count or 1
    local suffix = (n > 1 and (" |cff66ccffx" .. n .. "|r") or "") .. ":"
    local lines = {}
    local vendor = C_Item and C_Item.GetItemInfo and select(11, C_Item.GetItemInfo(itemID))
    -- (owner, 2026-12-20: the tooltip flickered while an auction scan ran: the game loads data of every auction and can
    -- answer nil for a moment for an item whose price it told before) the last price seen stands in for a missing one
    if vendor then vendorSeen[itemID] = vendor else vendor = vendorSeen[itemID] end
    if vendor and vendor > 0 then table.insert(lines, { "Vendor" .. suffix, vendor * n }) end
    -- at the auction house: what this very one is listed for, so the tooltip and the window beside it say the same
    local listed = ns.ListedUnit and ns.ListedUnit(link, itemID, vendor)
    local auction = listed and math.floor(listed * n * AH_CUT + 0.5)
        or ns.AuctionPays(ns.PriceKey and ns.PriceKey(itemID, link) or itemID, n)
    if auction then table.insert(lines, { "Auction" .. suffix, auction }) end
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

local function AddPrices(tooltip, itemID, count, link)
    if IsShiftKeyDown and IsShiftKeyDown() then count = 1 end   -- (owner: Shift for one item)
    local from = (tonumber((tooltip:NumLines())) or 0) + 1
    for _, line in ipairs(ns.PriceLines(itemID, count, link)) do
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

-- what a weapon or armor is good for, and how it compares with yours (Gear.lua)
local function AddGear(tooltip, itemID, link, at)
    local from = (tonumber((tooltip:NumLines())) or 0) + 1
    for _, line in ipairs(ns.GearTooltip(itemID, link, at)) do
        -- (short lines by themselves: never wrapped, the tooltip grows a little instead)
        if line[2] then tooltip:AddDoubleLine(line[1], line[2], 1, 1, 1, 1, 1, 1) else tooltip:AddLine(line[1], 1, 1, 1, false) end
    end
    EvenFont(tooltip, from)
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
local function AddVerdict(tooltip, what, reason, head)
    local from = (tonumber((tooltip:NumLines())) or 0) + 1
    tooltip:AddLine("|cff66ccffBag Buddy:|r " .. what, 1, 1, 1, true)
    -- (the list as its picture and the filter, no bullet; its name and group small under it)
    if head then tooltip:AddLine(head, 1, 1, 1, true) end
    for _, line in ipairs(ns.ReasonLines(reason)) do tooltip:AddLine("  \226\128\162 " .. line, 1, 1, 1, true) end
    EvenFont(tooltip, from)
end

-- is it one of our windows, or something in one (all of them are named BagBuddy...)
local function Ours(frame)
    for _ = 1, 20 do
        if not frame then return false end
        local name = frame.GetName and frame:GetName()
        if type(name) == "string" and name:find("^BagBuddy") then return true end
        frame = frame.GetParent and frame:GetParent()
    end
    return false
end

-- (owner, 2026-12-27: "the same tooltip as in the bag, everywhere") a window of ours shows an item with no slot of its own:
-- the decision made of that item of yours, the very one before another and a carried one before the bank's. Not for what is
-- worn (a bag in its slot) nor for another character's things
local function Mine(owner, link, itemID)
    if not itemID or owner.inv or owner.bagBuddyNotYours or not Ours(owner) then return nil end
    local best, top = nil, -1
    for _, e in ipairs(ns.DecisionSnapshot() or {}) do
        if e.itemID == itemID then
            local rank = (e.link == link and 2 or 0) + (e.decisionBankType and 0 or 1)
            if rank > top then best, top = e, rank end
        end
    end
    return best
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
    local link = info and info.hyperlink or data and data.hyperlink
    local mine = ns.Full() and not info and owner and not owner.bagBuddyVerdict and Mine(owner, link, data and data.id) or nil
    if mine then count, link = mine.count or 1, link or mine.link end
    if ns.ShowAHPrice() then AddPrices(tooltip, data and data.id, count, link) end
    if not ns.Full() then return end
    local seen = owner and owner.bagBuddyVerdict or mine
    if ns.ShowGear() then
        -- (which piece it is, so it is not held against itself: its slot, the remembered bank's, or the one you wear)
        AddGear(tooltip, data and data.id, link, { bag = bag or seen and seen.bag, slot = slot or seen and seen.slot,
            guid = data and data.guid })
    end
    if ns.db.showTooltip then
        -- every item of yours gets one: in the bags, the bank, and the remembered bank (BankView.lua)
        local e = seen
        if not e and bag and slot then e = ns.PlaceOf(bag, slot) end
        if e and e.discard then
            local done = e.questState == "old" and ns.DoneQuest(e)
            AddVerdict(tooltip, "|cffff4040" .. ns.PLACE_TEXT.trash .. "|r", e.reason .. (done and (" Quest already done: " .. done .. ".") or ""))
        elseif e and e.place == "stay" and not (e.hits and e.hits[1]) and ns.SimpleLists and ns.SimpleLists() then
            -- (owner, 2026-12-21: with no lists, or only the locked ones, "On none of your lists." on every item says nothing:
            -- the comment is back once a list takes the item, or the lists grow past simple)
        elseif e then
            local where = e.place == "sell" and (e.sellTo == "ah" and ns.PLACE_TEXT.auction or ns.PLACE_TEXT.vendor)
                or e.place == "send" and ("Send to " .. (e.sendName or "?"))
                or ns.PLACE_TEXT[e.place]
            local reason, head = e.reason, nil
            local listed = e.ahMore and ns.ListedUnit and ns.ListedUnit(link, e.itemID, e.f and e.f.price)
            local from, to = nil, nil
            if listed then from, to = reason:find(e.ahMore, 1, true) end
            if from then
                local gain = math.floor((listed * AH_CUT - (e.f.price or 0)) * (e.total or e.count or 1))
                reason = reason:sub(1, from - 1) .. (gain > 0 and (ns.Money(gain) .. " more at auction.") or "") .. reason:sub(to + 1)
            end
            if e.listOn and e.listLine and reason:sub(1, #e.listOn) == e.listOn then
                reason, head = reason:sub(#e.listOn + 1), e.listLine
            end
            AddVerdict(tooltip, "|c" .. (PLACE_COLOR[e.place] or "ffffffff") .. where .. "|r", reason, head)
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
    -- (owner, 2026-12-28: an error in a battleground) only an item's: rebuilt from our code, a player's or a
    -- creature's tooltip meets values only the game itself may read
    if not (GameTooltip and GameTooltip:IsShown() and GameTooltip.RefreshData and ns.db and ns.ShowAHPrice()) then return end
    local data = GameTooltip.GetPrimaryTooltipData and GameTooltip:GetPrimaryTooltipData()
    local item = Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item
    if data and item and data.type == item then pcall(GameTooltip.RefreshData, GameTooltip) end
end)
