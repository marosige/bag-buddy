--[[
Bag Buddy - the order the sort puts things in, and its settings page (Settings > AddOns >
Bag Buddy > Sort order). Three presets, db.sortPreset:
  "blizzard"  the game's own sort runs when nothing is locked; Bag Buddy's imitates it around locks
  "bagbuddy"  hearthstone, camping, what restores health and mana (the strongest you can use),
              quest items, gear, the rest; weak consumables and other potions down by the junk
  "custom"    your own order of the groups (db.sortOrder, a list of category keys)
Junk always goes to the very end of the bags.
]]

local ADDON, ns = ...

-- Blizzard's order by item class (learned from what the game's sort did with real bags)
local CLASS_ORDER = { [0] = 1, [2] = 2, [4] = 3, [3] = 4, [7] = 5, [6] = 6, [11] = 7, [9] = 8, [1] = 9,
    [5] = 10, [12] = 11, [13] = 12, [15] = 13 }
local HEARTHSTONE = 6948

-- listed here in Blizzard's order. Camping gear is not a group of the game's: in Blizzard's order
-- those items stay where their item class puts them.
local CATEGORIES = {
    { key = "hearthstone", label = "Hearthstone" },
    { key = "health", label = "Health and mana" },   -- not a group of the game's either
    { key = "consumables", label = "Other consumables", classes = { 0 } },
    { key = "camping", label = "Camping gear" },
    { key = "weapons", label = "Weapons", classes = { 2 } },
    { key = "armor", label = "Armor", classes = { 4 } },
    { key = "gems", label = "Gems", classes = { 3 } },
    { key = "trade", label = "Trade goods", classes = { 7 } },
    { key = "ammo", label = "Ammo and quivers", classes = { 6, 11 } },
    { key = "recipes", label = "Recipes", classes = { 9 } },
    { key = "bags", label = "Bags", classes = { 1 } },
    { key = "reagents", label = "Reagents", classes = { 5 } },
    { key = "quest", label = "Quest items", classes = { 12 } },
    { key = "other", label = "Everything else" },
}

local BY_KEY, BY_CLASS = {}, {}
for _, c in ipairs(CATEGORIES) do
    BY_KEY[c.key] = c
    for _, class in ipairs(c.classes or {}) do BY_CLASS[class] = c.key end
end

-- camping: campfire kits, what they need, camp objects
local CAMPING_ITEMS = {
    [279981] = true, [279961] = true, [279974] = true,   -- Basic / Journeyman / Expert Campfire Kit
    [279979] = true, [279978] = true,                    -- Camp Chair, Camp Tent
    [4471] = true, [4470] = true, [11291] = true, [272941] = true,   -- Flint and Tinder, the woods
    [211527] = true, [278030] = true,                    -- Cozy Sleeping Bag, Scarlet Banner
}
-- camp objects whose item IDs are not known yet, by name (consumable class only)
local CAMPING_NAMES = {}
for _, name in ipairs({ "Mana Well", "Sharpening Wheel", "Enchanted Lute", "First Aid Kit", "Fish Bowl",
    "Incense Candle", "Camp Tent", "Lodestone", "Camp Chair", "Faction Banner", "Reagent Bot", "Fermenter",
    "Alchemy Laboratory", "Anvil", "Master Forge", "Cookie's Feast", "Iron Oven", "Arcane Salvager",
    "Arcane Forge", "Repair Bot", "Anarchist's Workbench", "Toxin Study", "Plague Doctor's Laboratory",
    "Fishing Rack", "Fishing Hut", "Greenhouse", "Seed Hybridizer", "Tanning Rack", "Sewing Machine",
    "Rock Garden", "Molten Foundry", "Field Guide", "Trapper's Workbench", "Spinning Wheel", "Loom" }) do
    CAMPING_NAMES[name] = true
end

-- inside the camping group: the sleeping bag, then the fire (best kit first, then what it needs), the rest
local CAMPING_RANK = {
    [211527] = 1,
    [279974] = 2, [279961] = 3, [279981] = 4,
    [4471] = 5, [272941] = 5, [11291] = 5, [4470] = 5,
}
local CAMPING_REST = 6

-- what an item restores: "food", "drink", "bandage", "health", "mana" (rage and energy too), or
-- "potion" for a potion that restores nothing
function ns.StockKind(itemID, classID, name, subClassID)
    if classID ~= 0 then return nil end
    if subClassID == 7 then return "bandage" end
    if subClassID == 5 then
        local getSpell = (C_Item and C_Item.GetItemSpell) or GetItemSpell
        return getSpell and getSpell(itemID) == "Drink" and "drink" or "food"
    end
    name = name or ""
    if name:find("Healthstone") then return "health" end
    local potion = name:find("Potion") or name:find("Draught")
    if not (potion or subClassID == 1) then return nil end
    if name:find("Healing") or name:find("Health") or name:find("Rejuvenation") or name:find("Dreamless") then
        return "health"
    end
    if name:find("Mana") or name:find("Rage") or name:find("Energy") then return "mana" end
    return potion and "potion" or nil
end

-- inside the "Health and mana" group of your own order
local HEALTH_RANK = { health = 1, mana = 2, bandage = 3, food = 4, drink = 5 }
local function HealthRank(itemID, name, subClassID)
    return HEALTH_RANK[ns.StockKind(itemID, 0, name, subClassID) or ""]
end

-- inside the other consumables, by subclass: elixirs, flasks, scrolls, the rest
local CONSUMABLE_RANK = { [2] = 1, [3] = 2, [4] = 3 }
local CONSUMABLE_REST = 4

function ns.ItemCategory(itemID, classID, name, subClassID)
    if itemID == HEARTHSTONE then return "hearthstone" end
    if CAMPING_ITEMS[itemID] or (classID == 0 and CAMPING_NAMES[name]) then return "camping" end
    if classID == 0 and HealthRank(itemID, name, subClassID) then return "health" end
    -- the game's consumable "Other" is crates, writs and the like: nothing you consume
    if classID == 0 and subClassID == 8 then return "other" end
    return BY_CLASS[classID] or "other"
end

-- the category keys in the order in use; categories missing from a saved list go to their default place
function ns.SortOrderList()
    local list, seen = {}, {}
    for _, key in ipairs(ns.db.sortOrder or {}) do
        if BY_KEY[key] and not seen[key] then
            table.insert(list, key)
            seen[key] = true
        end
    end
    -- a missing one goes right before the category that follows it by default
    for i = #CATEGORIES, 1, -1 do
        local key = CATEGORIES[i].key
        if not seen[key] then
            local at = #list + 1
            local after = CATEGORIES[i + 1]
            for k, other in ipairs(list) do
                if after and other == after.key then at = k end
            end
            table.insert(list, at, key)
            seen[key] = true
        end
    end
    return list
end

function ns.CategoryLabel(key)
    return BY_KEY[key].label
end

-- the Bag Buddy preset: camping is 1-6, what restores 10-14, weak potions 90
local KIND_RANK = { food = 10, drink = 11, bandage = 12, health = 13, mana = 14, potion = 90 }
local BAGBUDDY_RANK = { quest = 20, weapons = 21, armor = 22, consumables = 23, gems = 24, trade = 25,
    reagents = 26, recipes = 27, ammo = 28, bags = 29, other = 30 }
local ENOUGH = 10   -- weaker ones stay up front while you carry fewer than this of the better ones

function ns.SortPreset()
    local preset = ns.db.sortPreset
    return (preset == "bagbuddy" or preset == "custom") and preset or "blizzard"
end

function ns.SetSortPreset(preset)
    ns.db.sortPreset = preset
end

-- smaller comes first
function ns.SortRank(itemID, classID, name, subClassID)
    local base = itemID == HEARTHSTONE and 0 or CLASS_ORDER[classID] or 50
    local preset = ns.SortPreset()
    if preset == "blizzard" then return base end
    local category = ns.ItemCategory(itemID, classID, name, subClassID)
    if category == "camping" then base = CAMPING_RANK[itemID] or CAMPING_REST end
    if preset == "bagbuddy" then
        if category == "hearthstone" then return 0 end
        if category == "camping" then return base end
        local kind = ns.StockKind(itemID, classID, name, subClassID)
        if kind then return KIND_RANK[kind] end
        return BAGBUDDY_RANK[category] or BAGBUDDY_RANK.other
    end
    if category == "health" then base = HealthRank(itemID, name, subClassID) end
    if category == "consumables" then base = CONSUMABLE_RANK[subClassID] or CONSUMABLE_REST end
    for i, key in ipairs(ns.SortOrderList()) do
        if key == category then return i * 100 + base end
    end
end

-- Bag Buddy preset only: sets e.bottom on the entries that go down by the junk. Of every kind the
-- strongest you can use stays up front, and weaker ones too while the better ones are few (they
-- run out). cur[i] = false or an entry with kind, ilvl, reqLevel, count.
function ns.MarkStock(cur, n, level)
    if ns.SortPreset() ~= "bagbuddy" then return end
    local kinds = {}
    for i = 1, n do
        local e = cur[i]
        if e and e.kind then
            if e.kind == "potion" or (e.reqLevel or 0) > level then
                e.bottom = true
            else
                kinds[e.kind] = kinds[e.kind] or {}
                table.insert(kinds[e.kind], e)
            end
        end
    end
    for _, list in pairs(kinds) do
        table.sort(list, function(a, b) return (a.ilvl or 0) > (b.ilvl or 0) end)
        local better, here, ilvl = 0, 0, nil   -- how many are stronger than this strength
        for _, e in ipairs(list) do
            if e.ilvl ~= ilvl then
                better, here, ilvl = better + here, 0, e.ilvl
            end
            here = here + e.count
            e.bottom = better >= ENOUGH
        end
    end
end

-- dir: -1 up, 1 down
function ns.MoveSortCategory(index, dir)
    local list = ns.SortOrderList()
    local other = index + dir
    if not list[index] or not list[other] then return end
    list[index], list[other] = list[other], list[index]
    ns.db.sortOrder = list
end

---------------------------------------------------------------------------
-- The settings page: pick a preset; the list shows its order, top row sorts first.
-- Only your own order has arrows.
---------------------------------------------------------------------------

local ROW_H = 22

local PRESETS = {
    { key = "blizzard", label = "Blizzard order" },
    { key = "bagbuddy", label = "Bag Buddy order" },
    { key = "custom", label = "Custom order" },
}

local BAGBUDDY_ROWS = {
    "Hearthstone",
    "Camping: sleeping bag, campfire, the rest",
    "Food",
    "Drink",
    "Bandages",
    "Health potions and healthstones",
    "Mana, rage and energy potions",
    "Quest items",
    "Weapons and armor",
    "Everything else",
    "|cff808080Weaker food, drink and potions you have plenty of better ones of; other potions|r",
}

local JUNK_ROW = "|cff9d9d9dJunk: always at the very end of the bags|r"

local function ArrowButton(parent, direction)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(22, 22)
    local art = "Interface\\Buttons\\UI-ScrollBar-Scroll" .. direction .. "Button-"
    b:SetNormalTexture(art .. "Up")
    b:SetPushedTexture(art .. "Down")
    b:SetDisabledTexture(art .. "Disabled")
    b:SetHighlightTexture(art .. "Highlight", "ADD")
    return b
end

-- the rows of the list as shown: { text = , index = position in your own order or nil }
local function ShownRows()
    local rows = {}
    local preset = ns.SortPreset()
    if preset == "bagbuddy" then
        for _, text in ipairs(BAGBUDDY_ROWS) do table.insert(rows, { text = text }) end
    elseif preset == "custom" then
        for i, key in ipairs(ns.SortOrderList()) do
            table.insert(rows, { text = BY_KEY[key].label, index = i })
        end
    else
        -- the game has no camping or health groups
        for _, c in ipairs(CATEGORIES) do
            if c.key ~= "camping" and c.key ~= "health" then
                table.insert(rows, { text = c.key == "consumables" and "Consumables" or c.label })
            end
        end
    end
    table.insert(rows, { text = JUNK_ROW, junk = true })
    return rows
end

function ns.BuildSortOrderPage(category)
    if not Settings.RegisterCanvasLayoutSubcategory then return end
    local panel = CreateFrame("Frame")

    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightHuge")
    title:SetPoint("TOPLEFT", 7, -22)
    title:SetText("Sort order")

    local rows, radios = {}, {}
    local Refresh

    for i, p in ipairs(PRESETS) do
        local radio = CreateFrame("CheckButton", nil, panel, "UIRadioButtonTemplate")
        radio:SetPoint("TOPLEFT", 10 + (i - 1) * 170, -56)
        local label = radio:CreateFontString(nil, "ARTWORK", "GameFontNormal")
        label:SetPoint("LEFT", radio, "RIGHT", 4, 0)
        label:SetText(p.label)
        radio:SetScript("OnClick", function() ns.SetSortPreset(p.key); Refresh() end)
        radios[i] = radio
    end

    function Refresh()
        for i, p in ipairs(PRESETS) do radios[i]:SetChecked(ns.SortPreset() == p.key) end
        local shown = ShownRows()
        local own = ns.SortPreset() == "custom"
        for i, row in ipairs(rows) do
            local data = shown[i]
            row:SetShown(data ~= nil)
            if data then
                row.label:SetText(data.text)
                row.up:SetShown(own and not data.junk)
                row.down:SetShown(own and not data.junk)
                row.up:SetEnabled(data.index ~= nil and data.index > 1)
                row.down:SetEnabled(data.index ~= nil and data.index < #CATEGORIES)
                -- a gap before the junk: it is not part of the order
                row:SetPoint("TOPLEFT", 10, -88 - (i - 1) * ROW_H - (data.junk and 10 or 0))
            end
        end
    end

    for i = 1, #CATEGORIES + 1 do
        local row = CreateFrame("Frame", nil, panel)
        row:SetSize(560, ROW_H)
        row:SetPoint("TOPLEFT", 10, -88 - (i - 1) * ROW_H)
        row.up = ArrowButton(row, "Up")
        row.up:SetPoint("LEFT", 0, 0)
        row.up:SetScript("OnClick", function() ns.MoveSortCategory(i, -1); Refresh() end)
        row.down = ArrowButton(row, "Down")
        row.down:SetPoint("LEFT", row.up, "RIGHT", 2, 0)
        row.down:SetScript("OnClick", function() ns.MoveSortCategory(i, 1); Refresh() end)
        row.label = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        row.label:SetPoint("LEFT", row, "LEFT", 56, 0)
        rows[i] = row
    end

    panel:SetScript("OnShow", Refresh)
    Refresh()
    Settings.RegisterCanvasLayoutSubcategory(category, panel, "Sort order")
end
