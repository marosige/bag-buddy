#!/usr/bin/env python3
"""Measure the longest mock auction-scan updates for large and diverse markets."""
import importlib.util
import os
import time

from lupa import LuaRuntime

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
spec = importlib.util.spec_from_file_location("smoke_test", os.path.join(ROOT, "tools", "smoke-test.py"))
smoke = importlib.util.module_from_spec(spec)
spec.loader.exec_module(smoke)


def sample(shape, total):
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
    lua.globals().BB_TOTAL = total
    lua.globals().BB_DIVERSE = shape == "distinct"
    if shape == "history":
        lua.execute("""
            local day = math.floor((GetServerTime and GetServerTime() or time()) / 86400)
            local items = {}
            for i = 1, BB_TOTAL do items[i + 100000] = {[day] = {100, 3, 2}} end
            BB_BENCH.db.auction = {["Horde Realm"]={items=items}}
        """)
    lua.execute("""
        UnitFactionGroup = function() return "Horde" end
        C_Map = {GetBestMapForUnit=function() return 1 end, GetMapInfo=function() return {parentMapID=0} end}
        AuctionHouseFrame = {IsShown=function() return true end}
        C_AuctionHouse = {
            ReplicateItems=function() end,
            GetNumReplicateItems=function() return BB_TOTAL end,
            GetReplicateItemInfo=function(i)
                local id = BB_DIVERSE and i + 1 or 1
                local price = 100 + (i % 21)
                return "", nil, 1, nil, nil, nil, nil, nil, nil, price,
                    nil, nil, nil, nil, nil, nil, id, false
            end,
        }
        function BB_Up(fn, name)
            for i = 1, 50 do
                local k, v = debug.getupvalue(fn, i)
                if not k then break end
                if k == name then return v end
            end
        end
        function BB_State()
            local scan = BB_Up(BB_BENCH.IsScanningAuctions, "scan")
            return scan and scan.state or "done"
        end
        BB_DRIVER = BB_Up(BB_BENCH.ScanAuctions, "driver")
        BB_EVENTS = BB_Up(BB_BENCH.ScanAuctions, "events")
        BB_BENCH.ScanAuctions()
        BB_EVENTS.scripts.OnEvent(BB_EVENTS, "REPLICATE_ITEM_LIST_UPDATE")
    """)
    g = lua.globals()
    maximum, calls, total_ms = {}, 0, 0
    while ns.IsScanningAuctions():
        state = g.BB_State()
        start = time.perf_counter()
        g.BB_DRIVER.scripts["OnUpdate"](g.BB_DRIVER, 0.1)
        elapsed = (time.perf_counter() - start) * 1000
        maximum[state] = max(maximum.get(state, 0), elapsed)
        total_ms += elapsed
        calls += 1
        if calls > total * 10 + 1000:
            raise RuntimeError("scan did not finish")
    store = ns.db.auction["Horde Realm"]
    if not store or not store.last:
        raise RuntimeError("scan failed without saving")
    print(f"{shape}: {total} listings, {calls} updates, total {total_ms:.1f} ms; "
          + ", ".join(f"{key} max {value:.2f} ms" for key, value in sorted(maximum.items())))


if __name__ == "__main__":
    for kind in ("single", "distinct", "history"):
        sample(kind, 50000)
