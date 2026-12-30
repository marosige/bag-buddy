--[[
Bag Buddy - auction house prices. A companion window reads every auction at
once (C_AuctionHouse.ReplicateItems), boils each item down to one price for the day (the cheap end of
what is listed, without outliers) and keeps 14 days of them. ns.AHPrice(itemID) is the price to
expect when you sell: recent days count more, one odd day is ignored, a steady trend is followed
halfway to tomorrow. Rules.lua uses it to choose between a vendor and the auction house; item
tooltips show it as "Auction" (and "Vendor") lines of their own, Shift for one item. Buying and selling stay the game's.
]]

local ADDON, ns = ...

local KEEP_DAYS = 14
local HALF_LIFE = 3       -- days: a day this old counts half
local MIN_LISTINGS = 3    -- fewer auctions seen in all: no price
-- (owner, 2026-12-20: "scan fast, then process: you have to stand there for it") reading takes most of a frame, working
-- out the prices afterwards only a sliver of it, so the game stays smooth while you walk away
local READ_MS, WORK_MS = 25, 6           -- milliseconds of a frame for each
local READ_STEP, WORK_STEP = 200, 500    -- auctions read, and operations done, between two looks at the clock
local TIMEOUT = 180       -- seconds to wait for the auction house's answer
local WAIT = 15 * 60      -- the server answers a full scan only this often

local function Today()
    return math.floor((GetServerTime and GetServerTime() or time()) / 86400)
end
ns.AuctionToday = Today   -- (the day the prices are counted from: the debug export records it)

local function Version()
    return C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON, "Version") or nil
end

---------------------------------------------------------------------------
-- The math (pure)
---------------------------------------------------------------------------

-- One scan, one item: list = { { unit, count }, ... } -> the day's price, how many auctions stand near it, the cheapest one
-- that is believed, how many pieces are up in all.
-- A few auctions under a quarter of the median are left out (a 1c troll, a typo); a whole crowd of
-- them (3 or more, a tenth of what is listed) is the real market and the high ones are the joke: then
-- the quarter is of their median. Of what is left the cheapest
-- 15% of what is listed (up to 30% while prices don't jump 20%), weighted by count, without those
-- 1.5 standard deviations off.
local function ScanPrice(list, tick)
    if #list == 0 then return nil end
    if #list <= 1000 then
        table.sort(list, function(a, b) return a[1] < b[1] end)
        if tick then tick(#list) end
    else
        local width, tmp = 1, {}
        while width < #list do
            for start = 1, #list, width * 2 do
                local a, b = start, math.min(start + width, #list + 1)
                local aEnd, bEnd = b - 1, math.min(start + width * 2 - 1, #list)
                for i = start, bEnd do
                    if a <= aEnd and (b > bEnd or list[a][1] <= list[b][1]) then
                        tmp[i], a = list[a], a + 1
                    else
                        tmp[i], b = list[b], b + 1
                    end
                    if tick then tick(1) end
                end
            end
            list, tmp = tmp, list
            width = width * 2
        end
    end
    local total = 0
    for _, l in ipairs(list) do total = total + l[2]; if tick then tick(1) end end
    if total <= 0 then return nil end
    local pieces = total
    -- the price half of what is in the set is listed at or under
    local function Median(set, quantity)
        local sum = 0
        for _, l in ipairs(set) do
            sum = sum + l[2]
            if tick then tick(1) end
            if sum > quantity / 2 then return l[1] end
        end
        return set[#set][1]
    end
    local floor = Median(list, total) / 4
    local below, belowTotal = {}, 0
    for _, l in ipairs(list) do
        if tick then tick(1) end
        if l[1] < floor then
            table.insert(below, l)
            belowTotal = belowTotal + l[2]
        end
    end
    if #below >= 3 and belowTotal >= total / 10 then floor = Median(below, belowTotal) / 4 end
    local sane = {}
    total = 0
    local cum
    for _, l in ipairs(list) do
        if tick then tick(1) end
        if l[1] >= floor then
            table.insert(sane, l)
            total = total + l[2]
        end
    end
    local taken, prev = {}, nil
    cum = 0
    for i, l in ipairs(sane) do
        if tick then tick(1) end
        if i > 1 then
            if cum >= total * 0.30 then break end
            if cum >= total * 0.15 and l[1] > prev * 1.2 then break end
        end
        table.insert(taken, l)
        cum, prev = cum + l[2], l[1]
    end
    local function Mean(set)
        local s, n = 0, 0
        for _, l in ipairs(set) do s, n = s + l[1] * l[2], n + l[2]; if tick then tick(1) end end
        return s / n
    end
    local mean = Mean(taken)
    local var, n = 0, 0
    for _, l in ipairs(taken) do var, n = var + l[2] * (l[1] - mean) ^ 2, n + l[2]; if tick then tick(1) end end
    local std = math.sqrt(var / n)
    if std > 0 then
        local kept = {}
        for _, l in ipairs(taken) do
            if tick then tick(1) end
            if math.abs(l[1] - mean) <= 1.5 * std then table.insert(kept, l) end
        end
        if #kept > 0 then
            mean = Mean(kept)
        end
    end
    local seen = 0
    for _, l in ipairs(sane) do
        if l[1] >= mean / 1.2 and l[1] <= mean * 1.2 then seen = seen + (l[3] or 1) end
        if tick then tick(1) end
    end
    return math.floor(mean + 0.5), seen, math.floor(sane[1][1] + 0.5), pieces
end

function ns.ScanPrice(list)
    return ScanPrice(list)
end

local scan                                   -- the full scan that runs, see The scan
local cache, cacheMarket, cacheDay = {}, nil, nil   -- (ns.AHPrice)
local Store

-- (owner, 2026-12-27: "keep the price then too, not only at a full scan") what was looked up for one item counts as today's
-- price of it, by the scan's own rule. One price a day: looking again only brings it up to date, and the same auctions read
-- again change nothing. A look with too few auctions does not replace a day that had enough.
-- list = { { unit price, count, auctions (1 when not said) }, ... }, part = the game sent only a part of them (how many are up
-- is not known from it) -> true when the day changed
function ns.KeepLookedUpPrice(itemID, list, part)
    if not (itemID and ns.AuctionOn()) or scan then return false end
    local which = ns.AtNeutralAuctions()
    if which == nil then return false end
    local price, seen, low, pieces = ScanPrice(list)
    local store = price and Store(which and "Neutral" or nil)
    if not store or not store.items then return false end
    local day, days = Today(), store.items[itemID] or {}
    local old = days[day]
    if old then
        if (old[2] or 0) >= MIN_LISTINGS and seen < MIN_LISTINGS then return false end
    end
    if part then pieces = old and old.up and math.max(old.up, pieces) or nil end
    if old and old[1] == price and old[2] == seen and old.low == low and old.up == pieces then return false end
    days[day] = { price, seen, low = low, up = pieces }
    store.items[itemID] = days
    cache = {}
    ns.Fire("rulesChanged")
    return true
end

-- (pure) what the days are measured against: the middle one of the last five scans (of an even number the lower middle).
-- (owner, 2026-12-27: "as if it had believed an old fake price") weighted by age, yesterday's scan alone outweighed four older
-- ones, and one odd day became the usual price while the true ones were left out. A price that stays is believed at its third
-- scan. pts = { { p = price, t = when (larger: later) } }
local LEVEL_SCANS = 5
function ns.UsualLevel(pts)
    local last = {}
    for _, q in ipairs(pts) do table.insert(last, q) end
    if #last == 0 then return nil end
    table.sort(last, function(a, b) return a.t > b.t end)
    local prices = {}
    for i = 1, math.min(LEVEL_SCANS, #last) do prices[i] = last[i].p end
    table.sort(prices)
    return prices[math.floor((#prices + 1) / 2)]
end

-- (pure; owner, 2026-12-27: "should it not say how many there were, and when?") how many pieces are up as a rule: the middle
-- of the days before today that counted them (days = { [day] = record }); nil: under SUPPLY_DAYS.
-- ns.SupplyNow = "many" | "few" | nil (as usual), by SUPPLY_OFF times and SUPPLY_LEAST pieces at the least; part = at least so many
local SUPPLY_DAYS, SUPPLY_OFF, SUPPLY_LEAST = 3, 1.5, 3
function ns.UsualSupply(days, today)
    local list = {}
    for day, rec in pairs(days or {}) do
        if today - day > 0 and today - day < KEEP_DAYS and rec.up then table.insert(list, rec.up) end
    end
    if #list < SUPPLY_DAYS then return nil end
    table.sort(list)
    return list[math.floor((#list + 1) / 2)]
end

function ns.SupplyNow(count, usual, part)
    if not (count and usual) or math.abs(count - usual) < SUPPLY_LEAST then return nil end
    if count >= usual * SUPPLY_OFF then return "many" end
    if not part and count * SUPPLY_OFF <= usual then return "few" end
    return nil
end

-- (pure) a day too far from that level counts in no average
function ns.OddPrice(price, level) return price < level / 2 or price > level * 2 end

-- The price to expect, from the days kept: days = { [day] = { price, auctions } }.
local function EstimatePrice(days, today, accept)
    local pts = {}
    for day, rec in pairs(days) do
        local age = today - day
        if age >= 0 and age < KEEP_DAYS and (rec[1] or 0) > 0 and (not accept or accept(rec[1])) then
            table.insert(pts, { t = -age, p = rec[1], w = 0.5 ^ (age / HALF_LIFE), n = rec[2] or 1 })
        end
    end
    if #pts == 0 then return nil end
    table.sort(pts, function(a, b) return a.p < b.p end)
    local level = ns.UsualLevel(pts)
    -- days far from it are left out; the rest, recent ones counting more
    local kept, sw, sp, seen = {}, 0, 0, 0
    for _, q in ipairs(pts) do
        if not ns.OddPrice(q.p, level) then
            table.insert(kept, q)
            sw, sp = sw + q.w, sp + q.w * q.p
            seen = seen + q.n
        end
    end
    if seen < MIN_LISTINGS then return nil end
    level = sp / sw
    if #kept < 3 then return math.floor(level + 0.5), kept end
    -- a steady trend (weighted least squares over the days), followed halfway to tomorrow
    local mt = 0
    for _, q in ipairs(kept) do mt = mt + q.w * q.t end
    mt = mt / sw
    local cov, var = 0, 0
    for _, q in ipairs(kept) do
        cov = cov + q.w * (q.t - mt) * (q.p - level)
        var = var + q.w * (q.t - mt) ^ 2
    end
    if var <= 0 then return math.floor(level + 0.5), kept end
    local tomorrow = level + cov / var * (1 - mt)
    local forecast = math.max(kept[1].p, math.min(kept[#kept].p, (level + tomorrow) / 2))
    return math.floor(forecast + 0.5), kept
end

function ns.EstimatePrice(days, today, accept)
    return (EstimatePrice(days, today, accept))
end

---------------------------------------------------------------------------
-- What is kept: BagBuddyDB.auction[faction and ruleset] = { last = time, items = { [itemID] = days } },
-- days = { [day] = { price (the cheap average), auctions near it, low = the cheapest, up = pieces up } }. low and up go by
-- name: a record may hold a third number that means nothing (owner, 2026-12-27: "Cheapest 2c")
---------------------------------------------------------------------------

-- (owner, 0.1.313: Bag Buddy does not use the goblins' auction houses) a scan at a neutral one is
-- kept apart, under "Neutral", and never priced from. Stranglethorn (Booty Bay), Tanaris
-- (Gadgetzan), Winterspring (Everlook)
local NEUTRAL_ZONES = { [1434] = true, [1446] = true, [1452] = true }

local function AtNeutral()
    local id = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    if not id then return nil end
    for _ = 1, 8 do
        if NEUTRAL_ZONES[id] then return true end
        local info = C_Map.GetMapInfo and C_Map.GetMapInfo(id)
        if not info then return nil end
        id = info and info.parentMapID
        if not id or id == 0 then return false end
    end
    return nil
end

ns.AtNeutralAuctions = AtNeutral

-- (owner, 0.1.338) every character of a faction on the same ruleset sees the same auction house:
-- the scans are kept per faction and ruleset ("Horde PvE"), for all your characters there. Forever
-- gives an empty realm name, so the ruleset is the realm's name when there is one, else the game
-- mode's record id (not verified in game: /bab debug shows what the game says)
function ns.Ruleset()
    local realm = GetRealmName and GetRealmName()
    if type(realm) == "string" and realm:find("%S") then return realm end
    local id = C_GameRules and C_GameRules.GetCurrentGameModeRecordID and C_GameRules.GetCurrentGameModeRecordID()
    if type(id) == "number" and id > 0 and id ~= math.huge and id % 1 == 0 then return "mode " .. id end
    return nil
end

function ns.AuctionKey(which)
    local faction = which or (UnitFactionGroup and UnitFactionGroup("player"))
    local ruleset = ns.Ruleset()
    if not faction or faction == "" or not ruleset then return nil end
    return faction .. " " .. ruleset
end

function Store(which)
    local db = ns.db
    if not db then return nil end
    local faction = which or (UnitFactionGroup and UnitFactionGroup("player"))
    if not faction or faction == "" then return nil end
    if not which and faction ~= "Alliance" and faction ~= "Horde" then return nil end
    db.auction = db.auction or {}
    local key = ns.AuctionKey(which)
    if not key then return nil end
    if not db.auction[key] then
        db.auction[key] = { items = {} }
    end
    return db.auction[key]
end

-- the price to expect for one of this item at the auction house, or nil
-- joke listings (owner: a quest book offered from 1 copper to 1000 gold): a quest item no vendor
-- buys, asked for under a silver, has no market. Real goods of that kind (coins, scourgestones) go
-- for more
local QUEST_CLASS, JOKE_BELOW = 12, 100
-- (the debug export records the rules the prices were worked out by)
ns.AUCTION_RULES = { keepDays = KEEP_DAYS, halfLife = HALF_LIFE, minListings = MIN_LISTINGS,
    jokeBelow = JOKE_BELOW, jokeClass = QUEST_CLASS }

-- (owner, 2026-12-27) "... of the Tiger" and "... of the Monkey" are one item number with different prices: gear is
-- priced by its whole name too, under "<itemID>:<name>". Where a function takes an itemID for a price, it takes that
local function BaseID(key)
    if type(key) ~= "string" then return key end
    return tonumber(key:match("^(%d+):")), key:match("^%d+:(.*)$")
end
ns.PriceItem = BaseID

local function Gear(itemID)
    local get = C_Item and C_Item.GetItemInfoInstant
    local classID = get and select(6, get(itemID))
    return classID == 2 or classID == 4
end

local function BaseName(itemID)
    local name = C_Item.GetItemNameByID and C_Item.GetItemNameByID(itemID) or C_Item.GetItemInfo(itemID)
    return type(name) == "string" and name ~= "" and name or nil
end

-- what the price of this very item is kept under: its number, or with its name where that says more than the number
function ns.PriceKey(itemID, link)
    local name = itemID and type(link) == "string" and link:match("|h%[(.-)%]|h")
    if not name or not Gear(itemID) then return itemID end
    local base = BaseName(itemID)
    if not base then
        if ns.AwaitItem then ns.AwaitItem(itemID) end
        return itemID
    end
    return name ~= base and (itemID .. ":" .. name) or itemID
end

local function Joke(itemID, price)
    if price >= JOKE_BELOW then return false end
    itemID = BaseID(itemID)
    if not (C_Item and C_Item.GetItemInfo) then return nil end
    local ok, sells, class = pcall(function() return select(11, C_Item.GetItemInfo(itemID)) end)
    if not ok or type(sells) ~= "number" or type(class) ~= "number" then return nil end
    return sells == 0 and class == QUEST_CLASS
end

-- the days kept of an item here, with what makes a day count (a joke price does not): for the price advice
function ns.AuctionDays(itemID)
    local store = itemID and Store()
    local days = store and store.items[itemID]
    if not days then return nil end
    return days, function(price) return Joke(itemID, price) == false end
end

-- (owner, 2026-12-27: "what never had an auction price should not go on the auction list by itself") on how many of the
-- days kept the whole auction house was read: a day with this many different items is a scan, not items looked up one by one
local SCAN_ITEMS, ENOUGH_SCANS = 100, 3
local scanDays = {}   -- { items = the table counted, day = when, n }
function ns.AuctionScanDays()
    local store, today = Store(), Today()
    if not (store and store.items) then return 0 end
    if scanDays.items ~= store.items or scanDays.day ~= today then
        local per, n = {}, 0
        for _, days in pairs(store.items) do
            for day in pairs(days) do
                if today - day < KEEP_DAYS then per[day] = (per[day] or 0) + 1 end
            end
        end
        for _, count in pairs(per) do if count >= SCAN_ITEMS then n = n + 1 end end
        scanDays = { items = store.items, day = today, n = n }
    end
    return scanDays.n
end

-- what the scans know of an item: "priced" | "few" (seen, too seldom for a price) | "never" (not once in enough scans) |
-- "unknown" (too few scans to say). An "of the Tiger" not seen yet while its plain number was: "few"
function ns.AuctionSeen(itemID, link)
    if not itemID or not ns.AuctionOn() then return "unknown" end
    local store, key = Store(), ns.PriceKey(itemID, link)
    if not (store and store.items) then return "unknown" end
    if ns.AHPrice(key) then return "priced" end
    if store.items[key] or store.items[itemID] then return "few" end
    return ns.AuctionScanDays() >= ENOUGH_SCANS and "never" or "unknown"
end

function ns.AHPrice(itemID)
    if not itemID or not ns.AuctionOn() then return nil end
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    if faction ~= "Alliance" and faction ~= "Horde" then return nil end
    local market, day = ns.AuctionKey(), Today()
    if not market then return nil end
    if market ~= cacheMarket or day ~= cacheDay then
        cache = {}
        cacheMarket, cacheDay = market, day
    end
    local v = cache[itemID]
    if v == nil then
        local store = Store()
        local days = store and store.items[itemID]
        local unknown = false
        local function Accept(price)
            local joke = Joke(itemID, price)
            if joke == nil then unknown = true; return false end
            return not joke
        end
        v = days and ns.EstimatePrice(days, day, Accept) or false
        if not unknown then cache[itemID] = v end
    end
    if v and Joke(itemID, v) then return nil end
    -- under what a vendor sells it for (owner, 2026-12-27: "who would buy it at the auction house?")
    local cap = v and ns.VendorCap(itemID)
    if cap and v > cap then return cap end
    return v or nil
end

-- the most an auction of it can ask when a vendor sells it too: 1 copper under the vendor (nil: no vendor seen with it)
function ns.VendorCap(itemID)
    local sold = ns.db.vendorSold and ns.db.vendorSold[(BaseID(itemID))]
    return sold and sold > 1 and sold - 1 or nil
end

-- (pure; owner, 0.1.313, 0.1.321) how the price now compares with the usual one: ratio, usual,
-- source. With a scan today: it over the weighted median of the days before ("today"); else the
-- estimate (the trend followed) over the weighted median of all days ("trend"). 3 days at least
function ns.PriceMood(days, today, accept)
    local estimate, kept = EstimatePrice(days, today, accept)
    if not estimate then return nil end
    local now
    for _, q in ipairs(kept) do if q.t == 0 then now = q.p break end end
    local fresh = now ~= nil
    local pts, sum = {}, 0
    for _, q in ipairs(kept) do
        if not fresh or q.t < 0 then
            table.insert(pts, q)
            sum = sum + q.w
        end
    end
    if #pts < 3 then return nil end
    table.sort(pts, function(a, b) return a.p < b.p end)
    local acc, usual = 0, pts[#pts].p
    for _, q in ipairs(pts) do
        acc = acc + q.w
        if acc >= sum / 2 then usual = q.p break end
    end
    if fresh then return now / usual, usual, "today" end
    return estimate / usual, usual, "trend"
end

-- today's scan against the usual price; the trend moves less, so a smaller step counts
local MOOD = { today = { 1.15, 0.85 }, trend = { 1.08, 0.92 } }
-- your auction items together: "high" | "low" | "normal" (or nil when not known), and "today" when
-- today's scan priced most of their worth, else "trend". items = { [itemID] = count }
function ns.AuctionMood(items)
    local store = Store()
    if not store then return nil end
    local today, now, usual, fresh = Today(), 0, 0, 0
    for itemID, count in pairs(items) do
        local days = store.items[itemID]
        local ratio, base, source
        if days then
            ratio, base, source = ns.PriceMood(days, today, function(price)
                return Joke(itemID, price) == false
            end, true)
        end
        if ratio then
            now = now + ratio * base * count
            usual = usual + base * count
            if source == "today" then fresh = fresh + base * count end
        end
    end
    if usual <= 0 then return nil end
    local source = fresh * 2 >= usual and "today" or "trend"
    local high, low = MOOD[source][1], MOOD[source][2]
    local r = now / usual
    return r >= high and "high" or r <= low and "low" or "normal", source
end

function ns.LastAuctionScan()
    local store = Store()
    return store and store.last
end

---------------------------------------------------------------------------
-- What vendors sell (learned at each vendor you open): the most an auction of it is worth
---------------------------------------------------------------------------

-- one of the vendor's items: price of one, when it is sold for money and never runs out
local function VendorItem(i)
    local price, stack, available, extended
    if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
        local info = C_MerchantFrame.GetItemInfo(i)
        if info then price, stack, available, extended = info.price, info.stackCount, info.numAvailable, info.hasExtendedCost end
    elseif GetMerchantItemInfo then
        local _
        _, _, price, stack, available, _, _, extended = GetMerchantItemInfo(i)
    end
    if (price or 0) <= 0 or available ~= -1 or extended then return nil end
    return math.floor(price / math.max(stack or 1, 1) + 0.5)
end

function ns.LearnVendor()
    if not (ns.db and GetMerchantNumItems and GetMerchantItemID) then return end
    ns.db.vendorSold = ns.db.vendorSold or {}
    local changed = false
    for i = 1, GetMerchantNumItems() do
        local itemID, price = GetMerchantItemID(i), VendorItem(i)
        if itemID and price and ns.db.vendorSold[itemID] ~= price then
            ns.db.vendorSold[itemID] = price
            changed = true
        end
    end
    if changed then ns.Fire("rulesChanged") end
end

local vendor = CreateFrame("Frame")
pcall(vendor.RegisterEvent, vendor, "MERCHANT_SHOW")
vendor:SetScript("OnEvent", function() ns.LearnVendor() end)

---------------------------------------------------------------------------
-- The scan
---------------------------------------------------------------------------

local driver = CreateFrame("Frame")
local events = CreateFrame("Frame")
local UpdateButton

local function Market()
    local neutral = AtNeutral()
    if neutral == nil then return nil end
    if neutral then return ns.AuctionKey("Neutral"), "Neutral" end
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    if faction ~= "Alliance" and faction ~= "Horde" then return nil end
    return ns.AuctionKey(), nil
end

local function ScanContextValid()
    local s = scan
    local valid = s and _G.AuctionHouseFrame and _G.AuctionHouseFrame:IsShown()
        and Market() == s.market and Today() == s.day
    return scan == s and valid
end

-- the part of a scan that needs the auction house: waiting for its answer and the two reads
local function AtAuctionHouse(s)
    return s.state == "wait" or s.state == "read" or s.state == "verify"
end

-- (owner, 2026-12-19) a scan makes the game send item data for every auction it reads; each of those redrew the
-- bags' marks and the "After selling" sum, which flickered. Rules.lua leaves them alone while a scan runs, and
-- they are redrawn once when it ends, finished or stopped.
function ns.ScanRunning() return scan ~= nil end

-- saved: the new prices are in, every decision is made again with them
-- (owner, 0.1.417) how the last scan ended is kept with the prices (stage, how far it had read, what it said, the
-- version that ran it, how long each part took): the chat line alone is gone after a reload
local function Finish(message, saved)
    local s = scan
    driver:SetScript("OnUpdate", nil)
    events:UnregisterEvent("REPLICATE_ITEM_LIST_UPDATE")
    scan = nil
    if s and s.check and message then message = (message:gsub("^auction house scan stopped", "auction house check stopped")) end
    if s and ns.db then
        ns.db.auctionScan = { at = time(), text = message or "", stage = s.state, read = s.index, total = s.total,
            waited = math.floor(s.waited or 0), reading = s.reading, working = s.working, check = s.check or nil, version = Version() }
    end
    if message then ns.Print(message) end
    if UpdateButton then UpdateButton() end
    if saved then
        ns.Fire("rulesChanged")
    elseif s then
        ns.MarkDirty()
        ns.Fire("placesChanged")
    end
end

-- one auction as read, for the lines that say why a scan stopped
local function Row(i, itemID, count, buyout)
    return string.format("auction %d: itemID %s, count %s, buyout %s", i + 1, tostring(itemID), tostring(count), tostring(buyout))
end

-- a Lua error, short enough for a chat line
local function Failed(err)
    return "auction house scan stopped: processing failed (" .. tostring(err):gsub("%s+", " "):sub(1, 160) .. ")."
end

-- true while there is time left in this frame (without the game's clock: five steps)
local function Budget(ms)
    local clock = debugprofilestop
    if clock then
        local stop = clock() + ms
        return function() return clock() < stop end
    end
    local left = 5
    return function()
        left = left - 1
        return left > 0
    end
end

-- The auctions as read -> the day's prices -> the new history, beside the one in use until the end (Commit). A
-- coroutine: it gives way when its part of the frame is used up (s.more)
local function Prepare(s)
    local work = 0
    local function Tick(n)
        work = work + n
        if work >= WORK_STEP then
            work = 0
            if not s.more() then coroutine.yield() end
        end
    end
    local ids, counts, buyouts, names, byItem, variants = s.ids, s.counts, s.buyouts, s.names, {}, {}
    for i = 1, s.total do
        local buyout = buyouts[i]
        if buyout > 0 then
            local itemID, count = ids[i], counts[i]
            local list = byItem[itemID]
            if not list then
                list = {}
                byItem[itemID] = list
                s.items = s.items + 1
            end
            list[#list + 1] = { buyout / count, count }
            local name = names[i]
            if name and name ~= BaseName(itemID) then
                local key = itemID .. ":" .. name
                variants[key] = variants[key] or {}
                table.insert(variants[key], { buyout / count, count })
            end
            s.auctions = s.auctions + 1
        end
        s.grouped = i
        Tick(1)
    end
    s.ids, s.counts, s.buyouts, s.names = nil, nil, nil, nil
    local found = {}   -- [itemID or key] = the day's record
    for itemID, list in pairs(byItem) do
        local price, count, low, pieces = ScanPrice(list, Tick)
        if price then found[itemID] = { price, count, low = low, up = pieces } end
        byItem[itemID] = nil
        s.done = s.done + 1
        Tick(1)
    end
    for key, list in pairs(variants) do
        local price, count, low, pieces = ScanPrice(list, Tick)
        if price then found[key] = { price, count, low = low, up = pieces } end
        variants[key] = nil
        Tick(1)
    end
    s.state = "save"
    local store = Store(s.which)
    if not store or not store.items then error("market history is unavailable") end
    s.store, s.oldItems = store, store.items
    local staged = {}
    for itemID, days in pairs(store.items) do
        local copy = {}
        for day, rec in pairs(days) do
            if s.day - day < KEEP_DAYS then copy[day] = rec end
            Tick(1)
        end
        if next(copy) then staged[itemID] = copy end
        Tick(1)
    end
    for itemID, rec in pairs(found) do
        local days = staged[itemID] or {}
        local old = days[s.day]
        if not old or (old[2] or 0) < MIN_LISTINGS or rec[2] >= MIN_LISTINGS then days[s.day] = rec end
        staged[itemID] = days
        Tick(1)
    end
    s.staged = staged
end

-- the new history takes the old one's place, at once
local function Commit(s)
    s.working = math.floor((GetTime() - s.since) * 10 + 0.5) / 10
    if Store(s.which) ~= s.store or s.store.items ~= s.oldItems then
        return Finish("auction house scan stopped: the market changed.")
    end
    if s.check then
        return Finish(string.format("auction house check: the %d auctions the game holds (%d items) read the same twice and could be saved; nothing was changed.",
            s.auctions, s.done))
    end
    s.store.items, s.store.last = s.staged, s.readAt
    cache = {}
    Finish(string.format("auction house scanned: %d auctions, %d items.", s.auctions, s.done), true)
end

-- a few auctions read into flat lists, or (the second read) compared with them. Returns why to stop, nil: go on
local function ReadStep(s)
    local get, verify = C_AuctionHouse.GetReplicateItemInfo, s.state == "verify"
    local ids, counts, buyouts, names = s.ids, s.counts, s.buyouts, s.names
    local last = math.min(s.index + READ_STEP, s.total) - 1
    for i = s.index, last do
        s.at = i
        local name, _, count, _, _, _, _, _, _, buyout, _, _, _, _, _, _, itemID = get(i)
        if type(itemID) ~= "number" or itemID <= 0 or itemID % 1 ~= 0
            or type(count) ~= "number" or count <= 0 or count % 1 ~= 0
            or type(buyout) ~= "number" or buyout < 0 or buyout == math.huge or buyout % 1 ~= 0 then
            return "an auction was incomplete (" .. Row(i, itemID, count, buyout) .. ")."
        end
        local n = i + 1
        -- (gear only; the game may not have a name yet at the first read: the second one fills it in)
        if not names[n] and type(name) == "string" and name ~= "" and Gear(itemID) then names[n] = name end
        if not verify then
            ids[n], counts[n], buyouts[n] = itemID, count, buyout
        elseif ids[n] ~= itemID or counts[n] ~= count or buyouts[n] ~= buyout then
            return "the auctions changed while they were read (" .. Row(i, ids[n], counts[n], buyouts[n])
                .. "; now " .. Row(i, itemID, count, buyout):gsub("^auction %d+: ", "") .. ")."
        end
    end
    s.index = last + 1
end

-- as many auctions as fit in the frame. Read twice, right after each other: only what reads the same twice is
-- used. Then the auction house is not needed any more
local function Read()
    local s = scan
    local ok, total = pcall(C_AuctionHouse.GetNumReplicateItems)
    if scan ~= s then return end
    if not ok or total ~= s.total then
        return Finish("auction house scan stopped: the number of auctions changed (" .. tostring(s.total) .. " to " .. tostring(total) .. ").")
    end
    local more = Budget(READ_MS)
    repeat
        local done, why = pcall(ReadStep, s)
        if scan ~= s then return end
        if not done then
            return Finish("auction house scan stopped: reading auction " .. ((s.at or 0) + 1) .. " failed (" .. tostring(why):sub(1, 120) .. ").")
        end
        if why then return Finish("auction house scan stopped: " .. why) end
    until s.index >= s.total or not more()
    if s.index < s.total then return end
    if s.state == "read" then
        s.state, s.index = "verify", 0
        return
    end
    s.reading, s.since = math.floor((GetTime() - s.since) * 10 + 0.5) / 10, GetTime()
    s.readAt = time()
    s.state = "sum"
    s.worker = coroutine.create(function() Prepare(s) end)
    if not s.check then ns.Print(string.format("%d auctions read: you can leave the auction house, the prices follow.", s.total)) end
end

-- percent of the part a scan is in, and whether it still needs the auction house; nil while it waits for the answer
function ns.ScanProgress()
    if not scan or scan.state == "wait" then return nil end
    if scan.state == "read" then return math.floor(50 * scan.index / scan.total), true end
    if scan.state == "verify" then return 50 + math.floor(49 * scan.index / scan.total), true end
    if scan.state == "save" then return 90, false end
    return math.floor(30 * scan.grouped / scan.total) + math.floor(60 * scan.done / math.max(1, scan.items)), false
end

local function OnUpdate(_, elapsed)
    local s = scan
    if not s then return end
    if AtAuctionHouse(s) then
        local previousSecond = math.floor(s.waited)
        if s.state == "wait" then s.waited = s.waited + elapsed end
        if s.state == "wait" and math.floor(s.waited) == previousSecond then return end
        local valid = ScanContextValid()
        if scan ~= s then return end
        if not valid then return Finish("auction house scan stopped: the market changed or closed.") end
        if s.state ~= "wait" then
            Read()
        elseif s.waited > TIMEOUT then
            ns.db.auctionAsked = s.askedBefore   -- no answer: that request did not count
            Finish("the auction house did not answer. A full scan works only every 15 minutes or so; try again later.")
        end
    elseif not s.staged then
        s.more = Budget(WORK_MS)
        local ok, err = coroutine.resume(s.worker)
        if scan ~= s then return end
        if not ok then
            Finish(Failed(err))
            if geterrorhandler then pcall(geterrorhandler(), err) end
            return
        end
    elseif not ns.InventoryBusy() then   -- (new prices change what is sold: never in the middle of a pack or a sort)
        Commit(s)
    end
    if scan == s and UpdateButton then UpdateButton() end
end

local function SafeUpdate(frame, elapsed)
    local s = scan
    local ok, err = pcall(OnUpdate, frame, elapsed)
    if not ok then
        if scan == s and s then Finish(Failed(err)) end
        if geterrorhandler then pcall(geterrorhandler(), err) end
    end
end

local function OnEvent(_, event)
    if event == "REPLICATE_ITEM_LIST_UPDATE" and scan then
        local s = scan
        -- only the first answer starts the read. The game fires this event again for every item it
        -- fetches while the auctions are read: no new answer, so a later one proves nothing (the second
        -- read compares every auction with the first, which is what shows a real change)
        if s.state ~= "wait" then return end
        events:UnregisterEvent("REPLICATE_ITEM_LIST_UPDATE")
        local valid = ScanContextValid()
        if scan ~= s then return end
        if not valid then return Finish("auction house scan stopped: the market changed or closed.") end
        if not (C_AuctionHouse and C_AuctionHouse.GetNumReplicateItems and C_AuctionHouse.GetReplicateItemInfo) then
            return Finish("auction house scan stopped: results are unavailable.")
        end
        local ok, total = pcall(C_AuctionHouse.GetNumReplicateItems)
        if scan ~= s then return end
        if not ok or type(total) ~= "number" or total <= 0 or total == math.huge or total % 1 ~= 0 then
            return Finish("auction house scan stopped: the results were empty or unavailable.")
        end
        s.state, s.index, s.since = "read", 0, GetTime()
        s.total = total
    elseif event == "AUCTION_HOUSE_CLOSED" and scan and AtAuctionHouse(scan) then
        Finish("auction house scan stopped: the auction house was closed.")
    end
end

events:SetScript("OnEvent", function(frame, event)
    local s = scan
    local ok, err = pcall(OnEvent, frame, event)
    if not ok then
        if scan == s and s then Finish(Failed(err)) end
        if geterrorhandler then pcall(geterrorhandler(), err) end
    end
end)
pcall(events.RegisterEvent, events, "AUCTION_HOUSE_CLOSED")

-- check: read the auctions the game already holds (from an earlier scan), the same way and to the same
-- end, but ask the server for nothing and save nothing: whether a scan could save them, at once instead
-- of after the next 15 minutes (owner, 0.1.417)
function ns.ScanAuctions(check)
    if scan then return end
    if not check and ns.ScanWait() > 0 then
        ns.Print("the server limit is still active.")
        return
    end
    if not (C_AuctionHouse and C_AuctionHouse.ReplicateItems) then
        ns.Print("this client can't read the whole auction house.")
        return
    end
    if not (_G.AuctionHouseFrame and _G.AuctionHouseFrame:IsShown()) then
        ns.Print("open the auction house first.")
        return
    end
    local market, which = Market()
    if not market then
        ns.Print("the auction house's market could not be identified.")
        return
    end
    scan = { state = "wait", waited = 0, auctions = 0, items = 0, done = 0, grouped = 0, ids = {}, counts = {}, buyouts = {}, names = {},
        which = which, market = market, day = Today(), check = check and true or nil }
    if check then
        local ok, total = pcall(C_AuctionHouse.GetNumReplicateItems)
        if not ok or type(total) ~= "number" or total <= 0 or total == math.huge or total % 1 ~= 0 then
            return Finish("auction house check: the game holds no auctions right now; a scan gets them.")
        end
        scan.state, scan.index, scan.total, scan.since = "read", 0, total, GetTime()
        driver:SetScript("OnUpdate", SafeUpdate)
        if UpdateButton then UpdateButton() end
        return
    end
    -- remembered at once (and saved): the wait counts even if you close the window or reload
    scan.askedBefore, ns.db.auctionAsked = ns.db.auctionAsked, time()
    events:RegisterEvent("REPLICATE_ITEM_LIST_UPDATE")
    local s = scan
    driver:SetScript("OnUpdate", SafeUpdate)
    local ok, err = pcall(C_AuctionHouse.ReplicateItems)
    if scan ~= s then return end
    if not ok then
        ns.db.auctionAsked = s.askedBefore
        Finish("auction house scan could not start.")
        if geterrorhandler then geterrorhandler()(err) end
        return
    end
    if UpdateButton then UpdateButton() end
end

-- seconds until the server answers a full scan again, 0 when it would now
function ns.ScanWait()
    local asked = ns.db and ns.db.auctionAsked
    return asked and math.max(0, WAIT - (time() - asked)) or 0
end

---------------------------------------------------------------------------
-- The window beside the auction house: the scan in its head (what is for sale and the post: AuctionSell.lua)
---------------------------------------------------------------------------

local window, countdown = nil, 0

local function Ago(t)
    local s = time() - t
    if s < 3600 then return math.max(1, math.floor(s / 60)) .. " min ago" end
    if s < 86400 then return math.floor(s / 3600) .. " h ago" end
    return math.floor(s / 86400) .. " days ago"
end

-- what the button says (the progress is beside it, ns.ScanHead)
function ns.ScanText()
    if not scan then
        local left = ns.ScanWait()
        return left > 0 and ("Server limit: " .. math.ceil(left / 60) .. " min") or "Scan Prices"
    end
    return "Scanning..."
end

-- the Scan Prices button: only when Bag Buddy runs the bags (its own scan only, no other AH addon's:
-- docs/vision.md); selling needs the prices
function ns.ScanWanted()
    return ns.AuctionOn()
end

-- the window's head: the scan in a few words (two short lines at most); all of it is the button's tooltip
function ns.ScanHead()
    if scan then
        local pct, here = ns.ScanProgress()
        if not pct then return "Waiting for the auctions: " .. math.floor(scan.waited) .. " s. Stay here." end
        return here and ("Reading the auctions: " .. pct .. "%. Stay here.") or ("Read: you can leave. Prices: " .. pct .. "%.")
    end
    local last = ns.LastAuctionScan()
    return last and ("Prices from " .. Ago(last) .. ".") or "No prices yet: scan once."
end

-- what is going on with the scan, and whether you still have to stand there. (The auction house gives no progress while
-- it sends the auctions, the long part: only the seconds)
function ns.ScanStatus()
    if scan then
        local pct, here = ns.ScanProgress()
        if not pct then
            return "Waiting for the auction house: " .. math.floor(scan.waited) .. " s. Keep it open until the auctions are read."
        elseif here then
            return "Reading the auctions: " .. pct .. "%. Keep the auction house open until they are read."
        end
        return "Auctions read: you can leave. Working out the prices: " .. pct .. "%."
    end
    local last = ns.LastAuctionScan()
    local text = last and ("Last scan: " .. Ago(last) .. ".")
        or "Not scanned yet: scan once so Bag Buddy knows what your items sell for here."
    if ns.ScanWait() > 0 then text = text .. " The server allows one full scan every 15 minutes." end
    return text
end

local drawn   -- (asked every frame of a scan, written only when it says something else)
UpdateButton = function()
    if not window then return end
    local text, head, enabled = ns.ScanText(), ns.ScanHead(), not scan and ns.ScanWait() == 0
    local state = text .. head .. tostring(enabled)
    if state == drawn then return end
    drawn = state
    window.tool:SetText(text)
    window.tool:SetEnabled(enabled)
    window.head:SetText(head)
end

local function ScheduleCountdown()
    countdown = countdown + 1
    local generation = countdown
    local function Tick()
        if generation ~= countdown or not window or not window:IsShown() then return end
        UpdateButton()
        local left = ns.ScanWait()
        if left > 0 then C_Timer.After(math.min(left, 60), Tick) end
    end
    Tick()
end

local function Open()
    UpdateButton()
    window:Refresh()
    if window:Place() then window:Show(); ScheduleCountdown() end
end

local function Setup()
    local ah = _G.AuctionHouseFrame
    if not ah or not ah:IsShown() or not ns.ScanWanted() then return end
    if window then return Open() end
    window = ns.UI.Companion("BagBuddyAuctionWindow", "Bag Buddy - Auction", ns.UI.AUCTION_W, ns.UI.SIDE_H, ah, function(aside)
        countdown = countdown + 1
        -- (a scan you started goes on while the window makes room for one of the game's, and once the auctions are read)
        if scan and not aside and AtAuctionHouse(scan) then Finish("auction house scan stopped.") end
    end)
    window.onRoom = Setup
    ns.AuctionPage(window, function() ns.ScanAuctions(); ScheduleCountdown() end)
    if window.tool.SetMotionScriptsWhileDisabled then window.tool:SetMotionScriptsWhileDisabled(true) end
    ns.UI.Tooltip(window.tool, function(tip)
        tip:SetText("Scan Prices")
        tip:AddLine("Reads every auction, so Bag Buddy knows what your items sell for here. You can leave once they are read.", 1, 1, 1, true)
        tip:AddLine(ns.ScanStatus(), 1, 0.82, 0, true)
    end)
    Open()
end

ns.On("settings", function()
    if UpdateButton then UpdateButton() end
    if window and window:IsShown() and window.Refresh then window:Refresh() end   -- (the lines beside Settings)
    -- (switched off: the window goes at once; switched on at the auction house: it comes)
    if window and window:IsShown() and not ns.ScanWanted() then window:Hide() end
    if ns.ScanWanted() and _G.AuctionHouseFrame and _G.AuctionHouseFrame:IsShown() and not (window and window:IsShown()) then Setup() end
end)

local setup = CreateFrame("Frame")
setup:RegisterEvent("ADDON_LOADED")
pcall(setup.RegisterEvent, setup, "AUCTION_HOUSE_SHOW")
setup:SetScript("OnEvent", function(_, event, name)
    if event == "AUCTION_HOUSE_SHOW" or name == "Blizzard_AuctionHouseUI" then Setup() end
end)
