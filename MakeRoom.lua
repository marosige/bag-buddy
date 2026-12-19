--[[
Bag Buddy - your least valuable things (the Clean Up window's last section, the loot swap): what to
throw away first when the bags are full. It follows where Bag Buddy says each item belongs (Rules.lua):
  1 Junk                 grey items
  2 Sell to a vendor     what you would sell anyway
  3 Sell at auction      worth more to players: think twice
  4 Keep in bank         you keep it, but not in your bags
inside each, the cheapest bag slot first: a slot counts for the vendor value of the whole stack.
Never listed: what you keep in your bags, equipment banked for review or a requirement, quest items
(the Clean Up window's quest sections have them), and what you chose to Keep (ns.KeepItem).
]]

local ADDON, ns = ...

-- the group of an entry decided by ns.Decide, or nil when it is not listed (pure)
function ns.RoomTier(e)
    if e.quest or e.group == "quest" or e.group == "hearthstone" then return nil end
    -- you keep it (even a grey item)
    if e.yours or e.place == "send" then return nil end
    local gear = e.f and (e.f.classID == 2 or e.f.classID == 4)
    if gear and e.quality ~= 0 and e.place ~= "sell" then return nil end
    if e.quality == 0 then return 1 end
    if e.place == "sell" then return e.sellTo == "ah" and 3 or 2 end
    if e.place == "bank" then return 4 end
    return nil
end

-- the order of the list: group, then the value of the whole slot, then item level
function ns.RoomLess(a, b)
    if a.tier ~= b.tier then return a.tier < b.tier end
    if a.value ~= b.value then return a.value < b.value end
    if (a.ilvl or 0) ~= (b.ilvl or 0) then return (a.ilvl or 0) < (b.ilvl or 0) end
    if a.bag ~= b.bag then return a.bag < b.bag end
    return a.slot < b.slot
end

-- free and total slots in the carried bags
function ns.FreeSlots()
    local free, total = 0, 0
    for bag = 0, (NUM_BAG_SLOTS or 4) do
        local n = C_Container.GetContainerNumSlots(bag) or 0
        total = total + n
        if n > 0 then free = free + (C_Container.GetContainerNumFreeSlots(bag) or 0) end
    end
    return free, total
end

-- (pure) free and all slots of some bags: tabs = { {bag, size} }, items[bag][slot] = anything there
function ns.CountFree(tabs, items)
    local free, total = 0, 0
    for _, tab in ipairs(tabs or {}) do
        local size = tonumber(tab.size) or 0
        total = total + size
        local used = 0
        for slot in pairs(items and items[tab.bag] or {}) do
            if type(slot) == "number" and slot >= 1 and slot <= size then used = used + 1 end
        end
        free = free + size - used
    end
    return free, total
end

-- (owner, 0.1.369) a character's own bank's empty slots (key: nil = you), only the bought tabs of
-- the character bank (never the warband bank's): yours at the bank as they are now (live = true),
-- else as last seen (live = false), nil when never seen or its shape was not kept (the sizes would
-- be guesses)
function ns.BankFree(key)
    key = key or ns.CharKey()
    local character = Enum and Enum.BankType and Enum.BankType.Character
    if key == ns.CharKey() and ns.BankOpen() and character ~= nil and ns.BankBags then
        local ids, complete = ns.BankBags(character)
        if complete and #ids > 0 then
            local free, total = 0, 0
            for _, bag in ipairs(ids) do
                total = total + (C_Container.GetContainerNumSlots(bag) or 0)
                free = free + (C_Container.GetContainerNumFreeSlots(bag) or 0)
            end
            return { free = free, total = total, live = true }
        end
    end
    local shape = ns.db.bankTabs and ns.db.bankTabs[key]
    local list = ns.db.bank and ns.db.bank[key]
    if not (shape and shape.tabs and #shape.tabs > 0 and list) then return nil end
    local items = {}
    for _, rec in ipairs(list) do
        items[rec.bag] = items[rec.bag] or {}
        items[rec.bag][rec.slot] = true
    end
    local free, total = ns.CountFree(shape.tabs, items)
    return { free = free, total = total, live = false }
end

-- (pure) the line for a tooltip: kind "bags" or "bank", info = { free, total, live }
function ns.FreeSlotText(kind, info)
    if not info then return nil end
    if kind == "bank" then
        return string.format(info.live == false and "Free bank slots when you last saw it: %d / %d"
            or "Free bank slots: %d / %d", info.free, info.total)
    end
    return string.format("Free bag slots: %d / %d", info.free, info.total)
end

function ns.FindRoom()
    local list = {}
    for _, e in ipairs(ns.EvaluateCarried()) do
        local tier = ns.RoomTier(e)
        if tier then
            local f = e.f
            local facts = {}
            local qname = _G["ITEM_QUALITY" .. e.quality .. "_DESC"]
            if qname and e.quality ~= 1 then table.insert(facts, qname) end
            if (f.classID == 2 or f.classID == 4) and (f.ilvl or 0) > 0 then table.insert(facts, "Item level " .. f.ilvl) end
            if e.bound then table.insert(facts, ITEM_SOULBOUND or "Soulbound") end
            table.insert(list, {
                tier = tier, group = e.group, reason = e.reason, meta = table.concat(facts, "  -  "), quality = e.quality,
                bag = e.bag, slot = e.slot, itemID = e.itemID, link = e.link,
                icon = e.icon, count = e.count, sell = f.price or 0, value = (f.price or 0) * e.count,
                ilvl = f.ilvl, source = ns.ItemSource and ns.ItemSource(e.itemID),
            })
        end
    end
    table.sort(list, ns.RoomLess)
    return list
end
