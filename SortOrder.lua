--[[
Bag Buddy - the order of the groups: what you keep from the top, by group (Rules.lua); from the
bottom what goes to the bank, what you sell, the junk last. Fixed (owner, 2026-12-19): what you order is
done by your lists (Pockets.lua); what is on none sorts in this order.
]]

local ADDON, ns = ...

local POSITION = {}
for i, g in ipairs(ns.SORT_GROUPS) do POSITION[g.key] = i end

-- (groups with orderAs take that row's place: the nine "<Class> items" are one row)
local default = {}
for _, g in ipairs(ns.GROUPS) do if not g.orderAs then table.insert(default, g.key) end end
table.sort(default, function(a, b)
    local x, y = ns.GROUP[a], ns.GROUP[b]
    local p, q = POSITION[x.sort], POSITION[y.sort]
    if p ~= q then return p < q end
    return x.index < y.index
end)

-- the group keys in the order in use; a key missing from a saved list goes to its default place
function ns.GroupList()
    local list, seen = {}, {}
    for _, key in ipairs({}) do
        if ns.GROUP[key] and not ns.GROUP[key].orderAs and not seen[key] then
            table.insert(list, key)
            seen[key] = true
        end
    end
    for i, key in ipairs(default) do
        if not seen[key] then table.insert(list, math.min(i, #list + 1), key) end
    end
    return list
end

-- rank of a group: smaller sorts first
function ns.GroupRanks()
    local ranks = {}
    for i, key in ipairs(ns.GroupList()) do ranks[key] = i end
    return ranks
end

function ns.GroupRank(group, ranks)
    local key = ns.GROUP[group] and (ns.GROUP[group].orderAs or group) or "other"
    return (ranks or ns.GroupRanks())[key] or 99
end
