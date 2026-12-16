#!/usr/bin/env python3
"""Reproduce a complete large bank pack and both sorts using the smoke-test API mock."""
import importlib.util
import os
import statistics
import time

from lupa import LuaRuntime

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
spec = importlib.util.spec_from_file_location("smoke_test", os.path.join(ROOT, "tools", "smoke-test.py"))
smoke = importlib.util.module_from_spec(spec)
spec.loader.exec_module(smoke)


def sample(dirty_events=False, scheduled=False):
    lua = LuaRuntime(unpack_returned_tuples=True)
    lua.execute(smoke.LUA_MOCK)
    if scheduled:
        lua.execute("""
            BB_TIMERS, BB_TIMER_CALLS, BB_TIMER_SECONDS, BB_TIMER_SEQUENCE = {}, 0, 0, 0
            C_Timer.NewTimer = function(delay, fn)
                BB_TIMER_SEQUENCE = BB_TIMER_SEQUENCE + 1
                local timer = {at=GetTime()+math.max(delay, 0.001), fn=fn, seq=BB_TIMER_SEQUENCE}
                function timer:Cancel()
                    for i, t in ipairs(BB_TIMERS) do
                        if t == self then table.remove(BB_TIMERS, i); break end
                    end
                end
                table.insert(BB_TIMERS, timer)
                return timer
            end
            C_Timer.After = function(delay, fn) C_Timer.NewTimer(delay, fn) end
            function BB_RunTimers()
                while true do
                    local pick
                    for i, t in ipairs(BB_TIMERS) do
                        if t.at <= GetTime() and (not pick or t.at < BB_TIMERS[pick].at
                            or (t.at == BB_TIMERS[pick].at and t.seq < BB_TIMERS[pick].seq)) then pick=i end
                    end
                    if not pick then break end
                    local t = table.remove(BB_TIMERS, pick)
                    local start = os.clock()
                    t.fn()
                    BB_TIMER_SECONDS = BB_TIMER_SECONDS + os.clock() - start
                    BB_TIMER_CALLS = BB_TIMER_CALLS + 1
                    assert(BB_TIMER_CALLS < 100000, "timer loop")
                end
            end
            local original = CreateFrame
            local function region()
                return setmetatable({}, {__index=function(_, key)
                    if key == "GetStringWidth" then return function() return 100 end end
                    if key == "SetText" then return function(self, value) self.text = value end end
                    if key == "SetWidth" then return function(self, value) self.width = value end end
                    if key == "GetStringHeight" then
                        return function(self) return 14 * math.max(1, math.ceil(#(self.text or "") * 7 / (self.width or 100))) end
                    end
                    return function() end
                end})
            end
            CreateFrame = function(kind, name, parent, ...)
                local f = original(kind, name, parent, ...)
                local previous = getmetatable(f).__index
                getmetatable(f).__index = function(t, key)
                    if type(key) == "string" and key:match("^[a-z]") then return nil end
                    return previous(t, key)
                end
                f.shown, f.width, f.height, f.parent = true, 200, 30, parent
                f.ScrollBar = false
                if name then _G[name]=f end
                function f:SetSize(w, h) self.width, self.height = w, h end
                function f:SetWidth(w) self.width=w end
                function f:SetHeight(h) self.height=h end
                function f:GetWidth() return self.width end
                function f:GetHeight() return self.height end
                function f:GetVerticalScroll() return self.offset or 0 end
                function f:SetVerticalScroll(value) self.offset = value end
                function f:GetVerticalScrollRange()
                    return self.content and math.max(0, self.content:GetHeight() - self.height) or 0
                end
                function f:GetFrameLevel() return 10 end
                function f:GetNumPoints() return 0 end
                function f:GetFrameStrata() return "MEDIUM" end
                function f:GetEffectiveScale() return 1 end
                function f:GetScale() return 1 end
                function f:GetLeft() return 100 end
                function f:GetRight() return 600 end
                function f:GetTop() return 700 end
                function f:GetBottom() return 100 end
                function f:GetName() return name end
                function f:GetParent() return self.parent end
                function f:IsShown() return self.shown end
                function f:IsVisible() return self.shown and (not self.parent or not self.parent.IsVisible or self.parent:IsVisible()) end
                function f:IsMouseOver() return self.hover == true end
                function f:Show() self.shown=true end
                function f:Hide() self.shown=false end
                function f:SetShown(value) self.shown=not not value end
                function f:CreateTexture() return region() end
                function f:CreateFontString() return region() end
                function f:GetCheckedTexture() return region() end
                function f:HookScript(event, fn)
                    local old = self.scripts[event]
                    self.scripts[event] = function(...) if old then old(...) end; fn(...) end
                end
                return f
            end
            UIParent = CreateFrame("Frame", nil, nil)
            UIParent:SetSize(1920, 1080)
        """)
    ns = lua.table()
    load = lua.eval("function(path, ns) assert(loadfile(path))('BagBuddy', ns) end")
    for path in smoke.LOADED:
        load(os.path.join(ROOT, path), ns)
    g = lua.globals()
    for frame in g.EVENT_FRAMES.values():
        if frame.events["ADDON_LOADED"]:
            frame.scripts["OnEvent"](frame, "ADDON_LOADED", "BagBuddy")
    g.BB_PACK = ns
    lua.execute("""
        SIZES = { [0]=300, [1]=0, [2]=0, [3]=0, [4]=0, [6]=300 }
        for b=0,6 do BAGS[b]={} end
        BankFrame = {IsShown=function() return true end, GetActiveBankType=function() return 0 end}
        Enum.BankType = {Character=0, Account=1}
        C_Bank = {FetchPurchasedBankTabData=function(t) if t==0 then return {{ID=6}} end return {} end,
            CanViewBank=function() return true end, CanUseBank=function() return true end,
            IsItemAllowedInBankType=function() return true end}
        local carry = BB_PACK.NewPocket("pouch", "Benchmark carry")
        local bank = BB_PACK.NewPocket("stash", "Benchmark bank")
        carry.live.quest = true
        for i=1,400 do
            ITEMS[i] = {name="Benchmark " .. i, class=7, sub=0, quality=1, stack=1}
            if i<=200 then
                BAGS[0][i]={itemID=i, count=1}
                bank.items[i]=true
            else
                BAGS[6][i-200]={itemID=i, count=1}
                carry.items[i]=true
            end
        end
        BB_PACK_TIMES = {}
        for _, name in ipairs({"Decide", "Evaluate", "FindUnneeded", "SortAsBags", "PlanPack", "PlanSwaps",
            "RememberBank", "RefreshWidget", "UpdatePackPreview", "RefreshMarks"}) do
            local original = BB_PACK[name]
            BB_PACK[name] = function(...)
                local start = os.clock()
                local result = table.pack(original(...))
                local data = BB_PACK_TIMES[name] or {calls=0, seconds=0}
                data.calls = data.calls + 1
                data.seconds = data.seconds + os.clock() - start
                BB_PACK_TIMES[name] = data
                return table.unpack(result, 1, result.n)
            end
        end
    """)
    if scheduled:
        lua.execute("""
            BankFrame = CreateFrame("Frame", nil, UIParent)
            BankFrame:SetSize(560, 600)
            BankFrame.GetActiveBankType = function() return 0 end
            BankFrame.PortraitContainer, BankFrame.portrait, BankFrame.TitleText = false, false, false
            BankFrame.GetPortrait, BankFrame.GetTitleText = function() return nil end, function() return nil end
            BB_PACK.PocketPanel = function(p) p.RefreshPockets = function() end end
            BB_PACK.HookPockets = function() end
            BB_PACK.SellAllWidget = function(parent)
                local f=CreateFrame("Frame", nil, parent)
                function f:Update() BB_PACK.Worth() end
                return f
            end
            BB_PACK.UI.BagSlot = function(parent)
                local f=CreateFrame("Button", nil, parent)
                function f:SetBag() end
                return f
            end
            BB_PACK.OpenBankBuddy()
            assert(BagBuddyBankBuddy and BagBuddyBankBuddy:IsVisible(), "live bank mock did not open")
            BB_PACK_TIMES = {}
        """)
    fire_bag_events = lua.eval("""function(storm)
        local seen = {}
        if storm then
            for _, frame in ipairs(EVENT_FRAMES) do
                if not seen[frame] and frame.events.BAG_UPDATE and frame.scripts.OnEvent then
                    seen[frame] = true
                    for i=1,3 do
                        frame.scripts.OnEvent(frame, "BAG_UPDATE", 0)
                        frame.scripts.OnEvent(frame, "BAG_UPDATE", 6)
                    end
                end
            end
        end
        seen = {}
        for _, frame in ipairs(EVENT_FRAMES) do
            if not seen[frame] and frame.events.BAG_UPDATE_DELAYED and frame.scripts.OnEvent then
                seen[frame] = true
                frame.scripts.OnEvent(frame, "BAG_UPDATE_DELAYED")
            end
        end
    end""")
    start = time.perf_counter()
    ns.Pack("pack")
    frames = 0
    update_time = event_time = 0.0
    for frames in range(1, 20000):
        busy = [frame for frame in g.ALL_FRAMES.values() if frame.scripts["OnUpdate"] is not None]
        if (not scheduled and not busy) or (scheduled and not ns.PackBusy() and len(g.BB_TIMERS) == 0):
            break
        g.AdvanceTime(0.1)
        for frame in busy:
            if frame.scripts["OnUpdate"] is not None:
                tick = time.perf_counter()
                frame.scripts["OnUpdate"](frame, 0.1)
                update_time += time.perf_counter() - tick
        if g.BAG_CHANGED:
            g.BAG_CHANGED = False
            tick = time.perf_counter()
            fire_bag_events(dirty_events)
            event_time += time.perf_counter() - tick
        if scheduled:
            g.BB_RunTimers()
    else:
        raise AssertionError("packing did not finish")
    elapsed = (time.perf_counter() - start) * 1000
    for bag, low, high in ((0, 201, 400), (6, 1, 200)):
        items = [item.itemID for item in g.BAGS[bag].values()]
        assert sorted(items) == list(range(low, high + 1)), "items lost or left on wrong side"
        ordered = [g.BAGS[bag][slot].itemID for slot in range(1, 201)]
        assert ordered == list(range(high, low - 1, -1)), "final sort order changed"
        assert all(g.BAGS[bag][slot] is None for slot in range(201, 301)), "unexpected occupied slot"
    assert not g.CursorHasItem()
    timings = {name: (value.calls, value.seconds * 1000) for name, value in g.BB_PACK_TIMES.items()}
    timer_calls = g.BB_TIMER_CALLS if scheduled else 0
    timer_time = g.BB_TIMER_SECONDS * 1000 if scheduled else 0
    if scheduled:
        lua.execute("""
            local w = BagBuddyWidget
            assert(w and #w.tree.lines == 0 and not w.tree.scroll, "hidden widget tree must be lazy")
            w.tasks = {}
            for i = 1, 30 do
                w.tasks[i] = {key="send:person"..i, colour="pink", place="bank",
                    text="Bank, then mailbox: 2 items for "..string.rep("long-name", 10)..i,
                    value="  |cffffffff999999|r"}
            end
            w.more.scripts.OnEnter()
            assert(w.tree:IsShown() and #w.tree.lines == 150, "all tasks and steps must be present")
            assert(w.tree.lines[1].text:find("long%-name") and w.tree.lines[1].text:find("999999"),
                "full recipient and amount must remain accessible")
            assert(w.tree.scroll.content:GetHeight() > w.tree:GetHeight()
                and w.tree:GetHeight() <= 1080 - w:GetTop() - 8,
                "long task tree must scroll within the available height")
            w.tree.scroll.scripts.OnMouseWheel(w.tree.scroll, -1)
            assert(w.tree.scroll:GetVerticalScroll() > 0, "the mouse wheel reaches later tasks")
            w.hover = true
            w.tree.scripts.OnLeave()
            AdvanceTime(1)
            BB_RunTimers()
            assert(w.tree:IsShown(), "crossing the widget keeps the tree open")
            w.hover = false
            w.tasks = {{key="bank", colour="blue", text="Changed view"}}
            w.tree.scripts.OnEnter()
            assert(w.tree.lines[1].text == "- Changed view", "opening again uses the current view")
            local x = 98
            GetCursorPosition = function() return x, 400 end
            w.tree.scroll.scripts.OnLeave()
            AdvanceTime(0.3)
            BB_RunTimers()
            assert(w.tree:IsShown() and #BB_TIMERS == 1, "spatial tolerance keeps the tree open")
            x = 90
            AdvanceTime(0.2)
            BB_RunTimers()
            assert(not w.tree:IsShown() and #BB_TIMERS == 0, "tree closes and leaves no recurring timer")
            GetCursorPosition = nil
            local rules
            for _, f in ipairs(ALL_FRAMES) do
                if f.events.QUEST_LOG_UPDATE and f.events.PLAYERBANKSLOTS_CHANGED
                    and f.events.BAG_UPDATE and f.events.ITEM_LOCK_CHANGED then
                    rules = f
                    break
                end
            end
            assert(rules, "rules event handler is present")
            local originalInfo, locked = C_Container.GetContainerItemInfo, false
            C_Container.GetContainerItemInfo = function(bag, slot)
                local info = originalInfo(bag, slot)
                if info and bag == 0 and slot == 1 then info.isLocked = locked end
                return info
            end
            BB_PACK.MarkDirty()
            local before = BB_PACK.DecisionSnapshot()
            assert(not BB_PACK.PlaceOf(0, 1).locked)
            assert(BB_PACK.DecisionSnapshot() == before, "unchanged displays share one decision")
            locked = true
            rules.scripts.OnEvent(rules, "ITEM_LOCK_CHANGED")
            assert(BB_PACK.DecisionSnapshot() ~= before and BB_PACK.PlaceOf(0, 1).locked,
                "lock changes invalidate shared decisions immediately")
            C_Container.GetContainerItemInfo = originalInfo
            local item = BAGS[6][1]
            item.count = 2
            rules.scripts.OnEvent(rules, "BAG_UPDATE_DELAYED")
            BankFrame:Hide()
            rules.scripts.OnEvent(rules, "BANKFRAME_CLOSED")
            AdvanceTime(1)
            BB_RunTimers()
            local saved
            for _, e in ipairs(BB_PACK.db.bank[BB_PACK.CharKey()]) do
                if e.itemID == item.itemID then saved = e end
            end
            assert(saved and saved.count == 2, "last bank update must survive closing before the timer")
        """)
    return elapsed, frames, timings, update_time * 1000, event_time * 1000, timer_calls, timer_time


samples = [sample() for _ in range(5)]
print("400 stacks, complete pack and both sorts, 5 samples: median %.1f ms mock wall, %d mock frames"
      % (statistics.median(s[0] for s in samples), samples[0][1]))
print("  update callbacks: %.1f ms; item-change event callbacks: %.1f ms"
      % (statistics.median(s[3] for s in samples), statistics.median(s[4] for s in samples)))
for name in sorted(samples[0][2]):
    calls = samples[0][2][name][0]
    median = statistics.median(s[2][name][1] for s in samples)
    print("  %s: %d calls, %.1f ms Lua CPU inclusive" % (name, calls, median))
storms = [sample(True) for _ in range(3)]
print("  repeated bag-update events: %.1f ms mock wall, %d mock frames"
      % (statistics.median(s[0] for s in storms), storms[0][1]))
scheduled_samples = [sample(True, True) for _ in range(3)]
print("  scheduled refreshes and repeated events: %.1f ms mock wall, %d frames / %.1f s simulated"
      % (statistics.median(s[0] for s in scheduled_samples), scheduled_samples[0][1],
         (scheduled_samples[0][1] - 1) * 0.1))
print("  timers: %d calls, %.1f ms Lua CPU inclusive"
      % (scheduled_samples[0][5], statistics.median(s[6] for s in scheduled_samples)))
for name in sorted(scheduled_samples[0][2]):
    calls = scheduled_samples[0][2][name][0]
    median = statistics.median(s[2][name][1] for s in scheduled_samples)
    print("  scheduled %s: %d calls, %.1f ms Lua CPU inclusive" % (name, calls, median))
print("  Mock excludes live server latency, rendering, protected actions and client API costs.")
