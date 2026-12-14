--[[
Bag Buddy - "Review unneeded items": the first step of making room.
Lists items that are very likely useless now, with the reason, and deletes the ones you tick after
a confirmation. Nothing is ever deleted on its own.

What counts as unneeded (quest-related items so far: the quest item you still carry from a quest you
abandoned, or from one you finished):
  high   an item whose quests are all done, or a quest item of a quest that is not in your log
         (needs the Questie database to be sure no log quest needs it as a tool)
  medium a quest item no quest is known for (Questie lacks it) that none in your log needs; or the
         same as high without the Questie database; or done quests mixed with quests not done
  low    not a quest item itself, but Questie ties it to a quest that is not in your log
Never listed: items a quest in your log names or needs (objective text, Questie's quest data), items
that begin a quest you can still do, locked slots. Only "high" is ticked at first.
]]

local ADDON, ns = ...

---------------------------------------------------------------------------
-- Where the facts come from (replaceable in tests)
---------------------------------------------------------------------------

local function QuestieDB()
    local loader = _G.QuestieLoader
    if not (loader and loader.ImportModule) then return nil end
    local ok, db = pcall(loader.ImportModule, loader, "QuestieDB")
    if ok and db and db.QueryItemSingle then return db end
    return nil
end

local function Query(itemID, key)
    local db = QuestieDB()
    if not db then return nil end
    local ok, value = pcall(db.QueryItemSingle, itemID, key)
    return ok and value or nil
end

-- Items a quest needs: its source item, the items it requires (tools) and its item objectives
local function QuestieItemSet(questID, db)
    db = db or QuestieDB()
    if not (db and db.QueryQuestSingle) then return nil end
    local function Q(key)
        local ok, v = pcall(db.QueryQuestSingle, questID, key)
        return ok and v or nil
    end
    local set = {}
    local src = Q("sourceItemId")
    if type(src) == "number" and src > 0 then set[src] = true end
    local req = Q("requiredSourceItems")
    if type(req) == "table" then
        for _, id in pairs(req) do
            if type(id) == "number" and id > 0 then set[id] = true end
        end
    end
    local obj = Q("objectives")
    if type(obj) == "table" and type(obj[3]) == "table" then
        for _, o in pairs(obj[3]) do
            if type(o) == "table" and type(o[1]) == "number" then set[o[1]] = true end
        end
    end
    return set
end

-- Questie's item data often lacks the link "this item belongs to quest N" that its quest data has
-- (a quest's objective / tool items). So for the items we judge, every quest is read once (in small
-- slices over a few seconds) and the items each needs are noted: reverse[itemID] = { questID, ... }.
local reverse, scanned = {}, {}
local pending, queue, qpos = nil, nil, 0

local function Indexing() return queue ~= nil end
ns.IsIndexing = Indexing

-- one slice of the scan; returns true while there is more to do
function ns.StepIndex(budgetMs)
    if not queue then return false end
    local db = QuestieDB()
    local clock = debugprofilestop or function() return GetTime() * 1000 end
    local started = clock()
    while clock() - started < budgetMs do
        qpos = qpos + 1
        local q = queue[qpos]
        if q == nil then
            pending, queue = nil, nil
            return false
        end
        local set = db and QuestieItemSet(q, db)
        if set then
            for id in pairs(pending) do
                if set[id] then table.insert(reverse[id], q) end
            end
        end
    end
    return true
end

local indexer = CreateFrame("Frame")

function ns.IndexItems(ids)
    local db = QuestieDB()
    if not (db and db.QuestPointers and db.QueryQuestSingle) then return end
    local add = false
    pending = pending or {}
    for _, id in ipairs(ids) do
        if not scanned[id] then
            scanned[id] = true
            reverse[id] = {}
            pending[id] = true
            add = true
        end
    end
    if not add then return end
    -- (re)start over every quest: the newly added items need all of them
    queue, qpos = {}, 0
    for q in pairs(db.QuestPointers) do table.insert(queue, q) end
    indexer:SetScript("OnUpdate", function(self)
        if not ns.StepIndex(6) then
            self:SetScript("OnUpdate", nil)
            ns.RefreshCleanup()
            -- now sure about more quest items: their marks in the bags
            ns.MarkDirty()
            ns.Fire("placesChanged")
        end
    end)
end

-- name of an area id: the client's, else Questie's own (dungeons ...)
local function AreaName(areaID)
    if type(areaID) ~= "number" or areaID <= 0 then return nil end
    local name = C_Map and C_Map.GetAreaInfo and C_Map.GetAreaInfo(areaID)
    if name then return name end
    local loader = _G.QuestieLoader
    local zoneDB = loader and select(2, pcall(loader.ImportModule, loader, "ZoneDB"))
    if type(zoneDB) == "table" and zoneDB.GetZoneName then
        local ok, n = pcall(zoneDB.GetZoneName, areaID)
        local _, unknown = pcall(zoneDB.GetZoneName, 0)
        if ok and type(n) == "string" and n ~= unknown then return n end
    end
    return nil
end

-- "Warden Belamoore (Alterac Mountains)" for an NPC / object id
local function EntityLabel(db, query, id)
    if not query then return nil end
    local okName, name = pcall(query, id, "name")
    if not okName or type(name) ~= "string" then return nil end
    local okZone, zone = pcall(query, id, "zoneID")
    local area = okZone and AreaName(zone)
    return area and (name .. " (" .. area .. ")") or name
end

-- where the item comes from, from Questie's item data: "Dropped by ...", "Found in ...", "Sold by ..."
-- Only when it has one or two sources: a potion that half the world drops gets no line at all.
local MAX_SOURCES = 2

function ns.ItemSource(itemID)
    local db = QuestieDB()
    if not db then return nil end
    local function List(key, query, verb)
        local ids = Query(itemID, key)
        if type(ids) ~= "table" then return nil end
        local labels, total = {}, 0
        for _, id in pairs(ids) do
            total = total + 1
            if total > MAX_SOURCES then return nil, true end   -- too many to be worth saying
            local label = EntityLabel(db, query, id)
            if label then table.insert(labels, label) end
        end
        if #labels == 0 then return nil end
        return verb .. " " .. table.concat(labels, ", ")
    end
    for _, l in ipairs({ { "npcDrops", db.QueryNPCSingle, "Dropped by" },
                         { "objectDrops", db.QueryObjectSingle, "Found in" },
                         { "vendors", db.QueryNPCSingle, "Sold by" } }) do
        local text, many = List(l[1], l[2], l[3])
        if text or many then return text end   -- a common item gets no "Sold by" instead
    end
end

ns.env = {
    hasDatabase = function() return QuestieDB() ~= nil end,
    -- Questie answers 0 for "starts no quest"
    startQuest = function(itemID)
        local q = Query(itemID, "startQuest")
        return type(q) == "number" and q > 0 and q or nil
    end,
    relatedQuests = function(itemID)
        local list, seen = {}, {}
        local function add(q)
            if type(q) == "number" and q > 0 and not seen[q] then
                seen[q] = true
                table.insert(list, q)
            end
        end
        for _, q in ipairs(Query(itemID, "relatedQuests") or {}) do add(q) end
        for _, q in ipairs(reverse[itemID] or {}) do add(q) end
        return list
    end,
    logMention = function(name, itemID) return ns.QuestLogMention(name, itemID) end,
    isCompleted = function(q) return C_QuestLog.IsQuestFlaggedCompleted(q) and true or false end,
    isOnQuest = function(q) return C_QuestLog.IsOnQuest and C_QuestLog.IsOnQuest(q) and true or false end,
    -- the quest's zone, or for class / profession quests the class or profession (Questie's data)
    questZone = function(q)
        local db = QuestieDB()
        if not (db and db.QueryQuestSingle) then return nil end
        local ok, zone = pcall(db.QueryQuestSingle, q, "zoneOrSort")
        if not ok or type(zone) ~= "number" or zone == 0 then return nil end
        local loader = _G.QuestieLoader
        if zone < 0 then
            -- a sort: a class, a profession, an event ...
            local l10n = loader and select(2, pcall(loader.ImportModule, loader, "l10n"))
            local name = type(l10n) == "table" and l10n.questCategoryLookup and l10n.questCategoryLookup[zone]
            if type(name) ~= "string" then return nil end
            local translated = select(2, pcall(l10n, name))
            return type(translated) == "string" and translated or name
        end
        return AreaName(zone)
    end,
    -- the level a quest can be taken at, and the highest level that still can (Questie's data)
    questLevels = function(q)
        local db = QuestieDB()
        if not (db and db.QueryQuestSingle) then return nil end
        local function N(key)
            local ok, v = pcall(db.QueryQuestSingle, q, key)
            return ok and type(v) == "number" and v > 0 and v or nil
        end
        return N("requiredLevel") or N("questLevel"), N("requiredMaxLevel")
    end,
    questName = function(q)
        local name = C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(q)
        if name then return name end
        local db = QuestieDB()
        if db and db.QueryQuestSingle then
            local ok, n = pcall(db.QueryQuestSingle, q, "name")
            if ok and type(n) == "string" then return n end
        end
        return nil
    end,
}

---------------------------------------------------------------------------
-- What the item's own tooltip says ("Quest Item", "Begins a Quest", "Use:"): the game's quest
-- flags on bag items are not reliable here, the tooltip is what you see too.
function ns.TooltipFacts(bag, slot)
    local facts = { lines = {} }
    if not (C_TooltipInfo and C_TooltipInfo.GetBagItem) then return facts end
    local ok, data = pcall(C_TooltipInfo.GetBagItem, bag, slot)
    if not ok or not data then return facts end
    if TooltipUtil and TooltipUtil.SurfaceArgs then pcall(TooltipUtil.SurfaceArgs, data) end
    for _, line in ipairs(data.lines or {}) do
        if TooltipUtil and TooltipUtil.SurfaceArgs then pcall(TooltipUtil.SurfaceArgs, line) end
        local text = line.leftText
        if type(text) == "string" and text ~= "" then
            table.insert(facts.lines, text)
            if ITEM_BIND_QUEST and text == ITEM_BIND_QUEST then facts.quest = true end
            if ITEM_STARTS_QUEST and text == ITEM_STARTS_QUEST then facts.startsQuest = true end
            if ITEM_SPELL_TRIGGER_ONUSE and text:find(ITEM_SPELL_TRIGGER_ONUSE, 1, true) == 1 then facts.use = true end
        end
    end
    return facts
end

-- The quest log: which quest in it names the item in an objective ("1/9 Bloodscalp Tusk").
-- The game's own "quest item" mark on bag items is not reliable here, the log is.
---------------------------------------------------------------------------

local logSnapshot, logTime = nil, -10

local function LogSnapshot()
    if logSnapshot and GetTime() - logTime < 1 then return logSnapshot end
    local list = {}
    if C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo and C_QuestLog.GetQuestObjectives then
        for i = 1, C_QuestLog.GetNumQuestLogEntries() do
            local info = C_QuestLog.GetInfo(i)
            if info and not info.isHeader and info.questID then
                local texts = {}
                for _, o in ipairs(C_QuestLog.GetQuestObjectives(info.questID) or {}) do
                    if o.text then table.insert(texts, o.text:lower()) end
                end
                table.insert(list, {
                    title = info.title or ("quest " .. info.questID), texts = texts,
                    items = QuestieItemSet(info.questID),
                })
            end
        end
    end
    logSnapshot, logTime = list, GetTime()
    return list
end

-- title of a quest in your log that names this item in an objective or needs it (Questie), or nil
function ns.QuestLogMention(itemName, itemID)
    local needle = itemName and itemName ~= "" and itemName:lower() or nil
    for _, quest in ipairs(LogSnapshot()) do
        if itemID and quest.items and quest.items[itemID] then return quest.title end
        if needle then
            for _, text in ipairs(quest.texts) do
                if text:find(needle, 1, true) then return quest.title end
            end
        end
    end
    return nil
end

---------------------------------------------------------------------------
-- The verdict on one item (pure: it = { itemID, isQuest, questID, isActive })
---------------------------------------------------------------------------

local function QuestLabel(env, q)
    local label = env.questName(q) or ("quest " .. q)
    local zone = env.questZone and env.questZone(q)
    if zone then label = label .. " (" .. zone .. ")" end
    return label
end

-- "high" only when the Questie database could rule out a quest in your log needing it as a tool
local function Sure(env)
    return env.hasDatabase and env.hasDatabase() and "high" or "medium"
end

-- Returns { confidence = "high" | "medium" | "low", reason = text }, or nil plus the reason it is kept.
-- does a quest in your log use this item right now? (the game's mark, the log's text, Questie)
function ns.QuestInUse(bag, slot, itemID, name)
    local ok, used = pcall(function()
        local q = C_Container.GetContainerItemQuestInfo and C_Container.GetContainerItemQuestInfo(bag, slot) or {}
        if q.isActive then return true end
        local env = ns.env
        if env.logMention(name, itemID) then return true end
        local quests = { q.questID, env.startQuest(itemID) }
        for _, id in ipairs(env.relatedQuests(itemID) or {}) do table.insert(quests, id) end
        for _, id in pairs(quests) do
            if type(id) == "number" and id > 0 and env.isOnQuest(id) then return true end
        end
        return false
    end)
    return ok and used or false
end

function ns.JudgeItem(it, env)
    env = env or ns.env
    if it.isActive then return nil, "a quest in your log uses it (the game marks it active)" end
    if it.startsQuest then return nil, "its tooltip says it begins a quest" end
    local mention = env.logMention and env.logMention(it.name, it.itemID)
    if mention then return nil, "your quest \"" .. mention .. "\" needs it" end

    local quests, seen = {}, {}
    local function Add(q)
        if type(q) == "number" and q > 0 and not seen[q] then
            seen[q] = true
            table.insert(quests, q)
        end
    end
    local starts = env.startQuest(it.itemID)
    if type(starts) ~= "number" or starts <= 0 then starts = nil end   -- 0 = starts no quest
    Add(starts)
    for _, q in ipairs(env.relatedQuests(it.itemID) or {}) do Add(q) end
    if it.questID then Add(it.questID) end

    local done, pending = {}, {}
    for _, q in ipairs(quests) do
        if env.isOnQuest(q) then return nil, "it belongs to " .. QuestLabel(env, q) .. ", which is in your log" end
        if env.isCompleted(q) then table.insert(done, q) else table.insert(pending, q) end
    end

    -- the item starts a quest you have not done: keep it
    if starts and not env.isCompleted(starts) then
        return nil, "it starts " .. QuestLabel(env, starts) .. ", which you have not done"
    end
    if it.questID and not env.isCompleted(it.questID) then
        return nil, "the game ties it to " .. QuestLabel(env, it.questID) .. ", which you have not done"
    end

    if #done > 0 and #pending == 0 then
        return { confidence = "high", quest = done[1], state = "done", reason = "Done: " .. QuestLabel(env, done[1]) }
    elseif #done > 0 then
        return { confidence = "medium", quest = done[1], state = "done", reason = "Done: " .. QuestLabel(env, done[1]) .. " (other quests with it are not)" }
    elseif #pending > 0 and it.isQuest then
        -- a quest item of a quest that is not in your log (abandoned): useless until you take it again
        return { confidence = Sure(env), quest = pending[1], state = "notinlog", reason = "Leftover: " .. QuestLabel(env, pending[1]) .. " is not in your log" }
    elseif #pending > 0 then
        return { confidence = "low", quest = pending[1], state = "notinlog", reason = "Not in your log: " .. QuestLabel(env, pending[1]) }
    elseif it.isQuest then
        -- no quest is known for it (Questie lacks it): it is a quest item and nothing in your log
        -- needs it, but we can't say which quest it came from
        return { confidence = "medium", reason = "Quest item, no quest known for it; none in your log needs it" }
    end
    return nil, "it is not a quest item and no quest is known for it"
end

local RANK = { high = 1, medium = 2, low = 3 }

-- Scans the carried bags; returns the list, best verdicts first.
function ns.FindUnneeded()
    -- 1) the candidates: quest items, and items that start a quest
    local cands, ids = {}, {}
    -- an item you made an exception for (Keep, or the Exceptions tab) is yours to decide
    local own = ns.db and ns.db.exceptions or {}
    for bag = 0, (NUM_BAG_SLOTS or 4) do
        for slot = 1, (C_Container.GetContainerNumSlots(bag) or 0) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            local note = info and info.itemID and ns.NOTES and ns.NOTES[info.itemID]
            if info and info.itemID and not ns.IsLocked(bag, slot) and own[info.itemID] == nil
                and not (note and note.verdict == "keep") then
                local q = C_Container.GetContainerItemQuestInfo and C_Container.GetContainerItemQuestInfo(bag, slot) or {}
                local classID = C_Item.GetItemInfoInstant and select(6, C_Item.GetItemInfoInstant(info.itemID))
                local facts = { lines = {} }
                if classID == 12 or classID == 15 or q.isQuestItem then
                    facts = ns.TooltipFacts(bag, slot)
                end
                local isQuest = classID == 12 or q.isQuestItem or facts.quest or false
                if isQuest or ns.env.startQuest(info.itemID) or (note and note.verdict == "junk") then
                    table.insert(cands, { bag = bag, slot = slot, info = info, q = q, facts = facts, isQuest = isQuest, note = note })
                    table.insert(ids, info.itemID)
                end
            end
        end
    end
    -- 2) which quests need them (Questie's quest data, read in the background)
    ns.IndexItems(ids)

    local list = {}
    for _, c in ipairs(cands) do
        local info = c.info
        local verdict = ns.JudgeItem({
            startsQuest = c.facts.startsQuest,
            name = info.itemName or (info.hyperlink and info.hyperlink:match("%[(.-)%]")),
            itemID = info.itemID, isQuest = c.isQuest,
            questID = c.q.questID, isActive = c.q.isActive,
        })
        if c.note and c.note.verdict == "junk" then
            verdict = { confidence = "high", reason = c.note.note }
        end
        if verdict then
            local price = select(11, C_Item.GetItemInfo(info.itemID)) or 0
            local quest
            if verdict.quest then
                local q = verdict.quest
                local minLevel, maxLevel = nil, nil
                if ns.env.questLevels then minLevel, maxLevel = ns.env.questLevels(q) end
                quest = {
                    id = q, name = ns.env.questName(q),
                    zone = ns.env.questZone and ns.env.questZone(q),
                    minLevel = minLevel, maxLevel = maxLevel,
                }
            end
            table.insert(list, {
                quest = quest, state = verdict.state,
                sell = price * (info.stackCount or 1),
                source = ns.ItemSource(info.itemID),
                note = c.note and c.note.note,
                bag = c.bag, slot = c.slot, itemID = info.itemID, link = info.hyperlink,
                icon = info.iconFileID, count = info.stackCount or 1, quality = info.quality or 1,
                confidence = verdict.confidence, reason = verdict.reason,
            })
        end
    end
    table.sort(list, function(a, b)
        if a.confidence ~= b.confidence then return RANK[a.confidence] < RANK[b.confidence] end
        if a.bag ~= b.bag then return a.bag < b.bag end
        return a.slot < b.slot
    end)
    return list
end

-- /bab why <item link or id>: what the addon knows about an item and why it is (not) listed
function ns.ExplainItem(arg)
    local itemID = tonumber((arg or ""):match("item:(%d+)")) or tonumber((arg or ""):match("^%s*(%d+)%s*$"))
    if not itemID then
        ns.Print("usage: /bab why <item link>  (shift-click the item to put its link here)")
        return
    end
    local name = C_Item.GetItemInfo and C_Item.GetItemInfo(itemID) or ("item " .. itemID)
    ns.Print(name .. " (" .. itemID .. ")")

    local classID = C_Item.GetItemInfoInstant and select(6, C_Item.GetItemInfoInstant(itemID))
    local found
    for bag = 0, (NUM_BAG_SLOTS or 4) do
        for slot = 1, (C_Container.GetContainerNumSlots(bag) or 0) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if not found and info and info.itemID == itemID then found = { bag = bag, slot = slot } end
        end
    end
    local q = {}
    if found and C_Container.GetContainerItemQuestInfo then
        q = C_Container.GetContainerItemQuestInfo(found.bag, found.slot) or {}
    end
    local function YN(v) return v and "yes" or "no" end
    ns.Print(string.format("  in your bags: %s | class %s | quest item: %s | game quest id: %s | active: %s",
        YN(found), tostring(classID), YN(q.isQuestItem), tostring(q.questID), YN(q.isActive)))

    if not ns.env.hasDatabase() then
        ns.Print("  Questie database: not found (install Questie for quest data)")
    else
        local starts = ns.env.startQuest(itemID)
        ns.Print("  Questie: starts quest " .. tostring(starts))
        for _, quest in ipairs(ns.env.relatedQuests(itemID) or {}) do
            local state = ns.env.isOnQuest(quest) and "in your log" or (ns.env.isCompleted(quest) and "done" or "not done")
            ns.Print(string.format("  Questie: related quest %d %s: %s", quest, ns.env.questName(quest) or "", state))
        end
    end
    local facts = found and ns.TooltipFacts(found.bag, found.slot) or { lines = {} }
    ns.Print(string.format("  tooltip: quest item: %s | begins a quest: %s | has a Use effect: %s",
        YN(facts.quest), YN(facts.startsQuest), YN(facts.use)))
    for i = 2, math.min(#facts.lines, 7) do
        ns.Print("    " .. facts.lines[i])
    end
    local price = select(11, C_Item.GetItemInfo(itemID))
    ns.Print("  source: " .. (ns.ItemSource(itemID) or "unknown (not in the Questie database)"))
    ns.Print("  vendor price: " .. ((price and price > 0) and ns.Money(price) or "none (it can't be sold)"))
    local verdict, kept = ns.JudgeItem({
        startsQuest = facts.startsQuest,
        name = type(name) == "string" and name or nil,
        itemID = itemID, isQuest = classID == 12 or q.isQuestItem or facts.quest or false,
        questID = q.questID, isActive = q.isActive,
    })
    if verdict then
        ns.Print("  verdict: listed (" .. verdict.confidence .. "): " .. verdict.reason)
    else
        ns.Print("  verdict: kept, " .. tostring(kept))
    end
end

---------------------------------------------------------------------------
-- Deleting (one item at a time, only what is still there)
---------------------------------------------------------------------------

local deleter = CreateFrame("Frame")
local queue, deleted, mode, earned = nil, 0, "delete", 0

function ns.MerchantOpen() return MerchantFrame ~= nil and MerchantFrame:IsShown() end

local function Finish()
    deleter:SetScript("OnUpdate", nil)
    if mode == "sell" then
        ns.Print(string.format("sold %d item%s for %s.", deleted, deleted == 1 and "" or "s", ns.Money(earned)))
    else
        ns.Print(string.format("deleted %d item%s.", deleted, deleted == 1 and "" or "s"))
    end
    queue = nil
    ns.Fire("itemsChanged")
end

local function DeleteStep()
    if not queue then return end
    local e = table.remove(queue, 1)
    if not e then return Finish() end
    if mode == "sell" then
        if not ns.MerchantOpen() then
            ns.Print("the vendor window was closed.")
            queue = {}
            return Finish()
        end
        -- only what is still in that slot (the whole stack goes to the vendor; it can be bought back)
        local info = C_Container.GetContainerItemInfo(e.bag, e.slot)
        if info and info.itemID == e.itemID and not info.isLocked then
            C_Container.UseContainerItem(e.bag, e.slot)
            deleted = deleted + 1
            earned = earned + (e.value or e.sell or 0)
        end
        return
    end
    -- the bags may have changed since the list was made: delete only what is still in that slot
    local info = C_Container.GetContainerItemInfo(e.bag, e.slot)
    if info and info.itemID == e.itemID and not info.isLocked and not CursorHasItem() then
        C_Container.PickupContainerItem(e.bag, e.slot)
        if CursorHasItem() then
            DeleteCursorItem()
            deleted = deleted + 1
        end
    end
end

function ns.IsDeleting() return queue ~= nil end

-- what = "delete" (default) or "sell" (needs the vendor window open; items without a value stay)
function ns.DeleteEntries(entries, what)
    if queue or #entries == 0 then return end
    if InCombatLockdown() then
        ns.Print("you can't do this in combat.")
        return
    end
    mode = what == "sell" and "sell" or "delete"
    if mode == "sell" and not ns.MerchantOpen() then
        ns.Print("open a vendor window first.")
        return
    end
    queue, deleted, earned = {}, 0, 0
    for _, e in ipairs(entries) do
        if mode == "delete" or (e.value or e.sell or 0) > 0 then table.insert(queue, e) end
    end
    local acc = 0
    deleter:SetScript("OnUpdate", function(self, elapsed)
        acc = acc + elapsed
        if acc < (mode == "sell" and 0.12 or 0.25) then return end
        acc = 0
        DeleteStep()
    end)
end

---------------------------------------------------------------------------
-- The review window: the game's own portrait frame with the Bag Buddy logo in the portrait ring,
-- one tall row per item (icon, name, quest with its levels, zone, and whether the quest is done)
---------------------------------------------------------------------------

local ROW_H, ROW_W = 50, 516
local TEXT_W = 296                  -- name / detail line (the right column holds price, status, Keep)
local INTRO = "Quest items you most likely don't need any more. Deleting is for good: an item with a vendor value can be sold instead."
local window, rows, entries = nil, {}, {}
local checked = {}   -- "bag:slot:itemID" -> true

local function Key(e) return e.bag .. ":" .. e.slot .. ":" .. e.itemID end

local function CheckedEntries()
    local out = {}
    for _, e in ipairs(entries) do
        if checked[Key(e)] then table.insert(out, e) end
    end
    return out
end

local function UpdateButton()
    if not window then return end
    local n = #CheckedEntries()
    window.delete:SetText("Delete selected (" .. n .. ")")
    window.delete:SetEnabled(n > 0 and not queue and not ns.IsIndexing())
    window.intro:SetText(INTRO .. (ns.IsIndexing() and "\n|cffffd100Checking the quest database, one moment...|r" or ""))
end

-- The Wowhead page to copy: always the item's (its comments say whether you can throw it away;
-- a quest page's comments are about how to do the quest)
local function Link(e)
    return ns.WowheadURL(e.itemID)
end

local function LevelText(q)
    if q.minLevel and q.maxLevel and q.maxLevel >= q.minLevel then
        return "Lvl " .. q.minLevel .. " - " .. q.maxLevel
    elseif q.minLevel then
        return "Lvl " .. q.minLevel .. "+"
    end
    return nil
end

local STATUS = {
    done     = "|TInterface\\RaidFrame\\ReadyCheck-Ready:12|t |cff40c040Completed|r",
    notinlog = "|TInterface\\RaidFrame\\ReadyCheck-Waiting:12|t |cffc8c8c8Not in log|r",
}

-- the link box at the bottom: filled when you hover a row, focused so Ctrl+C (Cmd+C) copies it
local function ShowLink(e)
    local box = window and window.link
    if not (box and e) then return end
    box.url = Link(e)
    box:SetText(box.url)
    box:SetCursorPosition(0)
    box:SetFocus()
    box:HighlightText()
end

-- the box keeps the keyboard only while the mouse is over a row or the box (it would block walking)
local function ReleaseLink()
    local box = window and window.link
    if not box then return end
    if box:IsMouseOver() then return end
    for _, row in ipairs(rows) do
        if row:IsShown() and row:IsMouseOver() then return end
    end
    box:ClearFocus()
end

local function Row(i)
    if rows[i] then return rows[i] end
    local row = CreateFrame("Frame", nil, window.content)
    row:SetHeight(ROW_H)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    row:SetPoint("TOPRIGHT", 0, -(i - 1) * ROW_H)
    row:EnableMouse(true)

    -- every second row a little lighter, and a line between rows
    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    row.bg:SetColorTexture(1, 1, 1, i % 2 == 0 and 0.05 or 0)
    row.hover = row:CreateTexture(nil, "BACKGROUND", nil, 1)
    row.hover:SetAllPoints()
    row.hover:SetColorTexture(1, 0.82, 0, 0.10)
    row.hover:Hide()
    local line = row:CreateTexture(nil, "BORDER")
    line:SetColorTexture(0.5, 0.45, 0.3, 0.35)
    line:SetPoint("BOTTOMLEFT")
    line:SetPoint("BOTTOMRIGHT")
    line:SetHeight(1)

    local check = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
    check:SetSize(24, 24)
    check:SetPoint("LEFT", 4, 0)
    check:SetScript("OnClick", function(self)
        local e = row.entry
        if e then checked[Key(e)] = self:GetChecked() and true or nil end
        UpdateButton()
    end)
    row.check = check
    -- a click anywhere on the row ticks it (the Keep button takes its own clicks)
    row:SetScript("OnMouseUp", function(self, mouse)
        if mouse == "LeftButton" and self:IsMouseOver() then check:Click() end
    end)

    local icon = CreateFrame("Button", nil, row)
    icon:SetSize(36, 36)
    icon:SetPoint("LEFT", check, "RIGHT", 4, 0)
    icon.tex = icon:CreateTexture(nil, "ARTWORK")
    icon.tex:SetAllPoints()
    icon.tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    icon.count = icon:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    icon.count:SetPoint("BOTTOMRIGHT", -1, 1)
    icon:SetScript("OnEnter", function(self)
        local e = row.entry
        if not e then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetBagItem(e.bag, e.slot)
        -- the row is one line: all of it here
        if row.more then GameTooltip:AddLine(row.more, 1, 0.82, 0, true) end
        GameTooltip:Show()
    end)
    icon:SetScript("OnLeave", function() GameTooltip:Hide() end)
    icon:SetScript("OnClick", function() check:Click() end)
    row.icon = icon

    row.price = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.price:SetPoint("TOPRIGHT", row, "TOPRIGHT", -66, -11)
    row.price:SetJustifyH("RIGHT")
    row.status = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.status:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -66, 11)
    row.status:SetJustifyH("RIGHT")

    -- "Keep": this item stays out of the list from now on
    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.name:SetPoint("TOPLEFT", icon, "TOPRIGHT", 8, 3)
    row.name:SetWidth(TEXT_W)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)

    row.details = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.details:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -2)
    row.details:SetWidth(TEXT_W)
    row.details:SetJustifyH("LEFT")
    row.details:SetJustifyV("TOP")
    row.details:SetMaxLines(2)

    local keepBtn = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    keepBtn:SetSize(52, 20)
    keepBtn:SetPoint("RIGHT", row, "RIGHT", -6, 0)
    keepBtn:SetText("Keep")
    keepBtn:SetScript("OnClick", function()
        local e = row.entry
        if e then ns.SetItemPlace(e.itemID, "bags") end
    end)
    keepBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Keep")
        GameTooltip:AddLine("It stays in your bags and isn't listed again.", 1, 1, 1, true)
        GameTooltip:AddLine("Undo it on the Exceptions tab.", 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end)
    keepBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row.keepBtn = keepBtn

    -- hovering the row (or anything on it) puts its Wowhead link in the box at the bottom
    local function Enter()
        row.hover:Show()
        ShowLink(row.entry)
    end
    local function Leave()
        if row:IsMouseOver() then return end
        row.hover:Hide()
        ReleaseLink()
    end
    for _, region in ipairs({ row, check, icon, keepBtn }) do
        region:HookScript("OnEnter", Enter)
        region:HookScript("OnLeave", Leave)
    end

    rows[i] = row
    return row
end

local QUEST_MARK = "|TInterface\\GossipFrame\\AvailableQuestIcon:12:12|t "

local function Fill(row, e)
    row.entry = e
    row.icon.tex:SetTexture(e.icon)
    row.icon.count:SetText(e.count > 1 and e.count or "")
    row.name:SetText(e.link or ("item " .. e.itemID))
    row.price:SetText(e.sell > 0 and ns.Money(e.sell) or "|cff808080no value|r")
    local unsure = e.confidence ~= "high" and not e.note
    row.status:SetText(unsure and "|cffff9a3cNot certain|r" or e.state and STATUS[e.state] or "")

    -- detail lines: whatever we know; what we don't know is left out
    local lines = {}
    if e.quest then
        -- the game's yellow "!" says at a glance that this line is a quest
        local text = QUEST_MARK .. "|cffffd100" .. (e.quest.name or ("Quest #" .. e.quest.id)) .. "|r"
        local level = LevelText(e.quest)
        if level then text = text .. "  |cffa0a0a0(" .. level .. ")|r" end
        table.insert(lines, text)
        if e.quest.zone then table.insert(lines, e.quest.zone) end
    else
        table.insert(lines, e.note or e.source or "|cffa0a0a0No quest found for this item.|r")
        if e.note and e.source then table.insert(lines, e.source) end
    end
    row.details:SetText(table.concat(lines, "\n"))   -- quest, then zone
    if unsure then table.insert(lines, "Not certain: double-check it on Wowhead (hover, then Ctrl+C).") end
    row.more = table.concat(lines, "\n")
    row.check:SetChecked(checked[Key(e)] and true or false)
    row:Show()
end

function ns.RefreshCleanup()
    if not (window and window:IsShown()) then return end
    entries = ns.FindUnneeded()
    local fresh = {}
    for _, e in ipairs(entries) do
        local k = Key(e)
        if checked[k] ~= nil then
            fresh[k] = true
        elseif e.confidence == "high" and not window.touched then
            fresh[k] = true
        end
    end
    checked = fresh
    for i, e in ipairs(entries) do Fill(Row(i), e) end
    for i = #entries + 1, #rows do rows[i]:Hide() end
    window.content:SetHeight(math.max(1, #entries * ROW_H))
    window.empty:SetShown(#entries == 0)
    if #entries == 0 then
        window.empty:SetText(ns.env.hasDatabase()
            and "Nothing to review: no unneeded quest items found."
            or "Nothing to review. (Install Questie for a much better list.)")
    end
    UpdateButton()
end

local function CreateWindow()
    local f = ns.CreateWindow("BagBuddyCleanupWindow", "Bag Buddy", "quest")

    -- the intro sits to the right of the portrait ring, above the list
    local intro = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    intro:SetPoint("TOPLEFT", 74, -40)
    intro:SetPoint("RIGHT", f, "RIGHT", -16, 0)
    intro:SetJustifyH("LEFT")
    intro:SetText(INTRO)
    f.intro = intro

    -- the list sits in the frame's own inset panel
    local inset = f.Inset
    if inset then
        inset:ClearAllPoints()
        inset:SetPoint("TOPLEFT", 8, -76)
        inset:SetPoint("BOTTOMRIGHT", -6, 100)
    end
    local scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
    if inset then
        scroll:SetPoint("TOPLEFT", inset, "TOPLEFT", 2, -3)
        scroll:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -24, 3)
    else
        scroll:SetPoint("TOPLEFT", 14, -80)
        scroll:SetPoint("BOTTOMRIGHT", -34, 104)
    end
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(ROW_W, 1)
    scroll:SetScrollChild(content)
    f.content = content

    f.empty = f:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    f.empty:SetPoint("CENTER", scroll, "CENTER", 0, 0)

    -- Wowhead link of the hovered row, to copy (Ctrl+C / Cmd+C)
    local hint = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hint:SetPoint("BOTTOMLEFT", 16, 74)
    hint:SetText((IsMacClient and IsMacClient() and "Hover an item, then press Cmd+C" or "Hover an item, then press Ctrl+C")
        .. " to copy its Wowhead link.")
    local link = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
    link:SetAutoFocus(false)
    link:SetSize(500, 22)
    link:SetPoint("BOTTOMLEFT", 22, 48)
    link:SetFontObject("ChatFontNormal")
    link.url = ""
    link:SetScript("OnTextChanged", function(self, byUser)
        if byUser and self.url and self:GetText() ~= self.url then
            self:SetText(self.url)
            self:HighlightText()
        end
    end)
    link:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    link:SetScript("OnEnter", function(self) self:SetFocus(); self:HighlightText() end)
    link:SetScript("OnLeave", ReleaseLink)
    f.link = link

    local del = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    del:SetSize(190, 26)
    del:SetPoint("BOTTOM", 0, 14)
    del:SetScript("OnClick", function()
        local n = #CheckedEntries()
        if n > 0 then StaticPopup_Show("BAGBUDDY_DELETE", n) end
    end)
    f.delete = del

    local function SelectAll(on)
        checked = {}
        if on then
            for _, e in ipairs(entries) do checked[Key(e)] = true end
        end
        f.touched = true
        ns.RefreshCleanup()
    end
    local all = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    all:SetSize(100, 22)
    all:SetPoint("BOTTOMLEFT", 16, 16)
    all:SetText("Select all")
    all:SetScript("OnClick", function() SelectAll(true) end)
    local none = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    none:SetSize(100, 22)
    none:SetPoint("BOTTOMRIGHT", -16, 16)
    none:SetText("Select none")
    none:SetScript("OnClick", function() SelectAll(false) end)

    f:SetScript("OnShow", function() f.touched = false; ns.RefreshCleanup() end)
    f:SetScript("OnHide", function() link:ClearFocus() end)
    f:RegisterEvent("BAG_UPDATE_DELAYED")
    f:SetScript("OnEvent", function() ns.RefreshCleanup() end)
    return f
end

StaticPopupDialogs["BAGBUDDY_DELETE"] = {
    text = "Delete %d items for good? They can't be restored.",
    button1 = DELETE or "Delete",
    button2 = CANCEL or "Cancel",
    timeout = 0,
    whileDead = false,
    hideOnEscape = true,
    OnAccept = function()
        ns.DeleteEntries(CheckedEntries())
    end,
}

function ns.OpenCleanup()
    if not window then
        local ok, result = pcall(CreateWindow)
        if not ok then
            ns.Print("could not build the window: " .. tostring(result))
            return
        end
        window = result
    end
    if window:IsShown() then
        ns.RefreshCleanup()
    else
        window:Show()
    end
end

ns.On("itemsChanged", function() ns.RefreshCleanup() end)
ns.On("rulesChanged", function() ns.RefreshCleanup() end)
