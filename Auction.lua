--[[
Bag Buddy - auction house prices. A Scan button on the game's auction house reads every auction at
once (C_AuctionHouse.ReplicateItems), boils each item down to one price for the day (the cheap end of
what is listed, without outliers) and keeps 14 days of them. ns.AHPrice(itemID) is the price to
expect when you sell: recent days count more, one odd day is ignored, a steady trend is followed
halfway to tomorrow. Rules.lua uses it to choose between a vendor and the auction house; item
tooltips show it as "Auction" (and "Vendor") lines of their own, Shift for the stack. Buying and selling stay the game's.
]]

local ADDON, ns = ...

local KEEP_DAYS = 14
local HALF_LIFE = 3       -- days: a day this old counts half
local MIN_LISTINGS = 3    -- fewer auctions seen in all: no price
local READ_BATCH = 1000   -- auctions read per frame
local SUM_BATCH = 300     -- items priced per frame
local TIMEOUT = 180       -- seconds to wait for the auction house's answer
local WAIT = 15 * 60      -- the server answers a full scan only this often

local function Today()
    return math.floor((GetServerTime and GetServerTime() or time()) / 86400)
end

---------------------------------------------------------------------------
-- The math (pure)
---------------------------------------------------------------------------

-- One scan, one item: list = { { unit, count }, ... } -> the day's price, and how many auctions.
-- A few auctions under a quarter of the median are left out (a 1c troll, a typo); a whole crowd of
-- them (3 or more, a tenth of what is listed) is the real market and the high ones are the joke: then
-- the quarter is of their median. Of what is left the cheapest
-- 15% of what is listed (up to 30% while prices don't jump 20%), weighted by count, without those
-- 1.5 standard deviations off.
function ns.ScanPrice(list)
    local seen = #list
    if seen == 0 then return nil end
    table.sort(list, function(a, b) return a[1] < b[1] end)
    local total = 0
    for _, l in ipairs(list) do total = total + l[2] end
    if total <= 0 then return nil end
    -- the price half of what is in the set is listed at or under
    local function Median(set, quantity)
        local sum = 0
        for _, l in ipairs(set) do
            sum = sum + l[2]
            if sum > quantity / 2 then return l[1] end
        end
        return set[#set][1]
    end
    local floor = Median(list, total) / 4
    local below, belowTotal = {}, 0
    for _, l in ipairs(list) do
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
        if l[1] >= floor then
            table.insert(sane, l)
            total = total + l[2]
        end
    end
    local taken, prev = {}, nil
    cum = 0
    for i, l in ipairs(sane) do
        if i > 1 then
            if cum >= total * 0.30 then break end
            if cum >= total * 0.15 and l[1] > prev * 1.2 then break end
        end
        table.insert(taken, l)
        cum, prev = cum + l[2], l[1]
    end
    local function Mean(set)
        local s, n = 0, 0
        for _, l in ipairs(set) do s, n = s + l[1] * l[2], n + l[2] end
        return s / n
    end
    local mean = Mean(taken)
    local var, n = 0, 0
    for _, l in ipairs(taken) do var, n = var + l[2] * (l[1] - mean) ^ 2, n + l[2] end
    local std = math.sqrt(var / n)
    if std > 0 then
        local kept = {}
        for _, l in ipairs(taken) do
            if math.abs(l[1] - mean) <= 1.5 * std then table.insert(kept, l) end
        end
        if #kept > 0 then mean = Mean(kept) end
    end
    return math.floor(mean + 0.5), seen
end

-- The price to expect, from the days kept: days = { [day] = { price, auctions } }.
function ns.EstimatePrice(days, today)
    local pts, seen = {}, 0
    for day, rec in pairs(days) do
        local age = today - day
        if age >= 0 and age < KEEP_DAYS and (rec[1] or 0) > 0 then
            table.insert(pts, { t = -age, p = rec[1], w = 0.5 ^ (age / HALF_LIFE) })
            seen = seen + (rec[2] or 1)
        end
    end
    if #pts == 0 or seen < MIN_LISTINGS then return nil end
    -- the weighted median: a level one odd day can't move
    table.sort(pts, function(a, b) return a.p < b.p end)
    local sum = 0
    for _, q in ipairs(pts) do sum = sum + q.w end
    local acc, median = 0, pts[#pts].p
    for _, q in ipairs(pts) do
        acc = acc + q.w
        if acc >= sum / 2 then
            median = q.p
            break
        end
    end
    -- days far from it are left out; the rest, recent ones counting more
    local kept, sw, sp = {}, 0, 0
    for _, q in ipairs(pts) do
        if q.p >= median / 2 and q.p <= median * 2 then
            table.insert(kept, q)
            sw, sp = sw + q.w, sp + q.w * q.p
        end
    end
    local level = sp / sw
    if #kept < 3 then return math.floor(level + 0.5) end
    -- a steady trend (weighted least squares over the days), followed halfway to tomorrow
    local mt = 0
    for _, q in ipairs(kept) do mt = mt + q.w * q.t end
    mt = mt / sw
    local cov, var = 0, 0
    for _, q in ipairs(kept) do
        cov = cov + q.w * (q.t - mt) * (q.p - level)
        var = var + q.w * (q.t - mt) ^ 2
    end
    if var <= 0 then return math.floor(level + 0.5) end
    local tomorrow = level + cov / var * (1 - mt)
    local forecast = math.max(kept[1].p, math.min(kept[#kept].p, (level + tomorrow) / 2))
    return math.floor(forecast + 0.5)
end

---------------------------------------------------------------------------
-- What is kept: BagBuddyDB.auction[faction] = { last = time, items = { [itemID] = days } }
---------------------------------------------------------------------------

-- (owner, 0.1.313: Bag Buddy does not use the goblins' auction houses) a scan at a neutral one is
-- kept apart, under "Neutral", and never priced from. Stranglethorn (Booty Bay), Tanaris
-- (Gadgetzan), Winterspring (Everlook)
local NEUTRAL_ZONES = { [1434] = true, [1446] = true, [1452] = true }

local function AtNeutral()
    local id = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    for _ = 1, 4 do
        if not id then return false end
        if NEUTRAL_ZONES[id] then return true end
        local info = C_Map.GetMapInfo and C_Map.GetMapInfo(id)
        id = info and info.parentMapID
    end
    return false
end

-- (owner, 0.1.338) every character of a faction on the same ruleset sees the same auction house:
-- the scans are kept per faction and ruleset ("Horde PvE"), for all your characters there. Forever
-- gives an empty realm name, so the ruleset is the realm's name when there is one, else the game
-- mode's record id (not verified in game: /bab debug shows what the game says)
function ns.Ruleset()
    local realm = GetRealmName and GetRealmName()
    if type(realm) == "string" and realm ~= "" then return realm end
    local id = C_GameRules and C_GameRules.GetCurrentGameModeRecordID and C_GameRules.GetCurrentGameModeRecordID()
    if type(id) == "number" then return "mode " .. id end
    return "realm"
end

function ns.AuctionKey(which)
    local faction = which or (UnitFactionGroup and UnitFactionGroup("player")) or "Neutral"
    return faction .. " " .. ns.Ruleset()
end

local function Store(which)
    local db = ns.db
    if not db then return nil end
    db.auction = db.auction or {}
    local key = ns.AuctionKey(which)
    if not db.auction[key] then
        -- (the scans kept per faction alone before 0.1.338 belong to this ruleset: taken over once)
        local faction = which or (UnitFactionGroup and UnitFactionGroup("player")) or "Neutral"
        db.auction[key] = db.auction[faction] or { items = {} }
        db.auction[faction] = nil
    end
    return db.auction[key]
end

local cache = {}

-- the price to expect for one of this item at the auction house, or nil
-- joke listings (owner: a quest book offered from 1 copper to 1000 gold): a quest item no vendor
-- buys, asked for under a silver, has no market. Real goods of that kind (coins, scourgestones) go
-- for more
local QUEST_CLASS, JOKE_BELOW = 12, 100

local function Joke(itemID, price)
    if not (price < JOKE_BELOW and C_Item and C_Item.GetItemInfo) then return false end
    local sells, class = select(11, C_Item.GetItemInfo(itemID))
    return sells == 0 and class == QUEST_CLASS
end

function ns.AHPrice(itemID)
    if not itemID then return nil end
    local v = cache[itemID]
    if v == nil then
        local store = Store()
        local days = store and store.items[itemID]
        v = days and ns.EstimatePrice(days, Today()) or false
        cache[itemID] = v
    end
    if v and Joke(itemID, v) then return nil end
    -- never more than a vendor sells it for: nobody pays more, whatever is asked at the auction house
    local sold = v and ns.db.vendorSold and ns.db.vendorSold[itemID]
    if sold and v > sold then return sold end
    return v or nil
end

-- (pure; owner, 0.1.313, 0.1.321) how the price now compares with the usual one: ratio, usual,
-- source. With a scan today: it over the weighted median of the days before ("today"); else the
-- estimate (the trend followed) over the weighted median of all days ("trend"). 3 days at least
function ns.PriceMood(days, today)
    local now = days[today]
    local fresh = now and (now[1] or 0) > 0
    local pts, sum = {}, 0
    for day, rec in pairs(days) do
        local age = today - day
        if (fresh and age > 0 or not fresh and age >= 0) and age < KEEP_DAYS and (rec[1] or 0) > 0 then
            local w = 0.5 ^ (age / HALF_LIFE)
            table.insert(pts, { p = rec[1], w = w })
            sum = sum + w
        end
    end
    if #pts < 3 then return nil end
    table.sort(pts, function(a, b) return a.p < b.p end)
    local acc, usual = 0, pts[#pts].p
    for _, q in ipairs(pts) do
        acc = acc + q.w
        if acc >= sum / 2 then usual = q.p break end
    end
    if fresh then return now[1] / usual, usual, "today" end
    local estimate = ns.EstimatePrice(days, today)
    if not estimate then return nil end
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
        if days then ratio, base, source = ns.PriceMood(days, today) end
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

local function Save(prices, counts)
    local store = Store(AtNeutral() and "Neutral" or nil)
    local today = Today()
    for itemID, price in pairs(prices) do
        local days = store.items[itemID] or {}
        days[today] = { price, counts[itemID] }   -- a later scan the same day replaces it
        store.items[itemID] = days
    end
    -- forget what is older than two weeks
    for itemID, days in pairs(store.items) do
        local any = false
        for day in pairs(days) do
            if today - day >= KEEP_DAYS then days[day] = nil else any = true end
        end
        if not any then store.items[itemID] = nil end
    end
    store.last = time()
    wipe(cache)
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

local scan
local driver = CreateFrame("Frame")
local events = CreateFrame("Frame")
local UpdateButton

local function Finish(message)
    driver:SetScript("OnUpdate", nil)
    events:UnregisterEvent("REPLICATE_ITEM_LIST_UPDATE")
    scan = nil
    if message then ns.Print(message) end
    if UpdateButton then UpdateButton() end
end

-- prices per frame, then save
local function Summarize()
    local n = 0
    while n < SUM_BATCH do
        local itemID, list = next(scan.byItem)
        if not itemID then
            Save(scan.prices, scan.counts)
            local items = 0
            for _ in pairs(scan.prices) do items = items + 1 end
            Finish(string.format("auction house scanned: %d auctions, %d items.", scan.auctions, items))
            ns.Fire("rulesChanged")
            return
        end
        scan.byItem[itemID] = nil
        scan.done = scan.done + 1
        local price, count = ns.ScanPrice(list)
        if price then
            scan.prices[itemID], scan.counts[itemID] = price, count
        end
        n = n + 1
    end
end

-- the auctions, a batch per frame (the index may start at 0 or 1: both ends are read, gaps skipped)
local function Read()
    local api = C_AuctionHouse
    local last = math.min(scan.index + READ_BATCH - 1, scan.total)
    for i = scan.index, last do
        local ok, _, _, count, _, _, _, _, _, _, buyout, _, _, _, _, _, _, itemID = pcall(api.GetReplicateItemInfo, i)
        if ok and itemID and (count or 0) > 0 and (buyout or 0) > 0 then
            local list = scan.byItem[itemID]
            if not list then
                list = {}
                scan.byItem[itemID] = list
            end
            table.insert(list, { buyout / count, count })
            scan.auctions = scan.auctions + 1
        end
    end
    scan.index = last + 1
    if scan.index > scan.total then
        scan.state, scan.items, scan.done = "sum", 0, 0
        for _ in pairs(scan.byItem) do scan.items = scan.items + 1 end
    end
end

-- how far the scan is, in percent (reading the auctions 90, pricing the items 10); nil while
-- waiting for the auction house or not scanning
function ns.ScanProgress()
    if not scan or scan.state == "wait" then return nil end
    if scan.state == "read" then return math.floor(90 * scan.index / (scan.total + 1)) end
    return 90 + math.floor(10 * scan.done / math.max(1, scan.items))
end

local function OnUpdate(_, elapsed)
    if not scan then return end
    if scan.state == "wait" then
        scan.waited = scan.waited + elapsed
        if scan.waited > TIMEOUT then
            ns.db.auctionAsked = scan.askedBefore   -- no answer: that request did not count
            Finish("the auction house did not answer. A full scan works only every 15 minutes or so; try again later.")
        end
    elseif scan.state == "read" then
        Read()
    else
        Summarize()
    end
    if UpdateButton then UpdateButton() end
end

events:SetScript("OnEvent", function(_, event)
    if event == "REPLICATE_ITEM_LIST_UPDATE" and scan and scan.state == "wait" then
        events:UnregisterEvent("REPLICATE_ITEM_LIST_UPDATE")
        scan.state, scan.index = "read", 0
        scan.total = C_AuctionHouse.GetNumReplicateItems() or 0
    elseif event == "AUCTION_HOUSE_CLOSED" and scan and scan.state ~= "sum" then
        Finish("auction house scan stopped: the auction house was closed.")
    end
end)
pcall(events.RegisterEvent, events, "AUCTION_HOUSE_CLOSED")

function ns.ScanAuctions()
    if scan then return end
    if not (C_AuctionHouse and C_AuctionHouse.ReplicateItems) then
        ns.Print("this client can't read the whole auction house.")
        return
    end
    if not (_G.AuctionHouseFrame and _G.AuctionHouseFrame:IsShown()) then
        ns.Print("open the auction house first.")
        return
    end
    scan = { state = "wait", waited = 0, auctions = 0, byItem = {}, prices = {}, counts = {} }
    -- remembered at once (and saved): the wait counts even if you close the window or reload
    scan.askedBefore, ns.db.auctionAsked = ns.db.auctionAsked, time()
    events:RegisterEvent("REPLICATE_ITEM_LIST_UPDATE")
    driver:SetScript("OnUpdate", OnUpdate)
    C_AuctionHouse.ReplicateItems()
    if UpdateButton then UpdateButton() end
end

function ns.IsScanningAuctions() return scan ~= nil end

-- seconds until the server answers a full scan again, 0 when it would now
function ns.ScanWait()
    local asked = ns.db and ns.db.auctionAsked
    return asked and math.max(0, WAIT - (time() - asked)) or 0
end

---------------------------------------------------------------------------
-- The button: the auction house's bottom bar, right of your money
---------------------------------------------------------------------------

local button

local function Ago(t)
    local s = time() - t
    if s < 3600 then return math.max(1, math.floor(s / 60)) .. " min ago" end
    if s < 86400 then return math.floor(s / 3600) .. " h ago" end
    return math.floor(s / 86400) .. " days ago"
end

-- what the button says: the auction house gives no progress while it sends the auctions (the long
-- part), so that says "Waiting for data" with the seconds; reading them counts percent (quickly)
function ns.ScanText()
    if not scan then
        local left = ns.ScanWait()
        return left > 0 and ("Server limit: " .. math.ceil(left / 60) .. " min") or "Scan Prices"
    end
    local pct = ns.ScanProgress()
    if pct then return "Scanning: " .. pct .. "%" end
    return "Waiting for data: " .. math.floor(scan.waited) .. " s"
end

-- the Scan Prices button: only when Bag Buddy runs the bags (its own scan only, no other AH addon's:
-- docs/vision.md); selling needs the prices
function ns.ScanWanted()
    return ns.Full()
end

UpdateButton = function()
    if not button then return end
    button:SetShown(scan ~= nil or ns.ScanWanted())
    button:SetText(ns.ScanText())
    button:SetEnabled(not scan and ns.ScanWait() == 0)
    -- closing the auction house stops the scan (when the prices are from: the button's tooltip)
    button.note:SetText(scan and "Scan in progress: keep the auction house open." or "")
end

local function Setup()
    local ah = _G.AuctionHouseFrame
    if button then return UpdateButton() end
    if not ah or not ns.ScanWanted() then return end
    button = CreateFrame("Button", "BagBuddyScanButton", ah, "UIPanelButtonTemplate")
    button:SetSize(140, 22)
    button:SetFrameLevel(ah:GetFrameLevel() + 20)   -- the bottom bar's art must not cover it or its note
    if ah.MoneyFrameBorder then
        button:SetPoint("LEFT", ah.MoneyFrameBorder, "RIGHT", 12, 0)
    else
        button:SetPoint("BOTTOMLEFT", ah, "BOTTOMLEFT", 180, 4)
    end
    -- its own frame above the window's border (level 500) and title bar (510), which hid it
    local top = CreateFrame("Frame", nil, ah)
    top:SetAllPoints()
    top:SetFrameLevel(ah:GetFrameLevel() + 600)
    button.note = top:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    -- in the title bar, left of the close X (the bottom bar has no room for it)
    if ah.CloseButton then
        button.note:SetPoint("RIGHT", ah.CloseButton, "LEFT", -8, 0)
    else
        button.note:SetPoint("TOPRIGHT", ah, "TOPRIGHT", -34, -5)
    end
    button:SetScript("OnClick", ns.ScanAuctions)
    if button.SetMotionScriptsWhileDisabled then button:SetMotionScriptsWhileDisabled(true) end
    -- the minutes count down while the auction house is open
    local since = 0
    button:SetScript("OnUpdate", function(_, elapsed)
        since = since + (elapsed or 0)
        if since >= 1 then
            since = 0
            UpdateButton()
        end
    end)
    button:HookScript("OnShow", function() UpdateButton() end)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Scan Prices")
        GameTooltip:AddLine("Reads every auction, so Bag Buddy knows what your items sell for here.", 1, 1, 1, true)
        local last = ns.LastAuctionScan()
        GameTooltip:AddLine(last and ("Last scan: " .. Ago(last) .. ".") or "Not scanned yet.", 0.7, 0.7, 0.7, true)
        if ns.ScanWait() > 0 then
            GameTooltip:AddLine("The server allows a full scan only every 15 minutes.", 1, 0.82, 0, true)
        end
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    UpdateButton()
end

ns.On("settings", function() if UpdateButton then UpdateButton() end end)

local setup = CreateFrame("Frame")
setup:RegisterEvent("ADDON_LOADED")
pcall(setup.RegisterEvent, setup, "AUCTION_HOUSE_SHOW")
setup:SetScript("OnEvent", function(_, event, name)
    if event == "AUCTION_HOUSE_SHOW" or name == "Blizzard_AuctionHouseUI" then Setup() end
end)
