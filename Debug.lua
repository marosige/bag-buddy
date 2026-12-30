--[[
Bag Buddy - Developer Options: the debug export and the list of calculations.

The export (Settings > Developer Options > Debug export, or /bab debug) puts into BagBuddyDB.debug
all of Bag Buddy's saved data as it is at that moment, every item it knows of, and each calculation's
real inputs and results as tables, so that they can be checked apart from Bag Buddy's own code. The
game writes it to disk only when you reload or log out (ns.DEBUG_FILE); nothing leaves your computer.
It only reads: no item moves, no selling, deleting or mailing, no auction house request.

One catalogue (CATALOG) says what each calculation and data source is, which code does it and what it
reads. The export runs every entry; the List calculations window (DebugView.lua) runs the one you
open, when you open it. Each entry calls Bag Buddy's own functions: no rule is written again here.
Before an export, what is missing or old and actually used is listed (ns.DebugGaps) with the step
that helps; "Use current data" exports anyway and says so in the export.
]]

local ADDON, ns = ...

local FORMAT = 1
ns.DEBUG_FILE = "World of Warcraft/_forever_/WTF/Account/<your account>/SavedVariables/BagBuddy.lua"
ns.DEBUG_KEY = "BagBuddyDB.debug"
local STALE_SCAN = 3 * 86400   -- (as the to-do's "Scan the auction house": 3 days)

local FACTS = { "name", "quality", "classID", "subClassID", "equipLoc", "ilvl", "reqLevel", "reqLevelKnown", "skillReq",
    "price", "vendorPriceKnown", "maxStack", "isReagent", "spellID", "spellName", "kind", "slots", "book", "crate", "locked",
    "classesComplete" }

---------------------------------------------------------------------------
-- Plain values
---------------------------------------------------------------------------

local function Finite(v)
    return v == v and v ~= math.huge and v ~= -math.huge
end

-- plain values only (no functions, frames or loops), for the saved file
local function Copy(t, path)
    if type(t) ~= "table" then
        if type(t) == "number" and not Finite(t) then return nil end
        if type(t) == "function" or type(t) == "userdata" or type(t) == "thread" then return nil end
        return t
    end
    if type(rawget(t, 0)) == "userdata" then return nil end
    path = path or {}
    if path[t] then return nil end
    path[t] = true
    local out = {}
    for k, v in pairs(t) do
        local tk = type(k)
        if tk == "string" or (tk == "number" and Finite(k)) or tk == "boolean" then
            local c = Copy(v, path)
            if c ~= nil then out[k] = c end
        end
    end
    path[t] = nil
    return out
end

-- an entry's own values (its facts apart: they are in debug.items)
-- (not the lists it is on, the context and the answers kept while it was decided)
local INNER = { f = true, hits = true, fits = true, fitsFor = true, gearAdvice = true, gearFor = true }
local function Plain(e)
    local out = {}
    for k, v in pairs(e) do
        if not INNER[k] then
            local c = Copy(v)
            if c ~= nil then out[k] = c end
        end
    end
    return out
end

local function When(t)
    if type(t) ~= "number" then return nil end
    return date and date("%Y-%m-%d %H:%M", t) or tostring(t)
end

local function Now()
    return time and time() or 0
end

-- "3 days", "5 h", "12 min" since t
local function Age(t)
    if type(t) ~= "number" then return nil end
    local s = math.max(0, Now() - t)
    if s >= 86400 then return math.floor(s / 86400) .. " days" end
    if s >= 3600 then return math.floor(s / 3600) .. " h" end
    return math.floor(s / 60) .. " min"
end

local function Show(v)
    if type(v) == "table" then
        local n = 0
        for _ in pairs(v) do n = n + 1 end
        return n .. (n == 1 and " entry" or " entries")
    end
    if v == nil then return "-" end
    return tostring(v)
end

local function Count(t)
    local n = 0
    for _ in pairs(type(t) == "table" and t or {}) do n = n + 1 end
    return n
end

local function SortedKeys(t)
    local keys = {}
    for k in pairs(type(t) == "table" and t or {}) do table.insert(keys, k) end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    return keys
end

local function IDFromLink(link)
    return type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
end

---------------------------------------------------------------------------
-- One read of the game for a whole export (or one tab of the window)
---------------------------------------------------------------------------

local function Snapshot()
    local snap = {}
    -- your bags and your bank (open, else as last seen), as every decision reads them
    function snap.Entries()
        if not snap.entries then
            local entries, status = ns.DecisionEntries()
            snap.entries, snap.status = entries, status
        end
        return snap.entries, snap.status
    end
    -- a copy of them for one decision (ns.Decide writes its verdicts into the entries)
    function snap.Fresh()
        local list = {}
        for _, e in ipairs((snap.Entries())) do
            local c = {}
            for k, v in pairs(e) do c[k] = v end
            table.insert(list, c)
        end
        return list
    end
    return snap
end

local function Carried()
    local set = {}
    for _, b in ipairs(ns.CarriedBags()) do set[b] = true end
    return set
end

local function Where(e, carried)
    if carried[e.bag] then return "Bags" end
    local types = Enum and Enum.BankType or {}
    if e.decisionBankType ~= nil and e.decisionBankType == types.Account then return "Warband bank" end
    return "Bank"
end

local function PlaceText(e)
    if not e.place then return "-" end
    if e.place == "amount" then return "amount" end
    return ns.PlaceKindText(ns.PlaceKind(e))
end

local function Seen(what, key)
    local t = ns.db.seen and ns.db.seen[what]
    return t and t[key]
end

---------------------------------------------------------------------------
-- The catalogue
---------------------------------------------------------------------------

local CATALOG, BY_ID = {}, {}
local function Add(def)
    table.insert(CATALOG, def)
    BY_ID[def.id] = def
end

local SAVED = { "Data sources", "Saved by Bag Buddy" }
local LIVE = { "Data sources", "The game now" }
local ITEMS = { "Calculations", "Items" }
local MONEY = { "Calculations", "Money" }
local BAGS = { "Calculations", "Bags" }
local MAIL = { "Calculations", "Mail" }

local ITEM_COL = { key = "itemID", label = "Item", kind = "item", width = 3 }

---------------------------------------------------------------------------
-- Data sources saved by Bag Buddy: each takes keys of BagBuddyDB, "Other" every key left
---------------------------------------------------------------------------

local function SettingKeys()
    return SortedKeys(ns.DEFAULTS)
end

Add({ id = "source.settings", kind = "source", path = SAVED, title = "Settings",
    icon = "Interface\\Icons\\INV_Misc_Gear_01", code = "BagBuddy.lua: ns.DEFAULTS, BagBuddyDB",
    about = "Your Bag Buddy settings as saved, each with its default.",
    keys = SettingKeys,
    run = function()
        local rows = {}
        for _, key in ipairs(SettingKeys()) do
            table.insert(rows, { key = key, value = Show(ns.db[key]), default = Show(ns.DEFAULTS[key]) })
        end
        return { rows = rows, count = #rows,
            columns = { { key = "key", label = "Setting", width = 3 }, { key = "value", label = "Value", width = 2 },
                { key = "default", label = "Default", width = 2 } },
            summary = { { "Who runs your bags", ns.Mode and ns.Mode() or "-" }, { "Settings", #rows } } }
    end })

Add({ id = "source.auction", kind = "source", path = SAVED, title = "Auction scans",
    icon = "Interface\\Minimap\\Tracking\\Auctioneer", code = "Auction.lua: BagBuddyDB.auction",
    about = "For each auction house (faction and ruleset): per item one price a day for the last days, how many auctions it was worked out from, the cheapest one and how many pieces were up.",
    keys = function() return { "auction", "auctionAsked", "auctionScan", "auctionLog" } end,
    run = function()
        local rules = ns.AUCTION_RULES or {}
        local current = ns.AuctionKey and ns.AuctionKey()
        local rows, fresh = {}, nil
        local attempt = type(ns.db.auctionScan) == "table" and ns.db.auctionScan or nil
        for _, market in ipairs(SortedKeys(ns.db.auction)) do
            local store = ns.db.auction[market]
            local days = 0
            for _, perItem in pairs(type(store) == "table" and store.items or {}) do days = days + Count(perItem) end
            table.insert(rows, { market = market, current = market == current and "yes" or "",
                last = When(store and store.last) or "never", age = Age(store and store.last) or "-",
                items = Count(store and store.items), days = days })
            if market == current then fresh = store and store.last end
        end
        return { rows = rows, count = #rows,
            freshness = { what = "last scan of " .. tostring(current or "this auction house"), at = fresh, when = When(fresh), age = Age(fresh) },
            notes = { "Kept per item: one price a day for the last " .. tostring(rules.keepDays or "?")
                .. " days (the average of the cheap end), with how many auctions it was worked out from, the cheapest one and how many pieces were up. The single auctions of a scan are not kept.",
                "A scan at a goblin auction house is kept under \"Neutral ...\" and never priced from." },
            columns = { { key = "market", label = "Auction house", width = 3 }, { key = "current", label = "Here", width = 1 },
                { key = "last", label = "Last scan", width = 2 }, { key = "age", label = "Age", width = 1 },
                { key = "items", label = "Items", kind = "number", width = 1 }, { key = "days", label = "Prices", kind = "number", width = 1 } },
            summary = { { "Auction house here", current or "not known" }, { "Last scan here", When(fresh) or "never" },
                { "Your own auctions kept", ns.AllOwnAuctions and #ns.AllOwnAuctions() or 0 },
                { "Last scan or check tried", attempt and ((When(attempt.at) or "?") .. " (" .. tostring(attempt.version or "?") .. "): "
                    .. tostring(attempt.text) .. " [stage " .. tostring(attempt.stage) .. ", read " .. tostring(attempt.read)
                    .. " of " .. tostring(attempt.total) .. ", waited " .. tostring(attempt.waited) .. " s, read in " .. tostring(attempt.reading)
                    .. " s, worked out in " .. tostring(attempt.working) .. " s]") or "none recorded" } } }
    end })

Add({ id = "source.banks", kind = "source", path = SAVED, title = "Banks as last seen",
    icon = "Interface\\Minimap\\Tracking\\Banker", code = "Rules.lua: ns.RememberBank (BagBuddyDB.bank, .warband, .bankTabs)",
    about = "What was in each character's bank and in the warband bank when it was last open. It changes only at a bank, where it is saved again.",
    keys = function() return { "bank", "warband", "bankTabs" } end,
    run = function()
        local rows = {}
        local function Row(key, label, list)
            local shape = ns.db.bankTabs and ns.db.bankTabs[key]
            local slots = 0
            for _, tab in ipairs(shape and shape.tabs or {}) do slots = slots + (tonumber(tab.size) or 0) end
            local seen = Seen("bank", key)
            table.insert(rows, { owner = label, items = #(list or {}), bags = #(shape and shape.tabs or {}), slots = slots,
                seen = When(seen) or "not recorded" })
        end
        for _, key in ipairs(SortedKeys(ns.db.bank)) do Row(key, key, ns.db.bank[key]) end
        if ns.db.warband then Row("warband", "Warband bank", ns.db.warband) end
        local mine = Seen("bank", ns.CharKey())
        return { rows = rows, count = #rows,
            freshness = { what = "your bank", at = mine, when = When(mine), age = Age(mine) },
            columns = { { key = "owner", label = "Bank of", width = 3 }, { key = "items", label = "Items", kind = "number", width = 1 },
                { key = "bags", label = "Bags", kind = "number", width = 1 }, { key = "slots", label = "Slots", kind = "number", width = 1 },
                { key = "seen", label = "Saved", width = 2 } },
            summary = { { "Your bank open now", ns.BankOpen() and "yes" or "no" }, { "Banks saved", #rows } } }
    end })

Add({ id = "source.bags", kind = "source", path = SAVED, title = "Bags of your characters",
    icon = "Interface\\Icons\\INV_Misc_Bag_08", code = "Rules.lua: ns.RememberBags (BagBuddyDB.bags, .bagTabs)",
    about = "Each character's bags as they were when last played: for the view of your other characters.",
    keys = function() return { "bags", "bagTabs" } end,
    run = function()
        local rows = {}
        for _, key in ipairs(SortedKeys(ns.db.bags)) do
            table.insert(rows, { owner = key, items = #(ns.db.bags[key] or {}), seen = When(Seen("bags", key)) or "not recorded" })
        end
        return { rows = rows, count = #rows,
            columns = { { key = "owner", label = "Character", width = 4 }, { key = "items", label = "Items", kind = "number", width = 1 },
                { key = "seen", label = "Saved", width = 2 } },
            summary = { { "Characters", #rows } } }
    end })

Add({ id = "source.characters", kind = "source", path = SAVED, title = "Your characters and friends",
    icon = "Interface\\Icons\\INV_Misc_GroupNeedMore", code = "Rules.lua: ns.RememberBags (BagBuddyDB.chars), Money.lua (.purse), PocketTab.lua (.friendInfo)",
    about = "Who your characters are (class, level, faction, professions) and their money, as when last played; the friends your Send lists name.",
    keys = function() return { "chars", "purse", "friendInfo", "bnetSeen", "friendProfiles" } end,
    run = function()
        local rows = {}
        for _, key in ipairs(SortedKeys(ns.db.chars)) do
            local c = ns.db.chars[key]
            local profs = {}
            for _, name in ipairs(SortedKeys(c.profs)) do table.insert(profs, name .. " " .. tostring(c.profs[name])) end
            local purse = ns.db.purse and ns.db.purse[key]
            table.insert(rows, { key = key, class = c.class, level = c.level, faction = c.faction,
                professions = table.concat(profs, ", "), money = purse and purse.money })
        end
        return { rows = rows, count = #rows,
            columns = { { key = "key", label = "Character", width = 3 }, { key = "class", label = "Class", width = 1 },
                { key = "level", label = "Level", kind = "number", width = 1 }, { key = "faction", label = "Faction", width = 1 },
                { key = "professions", label = "Professions", width = 3 }, { key = "money", label = "Money", kind = "money", width = 2 } },
            summary = { { "Characters", #rows }, { "Friends named", Count(ns.db.friendInfo) } } }
    end })

Add({ id = "source.professions", kind = "source", path = SAVED, title = "Professions",
    icon = "Interface\\Icons\\Trade_BlackSmithing", code = "Rules.lua: ScanProfession, Remember (BagBuddyDB.profMats, .recipes)",
    about = "Read when you open a profession window: the materials of recipes that still give skill (true) or are not learned yet (\"later\"), and every learned recipe.",
    keys = function() return { "profMats", "recipes" } end,
    run = function()
        local rows = {}
        for _, key in ipairs(SortedKeys(ns.db.profMats)) do
            local seenAt = Seen("professions", key)
            for _, prof in ipairs(SortedKeys(ns.db.profMats[key])) do
                local skill, later = 0, 0
                for _, use in pairs(ns.db.profMats[key][prof]) do
                    if use == "later" then later = later + 1 else skill = skill + 1 end
                end
                table.insert(rows, { owner = key, profession = prof, skill = skill, later = later,
                    seen = When(type(seenAt) == "table" and seenAt[prof]) or "not recorded" })
            end
        end
        local unscanned = ns.ProfessionsUnscanned and ns.ProfessionsUnscanned() or {}
        return { rows = rows, count = #rows,
            columns = { { key = "owner", label = "Character", width = 3 }, { key = "profession", label = "Profession", width = 2 },
                { key = "skill", label = "Materials", kind = "number", width = 1 }, { key = "later", label = "Later", kind = "number", width = 1 },
                { key = "seen", label = "Read", width = 2 } },
            summary = { { "Your recipes known", Count(ns.db.recipes and ns.db.recipes[ns.CharKey()]) },
                { "Not read yet", #unscanned > 0 and table.concat(unscanned, ", ") or "none" } } }
    end })

Add({ id = "source.lists", kind = "source", path = SAVED, title = "Your lists",
    icon = "Interface\\Icons\\INV_Misc_Note_01", code = "Pockets.lua: BagBuddyDB.pockets",
    about = "Each character's Carry, Bank, Send and Sell lists: the items, the filters (what it is, and which of them) and how many stacks a Carry list asks for.",
    keys = function() return { "pockets" } end,
    run = function()
        local rows, labels = {}, {}
        for _, k in ipairs(ns.POCKET_KINDS or {}) do labels[k.key] = k.label end
        for _, key in ipairs(SortedKeys(ns.db.pockets)) do
            local store = ns.db.pockets[key]
            for _, p in ipairs(type(store) == "table" and store.list or {}) do
                table.insert(rows, { owner = key, kind = labels[p.kind] or p.kind, name = p.name or "",
                    items = Count(p.items), filters = Count(p.groups), amounts = Count(p.amounts), sections = Count(p.sections) })
            end
        end
        return { rows = rows, count = #rows,
            columns = { { key = "owner", label = "Character", width = 3 }, { key = "kind", label = "Kind", width = 1 },
                { key = "name", label = "List", width = 2 }, { key = "items", label = "Items", kind = "number", width = 1 },
                { key = "filters", label = "Filters", kind = "number", width = 1 }, { key = "amounts", label = "Quantities", kind = "number", width = 1 },
                { key = "sections", label = "Groups", kind = "number", width = 1 } },
            summary = { { "Lists", #rows } } }
    end })

Add({ id = "source.vendor", kind = "source", path = SAVED, title = "Vendors",
    icon = "Interface\\MoneyFrame\\UI-GoldIcon", code = "Auction.lua: ns.LearnVendor (BagBuddyDB.vendorSold), Merchant.lua (.vendorApproved)",
    about = "What vendors sell items for (an auction price is never above it), and the item types you approved for selling.",
    keys = function() return { "vendorSold", "vendorApproved" } end,
    run = function()
        local rows = {}
        for _, id in ipairs(SortedKeys(ns.db.vendorSold)) do
            table.insert(rows, { itemID = id, price = ns.db.vendorSold[id] })
        end
        local approved = 0
        for _, set in pairs(ns.db.vendorApproved or {}) do approved = approved + Count(set) end
        return { rows = rows, count = #rows,
            columns = { ITEM_COL, { key = "price", label = "A vendor sells it for", kind = "money", width = 2 } },
            summary = { { "Prices seen", #rows }, { "Approved for selling", approved } } }
    end })

local CLAIMED   -- the keys the sources above take (worked out once)
local function OtherKeys()
    if not CLAIMED then
        CLAIMED = { debug = true }
        for _, def in ipairs(CATALOG) do
            if def.keys and def.id ~= "source.other" then
                for _, key in ipairs(def.keys()) do CLAIMED[key] = true end
            end
        end
    end
    local list = {}
    for _, key in ipairs(SortedKeys(ns.db)) do
        if not CLAIMED[key] then table.insert(list, key) end
    end
    return list
end

Add({ id = "source.other", kind = "source", path = SAVED, title = "Everything else saved",
    icon = "Interface\\Icons\\INV_Misc_Bag_10", code = "BagBuddyDB",
    about = "Every other key of Bag Buddy's saved data: when things were last read, what was parked, packed or changed, and the rest.",
    keys = OtherKeys,
    run = function()
        local rows = {}
        for _, key in ipairs(OtherKeys()) do
            table.insert(rows, { key = key, type = type(ns.db[key]), value = Show(ns.db[key]) })
        end
        return { rows = rows, count = #rows,
            columns = { { key = "key", label = "Key", width = 3 }, { key = "type", label = "Type", width = 1 },
                { key = "value", label = "Value", width = 3 } },
            summary = { { "Keys", #rows } } }
    end })

---------------------------------------------------------------------------
-- The game now
---------------------------------------------------------------------------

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
    local profs = {}
    for id, p in pairs(ns.Professions()) do profs[id] = { name = p.name, rank = p.rank, max = p.max } end
    return {
        key = ns.CharKey(), class = class, level = UnitLevel("player"),
        faction = UnitFactionGroup and UnitFactionGroup("player") or nil,
        money = GetMoney and GetMoney() or 0,
        professions = profs,
        loadout = ns.LoadoutMode(),
        mode = ns.Mode and ns.Mode() or nil,
        bagSlots = ns.BagSlots and ns.BagSlots() or nil,
        bankOpen = ns.BankOpen(),
        auctionKey = ns.AuctionKey and ns.AuctionKey(),
        realm = GetRealmName and GetRealmName(),
        normalizedRealm = GetNormalizedRealmName and GetNormalizedRealmName(),
        gameMode = C_GameRules and C_GameRules.GetActiveGameMode and C_GameRules.GetActiveGameMode(),
        gameModeRecord = C_GameRules and C_GameRules.GetCurrentGameModeRecordID and C_GameRules.GetCurrentGameModeRecordID(),
        foreverPreset = C_GameRules and C_GameRules.GetForeverExperiencePreset and C_GameRules.GetForeverExperiencePreset(),
    }
end

local function Worn()
    local worn = {}
    for slot = 1, 19 do
        local link = GetInventoryItemLink and GetInventoryItemLink("player", slot)
        if link then
            local ilvl = C_Item.GetDetailedItemLevelInfo and C_Item.GetDetailedItemLevelInfo(link)
            worn[slot] = { link = link, itemID = IDFromLink(link), ilvl = ilvl }
        end
    end
    return worn
end

Add({ id = "source.character", kind = "source", path = LIVE, title = "You",
    icon = "Interface\\Icons\\INV_Misc_Head_Human_01", code = "Rules.lua: ns.Context, ns.Professions",
    about = "Read from the game at the export: class, level, money, professions, loadout and what you wear.",
    run = function()
        local c, worn = Character(), Worn()
        local rows = {}
        for _, slot in ipairs(SortedKeys(worn)) do
            table.insert(rows, { slot = slot, itemID = worn[slot].itemID, ilvl = worn[slot].ilvl })
        end
        table.sort(rows, function(a, b) return a.slot < b.slot end)
        local profs = {}
        for _, p in pairs(c.professions) do table.insert(profs, (p.name or "?") .. " " .. tostring(p.rank) .. "/" .. tostring(p.max)) end
        table.sort(profs)
        return { data = { character = c, worn = worn }, rows = rows, count = #rows,
            freshness = { what = "read now", at = Now(), when = When(Now()) },
            columns = { { key = "slot", label = "Slot", kind = "number", width = 1 }, ITEM_COL,
                { key = "ilvl", label = "Item level", kind = "number", width = 1 } },
            summary = { { "Class", c.class }, { "Level", c.level }, { "Money", c.money, "money" },
                { "Loadout", ns.LoadoutLabel and ns.LoadoutLabel(c.loadout) or c.loadout },
                { "Professions", #profs > 0 and table.concat(profs, ", ") or "none" },
                { "Auction house", c.auctionKey or "not known" } } }
    end })

Add({ id = "source.items", kind = "source", path = LIVE, title = "Your items",
    icon = "Interface\\Icons\\INV_Misc_Bag_10_Blue", code = "Rules.lua: ns.DecisionEntries (ns.ReadEntry, ns.DecisionBank)",
    about = "Every item every decision reads: your bags, and your bank open now or as last seen. Each one's facts are in debug.items.",
    run = function(snap)
        local entries, status = snap.Entries()
        local carried = Carried()
        local list, rows, notLoaded = {}, {}, 0
        for _, e in ipairs(entries) do
            table.insert(list, Plain(e))
            local loaded = e.f and e.f.name ~= ""
            if not loaded then notLoaded = notLoaded + 1 end
            table.insert(rows, { where = Where(e, carried), bag = e.bag, slot = e.slot, itemID = e.itemID, count = e.count,
                bound = e.bound and "yes" or "", quest = e.quest and "yes" or "", loaded = loaded and "" or "not yet",
                live = (carried[e.bag] or e.bankLive) and "now" or "last seen" })
        end
        local bankState = {}
        for t, live in pairs(status or {}) do bankState[tostring(t)] = live and "open now" or "as last seen" end
        return { data = { entries = list, bank = bankState }, rows = rows, count = #rows,
            freshness = { what = "read now", at = Now(), when = When(Now()) },
            columns = { { key = "where", label = "Where", width = 1 }, ITEM_COL, { key = "count", label = "Count", kind = "number", width = 1 },
                { key = "bound", label = "Bound", width = 1 }, { key = "quest", label = "Quest", width = 1 },
                { key = "live", label = "Read", width = 1 }, { key = "loaded", label = "Loaded", width = 1 } },
            summary = { { "Items", #rows }, { "Not loaded by the game yet", notLoaded },
                { "Your bank", ns.BankOpen() and "open now" or "as last seen" } } }
    end })

---------------------------------------------------------------------------
-- Calculations: each calls Bag Buddy's own code; the inputs it reads are recorded, or named where they
-- are already in the export
---------------------------------------------------------------------------

local function ContextSummary(ctx)
    local profs = {}
    for _, p in pairs(ctx.profs or {}) do table.insert(profs, (p.name or "?") .. " " .. tostring(p.rank)) end
    table.sort(profs)
    local lists = 0
    for _ in ipairs(ctx.pockets or {}) do lists = lists + 1 end
    return { { "Class", ctx.class }, { "Level", ctx.level }, { "Loadout", ns.LoadoutLabel and ns.LoadoutLabel(ctx.mode) or ctx.mode },
        { "Money", ctx.money, "money" }, { "Auction share", ctx.ahShare },
        { "Professions", #profs > 0 and table.concat(profs, ", ") or "none" },
        { "Materials of your recipes", Count(ctx.mats) }, { "Camp materials", Count(ctx.campMats) },
        { "Your lists", lists }, { "Who can receive mail", Count(ctx.others) }, { "Smallest bag", ctx.smallestBag } }
end

local DECIDE_COLUMNS = { { key = "where", label = "Where", width = 1 }, ITEM_COL,
    { key = "count", label = "Count", kind = "number", width = 1 }, { key = "group", label = "Category", width = 2 },
    { key = "placeText", label = "Place", width = 2 }, { key = "reason", label = "Why", width = 5 } }

-- what the context's own functions answered for these entries (they are functions: not in the copy of
-- the context): the filter an entry goes by (what it is, and which of them: Filters.lua), where its quest
-- stands, the required level of a gear link, the auction price of what is sold.
-- { entries = { ["bag:slot"] = { filter, quest, requiredLevel, ahPrice } } }
local function Derived(ctx, entries)
    local d = { entries = {} }
    for _, e in ipairs(entries) do
        local f, row = e.f, { filter = ns.FilterText(e, ctx), quest = e.questState }
        if f and (f.classID == 2 or f.classID == 4) and e.link then
            row.requiredLevel = ctx.RequiredLevel(e.link)
        end
        if e.place == "sell" then row.ahPrice = ctx.AHPrice(ns.PriceKey(e.itemID, e.link)) end
        if next(row) then d.entries[e.bag .. ":" .. e.slot] = row end
    end
    return d
end

for _, l in ipairs(ns.LOADOUTS) do
    local mode = l.key
    Add({ id = "calc.decide." .. mode, kind = "calc", path = { "Calculations", "Items", "Decisions" }, title = l.label,
        icon = l.icon, code = "Rules.lua: ns.Decide(entries, ns.Context(\"" .. mode .. "\")) (ns.Judge, Filters.lua, ns.ApplyLists, ns.SendTo, SellTo)",
        uses = { "source.items", "source.character", "source.professions", "source.lists", "source.auction", "source.characters", "source.settings" },
        about = "Every item in your bags and bank, decided together for the " .. l.label .. " loadout: what it is, the list that "
            .. "decides (the narrowest filter first), the stacks a Carry list asks for (the best fill them), and vendor or auction for what is sold. "
            .. "Inputs: the context, what its functions answered (derived: filters, quests, levels, auction prices) and the numbers the filters and prices use (rules, filterRules).",
        run = function(snap)
            local ctx = ns.Context(mode)
            local entries = ns.Decide(snap.Fresh(), ctx)
            local carried = Carried()
            local results, rows = {}, {}
            for _, e in ipairs(entries) do
                local r = Plain(e)
                r.placeText = PlaceText(e)
                table.insert(results, r)
                table.insert(rows, { where = Where(e, carried), itemID = e.itemID, count = e.count, group = e.group,
                    placeText = r.placeText, reason = e.reason, bag = e.bag, slot = e.slot })
            end
            ctx.ownedGear = nil   -- (what your gear is held against: "Gear" has it)
            return { inputs = { context = Copy(ctx), derived = Copy(Derived(ctx, entries)), rules = Copy(ns.DECISION_RULES),
                    filterRules = Copy(ns.FILTER_RULES), entries = "debug.sources[\"source.items\"].data.entries (bag and slot join them)",
                    facts = "debug.items[itemID].facts" },
                results = results, rows = rows, columns = DECIDE_COLUMNS, summary = ContextSummary(ctx) }
        end })
end

Add({ id = "calc.places", kind = "calc", path = ITEMS, title = "Shown on your items",
    icon = "Interface\\Icons\\INV_Misc_Bag_08", code = "Rules.lua: ns.DecisionSnapshot(), ns.PlaceOf(bag, slot)",
    uses = { "source.items", "source.settings" },
    about = "What the marks, the tooltips, the to-do and the sale amounts read: the current loadout's decision of your bags and bank, "
        .. "with what your Sell list throws away because nobody buys it (discard).",
    run = function()
        local entries, discard = ns.DecisionSnapshot()
        local carried = Carried()
        local results, rows = {}, {}
        for _, e in ipairs(entries or {}) do
            local r = Plain(e)
            r.placeText = PlaceText(e)
            r.discard = discard and discard[e.itemID] or nil
            table.insert(results, r)
            table.insert(rows, { where = Where(e, carried), itemID = e.itemID, count = e.count, group = e.group,
                placeText = r.discard and "Throw away" or r.placeText, reason = e.reason })
        end
        return { inputs = { loadout = ns.LoadoutMode(), bankOpen = ns.BankOpen(), discard = Copy(discard) },
            results = results, rows = rows, columns = DECIDE_COLUMNS,
            summary = { { "Loadout", ns.LoadoutLabel and ns.LoadoutLabel() or ns.LoadoutMode() }, { "Items", #rows },
                { "To throw away", Count(discard) } } }
    end })

local function Stats(s)
    local out = {}
    for _, key in ipairs(ns.GEAR_STATS) do
        if s.stats[key] then table.insert(out, ("%g"):format(s.stats[key]) .. " " .. ns.GearStatName(key)) end
    end
    for _, key in ipairs({ "special", "set", "random" }) do if s[key] then table.insert(out, key) end end
    return table.concat(out, ", ")
end

Add({ id = "calc.gear", kind = "calc", path = ITEMS, title = "Gear",
    icon = "Interface\\Icons\\INV_Chest_Chain", code = "Gear.lua: ns.GearStats(itemID, link), ns.GearRoles, ns.GearAdvice(itemID, link, ctx, at) (ns.CompareGear, ns.GearWorth)",
    uses = { "source.items", "source.character", "source.lists", "source.settings" },
    about = "Every weapon and armor in your bags and bank: the stats read from its tooltip, the roles they suit, and for each role you play how it "
        .. "compares with the best you own for the same place (worn, in the bags, in the bank). heavy and light are the two ways it is looked at (a share, "
        .. "0.2 = clearly); both have to agree before it says better or worse. The filters and the tooltip read the same.",
    run = function(snap)
        local ctx = ns.Context()
        local carried = Carried()
        local results, rows = {}, {}
        for _, e in ipairs((snap.Entries())) do
            local a = e.f and (e.f.classID == 2 or e.f.classID == 4) and ns.GearAdvice(e.itemID, e.link, ctx, { bag = e.bag, slot = e.slot })
            if a then
                local r = { where = Where(e, carried), itemID = e.itemID, stats = Copy(a.s.stats), suits = Copy(a.suits), tagged = a.tagged,
                    concerns = Copy(a.mine), fit = a.fit, compared = {} }
                local says = {}
                for _, c in ipairs(a.results) do
                    local against = {}
                    for _, o in ipairs(c.against) do table.insert(against, { itemID = o.s.itemID, where = o.where, stats = Copy(o.s.stats) }) end
                    table.insert(r.compared, { role = c.role, verdict = c.verdict, why = c.why, heavy = c.heavy, light = c.light, against = against })
                    table.insert(says, ns.GEAR_ROLE[c.role].short .. ": " .. c.verdict)
                end
                table.insert(results, r)
                table.insert(rows, { where = r.where, itemID = e.itemID, stats = Stats(a.s), suits = table.concat(a.suits, ", "),
                    fit = a.fit or "not known yet", says = table.concat(says, ", ") })
            end
        end
        local played, own = ns.PlayedRoles(ns.CharKey(), ctx.class)
        local names = {}
        for _, role in ipairs(ns.GEAR_ROLES) do if played[role.key] then table.insert(names, role.label) end end
        return { inputs = { roles = Copy(played), rolesPicked = own, class = ctx.class, level = ctx.level, rules = Copy(ns.GEAR_RULES),
                tags = Copy(ctx.gearTags) },
            results = results, rows = rows,
            columns = { { key = "where", label = "Where", width = 1 }, ITEM_COL, { key = "stats", label = "Stats read", width = 4 },
                { key = "suits", label = "Good for", width = 2 }, { key = "fit", label = "Filter", width = 1 }, { key = "says", label = "By role", width = 2 } },
            summary = { { "Shown on tooltips", ns.ShowGear() and "yes" or "no" }, { "Your roles", table.concat(names, ", ") .. (own and "" or " (all your class can play)") },
                { "Weapons and armor", #rows } } }
    end })

local function Market()
    local key = ns.AuctionKey and ns.AuctionKey()
    return key, key and ns.db.auction and ns.db.auction[key] or nil
end

Add({ id = "calc.auction.prices", kind = "calc", path = MONEY, title = "Auction prices",
    icon = "Interface\\Minimap\\Tracking\\Auctioneer", code = "Auction.lua: ns.AHPrice(itemID) (EstimatePrice, Joke, the vendor's price as a cap)",
    uses = { "source.auction", "source.vendor" },
    about = "The price to expect for one of each item: the days kept weighted by age (a weighted median, far days left out, a steady trend "
        .. "followed halfway), no price from too few auctions, none for a quest item no vendor buys under a silver, never above what a vendor sells it for.",
    run = function()
        local market, store = Market()
        local today = ns.AuctionToday and ns.AuctionToday()
        local results, priced = {}, 0
        for _, itemID in ipairs(SortedKeys(store and store.items)) do
            local days = store.items[itemID]
            local last
            for day in pairs(days) do if not last or day > last then last = day end end
            local rec = last and days[last] or {}
            local price = ns.AHPrice(itemID)
            local hasPrice = price ~= nil
            if hasPrice then priced = priced + 1 end
            -- (what the quest item rule reads of the game: the vendor's price and the item class; nil while it is not loaded)
            local base, variant = ns.PriceItem(itemID)
            local okInfo, sellPrice, classID = pcall(function() return select(11, C_Item.GetItemInfo(base)) end)
            table.insert(results, { itemID = base, variant = variant, price = price, days = Count(days), lastDay = last,
                lastPrice = rec[1], lastAuctions = rec[2], lastCheapest = rec.low, lastPieces = rec.up,
                usualPieces = today and ns.UsualSupply(days, today) or nil, vendorCap = ns.db.vendorSold and ns.db.vendorSold[base],
                gameSellPrice = okInfo and sellPrice or nil, gameClassID = okInfo and classID or nil })
        end
        return { inputs = { market = market, today = today, rules = Copy(ns.AUCTION_RULES),
                days = "debug.sources[\"source.auction\"].data.auction[market].items[itemID] = { [day] = { price, auctions, low = cheapest, up = pieces up } }",
                vendorSold = "debug.sources[\"source.vendor\"].data.vendorSold" },
            results = results, rows = results,
            columns = { ITEM_COL, { key = "price", label = "Price", kind = "money", width = 2 },
                { key = "days", label = "Days", kind = "number", width = 1 }, { key = "lastPrice", label = "Last day", kind = "money", width = 2 },
                { key = "lastAuctions", label = "Auctions", kind = "number", width = 1 }, { key = "lastPieces", label = "For sale", kind = "number", width = 1 },
                { key = "vendorCap", label = "Vendor sells", kind = "money", width = 2 } },
            summary = { { "Auction house", market or "not known" }, { "Day", today }, { "Items scanned", #results },
                { "Items priced", priced } } }
    end })

local function AuctionItems()
    local entries, discard = ns.DecisionSnapshot()
    local items = {}
    for _, e in ipairs(entries or {}) do
        if e.place == "sell" and e.sellTo == "ah" and not (discard and discard[e.itemID]) then
            local kind = ns.PriceKey(e.itemID, e.link)   -- (as the to-do counts them: Widget.lua)
            items[kind] = (items[kind] or 0) + (e.count or 1)
        end
    end
    return items
end

Add({ id = "calc.auction.mood", kind = "calc", path = MONEY, title = "Auction prices up or down",
    icon = "Interface\\Icons\\INV_Misc_Coin_02", code = "Auction.lua: ns.AuctionMood(items) (ns.PriceMood)",
    uses = { "calc.places", "source.auction" },
    about = "Your auction items together: today's scan against the usual price (up from 15% over, down from 15% under), or without one today the trend (8%).",
    run = function()
        local items = AuctionItems()
        local _, store = Market()
        local mood, source
        if store and ns.AuctionMood then mood, source = ns.AuctionMood(items) end
        local rows = {}
        for _, kind in ipairs(SortedKeys(items)) do
            local itemID, variant = ns.PriceItem(kind)
            table.insert(rows, { itemID = itemID, variant = variant, count = items[kind], price = store and ns.AHPrice(kind) or nil })
        end
        return { inputs = { items = Copy(items), days = "debug.sources[\"source.auction\"].data.auction" },
            results = { mood = mood, source = source }, rows = rows,
            columns = { ITEM_COL, { key = "count", label = "Count", kind = "number", width = 1 }, { key = "price", label = "Price", kind = "money", width = 2 } },
            summary = { { "Prices are", mood or (store and "not known" or "not scanned") }, { "From", source or "-" }, { "Items", #rows } } }
    end })

Add({ id = "calc.money.after", kind = "calc", path = MONEY, title = "After selling",
    icon = "Interface\\MoneyFrame\\UI-GoldIcon", code = "Money.lua: ns.SaleValue(e, ahPrice), ns.Worth(), ns.WorthParts()",
    uses = { "calc.places", "calc.auction.prices", "source.character" },
    about = "The money you would have after selling: vendor prices in full, auction prices counted at " .. math.floor((ns.SALE_AH_SAFETY or 0.8) * 100)
        .. "% to be safe, from your bags and from your bank.",
    run = function()
        local entries = ns.DecisionSnapshot()
        local carried = Carried()
        local results = {}
        for _, e in ipairs(entries or {}) do
            local ah = ns.AHPrice(ns.PriceKey(e.itemID, e.link))
            local value = ns.SaleValue(e, ah)
            if value > 0 then
                table.insert(results, { where = carried[e.bag] and "Bags" or "Bank", itemID = e.itemID, count = e.count,
                    sellTo = e.sellTo, vendorPrice = e.f and e.f.price, ahPrice = ah, value = value })
            end
        end
        local total, bags, bank = ns.Worth()
        local money = GetMoney and GetMoney() or 0
        return { inputs = { money = money, ahSafety = ns.SALE_AH_SAFETY, entries = "the \"Shown on your items\" calculation" },
            results = { items = results, bags = bags, bank = bank, total = total, after = money + total, parts = Copy(ns.WorthParts()) },
            rows = results,
            columns = { { key = "where", label = "Where", width = 1 }, ITEM_COL, { key = "count", label = "Count", kind = "number", width = 1 },
                { key = "sellTo", label = "To", width = 1 }, { key = "ahPrice", label = "Auction", kind = "money", width = 2 },
                { key = "value", label = "Brings", kind = "money", width = 2 } },
            summary = { { "Your money", money, "money" }, { "From your bags", bags, "money" }, { "From your bank", bank, "money" },
                { "After selling", money + total, "money" } } }
    end })

local VENDOR_COLUMNS = { ITEM_COL, { key = "count", label = "Count", kind = "number", width = 1 },
    { key = "unitPrice", label = "Each", kind = "money", width = 2 }, { key = "value", label = "Brings", kind = "money", width = 2 },
    { key = "approved", label = "Approved", width = 1 }, { key = "identified", label = "Stack known", width = 1 },
    { key = "unchanged", label = "Still marked", width = 1 }, { key = "lists", label = "Lists", width = 1 },
    { key = "quest", label = "Quests", width = 1 }, { key = "canSell", label = "Can sell now", width = 1 } }

local function YesNo(v)
    if v == nil then return "" end
    return v and "yes" or "no"
end

Add({ id = "calc.vendor", kind = "calc", path = MONEY, title = "Selling at a vendor",
    icon = "Interface\\MoneyFrame\\UI-GoldIcon", code = "Merchant.lua: ns.VendorPlan() (ns.VendorSnapshot, ns.VendorMatches, ns.VendorCanSell)",
    uses = { "calc.places", "source.vendor", "source.lists", "source.settings" },
    about = "What the vendor window would list from your bags: your items decided for a vendor that pays for them. Each stack must be identified, still marked for a vendor, "
        .. "of a type you approved (a new type is approved when you confirm its sale), on no list that protects it and in no quest's use. A sale also needs the vendor window open and no combat; "
        .. "Auto-sell, off unless you turned it on, only sells approved types. The ticks of the window open now are in `window` (read only).",
    run = function()
        local plan = ns.VendorPlan()
        local rows = {}
        local approved, sellable = 0, 0
        for _, r in ipairs(plan.items) do
            if r.approved then approved = approved + 1 end
            if r.canSell then sellable = sellable + 1 end
            table.insert(rows, { itemID = r.itemID, count = r.count, unitPrice = r.unitPrice, value = r.value, approved = YesNo(r.approved),
                identified = YesNo(r.identified), unchanged = YesNo(r.unchanged), lists = r.lists or "", quest = r.quest or "",
                canSell = YesNo(r.canSell) })
        end
        local notes = {}
        if not plan.merchantOpen then table.insert(notes, "No vendor window is open, so nothing can be sold now; the checks above are made as if it were.") end
        return { inputs = { mode = ns.Mode(), merchantOpen = plan.merchantOpen, inCombat = plan.inCombat, autoSell = plan.autoSell,
                decisions = "the \"Shown on your items\" calculation (carried items with place sell and a vendor)",
                approvals = "debug.sources[\"source.vendor\"].data.vendorApproved (by character), debug.sources[\"source.lists\"]" },
            results = Copy(plan), window = Copy(ns.VendorWindowState()), rows = rows, columns = VENDOR_COLUMNS, notes = notes,
            summary = { { "Vendor window", plan.merchantOpen and "open" or "closed" }, { "Stacks", #rows }, { "Approved types", approved },
                { "Can be sold now", sellable }, { "Auto-sell", plan.autoSell and "on" or "off" } } }
    end })

-- the Vendor and Auction lines of a tooltip, as the money: { vendor = , auction = } (nil: no such line)
local function PriceMoney(itemID, count, link)
    local out = {}
    for _, line in ipairs(ns.PriceLines(itemID, count, link)) do
        out[line[1]:find("^Auction") and "auction" or "vendor"] = line[2]
    end
    return out
end

Add({ id = "calc.tooltip.prices", kind = "calc", path = MONEY, title = "Tooltip prices",
    icon = "Interface\\MoneyFrame\\UI-GoldIcon", code = "Rules.lua: ns.PriceLines(itemID, count) (ns.AHPrice, the vendor's price, the auction house's cut)",
    uses = { "calc.auction.prices", "source.items", "source.settings" },
    about = "The Vendor and Auction lines under the tooltip of each item you carry or banked, for the stack and (with Shift) for one item: what a vendor pays, and what you get "
        .. "after the auction house's cut when the item has an auction price. A line is left out when its price is not known, so an item with no Auction line has no auction price (see Auction prices).",
    run = function(snap)
        local carried = Carried()
        local results, rows, seen = {}, {}, {}
        for _, e in ipairs((snap.Entries())) do
            local kind = ns.PriceKey(e.itemID, e.link)
            local key = kind .. ":" .. tostring(e.count)
            if not seen[key] then
                seen[key] = true
                local stack, single = PriceMoney(e.itemID, e.count, e.link), PriceMoney(e.itemID, 1, e.link)
                table.insert(results, { where = Where(e, carried), itemID = e.itemID, count = e.count, stack = stack, single = single,
                    auctionPrice = ns.AHPrice(kind) })
                table.insert(rows, { where = Where(e, carried), itemID = e.itemID, count = e.count, vendor = stack.vendor, auction = stack.auction })
            end
        end
        return { inputs = { shown = ns.ShowAHPrice and ns.ShowAHPrice() and true or false, mode = ns.Mode(),
                rules = { auctionCut = ns.DECISION_RULES.ahCut },
                prices = "debug.calculations[\"calc.auction.prices\"].results (the auction price of one item); the vendor's price is the game's" },
            results = results, rows = rows,
            columns = { { key = "where", label = "Where", width = 1 }, ITEM_COL, { key = "count", label = "Count", kind = "number", width = 1 },
                { key = "vendor", label = "Vendor line", kind = "money", width = 2 }, { key = "auction", label = "Auction line", kind = "money", width = 2 } },
            summary = { { "Shown on tooltips", ns.ShowAHPrice and ns.ShowAHPrice() and "yes" or "no" }, { "Stacks", #rows } } }
    end })

Add({ id = "calc.free", kind = "calc", path = BAGS, title = "Free slots",
    icon = "Interface\\Icons\\INV_Misc_Bag_08", code = "MakeRoom.lua: ns.FreeSlots(), ns.BankFree()",
    uses = { "source.banks" },
    about = "Empty slots in your bags; in your own bank's bought tabs (not the warband bank's), open now or as last seen.",
    run = function()
        local free, total = ns.FreeSlots()
        local bank = ns.BankFree()
        local rows = { { what = "Your bags", free = free, total = total, live = "now" } }
        if bank then table.insert(rows, { what = "Your bank", free = bank.free, total = bank.total, live = bank.live and "now" or "last seen" }) end
        return { inputs = { bankOpen = ns.BankOpen() }, results = { bags = { free = free, total = total }, bank = Copy(bank) }, rows = rows,
            columns = { { key = "what", label = "Where", width = 2 }, { key = "free", label = "Free", kind = "number", width = 1 },
                { key = "total", label = "All", kind = "number", width = 1 }, { key = "live", label = "Read", width = 1 } },
            summary = { { "Bags", free .. " / " .. total }, { "Bank", bank and (bank.free .. " / " .. bank.total) or "never seen" } } }
    end })

Add({ id = "calc.cleanup", kind = "calc", path = BAGS, title = "Clean Up list",
    icon = "Interface\\Icons\\INV_Misc_Bag_10", code = "Cleanup.lua: ns.CleanUpList() (ns.FindUnneeded, MakeRoom.lua ns.FindRoom)",
    uses = { "source.items", "calc.places" },
    about = "What the Clean Up window lists: quest items you finished, quest items not in your log, then your cheapest things until the free slots you want.",
    run = function()
        local list = ns.CleanUpList()
        local results, rows = {}, {}
        for _, e in ipairs(list) do
            table.insert(results, Plain(e))
            table.insert(rows, { itemID = e.itemID, count = e.count, section = e.section, kind = e.kind,
                sure = e.confidence or "", value = e.value, reason = e.reason or "" })
        end
        local free = ns.FreeSlots()
        return { inputs = { wantFree = ns.db.wantFree, free = free }, results = results, rows = rows,
            columns = { ITEM_COL, { key = "count", label = "Count", kind = "number", width = 1 }, { key = "section", label = "Section", kind = "number", width = 1 },
                { key = "sure", label = "Sure", width = 1 }, { key = "value", label = "Worth", kind = "money", width = 2 }, { key = "reason", label = "Why", width = 5 } },
            summary = { { "Free slots wanted", ns.db.wantFree }, { "Free now", free }, { "Listed", #rows } } }
    end })

Add({ id = "calc.cleanup.quests", kind = "calc", path = BAGS, title = "Clean Up: quest evidence",
    icon = "Interface\\GossipFrame\\AvailableQuestIcon", code = "Cleanup.lua: ns.FindUnneeded(trace) (ns.JudgeItem, ns.env, ns.TooltipFacts, ns.QuestLogMention)",
    uses = { "source.items", "source.lists" },
    about = "Every candidate the Clean Up quest check looked at in your bags (quest items, items that start a quest, story items, items with a note) with what it read: what the game says, "
        .. "what the tooltip says, whether your quest log or Questie names it, each quest that names it (in your log, done, zone, levels) and the verdict or the reason it is kept. "
        .. "Your quest log as it reads it is in the inputs. Questie's item to quest index is built in the background: right after login it may hold fewer quests.",
    run = function()
        local trace = {}
        ns.FindUnneeded(trace)
        local rows, listed = {}, 0
        for _, t in ipairs(trace) do
            if t.listed then listed = listed + 1 end
            table.insert(rows, { itemID = t.itemID, count = t.count, listed = YesNo(t.listed), sure = t.confidence or "", quests = #t.quests,
                reason = t.reason or t.kept or "" })
        end
        return { inputs = { questie = ns.env.hasDatabase() and true or false, log = ns.QuestLogView(),
                kept = "debug.sources[\"source.lists\"] (an item on a list of yours other than Sell is never a candidate)" },
            results = { candidates = trace }, rows = rows,
            columns = { ITEM_COL, { key = "count", label = "Count", kind = "number", width = 1 }, { key = "listed", label = "Listed", width = 1 },
                { key = "sure", label = "Sure", width = 1 }, { key = "quests", label = "Quests", kind = "number", width = 1 }, { key = "reason", label = "Why", width = 6 } },
            summary = { { "Candidates", #rows }, { "Listed", listed }, { "Questie", ns.env.hasDatabase() and "found" or "not found" } } }
    end })

Add({ id = "calc.widget", kind = "calc", path = BAGS, title = "To-do",
    icon = "Interface\\GossipFrame\\AvailableQuestIcon", code = "Widget.lua: ns.WidgetState(), ns.WidgetTasks(s)",
    uses = { "calc.places", "calc.auction.mood", "calc.mail", "source.auction" },
    about = "The to-do beside the backpack: from your free slots, what to sell, bank, send or throw away, where you are and the last auction scan.",
    run = function()
        if not ns.WidgetState then error("only worked out while Bag Buddy runs your bags") end
        local s = ns.WidgetState()
        local tasks = ns.WidgetTasks(s)
        local rows = {}
        for _, t in ipairs(tasks) do
            table.insert(rows, { key = t.key, colour = t.colour, text = t.text, tip = t.tip })
        end
        return { inputs = Copy(s), results = Copy(tasks), rows = rows,
            columns = { { key = "key", label = "Task", width = 1 }, { key = "colour", label = "Colour", width = 1 },
                { key = "text", label = "Line", width = 4 }, { key = "tip", label = "Why", width = 5 } },
            summary = { { "Free slots", s.free }, { "To sell", s.sell }, { "To auction", s.sellAH }, { "To bank", s.bank },
                { "Lines", #rows } } }
    end })

Add({ id = "calc.mail", kind = "calc", path = MAIL, title = "Mailbox plan",
    icon = "Interface\\Icons\\INV_Letter_15", code = "Mail.lua: ns.MailPlan(entries, BagBuddyDB.chars)",
    uses = { "calc.places", "source.characters", "source.lists" },
    about = "Whom you have items for: the items whose place is Send, grouped by who gets them.",
    run = function()
        local entries = ns.DecisionSnapshot()
        local plan = ns.MailPlan(entries or {}, ns.db.chars or {})
        local results, rows = {}, {}
        for _, p in ipairs(plan) do
            local items = {}
            for _, e in ipairs(p.items) do
                table.insert(items, { bag = e.bag, slot = e.slot, itemID = e.itemID, count = e.count })
                table.insert(rows, { to = p.display or p.name, itemID = e.itemID, count = e.count, reason = e.reason })
            end
            table.insert(results, { to = p.to, name = p.name, display = p.display, items = items })
        end
        return { inputs = { entries = "the \"Shown on your items\" calculation", chars = "debug.sources[\"source.characters\"].data.chars" },
            results = results, rows = rows,
            columns = { { key = "to", label = "To", width = 2 }, ITEM_COL, { key = "count", label = "Count", kind = "number", width = 1 },
                { key = "reason", label = "Why", width = 4 } },
            summary = { { "People", #results }, { "Items", #rows } } }
    end })

Add({ id = "calc.targets", kind = "calc", path = MAIL, title = "Who can receive",
    icon = "Interface\\Minimap\\Tracking\\Mailbox", code = "Rules.lua: ns.SendTargets()",
    uses = { "source.characters", "source.professions" },
    about = "Your other characters on this realm and faction (and the friends who share what they use): whom what you would sell can go to.",
    run = function()
        local list = ns.SendTargets()
        local rows = {}
        for _, t in ipairs(list) do
            table.insert(rows, { name = t.name, class = t.class or "", professions = Count(t.profs), mats = Count(t.mats), roles = Count(t.gear) })
        end
        return { inputs = { me = ns.CharKey(), chars = "debug.sources[\"source.characters\"].data.chars" }, results = Copy(list), rows = rows,
            columns = { { key = "name", label = "Name", width = 3 }, { key = "class", label = "Class", width = 1 },
                { key = "professions", label = "Professions", kind = "number", width = 1 }, { key = "mats", label = "Materials", kind = "number", width = 1 },
                { key = "roles", label = "Roles", kind = "number", width = 1 } },
            summary = { { "Can receive", #rows } } }
    end })

-- the trade window's plan for one person: the carried items marked Send for them, the ones it can offer now
-- (as many as there are free trade slots, here all of them free) and the price range it shows for those
local function TradeFor(person, carried, chars)
    local known = chars[person.to]
    local name = known and known.name or person.to
    local slots = MAX_TRADABLE_ITEMS or 6
    local items, batch = {}, {}
    for _, e in ipairs(ns.TradePlan(carried, name, chars)) do
        local identified = ns.VendorSnapshot(e) ~= nil
        local offered = identified and #batch < slots
        if offered then table.insert(batch, e) end
        table.insert(items, { bag = e.bag, slot = e.slot, itemID = e.itemID, count = e.count, identified = identified, offered = offered and true or false,
            vendorPrice = e.f and e.f.price, vendorPriceKnown = e.f and e.f.vendorPriceKnown and true or false, auctionPrice = ns.AHPrice(ns.PriceKey(e.itemID, e.link)) })
    end
    local low, high = ns.TradePriceRange(batch, ns.AHPrice)
    return { partner = name, slots = slots, items = items, offered = #batch, low = low, high = high }
end

Add({ id = "calc.mail.fill", kind = "calc", path = MAIL, title = "Letters and trades",
    icon = "Interface\\Icons\\INV_Letter_15", code = "Mail.lua: ns.MailLetters() (ns.MailPlan on your bags' items); Trade.lua: ns.TradePlan, ns.TradePriceRange",
    uses = { "calc.places", "source.characters", "calc.auction.prices" },
    about = "What filling a letter or a trade would put in for each person, from your bags only: the items marked Send whose stack can still be identified. A letter takes up to "
        .. (ATTACHMENTS_MAX_SEND or 12) .. " items (the next letter is planned after you send); a trade offers up to " .. (MAX_TRADABLE_ITEMS or 6)
        .. " items at a time, with the price range the trade window shows (the vendor's price to the auction price, only when both are known). "
        .. "Filling is never automatic and needs your letter or trade empty; that is not worked out here.",
    run = function()
        local letters = ns.MailLetters()
        local carried = ns.EvaluateCarried()
        local chars = ns.db.chars or {}
        local people, rows = {}, {}
        for _, p in ipairs(letters.people) do
            local trade = TradeFor(p, carried, chars)
            table.insert(people, { to = p.to, name = p.name, display = p.display, addressable = p.addressable, first = p.first, more = p.more,
                items = p.items, trade = trade })
            for _, it in ipairs(p.items) do
                table.insert(rows, { to = p.display or p.name, itemID = it.itemID, count = it.count, letter = it.inFirstLetter and "first" or "later" })
            end
        end
        return { inputs = { attachmentsMax = letters.cap, tradeSlots = MAX_TRADABLE_ITEMS or 6, chars = "debug.sources[\"source.characters\"].data.chars",
                decisions = "the \"Shown on your items\" calculation (items with place send, their recipient in sendTo)" },
            results = { people = people }, rows = rows,
            columns = { { key = "to", label = "To", width = 2 }, ITEM_COL, { key = "count", label = "Count", kind = "number", width = 1 },
                { key = "letter", label = "Letter", width = 1 } },
            summary = { { "People", #people }, { "Items to send now", #rows }, { "Items per letter", letters.cap } } }
    end })

---------------------------------------------------------------------------
-- Moving: what Pack Bags, the sort, a bag swap and the loot swap would do. Each plans from the slots
-- as they are with the code the real run plans with, and moves nothing
---------------------------------------------------------------------------

local MOVING = { "Calculations", "Moving" }

-- the loadouts' own packs, then the selling and the sending run (those use the loadout you have now)
local function PackRuns()
    local runs = {}
    for _, l in ipairs(ns.LOADOUTS) do
        table.insert(runs, { id = "pack." .. l.key, action = "pack", mode = l.key, label = "Pack Bags: " .. l.label })
    end
    table.insert(runs, { id = "sell", action = "sell", label = "Selling" })
    table.insert(runs, { id = "mail", action = "mail", label = "Sending" })
    table.insert(runs, { id = "town", action = "town", label = "Town run" })
    return runs
end

local function PackUses()
    local uses = { "source.items", "source.banks", "source.settings" }
    for _, l in ipairs(ns.LOADOUTS) do table.insert(uses, "calc.decide." .. l.key) end
    return uses
end

-- what the pack planners read of an item that no loadout changes (what each loadout decided is in its Decisions)
local function SharedRow(b)
    local row = { bag = b.bag, slot = b.slot, itemID = b.itemID, count = b.count, order = b.order, plain = b.plain }
    for _, k in ipairs({ "inBank", "refused", "decisionOnly", "parked", "active", "discard" }) do
        if b[k] then row[k] = b[k] end
    end
    return row
end

local PACK_COLUMNS = { { key = "run", label = "Run", width = 2 }, { key = "step", label = "Step", width = 1 }, ITEM_COL,
    { key = "count", label = "Count", kind = "number", width = 1 }, { key = "from", label = "From", width = 1 },
    { key = "group", label = "Category", width = 2 }, { key = "placeText", label = "Place", width = 2 } }

Add({ id = "calc.pack", kind = "calc", path = MOVING, title = "Pack Bags, Selling and Sending",
    icon = "Interface\\Minimap\\Tracking\\Banker", code = "Bank.lua: ns.PackPlan(run, loadout) (ns.PlanStacks, ns.PlanSwaps, ns.PlanPack, Remaining)",
    uses = PackUses(),
    about = "What each run would move first at the bank: where room is short the partial stacks it puts together, then the swaps (what goes in with "
        .. "what comes out), then the first phase, then the second with the first's items on their new side. Pack Bags for each loadout; Selling and Sending with the loadout you have now. The run repeats the "
        .. "round until nothing moves any more, reading the bags again each time; the moves listed are the first round's, \"no room\" is what the whole "
        .. "run would leave where it is. Needs the bank open.",
    run = function()
        local open = ns.BankOpen()
        local results, rows, notes = { bankOpen = open, runs = {} }, {}, {}
        local shared
        if not open then
            results.notWorkedOut = "The bank is not open: a pack is planned at the bank, from its slots as they are then."
            table.insert(notes, results.notWorkedOut .. " Open the bank and export again to include it.")
        end
        for _, r in ipairs(open and PackRuns() or {}) do
            local plan, why = ns.PackPlan(r.action, r.mode)
            local rec = { id = r.id, action = r.action, label = r.label, loadout = r.mode or ns.LoadoutMode() }
            if plan then
                if not shared then
                    shared = { bankType = plan.bankType, entries = {} }
                    for i, b in ipairs(plan.before) do shared.entries[i] = SharedRow(b) end
                end
                rec.phases, rec.bagSlots, rec.freePercent, rec.room, rec.after = plan.phases, plan.bagSlots, plan.freePercent, plan.room, plan.after
                rec.remaining, rec.noRoom, rec.moves = plan.remaining, plan.stuck, plan.moves
                if plan.stuck > 0 then table.insert(notes, string.format("%s: %d with no room where they belong.", r.label, plan.stuck)) end
                for _, m in ipairs(plan.moves) do
                    table.insert(rows, { run = r.label, step = m.pair and ("swap " .. m.pair) or m.step, itemID = m.itemID, count = m.count,
                        from = m.fromBank and "Bank" or "Bags", group = m.group, placeText = PlaceText(m) })
                end
            else
                rec.notWorkedOut = why
                table.insert(notes, r.label .. ": " .. tostring(why))
            end
            table.insert(results.runs, rec)
        end
        local planned = 0
        for _, rec in ipairs(results.runs) do if rec.moves then planned = planned + 1 end end
        return { inputs = { bankType = shared and shared.bankType, loadout = ns.LoadoutMode(), entries = shared and shared.entries or nil,
                decisions = "calc.decide.<loadout>: the category, place and sale of each bag and slot (Selling and Sending use the loadout you have now)",
                rules = "Bank.lua ns.PlanStacks, ns.PlanSwaps and ns.PlanPack(phase, entries, room); the first round's moves only" },
            results = results, rows = rows, columns = PACK_COLUMNS, notes = notes,
            summary = { { "Bank", open and "open now" or "closed" }, { "Runs planned", planned }, { "Moves", #rows } } }
    end })

local SORT_COLUMNS = { { key = "what", label = "Sort", width = 2 }, { key = "round", label = "Round", kind = "number", width = 1 },
    { key = "kind", label = "Move", width = 1 }, { key = "from", label = "From", width = 1 }, { key = "to", label = "To", width = 1 },
    ITEM_COL, { key = "count", label = "Count", kind = "number", width = 1 } }

Add({ id = "calc.sort", kind = "calc", path = MOVING, title = "Sorting",
    icon = "Interface\\Icons\\INV_Misc_Bag_10", code = "Sort.lua: ns.SortPlan(scope, bankType) (ns.PlanSort, ApplyPlaces, BuildGroups)",
    uses = { "source.items", "source.lists", "calc.places" },
    about = "The first pass of a sort: for each group of bags of one kind, what each slot holds with the ranks it is ordered by and the bags' "
        .. "\"Assign to\" settings, then the swaps of the first round and, for a cycle, the second round. Your bags and "
        .. "the open bank. The sort repeats until nothing is left to move.",
    run = function()
        local results, rows, notes = {}, {}, {}
        local function One(key, label)
            local plan, why = ns.SortPlan(key)
            if not plan then
                results[key] = { notWorkedOut = why }
                table.insert(notes, label .. ": " .. tostring(why))
                return
            end
            results[key] = plan
            for _, list in ipairs({ plan.moves, plan.nextRound }) do
                for _, m in ipairs(list) do
                    table.insert(rows, { what = label, round = m.round, kind = m.kind, from = m.bag .. ":" .. m.slot,
                        to = m.toBag .. ":" .. m.toSlot, itemID = m.itemID, count = m.count })
                end
            end
        end
        One("bags", "Your bags")
        One("bank", "The open bank")
        local function Moves(key)
            local r = results[key]
            return r and r.moves and (#r.moves .. (#r.nextRound > 0 and (" + " .. #r.nextRound) or "")) or "not worked out"
        end
        return { inputs = { loadout = ns.LoadoutMode(), bankOpen = ns.BankOpen(),
                order = "your Carry and Sell lists in their order (debug.sources[\"source.lists\"]), then SortOrder.lua's groups; the bags' flags are in each group's bags",
                decisions = "the \"Shown on your items\" calculation (the current loadout)" },
            results = results, rows = rows, columns = SORT_COLUMNS, notes = notes,
            summary = { { "Your bags", Moves("bags") }, { "The open bank", Moves("bank") } } }
    end })

Add({ id = "calc.bagswap", kind = "calc", path = MOVING, title = "Swapping a bag",
    icon = "Interface\\Icons\\INV_Misc_Bag_08", code = "BagSwap.lua: ns.BagSwapPlans() (EmptyPlan, ns.PlanBagEmpty, ns.SwapFits)",
    uses = { "source.items", "source.banks" },
    about = "For each of your bags that holds items: could its items go elsewhere (your other bags, bags for their kind, the reagent bag for reagents, "
        .. "then the open bank's character tabs) if you swapped it, and where each stack would go. A swap moves nothing when anything does not fit.",
    run = function()
        local plans = ns.BagSwapPlans()
        local rows, notes, fit = {}, {}, 0
        for _, p in ipairs(plans) do
            local status
            if p.unverified then
                status = "not verified: " .. p.unverified
            elseif p.left > 0 then
                status = p.left .. " stack(s) do not fit elsewhere"
            else
                status = "can be emptied"
                fit = fit + 1
            end
            table.insert(rows, { bag = p.bag, slot = 0, count = p.held, goes = "the whole bag", status = status })
            for _, m in ipairs(p.moves or {}) do
                table.insert(rows, { bag = p.bag, slot = m.slot, itemID = m.itemID, count = m.count,
                    goes = (m.toBank and "Bank " or "Bags ") .. m.toBag .. ":" .. m.toSlot, status = "" })
            end
        end
        if #plans == 0 then table.insert(notes, "None of your bags holds items (the backpack cannot be swapped).") end
        if not ns.BankOpen() then table.insert(notes, "The bank is closed, so only your bags count as room.") end
        return { inputs = { bankOpen = ns.BankOpen(), bags = "debug.sources[\"source.items\"].data.entries (bag and slot join them)" },
            results = Copy(plans), rows = rows, notes = notes,
            columns = { { key = "bag", label = "Bag", kind = "number", width = 1 }, { key = "slot", label = "Slot", kind = "number", width = 1 }, ITEM_COL,
                { key = "count", label = "Count", kind = "number", width = 1 }, { key = "goes", label = "Goes to", width = 2 },
                { key = "status", label = "Result", width = 3 } },
            summary = { { "Bags with items", #plans }, { "Could be emptied", fit } } }
    end })

Add({ id = "calc.loot", kind = "calc", path = MOVING, title = "Swapping loot for room",
    icon = "Interface\\Icons\\INV_Misc_Bag_10_Blue", code = "Loot.lua: ns.LootRoom(), ns.LastLootSwap() (ns.LootFit, ns.PlanSwap, Candidates)",
    uses = { "calc.cleanup", "source.items", "source.auction" },
    about = "The room your bags have for loot now, and what would be offered to throw away for it, cheapest first (quest items Clean Up is sure of, "
        .. "then your cheapest things, never rare or better). The loot window's own rows exist only while it is open: the last swap offered this "
        .. "session is kept here, with the loot, the room and the pairs as they were planned.",
    run = function()
        local space, candidates, unavailable, failed = ns.LootRoom()
        local last = ns.LastLootSwap() or ns.db.lastLootSwap
        local results = { room = Copy(space), candidates = Copy(candidates), unverified = unavailable, failed = failed and true or false,
            lastWindow = Copy(last) }
        local notes = {}
        if not space then
            results.notWorkedOut = "The bags could not be read completely."
            table.insert(notes, results.notWorkedOut)
        end
        if not last then table.insert(notes, "No loot window needed a swap this session or before the last logout, so there are no loot rows.") end
        local rows = {}
        for _, c in ipairs(candidates) do
            table.insert(rows, { itemID = c.itemID, count = c.count, value = c.value, sure = c.sure and "yes" or "", reason = c.reason or "" })
        end
        return { inputs = { maxThrowQuality = ns.LOOT_MAX_THROW_QUALITY, cleanUp = "the \"Clean Up list\" calculation (its sure quest items first)" },
            results = results, rows = rows, notes = notes,
            columns = { ITEM_COL, { key = "count", label = "Count", kind = "number", width = 1 }, { key = "value", label = "Worth", kind = "money", width = 2 },
                { key = "sure", label = "Sure", width = 1 }, { key = "reason", label = "Why", width = 5 } },
            summary = { { "Free slots", space and space.free or "-" }, { "Reagent bag slots", space and space.reagent or "-" },
                { "Could be thrown away", #candidates }, { "Last loot window", last and (#last.rows .. " row(s)") or "none this session" } } }
    end })

Add({ id = "source.runs", kind = "source", path = SAVED, title = "Packs and sorts as they ended",
    icon = "Interface\\Icons\\INV_Misc_Bag_08", code = "Bank.lua: ns.NotePackOutcome (BagBuddyDB.runLog)",
    about = "The last twelve packs and sorts as they ended: whether they finished, why they stopped, how many moved, how many had no room, and when. It is what the "
        .. "game really did, next to what the Packing and Sorting calculations plan.",
    keys = function() return { "runLog" } end,
    run = function()
        local rows = {}
        for _, r in ipairs(ns.db.runLog or {}) do
            table.insert(rows, { when = r.when and ((date and date("%Y-%m-%d %H:%M:%S", r.when)) or tostring(r.when)) or "", run = r.sort and ("sort " .. tostring(r.scope or "bags")) or tostring(r.key or "pack"),
                result = r.ok and (r.nochange and "nothing to move" or "finished") or "stopped", moved = r.moved or "", left = r.left or "", why = r.why or "" })
        end
        return { rows = rows, count = #rows,
            columns = { { key = "when", label = "When", width = 3 }, { key = "run", label = "Run", width = 2 }, { key = "result", label = "Result", width = 2 },
                { key = "moved", label = "Moved", width = 1 }, { key = "left", label = "No room", width = 1 }, { key = "why", label = "Why it stopped", width = 5 } },
            summary = { { "Runs kept", #rows } } }
    end })

-- what the export does not hold, and why (the list says it rather than claiming everything)
local NOT_EXPORTED = {
    { what = "Every move after the first round",
        why = "The calculations export the first round each plan makes (what moves and from where). The run itself reads the bags again after every step, picks "
            .. "the empty slot each item lands in and plans the next rounds then (Bank.lua, Sort.lua, BagSwap.lua, Loot.lua). How each of the last runs ended is "
            .. "in \"Packs and sorts as they ended\": finished or stopped, why, how many moved and how many had no room." },
    { what = "The single auctions of a scan",
        why = "Not kept: a scan keeps one price a day per item, with how many auctions it saw, the cheapest one and the pieces up, not the listings (Auction.lua)." },
    { what = "A letter or trade you started, your cursor and the Shift key",
        why = "They exist only while you use them (Mail.lua, Trade.lua). The vendor window's rows and ticks are in the vendor calculation (`window`); the letter and "
            .. "trade calculations say what Bag Buddy would offer, not what you picked." },
    { what = "Questie's own data",
        why = "Only its answers for the items Clean Up looked at are exported (Clean Up: quest evidence), not its quest and item database; its item to quest index is built in the background." },
    { what = "Your other characters' item decisions",
        why = "Not worked out: they need that character's level, class and professions as they are now. Their saved bags, banks and settings are in the data sources." },
    { what = "The loot window itself",
        why = "It exists only while you loot: the last swap it offered is kept (this session, and at logout for the next one), with its loot, room and pairs as planned (Loot.lua)." },
}

---------------------------------------------------------------------------
-- Every item Bag Buddy knows of: where it was seen; the facts of the ones it decides
---------------------------------------------------------------------------

local function KnownItems(snap)
    local items = {}
    local function Note(id, where)
        if type(id) ~= "number" then return end
        local it = items[id]
        if not it then
            it = { seenIn = {} }
            items[id] = it
        end
        it.seenIn[where] = true
    end
    local db = ns.db
    for key, list in pairs(db.bags or {}) do
        for _, rec in ipairs(list) do Note(rec.itemID, "bags of " .. key) end
    end
    for key, list in pairs(db.bank or {}) do
        for _, rec in ipairs(list) do Note(rec.itemID, "bank of " .. key) end
    end
    for _, rec in ipairs(db.warband or {}) do Note(rec.itemID, "warband bank") end
    for market, store in pairs(db.auction or {}) do
        for id in pairs(type(store) == "table" and store.items or {}) do Note(id, "auction scans " .. market) end
    end
    for id in pairs(db.vendorSold or {}) do Note(id, "vendor prices") end
    for key, profs in pairs(db.profMats or {}) do
        for _, set in pairs(profs) do
            for id in pairs(set) do Note(id, "materials of " .. key) end
        end
    end
    for key, recipes in pairs(db.recipes or {}) do
        for _, r in pairs(recipes) do
            Note(r.out, "recipes of " .. key)
            for _, id in ipairs(r.reagents or {}) do Note(id, "recipes of " .. key) end
        end
    end
    for key, store in pairs(db.pockets or {}) do
        for _, p in ipairs(type(store) == "table" and store.list or {}) do
            for id in pairs(p.items or {}) do Note(id, "lists of " .. key) end
        end
    end
    for key, parked in pairs(db.parked or {}) do
        for _, rec in pairs(parked) do Note(IDFromLink(rec.link), "parked by " .. key) end
    end
    -- the ones decided now: their facts and the tooltip they come from
    local entries = snap.Entries()
    local carried = Carried()
    for _, e in ipairs(entries) do
        Note(e.itemID, carried[e.bag] and "your bags" or "your bank")
        local it = items[e.itemID]
        if not it.facts and e.f then
            local f = {}
            for _, k in ipairs(FACTS) do f[k] = Copy(e.f[k]) end
            f.red, f.classes = Copy(e.f.red), Copy(e.f.classes)
            f.loaded = e.f.name ~= ""
            local ok, lines = pcall(TooltipLines, e.itemID)
            f.tooltip = ok and lines or nil
            it.facts = f
            it.ahPrice = ns.AHPrice(ns.PriceKey(e.itemID, e.link))
        end
    end
    -- the rest: what the game tells without asking its server
    local cached = C_Item and C_Item.IsItemDataCachedByID
    for id, it in pairs(items) do
        if C_Item and C_Item.GetItemInfoInstant then
            local _, _, _, loc, icon, classID, subClassID = C_Item.GetItemInfoInstant(id)
            it.classID, it.subClassID, it.equipLoc, it.icon = classID, subClassID, loc, icon
        end
        if it.facts then
            it.name, it.quality = it.facts.name, it.facts.quality
        elseif cached and cached(id) then
            local name, _, quality = C_Item.GetItemInfo(id)
            it.name, it.quality = name, quality
        end
    end
    return items
end

---------------------------------------------------------------------------
-- What is missing or old, and actually used: each with the step that helps
---------------------------------------------------------------------------

function ns.DebugGaps(snap)
    snap = snap or Snapshot()
    local gaps = {}
    local ok, entries = pcall(snap.Entries)
    entries = ok and entries or {}
    local notLoaded, sellable = 0, false
    for _, e in ipairs(entries) do
        if e.f and e.f.name == "" then notLoaded = notLoaded + 1 end
        if not e.bound and not e.quest then sellable = true end
    end
    if notLoaded > 0 then
        table.insert(gaps, { key = "items", what = notLoaded .. " of your items are not loaded by the game yet.",
            step = "Wait a few seconds, then press Export again." })
    end
    -- auction prices decide vendor or auction for what could be sold (only while Bag Buddy runs the bags)
    if sellable and ns.Full() and ns.AuctionKey and ns.AuctionKey() then
        local _, store = Market()
        local last = store and store.last
        if not last then
            table.insert(gaps, { key = "auction", what = "No auction house scan here yet.",
                step = "At an auction house of your faction, press Scan Prices." })
        elseif Now() - last > STALE_SCAN then
            table.insert(gaps, { key = "auction", what = "The last auction house scan is " .. Age(last) .. " old.",
                step = "At an auction house of your faction, press Scan Prices." })
        end
    end
    local unscanned = ns.ProfessionsUnscanned and ns.ProfessionsUnscanned() or {}
    if #unscanned > 0 then
        table.insert(gaps, { key = "professions", what = "Not read yet: " .. table.concat(unscanned, ", ") .. ".",
            step = "Open each of these professions' windows once." })
    end
    if not ns.BankOpen() and not (ns.db.bank and ns.db.bank[ns.CharKey()]) then
        table.insert(gaps, { key = "bank", what = "Your bank has never been seen.",
            step = "Visit a banker once: your bags are decided together with your bank." })
    end
    return gaps
end

---------------------------------------------------------------------------
-- The export
---------------------------------------------------------------------------

local madeThisSession = false   -- (made now: on disk only after a reload; else it was read back from the file)

function ns.DebugCatalog()
    return CATALOG
end

function ns.DebugEntry(id)
    return BY_ID[id]
end

-- one entry, run now (the window's tab); { error = text } when it fails
function ns.DebugRun(id, snap)
    local def = BY_ID[id]
    if not def then return nil end
    local ok, result = pcall(def.run, snap or Snapshot())
    if not ok then return { error = tostring(result) } end
    return result
end

local function Summary(list)
    local out = {}
    for _, pair in ipairs(list or {}) do table.insert(out, { label = pair[1], value = Copy(pair[2]), kind = pair[3] }) end
    return out
end

function ns.DebugDump(snap, gaps, usedCurrent)
    snap = snap or Snapshot()
    local version = C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON, "Version")
    local dump = { format = FORMAT, made = date and date("%Y-%m-%d %H:%M:%S") or "", madeAt = Now(), version = version,
        build = GetBuildInfo and table.concat({ GetBuildInfo() }, " ") or nil, file = ns.DEBUG_FILE, key = ns.DEBUG_KEY,
        gaps = Copy(gaps or {}), usedCurrentData = usedCurrent and true or false,
        sources = {}, calculations = {}, errors = {}, log = Copy(ns.printLog),
        coverage = { exported = {}, notExported = Copy(NOT_EXPORTED) } }
    for _, def in ipairs(CATALOG) do
        local ok, result = pcall(def.run, snap)
        local rec = { title = def.title, path = Copy(def.path), code = def.code, about = def.about, uses = Copy(def.uses) }
        if ok then
            rec.summary = Summary(result.summary)
            if def.kind == "source" then
                rec.freshness, rec.notes, rec.count = Copy(result.freshness), Copy(result.notes), result.count
                rec.data = Copy(result.data) or {}
                for _, key in ipairs(def.keys and def.keys() or {}) do rec.data[key] = Copy(ns.db[key]) end
            else
                rec.inputs, rec.results, rec.notes = Copy(result.inputs), Copy(result.results), Copy(result.notes)
            end
            table.insert(dump.coverage.exported, def.id)
        else
            rec.error = tostring(result)
            table.insert(dump.errors, def.id .. ": " .. rec.error)
        end
        dump[def.kind == "source" and "sources" or "calculations"][def.id] = rec
    end
    local ok, items = pcall(KnownItems, snap)
    if ok then dump.items = items else table.insert(dump.errors, "items: " .. tostring(items)) end
    return dump
end

-- (owner, 0.1.385) how big the export will be in the file. The game gives no file sizes, so this
-- counts the bytes as its saved-variables writer lays them out: one value a line, no indent, CRLF,
-- ["key"] = / [123] = before each value, none before a list's 1..n, "," after each (checked against a
-- real BagBuddy.lua: within 0.01%). One walk over the finished export, once, when it is made
local EOL = 2
local function Quoted(s)
    local _, n = s:gsub('[\\"\n\r]', "")
    return #s + 2 + n
end
local function Bytes(t)
    local total = 1 + EOL
    local n = #t
    for k, v in pairs(t) do
        local line
        if type(k) == "number" and k >= 1 and k <= n and k % 1 == 0 then
            line = 0
        elseif type(k) == "string" then
            line = Quoted(k) + 5
        else
            line = #tostring(k) + 5
        end
        local tv = type(v)
        if tv == "table" then line = line + Bytes(v)
        elseif tv == "string" then line = line + Quoted(v)
        elseif tv == "boolean" then line = line + (v and 4 or 5)
        else line = line + #tostring(v) end
        total = total + line + 1 + EOL
    end
    return total + 1
end
ns.DebugBytes = Bytes

-- ["debug"] = { ... }, in BagBuddyDB
local function ExportBytes(dump)
    return Quoted("debug") + 5 + Bytes(dump) + 1 + EOL
end

-- "about 12.3 MB (estimate)"; MB as the Finder and Explorer's details count them (1,000,000 bytes)
function ns.DebugSizeText(size)
    local bytes = type(size) == "table" and size.bytes or nil
    if type(bytes) ~= "number" then return "size not known" end
    local mb = bytes / 1000000
    if mb < 0.1 then return "under 0.1 MB (estimate)" end
    return string.format("about %.1f MB (estimate)", mb)
end

-- the button (and /bab debug): what is missing first, then the export
function ns.DebugExport(useCurrent)
    if not ns.db then return nil end
    local snap = Snapshot()
    local gaps = ns.DebugGaps(snap)
    if #gaps > 0 and not useCurrent then
        local lines = {}
        for _, g in ipairs(gaps) do table.insert(lines, "- " .. g.what .. " " .. g.step) end
        if StaticPopup_Show then StaticPopup_Show("BAGBUDDY_DEBUG_GAPS", table.concat(lines, "\n")) end
        return nil, gaps
    end
    local dump = ns.DebugDump(snap, gaps, #gaps > 0)
    dump.size = { estimate = true, of = ns.DEBUG_KEY, bytes = 0 }
    local ok, bytes = pcall(ExportBytes, dump)
    dump.size.bytes = ok and bytes or nil
    if not ok then table.insert(dump.errors, "size: " .. tostring(bytes)) end
    ns.db.debug = dump
    madeThisSession = true
    local n = 0
    for _ in pairs(dump.items or {}) do n = n + 1 end
    ns.Print("debug export prepared (" .. n .. " items, " .. ns.DebugSizeText(dump.size)
        .. "). The game writes it to disk when you reload or log out.")
    for _, err in ipairs(dump.errors) do ns.Print("could not export " .. err) end
    ns.Fire("debugExport")
    if ns.ShowDebugExport then ns.ShowDebugExport() end
    return dump
end

StaticPopupDialogs["BAGBUDDY_DEBUG_GAPS"] = {
    text = "Some of what Bag Buddy works from is missing or old:\n\n%s\n\nExport it as it is, or update it and press Export again.",
    button1 = "Use current data",
    button2 = "I'll update the data",
    OnAccept = function() ns.DebugExport(true) end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

-- the last export: nil, or the export with "pending" (made now, on disk after a reload) or "disk"
-- (read back from the file at this login)
function ns.DebugLast()
    local dump = ns.db and ns.db.debug
    if type(dump) ~= "table" or dump.format ~= FORMAT then return nil end
    return dump, madeThisSession and "pending" or "disk"
end

-- (owner, 0.1.385: one short line, the Settings row cut the longer one)
function ns.DebugLastText()
    local dump, state = ns.DebugLast()
    if not dump then return "" end
    local when = type(dump.madeAt) == "number" and date and date("%Y-%m-%d %H:%M", dump.madeAt) or tostring(dump.made)
    if state == "pending" then return when .. ", on disk after a reload" end
    return when .. ", on disk"
end

-- the three prompts to paste to your AI agent (Bag Buddy itself runs no AI), in this order (owner,
-- 0.1.385): a fresh export is there (only that), check the calculations, check and fix. Each with a
-- short line for the window. The time is the export's own, not the window's
function ns.DebugPrompts(dump)
    local made, version = tostring(dump.made), tostring(dump.version or "?")
    local where = ns.DEBUG_FILE .. " under " .. ns.DEBUG_KEY
    local export = "Bag Buddy debug export made " .. made .. " (version " .. version .. "), in " .. where .. "."
    local check = "Check its calculations independently: for each entry of debug.calculations work the results out again "
        .. "from its recorded inputs (with debug.sources and debug.items), following the rule in its \"about\" and the code it names, "
        .. "without running Bag Buddy's own code to check itself. List every result that differs: the calculation, the input, "
        .. "what you expected and what was recorded. Also list debug.gaps, debug.errors and what debug.coverage.notExported says is not in it."
    local fresh = "I made a fresh Bag Buddy debug export on " .. made .. " (version " .. version .. "). It is in " .. where .. "."
    if dump.usedCurrentData then
        fresh = fresh .. " Some data was missing or old when I made it: debug.gaps says what."
    end
    fresh = fresh .. " Use it as context for the task we are working on when I explain a bug. This only lets you know it "
        .. "is there: do not start checking or fixing anything because of this message."
    return {
        { key = "fresh", title = "Fresh export ready",
            about = "Tell your AI agent that a fresh export with current data is available.",
            text = fresh },
        { key = "check", title = "Check the calculations",
            about = "Ask your AI agent to check every calculation and report what differs.",
            text = export .. " " .. check .. " Report only, change nothing." },
        { key = "fix", title = "Check the calculations and fix the bugs",
            about = "Ask your AI agent to check them and fix the bugs on a separate branch.",
            text = export .. " " .. check
                .. " For each difference find the root cause in Bag Buddy's code (each calculation names its file and function), "
                .. "and fix it on a separate branch named calculation-fix, with a regression test built from the recorded inputs, "
                .. "and run the tests. If a difference is still there after 3 attempts, stop and ask me how to go on; go on without me "
                .. "only if I have asked for longer unattended work. Do not merge it." },
    }
end

---------------------------------------------------------------------------
-- The tree of the List calculations window (pure): folders from each entry's path
---------------------------------------------------------------------------

local function Folders(entries)
    local root = { order = {}, children = {} }
    for _, e in ipairs(entries) do
        local node, key = root, nil
        for _, name in ipairs(e.path or {}) do
            key = key and (key .. "/" .. name) or name
            local child = node.children[name]
            if not child then
                child = { name = name, key = key, order = {}, children = {} }
                node.children[name] = child
                table.insert(node.order, child)
            end
            node = child
        end
        table.insert(node.order, { leaf = e })
    end
    return root
end

-- the rows shown: { depth, label, folder, key, open } or { depth, label, id, entry }. expanded[key]
-- opens a folder; compact: a folder whose only child is a folder is one row ("a/b/c")
function ns.CalcTree(entries, expanded, compact)
    local rows = {}
    local function Walk(node, depth)
        for _, child in ipairs(node.order) do
            if child.leaf then
                table.insert(rows, { depth = depth, label = child.leaf.title, id = child.leaf.id, entry = child.leaf })
            else
                local folder, label = child, child.name
                while compact and #folder.order == 1 and not folder.order[1].leaf do
                    folder = folder.order[1]
                    label = label .. "/" .. folder.name
                end
                local open = expanded[folder.key] and true or false
                table.insert(rows, { depth = depth, label = label, folder = true, key = folder.key, open = open })
                if open then Walk(folder, depth + 1) end
            end
        end
    end
    Walk(Folders(entries), 0)
    return rows
end

-- every folder above an entry opened (none closed); its row's index in the tree, nil when not there
function ns.CalcReveal(entries, id, expanded, compact)
    local entry
    for _, e in ipairs(entries) do
        if e.id == id then entry = e break end
    end
    if not entry then return nil end
    local key
    for _, name in ipairs(entry.path or {}) do
        key = key and (key .. "/" .. name) or name
        expanded[key] = true
    end
    for i, row in ipairs(ns.CalcTree(entries, expanded, compact)) do
        if row.id == id then return i end
    end
end

-- every folder of the catalogue, open (the window starts with all of it shown)
function ns.CalcFolders(entries)
    local keys = {}
    for _, e in ipairs(entries) do
        local key
        for _, name in ipairs(e.path or {}) do
            key = key and (key .. "/" .. name) or name
            keys[key] = true
        end
    end
    return keys
end
