--[[
Bag Buddy - the order of the sort, and its settings page (Settings > AddOns > Bag Buddy > Sort order).
Three presets, db.sortPreset:
  "bagbuddy"  what you keep from the top, by group (Rules.lua); from the bottom what goes to the bank,
              what you sell, the junk last
  "custom"    the same, with your own order of the groups (db.sortOrder, a list of ns.SORT_GROUPS keys)
  "blizzard"  the game's own sort when nothing is locked; Bag Buddy's imitates it around locked slots
]]

local ADDON, ns = ...

local BY_KEY = {}
for i, g in ipairs(ns.SORT_GROUPS) do
    g.index = i
    BY_KEY[g.key] = g
end

function ns.SortPreset()
    local preset = ns.db.sortPreset
    return (preset == "blizzard" or preset == "custom") and preset or "bagbuddy"
end

function ns.SetSortPreset(preset)
    ns.db.sortPreset = preset
end

-- the sort group keys in the order in use; a key missing from a saved list goes to its default place
function ns.SortOrderList()
    local list, seen = {}, {}
    if ns.SortPreset() == "custom" then
        for _, key in ipairs(ns.db.sortOrder or {}) do
            if BY_KEY[key] and not seen[key] then
                table.insert(list, key)
                seen[key] = true
            end
        end
    end
    for _, g in ipairs(ns.SORT_GROUPS) do
        if not seen[g.key] then table.insert(list, math.min(g.index, #list + 1), g.key) end
    end
    return list
end

-- rank of an item group (Rules.lua's ns.GROUPS) in the order in use: smaller sorts first
function ns.GroupRank(group)
    local g = ns.GROUP[group] or ns.GROUP.other
    local position = BY_KEY[g.sort].index
    if ns.SortPreset() == "custom" then
        for i, key in ipairs(ns.SortOrderList()) do
            if key == g.sort then position = i end
        end
    end
    return position * 100 + g.index
end

-- dir: -1 up, 1 down
function ns.MoveSortGroup(index, dir)
    local list = ns.SortOrderList()
    local other = index + dir
    if not list[index] or not list[other] then return end
    list[index], list[other] = list[other], list[index]
    ns.db.sortOrder = list
end

---------------------------------------------------------------------------
-- The settings page: the three presets, and the order they give; only your own order has arrows
---------------------------------------------------------------------------

local ROW_H = 22

local PRESETS = {
    { key = "bagbuddy", label = "Bag Buddy",
      text = "What you keep, from the top. From the bottom: what goes to the bank, what you sell, the junk last." },
    { key = "custom", label = "Custom",
      text = "Like Bag Buddy's, in your own order of the groups." },
    { key = "blizzard", label = "Blizzard",
      text = "The game's own order. Bag Buddy only sorts when you have locked slots, and leaves them alone." },
}

local BLIZZARD_ROWS = { "Hearthstone", "Consumables", "Weapons", "Armor", "Gems", "Trade goods", "Ammo and quivers",
    "Recipes", "Bags", "Reagents", "Quest items", "Everything else" }
local BOTTOM_ROWS = { "|cffffd100From the bottom:|r what goes to the bank", "what you sell at the auction house",
    "what a vendor buys", "|cff9d9d9djunk|r" }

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

-- the rows as shown: { text, index = position in your own order, gap = space above }
local function ShownRows()
    local rows = {}
    if ns.SortPreset() == "blizzard" then
        for _, text in ipairs(BLIZZARD_ROWS) do table.insert(rows, { text = text }) end
        table.insert(rows, { text = "|cff9d9d9dJunk: at the very end|r", gap = true })
        return rows
    end
    for i, key in ipairs(ns.SortOrderList()) do
        table.insert(rows, { text = BY_KEY[key].label, index = i })
    end
    for i, text in ipairs(BOTTOM_ROWS) do table.insert(rows, { text = text, gap = i == 1 }) end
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
        radio:SetPoint("TOPLEFT", 10 + (i - 1) * 150, -56)
        local label = radio:CreateFontString(nil, "ARTWORK", "GameFontNormal")
        label:SetPoint("LEFT", radio, "RIGHT", 4, 0)
        label:SetText(p.label)
        radio:SetScript("OnClick", function()
            ns.SetSortPreset(p.key)
            Refresh()
        end)
        radios[i] = radio
    end

    local about = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    about:SetPoint("TOPLEFT", 12, -84)
    about:SetWidth(560)
    about:SetJustifyH("LEFT")

    local count = #ns.SORT_GROUPS + #BOTTOM_ROWS
    function Refresh()
        local preset = ns.SortPreset()
        for i, p in ipairs(PRESETS) do
            radios[i]:SetChecked(preset == p.key)
            if preset == p.key then about:SetText(p.text) end
        end
        local shown = ShownRows()
        local own = preset == "custom"
        local y = -116
        for i, row in ipairs(rows) do
            local data = shown[i]
            row:SetShown(data ~= nil)
            if data then
                if data.gap then y = y - 10 end
                row:SetPoint("TOPLEFT", 10, y)
                y = y - ROW_H
                row.label:SetText(data.text)
                row.up:SetShown(own and data.index ~= nil)
                row.down:SetShown(own and data.index ~= nil)
                row.up:SetEnabled(data.index ~= nil and data.index > 1)
                row.down:SetEnabled(data.index ~= nil and data.index < #ns.SORT_GROUPS)
            end
        end
    end

    for i = 1, count do
        local row = CreateFrame("Frame", nil, panel)
        row:SetSize(560, ROW_H)
        row.up = ArrowButton(row, "Up")
        row.up:SetPoint("LEFT", 0, 0)
        row.up:SetScript("OnClick", function()
            ns.MoveSortGroup(i, -1)
            Refresh()
        end)
        row.down = ArrowButton(row, "Down")
        row.down:SetPoint("LEFT", row.up, "RIGHT", 2, 0)
        row.down:SetScript("OnClick", function()
            ns.MoveSortGroup(i, 1)
            Refresh()
        end)
        row.label = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        row.label:SetPoint("LEFT", row, "LEFT", 56, 0)
        rows[i] = row
    end

    panel:SetScript("OnShow", Refresh)
    Refresh()
    Settings.RegisterCanvasLayoutSubcategory(category, panel, "Sort order")
end
