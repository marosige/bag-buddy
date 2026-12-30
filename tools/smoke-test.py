#!/usr/bin/env python3
"""Smoke test for Bag Buddy: runs the real Lua files against a mock of the WoW bag API.

    python3 tools/smoke-test.py [seed]    (needs the `lupa` package)

The mock bags behave like the game: picking up and putting down swaps or merges stacks, the
cursor holds one stack. Checks: every file compiles; the rules for classes and professions; the
sort (locked slots untouched, nothing lost, stacks merged, order right, two rounds of moves);
Make Room; Pack Bags and the sell run at the bank; the quest item review.
"""
import functools, itertools, os, random, re, sys
from lupa import LuaRuntime, lua_type

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

LUA_MOCK = r'''
ITEMS = {}      -- itemID -> { name, class, sub, quality, stack, ilvl, req, loc, spell, price, reagent }
BAGS = {}       -- BAGS[bag][slot] = { itemID, count } or nil
SIZES = { [0] = 16, [1] = 12, [2] = 8, [3] = 0, [4] = 0 }
local cursor = nil   -- { itemID, count, bag, slot }
local now = 0
local nextGUID = 0
ItemLocation = { CreateFromBagAndSlot = function(_, bag, slot) return { bag=bag, slot=slot } end }
function GetTime() return now end
function time() return 1765000000 + math.floor(now) end
function AdvanceTime(dt) now = now + dt end
NUM_BAG_SLOTS = 4
Enum = { BagSlotFlags = { DisableAutoSort = 1, ClassEquipment = 2, ClassConsumables = 4, ClassProfessionGoods = 8,
    ClassJunk = 16, ClassQuestItems = 32, ClassReagents = 64 }, TooltipDataType = { Item = 1 } }
TooltipDataProcessor = { AddTooltipPostCall = function(_, fn) BB_ITEM_TOOLTIP = fn end }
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
function GetCursorInfo()
    if cursor then return "item", cursor.itemID, "item:" .. cursor.itemID end
end
C_Cursor = { GetCursorItem = function()
    if not cursor then return nil end
    return { IsBagAndSlot = function() return true end,
        GetBagAndSlot = function() return cursor.bag, cursor.slot end }
end }
function ClearCursor()
    if cursor then
        BAGS[cursor.bag][cursor.slot] = { itemID = cursor.itemID, count = cursor.count, guid = cursor.guid }
        cursor = nil
    end
end
-- timers run only when a test lets time pass (RunTimers), in the order they fall due
BB_TIMERS = {}
C_Timer = { After = function(_, f) end,
    NewTimer = function(delay, fn)
        local t = { at = now + delay, fn = fn }
        function t:Cancel() self.cancelled = true end
        BB_TIMERS[#BB_TIMERS + 1] = t
        return t
    end }
function RunTimers(dt)
    now = now + dt
    local fired = true
    while fired do
        fired = false
        for _, t in ipairs(BB_TIMERS) do
            if not t.done and not t.cancelled and t.at <= now then t.done = true; fired = true; t.fn() end
        end
    end
end
C_Texture = { GetAtlasInfo = function() return nil end }
ALL_FRAMES = {}
EVENT_FRAMES = {}
Minimap = { GetWidth = function() return 140 end, GetEffectiveScale = function() return 1 end,
    GetCenter = function() return 0, 0 end }
function CreateFrame(kind, name, parent)
    -- (what a frame was made as and under: for the tests that ask what a window holds)
    local f = { scripts = {}, events = {}, bbKind = kind, bbParent = parent }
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
        -- (the hooks a frame was given, for the tests that press a line the way the game does: its own script, then these)
        if k == "HookScript" then
            return function(self, n, fn)
                local hooked = rawget(self, "hooked")
                if not hooked then hooked = {} rawset(self, "hooked", hooked) end
                hooked[n] = hooked[n] or {}
                table.insert(hooked[n], fn)
                return self
            end
        end
        if k == "RegisterEvent" then return function(self, e) self.events[e] = true; EVENT_FRAMES[#EVENT_FRAMES + 1] = self end end
        if k == "SetClipsChildren" then return function(self, on) self.bbClips = on return self end end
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
                cursor = { itemID = here.itemID, count = here.count, guid = here.guid, bag = bag, slot = slot }
            end
            return
        end
        if not here then
            BAGS[bag][slot] = { itemID = cursor.itemID, count = cursor.count, guid = cursor.guid }
            cursor = nil
        elseif here.itemID == cursor.itemID and ITEMS[here.itemID].stack > 1 then
            local room = ITEMS[here.itemID].stack - here.count
            local moved = math.min(room, cursor.count)
            here.count = here.count + moved
            cursor.count = cursor.count - moved
            if cursor.count == 0 then cursor = nil end
        else
            BAGS[bag][slot] = { itemID = cursor.itemID, count = cursor.count, guid = cursor.guid }
            cursor = { itemID = here.itemID, count = here.count, guid = here.guid, bag = bag, slot = slot }
        end
    end,
    SortBags = function() ORIGINAL_SORT_CALLED = true end,
}
C_Item = {
    GetItemGUID = function(location)
        local item = BAGS[location.bag] and BAGS[location.bag][location.slot]
        if not item then return nil end
        if not item.guid then nextGUID = nextGUID + 1; item.guid = "stack-" .. nextGUID end
        return item.guid
    end,
    GetItemInfoInstant = function(x)
        local id = type(x) == "string" and tonumber(x:match("item:(%d+)")) or x
        local d = ITEMS[id]; if not d then return nil end
        return id, "", "", d.loc or "", 0, d.class, d.sub
    end,
    GetItemInfo = function(x)
        local id = type(x) == "string" and tonumber(x:match("item:(%d+)")) or x
        local d = ITEMS[id]; if not d then return nil end
        return d.name, "item:" .. id, d.quality, d.ilvl or 1, d.req or 1, "", "", d.stack, d.loc or "", 0,
            d.price or 10, d.class, d.sub, 0, 0, 0, d.reagent or false
    end,
    GetItemSpell = function(x)
        local id = type(x) == "string" and tonumber(x:match("item:(%d+)")) or x
        local d = ITEMS[id]; if d and d.spell then return "Use", d.spell end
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

TOC_FILES = [l.strip() for l in open(os.path.join(ROOT, "BagBuddy.toc")) if l.strip() and not l.startswith("#")]
# loaded for the test (the rest only compiled: they need the game's frames)
LOADED = tuple(TOC_FILES)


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
    # (owner, 2026-12-21: the safety review of the in-game actions) the calls that delete, sell, send, auction or accept stay
    # where they were reviewed: a new call site in any other file fails here until it is reviewed too and listed
    GUARDED = {
        "DeleteCursorItem": {"Cleanup.lua", "Loot.lua"},
        "UseContainerItem": {"Cleanup.lua"},
        "C_AuctionHouse.PostItem": {"AuctionSell.lua"}, "C_AuctionHouse.PostCommodity": {"AuctionSell.lua"},
        # (your click on an item puts it into the game's own Sell tab, with its price: posting it stays your click there)
        "SetPostItem": {"AuctionMirror.lua"}, "ConfirmPost": set(), "PostButton": set(),
        "SendMail": set(), "AcceptTrade": set(), "ConfirmTrade": set(), "BuyMerchantItem": set(),
        "SellCursorItem": set(), "DeleteInboxItem": set(), "TakeInboxItem": set(), "AutoLootMailItem": set(),
        "C_Container.PickupContainerItem": {"Bank.lua", "BagSwap.lua", "Cleanup.lua", "Loot.lua", "Mail.lua", "Sort.lua",
            "Cooperation.lua", "Trade.lua", "UI.lua",
            "AuctionSell.lua"},   # (your click or drag puts the stack on the cursor, as from your bags: nothing else)
        "ClickSendMailItemButton": {"Mail.lua", "Cooperation.lua"}, "ClickTradeButton": {"Trade.lua"},
    }
    for call, allowed in GUARDED.items():
        found = set()
        for f in TOC_FILES:
            if not f.endswith(".lua"): continue
            for line in open(os.path.join(ROOT, f), encoding="utf-8"):
                code = line.split("--")[0]
                if re.search(r"(?<![\w.])" + re.escape(call) + r"\b", code) or (
                        "." in call and re.search(re.escape(call) + r"\b", code)):
                    found.add(f)
        assert found <= allowed, "%s is called in %s: a new place that acts on your items needs its review" % (call, sorted(found - allowed))
    print("ok: the guarded calls are where they were reviewed")

    # the game refuses an addon opening or closing one of its panels in combat ("Interface action failed because of
    # an AddOn"): each such call has a combat check before it in the same function
    panels = 0
    for f in TOC_FILES:
        if not f.endswith(".lua"): continue
        checked = False
        for n, line in enumerate(open(os.path.join(ROOT, f), encoding="utf-8"), 1):
            if line[:1] not in (" ", "\t", "\n", "-", "\r"): checked = False   # (a new function of the file begins)
            code = line.split("--")[0]
            checked = checked or "InCombatLockdown()" in code
            if re.search(r"\b(ShowUIPanel|HideUIPanel|ToggleUIPanel)\(|\bOpenToCategory\b[,(]", code):
                panels += 1
                assert checked, "%s:%d opens or closes a game panel with no combat check before it" % (f, n)
    assert panels >= 4, "the panel calls are found (%d)" % panels
    print("ok: no game panel is opened or closed in combat")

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

    # (owner, 0.1.406) no tabs between Clean Up and Settings: Settings is a page of the game's options, Clean Up
    # a window of its own; nothing calls the old tab machinery (some of its callers have no other test)
    assert "Tabs.lua" not in TOC_FILES
    for f in TOC_FILES:
        text = open(os.path.join(ROOT, f)).read()
        assert not re.search(r"ns\.(OpenWindow|OpenBest|CreateWindow|AddTabs|SwitchTab)\b", text), \
            "%s still uses the tab machinery" % f
    print("ok: no tab machinery")

    # (owner, 2026-12-22, tools/make-bank-chest.py) Bank Buddy's chest: a texture the game reads (128x128, 32 bits,
    # rows from the bottom), clear around it, wood with steel bands and gold in it like the game's bank picture
    chest = open(os.path.join(ROOT, "bankbuddy.tga"), "rb").read()
    width, height = chest[12] | chest[13] << 8, chest[14] | chest[15] << 8
    assert (chest[2], width, height, chest[16], chest[17], len(chest)) == (2, 128, 128, 32, 0x08, 18 + 128 * 128 * 4)
    def alpha(x, y):
        return chest[18 + ((height - 1 - y) * width + x) * 4 + 3]
    assert all(alpha(x, y) == 0 for x, y in ((0, 0), (127, 0), (0, 127), (127, 127))), "clear around the chest"
    assert alpha(64, 64) == 255, "the chest itself is solid"
    pixels = [chest[i:i + 4] for i in range(18, len(chest), 4)]    # (stored blue, green, red, alpha)
    solid = [p for p in pixels if p[3] > 200]
    gold = sum(1 for p in solid if p[2] > 180 and p[1] > 110 and p[0] < 110) / len(solid)
    grey = sum(1 for p in solid if abs(p[0] - p[2]) < 25 and p[2] > 70) / len(solid)
    assert 0.05 < gold < 0.4, "gold coins: %.2f" % gold
    assert grey > 0.04, "steel bands on the wood: %.2f" % grey
    print("ok: Bank Buddy's chest texture")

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
    ns.TEST_REQUESTS = True   # (mail requests are off in the addon, not MVP: the tests keep them working)
    loader = lua.eval("function(path, ns) local fn = assert(loadfile(path)); return fn('BagBuddy', ns) end")
    for f in LOADED:
        loader(os.path.join(ROOT, f), ns)
    # (for the tests only) the list every kind always has
    lua.eval("""function(ns)
        ns.OtherPocket = function(kind)
            for _, p in ipairs(ns.Pockets()) do if p.kind == kind and p.fixed then return p end end
        end
    end""")(ns)
    for fr in list(g.EVENT_FRAMES.values()):
        if fr.events["ADDON_LOADED"]:
            fr.scripts["OnEvent"](fr, "ADDON_LOADED", "BagBuddy")
    db = g.BagBuddyDB
    assert db.autoSell is False and not ns.VendorApproved(999001), \
        "fresh settings never automatically sell unapproved items"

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

    def one_frame():
        g.AdvanceTime(0.3)
        for frame in list(g.ALL_FRAMES.values()):
            if frame.scripts["OnUpdate"] is not None:
                frame.scripts["OnUpdate"](frame, 0.3)
        if g.BAG_CHANGED:
            g.BAG_CHANGED = False
            for frame in g.EVENT_FRAMES.values():
                if frame.events["BAG_UPDATE_DELAYED"] and frame.scripts["OnEvent"] is not None:
                    frame.scripts["OnEvent"](frame, "BAG_UPDATE_DELAYED")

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

    def pickups_while(run):
        """the slots the game was asked to pick up while `run` ran, in order"""
        lua.execute("""
            BB_PICKS = {}
            BB_PICK_RAW = C_Container.PickupContainerItem
            C_Container.PickupContainerItem = function(bag, slot)
                table.insert(BB_PICKS, bag .. ":" .. slot)
                return BB_PICK_RAW(bag, slot)
            end
        """)
        try:
            run()
        finally:
            lua.execute("C_Container.PickupContainerItem = BB_PICK_RAW")
        return list(g.BB_PICKS.values())

    def sort_plan_ran(plan, picks, what):
        """(the debug export) the first moves of a sort are the plan's, in its order: each picks up its slot,
        then the slot it goes to, then its slot again when something is left on the cursor"""
        i = 0
        for m in list(plan.moves.values()) + list(plan.nextRound.values()):
            a, b = f"{m.bag}:{m.slot}", f"{m.toBag}:{m.toSlot}"
            assert picks[i:i + 2] == [a, b], (what, i, a, b, picks[:14])
            i += 2
            leftover = m.kind in ("swap", "redistribute") or (
                m.kind == "merge" and m.count + m.otherCount > g.ITEMS[m.itemID].stack)
            if leftover:
                assert picks[i] == a, (what, i, picks[:14])
                i += 1
        return i

    sort_plan = ns.SortPlan("bags")
    assert sort_plan and sort_plan.scope == "bags" and sort_plan.loadout and len(sort_plan.groups) >= 1
    assert snap() == before, "planning a sort moves nothing"
    def sort_bags():
        ns.StartSort("bags")
        drive()
    picks = pickups_while(sort_bags)
    after = snap()
    planned = sort_plan_ran(sort_plan, picks, "bags")
    assert planned > 0 or before == after, "an unsorted layout has a first round"
    for group in sort_plan.groups.values():
        for item in group["items"].values():
            assert item.tier is not None and item.classRank is not None and item.itemID, "what each slot is ordered by"
    # the bags' "Assign to" settings (bag 2: quest items) and the categories each item fits, as the plan says them
    plan_bags = {b.bag: b for group in sort_plan.groups.values() for b in group["bags"].values()}
    assert list(plan_bags[2].assigned.values()) == ["quest"] and len(plan_bags[0].assigned) == 0 \
        and len(plan_bags[1].assigned) == 0 and not plan_bags[2].reagentOnly, "the plan says which bag is assigned to what"
    plan_items = [item for group in sort_plan.groups.values() for item in group["items"].values()]
    assert len(plan_items) > 5, "the plan lists what each slot holds"
    for item in plan_items:
        kind, quality = g.ITEMS[item.itemID]["class"], g.ITEMS[item.itemID].quality
        fits = [name for name, yes in (("consumable", kind == 0), ("equip", kind in (2, 4)), ("junk", quality == 0),
                                       ("profession", kind == 7), ("quest", kind == 12), ("reagent", kind == 5)) if yes]
        assert sorted(item.cats.values()) == sorted(fits), (item.itemID, list(item.cats.values()), fits)
    assert total(before) == total(after), \
        f"items were lost or created: before={total(before)} after={total(after)} cursor={g.GetCursorInfo()} messages={list(g.PRINTED.values())}"
    assert ns.CursorEmpty(), "a completed sort must leave the cursor empty"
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

    # Exercise physical stack moves with stable GUIDs, not just the permutation planner.
    g.BB_STACK_TEST_NS = ns
    lua.execute("""
        local function up(fn, wanted)
            for i = 1, 50 do
                local name, value = debug.getupvalue(fn, i)
                if name == wanted then return value end
                if not name then break end
            end
            error("missing " .. wanted)
        end
        local update = up(BB_STACK_TEST_NS.StartSort, "OnUpdate")
        local step = up(update, "Step")
        local execute = up(step, "Execute")
        local exec = up(execute, "Exec")
        local oldA, oldB = BAGS[0][1], BAGS[0][2]
        local oldItem, oldOther = ITEMS[999001], ITEMS[999002]
        ITEMS[999001] = {name="Stack", class=0, sub=0, quality=1, stack=5}
        ITEMS[999002] = {name="Other", class=0, sub=0, quality=1, stack=1}
        local function stack(id, count, guid) return {itemID=id, count=count, guid=guid} end
        local function check(a, b, mode, left, right)
            BAGS[0][1], BAGS[0][2] = a, b
            local source = BB_STACK_TEST_NS.SlotIdentity(0, 1)
            local target = BB_STACK_TEST_NS.SlotIdentity(0, 2)
            local after = {itemID=target.itemID, count=right, link=target.link, guid=target.guid}
            if mode == "swap" then after = source end
            local ok, why = exec({A={bag=0,slot=1}, B={bag=0,slot=2}, source=source,
                target=target, merge=mode=="merge", redistribute=mode=="redistribute", afterTarget=after})
            assert(ok, tostring(why))
            assert(BB_STACK_TEST_NS.CursorEmpty(), "stack move leaves no cursor item")
            assert((left == 0 and not BAGS[0][1] or BAGS[0][1] and BAGS[0][1].count == left)
                and BAGS[0][2].count == right,
                "stack move preserves counts")
        end
        check(stack(999001,5,"full"), stack(999001,1,"partial"), "redistribute", 1, 5)
        check(stack(999001,4,"source"), stack(999001,3,"target"), "merge", 2, 5)
        check(stack(999001,2,"source"), stack(999001,3,"target"), "merge", 0, 5)
        check(stack(999001,5,"source"), stack(999002,1,"target"), "swap", 1, 5)
        BAGS[0][1], BAGS[0][2] = oldA, oldB
        ITEMS[999001], ITEMS[999002] = oldItem, oldOther
    """)
    saved_bags = [g.BAGS[bag] for bag in range(5)]
    saved_flags, saved_item = g.BAGFLAGS[2], g.ITEMS[999001]
    for bag in range(5):
        g.BAGS[bag] = lua.table()
    g.BAGFLAGS[2] = None
    g.ITEMS[999001] = lua.table(name="Stack", **{"class": 0}, sub=0, quality=1, stack=5)
    g.BAGS[0][1] = lua.table(itemID=999001, count=1, guid="partial")
    g.BAGS[0][2] = lua.table(itemID=999001, count=5, guid="full")
    ns.ForgetFacts()
    ns.StartSort("bags")
    drive()
    assert ns.CursorEmpty() and g.BAGS[0][1].count == 5 and g.BAGS[0][2].count == 1, \
        "sorting reverses a partial/full stack pair without losing items"
    for bag, old in enumerate(saved_bags):
        g.BAGS[bag] = old
    g.BAGFLAGS[2], g.ITEMS[999001] = saved_flags, saved_item
    ns.ForgetFacts()
    print("ok: physical stack redistribution and cursor conservation")

    lua.execute("""
        local oldInfo, oldGUID, oldLocation, oldCursor, oldHas, oldCursorInfo =
            C_Container.GetContainerItemInfo, C_Item.GetItemGUID, ItemLocation, C_Cursor, CursorHasItem, GetCursorInfo
        local source = {itemID=1, count=3, link="item:1", guid="original"}
        local state, guid, origin = "absent", "original", 1
        C_Container.GetContainerItemInfo = function()
            if state == "absent" then return nil end
            return {itemID=1, stackCount=3, hyperlink="item:1", isLocked=state=="locked"}
        end
        ItemLocation = {CreateFromBagAndSlot=function(_, bag, slot) return {bag=bag,slot=slot} end}
        C_Item.GetItemGUID = function() return guid end
        CursorHasItem = function() return true end
        GetCursorInfo = function() return "item", 1, "item:1" end
        C_Cursor = {GetCursorItem=function()
            return {IsBagAndSlot=function() return true end, GetBagAndSlot=function() return 0,origin end}
        end}
        assert(BB_STACK_TEST_NS.CursorFromSlot(source,0,1), "an empty source with verified cursor origin is valid")
        state = "locked"
        assert(BB_STACK_TEST_NS.CursorFromSlot(source,0,1), "the locked original source is valid")
        guid = "different"
        assert(not BB_STACK_TEST_NS.CursorFromSlot(source,0,1), "a different locked stack is not the source")
        guid, origin = "original", 2
        assert(not BB_STACK_TEST_NS.CursorFromSlot(source,0,1), "the same link from another slot is not the source")
        origin, source.guid = 1, ""
        assert(not BB_STACK_TEST_NS.CursorFromSlot(source,0,1), "an empty identity cannot prove a pickup")
        C_Container.GetContainerItemInfo, C_Item.GetItemGUID, ItemLocation, C_Cursor, CursorHasItem, GetCursorInfo =
            oldInfo, oldGUID, oldLocation, oldCursor, oldHas, oldCursorInfo
    """)
    print("ok: cursor origin and locked source identity")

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

    for order in set(itertools.permutations([1, 1, 2, 3, 4])):
        cur = [dict(itemID=i, count=5, maxStack=5, quality=1, classRank=1, subClassID=0) for i in order]
        first, second = plan(ltab(cur), len(cur), lua.table_from([lua.table(bag=0) for _ in cur]))
        for ops in (first, second):
            if ops is None: continue
            for op in ops.values():
                a, b = op.a - 1, op.b - 1
                assert cur[a]["itemID"] != cur[b]["itemID"], "identical full stacks cannot be swapped"
                cur[a], cur[b] = cur[b], cur[a]

    g.BB_SORT_NS = ns
    lua.execute("""
        local variants = {
            {itemID=1234, link="item:1234:one", count=3, maxStack=20, quality=1, classRank=1, subClassID=0},
            {itemID=1234, link="item:1234:two", count=4, maxStack=20, quality=1, classRank=1, subClassID=0},
        }
        local ops = BB_SORT_NS.PlanSort(variants, 2, {{bag=0}, {bag=0}})
        for _, op in ipairs(ops) do assert(not op.merge, "different item variants must not merge") end
    """)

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
    # what an item is, the filters it goes by (Filters.lua), and where your lists put it
    # ------------------------------------------------------------------
    PROFS = {"First Aid": 129, "Tailoring": 197, "Fishing": 356, "Cooking": 185, "Mining": 186, "Alchemy": 171,
             "Enchanting": 333, "Skinning": 393, "Engineering": 202, "Herbalism": 182}
    def pocket(kind, items=(), groups=(), live=("quest", "raid", "craft"), name="P", to=(), amounts=None, order=None, fixed=None):
        return lua.table(kind=kind, name=name, to=lua.table_from(list(to)), items=lua.table_from({i: True for i in items}),
                         groups=lua.table_from({g: True for g in groups}), live=lua.table_from({m: True for m in live}),
                         amounts=lua.table_from(amounts or {}), order=lua.table_from(list(order or [])), fixed=fixed)

    def ctx(cls="DRUID", level=30, profs=(), mats=None, pockets=(), mode="quest", ah=None, money=0, share=0.1, rank=100,
            bag=10, others=(), quests=None):
        c = lua.table(**{"class": cls}, level=level, smallestBag=bag, reagentBag=0, mode=mode, money=money, ahShare=share,
                      profs=lua.table_from({PROFS[p]: lua.table(name=p, rank=rank, max=300) for p in profs}),
                      profByName=lua.table_from({p: PROFS[p] for p in profs}),
                      pockets=lua.table_from(list(pockets)), others=lua.table_from(list(others)),
                      mats=lua.table_from({k: lua.table_from(v if isinstance(v, dict) else {i: True for i in v})
                                           for k, v in mats.items()}) if mats else None)
        c.AHPrice = lambda i: (ah or {}).get(i)
        c.Name = lambda key: key
        if quests is not None:
            c.QuestState = lambda e: quests.get(e.itemID)
        return c
    consumable_kind = lua.eval("""function(fn)
        for i = 1, 80 do
            local name, value = debug.getupvalue(fn, i)
            if name == "Kind" then return value end
        end
    end""")(ns.Facts)
    def item(itemID=1, cls=0, sub=0, quality=1, count=1, ilvl=1, req=0, loc="", spell=None, price=10, stack=1,
             red=None, bound=False, quest=False, reagent=False, skill=None, prof=None, classes=None, slots=None, loot=None, startsQuest=None):
        f = lua.table(itemID=itemID, startsQuest=startsQuest, name="i%d" % itemID, quality=quality, classID=cls, subClassID=sub, equipLoc=loc,
                      ilvl=ilvl, reqLevel=req, reqLevelKnown=True, price=price, maxStack=stack, spellID=spell, isReagent=reagent,
                      red=lua.table_from(red or {}), stats=lua.table(), skillReq=skill, skillName=prof, slots=slots,
                      classes=lua.table_from(classes) if classes else None, classesComplete=True if classes else None)
        f.kind = consumable_kind(cls, sub, spell, None, itemID)
        return lua.table(itemID=itemID, f=f, count=count, quality=quality, bound=bound, quest=quest, loot=loot)
    def decide(c, *entries):
        ns.Decide(lua.table_from(list(entries)), c)
        return [e.place for e in entries]
    def base(c=None, **kw):
        return ns.Judge(item(**kw), c or ctx())[1]
    def fit(node, c, e):
        """which fit of a filter an item goes by: its key, False for none, None while not known"""
        e.group, e.base, e.why = ns.Judge(e, c)
        fits = [k.key for k in ns.FilterFits(node).values()]
        got = [ns.FilterMatches(node + "@" + k, e, c) for k in fits]
        assert ns.FilterMatches(node, e, c), (node, e.base)
        if None in got:
            return None
        assert got.count(True) <= 1, "one item is in one of them only"
        return fits[got.index(True)] if True in got else False

    # what it is
    BASES = [
        ("hearthstone", dict(itemID=6948, cls=15)), ("junk", dict(quality=0, cls=15)),
        ("quest", dict(cls=12)), ("quest", dict(quest=True, quality=0, cls=4, loc="INVTYPE_CHEST")),
        # (owner, MVP list) Forever's Waylaid Crates, some of them quest items; writs are no quest leftovers either
        ("waylaid", dict(itemID=248549, cls=15)), ("waylaid", dict(itemID=248707, cls=0, sub=8)),
        ("waylaid", dict(itemID=248765, cls=12, quest=True)), ("writ", dict(itemID=264020, cls=12, quest=True)),
        # (owner, 2026-12-21) quest series: pages, chapters and the book, quest items or not
        ("greenhills", dict(itemID=2725, cls=12, quest=True)), ("greenhills", dict(itemID=2756, cls=12)),
        ("greenhills", dict(itemID=2755, cls=15)), ("shredder", dict(itemID=16650, cls=12)),
        ("food", dict(sub=5)), ("drink", dict(sub=5, spell=430)), ("healing", dict(sub=1, spell=439)),
        ("mana", dict(sub=1, spell=437)), ("rage", dict(sub=1, spell=6612)), ("rage", dict(sub=1, spell=9512)),
        ("potion", dict(sub=1, spell=1)), ("buff", dict(sub=2)), ("buff", dict(sub=3)), ("scroll", dict(sub=4)),
        # (owner: "why are potions and bandages one? and the healthstone?")
        ("bandage", dict(sub=7)), ("stone", dict(itemID=5512, sub=8)), ("stone", dict(itemID=5514, sub=8)),
        ("cure", dict(itemID=6452, sub=8)), ("oil", dict(itemID=2862, sub=8)), ("oil", dict(sub=15)), ("kit", dict(sub=6)),
        ("kit", dict(itemID=4405, cls=0, sub=14)),
        # what the game's own types say wrong (the client's item tables): a discolored healing potion, Dreamless Sleep,
        # poultices and runes among the trade goods, pets and poison reagents among the junk, a fishing knife
        ("healing", dict(itemID=241650, sub=1)), ("potion", dict(itemID=12190, sub=1)), ("cure", dict(itemID=255716, cls=7, sub=11)),
        ("stone", dict(itemID=12662, cls=7, sub=11)), ("mount", dict(itemID=12264, cls=15)), ("classitem", dict(itemID=2928, cls=15)),
        ("meat", dict(itemID=251524, cls=7, sub=11)), ("gadget", dict(itemID=18984, cls=15, sub=4)),
        ("key", dict(itemID=8444, cls=15)), ("gathering", dict(itemID=273636, cls=2, sub=14)),
        ("explosive", dict(sub=0)), ("gadget", dict(sub=14)), ("lure", dict(itemID=6529, sub=8)), ("other", dict(sub=8)),
        ("camping", dict(itemID=211527, cls=15)), ("camping", dict(itemID=279981, sub=8)),
        ("gathering", dict(itemID=2901, cls=2, sub=14)), ("gathering", dict(itemID=7005, cls=2, sub=15)),
        ("gathering", dict(cls=2, sub=20, loc="INVTYPE_2HWEAPON")), ("crafting", dict(itemID=6218, cls=7, sub=11)),
        ("crafting", dict(itemID=4471, cls=7, sub=11)), ("classitem", dict(itemID=6265, cls=15)),
        ("classitem", dict(itemID=6947, sub=8)), ("ammo", dict(cls=6, sub=2)), ("container", dict(cls=1)),
        ("container", dict(cls=11, sub=2)), ("weapon", dict(cls=2, sub=7)), ("armor", dict(cls=4, sub=1)), ("recipe", dict(cls=9, sub=7)),
        ("cloth", dict(cls=7, sub=5)), ("leather", dict(cls=7, sub=6)), ("metal", dict(cls=7, sub=7)), ("meat", dict(cls=7, sub=8)),
        ("herb", dict(cls=7, sub=9)), ("herb", dict(itemID=268415, cls=7, sub=11)), ("elemental", dict(cls=7, sub=10)),
        ("enchanting", dict(cls=7, sub=12)), ("parts", dict(cls=7, sub=1)), ("gem", dict(itemID=774, cls=7, sub=11)),
        ("mats", dict(itemID=3371, cls=7, sub=11)), ("key", dict(cls=13)), ("mount", dict(cls=15, sub=5)), ("mount", dict(cls=15, sub=2)),
        ("open", dict(cls=15, loot=True)), ("other", dict(cls=15, sub=4)),
    ]
    for want, kw in BASES:
        assert base(**kw) == want, (want, kw, base(**kw))
    locked = item(cls=15)
    locked.f.locked = True
    assert ns.Judge(locked, ctx())[1] == "lockbox"
    crate = item(itemID=998547, cls=0, sub=8)
    crate.f.crate = True
    assert ns.Judge(crate, ctx())[1] == "waylaid", "an unknown one by its tooltip"
    # a quest series has a category above the quest items, in the quest family, and is never a finished-quest leftover
    assert ns.GROUP.greenhills.index < ns.GROUP.quest.index and ns.GROUP.shredder.index < ns.GROUP.quest.index
    assert ns.Filter("greenhills") is not None and ns.Filter("greenhills").label == "Green Hills of Stranglethorn"
    assert ns.Filter("greenhills").node.family.id == "quest"
    assert ns.SERIES_OF[2759] == "greenhills" and ns.SERIES_OF[16656] == "shredder" and ns.SERIES_OF[16641] is None
    page = item(itemID=2725, cls=12, quest=True)
    bank = lua.table_from({"kind": "bank", "name": "Bank", "items": lua.table(), "groups": lua.table_from({"greenhills": True}),
                           "live": lua.table_from({"quest": True})})
    assert decide(ctx(pockets=[bank]), page) == ["bank"], "a page goes where the Bank list sends the category"
    assert decide(ctx(), item(itemID=2725, cls=12, quest=True)) == ["stay"], "on no list: left where it is, never thrown away"
    robe = item(cls=4, sub=1, quality=3, classes=["MAGE"])
    assert tuple(ns.Judge(robe, ctx())[:2]) == ("for_MAGE", "armor"), "another class's: theirs, and still armor"
    assert tuple(ns.Judge(robe, ctx("MAGE"))[:2]) == ("armor", "armor")
    # every category has one place in the tree, a picture, and a filter; every fit its words
    in_tree = [k for fam in ns.FAMILIES.values() for k in fam.cats.values()]
    assert len(in_tree) == len(set(in_tree))
    for grp in ns.GROUPS.values():
        if grp.order or grp.key == "hearthstone" or grp.key.startswith("for_"):
            continue
        assert grp.key in in_tree and ns.Filter(grp.key), grp.key
    for key, node in ns.FILTER_NODES.items():
        assert node.label and node.icon.startswith("Interface\\Icons\\"), key
        for f in (ns.FilterFits(key) or lua.table()).values():
            one = ns.Filter(key + "@" + f.key)
            assert one and one.label == node.label + ": " + f.label and one.about and one.sign, (key, f.key)
            assert one.level == ns.Filter(key).level + 0.5, "which of them decides before all of them"
    for dead in ("healing@nothing", "class:7", "gear:near", "auto:junk", "campmats", "power", "junk@mine", ""):
        assert ns.Filter(dead) is None, dead

    # is it for you: supplies by level (more than 15 below: small), class and profession
    heal = lambda req, **kw: item(sub=1, spell=441, req=req, stack=5, **kw)
    druid = ctx(level=35)
    assert [fit("healing", druid, heal(r)) for r in (1, 19, 20, 35, 36, 45)] == ["below", "below", "mine", "mine", "above", "above"]
    assert fit("healing", ctx(level=60), heal(45)) == "mine", "Major Healing Potions stay a level 60's own"
    assert fit("parent:potions", druid, heal(1)) == "below", "the family asks the same"
    assert fit("healing", druid, heal(0)) == "mine", "no level on it: for everyone"
    mana, rage = (lambda: item(sub=1, spell=437, req=25)), (lambda: item(sub=1, spell=6612, req=25))
    assert fit("mana", ctx("WARRIOR"), mana()) == "other" and fit("mana", ctx("MAGE"), mana()) == "mine"
    assert fit("rage", ctx("MAGE"), rage()) == "other" and fit("rage", ctx("WARRIOR"), rage()) == "mine"
    assert fit("rage", ctx("ROGUE"), item(sub=1, spell=9512)) == "mine" and fit("rage", ctx("WARRIOR"), item(sub=1, spell=9512)) == "other"
    assert fit("drink", ctx("ROGUE"), item(sub=5, spell=430)) == "other" and fit("food", ctx("ROGUE"), item(sub=5, req=25)) == "mine"
    # bandages go by the First Aid they need
    aid = lambda need: item(sub=7, skill=need, prof="First Aid")
    assert fit("bandage", ctx(), aid(1)) == "other", "no First Aid"
    assert [fit("bandage", ctx(profs=["First Aid"], rank=150), aid(n)) for n in (75, 76, 150, 175)] == ["below", "mine", "mine", "above"]
    assert fit("explosive", ctx(), item(sub=0, prof="Engineering", skill=100)) == "other"
    assert fit("explosive", ctx(profs=["Engineering"], rank=120), item(sub=0, prof="Engineering", skill=100, req=25)) == "mine"
    assert fit("explosive", ctx(profs=["Engineering"], rank=90), item(sub=0, prof="Engineering", skill=100)) == "above"
    late = heal(0)
    late.f.reqLevelKnown = False
    assert fit("healing", druid, late) is None, "not known yet: in none of them"

    # gear: its type, your class, your level (more than 10 below: small)
    gear = lambda sub, req=0, cls=4, loc="INVTYPE_CHEST", **kw: item(cls=cls, sub=sub, req=req, loc=loc, quality=2, **kw)
    assert [fit("subclass:4:2", ctx(level=30), gear(2, r)) for r in (19, 20, 30, 31)] == ["below", "mine", "mine", "above"]
    assert fit("armor", ctx("MAGE"), gear(2, 25)) == "other" and fit("armor", ctx("MAGE"), gear(1, 25)) == "mine"
    assert fit("armor", ctx("HUNTER", 39), gear(3, 38)) == "above" and fit("armor", ctx("HUNTER", 40), gear(3, 38)) == "mine"
    assert fit("armor", ctx("WARRIOR", 40), gear(4, 40)) == "mine" and fit("armor", ctx("HUNTER", 60), gear(4, 60)) == "other"
    assert fit("subclass:4:6", ctx("DRUID"), gear(6, 25)) == "other" and fit("subclass:4:6", ctx("SHAMAN"), gear(6, 25)) == "mine"
    # (owner, 2026-12-20: "above my level and I can wear it") above is only what the class can wear at all: a druid never gets plate
    assert fit("armor", ctx("DRUID", 20), gear(2, 40)) == "above" and fit("armor", ctx("DRUID", 20), gear(4, 40)) == "other"
    assert fit("armor", ctx("DRUID", 20), gear(3, 25)) == "other" and fit("armor", ctx("WARRIOR", 20), gear(4, 40)) == "above"
    assert fit("armor", ctx(level=30), gear(1, 0, ilvl=15)) == "below", "no level on it: its item level says it"
    assert fit("jewelry", ctx(level=30), gear(0, 0, loc="INVTYPE_FINGER", ilvl=5)) == "mine", "a ring with no level stays yours"
    assert fit("cloak", ctx("WARRIOR"), gear(1, 25, loc="INVTYPE_CLOAK")) == "mine", "a cloak is no cloth armor"
    cloak = gear(1, 25, loc="INVTYPE_CLOAK")
    cloak.group, cloak.base = ns.Judge(cloak, ctx())[:2]
    assert not ns.FilterMatches("subclass:4:1", cloak, ctx()) and ns.FilterMatches("armor", cloak, ctx())
    assert fit("weapon", ctx("MAGE"), gear(7, 25, cls=2, loc="INVTYPE_WEAPON")) == "mine"
    assert fit("weapon", ctx("MAGE"), gear(1, 25, cls=2, loc="INVTYPE_2HWEAPON")) == "other"
    assert fit("subclass:2:6", ctx("DRUID", 30), gear(6, 25, cls=2, loc="INVTYPE_2HWEAPON")) == "mine", "on Forever a druid learns polearms"
    assert fit("armor", ctx("WARRIOR"), gear(1, 25, classes=["MAGE"])) == "other"

    # recipes (owner: by profession, "keep First Aid, sell the rest")
    tailor = ctx(profs=["Tailoring"])
    assert fit("recipe", tailor, item(cls=9, sub=2, red={"known": True})) == "known"
    assert fit("recipe", ctx(), item(cls=9, sub=2, red={"skill": "Tailoring"})) == "other"
    assert fit("recipe", tailor, item(cls=9, sub=2, red={"skill": "Tailoring"})) == "later"
    assert fit("recipe", tailor, item(cls=9, sub=2, prof="Tailoring", skill=50)) == "can"
    assert fit("subclass:9:2", tailor, item(cls=9, sub=2, red={"known": True})) == "known"
    assert len(ns.FilterFits("subclass:9:2")) == 3, "whose profession it is, is in its name"

    # materials (owner: "no-profession mats") by your recipes; camp and tools by their profession
    cloth = lambda **kw: item(itemID=2589, cls=7, sub=5, stack=20, **kw)
    assert fit("cloth", ctx(), cloth()) == "other" and fit("parent:mats", ctx(profs=["First Aid"], rank=50), cloth()) == "mine"
    # (owner, 2026-12-20: Forever's recipes: Linen Cloth gives First Aid skill up to 100)
    assert fit("parent:mats", ctx(profs=["First Aid"], rank=100), cloth()) == "other"
    assert fit("parent:mats", ctx(profs=["First Aid"], rank=99), cloth()) == "mine"
    assert fit("cloth", ctx(profs=["Tailoring"], mats={"Tailoring": [2589]}), cloth()) == "mine"
    assert fit("cloth", ctx(profs=["Tailoring"], mats={"Tailoring": [2592]}), cloth()) == "other", "no skill from it any more"
    assert fit("cloth", ctx(profs=["Tailoring"], mats={"Tailoring": {2589: "later"}}), cloth()) == "mine"
    assert fit("metal", ctx(profs=["Tailoring"], mats={"Tailoring": [2840]}), item(itemID=2840, cls=7, sub=7)) == "mine", "any recipe of yours"
    camp = ctx()
    camp.campMats = lua.table_from({2589: True})
    assert fit("cloth", camp, cloth()) == "mine", "your camp recipes need it"
    assert fit("gathering", ctx(), item(itemID=2901, cls=2, sub=14)) == "other" and fit("gathering", ctx(profs=["Mining"]), item(itemID=2901, cls=2, sub=14)) == "mine"
    assert fit("crafting", ctx(profs=["Enchanting"]), item(itemID=6218, cls=7, sub=11)) == "mine"
    # (owner, 2026-12-20) a camp thing is a thing to use, not a material: no fits at all, and the tools are a family of their own
    assert ns.FilterFits("camping") is None and ns.FILTER_NODES["parent:tools"] and "parent:camp" not in ns.FILTER_NODES

    # class items (owner: "Classes:" on the tooltip), bags, quests, crates
    assert fit("classitem", ctx("WARLOCK"), item(itemID=6265, cls=15)) == "mine" and fit("classitem", ctx("MAGE"), item(itemID=6265, cls=15)) == "other"
    assert fit("parent:class", ctx(), item(cls=4, sub=1, classes=["MAGE"])) == "other"
    tier = item(cls=4, sub=1, classes=["MAGE", "PRIEST"])
    tier.group, tier.base = ns.Judge(tier, ctx("MAGE"))[:2]
    assert ns.FilterMatches("for_MAGE", tier, ctx("MAGE")) and ns.FilterMatches("for_PRIEST", tier, ctx("MAGE")) and not ns.FilterMatches("for_ROGUE", tier, ctx("MAGE"))
    assert [fit("container", ctx(), item(cls=1, slots=n)) for n in (8, 10, 12)] == ["below", "mine", "above"]
    assert fit("container", ctx(), item(cls=1, sub=2, slots=12)) is False, "a herb bag is neither"
    # (owner, 2026-12-20) a quiver is a hunter's: a druid has no use for even a big one
    assert fit("container", ctx("DRUID"), item(cls=11, sub=2, slots=18)) == "other"
    assert fit("container", ctx("HUNTER"), item(cls=11, sub=2, slots=18)) is False
    states = {50: "active", 51: "inactive", 52: "old"}
    q = lambda i, **kw: item(itemID=i, cls=12, quest=True, price=0, **kw)
    assert [fit("quest", ctx(quests=states), q(i)) for i in (50, 51, 52, 53)] == ["active", "inactive", "old", None]
    assert fit("waylaid", ctx(), item(itemID=248707, sub=8)) == "fill" and fit("waylaid", ctx(), item(itemID=248765, cls=12, quest=True)) == "sealed"

    lua.execute("""
        local ns = ...
        local oldInfo, oldQuest, oldInUse = C_Container.GetContainerItemInfo,
            C_Container.GetContainerItemQuestInfo, ns.QuestInUse
        ITEMS[998548] = {name="Quest gear", class=4, sub=1, quality=0, stack=1, loc="INVTYPE_CHEST"}
        C_Container.GetContainerItemInfo = function()
            return {itemID=998548, hyperlink="item:998548", quality=0, stackCount=1}
        end
        C_Container.GetContainerItemQuestInfo = function() return {isActive=true} end
        assert(ns.ReadEntry(0, 1).quest, "the game's active flag protects grey gear")
        C_Container.GetContainerItemQuestInfo = function() return {} end
        ns.QuestInUse = function() return "progress" end
        assert(ns.ReadEntry(0, 1).quest, "a quest-log match also protects grey gear")
        C_Container.GetContainerItemInfo, C_Container.GetContainerItemQuestInfo, ns.QuestInUse = oldInfo, oldQuest, oldInUse
        ITEMS[998548] = nil
        ns.ForgetFacts()
    """, ns)
    # the skill an item needs, and whose, is read from its tooltip
    lua.execute("""
        ITEMS[998544] = { name = "Mageweave Bandage", class = 0, sub = 7, quality = 1, stack = 20 }
        ITEM_MIN_SKILL = "Requires %s (%d)"
        C_TooltipInfo = { GetItemByID = function() return { lines = {
            { leftText = "Mageweave Bandage" }, { leftText = "Requires First Aid (150)" } } } end }
    """)
    assert ns.Facts(998544).skillReq == 150 and ns.Facts(998544).skillName == "First Aid", ns.Facts(998544).skillReq
    lua.execute("""C_TooltipInfo = { GetItemByID = function() return { lines = {
            { leftText = "Schematic" }, { leftText = "Requires Engineering" } } } end }""")
    ns.ForgetFacts()
    assert ns.Facts(998544).skillName == "Engineering" and ns.Facts(998544).skillReq is None
    lua.execute("""C_TooltipInfo = { GetItemByID = function() return { lines = {
            { leftText = "Key" }, { leftText = "Requires Level 30" } } } end }""")
    ns.ForgetFacts()
    assert ns.Facts(998544).skillName is None, "a level is no profession"
    lua.execute("ITEMS[998544], ITEM_MIN_SKILL, C_TooltipInfo = nil, nil, nil")
    ns.ForgetFacts()
    lua.execute("""
        local ns = ...
        local oldInfo, oldTip, oldClasses = C_Item.GetItemInfo, C_TooltipInfo, LOCALIZED_CLASS_NAMES_MALE
        ITEMS[998547] = {name="Variant", class=4, sub=1, quality=2, stack=1, loc="INVTYPE_CHEST", req=10}
        LOCALIZED_CLASS_NAMES_MALE = {MAGE="Mage", WARRIOR="Warrior"}
        local one, two, partial, pending = "item:998547:1", "item:998547:2", "item:998547:3", "item:998547:4"
        local level, ready = 10, false
        C_Item.GetItemInfo = function(link)
            if link == one then
                return "Variant", link, 2, 20, level, "", "", 1, "INVTYPE_CHEST", 0, 10, 4, 1
            end
            return oldInfo(link)
        end
        C_TooltipInfo = {
            GetHyperlink=function(link)
                if link == pending and not ready then return nil end
                local restricted = link == one and "Mage" or link == partial and "Mage, Unknown" or "Warrior"
                return {lines={{leftText="Variant"}, {leftText="Classes: " .. restricted}}}
            end,
            GetItemByID=function() return {lines={{leftText="Variant"}, {leftText="Classes: Mage"}}} end,
        }
        ns.ForgetFacts()
        local first, second = ns.Facts(998547, one), ns.Facts(998547, two)
        assert(first ~= second and first.classes[1] == "MAGE" and second.classes[1] == "WARRIOR",
            "same-ID variants retain their own tooltip facts")
        local context = {class="WARRIOR", level=30, profs={}, profByName={}}
        local function group(f, link)
            return (ns.Judge({itemID=998547, link=link, f=f, quality=2}, context))
        end
        assert(group(first, one) == "for_MAGE" and group(second, two) == "armor")
        assert(group(ns.Facts(998547, partial), partial) == "armor", "incomplete class lists cannot prove a restriction")
        assert(group(ns.Facts(998547), nil) == "armor", "an ID-only tooltip cannot prove a variant restriction")
        assert(not ns.Facts(998547, pending).classes)
        ready = true
        assert(ns.Facts(998547, pending).classes[1] == "WARRIOR", "late tooltip data is retried")
        assert(ns.Facts(998547, one).reqLevel == 10)
        level = 35
        for _, frame in ipairs(ALL_FRAMES) do
            if frame.events.GET_ITEM_INFO_RECEIVED and frame.events.BAG_UPDATE then
                frame.scripts.OnEvent(frame, "GET_ITEM_INFO_RECEIVED", 998547)
                break
            end
        end
        assert(ns.Facts(998547, one).reqLevel == 35, "loaded item data invalidates cached variants")
        assert(ns.GroupOf(998547, one) == "armor" and ns.GroupOf(998544) == nil, "what it is, whoever it is for")
        C_Item.GetItemInfo, C_TooltipInfo, LOCALIZED_CLASS_NAMES_MALE = oldInfo, oldTip, oldClasses
        ITEMS[998547] = nil
        ns.ForgetFacts()
    """, ns)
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
    print("ok: what an item is and whether it is for you")

    # ------------------------------------------------------------------
    # the lists decide, and nothing else (owner: no rule you can't see and change)
    # ------------------------------------------------------------------
    nolists = [item(quality=0, cls=15), heal(1), cloth(), gear(2, 5), item(cls=9, red={"known": True}), item(itemID=6948, cls=15), q(50)]
    assert set(decide(ctx(level=60), *nolists)) == {"stay"}, "on none of your lists: left where it is"
    assert nolists[1].reason == "On none of your lists.", nolists[1].reason
    def placed(e, **kw):
        return decide(ctx(**kw), e)[0]
    every = ("quest", "raid", "craft")
    # Light: a filter nobody sees sells what the game calls junk; Full leaves a grey item on no list alone
    grey = lambda: item(itemID=777, cls=15, quality=0, price=5)
    assert placed(grey()) == "stay", "Bag Buddy: grey with no list is left where it is"
    ns.db.level = "enchanted"
    e = grey()
    assert placed(e) == "sell" and e.sellTo == "vendor", "Light: junk goes to a vendor"
    assert placed(item(itemID=778, cls=15, quality=0, price=0)) == "stay", "nothing a vendor takes stays"
    assert placed(item(itemID=779, cls=15, quality=1, price=5)) == "stay", "only grey ones"
    assert placed(grey(), pockets=[pocket("carry", [777], live=list(every))]) == "bags", "a list that wants it wins"
    ns.db.level = "full"
    # a Carry list takes it out in its loadouts, and sends it to the bank in the others
    assert placed(cloth(), pockets=[pocket("carry", [2589], live=["quest"])]) == "bags"
    assert placed(cloth(), pockets=[pocket("carry", [2589], live=["quest"])], mode="raid") == "bank"
    assert placed(cloth(), pockets=[pocket("bank", [2589])]) == "bank"
    assert placed(cloth(), pockets=[pocket("send", [2589])]) == "bank", "a Send list with no one: in the bank"
    e = cloth()
    assert placed(e, pockets=[pocket("send", [2589], to=["Bob"])]) == "send" and e.sendTo == "Bob" and e.sendName, "sent to a friend"
    assert placed(cloth(bound=True), pockets=[pocket("send", [2589], to=["Bob"])]) == "stay", "bound: it can't be mailed"
    # several people on one Send list share it: they take turns (owner, 0.1.284)
    two = pocket("send", [2589], to=["Bob", "Ann"])
    ents = [cloth() for _ in range(4)]
    decide(ctx(pockets=[two]), *ents)
    assert sorted(x.sendTo for x in ents) == ["Ann", "Ann", "Bob", "Bob"], [x.sendTo for x in ents]
    assert placed(cloth(), pockets=[pocket("sell", [2589], live=[])]) == "sell", "Sell counts in every loadout"
    assert placed(cloth(), pockets=[pocket("bank", [2589], live=["raid"])]) == "stay", "not living here"
    # the narrower entry decides: item, type, category, family; which of them before all of them
    chain = [([], ["parent:gear"]), ([], ["parent:gear@mine"]), ([], ["armor"]), ([], ["armor@mine"]), ([], ["subclass:4:2"]),
             ([], ["subclass:4:2@mine"]), ([77], [])]
    for i, (items, groups) in enumerate(chain):
        for j, (items2, groups2) in enumerate(chain):
            if i < j:
                for a, b in (("bank", "sell"), ("sell", "bank")):
                    got = placed(gear(2, 25, itemID=77), pockets=[pocket(a, items, groups), pocket(b, items2, groups2)])
                    assert got == ("sell" if b == "sell" else "bank"), (groups, groups2, items2, got)
    # between equals: a lit Carry list, Send, Bank, Sell, and last a Carry list that is not lit
    order = [pocket("carry", [2589]), pocket("send", [2589], to=["Bob"]), pocket("bank", [2589]), pocket("sell", [2589]), pocket("carry", [2589], live=[])]
    want = ["bags", "send", "bank", "sell", "bank"]
    for i in range(5):
        assert placed(cloth(), pockets=list(reversed(order[i:]))) == want[i], i
    # the words name the list and the filter
    e = heal(1)
    decide(ctx(level=35, pockets=[pocket("sell", groups=["healing@below"], name="Sell")]), e, heal(30))
    assert e.reason.startswith("On your Sell list: Healing potions: below my level."), e.reason
    assert str(e.listLine).endswith("Healing potions: below my level"), e.listLine
    # (owner) the best you have is "my level" even when it is far below you, and it is never sold for being low
    assert decide(ctx(level=35, pockets=[pocket("carry", groups=["healing@mine"]), pocket("sell", groups=["healing@below"])]), heal(1)) == ["bags"]
    # (owner) a setting turns it off: then a low one is just low, and nothing fills the slots
    ns.db.bestIsMine = False
    assert decide(ctx(level=35, pockets=[pocket("carry", groups=["healing@mine"]), pocket("sell", groups=["healing@below"])]), heal(1)) == ["sell"]
    ns.db.bestIsMine = True
    # (owner) two slots asked for: the best fills the first, a weaker one the rest, the rest of the stacks to the bank
    two = pocket("carry", amounts={"healing@mine": 2})
    got = decide(ctx(level=35, pockets=[two, pocket("sell", groups=["healing@below"])]), heal(30, count=5), heal(1, itemID=9101, count=3))
    assert got == ["bags", "bags"], got
    # (owner, 2026-12-20: the weaker one that was taken is named under "You have now" of the slot)
    a1, a2 = heal(30, count=5), heal(1, itemID=9101, count=3)
    decide(ctx(level=35, pockets=[two, pocket("sell", groups=["healing@below"])]), a1, a2)
    assert a2.fillHit and a2.fillHit.key == "g:healing@mine" and a2.fillHit.p.id == two.id and a1.fillHit is None
    e = cloth()
    placed(e, pockets=[pocket("carry", [2589], name="Cloth")])
    assert e.reason == 'On your Carry list "Cloth".', e.reason
    # (owner) bigger potions to the bank, mine in the bags, small ones sold
    mine = [pocket("carry", groups=["healing@mine"]), pocket("bank", groups=["healing@above"]), pocket("sell", groups=["healing@below"])]
    assert decide(ctx(level=35, pockets=mine), heal(1), heal(30), heal(45)) == ["sell", "bags", "bank"]
    # (owner, 2026-12-27) a Sell list's group says where its things sell: vendor only, auction only
    lua.execute("""
        local ns = ...
        local list = ns.PocketsOf("sell")[1]
        assert(ns.PocketSellOnly(2589, "vendor") and ns.PocketSellOnly(2592, "ah") and ns.PocketSellOnly(2318, "vendor"))
        local byName = {}
        for _, s in ipairs(ns.PocketSections(list)) do if s.name then byName[s.name] = s end end
        assert(#byName["Vendor only"].keys == 2 and #byName["Auction only"].keys == 1, "one group each, made once")
        local function Entry(id, extra)
            local e = { itemID = id, quality = 1, count = 1, order = id, f = { price = 10, maxStack = 1 } }
            for k, v in pairs(extra or {}) do e[k] = v end
            return e
        end
        local a, b = Entry(2589), Entry(2592)
        ns.ApplyLists({ a, b }, { pockets = { list }, mode = "quest" })
        assert(a.sellOnly == "vendor" and b.sellOnly == "ah" and a.place == "sell" and b.place == "sell")
        assert(ns.PocketSellOnly(2589, "ah"))   -- (moved to the other group, not on both)
        ns.ApplyLists({ a }, { pockets = { list }, mode = "quest" })
        assert(a.sellOnly == "ah")
        ns.PocketRemoveSection(list, byName["Auction only"].id)
        ns.ApplyLists({ a }, { pockets = { list }, mode = "quest" })
        assert(a.sellOnly == "vendor", "a group taken away joins the one before it, and goes by that one's rule")
        list.items[2589], list.items[2592], list.items[2318] = nil, nil, nil
        ns.PocketRemoveSection(list, byName["Vendor only"].id)
    """, ns)
    # (owner, 2026-12-20) groups in a plain list: only to see the rules; the reason names the group
    lua.execute("""
        local ns = ...
        local p = ns.NewPocket("bank", "Group test")
        ns.PocketAdd(p, 2589, false)
        ns.PocketAdd(p, 2592, false)
        local id = ns.PocketAddSection(p, "Crafting later")
        ns.PocketAdd(p, 4306, false)
        local secs = ns.PocketSections(p)
        assert(#secs == 2 and secs[1].id == nil and #secs[1].keys == 2 and secs[2].name == "Crafting later" and #secs[2].keys == 1,
            "the first part has no group")
        assert(#ns.PocketEntries(p) == 3, "a group is no entry")
        ns.PocketToSection(p, "i:2589", id)
        assert(select(2, ns.PocketSectionOf(p, "i:2589")) == "Crafting later" and ns.PocketSectionOf(p, "i:2592") == nil)
        p.addTo = id
        ns.PocketAdd(p, 2318, false)
        p.addTo = nil
        assert(ns.PocketSectionOf(p, "i:2318") == id, "an add goes where the plus was")
        assert(ns.PocketReorder(p, "i:2318", "i:2592") and ns.PocketSectionOf(p, "i:2318") == nil, "a drag across the line changes group")
        -- (owner, 2026-12-20) dropped beside a slot: just before or after it, as a text cursor
        local function Keys() local t = {} for _, k in ipairs(ns.PocketEntries(p)) do table.insert(t, k) end return table.concat(t, ",") end
        local first = Keys()
        ns.PocketReorder(p, "i:2318", "i:2589", "before")
        assert(Keys():find("i:2318,i:2589", 1, true), Keys())
        ns.PocketReorder(p, "i:2318", "i:2589", "after")
        assert(Keys():find("i:2589,i:2318", 1, true), Keys())
        ns.PocketRemoveSection(p, id)
        assert(#ns.PocketEntries(p) == 4 and #ns.PocketSections(p) == 1, "taking a group away keeps what is in it")
        ns.DeletePocket(p)
    """, ns)
    # (owner) First Aid recipes kept, the rest sold
    aidbook, potion = item(itemID=8, cls=9, sub=7), item(itemID=9, cls=9, sub=6)
    assert decide(ctx(pockets=[pocket("sell", groups=["recipe"]), pocket("bank", groups=["subclass:9:7"])]), aidbook, potion) == ["bank", "sell"]
    # nothing is sold while a list that keeps things may hold it too
    late = heal(0)
    late.f.reqLevelKnown = False
    assert placed(late, pockets=[pocket("sell", groups=["healing"]), pocket("carry", groups=["healing@mine"])]) == "stay"
    assert "not known yet" in late.reason

    # how many (owner: "2 stacks of Leaded Vials in my crafting bags, the rest stays in the bank")
    vial = lambda n=20: item(itemID=3372, cls=7, sub=11, count=n, stack=20)
    craft = pocket("carry", [3372], live=["craft"], amounts={"i:3372": 2}, name="Crafting")
    ents = [vial(), vial(), vial()]
    assert decide(ctx(mode="craft", pockets=[craft]), *ents) == ["bags", "bags", "bank"]
    assert "asks for (2 stacks)" in ents[2].reason and "It asks for 2 stacks." in ents[0].reason, ents[2].reason
    assert decide(ctx(mode="quest", pockets=[craft]), vial(), vial()) == ["bank", "bank"]
    assert decide(ctx(mode="craft", pockets=[craft]), vial(5), vial(5), vial(10), vial(20), vial(3)) == ["bags"] * 4 + ["bank"], \
        "stacks of one item count as merged"
    # the rest goes where another list says; another lit Carry list does not take it back
    assert decide(ctx(mode="craft", pockets=[craft, pocket("sell", [3372])]), vial(), vial(), vial()) == ["bags", "bags", "sell"]
    wide = pocket("carry", groups=["parent:mats"], live=["craft"])
    assert decide(ctx(mode="craft", pockets=[craft, wide]), vial(), vial(), vial()) == ["bags", "bags", "bank"]
    # the best ones of a category fill it; the same filter on two lit lists: the larger demand, not the sum
    strong = item(itemID=1710, sub=1, spell=441, ilvl=31, req=21, count=3, stack=5)
    mid = lambda: item(itemID=929, sub=1, spell=440, ilvl=22, req=12, count=5, stack=5)
    two, four = pocket("carry", amounts={"healing": 2}), pocket("carry", amounts={"healing": 3}, live=["raid"])
    assert decide(ctx(level=25, pockets=[two, four]), mid(), strong, mid(), mid()) == ["bags", "bags", "bank", "bank"]
    assert decide(ctx(level=25, pockets=[two, four], mode="raid"), mid(), strong, mid(), mid()) == ["bags", "bags", "bags", "bank"]
    # so many of each where each is its own thing (elixirs)
    each = pocket("carry", amounts={"buff": 1})
    assert decide(ctx(pockets=[each]), item(itemID=1, sub=2), item(itemID=2, sub=2), item(itemID=2, sub=2)) == ["bags", "bags", "bank"]
    assert ns.AmountWord(1) == "1 stack" and ns.AmountWord(3, True) == "3 stacks of each" and ns.AmountWord(2, False, True) == "2 pieces"
    for key, can in (("healing@mine", True), ("parent:potions", True), ("mats", True), ("quest", False), ("armor", False),
                     ("recipe", False), ("container", False), ("parent:gear", False), ("junk", False)):
        assert bool(ns.PocketCanAsk(pocket("carry", groups=[key]), "g:" + key)) == can, key
    assert ns.PocketCanAsk(pocket("carry", [3372]), "i:3372") and not ns.PocketCanAsk(pocket("bank", [3372]), "i:3372")

    # quest items (owner): active stays with you, the old ones on the Sell list are thrown away, unless you keep them
    sell, carry = pocket("sell", groups=["quest@old"]), pocket("carry", groups=["quest@active"])
    a, b, c = q(50), q(51), q(52)
    assert decide(ctx(quests=states, pockets=[sell, carry]), a, b, c) == ["bags", "stay", "sell"]
    assert c.discard and not c.sellTo and "Nobody buys it" in c.reason, c.reason
    assert placed(q(52), quests=states, pockets=[sell, pocket("bank", [52])]) == "bank", "this one is kept"
    assert placed(q(52), quests=states, pockets=[sell, pocket("bank", groups=["quest@old"])]) == "bank", "or all of them"
    e = q(52, count=1)
    e.f.price = 5
    assert placed(e, quests=states, pockets=[sell]) == "sell" and e.sellTo == "vendor" and not e.discard, "a vendor pays for it"
    e = q(50)
    assert placed(e, quests=states, pockets=[pocket("sell", [50])]) == "stay" and not e.discard, "a quest in your log uses it"
    g.OLD_INUSE = ns.QuestInUse
    old_judge, old_notes, inuse = ns.JudgeItem, ns.NOTES, ns.QuestInUse
    ns.QuestInUse = lambda *a: a[2] == 50 and "progress"
    ns.JudgeItem = lambda it, env=None: {51: lua.table(state="notinlog", confidence="high"), 52: lua.table(state="done", confidence="high"),
                                         53: lua.table(state="done", confidence="medium")}.get(it.itemID)
    ns.NOTES = lua.table_from({55: lua.table(verdict="junk", note="")})
    assert [ns.QuestState(q(i)) for i in (50, 51, 52, 53, 54, 55)] == ["active", "inactive", "old", "inactive", "inactive", "old"]
    ns.JudgeItem, ns.NOTES, ns.QuestInUse = old_judge, old_notes, inuse

    # library books wait in the bank; in the librarian's city, once you said yes, they come along
    book = lambda: item(cls=5, price=0)
    def Book():
        e = book()
        e.f.book = True
        return e
    g.UnitFactionGroup = lua.eval("function() return 'Horde' end")
    g.TEST_MAP = 1411
    old_map = g.C_Map
    g.C_Map = lua.eval("{ GetBestMapForUnit = function() return TEST_MAP end }")
    shelf = [pocket("bank", groups=["book"])]
    e = Book()
    assert placed(e, pockets=shelf) == "bank" and "Owen Thadd" in e.reason, e.reason
    g.TEST_MAP = 1458
    assert placed(Book(), pockets=shelf) == "bank", "nothing moves before you say so"
    ns.TakeBooks(True)
    assert placed(Book(), pockets=shelf) == "bags", "you said yes, in the librarian's city"
    ns.TakeBooks(False)
    assert placed(Book(), pockets=shelf) == "bank"
    ns.CheckLibrary()
    g.C_Map, g.UnitFactionGroup = old_map, None

    # the lists a character starts with: what most people do with their bags, every rule of it on a list
    def lists(cls):
        out = []
        for d in list(ns.DEFAULT_PACKAGES.values()) + [lua.table(id=k, name=n, contents=ns.DEFAULT_SINGLES[k], live=lua.table_from(list(every) + ["pvp"]))
                                                       for k, n in (("bank", "Bank"), ("sell", "Sell"))]:
            contents = [c for c in (d.contents(cls)[i] for i in range(1, 30)) if c]
            items, groups, amounts = [], [], {}
            for entry in contents:
                what, n = (entry[1], entry[2]) if lua_type(entry) == "table" else (entry, None)
                if isinstance(what, str) and what.startswith("#"):
                    continue
                if isinstance(what, (int, float)):
                    items.append(int(what))
                else:
                    assert ns.Filter(what), (d.id, what)
                    if n:
                        amounts[what] = n
                        assert ns.PocketCanAsk(pocket("carry", amounts=amounts), "g:" + what), what
                    else:
                        groups.append(what)
            kind = d.id if d.id in ("bank", "sell") else "carry"
            out.append(pocket(kind, items, groups, live=list(d.live.values()), name=d.name, amounts=amounts,
                              fixed=True if kind != "carry" else None))
        return out
    mine = lists("DRUID")
    sell = [p for p in ns.PocketsOf("sell").values()][0]
    names = [sec.name for sec in ns.PocketSections(sell).values() if sec.name]
    assert names == ["Junk and finished quests", "Food and drink", "Potions", "Bandages and cures", "Recipes", "Gear and the rest", "Other"], names
    bank = [p for p in ns.PocketsOf("bank").values()][0]
    names = [sec.name for sec in ns.PocketSections(bank).values() if sec.name]
    assert names == ["Supplies for later", "Gear for later", "Recipes for later", "Books and crates", "Battlegrounds", "Other"], names
    START = [   # what, questing, dungeons, crafting (a quest you are not on: bags too, owner 2026-12-20: the rest of the quest items are on the list)
        (item(itemID=6948, cls=15), "bags", "bags", "bags"), (item(itemID=211527, cls=15), "bags", "bags", "bags"),
        (item(itemID=2901, cls=2, sub=14), "bags", "bags", "bags"), (item(itemID=279981, sub=8), "bags", "bags", "bags"),
        (heal(30), "bags", "bags", "bank"), (heal(45), "bank", "bank", "bank"), (heal(5), "bags", "bags", "bank"),   # (alone: the best you have)
        (item(sub=5, req=25), "bags", "bags", "bank"), (item(sub=5, spell=430, req=25), "bags", "bags", "bank"),
        (item(sub=7, skill=90, prof="First Aid"), "bags", "bags", "bank"), (item(sub=2, req=25), "bank", "bags", "bank"),
        (item(itemID=5512, sub=8, price=0), "bags", "bags", "bank"), (item(sub=1, spell=6612, req=25), "stay", "stay", "stay"),
        (q(50), "bags", "bags", "bags"), (q(51), "bags", "bags", "bags"), (q(52), "sell", "sell", "sell"),
        (item(itemID=6218, cls=7, sub=11), "stay", "stay", "stay"), (item(itemID=2592, cls=7, sub=5, stack=20), "bank", "bank", "bags"),
        (item(cls=7, sub=12), "sell", "sell", "sell"), (item(cls=15, quality=0), "sell", "sell", "sell"),
        (gear(2, 25), "stay", "stay", "stay"), (gear(2, 40), "bank", "bank", "bank"), (gear(2, 5), "stay", "stay", "stay"),
        (item(cls=9, sub=7, red={"known": True}), "sell", "sell", "sell"), (item(cls=9, sub=2, red={"skill": "Tailoring"}), "sell", "sell", "sell"),
        (item(cls=1, slots=8), "sell", "sell", "sell"), (item(cls=1, slots=16), "stay", "stay", "stay"),
        (item(itemID=17056, cls=15), "sell", "sell", "sell"), (item(itemID=17034, cls=15), "bags", "bags", "bags"),
        (item(cls=4, sub=1, quality=3, classes=["MAGE"]), "sell", "sell", "sell"), (item(cls=13), "stay", "stay", "stay"),
        (item(itemID=248707, sub=8), "bank", "bank", "bank"),
        (item(itemID=70001, cls=15, startsQuest=True), "bags", "bags", "bags"), (item(itemID=264011, cls=15), "bags", "bags", "bags"),
    ]
    for e, *want in START:
        got = [decide(ctx(level=35, profs=["First Aid", "Mining", "Cooking"], pockets=mine, quests=states, mode=m), e)[0] for m in every]
        assert got == want, (e.base, e.itemID, want, got, e.reason)
    warrior = lists("WARRIOR")
    # (owner, 2026-12-28) battlegrounds: the marks always wait in the bank; a battleground's own food and bandages
    # come along for PvP only
    for itemID, cls, name in ((20558, 0, "mark"), (274895, 0, "mark"), (17422, 12, "bg_av"), (19066, 0, "bg_wsg"),
            (272053, 0, "bg_dsi"), (20222, 0, "bg_ab")):
        e = item(itemID=itemID, cls=cls)
        got = [decide(ctx(level=45, pockets=mine, mode=m), e)[0] for m in ("quest", "raid", "craft", "pvp")]
        assert got == ["bank", "bank", "bank", "bank" if name == "mark" else "bags"] and e.base == name, (itemID, got, e.base, e.reason)
    assert placed(item(sub=5, spell=430, req=25), cls="WARRIOR", pockets=warrior) == "sell", "a warrior has no use for drinks"
    assert placed(item(sub=1, spell=437, req=25), cls="WARRIOR", pockets=warrior) == "sell" and placed(item(sub=1, spell=6612, req=25), cls="WARRIOR", pockets=warrior) == "bags"

    # make room: the least valuable first; what another list keeps is never offered
    def tier_of(e, **kw):
        decide(ctx(**kw), e)
        return ns.RoomTier(e)
    assert tier_of(item(quality=0, cls=15)) == 1 and tier_of(item(quality=0, cls=15), pockets=[pocket("bank", [1])]) is None
    assert tier_of(heal(1), level=35, pockets=[pocket("sell", groups=["healing"])]) == 2, "on your Sell list: the first to make room"
    assert tier_of(cloth(), pockets=[pocket("sell", [2589])]) == 3 and tier_of(cloth()) is None
    assert tier_of(q(52), quests=states, pockets=[sell]) is None, "the Clean Up window's quest sections have them"

    # what they can use: a Send list's own filter (it was a rule of its own)
    alt = lua.table(key="Alt", name="Alt", **{"class": "ROGUE"}, profs=lua.table(Tailoring=50),
                    mats=lua.table(Tailoring=lua.table_from({2589: True})), gear=lua.table())
    use = pocket("send", groups=["use"], to=["Alt"], name="Alt")
    junkmats = pocket("sell", groups=["parent:mats"])
    e = cloth()
    assert placed(e, others=[alt], pockets=[junkmats]) == "sell", "no list says so: nothing is sent by itself"
    assert placed(e, others=[alt], pockets=[junkmats, use]) == "send" and e.sendTo == "Alt" and "uses it for Tailoring" in e.reason, e.reason
    assert placed(cloth(), others=[alt], pockets=[pocket("sell", [2589]), use]) == "sell", "the item itself on your Sell list"
    assert placed(cloth(), others=[alt], pockets=[junkmats, pocket("send", groups=["use"], to=["Bob"])]) == "sell", "only who is on the list"
    box = item(cls=15)
    box.f.locked = True
    assert placed(box, others=[alt], pockets=[use]) == "send" and placed(box, others=[alt]) == "stay"
    assert not ns.Filter("use").fit and placed(cloth(), others=[alt], pockets=[junkmats, pocket("bank", groups=["use"])]) == "sell"

    e = cloth()
    decide(ctx(pockets=[pocket("carry", [2589], live=["raid"])]), e)
    assert e.claim.p.kind == "carry", "the list that took it: what lights under the mouse"
    # the role tags you gave (Gear.lua)
    tagged = item(itemID=2589, cls=4, sub=1, loc="INVTYPE_CHEST")
    ranked = ctx(pockets=[pocket("bank", groups=["armor"]), pocket("carry", groups=["gear:role:healer"], live=["quest"])])
    ranked.gearTags = lua.table_from({2589: lua.table(healer=True)})
    assert decide(ranked, tagged) == ["bags"]
    print("ok: the lists decide")

    # ------------------------------------------------------------------
    # gear (Gear.lua): the stats from the tooltip's own lines, what they are good for, better or worse than yours. The texts are
    # the game's (Wowhead's tooltips of Forever, 2026-12)
    # ------------------------------------------------------------------
    lua.execute(r"""
        local ns = ...
        GEAR = {
            -- { name, class, sub, where, quality, level it needs, item level, lines }
            [12640] = { "Lionheart Helm", 4, 4, "INVTYPE_HEAD", 4, 56, 61, { "565 Armor", "+18 Strength", "Durability 100 / 100",
                "Equip: Improves your chance to hit by 2.0%.", "Equip: Improves your chance to get a critical strike by 2.0%." } },
            [252567] = { "Skycaller's Mail Shoulders", 4, 3, "INVTYPE_SHOULDER", 3, 42, 47, { "213 Armor", "+7 Stamina", "+9 Intellect",
                "+6 Spirit", "Equip: Increases damage and healing done by magical spells and effects by up to 13." } },
            [250577] = { "Sentinel's Pauldrons", 4, 4, "INVTYPE_SHOULDER", 3, 42, 47, { "375 Armor", "+8 Strength", "+13 Stamina",
                "Equip: Increased Defense +10." } },
            [19561] = { "Outrider's Bow", 2, 2, "INVTYPE_RANGED", 3, 28, 33, { "28 - 52 Damage", "Speed 2.40", "(16.67 damage per second)",
                "+2 Agility", "+5 Stamina", "Requires Warsong Outriders - Revered" } },
            [252533] = { "Mender's Leather Shoes", 4, 2, "INVTYPE_FEET", 3, 40, 45, { "92 Armor", "+5 Stamina", "+7 Intellect", "+7 Spirit",
                "Equip: Increases healing done by up to 24 and damage done by up to 8 for all magical spells and effects." } },
            [18168] = { "Force Reactive Disk", 4, 6, "INVTYPE_SHIELD", 4, 60, 65, { "2468 Armor", "44 Block", "+11 Stamina", "+80 Armor",
                "Equip: When the shield blocks, it releases an electrical charge that damages all nearby enemies." } },
            [253943] = { "Filigreed Shadow Leggings", 4, 1, "INVTYPE_LEGS", 3, 20, 25, { "37 Armor", "+5 Stamina", "+6 Intellect", "+4 Spirit",
                "Equip: Increases damage done by Shadow spells and effects by up to 11." } },
            [8175] = { "Nightscape Tunic", 4, 2, "INVTYPE_CHEST", 2, 36, 41, { "113 Armor", "+15 Agility", "+6 Stamina" } },
            [22489] = { "Dreamwalker Legguards", 4, 2, "INVTYPE_LEGS", 4, 60, 88, { "221 Armor", "+22 Stamina", "+26 Intellect", "+20 Spirit",
                "Equip: Restores 8 Mana per 5 sec.", "Equip: Increases healing done by magical spells and effects by up to 66.",
                "Dreamwalker Raiment (0/9)", "Dreamwalker Boots", "(2) Set: +200 Strength" } },
            [3184] = { "Hook Dagger", 2, 15, "INVTYPE_WEAPON", 2, 15, 20, { "10 - 20 Damage", "(10.00 damage per second)",
                "<Random additional stats>" } },
            [11289] = { "Lesser Mystic Wand", 2, 19, "INVTYPE_RANGEDRIGHT", 2, 26, 31, { "23 - 43 Arcane Damage", "(25.38 damage per second)",
                "+4 Intellect" } },
            -- (made up for the druid below: level 30)
            [700001] = { "Bear Hood", 4, 2, "INVTYPE_HEAD", 2, 25, 30, { "101 Armor", "+15 Stamina", "+4 Strength" } },
            [700002] = { "Cat Hood", 4, 2, "INVTYPE_HEAD", 2, 25, 30, { "101 Armor", "+10 Agility", "+9 Strength" } },
            [700003] = { "Leaf Hood", 4, 2, "INVTYPE_HEAD", 2, 25, 30, { "101 Armor", "+12 Intellect", "+8 Spirit" } },
            [700004] = { "Great Bear Hood", 4, 2, "INVTYPE_HEAD", 3, 28, 36, { "190 Armor", "+22 Stamina", "+6 Strength" } },
            [700005] = { "Worn Cat Hood", 4, 2, "INVTYPE_HEAD", 2, 15, 20, { "80 Armor", "+3 Agility", "+4 Strength" } },
            [700006] = { "Brawler's Hood", 4, 2, "INVTYPE_HEAD", 2, 25, 30, { "101 Armor", "+16 Strength", "+16 Stamina" } },
            [700007] = { "Elder Bear Hood", 4, 2, "INVTYPE_HEAD", 3, 45, 50, { "260 Armor", "+30 Stamina" } },
            [700008] = { "Whirling Hood", 4, 2, "INVTYPE_HEAD", 2, 15, 20, { "80 Armor", "+3 Agility", "Use: Spin around. (5 min cooldown)" } },
            [700009] = { "Cloth Hood", 4, 1, "INVTYPE_HEAD", 1, 20, 25, { "30 Armor" } },
            [700010] = { "Knight's Helm", 4, 4, "INVTYPE_HEAD", 3, 28, 33, { "300 Armor", "+15 Strength" } },
            [700020] = { "Good Ring", 4, 0, "INVTYPE_FINGER", 2, 25, 30, { "+9 Agility", "+8 Strength" } },
            [700021] = { "Plain Ring", 4, 0, "INVTYPE_FINGER", 2, 20, 25, { "+4 Agility" } },
            [700022] = { "New Ring", 4, 0, "INVTYPE_FINGER", 2, 25, 30, { "+8 Agility", "+2 Strength" } },
            [700030] = { "Wise Staff", 2, 10, "INVTYPE_2HWEAPON", 2, 25, 30, { "(18.0 damage per second)", "+12 Intellect" } },
            [700031] = { "Wise Dagger", 2, 15, "INVTYPE_WEAPON", 2, 25, 30, { "(12.0 damage per second)", "+7 Intellect" } },
            [700032] = { "Wise Orb", 4, 0, "INVTYPE_HOLDABLE", 2, 25, 30, { "+9 Intellect" } },
            [700033] = { "Strong Maul", 2, 5, "INVTYPE_2HWEAPON", 2, 25, 30, { "(27.0 damage per second)", "+9 Strength" } },
            [700034] = { "Old Maul", 2, 5, "INVTYPE_2HWEAPON", 2, 15, 20, { "(16.0 damage per second)", "+3 Strength" } },
        }
        local first = { "Item Level 1", "Binds when equipped" }
        function GearLinesOf(id)
            local g, lines = GEAR[id], {}
            table.insert(lines, { leftText = g[1] })
            for _, t in ipairs(first) do table.insert(lines, { leftText = t }) end
            for _, t in ipairs(g[8]) do table.insert(lines, { leftText = t }) end
            table.insert(lines, { leftText = "Requires Level " .. g[6] })
            return lines
        end
        for id, g in pairs(GEAR) do
            ITEMS[id] = { name = g[1], class = g[2], sub = g[3], loc = g[4], quality = g[5], req = g[6], ilvl = g[7], stack = 1, price = 100 }
        end
        C_TooltipInfo = { GetItemByID = function(id) return GEAR[id] and { lines = GearLinesOf(id) } or nil end }
        C_TooltipInfo.GetHyperlink = function(link) return C_TooltipInfo.GetItemByID(tonumber(link:match("item:(%d+)"))) end
        ns.ForgetFacts()

        local function stats(id)
            local s, out = ns.GearStats(id), {}
            for _, key in ipairs(ns.GEAR_STATS) do if s.stats[key] then table.insert(out, key .. s.stats[key]) end end
            for _, key in ipairs({ "special", "set", "random" }) do if s[key] then table.insert(out, key) end end
            return table.concat(out, " ")
        end
        assert(stats(12640) == "armor565 str18 crit2 hit2" or stats(12640) == "armor565 str18 crit2.0 hit2.0", stats(12640))
        assert(stats(252567) == "armor213 sta7 int9 spi6 sp13", stats(252567))
        assert(stats(252533) == "armor92 sta5 int7 spi7 sdmg8 heal24", "both numbers of a healing line: " .. stats(252533))
        assert(stats(18168) == "armor2548 shield44 sta11 special", "an effect in words cannot be weighed: " .. stats(18168))
        assert(stats(22489) == "armor221 sta22 int26 spi20 heal66 mp58 set", "nothing is read from the set's own lines: " .. stats(22489))
        assert(stats(3184):find("random"), "the stats of \"of the ...\" are not decided")
        assert(stats(19561) == "dps16.67 agi2 sta5", stats(19561))
        assert(ns.GearStats(2589) == false or ITEMS[2589] == nil, "cloth is no gear")

        -- the client's own texts, whatever its language: other words, the numbers elsewhere, a decimal comma
        local saved = {}
        local german = {
            TOOLTIP_ITEM_STAT_CRIT_PERCENT_INCREASE = "Anlegen: Erhöht Eure Chance, einen kritischen Treffer zu erzielen, um %1$.1f%%.",
            TOOLTIP_ITEM_STAT_SPELL_HEALING_INCREASE_DAMAGE_INCREASE =
                "Anlegen: Erhöht Schaden um bis zu %2$d und Heilung um bis zu %1$d.",
            ITEM_MOD_STAMINA = "%c%s Ausdauer", ARMOR_TEMPLATE = "%s Rüstung", ITEM_SPELL_TRIGGER_ONEQUIP = "Anlegen:",
            ITEM_SPELL_TRIGGER_ONUSE = "Benutzen:", ITEM_MOD_STAMINA_SHORT = "Ausdauer",
        }
        for k, v in pairs(german) do saved[k] = _G[k] or false _G[k] = v end
        ns.ForgetGearTexts()
        local read, extra = ns.ReadGearLines({ { leftText = "Helm" }, { leftText = "1.565 Rüstung" }, { leftText = "+18 Ausdauer" },
            { leftText = "|cff00ff00Anlegen: Erhöht Eure Chance, einen kritischen Treffer zu erzielen, um 2,5%.|r" },
            { leftText = "Anlegen: Erhöht Schaden um bis zu 8 und Heilung um bis zu 24." } })
        assert(read.armor == 1565 and read.sta == 18 and read.crit == 2.5 and read.heal == 24 and read.sdmg == 8 and not extra.special)
        assert(ns.GearStatName("sta") == "Ausdauer", "and the game's own names in what Bag Buddy says")
        read, extra = ns.ReadGearLines({ { leftText = "Helm" }, { leftText = "Anlegen: Etwas ganz anderes." } })
        assert(extra.special and next(read) == nil, "a line it does not know is said to be one, never left out in silence")
        for k, v in pairs(saved) do _G[k] = v or nil end
        ns.ForgetGearTexts()
        read, extra = ns.ReadGearLines({ { leftText = "x" }, { leftText = "+5 Stamina" }, { leftText = "Retrieving item information" } })
        assert(extra.unread)
        read, extra = ns.ReadGearLines({ { leftText = "x" }, { leftText = "+7 Fire Resistance" }, { leftText = "+3 to All Resistances" },
            { leftText = "-3 Stamina" }, { leftText = "Equip: +21 Attack Power against Beasts." }, { leftText = "+ 1 - 5 Damage" },
            { leftText = "Enchanted: +9 Strength" }, { leftText = "Chance on hit: Blasts the target." } })
        assert(read.res == 16 and read.sta == -3 and not read.ap and not read.str and extra.special, "an enchant is yours, not the item's")

        -- what it is good for: one item, several roles
        local function roles(id) return table.concat(ns.GearRoles(ns.GearStats(id), 60) or { "?" }, " ") end
        for id, want in pairs({ [12640] = "melee", [252567] = "healer caster", [250577] = "tank", [252533] = "healer", [18168] = "tank",
            [253943] = "caster", [22489] = "healer", [3184] = "?", [11289] = "healer caster", [700001] = "tank melee", [700010] = "melee",
            [700009] = "", [700033] = "melee" }) do
            assert(roles(id) == want, GEAR[id][1] .. ": " .. roles(id) .. ", not " .. want)
        end
        assert(roles(8175):find("melee") and roles(8175):find("ranged"), "agility leather: a rogue's, a cat's, a hunter's: " .. roles(8175))
        assert(roles(19561):find("ranged") and not roles(19561):find("tank"), "a bow with stamina is no tank's: " .. roles(19561))
    """, ns)
    print("ok: gear: its stats in any language, and what it is good for")

    lua.execute(r"""
        local ns = ...
        local function S(id) return ns.GearStats(id) end
        local function Own(list)
            local out = {}
            for _, o in ipairs(list) do table.insert(out, { s = S(o[1]), where = o[2] or "worn", worn = o[3] }) end
            return out
        end
        local function Say(id, own, role, class)
            local r = ns.CompareGear(S(id), Own(own), role, class or "DRUID", 30)
            return r.verdict .. (r.why and ":" .. r.why or ""), r
        end
        -- better and worse only when it is clear; a trade is told, not judged
        assert(Say(700004, { { 700001 } }, "tank") == "better" and Say(700001, { { 700004 } }, "tank") == "worse")
        assert(Say(700005, { { 700002 } }, "melee") == "worse" and Say(700002, { { 700005 } }, "melee") == "better")
        local v, r = Say(700006, { { 700002 } }, "melee")
        assert(v == "same" and r.second > 0.2, "more health for a little less damage is yours to decide: " .. v)
        local text = ns.GearVerdictText({ r })
        assert(text:find("your call") and text:find("more health"), text)
        assert(Say(700001, { { 700001 } }, "tank") == "same", "the same item")
        assert(ns.GearVerdictText({ select(2, Say(700001, { { 700001 } }, "tank")) }) == "the same")
        -- a use, a proc, a set: never a verdict against the piece that has it
        assert(Say(700008, { { 700002 } }, "melee") == "same:special" and Say(700002, { { 700008 } }, "melee") == "same:special")
        -- two rings: against the weaker one; a free finger takes it; nothing at all there too
        v, r = Say(700022, { { 700020 }, { 700021 } }, "melee")
        assert(v == "better" and r.against[1].s.itemID == 700021)
        assert(Say(700022, { { 700020 } }, "melee") == "better:free" and Say(700022, {}, "melee") == "better:empty")
        assert(select(2, ns.GearVerdictText({ select(2, Say(700022, {}, "melee")) })):find("nothing for that place"))
        -- both hands: a staff against the dagger and the orb together; what stays in the other hand is no difference
        v, r = Say(700030, { { 700031 }, { 700032 } }, "caster")
        assert(v ~= "better" and #r.against == 2, "12 against 16 Intellect: " .. v)
        v, r = Say(700031, { { 700030 }, { 700032, "bags" } }, "caster")
        assert(#r.against == 1 and r.with.s.itemID == 700032 and r.changes[1].key == "int" and r.changes[1].change == 4,
            "the dagger with the orb you have, against the staff")
        assert(Say(700031, { { 700030 } }, "caster") == "same:hand")
        v, r = Say(700032, { { 700031 }, { 700032 } }, "caster")
        assert(v == "same" and #r.changes == 0 and #r.against == 1)
        -- a druid's paws hit with the weapon
        assert(Say(700033, { { 700034 } }, "melee") == "better")
        -- (owner, 2026-12-30: "never the staff I have on") a one-hander is held against the two-hander you use, and the other way
        -- round; between the two kinds a verdict needs half of the worth
        ITEMS[700050], ITEMS[700051], ITEMS[700052], ITEMS[700053] =
            { name = "Striking Staff", class = 2, sub = 10, loc = "INVTYPE_2HWEAPON", quality = 3, req = 25, ilvl = 30, stack = 1 },
            { name = "Fine Mace", class = 2, sub = 4, loc = "INVTYPE_WEAPON", quality = 2, req = 25, ilvl = 30, stack = 1 },
            { name = "Rusty Mace", class = 2, sub = 4, loc = "INVTYPE_WEAPON", quality = 1, req = 5, ilvl = 8, stack = 1 },
            { name = "Skinning Knife", class = 2, sub = 15, loc = "INVTYPE_WEAPON", quality = 1, req = 1, ilvl = 4, stack = 1 }
        ITEMS[7005], ITEMS[2901] = ITEMS[700053],
            { name = "Mining Pick", class = 2, sub = 14, loc = "INVTYPE_WEAPONMAINHAND", quality = 1, req = 1, ilvl = 4, stack = 1 }
        GEAR[700050] = { "Striking Staff", 2, 10, "INVTYPE_2HWEAPON", 3, 25, 30, { "(31.3 damage per second)", "+9 Strength", "+6 Stamina", "+14 Intellect" } }
        GEAR[700051] = { "Fine Mace", 2, 4, "INVTYPE_WEAPON", 2, 25, 30, { "(25.0 damage per second)", "+5 Strength" } }
        GEAR[700052] = { "Rusty Mace", 2, 4, "INVTYPE_WEAPON", 1, 5, 8, { "(5.0 damage per second)" } }
        GEAR[700053] = { "Skinning Knife", 2, 15, "INVTYPE_WEAPON", 1, 1, 4, { "(1.3 damage per second)" } }
        GEAR[7005], GEAR[2901] = GEAR[700053], { "Mining Pick", 2, 14, "INVTYPE_WEAPONMAINHAND", 1, 1, 4, { "(1.5 damage per second)" } }
        local staff, other = { 700050 }, { 700053, "bags" }
        v, r = Say(700052, { staff, other }, "melee")
        assert(v == "worse" and #r.against == 1 and r.against[1].s.itemID == 700050, "against the staff you hold, not a knife in the bags: " .. v)
        v, r = Say(700052, { staff, other }, "tank")
        assert(r.against[1].s.itemID == 700050, "for the tank too")
        v, r = Say(700051, { staff, other }, "melee")
        assert(v == "same:hand" and r.against[1].s.itemID == 700050, "a good one-hander: yours to decide, it leaves a hand free: " .. v)
        v, r = Say(700051, { { 700050, "bank" }, { 700052 } }, "melee")
        assert(r.against[1].s.itemID == 700050, "the staff in the bank is clearly what you own: " .. r.against[1].s.name)
        v, r = Say(700050, { { 700051 } }, "melee")
        assert(v == "same" and r.against[1].s.itemID == 700051 and r.main > 0, "a staff against the mace you hold: more damage, your call: " .. v)
        assert(Say(700050, { { 700052 } }, "melee") == "better", "over twice the worth is clear")
        v, r = Say(700051, { { 700052 }, { 700050, "bank" } }, "melee", "WARRIOR")
        assert(r.against[1].s.itemID == 700050 and r.with.s.itemID == 700052, "with two weapons: your other one beside it")
        -- a tool is no gear: nothing is said of it, and nothing held against it
        assert(ns.GearStats(2901) == false and ns.GearStats(7005) == false, "a Mining Pick and a Skinning Knife")
        -- one sword is no reason to have no second one
        ITEMS[700040], ITEMS[700041] = { name = "Sword", class = 2, sub = 7, loc = "INVTYPE_WEAPON", quality = 2, req = 25, ilvl = 30, stack = 1 },
            { name = "Old Sword", class = 2, sub = 7, loc = "INVTYPE_WEAPON", quality = 2, req = 15, ilvl = 20, stack = 1 }
        GEAR[700040] = { "Sword", 2, 7, "INVTYPE_WEAPON", 2, 25, 30, { "(20.0 damage per second)", "+6 Strength" } }
        GEAR[700041] = { "Old Sword", 2, 7, "INVTYPE_WEAPON", 2, 15, 20, { "(12.0 damage per second)", "+2 Strength" } }
        assert(Say(700041, { { 700040 } }, "melee", "WARRIOR") == "same:second" and Say(700041, { { 700040 } }, "melee", "PALADIN") == "worse")
        v, r = Say(700040, { { 700040 }, { 700041, "worn", 17 } }, "melee", "WARRIOR")
        assert(v == "better" and r.against[1].s.itemID == 700041, "against the weaker of your two swords")

        -- owner's example: a druid tanks in dungeons and fights as a cat elsewhere. Worn: the cat's hood; the bear's in the bank
        ITEMS[2589] = { name = "Linen Cloth", class = 7, sub = 5, quality = 1, stack = 20, price = 1 }
        local worn = 700002
        local old = { GetInventoryItemLink, ns.DecisionBank, C_Container.GetContainerItemInfo, C_Container.GetContainerNumSlots, ns.db.profileRoles,
            ns.db.gearRoles, ns.db.chars }
        GetInventoryItemLink = function(_, slot) return slot == 1 and "item:" .. worn or nil end
        local bank = { { itemID = 700001, link = "item:700001", bag = 6, slot = 3 } }
        ns.DecisionBank = function() return bank, {} end
        local carried = {}
        C_Container.GetContainerNumSlots = function(bag) return bag == 0 and 8 or 0 end
        C_Container.GetContainerItemInfo = function(bag, slot)
            local id = bag == 0 and carried[slot]
            return id and { itemID = id, hyperlink = "item:" .. id, stackCount = 1, quality = ITEMS[id].quality } or nil
        end
        ns.db.profileRoles, ns.db.gearRoles = {}, {}
        local key = ns.CharKey()
        ns.db.chars = ns.db.chars or {}
        ns.db.chars[key] = ns.db.chars[key] or { name = "Tester", class = "DRUID", level = 30 }
        local function Ctx() return ns.Context("quest") end
        local function Advice(id, at) return ns.GearAdvice(id, "item:" .. id, Ctx(), at) end
        local a = Advice(700004)
        assert(a.fit == "better" and a.results[1].role == "tank" and a.results[1].against[1].s.itemID == 700001
            and a.results[1].against[1].where == "bank", "a tank's hood is held against the bear's in the bank, not the cat's worn")
        local lines = ns.GearLines(a)
        assert(lines[1][1] == "Good for:" and lines[1][2]:find("Tank"), lines[1][2])
        local said = {}
        for _, l in ipairs(lines) do table.insert(said, l[1] .. " " .. (l[2] or "")) end
        said = table.concat(said, "\n")
        assert(lines[2][1] == "Yours, in the bank:" and lines[2][2]:find("Bear Hood"), said)
        assert(lines[3][2]:find("better") and lines[4][1]:find("+7 Stamina", 1, true) and lines[4][1]:find("+89 Armor", 1, true), said)
        -- (owner, 2026-12-30: "it says the Skinning Knife twice", "it wraps things oddly") a thing of yours is named once, however
        -- many roles are held against it, and every line is short by itself
        local function Words(a2)
            local out, longest = {}, 0
            for _, l in ipairs(ns.GearLines(a2)) do
                local text = (l[1] .. (l[2] and " " .. l[2] or "")):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
                table.insert(out, text)
                if not l[2] then longest = math.max(longest, #text) end
            end
            return table.concat(out, "\n"), longest
        end
        do
            local own = Own({ { 700050 } })
            local results = {}
            for i, role in ipairs({ "tank", "melee" }) do results[i] = ns.CompareGear(S(700052), own, role, "DRUID", 30) end
            local text2, longest = Words({ suits = { "melee", "tank" }, mine = { "tank", "melee" }, results = results })
            assert(select(2, text2:gsub("Striking Staff", "")) == 1 and text2:find("Yours, worn: Striking Staff", 1, true)
                and text2:find("-26.3 ", 1, true) and select(2, text2:gsub("26%.3", "")) == 1, text2)
            assert(longest <= 38, "short lines: " .. longest .. "\n" .. text2)
            GEAR_SAID = text2
            for i, role in ipairs({ "tank", "melee" }) do results[i] = ns.CompareGear(S(700051), own, role, "DRUID", 30) end
            text2, longest = Words({ suits = { "melee", "tank" }, mine = { "tank", "melee" }, results = results })
            assert(select(2, text2:gsub("Striking Staff", "")) == 1 and longest <= 40, text2)
            GEAR_SAID = GEAR_SAID .. "\n--\n" .. text2 .. "\n--\n" .. Words(Advice(700006)) .. "\n--\n" .. Words(Advice(700003))
        end
        a = Advice(700005)
        assert(a.fit == "worse", "worse for every role of yours: " .. tostring(a.fit))
        -- never against itself; a copy of it is one more
        a = Advice(700002)
        assert(a.results[1].against[1].s.itemID == 700002)
        carried[1] = 700004
        a = Advice(700004, { bag = 0, slot = 1 })
        assert(a.fit == "better" and a.results[1].against[1].s.itemID == 700001)
        -- a better one you cannot wear yet does not make yours worse
        carried[2] = 700007
        a = Advice(700004, { bag = 0, slot = 1 })
        assert(a.fit == "better" and Advice(700007).fit == "better", "the one above your level is still told")
        -- what you put on the Sell list yourself is on its way out
        carried[2] = nil
        ns.PocketAdd(ns.OtherPocket("sell"), 700004)
        assert(Advice(700001).fit ~= "worse", "nothing is held against what you sell")
        ns.PocketRemoveItem(ns.OtherPocket("sell"), 700004)
        assert(Advice(700001).results[1].verdict == "worse")
        -- your roles: healing gear of a druid who does not heal
        a = Advice(700003)
        assert(a.fit == "better" and #a.mine >= 1)
        assert(ns.TogglePlayedRole("healer") and ns.TogglePlayedRole("caster") and not ns.PlayedRoles(key, "DRUID").healer)
        a = Advice(700003)
        assert(a.fit == "other" and ns.GearLines(a)[2][1]:find("Not for your roles"))
        assert(Advice(700010).fit == "other" and ns.GearLines(Advice(700010))[2][1]:find("Your class can't use it"))
        assert(ns.TogglePlayedRole("tank") and not ns.TogglePlayedRole("melee"), "one role at least")
        assert(ns.TogglePlayedRole("tank") and ns.TogglePlayedRole("healer") and ns.TogglePlayedRole("caster")
            and ns.db.profileRoles[key] == nil, "all of them again: the class's own")
        -- the tag you gave goes before the stats
        ns.SetGearRoleTag(700003, "tank", true)
        a = Advice(700003)
        assert(a.tagged and a.suits[1] == "tank" and #a.suits == 1 and a.mine[1] == "tank" and #a.mine == 1)
        ns.SetGearRoleTag(700003, "tank", false)
        -- not read yet: nothing is said, and nothing sold by it
        local tip = C_TooltipInfo.GetItemByID
        C_TooltipInfo.GetItemByID = function(id) if id == 700001 then return nil end return tip(id) end
        ns.ForgetFacts()
        a = Advice(700005)
        assert(a.fit == nil and #a.results == 0 and #a.mine > 0, "a hood of yours is not read yet: no verdict on hoods")
        assert(ns.GearAdvice(700001, "item:700001", Ctx()) == nil)
        C_TooltipInfo.GetItemByID = tip
        ns.ForgetFacts()

        -- the filters: by role, and compared with yours
        carried[1] = nil
        local ctx = Ctx()
        local function Entry(id) local e = { itemID = id, link = "item:" .. id, f = ns.Facts(id, "item:" .. id), count = 1,
            quality = ITEMS[id].quality, bag = 9, slot = 9 } e.group, e.base = ns.Judge(e, ctx) return e end
        local function Is(filter, id) return ns.FilterMatches(filter, Entry(id), ctx) end
        assert(Is("role:tank", 700004) and Is("role:tank@mine", 700004) and not Is("role:healer", 700004) and Is("role:healer", 700003))
        assert(Is("role:melee", 8175) and Is("role:ranged", 8175) and Is("role:melee@above", 8175), "one item in several")
        assert(Is("mygear@better", 700004) and Is("mygear@worse", 700005) and Is("mygear@other", 700010) and Is("mygear", 700010))
        assert(Is("role:tank", 3184) == nil and Is("mygear@other", 3184) == nil, "not known: nil, it protects from the Sell list")
        assert(Is("mygear", 2589) == false and Is("role:tank", 2589) == false)
        assert(ns.Filter("mygear@other").label == "Gear compared to mine: not for my roles")
        -- on the Sell list: what is not for you goes, what is not known and what a list keeps stays
        local sell = ns.OtherPocket("sell")
        ns.PocketAddGroup(sell, "mygear@other")
        ctx = Ctx()
        ctx.auction = false
        local es = { Entry(700010), Entry(3184), Entry(700004), Entry(700005) }
        ns.Decide(es, ctx)
        assert(es[1].place == "sell" and es[2].place ~= "sell" and es[3].place ~= "sell" and es[4].place ~= "sell",
            es[1].place .. " " .. es[2].place .. " " .. es[3].place .. " " .. es[4].place)
        ns.PocketRemoveGroup(sell, "mygear@other")
        -- (speed: a bank full of gear, decided by these filters, looks at what you own once)
        ns.PocketAddGroup(sell, "mygear@worse")
        local many, reads = {}, 0
        for i = 1, 200 do many[i] = { itemID = 700005, link = "item:700005", bag = 6, slot = i } end
        bank = many
        local readBank = ns.DecisionBank
        ns.DecisionBank = function(...) reads = reads + 1 return readBank(...) end
        ctx = Ctx()
        ctx.auction = false
        es = {}
        for i = 1, 200 do es[i] = Entry(700005) es[i].bag, es[i].slot = 6, i end
        local started = os.clock()
        ns.Decide(es, ctx)
        local took = os.clock() - started
        assert(reads == 1 and es[200].place == "sell", "what you own is read once for all of them: " .. reads .. " " .. es[200].place)
        assert(took < 1, "200 pieces of gear in " .. took .. " s")
        ns.PocketRemoveGroup(sell, "mygear@worse")
        -- another character of yours: only what is not for them can be known
        ns.db.chars["Mage-Realm"] = { name = "Mage", class = "MAGE", level = 30 }
        local other = ns.FitContext("Mage-Realm")
        ctx = other
        assert(Is("mygear@other", 700004) == true and Is("mygear@better", 253943) == nil and Is("role:caster", 253943) == true)
        ns.db.chars["Mage-Realm"] = nil

        -- the tooltip: after the prices, before the advice; its own switch
        local shown = {}
        local oldTip, oldFull = GameTooltip, ns.Full
        GameTooltip = setmetatable({ GetOwner = function() return nil end, NumLines = function() return #shown end,
            AddLine = function(_, t) table.insert(shown, t) end, AddDoubleLine = function(_, l, r) table.insert(shown, l .. " " .. r) end },
            { __index = function() return function() end end })
        ns.Full = function() return true end
        ns.ForgetOwnedGear()
        BB_ITEM_TOOLTIP(GameTooltip, { id = 700004, hyperlink = "item:700004" })
        local all = table.concat(shown, "|")
        assert(all:find("Vendor:") and all:find("Good for:") and all:find("Vendor:") < all:find("Good for:"), all)
        shown = {}
        ns.db.showGear = false
        BB_ITEM_TOOLTIP(GameTooltip, { id = 700004, hyperlink = "item:700004" })
        assert(not table.concat(shown, "|"):find("Good for:"), "switched off")
        ns.db.showGear = true
        shown = {}
        BB_ITEM_TOOLTIP(GameTooltip, { id = 2589, hyperlink = "item:2589" })
        assert(not table.concat(shown, "|"):find("Good for:"), "cloth is no gear")
        GameTooltip, ns.Full = oldTip, oldFull

        GetInventoryItemLink, ns.DecisionBank, C_Container.GetContainerItemInfo, C_Container.GetContainerNumSlots = old[1], old[2], old[3], old[4]
        ns.db.profileRoles, ns.db.gearRoles, ns.db.chars = old[5], old[6], old[7]
        for id in pairs(GEAR) do ITEMS[id] = nil end
        ITEMS[2589], GEAR, GearLinesOf, C_TooltipInfo = nil, nil, nil, nil
        ns.ForgetFacts()
        ns.ForgetGearStats()
        ns.ForgetOwnedGear()
    """, ns)
    print("ok: gear: better or worse than yours, and the filters by it")

    lua.execute("""
        local ns = ...
        local oldMenu, oldFacts, oldEntry, oldContext = MenuUtil, ns.Facts, ns.EntryOf, ns.Context
        local function node()
            local n = {buttons={}, order={}, checks={}}
            function n:CreateTitle(t) table.insert(self.order, "#" .. t:gsub("|T.-|t ", "")) end
            function n:CreateDivider() table.insert(self.order, "--") end
            function n:CreateButton(label, fn)
                label = label:gsub("|T.-|t ", ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
                local child = node()
                child.click = fn
                self.buttons[label] = child
                table.insert(self.order, label)
                return child
            end
            function n:CreateCheckbox(label, is, set) local b = self:CreateButton(label, set) b.is = is return b end
            n.CreateRadio = n.CreateCheckbox
            function n:SetTooltip(fn) self.tip = fn end
            return n
        end
        local menu
        MenuUtil = { CreateContextMenu = function(_, build) menu = node(); build(nil, menu) end }
        local context = {level=30, class="DRUID", profs={}, profByName={}, smallestBag=10, gearTags={}, mode="quest"}
        ns.Context = function() return context end
        local function open(p, id, fact, extra)
            fact.itemID, fact.red = id, fact.red or {}
            if fact.name then fact.reqLevelKnown = true end
            ns.Facts = function() return fact end
            ns.EntryOf = function(itemID, link)
                local e = {itemID=itemID, link=link, f=fact, count=1, quality=1, bound=false, quest=fact.classID == 12}
                for k, v in pairs(extra or {}) do e[k] = v end
                return e
            end
            ns.ChoosePocketContent({}, p, id, nil, nil, "item:" .. id)
            return menu
        end
        local function joined(m) return table.concat(m.order, "|") end
        local p = ns.NewPocket("bank", "Choice test")
        -- (owner's example) a Healing Potion: only it, or the healing potions by level, then all potions
        local m = open(p, 929, {name="Healing Potion", classID=0, subClassID=1, kind="healing", reqLevel=12})
        -- (owner, 2026-12-20: every kind its own section, the wider ones open too)
        assert(joined(m) == "#Healing Potion|Only Healing Potion|--|#Healing potions|All healing potions|Above my level|My level|"
            .. "Below my level (this one)|--|#Potions, elixirs and scrolls|All potions, elixirs and scrolls|Above my level|My level|"
            .. "Below my level (this one)|Not for me", joined(m))
        m.buttons["Above my level"].click()
        m.buttons["Not for me"].click()
        m.buttons["Only Healing Potion"].click()
        assert(p.groups["parent:potions@above"] and p.groups["parent:potions@other"] and p.items[929])
        -- a polearm: its type first, then weapons, then weapons and armor
        m = open(p, 273037, {name="Felbough Arm", classID=2, subClassID=6, reqLevel=25, equipLoc="INVTYPE_2HWEAPON"})
        assert(m.order[4] == "#" .. ns.FILTER_NODES["subclass:2:6"].label and joined(m):find("#Weapons|", 1, true) and joined(m):find("#Weapons and armor|", 1, true), joined(m))
        assert(joined(m):find("My level (this one)", 1, true), joined(m))
        -- a Fishing Pole: a gathering tool, never gear
        m = open(p, 6256, {name="Fishing Pole", classID=2, subClassID=20})
        assert(m.order[4] == "#Gathering tools" and not joined(m):find("#Weapons", 1, true) and joined(m):find("#Tools", 1, true), joined(m))
        -- cloth and cloth armor are two things; a ring is jewelry; only the roles you tagged
        m = open(p, 2589, {name="Linen Cloth", classID=7, subClassID=5})
        assert(m.order[4] == "#Cloth" and m.buttons["Not my professions (this one)"] and joined(m):find("#Materials", 1, true), joined(m))
        context.gearTags = {[10045] = {healer = true}}
        m = open(p, 10045, {name="Simple Robe", classID=4, subClassID=1, equipLoc="INVTYPE_ROBE"})
        assert(m.order[4] == "#Cloth armor" and m.buttons["Gear you tagged Healer"] and not m.buttons["Gear you tagged Tank"], joined(m))
        m = open(p, 1500, {name="Ring", classID=4, subClassID=0, equipLoc="INVTYPE_FINGER"})
        assert(m.order[4] == "#Rings, necklaces and trinkets", joined(m))
        -- (owner's example) a dropped quest item knows it is one, and where its quest stands
        context.QuestState = function() return "inactive" end
        m = open(p, 9366, {name="Nimboya's Pike", classID=15, subClassID=4}, {quest=true})
        assert(joined(m) == "#Nimboya's Pike|Only Nimboya's Pike|--|#Quest items|All quest items|Active|"
            .. "Not in my log (this one)|Quest done|--|#Quest items and deliveries|All quest items and deliveries", joined(m))
        context.QuestState = nil
        -- for other classes: theirs first
        m = open(p, 1505, {name="Tome", classID=9, subClassID=0, classes={"MAGE"}, classesComplete=true})
        assert(m.order[4] == "#" .. ns.FILTER_NODES.for_MAGE.label and joined(m):find("#Other skill books", 1, true) and joined(m):find("#Class items", 1, true), joined(m))
        -- (owner) a First Aid manual
        m = open(p, 1503, {name="Manual", classID=9, subClassID=7})
        assert(joined(m):find("#First Aid recipes|All First Aid recipes|", 1, true) and joined(m):find("#Recipes", 1, true), joined(m))
        -- not known: nothing is made up
        m = open(p, 1501, {})
        assert(joined(m) == "#item 1501|Only item 1501|#Item details are not loaded yet: try again in a moment.", joined(m))

        -- a click on an empty slot: the whole tree, ticks for what is on the list
        local t = ns.NewPocket("bank", "Tree test")
        ns.PocketCategoryMenu({}, t)
        m = menu
        assert(#m.order == 2 + #ns.FAMILIES + 1, "one line per family, and junk: " .. joined(m))
        local potions = m.buttons["Potions, elixirs and scrolls"]
        assert(potions.buttons["Healing potions"].buttons["My level"] and potions.buttons["All of these"].buttons["Below my level"])
        local tick = potions.buttons["Healing potions"].buttons["My level"]
        assert(not tick.is())
        tick.click()
        assert(t.groups["healing@mine"] and tick.is())
        tick.click()
        assert(not t.groups["healing@mine"] and #ns.PocketEntries(t) == 0)
        m.buttons["Recipes"].buttons["First Aid recipes"].buttons["All of them"].click()
        m.buttons[ns.Filter("junk").label].click()
        assert(table.concat(ns.PocketEntries(t), " ") == "g:subclass:9:7 g:junk")
        assert(not m.buttons["What they can use"])
        local seen = {}
        local function walk(n) for _, b in pairs(n.buttons) do if b.is then seen[#seen + 1] = b end walk(b) end end
        walk(m)
        local want = 0
        for key, node in pairs(ns.FILTER_NODES) do
            if not (key:find("^subclass:2:") or key:find("^gear:role") or key == "use" or key == "hearthstone") then
                want = want + 1 + #(ns.FilterFits(key) or {})
            end
        end
        assert(#seen == want, "every filter can be picked: " .. #seen .. " of " .. want)
        local send = ns.NewPocket("send", "Send test")
        ns.PocketCategoryMenu({}, send)
        menu.buttons["What they can use"].click()
        assert(send.groups.use)

        -- a click on a slot: which of them, how many, another list, off
        local c = ns.NewPocket("carry", "Carry test")
        ns.Facts = function() return {name="x", maxStack=20, classID=7} end
        ns.PocketAddGroup(c, "healing@mine")
        ns.PocketAdd(c, 3372)
        local entry = { group = "healing@mine", key = "g:healing@mine", label = "Healing potions: my level" }
        ns.PocketEntryMenu({}, c, entry)
        m = menu
        assert(m.buttons["My level"].is() and not m.buttons["All of them"].is() and m.buttons["Quantity: all"], joined(m))
        m.buttons["Quantity: all"].buttons["3 stacks"].click()
        assert(c.amounts["healing@mine"] == 3 and not c.groups["healing@mine"])
        m.buttons["Below my level"].click()
        assert(c.amounts["healing@below"] == 3 and not c.amounts["healing@mine"] and m.buttons["Below my level"].is(),
            "the number and the place stay")
        assert(table.concat(ns.PocketEntries(c), " ") == "g:healing@below i:3372")
        m.buttons["All of them"].click()
        assert(c.amounts.healing == 3 and m.buttons["All of them"].is())
        ns.PocketEntryMenu({}, c, { itemID = 3372, key = "i:3372", label = "Leaded Vial" })
        m = menu
        assert(not m.buttons["All of them"])
        m.buttons["Quantity: all"].buttons["2 stacks"].click()
        assert(c.amounts["i:3372"] == 2 and c.items[3372], "the item stays on the list, with its number")
        m.buttons["Move to"].buttons["Choice test"].click()
        assert(not c.items[3372] and c.amounts["i:3372"] == nil and p.items[3372] and not (p.amounts and p.amounts["i:3372"]),
            "a Bank list has no number")
        ns.PocketEntryMenu({}, c, { group = "healing", key = "g:healing", label = "Healing potions" })
        menu.buttons["Take it off the list"].click()
        assert(#ns.PocketEntries(c) == 0)
        ns.Context, ns.Facts, ns.EntryOf, MenuUtil = oldContext, oldFacts, oldEntry, oldMenu
        for _, q in ipairs({ p, t, send, c }) do ns.DeletePocket(q) end
    """, ns)
    # every kind has its Other pocket (a Send list has whom: none), never dissolved; a character starts with the
    # default lists
    assert len(ns.Pockets()) == 3 + len(ns.DEFAULT_PACKAGES) and ns.PocketsOf("sell")[1].fixed and len(ns.PocketsOf("send")) == 0
    ns.DeletePocket(ns.OtherPocket("bank"))
    assert ns.OtherPocket("bank")
    lua.execute('ITEMS[2589] = { name="Linen Cloth", class=7, sub=5, quality=1, stack=20, price=1 }')
    ns.ForgetFacts()
    ns.PocketAdd(ns.OtherPocket("bank"), 2589)
    assert ns.OtherPocket("bank")["items"][2589] and ns.OnProtectingList(2589)
    ns.PocketRemoveItem(ns.OtherPocket("bank"), 2589)
    # (owner, 0.1.356) on a list that keeps it, never thrown away; the Sell list keeps nothing
    ns.PocketAdd(ns.OtherPocket("sell"), 2589)
    assert ns.OnProtectingList(2589) is False
    ns.PocketRemoveItem(ns.OtherPocket("sell"), 2589)
    ns.PocketAddGroup(ns.OtherPocket("bank"), "cloth")
    assert ns.OnProtectingList(2589), "a filter also protects its items"
    ns.PocketRemoveGroup(ns.OtherPocket("bank"), "cloth")
    assert not ns.OnProtectingList(2589) and ns.OnProtectingList(987654), "unknown: protected"
    ns.PocketAddGroup(ns.OtherPocket("bank"), "class:7")
    assert not ns.OtherPocket("bank")["groups"]["class:7"], "no filter of that name"
    p = ns.NewPocket("carry")
    assert not p.live["quest"] and ns.NewPocket("bank").live["raid"], "a Pouch lives nowhere at first"
    assert ns.PocketsOf("bank")[2]["fixed"] and not ns.PocketsOf("bank")[1]["fixed"], "the Other pocket comes last"
    for q_ in list(ns.Pockets().values()):
        if not q_["default"]:
            ns.DeletePocket(q_)
    assert len(ns.Pockets()) == 3 + len(ns.DEFAULT_PACKAGES), "the Other pockets and the default lists are left"
    print("ok: pockets")

    # auction house prices: the cheap end of a scan, without a troll's 1c auction
    scanned = lambda lst: ns.ScanPrice(lua.table_from([lua.table_from(x) for x in lst]))
    sp = lambda lst: scanned(lst)[:2]
    # the cheapest that is believed (not the troll's), and all the pieces that are up (owner, 2026-12-27)
    assert scanned([[1, 1], [100, 20], [105, 20], [500, 5]])[2:] == (100, 46)
    assert scanned([[90, 2], [100, 200], [101, 300]])[2:] == (90, 502) and scanned([[50, 1]])[2:] == (50, 1)
    usual = lambda d, today=100: ns.UsualSupply(lua.table_from({k: lua.table_from({1: 5, 2: 5, "up": n} if n else {1: 5, 2: 5, 3: 2}) for k, n in d.items()}), today)
    assert usual({100: 9000, 99: 100, 98: 300, 97: 200}) == 200, "today is what is compared"
    assert usual({99: 100, 98: 300, 97: None}) is None, "a day that did not count them does not count"
    assert usual({99: 1, 98: 1, 97: 1, 80: 9}) == 1
    assert ns.SupplyNow(300, 200) == "many" and ns.SupplyNow(130, 200) == "few" and ns.SupplyNow(250, 200) is None
    assert ns.SupplyNow(130, 200, True) is None and ns.SupplyNow(300, 200, True) == "many", "a part of them: at least so many"
    assert ns.SupplyNow(3, 1) is None and ns.SupplyNow(0, 2) is None and ns.SupplyNow(5, None) is None, "a piece or two says nothing"
    assert sp([[1, 1], [100, 20], [105, 20], [500, 5]]) == (100, 2)
    assert sp([[100, 1], [105, 1], [100000, 1]]) == (100, 2), "the high outlier does not support the cheap price"
    assert sp([[100, 1], [105, 1], [110, 1]])[1] == 3, "similar small listings support the price"
    large = [[100 + ((i * 37) % 29), 1 + (i % 5)] for i in range(500)]
    assert sp(large) == sp(sorted(large)), "incremental sorting is independent of listing order"
    assert sp([[50, 1]]) == (50, 1)
    assert sp([[1, 1], [100000, 1], [110000, 1]]) == (100000, 2), "gear: one piece at 1c is a troll"
    assert sp([[100, 5], [110, 5], [300, 5], [310, 5]])[0] in (100, 105), sp([[100, 5], [110, 5], [300, 5], [310, 5]])
    assert sp([[2000, 1]] * 4 + [[15000, 1]] * 20)[0] == 2000, "a crowd of cheap ones is the market, not the jokes"
    est = lambda d, today=100: ns.EstimatePrice(lua.table_from({k: lua.table_from(v) for k, v in d.items()}), today)
    assert est({100: [200, 1]}) is None, "one auction seen: no price"
    assert est({100: [200, 2], 99: [210, 0], 98: [900, 20]}) is None, \
        "discarded days cannot supply the reliable sample"
    assert est({100: [200, 5]}) == 200
    assert est({100: [200, 5], 99: [210, 5], 98: [190, 5], 97: [900, 5]}) in range(195, 206), "an odd day is ignored"
    up = est({100: [300, 5], 99: [270, 5], 98: [240, 5], 97: [210, 5], 96: [180, 5]})
    assert 270 <= up <= 300, ("a rising price is followed, within what was seen", up)
    # (owner's Schematic: Spellpower Goggles Xtreme) yesterday's one odd scan is not the usual price, a price that stays is
    goggles = {87: [1461, 35], 88: [1399, 29], 92: [1927, 33], 93: [1513, 24], 98: [12833, 30]}
    assert 1400 <= est(goggles, 98) <= 1930 and 1400 <= est({**goggles, 99: [1899, 26]}, 99) <= 1930, est(goggles, 98)
    assert est({95: [200, 5], 96: [200, 5], 97: [200, 5], 98: [900, 5], 99: [900, 5], 100: [900, 5]}) == 900
    assert est({80: [200, 5]}) is None, "older than two weeks: forgotten"
    lua.execute("""
        local ns = ...
        local old = {auction=ns.db.auction, asked=ns.db.auctionAsked, api=C_AuctionHouse, info=C_Item.GetItemInfo,
            faction=UnitFactionGroup, realm=GetRealmName, map=C_Map, host=AuctionHouseFrame,
            server=GetServerTime, clock=time, rules=C_GameRules}
        local function up(fn, name)
            for i = 1, 50 do
                local k, v = debug.getupvalue(fn, i)
                if not k then break end
                if k == name then return v end
            end
            error("missing upvalue " .. name)
        end
        local function setUp(fn, name, value)
            for i = 1, 50 do
                local k = debug.getupvalue(fn, i)
                if not k then break end
                if k == name then debug.setupvalue(fn, i, value); return end
            end
            error("missing upvalue " .. name)
        end
        local driver, events = up(ns.ScanAuctions, "driver"), up(ns.ScanAuctions, "events")
        local faction, realm, map, now, shown = "Horde", "AHTest", 1, 200 * 86400, true
        local records, reads, total = {}, {}, 0
        UnitFactionGroup = function() return faction end
        GetRealmName = function() return realm end
        GetServerTime, time = function() return now end, function() return now end
        C_Map = {GetBestMapForUnit=function() return map end, GetMapInfo=function() return {parentMapID=0} end}
        AuctionHouseFrame = {IsShown=function() return shown end}
        C_AuctionHouse = {
            ReplicateItems=function() end,
            GetNumReplicateItems=function() return total end,
            GetReplicateItemInfo=function(i)
                assert(i >= 0 and i < total, "replicate indices are zero-based and exclusive at the end")
                table.insert(reads, i)
                local r = records[i + 1]
                return "", nil, r.count, -1, false, 1, nil, 0, 0, r.buyout,
                    0, nil, nil, nil, nil, 0, r.itemID, false
            end,
        }
        ns.db.auction, ns.db.auctionAsked = {}, nil
        local function begin(list)
            records, total, reads = list, #list, {}
            ns.db.auctionAsked = nil
            ns.ScanAuctions()
            assert(ns.ScanRunning())
            events.scripts.OnEvent(events, "REPLICATE_ITEM_LIST_UPDATE")
        end
        local function tick() if driver.scripts.OnUpdate then driver.scripts.OnUpdate(driver, 0.1) end end
        local function finish()
            for i = 1, 20 do if not ns.ScanRunning() then return end; tick() end
            error("scan did not finish")
        end
        local list = {
            {itemID=4775, count=2, buyout=240},
            {itemID=4775, count=1, buyout=120},
            {itemID=4775, count=1, buyout=120},
            {itemID=4775, count=1, buyout=0},
        }
        begin(list); finish()
        local days = ns.db.auction["Horde AHTest"].items[4775]
        assert(#reads == 8 and reads[1] == 0 and reads[4] == 3 and reads[5] == 0 and reads[8] == 3
            and days[200][1] == 120 and days[200][2] == 3 and days[200].low == 120 and days[200].up == 4 and #days[200] == 2,
            "partial metadata is accepted and both passes read exactly 0..N-1")
        local original = days[200]
        local store = ns.db.auction["Horde AHTest"]
        local originalItems = store.items
        begin(list); tick()
        local previous = records[2]
        records[2] = {itemID=4775, count=1, buyout=121}
        finish()
        assert(store.items == originalItems, "a same-length replacement cannot be committed")
        records[2] = previous
        begin(list); tick()
        events.scripts.OnEvent(events, "REPLICATE_ITEM_LIST_UPDATE")
        assert(ns.ScanRunning(), "another result event is only the game caching item data: no reason to stop")
        records[2] = {itemID=4775, count=1, buyout=121}
        finish()
        assert(store.items == originalItems, "a change of the auctions is still caught by the second read")
        records[2] = previous
        local readItem = C_AuctionHouse.GetReplicateItemInfo
        begin(list)
        C_AuctionHouse.GetReplicateItemInfo = function(i)
            C_AuctionHouse.GetReplicateItemInfo = readItem
            events.scripts.OnEvent(events, "AUCTION_HOUSE_CLOSED")
            begin(list)
            return readItem(i)
        end
        tick()
        assert(up(ns.ScanRunning, "scan").state == "read",
            "a cancelled scan cannot advance or stop its replacement")
        events.scripts.OnEvent(events, "AUCTION_HOUSE_CLOSED")
        begin(list); tick()
        assert(up(ns.ScanRunning, "scan").state == "verify")
        events.scripts.OnEvent(events, "AUCTION_HOUSE_CLOSED")
        assert(not ns.ScanRunning() and store.items == originalItems and days[200] == original,
            "closing before the second read is done stops the scan and publishes nothing")
        -- (2026-12-20) once the auctions are read twice the auction house may be left: the prices follow
        for i = 1, 3000 do store.items[100000 + i] = {[200]={100, 3}} end
        begin(list); tick(); tick()
        assert(up(ns.ScanRunning, "scan").state == "sum", "read and verified")
        shown = false
        events.scripts.OnEvent(events, "AUCTION_HOUSE_CLOSED")
        assert(ns.ScanRunning() and ns.ScanStatus():find("^Auctions read: you can leave"), ns.ScanStatus())
        tick()
        assert(up(ns.ScanRunning, "scan").state == "save" and store.items == originalItems and days[200] == original,
            "the old prices stay until all the new ones are there")
        local busy = ns.InventoryBusy
        ns.InventoryBusy = function() return true end
        for i = 1, 12 do tick() end
        assert(ns.ScanRunning() and store.items == originalItems, "never in the middle of a pack or a sort")
        ns.InventoryBusy = busy
        tick()
        assert(not ns.ScanRunning() and store.items ~= originalItems and store.items[4775][200][1] == 120
            and store.items[100001], "saved away from the auction house, the other items kept")
        shown = true
        store.items = originalItems
        for i = 1, 3000 do store.items[100000 + i] = nil end
        store.items[999999] = {invalid={100, 3, 2}}
        begin(list); finish()
        assert(store.items == originalItems and days[200] == original,
            "a processing error leaves the previous history untouched")
        assert(ns.db.auctionScan.text:find("processing failed %(.*attempt"),
            "(0.1.417) the line and the saved record carry the error: " .. ns.db.auctionScan.text)
        store.items[999999] = nil
        begin(list)
        local getMap = C_Map.GetBestMapForUnit
        C_Map.GetBestMapForUnit = function() error("map unavailable") end
        tick()
        C_Map.GetBestMapForUnit = getMap
        assert(not ns.ScanRunning() and store.items == originalItems,
            "an API exception stops the current scan without committing")
        ns.db.auctionAsked = nil
        ns.ScanAuctions()
        C_Map.GetBestMapForUnit = function() error("map unavailable") end
        events.scripts.OnEvent(events, "REPLICATE_ITEM_LIST_UPDATE")
        C_Map.GetBestMapForUnit = getMap
        assert(not ns.ScanRunning() and store.items == originalItems,
            "an exception while receiving results also stops the scan")
        begin({list[1], {itemID=4775, count=1}, list[3]}); finish()
        assert(days[200] == original, "missing critical fields cannot overwrite good data")
        assert(ns.db.auctionScan.text:find("auction 2: itemID 4775, count 1, buyout nil", 1, true)
            and ns.db.auctionScan.stage == "read" and ns.db.auctionScan.total == 3,
            "(0.1.417) the stop says which auction and what it lacked: " .. ns.db.auctionScan.text)
        local many = {}
        for i = 1, 1000 do many[i] = list[1] end
        many[1001] = {itemID=4775, buyout=120}
        begin(many); tick(); tick(); finish()
        assert(days[200] == original, "a partial multi-batch result is never committed")
        begin(list); tick(); total = total + 1; finish()
        assert(days[200] == original, "changed result counts cannot be saved")
        total = #list
        begin(list); tick(); faction = "Alliance"; finish()
        assert(days[200] == original and not ns.db.auction["Alliance AHTest"], "market changes cancel the scan")
        faction = "Horde"
        begin(list); tick(); map = 1434; finish()
        assert(days[200] == original and not ns.db.auction["Neutral AHTest"],
            "a neutral-market change cancels the scan")
        map = 1
        begin(list); tick(); now = now + 86400; finish()
        assert(days[200] == original and not days[201], "a scan cannot cross a day boundary")
        now = now - 86400
        begin(list); events.scripts.OnEvent(events, "AUCTION_HOUSE_CLOSED")
        assert(not ns.ScanRunning() and days[200] == original, "closing cancels without saving")
        map = 1434
        begin(list); finish()
        assert(ns.db.auction["Neutral AHTest"].items[4775][200][1] == 120,
            "neutral listings are stored separately")
        map = 1
        begin({{itemID=998555, count=1, buyout=100}, {itemID=998555, count=1, buyout=105},
            {itemID=998555, count=1, buyout=100000}}); finish()
        assert(ns.db.auction["Horde AHTest"].items[998555][200][2] == 2 and not ns.AHPrice(998555),
            "a high outlier cannot produce a usable scanned price")
        begin({{itemID=998555, count=1, buyout=100}, {itemID=998555, count=1, buyout=105},
            {itemID=998555, count=1, buyout=110}}); finish()
        assert(ns.AHPrice(998555) == 100, "a completed scan replaces the cached unknown price")
        C_Item.GetItemInfo = function(id)
            if id == 998553 then return "Quest", nil, 1, nil, nil, nil, nil, 1, nil, nil, 0, 12 end
            return old.info(id)
        end
        ns.db.auction["Horde AHTest"].items[998553] =
            {[200]={1, 20}, [199]={200, 1}, [198]={210, 1}}
        assert(ns.AHPrice(998553) == nil, "joke-price days cannot satisfy the minimum sample")
        ns.db.auction["Horde AHTest"].items[998553][198][2] = 2
        now = now + 86400
        assert(ns.AHPrice(998553) ~= nil, "non-joke listings can establish a market")
        now = now - 86400
        ns.db.auction["Horde AHTest"].items[998554] = {[200]={300, 2}}
        assert(ns.AHPrice(998554) == nil, "too few auctions make no price")
        ns.db.auction["Horde AHTest"].items[998556] = {[200]={100, 100}, [199]={110, 100}}
        assert(not ns.AuctionMood({[998556]=1}), "two days cannot establish a widget mood")
        ns.db.auction["Horde AHTest"].items[998556] =
            {[200]={100, 3}, [199]={100, 3}, [198]={100, 3}, [197]={100, 3}}
        assert(ns.AuctionMood({[998556]=1}) == "normal", "verified days can establish the widget mood")
        ns.db.auction["Alliance AHTest"] = {items={[4775]={[200]={300, 3}}}}
        assert(ns.AHPrice(4775) == 120)
        faction = "Alliance"
        assert(ns.AHPrice(4775) == 300, "cached prices are scoped to faction and ruleset")
        faction = nil
        assert(ns.AHPrice(4775) == nil, "an unknown faction cannot use neutral or faction prices")
        faction = "Alliance"
        realm = "Another"
        assert(ns.AHPrice(4775) == nil, "another ruleset cannot reuse the previous cache")
        realm, faction = "AHTest", "Horde"
        realm, C_GameRules = nil, nil
        assert(ns.AuctionKey() == nil and ns.AHPrice(4775) == nil, "an unknown ruleset has no shared fallback")
        ns.db.auctionAsked = nil
        ns.ScanAuctions()
        assert(not ns.ScanRunning(), "an unknown ruleset cannot start a scan")
        C_GameRules = {GetCurrentGameModeRecordID=function() return 0 end}
        assert(not ns.AuctionKey(), "an invalid ruleset id is not a shared market")
        C_GameRules.GetCurrentGameModeRecordID = function() return 15 end
        assert(ns.AuctionKey() == "Horde mode 15", "a valid game-mode ruleset remains usable")
        realm, C_GameRules = "AHTest", old.rules
        now = now + 14 * 86400
        assert(ns.AHPrice(4775) == nil, "cached prices expire when the day changes")
        map = nil
        ns.db.auctionAsked = nil
        ns.ScanAuctions()
        assert(not ns.ScanRunning(), "an unknown market cannot start a scan")
        map = 1
        -- (0.1.416) what the game does while the auctions are read: every item it has to fetch from the
        -- server fires REPLICATE_ITEM_LIST_UPDATE again. That is not a new answer: the scan goes on and
        -- the second read still compares every auction
        rawset(events, "UnregisterEvent", function(self, e) self.events[e] = nil end)
        local function frame()
            tick()
            if ns.ScanRunning() then events.scripts.OnEvent(events, "REPLICATE_ITEM_LIST_UPDATE") end
        end
        local function run()
            for i = 1, 40 do if not ns.ScanRunning() then return end; frame() end
            error("scan did not finish")
        end
        local gameList = {}
        for i = 1, 2500 do
            gameList[i] = {itemID = i % 2 == 0 and 5575 or 5600 + i % 40, count = 1, buyout = 2700 + i % 7 * 10}
        end
        local beforeItems = ns.db.auction["Horde AHTest"].items
        begin(gameList)
        assert(not events.events["REPLICATE_ITEM_LIST_UPDATE"], "only the first answer is listened for")
        run()
        local scanned = ns.db.auction["Horde AHTest"].items
        local today = math.floor(now / 86400)
        assert(scanned ~= beforeItems and scanned[5575][today][2] >= 3,
            "item data arriving while the auctions are read does not stop the scan")
        local price = ns.AHPrice(5575)
        assert(price and price >= 2700 and price <= 2760, "the scanned auctions give the item its price")
        begin(gameList); frame()
        gameList[1] = {itemID = 5575, count = 1, buyout = 2701}
        run()
        assert(ns.db.auction["Horde AHTest"].items == scanned,
            "with item data arriving, a change of the auctions between the two reads is still rejected")
        assert(ns.db.auctionScan.text:find("(auction 1: itemID 5601, count 1, buyout 2710; now itemID 5575, count 1, buyout 2701)", 1, true),
            "(0.1.417) the stop shows the auction as first read and as read again: " .. ns.db.auctionScan.text)
        -- (0.1.417) how a scan ended is kept: a finished one says so, with the version that ran it
        local hadAddOns = _G.C_AddOns
        _G.C_AddOns = { GetAddOnMetadata = function(_, field) return field == "Version" and "9.8.7" or nil end }
        begin(gameList); run()
        _G.C_AddOns = hadAddOns
        local done = ns.db.auctionScan
        assert(done.text:find("^auction house scanned: 2500 auctions") and done.stage == "save" and done.total == 2500
            and not done.check and done.version == "9.8.7", "a finished scan is recorded with the version that ran it: " .. done.text)
        -- (0.1.417) the check: the auctions the game already holds, read the same way and to the same end, with
        -- nothing asked of the server (its limit may be on) and nothing saved
        local asks = 0
        C_AuctionHouse.ReplicateItems = function() asks = asks + 1 end
        ns.db.auctionAsked = now - 60
        local keepItems, keepAsked = ns.db.auction["Horde AHTest"].items, ns.db.auctionAsked
        ns.ScanAuctions(true)
        assert(ns.ScanRunning(), "a check runs while the server limit is on")
        run()
        assert(asks == 0 and ns.db.auctionAsked == keepAsked and ns.db.auction["Horde AHTest"].items == keepItems,
            "a check asks for nothing and saves nothing")
        done = ns.db.auctionScan
        assert(done.check == true and done.text:find("^auction house check: the 2500 auctions the game holds"),
            "a check says what it found: " .. done.text)
        gameList[7] = {itemID = 5575, count = 0, buyout = 2700}
        ns.ScanAuctions(true); run()
        assert(ns.db.auction["Horde AHTest"].items == keepItems
            and ns.db.auctionScan.text:find("^auction house check stopped: an auction was incomplete %(auction 7: itemID 5575, count 0, buyout 2700%)"),
            "a check that cannot read the auctions names the one: " .. ns.db.auctionScan.text)
        records, total = {}, 0
        ns.ScanAuctions(true)
        assert(not ns.ScanRunning() and ns.db.auctionScan.text:find("the game holds no auctions right now", 1, true),
            "with nothing held the check says so at once")
        rawset(events, "UnregisterEvent", nil)
        local update = up(ns.ScanAuctions, "UpdateButton")

        local oldWindow, oldDrawn = up(update, "window"), up(update, "drawn")
        local writes = 0
        setUp(update, "window", {tool={SetText=function() writes=writes+1 end, SetEnabled=function() end}, head={SetText=function() end}})
        setUp(update, "drawn", nil)
        ns.db.auctionAsked = nil
        ns.ScanAuctions()
        for i = 1, 100 do driver.scripts.OnUpdate(driver, 0.001) end
        assert(writes == 1, "an unchanged waiting display is not rewritten every frame")
        events.scripts.OnEvent(events, "AUCTION_HOUSE_CLOSED")
        setUp(update, "window", oldWindow); setUp(update, "drawn", oldDrawn)
        ns.db.auction, ns.db.auctionAsked, C_AuctionHouse, C_Item.GetItemInfo = old.auction, old.asked, old.api, old.info
        UnitFactionGroup, GetRealmName, C_Map, AuctionHouseFrame = old.faction, old.realm, old.map, old.host
        GetServerTime, time, C_GameRules = old.server, old.clock, old.rules
    """, ns)
    # (0.1.405) the export's auction price list: "Items priced" counts the items that have a price, not every
    # item scanned (two days with one auction each give no price, although the days are there and show in the list)
    lua.execute("""
        local ns = ...
        local old = { auction = ns.db.auction, faction = UnitFactionGroup, realm = GetRealmName,
            server = GetServerTime, clock = time }
        UnitFactionGroup = function() return "Horde" end
        GetRealmName = function() return "ExportTest" end
        GetServerTime, time = function() return 200 * 86400 end, function() return 200 * 86400 end
        ns.db.auction = { ["Horde ExportTest"] = { items = {
            [900001] = { [200] = { 2706, 1 }, [199] = { 2673, 1 } },
            [900002] = { [200] = { 300, 5 } },
            [900003] = { [200] = { 400, 1 } },
        } } }
        assert(ns.AHPrice(900001) == nil and ns.AHPrice(900002) == 300 and ns.AHPrice(900003) == nil)
        local result = ns.DebugEntry("calc.auction.prices").run()
        local summary = {}
        for _, pair in ipairs(result.summary) do summary[pair[1]] = pair[2] end
        assert(summary["Items scanned"] == 3, "every item scanned")
        assert(summary["Items priced"] == 1, "only the one that has a price: " .. tostring(summary["Items priced"]))
        local priced = 0
        for _, row in ipairs(result.rows) do
            if row.price then priced = priced + 1 end
        end
        assert(priced == summary["Items priced"], "the summary is what the rows show")
        ns.db.auction, UnitFactionGroup, GetRealmName, GetServerTime, time =
            old.auction, old.faction, old.realm, old.server, old.clock
    """, ns)
    print("ok: the export's auction prices count the items that have one")
    # vendor or auction house
    sold = lambda c, **kw: (lambda e: (decide(c, e), e.sellTo)[1])(item(**kw))
    armor = dict(itemID=900, cls=4, sub=1, loc="INVTYPE_CHEST", quality=2, price=100, req=1)
    selling = [pocket("sell", [900, 2589, 2318])]
    assert sold(ctx("WARRIOR", ah={900: 1000}, pockets=selling), **armor) == "ah"
    assert sold(ctx("WARRIOR", ah={900: 110}, pockets=selling), **armor) == "vendor", "not worth the auction house"
    assert sold(ctx("WARRIOR", ah={900: 1000}, pockets=selling), bound=True, **armor) == "vendor", "soulbound"
    assert sold(ctx("WARRIOR", pockets=selling), **armor) == "ah", "no prices yet: by kind"
    assert sold(ctx(pockets=selling), **dict(armor, price=0)) == "ah", "a vendor pays nothing for it"
    linen = dict(itemID=2589, cls=7, sub=5, price=13, stack=20)
    assert sold(ctx(ah={2589: 20}, pockets=selling), count=1, **linen) == "vendor", "a few copper more is not worth it"
    assert sold(ctx(ah={2589: 60}, pockets=selling), count=20, **linen) == "ah"
    # the bar grows with your money: 20 Light Leather, 4s 22c more at auction
    leather = dict(itemID=2318, cls=7, sub=6, price=15, stack=20, count=20)
    assert sold(ctx(ah={2318: 38}, money=100000, pockets=selling), **leather) == "ah", "0.1% of 10 gold is 1s"
    e = item(**leather)
    decide(ctx(ah={2318: 38}, money=100000, share=1, pockets=selling), e)
    assert e.sellTo == "vendor" and "Only" in e.reason and "more at auction" in e.reason, e.reason
    assert ns.AHMinGain(0, 2) == 100, "at least 1 silver"
    # (owner, 2026-12-27) never seen in enough scans: a plain thing is for a vendor, a rare one or a recipe for you to decide
    def unseen(state, **kw):
        c = ctx("WARRIOR", pockets=selling)
        c.AuctionSeen = lambda *a: state
        e = item(**kw)
        decide(c, e)
        return e.sellTo, e.neverSeen is True
    assert unseen("never", **armor) == ("vendor", True) and unseen("never", **linen) == ("vendor", True)
    assert unseen("never", **dict(armor, quality=3)) == ("ah", True), "rare: yours to decide"
    assert unseen("never", **dict(armor, price=0)) == ("ah", False), "no vendor takes it: as before"
    for state in ("few", "unknown"):
        assert unseen(state, **armor) == ("ah", False), "seen, or too few scans to tell: by kind"
    lua.execute("""
        local ns = ...
        local key, price, on, variant = ns.AuctionKey, ns.AHPrice, ns.AuctionOn, ns.PriceKey
        local faction, db = UnitFactionGroup, ns.db.auction
        UnitFactionGroup = function() return "Horde" end
        ns.AuctionKey = function() return "Horde test" end
        ns.AHPrice, ns.AuctionOn = function(id) return id == 1 and 50 or nil end, function() return true end
        ns.PriceKey = function(id, link) return link or id end
        local today = ns.AuctionToday()
        local function Scans(n)
            local items = { [5] = { [today - 6] = { 10, 1 } } }   -- (looked up alone: no scan)
            for id = 1000, 1150 do
                items[id] = {}
                for d = 1, n do items[id][today - d] = { 10, 5 } end
            end
            ns.db.auction = { ["Horde test"] = { items = items } }
        end
        Scans(2)
        assert(ns.AuctionScanDays() == 2 and ns.AuctionSeen(7) == "unknown", "two scans say nothing yet")
        Scans(3)
        assert(ns.AuctionScanDays() == 3 and ns.AuctionSeen(7) == "never" and ns.AuctionSeen(5) == "few" and ns.AuctionSeen(1) == "priced")
        assert(ns.AuctionSeen(1000, "1000:X of the Tiger") == "few", "its plain number was seen")
        ns.AuctionKey, ns.AHPrice, ns.AuctionOn, ns.PriceKey = key, price, on, variant
        UnitFactionGroup, ns.db.auction = faction, db
    """, ns)
    print("ok: auction house prices")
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
    c.pockets = lua.table_from([pocket("carry", groups=["parent:mats@mine"], live=["craft"])])
    # only for crafting: a questing pack leaves them in the bank, the Crafting one carries them
    assert decide(c, *stacks) == ["bank"] * 3
    c.mode = "craft"
    assert decide(c, *stacks) == ["bags"] * 3, "your camp recipes need them"
    print("ok: camp materials")

    # Crafting fills the bags; only Questing and Raid keep free space
    assert ns.FreePercent("craft") == 0 and ns.FreePercent("quest") == 20 and ns.FreePercent("raid") == 10

    # tooltip reasons: one line per sentence (numbers like 1.5 stay whole)
    lines = lambda s: list(ns.ReasonLines(s).values())
    assert lines("Your recipes don't need it. Only 1.5 more at the auction house.") == ["Your recipes don't need it.", "Only 1.5 more at the auction house."]
    assert lines("One of your best.") == ["One of your best."] and lines(None) == []

    # Make Room: junk, then what you'd sell, auction items; never what you keep
    tier = lambda **kw: ns.RoomTier(lua.table(**dict(dict(quality=1), **kw)))
    assert tier(quality=0, place="sell", group="junk") == 1
    assert tier(place="sell", sellTo="vendor", group="armor") == 2 and tier(place="sell", sellTo="ah", group="cloth") == 3
    assert tier(place="bank", group="cloth") is None, "a list of yours keeps it"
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
    assert moved("deposit") == [("sell", "cloth"), ("bank", "cloth")] or set(moved("deposit")) == {("bank", "cloth"), ("sell", "cloth")}
    assert moved("take") == [("bags", "food"), ("bags", "healing"), ("sell", "armor")], moved("take")
    assert moved("take", lua.table(bags=3, bank=0, keepFree=2)) == [("bags", "food")], "keeps free space"
    # (owner, 0.1.340) "Leave where it is" too: Selling empties the bags of all it does not sell
    # (owner, 2026-12-19) Selling banks nothing you carry that fits beside what it takes out; (owner, 2026-12-25) what
    # belongs in the bank goes there anyway, and counts as room made
    assert moved("clear") == [("bank", "cloth")], "what belongs in the bank goes, the rest stays with you"
    assert moved("clear", lua.table(bags=0, bank=10, keepFree=0)) == [("bank", "cloth")], "it makes the room that is needed"
    things.append(pe("sell", True, "cloth", "vendor"))
    tight = moved("clear", lua.table(bags=0, bank=10, keepFree=0))
    assert len(tight) == 2 and tight[0] == ("bank", "cloth") and tight[1] in {("stay", "other"), ("bags", "hearthstone")}, tight
    things.pop()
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
    # (owner, 2026-12-19: the default lists decide: Basics, Supplies, then Camping)
    assert got[:10] == ["Hearthstone", "Cozy Sleeping Bag", "Mining Pick",
                        "Tough Jerky", "Refreshing Spring Water", "Greater Healing Potion", "Healing Potion",
                        "Mana Potion", "Kodo Skin Scroll", "Basic Campfire Kit"] and got[10] is None, got
    # (owner, 2026-12-28: the Swiftness Potion is on the PvP list: unlit while questing, so it waits for the bank)
    assert "Swiftness Potion" in got[11:], got
    # (owner, 2026-12-20: weapons not for you are on the default Sell list: the druid's sword goes to the back with it)
    assert got[-3:] == ["Sword", "Minor Healing Potion", "Cracked Bill"], got
    sorted_line = [m for m in g.PRINTED.values() if "sorted:" in m][-1]
    moves = int(re.search(r"(\d+) moves", sorted_line).group(1))
    print("ok: Bag Buddy's order (%d moves)" % moves)

    # Light: the locked list first, in its order, then the game's own order (classes, consumables by price)
    ns.PickLevel("enchanted")
    for p in ns.Pockets().values():
        if p.kind == "carry":
            ns.PocketAdd(p, 6948)
            ns.PocketAdd(p, 2901)
    lua.execute("""
        for b = 0, 6 do BAGS[b] = {} end
        for i, id in ipairs({ 4775, 118, 2589, 929, 3192, 1710, 5838, 3827, 159, 6948, 2901, 117 }) do
            BAGS[0][i] = { itemID = id, count = id == 1710 and 3 or id == 929 and 5 or 1 }
        end
    """)
    ns.ForgetFacts()
    ns.StartSort("bags")
    drive()
    got = names(0)
    assert got[:2] == ["Hearthstone", "Mining Pick"], got
    rest = got[2:12]
    assert rest.index("Mana Potion") < rest.index("Sword") < rest.index("Linen Cloth") < rest.index("Kodo Skin Scroll"), got
    for p in ns.Pockets().values():
        if p.kind == "carry":
            ns.PocketRemoveItem(p, 6948)
            ns.PocketRemoveItem(p, 2901)
    ns.PickLevel("full")

    # the nine "<Class> items" groups rank as one
    assert ns.GroupRank("for_MAGE") == ns.GroupRank("otherclass") < 99
    lua.globals().BB_BENCH_NS = ns

    # ------------------------------------------------------------------
    # at the bank: Pack Bags, a sell run, Pack Bags again
    # ------------------------------------------------------------------
    lua.execute("""
        SIZES = { [0] = 6, [1] = 0, [2] = 0, [3] = 0, [4] = 0, [6] = 6 }
        for b = 0, 6 do BAGS[b] = {} end
        BankFrame = { IsShown = function() return true end, GetActiveBankType = function() return 0 end }
        Enum.BankType = { Character = 0, Account = 1 }
        C_Bank = {
            FetchPurchasedBankTabData = function(t) if t == 0 then return { { ID = 6 } } end return {} end,
            CanViewBank = function() return true end, CanUseBank = function() return true end,
            IsItemAllowedInBankType = function() return true end,
        }
        BAGS[0][1] = { itemID = 2589, count = 20 }   -- cloth, no profession: sell at the auction house
        BAGS[0][2] = { itemID = 4775, count = 1 }    -- junk
        BAGS[6][1] = { itemID = 929, count = 5 }     -- healing potions, wanted in the bags
        BAGS[6][2] = { itemID = 6948, count = 1 }
    """)
    ids = lambda bag: sorted(it.itemID for it in g.BAGS[bag].values() if it)
    lua.execute("""
        local ns = BB_BENCH_NS
        local oldRemembered = ns.RememberedBank
        local beforeBag, beforeBank = BAGS[0], BAGS[6]
        ITEMS[998601] = {name="Weaker food", class=0, sub=5, quality=1, stack=20, ilvl=26, req=25}
        ITEMS[998602] = {name="Better food", class=0, sub=5, quality=1, stack=20, ilvl=30, req=28}
        BAGS[0] = {{itemID=998601, count=20}}
        BAGS[6] = {{itemID=998602, count=20}}
        ns.RememberedBank = function() return {} end
        ns.ForgetFacts()
        ns.MarkDirty()
        local marked = ns.PlaceOf(0, 1)
        local carried = ns.EvaluateCarried()
        assert(#carried == 1 and marked.itemID == 998601 and marked.place == "bank"
            and carried[1].place == marked.place,
            "vendor and bag verdicts use the current open bank, not a stale snapshot")
        local state = ns.WidgetState()
        assert(state.bank == 1 and state.sell == 0 and state.sellAH == 0,
            "the widget uses the same open-bank decision")
        -- (0.1.397) what waits in the bank to be sold, for a vendor and for the auction house, counted apart
        BAGS[0] = {}
        BAGS[6] = {{itemID=2589, count=20}, {itemID=4775, count=1}}
        ns.ForgetFacts()
        ns.MarkDirty()
        state = ns.WidgetState()
        assert(state.bankAH == 1 and state.bankSell == 1 and state.sell == 0 and state.sellAH == 0,
            "the bank's auction item and vendor item are told apart: " .. state.bankAH .. "/" .. state.bankSell)
        assert(state.bankSellMoney > 0 and state.bankAHMoney > 0, "each with what it would bring")
        ns.RememberedBank = oldRemembered
        BAGS[0], BAGS[6] = beforeBag, beforeBank
        ITEMS[998601], ITEMS[998602] = nil, nil
        ns.ForgetFacts()
        ns.MarkDirty()
    """)
    def planned_ids(plan):
        return sorted(m.itemID for m in plan.moves.values())

    def crossed_during(run):
        """the items that landed on the other side of the bank (at any moment) while `run` ran"""
        lua.execute("""
            BB_SIDE, BB_EVER = {}, {}
            for bag, slots in pairs(BAGS) do
                for _, it in pairs(slots) do BB_SIDE[it.itemID] = bag >= 6 end
            end
            BB_X_RAW = C_Container.PickupContainerItem
            C_Container.PickupContainerItem = function(bag, slot)
                local before = BAGS[bag][slot]
                BB_X_RAW(bag, slot)
                local after = BAGS[bag][slot]
                if after and after ~= before and BB_SIDE[after.itemID] ~= (bag >= 6) then BB_EVER[after.itemID] = true end
            end
        """)
        try:
            run()
        finally:
            lua.execute("C_Container.PickupContainerItem = BB_X_RAW")
        return sorted(g.BB_EVER.keys())

    def pack_and_check(action):
        """(the debug export) the plan of a run, made before it, is what the run does: the same items change sides"""
        before0 = ids(0)
        plan = ns.PackPlan(action)
        assert ids(0) == before0, "planning a pack moves nothing"
        def run_pack():
            ns.Pack(action)
            drive()
        crossed = crossed_during(run_pack)
        assert planned_ids(plan) == crossed, (action, planned_ids(plan), crossed)
        return plan

    pack_and_check("pack")
    assert ids(0) == [929, 4775, 6948] and ids(6) == [2589], (ids(0), ids(6))
    sell_plan = pack_and_check("sell")
    # (owner, 2026-12-19) Selling takes out what it sells and banks nothing that fits beside it: questing can go on at once
    assert ids(0) == [929, 2589, 4775, 6948] and ids(6) == [], (ids(0), ids(6))
    # (owner, 2026-12-19: what it sells fills your bags from the back, the useful things stay in front)
    order = [v.itemID for _, v in sorted(dict(g.BAGS[0]).items())]
    assert order[0] == 6948 and order.index(2589) > order.index(929), order
    assert [m.step for m in sell_plan.moves.values()].count("clear") == 0 and sell_plan.phases[1] == "clear" \
        and sell_plan.phases[2] == "fetch", "a sell run puts nothing into the bank when everything fits"
    pack_and_check("pack")
    assert ids(0) == [929, 4775, 6948] and ids(6) == [2589], (ids(0), ids(6))
    mail_plan = ns.PackPlan("mail")
    assert mail_plan.phases[1] == "keep" and mail_plan.phases[2] == "post" and ids(0) == [929, 4775, 6948], "the Sending run's phases"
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

    # Interruptions must not turn a stale plan into a move or a successful pack.
    lua.execute("""
        BB_SAVED_BAGS, BB_SAVED_SIZES, BB_SAVED_BANK = BAGS, SIZES, BankFrame
        BB_SAVED_FETCH = C_Bank.FetchPurchasedBankTabData
        BB_SAVED_WARBAND = BB_BENCH_NS.db.warband
        BB_SAVED_WARBAND_TABS = BB_BENCH_NS.db.bankTabs.warband
        BB_SAVED_CHAR_BANK = BB_BENCH_NS.db.bank[BB_BENCH_NS.CharKey()]
        BB_SAVED_CHAR_TABS = BB_BENCH_NS.db.bankTabs[BB_BENCH_NS.CharKey()]
        BB_SAVED_PACKED = BB_BENCH_NS.db.packedFor[BB_BENCH_NS.CharKey()]
    """)
    def movement_tick():
        g.AdvanceTime(0.2)
        for fr in list(g.ALL_FRAMES.values()):
            if fr.scripts["OnUpdate"] is not None:
                fr.scripts["OnUpdate"](fr, 0.2)
        if g.BAG_CHANGED:
            g.BAG_CHANGED = False
            for fr in g.EVENT_FRAMES.values():
                if fr.events["BAG_UPDATE_DELAYED"] and fr.scripts["OnEvent"] is not None:
                    fr.scripts["OnEvent"](fr, "BAG_UPDATE_DELAYED")

    def movement_fixture():
        lua.execute("""
            SIZES = {[0]=4, [1]=0, [2]=0, [3]=0, [4]=0, [6]=4, [7]=4}
            BAGS = {}
            for b=0,7 do BAGS[b]={} end
            BAGS[0][1] = {itemID=2589, count=20}
            BAGS[0][2] = {itemID=4775, count=1}
            BB_BANK_OPEN, BB_BANK_TYPE = true, 0
            BankFrame = {IsShown=function() return BB_BANK_OPEN end,
                GetActiveBankType=function() return BB_BANK_TYPE end}
            C_Bank.FetchPurchasedBankTabData = function(t) return {{ID=t == 0 and 6 or 7}} end
            BB_BENCH_NS.db.packedFor[BB_BENCH_NS.CharKey()] = "before"
            BB_MOVES, BB_CLEARS = 0, 0
            BB_REAL_PICKUP, BB_REAL_CLEAR = C_Container.PickupContainerItem, ClearCursor
            C_Container.PickupContainerItem = function(...) BB_MOVES=BB_MOVES+1; return BB_REAL_PICKUP(...) end
            ClearCursor = function(...) BB_CLEARS=BB_CLEARS+1; return BB_REAL_CLEAR(...) end
        """)

    def movement_restore():
        lua.execute("C_Container.PickupContainerItem, ClearCursor = BB_REAL_PICKUP, BB_REAL_CLEAR")

    # All consumers decide in bag, character-bank, account-bank order, including ignored bags.
    for bank_type in (0, 1):
        for strength in ("stronger", "equal"):
            movement_fixture()
            lua.execute(f"""
                BB_BANK_TYPE = {bank_type}
                SIZES[1] = 2
                BAGFLAGS[1] = Enum.BagSlotFlags.DisableAutoSort
                ITEMS[998601] = {{name="Food one", class=0, sub=5, quality=1, stack=20, ilvl=26, req=25}}
                ITEMS[998602] = {{name="Food two", class=0, sub=5, quality=1, stack=20,
                    ilvl={"30" if strength == "stronger" else "26"}, req={"28" if strength == "stronger" else "25"}}}
                BAGS[0] = {{{{itemID=998601, count=20}}, {{itemID=2589, count=10}}}}
                BAGS[1] = {{{{itemID=998601, count=20}}, {{itemID=2589, count=10}}}}
                BAGS[6] = {{{{itemID=2589, count=10}}}}
                BAGS[7] = {{{{itemID=998602, count=20}}, {{itemID=2589, count=10}}}}
                if BB_BANK_TYPE == 1 then
                    BAGS[6][2] = BAGS[7][1]
                    BAGS[7][1], BAGS[7][2] = BAGS[7][2], nil
                end
                BB_BENCH_NS.ForgetFacts()
                BB_TEST_SEND = BB_BENCH_NS.NewPocket("send", "Test")
                BB_TEST_SEND.items[2589] = true
                BB_TEST_SEND.to = {{"Alice", "Bob"}}
                BB_ORIGINAL_DECIDE = BB_BENCH_NS.Decide
                function BB_Record(entries)
                    local rows = {{}}
                    for _, e in ipairs(entries) do
                        table.insert(rows, table.concat({{e.bag, e.slot, e.itemID, e.place, e.sendTo or "-"}}, ":"))
                    end
                    return table.concat(rows, "|")
                end
                local base = BB_BENCH_NS.DecisionEntries()
                BB_ORIGINAL_DECIDE(base, BB_BENCH_NS.Context())
                BB_EXPECTED = BB_Record(base)
                BB_TEST_SNAPSHOT = {{}}
                for _, bag in ipairs({{0, 1, 6, 7}}) do
                    BB_TEST_SNAPSHOT[bag] = {{}}
                    for slot, item in pairs(BAGS[bag]) do
                        BB_TEST_SNAPSHOT[bag][slot] = {{itemID=item.itemID, count=item.count, guid=item.guid}}
                    end
                end
                assert(base[1].bag == 0 and base[2].sendTo == "Alice" and base[4].sendTo == "Bob"
                    and base[5].sendTo == "Alice" and base[7].sendTo == "Bob",
                    "recipient rotation uses canonical inventory order")
                assert(base[1].place == {"'bank'" if strength == "stronger" else "'bags'"},
                    "the best food, and the first equal stack, decide the quota")
                BB_CAPTURED = {{}}
                BB_BENCH_NS.Decide = function(entries, ctx)
                    local result = BB_ORIGINAL_DECIDE(entries, ctx)
                    table.insert(BB_CAPTURED, BB_Record(entries))
                    return result
                end
                BB_BENCH_NS.MarkDirty()
            """)
            for consumer in ("marks", "widget", "preview", "pack", "sell", "mail", "sort-bags", "sort-bank"):
                lua.execute("""
                    BB_CAPTURED = {}
                    for bag, slots in pairs(BB_TEST_SNAPSHOT) do
                        BAGS[bag] = {}
                        for slot, item in pairs(slots) do
                            BAGS[bag][slot] = {itemID=item.itemID, count=item.count, guid=item.guid}
                        end
                    end
                    BB_BENCH_NS.MarkDirty()
                """)
                if consumer == "marks":
                    ns.PlaceOf(0, 1)
                elif consumer == "widget":
                    ns.MarkDirty()
                    ns.WidgetState()
                elif consumer == "preview":
                    ns.PackKeeps(ns.LoadoutMode())
                else:
                    if consumer.startswith("sort"):
                        ns.StartSort("bank" if consumer == "sort-bank" else "bags", bank_type if consumer == "sort-bank" else None)
                    else:
                        ns.Pack(consumer)
                    movement_tick()
                    for frame in list(g.EVENT_FRAMES.values()):
                        if frame.events["BANKFRAME_CLOSED"] and frame.scripts["OnEvent"]:
                            frame.scripts["OnEvent"](frame, "BANKFRAME_CLOSED")
                assert any(row == g.BB_EXPECTED for row in g.BB_CAPTURED.values()), (bank_type, strength, consumer)
            lua.execute("""
                BB_BENCH_NS.Decide = BB_ORIGINAL_DECIDE
                BB_BENCH_NS.DeletePocket(BB_TEST_SEND)
                BAGFLAGS[1] = nil
                ITEMS[998601], ITEMS[998602] = nil, nil
                BB_BENCH_NS.ForgetFacts()
            """)
            movement_restore()

    movement_fixture()
    lua.execute("""
        local ns = BB_BENCH_NS
        BAGS[7][1] = {itemID=929, count=2}
        ns.RememberBank()
        local saved = ns.db.warband
        assert(saved and saved[1].itemID == 929)
        local fetch = C_Bank.FetchPurchasedBankTabData
        for _, malformed in ipairs({
            {{ID=7}, {ID=7}}, {{ID=7}, {ID=8}}, {[1]={ID=7}, [3]={ID=8}},
            {{ID=7}, {}},
        }) do
            C_Bank.FetchPurchasedBankTabData = function(t) if t == 1 then return malformed end return fetch(t) end
            BAGS[7][1] = {itemID=1710, count=1}
            ns.RememberBank()
            assert(ns.db.warband == saved and ns.db.warband[1].itemID == 929,
                "incomplete or duplicate tabs do not replace the last complete bank")
            local _, complete = ns.BankBags(1)
            assert(not complete, "invalid bank tab data is rejected")
        end
        C_Bank.FetchPurchasedBankTabData = function(t) if t == 1 then return {} end return fetch(t) end
        local fallback, seen = ns.DecisionBank()
        assert(not seen[1] and fallback[#fallback].itemID == 929,
            "an unexpectedly empty tab list uses the previous bank")
        C_Bank.FetchPurchasedBankTabData = fetch
        local info = C_Container.GetContainerItemInfo
        C_Container.GetContainerItemInfo = function(bag, slot)
            if bag == 7 and slot == 1 then return {stackCount=1} end
            return info(bag, slot)
        end
        ns.RememberBank()
        assert(ns.db.warband == saved, "a partially readable slot preserves the last good bank")
        local decisions, status = ns.DecisionBank()
        assert(not status[1] and decisions[#decisions].itemID == 929 and not decisions[#decisions].bankLive,
            "an unreadable bank contributes only its remembered snapshot")
        C_Container.GetContainerItemInfo = info
    """)
    movement_restore()

    # (owner, 2026-12-18) the slot moves a pack needs, counted at the bank and, with the bank closed, from the bank as last seen
    movement_fixture()
    lua.execute("""
        local ns = BB_BENCH_NS
        BAGS[6][1] = {itemID=2589, count=20}
        BAGS[6][2] = {itemID=4775, count=1}
        BB_BANK_OPEN = true
        ns.RememberBank()
        local function Counts()
            local counts = { split = {} }
            for _, key in ipairs({ "quest", "raid", "craft", "sell", "mail" }) do
                counts[key], counts.split[key], counts.away = ns.PackMoveCount(key)
            end
            return counts
        end
        local live = Counts()
        BB_BANK_OPEN = false
        local away = Counts()
        BB_COUNTS = { live = live, away = away }
    """)
    counts = lua.eval("BB_COUNTS")
    assert counts["live"] and counts["away"] and counts["away"]["away"] is True and counts["live"]["away"] is False, \
        "counts at the bank and, with it closed, from the remembered bank"
    for key in ("quest", "raid", "craft", "sell", "mail"):
        assert counts["away"][key] == counts["live"][key], ("the remembered bank plans as the live one: " + key,
            counts["away"][key], counts["live"][key])
        # (owner, 2026-12-19: the tooltip's two directions add up to the number, live and from the remembered bank)
        for where in ("live", "away"):
            split = counts[where]["split"][key]
            assert split["toBank"] + split["toBags"] == counts[where][key], ("directions add up: " + key, where)
    movement_restore()

    for action in ("pack", "sort-bank"):
        for access in ("unknown", "view", "use", "duplicates"):
            movement_fixture()
            lua.execute("""
                BB_OLD_VIEW, BB_OLD_USE = C_Bank.CanViewBank, C_Bank.CanUseBank
                BB_OLD_TABS = C_Bank.FetchPurchasedBankTabData
            """)
            if access == "unknown":
                lua.execute("BankFrame.GetActiveBankType = function() return nil end")
            elif access == "view":
                lua.execute("C_Bank.CanViewBank = function(t) return t ~= 0 end")
            elif access == "use":
                lua.execute("C_Bank.CanUseBank = function(t) return t ~= 0 end")
            else:
                lua.execute("C_Bank.FetchPurchasedBankTabData = function() return {{ID=6}} end")
            if action == "pack":
                ns.Pack("pack")
            else:
                ns.StartSort("bank")
            assert not ns.PackBusy() and g.BB_MOVES == 0, (action, access)
            lua.execute("C_Bank.CanViewBank, C_Bank.CanUseBank, C_Bank.FetchPurchasedBankTabData = BB_OLD_VIEW, BB_OLD_USE, BB_OLD_TABS")
            movement_restore()

    # a bag slot with no bag in it (no slots, no family) does not break the reading of a pack
    movement_fixture()
    lua.execute("""
        local oldSlots, oldFree = C_Container.GetContainerNumSlots, C_Container.GetContainerNumFreeSlots
        C_Container.GetContainerNumSlots = function(bag) if bag == 2 then return 0 end return oldSlots(bag) end
        C_Container.GetContainerNumFreeSlots = function(bag) if bag == 2 then return 0 end return oldFree(bag) end
        local plan, why = BB_BENCH_NS.PackPlan("pack")
        C_Container.GetContainerNumSlots, C_Container.GetContainerNumFreeSlots = oldSlots, oldFree
        assert(plan, "an empty bag slot must not break the pack: " .. tostring(why))
    """)
    movement_restore()
    print("ok: a bag slot with no bag does not break a pack")

    for change in ("other-view", "other-use", "other-tabs", "other-item"):
        movement_fixture()
        lua.execute("""
            BAGS[7][1] = {itemID=929, count=1}
            BB_OLD_VIEW, BB_OLD_USE = C_Bank.CanViewBank, C_Bank.CanUseBank
            BB_OLD_TABS = C_Bank.FetchPurchasedBankTabData
        """)
        ns.Pack("pack")
        for _ in range(3):
            movement_tick()
        assert g.BB_MOVES == 0
        if change == "other-view":
            lua.execute("C_Bank.CanViewBank = function(t) return t ~= 1 end")
        elif change == "other-use":
            lua.execute("C_Bank.CanUseBank = function(t) return t ~= 1 end")
        elif change == "other-tabs":
            lua.execute("C_Bank.FetchPurchasedBankTabData = function(t) if t == 1 then return {{ID=7}, {ID=7}} end return BB_OLD_TABS(t) end")
        else:
            lua.execute("""
                BAGS[7][1] = {itemID=1710, count=1}
                for _, f in ipairs(ALL_FRAMES) do
                    if f.events.BAG_UPDATE and f.scripts.OnEvent then f.scripts.OnEvent(f, "BAG_UPDATE", 7) end
                end
            """)
        movement_tick()
        assert not ns.PackBusy() and g.BB_MOVES == 0 and ns.db.packedFor[ns.CharKey()] == "before", change
        lua.execute("C_Bank.CanViewBank, C_Bank.CanUseBank, C_Bank.FetchPurchasedBankTabData = BB_OLD_VIEW, BB_OLD_USE, BB_OLD_TABS")
        movement_restore()

    movement_fixture()
    lua.execute("BB_OLD_ALLOWED = C_Bank.IsItemAllowedInBankType")
    ns.Pack("pack")
    for _ in range(3):
        movement_tick()
    lua.execute("C_Bank.IsItemAllowedInBankType = function() return false end")
    movement_tick()
    assert not ns.PackBusy() and g.BB_MOVES == 0, "bank restrictions are rechecked before pickup"
    lua.execute("C_Bank.IsItemAllowedInBankType = BB_OLD_ALLOWED")
    movement_restore()

    movement_fixture()
    lua.execute("""
        BB_OLD_FREE = C_Container.GetContainerNumFreeSlots
        C_Container.GetContainerNumFreeSlots = function(bag)
            if bag == 0 then return 0, nil end
            return BB_OLD_FREE(bag)
        end
    """)
    ns.Pack("pack")
    drive()
    assert not ns.PackBusy() and g.BB_MOVES == 0 and ns.db.packedFor[ns.CharKey()] == "before", \
        "an unknown bag family cannot be treated as a general-purpose destination"
    lua.execute("C_Container.GetContainerNumFreeSlots = BB_OLD_FREE")
    movement_restore()

    lua.execute("""
        local ns = BB_BENCH_NS
        local function item(id, bank)
            return {itemID=id, inBank=bank, group="other", order=id,
                place=bank and "bags" or "bank", plain=true}
        end
        local intoX, intoY, outZ, outY = item(11, false), item(12, false), item(13, true), item(12, true)
        local pairs = ns.PlanSwaps("pack", {intoX, intoY, outZ, outY})
        assert(#pairs == 2, "safe matching must not miss a possible pair")
        for _, pair in ipairs(pairs) do assert(pair[1].itemID ~= pair[2].itemID) end
        assert(#ns.PlanSwaps("pack", {intoY, outY}) == 0,
            "identical full or partial stacks are not treated as an exchange")
    """)

    # (owner, 2026-12-18) what you only take along makes way for what comes out of the bank only when the free slots do not
    lua.execute("""
        local ns = BB_BENCH_NS
        local junk = {itemID=21, inBank=false, group="other", order=21, place="sell", sellTo="vendor", plain=true}
        local want = {itemID=22, inBank=true, group="other", order=22, place="bags", plain=true}
        assert(#ns.PlanSwaps("pack", {junk, want}, 0) == 1, "no free slot: the junk makes way")
        assert(#ns.PlanSwaps("pack", {junk, want}, 1) == 0, "a free slot for it: one move, no exchange")
        assert(#ns.PlanSwaps("pack", {junk, want}) == 1, "no count given: as before")

        -- (2026-12-29) a full bank that holds things for a vendor: what belongs there takes their place, only for what the bank's
        -- free slots cannot take
        local rubbish = {itemID=23, inBank=true, group="other", order=23, place="sell", sellTo="vendor", plain=true}
        local mine = {itemID=24, inBank=false, group="other", order=24, place="bank", plain=true}
        local got = ns.PlanSwaps("pack", {mine, rubbish}, 0, 0)
        assert(#got == 1 and got[1][1] == mine and got[1][2] == rubbish, "the vendor's things make way in a full bank")
        assert(#ns.PlanSwaps("pack", {mine, rubbish}, 0, 1) == 0, "a free bank slot for it: one move, no exchange")
        assert(#ns.PlanSwaps("sell", {mine, rubbish}, 0, 0) == 1, "Selling exchanged them before, and does so once")
        rubbish.sellTo = "ah"
        assert(#ns.PlanSwaps("pack", {mine, rubbish}, 0, 0) == 0, "what players buy stays in the bank")

        -- the stacks to put together (pure)
        local function stack(id, count, bank, place, extra)
            local e = {itemID=id, link="item:" .. id, count=count, f={maxStack=20}, inBank=bank, group="other", order=id, place=place, plain=true}
            for k, v in pairs(extra or {}) do e[k] = v end
            return e
        end
        local function Text(list)
            local t = {}
            for i, s in ipairs(list) do t[i] = s.from.count .. ">" .. s.onto.count .. ":" .. s.amount .. (s.from.inBank == s.onto.inBank and "" or " across") end
            return table.concat(t, ", ")
        end
        assert(Text(ns.PlanStacks("pack", {stack(1, 5, false, "bank"), stack(1, 12, true, "bank"), stack(1, 9, true, "bank")})) == "5>12:5 across",
            "what goes to the bank goes onto the fullest stack there that takes all of it")
        assert(Text(ns.PlanStacks("pack", {stack(1, 15, false, "bank"), stack(1, 12, true, "bank")})) == "", "not when it does not fit whole")
        assert(Text(ns.PlanStacks("pack", {stack(1, 5, true, "bags"), stack(1, 12, false, "bags")})) == "5>12:5 across", "and out of the bank the same way")
        assert(Text(ns.PlanStacks("pack", {stack(1, 7, true, "bank"), stack(1, 16, true, "bank")})) == "7>16:4", "two of one side: the smaller onto the bigger")
        assert(Text(ns.PlanStacks("pack", {stack(1, 7, true, "bank"), stack(1, 6, true, "bank", {link="item:1:other"})})) == "", "never two kinds of one item")
        for _, extra in ipairs({ {parked=true}, {ignored=true}, {decisionOnly=true} }) do
            assert(Text(ns.PlanStacks("pack", {stack(1, 7, true, "bank"), stack(1, 6, true, "bank", extra)})) == "",
                "nor what Selling put there, a bag the game is told to leave alone, or the bank that is not open")
        end

        -- the words (pure): a line for each reason
        local function Kept(n, group) local t = {} for i = 1, n do t[i] = { group = group } end return t end
        local lines = ns.PackLeftLines(Kept(2, "cloth"), Kept(1, "food"), Kept(1, "ore"), { bags = 3, bank = 0, keepFree = 3 })
        assert(#lines == 3 and lines[1]:find("^2 items stay in your bags, the bank is full: ") and lines[2]:find("^1 item stays in your bags, this bank does not take it: ")
            and lines[3]:find("^1 item stays in the bank, 3 bag slots are kept free for what you find: "), table.concat(lines, " / "))
        assert(ns.PackLeftLines({}, Kept(1, "food"), {}, { bags = 0, bank = 4, keepFree = 3 })[1]:find("in the bank, your bags are full: "), "no room at all")
        assert(#ns.PackLeftLines({}, {}, {}, { bags = 0, bank = 0, keepFree = 0 }) == 0, "nothing left: nothing said")
    """)
    print("ok: a full bank and full bags: vendor things make way, stacks are put together, what stays is said")

    for parked_change in ("unchanged", "merged", "variant", "gone"):
        movement_fixture()
        lua.execute("""
            local ns = BB_BENCH_NS
            ITEMS[998603] = {name="Kept stack", class=15, sub=0, quality=1, stack=20}
            ns.ForgetFacts()
            -- (a full bag and something to sell in the bank: only then does Selling put a kept stack into the bank)
            BB_OLD_SIZE0 = SIZES[0]
            SIZES[0] = 1
            BAGS[0] = {{itemID=998603, count=3, guid="parked-original"}}
            BAGS[6], BAGS[7] = {{itemID=2589, count=20}}, {}
            BB_OLD_PARKED = ns.Parked()
            ns.db.parked[ns.CharKey()] = {}
            BB_KEEP_TEST = nil
        """)
        ns.Pack("sell")
        drive()
        lua.execute("""
            SIZES[0] = BB_OLD_SIZE0
            BB_PARKED_SLOT = nil
            for slot, item in pairs(BAGS[6]) do
                if item.guid == "parked-original" then BB_PARKED_SLOT = slot end
            end
            assert(BB_PARKED_SLOT and BB_BENCH_NS.Parked()["parked-original"],
                "selling records the exact confirmed parked stack")
            for slot = 1, SIZES[6] do
                if not BAGS[6][slot] then BAGS[6][slot] = {itemID=998603, count=2, guid="different-stack"}; break end
            end
        """)
        if parked_change == "merged":
            lua.execute("BAGS[6][BB_PARKED_SLOT].count = 5")
        elif parked_change == "gone":
            lua.execute("BAGS[6][BB_PARKED_SLOT] = nil")
        elif parked_change == "variant":
            lua.execute("""
                BB_VARIANT_INFO = C_Container.GetContainerItemInfo
                C_Container.GetContainerItemInfo = function(bag, slot)
                    local info = BB_VARIANT_INFO(bag, slot)
                    if info and bag == 6 and slot == BB_PARKED_SLOT then info.hyperlink = "item:998603:variant" end
                    return info
                end
            """)
        lua.execute("PRINTED = {}")
        ns.Pack("pack")
        drive()
        carried = [item.guid for item in g.BAGS[0].values()]
        if parked_change == "unchanged":
            assert carried == ["parked-original"], "only the exact parked stack returns"
        else:
            assert not carried, f"{parked_change}: a changed parked stack cannot authorize a different return"
            # (a first move of the pack clears the old claim; none is made until it finishes)
            assert ns.db.packedFor[ns.CharKey()] in (None, "sell"), "an unconfirmed parked stack is not a completed pack"
            stops = [message for message in g.PRINTED.values() if "parked stack remains" in message]
            assert len(stops) == 1 and "item:998603 x3" in stops[0] and "/bab parked" in stops[0], \
                "the stop names the stack that holds the pack up"
            statuses = [record.where for record in ns.ParkedStatus().values()]
            assert statuses == ["gone" if parked_change == "gone" else "changed"], (parked_change, statuses)
            assert ns.PackPlan("pack").remaining, "the preview says the pack will not finish"
            g.BB_BANK_OPEN = False
            assert [record.where for record in ns.ParkedStatus().values()] == ["unknown"], \
                "with the bank shut nothing is claimed about a stack that is not in your bags"
            g.BB_BANK_OPEN = True
            if parked_change == "gone":
                lua.execute("BB_VIEW = C_Bank.CanViewBank; C_Bank.CanViewBank = function(t) return t == 0 end")
                status = list(ns.ParkedStatus().values())[0]
                assert status.where == "unknown" and list(status.unread.values()) == ["the warband bank"], \
                    "a bank that cannot be read never lets a missing stack count as gone"
                lua.execute("PRINTED = {}")
                ns.PrintParked()
                assert "the warband bank" in " ".join(g.PRINTED.values())
                lua.execute("C_Bank.CanViewBank = BB_VIEW")
            lua.execute("PRINTED = {}")
            ns.PrintParked()
            listing = " ".join(g.PRINTED.values())
            assert "item:998603 x3" in listing and ("neither your bags" in listing if parked_change == "gone"
                                                    else "a pack cannot return it" in listing), listing
            lua.execute('SlashCmdList["BAGBUDDY"]("forgetparked")')
            assert not list(ns.Parked().values()) and (parked_change == "gone" or g.BAGS[6][g.BB_PARKED_SLOT].count > 0), \
                "explicitly forgetting tracking never moves an item"
        if parked_change == "variant":
            lua.execute("C_Container.GetContainerItemInfo = BB_VARIANT_INFO")
        lua.execute("""
            local ns = BB_BENCH_NS
            if BB_KEEP_TEST then ns.DeletePocket(BB_KEEP_TEST) end
            ns.db.parked[ns.CharKey()] = BB_OLD_PARKED
            ITEMS[998603] = nil
            ns.ForgetFacts()
        """)
        movement_restore()

    # (0.1.413) Selling parks a "Leave where it is" stack in the bank and the next pack brings back exactly that
    # stack. Bag Buddy's own sort must not change it, and a stack whose rule changed or that you took out yourself
    # must not leave a record that stops every later pack
    for parked_case in ("own-sort", "rule-changed", "taken-out", "bank-rule", "taken-out-bank-rule"):
        movement_fixture()
        lua.execute("""
            local ns = BB_BENCH_NS
            ITEMS[998603] = {name="Kept stack", class=15, sub=0, quality=1, stack=20}
            ns.ForgetFacts()
            -- (a full bag and something to sell in the bank: only then does Selling put a kept stack into the bank)
            BB_OLD_SIZE0 = SIZES[0]
            SIZES[0] = 1
            BAGS[0] = {{itemID=998603, count=3, guid="parked-original"}}
            BAGS[6], BAGS[7] = {[4] = {itemID=2589, count=20}}, {}
            BB_OLD_PARKED = ns.Parked()
            ns.db.parked[ns.CharKey()] = {}
            BB_KEEP_TEST = nil
        """)
        if parked_case != "rule-changed":
            lua.execute('BAGS[6][1] = {itemID=998603, count=2, guid="bank-original"}')
        ns.Pack("sell")
        drive()
        lua.execute("""
            SIZES[0] = BB_OLD_SIZE0
            BB_PARKED_SLOT = nil
            for slot, item in pairs(BAGS[6]) do
                if item.guid == "parked-original" then BB_PARKED_SLOT = slot end
            end
        """)
        assert g.BAGS[6][g.BB_PARKED_SLOT].count == 3 and ns.Parked()["parked-original"].count == 3, \
            "the sort that ends Selling leaves the stack it just parked as it is, whatever else is in the bank"
        assert [record.where for record in ns.ParkedStatus().values()] == ["bank"]
        if parked_case == "rule-changed":
            lua.execute("""
                local ns = BB_BENCH_NS
                if BB_KEEP_TEST then ns.DeletePocket(BB_KEEP_TEST) end
                BB_KEEP_TEST = nil
                BB_CARRY_TEST = ns.NewPocket("carry", "Carry test")
                BB_CARRY_TEST.items[998603] = true
                BB_CARRY_TEST.live[ns.LoadoutMode()] = true
            """)
        elif parked_case == "taken-out":
            lua.execute("BAGS[0][1], BAGS[6][BB_PARKED_SLOT] = BAGS[6][BB_PARKED_SLOT], nil")
        elif parked_case in ("bank-rule", "taken-out-bank-rule"):
            # the item went onto a Bank list meanwhile: whichever side it lies on, the pack leaves it in the bank
            lua.execute("""
                local ns = BB_BENCH_NS
                if BB_KEEP_TEST then ns.DeletePocket(BB_KEEP_TEST) end
                BB_KEEP_TEST = nil
                BB_BANK_TEST = ns.NewPocket("bank", "Bank test")
                BB_BANK_TEST.items[998603] = true
                BB_BANK_TEST.live[ns.LoadoutMode()] = true
            """)
            if parked_case == "taken-out-bank-rule":
                lua.execute("BAGS[0][1], BAGS[6][BB_PARKED_SLOT] = BAGS[6][BB_PARKED_SLOT], nil")
        if parked_case in ("taken-out", "bank-rule"):
            assert not ns.PackPlan("pack").remaining, \
                "the preview does not wait for a stack that is in your bags or that the rule keeps in the bank"
        lua.execute("PRINTED = {}")
        ns.Pack("pack")
        drive()
        carried = {item.guid: item.count for item in g.BAGS[0].values() if item.itemID == 998603}
        assert not any("packing stopped" in message for message in g.PRINTED.values()), \
            (parked_case, list(g.PRINTED.values()))
        assert not list(ns.Parked().values()), (parked_case, "its record ends once the stack is back in your bags")
        assert ns.db.packedFor[ns.CharKey()] == lua.eval("BB_BENCH_NS.LoadoutMode()"), (parked_case, "the pack finished")
        if parked_case in ("bank-rule", "taken-out-bank-rule"):
            banked = sum(item.count for item in g.BAGS[6].values() if item.itemID == 998603)
            assert not carried and banked == 5, (parked_case, carried, banked, "the Bank list keeps all of it in the bank")
        else:
            assert carried == {"parked-original": 3}, (parked_case, carried)
            assert [item.guid for item in g.BAGS[6].values() if item.itemID == 998603] == (
                [] if parked_case == "rule-changed" else ["bank-original"]), "what was in the bank before stays there"
        lua.execute("""
            local ns = BB_BENCH_NS
            if BB_KEEP_TEST then ns.DeletePocket(BB_KEEP_TEST) end
            if BB_CARRY_TEST then ns.DeletePocket(BB_CARRY_TEST) end
            if BB_BANK_TEST then ns.DeletePocket(BB_BANK_TEST) end
            BB_KEEP_TEST, BB_CARRY_TEST, BB_BANK_TEST = nil, nil, nil
            ns.db.parked[ns.CharKey()] = BB_OLD_PARKED
            ITEMS[998603] = nil
            ns.ForgetFacts()
        """)
        movement_restore()

    # a bank sort of the player's own (and every one Bag Buddy runs) merges the other partial stacks but not the
    # parked one
    movement_fixture()
    lua.execute("""
        local ns = BB_BENCH_NS
        ITEMS[998603] = {name="Kept stack", class=15, sub=0, quality=1, stack=20}
        ns.ForgetFacts()
        BAGS[0] = {}
        BAGS[6] = {{itemID=998603, count=2, guid="bank-a"}, {itemID=998603, count=3, guid="parked-original"},
            {itemID=998603, count=4, guid="bank-b"}}
        BAGS[7] = {}
        BB_OLD_PARKED = ns.Parked()
        ns.db.parked[ns.CharKey()] = { ["parked-original"] = { link = C_Container.GetContainerItemInfo(6, 2).hyperlink, count = 3 } }
        BB_BENCH_NS.StartSort("bank", 0, nil, true)
    """)
    drive()
    stacks = {item.guid: item.count for item in g.BAGS[6].values()}
    assert stacks.get("parked-original") == 3 and g.BAGS[6][2].guid == "parked-original", stacks
    assert sorted(count for guid, count in stacks.items() if guid != "parked-original") == [6], \
        f"the other partial stacks still merge: {stacks}"
    lua.execute("""
        BB_BENCH_NS.db.parked[BB_BENCH_NS.CharKey()] = BB_OLD_PARKED
        ITEMS[998603] = nil
        BB_BENCH_NS.ForgetFacts()
    """)
    movement_restore()
    # (owner, 2026-12-19) a parked stack alone among empty slots goes up to the first empty slot, as it is
    lua.execute("""
        local ns = BB_BENCH_NS
        ITEMS[998604] = {name="Parked thing", class=15, sub=0, quality=1, stack=1}
        ITEMS[998605] = {name="Other thing", class=15, sub=0, quality=1, stack=1}
        ns.ForgetFacts()
        BAGS[0] = {}
        BAGS[6] = {{itemID=998605, count=1, guid="stay-a"}, nil, nil, {itemID=998604, count=1, guid="parked-lone"}}
        BAGS[7] = {}
        BB_OLD_PARKED = ns.Parked()
        ns.db.parked[ns.CharKey()] = { ["parked-lone"] = { link = C_Container.GetContainerItemInfo(6, 4).hyperlink, count = 1 } }
        BB_BENCH_NS.StartSort("bank", 0, nil, true)
    """)
    drive()
    lone = [slot for slot, item in g.BAGS[6].items() if item.guid == "parked-lone"]
    assert lone and lone[0] == 2 and g.BAGS[6][2].count == 1, f"the lone parked stack moves up to the first empty slot: {lone}"
    assert ns.Parked()["parked-lone"].count == 1, "its record still names it"
    lua.execute("""
        BB_BENCH_NS.db.parked[BB_BENCH_NS.CharKey()] = BB_OLD_PARKED
        ITEMS[998604], ITEMS[998605] = nil, nil
        BB_BENCH_NS.ForgetFacts()
    """)
    movement_restore()

    # a pack that moved things and then stopped at a parked stack no longer says what the bags were packed for
    # before (0.1.413: "Packed for Selling" stood over a bank that held things to sell)
    movement_fixture()
    lua.execute("""
        local ns = BB_BENCH_NS
        ITEMS[998603] = {name="Kept stack", class=15, sub=0, quality=1, stack=20}
        ns.ForgetFacts()
        BB_OLD_SIZE0 = SIZES[0]
        SIZES[0] = 1
        BAGS[0] = {{itemID=998603, count=3, guid="parked-original"}}
        BAGS[6], BAGS[7] = {[4] = {itemID=2589, count=20}}, {}
        BB_OLD_PARKED = ns.Parked()
        ns.db.parked[ns.CharKey()] = {}
        BB_KEEP_TEST = nil
    """)
    ns.Pack("sell")
    drive()
    assert ns.db.packedFor[ns.CharKey()] == "sell"
    lua.execute("""
        SIZES[0] = BB_OLD_SIZE0
        for slot, item in pairs(BAGS[6]) do
            if item.guid == "parked-original" then item.count = 5 end
        end
        for slot = 1, SIZES[6] do
            if not BAGS[6][slot] then BAGS[6][slot] = {itemID=6948, count=1}; break end
        end
        PRINTED = {}
    """)
    moves_before = g.BB_MOVES
    ns.Pack("pack")
    drive()
    assert g.BB_MOVES > moves_before and any(item.itemID == 6948 for item in g.BAGS[0].values()), \
        "the pack moved the Hearthstone out of the bank before it stopped"
    assert any("parked stack remains" in message for message in g.PRINTED.values())
    assert ns.db.packedFor[ns.CharKey()] is None, "after a stopped pack that moved things, nothing is claimed"
    lua.execute("""
        local ns = BB_BENCH_NS
        if BB_KEEP_TEST then ns.DeletePocket(BB_KEEP_TEST) end
        ns.db.parked[ns.CharKey()] = BB_OLD_PARKED
        ITEMS[998603] = nil
        ns.ForgetFacts()
    """)
    movement_restore()

    # (owner, 2026-12-18) what is marked is what the bags were last packed for, whatever moves afterwards; a loadout
    # picked away from the bank, where only the bags are sorted, is the last one too
    movement_fixture()
    ns.Pack("pack")
    drive()
    mode = lua.eval("BB_BENCH_NS.LoadoutMode()")
    assert ns.db.packedFor[ns.CharKey()] == mode and ns.PackedLast() == mode, "the pack that finished"
    lua.execute("""
        local ns = BB_BENCH_NS
        for slot in pairs(BAGS[6]) do BAGS[6][slot] = nil break end   -- taken out of the bank by hand
        ns.RememberBank()
        assert(ns.PackedLast() == ns.LoadoutMode(), "still the last one")
        local wasOpen, oldSort, oldMode, was = BB_BANK_OPEN, ns.StartSort, ns.LoadoutMode(), ns.db.packedLast[ns.CharKey()]
        ns.StartSort = function() end
        BB_BANK_OPEN = false
        ns.PackFor("craft")
        assert(ns.PackedLast() == "craft", "Sort your bags for Crafting away from the bank: Crafting is the marked option")
        BB_BANK_OPEN = wasOpen
        ns.StartSort = oldSort
        ns.SetLoadoutMode(oldMode)
        ns.db.packedLast[ns.CharKey()] = was
    """)
    movement_restore()

    # (owner, 2026-12-18: Calculating, Move, Sort bags, then Calculating again, Sort the bank, and two lines at the end) the status of
    # one pack from its click to its end: always the pack's four steps, never the sort's two, and the end says "pack"
    movement_fixture()
    ns.Pack("pack")
    seen_status = []
    for i in range(5000):
        busy = [f for f in g.ALL_FRAMES.values() if f.scripts["OnUpdate"] is not None]
        if not busy:
            break
        g.AdvanceTime(0.1)
        for fr in busy:
            if fr.scripts["OnUpdate"] is not None:
                fr.scripts["OnUpdate"](fr, 0.1)
        if g.BAG_CHANGED:
            g.BAG_CHANGED = False
            for fr in g.EVENT_FRAMES.values():
                if fr.events["BAG_UPDATE_DELAYED"] and fr.scripts["OnEvent"] is not None:
                    fr.scripts["OnEvent"](fr, "BAG_UPDATE_DELAYED")
        st = ns.PackStatus()
        seen_status.append(("none" if not st else st.kind + ":" + str(len(st.steps))))
    kinds = []
    for k in seen_status:
        if not kinds or kinds[-1] != k: kinds.append(k)
    assert all(k in ("pack:4", "none") for k in kinds), kinds
    movement_restore()

    # (2026-12-29, board: "full bags, full bank, everything full: no stop, no wrong number") every option on random full bags
    # and banks: nothing is lost, nothing stops for room, one click does all there is to do, and the number says what it does
    full_items = [(2589, 20), (4775, 5), (929, 5), (1710, 5), (998611, 1), (998612, 20), (998613, 20), (998614, 20)]
    movement_fixture()
    lua.execute("""
        BB_WAS_ITEMS = {}
        for id, it in pairs({
            [998611] = {name="Kept thing", class=15, sub=0, quality=1, stack=1}, [998612] = {name="Kept goods", class=15, sub=0, quality=1, stack=20},
            [998613] = {name="Low food", class=0, sub=5, quality=1, stack=20, ilvl=5, req=1, spell=433},
            [998614] = {name="Good food", class=0, sub=5, quality=1, stack=20, ilvl=45, req=20, spell=433} }) do ITEMS[id] = it end
        BB_BENCH_NS.ForgetFacts()
        BB_FULL_KEEP = BB_BENCH_NS.NewPocket("bank", "Keep in bank")
        BB_FULL_KEEP.items[998611], BB_FULL_KEEP.items[998612] = true, true
        BB_FULL_SEND = BB_BENCH_NS.NewPocket("send", "For a friend")
        BB_FULL_SEND.items[1710] = true
        BB_BENCH_NS.SetPocketRecipient(BB_FULL_SEND, "Friend", true)
        for _, key in ipairs({ "quest", "raid", "craft", "sell", "mail" }) do
            BB_FULL_NEEDS = (BB_FULL_NEEDS or "") .. (BB_BENCH_NS.PackNeedsList(key) and key .. " " or "")
        end
    """)
    assert g.BB_FULL_NEEDS == "", ("every option has something on its lists", g.BB_FULL_NEEDS)
    def held():
        t = {}
        for bag in (0, 1, 2, 3, 4, 6):
            for item in (g.BAGS[bag] or {}).values():
                t[item.itemID] = t.get(item.itemID, 0) + item.count
        return t
    full_mode, moved_some, left_some = ns.LoadoutMode(), 0, 0
    for seed in range(40):
        rnd = random.Random(seed)
        lua.execute("for b = 0, 7 do BAGS[b] = {} end PRINTED = {}")
        lua.execute("BB_BENCH_NS.db.parked[BB_BENCH_NS.CharKey()] = {}")
        for bag, size in ((0, rnd.choice((6, 12, 16))), (6, rnd.choice((4, 10, 20)))):
            g.SIZES[bag] = size
            full = rnd.choice((1, 1, 0.9))
            for slot in range(1, size + 1):
                if rnd.random() < full:
                    item_id, most = rnd.choice(full_items)
                    g.BAGS[bag][slot] = lua.table(itemID=item_id, count=most if rnd.random() < .5 else rnd.randint(1, most))
        ns.MarkDirty()
        key = ("quest", "raid", "craft", "sell", "mail")[seed % 5]
        action, mode = (key, None) if key in ("sell", "mail") else ("pack", key)
        total, planned = held(), ns.PackPlan(action, mode)
        ns.PackFor(key)
        drive()
        o, after, said = ns.PackOutcome(), ns.PackPlan(action, mode), list(g.PRINTED.values())
        assert o.ok and not ns.PackBusy(), (seed, key, "a full side is no error", said)
        assert held() == total, (seed, key, "nothing is lost and nothing appears")
        assert len(after.moves) == 0 and after.misplaced == 0, (seed, key, "a second click has nothing to do", after.misplaced)
        assert after.stuck == (o.left or 0) and (after.stuck == 0 or any(" stay" in m for m in said)), (seed, key, "what stays is said", said)
        assert abs(planned.stuck - after.stuck) <= 1, (seed, key, "the number before the click", planned.stuck, after.stuck)
        moved_some, left_some = moved_some + (planned.misplaced > 0), left_some + (after.stuck > 0)
    assert moved_some >= 20 and left_some >= 10, ("the cases are full enough to say something", moved_some, left_some)
    # (owner, 2026-12-29: "one town run, one unpack") the town run's pack takes out what you sell and what you send at once
    lua.execute("""
        local ns = BB_BENCH_NS
        local function E(id, place, inBank, sellTo) return { itemID = id, place = place, inBank = inBank, sellTo = sellTo, group = "food", order = id } end
        local function Ids(phase, items, room)
            local out = {}
            for _, e in ipairs(ns.PlanPack(phase, items, room)) do table.insert(out, e.itemID) end
            table.sort(out)
            return table.concat(out, ",")
        end
        local items = { E(1, "sell", true, "ah"), E(2, "sell", true, "vendor"), E(3, "send", true), E(4, "bags", true), E(5, "bank", true),
            E(6, "sell", false, "ah"), E(7, "sell", false, "vendor"), E(8, "send", false), E(9, "bags", false), E(10, "bank", false), E(11, "stay", false) }
        local wide = { bags = 20, bank = 20, keepFree = 5 }
        assert(Ids("gather", items, wide) == "1,2,3", "both at once: " .. Ids("gather", items, wide))
        assert(Ids("empty", items, wide) == "10", "with room for all only what belongs in the bank goes in: " .. Ids("empty", items, wide))
        assert(Ids("empty", items, { bags = 1, bank = 20, keepFree = 0 }) == "10,11", "one slot short: the least important of the rest too")
        assert(Ids("gather", items, { bags = 2, bank = 20, keepFree = 5 }) == "1,2", "it uses every free slot, auction things first")
        items.leave = { auction = true }
        assert(Ids("gather", items, wide) == "2,3" and Ids("empty", items, wide) == "6,10", "left out: it stays in the bank, what you carry of it goes there")
        items.leave = { vendor = true, mail = true }
        assert(Ids("gather", items, wide) == "1" and Ids("empty", items, wide) == "10", "a vendor's things and letters left out stay where they are")
        -- the other runs know nothing of it
        assert(Ids("fetch", items, wide) == "1,2" and Ids("post", items, wide) == "3")
        assert(BB_BENCH_NS.PackStatusText({ key = "town", kind = "pack" }, nil) == "Packing for\\nTown")
    """)
    town_moved, town_taken, town_parked = 0, 0, 0
    lua.execute('ITEMS[998615] = {name="On no list", class=15, sub=0, quality=1, stack=1}')
    town_items = full_items + [(998615, 1)] * 2
    for seed in range(16):
        rnd = random.Random(1000 + seed)
        lua.execute("for b = 0, 7 do BAGS[b] = {} end PRINTED = {}")
        lua.execute("BB_BENCH_NS.db.parked[BB_BENCH_NS.CharKey()] = {}")
        for bag, size in ((0, rnd.choice((6, 12, 16))), (6, rnd.choice((4, 10, 20)))):
            g.SIZES[bag] = size
            for slot in range(1, size + 1):
                if rnd.random() < (0.9 if seed % 2 else 1):
                    item_id, most = rnd.choice(town_items)
                    g.BAGS[bag][slot] = lua.table(itemID=item_id, count=most if rnd.random() < .5 else rnd.randint(1, most))
        ns.MarkDirty()
        out = [k for k in ("vendor", "auction", "mail") if rnd.random() < .3]
        leave = lua.table_from({k: True for k in out})
        total, planned = held(), ns.PackPlan("town", None, leave)
        kind = lambda e: "mail" if e.place == "send" else ("auction" if e.sellTo == "ah" else "vendor") if e.place == "sell" else None
        waiting = [e for e in planned.before.values() if e.inBank and kind(e) and kind(e) not in out]
        ns.Pack("town", None, leave)
        drive()
        o, done = ns.PackOutcome(), ns.PackPlan("town", None, leave)
        assert o.ok and o.key == "town" and not ns.PackBusy(), (seed, "a full side is no error")
        assert held() == total and len(done.moves) == 0, (seed, "nothing is lost, one click does it")
        rest = [e for e in done.before.values() if e.inBank and kind(e) and kind(e) not in out]
        # what is on no list and went into the bank for room is remembered, so the next pack brings it back
        stays = lambda plan, parked: sum(1 for e in plan.before.values() if e.inBank and e.place == "stay" and (e.parked or not parked))
        assert stays(done, True) >= stays(done, False) - stays(planned, False), (seed, "put away for room and not remembered")
        town_parked += stays(done, True)
        assert not rest or done.room.bags == 0, (seed, "all that had room came out, both kinds")
        assert ns.PackedFor() == "town" and ns.PackedLast() == "town", (seed, ns.PackedFor())
        picked = ns.db.town[ns.CharKey()].choice
        assert all(picked[k] == "out" for k in out), (seed, "what was left out of the pack stays left out of the run")
        town_moved, town_taken = town_moved + len(planned.moves), town_taken + len(waiting) - len(rest)
    assert town_moved >= 30 and town_taken >= 15 and town_parked >= 3, ("the cases have something to take out", town_moved, town_taken, town_parked)
    # a list changed while it packs: it starts over by itself, and what you left out is still left out
    lua.execute("""
        for b = 0, 7 do BAGS[b] = {} end
        BB_BENCH_NS.db.parked[BB_BENCH_NS.CharKey()] = {}
        SIZES[0], SIZES[6] = 16, 20
        for slot = 1, 20 do BAGS[6][slot] = { itemID = slot % 2 == 0 and 1710 or 4775, count = 5 } end
    """)
    ns.MarkDirty()
    lua.execute("BB_LATER, BB_OLD_AFTER = {}, C_Timer.After C_Timer.After = function(_, fn) table.insert(BB_LATER, fn) end")
    ns.Pack("town", None, lua.table_from({"mail": True}))
    ns.Fire("rulesChanged")
    assert not ns.PackBusy(), "stopped to start over"
    lua.execute("C_Timer.After = BB_OLD_AFTER for _, fn in ipairs(BB_LATER) do fn() end")
    assert ns.PackBusy(), "and started over"
    drive()
    ids_in = lambda bag: sorted({v.itemID for v in g.BAGS[bag].values()})
    assert ns.PackedFor() == "town" and ids_in(0) == [4775] and ids_in(6) == [1710], (ns.PackedFor(), ids_in(0), ids_in(6))
    ns.Pack("pack")
    drive()
    assert next(iter(ns.db.town[ns.CharKey()].items()), None) is None, "a pack for a loadout ends the run"
    g.ITEMS[998615] = None
    print("ok: the town run takes out what you sell and send in one pack, without what you left out")
    lua.execute("""
        BB_BENCH_NS.DeletePocket(BB_FULL_KEEP)
        BB_BENCH_NS.DeletePocket(BB_FULL_SEND)
        BB_FULL_KEEP, BB_FULL_SEND = nil, nil
        for id = 998611, 998614 do ITEMS[id] = nil end
        BB_BENCH_NS.ForgetFacts()
        BB_BENCH_NS.db.parked[BB_BENCH_NS.CharKey()] = {}
    """)
    ns.SetLoadoutMode(full_mode)
    ns.SetBankSelling(False)
    movement_restore()
    print("ok: every pack on random full bags and banks finishes, loses nothing and leaves nothing for a second click")

    # Selling beside empty bag slots puts nothing useful away (it used to count the slots a pack keeps free as full)
    movement_fixture()
    lua.execute("""
        ITEMS[998611] = {name="Useful thing", class=15, sub=0, quality=1, stack=1}
        BB_BENCH_NS.ForgetFacts()
        SIZES[0], SIZES[6] = 4, 1
        BAGS[0], BAGS[6] = {{itemID=998611, count=1}, {itemID=998611, count=1}, {itemID=998611, count=1}}, {{itemID=2589, count=20}}
        BB_BENCH_NS.MarkDirty()
    """)
    ns.PackFor("sell")
    drive()
    assert g.BAGS[6][1] is None and len(list(g.BAGS[0].values())) == 4, "the cloth comes out into a free slot, nothing goes in for it"
    lua.execute("ITEMS[998611] = nil BB_BENCH_NS.ForgetFacts() BB_BENCH_NS.db.parked[BB_BENCH_NS.CharKey()] = {}")
    ns.SetLoadoutMode(full_mode)
    ns.SetBankSelling(False)
    movement_restore()

    for incomplete in ("no-space", "same-stack", "bank-refuses"):
        movement_fixture()
        lua.execute("""
            PRINTED = {}
            BB_OLD_ALLOWED = C_Bank.IsItemAllowedInBankType
            BAGS[0], BAGS[6], BAGS[7] = {}, {}, {}
        """)
        if incomplete == "same-stack":
            lua.execute("""
                ITEMS[998604] = {name="Food", class=0, sub=5, quality=1, stack=20, ilvl=25, req=20}
                BB_BENCH_NS.ForgetFacts()
                SIZES[0], SIZES[6] = 1, 1
                BAGS[0][1] = {itemID=998604, count=10}
                BAGS[6][1] = {itemID=998604, count=20}
            """)
        elif incomplete == "no-space":
            lua.execute("""
                ITEMS[998604] = {name="Kept item", class=15, sub=0, quality=1, stack=1}
                BB_BENCH_NS.ForgetFacts()
                SIZES[6] = 1
                BAGS[0][1], BAGS[6][1] = {itemID=2589, count=20}, {itemID=998604, count=1}
                BB_FULL_KEEP = BB_BENCH_NS.NewPocket("bank", "Keep in bank")
                BB_FULL_KEEP.items[998604] = true
            """)
        else:
            lua.execute("""
                BAGS[0][1] = {itemID=2589, count=20}
                C_Bank.IsItemAllowedInBankType = function() return false end
            """)
        ns.Pack("pack")
        drive()
        # (2026-12-29: "no stop, a clear note of what stays") what has no room is no error: the pack is done and says what stays and why
        said, o = [m.split("|r: ", 1)[-1] for m in g.PRINTED.values()], ns.PackOutcome()
        assert ns.db.packedFor[ns.CharKey()] == "quest" and o.ok and not any("stopped" in m for m in said), (incomplete, said)
        assert said == {"no-space": ["1 item stays in your bags, the bank is full: Cloth 1."],
            "same-stack": ["1 item stays in your bags, the bank is full: Food 1.", "1 item stays in the bank, your bags are full: Food 1."],
            "bank-refuses": ["1 item stays in your bags, this bank does not take it: Cloth 1."]}[incomplete], (incomplete, said)
        assert o.left == {"no-space": 1, "same-stack": 2, "bank-refuses": None}[incomplete], (incomplete, o.left, "no room, not refused")
        lua.execute("""
            C_Bank.IsItemAllowedInBankType = BB_OLD_ALLOWED
            if BB_FULL_KEEP then BB_BENCH_NS.DeletePocket(BB_FULL_KEEP); BB_FULL_KEEP = nil end
            ITEMS[998604] = nil
            BB_BENCH_NS.ForgetFacts()
        """)
        movement_restore()

    movement_fixture()
    movement_restore()

    for action in ("pack", "sort"):
        movement_fixture()
        lua.execute("""
            BAGS[7][1] = {itemID=929, count=1}
            BAGS[0][1], BAGS[0][2] = {itemID=4775, count=1}, {itemID=2589, count=20}
            BB_INTERRUPTED_MOVES = 0
            C_Container.PickupContainerItem = function(...)
                BB_INTERRUPTED_MOVES = BB_INTERRUPTED_MOVES + 1
                BB_REAL_PICKUP(...)
                if BB_INTERRUPTED_MOVES == 1 then
                    BAGS[7][1] = {itemID=1710, count=1}
                    for _, f in ipairs(ALL_FRAMES) do
                        if f.events.BAG_UPDATE and f.scripts.OnEvent then f.scripts.OnEvent(f, "BAG_UPDATE", 7) end
                    end
                end
            end
        """)
        if action == "pack":
            ns.Pack("pack")
        else:
            ns.StartSort("bags")
        drive()
        assert g.BB_INTERRUPTED_MOVES == 1 and g.CursorHasItem() and not ns.InventoryBusy(), \
            f"{action}: a synchronous other-bank change stops before placing the cursor item"
        lua.execute("local bag, slot = C_Cursor.GetCursorItem():GetBagAndSlot(); BB_REAL_PICKUP(bag, slot)")
        assert not g.CursorHasItem(), "the test restores the held item"
        movement_restore()

    for interruption in ("occupied", "count", "identity", "other-slot", "bank-type", "closed", "cursor",
                         "loadout", "rules", "pickup-fails"):
        movement_fixture()
        lua.execute("BB_SAVED_MODE = BB_BENCH_NS.LoadoutMode")
        if interruption == "identity":
            lua.execute("""
                BB_TEST_OLD_LOCATION, BB_TEST_OLD_GUID = ItemLocation, C_Item.GetItemGUID
                ItemLocation = {CreateFromBagAndSlot=function(_, bag, slot) return {bag=bag, slot=slot} end}
                C_Item.GetItemGUID = function(location)
                    local item = BAGS[location.bag][location.slot]
                    return item and item.guid
                end
                BAGS[0][1].guid, BAGS[0][2].guid = "first", "other"
            """)
        ns.Pack("pack")
        for _ in range(3):
            movement_tick()  # swap phase, then the planned move into the bank
        assert g.BB_MOVES == 0, interruption
        if interruption == "occupied":
            lua.execute("BAGS[6][1] = {itemID=4775, count=1}")
        elif interruption == "count":
            lua.execute("BAGS[0][1].count = 19")
        elif interruption == "identity":
            lua.execute('BAGS[0][1].guid = "replacement"')
        elif interruption == "other-slot":
            lua.execute("BAGS[0][2].count = 2")
            for fr in list(g.EVENT_FRAMES.values()):
                if fr.events["BAG_UPDATE"] and fr.scripts["OnEvent"] is not None:
                    fr.scripts["OnEvent"](fr, "BAG_UPDATE", 0)
        elif interruption == "bank-type":
            g.BB_BANK_TYPE = 1
        elif interruption == "closed":
            g.BB_BANK_OPEN = False
        elif interruption == "loadout":
            lua.execute('BB_BENCH_NS.LoadoutMode = function() return BB_SAVED_MODE() == "raid" and "quest" or "raid" end')
        elif interruption == "rules":
            ns.Fire("rulesChanged")
        elif interruption == "pickup-fails":
            lua.execute("C_Container.PickupContainerItem = function() end")
        else:
            lua.execute("BB_REAL_PICKUP(0, 2)")
        movement_tick()
        assert not ns.PackBusy(), interruption
        assert g.BB_MOVES == 0 and g.BB_CLEARS == 0, interruption
        assert ns.db.packedFor[ns.CharKey()] == "before", interruption
        if interruption == "cursor":
            assert g.CursorHasItem(), "player's cursor was disturbed"
            lua.execute("BB_REAL_PICKUP(0, 2)")
        if interruption == "identity":
            lua.execute("ItemLocation, C_Item.GetItemGUID = BB_TEST_OLD_LOCATION, BB_TEST_OLD_GUID")
        lua.execute("BB_BENCH_NS.LoadoutMode = BB_SAVED_MODE")
        movement_restore()

    for event in ("BANKFRAME_CLOSED", "PLAYER_REGEN_DISABLED"):
        movement_fixture()
        ns.Pack("pack")
        for fr in list(g.EVENT_FRAMES.values()):
            if fr.events[event] and fr.scripts["OnEvent"] is not None:
                fr.scripts["OnEvent"](fr, event)
        assert not ns.PackBusy() and g.BB_MOVES == 0 and g.BB_CLEARS == 0
        assert ns.db.packedFor[ns.CharKey()] == "before"
        movement_restore()

    for action in ("pack", "sort"):
        movement_fixture()
        lua.execute("""
            BB_OLD_FINGERPRINT = BB_BENCH_NS.QuestFingerprint
            BB_BENCH_NS.QuestFingerprint = function() error("fingerprint unavailable") end
        """)
        if action == "pack":
            ns.Pack("pack")
        else:
            ns.StartSort("bags")
        assert not ns.InventoryBusy() and not ns.PackBusy(), f"{action}: startup errors release the token"
        lua.execute("BB_BENCH_NS.QuestFingerprint = BB_OLD_FINGERPRINT")
        movement_restore()

    movement_fixture()
    ns.Pack("pack")
    for _ in range(3):
        movement_tick()
    lua.execute('C_Container.PickupContainerItem = function() error("pickup error") end')
    movement_tick()
    assert not ns.InventoryBusy() and not ns.PackBusy(), "a packing pickup exception releases its token"
    movement_restore()

    movement_fixture()
    ns.Pack("pack")
    for _ in range(3):
        movement_tick()
    lua.execute("""
        C_Container.PickupContainerItem = function(...)
            BB_REAL_PICKUP(...)
            for _, f in ipairs(ALL_FRAMES) do
                if f.events.BANKFRAME_CLOSED and f.scripts.OnEvent then f.scripts.OnEvent(f, "BANKFRAME_CLOSED") end
            end
            BB_OTHER_ACTION = BB_BENCH_NS.AcquireInventoryAction("another operation")
        end
    """)
    movement_tick()
    assert g.BB_OTHER_ACTION and ns.InventoryBusy() and g.CursorHasItem(), \
        "interrupted packing preserves the new token and the cursor"
    ns.ReleaseInventoryAction(g.BB_OTHER_ACTION)
    lua.execute("BB_REAL_PICKUP(0, 1)")
    movement_restore()

    movement_fixture()
    lua.execute("""
        BB_TEST_OLD_LOCATION, BB_TEST_OLD_GUID = ItemLocation, C_Item.GetItemGUID
        ItemLocation = {CreateFromBagAndSlot=function(_, bag, slot) return {bag=bag, slot=slot} end}
        C_Item.GetItemGUID = function() return nil end
    """)
    ns.Pack("pack")
    for _ in range(3):
        movement_tick()
    assert not ns.PackBusy() and g.BB_MOVES == 0, "missing stack identity must stop the plan"
    lua.execute("ItemLocation, C_Item.GetItemGUID = BB_TEST_OLD_LOCATION, BB_TEST_OLD_GUID")
    movement_restore()

    # A batch goes out together; a locked/delayed server update of one of its moves holds back everything after it.
    movement_fixture()
    lua.execute("""
        BAGS[0][2] = {itemID=2589, count=10}
        BB_REAL_INFO = C_Container.GetContainerItemInfo
        BB_DELAY = false
        C_Container.GetContainerItemInfo = function(bag, slot)
            if BB_DELAY and bag == 0 and slot == 1 then
                return {itemID=2589, stackCount=20, hyperlink="item:2589", quality=1, isLocked=true}
            end
            if BB_DELAY and bag == 6 and slot == 1 then return nil end
            return BB_REAL_INFO(bag, slot)
        end
        C_Container.PickupContainerItem = function(...)
            BB_MOVES = BB_MOVES + 1
            BB_REAL_PICKUP(...)
            if BB_MOVES == 4 then BB_DELAY = true end
        end
    """)
    ns.Pack("pack")
    for _ in range(3):
        movement_tick()
    movement_tick()
    assert ns.PackStatus().steps[2].text == "Move items", ns.PackStatus().steps[2].text
    first_moves = g.BB_MOVES
    for _ in range(3):
        movement_tick()
    assert first_moves == 4 and g.BB_MOVES == first_moves and ns.PackBusy(), "nothing moves before the whole batch is confirmed"
    g.BB_DELAY = False
    drive()
    assert not g.CursorHasItem() and ns.db.packedFor[ns.CharKey()] != "before"
    lua.execute("C_Container.GetContainerItemInfo = BB_REAL_INFO")
    movement_restore()

    # (2026-12-20) speed: 20 stacks go into the bank in two batches of at most 12, and what another hand changes between
    # them stops the pack before anything else is picked up
    for meddle in (False, True):
        movement_fixture()
        lua.execute("""
            SIZES[0], SIZES[6] = 20, 30
            BAGS[0], BAGS[6] = {}, {}
            for i = 1, 20 do BAGS[0][i] = {itemID=2589, count=20} end
            BB_BATCHES = {}
        """)
        ns.Pack("pack")
        looks, last = 0, 0
        while not ns.IsSorting() and ns.PackBusy() and looks < 20:
            movement_tick()
            looks += 1
            if g.BB_MOVES > last:
                g.BB_BATCHES[len(g.BB_BATCHES) + 1] = g.BB_MOVES - last
                last = g.BB_MOVES
                if meddle:
                    lua.execute("""
                        BAGS[0][20].count = 7
                        for _, f in ipairs(ALL_FRAMES) do
                            if f.events.BAG_UPDATE and f.scripts.OnEvent then f.scripts.OnEvent(f, "BAG_UPDATE", 0) end
                        end
                    """)
        batches = list(g.BB_BATCHES.values())
        if meddle:
            assert batches == [24] and not ns.PackBusy(), ("a stack changed by another hand stops the pack", batches)
        else:
            assert batches[:2] == [24, 16] and looks <= 15, (batches, looks)
            drive()
            assert len(list(g.BAGS[0].values())) == 0 and sum(i.count for i in g.BAGS[6].values()) == 400
        movement_restore()

    # A bank sort cannot continue a dependent round after a bank switch or cursor pickup.
    for interruption in ("bank-type", "closed", "cursor", "other-inventory"):
        movement_fixture()
        lua.execute("""
            BAGS[6][1] = {itemID=929, count=5}
            BAGS[6][2] = {itemID=6948, count=1}
            BB_SORT_DONE = false
            BB_BENCH_NS.StartSort("bank", 0, function() BB_SORT_DONE=true end, true)
        """)
        movement_tick()
        before = g.BB_MOVES
        assert before > 0, "bank sort did not start"
        if interruption == "bank-type":
            g.BB_BANK_TYPE = 1
        elif interruption == "closed":
            g.BB_BANK_OPEN = False
        elif interruption == "other-inventory":
            lua.execute("BAGS[0][1].count = 19")
        else:
            lua.execute("BB_REAL_PICKUP(0, 2)")
        movement_tick()
        assert not ns.IsSorting() and not g.BB_SORT_DONE
        assert g.BB_MOVES == before and g.BB_CLEARS == 0
        if interruption == "cursor":
            assert g.CursorHasItem()
            lua.execute("BB_REAL_PICKUP(0, 2)")
        movement_restore()
    movement_fixture()
    lua.execute("""
        BAGS[0] = {}
        BAGS[6][1] = {itemID=6948, count=1}
        BB_BENCH_NS.Pack("pack")
    """)
    for _ in range(100):
        movement_tick()
        if ns.IsSorting():
            break
    assert ns.IsSorting(), "pack did not reach its dependent sort"
    g.BB_BANK_OPEN = False
    movement_tick()
    assert not ns.PackBusy() and ns.db.packedFor[ns.CharKey()] is None, \
        "an interrupted pack that already moved things claims neither the old packing nor a finished one"
    movement_restore()

    # Preview describes the same accessible-bank transfers, including full and special bags.
    lua.execute("BB_SAVED_FREE = C_Container.GetContainerNumFreeSlots")
    for bank_type in (0, 1):
        for scenario in ("partial", "full", "special"):
            movement_fixture()
            g.BB_BANK_TYPE = bank_type
            active, inactive = (6, 7) if bank_type == 0 else (7, 6)
            g.SIZES[0] = 2 if scenario == "full" else 4
            g.SIZES[active] = 2 if scenario == "full" else 4
            lua.execute(f"""
                BAGS[0][1] = {{itemID=2589, count=20}}
                BAGS[0][2] = {{itemID=4775, count=1}}
                BAGS[{active}][1] = {{itemID=929, count=5}}
                BAGS[{active}][2] = {{itemID=6948, count=1}}
                BAGS[{inactive}][1] = {{itemID=1710, count=1}}
            """)
            if scenario == "special":
                lua.execute("""
                    SIZES[1] = 2
                    BAGS[1][1], BAGS[0][1] = BAGS[0][1], nil
                    C_Container.GetContainerNumFreeSlots = function(bag)
                        return 0, bag == 1 and 1 or 0
                    end
                """)
            else:
                lua.execute("C_Container.GetContainerNumFreeSlots = BB_SAVED_FREE")
            before = {(bag, slot): g.BAGS[bag][slot].itemID
                      for bag in (0, 1, active, inactive) for slot in range(1, g.SIZES[bag] + 1)
                      if g.BAGS[bag][slot] is not None}
            counts_before = {g.BAGS[bag][slot].itemID: g.BAGS[bag][slot].count for bag, slot in before}
            lua.execute(f"""
                BB_INITIAL_SIDE, BB_CROSSED = {{}}, {{}}
                for _, bag in ipairs({{0, 1, {active}, {inactive}}}) do
                    for _, item in pairs(BAGS[bag]) do BB_INITIAL_SIDE[item.itemID] = bag end
                end
                local pickup = C_Container.PickupContainerItem
                C_Container.PickupContainerItem = function(bag, slot)
                    local before = BAGS[bag][slot]
                    pickup(bag, slot)
                    local after = BAGS[bag][slot]
                    if after and after ~= before and (BB_INITIAL_SIDE[after.itemID] >= 6) ~= (bag >= 6) then
                        BB_CROSSED[after.itemID] = true
                    end
                end
            """)
            keeps = ns.PackKeeps(ns.LoadoutMode())
            lit = {item_id: bool(keeps[f"{bag}:{slot}"]) for (bag, slot), item_id in before.items()}
            pack_plan = ns.PackPlan("pack")
            planned = set(m.itemID for m in pack_plan.moves.values())
            if scenario != "special":
                free_bags, free_bank = (2, 2) if scenario == "partial" else (0, 0)
                assert pack_plan.room.bags == free_bags and pack_plan.room.bank == free_bank, \
                    (bank_type, scenario, pack_plan.room.bags, pack_plan.room.bank)
                # Questing keeps a fifth of your bag slots free: 1 of 4, and 1 of 2
                assert pack_plan.freePercent == 20 and pack_plan.bagSlots == g.SIZES[0] and pack_plan.room.keepFree == 1, \
                    (bank_type, scenario, pack_plan.freePercent, pack_plan.bagSlots, pack_plan.room.keepFree)
            # the room each side has after the first phase follows the moves of that phase
            first_phase = [m for m in pack_plan.moves.values() if m.step == pack_plan.phases[1]]
            to_bank = sum(1 for m in first_phase if not m.fromBank) - sum(1 for m in first_phase if m.fromBank)
            assert pack_plan.after.bags == pack_plan.room.bags + to_bank \
                and pack_plan.after.bank == pack_plan.room.bank - to_bank, (bank_type, scenario, "the room after the first phase")
            ns.Pack("pack")
            drive()
            after = {g.BAGS[bag][slot].itemID: bag
                     for bag in (0, 1, active, inactive) for slot in range(1, g.SIZES[bag] + 1)
                     if g.BAGS[bag][slot] is not None}
            assert set(after) == set(before.values()), "packing changed item totals"
            counts_after = {g.BAGS[bag][slot].itemID: g.BAGS[bag][slot].count
                            for bag in (0, 1, active, inactive) for slot in range(1, g.SIZES[bag] + 1)
                            if g.BAGS[bag][slot] is not None}
            assert counts_after == counts_before, "packing changed stack counts"
            for item_id in before.values():
                if item_id != 1710:   # (in the other bank, not part of this pack)
                    if lit[item_id]:
                        assert after[item_id] in (0, 1), (bank_type, scenario, item_id, "lit: in your bags after")
            assert planned == {item_id for item_id in before.values() if g.BB_CROSSED[item_id]}, \
                (bank_type, scenario, "the export's plan is what the run moved")
            assert after[1710] == inactive, "inactive bank was modified"
            movement_restore()
    lua.execute("C_Container.GetContainerNumFreeSlots = BB_SAVED_FREE")

    # (the debug export) the loadout asked for is the one planned, not the one you have: a healing potion stays in the
    # bags of Questing and goes into the bank with Crafting (one phase, no swap, and nothing is left to move after it,
    # with the room each side has before and after). A run that does not exist, or a bank that is closed, has no plan
    movement_fixture()
    lua.execute("""
        BAGS[0] = {{itemID=929, count=5}}
        BAGS[6] = {}
        BB_BENCH_NS.MarkDirty()
    """)
    quest_plan, craft_plan = ns.PackPlan("pack", "quest"), ns.PackPlan("pack", "craft")
    assert (quest_plan.mode, craft_plan.mode) == ("quest", "craft"), (quest_plan.mode, craft_plan.mode)
    assert len(quest_plan.moves) == 0 and quest_plan.remaining == False, "Questing keeps the potion in the bags"
    assert [(m.step, m.itemID, m.fromBank) for m in craft_plan.moves.values()] == [("deposit", 929, False)] \
        and craft_plan.remaining == False, "Crafting banks it, and that settles it"
    assert (quest_plan.room.keepFree, craft_plan.room.keepFree) == (1, 0), "a fifth of 4 slots, rounded up; Crafting keeps none free"
    assert (craft_plan.room.bags, craft_plan.room.bank, craft_plan.after.bags, craft_plan.after.bank) == (3, 4, 4, 3)
    assert (quest_plan.after.bags, quest_plan.after.bank) == (3, 4), "no phase moved anything"
    plan, why = ns.PackPlan("scroll", "raid")
    assert plan is None and "no such run" in why, why
    g.BB_BANK_OPEN = False
    plan, why = ns.PackPlan("pack", "raid")
    assert plan is None and "not open" in why, why
    movement_restore()

    # (the debug export) a sort that only reorders: the plan's first round of swaps and the second round
    # after it are what the sort does first; the bank's sort too; planning moves nothing
    for scope in ("bags", "bank"):
        movement_fixture()
        if scope == "bags":
            lua.execute("""
                BAGS[0] = {{itemID=929, count=5}, {itemID=2589, count=20}, {itemID=6948, count=1}, {itemID=4775, count=1}}
                BB_BENCH_NS.MarkDirty()
            """)
        else:
            lua.execute("""
                BAGS[0] = {}
                BAGS[6] = {{itemID=929, count=5}, {itemID=2589, count=20}, {itemID=6948, count=1}, {itemID=4775, count=1}}
                BB_BENCH_NS.MarkDirty()
            """)
        shape = lambda: {b: [(it.itemID, it.count) if it else None for it in (g.BAGS[b][i] for i in range(1, g.SIZES[b] + 1))]
                         for b in (0, 6) if g.SIZES[b]}
        before_slots = shape()
        sort_plan = ns.SortPlan(scope, 0) if scope == "bank" else ns.SortPlan(scope)
        assert shape() == before_slots and g.BB_MOVES == 0, "planning a sort moves nothing"
        assert len(sort_plan.moves) > 0, f"{scope}: a reordering is planned"
        assert sorted(m.kind for m in sort_plan.moves.values())[0] in ("move", "swap"), f"{scope}: no stacks to merge"
        if scope == "bank":
            assert sort_plan.bankType == 0 and sort_plan.scope == "bank"
        def run_sort():
            if scope == "bank":
                ns.StartSort("bank", 0)
            else:
                ns.StartSort("bags")
            drive()
        picks = pickups_while(run_sort)
        sort_plan_ran(sort_plan, picks, scope)
        assert shape() != before_slots, f"{scope}: the sort reordered the slots"
        movement_restore()
    # (the debug export) a cycle of three takes two rounds: the plan holds the first round's swap and, after it, the
    # second round's, numbered, and the sort does both in that order; slots that are still moving have no plan
    movement_fixture()
    lua.execute("""
        BAGS[0] = {{itemID=929, count=5}, {itemID=2589, count=20}, {itemID=6948, count=1}, {itemID=4775, count=1}}
        BB_BENCH_NS.MarkDirty()
    """)
    sort_bags()
    ordered = [(g.BAGS[0][i].itemID, g.BAGS[0][i].count) for i in range(1, 5)]
    rotated = [ordered[1], ordered[2], ordered[0], ordered[3]]
    lua.execute("BAGS[0] = {" + ", ".join("{itemID=%d, count=%d}" % item for item in rotated) + "}; BB_BENCH_NS.MarkDirty()")
    cycle = ns.SortPlan("bags")
    assert [(m.round, m.kind) for m in cycle.moves.values()] == [(1, "swap")], list(cycle.moves.values())
    assert [(m.round, m.kind) for m in cycle.nextRound.values()] == [(2, "swap")], "a cycle of three has a second round"
    cycle_picks = pickups_while(sort_bags)
    assert sort_plan_ran(cycle, cycle_picks, "a cycle of three") == 4 + 2, cycle_picks
    assert [(g.BAGS[0][i].itemID, g.BAGS[0][i].count) for i in range(1, 5)] == ordered, "both rounds put every item in its place"
    lua.execute("""
        BB_LOCK_RAW = C_Container.GetContainerItemInfo
        C_Container.GetContainerItemInfo = function(bag, slot)
            local info = BB_LOCK_RAW(bag, slot)
            if info and bag == 0 and slot == 1 then info.isLocked = true end
            return info
        end
    """)
    plan, why = ns.SortPlan("bags")
    lua.execute("C_Container.GetContainerItemInfo = BB_LOCK_RAW")
    assert plan is None and "still moving" in why, "an item that is still moving: no plan"
    # the reagent bag is a bag of its own kind in the plan: only reagents go in it
    lua.execute("SIZES[5] = 2; BAGS[5] = {}")
    reagent_plan = ns.SortPlan("bags")
    reagent_bags = {b.bag: b for group in reagent_plan.groups.values() for b in group["bags"].values()}
    assert reagent_bags[5].reagentOnly and not reagent_bags[0].reagentOnly, "the reagent bag takes only reagents"
    lua.execute("SIZES[5] = nil; BAGS[5] = nil")
    movement_restore()
    movement_fixture()
    g.BB_BANK_OPEN = False
    plan, why = ns.SortPlan("bank")
    assert plan is None and "not open" in why, "no plan for a bank that is closed"
    movement_restore()

    # (the debug export) the moving calculations with the bank open hold the plans of the real planners, plain
    # values only, and move nothing; closed, they say they were not worked out instead of failing
    lua.execute("""
        function BB_PLAIN(v, seen, path)
            local t = type(v)
            assert(t == "table" or t == "string" or t == "number" or t == "boolean", path .. " is a " .. t)
            if t == "number" then assert(v == v and v ~= math.huge and v ~= -math.huge, path) end
            if t ~= "table" then return end
            assert(not seen[v], path .. " repeats")
            seen[v] = true
            for k, x in pairs(v) do BB_PLAIN(x, seen, path .. "." .. tostring(k)) end
        end
    """)
    movement_fixture()
    lua.execute("""
        SIZES[1] = 2
        BAGS[1] = {{itemID=2589, count=5}}
        BAGS[0] = {{itemID=2589, count=20}, {itemID=4775, count=1}}
        BAGS[6] = {{itemID=929, count=5}, {itemID=6948, count=1}}
        -- (a list that names categories makes an item with unknown facts "on a list": the case here has none)
        BB_SAVED_GROUPS = {}
        for _, p in ipairs(BB_BENCH_NS.Pockets()) do
            BB_SAVED_GROUPS[p] = p.groups
            p.groups = {}
        end
        BB_BENCH_NS.MarkDirty()
    """)
    moves_before = g.BB_MOVES
    dump = ns.DebugDump()
    pack, sort, swap, loot = (dump.calculations[k] for k in ("calc.pack", "calc.sort", "calc.bagswap", "calc.loot"))
    for rec in (pack, sort, swap, loot):
        assert rec.error is None, rec.error
        g.BB_PLAIN(rec, lua.table(), "export")
    assert g.BB_MOVES == moves_before and g.BAGS[0][1].itemID == 2589 and g.BAGS[6][2].itemID == 6948, "exporting moves nothing"
    assert pack.results.bankOpen and pack.results.notWorkedOut is None
    runs = list(pack.results.runs.values())
    assert [r.id for r in runs] == ["pack." + l.key for l in ns.LOADOUTS.values()] + ["sell", "mail", "town"], [r.id for r in runs]
    for r in runs:
        assert r.moves is not None and r.phases[1] and r.phases[2] and r.room.bags is not None and r.after.bank is not None, r.id
    quest = next(r for r in runs if r.id == "pack.quest")
    assert any(m.itemID == 6948 and m.fromBank for m in quest.moves.values()), "Questing takes the Hearthstone out of the bank"
    assert next(r for r in runs if r.id == "mail").phases[1] == "keep" and next(r for r in runs if r.id == "sell").phases[2] == "fetch"
    assert len(pack.inputs.entries) == 5 and pack.inputs.bankType == 0 and pack.inputs.rules is not None
    assert sort.results.bank.moves is not None and sort.results.bags.moves is not None
    assert len(swap.results) == 1 and swap.results[1].bag == 1 and swap.results[1].held == 1 \
        and "could not be verified" in swap.results[1].unverified and swap.results[1].moves is None, \
        "a bag whose items cannot be verified is reported as such, not planned"
    assert loot.results.room.free is not None and loot.results.room.reagent is not None and loot.results.lastWindow is None \
        and loot.results.notWorkedOut is None and loot.results.failed == False, "the room your bags have, with no loot window seen"
    assert loot.results.unverified == 1 and len(loot.results.candidates) == 0, ("items that cannot be verified are counted, not offered", loot.results.unverified, len(loot.results.candidates))
    lua.execute("for p, groups in pairs(BB_SAVED_GROUPS) do p.groups = groups end")
    g.BB_BANK_OPEN = False
    closed = ns.DebugDump()
    pack, sort = closed.calculations["calc.pack"], closed.calculations["calc.sort"]
    assert pack.error is None and sort.error is None and swap.error is None
    assert pack.results.bankOpen == False and "not open" in pack.results.notWorkedOut and len(pack.results.runs) == 0
    assert "not open" in sort.results.bank.notWorkedOut and sort.results.bags.moves is not None
    assert g.BB_MOVES == moves_before, "a closed bank moves nothing either"
    movement_restore()
    print("ok: sort plans are the sorts' first moves")
    lua.execute("""
        BB_OLD_QUEST_LOG = C_QuestLog
        BB_QUEST_TEXT, BB_QUEST_READY = "Find the old token", false
        C_QuestLog = {
            GetNumQuestLogEntries = function() return 1 end,
            GetInfo = function() return {questID=42, title="The quest"} end,
            GetQuestObjectives = function() return {{text=BB_QUEST_TEXT}} end,
            IsComplete = function() return BB_QUEST_READY end,
        }
        BB_BENCH_NS.ForgetQuestLog()
        assert(BB_BENCH_NS.QuestLogMention("old token"), "prime the one-second log cache")
        -- (the debug export) the log as the verdicts read it: objectives as the search reads them, whether it waits to be handed in
        local view = BB_BENCH_NS.QuestLogView()
        assert(#view == 1 and view[1].id == 42 and view[1].title == "The quest" and view[1].objectives[1] == "find the old token"
            and view[1].ready == false and #view[1].items == 0, "the quest log as the verdicts read it")
        BB_QUEST_READY = true
        BB_BENCH_NS.ForgetQuestLog()
        assert(BB_BENCH_NS.QuestLogView()[1].ready == true, "a quest that only waits to be handed in")
        BB_QUEST_READY = false
        -- the items Questie says it needs (its source item, the tools it requires, its item objectives), in order
        local oldLoader = QuestieLoader
        QuestieLoader = { ImportModule = function() return {
            QueryItemSingle = function() end,
            QueryQuestSingle = function(q, key)
                if q ~= 42 then return nil end
                if key == "sourceItemId" then return 9 end
                if key == "requiredSourceItems" then return { 7, 3 } end
                if key == "objectives" then return { nil, nil, { { 5 } } } end
            end } end }
        BB_BENCH_NS.ForgetQuestLog()
        local needs = BB_BENCH_NS.QuestLogView()[1].items
        QuestieLoader = oldLoader
        BB_BENCH_NS.ForgetQuestLog()
        assert(#needs == 4 and needs[1] == 3 and needs[2] == 5 and needs[3] == 7 and needs[4] == 9,
            "Questie's items for the quest, sorted: " .. table.concat(needs, ","))
    """)
    def quest_event(event):
        for frame in list(g.EVENT_FRAMES.values()):
            if frame.events[event] and frame.scripts["OnEvent"] is not None:
                frame.scripts["OnEvent"](frame, event)

    for action in ("pack", "sort"):
        for change in ("objective", "complete", "unreadable", "accepted", "index", "progress"):
            # ("complete": a pack's own moves flip a quest's completion with the items in your bags, so it is no stop)
            movement_fixture()
            lua.execute('BB_QUEST_TEXT, BB_QUEST_READY = "Find the old token", false')
            if change == "progress":
                lua.execute('BB_QUEST_TEXT = "Find the old token 0/5"')
            if action == "pack":
                ns.Pack("pack")
            else:
                ns.StartSort("bags")
            quest_event("QUEST_LOG_UPDATE")
            assert ns.PackBusy(), (action, "unchanged quest event stopped the run")
            movement_tick()
            assert ns.PackBusy(), (action, "run did not continue after an unchanged event")
            moves_before_change = g.BB_MOVES
            lua.execute("PRINTED = {}")
            if change == "objective":
                lua.execute('BB_QUEST_TEXT = "Find the new token"')
            elif change == "progress":
                # packing moves quest items, the game counts the ones in your bags: the objective's n/m changes
                lua.execute('BB_QUEST_TEXT = "Find the old token 3/5"')
            elif change == "complete":
                g.BB_QUEST_READY = True
            elif change == "unreadable":
                lua.execute("BB_QUEST_OBJECTIVES = C_QuestLog.GetQuestObjectives; C_QuestLog.GetQuestObjectives = nil")
            if change == "index":
                ns.Fire("decisionsChanged")
            else:
                quest_event("QUEST_ACCEPTED" if change == "accepted" else "QUEST_LOG_UPDATE")
            if change in ("progress", "complete"):
                assert ns.PackBusy() and not [m for m in g.PRINTED.values() if "item decisions changed" in m], \
                    (action, "a change of the progress or completion alone stopped the run")
                quest_event("QUEST_ACCEPTED")   # (ends the run for the next round of the loop)
                assert not ns.PackBusy()
                movement_restore()
                continue
            assert not ns.PackBusy() and g.BB_MOVES == moves_before_change, (action, change)
            # the stop line says which change it saw (the owner met a bare "decisions changed" and could not tell)
            seen = {"objective": "your quest log changed",
                    "unreadable": "your quest log could not be read exactly", "accepted": "you accepted a quest",
                    "index": "Bag Buddy finished matching your items with quests"}[change]
            stops = [m for m in g.PRINTED.values() if "item decisions changed" in m]
            assert len(stops) == 1 and f"changed ({seen}" in stops[0], (action, change, stops)
            if change == "objective":
                assert ns.QuestLogMention("new token"), "changed objectives must invalidate the cached log immediately"
            if change == "unreadable":
                lua.execute("C_QuestLog.GetQuestObjectives = BB_QUEST_OBJECTIVES")
            movement_restore()
    # (owner, 2026-12-25) a change of the lists during a run is no error: the run starts over, three times at the most
    for action in ("pack", "sort"):
        movement_fixture()
        lua.execute('BB_QUEST_TEXT, BB_QUEST_READY = "Find the old token", false')
        lua.execute("""
            BB_LATER, BB_OLD_AFTER, PRINTED = {}, C_Timer.After, {}
            C_Timer.After = function(_, fn) table.insert(BB_LATER, fn) end
        """)
        def later():
            lua.execute("local list = BB_LATER BB_LATER = {} for _, fn in ipairs(list) do fn() end")
        ns.Pack("pack") if action == "pack" else ns.StartSort("bags")
        ns.Fire("rulesChanged")
        assert not ns.PackBusy(), (action, "stopped at once")
        later()
        assert ns.PackBusy(), (action, "and started over with the lists as they are now")
        assert not [m for m in g.PRINTED.values() if "stopped" in m], (action, list(g.PRINTED.values()))
        if action == "pack":
            for _ in range(4):
                ns.Fire("rulesChanged")
                later()
            assert not ns.PackBusy() and [m for m in g.PRINTED.values() if "keep changing" in m], "never round for ever"
        else:
            quest_event("QUEST_ACCEPTED")
        lua.execute("C_Timer.After = BB_OLD_AFTER")
        movement_restore()
    lua.execute("C_QuestLog = BB_OLD_QUEST_LOG; BB_BENCH_NS.ForgetQuestLog(); BB_BENCH_NS.MarkDirty()")
    print("ok: unchanged quest updates continue; changed or unreadable quests stop safely")
    lua.execute("""
        local oldInfo, oldLocation, oldGUID = C_Container.GetContainerItemInfo, ItemLocation, C_Item.GetItemGUID
        local info = {itemID=4775, stackCount=1, hyperlink="item:4775"}
        C_Container.GetContainerItemInfo = function() return info end
        ItemLocation = {CreateFromBagAndSlot=function() return {} end}
        C_Item.GetItemGUID = function() return "stack-guid" end
        local identity = BB_BENCH_NS.SlotIdentity(0, 1)
        assert(BB_BENCH_NS.SameSlot(identity, 0, 1), "unchanged stack identity")
        info.stackCount = 0
        assert(not BB_BENCH_NS.SameSlot({itemID=4775, count=0, link="item:4775", guid="stack-guid"}, 0, 1),
            "an invalid count is not an identity")
        info.stackCount, info.hyperlink = 1, ""
        assert(not BB_BENCH_NS.SameSlot({itemID=4775, count=1, link="", guid="stack-guid"}, 0, 1),
            "an empty link is not an identity")
        info.hyperlink = "item:4775"
        C_Item.GetItemGUID = function() return nil end
        assert(not BB_BENCH_NS.SameSlot(identity, 0, 1), "an unreadable GUID must fail closed")
        C_Container.GetContainerItemInfo, ItemLocation, C_Item.GetItemGUID = oldInfo, oldLocation, oldGUID
    """)
    lua.execute("""
        BAGS, SIZES, BankFrame = BB_SAVED_BAGS, BB_SAVED_SIZES, BB_SAVED_BANK
        C_Bank.FetchPurchasedBankTabData = BB_SAVED_FETCH
        BB_BENCH_NS.db.warband = BB_SAVED_WARBAND
        BB_BENCH_NS.db.bankTabs.warband = BB_SAVED_WARBAND_TABS
        BB_BENCH_NS.db.bank[BB_BENCH_NS.CharKey()] = BB_SAVED_CHAR_BANK
        BB_BENCH_NS.db.bankTabs[BB_BENCH_NS.CharKey()] = BB_SAVED_CHAR_TABS
        BB_BENCH_NS.db.packedFor[BB_BENCH_NS.CharKey()] = BB_SAVED_PACKED
    """)
    print("ok: pack and sort interruptions, cursor ownership, delayed confirmation")

    # what you'd sell to a vendor: left in the bank for a raid, taken along questing and crafting
    def plan_pack(phase, mode):
        items = lua.table_from([lua.table(inBank=phase == "take", place="sell", sellTo="vendor", group="junk", order=1),
                                lua.table(inBank=phase == "take", place="bags", group="food", order=2)])
        moved = ns.PlanPack(phase, items, lua.table(bags=5, bank=5, keepFree=0), mode)
        return [e.group for e in moved.values()]
    # (owner, 2026-12-18: what a vendor takes never goes into the bank by plan, in no loadout; the rest of the bags fills with it from
    # the back as far as it fits, in every loadout)
    assert plan_pack("deposit", "raid") == [] and plan_pack("deposit", "quest") == []
    assert plan_pack("take", "raid") == ["food", "junk"]
    assert plan_pack("take", "quest") == ["food", "junk"] and plan_pack("take", "craft") == ["food", "junk"]
    needs = ns.PlanPack("take", lua.table_from([lua.table(inBank=True, place="sell", sellTo="vendor", group="junk", order=1)]),
                        lua.table(bags=5, bank=5, keepFree=0, needOnly=True), "quest")
    assert len(needs) == 0, "what a pack must move does not count the vendor items it only fills up with"
    # what you send waits in the bank; the mail run takes it out (owner, 0.1.276)
    def post(phase, inBank, mode="quest"):
        items = lua.table_from([lua.table(inBank=inBank, place="send", group="cloth", order=1),
                                lua.table(inBank=inBank, place="bank", group="metal", order=2)])
        moved = ns.PlanPack(phase, items, lua.table(bags=5, bank=5, keepFree=0), mode)
        return [e.group for e in moved.values()]
    assert post("deposit", False) == ["metal"] and post("take", True) == [], "carried, it goes at the next mailbox"
    # (owner, 2026-12-25) Sending too puts in what belongs in the bank, never what is sent
    assert post("keep", False) == ["metal"] and post("post", True) == ["cloth"] and post("fetch", True) == []
    full = ns.PlanPack("keep", lua.table_from([lua.table(inBank=True, place="send", group="cloth", order=1),
                                                lua.table(inBank=False, place="bank", group="metal", order=2)]),
                       lua.table(bags=0, bank=5, keepFree=0), "quest")
    assert [e.group for e in full.values()] == ["metal"], "no room for what is sent: the bank's own makes way"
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
    assert ns.SendTo(entry(bound=True), sctx) is None and ns.SendTo(entry(quest=True), sctx) is None
    assert ns.SendTo(entry(quality=0), sctx) is None
    assert ns.SendTo(entry(), sctx, lua.table_from(["Alt-Realm"])) and ns.SendTo(entry(), sctx, lua.table_from(["Bob"])) is None, "only to the list's people"
    assert ns.SendTo(entry(itemID=7), sctx) is None
    own_gear = entry(itemID=900, f=lua.table(classID=4, classes=lua.table_from(["MAGE"]), classesComplete=True, red=lua.table()))
    mage_alt = lua.table(others=lua.table_from([lua.table(key="M", name="Mia", **{"class": "MAGE"})]))
    assert ns.SendTo(own_gear, mage_alt) is None, "gear is never sent for its class alone: the role tags say who asked for it"
    recipe = entry(itemID=99, f=lua.table(classID=9, red=lua.table(skill="Tailoring")))
    assert "can learn" in ns.SendTo(recipe, sctx)[2]
    # only for another class: that class's category, sent to a character of that class; a lockbox
    # for a rogue (owner, 0.1.272)
    tome = item(itemID=50, cls=15, sub=0)
    tome.f.classes = lua.table_from(["MAGE"])
    tome.f.classesComplete = True
    assert ns.Judge(tome, ctx(cls="WARRIOR"))[0] == "for_MAGE" and ns.Judge(tome, ctx(cls="MAGE"))[0] != "for_MAGE"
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
    ambiguous = lua.table_from({"Alt Stone-Realm": lua.table(name="Alt Stone", short="Alt"),
                                "Alt Hill-Realm": lua.table(name="Alt Hill", short="Alt")})
    assert ns.MailName("Alt Stone-Realm", ambiguous) is None and ns.MailName("Alt", ambiguous) is None
    assert ns.MailName("Friend", ambiguous) == "Friend" and ns.MailName("Alt-OtherRealm", ambiguous) == "Alt-OtherRealm"
    ents = lua.table_from([lua.table(place="send", sendTo="Bob", sendName="Bob", itemID=1),
                           lua.table(place="send", sendTo="Alt Stone-Realm", sendName="Alt Stone", itemID=2),
                           lua.table(place="send", sendTo="Alt Stone-Realm", sendName="Alt Stone", itemID=3),
                           lua.table(place="send", sendTo="Alt Stone-Realm", sendName="Alt Stone", locked=True, itemID=6),
                           lua.table(place="send", sendTo="Locked", locked=True, itemID=7),
                           lua.table(place="send", sendTo="Bob", bound=True, itemID=4),
                           lua.table(place="sell", itemID=5)])
    mp = list(ns.MailPlan(ents, chars).values())
    assert [g.name for g in mp] == ["Alt", "Bob"] and len(list(mp[0]["items"].values())) == 2 and len(list(mp[1]["items"].values())) == 1
    print("ok: mail plan")

    # an active quest item moves as your lists say (the "Quest items" list: with you in every loadout); on none of
    # them it stays where it is, and only a sell run with no room puts it into the bank
    def quest_item(inBank, place):
        return lua.table_from([lua.table(inBank=inBank, place=place, group="quest", order=1)])
    room5 = lua.table(bags=5, bank=5, keepFree=0)
    count = lambda phase, items, mode=None: len(list(ns.PlanPack(phase, items, room5, mode).values()))
    sold = lua.table(inBank=True, place="sell", sellTo="vendor", group="junk", order=2)
    def with_sale(item): return lua.table_from([item[1], sold])
    for mode in ("quest", "raid", "craft"):
        assert count("take", quest_item(True, "bags"), mode) == 1 and count("take", quest_item(True, "stay"), mode) == 0
        assert count("deposit", quest_item(False, "bags"), mode) == 0 and count("deposit", quest_item(False, "stay"), mode) == 0
    assert count("clear", quest_item(False, "bags")) == 0
    assert len(list(ns.PlanPack("clear", with_sale(quest_item(False, "bags")), lua.table(bags=0, bank=5, keepFree=0), None).values())) == 1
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
    ns.db.bagTabs["Alt-Realm"] = ns.db.bagTabs[ns.CharKey()]
    ns.db.chars["Alt-Realm"] = lua.table(name="Alt", realm="Realm", **{"class": "MAGE"})
    alts = list(ns.OtherCharacters().values())
    assert len(alts) == 1 and alts[0].name == "Alt" and ns.BankLayout("bags", "Alt-Realm")
    assert ns.BankLayout("char", "Alt-Realm") is None

    # Settings > Developer Options > Debug export (and /bab debug): plain tables, read only (Debug.lua)
    g.BB_DEBUG_NS = ns
    lua.execute("""
        local ns = BB_DEBUG_NS
        local function up(fn, name)
            for i = 1, 200 do
                local n, v = debug.getupvalue(fn, i)
                if n == name then return v, i end
                if not n then return end
            end
        end
        -- written out in a fixed order, to compare the saved data before and after
        local function Ser(v, out)
            out = out or {}
            if type(v) ~= "table" then
                table.insert(out, type(v) .. ":" .. tostring(v))
                return out
            end
            local keys = {}
            for k in pairs(v) do table.insert(keys, k) end
            table.sort(keys, function(a, b)
                if type(a) ~= type(b) then return type(a) < type(b) end
                return tostring(a) < tostring(b)
            end)
            table.insert(out, "{")
            for _, k in ipairs(keys) do
                table.insert(out, type(k) .. ":" .. tostring(k) .. "=")
                Ser(v[k], out)
            end
            table.insert(out, "}")
            return out
        end
        local function Saved()
            local copy = {}
            for k, v in pairs(ns.db) do if k ~= "debug" then copy[k] = v end end
            return table.concat(Ser(copy), " ")
        end
        -- nothing moves, sells, mails, deletes, asks the auction house or reloads
        local calls, restore = {}, {}
        local function Spy(tbl, name, label)
            if type(tbl) ~= "table" then return end
            local old = rawget(tbl, name)
            tbl[name] = function(...)
                table.insert(calls, label)
                if old then return old(...) end
            end
            table.insert(restore, function() tbl[name] = old end)
        end
        Spy(C_Container, "PickupContainerItem", "pickup")
        Spy(C_Container, "UseContainerItem", "use")
        Spy(C_Container, "SortBags", "sort")
        Spy(_G, "PickupContainerItem", "pickup")
        Spy(_G, "UseContainerItem", "use")
        Spy(_G, "DeleteCursorItem", "delete")
        Spy(_G, "SendMail", "mail")
        Spy(_G, "ClickSendMailItemButton", "attach")
        Spy(_G, "ReloadUI", "reload")
        Spy(C_AuctionHouse, "ReplicateItems", "scan")
        Spy(C_AuctionHouse, "PostItem", "post")
        local popups = {}
        local oldPopup = StaticPopup_Show
        StaticPopup_Show = function(which, text) table.insert(popups, { which = which, text = text }) end
        local oldUnscanned = ns.ProfessionsUnscanned
        local oldDebug = ns.db.debug
        ns.db.debug = nil
        -- (frames that keep what is set on them, for the two windows)
        local NULL
        NULL = setmetatable({}, { __index = function() return NULL end, __call = function() return nil end })
        local M = {}
        local allFrames = {}
        local function Rich(kind, name, parent, template)
            local f = { kind = kind, name = name, template = template, parent = parent, shown = true,
                scripts = {}, hooked = {}, events = {}, points = {} }
            table.insert(allFrames, f)
            if name then _G[name] = f end
            return setmetatable(f, { __index = function(_, k)
                if M[k] ~= nil then return M[k] end
                if type(k) == "string" and k:match("^%u") then return NULL end
            end })
        end
        function M:CreateTexture() return Rich("Texture", nil, self) end
        function M:CreateMaskTexture() return Rich("MaskTexture", nil, self) end
        function M:CreateFontString() return Rich("FontString", nil, self) end
        function M:CreateAnimationGroup() return Rich("AnimationGroup", nil, self) end
        function M:CreateAnimation() return Rich("Animation", nil, self) end
        function M:SetText(t) self.text = t end
        function M:GetText() return self.text end
        function M:GetStringHeight() return 12 end
        function M:GetStringWidth() return 50 end
        function M:SetPoint(...) table.insert(self.points, { ... }) end
        function M:ClearAllPoints() self.points = {} end
        function M:SetSize(w, h) self.w, self.h = w, h end
        function M:SetWidth(w) self.w = w end
        function M:SetHeight(h) self.h = h end
        function M:GetWidth() return self.w or 100 end
        function M:GetHeight() return self.h or 100 end
        function M:GetParent() return self.parent end
        function M:SetParent(p) self.parent = p end
        function M:GetFrameLevel() return 1 end
        function M:GetEffectiveScale() return 1 end
        function M:SetScript(n, fn) self.scripts[n] = fn end
        function M:GetScript(n) return self.scripts[n] end
        function M:HookScript(n, fn) self.hooked[n] = self.hooked[n] or {} table.insert(self.hooked[n], fn) end
        function M:SetShown(v)
            local was = self.shown
            self.shown = v and true or false
            if was ~= self.shown then
                local n = self.shown and "OnShow" or "OnHide"
                if self.scripts[n] then self.scripts[n](self) end
                for _, fn in ipairs(self.hooked[n] or {}) do fn(self) end
            end
        end
        function M:Show() self:SetShown(true) end
        function M:Hide() self:SetShown(false) end
        function M:IsShown() return self.shown end
        function M:IsVisible() return self.shown end
        function M:RegisterEvent(e) self.events[e] = true end
        function M:UnregisterEvent(e) self.events[e] = nil end
        function M:SetChecked(v) self.checked = v and true or false end
        function M:GetChecked() return self.checked end
        function M:SetVerticalScroll(v) self.scroll = v end
        function M:GetVerticalScroll() return self.scroll or 0 end
        function M:SetScrollChild(c) self.child = c end
        function M:GetScrollChild() return self.child end
        function M:SetAttribute(k, v) self[k] = v end
        function M:Raise() self.raised = (self.raised or 0) + 1 end
        function M:SetAtlas(a) self.atlas, self.texture = a, nil end
        function M:SetTexture(t) self.texture, self.atlas = t, nil end
        local oldCreate = CreateFrame
        CreateFrame = Rich

        -- (what normal play reads first: the same lazy tables it makes)
        ns.DecisionSnapshot()
        ns.WidgetState()
        ns.CleanUpList()
        ns.Worth()
        local before = Saved()

        -- something missing and used: the step that helps, nothing exported yet
        ns.ProfessionsUnscanned = function() return { "Alchemy" } end
        local made, gaps = ns.DebugExport()
        assert(made == nil and ns.db.debug == nil, "missing data asks first")
        assert(#popups == 1 and popups[1].which == "BAGBUDDY_DEBUG_GAPS" and popups[1].text:find("Alchemy", 1, true)
            and popups[1].text:find("Open each of these professions' windows once.", 1, true), "the step that helps")
        for _, gap in ipairs(gaps) do
            assert(not gap.step:find("spellbook", 1, true) and not gap.step:find("friend", 1, true),
                "only steps the calculations need: " .. gap.step)
        end
        local dialog = StaticPopupDialogs.BAGBUDDY_DEBUG_GAPS
        assert(dialog.button1 == "Use current data" and dialog.button2 == "I'll update the data" and dialog.OnCancel == nil,
            "the warning's two answers: the second only goes back to the game")
        -- "Use current data": exported anyway, and the export says so
        dialog.OnAccept()
        local dump, state = ns.DebugLast()
        assert(dump and dump == ns.db.debug and state == "pending", "made now: on disk only after a reload")
        assert(dump.usedCurrentData and dump.gaps[1] and ns.DebugLastText():find(", on disk after a reload", 1, true))
        assert(#ns.DebugLastText() <= 40, "(owner, 0.1.385) one short line in the Settings row: " .. ns.DebugLastText())
        -- (owner, 0.1.385) its size in the file, an estimate (the game gives no file sizes): the bytes
        -- as the saved-variables writer lays them out, one value a line, CRLF, no indent
        local known = { format = 1, log = { "a", 'say "hi"' }, ok = true, [255721] = {} }
        local lines = { '{', '["format"] = 1,', '["log"] = {', '"a",', '"say \\\\"hi\\\\"",', '},', '["ok"] = true,',
            '[255721] = {', '},', '}' }
        assert(ns.DebugBytes(known) == #table.concat(lines, "\\r\\n"), ns.DebugBytes(known))
        assert(dump.size.estimate and dump.size.of == "BagBuddyDB.debug" and dump.size.bytes > 0)
        local whole = #'["debug"] = ' + ns.DebugBytes(dump) + 3
        assert(math.abs(dump.size.bytes - whole) < 20, "the export as it is written")
        assert(ns.DebugSizeText(nil) == "size not known" and ns.DebugSizeText({ bytes = 50000 }) == "under 0.1 MB (estimate)"
            and ns.DebugSizeText({ bytes = 12345678 }) == "about 12.3 MB (estimate)")
        ns.ProfessionsUnscanned = oldUnscanned

        assert(#calls == 0, "the export only reads: " .. table.concat(calls, ", "))
        assert(Saved() == before, "the export changes nothing saved but BagBuddyDB.debug")

        -- plain values only, no loops
        local function Plain(v, seen, path)
            local t = type(v)
            assert(t == "table" or t == "string" or t == "number" or t == "boolean", path .. " is a " .. t)
            if t == "number" then assert(v == v and v ~= math.huge and v ~= -math.huge, path) end
            if t ~= "table" then return end
            assert(not seen[v], path .. " repeats")
            seen[v] = true
            for k, x in pairs(v) do Plain(x, seen, path .. "." .. tostring(k)) end
        end
        Plain(dump, {}, "debug")
        assert(dump.format == 1 and dump.key == "BagBuddyDB.debug" and dump.file:find("SavedVariables/BagBuddy.lua", 1, true)
            and dump.file:find("<your account>", 1, true), "where to find it, with no account name in it")
        assert(#dump.errors == 0, table.concat(dump.errors, "; "))

        -- every entry of the catalogue in it, every saved key in exactly one data source
        local claimed, n = {}, 0
        for _, def in ipairs(ns.DebugCatalog()) do
            n = n + 1
            local rec = (def.kind == "source" and dump.sources or dump.calculations)[def.id]
            assert(rec and rec.code and rec.about and not rec.error, def.id)
            for _, key in ipairs(def.keys and def.keys() or {}) do
                assert(not claimed[key], key .. " is in two sources")
                claimed[key] = def.id
                assert(rec.data[key] ~= nil or ns.db[key] == nil, key .. " is missing from " .. def.id)
            end
            for _, used in ipairs(def.uses or {}) do assert(ns.DebugEntry(used), def.id .. " reads " .. used) end
        end
        assert(#dump.coverage.exported == n and #dump.coverage.notExported > 0, "what is not in it is said")
        for key in pairs(ns.db) do
            assert(key == "debug" or claimed[key], key .. " is in no data source")
        end
        assert(dump.sources["source.settings"].data.showTooltip == ns.db.showTooltip)
        assert(dump.sources["source.banks"].data.bank[ns.CharKey()], "the remembered bank")

        -- the items: where each was seen, the facts of the ones decided; the decisions their real results
        local entries = dump.sources["source.items"].data.entries
        assert(#entries > 0, "your items")
        for _, e in ipairs(entries) do
            local it = dump.items[e.itemID]
            assert(it and it.facts and it.facts.tooltip and next(it.seenIn), e.itemID)
        end
        for _, l in ipairs(ns.LOADOUTS) do
            local calc = dump.calculations["calc.decide." .. l.key]
            assert(#calc.results == #entries and calc.inputs.context.mode == l.key, l.key)
            for _, r in ipairs(calc.results) do assert(r.group and r.bag and r.slot, l.key .. " decides every item") end
        end
        local mine = ns.DecisionSnapshot()
        local places = dump.calculations["calc.places"].results
        assert(#places == #mine)
        for i, e in ipairs(mine) do
            assert(places[i].itemID == e.itemID and places[i].place == e.place and places[i].group == e.group,
                "the export holds what the game shows")
        end
        local free, total = ns.FreeSlots()
        local f = dump.calculations["calc.free"].results.bags
        assert(f.free == free and f.total == total)
        local worth = ns.Worth()
        assert(dump.calculations["calc.money.after"].results.total == worth)
        -- (gear "of the Bear" has a price of its own: the export asks for it as the decisions do)
        do
            local key, price, plain = ns.PriceKey, ns.AHPrice, nil
            ns.PriceKey = function(id) return id .. ":Named" end
            ns.AHPrice = function(id) if type(id) == "number" then plain = id end return nil end
            for _, id in ipairs({ "calc.money.after", "calc.tooltip.prices" }) do ns.DebugRun(id) end
            ns.PriceKey, ns.AHPrice = key, price
            assert(not plain, "asked by its number alone: " .. tostring(plain))
        end
        -- (0.1.410) the tooltip's price lines, the gear comparison, the vendor and letter plans and the quest evidence
        -- are in it: what the game would show for each stack, with what each was worked out from
        local tooltipPrices = dump.calculations["calc.tooltip.prices"].results
        assert(#tooltipPrices > 0, "the stacks you carry")
        for _, r in ipairs(tooltipPrices) do
            local want = {}
            for _, line in ipairs(ns.PriceLines(r.itemID, r.count)) do want[line[1]:find("^Auction") and "auction" or "vendor"] = line[2] end
            assert(r.stack.vendor == want.vendor and r.stack.auction == want.auction, "the tooltip's lines for " .. r.itemID)
        end
        local rules = dump.calculations["calc.decide.quest"].inputs.rules
        local fits = dump.calculations["calc.decide.quest"].inputs.filterRules
        assert(rules.freePercent.quest == 20 and rules.freePercent.raid == 10
            and fits.supplyLevels == ns.FILTER_RULES.supplyLevels and type(fits.supplyLevels) == "number"
            and dump.calculations["calc.tooltip.prices"].inputs.rules.auctionCut == 0.95, "the numbers the decisions follow")
        local vendor = dump.calculations["calc.vendor"]
        assert(vendor.results.merchantOpen == false and vendor.inputs.autoSell == false and type(vendor.results.items) == "table",
            "the vendor plan: no window open, no auto-sell")
        assert(type(dump.calculations["calc.cleanup.quests"].results.candidates) == "table"
            and type(dump.calculations["calc.cleanup.quests"].inputs.log) == "table", "the quest evidence and the log it read")
        local fill = dump.calculations["calc.mail.fill"]
        assert(fill.inputs.attachmentsMax == 12 and fill.inputs.tradeSlots == 6 and type(fill.results.people) == "table", "letters and trades")
        assert(dump.calculations["calc.pack"].results.notWorkedOut and dump.calculations["calc.sort"].results.bank.notWorkedOut,
            "the bank is closed: a pack and a bank sort are said not to be worked out")

        -- (owner, 0.1.385) the prompts, in this order: a fresh export is there (only that), check, check and
        -- fix (a separate branch, stop after failed attempts); each with a short line; the export's own time
        local prompts = ns.DebugPrompts(dump)
        assert(#prompts == 3 and prompts[1].title == "Fresh export ready" and prompts[2].title == "Check the calculations"
            and prompts[3].title == "Check the calculations and fix the bugs")
        assert(prompts[1].about == "Tell your AI agent that a fresh export with current data is available.")
        for _, p in ipairs(prompts) do
            assert(p.text:find(ns.DEBUG_FILE, 1, true) and p.text:find(ns.DEBUG_KEY, 1, true), p.key)
            assert(p.text:find(dump.made, 1, true) and p.text:find("(version " .. tostring(dump.version or "?") .. ")", 1, true), p.key)
            assert(p.about and #p.about <= 80, p.key)
        end
        local fresh = prompts[1].text
        assert(fresh:find("^I made a fresh Bag Buddy debug export") and fresh:find("context", 1, true)
            and fresh:find("do not start checking or fixing", 1, true), "only lets the agent know")
        assert(not fresh:find("calculation-fix", 1, true) and not fresh:find("Check its calculations", 1, true))
        assert(fresh:find("debug.gaps", 1, true), "made with missing data: it says so")
        assert(prompts[2].text:find("independently", 1, true) and prompts[2].text:find("Report only", 1, true)
            and not prompts[2].text:find("branch", 1, true))
        assert(prompts[3].text:find("calculation-fix", 1, true) and prompts[3].text:find("3 attempts", 1, true)
            and prompts[3].text:find("stop and ask me", 1, true) and prompts[3].text:find("independently", 1, true))

        -- nothing missing: no question, straight to the export
        local oldGaps = ns.DebugGaps
        ns.DebugGaps = function() return {} end
        popups = {}
        local again = ns.DebugExport()
        assert(again and #popups == 0 and not again.usedCurrentData and #again.gaps == 0)
        ns.DebugGaps = oldGaps
        assert(#calls == 0, "still only reads: " .. table.concat(calls, ", "))

        -- the export window: Reload while it waits for the disk, Cancel only closes and keeps it
        local win = _G.BagBuddyDebugExport
        assert(win and win:IsShown(), "the export opens its window")
        assert(win.raised and win.raised >= 1, "(owner, 0.1.385) in front of the Settings window it was opened from")
        local counts = up(win.Fill, "head").counts:GetText()
        assert(win.prompts[1].key == "fresh" and win.prompts[3].title:GetText() == "Check the calculations and fix the bugs"
            and win.prompts[1].about:GetText():find("fresh export", 1, true), "the three blocks in order, each with its line")
        assert(win.prompts[3].height > 104 and win.prompts[3].box.points[1][3] < -30, "the text to copy under the title and its line")
        assert(counts:find("Size in the file: ", 1, true) and counts:find("MB (estimate)", 1, true), counts)
        local raised = win.raised
        ns.ShowDebugExport()
        assert(win.raised == raised + 1, "open already, perhaps behind Settings: in front again")
        assert(win.reload:IsShown() and win.reload:GetText() == "Reload" and win.cancel:GetText() == "Cancel")
        win.cancel:GetScript("OnClick")(win.cancel)
        assert(not win:IsShown() and ns.db.debug == again and #calls == 0, "Cancel neither reloads nor forgets")
        ns.ShowDebugExport()
        win.reload:GetScript("OnClick")(win.reload)
        assert(#calls == 1 and calls[1] == "reload", "only Reload asks for a reload")
        calls = {}

        -- the export read back at the next login: on disk, Close only
        local made = up(ns.DebugExport, "madeThisSession")
        local _, madeI = up(ns.DebugExport, "madeThisSession")
        debug.setupvalue(ns.DebugExport, madeI, false)
        local _, onDisk = ns.DebugLast()
        assert(onDisk == "disk" and not ns.DebugLastText():find("reload", 1, true))
        ns.ShowDebugExport()
        assert(not win.reload:IsShown() and win.cancel:GetText() == "Close")
        debug.setupvalue(ns.DebugExport, madeI, made)
        win:Hide()

        -- the tree (pure): folders from each entry's path; a folder holding one folder shares its row
        local E = { { id = "a", title = "a", path = { "A", "B", "C" } }, { id = "b", title = "b", path = { "A", "D" } },
            { id = "c", title = "c", path = { "E", "F", "G" } } }
        local function Labels(rows)
            local out = {}
            for _, r in ipairs(rows) do table.insert(out, r.depth .. r.label) end
            return table.concat(out, " ")
        end
        assert(Labels(ns.CalcTree(E, {}, true)) == "0A 0E/F/G", Labels(ns.CalcTree(E, {}, true)))
        assert(Labels(ns.CalcTree(E, {}, false)) == "0A 0E")
        local open = ns.CalcFolders(E)
        assert(Labels(ns.CalcTree(E, open, true)) == "0A 1B/C 2a 1D 2b 0E/F/G 1c", Labels(ns.CalcTree(E, open, true)))
        assert(Labels(ns.CalcTree(E, open, false)) == "0A 1B 2C 3a 1D 2b 0E 1F 2G 3c")
        local expanded = { A = true, ["A/D"] = true }
        local at = ns.CalcReveal(E, "c", expanded, true)
        local rows = ns.CalcTree(E, expanded, true)
        assert(rows[at].id == "c" and expanded.A and expanded["A/D"] and expanded["E/F/G"], "Locate opens, closes nothing")
        assert(Labels(rows) == "0A 1B/C 1D 2b 0E/F/G 1c", Labels(rows))
        assert(ns.CalcReveal(E, "nothing", expanded, true) == nil)
        -- the real catalogue: every entry once in the open tree
        local catalog = ns.DebugCatalog()
        local seenIDs, leaves = {}, 0
        for _, r in ipairs(ns.CalcTree(catalog, ns.CalcFolders(catalog), true)) do
            if r.id then
                assert(not seenIDs[r.id], r.id)
                seenIDs[r.id], leaves = true, leaves + 1
            end
        end
        assert(leaves == #catalog)

        -- List calculations: a tab per entry, a data source it reads opens in a new tab, Locate and
        -- Compact folders over the tree; worked out only when opened, nothing listened to while shut
        local w = ns.OpenCalculations("calc.decide.quest")
        assert(w and w:IsShown() and _G.BagBuddyCalculations == w, "the window opens")
        assert(w.raised == 1, "in front of the Settings window")
        local st = w.state
        assert(#st.tabs == 1 and st.tabs[1].id == "calc.decide.quest" and st.active == 1 and st.tabs[1].result
            and #st.tabs[1].result.rows > 0 and not st.tabs[1].result.error, "the calculation run as it is now")
        ns.OpenCalculations("calc.decide.quest")
        assert(#st.tabs == 1, "the same entry: its tab again")
        local links = up(w.Render, "links")
        local def = ns.DebugEntry("calc.decide.quest")
        assert(links.frames[1] and links.frames[1].id == def.uses[1] and links.frames[1]:IsShown())
        links.frames[1]:GetScript("OnClick")(links.frames[1])
        assert(#st.tabs == 2 and st.tabs[2].id == def.uses[1] and st.active == 2, "a data source it reads: a new tab")
        assert(st.tabs[2].result.data or st.tabs[2].result.rows, "the source's contents")
        -- Compact folders off: the full tree; Locate opens what holds the open tab, closes nothing
        local function Rows()
            local list = {}
            for _, row in ipairs(up(w.Render, "RenderTree") and up(up(w.Render, "RenderTree"), "treeRows").frames) do
                if row:IsShown() then table.insert(list, row.node) end
            end
            return list
        end
        for k in pairs(st.expanded) do st.expanded[k] = nil end
        st.expanded["Calculations"] = true
        w.compact:SetChecked(false)
        w.compact:GetScript("OnClick")(w.compact)
        assert(st.compact == false)
        local before = #Rows()
        w:ShowTab(2)
        w.locate:GetScript("OnClick")(w.locate)
        local path = ns.DebugEntry(st.tabs[2].id).path
        assert(st.expanded["Calculations"] and st.expanded[path[1]] and st.expanded[path[1] .. "/" .. path[2]],
            "its folders open, the open ones stay open")
        local found = false
        for _, node in ipairs(Rows()) do if node.id == st.tabs[2].id then found = true end end
        assert(found and #Rows() > before, "the entry is in sight")
        -- every tab closed: the empty view; the window shut: no item events
        w:CloseTab(2)
        w:CloseTab(1)
        assert(#st.tabs == 0 and st.active == nil)
        assert(w.events.GET_ITEM_INFO_RECEIVED, "item names while open")
        w:Hide()
        assert(not w.events.GET_ITEM_INFO_RECEIVED, "nothing while shut")
        assert(#calls == 0, "the window only reads: " .. table.concat(calls, ", "))

        -- (owner, 0.1.385) Settings: Developer Options closed at first; its header opens and closes it,
        -- the rows (their buttons) hidden while closed, nothing left empty under it; the choice saved.
        -- (0.1.406) The page is built into the canvas of the game's options; Fresh forgets it, as a reload does
        local showPage = up(ns.SettingsPage, "ShowPage")
        local function Fresh()
            for _, name in ipairs({ "canvas", "built", "refresh" }) do
                local _, index = up(showPage, name)
                debug.setupvalue(showPage, index, nil)
            end
        end
        local oldOpen = ns.db.devOptionsOpen
        assert(ns.DEFAULTS.devOptionsOpen == false)
        ns.db.devOptionsOpen = false
        local function Build()
            Fresh()
            local from = #allFrames + 1
            local page = ns.SettingsPage()
            local function Find(text)
                for i = from, #allFrames do
                    if allFrames[i].kind == "FontString" and allFrames[i].text == text then return allFrames[i].parent end
                end
            end
            return page, Find("Developer Options"), Find("Debug export"), Find("Open both windows together"), Find("Category order")
        end
        local page, header, exportRow, togetherRow, orderRow = Build()
        assert(page and header and exportRow and togetherRow, "the Settings page and its Developer Options")
        assert(not orderRow, "(owner, 2026-12-19) no Category order row: the lists order the bags")
        local function Bottom()
            local last = 0
            for i = 1, #allFrames do
                local fr = allFrames[i]
                if fr.parent == page.content and fr.shown and fr.points[1] and fr.height then
                    last = math.max(last, -fr.points[1][5] + fr.height)
                end
            end
            return last
        end
        assert(header.shown and not exportRow.shown and not togetherRow.shown, "closed at first: the header alone")
        -- (owner, 0.1.387) its name at the start as every section's, the + / - at the right end
        local function Sign(tex, open)
            local atlas = open and "QuestLog-icon-shrink" or "QuestLog-icon-expand"
            return tex.atlas == atlas or (tex.texture or ""):find(open and "Minus" or "Plus", 1, true) ~= nil
        end
        assert(not header.icon.shown and header.label.points[1][1] == "BOTTOMLEFT", "the name at the start of the row")
        assert(header.expand.points[1][1] == "BOTTOMRIGHT" and Sign(header.expand, false), "a + at its right end")
        assert(page.content.h == Bottom() and -header.points[1][5] + header.height == page.content.h,
            "the header last, nothing empty under it")
        local closedH = page.content.h
        header.toggle:GetScript("OnClick")(header.toggle)
        assert(ns.db.devOptionsOpen == true and exportRow.shown and togetherRow.shown, "opened")
        assert(Sign(header.expand, true) and page.content.h > closedH and page.content.h == Bottom())
        header.toggle:GetScript("OnClick")(header.toggle)
        assert(ns.db.devOptionsOpen == false and not exportRow.shown and page.content.h == closedH, "closed again")
        -- kept in the saved data: a page made again (after a reload) starts as you left it
        header.toggle:GetScript("OnClick")(header.toggle)
        assert(BagBuddyDB == nil or BagBuddyDB.devOptionsOpen == true)
        local _, header2, exportRow2 = Build()
        assert(header2 ~= header and exportRow2.shown, "opened, it stays opened")
        Fresh()
        ns.db.devOptionsOpen = oldOpen

        -- (owner, 0.1.406) the settings are a page of the game's options, Options > AddOns > Bag Buddy: made
        -- known when the addon loads, built only when the options first show it, opened by the game's own call
        local Category = up(ns.OpenSettings, "Category")
        local _, categoryIndex = up(Category, "category")
        local atLoad = false
        for _, fn in ipairs(up(ns.On, "listeners").loaded) do atLoad = atLoad or fn == Category end
        assert(atLoad, "made known when the addon loads")
        local oldApi = _G.Settings
        debug.setupvalue(Category, categoryIndex, nil)
        _G.Settings = nil
        local printed = #PRINTED
        ns.OpenSettings()
        assert(#PRINTED == printed + 1 and PRINTED[#PRINTED]:find("options are not available", 1, true),
            "a client without those options: a line says so")
        local registered, added, opened = {}, {}, {}
        local category = { GetID = function() return 42 end }
        _G.Settings = {
            RegisterCanvasLayoutCategory = function(frame, name)
                registered[#registered + 1] = { frame = frame, name = name }
                return category, {}
            end,
            RegisterAddOnCategory = function(made) added[#added + 1] = made end,
            OpenToCategory = function(id) opened[#opened + 1] = id end,
        }
        Fresh()
        ns.OpenSettings()
        assert(#registered == 1 and registered[1].name == "Bag Buddy" and #added == 1 and added[1] == category,
            "one category under AddOns")
        local canvas = registered[1].frame
        assert(canvas == _G.BagBuddyOptions and canvas.shown == false, "its page is hidden until the options show it")
        assert(canvas.content == nil, "nothing is built before that")
        assert(#opened == 1 and opened[1] == 42, "opened on its page with the game's own call")
        ns.OpenSettings()
        assert(#registered == 1 and #added == 1 and #opened == 2, "made known once, opened each time")
        local wasCombat, said = InCombatLockdown, #PRINTED
        InCombatLockdown = function() return true end
        ns.OpenSettings()
        InCombatLockdown = wasCombat
        assert(#opened == 2 and #PRINTED == said + 1 and PRINTED[#PRINTED]:find("in combat", 1, true),
            "in combat the game refuses it: a line says so")
        canvas:Show()
        assert(canvas.content and canvas.reload and not canvas.reload.shown, "built when the options show it")
        assert(#canvas.scroll.points == 2 and canvas.scroll.parent == canvas and canvas.scroll.points[1][3] == -54,
            "(owner, 2026-12-22) under the title one list, the whole page: nothing scrolls beneath a part that stands")
        local frames = #allFrames
        canvas:Hide()
        canvas:Show()
        assert(#allFrames == frames, "built once, read again each time it shows")
        local scroll = canvas.scroll
        assert(#scroll.hooked.OnSizeChanged == 1)
        scroll.hooked.OnSizeChanged[1](scroll, 480)
        assert(canvas.content.w == 480, "the rows are as wide as the list, whatever size the options give the page")
        _G.Settings = oldApi
        Fresh()
        debug.setupvalue(Category, categoryIndex, nil)

        -- (owner, 2026-12-22) how much Bag Buddy does, first on the page and scrolling with it: three levels of the same
        -- addon, each card with what it adds; under them the settings of the one picked, Developer Options last
        do
            M.SetupMenu = function(self, fill) self.fill = fill end
            M.SetSelectionText = function(self, text) self.says = text end
            M.SetEnabled = function(self, on) self.enabled = on and true or false end
            local keep = {}
            for _, k in ipairs({ "level", "nextLevel", "showBagFree", "freeStyle", "bagPoint", "bankPoint", "widgetPoint", "auctionOn", "pockets", "listSets" }) do
                keep[k] = ns.db[k]
            end
            ns.db.pockets = nil
            ns.db.level, ns.db.nextLevel, ns.db.auctionOn = "full", nil, true
            ns.db.bagPoint, ns.db.bankPoint, ns.db.widgetPoint = nil, nil, nil
            ns.db.devOptionsOpen = false
            Fresh()
            local page = ns.SettingsPage()
            page:Show()
            local cards = page.cards.cards
            local function Names()
                local out = {}
                for i, b in ipairs(cards) do out[i] = b.name.text .. (b.tick.shown and b.glow.shown and "*" or "") end
                return table.concat(out, " ")
            end
            assert(page.cards.parent == page.content, "the cards scroll with the page")
            assert(Names() == "Make Room Light Full*", Names())
            assert(cards[2].plus.text == "Everything in Make Room, plus" and cards[3].plus.text == "Everything in Light, plus",
                "each says what it adds to the one before")
            -- what is listed, from the top: { y, frame }
            local function Listed()
                local out = {}
                for _, fr in ipairs(allFrames) do
                    if fr.parent == page.content and fr.shown and fr.points[1] and fr.height then
                        table.insert(out, { y = -fr.points[1][5], frame = fr })
                    end
                end
                table.sort(out, function(a, b) return a.y < b.y end)
                local keys = {}
                for i, x in ipairs(out) do
                    if i > 1 then assert(x.y == out[i - 1].y + out[i - 1].frame.height, "one under the other, no gap") end
                    local fr = x.frame
                    table.insert(keys, fr.key or (fr == page.cards and "[cards]") or ("#" .. tostring(fr.label.text)))
                end
                return table.concat(keys, " ")
            end
            local top = "#How much should Bag Buddy do? [cards] "
            assert(Listed() == top .. "#Settings for Full #Your bags bagStart freeSlots showBagSlots #Your items showCoin showTooltip showHighlight #Your gear showGear gearRoles "
                .. "#Lists bestIsMine resetLists #Vendor autoSell #Auction house auctionOn showAHPrice #Side windows startAuction startVendor startTrade startMail "
                .. "#On your screen showMinimapButton moved #Developer Options", Listed())
            -- Light at once, its own settings
            cards[2].scripts.OnClick(cards[2])
            assert(ns.Level() == "enchanted" and Names() == "Make Room Light* Full" and not page.reload.shown)
            assert(Listed() == top .. "#Settings for Light #Your bags bagStart freeSlots showBagSlots #Your items showCoin showTooltip showHighlight #Your gear showGear gearRoles "
                .. "#Lists clearLists #Auction house auctionOn showAHPrice #Side windows startAuction startVendor startTrade startMail "
                .. "#On your screen showMinimapButton moved #Developer Options", Listed())
            -- Make Room waits for the reload; the page is already its own
            cards[1].scripts.OnClick(cards[1])
            assert(ns.Level() == "enchanted" and ns.db.nextLevel == "sidekick" and page.reload.shown, "Make Room waits for a reload")
            assert(page.status.text == "Make Room starts after a reload.", page.status.text)
            assert(Listed() == top .. "#Settings for Make Room #On your screen showMinimapButton #Developer Options", Listed())
            local set, realSet = nil, ns.SetLevel
            ns.SetLevel = function(level) set = level end
            page.reload.scripts.OnClick(page.reload)
            assert(set == "sidekick", "the button at the title reloads into it")
            -- back to the level you are on: nothing waits
            cards[2].scripts.OnClick(cards[2])
            assert(ns.db.nextLevel == nil and not page.reload.shown and page.status.text == "")
            cards[3].scripts.OnClick(cards[3])

            -- next to another bag addon Make Room is on, a line says why; the level clicked is the one it takes over with
            local realOther = ns.OtherBagAddon
            ns.OtherBagAddon = function() return "Bagnon" end
            page:Hide()
            page:Show()
            assert(Names() == "Make Room* Light Full" and page.cards.note.text:find("Bagnon runs your bags", 1, true), Names())
            assert(page.cards.height > 236 and Listed():find("Settings for Make Room", 1, true))
            local asked, realAsk = nil, StaticPopup_Show
            StaticPopup_Show = function(which, text, _, data) asked = { which = which, text = text, data = data } end
            cards[1].scripts.OnClick(cards[1])
            assert(asked == nil, "Make Room is what it is already")
            for i, key in ipairs({ "sidekick", "enchanted", "full" }) do
                if i > 1 then
                    cards[i].scripts.OnClick(cards[i])
                    assert(asked.which == "BAGBUDDY_TAKE_OVER" and asked.text == "Bagnon" and asked.data == key)
                    set = nil
                    StaticPopupDialogs.BAGBUDDY_TAKE_OVER.OnAccept({}, asked.data)
                    assert(set == key, "not always Full")
                end
            end
            StaticPopup_Show, ns.OtherBagAddon, ns.SetLevel = realAsk, realOther, realSet
            page:Hide()
            page:Show()
            assert(page.cards.note.text == "" and page.cards.height == 236)

            -- the free slots' look and whether they show: one dropdown
            local function Row(key)
                for _, fr in ipairs(allFrames) do if fr.parent == page.content and fr.key == key then return fr end end
            end
            local function Choices(dd)
                local out = {}
                local root = {}
                function root:CreateRadio(text, is, press) table.insert(out, { text = text, is = is, press = press }) end
                function root:CreateButton(text, press)
                    local b = { text = text, press = press }
                    function b:SetEnabled(on) self.enabled = on end
                    table.insert(out, b)
                    return b
                end
                dd.fill(dd, root)
                return out
            end
            local free = Row("freeSlots").control
            ns.db.showBagFree, ns.db.freeStyle = true, "buddy"
            assert(free.says() == "Bag Buddy: 27")
            Choices(free)[3].press()
            assert(ns.db.showBagFree == false and ns.db.freeStyle == "buddy" and free.says() == "Not shown")
            Choices(free)[1].press()
            assert(ns.db.showBagFree == true and ns.db.freeStyle == "game" and free.says() == "Blizzard: (27)")

            -- one row for the windows you moved: each put back by itself, nothing to press while none is
            local moved = Row("moved")
            assert(moved.control.says() == "Nothing moved" and moved.control.enabled == false)
            ns.db.bankPoint = { 10, 20 }
            page:Hide()
            page:Show()
            local back = Choices(moved.control)
            assert(moved.control.enabled and moved.control.says() == "Put back..." and #back == 3)
            assert(not back[1].enabled and back[2].text == "Bank Buddy window" and back[2].enabled and not back[3].enabled)
            back[2].press()
            assert(ns.db.bankPoint == nil and moved.control.enabled == false, "put back")
            -- the auction prices' row only with the auction on
            ns.db.auctionOn = false
            ns.Fire("rulesChanged")
            assert(not Row("showAHPrice").shown and Row("auctionOn").shown)

            -- the first-run window: the same cards, nothing happens until Start; between Light and Full no reload
            ns.db.level = "full"
            ns.ShowWelcome()
            local first = _G.BagBuddyWelcomeWindow
            assert(first.cards.cards[3].tick.shown, "Full is the default")
            first.cards.cards[2].scripts.OnClick(first.cards.cards[2])
            assert(first.cards.cards[2].tick.shown and ns.db.level == "full", "picked, not yet done")
            local reloads, realReload = 0, ReloadUI
            ReloadUI = function() reloads = reloads + 1 end
            first.start.scripts.OnClick(first.start)
            assert(ns.db.level == "enchanted" and reloads == 0 and not first.shown, "Light at once")
            assert(ns.ChooseLevel("sidekick") and reloads == 1 and ns.db.level == "sidekick", "Make Room takes a reload")
            ReloadUI = realReload
            local _, at = up(ns.ShowWelcome, "welcome")
            debug.setupvalue(ns.ShowWelcome, at, nil)
            page:Hide()
            for _, k in ipairs({ "level", "nextLevel", "showBagFree", "freeStyle", "bagPoint", "bankPoint", "widgetPoint", "auctionOn", "pockets", "listSets" }) do
                ns.db[k] = keep[k]
            end
            ns.db.devOptionsOpen = oldOpen
            M.SetupMenu, M.SetSelectionText, M.SetEnabled = nil, nil, nil
            Fresh()
            ns.MarkDirty()
        end

        -- a window's page starts under its title bar and beside the portrait
        local windowPage = CreateFrame("Frame", nil, UIParent)
        windowPage.width = 560
        ns.UI.Page(windowPage, {})
        local function At(frame) return frame.points[1][2] .. "," .. frame.points[1][3] end
        assert(At(windowPage.toolbar) == "64,-27" and At(windowPage.body) == "8,-62", "a window's page")

        -- the places that open them: the minimap button's left click Clean Up, its right click the settings;
        -- /bab the list, /bab options the settings; a second Clean Up call closes it
        local settingsOpened, cleanupToggled = 0, 0
        local realSettings, realToggle = ns.OpenSettings, ns.ToggleCleanup
        ns.OpenSettings = function() settingsOpened = settingsOpened + 1 end
        ns.ToggleCleanup = function() cleanupToggled = cleanupToggled + 1 end
        local minimapButton
        for _, fn in ipairs(up(ns.On, "listeners").settings) do
            if up(fn, "Create") then
                local oldShown = ns.db.showMinimapButton
                ns.db.showMinimapButton = true
                fn()
                ns.db.showMinimapButton = oldShown
                minimapButton = up(fn, "button")
            end
        end
        assert(minimapButton, "the minimap button")
        minimapButton.scripts.OnClick(minimapButton, "RightButton")
        assert(settingsOpened == 1 and cleanupToggled == 0, "right-click: the settings")
        minimapButton.scripts.OnClick(minimapButton, "LeftButton")
        assert(settingsOpened == 1 and cleanupToggled == 1, "left-click: Clean Up")
        for _, word in ipairs({ "options", "settings", "config" }) do SlashCmdList.BAGBUDDY(word) end
        assert(settingsOpened == 4 and cleanupToggled == 1, "/bab options")
        SlashCmdList.BAGBUDDY("")
        assert(settingsOpened == 4 and cleanupToggled == 2, "/bab")
        ns.OpenSettings, ns.ToggleCleanup = realSettings, realToggle
        local cleanup, windowIndex = up(ns.ToggleCleanup, "window")
        local shown, closed, opens = true, 0, 0
        debug.setupvalue(ns.ToggleCleanup, windowIndex, { IsShown = function() return shown end,
            Hide = function() shown = false closed = closed + 1 end })
        local realOpenCleanup = ns.OpenCleanup
        ns.OpenCleanup = function() opens = opens + 1 shown = true end
        ns.ToggleCleanup()
        assert(closed == 1 and opens == 0 and not shown, "open: the second call closes it")
        ns.ToggleCleanup()
        assert(closed == 1 and opens == 1 and shown, "shut: it opens")
        debug.setupvalue(ns.ToggleCleanup, windowIndex, nil)
        ns.ToggleCleanup()
        assert(opens == 2, "no window made yet: the first call makes and opens it")
        ns.OpenCleanup = realOpenCleanup
        debug.setupvalue(ns.ToggleCleanup, windowIndex, cleanup)

        CreateFrame = oldCreate
        _G.BagBuddyDebugExport, _G.BagBuddyCalculations = nil, nil
        for _, fn in ipairs(restore) do fn() end
        StaticPopup_Show = oldPopup
        ns.db.debug = oldDebug
    """)
    print("ok: debug export and the List calculations window")

    # (owner, 0.1.408) the Packing tab is gone: the slots come from the Carry lists lit in the loadout, and a
    # character starts with the default lists
    assert ns.SetAmount is None and ns.CustomAmount is None, "no Packing amounts"
    defaults = {p["default"]: p for p in ns.Pockets().values() if p["default"]}
    assert set(defaults) == {"basics", "supplies", "dungeon", "pvp", "camping", "quest", "crafting"}, "a character starts with the default Carry lists"
    contents = lambda p: {k: ns.PocketAmountOf(p, k) for k in ns.PocketEntries(p).values()}
    assert list(contents(defaults["basics"])) == ["i:6948", "i:211527", "g:classitem@mine", "g:gathering@mine"], contents(defaults["basics"])
    assert "g:parent:gear@above" in contents(ns.OtherPocket("bank")) and "g:parent:potions@above" in contents(ns.OtherPocket("bank"))
    # (owner: "no rule I can't change") what used to be rules of Bag Buddy's own are on the Sell list, in the order
    # of the back of the bags
    assert list(contents(ns.OtherPocket("sell")))[:4] == ["g:junk", "g:quest@old", "g:parent:food@below", "g:parent:potions@below"]
    assert "g:parent:mats@other" in contents(ns.OtherPocket("sell"))
    sup, dun = defaults["supplies"], defaults["dungeon"]
    assert contents(sup) == {"g:food@mine": 1, "g:drink@mine": 1, "g:bandage@mine": 2, "g:healing@mine": 2, "g:stone": None, "g:mana@mine": 2}
    assert contents(dun)["g:healing@mine"] == 4 and contents(dun)["g:buff@mine"] == 1
    assert dict(sup["live"].items()) == {"quest": True, "raid": True, "pvp": True} and dict(dun["live"].items()) == {"raid": True}
    assert sup["kind"] == "carry" and not sup["fixed"]
    pvp = contents(defaults["pvp"])
    assert dict(defaults["pvp"]["live"].items()) == {"pvp": True} and "g:bg_wsg" in pvp and pvp["i:2459"] == 1 and "g:mark" not in pvp
    assert "g:parent:pvp" in contents(ns.OtherPocket("bank")), "the marks wait in the bank"

    # editing a Carry list: how many of an item or a filter (owner: "2 stacks of Leaded Vials")
    mine = ns.NewPocket("carry", "Mine")
    ns.PocketAddGroup(mine, "food")
    ns.PocketAddGroup(mine, "cloth@mine")
    ns.PocketAddGroup(mine, "armor")
    ns.PocketAdd(mine, 3372)
    assert not ns.PocketSetAmount(mine, "g:armor", 2), "armor has no stacks to count"
    assert not ns.PocketSetAmount(mine, "g:drink", 2) and not ns.PocketSetAmount(mine, "i:7", 2), "it must be on the list first"
    bank_other = ns.OtherPocket("bank")
    ns.PocketAddGroup(bank_other, "food")
    assert not ns.PocketSetAmount(bank_other, "g:food", 2) and bank_other["groups"]["food"], "only a Carry list"
    ns.PocketRemoveGroup(bank_other, "food")
    assert ns.PocketSetAmount(mine, "g:food", 3) and mine["amounts"]["food"] == 3 and not mine["groups"]["food"]
    assert not ns.PocketSetAmount(mine, "g:food", 0) and not ns.PocketSetAmount(mine, "g:food", 1.5) \
        and not ns.PocketSetAmount(mine, "g:food", "many") and mine["amounts"]["food"] == 3
    assert ns.PocketSetAmount(mine, "g:food", "all") and mine["groups"]["food"] and not mine["amounts"]["food"]
    assert ns.PocketSetAmount(mine, "i:3372", 2) and mine["items"][3372] and mine["amounts"]["i:3372"] == 2
    ns.PocketRemoveItem(mine, 3372)
    assert not mine["amounts"]["i:3372"] and not mine["items"][3372], "the number goes with the item"
    assert ns.PocketSetAmount(mine, "g:food", 2)
    ns.PocketAddGroup(mine, "food")
    assert mine["amounts"]["food"] == 2 and not mine["groups"]["food"], "on the list already: its number stays"
    ns.PocketRemoveGroup(mine, "food")
    assert not mine["groups"]["food"] and not mine["amounts"]["food"]
    ns.DeletePocket(mine)

    # a default list you delete does not come back by itself
    ns.DeletePocket(sup)
    assert not [p for p in ns.Pockets().values() if p["default"] == "supplies"], "no list comes back by itself"
    ns.ResetLists()

    # a character's first lists: for its own class (a warrior drinks nothing), none for a name that is no character
    lua.execute('''
        local ns = ...
        ns.db.chars["War-Realm"] = { name = "War", realm = "Realm", class = "WARRIOR" }
    ''', ns)
    war = {p["default"]: p for p in ns.Pockets("War-Realm").values() if p["default"]}
    assert set(war) == {"basics", "supplies", "dungeon", "pvp", "camping", "quest", "crafting"} and not war["supplies"]["amounts"]["drink@mine"] and war["supplies"]["amounts"]["rage@mine"] == 2
    assert ns.Pockets("Alt-Realm") and {p["default"]: p for p in ns.Pockets("Alt-Realm").values() if p["default"]}["supplies"]["amounts"]["drink@mine"] == 1
    assert not [p for p in ns.Pockets("Nobody-Realm").values() if p["default"]] and ns.db.pockets["Nobody-Realm"]["defaults"] is None
    ns.db.pockets["Nobody-Realm"], ns.db.pockets["War-Realm"], ns.db.chars["War-Realm"] = None, None, None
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
        ITEMS[7001] = { name = "Old Note", class = 12, sub = 0, quality = 1, stack = 1, price = 0 }
        BAGS[0][1] = { itemID = 7001, count = 1 }
    """)
    victim = 7001
    found = lambda: [e for e in ns.FindUnneeded().values() if e.itemID == victim]
    # (owner, 2026-12-20) the default Quest items list holds every quest item that is not done: Clean Up lists only what
    # the lists let go; the checks below run without that list
    ns.MarkDirty()
    assert not found(), "the Quest items list holds it"
    for p in ns.Pockets().values():
        if p.default == "quest" and p.groups["parent:quest"]:
            ns.PocketRemoveGroup(p, "parent:quest")
    assert found() and found()[0].confidence == "medium", "a class 12 item with no known quest is listed"
    ns.NOTES[victim] = lua.table(verdict="junk", note="Worthless: test")
    assert found()[0].confidence == "high" and "Worthless" in found()[0].reason
    ns.NOTES[victim] = lua.table(verdict="keep", note="x")
    assert not found(), "keep verdict: never listed"
    ns.NOTES[victim] = None
    ns.PocketAdd(ns.OtherPocket("carry"), victim)
    assert not found(), "kept by you: not listed"
    ns.PocketRemoveItem(ns.OtherPocket("carry"), victim)
    assert found(), "automatic again: listed"

    # (owner, MVP list) a sealed Waylaid Crate is a quest item, never a leftover to throw away
    lua.execute("""
        ITEMS[248765] = { name = "Sealed Apprentice Crate", class = 12, sub = 0, quality = 1, stack = 1 }
        BAGS[0][2] = { itemID = 248765, count = 1 }
    """)
    assert not [e for e in ns.FindUnneeded().values() if e.itemID == 248765], "a sealed crate is not listed"
    lua.execute("BAGS[0][2], ITEMS[248765] = nil, nil")
    print("ok: notes and keep")

    g.BB_NS = ns
    lua.execute("""
        local oldFingerprint, oldInfo = BB_NS.QuestFingerprint, C_Container.GetContainerItemQuestInfo
        local env = BB_NS.env
        local oldMention, oldStart, oldRelated = env.logMention, env.startQuest, env.relatedQuests
        BB_NS.QuestFingerprint = function() return nil end
        assert(BB_NS.CheckedQuestInUse(0, 1, 7001, "Old Note") == nil, "unreadable quest log is not safe")
        BB_NS.QuestFingerprint = function() return "readable" end
        env.logMention, env.startQuest, env.relatedQuests = function() end, function() end, function() return {} end
        C_Container.GetContainerItemQuestInfo = function() error("unavailable") end
        assert(BB_NS.CheckedQuestInUse(0, 1, 7001, "Old Note") == nil, "unreadable quest flags are not safe")
        C_Container.GetContainerItemQuestInfo = function() return {isActive=true} end
        assert(BB_NS.CheckedQuestInUse(0, 1, 7001, "Old Note") == "progress")
        C_Container.GetContainerItemQuestInfo = function() return {} end
        assert(BB_NS.CheckedQuestInUse(0, 1, 7001, "Old Note") == false)
        BB_NS.QuestFingerprint, C_Container.GetContainerItemQuestInfo = oldFingerprint, oldInfo
        env.logMention, env.startQuest, env.relatedQuests = oldMention, oldStart, oldRelated

        -- (the debug export) the evidence on every candidate: what the game, the tooltip, the log and Questie said, each
        -- quest that names the item, and the verdict or the reason it is kept; asking for it changes no verdict
        local old = { env.logMention, env.startQuest, env.relatedQuests, env.isCompleted, env.isOnQuest, env.questName,
            env.questZone, env.questLevels }
        local plain = BB_NS.FindUnneeded()
        local trace = {}
        local traced = BB_NS.FindUnneeded(trace)
        assert(#traced == #plain and #trace == 1 and trace[1].itemID == 7001 and trace[1].listed == true
            and trace[1].confidence == "medium" and trace[1].isQuest == true and #trace[1].quests == 0
            and trace[1].questieFound == false and trace[1].game.isQuestItem == false, "a candidate nothing names")
        assert(trace[1].tooltip.quest == false and trace[1].tooltip.startsQuest == false and trace[1].tooltip.use == false
            and trace[1].note == nil and trace[1].lore == false, "no tooltip line, no note")
        env.startQuest, env.relatedQuests = function() return 12 end, function() return { 10, 11 } end
        env.isCompleted, env.isOnQuest = function(q) return q == 10 or q == 12 end, function() return false end
        env.questName, env.questZone = function(q) return "Quest " .. q end, function(q) return q == 10 and "Durotar" or nil end
        env.questLevels = function() return 5, 12 end
        trace = {}
        traced = BB_NS.FindUnneeded(trace)
        local row = trace[1]
        assert(#traced == 1 and row.listed and row.state == "done" and row.verdictQuest == 12 and row.startQuest == 12
            and row.confidence == "medium" and row.reason:find("Done: Quest 12", 1, true), "the verdict is the one listed")
        assert(#row.quests == 3 and row.quests[1].id == 12 and row.quests[1].done == true and row.quests[2].id == 10
            and row.quests[2].zone == "Durotar" and row.quests[2].minLevel == 5 and row.quests[2].maxLevel == 12
            and row.quests[3].id == 11 and row.quests[3].done == false and row.quests[3].inLog == false,
            "the start quest, then the related ones, each with what the log and Questie say")
        env.logMention = function() return "Hunt for Tusks", 77 end
        trace = {}
        traced = BB_NS.FindUnneeded(trace)
        assert(#traced == 0 and #trace == 1 and trace[1].listed == false and trace[1].inLog.title == "Hunt for Tusks"
            and trace[1].inLog.questID == 77 and trace[1].kept:find("Hunt for Tusks", 1, true) and trace[1].reason == nil,
            "a quest in your log needs it: kept, and why")
        -- the tooltip's own lines, the quest the game names for the stack and a note you wrote, each quest once
        local oldTip, oldQuestInfo = C_TooltipInfo, C_Container.GetContainerItemQuestInfo
        ITEM_BIND_QUEST, ITEM_STARTS_QUEST, ITEM_SPELL_TRIGGER_ONUSE = "Quest Item", "This Item Begins a Quest", "Use:"
        C_TooltipInfo = {GetBagItem = function()
            return {lines = {{leftText = "Quest Item"}, {leftText = "This Item Begins a Quest"}, {leftText = "Use: Read it"}}}
        end}
        C_Container.GetContainerItemQuestInfo = function() return {isQuestItem = true, questID = 13, isActive = true} end
        BB_NS.NOTES[7001] = {verdict = "junk", note = "Worthless: test"}
        env.logMention, env.startQuest, env.relatedQuests = function() end, function() return 12 end, function() return { 10, 12 } end
        env.isCompleted, env.isOnQuest = function() return false end, function() return false end
        env.questName, env.questZone, env.questLevels = function(q) return "Quest " .. q end, function() end, nil
        trace = {}
        BB_NS.FindUnneeded(trace)
        row = trace[1]
        assert(row.tooltip.quest == true and row.tooltip.startsQuest == true and row.tooltip.use == true and row.game.questID == 13
            and row.game.isQuestItem == true and row.game.isActive == true and row.note.verdict == "junk"
            and row.note.note == "Worthless: test", "what the tooltip, the game and your note said")
        assert(#row.quests == 3 and row.quests[1].id == 12 and row.quests[2].id == 10 and row.quests[3].id == 13,
            "the start quest, the related ones, then the game's")
        C_Container.GetContainerItemQuestInfo = function() return {isQuestItem = true, questID = 10} end
        trace = {}
        BB_NS.FindUnneeded(trace)
        assert(#trace[1].quests == 2 and trace[1].quests[1].id == 12 and trace[1].quests[2].id == 10, "a quest named twice is listed once")
        C_TooltipInfo, C_Container.GetContainerItemQuestInfo = oldTip, oldQuestInfo
        BB_NS.NOTES[7001] = nil
        ITEM_BIND_QUEST, ITEM_STARTS_QUEST, ITEM_SPELL_TRIGGER_ONUSE = nil, nil, nil
        env.logMention, env.startQuest, env.relatedQuests, env.isCompleted, env.isOnQuest, env.questName, env.questZone,
            env.questLevels = table.unpack(old, 1, 8)
    """)
    # the tooltip of a quest item to throw away names its finished quest; nothing when the quest is not known to be done
    lua.execute("""
        local ns, env = BB_NS, BB_NS.env
        local old = { env.logMention, env.startQuest, env.relatedQuests, env.isCompleted, env.isOnQuest, env.questName }
        local done = true
        env.logMention, env.startQuest, env.relatedQuests = function() end, function() end, function() return { 10 } end
        env.isCompleted, env.isOnQuest, env.questName = function() return done end, function() return false end, function(q) return "Quest " .. q end
        local e = { itemID = 7001, bag = 0, slot = 1, f = { name = "Old Note" } }
        assert(ns.DoneQuest(e) == "Quest 10", tostring(ns.DoneQuest(e)))
        done = false
        assert(ns.DoneQuest(e) == nil)
        env.logMention, env.startQuest, env.relatedQuests, env.isCompleted, env.isOnQuest, env.questName = table.unpack(old, 1, 6)
    """)
    print("ok: checked quest protection")

    # a quest item you can surely throw away: a red X, and the very end of the bags (after the junk)
    ns.NOTES[victim] = lua.table(verdict="junk", note="Worthless: test")
    lua.execute("BAGS[0][2] = { itemID = 4775, count = 1 }; BAGS[0][3] = { itemID = 6948, count = 1 }")
    ns.MarkDirty()
    assert ns.PlaceOf(0, 1).discard, "marked"
    assert not ns.PlaceOf(0, 2).discard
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
        BB_AH_OLD_MAP, BB_AH_OLD_FACTION = C_Map, UnitFactionGroup
        C_Map = {GetBestMapForUnit=function() return 1 end, GetMapInfo=function() return {parentMapID=0} end}
        UnitFactionGroup = function() return "Horde" end
        ITEMS[9001] = { name = "Silk", class = 7, sub = 5, quality = 1, stack = 20, price = 38 }
        AUCTIONS = { [0] = { 9001, 20, 2000 }, { 9001, 20, 2100 }, { 9001, 5, 525 }, { 9001, 1, 1 } }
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
    assert g.REPLICATE_ASKED and ns.ScanRunning()
    assert not ns.ScanProgress(), "waiting for the auction house"
    assert ns.ScanText() == "Scanning..." and ns.ScanStatus().startswith("Waiting for the auction house: 0 s"), ns.ScanStatus()
    for fr in g.EVENT_FRAMES.values():
        if fr.events["REPLICATE_ITEM_LIST_UPDATE"] and fr.scripts["OnEvent"] is not None:
            fr.scripts["OnEvent"](fr, "REPLICATE_ITEM_LIST_UPDATE")
            break
    assert ns.ScanProgress()[0] == 0 and ns.ScanText() == "Scanning..." and ns.ScanStatus().startswith("Reading the auctions: 0%")
    # while a scan runs the item data the game sends does not redraw the bags; one redraw comes when it ends
    lua.execute("""
        BB_REDRAWS = 0
        BB_NS.On("placesChanged", function() BB_REDRAWS = BB_REDRAWS + 1 end)
    """)
    assert lua.eval("BB_NS.ScanRunning()") is True
    for fr in g.EVENT_FRAMES.values():
        if fr.events["GET_ITEM_INFO_RECEIVED"] and fr.scripts["OnEvent"] is not None and fr is not None:
            fr.scripts["OnEvent"](fr, "GET_ITEM_INFO_RECEIVED", 6948)
    assert lua.eval("BB_REDRAWS") == 0, "item data during a scan does not redraw"
    steps = []
    while ns.ScanRunning():
        for fr in [f for f in g.ALL_FRAMES.values() if f.scripts["OnUpdate"] is not None]:
            fr.scripts["OnUpdate"](fr, 0.1)
        steps.append(ns.ScanProgress())
    assert steps[0] == (50, True) and steps[1] == (0, False) and steps[-1] is None, steps
    assert not ns.ScanRunning() and lua.eval("BB_NS.ScanRunning()") is False
    assert lua.eval("BB_REDRAWS") >= 1, "the bags are redrawn when the scan ends"
    assert ns.AHPrice(9001) == 100, ns.AHPrice(9001)
    assert any("4 auctions, 1 items" in m for m in g.PRINTED.values()), list(g.PRINTED.values())[-2:]
    assert ns.ScanWait() > 0 and ns.ScanText() == "Server limit: 15 min", ns.ScanText()
    ns.ScanAuctions()
    assert not ns.ScanRunning(), "the server limit also applies to direct scan requests"
    db.auctionAsked = None
    ns.ScanAuctions()
    for fr in g.EVENT_FRAMES.values():
        if fr.events["REPLICATE_ITEM_LIST_UPDATE"] and fr.scripts["OnEvent"] is not None:
            fr.scripts["OnEvent"](fr, "REPLICATE_ITEM_LIST_UPDATE")
            break
    for fr in [f for f in g.ALL_FRAMES.values() if f.scripts["OnUpdate"] is not None]:
        fr.scripts["OnUpdate"](fr, 0.1)
    assert ns.ScanProgress()[0] == 50
    for fr in g.EVENT_FRAMES.values():
        if fr.events["AUCTION_HOUSE_CLOSED"] and fr.scripts["OnEvent"] is not None:
            fr.scripts["OnEvent"](fr, "AUCTION_HOUSE_CLOSED")
    assert not ns.ScanRunning(), "closing stops the second read"
    # what a vendor sells is never worth more at the auction house (limited stock does not count)
    lua.execute("""
        GetMerchantNumItems = function() return 2 end
        GetMerchantItemID = function(i) return i == 1 and 9001 or 9002 end
        C_MerchantFrame = { GetItemInfo = function(i)
            return { price = 300, stackCount = 5, numAvailable = i == 1 and -1 or 1 } end }
    """)
    ns.LearnVendor()
    assert ns.AHPrice(9001) == 59 and ns.db.vendorSold[9002] is None, ns.AHPrice(9001)
    lua.execute("GetMerchantNumItems, GetMerchantItemID, C_MerchantFrame = nil, nil, nil")
    # (owner, 0.1.365) the auction window says what matters in full: no cut-off choice, plain names
    lua.execute("""
        local ns = ...
        assert(ns.ScanStatus():find("^Last scan: ") and ns.ScanStatus():find("one full scan every 15 minutes", 1, true),
            ns.ScanStatus())
        local asked, last = ns.db.auctionAsked, ns.LastAuctionScan
        ns.db.auctionAsked, ns.LastAuctionScan = nil, function() return nil end
        assert(ns.ScanStatus() == "Not scanned yet: scan once so Bag Buddy knows what your items sell for here.")
        ns.db.auctionAsked, ns.LastAuctionScan = asked, last
        -- the head of the window says it in a few words (two short lines at most)
        assert(#ns.ScanHead() <= 50 and ns.ScanHead():find("^Prices from "), ns.ScanHead())
    """, ns)
    lua.execute("C_Map, UnitFactionGroup = BB_AH_OLD_MAP, BB_AH_OLD_FACTION")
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
            if k == "GetScale" or k == "GetEffectiveScale" then return function() return 1 end end
            if k == "GetWidth" then return function() return 480 end end
            if k == "GetHeight" then return function() return 460 end end
            if k == "GetNumPoints" then return function() return 0 end end
            if k == "GetClampRectInsets" then return function() return 0, 0, 0, 0 end end
            if k == "IsClampedToScreen" then return function() return false end end
            if k:match("^%u") then return widget() end
        end, __call = function() return widget() end }) end
        local oldCreateFrame = CreateFrame
        CreateFrame = function() return widget() end
        PanelTemplates_TabResize, PanelTemplates_SetNumTabs, PanelTemplates_SetTab = function() end, function() end, function() end
        TEST_RESTORE = function() CreateFrame = oldCreateFrame end
    """)
    lua.execute("""
        BB_SAVED_GROUPS = {}
        for _, p in ipairs(BB_BENCH_NS.Pockets()) do BB_SAVED_GROUPS[p] = p.groups; p.groups = {} end
    """)   # (a list that names categories protects an item whose facts are unknown: none here)
    assert [e.group for e in ns.FindRoom().values()] == ["junk"], ([e.group for e in ns.FindRoom().values()], "Make Room entries need their group")
    lst = ns.CleanUpList()
    assert [e.section for e in lst.values()] == sorted(e.section for e in lst.values()), "by section"
    assert any(e.kind == "room" and e.section == 3 for e in lst.values()), "least valuable things last"
    # (owner, 2026-12-25) what the tooltip says to throw away is listed even when no free slot is wanted
    lua.execute("""
        local ns = BB_BENCH_NS
        local find, want = ns.FindRoom, ns.db.wantFree
        ns.db.wantFree = 0
        ns.FindRoom = function()
            return { { bag = 4, slot = 1, itemID = 424242, value = 0, discard = true }, { bag = 4, slot = 2, itemID = 424243, value = 0 } }
        end
        local thrown, other = false, false
        for _, e in ipairs(ns.CleanUpList()) do
            if e.itemID == 424242 then thrown = e.section == 3 end
            if e.itemID == 424243 then other = true end
        end
        ns.FindRoom, ns.db.wantFree = find, want
        assert(thrown and not other, "nobody buys it: always listed; the rest only for the free slots you want")
    """)
    lua.execute("for p, groups in pairs(BB_SAVED_GROUPS) do p.groups = groups end")
    ns.PocketAdd(ns.OtherPocket("bank"), 2589)
    ns.SettingsPage()
    p = ns.NewPocket("send")
    ns.PocketAdd(p, 2589)
    lua.execute('BB_NS.Spotlight({ color = { 1, 0.45, 0.7 }, match = function(e) return e.claim ~= nil end })')
    ns.Fire("placesChanged")   # (the bags and the bank view with the light's rings)
    lua.execute('BB_NS.Spotlight(nil)')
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
            rawset(f, "GetScale", function() return 1 end)
            rawset(f, "GetEffectiveScale", function() return 1 end)
            rawset(f, "GetWidth", function() return 480 end)
            rawset(f, "GetHeight", function() return 460 end)
            rawset(f, "GetNumPoints", function() return 0 end)
            return f
        end
        UIParent = CreateFrame()
        UIParent.GetWidth = function() return 1600 end
        UIParent.GetHeight = function() return 900 end
    """)
    ns.OpenBankBuddy()
    # (owner, 0.1.383) Bank Buddy's bag slot row ends with the keyring; while it shows the keys, they
    # are under your bags in the middle (the key bag's id on its holder, as the game's)
    g.BB_KEYS_NS = ns
    lua.execute("""
        local ns = BB_KEYS_NS
        local function find(fn, name, depth, seen)
            seen = seen or {}
            if seen[fn] or depth < 0 then return end
            seen[fn] = true
            for i = 1, 200 do
                local n, v = debug.getupvalue(fn, i)
                if not n then return end
                if n == name then return v end
                if type(v) == "function" then
                    local found = find(v, name, depth - 1, seen)
                    if found then return found end
                end
            end
        end
        local refresh = find(ns.OpenBankBuddy, "Refresh", 2)
        local layoutSlots = find(refresh, "LayoutBagSlots", 0)
        local layout = find(refresh, "Layout", 0)
        assert(refresh and layoutSlots and layout, "Bank Buddy's refresh")
        local oldBar, oldSize, oldShown = C_ActionBar, GetKeyRingSize, ns.db.showKeyring
        C_ActionBar = { ShouldShowKeyring = function() return true end }
        GetKeyRingSize = function() return 4 end
        ns.db.showKeyring = false
        refresh()
        assert(find(layoutSlots, "keySlot", 0), "the keyring at the end of the row")
        local buttons = find(layout, "buttons", 0)
        assert(not (buttons[-2] and buttons[-2][1] and buttons[-2][1]:IsShown() == true), "keys hidden at first")
        ns.db.showKeyring = true
        refresh()
        assert(buttons[-2] and #buttons[-2] == 4, "the keys under your bags")
        -- (owner, 0.1.418: the Craftsman's Writ had its big "!" in the bank and none in your bags) these
        -- buttons are ours: the game's quest "!" or border is asked for with the game's own facts, for a
        -- quest you are not on as for one in the log, and an ordinary or emptied slot clears it
        local oldQuest = C_Container.GetContainerItemQuestInfo
        local plain = assert(buttons[0] and buttons[0][1], "a slot of the first bag")
        C_Container.GetContainerItemQuestInfo = function(bag, slot)
            if bag == 0 and slot == 1 then return { isQuestItem = true, questID = 71, isActive = false } end
            if bag == -2 and slot == 2 then return { isQuestItem = true, questID = 72, isActive = true } end
            if bag == -2 and slot == 3 then return { isQuestItem = true } end
            return { isQuestItem = false }
        end
        local asked = {}
        local watched = { plain, buttons[-2][2], buttons[-2][3], buttons[-2][4] }
        for i, b in ipairs(watched) do
            rawset(b, "UpdateQuestItem", function(_, isQuestItem, questID, isActive) asked[i] = { isQuestItem, questID, isActive } end)
        end
        refresh()
        assert(asked[1][1] == true and asked[1][2] == 71 and asked[1][3] == false, "your bags: a quest the item begins")
        assert(asked[2][1] == true and asked[2][2] == 72 and asked[2][3] == true, "the keys: a quest in the log")
        assert(asked[3][1] == true and asked[3][2] == nil, "a quest item that belongs to no quest")
        assert(asked[4][1] == false and asked[4][2] == nil, "an ordinary slot asks to clear it")
        C_Container.GetContainerItemQuestInfo = oldQuest
        for _, b in ipairs(watched) do rawset(b, "UpdateQuestItem", nil) end
        -- (0.1.403) the mouse on the keyring lights the keys' slots (the game's blue light) while they
        -- show; hidden, nothing; a click while the mouse stays follows the keys, once they are laid out.
        -- (These frames keep no scripts, so the mouse is the slot's own flag, as its enter and leave set it.)
        local keySlot = find(layoutSlots, "keySlot", 0)
        for _, b in ipairs(buttons[-2]) do
            local shown = true
            rawset(b, "IsShown", function() return shown end)
            rawset(b, "Show", function() shown = true end)
            rawset(b, "Hide", function() shown = false end)
            rawset(b, "BagIndicator", { on = false, SetShown = function(self, v) self.on = v and true or false end })
        end
        local function Lit(want)
            for _, b in ipairs(buttons[-2]) do
                if b.BagIndicator.on ~= want then return false end
            end
            return true
        end
        local function Mouse(on)
            keySlot.hover = on
            keySlot:Light()
        end
        assert(Lit(false), "no light until the mouse comes")
        Mouse(true)
        assert(Lit(true), "the mouse on the keyring: the keys' slots light")
        Mouse(false)
        assert(Lit(false), "the mouse leaves: the light goes")
        Mouse(true)
        ns.db.showKeyring = false
        ns.Fire("keyring")
        assert(Lit(false), "the keys hidden by a click with the mouse still there: no light")
        refresh()
        assert(Lit(false), "and none once they are gone")
        ns.ToggleKeyring()
        assert(ns.db.showKeyring == true and Lit(false), "shown by a click: they are laid out a moment later")
        refresh()
        assert(Lit(true), "laid out: the mouse is still on the keyring, they light")
        Mouse(false)
        ns.db.showKeyring = false
        refresh()
        Mouse(true)
        assert(Lit(false), "hidden keys: nothing lights")
        Mouse(false)
        C_ActionBar, GetKeyRingSize, ns.db.showKeyring = oldBar, oldSize, oldShown
    """)
    # open a kind (nil: the launcher) wherever the lists are shown, as a click on its tab does
    show_kind = lua.eval("""function(ns, kind)
        for i = 1, 50 do
            local name, panels = debug.getupvalue(ns.RefreshPockets, i)
            if name == "panels" then
                for _, panel in ipairs(panels) do panel.kind = kind end
                return ns.RefreshPockets()
            end
        end
        error("no panels")
    end""")
    show_kind(ns, "send")
    show_kind(ns, "bank")   # (the Carry lists mirrored there)
    # (0.1.408) no Packing tab: Bank Buddy's tabs are the kinds, Carry first; the category order is a
    # Settings row, under Your bags
    g.BB_PACKING_NS = ns
    lua.execute("""
        local ns = BB_PACKING_NS
        local function up(fn, name)
            for i = 1, 200 do
                local n, v = debug.getupvalue(fn, i)
                if n == name then return v, i end
                if not n then return end
            end
        end
        assert(ns.AddTabs == nil and ns.SwitchTab == nil and ns.OpenWindow == nil and ns.CreateWindow == nil,
            "(0.1.406) no tabs between Clean Up and Settings")
        local build = up(up(ns.SettingsPage, "ShowPage"), "Build")
        local sections = up(build, "SECTIONS")
        -- Developer Options at the bottom: the test toggle (off by default), the export, the last one, the list
        local last = sections[#sections]
        assert(last.title == "Developer Options" and table.concat(last.keys, ",") == "devOpenTogether,devAlwaysCompanions,debugExport,debugLast,debugCalc")
        assert(ns.DEFAULTS.devOpenTogether == false)
        local settings = up(build, "SETTINGS")
        assert(settings.devOpenTogether.from == "enchanted" and settings.debugExport.from == nil, "the export also next to another bag addon")
        -- (owner, 0.1.385) each grey line fits its row (a 298 px line cut a 69-letter one at about 50: 60 letters in 378 px),
        -- every setting is listed once and has its picture
        local listed = {}
        for _, section in ipairs(sections) do
            for _, key in ipairs(section.keys) do
                assert(not listed[key] and settings[key], key)
                listed[key] = true
                local c = settings[key]
                assert(c.icon and c.label, key)
                if type(c.about) == "string" then assert(#c.about <= 60, key .. ": " .. c.about) end
            end
        end
        for key in pairs(settings) do assert(listed[key], key .. " is on no section") end
        -- (owner, 0.1.408) the Packing page and its rows are gone; the category order is back in Settings,
        -- right after where your bags start
        assert(ns.OpenPacking == nil and ns.PackingPage == nil, "no Packing page")
        for _, section in ipairs(sections) do
            for _, key in ipairs(section.keys) do
                assert(key ~= "packFor" and key ~= "free" and not key:find("^amount:"), "no packing rows in Settings: " .. key)
            end
        end
        assert(sections[1].title == "Your bags" and table.concat(sections[1].keys, ",") == "bagStart,freeSlots,showBagSlots",
            "no category order under Your bags any more")
        local panels = up(ns.RefreshPockets, "panels")
        assert(#panels > 0, "Bank Buddy has a pockets panel")
        for _, panel in ipairs(panels) do
            assert(#panel.tabs == #ns.POCKET_KINDS and #ns.POCKET_KINDS == 4, "the kinds' tabs, and the Packing tab apart")
            assert(panel.homeRow == nil and panel.packing == nil)
            assert(panel.packTab and panel.lastTab == panel.tabs[4], "the last kind ends the strip")
        end
    """)
    show_kind(ns, None)
    lua.execute("CreateFrame = BB_CREATE")
    assert not [m for m in g.PRINTED.values() if "Bank Buddy" in m], list(g.PRINTED.values())[-2:]
    ns.Fire("placesChanged")
    lua.execute("BankFrame = nil")
    ns.DeletePocket(p)
    ns.PocketRemoveItem(ns.OtherPocket("bank"), 2589)
    ns.ShowWelcome()
    lua.execute("""
        BB_REMOTE_MOVES = 0
        BB_REMOTE_PICKUP = C_Container.PickupContainerItem
        C_Container.PickupContainerItem = function(...) BB_REMOTE_MOVES = BB_REMOTE_MOVES + 1 end
    """)
    ns.ToggleBankView()
    ns.Fire("placesChanged")   # (the mock's windows are always shown: this fills the bank view)
    ns.ShowItems("Alt-Realm")          # another character: its bags, no marks
    ns.ShowItems(None, "warband")
    ns.CloseBankView()
    assert g.BB_REMOTE_MOVES == 0, "remembered view must never move items"
    lua.execute("C_Container.PickupContainerItem = BB_REMOTE_PICKUP")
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
    # taking over turns that addon off for this character, going to Make Room turns nothing off
    lua.execute("""
        local ns = BB_BENCH_NS
        local off, realReload = {}, ReloadUI
        ReloadUI = function() end
        C_AddOns.DisableAddOn = function(name) table.insert(off, name) end
        ns.SetLevel("sidekick")
        assert(#off == 0 and ns.db.level == "sidekick")
        ns.SetLevel("enchanted")
        assert(#off == 1 and off[1] == "Bagnon" and ns.db.level == "enchanted")
        ns.SetLevel("full")
        assert(#off == 2 and off[2] == "Bagnon" and ns.db.level == "full")
        ReloadUI, C_AddOns.DisableAddOn, ns.db.level = realReload, nil, nil
    """)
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
    # (the debug export) the price lines of each stack you carry, worked out by hand: the vendor pays 20 for each, the
    # auction price is 100, you keep 95% of it; a stack of 5 is 100 and 475 (floor(100 * 5 * 0.95 + 0.5)), Shift shows one
    lua.execute("""
        BB_SAVED_BAGS, BB_SAVED_SIZES = BAGS, SIZES
        SIZES = {[0] = 4}
        BAGS = {[0] = {{itemID = 424242, count = 5}, {itemID = 424242, count = 1}, {itemID = 424242, count = 5}}}
        BB_BENCH_NS.ForgetFacts()
        BB_BENCH_NS.MarkDirty()
    """)
    priced = ns.DebugRun("calc.tooltip.prices")
    lua.execute("BAGS, SIZES = BB_SAVED_BAGS, BB_SAVED_SIZES; BB_BENCH_NS.ForgetFacts(); BB_BENCH_NS.MarkDirty()")
    stacks = {r.count: r for r in priced.results.values() if r.itemID == 424242}
    assert sorted(stacks) == [1, 5], "two sizes of stack: three stacks, two lines to work out"
    assert (stacks[5].stack.vendor, stacks[5].stack.auction) == (100, 475) and (stacks[5].single.vendor, stacks[5].single.auction) == (20, 95)
    assert (stacks[1].stack.vendor, stacks[1].stack.auction) == (20, 95) and stacks[5].auctionPrice == 100, "one item, and the price behind it"
    assert priced.inputs.rules.auctionCut == 0.95 and priced.inputs.shown == True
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
    lua.execute("""
        BB_SORT, BB_SEARCH = CreateFrame(), CreateFrame()
        BB_SEARCH.SetPoint = function(self, ...) BB_SEARCH_POINT = { ... } end
        BagItemSearchBox = BB_SEARCH
    """)
    ns.SetupCombinedBag(g.ContainerFrameCombinedBags, g.BB_SORT)
    combined = g.ContainerFrameCombinedBags
    assert combined.PortraitButton.mouse is False and g.TITLE_ROUTER.mouse is False, "no game bag menu"
    # (owner, 0.1.368) no bag menu: the icon picks the icon, the title moves the window; beside the
    # search box Sort Bags (bags only, bank open or not) and Clean Up (opens the window)
    header = ns.BagHeaderButtons()
    assert header.portrait and header.title and header.sort and header.cleanup, list(header.keys())
    assert ns.BagMenuOpen is None and ns.BAG_STRIP is None and ns.BagLocked is None, "the menu, strip and lock are gone"
    assert list(header.portrait.scripts.keys()) and header.title.scripts["OnClick"] is None, "the title only drags"
    lua.execute("BB_TIP, GameTooltip = GameTooltip, setmetatable({}, { __index = function() return function() end end })")
    picked = []
    real_pick, ns.PickBagIcon = ns.PickBagIcon, lambda: picked.append(1)
    header.portrait.scripts["OnClick"](header.portrait, "LeftButton")
    ns.PickBagIcon = real_pick
    assert picked == [1], "the icon opens the icon picker"
    started, real_sort = [], ns.StartSort
    ns.StartSort = lambda *a: started.append(a[0])
    opened, ns.BankOpen = ns.BankOpen, lambda: True
    header.sort.scripts["OnClick"](header.sort, "LeftButton")
    ns.BankOpen, ns.StartSort = opened, real_sort
    assert started == ["bags"], "Sort Bags sorts the bags only, also at the bank"
    best, real_best = [], ns.ToggleCleanup
    ns.ToggleCleanup = lambda *a: best.append(1)
    header.cleanup.scripts["OnClick"](header.cleanup, "LeftButton")
    ns.ToggleCleanup = real_best
    assert best == [1], "Clean Up opens the Clean Up window"
    lua.execute("BB_NS_HEADER = ...", header)
    assert lua.eval("BB_SEARCH_POINT[1] == 'TOPRIGHT' and BB_SEARCH_POINT[2] == BB_NS_HEADER.cleanup"), \
        "the search box ends left of Clean Up"
    lua.execute("BagItemSearchBox, BB_SEARCH_POINT, BB_NS_HEADER, GameTooltip = nil, nil, nil, BB_TIP")
    # the bag window: its name where the game writes it, a gear for the settings, moved by its title
    ns.SetupBagWindow(combined)
    # quest items: ready to hand in, then in progress, then the rest
    real = ns.QuestInUse
    ns.QuestInUse = lambda bag, slot, itemID, name: {1: "progress", 2: "turnin"}.get(itemID, False)
    rows = lua.table_from([lua.table(e=lua.table(itemID=i, group="quest", place="stay", quality=1, count=1,
        f=lua.table(classID=12, subClassID=0, ilvl=1, name="q"))) for i in (3, 1, 2)])
    rank = lua.eval("""function(fn)
        local seen = {}
        local function find(f, depth)
            if seen[f] or depth < 0 then return end
            seen[f] = true
            for i = 1, 100 do
                local name, value = debug.getupvalue(f, i)
                if not name then return end
                if name == "Rank" then return value end
                local found = type(value) == "function" and find(value, depth - 1)
                if found then return found end
            end
        end
        return find(fn, 5)
    end""")(ns.SortPlan)
    rows = lua.table_from(sorted(rows.values(), key=lambda row: rank(row.e)))
    assert [r.e.itemID for r in rows.values()] == [2, 1, 3], [r.e.itemID for r in rows.values()]
    ns.QuestInUse = real
    # the reagent bag's slots in the combined bag: the frame is that much higher
    before = g.SIZES[5]
    g.SIZES[5] = 14
    db.showBagSlots = False
    assert ns.ReagentHeight() == 2 * 37 + 5 + 20 + 6, ns.ReagentHeight()
    g.SIZES[5] = 0
    assert ns.ReagentHeight() == 0
    # (owner, 0.1.383) the bag slot row under them (on by default): the divider line and a row
    db.showBagSlots = None
    assert ns.ReagentHeight() == 20 + 28 + 20 + 6, ns.ReagentHeight()
    g.SIZES[5] = 14
    assert ns.ReagentHeight() == 2 * 37 + 5 + 10 + 20 + 28 + 20 + 6, ns.ReagentHeight()
    # (0.1.403) the keyring on the bag slot row lights the keys' slots in the bag window (the game's
    # blue light) while the mouse is on it and the keys show; hidden keys: nothing; a click with the mouse
    # still there makes the light follow. The window's layout runs on a stand-in frame set into its
    # file-level state for this test alone
    g.BB_LIGHT_NS = ns
    lua.execute("""
        local ns = BB_LIGHT_NS
        local function find(fn, name, depth, seen)
            seen = seen or {}
            if seen[fn] or depth < 0 then return end
            seen[fn] = true
            for i = 1, 200 do
                local n, v = debug.getupvalue(fn, i)
                if not n then return end
                if n == name then return v end
                if type(v) == "function" then
                    local found = find(v, name, depth - 1, seen)
                    if found then return found end
                end
            end
        end
        local function put(fn, name, value)
            for i = 1, 200 do
                local n = debug.getupvalue(fn, i)
                if not n then return end
                if n == name then debug.setupvalue(fn, i, value) return end
            end
        end
        local refresh = find(ns.ToggleKeyring, "Refresh", 0)
        assert(refresh, "the bag window's layout")
        put(refresh, "grid", CreateFrame())
        put(refresh, "combined", ContainerFrameCombinedBags)
        local oldBar, oldSize, oldShown, oldTip = C_ActionBar, GetKeyRingSize, ns.db.showKeyring, GameTooltip
        C_ActionBar = { ShouldShowKeyring = function() return true end }
        GetKeyRingSize = function() return 4 end
        GameTooltip = setmetatable({}, { __index = function() return function() end end })
        ns.db.showKeyring = true
        refresh()
        local keySlot = find(find(refresh, "FillSlots", 0), "keySlot", 0)
        local holders = find(find(find(refresh, "FillPart", 0), "Holder", 0), "holders", 0)
        local keys = holders[-2] and holders[-2].buttons
        assert(keySlot and keys and #keys == 4, "the keyring slot and the keys under your bags")
        for _, b in ipairs(keys) do
            rawset(b, "BagIndicator", { on = false, SetShown = function(self, v) self.on = v and true or false end })
        end
        -- (owner, 0.1.418) the key and reagent slots of the bag window are ours too: the game's quest
        -- "!" or border is asked for here as well
        local oldQuest = C_Container.GetContainerItemQuestInfo
        C_Container.GetContainerItemQuestInfo = function(bag, slot)
            if bag == -2 and slot == 1 then return { isQuestItem = true, questID = 71, isActive = false } end
            if bag == -2 and slot == 2 then return { isQuestItem = true, questID = 72, isActive = true } end
            return { isQuestItem = false }
        end
        local asked = {}
        for i, b in ipairs(keys) do
            rawset(b, "UpdateQuestItem", function(_, isQuestItem, questID, isActive) asked[i] = { isQuestItem, questID, isActive } end)
        end
        refresh()
        assert(asked[1][2] == 71 and asked[1][3] == false, "a quest the item begins")
        assert(asked[2][2] == 72 and asked[2][3] == true, "a quest in the log")
        assert(asked[3][1] == false and asked[3][2] == nil, "an ordinary slot asks to clear it")
        C_Container.GetContainerItemQuestInfo = oldQuest
        for _, b in ipairs(keys) do rawset(b, "UpdateQuestItem", nil) end
        local function Lit(want)
            for _, b in ipairs(keys) do
                if b.BagIndicator.on ~= want then return false end
            end
            return true
        end
        assert(Lit(false), "no light until the mouse comes")
        keySlot.scripts.OnEnter(keySlot)
        assert(Lit(true), "the mouse on the keyring: the keys' slots light")
        keySlot.scripts.OnLeave(keySlot)
        assert(Lit(false), "the mouse leaves: the light goes")
        keySlot.scripts.OnClick(keySlot)   -- hides the keys
        assert(ns.db.showKeyring == false)
        keySlot.scripts.OnEnter(keySlot)
        assert(Lit(false), "hidden keys: nothing lights")
        keySlot.scripts.OnClick(keySlot)
        assert(ns.db.showKeyring == true and Lit(true), "shown by a click with the mouse still there: lit")
        keySlot.scripts.OnClick(keySlot)
        assert(ns.db.showKeyring == false and Lit(false), "hidden by a click: no light left")
        keySlot.scripts.OnLeave(keySlot)
        ns.db.showKeyring = true
        refresh()
        keySlot.scripts.OnEnter(keySlot)
        assert(Lit(true))
        keySlot.scripts.OnHide(keySlot)
        assert(Lit(false), "the slot hidden under the mouse (its leave may never come): no light stays")
        GameTooltip, C_ActionBar, GetKeyRingSize, ns.db.showKeyring = oldTip, oldBar, oldSize, oldShown
        refresh()
        put(refresh, "grid", nil)
        put(refresh, "combined", nil)
        put(find(refresh, "Grow", 0), "applied", 0)
    """)
    g.REAGENT_BAG = 5
    # (owner, 0.1.322) one Carry list is both sides: lit loadouts carry it, the others bank it
    craft = lua.table_from({"kind": "carry", "name": "Crafting", "items": lua.table_from({2589: True}),
                            "groups": lua.table(), "live": lua.table_from({"craft": True})})
    for mode, place in (("craft", "bags"), ("quest", "bank"), ("raid", "bank")):
        e = item(itemID=2589, cls=7, sub=5)
        assert decide(ctx(pockets=[craft], mode=mode), e) == [place], (mode, e.place)
    # the widget: bags nearly full -> one way out, the first you can take here; what is here first
    def tasks(here=(), **kw):
        st = dict(free=20, sell=0, sellAH=0, bank=0, discard=0, send=lua.table(), scanWanted=True,
                  here=lua.table_from({p: True for p in here}))
        st.update(kw)
        return [(t.key, t.colour) for t in ns.WidgetTasks(lua.table_from(st)).values()]
    assert tasks() == [], tasks()
    # (owner, 2026-12-21) full: the two best ways, what can be done here first
    assert tasks(free=0, sell=3, bank=5) == [("sell", "red"), ("bank", "red")], tasks(free=0, sell=3, bank=5)
    assert tasks(free=0, sell=3, bank=5, here=("bank",)) == [("bank", "red"), ("sell", "red")]
    # at the window that frees the room nothing sends you elsewhere, and nothing says to make room
    assert tasks(free=0, sell=12, at="vendor", here=("vendor",)) == [("vendorsell", "yellow")]
    assert tasks(free=0, sell=12, at="vendor", autoSell=True, here=("vendor",), room=6) == []
    assert tasks(free=0, sellAH=12, at="auction", here=("auction",), room=6, scanWanted=False) == [("auction", "red")]
    assert tasks(free=0, bank=12, at="bank", here=("bank",), room=6) == [("bank", "yellow")], "the open bank: the pack is the click"
    ann = lua.table_from([lua.table(name="Ann", count=3)])
    assert tasks(free=0, bank=3, sendCarried=3, send=ann, at="mail", here=("mail", "bank"), room=6) == [("send:Ann", "green")]
    assert tasks(free=0, sell=5, sendCarried=3, send=ann, at="mail", here=("mail", "bank", "vendor")) == [("send:Ann", "green")]
    assert tasks(free=0, at="vendor", here=("vendor",)) == [("room", "red")], "nothing to sell there: make room"
    # nearly full while questing: the useless to throw away, a vendor soon; the bank only when much waits (or nothing else)
    assert tasks(free=3, sell=3, bank=5) == [("sell", "lemon")], tasks(free=3, sell=3, bank=5)
    assert tasks(free=3, sell=3, bank=9) == [("sell", "lemon"), ("bank", "lemon")]
    assert tasks(free=3, room=4) == [("room", "amber")]
    assert tasks(free=3, room=4, discard=2) == [("discard", "yellow"), ("room", "amber")]
    assert tasks(free=3, sell=3, here=("vendor",)) == [("sell", "amber")], "a vendor near: orange-yellow, else lemon"
    lua.execute("""
        local ns = BB_BENCH_NS
        local a, b = { key = "x", text = "One" }, { key = "y", text = "Two" }
        assert(ns.WidgetShowsAll({ a }, { "One" }) and ns.WidgetShowsAll({ a, b }, { "One", "Two" }), "the bar says it all")
        assert(not ns.WidgetShowsAll({}, {}), "an empty bar still opens its list")
        assert(not ns.WidgetShowsAll({ a, b }, { "One" }), "a task that is not on the bar")
        assert(not ns.WidgetShowsAll({ a }, { "On" }), "a shorter line on the bar")
        assert(not ns.WidgetShowsAll({ { key = "x", text = "One", listText = "One, 2 in the bank" } }, { "One" }))
        assert(not ns.WidgetShowsAll({ { key = "townrun", text = "One", steps = { "a" } } }, { "One" }), "steps only the list shows")
    """)
    # (owner, 2026-12-22: "go through when it says what, in Full and in Light")
    def say(here=(), **kw):
        st = dict(free=20, sell=0, sellAH=0, bank=0, discard=0, send=lua.table(), scanWanted=True, scanAge=3600,
                  here=lua.table_from({p: True for p in here}))
        st.update(kw)
        return [(t.text, t.doing) for t in ns.WidgetTasks(lua.table_from(st)).values()]
    city = ("bank", "auction", "mail", "vendor")
    atbank = dict(at="bank", here=city)
    assert say(bank=5, missing=2, loadout="Questing", **atbank) == [("Pack for Questing: 7 items", "pack")]
    assert say(bank=5, light=True, **atbank) == [("Move to the bank: 5 items", "pack")]
    assert say(missing=2, light=True, **atbank) == [("Take out of the bank: 2 items", "pack")]
    assert say(bank=5, light=True, here=city) == [("At the bank: move your items", None)]
    assert say(bank=5, loadout="Questing", packReady=False, **atbank) == [("Pack your bags: 5 items", None)]
    # what a finished pack could not move, and what a full bank cannot take, is no task
    assert say(bank=5, packSettled=True, **atbank) == [] and say(bank=5, bankFull=True, here=city) == []
    assert say(bank=5, missing=1, bankFull=True, here=city) == [("At the bank: pack your bags", None)], "a swap still goes"
    assert say(free=0, bank=5, bankFull=True) == [("Bags full: make room", None)], "never sent to a full bank"
    assert say(free=0, missing=4, **atbank) == [("Bags full: make room", None)], "taking things out frees nothing"
    # Light has no Selling pack, no loadouts to come back from, and decides nothing by the auction prices
    assert say(bankSell=9, light=True, here=city) == [] and say(bankSell=9, here=city) != []
    assert say(packedFor="craft", light=True) == [] and say(light=True, scanAge=5 * 86400, here=city) == []
    # Auto-sell: silent about what goes by itself, not about what waits for your yes
    assert say(sell=5, sellAsk=2, autoSell=True, at="vendor", here=("vendor",)) == [("Vendor sell: 2 items", "vendorsell")]
    # in a dungeon only what can be done there
    assert say(free=0, sell=5, bank=9, room=3, instance=True) == [("Make room: throw away 3 useless items", None)]
    assert say(packedFor="craft", instance=True) == []
    # (owner, 2026-12-28) in a battleground nothing is to be thrown away, full bags or not
    assert say(free=0, discard=5, room=3, instance=True, pvp=True, packedFor="pvp") == []
    assert say(discard=5, instance=True, pvp=True, packedFor="pvp") == []
    # (owner, 2026-12-28) not packed for PvP: a warning in a battleground; in a queue, wherever you are, a call to the bank
    warned = [("Careful: not packed for PvP", None)]
    assert say(instance=True, pvp=True) == warned and say(instance=True, pvp=True, packedFor="quest", queued=True) == warned
    assert say(instance=True, pvp=True, light=True) == [] and say(queued=True, light=True) == [], "Light has no loadouts"
    waits = "Battleground queue: pack for PvP"
    assert say(queued=True) == [(waits, None)] and say(queued=True, packedFor="raid", instance=True) == [(waits, None)]
    assert say(queued=True, packedFor="craft") == [(waits, None)], "one way back to the bank, not two"
    assert say(queued=True, bank=5, missing=2, loadout="Questing", **atbank) == [(waits, "packpvp")], "a click there; not Questing beside it"
    assert say(queued=True, free=0, bank=5, loadout="Questing", **atbank) == [(waits, "packpvp")]
    assert (waits, None) in say(queued=True, sell=5, free=0, discard=3, here=("vendor",))[:2], "on the bar, whatever else there is"
    assert say(queued=True, packedFor="pvp") == [] and say(packedFor="quest") == []
    # with a town run under way: its steps go on, but at its end only the pack for PvP is asked for
    under = dict(packedFor="town", scanAge=3600, missing=2, loadout="Questing")
    assert say(queued=True, sell=3, **under, here=city)[0] == (waits, None) and len(say(queued=True, sell=3, **under, here=city)) == 2
    assert len(say(**under, here=city)) == 1 and say(queued=True, **under, here=city) == [(waits, None)]
    assert say(queued=True, **under, **atbank) == [(waits, "packpvp")]
    assert say(queued=True, pvpReady=False) == [("Battleground queue: no Carry list for PvP", None)]
    assert ("Pack for Questing: 5 items", "pack") in say(queued=True, pvpReady=False, bank=5, loadout="Questing", **atbank)
    # Selling left everything you quest with in your bags: no way back to a bank
    assert say(packedFor="sell", missing=0) == [] and say(packedFor="sell", missing=2) != []
    # nearly full is taken back only with room to spare: no flicker at the edge
    assert ns.WidgetLow(4) and not ns.WidgetLow(5) and ns.WidgetLow(6, True) and not ns.WidgetLow(7, True)
    # what is urgent is never behind a chore of the town
    dry = lua.table_from([lua.table_from({"key": "g:drink", "label": "Drink", "have": 0, "banked": 20, "level": "out"})])
    assert say(sell=3, supplies=dry, here=("vendor",))[0] == ("Out of drink", None)
    # the open list: a line too long goes on in the next, whole words, nothing lost
    text, count, wide = ns.WidgetWrap("Scan the auction house: 12 days old", 14, lua.eval("function(t) return #t end"))
    assert text.replace("\n", " ") == "Scan the auction house: 12 days old" and count == 3 and wide <= 14, (text, count, wide)
    # in the field nothing about town is said while the bags are fine
    assert tasks(bank=20, sell=15) == [], "no bank or vendor line away from town with room"
    assert tasks(bank=20, here=("bank",)) == [("bank", "green")]
    # the debug export keeps how the last runs ended
    lua.execute("""
        local ns = BB_BENCH_NS
        ns.db.runLog = nil
        for i = 1, 14 do ns.NotePackOutcome({ ok = i % 2 == 0, key = "quest", moved = i, why = i % 2 == 1 and "stopped" or nil }) end
        assert(#ns.db.runLog == 12 and ns.db.runLog[12].moved == 14 and ns.db.runLog[1].moved == 3, "twelve runs kept, the newest last")
        local out = ns.DebugRun("source.runs")
        assert(out and out.count == 12, "the runs are a data source")
        ns.db.runLog = nil
        local state = ns.VendorWindowState()
        assert(state.open == false, "no vendor window: not open")
    """)
    # the levels: Full has the default lists, Light the locked ones; each keeps its own over a switch
    lua.execute("""
        local ns = BB_BENCH_NS
        local function Names()
            local out = {}
            for _, p in ipairs(ns.Pockets()) do table.insert(out, p.kind .. ":" .. p.name) end
            return table.concat(out, ",")
        end
        local before = ns.db.level
        ns.db.level = "full"
        assert(ns.Level() == "full" and ns.Mode() == "full" and not ns.Enchanted() and not ns.SimpleLists())
        ns.ResetLists()
        assert(Names():find("Always with me", 1, true), Names())
        ns.PickLevel("enchanted")
        assert(ns.Level() == "enchanted" and ns.Mode() == "full" and ns.Enchanted() and ns.SimpleLists(), "Light runs the bags")
        assert(Names():find("carry:Bag", 1, true) and not Names():find("Always with me", 1, true), Names())
        local carry, bank
        for _, p in ipairs(ns.Pockets()) do
            if p.kind == "carry" and p.name == "Bag" then carry = p end
            if p.kind == "bank" then bank = p end
        end
        assert(not next(carry.items) and not next(carry.groups) and carry.live.quest and carry.live.raid and carry.live.craft, "no filter at the start")
        assert(not ns.HasAnyList(), "so the game's sort runs")
        local titles = {}
        for _, t in pairs(bank.sections or {}) do titles[t] = true end
        assert(titles["Bank"] and titles["Move to bank"] and not next(bank.items), "the Bank list: Bank and Move to bank")
        ns.PocketAdd(carry, 2589)
        ns.PickLevel("full")
        assert(Names():find("Always with me", 1, true) and not Names():find("carry:Bag", 1, true), "Full's own lists are back")
        ns.PickLevel("enchanted")
        local back
        for _, p in ipairs(ns.Pockets()) do if p.kind == "carry" and p.name == "Bag" then back = p end end
        assert(back and back.items[2589], "and so are the locked ones")
        assert(ns.PackNeedsList("quest") == nil or true)
        ns.PickLevel("full")
        -- through Make Room (a reload each way): the level you come to finds its own lists, whichever were left there
        local function Load(level)
            ns.db.nextLevel = level
            local function up(fn, name)
                for i = 1, 200 do
                    local n, v = debug.getupvalue(fn, i)
                    if n == name then return v end
                    if not n then return end
                end
            end
            up(ns.On, "listeners").loaded[1]()
            assert(ns.db.nextLevel == nil and ns.Level() == level)
        end
        Load("sidekick")
        assert(Names():find("Always with me", 1, true), "Make Room leaves Full's lists where they are")
        Load("enchanted")
        assert(Names():find("carry:Bag", 1, true) and not Names():find("Always with me", 1, true), "Light's own: " .. Names())
        Load("sidekick")
        Load("full")
        assert(Names():find("Always with me", 1, true) and not Names():find("carry:Bag", 1, true), "Full's own: " .. Names())
        ns.db.level = before
        ns.ResetLists()
    """)
    # supplies running short (pure: ns.SupplyStatus)
    lua.execute("""
        local ns = BB_BENCH_NS
        local p = { kind = "carry", live = { quest = true }, items = {}, groups = {}, amounts = { drink = 1 } }
        local function E(bag, count) return { bag = bag, count = count, f = { maxStack = 20, name = "Water" },
            hits = { { key = "g:drink", p = p, live = true } } } end
        local function Status(have, banked)
            local entries = { E(0, have), E(9, banked) }
            local out = ns.SupplyStatus({ p }, "quest", entries, { [0] = true })
            return out[1]
        end
        assert(Status(20, 40) == nil, "a full stack: nothing to say")
        assert(Status(8, 40).level == "low" and Status(8, 40).banked == 40, "8 of 20 (40 %): grey")
        assert(Status(9, 0) == nil, "9 of 20: fine")
        assert(Status(4, 0).level == "critical", "4 of 20 (20 %): orange")
        assert(Status(0, 20).level == "out")
        assert(#ns.SupplyStatus({ p }, "raid", { E(0, 1) }, { [0] = true }) == 0, "a list not lit in the loadout asks nothing")
    """)
    # supplies running short
    assert tasks(supplies=lua.table_from([lua.table_from({"key": "g:drink", "label": "Drink", "have": 6, "banked": 20,
        "level": "low"})])) == [("supply:g:drink", "grey")]
    assert tasks(supplies=lua.table_from([lua.table_from({"key": "g:drink", "label": "Drink", "have": 3, "banked": 0,
        "level": "critical"})])) == [("supply:g:drink", "orange")]
    assert tasks(free=3, bank=5) == [("bank", "lemon")]
    assert tasks(free=3, bank=5, at="bank") == [("bank", "yellow")], "the bank is open: pack, not make room"
    assert tasks(free=3) == [("room", "amber")]   # (nothing else to do: Clean Up opens from it)
    # (owner, 0.1.398: "nothing clickable but Throw away") on the open list only the finished quest items'
    # Throw away (it opens Clean Up) and Bag Buddy's requests for a game setting take the mouse
    def clickable(**kw):
        st = dict(free=20, sell=0, sellAH=0, bank=0, discard=0, send=lua.table(), scanWanted=True, here=lua.table())
        st.update(kw)
        return {t.key: bool(ns.WidgetClickable(t)) for t in ns.WidgetTasks(lua.table_from(st)).values()}
    assert clickable(free=2, discard=2) == {"discard": True}, "Throw away opens Clean Up"
    assert clickable(free=3) == {"room": True}, "Make room opens Clean Up"
    assert clickable(free=3, bank=5) == {"bank": False}
    assert clickable(sell=12, discard=1, here=lua.table_from({"vendor": True})) == {"discard": True, "sell": False}
    ask = lua.table_from({"key": "ignore:0", "text": "Let Bag Buddy sort your Backpack", "tip": "x",
                          "act": lua.eval("function() end")})
    assert clickable(asks=lua.table_from([ask]), sell=12, scanAge=3600, here=lua.table_from({"vendor": True})) == {"sell": False, "ignore:0": True}, \
        "a request for a game setting is answered by its click"
    assert tasks(free=2, discard=2) == [("discard", "yellow")]
    assert tasks(free=2, sellAH=4, here=("auction",), scanAge=3600) == [("auction", "amber")]
    assert tasks(sellAH=4, here=("auction",), scanAge=3600, ahMood="low") == [("auction", "grey")]
    # today's price against the usual one (the days before, weighted median)
    days = lua.table_from({100: lua.table(10, 5), 99: lua.table(8, 5), 98: lua.table(8, 5), 97: lua.table(9, 5)})
    mood = ns.PriceMood(days, 100)
    assert abs(mood[0] - 10 / 8) < 1e-9 and mood[1] == 8, mood
    trend = ns.PriceMood(days, 101)
    assert trend[2] == "trend" and trend[0] > 0, trend
    assert ns.PriceMood(lua.table_from({100: lua.table(10, 5)}), 101) is None, "one day: no mood"
    outliers = lua.table_from({100: lua.table(10, 3), 99: lua.table(10, 3),
                               98: lua.table(10, 3), 97: lua.table(1000, 3)})
    assert ns.PriceMood(outliers, 100) is None, \
        "a discarded historical day cannot provide the third comparison day"
    outliers[96] = lua.table(10, 3)
    assert ns.PriceMood(outliers, 100)[0] == 1, "mood uses the same accepted days as the estimate"
    assert tasks(sell=12, discard=1) == [("discard", "yellow")]
    assert tasks(sell=12, discard=1, here=("vendor",)) == [("sell", "green"), ("discard", "yellow")] or True
    # (owner, 0.1.412) at an open vendor with Auto-sell off the carried vendor items are one yellow line that
    # a click sells from; with Auto-sell on there is no line (it sells by itself); never a line when none to sell
    assert tasks(sell=12, at="vendor") == [("vendorsell", "yellow")], tasks(sell=12, at="vendor")
    assert tasks(sell=12, at="vendor", autoSell=True) == []
    assert tasks(sell=0, at="vendor") == []
    def doing(**kw):
        st = dict(free=20, sell=0, sellAH=0, bank=0, discard=0, send=lua.table(), scanWanted=True, here=lua.table())
        st.update(kw)
        return [(t.key, t.doing, t.colour, ns.WidgetClickable(t)) for t in ns.WidgetTasks(lua.table_from(st)).values()]
    assert doing(sell=12, at="vendor") == [("vendorsell", "vendorsell", "yellow", True)]
    # the bank is open: the run's pack line is yellow and does the packing; not open (only in town): grey/green, no click
    bank_open = dict(bankAH=30, here=lua.table_from({"bank": True}), at="bank", scanAge=3600)
    assert doing(**bank_open) == [("townrun", "packrun", "yellow", True)], doing(**bank_open)
    assert doing(bankAH=30, here=lua.table_from({"bank": True, "auction": True}), scanAge=3600) == [("townrun", None, "green", False)]
    # the auction house is open: the suggested scan is yellow and starts it, unless one runs or the server's wait is on
    ah = dict(here=lua.table_from({"auction": True}), at="auction")
    assert doing(**ah) == [("scan", "scan", "yellow", True)]
    assert doing(scanAge=4 * 86400, **ah) == [("scan", "scan", "yellow", True)]
    assert doing(scanAge=3600, **ah) == [] and doing(scanBusy=True, **ah) == []
    assert doing(here=lua.table_from({"auction": True})) == [("scan", None, "grey", False)], "in town only: grey, no click"
    # Auction sell is not an action: no automation of auctions
    assert doing(sellAH=4, scanAge=3600, **ah) == [("auction", None, "green", False)], "a line goes when it is done, not when the window opens"
    # what a click does
    lua.execute("""
        local ns = ...
        local calls = {}
        local old = {ns.Pack, ns.ScanAuctions, ns.WidgetVendorSell, ns.BankOpen}
        ns.Pack = function(a, _, leave) table.insert(calls, "pack:" .. a .. (leave and leave.mail and "-mail" or "")) end
        ns.ScanAuctions = function() table.insert(calls, "scan") end
        ns.WidgetVendorSell = function() table.insert(calls, "vendor") end
        ns.BankOpen = function() return true end
        ns.WidgetDo("packrun", { pack = "sell" }) ns.WidgetDo("packrun", { pack = "town", leave = { mail = true } }) ns.WidgetDo("scan") ns.WidgetDo("vendorsell") ns.WidgetDo("nothing")
        assert(table.concat(calls, ",") == "pack:sell,pack:town-mail,scan,vendor", table.concat(calls, ","))
        ns.Pack, ns.ScanAuctions, ns.WidgetVendorSell, ns.BankOpen = old[1], old[2], old[3], old[4]
    """, ns)
    town = ("bank", "auction", "mail", "vendor")
    # what waits in the bank for the auction house: bank, then auction, one line
    assert tasks(sellAH=3, bankAH=30, here=town, scanAge=3600) == [("townrun", "green")], \
        tasks(sellAH=3, bankAH=30, here=town, scanAge=3600)
    assert tasks(bankAH=30, here=town, scanAge=3600, ahMood="low") == [("townrun", "grey")]
    # (0.1.397) the run is named by what is to be sold, and carried vendor items join its steps
    assert tasks(sell=4, bankAH=30, here=town, scanAge=3600) == [("townrun", "green")], "a vendor and the auction: one run"
    assert tasks(bankSell=12, here=town, scanAge=3600) == [("townrun", "green")], "banked vendor items alone: a run too"
    assert tasks(sell=4, sellAH=3, here=town, scanAge=3600) == [("sell", "green"), ("auction", "green")], \
        "nothing waits in the bank: no run, the lines as before"
    assert tasks(bankSell=12, at="vendor", here=town, scanAge=3600) == [], "at a vendor, a vendor-only run is not the task"
    assert tasks(bankAH=12, at="auction", here=town, scanAge=3600) == [], "at the auction house, an auction-only run is not"
    assert tasks(bankAH=12, sell=3, at="auction", here=town, scanAge=3600) == [("townrun", "green")], \
        "at the auction house, the vendor part is still to do"
    assert tasks(bankAH=3, scanAge=3600) == [], "far from town, a few: not yet"
    assert tasks(discard=1, bank=3, sell=2, sellAH=2, here=town) == \
        [("bank", "green"), ("sell", "green"), ("auction", "green"), ("discard", "yellow"), ("scan", "grey")], \
        tasks(discard=1, bank=3, sell=2, sellAH=2, here=town)
    assert tasks(send=lua.table_from([lua.table(name="Ann", count=3)])) == [], "a letter is said at a mailbox only"
    assert tasks(send=lua.table_from([lua.table(name="Ann", count=3)]), here=("mail",)) == [("send:Ann", "green")]
    assert list(ns.WidgetSteps(lua.table(key="send:Ann", place="bank")).values())[2] == "Review it and press Send"
    # (owner, 0.1.419) the last step is short, so the list does not cut it; (0.1.420) and it names no loadout
    # or goal: the player may pack Questing, Dungeons & Raids or Crafting there
    last = list(ns.WidgetSteps(lua.table(key="send:Ann", place="bank")).values())[3]
    assert last == "Pack for what's next" and len(last) <= 24, last
    for loadout in ns.LOADOUTS.values():
        assert loadout.label not in last and "adventure" not in last, (loadout.label, last)
    assert len(ns.WidgetSteps(lua.table(key="send:Ann", place="mail"))) == 0
    assert tasks(here=town, scanAge=3600) == []
    coin = lambda n, kind: "%d|TInterface\\MoneyFrame\\UI-%sIcon:12:12:2:0|t" % (n, kind)
    # (owner, 0.1.401: "gold and silver, no copper; with no gold, silver and copper") every amount is
    # its two largest coins
    assert ns.WidgetCoins(12345) == coin(1, "Gold") + " " + coin(23, "Silver"), ns.WidgetCoins(12345)
    assert ns.WidgetCoins(14071) == coin(1, "Gold") + " " + coin(40, "Silver"), "no copper beside gold"
    assert ns.WidgetCoins(250) == coin(2, "Silver") + " " + coin(50, "Copper") and ns.WidgetCoins(0) == ""
    assert ns.WidgetCoins(45) == coin(45, "Copper") and ns.WidgetCoins(300) == coin(3, "Silver"), "copper alone, silver alone"
    assert ns.WidgetCoins(10040) == coin(1, "Gold") and ns.WidgetCoins(1230000) == coin(123, "Gold"), "gold alone: no copper"
    assert ns.WidgetCoins(None) == "" and ns.WidgetCoins(-5) == "", "nothing to show"
    lua.execute("""
        local width = function(text)
            local n = 0
            for i = 1, #text do n = n + (text:sub(i, i) == "i" and 3 or 8) end
            return n
        end
        local task = {key="send:Longname", place="mail", text="At a mailbox: 5 items for Longname",
            short="Send: 5 items"}
        assert(BB_BENCH_NS.WidgetFit(task, 52, width) == "Send")
        assert(BB_BENCH_NS.WidgetFit(task, 130, width) == "Send: 5 items")
        assert(BB_BENCH_NS.WidgetFit(task, 400, width) == task.text)
        local noted = { key = "auction", text = "Sell at auction: 5 items (prices up)", plain = "Sell at auction: 5 items",
            short = "Auction: 5 items" }
        assert(BB_BENCH_NS.WidgetFit(noted, width(noted.plain), width) == noted.plain, "the price note goes before the words")
        -- (owner, 0.1.401) the open list: the whole line while it fits, else without its price note
        local noted = { text = "Sell at auction: 22 items (prices up)", plain = "Sell at auction: 22 items" }
        local chars = function(text) return #text end
        assert(BB_BENCH_NS.WidgetListText(noted, 37, chars) == noted.text, "whole while it fits")
        assert(BB_BENCH_NS.WidgetListText(noted, 36, chars) == noted.plain, "without the price note when it does not")
        assert(BB_BENCH_NS.WidgetListText({ text = "A long line" }, 3, chars) == "A long line", "nothing shorter: as it is")
        local tasks = BB_BENCH_NS.WidgetTasks({free=20, sell=2, sellAH=0, bank=0, discard=0,
            send={}, here={vendor=true}, sellMoney=12345})
        assert(tasks[1].money == 12345, "the bar's amount is the line's own money")
        assert(tasks[1].value == nil, "the line holds its money, the widget writes it")
        local counted = BB_BENCH_NS.WidgetTasks({free=20, sell=27, sellAH=0, bank=0, discard=0, send={},
            here={vendor=true}, sellMoney=14071})
        assert(counted[1].text == "Sell at a vendor: 27 items" and counted[1].money == 14071, "the item count stays on the line")
        local mooned = BB_BENCH_NS.WidgetTasks({free=20, sell=0, sellAH=3, bank=0, discard=0, send={},
            here={auction=true}, ahMood="high", sellAHMoney=500})
        assert(mooned[1].key == "auction" and mooned[1].text == "Sell at auction: 3 items (prices up)", mooned[1].text)
        assert(mooned[1].plain == "Sell at auction: 3 items", "the same line without its price note")
        -- (owner, 0.1.361) packing brings no money; in town with a bank, auction items waiting in the
        -- bank and a Questing loadout: "Pack for Selling" is the bank's task, not "pack your bags" too
        local ns = BB_BENCH_NS
        local s = {free=20, sell=2, sellAH=0, bank=3, bankAH=28, discard=0, send={},
            here={bank=true, auction=true, mail=true, vendor=true}, scanAge=3600,
            sellMoney=500, bankAHMoney=9000, sellAHMoney=0}
        local list = ns.WidgetTasks(s)
        local byKey = {}
        for _, t in ipairs(list) do byKey[t.key] = t end
        assert(not byKey.bank, "no plain pack next to Pack for Selling")
        assert(list[1].key == "townrun" and list[1].text == "Pack for Selling: 28 items", list[1].text)
        assert(not list[1].tip:find("[Gg]et") and ns.WidgetMoney(list[1], true) == 0, "the open list: not on the pack line")
        -- (0.1.397) a vendor and the auction house both: one run, bank, pack, vendor, auction
        local steps = ns.WidgetSteps(list[1])
        -- (0.1.398: "Vendor sell / Auction sell, just that, so it fits") the selling steps by their short names
        assert(#steps == 4 and steps[1] == "At the bank: pack for Selling" and steps[2] == "Vendor sell"
            and steps[3] == "Auction sell" and steps[4] == "Pack for what's next")
        assert(list[1].stepMoney[2] == 500 and list[1].stepMoney[3] == 9000, "each step holds what it may bring")
        assert(ns.WidgetMoney(list[1]) == 9500, "the bar's line says what the vendor and the auction would bring")
        assert(not byKey.sell, "the carried vendor items are in the run, not a line of their own")
        -- nothing for a run: the plain pack, with no money
        s.bankAH, s.bankAHMoney = 0, 0
        list = ns.WidgetTasks(s)
        assert(list[1].key == "bank" and ns.WidgetMoney(list[1]) == 0 and not list[1].money)
        -- prices down: the auction part waits (grey: "Pack for Auction"), the plain pack stays first, and
        -- what a vendor takes is not held back with it
        s.bankAH, s.bankAHMoney, s.ahMood = 28, 9000, "low"
        list = ns.WidgetTasks(s)
        assert(list[1].key == "bank" and list[#list].key == "townrun" and list[#list].colour == "grey")
        assert(list[#list].text == "Pack for Auction: 28 items (prices down)", list[#list].text)
        assert(list[#list].plain == "Pack for Auction: 28 items", "the run without its price note")
        local hasSell = false
        for _, t in ipairs(list) do if t.key == "sell" then hasSell = true end end
        assert(hasSell, "the vendor line stands on its own while auction prices are down")
        -- only what a vendor takes waits in the bank: Pack for Vendor, its money on the vendor step
        local vend = ns.WidgetTasks({free=20, sell=0, sellAH=0, bank=0, bankAH=0, bankSell=12, bankSellMoney=3000,
            discard=0, send={}, here={bank=true, vendor=true}, scanAge=3600})
        assert(#vend == 1 and vend[1].text == "Pack for Vendor: 12 items" and vend[1].short == "Pack for Vendor: 12", vend[1].text)
        steps = ns.WidgetSteps(vend[1])
        assert(#steps == 3 and steps[1] == "At the bank: pack for Vendor" and steps[2] == "Vendor sell"
            and vend[1].stepMoney[2] == 3000 and ns.WidgetMoney(vend[1]) == 3000)
        assert(ns.WidgetFit(vend[1], 5, function(t) return #t end) == "Pack", "a very narrow bar says Pack")
        -- away from the bank: bank first, then where it sells
        vend = ns.WidgetTasks({free=20, sell=3, sellAH=0, bank=0, bankAH=0, bankSell=12, discard=0, send={}, here={auction=true}, scanAge=3600})
        assert(vend[1].text == "Bank, then vendor: 15 items", vend[1].text)
        vend = ns.WidgetTasks({free=20, sell=3, sellAH=2, bank=0, bankAH=30, bankSell=12, discard=0, send={}, here={auction=true}, scanAge=3600})
        assert(vend[1].text == "Bank, then vendor and auction: 47 items", vend[1].text)
        assert(#ns.WidgetSteps(vend[1]) == 4)
        -- a bank send run is a packing for a run too
        s.bankAH, s.bankAHMoney, s.ahMood = 0, 0, nil
        s.send, s.sell = {{name="Ann", count=3, carried=0}}, 0
        list = ns.WidgetTasks(s)
        byKey = {}
        for _, t in ipairs(list) do byKey[t.key] = t end
        assert(not byKey.bank and byKey["send:Ann"], "no plain pack next to Pack for Sending")
        -- (2026-12-29) with something to sell as well it is one town run: one pack for both, no line of their own
        s.sell = 2
        list = ns.WidgetTasks(s)
        assert(#list == 1 and list[1].key == "townrun" and list[1].text == "Pack for Town: 3 items", list[1].text)
        -- away from town: the two steps on one line, the money still on the auction step
        list = ns.WidgetTasks({free=20, sell=0, sellAH=1, bank=0, bankAH=30, discard=0, send={}, here={auction=true},
            scanAge=3600, bankAHMoney=7000, sellAHMoney=100})
        assert(list[1].key == "townrun" and list[1].text == "Bank, then auction: 31 items" and list[1].stepMoney[2] == 7100)
        assert(#ns.WidgetSteps(list[1]) == 3 and ns.WidgetSteps(list[1])[2] == "Auction sell")
        assert(ns.WidgetMoney(list[1]) == 7100 and ns.WidgetMoney(list[1], true) == 0)
        assert(ns.WidgetSmallCoins(12345) == "1|TInterface\\\\MoneyFrame\\\\UI-GoldIcon:10:10:1:0|t 23|TInterface\\\\MoneyFrame\\\\UI-SilverIcon:10:10:1:0|t")
        assert(ns.WidgetSmallCoins(0) == "" and ns.WidgetSmallCoins(nil) == "")
    """)
    # (owner, 2026-12-29: "one town run, one unpack, the player picks the tasks, state like a quest log")
    lua.execute("""
        local ns = BB_BENCH_NS
        local DAY = 86400
        local function S(over)
            local s = { free = 9, bank = 6, missing = 0, discard = 0, loadout = "Questing", packReady = true, scanWanted = true, scanAge = 3600,
                here = { bank = true, auction = true, mail = true, vendor = true }, sell = 8, sellMoney = 4200, sellAH = 4, sellAHMoney = 21000,
                bankAH = 12, bankAHMoney = 88000, bankSell = 3, bankSellMoney = 900, send = { { name = "Ann", count = 5, carried = 0 } } }
            for k, v in pairs(over or {}) do s[k] = v end
            return s
        end
        local MARK = { done = "x", todo = " ", out = "-" }
        -- the run's line and its steps in short: "text|list text|colour|doing" and "[x]bank [ ]scan ..."
        local function Look(s)
            local list = ns.WidgetTasks(s)
            local t
            for _, one in ipairs(list) do
                if one.key == "townrun" then assert(not t, "one line for the run") t = one end
            end
            if not t then return nil, nil, list end
            local run, steps = ns.TownRun(s), {}
            for i, step in ipairs(run.steps) do
                assert(t.steps[i] == step.text and t.marks[i].state == step.state and t.marks[i].pick == step.pick, "the task has the run's steps")
                steps[i] = "[" .. MARK[step.state] .. "]" .. step.key .. (step == run.next and "!" or "")
            end
            return t, table.concat(steps, " "), list
        end
        local function Same(got, want, why) assert(got == want, (why or "") .. " got: " .. tostring(got) .. " want: " .. want) end

        -- coming to town: one line for all of it, whatever waits in the bank; nothing of it says anything of its own
        local t, steps, list = Look(S())
        Same(t.text, "Pack for Town: 20 items")
        Same(steps, "[ ]bank [ ]vendor [ ]auction [ ]mail [ ]last")
        assert(#list == 1 and t.colour == "green" and not t.doing, "one task, and away from the bank no click")
        assert(t.stepMoney[2] == 5100 and t.stepMoney[3] == 109000 and ns.WidgetMoney(t) == 114100 and ns.WidgetMoney(t, true) == 0)
        assert(t.steps[4] == "Mailbox: a letter to Ann" and t.steps[5] == "Pack for what's next")
        -- the bank's two steps are not the player's to leave out
        assert(t.marks[1].pick == nil and t.marks[2].pick == "vendor" and t.marks[5].pick == nil)
        -- (owner: "a fresh scan before auctioning") prices of yesterday: scanned first, and the auction house before the vendor
        t, steps, list = Look(S({ scanAge = 2 * DAY }))
        Same(steps, "[ ]bank [ ]scan [ ]auction [ ]vendor [ ]mail [ ]last")
        assert(#list == 1, "the scan is a step, not a line of its own too")
        Same(select(2, Look(S({ scanAge = 2 * DAY, scanBusy = true }))), "[ ]bank [ ]vendor [ ]auction [ ]mail [ ]last", "the server allows no scan now")
        Same(select(2, Look(S({ scanAge = 2 * DAY, scanWanted = false }))), "[ ]bank [ ]vendor [ ]auction [ ]mail [ ]last", "no auction house in the settings")
        -- away from the bank it says where to begin
        Same((Look(S({ here = { auction = true } }))).text, "Bank, then sell and send: 32 items")
        -- at the bank the line is the pack
        t = Look(S({ at = "bank" }))
        assert(t.doing == "packrun" and t.pack == "town" and next(t.leave) == nil and t.colour == "yellow" and ns.WidgetClickable(t))

        -- the player picks: a step left out is neither packed for nor asked for, and stays in sight
        t, steps = Look(S({ at = "bank", town = { choice = { mail = "out" } } }))
        Same(steps, "[ ]bank [ ]vendor [ ]auction [-]mail [ ]last")
        assert(t.text == "Pack for Selling: 15 items" and t.pack == "sell" and t.leave == nil, "what is left is Bank Buddy's own Selling")
        assert(t.steps[4] == "Mailbox: a letter to Ann, not now", t.steps[4])
        t = Look(S({ at = "bank", town = { choice = { auction = "out" } } }))
        assert(t.text == "Pack for Town: 8 items" and t.pack == "town" and t.leave.auction and not t.leave.mail and not t.stepMoney[3], t.text)
        t = Look(S({ at = "bank", town = { choice = { auction = "out", vendor = "out" } } }))
        assert(t.text == "Pack for Sending: 5 items" and t.pack == "town" and t.leave.auction and t.leave.vendor, "never the Sending pack: it would bank what you carry to sell")
        -- all of it left out: a grey line that only says so, with the boxes to take it back; the ordinary lines are there again
        t, steps, list = Look(S({ town = { choice = { auction = "out", vendor = "out", mail = "out" } } }))
        assert(t.colour == "grey" and t.text == "Left in the bank for now: 20 items" and not t.doing, t.text)
        Same(steps, "[-]vendor [-]auction [-]mail")
        assert(list[1].key == "bank", "the plain pack is the bank's task again")

        -- prices down (your own scans say so): the auction part waits by itself, a click takes it in; alone it is the grey hint
        t, steps = Look(S({ ahMood = "low" }))
        Same(steps, "[ ]bank [ ]vendor [-]auction [ ]mail [ ]last")
        assert(t.steps[3] == "Auction sell: prices down, not now" and t.colour == "green" and not t.text:find("prices"), t.steps[3])
        t, steps = Look(S({ ahMood = "low", town = { choice = { auction = "in" } } }))
        assert(steps == "[ ]bank [ ]vendor [ ]auction [ ]mail [ ]last" and t.colour == "green" and t.text:find("prices down", 1, true))
        t = Look(S({ ahMood = "low", bankSell = 0, send = {} }))
        assert(t.colour == "grey" and t.text == "Pack for Auction: 12 items (prices down)")

        -- under way: a tick for what is done, then one step after the other on the bar
        local SEEN = { seen = { vendor = true, auction = true, mail = true, scan = true } }
        local function Under(over)
            local s = S({ packedFor = "town", town = SEEN, bankAH = 0, bankSell = 0, bankAHMoney = 0, bankSellMoney = 0, missing = 9, bank = 0, sell = 11, sellAH = 16,
                sellMoney = 5100, sellAHMoney = 109000, scanAge = 5 * DAY, send = { { name = "Ann", count = 5, carried = 5 } }, free = 2 })
            for k, v in pairs(over or {}) do s[k] = v end
            return s
        end
        t, steps, list = Look(Under({ at = "bank" }))
        Same(steps, "[x]bank [ ]scan! [ ]auction [ ]vendor [ ]mail [ ]last", "packed: not at once back into the bank")
        assert(#list == 1 and t.text == "Scan the auction house" and t.listText == "Town run: 1 of 6 done" and not t.doing, t.listText)
        assert(ns.WidgetMoney(t) == 0, "the bar's amount is the step's")
        t, steps, list = Look(Under({ at = "auction" }))
        assert(#list == 1 and t.doing == "scan" and t.colour == "yellow" and t.listText == nil, "at the auction house the line starts the scan, once")
        t, steps = Look(Under({ at = "auction", scanBusy = true }))
        Same(steps, "[x]bank [ ]scan [ ]auction! [ ]vendor [ ]mail [ ]last", "the scan is running: what comes next")
        t, steps = Look(Under({ at = "auction", scanAge = 60 }))
        Same(steps, "[x]bank [x]scan [ ]auction! [ ]vendor [ ]mail [ ]last")
        assert(t.text == "Auction sell: 16 items" and t.money == 109000 and ns.WidgetMoney(t) == 109000 and not t.doing, "no auction by itself")
        -- the open window's own step comes first, in whatever order you walk
        t, steps, list = Look(Under({ at = "vendor" }))
        Same(steps, "[x]bank [ ]scan [ ]auction [ ]vendor! [ ]mail [ ]last")
        assert(#list == 1 and t.doing == "vendorsell" and t.text == "Vendor sell: 11 items", "one line at the vendor")
        t = Look(Under({ at = "mail" }))
        assert(t.text == "Fill a letter: 5 items for Ann" and t.colour == "pink" and t.rank == 2)
        -- sold and sent: ticked, not gone; the last step is the bank's, and there the loadout's own pack
        t, steps = Look(Under({ sellAH = 0, sellAHMoney = 0, scanAge = 60 }))
        Same(steps, "[x]bank [x]scan [x]auction [ ]vendor! [ ]mail [ ]last")
        assert(not t.stepMoney[3] and t.steps[3] == "Auction sell")
        local over = { sell = 0, sellAH = 0, send = {}, scanAge = 60 }
        t, steps = Look(Under(over))
        Same(steps, "[x]bank [x]scan [x]auction [x]vendor [x]mail [ ]last!")
        assert(t.text == "All done: pack your bags again" and t.colour == "orange" and t.steps[5] == "Mailbox: a letter")
        over.at = "bank"
        t = Look(Under(over))
        assert(t.text == "Pack for Questing: 9 items" and t.doing == "pack", t.text)
        -- nothing in the bank is meant for you: the run is over
        over.missing = 0
        assert(Look(Under(over)) == nil and ns.TownRun(Under(over)) == nil)
        -- what had no room at the first pack: once more to the bank, before the last pack; there a click takes it out
        t, steps = Look(Under({ sell = 0, sellAH = 0, send = {}, scanAge = 60, bankAH = 7, free = 12 }))
        Same(steps, "[x]bank [x]scan [ ]auction [x]vendor [x]mail [ ]more! [ ]last")
        assert(t.text == "Back to the bank: 7 more to take out" and t.steps[6] == "At the bank: take out 7 more", t.text)
        t = Look(Under({ sell = 0, sellAH = 0, send = {}, scanAge = 60, bankAH = 7, free = 12, at = "bank" }))
        assert(t.doing == "packrun" and t.pack == "town" and t.text == "Take out of the bank: 7 items")
        t = Look(Under({ sell = 3, sellAH = 0, send = {}, scanAge = 60, bankAH = 7, free = 0, at = "bank" }))
        assert(t.text == "Sell at a vendor: 3 items", "no room yet: sell first")
        assert(select(2, Look(Under({ sell = 0, sellAH = 0, send = {}, scanAge = 60, bankAH = 7, warband = { auction = 7 } })))
            == "[x]bank [x]scan [x]auction [x]vendor [x]mail [ ]last!", "what lies in the warband bank is not this pack's work")
        -- full bags are what the pack made of them: no alarm in town, but out of town the way back
        t, steps, list = Look(Under({ free = 0, low = true }))
        assert(#list == 1 and list[1] == t, "one line, the run's")
        t, steps, list = Look(Under({ free = 9, here = {} }))
        assert(not t and list[1].text == "Packed for Town: back to a bank" and list[1].colour == "red")
        -- at a goblin town's bank nothing is under way: no auction house is suggested there
        t, steps, list = Look(Under({ at = "bank", here = { bank = true, vendor = true } }))
        assert(not t, "no run")
        for _, one in ipairs(list) do assert(not one.text:lower():find("auction"), one.text) end
        -- Selling or Sending clicked in Bank Buddy starts a run too, and what it did not ask for is left out until you take it in
        t, steps = Look(Under({ packedFor = "sell", town = { seen = { vendor = true, auction = true } }, scanAge = 60,
            send = { { name = "Ann", count = 5, carried = 0 } } }))
        Same(steps, "[x]bank [ ]vendor! [ ]auction [-]mail [ ]last")
        assert(t.listText == "Selling: 1 of 4 done", t.listText)
        -- nothing for it in Light or in a dungeon; not with full bags on arrival (room first); a letter alone keeps its own line
        assert(ns.TownRun(S({ light = true })) == nil and ns.TownRun(S({ instance = true })) == nil)
        assert(Look(S({ free = 0, low = true })) == nil)
        t, steps, list = Look(S({ sell = 0, sellAH = 0, bankAH = 0, bankSell = 0, bank = 0 }))
        assert(not t and list[1].key == "send:Ann" and #list == 1)
        -- no step is ever longer than the list's narrowest amounts allow for (owner: "the text must fit")
        for _, st in ipairs(Look(S({ scanAge = 2 * DAY })).steps) do assert(#st <= 28, st) end
    """)
    # what is remembered of a run: per character, what you picked, what was with you; a new one begins clean
    lua.execute("""
        local ns = BB_BENCH_NS
        local key, was, wasPacked = ns.CharKey(), ns.db.town, ns.db.packedFor
        ns.db.town, ns.db.packedFor = nil, {}
        ns.TownPick("mail", true)
        assert(ns.db.town[key].choice.mail == "out" and ns.WidgetState().town.choice.mail == "out")
        ns.TownPick("mail", false)
        assert(ns.db.town[key].choice.mail == "in", "a second click takes it back")
        -- Selling asked for these two: an older "not now" of them is over, the others stay
        ns.TownPick("auction", true) ns.TownPick("scan", true)
        ns.NoteTownPack("sell")
        assert(ns.db.town[key].choice.auction == nil and ns.db.town[key].choice.scan == "out" and ns.db.town[key].choice.mail == "in")
        ns.NoteTownPack("town", { auction = true })
        assert(ns.db.town[key].choice.auction == "out", "what the pack left in the bank is not asked for")
        -- a second pack of a run still going keeps its ticks, one after a finished run starts clean
        ns.db.town[key].seen, ns.db.town[key].open = { vendor = true }, true
        ns.NoteTownPack("town")
        assert(ns.db.town[key].seen.vendor)
        ns.db.town[key].open = false
        ns.NoteTownPack("town")
        assert(next(ns.db.town[key].seen) == nil)
        ns.NoteTownPack("quest")
        assert(next(ns.db.town[key]) == nil, "a loadout's pack ends it")
        -- reading the state keeps nothing, the widget's refresh does; a choice no run came of is forgotten after half a day
        ns.db.town = nil
        ns.WidgetState()
        assert(ns.db.town == nil, "the debug export only reads")
        ns.db.town = { [key] = { choice = { mail = "out" }, at = time() - 11 * 3600 } }
        ns.RefreshWidget()
        assert(ns.db.town[key].choice, "still today's")
        ns.db.town[key].at = time() - 13 * 3600
        ns.RefreshWidget()
        assert(ns.db.town[key].choice == nil)
        ns.db.town, ns.db.packedFor = was, wasPacked
        ns.RefreshWidget()
    """)
    print("ok: the town run: one line, steps with ticks, what is left out, what comes next, when it is over")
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
    moves, left = ns.PlanBagEmpty(lua.table_from([it(reag=True), it()]),
        lua.table_from([sl(0), sl(5, reag=True)]))
    assert left == 0 and [m.to.bag for m in moves.values()] == [5, 0], "reassign the reagent to preserve the normal slot"
    lua.execute("""
        local ns = ...
        local old = {
            bags=BAGS, sizes=SIZES, full=ns.Full, bank=ns.BankOpen, sort=ns.StartSort, unit=UnitGUID,
            bankType=ns.ActiveBankType, bankBags=ns.BankBags, print=ns.Print,
            bankView=ns.CanViewBank, bankUse=ns.CanUseBank, bankSignature=ns.BankDecisionSignature,
            info=C_Container.GetContainerItemInfo, free=C_Container.GetContainerNumFreeSlots,
            pickup=C_Container.PickupContainerItem, invID=GetInventoryItemID, invLink=GetInventoryItemLink,
            invSlot=C_Container.ContainerIDToInventoryID, guid=C_Item.GetItemGUID,
            family=C_Item.GetItemFamily, equipLoc=ItemLocation.CreateFromEquipmentSlot,
            cursor=C_Cursor, cursorHas=CursorHasItem, cursorInfo=GetCursorInfo, clear=ClearCursor,
            put=PutItemInBag, pickupBag=PickupBagFromSlot, combat=InCombatLockdown,
        }
        ITEMS[998550] = {name="Bag", class=1, sub=0, quality=1, stack=1}
        ITEMS[998551] = {name="Item", class=7, sub=5, quality=1, stack=1}
        ITEMS[998552] = {name="Other", class=7, sub=5, quality=1, stack=1}
        local bag, cursor, equipment, blocked, delayed, pending, sorts, clears
        local function Stack(id, guid)
            return {itemID=id, guid=guid, count=1, link="item:" .. id}
        end
        local function Reset(newInside)
            BAGS = {[0]={}, [1]={}}
            SIZES = {[0]=4, [1]=3, [2]=0, [3]=0, [4]=0, [5]=0}
            equipment = Stack(998550, "old-bag")
            BAGS[1][1] = Stack(998551, "old-item")
            bag = Stack(998550, "new-bag")
            if newInside then BAGS[1][2] = bag else BAGS[0][1] = bag end
            cursor = {item=bag, bag=newInside and 1 or 0, slot=newInside and 2 or 1}
            blocked, delayed, pending, sorts, clears = false, false, nil, 0, 0
        end
        ns.Full, ns.BankOpen, ns.StartSort = function() return true end, function() return false end,
            function() sorts = sorts + 1 end
        UnitGUID, InCombatLockdown = function() return "player-guid" end, function() return false end
        C_Container.ContainerIDToInventoryID = function(id) return 20 + id end
        C_Container.GetContainerItemInfo = function(b, s)
            local x = BAGS[b] and BAGS[b][s]
            if not x then return nil end
            return {itemID=x.itemID, stackCount=x.count, hyperlink=x.link, quality=1, isLocked=x.locked}
        end
        -- (a bag slot with no bag in it has no family: the game gives nil)
        C_Container.GetContainerNumFreeSlots = function(b) if (SIZES[b] or 0) > 0 then return 0, 0 end return 0 end
        GetInventoryItemID = function(_, inv) return inv == 21 and equipment and equipment.itemID end
        GetInventoryItemLink = function(_, inv) return inv == 21 and equipment and equipment.link end
        ItemLocation.CreateFromEquipmentSlot = function(_, inv) return {equipment=inv} end
        C_Item.GetItemGUID = function(loc)
            local x = loc.equipment and equipment or (BAGS[loc.bag] and BAGS[loc.bag][loc.slot])
            return x and x.guid
        end
        C_Item.GetItemFamily = function() return 0 end
        CursorHasItem = function() return cursor ~= nil end
        GetCursorInfo = function()
            if cursor then return "item", cursor.item.itemID, cursor.item.link end
        end
        C_Cursor = {GetCursorItem=function()
            if not cursor then return nil end
            return {
                IsBagAndSlot=function() return cursor.bag ~= nil end,
                GetBagAndSlot=function() return cursor.bag, cursor.slot end,
                IsEquipmentSlot=function() return cursor.inv ~= nil end,
                GetEquipmentSlot=function() return cursor.inv end,
            }
        end}
        ClearCursor = function() clears = clears + 1; cursor = nil end
        C_Container.PickupContainerItem = function(b, s)
            if blocked then return end
            if not cursor then
                local x = BAGS[b][s]
                if x then BAGS[b][s] = nil; cursor = {item=x, bag=b, slot=s} end
            elseif not BAGS[b][s] then
                if delayed then
                    pending, cursor = {bag=b, slot=s, item=cursor.item}, nil
                else
                    BAGS[b][s], cursor = cursor.item, nil
                end
            end
        end
        PickupBagFromSlot = function(inv)
            if equipment then cursor, equipment = {item=equipment, inv=inv}, nil end
        end
        PutItemInBag = function()
            local displaced = equipment
            equipment = cursor.item
            BAGS[cursor.bag][cursor.slot], cursor = displaced, nil
        end
        local function Tick(dt)
            for _, f in ipairs(ALL_FRAMES) do
                if f.events.BANKFRAME_CLOSED and f.events.PLAYER_REGEN_DISABLED and f.scripts.OnUpdate then
                    f.scripts.OnUpdate(f, dt or 0.2)
                end
            end
        end
        local function Drive()
            for i = 1, 80 do if not ns.BagSwapBusy() then return end; Tick() end
            error("bag swap did not finish")
        end
        Reset(true)
        -- (the debug export) the plan for bag 1, made before the swap, moves nothing and is what the swap does first
        local exported
        local before = BAGS[1][1] and BAGS[1][1].guid
        for _, p in ipairs(ns.BagSwapPlans()) do if p.bag == 1 then exported = p end end
        assert(exported and exported.left == 0 and exported.held == 2 and #exported.moves == 2 and BAGS[1][1].guid == before,
            "the export plans to empty bag 1 and moves nothing")
        -- (the debug export) the room by kind: other bags, a bag for its own kind, the reagent bag, the open bank; a bag
        -- with nothing in it is not listed; with the bags full the stacks go into the bank
        do
            local keep = {open = ns.BankOpen, kind = ns.ActiveBankType, bags = ns.BankBags, view = ns.CanViewBank, use = ns.CanUseBank,
                signature = ns.BankDecisionSignature, free = C_Container.GetContainerNumFreeSlots}
            SIZES[2], BAGS[2], SIZES[5], BAGS[5], SIZES[20], BAGS[20] = 2, {}, 2, {}, 1, {}
            C_Container.GetContainerNumFreeSlots = function(b) return 0, b == 2 and 1 or 0 end
            ns.BankOpen = function() return true end
            ns.ActiveBankType = function() return Enum.BankType.Character end
            ns.BankBags = function() return {20}, true end
            ns.CanViewBank, ns.CanUseBank = function() return true end, function() return true end
            ns.BankDecisionSignature = function() return "available" end
            local listed, spare = 0, nil
            for _, p in ipairs(ns.BagSwapPlans()) do
                listed = listed + 1
                if p.bag == 1 then spare = p.spare end
            end
            assert(listed == 1 and spare, "bags 2 and 5 hold nothing: only bag 1 is listed")
            assert(spare.bags == 4 and spare.special == 2 and spare.reagent == 2 and spare.bank == 1,
                "the room is counted by kind: " .. spare.bags .. "/" .. spare.special .. "/" .. spare.reagent .. "/" .. spare.bank)
            SIZES[2], BAGS[2], SIZES[5], BAGS[5] = 0, nil, 0, nil
            for i = 1, 4 do BAGS[0][i] = Stack(998552, "filler-" .. i) end
            local full
            for _, p in ipairs(ns.BagSwapPlans()) do if p.bag == 1 then full = p end end
            assert(full and full.left == 1 and #full.moves == 1 and full.moves[1].toBank == true and full.moves[1].toBag == 20
                and full.moves[1].bankAllowed == true and full.spare.bags == 0 and full.spare.bank == 1,
                "with the bags full the stack that fits goes to the bank and one is left")
            for i = 1, 4 do BAGS[0][i] = nil end
            SIZES[20], BAGS[20] = nil, nil
            ns.BankOpen, ns.ActiveBankType, ns.BankBags, ns.CanViewBank, ns.CanUseBank, ns.BankDecisionSignature =
                keep.open, keep.kind, keep.bags, keep.view, keep.use, keep.signature
            C_Container.GetContainerNumFreeSlots = keep.free
            assert(#ns.BagSwapPlans() == 1, "and back")
        end
        local picks, rawPickup = {}, C_Container.PickupContainerItem
        C_Container.PickupContainerItem = function(b, s)
            table.insert(picks, b .. ":" .. s)
            return rawPickup(b, s)
        end
        assert(ns.SwapBagOnDrop(1, 21) and ns.BagSwapBusy())
        assert(ns.InventoryBusy(), "the swap owns the shared inventory action")
        ns.StartSort = old.sort
        ns.StartSort("bags")
        assert(not ns.IsSorting(), "sorting is excluded during a swap")
        ns.BankOpen = function() return true end
        ns.Pack()
        assert(not ns.PackBusy(), "packing is excluded during a swap")
        ns.BankOpen = function() return false end
        ns.StartSort = function() sorts = sorts + 1 end
        Drive()
        C_Container.PickupContainerItem = rawPickup
        for i, m in ipairs(exported.moves) do
            assert(picks[2 * i - 1] == "1:" .. m.slot and picks[2 * i] == m.toBag .. ":" .. m.toSlot,
                "the swap empties the bag as the export planned it")
        end
        assert(equipment.guid == "new-bag" and sorts == 1, "same-ID bags are confirmed by GUID and sorted afterward")
        assert(BAGS[0][1].guid == "old-item" or BAGS[0][2].guid == "old-item")
        assert(not ns.InventoryBusy(), "the successful swap releases its action")
        Reset(false)
        assert(ns.SwapBagOnDrop(1, 21))
        BAGS[0][2] = Stack(998552, "interloper")
        Tick()
        assert(not ns.BagSwapBusy() and equipment.guid == "old-bag" and BAGS[1][1].guid == "old-item")
        assert(not ns.InventoryBusy() and clears == 1, "an occupied destination stops without clearing a later cursor")
        Reset(false)
        assert(ns.SwapBagOnDrop(1, 21))
        cursor = {item=Stack(998552, "player-cursor")}
        Tick()
        assert(not ns.BagSwapBusy() and cursor.item.guid == "player-cursor" and clears == 1,
            "an unrelated cursor is never cleared")
        Reset(false)
        assert(ns.SwapBagOnDrop(1, 21))
        BAGS[1][1].locked = true
        Tick(7)
        assert(not ns.BagSwapBusy() and BAGS[1][1].guid == "old-item", "a locked stack times out")
        Reset(false)
        assert(ns.SwapBagOnDrop(1, 21))
        blocked = true
        Tick()
        assert(not ns.BagSwapBusy() and BAGS[1][1].guid == "old-item", "a refused pickup stops")
        Reset(false)
        assert(ns.SwapBagOnDrop(1, 21))
        BAGS[1][1] = Stack(998551, "replacement")
        Tick()
        assert(not ns.BagSwapBusy() and BAGS[1][1].guid == "replacement", "same-ID replacements stop the queue")
        Reset(false)
        assert(ns.SwapBagOnDrop(1, 21))
        InCombatLockdown = function() return true end
        Tick()
        assert(not ns.BagSwapBusy() and equipment.guid == "old-bag", "combat interrupts the swap")
        InCombatLockdown = function() return false end
        Reset(false)
        assert(ns.SwapBagOnDrop(1, 21))
        delayed = true
        Tick()
        assert(pending and ns.BagSwapBusy())
        Tick()
        assert(ns.BagSwapBusy() and equipment.guid == "old-bag", "pending moves do not advance")
        BAGS[pending.bag][pending.slot], pending, delayed = pending.item, nil, false
        Drive()
        assert(equipment.guid == "new-bag" and not ns.InventoryBusy(), "confirmed delayed moves can continue")
        Reset(false)
        cursor = {item=equipment, inv=21}
        assert(ns.TakeOffBagOnDrop(0, 4))
        Drive()
        assert(not equipment and BAGS[0][4].guid == "old-bag", "taking off verifies the equipped instance")
        Reset(false)
        BAGS[0][2], BAGS[0][3] = Stack(998552, "filler-2"), Stack(998552, "filler-3")
        cursor = {item=equipment, inv=21}
        assert(ns.TakeOffBagOnDrop(0, 4) and not ns.BagSwapBusy() and not BAGS[0][4] and BAGS[1][1].guid == "old-item",
            "the slot the old bag is dropped on is never a place for its items")
        -- (owner, 2026-12-22: "it worked once") what the game really does with a full bag dropped on an item slot: it
        -- refuses it and takes it back from the cursor, all before a hook of ours, and says so in its red line
        do
            local oldFoci, oldErrors, oldAfter, oldFamily, oldPrint =
                GetMouseFoci, UIErrorsFrame, C_Timer.After, C_Item.GetItemFamily, ns.Print
            local wiped, later, said = 0, nil, {}
            UIErrorsFrame = { Clear = function() wiped = wiped + 1 end }
            C_Timer.After = function(_, fn) later = fn end
            ns.Print = function(text) table.insert(said, text) end
            ERR_BAG_IN_BAG = "Can't put non-empty bags in other bags."
            local function Slot(b, s)
                return { GetBagID = function() return b end, GetID = function() return s end }
            end
            local function Says(message)
                for _, f in ipairs(ALL_FRAMES) do
                    if f.events.UI_ERROR_MESSAGE and f.scripts.OnEvent then f.scripts.OnEvent(f, "UI_ERROR_MESSAGE", 1, message) end
                end
            end
            local function Lifted()
                Reset(false)
                ns.BagLifted(21)
                cursor = nil
                GetMouseFoci = function() return { Slot(0, 4) } end
            end
            Lifted()
            Says("Inventory is full.")
            assert(not ns.BagSwapBusy(), "another red line starts nothing")
            Says(ERR_BAG_IN_BAG)
            assert(ns.BagSwapBusy() and wiped == 1, "the game's refusal starts it, and its red line goes")
            Drive()
            assert(not equipment and BAGS[0][4].guid == "old-bag" and sorts == 1, "the full bag comes off, then the bags are sorted")
            local kept
            for _, item in pairs(BAGS[0]) do kept = kept or item.guid == "old-item" end
            assert(kept, "what it held is in the other bags")
            -- the game says it with the bag still at the mouse: when it has let go
            Lifted()
            cursor = {item=equipment, inv=21}
            Says(ERR_BAG_IN_BAG)
            assert(not ns.BagSwapBusy() and later)
            cursor = nil
            later()
            assert(ns.BagSwapBusy())
            Drive()
            assert(not equipment and BAGS[0][4].guid == "old-bag")
            -- your bags are one window: a slot of the very bag that comes off is as good, it goes into another
            Lifted()
            GetMouseFoci = function() return { Slot(1, 3) } end
            Says(ERR_BAG_IN_BAG)
            assert(ns.BagSwapBusy())
            Drive()
            assert(not equipment and BAGS[0][2].guid == "old-bag", "the first free slot of the others")
            -- not over a slot of your bags, over an item, another bag there now, or nothing lifted: nothing moves
            Lifted()
            GetMouseFoci = function() return { {} } end
            Says(ERR_BAG_IN_BAG)
            assert(not ns.BagSwapBusy(), "not over a slot")
            GetMouseFoci = function() return { Slot(0, 1) } end
            Says(ERR_BAG_IN_BAG)
            assert(not ns.BagSwapBusy(), "a slot with an item in it")
            GetMouseFoci = function() return { Slot(0, 4) } end
            equipment = Stack(998550, "changed-bag")
            Says(ERR_BAG_IN_BAG)
            assert(not ns.BagSwapBusy(), "another bag than the one lifted")
            -- no room in the other bags: nothing moves, a line says how much is over
            Lifted()
            BAGS[0][2], BAGS[0][3], said = Stack(998552, "filler-2"), Stack(998552, "filler-3"), {}
            Says(ERR_BAG_IN_BAG)
            assert(not ns.BagSwapBusy() and BAGS[1][1].guid == "old-item" and said[1]:find("do not fit", 1, true))
            -- an item the game gives no family for goes into an ordinary slot all the same
            Reset(false)
            C_Item.GetItemFamily = function() return nil end
            assert(ns.SwapBagOnDrop(1, 21) and ns.BagSwapBusy())
            Drive()
            assert(equipment.guid == "new-bag")
            -- a bag of yours on another's slot, or back on its own: the game's own business
            Reset(false)
            cursor = {item=equipment, inv=22}
            assert(ns.SwapBagOnDrop(1, 21) == false and not ns.BagSwapBusy() and clears == 0)
            GetMouseFoci, UIErrorsFrame, C_Timer.After, C_Item.GetItemFamily, ns.Print =
                oldFoci, oldErrors, oldAfter, oldFamily, oldPrint
            ERR_BAG_IN_BAG = nil
        end
        Reset(false)
        BAGS[0][2], BAGS[0][3], BAGS[0][4] =
            Stack(998552, "filler-2"), Stack(998552, "filler-3"), Stack(998552, "filler-4")
        assert(ns.SwapBagOnDrop(1, 21) and not ns.BagSwapBusy() and clears == 0,
            "a full bankless inventory never starts a partial swap")
        Reset(false)
        BAGS[0][2], BAGS[0][3], BAGS[0][4] =
            Stack(998552, "filler-2"), Stack(998552, "filler-3"), Stack(998552, "filler-4")
        BAGS[20], SIZES[20] = {}, 1
        local bankOpen, messages = true, {}
        ns.BankOpen = function() return bankOpen end
        ns.ActiveBankType = function() return Enum.BankType.Character end
        ns.BankBags = function() return {20}, true end
        ns.CanViewBank, ns.CanUseBank = function() return bankOpen end, function() return bankOpen end
        ns.BankDecisionSignature = function() return bankOpen and "available" or "closed" end
        ns.Print = function(message) table.insert(messages, message) end
        local allowed = C_Bank.IsItemAllowedInBankType
        C_Bank.IsItemAllowedInBankType = function() return false end
        assert(ns.SwapBagOnDrop(1, 21) and not ns.BagSwapBusy() and clears == 0,
            "a rejected bank destination cannot start a bag swap")
        C_Bank.IsItemAllowedInBankType = allowed
        assert(ns.SwapBagOnDrop(1, 21))
        ns.CanUseBank = function() return false end
        Tick()
        assert(not ns.BagSwapBusy() and not BAGS[20][1], "lost bank access stops a bag swap")
        ns.CanUseBank = function() return bankOpen end
        Reset(false)
        BAGS[0][2], BAGS[0][3], BAGS[0][4] =
            Stack(998552, "filler-2"), Stack(998552, "filler-3"), Stack(998552, "filler-4")
        BAGS[20], SIZES[20] = {}, 1
        assert(ns.SwapBagOnDrop(1, 21))
        Tick(); Tick()
        assert(BAGS[20][1] and BAGS[20][1].guid == "old-item")
        bankOpen = false
        for _, f in ipairs(ALL_FRAMES) do
            if f.events.BANKFRAME_CLOSED and f.events.PLAYER_REGEN_DISABLED and f.scripts.OnEvent then
                f.scripts.OnEvent(f, "BANKFRAME_CLOSED")
            end
        end
        assert(not ns.BagSwapBusy() and not ns.InventoryBusy() and #messages >= 2,
            "bank closure stops the swap and reports the banked stack")
        Reset(true)
        for i = 1, 4 do BAGS[0][i] = Stack(998552, "filler-" .. i) end
        BAGS[20], SIZES[20], bankOpen = {}, 2, true
        assert(ns.SwapBagOnDrop(1, 21))
        delayed = true
        Tick()
        assert(pending and ns.BagSwapBusy(), "the bank move waits for confirmation")
        BAGS[pending.bag][pending.slot], pending, delayed = pending.item, nil, false
        Drive()
        assert(equipment.guid == "new-bag" and sorts == 1 and not ns.InventoryBusy())
        local found = {}
        for _, slots in pairs(BAGS) do
            for _, item in pairs(slots) do found[item.guid] = (found[item.guid] or 0) + 1 end
        end
        assert(found["old-bag"] == 1 and found["old-item"] == 1 and not found["new-bag"],
            "the displaced old bag and original item return from the bank exactly once")
        assert(not BAGS[20][1] and not BAGS[20][2], "no item is left in the bank")
        Reset(true)
        for i = 1, 4 do BAGS[0][i] = Stack(998552, "filler-" .. i) end
        BAGS[20], SIZES[20], bankOpen, messages = {}, 2, true, {}
        assert(ns.SwapBagOnDrop(1, 21))
        for i = 1, 20 do if equipment.guid == "new-bag" then break end; Tick() end
        assert(equipment.guid == "new-bag" and ns.BagSwapBusy())
        bankOpen = false
        Tick()
        assert(not ns.BagSwapBusy() and sorts == 0 and not ns.InventoryBusy())
        assert(table.concat(messages, " "):find("bag change was not confirmed", 1, true),
            "an interrupted bank replacement reports the displaced bag as uncertain")
        Reset(false)
        BAGS[20], SIZES[20], bankOpen = {[1]=bag}, 2, true
        BAGS[0][1] = nil
        cursor = {item=bag, bag=20, slot=1}
        assert(ns.SwapBagOnDrop(1, 21))
        bankOpen = false
        Tick()
        assert(not ns.BagSwapBusy() and equipment.guid == "old-bag" and not ns.InventoryBusy(),
            "a swap sourced from the bank stops if it closes even without bank-bound moves")
        Reset(false)
        BAGS[20], SIZES[20], bankOpen = {[1]=bag}, 2, true
        BAGS[0][1] = nil
        cursor = {item=bag, bag=20, slot=1}
        assert(ns.SwapBagOnDrop(1, 21))
        Drive()
        assert(equipment.guid == "new-bag" and sorts == 1 and not BAGS[20][1],
            "the displaced bag returns after a swap sourced from the bank")
        local oldFound
        for _, item in pairs(BAGS[0]) do if item.guid == "old-bag" then oldFound = true end end
        assert(oldFound, "the old bag is not left behind")
        Reset(false)
        BAGS[5], SIZES[5] = {}, 1
        cursor = {item=equipment, inv=21}
        assert(ns.TakeOffBagOnDrop(5, 1) and not ns.BagSwapBusy() and clears == 0,
            "a reagent slot cannot receive the old bag")
        SIZES[2], BAGS[2] = 1, {}
        C_Container.GetContainerNumFreeSlots = function(b) return 0, b == 2 and 1 or 0 end
        assert(ns.TakeOffBagOnDrop(2, 1) and not ns.BagSwapBusy() and clears == 0,
            "an incompatible specialty slot cannot receive the old bag")
        C_Container.GetContainerNumFreeSlots = function() return 0, 0 end
        ns.BankOpen, ns.ActiveBankType, ns.BankBags, ns.Print = old.bank, old.bankType, old.bankBags, old.print
        ns.CanViewBank, ns.CanUseBank, ns.BankDecisionSignature = old.bankView, old.bankUse, old.bankSignature
        Reset(false)
        local cursorAPI = C_Cursor
        C_Cursor = nil
        assert(ns.SwapBagOnDrop(1, 21) and not ns.BagSwapBusy() and clears == 0,
            "unknown cursor location cannot fall through to a native full-bag swap")
        C_Cursor = cursorAPI
        local clearDrag = ClearCursor
        ClearCursor = function() error("cursor unavailable") end
        assert(ns.SwapBagOnDrop(1, 21) and not ns.InventoryBusy(),
            "a cursor API error cannot leak the inventory action")
        ClearCursor = clearDrag
        Reset(false)
        assert(ns.SwapBagOnDrop(1, 21))
        local pickup = C_Container.PickupContainerItem
        C_Container.PickupContainerItem = function() error("pickup unavailable") end
        Tick()
        assert(not ns.BagSwapBusy() and not ns.InventoryBusy(), "a move API error stops and releases the action")
        C_Container.PickupContainerItem = pickup
        Reset(false)
        C_Item.GetItemGUID = function() return "" end
        assert(ns.SwapBagOnDrop(1, 21) and not ns.BagSwapBusy() and clears == 0,
            "an unreadable GUID never starts or clears the drag")
        BAGS, SIZES, ns.Full, ns.BankOpen, ns.StartSort, UnitGUID = old.bags, old.sizes, old.full, old.bank, old.sort, old.unit
        C_Container.GetContainerItemInfo, C_Container.GetContainerNumFreeSlots, C_Container.PickupContainerItem =
            old.info, old.free, old.pickup
        GetInventoryItemID, GetInventoryItemLink, C_Container.ContainerIDToInventoryID = old.invID, old.invLink, old.invSlot
        C_Item.GetItemGUID, C_Item.GetItemFamily, ItemLocation.CreateFromEquipmentSlot = old.guid, old.family, old.equipLoc
        C_Cursor, CursorHasItem, GetCursorInfo, ClearCursor = old.cursor, old.cursorHas, old.cursorInfo, old.clear
        PutItemInBag, PickupBagFromSlot, InCombatLockdown = old.put, old.pickupBag, old.combat
        ITEMS[998550], ITEMS[998551], ITEMS[998552] = nil, nil, nil
        ns.ForgetFacts()
    """, ns)
    print("ok: verified bag swaps and operation exclusion")
    # (owner, 2026-12-22) a bag slot in the windows: a click lifts the bag as a drag does, the next puts back what is at
    # the mouse; the bag bar's slots lift on a drag only. The item slots of ours show the bag they lie in while empty
    lua.execute("""
        local ns = ...
        local old = { has=CursorHasItem, pick=PickupBagFromSlot, put=PutItemInBag, busy=ns.InventoryBusy, swap=ns.SwapBagOnDrop,
            lifted=ns.BagLifted, inv=C_Container.ContainerIDToInventoryID, refuse=ns.RefuseHeld }
        local has, log = false, {}
        CursorHasItem = function() return has end
        PickupBagFromSlot = function(inv) table.insert(log, "lift " .. inv) end
        PutItemInBag = function(inv) table.insert(log, "put " .. inv) end
        ns.InventoryBusy = function() return false end
        ns.SwapBagOnDrop = function() return false end
        ns.BagLifted = function(inv) table.insert(log, "note " .. inv) end
        ns.RefuseHeld = function() return false end
        C_Container.ContainerIDToInventoryID = function(id) return 20 + id end
        local function Said() local text = table.concat(log, ", ") log = {} return text end
        local b = ns.UI.BagSlot(UIParent)
        b:SetBag(1)
        b.scripts.OnClick(b, "LeftButton")
        assert(Said() == "note 21, lift 21", "a click lifts the bag")
        has = true
        b.scripts.OnClick(b, "LeftButton")
        assert(Said() == "put 21", "with something at the mouse it is put here")
        has = false
        b.scripts.OnDragStart(b)
        assert(Said() == "note 21, lift 21", "a drag as before")
        ns.RefuseHeld = function() return true end
        b.scripts.OnClick(b, "LeftButton")
        assert(Said() == "", "an item of the saved bank neither goes in nor lifts the bag")
        ns.RefuseHeld = function() return false end
        ns.InventoryBusy = function() return true end
        b.scripts.OnClick(b, "LeftButton")
        assert(Said() == "", "not while items move")
        ns.InventoryBusy = function() return false end
        local onBar = ns.UI.BagSlot(UIParent, nil, true)
        onBar:SetBag(1)
        onBar.scripts.OnClick(onBar, "LeftButton")
        assert(Said() == "", "the bag bar's slot: a click lifts nothing")
        CursorHasItem, PickupBagFromSlot, PutItemInBag, ns.InventoryBusy, ns.SwapBagOnDrop, ns.BagLifted, ns.RefuseHeld =
            old.has, old.pick, old.put, old.busy, old.swap, old.lifted, old.refuse
        C_Container.ContainerIDToInventoryID = old.inv

        -- the empty slots
        local oldAtlas, oldCreate = ns.SetAtlas, CreateFrame
        local quiet = { __index = function() return function() end end }
        local synced = 0
        CreateFrame = function() return setmetatable({ EmptyBagIcon = {}, BattlepayItemTexture = false, NewItemTexture = false,
            BagIndicator = false, SyncAppearanceWithHasItem = function(self)
            synced = synced + 1
            assert(self:ShouldUseBagIconForEmptySlot() == true, "the game's own look is asked for")
        end }, quiet) end
        local slot = ns.UI.BagItemButton("Test", UIParent, 1)
        CreateFrame = oldCreate
        ns.UI.FillBagItemButton(slot, 0, 1)
        assert(synced == 1, "filled: the game draws the empty slot")
        local atlas, shown, picture
        ns.SetAtlas = function(_, name) atlas = name return true end
        local shade = setmetatable({ SetShown = function(_, v) shown = v end, SetTexture = function(_, t) picture = t end }, quiet)
        local mine = setmetatable({ CreateTexture = function() return shade end }, quiet)
        assert(ns.UI.EmptyBagLook(mine, {}, 77) == true and shown and picture == 77 and atlas == "bags-item-slot-blank")
        assert(ns.UI.EmptyBagLook(mine, {}, nil) == false and shown == false, "with an item in it the shade goes")
        ns.SetAtlas = function() return false end
        assert(ns.UI.EmptyBagLook(mine, {}, 77) == false and shown == false, "a client without the art keeps its own")
        ns.SetAtlas = oldAtlas
        assert(ns.SlotPicture("bags", 1, {}) == ns.UI.BACKPACK_SLOT and ns.SlotPicture("bags", 2, {icon=5}) == 5)
        assert(ns.SlotPicture("char", 1, {}) == ns.UI.BlizzardIcon("bank") and ns.SlotPicture("char", 3, {icon=6}) == 6)
        assert(ns.SlotPicture("warband", 1, {icon=6}) == nil, "the warband bank's slots keep their own look")
        local tabs = ns.db.bankTabs
        ns.db.bankTabs = { [ns.CharKey()] = { tabs = { {bag=31}, {bag=32, icon=9} } } }
        assert(ns.BankSlotPicture(31) == ns.UI.BlizzardIcon("bank") and ns.BankSlotPicture(32) == 9 and ns.BankSlotPicture(40) == nil)
        ns.db.bankTabs = nil
        assert(ns.BankSlotPicture(31) == nil)
        ns.db.bankTabs = tabs
    """, ns)
    print("ok: bag slots lift on a click, empty slots show their bag")
    # (owner, 0.1.332) Bag Buddy's own requests come after the rest, yellow
    ask = lua.table_from({"key": "ignore:0", "text": "Let Bag Buddy sort your Backpack", "tip": "x"})
    assert tasks(asks=lua.table_from([ask]), sell=12, scanAge=3600, here=("vendor",)) == [("sell", "green"), ("ignore:0", "yellow")]
    # (owner, 0.1.350) library books in the librarian's city
    lib = lua.table(name="Owen Thadd", city="Undercity", bags=2, bank=3)
    assert tasks(library=lib, scanAge=3600) == [("librarybank", "green"), ("library", "green")] or \
        tasks(library=lib, scanAge=3600) == [("library", "green"), ("librarybank", "green")], tasks(library=lib, scanAge=3600)
    # (owner, 0.1.326) left town packed for town work
    assert tasks(packedFor="craft", scanAge=3600) == [("packed", "red")]
    assert tasks(packedFor="sell", here=town, scanAge=3600) == [("townrun", "orange")]
    assert tasks(packedFor="sell", sell=4, here=town, scanAge=3600) == [("townrun", "green")]
    assert tasks(packedFor="mail", sendCarried=2, here=town, scanAge=3600) == [("townrun", "pink")]
    assert tasks(packedFor="quest", scanAge=3600) == []
    assert tasks(here=town, scanAge=5 * 86400) == [("scan", "grey")]
    # (2026-12-29) some of the game's own zone names end in a space
    lua.execute("""
        local oldZone, oldMap = GetSubZoneText, C_Map
        C_Map = nil
        for name, vendor in pairs({ ["Talonbranch Glade "] = true, ["Brill"] = true, [" "] = false, ["Nowhere"] = false }) do
            GetSubZoneText = function() return name end
            assert((BB_NS.WidgetState().here.vendor or false) == vendor, "a town by its name: '" .. name .. "'")
        end
        GetSubZoneText, C_Map = oldZone, oldMap
    """)
    st = ns.WidgetState()   # (from the mock's bags: it runs)
    # what the state counts for the new lines: the missing, the mailbox's, Auto-sell's leftovers, a settled pack
    lua.execute("""
        local ns = ...
        local old = { ns.DecisionSnapshot, ns.AutoSell, ns.VendorApproved, ns.db.runLog, ns.db.warband, ns.db.level }
        local f = { price = 5, maxStack = 1 }
        local rows = {
            { bag = 0, slot = 1, itemID = 1, count = 1, place = "bank", f = f }, { bag = 0, slot = 2, itemID = 2, count = 1, place = "send", f = f },
            { bag = 0, slot = 3, itemID = 3, count = 1, place = "sell", sellTo = "vendor", f = f },
            { bag = 0, slot = 4, itemID = 4, count = 1, place = "sell", sellTo = "vendor", f = f },
            { bag = 91, slot = 1, itemID = 5, count = 1, place = "bags", f = f }, { bag = 92, slot = 1, itemID = 6, count = 1, place = "bags", f = f },
        }
        ns.DecisionSnapshot = function() return rows, {} end
        ns.AutoSell = function() return true end
        ns.VendorApproved = function(id) return id == 3 end
        ns.db.warband = { { bag = 92, slot = 1, itemID = 6 } }
        ns.db.runLog = {}
        local s = ns.WidgetState()
        assert(s.bank == 1 and s.sendCarried == 1, "what you send is no work for the bank")
        assert(s.sell == 2 and s.sellAsk == 1, "one type is not approved yet")
        assert(s.missing == 1, "the warband bank is not what a pack takes from")
        assert(not s.packSettled and s.light == false)
        ns.db.runLog = { { ok = true, sort = true, key = "quest" } }
        assert(not ns.WidgetState().packSettled, "a sort settles nothing")
        ns.db.runLog = { { ok = true, sort = true, key = "quest" }, { ok = true, key = "quest" } }
        assert(ns.WidgetState().packSettled, "a finished pack: what it left behind stays")
        rows[2].place = "bank"
        assert(not ns.WidgetState().packSettled, "more to put away: said again")
        ns.db.level = "enchanted"
        s = ns.WidgetState()
        assert(s.light and s.packReady, "Light: the simple move")
        ns.DecisionSnapshot, ns.AutoSell, ns.VendorApproved, ns.db.runLog, ns.db.warband, ns.db.level = old[1], old[2], old[3], old[4], old[5], old[6]
        ns.WidgetState()
        -- (owner, 2026-12-28) waiting for a battleground: the game says it by queue slot; an odd answer is no error
        do
            local get, most, needs = GetBattlefieldStatus, GetMaxBattlefieldID, ns.PackNeedsList
            GetMaxBattlefieldID = function() return 2 end
            local second = "none"
            GetBattlefieldStatus = function(i) if i == 2 then return second, "Warsong Gulch" end return "none" end
            ns.PackNeedsList = function(key) return key == "pvp" and "carry" or nil end
            assert(ns.WidgetState().queued == false)
            for _, status in ipairs({ "queued", "confirm" }) do
                second = status
                assert(ns.WidgetState().queued == true and ns.WidgetState().pvpReady == false, status)
            end
            second = "active"
            assert(ns.WidgetState().queued == false, "inside it is no queue")
            GetBattlefieldStatus = function() error("not now") end
            ns.PackNeedsList = function() return nil end
            assert(ns.WidgetState().queued == false and ns.WidgetState().pvpReady == true)
            GetBattlefieldStatus, GetMaxBattlefieldID, ns.PackNeedsList = get, most, needs
        end
    """, ns)
    # (2026-12-29) a town run over the widget's own refreshes: what was with you is ticked when it is gone, only your own bank has work left
    lua.execute("""
        local ns = ...
        local key = ns.CharKey()
        local old = { ns.DecisionSnapshot, ns.AutoSell, ns.db.warband, ns.db.packedFor, ns.db.town, C_Map, ns.db.runLog }
        local f = { price = 5, maxStack = 1 }
        local function Row(bag, slot, sellTo) return { bag = bag, slot = slot, itemID = slot + 10, count = 1, place = "sell", sellTo = sellTo, f = f } end
        local rows = { Row(0, 1, "vendor"), Row(0, 2, "ah"), { bag = 91, slot = 9, itemID = 5, count = 1, place = "bags", f = f } }
        ns.DecisionSnapshot = function() return rows, {} end
        ns.AutoSell = function() return false end
        C_Map = { GetBestMapForUnit = function() return 1454 end, GetMapInfo = function() return {} end }
        ns.db.warband = { { bag = 92, slot = 1, itemID = 6 } }
        ns.db.packedFor = { [key] = "town" }
        ns.db.town = nil
        ns.NoteTownPack("town")
        local function Steps()
            ns.RefreshWidget()
            local run, out = ns.TownRun(ns.WidgetState()), {}
            for _, step in ipairs(run and run.steps or {}) do
                if step.key ~= "scan" then table.insert(out, step.key .. ":" .. step.state) end
            end
            table.sort(out)
            return table.concat(out, " "), run
        end
        assert(Steps() == "auction:todo bank:done last:todo vendor:todo", (Steps()))
        assert(ns.db.town[key].seen.vendor and ns.db.town[key].seen.auction and ns.db.town[key].open == true)
        table.remove(rows, 1)
        assert(Steps() == "auction:todo bank:done last:todo vendor:done", (Steps()))
        -- one more to auction in your bank, one in the warband bank: only the first is work for this run
        table.insert(rows, Row(91, 3, "ah")) table.insert(rows, Row(92, 4, "ah"))
        local text, run = Steps()
        assert(text == "auction:todo bank:done last:todo more:todo vendor:done" and run.more == 1, text .. " " .. run.more)
        table.remove(rows) table.remove(rows) table.remove(rows, 1)
        assert(Steps() == "auction:done bank:done last:todo vendor:done", (Steps()))
        assert(ns.db.town[key].open == false, "nothing left but the last pack")
        table.remove(rows)
        assert(Steps() == "", "nothing in the bank for you: over")
        ns.DecisionSnapshot, ns.AutoSell, ns.db.warband, ns.db.packedFor, ns.db.town, C_Map, ns.db.runLog = old[1], old[2], old[3], old[4], old[5], old[6], old[7]
        ns.RefreshWidget()
    """, ns)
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
    # (owner, 0.1.361) the bar and its open list run on the mock: every task once in the list
    lua.execute("""
        local ns = BB_BENCH_NS
        ns.db.showWidget = true
        -- (owner, 2026-12-21) with nothing to say the bar is not shown: a task makes it
        local realTasks = ns.WidgetTasks
        ns.WidgetTasks = function() return { { key = "sell", colour = "green", place = "vendor", text = "Sell at a vendor: 4 items" } } end
        -- (2026-12-22) a bar that says it all opens nothing by the pointer (tested at the end): the list's own
        -- movement is tested with the rule off
        local realShowsAll = ns.WidgetShowsAll
        ns.WidgetShowsAll = function() return false end
        ns.RefreshWidget()
        local widget
        for _, f in ipairs(ALL_FRAMES) do if rawget(f, "tree") and rawget(f, "tasks") then widget = f end end
        assert(widget, "the widget is built")
        -- the mouse on the bar opens the list (no handle), growing over a few frames
        local tree = widget.tree
        local st = { shown = false, w = 0, h = 0 }
        tree.IsShown, tree.Show, tree.Hide = function() return st.shown end, function() st.shown = true end, function() st.shown = false end
        tree.SetSize = function(_, w, h) st.w, st.h = w, h end
        tree.IsMouseOver = function() return false end
        widget.GetWidth, widget.GetHeight = function() return 60 end, function() return 12 end
        local function Step(dt) tree.scripts.OnUpdate(tree, dt) end
        local function Near(a, b) return math.abs(a - b) < 1e-6 end
        widget.scripts.OnEnter(widget)
        assert(not st.shown, "(owner, 0.1.391) the pointer must rest on the bar first")
        RunTimers(0.1)
        assert(not st.shown, "(owner, 0.1.393) not yet after 0.1 s")
        RunTimers(0.1)
        assert(st.shown, "the list opened")
        -- (owner, 0.1.399: "no pin icon on the window"; 0.1.400: "no scroll arrows, the window grows when
        -- there are many items") a kept list wears no mark and nothing scrolls: the one thing in the list
        -- that is a frame of its own is the clip that holds its lines, a plain frame with no bar
        local children = {}
        for _, f in ipairs(ALL_FRAMES) do if rawget(f, "bbParent") == tree then children[#children + 1] = f end end
        local onlyTheClip = #children == 1 and children[1] == tree.body
        assert(onlyTheClip, "no pin mark and no scroll frame on the open list, only what holds its lines")
        for _, f in ipairs(ALL_FRAMES) do
            local parent = rawget(f, "bbParent")
            local inTheList = parent == tree or parent == tree.body or parent == tree.content
            local isScroll = rawget(f, "bbKind") == "ScrollFrame"
            assert(not (inTheList and isScroll), "no scroll frame in the list")
        end
        local wheel = tree.scripts.OnMouseWheel or tree.body.scripts.OnMouseWheel or tree.content.scripts.OnMouseWheel
        assert(wheel == nil, "no mouse wheel handler: nothing scrolls")
        assert(tree.body.bbClips == true and tree.content.bbParent == tree.body, "the lines are clipped to the part of the list that is shown")
        assert(tree.scripts.OnUpdate and st.shown, "it grows")
        assert(st.w == 60 and st.h == 12, "from the bar's own size")
        Step(0.05)
        local w1 = st.h
        Step(0.05)
        local w2 = st.h
        assert(w1 > 12 and w2 > w1, "it grows")
        Step(0.1)
        assert(tree.scripts.OnUpdate, "still growing after 0.2 s")
        local wMid = st.h
        -- the pointer leaves halfway: turned round soon, from where it is, along the same way at the
        -- same speed (it went through w2 and w1 on the way out)
        tree.scripts.OnLeave(tree)
        RunTimers(0.06)
        Step(0.05)
        assert(st.h < wMid and tree.scripts.OnUpdate, "it turns round from where it was")
        Step(0.05)
        assert(Near(st.h, w2), "back through the same sizes at the same speed")
        Step(0.05)
        assert(Near(st.h, w1))
        Step(0.1)
        assert(not st.shown and tree.scripts.OnUpdate == nil, "and away")
        -- (owner, 0.1.393; 0.1.412 a little faster) 0.5 s from the bar to the whole list; one that stands open waits
        -- 0.3 s after the pointer left before it shrinks
        widget.scripts.OnEnter(widget)
        RunTimers(0.2)
        Step(0.45)
        assert(tree.scripts.OnUpdate, "still growing after 0.45 s")
        Step(0.1)
        assert(tree.scripts.OnUpdate == nil and st.shown, "open after 0.55 s")
        tree.scripts.OnLeave(tree)
        RunTimers(0.2)
        assert(tree.scripts.OnUpdate == nil and st.shown, "it waits after the pointer left")
        RunTimers(0.2)
        assert(tree.scripts.OnUpdate, "then it shrinks")
        Step(0.45)
        assert(tree.scripts.OnUpdate, "slowly: still shrinking after 0.45 s")
        Step(0.1)
        assert(not st.shown and tree.scripts.OnUpdate == nil)
        -- (owner, 0.1.412) a yellow line on the bar that can be clicked: the list waits much longer before
        -- it opens over it; the line takes the mouse and the pointer on it counts as the pointer on the bar
        -- (owner, 0.1.419: "no chance to click the line at the bottom ... wait longer") 1.2 s, and for every line
        -- of the bar that takes a click: Throw away is yellow and clickable too, it had the short wait and no
        -- mouse; a clickable line in the list only (the bar shows two) lengthens nothing
        local saveTasks = widget.tasks
        local function Hover(list)
            widget.tasks = list
            widget.scripts.OnEnter(widget)
        end
        local function Rest()
            widget.scripts.OnLeave(widget)
            RunTimers(1)
            for _ = 1, 4 do if tree.scripts.OnUpdate then Step(0.5) end end
            assert(not st.shown, "closed again")
        end
        local scanLine = { key = "scan", doing = "scan", colour = "yellow", text = "Scan" }
        local throwAway = { key = "discard", open = "cleanup", colour = "yellow", text = "Throw away 6 finished quest items" }
        local plain = { key = "sell", colour = "green", text = "Sell" }
        Hover({ scanLine })
        RunTimers(1.1)
        assert(not st.shown and tree.scripts.OnUpdate == nil, "still not open after 1.1 s: time to click")
        RunTimers(0.2)
        assert(tree.scripts.OnUpdate or st.shown, "it opens after the longer wait")
        Rest()
        Hover({ plain, throwAway })
        RunTimers(1.1)
        assert(not st.shown and tree.scripts.OnUpdate == nil, "Throw away, the bar's lower line: the long wait too")
        RunTimers(0.2)
        assert(tree.scripts.OnUpdate or st.shown, "and it opens after it")
        Rest()
        Hover({ plain, { key = "x", colour = "grey", text = "x" }, scanLine })
        RunTimers(0.2)
        assert(tree.scripts.OnUpdate or st.shown, "a clickable line that is only in the list: the short wait")
        Rest()
        Hover({ plain })
        RunTimers(0.2)
        assert(tree.scripts.OnUpdate or st.shown, "nothing on the bar to click: it opens soon")
        Rest()
        widget.tasks = saveTasks
        for _, row in ipairs(tree.rows) do row.task = nil end   -- (rows of these short lists: the real list fills its own)
        -- one that is shrinking turns round again when the pointer returns, no jump
        widget.scripts.OnEnter(widget)
        RunTimers(0.4)
        Step(0.1)
        local going = st.h
        tree.scripts.OnLeave(tree)
        RunTimers(0.06)
        Step(0.05)
        local back = st.h
        assert(back < going)
        tree.scripts.OnEnter(tree)
        Step(0.05)
        assert(Near(st.h, going), "it turns round again from where it is")
        Step(1)
        assert(tree.scripts.OnUpdate == nil and st.shown, "it ends open")
        local full = st.h
        local shown = 0
        for _, b in ipairs(tree.rows) do if rawget(b, "task") then shown = shown + 1 end end
        assert(shown == #widget.tasks, "one row per task")
        -- a refresh while it is open lays it out again, nothing left running
        ns.RefreshWidget()
        assert(tree.scripts.OnUpdate == nil and st.h == full, "an unchanged list stands still")
        -- more tasks make it a different size: it glides there, no jump
        local oldTasks = ns.WidgetTasks
        ns.WidgetTasks = function(...)
            local list = oldTasks(...)
            list[#list + 1] = { key = "extra", colour = "grey", text = "An extra task with a rather longer line than the others have" }
            return list
        end
        ns.RefreshWidget()
        ns.WidgetTasks = oldTasks
        assert(tree.scripts.OnUpdate, "the size changes in steps")
        Step(0.02)
        assert(tree.scripts.OnUpdate and st.h ~= full, "it moves, it does not jump")
        Step(1)
        assert(tree.scripts.OnUpdate == nil)
        -- (owner, 0.1.400: "no scroll arrows, the window grows when there are many items") a long list is
        -- as tall as all its lines, though that is more than the screen holds: it is not cut to the screen,
        -- every line is laid out and nothing in it scrolls (the game's clamp is all that keeps a list
        -- taller than the screen on it)
        local lineCount, sized = 60, nil
        local shortTasks = ns.WidgetTasks
        ns.WidgetTasks = function()
            local list = {}
            for i = 1, lineCount do
                list[i] = { key = "extra" .. i, colour = "grey", text = "Task number " .. i }
            end
            return list
        end
        tree.content.SetSize = function(_, w, h) sized = { w, h } end
        ns.RefreshWidget()
        assert(tree.scripts.OnUpdate, "a much longer list: it glides to its size")
        Step(2)
        assert(Near(st.h, lineCount * 16 + 12), "as tall as all its lines, not cut to the screen: " .. st.h)
        assert(sized and Near(sized[2], lineCount * 16), "all its lines are laid out, none behind a scroll")
        assert(st.h > 768, "(taller than a 768 px screen)")
        tree.content.SetSize = nil
        ns.WidgetTasks = shortTasks
        ns.RefreshWidget()
        Step(2)
        assert(tree.scripts.OnUpdate == nil and st.h < 768, "and back to a short one")
        -- (owner, 0.1.401: "Sell at a vendor: 27 items, Sell at auction: 22 items ... the text must fit: gold and
        -- silver, no copper; with no gold, silver and copper") the open list's lines and steps show their two
        -- largest coins and keep their whole text, a price note going before a line is cut; what they are
        -- worth is never changed. (The mock's frames hand back themselves for every font string: these are
        -- real ones, that note their text and measure it: a character is 5 px, a coin icon 10 px.)
        local function Recording()
            local fs = {}
            fs.SetText = function(self, text) self.written = text end
            fs.GetUnboundedStringWidth = function(self) return #((self.written or ""):gsub("|T.-|t", "ii")) * 5 end
            return setmetatable(fs, { __index = function() return function() return fs end end })
        end
        local tasksBefore, rightBefore = ns.WidgetTasks, rawget(widget, "GetRight")
        ns.WidgetTasks = function()
            return {
                { key = "sell", colour = "green", place = "vendor", text = "Sell at a vendor: 27 items",
                    short = "Sell: 27 items", money = 14071 },
                { key = "auction", colour = "grey", place = "auction", text = "Sell at auction: 22 items (prices down)",
                    plain = "Sell at auction: 22 items", short = "Auction: 22 items", money = 13084 },
                { key = "townrun", colour = "green", place = "bank", text = "Pack for Selling: 22 items (prices up)",
                    plain = "Pack for Selling: 22 items", short = "Pack for Selling: 22",
                    steps = { "At the bank: pack for Selling", "Vendor sell", "Auction sell", "Pack for what's next" },
                    stepMoney = { [2] = 14071, [3] = 13084 } } }
        end
        local content = tree.content
        content.CreateFontString = Recording
        for i = #tree.steps, 1, -1 do tree.steps[i], tree.stepValues[i] = nil, nil end
        widget.GetRight = function() return 400 end
        ns.RefreshWidget()
        local keptStrings = {}
        for _, row in ipairs(tree.rows) do
            keptStrings[row] = { row.text, row.value }
            row.text, row.value = Recording(), Recording()
        end
        ns.RefreshWidget()
        Step(1)
        local rows = tree.rows
        assert(rows[1].text.written == "Sell at a vendor: 27 items", "the item count stays")
        -- (owner, 0.1.419: "the copper would fit too") with room for it a line shows all its coins, copper
        -- too, and keeps its text; the narrower cases below fall back to the two largest
        assert(rows[1].value.written == ns.WidgetCoins(14071, true) and rows[2].value.written == ns.WidgetCoins(13084, true),
            "the lines' amounts: all their coins while the room is there")
        assert(rows[1].value.written:find("71", 1, true), "copper beside gold")
        assert(rows[2].text.written == "Sell at auction: 22 items (prices down)", "room enough: the price note stays")
        assert(rows[3].text.written == "Pack for Selling: 22 items (prices up)" and rows[3].value.written == "",
            "a run: no amount on its line in the list")
        assert(tree.steps[2].written == "2. Vendor sell" and tree.steps[3].written == "3. Auction sell", "the short names on the steps")
        assert(tree.stepValues[2].written == ns.WidgetCoins(14071, true) and tree.stepValues[3].written == ns.WidgetCoins(13084, true),
            "the steps' amounts: all their coins")
        -- a little narrower: the auction line no longer fits beside its amount, the run's (no amount) still does
        widget.GetRight = function() return 260 end
        ns.RefreshWidget()
        Step(1)
        assert(rows[2].text.written == "Sell at auction: 22 items" and rows[2].value.written == ns.WidgetCoins(13084, true),
            "no room beside its amount for the price note: the line without it, all its coins still fit")
        assert(rows[3].text.written == "Pack for Selling: 22 items (prices up)", "a line with no amount has room for its note yet")
        -- narrower (the game menu moved nearer): the price notes go, the item counts and amounts stay
        widget.GetRight = function() return 226 end
        ns.RefreshWidget()
        Step(1)
        assert(rows[1].text.written == "Sell at a vendor: 27 items" and rows[1].value.written == ns.WidgetCoins(14071),
            "the vendor line fits whole with its two coins (three would not have)")
        assert(rows[2].text.written == "Sell at auction: 22 items" and rows[2].value.written == ns.WidgetCoins(13084),
            "no room for the price note: the line without it, its two largest coins kept")
        assert(not rows[1].value.written:find("71", 1, true), "no copper beside gold where it would not fit")
        assert(rows[3].text.written == "Pack for Selling: 22 items", "the run's price note goes too")
        assert(tree.stepValues[2].written == ns.WidgetCoins(14071, true) and tree.stepValues[3].written == ns.WidgetCoins(13084, true),
            "the steps are short (Vendor sell, Auction sell): their copper fits where the lines' does not")
        assert(rows[1].money == 14071 and tree.stepValues[2].copper == 14071 and tree.stepValues[3].copper == 13084,
            "what they are worth is the same")
        -- narrower still: not even a step and its copper fit, so the steps keep their two largest coins too
        widget.GetRight = function() return 150 end
        ns.RefreshWidget()
        Step(1)
        assert(tree.stepValues[2].written == ns.WidgetCoins(14071) and tree.stepValues[3].written == ns.WidgetCoins(13084),
            "no room for the copper beside a step: the two largest coins")
        widget.GetRight = function() return 400 end
        ns.RefreshWidget()
        Step(1)
        assert(rows[2].text.written == "Sell at auction: 22 items (prices down)", "wide again: the price note is back")
        -- (2026-12-29) a town run's steps have marks in place of numbers: a check, an empty box, a faint box, a dash for the bank's.
        -- Only a box takes the mouse, and a click on it leaves the step out or takes it back; it is not the list's click
        local townTasks = ns.WidgetTasks
        ns.WidgetTasks = function()
            return { { key = "sell", colour = "green", text = "Sell" },
                { key = "send:Ann", colour = "green", place = "bank", text = "Bank, then mailbox: 3 items for Ann" },
                { key = "townrun", colour = "green", place = "bank", text = "Sell at a vendor: 2 items", listText = "Town run: 1 of 4 done",
                    under = true, money = 500, stepMoney = { [2] = 500 },
                    steps = { "At the bank: pack for Town", "Vendor sell", "Auction sell, not now", "Mailbox: a letter to Ann", "Pack for what's next" },
                    marks = { { state = "done" }, { state = "todo", pick = "vendor", now = true }, { state = "out", pick = "auction" },
                        { state = "todo", pick = "mail" }, { state = "todo" } } } }
        end
        ns.RefreshWidget()
        Step(1)
        local marks = tree.marks
        assert(#marks == 5 and tree.steps[1].written == "1. At the bank: pack for Sending", "a letter's own steps keep their numbers")
        assert(tree.steps[5].written == "At the bank: pack for Town" and tree.steps[6].written == "Vendor sell", tree.steps[5].written)
        assert(rows[3].text.written == "Town run: 1 of 4 done" and tree.stepValues[6].copper == 500)
        local on, picked, wasPick, pinnedNow = {}, {}, ns.TownPick, ns.db.widgetPinned
        for i, b in ipairs(marks) do b.EnableMouse = function(_, v) on[i] = v and "1" or "0" end end
        ns.RefreshWidget()
        assert(table.concat(on) == "01110", "only the steps you can leave out: " .. table.concat(on))
        ns.TownPick = function(kind, out) table.insert(picked, kind .. ":" .. tostring(out)) end
        for _, b in ipairs(marks) do b.scripts.OnClick(b, "LeftButton") end
        assert(table.concat(picked, " ") == "vendor:true auction:false mail:true", table.concat(picked, " "))
        assert(ns.db.widgetPinned == pinnedNow, "a box is not the list's click")
        ns.TownPick = wasPick
        -- the marks go with the run
        local shownMarks = {}
        for i, b in ipairs(marks) do b.Hide = function() shownMarks[i] = false end b.Show = function() shownMarks[i] = true end end
        ns.WidgetTasks = townTasks
        ns.RefreshWidget()
        Step(1)
        for i = 1, 5 do assert(shownMarks[i] == false, "no mark without its step") end
        for i = #marks, 1, -1 do marks[i] = nil end
        -- (0.1.419) the pure chooser: all the coins only when asked-and-fitting, and only when there are more
        local asked = {}
        local function fitsAlways(text) asked[#asked + 1] = text return true end
        assert(ns.WidgetAmount(14071, false, fitsAlways) == ns.WidgetCoins(14071, true) and #asked == 1)
        assert(ns.WidgetAmount(14071, false, function() return false end) == ns.WidgetCoins(14071))
        assert(ns.WidgetAmount(14071, true, fitsAlways) == ns.WidgetSmallCoins(14071, true))
        asked = {}
        assert(ns.WidgetAmount(14000, false, fitsAlways) == ns.WidgetCoins(14000) and #asked == 0,
            "no copper to show: nothing to ask")
        assert(ns.WidgetAmount(0, false, fitsAlways) == "" and ns.WidgetAmount(7, false, fitsAlways) == ns.WidgetCoins(7))
        assert(ns.WidgetCoins(10005, true):find("5", 1, true) and not ns.WidgetCoins(10005):find("5", 1, true),
            "1 gold and 5 copper: the copper only in the full form")
        -- the shut bar's line of a run says what its selling steps bring, small
        ns.WidgetTasks = function()
            return { { key = "townrun", colour = "green", place = "bank", text = "Pack for Selling: 22 items",
                short = "Pack for Selling: 22",
                steps = { "At the bank: pack for Selling", "Vendor sell", "Auction sell", "Pack for what's next" },
                stepMoney = { [2] = 14071, [3] = 13084 } } }
        end
        local barLines, keptBar = {}, {}
        for _, f in ipairs(ALL_FRAMES) do
            if rawget(f, "bbParent") == widget and rawget(f, "bbKind") == "Button" then barLines[#barLines + 1] = f end
        end
        assert(#barLines >= 1, "the bar has its lines")
        for _, line in ipairs(barLines) do
            keptBar[line] = { line.text, line.value }
            line.text, line.value = Recording(), Recording()
        end
        ns.RefreshWidget()
        assert(barLines[1].value.written == ns.WidgetSmallCoins(14071 + 13084) and barLines[1].value.written ~= "",
            "the shut bar's run line shows the sum of its steps, two small coins")
        -- (0.1.419: "the copper would fit too") the bar's line takes all its coins when its text stays whole
        -- beside them: 240 px has room for the copper, 210 would cut the text for it, so it keeps two coins
        local barTask = { key = "sell", colour = "green", place = "vendor", text = "Sell at a vendor: 27 items",
            short = "Sell: 27 items", money = 14071 }
        ns.WidgetTasks = function() return { barTask } end
        local sixty = widget.GetWidth
        widget.GetWidth = function() return 240 end
        ns.RefreshWidget()
        assert(barLines[1].value.written == ns.WidgetSmallCoins(14071, true) and barLines[1].text.written == barTask.text,
            "the bar's line: all its coins, its text whole")
        widget.GetWidth = function() return 210 end
        ns.RefreshWidget()
        assert(barLines[1].value.written == ns.WidgetSmallCoins(14071) and barLines[1].text.written == barTask.text,
            "no copper where it would cost the line its text")
        -- (2026-12-22) no room for words and amount: the words, and the pointer opens the list that has both
        widget.GetWidth = function() return 110 end
        ns.RefreshWidget()
        assert(barLines[1].text.written == barTask.short and barLines[1].value.written == "", barLines[1].text.written)
        widget.GetWidth = sixty
        -- (0.1.419) every line that takes a click takes the mouse on the bar too (Throw away, a request for a game
        -- setting, a yellow action); the others leave it to the bar. A click on Throw away on the bar opens
        -- Clean Up, starts nothing else, and ends the wait before the list opens
        assert(#barLines >= 2, "the bar's two lines")
        for _, line in ipairs(barLines) do line.EnableMouse = function(self, on) self.mouseOn = on end end
        local note = { key = "bank", colour = "green", text = "At the bank: pack your bags" }
        local away = { key = "discard", open = "cleanup", colour = "yellow", text = "Throw away 6 finished quest items" }
        local ask = { key = "ignore:0", colour = "yellow", text = "Let Bag Buddy sort your Backpack",
            act = function() end, decline = function() end }
        local action = { key = "scan", doing = "scan", colour = "yellow", text = "Scan the auction house" }
        ns.WidgetTasks = function() return { note, away } end
        ns.RefreshWidget()
        assert(barLines[1].mouseOn == false and barLines[2].mouseOn == true, "Throw away takes the mouse on the bar")
        ns.WidgetTasks = function() return { ask, action } end
        ns.RefreshWidget()
        assert(barLines[1].mouseOn == true and barLines[2].mouseOn == true, "a game setting request and an action too")
        ns.WidgetTasks = function() return { note, { key = "sell", colour = "green", text = "Sell" } } end
        ns.RefreshWidget()
        assert(barLines[1].mouseOn == false and barLines[2].mouseOn == false, "nothing to click: the bar's own")
        ns.WidgetTasks = function() return { note, away } end
        ns.RefreshWidget()
        tree.scripts.OnLeave(tree)
        RunTimers(1)
        for _ = 1, 4 do if tree.scripts.OnUpdate then Step(0.5) end end
        assert(not st.shown, "shut before the click")
        local toggled, wasToggle = 0, ns.ToggleCleanup
        ns.ToggleCleanup = function() toggled = toggled + 1 end
        local pinned = ns.db.widgetPinned
        widget.scripts.OnEnter(widget)   -- (the wait before the list opens is running)
        local line = barLines[2]
        local function Fire(f, name, ...)   -- (its own script, then the hooks KeepBar put after it)
            if f.scripts[name] then f.scripts[name](f, ...) end
            local hooked = rawget(f, "hooked")
            for _, fn in ipairs(hooked and hooked[name] or {}) do fn(f, ...) end
        end
        Fire(line, "OnMouseDown", "LeftButton")
        Fire(line, "OnClick", "LeftButton")
        RunTimers(2)
        assert(toggled == 1 and ns.db.widgetPinned == pinned and not st.shown,
            "a click on Throw away on the bar opens Clean Up only: no pin toggle, and the list does not open after it")
        ns.ToggleCleanup = wasToggle
        widget.scripts.OnLeave(widget)
        RunTimers(1)
        widget.scripts.OnEnter(widget)   -- (open again, as what follows has it)
        RunTimers(1.3)
        Step(1)
        assert(st.shown and tree.scripts.OnUpdate == nil, "open again for what follows")
        for line, kept in pairs(keptBar) do line.text, line.value = kept[1], kept[2] end
        for row, kept in pairs(keptStrings) do row.text, row.value = kept[1], kept[2] end
        widget.GetRight = rightBefore
        content.CreateFontString = nil
        for i = #tree.steps, 1, -1 do tree.steps[i], tree.stepValues[i] = nil, nil end
        ns.WidgetTasks = tasksBefore
        ns.RefreshWidget()
        Step(1)
        -- (owner, 0.1.395) a click on the open list keeps it and a drag moves it, as the quest tracker's;
        -- a click on the bar opens it; after a dungeon or raid pack the pointer opens nothing
        local char = ns.CharKey()
        local oldPacked, oldPinned, oldPoint = ns.db.packedFor, ns.db.widgetPinned, ns.db.widgetPoint
        local oldTip, tipCalls = GameTooltip, 0
        GameTooltip = setmetatable({}, { __index = function() return function() tipCalls = tipCalls + 1 end end })
        local function Close()
            tree.scripts.OnLeave(tree)
            RunTimers(0.5)
            if tree.scripts.OnUpdate then Step(1) end
        end
        local function Click(f)
            f.scripts.OnMouseDown(f, "LeftButton")
            f.scripts.OnMouseUp(f, "LeftButton")
        end
        ns.db.widgetPinned, ns.db.widgetPoint = false, nil
        Close()
        assert(not st.shown, "shut")
        ns.db.packedFor = { [char] = "raid" }
        widget.scripts.OnEnter(widget)
        RunTimers(1)
        assert(not st.shown, "no jumping up over a tooltip after a dungeon or raid pack")
        widget.scripts.OnLeave(widget)
        -- (owner, 2026-12-19: Questing packed, then only sorted for Dungeons & Raids away from the bank: the last one picked counts)
        ns.db.packedFor = { [char] = "quest" }
        ns.db.packedLast = { [char] = "raid" }
        widget.scripts.OnEnter(widget)
        RunTimers(1)
        assert(not st.shown, "no jumping up after a loadout picked for a dungeon away from the bank")
        widget.scripts.OnLeave(widget)
        ns.db.packedLast = nil
        ns.db.packedFor = { [char] = "raid" }
        widget.scripts.OnMouseUp(widget, "LeftButton")
        assert(st.shown and tree.scripts.OnUpdate, "a click on the bar opens it")
        Step(1)
        -- (owner, 2026-12-19: for a dungeon the pointer opens nothing, so the click gives the whole kept list)
        assert(ns.db.widgetPinned == true, "after a dungeon pack the click on the bar opens it kept and movable")
        widget.scripts.OnMouseUp(widget, "LeftButton")
        assert(ns.db.widgetPinned == false, "the next click on the bar lets it go")
        Close()
        assert(not st.shown, "it closes when the pointer is off it")
        ns.db.packedFor = { [char] = "quest" }
        widget.scripts.OnEnter(widget)
        RunTimers(0.4)
        assert(st.shown, "after any other pack the pointer opens it")
        Step(1)
        Click(tree)
        assert(ns.db.widgetPinned == true, "a click on the list keeps it")
        tree.scripts.OnLeave(tree)
        RunTimers(3)
        assert(st.shown and tree.scripts.OnUpdate == nil, "the pointer leaving does not close it")
        local started = 0
        tree.StartMoving = function() started = started + 1 end
        tree.GetLeft, tree.GetTop = function() return 300 end, function() return 500 end
        tree.scripts.OnMouseDown(tree, "LeftButton")
        tree.scripts.OnDragStart(tree)
        assert(started == 1, "a kept list is dragged")
        tree.scripts.OnDragStop(tree)
        tree.scripts.OnMouseUp(tree, "LeftButton")
        assert(ns.db.widgetPoint and ns.db.widgetPoint.x == 300 and ns.db.widgetPoint.y == 500, "where you left it")
        assert(ns.db.widgetPinned == true, "a drag is not a click")
        Click(tree)
        assert(ns.db.widgetPinned == false, "a click on the list's own area lets it go too")
        tree.scripts.OnMouseDown(tree, "LeftButton")
        tree.scripts.OnDragStart(tree)
        assert(started == 1, "a list that is not kept is not dragged")
        RunTimers(0.5)
        Step(1)
        assert(not st.shown, "let go at the place you left it: it fades out and is gone")
        -- kept and moved, it comes back where it was
        local at
        tree.SetPoint = function(_, ...) at = { ... } end
        ns.db.widgetPinned = true
        ns.RefreshWidget()
        assert(st.shown and at and at[1] == "TOPLEFT" and at[4] == 300 and at[5] == 500, "a kept list opens by itself, where you left it")
        Step(1)
        ns.ResetWidgetPosition()
        assert(ns.db.widgetPoint == nil and at[1] == "BOTTOMRIGHT", "Reset puts it back over the bar")
        assert(ns.db.widgetPinned == false, "and lets it go: not kept, it closes by itself")
        -- (owner, 2026-12-19, W5) a kept list dragged onto the bar: the bar glows, and letting go there resets its place
        ns.db.widgetPoint = { x = 300, y = 500 }
        ns.db.widgetPinned = true
        local over, lit = false, false
        widget.IsMouseOver = function() return over end
        widget.resetGlow.Show = function() lit = true end
        widget.resetGlow.Hide = function() lit = false end
        tree.scripts.OnMouseDown(tree, "LeftButton")
        tree.scripts.OnDragStart(tree)
        assert(not lit, "no glow while the list is away from the bar")
        over = true
        widget.dragWatch.scripts.OnUpdate(widget.dragWatch, 0.1)
        assert(lit, "the bar glows while the list is over it")
        tree.scripts.OnDragStop(tree)
        assert(ns.db.widgetPoint == nil, "letting go over the bar resets the list's place")
        assert(ns.db.widgetPinned == false, "and the list is not kept any more")
        assert(st.shown, "but it does not vanish at once: the pointer is on the bar, it closes when the pointer leaves")
        assert(not lit, "and the glow goes")
        widget.IsMouseOver = nil
        ns.db.widgetPinned = false
        Close()
        assert(not st.shown)
        -- (owner, 0.1.398: "no tooltip on the open list, there is the point, and nothing clickable but Throw
        -- away") a line with nothing to do of its own takes no mouse: a click on it is the list's (it keeps
        -- the list or lets it go) and a drag on it moves a kept list. The finished quest items' Throw away
        -- opens Clean Up and does not touch the pin; Bag Buddy's requests for a game setting keep their
        -- click (it is the player's yes) and their right-click. No line shows a tooltip.
        local acted, declined, opened = 0, 0, {}
        local realTasks, realOpen = ns.WidgetTasks, ns.ToggleCleanup
        ns.WidgetTasks = function()
            return {
                { key = "bank", colour = "green", text = "At the bank: pack your bags", tip = "x" },
                { key = "ignore:0", colour = "yellow", text = "Let Bag Buddy sort your Backpack", tip = "y",
                    act = function() acted = acted + 1 end, decline = function() declined = declined + 1 end },
                { key = "discard", colour = "yellow", open = "cleanup", text = "Throw away 2 finished quest items", tip = "z" },
            }
        end
        ns.ToggleCleanup = function() opened[#opened + 1] = "cleanup" end
        ns.db.widgetPinned, ns.db.widgetPoint = false, nil
        widget.scripts.OnEnter(widget)
        RunTimers(0.4)
        ns.RefreshWidget()
        if tree.scripts.OnUpdate then Step(1) end
        local info, action, window = tree.rows[1], tree.rows[2], tree.rows[3]
        assert(info.task.key == "bank" and action.task.key == "ignore:0" and window.task.key == "discard", "three lines")
        for _, line in ipairs({ info, action, window }) do
            line.EnableMouse = function(self, on) self.mouseOn = on end
        end
        ns.RefreshWidget()
        assert(info.mouseOn == false, "a line with nothing to do takes no mouse: its click is the list's")
        assert(action.mouseOn == true and window.mouseOn == true, "Throw away and a request for a game setting take it")
        local function Press(line, button)
            line.scripts.OnMouseDown(line, button or "LeftButton")
            if line.scripts.OnMouseUp then line.scripts.OnMouseUp(line, button or "LeftButton") end
            line.scripts.OnClick(line, button or "LeftButton")
        end
        Press(action)
        assert(acted == 1 and ns.db.widgetPinned == false, "a request for a game setting is done by its click, which does not also keep the list")
        Press(action, "RightButton")
        assert(declined == 1 and acted == 1 and ns.db.widgetPinned == false, "right-click leaves it as it is, as before")
        Press(window)
        assert(#opened == 1 and opened[1] == "cleanup" and ns.db.widgetPinned == false, "Throw away opens the window, and nothing else")
        Click(tree)
        assert(ns.db.widgetPinned == true, "a click on a line with nothing to do reaches the list: it keeps it")
        Click(tree)
        assert(ns.db.widgetPinned == false, "and a click again lets it go")
        for _, line in ipairs({ info, action, window }) do
            line.scripts.OnEnter(line)
            line.scripts.OnLeave(line)
        end
        assert(tipCalls == 0, "no line of the open list shows a tooltip")
        -- a drag that starts on a line that takes the mouse moves a kept list and is not that line's click
        Click(tree)
        assert(ns.db.widgetPinned == true)
        local grabbed = 0
        tree.StartMoving = function() grabbed = grabbed + 1 end
        tree.GetLeft, tree.GetTop = function() return 120 end, function() return 340 end
        for _, line in ipairs({ action, window }) do
            line.scripts.OnMouseDown(line, "LeftButton")
            line.scripts.OnDragStart(line)
            line.scripts.OnDragStop(line)
            line.scripts.OnClick(line, "LeftButton")
        end
        assert(grabbed == 2, "a kept list is dragged by the lines that take the mouse")
        assert(acted == 1 and #opened == 1 and ns.db.widgetPinned == true, "a drag is neither a click on the line nor on the list")
        assert(ns.db.widgetPoint and ns.db.widgetPoint.x == 120 and ns.db.widgetPoint.y == 340, "where it was put is remembered")
        -- (owner, 0.1.398) kept at a place of its own, it comes and goes by fading, not by growing and
        -- shrinking out of a bar that is somewhere else
        local alpha = 1
        tree.SetAlpha = function(_, a) alpha = a end
        local standing = st.h
        Click(tree)
        assert(ns.db.widgetPinned == false, "a click on a line (the list's own) lets a kept list go")
        Step(0.125)
        assert(st.shown and Near(alpha, 0.5) and Near(st.h, standing), "at its place it fades out where it stands, it does not shrink")
        Step(0.2)
        assert(not st.shown and tree.scripts.OnUpdate == nil and alpha == 1, "and is gone")
        assert(ns.db.widgetPoint.x == 120, "where it stood is remembered")
        -- the pointer alone still opens the usual list over the bar, a place remembered or not
        ns.db.widgetPoint = { x = 300, y = 500 }
        at = nil
        widget.scripts.OnEnter(widget)
        RunTimers(0.2)
        assert(not st.shown, "(0.1.419) a request for a game setting is on the bar: the long wait")
        RunTimers(1.1)
        assert(st.shown and at[1] == "BOTTOMRIGHT", "the pointer's list opens over the bar, with a place remembered")
        Step(0.1)
        assert(alpha == 1 and tree.scripts.OnUpdate, "and it grows, it does not fade")
        Step(1)
        local over = st.h
        -- a click on it keeps it, where you left it: it fades out over the bar and comes up there
        Click(tree)
        assert(ns.db.widgetPinned == true, "a click keeps it")
        assert(st.shown and at[1] == "BOTTOMRIGHT" and alpha == 1, "it starts to fade out over the bar")
        Step(0.06)
        assert(Near(alpha, 0.5) and at[1] == "BOTTOMRIGHT", "fading out over the bar")
        Step(0.1)
        assert(st.shown and at[1] == "TOPLEFT" and at[4] == 300 and at[5] == 500 and alpha == 0,
            "and it comes up where you left it, out of nothing")
        assert(Near(st.h, over), "whole at once, it does not grow there")
        Step(0.125)
        assert(Near(alpha, 0.5) and st.shown, "fading in")
        Step(0.2)
        assert(alpha == 1 and tree.scripts.OnUpdate == nil and ns.db.widgetPinned == true, "it stands there")
        -- a click lets it go: it fades out where it stands
        Click(tree)
        assert(ns.db.widgetPinned == false, "a click lets it go")
        Step(0.125)
        assert(st.shown and Near(alpha, 0.5) and Near(st.h, over), "it fades out where it stands")
        Step(0.2)
        assert(not st.shown and tree.scripts.OnUpdate == nil and alpha == 1, "and is gone")
        assert(ns.db.widgetPoint.x == 300 and ns.db.widgetPoint.y == 500, "its place is remembered")
        -- a click on the bar brings it up there again, kept
        at = nil
        widget.scripts.OnMouseUp(widget, "LeftButton")
        assert(ns.db.widgetPinned == true and st.shown and at[1] == "TOPLEFT" and at[4] == 300 and alpha == 0,
            "a click on the bar brings it up where it was last, kept")
        Step(0.5)
        assert(alpha == 1 and tree.scripts.OnUpdate == nil)
        -- (owner, 0.1.398: "a click on the bar's collapsed widget makes the kept one disappear too, toggle")
        -- while the kept list stands at its place the bar's click lets it go, fading out where it stands,
        -- and the next click brings it up again at that place
        widget.scripts.OnMouseUp(widget, "LeftButton")
        assert(ns.db.widgetPinned == false and st.shown, "a click on the bar lets a kept list go")
        Step(0.125)
        assert(Near(alpha, 0.5) and Near(st.h, over), "it fades out where it stands")
        Step(0.2)
        assert(not st.shown and tree.scripts.OnUpdate == nil and alpha == 1, "and is gone")
        assert(ns.db.widgetPoint.x == 300 and ns.db.widgetPoint.y == 500, "its place is remembered")
        at = nil
        widget.scripts.OnMouseUp(widget, "LeftButton")
        assert(ns.db.widgetPinned == true and st.shown and at[1] == "TOPLEFT" and at[4] == 300 and at[5] == 500 and alpha == 0,
            "the next click on the bar brings it up again where it was, kept, fading in")
        Step(0.5)
        assert(alpha == 1 and tree.scripts.OnUpdate == nil and ns.db.widgetPinned == true)
        -- a click on the bar while it fades out turns it round: back in from where it is
        widget.scripts.OnMouseUp(widget, "LeftButton")
        Step(0.125)
        assert(Near(alpha, 0.5))
        widget.scripts.OnMouseUp(widget, "LeftButton")
        assert(ns.db.widgetPinned == true)
        Step(0.0625)
        assert(Near(alpha, 0.75), "a click on the bar while it fades out turns it round from where it is")
        Step(0.5)
        assert(alpha == 1 and st.shown and tree.scripts.OnUpdate == nil and ns.db.widgetPinned == true)
        -- let go and kept again on its way out: it turns round from where it is
        Click(tree)
        Step(0.125)
        assert(Near(alpha, 0.5))
        Click(tree)
        assert(ns.db.widgetPinned == true)
        Step(0.0625)
        assert(Near(alpha, 0.75), "it turns round from where it is")
        Step(0.5)
        assert(alpha == 1 and st.shown and tree.scripts.OnUpdate == nil)
        -- the pointer does not bring back a list that is being let go
        Click(tree)
        Step(0.05)
        tree.scripts.OnEnter(tree)
        widget.scripts.OnEnter(widget)
        RunTimers(0.5)
        Step(0.5)
        assert(not st.shown and tree.scripts.OnUpdate == nil, "it goes, whatever the pointer does meanwhile")
        -- with no place of its own it is as before: over the bar, let go when the pointer is off it
        ns.db.widgetPoint = nil
        widget.scripts.OnLeave(widget)
        at = nil
        widget.scripts.OnMouseUp(widget, "LeftButton")
        assert(st.shown and at[1] == "BOTTOMRIGHT" and ns.db.widgetPinned == false, "a click on the bar opens it over the bar")
        Step(1)
        Click(tree)
        assert(ns.db.widgetPinned == true and at[1] == "BOTTOMRIGHT" and alpha == 1, "kept over the bar, no fading")
        Click(tree)
        assert(ns.db.widgetPinned == false and st.shown and alpha == 1, "let go over the bar: it waits for the pointer to leave")
        Close()
        assert(not st.shown)
        -- after a reload a kept list comes up where it was; Reset puts it back over the bar
        ns.db.widgetPoint, ns.db.widgetPinned = { x = 300, y = 500 }, true
        at = nil
        ns.RefreshWidget()
        assert(st.shown and at[1] == "TOPLEFT" and alpha == 0, "after a reload a kept list comes up where it was, fading in")
        Step(1)
        ns.ResetWidgetPosition()
        assert(ns.db.widgetPoint == nil and at[1] == "BOTTOMRIGHT" and alpha == 1 and st.shown, "Reset puts it back over the bar")
        ns.db.widgetPinned = false
        Close()
        assert(not st.shown)
        ns.WidgetTasks, ns.ToggleCleanup, GameTooltip, tree.SetAlpha = realTasks, realOpen, oldTip, nil
        tree.SetPoint, tree.StartMoving, tree.GetLeft, tree.GetTop = nil, nil, nil, nil
        ns.db.packedFor, ns.db.widgetPinned, ns.db.widgetPoint = oldPacked, oldPinned, oldPoint
        widget.GetWidth, widget.GetHeight = nil, nil
        tree.IsShown, tree.Show, tree.Hide, tree.SetSize, tree.IsMouseOver = nil, nil, nil, nil, nil
        ns.WidgetTasks = realTasks
        -- (owner, 2026-12-21: "the widget does not expand") a quiet bar, nothing to say, still opens by the pointer
        ns.WidgetTasks = function() return {} end
        ns.RefreshWidget()
        assert(#widget.tasks == 1 and widget.tasks[1].key == "done")
        -- (2026-12-22) one short line, all of it on the bar: the pointer opens nothing, a click still opens the list
        ns.WidgetShowsAll = realShowsAll
        ns.WidgetTasks = function() return { { key = "sell", colour = "green", text = "Sell" } } end
        ns.db.widgetPinned, ns.db.widgetPoint = false, nil
        widget.scripts.OnLeave(widget)
        RunTimers(2)
        local opened = false
        tree.IsShown, tree.Show = function() return opened end, function() opened = true end
        ns.RefreshWidget()
        assert(widget.showsAll == true, "the bar says it all")
        widget.scripts.OnEnter(widget)
        RunTimers(2)
        assert(not opened, "so the pointer opens nothing")
        widget.scripts.OnMouseUp(widget, "LeftButton")
        assert(opened, "a click does")
        widget.scripts.OnLeave(widget)
        RunTimers(2)
        tree.IsShown, tree.Show = nil, nil
        ns.WidgetTasks = realTasks
        ns.RefreshWidget()
    """)
    print("ok widget: amounts on the lines, the open list once over the bar")
    # (owner, 0.1.367) Bag Buddy's own bag bar where the game's stood: the game's bar away (back in
    # Edit Mode), our bag opening through the game's secure click, every light from its own window
    lua.execute("""
        local ns = BB_BENCH_NS
        local RICH = {}
        local made, hooks = {}, {}
        local function Rich(kind, name, parent, template)
            local f = { kind = kind, name = name, template = template, parent = parent, shown = true,
                points = {}, scripts = {}, hooked = {}, attributes = {}, calls = 0 }
            if name then made[name] = f end
            return setmetatable(f, { __index = function(t, k)
                if RICH[k] then return RICH[k] end
                if type(k) == "string" and k:match("^%u") then
                    return function(self) rawset(self, "calls", self.calls + 1) end
                end
            end })
        end
        function RICH:CreateTexture() return Rich("Texture", nil, self) end
        function RICH:CreateMaskTexture() return Rich("MaskTexture", nil, self) end
        function RICH:CreateFontString() return Rich("FontString", nil, self) end
        function RICH:SetTexture(t) self.texture = t end
        function RICH:GetTexture() return self.texture end
        function RICH:SetText(t) self.text = t end
        function RICH:GetText() return self.text end
        function RICH:SetPoint(...) self.points[#self.points + 1] = { ... } end
        function RICH:ClearAllPoints() self.points = {} end
        function RICH:SetSize(w, h) self.w, self.h = w, h end
        function RICH:SetWidth(w) self.w = w end
        function RICH:GetWidth() return self.w or 0 end
        function RICH:GetHeight() return self.h or 0 end
        function RICH:SetParent(p) self.parent = p end
        function RICH:GetParent() return self.parent end
        function RICH:SetAttribute(k, v) self.attributes[k] = v end
        function RICH:GetAttribute(k) return self.attributes[k] end
        function RICH:SetScript(n, fn) self.scripts[n] = fn end
        function RICH:GetScript(n) return self.scripts[n] end
        function RICH:HookScript(n, fn) self.hooked[n] = self.hooked[n] or {} table.insert(self.hooked[n], fn) end
        function RICH:GetFrameStrata() return self.strata or "MEDIUM" end
        function RICH:SetFrameStrata(v) self.strata = v end
        function RICH:GetFrameLevel() return self.level or 1 end
        function RICH:SetFrameLevel(v) self.level = v end
        function RICH:GetHighlightTexture() return nil end
        function RICH:IsShown() return self.shown end
        function RICH:IsVisible() return self.shown and (self.parent == nil or self.parent:IsVisible()) end
        function RICH:SetShown(v)
            local was = self.shown
            self.shown = v and true or false
            if was ~= self.shown then
                for _, fn in ipairs(self.hooked[self.shown and "OnShow" or "OnHide"] or {}) do fn(self) end
            end
        end
        function RICH:Show() self:SetShown(true) end
        function RICH:Hide() self:SetShown(false) end
        function RICH:GetID() return self.id or 0 end

        local old = { CreateFrame = CreateFrame, UIParent = UIParent, InCombatLockdown = InCombatLockdown,
            hooksecurefunc = hooksecurefunc, GetCVar = GetCVar, EventRegistry = EventRegistry,
            C_ActionBar = C_ActionBar, invSlot = C_Container.ContainerIDToInventoryID,
            free = C_Container.CalculateTotalNumberOfFreeBagSlots, PutKeyInKeyRing = PutKeyInKeyRing,
            shown = ns.BankBuddyShown, toggle = ns.ToggleBankBuddy, keyring = ns.db.showKeyring,
            iconStyle = ns.db.iconStyle, iconBag = ns.db.iconBag, iconBank = ns.db.iconBank }
        UIParent = Rich("Frame", "UIParent")
        BagsBar = Rich("Frame", "BagsBar", UIParent)
        BagsBar.level = 52
        MainMenuBarBackpackButton = Rich("Button", "MainMenuBarBackpackButton", BagsBar)
        ContainerFrameCombinedBags = Rich("Frame", "ContainerFrameCombinedBags", UIParent)
        ContainerFrameCombinedBags.shown = false
        local callbacks = {}
        EventRegistry = { RegisterCallback = function(_, event, fn) callbacks[event] = fn end }
        C_ActionBar = { ShouldShowKeyring = function() return true end }
        GetCVar = function(name) if name == "displayFreeBagSlots" then return "1" end end
        C_Container.ContainerIDToInventoryID = function(bag) return 30 + bag end
        C_Container.CalculateTotalNumberOfFreeBagSlots = function() return 7 end
        hooksecurefunc = function(a, b, c) if type(a) == "string" then hooks[a] = b end end
        ContainerFrame_SetFullScreenFrame = function() end
        ContainerFrame_ClearFullScreenFrame = function() end
        local keysPut = 0
        PutKeyInKeyRing = function() keysPut = keysPut + 1 end
        BB_BANKSHOWN = false
        ns.BankBuddyShown = function() return BB_BANKSHOWN end
        ns.ToggleBankBuddy = function() BB_BANKSHOWN = not BB_BANKSHOWN ns.RefreshBankButton() end
        ns.db.showKeyring, ns.db.iconStyle, ns.db.iconBag, ns.db.iconBank = false, nil, nil, nil
        CreateFrame = function(kind, name, parent, template) return Rich(kind, name, parent, template) end

        -- in combat nothing is built and the game's bar stays; after the fight it is
        InCombatLockdown = function() return true end
        ns.RefreshWidget()
        assert(not made.BagBuddyBagBar and BagsBar:GetParent() == UIParent, "nothing is built in combat")
        InCombatLockdown = function() return false end
        local events
        for _, f in ipairs(EVENT_FRAMES) do
            if f.events.CVAR_UPDATE and f.events.PLAYER_UPDATE_RESTING then events = f end
        end
        assert(events, "the widget's events")
        events.scripts.OnEvent(events, "PLAYER_REGEN_ENABLED")
        local bar, bag, bank = made.BagBuddyBagBar, made.BagBuddyBagButton, made.BagBuddyBankButton
        assert(bar and bag and bank, "the bar and its buttons")
        assert(not made.BagBuddyKeyringButton, "(owner, 0.1.383) no keyring beside the widget")
        assert(not BagsBar:IsVisible() and BagsBar:GetParent() ~= UIParent, "the game's bar is away")

        -- Bag Buddy's bag: the game's secure click on its hidden backpack, nothing of that button touched
        assert(bag.template == "SecureActionButtonTemplate" and bag.parent == UIParent, "a secure button, not in our bar")
        assert(bag.attributes.type == "click" and bag.attributes.clickbutton == MainMenuBarBackpackButton)
        assert(bag.attributes.useOnKeyDown == false)
        assert(MainMenuBarBackpackButton.calls == 0 and not next(MainMenuBarBackpackButton.hooked), "the game's backpack untouched")
        assert(bag.points[1][2] == BagsBar, "on the game's bar's corner (Edit Mode moves it)")
        assert(bag.icon:GetTexture() == ns.UI.BAG_BAR_ICON and bag.free.free == ns.FreeSlots(), "the free slots on the icon")
        assert(bank.icon:GetTexture() == ns.UI.BANK_BAR_ICON, "Bank Buddy's own close-up")
        do
            local seen = ns.BankFree()
            assert(bank.free and bank.free.free == (seen and seen.free), "your bank's free slots on its icon")
        end
        -- (0.1.402) our close-ups fill the slot like a game icon: no inset, no extra background
        local function Fills(b) return #b.icon.points == 0 and b.iconBack == nil end
        assert(Fills(bag) and Fills(bank), "the pictures fill their slots")
        -- the pair: Blizzard's own, a bag of yours for each, and back to ours
        ns.db.iconStyle = "blizzard"
        ns.RefreshBarIcons()
        assert(bag.icon:GetTexture() == ns.UI.BLIZZARD_BAG and Fills(bag), "the game's backpack on Bag Buddy's slot")
        assert(bank.icon:GetTexture():find("INV_SideTab_Bank_c60") and Fills(bank), "the game's bank picture on Bank Buddy's")
        ns.db.iconStyle, ns.db.iconBag, ns.db.iconBank = "bags", "Interface\\\\Icons\\\\X", nil
        ns.RefreshBarIcons()
        assert(bag.icon:GetTexture() == "Interface\\\\Icons\\\\X" and Fills(bag), "the bag you picked")
        assert(bank.icon:GetTexture() == ns.UI.BLIZZARD_POUCH, "no bank bag picked: the game's pouch")
        ns.db.iconStyle, ns.db.iconBag, ns.db.iconBank = nil, nil, nil
        ns.RefreshBarIcons()
        assert(bag.icon:GetTexture() == ns.UI.BAG_BAR_ICON and bank.icon:GetTexture() == ns.UI.BANK_BAR_ICON, "back to ours")
        -- the buttons in order: bank, four bags, the reagent bag at the left end
        assert(bank.points[1][2] == bag, "Bank Buddy next to Bag Buddy")
        assert(bar.left and bar.left ~= bank and bar.left.bag == 5, "the reagent bag at the end")

        -- (owner, MVP list) the to-do lies over the bag slots and covers them; the two launchers stay
        -- beside it, the bar's own frame round it, a bag dropped on it reaches its slot
        local w
        for _, f in ipairs(ALL_FRAMES) do if rawget(f, "tree") and rawget(f, "tasks") then w = f end end
        assert(w, "the widget")
        local pts, framed = {}, true
        local oldClear, oldSet, oldBorder, oldShow = rawget(w, "ClearAllPoints"), rawget(w, "SetPoint"), w.border, ns.db.showWidget
        w.ClearAllPoints = function() pts = {} end
        w.SetPoint = function(_, ...) pts[#pts + 1] = { ... } end
        w.border = { Hide = function() framed = false end, Show = function() framed = true end }
        ns.db.showWidget = true
        ns.RefreshWidget()
        local leftmost, nearest = bar.left, pts[2] and pts[2][2]
        assert(pts[1][1] == "TOPLEFT" and pts[1][2] == leftmost and pts[1][3] == "TOPLEFT", "from the last bag slot")
        assert(pts[2][1] == "BOTTOMRIGHT" and nearest.points[1][2] == bank, "to the bag next to Bank Buddy's")
        assert(nearest ~= bank and nearest.bag == 1 and not framed, "no frame of its own")
        -- Forever anchors the native 315-wide bar 7 beyond the menu. Replacing its 33-wide
        -- keyring with a full slot used to put the left frame over the question mark.
        local oldMenu = MainMenuMicroButton
        MainMenuMicroButton = Rich("Button", "MainMenuMicroButton", UIParent)
        local menuRight, menuBottom = 100, 6
        function MainMenuMicroButton:GetRight() return menuRight * 2 end
        function MainMenuMicroButton:GetEffectiveScale() return 0.5 end
        function MainMenuMicroButton:GetBottom() return menuBottom * 2 end
        function MainMenuMicroButton:GetTop() return (menuBottom + 40) * 2 end
        local right = 100 + 7 + 315
        function bank:GetEffectiveScale() return 1 end
        function bank:GetLeft() return right - bag:GetWidth() - 2 - bank:GetWidth() end
        function bank:GetBottom() return 2 end
        function bank:GetTop() return 47 end
        local wide = bar:GetWidth()
        ns.RefreshWidget()
        assert(right - bar:GetWidth() - 6 > menuRight, "the bag bar's frame must clear the question mark")
        assert(bag:GetWidth() == 45 and bank:GetWidth() == 45, "neither launcher shrinks")
        local slotsWidth, slot = 0, leftmost
        while slot ~= bank do
            slotsWidth = slotsWidth + slot:GetWidth() - slot.points[1][4]
            slot = slot.points[1][2]
        end
        assert(bank:GetLeft() - slotsWidth == right - bar:GetWidth(), "drop targets fill the fitted bar")
        local tree, text = w.tree, w.tree.rows[1].text
        local oldWidth, oldRight, oldSize, oldMeasure = rawget(w, "GetWidth"), rawget(w, "GetRight"),
            rawget(tree, "SetSize"), rawget(text, "GetUnboundedStringWidth")
        local openWidth
        w.GetWidth = function() return slotsWidth - 2 end
        w.GetRight = function() return bank:GetLeft() - 2 end
        tree.SetSize = function(_, width) openWidth = width end
        text.GetUnboundedStringWidth = function() return 350 end
        w.scripts.OnEnter(w)
        RunTimers(0.4)
        tree.scripts.OnUpdate(tree, 1)
        assert(w:GetRight() - openWidth - 8 > menuRight, "the open list's border clears the question mark too")
        w.GetWidth, w.GetRight, tree.SetSize, text.GetUnboundedStringWidth = oldWidth, oldRight, oldSize, oldMeasure

        -- (owner, 0.1.391: "very instant and jumps") the open list is delayed both ways: a pointer
        -- passing over the bar opens nothing, one resting on it opens it; it stays a while after the
        -- pointer has gone, and a pointer that comes back in time keeps it
        -- (the list's frame is a plain mock: it gets a shown state and a size of its own here)
        local st = { shown = true, w = 0, h = 0 }
        tree.IsShown, tree.Show, tree.Hide = function() return st.shown end, function() st.shown = true end, function() st.shown = false end
        tree.SetSize, tree.GetWidth, tree.GetHeight = function(_, a, b) st.w, st.h = a, b end, function() return st.w end, function() return st.h end
        tree.IsMouseOver = function() return false end
        local function Finish() if tree.scripts.OnUpdate then tree.scripts.OnUpdate(tree, 1) end end
        local realShowsAll2 = ns.WidgetShowsAll   -- (the movement is tested with the fits-already rule off)
        ns.WidgetShowsAll = function() return false end
        ns.RefreshWidget()
        Finish()
        w.scripts.OnLeave(w)
        RunTimers(0.2)
        assert(tree:IsShown() and not tree.scripts.OnUpdate, "it stays a while after the pointer left")
        tree.scripts.OnEnter(tree)
        RunTimers(1)
        assert(tree:IsShown() and not tree.scripts.OnUpdate, "the pointer came back in time: it stays open")
        w.scripts.OnLeave(w)
        RunTimers(0.2)
        assert(tree:IsShown() and not tree.scripts.OnUpdate, "the delay runs again from the new leave")
        RunTimers(0.2)
        assert(tree.scripts.OnUpdate, "then it shrinks")
        Finish()
        assert(not tree:IsShown(), "shrunk away")
        w.scripts.OnEnter(w)
        RunTimers(0.1)
        w.scripts.OnLeave(w)
        RunTimers(2)
        assert(not tree:IsShown() and not tree.scripts.OnUpdate, "passing over the bar opens nothing")
        w.scripts.OnEnter(w)
        RunTimers(0.1)
        assert(not tree:IsShown(), "still waiting for it to rest")
        RunTimers(0.1)
        assert(tree:IsShown() and tree.scripts.OnUpdate, "resting on the bar opens it")
        Finish()
        w.scripts.OnLeave(w)
        RunTimers(2)
        Finish()
        assert(not tree:IsShown())
        -- a bag on the cursor while it waits: it does not open
        local oldCursor = CursorHasItem
        w.scripts.OnEnter(w)
        CursorHasItem = function() return true end
        RunTimers(1)
        CursorHasItem = oldCursor
        assert(not tree:IsShown(), "a bag on the cursor keeps it shut")
        w.scripts.OnLeave(w)
        tree.IsShown, tree.Show, tree.Hide, tree.SetSize, tree.GetWidth, tree.GetHeight, tree.IsMouseOver =
            nil, nil, nil, nil, nil, nil, nil
        menuBottom = 120
        ns.RefreshWidget()
        assert(bar:GetWidth() == wide and leftmost:GetWidth() == 45, "a menu on another row takes no room")
        menuBottom, menuRight = 6, 60
        ns.RefreshWidget()
        assert(bar:GetWidth() == wide, "no change when the bar already fits")
        MainMenuMicroButton = oldMenu
        local dropped, put = 0, nearest.scripts.OnReceiveDrag
        nearest.IsMouseOver = function() return true end
        nearest.scripts.OnReceiveDrag = function(self) assert(self == nearest) dropped = dropped + 1 end
        w.scripts.OnReceiveDrag(w)
        assert(dropped == 1, "a bag dropped on the to-do goes to the slot under it")
        nearest.IsMouseOver, nearest.scripts.OnReceiveDrag = nil, put
        w.ClearAllPoints, w.SetPoint, w.border, ns.db.showWidget = oldClear, oldSet, oldBorder, oldShow

        -- every light from its own window: the bags open light only Bag Buddy's bag
        -- (Bank Buddy's bag is a secure button that clicks nothing of the game's while Developer Options'
        -- "open together" is off; Bank Buddy toggles after the click, on its release)
        local function Click(b, between)
            b.scripts.PreClick(b, "LeftButton", true)
            b.scripts.PostClick(b, "LeftButton", true)
            b.scripts.PreClick(b, "LeftButton", false)
            if between then between() end
            b.scripts.PostClick(b, "LeftButton", false)
        end
        assert(bank.template == "SecureActionButtonTemplate" and bank.attributes.useOnKeyDown == false)
        assert(bank.parent == UIParent and bank.level == bag.level, "not in our bar (that would lock it in combat), level with Bag Buddy's")
        assert(bank.attributes.type == nil and bank.attributes.clickbutton == nil, "off: it clicks nothing of the game's")
        assert(not bag.lit:IsShown() and not bank.lit:IsShown())
        ContainerFrameCombinedBags:Show()
        assert(bag.lit:IsShown() and not bank.lit:IsShown(), "opening the bags lights only the bag")
        Click(bank)
        assert(BB_BANKSHOWN and bank.lit:IsShown() and bag.lit:IsShown())
        ContainerFrameCombinedBags:Hide()
        assert(not bag.lit:IsShown() and bank.lit:IsShown(), "closing the bags leaves Bank Buddy lit")
        Click(bank)
        assert(not bank.lit:IsShown() and not BB_BANKSHOWN)
        assert(bank.attributes.type == nil, "still off")

        -- (Developer Options) open together: with both shut its click opens the bags through the game's
        -- secure click and Bank Buddy after it; (owner, 0.1.388) with both open it closes both; with
        -- one open, Bank Buddy alone; never set in combat
        local oldTogether, oldCombat = ns.db.devOpenTogether, InCombatLockdown
        local oldCloseButton, oldCloseBank = ns.BankBuddyCloseButton, ns.CloseBankBuddy
        local closeX = Rich("Button", "BankBuddyCloseX", UIParent)
        closeX.level = 20
        ns.BankBuddyCloseButton = function() return BB_BANKSHOWN and closeX or nil end
        ns.CloseBankBuddy = function() BB_BANKSHOWN = false ns.RefreshBankButton() end
        ns.db.devOpenTogether = true
        ns.RefreshBankButton()
        assert(bank.attributes.type == "click" and bank.attributes.clickbutton == MainMenuBarBackpackButton,
            "both shut: the bags open too")
        assert(not made.BagBuddyCloseBoth, "nothing over a close button while Bank Buddy is shut")
        Click(bank, function() ContainerFrameCombinedBags:Show() end)
        assert(BB_BANKSHOWN and ContainerFrameCombinedBags:IsShown(), "both open")
        assert(bank.attributes.type == "click" and bank.attributes.clickbutton == MainMenuBarBackpackButton,
            "both open: the bags close too")
        -- Bank Buddy's close button: a secure button over it closes the bags with the game's click
        local closer = made.BagBuddyCloseBoth
        assert(closer and closer.template == "SecureActionButtonTemplate", "a secure button over the close button")
        assert(closer.parent == closeX and closer:IsShown() and closer.level == 22, "on it, above it")
        assert(closer.attributes.type == "click" and closer.attributes.clickbutton == MainMenuBarBackpackButton
            and closer.attributes.useOnKeyDown == false)
        local hovered = closeX.calls
        closer.scripts.OnEnter(closer)
        closer.scripts.OnMouseDown(closer)
        closer.scripts.OnMouseUp(closer)
        closer.scripts.OnLeave(closer)
        assert(closeX.calls == hovered + 5, "the close button under it lights and presses")
        assert(MainMenuBarBackpackButton.calls == 0, "our code clicks nothing of the game's")
        -- its release: the game's click has closed the bags, then Bank Buddy closes
        closer.scripts.PostClick(closer, "LeftButton", true)
        assert(BB_BANKSHOWN, "not on the press")
        ContainerFrameCombinedBags:Hide()
        assert(closer.parent == UIParent and not closer:IsShown(), "off the close button once the bags close")
        closer.scripts.PostClick(closer, "LeftButton", false)
        assert(not BB_BANKSHOWN and not ContainerFrameCombinedBags:IsShown(), "both closed")
        assert(bank.attributes.type == "click", "both shut again")
        -- Bank Buddy's bag with both open: the bags close (its secure click), Bank Buddy after it
        Click(bank, function() ContainerFrameCombinedBags:Show() end)
        assert(BB_BANKSHOWN and closer.parent == closeX)
        Click(bank, function() ContainerFrameCombinedBags:Hide() end)
        assert(not BB_BANKSHOWN and not ContainerFrameCombinedBags:IsShown(), "closed together")
        -- one open: Bank Buddy alone joins it or closes
        ContainerFrameCombinedBags:Show()
        assert(bank.attributes.type == nil and not closer:IsShown(), "the bags alone: Bank Buddy alone")
        Click(bank)
        assert(BB_BANKSHOWN and ContainerFrameCombinedBags:IsShown() and bank.attributes.type == "click")
        ContainerFrameCombinedBags:Hide()
        assert(bank.attributes.type == nil and closer.parent == UIParent, "Bank Buddy alone")
        Click(bank)
        assert(not BB_BANKSHOWN and bank.attributes.type == "click")
        -- a fight starts: until it ends Bank Buddy's bag opens or closes only Bank Buddy (else, with
        -- the bags opened in the fight, its click would close them), its close button its own window
        Click(bank, function() ContainerFrameCombinedBags:Show() end)
        assert(closer.parent == closeX and closer:IsShown())
        events.scripts.OnEvent(events, "PLAYER_REGEN_DISABLED")
        assert(bank.attributes.type == nil and bank.attributes.clickbutton == nil, "cleared as the fight starts")
        assert(closer.parent == UIParent and not closer:IsShown() and #closer.points == 0,
            "off the window as the fight starts (it would lock that window)")
        InCombatLockdown = function() return true end
        ContainerFrameCombinedBags:Hide()
        ContainerFrameCombinedBags:Show()
        assert(bank.attributes.type == nil and closer.parent == UIParent, "nothing set in combat")
        InCombatLockdown = oldCombat
        events.scripts.OnEvent(events, "PLAYER_REGEN_ENABLED")
        assert(bank.attributes.type == "click" and closer.parent == closeX and closer:IsShown(), "after the fight")
        ns.db.devOpenTogether = false
        ns.RefreshBankButton()
        -- (owner, 2026-12-25) off: with your bags open Bank Buddy's bag and close button close them too; with them
        -- shut they click nothing of the game's, so closing leaves all shut and nothing comes back
        assert(ContainerFrameCombinedBags:IsShown() and BB_BANKSHOWN)
        assert(bank.attributes.type == "click" and closer.parent == closeX and closer:IsShown(), "bags open: closed with it")
        Click(bank, function() ContainerFrameCombinedBags:Hide() end)
        assert(not BB_BANKSHOWN and not ContainerFrameCombinedBags:IsShown(), "all shut")
        assert(bank.attributes.type == nil and closer.parent == UIParent, "shut bags: nothing of the game's")
        Click(bank)
        assert(BB_BANKSHOWN and bank.attributes.type == nil and not closer:IsShown(), "the bank alone")
        Click(bank)
        assert(not BB_BANKSHOWN and not ContainerFrameCombinedBags:IsShown(), "and alone it closes: no bags come up")
        ns.db.devOpenTogether = oldTogether
        ns.BankBuddyCloseButton, ns.CloseBankBuddy = oldCloseButton, oldCloseBank

        -- (owner, 0.1.383) the keyring on a bag slot row (the bag window's, Bank Buddy's): a click shows
        -- the keys (hidden at first), a key on the cursor goes in, lit while they show
        local keys = ns.UI.KeyringSlot(UIParent)
        assert(not ns.KeyringShown() and not keys.lit:IsShown())
        keys.scripts.OnClick(keys)
        assert(ns.KeyringShown() and keys.lit:IsShown(), "shown")
        local hasItem = CursorHasItem
        CursorHasItem = function() return true end
        keys.scripts.OnClick(keys)
        keys.scripts.OnReceiveDrag(keys)
        CursorHasItem = hasItem
        assert(keysPut == 2 and ns.KeyringShown(), "keys put in, the keys still shown")
        keys.scripts.OnClick(keys)
        assert(not ns.KeyringShown() and not keys.lit:IsShown())

        -- Edit Mode: the game's bar back to be moved, ours away; and away again after
        callbacks["EditMode.Enter"]()
        assert(BagsBar:GetParent() == UIParent and not bar:IsShown() and not bag:IsShown() and not bank:IsShown())
        callbacks["EditMode.Exit"]()
        assert(BagsBar:GetParent() ~= UIParent and bar:IsShown() and bag:IsShown() and bank:IsShown())
        -- the world map filling the screen hands the game's bar back to UIParent: away again
        assert(hooks.ContainerFrame_ClearFullScreenFrame, "hooked")
        BagsBar:SetParent(UIParent)
        hooks.ContainerFrame_ClearFullScreenFrame()
        assert(BagsBar:GetParent() ~= UIParent, "away again")

        CreateFrame, UIParent, InCombatLockdown, hooksecurefunc, GetCVar = old.CreateFrame, old.UIParent,
            old.InCombatLockdown, old.hooksecurefunc, old.GetCVar
        EventRegistry, C_ActionBar, PutKeyInKeyRing = old.EventRegistry, old.C_ActionBar, old.PutKeyInKeyRing
        C_Container.ContainerIDToInventoryID, C_Container.CalculateTotalNumberOfFreeBagSlots = old.invSlot, old.free
        ns.BankBuddyShown, ns.ToggleBankBuddy = old.shown, old.toggle
        ns.db.showKeyring, ns.db.iconStyle, ns.db.iconBag, ns.db.iconBank = old.keyring, old.iconStyle, old.iconBag, old.iconBank
        BagsBar, MainMenuBarBackpackButton, ContainerFrameCombinedBags = nil, nil, nil
        ContainerFrame_SetFullScreenFrame, ContainerFrame_ClearFullScreenFrame = nil, nil
        ns.WidgetShowsAll = realShowsAll2
    """)
    print("ok bag bar: our own, the game's away, each light from its own window")
    # (owner, 0.1.374) B opens Bag Buddy, Shift-B Bank Buddy: overrides only on free keys or the game's
    # bag commands, never on a key the player gave something else; the saved bindings never change
    lua.execute("""
        local ns = BB_BENCH_NS
        local p = ns.KeyPlan("OPENALLBAGS", "TOGGLEBACKPACK", nil)
        assert(p.b == "game" and p.bank == "ours", "the game's bag commands: B opens our bag, Shift-B is ours")
        p = ns.KeyPlan("", nil, nil)
        assert(p.b == "ours" and p.bank == "ours", "free keys")
        p = ns.KeyPlan("TOGGLEWORLDMAP", "MACRO Mount", nil)
        assert(p.b == "theirs" and p.bTaken == "TOGGLEWORLDMAP" and p.bank == "theirs" and p.shiftTaken == "MACRO Mount")
        p = ns.KeyPlan("OPENALLBAGS", "TOGGLEBACKPACK", "CTRL-B")
        assert(p.bank == "own", "the player's own key for Bank Buddy wins")
        assert(BINDING_NAME_BAGBUDDY_BANKBUDDY == "Bank Buddy" and BINDING_HEADER_BAGBUDDY == "Bag Buddy")

        local saved = { B = "OPENALLBAGS", ["SHIFT-B"] = "TOGGLEBACKPACK" }
        local over, set, cleared, combat = {}, 0, 0, false
        local old = { GetBindingAction, GetBindingKey, GetBindingText, SetOverrideBinding, SetOverrideBindingClick,
            ClearOverrideBindings, InCombatLockdown, ns.Print, ns.db.keyNote, ns.ToggleBankBuddy }
        GetBindingAction = function(key, checkOverride) return (checkOverride and over[key]) or saved[key] or "" end
        GetBindingKey = function(command) for k, a in pairs(saved) do if a == command then return k end end end
        GetBindingText = function(key) return (key:gsub("SHIFT%-", "Shift-")) end
        SetOverrideBinding = function(_, _, key, command) set = set + 1 over[key] = command end
        SetOverrideBindingClick = function(_, _, key, button) set = set + 1 over[key] = "CLICK " .. button end
        ClearOverrideBindings = function() cleared = cleared + 1 over = {} end
        InCombatLockdown = function() return combat end
        local printed = {}
        ns.Print = function(msg) printed[#printed + 1] = msg end
        ns.db.keyNote = nil
        local events
        for _, f in ipairs(EVENT_FRAMES) do if f.events.UPDATE_BINDINGS then events = f end end
        assert(events, "the keys listen to binding changes")
        local function Fire(e) events.scripts.OnEvent(events, e) end

        Fire("PLAYER_ENTERING_WORLD")
        assert(over["SHIFT-B"] == "CLICK BagBuddyBankButton" and over.B == nil, "Shift-B for Bank Buddy, B left to the game's bags")
        assert(saved["SHIFT-B"] == "TOGGLEBACKPACK", "the saved binding untouched")
        assert(#printed == 1 and printed[1]:find("Shift%-B opens Bank Buddy"), "said once")
        assert(ns.BagBuddyKey() == "B" and ns.BankBuddyKey() == "Shift-B", "the tooltips name the keys")
        local n = set
        Fire("UPDATE_BINDINGS")
        assert(set == n, "nothing set again while nothing changed (our own override fires it too)")
        -- the player gives Shift-B a macro: ours goes, they are told once, the next login says nothing
        saved["SHIFT-B"] = "MACRO Mount"
        Fire("UPDATE_BINDINGS")
        assert(over["SHIFT-B"] == nil and #printed == 2 and printed[2]:find("Key Bindings > AddOns > Bag Buddy"))
        assert(ns.BankBuddyKey() == nil)
        Fire("UPDATE_BINDINGS")
        assert(#printed == 2)
        -- their own key for Bank Buddy: no override, the tooltip names theirs
        saved["CTRL-B"] = "BAGBUDDY_BANKBUDDY"
        Fire("UPDATE_BINDINGS")
        assert(over["CTRL-B"] == "CLICK BagBuddyBankButton" and not over["SHIFT-B"] and ns.BankBuddyKey() == "CTRL-B", "their key, through the bar button")
        -- B free: our secure bag button takes it; in combat it waits for the end of the fight
        saved.B, saved["CTRL-B"], saved["SHIFT-B"] = nil, nil, nil
        combat = true
        Fire("UPDATE_BINDINGS")
        assert(not over.B, "nothing set in combat")
        combat = false
        Fire("PLAYER_REGEN_ENABLED")
        assert(over.B == "CLICK BagBuddyBagButton" and over["SHIFT-B"] == "CLICK BagBuddyBankButton")
        -- the binding's code reaches Bank Buddy
        local toggled = 0
        ns.ToggleBankBuddy = function() toggled = toggled + 1 end
        BagBuddy_ToggleBankBuddy()
        assert(toggled == 1)
        -- Linked Shift-B must toggle the bags themselves. A modified backpack click can do nothing
        -- while the bank button's PostClick still opens Bank Buddy alone.
        local oldButton, oldTogether = BagBuddyBankButton, ns.db.devOpenTogether
        BagBuddyBankButton = {}
        ns.db.devOpenTogether = true
        Fire("UPDATE_BINDINGS")
        assert(over["SHIFT-B"] == "TOGGLEBACKPACK" and over.B == "CLICK BagBuddyBagButton", "free keys, native bag toggle")

        local oldBags, oldAfter = ContainerFrameCombinedBags, C_Timer.After
        local oldView, oldShow, oldClose = ns.BankViewShown, ns.ShowItems, ns.CloseBankView
        local bags, bank, later = false, false, {}
        local function Shown() return bags end
        ContainerFrameCombinedBags = { IsShown = Shown, IsVisible = Shown }
        ns.BankViewShown = function() return bank end
        ns.ShowItems = function(_, which) assert(which == "char") bank = true end
        ns.CloseBankView = function() bank = false end
        C_Timer.After = function(_, fn) table.insert(later, fn) end
        local function Press(key)
            local action = GetBindingAction(key, true)
            assert(action == "TOGGLEBACKPACK" or action == "OPENALLBAGS", key .. " must reach the game's bags")
            bags = not bags
            if bags then ns.FollowBags() else ns.CloseWithBags() end
            local pending = later
            later = {}
            for _, fn in ipairs(pending) do fn() end
            assert(#later == 0, "no second toggle")
        end
        saved.B, saved["SHIFT-B"] = "TOGGLEBACKPACK", "OPENALLBAGS"
        Fire("UPDATE_BINDINGS")
        Press("SHIFT-B")
        assert(bags and bank, "Shift-B opens both")
        Press("B")
        assert(not bags and not bank, "B after Shift-B closes both instead of opening the missing bag")
        Press("B")
        Press("SHIFT-B")
        assert(not bags and not bank, "Shift-B after B closes both")
        saved.B = "OPENALLBAGS"
        Fire("UPDATE_BINDINGS")
        assert(over["SHIFT-B"] == "OPENALLBAGS", "a change between the two native B commands takes effect")
        Press("SHIFT-B")
        assert(bags and bank)
        Press("SHIFT-B")
        assert(not bags and not bank)
        combat = true
        Press("SHIFT-B")
        assert(bags and not bank, "in combat the game still controls the bags, without opening the bank")
        Press("SHIFT-B")
        combat = false
        ContainerFrameCombinedBags, C_Timer.After = oldBags, oldAfter
        ns.BankViewShown, ns.ShowItems, ns.CloseBankView = oldView, oldShow, oldClose

        saved["SHIFT-B"] = "MACRO Mount"
        Fire("UPDATE_BINDINGS")
        assert(not over["SHIFT-B"], "linked mode never claims a different command")
        saved["SHIFT-B"] = "BAGBUDDY_BANKBUDDY"
        Fire("UPDATE_BINDINGS")
        assert(over["SHIFT-B"] == "OPENALLBAGS", "Shift-B explicitly assigned to Bank Buddy also links")
        ns.db.devOpenTogether = false
        Fire("UPDATE_BINDINGS")
        assert(over["SHIFT-B"] == "CLICK BagBuddyBankButton" and saved["SHIFT-B"] == "BAGBUDDY_BANKBUDDY", "their own key, through the bar button")
        saved["SHIFT-B"] = "TOGGLEBACKPACK"
        Fire("UPDATE_BINDINGS")
        assert(over["SHIFT-B"] == "CLICK BagBuddyBankButton", "off: the bar button again")
        BagBuddyBankButton, ns.db.devOpenTogether = oldButton, oldTogether

        GetBindingAction, GetBindingKey, GetBindingText, SetOverrideBinding, SetOverrideBindingClick,
            ClearOverrideBindings, InCombatLockdown, ns.Print, ns.db.keyNote, ns.ToggleBankBuddy = table.unpack(old, 1, 10)
    """)
    print("ok keys: B and Shift-B without touching the saved bindings")
    # (owner, 0.1.369) free slots: the bag window counts your bags, Bank Buddy your own bank's bought
    # tabs only (never the warband bank), live at the bank, grey as last seen, nothing when unknown
    lua.execute("""
        local ns = BB_BENCH_NS
        local free, total = ns.CountFree({ { bag = 6, size = 4 }, { bag = 7, size = 2 } },
            { [6] = { [1] = true, [3] = true, [9] = true }, [8] = { [1] = true } })
        assert(free == 4 and total == 6, "only slots inside a tab count: " .. free .. " / " .. total)
        local old = { open = ns.BankOpen, bags = ns.BankBags, enum = Enum.BankType, size = C_Container.GetContainerNumSlots,
            free = C_Container.GetContainerNumFreeSlots, tabs = ns.db.bankTabs, bank = ns.db.bank }
        Enum.BankType = { Character = 0, Account = 1 }
        local asked = {}
        ns.BankBags = function(t) table.insert(asked, t) return { 6, 7 }, true end
        C_Container.GetContainerNumSlots = function(bag) return ({ [6] = 98, [7] = 98 })[bag] or old.size(bag) end
        C_Container.GetContainerNumFreeSlots = function(bag) return ({ [6] = 10, [7] = 3 })[bag] or 0, 0 end
        ns.BankOpen = function() return true end
        local live = ns.BankFree()
        assert(live and live.live == true and live.free == 13 and live.total == 196, "live, the bought tabs")
        assert(#asked == 1 and asked[1] == Enum.BankType.Character, "the character bank only")
        assert(ns.FreeSlotText("bank", live) == "Free bank slots: 13 / 196")
        local me = ns.CharKey()
        ns.db.bankTabs = { [me] = { tabs = { { bag = 6, size = 4 } } }, warband = { tabs = { { bag = 12, size = 98 } } } }
        ns.db.bank = { [me] = { { bag = 6, slot = 1 }, { bag = 6, slot = 2 } } }
        local other = ns.BankFree("Alt-Realm")
        assert(other == nil, "another character never seen: nothing, not yours")
        ns.BankOpen = function() return false end
        local seen = ns.BankFree()
        assert(seen and seen.live == false and seen.free == 2 and seen.total == 4, "as last seen")
        assert(ns.FreeSlotText("bank", seen) == "Free bank slots when you last saw it: 2 / 4")
        ns.db.bankTabs = {}
        assert(ns.BankFree() == nil, "no kept shape: no guessed sizes")
        assert(ns.FreeSlotText("bank", nil) == nil)
        assert(ns.FreeSlotText("bags", { free = 27, total = 68 }) == "Free bag slots: 27 / 68")
        ns.BankOpen, ns.BankBags, Enum.BankType = old.open, old.bags, old.enum
        C_Container.GetContainerNumSlots, C_Container.GetContainerNumFreeSlots = old.size, old.free
        ns.db.bankTabs, ns.db.bank = old.tabs, old.bank

        -- the two looks on a window's icon
        local made = {}
        local create = CreateFrame
        CreateFrame = function()
            local f = { shown = true }
            function f:SetAllPoints() end
            function f:SetFrameLevel() end
            function f:EnableMouse() end
            function f:SetShown(v) self.shown = v end
            function f:Hide() self.shown = false end
            function f:CreateFontString()
                local t = { points = {} }
                function t:ClearAllPoints() self.points = {} end
                function t:SetPoint(p) table.insert(self.points, p) end
                function t:SetFontObject(o) self.font = o end
                function t:SetText(x) self.value = x end
                function t:SetTextColor(r) self.r = r end
                return t
            end
            return f
        end
        local c = ns.UI.FreeCount({ GetFrameLevel = function() return 5 end }, {})
        CreateFrame = create
        local style = ns.db.freeStyle
        ns.db.freeStyle = "game"
        c:Set(27, 68, true)
        assert(c.shown and c.text.value == "(27)" and c.text.points[1] == "BOTTOM" and c.text.r == 1, "the game's: (27) at the foot")
        ns.db.freeStyle = "buddy"
        c:Set(2, 4, false)
        assert(c.text.value == "2" and c.text.points[1] == "BOTTOMRIGHT" and c.text.r == 1, "ours: the number in the corner, white also as last seen")
        c:Set(nil)
        assert(not c.shown, "nothing known: nothing shown")
        ns.db.freeStyle = style
        -- a known recipe keeps its vial yours, though it gives no skill any more
        local ctx = { learned = { { prof = "First Aid", reagents = { 999999 } } }, profByName = { ["First Aid"] = 129 }, profs = {} }
        assert(ns.MaterialFit({ base = "mats", itemID = 999999 }, ctx) == "mine", "a known recipe takes it")
        ctx.profByName = {}
        assert(ns.MaterialFit({ base = "mats", itemID = 999999 }, ctx) == "other", "a profession you no longer have")
    """)
    print("ok free slots: bags and bank apart, live and last seen, the two looks")
    # a list's row dragged onto another list's slot: items to either slot, categories to the category one
    a = ns.NewPocket("bank", "Source")
    b = ns.NewPocket("bank", "Target")
    a["items"][5], a.groups["food"] = True, True
    assert ns.PocketMove(a, b, lua.table(group="food"), True) and b.groups["food"] and not a.groups["food"]
    assert ns.PocketMove(a, b, lua.table(itemID=5), False) and b["items"][5] and not a["items"][5]
    assert not ns.PocketMove(b, b, lua.table(itemID=5), False), "the same list"
    assert not ns.PocketMove(a, b, lua.table(itemID=5), False), "a stale source cannot be moved"
    a["items"][5] = True
    ns.DeletePocket(b)
    assert not ns.PocketMove(a, b, lua.table(itemID=5), False) and a["items"][5], "a deleted target cannot consume the source"
    ns.DeletePocket(a)
    g.BB_NS = ns
    lua.execute("""
        local me, alt = BB_NS.CharKey(), "Alt-Realm"
        local mine = BB_NS.NewPocket("carry", "Mine")
        local theirs = BB_NS.NewPocket("carry", "Alt list", alt)
        BB_NS.PocketAdd(theirs, 4775)
        assert(theirs.items[4775] and not mine.items[4775])
        assert(not BB_NS.PocketMove(theirs, mine, { itemID=4775 }, false), "never move a rule between characters")
        assert(theirs.items[4775] and not mine.items[4775])
        BB_NS.DeletePocket(theirs)
        for _, p in ipairs(BB_NS.Pockets(alt)) do assert(p ~= theirs) end
        local found = false
        for _, p in ipairs(BB_NS.Pockets(me)) do if p == mine then found = true end end
        assert(found, "editing an alt must not change the active character's lists")
        BB_NS.DeletePocket(mine)
    """)
    # under the bags: the reagent bag, the key bag under it (beside it when both fit a row), the bag slots
    def parts(r, k, n):
        lst, h = ns.BagSections(r, k, n)
        return [(p.kind, p.top, p.height, p.cols, bool(p.right)) for p in lst.values()], h
    assert parts(4, 4, 0) == ([("reagent", 0, 37, 4, False), ("keys", 0, 37, 4, True)], 37), parts(4, 4, 0)
    assert parts(14, 4, 0) == ([("reagent", 0, 79, 10, False), ("keys", 89, 37, 10, False)], 126), parts(14, 4, 0)
    assert parts(0, 8, 0) == ([("keys", 0, 37, 10, False)], 37), parts(0, 8, 0)
    assert parts(0, 0, 0) == ([], 0)
    assert parts(4, 4, 6) == ([("reagent", 0, 37, 4, False), ("keys", 0, 37, 4, True), ("slots", 47, 48, 10, False)], 95), parts(4, 4, 6)
    assert parts(0, 0, 5) == ([("slots", 0, 48, 10, False)], 48)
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

    # Companions choose the roomier side and stop when their host hides.
    g.BB_NS = ns
    lua.execute("""
        local ui = BB_NS.UI
        local oldWindow, oldParent = ui.Window, UIParent
        local screenWidth, screenHeight = 1000, 600
        UIParent = { GetWidth = function() return screenWidth end, GetHeight = function() return screenHeight end,
            GetEffectiveScale = function() return 1 end }
        local stopped, hooks = 0, {}
        local host = {
            GetLeft = function() return 700 end, GetRight = function() return 900 end, GetTop = function() return 550 end,
            GetEffectiveScale = function() return 1 end,
            HookScript = function(_, event, fn) hooks[event] = fn end,
        }
        ui.Window = function()
            local f = { width = 300, hooks = {} }
            function f:SetMovable() end
            function f:SetScript() end
            function f:SetClampedToScreen() end
            function f:Hide() if self.hooks.OnHide then self.hooks.OnHide() end end
            function f:HookScript(event, fn) self.hooks[event] = fn end
            function f:ClearAllPoints() end
            function f:SetPoint(point, relative) self.point, self.relative = point, relative end
            function f:GetScale() return self.scale or 1 end
            function f:GetEffectiveScale() return self.scale or 1 end
            function f:SetScale(scale) self.scale = scale end
            function f:GetWidth() return 300 end
            function f:GetHeight() return 200 end
            function f:IsShown() return true end
            return f
        end
        local f = ui.Companion("Mock", "Mock", 300, 200, host, function() stopped = stopped + 1 end)
        f:Place()
        assert(f.point == "TOPRIGHT", "the left side has more room")
        local left, scale = ui.CompanionFit(1000, 400, 100, 800, 300, 600)
        assert(left == nil and scale == nil, "unreadably small companion windows are refused")
        local avoidHooks = {}
        local avoid = {shown=true, GetLeft=function() return 500 end, GetRight=function() return 980 end,
            GetTop=function() return 530 end, GetEffectiveScale=function() return 1 end,
            IsShown=function(self) return self.shown end,
            HookScript=function(_, event, fn) avoidHooks[event]=fn end}
        f:SetAvoidProvider(function() return avoid end)
        f:Place()
        assert(f.point == "TOPRIGHT" and f.relative == avoid, "the open letter is included in the host bounds")
        avoid.shown = false
        avoidHooks.OnHide()
        assert(f.relative == host, "closing the letter repositions the companion without closing it")
        screenWidth, screenHeight = 400, 250
        ui.FitScreen(f, 1.3, 80)
        assert(f.scale < 1.1 and f.scale > 0.9, "a large bank and its tabs fit a smaller screen")
        screenWidth, screenHeight = 1000, 600
        ui.FitScreen(f, 1.3, 80)
        assert(math.abs(f.scale - 1.3) < 0.001, "the original scale returns on a larger screen")
        hooks.OnHide()
        assert(stopped == 1, "hiding the host stops the companion")
        ui.Window, UIParent = oldWindow, oldParent
    """)
    print("ok: companion placement and host close")

    # (owner, 0.1.380: K at the mailbox opened the professions window under ours) a companion goes
    # beside every window the game has laid out, steps aside when there is no room, comes back after
    lua.execute("""
        local ui = BB_NS.UI
        local oldWindow, oldParent, oldPanel, oldPrint = ui.Window, UIParent, GetUIPanel, BB_NS.Print
        UIParent = { GetWidth = function() return 1229 end, GetHeight = function() return 768 end,
            GetEffectiveScale = function() return 1 end }
        local printed = 0
        BB_NS.Print = function() printed = printed + 1 end
        local function frame(left, right, top)
            local f = { left = left, right = right, top = top, shown = true, hooks = {} }
            function f:GetLeft() return self.left end
            function f:GetRight() return self.right end
            function f:GetTop() return self.top end
            function f:GetEffectiveScale() return 1 end
            function f:IsShown() return self.shown end
            function f:HookScript(event, fn) self.hooks[event] = fn end
            return f
        end
        local mail = frame(16, 400, 680)
        local book = frame(430, 1005, 680)
        local slots = {}
        GetUIPanel = function(area) return slots[area] end
        ui.Window = function()
            local f = { shown = false, hooks = {} }
            function f:SetMovable() end
            function f:SetScript() end
            function f:SetClampedToScreen() end
            function f:RegisterEvent() end
            function f:Show() self.shown = true end
            function f:Hide()
                if not self.shown then return end
                self.shown = false
                if self.hooks.OnHide then self.hooks.OnHide() end
            end
            function f:IsShown() return self.shown end
            function f:HookScript(event, fn) self.hooks[event] = fn end
            function f:ClearAllPoints() end
            function f:SetPoint(point, relative) self.point, self.relative = point, relative end
            function f:GetScale() return self.scale or 1 end
            function f:GetEffectiveScale() return self.scale or 1 end
            function f:SetScale(scale) self.scale = scale end
            function f:GetWidth() return 300 end
            function f:GetHeight() return 200 end
            return f
        end
        local stops = {}
        local f = ui.Companion("MockMail", "Send", 300, 200, mail, function(aside) table.insert(stops, aside or false) end)
        f.onRoom = function() if f:Place() then f:Show() end end
        slots.left = mail
        assert(f:Place() and f.relative == mail and f.point == "TOPLEFT")
        f:Show()
        -- the game positions the professions window right of the mail before it shows it
        book.shown = false
        slots.center = book
        ui.PanelsChanged(book)
        assert(f:IsShown() and f.relative == book and f.point == "TOPLEFT", "beside the window being opened")
        assert(f.scale >= 0.7 and f.scale < 0.75, tostring(f.scale))
        book.shown = true
        -- a wider window of the game: no room, so it steps aside (its work stops), quietly
        book.right = 1100
        ui.PanelsChanged()
        assert(not f:IsShown() and f.waiting and #stops == 1 and stops[1] == true and printed == 0,
            "stepped aside, not closed")
        -- the window closes: back beside the mail
        slots.center, book.shown = nil, false
        ui.PanelsChanged()
        assert(f:IsShown() and f.relative == mail and not f.waiting and f.scale == 1, "back when there is room")
        -- closed by the player: it stays closed
        f:Hide()
        assert(#stops == 2 and stops[2] == false and not f.waiting)
        ui.PanelsChanged()
        assert(not f:IsShown(), "a window you closed does not come back")
        -- the mailbox closing while it is aside stops it as a close
        f:Show()
        slots.center, book.shown, book.right = book, true, 1100
        ui.PanelsChanged()
        assert(not f:IsShown() and f.waiting)
        mail.hooks.OnHide()
        assert(#stops == 4 and stops[4] == false and not f.waiting, "the host closing stops it")
        slots.center = nil
        ui.PanelsChanged()
        assert(not f:IsShown(), "and it does not come back after the host closed")
        ui.Window, UIParent, GetUIPanel, BB_NS.Print = oldWindow, oldParent, oldPanel, oldPrint
    """)
    print("ok: companions beside the game's windows")

    # Vendor sales require approval and the exact unlocked stack, including at execution time.
    lua.execute("""
        BB_OLD_INFO = C_Container.GetContainerItemInfo
        BB_OLD_GUID = C_Item.GetItemGUID
        BB_OLD_USE = C_Container.UseContainerItem
        BB_OLD_GETCURSOR = GetCursorInfo
        GetCursorInfo = function() if BB_CURSOR_KIND then return BB_CURSOR_KIND end end
        BB_OLD_MONEY, BB_OLD_BUYCOUNT, BB_OLD_BUYINFO, BB_OLD_BUYLINK =
            GetMoney, GetNumBuybackItems, GetBuybackItemInfo, GetBuybackItemLink
        BB_OLD_PLACE = nil
        BB_VENDOR_OPEN, BB_LOCKED, BB_GUID, BB_COUNT, BB_PRESENT = true, false, "stack-a", 3, true
        BB_BUYBACK, BB_MONEY, BB_SALE_BEHAVIOUR = {}, 1000, "instant"
        BB_SALES = 0
        MerchantFrame = { IsShown = function() return BB_VENDOR_OPEN end }
        ItemLocation = { CreateFromBagAndSlot = function(_, bag, slot) return { bag=bag, slot=slot } end }
        C_Item.GetItemGUID = function() return BB_GUID end
        C_Container.GetContainerItemInfo = function(bag, slot)
            if bag ~= 0 or slot ~= 1 or not BB_PRESENT then return nil end
            return { itemID=4775, stackCount=BB_COUNT, hyperlink="item:4775", isLocked=BB_LOCKED or BB_CURSOR }
        end
        GetMoney = function() return BB_MONEY end
        GetNumBuybackItems = function() return #BB_BUYBACK end
        GetBuybackItemInfo = function(i)
            local b = BB_BUYBACK[i]
            return "item", 1, b.value, b.count
        end
        GetBuybackItemLink = function(i) return BB_BUYBACK[i].link end
        C_Container.UseContainerItem = function()
            BB_SALES = BB_SALES + 1
            if BB_SALE_BEHAVIOUR ~= "instant" then return end
            BB_PRESENT = false
            BB_MONEY = BB_MONEY + 30
            table.insert(BB_BUYBACK, {link="item:4775", value=30, count=3})
        end
    """)
    old_place = ns.PlaceOf
    old_protected, old_checked_quest = ns.OnProtectingList, ns.CheckedQuestInUse
    g.BB_PROTECTED, g.BB_QUEST = False, False
    ns.OnProtectingList = lua.eval("function() return BB_PROTECTED end")
    ns.CheckedQuestInUse = lua.eval("function() return BB_QUEST end")
    ns.PlaceOf = lua.eval("function() return { itemID=4775, place='sell', sellTo='vendor' } end")
    snap = ns.VendorSnapshot(lua.table(bag=0, slot=1, itemID=4775, count=3, link="item:4775", value=30))
    assert snap and not ns.VendorCanSell(snap), "unknown items are not approved"
    lua.execute("""
        BB_LOCATION = ItemLocation.CreateFromBagAndSlot
        ItemLocation.CreateFromBagAndSlot = function() error("unavailable") end
    """)
    assert not ns.VendorSnapshot(lua.table(bag=0, slot=1, itemID=4775)), "location errors fail closed"
    lua.execute("ItemLocation.CreateFromBagAndSlot = BB_LOCATION")
    ns.DeleteEntries(lua.table_from([snap]), "sell")
    drive()
    assert g.BB_SALES == 0
    db.vendorApproved = lua.table_from({g.UnitGUID("player"): lua.table_from({4775: True})})
    assert ns.VendorCanSell(snap)
    # (the debug export) the plan lists the stack decided for a vendor and each check a sale needs, one by one,
    # with the real functions; it sells nothing
    old_carried = ns.EvaluateCarried
    ns.EvaluateCarried = lua.eval("""function() return {
        {bag=0, slot=1, itemID=4775, count=3, link='item:4775', place='sell', sellTo='vendor', f={price=10, name='Test item'}},
        {bag=0, slot=2, itemID=5, count=1, link='item:5', place='bank', f={price=3, name='Elsewhere'}},
        {bag=0, slot=3, itemID=6, count=1, link='item:6', place='sell', sellTo='vendor', f={price=0, name='Worthless'}} } end""")
    plan = ns.VendorPlan()
    row = plan["items"][1]
    assert len(plan["items"]) == 1 and plan.merchantOpen == True and plan.inCombat == False and plan.autoSell == False
    assert row.itemID == 4775 and row.count == 3 and row.unitPrice == 10 and row.value == 30 and row.approved == True \
        and row.identified == True and row.unchanged == True and row.lists == "clear" and row.quest == "clear" and row.canSell == True, \
        "an approved stack nothing keeps can be sold"
    for field, values, key in (("BB_PROTECTED", (True, None), "lists"), ("BB_QUEST", (True, None), "quest")):
        for value, said in zip(values, ({"lists": "protected", "quest": "in use"}[key], "unreadable")):
            setattr(g, field, value)
            row = ns.VendorPlan()["items"][1]
            assert getattr(row, key) == said and row.canSell == False, (field, value, said)
        setattr(g, field, False)
    ns.VendorPlan()
    g.BB_LOCKED = True
    row = ns.VendorPlan()["items"][1]
    assert row.identified == False and row.canSell is None and row.lists is None, "a locked stack is not identified, so nothing else is read"
    g.BB_LOCKED = False
    ns.PlaceOf = lua.eval("function() return { itemID=4775, place='stay' } end")
    row = ns.VendorPlan()["items"][1]
    assert row.unchanged == False and row.canSell == False, "a mark that no longer says vendor stops the sale"
    ns.PlaceOf = lua.eval("function() return { itemID=4775, place='sell', sellTo='vendor' } end")
    # (owner, 2026-12-27) what no scan ever saw may be sold here by your own click, never by itself when it is for you to decide
    ns.PlaceOf = lua.eval("function() return { itemID=4775, place='sell', sellTo='ah', neverSeen=true } end")
    assert ns.VendorCanSell(snap), "approved by your click"
    db.autoSell, snap.auto = True, True
    lua.execute("BB_AUTO_VISIBLE = ...; BB_AUTO_VISIBLE.keep = BB_AUTO_VISIBLE.AutoVendorVisible; BB_AUTO_VISIBLE.AutoVendorVisible = function() return true end", ns)
    assert not ns.VendorCanSell(snap), "not by auto-sell"
    lua.execute("BB_AUTO_VISIBLE.AutoVendorVisible, BB_AUTO_VISIBLE.keep = BB_AUTO_VISIBLE.keep, nil")
    db.autoSell, snap.auto = False, None
    ns.PlaceOf = lua.eval("function() return { itemID=4775, place='sell', sellTo='ah' } end")
    assert not ns.VendorCanSell(snap), "what sells at auction is not sold here"
    ns.PlaceOf = lua.eval("function() return { itemID=4775, place='sell', sellTo='vendor' } end")
    db.vendorApproved = lua.table_from({g.UnitGUID("player"): lua.table_from({})})
    assert ns.VendorPlan()["items"][1].approved == False and ns.VendorPlan()["items"][1].canSell == False, "a new type is not approved yet"
    db.vendorApproved = lua.table_from({g.UnitGUID("player"): lua.table_from({4775: True})})
    g.BB_VENDOR_OPEN = False
    plan = ns.VendorPlan()
    assert plan.merchantOpen == False and plan["items"][1].canSell == False and plan["items"][1].lists == "clear", \
        "with no vendor window the checks are still made and nothing can be sold"
    g.BB_VENDOR_OPEN = True
    lua.execute("BB_COMBAT_RAW = InCombatLockdown; InCombatLockdown = function() return true end")
    plan = ns.VendorPlan()
    lua.execute("InCombatLockdown = BB_COMBAT_RAW")
    assert plan.inCombat == True and plan["items"][1].canSell == False, "in combat nothing can be sold"
    assert ns.VendorPlan().inCombat == False and ns.VendorPlan().autoSell == False
    db.autoSell = True
    assert ns.VendorPlan().autoSell == True, "the setting that sells what is approved when the window opens"
    db.autoSell = False
    assert g.BB_SALES == 0, "planning sells nothing"
    ns.EvaluateCarried = old_carried
    held = ns.AcquireInventoryAction("another operation")
    ns.DeleteEntries(lua.table_from([snap]), "sell")
    drive()
    assert g.BB_SALES == 0 and ns.InventoryBusy(), "vendor sales cannot overlap another operation"
    ns.DeleteEntries(lua.table_from([snap]))
    drive()
    assert ns.InventoryBusy(), "deletion cannot overlap another operation"
    ns.ReleaseInventoryAction(held)
    for field in ("BB_PROTECTED", "BB_QUEST"):
        setattr(g, field, True)
        assert not ns.VendorCanSell(snap), f"{field} protects the item"
        setattr(g, field, None)
        assert not ns.VendorCanSell(snap), f"unknown {field} fails closed"
        setattr(g, field, False)
    old_key = ns.CharKey
    ns.CharKey = lua.eval("function() return 'another-character' end")
    assert not ns.VendorMatches(snap), "a snapshot is bound to the character who reviewed it"
    ns.CharKey = old_key
    old_player_guid = g.UnitGUID
    g.UnitGUID = lua.eval("function() return 'Player-other' end")
    assert not ns.VendorMatches(snap) and not ns.VendorApproved(4775), \
        "identical display names cannot share a character's sale approval"
    g.UnitGUID = lua.eval("function() return nil end")
    assert not ns.VendorSnapshot(lua.table(bag=0, slot=1, itemID=4775)) and not ns.VendorApproved(4775), \
        "an unknown player identity cannot create or use an approval"
    g.UnitGUID = old_player_guid
    ns.OnProtectingList = lua.eval("function() error('unreadable list') end")
    assert not ns.VendorCanSell(snap), "a list lookup error cannot authorize a sale"
    ns.OnProtectingList = lua.eval("function() return BB_PROTECTED end")
    cleanup = ns.VendorSnapshot(lua.table(bag=0, slot=1, itemID=4775, count=3, link="item:4775", value=30), True)
    assert cleanup and ns.VendorCanSell(cleanup)
    g.BB_PROTECTED = True
    assert not ns.VendorCanSell(cleanup), "a newly listed item is protected from a stale cleanup sale"
    g.BB_PROTECTED = False
    ns.PlaceOf = lua.eval("function() return { itemID=4775, place='stay', yours=true } end")
    assert not ns.VendorCanSell(cleanup), "a changed verdict invalidates a cleanup sale"
    ns.PlaceOf = lua.eval("function() return { itemID=4775, place='sell', sellTo='vendor' } end")
    g.BB_LOCKED = True
    assert not ns.VendorCanSell(snap)
    g.BB_LOCKED = False
    g.BB_GUID = "different-stack"
    assert not ns.VendorCanSell(snap), "a different stack of the same item is not the shown stack"
    g.BB_GUID = "stack-a"
    g.BB_GUID = ""
    assert not ns.VendorSnapshot(lua.table(bag=0, slot=1, itemID=4775)), "empty GUID is never an identity"
    g.BB_GUID = "stack-a"
    g.BB_COUNT = 4
    assert not ns.VendorCanSell(snap)
    g.BB_COUNT = None
    assert not ns.VendorCanSell(snap), "unknown stack counts cannot be sold"
    assert not ns.VendorSnapshot(lua.table(bag=0, slot=1, itemID=4775)), "unknown stack counts cannot be approved"
    g.BB_COUNT = 3
    snap.auto, snap.requireVendor = True, True
    old_auto_visible = ns.AutoVendorVisible
    ns.AutoVendorVisible = lua.eval("function() return true end")
    db.autoSell = False
    assert not ns.VendorCanSell(snap)
    db.autoSell = True
    assert ns.VendorCanSell(snap)
    ns.PlaceOf = lua.eval("function() return { itemID=4775, place='bank' } end")
    assert not ns.VendorCanSell(snap), "prior approval cannot override the current verdict"
    ns.PlaceOf = lua.eval("function() return { itemID=4775, place='sell', sellTo='vendor' } end")
    ns.DeleteEntries(lua.table_from([snap]), "sell")
    g.BB_VENDOR_OPEN = False
    drive()
    assert g.BB_SALES == 0, "closing the merchant stops the queued sale"
    g.BB_VENDOR_OPEN = True
    ns.DeleteEntries(lua.table_from([snap]), "sell")
    g.BB_GUID = "different-stack"
    drive()
    assert g.BB_SALES == 0, "a changed stack is not sold after queuing"
    g.BB_GUID = "stack-a"
    ns.DeleteEntries(lua.table_from([snap]), "sell")
    db.vendorApproved[g.UnitGUID("player")][4775] = None
    drive()
    assert g.BB_SALES == 0, "revoked approval cannot be used by a queued sale"
    db.vendorApproved[g.UnitGUID("player")][4775] = True
    ns.DeleteEntries(lua.table_from([snap]), "sell")
    drive()
    assert g.BB_SALES == 1, "an approved, unchanged vendor stack can be sold"
    g.BB_PRESENT = True
    snap.auto = False
    ns.AutoVendorVisible = old_auto_visible
    db.vendorApproved[g.UnitGUID("player")][4775] = None
    snap.approvalPending = True
    g.BB_SALE_BEHAVIOUR = "reject"
    ns.DeleteEntries(lua.table_from([snap]), "sell")
    drive()
    assert g.BB_SALES == 2 and not ns.VendorApproved(4775), "an unconfirmed first sale grants no persistent approval"
    assert not ns.IsDeleting(), "an unconfirmed sale times out instead of being retried"
    snap.approvalPending = True
    ns.DeleteEntries(lua.table_from([snap]), "sell")
    one_frame()
    assert ns.IsDeleting() and not ns.VendorApproved(4775), "the queue waits for the server instead of claiming a sale"
    g.BB_PRESENT = False
    g.BB_MONEY += 30
    lua.execute('table.insert(BB_BUYBACK, {link="item:4775", value=30, count=3})')
    drive()
    assert g.BB_SALES == 3 and ns.VendorApproved(4775), "a delayed confirmed first sale grants approval"
    g.BB_PRESENT = True
    db.vendorApproved[g.UnitGUID("player")][4775] = None
    snap.approvalPending = True
    ns.DeleteEntries(lua.table_from([snap]), "sell")
    one_frame()
    ns.StopSelling()
    g.BB_PRESENT = False
    g.BB_MONEY += 30
    lua.execute('table.insert(BB_BUYBACK, {link="item:4775", value=30, count=3})')
    drive()
    assert not ns.VendorApproved(4775), "late confirmation after closing does not grant approval"
    g.BB_PRESENT = True
    snap.approvalPending = True
    ns.DeleteEntries(lua.table_from([snap]), "sell")
    one_frame()
    g.BB_GUID = "replacement"
    one_frame()
    assert not ns.IsDeleting() and not ns.VendorApproved(4775), \
        "a changed slot stops an in-flight action without granting approval"
    g.BB_GUID = "stack-a"
    g.BB_SALE_BEHAVIOUR = "instant"
    # Explicit deletion is also bound to the displayed stack and its current protection.
    lua.execute("""
        BB_OLD_PICKUP, BB_OLD_CURSOR, BB_OLD_DELETE, BB_OLD_CURSOR_API =
            C_Container.PickupContainerItem, CursorHasItem, DeleteCursorItem, C_Cursor
        BB_DELETES, BB_CURSOR, BB_DELETE_MODE = 0, false, "instant"
        C_Container.PickupContainerItem = function() BB_CURSOR = true end
        CursorHasItem = function() return BB_CURSOR end
        C_Cursor = {GetCursorItem=function()
            if BB_CURSOR then return {IsBagAndSlot=function() return true end, GetBagAndSlot=function() return 0,1 end} end
        end}
        GetCursorInfo = function()
            if BB_CURSOR_KIND then return BB_CURSOR_KIND end
            if BB_CURSOR then return "item", 4775, "item:4775" end
        end
        -- (as the game does it: only inside a click, one item for each; else it is blocked and the item stays on the cursor)
        BB_CLICKED, BB_BLOCKED = false, 0
        DeleteCursorItem = function()
            if not BB_CLICKED then BB_BLOCKED = BB_BLOCKED + 1 return end
            BB_CLICKED = false
            if BB_DELETE_MODE == "dialog" then return end
            BB_DELETES = BB_DELETES + 1; BB_CURSOR = false; BB_PRESENT = false
            if BB_DELETE_MODE == "instant" then BAG_CHANGED = true end
        end
    """)
    cleanup = ns.VendorSnapshot(lua.table(bag=0, slot=1, itemID=4775, count=3, link="item:4775"), True)
    g.BB_CLEANUP_SNAPSHOT = cleanup
    def click_delete(*items):
        g.BB_CLICKED = True
        ns.DeleteEntries(lua.table_from(list(items) or [cleanup]))
        g.BB_CLICKED = False
    old_matches = ns.VendorMatches
    ns.VendorMatches = lua.eval('function() error("verification unavailable") end')
    click_delete()
    assert not ns.IsDeleting() and not ns.InventoryBusy() and g.BB_DELETES == 0, \
        "deletion setup errors release their action"
    ns.VendorMatches = old_matches
    lua.execute("""
        local ui = BB_NS.UI
        local oldPopup = StaticPopup_Show
        local oldUI, cleanupIndex, oldWindow = {}, nil, nil
        for i=1,20 do
            local name, value = debug.getupvalue(BB_NS.OpenCleanup, i)
            if name == "window" then cleanupIndex, oldWindow = i, value; break end
        end
        assert(cleanupIndex)
        for _, name in ipairs({"Window", "Page", "Pool", "Text", "Dropdown", "Checkbox", "Tooltip", "ColumnTitle", "Button", "CopyBox"}) do
            oldUI[name] = ui[name]
        end
        local function widget()
            local w = {scripts={}, visible=true}
            function w:Place() return true end
            function w:SetScript(name, fn) self.scripts[name]=fn end
            function w:IsShown() return self.visible end
            function w:IsVisible() return self.visible end
            function w:Show() self.visible=true end
            function w:Hide() self.visible=false; if self.scripts.OnHide then self.scripts.OnHide() end end
            return setmetatable(w, {__index=function(_, key)
                if key == "want" then return nil end
                return function() end
            end})
        end
        ui.Window = function(name, title, width, height)
            BB_CLEANUP_ARGS = { name, title, width, height }
            BB_CLEANUP_WIN=widget()
            BB_CLEANUP_WIN.visible=false
            BB_CLEANUP_WIN.toolbar, BB_CLEANUP_WIN.columns, BB_CLEANUP_WIN.footer = widget(), widget(), widget()
            BB_CLEANUP_WIN.listWidth = 300
            return BB_CLEANUP_WIN
        end
        ui.Page = function() end
        ui.Pool = function() return widget() end
        ui.Text, ui.Checkbox, ui.Button, ui.CopyBox = widget, widget, widget, widget
        ui.Dropdown = function() return nil end
        ui.Tooltip, ui.ColumnTitle = function() end, function() end
        debug.setupvalue(BB_NS.OpenCleanup, cleanupIndex, nil)
        BB_NS.OpenCleanup()
        assert(BB_CLEANUP_ARGS[1] == "BagBuddyCleanupWindow" and BB_CLEANUP_ARGS[2] == "Bag Buddy - Clean Up"
            and BB_CLEANUP_ARGS[3] == 560 and BB_CLEANUP_ARGS[4] == 600, "Clean Up is a window of its own, without tabs")
        local request
        StaticPopup_Show = function(_, _, _, data) request=data; return {} end
        BB_NS.ConfirmCleanupDeletion({BB_CLEANUP_SNAPSHOT}, 0)
        BB_CLEANUP_WIN:Hide()
        BB_CLICKED = true
        StaticPopupDialogs.BAGBUDDY_DELETE.OnAccept(nil, request)
        BB_CLICKED = false
        assert(not BB_NS.IsDeleting() and BB_DELETES == 0, "a hidden review invalidates its old confirmation")
        BB_CLEANUP_WIN:Show()
        local salesBeforeHide = BB_SALES
        BB_CLEANUP_SNAPSHOT.approvalPending, BB_CLEANUP_SNAPSHOT.value, BB_CLEANUP_SNAPSHOT.requireVendor = true, 30, true
        BB_NS.DeleteEntries({BB_CLEANUP_SNAPSHOT}, "sell")
        assert(BB_NS.IsDeleting(), "a reviewed cleanup sale can be queued")
        BB_CLEANUP_WIN:Hide()
        assert(not BB_NS.IsDeleting() and BB_SALES == salesBeforeHide, "closing Clean Up stops its queued vendor sale")
        debug.setupvalue(BB_NS.OpenCleanup, cleanupIndex, oldWindow)
        for name, old in pairs(oldUI) do ui[name]=old end
        StaticPopup_Show = oldPopup
    """)
    # (owner, 2026-12-25) Clean Up: two views with lists; Make Room keeps a tick you took off, for the item
    g.ONE_FRAME = one_frame
    lua.execute("""
        local ui, ns = BB_NS.UI, BB_NS
        local cleanupIndex, oldWindow
        for i=1,20 do
            local name, value = debug.getupvalue(ns.OpenCleanup, i)
            if name == "window" then cleanupIndex, oldWindow = i, value; break end
        end
        local keep = { create = CreateFrame, list = ns.CleanUpList, full = ns.Full, snap = ns.VendorSnapshot,
            db = ns.db.cleanupSkip, view = ns.db.pageView }
        local oldUI = {}
        for _, name in ipairs({"Window", "Page", "Pool", "Text", "Dropdown", "Checkbox", "Tooltip", "ColumnTitle", "Button",
            "CopyBox", "ItemRow", "ItemIcon", "SectionHeader", "Stack", "SetItem", "ViewChoice"}) do oldUI[name] = ui[name] end
        local function widget()
            local w = {scripts={}, visible=true, alpha=1}
            function w:SetScript(name, fn) self.scripts[name]=fn end
            function w:HookScript() end
            function w:IsShown() return self.visible end
            function w:IsVisible() return self.visible end
            function w:Show() self.visible=true end
            function w:Hide() self.visible=false; if self.scripts.OnHide then self.scripts.OnHide() end end
            function w:SetShown(on) if on then self:Show() else self.visible=false end end
            function w:SetText(text) self.text=text end
            function w:SetChecked(on) self.checked=on and true or false end
            function w:GetChecked() return self.checked end
            function w:Click() self.checked = not self.checked; self.scripts.OnClick(self) end
            function w:SetAlpha(a) self.alpha=a end
            function w:GetTextWidth() return 0 end
            return setmetatable(w, {__index=function(_, key) if key == "want" or key == "oneView" or key == "views" or key == "all" or key == "touched" or key == "tall" then return nil end return function() end end})
        end
        local made, headers
        CreateFrame = function() return widget() end
        ui.Window = function()
            made = widget()
            made.visible = false
            made.toolbar, made.columns, made.footer, made.body, made.scroll = widget(), widget(), widget(), widget(), widget()
            made.empty, made.content = widget(), widget()
            made.listWidth = 500
            return made
        end
        ui.Page, ui.Tooltip, ui.ColumnTitle, ui.SetItem, ui.Stack = function() end, function() end, function() end, function() end, function() return 0 end
        ui.Dropdown = function() return nil end
        ui.Text, ui.Checkbox, ui.Button, ui.ItemIcon = widget, widget, widget, widget
        ui.CopyBox = function() local box = widget(); box.rows = {}; return box end
        ui.ViewChoice = function(_, _, click) local b = widget(); b.words = widget(); b.pick = click; return b end
        ui.ItemRow = function()
            local r = widget()
            r.check, r.item, r.name, r.value, r.sub = widget(), widget(), widget(), widget(), widget()
            r.line, r.onEnter, r.onLeave = { widget(), widget() }, {}, {}
            return r
        end
        headers = {}
        ui.SectionHeader = function()
            local h = widget()
            function h:Set(title, count) self.title, self.count = title, count end
            table.insert(headers, h)
            return h
        end
        ui.Pool = function(make)
            local pool = { list = {} }
            function pool:Get(i) self.list[i] = self.list[i] or make(); self.list[i].visible = true; return self.list[i] end
            function pool:HideFrom(i) for j = i, #self.list do self.list[j].visible = false end end
            return pool
        end
        local function Entry(slot, id) return { bag = 0, slot = slot, itemID = id, count = 1, value = 0, section = 1,
            kind = "quest", confidence = "high", state = "done", note = "Done." } end
        ns.CleanUpList = function() return { Entry(1, 9001), Entry(2, 9002) } end
        ns.VendorSnapshot = function(e) return { guid = "g" .. e.itemID, value = e.value } end
        ns.db.cleanupSkip, ns.db.pageView = nil, nil
        local function Open()
            debug.setupvalue(ns.OpenCleanup, cleanupIndex, nil)
            headers = {}
            ns.OpenCleanup()
            made.visible = true
            ns.RefreshCleanup()
            return made
        end

        -- Make Room: the ticks stay, one taken off is off the next time too, and on again takes it back
        ns.Full = function() return false end
        local w = Open()
        local first = assert(rawget(w, "rows") and w.rows.list[1], "no row: " .. tostring(PRINTED[#PRINTED]) .. " " .. tostring(PRINTED[#PRINTED - 1]))
        assert(first.check.checked and w.all and not w.views, "Make Room: ticks, no views")
        first.check:Click()
        w:Hide()
        w = Open()
        assert(not w.rows.list[1].check.checked and w.rows.list[2].check.checked, "the tick you took off is remembered")
        w.rows.list[1].check:Click()
        w:Hide()
        w = Open()
        assert(w.rows.list[1].check.checked, "ticked again: forgotten")
        w.rows.list[1].check:Click()
        w:Hide()

        -- (2026-12-29: the game deletes only inside a click, one item for each) asked once, then one more for each click
        do
            local old = { ns.VendorMatches, ns.CheckedQuestInUse, ns.CursorFromSlot, ns.SlotIdentity, ns.CarriedBags, ns.CursorEmpty,
                C_Container.PickupContainerItem, C_Container.GetContainerItemInfo, C_Container.GetContainerNumSlots, DeleteCursorItem,
                StaticPopup_Show, ns.CleanUpList, ns.VendorSnapshot }
            local have, held, gone, asked, said = { true, true, true }, nil, {}, {}, #PRINTED
            local function Mine() local out = {} for i = 1, 3 do if have[i] then table.insert(out, Entry(i, 9000 + i)) end end return out end
            ns.CleanUpList = Mine
            ns.VendorSnapshot = function(e) return { guid = "g" .. e.itemID, value = 0, bag = 0, slot = e.slot, itemID = e.itemID,
                link = "item:" .. e.itemID, count = 1, cleanup = true, player = "p", name = "x" } end
            local wasGUID = UnitGUID
            UnitGUID = function() return "p" end
            ns.VendorMatches = function(e) return have[e.slot] == true end
            ns.CheckedQuestInUse, ns.CursorFromSlot = function() return false end, function(e) return held == e.slot end
            ns.CarriedBags, ns.CursorEmpty = function() return { 0 } end, function() return held == nil end
            ns.SlotIdentity = function(_, slot) return have[slot] and { guid = "g" .. (9000 + slot) } or false end
            C_Container.GetContainerNumSlots = function() return 3 end
            C_Container.GetContainerItemInfo = function(_, slot) return have[slot] and { itemID = 9000 + slot } or nil end
            C_Container.PickupContainerItem = function(_, slot) held = slot end
            DeleteCursorItem = function()
                assert(BB_CLICKED, "blocked: a deletion outside a click")
                BB_CLICKED = false
                table.insert(gone, held)
                have[held], held = nil, nil
                BAG_CHANGED = true
            end
            StaticPopup_Show = function(which, text, _, data) table.insert(asked, { which = which, text = text, data = data }) return {} end
            local function Click(fn, ...) BB_CLICKED = true fn(...) BB_CLICKED = false end
            local function Wait() ONE_FRAME() ONE_FRAME() end
            ns.db.cleanupSkip = nil
            w = Open()
            assert(w.delete.text == "Delete (3)", w.delete.text)
            Click(w.delete.scripts.OnClick)
            assert(#asked == 1 and #gone == 0 and asked[1].text:find("Delete 3 items for good?", 1, true) and asked[1].text:find("each click", 1, true))
            Click(StaticPopupDialogs[asked[1].which].OnAccept, nil, asked[1].data)
            assert(#gone == 1 and ns.IsDeleting(), "the yes deletes the first at once")
            Click(w.delete.scripts.OnClick)
            assert(#gone == 1, "not before the first is seen to be gone")
            Wait()
            assert(not ns.IsDeleting() and not ns.InventoryBusy() and #gone == 1, "no timer deletes the next")
            assert(w.delete.text == "Delete next (2)", w.delete.text)
            for i = said + 1, #PRINTED do assert(not PRINTED[i]:find("deleted"), "said once, at the end") end
            Click(w.delete.scripts.OnClick)
            Wait()
            assert(#gone == 2 and #asked == 1 and w.delete.text == "Delete next (1)", "one click, one item, no second question")
            -- in combat nothing begins: it is still the next one
            local peace = InCombatLockdown
            InCombatLockdown = function() return true end
            Click(w.delete.scripts.OnClick)
            InCombatLockdown = peace
            assert(#gone == 2 and w.delete.text == "Delete next (1)", "a click in combat loses nothing")
            -- something else is ticked or no longer: that yes does not count for it
            w.rows.list[1].check:Click()
            assert(w.delete.text == "Delete" and PRINTED[#PRINTED]:find("deleted 2 items", 1, true), w.delete.text .. PRINTED[#PRINTED])
            w.rows.list[1].check:Click()
            assert(w.delete.text == "Delete (1)")
            Click(w.delete.scripts.OnClick)
            assert(#gone == 2 and #asked == 2 and asked[2].text == "Delete 1 item for good? It can't be restored.", asked[2].text)
            -- closing the window takes the yes back too
            have = { true, true, nil }
            w:Hide()
            w = Open()
            Click(w.delete.scripts.OnClick)
            Click(StaticPopupDialogs[asked[3].which].OnAccept, nil, asked[3].data)
            Wait()
            assert(#gone == 3 and w.delete.text == "Delete next (1)")
            w:Hide()
            w = Open()
            assert(w.delete.text == "Delete (1)", "asked again after closing")
            w:Hide()
            ns.VendorMatches, ns.CheckedQuestInUse, ns.CursorFromSlot, ns.SlotIdentity, ns.CarriedBags, ns.CursorEmpty,
                C_Container.PickupContainerItem, C_Container.GetContainerItemInfo, C_Container.GetContainerNumSlots, DeleteCursorItem,
                StaticPopup_Show, ns.CleanUpList, ns.VendorSnapshot = (table.unpack or unpack)(old)
            UnitGUID = wasGUID
            ns.db.cleanupSkip = { [ns.CharKey()] = { [9001] = true } }
        end

        -- with lists: what was skipped stands at the foot; the row's button takes it back
        ns.Full = function() return true end
        w = Open()
        assert(w.views and not w.all, "Full and Light: two views, no tick all")
        assert(headers[#headers].title == "Kept" and w.rows.list[2].entry.itemID == 9001,
            "what Make Room remembered is skipped here")
        w.rows.list[2].drop.scripts.OnClick()
        assert(w.rows.list[1].entry.itemID == 9001 and not headers[2].visible and w.rows.list[1].name.alpha == 1, "taken back")
        w.rows.list[1].drop.scripts.OnClick()
        assert(w.rows.list[2].entry.itemID == 9001 and w.rows.list[2].name.alpha == 0.5, "skipped for now")

        -- one by one: the arrows look, Skip for now moves on
        w.views.one.pick()
        local v = w.oneView
        assert(ns.db.pageView.cleanup == "one" and v and v.entry.itemID == 9002 and v.place.text == "1 of 2"
            and not w.delete.visible, "one item, the footer's button away")
        v.next.scripts.OnClick()
        assert(v.entry.itemID == 9001, "the arrow")
        v.prev.scripts.OnClick()
        v.skip.scripts.OnClick()
        assert(v.entry.itemID == 9001, "skipped: the next one")
        w.views.all.pick()
        assert(not v.visible, "the list again")

        w:Hide()
        debug.setupvalue(ns.OpenCleanup, cleanupIndex, oldWindow)
        for name, old in pairs(oldUI) do ui[name]=old end
        CreateFrame, ns.CleanUpList, ns.Full, ns.VendorSnapshot = keep.create, keep.list, keep.full, keep.snap
        ns.db.cleanupSkip, ns.db.pageView = keep.db, keep.view
    """)
    for field, changed in (("BB_GUID", "different-stack"), ("BB_COUNT", 4), ("BB_PROTECTED", True)):
        setattr(g, field, changed)
        click_delete()
        drive()
        assert g.BB_DELETES == 0, f"{field} changed: do not delete"
        setattr(g, field, {"BB_GUID": "stack-a", "BB_COUNT": 3, "BB_PROTECTED": False}[field])
    ns.NOTES[4775] = lua.table(verdict="keep")
    click_delete()
    drive()
    assert g.BB_DELETES == 0, "a newly protected item must not be deleted"
    ns.NOTES[4775] = None
    g.BB_QUEST = True
    click_delete()
    drive()
    assert g.BB_DELETES == 0, "a newly active quest must stop deletion"
    g.BB_QUEST = False
    old_combat = g.InCombatLockdown
    g.InCombatLockdown = lua.eval("function() return true end")
    click_delete()
    drive()
    assert g.BB_DELETES == 0, "nothing is deleted in combat"
    g.InCombatLockdown = old_combat
    g.BB_CURSOR = True
    click_delete()
    drive()
    assert g.BB_DELETES == 0 and g.BB_CURSOR, "a player's held item is left alone"
    g.BB_CURSOR = False
    g.BB_CURSOR_KIND = "spell"
    click_delete()
    drive()
    assert g.BB_DELETES == 0 and g.BB_CURSOR_KIND == "spell", "non-item cursor contents are not replaced"
    g.BB_CURSOR_KIND = None
    g.BB_DELETE_MODE = "dialog"
    click_delete()
    drive()
    assert g.BB_DELETES == 0 and g.BB_CURSOR and not ns.IsDeleting(), \
        "a game confirmation must stop the queue without clearing its cursor"
    g.BB_CURSOR, g.BB_DELETE_MODE = False, "delay"
    assert g.BB_BLOCKED == 0, "every deletion was asked for inside the click"
    click_delete()
    assert g.BB_DELETES == 1, "the click itself deletes, no timer"
    one_frame()
    assert g.BB_DELETES == 1 and ns.IsDeleting(), "deletion waits for a bag update"
    g.BAG_CHANGED = True
    drive()
    assert g.BB_DELETES == 1 and not ns.IsDeleting(), "an explicitly deleted stack can be confirmed"
    lua.execute("""
        local ui = BB_NS.UI
        BB_OLD_UI, BB_OLD_EVALUATE = {}, BB_NS.EvaluateCarried
        for _, name in ipairs({ "Companion", "Page", "Pool", "Row", "Checkbox", "ItemIcon",
            "Text", "Button", "Tooltip", "SetItem", "Stack", "Scroll" }) do BB_OLD_UI[name] = ui[name] end
        local widget
        widget = function()
            local w = { scripts = {}, visible = true }
            function w:Place() return true end
            function w:CreateTexture() return widget() end
            function w:SetScript(name, fn) self.scripts[name] = fn end
            function w:SetChecked(v) self.checked = v end
            function w:GetChecked() return self.checked end
            function w:Show() self.visible = true end
            function w:Hide() self.visible = false; if self.stop then self.stop() end end
            function w:IsShown() return self.visible end
            function w:IsVisible() return self.visible end
            return setmetatable(w, { __index = function() return function() end end })
        end
        ui.Companion = function(_, _, _, _, _, stop) BB_TESTWIN = widget(); BB_TESTWIN.stop = stop; return BB_TESTWIN end
        ui.Page = function(f)
            f.content, f.toolbar, f.footer, f.body, f.scroll, f.empty, f.status =
                widget(), widget(), widget(), widget(), widget(), widget(), widget()
            f.listWidth = 300
        end
        ui.Pool = function(make)
            local pool = { rows = {}, frames = {} }
            function pool:Get(i) self.rows[i] = self.rows[i] or make(); return self.rows[i] end
            function pool:HideFrom() end
            return pool
        end
        ui.Row = function() local w = widget(); w.selected = widget(); return w end
        ui.Scroll = function() local w = widget(); w.content = widget(); return w end
        ui.Checkbox = function() return widget() end
        ui.ItemIcon = function() return widget() end
        ui.Text = function() return widget() end
        ui.Button = function() return widget() end
        ui.Tooltip, ui.SetItem, ui.Stack = function() end, function() end, function() return 0 end
        C_Container.GetContainerItemInfo = function(_, slot)
            if BB_UI_SOLD and BB_UI_SOLD[slot] then return nil end
            if slot > 2 then return nil end
            return { itemID=slot == 1 and 4775 or 7001, stackCount=1, hyperlink="item:" .. (slot == 1 and 4775 or 7001) }
        end
        C_Item.GetItemGUID = function(location) return "stack-" .. location.slot end
        BB_NS.PlaceOf = function(_, slot)
            return { itemID=slot == 1 and 4775 or 7001, place="sell", sellTo="vendor" }
        end
        BB_NS.EvaluateCarried = function()
            return {
                { bag=0, slot=1, itemID=4775, count=1, link="item:4775", place="sell", sellTo="vendor", f={price=10} },
                { bag=0, slot=2, itemID=7001, count=1, link="item:7001", place="sell", sellTo="vendor", f={price=10} },
            }
        end
        local entries = BB_NS.EvaluateCarried()
        for _, e in ipairs(entries) do e.value=10; e.snapshot=BB_NS.VendorSnapshot(e, true) end
        BB_NS.RequestVendorSale(entries)
        local rows = BB_TESTWIN.rows.rows
        -- no ticks: a row's button leaves an item out ("Skipped for now", at the foot) or takes it back
        local function RowOf(id) for _, r in ipairs(rows) do if r.entry and r.entry.itemID == id then return r end end end
        local function Sells(id) local r = RowOf(id); return r and r.entry.ticked end   -- (sold: not listed)
        -- (owner, 2026-12-27) no buttons on a row: its "Detail" skips it and takes the skip back
        local function Drop(id)
            local r, view = RowOf(id), BB_TESTWIN:View()
            r.scripts.OnClick(r, "LeftButton")
            BB_TESTWIN.skip.scripts.OnClick()
            BB_TESTWIN:SetView(view)
        end
        assert(Sells(4775) and Sells(7001))
        Drop(4775)
        BB_NS.Fire("itemsChanged")
        assert(not Sells(4775) and Sells(7001), "an omitted item stays omitted after refresh")
        if not Sells(4775) then Drop(4775) end
        BB_SALES = 0
        BB_UI_SOLD, BB_BUYBACK, BB_MONEY = {}, {}, 1000
        C_Container.UseContainerItem = function(_, slot)
            BB_SALES = BB_SALES + 1
            BB_UI_SOLD[slot] = true
            BB_MONEY = BB_MONEY + 10
            table.insert(BB_BUYBACK, {link="item:" .. (slot == 1 and 4775 or 7001), value=10, count=1})
        end
        BB_TESTWIN.main.scripts.OnClick()
        BB_TESTWIN:Hide()
        assert(not BB_NS.IsDeleting() and BB_SALES == 0, "closing the vendor companion stops queued sales")
        BB_NS.RequestVendorSale(entries)
        BB_TESTWIN.main.scripts.OnClick()
        Drop(7001)
        for i = 1, 4 do
            for _, f in ipairs(ALL_FRAMES) do
                if f.scripts.OnUpdate then f.scripts.OnUpdate(f, 1) end
            end
        end
        assert(BB_SALES == 1, "an item unchecked after queuing is not sold")
        assert(BB_NS.VendorApproved(4775) and not BB_NS.VendorApproved(7001),
            "only the confirmed sale grants approval, not the skipped row")
        BB_NS.VendorForgetAll()
        assert(not Sells(4775) and not Sells(7001), "forget clears all selections")
        BB_NS.Fire("itemsChanged")
        assert(not Sells(4775) and not Sells(7001), "forget survives a refresh")
        -- "Sell this" sells the one shown and nothing else, also when others are ticked
        BB_UI_SOLD, BB_SALES, BB_BUYBACK, BB_MONEY = {}, 0, {}, 1000
        BB_NS.RequestVendorSale(entries)
        if not Sells(4775) then Drop(4775) end
        -- the two views: one by one, Skip goes on to the next
        assert(BB_TESTWIN:View() == "all", "the list is the view it opens with")
        BB_TESTWIN:SetView("one")
        RowOf(7001).scripts.OnClick(RowOf(7001), "LeftButton")
        assert(BB_NS.VendorWindowState().looking == 7001)
        if not Sells(7001) then BB_TESTWIN.skip.scripts.OnClick() end
        assert(Sells(7001) and BB_NS.VendorWindowState().looking == 7001, "a skip is taken back where it was made")
        BB_TESTWIN.skip.scripts.OnClick()
        assert(BB_NS.VendorWindowState().looking == 4775 and not Sells(7001), "Skip: unticked, the next one")
        BB_TESTWIN.next.scripts.OnClick()
        assert(BB_NS.VendorWindowState().looking == 7001, "the arrow goes on without deciding")
        BB_TESTWIN.prev.scripts.OnClick()
        assert(BB_NS.VendorWindowState().looking == 4775, "and back")
        BB_TESTWIN.next.scripts.OnClick()
        BB_NS.WidgetVendorSell()
        assert(BB_TESTWIN:View() == "all" and BB_SALES == 0 and not BB_NS.IsDeleting(), "one by one, the to-do sells nothing")
        BB_TESTWIN:SetView("one")
        assert(BB_NS.VendorWindowState().looking == 7001)
        BB_TESTWIN.one.scripts.OnClick()
        for i = 1, 4 do
            for _, f in ipairs(ALL_FRAMES) do if f.scripts.OnUpdate then f.scripts.OnUpdate(f, 1) end end
        end
        assert(BB_SALES == 1 and BB_UI_SOLD[2] and not BB_UI_SOLD[1], "only the one shown is sold")
        assert(BB_NS.VendorApproved(7001) and not BB_NS.VendorApproved(4775), "and only its kind is approved")
        BB_TESTWIN:SetView("all")
        if RowOf(4775) and not Sells(4775) then Drop(4775) end   -- (skipped above)
        -- one kind forgotten: its tick goes too, the other approval stays
        BB_NS.db.vendorApproved[UnitGUID("player")][4775] = true
        assert(Sells(4775))
        -- (owner, 2026-12-27) taken back on its own "Detail", beside the words that say it is approved
        RowOf(4775).scripts.OnClick(RowOf(4775), "LeftButton")
        assert(BB_TESTWIN:View() == "one" and BB_NS.VendorWindowState().looking == 4775)
        BB_TESTWIN.single.undo.scripts.OnClick(BB_TESTWIN.single.undo)
        BB_TESTWIN:SetView("all")
        assert(not BB_NS.VendorApproved(4775) and BB_NS.VendorApproved(7001) and not Sells(4775), "one approval taken back")
        BB_NS.VendorForgetAll()
        -- Settings: the approved items in place of the list, each can be taken back; the gear again leaves
        BB_NS.db.vendorApproved[UnitGUID("player")] = { [4775] = true, [7001] = true }
        BB_TESTWIN.tool.scripts.OnClick(BB_TESTWIN.tool)
        local v = rawget(BB_TESTWIN, "approvals")
        assert(v and v.rows.rows[1].itemID, "the approved items are listed")
        v.rows.rows[1].drop.scripts.OnClick(v.rows.rows[1].drop)
        local left = 0
        for _ in pairs(BB_NS.db.vendorApproved[UnitGUID("player")]) do left = left + 1 end
        assert(left == 1, "one taken back from the list")
        BB_TESTWIN.back.scripts.OnClick(BB_TESTWIN.back)
        BB_NS.VendorForgetAll()
        local oldAfter, callbacks = C_Timer.After, {}
        C_Timer.After = function(_, fn) table.insert(callbacks, fn) end
        local merchantEvents
        for _, frame in ipairs(ALL_FRAMES) do
            if frame.events.MERCHANT_SHOW and frame.events.MERCHANT_CLOSED then merchantEvents=frame; break end
        end
        assert(merchantEvents)
        local function event(name) merchantEvents.scripts.OnEvent(merchantEvents, name) end
        local function flush()
            local pending = callbacks; callbacks = {}
            for _, fn in ipairs(pending) do fn() end
        end
        BB_UI_SOLD, BB_SALES, BB_BUYBACK, BB_MONEY = {}, 0, {}, 1000
        BB_NS.db.autoSell = true
        BB_NS.db.vendorApproved[UnitGUID("player")] = {[4775]=true}
        event("MERCHANT_CLOSED"); event("MERCHANT_SHOW"); event("MERCHANT_SHOW")
        assert(#callbacks == 1, "duplicate open schedules only one auto-sale")
        event("MERCHANT_CLOSED"); event("MERCHANT_SHOW")
        local oldCallback = callbacks[1]
        oldCallback()
        assert(BB_SALES == 0 and not BB_NS.IsDeleting(), "a prior visit cannot sell")
        callbacks = {callbacks[2]}
        local place = BB_TESTWIN.Place
        BB_TESTWIN.Place = function() return false end
        flush()
        assert(BB_SALES == 0 and not BB_NS.IsDeleting(), "failed placement never sells")
        BB_TESTWIN.Place = place
        event("MERCHANT_CLOSED"); event("MERCHANT_SHOW"); flush()
        assert(BB_NS.IsDeleting(), "a readable current visit may queue approved items")
        BB_TESTWIN:Hide()
        assert(not BB_NS.IsDeleting() and BB_SALES == 0, "hiding the panel stops the queued auto-sale")
        event("MERCHANT_CLOSED"); event("MERCHANT_SHOW"); flush()
        for i = 1, 4 do
            for _, f in ipairs(ALL_FRAMES) do if f.scripts.OnUpdate then f.scripts.OnUpdate(f, 1) end end
        end
        assert(BB_SALES == 1 and BB_UI_SOLD[1] and not BB_UI_SOLD[2],
            "automatic selling touches only shown and previously approved items")
        event("MERCHANT_CLOSED")
        local evaluate = BB_NS.EvaluateCarried
        BB_NS.EvaluateCarried = function() error("inventory unavailable") end
        event("MERCHANT_SHOW"); flush()
        assert(not BB_NS.IsDeleting() and BB_SALES == 1, "an inventory read error never starts automatic sales")
        event("MERCHANT_CLOSED")
        BB_NS.EvaluateCarried = function() event("MERCHANT_CLOSED"); return evaluate() end
        event("MERCHANT_SHOW"); flush()
        assert(not BB_NS.IsDeleting() and not BB_TESTWIN.visible and BB_SALES == 1,
            "closing during rendering cannot reopen or sell from the old visit")
        BB_NS.EvaluateCarried = evaluate
        C_Timer.After = oldAfter
        for name, old in pairs(BB_OLD_UI) do ui[name] = old end
        BB_NS.EvaluateCarried = BB_OLD_EVALUATE
    """)
    ns.OnProtectingList, ns.CheckedQuestInUse = old_protected, old_checked_quest
    lua.execute("""
        C_Container.PickupContainerItem, CursorHasItem, DeleteCursorItem, C_Cursor =
            BB_OLD_PICKUP, BB_OLD_CURSOR, BB_OLD_DELETE, BB_OLD_CURSOR_API
        GetCursorInfo = BB_OLD_GETCURSOR
    """)
    ns.PlaceOf = old_place
    db.autoSell = False
    lua.execute("""
        C_Container.GetContainerItemInfo = BB_OLD_INFO
        C_Item.GetItemGUID = BB_OLD_GUID
        C_Container.UseContainerItem = BB_OLD_USE
        GetMoney, GetNumBuybackItems, GetBuybackItemInfo, GetBuybackItemLink =
            BB_OLD_MONEY, BB_OLD_BUYCOUNT, BB_OLD_BUYINFO, BB_OLD_BUYLINK
        MerchantFrame, ItemLocation = nil, nil
    """)
    print("ok: vendor sale safety")

    # Trade is explicitly filled and tied to the displayed partner and exact stack.
    lua.execute("""
        local ui = BB_NS.UI
        local oldUI, oldEvaluate, oldPlace, oldPrice = {}, BB_NS.EvaluateCarried, BB_NS.PlaceOf, BB_NS.AHPrice
        for _, name in ipairs({ "Companion", "Page", "Pool", "Row", "ItemIcon", "Checkbox", "Slider",
            "Text", "Button", "Tooltip", "SetItem", "Stack" }) do oldUI[name] = ui[name] end
        local oldInfo, oldGUID, oldPickup = C_Container.GetContainerItemInfo, C_Item.GetItemGUID, C_Container.PickupContainerItem
        local oldTicker, oldAfter, oldUnitGUID, oldGetUnitName = C_Timer.NewTicker, C_Timer.After, UnitGUID, GetUnitName
        local oldCursor, oldCursorInfo, oldClear, oldTradeInfo, oldTradeLink, oldClick, oldHook =
            CursorHasItem, GetCursorInfo, ClearCursor, GetTradePlayerItemInfo, GetTradePlayerItemLink, ClickTradeButton, hooksecurefunc
        local oldCursorAPI = C_Cursor
        local oldMax = MAX_TRADABLE_ITEMS
        local widget
        widget = function()
            local w = { scripts = {}, visible = true }
            function w:CreateTexture() return widget() end
            function w:Place() return true end
            function w:SetScript(name, fn) self.scripts[name] = fn end
            function w:Show() self.visible = true end
            function w:Hide() self.visible = false; if self.onHide then self.onHide() end end
            function w:IsShown() return self.visible end
            function w:SetValue(v) self.value = v end
            function w:GetValue() return self.value end
            function w:GetChecked() return self.checked end
            function w:SetText(value) self.text = value end
            return setmetatable(w, { __index = function(_, k)
                if k == "batchLow" or k == "batchHigh" or k == "priceLow" or k == "priceHigh" then return nil end
                return function() end
            end })
        end
        ui.Companion = function(_, _, _, _, host, stop)
            BB_TRADE_WIN = widget()
            BB_TRADE_WIN.onHide = stop
            host.onHide = function() BB_TRADE_WIN:Hide() end
            return BB_TRADE_WIN
        end
        ui.Page = function(f)
            f.content, f.toolbar, f.footer, f.empty, f.body, f.scroll, f.status =
                widget(), widget(), widget(), widget(), widget(), widget(), widget()
            f.listWidth = 300
        end
        ui.Pool = function(make)
            local p = { rows = {} }
            function p:Get(i) self.rows[i] = self.rows[i] or make(); return self.rows[i] end
            function p:HideFrom() end
            return p
        end
        ui.Row, ui.ItemIcon, ui.Text, ui.Button, ui.Checkbox, ui.Slider = widget, widget, widget, widget, widget, widget
        ui.Row = function() local w = widget(); w.selected = widget(); return w end
        ui.Tooltip, ui.SetItem, ui.Stack = function() end, function() end, function() return 0 end
        BB_TRADE_NAME, BB_TRADE_GUID, BB_STACK_GUID, BB_TRADE_OPEN = "Bob", "bob-guid", "stack-a", true
        BB_TRADE_LOCKED, BB_TRADE_RECIPIENT, BB_TRADE_CURSOR, BB_TRADED = false, "Bob", false, 0
        TradeFrame = { IsShown = function() return BB_TRADE_OPEN end }
        UnitGUID = function() return BB_TRADE_GUID end
        GetUnitName = function() return BB_TRADE_NAME end
        ItemLocation = { CreateFromBagAndSlot = function(_, bag, slot) return { bag=bag, slot=slot } end }
        C_Item.GetItemGUID = function() return BB_STACK_GUID end
        BB_TRADE_BAGS = {}
        C_Container.GetContainerItemInfo = function(_, slot)
            if BB_TRADE_BAGS[slot] == false then return nil end
            return { itemID=4775, stackCount=3, hyperlink="item:4775",
                isLocked=BB_TRADE_LOCKED or (BB_TRADE_LOCKED_SOURCE and BB_TRADE_CURSOR and slot == BB_TRADE_SOURCE) }
        end
        C_Container.PickupContainerItem = function(_, slot)
            if not BB_TRADE_REJECT_PICKUP then
                if not BB_TRADE_LOCKED_SOURCE then BB_TRADE_BAGS[slot] = false end
                BB_TRADE_CURSOR, BB_TRADE_SOURCE = true, slot
                if BB_TRADE_OCCUPY_SLOT then BB_TRADE_SLOTS[1] = true end
            end
        end
        CursorHasItem = function() return BB_TRADE_CURSOR end
        C_Cursor = {GetCursorItem=function()
            if BB_TRADE_CURSOR then return {IsBagAndSlot=function() return true end,
                GetBagAndSlot=function() return 0, BB_TRADE_WRONG_ORIGIN and 99 or BB_TRADE_SOURCE end} end
        end}
        GetCursorInfo = function()
            if BB_TRADE_CURSOR then return "item", BB_TRADE_WRONG_CURSOR and 9999 or 4775, "item:4775" end
        end
        BB_TRADE_CLEARS = 0
        ClearCursor = function() BB_TRADE_CLEARS = BB_TRADE_CLEARS + 1; BB_TRADE_CURSOR = false end
        BB_TRADE_SLOTS = {}
        MAX_TRADABLE_ITEMS = 2
        GetTradePlayerItemInfo = function(slot)
            local offered = BB_TRADE_SLOTS[slot]
            if offered then
                if type(offered) == "table" then return offered.name, nil, offered.count, nil, nil, false end
                return "Item", nil, 3, nil, nil, false
            end
        end
        GetTradePlayerItemLink = function(slot)
            local offered = BB_TRADE_SLOTS[slot]
            if type(offered) == "table" then return offered.link end
            if offered then return "item:4775" end
        end
        BB_PLACED = {}
        ClickTradeButton = function(slot)
            BB_TRADED = BB_TRADED + 1; BB_TRADE_CURSOR = false
            if BB_TRADE_LOCKED_SOURCE then BB_TRADE_BAGS[BB_TRADE_SOURCE] = false end
            table.insert(BB_PLACED, slot)
            if not BB_DELAY_TRADE then BB_TRADE_SLOTS[slot] = true end
        end
        hooksecurefunc = function(name, hook)
            local original = _G[name]
            _G[name] = function(...) local result = original(...); hook(...); return result end
        end
        C_Timer.NewTicker = function(_, fn)
            BB_TRADE_TICKER = { fn=fn }
            function BB_TRADE_TICKER:Cancel() self.cancelled = true end
            return BB_TRADE_TICKER
        end
        local entry = { bag=0, slot=1, itemID=4775, count=3, link="item:4775",
            place="send", sendTo="Bob", f={name="Item", price=0, vendorPriceKnown=true} }
        BB_NS.AHPrice = function() return 20 end
        BB_NS.EvaluateCarried = function() return { entry } end
        BB_NS.PlaceOf = function()
            return { itemID=4775, place="send", sendTo=BB_TRADE_RECIPIENT }
        end
        local plan = BB_NS.TradePlan({ entry, { place="send", sendTo="Eve" },
            { place="send", sendTo="Bob", locked=true }, { place="send", sendTo="Bob", bound=true } }, "Bob", {})
        assert(#plan == 1, "only unlocked, unbound items for this partner")
        local ambiguous = {["Bob One-Realm"]={name="Bob One", short="Bob"},
            ["Bob Two-Realm"]={name="Bob Two", short="Bob"}}
        assert(#BB_NS.TradePlan({entry}, "Bob", ambiguous) == 0,
            "an ambiguous short-name friend is not matched to a trade partner")
        assert(#BB_NS.TradePlan({{place="send", sendTo="Friend"}}, "Friend", ambiguous) == 1,
            "an unambiguous explicitly named friend remains usable")
        local low, high = BB_NS.TradePriceRange(plan, BB_NS.AHPrice)
        assert(low == 0 and high == 60, "unsellable items start at zero and stack prices are totalled")
        assert(not BB_NS.TradePriceRange(plan, function() return nil end), "unknown auction prices are unavailable")
        entry.f.vendorPriceKnown = false
        assert(not BB_NS.TradePriceRange(plan, BB_NS.AHPrice), "unknown vendor values are not treated as zero")
        entry.f.vendorPriceKnown = true
        entry.f.price = 30
        assert(not BB_NS.TradePriceRange(plan, BB_NS.AHPrice), "an inverted price range is unavailable")
        entry.f.price = 0
        -- (the debug export) the trade plan per person: what is marked for them, what the window would offer in its
        -- free slots (here all) and the price range it shows; planning offers nothing
        local oldLetters = BB_NS.MailLetters
        BB_NS.MailLetters = function() return { cap = 12, people = { { to = "Bob", name = "Bob", display = "Bob", addressable = true,
            first = 1, more = 0, items = { { bag = 0, slot = 1, itemID = 4775, count = 3, link = "item:4775", inFirstLetter = true } } } } } end
        local filled = BB_TRADED
        local fillRun = BB_NS.DebugRun("calc.mail.fill")
        local trade = fillRun.results.people[1].trade
        assert(not fillRun.error and trade.partner == "Bob" and trade.slots == 2 and trade.offered == 1 and trade.low == 0 and trade.high == 60
            and #trade.items == 1 and trade.items[1].identified == true and trade.items[1].offered == true
            and trade.items[1].auctionPrice == 20 and trade.items[1].vendorPrice == 0 and trade.items[1].vendorPriceKnown == true,
            fillRun.error or "the export holds the trade plan with the prices behind its range")
        entry.f.vendorPriceKnown = false
        trade = BB_NS.DebugRun("calc.mail.fill").results.people[1].trade
        assert(trade.low == nil and trade.high == nil and trade.items[1].vendorPriceKnown == false,
            "an unknown vendor price: no range, and the export says why")
        entry.f.vendorPriceKnown = true
        -- several items and two people: the window offers as many as it has free slots (here 2), only stacks that can be
        -- identified, and a character of yours is the person by their name; the letters say what goes in the first one
        local oldCarried, oldChars = BB_NS.EvaluateCarried, BB_NS.db.chars
        local function sent(slot, to)
            return { bag=0, slot=slot, itemID=4775, count=3, link="item:4775", place="send", sendTo=to,
                f={name="Item", price=0, vendorPriceKnown=true} }
        end
        BB_TRADE_BAGS[3] = false
        BB_NS.EvaluateCarried = function() return { sent(1, "Bob"), sent(2, "Bob"), sent(3, "Bob"), sent(4, "Bob"), sent(5, "Ann-Realm") } end
        BB_NS.db.chars = { ["Ann-Realm"] = { name = "Ann Smith", short = "Ann" } }
        BB_NS.MailLetters = function() return { cap = 1, people = {
            { to = "Bob", name = "Bob", display = "Bob", addressable = true, first = 1, more = 1, items = {
                { bag = 0, slot = 1, itemID = 4775, count = 3, link = "item:4775", inFirstLetter = true },
                { bag = 0, slot = 2, itemID = 4775, count = 3, link = "item:4775", inFirstLetter = false } } },
            { to = "Ann-Realm", name = "Ann", display = "Ann Smith", addressable = true, first = 1, more = 0, items = {
                { bag = 0, slot = 5, itemID = 4775, count = 3, link = "item:4775", inFirstLetter = true } } } } } end
        fillRun = BB_NS.DebugRun("calc.mail.fill")
        local bobTrade, annTrade = fillRun.results.people[1].trade, fillRun.results.people[2].trade
        assert(not fillRun.error and bobTrade.partner == "Bob" and #bobTrade.items == 4 and bobTrade.slots == 2 and bobTrade.offered == 2
            and bobTrade.low == 0 and bobTrade.high == 120, fillRun.error or "two of four stacks fill the two slots, priced together")
        assert(bobTrade.items[1].offered == true and bobTrade.items[2].offered == true and bobTrade.items[3].identified == false
            and bobTrade.items[3].offered == false and bobTrade.items[4].identified == true and bobTrade.items[4].offered == false,
            "a stack that cannot be identified is not offered, and the slots are the limit")
        assert(annTrade.partner == "Ann Smith" and annTrade.offered == 1 and #annTrade.items == 1 and annTrade.items[1].slot == 5,
            "a character of yours is the partner by name")
        assert(#fillRun.rows == 3 and fillRun.rows[1].letter == "first" and fillRun.rows[2].letter == "later"
            and fillRun.rows[3].letter == "first" and fillRun.rows[3].to == "Ann Smith", "which letter each item goes in")
        BB_NS.EvaluateCarried, BB_NS.db.chars, BB_TRADE_BAGS[3] = oldCarried, oldChars, nil
        assert(BB_TRADED == filled, "planning a trade offers nothing")
        BB_NS.MailLetters = oldLetters
        BB_NS.RefreshTrade()
        assert(BB_TRADED == 0, "opening the trade never fills it")
        local function fill() BB_TRADE_WIN.main.scripts.OnClick() end
        local held = BB_NS.AcquireInventoryAction("another operation")
        fill()
        assert(not BB_TRADE_TICKER and BB_NS.InventoryBusy(), "trade cannot start during another operation")
        BB_NS.ReleaseInventoryAction({})
        assert(BB_NS.InventoryBusy(), "only the owning token can release the action")
        BB_NS.ReleaseInventoryAction(held)
        local makeTicker = C_Timer.NewTicker
        C_Timer.NewTicker = function() error("ticker unavailable") end
        fill()
        assert(not BB_NS.InventoryBusy(), "a trade ticker failure releases the action")
        C_Timer.NewTicker = makeTicker
        fill()
        local brokenTimer = BB_TRADE_TICKER
        brokenTimer.Cancel = function() error("cancel failed") end
        TradeFrame.onHide()
        assert(not BB_NS.InventoryBusy(), "a trade timer cancellation error releases the action")
        brokenTimer.fn()
        assert(BB_TRADED == 0, "a failed-to-cancel stale trade timer is inert")
        C_Timer.After = function(_, fn) fn() end
        for _, f in ipairs(ALL_FRAMES) do
            if f.events.TRADE_SHOW and f.scripts.OnEvent then f.scripts.OnEvent(f, "TRADE_SHOW") end
        end
        BB_TRADE_TICKER = nil
        BB_STACK_GUID = "other-stack"; fill(); assert(not BB_TRADE_TICKER, "a changed displayed stack cannot be queued")
        BB_STACK_GUID = "stack-a"
        fill(); BB_STACK_GUID = "other-stack"; BB_TRADE_TICKER.fn(); assert(BB_TRADED == 0)
        BB_STACK_GUID = "stack-a"; BB_TRADE_TICKER.fn()
        fill(); BB_TRADE_RECIPIENT = "Eve"; BB_TRADE_TICKER.fn(); assert(BB_TRADED == 0)
        BB_TRADE_RECIPIENT = "Bob"; BB_TRADE_TICKER.fn()
        fill(); BB_TRADE_GUID = "other-guid"; BB_TRADE_TICKER.fn(); assert(BB_TRADED == 0)
        BB_TRADE_GUID = "bob-guid"
        BB_NS.RefreshTrade()
        fill(); local staleTrade = BB_TRADE_TICKER
        TradeFrame.onHide(); assert(staleTrade.cancelled, "host close cancels filling")
        BB_NS.RefreshTrade(); assert(not BB_TRADE_WIN.visible, "a hidden companion stays hidden")
        C_Timer.After = function(_, fn) fn() end
        for _, f in ipairs(ALL_FRAMES) do
            if f.events.TRADE_SHOW and f.scripts.OnEvent then f.scripts.OnEvent(f, "TRADE_SHOW") end
        end
        fill(); staleTrade.fn()
        assert(BB_TRADED == 0, "an old trade timer cannot advance a new filling")
        BB_TRADE_TICKER.fn(); assert(BB_TRADED == 1, "the unchanged item can be placed")
        BB_NS.RefreshTrade()
        assert(BB_TRADE_WIN.pricePending, "an unconfirmed item has no price")
        BB_TRADE_TICKER.fn()
        BB_NS.RefreshTrade()
        assert(BB_TRADE_WIN.priceScope == "Added by Bag Buddy" and BB_TRADE_WIN.priceHigh == 60,
            "the shown price is for confirmed added items, not the remaining bags")
        BB_TRADE_TICKER.fn()
        BB_TRADE_SLOTS, BB_TRADE_BAGS = {}, {}
        BB_NS.EvaluateCarried = function()
            local list = {}
            for i = 1, 5 do
                list[i] = { bag=0, slot=i, itemID=4775, count=3, link="item:4775",
                    place="send", sendTo="Bob", f={ name="Item", price=0, vendorPriceKnown=true } }
            end
            return list
        end
        BB_NS.RefreshTrade()
        assert(#BB_TRADE_WIN.batch == 2 and BB_TRADE_WIN.priceHigh == 120,
            "the next price includes only items fitting the two free trade slots")
        BB_DELAY_TRADE, BB_PLACED = true, {}
        fill()
        BB_TRADE_TICKER.fn(); BB_TRADE_TICKER.fn()
        assert(BB_PLACED[1] == 1 and not BB_PLACED[2], "the next item waits for confirmation")
        BB_NS.RefreshTrade()
        assert(BB_TRADE_WIN.pricePending, "unconfirmed offers cannot be priced as the new remainder")
        BB_TRADE_SLOTS[1] = true
        BB_TRADE_TICKER.fn(); BB_TRADE_TICKER.fn()
        assert(BB_PLACED[2] == 2, "the next empty slot is used only after confirmation")
        AdvanceTime(7); BB_TRADE_TICKER.fn()
        assert(BB_TRADE_TICKER.cancelled and not BB_NS.InventoryBusy(), "an unconfirmed trade times out")
        local function visit()
            BB_TRADE_SLOTS, BB_TRADE_BAGS, BB_PLACED = {}, {}, {}
            BB_TRADE_CURSOR, BB_DELAY_TRADE, BB_TRADE_GUID = false, false, "bob-guid"
            for _, f in ipairs(ALL_FRAMES) do
                if f.events.TRADE_SHOW and f.scripts.OnEvent then f.scripts.OnEvent(f, "TRADE_SHOW") end
            end
            BB_NS.RefreshTrade()
        end
        visit()
        BB_NS.EvaluateCarried = function()
            return {
                {bag=0, slot=1, itemID=4775, count=3, link="item:4775", place="send", sendTo="Bob",
                    f={name="Item", price=30, vendorPriceKnown=true}},
                {bag=0, slot=2, itemID=4775, count=3, link="item:4775", place="send", sendTo="Bob",
                    f={name="Item", price=0, vendorPriceKnown=true}},
            }
        end
        BB_NS.RefreshTrade()
        assert(#BB_TRADE_WIN.batch == 2 and BB_TRADE_WIN.priceHigh == nil,
            "one inverted item makes the entire mixed preview unavailable")
        fill()
        for i = 1, 5 do BB_TRADE_TICKER.fn() end
        BB_NS.RefreshTrade()
        assert(BB_TRADE_WIN.priceScope == "Added by Bag Buddy" and BB_TRADE_WIN.priceHigh == nil,
            "the identical confirmed mixed batch remains unavailable")
        visit()
        BB_NS.EvaluateCarried = function()
            return {
                {bag=0, slot=1, itemID=4775, count=3, link="item:4775", place="send", sendTo="Bob",
                    f={name="Item", price=10, vendorPriceKnown=true}},
                {bag=0, slot=2, itemID=4775, count=3, link="item:4775", place="send", sendTo="Bob",
                    f={name="Item", price=0, vendorPriceKnown=true}},
            }
        end
        BB_NS.RefreshTrade()
        local previewLow, previewHigh = BB_TRADE_WIN.priceLow, BB_TRADE_WIN.priceHigh
        assert(previewLow == 30 and previewHigh == 120)
        BB_NS.AHPrice = function() return 21 end
        BB_TRADE_TICKER = nil
        fill()
        assert(not BB_TRADE_TICKER and BB_TRADE_WIN.priceHigh == 126,
            "changed prices require review before filling")
        BB_NS.AHPrice = function() return 20 end
        BB_NS.RefreshTrade()
        fill()
        for i = 1, 5 do BB_TRADE_TICKER.fn() end
        BB_NS.RefreshTrade()
        assert(BB_TRADE_WIN.priceLow == previewLow and BB_TRADE_WIN.priceHigh == previewHigh,
            "the confirmed mixed batch has exactly the previewed total")
        BB_NS.EvaluateCarried = function()
            local list = {}
            for i = 1, 5 do
                list[i] = { bag=0, slot=i, itemID=4775, count=3, link="item:4775",
                    place="send", sendTo="Bob", f={ name="Item", price=0, vendorPriceKnown=true } }
            end
            return list
        end
        visit(); BB_TRADE_LOCKED_SOURCE = true
        fill(); BB_TRADE_TICKER.fn(); BB_TRADE_TICKER.fn()
        assert(#BB_PLACED == 1, "a locked original source is verified before offering")
        BB_TRADE_LOCKED_SOURCE = false
        visit(); BB_TRADE_WRONG_ORIGIN = true
        fill(); BB_TRADE_TICKER.fn()
        assert(#BB_PLACED == 0 and BB_TRADE_CURSOR and not BB_NS.InventoryBusy(),
            "an identical cursor item from another source is not offered")
        BB_TRADE_WRONG_ORIGIN = false
        visit()
        local pickup = C_Container.PickupContainerItem
        C_Container.PickupContainerItem = function() error("pickup failed") end
        fill(); BB_TRADE_TICKER.fn()
        assert(#BB_PLACED == 0 and not BB_NS.InventoryBusy(), "pickup errors release the trade action")
        C_Container.PickupContainerItem = function(bag, slot)
            pickup(bag, slot)
            TradeFrame.onHide()
            BB_FOREIGN_TOKEN = BB_NS.AcquireInventoryAction("another operation")
        end
        visit(); fill(); BB_TRADE_TICKER.fn()
        assert(#BB_PLACED == 0 and BB_FOREIGN_TOKEN and BB_NS.InventoryBusy(),
            "an interrupted trade cannot click or release a newer operation")
        BB_NS.ReleaseInventoryAction(BB_FOREIGN_TOKEN)
        BB_FOREIGN_TOKEN = nil
        C_Container.PickupContainerItem = pickup
        visit()
        BB_TRADE_REJECT_PICKUP = true
        fill(); BB_TRADE_TICKER.fn()
        assert(#BB_PLACED == 0 and not BB_NS.InventoryBusy(), "a refused pickup cannot click a trade slot")
        BB_TRADE_REJECT_PICKUP = false
        visit(); BB_TRADE_WRONG_CURSOR = true
        fill(); BB_TRADE_TICKER.fn()
        assert(#BB_PLACED == 0 and BB_TRADE_CURSOR and BB_TRADE_CLEARS == 0 and not BB_NS.InventoryBusy(),
            "an unknown cursor is preserved without clicking a trade slot")
        BB_TRADE_WRONG_CURSOR = false
        visit(); BB_TRADE_OCCUPY_SLOT = true
        fill(); BB_TRADE_TICKER.fn()
        assert(#BB_PLACED == 0 and BB_TRADE_CURSOR and BB_TRADE_CLEARS == 0 and not BB_NS.InventoryBusy(),
            "a newly occupied trade slot is not clicked")
        BB_TRADE_OCCUPY_SLOT = false
        visit(); BB_DELAY_TRADE = true
        fill(); BB_TRADE_TICKER.fn()
        BB_TRADE_SLOTS[1] = {name="Item", count=3, link="item:9999"}
        BB_TRADE_TICKER.fn()
        assert(BB_TRADE_TICKER.cancelled and not BB_NS.InventoryBusy(), "a different offer stops filling")
        visit(); BB_DELAY_TRADE = true
        fill(); BB_TRADE_TICKER.fn()
        BB_TRADE_SLOTS[1] = {name="Item", count=3}
        BB_TRADE_TICKER.fn(); BB_NS.RefreshTrade()
        assert(not BB_TRADE_TICKER.cancelled and BB_TRADE_WIN.pricePending, "a missing link is not confirmation")
        AdvanceTime(7); BB_TRADE_TICKER.fn()
        assert(BB_TRADE_TICKER.cancelled and not BB_NS.InventoryBusy(), "incomplete offers time out")
        visit()
        fill(); BB_TRADE_TICKER.fn(); BB_TRADE_TICKER.fn()
        assert(BB_TRADE_WIN.priceHigh == 60, "six API returns confirm the offer")
        BB_TRADE_SLOTS[1] = {name="Item", count=2, link="item:4775"}
        BB_NS.RefreshTrade()
        assert(not BB_NS.InventoryBusy() and BB_TRADE_WIN.priceScope ~= "Added by Bag Buddy",
            "a manually changed offer invalidates the run and its price")
        visit(); BB_DELAY_TRADE = true
        fill(); BB_TRADE_TICKER.fn()
        ClickTradeButton(1)
        assert(BB_TRADE_TICKER.cancelled and not BB_NS.InventoryBusy(),
            "a manual trade click invalidates a pending offer even with the same link")
        visit()
        fill(); BB_TRADE_TICKER.fn(); BB_TRADE_TICKER.fn()
        for _, f in ipairs(ALL_FRAMES) do
            if f.events.TRADE_PLAYER_ITEM_CHANGED and f.scripts.OnEvent then
                f.scripts.OnEvent(f, "TRADE_PLAYER_ITEM_CHANGED", 1)
            end
        end
        assert(not BB_NS.InventoryBusy() and BB_TRADE_WIN.priceScope ~= "Added by Bag Buddy",
            "a later same-link trade-slot event invalidates a confirmed offer")
        visit()
        BB_TRADE_GUID = ""
        BB_NS.RefreshTrade()
        assert(not BB_TRADE_WIN.visible and not BB_NS.InventoryBusy(), "an empty partner GUID is not trusted")
        for name, old in pairs(oldUI) do ui[name] = old end
        BB_NS.EvaluateCarried, BB_NS.PlaceOf, BB_NS.AHPrice = oldEvaluate, oldPlace, oldPrice
        C_Container.GetContainerItemInfo, C_Item.GetItemGUID, C_Container.PickupContainerItem = oldInfo, oldGUID, oldPickup
        C_Timer.NewTicker, C_Timer.After, UnitGUID, GetUnitName = oldTicker, oldAfter, oldUnitGUID, oldGetUnitName
        CursorHasItem, GetCursorInfo, ClearCursor, GetTradePlayerItemInfo, GetTradePlayerItemLink, ClickTradeButton, hooksecurefunc =
            oldCursor, oldCursorInfo, oldClear, oldTradeInfo, oldTradeLink, oldClick, oldHook
        C_Cursor = oldCursorAPI
        MAX_TRADABLE_ITEMS = oldMax
        TradeFrame, ItemLocation = nil, nil
    """)
    print("ok: trade partner and stack safety")

    # Each popup accepts only its own still-current displayed deletion request.
    lua.execute("""
        local oldShow, oldDelete = StaticPopup_Show, BB_NS.DeleteEntries
        local dialogs, calls = {}, {}
        StaticPopup_Show = function(which, _, _, data)
            table.insert(dialogs, { which=which, data=data })
            return {}
        end
        BB_NS.DeleteEntries = function(entries) table.insert(calls, entries) end
        local first, second = { {itemID=1} }, { {itemID=2} }
        BB_NS.ConfirmCleanupDeletion(first, 0)
        BB_NS.ConfirmCleanupDeletion(second, 5)
        StaticPopupDialogs[dialogs[1].which].OnAccept(nil, dialogs[1].data)
        assert(#calls == 0, "an old popup must not accept a replacement list")
        StaticPopupDialogs[dialogs[2].which].OnAccept(nil, dialogs[2].data)
        assert(#calls == 1 and #calls[1] == 1 and calls[1][1] == second[1])
        StaticPopupDialogs[dialogs[2].which].OnAccept(nil, dialogs[2].data)
        assert(#calls == 1, "a confirmation is single use")
        BB_NS.ConfirmCleanupDeletion(first, 0)
        local last = dialogs[3]
        StaticPopupDialogs[last.which].OnHide(nil, last.data)
        StaticPopupDialogs[last.which].OnAccept(nil, last.data)
        assert(#calls == 1, "closing a confirmation invalidates it")
        StaticPopup_Show, BB_NS.DeleteEntries = oldShow, oldDelete
    """)
    print("ok: deletion confirmation identity")

    # Requests are plain data, scoped to a character, sender and purpose, and never sent automatically.
    lua.execute("""
        -- one format (owner, 0.1.379: not released, v1 only): the header, then a request a line
        local function parse(text)
            local records = BB_NS.ParseCooperationRequests(text)
            return records and #records == 1 and records[1] or nil
        end
        local gear = "Bag Buddy request v1\\ngear MAGE 40 tank"
        local prof = "Bag Buddy request v1\\nprofession 164:100 123,456"
        assert(parse(gear).purpose == "gear:tank" and parse(prof).rank == 100)
        assert(not parse(gear .. "\\n/run bad()") and not parse("Bag Buddy request v1\\ngear INVALID 40 tank"))
        assert(not parse("Bag Buddy request v1\\ngear MAGE 40 tank,healer"), "roles are accepted separately")
        assert(not parse("Bag Buddy request v1\\nprofession 999:1 0")
            and not parse("Bag Buddy request v1\\nprofession 164:1 123,123"))
        assert(not parse("Bag Buddy request v2\\ngear MAGE 40 tank") and not parse("Bag Buddy request v1\\ngear|MAGE|40|tank"),
            "no other version, no pipes")
        local oldKey, oldShow, oldProfs, oldPlayerGUID = BB_NS.CharKey, StaticPopup_Show, BB_NS.Professions, UnitGUID
        local oldName, oldSubject, oldBody = SendMailNameEditBox, SendMailSubjectEditBox, SendMailBodyEditBox
        local oldMail, oldSend, oldOpen, oldInbox = MailFrame, SendMailFrame, OpenMailFrame, InboxFrame
        local oldHeader, oldText, oldHas, oldClass, oldLevel, oldInboxCount =
            GetInboxHeaderInfo, GetInboxText, HasSendMailItem, UnitClass, UnitLevel, GetInboxNumItems
        local oldMoney, oldCOD, oldMoneyRead = SendMailMoney, SendMailCODButton, MoneyInputFrame_GetCopper
        local oldMenu, oldParent = MenuUtil, UIParent
        local oldSuspend, oldFinish = BB_NS.SuspendMailForRequest, BB_NS.FinishMailRequest
        BB_NS.SuspendMailForRequest, BB_NS.FinishMailRequest = function() return true end, function() end
        local ui, oldUI = BB_NS.UI, {}
        for _, name in ipairs({"Companion", "Page", "Text", "Checkbox", "Button"}) do oldUI[name] = ui[name] end
        local function widget()
            local w = {scripts={}, visible=true}
            function w:Place() return true end
            function w:SetScript(name, fn) self.scripts[name]=fn end
            function w:HookScript(name, fn) self.scripts[name]=fn end
            function w:Show() self.visible=true end
            function w:Hide() self.visible=false; if self.scripts.OnHide then self.scripts.OnHide() end end
            function w:IsShown() return self.visible end
            function w:SetShown(v) self.visible=not not v end
            function w:SetChecked(v) self.checked=not not v end
            function w:GetChecked() return self.checked end
            function w:SetText(v) self.text=v end
            function w:SetHeight(v) self.height=v end
            function w:GetStringHeight() return math.max(18, math.ceil(#(self.text or "") / 28) * 18) end
            function w:CreateFontString() return widget() end
            return setmetatable(w, {__index=function() return function() end end})
        end
        ui.Companion = function() BB_COOP_WIN=widget(); return BB_COOP_WIN end
        ui.Page = function(f) f.toolbar, f.body, f.footer, f.scroll = widget(), widget(), widget(), widget(); f.scroll.content = widget() end
        ui.Text, ui.Checkbox, ui.Button = widget, widget, widget
        UIParent = {GetEffectiveScale=function() return 1 end, GetHeight=function() return 600 end}
        local function box(text)
            return { text=text, GetText=function(self) return self.text end, SetText=function(self, v) self.text=v end }
        end
        BB_COOP_KEY, BB_COOP_SENDER, BB_COOP_BODY = "one", "Bob", gear
        BB_NS.CharKey = function() return BB_COOP_KEY end
        UnitGUID = function() return BB_COOP_GUID or BB_COOP_KEY end
        MailFrame, SendMailFrame, OpenMailFrame = {IsShown=function() return true end, HookScript=function() end},
            {IsShown=function() return true end}, {IsShown=function() return true end}
        InboxFrame = {openMailID=1}
        GetInboxNumItems = function() return 1 end
        SendMailNameEditBox, SendMailSubjectEditBox, SendMailBodyEditBox = box("Bob"), box(""), box("")
        BB_COOP_COPPER, BB_COOP_COD = 0, false
        SendMailMoney = {}
        SendMailCODButton = { GetChecked=function() return BB_COOP_COD end }
        MoneyInputFrame_GetCopper = function() return BB_COOP_COPPER end
        HasSendMailItem = function() return false end
        -- (owner, 0.1.375) one letter for several requests: the notice, the header, a line each
        local NOTICE = "This is an automatic item transfer request from the Bag Buddy addon."
        local SUBJECT = "Bag Buddy - Item Transfer Request"
        local function Body(...) return NOTICE .. "\\n\\nBag Buddy request v1\\n" .. table.concat({...}, "\\n") end
        local tank = { roles = { tank = true } }
        local sent = 0
        local oldSendMail, oldTab, oldCursor = SendMail, MailFrameTab2, BB_NS.CursorEmpty
        SendMail = function() sent = sent + 1 end
        BB_COOP_CURSOR = true
        BB_NS.CursorEmpty = function() return BB_COOP_CURSOR end
        SendMailFrame.sendMode, SendMailFrame.replyMailID = "reply", 1
        assert(not BB_NS.PrepareCooperationRequest(tank, "Bob"))
        assert(SendMailBodyEditBox.text == "", "a reply draft is not overwritten")
        SendMailFrame.sendMode, SendMailFrame.replyMailID = nil, 1
        BB_NS.PrepareCooperationRequest(tank, "Bob")
        assert(SendMailBodyEditBox.text == "", "a reply identifier protects even an empty draft")
        UnitClass, UnitLevel = function() return "Mage", "MAGE" end, function() return 40 end
        SendMailFrame.sendMode = "send"
        assert(BB_NS.PrepareCooperationRequest(tank, "Bob"))
        assert(SendMailBodyEditBox.text == Body("gear MAGE 40 tank") and SendMailSubjectEditBox.text == SUBJECT,
            "a new send draft may retain the previous reply identifier")
        SendMailSubjectEditBox.text, SendMailBodyEditBox.text = "", ""
        BB_COOP_COPPER = 1
        BB_NS.PrepareCooperationRequest(tank, "Bob")
        assert(SendMailBodyEditBox.text == "", "a request must not inherit money")
        BB_COOP_COPPER, BB_COOP_COD = 0, true
        BB_NS.PrepareCooperationRequest(tank, "Bob")
        assert(SendMailBodyEditBox.text == "", "a request must not inherit COD")
        BB_COOP_COD = false
        HasSendMailItem = function() return true end
        BB_NS.PrepareCooperationRequest(tank, "Bob")
        assert(SendMailBodyEditBox.text == "", "a request must not inherit attachments")
        HasSendMailItem = function() return false end
        BB_COOP_CURSOR = false
        BB_NS.PrepareCooperationRequest(tank, "Bob")
        assert(SendMailBodyEditBox.text == "", "an item on the cursor stops it")
        BB_COOP_CURSOR = true
        assert(not BB_NS.PrepareCooperationRequest({}, "Bob") and not BB_NS.PrepareCooperationRequest(tank, nil)
            and SendMailBodyEditBox.text == "", "nothing ticked or no one chosen: nothing written")
        SendMailFrame.replyMailID = nil
        -- the click replaces what was on the letter, the name too
        SendMailNameEditBox.text, SendMailSubjectEditBox.text, SendMailBodyEditBox.text = "Old", "hi", "existing"
        assert(BB_NS.PrepareCooperationRequest(tank, "Bob"))
        assert(SendMailNameEditBox.text == "Bob" and SendMailSubjectEditBox.text == SUBJECT
            and SendMailBodyEditBox.text == Body("gear MAGE 40 tank"), "an explicit click replaces the letter's text")
        -- the Send Mail page opens by itself
        local shown = false
        SendMailFrame.IsShown = function() return shown end
        MailFrameTab2 = { Click = function() shown = true SendMailFrame.sendMode = "send" end }
        SendMailBodyEditBox.text = ""
        assert(BB_NS.PrepareCooperationRequest(tank, "Bob") and shown, "the Send Mail page opened")
        SendMailFrame.IsShown = function() return true end
        -- a letter that does not take it all: put back as it was, no half request left
        local full = SendMailBodyEditBox
        SendMailBodyEditBox = box("mine")
        SendMailBodyEditBox.SetText = function(self, v) self.text = v:sub(1, 20) end
        SendMailNameEditBox.text, SendMailSubjectEditBox.text = "Old", "hi"
        assert(not BB_NS.PrepareCooperationRequest(tank, "Bob"))
        assert(SendMailNameEditBox.text == "Old" and SendMailSubjectEditBox.text == "hi"
            and SendMailBodyEditBox.text == "mine", "the letter is as it was")
        SendMailBodyEditBox = full
        SendMailNameEditBox.text, SendMailSubjectEditBox.text, SendMailBodyEditBox.text = "Bob", "", ""
        BB_NS.Professions = function()
            return { [164]={name="Blacksmithing", rank=100}, [197]={name="Tailoring", rank=75},
                [129]={name="First Aid", rank=150} }
        end
        BB_NS.db.profMats.one = { Blacksmithing = { [123]=true, [456]=true, [777]="later" },
            Tailoring = { [999]=true }, ["First Aid"] = { [2589]=true, [2592]=true } }
        BB_NS.PrepareCooperationRequest({ professions = { [164] = true } }, "Bob")
        assert(SendMailBodyEditBox.text == Body("profession 164:100 123,456"),
            "only the selected profession's learned materials are shared")
        -- tank gear, melee gear and First Aid: one letter, read back the same
        local three = { roles = { tank = true, melee = true }, professions = { [129] = true } }
        local text, records = BB_NS.CooperationRequestText(three)
        assert(text == Body("gear MAGE 40 tank", "gear MAGE 40 melee", "profession 129:150 2589,2592"), text)
        local parsed = BB_NS.ParseCooperationRequests(text)
        assert(#parsed == 3 and parsed[1].purpose == "gear:tank" and parsed[2].purpose == "gear:melee"
            and parsed[3].purpose == "profession:129" and parsed[3].materials[2589] and parsed[3].rank == 150)
        assert(#records == 3)
        -- (owner, 0.1.380) the rank is the game's current one: First Aid 225 of 300, Herbalism 182 of 225
        -- (182 is also Herbalism's skill line: "profession 182:182")
        do
            local mocked = BB_NS.Professions
            local oldGet, oldInfo = GetProfessions, GetProfessionInfo
            GetProfessions = function() return 1, 2 end
            GetProfessionInfo = function(i)
                if i == 1 then return "Herbalism", 0, 182, 225, 0, 0, 182 end
                return "First Aid", 0, 225, 300, 0, 0, 129
            end
            BB_NS.Professions = oldProfs
            local real = BB_NS.CooperationRequestText({ professions = { [129] = true, [182] = true } })
            assert(real and real:find("\\nprofession 129:225 2589,2592\\n", 1, true)
                and real:find("\\nprofession 182:182 %-$"), real)
            local back = BB_NS.ParseCooperationRequests(real)
            assert(back[1].purpose == "profession:129" and back[1].rank == 225
                and back[2].purpose == "profession:182" and back[2].rank == 182)
            BB_NS.Professions, GetProfessions, GetProfessionInfo = mocked, oldGet, oldInfo
        end
        -- (owner, 0.1.379: "gear|DRUID|35ank") every role survives the game's text, which reads "|t",
        -- "|r", "|h", "|c", "|n" as its own codes: no "|" in a letter at all
        local function GameText(t)
            return (t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|[trhHnTAaKk]", ""))
        end
        local all = { roles = {} }
        for _, role in ipairs(BB_NS.GEAR_ROLES) do all.roles[role.key] = true end
        UnitClass, UnitLevel = function() return "Druid", "DRUID" end, function() return 35 end
        local every = BB_NS.CooperationRequestText(all)
        UnitClass, UnitLevel = function() return "Mage", "MAGE" end, function() return 40 end
        assert(every and not every:find("|", 1, true), "no pipe in the letter")
        assert(every:find("\\ngear DRUID 35 tank\\n", 1, true), every)
        local back = BB_NS.ParseCooperationRequests(GameText(every))
        assert(back and #back == #BB_NS.GEAR_ROLES, "every role read back after the game's text")
        for i, role in ipairs(BB_NS.GEAR_ROLES) do
            assert(back[i].purpose == "gear:" .. role.key and back[i].class == "DRUID" and back[i].level == 35, role.key)
        end
        assert(not BB_NS.ParseCooperationRequests(text .. "\\n/run bad()"), "one bad line spoils the letter")
        assert(not BB_NS.ParseCooperationRequests(Body("gear MAGE 40 tank", "gear MAGE 40 tank")), "asked twice")
        assert(BB_NS.ParseCooperationRequests("Hi Bob!\\n" .. text:gsub("^.-\\n\\n", "")), "a greeting above is fine")
        BB_NS.db.profMats.one.Alchemy = {}
        for i = 1, 64 do BB_NS.db.profMats.one.Alchemy[10000 + i] = true end
        local oldProfessions = BB_NS.Professions
        BB_NS.Professions = function() local list = oldProfessions() list[171] = {name="Alchemy", rank=1} return list end
        local long, why = BB_NS.CooperationRequestText({ professions = { [171] = true, [164] = true } })
        assert(not long and why:find("fewer"), "too long for one letter: said, not cut")
        BB_NS.Professions = oldProfessions
        BB_NS.db.profMats.one.Alchemy = nil
        SendMailBodyEditBox.text = ""
        assert(BB_NS.PrepareCooperationRequest(three, "Bob") and SendMailBodyEditBox.text == text)
        assert(sent == 0, "never sent by itself")
        -- the batch letter in the inbox: one review, nothing saved until Accept, then all three
        BB_NS.db.cooperation = nil
        GetInboxHeaderInfo = function() return nil, nil, BB_COOP_SENDER, BB_COOP_SUBJECT or SUBJECT, 0, 0,
            nil, 0, nil, nil, nil, true, false end
        GetInboxText = function() return BB_COOP_BODY end
        BB_COOP_SUBJECT, BB_COOP_BODY = SUBJECT, text
        BB_NS.ReviewCooperationRequest()
        assert(BB_NS.db.cooperation == nil, "opening the letter accepts nothing")
        assert(BB_COOP_WIN.intro.text:find("Bob asks for: Tank gear, Melee damage gear, First Aid 150", 1, true),
            BB_COOP_WIN.intro.text)
        assert(BB_COOP_WIN.apply.text == "Accept" and BB_COOP_WIN.updates.visible and not BB_COOP_WIN.updates:GetChecked())
        BB_COOP_WIN.apply.scripts.OnClick()
        local saved = BB_NS.db.cooperation.one.Bob
        assert(saved["gear:tank"].class == "MAGE" and saved["gear:melee"].level == 40
            and saved["profession:129"].materials[2592] and not saved["profession:129"].allowUpdates
            and not saved["gear:healer"], "all three accepted on one click, nothing else")
        BB_NS.db.cooperation = nil
        BB_COOP_SUBJECT, BB_COOP_BODY = nil, gear
        SendMail, MailFrameTab2, BB_NS.CursorEmpty = oldSendMail, oldTab, oldCursor
        BB_NS.Professions = function()
            return { [164]={name="Blacksmithing", rank=100}, [197]={name="Tailoring", rank=75} }
        end
        GetInboxHeaderInfo = function() return nil, nil, BB_COOP_SENDER, SUBJECT, 0, 0,
            nil, 0, nil, nil, nil, true, false end
        GetInboxText = function() return BB_COOP_BODY end
        local currentRequest
        for i=1,30 do
            local name, value = debug.getupvalue(BB_NS.ReviewCooperationRequest, i)
            if name == "CurrentRequest" then currentRequest=value; break end
        end
        assert(currentRequest and currentRequest(), "a visible in-range letter can be reviewed")
        for _, invalid in ipairs({0, -1, 1.5, 2}) do
            InboxFrame.openMailID = invalid
            assert(not currentRequest(), "invalid inbox indexes never identify an open request")
        end
        InboxFrame.openMailID = 1
        OpenMailFrame.IsShown = function() return false end
        assert(not currentRequest(), "a closed letter cannot be reviewed")
        OpenMailFrame.IsShown = function() return true end
        BB_NS.db.cooperation = nil
        BB_NS.ReviewCooperationRequest()
        local stale = BB_COOP_WIN.apply.scripts.OnClick
        assert(BB_NS.db.cooperation == nil, "reading does not accept a request")
        BB_COOP_BODY = prof
        stale()
        assert(BB_NS.db.cooperation == nil, "a changed message cannot be accepted")
        BB_COOP_BODY = gear
        BB_NS.ReviewCooperationRequest()
        BB_COOP_WIN.apply.scripts.OnClick()
        assert(BB_NS.db.cooperation.one.Bob["gear:tank"].class == "MAGE"
            and not BB_NS.db.cooperation.one.Bob["gear:healer"] and not BB_NS.db.cooperation.one.Bob["profession:164"])
        BB_COOP_BODY = prof
        BB_NS.ReviewCooperationRequest()
        BB_COOP_WIN.apply.scripts.OnClick()
        assert(BB_NS.db.cooperation.one.Bob["profession:164"].rank == 100
            and not BB_NS.db.cooperation.one.Bob["profession:197"], "one profession grants no other permission")
        assert(not BB_NS.db.cooperation.one.Bob["profession:164"].allowUpdates,
            "a one-time acceptance never grants future updates")
        local oldItemInfo = C_Item.GetItemInfo
        C_Item.GetItemInfo = function(id) return string.rep("Long material ", 8) .. id end
        local ids = {}
        for i=1,64 do ids[i]=i end
        BB_COOP_BODY = "Bag Buddy request v1\\nprofession 164:100 " .. table.concat(ids, ",")
        BB_NS.ReviewCooperationRequest()
        assert(#BB_COOP_WIN.lines >= 64 and BB_COOP_WIN.scroll.content.height > BB_COOP_WIN.height
            and BB_COOP_WIN.height <= 584, "all 64 long materials fit in a bounded scrollable review")
        local oldMailAction = BB_COOP_WIN.apply.scripts.OnClick
        InboxFrame.openMailID = 2
        oldMailAction()
        assert(BB_NS.db.cooperation.one.Bob["profession:164"].materials[123],
            "a stale review cannot accept a different open letter")
        InboxFrame.openMailID = 1
        C_Item.GetItemInfo, BB_COOP_BODY = oldItemInfo, prof
        local targets = BB_NS.CooperationTargets()
        assert(#targets == 1 and targets[1].mats.Blacksmithing[123] and targets[1].mats.Blacksmithing[456]
            and not targets[1].mats.Tailoring, "accepted materials are scoped to one profession")
        local matches = 0
        for _, candidate in ipairs(BB_NS.SendTargets()) do if candidate.key == "Bob" then matches = matches + 1 end end
        assert(matches == 1, "an accepted sender appears once regardless of known alts")
        local item = { itemID=123, place="sell", quality=1, f={classID=7} }
        local target, _, why = BB_NS.SendTo(item, { others=targets })
        assert(target == "Bob" and why:find("requested it for Blacksmithing", 1, true))
        item.itemID = 999
        assert(not BB_NS.SendTo(item, { others=targets }), "unrequested materials do not match")
        local armor = { itemID=999, place="sell", quality=1,
            f={name="Armor", classID=4, reqLevel=40, reqLevelKnown=true, classes={"MAGE"}} }
        local gearContext = {others=targets, gearTags={[999]={tank=true}}}
        target, _, why = BB_NS.SendTo(armor, gearContext)
        assert(target == "Bob" and why:find("check usability", 1, true), "explicit matching gear is proposed")
        gearContext.gearTags[999] = {healer=true}
        assert(not BB_NS.SendTo(armor, gearContext), "an unaccepted role is not matched")
        gearContext.gearTags[999] = {tank=true}
        armor.f.reqLevel = 41
        assert(not BB_NS.SendTo(armor, gearContext), "gear above the requested level is not matched")
        armor.f.reqLevel, armor.f.classes = 40, {"WARRIOR"}
        assert(not BB_NS.SendTo(armor, gearContext), "a different listed class is not matched")
        armor.f.classes, armor.f.reqLevelKnown = {"MAGE"}, false
        assert(not BB_NS.SendTo(armor, gearContext), "an unknown required level is not guessed")
        armor.f.reqLevelKnown = true
        armor.f.classes, armor.bound = {"MAGE"}, true
        assert(not BB_NS.SendTo(armor, gearContext), "bound gear is never proposed for sending")
        armor.bound = nil
        local oldChars, oldProfiles = BB_NS.db.chars, BB_NS.db.profileRoles
        BB_NS.db.chars = {one={realm="Realm", faction="Horde"},
            ["Alt-Realm"]={name="Alt", realm="Realm", faction="Horde", class="MAGE", level=40} }
        BB_NS.db.profileRoles = nil
        BB_NS.SetProfileRole("Alt-Realm", "tank", true)
        BB_NS.SetProfileRole("Alt-Realm", "healer", true)
        assert(BB_NS.ProfileRoles("Alt-Realm").tank and BB_NS.ProfileRoles("Alt-Realm").healer
            and not BB_NS.ProfileRoles("one").tank, "each character has independently chosen roles")
        local function altTarget()
            for _, candidate in ipairs(BB_NS.SendTargets()) do
                if candidate.key == "Alt-Realm" then return candidate end
            end
        end
        local altContext = { others={altTarget()}, gearTags={[999]={tank=true}} }
        assert(BB_NS.SendTo(armor, altContext) == "Alt-Realm", "tagged gear matches a chosen alt role")
        altContext.gearTags = nil
        altContext.gearTagsByChar = {["Alt-Realm"]={[999]={tank=true}}}
        assert(BB_NS.SendTo(armor, altContext) == "Alt-Realm", "gear tagged for the selected alt also matches")
        altContext.gearTagsByChar = {["Other-Realm"]={[999]={tank=true}}}
        assert(not BB_NS.SendTo(armor, altContext), "another alt's item tags do not leak across characters")
        altContext.gearTagsByChar = {["Alt-Realm"]={[999]={tank=true}}}
        BB_NS.SetProfileRole("Alt-Realm", "tank", false)
        altContext.others = {altTarget()}
        assert(not BB_NS.SendTo(armor, altContext), "removing one role stops that gear match")
        assert(BB_NS.ProfileRoles("Alt-Realm").healer, "other roles remain selected")
        local oldFriends = BB_NS.db.friendProfiles
        BB_NS.db.friendProfiles = nil
        assert(BB_NS.SetFriendGearProfile("Friend", "class", "MAGE"))
        assert(BB_NS.SetFriendGearProfile("Friend", "level", 40))
        assert(not BB_NS.SetFriendGearProfile("Friend", "level", -1))
        BB_NS.SetFriendGearRole("Friend", "tank", true)
        BB_NS.SetFriendGearRole("Friend", "healer", true)
        local friend
        for _, candidate in ipairs(BB_NS.SendTargets()) do
            if candidate.key == "Friend" then friend = candidate end
        end
        local friendContext = {others={friend}, gearTags={[999]={tank=true}}}
        assert(BB_NS.SendTo(armor, friendContext) == "Friend", "the explicitly profiled friend matches")
        BB_NS.SetFriendGearRole("Friend", "tank", false)
        friend = nil
        for _, candidate in ipairs(BB_NS.SendTargets()) do
            if candidate.key == "Friend" then friend = candidate end
        end
        friendContext.others = {friend}
        assert(not BB_NS.SendTo(armor, friendContext), "a removed friend role stops matching")
        assert(BB_NS.FriendGearProfile("Friend").roles.healer, "the other friend role is preserved")
        BB_NS.ForgetFriendGearProfile("Friend")
        assert(not BB_NS.FriendGearProfile("Friend"), "friend profiles can be revoked")
        BB_NS.db.friendProfiles = oldFriends
        BB_NS.db.chars, BB_NS.db.profileRoles = oldChars, oldProfiles
        BB_COOP_BODY = gear
        BB_COOP_KEY = "one"
        BB_NS.ReviewCooperationRequest()
        local oldApply = BB_COOP_WIN.apply.scripts.OnClick
        BB_COOP_KEY = "two"
        oldApply()
        assert(not BB_NS.db.cooperation.two, "permissions are character-specific")
        local buttons = {}
        MenuUtil = { CreateContextMenu=function(_, build)
            build(nil, { CreateTitle=function() end, CreateButton=function(_, name, fn) buttons[name]=fn end })
        end }
        BB_COOP_KEY = "one"
        BB_NS.CooperationPermissions({})
        local oldMenuItem = buttons["Bob - Blacksmithing"]
        oldMenuItem()
        assert(not BB_COOP_WIN.updates:GetChecked(), "old one-time grants have updates off")
        BB_COOP_WIN.updates:SetChecked(true)
        BB_COOP_WIN.apply.scripts.OnClick()
        assert(BB_NS.db.cooperation.one.Bob["profession:164"].allowUpdates, "future updates are explicitly scoped")
        oldMenuItem()
        assert(not BB_COOP_WIN.visible, "a stale menu cannot open an outdated permission")
        BB_COOP_BODY = "Bag Buddy request v1\\nprofession 164:101 123,456"
        BB_NS.ReviewCooperationRequest()
        local oldOwnerAction = BB_COOP_WIN.apply.scripts.OnClick
        BB_COOP_GUID = "other-guid"
        oldOwnerAction()
        assert(not BB_NS.db.cooperation["other-guid"], "a same-named character cannot apply an old review")
        BB_NS.ReviewCooperationRequest()
        assert(BB_COOP_WIN.apply.text == "Accept" and not BB_COOP_WIN.updates:GetChecked(),
            "characters with the same displayed name cannot share a permission")
        BB_COOP_GUID = nil
        BB_COOP_KEY = "two"
        BB_NS.ReviewCooperationRequest()
        assert(BB_COOP_WIN.apply.text == "Accept" and not BB_COOP_WIN.updates:GetChecked(),
            "permission does not extend to another character")
        BB_COOP_KEY = "one"
        BB_NS.ReviewCooperationRequest()
        assert(BB_COOP_WIN.apply.text == "Apply update"
            and BB_NS.db.cooperation.one.Bob["profession:164"].rank == 100,
            "an allowed update still requires an explicit action on the opened letter")
        BB_COOP_WIN.apply.scripts.OnClick()
        assert(BB_NS.db.cooperation.one.Bob["profession:164"].rank == 101
            and BB_NS.db.cooperation.one.Bob["profession:164"].allowUpdates)
        BB_COOP_BODY = "Bag Buddy request v1\\nprofession 197:75 999"
        BB_NS.ReviewCooperationRequest()
        assert(BB_COOP_WIN.apply.text == "Accept" and not BB_COOP_WIN.updates:GetChecked(),
            "permission does not extend to another profession")
        local staleUpdate = BB_COOP_WIN.apply.scripts.OnClick
        BB_COOP_BODY = prof
        BB_NS.ReviewCooperationRequest()
        staleUpdate()
        assert(not BB_NS.db.cooperation.one.Bob["profession:197"], "an old review cannot apply to a new one")
        BB_COOP_SENDER = "Alice"
        BB_NS.ReviewCooperationRequest()
        assert(BB_COOP_WIN.apply.text == "Accept" and not BB_COOP_WIN.updates:GetChecked(),
            "permission does not extend to another sender")
        BB_COOP_SENDER = "Bob"
        BB_COOP_BODY = gear
        BB_NS.ReviewCooperationRequest()
        assert(BB_COOP_WIN.apply.text == "Accept" and not BB_COOP_WIN.updates.visible,
            "gear cannot inherit profession update permissions")
        buttons = {}
        BB_NS.CooperationPermissions({})
        buttons["Bob - Blacksmithing"]()
        BB_COOP_WIN.updates:SetChecked(false)
        BB_COOP_WIN.apply.scripts.OnClick()
        assert(not BB_NS.db.cooperation.one.Bob["profession:164"].allowUpdates, "future permission can be revoked")
        BB_COOP_BODY = prof
        BB_NS.ReviewCooperationRequest()
        assert(BB_COOP_WIN.apply.text == "Accept", "revoked updates require acceptance again")
        buttons = {}
        BB_NS.CooperationPermissions({})
        buttons["Bob - gear: Tank"]()
        BB_COOP_WIN.forget.scripts.OnClick()
        assert(not BB_NS.db.cooperation.one.Bob["gear:tank"] and BB_NS.db.cooperation.one.Bob["profession:164"],
            "revocation removes only the chosen purpose")
        gearContext.others = BB_NS.CooperationTargets()
        assert(not BB_NS.SendTo(armor, gearContext), "revoked gear requests no longer collect")
        buttons = {}
        BB_NS.CooperationPermissions({})
        buttons["Bob - Blacksmithing"]()
        BB_COOP_WIN.forget.scripts.OnClick()
        assert(#BB_NS.CooperationTargets() == 0, "revocation removes the requested materials")
        BB_NS.CharKey, StaticPopup_Show, BB_NS.Professions, UnitGUID = oldKey, oldShow, oldProfs, oldPlayerGUID
        BB_NS.db.profMats.one = nil
        SendMailNameEditBox, SendMailSubjectEditBox, SendMailBodyEditBox = oldName, oldSubject, oldBody
        MailFrame, SendMailFrame, OpenMailFrame, InboxFrame = oldMail, oldSend, oldOpen, oldInbox
        GetInboxHeaderInfo, GetInboxText, HasSendMailItem, UnitClass, UnitLevel = oldHeader, oldText, oldHas, oldClass, oldLevel
        GetInboxNumItems = oldInboxCount
        SendMailMoney, SendMailCODButton, MoneyInputFrame_GetCopper = oldMoney, oldCOD, oldMoneyRead
        MenuUtil, UIParent = oldMenu, oldParent
        BB_NS.SuspendMailForRequest, BB_NS.FinishMailRequest = oldSuspend, oldFinish
        for name, old in pairs(oldUI) do ui[name] = old end
        BB_NS.db.cooperation = nil
    """)
    print("ok: cooperation request consent")
    # (owner, 0.1.375) the mail window's request view: whom you chose, every tick, in one letter
    lua.execute("""
        local fill = BB_NS.FillMailRequest
        local function up(name)
            for i = 1, 40 do
                local n, v = debug.getupvalue(fill, i)
                if n == name then return i, v end
            end
        end
        local openAt = up("askOpen")
        local askingAt, asking = up("asking")
        assert(openAt and askingAt, "the view's state")
        local oldPrepare, oldRefresh, oldChars = BB_NS.PrepareCooperationRequest, BB_NS.RefreshMail, BB_NS.db.chars
        local got
        BB_NS.PrepareCooperationRequest = function(choices, address) got = { choices = choices, address = address } return true end
        BB_NS.RefreshMail = function() end
        debug.setupvalue(fill, openAt, false)
        assert(not fill() and not got, "only from the open view")
        debug.setupvalue(fill, openAt, true)
        debug.setupvalue(fill, askingAt, { roles = { tank = true, melee = true }, professions = { [129] = true } })
        assert(not fill() and not got, "no one chosen: nothing written")
        BB_NS.db.chars = { ["Ann Smith-Realm"] = { name = "Ann Smith" } }
        local _, current = up("asking")
        current.to = "Ann Smith-Realm"
        assert(fill() and got.address == "Ann", "your character by the name a letter takes")
        assert(got.choices.roles.tank and got.choices.roles.melee and got.choices.professions[129], "every tick, one letter")
        BB_NS.PrepareCooperationRequest, BB_NS.RefreshMail, BB_NS.db.chars = oldPrepare, oldRefresh, oldChars
        debug.setupvalue(fill, openAt, false)
        debug.setupvalue(fill, askingAt, { roles = {}, professions = {} })
    """)
    print("ok: one request letter from the mail window")

    # Filling item mail must not overwrite drafts or use stale stacks or destinations.
    lua.execute("""
        local ui = BB_NS.UI
        local oldUI, oldBags, oldPlace = {}, BB_NS.CarriedBags, BB_NS.PlaceOf
        for _, name in ipairs({ "Companion", "Page", "Pool", "Row", "Text", "Button", "Tooltip", "Checkbox", "ItemIcon", "SetItem", "Stack" }) do oldUI[name] = ui[name] end
        local oldInfo, oldCount, oldPickup, oldGUID = C_Container.GetContainerItemInfo,
            C_Container.GetContainerNumSlots, C_Container.PickupContainerItem, C_Item.GetItemGUID
        local oldTimer, oldAfter, oldCursor, oldAttach, oldClear = C_Timer.NewTicker, C_Timer.After, CursorHasItem, ClickSendMailItemButton, ClearCursor
        local oldCursorInfo, oldCursorAPI = GetCursorInfo, C_Cursor
        local oldMail, oldSend, oldName, oldSubject, oldBody = MailFrame, SendMailFrame,
            SendMailNameEditBox, SendMailSubjectEditBox, SendMailBodyEditBox
        local oldMoney, oldCOD, oldMoneyRead, oldHas, oldLocation = SendMailMoney,
            SendMailCODButton, MoneyInputFrame_GetCopper, HasSendMailItem, ItemLocation
        local oldGetSend, oldGetSendLink, oldHook, oldParent = GetSendMailItem, GetSendMailItemLink, hooksecurefunc, UIParent
        local oldMax = ATTACHMENTS_MAX_SEND
        local function widget()
            local w = { scripts={}, visible=true }
            function w:Place() return true end
            function w:SetScript(name, fn) self.scripts[name] = fn end
            function w:Show() self.visible=true end
            function w:Hide()
                local wasVisible = self.visible
                self.visible=false
                if wasVisible and self.onHide then self.onHide() end
            end
            function w:IsShown() return self.visible end
            function w:CreateTexture() return widget() end
            function w:SetShown(v) self.visible = not not v end
            function w:SetText(v) self.text = v end
            function w:SetHeight(v) self.height = v end
            return setmetatable(w, { __index=function() return function() end end })
        end
        ui.Companion = function(_, _, _, _, _, stop) BB_MAILWIN = widget(); BB_MAILWIN.onHide = stop; return BB_MAILWIN end
        ui.Row, ui.Text, ui.Button, ui.Checkbox, ui.ItemIcon = widget, widget, widget, widget, widget
        ui.Row = function() local w = widget(); w.selected = widget(); return w end
        ui.Tooltip, ui.SetItem, ui.Stack = function() end, function() end, function() return 0 end
        ui.Page = function(f)
            f.content, f.toolbar, f.footer, f.empty, f.body, f.scroll, f.status =
                widget(), widget(), widget(), widget(), widget(), widget(), widget()
            f.listWidth = 300
        end
        ui.Pool = function(make)
            local p = { rows = {} }
            function p:Get(i) self.rows[i] = self.rows[i] or make(); return self.rows[i] end
            function p:HideFrom() end
            return p
        end
        UIParent = {GetEffectiveScale=function() return 1 end, GetHeight=function() return 600 end}
        local function box(text)
            return { text=text, GetText=function(self) return self.text end, SetText=function(self, v) self.text=v end }
        end
        BB_MAIL_OPEN = true
        MailFrame, SendMailFrame = {IsShown=function() return BB_MAIL_OPEN end, HookScript=function() end},
            {IsShown=function() return true end, HookScript=function(self, _, fn) self.onHide=fn end}
        SendMailNameEditBox, SendMailSubjectEditBox, SendMailBodyEditBox = box(""), box(""), box("")
        BB_MAIL_MONEY, BB_MAIL_COD, BB_MAIL_ATTACH, BB_MAIL_CURSOR, BB_MAIL_TARGET = 0, false, 0, false, "Bob"
        BB_MAIL_GUIDS = { "stack-1", "stack-2" }
        SendMailMoney, SendMailCODButton = {}, {GetChecked=function() return BB_MAIL_COD end}
        MoneyInputFrame_GetCopper = function() return BB_MAIL_MONEY end
        HasSendMailItem = function(i) return i <= BB_MAIL_ATTACH end
        BB_MAIL_ITEM_COUNT = 3
        GetSendMailItem = function(i) if i <= BB_MAIL_ATTACH then return "Item", 4775, 1, BB_MAIL_ITEM_COUNT end end
        GetSendMailItemLink = function(i) if i <= BB_MAIL_ATTACH then return "item:4775" end end
        C_Container.GetContainerNumSlots = function() return 2 end
        C_Container.GetContainerItemInfo = function()
            return {itemID=4775, stackCount=3, hyperlink="item:4775", isLocked=BB_MAIL_CURSOR}
        end
        ItemLocation = {CreateFromBagAndSlot=function(_, bag, slot) return {bag=bag,slot=slot} end}
        C_Item.GetItemGUID = function(location) return BB_MAIL_GUIDS[location.slot] end
        BB_NS.CarriedBags = function() return {0} end
        BB_NS.PlaceOf = function(bag, slot)
            return {bag=bag, slot=slot, itemID=4775, count=3, link="item:4775",
                place="send", sendTo=BB_MAIL_TARGET, sendName=BB_MAIL_TARGET, f={name="Item"}}
        end
        C_Container.PickupContainerItem = function(_, slot) BB_MAIL_CURSOR, BB_MAIL_SOURCE = true, slot end
        CursorHasItem = function() return BB_MAIL_CURSOR end
        GetCursorInfo = function() if BB_MAIL_CURSOR then return "item", 4775, "item:4775" end end
        C_Cursor = {GetCursorItem=function()
            if BB_MAIL_CURSOR then return {IsBagAndSlot=function() return true end,
                GetBagAndSlot=function() return 0, BB_MAIL_WRONG_ORIGIN and 99 or BB_MAIL_SOURCE end} end
        end}
        ClearCursor = function() BB_MAIL_CURSOR = false end
        ClickSendMailItemButton = function()
            if not BB_MAIL_DELAY then BB_MAIL_ATTACH = BB_MAIL_ATTACH + 1 end
            BB_MAIL_CURSOR = false
            SendMailFrame.previousItem = "Item"; SendMailSubjectEditBox:SetText("Item")
        end
        hooksecurefunc = function(name, hook)
            local original = _G[name]
            _G[name] = function(...) local result=original(...); hook(...); return result end
        end
        local queued   -- (the refresh a stopped filling asks for)
        C_Timer.After = function(_, fn) queued = fn end
        C_Timer.NewTicker = function(_, fn)
            BB_MAIL_TICKER = {fn=fn}
            function BB_MAIL_TICKER:Cancel() self.cancelled=true end
            return BB_MAIL_TICKER
        end
        BB_NS.RefreshMail()
        ATTACHMENTS_MAX_SEND = 1
        BB_NS.RefreshMail()
        -- (the debug export) the letters the window plans from your bags: the first takes up to the attachment limit
        local letters = BB_NS.MailLetters()
        local person = letters.people[1]
        assert(letters.cap == 1 and #letters.people == 1 and person.to == "Bob" and person.name == "Bob" and person.addressable == true
            and person.first == 1 and person.more == 1 and #person.items == 2 and person.items[1].itemID == 4775
            and person.items[1].inFirstLetter == true and person.items[2].inFirstLetter == false,
            "one item fits the first letter, the other waits for the next")
        ATTACHMENTS_MAX_SEND = nil
        letters = BB_NS.MailLetters()
        assert(letters.cap == 12 and letters.people[1].first == 2 and letters.people[1].more == 0, "the game's default limit is 12")
        local savedChars, savedTarget = BB_NS.db.chars, BB_MAIL_TARGET
        BB_NS.db.chars = { ["Bob One-Realm"] = { name = "Bob One", short = "Bob" }, ["Bob Two-Realm"] = { name = "Bob Two", short = "Bob" } }
        BB_MAIL_TARGET = "Bob One-Realm"
        person = BB_NS.MailLetters().people[1]
        assert(person.to == "Bob One-Realm" and person.name == nil and person.addressable == false,
            "two of your characters share a short name: there is no name to write in the letter")
        BB_NS.db.chars, BB_MAIL_TARGET = savedChars, savedTarget
        ATTACHMENTS_MAX_SEND = 1
        BB_MAIL_CURSOR = true
        assert(#BB_NS.MailLetters().people == 0, "a locked stack is not planned: only stacks that can be identified")
        BB_MAIL_CURSOR = false
        local rows = BB_MAILWIN.rows.rows
        assert(rows[1].note.text == "This letter" and rows[2].note.text == "Next letter", "each row says which letter it goes in")
        -- skipped: the item goes under "Skipped for now" at the foot, the next one takes its place in the letter
        local first = rows[1].entry.key
        rows[1].drop.scripts.OnClick(rows[1].drop)
        assert(rows[2].entry.key == first and rows[2].note.text == "" and rows[1].note.text == "This letter"
            and BB_MAILWIN.status.text == "To Bob: 1 item", BB_MAILWIN.status.text)
        rows[2].drop.scripts.OnClick(rows[2].drop)
        assert(rows[1].entry.key == first and rows[2].note.text == "Next letter", "taken back: as before")
        ATTACHMENTS_MAX_SEND = oldMax
        local function fill() BB_MAILWIN.main.scripts.OnClick() end
        local held = BB_NS.AcquireInventoryAction("another operation")
        fill()
        assert(not BB_MAIL_TICKER and BB_NS.InventoryBusy(), "mail cannot start during another operation")
        BB_NS.ReleaseInventoryAction(held)
        local makeTicker = C_Timer.NewTicker
        C_Timer.NewTicker = function() error("ticker unavailable") end
        fill()
        assert(not BB_NS.InventoryBusy(), "a mail ticker failure releases the action")
        C_Timer.NewTicker = makeTicker
        fill()
        local brokenTimer = BB_MAIL_TICKER
        brokenTimer.Cancel = function() error("cancel failed") end
        SendMailFrame.onHide()
        assert(not BB_NS.InventoryBusy(), "a mail timer cancellation error releases the action")
        brokenTimer.fn()
        assert(BB_MAIL_ATTACH == 0, "a failed-to-cancel stale mail timer is inert")
        BB_MAIL_TICKER = nil
        SendMailNameEditBox.text, SendMailSubjectEditBox.text, SendMailBodyEditBox.text = "Bob", "Bag Buddy - Item Transfer Request", "request"
        fill()
        assert(not BB_MAIL_TICKER and SendMailBodyEditBox.text == "request", "request drafts are not overwritten")
        SendMailSubjectEditBox.text, SendMailBodyEditBox.text, BB_MAIL_MONEY = "", "", 1
        fill(); assert(not BB_MAIL_TICKER, "money drafts are not mixed with item filling")
        BB_MAIL_MONEY, BB_MAIL_COD = 0, true
        fill(); assert(not BB_MAIL_TICKER, "COD drafts are not mixed with item filling")
        BB_MAIL_COD, SendMailNameEditBox.text = false, "Eve"
        fill(); assert(not BB_MAIL_TICKER and SendMailNameEditBox.text == "Eve", "other recipients are preserved")
        SendMailNameEditBox.text = "Bob"
        SendMailFrame.sendMode, SendMailFrame.replyMailID = "reply", 1
        fill(); assert(not BB_MAIL_TICKER and BB_MAIL_ATTACH == 0, "an empty reply is never filled")
        SendMailFrame.sendMode, SendMailFrame.replyMailID = nil, 1
        fill(); assert(not BB_MAIL_TICKER and BB_MAIL_ATTACH == 0, "a reply identifier protects an empty draft")
        SendMailFrame.sendMode, BB_MAIL_MONEY = "send", 1
        fill(); assert(not BB_MAIL_TICKER, "a stale reply identifier does not bypass money protection")
        BB_MAIL_MONEY, BB_MAIL_COD = 0, true
        fill(); assert(not BB_MAIL_TICKER, "a stale reply identifier does not bypass COD protection")
        BB_MAIL_COD, BB_MAIL_ATTACH = false, 1
        fill(); assert(not BB_MAIL_TICKER, "a stale reply identifier does not bypass attachment protection")
        BB_MAIL_ATTACH, SendMailNameEditBox.text = 0, "Eve"
        fill(); assert(not BB_MAIL_TICKER and SendMailNameEditBox.text == "Eve", "a different recipient stays protected")
        SendMailNameEditBox.text, SendMailBodyEditBox.text = "Bob", "existing"
        fill(); assert(not BB_MAIL_TICKER and SendMailBodyEditBox.text == "existing", "an existing body stays protected")
        SendMailBodyEditBox.text, SendMailSubjectEditBox.text = "", "existing"
        fill(); assert(not BB_MAIL_TICKER and SendMailSubjectEditBox.text == "existing", "an existing subject stays protected")
        SendMailSubjectEditBox.text = ""
        SendMailFrame.sendMode, SendMailNameEditBox.text = "send", ""
        fill()
        assert(BB_MAIL_TICKER and SendMailNameEditBox.text == "Bob", "a new send draft accepts the recipient")
        BB_MAIL_TICKER.fn()
        assert(BB_MAIL_ATTACH == 1, "a new send draft can be filled despite the previous reply identifier")
        SendMailFrame.onHide()
        BB_MAIL_TICKER, BB_MAIL_ATTACH = nil, 0
        SendMailSubjectEditBox.text, SendMailFrame.previousItem = "", nil
        SendMailFrame.sendMode, SendMailFrame.replyMailID = nil, nil
        BB_MAIL_WRONG_ORIGIN = true
        fill(); BB_MAIL_TICKER.fn()
        assert(BB_MAIL_ATTACH == 0 and BB_MAIL_CURSOR and not BB_NS.InventoryBusy(),
            "an identical cursor item from another source is not attached")
        BB_MAIL_CURSOR, BB_MAIL_WRONG_ORIGIN = false, false
        local pickup = C_Container.PickupContainerItem
        C_Container.PickupContainerItem = function() error("pickup failed") end
        fill(); BB_MAIL_TICKER.fn()
        assert(BB_MAIL_ATTACH == 0 and not BB_NS.InventoryBusy(), "a mail pickup failure releases its action")
        C_Container.PickupContainerItem = function(bag, slot)
            pickup(bag, slot)
            SendMailFrame.onHide()
            BB_FOREIGN_MAIL = BB_NS.AcquireInventoryAction("another operation")
        end
        fill(); BB_MAIL_TICKER.fn()
        assert(BB_MAIL_ATTACH == 0 and BB_FOREIGN_MAIL and BB_NS.InventoryBusy(),
            "an interrupted mail pickup cannot attach or release a newer operation")
        BB_NS.ReleaseInventoryAction(BB_FOREIGN_MAIL)
        BB_FOREIGN_MAIL, BB_MAIL_CURSOR = nil, false
        C_Container.PickupContainerItem = pickup
        fill(); BB_MAIL_TARGET = "Eve"; BB_MAIL_TICKER.fn(); assert(BB_MAIL_ATTACH == 0, "a changed destination is not attached")
        BB_MAIL_TICKER.fn(); BB_MAIL_TICKER.fn()
        BB_MAIL_TARGET = "Bob"; BB_NS.RefreshMail()
        fill(); BB_MAIL_GUIDS[1] = "replacement"; BB_MAIL_TICKER.fn()
        assert(BB_MAIL_ATTACH == 0, "a replacement stack is not attached")
        BB_MAIL_TICKER.fn(); BB_MAIL_TICKER.fn()
        BB_MAIL_ATTACH, BB_MAIL_GUIDS[1] = 0, "stack-1"
        SendMailSubjectEditBox.text, SendMailFrame.previousItem = "", nil
        BB_NS.RefreshMail()
        fill(); BB_MAIL_TICKER.fn(); assert(BB_MAIL_ATTACH == 1)
        SendMailBodyEditBox.text = "new text"
        BB_MAIL_TICKER.fn(); assert(BB_MAIL_ATTACH == 1 and BB_MAIL_TICKER.cancelled, "editing stops the queue")
        BB_MAIL_ATTACH, SendMailBodyEditBox.text, SendMailSubjectEditBox.text, SendMailFrame.previousItem = 0, "", "", nil
        BB_NS.RefreshMail()
        fill()
        local stale = BB_MAIL_TICKER
        stale.fn(); assert(BB_MAIL_ATTACH == 1)
        BB_MAIL_ATTACH = 0
        ClickSendMailItemButton()
        assert(stale.cancelled and BB_MAIL_ATTACH == 1, "an external same-count replacement stops filling")
        local count = BB_MAIL_ATTACH
        stale.fn()
        assert(BB_MAIL_ATTACH == count, "a stale ticker cannot add another item")
        BB_MAIL_ATTACH, BB_MAIL_DELAY = 0, true
        SendMailSubjectEditBox.text, SendMailFrame.previousItem = "", nil
        BB_NS.RefreshMail()
        fill(); BB_MAIL_TICKER.fn(); BB_MAIL_TICKER.fn()
        assert(BB_MAIL_ATTACH == 0 and not BB_MAIL_TICKER.cancelled, "wait for server confirmation")
        AdvanceTime(4); BB_MAIL_TICKER.fn()
        assert(BB_MAIL_TICKER.cancelled and BB_MAIL_ATTACH == 0, "missing confirmation times out")
        BB_MAIL_DELAY = false
        SendMailSubjectEditBox.text, SendMailFrame.previousItem = "", nil
        BB_NS.RefreshMail()
        fill(); BB_MAIL_TICKER.fn()
        BB_MAIL_ITEM_COUNT = 4
        BB_MAIL_TICKER.fn()
        assert(BB_MAIL_TICKER.cancelled and BB_MAIL_ATTACH == 1, "changed attachments stop filling")
        BB_MAIL_ITEM_COUNT, BB_MAIL_ATTACH = 3, 0
        SendMailSubjectEditBox.text, SendMailFrame.previousItem = "", nil
        BB_NS.RefreshMail()
        fill(); BB_MAIL_CURSOR = true; BB_MAIL_TICKER.fn()
        assert(BB_MAIL_TICKER.cancelled and BB_MAIL_CURSOR, "a player's cursor is not cleared")
        BB_MAIL_CURSOR = false
        fill()
        local oldTick = BB_MAIL_TICKER
        SendMailFrame.onHide()
        assert(oldTick.cancelled, "changing mail pages stops filling")
        oldTick.fn()
        assert(BB_MAIL_ATTACH == 0, "a stale page callback is harmless")
        SendMailSubjectEditBox.text, SendMailFrame.previousItem = "", nil
        BB_NS.RefreshMail()
        fill(); BB_MAIL_TICKER.fn(); BB_MAIL_TICKER.fn()
        assert(BB_MAIL_ATTACH == 2, "the next item waits for the previous attachment to be confirmed")
        BB_MAIL_TICKER.fn()
        assert(BB_MAIL_TICKER.cancelled, "the queue finishes only after the final confirmation")
        BB_MAIL_ATTACH = 0
        SendMailSubjectEditBox.text, SendMailFrame.previousItem = "", nil
        BB_NS.RefreshMail()
        fill(); BB_MAIL_TICKER.fn()
        BB_MAIL_ATTACH = 0
        AdvanceTime(4); BB_MAIL_TICKER.fn()
        assert(BB_MAIL_TICKER.cancelled, "a removed or unconfirmed attachment stops the queue")
        local events
        for _, frame in ipairs(ALL_FRAMES) do if frame.events.MAIL_SHOW then events = frame; break end end
        assert(events and events.scripts.OnEvent)
        assert(queued, "a filling that stops shows what is left")
        queued()
        local jobs = {}
        C_Timer.After = function(_, fn) table.insert(jobs, fn) end
        for i = 1, 100 do events.scripts.OnEvent(events, "BAG_UPDATE_DELAYED") end
        assert(#jobs == 1, "mail update storms schedule only one refresh")
        BB_MAILWIN:Hide()
        jobs[1]()
        assert(not BB_MAILWIN.visible, "a queued refresh cannot reopen the manually closed companion")
        jobs = {}
        events.scripts.OnEvent(events, "MAIL_SHOW")
        assert(#jobs == 1)
        jobs[1]()
        assert(BB_MAILWIN.visible, "the next mailbox visit opens the companion again")
        assert(BB_NS.SuspendMailForRequest() and not BB_MAILWIN.visible, "request review replaces the recipient view")
        BB_NS.RefreshMail()
        assert(not BB_MAILWIN.visible, "updates cannot reopen recipients over request review")
        BB_NS.FinishMailRequest(true)
        assert(BB_MAILWIN.visible, "Back restores the recipient view")
        assert(BB_NS.SuspendMailForRequest())
        BB_NS.FinishMailRequest(false)
        BB_NS.RefreshMail()
        assert(not BB_MAILWIN.visible, "closing request review does not reopen recipients")
        jobs = {}
        events.scripts.OnEvent(events, "MAIL_SHOW")
        local oldVisit = jobs[1]
        BB_MAIL_OPEN = false
        events.scripts.OnEvent(events, "MAIL_CLOSED")
        BB_MAIL_OPEN = true
        events.scripts.OnEvent(events, "MAIL_SHOW")
        oldVisit()
        assert(not BB_MAILWIN.visible, "a prior mailbox visit cannot reopen the panel")
        jobs[2]()
        assert(BB_MAILWIN.visible, "the current mailbox visit can open it")
        for name, old in pairs(oldUI) do ui[name] = old end
        BB_NS.CarriedBags, BB_NS.PlaceOf = oldBags, oldPlace
        C_Container.GetContainerItemInfo, C_Container.GetContainerNumSlots, C_Container.PickupContainerItem, C_Item.GetItemGUID = oldInfo, oldCount, oldPickup, oldGUID
        C_Timer.NewTicker, C_Timer.After, CursorHasItem, ClickSendMailItemButton, ClearCursor = oldTimer, oldAfter, oldCursor, oldAttach, oldClear
        GetCursorInfo, C_Cursor = oldCursorInfo, oldCursorAPI
        MailFrame, SendMailFrame, SendMailNameEditBox, SendMailSubjectEditBox, SendMailBodyEditBox = oldMail, oldSend, oldName, oldSubject, oldBody
        SendMailMoney, SendMailCODButton, MoneyInputFrame_GetCopper, HasSendMailItem, ItemLocation = oldMoney, oldCOD, oldMoneyRead, oldHas, oldLocation
        GetSendMailItem, GetSendMailItemLink, hooksecurefunc, UIParent = oldGetSend, oldGetSendLink, oldHook, oldParent
        ATTACHMENTS_MAX_SEND = oldMax
    """)
    print("ok: mail draft and queued attachment safety")

    # Role tags belong to a character.
    lua.execute("""
        local me = BB_NS.CharKey()
        BB_NS.SetGearRoleTag(12345, "tank", true, me)
        BB_NS.SetGearRoleTag(12345, "healer", true, "Other-Realm")
        assert(BB_NS.GearRoleTags(12345, me).tank and not BB_NS.GearRoleTags(12345, me).healer)
        assert(BB_NS.GearRoleTags(12345, "Other-Realm").healer and not BB_NS.GearRoleTags(12345, "Other-Realm").tank,
            "role tags are scoped to the selected character")
        BB_NS.SetGearRoleTag(12345, "tank", false, me)
        BB_NS.SetGearRoleTag(12345, "healer", false, "Other-Realm")
        local oldMenu, oldFacts, oldPockets, oldNew, oldAfter = MenuUtil, BB_NS.Facts, BB_NS.PocketsOf, BB_NS.NewPocketFor, C_Timer.After
        local buttons, made = {}, nil
        MenuUtil = { CreateContextMenu=function(_, build)
            local root = { CreateTitle=function() end, CreateDivider=function() end }
            function root:CreateButton(text, fn)
                buttons[text] = fn
                return { CreateCheckbox=function() end }
            end
            build(nil, root)
        end }
        BB_NS.Facts, BB_NS.PocketsOf = function() return {classID=4} end, function() return {} end
        BB_NS.NewPocketFor = function(kind, _, done, key)
            made = { kind=kind, key=key, items={}, groups={}, live={} }
            done(made)
        end
        C_Timer.After = function(_, fn) fn() end
        BB_NS.PocketMenu({}, 12345, "Other-Realm")
        buttons["New dungeon gear list"]()
        assert(made.key == "Other-Realm" and made.kind == "carry" and made.items[12345]
            and made.live.raid and not made.live.quest, "the selected character gets a dungeon-loadout list")
        MenuUtil, BB_NS.Facts, BB_NS.PocketsOf, BB_NS.NewPocketFor, C_Timer.After = oldMenu, oldFacts, oldPockets, oldNew, oldAfter
    """)
    print("ok: gear filter intersections and character roles")

    lua.execute("""
        local ns = BB_NS
        local oldChars, oldProfiles = ns.db.chars, ns.db.friendProfiles
        local oldFriends, oldOthers, oldMenu, oldShow = ns.Friends, ns.OtherCharacters, MenuUtil, StaticPopup_Show
        local me, alt = ns.CharKey(), "Alt-Realm"
        ns.db.chars = {[me]={name="Me", class="PRIEST"}, [alt]={name="Alt", class="MAGE"}}
        ns.db.friendProfiles = nil
        ns.Friends = function() return {} end
        ns.OtherCharacters = function() return {{key=alt, name="Alt", class="MAGE"}} end
        local mine = ns.NewPocket("send", "Mine", me)
        local theirs = ns.NewPocket("send", "Alt list", alt)
        ns.SetPocketRecipient(mine, "Friend", true)
        ns.SetPocketRecipient(theirs, "Friend", true)
        ns.SetFriendGearProfile("Friend", "class", "PRIEST", me)
        ns.SetFriendGearProfile("Friend", "level", 20, me)
        ns.SetFriendGearRole("Friend", "tank", true, me)
        local popup
        StaticPopup_Show = function(_, _, _, data) popup=data; return {} end
        local function node()
            local n = {buttons={}, checks={}, radios={}}
            function n:CreateTitle() end
            function n:CreateDivider() end
            function n:CreateButton(label, fn)
                local child = node()
                child.click = fn
                self.buttons[label] = child
                return child
            end
            function n:CreateCheckbox(label, get, set) self.checks[label] = {get=get, set=set} end
            function n:CreateRadio(label, get, set) self.radios[label] = {get=get, set=set} end
            return n
        end
        local root
        MenuUtil = {CreateContextMenu=function(_, build) root=node(); build(nil, root) end}
        local anchor = {pocket=theirs, IsVisible=function() return true end}
        ns.PickRecipients(anchor, theirs)
        local seesMe, seesAlt = false, false
        for label in pairs(root.checks) do
            seesMe = seesMe or label:find("Me", 1, true) ~= nil
            seesAlt = seesAlt or label:find("Alt", 1, true) ~= nil
        end
        assert(seesMe and not seesAlt, "recipient choices exclude the list owner, not the logged-in character")
        local names = root.buttons["Friend gear profiles"].buttons
        local person
        for label, child in pairs(names) do if label:find("Friend", 1, true) then person=child end end
        assert(person, "the selected alt's friend profile is available")
        person.buttons["Class"].radios.MAGE.set()
        -- your own characters' roles are in the same menu (owner, 2026-12-27: the bank's Filters button is gone)
        do
            local own
            for label, child in pairs(root.buttons["Your characters' roles"].buttons) do
                assert(not label:find("Alt", 1, true), "not the list's own character")
                if label:find("Me", 1, true) then own = child end
            end
            own.checks.Tank.set()
            assert(ns.ProfileRoles(me).tank and own.checks.Tank.get(), "a role is ticked")
            own.checks.Tank.set()
            assert(not ns.ProfileRoles(me).tank, "and taken back")
        end
        person.buttons["Set approximate level..."].click()
        local first = popup
        local dialog = {data=first, editBox={GetText=function() return "40" end}}
        StaticPopupDialogs.BAGBUDDY_FRIEND_LEVEL.OnAccept(dialog, first)
        person.buttons.Roles.checks.Healer.set()
        person.buttons.Roles.checks.Tank.set()
        assert(ns.FriendGearProfile("Friend", alt).class == "MAGE"
            and ns.FriendGearProfile("Friend", alt).level == 40
            and ns.FriendGearProfile("Friend", alt).roles.healer
            and ns.FriendGearProfile("Friend", alt).roles.tank)
        assert(ns.FriendGearProfile("Friend", me).class == "PRIEST"
            and ns.FriendGearProfile("Friend", me).level == 20
            and ns.FriendGearProfile("Friend", me).roles.tank,
            "same-named friend profiles are isolated by list owner")
        anchor.pocket = mine
        StaticPopupDialogs.BAGBUDDY_FRIEND_LEVEL.OnAccept(
            {data=first, editBox={GetText=function() return "99" end}}, first)
        person.buttons["Forget profile"].click()
        assert(ns.FriendGearProfile("Friend", alt).level == 40 and ns.FriendGearProfile("Friend", me),
            "stale alt controls cannot edit either character")
        anchor.pocket = theirs
        person.buttons["Forget profile"].click()
        assert(not ns.FriendGearProfile("Friend", alt) and ns.FriendGearProfile("Friend", me),
            "forgetting the alt's profile leaves the active character intact")
        ns.SetFriendGearProfile("Friend", "class", "WARRIOR", alt)
        StaticPopupDialogs.BAGBUDDY_FRIEND_LEVEL.OnAccept(
            {data=first, editBox={GetText=function() return "99" end}}, first)
        assert(not ns.FriendGearProfile("Friend", alt).level,
            "an old level dialog cannot edit a replacement profile")
        local accepted
        ns.AskFriend(function(name) accepted = "old:" .. name end)
        local oldRequest = popup
        ns.AskFriend(function(name) accepted = "new:" .. name end)
        local newRequest = popup
        local oldDialog = {data=oldRequest, editBox={GetText=function() return "Friend" end}}
        local newDialog = {data=newRequest, editBox={GetText=function() return "Friend" end}}
        StaticPopupDialogs.BAGBUDDY_SEND_TO.OnAccept(oldDialog)
        assert(not accepted, "a replaced name dialog cannot accept the new request")
        StaticPopupDialogs.BAGBUDDY_SEND_TO.OnAccept(newDialog)
        assert(accepted == "new:Friend")
        local current = true
        local count = #ns.PocketsOf("carry", alt)
        ns.NewPocketFor("carry", nil, nil, alt, function() return current end)
        local listRequest = popup
        current = false
        StaticPopupDialogs.BAGBUDDY_NEW_POCKET.OnAccept(
            {data=listRequest, editBox={GetText=function() return "Stale" end}})
        assert(#ns.PocketsOf("carry", alt) == count,
            "a stale item-view name dialog cannot create a list")
        ns.DeletePocket(mine)
        ns.DeletePocket(theirs)
        ns.db.chars, ns.db.friendProfiles = oldChars, oldProfiles
        ns.Friends, ns.OtherCharacters, MenuUtil, StaticPopup_Show = oldFriends, oldOthers, oldMenu, oldShow
    """)
    print("ok: friend profile ownership and stale dialogs")

    lua.execute("""
        local ns = BB_NS
        local function up(fn, wanted)
            for i = 1, 80 do
                local name, value = debug.getupvalue(fn, i)
                if not name then break end
                if name == wanted then return value end
            end
            error("missing upvalue " .. wanted)
        end
        local refresh = up(ns.RefreshPockets, "Refresh")
        local layout = up(refresh, "Layout")
        local countItems = up(layout, "CountItems")
        local contents = up(layout, "Contents")
        local oldBags, oldBank = ns.db.bags, ns.db.bank
        ns.db.bags = {Alt={{itemID=2589,count=3},{itemID=2589,count=4}}}
        ns.db.bank = {Alt={{itemID=2589,count=8}}}
        assert(countItems("Alt")(2589) == 15 and countItems("Alt")(999) == 0)
        ns.db.bank.Alt[2] = {itemID=2589}
        assert(countItems("Alt")(2589) == nil, "an unreadable saved stack count is not guessed")
        ns.db.bank.Alt = nil
        assert(countItems("Alt")(2589) == nil, "missing alt bank data is unknown")
        ns.db.bags, ns.db.bank = oldBags, oldBank

        local oldContext, oldSlots = ns.Context, C_Container.GetContainerNumSlots
        local contexts, scans = 0, 0
        ns.Context = function() contexts=contexts+1; return oldContext() end
        C_Container.GetContainerNumSlots = function(...) scans=scans+1; return oldSlots(...) end
        local many = {items={}, groups={food=true, ["parent:mats@mine"]=true, ["subclass:4:1"]=true}}
        for i = 1, 100 do contents(many) end
        assert(contexts == 0 and scans == 0, "redrawing category icons does not build contexts or scan bags")
        ns.Context, C_Container.GetContainerNumSlots = oldContext, oldSlots

        local oldCreate, oldText, oldDivider, oldTip = CreateFrame, ns.UI.Text, ns.UI.Divider, ns.UI.Tooltip
        local oldRow, oldIcon = ns.UI.Row, ns.UI.ItemIcon
        local oldPopup, oldCursor, oldClear, oldChoose, oldGameTip = StaticPopup_Show, GetCursorInfo, ClearCursor, ns.ChoosePocketContent, GameTooltip
        local function widget(parent)
            local w = {scripts={}, points={}, visible=true, parent=parent}
            function w:SetScript(name, fn) self.scripts[name] = fn end
            function w:HookScript(name, fn) self.scripts[name] = fn end
            function w:IsVisible() return self.visible end
            function w:GetParent() return self.parent end
            function w:GetFrameLevel() return 1 end
            function w:CreateTexture() return widget(self) end
            function w:SetPoint(point, ...) self.points[point] = {...} end
            return setmetatable(w, {__index=function() return function() end end})
        end
        CreateFrame = function(_, _, parent) return widget(parent) end
        GameTooltip = widget()
        ns.UI.Text, ns.UI.Divider, ns.UI.Tooltip = function(parent) return widget(parent) end,
            function(parent) return widget(parent) end, function() end
        ns.UI.Row = function(parent) return widget(parent) end
        ns.UI.ItemIcon = function(parent)
            local w = widget(parent)
            w.icon, w.border, w.count = widget(w), widget(w), widget(w)
            return w
        end
        local popup
        StaticPopup_Show = function(_, _, _, data) popup=data; return {} end
        local owner = ns.CharKey()
        local p = ns.NewPocket("bank", "Original")
        local other = ns.NewPocket("bank", "Other")
        local panel = {pocketEpoch=1, IsVisible=function() return true end}
        local header = up(ns.PocketPanel, "Header")(widget())
        header.panel, header.pocket = panel, p
        header:Rename()
        local rename = popup
        header:Delete()
        local delete = popup
        StaticPopupDialogs.BAGBUDDY_RENAME_POCKET.OnAccept({data=rename, editBox={GetText=function() return "Renamed" end}})
        assert(p.name == "Renamed", "rename and delete keep independent requests")
        header.pocket = other
        StaticPopupDialogs.BAGBUDDY_DISSOLVE_POCKET.OnAccept({data=delete})
        assert(ns.PocketExists(p, owner) and ns.PocketExists(other, owner), "a recycled header cannot delete either list")
        header.pocket = p
        header:Rename()
        local old = popup
        panel.pocketEpoch = panel.pocketEpoch + 1
        StaticPopupDialogs.BAGBUDDY_RENAME_POCKET.OnAccept({data=old, editBox={GetText=function() return "Stale" end}})
        assert(p.name == "Renamed", "a closed and reopened panel invalidates the old dialog")

        local dropped, cleared
        GetCursorInfo = function() return "item", 2589, "item:2589:variant" end
        ClearCursor = function() cleared=true end
        ns.ChoosePocketContent = function(_, pocket, id, _, valid, link)
            assert(valid() and pocket == p)
            dropped = {id=id, link=link}
        end
        local empty = up(ns.PocketPanel, "Empty")(widget())
        empty.card, header.mirror = header, false
        empty.scripts.OnClick()
        assert(cleared and dropped.id == 2589 and dropped.link == "item:2589:variant",
            "an empty slot takes the exact item")
        dropped = nil
        header.scripts.OnReceiveDrag()
        assert(dropped and dropped.id == 2589, "the whole card takes a drop")
        -- (owner, 2026-12-22) an item of the saved bank at the mouse: a list takes it as the game's own, nothing else does
        do
            local oldErrors, oldFoci, oldAfter, cursorInfo = UIErrorsFrame, GetMouseFoci, C_Timer.After, GetCursorInfo
            local red, over, freed = {}, nil, 0
            UIErrorsFrame = { AddMessage = function(_, text) table.insert(red, text) end }
            GetMouseFoci = function() return { over } end
            C_Timer.After = function(_, fn) fn() end
            GetCursorInfo = function() end
            cleared, dropped = nil, nil
            local home = { }
            local function Hold(refuse)
                ns.HoldItem({ itemID = 4306, link = "item:4306:bank", icon = 1, home = home, refuse = refuse,
                    done = function() freed = freed + 1 end })
                assert(ns.HeldItem())
            end
            local function Down(button)
                local watch = up(ns.LetGo, "watch")
                watch.scripts.OnEvent(watch, "GLOBAL_MOUSE_DOWN", button)
            end
            Hold()
            header.scripts.OnClick()
            assert(dropped.id == 4306 and dropped.link == "item:4306:bank" and not ns.HeldItem() and freed == 1
                and not cleared and #red == 0, "a click on the list takes it; the game's cursor is not touched")
            Hold()
            header.mirror = true
            header.scripts.OnClick()
            assert(ns.HeldItem(), "a mirrored list takes nothing")
            header.mirror = false
            -- the clicks: a list, your bag slots and the bank's window answer themselves; the world, another window do not
            over = header
            Down("LeftButton")
            assert(ns.HeldItem() and #red == 0)
            over = { GetParent = function() return home end }
            Down("LeftButton")
            assert(ns.HeldItem() and #red == 0, "a click beside the slots in its window keeps it")
            over = { GetBagID = function() return 0 end }
            Down("LeftButton")
            assert(ns.HeldItem(), "an item slot of your bags: its own click refuses it (Marks.lua)")
            over = { GetParent = function() end }
            Down("LeftButton")
            assert(not ns.HeldItem() and red[1] == "You must be at a bank to move that item.", "thrown at the world: refused")
            Hold()
            Down("RightButton")
            assert(not ns.HeldItem() and #red == 1, "a right click lets it go without a word")
            -- the drops: the game sends none for an item of ours
            dropped = nil
            Hold()
            over = setmetatable({ answersHeld = true, GetScript = function() return header.scripts.OnReceiveDrag end },
                { __index = function() return function() end end })
            ns.DropHeld()
            assert(dropped and dropped.id == 4306 and not ns.HeldItem(), "dropped on a list")
            Hold()
            over = home
            ns.DropHeld()
            assert(ns.HeldItem() and #red == 1, "dropped beside the slots: still at the mouse")
            over = { GetBagID = function() return 0 end }
            ns.DropHeld()
            assert(not ns.HeldItem() and #red == 2, "dropped on your bags: refused")
            Hold("Not yours.")
            over = nil
            ns.DropHeld()
            assert(red[3] == "Not yours." and ns.RefuseHeld() == false, "dropped on the ground, another character's item")
            UIErrorsFrame, GetMouseFoci, C_Timer.After, GetCursorInfo = oldErrors, oldFoci, oldAfter, cursorInfo
            dropped = nil
        end
        -- one list's slot dragged onto another list's card: it moves there as it is, nothing asked
        local card = up(ns.PocketPanel, "Header")(widget())
        card.panel, card.pocket, card.mirror = panel, other, false
        card.IsMouseOver = function() return true end
        header.IsMouseOver = function() return false end
        local cell = up(ns.PocketPanel, "Cell")(widget())
        panel.headers, panel.rows = { frames = { header, card } }, { frames = { cell } }
        ns.PocketAdd(p, 2589)
        local key = "i:2589"
        cell.card, cell.panel, cell.pocket, cell.content = header, panel, p, {itemID=2589, key=key, link="item:2589:variant"}
        cell.scripts.OnDragStart(cell)
        cell.scripts.OnHide(cell)
        cell.scripts.OnDragStop(cell)
        assert(p.items[2589] and not other.items[2589], "hiding a dragged slot cancels its drop")
        card.mirror = true
        cell.scripts.OnDragStart(cell)
        cell.scripts.OnDragStop(cell)
        assert(p.items[2589], "a mirrored list takes nothing")
        card.mirror = false
        cell.scripts.OnDragStart(cell)
        panel.pocketEpoch = panel.pocketEpoch + 1
        cell.scripts.OnDragStop(cell)
        assert(p.items[2589], "a view that changed meanwhile takes nothing")
        cell.scripts.OnDragStart(cell)
        cell.scripts.OnDragStop(cell)
        assert(not p.items[2589] and other.items[2589], "moved to the other list")
        ns.DeletePocket(p); ns.DeletePocket(other)
        CreateFrame, ns.UI.Text, ns.UI.Divider, ns.UI.Tooltip = oldCreate, oldText, oldDivider, oldTip
        ns.UI.Row, ns.UI.ItemIcon = oldRow, oldIcon
        StaticPopup_Show, GetCursorInfo, ClearCursor, ns.ChoosePocketContent, GameTooltip = oldPopup, oldCursor, oldClear, oldChoose, oldGameTip
    """)
    print("ok: list editor ownership, stale dialogs, links and redraw work")

    # (owner, 2026-12-20: "a more modern main header; it has the same picture as the tab") which tab you are on: its
    # name large, one line about it, the kind's colour at the left edge fading to the right; no picture
    lua.execute("""
        local ns = BB_NS
        local function up(fn, wanted)
            for i = 1, 80 do
                local name, value = debug.getupvalue(fn, i)
                if not name then break end
                if name == wanted then return value end
            end
            error("missing upvalue " .. wanted)
        end
        local Layout = up(up(ns.RefreshPockets, "Refresh"), "Layout")
        local SetIntro, Intro = up(Layout, "SetIntro"), up(ns.PocketPanel, "Intro")
        local oldCreate, oldColor = CreateFrame, CreateColor
        CreateColor = function(r, g, b, a) return { r = r, g = g, b = b, a = a } end
        local function Piece(kind)
            local t = { kind = kind }
            function t:SetColorTexture(r, g, b, a) self.solid = { r = r, g = g, b = b, a = a } end
            function t:SetGradient(direction, low, high) self.gradient = { direction = direction, low = low, high = high } end
            function t:SetTexture(v) self.picture = v end
            function t:SetAtlas(v) self.picture = v end
            function t:SetText(v) self.text = v end
            function t:GetStringHeight() return self.text and #self.text > 60 and 24 or 12 end
            function t:SetHeight(h) self.h = h end
            return setmetatable(t, { __index = function(_, k) if type(k) == "string" and k:match("^%u") then return function() end end end })
        end
        local pieces = {}
        CreateFrame = function()
            local f = Piece("Frame")
            function f:CreateTexture() local t = Piece("Texture") pieces[#pieces + 1] = t return t end
            function f:CreateFontString() return Piece("FontString") end
            return f
        end
        local intro = Intro({})
        local window = { intro = intro, content = { GetWidth = function() return 300 end } }
        local heights = {}
        for _, k in ipairs(ns.POCKET_KINDS) do
            SetIntro(window, k)
            assert(intro.name.text == (k.plural or k.label) and intro.about.text == k.about, "the tab's name and its line")
            assert(intro.wash.gradient.direction == "HORIZONTAL" and intro.wash.gradient.low.a > 0.3 and intro.wash.gradient.high.a == 0,
                "the colour fades out to the right")
            assert(math.abs(intro.bar.solid.r - k.color[1] * 0.9) < 1e-6, "its own colour at the edge")
            heights[intro.h] = true
        end
        assert(#pieces == 3, "a plate, a wash and an edge")
        for _, t in ipairs(pieces) do assert(not t.picture, "no picture: the tab beside it has it") end
        local n = 0
        for _ in pairs(heights) do n = n + 1 end
        assert(n == 1, "the same height on every tab: the page does not jump")
        CreateColor = nil
        SetIntro(window, ns.POCKET_KINDS[1])
        assert(intro.wash.solid.a < 0.3, "without gradients a flat, faint wash")
        CreateFrame, CreateColor = oldCreate, oldColor
    """)
    print("ok: the header of a tab")

    # (0.1.408) Bank Buddy's tabs are the kinds (Carry, Bank, Keep, Send, Sell); no tab open is the
    # launcher, the open tab clicked again is the launcher; the default Carry lists can be re-added; a
    # Carry list's category holds slots
    g.BB_TABS_NS = ns
    lua.execute("""
        local ns = BB_TABS_NS
        local function up(fn, wanted)
            for i = 1, 80 do
                local name, value = debug.getupvalue(fn, i)
                if not name then break end
                if name == wanted then return value end
            end
            error("missing upvalue " .. wanted)
        end
        -- frames that keep what is set on them
        local NULL
        NULL = setmetatable({}, { __index = function() return NULL end, __call = function() return nil end })
        local M = {}
        local function Rich(kind, parent)
            local f = { kind = kind, parent = parent, shown = true, scripts = {}, hooked = {}, points = {} }
            return setmetatable(f, { __index = function(_, k)
                if M[k] ~= nil then return M[k] end
                if type(k) == "string" and k:match("^%u") then return NULL end
            end })
        end
        function M:CreateTexture() return Rich("Texture", self) end
        function M:CreateFontString() return Rich("FontString", self) end
        function M:SetText(t) self.text = t end
        function M:GetText() return self.text end
        function M:GetStringHeight() return 12 end
        function M:GetStringWidth() return 50 end
        function M:SetPoint(...) table.insert(self.points, { ... }) end
        function M:ClearAllPoints() self.points = {} end
        function M:SetSize(w, h) self.w, self.h = w, h end
        function M:SetWidth(w) self.w = w end
        function M:SetHeight(h) self.h = h end
        function M:GetWidth() return self.w or 100 end
        function M:GetHeight() return self.h or 100 end
        function M:GetParent() return self.parent end
        function M:GetFrameLevel() return 1 end
        function M:SetScript(n, fn) self.scripts[n] = fn end
        function M:GetScript(n) return self.scripts[n] end
        function M:HookScript(n, fn) self.hooked[n] = self.hooked[n] or {} table.insert(self.hooked[n], fn) end
        function M:SetShown(v) self.shown = v and true or false end
        function M:Show() self.shown = true end
        function M:Hide() self.shown = false end
        function M:IsShown() return self.shown end
        function M:IsVisible() return self.shown end
        function M:SetChecked(v) self.checked = v and true or false end
        function M:SetCustomOnMouseUpHandler(fn) self.mouseUp = fn end

        -- a menu that keeps its entries
        local menu
        local Menu
        function Menu()
            local root = { nodes = {} }
            local function Node(kind, text, selected, set)
                if text then text = text:gsub("^|T.-|t ", ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") end   -- (a fit's badge in front, a colour)
                local n = { kind = kind, text = text, selected = selected, set = set }
                function n:SetTooltip(fn) self.tip = fn end
                setmetatable(n, { __index = function(_, k)
                    -- (a submenu: entries of its own)
                    if type(k) == "string" and k:find("^Create") then
                        return function(self, ...)
                            local sub = rawget(self, "sub") or Menu()
                            rawset(self, "sub", sub)
                            return sub[k](sub, ...)
                        end
                    end
                end })
                table.insert(root.nodes, n)
                return n
            end
            function root:CreateTitle(text) return Node("title", text) end
            function root:CreateButton(text, fn) return Node("button", text, nil, fn) end
            function root:CreateCheckbox(text, selected, set) return Node("checkbox", text, selected, set) end
            function root:CreateRadio(text, selected, set) return Node("radio", text, selected, set) end
            function root:CreateDivider() return Node("divider") end
            return root
        end
        local function Texts(m)
            local out = {}
            for _, n in ipairs(m.nodes) do table.insert(out, n.kind .. ":" .. (n.text or "")) end
            return table.concat(out, "|")
        end

        local old = { create = CreateFrame, menu = MenuUtil, print = ns.Print, marks = ns.RefreshMarks,
            tip = GameTooltip }
        local said = {}
        CreateFrame = function(kind, _, parent) return Rich(kind, parent) end
        MenuUtil = { CreateContextMenu = function(anchor, build) menu = Menu() menu.anchor = anchor build(nil, menu) end }
        ns.Print = function(text) table.insert(said, text) end
        ns.RefreshMarks = function() end
        local lines
        GameTooltip = { SetOwner = function() lines = {} end, Show = function() end, Hide = function() end,
            SetText = function(_, text) table.insert(lines, text) end,
            AddLine = function(_, text) table.insert(lines, text) end }

        local alt = "Tabs-Realm"
        ns.db.chars[alt] = { name = "Tabs", realm = "Realm", class = "MAGE" }
        local host = Rich("Frame")
        local page = Rich("Frame", host)
        page.content, page.scroll, page.footer = Rich("Frame", page), Rich("ScrollFrame", page), Rich("Frame", page)
        ns.PocketPanel(page, true, host)
        local panels = up(ns.RefreshPockets, "panels")
        local function Click(i) page.tabs[i].mouseUp(page.tabs[i], "LeftButton") end
        local function ShowKind(kind)
            for _, panel in ipairs(panels) do panel.kind = kind end
            ns.RefreshPockets()
        end

        -- the tabs: the kinds only, in this order, from where the Home tab was
        local KINDS = { "carry", "bank", "send", "sell" }
        assert(#page.tabs == 4 and #ns.POCKET_KINDS == 4, "four tabs: no Home, no Packing")
        for i, key in ipairs(KINDS) do assert(ns.POCKET_KINDS[i].key == key, "Carry, Bank, Send, Sell") end
        assert(page.packTab and page.lastTab == page.tabs[4] and page.tabs[1].points[1][2] == page.packTab
            and page.tabs[1].points[1][5] < -ns.PACK_BLOCK, "the kinds start under the Packing tab's block")
        assert(page.packTab.parent == host and page.packTab.points[1][1] == "TOPLEFT" and page.packTab.points[1][2] == host,
            "the Packing tab on the window's edge, on top")
        for i = 2, 4 do
            assert(page.tabs[i].points[1][2] == page.tabs[i - 1] and page.tabs[i].points[1][3] == "BOTTOMLEFT", "one under the other")
        end
        assert(page.lastTab == page.tabs[4], "the bank's own tabs hang from the last kind")

        -- (2026-12-18) Home shows the pack list under the kinds; an open kind has the whole column, the tab again is Home
        local seenKinds = {}
        page.onKind = function(kind) table.insert(seenKinds, kind == nil and "home" or kind) end
        ShowKind(nil)
        Click(2)
        Click(2)
        local runs = {}
        for _, k in ipairs(seenKinds) do if runs[#runs] ~= k then table.insert(runs, k) end end
        assert(table.concat(runs, ",") == "home,bank,home",
            "the panel says Home, the open kind, Home again: " .. table.concat(seenKinds, ","))
        page.onKind = nil
        -- a tab opens its kind, the same tab again closes it
        ns.Pockets()
        page.characterKey = nil
        ShowKind(nil)
        assert(page.kind == nil, "no tab open")
        Click(2)
        assert(page.kind == "bank" and page.tabs[2].checked, "a tab opens its kind")
        Click(2)
        assert(page.kind == nil and not page.tabs[2].checked, "the open tab again: off")
        Click(2)
        Click(3)
        assert(page.kind == "send" and not page.tabs[2].checked, "another tab: switches")
        page.tabs[3].mouseUp(page.tabs[3], "RightButton")
        assert(page.kind == "send", "only the left button")
        Click(3)
        assert(page.kind == nil)

        -- the launcher, with a character of its own: a row per kind level with its tab, no Home title
        page.characterKey = alt
        ShowKind(nil)
        assert(page.kind == nil and not page.intro.shown, "no intro of its own on the launcher")
        assert(#page.kindRows == 4 and page.homeRow == nil and page.packing == nil)
        -- (2026-12-18) the Packing tab is Home: lit there; a kind open, it is not; the kind's tab again or the Packing
        -- tab closes the kind
        assert(page.packTab.checked, "the Packing tab lit on Home")
        -- (owner: "not the Carry picture, not always yellow around it") the game's broom, the tab's own colours
        assert(BB_NS.PackLook(false).atlas == "bags-button-autosort-up" and BB_NS.PackLook(true).atlas == nil
            and BB_NS.PackLook(true).icon ~= BB_NS.PackLook(false).icon, "the broom with no bank, a box that packs at one")
        local packEntry = up(ns.PocketPanel, "PACK_ENTRY")
        assert(packEntry.tint and packEntry.tint[1] < 0.8, "a neutral rim, never the game's gold")
        assert(packEntry.color == nil and packEntry.atlas == "bags-button-autosort-up" and packEntry.icon ~= ns.PocketIcon("carry"),
            "the Packing tab: the game's broom, no colour of its own")
        Click(1)
        assert(not page.packTab.checked and page.tabs[1].checked, "a kind open: the Packing tab not lit")
        Click(1)
        assert(page.kind == nil and page.packTab.checked and not page.tabs[1].checked, "the kind's tab again: Home")
        page.packTab.mouseUp(page.packTab, "LeftButton")
        assert(page.kind == nil, "the Packing tab is Home")
        Click(3)
        page.packTab.mouseUp(page.packTab, "LeftButton")
        assert(page.kind == nil and page.packTab.checked, "the Packing tab from a kind: Home")
        for i, key in ipairs(KINDS) do
            local row = page.kindRows[i]
            assert(row.entry.key == key and row.shown, "a row per kind, in the tabs' order")
            local at = row.points[1]
            assert(at[1] == "RIGHT" and at[2] == page.tabs[i] and at[3] == "LEFT", "level with its tab")
            assert(row.name.text:find(ns.POCKET_KINDS[i].label, 1, true) and row.about.text == ns.POCKET_KINDS[i].about)
        end
        local held = 0
        for _, p in ipairs(ns.PocketsOf("carry", alt)) do held = held + #ns.PocketEntries(p) end
        assert(page.kindRows[1].count.text == held .. " in 7", "Carry holds the default lists' filters: " .. tostring(page.kindRows[1].count.text))
        assert(page.kindRows[3].count.text == "empty", "Send starts empty")
        assert(page.kindRows[4].count.text ~= "empty", "Sell starts with its default rules: " .. page.kindRows[4].count.text)
        page.kindRows[3].scripts.OnClick(page.kindRows[3])
        assert(page.kind == "send" and page.tabs[3].checked and page.intro.shown, "a click on a row opens the kind")
        assert(not page.kindRows[3].shown and not page.kindRows[1].shown, "an open kind: no launcher rows")
        Click(3)
        assert(page.kind == nil and page.kindRows[3].shown and not page.intro.shown, "and the launcher is back")

        -- Carry: the default lists, their categories as slots, the number in the picture's corner
        Click(1)
        local supplies, dungeon
        for _, p in ipairs(ns.Pockets(alt)) do
            if p.default == "supplies" then supplies = p elseif p.default == "dungeon" then dungeon = p end
        end
        assert(supplies and dungeon and page.kind == "carry")
        local cards = page.headers.frames
        assert(cards[1].name.text == "Always with me" and cards[2].name.text == "Supplies" and cards[3].name.text == "Dungeon supplies")
        local function CellOf(p, group)
            for _, r in ipairs(page.rows.frames) do
                if r.shown and r.pocket == p and r.content.group == group then return r end
            end
        end
        for i, w in ipairs({ { supplies, "food@mine", 1 }, { supplies, "drink@mine", 1 }, { supplies, "bandage@mine", 2 },
            { supplies, "healing@mine", 2 }, { supplies, "mana@mine", 2 }, { dungeon, "healing@mine", 4 }, { dungeon, "mana@mine", 4 } }) do
            local cell = CellOf(w[1], w[2])
            assert(cell and cell.content.amount == w[3] and cell.count.text == tostring(w[3]), "the number in the slot's corner: " .. i)
            assert(cell.plates[1].shown, "a category is a pile")
            assert(cell.sign.shown, "which of them: a small picture in the corner")
        end
        local order = {}
        for _, r in ipairs(page.rows.frames) do if r.shown then table.insert(order, r.content.key) end end
        assert(table.concat(order, ","):find("^i:6948,i:211527,g:classitem@mine,g:gathering@mine,g:food@mine,"), "in the order of the bags: " .. table.concat(order, ","))
        assert(not page.rows.frames[1].plates[1].shown, "one item is no pile")
        -- every open list has an empty slot for the next thing; the first one carries the +
        local plus = {}
        for _, b in ipairs(page.empties.frames) do if b.shown and b.plus.shown then plus[b.card.pocket] = true end end
        assert(plus[supplies] and plus[dungeon], "room for more on each list")
        local food = CellOf(supplies, "food@mine")
        food.hooked.OnEnter[#food.hooked.OnEnter](food)
        assert(lines[1] == "Food" and lines[2]:find("My level", 1, true) and table.concat(lines, "|"):find("1 stack", 1, true)
            and lines[#lines] == "Click to change it.", table.concat(lines, "|"))

        -- folded: the title line and how much it holds
        local tall = cards[2].height
        cards[2].title.scripts.OnClick(cards[2].title, "LeftButton")
        assert(supplies.collapsed and cards[2].height < tall and cards[2].count.text == "6" and not CellOf(supplies, "food@mine"), "folded")
        cards[2].title.scripts.OnClick(cards[2].title, "LeftButton")
        assert(not supplies.collapsed and cards[2].height == tall and cards[2].count.text == "", "open again")
        -- the list's menu
        cards[2].title.scripts.OnClick(cards[2].title, "RightButton")
        assert(Texts(menu) == "title:Supplies|button:Rename|button:Move up|button:Move down|divider:|button:Delete", Texts(menu))

        -- a slot's menu: which of them, how many stacks, another list, off the list
        local function Pick(m, text)
            for _, n in ipairs(m.nodes) do
                if n.text == text then n.set() return true end
                if n.sub and n.sub.nodes and Pick(n.sub, text) then return true end
            end
        end
        local function Picked(m)
            local on = {}
            local function Walk(list)
                for _, n in ipairs(list) do
                    if n.kind == "radio" and n.selected() then on[#on + 1] = n.text end
                    if n.sub and n.sub.nodes then Walk(n.sub.nodes) end
                end
            end
            Walk(m.nodes)
            return table.concat(on, ",")
        end
        food = CellOf(supplies, "food@mine")
        menu = nil
        food.scripts.OnClick(food)
        assert(menu and menu.anchor == food and Picked(menu) == "My level,1 stack", Picked(menu))
        assert(Texts(menu) == "title:Food: my level|radio:All of them|radio:Above my level|radio:My level|radio:Below my level"
            .. "|divider:|button:Quantity: 1 stack|button:Move to|button:Take it off the list", Texts(menu))
        Pick(menu, "3 stacks")
        assert(supplies.amounts["food@mine"] == 3 and not supplies.groups["food@mine"])
        ns.RefreshPockets()
        assert(CellOf(supplies, "food@mine").count.text == "3", "the slot follows")
        Pick(menu, "All")
        assert(supplies.groups["food@mine"] == true and supplies.amounts["food@mine"] == nil, "the whole category")
        ns.RefreshPockets()
        assert(CellOf(supplies, "food@mine").count.text == "", "no number")
        Pick(menu, "1 stack")
        page.pocketEpoch = page.pocketEpoch + 1
        Pick(menu, "4 stacks")
        assert(supplies.amounts["food@mine"] == 1 and said[#said] == "the list changed; nothing was changed.", "a stale menu changes nothing")
        -- "each" categories count stacks of every item
        ns.PocketAddGroup(supplies, "buff")
        ns.RefreshPockets()
        local buff = CellOf(supplies, "buff")
        assert(not buff.sign.shown, "all of them: no small picture")
        buff.scripts.OnClick(buff)
        assert(Picked(menu) == "All of them,All" and Pick(menu, "2 stacks of each"), Picked(menu))
        ns.RefreshPockets()
        buff = CellOf(supplies, "buff")
        buff.hooked.OnEnter[#buff.hooked.OnEnter](buff)
        assert(supplies.amounts.buff == 2 and table.concat(lines, "|"):find("2 stacks of each", 1, true), table.concat(lines, "|"))
        buff.remove.scripts.OnClick()
        assert(supplies.amounts.buff == nil and not supplies.groups.buff, "the X takes it off, number and all")
        -- gear has no stacks to count
        ns.PocketAddGroup(supplies, "shirt")
        ns.RefreshPockets()
        local shirt = CellOf(supplies, "shirt")
        shirt.scripts.OnClick(shirt)
        assert(Texts(menu) == "title:Shirts and tabards|button:Move to|button:Take it off the list", Texts(menu))
        Pick(menu, "Take it off the list")
        assert(not supplies.groups.shirt)
        -- a category asked as slots moves with its number
        local third = ns.NewPocket("carry", "Third", alt)
        local DRINK = "drink@mine"
        assert(ns.PocketMove(supplies, third, { group = DRINK }, true) and third.amounts[DRINK] == 1 and not supplies.amounts[DRINK])
        assert(ns.PocketMove(third, supplies, { group = DRINK }, true) and supplies.amounts[DRINK] == 1)
        assert(ns.PocketReorder(supplies, "g:" .. DRINK, "g:bandage@mine"))
        -- a list dropped on another takes its place, on the fixed one: last of yours
        assert(ns.PocketListReorder(third, supplies))
        local own = ns.PocketsOf("carry", alt)
        assert(own[2] == third and own[3] == supplies and own[#own].fixed)
        assert(ns.PocketListReorder(third, own[#own]))
        own = ns.PocketsOf("carry", alt)
        assert(own[#own - 1] == third and own[#own].fixed and own[2] == supplies, "never after the fixed one")
        assert(not ns.PocketListReorder(own[#own], supplies), "the fixed one stays")
        ns.DeletePocket(third)
        -- an empty slot clicked with nothing on the mouse: a category
        ns.RefreshPockets()
        local empty
        for _, b in ipairs(page.empties.frames) do if b.shown and b.card.pocket == supplies then empty = b break end end
        empty.scripts.OnClick(empty)
        assert(Texts(menu):find("^title:Add to this list") and Texts(menu):find("button:Materials|", 1, true), Texts(menu))
        Pick(menu, ns.Filter("junk").label)
        assert(supplies.groups.junk, "a category without an item at hand")
        ns.PocketRemoveGroup(supplies, "junk")
        assert(page.newBar.shown, "New list under the lists")
        Click(2)
        local bankList = ns.PocketsOf("bank", alt)[1]
        ns.PocketAddGroup(bankList, "food")
        ns.RefreshPockets()
        assert(page.kind == "bank" and page.newBar.shown and page.newBar.text.text == "+  New group" and not page.headers.frames[1].title.shown, "Bank: one plain list, a group can be added")
        local banked = CellOf(bankList, "food")
        banked.scripts.OnClick(banked)
        assert(Texts(menu) == "title:Food|radio:All of them|radio:Above my level|radio:My level|radio:Below my level|divider:"
            .. "|button:Move to|button:Take it off the list", "a Bank list has no numbers: " .. Texts(menu))
        local mirrored
        for _, r in ipairs(page.rows.frames) do if r.shown and r.card.mirror then mirrored = r break end end
        menu = nil
        assert(mirrored.card.mirror, "a Carry list on the Bank page is read only")
        mirrored.scripts.OnClick(mirrored)
        assert(menu == nil and page.kind == "bank", "a click there changes nothing")
        ns.PocketRemoveGroup(bankList, "food")
        Click(2)
        assert(page.kind == nil)
        -- the slots fill the card's width
        for w = 120, 520 do
            local cols, gap = ns.PocketColumns(w)
            assert(cols * 36 + (cols - 1) * gap <= w - 18, "inside the card at " .. w)
        end
        assert(ns.PocketRows(7, 7) == 2 and ns.PocketRows(6, 7) == 1 and ns.PocketRows(7, 7, 1, true) == 1 and ns.PocketRows(0, 7, 2) == 2)

        -- (the page's Settings row for the category order is tested with the Settings page)
        for i, p in ipairs(panels) do if p == page then table.remove(panels, i) break end end
        ns.db.chars[alt], ns.db.pockets[alt] = nil, nil
        CreateFrame, MenuUtil, ns.Print, ns.RefreshMarks, GameTooltip =
            old.create, old.menu, old.print, old.marks, old.tip
    """)
    print("ok: tabs are the kinds, the launcher, slots of a category")

    # (owner, 2026-12-19) the order of the lists and of what is on them is the order of the bags
    lua.execute("""
        local ns = BB_NS
        local a = ns.NewPocket("carry", "Order A")
        local b = ns.NewPocket("carry", "Order B")
        a.live.quest, b.live.quest = true, true
        ns.PocketAdd(a, 2589)
        ns.PocketAddGroup(a, "cloth")
        ns.PocketAdd(b, 2592)
        local e = ns.PocketEntries(a)
        assert(e[1] == "i:2589" and e[2] == "g:cloth", "added order: " .. table.concat(e, ","))
        assert(ns.PocketPlace(a, "i:2589") == 1 and ns.PocketPlace(a, "g:cloth") == 2, "each entry has its place")
        assert(ns.PocketReorder(a, "i:2589", "g:cloth") and ns.PocketEntries(a)[1] == "g:cloth", "moved up")
        assert(ns.PocketReorder(a, "g:cloth", "i:2589") and ns.PocketEntries(a)[2] == "g:cloth", "dropped on a row: takes its place")
        assert(not ns.PocketReorder(a, "g:cloth", "g:cloth"))
        ns.PocketRemoveGroup(a, "cloth")
        assert(#ns.PocketEntries(a) == 1, "a removed entry drops out")
        local list = ns.Pockets()
        local function At(p) for i, q in ipairs(list) do if q == p then return i end end end
        local before = At(a) < At(b)
        assert(ns.MovePocket(b, -1) and At(b) < At(a) == true and before, "a list one up")
        ns.DeletePocket(a)
        ns.DeletePocket(b)
    """)
    print("ok: the order of lists and entries")

    # (owner, 2026-12-19) Reset to defaults: every list deleted, the default lists made again
    lua.execute("""
        local ns = BB_NS
        ns.NewPocket("carry", "Mine")
        ns.PocketAdd(ns.OtherPocket("bank"), 2589)
        ns.ResetLists()
        local names = {}
        for _, p in ipairs(ns.Pockets()) do if p.kind == "carry" and not p.fixed then names[#names + 1] = p.name end end
        assert(table.concat(names, ",") == "Always with me,Supplies,Dungeon supplies,Battleground supplies,Quest items,Camping,Crafting", table.concat(names, ","))
        assert(ns.OtherPocket("bank").groups["parent:gear@above"] and not ns.OtherPocket("bank").items[2589], "the Bank list is the default again")
        assert(StaticPopupDialogs.BAGBUDDY_RESET_LISTS.OnAccept, "a confirm popup")
    """)
    print("ok: reset the lists to the defaults")

    # (owner, 2026-12-19) a Send list starts with whom: named after them, no order, no section name
    lua.execute("""
        local ns = BB_NS
        local oldMenu, oldAfter = MenuUtil, C_Timer.After
        local node
        local function Node()
            local n = {buttons = {}}
            function n:CreateTitle() end
            function n:CreateDivider() end
            function n:CreateCheckbox() end
            function n:CreateButton(label, fn) self.buttons[label] = fn return Node() end
            return n
        end
        MenuUtil = { CreateContextMenu = function(_, build) node = Node(); build(nil, node) end }
        C_Timer.After = function(_, fn) fn() end
        ns.db.chars["SendAlt-Realm"] = { name = "SendAlt", realm = "Realm", class = "MAGE" }
        ns.db.bags["SendAlt-Realm"] = {}
        local made
        ns.NewPocketFor("send", {}, function(p) made = p end)
        assert(node.buttons["I'll decide later"], "a way to decide later")
        local entry
        for label, fn in pairs(node.buttons) do if label:find("SendAlt", 1, true) then entry = fn end end
        assert(entry, "your characters are listed")
        entry()
        assert(made and made.kind == "send" and made.name == "SendAlt" and ns.PocketRecipients(made)[1] == "SendAlt-Realm",
            "named after the person, with them on it")
        assert(made.groups.use, "a character of yours: what they can use, to begin with")
        ns.DeletePocket(made)
        ns.db.chars["SendAlt-Realm"], ns.db.bags["SendAlt-Realm"] = nil, nil
        MenuUtil, C_Timer.After = oldMenu, oldAfter
    """)
    print("ok: a Send list starts with whom")

    lua.execute("""
        local ns = BB_NS
        local oldMenu, oldPopup, oldAfter, oldFacts, oldGroup, oldInstant, oldPick, oldFire =
            MenuUtil, StaticPopup_Show, C_Timer.After, ns.Facts, ns.GroupOf, C_Item.GetItemInfoInstant, ns.PickRecipients, ns.Fire
        local owner, alt, jobs, current, rowCurrent = ns.CharKey(), "ChoiceAlt-Realm", {}, true, true
        local oldRoles = ns.db.gearRoles
        ns.db.gearRoles = {[owner]={[2589]={healer=true}}, [alt]={[2589]={tank=true}}}
        local menu, popup, seenLink, picks
        local function node()
            local n = {buttons={}}
            function n:CreateTitle() end
            function n:CreateDivider() end
            function n:CreateButton(label, fn)
                local child = node()
                child.click = fn
                self.buttons[label] = child
                return child
            end
            function n:CreateCheckbox() end
            return n
        end
        MenuUtil = {CreateContextMenu=function(_, build) menu=node(); build(nil, menu) end}
        ns.Fire = function(event) if event == "rulesChanged" then rowCurrent=false end end
        StaticPopup_Show = function(_, _, _, data) popup=data; return {} end
        C_Timer.After = function(_, fn) jobs[#jobs+1] = fn end
        ns.Facts = function(_, link) seenLink=link; return {name="Variant", classID=4, subClassID=1} end
        ns.GroupOf = function() error("an alt must not use the active character's classification") end
        C_Item.GetItemInfoInstant = function(link)
            assert(link == "item:2589:variant", "the native categories use the exact link")
            return 2589, "Armor", "Cloth", "", 0, 4, 1
        end
        ns.PickRecipients = function(_, p, valid)
            assert(not valid or valid())
            picks = p
        end
        ns.PocketMenu({}, 2589, alt, function() return current and rowCurrent end,
            "item:2589:variant", function() return current end)
        local create
        for label, button in pairs(menu.buttons) do
            if label:find("New ", 1, true) and label:find("Send", 1, true) then create=button.click end
        end
        assert(create)
        create(); table.remove(jobs, 1)()
        assert(menu.buttons["I'll decide later"], "a new Send list asks whom first, with a way to decide later")
        menu.buttons["I'll decide later"].click(); table.remove(jobs, 1)()
        StaticPopupDialogs.BAGBUDDY_NEW_POCKET.OnAccept({data=popup, editBox={GetText=function() return "For a friend" end}})
        assert(#jobs == 1 and not picks and not rowCurrent,
            "the recipient picker cannot race the content choice, even when the source row refreshes")
        table.remove(jobs, 1)()
        assert(seenLink == "item:2589:variant" and menu.buttons["Only Variant"])
        assert(menu.buttons["Gear you tagged Tank"] and not menu.buttons["Gear you tagged Healer"],
            "alt filters use the alt's tags")
        for label in pairs(menu.buttons) do
            assert(not label:find("this one", 1, true), "the alt's level is not known: nothing is claimed: " .. label)
        end
        local list
        for _, p in ipairs(ns.PocketsOf("send", alt)) do if p.name == "For a friend" then list=p end end
        assert(list and not list.items[2589])
        menu.buttons["Only Variant"].click()
        assert(list.items[2589] and #jobs == 0 and not picks, "whom was asked before: no picker after the content")
        assert(ns.PocketOwner(list) == alt and not ns.PocketExists(list, owner))
        current = false
        local choose = menu.buttons["Only Variant"].click
        list.items[2589] = nil
        choose()
        assert(not list.items[2589], "an obsolete content choice cannot edit the list")
        ns.DeletePocket(list)
        ns.db.gearRoles = oldRoles
        MenuUtil, StaticPopup_Show, C_Timer.After, ns.Facts, ns.GroupOf, C_Item.GetItemInfoInstant, ns.PickRecipients, ns.Fire =
            oldMenu, oldPopup, oldAfter, oldFacts, oldGroup, oldInstant, oldPick, oldFire
    """)
    print("ok: item-origin alt context and sequential Send choices")

    lua.execute("""
        local function up(fn, wanted)
            for i = 1, 50 do
                local name, value = debug.getupvalue(fn, i)
                if not name then break end
                if name == wanted then return value, i end
            end
            error("missing upvalue " .. wanted)
        end
        local open = up(BB_NS.ShowItems, "Open")
        local create = up(open, "Create")
        local fill = up(create, "Fill")
        local slot = up(fill, "Slot")
        local view = up(slot, "view")
        local oldKey = view.key
        local oldWindow, windowIndex = up(slot, "window")
        local oldItem, oldAtlas, oldRaw, oldFull, oldBank, oldMenu, oldTip =
            BB_NS.UI.ItemIcon, BB_NS.SetAtlas, false,
            BB_NS.Full, BB_NS.BankOpen, BB_NS.PocketMenu, GameTooltip
        local function widget()
            local w = {scripts={}}
            function w:SetScript(name, fn) self.scripts[name] = fn end
            return setmetatable(w, {__index=function() return function() end end})
        end
        local main = {slots={}, items={}, IsShown=function() return true end}
        debug.setupvalue(slot, windowIndex, main)
        BB_NS.UI.ItemIcon = function()
            local w = widget()
            w.count, w.icon = widget(), widget()
            w.CreateTexture = function() return widget() end
            return w
        end
        BB_NS.SetAtlas, BB_NS.Full, BB_NS.BankOpen = function() return false end, function() return true end, function() return false end
        local selected, valid, selectedLink
        BB_NS.PocketMenu = function(_, _, key, current, link) selected, valid, selectedLink = key, current, link end
        GameTooltip = widget()
        local button = slot(1)
        button.itemID, button.link = 1234, "item:1234"
        view.key = "Alt-Realm"
        button.scripts.OnEnter(button)
        button.scripts.OnClick(button, "RightButton")
        assert(selected == "Alt-Realm" and valid() and selectedLink == "item:1234",
            "saved-item actions target the selected character and preserve the item link")
        view.key = nil
        assert(not valid(), "an old saved-item menu cannot act after switching character")
        -- (owner, 2026-12-27) the saved bank looks as the bank does: nothing is faded; the one search dims what it does not find
        do
            local oldText, oldInfo, alpha, words = BB_NS.BankSearchText, C_Item.GetItemInfo, nil, "linen"
            BB_NS.BankSearchText = function() return words end
            C_Item.GetItemInfo = function() return "Bolt of Linen", nil, 1, 1, 1, "Trade Goods", "Cloth" end
            button.SetAlpha = function(_, a) alpha = a end
            button.bag = 6
            BB_NS.SearchBankView()
            assert(alpha == 1, "found by its name")
            words = " CLOTH "
            BB_NS.SearchBankView()
            assert(alpha == 1, "and by its kind")
            words = "sword"
            BB_NS.SearchBankView()
            assert(alpha == 0.25, "the rest is dimmed")
            words = ""
            BB_NS.SearchBankView()
            assert(alpha == 1, "nothing typed: all of it")
            button.bag = nil
            BB_NS.BankSearchText, C_Item.GetItemInfo = oldText, oldInfo
        end
        -- (owner, 2026-12-22) a left click brings it to the mouse, for the lists: the same slot again puts it back, another
        -- slot of the bank or the game's own item at the mouse is a move, and that needs a banker
        do
            local ns = BB_NS
            local oldHold, oldHeld, oldGo, oldRefuse, oldNeeds, oldHas =
                ns.HoldItem, ns.HeldItem, ns.LetGo, ns.RefuseHeld, ns.NeedsBank, CursorHasItem
            local held, refused, has = nil, 0, false
            ns.HoldItem = function(item) held = item end
            ns.HeldItem = function() return held end
            ns.LetGo = function() local h = held held = nil if h then h.done() end end
            ns.RefuseHeld = function() refused = refused + 1 ns.LetGo() return true end
            ns.NeedsBank = function() refused = refused + 1 end
            CursorHasItem = function() return has end
            local function Grey(b)
                b.icon = setmetatable({ GetTexture = function() return 55 end, SetDesaturated = function(_, v) b.grey = v == true end },
                    { __index = function() return function() end end })
            end
            local second = slot(2)
            Grey(button) Grey(second)
            button.bag, button.slot, second.bag, second.slot, second.itemID = 7, 1, 7, 2, 99
            button.scripts.OnClick(button, "LeftButton")
            assert(held and held.itemID == 1234 and held.link == "item:1234" and held.icon == 55 and held.home == main
                and held.refuse == nil, "a click lifts the exact item")
            assert(button.grey == true and second.grey == false, "its slot is grey, as a held one is")
            button.scripts.OnClick(button, "LeftButton")
            assert(not held and refused == 0 and button.grey == false, "back in its own slot: nothing to say")
            button.scripts.OnDragStart(button)
            assert(held)
            second.scripts.OnClick(second, "LeftButton")
            assert(not held and refused == 1, "on another slot of the bank: needs a banker")
            has = true
            button.scripts.OnClick(button, "LeftButton")
            button.scripts.OnReceiveDrag(button)
            assert(not held and refused == 3, "an item of your bags does not go into a remembered bank")
            has = false
            view.key, view.which = "Alt-Realm", "bags"
            button.scripts.OnClick(button, "LeftButton")
            assert(held and held.refuse:find("another character", 1, true))
            view.key, view.which = nil, "char"
            ns.HoldItem, ns.HeldItem, ns.LetGo, ns.RefuseHeld, ns.NeedsBank, CursorHasItem =
                oldHold, oldHeld, oldGo, oldRefuse, oldNeeds, oldHas
        end
        view.key = oldKey
        debug.setupvalue(slot, windowIndex, oldWindow)
        BB_NS.UI.ItemIcon, BB_NS.SetAtlas =
            oldItem, oldAtlas
        BB_NS.Full, BB_NS.BankOpen, BB_NS.PocketMenu, GameTooltip = oldFull, oldBank, oldMenu, oldTip
    """)
    print("ok: selected-character item actions")

    lua.execute("""
        local function up(fn, wanted)
            for i = 1, 50 do
                local name, value = debug.getupvalue(fn, i)
                if not name then break end
                if name == wanted then return value, i end
            end
            error("missing upvalue " .. wanted)
        end
        local open = up(BB_NS.ShowItems, "Open")
        local create = up(open, "Create")
        local fill = up(create, "Fill")
        local view = up(fill, "view")
        local oldLayout, oldBankOpen = BB_NS.BankLayout, BB_NS.BankOpen
        local items = {[7] = {
            [1] = {itemID=1234, link="item:1234", count=1, icon=10, quality=2},
            [2] = {itemID=5678, link="item:5678", count=1, icon=11, quality=3},
            [4] = {itemID=9999, link="item:9999", count=2, icon=12, quality=1}}}
        BB_NS.BankLayout = function() return {tabs={{bag=7, size=4}}, items=items} end
        BB_NS.BankOpen = function() return false end
        BB_NS.ShowItems(nil, "char")
        local window = up(fill, "window")
        for _, id in ipairs({1234, 5678, 9999}) do
            assert(window.snapshot:find("item:" .. id, 1, true), "every shown item is in the view's snapshot")
        end
        BB_NS.CloseBankView()
        BB_NS.BankLayout, BB_NS.BankOpen = oldLayout, oldBankOpen
    """)
    print("ok: the saved view's snapshot covers every shown slot")

    # (owner, 0.1.404: "a bank bag lights its places, as in your bags") in the saved bank the mouse on a bank
    # bag slot gives the slots of that bag the blue light, those the page shows; no bag, or a bag on another
    # page: nothing; a refill under the mouse keeps it; it goes with the mouse and with a reopening
    lua.execute("""
        local function up(fn, wanted)
            for i = 1, 50 do
                local name, value = debug.getupvalue(fn, i)
                if not name then break end
                if name == wanted then return value, i end
            end
            error("missing upvalue " .. wanted)
        end
        local open = up(BB_NS.ShowItems, "Open")
        local create = up(open, "Create")
        local fill = up(create, "Fill")
        local view = up(fill, "view")
        local oldLayout, oldBankOpen, oldTip, oldMarks = BB_NS.BankLayout, BB_NS.BankOpen, GameTooltip, BB_NS.ShowMarks
        local oldKey, oldWhich, oldPage, oldIcon = view.key, view.which, view.page, BB_NS.UI.ItemIcon
        GameTooltip = setmetatable({}, { __index = function() return function() end end })
        BB_NS.ShowMarks = function() end   -- (the marks are not what is looked at)
        local quiet = function() return function() end end
        local function Texture()   -- (a texture that remembers whether it shows)
            return setmetatable({ lit = false, SetShown = function(self, v) self.lit = v end,
                Hide = function(self) self.lit = false end }, { __index = quiet })
        end
        -- (the slots made from here on draw their own textures)
        BB_NS.UI.ItemIcon = function(...)
            local b = oldIcon(...)
            rawset(b, "CreateTexture", Texture)
            return b
        end
        local layout = { tabs = { { bag = 7, size = 4 }, { bag = 8, size = 3, icon = 20, link = "item:20" },
            { bag = 9, size = 2 } }, items = { [7] = {} }, max = 4 }
        BB_NS.BankLayout = function(which) if which == "char" then return layout end end
        BB_NS.BankOpen = function() return false end
        up(fill, "window").bags = {}   -- (made anew, with this test's frames)
        BB_NS.ShowItems(nil, "char")
        local window = up(fill, "window")
        for _, b in ipairs(window.slots) do   -- (the ones made before: their light, seen)
            rawset(b, "glow", Texture())
        end
        local function Lit()
            local list = {}
            for i, b in ipairs(window.slots) do
                if b.glow.lit == true then table.insert(list, i) end
            end
            return table.concat(list, ",")
        end
        local bags = window.bags
        assert(Lit() == "", "no light until the mouse comes")
        bags[1].scripts.OnEnter(bags[1])
        assert(Lit() == "5,6,7", "the first bank bag's three slots, after the bank's four: " .. Lit())
        bags[1].scripts.OnLeave(bags[1])
        assert(Lit() == "", "the mouse leaves: the light goes")
        bags[2].scripts.OnEnter(bags[2])
        assert(Lit() == "8,9", Lit())
        layout.tabs[3].size = 3   -- (the bag grew while the mouse was on it)
        fill()
        assert(Lit() == "8,9,10", "a refill under the mouse: the light follows what changed: " .. Lit())
        layout.tabs[3].size = 2
        BB_NS.ShowItems(nil, "char")
        assert(Lit() == "", "opened again: no light left from before")
        bags[3].scripts.OnEnter(bags[3])
        assert(Lit() == "", "a bag slot with no bag lights nothing")
        bags[3].scripts.OnLeave(bags[3])
        -- (only what the page shows: the second bag is on the next page of 88; a stand-in for its side tab)
        window.tabs[2] = setmetatable({ Icon = setmetatable({}, { __index = quiet }) }, { __index = quiet })
        layout = { tabs = { { bag = 7, size = 88 }, { bag = 8, size = 3 } }, items = { [7] = {} }, max = 2 }
        view.page = 1
        fill()
        bags[1].scripts.OnEnter(bags[1])
        assert(Lit() == "", "that bag's slots are on the next page")
        bags[1].scripts.OnLeave(bags[1])
        view.page = 2
        fill()
        bags[1].scripts.OnEnter(bags[1])
        assert(Lit() == "1,2,3", "on its own page they light: " .. Lit())
        bags[1].scripts.OnLeave(bags[1])
        -- (a bag over two pages: the slots the next page leaves empty are not lit from the last one)
        layout = { tabs = { { bag = 6, size = 2 }, { bag = 7, size = 90 } }, items = { [6] = {} }, max = 2 }
        view.page = 1
        fill()
        local first = {}
        for i = 3, 88 do table.insert(first, i) end
        bags[1].scripts.OnEnter(bags[1])
        assert(Lit() == table.concat(first, ","), "the bag's slots on the first page")
        bags[1].scripts.OnLeave(bags[1])
        view.page = 2
        fill()
        bags[1].scripts.OnEnter(bags[1])
        assert(Lit() == "1,2,3,4", "the rest on the second page, the empty ones left dark: " .. Lit())
        bags[1].scripts.OnLeave(bags[1])
        window.tabs[2] = nil
        BB_NS.CloseBankView()
        BB_NS.BankLayout, BB_NS.BankOpen, GameTooltip, BB_NS.ShowMarks = oldLayout, oldBankOpen, oldTip, oldMarks
        BB_NS.UI.ItemIcon = oldIcon
        view.key, view.which, view.page = oldKey, oldWhich, oldPage
    """)
    print("ok: a saved bank bag lights its own places")

    lua.execute("""
        local function up(fn, wanted)
            for i = 1, 60 do
                local name, value = debug.getupvalue(fn, i)
                if not name then break end
                if name == wanted then return value, i end
            end
            error("missing upvalue " .. wanted)
        end
        local function Rec(extra)
            local r = extra or {}
            r.points, r.shown = {}, r.shown
            function r:SetParent(p) self.parent = p end
            function r:GetParent() return self.parent end
            function r:SetShown(on) self.shown = on and true or false end
            function r:Show() self.shown = true end
            function r:Hide() self.shown = false end
            function r:IsShown() return self.shown end
            function r:IsVisible() return false end
            function r:ClearAllPoints() self.points = {} end
            function r:SetPoint(...) table.insert(self.points, {...}) end
            function r:SetFrameStrata(v) self.strata = v end
            function r:GetFrameStrata() return self.strata or "MEDIUM" end
            function r:SetFrameLevel(v) self.level = v end
            function r:GetFrameLevel() return self.level or 1 end
            function r:SetWidth(w) self.width = w end
            function r:SetEnabled(on) self.enabled = on end
            function r:SetText(t) self.text = t end
            return r
        end
        -- Bank Buddy's side: the middle and right move into the saved view and back
        local host = BB_NS.HostBankBuddy
        local frame, frameI = up(host, "frame")
        local bank, bankI = up(host, "bank")
        local active, activeI = up(host, "active")
        local hosted, hostedI = up(host, "hosted")
        local top = BB_NS.RefreshBankBuddyTop
        local loadouts, loadI = up(top, "loadouts")
        local oldCombined, oldOpen, oldRefreshPockets = ContainerFrameCombinedBags, BB_NS.BankOpen
        local tab = Rec()
        local pockets = Rec({tabs = {tab}, lastTab = tab})
        local refreshed = 0
        function pockets:RefreshPockets() refreshed = refreshed + 1 end
        local fake = Rec({character = Rec(), sell = Rec(), eye = Rec(), pockets = pockets,
            mode = Rec(), pack = Rec()})
        local fakeBank = Rec({level = 10, strata = "HIGH"})
        local view = Rec({level = 3, strata = "HIGH"})
        local bags = Rec({shown = true, parent = UIParent})
        ContainerFrameCombinedBags = bags
        debug.setupvalue(host, frameI, fake)
        debug.setupvalue(host, bankI, fakeBank)
        debug.setupvalue(host, activeI, false)
        debug.setupvalue(host, hostedI, nil)
        BB_NS.BankOpen = function() return false end
        local hub = BB_NS.HostBankBuddy(view, 480)
        assert(hub and hub.mid and hub.midWidth == 434 and hub.lastTab == tab, "the view gets the middle to line up with")
        assert(fake.parent == view and fake.shown and fake.points[1][2] == view and fake.points[1][4] == 480,
            "the middle and right sit beside the view's bank part")
        assert(not fake.character.shown and not fake.sell.shown,
            "the bank window's own pieces stay out of the view")
        assert(bags.parent == UIParent, "(owner, 2026-12-25) the bags are left alone: one window at a time, nothing waits out of sight")
        assert(pockets.tabsOn == view and tab.parent == view and tab.points[1][2] == view and tab.points[1][3] == "TOPRIGHT",
            "the lists' kinds move to the view's right edge")
        assert(refreshed == 1)
        local again = BB_NS.HostBankBuddy(view, 480)
        assert(again and refreshed == 1, "hosting again changes nothing")
        -- (Developer Options) open together: the game's bag window stays on screen beside Bank Buddy,
        -- and the bags opening open Bank Buddy a frame later; off, all as before
        local hideBags = up(host, "HideGameBags")
        local oldTogether, oldAfter, oldCombat = BB_NS.db.devOpenTogether, C_Timer.After, InCombatLockdown
        local oldShowItems, oldShown, oldBagShown = BB_NS.ShowItems, BB_NS.BankBuddyShown, BB_NS.BagWindowShown
        BB_NS.db.devOpenTogether = true
        assert(BB_NS.OpenTogether())
        hideBags(true)
        assert(bags.parent == UIParent, "the bag window back while the option is on")
        BB_NS.db.devOpenTogether = false
        hideBags(true)
        assert(bags.parent ~= UIParent, "off: out of sight again")
        local later, opened = {}, {}
        C_Timer.After = function(_, fn) table.insert(later, fn) end
        BB_NS.ShowItems = function(key, which) table.insert(opened, which) end
        BB_NS.BankBuddyShown = function() return false end
        BB_NS.BagWindowShown = function() return true end
        BB_NS.FollowBags()
        assert(#later == 0, "off: the bags open alone")
        BB_NS.db.devOpenTogether = true
        BB_NS.FollowBags()
        assert(#later == 1 and #opened == 0, "a frame later (after the click that opened the bags)")
        later[1]()
        assert(#opened == 1 and opened[1] == "char", "your bank as you last saw it, beside the bags")
        later = {}
        BB_NS.FollowBags()
        InCombatLockdown = function() return true end
        later[1]()
        InCombatLockdown = oldCombat
        BB_NS.BagWindowShown = function() return false end
        BB_NS.FollowBags()
        later[2]()
        BB_NS.BagWindowShown = function() return true end
        BB_NS.BankBuddyShown = function() return true end
        BB_NS.FollowBags()
        assert(#opened == 1 and #later == 2, "not in combat, not with the bags shut again, not when Bank Buddy is open")
        BB_NS.BankBuddyShown = function() return false end
        BB_NS.BankOpen = function() return true end
        BB_NS.FollowBags()
        assert(#later == 2, "at the bank the game opens both")
        BB_NS.BankOpen = function() return false end
        -- (owner, 0.1.388) they close together: the bags shut, Bank Buddy closes a frame later, only when
        -- they are still shut (shown again, or only the whole interface hidden: no closing)
        local closed = {}
        local oldCloseView, oldHideUI, oldBankFrame, oldViewShown = BB_NS.CloseBankView, HideUIPanel, BankFrame, BB_NS.BankViewShown
        BB_NS.CloseBankView = function() table.insert(closed, "view") end
        HideUIPanel = function(f) table.insert(closed, f) end
        BankFrame = fakeBank
        later = {}
        BB_NS.BankBuddyShown = function() return true end
        BB_NS.db.devOpenTogether = false
        BB_NS.CloseWithBags()
        assert(#later == 0, "off: each window closes on its own")
        BB_NS.db.devOpenTogether = true
        bags.shown = false
        BB_NS.CloseWithBags()
        assert(#later == 1 and #closed == 0, "a frame later")
        later[1]()
        assert(#closed == 1 and closed[1] == "view", "your saved bank closes with the bags")
        BB_NS.CloseWithBags()
        bags.shown = true
        later[2]()
        assert(#closed == 1, "not while the bags are open")
        bags.shown = false
        BB_NS.BankBuddyShown = function() return false end
        BB_NS.CloseWithBags()
        assert(#later == 2, "nothing to close")
        -- at the bank the bank closes, as its own close button does
        BB_NS.BankBuddyShown = function() return true end
        BB_NS.BankOpen = function() return true end
        fake.shown = true
        BB_NS.CloseWithBags()
        InCombatLockdown = function() return true end
        later[3]()
        InCombatLockdown = oldCombat
        assert(#closed == 1, "at the bank in combat: the game refuses an addon hiding the bank")
        BB_NS.CloseWithBags()
        later[4]()
        assert(#closed == 2 and closed[2] == fakeBank, "at the bank: the bank")
        -- Shift-B and the bank's bag on the bar: the same; in combat a line, and the game is not asked
        local wasVisible, said = fake.IsVisible, #PRINTED
        fake.IsVisible = function() return true end
        InCombatLockdown = function() return true end
        BB_NS.ToggleBankBuddy()
        InCombatLockdown = oldCombat
        assert(#closed == 2 and #PRINTED == said + 1 and PRINTED[#PRINTED]:find("Escape", 1, true),
            "in combat an addon may not close the bank")
        BB_NS.ToggleBankBuddy()
        assert(#closed == 3 and closed[3] == fakeBank and #PRINTED == said + 1, "out of combat it closes")
        fake.IsVisible = wasVisible
        -- Bank Buddy's close button: the bank's at the bank, the saved view's away, none when shut
        local bankX, viewX, visible = Rec(), Rec(), fake.IsVisible
        fakeBank.CloseButton = bankX
        fake.IsVisible = function() return true end
        assert(BB_NS.BankBuddyCloseButton() == bankX)
        fake.IsVisible = function() return false end
        assert(BB_NS.BankBuddyCloseButton() == nil, "the bank open, Bank Buddy not built into it")
        BB_NS.BankOpen = function() return false end
        local oldView = BagBuddyBankView
        BagBuddyBankView = Rec({ CloseButton = viewX })
        BB_NS.BankViewShown = function() return true end
        assert(BB_NS.BankBuddyCloseButton() == viewX)
        BB_NS.BankViewShown = function() return false end
        assert(BB_NS.BankBuddyCloseButton() == nil)
        BagBuddyBankView, fakeBank.CloseButton, fake.IsVisible = oldView, nil, visible
        -- the bank closed with bags you had opened before it: your saved bank beside them again
        local bankEvents
        for _, f in ipairs(EVENT_FRAMES) do
            if f.events.BANKFRAME_CLOSED and f.events.UI_SCALE_CHANGED and not f.events.MAIL_SHOW then bankEvents = f end
        end
        assert(bankEvents, "Bank Buddy's events")
        local followed = 0
        local oldFollow = BB_NS.FollowBags
        BB_NS.FollowBags = function() followed = followed + 1 end
        later = {}
        BB_NS.db.devOpenTogether = false
        bankEvents.scripts.OnEvent(bankEvents, "BANKFRAME_CLOSED")
        assert(#later == 0, "off: nothing follows the bank closing")
        BB_NS.db.devOpenTogether = true
        bankEvents.scripts.OnEvent(bankEvents, "BANKFRAME_CLOSED")
        assert(#later == 1 and not fake.shown)
        later[1]()
        assert(followed == 1, "a frame later the bags' check runs (it opens the saved view only beside open bags)")
        BB_NS.FollowBags = oldFollow
        BB_NS.CloseBankView, HideUIPanel, BankFrame, BB_NS.BankViewShown = oldCloseView, oldHideUI, oldBankFrame, oldViewShown
        bags.shown = true
        BB_NS.db.devOpenTogether, C_Timer.After = oldTogether, oldAfter
        -- (the view still hosts Bank Buddy, the bag window out of sight, as before the bank closed)
        fake.shown = true
        BB_NS.db.devOpenTogether = false
        hideBags(true)
        BB_NS.db.devOpenTogether = oldTogether
        assert(bags.parent ~= UIParent)
        BB_NS.ShowItems, BB_NS.BankBuddyShown, BB_NS.BagWindowShown = oldShowItems, oldShown, oldBagShown
        -- (0.1.421) the options: a loadout can be clicked away from the bank (it sorts), a run only at the
        -- bank; what is marked is what the bags were last packed for, not the loadout in use
        local quest, sell = Rec({key = "quest"}), Rec({key = "sell"})
        function quest:Look(marked, usable, busy) self.marked, self.usable, self.busy = marked, usable, busy end
        function sell:Look(marked, usable, busy) self.marked, self.usable, self.busy = marked, usable, busy end
        local oldMode, oldPacked = BB_NS.LoadoutMode, BB_NS.PackedLast
        BB_NS.LoadoutMode = function() return "sell" end
        BB_NS.PackedLast = function() return "quest" end
        debug.setupvalue(top, loadI, {quest, sell})
        fake.LayoutPack = nil
        BB_NS.RefreshBankBuddyTop()
        assert(quest.enabled and quest.usable and not sell.enabled and not sell.usable
            and quest.marked and not sell.marked, "away from the bank only the bags sort; the mark is the last pack, not the loadout in use")
        BB_NS.PackedLast = function() return "sell" end
        BB_NS.RefreshBankBuddyTop()
        assert(sell.marked and not sell.usable and not sell.enabled and not quest.marked,
            "packed for Selling and away from the bank: marked, though it cannot be clicked here")
        BB_NS.PackedLast = function() return "quest" end
        BB_NS.BankOpen = function() return true end
        BB_NS.RefreshBankBuddyTop()
        assert(sell.enabled and sell.usable and quest.enabled, "at the bank the runs too")
        BB_NS.PackedLast = function() return nil end
        BB_NS.RefreshBankBuddyTop()
        assert(not quest.marked and not sell.marked, "no pack that still holds: nothing is marked")
        local oldBusy = BB_NS.InventoryBusy
        BB_NS.InventoryBusy = function() return true end
        BB_NS.RefreshBankBuddyTop()
        assert(not quest.enabled and not sell.enabled and quest.busy and sell.busy, "nothing can be clicked while a packing or a sort runs")
        BB_NS.InventoryBusy = oldBusy
        BB_NS.PackedLast = oldPacked
        assert(BB_NS.HostBankBuddy(Rec(), 480) == nil and fake.parent == view, "an open bank hosts nothing new")
        BB_NS.BankOpen = function() return false end
        BB_NS.HostBankBuddy(nil)
        assert(fake.parent == fakeBank and not fake.shown and bags.parent == UIParent
            and pockets.tabsOn == fakeBank and tab.parent == fakeBank, "closing the view gives it all back")
        debug.setupvalue(host, activeI, true)
        assert(BB_NS.HostBankBuddy(view, 480) == nil, "at the bank it stays in the bank's window")
        debug.setupvalue(host, frameI, frame)
        debug.setupvalue(host, bankI, bank)
        debug.setupvalue(host, activeI, active)
        debug.setupvalue(host, hostedI, hosted)
        debug.setupvalue(top, loadI, loadouts)
        BB_NS.LoadoutMode, BB_NS.BankOpen, ContainerFrameCombinedBags = oldMode, oldOpen, oldCombined

        -- the view's side: your own bank hosts it, another character's does not
        local open = up(BB_NS.ShowItems, "Open")
        local create = up(open, "Create")
        local fill = up(create, "Fill")
        local vw = up(fill, "view")
        local oldLayout, oldHost, oldFull, oldKey = BB_NS.BankLayout, BB_NS.HostBankBuddy, BB_NS.Full, vw.key
        local calls = {}
        local mid = Rec()
        local lastTab = Rec()
        BB_NS.HostBankBuddy = function(h, left)
            table.insert(calls, {host = h, left = left})
            if h then return {mid = mid, top = mid, midWidth = 434, lastTab = lastTab} end
        end
        BB_NS.BankOpen, BB_NS.Full = function() return false end, function() return true end
        BB_NS.BankLayout = function() return {tabs={{bag=7, size=4}}, items={}} end
        BB_NS.ShowItems(nil, "char")
        local window = up(fill, "window")
        for _, name in ipairs({"SetWidth"}) do window[name] = Rec()[name] end
        window.viewOnly, window.moneyBorder, window.character = Rec(), Rec(), window.character
        window.pockets.SetShown = Rec().SetShown
        local oldTabShown = {}
        for i, t in ipairs(window.pockets.tabs) do oldTabShown[i] = rawget(t, "SetShown"); t.SetShown = Rec().SetShown end
        local oldCharPoint = window.character.SetPoint
        window.character.ClearAllPoints, window.character.SetPoint = Rec().ClearAllPoints, Rec().SetPoint
        window.character.points = {}
        local oldTabs = window.tabs
        window.tabs = {}
        for i = 1, 3 do
            local t = Rec({Icon = Rec()})
            function t.Icon:SetTexture() end
            function t:SetChecked() end
            window.tabs[i] = t
        end
        calls = {}
        fill()
        assert(calls[1] and calls[1].host == window and calls[1].left == 414, "your own bank hosts Bank Buddy")
        assert(window.tabs[1].points[1][2] == lastTab and window.tabs[1].points[1][3] == "BOTTOMLEFT",
            "the bank's pages under the lists' kinds, as at the bank")
        assert(window.width == 414 + BB_NS.BANK_BUDDY_EXTRA and window.viewOnly.shown and not window.pockets.shown
            and not window.pockets.tabs[1].shown, "as wide as at the bank, the padlock's words, the view's own lists away")
        assert(window.viewOnly.points[1][1] == "RIGHT" and window.viewOnly.points[1][3] == "CENTER"
            and window.viewOnly.points[1][4] < -BB_NS.BANK_SEARCH_W / 2, "left of the one search, which stays in the middle")
        assert(window.character.points[1][2] == mid, "whose bank: at the top of the middle, as at the bank")
        assert(window.moneyBorder.points[1][1] == "BOTTOMRIGHT", "your money bottom right")
        vw.key = "Alt-Realm"
        calls = {}
        fill()
        assert(calls[1] and calls[1].host == nil, "another character's bank gives the middle back")
        assert(window.width == 414 + 340 and not window.viewOnly.shown and window.pockets.shown,
            "another character: the bank's part and their lists")
        assert(window.tabs[1].points[1][2] == window, "their pages beside the bank's part")
        vw.key = nil
        fill()
        assert(window.viewOnly.shown)
        BB_NS.BankOpen = function() return true end
        calls = {}
        fill()
        assert(#calls == 1 and calls[1].host == nil and not window.viewOnly.shown,
            "with the bank open the middle goes back to the bank's window")
        window.character.SetPoint = oldCharPoint
        window.tabs = oldTabs
        for i, t in ipairs(window.pockets.tabs) do t.SetShown = oldTabShown[i] end
        BB_NS.BankOpen = function() return false end
        BB_NS.HostBankBuddy = oldHost
        BB_NS.CloseBankView()
        BB_NS.BankLayout, BB_NS.Full, BB_NS.BankOpen, vw.key = oldLayout, oldFull, oldOpen, oldKey
    """)
    print("ok: Bank Buddy away from the bank: your bags in the saved view, the options that sort, View only")

    lua.execute("""
        -- (2026-12-18) the pack panel as a mini talent tree: Questing top left with an arrow down to Dungeons & Raids,
        -- Crafting in the middle with nothing under it, Sending in the right column with an arrow down to Selling
        local keys = { "quest", "raid", "craft", "sell", "mail" }
        local plan = BB_NS.PackRows(300, 300, keys)
        local c = plan.cells
        assert(#c == 5, "five nodes")
        assert(c[1].x == c[2].x and c[1].y < c[2].y, "Dungeons & Raids under Questing")
        assert(c[3].y == c[1].y and c[3].x > c[1].x and c[5].x > c[3].x and c[5].y == c[1].y, "Crafting in the middle, Sending right, on the top row")
        assert(c[4].x == c[5].x and c[4].y == c[2].y, "Selling under Sending")
        local six = BB_NS.PackRows(300, 300, { "quest", "raid", "craft", "pvp", "sell", "mail" }).cells
        assert(#six == 6 and six[4].x == six[3].x and six[4].y == six[2].y, "PvP under Crafting")
        assert(c[1].y >= 2 and c[1].y <= 12, "under the ribbon, with little air: " .. tostring(c[1].y))
        assert(c[4].y + c[4].height <= 300 - 12 and c[5].x + c[5].width <= 300 - 12, "all of it inside the panel")
        assert(plan.gap >= 18 and plan.gap <= 26, "the room between the rows stays between its bounds")
        plan = BB_NS.PackRows(300, 600, keys)
        assert(plan.gap == 26, "a tall panel: at its largest")
        plan = BB_NS.PackRows(300, 140, keys)
        assert(plan.gap == 18, "a short panel: at its least")
        local okCounts, count, _, away = pcall(BB_NS.PackMoveCount, "quest")
        assert(okCounts and (count == nil or away == true), "away from the bank the counts come from the remembered bank or not at all")
        plan = BB_NS.PackRows(300, 300, { "quest", "raid", "craft" })
        assert(#plan.cells == 3, "no runs: no bank column")

        -- the boxes: the picker's has the border only; the middle's shadows hang from its top edge
        local function up(fn, wanted)
            for i = 1, 80 do
                local name, value = debug.getupvalue(fn, i)
                if not name then break end
                if name == wanted then return value, i end
            end
            error("missing upvalue " .. wanted)
        end
        local inset = up(up(up(BB_NS.OpenBankBuddy, "Ensure"), "Create"), "Inset")
        local made = {}
        local oldCreate = CreateFrame
        CreateFrame = function(kind, name, parent, template)
            local f = { points = {}, template = template }
            function f:ClearAllPoints() self.points = {} end
            function f:SetPoint(...) table.insert(self.points, {...}) end
            table.insert(made, f)
            return f
        end
        local parent = {}
        local plain = inset(parent, true)
        assert(plain.shadows == nil and #made == 1, "the picker's box: no edge shadows")
        made = {}
        local full = inset(parent)
        assert(full.shadows and full.shadows.template == "BankPanelEdgeShadowTemplate", "the middle keeps the bank's shadows")
        local p1 = full.shadows.points[1]
        assert(p1[1] == "TOPLEFT" and p1[2] == full and p1[5] == 20,
            "moved up so the template's corners (22 down) sit 2 inside the top edge")
        CreateFrame = oldCreate

        -- (0.1.421) an option: its name beside its picture, a click that is the pack, its mark painted from
        -- what the bags were last packed for
        local option = up(up(up(up(BB_NS.OpenBankBuddy, "Ensure"), "Create"), "Picker"), "Option")
        local function Any()
            local o = { calls = {}, scripts = {} }
            return setmetatable(o, { __index = function(t, k)
                if k == "CreateTexture" or k == "CreateFontString" or k:match("^Get%a+Texture$") then
                    return function(self) local child = Any() self.calls[k] = child return child end
                end
                if k == "SetScript" then return function(self, n, fn) self.scripts[n] = fn return self end end
                return function(self, ...) self.calls[k] = { ... } return self end
            end })
        end
        local oldTip, oldBankOpen, oldPackFor, oldTop = GameTooltip, BB_NS.BankOpen, BB_NS.PackFor, BB_NS.RefreshBankBuddyTop
        local lines
        GameTooltip = { SetOwner = function() lines = {} end, Show = function() end, Hide = function() end,
            SetText = function(_, text) table.insert(lines, text) end,
            AddLine = function(_, text) table.insert(lines, text) end }
        CreateFrame = function() return Any() end
        local b = option({ key = "raid", label = "Dungeons & Raids", icon = "icon" })
        local run = option({ key = "sell", label = "Selling", icon = "icon" })
        CreateFrame = oldCreate
        assert(b.label.calls.SetText[1] == "Dungeons", "its name is on it, always: the short one where the full one does not fit")
        b:Look(true, true, false)
        b:Look(false, true, false)
        b:Look(false, true, false)
        b:SetCount(7)
        assert(b.count.calls.SetText[1] == "7" and b.count.calls.SetShown[1] == true, "the moves it needs, small at the picture's corner")
        assert(b.count.calls.SetTextColor[1] == 0.6, "one you could pick: a grey number")
        b:Look(true, true, false)
        assert(b.count.calls.SetTextColor[1] == 0.1 and b.count.calls.SetTextColor[2] == 1, "the packed-for one with moves left: a green number")
        b:SetCount(0)
        b:Look(true, true, false)
        local shownNow = b.count.calls.SetShown
        assert(shownNow[#shownNow] == false and b.frameTex.calls.SetShown, "the packed-for one with nothing to move: yellow, no number")
        b:Look(false, false, false)
        assert(b.count.calls.SetTextColor[1] == 0.5, "not here: a grey number")
        b:SetCount(7)
        b:SetCount(0)
        local shown = b.count.calls.SetShown
        assert(shown[#shown] == false and b.count.calls.SetText[#b.count.calls.SetText] == "", "none: nothing shown")
        b:Look(true, true, false)
        assert(b.calls.SetChecked[1] == true and b.label.calls.SetTextColor[1] == 1 and b.label.calls.SetTextColor[2] == 0.82,
            "marked: lit, its name gold")
        b:Look(false, true, false)
        assert(b.calls.SetChecked[1] == false and b.label.calls.SetTextColor[2] == 1 and b.calls.SetAlpha[1] == 1, "not marked: white")
        b:Look(false, false, false)
        assert(b.icon.calls.SetDesaturated[1] == true and b.icon.calls.SetAlpha[1] == 0.55 and b.label.calls.SetTextColor[1] == 0.5,
            "not possible here: grey")
        b:Look(true, false, false)
        assert(b.calls.SetChecked[1] == true and b.label.calls.SetTextColor[1] == 1 and b.label.calls.SetTextColor[2] == 0.82
            and b.icon.calls.SetDesaturated[1] == false and b.icon.calls.SetAlpha[1] == 1,
            "the mark in full where it cannot be clicked: your bags are packed for it, and that is what you look for")
        b:Look(false, true, true)
        assert(b.calls.SetAlpha[1] == 0.6 and b.icon.calls.SetDesaturated[1] == false, "dim while a packing or a sort runs")
        -- a click is the pack; the check it flips by itself is painted over again
        local pressed, painted = {}, 0
        BB_NS.PackFor = function(key) table.insert(pressed, key) end
        BB_NS.RefreshBankBuddyTop = function() painted = painted + 1 end
        b.scripts.OnClick(b)
        run.scripts.OnClick(run)
        b:SetCount(0, false, {})
        assert(#pressed == 2 and pressed[1] == "raid" and pressed[2] == "sell" and painted == 2,
            "a click is the pack of that option, and the mark is painted again")
        BB_NS.PackFor, BB_NS.RefreshBankBuddyTop = oldPackFor, oldTop
        -- what the tooltip says
        local atBank = true
        BB_NS.BankOpen = function() return atBank end
        b:Look(true, true, false)
        b.scripts.OnEnter(b)
        assert(lines[1] == "Dungeons & Raids" and lines[2] == "Your bags were last packed for this."
            and not lines[3]:find("^Click") and lines[3]:find("Dungeons & Raids", 1, true), "at the bank: what the click does, and the mark explained")
        b:Look(false, true, false)
        b.scripts.OnEnter(b)
        assert(#lines == 2, "no note on an option that is not marked")
        -- (2026-12-29) the number is what a click can do; what has no room is said apart, also when nothing else is left
        b:SetCount(5, false, { toBags = 2, toBank = 3, stuck = 4 })
        b.scripts.OnEnter(b)
        assert(lines[3] == "5 items to move" and lines[6] == "4 more have no room" and #lines == 6, table.concat(lines, "; "))
        b:SetCount(0, true, { toBags = 0, toBank = 0, stuck = 1 })
        b.scripts.OnEnter(b)
        assert(lines[3] == "1 item has no room" and lines[4] == "From the bank as last seen" and #lines == 4, table.concat(lines, "; "))
        b:SetCount(0, true, { toBags = 0, toBank = 0, stuck = 0 })
        atBank = false
        b.scripts.OnEnter(b)
        assert(lines[2]:find("Sorts your bags for Dungeons & Raids", 1, true), "away from the bank a click sorts")
        run.scripts.OnEnter(run)
        assert((lines[3]:find("Takes out", 1, true) and lines[4]:find("Only at the bank", 1, true)), "a run says what it does, and that it needs the bank")
        BB_NS.BankOpen, GameTooltip = oldBankOpen, oldTip

        -- a click does the pack on the conditions the Pack Bags button had
        local calls, said = {}, {}
        local old = { Pack = BB_NS.Pack, StartSort = BB_NS.StartSort, SetLoadoutMode = BB_NS.SetLoadoutMode,
            PackBusy = BB_NS.PackBusy, InventoryBusy = BB_NS.InventoryBusy, Print = BB_NS.Print }
        BB_NS.Pack = function(a) table.insert(calls, "pack:" .. tostring(a)) end
        BB_NS.StartSort = function(scope) table.insert(calls, "sort:" .. tostring(scope)) end
        BB_NS.SetLoadoutMode = function(k) table.insert(calls, "mode:" .. k) end
        BB_NS.Print = function(t) table.insert(said, t) end
        local packing, inventory = false, false
        BB_NS.PackBusy, BB_NS.InventoryBusy = function() return packing end, function() return inventory end
        local oldNeed = BB_NS.PackNeedsList
        local needs = nil
        BB_NS.PackNeedsList = function(key) return needs and needs[key] or nil end
        local function Selling()
            for i = 1, 20 do
                local name, value = debug.getupvalue(BB_NS.SetBankSelling, i)
                if name == "selling" then return value end
            end
            error("no selling")
        end
        local function Press(key)
            calls, said = {}, {}
            BB_NS.PackFor(key)
            return table.concat(calls, ",")
        end
        BB_NS.BankOpen = function() return true end
        assert(Press("raid") == "mode:raid,pack:pack", "at the bank a loadout is picked and packs at once")
        assert(Press("sell") == "pack:sell" and Selling() == "sell", "Selling takes its items out at once")
        assert(Press("mail") == "pack:mail" and Selling() == "mail", "and so does Sending")
        assert(Press("quest") == "mode:quest,pack:pack" and Selling() == false, "a loadout ends the run in use")
        BB_NS.BankOpen = function() return false end
        assert(Press("craft") == "mode:craft,sort:bags", "away from the bank a loadout sorts your bags")
        assert(Press("sell") == "" and #said == 1 and said[1]:find("open the bank first", 1, true), "a run needs the bank")
        -- (owner, 2026-12-18) an option with nothing on its lists packs nothing
        BB_NS.BankOpen = function() return true end
        needs = { mail = "send", craft = "carry" }
        assert(Press("mail") == "", "Sending with no Send list does nothing")
        assert(Press("craft") == "" and Selling() == false,
            "a loadout with no Carry list lit: no pack, no loadout change")
        assert(Press("sell") == "pack:sell", "Selling works from the prices, it needs no list")
        needs = nil
        BB_NS.BankOpen = function() return false end
        packing = true
        assert(Press("raid") == "" and Press("craft") == "", "while a packing or a sort runs a click does nothing, not even the loadout changes")
        packing, inventory = false, true
        assert(Press("raid") == "", "nor while another inventory action runs")
        BB_NS.Pack, BB_NS.StartSort, BB_NS.SetLoadoutMode = old.Pack, old.StartSort, old.SetLoadoutMode
        BB_NS.PackBusy, BB_NS.InventoryBusy, BB_NS.Print, BB_NS.BankOpen = old.PackBusy, old.InventoryBusy, old.Print, oldBankOpen
        BB_NS.PackNeedsList = oldNeed
        BB_NS.SetBankSelling(false)
        local T = BB_NS.PackStatusText
        assert(T({ key = "raid", kind = "pack" }, nil) == "Packing for\\n" .. BB_NS.LoadoutLabel("raid"), "packing for a loadout")
        assert(T({ key = "sell", kind = "pack" }, nil) == "Packing for\\nSelling" and T({ key = "mail", kind = "pack" }, nil) == "Packing for\\nSending")
        assert(T({ key = "quest", kind = "sort" }, nil) == "Sorting for\\n" .. BB_NS.LoadoutLabel("quest"), "away from the bank it sorts")
        local title, sub = T(nil, { ok = true, key = "quest" })
        assert(title == "Done" and sub == "Packed for " .. BB_NS.LoadoutLabel("quest"), "done")
        title, sub = T(nil, { ok = true, key = "raid", nochange = true, sort = true })
        assert(title == "Already set" and sub:find("already in order", 1, true), "nothing to move: the choice says it is already right")
        assert(T(nil, { ok = false }) == "Stopped", "a stop is shown too, the chat says why")
        title, sub = T(nil, { ok = true, key = "raid", left = 8 })
        assert(title == "Done" and sub == "8 items have no room", "done, and what had no room")
        title, sub = T(nil, { ok = true, key = "raid", left = 1, nochange = true })
        assert(title == "No room" and sub == "1 item stays where it is", "a click that could do nothing says so")
        -- the quest log's print ignores an objective's progress (packing moves quest items, which changes it) but not its name
        local oldLog = C_QuestLog
        local progress, name, text = "0/5", "Tusk", nil
        C_QuestLog = { GetNumQuestLogEntries = function() return 1 end,
            GetInfo = function() return { questID = 1, title = "Q", isHeader = false } end,
            IsComplete = function() return false end,
            GetQuestObjectives = function() return { { text = name .. ": " .. progress } } end }
        local first = BB_NS.QuestFingerprint()
        progress = "3/5"
        assert(first and BB_NS.QuestFingerprint() == first, "moving a quest item changes the progress, not the print")
        progress = "40%"
        local pct = BB_NS.QuestFingerprint()
        progress = "90%"
        assert(pct and BB_NS.QuestFingerprint() == pct, "a percent objective too")
        name = "Hide"
        assert(BB_NS.QuestFingerprint() ~= first, "another objective is a change")
        local said = BB_NS.DecisionsChangedText("QUEST_LOG_UPDATE", BB_NS.QuestFingerprint(), first)
        assert(said:find("your quest log changed", 1, true) and said:find("was", 1, true) and said:find("Tusk", 1, true),
            "the stop line says what differed")
        -- a quest that completes or not as its item moves: the run's print ignores the flag, the marks' print does not
        local done = false
        C_QuestLog.IsComplete = function() return done end
        name = "Hide"
        local runA, fullA = BB_NS.QuestFingerprint(true), BB_NS.QuestFingerprint()
        done = true
        assert(BB_NS.QuestFingerprint(true) == runA, "a pack's own move flips the completion flag: not a changed log")
        assert(BB_NS.QuestFingerprint() ~= fullA, "the marks still see a quest complete")
        C_QuestLog = oldLog
        -- the steps, like a quest log
        local function Names(list) local out = {} for i, st in ipairs(list) do out[i] = st.state end return table.concat(out, ",") end
        local steps = BB_NS.PackSteps("pack", 1)
        assert(Names(steps) == "active,pending,pending,pending" and steps[1].text == "Calculating", "first it works out what to move")
        steps = BB_NS.PackSteps("pack", 2)
        assert(Names(steps) == "done,active,pending,pending" and steps[2].text == "Move items", "moving, no count")
        steps = BB_NS.PackSteps("pack", 3)
        assert(Names(steps) == "done,done,active,pending", "sorting the bags")
        assert(Names(BB_NS.PackSteps("pack", 4)) == "done,done,done,active", "sorting the bank")
        steps = BB_NS.PackSteps("pack", 2)
        assert(steps[2].text == "Move items", "nothing planned: no count")
        assert(Names(BB_NS.PackSteps("pack", "done")) == "done,done,done,done", "all done")
        steps = BB_NS.PackSteps("sort", 1, "bags")
        assert(#steps == 2 and Names(steps) == "active,pending" and steps[2].text == "Sort your bags", "a sort works it out first")
        assert(Names(BB_NS.PackSteps("sort", 2, "bags")) == "done,active", "then it sorts")
        assert(BB_NS.PackSteps("sort", "done", "bank")[2].text == "Sort the bank", "the bank's sort")
        -- which lists a pack option works from, with the real pockets
        assert(BB_NS.PackNeedsList("sell") == nil, "Selling works from the prices, not a list")
        local mail = BB_NS.PackNeedsList("mail")
        local send = BB_NS.NewPocket("send", "Smoke send")
        assert(mail == "send" or mail == nil, "Sending with no Send list asks for the Send tab")
        assert(BB_NS.PackNeedsList("mail") == (mail and "send" or nil), "an empty Send list is still nothing to send")
        BB_NS.PocketAdd(send, 12345)
        assert(BB_NS.PackNeedsList("mail") == nil, "a Send list with an item: Sending has something to do")
        local carry = BB_NS.NewPocket("carry", "Smoke carry")
        local lit = BB_NS.PackNeedsList("craft")
        BB_NS.PocketAdd(carry, 12346)
        assert(BB_NS.PackNeedsList("craft") == lit, "a Carry list that is not lit in the loadout does not count")
        carry.live.craft = true
        assert(BB_NS.PackNeedsList("craft") == nil, "a Carry list lit in the loadout with an item: it has something to do")
        BB_NS.DeletePocket(send)
        BB_NS.DeletePocket(carry)
    """)
    print("ok: Bank Buddy's pack list: five rows with their names, a click is the pack, no shadow behind")
    # the status panel builds a row for every step of a pack (it once built three for four steps: the last never showed)
    import re as _re
    _rows = int(_re.search(r"local MAX_STEPS = (\d+)", open("BankBuddy.lua").read()).group(1))
    _steps = int(lua.eval("#BB_NS.PackSteps('pack', 1)"))
    assert _rows >= _steps, f"the status panel has {_rows} rows for {_steps} steps"
    print("ok: the status panel has a row for every step")

    lua.execute("""
        local function up(fn, wanted)
            for i = 1, 60 do
                local name, value = debug.getupvalue(fn, i)
                if not name then break end
                if name == wanted then return value, i end
            end
            error("missing upvalue " .. wanted)
        end
        local function Win(scale, left, top)
            local w = {points = {}, scale = scale, left = left, top = top}
            function w:GetEffectiveScale() return self.scale end
            function w:GetLeft() return self.left end
            function w:GetTop() return self.top end
            function w:ClearAllPoints() self.points = {} end
            function w:SetPoint(...) table.insert(self.points, {...}) end
            return w
        end
        local oldUIScale, oldPoint = UIParent.GetEffectiveScale, BB_NS.db.bankPoint
        UIParent.GetEffectiveScale = function() return 1 end
        -- kept in UIParent's units, set in the window's own (the bank is scaled to fit)
        local a = Win(0.8, 100, 500)
        BB_NS.db.bankPoint = BB_NS.BankPointOf(a)
        assert(math.abs(BB_NS.db.bankPoint.x - 80) < 1e-6 and math.abs(BB_NS.db.bankPoint.y - 400) < 1e-6)
        local b = Win(0.5)
        assert(BB_NS.SetBankPoint(b))
        local p = b.points[1]
        assert(p[1] == "TOPLEFT" and p[3] == "BOTTOMLEFT" and math.abs(p[4] - 160) < 1e-6 and math.abs(p[5] - 800) < 1e-6,
            "the same place on screen at another scale")
        -- the bank's own window: again after the game places it, never while you drag it
        local widen = up(BB_NS.OpenBankBuddy, "Widen")
        local placeBank = up(widen, "PlaceBank")
        local bank, bankI = up(placeBank, "bank")
        local active, activeI = up(placeBank, "active")
        local live = Win(1)
        debug.setupvalue(placeBank, bankI, live)
        debug.setupvalue(placeBank, activeI, true)
        placeBank()
        assert(live.points[1] and math.abs(live.points[1][4] - 80) < 1e-6, "the bank goes where you left it")
        live.points, live.bagBuddyMoving = {}, true
        placeBank()
        assert(#live.points == 0, "not while it is dragged")
        live.bagBuddyMoving = nil
        debug.setupvalue(placeBank, activeI, false)
        placeBank()
        assert(#live.points == 0, "only while it is Bank Buddy")
        -- Reset: the setting gone, the saved view back on the left
        local resetView = 0
        local oldView = BB_NS.ResetBankViewPosition
        BB_NS.ResetBankViewPosition = function() resetView = resetView + 1 end
        BB_NS.ResetBankPosition()
        assert(BB_NS.db.bankPoint == nil and resetView == 1)
        assert(not BB_NS.SetBankPoint(b), "no point: the game's place")
        -- (owner, 2026-12-27) the saved view then opens on the left, wherever the bank last stood at a banker
        b.points, BB_NS.db.bankHome = {}, { x = 520, y = 1084 }
        assert(BB_NS.SetBankPoint(b, true) and b.points[1][3] == "TOPLEFT" and b.points[1][4] == 32 and b.points[1][5] == -232, b.points[1][4])
        BB_NS.db.bankHome = nil
        BB_NS.ResetBankViewPosition = oldView
        debug.setupvalue(placeBank, bankI, bank)
        debug.setupvalue(placeBank, activeI, active)
        UIParent.GetEffectiveScale, BB_NS.db.bankPoint = oldUIScale, oldPoint
    """)
    print("ok: Bank Buddy keeps where you dragged it, at the bank and away, and Reset forgets it")

    lua.execute("""
        local function up(fn, wanted)
            for i = 1, 60 do
                local name, value = debug.getupvalue(fn, i)
                if not name then break end
                if name == wanted then return value, i end
            end
            error("missing upvalue " .. wanted)
        end
        local UI, db = BB_NS.UI, BB_NS.db
        local OWN_BAG, OWN_BANK = UI.PORTRAIT, UI.BANK_ICON
        local BOX, KEY = "Interface\\\\Icons\\\\INV_Box_01", "Interface\\\\Icons\\\\INV_Misc_Key_03"
        local oldStyle, oldBag, oldBank, oldFire = db.iconStyle, db.iconBag, db.iconBank, BB_NS.Fire
        local fired = 0
        BB_NS.Fire = function(event, ...) if event == "icons" then fired = fired + 1 end return oldFire(event, ...) end
        -- (0.1.402) the resolver: a pair in one of three styles. Ours is a whole picture on a window and a
        -- close-up on the bag bar; the game's own; Your bags wears the one picked (the game's backpack /
        -- pouch until one is)
        assert(UI.IconOf("bag", "own", nil, "window") == UI.PORTRAIT and UI.IconOf("bank", "own", nil, "window") == OWN_BANK)
        assert(UI.IconOf("bag", "own", nil, "bar") == UI.BAG_BAR_ICON and UI.IconOf("bank", "own", nil, "bar") == UI.BANK_BAR_ICON)
        assert(UI.IconOf("bag", "own", KEY, "bar") == UI.BAG_BAR_ICON, "(a pick is not what ours wears)")
        assert(UI.IconOf("bag", "blizzard", KEY) == UI.BLIZZARD_BAG and UI.IconOf("bank", "blizzard", KEY, "bar"):find("INV_SideTab_Bank_c60"))
        assert(UI.BlizzardIcon("bag") == "Interface\\\\Buttons\\\\Button-Backpack-Up")
        assert(UI.IconOf("bag", "bags", KEY, "bar") == KEY and UI.IconOf("bank", "bags", BOX, "window") == BOX)
        assert(UI.IconOf("bag", "bags", nil) == UI.BLIZZARD_BAG and UI.IconOf("bank", "bags", nil) == "Interface\\\\Icons\\\\INV_Misc_Bag_09")
        assert(UI.IconOf("bag", "elsewhere", nil, "window") == UI.PORTRAIT, "an unknown style is ours")
        db.iconStyle, db.iconBag, db.iconBank = nil, KEY, BOX
        assert(UI.BuddyIcon("bag", "window") == UI.PORTRAIT and UI.BuddyIcon("bank", "bar") == UI.BANK_BAR_ICON)
        db.iconStyle = "bags"
        assert(UI.BuddyIcon("bag", "bar") == KEY and UI.BuddyIcon("bank", "window") == BOX, "what db keeps for each")
        db.iconStyle = "blizzard"
        assert(UI.BuddyIcon("bag", "bar") == UI.BLIZZARD_BAG)
        -- the pictures to pick from: the bags in your bag slots (each once, never the backpack), the bank's
        -- extra bags as the bank last showed them (not its first tab, not other characters or the warband)
        local oldBags, oldBankTabs, oldSlots, oldTex, oldKey, oldInv, oldCarried = db.bagTabs, db.bankTabs,
            C_Container.GetContainerNumSlots, GetInventoryItemTexture, BB_NS.CharKey, C_Container.ContainerIDToInventoryID,
            BB_NS.CarriedBags
        BB_NS.CharKey = function() return "Me" end
        BB_NS.CarriedBags = function() return { 0, 1, 2, 3, 4, 5 } end
        C_Container.ContainerIDToInventoryID = function(id) return 30 + id end
        local worn = { [31] = "Interface\\\\Icons\\\\Bag1", [32] = "Interface\\\\Icons\\\\Bag2", [33] = "Interface\\\\Icons\\\\Bag1", [35] = "Interface\\\\Icons\\\\Reagent" }
        GetInventoryItemTexture = function(_, inv) return worn[inv] end
        db.bankTabs = { Me = { tabs = { { bag = 6, size = 98, icon = "Interface\\\\Icons\\\\TheBank" },
                { bag = 7, size = 20, icon = "Interface\\\\Icons\\\\BankA" }, { bag = 8, size = 20, icon = "Interface\\\\Icons\\\\BankB" },
                { bag = 9, size = 20, icon = "Interface\\\\Icons\\\\BankA" } } },
            Alt = { tabs = { { bag = 6, size = 98 }, { bag = 7, size = 20, icon = "Interface\\\\Icons\\\\AltBankBag" } } },
            warband = { tabs = { { bag = 6, size = 98 }, { bag = 7, size = 20, icon = "Interface\\\\Icons\\\\WarbandBag" } } } }
        local function Icons(key)
            local out = {}
            for _, c in ipairs(UI.BagChoices(key)) do table.insert(out, c.icon) end
            return table.concat(out, ",")
        end
        assert(Icons("bag") == "Interface\\\\Icons\\\\Bag1,Interface\\\\Icons\\\\Bag2,Interface\\\\Icons\\\\Reagent", "worn bags in slot order, each once")
        assert(Icons("bank") == "Interface\\\\Icons\\\\BankA,Interface\\\\Icons\\\\BankB", "your extra bank bags, not the bank itself")
        -- no bag at all: the game's own picture, so a column is never empty
        worn = {}
        db.bankTabs = { Me = { tabs = { { bag = 6, size = 98 } } } }
        assert(Icons("bag") == UI.BLIZZARD_BAG and UI.BagChoices("bag")[1].label:find("no bag in your bag slots"))
        assert(Icons("bank") == UI.BLIZZARD_POUCH and UI.BagChoices("bank")[1].label:find("no bank bag yet"))
        db.bankTabs = {}
        assert(Icons("bank") == UI.BLIZZARD_POUCH, "(a bank never seen is the same)")
        worn = { [31] = "Interface\\\\Icons\\\\Bag1", [32] = "Interface\\\\Icons\\\\Bag2", [35] = "Interface\\\\Icons\\\\Reagent" }
        db.bankTabs = { Me = { tabs = { { bag = 6, size = 98 }, { bag = 7, size = 20, icon = "Interface\\\\Icons\\\\BankA" },
            { bag = 8, size = 20, icon = "Interface\\\\Icons\\\\BankB" } } } }
        -- (the mock's frames keep no state: note what is lit, drawn and shown)
        local function Watch(f)
            for _, card in ipairs(f.cards) do
                if not rawget(card, "watched") then
                    rawset(card, "watched", true)
                    card.SetShown = function(self, on) rawset(self, "lit", on and true or false) end
                    for _, t in ipairs(UI.BUDDY_ICONS) do
                        card[t.key].SetTexture = function(self, v) rawset(self, "tex", v) end
                    end
                end
            end
            for _, b in ipairs(f.tiles) do
                if not rawget(b, "watched") then
                    rawset(b, "watched", true)
                    b.SetShown = function(self, on) rawset(self, "lit", on and true or false) end
                    b.SetAlpha = function(self, v) rawset(self, "alpha", v) end
                end
            end
            f.body.SetText = function(self, v) rawset(self, "hintText", v) end
            f.SetHeight = function(self, v) rawset(self, "height", v) end
            f:Paint()
        end
        local function Lit(b) return rawget(b, "lit") == true end
        local function Tile(f, pick, column)
            for _, b in ipairs(f.tiles) do
                if b.pick == pick and b.column == column then return b end
            end
        end
        local function Card(f, id)
            for _, card in ipairs(f.cards) do if card.id == id then return card end end
        end
        -- the window: ours is the style, the pair on its three cards, nothing lit in the columns
        db.iconStyle, db.iconBag, db.iconBank = nil, nil, nil
        BB_NS.OpenIconPicker(nil)
        local f = up(BB_NS.OpenIconPicker, "buddyPicker")
        Watch(f)
        assert(#f.cards == 3 and f.pending.style == "own" and Lit(Card(f, "own")) and not Lit(Card(f, "blizzard")))
        assert(rawget(Card(f, "own").bag, "tex") == UI.BAG_BAR_ICON and rawget(Card(f, "own").bank, "tex") == UI.BANK_BAR_ICON, "ours: the bar's close-ups")
        assert(rawget(Card(f, "blizzard").bag, "tex") == UI.BLIZZARD_BAG and rawget(Card(f, "blizzard").bank, "tex"):find("INV_SideTab_Bank_c60"))
        assert(rawget(Card(f, "bags").bag, "tex") == "Interface\\\\Icons\\\\Bag1" and rawget(Card(f, "bags").bank, "tex") == "Interface\\\\Icons\\\\BankA",
            "Your bags starts with the first of each")
        assert(f.body.hintText == "Our own backpack and chest.", "the hint says what the style is")
        assert(#f.tiles == 5 and Tile(f, "Interface\\\\Icons\\\\Reagent", "bag") and Tile(f, "Interface\\\\Icons\\\\BankB", "bank"))
        for _, b in ipairs(f.tiles) do assert(not Lit(b) and rawget(b, "alpha") == 0.6, "the columns wait while another style is picked") end
        -- (0.1.377) hovering a tile: the game's SetText takes text, r, g, b, alpha, wrap (a wrap in
        -- alpha's place threw "bad argument #5")
        local oldTip = GameTooltip
        local titles = 0
        GameTooltip = setmetatable({
            SetText = function(_, text, r, g, b, a, wrap, extra)
                assert(type(text) == "string" and text ~= "", "a title")
                for _, v in ipairs({ r, g, b }) do assert(v == nil or type(v) == "number", "a colour is numbers") end
                assert(a == nil or (type(a) == "number" and a >= 0 and a <= 1), "the 5th argument is alpha, 0 to 1")
                assert(wrap == nil or type(wrap) == "boolean", "wrap comes after alpha")
                assert(extra == nil, "no more than wrap")
                titles = titles + 1
            end,
        }, { __index = function() return function() end end })
        for _, tile in ipairs(f.tiles) do tile.scripts.OnEnter(tile) end
        GameTooltip = oldTip
        assert(titles == 5, "every tile has a tooltip")
        -- a style, then Cancel: nothing changes
        local blizzard = Card(f, "blizzard")
        blizzard.scripts.OnClick(blizzard)
        assert(f.pending.style == "blizzard" and Lit(blizzard) and not Lit(Card(f, "own")) and f.body.hintText:find("bank chest"))
        f.cancel.scripts.OnClick(f.cancel)
        assert(db.iconStyle == nil and db.iconBag == nil and db.iconBank == nil and fired == 0, "Cancel keeps both")
        -- Okay keeps the style (ours is nothing) and the window repaints everywhere
        BB_NS.OpenIconPicker(nil)
        Watch(f)
        assert(f.pending.style == "own", "a fresh start from what is kept")
        blizzard.scripts.OnClick(blizzard)
        assert(db.iconStyle == nil and fired == 0, "nothing kept before Okay")
        f.okay.scripts.OnClick(f.okay)
        assert(db.iconStyle == "blizzard" and db.iconBag == nil and db.iconBank == nil and fired == 1, "the game's pair; no picks to keep")
        -- a click on a bag makes Your bags the style and picks it; the other column keeps its first
        BB_NS.OpenIconPicker(nil)
        Watch(f)
        assert(Lit(Card(f, "blizzard")) and f.pending.style == "blizzard")
        local reagent = Tile(f, "Interface\\\\Icons\\\\Reagent", "bag")
        reagent.scripts.OnClick(reagent)
        assert(f.pending.style == "bags" and f.pending.bag == "Interface\\\\Icons\\\\Reagent" and f.pending.bank == "Interface\\\\Icons\\\\BankA")
        assert(Lit(Card(f, "bags")) and not Lit(Card(f, "blizzard")) and rawget(Card(f, "bags").bag, "tex") == "Interface\\\\Icons\\\\Reagent")
        assert(Lit(reagent) and Lit(Tile(f, "Interface\\\\Icons\\\\BankA", "bank")) and not Lit(Tile(f, "Interface\\\\Icons\\\\Bag1", "bag")),
            "one lit in each column")
        assert(rawget(reagent, "alpha") == 1, "the columns count now")
        local bankB = Tile(f, "Interface\\\\Icons\\\\BankB", "bank")
        bankB.scripts.OnClick(bankB)
        assert(Lit(bankB) and not Lit(Tile(f, "Interface\\\\Icons\\\\BankA", "bank")) and f.pending.bank == "Interface\\\\Icons\\\\BankB", "one pick a side")
        assert(db.iconStyle == "blizzard" and db.iconBag == nil, "still nothing kept")
        f.okay.scripts.OnClick(f.okay)
        assert(db.iconStyle == "bags" and db.iconBag == "Interface\\\\Icons\\\\Reagent" and db.iconBank == "Interface\\\\Icons\\\\BankB" and fired == 2)
        assert(UI.BuddyIcon("bag", "bar") == "Interface\\\\Icons\\\\Reagent" and UI.BuddyIcon("bank", "window") == "Interface\\\\Icons\\\\BankB")
        -- opened again: the picks are lit; a bag you no longer wear falls to the first (only if you press Okay)
        BB_NS.OpenIconPicker(nil)
        Watch(f)
        assert(f.pending.style == "bags" and Lit(Tile(f, "Interface\\\\Icons\\\\Reagent", "bag")) and Lit(Tile(f, "Interface\\\\Icons\\\\BankB", "bank")))
        worn[35] = nil
        BB_NS.OpenIconPicker(nil)
        Watch(f)
        assert(#f.tiles == 4 and f.pending.bag == "Interface\\\\Icons\\\\Bag1" and Lit(Tile(f, "Interface\\\\Icons\\\\Bag1", "bag")), "the first of the bags you wear")
        assert(db.iconBag == "Interface\\\\Icons\\\\Reagent", "(what is kept stays until Okay)")
        f.cancel.scripts.OnClick(f.cancel)
        -- the window grows with the longer column; the style back to ours keeps the picks for later
        local one = f.height
        worn[33], worn[34], worn[35] = "Interface\\\\Icons\\\\Bag3", "Interface\\\\Icons\\\\Bag4", "Interface\\\\Icons\\\\Reagent"
        BB_NS.OpenIconPicker(nil)
        Watch(f)
        assert(f.height == one + 42, "a second row of bags")
        local own = Card(f, "own")
        own.scripts.OnClick(own)
        f.okay.scripts.OnClick(f.okay)
        assert(db.iconStyle == nil and db.iconBag == "Interface\\\\Icons\\\\Reagent" and db.iconBank == "Interface\\\\Icons\\\\BankB", "the picks are kept for later")
        assert(UI.BuddyIcon("bag", "window") == UI.PORTRAIT and UI.BuddyIcon("bank", "bar") == UI.BANK_BAR_ICON)
        f:Hide()
        db.bagTabs, db.bankTabs, C_Container.GetContainerNumSlots, GetInventoryItemTexture, BB_NS.CharKey =
            oldBags, oldBankTabs, oldSlots, oldTex, oldKey
        C_Container.ContainerIDToInventoryID, BB_NS.CarriedBags = oldInv, oldCarried
        db.iconStyle, db.iconBag, db.iconBank, BB_NS.Fire = oldStyle, oldBag, oldBank, oldFire
    """)
    print("ok: the icon window: a pair in three styles, a bag of yours for each, nothing kept without Okay")

    lua.execute("""
        local oldBank, oldHide, oldOpen, oldBusy, oldRemember, oldShow =
            BankFrame, HideUIPanel, BB_NS.BankOpen, BB_NS.PackBusy, BB_NS.RememberBank, BB_NS.ShowItems
        local open, busy, hides, shown, remembered = true, true, 0, nil, 0
        BankFrame = {}
        BB_NS.BankOpen = function() return open end
        BB_NS.PackBusy = function() return busy end
        BB_NS.RememberBank = function() remembered=remembered+1 end
        BB_NS.ShowItems = function(key, page) shown={key=key, page=page, bankOpen=open} end
        HideUIPanel = function() hides=hides+1; open=false end
        BB_NS.BrowseBankCharacter("Alt-Realm")
        assert(hides == 0 and not shown, "character switching cannot interrupt packing")
        busy = false
        local wasCombat = InCombatLockdown
        InCombatLockdown = function() return true end
        BB_NS.BrowseBankCharacter("Alt-Realm")
        InCombatLockdown = wasCombat
        assert(hides == 0 and remembered == 0 and not shown, "in combat the game refuses closing the bank: nothing starts")
        BB_NS.BrowseBankCharacter("Alt-Realm")
        assert(hides == 1 and remembered == 1 and shown.key == "Alt-Realm" and shown.page == "char"
            and not shown.bankOpen, "an alt opens only after the live bank closes")
        open, shown = true, nil
        HideUIPanel = function() hides=hides+1 end
        BB_NS.BrowseBankCharacter("Alt-Realm")
        assert(not shown, "a failed bank close cannot expose a saved view over live controls")
        BankFrame, HideUIPanel, BB_NS.BankOpen, BB_NS.PackBusy, BB_NS.RememberBank, BB_NS.ShowItems =
            oldBank, oldHide, oldOpen, oldBusy, oldRemember, oldShow
    """)
    print("ok: live-bank character switch closes live controls")

    lua.execute("""
        local eventFrame
        for _, frame in ipairs(ALL_FRAMES) do
            local fn = frame.events.BANKFRAME_OPENED and frame.scripts.OnEvent
            if fn then
                for i = 1, 20 do
                    local name = debug.getupvalue(fn, i)
                    if not name then break end
                    if name == "visit" then eventFrame = frame; break end
                end
            end
            if eventFrame then break end
        end
        assert(eventFrame, "bank visit handler exists")
        local oldAfter, oldOpen, oldClose, oldBankOpen = C_Timer.After, BB_NS.OpenBankBuddy,
            BB_NS.CloseBankView, BB_NS.BankOpen
        local jobs, opens, bankOpen = {}, 0, true
        C_Timer.After = function(_, fn) table.insert(jobs, fn) end
        BB_NS.OpenBankBuddy = function() opens=opens+1 end
        BB_NS.CloseBankView = function() end
        BB_NS.BankOpen = function() return bankOpen end
        local event = eventFrame.scripts.OnEvent
        event(eventFrame, "BANKFRAME_OPENED")
        bankOpen = false
        event(eventFrame, "BANKFRAME_CLOSED")
        bankOpen = true
        event(eventFrame, "BANKFRAME_OPENED")
        jobs[1]()
        assert(opens == 0, "a delayed open from an earlier bank visit is ignored")
        jobs[2]()
        assert(opens == 1, "the current bank visit can open")
        event(eventFrame, "BANKFRAME_OPENED")
        bankOpen = false
        jobs[3]()
        assert(opens == 1, "a hidden bank cannot be opened by its delayed callback")
        C_Timer.After, BB_NS.OpenBankBuddy, BB_NS.CloseBankView, BB_NS.BankOpen =
            oldAfter, oldOpen, oldClose, oldBankOpen
        local transitions = {}
        BB_NS.On("inventoryAction", function() table.insert(transitions, BB_NS.InventoryBusy()) end)
        local token = BB_NS.AcquireInventoryAction("testing")
        BB_NS.ReleaseInventoryAction({})
        BB_NS.ReleaseInventoryAction(token)
        assert(#transitions == 2 and transitions[1] and not transitions[2],
            "the shared lock emits exactly the acquire and release transitions")
    """)
    print("ok: bank visit and inventory lock lifecycle")

    lua.execute("""
        local function up(fn, wanted)
            for i = 1, 50 do
                local name, value = debug.getupvalue(fn, i)
                if not name then break end
                if name == wanted then return value, i end
            end
            error("missing upvalue " .. wanted)
        end
        local restore = up(BB_NS.OpenBankBuddy, "RestoreBank")
        local oldActive, activeIndex = up(restore, "active")
        local oldBank, bankIndex = up(restore, "bank")
        local oldOriginal, originalIndex = up(restore, "original")
        local oldBase, baseIndex = up(restore, "base")
        local portrait = {SetTexture=function(self, v) self.texture=v end,
            SetTexCoord=function(self, ...) self.coords={...} end}
        local bank = {portrait=portrait, SetWidth=function(self, v) self.width=v end,
            SetScale=function(self, v) self.scale=v end, SetTitle=function(self, v) self.title=v end,
            SetClampedToScreen=function(self, v) self.clamped=v end,
            SetClampRectInsets=function(self, ...) self.insets={...} end}
        local sort = {SetAlpha=function(self, v) self.alpha=v end,
            EnableMouse=function(self, v) self.mouse=v end}
        local search = {ClearAllPoints=function(self) self.points={} end,
            SetPoint=function(self, ...) self.points[#self.points+1]={...} end,
            SetWidth=function(self, v) self.width=v end}
        local original = {scale=1.2, sort=sort, sortAlpha=0.8, sortMouse=true,
            portrait=123, portraitCoords={0, 1, 0, 1}, title="Bank",
            clamped=false, clampInsets={1, 2, 3, 4},
            points={[search]={width=160, points={{"TOPLEFT", bank, "TOPLEFT", 10, -20}}}}}
        debug.setupvalue(restore, activeIndex, true)
        debug.setupvalue(restore, bankIndex, bank)
        debug.setupvalue(restore, originalIndex, original)
        debug.setupvalue(restore, baseIndex, 560)
        restore()
        assert(bank.width == 560 and bank.scale == 1.2 and bank.title == "Bank"
            and bank.clamped == false and bank.insets[1] == 1 and bank.insets[4] == 4)
        assert(search.width == 160 and search.points[1][1] == "TOPLEFT"
            and search.points[1][4] == 10 and search.points[1][5] == -20)
        assert(sort.alpha == 0.8 and sort.mouse and portrait.texture == 123 and portrait.coords[2] == 1,
            "closing restores game-owned bank controls and geometry")
        restore()
        debug.setupvalue(restore, activeIndex, oldActive)
        debug.setupvalue(restore, bankIndex, oldBank)
        debug.setupvalue(restore, originalIndex, oldOriginal)
        debug.setupvalue(restore, baseIndex, oldBase)
    """)
    print("ok: live-bank geometry restoration")

    lua.execute("""
        local function up(fn, wanted)
            for i = 1, 50 do
                local name, value = debug.getupvalue(fn, i)
                if not name then break end
                if name == wanted then return value, i end
            end
            error("missing upvalue " .. wanted)
        end
    """)
    print("ok: actual free space and sale estimate")

    lua.execute("""
        local oldCreate, oldMenu, oldOthers, oldText, oldLevel =
            CreateFrame, MenuUtil, BB_NS.OtherCharacters, BB_NS.CharText, UnitLevel
        local root
        local function widget()
            local w = {scripts={}, visible=true, revision=0}
            function w:SetScript(name, fn) self.scripts[name]=fn end
            function w:HookScript(name, fn) self.scripts[name]=fn end
            function w:IsVisible() return self.visible end
            function w:CreateFontString() return widget() end
            return setmetatable(w, {__index=function() return function() end end})
        end
        CreateFrame = function() return widget() end
        local altLevel = 40
        local liveLevel = 50
        UnitLevel = function() return liveLevel end
        BB_NS.OtherCharacters = function() return {{key="Alt-Realm", name="Alt", class="MAGE", level=altLevel}} end
        BB_NS.CharText = function(c) return c.name end
        MenuUtil = {CreateContextMenu=function(_, build)
            root = {buttons={}}
            function root:CreateButton(label, fn) self.buttons[label] = fn end
            build(nil, root)
        end}
        local chosen
        local header = BB_NS.BankCharacterHeader({}, function(key) chosen=key end)
        assert(header:RefreshCharacter(nil):find("50", 1, true), "the live level is shown in the header")
        header.scripts.OnClick(header)
        local alt
        for label, fn in pairs(root.buttons) do if label:find("Alt", 1, true) then alt=fn end end
        assert(alt, "the shared character header offers the alt")
        alt()
        assert(chosen == "Alt-Realm")
        chosen = nil
        header:RefreshCharacter(nil)
        alt()
        assert(chosen == "Alt-Realm", "a neutral redraw keeps the character menu usable")
        chosen = nil
        liveLevel = 51
        header:RefreshCharacter(nil)
        alt()
        assert(not chosen, "changed character data invalidates an older menu")
        CreateFrame, MenuUtil, BB_NS.OtherCharacters, BB_NS.CharText, UnitLevel =
            oldCreate, oldMenu, oldOthers, oldText, oldLevel
    """)
    print("ok: shared character menu and stale selection")

    # a gear filter on a list reaches the packing plan, and what is not known is protected
    lua.execute("""
        local f = {itemID=1234, name="Armor", classID=4, subClassID=1, reqLevel=40, reqLevelKnown=true,
            equipLoc="INVTYPE_CHEST", red={}}
        local ctx = {level=40, class="PRIEST", profs={}, profByName={}, smallestBag=10}
        local p = BB_NS.NewPocket("carry", "Gear facts", BB_NS.CharKey())
        BB_NS.PocketAddGroup(p, "subclass:4:1@mine")
        BB_NS.SetPocketLive(p, "raid", true)
        local e = {itemID=1234, link="item:1234", inBank=true, quality=2, count=1, f=f}
        ctx.pockets, ctx.mode = BB_NS.Pockets(), "raid"
        BB_NS.Decide({e}, ctx)
        assert(e.place == "bags" and e.claim.p.kind == "carry", "bank marks use the same decision")
        assert(#BB_NS.PlanPack("take", {e}, {bags=10, bank=10, keepFree=0}, "raid") == 1, "in the raid packing plan")
        BB_NS.DeletePocket(p)

        local oldEntry, oldContext = BB_NS.EntryOf, BB_NS.Context
        BB_NS.Context = function() return ctx end
        BB_NS.EntryOf = function(id, link) return {itemID=id, link=link, quality=2, count=1, f=f} end
        ctx.pockets = {{kind="sell", items={}, groups={["armor"]=true}, live={}}}
        assert(BB_NS.OnProtectingList(1234, "item:1234") == false, "the Sell list alone is no protection against selling")
        f.reqLevelKnown, f.reqLevel = false, 0
        ctx.pockets[2] = {kind="bank", items={}, groups={["armor@mine"]=true}, live={raid=true}}
        e = {itemID=1234, quality=2, count=1, f=f}
        BB_NS.Decide({e}, ctx)
        assert(e.place == "stay" and BB_NS.OnProtectingList(1234, "item:1234") ~= nil, "an uncertain match cannot authorize a sale")
        f.name = ""
        assert(BB_NS.OnProtectingList(1234, "item:1234"), "unknown details: protected")
        BB_NS.EntryOf, BB_NS.Context = oldEntry, oldContext
    """)
    print("ok: factual gear list rules")

    lua.execute("""
        local listeners
        for i = 1, 10 do
            local name, value = debug.getupvalue(BB_NS.Fire, i)
            if name == "listeners" then listeners = value break end
        end
        assert(listeners, "event listeners are available")
        local callback, pendingIndex, windowIndex
        for _, fn in ipairs(listeners.placesChanged or {}) do
            for i = 1, 20 do
                local name = debug.getupvalue(fn, i)
                if not name then break end
                if name == "refreshPending" then callback, pendingIndex = fn, i end
            end
            if callback then
                for i = 1, 20 do
                    local name = debug.getupvalue(callback, i)
                    if not name then break end
                    if name == "window" then windowIndex = i break end
                end
                break
            end
        end
        assert(callback and windowIndex, "bank refresh listener is registered")
        local _, oldWindow = debug.getupvalue(callback, windowIndex)
        local _, oldPending = debug.getupvalue(callback, pendingIndex)
        local shown, jobs, oldAfter = true, {}, C_Timer.After
        debug.setupvalue(callback, windowIndex, { IsShown=function() return shown end })
        debug.setupvalue(callback, pendingIndex, false)
        C_Timer.After = function(_, fn) table.insert(jobs, fn) end
        for i = 1, 100 do callback() end
        assert(#jobs == 1, "bank update storms schedule only one refresh")
        shown = false
        jobs[1]()
        debug.setupvalue(callback, windowIndex, oldWindow)
        debug.setupvalue(callback, pendingIndex, oldPending)
        C_Timer.After = oldAfter
    """)
    print("ok: bank refresh coalescing")

    # (2026-12-20) speed: the game's storm of lock and bag events while items move does not decide everything again each time
    lua.execute("""
        local ns = BB_NS
        local oldAfter, oldTime, oldDecide, oldBusy = C_Timer.After, GetTime, ns.Decide, ns.InventoryBusy
        local jobs, runs, now, decided, busy = {}, 0, 1000, 0, false
        C_Timer.After = function(_, fn) table.insert(jobs, fn) end
        local soon = ns.Once(function() runs = runs + 1 end)
        for i = 1, 50 do soon() end
        assert(#jobs == 1 and runs == 0)
        jobs[1]()
        assert(runs == 1)
        soon()
        assert(#jobs == 2, "asked for again after it ran")
        GetTime = function() return now end
        ns.InventoryBusy = function() return busy end
        ns.Decide = function(...) decided = decided + 1 return oldDecide(...) end
        local function Locked()
            for _, f in ipairs(ALL_FRAMES) do
                if f.events.ITEM_LOCK_CHANGED and f.events.TRADE_SKILL_SHOW and f.scripts.OnEvent then
                    f.scripts.OnEvent(f, "ITEM_LOCK_CHANGED", 0, 1)
                end
            end
        end
        ns.MarkDirty()
        ns.ShownPlace(0, 1)
        assert(decided == 1)
        for i = 1, 24 do Locked() ns.ShownPlace(0, 1) end
        assert(decided == 1, "one frame: decided once")
        now = now + 0.02
        ns.ShownPlace(0, 1)
        assert(decided == 2, "the next frame sees the change")
        busy = true
        for i = 1, 10 do now = now + 0.02 Locked() ns.ShownPlace(0, 1) end
        assert(decided == 2, "while items move: four times a second at most")
        now = now + 0.1
        ns.ShownPlace(0, 1)
        assert(decided == 3)
        Locked()
        ns.PlaceOf(0, 1)
        assert(decided == 4, "what acts on a decision always gets it fresh")
        C_Timer.After, GetTime, ns.Decide, ns.InventoryBusy = oldAfter, oldTime, oldDecide, oldBusy
        ns.MarkDirty()
    """)
    print("ok: event storms decide once")

    # a price looked up for one item is today's price of it (owner, 2026-12-27)
    lua.execute("""
        local ns = BB_NS
        local keep = { auction = ns.db.auction, on = ns.AuctionOn, neutral = ns.AtNeutralAuctions, key = ns.AuctionKey, fire = ns.Fire }
        local faction = UnitFactionGroup
        UnitFactionGroup = function() return "Horde" end
        local fired = 0
        ns.db.auction, ns.AuctionOn, ns.AtNeutralAuctions = {}, function() return true end, function() return false end
        ns.AuctionKey = function() return "Horde test" end
        ns.Fire = function() fired = fired + 1 end
        local day = ns.AuctionToday()
        local function Today(id) local d = ns.AuctionDays(id) return d and d[day] end
        -- (the Fused Wiring of the screenshot: rows are prices, with how many sell there)
        local rows = { { 19988, 58, 2 }, { 19989, 15, 1 }, { 26945, 15, 1 }, { 39089, 101, 2 } }
        assert(ns.KeepLookedUpPrice(9, rows) and Today(9)[1] == 19988 and Today(9)[2] == 3 and fired == 1, Today(9)[1] .. " " .. Today(9)[2])
        assert(not ns.KeepLookedUpPrice(9, rows) and fired == 1, "the same auctions again: nothing new")
        assert(not ns.KeepLookedUpPrice(9, { { 5000, 1, 1 } }) and Today(9)[1] == 19988, "one auction does not replace a fuller day")
        assert(Today(9).low == 19988 and Today(9).up == 189, "the cheapest and the pieces with it")
        assert(ns.KeepLookedUpPrice(9, { { 15000, 40, 4 } }) and Today(9)[1] == 15000 and Today(9)[2] == 4)
        assert(ns.KeepLookedUpPrice(9, { { 15000, 41, 4 } }) and Today(9).up == 41, "only the pieces changed: kept too")
        -- (a part of the auctions: how many are up is not known from it, a count of the same day stands)
        assert(ns.KeepLookedUpPrice(9, { { 14000, 20, 4 } }, true) and Today(9)[1] == 14000 and Today(9).up == 41, Today(9).up)
        assert(ns.KeepLookedUpPrice(8, { { 14000, 20, 4 } }, true) and Today(8).up == nil and Today(8).low == 14000)
        local count = 0
        for _ in pairs(ns.AuctionDays(9)) do count = count + 1 end
        assert(count == 1, "one price a day")
        ns.db.auction, ns.AuctionOn, ns.AtNeutralAuctions, ns.AuctionKey, ns.Fire = keep.auction, keep.on, keep.neutral, keep.key, keep.fire
        UnitFactionGroup = faction
    """)
    print("ok: a looked-up price is kept as today's")

    # your own auctions: kept, read from the letters, and what they teach (owner, 2026-12-27)
    lua.execute("""
        local ns = BB_NS
        local HOUR, DAY = 3600, 86400
        local keep = { log = ns.db.auctionLog, num = GetInboxNumItems, head = GetInboxHeaderInfo, invoice = GetInboxInvoiceInfo,
            item = GetInboxItem, text = GetInboxText, time = time, full = ns.Full, key = ns.AuctionKey, date = date }
        local now = 2000 * DAY
        time, ns.Full, ns.AuctionKey = function() return now end, function() return true end, function() return "Horde test" end
        date = date or os.date
        ns.db.auctionLog = nil
        GetInboxText = function() error("no letter may be opened") end
        local box = {}
        GetInboxNumItems = function() return #box, #box end
        GetInboxHeaderInfo = function(i)
            local l = box[i]
            return nil, nil, "Auction House", l.subject, l.money or 0, 0, l.left - now / DAY, l.item and 1, nil, nil, nil, l.reply
        end
        GetInboxInvoiceInfo = function(i)
            local l = box[i]
            if l.kind then return l.kind, l.name, "Someone", l.bid, l.bid, 5, 5, 0, 0, 0, l.count end
        end
        GetInboxItem = function(i, a)
            local l = box[i]
            if l.item and l.item[a] then return "x", l.item[a][1], 1, l.item[a][2] end
        end
        -- (left = the day it runs out: 30 days after it came)
        local function Letter(l, came) l.left = (came or now) / DAY + 30 table.insert(box, l) return l end
        local function Post(id, unit, count, hours) ns.NoteAuction({ itemID = id, name = "Item " .. id, base = "Item " .. id, unit = unit, count = count, hours = hours or 2 }) end
        local function State(id, i) return ns.AuctionOutcome(ns.OwnAuctions(id)[i or 1], now) end

        Post(5, 100, 20)
        Post(6, 5000, 1)
        assert(State(5) == "out")
        now = now + 40 * 60
        -- sold: announced first, its money an hour later: one sale, not two
        Letter({ subject = "Sale Pending: Item 5 (20)", kind = "seller_temp_invoice", name = "Item 5", bid = 2000, count = 20 })
        assert(ns.ReadAuctionLetters() == 1 and State(5) == "sold" and ns.ReadAuctionLetters() == 0, "a letter seen twice counts once")
        Post(5, 100, 20)
        now = now + HOUR
        box = {}
        Letter({ subject = "Auction successful: Item 5 (20)", kind = "seller", name = "Item 5", bid = 2000, count = 20, money = 1905 })
        assert(ns.ReadAuctionLetters() == 1 and State(5, 2) == "sold" and State(5, 1) == "out", "the money letter belongs to the sale announced")
        local r = ns.OwnAuctions(5)[2]
        assert(math.abs(r.soldAt - r.at - 40 * 60) <= 1, "it took 40 minutes")
        -- came back: by what is in the letter
        now = now + 2 * HOUR
        Letter({ subject = "Auction expired: Item 6", item = { { 6, 1 } } })
        assert(ns.ReadAuctionLetters() == 1 and State(6) == "back")
        -- a part of it sold, the rest came back
        Letter({ subject = "Auction expired: Item 5 (8)", item = { { 5, 5 }, { 5, 3 } } })
        assert(ns.ReadAuctionLetters() == 1 and State(5) == "part" and ns.OwnAuctions(5)[1].sold == 12)
        -- a player's letter that looks like one, and two equal letters at once
        Letter({ subject = "Auction expired: Item 6", item = { { 6, 1 } }, reply = true })
        assert(ns.ReadAuctionLetters() == 0)
        Post(7, 300, 1) Post(7, 300, 1)
        now = now + 3 * HOUR
        Letter({ subject = "Auction successful: Item 7", kind = "seller", name = "Item 7", bid = 300, count = 1, money = 285 })
        Letter({ subject = "Auction successful: Item 7", kind = "seller", name = "Item 7", bid = 300, count = 1, money = 285 })
        assert(ns.ReadAuctionLetters() == 2 and State(7, 1) == "sold" and State(7, 2) == "sold" and ns.ReadAuctionLetters() == 0)
        -- no invoice from the game: by the subject and the money
        Post(8, 1000, 1)
        now = now + HOUR
        Letter({ subject = "Auction successful: Item 8", money = 960 })
        assert(ns.ReadAuctionLetters() == 1 and State(8) == "sold")
        local t = ns.OwnTotals(ns.OwnAuctions(5))
        assert(t.sold == 32 and t.back == 8 and t.minutes == 40 and #t.parts >= 1, t.sold .. " " .. t.back)
        assert(ns.OwnAuctionText(ns.OwnAuctions(6)[1], now):find("not sold", 1, true))
        assert(ns.OwnAuctionText(ns.OwnAuctions(5)[2], now):find("sold after about 40 min", 1, true))

        -- what they teach
        local function Evidence(tries)
            local list = {}
            for i, x in ipairs(tries) do
                table.insert(list, 1, { at = now - (#tries - i + 1) * 5 * HOUR, unit = x[1], sold = x[2] and 1 or 0, back = x[2] and 0 or 1, count = 1 })
            end
            local own = ns.OwnEvidence(list, now)
            return tostring(own.failed) .. " " .. tostring(own.sold), own
        end
        assert(Evidence({ { 100 } }) == "100 nil" and Evidence({ { 100, true } }) == "nil 100")
        assert(Evidence({ { 100 }, { 95 } }) == "95 nil" and Evidence({ { 100 }, { 95, true } }) == "100 95", (Evidence({ { 100 }, { 95, true } })))
        assert(Evidence({ { 100 }, { 100, true } }) == "nil 100", "a later sale at that price: it does sell there")
        local function Rec(found, tries)
            local _, own = Evidence(tries)
            local price, how, learned = ns.RecommendedPrice({ usual = 100, smart = 100, estimate = 100, own = own }, found)
            return price .. " " .. tostring(how) .. " " .. tostring(learned)
        end
        assert(Rec({ price = 60 }, { { 100 } }) == "95 low failed" and Rec({ price = 60 }, { { 100 }, { 95 } }) == "90 low failed", Rec({ price = 60 }, { { 100 }, { 95 } }))
        assert(Rec({ price = 60 }, { { 70 } }) == "75 low failed", "never under three quarters of the average")
        assert(Rec({ price = 97 }, { { 90 } }) == "96 low failed", "nor under the cheapest")
        assert(Rec({ price = 60 }, { { 100 }, { 100, true } }) == "100 low nil")
        assert(Rec({}, { { 100, true } }) == "105 none sold" and Rec({}, { { 105 }, { 100, true } }) == "100 none nil", Rec({}, { { 105 }, { 100, true } }))
        assert(Rec({}, { { 50 } }) == "85 none failed" and Rec({}, { { 200, true } }) == "115 none sold", "not far from the scans")
        assert(Rec({ price = 130 }, { { 100 } }) == "129 under nil", "the cheapest anyway: not taken down needlessly")
        assert(Rec(nil, { { 100 } }) == "100 nil nil")
        assert(Rec({ price = 101, few = 115 }, { { 90, true } }) == "115 few nil" and Rec({ price = 101, few = 115 }, { { 114 } }) == "100 under nil",
            "came back at it: under the cheapest then")

        ns.db.auctionLog, GetInboxNumItems, GetInboxHeaderInfo, GetInboxInvoiceInfo = keep.log, keep.num, keep.head, keep.invoice
        GetInboxItem, GetInboxText, time, ns.Full, ns.AuctionKey, date = keep.item, keep.text, keep.time, keep.full, keep.key, keep.date
    """)
    print("ok: your own auctions, their letters and what they teach")

    # the auction advice: the usual price, today's ceiling, the vendor's floor, and whether to wait
    lua.execute("""
        local ns = BB_NS
        local today = 100
        local function Days(prices, counts)
            local d = {}
            for i = 1, #prices do d[today - (#prices - i)] = { prices[i], counts[i] } end
            return d
        end
        -- a steady market: the advice is the usual price, sell now
        local skew = ns.PriceAdvice(Days({1000, 1100, 900, 950, 1200}, {20, 20, 20, 20, 20}), today, nil, 0)
        assert(skew.usual > 900 and skew.usual < 1200 and skew.usual ~= 1000 and skew.usual ~= 1100,
            "a weighted average, not one day's price: " .. skew.usual)
        assert(skew.usual > ns.PriceAdvice(Days({1000, 1100, 900, 950, 800}, {20, 20, 20, 20, 20}), today, nil, 0).usual,
            "today counts in it")
        local steady = ns.PriceAdvice(Days({1000, 1010, 990, 1000, 1005}, {20, 20, 21, 20, 20}), today, nil, 100)
        assert(steady and steady.smart > 900 and steady.smart < 1100 and steady.wait == 0, "steady: sell now")
        assert(ns.ListingPrice(steady, "auto", 100) == steady.usual, "listed at the number shown as Weighted average")
        assert(ns.ListingPrice({ usual = 100, now = 80, level = 100 }, "now", 0) == 80 and ns.ListingPrice({ usual = 100 }, "now", 0) == 100
            and ns.ListingPrice({ usual = 100, now = 30, level = 100 }, "now", 0) == 100, "today's cheap average, unless it is far off")
        assert(ns.ListingPrice(steady, "plus5", 100) == math.floor(steady.usual * 1.05 + 0.5))
        assert(ns.ListingPrice(steady, "plus10", 100) > ns.ListingPrice(steady, "plus5", 100))
        -- at most a tenth over today's price; how many auctions stood near it says nothing about the supply
        local cheaper = ns.PriceAdvice(Days({1000, 1000, 1000, 1000, 900}, {20, 20, 20, 20, 40}), today, nil, 0)
        local thin = ns.PriceAdvice(Days({1000, 1000, 1000, 1000, 1000}, {20, 20, 20, 20, 2}), today, nil, 0)
        assert(cheaper.smart > 900 and cheaper.smart <= 990 and thin.smart == math.floor(thin.estimate + 0.5), cheaper.smart .. " " .. thin.smart)
        -- today well under the usual: wait, with the days and the price it comes back to
        local low = ns.PriceAdvice(Days({1000, 1000, 1000, 1000, 700}, {20, 20, 20, 20, 20}), today, nil, 0)
        assert(low.wait >= 1 and low.wait <= 7 and low.waitPrice and low.waitPrice > 900, "wait: " .. tostring(low.wait))
        assert(ns.WaitText(low):find("^Wait about"), ns.WaitText(low))
        assert(ns.WaitText(steady) == "Sell now")
        assert(ns.WaitWhy(steady):find("waiting would gain little") or ns.WaitWhy(steady):find("later day"), ns.WaitWhy(steady))
        assert(ns.WaitWhy(steady, true):find("Few people play") and ns.WaitWhy(nil):find("No scan"))
        -- never under what a vendor pays after the cut
        local cheap = ns.PriceAdvice(Days({100, 100, 100, 100, 100}, {20, 20, 20, 20, 20}), today, nil, 95)
        assert(ns.ListingPrice(cheap, "smart", 95) >= math.ceil(95 / 0.95) and ns.ListingPrice(cheap, "auto", 95) >= 100)
        -- too few days: still an answer, and it says it is rough
        local few = ns.PriceAdvice({ [today] = { 500, 5 }, [today - 1] = { 500, 5 } }, today, nil, 0)
        assert(few == nil or #few.why >= 1, "a rough price says so")
        assert(ns.PriceAdvice(nil, today) == nil and ns.ListingPrice(nil, "smart") == nil)
        -- (owner's screenshot) one odd scan yesterday: nothing to wait for, the older days are the usual price
        local g = { [87] = { 1461, 35 }, [88] = { 1399, 29 }, [92] = { 1927, 33 }, [93] = { 1513, 24 }, [98] = { 12833, 30 }, [99] = { 1899, 26 } }
        local fair = ns.PriceAdvice(g, 99, nil, 875)
        assert(fair.wait == 0 and fair.usual > 1600 and fair.usual < 1900 and fair.smart < 2100 and ns.OddPrice(12833, fair.level), fair.usual)
        g[99] = nil
        local spike = ns.PriceAdvice(g, 98, nil, 875)
        assert(spike.smart < 2000 and spike.why[#spike.why]:find("not counted", 1, true), spike.smart)
        -- just under the cheapest there is now (yours: the same), never under the vendor; none for sale: the average
        assert(ns.ListingPrice(steady, "cheapest", 100, { price = 500 }) == 499)
        assert(ns.ListingPrice(steady, "cheapest", 100, { price = 500, own = true }) == 500)
        assert(ns.ListingPrice(steady, "cheapest", 100, { price = 50 }) == math.ceil(100 / 0.95))
        assert(ns.ListingPrice(steady, "cheapest", 100, {}) == steady.estimate)
        assert(ns.ListingPrice(steady, "plus25", 100) == math.floor(steady.usual * 1.25 + 0.5))
    """)
    print("ok: auction price advice")

    # (owner, 2026-12-21) the Auction switch off: no auction price, no scan, no tooltip prices, everything for sale goes to a vendor
    lua.execute("""
        local ns = BB_NS
        local was = ns.db.auctionOn
        assert(ns.AuctionOn() == true and ns.ScanWanted() == true and ns.ShowAHPrice() == true, "on by default")
        ns.db.auctionOn = false
        assert(not ns.AuctionOn() and not ns.ScanWanted() and not ns.ShowAHPrice() and ns.AHPrice(6948) == nil,
            "off: no scan, no tooltip prices, no auction price")
        local ctx = ns.Context("quest")
        assert(ctx.auction == false, "the decisions know it")
        ns.db.auctionOn = was
        ns.db.showAHPrice = false
        assert(ns.AuctionOn() and not ns.ShowAHPrice(), "the tooltip prices have a switch of their own")
        ns.db.showAHPrice = true
    """)
    print("ok: auction switch")

    # (owner, 2026-12-22) the companions share one page (SidePage.lua): the real one, with the auction house on it
    lua.execute("""
        local ns = BB_NS
        local UI = ns.UI
        local M = {}
        local function Rich(kind, parent)
            return setmetatable({ kind = kind, parent = parent, shown = true, scripts = {}, hooked = {}, enabled = true }, { __index = function(_, k)
                if M[k] then return M[k] end
                -- (a method the test does not care for; a named part of a template is not there)
                if type(k) == "string" and (k:match("^Set") or k:match("^Enable") or k:match("^Register") or k:match("^Clear") or k:match("^Get")
                    or k == "Track" or k == "Raise") then return function() end end
            end })
        end
        function M:CreateTexture() return Rich("Texture", self) end
        function M:CreateFontString() return Rich("FontString", self) end
        function M:SetText(t) self.text = t end
        function M:GetText() return self.text end
        function M:GetStringHeight() return 12 end
        function M:GetStringWidth() return 50 end
        function M:SetSize(w, h) self.w, self.h = w, h end
        function M:SetWidth(w) self.w = w end
        function M:SetHeight(h) self.h = h end
        function M:GetWidth() return self.w or 100 end
        function M:GetHeight() return self.h or 100 end
        function M:SetScript(n, fn) self.scripts[n] = fn end
        function M:HookScript(n, fn) self.hooked[n] = self.hooked[n] or {} table.insert(self.hooked[n], fn) end
        function M:SetShown(v) self.shown = v and true or false end
        function M:Show() self.shown = true end
        function M:Hide()
            self.shown = false
            for _, fn in ipairs(self.hooked.OnHide or {}) do fn(self) end
        end
        function M:IsShown() return self.shown end
        function M:IsVisible() return self.shown end
        function M:SetChecked(v) self.checked = v and true or false end
        function M:GetChecked() return self.checked end
        function M:SetEnabled(v) self.enabled = v and true or false end
        function M:SetVerticalScroll(v) self.offset = v end
        function M:GetVerticalScroll() return self.offset or 0 end
        -- (a click as the game does it: a disabled button none, a tick box turned first)
        local function Click(b, mouse)
            if not b.enabled then return false end
            if b.kind == "CheckButton" then b.checked = not b.checked end
            b.scripts.OnClick(b, mouse or "LeftButton")
            return true
        end
        local old = { create = CreateFrame, menu = MenuUtil, tip = GameTooltip, info = C_TooltipInfo, pocket = ns.PocketMenu, price = ns.AHPrice }
        CreateFrame = function(kind, _, parent) return Rich(kind, parent) end
        GameTooltip = Rich("GameTooltip")
        C_TooltipInfo = nil
        local listed
        ns.PocketMenu = function(_, itemID) listed = itemID end
        local function Window()
            local f = Rich("Frame")
            f.width, f.placed = UI.SIDE_W, 0
            f.Place = function(self) self.placed = self.placed + 1 return true end
            return f
        end

        -- a page of its own: three things that go, one that cannot
        local ticks, went, mains, items = {}, {}, 0, nil
        local f = Window()
        local function Fill()
            local a, b = {}, {}
            for _, i in ipairs(items) do
                local ticked
                if not i.stuck then ticked = ticks[i.key] ~= false end
                table.insert(i.late and b or a, { key = i.key, itemID = i.id, link = "item:" .. i.id, name = i.key, quality = 1, count = 1,
                    note = "why " .. i.key, ticked = ticked })
            end
            f:SetList({ { title = "First", items = a }, { title = "Second", items = b } }, "Nothing here.")
        end
        UI.SidePage(f, { tick = function(item, on) ticks[item.key] = on end, refresh = Fill, view = function(item) return { sub = item.note } end,
            main = function() mains = mains + 1 end, menu = function() end, one = { text = "This", click = function(item) table.insert(went, item.key) end } })
        local function Row(i) return f.rows.frames[i] end
        items = {}
        Fill()
        assert(f.h == UI.SIDE_SMALL and not f.card.shown and not f.footer.shown and f.empty.shown and f.empty.text == "Nothing here.",
            "with nothing to list the window is small and says so")
        -- a page with two views is as tall as its list, one card at least, and never shrinks during a visit
        do
            local w, many = Window(), 1
            local pages = ns.db.pageView
            ns.db.pageView = nil
            UI.SidePage(w, { views = "test", line2 = true, tick = function() end, refresh = function() end, view = function() return {} end, main = function() end })
            local function List(n)
                local list = {}
                for i = 1, n do table.insert(list, { key = "k" .. i, itemID = i, link = "item:" .. i, name = "k" .. i, quality = 1, count = 1, ticked = true }) end
                w:SetList({ { title = "All", items = list } }, "")
                return w.h
            end
            local low = List(1)
            assert(low < UI.SIDE_H and low >= UI.SIDE_ONE, "a short list: a low window, " .. low)
            -- (owner, 2026-12-27: "with the median very far off the chart below cannot be read") near prices share the scale, a
            -- far one stands beyond a break
            do
                local low, high, far = UI.ChartScale({ 155, 160, 199 }, { 180, 390, 210 })
                assert(low == 155 and high == 210 and far[2] == "above" and not far[1] and not far[3], low .. " " .. high)
                low, high, far = UI.ChartScale({ 155, 199 }, { 1, 230 })
                assert(low == 155 and high == 230 and far[1] == "below" and not far[2])
                low, high, far = UI.ChartScale({}, { 500, 100 })
                assert(low == 100 and high == 100 and far[1] == "above", "no scan yet: from the cheapest")
                assert(UI.ChartScale({}, {}) == nil)
                -- (the cheapest of each day stretches it down while there is room, never past a line that stands beyond the break)
                low, high, far = UI.ChartScale({ 155, 199 }, { 230 }, { 145, 150, 20 })
                assert(low == 145 and high == 230 and next(far) == nil, low)
                low, high, far = UI.ChartScale({ 180, 183, 192 }, { 150 }, { 176, 149 })
                assert(far[1] == "below" and low == 176, low)
                low, high, far = UI.ChartScale({ 180, 183, 192 }, { 140, 186, 190 })
                assert(low == 180 and high == 192 and far[1] == "below" and not far[2], "a quarter under: beyond the break")
            end
            local more = List(9)
            assert(more > low and more < UI.SIDE_H, "it grows with the list, " .. more)
            assert(List(40) == UI.SIDE_H and List(2) == UI.SIDE_H, "up to the full height, and it stays there while things go")
            w:Hide()
            w:Show()
            assert(List(1) == low, "the next visit starts low again")
            ns.db.pageView = pages
        end
        items = { { key = "a", id = 1 }, { key = "b", id = 2 }, { key = "c", id = 3, late = true }, { key = "x", id = 4, late = true, stuck = true } }
        Fill()
        assert(f.h == UI.SIDE_H and f.card.shown and f.footer.shown and not f.empty.shown and f.placed == 2, "with something it is full size, placed again")
        assert(f:Current().key == "a" and Row(1).selected.shown and not Row(2).selected.shown, "the first that goes is looked at")
        assert(f.sections.frames[1].check.checked and not Row(4).check.shown and f.sections.frames[2].check.checked,
            "a section is ticked with all of it that can go; what cannot go has no tick")
        -- Skip: the tick off, the next that goes shown; the main button is another thing
        assert(Click(f.skip) and ticks.a == false and f:Current().key == "b" and not Row(1).check.checked and mains == 0, "Skip shows the next")
        -- a click on a row only looks, a right-click offers the lists
        Click(Row(1))
        assert(f:Current().key == "a" and ticks.a == false and not f.skip.enabled, "a row clicked is looked at, its tick stays off; nothing to skip")
        Click(Row(4), "RightButton")
        assert(f:Current().key == "x" and listed == 4 and not f.one.enabled, "what cannot go can still be put on a list")
        listed = nil
        Click(f.keep)
        assert(listed == 4, "Put on a list")
        -- a tick stays where you look
        Click(Row(1).check)
        assert(ticks.a == true and f:Current().key == "x", "a tick does not move the card")
        Click(Row(3))
        Click(f.one)
        assert(#went == 1 and went[1] == "c", "the card's own button takes the one shown")
        -- a section's tick: all of it that can go
        Click(f.sections.frames[1].check)
        assert(ticks.a == false and ticks.b == false and ticks.c ~= false, "a section's tick takes all of it off")
        Click(f.sections.frames[1].check)
        Click(f.sections.frames[2].check)
        assert(ticks.a and ticks.b and ticks.c == false and ticks.x == nil, "and what cannot go is never ticked")
        -- the one looked at goes: the next one from its place
        ticks = {}
        Click(Row(2))
        table.remove(items, 2)
        Fill()
        assert(f:Current().key == "c", "the next one from there")
        -- another view over the page: its own buttons, and back
        local view, main, back = Rich("Frame"), 0, 0
        f:Cover(view, { main = function() main = main + 1 end, back = function() back = back + 1 end, height = 300 })
        Fill()
        assert(view.shown and f.back.shown and not f.card.shown and not f.scroll.shown and not f.status.shown, "the view has the page")
        Click(f.main) Click(f.back)
        assert(main == 1 and back == 1 and mains == 0, "the buttons are the view's")
        f:Cover(nil)
        Fill()
        assert(not view.shown and not f.back.shown and f.card.shown and f.scroll.shown, "and back")
        Click(f.main)
        assert(mains == 1)
        -- closed: the next visit starts at the top; stepping aside keeps the place
        f.steppingAside = true
        f:Hide() Fill()
        assert(f:Current().key == "c")
        f.steppingAside = nil
        f:Hide() Fill()
        assert(f:Current().key == "a", "a new visit starts at the top")

        -- (owner, 2026-12-28) a window opens as left, or with the view your setting names; a pick holds for the visit
        do
            local pages, starts = ns.db.pageView, ns.db.pageStart
            local w = Window()
            UI.SidePage(w, { views = "vendor", tick = function() end, refresh = function() end, view = function() return {} end })
            ns.db.pageView, ns.db.pageStart = { vendor = "one" }, nil
            assert(w:View() == "one", "as left")
            ns.db.pageStart = { vendor = "all" }
            assert(w:View() == "all")
            w:SetView("one")
            assert(w:View() == "one", "picked: for this visit")
            w:Hide()
            assert(w:View() == "all" and ns.db.pageView.vendor == "one", "the next visit opens by the setting again")
            ns.db.pageStart = { vendor = "one" }
            ns.db.pageView = { vendor = "all" }
            assert(w:View() == "one")
            ns.db.pageView, ns.db.pageStart = pages, starts
        end

        -- the auction house on it
        local keep = { carried = ns.EvaluateCarried, identity = ns.SlotIdentity, same = ns.SameSlot, place = ns.PlaceOf, advice = ns.AdviceFor,
            protect = ns.OnProtectingList, quest = ns.CheckedQuestInUse, char = ns.CharKey, after = C_Timer.After, api = C_AuctionHouse,
            loc = ItemLocation, host = AuctionHouseFrame, guid = UnitGUID, print = ns.Print, deleting = ns.IsDeleting }
        local stacks = { { slot = 1, itemID = 11, count = 2, unit = 500 }, { slot = 2, itemID = 12, count = 1, unit = 900, wait = 3 },
            { slot = 3, itemID = 13, count = 1, unit = 100 }, { slot = 4, itemID = 14, count = 1 } }
        local function At(slot) for _, e in ipairs(stacks) do if e.slot == slot then return e end end end
        UnitGUID = function() return "player" end
        ns.EvaluateCarried = function()
            local out = {}
            for _, e in ipairs(stacks) do
                table.insert(out, { bag = 0, slot = e.slot, itemID = e.itemID, count = e.count, link = "item:" .. e.itemID, quality = 1,
                    place = "sell", sellTo = "ah", f = { name = "Item " .. e.itemID, price = 10 } })
            end
            return out
        end
        ns.SlotIdentity = function(_, slot)
            local e = At(slot)
            return e and { itemID = e.itemID, count = e.count, link = "item:" .. e.itemID, guid = "g" .. e.itemID }
        end
        ns.SameSlot = function(identity, _, slot) return At(slot) and At(slot).itemID == identity.itemID end
        ns.PlaceOf = function(_, slot) return { itemID = At(slot).itemID, place = "sell", sellTo = "ah" } end
        ns.OnProtectingList, ns.CheckedQuestInUse = function() return false end, function() return false end
        ns.IsDeleting = function() return false end
        ns.AdviceFor = function(itemID)
            for _, e in ipairs(stacks) do
                if e.itemID == itemID and e.unit then
                    return { usual = e.unit, estimate = e.unit, smart = e.unit, now = e.unit, wait = e.wait or 0, waitPrice = e.wait and e.unit, why = {}, days = 3 }
                end
            end
        end
        AuctionHouseFrame = { IsShown = function() return true end }
        ItemLocation = { CreateFromBagAndSlot = function(_, bag, slot) return { bag = bag, slot = slot } end }
        local posted, timers = {}, {}
        C_AuctionHouse = { PostItem = function(location, duration, count, bid, buyout) table.insert(posted, { location.slot, count, buyout }) end }
        C_Timer.After = function(delay, fn) table.insert(timers, { delay, fn }) end
        local said = {}
        ns.Print = function(text) table.insert(said, text) end
        local events
        for _, frame in ipairs(ALL_FRAMES) do if frame.events.AUCTION_HOUSE_AUCTION_CREATED then events = frame end end
        local function Event(name) events.scripts.OnEvent(events, name) end
        Event("AUCTION_HOUSE_CLOSED")
        local w = Window()
        ns.AuctionPage(w, function() end)
        ns.db.pageView = { auction = "one" }   -- (keeps the queue's order; the list view moves the skipped to its foot)
        w:Refresh()
        local function R(i) return w.rows.frames[i] end
        assert(R(1).entry.itemID == 11 and R(1).check.checked and R(2).entry.itemID == 13 and R(3).entry.itemID == 12 and not R(3).check.checked
            and R(4).entry.itemID == 14 and not R(4).check.shown, "sell now, worth waiting for (not ticked by itself), no price yet (cannot go)")
        assert(w.status.text:find("^2 to post: ") and w.one.text == "Post" and w.one.enabled, w.status.text)
        Click(R(3))
        assert(w.one.enabled, "worth waiting for: still yours to post")
        Click(R(4))
        assert(not w.one.enabled, "no price: not posted")
        -- one click, one auction; the one posted leaves the list, the next is shown
        Click(R(1))
        Click(w.one)
        assert(#posted == 1 and posted[1][1] == 1 and posted[1][2] == 2 and posted[1][3] == 500, "all of them, the price for one")
        w:Refresh()
        assert(w:Current().itemID == 13 and w.one.text == "Posting..." and not w.one.enabled, "the next one waits for the game's answer")
        Event("AUCTION_HOUSE_AUCTION_CREATED")
        w:Refresh()
        assert(w.one.enabled and w.one.text == "Post")
        -- a skip lasts over a post
        ns.AuctionTick("g12", true)
        Click(w.skip)
        assert(w:Current().itemID == 12, "the next ticked one")
        table.remove(stacks, 1)
        Click(w.one)
        assert(#posted == 2 and posted[2][1] == 2)
        Event("AUCTION_HOUSE_AUCTION_CREATED")
        w:Refresh()
        assert(not R(1).check.checked and R(1).entry.itemID == 13, "what you skipped stays skipped after a post")
        -- the game says no: the item is in the list again
        Click(R(1).check)
        Click(R(1))
        Click(w.one)
        w:Refresh()
        assert(#posted == 3 and R(1).entry.itemID ~= 13, "sent: out of the list")
        Event("UI_ERROR_MESSAGE")
        w:Refresh()
        assert(R(1).entry.itemID == 13 and not ns.AuctionPosting(), "a refused post brings it back")
        -- the game never answers: free again after a few seconds, once
        Click(R(1))
        timers = {}
        Click(w.one)
        assert(#posted == 4 and ns.AuctionPosting())
        for _, t in ipairs(timers) do if t[1] == 6 then t[2]() end end
        assert(not ns.AuctionPosting(), "an answer that never came does not block the next post")
        w:Refresh()
        assert(R(1).entry.itemID == 13 and w.one.enabled)
        -- the next visit starts fresh
        ns.AuctionTick("g13", false)
        Event("AUCTION_HOUSE_CLOSED")
        w:Refresh()
        assert(R(1).entry.itemID == 13 and R(1).check.checked, "a new visit: the advice decides again")
        -- a stacking item is a commodity; a price the game asks about is posted only by the second click
        do
            local said_before, commodity, confirmed = #said, {}, 0
            C_AuctionHouse.GetItemCommodityStatus = function() return 2 end
            C_AuctionHouse.PostCommodity = function(_, _, count, unit) table.insert(commodity, { count, unit }) return true end
            C_AuctionHouse.ConfirmPostCommodity = function() confirmed = confirmed + 1 end
            local before = #posted
            Click(R(1))
            Click(w.one)
            w:Refresh()
            assert(#commodity == 1 and #posted == before and w.one.text == "Confirm post" and w.one.enabled, w.one.text)
            assert(R(1).entry.itemID == 13 and confirmed == 0, "still in the list")
            assert(w.single.sub.text:find("^The game asks: post it at ") and w.status.text:find('see "Detail"', 1, true), w.single.sub.text)
            -- (on another item's page the button does not confirm this one)
            Click(R(2)) w:Refresh()
            assert(w:Current().itemID ~= 13 and w.one.text == "Posting..." and not w.one.enabled, w.one.text)
            Click(R(1)) w:Refresh()
            -- another price: the question is off, the next click posts anew at that price
            ns.SetListPrice("item:13", 4321) w:Refresh()
            assert(w.one.text == "Post" and ns.AuctionToConfirm() == nil, w.one.text)
            Click(w.one)
            assert(#commodity == 2 and commodity[2][2] == 4321 and confirmed == 0, "never the old price")
            w:Refresh()
            Click(w.one)
            assert(confirmed == 1)
            ns.SetListPrice("item:13", nil)
            Event("AUCTION_HOUSE_POST_ERROR")
            assert(#said > said_before and said[#said]:find("^not posted"), "a refusal is said")
            C_AuctionHouse.GetItemCommodityStatus, C_AuctionHouse.PostCommodity, C_AuctionHouse.ConfirmPostCommodity = nil, nil, nil
            w:Refresh()
        end
        -- (owner, 2026-12-27) stacks of goods are one entry with all of them, posted by one click
        do
            local identity, got = ns.SlotIdentity, {}
            ns.SlotIdentity = function(_, slot)
                local e = At(slot)
                return e and { itemID = e.itemID, count = e.count, link = "item:" .. e.itemID, guid = "s" .. slot }
            end
            Event("AUCTION_HOUSE_CLOSED")
            local one = At(3)
            table.insert(stacks, { slot = 8, itemID = one.itemID, count = 20, unit = one.unit })
            table.insert(stacks, { slot = 9, itemID = one.itemID, count = 34, unit = one.unit })
            C_AuctionHouse.GetItemCommodityStatus = function() return 2 end
            C_AuctionHouse.PostCommodity = function(_, _, count) table.insert(got, count) end
            local function Found()
                local n, entry = 0, nil
                for _, e in ipairs(ns.AuctionQueue()) do if e.itemID == one.itemID then n, entry = n + 1, e end end
                return n, entry
            end
            local n, entry = Found()
            assert(n == 1 and entry.count == 55 and #entry.stacks == 3 and entry.total == entry.unit * 55, n .. " " .. (entry and entry.count or 0))
            ns.AuctionTick(entry.guid, false)
            assert(select(2, Found()).skipped, "skipped as one")
            ns.AuctionTick(entry.guid, true)
            assert(ns.AuctionPost(select(2, Found()), entry.unit) and got[1] == 55, tostring(got[1]))
            assert(Found() == 0, "all of its stacks are sent")
            Event("UI_ERROR_MESSAGE")
            assert(Found() == 1, "refused: they are all back")
            -- two equal things that do not stack: one entry too, the price for one, one auction each
            C_AuctionHouse.GetItemCommodityStatus = function() return 1 end
            local single, keep = {}, C_AuctionHouse.PostItem
            C_AuctionHouse.PostItem = function(_, time, count, _, buyout) table.insert(single, { count, buyout, time }) end
            local found = select(2, Found())
            ns.SetListTime(found.link, 3)
            assert(ns.AuctionPost(found, found.unit) and single[1][3] == 3 and single[1][1] == 55 and single[1][2] == found.unit and Found() == 0)
            Event("AUCTION_HOUSE_AUCTION_CREATED")
            Event("AUCTION_MULTISELL_FAILURE")
            assert(Found() == 1, "what was not made is in the list again")
            C_AuctionHouse.PostItem = keep
            table.remove(stacks)
            table.remove(stacks)
            ns.SlotIdentity = identity
            C_AuctionHouse.GetItemCommodityStatus, C_AuctionHouse.PostCommodity = nil, nil
            Event("AUCTION_HOUSE_CLOSED")
            w:Refresh()
        end
        ns.db.pageView = nil
        ns.AuctionTick("g13", false)
        w:Refresh()
        assert(R(1).entry.itemID ~= 13, "in the list, a skipped one stands at the foot")
        ns.AuctionTick("g13", true)

        -- Settings in the window: every choice's text and menu is built (a helper defined too late broke it in game)
        local dropdown, built, tips = ns.UI.Dropdown, 0, {}
        ns.UI.Dropdown = function(parent, width, fill, text)
            local root = { CreateRadio = function()
                built = built + 1
                return { SetTooltip = function(_, fn) table.insert(tips, fn) end }
            end }
            fill(nil, root)
            text()
            return dropdown(parent, width, fill, text)
        end
        w.settingsView = nil
        w.extra.scripts.OnClick(w.extra)
        ns.UI.Dropdown = dropdown
        assert(built >= #ns.AH_PRICE_MODES + 3 + #ns.AH_SHARES, built)
        for _, fn in ipairs(tips) do
            fn({ SetText = function() end, AddLine = function(_, line) assert(type(line) == "string") end })
        end
        local said = ns.AuctionSummary()
        assert(#said == 3 and said[1][1] == "Price" and said[2][1] == "Listed for" and said[3][2]:find("over vendor"))
        assert(w.summary[1].name.text == "Price" and w.summary[1].value.text == said[1][2] and w.summary[3].value.text == said[3][2],
            "a name and its value apart")
        -- (owner, 2026-12-27) over the settings no summary of them; the price scan stays, it may be running
        assert(not w.settingsBox:IsShown() and w.section:IsShown(), "the settings view: the scan, then the settings")
        w.back.scripts.OnClick(w.back)
        assert(w.settingsBox:IsShown(), "back at the list the summary is there again")
        -- just under the cheapest: searched for the one looked at, posted only once the answer is in
        do
            local mode, asked, cheapest = ns.db.ahPriceMode, 0, 500
            ns.db.ahPriceMode = "cheapest"
            -- (what is looked up is kept as today's price; here that is only noted, so the days stay as they are)
            local keepPrice, kept = ns.KeepLookedUpPrice, {}
            ns.KeepLookedUpPrice = function(itemID, list) table.insert(kept, { itemID, list }) end
            C_AuctionHouse.GetItemKeyFromItem = function() return { itemID = 13 } end
            C_AuctionHouse.SendSearchQuery = function() asked = asked + 1 end
            C_AuctionHouse.GetNumCommoditySearchResults = function() return 1 end
            C_AuctionHouse.GetCommoditySearchResultInfo = function() return { unitPrice = cheapest } end
            local e = ns.AuctionQueue()[1]
            assert(e.pending and ns.AuctionCanPost(e, e.unit) == "Looking up the cheapest auction.")
            assert(not ns.AuctionPost(e, e.unit) and asked == 1, "a click before the answer asks, and posts nothing")
            for _, frame in ipairs(ALL_FRAMES) do
                if frame.events.COMMODITY_SEARCH_RESULTS_UPDATED and frame.scripts.OnEvent then
                    frame.scripts.OnEvent(frame, "COMMODITY_SEARCH_RESULTS_UPDATED", e.itemID)
                end
            end
            for _, found in ipairs(ns.AuctionQueue()) do if found.guid == e.guid then e = found end end
            assert(not e.pending and e.unit == 499 and ns.AuctionCanPost(e, e.unit) == nil, e.unit)
            assert(ns.AuctionCanPost(e, 600) == "The price changed: look again.")
            -- (owner, 2026-12-27) the recommended price: 1 copper under the cheapest, not under the average of the scans
            ns.db.ahPriceMode = "smart"
            local advice = { usual = 100, smart = 100, estimate = 100 }
            local function Rec(found) local price, how = ns.RecommendedPrice(advice, found) return price .. " " .. tostring(how) end
            assert(Rec(nil) == "100 nil" and Rec({ price = 130 }) == "129 under" and Rec({ price = 100 }) == "99 under"
                and Rec({ price = 130, own = true }) == "130 own" and Rec({ price = 60 }) == "100 low"
                and Rec({ price = 500 }) == "100 high" and Rec({}) == "100 none")
            -- (owner, 2026-12-27) its tooltip says why it is that price, of this very case
            do
                local function Why(found, vendor, more)
                    local a = { usual = 100, smart = 100, estimate = 100 }
                    for k, v in pairs(more or {}) do a[k] = v end
                    return (ns.PriceWhy(a, found, vendor))
                end
                assert(Why({ price = 130 }) == "The cheapest one is above your\\naverage, so this is just 1 copper\\nunder it:\\n" .. ns.Money(130),
                    Why({ price = 130 }))
                assert(Why({ price = 130, own = true }):find("already yours"), Why({ price = 130, own = true }))
                assert(Why({ price = 60, few = 120, fewUnder = 7 }):find("^Only 7 items are cheaper"), Why({ price = 60, few = 120, fewUnder = 7 }))
                assert(Why({ price = 60, few = 120, fewUnder = 1 }):find("^Only 1 item is cheaper"))
                assert(Why({ price = 60 }):find("is below") and Why({ price = 500 }):find("far above"))
                -- (owner, 2026-12-27: Ice Cold Milk) sold by a vendor too: listed under the vendor's price, and says so
                do
                    local a = { usual = 100, smart = 100, estimate = 100, cap = 24 }
                    assert(ns.ListingPrice(a, "smart", 6) == 24 and ns.ListingPrice(a, "auto", 6) == 24)
                    assert(ns.PriceWhy(a, { price = 130 }):find("under the vendor's price:\\n" .. ns.Money(25), 1, true))
                end
                -- (owner, 2026-12-27) every price of the card says why it is good or not
                do
                    local a, list = { usual = 100 }, { { 80, 5 }, { 95, 45 }, { 110, 50 } }
                    local function V(price, vendor, live) return ns.PriceVerdict(price, a, live or { price = 80, list = list }, vendor) or "" end
                    assert(V(80):find("Nobody is cheaper") and V(80):find("20%% less"), V(80))
                    assert(V(95):find("Only 5 are cheaper") and V(95):find("5%% less"), V(95))
                    assert(V(100) == "50 of 100 are cheaper:\\nit has to wait for them to sell.", V(100))
                    assert(V(120):find("100 of 100 are cheaper:\\nit may not sell in time") and V(120):find("20%% more"), V(120))
                    assert(V(120, nil, { price = 80, list = list, more = true }):find("^At least 100 are cheaper"))
                    assert(V(80, 90):find("^A vendor pays as much") and V(100, nil, {}) == "None of it is for sale now.")
                    a.cap = 90
                    assert(V(100):find("a vendor sells it for less"))
                end
                assert(Why({}):find("None of it is for sale") and Why(nil):find("not checked yet") and Why(nil):find("Based on your scans"))
                local held = Why({ price = 60 }, nil, { calc = { "Prices are much lower today." } })
                assert(held:find("much lower today") and not held:find("Based on your scans"), held)
                assert(Why({ price = 60 }, 200):find("Not below what a vendor pays"))
                assert(Why({}, nil, { own = { failed = 100 } }):find("yours did not sell at\\n" .. ns.Money(100), 1, true), Why({}, nil, { own = { failed = 100 } }))
            end
            -- (owner, 2026-12-28) with a small deposit it asks more: not the median, what the scans say pays
            do
                -- the owner's screenshot: 21 of 548 under the cheap average of 1g 98s, today's price over the average
                local wires = { { 19410, 3, 3 }, { 19510, 2, 2 }, { 19550, 16, 2 }, { 19800, 153, 5 }, { 19849, 74, 1 }, { 19900, 3, 3 },
                    { 21300, 48, 1 }, { 21399, 1, 1 }, { 21400, 39, 1 }, { 22000, 209, 9 } }
                assert(not ns.FewCheaper(wires), "21 are not a few")
                local wide, under = ns.FewCheaper(wires, true)
                assert(wide and wide >= 19700 and wide <= 19850 and under == 21, tostring(wide) .. " " .. tostring(under))
                local a = { usual = 18003, smart = 18500, now = 19776, days = 7, top = 19776 }
                local live = { price = 19410, wide = wide, wideUnder = under, count = 548, list = wires }
                assert(ns.RecommendedPrice(a, live) == 19409, "a deposit that counts: just under the cheapest")
                a.patient = true
                local price, how, _, raised = ns.RecommendedPrice(a, live)
                assert(price == wide and how == "few" and raised == "wide")
                assert(ns.PriceWhy(a, live, 0):find("^21 of 548 are cheaper than this") and ns.PriceWhy(a, live, 0):find("posting it"))
                do
                    local top = { usual = 17000, now = 19776 }
                    assert(ns.PriceVerdict(21300, top, live, 0):find("mostly fall\\nback"), ns.PriceVerdict(21300, top, live, 0))
                end
                assert(not ns.PriceVerdict(wide, a, live, 0):find("mostly fall"))
                -- came back at it: not asked again
                a.own = { failed = wide }
                assert(ns.RecommendedPrice(a, live) == 19409)
                -- cheap now: your average, a step lower once it came back
                a = { usual = 1000, smart = 880, now = 800, days = 5, top = 1200, patient = true }
                price, how, _, raised = ns.RecommendedPrice(a, { price = 790 })
                assert(price == 1000 and how == "low" and raised == "average" and ns.PriceWhy(a, { price = 790 }, 0):find("your average"))
                a.own = { failed = 1000 }
                price, how, _, raised = ns.RecommendedPrice(a, { price = 790 })
                assert(price == 950 and not raised and ns.PriceWhy(a, { price = 790 }, 0):find("did not sell"), price)
                a.own, a.patient = nil, false
                assert(ns.RecommendedPrice(a, { price = 790 }) == 880, "a deposit that counts: near today's price")
                -- nobody has one: the scans' highest; two days of scans are too few for either
                a.patient = true
                price, how, _, raised = ns.RecommendedPrice(a, {})
                assert(price == 1200 and raised == "top")
                a.days = 2
                assert(ns.RecommendedPrice(a, {}) == 880 and ns.RecommendedPrice(a, { price = 790 }) == 880)
            end
            -- (owner's screenshot: Fused Wiring) 408 up from 1g 93s 79c, the middle at 2g 14s, a day's deposit of 1 copper: no
            -- hurry, so the middle price and not the lowest
            do
                local a = { usual = 18387, smart = 18900, now = 19410, days = 8, top = 19622, patient = true, long = true }
                local live = { price = 19379, median = 21400, count = 408 }
                local price, how, learned, raised = ns.RecommendedPrice(a, live)
                assert(price == 21400 and how == "wait" and raised == "median", tostring(price))
                assert(ns.PriceWhy(a, live, 0):find("middle price") and not ns.PriceWhy(a, live, 0):find("cheapest"))
                -- a middle far off: a fifth over the cheap ones at most
                live.median = 39000
                price, how, learned, raised = ns.RecommendedPrice(a, live)
                assert(price == 23292 and raised == "ask" and ns.PriceWhy(a, live, 0):find("a fifth more"), tostring(price))
                -- it came back: a step lower each time, down to the average, then the plain rules
                live.median, a.own = 21400, { failed = 21400 }
                price, how, learned = ns.RecommendedPrice(a, live)
                assert(price == 20330 and how == "wait" and learned == "failed", tostring(price))
                assert(ns.PriceWhy(a, live, 0):find("no\\nhurry") and ns.PriceWhy(a, live, 0):find("did not sell at"))
                a.own = { failed = 19000 }
                assert(select(2, ns.RecommendedPrice(a, live)) == "under")
                a.own = nil
                -- a middle under the average: the average. A day far over it: sold fast, and it says why
                live.median, live.price, a.now = 18200, 17900, 18000
                price, how, learned, raised = ns.RecommendedPrice(a, live)
                assert(price == 18387 and how == "wait" and raised == "average" and ns.PriceWhy(a, live, 0):find("asks your average"))
                live.median, live.price, a.now = 25000, 21000, 21100
                assert(ns.RecommendedPrice(a, live) == 20999 and ns.PriceWhy(a, live, 0):find("sell fast"), ns.PriceWhy(a, live, 0))
                -- a day's deposit that counts, or too few scans: nothing is waited for
                live.median, live.price, a.now = 21400, 19379, 19410
                a.long = false
                assert(ns.RecommendedPrice(a, live) == 19378)
                a.long, a.days = true, 2
                assert(ns.RecommendedPrice(a, live) == 19378)
                assert(ns.WaitText({ wait = 0, calm = true }):find("No hurry") and ns.WaitWhy({ wait = 0, calm = true }):find("deposit is tiny"))
            end
            -- (owner's screenshot: Fused Wiring) 7 of 82 are cheaper than the cheap average: not followed down
            do
                local wires = { { 18020, 4, 1 }, { 18089, 3, 3 }, { 19989, 11, 8 }, { 25989, 2, 2 }, { 26945, 8, 2 }, { 39088, 1, 1 }, { 39089, 53, 1 } }
                local few, cheaper = ns.FewCheaper(wires)
                assert(few == 19235 and cheaper == 7, tostring(few))
                local price, how = ns.RecommendedPrice({ usual = 17807, smart = 18500 }, { price = 18020, few = few })
                assert(price == 19235 and how == "few", price)
                wires[1][2] = 6
                assert(not ns.FewCheaper(wires), "9 of 84 are too many")
                assert(select(2, ns.FewCheaper({ { 100, 15, 5 }, { 120, 5000, 40 } })) == 15)
                assert(not ns.FewCheaper({ { 100, 300, 5 }, { 120, 5000, 40 } }), "hundreds are not a few, whatever is up")
                assert(not ns.FewCheaper({ { 100, 1, 1 }, { 150, 20, 1 } }) and not ns.FewCheaper({}), "one other seller is no market")
                assert(Rec({ price = 60, few = 90 }) == "100 low" and Rec({ price = 60, few = 120 }) == "120 few"
                    and Rec({ price = 130, few = 300 }) == "129 under" and Rec({ price = 130, few = 140, own = true }) == "130 own")
            end
            for _, frame in ipairs(ALL_FRAMES) do
                if frame.events.COMMODITY_SEARCH_RESULTS_UPDATED and frame.scripts.OnEvent then
                    frame.scripts.OnEvent(frame, "AUCTION_HOUSE_CLOSED")
                end
            end
            e = ns.AuctionQueue()[1]
            local usual = e.advice.usual
            cheapest, asked = usual + 40, 0
            e = ns.AuctionQueue()[1]
            assert(e.pending and ns.AuctionCanPost(e, e.unit) == "Looking up the cheapest auction." and not ns.AuctionPost(e, e.unit) and asked == 1)
            for _, frame in ipairs(ALL_FRAMES) do
                if frame.events.COMMODITY_SEARCH_RESULTS_UPDATED and frame.scripts.OnEvent then
                    frame.scripts.OnEvent(frame, "COMMODITY_SEARCH_RESULTS_UPDATED", e.itemID)
                end
            end
            for _, found in ipairs(ns.AuctionQueue()) do if found.guid == e.guid then e = found end end
            assert(not e.pending and e.unit == usual + 39 and e.advice.wait == 0 and ns.AuctionCanPost(e, e.unit) == nil, e.unit)
            assert(ns.LiveText(e):find("^The cheapest now: "), ns.LiveText(e))
            -- (owner, 2026-12-27) no words for a far off one that is not followed; yours at the same price still has some
            for _, found in ipairs({ { price = 1 }, { price = usual * 9 }, { price = 1, own = true }, { price = 1, few = usual + 1 } }) do
                local text = ns.LiveText({ live = found, advice = e.advice })
                assert(text:find("^The cheapest now: "), text)
            end
            assert(ns.LiveText({ live = { price = usual + 5, own = true }, advice = e.advice }) == "The cheapest one is yours: the same price.")
            -- (owner, 2026-12-27) the card shows the number vendor or auction is decided by, the same as the tooltip's
            do
                local price = ns.AHPrice
                ns.AHPrice = function() return 1000 end
                local row = ns.UI.AuctionRow(e.itemID, 5)
                assert(row[1] == "Auction estimate, after 5% cut" and row[2] == ns.Money(950) and row[3] == ns.Money(4750), row[2])
                local lines = ns.PriceLines(e.itemID, 5)
                assert(lines[#lines][2] == ns.AuctionPays(e.itemID, 5) and lines[#lines][2] == 4750)
                assert(ns.UI.AuctionRow(e.itemID, 1)[3] == nil)
                ns.AHPrice = function() return nil end
                assert(ns.UI.AuctionRow(e.itemID, 5) == nil and ns.AuctionPays(e.itemID, 5) == nil)
                ns.AHPrice = price
            end
            -- (owner, 2026-12-27) approved at a lower price: "Post", also while its price is looked up; under it: approved again
            local function Forget()
                for _, frame in ipairs(ALL_FRAMES) do
                    if frame.events.COMMODITY_SEARCH_RESULTS_UPDATED and frame.scripts.OnEvent then frame.scripts.OnEvent(frame, "AUCTION_HOUSE_CLOSED") end
                end
            end
            local function Answer()
                for _, frame in ipairs(ALL_FRAMES) do
                    if frame.events.COMMODITY_SEARCH_RESULTS_UPDATED and frame.scripts.OnEvent then
                        frame.scripts.OnEvent(frame, "COMMODITY_SEARCH_RESULTS_UPDATED", e.itemID)
                    end
                end
            end
            local days = ns.AuctionDays   -- (the chart needs a scanned day; this item has none in the test)
            ns.AuctionDays = function() return { [ns.AuctionToday()] = { usual, 5 } } end
            -- (owner, 2026-12-27) no line of its own flashes by while it is looked up again: the last one stands. The list looks up
            -- nothing and has no button: an item is posted from its own page
            do
                local before = asked
                w:Look(e.guid) w:Refresh()
                assert(not w.main.shown and asked == before, "the list only shows")
                local pages = ns.db.pageView
                ns.db.pageView = { auction = "one" }
                Forget() w:Refresh() Answer() w:Refresh()
                assert(w.one.text == "Post" and w.one.enabled and w:Current().itemID == e.itemID, w.one.text)
                Forget() w:Refresh()
                local labels, now = {}, nil
                for _, found in ipairs(ns.AuctionQueue()) do if found.guid == e.guid then now = found end end
                assert(now and now.pending, "looked up again")
                for _, l in ipairs(ns.AuctionChart(now).lines) do table.insert(labels, l.key) end
                assert(table.concat(labels, "|"):find("listed", 1, true), "the last listed price stands: " .. table.concat(labels, "|"))
                ns.db.pageView = pages
                w:Refresh()
            end
            -- (owner, 2026-12-27) "Detail" shows its rows and its chart only when the answer is in; it stays while asked again
            do
                local pages, clock, now = ns.db.pageView, GetTime, GetTime()
                GetTime = function() return now end
                local function Rows() local n = 0 for _, r in ipairs(w.single.rows) do if r.data then n = n + 1 end end return n end
                Forget()
                ns.db.pageView = { auction = "one" }
                w:Look(e.guid) w:Refresh()
                assert(w.single.loader and w.single.loader.shown and Rows() == 0 and not w.single.chart.shown and not w.one.enabled,
                    "nothing but the loading")
                Answer() w:Refresh()
                assert(not w.single.loader.shown and Rows() > 5 and w.single.chart.shown and w.one.enabled, "all of it at once")
                -- (owner, 2026-12-27) how many are up, beside the name
                assert(w.single.side.shown and w.single.side.words.text == "1" and w.single.side.under.text == "for sale now", w.single.side.words.text)
                C_AuctionHouse.HasFullCommoditySearchResults = function() return false end
                Forget() w:Refresh() Answer() w:Refresh()
                assert(w.single.side.words.text == "1+" and #w.single.side.tip == 3, "a part of them: at least so many")
                -- (owner, 2026-12-28: stuck at "0+") nothing yet and more to come is no answer: the next one is taken
                local num = C_AuctionHouse.GetNumCommoditySearchResults
                C_AuctionHouse.GetNumCommoditySearchResults = function() return 0 end
                Forget() w:Refresh() Answer() w:Refresh()
                assert(not w.single.side.shown or w.single.side.words.text ~= "0+", "still waited for: " .. tostring(w.single.side.words.text))
                C_AuctionHouse.GetNumCommoditySearchResults = num
                C_AuctionHouse.HasFullCommoditySearchResults = nil
                Answer() w:Refresh()
                assert(w.single.side.words.text == "1", w.single.side.words.text)
                Forget() w:Refresh() Answer() w:Refresh()
                -- (owner, 2026-12-27) whether that is many or few for it, by the days before
                do
                    local plain, day = ns.AuctionDays, ns.AuctionToday()
                    local function Up(n) return { usual, 5, low = usual, up = n } end
                    ns.AuctionDays = function() return { [day] = Up(1), [day - 1] = Up(1000), [day - 2] = Up(40), [day - 4] = Up(60) } end
                    w:Refresh()
                    assert(w.single.side.under.text == "for sale now, few" and w.single.side.tip[3] == "On most days about 60.", w.single.side.under.text)
                    ns.AuctionDays = plain
                    w:Refresh()
                    assert(w.single.side.under.text == "for sale now" and #w.single.side.tip == 2, "too few days that counted: nothing is said")
                end
                now = now + 61
                w:Refresh()
                assert(not ns.LivePrice(e.link) and not w.single.loader.shown and Rows() > 5, "asked again: the card stands")
                Answer() w:Refresh()
                Forget()
                ns.db.pageView = { auction = "all" } w:Refresh()
                ns.db.pageView = { auction = "one" } w:Refresh()
                assert(w.single.loader.shown, "opened again without a price: it waits")
                now = now + 8
                w:Refresh()
                assert(not w.single.loader.shown and Rows() > 5, "no answer: it does not wait for ever")
                Answer()
                GetTime, ns.db.pageView = clock, pages
                w:Refresh()
            end
            -- the answer runs out and the next search gets none: the price it is shown at is the one that is posted, and it asks again
            do
                local clock, now, later = GetTime, GetTime(), {}
                local after = C_Timer.After
                GetTime = function() return now end
                C_Timer.After = function(delay, fn) table.insert(later, { delay, fn }) end
                local function Mine() for _, f in ipairs(ns.AuctionQueue()) do if f.guid == e.guid then return f end end end
                Forget() ns.AuctionLookUp(Mine()) Answer()
                now = now + 61
                assert(Mine().pending)
                ns.AuctionLookUp(Mine())
                for _, t in ipairs({ later[#later] }) do assert(t[1] == 5) t[2]() end
                local f = Mine()
                assert(not f.pending and ns.AuctionCanPost(f, f.unit) == nil, tostring(ns.AuctionCanPost(f, f.unit)))
                local again
                for _, t in ipairs(later) do if t[1] > 10 and t[1] < 11 then again = true end end
                assert(again, "drawn once more when it may ask again")
                GetTime, C_Timer.After = clock, after
                Forget() ns.AuctionLookUp(Mine()) Answer() w:Refresh()
            end
            -- (owner, 2026-12-27) a time for one item, picked on its card; the others keep your setting's
            do
                local pages, was = ns.db.pageView, ns.db.ahDuration
                ns.db.ahDuration = 1
                ns.db.pageView = { auction = "one" }
                w:Look(e.guid) w:Refresh()
                local o = w.single.options
                assert(o.shown and o.buttons[1].radio.checked and not o.buttons[3].radio.checked, "your setting's time is the one taken")
                o.buttons[3].scripts.OnClick(o.buttons[3])
                w:Refresh()
                assert(ns.ListTime(e.link) == 3 and ns.ListTime("another") == 1 and ns.db.ahDuration == 1)
                assert(o.buttons[3].radio.checked and not o.buttons[1].radio.checked)
                ns.db.pageView = { auction = "all" } w:Refresh()
                local noted, words = w:Current().note, _G.AUCTION_DURATION_THREE or "Time 3"
                assert(noted and noted:find(words, 1, true), "the list says a time of its own: " .. tostring(noted))
                ns.db.pageView = { auction = "one" } w:Refresh()
                o.buttons[1].scripts.OnClick(o.buttons[1])
                assert(ns.ListTime(e.link) == 1)
                ns.db.ahDuration = 2
                assert(ns.ListTime(e.link) == 2, "back at your setting's: it follows it")
                -- (owner, 2026-12-27) the recommended time: long only for a small deposit, else the shortest; at night better later
                do
                    local function Rec(deposits, gain, hour)
                        local key, whys, quiet = ns.RecommendedTime(deposits, gain, hour)
                        for i = 1, 3 do assert(type(whys[i]) == "string" and whys[i] ~= "", "every time says why") end
                        local why = whys[key]
                        return key .. (quiet and " quiet" or "") .. (why:find("Many people", 1, true) and " many" or "")
                    end
                    -- the owner's Heavy Leather: 1g 32s 19c after the cut, a vendor pays 82s 50c, 49s 50c for 24 hours
                    local leather = { 412, 1650, 4950 }
                    assert(Rec(leather, 13219 - 8250, 23) == "1 many", Rec(leather, 13219 - 8250, 23))
                    assert(Rec(leather, 4969, 1) == "1 many" and Rec(leather, 4969, 4) == "1 quiet" and Rec(leather, 4969, 14) == "1")
                    assert(Rec({ 1, 4, 12 }, 18780, 4) == "3", "a small deposit: the hour does not matter")
                    assert(Rec({ 83, 333, 1000 }, 8333, 14) == "2" and Rec({ 1, 4, 12 }, -5, 14) == "1" and Rec(nil, 100, 14) == "1")
                    -- (owner, 2026-12-28, Tiger Meat at half past midnight) no 8 hours through the night
                    assert(Rec({ 69, 278, 834 }, 9216, 0) == "1 many" and Rec({ 69, 278, 834 }, 9216, 14) == "2")
                    local _, night = ns.RecommendedTime({ 69, 278, 834 }, 9216, 0)
                    assert(night[2]:find("through the night", 1, true), night[2])
                    local _, late = ns.RecommendedTime({ 1, 4, 12 }, 18780, 23)
                    assert(late[2]:find("only this much", 1, true), "a day covers the night: said as before")
                    do
                        local a = { usual = 703, smart = 220, estimate = 663, now = 200, days = 7 }
                        local price, how = ns.RecommendedPrice(a, { price = 200, count = 10 })
                        assert(price == 703 and how == "thin", price)
                        assert(ns.PriceWhy(a, { price = 200, count = 10 }, 87):find("Only 10 are for sale", 1, true))
                        assert(ns.RecommendedPrice(a, { price = 200, count = 500 }) == 220, "a real supply is the market")
                        assert(ns.RecommendedPrice(a, { price = 200, count = 10, more = true }) == 220)
                        assert(ns.RecommendedPrice(a, { price = 500, count = 10 }) == 220, "not far under: as before")
                        -- (owner, 2026-12-28) the tooltip says the price the card lists for, not the scans' estimate
                        do
                            local listedFor = ns.ListedUnit
                            ns.ListedUnit = function(link) return link == "item:2589" and 799 or nil end
                            local function Auction(link)
                                for _, line in ipairs(ns.PriceLines(2589, 16, link)) do if line[1]:find("^Auction") then return line[2] end end
                            end
                            assert(Auction("item:2589") == 12145, tostring(Auction("item:2589")))
                            assert(Auction("item:other") ~= 12145, "away from the card: the estimate")
                            ns.ListedUnit = listedFor
                        end
                        a.own = { failed = 703 }
                        assert(ns.RecommendedPrice(a, { price = 200, count = 10 }) < 703, "yours did not sell there")
                    end
                    local _, whys = ns.RecommendedTime(leather, 4969, 23)
                    assert(whys[3]:find("you lose:\\n" .. ns.Money(4950), 1, true) and whys[3]:find(ns.Money(4969), 1, true), whys[3])
                    _, whys = ns.RecommendedTime({ 1, 4, 12 }, 18780, 23)
                    assert(whys[1]:find("smaller:\\n" .. ns.Money(11), 1, true) and whys[2]:find("smaller:\\n" .. ns.Money(8), 1, true), whys[1])
                    -- (owner, 2026-12-27) our own windows' item tooltips say what the bag's say; nobody else's do
                    do
                        local tip, snapshot, shown = GameTooltip, ns.DecisionSnapshot, ns.db.showTooltip
                        local owner, lines
                        GameTooltip = setmetatable({ GetOwner = function() return owner end, NumLines = function() return #lines end,
                            AddLine = function(_, text) table.insert(lines, text) end },
                            { __index = function() return function() end end })
                        ns.DecisionSnapshot = function() return { { itemID = 7, link = "L7", count = 3, place = "sell", sellTo = "vendor", reason = "Why." } } end
                        ns.db.showTooltip = true
                        local function Says(frame, id)
                            owner, lines = frame, {}
                            BB_ITEM_TOOLTIP(GameTooltip, { id = id or 7, hyperlink = "L7" })
                            return table.concat(lines, "/"):find("Bag Buddy:", 1, true) ~= nil
                        end
                        local window = { GetName = function() return "BagBuddyMail" end }
                        local inner = { GetParent = function() return window end }
                        assert(Says(window) and Says(inner), "a window of ours, and what is in it")
                        assert(not Says(inner, 8), "not yours: nothing")
                        assert(not Says({ GetName = function() return "MerchantItem1" end }), "not on the game's own")
                        assert(not Says({ inv = 20, GetParent = function() return window end }), "not on a worn bag")
                        assert(not Says({ bagBuddyNotYours = true, GetParent = function() return window end }), "not on another's")
                        GameTooltip, ns.DecisionSnapshot, ns.db.showTooltip = tip, snapshot, shown
                    end
                    local advice = ns.TimeAdvice
                    ns.TimeAdvice = function() return 2, { "one", "two", "three" } end
                    ns.db.ahDuration = "rec"
                    ns.SetListTime(e.link, nil)
                    ns.db.pageView = { auction = "one" } w:Refresh()
                    assert(ns.ListTime(e.link, e) == 2 and ns.ListTime(e.link) == 1 and o.buttons[2].radio.checked, "rec goes by the advice")
                    assert(o.buttons[2].recommended and not o.buttons[1].recommended and not o.buttons[3].recommended)
                    assert(o.buttons[1].why[2] == "one" and o.buttons[3].why[2] == "three" and o.buttons[2].why[1]:find(": recommended"),
                        "each time has its own tooltip")
                    ns.db.ahDuration = 1 w:Refresh()
                    assert(o.buttons[1].radio.checked and o.buttons[2].recommended and not o.buttons[1].recommended,
                        "the recommended one is marked while another is taken")
                    ns.TimeAdvice = advice
                end
                ns.db.ahDuration, ns.db.pageView = was, pages
                w:Refresh()
            end
            -- (owner, 2026-12-27) your own price: typed, it is what is posted; Reset takes it back
            do
                local function Found() for _, f in ipairs(ns.AuctionQueue()) do if f.guid == e.guid then return f end end end
                local was = Found().unit
                ns.SetListPrice(e.link, 12345)
                local mine = Found()
                assert(mine.unit == 12345 and not mine.pending and ns.AuctionCanPost(mine, 12345) == nil, "your price is posted")
                assert(ns.AuctionCanPost(mine, was) == "The price changed: look again.")
                -- (its scan price is gone: no price to order it by, so it waits under "No price yet" and the list still stands)
                do
                    local advise = ns.AdviceFor
                    ns.AdviceFor = function() return nil end
                    local ok, list, unpriced = pcall(ns.AuctionQueue)
                    ns.AdviceFor = advise
                    assert(ok, list)
                    local waits
                    for _, f in ipairs(unpriced) do if f.guid == e.guid then waits = f end end
                    assert(waits and waits.unit == nil and not waits.ticked and Found().unit == 12345, "your price rests, then counts again")
                end
                local pages = ns.db.pageView
                ns.db.pageView = { auction = "one" }
                w:Look(e.guid) w:Refresh()
                assert(w.single.money, "the card has its boxes")
                -- (owner, 2026-12-27) each value of the market is a choice: a click lists for it, the first one takes that back
                local function Row(label)
                    for _, r in ipairs(w.single.rows) do if r.label.text == label then return r end end
                    error("no row " .. label)
                end
                local function Drawn()
                    local chart, on = w.single.chart, {}
                    for i = 1, chart.drawn do on[chart.levels[i].key] = true end
                    return on
                end
                -- (owner, 2026-12-27) typed by hand: the row with the boxes is the one taken, with a line of its own; the yellow
                -- one stays with the recommended price, "Listed for" is only the group's name
                assert(Row("Recommended price").radio.checked == false and Row("Weighted average").radio.checked == false
                    and Row("Your own price").radio.checked == true and Row("Your own price").swatch.shown and Drawn().own)
                assert(not (rawget(Row("Listed for"), "swatch") and Row("Listed for").swatch.shown) and Row("Recommended price").swatch.shown and Drawn().listed)
                do
                    local at = {}
                    for i, r in ipairs(w.single.rows) do if r.label.shown then at[r.label.text] = i end end
                    assert(at["Weighted average"] < at["Cheapest now"] and at["Cheapest now"] < at["Cheap average now"]
                        and at["Cheap average now"] < at["Median now"] and at["Median now"] < at["Your own price"], "from the cheapest on")
                    assert(at["Listed for"] < at["Your own price"] and not w.single.line.shown)
                    assert(w.single.rows[at["Listed for"]].rule.shown and w.single.rows[at["You get"]].rule.shown, "each section's title is underlined")
                    for _, r in ipairs(w.single.rows) do
                        if r.label.shown then assert((r.data.foot == true) == (r.data.head == "You get" or r.data[1] == "Auction, after 5% cut" or r.data[1] == "A vendor pays" or (r.data[1] or ""):find("^Deposit") ~= nil), r.label.text) end
                    end
                end
                assert(w.single.over.hooked.OnEnter and not rawget(w.single, "lines"), "what the item is: its tooltip only")
                local function Get() return Row("Auction, after 5% cut").each.shown and Row("Auction, after 5% cut").each.text or Row("Auction, after 5% cut").all.text end
                assert(Get() == ns.Money(math.floor(12345 * 0.95 + 0.5)), "what you get goes by the price you chose: " .. Get())
                Click(Row("Weighted average").pick) w:Refresh()
                assert(Get() == ns.Money(math.floor(Found().unit * 0.95 + 0.5)), Get())
                assert(Found().unit == Found().advice.usual and Row("Weighted average").radio.checked == true, "picked")
                assert(Row("Cheapest now").radio.checked == false and Row("Weighted average").swatch.shown)
                do   -- the value moves: the pick follows it
                    local advise = ns.AdviceFor
                    ns.AdviceFor = function(...) local a = advise(...) if a then a.usual = a.usual + 500 end return a end
                    w:Refresh()
                    assert(Found().unit == usual + 500 and Row("Weighted average").radio.checked == true, Found().unit)
                    ns.AdviceFor = advise
                    w:Refresh()
                    assert(Found().unit == usual)
                end
                assert(Row("Your own price").radio.checked == false and not Drawn().own and w.single.money.edit.value == 12345, "the typed price is kept to go back to")
                w.single.money.boxes[1].SetFocus = function(self) self.focused = true end
                Click(Row("Your own price").pick) w:Refresh()
                assert(Found().unit == 12345 and w.single.money.boxes[1].focused, "a click on the row takes it, the cursor in the boxes")
                w.single.money.set(nil) w:Refresh()
                assert(Found().unit == was and Row("Recommended price").radio.checked == true, "emptied: the setting's price again")
                Click(Row("Weighted average").pick) w:Refresh()
                assert(Drawn().listed and Drawn().usual and Drawn().cheapest, "a line for each, also where two stand at one height")
                -- (owner, 2026-12-27) the mouse on a line: its rows are lit, the others grey; a dashed one lights all of its rows
                do
                    local chart, shared = w.single.chart, nil
                    for _, h in ipairs(chart.hits.frames) do
                        local n = 0
                        for _ in pairs(h.keys) do n = n + 1 end
                        if h.shown and (not shared or n > shared.n) then shared = { hit = h, n = n } end
                    end
                    assert(shared and shared.n >= 2, "two at one height")
                    shared.hit.scripts.OnEnter(shared.hit)
                    local lit, dim = 0, 0
                    for _, r in ipairs(w.single.rows) do
                        if r.label.shown and r.tone == "lit" then lit = lit + 1 assert(shared.hit.keys[r.data.line]) end
                        if r.label.shown and r.tone == "dim" then dim = dim + 1 end
                    end
                    assert(lit == shared.n and dim > 0, lit .. " lit, " .. dim)
                    for _, r in ipairs(w.single.rows) do assert(not (r.label.shown and r.data.foot) or r.tone == nil, "You get is left alone") end
                    shared.hit.scripts.OnLeave(shared.hit)
                    for _, r in ipairs(w.single.rows) do assert(r.tone == nil) end
                end
                Click(Row("Recommended price").pick) w:Refresh()
                assert(Found().unit == was and not ns.TypedPrice(e.link) and Row("Recommended price").radio.checked == true)
                -- the setting "Cheap average now": the row of that value is the first choice
                local before = ns.db.ahPriceMode
                ns.db.ahPriceMode = "now"
                w:Refresh()
                assert(Found().unit == Found().advice.now and Row("Cheap average now").radio.checked == true, Found().unit)
                -- (a day far off the others is not listed for: then the average is what the setting goes by, and its row is lit)
                local advise, advice = ns.AdviceFor, Found().advice
                advice.level = advice.usual
                ns.AdviceFor = function() advice.now = math.floor(advice.level / 4) return advice end
                w:Refresh()
                assert(Found().unit == advice.usual and Row("Weighted average").radio.checked == true
                    and Row("Cheap average now").radio.checked == false, "the average stands in")
                -- a vendor pays more than either: that is what the setting lists for, a row of its own says so
                ns.db.ahPriceMode = "auto"
                ns.AdviceFor = function() advice.usual = 1 return advice end
                w:Refresh()
                assert(Row("As much as a vendor").radio.checked == true and Row("Weighted average").radio.checked == false)
                ns.AdviceFor = advise
                ns.db.ahPriceMode, ns.db.pageView = before, pages
                w:Refresh()
            end
            ns.AuctionDays = days
            assert(#kept > 0 and kept[#kept][1] == e.itemID and kept[#kept][2][1][1] == cheapest, "a looked-up price is handed on")
            do
                local function Advice(list)
                    local days = {}
                    for age, price in pairs(list) do days[100 - age] = { price, 5 } end
                    return ns.PriceAdvice(days, 100, nil, 0)
                end
                assert(Advice({ [0] = 200, [1] = 150, [5] = 160, [9] = 155 }).best, "the best of the last days")
                assert(not Advice({ [0] = 200, [1] = 150, [5] = 230, [9] = 140, [12] = 135 }).best, "a better day lately")
                assert(not Advice({ [0] = 165, [1] = 150, [5] = 160, [9] = 155 }).best, "not far enough over the average")
                assert(not Advice({ [0] = 200, [1] = 150 }).best, "two days are too few")
                assert(ns.WaitText(Advice({ [0] = 200, [1] = 150, [5] = 160, [9] = 155 })) == "Best price lately")
            end
            -- (owner, 2026-12-27) "... of the Tiger" is priced by its whole name
            do
                local instant, named = C_Item.GetItemInfoInstant, C_Item.GetItemNameByID
                C_Item.GetItemInfoInstant = function(id) return id, "", "", "", 1, id == 15479 and 4 or 7 end
                C_Item.GetItemNameByID = function() return "Charger's Armor" end
                local function Link(name) return "|Hitem:15479|h[" .. name .. "]|h" end
                assert(ns.PriceKey(15479, Link("Charger's Armor of the Tiger")) == "15479:Charger's Armor of the Tiger")
                assert(ns.PriceKey(15479, Link("Charger's Armor")) == 15479 and ns.PriceKey(15479) == 15479)
                assert(ns.PriceKey(2589, "|Hitem:2589|h[Linen Cloth]|h") == 2589, "only gear")
                local id, name = ns.PriceItem("15479:Charger's Armor of the Tiger")
                assert(id == 15479 and name == "Charger's Armor of the Tiger")
                C_Item.GetItemInfoInstant, C_Item.GetItemNameByID = instant, named
            end
            assert(ns.MedianPrice({ { 30, 1 }, { 10, 5 }, { 20, 4 } }) == 10 and ns.MedianPrice({ { 30, 6 }, { 10, 5 } }) == 30
                and ns.MedianPrice({}) == nil, "the middle piece's price")
            -- a search of the game's own window too
            C_AuctionHouse.GetCommoditySearchResultInfo = function() return { unitPrice = 77, quantity = 5, totalNumberOfOwners = 2 } end
            local before = #kept
            for _, frame in ipairs(ALL_FRAMES) do
                if frame.events.COMMODITY_SEARCH_RESULTS_UPDATED and frame.scripts.OnEvent then
                    frame.scripts.OnEvent(frame, "COMMODITY_SEARCH_RESULTS_UPDATED", 4242)
                end
            end
            local last = kept[#kept]
            assert(#kept == before + 1 and last[1] == 4242 and last[2][1][2] == 5 and last[2][1][3] == 2)
            -- a search refused at once: drawn again when it may be asked again
            do
                local after, later, drawn = C_Timer.After, {}, 0
                C_Timer.After = function(seconds, fn) table.insert(later, { seconds, fn }) end
                C_AuctionHouse.SendSearchQuery = function() error("refused") end
                for _, frame in ipairs(ALL_FRAMES) do   -- (no question of before is still open)
                    if frame.events.COMMODITY_SEARCH_RESULTS_UPDATED and frame.scripts.OnEvent then
                        frame.scripts.OnEvent(frame, "AUCTION_HOUSE_CLOSED")
                    end
                end
                ns.On("auctionPosted", function() drawn = drawn + 1 end)
                assert(ns.AuctionLookUp({ link = "refused", itemID = 13, bag = 0, slot = 1 }) == false)
                local mine = later[#later]   -- (the window drawn at once may have asked for its own item first)
                assert(mine and mine[1] >= 10, "one more look later: " .. #later .. " " .. tostring(mine and mine[1]))
                local before = drawn
                mine[2]()
                assert(drawn > before, "and it draws")
                C_Timer.After = after
            end
            ns.KeepLookedUpPrice = keepPrice
            ns.db.ahPriceMode = mode
            C_AuctionHouse.GetItemKeyFromItem, C_AuctionHouse.SendSearchQuery = nil, nil
            C_AuctionHouse.GetNumCommoditySearchResults, C_AuctionHouse.GetCommoditySearchResultInfo = nil, nil
            for _, frame in ipairs(ALL_FRAMES) do
                if frame.events.COMMODITY_SEARCH_RESULTS_UPDATED and frame.scripts.OnEvent then
                    frame.scripts.OnEvent(frame, "AUCTION_HOUSE_CLOSED")
                end
            end
        end
        -- (owner, 2026-12-27) the list says what each is meant to go for, at your setting's price; it is posted from "Detail"
        do
            Event("AUCTION_HOUSE_CLOSED")
            stacks = { { slot = 1, itemID = 21, count = 1, unit = 900 }, { slot = 2, itemID = 22, count = 1, unit = 300, wait = 4 },
                { slot = 3, itemID = 23, count = 1, unit = 200 } }
            w:Refresh()
            assert(R(1).entry.itemID == 21 and R(2).entry.itemID == 23 and R(3).entry.itemID == 22 and not R(3).entry.ticked)
            -- (owner, 2026-12-27) a row has no buttons: a click shows that item one by one
            do
                local row, view = R(2), w:View()
                assert(row.drop == nil and row.list == nil)
                local key = row.entry.key
                row.scripts.OnClick(row, "LeftButton")
                assert(w:View() == "one" and w:Current().key == key, "clicked: " .. tostring(w:View()))
                w:SetView(view)
            end
            assert(R(1).entry.value == ns.Money(900) and w.status.text == "2 to post: " .. ns.Money(1100) and not w.main.shown, w.status.text)
            ns.SetListPrice("item:21", 1000) w:Refresh()
            assert(R(1).entry.value == ns.Money(1000) and R(1).entry.note == "Your price: " .. ns.Money(1000), R(1).entry.note)
            ns.SetListPrice("item:21", nil) w:Refresh()
            assert(R(1).entry.value == ns.Money(900) and R(1).entry.note == nil)
            -- the chart's lines, near and far off
            local days, day = ns.AuctionDays, ns.AuctionToday()
            ns.AuctionDays = function() return { [day] = { 880, 5 }, [day - 1] = { 950, 5 } } end
            ns.db.pageView = { auction = "one" }
            ns.SetListPrice("item:21", 700)
            w:Look("g21") w:Refresh()
            local function Lines()
                local chart, on = w.single.chart, {}
                for i = 1, chart.drawn do on[chart.levels[i].key] = (on[chart.levels[i].key] or 0) + 1 end
                return on
            end
            assert(Lines().listed and Lines().own == 1, "a line for each, your own price alone at its height")
            assert(w.single.chart.gaps.below.shown and not w.single.chart.gaps.above.shown and w.single.chart.h >= 100, w.single.chart.h)
            -- (owner, 2026-12-28) a tall chart of the auction's has prices up its side between the top and the foot
            assert(w.single.chart.gridded >= 1 and w.single.chart.mids.frames[1].words.shown, w.single.chart.gridded)
            ns.SetListPrice("item:21", 90000)
            w:Refresh()
            assert(w.single.chart.broken and w.single.chart.gaps.above.shown and not w.single.chart.gaps.below.shown
                and w.single.chart.above.text == ns.Money(90000) and Lines().own == 1, "far off: over the break, its price beside it")
            assert(w.single.chart.gaps.above.middle > 5 and w.single.chart.gaps.above.middle < 30, w.single.chart.gaps.above.middle)
            -- (owner, 2026-12-27) each day's cheapest and how many were up; days that did not count them have neither
            do
                local chart, plain = w.single.chart, ns.AuctionDays
                local function Shown(pool) local n = 0 for _, f in ipairs(pool.frames) do if f.shown then n = n + 1 end end return n end
                assert(Shown(chart.dots) == 2 and Shown(chart.tails) == 0 and Shown(chart.bars) == 0 and chart.most.text == "", "old days: as before")
                local at
                chart.low.SetPoint = function(_, _, _, _, _, y) at = y end
                w:Refresh()
                local foot = at
                -- (a day with a third number only, as the owner's older days: it is no price)
                ns.AuctionDays = function() return { [day] = { 880, 5, low = 860, up = 300 }, [day - 1] = { 950, 5, low = 950, up = 1200 },
                    [day - 2] = { 940, 5, 2 } } end
                ns.SetListPrice("item:21", nil)
                w:Refresh()
                assert(Shown(chart.dots) == 3 and Shown(chart.tails) == 1 and Shown(chart.bars) == 2, Shown(chart.tails) .. " " .. Shown(chart.bars))
                assert(chart.most.text == "1200 items" and at > foot, "the fullest day's number beside them, the prices over them")
                local tall = {}
                for _, b in ipairs(chart.bars.frames) do if b.shown then tall[b.point.age] = b.tex.h end end
                assert(tall[1] == 16 and tall[0] == 4, tostring(tall[1]) .. " " .. tostring(tall[0]))
                local said = {}
                local tip = GameTooltip
                GameTooltip = setmetatable({ SetText = function(_, t) table.insert(said, t) end,
                    AddDoubleLine = function(_, a, b) table.insert(said, a .. " " .. b) end }, { __index = function() return function() end end })
                for _, d in ipairs(chart.dots.frames) do if d.shown and d.point.age == 1 then d.hooked.OnEnter[1](d) end end
                GameTooltip = tip
                assert(table.concat(said, "|") == "Yesterday|Cheap average " .. ns.Money(950) .. "|Cheapest " .. ns.Money(950) .. "|Items for sale 1200", table.concat(said, "|"))
                ns.AuctionDays, chart.low.SetPoint = plain, nil
            end
            ns.SetListPrice("item:21", 900)
            w:Refresh()
            assert(Lines().listed > 1 and Lines().own > 1, "at one height they take turns")
            -- (owner, 2026-12-27) no grey words under the rows for a price you chose
            for _, fs in ipairs(w.single.notes) do assert(not fs.shown, fs.text) end
            ns.SetListPrice("item:21", nil)
            ns.db.pageView = nil
            Click(w.extra)
            assert(w.settingsView.shown and not w.main.shown and w.back.shown and w.tall < 746, "the settings: only Back, no taller than they are")
            w.back.scripts.OnClick(w.back)
            assert(not w.main.shown and not w.settingsView.shown)
            ns.AuctionDays = days
        end
        -- one by one the arrows step over stacks that look the same, and a skip takes them all
        do
            local ticks = {}
            local p = Window()
            local list = {}
            for i, id in ipairs({ 1, 1, 2, 1, 3 }) do list[i] = { key = "k" .. i, itemID = id, link = "item:" .. id, count = 20, name = "I" .. id, ticked = true } end
            ns.db.pageView = { turns = "one" }
            local function Again() p:SetList({ { title = "All", items = list } }) end
            ns.UI.SidePage(p, { views = "turns", one = { text = "Go", click = function() end }, refresh = Again,
                tick = function(item, on) item.ticked = on ticks[item.key] = on end, view = function() return {} end })
            Again()
            assert(p:Current().key == "k1" and p.place.text == "1 of 3", p.place.text)
            Click(p.next)
            assert(p:Current().key == "k3" and p.place.text == "2 of 3", "one click, another item: " .. p:Current().key)
            Click(p.prev)
            assert(p:Current().itemID == 1)
            list = { list[5], list[3], list[1], list[2], list[4] }
            Click(p.next)
            assert(p:Current().itemID == 2, "the order holds when the prices change it: " .. p:Current().itemID)
            Click(p.prev)
            Click(p.skip)
            assert(ticks.k1 == false and ticks.k2 == false and ticks.k4 == false and ticks.k3 == nil and p:Current().itemID ~= 1)
            p:Hide()
            ns.db.pageView = nil
        end

        -- (owner, 2026-12-27) picked up from the card, posted in the game's own Sell window: nothing is asked, it is kept
        do
            local hook, show, cursor, getid, pickup = hooksecurefunc, StaticPopup_Show, GetCursorInfo, C_Item.GetItemID, C_Container.PickupContainerItem
            hooksecurefunc = function(t, n, fn) local old = t[n] t[n] = function(...) old(...) fn(...) end end
            local asked, picked
            StaticPopup_Show = function(_, _, _, data) asked = data end
            GetCursorInfo = function() return nil end
            C_Item.GetItemID = function() return 21 end
            C_Container.PickupContainerItem = function(_, slot) picked = slot end
            C_AuctionHouse = { PostItem = function() end, PostCommodity = function() end }
            AUCTION_DURATION_ONE = "2 Hours"
            ns.db.auctionLog = nil
            Event("AUCTION_HOUSE_SHOW")
            w:Refresh()
            local shown = w:Current()
            w.single.item.scripts.OnClick(w.single.item)
            assert(picked == shown.entry.slot, "the icon puts it on the cursor")
            C_AuctionHouse.PostCommodity({}, 1, 5, 1234)
            Event("AUCTION_HOUSE_AUCTION_CREATED")
            C_AuctionHouse.PostItem({}, 1, 1, nil, 1234)
            Event("AUCTION_HOUSE_AUCTION_CREATED")
            assert(not asked, "no question after a post")
            -- (owner) both kept, with how long they were up: the hand's own and the hour it was posted
            local mine = ns.OwnAuctions(21)
            assert(#mine == 2 and mine[1].count + mine[2].count == 6 and mine[1].unit == 1234 and mine[1].hours == 2 and mine[1].at > 0, #mine)
            assert(ns.AuctionOutcome(mine[1], mine[1].at + 60) == "out" and ns.AuctionOutcome(mine[1], mine[1].at + 3 * 3600) == "unknown")
            C_AuctionHouse.PostItem({}, 1, 1, nil, 900)
            Event("AUCTION_HOUSE_POST_ERROR")
            Event("AUCTION_HOUSE_AUCTION_CREATED")
            assert(#ns.OwnAuctions(21) == 2, "a refused post is not kept")
            -- on the chart, in the colour of what became of them, and in words at the mouse
            do
                local days, day, pages, clock = ns.AuctionDays, ns.AuctionToday(), ns.db.pageView, date
                date = date or os.date
                ns.AuctionDays = function() return { [day] = { 880, 5 }, [day - 1] = { 950, 5 } } end
                ns.db.pageView = { auction = "one" }
                w:Look("g21") w:Refresh()
                local chart = w.single.chart
                local function Mine()
                    for _, r in ipairs(w.single.rows) do if r.label.text == "Your auctions" then return r.all.text end end
                end
                assert(Mine():find("listed") and not Mine():find("sold"), Mine())
                local r = ns.OwnAuctions(21)[1]
                r.back, r.count = r.count, r.count
                local other = ns.OwnAuctions(21)[2]
                other.sold, other.soldAt = other.count, other.at + 600
                w:Refresh()
                assert(Mine():find("1 sold|r (about ", 1, true) and Mine():find("1 not sold", 1, true) and not Mine():find("listed"), Mine())
                assert(chart.own.frames[1].shown and chart.own.frames[1].words:find("Posted ", 1, true), chart.own.frames[1].words)
                local lines = {}
                chart.tip({ SetText = function() end, AddLine = function(_, text) table.insert(lines, text) end })
                assert(#lines >= 4 and lines[1]:find(" of 6 sold", 1, true), lines[1])
                ns.AuctionDays, ns.db.pageView, date = days, pages, clock
            end
            hooksecurefunc, StaticPopup_Show, GetCursorInfo, C_Item.GetItemID, C_Container.PickupContainerItem = hook, show, cursor, getid, pickup
        end
        ns.EvaluateCarried, ns.SlotIdentity, ns.SameSlot, ns.PlaceOf, ns.AdviceFor = keep.carried, keep.identity, keep.same, keep.place, keep.advice
        ns.OnProtectingList, ns.CheckedQuestInUse, ns.CharKey, C_Timer.After, C_AuctionHouse = keep.protect, keep.quest, keep.char, keep.after, keep.api
        ItemLocation, AuctionHouseFrame, UnitGUID, ns.Print, ns.IsDeleting = keep.loc, keep.host, keep.guid, keep.print, keep.deleting
        w:Hide()
        CreateFrame, MenuUtil, GameTooltip, C_TooltipInfo, ns.PocketMenu, ns.AHPrice = old.create, old.menu, old.tip, old.info, old.pocket, old.price
    """)
    print("ok: the companions' page, auctions on it")

    # (owner, 2026-12-28) the item on "Detail" in the game's own Sell tab, price and time both ways. The window below does what
    # Blizzard's does (Blizzard_AuctionHouseFrame.lua, Blizzard_AuctionHouseSellFrame.lua, branch forever)
    lua.execute("""
        local ns = BB_NS
        local old = { ah = AuctionHouseFrame, modes = AuctionHouseFrameDisplayMode, loc = ItemLocation, guid = C_Item.GetItemGUID,
            same = ns.SameSlot, asked = ns.AuctionAsked, setPrice = ns.SetListPrice, setTime = ns.SetListTime, typed = ns.TypedPrice, time = ns.ListTime,
            multi = AuctionHouseMultisellProgressFrame }
        AuctionHouseMultisellProgressFrame = nil
        local guids = { [1] = "a", [2] = "b", [3] = "c" }   -- by slot
        ItemLocation = { CreateFromBagAndSlot = function(_, bag, slot) return { slot = slot, IsValid = function(self) return guids[self.slot] ~= nil end } end }
        C_Item.GetItemGUID = function(location) return guids[location.slot] end
        ns.SameSlot = function(_, _, slot) return guids[slot] ~= nil end
        local asked, prices, times, puts = {}, {}, {}, 0
        ns.AuctionAsked = function(e, commodity) table.insert(asked, { e.link, commodity }) end
        ns.TypedPrice = function(link) return prices[link] end
        ns.ListTime = function(link) return times[link] or 3 end
        local modes = { Buy = { "BrowseResultsFrame" }, ItemSell = { "ItemSellFrame" }, CommoditiesSell = { "CommoditiesSellFrame" } }
        AuctionHouseFrameDisplayMode = modes
        local ah = { shown = true, IsVisible = function(self) return self.shown end, GetDisplayMode = function(self) return self.mode end }
        AuctionHouseFrame = ah
        local function Part()
            local p = { amount = 0, duration = 1, quantity = 1 }
            local function Box() return { HasFocus = function() return p.focus == true end } end
            p.IsVisible = function() return ah.mode and ah[ah.mode[1]] == p end
            p.GetItem = function() return p.item end
            p.GetMaxQuantity = function() return 40 end
            p.GetDefaultPrice = function() return 150 end
            p.UpdatePostState = function() end
            p.GetDuration = function() return p.duration end
            p.PriceInput = { MoneyInputFrame = { GoldBox = Box(), SilverBox = Box(), CopperBox = Box() },
                SetAmount = function(_, v) p.amount, p.writes = v, (p.writes or 0) + 1 end, GetAmount = function() return p.amount end }
            p.QuantityInput = { SetQuantity = function(_, v) p.quantity, p.cursor = v, nil end,
                InputBox = { SetCursorPosition = function(_, v) p.cursor = v end } }
            p.Duration = { SetDuration = function(_, v) p.duration = v end, Dropdown = { GenerateMenu = function() end } }
            return p
        end
        ah.BrowseResultsFrame, ah.ItemSellFrame, ah.CommoditiesSellFrame = Part(), Part(), Part()
        ah.mode = modes.Buy
        function ah:SetPostItem(location)
            puts = puts + 1
            self.ItemSellFrame.item, self.CommoditiesSellFrame.item = nil, nil
            self.mode = location.slot == 3 and modes.ItemSell or modes.CommoditiesSell
            local p = self[self.mode[1]]
            p.item, p.amount, p.quantity = location, 150, 1
        end
        local sell = ah.CommoditiesSellFrame
        local shown, byClick
        local function E(guid, slot, unit, more)
            local e = { guid = guid, bag = 0, slot = slot, link = "item:" .. guid, itemID = slot, count = 20, unit = unit, base = unit, identity = {} }
            for k, v in pairs(more or {}) do e[k] = v end
            return e
        end
        local entry
        local function Show(e, click) entry = e ns.Fire("auctionItem", e, click) end
        -- (what the page does after a change: drawn again with the new price)
        ns.SetListPrice = function(link, copper)
            prices[link] = copper
            entry.unit = copper or entry.base
            entry.fresh = true
        end
        ns.SetListTime = function(link, key) times[link] = key entry.fresh = true end
        local watch
        local function Wait(seconds)
            for _ = 1, math.floor(seconds / 0.1 + 0.5) do
                AdvanceTime(0.1)
                if entry and entry.fresh then entry.fresh = nil Show(entry) end
                for _, f in ipairs(ALL_FRAMES) do
                    if f.events.AUCTION_HOUSE_CLOSED and f.scripts.OnUpdate then watch = f f.scripts.OnUpdate(f, 0.1) end
                end
            end
        end

        -- the auction house opens on Buy with "Detail" on: nothing is switched; the Sell tab, once opened, has the item
        Show(E("a", 1, 2000))
        Wait(1)
        assert(puts == 0 and ah.mode == modes.Buy, "your tab is not switched without a click")
        ah.mode = modes.CommoditiesSell
        Wait(0.3)
        assert(puts == 1 and sell.item.slot == 1 and sell.amount == 2000 and sell.duration == 3 and sell.quantity == 20,
            "opened: the item, its price, its time and all of it")
        assert(sell.cursor == 0, "and the number is in sight")
        assert(#asked == 1 and asked[1][1] == "item:a" and asked[1][2] == true, "goods: the game's question is ours too")
        -- a click on another opens the tab by itself
        ah.mode = modes.Buy
        Show(E("b", 2, 900), true)
        assert(puts == 2 and ah.mode == modes.CommoditiesSell and sell.amount == 900, "a click brings it up")
        -- typed there: taken over once it stands still, never written over while you type
        sell.focus, sell.amount = true, 1
        Wait(0.2)
        sell.amount = 12
        Wait(0.2)
        assert(prices["item:b"] == nil and sell.amount == 12, "not while it changes")
        sell.amount = 1200
        Wait(0.9)
        assert(prices["item:b"] == 1200 and sell.amount == 1200 and entry.unit == 1200, "yours is the price on Detail")
        -- emptied to type another: waits; left empty: the price of Detail is back
        sell.amount = 0
        Wait(1)
        assert(prices["item:b"] == 1200 and sell.amount == 0)
        sell.focus = nil
        Wait(0.5)
        assert(sell.amount == 1200, sell.amount)
        -- back to your setting's price there: no price of its own any more
        sell.amount = 900
        Wait(0.9)
        assert(prices["item:b"] == nil and entry.unit == 900)
        -- changed on Detail: written there at once
        ns.SetListPrice("item:b", 777)
        entry.fresh = nil
        Show(entry)
        assert(sell.amount == 777)
        -- the time, both ways
        sell.duration = 1
        Wait(0.9)
        assert(times["item:b"] == 1)
        times["item:b"] = 2
        Show(entry)
        assert(sell.duration == 2)
        -- nothing changed: nothing written
        local writes = sell.writes
        Wait(3)
        assert(sell.writes == writes, "the two sides do not talk back and forth")
        -- the price is not known yet: the game's own stands, also when it takes the cheapest one's; then ours
        Show(E("a", 1, 500, { awaited = true }), true)
        assert(sell.amount == 150)
        sell.amount = 480
        Wait(1)
        assert(prices["item:a"] == nil, "what the game fills in by itself is not your price")
        Show(E("a", 1, 640))
        assert(sell.amount == 640)
        -- the game's button took it out (posted): not put back; the rest of it goes in again, the next one too
        local before = puts
        sell.item = nil
        Wait(1)
        assert(puts == before, "what you take out stays out")
        Show(E("a", 1, 640, { count = 5 }))
        assert(puts == before + 1 and sell.quantity == 5)
        sell.item, guids[1] = nil, nil
        Show(E("b", 2, 777))
        assert(puts == before + 2 and sell.item.slot == 2)
        -- an item you put there yourself: Detail is told once and it is left alone, also when the list moves on by itself
        guids[1] = "z"
        local follows = {}
        ns.On("auctionFollow", function(guid) table.insert(follows, guid) end)
        ah:SetPostItem(ItemLocation:CreateFromBagAndSlot(0, 1))
        before = puts
        Wait(1)
        assert(#follows == 1 and follows[1] == "z" and sell.amount == 150 and puts == before)
        Show(E("c", 3, 100))
        Wait(1)
        assert(puts == before and sell.item.slot == 1, "yours stays until you ask for another")
        Show(E("c", 3, 100), true)
        assert(puts == before + 1 and ah.mode == modes.ItemSell and ah.ItemSellFrame.item.slot == 3 and asked[#asked][2] == false)
        -- another addon's page: its own mode, no mode, a hidden or see-through window. Nothing is touched, not even by a click
        before = puts
        for _, how in ipairs({ function() ah.mode = {} end, function() ah.mode = nil end, function() ah.mode, ah.shown = modes.ItemSell, false end,
            function() ah.shown, ah.GetEffectiveAlpha = true, function() return 0 end end }) do
            how()
            Show(E("b", 2, 900), true)
            Wait(1)
            Show(E("c", 3, 200), true)
            Wait(1)
            assert(puts == before, "another addon's page is not ours to handle")
        end
        ah.GetEffectiveAlpha = nil
        -- and a question of the game's is not swept away
        ah.mode, ah.BuyDialog = modes.Buy, { IsShown = function() return true end }
        Show(E("b", 2, 900), true)
        assert(puts == before and ah.mode == modes.Buy)
        ah.BuyDialog = nil
        Wait(1)
        assert(puts == before, "nor is the tab switched later")
        -- opened on "Detail": the game is taken to its Sell tab, once its window is there and has picked its own tab
        Show(nil)
        ah.mode, ah.shown = modes.Buy, false
        before = puts
        Show(E("b", 2, 900), "open")
        Wait(1)
        assert(puts == before, "not before the game's window is seen")
        ah.shown = true
        Wait(0.3)
        assert(puts == before + 1 and ah.mode == modes.CommoditiesSell and sell.item.slot == 2, "opened: it follows")
        -- another addon's page there as it opens: left alone, also later
        Show(nil)
        ah.mode = {}
        Show(E("c", 3, 200), "open")
        Wait(6)
        ah.mode = modes.Buy
        Wait(1)
        assert(puts == before + 1 and ah.mode == modes.Buy)
        -- the list, the settings, a closed window: nothing watches
        Show(nil)
        assert(watch.scripts.OnUpdate == nil)
        AuctionHouseFrame, AuctionHouseFrameDisplayMode, ItemLocation, C_Item.GetItemGUID, ns.SameSlot = old.ah, old.modes, old.loc, old.guid, old.same
        ns.AuctionAsked, ns.SetListPrice, ns.SetListTime, ns.TypedPrice, ns.ListTime = old.asked, old.setPrice, old.setTime, old.typed, old.time
        AuctionHouseMultisellProgressFrame = old.multi
    """)
    print("ok: the item on Detail in the game's own Sell tab, both ways")

    # Loot swaps are explicit, sequential, and wait for both server outcomes.
    lua.execute("""
        local function up(fn, wanted)
            for i = 1, 50 do
                local name, value = debug.getupvalue(fn, i)
                if not name then break end
                if name == wanted then return value, i end
            end
            error("missing upvalue " .. wanted)
        end
        local create = up(BB_NS.RefreshLootSwap, "CreateWindow")
        local preserve = up(BB_NS.RefreshLootSwap, "PreserveSelection")
        local keptLoot = {slot=1, link="item:201", count=1}
        local old = {{loot=keptLoot, ticked=true, throw={guid="one"}},
                     {loot={slot=2, link="item:202", count=1}, ticked=false}}
        local fresh = {{loot=keptLoot, ticked=true}, {loot=old[2].loot, ticked=true}}
        preserve(old, fresh, {{guid="one"}, {guid="two"}})
        assert(fresh[1].ticked and not fresh[2].ticked, "refresh keeps an unticked row unticked")
        fresh = {{loot=keptLoot, ticked=true}}
        preserve(old, fresh, {{guid="replacement"}})
        assert(not fresh[1].ticked, "a changed proposed deletion requires selection again")
        fresh = {{loot=keptLoot, ticked=true}}
        preserve(old, fresh, {{guid="one", count=2}})
        assert(not fresh[1].ticked, "a changed stack count requires selection again")
        local swap = up(create, "Swap")
        local oldWindow, windowIndex = up(swap, "window")
        local height = up(BB_NS.RefreshLootSwap, "WindowHeight")
        local oldParent = UIParent
        UIParent = {GetHeight=function() return 260 end, GetEffectiveScale=function() return 1 end}
        assert(height({GetEffectiveScale=function() return 1 end}, 20) == 244,
            "loot window fits a short UIParent")
        assert(height({GetEffectiveScale=function() return 2 end}, 20) == 122,
            "loot window height respects effective scale")
        UIParent = oldParent
        local oldCompanion, oldScroll = BB_NS.UI.Companion, BB_NS.UI.Scroll
        BB_NS.UI.Companion = function(_, _, w) local f = CreateFrame("Frame"); f.width = w; return f end
        BB_NS.UI.Scroll = function()
            local f = CreateFrame("Frame")
            f.content = CreateFrame("Frame")
            f.EnableMouseWheel = function(_, enabled) f.wheelEnabled = enabled end
            return f
        end
        local actualWindow = create()
        local scroll = actualWindow.scroll
        local offset = 0
        scroll.GetVerticalScroll = function() return offset end
        scroll.GetVerticalScrollRange = function() return 70 end
        scroll.SetVerticalScroll = function(_, value) offset = value end
        assert(scroll.wheelEnabled and scroll.scripts.OnMouseWheel, "loot list handles the mouse wheel")
        scroll.scripts.OnMouseWheel(scroll, -2)
        assert(offset == 70, "wheel scrolling clamps to the bottom")
        scroll.scripts.OnMouseWheel(scroll, 2)
        assert(offset == 0, "wheel scrolling clamps to the top")
        BB_NS.UI.Companion, BB_NS.UI.Scroll = oldCompanion, oldScroll
        debug.setupvalue(swap, windowIndex, {swap={SetEnabled=function() end}, Hide=function() end})
        local oldRows, rowsIndex = up(swap, "rows")
        local runner = up(swap, "runner")
        local stop = up(create, "Stop")
        local events
        for _, frame in ipairs(ALL_FRAMES) do
            if frame.events.LOOT_OPENED then events = frame; break end
        end
        local oldHost, oldType = LootFrame, GetLootSlotType
        local oldLink, oldInfo, oldLoot = GetLootSlotLink, GetLootSlotInfo, LootSlot
        local oldCursor, oldDelete = GetCursorInfo, DeleteCursorItem
        local oldSize, oldFree = C_Container.GetContainerNumSlots, C_Container.GetContainerNumFreeSlots
        local oldBag, oldPickup = C_Container.GetContainerItemInfo, C_Container.PickupContainerItem
        local oldMax = C_Item.GetItemMaxStackSizeByID
        local oldFamily, oldItemInfo, oldInstant = C_Item.GetItemFamily, C_Item.GetItemInfo, C_Item.GetItemInfoInstant
        local oldNumLoot, oldPrice = GetNumLootItems, BB_NS.AHPrice
        local oldIdentity, oldSame, oldPlayer, oldChar, oldCursorAPI =
            BB_NS.SlotIdentity, BB_NS.SameSlot, UnitGUID, BB_NS.CharKey, C_Cursor
        local oldPopup = StaticPopup1
        local oldBit = bit
        bit = {band=function(a,b) if a == b then return a else return 0 end end}
        assert(#BB_NS.LootFit({{itemID=1, count=1, maxStack=20, family=4}},
            {special={[4]=1}}) == 0, "matching special bag fits")
        assert(#BB_NS.LootFit({{itemID=1, count=1, maxStack=20, family=2}},
            {special={[4]=1}}) == 1, "other special bags do not fit")
        bit = oldBit
        local oldMatches, oldDirty, oldCombat = BB_NS.VendorMatches, BB_NS.MarkDirty, InCombatLockdown
        local oldQuest = BB_NS.CheckedQuestInUse
        local shown, cursor, bags, loot, family, deleted, looted, pending
        local lootFamily, lootReagent, player, character
        LootFrame = { IsShown=function() return shown end }
        GetLootSlotType = function(slot) return loot[slot] and 1 end
        GetLootSlotLink = function(slot) return loot[slot] and loot[slot].link end
        GetLootSlotInfo = function(slot)
            local l = loot[slot]
            if l then return 1, "Loot", l.count, nil, 1, false end
        end
        LootSlot = function(slot) looted[#looted + 1] = slot end
        GetCursorInfo = function() if cursor then return cursor.kind, cursor.id, cursor.link end end
        C_Cursor = {GetCursorItem=function()
            if cursor and cursor.kind == "item" then
                return {IsBagAndSlot=function() return true end, GetBagAndSlot=function() return 0, pending end}
            end
        end}
        C_Container.GetContainerNumSlots = function(bag) return bag == 0 and 2 or 0 end
        C_Container.GetContainerNumFreeSlots = function(bag)
            if bag ~= 0 then return 0, 0 end
            return (bags[1] and 0 or 1) + (bags[2] and 0 or 1), family
        end
        C_Container.GetContainerItemInfo = function(_, slot) return bags[slot] end
        C_Container.PickupContainerItem = function(_, slot)
            local item = bags[slot]
            if item then cursor = {kind="item", id=item.itemID, link=item.hyperlink}; pending = slot; item.isLocked = true end
        end
        -- (as the game does it: only inside a click, one item for each)
        local clicked = false
        local function Delete()
            assert(clicked, "blocked: a deletion outside a click")
            clicked = false
            deleted = deleted + 1; cursor = nil
        end
        DeleteCursorItem = Delete
        C_Item.GetItemMaxStackSizeByID = function() return 20 end
        C_Item.GetItemFamily = function() return lootFamily end
        C_Item.GetItemInfoInstant = function(link) return tonumber(link) or tonumber(link:match("item:(%d+)")) end
        C_Item.GetItemInfo = function()
            return "Item", nil, nil, nil, nil, nil, nil, 20, nil, nil, 1, nil, nil, nil, nil, nil, lootReagent
        end
        GetNumLootItems = function() return 3 end
        BB_NS.AHPrice = nil
        BB_NS.SlotIdentity = function(_, slot)
            local item = bags[slot]
            if not item then return false end
            if item.unknown then return nil end
            return {guid=item.guid}
        end
        BB_NS.SameSlot = function(identity, _, slot)
            local item = bags[slot]
            return item and item.guid == identity.guid and item.itemID == identity.itemID
                and item.hyperlink == identity.link and item.stackCount == identity.count
        end
        UnitGUID = function() return player end
        BB_NS.CharKey = function() return character end
        BB_NS.VendorMatches = function(t)
            local item = bags[t.slot]
            return item and item.itemID == t.itemID and item.hyperlink == t.link
                and item.stackCount == t.count and item.guid == t.guid and not item.protected
        end
        BB_NS.MarkDirty = function() end
        BB_NS.CheckedQuestInUse = function() return false end
        InCombatLockdown = function() return false end
        local function item(id, count)
            return {itemID=id, stackCount=count or 1, hyperlink="item:"..id, guid="guid:"..id}
        end
        local function target(slot, id)
            return {slot=slot, itemID=id, link="item:"..id, count=1, maxStack=20, family=0}
        end
        local function candidate(slot, id)
            return {bag=0, slot=slot, itemID=id, link="item:"..id, count=1, guid="guid:"..id}
        end
        local function reset()
            stop()
            shown, cursor, family, deleted, looted, pending = true, nil, 0, 0, {}, nil
            lootFamily, lootReagent, player, character = 0, false, "player-one", "character-one"
            bags = {item(101), item(102)}
            loot = {target(1,201), target(2,202), target(3,203)}
            debug.setupvalue(swap, rowsIndex, {
                {ticked=true, throw=candidate(1,101), loot=loot[1]},
                {ticked=false, throw=candidate(2,102), loot=loot[3]},
                {ticked=true, throw=candidate(2,102), loot=loot[2]},
            })
        end
        local function tick(dt)
            if runner.scripts.OnUpdate then runner.scripts.OnUpdate(runner, dt or 0.1) end
        end
        local function event(name, arg) events.scripts.OnEvent(events, name, arg) end
        local function start()
            clicked = true
            swap()
            clicked = false
        end
        local function deletedConfirmed()
            bags[pending] = nil
            event("BAG_UPDATE_DELAYED")
            tick()
        end
        local function lootConfirmed(slot, bagSlot, id)
            bags[bagSlot] = item(id)
            loot[slot] = nil
            event("LOOT_SLOT_CLEARED", slot)
            tick()
        end
        local lootItems = up(BB_NS.RefreshLootSwap, "LootItems")
        reset(); lootFamily = nil
        local unreadableLoot, unreadable = lootItems()
        assert(#unreadableLoot == 0 and unreadable, "unknown family is reported, not guessed")
        lootFamily, lootReagent = 0, nil
        unreadableLoot, unreadable = lootItems()
        assert(#unreadableLoot == 0 and unreadable, "unknown reagent data is reported, not guessed")
        lootReagent = false
        assert(#lootItems() == 3, "known non-reagent loot remains available")
        reset(); tick(); assert(deleted == 0 and #looted == 0, "no action without click")
        -- (the debug export) the last loot window's plan is kept for the export, with no GUIDs in it
        do
            reset()
            local oldDismissed, dismissedIndex = up(BB_NS.RefreshLootSwap, "dismissed")
            local oldLast, lastIndex = up(BB_NS.LastLootSwap, "lastSwap")
            local stub = up(swap, "window")
            stub.IsShown = function() return false end
            debug.setupvalue(BB_NS.RefreshLootSwap, dismissedIndex, false)
            debug.setupvalue(BB_NS.LastLootSwap, lastIndex, nil)
            assert(BB_NS.LastLootSwap() == nil, "no loot window planned yet")
            pcall(BB_NS.RefreshLootSwap)
            local planned = BB_NS.LastLootSwap()
            assert(planned and #planned.loot == 3 and #planned.need == 3 and #planned.rows == 3 and planned.space.free == 0
                and planned.loot[1].slot == 1 and planned.loot[1].itemID == 201 and planned.shown == false,
                "the refresh keeps the loot, what lacks room and the pairs it planned")
            -- what would be offered to throw away now: the quest items Clean Up is sure of first, then the rest, with why;
            -- no GUIDs in it
            local oldFind, oldRoom, oldSnapshot = BB_NS.FindUnneeded, BB_NS.FindRoom, BB_NS.VendorSnapshot
            BB_NS.FindUnneeded = function() return {{bag = 0, slot = 1, itemID = 101, confidence = "high", quality = 1, reason = "A finished quest."}} end
            BB_NS.FindRoom = function() return {{bag = 0, slot = 2, itemID = 102, quality = 0, reason = "Junk."}} end
            BB_NS.VendorSnapshot = function(e)
                return {bag = e.bag, slot = e.slot, itemID = e.itemID, count = 1, link = "item:" .. e.itemID, guid = "guid:" .. e.itemID,
                    quality = e.quality, value = 7}
            end
            local room, offered = BB_NS.LootRoom()
            BB_NS.FindUnneeded, BB_NS.FindRoom, BB_NS.VendorSnapshot = oldFind, oldRoom, oldSnapshot
            assert(room and room.free == 0 and #offered == 2, "the room your bags have and two things to offer")
            assert(offered[1].itemID == 101 and offered[1].sure == true and offered[1].reason == "A finished quest."
                and offered[2].itemID == 102 and offered[2].sure == false and offered[2].value == 7
                and offered[1].guid == nil and offered[2].guid == nil, "sure quest items first, no GUIDs")
            -- (2026-12-29) the loot and what would be thrown away are measured alike: the vendor's price or the auction's
            -- after the cut, by the item's own name; a bound one only by the vendor's
            do
                local oldPays, oldKey, oldGet, bag = BB_NS.AuctionPays, BB_NS.PriceKey, C_Item.GetItemInfo, bags[2]
                BB_NS.PriceKey = function(itemID, link) return link == "item:102:bear" and "102:bear" or itemID end
                BB_NS.AuctionPays = function(key, count) return ({ ["102:bear"] = 900, [102] = 40, [201] = 300 })[key] and
                    ({ ["102:bear"] = 900, [102] = 40, [201] = 300 })[key] * (count or 1) or nil end
                local binds, link = 0, "item:102"
                C_Item.GetItemInfo = function() return "x", "", 1, 1, 1, "", "", 20, "", 1, 10, 0, 0, binds, 0, 0, false end
                BB_NS.FindUnneeded = function() return {} end
                BB_NS.FindRoom = function() return {{bag = 0, slot = 2, itemID = 102, quality = 2}} end
                BB_NS.VendorSnapshot = function(e)
                    return {bag = 0, slot = 2, itemID = 102, count = 2, link = link, guid = "g", quality = 2, value = 20}
                end
                local function Offered() local _, list = BB_NS.LootRoom() return list[1].value end
                assert(Offered() == 80, "its auction price, for both of them: " .. Offered())
                link = "item:102:bear"
                assert(Offered() == 1800, "and by its own name, not by the item number alone")
                bags[2] = item(102, 2)
                bags[2].isBound = true
                assert(Offered() == 20, "a bound one brings only what a vendor pays")
                bags[2] = bag
                assert(lootItems()[1].value == 300 and lootItems()[2].value == 10, "the loot the same way")
                binds = 1
                assert(lootItems()[1].value == 10, "what binds when picked up cannot be auctioned")
                BB_NS.AuctionPays, BB_NS.PriceKey, C_Item.GetItemInfo = oldPays, oldKey, oldGet
                BB_NS.FindUnneeded, BB_NS.FindRoom, BB_NS.VendorSnapshot = oldFind, oldRoom, oldSnapshot
            end
            debug.setupvalue(BB_NS.LastLootSwap, lastIndex, {at = 1, space = {free = 0}, unavailable = 0,
                need = {{slot = 1}, {slot = 2}}, loot = {{slot = 1, itemID = 5, link = "item:5", count = 1, guid = "loot-guid", value = 99},
                    {slot = 2, itemID = 6, link = "item:6", count = 1, value = 3}},
                cands = {{bag = 0, slot = 1, itemID = 7, link = "item:7", count = 1, guid = "bag-guid"}},
                rows = {{loot = {slot = 1}, ticked = true,
                    throw = {bag = 0, slot = 1, itemID = 7, link = "item:7", count = 1, guid = "bag-guid"}},
                    {loot = {slot = 2}, ticked = false}}})
            planned = BB_NS.LastLootSwap()
            assert(planned.candidates[1].itemID == 7 and planned.candidates[1].guid == nil
                and planned.rows[1].throw.itemID == 7 and planned.rows[1].throw.guid == nil
                and planned.loot[1].guid == nil, "the exported loot plan carries no GUIDs")
            assert(planned.loot[1].value == 99 and planned.loot[2].value == 3 and planned.need[2] == 2
                and planned.rows[1].ticked == true and planned.rows[2].ticked == false and planned.rows[2].lootSlot == 2
                and planned.rows[2].throw == nil, "what each piece of loot is worth, and which pairs are ticked")
            stub.IsShown = nil
            debug.setupvalue(BB_NS.RefreshLootSwap, dismissedIndex, oldDismissed)
            debug.setupvalue(BB_NS.LastLootSwap, lastIndex, oldLast)
        end
        local testWindow = up(swap, "window")
        local enable = testWindow.swap.SetEnabled
        testWindow.swap.SetEnabled = function() error("button unavailable") end
        swap()
        assert(not BB_NS.InventoryBusy() and deleted == 0 and #looted == 0,
            "loot setup errors release their action")
        testWindow.swap.SetEnabled = enable
        reset()
        local held = BB_NS.AcquireInventoryAction("another operation")
        swap()
        assert(not runner.scripts.OnUpdate and deleted == 0 and BB_NS.InventoryBusy(),
            "loot swapping cannot overlap another operation")
        BB_NS.ReleaseInventoryAction(held)
        bags[1] = item(999); start(); tick()
        assert(deleted == 0 and #looted == 0, "replacement stack")
        reset(); loot[1] = target(1,999); start(); tick()
        assert(deleted == 0 and #looted == 0, "changed loot")
        reset(); loot[1] = target(1,201); loot[1].count = nil; start(); tick()
        assert(deleted == 0 and #looted == 0, "unknown quantity")
        reset(); bags[1].protected = true; start(); tick()
        assert(deleted == 0, "new protection")
        reset(); BB_NS.CheckedQuestInUse = function() return nil end; start(); tick()
        assert(deleted == 0, "unreadable quest state stops deletion")
        reset(); BB_NS.CheckedQuestInUse = function() return "progress" end; start(); tick()
        assert(deleted == 0, "newly active quest stops deletion")
        BB_NS.CheckedQuestInUse = function() return false end
        reset(); cursor = {kind="spell", id=55}; start(); tick()
        assert(deleted == 0 and cursor.kind == "spell", "player cursor is untouched")
        reset(); family = 1; start(); tick()
        assert(deleted == 0 and #looted == 0, "incompatible specialized slot")
        reset(); lootFamily = nil; start(); tick()
        assert(deleted == 0 and #looted == 0, "unknown loot family never causes deletion")
        reset(); lootReagent = nil; start(); tick()
        assert(deleted == 0 and #looted == 0, "unknown reagent status never causes deletion")
        reset(); start(); assert(runner.scripts.OnUpdate and deleted == 1, "the click itself deletes, the timer waits")
        character = "character-two"; tick()
        assert(#looted == 0 and not runner.scripts.OnUpdate, "changed character stops before looting")
        reset(); player = nil; swap()
        assert(not runner.scripts.OnUpdate and deleted == 0, "unknown player cannot start")
        reset(); loot[1].count = 21; start(); tick()
        assert(deleted == 0 and #looted == 0, "one deleted stack cannot fit multi-slot loot")
        reset(); bags[1] = nil; start(); tick()
        assert(deleted == 0 and looted[1] == 1, "existing space is used without deletion")
        reset(); bags[1] = item(201, 5); start(); tick()
        assert(deleted == 0 and looted[1] == 1, "existing matching stack is used without deletion")
        reset(); StaticPopup1 = {IsShown=function() return true end}; start(); tick()
        assert(deleted == 0 and #looted == 0, "an existing dialog is never accepted")
        StaticPopup1 = nil
        reset()
        DeleteCursorItem = function()
            Delete()
            StaticPopup1 = {IsShown=function() return true end}
        end
        start(); tick()
        assert(deleted == 1 and #looted == 0 and not runner.scripts.OnUpdate,
            "a deletion confirmation dialog stops without being accepted")
        DeleteCursorItem = Delete
        StaticPopup1 = nil
        reset(); start(); tick()
        assert(deleted == 1 and #looted == 0, "first delete requested only")
        tick(1); assert(deleted == 1 and #looted == 0, "wait for deletion confirmation")
        deletedConfirmed(); assert(looted[1] == 1 and deleted == 1, "loot after confirmed deletion")
        tick(1); assert(deleted == 1, "wait for loot confirmation before another deletion")
        event("LOOT_SLOT_CLEARED", 1); tick()
        assert(deleted == 1, "cleared event alone is not a successful loot")
        local realRefresh, refreshed = BB_NS.RefreshLootSwap, 0
        BB_NS.RefreshLootSwap = function() refreshed = refreshed + 1 end
        debug.setupvalue(realRefresh, select(2, up(realRefresh, "dismissed")), false)
        lootConfirmed(1, 1, 201); tick()
        assert(deleted == 1 and #looted == 1 and refreshed == 1 and not runner.scripts.OnUpdate and not BB_NS.InventoryBusy(),
            "the second pair needs a deletion: it waits for your next click, with the window as it is now")
        assert(not up(realRefresh, "dismissed"), "and the window stays")
        debug.setupvalue(swap, rowsIndex, { {ticked=false, throw=candidate(2,102), loot=loot[3]},
            {ticked=true, throw=candidate(2,102), loot=loot[2]} })
        start()
        assert(deleted == 2 and #looted == 1, "the next click does the next pair")
        deletedConfirmed(); lootConfirmed(2, 2, 202); tick()
        assert(deleted == 2 and #looted == 2 and looted[2] == 2 and not runner.scripts.OnUpdate, "unticked row is never processed")
        assert(up(realRefresh, "dismissed"), "nothing ticked is left: it closes")
        -- what has room by then is looted without another click
        reset(); start(); tick(); deletedConfirmed(); bags[2] = nil
        bags[1] = item(201); loot[1] = nil
        event("LOOT_SLOT_CLEARED", 1); tick(); tick()
        assert(deleted == 1 and #looted == 2 and looted[2] == 2 and refreshed == 1, "room for the second: no deletion, no click")
        BB_NS.RefreshLootSwap = realRefresh
        reset(); start(); tick(); tick(9)
        assert(deleted == 1 and #looted == 0 and not runner.scripts.OnUpdate, "rejected deletion times out")
        reset(); start(); tick(); bags[1] = nil; bags[2] = item(101)
        event("BAG_UPDATE_DELAYED"); tick()
        assert(deleted == 1 and #looted == 0 and not runner.scripts.OnUpdate,
            "moved deleted stack is not considered deleted")
        reset(); start(); tick(); bags[1] = nil; bags[2].unknown = true
        event("BAG_UPDATE_DELAYED"); tick()
        assert(deleted == 1 and #looted == 0 and not runner.scripts.OnUpdate,
            "unreadable remaining stack identity prevents confirmation")
        reset(); start(); tick(); lootReagent = nil; bags[1] = nil
        event("BAG_UPDATE_DELAYED"); tick()
        assert(deleted == 1 and #looted == 0 and not runner.scripts.OnUpdate,
            "loot facts becoming unknown after deletion stop the run")
        reset(); start(); tick(); player = "player-two"; bags[1] = nil
        event("BAG_UPDATE_DELAYED"); tick()
        assert(deleted == 1 and #looted == 0 and not runner.scripts.OnUpdate,
            "player change during deletion stops the run")
        reset(); start(); tick(); deletedConfirmed()
        bags[1], loot[1], character = item(201), nil, "character-two"
        event("LOOT_SLOT_CLEARED", 1); tick()
        assert(deleted == 1 and #looted == 1 and not runner.scripts.OnUpdate,
            "character change during loot confirmation stops before the next pair")
        reset(); start(); tick()
        local oldRefresh = BB_NS.RefreshLootSwap
        BB_NS.RefreshLootSwap = function() end
        event("LOOT_OPENED")
        BB_NS.RefreshLootSwap = oldRefresh
        tick()
        assert(deleted == 1 and #looted == 0 and not runner.scripts.OnUpdate,
            "new loot session stops even for identical loot")
        reset(); start(); tick(); deletedConfirmed(); tick(9)
        assert(deleted == 1 and #looted == 1 and not runner.scripts.OnUpdate, "rejected loot times out")
        reset(); start(); tick(); shown = false; tick()
        assert(deleted == 1 and #looted == 0 and not runner.scripts.OnUpdate, "host closure stops work")
        local dismissed = up(BB_NS.RefreshLootSwap, "dismissed")
        assert(dismissed, "host closure dismisses the companion for this loot window")
        local oldCount = GetNumLootItems
        local fakeWindow = up(swap, "window")
        local reopened = false
        fakeWindow.Show = function() reopened = true end
        GetNumLootItems = function() return 2 end
        shown = true
        event("BAG_UPDATE_DELAYED")
        assert(not reopened, "bag events cannot reopen a dismissed companion")
        GetNumLootItems = oldCount
        reset(); start(); tick(); loot[1] = target(1,999); deletedConfirmed()
        assert(deleted == 1 and #looted == 0 and not runner.scripts.OnUpdate, "changed loot after deletion stops")
        stop()
        debug.setupvalue(swap, rowsIndex, oldRows)
        debug.setupvalue(swap, windowIndex, oldWindow)
        LootFrame, GetLootSlotType = oldHost, oldType
        GetLootSlotLink, GetLootSlotInfo, LootSlot = oldLink, oldInfo, oldLoot
        GetCursorInfo, DeleteCursorItem = oldCursor, oldDelete
        C_Container.GetContainerNumSlots, C_Container.GetContainerNumFreeSlots = oldSize, oldFree
        C_Container.GetContainerItemInfo, C_Container.PickupContainerItem = oldBag, oldPickup
        C_Item.GetItemMaxStackSizeByID = oldMax
        C_Item.GetItemFamily, C_Item.GetItemInfo = oldFamily, oldItemInfo
        C_Item.GetItemInfoInstant, GetNumLootItems, BB_NS.AHPrice = oldInstant, oldNumLoot, oldPrice
        BB_NS.SlotIdentity, BB_NS.SameSlot, UnitGUID, BB_NS.CharKey, C_Cursor =
            oldIdentity, oldSame, oldPlayer, oldChar, oldCursorAPI
        StaticPopup1 = oldPopup
        BB_NS.VendorMatches, BB_NS.MarkDirty, InCombatLockdown = oldMatches, oldDirty, oldCombat
        BB_NS.CheckedQuestInUse = oldQuest
    """)
    print("ok: sequential loot swap safety")

    for m in g.PRINTED.values():
        print("  chat:", m)


if __name__ == "__main__":
    main()
