#!/usr/bin/env python3
"""Reproducible large-inventory sort benchmark using the smoke-test API mock."""
import importlib.util
import os
import statistics

from lupa import LuaRuntime

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
spec = importlib.util.spec_from_file_location("smoke_test", os.path.join(ROOT, "tools", "smoke-test.py"))
smoke = importlib.util.module_from_spec(spec)
spec.loader.exec_module(smoke)
lua = LuaRuntime(unpack_returned_tuples=True)
lua.execute(smoke.LUA_MOCK)
ns = lua.table()
load = lua.eval("function(path, ns) assert(loadfile(path))('BagBuddy', ns) end")
for path in smoke.LOADED:
    load(os.path.join(ROOT, path), ns)
for frame in lua.globals().EVENT_FRAMES.values():
    if frame.events["ADDON_LOADED"]:
        frame.scripts["OnEvent"](frame, "ADDON_LOADED", "BagBuddy")
lua.globals().BB_BENCH = ns

bench = lua.eval("""function()
    local ns, entries = BB_BENCH, {}
    local groups = {}
    for _, key in ipairs(ns.GroupList()) do
        if key ~= "quest" then groups[#groups + 1] = key end
    end
    for i = 1, 1000 do
        local id = (i * 193) % 1000 + 1
        entries[i] = { itemID = id, count = 1, quality = 1,
            group = groups[(id % #groups) + 1], place = id % 4 == 0 and "bank" or "bags",
            f = { classID = 7, subClassID = id % 8, ilvl = id % 50 } }
    end
    local identity = function(e) return e end
    local start = os.clock()
    for _ = 1, 20 do
        local list = {}
        for i = 1, #entries do list[i] = entries[i] end
        ns.SortAsBags(list, identity, {})
    end
    return (os.clock() - start) * 1000 / 20
end""")
samples = [bench() for _ in range(7)]
print("1000 entries, 20 sorts/sample, 7 samples: median %.3f ms/sort" % statistics.median(samples))

bench_pack = lua.eval("""function()
    local ns, entries = BB_BENCH, {}
    local groups = ns.GroupList()
    for i = 1, 1000 do
        local group = groups[(i % #groups) + 1]
        entries[i] = { itemID=i, group=group, inBank=i % 2 == 0,
            place=i % 3 == 0 and "bank" or "bags", plain=i % 7 ~= 0, order=i }
    end
    local start = os.clock()
    for _ = 1, 20 do
        local pairs = ns.PlanSwaps("pack", entries, "raid")
        local stash = ns.PlanPack("deposit", entries, {bags=100, bank=100, keepFree=10}, "raid")
        local take = ns.PlanPack("take", entries, {bags=100, bank=100, keepFree=10}, "raid")
        assert(#pairs > 0 and #stash > 0 and #take > 0)
    end
    return (os.clock() - start) * 1000 / 20
end""")
samples = [bench_pack() for _ in range(7)]
print("1000 entries, swap/stash/take plans, 7 samples: median %.3f ms/batch" % statistics.median(samples))
