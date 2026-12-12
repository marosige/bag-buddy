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
function ns.ItemSource(itemID)
    local db = QuestieDB()
    if not db then return nil end
    local function List(key, query, verb)
        local ids = Query(itemID, key)
        if type(ids) ~= "table" then return nil end
        local labels, total = {}, 0
        for _, id in pairs(ids) do
            total = total + 1
            if #labels < 2 then
                local label = EntityLabel(db, query, id)
                if label then table.insert(labels, label) end
            end
        end
        if #labels == 0 then return nil end
        local text = verb .. " " .. table.concat(labels, ", ")
        if total > #labels then text = text .. " +" .. (total - #labels) .. " more" end
        return text
    end
    return List("npcDrops", db.QueryNPCSingle, "Dropped by")
        or List("objectDrops", db.QueryObjectSingle, "Found in")
        or List("vendors", db.QueryNPCSingle, "Sold by")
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
        return { confidence = "high", reason = "Done: " .. QuestLabel(env, done[1]) }
    elseif #done > 0 then
        return { confidence = "medium", reason = "Done: " .. QuestLabel(env, done[1]) .. " (other quests with it are not)" }
    elseif #pending > 0 and it.isQuest then
        -- a quest item of a quest that is not in your log (abandoned): useless until you take it again
        return { confidence = Sure(env), reason = "Leftover: " .. QuestLabel(env, pending[1]) .. " is not in your log" }
    elseif #pending > 0 then
        return { confidence = "low", reason = "Not in your log: " .. QuestLabel(env, pending[1]) }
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
    local keep = ns.db and ns.db.keep or {}
    for bag = 0, (NUM_BAG_SLOTS or 4) do
        for slot = 1, (C_Container.GetContainerNumSlots(bag) or 0) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            local note = info and info.itemID and ns.NOTES and ns.NOTES[info.itemID]
            if info and info.itemID and not ns.IsLocked(bag, slot) and not keep[info.itemID]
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
            table.insert(list, {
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
    ns.Print("  vendor price: " .. ((price and price > 0) and GetCoinTextureString(price) or "none (it can't be sold)"))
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
local queue, deleted = nil, 0

local function DeleteStep()
    if not queue then return end
    local e = table.remove(queue, 1)
    if not e then
        deleter:SetScript("OnUpdate", nil)
        ns.Print(string.format("deleted %d item%s.", deleted, deleted == 1 and "" or "s"))
        queue = nil
        ns.RefreshCleanup()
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

function ns.DeleteEntries(entries)
    if queue or #entries == 0 then return end
    if InCombatLockdown() then
        ns.Print("you can't do this in combat.")
        return
    end
    queue, deleted = {}, 0
    for _, e in ipairs(entries) do table.insert(queue, e) end
    local acc = 0
    deleter:SetScript("OnUpdate", function(self, elapsed)
        acc = acc + elapsed
        if acc < 0.25 then return end
        acc = 0
        DeleteStep()
    end)
end

---------------------------------------------------------------------------
-- The review window
---------------------------------------------------------------------------

local ROW_H, ROWS_SHOWN = 66, 9
local INTRO = "Items you most likely don't need any more. Hover one to read it. Deleting is for good: an item with a vendor value can be sold instead."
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

local function Row(i)
    if rows[i] then return rows[i] end
    local row = CreateFrame("Frame", nil, window.content)
    row:SetSize(window.content:GetWidth(), ROW_H)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)

    local check = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
    check:SetSize(26, 26)
    check:SetPoint("LEFT", 2, 0)
    check:SetScript("OnClick", function(self)
        local e = row.entry
        if e then checked[Key(e)] = self:GetChecked() and true or nil end
        UpdateButton()
    end)
    row.check = check

    local icon = CreateFrame("Button", nil, row)
    icon:SetSize(32, 32)
    icon:SetPoint("LEFT", check, "RIGHT", 4, 0)
    icon.tex = icon:CreateTexture(nil, "ARTWORK")
    icon.tex:SetAllPoints()
    icon:SetScript("OnEnter", function(self)
        local e = row.entry
        if not e then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetBagItem(e.bag, e.slot)
        GameTooltip:Show()
    end)
    icon:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row.icon = icon

    row.price = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.price:SetPoint("TOPRIGHT", row, "TOPRIGHT", -4, -4)
    row.price:SetJustifyH("RIGHT")
    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.name:SetPoint("TOPLEFT", icon, "TOPRIGHT", 8, -2)
    row.name:SetPoint("RIGHT", row.price, "LEFT", -6, 0)
    row.name:SetJustifyH("LEFT")
    -- "?": the item's Wowhead page (with the comments) as a link to copy
    local help = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    help:SetSize(22, 20)
    help:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -2, 2)
    help:SetText("?")
    help:SetScript("OnClick", function()
        local e = row.entry
        if e then StaticPopup_Show("BAGBUDDY_LINK", nil, nil, "https://www.wowhead.com/classic/item=" .. e.itemID) end
    end)
    row.help = help

    -- "Keep": this item stays out of the list from now on
    local keepBtn = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    keepBtn:SetSize(46, 20)
    keepBtn:SetPoint("RIGHT", help, "LEFT", -2, 0)
    keepBtn:SetText("Keep")
    keepBtn:SetScript("OnClick", function()
        local e = row.entry
        if e then
            ns.db.keep[e.itemID] = true
            ns.RefreshCleanup()
        end
    end)
    row.keepBtn = keepBtn

    row.reason = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.reason:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -2)
    row.reason:SetPoint("RIGHT", keepBtn, "LEFT", -4, 0)
    row.reason:SetMaxLines(2)
    row.reason:SetJustifyH("LEFT")

    row.source = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    -- under the reason, wherever it ends (the reason may take two lines)
    row.source:SetPoint("TOPLEFT", row.reason, "BOTTOMLEFT", 0, -3)
    row.source:SetPoint("RIGHT", row, "RIGHT", -4, 0)
    row.source:SetJustifyH("LEFT")
    row.source:SetWordWrap(false)

    rows[i] = row
    return row
end

local COLOR = { high = "|cff40c040", medium = "|cffffd100", low = "|cffa0a0a0" }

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
    for i, e in ipairs(entries) do
        local row = Row(i)
        row.entry = e
        row.icon.tex:SetTexture(e.icon)
        row.name:SetText(e.link or ("item " .. e.itemID))
        row.reason:SetText(COLOR[e.confidence] .. e.confidence:gsub("^%l", string.upper) .. "|r  " .. e.reason)
        row.source:SetText(e.note and ("|cffffd100" .. e.note .. "|r") or e.source or "")
        row.price:SetText(e.sell > 0 and GetCoinTextureString(e.sell) or "|cff808080no vendor value|r")
        row.check:SetChecked(checked[Key(e)] and true or false)
        row:Show()
    end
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
    local f
    for _, template in ipairs({ "PortraitFrameTemplate", "ButtonFrameTemplate", "BasicFrameTemplateWithInset" }) do
        local ok, frame = pcall(CreateFrame, "Frame", "BagBuddyCleanupWindow", UIParent, template)
        if ok and frame then f = frame break end
    end
    assert(f, "no window template")
    if ButtonFrameTemplate_HidePortrait then pcall(ButtonFrameTemplate_HidePortrait, f) end
    f:SetSize(500, 500)
    f:SetPoint("CENTER")
    f:SetFrameStrata("HIGH")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    if f.SetTitle then f:SetTitle("Unneeded items") elseif f.TitleText then f.TitleText:SetText("Unneeded items") end
    table.insert(UISpecialFrames, "BagBuddyCleanupWindow")

    local intro = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    intro:SetPoint("TOPLEFT", 16, -34)
    intro:SetPoint("RIGHT", f, "RIGHT", -16, 0)
    intro:SetJustifyH("LEFT")
    intro:SetText(INTRO)
    f.intro = intro

    local scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 14, -92)
    scroll:SetPoint("BOTTOMRIGHT", -34, 52)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(440, 1)
    scroll:SetScrollChild(content)
    f.content = content

    f.empty = f:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    f.empty:SetPoint("CENTER", scroll, "CENTER", 0, 0)

    local del = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    del:SetSize(190, 26)
    del:SetPoint("BOTTOM", 0, 16)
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
    all:SetSize(86, 22)
    all:SetPoint("BOTTOMLEFT", 16, 18)
    all:SetText("Select all")
    all:SetScript("OnClick", function() SelectAll(true) end)
    local none = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    none:SetSize(86, 22)
    none:SetPoint("BOTTOMRIGHT", -16, 18)
    none:SetText("Select none")
    none:SetScript("OnClick", function() SelectAll(false) end)

    f:SetScript("OnShow", function() f.touched = false; ns.RefreshCleanup() end)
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

-- the link goes into an edit box (the game cannot copy to the clipboard on its own): Ctrl+C
StaticPopupDialogs["BAGBUDDY_LINK"] = {
    text = "Press Ctrl+C to copy the link, then paste it into your browser.",
    button1 = OKAY or "OK",
    hasEditBox = true,
    editBoxWidth = 320,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    OnShow = function(self, data)
        local box = self.GetEditBox and self:GetEditBox() or self.editBox or self.EditBox
        if box then
            box:SetText(data or "")
            box:HighlightText()
            box:SetFocus()
        end
    end,
    EditBoxOnEscapePressed = function(self) self:GetParent():Hide() end,
    EditBoxOnEnterPressed = function(self) self:GetParent():Hide() end,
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

-- /bab forget: the items you told "Keep" show up again
function ns.ForgetKept()
    local n = 0
    for _ in pairs(ns.db.keep) do n = n + 1 end
    wipe(ns.db.keep)
    ns.Print(string.format("%d kept item%s will show up in the review again.", n, n == 1 and "" or "s"))
    ns.RefreshCleanup()
end
