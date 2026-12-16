#!/usr/bin/env python3
"""Smoke test for Bag Buddy: runs the real Lua files against a mock of the WoW bag API.

    python3 tools/smoke-test.py [seed]    (needs the `lupa` package)

The mock bags behave like the game: picking up and putting down swaps or merges stacks, the
cursor holds one stack. Checks: every file compiles; the rules for classes and professions; the
sort (locked slots untouched, nothing lost, stacks merged, order right, two rounds of moves);
Make Room; Pack Bags and the sell run at the bank; the quest item review.
"""
import functools, os, random, re, sys
from lupa import LuaRuntime

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

LUA_MOCK = r'''
ITEMS = {}      -- itemID -> { name, class, sub, quality, stack, ilvl, req, loc, spell, price, reagent }
BAGS = {}       -- BAGS[bag][slot] = { itemID, count } or nil
SIZES = { [0] = 16, [1] = 12, [2] = 8, [3] = 0, [4] = 0 }
local cursor = nil   -- { itemID, count, bag, slot }
local now = 0
function GetTime() return now end
function time() return 1765000000 + math.floor(now) end
function AdvanceTime(dt) now = now + dt end
NUM_BAG_SLOTS = 4
Enum = { BagSlotFlags = { DisableAutoSort = 1, ClassEquipment = 2, ClassConsumables = 4, ClassProfessionGoods = 8,
    ClassJunk = 16, ClassQuestItems = 32, ClassReagents = 64 } }
BAGFLAGS = {}   -- BAGFLAGS[bag] = flag
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) PRINTED[#PRINTED + 1] = m end }
PRINTED = {}
SlashCmdList = {}
StaticPopupDialogs = {}
UISpecialFrames = {}
WOW_PROJECT_CAMELOT = nil
function InCombatLockdown() return false end
function UnitName() return "Tester" end
CLASS = "DRUID"
function UnitClass() return "Druid", CLASS end
function UnitLevel() return 30 end
function GetRealmName() return "Realm" end
function GetInventoryItemLink() return nil end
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
ALL_FRAMES = {}
EVENT_FRAMES = {}
function CreateFrame(kind, name, parent)
    local f = { scripts = {}, events = {} }
    ALL_FRAMES[#ALL_FRAMES + 1] = f
    -- (a bag's item button: its bag from the parent's ID, its slot from its own, as the game's)
    if kind == "ItemButton" then
        f.id = 0
        f.SetID = function(self, id) self.id = id end
        f.GetID = function(self) return self.id end
        f.GetBagID = function() return REAGENT_BAG end
        f.GetBankTabID, f.GetContainerSlotID, f.BagIndicator = false, false, false
        f.BattlepayItemTexture, f.NewItemTexture = false, false
    end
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
        return { itemID = it.itemID, stackCount = it.count, quality = d.quality, hyperlink = "item:" .. it.itemID,
                 isLocked = false, iconFileID = 1 }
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
    GetItemInfoInstant = function(id) local d = ITEMS[id]; return id, "", "", d.loc or "", 0, d.class, d.sub end,
    GetItemInfo = function(x)
        local id = type(x) == "string" and tonumber(x:match("item:(%d+)")) or x
        local d = ITEMS[id]
        return d.name, "item:" .. id, d.quality, d.ilvl or 1, d.req or 1, "", "", d.stack, d.loc or "", 0,
            d.price or 10, d.class, d.sub, 0, 0, 0, d.reagent or false
    end,
    GetItemSpell = function(id) local d = ITEMS[id]; if d and d.spell then return "Use", d.spell end end,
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

TOC_FILES = [l.strip() for l in open(os.path.join(ROOT, "BagBuddy.toc")) if l.strip() and not l.startswith("#")]
# loaded for the test (the rest only compiled: they need the game's frames)
LOADED = ("BagBuddy.lua", "UI.lua", "Companion.lua", "BankView.lua", "Rules.lua", "Pockets.lua", "SortOrder.lua", "Marks.lua", "Sort.lua", "Notes.lua", "Tabs.lua",
          "Cleanup.lua", "MakeRoom.lua", "Loot.lua", "Bank.lua", "BagSwap.lua", "BankBuddy.lua", "Merchant.lua", "Mail.lua", "Widget.lua", "Auction.lua", "Money.lua", "BagButton.lua", "BagWindow.lua", "ReagentBag.lua", "Options.lua", "PocketTab.lua", "Debug.lua")


def main():
    lua = LuaRuntime(unpack_returned_tuples=True)
    lua.execute(LUA_MOCK)
    g = lua.globals()
    random.seed(int(sys.argv[1]) if len(sys.argv) > 1 else 7)

    # every file of the addon compiles
    compile_file = lua.eval("function(path) local fn, err = loadfile(path); return err end")
    for f in TOC_FILES:
        err = compile_file(os.path.join(ROOT, f))
        assert err is None, err
    print("ok: %d files compile" % len(TOC_FILES))

    # one name, one function: a second "function ns.X" in a later file silently replaces the first
    defined = {}
    for f in TOC_FILES:
        for name in re.findall(r"^function (ns\.\w+)\(", open(os.path.join(ROOT, f)).read(), re.M):
            assert name not in defined, "%s is defined in %s and %s" % (name, defined[name], f)
            defined[name] = f

    # never assign a global of the game, not even "X = X or {}": it taints it ("blocked from an
    # action only available to the Blizzard UI")
    for f in TOC_FILES:
        for n, line in enumerate(open(os.path.join(ROOT, f)), 1):
            assert not re.match(r"\s*(StaticPopupDialogs|UISpecialFrames|SlashCmdList|UIParent|C_\w+)\s*=[^=]", line), \
                "%s:%d assigns a global of the game" % (f, n)

    # docs/ui.md: the 2004 widgets only as UI.lua's fallbacks; every page builds on UI.lua
    for f in TOC_FILES:
        if f.endswith(".lua") and f != "UI.lua":
            text = open(os.path.join(ROOT, f)).read()
            for old in ("UIPanelScrollFrameTemplate", "UICheckButtonTemplate", "BasicFrameTemplateWithInset"):
                assert old not in text, "%s uses %s (docs/ui.md: use UI.lua)" % (f, old)

    # item database for the random bags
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
    for bag, size in sizes.items():
        for slot in range(1, size + 1):
            if random.random() < 0.7:
                i, name, cls, sub, q, stack = random.choice(pool)
                count = 1 if stack == 1 else random.randint(1, stack)
                g.BAGS[bag][slot] = lua.table(itemID=i, count=count)

    # shared addon table, like the game passes it
    ns = lua.table()
    loader = lua.eval("function(path, ns) local fn = assert(loadfile(path)); return fn('BagBuddy', ns) end")
    for f in LOADED:
        loader(os.path.join(ROOT, f), ns)
    for fr in list(g.EVENT_FRAMES.values()):
        if fr.events["ADDON_LOADED"]:
            fr.scripts["OnEvent"](fr, "ADDON_LOADED", "BagBuddy")
    db = g.BagBuddyDB

    def plan(cur, n, pos):
        r = ns.PlanSort(cur, n, pos)
        return (r[0], r[1]) if isinstance(r, tuple) else (r, None)

    def drive(limit=5000):
        """frames, and the server's answer after every change, until nothing runs any more"""
        for i in range(limit):
            busy = [f for f in g.ALL_FRAMES.values() if f.scripts["OnUpdate"] is not None]
            if not busy:
                return i
            g.AdvanceTime(0.1)
            for fr in busy:
                if fr.scripts["OnUpdate"] is not None:
                    fr.scripts["OnUpdate"](fr, 0.1)
            if g.BAG_CHANGED:
                g.BAG_CHANGED = False
                for fr in g.EVENT_FRAMES.values():
                    if fr.events["BAG_UPDATE_DELAYED"] and fr.scripts["OnEvent"] is not None:
                        fr.scripts["OnEvent"](fr, "BAG_UPDATE_DELAYED")
        raise AssertionError("never finished")

    # ------------------------------------------------------------------
    # the sort: nothing lost, assigned bags, stacks merged
    # ------------------------------------------------------------------
    g.BAGFLAGS[2] = 32   # bag 2 is assigned to quest items
    locks = []

    snap = lambda: list(g.ItemSnapshot().values())
    def total(sn):
        t = {}
        for e in sn:
            if e != "-":
                i, c = e.split(":"); t[i] = t.get(i, 0) + int(c)
        return t
    def slot_of(k):
        b, s = map(int, k.split(":"))
        it = g.BAGS[b][s]
        return (it.itemID, it.count) if it else None
    before = snap()
    locked_before = {k: slot_of(k) for k in locks}

    ns.StartSort("bags")
    steps = drive()
    after = snap()
    assert total(before) == total(after), "items were lost or created"
    for k in locks:
        assert slot_of(k) == locked_before[k], f"locked slot {k} changed"
    seq = []
    for bag in range(0, 5):
        for slot in range(1, sizes[bag] + 1):
            if f"{bag}:{slot}" not in locks:
                it = g.BAGS[bag][slot]
                seq.append(None if not it else (it.itemID, it.count))
    items = [e for e in seq if e]
    quest_total = sum(1 for e in items if g.ITEMS[e[0]]["class"] == 12)
    bag2 = [g.BAGS[2][s] for s in range(1, sizes[2] + 1) if f"2:{s}" not in locks]
    bag2_quest = sum(1 for it in bag2 if it and g.ITEMS[it.itemID]["class"] == 12)
    assert bag2_quest == min(quest_total, len(bag2)), "quest items not in the assigned bag"
    bag2_other = sum(1 for it in bag2 if it and g.ITEMS[it.itemID]["class"] != 12)
    assert not (bag2_other and any(e is None for e in seq)), "ordinary items in the assigned bag while room is left"
    partial = {}
    for e in seq:
        if e and g.ITEMS[e[0]].stack > e[1]:
            partial[e[0]] = partial.get(e[0], 0) + 1
    assert all(v <= 1 for v in partial.values()), f"partial stacks not merged: {partial}"
    print("ok: sort, %d items" % len(items))

    # ------------------------------------------------------------------
    # any mess is sorted in two rounds of swaps, each slot at most once per round
    # ------------------------------------------------------------------
    for trial in range(300):
        n = random.randint(2, 40)
        cur = [dict(itemID=random.randint(1, 15), count=1, maxStack=1, quality=1, classRank=random.randint(1, 5),
                    subClassID=0) if random.random() < 0.75 else False for _ in range(n)]
        lpos = lua.table_from([lua.table(bag=0) for _ in range(n)])
        ltab = lambda c: lua.table_from([lua.table_from(e) if e else False for e in c])
        first, second = plan(ltab(cur), n, lpos)
        rounds = 0
        while len(first) > 0:
            rounds += 1
            for ops, check in ((first, False), (second, True)):
                if ops is None: continue
                used = set()
                for op in ops.values():
                    a, b = op.a - 1, op.b - 1
                    assert a not in used and b not in used, "a slot twice in one round"
                    used |= {a, b}
                    if check:
                        sig = lambda e: "%d:1" % e["itemID"] if e else ""
                        assert sig(cur[a]) == op.sa and sig(cur[b]) == op.sb, "second round planned wrong"
                    cur[a], cur[b] = cur[b], cur[a]
            first, second = plan(ltab(cur), n, lpos)
            assert rounds < 2, "not sorted after two rounds"
    print("ok: two rounds of moves")

    # the reagent bag: filled with reagents, never with anything else
    for trial in range(300):
        n, rsize = 12, random.randint(1, 6)
        size = n + rsize
        pos = [dict(bag=0) for _ in range(n)] + [dict(bag=5, reagentOnly=True) for _ in range(rsize)]
        cur = []
        for i in range(size):
            iid = random.randint(1, 8)
            reagent = iid <= 4
            if random.random() < 0.35 or (i >= n and not reagent):
                cur.append(False)
            else:
                cur.append(dict(itemID=iid, count=1, maxStack=1, quality=1, classRank=7, subClassID=0, isReagent=reagent))
        reagents = sum(1 for e in cur if e and e["isReagent"])
        lpos = lua.table_from([lua.table_from(p) for p in pos])
        for step in range(50):
            first, second = plan(lua.table_from([lua.table_from(e) if e else False for e in cur]), size, lpos)
            if len(first) == 0:
                break
            for ops in (first, second):
                for op in (ops.values() if ops else []):
                    a, b = op.a - 1, op.b - 1
                    cur[a], cur[b] = cur[b], cur[a]
                    for k in (a, b):
                        assert not (k >= n and cur[k] and not cur[k]["isReagent"]), "non-reagent into the reagent bag"
        else:
            raise AssertionError("the reagent sort never ends")
        assert sum(1 for e in cur[n:] if e) == min(rsize, reagents), (cur, rsize)
    print("ok: reagent bag sort")

    # ------------------------------------------------------------------
    # the rules: classes, professions, levels, amounts, your own choices
    # ------------------------------------------------------------------
    PROFS = {"First Aid": 129, "Tailoring": 197, "Fishing": 356, "Cooking": 185, "Mining": 186, "Alchemy": 171,
             "Enchanting": 333, "Skinning": 393}
    def pocket(kind, items=(), groups=(), live=("quest", "raid", "craft"), name="P", to=()):
        return lua.table(kind=kind, name=name, to=lua.table_from(list(to)), items=lua.table_from({i: True for i in items}),
                         groups=lua.table_from({g: True for g in groups}), live=lua.table_from({m: True for m in live}))

    def ctx(cls="DRUID", level=30, profs=(), worn=None, mats=None, pockets=(), amounts=None, role="both",
            mode="quest", ah=None, money=0, share=0.1):
        c = lua.table(**{"class": cls}, level=level, role=role, smallestBag=10, mode=mode, money=money, ahShare=share,
                      profs=lua.table_from({PROFS[p]: lua.table(name=p, rank=100, max=150) for p in profs}),
                      profByName=lua.table_from({p: PROFS[p] for p in profs}),
                      pockets=lua.table_from(list(pockets)),
                      mats=lua.table_from({k: lua.table_from({i: True for i in v}) for k, v in mats.items()}) if mats else None)
        c.Equipped = lambda loc: worn
        amt = amounts or {}
        c.Amount = lambda grp: amt.get(grp, ns.GROUP[grp][mode] or 0)
        c.AHPrice = lambda i: (ah or {}).get(i)
        return c
    def item(itemID=1, cls=0, sub=0, quality=1, count=1, ilvl=1, req=0, loc="", spell=None, price=10, stack=1,
             red=None, stats=(), bound=False, quest=False, reagent=False, skill=None):
        f = lua.table(itemID=itemID, name="i%d" % itemID, quality=quality, classID=cls, subClassID=sub, equipLoc=loc,
                      ilvl=ilvl, reqLevel=req, price=price, maxStack=stack, spellID=spell, isReagent=reagent,
                      red=lua.table_from(red or {}), stats=lua.table_from({s: True for s in stats}), skillReq=skill)
        f.kind = ns.ConsumableKind(cls, sub, spell, None)
        return lua.table(itemID=itemID, f=f, count=count, quality=quality, bound=bound, quest=quest)
    def decide(c, *entries):
        ns.Decide(lua.table_from(list(entries)), c)
        return [(e.group, e.place) for e in entries]
    def one(c, **kw):
        return decide(c, item(**kw))[0]

    assert one(ctx(), itemID=6948, cls=15) == ("hearthstone", "bags")
    e = item(quality=0, cls=15, price=5)
    assert decide(ctx(), e)[0] == ("junk", "sell") and e.sellTo == "vendor"
    assert one(ctx(), quest=True, cls=12) == ("quest", "stay")
    book = item(cls=5, price=0)
    book.f.book = True
    g.UnitFactionGroup = lua.eval("function() return 'Horde' end")
    g.TEST_MAP = 1411
    old_map = g.C_Map
    g.C_Map = lua.eval("{ GetBestMapForUnit = function() return TEST_MAP end }")
    assert decide(ctx(), book)[0] == ("other", "bank") and "Owen Thadd" in book.reason, book.reason
    g.TEST_MAP = 1458
    assert decide(ctx(), book)[0] == ("other", "bank"), "nothing moves before you say so"
    ns.TakeBooks(True)
    assert decide(ctx(), book)[0] == ("other", "bags"), "you said yes, in the librarian's city"
    ns.TakeBooks(False)
    assert decide(ctx(), book)[0] == ("other", "bank")
    ns.CheckLibrary()
    g.C_Map, g.UnitFactionGroup = old_map, None
    # power: mana for mana users, rage and energy for those classes
    mana, rage, energy = dict(cls=0, sub=1, spell=437, stack=5), dict(cls=0, sub=1, spell=6612, stack=5), dict(cls=0, sub=1, spell=9512, stack=5)
    assert one(ctx("WARRIOR"), **mana)[1] == "sell" and one(ctx("MAGE"), **mana)[1] == "bags"
    assert one(ctx("MAGE"), **rage)[1] == "sell" and one(ctx("WARRIOR"), **rage)[1] == "bags"
    assert one(ctx("ROGUE"), **energy)[1] == "bags" and one(ctx("PRIEST"), **energy)[1] == "sell"
    assert one(ctx("DRUID"), **rage)[1] == "bags" and one(ctx("DRUID"), **energy)[1] == "bags"
    assert one(ctx("ROGUE"), cls=0, sub=5, spell=430)[1] == "sell", "drink: rogues have no mana"
    # bandages need First Aid; food is for everyone
    assert one(ctx(), cls=0, sub=7) == ("bandage", "sell") and one(ctx(profs=["First Aid"]), cls=0, sub=7) == ("bandage", "bags")
    assert one(ctx("WARRIOR"), cls=0, sub=5) == ("food", "bags")
    # the skill an item needs is read from its tooltip (that ranks bandages)
    lua.execute("""
        ITEMS[998544] = { name = "Mageweave Bandage", class = 0, sub = 7, quality = 1, stack = 20 }
        ITEM_MIN_SKILL = "Requires %s (%d)"
        C_TooltipInfo = { GetItemByID = function() return { lines = {
            { leftText = "Mageweave Bandage" }, { leftText = "Requires First Aid (150)" } } } end }
    """)
    assert ns.Facts(998544).skillReq == 150, ns.Facts(998544).skillReq
    lua.execute("ITEMS[998544], ITEM_MIN_SKILL, C_TooltipInfo = nil, nil, nil")
    ns.ForgetFacts()
    # a library book is known by its tooltip, whatever kind of item the game calls it
    lua.execute("""
        ITEMS[998545] = { name = "Geomancy", class = 5, sub = 0, quality = 1, stack = 1 }
        C_TooltipInfo = { GetItemByID = function() return { lines = { { leftText = "Geomancy" },
            { leftText = "\\"Theories. A fine addition to any library's collection.\\"" } } } end }
    """)
    assert ns.Facts(998545).book, "a book of the reagent class"
    lua.execute("""
        ITEMS[998546] = { name = "Waylaid Crate: Journeyman Ore", class = 0, sub = 8, quality = 1, stack = 1 }
        C_TooltipInfo = { GetItemByID = function() return { lines = { { leftText = "Waylaid Crate: Journeyman Ore" },
            { leftText = "Use: Fill the crate with any bundle from the following list:" } } } end }
    """)
    assert ns.Facts(998546).crate, "a supply crate"
    lua.execute("ITEMS[998546] = nil")
    lua.execute("ITEMS[998545], C_TooltipInfo = nil, nil")
    ns.ForgetFacts()

    meat = dict(itemID=2672, cls=7, sub=8, price=4)
    assert one(ctx(profs=["Cooking"]), **meat) == ("meat", "bank")
    # bandages (all item level 1, no level on Forever): the First Aid they need ranks them; one far
    # behind the best is sold, one close to it banked
    wool = item(itemID=3531, cls=0, sub=7, count=20, stack=20, skill=75)
    silk = item(itemID=6451, cls=0, sub=7, count=15, stack=20, skill=125)
    silk2 = item(itemID=6450, cls=0, sub=7, count=12, stack=20, skill=100)
    mage = item(itemID=8544, cls=0, sub=7, count=11, stack=20, skill=150)
    r = decide(ctx(level=35, profs=["First Aid"]), wool, silk, silk2, mage)
    assert [p for _, p in r] == ["sell", "bags", "bank", "bags"], (r, [e.reason for e in (wool, silk, silk2, mage)])
    # the best first; weaker ones fill in while the best are few; the rest to the bank, or sold when far below you
    strong = item(itemID=1710, cls=0, sub=1, spell=441, ilvl=31, req=21, count=3, stack=5)
    mid = item(itemID=929, cls=0, sub=1, spell=440, ilvl=22, req=12, count=5, stack=5)
    mid2 = item(itemID=929, cls=0, sub=1, spell=440, ilvl=22, req=12, count=5, stack=5)
    weak = item(itemID=118, cls=0, sub=1, spell=439, ilvl=5, req=1, count=5, stack=5)
    high = item(itemID=3928, cls=0, sub=1, spell=17534, ilvl=55, req=45, count=1, stack=5)
    # the amount is bag slots: 1 slot = the best stack only, even a partial one
    near = item(itemID=930, cls=0, sub=1, spell=440, ilvl=20, req=20, count=5, stack=5)
    r = decide(ctx(amounts={"healing": 1}), weak, mid, strong, mid2, high, near)
    assert [p for _, p in r] == ["sell", "sell", "bags", "sell", "bank", "bank"], (r, [e.reason for e in (weak, mid, strong, mid2, high, near)])
    # 2 slots (the default): the best, then the next best
    assert [p for _, p in decide(ctx(level=25), weak, mid, strong, mid2)] == ["sell", "bags", "bags", "bank"]
    # far below you: sold even with room for it and nothing better
    old_food = item(itemID=117, cls=0, sub=5, ilvl=5, req=1, count=4, stack=20)
    assert decide(ctx(level=35), old_food)[0][1] == "sell" and old_food.reason.startswith("Far below your level."), old_food.reason
    # stacks of one item count as merged: 3 + 2 of the same potion fit one slot of 5
    a3 = item(itemID=1710, cls=0, sub=1, spell=441, ilvl=31, req=21, count=3, stack=5)
    a2 = item(itemID=1710, cls=0, sub=1, spell=441, ilvl=31, req=21, count=2, stack=5)
    assert [p for _, p in decide(ctx(amounts={"healing": 1}), a3, a2, mid)] == ["bags", "bags", "sell"]
    # food: one slot, a weaker food never fills in next to a partial stack of the best
    boar = item(itemID=2888, cls=0, sub=5, ilvl=25, req=15, count=8, stack=20)
    jerky = item(itemID=117, cls=0, sub=5, ilvl=5, req=1, count=20, stack=20)
    assert [p for _, p in decide(ctx("DRUID", level=15), boar, jerky)] == ["bags", "bank"]
    # a druid's potion slots: mana first
    mp = item(itemID=3827, cls=0, sub=1, spell=437, ilvl=22, req=14, count=5, stack=5)
    rp = item(itemID=5631, cls=0, sub=1, spell=6612, ilvl=25, req=15, count=5, stack=5)
    mp2 = item(itemID=2455, cls=0, sub=1, spell=437, ilvl=14, req=5, count=5, stack=5)
    assert [p for _, p in decide(ctx("DRUID", level=19), rp, mp, mp2)] == ["bank", "bags", "bags"]
    assert [p for _, p in decide(ctx(level=25, amounts={"healing": 3}), weak, mid, strong, mid2)] == ["sell", "bags", "bags", "bags"]
    assert [p for _, p in decide(ctx(level=25, amounts={"healing": -1}), weak, mid)] == ["sell", "bags"]
    # elixirs: not carried while questing
    assert one(ctx(), cls=0, sub=2, req=20)[1] == "bank" and one(ctx(amounts={"buff": 1}), cls=0, sub=2, req=20)[1] == "bags"
    assert one(ctx(), cls=0, sub=2, req=1)[1] == "sell", "an outdated elixir"
    assert one(ctx(), cls=0, sub=1, spell=441, req=40)[1] == "bank", "too high for you yet"
    # class reagents, ammo
    assert one(ctx("WARLOCK"), itemID=6265, cls=15) == ("classitem", "bags")
    assert one(ctx("MAGE"), itemID=6265, cls=15) == ("classitem", "sell")
    assert one(ctx("MAGE"), itemID=17031, cls=15)[1] == "bags" and one(ctx("PRIEST"), itemID=17056, cls=15)[1] == "bags"
    assert one(ctx("ROGUE"), itemID=6947, cls=0, sub=0)[1] == "bags" and one(ctx("WARRIOR"), itemID=6947, cls=0)[1] == "sell"
    assert one(ctx("HUNTER"), cls=6, sub=2)[1] == "bags" and one(ctx("MAGE"), cls=6, sub=2)[1] == "sell"
    # gathering tools: always carried with the profession
    assert one(ctx(), itemID=2901, cls=2, sub=14) == ("gathering", "sell")
    assert one(ctx(profs=["Mining"]), itemID=2901, cls=2, sub=14) == ("gathering", "bags")
    assert one(ctx(profs=["Skinning"]), itemID=7005, cls=2, sub=15) == ("gathering", "bags")
    assert one(ctx(profs=["Fishing"]), cls=2, sub=20, loc="INVTYPE_2HWEAPON") == ("gathering", "bags")
    assert one(ctx(), cls=2, sub=20, loc="INVTYPE_2HWEAPON") == ("gathering", "sell")
    # crafting tools: in the bank, in the bags only in the Crafting loadout; Flint and Tinder is one (Cooking)
    assert one(ctx(profs=["Enchanting"]), itemID=6218, cls=7, sub=11) == ("crafting", "bank")
    assert one(ctx(profs=["Enchanting"], mode="craft"), itemID=6218, cls=7, sub=11) == ("crafting", "bags")
    assert one(ctx(), itemID=6218, cls=7, sub=11) == ("crafting", "sell")
    assert one(ctx(profs=["Cooking"]), itemID=4471, cls=7, sub=11) == ("crafting", "bank")
    assert one(ctx(profs=["Cooking"], mode="craft"), itemID=4471, cls=7, sub=11) == ("crafting", "bags")
    # the Crafting loadout carries the materials your professions use
    assert one(ctx(profs=["First Aid"], mode="craft"), itemID=2589, cls=7, sub=5) == ("cloth", "bags")
    assert one(ctx(mode="craft"), itemID=2589, cls=7, sub=5) == ("cloth", "sell")
    # ... and nothing else: no Hearthstone, camp, food or gathering tools
    crafting = lambda **kw: one(ctx(profs=["Mining", "Cooking"], mode="craft"), **kw)[1]
    assert crafting(itemID=6948, cls=15) == "bags" and crafting(itemID=211527, cls=15) == "bank", "the Hearthstone stays"
    assert crafting(itemID=279981, cls=0, sub=8) == "bank" and crafting(itemID=2901, cls=2, sub=14) == "bank"
    assert crafting(cls=0, sub=5, req=25) == "bank"
    # armor type by class and level; cloaks are for everyone
    chest = dict(cls=4, loc="INVTYPE_CHEST", ilvl=30)
    assert one(ctx("WARRIOR", worn=30), sub=1, **chest)[1] == "sell" and one(ctx("WARRIOR"), sub=3, **chest)[1] == "bags"
    assert one(ctx("WARRIOR", level=45, worn=30), sub=3, **chest)[1] == "sell", "plate from 40"
    assert one(ctx("WARRIOR", worn=20), sub=1, **chest)[1] == "bags", "higher item level: for you to check"
    assert one(ctx("HUNTER"), sub=2, **chest)[1] == "bags" and one(ctx("HUNTER", level=40, worn=30), sub=2, **chest)[1] == "sell"
    assert one(ctx("MAGE"), sub=1, cls=4, loc="INVTYPE_CLOAK", ilvl=30)[1] == "bags"
    # stats; hybrids by the role setting
    assert one(ctx("WARRIOR"), sub=4, stats=["INT"], **chest)[1] == "sell" and one(ctx("WARRIOR"), sub=4, stats=["STR", "INT"], **chest)[1] == "bags"
    assert one(ctx("DRUID"), sub=2, stats=["INT"], **chest)[1] == "bags"
    assert one(ctx("DRUID", role="melee"), sub=2, stats=["INT"], **chest)[1] == "sell"
    # against what you wear
    assert one(ctx(worn=30), sub=2, cls=4, loc="INVTYPE_CHEST", ilvl=20)[1] == "sell"
    assert one(ctx(worn=30), sub=2, cls=4, loc="INVTYPE_CHEST", ilvl=27)[1] == "bags"
    # sold only when clearly worse: 10 levels below, and with no effect of its own
    assert one(ctx(worn=30), sub=2, cls=4, loc="INVTYPE_CHEST", ilvl=21)[1] == "bags"
    doubt = item(cls=4, sub=2, loc="INVTYPE_CHEST", ilvl=20)
    doubt.f.effect = True
    decide(ctx(worn=30), doubt)
    assert doubt.place == "bags" and doubt.check and "Check if it's better." in doubt.reason, doubt.reason
    assert one(ctx(worn=30), sub=2, cls=4, loc="INVTYPE_CHEST", ilvl=35)[1] == "bags"
    assert one(ctx(), sub=2, cls=4, loc="INVTYPE_CHEST", ilvl=35, req=40)[1] == "bank"
    assert one(ctx(), sub=2, cls=4, loc="INVTYPE_CHEST", red={"other": "Plate"})[1] == "sell"
    # recipes
    assert one(ctx(), cls=9, red={"known": True})[1] == "sell"
    assert one(ctx(profs=["Tailoring"]), cls=9, red={"skill": "Tailoring"})[1] == "bank"
    assert one(ctx(), cls=9, red={"skill": "Tailoring"})[1] == "sell"
    assert one(ctx(), cls=9)[1] == "bags"
    # materials: by profession, then by what your recipes still use
    assert one(ctx(), itemID=2589, cls=7, sub=5) == ("cloth", "sell")
    assert one(ctx(profs=["First Aid"]), itemID=2589, cls=7, sub=5) == ("cloth", "bank")
    tail = ctx(profs=["Tailoring"], mats={"Tailoring": [2589]})
    assert one(tail, itemID=2589, cls=7, sub=5)[1] == "bank" and one(tail, itemID=2592, cls=7, sub=5)[1] == "sell"
    assert one(ctx(profs=["Alchemy"]), cls=7, sub=9)[1] == "bank" and one(ctx(profs=["Tailoring"]), cls=7, sub=9)[1] == "sell"
    e = item(itemID=2589, cls=7, sub=5)
    decide(ctx(), e)
    assert e.sellTo == "ah", "tradable materials go to the auction house"
    # camping: needs the profession of the camp object
    assert one(ctx(), itemID=279957, cls=0, sub=8, red={"skill": "Cooking"}) == ("camping", "sell")
    assert one(ctx(profs=["Cooking"]), itemID=279957, cls=0, sub=8, red={"skill": "Cooking"}) == ("camping", "bank")
    assert one(ctx(profs=["Cooking"]), itemID=279957, cls=0, sub=8, count=1) == ("camping", "bags")
    assert one(ctx(), itemID=211527, cls=15) == ("camping", "bags")
    print("ok: rules for classes, professions and levels")

    # pockets: a Coffer keeps an item where it is, never sold
    def placed(e, **kw):
        decide(ctx(**kw), e)
        return e.place
    cloth = lambda: item(itemID=2589, cls=7, sub=5)
    assert placed(cloth(), pockets=[pocket("coffer", [2589])]) == "stay"
    assert placed(cloth(), pockets=[pocket("coffer", [2589], live=[])]) == "stay", "Keep counts in every loadout"
    e = item(itemID=2592, cls=7, sub=5)
    assert placed(e, pockets=[pocket("coffer", [2589])]) == "sell" and not e.yours, "not in it: automatic"
    # a Pouch takes it out in its loadouts, and sends it to the bank in the others
    assert placed(cloth(), pockets=[pocket("pouch", [2589], live=["quest"])]) == "bags"
    assert placed(cloth(), pockets=[pocket("pouch", [2589], live=["quest"])], mode="raid") == "bank"
    # the put-away kinds: bank, bank, sold; not living in the loadout: Bag Buddy decides
    assert placed(cloth(), pockets=[pocket("stash", [2589])]) == "bank"
    assert placed(cloth(), pockets=[pocket("hoard", [2589])]) == "bank", "a Send list with no one: in the bank"
    e = cloth()
    assert placed(e, pockets=[pocket("hoard", [2589], to=["Bob"])]) == "send" and e.sendTo == "Bob" and e.sendName, "sent to a friend"
    # several people on one Send list share it: they take turns (owner, 0.1.284)
    two = pocket("hoard", [2589], to=["Bob", "Ann"])
    ents = [cloth() for _ in range(4)]
    decide(ctx(pockets=[two]), *ents)
    assert sorted(x.sendTo for x in ents) == ["Ann", "Ann", "Bob", "Bob"], [x.sendTo for x in ents]
    assert placed(item(itemID=2589, cls=7, sub=5, quality=1), pockets=[pocket("trade", [2589])]) == "sell"
    assert placed(cloth(), pockets=[pocket("stash", [2589], live=["raid"])]) == "sell", "not living here"
    assert placed(item(itemID=2589, cls=7, sub=5, quality=1), pockets=[pocket("trade", [2589], live=[])]) == "sell", "Sell counts in every loadout"
    # the item beats its category; a Pouch beats the put-away kinds at the same level
    e0 = cloth(); decide(ctx(), e0); grp = e0.group
    assert placed(cloth(), pockets=[pocket("stash", groups=[grp]), pocket("trade", [2589])]) == "sell"
    assert placed(cloth(), pockets=[pocket("trade", groups=[grp]), pocket("stash", [2589])]) == "bank"
    assert placed(cloth(), pockets=[pocket("stash", [2589]), pocket("pouch", [2589], live=["quest"])]) == "bags"
    assert placed(cloth(), pockets=[pocket("pouch", [2589], live=["raid"]), pocket("stash", [2589])]) == "bank"
    # a Coffer only protects: with a Trade Bag it stays, with a Stash it goes to the bank
    assert placed(cloth(), pockets=[pocket("trade", [2589]), pocket("coffer", [2589])]) == "stay"
    assert placed(cloth(), pockets=[pocket("stash", [2589]), pocket("coffer", [2589])]) == "bank"
    # how an item looks while you arrange pockets: the deciding pocket's colour, the others as marks
    pk = lua.table_from([pocket("stash", [2589]), pocket("coffer", [2589]), pocket("trade", groups=[grp])])
    kind, live, others = ns.PocketLook(pk, 2589, grp, "quest")
    assert kind == "stash" and live and sorted(others.values()) == ["coffer", "trade"], (kind, list(others.values()))
    kind, live, others = ns.PocketLook(lua.table_from([pocket("pouch", [2589], live=["raid"])]), 2589, grp, "quest")
    assert kind == "pouch" and not live
    assert ns.PocketLook(pk, 7, "food", "quest") is None
    assert tuple(ns.PocketOfKind(pk, "trade", 2589, grp, "quest")) == (True, True)
    assert tuple(ns.PocketOfKind(lua.table_from([pocket("pouch", [2589], live=["raid"])]), "pouch", 2589, grp, "quest")) == (True, False)
    assert tuple(ns.PocketOfKind(pk, "pouch", 2589, grp, "quest")) == (False, False)
    # every kind has its Other pocket (a Send list has whom: none), never dissolved; Keep = the Coffer's Other
    assert len(ns.Pockets()) == 4 and ns.PocketsOf("trade")[1].fixed and len(ns.PocketsOf("hoard")) == 0
    ns.DeletePocket(ns.OtherPocket("stash"))
    assert ns.OtherPocket("stash")
    ns.SetKept(2589, True)
    assert ns.IsKept(2589) and len(ns.PocketsOf("coffer")) == 1 and ns.OtherPocket("coffer")["items"][2589]
    ns.SetKept(2589, False)
    assert not ns.IsKept(2589)
    # (owner, 0.1.356) on any list, never thrown away
    assert not ns.OnAList(2589)
    ns.PocketAdd(ns.OtherPocket("stash"), 2589)
    assert ns.OnAList(2589), "on a Bank list: yours, not thrown away"
    ns.PocketRemoveItem(ns.OtherPocket("stash"), 2589)
    assert not ns.OnAList(2589)
    p = ns.NewPocket("pouch")
    assert not p.live["quest"] and ns.NewPocket("stash").live["raid"], "a Pouch lives nowhere at first"
    assert ns.PocketsOf("stash")[2]["fixed"] and not ns.PocketsOf("stash")[1]["fixed"], "the Other pocket comes last"
    for q in list(ns.Pockets().values()):
        ns.DeletePocket(q)
    assert len(ns.Pockets()) == 4
    print("ok: pockets")

    # auction house prices: the cheap end of a scan, without a troll's 1c auction
    sp = lambda lst: ns.ScanPrice(lua.table_from([lua.table_from(x) for x in lst]))
    assert sp([[1, 1], [100, 20], [105, 20], [500, 5]]) == (100, 4), sp([[1, 1], [100, 20], [105, 20], [500, 5]])
    assert sp([[50, 1]]) == (50, 1)
    assert sp([[1, 1], [100000, 1], [110000, 1]]) == (100000, 3), "gear: one piece at 1c is a troll"
    assert sp([[100, 5], [110, 5], [300, 5], [310, 5]])[0] in (100, 105), sp([[100, 5], [110, 5], [300, 5], [310, 5]])
    assert sp([[2000, 1]] * 4 + [[15000, 1]] * 20)[0] == 2000, "a crowd of cheap ones is the market, not the jokes"
    est = lambda d, today=100: ns.EstimatePrice(lua.table_from({k: lua.table_from(v) for k, v in d.items()}), today)
    assert est({100: [200, 1]}) is None, "one auction seen: no price"
    assert est({100: [200, 5]}) == 200
    assert est({100: [200, 5], 99: [210, 5], 98: [190, 5], 97: [900, 5]}) in range(195, 206), "an odd day is ignored"
    up = est({100: [300, 5], 99: [270, 5], 98: [240, 5], 97: [210, 5], 96: [180, 5]})
    assert 270 <= up <= 300, ("a rising price is followed, within what was seen", up)
    assert est({80: [200, 5]}) is None, "older than two weeks: forgotten"
    # vendor or auction house
    sold = lambda c, **kw: (lambda e: (decide(c, e), e.sellTo)[1])(item(**kw))
    armor = dict(itemID=900, cls=4, sub=1, loc="INVTYPE_CHEST", quality=2, price=100, req=1)
    assert sold(ctx("WARRIOR", worn=30, ah={900: 1000}), **armor) == "ah"
    assert sold(ctx("WARRIOR", worn=30, ah={900: 110}), **armor) == "vendor", "not worth the auction house"
    assert sold(ctx("WARRIOR", worn=30, ah={900: 1000}), bound=True, **armor) == "vendor", "soulbound"
    assert sold(ctx("WARRIOR", worn=30), **armor) == "ah", "no prices yet: by kind"
    cloth = dict(itemID=2589, cls=7, sub=5, price=13, stack=20)
    assert sold(ctx(ah={2589: 20}), count=1, **cloth) == "vendor", "a few copper more is not worth it"
    assert sold(ctx(ah={2589: 60}), count=20, **cloth) == "ah"
    # the bar grows with your money: 20 Light Leather, 4s 22c more at auction
    leather = dict(itemID=2318, cls=7, sub=6, price=15, stack=20, count=20)
    assert sold(ctx(ah={2318: 38}, money=100000), **leather) == "ah", "0.1% of 10 gold is 1s"
    e = item(**leather)
    decide(ctx(ah={2318: 38}, money=100000, share=1), e)
    assert e.sellTo == "vendor" and "Only" in e.reason and "more at auction" in e.reason, e.reason
    assert ns.AHMinGain(0, 2) == 100, "at least 1 silver"
    print("ok: auction house prices")
    # a two-hander in your hand: the off hand is not an empty slot, a one-hander is compared with it
    lua.execute("""SAVED_LINK, SAVED_INSTANT, SAVED_DETAIL = GetInventoryItemLink, C_Item.GetItemInfoInstant, C_Item.GetDetailedItemLevelInfo
        GetInventoryItemLink = function(unit, slot) if slot == 16 then return "staff" end end
        C_Item.GetItemInfoInstant = function() return 1, "", "", "INVTYPE_2HWEAPON" end
        C_Item.GetDetailedItemLevelInfo = function() return 30 end""")
    assert ns.EquippedIlvl("INVTYPE_WEAPON") == 30 and ns.EquippedIlvl("INVTYPE_SHIELD") == 30
    lua.execute("C_Item.GetItemInfoInstant = function() return 1, '', '', 'INVTYPE_WEAPON' end")
    assert ns.EquippedIlvl("INVTYPE_SHIELD") is None, "one-hander: the off hand is empty"
    lua.execute("GetInventoryItemLink, C_Item.GetItemInfoInstant, C_Item.GetDetailedItemLevelInfo = SAVED_LINK, SAVED_INSTANT, SAVED_DETAIL")
    # a weapon you can learn stays in the bank until it is worse than what you wear; one you can't is sold
    druid = ctx(cls="DRUID", level=30)
    assert one(druid, cls=2, sub=6, loc="INVTYPE_2HWEAPON", ilvl=200, red={"weapon": "Polearm"}) == ("weapon", "bank")
    assert one(druid, cls=2, sub=8, loc="INVTYPE_2HWEAPON", ilvl=200, red={"other": "Two-Hand", "weapon": "Sword"}) == ("weapon", "sell")
    assert one(druid, cls=2, sub=6, loc="INVTYPE_2HWEAPON", ilvl=200, red={"other": "Classes: Hunter", "restricted": True}) == ("weapon", "sell")
    # camp recipes: their materials, and what you make those from, are kept however grey they are
    recipes = lua.eval("""{ [1] = { out = 279979, reagents = { 2318 }, camp = true, prof = "Leatherworking" },
        [2] = { out = 279960, reagents = { 1251 }, camp = true, prof = "First Aid" },
        [3] = { out = 1251, reagents = { 2589 }, prof = "First Aid" } }""")
    both = ns.CampMats(recipes, lambda p: True)
    assert both[2318] and both[1251] and both[2589]
    assert not ns.CampMats(recipes, lambda p: p == "Leatherworking")[2589], "no First Aid: linen is not camp material"
    c = ctx(profs=())
    c.campMats = both
    stacks = [item(itemID=2318, cls=7, sub=6, stack=20, count=20) for _ in range(3)]
    decide(c, *stacks)
    # only for crafting: a questing pack leaves them in the bank, the Crafting one carries them
    assert [(e.group, e.place) for e in stacks] == [("campmats", "bank")] * 3, [(e.group, e.place) for e in stacks]
    assert ns.GROUP["campmats"].craft == -1
    print("ok: camp materials")

    # Crafting fills the bags; only Questing and Raid keep free space
    assert ns.FreePercent("craft") == 0 and ns.FreePercent("quest") == 20
    assert not ns.HasFreeSpace("craft") and ns.HasFreeSpace("raid")
    assert ns.KeptSlots(10)[0] < ns.KeptSlots(20)[0]

    # tooltip reasons: one line per sentence (numbers like 1.5 stay whole)
    lines = lambda s: list(ns.ReasonLines(s).values())
    assert lines("Your recipes don't need it. Only 1.5 more at the auction house.") == ["Your recipes don't need it.", "Only 1.5 more at the auction house."]
    assert lines("One of your best.") == ["One of your best."] and lines(None) == []

    # Make Room: junk, then what you'd sell, auction items, the bank; never what you keep
    tier = lambda **kw: ns.RoomTier(lua.table(**dict(dict(quality=1), **kw)))
    assert tier(quality=0, place="sell", group="junk") == 1
    assert tier(place="sell", sellTo="vendor", group="armor") == 2 and tier(place="sell", sellTo="ah", group="cloth") == 3
    assert tier(place="bank", group="cloth") == 4
    assert tier(place="bags", group="food") is None and tier(place="stay", group="other") is None
    assert tier(place="stay", group="quest", quest=True) is None
    # what you keep: not suggested, even grey
    assert tier(place="stay", group="cloth", yours=True) is None and tier(quality=0, place="stay", group="junk", yours=True) is None
    entry = lambda t, value, slot: lua.table(tier=t, value=value, bag=0, slot=slot)
    order = sorted([entry(2, 60, 2), entry(4, 1, 4), entry(2, 5, 1), entry(1, 900, 3)],
                   key=functools.cmp_to_key(lambda a, b: -1 if ns.RoomLess(a, b) else (1 if ns.RoomLess(b, a) else 0)))
    assert [e.slot for e in order] == [3, 1, 2, 4], [e.slot for e in order]
    print("ok: make room")

    # Pack Bags: what moves in each phase
    def pe(place, inBank, group="other", sellTo=None):
        return lua.table(place=place, inBank=inBank, group=group, sellTo=sellTo)
    things = [pe("bank", False, "cloth"), pe("sell", False, "cloth", "ah"), pe("sell", False, "junk", "vendor"),
              pe("stay", False), pe("bags", True, "healing"), pe("bags", True, "food"), pe("sell", True, "armor", "vendor"),
              pe("bags", False, "hearthstone")]
    room = lua.table(bags=10, bank=10, keepFree=0)
    moved = lambda phase, r=room: [(e.place, e.group) for e in ns.PlanPack(phase, lua.table_from(things), r).values()]
    assert moved("stash") == [("sell", "cloth"), ("bank", "cloth")] or set(moved("stash")) == {("bank", "cloth"), ("sell", "cloth")}
    assert moved("take") == [("bags", "food"), ("bags", "healing"), ("sell", "armor")], moved("take")
    assert moved("take", lua.table(bags=3, bank=0, keepFree=2)) == [("bags", "food")], "keeps free space"
    # (owner, 0.1.340) "Leave where it is" too: Selling empties the bags of all it does not sell
    assert set(moved("clear")) == {("bank", "cloth"), ("bags", "hearthstone"), ("stay", "other")}, "a sell run banks what you keep"
    parked = lua.table(place="stay", inBank=True, group="other", parked=True)
    assert [e.place for e in ns.PlanPack("take", lua.table_from([parked, pe("stay", True)]), room).values()] == ["stay"], \
        "the next pack takes back what Selling parked, nothing else that stays"
    assert moved("fetch") == [("sell", "armor")]
    print("ok: pack bags plan")

    # ------------------------------------------------------------------
    # end to end: Bag Buddy's order in real (mock) bags
    # ------------------------------------------------------------------
    lua.execute("""
        SIZES = { [0] = 16, [1] = 0, [2] = 0, [3] = 0, [4] = 0 }
        for b = 0, 6 do BAGS[b] = {} end
        BAGFLAGS = {}
        local list = {
            { 4775, "Cracked Bill", 15, 0, 0, 5 },
            { 118, "Minor Healing Potion", 0, 1, 1, 5, 5, 1, nil, 439 },
            { 2589, "Linen Cloth", 7, 5, 1, 20 },
            { 929, "Healing Potion", 0, 1, 1, 5, 22, 16, nil, 440 },
            { 2459, "Swiftness Potion", 0, 1, 1, 5, 15, 20 },
            { 3192, "Sword", 2, 8, 2, 1, 12, 7, "INVTYPE_2HWEAPON" },
            { 1710, "Greater Healing Potion", 0, 1, 1, 5, 31, 21, nil, 441 },
            { 5838, "Kodo Skin Scroll", 12, 0, 1, 1 },
            { 3827, "Mana Potion", 0, 1, 1, 5, 22, 16, nil, 437 },
            { 159, "Refreshing Spring Water", 0, 5, 1, 20, 5, 16, nil, 430 },
            { 279981, "Basic Campfire Kit", 0, 8, 1, 1 },
            { 117, "Tough Jerky", 0, 5, 1, 20, 5, 16, nil, 433 },
            { 211527, "Cozy Sleeping Bag", 15, 0, 3, 1 },
            { 6948, "Hearthstone", 15, 0, 1, 1 },
            { 2901, "Mining Pick", 2, 14, 1, 1, 4, 1, "INVTYPE_WEAPONMAINHAND" },
        }
        function GetProfessions() return 1 end
        function GetProfessionInfo(i) return "Mining", nil, 100, 150, nil, nil, 186 end
        for i, d in ipairs(list) do
            ITEMS[d[1]] = { name = d[2], class = d[3], sub = d[4], quality = d[5], stack = d[6], ilvl = d[7],
                            req = d[8], loc = d[9], spell = d[10] }
            BAGS[0][i] = { itemID = d[1], count = d[1] == 1710 and 3 or d[1] == 929 and 5 or 1 }
        end
    """)
    ns.ForgetFacts()
    ns.StartSort("bags")
    drive()
    names = lambda bag: [g.ITEMS[g.BAGS[bag][s].itemID].name if g.BAGS[bag][s] else None for s in range(1, g.SIZES[bag] + 1)]
    got = names(0)
    # (owner, 0.1.279: Hearthstone, sleeping bag, campfire, camp, gathering tools, food, drink, healing,
    # mana, then quest items; the sword, gear to check, after them)
    assert got[:11] == ["Hearthstone", "Cozy Sleeping Bag", "Basic Campfire Kit", "Mining Pick",
                        "Tough Jerky", "Refreshing Spring Water", "Greater Healing Potion", "Healing Potion",
                        "Mana Potion", "Kodo Skin Scroll", "Sword"], got
    assert got[-4:] == ["Swiftness Potion", "Linen Cloth", "Minor Healing Potion", "Cracked Bill"], got
    sorted_line = [m for m in g.PRINTED.values() if "sorted:" in m][-1]
    moves = int(re.search(r"(\d+) moves", sorted_line).group(1))
    print("ok: Bag Buddy's order (%d moves)" % moves)

    # your own order: quest items right after the camping things
    for _ in range(40):
        lst = list(ns.GroupList().values())
        i = lst.index("quest")
        if i > lst.index("gathering") + 1:
            ns.MoveGroup("quest", lst[i - 1])
    assert ns.GroupRank("quest") == ns.GroupRank("gathering") + 1
    ns.StartSort("bags")
    drive()
    assert names(0)[:6] == ["Hearthstone", "Cozy Sleeping Bag", "Basic Campfire Kit", "Mining Pick", "Kodo Skin Scroll", "Sword"], names(0)
    # the nine "<Class> items" groups are one row of the order, and rank with it
    assert "for_MAGE" not in lst and "otherclass" in lst and ns.GroupRank("for_MAGE") == ns.GroupRank("otherclass")
    db.groupOrder = None
    print("ok: custom order")

    # a list of entries sorted the way the bags lie: the sleeping bag before the campfire kit
    lst = ns.Evaluate(lua.table(0))
    camp = lua.table_from([e for e in lst.values() if e.group == "camping"])
    ns.SortAsBags(camp, lua.eval("function(e) return e end"))
    assert [e.itemID for e in camp.values()][:2] == [211527, 279981], [e.itemID for e in camp.values()]
    print("ok: list in bag order")

    # ------------------------------------------------------------------
    # at the bank: Pack Bags, a sell run, Pack Bags again
    # ------------------------------------------------------------------
    lua.execute("""
        SIZES = { [0] = 6, [1] = 0, [2] = 0, [3] = 0, [4] = 0, [6] = 6 }
        for b = 0, 6 do BAGS[b] = {} end
        BankFrame = { IsShown = function() return true end, GetActiveBankType = function() return 0 end }
        Enum.BankType = { Character = 0, Account = 1 }
        C_Bank = { FetchPurchasedBankTabData = function(t) if t == 0 then return { { ID = 6 } } end return {} end }
        BAGS[0][1] = { itemID = 2589, count = 20 }   -- cloth, no profession: sell at the auction house
        BAGS[0][2] = { itemID = 4775, count = 1 }    -- junk
        BAGS[6][1] = { itemID = 929, count = 5 }     -- healing potions, wanted in the bags
        BAGS[6][2] = { itemID = 6948, count = 1 }
    """)
    ids = lambda bag: sorted(it.itemID for it in g.BAGS[bag].values() if it)
    ns.Pack("pack")
    drive()
    assert ids(0) == [929, 4775, 6948] and ids(6) == [2589], (ids(0), ids(6))
    ns.Pack("sell")
    drive()
    assert ids(0) == [2589, 4775] and ids(6) == [929, 6948], (ids(0), ids(6))
    assert g.BAGS[6][1].itemID == 6948, "the Hearthstone at the top left of the bank"
    assert g.BAGS[0][1].itemID == 2589, "sell run: auction items from the top"
    ns.Pack("pack")
    drive()
    assert ids(0) == [929, 4775, 6948] and ids(6) == [2589], (ids(0), ids(6))
    print("ok: pack bags and sell run")

    # both sides full: a sell run swaps places (0.1.264: it banked only what fit, then took the
    # items to sell out and left the bank's slots empty)
    lua.execute("""
        SIZES[0], SIZES[6] = 2, 2
        for b = 0, 6 do BAGS[b] = {} end
        BAGS[0][1] = { itemID = 929, count = 5 }
        BAGS[0][2] = { itemID = 6948, count = 1 }
        BAGS[6][1] = { itemID = 2589, count = 20 }
        BAGS[6][2] = { itemID = 4775, count = 1 }
    """)
    ns.Pack("sell")
    drive()
    assert ids(0) == [2589, 4775] and ids(6) == [929, 6948], (ids(0), ids(6))
    ns.Pack("pack")
    drive()
    assert ids(0) == [929, 6948] and ids(6) == [2589, 4775], (ids(0), ids(6))
    lua.execute("SIZES[0], SIZES[6] = 6, 6")
    print("ok: full bags and bank swap")

    # what you'd sell to a vendor: left in the bank for a raid, taken along questing and crafting
    def plan_pack(phase, mode):
        items = lua.table_from([lua.table(inBank=phase == "take", place="sell", sellTo="vendor", group="junk", order=1),
                                lua.table(inBank=phase == "take", place="bags", group="food", order=2)])
        moved = ns.PlanPack(phase, items, lua.table(bags=5, bank=5, keepFree=0), mode)
        return [e.group for e in moved.values()]
    assert plan_pack("stash", "raid") == ["junk"] and plan_pack("stash", "quest") == []
    assert plan_pack("take", "raid") == ["food"]
    assert plan_pack("take", "quest") == ["food", "junk"] and plan_pack("take", "craft") == ["food", "junk"]
    # what you send waits in the bank; the mail run takes it out (owner, 0.1.276)
    def post(phase, inBank, mode="quest"):
        items = lua.table_from([lua.table(inBank=inBank, place="send", group="cloth", order=1),
                                lua.table(inBank=inBank, place="bank", group="metal", order=2)])
        moved = ns.PlanPack(phase, items, lua.table(bags=5, bank=5, keepFree=0), mode)
        return [e.group for e in moved.values()]
    assert post("stash", False) == ["metal"] and post("take", True) == [], "carried, it goes at the next mailbox"
    assert post("keep", False) == ["metal"] and post("post", True) == ["cloth"] and post("fetch", True) == []
    print("ok: junk by loadout")

    # Send to: what you'd sell, when another of your characters uses it
    def entry(**kw):
        base = dict(place="sell", itemID=2589, quality=1, f=lua.table(classID=7, red=lua.table()))
        base.update(kw)
        return lua.table(**base)
    alt = lua.table(key="Alt-Realm", name="Alt", profs=lua.table(Tailoring=50),
                    mats=lua.table(Tailoring=lua.table_from({2589: True, 2592: "later"})))
    sctx = lua.table(others=lua.table_from([alt]))
    to, name, why = ns.SendTo(entry(), sctx)
    assert to == "Alt-Realm" and name == "Alt" and "Tailoring" in why, (to, why)
    assert ns.SendTo(entry(itemID=2592), sctx)[2] and "to learn" in ns.SendTo(entry(itemID=2592), sctx)[2]
    assert ns.SendTo(entry(bound=True), sctx) is None and ns.SendTo(entry(place="bank"), sctx) is None
    assert ns.SendTo(entry(yours=True), sctx) is None and ns.SendTo(entry(quality=0), sctx) is None
    assert ns.SendTo(entry(itemID=7), sctx) is None
    recipe = entry(itemID=99, f=lua.table(classID=9, red=lua.table(skill="Tailoring")))
    assert "can learn" in ns.SendTo(recipe, sctx)[2]
    # only for another class: that class's category, sent to a character of that class; a lockbox
    # for a rogue (owner, 0.1.272)
    tome = item(itemID=50, cls=15, sub=0)
    tome.f.classes = lua.table_from(["MAGE"])
    assert decide(ctx(cls="WARRIOR"), tome)[0] == ("for_MAGE", "sell")
    mine = item(itemID=50, cls=15, sub=0)
    mine.f.classes = lua.table_from(["MAGE"])
    assert decide(ctx(cls="MAGE"), mine)[0][0] != "for_MAGE"
    box = item(itemID=51, cls=15, sub=0)
    box.f.locked = True
    assert decide(ctx(cls="ROGUE"), box)[0] == ("lockbox", "bags")
    box = item(itemID=51, cls=15, sub=0)
    box.f.locked = True
    assert decide(ctx(cls="WARRIOR"), box)[0] == ("lockbox", "stay")
    mage = lua.table(key="M-R", name="Mia", **{"class": "MAGE"})
    rogue = lua.table(key="R-R", name="Rex", **{"class": "ROGUE"})
    two = lua.table(others=lua.table_from([mage, rogue]))
    t = entry(itemID=50, f=lua.table(classID=15, red=lua.table(), classes=lua.table_from(["MAGE"])))
    assert ns.SendTo(t, two)[1] == "Mia"
    b = entry(itemID=51, place="stay", group="lockbox", f=lua.table(classID=15, red=lua.table()))
    assert ns.SendTo(b, two)[1] == "Rex"
    print("ok: send to another character")

    # at the mailbox: by whom, a character of yours by name only, a friend as typed
    chars = lua.table_from({"Alt Stone-Realm": lua.table(name="Alt Stone"), "Old-Realm": lua.table(name="Old", short="Old")})
    assert ns.MailName("Alt Stone-Realm", chars) == "Alt" and ns.MailName("Old-Realm", chars) == "Old"
    assert ns.MailName("Bob", chars) == "Bob"
    ents = lua.table_from([lua.table(place="send", sendTo="Bob", sendName="Bob", itemID=1),
                           lua.table(place="send", sendTo="Alt Stone-Realm", sendName="Alt Stone", itemID=2),
                           lua.table(place="send", sendTo="Alt Stone-Realm", sendName="Alt Stone", itemID=3),
                           lua.table(place="send", sendTo="Bob", bound=True, itemID=4),
                           lua.table(place="sell", itemID=5)])
    mp = list(ns.MailPlan(ents, chars).values())
    assert [g.name for g in mp] == ["Alt", "Bob"] and len(list(mp[0]["items"].values())) == 2 and len(list(mp[1]["items"].values())) == 1
    print("ok: mail plan")

    # an active quest item: banked by a sell run and a Crafting pack, taken back by the other packs
    def quest_item(inBank, active):
        return lua.table_from([lua.table(inBank=inBank, place="stay", group="quest", active=active, order=1)])
    room5 = lua.table(bags=5, bank=5, keepFree=0)
    count = lambda phase, items, mode=None: len(list(ns.PlanPack(phase, items, room5, mode).values()))
    assert count("clear", quest_item(False, True)) == 1 and count("stash", quest_item(False, True), "craft") == 1
    assert count("take", quest_item(True, True), "quest") == 1 and count("take", quest_item(True, True), "raid") == 1
    assert count("take", quest_item(True, True), "craft") == 0
    assert count("clear", quest_item(False, None)) == 1 and count("take", quest_item(True, None), "quest") == 0
    print("ok: active quest items come back")

    # the bank is remembered: its items are listed (and get places) with the bank closed
    ns.RememberBank()
    held = ids(6)
    lua.execute("SAVED_BANKFRAME = BankFrame; BankFrame = nil")
    kept = ns.RememberedBank()
    assert sorted(e.itemID for e in kept.values()) == held, held
    # and its shape, for the bank view: the bags in order, their sizes, every item in its slot
    shape = ns.BankLayout("char")
    assert shape.tabs[1].bag == 6 and shape.tabs[1].size == 6, shape.tabs[1]
    assert sorted(e.itemID for slots in shape["items"].values() for e in slots.values()) == held
    assert ns.BankLayout("warband") is None
    # your bags are remembered too, per character: the view of your other characters' items
    ns.RememberBags()
    bags = ns.BankLayout("bags")
    assert bags.tabs[1].bag == 0 and list(bags["items"].values()), bags.tabs[1]
    assert len(list(ns.OtherCharacters().values())) == 0
    ns.db.bags["Alt-Realm"] = ns.db.bags[ns.CharKey()]
    ns.db.chars["Alt-Realm"] = lua.table(name="Alt", realm="Realm", **{"class": "MAGE"})
    alts = list(ns.OtherCharacters().values())
    assert len(alts) == 1 and alts[0].name == "Alt" and ns.BankLayout("bags", "Alt-Realm")
    assert ns.BankLayout("char", "Alt-Realm") is None

    # /bab debug: every item with its facts and each loadout's verdict, plain values only
    dump = ns.DebugDump()
    assert not list(dump.errors.values()), list(dump.errors.values())
    slots = list(dump["items"].slots.values())
    assert slots and all(s.verdict.quest.place and s.verdict.craft.group for s in slots)
    assert all(dump["items"].facts[s.itemID] for s in slots), [s.itemID for s in slots]
    assert ns.db.debug.when is not None

    # the amounts you set (the Settings tab's Packing section)
    ns.SetAmount("food", "quest", 3)
    assert ns.Amount("food", "quest") == 3 and ns.Amount("food", "raid") == 1
    ns.SetAmount("food", "quest", 1)   # (Bag Buddy's own amount: nothing of yours to keep)
    assert ns.CustomAmount("food", "quest") is None
    every = ns.Evaluate(ns.CarriedBags(), None, kept)
    assert len([e for e in every.values() if e.bag == 6 and e.place]) == len(held)
    lua.execute("BankFrame = SAVED_BANKFRAME")
    print("ok: remembered bank")
    # what selling would bring: vendor prices in full, auction prices 20% less
    v = lambda to, ah: ns.SaleValue(lua.table(sellTo=to, count=10, f=lua.table(price=5)), ah)
    assert v("vendor", 100) == 50 and v("ah", 100) == 800 and v("ah", None) == 50 and v(None, 100) == 0
    every, bags, bank = ns.Worth()
    assert every == bags + bank
    print("ok: what selling would bring")

    # ------------------------------------------------------------------
    # the quest item review (Cleanup.lua)
    # ------------------------------------------------------------------
    def env(start=None, related=(), done=(), on=(), names=None, log=None, hasdb=True):
        return lua.table(
            hasDatabase=lambda: hasdb,
            logMention=lambda n, i=None: (log or {}).get(n),
            startQuest=lambda i: start,
            relatedQuests=lambda i: lua.table_from(list(related)) if related else None,
            isCompleted=lambda q: q in done,
            isOnQuest=lambda q: q in on,
            questName=lambda q: (names or {}).get(q),
        )
    def judge(it, e):
        r = ns.JudgeItem(lua.table(**it), e)
        if isinstance(r, tuple): r = r[0]
        return (r.confidence, r.reason) if r else None
    base = dict(itemID=1, isQuest=True)
    assert judge(dict(base, isActive=True), env()) is None, "active quest item must stay"
    assert judge(base, env(related=[10], done=[10], names={10: "Old Letter"}))[0] == "high"
    assert "Old Letter" in judge(base, env(related=[10], done=[10], names={10: "Old Letter"}))[1]
    assert judge(base, env(related=[10, 11], done=[10]))[0] == "medium"
    assert judge(base, env(related=[11]))[0] == "high", "quest item of a quest not in the log: leftover"
    assert judge(dict(itemID=1, isQuest=False), env(related=[11]))[0] == "low"
    assert judge(base, env(related=[11], hasdb=False))[0] == "medium", "without the database: medium"
    assert judge(base, env(related=[11], on=[11])) is None, "its quest is in the log: keep"
    assert judge(base, env(start=0))[0] == "medium", "Questie says 0 = no quest"
    assert judge(base, env(start=12)) is None, "starts a quest you have not done: keep"
    assert judge(base, env(start=12, done=[12]))[0] == "high"
    assert judge(dict(base, questID=13), env()) is None, "its quest is not done: keep"
    assert judge(dict(base, name="Bloodscalp Tusk"), env(log={"Bloodscalp Tusk": "Hunt for Yenniku"})) is None
    assert judge(base, env())[0] == "medium", "quest item with no known quest: medium"
    assert judge(dict(itemID=1, isQuest=False), env()) is None, "not a quest item at all"
    info = lambda **kw: lua.table(**{"itemID": 1, "isBound": True, "hasLoot": False, **kw})
    f = lambda **kw: lua.table(**{"classID": 15, "subClassID": 0, "quality": 1, "maxStack": 1, "price": 0,
                                  "equipLoc": "INVTYPE_NON_EQUIP_IGNORE", **kw})
    assert ns.NoKnownUse(info(), f()), "a lore item"
    assert not ns.NoKnownUse(info(hasLoot=True), f()) and not ns.NoKnownUse(info(), f(price=5))
    assert not ns.NoKnownUse(info(isBound=False), f()) and not ns.NoKnownUse(info(), f(maxStack=20))
    print("ok: quest item verdicts")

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
    assert list(ns.env.relatedQuests(5838).values()) == [1136]
    assert list(ns.env.relatedQuests(999).values()) == [7]
    g.QuestieLoader = None
    print("ok: quest index")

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
    assert ns.ItemSource(1) is None
    g.QuestieLoader = None
    print("ok: item source")

    plain = lambda s: re.sub(r"\|T.*?UI-(\w+)Icon.*?\|t", r"\1", s)
    assert plain(ns.Money(12345)) == "1Gold 23Silver 45Copper", plain(ns.Money(12345))
    assert plain(ns.Money(500)) == "5Silver" and plain(ns.Money(0)) == "0Copper"
    print("ok: money text")

    # the review list: notes, and "Keep" (= keep in bags)
    lua.execute("""
        SIZES = { [0] = 4, [1] = 0, [2] = 0, [3] = 0, [4] = 0 }
        for b = 0, 6 do BAGS[b] = {} end
        ITEMS[7001] = { name = "Old Note", class = 12, sub = 0, quality = 1, stack = 1 }
        BAGS[0][1] = { itemID = 7001, count = 1 }
    """)
    victim = 7001
    found = lambda: [e for e in ns.FindUnneeded().values() if e.itemID == victim]
    assert found() and found()[0].confidence == "medium", "a class 12 item with no known quest is listed"
    ns.NOTES[victim] = lua.table(verdict="junk", note="Worthless: test")
    assert found()[0].confidence == "high" and "Worthless" in found()[0].reason
    ns.NOTES[victim] = lua.table(verdict="keep", note="x")
    assert not found(), "keep verdict: never listed"
    ns.NOTES[victim] = None
    ns.SetKept(victim, True)
    assert not found(), "kept by you: not listed"
    ns.SetKept(victim, False)
    assert found(), "automatic again: listed"
    print("ok: notes and keep")

    # a quest item you can surely throw away: a red X, and the very end of the bags (after the junk)
    ns.NOTES[victim] = lua.table(verdict="junk", note="Worthless: test")
    lua.execute("BAGS[0][2] = { itemID = 4775, count = 1 }; BAGS[0][3] = { itemID = 6948, count = 1 }")
    ns.MarkDirty()
    assert ns.DiscardSet()[victim] and ns.PlaceOf(0, 1).discard, "marked"
    assert not ns.PlaceOf(0, 2).discard
    assert "Worthless" in ns.PlaceOf(0, 1).verdict.reason, "the tooltip's reason"
    ns.StartSort("bags")
    drive()
    assert [g.BAGS[0][i].itemID if g.BAGS[0][i] else None for i in range(1, 5)] == [6948, None, 4775, victim], \
        [g.BAGS[0][i].itemID if g.BAGS[0][i] else None for i in range(1, 5)]
    ns.NOTES[victim] = None
    print("ok: throw-away quest items")

    # a quest item a quest in your log uses: the yellow "!"
    lua.execute("""
        BAGS[0] = { { itemID = 7001, count = 1 } }
        local old = C_Container.GetContainerItemQuestInfo
        C_Container.GetContainerItemQuestInfo = function() return { isQuestItem = true, isActive = true } end
        TEST_RESTORE = function() C_Container.GetContainerItemQuestInfo = old end
    """)
    ns.MarkDirty()
    assert ns.PlaceOf(0, 1).active == "progress" and not ns.PlaceOf(0, 1).discard
    # ... the "?" once its quest only waits to be handed in
    lua.execute("""
        C_Container.GetContainerItemQuestInfo = function() return { isQuestItem = true, questID = 55 } end
        local old = C_QuestLog
        C_QuestLog = { IsOnQuest = function(q) return q == 55 end, IsComplete = function(q) return q == 55 end }
        TEST_QUEST = function() C_QuestLog = old end
    """)
    ns.MarkDirty()
    assert ns.PlaceOf(0, 1).active == "turnin", ns.PlaceOf(0, 1).active
    g.TEST_QUEST()
    g.TEST_RESTORE()
    ns.MarkDirty()
    assert not ns.PlaceOf(0, 1).active
    print("ok: active quest items")

    # the bank's buttons get our marks
    lua.execute("""
        local widget
        widget = function() return setmetatable({}, { __index = function(_, k)
            if tostring(k):find("^bagBuddy") then return nil end
            if k == "GetFrameLevel" then return function() return 1 end end
            return function() return widget() end
        end }) end
        local button = widget()
        rawset(button, "GetBankTabID", function() return 6 end)
        rawset(button, "GetContainerSlotID", function() return 1 end)
        local oldCreateFrame = CreateFrame
        CreateFrame = function() return widget() end
        BankPanel = { IsShown = function() return true end,
                      EnumerateValidItems = function() return next, { [button] = true }, nil end }
        TEST_RESTORE = function() CreateFrame = oldCreateFrame; BankPanel = nil end
    """)
    ns.RefreshMarks()
    g.TEST_RESTORE()
    print("ok: bank buttons")

    # a full auction house scan, as the game answers it (indexes from 0)
    lua.execute("""
        ITEMS[9001] = { name = "Silk", class = 7, sub = 5, quality = 1, stack = 20, price = 38 }
        AUCTIONS = { [0] = { 9001, 20, 2000 }, { 9001, 20, 2100 }, { 9001, 5, 5000 }, { 9001, 1, 1 } }
        AuctionHouseFrame = { IsShown = function() return true end }
        C_AuctionHouse = {
            ReplicateItems = function() REPLICATE_ASKED = true end,
            GetNumReplicateItems = function() return 4 end,
            GetReplicateItemInfo = function(i)
                local a = AUCTIONS[i]
                if not a then return nil end
                return "x", 1, a[2], 1, true, 1, nil, 0, 0, a[3], 0, nil, nil, "Seller", nil, 0, a[1], true
            end,
        }
    """)
    ns.ScanAuctions()
    assert g.REPLICATE_ASKED and ns.IsScanningAuctions()
    assert ns.ScanProgress() is None, "waiting for the auction house"
    assert ns.ScanText() == "Waiting for data: 0 s", ns.ScanText()
    for fr in g.EVENT_FRAMES.values():
        if fr.events["REPLICATE_ITEM_LIST_UPDATE"] and fr.scripts["OnEvent"] is not None:
            fr.scripts["OnEvent"](fr, "REPLICATE_ITEM_LIST_UPDATE")
    assert ns.ScanProgress() == 0 and ns.ScanText() == "Scanning: 0%"
    steps = []
    while ns.IsScanningAuctions():
        for fr in [f for f in g.ALL_FRAMES.values() if f.scripts["OnUpdate"] is not None]:
            fr.scripts["OnUpdate"](fr, 0.1)
        steps.append(ns.ScanProgress())
    assert steps[0] == 90 and steps[-1] is None, steps
    assert not ns.IsScanningAuctions()
    assert ns.AHPrice(9001) == 100, ns.AHPrice(9001)
    assert any("4 auctions, 1 items" in m for m in g.PRINTED.values()), list(g.PRINTED.values())[-2:]
    assert ns.ScanWait() > 0 and ns.ScanText() == "Server limit: 15 min", ns.ScanText()
    # what a vendor sells is never worth more at the auction house (limited stock does not count)
    lua.execute("""
        GetMerchantNumItems = function() return 2 end
        GetMerchantItemID = function(i) return i == 1 and 9001 or 9002 end
        C_MerchantFrame = { GetItemInfo = function(i)
            return { price = 300, stackCount = 5, numAvailable = i == 1 and -1 or 1 } end }
    """)
    ns.LearnVendor()
    assert ns.AHPrice(9001) == 60 and ns.db.vendorSold[9002] is None, ns.AHPrice(9001)
    lua.execute("GetMerchantNumItems, GetMerchantItemID, C_MerchantFrame = nil, nil, nil")
    g.AuctionHouseFrame, g.C_AuctionHouse = None, None
    print("ok: auction house scan")

    # Make Room rows carry their group (Keep needs it); both list windows build and fill
    lua.execute("""
        SIZES = { [0] = 4, [1] = 0, [2] = 0, [3] = 0, [4] = 0 }
        for b = 0, 6 do BAGS[b] = {} end
        BAGS[0][1] = { itemID = 4775, count = 3 }
        BAGS[0][2] = { itemID = 7001, count = 1 }
        local widget
        widget = function() return setmetatable({}, { __index = function(_, k)
            if tostring(k):find("^bagBuddy") or k == "Inset" or k == "touched" or k == "url" then return nil end
            if k == "IsShown" or k == "IsMouseOver" then return function() return true end end
            if k == "GetText" then return function() return "" end end
            if k == "GetFrameLevel" then return function() return 1 end end
            if k:match("^%u") then return widget() end
        end, __call = function() return widget() end }) end
        local oldCreateFrame = CreateFrame
        CreateFrame = function() return widget() end
        PanelTemplates_TabResize, PanelTemplates_SetNumTabs, PanelTemplates_SetTab = function() end, function() end, function() end
        TEST_RESTORE = function() CreateFrame = oldCreateFrame end
    """)
    assert [e.group for e in ns.FindRoom().values()] == ["junk"], "Make Room entries need their group"
    lst = ns.CleanUpList()
    assert [e.section for e in lst.values()] == sorted(e.section for e in lst.values()), "by section"
    assert any(e.kind == "room" and e.section == 3 for e in lst.values()), "least valuable things last"
    ns.SetKept(2589, True)
    ns.OpenSettings()
    ns.OpenPacking()
    p = ns.NewPocket("hoard")
    ns.PocketAdd(p, 2589)
    ns.pocketKind = "hoard"
    ns.Fire("placesChanged")   # (the bags and the bank view with pocket borders)
    ns.pocketKind = None
    # Bank Buddy: the bank, your bags in the middle, the pockets on the right
    lua.execute("""
        BankFrame = CreateFrame()
        BB_CREATE = CreateFrame
        CreateFrame = function(...)
            local f, id = BB_CREATE(...), 0
            rawset(f, "SetID", function(_, v) id = v end)
            rawset(f, "GetID", function() return id end)
            rawset(f, "GetBankTabID", false)
            rawset(f, "GetContainerSlotID", false)
            rawset(f, "GetBagID", function() return 0 end)
            return f
        end
    """)
    ns.OpenBankBuddy()
    ns.ShowPocketKind("hoard")
    ns.ShowPocketKind("stash")   # (the Carry lists mirrored there)
    ns.ShowPocketKind(None)
    lua.execute("CreateFrame = BB_CREATE")
    opts = [(o.label, o.money) for o in ns.SellOptions().values()]
    assert opts[0][0] == "After selling" and len(opts) == 5 and all(m <= opts[0][1] for _, m in opts), opts
    assert not [m for m in g.PRINTED.values() if "Bank Buddy" in m], list(g.PRINTED.values())[-2:]
    ns.Fire("placesChanged")
    lua.execute("BankFrame = nil")
    ns.DeletePocket(p)
    ns.OpenOrder()
    ns.SetKept(2589, False)
    ns.ShowWelcome()
    ns.ToggleBankView()
    ns.Fire("placesChanged")   # (the mock's windows are always shown: this fills the bank view)
    ns.ShowItems("Alt-Realm")          # another character: its bags, no marks
    ns.ShowItems(None, "warband")
    money, bags, bank = ns.Purse()
    assert money is not None and bags is not None and bank is not None
    assert ns.Purse("Nobody-Realm") is None
    # a level picked in the settings waits for a reload
    saved, was = db.level, ns.Mode()
    ns.PickLevel("sidekick")
    assert db.nextLevel == "sidekick" and ns.Mode() == was
    ns.PickLevel(was)
    assert db.nextLevel is None
    db.level = saved
    ns.NOTES[7001] = lua.table(verdict="junk", note="Worthless: test")
    ns.OpenCleanup()
    ns.NOTES[7001] = None
    # the loot swap window: one item, full bags (the mock has no free slot)
    lua.execute("""
        GetNumLootItems = function() return 1 end
        GetLootSlotType = function() return 1 end
        GetLootSlotInfo = function() return 134400, "Linen Cloth", 1, nil, 1, false, false end
        GetLootSlotLink = function() return 2589 end
    """)
    ns.RefreshLootSwap()
    lua.execute("GetNumLootItems = function() return 0 end")
    g.TEST_RESTORE()
    assert not [m for m in g.PRINTED.values() if "could not build" in m], list(g.PRINTED.values())
    print("ok: list windows")

    # the loot swap: what fits (stacks you have, the reagent bag, a free slot) and the pairing
    L = lambda **kw: lua.table(**dict(dict(slot=1, itemID=1, count=1, maxStack=1, family=0, reagent=False), **kw))
    fit = lambda loot, **sp: [l.slot for l in ns.LootFit(lua.table_from(loot), lua.table(
        free=sp.get("free", 0), reagent=sp.get("reagent", 0), special=lua.table(),
        room=lua.table_from(sp.get("room", {})))).values()]
    assert fit([L(slot=1), L(slot=2)], free=1) == [2]
    assert fit([L(slot=1, itemID=5, count=3, maxStack=20)], room={5: 3}) == []
    assert fit([L(slot=1, itemID=5, count=3, maxStack=20)], room={5: 2}) == [1], "the rest needs a slot"
    assert fit([L(slot=1, itemID=5, count=4, maxStack=20), L(slot=2, itemID=5, count=4, maxStack=20)], free=1) == [], "one new stack takes both"
    assert fit([L(slot=1, reagent=True), L(slot=2)], reagent=1) == [2], "the reagent bag takes only reagents"
    C = lambda v, sure=False: lua.table(value=v, sure=sure, bag=0, slot=v + 1, itemID=900 + v)
    plan = ns.PlanSwap(lua.table_from([L(slot=1, value=50), L(slot=2, value=500), L(slot=3, value=1, quest=True)]),
                       lua.table_from([C(0, True), C(10), C(100)]))
    got = [(r.loot.slot, r.ticked, r.throw and r.throw.value) for r in plan.values()]
    assert got == [(3, True, 0), (2, True, 10), (1, False, None)], got
    plan[2].ticked = False   # untick the 500: the 50 is not worth the 100 either, nothing follows
    plan[3].ticked = True
    ns.AssignSwap(plan, lua.table_from([C(0, True), C(10), C(100)]))
    got = [(r.loot.slot, r.ticked, r.throw and r.throw.value) for r in plan.values()]
    assert got == [(3, True, 0), (2, False, None), (1, True, 10)], got
    print("ok: loot swap")

    # Clean Up's buttons: at a vendor what has a value is sold, the rest deleted; elsewhere all deleted
    es = lua.table_from([lua.table(value=30), lua.table(value=0), lua.table(value=5)])
    sell, delete, gain, loss = ns.CleanUpSplit(es, True)
    assert (len(sell), len(delete), gain, loss) == (2, 1, 35, 0)
    sell, delete, gain, loss = ns.CleanUpSplit(es, False)
    assert (len(sell), len(delete), gain, loss) == (0, 3, 0, 35)
    assert ns.RoomWanted(10, 4, 2) == 4 and ns.RoomWanted(10, 12, 0) == 0 and ns.RoomWanted(0, 0, 3) == 0
    print("ok: clean up buttons")

    # Bag Buddy runs the bags by default; the sidekick mode by choice or next to another bag addon
    assert ns.Mode() == "full" and ns.Full()
    db.level = "sidekick"
    assert ns.Mode() == "sidekick" and not ns.Full()
    db.level = None
    lua.execute('C_AddOns = { IsAddOnLoaded = function(n) return n == "Bagnon" end }')
    assert ns.OtherBagAddon() == "Bagnon" and ns.Mode() == "sidekick" and not ns.Full()
    db.level = "full"
    assert ns.Mode() == "sidekick", "next to Bagnon until it is turned off"
    db.level = None
    # Bagnon loads after Bag Buddy: on and loadable counts, load on demand does not
    lua.execute("""UnitGUID = function() return "Player-1-0001" end
        C_AddOns = { IsAddOnLoaded = function() return false end,
        GetAddOnEnableState = function(n, who) assert(who == "Player-1-0001") return n == "Bagnon" and 2 or 0 end,
        IsAddOnLoadOnDemand = function() return false end }""")
    assert ns.OtherBagAddon() == "Bagnon" and ns.Mode() == "sidekick"
    # on for another character only ("Some"): not here
    lua.execute("C_AddOns.GetAddOnEnableState = function(n) return n == 'Bagnon' and 1 or 0 end")
    assert ns.OtherBagAddon() is None
    lua.execute("C_AddOns.GetAddOnEnableState = function(n) return n == 'Bagnon' and 2 or 0 end")
    lua.execute("C_AddOns.IsAddOnLoadOnDemand = function() return true end")
    assert ns.OtherBagAddon() is None
    lua.execute("C_AddOns = nil")
    # the tooltip's own price lines: the stack's, like the game's line (after the 5% cut)
    assert ns.ShowAHPrice()
    lua.execute("""ITEMS[424242] = { name = "Test Potion", class = 0, sub = 1, quality = 1, stack = 20, price = 20 }""")
    real_price = ns.AHPrice
    ns.AHPrice = lambda i: 100 if i == 424242 else None
    one, five = ns.PriceLines(424242, 1), ns.PriceLines(424242, 5)
    assert [tuple(l.values()) for l in one.values()] == [("Vendor:", 20), ("Auction:", 95)], [tuple(l.values()) for l in one.values()]
    assert [tuple(l.values()) for l in five.values()] == [("Vendor |cff66ccffx5|r:", 100), ("Auction |cff66ccffx5|r:", 475)]
    # and the game's "Sell Price:" is left out where ours say it
    lua.execute("""GameTooltip = GameTooltip or {}
        GameTooltip.GetPrimaryTooltipData = function() return { id = 424242 } end""")
    assert ns.HideSellPrice(g.GameTooltip)
    lua.execute("GameTooltip.GetPrimaryTooltipData = function() return {} end")
    assert not ns.HideSellPrice(g.GameTooltip), "no price of any kind: the game's line stays"
    lua.execute("GameTooltip.GetPrimaryTooltipData = nil")
    ns.AHPrice = real_price
    assert [tuple(l.values()) for l in ns.PriceLines(424242, 1).values()] == [("Vendor:", 20)], "no auction price: the vendor's line"
    lua.execute("ITEMS[424242].price = 0")
    assert len(ns.PriceLines(424242, 5)) == 0, "no price at all: no lines"
    lua.execute("ITEMS[424242] = nil")
    db.showAHPrice = False
    assert not ns.ShowAHPrice() and ns.ScanWanted(), "Bag Buddy runs the bags: selling needs the prices"
    db.level = "sidekick"
    assert not ns.ScanWanted() and not ns.ShowAHPrice(), "the sidekick mode: no prices, no scan"
    db.level, db.showAHPrice = None, True
    assert ns.ScanWanted()
    print("ok: levels")

    # the combined bag with Bag Buddy running it: its icon and title open no game menu
    lua.execute("""
        local function Level(n) return function() return n end end
        local function Mouse(self, on) self.mouse = on end
        local router = CreateFrame()
        router.routeToSibling, router.EnableMouse = "PortraitButton", Mouse
        local combined = CreateFrame()
        combined.GetFrameLevel = Level(1)
        combined.CloseButton = CreateFrame()
        combined.CloseButton.GetFrameLevel = Level(510)
        combined.TitleContainer = CreateFrame()
        combined.TitleContainer.GetFrameLevel = Level(510)
        combined.PortraitButton = CreateFrame()
        combined.PortraitButton.EnableMouse = Mouse
        combined.GetChildren = function() return router end
        combined.UpdateItems = nil   -- (not one for the lock marks here)
        combined.EnumerateValidItems = function() return pairs({}) end
        ContainerFrameCombinedBags, TITLE_ROUTER = combined, router
    """)
    db.level = "full"
    ns.SetupCombinedBag(g.ContainerFrameCombinedBags)
    combined = g.ContainerFrameCombinedBags
    assert combined.PortraitButton.mouse is False and g.TITLE_ROUTER.mouse is False, "no game bag menu"
    # the menu under the bag's icon: settings, you, then others with their bags and bank
    lua.execute("""
        MENU = {}
        local root = {}
        function root:CreateButton(text) MENU[#MENU + 1] = text end
        function root:CreateTitle(text) MENU[#MENU + 1] = text end
        function root:CreateCheckbox(text) MENU[#MENU + 1] = text; return { SetResponse = function() end } end
        function root:CreateDivider() end
        function root:CreateRadio(text, on, pick) MENU[#MENU + 1] = text; PICK = PICK or {}; PICK[text] = pick; return { SetResponse = function() end } end
        MenuUtil = { CreateContextMenu = function(owner, fill) fill(owner, root) end }
        MenuResponse = { Close = 1 }
    """)
    ns.BagMenuOpen(None)
    menu = list(g.MENU.values())
    assert menu[0] == "Bag Buddy settings" and any("Alt" in m for m in menu), menu
    assert not any(l.label in m for m in menu for l in ns.LOADOUTS.values()), menu
    # the button's right-click, bank closed: make room, then what to sort for
    lua.execute("MENU = {}")
    opened, ns.BankOpen = ns.BankOpen, lambda: False
    ns.PackClick(None, "RightButton")
    ns.BankOpen = opened
    menu = list(g.MENU.values())
    assert "Clean up" in menu and all(any(l.label in m for m in menu) for l in ns.LOADOUTS.values()), menu
    assert not any("Sell Run" in m for m in menu), "no sell run without the bank"
    # picking a loadout switches to it and sorts at once
    started, real_sort = [], ns.StartSort
    ns.StartSort = lambda *a: started.append(a[0])
    opened, ns.BankOpen = ns.BankOpen, lambda: False
    was = ns.LoadoutMode()
    g.PICK[ns.LoadoutText(ns.LOADOUTS[2])]()
    assert ns.LoadoutMode() == "raid" and started == ["bags"], (ns.LoadoutMode(), started)
    ns.SetLoadoutMode(was)
    ns.BankOpen, ns.StartSort = opened, real_sort
    # the bag window's header strip: the icons you pick, in order, after the name
    ns.SetupBagWindow(combined)
    ns.RefreshBagStrip()
    shown = lambda: [e.key for e in ns.BAG_STRIP.values() if ns.InBagStrip(e.key)]
    assert shown() == ["loadout", "cleanup", "bank"], shown()
    ns.SetInBagStrip("lock", True)
    ns.SetInBagStrip("bank", False)
    assert shown() == ["loadout", "cleanup", "lock"], shown()
    lua.execute("MENU = {}")
    ns.BagMenuOpen(None)
    menu = list(g.MENU.values())
    assert "In the header" in menu and "Lock the bag window" in menu, menu
    ns.SetInBagStrip("lock", False)
    ns.SetInBagStrip("bank", True)
    lua.execute("MenuUtil, MENU = nil, nil")
    # things saved under the first name alone move to the whole name
    lua.execute("""NameUtil = { FormatUnitNameForDisplay = function() return "Tester Smith" end }""")
    db.recipes = db.recipes or lua.table()
    db.recipes["Tester-Realm"] = lua.table(x=1)
    ns.AdoptOldKey()
    assert db.recipes["Tester Smith-Realm"].x == 1 and db.recipes["Tester-Realm"] is None
    db.recipes["Tester Smith-Realm"] = None
    lua.execute("NameUtil = nil")
    # quest items: ready to hand in, then in progress, then the rest
    real = ns.QuestInUse
    ns.QuestInUse = lambda bag, slot, itemID, name: {1: "progress", 2: "turnin"}.get(itemID, False)
    rows = lua.table_from([lua.table(e=lua.table(itemID=i, group="quest", place="stay", quality=1, count=1,
        f=lua.table(classID=12, subClassID=0, ilvl=1, name="q"))) for i in (3, 1, 2)])
    ns.SortAsBags(rows, lambda row: row.e, lua.table())
    assert [r.e.itemID for r in rows.values()] == [2, 1, 3], [r.e.itemID for r in rows.values()]
    ns.QuestInUse = real
    # the reagent bag's slots in the combined bag: the frame is that much higher
    before = g.SIZES[5]
    g.SIZES[5] = 14
    assert ns.ReagentHeight() == 2 * 37 + 5 + 20 + 6, ns.ReagentHeight()
    g.SIZES[5] = 0
    assert ns.ReagentHeight() == 0
    g.SIZES[5] = 14
    g.REAGENT_BAG = 5
    # (owner, 0.1.322) one Carry list is both sides: lit loadouts carry it, the others bank it
    craft = lua.table_from({"kind": "pouch", "name": "Crafting", "items": lua.table_from({2589: True}),
                            "groups": lua.table(), "live": lua.table_from({"craft": True})})
    pl = lua.table_from([craft])
    for mode, place in (("craft", "bags"), ("quest", "bank"), ("raid", "bank")):
        e = lua.table_from({"itemID": 2589, "group": "tradegoods", "place": "sell"})
        assert ns.ApplyPockets(e, lua.table_from({"pockets": pl, "mode": mode}))
        assert e.place == place, (mode, e.place)
    # the widget: bags nearly full -> one way out, the first you can take here; what is here first
    def tasks(here=(), **kw):
        st = dict(free=20, sell=0, sellAH=0, bank=0, discard=0, send=lua.table(), scanWanted=True,
                  here=lua.table_from({p: True for p in here}))
        st.update(kw)
        return [(t.key, t.colour) for t in ns.WidgetTasks(lua.table_from(st)).values()]
    assert tasks() == [], tasks()
    assert tasks(free=0, sell=3, bank=5) == [("sell", "red")], tasks(free=0, sell=3, bank=5)
    assert tasks(free=0, sell=3, bank=5, here=("bank",)) == [("bank", "red")]
    assert tasks(free=3, bank=5) == [("bank", "orange")]
    assert tasks(free=3, bank=5, at="bank") == [("room", "orange")]
    assert tasks(free=2, discard=2) == [("discard", "orange")]
    assert tasks(free=2, sellAH=4, here=("auction",), scanAge=3600) == [("auction", "orange")]
    assert tasks(sellAH=4, here=("auction",), scanAge=3600, ahMood="low") == [("auction", "grey")]
    # today's price against the usual one (the days before, weighted median)
    days = lua.table_from({100: lua.table(10, 5), 99: lua.table(8, 5), 98: lua.table(8, 5), 97: lua.table(9, 5)})
    mood = ns.PriceMood(days, 100)
    assert abs(mood[0] - 10 / 8) < 1e-9 and mood[1] == 8, mood
    trend = ns.PriceMood(days, 101)
    assert trend[2] == "trend" and trend[0] > 0, trend
    assert ns.PriceMood(lua.table_from({100: lua.table(10, 5)}), 101) is None, "one day: no mood"
    assert tasks(sell=12, discard=1) == [("discard", "yellow"), ("sell", "green")]
    assert tasks(sell=12, at="vendor") == []
    town = ("bank", "auction", "mail", "vendor")
    # what waits in the bank for the auction house: bank, then auction, one line
    assert tasks(sellAH=3, bankAH=30, here=town, scanAge=3600) == [("auctionrun", "green")], \
        tasks(sellAH=3, bankAH=30, here=town, scanAge=3600)
    assert tasks(bankAH=30, here=town, scanAge=3600, ahMood="low") == [("auctionrun", "grey")]
    assert tasks(bankAH=3, scanAge=3600) == [], "far from town, a few: not yet"
    assert tasks(discard=1, bank=3, sell=2, sellAH=2, here=town) == \
        [("bank", "green"), ("sell", "green"), ("auction", "green"), ("scan", "grey"), ("discard", "yellow")], \
        tasks(discard=1, bank=3, sell=2, sellAH=2, here=town)
    assert tasks(send=lua.table_from([lua.table(name="Ann", count=3)])) == [("send:Ann", "green")]
    assert tasks(here=town, scanAge=3600) == []
    coin = lambda n, kind: "%d|TInterface\\MoneyFrame\\UI-%sIcon:12:12:2:0|t" % (n, kind)
    assert ns.WidgetCoins(12345) == "  |cffffffff" + coin(1, "Gold") + " " + coin(23, "Silver") + "|r", ns.WidgetCoins(12345)
    assert ns.WidgetCoins(250) == "  |cffffffff" + coin(2, "Silver") + " " + coin(50, "Copper") + "|r" and ns.WidgetCoins(0) == ""
    # (owner, 0.1.335) bag swap: the old bag's items into free slots they fit, special bags and the bank last
    it = lambda fam=0, reag=False: lua.table_from({"family": fam, "reagent": reag})
    sl = lambda bag, fam=0, reag=False, bank=False: lua.table_from({"bag": bag, "family": fam, "reagent": reag, "bank": bank})
    moves, left = ns.PlanBagEmpty(lua.table_from([it(), it(reag=True), it(fam=1)]),
        lua.table_from([sl(9, bank=True), sl(5, reag=True), sl(3, fam=1), sl(1)]))
    got = [(m.item.family, m.item.reagent, m.to.bag) for m in moves.values()]
    assert got == [(0, False, 1), (0, True, 5), (1, False, 3)] and left == 0, (got, left)
    moves, left = ns.PlanBagEmpty(lua.table_from([it(), it()]), lua.table_from([sl(5, reag=True), sl(3, fam=8)]))
    assert left == 2, "a plain item fits neither a reagent bag nor a special bag"
    moves, left = ns.PlanBagEmpty(lua.table_from([it(), it()]), lua.table_from([sl(9, bank=True), sl(1)]))
    assert [m.to.bag for m in moves.values()] == [1, 9] and left == 0
    # (owner, 0.1.332) Bag Buddy's own requests come after the rest, yellow
    ask = lua.table_from({"key": "ignore:0", "text": "Let Bag Buddy sort your Backpack", "tip": "x"})
    assert tasks(asks=lua.table_from([ask]), sell=12, scanAge=3600) == [("sell", "green"), ("ignore:0", "yellow")]
    # (owner, 0.1.350) library books in the librarian's city
    lib = lua.table(name="Owen Thadd", city="Undercity", bags=2, bank=3)
    assert tasks(library=lib, scanAge=3600) == [("librarybank", "green"), ("library", "green")] or \
        tasks(library=lib, scanAge=3600) == [("library", "green"), ("librarybank", "green")], tasks(library=lib, scanAge=3600)
    # (owner, 0.1.326) left town packed for town work
    assert tasks(packedFor="craft", scanAge=3600) == [("packed", "red")]
    assert tasks(packedFor="sell", here=town, scanAge=3600) == [("repack", "orange")]
    assert tasks(packedFor="sell", sell=4, here=town, scanAge=3600) == [("sell", "green")]
    assert tasks(packedFor="mail", sendCarried=2, here=town, scanAge=3600) == []
    assert tasks(packedFor="quest", scanAge=3600) == []
    assert tasks(here=town, scanAge=5 * 86400) == [("scan", "grey")]
    st = ns.WidgetState()   # (from the mock's bags: it runs)
    # the game's settings in Bag Buddy's way: asked, changed on a click, put back in farewell
    lua.execute("""
        BB_FLAGS = { [2] = { [6] = true } }   -- bag 2 assigned to consumables
        BB_IGNORE0 = true
        Enum.BagSlotFlags = Enum.BagSlotFlags or {}
        Enum.BagSlotFlags.DisableAutoSort = 1
        Enum.BagSlotFlags.ClassConsumables = 6
        rawset(C_Container, "GetBackpackAutosortDisabled", function() return BB_IGNORE0 end)
        rawset(C_Container, "SetBackpackAutosortDisabled", function(v) BB_IGNORE0 = v end)
        rawset(C_Container, "GetBagSlotFlag", function(bag, flag) return BB_FLAGS[bag] and BB_FLAGS[bag][flag] or false end)
        rawset(C_Container, "SetBagSlotFlag", function(bag, flag, v) BB_FLAGS[bag] = BB_FLAGS[bag] or {} BB_FLAGS[bag][flag] = v end)
        rawset(C_Container, "GetBagName", function(bag) return "Bag " .. bag end)
    """)
    asks = {a.key: a for a in ns.GameAsks().values()}
    assert "ignore:0" in asks and "assign:2" in asks, list(asks)
    asks["ignore:0"].act()
    asks["assign:2"].act()
    assert lua.eval("BB_IGNORE0") is False and lua.eval("BB_FLAGS[2][6]") is False
    assert not [k for k in (a.key for a in ns.GameAsks().values()) if k.startswith(("ignore", "assign"))]
    ns.db.farewell = True
    back = list(ns.GameAsks().values())
    assert sorted(a.key for a in back) == ["back:assign:2", "back:ignore:0"], [a.key for a in back]
    for a in back: a.act()
    assert lua.eval("BB_IGNORE0") is True and lua.eval("BB_FLAGS[2][6]") is True
    assert ns.db.farewell is False, "farewell ends when all is back"
    lua.execute("BB_IGNORE0 = false BB_FLAGS = {}")
    print("ok game settings: asked, changed, put back")
    assert st.free >= 0 and st.sell >= 0, st
    ns.WidgetTasks(st)
    # a list's row dragged onto another list's slot: items to either slot, categories to the category one
    a = lua.table(items=lua.table_from({5: True}), groups=lua.table_from({"food": True}))
    b = lua.table(items=lua.table(), groups=lua.table())
    assert not ns.PocketMove(a, b, lua.table(group="food"), False), "a category only on a category slot"
    assert ns.PocketMove(a, b, lua.table(group="food"), True) and b.groups["food"] and not a.groups["food"]
    assert ns.PocketMove(a, b, lua.table(itemID=5), False) and b["items"][5] and not a["items"][5]
    assert not ns.PocketMove(b, b, lua.table(itemID=5), False), "the same list"
    # under the bags: the reagent bag, the key bag under it (beside it when both fit a row), the bag slots
    def parts(r, k, n):
        lst, h = ns.BagSections(r, k, n)
        return [(p.kind, p.top, p.height, p.cols, bool(p.right)) for p in lst.values()], h
    assert parts(4, 4, 0) == ([("reagent", 0, 37, 4, False), ("keys", 0, 37, 4, True)], 37), parts(4, 4, 0)
    assert parts(14, 4, 0) == ([("reagent", 0, 79, 10, False), ("keys", 89, 37, 10, False)], 126), parts(14, 4, 0)
    assert parts(0, 8, 5) == ([("keys", 0, 37, 10, False), ("slots", 47, 48, 10, False)], 95), parts(0, 8, 5)
    assert parts(0, 0, 0) == ([], 0)
    # from the top left: 12 slots the game laid bottom right (two on the upper row, right) move so the
    # first in reading order is top left and the short row is the bottom one
    pts = lua.table_from([lua.table(x=-(j % 10) * 42, y=(j // 10) * 42) for j in range(12)])
    moves = list(ns.TopLeftOffsets(pts).values())
    def at(j):   # column from the left, row from the top
        x, y = -(j % 10) * 42 + moves[j].x, (j // 10) * 42 + moves[j].y
        return 9 + x / 42, 1 - y / 42
    assert at(11) == (0, 0) and at(10) == (1, 0) and at(2) == (9, 0) and at(1) == (0, 1) and at(0) == (1, 1), [at(j) for j in range(12)]
    ns.SetupReagentBag(g.ContainerFrameCombinedBags)
    marks, ns.RefreshOneButton = ns.RefreshOneButton, None   # (the mock's frames have no marks of their own)
    ns.Fire("placesChanged")
    ns.RefreshOneButton = marks
    g.SIZES[5] = before
    lua.execute("ContainerFrameCombinedBags, TITLE_ROUTER = nil, nil")
    db.level = None
    print("ok: the combined bag's title bar")

    for m in g.PRINTED.values():
        print("  chat:", m)


main()
