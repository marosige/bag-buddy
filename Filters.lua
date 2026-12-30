--[[
Bag Buddy - the filters: everything a list can hold besides single items.

A filter is WHAT it is, and (if you like) WHICH of them: "Healing potions", "Healing potions: below my
level", "Recipes: already known", "Materials: not my professions". Its key is "<what>" or "<what>@<which>".

  what    a family ("parent:potions": potions, elixirs and scrolls), a category ("healing": ns.GROUPS) or
          a type ("subclass:9:7" First Aid recipes, "subclass:4:2" leather armor, "for_MAGE" mage items)
  which   the fit: is it for you? (ns.FIT_SETS)

The narrower one decides, whichever lists they are on: a type before a category before a family, and one
with a fit before the same one without. An item itself comes before all of them.

Nothing here moves or sells anything, and an item on none of your lists is left where it is.
]]

local ADDON, ns = ...

---------------------------------------------------------------------------
-- Which of them: the fits
---------------------------------------------------------------------------

-- how far below your level something still counts as yours
local SUPPLY_LEVELS, GEAR_LEVELS, SKILL_POINTS = 15, 10, 75
ns.FILTER_RULES = { supplyLevels = SUPPLY_LEVELS, gearLevels = GEAR_LEVELS, skillPoints = SKILL_POINTS }

-- (owner, 2026-12-20: "a tick and a cross don't fit, one made set that feels like the game") four round badges of one make,
-- drawn by tools/make-fit-signs.py: a green gem, a gold up chevron, a blue down chevron, a red "no"
local SIGNS = "Interface\\AddOns\\BagBuddy\\"   -- (the files: fit-mine.tga, fit-other.tga, fit-above.tga, fit-below.tga, fit-all.tga)
local READY, NOT, UP, DOWN = SIGNS .. "fit-mine", SIGNS .. "fit-other", SIGNS .. "fit-above", SIGNS .. "fit-below"

-- label: after the category's name; about: one line for the tooltip; icon: the slot's small sign
ns.FIT_SETS = {
    level = {
        { key = "above", label = "above my level", icon = UP,
          about = "They need a higher level or more skill than you have. Gear only your class can wear at all (a druid: no mail or plate)." },
        { key = "mine", label = "my level", icon = READY,
          about = "You can use them now, and they are not far below you." },
        { key = "below", label = "below my level", icon = DOWN,
          about = "Supplies that need a level more than " .. SUPPLY_LEVELS .. " under yours, gear more than "
              .. GEAR_LEVELS .. " under, bandages " .. SKILL_POINTS .. " skill points under your First Aid." },
        { key = "other", label = "not for me", icon = NOT,
          about = "Your class or your professions can't use them. Gear your class can never wear (a druid: mail, plate, swords) is here, not above." },
    },
    recipe = {
        { key = "later", label = "can't learn yet", icon = UP, about = "Your profession, but your skill or level is too low to learn them yet." },
        { key = "can", label = "I can learn now", icon = READY, about = "Your profession and skill are enough." },
        { key = "known", label = "already known", icon = DOWN, about = "You have learned them already." },
        { key = "other", label = "not my professions", icon = NOT, about = "For a profession you don't have." },
    },
    craft = {
        { key = "mine", label = "my professions", icon = READY,
          about = "Your recipes still need them. Open each profession once so Bag Buddy knows your recipes." },
        { key = "other", label = "not my professions", icon = NOT,
          about = "None of your professions needs them, or only recipes that give no skill any more." },
    },
    class = {
        { key = "mine", label = "my class", icon = READY, about = "Your class can use them." },
        { key = "other", label = "other classes", icon = NOT, about = "Only other classes can use them." },
    },
    bag = {
        { key = "above", label = "bigger than mine", icon = UP, about = "Bigger than the smallest bag you use." },
        { key = "mine", label = "as big as mine", icon = READY, about = "Exactly as big as the smallest bag you use: it gains you nothing." },
        { key = "below", label = "smaller than mine", icon = DOWN, about = "Smaller than the smallest bag you use." },
        { key = "other", label = "not for me", icon = NOT, about = "Quivers and ammo pouches: only a hunter has any use for them." },
    },
    quest = {
        { key = "active", label = "active", icon = "Interface\\GossipFrame\\AvailableQuestIcon",
          about = "A quest in your log uses them." },
        { key = "inactive", label = "not in my log", icon = UP,
          about = "Their quest is not in your log: not taken yet, abandoned, or not known." },
        { key = "old", label = "quest done", icon = NOT,
          about = "Every quest known for them is done. On the Sell list, what nobody buys is marked to throw away." },
    },
    waylaid = {
        -- (owner, 2026-12-20: the orange arrow up is always above the yellow one, as in the other sets)
        { key = "fill", label = "to fill", icon = UP, about = "Supply crates that wait for their materials." },
        { key = "sealed", label = "ready to deliver", icon = READY, about = "For your faction's trade representative." },
    },
    -- (Gear.lua: against the best you own for the role in the same place, worn, in the bags or in the bank)
    gear = {
        { key = "better", label = "better", icon = UP,
          about = "Clearly better for one of your roles than anything you own for that place." },
        { key = "same", label = "about as good", icon = READY,
          about = "Better in some things and worse in others, or too close to say. Effects and sets are here too." },
        { key = "worse", label = "worse", icon = DOWN,
          about = "Clearly worse for every role of yours than something you own, worn, in your bags or in the bank." },
        { key = "other", label = "not for my roles", icon = NOT,
          about = "Your class can't use it, or its stats are for roles you don't play (Settings > Your gear > Your roles)." },
    },
}
-- the same without "not for me", for what everyone can use
ns.FIT_SETS.level3 = { ns.FIT_SETS.level[1], ns.FIT_SETS.level[2], ns.FIT_SETS.level[3] }
-- one profession's recipes: whose they are is in the name
ns.FIT_SETS.recipe3 = { ns.FIT_SETS.recipe[1], ns.FIT_SETS.recipe[2], ns.FIT_SETS.recipe[3] }
-- which rule works each of them out
local READS = { level3 = "level", recipe3 = "recipe" }

---------------------------------------------------------------------------
-- What it is: the tree, in the order of the menus (what most people reach for and sort by first)
---------------------------------------------------------------------------

local ICONS = "Interface\\Icons\\"
local CLASSICON = "Interface\\Icons\\ClassIcon_"

ns.FAMILIES = {
    { id = "food", label = "Food and drink", fits = "level", icon = "INV_Misc_Food_15", cats = { "food", "drink" } },
    { id = "potions", label = "Potions, elixirs and scrolls", fits = "level", icon = "INV_Potion_51",
      cats = { "healing", "mana", "rage", "buff", "scroll", "potion" } },
    { id = "aid", label = "Bandages and cures", fits = "level", icon = "INV_Misc_Bandage_15",
      cats = { "bandage", "stone", "cure" } },
    { id = "combat", label = "Combat supplies", fits = "level", icon = "INV_Misc_Bomb_08",
      cats = { "ammo", "oil", "kit", "explosive", "gadget" } },
    { id = "quest", label = "Quest items and deliveries", icon = "INV_Misc_Note_02",
      cats = { "greenhills", "shredder", "quest", "writ", "waylaid", "book" } },
    { id = "pvp", label = "Battlegrounds", icon = "INV_BannerPVP_02",
      cats = { "mark", "bg_wsg", "bg_ab", "bg_av", "bg_dsi" } },
    { id = "class", label = "Class items", fits = "class", icon = "INV_Misc_Dust_01", cats = { "classitem" }, types = {} },
    -- (owner, 2026-12-20: "the tent is not a material, my professions mean nothing for it") the campfire, chair and tent are
    -- one category of their own with no fits; the tools are another family, and they do ask for a profession
    { id = "camp", label = "Camping", icon = "Spell_Fire_Fire", cats = { "camping" } },
    { id = "tools", label = "Tools", fits = "craft", icon = "INV_Pick_02", cats = { "gathering", "crafting", "lure" } },
    { id = "gear", label = "Weapons and armor", fits = "level", icon = "INV_Chest_Chain", cats = { "weapon", "armor" },
      types = { "mygear", "role:tank", "role:healer", "role:caster", "role:melee", "role:ranged",
          "subclass:4:1", "subclass:4:2", "subclass:4:3", "subclass:4:4", "subclass:4:6", "cloak", "jewelry",
          "offhand", "shirt" } },
    { id = "recipes", label = "Recipes", icon = "INV_Scroll_03", cats = { "recipe" },
      types = { "subclass:9:6", "subclass:9:4", "subclass:9:5", "subclass:9:8", "subclass:9:3", "subclass:9:7",
          "subclass:9:9", "subclass:9:1", "subclass:9:2", "subclass:9:0" } },
    { id = "mats", label = "Materials", fits = "craft", icon = "INV_Fabric_Linen_01",
      cats = { "cloth", "leather", "metal", "herb", "meat", "elemental", "enchanting", "parts", "gem", "mats" } },
    { id = "other", label = "Everything else", icon = "INV_Misc_QuestionMark",
      cats = { "junk", "container", "open", "lockbox", "key", "mount", "other" } },
}

-- a category's fits and picture
local CATEGORY = {
    hearthstone = { icon = "INV_Misc_Rune_01" },
    food = { fits = "level3", icon = "INV_Misc_Food_15" }, drink = { fits = "level", icon = "INV_Drink_07" },
    healing = { fits = "level3", icon = "INV_Potion_51" }, mana = { fits = "level", icon = "INV_Potion_76" },
    rage = { fits = "level", icon = "INV_Potion_24" }, buff = { fits = "level3", icon = "INV_Potion_32" },
    scroll = { fits = "level3", icon = "INV_Scroll_01" }, potion = { fits = "level3", icon = "INV_Potion_60" },
    bandage = { fits = "level", icon = "INV_Misc_Bandage_15" }, stone = { fits = "level3", icon = "INV_Stone_04" },
    cure = { fits = "level", icon = "INV_Drink_14" },
    ammo = { fits = "level3", icon = "INV_Ammo_Arrow_02" }, oil = { fits = "level3", icon = "INV_Stone_SharpeningStone_05" },
    kit = { fits = "level3", icon = "INV_Misc_ArmorKit_17" }, explosive = { fits = "level", icon = "INV_Misc_Bomb_08" },
    gadget = { fits = "level", icon = "INV_Gizmo_02" },
    quest = { fits = "quest", icon = "INV_Misc_Note_02" }, writ = { icon = "INV_Scroll_08" },
    greenhills = { icon = "INV_Misc_Book_08" }, shredder = { icon = "INV_Misc_Book_09" },
    waylaid = { fits = "waylaid", icon = "INV_Crate_07" }, book = { icon = "INV_Misc_Book_09" },
    mark = { icon = "INV_Jewelry_Necklace_21" }, bg_wsg = { icon = "INV_Misc_Rune_07" },
    bg_ab = { icon = "INV_Jewelry_Amulet_07" }, bg_av = { icon = "INV_Jewelry_Necklace_21" },
    bg_dsi = { icon = "INV_BannerPVP_01" },
    classitem = { fits = "class", icon = "INV_Misc_Dust_01" },
    camping = { icon = "Spell_Fire_Fire" }, gathering = { fits = "craft", icon = "INV_Pick_02" },
    crafting = { fits = "craft", icon = "INV_Hammer_20" }, lure = { icon = "INV_Misc_Food_26" },
    weapon = { fits = "level", icon = "INV_Sword_04" }, armor = { fits = "level", icon = "INV_Chest_Chain" },
    recipe = { fits = "recipe", icon = "INV_Scroll_03" },
    cloth = { fits = "craft", icon = "INV_Fabric_Linen_01" }, leather = { fits = "craft", icon = "INV_Misc_LeatherScrap_03" },
    metal = { fits = "craft", icon = "INV_Ore_Copper_01" }, herb = { fits = "craft", icon = "INV_Misc_Herb_10" },
    meat = { fits = "craft", icon = "INV_Misc_Food_14" }, elemental = { fits = "craft", icon = "Spell_Fire_Volcano" },
    enchanting = { fits = "craft", icon = "INV_Enchant_DustStrange" }, parts = { fits = "craft", icon = "INV_Gizmo_01" },
    gem = { fits = "craft", icon = "INV_Misc_Gem_01" }, mats = { fits = "craft", icon = "INV_Misc_Gear_01" },
    junk = { icon = "INV_Misc_Bone_01" }, container = { fits = "bag", icon = "INV_Misc_Bag_07" },
    open = { icon = "INV_Box_01" }, lockbox = { icon = "INV_Misc_Ornatebox" }, key = { icon = "INV_Misc_Key_14" },
    mount = { icon = "Ability_Mount_RidingHorse" }, other = { icon = "INV_Misc_QuestionMark" },
}

local function Sub(class, sub)
    return function(e) return e.f.classID == class and e.f.subClassID == sub end
end
local function Loc(...)
    local set = {}
    for _, loc in ipairs({ ... }) do set["INVTYPE_" .. loc] = true end
    return function(e) return e.f.classID == 4 and set[e.f.equipLoc or ""] == true end
end
local Cloak = Loc("CLOAK")

-- the types: narrower than their category. has = is this item one
local TYPES = {
    -- (the game calls every cloak cloth armor: they have a type of their own)
    ["subclass:4:1"] = { label = "Cloth armor", icon = "INV_Chest_Cloth_21", fits = "level",
        has = function(e) return Sub(4, 1)(e) and not Cloak(e) and not Loc("BODY", "TABARD")(e) end },
    ["subclass:4:2"] = { label = "Leather armor", icon = "INV_Chest_Leather_09", fits = "level", has = Sub(4, 2) },
    ["subclass:4:3"] = { label = "Mail armor", icon = "INV_Chest_Chain_05", fits = "level", has = Sub(4, 3) },
    ["subclass:4:4"] = { label = "Plate armor", icon = "INV_Chest_Plate01", fits = "level", has = Sub(4, 4) },
    ["subclass:4:6"] = { label = "Shields", icon = "INV_Shield_04", fits = "level", has = Sub(4, 6) },
    cloak = { label = "Cloaks", icon = "INV_Misc_Cape_18", fits = "level", has = Cloak },
    jewelry = { label = "Rings, necklaces and trinkets", icon = "INV_Jewelry_Ring_03", fits = "level",
        has = Loc("FINGER", "NECK", "TRINKET") },
    offhand = { label = "Held items and relics", icon = "INV_Misc_Orb_01", fits = "level", has = Loc("HOLDABLE", "RELIC") },
    shirt = { label = "Shirts and tabards", icon = "INV_Shirt_Blue_01", has = Loc("BODY", "TABARD") },
}
for _, r in ipairs({ { 6, "Alchemy", "Trade_Alchemy" }, { 4, "Blacksmithing", "Trade_BlackSmithing" },
    { 5, "Cooking", "INV_Misc_Food_15" }, { 8, "Enchanting", "Trade_Engraving" },
    { 3, "Engineering", "Trade_Engineering" }, { 7, "First Aid", "Spell_Holy_SealOfSacrifice" },
    { 9, "Fishing", "Trade_Fishing" }, { 1, "Leatherworking", "INV_Misc_ArmorKit_17" },
    { 2, "Tailoring", "Trade_Tailoring" } }) do
    TYPES["subclass:9:" .. r[1]] = { label = r[2] .. " recipes", icon = r[3], fits = "recipe3", has = Sub(9, r[1]) }
end
TYPES["subclass:9:0"] = { label = "Other skill books", icon = "INV_Misc_Book_09", fits = "recipe", has = Sub(9, 0) }
-- weapon types: from the game's own names; a list gets one by dropping such a weapon
for sub, name in pairs({ [0] = "One-Handed Axes", [1] = "Two-Handed Axes", [2] = "Bows", [3] = "Guns",
    [4] = "One-Handed Maces", [5] = "Two-Handed Maces", [6] = "Polearms", [7] = "One-Handed Swords",
    [8] = "Two-Handed Swords", [10] = "Staves", [13] = "Fist Weapons", [15] = "Daggers", [16] = "Thrown",
    [18] = "Crossbows", [19] = "Wands" }) do
    local ok, own = pcall(function() return C_Item.GetItemSubClassInfo(2, sub) end)
    TYPES["subclass:2:" .. sub] = { label = ok and own or name, icon = "INV_Sword_04", fits = "level", has = Sub(2, sub) }
end

-- what gear is good for (Gear.lua): an item can be in several. Its stats not read yet: nil, not known
for _, r in ipairs(ns.GEAR_ROLES) do
    local role = r.key
    TYPES["role:" .. role] = { label = r.gear, icon = r.icon, fits = "level", stats = true,
        about = "Weapons and armor whose stats suit it. An item can be good for several roles.",
        has = function(e, ctx)
            if e.f.classID ~= 2 and e.f.classID ~= 4 then return false end
            local suits = ns.EntrySuits(e, ctx)
            if not suits then return suits end
            for _, key in ipairs(suits) do if key == role then return true end end
            return false
        end }
end
TYPES.mygear = { label = "Gear compared to mine", icon = "INV_Misc_Spyglass_02", fits = "gear", stats = true,
    about = "All weapons and armor with stats Bag Buddy could read.",
    has = function(e, ctx)
        if e.f.classID ~= 2 and e.f.classID ~= 4 then return false end
        local suits = ns.EntrySuits(e, ctx)
        return suits and true or suits
    end }

-- whose class an item is for: what its tooltip says, else the class reagents' list
local function ForClass(e, token)
    if ns.CompleteClassRestriction(e.f) then
        for _, t in ipairs(e.f.classes) do if t == token then return true end end
        return false
    end
    local classes = ns.CLASS_ITEMS[e.itemID]
    return classes ~= nil and (" " .. classes .. " "):find(" " .. token .. " ", 1, true) ~= nil
end
for _, token in ipairs(ns.CLASS_TOKENS) do
    TYPES["for_" .. token] = { label = ns.GROUP["for_" .. token].label, picture = CLASSICON .. (token:sub(1, 1) .. token:sub(2):lower()),
        has = function(e) return ForClass(e, token) end }
    for _, family in ipairs(ns.FAMILIES) do
        if family.id == "class" then table.insert(family.types, "for_" .. token) end
    end
end

-- every node by its key: { key, label, icon, level, fits, amount, has }
local NODES, FAMILY_OF = {}, {}
for _, family in ipairs(ns.FAMILIES) do
    for _, key in ipairs(family.cats) do FAMILY_OF[key] = family end
end
-- "best" = the best ones in so many stacks; "each" = so many stacks of every item; nil = no number
for _, g in ipairs(ns.GROUPS) do
    local c = CATEGORY[g.key]
    if c then
        local key = g.key
        NODES[key] = { key = key, label = g.label, icon = ICONS .. c.icon, level = 2, fits = c.fits, amount = g.amount,
            family = FAMILY_OF[key], has = function(e) return e.base == key end }
    end
end
for key, t in pairs(TYPES) do
    NODES[key] = { key = key, label = t.label, icon = t.picture or (ICONS .. t.icon), level = 3, fits = t.fits, has = t.has,
        about = t.about, stats = t.stats }
end
for _, family in ipairs(ns.FAMILIES) do
    for _, key in ipairs(family.types or {}) do NODES[key].family = family end
    -- (one category alone needs no broader one, "everything else" together says nothing)
    if #family.cats > 1 and family.id ~= "other" or family.id == "class" then
        local own = family
        family.key = "parent:" .. family.id
        local each = true
        for _, key in ipairs(family.cats) do if not ns.GROUP[key].amount then each = false end end
        NODES[family.key] = { key = family.key, label = family.label, icon = ICONS .. family.icon, level = 1,
            fits = family.fits, family = family, amount = each and "each" or nil,
            has = function(e)
                if own.id == "class" and ns.CompleteClassRestriction(e.f) then return true end
                return FAMILY_OF[e.base or ""] == own
            end }
    end
end
-- (owner, 2026-12-20: "the picture of a category is the first item everyone has at a low level") the supplies show the
-- picture of the item a level 1 character knows: the client's own icon of it, the drawn one stays where it has none
local FIRST_ITEM = { healing = 118, mana = 2455, buff = 2458, food = 117, drink = 159, bandage = 1251,
    ["parent:food"] = 117, ["parent:potions"] = 118, ["parent:aid"] = 1251 }
local function FirstIcons()
    if not (C_Item and C_Item.GetItemIconByID) then return end
    for key, id in pairs(FIRST_ITEM) do
        local icon = NODES[key] and C_Item.GetItemIconByID(id)
        if icon then NODES[key].icon = icon end
    end
end
for sub in pairs({ [0] = 1, [1] = 1, [2] = 1, [3] = 1, [4] = 1, [5] = 1, [6] = 1, [7] = 1, [8] = 1, [10] = 1, [13] = 1,
    [15] = 1, [16] = 1, [18] = 1, [19] = 1 }) do
    NODES["subclass:2:" .. sub].family = FAMILY_OF.weapon
end
-- the roles you tagged gear with (Gear.lua), and what the people of a Send list can use (ns.SendTo)
for _, r in ipairs(ns.GEAR_ROLES) do
    local role = r.key
    NODES["gear:role:" .. role] = { key = "gear:role:" .. role, label = "Gear you tagged " .. r.label,
        icon = ICONS .. "INV_Chest_Chain", level = 3, family = FAMILY_OF.armor, has = function(e, ctx)
            if e.f.classID ~= 2 and e.f.classID ~= 4 then return false end
            local tags = ctx and ctx.gearTags and ctx.gearTags[e.itemID]
            return tags ~= nil and tags[role] == true
        end }
end
NODES.use = { key = "use", label = "What they can use", icon = ICONS .. "INV_Letter_15", level = 0, sendOnly = true,
    about = "What your Sell list would sell, when someone on this list can use it: materials of their recipes, recipes "
        .. "of their professions, items for their class. Lockboxes go to a rogue.",
    has = function() return false end }
ns.FILTER_NODES = NODES
FirstIcons()

---------------------------------------------------------------------------
-- A filter by its key
---------------------------------------------------------------------------

local filters = {}

-- { key, node, fit, label, icon, sign, about, level, amount }, nil for a key that says nothing
function ns.Filter(key)
    local known = filters[key or ""]
    if known ~= nil then return known or nil end
    if type(key) ~= "string" then return nil end
    local base, which = key:match("^(.-)@(%a+)$")
    local node = NODES[base or key]
    local out = false
    if node and not which then
        out = { key = key, node = node, label = node.label, icon = node.icon, level = node.level, amount = node.amount,
            about = node.about or "All of them." }
    elseif node and node.fits then
        for _, fit in ipairs(ns.FIT_SETS[node.fits]) do
            if fit.key == which then
                out = { key = key, node = node, fit = which, label = node.label .. ": " .. fit.label, icon = node.icon,
                    sign = fit.icon, about = fit.about, level = node.level + 0.5, amount = node.amount }
            end
        end
    end
    filters[key] = out
    return out or nil
end

-- its name inside a sentence ("All healing potions"); names of professions, classes and the game's own stay as they are
function ns.FilterWords(key)
    local f = ns.Filter(key)
    if not f then return nil end
    local base = f.node.key
    if base:find("^subclass:2:") then return f.node.label:lower() end
    if base:find("^subclass:9:[1-9]") or base:find("^for_") or base == "waylaid" or base == "mark" or base:find("^bg_") then return f.node.label end
    return f.node.label:sub(1, 1):lower() .. f.node.label:sub(2)
end

-- the fits of a filter's node, as { key, label, about }, nil when it has none
function ns.FilterFits(key)
    local f = ns.Filter(key)
    return f and f.node.fits and ns.FIT_SETS[f.node.fits] or nil
end

---------------------------------------------------------------------------
-- Is it for you: each rule gives a fit's key, false when none applies, nil when it is not known yet
---------------------------------------------------------------------------

local function Loaded(f) return f ~= nil and f.name ~= nil and f.name ~= "" and f.classID ~= 99 end

-- does the tooltip rule your class out?
local function NotMyClass(e, ctx)
    if not ns.CompleteClassRestriction(e.f) then return false end
    local class = ctx.class
    if not class then return nil end
    return not ForClass(e, class)
end

-- the profession an item asks for ("Requires Engineering (150)", or just "Requires Engineering"): "missing",
-- "low", "ok", nil when it asks for none
local function Skill(e, ctx)
    local f = e.f
    local name = f.red and f.red.skill or f.skillName
    if not name then return nil end
    local line = ctx.profByName and ctx.profByName[name]
    if not line then return "missing" end
    local rank = ctx.profs and ctx.profs[line] and ctx.profs[line].rank
    if f.red and f.red.skill or (rank and f.skillReq and f.skillReq > rank) then return "low", line end
    return "ok", line
end

-- armor and weapons a class never learns; HUNTER and SHAMAN wear mail, WARRIOR and PALADIN plate from 40
local ARMOR = {
    [2] = { DRUID = 1, ROGUE = 1, HUNTER = 1, SHAMAN = 1, WARRIOR = 1, PALADIN = 1 },
    [3] = { HUNTER = 40, SHAMAN = 40, WARRIOR = 1, PALADIN = 1 },
    [4] = { WARRIOR = 40, PALADIN = 40 },
    [6] = { WARRIOR = 1, PALADIN = 1, SHAMAN = 1 }, [7] = { PALADIN = 1 }, [8] = { DRUID = 1 }, [9] = { SHAMAN = 1 },
}

ns.ARMOR_FROM = ARMOR

local function GearFit(e, ctx)
    local f, class, level = e.f, ctx.class, ctx.level
    if f.equipLoc == "INVTYPE_BODY" or f.equipLoc == "INVTYPE_TABARD" then return false end
    if not (class and level) then return nil end
    if NotMyClass(e, ctx) or (f.red and f.red.restricted) then return "other" end
    local from = 1
    if f.classID == 2 then
        local known = ns.WEAPONS[class]
        if known and NODES["subclass:2:" .. (f.subClassID or -1)] and not known[f.subClassID] then return "other" end
        if f.subClassID == 6 then from = 20 end
    elseif f.equipLoc ~= "INVTYPE_CLOAK" and ARMOR[f.subClassID or 0] then
        from = ARMOR[f.subClassID][class]
        if not from then return "other" end
    end
    local skill = Skill(e, ctx)
    if skill == "missing" then return "other" end
    local need = f.reqLevel or 0
    if skill == "low" or (f.red and f.red.level) or need > level or from > level then return "above" end
    if f.reqLevelKnown == false then return nil end
    -- (much of the older gear names no level: its item level says as much)
    local jewel = f.equipLoc == "INVTYPE_TRINKET" or f.equipLoc == "INVTYPE_FINGER" or f.equipLoc == "INVTYPE_NECK"
    if need == 0 and not jewel and (f.ilvl or 0) > 5 then need = f.ilvl - 5 end
    if need > 0 and level - need > GEAR_LEVELS then return "below" end
    return "mine"
end

local FIRST_AID = 129
local function RawSupplyFit(e, ctx)
    local f, class, level = e.f, ctx.class, ctx.level
    if not (class and level) then return nil end
    if NotMyClass(e, ctx) or (f.red and f.red.restricted) then return "other" end
    local kind = f.kind
    if (kind == "drink" or kind == "mana") and not ns.UsesMana(class) then return "other" end
    if (kind == "rage" or kind == "energy") and not ns.POWER_USERS[kind][class] then return "other" end
    if e.base == "bandage" then
        local aid = ctx.profs and ctx.profs[FIRST_AID]
        if not aid then return "other" end
        local need, rank = f.skillReq or 0, aid.rank or 0
        if (f.red and f.red.skill) or need > rank then return "above" end
        return rank - need >= SKILL_POINTS and "below" or "mine"
    end
    local skill = Skill(e, ctx)
    if skill == "missing" then return "other" end
    local need = f.reqLevel or 0
    if skill == "low" or (f.red and f.red.level) or need > level then return "above" end
    if f.reqLevelKnown == false then return nil end
    if need > 0 and level - need > SUPPLY_LEVELS then return "below" end
    return "mine"
end

-- how good a supply is among its kind: the First Aid skill a bandage needs, else the level it needs
local function SupplyRank(e)
    return e.base == "bandage" and (e.f.skillReq or 0) or (e.f.reqLevel or 0)
end
ns.SupplyRank = SupplyRank

-- (owner, 2026-12-20: "my level" and you have only low ones: the best you have is still the one for you) the best of its kind
-- that you own counts as yours even when it is far below you; ctx.bestSupply[kind] is read once by ns.Decide
local function SupplyFit(e, ctx)
    local fit = RawSupplyFit(e, ctx)
    if fit == "below" and ctx.bestSupply and not ctx.other then
        local best = ctx.bestSupply[e.base]
        if best and SupplyRank(e) >= best then return "mine" end
    end
    return fit
end
ns.RawSupplyFit = RawSupplyFit
ns.FilterLoaded = Loaded
function ns.FamilyOfBase(base) return FAMILY_OF[base or ""] end

local RULE = {}

function RULE.level(e, ctx)
    if e.base == "weapon" or e.base == "armor" then return GearFit(e, ctx) end
    local family = FAMILY_OF[e.base or ""]
    if family and family.fits == "level" then return SupplyFit(e, ctx) end
    return false
end

function RULE.recipe(e, ctx)
    local f = e.f
    if f.classID ~= 9 then return false end
    if f.red and f.red.known then return "known" end
    if NotMyClass(e, ctx) or (f.red and f.red.restricted) then return "other" end
    local skill = Skill(e, ctx)
    if skill == "missing" then return "other" end
    if skill == "low" or (f.red and (f.red.level or f.red.other)) or (f.reqLevel or 0) > (ctx.level or 0) then return "later" end
    return "can"
end

-- what a profession of yours uses: a material by your recipes, a tool or a camp thing by its profession
function RULE.craft(e, ctx)
    local family = FAMILY_OF[e.base or ""]
    if family and family.id == "mats" then return ns.MaterialFit(e, ctx) end
    if family and family.id == "tools" then
        local prof = ns.ToolProfession(e.itemID, e.f)
        if prof then return ctx.profs and ctx.profs[prof] and "mine" or "other" end
        return Skill(e, ctx) == "missing" and "other" or "mine"
    end
    return false
end

function RULE.class(e, ctx)
    local class = ctx.class
    if not class then return nil end
    if ns.CompleteClassRestriction(e.f) or ns.CLASS_ITEMS[e.itemID] then return ForClass(e, class) and "mine" or "other" end
    return false
end

function RULE.bag(e, ctx)
    local f = e.f
    local against
    -- (owner, 2026-12-20: a big quiver is nothing for a druid) quivers and ammo pouches are a hunter's
    if f.classID == 11 then
        local class = ctx.class
        if not class then return nil end
        return class ~= "HUNTER" and "other" or false
    end
    if f.classID == 1 and f.subClassID == 0 then against = ctx.smallestBag
    elseif f.classID == 1 and f.subClassID == 11 then against = ctx.reagentBag
    else return false end
    local slots = e.slots or f.slots
    if not (slots and against) then return nil end
    return slots > against and "above" or slots == against and "mine" or "below"
end

function RULE.quest(e, ctx)
    if e.base ~= "quest" then return false end
    return e.questState or (ctx.QuestState and ctx.QuestState(e)) or nil
end

function RULE.waylaid(e)
    local w = ns.WAYLAID[e.itemID]
    if w == "sealed" then return "sealed" end
    if w == "fill" or e.f.crate then return "fill" end
    return false
end

-- better or worse than what you own: false for shirts and the like, nil while its stats are not known
function RULE.gear(e, ctx)
    if e.f.classID ~= 2 and e.f.classID ~= 4 then return false end
    local a = ns.GearOf(e, ctx)
    if not a then return a end
    return a.fit
end

-- the fit of a judged entry in one of the sets (kept on the entry until it is judged again)
function ns.FitOf(set, e, ctx)
    set = READS[set] or set
    if not Loaded(e.f) then return nil end
    if not ctx then return nil end
    if e.fits and e.fitsFor == ctx and e.fits[set] ~= nil then return e.fits[set] end
    local fit = RULE[set](e, ctx)
    if e.fitsFor ~= ctx then e.fits, e.fitsFor = {}, ctx end
    if fit ~= nil then e.fits[set] = fit end
    return fit
end

-- is this entry one of the filter's: true, false, or nil while its details are not known
function ns.FilterMatches(key, e, ctx)
    local filter = ns.Filter(key)
    if not (filter and e) then return false end
    if not Loaded(e.f) then return nil end
    local has = filter.node.has(e, ctx)
    if not has then return has end   -- (false, or nil: not known yet)
    if not filter.fit then return true end
    local fit = ns.FitOf(filter.node.fits, e, ctx)
    if fit == nil then return nil end
    return fit == filter.fit
end

---------------------------------------------------------------------------
-- An item as an entry, and the filters it can go by (the menus)
---------------------------------------------------------------------------

-- the stack you have of it (its quest, its binding), else the item by its facts
function ns.EntryOf(itemID, link)
    local function Find(bags)
        for _, bag in ipairs(bags) do
            for slot = 1, (C_Container.GetContainerNumSlots(bag) or 0) do
                local info = C_Container.GetContainerItemInfo(bag, slot)
                if info and info.itemID == itemID and (not link or info.hyperlink == link) then
                    return ns.ReadEntry(bag, slot, info)
                end
            end
        end
    end
    local ok, e = pcall(function()
        local found = Find(ns.CarriedBags())
        if not found and ns.BankOpen and ns.BankOpen() and ns.BankBags then
            local types = Enum and Enum.BankType or {}
            for _, t in ipairs({ types.Character, types.Account }) do found = found or Find((ns.BankBags(t))) end
        end
        return found
    end)
    if ok and e then return e end
    local f = ns.Facts(itemID, link)
    return { itemID = itemID, link = link, f = f, count = 1, quality = f.quality or 1, bound = false,
        quest = f.classID == 12, slots = f.slots }
end

-- another of your characters as the fits read them, from what was kept of them
function ns.FitContext(owner)
    if not owner or owner == ns.CharKey() then return ns.Context() end
    local c = ns.db.chars and ns.db.chars[owner] or {}
    local profs, byName = {}, {}
    for name, rank in pairs(c.profs or {}) do
        local line = ns.ProfessionLine(name)
        if line then profs[line], byName[name] = { name = name, rank = rank }, line end
    end
    return { class = c.class, level = c.level, profs = profs,
        profByName = byName, mode = ns.LoadoutMode(), playedRoles = ns.PlayedRoles(owner, c.class),
        gearTags = ns.db.gearRoles and ns.db.gearRoles[owner],
        mats = ns.db.profMats and ns.db.profMats[owner], learned = ns.db.recipes and ns.db.recipes[owner],
        other = true }
end

-- the filters a judged entry can go by, the narrowest first: { key, label, fits, fit = which one it is }
function ns.FiltersOf(e, ctx)
    local out = {}
    if not Loaded(e.f) then return out end
    local function Add(key)
        local node = NODES[key]
        if not (node and node.has(e, ctx)) then return end
        table.insert(out, { key = key, label = node.label, icon = node.icon, level = node.level, stats = node.stats,
            fits = node.fits and ns.FIT_SETS[node.fits], fit = node.fits and ns.FitOf(node.fits, e, ctx) or nil })
    end
    local restricted = ns.CompleteClassRestriction(e.f)
    for _, token in ipairs(ns.CLASS_TOKENS) do
        if not restricted or #e.f.classes <= 2 then Add("for_" .. token) end
    end
    local family = FAMILY_OF[e.base or ""]
    if family then
        for _, key in ipairs(family.types or {}) do if not key:find("^for_") then Add(key) end end
        if e.base == "weapon" then Add("subclass:2:" .. (e.f.subClassID or -1)) end
        Add(e.base)
        if family.key then Add(family.key) end
    end
    if restricted and (not family or family.id ~= "class") then Add("parent:class") end
    return out
end

-- the narrowest name of what an entry is, with its fit: "Healing potions: below my level"
function ns.FilterText(e, ctx)
    local best
    for _, f in ipairs(ns.FiltersOf(e, ctx)) do
        if f.level == 2 or (not best and f.level == 3) then best = f end
    end
    if not best then return nil end
    for _, fit in ipairs(best.fits or {}) do if fit.key == best.fit then return best.label .. ": " .. fit.label end end
    return best.label
end
