--[[
Bag Buddy - the lists (docs/vision.md; "pockets" in the code): the only rule system. A list has a kind
(what it is for), a name, its contents (items, and filters: Filters.lua) and, for Carry, its loadouts.

  Carry   in your bags for the loadouts you light, in the bank for the others
  Bank    into the bank at every bank visit
  Send    mailed to one of your characters or a friend
  Sell    sold, at a vendor or at auction; what nobody buys is marked to throw away

What is on none of them is left where it is. When an item is on more than one, the narrower entry decides
(the item itself, then a type, a category, a family: ns.Filter's level); between equals a lit Carry list,
then Send, Bank, Sell, and last a Carry list that is not lit.
An entry of a Carry list can ask for a number of stacks instead of all of it: the rest goes where your other
lists say, else into the bank.

BagBuddyDB.pockets[charKey] = { next = id, defaults = 1 (the first lists were made), list = { { id, kind, name,
items = { [itemID] = true }, groups = { [filter key] = true }, live = { [loadout] = true },
amounts = { [filter key or "i:<itemID>"] = stacks } (a Carry list's; a filter with a number is not in groups),
default = id (made from ns.DEFAULT_PACKAGES), to = { charKey or a name, ... } (a Send list's) } } }
]]

local ADDON, ns = ...

-- the kinds, in the order of their tabs (owner, 0.1.408: Carry, Bank, Keep, Send, Sell); colour: the
-- name and the tab's mark; icons: the first one the client has (each in its own colour)
-- (owner, 0.1.266: bags of different looks misled; green and blue read as item quality) every kind is
-- the same sack in a colour of its own, none an item quality's, with what happens to its items on it:
-- the backpack (carried), the banker (banked), the mailbox (for another character), a lock (kept),
-- the coin (sold); the same pictures the items carry in the bags
-- (owner, 2026-12-18) the Packing tab's and pack panel's colour: a muted violet (not neon), none of the kinds' (teal, sand, silver, rose, gold)
ns.PACK_COLOR = { 0.62, 0.52, 0.34 }   -- (aged bronze, owner 2026-12-18: the flags in the old rustic look)
ns.PACK_TEXT = { 0.93, 0.86, 0.68 }   -- (owner, 2026-12-18: the violet words of the pack flag, lighter to read)

ns.POCKET_KINDS = {
    { key = "pouch", label = "Carry", plural = "Carry", color = { 0.2, 0.85, 0.8 },           -- teal
      badges = { "Interface\\Buttons\\Button-Backpack-Up" },
      about = "In your bags for the loadouts you light, in the bank for the others: one list for both." },
    { key = "stash", label = "Bank", plural = "Bank", single = true, color = { 0.85, 0.65, 0.4 },          -- sand
      badges = { "Interface\\Minimap\\Tracking\\Banker" },
      about = "Goes into the bank at every bank visit." },
    -- (owner, 0.1.269: was "Collect" in the bank; now sent, to one of your characters or a friend,
    -- picked when the list is made)
    -- (owner, 0.1.276: waits in the bank in every loadout; the Send Run takes it out: no loadout icons)
    { key = "hoard", label = "Send", plural = "Send", color = { 1, 0.45, 0.7 }, always = true,               -- rose
      badges = { "Interface\\Icons\\INV_Letter_15", "Interface\\Minimap\\Tracking\\Mailbox" }, picks = true,
      about = "Mailed to a character of yours or a friend, from your bags or the bank." },
    -- (owner, 0.1.274: what you sell is needed in no loadout: always on, no loadout icons)
    { key = "trade", label = "Sell", plural = "Sell", single = true, color = { 1, 0.82, 0.2 }, always = true,      -- gold
      badges = { "Interface\\MoneyFrame\\UI-GoldIcon" },
      about = "Sold at a vendor or at auction. What nobody buys is marked to throw away." },
}
ns.POCKET_KIND = {}
for _, k in ipairs(ns.POCKET_KINDS) do ns.POCKET_KIND[k.key] = k end

-- what happens to the kind's items, as a picture: the first file the client has (also alone, where
-- there is no room for the sack: menus, the corner of an item)
function ns.PocketIcon(kind)
    local icons = ns.POCKET_KIND[kind].badges
    for i, path in ipairs(icons) do
        if i == #icons or not GetFileIDFromPath or GetFileIDFromPath(path) then return path end
    end
end

-- the kind's picture on a texture (owner, 0.1.273: the picture of what happens, big; the colour
-- stays as a backing and a frame around it)
-- plain: the picture alone, no backing and no frame (the side tabs colour their own background)
function ns.SetPocketIcon(tex, kind, plain)
    local k = kind and ns.POCKET_KIND[kind]
    local parent = tex:GetParent()
    local back, frame = tex.bagBuddyBack, tex.bagBuddyFrame
    if k and not back and not plain then
        back = parent:CreateTexture(nil, "BACKGROUND", nil, 7)
        back:SetAllPoints(tex)
        frame = parent:CreateTexture(nil, "OVERLAY", nil, 6)
        frame:SetPoint("TOPLEFT", tex, "TOPLEFT", -1, 1)
        frame:SetPoint("BOTTOMRIGHT", tex, "BOTTOMRIGHT", 1, -1)
        frame:SetTexture("Interface\\Common\\WhiteIconFrame")
        tex.bagBuddyBack, tex.bagBuddyFrame = back, frame
        -- (the picture above the backing)
        if tex.GetDrawLayer and tex:GetDrawLayer() == "BACKGROUND" then tex:SetDrawLayer("ARTWORK") end
    end
    if tex.bagBuddyBadge then tex.bagBuddyBadge:Hide() end   -- (0.1.266's small picture)
    tex:SetVertexColor(1, 1, 1)
    if tex.SetDesaturated then tex:SetDesaturated(false) end
    if not k then
        if back then back:Hide() frame:Hide() end
        return
    end
    local path = ns.PocketIcon(kind)
    tex:SetTexture(path)
    -- (icons have a border to cut; the minimap and button pictures sit on nothing)
    if path:find("\\Icons\\", 1, true) then tex:SetTexCoord(0.08, 0.92, 0.08, 0.92) else tex:SetTexCoord(0, 1, 0, 1) end
    if plain then
        if back then back:Hide() frame:Hide() end
        return
    end
    local c = k.color
    back:SetColorTexture(c[1] * 0.45, c[2] * 0.45, c[3] * 0.45, 0.9)
    frame:SetVertexColor(c[1], c[2], c[3], 1)
    back:Show()
    frame:Show()
end

-- a list that counts in every loadout (Sell)
function ns.PocketAlways(p)
    local k = p and ns.POCKET_KIND[p.kind]
    return k ~= nil and k.always == true
end

-- the kind's name in its colour
function ns.PocketKindText(kind, text)
    local k = ns.POCKET_KIND[kind]
    local c = k.color
    local function hex(v) return math.floor(v * 255 + 0.5) end
    return string.format("|cff%02x%02x%02x%s|r", hex(c[1]), hex(c[2]), hex(c[3]), text or k.label)
end

-- (owner: "2 stacks of Leaded Vials in my crafting bags, the rest stays in the bank") how many of an entry a
-- Carry list asks for: the numbers on offer, and how one reads. "best" categories: so many stacks of the best
-- ones; "each": so many stacks of every item; pieces: an item that does not stack
ns.POCKET_AMOUNTS = { 1, 2, 3, 4, 5, 6, 8, 10 }

function ns.AmountWord(n, each, pieces)
    local word = pieces and (n == 1 and " piece" or " pieces") or (n == 1 and " stack" or " stacks")
    return n .. word .. (each and " of each" or "")
end

---------------------------------------------------------------------------
-- Which lists an item is on (pure, tested in the smoke test)
---------------------------------------------------------------------------

local KIND_RANK = { hoard = 4, stash = 3, trade = 2 }   -- (a lit Carry list 5, one that is not lit 1)
local ITEM_LEVEL = 4

local function Live(p, mode) return p.live[mode] == true or ns.PocketAlways(p) end

-- the lists that have a say in a loadout, each with its filters, the narrowest first (made once for all the items)
local function Ready(pockets, mode)
    local ready = {}
    for order, p in ipairs(pockets or {}) do
        local live = Live(p, mode)
        local rank = p.kind == "pouch" and (live and 5 or 1) or (live and KIND_RANK[p.kind]) or nil
        if rank then
            local filters = {}
            local function Add(group, amount)
                local filter = ns.Filter(group)
                if not filter then return end
                local key = "g:" .. group
                table.insert(filters, { group = group, key = key, level = filter.level, place = ns.PocketPlace(p, key), amount = amount })
            end
            for group in pairs(p.groups) do Add(group) end
            for group, n in pairs(p.amounts or {}) do
                if not p.groups[group] and not group:find("^i:") then Add(group, n) end
            end
            table.sort(filters, function(a, b)
                if a.level ~= b.level then return a.level > b.level end
                if a.place ~= b.place then return a.place < b.place end
                return a.key < b.key
            end)
            table.insert(ready, { p = p, live = live, rank = rank, order = order, filters = filters })
        end
    end
    return ready
end

-- every list an entry is on, the one that decides first: { p, key ("i:<itemID>" | "g:<filter>"), level, live,
-- amount }. The second result: a list that keeps things may hold it too, but its details are not known yet
function ns.PocketHits(pockets, e, ctx, ready)
    local hits, unsure = {}, false
    for _, r in ipairs(ready or Ready(pockets, ctx.mode)) do
        local p = r.p
        -- (what is bound to you can't be mailed)
        if not (p.kind == "hoard" and e.bound) then
            local level, key, amount
            if p.items[e.itemID] then
                key = "i:" .. e.itemID
                level, amount = ITEM_LEVEL, p.amounts and p.amounts[key]
            else
                local keeps = p.kind ~= "trade"
                for _, f in ipairs(r.filters) do
                    if not level or (keeps and not unsure) then
                        local match = ns.FilterMatches(f.group, e, ctx)
                        if match and not level then level, key, amount = f.level, f.key, f.amount end
                        if match == nil and keeps then unsure = true end
                    end
                end
            end
            if level then
                table.insert(hits, { p = p, key = key, level = level, live = r.live, amount = amount, rank = r.rank, order = r.order })
            end
        end
    end
    table.sort(hits, function(a, b)
        if a.level ~= b.level then return a.level > b.level end
        if a.rank ~= b.rank then return a.rank > b.rank end
        -- (all of it before a number of stacks: the larger demand counts)
        if (a.amount == nil) ~= (b.amount == nil) then return a.amount == nil end
        return a.order < b.order
    end)
    return hits, unsure
end

local function Quote(p) return "\"" .. (p.name or "?") .. "\"" end

-- the entry's name on the list, for the reason: "Healing potions: my level" (nothing for the item itself)
local function EntryText(hit)
    local filter = hit.key:find("^g:") and ns.Filter(hit.key:sub(3))
    return filter and (": " .. filter.label) or ""
end

-- what one list makes of an entry (pure): e.place, e.reason, and where it lies in the sort
local function Apply(e, hit, ctx, names)
    local p = hit.p
    local on = "On your " .. ns.POCKET_KIND[p.kind].label .. " list"
    if p.name ~= ns.POCKET_KIND[p.kind].label then on = on .. " " .. Quote(p) end
    local _, group = ns.PocketSectionOf(p, hit.key)
    if group then on = on .. ', in the group "' .. group .. '"' end
    on = on .. EntryText(hit) .. "."
    -- (owner, 2026-12-20: "the tooltip is too long, only the list's picture") the tooltip's line: the picture of the list's
    -- kind, then the filter (or the item), the list's name when it has one of its own, the group
    do
        -- (owner, 2026-12-20: "only the reason, not the list") one line: the picture of the list's kind and the filter
        local filter = hit.key:find("^g:") and ns.Filter(hit.key:sub(3))
        local icon = ns.PocketIcon and ns.PocketIcon(p.kind)
        e.listOn = on
        e.listLine = (icon and ("|T" .. icon .. ":16|t ") or "") .. (filter and filter.label or (e.f and e.f.name) or "this item")

    end
    e.yours = true
    if p.kind == "pouch" and hit.live then
        e.place, e.reason = "bags", on
        -- (the sort: the lit Carry lists in their order, what is on one in its own order; the Other list last)
        local index = 0
        for _, q in ipairs(ctx.pockets) do
            if q.kind == "pouch" and not q.fixed then
                index = index + 1
                if q == p then break end
            end
        end
        e.listRank = (p.fixed and 900 or index) * 1000 + math.min(ns.PocketPlace(p, hit.key), 999) / 1000
    elseif p.kind == "pouch" then
        e.place, e.reason = "bank", on .. " Kept in the bank as a reserve."
    elseif p.kind == "stash" then
        e.place, e.reason = "bank", on
    elseif p.kind == "hoard" then
        -- (owner, 0.1.284) one or more: they take turns, so each gets their share
        local list = ns.PocketRecipients(p)
        if hit.to then
            e.place, e.sendTo, e.sendName = "send", hit.to, hit.toName
            e.reason = "On your Send list " .. Quote(p) .. ": " .. hit.why
        elseif #list > 0 then
            ctx.sendTurn = ctx.sendTurn or {}
            local turn = (ctx.sendTurn[p] or 0) + 1
            ctx.sendTurn[p] = turn
            local key = list[(turn - 1) % #list + 1]
            e.place, e.reason = "send", on
            if #list > 1 then e.reason = e.reason .. " Shared among " .. #list .. "." end
            e.sendTo, e.sendName = key, names and names(key) or key
        else
            e.place, e.reason = "bank", on .. " No one picked to send it to."
            e.sendList = true   -- (owner, 0.1.351) still meant for someone: the letter mark
        end
    elseif p.kind == "trade" then
        e.place, e.reason = "sell", on
        -- (the sort: the first on the Sell list goes furthest to the back of the bags)
        e.sellRank = ns.PocketPlace(p, hit.key)
    end
end

-- a Send list's "What they can use" takes what your Sell list would sell, and lockboxes for a rogue
local function Wanted(e, ctx)
    for order, p in ipairs(ctx.pockets or {}) do
        if p.kind == "hoard" and p.groups.use then
            local to, name, why = ns.SendTo(e, ctx, ns.PocketRecipients(p))
            if to then return { p = p, key = "g:use", level = 0, live = true, rank = 4, order = order, to = to, toName = name, why = why } end
        end
    end
end

-- the best first, for the entries that ask for so many stacks
local function Better(a, b)
    local f, g = a.f, b.f
    if (f.ilvl or 0) ~= (g.ilvl or 0) then return (f.ilvl or 0) > (g.ilvl or 0) end
    if (f.reqLevel or 0) ~= (g.reqLevel or 0) then return (f.reqLevel or 0) > (g.reqLevel or 0) end
    if (f.skillReq or 0) ~= (g.skillReq or 0) then return (f.skillReq or 0) > (g.skillReq or 0) end
    if a.itemID ~= b.itemID then return a.itemID < b.itemID end
    if (a.count or 1) ~= (b.count or 1) then return (a.count or 1) > (b.count or 1) end
    return a.order < b.order
end

-- All judged entries through the lists (pure): sets e.place, e.reason, e.yours and the sort's ranks.
-- names(key) = a character's name, for a Send list
function ns.ApplyLists(entries, ctx, names)
    local pools, order, ready = {}, {}, Ready(ctx.pockets, ctx.mode)
    for _, e in ipairs(entries) do
        e.yours, e.sendTo, e.sendName, e.sendList, e.listRank, e.sellRank = nil, nil, nil, nil, nil, nil
        local hits, unsure = ns.PocketHits(ctx.pockets, e, ctx, ready)
        e.hits, e.fillHit, e.listOn, e.listLine = hits, nil, nil, nil
        local top = hits[1]
        if (top and top.p.kind == "trade" and top.level < ITEM_LEVEL) or (not top and e.group == "lockbox") then
            top = Wanted(e, ctx) or top
        end
        if not top then
            e.place, e.reason = "stay", unsure and "Its details are not known yet." or "On none of your lists."
        elseif top.p.kind == "trade" and unsure and top.level < ITEM_LEVEL then
            -- (never sold on half the facts)
            e.place, e.reason = "stay", "Its details are not known yet: decided once they are."
        elseif top.p.kind == "pouch" and top.live and top.amount then
            local filter = top.key:find("^g:") and ns.Filter(top.key:sub(3))
            local each = filter and filter.amount == "each"
            local key = top.key .. (each and (":" .. e.itemID) or "")
            local pool = pools[key]
            if not pool then
                pool = { want = 0, hit = top, each = each }
                pools[key] = pool
                table.insert(order, pool)
            end
            -- (the larger demand of the lit lists counts, not their sum)
            for _, hit in ipairs(hits) do
                if hit.key == top.key and hit.live and hit.amount then pool.want = math.max(pool.want, hit.amount) end
            end
            table.insert(pool, e)
        else
            Apply(e, top, ctx, names)
        end
    end
    for _, pool in ipairs(order) do
        table.sort(pool, Better)
        local used, kept = 0, {}
        for _, e in ipairs(pool) do
            -- (stacks of one item merge when the bags are sorted: they count as merged)
            local count, size = e.count or 1, math.max(e.f.maxStack or 1, 1)
            local before = kept[e.itemID] or 0
            local extra = math.ceil((before + count) / size) - math.ceil(before / size)
            local word = ns.AmountWord(pool.want, pool.each, pool.hit.key:find("^i:") and size == 1)
            if used + extra <= pool.want then
                used = used + extra
                kept[e.itemID] = before + count
                Apply(e, pool.hit, ctx, names)
                e.reason = e.reason .. " It asks for " .. word .. "."
            else
                -- the rest: where another list says, else the bank. A Carry list lit for this loadout has had its share
                local other
                for _, hit in ipairs(e.hits) do
                    if not other and not (hit.p.kind == "pouch" and hit.live) then other = hit end
                end
                if other then
                    Apply(e, other, ctx, names)
                else
                    e.place, e.yours = "bank", true
                    e.reason = "More than your Carry list " .. Quote(pool.hit.p) .. " asks for (" .. word .. ")."
                end
            end
        end
        -- (owner, 2026-12-20: "I want two slots of bandages: take one Heavy Silk too") slots "my level" cannot fill are filled
        -- with the best of the same kind below your level, if only a Sell list (or none) had a say about them
        local fk = pool.hit.key:match("^g:(.-)@mine$")
        if fk and used < pool.want and ns.FilterMatches and not (ns.db and ns.db.bestIsMine == false) then
            local more = {}
            for _, e in ipairs(entries) do
                local top = e.hits and e.hits[1]
                if e.place ~= "bags" and (not top or (top.p.kind == "trade" and top.level < ITEM_LEVEL))
                    and ns.FilterMatches(fk .. "@below", e, ctx) == true then
                    table.insert(more, e)
                end
            end
            table.sort(more, Better)
            for _, e in ipairs(more) do
                local count, size = e.count or 1, math.max(e.f.maxStack or 1, 1)
                local before = kept[e.itemID] or 0
                local extra = math.ceil((before + count) / size) - math.ceil(before / size)
                if used + extra <= pool.want then
                    used = used + extra
                    kept[e.itemID] = before + count
                    Apply(e, pool.hit, ctx, names)
                    e.fillHit = pool.hit   -- (the slot's tooltip lists it under "You have now")
                    e.reason = e.reason .. " It asks for " .. ns.AmountWord(pool.want, pool.each, false) .. ", and nothing better fills the rest."
                end
            end
        end
    end
end

-- (pure; owner, 2026-12-21: "the drink runs out: say so, grey, then yellow") what the Carry lists lit in the loadout ask for in
-- slots, against what you carry: only the ones running short, the lowest first. entries = decided (ApplyLists), carried[bag] = a
-- bag of yours. { label, have, banked, want (items, nil: not known), ratio, level = "low" | "critical" | "out" }
local LOW_AT, CRITICAL_AT = 0.40, 0.20
function ns.SupplyStatus(pockets, mode, entries, carried)
    local asks = {}
    for _, p in ipairs(pockets or {}) do
        if p.kind == "pouch" and p.live and Live(p, mode) then
            for what, n in pairs(p.amounts or {}) do
                local filter = not what:find("^i:") and ns.Filter(what)
                if what:find("^i:") or (filter and filter.amount ~= "each") then
                    local a = asks[what]
                    if not a then
                        a = { key = what:find("^i:") and what or ("g:" .. what), stacks = 0, label = filter and ((filter.node and filter.node.label) or filter.label), have = 0, banked = 0, size = 0 }
                        asks[what] = a
                    end
                    a.stacks = math.max(a.stacks, n)
                end
            end
        end
    end
    local out, haveBy, every = {}, {}, {}
    if next(asks) == nil then return out, haveBy, every end
    for _, e in ipairs(entries or {}) do
        local count, size = e.count or 1, e.f and e.f.maxStack or 1
        for _, a in pairs(asks) do
            local hit = e.fillHit and e.fillHit.key == a.key
            for _, h in ipairs(e.hits or {}) do
                if h.key == a.key and h.p.kind == "pouch" and h.live then hit = true end
            end
            if hit then
                if carried[e.bag] then a.have = a.have + count else a.banked = a.banked + count end
                a.size = math.max(a.size, size)
                if not a.label and e.f and e.f.name and a.key:find("^i:") then a.label = e.f.name end
            end
        end
    end
    for _, a in pairs(asks) do
        haveBy[a.key] = a.have
        local want = a.size > 0 and a.stacks * a.size or nil
        if a.have > 0 or a.banked > 0 then
            table.insert(every, { key = a.key, label = a.label or "Supplies", have = a.have, banked = a.banked, want = want })
        end
        local ratio = want and a.have / want or nil
        local level = a.have == 0 and "out" or (ratio and ratio <= CRITICAL_AT and "critical") or (ratio and ratio <= LOW_AT and "low") or nil
        if level then
            table.insert(out, { key = a.key, label = a.label or "Supplies", have = a.have, banked = a.banked, want = want,
                ratio = ratio or 0, level = level })
        end
    end
    table.sort(out, function(x, y)
        if x.ratio ~= y.ratio then return x.ratio < y.ratio end
        return x.key < y.key
    end)
    table.sort(every, function(x, y) return x.key < y.key end)
    return out, haveBy, every
end

-- does a list of this kind hold the decided entry? found, and whether one of those lives in the loadout
-- (Bank Buddy's border around them)
function ns.PocketOfKind(e, kind)
    local found, live = false, false
    for _, hit in ipairs(e and e.hits or {}) do
        if hit.p.kind == kind then
            found = true
            live = live or hit.live
        end
    end
    return found, live
end

---------------------------------------------------------------------------
-- This character's pockets
---------------------------------------------------------------------------

-- every kind has its "Other" pocket (owner, 0.1.242): always there, even empty, never dissolved: a
-- place to drop anything. A Pouch's lives nowhere until you tick a loadout, the others everywhere
local OTHER = "Other"

local function LiveAtFirst(kind)
    local live = {}
    if kind ~= "pouch" then
        for _, l in ipairs(ns.LOADOUTS) do live[l.key] = true end
    end
    return live
end

local owners = setmetatable({}, { __mode = "k" })

-- (owner, 2026-12-19: "the order of the groups, and of what is added inside a group, counts in the sort") a list
-- keeps its entries in the order they were added, p.order = { "i:<itemID>" | "g:<category key>" ... }; the
-- order of the lists is their order in the store. Kept right lazily: what is on the list and not in the order
-- goes last (by key, so it is the same every time), what is no longer on it drops out
local version, posCache = 0, setmetatable({}, { __mode = "k" })

local function OnList(p, key)
    local kind, value = key:match("^(%a):(.+)$")
    if kind == "i" then return p.items[tonumber(value)] == true end
    if kind == "g" then return p.groups[value] == true or (p.amounts and p.amounts[value] ~= nil) or false end
    return false
end

-- (owner, 2026-12-20: "groups in the Bank list, only to see my rules better") a list can hold named groups: a marker
-- "s:<id>" in p.order opens one (p.sections[id] = its name); what follows it, up to the next marker, is in it. The
-- first entries, before any marker, are in no group. Groups change nothing but how the list is shown and read.
function ns.PocketEntries(p)
    local out, have, full = {}, {}, {}
    for _, key in ipairs(p.order or {}) do
        local sid = key:match("^s:(%d+)$")
        if sid then
            if p.sections and p.sections[tonumber(sid)] and not have[key] then have[key] = true table.insert(full, key) end
        elseif not have[key] and OnList(p, key) then
            have[key] = true
            table.insert(out, key)
            table.insert(full, key)
        end
    end
    local extra = {}
    for id in pairs(p.items or {}) do
        local key = "i:" .. id
        if not have[key] then table.insert(extra, key) end
    end
    local seen = {}
    for g in pairs(p.groups or {}) do seen[g] = true end
    for g in pairs(p.amounts or {}) do if not g:find("^i:") then seen[g] = true end end
    for g in pairs(seen) do
        local key = "g:" .. g
        if not have[key] then table.insert(extra, key) end
    end
    table.sort(extra)
    for _, key in ipairs(extra) do table.insert(out, key) table.insert(full, key) end
    p.order = full
    return out
end

-- the list as groups: { { id = nil | n, name = nil | text, keys = { entries } }, ... }, the first one is the part before any group
function ns.PocketSections(p)
    ns.PocketEntries(p)
    local out = { { keys = {} } }
    for _, key in ipairs(p.order or {}) do
        local sid = key:match("^s:(%d+)$")
        if sid then
            local id = tonumber(sid)
            table.insert(out, { id = id, name = p.sections[id], keys = {} })
        else
            table.insert(out[#out].keys, key)
        end
    end
    return out
end

-- the group an entry is in: id, name (nil: none)
function ns.PocketSectionOf(p, key)
    if not (p and p.sections and next(p.sections)) then return nil end
    for _, s in ipairs(ns.PocketSections(p)) do
        for _, k in ipairs(s.keys) do
            if k == key then return s.id, s.name end
        end
    end
end

local function Positions(p)
    local c = posCache[p]
    if c and c.version == version then return c.map end
    local map = {}
    for i, key in ipairs(ns.PocketEntries(p)) do map[key] = i end
    posCache[p] = { version = version, map = map }
    return map
end

-- where an entry ("i:<itemID>" | "g:<filter>") stands on its list
function ns.PocketPlace(p, key)
    return Positions(p)[key] or 999
end

---------------------------------------------------------------------------
-- The lists a character starts with
---------------------------------------------------------------------------

-- (owner, 2026-12-20: "you have learned many habits, change the default lists as you like") what players of the
-- game do with their bags, as lists: what never leaves you, what you use up, what a dungeon asks for, the quests
-- you are on, the camp, and what you craft with. contents(class) = the entries in their order: a filter's key, an
-- itemID, or { either, stacks }. A list made from one carries default = id.
ns.DEFAULT_PACKAGES = {
    { id = "basics", name = "Always with me", live = { "quest", "raid", "craft" },
      -- The Hearthstone, the sleeping bag, your class reagents and your gathering tools.
      contents = function(class)
          return { 6948, 211527, { "classitem@mine", 1 }, class == "HUNTER" and "ammo@mine" or false, "gathering@mine" }
      end },
    { id = "supplies", name = "Supplies", live = { "quest", "raid" },
      -- Food, drink, bandages and potions of your level, a few stacks of each.
      contents = function(class)
          return { { "food@mine", 1 }, ns.UsesMana(class) and { "drink@mine", 1 } or false, { "bandage@mine", 2 },
              { "healing@mine", 2 }, "stone", ns.UsesMana(class) and { "mana@mine", 2 } or { "rage@mine", 2 } }
      end },
    { id = "dungeon", name = "Dungeon supplies", live = { "raid" },
      -- More potions and drink, elixirs, stones and oils, for Dungeons & Raids. In the bank while you quest.
      contents = function(class)
          return { { "healing@mine", 4 }, ns.UsesMana(class) and { "mana@mine", 4 } or { "rage@mine", 4 },
              ns.UsesMana(class) and { "drink@mine", 2 } or false, { "buff@mine", 1 }, { "oil@mine", 1 }, { "classitem@mine", 2 } }
      end },
    { id = "quest", name = "Quest items", live = { "quest", "raid", "craft" },
      -- What the quests in your log use, and the rest of the quest items and deliveries: writs, crates, what begins a quest.
      contents = function() return { "quest@active", "parent:quest" } end },
    { id = "camping", name = "Camping", live = { "quest", "raid", "craft" },
      -- Campfires and what you set up around them. The sleeping bag is always with you.
      contents = function() return { "camping" } end },
    { id = "crafting", name = "Crafting", live = { "craft" },
      -- Your crafting tools and the materials your professions use: in the bags for Crafting, else in the bank.
      contents = function() return { "crafting@mine", "parent:mats@mine" } end },
}

-- (owner, 2026-12-20: "what is above my level I can collect in the bank, my level is in the bags, the small ones are
-- for Sell"; "far below your level must not be a rule I can't change") the Bank and the Sell list. The first one on
-- the Sell list lies furthest at the back of the bags
ns.DEFAULT_SINGLES = {
    stash = function()
        -- (owner, 2026-12-20: groups like the Sell list)
        return { "#Supplies for later", "parent:potions@above", "parent:food@above", "parent:aid@above",
            "#Gear for later", "parent:gear@above", "#Recipes for later", "recipe@later",
            "#Books and crates", "book", "waylaid@fill", "#Other" }
    end,
    trade = function(class)
        -- (owner, 2026-12-20: "groups by category, easier to see through")
        return { "#Junk and finished quests", "junk", "quest@old", "#Food and drink", "parent:food@below", not ns.UsesMana(class) and "drink" or false,
            "#Potions", "parent:potions@below", "parent:potions@other", "#Bandages and cures", "parent:aid@below",
            "#Recipes", "recipe@known", "recipe@other",
            "#Gear and the rest", "parent:gear@other", "parent:class@other", "container@mine", "container@below", "container@other", "parent:mats@other", "#Other" }
    end,
}

local function CharClass(key)
    local saved = ns.db.chars and ns.db.chars[key]
    if saved and saved.class then return saved.class end
    if key == ns.CharKey() then return (select(2, UnitClass("player"))) end
end

-- (owner, 2026-12-21: "suggested starting configurations, one of them empty") what a character's lists start from:
--   empty  = no lists at all: Bag Buddy as a simple WoW bag, nothing is moved or decided, the bags sort the game's way
--   locked = one Carry list with what you want to stay in your bags (the Hearthstone, the gathering tools) and an empty Bank
--            list, for the player to fill with what to lock in place; everything else is left where it is
--   full   = the default lists above
-- The pick is db.startConfig (chosen in the first-run window or in Settings > Other > Lists), used whenever a
-- character's lists are made or reset
ns.START_CONFIGS = {
    { key = "full", label = "Bag Buddy", about = "Lists for your supplies, quests, camp and crafting, a Bank list and a Sell list: Bag Buddy packs, sorts and sells." },
    { key = "locked", label = "Locked places", about = "One list for what stays in your bags (the Hearthstone and your gathering tools) and an empty Bank list: put on them what you want locked in place. Everything else is left where it is." },
    { key = "empty", label = "Plain bags", about = "No lists: your bags work as the game's own. Nothing is moved or decided; Sort Bags is the game's." },
}
local LOCKED_PACKAGES = {
    { id = "locked", name = "Locked", live = { "quest", "raid", "craft" },
      contents = function() return { 6948, "gathering@mine" } end },
}

function ns.StartConfig()
    local pick = ns.db and ns.db.startConfig
    for _, c in ipairs(ns.START_CONFIGS) do if c.key == pick then return pick end end
    return "full"
end

-- a list of this character's is that default when it was made from it, or has its name (never a
-- second one next to a list of yours)
local function HasDefault(s, def)
    for _, p in ipairs(s.list) do
        if p.kind == "pouch" and (p.default == def.id or (p.name or ""):lower() == def.name:lower()) then
            return true
        end
    end
    return false
end

-- the entries of a default onto a list
local function FillDefault(p, contents)
    for _, entry in ipairs(contents) do
        local what, stacks = entry, nil
        if type(entry) == "table" then what, stacks = entry[1], entry[2] end
        local title = type(what) == "string" and what:match("^#(.+)$")
        if title then
            -- (a "#Name" entry starts a group of that name)
            p.sections = p.sections or {}
            local id = (p.nextSection or 0) + 1
            p.nextSection = id
            p.sections[id] = title
            table.insert(p.order, "s:" .. id)
        elseif type(what) == "number" then
            p.items[what] = true
            table.insert(p.order, "i:" .. what)
            if stacks then p.amounts["i:" .. what] = stacks end
        elseif what then
            if stacks then p.amounts[what] = stacks else p.groups[what] = true end
            table.insert(p.order, "g:" .. what)
        end
    end
end

local function MakeDefault(s, key, def)
    local live = {}
    for _, mode in ipairs(def.live) do live[mode] = true end
    local p = { id = s.next, kind = "pouch", name = def.name, items = {}, groups = {}, live = live, amounts = {},
        default = def.id, order = {} }
    FillDefault(p, def.contents(CharClass(key)))
    s.next = s.next + 1
    table.insert(s.list, p)
    owners[p] = key
    return p
end

-- the first lists, once per character (a list you delete does not come back by itself); not for a
-- name that is no character of yours
local function Seed(s, key)
    if s.defaults then return end
    if not (key == ns.CharKey() or (ns.db.chars and ns.db.chars[key])) then return end
    s.defaults = 4
    local config = ns.StartConfig()
    local packages = config == "full" and ns.DEFAULT_PACKAGES or config == "locked" and LOCKED_PACKAGES or {}
    for _, def in ipairs(packages) do
        if not HasDefault(s, def) then MakeDefault(s, key, def) end
    end
    for _, p in ipairs(s.list) do
        -- (the locked places: the Bank list is called Locked too, and holds nothing yet)
        if config == "locked" and p.fixed and p.kind == "stash" then p.name = "Locked" end
        local contents = config == "full" and p.fixed and ns.DEFAULT_SINGLES[p.kind]
        if contents then
            p.order, p.amounts = {}, p.amounts or {}
            FillDefault(p, contents(CharClass(key)))
        end
    end
end

-- (a filter the game version or Bag Buddy no longer knows says nothing: off the list)
local function DropUnknown(p)
    for _, set in ipairs({ p.groups, p.amounts or {} }) do
        for key in pairs(set) do
            if not (key:find("^i:") and p.items[tonumber(key:sub(3))]) and not ns.Filter(key) then set[key] = nil end
        end
    end
end

local function Store(key)
    key = key or ns.CharKey()
    ns.db.pockets = ns.db.pockets or {}
    local s = ns.db.pockets[key]
    if not s then
        s = { next = 1, list = {} }
        ns.db.pockets[key] = s
    end
    for _, k in ipairs(ns.POCKET_KINDS) do
        -- (a Send list always has whom: no Other one)
        local found = k.picks
        for _, p in ipairs(s.list) do
            if p.kind == k.key and p.fixed then found = true break end
        end
        if not found then
            table.insert(s.list, { id = s.next, kind = k.key, name = k.single and k.label or OTHER, fixed = true,
                items = {}, groups = {}, live = LiveAtFirst(k.key) })
            s.next = s.next + 1
        end
    end
    Seed(s, key)
    for _, p in ipairs(s.list) do
        owners[p] = key
        DropUnknown(p)
    end
    return s
end

function ns.Pockets(key)
    return Store(key).list
end

function ns.PocketOwner(p)
    return owners[p]
end

function ns.PocketExists(p, key)
    if not p or not key or owners[p] ~= key then return false end
    local store = ns.db and ns.db.pockets and ns.db.pockets[key]
    for _, candidate in ipairs(store and store.list or {}) do
        if candidate == p then return true end
    end
    return false
end

-- the kind's pockets, its Other last
function ns.PocketsOf(kind, key)
    local out, other = {}, nil
    for _, p in ipairs(ns.Pockets(key)) do
        if p.kind == kind then
            if p.fixed then other = p else table.insert(out, p) end
        end
    end
    table.insert(out, other)
    return out
end

-- (owner, 2026-12-18: "a pack button opens the tab of its lists when they are completely empty") the kind of
-- list a pack option works from, when there is nothing on it yet, else nil: a loadout reads the Carry lists lit
-- in it, Sending the Send lists. Selling works from the prices, not from a list, so it is never "empty".
-- A list holds something when it has an item, a category or an amount.
function ns.PackNeedsList(key)
    local kind, mode
    if key == "sell" then return nil
    elseif key == "mail" then kind = "hoard"
    else kind, mode = "pouch", key end
    for _, p in ipairs(ns.Pockets()) do
        if p.kind == kind and (not mode or (p.live and p.live[mode]))
            and (next(p.items or {}) or next(p.groups or {}) or next(p.amounts or {})) then
            return nil
        end
    end
    return kind
end

-- (owner, 2026-12-21) true when every sort would be the same: nothing on any list, or only lists that count alike in every
-- loadout (a Carry or Bank list lit in all of them, e.g. the locked places), and nothing to send or sell. Then the loadouts,
-- Selling and Sending have nothing to choose between: a brush sorts, the options wait for more complex lists
function ns.SimpleLists(key)
    for _, p in ipairs(ns.Pockets(key)) do
        if next(p.items or {}) or next(p.groups or {}) or next(p.amounts or {}) then
            if p.kind == "hoard" or p.kind == "trade" then return false end
            for _, l in ipairs(ns.LOADOUTS) do
                if not (p.live and p.live[l.key]) then return false end
            end
        end
    end
    return true
end

function ns.OtherPocket(kind)
    for _, p in ipairs(ns.Pockets()) do
        if p.kind == kind and p.fixed then return p end
    end
end

local function Changed()
    version = version + 1
    ns.Fire("rulesChanged")
end

-- a new entry goes last on its list (the list's old entries keep their places first)
local function Append(p, key)
    for _, k in ipairs(p.order or {}) do if k == key then return end end
    p.order = p.order or {}
    table.insert(p.order, key)
    if p.addTo ~= nil and ns.PocketPutIn then ns.PocketPutIn(p, key, p.addTo or nil) end
end

-- an entry to the end of a group (id nil: the part before the first group)
function ns.PocketPutIn(p, key, id)
    ns.PocketEntries(p)
    local order = p.order
    for i, k in ipairs(order) do
        if k == key then table.remove(order, i) break end
    end
    local at, marker = #order + 1, nil
    if id then
        for i, k in ipairs(order) do
            if k == "s:" .. id then marker = i break end
        end
        if not marker then table.insert(order, key) return end
    end
    for i = (marker or 0) + 1, #order do
        if order[i]:find("^s:") then at = i break end
    end
    table.insert(order, at, key)
end

function ns.PocketToSection(p, key, id)
    ns.PocketPutIn(p, key, id)
    version = version + 1
    ns.Fire("rulesChanged")
end

function ns.PocketAddSection(p, name)
    if not (p and name and name ~= "") then return nil end
    ns.PocketEntries(p)
    p.sections = p.sections or {}
    local id = (p.nextSection or 0) + 1
    p.nextSection = id
    p.sections[id] = name
    table.insert(p.order, "s:" .. id)
    version = version + 1
    ns.Fire("rulesChanged")
    return id
end

function ns.PocketRenameSection(p, id, name)
    if not (p and p.sections and p.sections[id] and name and name ~= "") then return end
    p.sections[id] = name
    version = version + 1
    ns.Fire("rulesChanged")
end

-- a group goes, its entries stay on the list (in the group before it)
function ns.PocketRemoveSection(p, id)
    if not (p and p.sections and p.sections[id]) then return end
    p.sections[id] = nil
    for i, k in ipairs(p.order or {}) do
        if k == "s:" .. id then table.remove(p.order, i) break end
    end
    version = version + 1
    ns.Fire("rulesChanged")
end

-- a new pocket: a Pouch lives in no loadout until you tick one, the put-away kinds in all
function ns.NewPocket(kind, name, key)
    local s = Store(key)
    local live = LiveAtFirst(kind)
    local n = #ns.PocketsOf(kind, key)
    local p = { id = s.next, kind = kind, name = name or (ns.POCKET_KIND[kind].label .. " " .. n),
        items = {}, groups = {}, live = live }
    s.next = s.next + 1
    table.insert(s.list, p)
    owners[p] = key or ns.CharKey()
    Changed()
    return p
end

function ns.DeletePocket(p)
    if p.fixed then return end
    local list = Store(owners[p]).list
    for i, q in ipairs(list) do
        if q == p then table.remove(list, i) break end
    end
    Changed()
end

-- (owner, 2026-12-19) every list of the character deleted, the defaults made again
function ns.ResetLists(key)
    key = key or ns.CharKey()
    ns.db.pockets = ns.db.pockets or {}
    ns.db.pockets[key] = nil
    Store(key)
    Changed()
end

-- (owner, 2026-12-21) the pick of a starting configuration: remembered for every character made or reset from now on, and
-- made for this one now (its lists are replaced)
function ns.SetStartConfig(config, key)
    local known
    for _, c in ipairs(ns.START_CONFIGS) do if c.key == config then known = true end end
    if not known then return false end
    ns.db.startConfig = config
    ns.ResetLists(key)
    return true
end

-- whether any list of the character holds anything: with none, Bag Buddy decides nothing and the game's sort is the sort
function ns.HasAnyList(key)
    for _, p in ipairs(ns.Pockets(key)) do
        if next(p.items or {}) or next(p.groups or {}) or next(p.amounts or {}) then return true end
    end
    return false
end

function ns.RenamePocket(p, name)
    name = name and strtrim and strtrim(name) or name
    if name and name ~= "" then p.name = name end
    Changed()
end

function ns.SetPocketLive(p, mode, on)
    p.live[mode] = on and true or nil
    Changed()
end

-- a Send list's people (owner, 0.1.284: one or more; the list has a name of its own)
function ns.PocketRecipients(p)
    return p.to or {}
end

function ns.HasPocketRecipient(p, key)
    for _, k in ipairs(ns.PocketRecipients(p)) do if k == key then return true end end
    return false
end

function ns.SetPocketRecipient(p, key, on)
    if not key or key == "" then return end
    p.to = p.to or {}
    for i = #p.to, 1, -1 do if p.to[i] == key then table.remove(p.to, i) end end
    if on then table.insert(p.to, key) end
    Changed()
end

-- the category of an item, as you have it (Filters.lua), nil while its details are not known
function ns.GroupOf(itemID, link)
    local ok, base = pcall(function()
        local e = ns.EntryOf(itemID, link)
        if not (e.f and e.f.name and e.f.name ~= "") then return nil end
        return (select(2, ns.Judge(e)))
    end)
    return ok and base or nil
end

-- (pure but for the facts) what a dropped item offers: the item itself, then the filters it can go by, the
-- narrowest first, each with its fits and which one of them it is (ns.FiltersOf), and the roles you tagged it with
function ns.PocketChoices(itemID, link, owner)
    local f = ns.Facts(itemID, link)
    local out = { item = f.name ~= "" and f.name or nil, filters = {}, roles = {} }
    if not out.item then return out end
    local ctx = ns.FitContext(owner)
    local e
    if owner and owner ~= ns.CharKey() then
        e = { itemID = itemID, link = link, f = f, count = 1, quality = f.quality or 1, bound = false,
            quest = f.classID == 12, slots = f.slots }
    else
        e = ns.EntryOf(itemID, link)
    end
    e.group, e.base, e.why = ns.Judge(e, ctx)
    out.filters = ns.FiltersOf(e, ctx)
    local tags = ctx.gearTags and ctx.gearTags[itemID]
    for _, r in ipairs(ns.GEAR_ROLES or {}) do
        if tags and tags[r.key] and (f.classID == 2 or f.classID == 4) then
            table.insert(out.roles, { key = "gear:role:" .. r.key, label = r.label })
        end
    end
    return out
end

function ns.PocketAddGroup(p, group)
    if not (p and ns.Filter(group)) then return end
    ns.PocketEntries(p)
    if not (p.amounts and p.amounts[group]) then p.groups[group] = true end
    Append(p, "g:" .. group)
    Changed()
end

-- how many an entry ("i:<itemID>" | "g:<filter>") of a list asks for (nil: all), and whether it can
function ns.PocketAmountOf(p, key)
    local what = key:find("^i:") and key or key:sub(3)
    return p.amounts and p.amounts[what] or nil
end

function ns.PocketCanAsk(p, key)
    if not (p and p.kind == "pouch" and key) then return false end
    if key:find("^i:") then return p.items[tonumber(key:sub(3))] == true end
    local filter = ns.Filter(key:sub(3))
    return filter ~= nil and filter.amount ~= nil
end

-- a Carry list's entry as a number of stacks, or all of it ("all"). Returns whether it changed
function ns.PocketSetAmount(p, key, stacks)
    if not (ns.PocketCanAsk(p, key) and OnList(p, key)) then return false end
    local item = key:find("^i:") ~= nil
    local what = item and key or key:sub(3)
    ns.PocketEntries(p)
    p.amounts = p.amounts or {}
    if stacks == "all" then
        p.amounts[what] = nil
        if not item then p.groups[what] = true end
    elseif type(stacks) == "number" and stacks >= 1 and stacks == math.floor(stacks) then
        p.amounts[what] = stacks
        if not item then p.groups[what] = nil end
    else
        return false
    end
    Changed()
    return true
end

-- which ones of it: a filter's entry changed to another fit of the same (nil: all of them), in its place and
-- with its number. Returns the new entry's key
function ns.PocketSetFit(p, key, fit)
    local old = key:match("^g:(.+)$")
    local filter = old and ns.Filter(old)
    if not (filter and OnList(p, key)) then return nil end
    local new = filter.node.key .. (fit and ("@" .. fit) or "")
    if new == old or not ns.Filter(new) then return nil end
    ns.PocketEntries(p)
    local order = p.order
    local stacks = p.amounts and p.amounts[old]
    local there = OnList(p, "g:" .. new)
    p.groups[old] = nil
    if p.amounts then p.amounts[old] = nil end
    if not there then
        if stacks then p.amounts[new] = stacks else p.groups[new] = true end
        for i, k in ipairs(order) do if k == key then order[i] = "g:" .. new end end
    end
    Changed()
    return "g:" .. new
end

-- add an item, or (asGroup) its category; returns what was added: "item" / group key / nil
function ns.PocketAdd(p, itemID, asGroup)
    if not itemID then return nil end
    if asGroup then
        local group = ns.GroupOf(itemID)
        if not group then return nil end
        ns.PocketAddGroup(p, group)
        return group
    end

    ns.PocketEntries(p)
    p.items[itemID] = true
    Append(p, "i:" .. itemID)
    Changed()
    return "item"
end

function ns.PocketAddDungeonItems(p, key, items)
    if not p or p.kind ~= "pouch" or type(items) ~= "table" or #items == 0 then return false end
    local found = false
    for _, candidate in ipairs(ns.PocketsOf("pouch", key)) do
        if candidate == p then found = true break end
    end
    if not found then return false end
    for _, itemID in ipairs(items) do
        if type(itemID) ~= "number" or itemID < 1 or itemID ~= math.floor(itemID) then return false end
    end
    ns.PocketEntries(p)
    for _, itemID in ipairs(items) do p.items[itemID] = true Append(p, "i:" .. itemID) end
    p.live.raid = true
    Changed()
    return true
end

-- (owner, 0.1.303) a row of one list dragged onto another list's drop slot: c = { itemID } or
-- { group }; asGroup = the category slot. A category goes only on a category slot; an item on the item
-- slot moves as itself, on the category slot its category goes. Returns true when anything moved
function ns.PocketMove(from, to, c, asGroup, chosenGroup)
    if not (from and to and c) then return nil end
    local owner = owners[from]
    if not (owner and ns.PocketExists(from, owner) and ns.PocketExists(to, owner)) then return nil end
    if not (c.group or c.itemID) then return nil end
    local key = c.group and ("g:" .. c.group) or ("i:" .. c.itemID)
    if not OnList(from, key) then return nil end
    if c.group and from == to then return nil end
    ns.PocketEntries(from)
    ns.PocketEntries(to)
    local stacks = ns.PocketAmountOf(from, key)
    local what = c.group or key
    if c.itemID and asGroup then
        -- (an item dropped on a list as one of its filters)
        local group = chosenGroup or (owner == ns.CharKey() and ns.GroupOf(c.itemID, c.link))
        if not (group and ns.Filter(group)) then return nil end
        if not (to.amounts and to.amounts[group]) then to.groups[group] = true end
        Append(to, "g:" .. group)
    else
        if from == to then return nil end
        -- (a number of stacks stays with it on another Carry list)
        if c.itemID then to.items[c.itemID] = true end
        if stacks and to.kind == "pouch" then
            to.amounts = to.amounts or {}
            to.amounts[what] = stacks
            if c.group then to.groups[c.group] = nil end
        elseif c.group then
            if to.amounts then to.amounts[c.group] = nil end
            to.groups[c.group] = true
        end
        Append(to, key)
    end
    if c.group then from.groups[c.group] = nil else from.items[c.itemID] = nil end
    if from.amounts then from.amounts[what] = nil end
    Changed()
    return true
end

-- (drag and drop within a list) the entry takes the place of the one it is dropped on
-- (owner, 2026-12-20) with `side` "before" or "after" it goes just before or after the one it is dropped beside, as a
-- text cursor between two slots says
function ns.PocketReorder(p, key, targetKey, side)
    ns.PocketEntries(p)
    local order = p.order
    local from, to
    for i, k in ipairs(order) do
        if k == key then from = i end
        if k == targetKey then to = i end
    end
    if not (from and to) or from == to then return false end
    table.remove(order, from)
    if side then
        to = 0
        for i, k in ipairs(order) do if k == targetKey then to = i end end
        if side == "after" then to = to + 1 end
    end
    table.insert(order, to, key)
    Changed()
    return true
end

-- (a list's title dropped on another list) it takes that list's place; the fixed one stays last
function ns.PocketListReorder(p, target)
    local owner = owners[p]
    if not owner or p == target or p.fixed or p.kind ~= target.kind or not ns.PocketExists(target, owner) then return false end
    local list = Store(owner).list
    local from, to
    for i, q in ipairs(list) do
        if q == p then from = i end
        if q == target then to = i end
    end
    if not (from and to) then return false end
    table.remove(list, from)
    if target.fixed then
        to = nil
        for i, q in ipairs(list) do if q.kind == p.kind and not q.fixed then to = i + 1 end end
        to = to or from
    end
    table.insert(list, to, p)
    Changed()
    return true
end

function ns.MovePocket(p, delta)
    local owner = owners[p]
    if not owner or p.fixed then return false end
    local list = Store(owner).list
    local at
    for i, q in ipairs(list) do if q == p then at = i break end end
    if not at then return false end
    local to = at + delta
    while list[to] and (list[to].kind ~= p.kind or list[to].fixed) do
        if list[to].fixed and list[to].kind == p.kind then return false end
        to = to + delta
    end
    if not list[to] then return false end
    list[at], list[to] = list[to], list[at]
    Changed()
    return true
end

function ns.PocketRemoveItem(p, itemID)
    p.items[itemID] = nil
    if p.amounts then p.amounts["i:" .. itemID] = nil end
    Changed()
end

function ns.PocketRemoveGroup(p, group)
    p.groups[group] = nil
    if p.amounts then p.amounts[group] = nil end
    Changed()
end

-- Is this stack (or, without one, the item) yours to keep: its details are not known, or a list other than Sell
-- has it. Nothing of those is ever sold or offered to throw away
function ns.OnProtectingList(itemID, link, bag, slot)
    if not ns.db then return nil end
    local e = bag and slot and ns.PlaceOf(bag, slot)
    if e and e.itemID ~= itemID then e = nil end
    if not e then
        e = ns.EntryOf(itemID, link)
        ns.Decide({ e }, ns.Context())
    end
    if not (e.f and e.f.name and e.f.name ~= "" and e.f.classID ~= 99) then return true end
    return e.yours == true and e.place ~= "sell"
end

-- Keep (the Clean Up window; owner, 2026-12-19): "keep it in your bags" or "keep it in the bank" = the item goes on
-- the Other list of that kind, which is a list like any other (a Carry one lit in every loadout), and
-- can be dragged to another list from there
function ns.KeepItem(itemID, where)
    if where == "bank" then
        ns.PocketAdd(ns.OtherPocket("stash"), itemID)
    elseif where == "bags" then
        local p = ns.OtherPocket("pouch")
        for _, l in ipairs(ns.LOADOUTS) do p.live[l.key] = true end
        ns.PocketAdd(p, itemID)
    else
        return false
    end
    return true
end
