--[[
Bag Buddy - the order of the sort: what you keep from the top, by group (Rules.lua); from the bottom
what goes to the bank, what you sell, the junk last. db.sortOrder is your own order of the groups
(a list of ns.SORT_GROUPS keys), when you changed it.
]]

local ADDON, ns = ...

local BY_KEY = {}
for i, g in ipairs(ns.SORT_GROUPS) do
    g.index = i
    BY_KEY[g.key] = g
end

-- the sort group keys in the order in use; a key missing from a saved list goes to its default place
function ns.SortOrderList()
    local list, seen = {}, {}
    for _, key in ipairs(ns.db.sortOrder or {}) do
        if BY_KEY[key] and not seen[key] then
            table.insert(list, key)
            seen[key] = true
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
    if ns.db.sortOrder then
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
