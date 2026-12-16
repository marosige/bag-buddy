--[[
Bag Buddy - "/bab debug": a snapshot for finding a bug, kept in BagBuddyDB.debug
and written to disk at the next /reload (WTF/Account/<account>/SavedVariables/BagBuddy.lua, next to
the settings, rules, recipes and scanned prices). It holds your character, every item you carry,
wear and keep in the bank with what Bag Buddy knows about it, the verdict in every loadout, and
what Bag Buddy printed in chat this session. It stays on your computer.
]]

local ADDON, ns = ...

local FACTS = { "name", "quality", "classID", "subClassID", "equipLoc", "ilvl", "reqLevel", "skillReq",
    "price", "maxStack", "isReagent", "spellID", "spellName", "kind", "slots" }

local function Copy(t)
    local out = {}
    for k, v in pairs(t or {}) do
        if type(v) == "table" then out[k] = Copy(v) elseif type(v) ~= "function" and type(v) ~= "userdata" then out[k] = v end
    end
    return out
end

-- the tooltip as the game words it: red lines and skill requirements are read from these
local function TooltipLines(itemID)
    local lines = {}
    if not (C_TooltipInfo and C_TooltipInfo.GetItemByID) then return lines end
    local data = C_TooltipInfo.GetItemByID(itemID)
    for _, line in ipairs(data and data.lines or {}) do
        if TooltipUtil and TooltipUtil.SurfaceArgs then pcall(TooltipUtil.SurfaceArgs, line) end
        local c = line.leftColor
        local red = c and c.r and c.r > 0.9 and c.g < 0.3 and c.b < 0.3
        if type(line.leftText) == "string" then table.insert(lines, (red and "[red] " or "") .. line.leftText) end
    end
    return lines
end

local function Character()
    local _, class = UnitClass("player")
    local recipes = ns.db.recipes and ns.db.recipes[ns.CharKey()]
    return {
        key = ns.CharKey(), class = class, level = UnitLevel("player"),
        money = GetMoney and GetMoney() or 0,
        professions = ns.Professions(),
        loadout = ns.LoadoutMode(),
        bagSlots = ns.BagSlots(),
        scannedProfessions = ns.db.profMats[ns.CharKey()] ~= nil,
        recipesKnown = recipes ~= nil,
        -- (which auction house: 0.1.338)
        auctionKey = ns.AuctionKey and ns.AuctionKey(),
        realm = GetRealmName and GetRealmName(),
        normalizedRealm = GetNormalizedRealmName and GetNormalizedRealmName(),
        gameMode = C_GameRules and C_GameRules.GetActiveGameMode and C_GameRules.GetActiveGameMode(),
        gameModeRecord = C_GameRules and C_GameRules.GetCurrentGameModeRecordID and C_GameRules.GetCurrentGameModeRecordID(),
        foreverPreset = C_GameRules and C_GameRules.GetForeverExperiencePreset and C_GameRules.GetForeverExperiencePreset(),
    }
end

-- the worn items, by slot
local function Worn()
    local worn = {}
    for slot = 1, 19 do
        local link = GetInventoryItemLink and GetInventoryItemLink("player", slot)
        if link then
            local ilvl = C_Item.GetDetailedItemLevelInfo and C_Item.GetDetailedItemLevelInfo(link)
            worn[slot] = { link = link, ilvl = ilvl }
        end
    end
    return worn
end

-- every item (bags, and the bank: open now or as last seen) with each loadout's verdict
local function Items()
    local bankOpen = ns.BankOpen()
    local initial, status = ns.DecisionEntries()
    local remembered = false
    for _, live in pairs(status) do
        if not live and ns.RememberedBank() then remembered = true; break end
    end
    local slots, facts, order = {}, {}, {}
    for _, l in ipairs(ns.LOADOUTS) do
        local entries = {}
        for _, original in ipairs(initial) do
            local e = {}
            for k, v in pairs(original) do e[k] = v end
            table.insert(entries, e)
        end
        for _, e in ipairs(ns.Decide(entries, ns.Context(l.key))) do
            local key = e.bag .. ":" .. e.slot
            local rec = slots[key]
            if not rec then
                rec = { bag = e.bag, slot = e.slot, itemID = e.itemID, name = e.f.name, count = e.count,
                    quality = e.quality, bound = e.bound, quest = e.quest, 
                    verdict = {} }
                -- what the marks and the order of quest items go by: "turnin" (?), "progress" (!) or false
                if e.quest and ns.QuestInUse then rec.questState = ns.QuestInUse(e.bag, e.slot, e.itemID, e.f.name) end
                slots[key] = rec
                table.insert(order, rec)
            end
            rec.verdict[l.key] = { group = e.group, place = e.place, sellTo = e.sellTo, reason = e.reason,
                yours = e.yours }
            if not facts[e.itemID] then
                local f = {}
                for _, k in ipairs(FACTS) do f[k] = e.f[k] end
                f.red, f.stats = Copy(e.f.red), Copy(e.f.stats)
                f.ahPrice = ns.AHPrice and ns.AHPrice(e.itemID) or nil
                f.vendorSells = ns.db.vendorSold and ns.db.vendorSold[e.itemID] or nil
                local ok, lines = pcall(TooltipLines, e.itemID)
                f.tooltip = ok and lines or nil
                facts[e.itemID] = f
            end
        end
    end
    return { bankOpen = bankOpen, bankRemembered = remembered, slots = order, facts = facts }
end

function ns.DebugDump()
    local version = C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON, "Version")
    local dump = { when = date and date("%Y-%m-%d %H:%M:%S") or "", version = version,
        build = GetBuildInfo and table.concat({ GetBuildInfo() }, " ") or nil, errors = {}, log = Copy(ns.printLog) }
    -- each part on its own: what fails is noted, the rest is still saved
    for name, part in pairs({ character = Character, worn = Worn, items = Items }) do
        local ok, result = pcall(part)
        if ok then dump[name] = result else table.insert(dump.errors, name .. ": " .. tostring(result)) end
    end
    ns.db.debug = dump
    local n = dump.items and #dump.items.slots or 0
    ns.Print("snapshot saved (" .. n .. " items). Type /reload to write it to disk.")
    for _, err in ipairs(dump.errors) do ns.Print("could not save " .. err) end
    return dump
end
