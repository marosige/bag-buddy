--[[
Bag Buddy - the Clean Up window (both modes): what you can throw away, in three short sections, with
the reason; deletes (or at a vendor sells) the ones you tick after a confirmation. Nothing is ever
deleted on its own.

What counts as unneeded (quest-related items so far: the quest item you still carry from a quest you
abandoned, or from one you finished):
  high   an item whose quests are all done, or a quest item of a quest that is not in your log
         (needs the Questie database to be sure no log quest needs it as a tool)
  medium a quest item no quest is known for (Questie lacks it) that none in your log needs; or the
         same as high without the Questie database; or done quests mixed with quests not done
  low    not a quest item itself, but Questie ties it to a quest that is not in your log
Never listed: items a quest in your log names or needs (objective text, Questie's quest data), items
that begin a quest you can still do. Only "high" is ticked at first.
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
        if not Indexing() then self:SetScript("OnUpdate", nil); return end
        if not ns.StepIndex(6) then
            self:SetScript("OnUpdate", nil)
            ns.ForgetQuestLog()
            ns.Fire("decisionsChanged")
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
local inUse = {}   -- [item and what the game says of it] = ns.QuestInUse's answer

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
                    id = info.questID, title = info.title or ("quest " .. info.questID), texts = texts,
                    items = QuestieItemSet(info.questID),
                })
            end
        end
    end
    logSnapshot, logTime = list, GetTime()
    return list
end

-- title (and id) of a quest in your log that names this item in an objective or needs it (Questie),
-- or nil
function ns.QuestLogMention(itemName, itemID)
    local needle = itemName and itemName ~= "" and itemName:lower() or nil
    for _, quest in ipairs(LogSnapshot()) do
        if itemID and quest.items and quest.items[itemID] then return quest.title, quest.id end
        if needle then
            for _, text in ipairs(quest.texts) do
                if text:find(needle, 1, true) then return quest.title, quest.id end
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
-- a quest whose objectives are done: only waiting to be handed in
local function Ready(q)
    local log = C_QuestLog
    local check = log and (log.IsComplete or log.ReadyForTurnIn)
    return check and check(q) and true or false
end

function ns.ForgetQuestLog()
    logSnapshot, logTime = nil, -10
    wipe(inUse)
end

-- (owner, 2026-12-18: "packing stopped: your quest log changed", with the quest log untouched, at the bank) an
-- objective's text carries its progress ("Bloodscalp Tusk: 3/9"). Packing moves quest items between the bank and
-- your bags, and the game counts the ones in your bags, so each such move changed the text, and the run took
-- it for a changed quest log and stopped: it took several tries, each moving a few items more. The decisions read
-- the objective for the item's name only (QuestLogMention), so the progress numbers are left out of the print.
function ns.ObjectiveShape(text)
    text = tostring(text or "")
    text = text:gsub("%d+%s*/%s*%d+", "#"):gsub("%d+%s*%%", "#")
    return text
end

-- Only an exact, readable log can prove that a noisy update did not change item decisions.
-- (owner, 2026-12-18: "packing stopped: your quest log changed: was ...Supply and Demand4:true..., now ...5:false...") a
-- quest's completion follows the items your bags hold, and a pack moves quest items to the bank and back, so its own
-- moves flipped the flag and the run took it for a changed log. `forRun` leaves the flag out: the runs compare it;
-- the marks (Rules.lua) keep the full print, so they still redraw when a quest completes.
function ns.QuestFingerprint(forRun)
    local log = C_QuestLog
    local ready = log and (log.IsComplete or log.ReadyForTurnIn)
    if not (log and log.GetNumQuestLogEntries and log.GetInfo and log.GetQuestObjectives and ready) then return nil end
    local ok, signature = pcall(function()
        local parts = {}
        local function Add(value)
            local s = tostring(value)
            parts[#parts + 1] = #s .. ":" .. s
        end
        local count = log.GetNumQuestLogEntries()
        assert(type(count) == "number" and count >= 0)
        Add(count)
        for i = 1, count do
            local info = log.GetInfo(i)
            assert(type(info) == "table" and (info.isHeader == nil or type(info.isHeader) == "boolean"))
            Add(info.isHeader and "header" or "quest")
            if not info.isHeader then
                assert(type(info.questID) == "number")
                assert(info.title == nil or type(info.title) == "string")
                local complete = ready(info.questID)
                assert(type(complete) == "boolean")
                local objectives = log.GetQuestObjectives(info.questID)
                assert(type(objectives) == "table")
                for key in pairs(objectives) do
                    assert(type(key) == "number" and key >= 1 and key <= #objectives and key % 1 == 0)
                end
                Add(info.questID)
                Add(info.title or "")
                if not forRun then Add(complete) end
                Add(#objectives)
                for _, objective in ipairs(objectives) do
                    assert(type(objective) == "table")
                    assert(objective.text == nil or type(objective.text) == "string")
                    Add(ns.ObjectiveShape(objective.text))
                end
            end
        end
        return table.concat(parts)
    end)
    return ok and signature or nil
end

-- (a packing or a sort that stops because the character's item decisions changed says which change it saw:
-- a run may not go on under rules it no longer follows, and the one stop line did not say what happened)
local DECISION_CHANGE = {
    PLAYER_EQUIPMENT_CHANGED = "what you wear changed",
    PLAYER_LEVEL_UP = "you levelled up",
    SKILL_LINES_CHANGED = "your skills changed",
    QUEST_ACCEPTED = "you accepted a quest",
    QUEST_REMOVED = "a quest left your log",
    QUEST_TURNED_IN = "you handed in a quest",
    decisionsChanged = "Bag Buddy finished matching your items with quests",
}
function ns.DecisionsChangedText(event, now, before)
    local why = DECISION_CHANGE[event]
    if event == "QUEST_LOG_UPDATE" then
        why = (not now or not before) and "your quest log could not be read exactly" or "your quest log changed"
        if now and before then
            -- where the two prints first differ, so the next report says what moved (the parts read "length:text")
            local i = 1
            while i <= #now and i <= #before and now:sub(i, i) == before:sub(i, i) do i = i + 1 end
            local from = math.max(1, i - 30)
            why = why .. string.format(": was \"%s\", now \"%s\"", before:sub(from, i + 30), now:sub(from, i + 30))
        end
    end
    return "the character's item decisions changed (" .. (why or event) .. ")"
end

-- (the debug export) your quest log as the verdicts read it: each quest, the text of its objectives (as
-- the search reads them), the items Questie says it needs and whether it only waits to be handed in
function ns.QuestLogView()
    local out = {}
    for _, quest in ipairs(LogSnapshot()) do
        local items = {}
        for id in pairs(quest.items or {}) do table.insert(items, id) end
        table.sort(items)
        table.insert(out, { id = quest.id, title = quest.title, objectives = quest.texts, items = items, ready = Ready(quest.id) })
    end
    return out
end

-- does a quest in your log use this item right now? (the game's mark, the log's text, Questie)
-- "turnin" when such quests only wait to be handed in, "progress" when one is still being done
local function ReadQuestInUse(bag, slot, itemID, name)
    local ok, state = pcall(function()
        assert(C_Container.GetContainerItemQuestInfo)
        local q = bag and slot and C_Container.GetContainerItemQuestInfo(bag, slot) or {}
        local env = ns.env
        local used, ids = q.isActive and true or false, {}
        local mention, mentioned = env.logMention(name, itemID)
        if mention then
            used = true
            if mentioned then table.insert(ids, mentioned) end
        end
        local function Add(id)
            if type(id) == "number" and id > 0 and env.isOnQuest(id) then
                used = true
                table.insert(ids, id)
            end
        end
        Add(q.questID)
        Add(env.startQuest(itemID))
        for _, id in ipairs(env.relatedQuests(itemID) or {}) do Add(id) end
        if not used then return false end
        for _, id in ipairs(ids) do
            if not Ready(id) then return "progress" end
        end
        return #ids > 0 and "turnin" or "progress"
    end)
    if not ok then return nil end
    return state
end

function ns.CheckedQuestInUse(bag, slot, itemID, name)
    if not ns.QuestFingerprint() then return nil end
    ns.ForgetQuestLog()
    return ReadQuestInUse(bag, slot, itemID, name)
end

-- the same, kept until your quest log changes (asked several times for each quest item at every decision)
function ns.QuestInUse(bag, slot, itemID, name)
    local q = bag and slot and C_Container.GetContainerItemQuestInfo and C_Container.GetContainerItemQuestInfo(bag, slot) or {}
    local key = itemID .. ":" .. (q.questID or 0) .. (q.isActive and "!" or "") .. (name or "")
    if inUse[key] == nil then inUse[key] = ReadQuestInUse(bag, slot, itemID, name) or false end
    return inUse[key]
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
        return { confidence = "medium", reason = "Quest item, quest unknown. Nothing in your log needs it." }
    end
    return nil, "it is not a quest item and no quest is known for it"
end

-- the quest database's verdict on a decided quest item; false when it keeps it, nil when it could not be asked
local function StateVerdict(e, name)
    local ok, verdict = pcall(function()
        local q = e.bag and e.slot and C_Container.GetContainerItemQuestInfo
            and C_Container.GetContainerItemQuestInfo(e.bag, e.slot) or {}
        return (ns.JudgeItem({ name = name, itemID = e.itemID, isQuest = true, startsQuest = e.f and e.f.startsQuest,
            questID = q.questID, isActive = q.isActive }))
    end)
    if not ok then return nil end
    return verdict or false
end

-- (owner, 2026-12-20) where the quest of a decided quest item stands (Filters.lua): "active" (a quest in your log
-- uses it), "old" (every quest known for it is done, or it is known to be left over), "inactive" (its quest is not
-- in your log, or not known); nil while Questie's quests are still being matched
function ns.QuestState(e)
    local name = e.f and e.f.name
    if ns.QuestInUse(e.bag, e.slot, e.itemID, name) then return "active" end
    local note = ns.NOTES and ns.NOTES[e.itemID]
    if note and note.verdict == "junk" then return "old" end
    if Indexing() then return nil end
    local verdict = StateVerdict(e, name)
    if verdict == nil then return nil end
    return verdict and verdict.state == "done" and verdict.confidence == "high" and "old" or "inactive"
end

-- the finished quest of a decided quest item, for its tooltip: its name, nil when not known
function ns.DoneQuest(e)
    local verdict = StateVerdict(e, e.f and e.f.name)
    return verdict and verdict.state == "done" and ns.env.questName(verdict.quest) or nil
end

local RANK = { high = 1, medium = 2, low = 3 }

-- Nothing to it (owner: a lore item like Bloody Map belongs on the list, uncertain): a soulbound,
-- white, single "miscellaneous junk" item that no vendor buys, with no use effect and nothing inside
local NO_USE = "No known use: it may be only a story item."

function ns.NoKnownUse(info, f)
    local getSpell = (C_Item and C_Item.GetItemSpell) or GetItemSpell
    if not (f and info.isBound and not info.hasLoot) then return false end
    if f.classID ~= 15 or f.subClassID ~= 0 or f.quality ~= 1 or f.maxStack ~= 1 or f.price ~= 0 then return false end
    if f.equipLoc ~= "" and f.equipLoc ~= "INVTYPE_NON_EQUIP_IGNORE" then return false end
    return not (getSpell and getSpell(info.itemID))
end

-- (the debug export) what the verdict on one candidate rests on: what the game, the tooltip, your quest
-- log and Questie say of the item and of each quest that names it
local function Evidence(c, name)
    local env, info = ns.env, c.info
    local row = { bag = c.bag, slot = c.slot, itemID = info.itemID, link = info.hyperlink, name = name,
        count = info.stackCount or 1, isQuest = c.isQuest and true or false, lore = c.lore and true or false,
        game = { isQuestItem = c.q.isQuestItem and true or false, questID = c.q.questID, isActive = c.q.isActive and true or false },
        tooltip = { quest = c.facts.quest and true or false, startsQuest = c.facts.startsQuest and true or false,
            use = c.facts.use and true or false },
        note = c.note and { verdict = c.note.verdict, note = c.note.note } or nil,
        questieFound = env.hasDatabase() and true or false, quests = {} }
    local title, mentioned = env.logMention(name, info.itemID)
    if title then row.inLog = { title = title, questID = mentioned } end
    row.startQuest = env.startQuest(info.itemID)
    local seen = {}
    local function Quest(q)
        if type(q) ~= "number" or q <= 0 or seen[q] then return end
        seen[q] = true
        local minLevel, maxLevel
        if env.questLevels then minLevel, maxLevel = env.questLevels(q) end
        table.insert(row.quests, { id = q, name = env.questName(q), zone = env.questZone and env.questZone(q),
            minLevel = minLevel, maxLevel = maxLevel, inLog = env.isOnQuest(q), done = env.isCompleted(q) })
    end
    Quest(row.startQuest)
    for _, q in ipairs(env.relatedQuests(info.itemID) or {}) do Quest(q) end
    Quest(c.q.questID)
    return row
end

-- Scans the carried bags; returns the list, best verdicts first.
-- trace: a list the evidence on every candidate looked at is added to (the debug export)
function ns.FindUnneeded(trace)
    -- 1) the candidates: quest items, and items that start a quest
    local cands, ids = {}, {}
    local bags = {}
    for bag = 0, (NUM_BAG_SLOTS or 4) do table.insert(bags, bag) end
    -- (what a list of yours keeps is yours to decide; what the Sell list throws away belongs here)
    local function Kept(bag, slot, itemID)
        local e = ns.db and ns.PlaceOf and ns.PlaceOf(bag, slot)
        return e and e.itemID == itemID and e.yours and e.place ~= "sell" or false
    end
    for _, bag in ipairs(bags) do
        for slot = 1, (C_Container.GetContainerNumSlots(bag) or 0) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            local note = info and info.itemID and ns.NOTES and ns.NOTES[info.itemID]
            -- (a Waylaid Crate is never a quest leftover: some sealed ones are quest items)
            if info and info.itemID and not Kept(bag, slot, info.itemID)
                and not (note and note.verdict == "keep") and not (ns.WAYLAID and ns.WAYLAID[info.itemID]) and not (ns.SERIES_OF and ns.SERIES_OF[info.itemID]) and not (ns.BG_ITEMS and ns.BG_ITEMS[info.itemID]) then
                local q = C_Container.GetContainerItemQuestInfo and C_Container.GetContainerItemQuestInfo(bag, slot) or {}
                local classID = C_Item.GetItemInfoInstant and select(6, C_Item.GetItemInfoInstant(info.itemID))
                local facts = { lines = {} }
                if classID == 12 or classID == 15 or q.isQuestItem then
                    facts = ns.TooltipFacts(bag, slot)
                end
                local isQuest = classID == 12 or q.isQuestItem or facts.quest or false
                local lore = false
                if not isQuest and classID == 15 and ns.Facts then
                    local ok, f = pcall(ns.Facts, info.itemID, info.hyperlink)
                    lore = ok and ns.NoKnownUse(info, f) or false
                end
                if isQuest or lore or ns.env.startQuest(info.itemID) or (note and note.verdict == "junk") then
                    table.insert(cands, { bag = bag, slot = slot, info = info, q = q, facts = facts, isQuest = isQuest, note = note, lore = lore })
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
        local itemName = info.itemName or (info.hyperlink and info.hyperlink:match("%[(.-)%]"))
        local verdict, kept = ns.JudgeItem({
            startsQuest = c.facts.startsQuest,
            name = itemName,
            itemID = info.itemID, isQuest = c.isQuest,
            questID = c.q.questID, isActive = c.q.isActive,
        })
        -- (only when nothing else speaks: not one a quest needs or starts)
        local lore = c.lore and not verdict and kept == "it is not a quest item and no quest is known for it"
        if lore then verdict = { confidence = "low", reason = NO_USE } end
        if c.note and c.note.verdict == "junk" then
            verdict = { confidence = "high", reason = c.note.note }
        end
        if trace then
            local row = Evidence(c, itemName)
            row.listed = verdict ~= nil
            if verdict then
                row.confidence, row.reason, row.state, row.verdictQuest = verdict.confidence, verdict.reason, verdict.state, verdict.quest
            else
                row.kept = kept
            end
            table.insert(trace, row)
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
                source = ns.ItemSource(info.itemID), lore = lore or nil,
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
-- The game deletes an item only inside a click, one for each click (DeleteCursorItem is restricted on Forever too;
-- warcraft.wiki.gg, patches 9.0.2 and 9.1.5): never from a timer. So you are asked once for all of them, that click
-- deletes the first, and the window's "Delete next" one more for each click.
---------------------------------------------------------------------------

local deleter = CreateFrame("Frame")
local queue, deleted, mode, earned, pendingAction = nil, 0, "delete", 0, nil
local ACTION_TIMEOUT = 4
local agreed   -- what you said yes to and is still to be deleted: { entry, ..., done = how many are gone }

function ns.MerchantOpen() return MerchantFrame ~= nil and MerchantFrame:IsShown() end

local function SayDeleted(n)
    if n > 0 then ns.Print(string.format("deleted %d item%s.", n, n == 1 and "" or "s")) end
end

-- the yes is over: all of them are gone, or something changed (then you are asked again)
local function EndAgreed()
    local done = agreed and agreed.done or 0
    agreed = nil
    SayDeleted(done)
end

local function Finish(reason)
    local oldQueue, oldPending, oldMode, oldDeleted, oldEarned = queue, pendingAction, mode, deleted, earned
    queue, pendingAction = nil, nil
    local stopped, err = pcall(deleter.SetScript, deleter, "OnUpdate", nil)
    if oldQueue then ns.ReleaseInventoryAction(oldQueue.actionToken) end
    if not stopped then
        ns.Print("the item update could not be stopped; check your inventory.")
        if geterrorhandler then pcall(geterrorhandler(), err) end
    end
    if reason then ns.Print(reason) end
    if oldPending then
        ns.Print("the last action could not be confirmed; check your items and the game window.")
        oldPending.entry.approvalPending = nil
    end
    if oldMode == "sell" and oldDeleted > 0 then
        ns.Print(string.format("sold %d item%s for %s.", oldDeleted, oldDeleted == 1 and "" or "s", ns.Money(oldEarned)))
    elseif oldMode == "delete" and agreed then
        agreed.done = agreed.done + oldDeleted
        if reason or oldPending or #agreed == 0 then EndAgreed() end
    elseif oldMode == "delete" then
        SayDeleted(oldDeleted)
    end
    for _, e in ipairs(oldQueue or {}) do e.approvalPending = nil end
    ns.Fire("itemsChanged")
end

local function Buyback()
    if not (GetNumBuybackItems and GetBuybackItemInfo and GetBuybackItemLink) then return nil end
    local ok, items = pcall(function()
        local count = GetNumBuybackItems()
        assert(type(count) == "number" and count >= 0 and count <= 12)
        local result = {}
        for i = 1, count do
            local _, _, price, quantity = GetBuybackItemInfo(i)
            local link = GetBuybackItemLink(i)
            assert(type(link) == "string" and link ~= "" and type(price) == "number"
                and type(quantity) == "number" and quantity > 0)
            local key = link .. "\0" .. price .. "\0" .. quantity
            result[key] = (result[key] or 0) + 1
        end
        return result
    end)
    if ok then return items end
    return nil
end

local function StillCarried(guid)
    for _, bag in ipairs(ns.CarriedBags()) do
        local slots = C_Container.GetContainerNumSlots(bag)
        if type(slots) ~= "number" then return nil end
        for slot = 1, slots do
            local identity = ns.SlotIdentity(bag, slot)
            if identity == nil then return nil end
            if identity and identity.guid == guid then return true end
        end
    end
    return false
end

local function ConfirmAction()
    local active, action, e = queue, pendingAction, pendingAction.entry
    local source = C_Container.GetContainerItemInfo(e.bag, e.slot)
    local carried = StillCarried(e.guid)
    if queue ~= active or pendingAction ~= action then return end
    local same = not source or ns.SameSlot(e, e.bag, e.slot)
    if queue ~= active or pendingAction ~= action then return end
    if not same then
        return Finish("the item slot changed; no further items were touched.")
    end
    if carried == nil or (not source and carried) then
        return Finish("the item could not be verified in the bags; no further items were touched.")
    end
    if not source and carried == false then
        if mode == "delete" and action.updated then
            deleted = deleted + 1
            pendingAction = nil
            return Finish()   -- (one for each click)
        elseif mode == "sell" then
            local buyback, money = Buyback(), GetMoney and GetMoney()
            if queue ~= active or pendingAction ~= action then return end
            local key = e.link .. "\0" .. e.value .. "\0" .. e.count
            if buyback and type(money) == "number" and money == action.money + e.value
                and (buyback[key] or 0) > (action.buyback[key] or 0) then
                deleted, earned = deleted + 1, earned + e.value
                if ns.ConfirmVendorSale then ns.ConfirmVendorSale(e) end
                pendingAction = nil
                return
            end
        end
    end
    if GetTime() - action.started >= ACTION_TIMEOUT then
        Finish("the action timed out; no further items were touched.")
    end
end

local function DeleteStep()
    if not queue then return end
    local active = queue
    if ns.CharKey() ~= queue.character or not UnitGUID or UnitGUID("player") ~= queue.player then
        return Finish("the character changed; the action stopped.")
    end
    if InCombatLockdown() then return Finish("combat started; the action stopped.") end
    if not ns.CursorEmpty() then return Finish("the cursor is occupied or unavailable; the action stopped. Check the game window.") end
    if mode == "sell" and not ns.MerchantOpen() then return Finish("the vendor window was closed.") end
    if pendingAction then return ConfirmAction() end
    local e = queue[1]
    if not e then return Finish() end
    ns.MarkDirty()
    local safeQuest = ns.CheckedQuestInUse and ns.CheckedQuestInUse(e.bag, e.slot, e.itemID, e.name) == false
    local same = safeQuest and ns.VendorMatches and ns.VendorMatches(e)
    if queue ~= active then return end
    if not same then
        return Finish("an item changed or is protected; the action stopped.")
    end
    if queue ~= active then return end
    if mode == "sell" then
        local sellable = ns.VendorCanSell and ns.VendorCanSell(e)
        if queue ~= active then return end
        if not sellable then
            return Finish("an item is no longer approved for sale; the action stopped.")
        end
        local buyback, money = Buyback(), GetMoney and GetMoney()
        if not buyback or type(money) ~= "number" then
            return Finish("vendor sale verification is unavailable; no further items were touched.")
        end
        if queue ~= active then return end
        table.remove(queue, 1)
        pendingAction = {entry=e, buyback=buyback, money=money, started=GetTime()}
        if queue ~= active then return end
        C_Container.UseContainerItem(e.bag, e.slot)
    else
        if not e.cleanup then return Finish("the deletion is no longer valid.") end
        C_Container.PickupContainerItem(e.bag, e.slot)
        if queue ~= active then return end
        local picked = ns.CursorFromSlot(e, e.bag, e.slot)
        if queue ~= active then return end
        if not picked then
            return Finish("the item could not be verified on the cursor; deletion stopped.")
        end
        if queue ~= active then return end
        table.remove(queue, 1)
        pendingAction = {entry=e, started=GetTime(), updated=false}
        DeleteCursorItem()
        if queue ~= active then return end
        if not ns.CursorEmpty() then return Finish("deletion needs attention; check the game window and cursor.") end
    end
end

function ns.IsDeleting() return queue ~= nil end

function ns.StopSelling()
    if queue and mode == "sell" then
        Finish("vendor sale stopped.")
    end
end

local function StopCleanupActions()
    if queue and (mode == "delete" or queue.fromCleanup) then Finish("the Clean Up action stopped.") end
end

deleter:RegisterEvent("BAG_UPDATE_DELAYED")
deleter:SetScript("OnEvent", function()
    if pendingAction then pendingAction.updated = true end
end)

-- what = "delete" (default: the first of them, now; call it from a click) or "sell" (all of them, needs the vendor window
-- open; items without a value stay). Returns true when it began
function ns.DeleteEntries(entries, what)
    if queue or #entries == 0 then return end
    if what ~= "sell" then entries = { entries[1] } end
    if InCombatLockdown() then
        ns.Print("you can't do this in combat.")
        return
    end
    mode = what == "sell" and "sell" or "delete"
    if mode == "sell" and not ns.MerchantOpen() then
        ns.Print("open a vendor window first.")
        return
    end
    local actionToken = ns.AcquireInventoryAction(mode == "sell" and "selling" or "deleting")
    if not actionToken then return end
    local active = {player=entries[1].player, actionToken=actionToken}
    queue, deleted, earned = active, 0, 0
    local ok, err = pcall(function()
        active.character = ns.CharKey()
        if queue ~= active then return end
        for _, e in ipairs(entries) do
            if e.cleanup then active.fromCleanup = true end
            local safe = (mode == "delete" and e.cleanup and ns.VendorMatches and ns.VendorMatches(e))
                or (mode == "sell" and (e.value or e.sell or 0) > 0 and ns.VendorCanSell and ns.VendorCanSell(e))
            if queue ~= active then return end
            if safe then
                table.insert(active, e)
            else
                for _, entry in ipairs(entries) do entry.approvalPending = nil end
                return Finish("an item changed or is protected; nothing further was started.")
            end
        end
        if #active == 0 then return Finish("nothing is currently safe to process.") end
        local acc = 0
        deleter:SetScript("OnUpdate", function(self, elapsed)
            if queue ~= active then return end
            local ran, failure = pcall(function()
                acc = acc + elapsed
                if acc < 0.12 then return end
                acc = 0
                DeleteStep()
            end)
            if not ran then
                if queue == active then Finish("the action failed; check your items and cursor.") end
                if geterrorhandler then geterrorhandler()(failure) end
            end
        end)
        -- (the deletion itself belongs to the click; the timer above only waits until it is seen)
        if mode == "delete" then DeleteStep() end
    end)
    if not ok then
        if queue == active then Finish("the action could not start; check your items.") end
        if geterrorhandler then geterrorhandler()(err) end
    end
    return queue == active
end

-- (a click) the next one of those you said yes to
function ns.DeleteNext()
    if queue or not agreed then return end
    local e = table.remove(agreed, 1)
    if not e then return EndAgreed() end
    -- (nothing began, e.g. something else moves your items: it is still the next one)
    if not ns.DeleteEntries({ e }) and agreed then table.insert(agreed, 1, e) end
end

---------------------------------------------------------------------------
-- The Clean Up window (docs/vision.md: one short list, both modes): toolbar = free slots now and
-- after, body = three sections, footer = the Wowhead link box and Delete (Sell at a vendor)
--   1 quest items of quests you finished: sure, ticked, always at the top
--   2 quest items of quests not in your log (useful again if you took the quest again)
--   3 probably not needed: story items, quest items with no known quest, and then (owner, 0.1.232)
--     your least valuable things (Make Room's order) until the free bag slots you want (db.wantFree)
--     would be free; one you Keep makes room for the next
---------------------------------------------------------------------------

ns.WANT_FREE = { 0, 2, 4, 6, 8, 10, 12, 15, 20, 25, 30 }
local SECTIONS = {
    { title = "Quests you finished", icon = "Interface\\RaidFrame\\ReadyCheck-Ready" },
    { title = "Quests not in your log", icon = "Interface\\RaidFrame\\ReadyCheck-Waiting" },
    { title = "Probably not needed", icon = "Interface\\Icons\\INV_Misc_Bag_08" },
    { title = "Kept" },
}

local window, entries = nil, {}
local checked = {}   -- "bag:slot:itemID" -> true
local skippedNow = {}   -- [itemID] = true: "skip for now", while the window is open
local onePos, oneKey = 1, nil   -- one by one: the place in the list, and the stack there


-- (owner, 2026-12-25) a tick you took off in Make Room is remembered for the item: it is listed unticked from then on
local function Remembered()
    ns.db.cleanupSkip = ns.db.cleanupSkip or {}
    local key = ns.CharKey()
    ns.db.cleanupSkip[key] = ns.db.cleanupSkip[key] or {}
    return ns.db.cleanupSkip[key]
end

local function Skipped(e) return skippedNow[e.itemID] or Remembered()[e.itemID] or false end

-- the two views are for the levels that have lists; Make Room keeps its ticks
local function View()
    if not ns.Full() then return nil end
    return ns.db.pageView and ns.db.pageView.cleanup == "one" and "one" or "all"
end

local function Key(e)
    local snap = e.snapshot
    return e.bag .. ":" .. e.slot .. ":" .. e.itemID .. ":" .. (snap and snap.guid or "unavailable")
        .. ":" .. (e.count or 1)
end

-- which section a quest entry belongs to
local function Section(e)
    if e.kind == "room" then return 3 end
    if e.state == "done" or (e.note and e.confidence == "high") then return 1 end
    -- (not a quest item itself, only tied to a quest you are not on: likely never needed again)
    if e.state == "notinlog" and e.confidence ~= "low" then return 2 end
    return 3
end

-- how many of your cheapest things to list: what the other rows don't free of the slots you want
function ns.RoomWanted(want, free, listed)
    return math.max(0, (want or 0) - (free or 0) - (listed or 0))
end

-- everything the window lists, by section (pure apart from the two finders)
function ns.CleanUpList()
    local list, seen = {}, {}
    for _, e in ipairs(ns.FindUnneeded()) do
        e.kind = "quest"
        e.section = Section(e)
        e.value = e.sell or 0
        seen[e.bag .. ":" .. e.slot] = true
        table.insert(list, e)
    end
    local ok, room = pcall(ns.FindRoom)
    -- (owner, 2026-12-25: a tooltip said "Throw away" and the window did not have it) what nobody buys is always here,
    -- however many slots are free
    for _, e in ipairs(ok and room or {}) do
        if e.discard and not seen[e.bag .. ":" .. e.slot] then
            e.kind, e.section = "room", 3
            seen[e.bag .. ":" .. e.slot] = true
            table.insert(list, e)
        end
    end
    local shown = 0
    local wanted = ns.RoomWanted(ns.db.wantFree or 10, ns.FreeSlots(), #list)
    for _, e in ipairs(ok and room or {}) do
        if shown >= wanted then break end
        if not seen[e.bag .. ":" .. e.slot] then
            e.kind, e.section = "room", 3
            table.insert(list, e)
            shown = shown + 1
        end
    end
    -- by section; inside, the order each finder gave
    for i, e in ipairs(list) do e.order = i end
    table.sort(list, function(a, b)
        if a.section ~= b.section then return a.section < b.section end
        return a.order < b.order
    end)
    return list
end

local function CheckedEntries()
    local out = {}
    for _, e in ipairs(entries) do
        if e.snapshot and checked[Key(e)] then table.insert(out, e) end
    end
    return out
end

-- What the buttons do with the ticked items (owner, 0.1.227): at a vendor what has a value is sold
-- and only the rest deleted; elsewhere everything is deleted, and the button says what you lose.
-- Returns toSell, toDelete, what selling brings, what deleting loses.
function ns.CleanUpSplit(chosen, atVendor)
    local sell, delete, gain, loss = {}, {}, 0, 0
    for _, e in ipairs(chosen) do
        local value = e.value or e.sell or 0
        if atVendor and value > 0 then
            table.insert(sell, e)
            gain = gain + value
        else
            table.insert(delete, e)
            loss = loss + value
        end
    end
    return sell, delete, gain, loss
end

local confirmation

function ns.ConfirmCleanupDeletion(entries, loss)
    local request = { entries = entries }
    confirmation = request
    local n = #entries
    local text = "Delete " .. (n == 1 and "1 item" or n .. " items") .. " for good? " .. (n == 1 and "It" or "They") .. " can't be restored"
        .. (loss > 0 and (", and a vendor would pay " .. ns.Money(loss) .. ".") or ".")
    if n > 1 then text = text .. "\n\nThe game deletes one for each click: this one the first, \"Delete next\" the others." end
    if not StaticPopup_Show("BAGBUDDY_DELETE", text, nil, request) then
        confirmation = nil
        ns.Print("could not show the deletion confirmation.")
    end
end

local function AcceptDeletion(_, request)
    if request and request == confirmation then
        confirmation = nil
        agreed = { done = 0 }
        for _, e in ipairs(request.entries) do table.insert(agreed, e) end
        ns.DeleteNext()
    end
end

local function CancelDeletion(_, request)
    if request == confirmation then confirmation = nil end
end

local function Fit(button, text)
    button:SetText(text)
    button:SetWidth(math.max(90, (tonumber(button:GetTextWidth()) or 0) + 28))
end

-- whether what is ticked for deletion is still just what you said yes to
local function StillAgreed(delete)
    if #delete ~= #agreed then return false end
    local ticked = {}
    for _, e in ipairs(delete) do ticked[e.snapshot.guid] = true end
    for _, e in ipairs(agreed) do if not ticked[e.guid] then return false end end
    return true
end

local function UpdateButton()
    if not window then return end
    local chosen = CheckedEntries()
    local n = #chosen
    local sell, delete, gain, loss = ns.CleanUpSplit(chosen, ns.MerchantOpen())
    if agreed and not queue and not StillAgreed(delete) then EndAgreed() end
    local left = agreed and #agreed or 0
    local idle = not queue and not ns.IsIndexing()
    local one = View() == "one"
    -- Sell <what you get> at a vendor; Delete, with what you lose when it is worth something
    window.sell:SetShown(#sell > 0)
    Fit(window.sell, "Sell " .. ns.Money(gain))
    window.sell:SetEnabled(idle)
    if left > 0 then
        Fit(window.delete, "Delete next (" .. left .. ")")
    elseif loss > 0 then
        Fit(window.delete, "Delete |cffff5050(lose|r " .. ns.Money(loss) .. "|cffff5050)|r")
    else
        Fit(window.delete, #delete > 0 and ("Delete (" .. #delete .. ")") or DELETE or "Delete")
    end
    window.delete:SetShown(#delete > 0 or #sell == 0)
    if one then   -- (one by one has its own button in the card)
        window.sell:SetShown(false)
        window.delete:SetShown(false)
    end
    window.delete:SetEnabled(#delete > 0 and idle)
    -- the buttons from the right: Sell, then Delete; the link box up to the leftmost
    window.delete:ClearAllPoints()
    if window.sell:IsShown() then
        window.delete:SetPoint("RIGHT", window.sell, "LEFT", -6, 0)
    else
        window.delete:SetPoint("RIGHT", 0, 0)
    end
    if one then
        window.link:SetPoint("RIGHT", -6, 0)
    else
        window.link:SetPoint("RIGHT", window.delete:IsShown() and window.delete or window.sell, "LEFT", -12, 0)
    end
    if not ns.Full() then window.all:SetChecked(#entries > 0 and n == #entries) end
    if ns.IsIndexing() then
        window.summary:SetText("|cffffd100Checking the quest database, one moment...|r")
        return
    end
    local free, total = ns.FreeSlots()
    -- (the game's style: a gold label, white numbers; what the ticked ones would free in green)
    local text = string.format("|cffffd100Free bag slots:|r %d / %d", free, total)
    if n > 0 then text = text .. string.format("   |cff40c040+%d|r", n) end
    window.summary:SetText(text)
end

local function LevelText(q)
    if q.minLevel and q.maxLevel and q.maxLevel >= q.minLevel then
        return "Lvl " .. q.minLevel .. " - " .. q.maxLevel
    elseif q.minLevel then
        return "Lvl " .. q.minLevel .. "+"
    end
    return nil
end

-- the lists menu for one entry, checked again when a list is picked
local function ListMenu(owner, row)
    if not (row.entry and ns.Full()) then return end
    local entry, active, epoch = row.entry, ns.CharKey(), window.pocketEpoch
    local function CurrentItem()
        if not (window:IsShown() and window.pocketEpoch == epoch and ns.CharKey() == active) then return false end
        local info = C_Container.GetContainerItemInfo(entry.bag, entry.slot)
        return info and info.itemID == entry.itemID and info.hyperlink == entry.link
            and (info.stackCount or 1) == (entry.count or 1) and not info.isLocked
    end
    ns.PocketMenu(owner, entry.itemID, nil, function()
        return CurrentItem() and row.entry == entry and owner:IsVisible()
    end, entry.link, CurrentItem)
end

-- skip it, or choose it after all
local function Choose(e, on)
    skippedNow[e.itemID] = not on or nil
    if on then Remembered()[e.itemID] = nil end
    if e.snapshot then checked[Key(e)] = on or nil end
    window.touched = true
    ns.RefreshCleanup()
end

-- (owner, 2026-12-25: two small icons did not say what gets thrown out) the row's buttons are words
local function RowButton(row, text, width, x, click)
    local b = ns.UI.Button(row, text, width, 18)
    b:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", x, 3)
    b:SetScript("OnClick", click)
    b:Hide()
    row:Track(b)
    return b
end

local function Row()
    local full = ns.Full()
    local row = ns.UI.ItemRow(window.content, { check = true, lines = 2, width = window.listWidth - (full and 50 or 0) })
    table.insert(window.link.rows, row)
    row.check:SetScript("OnClick", function(self)
        local e = row.entry
        if e and e.snapshot then
            local on = self:GetChecked() and true or nil
            checked[Key(e)] = on
            -- (Make Room: remembered for the next time)
            if not full then Remembered()[e.itemID] = not on or nil end
        end
        window.touched = true
        UpdateButton()
    end)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:SetScript("OnClick", function(self, button)
        if button == "RightButton" then ListMenu(self, row) return end
        if not full and row.entry and row.entry.snapshot then row.check:Click() end
    end)
    row.item:SetScript("OnClick", function() if not full and row.entry and row.entry.snapshot then row.check:Click() end end)
    ns.UI.Tooltip(row.item, function(tip)
        local e = row.entry
        if not e then return end
        tip:SetBagItem(e.bag, e.slot)
        if row.more then tip:AddLine(row.more, 1, 0.82, 0, true) end
    end)
    if full then
        -- no ticks: two buttons on the row under the mouse, the value left of them
        row.check:Hide()
        row.item:SetPoint("LEFT", 6, 0)
        row.name:SetPoint("TOPLEFT", row, "TOPLEFT", 52, -7)
        -- (owner, 2026-12-25: the buttons covered the words) what happens to it stands at the top, the price under it;
        -- the buttons take the price's place only
        row.sub:SetPoint("TOPRIGHT", row, "TOPRIGHT", -8, -7)
        row.value:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -8, 8)
        row.drop = RowButton(row, "Keep", 58, -6, function()
            local e = row.entry
            if e then Choose(e, not (e.snapshot and checked[Key(e)])) end
        end)
        row.never = RowButton(row, "To list...", 70, -68, function(self) ListMenu(self, row) end)
        ns.UI.Tooltip(row.never, { "Put on a list", "The lists decide where it goes, and it is not listed here again." })
        ns.UI.Tooltip(row.drop, function(tip)
            local e = row.entry
            if not e then return false end
            tip:SetText(e.snapshot and checked[Key(e)] and "Keep it this time" or "Throw it out after all", 1, 1, 1)
        end)
        table.insert(row.onEnter, function()
            row.value:SetAlpha(0)   -- (the buttons stand where the price is)
            row.never:SetShown(true)
            row.drop:SetShown(row.entry ~= nil and row.entry.snapshot ~= nil)
        end)
        table.insert(row.onLeave, function()
            row.value:SetAlpha(1)
            row.never:SetShown(false)
            row.drop:SetShown(false)
        end)
    end
    -- hovering the row puts the item's Wowhead link in the box at the bottom (its comments say
    -- whether you can throw it away)
    table.insert(row.onEnter, function() if row.entry then window.link:Fill(ns.WowheadURL(row.entry.itemID)) end end)
    table.insert(row.onLeave, function() window.link:Release() end)
    return row
end

local QUEST_MARK = "|TInterface\\GossipFrame\\AvailableQuestIcon:12:12|t "

local function Fill(row, e)
    row.entry = e
    local quality = e.quality or (e.link and C_Item.GetItemInfo and select(3, C_Item.GetItemInfo(e.link))) or nil
    ns.UI.SetItem(row.item, e.icon, quality, e.count)
    row.name:SetText(e.link or ("item " .. e.itemID))
    row.value:SetText(e.value > 0 and ns.Money(e.value) or "|cff808080no value|r")
    local unsure = e.kind == "quest" and e.confidence ~= "high" and not e.note
    row.sub:SetText(unsure and "|cffff9a3cNot certain|r" or "")

    local lines = window.describe(e)
    row.line[1]:SetText(lines[1] or "")
    row.line[2]:SetText(lines[2] or "")
    if unsure then table.insert(lines, "Not certain: double-check it on Wowhead (hover, then Ctrl+C).") end
    if not e.snapshot then table.insert(lines, "This stack could not be identified; it cannot be selected.") end
    row.more = table.concat(lines, "\n")
    row.check:SetChecked(checked[Key(e)] and true or false)
    row.check:SetEnabled(e.snapshot ~= nil)
    if ns.Full() then
        -- (no ticks: every row says what the button below will do with it; what stays is dimmed)
        local on = checked[Key(e)] and true or false
        if type(rawget(row, "drop")) == "table" then row.drop:SetText(on and "Keep" or "Delete") end
        row.item:SetAlpha(on and 1 or 0.5)
        row.name:SetAlpha(on and 1 or 0.5)
        local fate = not on and "Stays" or (ns.MerchantOpen() and e.value > 0) and "|cffff5050Will be sold|r"
            or "|cffff5050Will be deleted|r"
        row.sub:SetText(fate .. (unsure and " |cffff9a3c(not certain)|r" or ""))
    end
end

-- the grey lines of an entry: whatever we know; what we don't know is left out
local function Describe(e)
    local lines = {}
    if e.kind == "room" then
        table.insert(lines, e.reason or "")
        if e.meta and e.meta ~= "" then table.insert(lines, e.meta) end
        if e.source then table.insert(lines, e.source) end
    elseif e.quest then
        -- the game's yellow "!" says at a glance that this line is a quest
        local text = QUEST_MARK .. "|cffffd100" .. (e.quest.name or ("Quest #" .. e.quest.id)) .. "|r"
        local level = LevelText(e.quest)
        if level then text = text .. "  (" .. level .. ")" end
        table.insert(lines, text)
        if e.quest.zone then table.insert(lines, e.quest.zone) end
    else
        table.insert(lines, e.note or e.source or (e.lore and NO_USE) or "Quest item, quest unknown.")
        if e.note and e.source then table.insert(lines, e.source) end
    end
    return lines
end

-- one by one: one item large, with its three ways out and the arrows
local function OneView()
    local made = rawget(window, "oneView")
    if made then return made end
    local v = CreateFrame("Frame", nil, window.body)
    v:SetAllPoints()
    v.item = ns.UI.ItemIcon(v, 40)
    v.item:SetPoint("TOPLEFT", 12, -12)
    ns.UI.Tooltip(v.item, function(tip)
        if not v.entry then return false end
        tip:SetBagItem(v.entry.bag, v.entry.slot)
    end)
    v.name = ns.UI.Text(v, "GameFontNormalLarge")
    v.name:SetPoint("TOPLEFT", v.item, "TOPRIGHT", 8, -2)
    v.section = ns.UI.Text(v, "GameFontDisableSmall")
    v.section:SetPoint("TOPLEFT", v.name, "BOTTOMLEFT", 0, -4)
    v.text = ns.UI.Text(v, "GameFontHighlight")
    v.text:SetPoint("TOPLEFT", 12, -66)
    v.text:SetPoint("RIGHT", -12, 0)
    v.text:SetWordWrap(true)
    v.text:SetJustifyH("LEFT")
    v.never = ns.UI.Button(v, "Put on a list...", 110, 22)
    v.never:SetPoint("BOTTOMLEFT", 10, 40)
    v.never:SetScript("OnClick", function(self) ListMenu(self, v) end)
    v.act = ns.UI.Button(v, "Delete", 100, 22)
    v.act:SetPoint("BOTTOMRIGHT", -10, 40)
    v.skip = ns.UI.Button(v, "Keep", 100, 22)
    v.skip:SetPoint("RIGHT", v.act, "LEFT", -6, 0)
    local function Turn(by)
        if #entries == 0 then return end
        oneKey = Key(entries[(onePos - 1 + by) % #entries + 1])
        ns.RefreshCleanup()
    end
    v.skip:SetScript("OnClick", function()
        local e = v.entry
        if not e then return end
        oneKey = Key(entries[onePos % #entries + 1])
        Choose(e, false)
    end)
    v.act:SetScript("OnClick", function()
        local e = v.entry
        if not (e and e.snapshot) then return end
        if ns.MerchantOpen() and (e.value or 0) > 0 then
            if ns.RequestVendorSale then ns.RequestVendorSale({ e }) end
        elseif ns.VendorMatches(e.snapshot) then
            ns.ConfirmCleanupDeletion({ e.snapshot }, e.snapshot.value or 0)
        else
            ns.Print("the item changed or is protected; it was not selected for deletion.")
        end
    end)
    local function Arrow(name, x, by)
        local b = CreateFrame("Button", nil, v)
        b:SetSize(28, 28)
        b:SetPoint("BOTTOM", x, 6)
        local art = "Interface\\Buttons\\UI-SpellbookIcon-" .. name .. "Page-"
        b:SetNormalTexture(art .. "Up")
        b:SetPushedTexture(art .. "Down")
        b:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
        b:SetScript("OnClick", function() Turn(by) end)
        return b
    end
    v.prev, v.next = Arrow("Prev", -52, -1), Arrow("Next", 52, 1)
    v.place = ns.UI.Text(v, "GameFontNormalSmall")
    v.place:SetPoint("BOTTOM", 0, 14)
    window.oneView = v
    return v
end

-- the window is lower for one item; its top stays where it is
local function SetTall(one)
    local h = one and 380 or 600
    if window.tall == h then return end
    local left, top = window:GetLeft(), window:GetTop()
    if type(left) == "number" and type(top) == "number" then
        window:ClearAllPoints()
        window:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
    end
    window:SetHeight(h)
    window.tall = h
end

local function FillOne()
    local v = OneView()
    onePos = math.max(1, math.min(onePos, math.max(1, #entries)))
    for i, e in ipairs(entries) do if oneKey == Key(e) then onePos = i end end
    local e = entries[onePos]
    v.entry = e
    v:SetShown(e ~= nil)
    if not e then return end
    oneKey = Key(e)
    local quality = e.quality or (e.link and C_Item.GetItemInfo and select(3, C_Item.GetItemInfo(e.link))) or nil
    ns.UI.SetItem(v.item, e.icon, quality, e.count)
    v.name:SetText(e.link or ("item " .. e.itemID))
    v.section:SetText(Skipped(e) and "Kept" or SECTIONS[e.section].title)
    local row = window.describe(e)
    local text = table.concat(row, "\n")
    v.text:SetText(text .. "\n\n" .. (e.value > 0 and ("A vendor pays " .. ns.Money(e.value)) or "No vendor value."))
    local sell = ns.MerchantOpen() and e.value > 0
    v.act:SetText(sell and "Sell" or "Delete")
    v.act:SetEnabled(e.snapshot ~= nil and not ns.IsDeleting() and not ns.IsIndexing())
    v.place:SetText(onePos .. " of " .. #entries)
    window.link.url = ns.WowheadURL(e.itemID)
    window.link:SetText(window.link.url)
end

function ns.RefreshCleanup()
    if not (window and window:IsShown()) then return end
    if window.want and window.want.GenerateMenu then window.want:GenerateMenu() end
    entries = ns.CleanUpList()
    local fresh = {}
    for _, e in ipairs(entries) do
        e.snapshot = ns.VendorSnapshot and ns.VendorSnapshot(e, true)
        local k = Key(e)
        if e.snapshot and Skipped(e) then
            fresh[k] = nil
        elseif e.snapshot and checked[k] ~= nil then
            fresh[k] = true
        elseif e.snapshot and e.section == 1 and e.confidence == "high" and not window.touched then
            fresh[k] = true   -- (only the sure ones are ticked at first)
        end
    end
    checked = fresh
    -- in the levels with lists, what you skipped stands at the foot
    if ns.Full() then
        local stay, left = {}, {}
        for _, e in ipairs(entries) do table.insert(Skipped(e) and left or stay, e) end
        for _, e in ipairs(left) do table.insert(stay, e) end
        entries = stay
    end
    local function SectionOf(e) return ns.Full() and Skipped(e) and 4 or e.section end
    -- a section header, its rows under it
    local frames, counts, nHeader, nRow, section = {}, {}, 0, 0, nil
    for _, e in ipairs(entries) do counts[SectionOf(e)] = (counts[SectionOf(e)] or 0) + 1 end
    for _, e in ipairs(entries) do
        if SectionOf(e) ~= section then
            section = SectionOf(e)
            nHeader = nHeader + 1
            local h = window.headers:Get(nHeader)
            h:Set(SECTIONS[section].title, counts[section], SECTIONS[section].icon)
            table.insert(frames, h)
        end
        nRow = nRow + 1
        local row = window.rows:Get(nRow)
        Fill(row, e)
        table.insert(frames, row)
    end
    window.headers:HideFrom(nHeader + 1)
    window.rows:HideFrom(nRow + 1)
    ns.UI.Stack(window.content, frames)
    window.empty:SetShown(#entries == 0)
    window.empty:SetText((ns.env.hasDatabase()
        and "Nothing to throw away: you have the free slots you want."
        or "Nothing to throw away: you have the free slots you want. (Install Questie for a much better list.)"))
    local view = View()
    if view then
        for name, b in pairs(window.views) do b:SetChecked(name == view) end
        window.scroll:SetShown(view == "all")
        window.value:SetShown(view == "all")
        SetTall(view == "one")
        if view == "one" then
            FillOne()
        elseif type(rawget(window, "oneView")) == "table" then
            window.oneView:Hide()
        end
    end
    UpdateButton()
end

local function CreateWindow()
    local f = ns.UI.Window("BagBuddyCleanupWindow", "Bag Buddy - Clean Up", 560, 600)
    ns.UI.Page(f, { columns = true })
    window = f
    f.pocketEpoch = 0
    f.describe = Describe
    f.rows = ns.UI.Pool(Row)
    f.headers = ns.UI.Pool(function() return ns.UI.SectionHeader(f.content) end)

    f.summary = ns.UI.Text(f.toolbar, "GameFontHighlight")
    f.summary:SetPoint("LEFT", 6, 0)
    -- how many free slots you want: the cheapest things fill the list up to it
    local function WantText(n) return n == 1 and "Want 1 free slot" or ("Want " .. n .. " free slots") end
    f.want = ns.UI.Dropdown(f.toolbar, 170, function(_, root)
        for _, n in ipairs(ns.WANT_FREE) do
            root:CreateRadio(WantText(n), function() return (ns.db.wantFree or 10) == n end, function()
                ns.db.wantFree = n
                ns.RefreshCleanup()
            end)
        end
    end, function() return WantText(ns.db.wantFree or 10) end)
    if f.want then
        f.want:SetPoint("RIGHT", -4, 0)
        ns.UI.Tooltip(f.want, { "Free bag slots you want",
            "When the items above don't free that many, Clean Up lists your cheapest things too." })
    end

    -- the columns: with lists, the choice of view; in Make Room tick all and the item. Then what a vendor pays
    if ns.Full() then
        local label = ns.UI.Text(f.columns, "GameFontNormal")
        label:SetPoint("LEFT", 2, 0)
        label:SetText("Review:")
        local function Pick(view)
            ns.db.pageView = ns.db.pageView or {}
            ns.db.pageView.cleanup = view
            ns.RefreshCleanup()
        end
        f.views = { all = ns.UI.ViewChoice(f.columns, "List", function() Pick("all") end),
            one = ns.UI.ViewChoice(f.columns, "Detail", function() Pick("one") end) }
        f.views.all:SetPoint("LEFT", label, "RIGHT", 12, 0)
        f.views.one:SetPoint("LEFT", f.views.all.words, "RIGHT", 18, 0)
        f.value = ns.UI.Text(f.columns, "GameFontNormalSmall")
        f.value:SetPoint("RIGHT", f.columns, "LEFT", f.listWidth - 58, 0)
        f.value:SetText("Vendor value")
    end
    if not ns.Full() then
        f.all = ns.UI.Checkbox(f.columns)
        f.all:SetPoint("LEFT", 0, 0)
        f.all:SetScale(0.85)
        f.all:SetScript("OnClick", function(self)
            checked = {}
            if self:GetChecked() then
                for _, e in ipairs(entries) do
                    if e.snapshot then
                        checked[Key(e)] = true
                        Remembered()[e.itemID] = nil
                    end
                end
            end
            f.touched = true
            ns.RefreshCleanup()
        end)
        ns.UI.Tooltip(f.all, { "Select all" })
        ns.UI.ColumnTitle(f, "Item", 78, "LEFT")
        ns.UI.ColumnTitle(f, "Vendor value", f.listWidth - 70, "RIGHT")
    end

    local copy = (IsMacClient and IsMacClient()) and "Cmd+C" or "Ctrl+C"
    f.sell = ns.UI.Button(f.footer, "Sell", 90, 22)
    f.sell:SetPoint("RIGHT", 0, 0)
    f.delete = ns.UI.Button(f.footer, DELETE or "Delete", 90, 22)
    f.delete:SetPoint("RIGHT", 0, 0)
    -- the link box fills the footer up to the buttons (UpdateButton anchors its right edge)
    f.link = ns.UI.CopyBox(f.footer, 250, "Hover an item, then " .. copy .. " copies its Wowhead link")
    f.link:SetPoint("LEFT", 6, 0)
    f.sell:SetScript("OnClick", function()
        local sell = ns.CleanUpSplit(CheckedEntries(), ns.MerchantOpen())
        if #sell == 0 then return end
        if ns.RequestVendorSale then ns.RequestVendorSale(sell) end
    end)
    ns.UI.Tooltip(f.delete, function(tip)
        local e = agreed and agreed[1]
        local _, selected = ns.CleanUpSplit(CheckedEntries(), ns.MerchantOpen())
        if not e and #selected < 2 then return false end
        tip:SetText(e and "Delete next" or "Delete", 1, 1, 1)
        if e then tip:AddLine(e.link) end
        tip:AddLine("The game deletes one item for each click." .. (e and "" or " You are asked once for all of them."), 1, 0.82, 0, true)
    end)
    f.delete:SetScript("OnClick", function()
        if agreed and #agreed > 0 then return ns.DeleteNext() end
        local _, selected = ns.CleanUpSplit(CheckedEntries(), ns.MerchantOpen())
        local delete, loss = {}, 0
        for _, e in ipairs(selected) do
            if e.snapshot and ns.VendorMatches(e.snapshot) then
                table.insert(delete, e.snapshot)
                loss = loss + (e.snapshot.value or 0)
            else
                ns.Print("an item changed or is protected; it was not selected for deletion.")
            end
        end
        if #delete == 0 then return end
        ns.ConfirmCleanupDeletion(delete, loss)
    end)

    f:SetScript("OnShow", function() f.touched = false; ns.RefreshCleanup() end)
    f:SetScript("OnHide", function()
        f.pocketEpoch = (f.pocketEpoch or 0) + 1
        f.link:ClearFocus()
        confirmation = nil
        skippedNow, oneKey, onePos = {}, nil, 1
        StopCleanupActions()
        EndAgreed()
    end)
    f:RegisterEvent("BAG_UPDATE_DELAYED")
    f:RegisterEvent("MERCHANT_SHOW")
    f:RegisterEvent("MERCHANT_CLOSED")
    f:SetScript("OnEvent", function() ns.RefreshCleanup() end)
    return f
end

StaticPopupDialogs["BAGBUDDY_DELETE"] = {
    text = "%s",
    button1 = DELETE or "Delete",
    button2 = CANCEL or "Cancel",
    timeout = 0,
    whileDead = false,
    hideOnEscape = true,
    OnAccept = AcceptDeletion,
    OnCancel = CancelDeletion,
    OnHide = CancelDeletion,
}

function ns.OpenCleanup()
    if not window then
        local ok, result = pcall(CreateWindow)
        if not ok then
            window = nil
            ns.Print("could not build the window: " .. tostring(result))
            return
        end
    end
    if window:IsShown() then
        ns.RefreshCleanup()
    else
        window:Show()
    end
end

-- the minimap button, the bag button, the widget and /bab: Clean Up opens, a second call closes it
function ns.ToggleCleanup()
    if window and window:IsShown() then
        window:Hide()
    else
        ns.OpenCleanup()
    end
end

ns.On("itemsChanged", function() ns.RefreshCleanup() end)
ns.On("rulesChanged", function() ns.RefreshCleanup() end)
ns.On("placesChanged", function() ns.RefreshCleanup() end)
