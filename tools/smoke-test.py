#!/usr/bin/env python3
"""Smoke test for Bag Buddy's sorter: runs the real Lua files against a mock of the WoW bag API.

    python3 tools/smoke-test.py [seed]    (needs the `lupa` package)

The mock bags behave like the game: picking up and putting down swaps or merges stacks, the
cursor holds one stack. Checks: locked slots untouched, nothing lost, stacks merged, order right.
"""
import os, random, sys
from lupa import LuaRuntime

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

LUA_MOCK = r'''
local MAXSTACK = {}
ITEMS = {}      -- itemID -> {name, class, sub, quality, stack}
BAGS = {}       -- BAGS[bag][slot] = {itemID, count} or nil
SIZES = { [0] = 16, [1] = 12, [2] = 8, [3] = 0, [4] = 0 }
local cursor = nil   -- {itemID, count, bag, slot}
local now = 0
function GetTime() return now end
function AdvanceTime(dt) now = now + dt end
NUM_BAG_SLOTS = 4
Enum = { BagSlotFlags = { DisableAutoSort = 1, ClassEquipment = 2, ClassConsumables = 4, ClassProfessionGoods = 8, ClassJunk = 16, ClassQuestItems = 32, ClassReagents = 64 } }
BAGFLAGS = {}   -- BAGFLAGS[bag] = flag
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) PRINTED[#PRINTED + 1] = m end }
PRINTED = {}
SlashCmdList = {}
StaticPopupDialogs = {}
UISpecialFrames = {}
WOW_PROJECT_CAMELOT = nil
function InCombatLockdown() return false end
function UnitName() return "Tester" end
function UnitClass() return "Druid", "DRUID" end
function UnitLevel() return 30 end
ALL_FRAMES = {}
function GetRealmName() return "Realm" end
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
function hooksecurefunc() end
function CursorHasItem() return cursor ~= nil end
function ClearCursor()
    if cursor then
        BAGS[cursor.bag][cursor.slot] = { itemID = cursor.itemID, count = cursor.count }
        cursor = nil
    end
end
C_Timer = { After = function(_, f) end }
C_Texture = { GetAtlasInfo = function() return nil end }
EVENT_FRAMES = {}
function CreateFrame()
    local f = { scripts = {}, events = {} }
    ALL_FRAMES[#ALL_FRAMES + 1] = f
    setmetatable(f, { __index = function(t, k)
        if k == "SetScript" then return function(self, n, fn) self.scripts[n] = fn end end
        if k == "RegisterEvent" then return function(self, e) self.events[e] = true; EVENT_FRAMES[#EVENT_FRAMES + 1] = self end end
        return function() return f end
    end })
    return f
end
BAG_CHANGED = false
C_Container = {
    GetContainerNumSlots = function(bag) return SIZES[bag] or 0 end,
    GetContainerNumFreeSlots = function(bag) return 0, 0 end,
    GetBackpackAutosortDisabled = function() return false end,
    GetBagSlotFlag = function(bag, flag) return BAGFLAGS[bag] == flag end,
    GetContainerItemQuestInfo = function(bag, slot) return { isQuestItem = false } end,
    GetContainerItemInfo = function(bag, slot)
        local it = BAGS[bag] and BAGS[bag][slot]
        if not it then return nil end
        local d = ITEMS[it.itemID]
        return { itemID = it.itemID, stackCount = it.count, quality = d.quality, hyperlink = "item:" .. it.itemID, isLocked = false }
    end,
    PickupContainerItem = function(bag, slot)
        BAG_CHANGED = true
        local here = BAGS[bag][slot]
        if not cursor then
            if here then
                BAGS[bag][slot] = nil
                cursor = { itemID = here.itemID, count = here.count, bag = bag, slot = slot }
            end
            return
        end
        if not here then
            BAGS[bag][slot] = { itemID = cursor.itemID, count = cursor.count }
            cursor = nil
        elseif here.itemID == cursor.itemID and ITEMS[here.itemID].stack > 1 then
            local room = ITEMS[here.itemID].stack - here.count
            local moved = math.min(room, cursor.count)
            here.count = here.count + moved
            cursor.count = cursor.count - moved
            if cursor.count == 0 then cursor = nil end
        else
            BAGS[bag][slot] = { itemID = cursor.itemID, count = cursor.count }
            cursor = { itemID = here.itemID, count = here.count, bag = bag, slot = slot }
        end
    end,
    SortBags = function() ORIGINAL_SORT_CALLED = true end,
}
C_Item = {
    GetItemInfoInstant = function(id) local d = ITEMS[id]; return id, "", "", "", 0, d.class, d.sub end,
    GetItemInfo = function(x)
        local id = type(x) == "string" and tonumber(x:match("item:(%d+)")) or x
        local d = ITEMS[id]
        return d.name, x, d.quality, d.ilvl or 1, 1, "", "", d.stack, "", 0, 10
    end,
}
function ItemSnapshot()
    local out = {}
    for bag = 0, 4 do
        for slot = 1, SIZES[bag] do
            local it = BAGS[bag][slot]
            out[#out + 1] = it and (it.itemID .. ":" .. it.count) or "-"
        end
    end
    return out
end
'''

def main():
    lua = LuaRuntime(unpack_returned_tuples=True)
    lua.execute(LUA_MOCK)
    g = lua.globals()
    random.seed(int(sys.argv[1]) if len(sys.argv) > 1 else 7)

    # item database
    pool = []
    for i in range(1, 26):
        stack = random.choice([1, 1, 5, 20])
        pool.append((i, f"Item{random.randint(0, 99):02d}", random.choice([0, 2, 4, 7, 12, 15, 0, 9]),
                     random.randint(0, 3), random.choice([0, 1, 2, 3]), stack))
    for (i, name, cls, sub, q, stack) in pool:
        g.ITEMS[i] = lua.table(name=name, **{"class": cls}, sub=sub, quality=q, stack=stack)

    sizes = {0: 16, 1: 12, 2: 8, 3: 0, 4: 0}
    for bag in range(0, 5):
        g.BAGS[bag] = lua.table()
    placed = {}
    for bag, size in sizes.items():
        for slot in range(1, size + 1):
            if random.random() < 0.7:
                i, name, cls, sub, q, stack = random.choice(pool)
                count = 1 if stack == 1 else random.randint(1, stack)
                g.BAGS[bag][slot] = lua.table(itemID=i, count=count)

    # shared addon table, like the game passes it
    ns = lua.table()
    loader = lua.eval("function(path, ns) local fn = assert(loadfile(path)); return fn('BagBuddy', ns) end")
    for f in ("BagBuddy.lua", "Locks.lua", "SortOrder.lua", "Loadout.lua", "Sort.lua", "Notes.lua", "Cleanup.lua", "MakeRoom.lua", "BankDeposit.lua", "Haul.lua"):
        loader(os.path.join(ROOT, f), ns)

    # fire ADDON_LOADED on the frame BagBuddy.lua made
    for fr in list(g.EVENT_FRAMES.values()):
        if fr.events["ADDON_LOADED"]:
            fr.scripts["OnEvent"](fr, "ADDON_LOADED", "BagBuddy")
    g.BagBuddyDB.showLocks = True

    g.BAGFLAGS[2] = 32   # bag 2 is assigned to quest items
    # lock a few slots: one with an item, one empty
    locks = ["0:1", "0:2", "1:5", "2:3"]
    g.BagBuddyDB.pins["Tester-Realm"] = lua.table()
    pins = g.BagBuddyDB.pins["Tester-Realm"]
    for k in locks:
        b, s = map(int, k.split(":"))
        it = g.BAGS[b][s]
        pins[k] = it.itemID if it else 0

    def snap():
        return list(g.ItemSnapshot().values())

    before = snap()
    def total(sn):
        t = {}
        for e in sn:
            if e != "-":
                i, c = e.split(":"); t[i] = t.get(i, 0) + int(c)
        return t
    locked_before = {k: (g.BAGS[int(k.split(":")[0])][int(k.split(":")[1])] and
                         (g.BAGS[int(k.split(":")[0])][int(k.split(":")[1])].itemID,
                          g.BAGS[int(k.split(":")[0])][int(k.split(":")[1])].count)) for k in locks}

    # wrapped SortBags must take over when locks exist
    g.ORIGINAL_SORT_CALLED = False
    g.C_Container.SortBags()
    assert not g.ORIGINAL_SORT_CALLED, "SortBags should be ours when slots are locked"

    # drive it like the game would: frames, server answer after every change
    drv = [f for f in g.EVENT_FRAMES.values() if f.events["BAG_UPDATE_DELAYED"]][0]
    steps = 0
    while "OnUpdate" in drv.scripts and drv.scripts["OnUpdate"] is not None and steps < 5000:
        g.AdvanceTime(0.1)
        drv.scripts["OnUpdate"](drv, 0.1)
        if g.BAG_CHANGED:
            g.BAG_CHANGED = False
            drv.scripts["OnEvent"](drv, "BAG_UPDATE_DELAYED")
        steps += 1
    assert steps < 5000, "sort never finished"

    after = snap()
    assert total(before) == total(after), "items were lost or created"
    for k in locks:
        b, s = map(int, k.split(":"))
        it = g.BAGS[b][s]
        now = (it.itemID, it.count) if it else None
        assert now == locked_before[k], f"locked slot {k} changed: {locked_before[k]} -> {now}"

    # unlocked slots: merged and ordered
    seq = []
    for bag in range(0, 5):
        for slot in range(1, sizes[bag] + 1):
            if f"{bag}:{slot}" in locks:
                continue
            it = g.BAGS[bag][slot]
            seq.append(None if not it else (it.itemID, it.count))
    items = [e for e in seq if e]
    # assigned bag: quest items (class 12) go into bag 2 first, other items only when the rest is full
    quest_total = sum(1 for e in items if g.ITEMS[e[0]]["class"] == 12)
    bag2 = [g.BAGS[2][s] for s in range(1, sizes[2] + 1) if f"2:{s}" not in locks]
    bag2_free = len(bag2)
    bag2_quest = sum(1 for it in bag2 if it and g.ITEMS[it.itemID]["class"] == 12)
    assert bag2_quest == min(quest_total, bag2_free), f"quest items not in the assigned bag: {bag2_quest}/{min(quest_total, bag2_free)}"
    others_empty = any(e is None for e in seq)
    bag2_other = sum(1 for it in bag2 if it and g.ITEMS[it.itemID]["class"] != 12)
    assert not (bag2_other and others_empty), "ordinary items in the assigned bag while room is left elsewhere"
    # at most one partial stack per item
    partial = {}
    for e in seq:
        if e and g.ITEMS[e[0]].stack > e[1]:
            partial[e[0]] = partial.get(e[0], 0) + 1
    assert all(v <= 1 for v in partial.values()), f"partial stacks not merged: {partial}"
    # order: same comparator as Sort.lua (the mock's items have no item level or worn slot)
    CLASS_ORDER = {0: 1, 2: 2, 4: 3, 3: 4, 7: 5, 6: 6, 11: 7, 9: 8, 1: 9, 5: 10, 12: 11, 13: 12, 15: 13}
    def key(e):
        d = g.ITEMS[e[0]]
        return (CLASS_ORDER.get(d["class"], 50), -d.sub, -(d.quality if d.quality >= 3 else 0), -e[0], -e[1])
    def junk(e):
        return g.ITEMS[e[0]].quality == 0
    quest, rest = [], []
    for bag in range(0, 5):
        for slot in range(1, sizes[bag] + 1):
            if f"{bag}:{slot}" in locks: continue
            it = g.BAGS[bag][slot]
            if not it: continue
            e = (it.itemID, it.count)
            if bag != 2:
                rest.append(e)
            elif g.ITEMS[it.itemID]["class"] == 12:
                quest.append(e)
    assert quest == sorted(quest, key=lambda e: (junk(e), key(e))), "assigned bag not in order"
    # everything in order, junk last and backwards from the end (as the game does it)
    good = sorted([e for e in rest if not junk(e)], key=key)
    bad = sorted([e for e in rest if junk(e)], key=key, reverse=True)
    assert rest == good + bad, "not in order"
    # --- Cleanup.lua: the verdict on one item
    def env(start=None, related=(), done=(), on=(), names=None, log=None, db=True):
        return lua.table(
            hasDatabase=lambda: db,
            logMention=lambda n, i=None: (log or {}).get(n),
            startQuest=lambda i: start,
            relatedQuests=lambda i: lua.table_from(list(related)) if related else None,
            isCompleted=lambda q: q in done,
            isOnQuest=lambda q: q in on,
            questName=lambda q: (names or {}).get(q),
        )
    def judge(item, e):
        r = ns.JudgeItem(lua.table(**item), e)
        if isinstance(r, tuple): r = r[0]   # (nil, why it is kept)
        return (r.confidence, r.reason) if r else None
    base = dict(itemID=1, isQuest=True)
    assert judge(dict(base, isActive=True), env()) is None, "active quest item must stay"
    assert judge(base, env(related=[10], done=[10], names={10: "Old Letter"}))[0] == "high"
    assert "Old Letter" in judge(base, env(related=[10], done=[10], names={10: "Old Letter"}))[1]
    assert judge(base, env(related=[10, 11], done=[10]))[0] == "medium"
    assert judge(base, env(related=[11]))[0] == "high", "quest item of a quest not in the log: leftover"
    assert judge(dict(itemID=1, isQuest=False), env(related=[11]))[0] == "low"
    assert judge(base, env(related=[11], db=False))[0] == "medium", "without the database: medium"
    assert judge(base, env(related=[11], on=[11])) is None, "its quest is in the log: keep"
    assert judge(base, env(related=[10], done=[10], on=[10])) is None, "quest in the log: keep"
    assert judge(base, env(start=0))[0] == "medium", "Questie says 0 = no quest"
    assert judge(base, env(start=12)) is None, "starts a quest you have not done: keep"
    assert judge(base, env(start=12, done=[12]))[0] == "high"
    assert judge(dict(base, questID=13), env()) is None, "its quest is not done: keep"
    assert judge(dict(base, name="Bloodscalp Tusk"), env(log={"Bloodscalp Tusk": "Hunt for Yenniku"})) is None, "named in a quest of the log: keep"
    assert judge(dict(base, name="Other"), env(log={"Bloodscalp Tusk": "Hunt for Yenniku"}))[0] == "medium"
    assert judge(base, env())[0] == "medium", "quest item with no known quest: medium"
    assert judge(dict(itemID=1, isQuest=False), env()) is None, "not a quest item at all"
    print("ok: cleanup verdicts")

    # reverse index: Questie's quest data says quest 1136 needs item 5838, the item data says nothing
    g.debugprofilestop = lua.eval("function() return os.clock() * 1000 end")
    g.QuestieLoader = lua.eval("""{ ImportModule = function(self, name) return {
        QuestPointers = { [5] = true, [1136] = true, [7] = true },
        QueryItemSingle = function(id, key) return nil end,
        QueryQuestSingle = function(q, key)
            if q == 1136 and key == "objectives" then return { nil, nil, { { 5838, "Kodo Skin Scroll" } } } end
            if q == 7 and key == "requiredSourceItems" then return { 999 } end
            return nil
        end } end }""")
    ns.IndexItems(lua.table_from([5838, 999]))
    assert ns.IsIndexing(), "scan should start"
    n = 0
    while ns.StepIndex(5) and n < 1000: n += 1
    assert not ns.IsIndexing(), "scan should finish"
    rel = list(ns.env.relatedQuests(5838).values())
    assert rel == [1136], rel
    assert list(ns.env.relatedQuests(999).values()) == [7]
    g.QuestieLoader = None
    print("ok: quest index")

    # where an item comes from
    g.C_Map = lua.eval("{ GetAreaInfo = function(id) if id == 2 then return 'Alterac Mountains' end end }")
    g.QuestieLoader = lua.eval("""{ ImportModule = function(self, name) return {
        QueryItemSingle = function(id, key)
            if id == 3711 and key == "npcDrops" then return { 2415 } end
            if id == 1 and key == "npcDrops" then return { 10, 11, 12 } end
            return nil
        end,
        QueryNPCSingle = function(id, key)
            if id == 2415 then return key == "name" and "Warden Belamoore" or 2 end
            if key == "name" then return "Mob" .. id end
            return nil
        end } end }""")
    assert ns.ItemSource(3711) == "Dropped by Warden Belamoore (Alterac Mountains)", ns.ItemSource(3711)
    assert ns.ItemSource(1) is None, ns.ItemSource(1)   # three droppers: too many to list
    assert ns.ItemSource(2) is None
    g.QuestieLoader = None
    print("ok: item source")

    # money text (the client's own formatter is not used)
    plain = lambda s: __import__("re").sub(r"\|T.*?UI-(\w+)Icon.*?\|t", r"\1", s)
    assert plain(ns.Money(12345)) == "1Gold 23Silver 45Copper", plain(ns.Money(12345))
    assert plain(ns.Money(500)) == "5Silver" and plain(ns.Money(0)) == "0Copper"
    print("ok: money text")

    # the review list: notes and "Keep" (quest-class items; the mock has none of class 12 by default)
    victim = next(i for (i, name, cls, sub, q, stack) in pool
                  if any(g.BAGS[b][s] and g.BAGS[b][s].itemID == i for b in range(5) for s in range(1, sizes[b] + 1) if g.BAGS[b][s]))
    g.ITEMS[victim]["class"] = 12
    for b in range(5):
        for s in range(1, sizes[b] + 1):
            pass
    found = lambda: [e for e in ns.FindUnneeded().values() if e.itemID == victim]
    assert found(), "a class 12 item with no known quest is listed"
    assert found()[0].confidence == "medium"
    ns.NOTES[victim] = lua.table(verdict="junk", note="Worthless: test")
    assert found()[0].confidence == "high" and "Worthless" in found()[0].reason
    ns.NOTES[victim] = lua.table(note="Only a note")
    assert found()[0].note == "Only a note"
    ns.NOTES[victim] = lua.table(verdict="keep", note="x")
    assert not found(), "keep verdict: never listed"
    ns.NOTES[victim] = None
    g.BagBuddyDB.keep[victim] = True
    assert not found(), "kept by the user: not listed"
    ns.ForgetKept()
    assert found(), "forgotten: listed again"
    print("ok: notes and keep list")

    # --- MakeRoom.lua: what to drop first
    ctx = lua.table(level=40)
    def room(**kw):
        it = dict(itemID=100, count=1, quality=1, sell=10, classID=7, equipLoc="", ilvl=None, minLevel=0, equippedIlvl=None)
        it.update(kw)
        r = ns.JudgeRoom(lua.table(**it), ctx)
        return r.tier if r else None
    assert room(quality=0, sell=0) == 1, "grey is junk even with no value"
    assert room(quality=0, classID=12) is None, "quest items are never listed"
    assert room(classID=12) is None and room(classID=13) is None and room(classID=5) is None
    assert room(itemID=6948, classID=15) is None, "Hearthstone"
    assert room(classID=15) is None, "misc items (mounts, pets ...) stay"
    assert room(quality=4) is None, "epics stay"
    assert room(sell=0) is None, "no vendor value: worth unknown"
    assert room(classID=4, equipLoc="INVTYPE_CHEST", ilvl=20, equippedIlvl=31) == 4, "worse than worn"
    assert room(classID=4, equipLoc="INVTYPE_CHEST", ilvl=31, equippedIlvl=31) == 4
    assert room(classID=4, equipLoc="INVTYPE_CHEST", ilvl=40, equippedIlvl=31) == 6, "maybe an upgrade: last"
    assert room(classID=4, equipLoc="INVTYPE_CHEST", ilvl=10) == 6, "empty slot: maybe an upgrade"
    assert room(classID=4, equipLoc="INVTYPE_CHEST", ilvl=40, equippedIlvl=31, unusable="Plate") == 3, "can't wear it: early"
    assert room(classID=7, unusable="Plate") == 5, "only gear is judged by the red tooltip"
    assert room(classID=0, minLevel=5) == 2, "outdated food: before unusable gear"
    assert room(classID=0, minLevel=30) == 5, "level 30 food at level 40 is still fine"
    assert room(classID=7) == 5
    # the order: a 5c single goes before 20 x 3c (the stack is worth more per slot)
    def entry(tier, value, ilvl=None, bag=0, slot=1):
        return lua.table(tier=tier, value=value, ilvl=ilvl, bag=bag, slot=slot)
    single, stack, junk, upg = entry(5, 5, slot=1), entry(5, 60, slot=2), entry(1, 900, slot=3), entry(6, 1, slot=4)
    order = sorted([stack, upg, single, junk], key=lambda e: __import__("functools").cmp_to_key(
        lambda a, b: -1 if ns.RoomLess(a, b) else (1 if ns.RoomLess(b, a) else 0))(e))
    assert [e.slot for e in order] == [3, 1, 2, 4], [e.slot for e in order]
    print("ok: make room order")

    # --- BankDeposit.lua: what goes into the bank
    db = g.BagBuddyDB
    def dep(**kw):
        it = dict(itemID=500, classID=7, subClassID=6, isQuest=False)
        it.update(kw)
        return ns.JudgeDeposit(lua.table(**it))
    assert dep() == "Leather" and dep(subClassID=5) == "Cloth" and dep(subClassID=9) == "Herbs"
    assert dep(subClassID=11) == "Trade goods", "other trade goods"
    assert dep(subClassID=8) is None, "meat is off by default"
    assert dep(classID=3) is None and dep(classID=9) is None, "gems and recipes are off by default"
    assert dep(classID=2) is None and dep(classID=0) is None, "gear and consumables stay"
    assert dep(isQuest=True) is None and dep(itemID=6948) is None
    db.bankNever[500] = True
    assert dep() is None, "never list wins over the category"
    db.bankNever[500] = None
    db.bankAlways[501] = True
    assert dep(itemID=501, classID=2) == "Your list", "always list beats the class"
    db.bankAlways[501] = None
    db.bankMeat = True
    assert dep(subClassID=8) == "Meat"
    db.bankMeat = False
    print("ok: bank deposit rules")

    # locks in the bank bags: LockedIn counts by bag id
    pins = db.pins["Tester-Realm"]
    pins["12:3"] = 5
    assert ns.LockedIn(lua.table_from([12, 13])) == 1 and ns.LockedIn(lua.table_from([0])) >= 1
    assert ns.LockedIn(lua.table_from([13])) == 0
    pins["12:3"] = None
    # the bank panel lists its buttons from a frame pool: (button, true), not (index, button)
    lua.execute("""
        local widget
        widget = function() return setmetatable({}, { __index = function(_, k)
            if tostring(k):find("^bagBuddy") then return nil end   -- our own fields start empty
            if k == "GetFrameLevel" then return function() return 1 end end
            return function() return widget() end
        end }) end
        local button = widget()
        rawset(button, "GetBankTabID", function() return 12 end)
        rawset(button, "GetContainerSlotID", function() return 3 end)
        local oldCreateFrame = CreateFrame
        CreateFrame = function() return widget() end
        BankPanel = { IsShown = function() return true end,
                      EnumerateValidItems = function() return next, { [button] = true }, nil end }
        TEST_RESTORE = function() CreateFrame = oldCreateFrame; BankPanel = nil end
    """)
    ns.RefreshLocks()
    g.TEST_RESTORE()
    print("ok: bank locks")

    # --- sorting the bank around a locked slot (bank tab = bag 6, 10 slots)
    lua.execute("""
        SIZES[6] = 10
        BAGS[6] = {}
        BankFrame = { IsShown = function() return true end, GetActiveBankType = function() return 0 end }
        Enum.BankType = { Character = 0, Account = 1 }
        C_Bank = { FetchPurchasedBankTabData = function(t) if t == 0 then return { { ID = 6 } } end return {} end }
    """)
    ids = [i for (i, name, cls, sub, q, stack) in pool if stack == 1][:5]
    seq = list(reversed(sorted(ids, key=lambda i: g.ITEMS[i].name)))
    for k, i in enumerate(seq):
        g.BAGS[6][k + 1] = lua.table(itemID=i, count=1)
    locked_item = g.BAGS[6][1].itemID
    db.pins["Tester-Realm"]["6:1"] = locked_item
    ns.StartSort("bank")
    drv = [f for f in g.EVENT_FRAMES.values() if f.events["BAG_UPDATE_DELAYED"]][0]
    n = 0
    while "OnUpdate" in drv.scripts and drv.scripts["OnUpdate"] is not None and n < 3000:
        g.AdvanceTime(0.1)
        drv.scripts["OnUpdate"](drv, 0.1)
        if g.BAG_CHANGED:
            g.BAG_CHANGED = False
            drv.scripts["OnEvent"](drv, "BAG_UPDATE_DELAYED")
        n += 1
    assert n < 3000, "bank sort never finished"
    assert g.BAGS[6][1].itemID == locked_item, "the locked bank slot must stay"
    # (junk goes to the end of the bank, so there may be gaps before it)
    rest = [it.itemID for k, it in g.BAGS[6].items() if it and k != 1]
    assert sorted(rest + [locked_item]) == sorted(ids), "bank items lost"
    db.pins["Tester-Realm"]["6:1"] = None
    print("ok: bank sort around a lock")

    # the reagent bag: filled with reagents, never with anything else
    for trial in range(300):
        n, rsize = 12, random.randint(1, 6)
        total = n + rsize
        pos = [dict(bag=0) for _ in range(n)] + [dict(bag=5, reagentOnly=True) for _ in range(rsize)]
        cur = []
        for i in range(total):
            iid = random.randint(1, 8)
            reagent = iid <= 4
            if random.random() < 0.35 or (i >= n and not reagent):
                cur.append(False)
            else:
                cur.append(dict(itemID=iid, count=1, maxStack=1, quality=1, classRank=7, subClassID=0,
                                name="i%d" % iid, isReagent=reagent))
        reagents = sum(1 for e in cur if e and e["isReagent"])
        lpos = lua.table_from([lua.table_from(p) for p in pos])
        for step in range(50):
            ops = ns.PlanSort(lua.table_from([lua.table_from(e) if e else False for e in cur]), total, lpos)
            if len(ops) == 0:
                break
            for op in ops.values():
                a, b = op.a - 1, op.b - 1
                cur[a], cur[b] = cur[b], cur[a]
                for k in (a, b):
                    assert not (k >= n and cur[k] and not cur[k]["isReagent"]), "non-reagent into the reagent bag"
        else:
            raise AssertionError("the reagent sort never ends")
        assert sum(1 for e in cur[n:] if e) == min(rsize, reagents), (cur, rsize)
    print("ok: reagent bag sort")

    # the order imitates the game's own sort: a real set of bags it sorted (bags 0-4 of the fixture)
    fixture = os.path.join(os.path.dirname(os.path.abspath(__file__)), "fixtures", "blizzard-order.txt")
    slots = lua.eval("""function(s) local o = {} for i, l in ipairs({ "HEAD", "NECK", "SHOULDER", "BODY", "CHEST",
        "ROBE", "WAIST", "LEGS", "FEET", "WRIST", "HAND", "FINGER", "TRINKET", "CLOAK", "2HWEAPON", "WEAPON",
        "WEAPONMAINHAND", "WEAPONOFFHAND", "SHIELD", "HOLDABLE", "RANGED" }) do o["INVTYPE_" .. l] = i end
        return o[s] or 0 end""")
    rank = {0: 1, 2: 2, 4: 3, 3: 4, 7: 5, 6: 6, 11: 7, 9: 8, 1: 9, 5: 10, 12: 11, 13: 12, 15: 13}
    real = []
    for line in open(fixture):
        bag, slot, iid, cls, sub, loc, q, ilvl, req, count, sell, reagent, name, _ = line.rstrip("\n").split("|")
        if int(bag) <= 4:
            cls = int(cls)
            real.append(((int(bag), int(slot)), dict(
                itemID=int(iid), count=int(count), maxStack=int(count), quality=int(q), ilvl=int(ilvl),
                subClassID=int(sub), name=name, classRank=0 if int(iid) == 6948 else rank[cls],
                slotRank=slots(loc) if cls in (2, 4) else 0)))
    n = len(real) + 20   # the real bags have different sizes: one list is enough for the order
    cur = [e for _, e in real] + [False] * (n - len(real))
    random.shuffle(cur)
    lpos = lua.table_from([lua.table_from(dict(bag=0)) for i in range(n)])
    for step in range(60):
        ops = ns.PlanSort(lua.table_from([lua.table_from(e) if e else False for e in cur]), n, lpos)
        if len(ops) == 0:
            break
        for op in ops.values():
            a, b = op.a - 1, op.b - 1
            cur[a], cur[b] = cur[b], cur[a]
    ours = [e["name"] for e in cur if e]
    games = [e["name"] for _, e in sorted(real, key=lambda r: r[0])]
    wrong = [(i, o, g) for i, (o, g) in enumerate(zip(ours, games)) if o != g]
    # known difference: two level 1 scrolls the game orders the other way round
    assert all({o, g} == {"Scroll of Protection", "Scroll: WUBBA WUBBA"} for _, o, g in wrong), wrong
    junk = sum(1 for _, e in real if e["quality"] == 0)
    assert all(e and e["quality"] == 0 for e in cur[-junk:]), "junk ends the bags"
    print("ok: same order as the game's sort")

    # --- your own sort order: the settings page and what the sort does with it
    lua.execute("""
        local oldCreateFrame = CreateFrame
        local function widget()
            local w = { scripts = {} }
            return setmetatable(w, { __index = function(_, k)
                if k == "SetScript" then return function(self, n, fn) self.scripts[n] = fn end end
                if k:match("^Create") then return function() return widget() end end
                if k:match("^Set") or k == "Hide" then return function() end end
            end })
        end
        CreateFrame = widget
        Settings = { RegisterCanvasLayoutSubcategory = function(cat, panel, name) SORT_PAGE = panel end }
        TEST_RESTORE = function() CreateFrame = oldCreateFrame; Settings = nil end
    """)
    ns.BuildSortOrderPage(lua.table())
    g.SORT_PAGE.scripts["OnShow"](g.SORT_PAGE)
    g.TEST_RESTORE()
    keys = lambda: list(ns.SortOrderList().values())
    default = keys()
    assert ns.SortRank(279981, 0, "Basic Campfire Kit") == ns.SortRank(1710, 0, "Greater Healing Potion"), \
        "Blizzard's order has no camping group"
    ns.SetSortPreset("custom")
    ns.MoveSortCategory(4, -1)   # camping gear above the other consumables
    assert keys()[1:4] == ["health", "camping", "consumables"] and sorted(keys()) == sorted(default), keys()
    assert ns.SortRank(6948, 15, "Hearthstone") < ns.SortRank(1710, 0, "Greater Healing Potion", 1) \
        < ns.SortRank(4470, 7, "Simple Wood") < ns.SortRank(3013, 0, "Scroll of Protection", 4) < ns.SortRank(3192, 2, "Sword")
    # a saved list from before a category existed: it goes before its default neighbour
    saved = db.sortOrder
    db.sortOrder = lua.table_from(["hearthstone", "camping", "consumables", "weapons"])
    assert keys()[:4] == ["hearthstone", "camping", "health", "consumables"], keys()
    db.sortOrder = saved
    camp = [ns.SortRank(i, c, n) for i, c, n in ((211527, 15, "Cozy Sleeping Bag"), (279981, 0, "Basic Campfire Kit"),
        (4470, 7, "Simple Wood"), (279979, 0, "Camp Chair"))]
    assert camp == sorted(camp) and len(set(camp)) == 4, camp
    assert ns.ItemCategory(14542, 0, "Kravel's Crate", 8) == "other" and ns.ItemCategory(3531, 0, "Heavy Wool Bandage", 7) == "health"
    assert ns.ItemCategory(279979, 0, "Camp Chair", 8) == "camping"
    lua.execute('GetItemSpell = function(id) return id == 159 and "Drink" or "Food" end')
    hm = [ns.SortRank(i, 0, n, c) for i, n, c in ((929, "Healing Potion", 1), (3827, "Mana Potion", 1),
        (3531, "Heavy Wool Bandage", 7), (117, "Tough Jerky", 5), (159, "Refreshing Spring Water", 5))]
    assert hm == sorted(hm) and len(set(hm)) == 5, hm
    assert ns.ItemCategory(5509, 0, "Healthstone", 8) == "health"
    assert ns.ItemCategory(2459, 0, "Swiftness Potion", 1) == "consumables"
    assert ns.ItemCategory(1, 0, "Fish Bowl") == "camping" and ns.ItemCategory(1, 12, "Anvil") == "quest"
    # no locks, own order: still ours
    saved_pins, db.pins["Tester-Realm"] = db.pins["Tester-Realm"], lua.table()
    g.ORIGINAL_SORT_CALLED = False
    ns.IsSorting()
    g.C_Container.SortBags()
    assert not g.ORIGINAL_SORT_CALLED and ns.IsSorting(), "own order: SortBags must be ours"
    drv = [f for f in g.EVENT_FRAMES.values() if f.events["BAG_UPDATE_DELAYED"]][0]
    drv.scripts["OnEvent"](drv, "PLAYER_REGEN_DISABLED")
    # the page shows every preset
    for preset in ("bagbuddy", "custom", "blizzard"):
        ns.SetSortPreset(preset)
        g.SORT_PAGE.scripts["OnShow"](g.SORT_PAGE)
    g.C_Container.SortBags()
    assert g.ORIGINAL_SORT_CALLED, "Blizzard's order without locks: the game's sort"
    db.pins["Tester-Realm"] = saved_pins
    db.sortOrder = None
    print("ok: own sort order")

    # --- the Bag Buddy preset
    ns.SetSortPreset("bagbuddy")
    lua.execute('GetItemSpell = function(id) return id == 159 and "Drink" or "Food" end')
    def entry(iid, cls, sub, name, ilvl, req, count, quality=1):
        return lua.table(itemID=iid, count=count, maxStack=20, quality=quality, subClassID=sub, name=name, classID=cls,
                         camping=ns.ItemCategory(iid, cls, name, sub) == "camping", isQuest=cls == 12,
                         ilvl=ilvl, reqLevel=req, classRank=ns.SortRank(iid, cls, name, sub),
                         kind=ns.StockKind(iid, cls, name, sub))
    bag = [entry(4775, 15, 0, "Cracked Bill", 1, 0, 3, 0),
           entry(118, 0, 1, "Minor Healing Potion", 5, 1, 1),
           entry(929, 0, 1, "Healing Potion", 22, 12, 20),
           entry(1710, 0, 1, "Greater Healing Potion", 31, 21, 3),
           entry(2459, 0, 1, "Swiftness Potion", 15, 5, 2),
           entry(3827, 0, 1, "Mana Potion", 22, 12, 2),
           entry(1710 + 100000, 0, 1, "Major Healing Potion", 55, 45, 5),
           entry(3192, 2, 8, "Sword", 12, 7, 1, 2),
           entry(5838, 12, 0, "Kodo Skin Scroll", 1, 0, 1),
           entry(117, 0, 5, "Tough Jerky", 5, 1, 5),
           entry(279981, 0, 8, "Basic Campfire Kit", 4, 0, 1),
           entry(211527, 15, 0, "Cozy Sleeping Bag", 40, 1, 1, 3),
           entry(6948, 15, 0, "Hearthstone", 1, 0, 1)]
    n = 20
    cur = bag + [False] * (n - len(bag))
    ctx = lua.table(level=30, **{"class": "DRUID"}, role="any", rules=lua.table(), loadout=db.loadout.quest)
    ns.MarkMine(lua.table_from(cur), n, ctx)
    lpos = lua.table_from([lua.table_from(dict(bag=0)) for i in range(n)])
    for step in range(40):
        ops = ns.PlanSort(lua.table_from(cur), n, lpos)
        if len(ops) == 0:
            break
        for op in ops.values():
            a, b = op.a - 1, op.b - 1
            cur[a], cur[b] = cur[b], cur[a]
    top = [e["name"] for e in cur[:9] if e]
    assert top == ["Hearthstone", "Cozy Sleeping Bag", "Basic Campfire Kit", "Tough Jerky", "Greater Healing Potion",
                   "Healing Potion", "Mana Potion", "Kodo Skin Scroll", "Sword"], top
    end = [e["name"] for e in cur[-4:]]
    assert end[-1] == "Cracked Bill" and set(end[:3]) == {"Minor Healing Potion", "Swiftness Potion",
                                                         "Major Healing Potion"}, end
    ns.SetSortPreset("blizzard")
    print("ok: Bag Buddy preset")

    # --- mine / not mine
    def judge(c=None, **it):
        base = dict(itemID=1, classID=0, subClassID=1, quality=1, name="x", ilvl=1, reqLevel=0, count=1, maxStack=1)
        base.update(it)
        return ns.JudgeMine(lua.table(**base), c or ctx)
    warrior = lua.table(level=30, **{"class": "WARRIOR"}, role="physical", rules=lua.table(), loadout=db.loadout.quest,
                        mats=lua.table_from({2318: True}))
    assert judge(kind="mana", name="Mana Potion") == "mana" and judge(warrior, kind="mana", name="Mana Potion") == "notmine"
    assert judge(warrior, kind="mana", name="Rage Potion") == "mana" and judge(warrior, kind="drink") == "notmine"
    assert judge(classID=4, subClassID=2, equipLoc="INVTYPE_CHEST") == "mine"
    assert judge(classID=4, subClassID=1, equipLoc="INVTYPE_CHEST") == "notmine"
    assert judge(classID=4, subClassID=1, equipLoc="INVTYPE_CLOAK") == "mine"
    assert judge(warrior, classID=4, subClassID=3, equipLoc="INVTYPE_CHEST", caster=True) == "notmine"
    assert judge(classID=7, itemID=2318) == "mine", "no profession scan yet: materials stay yours"
    assert judge(warrior, classID=7, itemID=2318) == "mine" and judge(warrior, classID=7, itemID=2589) == "notmine"
    assert judge(quality=0) == "notmine"
    warrior.rules[2589] = "mine"
    assert judge(warrior, classID=7, itemID=2589) == "mine", "your own rule wins"
    # 3 strong and 20 weak with one stack of 5 wanted: both are yours
    pots = lua.table_from([lua.table(itemID=i, classID=0, subClassID=1, quality=1, name="Healing Potion",
                                     kind="health", ilvl=l, reqLevel=1, count=c, maxStack=5)
                           for i, l, c in ((1, 30, 3), (2, 20, 5), (2, 20, 5))])
    ns.MarkMine(pots, 3, ctx)
    assert [pots[i].notMine for i in (1, 2, 3)] == [False, False, True]

    # --- packing at the bank: drop off what is not yours, fetch what is
    lua.execute("""
        SIZES = { [0] = 8, [1] = 0, [2] = 0, [3] = 0, [4] = 0, [5] = 0, [6] = 8 }
        for b = 0, 6 do BAGS[b] = {} end
        ITEMS[900] = { name = "Healing Potion", class = 0, sub = 1, quality = 1, stack = 5, ilvl = 22 }
        ITEMS[901] = { name = "Minor Healing Potion", class = 0, sub = 1, quality = 1, stack = 5 }
        ITEMS[902] = { name = "Cracked Bill", class = 15, sub = 0, quality = 0, stack = 5 }
        BAGS[0][1] = { itemID = 901, count = 5 }
        BAGS[0][2] = { itemID = 902, count = 2 }
        BAGS[6][1] = { itemID = 900, count = 5 }
        BankFrame.IsShown = function() return true end
    """)
    db.pins["Tester-Realm"] = lua.table()
    def drive():
        for i in range(2000):
            busy = [f for f in g.ALL_FRAMES.values() if f.scripts["OnUpdate"] is not None]
            if not busy:
                return
            g.AdvanceTime(0.2)
            for fr in busy:
                if fr.scripts["OnUpdate"] is not None:
                    fr.scripts["OnUpdate"](fr, 0.2)
            if g.BAG_CHANGED:
                g.BAG_CHANGED = False
                for fr in g.EVENT_FRAMES.values():
                    if fr.events["BAG_UPDATE_DELAYED"] and fr.scripts["OnEvent"] is not None:
                        fr.scripts["OnEvent"](fr, "BAG_UPDATE_DELAYED")
        raise AssertionError("packing never ends")
    ids = lambda bag: sorted(it.itemID for it in g.BAGS[bag].values() if it)
    ns.Haul("pack")
    drive()
    assert ids(0) == [900] and ids(6) == [901, 902], (ids(0), ids(6))
    ns.Haul("sell")
    drive()
    assert ids(0) == [901, 902] and ids(6) == [900], (ids(0), ids(6))
    ns.Haul("pack")
    drive()
    assert ids(0) == [900] and ids(6) == [901, 902], (ids(0), ids(6))
    print("ok: packing at the bank")
    print("ok: %d items, %d locked slots untouched, sorted in %d steps" % (len(items), len(locks), steps))
    for m in g.PRINTED.values():
        print("  chat:", m)

main()
