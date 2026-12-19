--[[
Bag Buddy - pockets (docs/vision.md): the only rule system. A pocket has a kind (what it is for), a
name, its contents (items, and categories: Bag Buddy's groups) and the loadouts it lives in.

  Pouch      takes it out of the bank into your bags, for the loadouts you tick (none at first)
  Stash      puts it into the bank at every bank visit
  Hoard      collects it in the bank, for later or for another of your characters
  Coffer     never sold, never thrown away: it stays where it is (and combines with any other)
  Trade Bag  always sold, at a vendor or at auction

The put-away kinds live in every loadout at first. A Pouch not living in the loadout sends its items to
the bank; a put-away pocket not living in it leaves them to Bag Buddy. Conflicts, between living
pockets: one naming the item beats one naming its category; at the same level a Pouch beats the
put-away kinds. Without a pocket Bag Buddy decides by itself.

BagBuddyDB.pockets[charKey] = { next = id, defaults = 1 (the first lists were made), list = { { id, kind, name,
items = { [itemID] = true }, groups = { [group] = true }, live = { [loadout] = true },
amounts = { [group] = slots } (a Carry list: the best of the category in that many slots, not all of it),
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
      about = "Puts it into the bank at every bank visit: yours, but never carried." },
    -- (owner, 0.1.269: was "Collect" in the bank; now sent, to one of your characters or a friend,
    -- picked when the list is made)
    -- (owner, 0.1.276: waits in the bank in every loadout; the Send Run takes it out: no loadout icons)
    { key = "hoard", label = "Send", plural = "Send", color = { 1, 0.45, 0.7 }, always = true,               -- rose
      badges = { "Interface\\Icons\\INV_Letter_15", "Interface\\Minimap\\Tracking\\Mailbox" }, picks = true,
      about = "Mailed to a character of yours or a friend, from your bags or the bank." },
    -- (owner, 0.1.274: what you sell is needed in no loadout: always on, no loadout icons)
    { key = "trade", label = "Sell", plural = "Sell", single = true, color = { 1, 0.82, 0.2 }, always = true,      -- gold
      badges = { "Interface\\MoneyFrame\\UI-GoldIcon" },
      about = "Always sold, at a vendor or at auction, even what Bag Buddy would keep." },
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

-- (owner: a Carry list can ask for a number of bag slots of a category instead of all of it) the
-- numbers on offer, and how a number reads: "best" categories count slots of the best items, "each"
-- categories slots of every item
ns.POCKET_AMOUNTS = { 1, 2, 3, 4, 6 }

function ns.AmountWord(n, each)
    if each then return n .. " of each" end
    return n == 1 and "1 slot" or (n .. " slots")
end

---------------------------------------------------------------------------
-- The verdict (pure, tested in the smoke test)
---------------------------------------------------------------------------

-- Which pocket decides an item in a loadout: returns the deciding pocket (or nil), whether it lives
-- in the loadout, and the living Coffer naming it (or nil).
-- (owner, 2026-12-19) categories that are what Bag Buddy's own judgement says of an item, for the default lists:
-- grey items; the materials your professions use; the materials none of your professions use
local MATERIALS = { campmats = true, crafting = true, cloth = true, leather = true, metal = true, herb = true,
    meat = true, elemental = true, enchanting = true, parts = true, gem = true, mats = true }
ns.AUTO_GROUPS = {
    { key = "auto:junk", label = "Junk (grey items)", icon = "Interface\\Icons\\INV_Misc_Bag_09_Grey",
      matches = function(j) return j.quality == 0 end },
    { key = "auto:mymats", label = "Materials your professions use", icon = "Interface\\Icons\\INV_Misc_Herb_10",
      matches = function(j) return MATERIALS[j.group or ""] == true and j.place ~= "sell" end },
    { key = "auto:othermats", label = "Materials no profession of yours uses", icon = "Interface\\Icons\\INV_Fabric_Linen_01",
      matches = function(j) return MATERIALS[j.group or ""] == true and j.place == "sell" end },
}
ns.AUTO_GROUP = {}
for _, a in ipairs(ns.AUTO_GROUPS) do ns.AUTO_GROUP[a.key] = a end

-- (owner, 2026-12-20: "keep the First Aid ones, sell the rest") recipes by profession: the game's own recipe
-- subtypes. Narrower than "Recipes", so one of these decides before it, whichever list each is on
ns.RECIPE_GROUPS = {}
ns.RECIPE_GROUP = {}
for _, r in ipairs({ { 6, "Alchemy", "Trade_Alchemy" }, { 4, "Blacksmithing", "Trade_BlackSmithing" },
    { 5, "Cooking", "INV_Misc_Food_15" }, { 8, "Enchanting", "Trade_Engraving" },
    { 3, "Engineering", "Trade_Engineering" }, { 7, "First Aid", "Spell_Holy_SealOfSacrifice" },
    { 9, "Fishing", "Trade_Fishing" }, { 1, "Leatherworking", "INV_Misc_ArmorKit_17" },
    { 2, "Tailoring", "Trade_Tailoring" }, { 0, nil, "INV_Misc_Book_09" } }) do
    local g = { key = "subclass:9:" .. r[1], label = r[2] and (r[2] .. " recipes") or "Other skill books",
        icon = "Interface\\Icons\\" .. r[3] }
    table.insert(ns.RECIPE_GROUPS, g)
    ns.RECIPE_GROUP[g.key] = g
end

-- the profession's recipe category of an item, nil for anything else
function ns.RecipeGroupOf(facts)
    return facts and facts.classID == 9 and facts.subClassID ~= nil and ns.RECIPE_GROUP["subclass:9:" .. facts.subClassID] or nil
end

local function GroupLevel(p, group, facts, ctx, itemID, link)
    local recipe = ns.RecipeGroupOf(facts)
    if recipe and p.groups[recipe.key] then return 2.5 end
    if group and p.groups[group] then return 2 end
    local judged = ctx and ctx.judged
    if judged then
        for _, a in ipairs(ns.AUTO_GROUPS) do
            if p.groups[a.key] and a.matches(judged) then return 2 end
        end
    end
    if facts and facts.classID ~= nil and facts.subClassID ~= nil
        and p.groups["subclass:" .. facts.classID .. ":" .. facts.subClassID] then return 2 end
    for _, rule in ipairs(ns.GEAR_POCKET_RULES or {}) do
        if p.groups[rule.key] and ns.GearPocketRuleMatches(rule.key, itemID, facts, ctx, link) == true then return 2 end
    end
    local parent = ns.CategoryParent and ns.CategoryParent(group)
    if parent and p.groups[parent.key] then return 1 end
    if facts and facts.classID ~= nil and p.groups["class:" .. facts.classID] then return 1 end
    return nil
end

function ns.PocketVerdict(pockets, itemID, group, mode, facts, ctx, link)
    local best, bestRank, bestLive
    for _, p in ipairs(pockets or {}) do
        local level = p.items[itemID] and 3 or GroupLevel(p, group, facts, ctx, itemID, link)
        if level then
            local live = p.live[mode] == true or ns.PocketAlways(p)
            -- a living Pouch, then the living put-away kinds; a Pouch living elsewhere only
            -- sends its items back to the bank when nothing else speaks
            local rank
            if p.kind == "pouch" then rank = live and 5 or 1 elseif live then rank = 3 end
            if rank then
                rank = level * 10 + rank
                if not bestRank or rank > bestRank then best, bestRank, bestLive = p, rank, live end
            end
        end
    end
    return best, bestLive
end

-- (pure) the slots the Carry lists lit in a loadout ask of a category: the larger demand counts, not
-- their sum (two slots of food and three make three)
function ns.PocketAmount(pockets, group, mode)
    local most = 0
    for _, p in ipairs(pockets or {}) do
        local n = p.kind == "pouch" and p.live[mode] and p.amounts and p.amounts[group]
        if n and n > most then most = n end
    end
    return most
end

local function Quote(p) return "\"" .. (p.name or "?") .. "\"" end

-- What a pocket makes of a decided entry (pure): sets e.place, e.reason, e.yours. Returns true when a
-- pocket spoke. names(key) = a character's name, for a Hoard's owner
-- (the sort) where a category the Carry lists ask for by slots stands in the bags: the first list lit in the
-- loadout that asks, then its place on that list
function ns.AmountRank(e, ctx)
    local index = 0
    for _, q in ipairs(ctx.pockets or {}) do
        if q.kind == "pouch" and not q.fixed then
            index = index + 1
            if q.live[ctx.mode] and q.amounts and q.amounts[e.group] then
                return index * 1000 + math.min(ns.PocketPosition(q, e.itemID, e.group, e.f) or 999, 999) / 1000
            end
        end
    end
end

function ns.ApplyPockets(e, ctx, names)
    e.pocketContext = ctx
    local p, live = ns.PocketVerdict(ctx.pockets, e.itemID, e.group, ctx.mode, e.f, ctx, e.link)
    e.sendList = nil
    e.listRank, e.sellRank = nil, nil
    if not p then return false end
    if p and p.kind == "pouch" and live then
        -- (the sort: Carry lists in their order, what is on one in the order it was added)
        local index = 0
        if p.fixed then
            index = 900   -- (the Other list: after all the lists you made)
        else
            for _, q in ipairs(ctx.pockets or {}) do
                if q.kind == "pouch" and not q.fixed then
                    index = index + 1
                    if q == p then break end
                end
            end
        end
        e.listRank = index * 1000 + math.min(ns.PocketPosition(p, e.itemID, e.group, e.f, e) or 999, 999) / 1000
    end
    if p then
        local kind = ns.POCKET_KIND[p.kind].label
        if p.kind == "pouch" and live then
            e.place, e.reason = "bags", "On your Carry list " .. Quote(p) .. "."
        elseif p.kind == "pouch" then
            e.place, e.reason = "bank", "On your Carry list " .. Quote(p) .. ". Not in this loadout."
        elseif p.kind == "stash" then
            e.place, e.reason = "bank", "On your Bank list " .. Quote(p) .. "."
        elseif p.kind == "hoard" then
            -- (owner, 0.1.284) one or more: they take turns, so each gets their share
            local list = ns.PocketRecipients(p)
            if #list > 0 then
                ctx.sendTurn = ctx.sendTurn or {}
                local turn = (ctx.sendTurn[p] or 0) + 1
                ctx.sendTurn[p] = turn
                local key = list[(turn - 1) % #list + 1]
                local to = names and names(key) or key
                e.place, e.reason = "send", "On your Send list " .. Quote(p) .. "."
                if #list > 1 then e.reason = e.reason .. " Shared among " .. #list .. "." end
                e.sendTo, e.sendName = key, to
            else
                e.place, e.reason = "bank", "On your Send list " .. Quote(p) .. ". No one picked to send it to."
                e.sendList = true   -- (owner, 0.1.351) still meant for someone: the letter mark
            end
        elseif p.kind == "trade" then
            e.place, e.reason = "sell", "On your " .. kind .. " list " .. Quote(p) .. "."
            -- (the sort: the first on the Sell list goes furthest to the back of the bags)
            e.sellRank = ns.PocketPosition(p, e.itemID, e.group, e.f, e) or 999
        end
    end
    e.yours, e.check = true, nil
    return true
end

-- How an item looks while you arrange pockets (owner, 0.1.241): the colour of the pocket that decides
-- it (else of its Coffer), and the other kinds naming it as small marks. Returns main kind or nil,
-- whether that pocket lives in the loadout, { other kinds } (pure)
function ns.PocketLook(pockets, itemID, group, mode, facts, ctx, link)
    local p, live = ns.PocketVerdict(pockets, itemID, group, mode, facts, ctx, link)
    local main = p
    if not main then
        -- named only by pockets living elsewhere: the first one, faint
        for _, q in ipairs(pockets or {}) do
            if q.items[itemID] or GroupLevel(q, group, facts, ctx, itemID, link) then return q.kind, false, {} end
        end
        return nil
    end
    local others, seen = {}, { [main.kind] = true }
    for _, q in ipairs(pockets or {}) do
        if not seen[q.kind] and (q.items[itemID] or GroupLevel(q, group, facts, ctx, itemID, link)) then
            seen[q.kind] = true
            table.insert(others, q.kind)
        end
    end
    return main.kind, p == nil or live, others
end

-- does a pocket of this kind hold the item (itself or its category)? found, and whether one of those
-- lives in the loadout (pure; Bank Buddy's border around them)
function ns.PocketOfKind(pockets, kind, itemID, group, mode, facts, ctx, link)
    local found, live = false, false
    for _, p in ipairs(pockets or {}) do
        local asked = group and p.amounts and p.amounts[group]
        if p.kind == kind and (p.items[itemID] or asked or GroupLevel(p, group, facts, ctx, itemID, link)) then
            found = true
            if p.live[mode] or ns.PocketAlways(p) then live = true end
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

local function Live(kind)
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

function ns.PocketEntries(p)
    local out, have = {}, {}
    for _, key in ipairs(p.order or {}) do
        if not have[key] and OnList(p, key) then have[key] = true table.insert(out, key) end
    end
    local extra = {}
    for id in pairs(p.items or {}) do
        local key = "i:" .. id
        if not have[key] then table.insert(extra, key) end
    end
    local seen = {}
    for g in pairs(p.groups or {}) do seen[g] = true end
    for g in pairs(p.amounts or {}) do seen[g] = true end
    for g in pairs(seen) do
        local key = "g:" .. g
        if not have[key] then table.insert(extra, key) end
    end
    table.sort(extra)
    for _, key in ipairs(extra) do table.insert(out, key) end
    p.order = out
    return out
end

local function Positions(p)
    local c = posCache[p]
    if c and c.version == version then return c.map end
    local map = {}
    for i, key in ipairs(ns.PocketEntries(p)) do map[key] = i end
    posCache[p] = { version = version, map = map }
    return map
end

-- where the entry that names this item stands on the list: the item itself, else the first of its
-- category, subclass, parent category, class or gear rule that is on it
function ns.PocketPosition(p, itemID, group, facts, judged)
    local map = Positions(p)
    if p.items[itemID] then return map["i:" .. itemID] end
    local recipe = ns.RecipeGroupOf(facts)
    if recipe and map["g:" .. recipe.key] then return map["g:" .. recipe.key] end
    local best
    local function Try(key)
        local at = map[key]
        if at and (not best or at < best) then best = at end
    end
    if group then Try("g:" .. group) end
    if facts and facts.classID ~= nil then
        if facts.subClassID ~= nil then Try("g:subclass:" .. facts.classID .. ":" .. facts.subClassID) end
        Try("g:class:" .. facts.classID)
    end
    local parent = ns.CategoryParent and group and ns.CategoryParent(group)
    if parent then Try("g:" .. parent.key) end
    for key, at in pairs(map) do
        if key:find("^g:gear:") then Try(key) end
        local auto = key:match("^g:(auto:.+)$")
        if auto and judged and ns.AUTO_GROUP[auto] and ns.AUTO_GROUP[auto].matches(judged) then Try(key) end
    end
    return best
end

---------------------------------------------------------------------------
-- The default packages (owner, 0.1.408: the Packing tab is gone, these Carry lists take its place)
---------------------------------------------------------------------------

-- What a character starts with, and what "Re-add default packages" brings back. Only the agreed
-- amounts: the Camp list (Hearthstone, camping bag) and the profession lists wait for decisions
-- (docs/before-release.md). amounts(class): the slots of the best items of each category; the lists
-- are lit in `live`, and the larger demand of two counts, so the Dungeon list only asks for what is
-- more than the Supplies list does. A list made from one carries default = id.
ns.DEFAULT_PACKAGES = {
    -- (owner, 2026-12-19) what you reach for, top left of the bags, in this order of lists
    { id = "basics", category = "Basics", name = "Basics", live = { "quest", "raid", "craft" },
      about = "The Hearthstone, the sleeping bag and your gathering tools: always at the top.",
      groups = { "gathering" }, items = { 6948, 211527 },
      order = { "i:6948", "i:211527", "g:gathering" } },
    { id = "supplies", category = "Supplies", name = "Supplies", live = { "quest", "raid" },
      about = "Food, drink, bandages and potions, for Questing and Dungeons & Raids.",
      order = { "g:food", "g:drink", "g:bandage", "g:healing", "g:power" },
      amounts = function(class)
          local drink = ns.UsesMana(class) and 1 or nil   -- (a warrior or a rogue drinks nothing)
          return { food = 1, drink = drink, bandage = 2, healing = 2, power = 2 }
      end },
    { id = "dungeon", category = "Supplies", name = "Dungeon supplies", live = { "raid" },
      about = "More healing and power potions, for Dungeons & Raids.",
      order = { "g:healing", "g:power" },
      amounts = function() return { healing = 4, power = 4 } end },
    { id = "camping", category = "Basics", name = "Camping", live = { "quest", "raid", "craft" },
      about = "Campfires and what you set up around them: the camp chair and the rest. The sleeping bag is on Basics.",
      groups = { "camping" }, order = { "g:camping" } },
    { id = "quest", category = "Basics", name = "Quest items", live = { "quest", "raid", "craft" },
      about = "Your quest items.",
      groups = { "quest" }, order = { "g:quest" } },
    { id = "crafting", category = "Crafting", name = "Crafting materials", live = { "craft" },
      about = "The materials your professions use, in the Crafting loadout.",
      groups = { "auto:mymats" }, order = { "g:auto:mymats" } },
}

-- (owner, 2026-12-19) the Bank and Sell lists a character starts with: Bank empty; grey items, and the materials none of your professions use, are sold (the first on the Sell list goes
-- furthest to the back of the bags)
ns.DEFAULT_SINGLES = {
    stash = {},   -- (the Crafting materials list banks them in every loadout it is not lit in)
    trade = { "auto:junk", "auto:othermats" },
}

local function CharClass(key)
    local saved = ns.db.chars and ns.db.chars[key]
    if saved and saved.class then return saved.class end
    if key == ns.CharKey() then return (select(2, UnitClass("player"))) end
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

local function MakeDefault(s, key, def)
    local live = {}
    for _, mode in ipairs(def.live) do live[mode] = true end
    local groups, items, order = {}, {}, {}
    for _, g in ipairs(def.groups or {}) do groups[g] = true end
    for _, i in ipairs(def.items or {}) do items[i] = true end
    local amounts = def.amounts and def.amounts(CharClass(key)) or nil
    for _, k in ipairs(def.order or {}) do
        local g = k:match("^g:(.+)$")
        if not g or groups[g] or (amounts and amounts[g]) then table.insert(order, k) end
    end
    local p = { id = s.next, kind = "pouch", name = def.name, items = items, groups = groups, live = live,
        amounts = amounts, default = def.id, order = order }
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
    s.defaults = 3
    for _, def in ipairs(ns.DEFAULT_PACKAGES) do
        if not HasDefault(s, def) then MakeDefault(s, key, def) end
    end
    for kind, groups in pairs(ns.DEFAULT_SINGLES) do
        for _, p in ipairs(s.list) do
            if p.kind == kind and p.fixed then
                p.order = {}
                for _, g in ipairs(groups) do
                    p.groups[g] = true
                    table.insert(p.order, "g:" .. g)
                end
            end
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
            -- (one made before: an ordinary list now, to rename or delete)
            if p.kind == k.key and p.fixed and k.picks then p.fixed = nil end
            if p.kind == k.key and p.fixed then found = true break end
        end
        if not found then
            table.insert(s.list, { id = s.next, kind = k.key, name = k.single and k.label or OTHER, fixed = true,
                items = {}, groups = {}, live = Live(k.key) })
            s.next = s.next + 1
        end
    end
    Seed(s, key)
    for _, p in ipairs(s.list) do owners[p] = key end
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
end

-- a new pocket: a Pouch lives in no loadout until you tick one, the put-away kinds in all
function ns.NewPocket(kind, name, key)
    local s = Store(key)
    local live = Live(kind)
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

-- the default packages this character lacks, as ns.DEFAULT_PACKAGES' entries
function ns.MissingDefaultPackages(key)
    key = key or ns.CharKey()
    local s = Store(key)
    local out = {}
    for _, def in ipairs(ns.DEFAULT_PACKAGES) do
        if not HasDefault(s, def) then table.insert(out, def) end
    end
    return out
end

-- does the character have the default package (its own list, or one of the same name)
function ns.HasDefaultPackage(id, key)
    local s = Store(key)
    for _, def in ipairs(ns.DEFAULT_PACKAGES) do
        if def.id == id then return HasDefault(s, def) end
    end
    return false
end

-- Re-add default packages: makes only what is missing, never changes or removes a list that is there.
-- Returns the new list, or nil when it is there already (or is no default package)
function ns.AddDefaultPackage(id, key)
    key = key or ns.CharKey()
    local s = Store(key)
    for _, def in ipairs(ns.DEFAULT_PACKAGES) do
        if def.id == id and not HasDefault(s, def) then
            local p = MakeDefault(s, key, def)
            Changed()
            return p
        end
    end
    return nil
end

-- all the missing ones, or those of one category; returns how many were made
function ns.AddDefaultPackages(key, category)
    local made = 0
    for _, def in ipairs(ns.MissingDefaultPackages(key)) do
        if not category or def.category == category then
            if ns.AddDefaultPackage(def.id, key) then made = made + 1 end
        end
    end
    return made
end

-- (owner, 2026-12-19) every list of the character deleted, the defaults made again
function ns.ResetLists(key)
    key = key or ns.CharKey()
    ns.db.pockets = ns.db.pockets or {}
    ns.db.pockets[key] = nil
    Store(key)
    Changed()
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

-- Bag Buddy's group of an item (for "its category"), from its facts as if it were in your bags
function ns.GroupOf(itemID, link)
    local ok, group = pcall(function()
        local f = ns.Facts(itemID, link)
        local e = { itemID = itemID, link = link, f = f, count = 1, quality = f.quality or 1, bound = false, slots = 1 }
        return (ns.Judge(e, ns.Context()))
    end)
    return ok and group or nil
end

-- (owner, 0.1.361) the categories' tree: Bag Buddy's category, then the broader one it sits in (the
-- bags' order, ns.SORT_GROUPS; the per-class categories under "Items for other classes"). A broader
-- one holding a single category, or the catch-all, says nothing new and is left out
local parents
local function Parents()
    if parents then return parents end
    parents = {}
    local sorts = {}
    for _, sg in ipairs(ns.SORT_GROUPS) do sorts[sg.key] = sg end
    local children, order = {}, {}
    for _, g in ipairs(ns.GROUPS) do
        if not g.order then   -- (the Category Order window's own row is no item's category)
            local id = g.orderAs or g.sort
            if not children[id] then children[id] = {}; table.insert(order, id) end
            table.insert(children[id], g.key)
        end
    end
    for _, id in ipairs(order) do
        local own = ns.GROUP[id] and ns.GROUP[id].order and ns.GROUP[id]
        local sg = sorts[id]
        local label = own and own.label or (sg and (sg.short or sg.label))
        if label and #children[id] > 1 and id ~= "other" then
            parents[id] = { key = "parent:" .. id, label = label, children = children[id] }
        end
    end
    return parents
end

function ns.CategoryParent(group)
    local g = group and ns.GROUP[group]
    return g and Parents()[g.orderAs or g.sort] or nil
end

function ns.CategoryParentOf(key)
    local id = type(key) == "string" and key:match("^parent:(.+)$")
    return id and Parents()[id] or nil
end

-- the game's subtype as a gear type: its own name; the four armor materials say "armor", so cloth
-- armor is not read as the cloth you craft with
function ns.GearTypeLabel(classID, subID, name)
    if classID == 4 and subID >= 1 and subID <= 4 then return name .. " armor" end
    return name
end

-- subtypes that name nothing: "Miscellaneous" weapons and armor (rings, trinkets, held items)
local VAGUE = { ["2:14"] = true, ["4:0"] = true }

-- (pure; owner, 0.1.361: "names all over the place, not one system, some redundant") what a dropped
-- item offers, on axes that do not mix: the item (every variant); Bag Buddy's category and the
-- broader one it sits in; for gear only, the game's gear type (the subtype: Polearms, Plate armor)
-- and the factual gear filters; roles only as the player tagged the item. Nothing is guessed: what
-- is not known is left out. o: name, facts (classID, subClassID), group (Bag Buddy's; nil when not
-- known for the list's owner), subName (the game's subtype), tool (ns.IsTool), roles (role -> true)
function ns.PocketChoices(o)
    local out = { item = o.name, categories = {}, gearType = {}, gear = false, roles = {} }
    local g = o.group and ns.GROUP[o.group]
    local labels = {}
    local recipe = ns.RecipeGroupOf(o.facts)
    if recipe then table.insert(out.categories, { key = recipe.key, label = recipe.label, name = true }) end
    if g then
        table.insert(out.categories, { key = o.group, label = g.label })
        labels[g.label:lower()] = true
        local parent = ns.CategoryParent(o.group)
        if parent then
            local names = {}
            for _, k in ipairs(parent.children) do table.insert(names, ns.GROUP[k].label) end
            table.insert(out.categories, { key = parent.key, label = parent.label, broad = true, children = names })
            labels[parent.label:lower()] = true
        end
    end
    local f = o.facts
    local gear = f ~= nil and (f.classID == 2 or f.classID == 4) and not o.tool
        and o.group ~= "gathering" and o.group ~= "crafting"
    out.gear = gear
    if not gear then return out end
    local sub = f.subClassID
    if type(sub) == "number" and type(o.subName) == "string" and o.subName ~= "" and not VAGUE[f.classID .. ":" .. sub] then
        local label = ns.GearTypeLabel(f.classID, sub, o.subName)
        if not labels[label:lower()] then
            table.insert(out.gearType, { key = "subclass:" .. f.classID .. ":" .. sub, label = label })
        end
    end
    for _, r in ipairs(ns.GEAR_ROLES or {}) do
        if o.roles and o.roles[r.key] then table.insert(out.roles, { key = "gear:role:" .. r.key, label = r.label }) end
    end
    return out
end

function ns.PocketAddGroup(p, group)
    if not (p and group) then return end
    ns.PocketEntries(p)
    p.groups[group] = true
    if p.amounts then p.amounts[group] = nil end
    Append(p, "g:" .. group)
    Changed()
end

-- a Carry list's category as slots (a number) or all of it ("all"); only for a category that has an
-- amount and is on the list already. Returns whether it changed
function ns.PocketSetAmount(p, group, slots)
    local g = group and ns.GROUP[group]
    if not (p and p.kind == "pouch" and g and g.amount) then return false end
    if not (p.groups[group] or (p.amounts and p.amounts[group])) then return false end
    if slots == "all" then
        p.groups[group] = true
        if p.amounts then p.amounts[group] = nil end
    elseif type(slots) == "number" and slots >= 1 and slots == math.floor(slots) then
        p.groups[group] = nil
        p.amounts = p.amounts or {}
        p.amounts[group] = slots
    else
        return false
    end
    Changed()
    return true
end

-- add an item, or (asGroup) its category; returns what was added: "item" / group key / nil
function ns.PocketAdd(p, itemID, asGroup)
    if not itemID then return nil end
    if asGroup then
        local group = ns.GroupOf(itemID)
        if not group then return nil end
        ns.PocketEntries(p)
        p.groups[group] = true
        if p.amounts then p.amounts[group] = nil end
        Append(p, "g:" .. group)
        Changed()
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
    -- a category asked as slots keeps its number on another Carry list
    local slots = c.group and from.amounts and from.amounts[c.group]
    if slots then
        if from == to or to.kind ~= "pouch" then return nil end
        ns.PocketEntries(from)
        ns.PocketEntries(to)
        to.amounts = to.amounts or {}
        to.amounts[c.group], to.groups[c.group] = slots, nil
        Append(to, "g:" .. c.group)
        from.amounts[c.group] = nil
        Changed()
        return true
    end
    if c.group and not from.groups[c.group] then return nil end
    if c.itemID and not from.items[c.itemID] then return nil end
    if not (c.group or c.itemID) then return nil end
    ns.PocketEntries(from)
    ns.PocketEntries(to)
    if c.group then
        if not asGroup or from == to then return nil end
        to.groups[c.group] = true
        if to.amounts then to.amounts[c.group] = nil end
        Append(to, "g:" .. c.group)
        from.groups[c.group] = nil
    elseif asGroup then
        local group = chosenGroup or (owner == ns.CharKey() and ns.GroupOf(c.itemID, c.link))
        if not group then return nil end
        to.groups[group] = true
        if to.amounts then to.amounts[group] = nil end
        Append(to, "g:" .. group)
        from.items[c.itemID] = nil
    else
        if from == to then return nil end
        to.items[c.itemID] = true
        Append(to, "i:" .. c.itemID)
        from.items[c.itemID] = nil
    end
    Changed()
    return true
end

-- (the order) an entry one place up (-1) or down (+1) on its list; a list one place up or down among the
-- lists of its kind. Both return whether anything moved
function ns.MovePocketEntry(p, key, delta)
    local order = ns.PocketEntries(p)
    for i, k in ipairs(order) do
        if k == key then
            local to = i + delta
            if to < 1 or to > #order then return false end
            order[i], order[to] = order[to], order[i]
            Changed()
            return true
        end
    end
    return false
end

-- (drag and drop within a list) the entry takes the place of the one it is dropped on
function ns.PocketReorder(p, key, targetKey)
    local order = ns.PocketEntries(p)
    local from, to
    for i, k in ipairs(order) do
        if k == key then from = i end
        if k == targetKey then to = i end
    end
    if not (from and to) or from == to then return false end
    table.remove(order, from)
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
    Changed()
end

function ns.PocketRemoveGroup(p, group)
    p.groups[group] = nil
    if p.amounts then p.amounts[group] = nil end
    Changed()
end

-- "What you wear now": a Pouch of your equipped gear (not the shirt or the tabard)
-- the gear you are wearing into a pocket (owner, 0.1.258: from the pocket's menu, no button of its own)
function ns.PocketAddWorn(p)
    for slot = 1, 18 do
        if slot ~= 4 then   -- (not the shirt)
            local id = GetInventoryItemID("player", slot)
            if id then
                ns.PocketEntries(p)
                p.items[id] = true
                Append(p, "i:" .. id)
            end
        end
    end
    Changed()
    return p
end

function ns.PocketFromWorn(name)
    return ns.PocketAddWorn(ns.NewPocket("pouch", name or "What you wear now"))
end

-- (owner, 0.1.356) is the item on any list of yours, by itself or by its category: then it is yours
-- to decide, never thrown away (the X), whatever the list does with it
local function OnList(itemID, cache, link, protecting)
    if not ns.db then return nil end
    local anyGroups, gearRules = false, false
    local pockets = cache and cache.pockets or ns.Pockets()
    if cache then cache.pockets = pockets end
    for _, p in ipairs(pockets) do
        local relevant = not protecting or p.kind ~= "trade"
        if relevant and p.items[itemID] then return true end
        if relevant and next(p.groups) then anyGroups = true end
        if relevant and not gearRules then
            for _, rule in ipairs(ns.GEAR_POCKET_RULES or {}) do
                if p.groups[rule.key] then gearRules = true break end
            end
        end
    end
    if not anyGroups then return false end
    local group = ns.GroupOf(itemID, link)
    local facts = ns.Facts(itemID, link)
    if not group or not facts or type(facts.name) ~= "string" or facts.name == ""
        or type(facts.classID) ~= "number" or facts.classID == 99
        or type(facts.subClassID) ~= "number" then return true end
    local ctx
    if gearRules and (facts.classID == 2 or facts.classID == 4) then
        ctx = cache and cache.context or ns.Context()
        if cache then cache.context = ctx end
    end
    for _, p in ipairs(pockets) do
        local relevant = not protecting or p.kind ~= "trade"
        if relevant and GroupLevel(p, group, facts, ctx, itemID, link) then return true end
        if relevant and ctx then
            for _, rule in ipairs(ns.GEAR_POCKET_RULES or {}) do
                if p.groups[rule.key] and ns.GearPocketRuleMatches(rule.key, itemID, facts, ctx, link) == nil then
                    return true
                end
            end
        end
    end
    return false
end

function ns.OnAList(itemID, cache, link)
    return OnList(itemID, cache, link, false)
end

function ns.OnProtectingList(itemID, link)
    return OnList(itemID, nil, link, true)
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
