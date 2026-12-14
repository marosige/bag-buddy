--[[
Bag Buddy - the order the sort puts things in, and its settings page (Settings > AddOns >
Bag Buddy > Sort order).
db.sortOrder = nil is Blizzard's order: the game's own sort runs when nothing is locked, and
Bag Buddy's sort imitates it around locked slots. A list of category keys is your own order:
then it is always Bag Buddy that sorts.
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

-- inside health and mana: healing potions and healthstones, mana potions, bandages, food, drink
local function HealthRank(itemID, name, subClassID)
    if subClassID == 7 then return 3 end
    if subClassID == 5 then
        local getSpell = (C_Item and C_Item.GetItemSpell) or GetItemSpell
        return getSpell and getSpell(itemID) == "Drink" and 5 or 4
    end
    name = name or ""
    if name:find("Healing Potion") or name:find("Healthstone") or name:find("Rejuvenation Potion") then return 1 end
    if name:find("Mana Potion") then return 2 end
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

-- smaller comes first
function ns.SortRank(itemID, classID, name, subClassID)
    local base = itemID == HEARTHSTONE and 0 or CLASS_ORDER[classID] or 50
    if not ns.db.sortOrder then return base end
    local category = ns.ItemCategory(itemID, classID, name, subClassID)
    if category == "camping" then base = CAMPING_RANK[itemID] or CAMPING_REST end
    if category == "health" then base = HealthRank(itemID, name, subClassID) end
    if category == "consumables" then base = CONSUMABLE_RANK[subClassID] or CONSUMABLE_REST end
    for i, key in ipairs(ns.SortOrderList()) do
        if key == category then return i * 100 + base end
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

function ns.BlizzardSortOrder()
    ns.db.sortOrder = nil
end

---------------------------------------------------------------------------
-- The settings page: one row per category, top row sorts first
---------------------------------------------------------------------------

local ROW_H = 24

local function ArrowButton(parent, direction)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(24, 24)
    local art = "Interface\\Buttons\\UI-ScrollBar-Scroll" .. direction .. "Button-"
    b:SetNormalTexture(art .. "Up")
    b:SetPushedTexture(art .. "Down")
    b:SetDisabledTexture(art .. "Disabled")
    b:SetHighlightTexture(art .. "Highlight", "ADD")
    return b
end

function ns.BuildSortOrderPage(category)
    if not Settings.RegisterCanvasLayoutSubcategory then return end
    local panel = CreateFrame("Frame")

    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightHuge")
    title:SetPoint("TOPLEFT", 7, -22)
    title:SetText("Sort order")

    local hint = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    hint:SetPoint("TOPLEFT", 10, -60)
    hint:SetText("The top row is sorted first. Junk always goes to the end of the bags.")

    local rows, status, reset = {}, nil, nil
    local function Refresh()
        local own = ns.db.sortOrder ~= nil
        local list = ns.SortOrderList()
        for i, row in ipairs(rows) do
            local label = ns.CategoryLabel(list[i])
            -- in Blizzard's order camping gear and health and mana are not kept together
            if not own and list[i] == "consumables" then label = "Consumables" end
            if not own and (list[i] == "camping" or list[i] == "health") then
                label = "|cff808080" .. label .. " (not a group of its own in Blizzard's order)|r"
            end
            row.label:SetText(label)
            row.up:SetEnabled(i > 1)
            row.down:SetEnabled(i < #rows)
        end
        status:SetText(own and "Your own order" or "Blizzard's order")
        reset:SetEnabled(own)
    end

    for i = 1, #CATEGORIES do
        local row = CreateFrame("Frame", nil, panel)
        row:SetSize(520, ROW_H)
        row:SetPoint("TOPLEFT", 10, -84 - (i - 1) * ROW_H)
        row.up = ArrowButton(row, "Up")
        row.up:SetPoint("LEFT", 0, 0)
        row.up:SetScript("OnClick", function() ns.MoveSortCategory(i, -1); Refresh() end)
        row.down = ArrowButton(row, "Down")
        row.down:SetPoint("LEFT", row.up, "RIGHT", 2, 0)
        row.down:SetScript("OnClick", function() ns.MoveSortCategory(i, 1); Refresh() end)
        row.label = row:CreateFontString(nil, "ARTWORK", "GameFontNormal")
        row.label:SetPoint("LEFT", row.down, "RIGHT", 10, 0)
        rows[i] = row
    end

    reset = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    reset:SetSize(140, 24)
    reset:SetPoint("TOPLEFT", 10, -92 - #CATEGORIES * ROW_H)
    reset:SetText("Blizzard order")
    reset:SetScript("OnClick", function() ns.BlizzardSortOrder(); Refresh() end)

    status = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    status:SetPoint("LEFT", reset, "RIGHT", 12, 0)

    panel:SetScript("OnShow", Refresh)
    Refresh()
    Settings.RegisterCanvasLayoutSubcategory(category, panel, "Sort order")
end
