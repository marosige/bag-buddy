--[[
Bag Buddy - selling at the auction house. The prices (pure): from the days kept by the scans, what an auction is worth,
what to list it for, and whether it pays to wait. The posting itself is the player's click: the game asks one click for
every auction, so the window offers the next item with its price filled in and posts it when you press the button.
Nothing is posted, cancelled or bought by itself.
]]

local ADDON, ns = ...

local HALF_LIFE = 3           -- days (as the scans' own estimate)
local CUT = 0.05              -- what the auction house keeps
-- (owner, 2026-12-27) "Best price lately": this far over the average, no day of the last BEST_DAYS better than by
-- BEST_NEAR, and at least BEST_SEEN days seen, today one of them
local BEST_OVER, BEST_NEAR, BEST_DAYS, BEST_SEEN = 0.10, 0.02, 14, 3
local VENDOR_REACH = 0.6    -- the chart draws what a vendor pays when it is no further off the rest than this part of its span
local CAP_OVER_TODAY = 1.10   -- over today's cheap end only as far as the average says, and at most a tenth
local CAP_OVER_USUAL = 1.50
local WAIT_GAP, WAIT_DONE, WAIT_MAX = 0.12, 0.05, 7   -- a price this far under the usual one is worth waiting for, until it is this close, days at most

-- (owner, 2026-12-27: "make these simpler, the difference of the first two does not come through") a short line or two each
ns.AH_PRICE_MODES = {
    { key = "smart", label = "Recommended price", about = "Now above average: 1 copper under.\nNow below average: near the average.\nA few cheap ones are passed over." },
    { key = "cheapest", label = "Just under the cheapest", short = "Under cheapest", about = "1 copper under the cheapest now." },
    { key = "now", label = "Cheap average now", about = "What the cheap ones ask today.\nNo scan today: the average." },
    { key = "auto", label = "Weighted average", about = "The average of your scans.\nRecent days count more than older ones." },
    { key = "plus5", label = "Weighted average +5%", about = "The average and 5%." },
    { key = "plus10", label = "Weighted average +10%", about = "The average and 10%." },
    { key = "plus25", label = "Weighted average +25%", about = "The average and 25%." },
}

local function Mode(key)
    for _, m in ipairs(ns.AH_PRICE_MODES) do if m.key == key then return m end end
    return ns.AH_PRICE_MODES[1]
end

local function Round(n) return math.floor(n + 0.5) end

-- (pure) what the days kept say of one item. days = { [day] = { unit price, auctions } }, today = the day number,
-- accept(price) = a price that counts (nil: all), vendor = what a vendor pays for one (the lowest you will list under)
-- -> { usual, now, smart, wait = days or 0, waitPrice, why = { lines }, days = how many days count } or nil
function ns.PriceAdvice(days, today, accept, vendor)
    if not days then return nil end
    local estimate = ns.EstimatePrice(days, today, accept)
    if not estimate then return nil end
    local prices, before, now = {}, {}, nil
    local counted = 0
    for day, rec in pairs(days) do
        local age = today - day
        if age >= 0 and (rec[1] or 0) > 0 and (not accept or accept(rec[1])) then
            counted = counted + 1
            local w = 0.5 ^ (age / HALF_LIFE)
            if age == 0 then now = rec[1] end
            table.insert(prices, { p = rec[1], w = w, t = -age })
            if age > 0 then table.insert(before, { p = rec[1], w = w, t = -age }) end
        end
    end
    -- (owner, 2026-12-27) a true weighted average, today in it, not a median (one day alone decided that): days under
    -- half or over double the usual level are left out, the rest count by how recent they are
    local function Average(list)
        local level, sum, weight = ns.UsualLevel(list), 0, 0
        for _, q in ipairs(list) do
            if not ns.OddPrice(q.p, level) then sum, weight = sum + q.p * q.w, weight + q.w end
        end
        return weight > 0 and Round(sum / weight) or level
    end
    local usual = Average(prices) or estimate
    local past = Average(before) or usual   -- (without today: what today's price is measured against)
    local level = ns.UsualLevel(prices)
    local out = { usual = usual, estimate = estimate, now = now, days = counted, level = level, why = {} }

    -- the recommended price: the estimate, at most a tenth over what today's cheap end asks and never under what a vendor pays after
    -- the cut. (owner, 2026-12-25: with 10 000 for sale it listed over the cheapest thousands: a scan keeps how many
    -- auctions stood near its price, not how many there are, so no supply is read into it)
    local smart, why = estimate, out.why
    if now and smart > now * CAP_OVER_TODAY then
        smart = now * CAP_OVER_TODAY
        table.insert(why, "Today's price is much lower: held near it.")
    elseif now and smart > now then
        table.insert(why, "The average is over today's price: it may come back to it.")
    end
    if smart > usual * CAP_OVER_USUAL then smart = usual * CAP_OVER_USUAL end
    if vendor and vendor > 0 then
        local floor = vendor / (1 - CUT)
        if smart < floor then
            smart = floor
            table.insert(why, "A vendor pays about as much: not listed under it.")
        end
    end
    out.smart = Round(smart)
    out.calc = {}   -- (what moved the price, before the advice to wait adds its own lines)
    for i, line in ipairs(why) do out.calc[i] = line end

    -- whether to wait: today's cheap end well under the usual one is likely to come back; half the gap closes in a half-life
    out.wait, out.waitPrice = 0, nil
    if now and counted >= 3 and past > 0 then
        local gap = (past - now) / past
        if gap >= WAIT_GAP then
            local d = math.ceil(HALF_LIFE * math.log(gap / WAIT_DONE) / math.log(2))
            out.wait = math.max(1, math.min(WAIT_MAX, d))
            out.waitPrice = Round(past * (1 - WAIT_DONE))
            table.insert(why, string.format("Today's price is %.0f%% under the days before.", gap * 100))
        elseif now > 2 * past then
            table.insert(why, "Today's price is far over the days before: not counted.")
        elseif gap <= -WAIT_GAP then
            table.insert(why, string.format("Today's price is %.0f%% over the days before: a good day to sell.", -gap * 100))
        end
    end
    if now and usual > 0 and now >= usual * (1 + BEST_OVER) then
        local seen, better = 1, false
        for _, q in ipairs(before) do
            if -q.t <= BEST_DAYS and not ns.OddPrice(q.p, level) then
                seen = seen + 1
                if q.p > now * (1 + BEST_NEAR) then better = true end
            end
        end
        out.best = seen >= BEST_SEEN and not better or nil
    end
    if counted < 3 then table.insert(why, "Only " .. counted .. " day" .. (counted == 1 and "" or "s") .. " of scans: a rough price.") end
    return out
end

-- (pure; owner, 2026-12-27: "do I not take the price down needlessly, would 1 copper under it not do?") the recommended
-- price with the cheapest auction there is now: at the average or over it, 1 copper under that one; under the average it is
-- not followed down, over double the average it is not believed: then the price from the scans stands (advice.smart).
-- (owner, 2026-12-27: "it looks silly: the last scan and the cheap average are high, and it goes far below") where only a few
-- pieces are cheaper than the cheap average (live.few, ns.FewCheaper) they will be gone soon: that average it is, until
-- yours came back at it
-- (owner, 2026-12-27: "use this knowledge cleverly") where it is not the cheapest anyway, your own auctions move it
-- (advice.own, ns.OwnEvidence): under the price it came back at by a STEP, with a cheaper one there never under that one nor
-- FOLLOW of the average; with none near, a STEP over what it was sold at. At most REACH from the scans' price.
-- -> price, how: "few" | "under" | "own" (the cheapest is yours: the same) | "low" | "high" | "none" (no auction) | nil (not looked up),
--    learned: "failed" | "sold" | nil
local STEP, REACH, FOLLOW, NEAR = 0.05, 0.15, 0.75, 0.02
function ns.RecommendedPrice(advice, live)
    if not live then return advice.smart, nil end
    local own = advice.own or {}
    local function Failed(at) return own.failed ~= nil and at >= own.failed * (1 - NEAR) end
    local few = live.few
    if few and not live.own and few > live.price and few >= advice.usual and few <= advice.usual * 2 and not Failed(few) then
        return few, "few"
    end
    local price, how = advice.smart, not live.price and "none" or live.price < advice.usual and "low"
        or live.price > advice.usual * 2 and "high" or nil
    if not how then
        if live.own then return live.price, "own" end
        return live.price - 1, "under"
    end
    if Failed(price) then
        local least = price * (1 - REACH)
        if how == "low" then least = math.max(live.own and live.price or live.price - 1, advice.usual * FOLLOW) end
        local lower = math.max(own.failed * (1 - STEP), least)
        if lower < price then return Round(lower), how, "failed" end
    elseif how ~= "low" and own.sold and own.sold >= price * (1 - NEAR) then
        local higher = math.min(own.sold * (1 + STEP), price * (1 + REACH))
        if Failed(higher) then higher = math.max(own.sold, own.failed * (1 - STEP)) end
        if higher > price then return Round(higher), how, "sold" end
    end
    return price, how
end

-- (pure) what to list one for: a key of ns.AH_PRICE_MODES; never under what a vendor pays after the cut.
-- live = what was looked up (ns.LivePrice): { price = the cheapest now or nil when there is none, own = it is yours };
-- without one the price from the scans stands in (nothing is posted at it while the answer is awaited: ns.AuctionCanPost)
function ns.ListingPrice(advice, mode, vendor, live)
    if not advice then return nil end
    local price
    if mode == "cheapest" then
        if live and live.price then price = live.own and live.price or live.price - 1
        elseif live then price = advice.estimate
        else price = advice.smart end
    elseif mode == "now" then
        -- (a day far off the others counts in no average, and nothing is listed for it either)
        local fair = advice.now and not (advice.level and ns.OddPrice(advice.now, advice.level))
        price = fair and advice.now or advice.usual
    elseif mode == "plus25" then price = advice.usual * 1.25
    elseif mode == "plus5" then price = advice.usual * 1.05
    elseif mode == "plus10" then price = advice.usual * 1.10
    elseif mode == "auto" then price = advice.usual
    else price = ns.RecommendedPrice(advice, live) end
    price = Round(price)
    if vendor and vendor > 0 then price = math.max(price, math.ceil(vendor / (1 - CUT))) end
    return math.max(1, price)
end

function ns.AdviceFor(itemID, vendor)
    local days, accept = ns.AuctionDays(itemID)
    if not days then return nil end
    local advice = ns.PriceAdvice(days, ns.AuctionToday(), accept, vendor)
    if advice then advice.own = ns.OwnEvidence(ns.OwnAuctions(itemID), time()) end
    return advice
end

-- "Wait 3 days: about 1g 20s" / "Sell now"
function ns.WaitText(advice)
    if not advice then return "No scans of it yet" end
    if (advice.wait or 0) > 0 then
        return "Wait about " .. advice.wait .. (advice.wait == 1 and " day" or " days") .. ": back to " .. ns.Money(advice.waitPrice)
    end
    return advice.best and "Best price lately" or "Sell now"
end

---------------------------------------------------------------------------
-- What there is to post, and the post
---------------------------------------------------------------------------

-- for this visit: choice[guid] = your own tick (nil: the advice decides), sent[guid] = posted already;
-- posting = the one sent, waiting for the game's answer
local choice, sent, posting = {}, {}, nil
local last            -- the post answered last (several equal auctions can still fail after the first)
local together = {}   -- [guid] = the guids of the stacks that stand in one row with it
-- made = the post on its way, whoever made it (ns.NoteAuction, once the game says it is there); ours = the price for one
-- while the call being made is our own
local made, ours = nil, nil

local function PlayerGUID()
    local ok, guid = pcall(UnitGUID, "player")
    return ok and type(guid) == "string" and guid ~= "" and guid or nil
end

function ns.AuctionTick(guid, on)
    for _, g in ipairs(together[guid] or { guid }) do choice[g] = on and true or false end
end

-- a stack of goods the auction house sells by the piece: one post may take it from several stacks
local function Commodity(bag, slot)
    if not (C_AuctionHouse and C_AuctionHouse.GetItemCommodityStatus and ItemLocation) then return false end
    -- (Blizzard's API documentation: Unknown = 0, Item = 1, Commodity = 2; it was read the other way round, so a
    -- stacking item was posted as a single one and refused)
    local kinds = Enum and Enum.ItemCommodityStatus
    local ok, status = pcall(function() return C_AuctionHouse.GetItemCommodityStatus(ItemLocation:CreateFromBagAndSlot(bag, slot)) end)
    return ok and status == (kinds and kinds.Commodity or 2)
end

-- (owner, 2026-12-27: "20, 20 and 15 Heavy Leather: once in the list, as 55", "and two of the same sword too") the
-- stacks of one item (the same link) are one entry, posted by one click: goods as one auction, other things as one each.
-- Skipped when you skipped any of them; ticked as the first, else when you ticked any
local function Together(list)
    local out, first = {}, {}
    for _, e in ipairs(list) do
        local into = e.link
        local head = into and first[into]
        if head then
            table.insert(head.stacks, e)
            head.count = head.count + e.count
        else
            e.stacks = { e }
            if into then first[into] = e end
            table.insert(out, e)
        end
    end
    for _, e in ipairs(out) do
        local guids, yes, no = {}, false, false
        for _, s in ipairs(e.stacks) do
            table.insert(guids, s.guid)
            yes, no = yes or choice[s.guid] == true, no or choice[s.guid] == false
        end
        for _, g in ipairs(guids) do together[g] = guids end
        if no then e.ticked, e.skipped = false, true elseif yes and e.unit then e.ticked = true end
        if e.unit then e.total, e.rank = e.unit * e.count, e.rank / e.stacks[1].own * e.count end
    end
    return out
end

---------------------------------------------------------------------------
-- The cheapest auction now (Recommended, Just under the cheapest): one search for the item looked at, kept a minute
---------------------------------------------------------------------------

local LIVE_KEEP, LIVE_TIMEOUT, LIVE_AGAIN = 60, 5, 10
local live, failed, asking = {}, {}, nil   -- [link] = { price, own, at }; [link] = when a search went unanswered
local typed, typedFrom, typedLast = {}, {}, {}   -- [link] = the price for one you set yourself, for this visit; which value it was picked from; the last one typed by hand

local times = {}   -- [link] = the time you picked for one item, for this visit: 1, 2 or 3 (none: your setting's)

local function CanSearch()
    local ah = C_AuctionHouse
    return ah and ah.SendSearchQuery and ah.GetItemKeyFromItem and ItemLocation and true or false
end

-- does the price of this item still wait for the auction house's answer. Where none comes the recommended price goes by the
-- scans alone; just under the cheapest cannot
local function Awaited(link)
    local mode = Mode(ns.db.ahPriceMode).key
    if mode ~= "smart" and mode ~= "cheapest" or ns.LivePrice(link) then return false end
    if mode == "cheapest" then return true end
    return CanSearch() and not (failed[link] and GetTime() - failed[link] < LIVE_KEEP)
end

-- (owner, 2026-12-27: "so much to go by, and no say in the price") your own price for one; nil takes it back.
-- from = the value of the card it was picked from (typed by hand: nil)
function ns.SetListPrice(link, copper, from)
    if not link then return end
    copper = copper and math.floor(copper) or nil
    if copper and copper < 1 then copper = nil end
    if typed[link] == copper and typedFrom[link] == from then return end
    typed[link], typedFrom[link] = copper, copper and from or nil
    if copper and not from then typedLast[link] = copper end
    ns.Fire("auctionPosted")
end

function ns.TypedPrice(link) return typed[link], typedFrom[link] end

-- (owner, 2026-12-27: "at a higher price I may leave that one up longer, the others not") how long an item is listed for:
-- what you picked on its card, else your setting. key = 1, 2, 3; your setting's own time takes the pick back
function ns.ListTime(link) return link and times[link] or ns.db.ahDuration or 1 end

function ns.SetListTime(link, key)
    if not link then return end
    if key == (ns.db.ahDuration or 1) then key = nil end
    if times[link] == key then return end
    times[link] = key
    ns.Fire("auctionPosted")
end

-- what was found for this item in the last minute, or nil
function ns.LivePrice(link)
    local found = live[link]
    if found and GetTime() - found.at <= LIVE_KEEP then return found end
    return nil
end

-- asks the auction house; "auctionPosted" redraws when the answer is in
function ns.AuctionLookUp(e)
    if asking or not (e and e.link) or (ns.ScanRunning and ns.ScanRunning()) then return false end
    if failed[e.link] and GetTime() - failed[e.link] < LIVE_AGAIN then return false end
    if not CanSearch() then return false end
    local ah = C_AuctionHouse
    local function Failed()
        failed[e.link] = GetTime()
        ns.Fire("auctionPosted")
        C_Timer.After(LIVE_AGAIN + 0.1, function() ns.Fire("auctionPosted") end)   -- (when it may be asked again)
        return false
    end
    if ah.IsThrottledMessageSystemReady and not ah.IsThrottledMessageSystemReady() then
        C_Timer.After(0.5, function() ns.Fire("auctionPosted") end)
        return false
    end
    local location = ItemLocation:CreateFromBagAndSlot(e.bag, e.slot)
    local ok, itemKey = pcall(ah.GetItemKeyFromItem, location)
    if not ok or not itemKey then return Failed() end
    local order = Enum and Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Buyout
    local mine = { link = e.link, itemID = e.itemID, key = itemKey }
    asking = mine
    if not pcall(ah.SendSearchQuery, itemKey, order and { { sortOrder = order, reverseSort = false } } or {}, false) then
        asking = nil
        return Failed()
    end
    C_Timer.After(LIVE_TIMEOUT, function()
        if asking ~= mine then return end
        asking = nil
        failed[mine.link] = GetTime()
        ns.Fire("auctionPosted")
        -- (drawn once more when it may be asked again: nothing else would)
        C_Timer.After(LIVE_AGAIN + 0.1, function() ns.Fire("auctionPosted") end)
    end)
    return true
end

-- the rows of a search, whoever asked: { { unit price, how many, auctions }, ... }, the cheapest price, whether it is yours.
-- A commodity's rows are prices (sellers: at least that many auctions); an item's row is so many equal auctions, each at its
-- buyout
local function Rows(commodity, what)
    local ah, list, price, own = C_AuctionHouse, {}, nil, false
    local count = commodity and ah.GetNumCommoditySearchResults or not commodity and ah.GetNumItemSearchResults
    local get = commodity and ah.GetCommoditySearchResultInfo or not commodity and ah.GetItemSearchResultInfo
    if not (count and get) then return list, nil, false end
    for i = 1, count(what) or 0 do
        local r = get(what, i)
        local each = r and (commodity and r.unitPrice or not commodity and r.buyoutAmount)
        if each then
            local n = math.max(1, r.quantity or 1)
            table.insert(list, { each, n, commodity and math.max(1, r.totalNumberOfOwners or 1) or n })
            if not price or each < price then price, own = each, r.containsOwnerItem and true or false end
        end
    end
    return list, price, own
end

-- (pure; owner, 2026-12-27) the middle price of what is up now: half of the pieces are listed at it or under it
function ns.MedianPrice(list)
    local rows, total = {}, 0
    for _, r in ipairs(list) do
        table.insert(rows, r)
        total = total + r[2]
    end
    table.sort(rows, function(a, b) return a[1] < b[1] end)
    local seen = 0
    for _, r in ipairs(rows) do
        seen = seen + r[2]
        if seen * 2 >= total then return r[1] end
    end
    return nil
end

-- (pure) are only a few cheaper than the cheap average of what is up: at most FEW pieces and FEW_PART of all, with at least
-- FEW_SELLERS auctions near that average -> the average, how many are cheaper; nil: more are, or none
local FEW, FEW_PART, FEW_SELLERS = 20, 0.10, 3
function ns.FewCheaper(list)
    if #list == 0 then return nil end
    local cheap, near = ns.ScanPrice(list)
    if not cheap or (near or 0) < FEW_SELLERS then return nil end
    local under, total = 0, 0
    for _, r in ipairs(list) do
        total = total + r[2]
        if r[1] < cheap then under = under + r[2] end
    end
    if under == 0 or under > FEW or under > total * FEW_PART then return nil end
    return cheap, under
end

local function Found(commodity, what)
    local a, ah = asking, C_AuctionHouse
    local itemID = commodity and what or type(what) == "table" and what.itemID or nil
    local mine = a and (commodity and what == a.itemID or not commodity and (itemID == nil or itemID == a.itemID))
    if mine and not commodity then itemID = a.itemID end
    if not (itemID and ah) then return end
    local key = commodity and itemID or mine and a.key or what
    local list, price, own = Rows(commodity, key)
    -- (kept as today's price, also what you looked up in the game's own window. Not an item's page that is not all of it:
    -- it may be sorted the other way; nor one with a suffix, which is only a part of the item)
    local whole = commodity or (type(key) == "table" and (key.itemSuffix or 0) == 0
        and not (ah.HasFullItemSearchResults and ah.HasFullItemSearchResults(key) == false))
    if whole and #list > 0 then ns.KeepLookedUpPrice(itemID, list) end
    if not mine then return end
    -- (the middle of a part of the auctions, the cheap ones, would only mislead)
    -- (of this very item, also one with a suffix: what it needs is all of its own auctions)
    local full
    if commodity then full = not (ah.HasFullCommoditySearchResults and ah.HasFullCommoditySearchResults(itemID) == false)
    else full = not (ah.HasFullItemSearchResults and ah.HasFullItemSearchResults(key) == false) end
    local median = full and ns.MedianPrice(list) or nil
    local suffixed = not commodity and type(key) == "table" and (key.itemSuffix or 0) ~= 0
    if full and suffixed and #list > 0 then ns.KeepLookedUpPrice(ns.PriceKey(itemID, a.link), list) end
    asking, failed[a.link] = nil, nil
    -- count = how many pieces are up; more = there are others the game did not send with them
    local pieces = 0
    for _, r in ipairs(list) do pieces = pieces + r[2] end
    live[a.link] = { price = price, own = own, median = median, few = (ns.FewCheaper(list)), count = pieces, more = not full, at = GetTime() }
    ns.Fire("auctionPosted")
end

local searches = CreateFrame("Frame")
for _, event in ipairs({ "COMMODITY_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_UPDATED", "AUCTION_HOUSE_CLOSED" }) do
    pcall(searches.RegisterEvent, searches, event)
end
searches:SetScript("OnEvent", function(_, event, what)
    if event == "AUCTION_HOUSE_CLOSED" then live, failed, asking, typed, typedFrom, typedLast, times = {}, {}, nil, {}, {}, {}, {} return end
    Found(event == "COMMODITY_SEARCH_RESULTS_UPDATED", what)
end)

-- what the cheapest auction now did to the price, in a line (nil: not looked up)
function ns.LiveText(e)
    local found = e.live
    if not found then return nil end
    if not found.price then return "No auction of it now: the price from your scans." end
    local money, mode = ns.Money(found.price), Mode(ns.db.ahPriceMode).key
    if mode ~= "smart" and mode ~= "cheapest" then return nil end   -- (the others do not go by it)
    -- (owner, 2026-12-27: "is it really needed?") that a far off one is not followed is said by the price's own tooltip
    local same = found.own and (mode == "cheapest" or select(2, ns.RecommendedPrice(e.advice, found)) == "own")
    if same then return "The cheapest one is yours: the same price." end
    return "The cheapest now: " .. money .. " each."
end

function ns.PriceModeTooltip(radio, mode)
    if type(radio) ~= "table" or not radio.SetTooltip then return end
    radio:SetTooltip(function(tip)
        tip:SetText(mode.label)
        tip:AddLine(mode.about, 1, 1, 1, true)
    end)
end

-- the stacks of your bags decided for the auction house, the most valuable first; the ones no scan has a price for apart.
-- ticked = it goes: your tick, else what is not worth waiting for
function ns.AuctionQueue()
    local list, unpriced = {}, {}
    for _, e in ipairs(ns.EvaluateCarried()) do
        -- (what no scan ever saw is listed at the foot, also when it is for a vendor)
        if e.place == "sell" and (e.sellTo == "ah" or e.neverSeen) then
            local advice = ns.AdviceFor(ns.PriceKey(e.itemID, e.link), e.f.price)
            local found = ns.LivePrice(e.link)
            local pending = Awaited(e.link)
            -- (the cheapest one is at your average or over it: the advice of the morning's scan to wait is out of date)
            -- last = the last answer, also while it is asked again: what is shown stays as it is until the new one is in
            -- (posting waits for it: ns.AuctionCanPost)
            local last = found or live[e.link]
            if advice and last and Mode(ns.db.ahPriceMode).key == "smart" then
                local _, how = ns.RecommendedPrice(advice, last)
                if how == "few" or how == "under" or how == "own" or how == "high" then advice.wait = 0 end
            end
            -- (a value picked on the card stays that value when it moves; gone, your setting's price is back)
            local from = typedFrom[e.link]
            if from and advice then
                local value
                if from == "usual" or from == "now" then value = advice[from]
                elseif last then value = from == "cheapest" and last.price or from == "median" and last.median or nil
                else value = typed[e.link] end
                typed[e.link] = value and Round(value) or nil
                if not value then typedFrom[e.link] = nil end
            end
            -- (no scan price any more: nothing to order or judge it by, so your own price rests too)
            local yours = advice and typed[e.link] or nil
            -- (the old answer prices it only while a new one is on its way: ns.AuctionCanPost goes by the same)
            local base = ns.ListingPrice(advice, ns.db.ahPriceMode, e.f.price, found or pending and last or nil)
            local unit, awaited = yours or base, pending and not last
            if yours then pending = false end   -- (your price waits for no answer)
            local identity = ns.SlotIdentity(e.bag, e.slot)
            if identity and identity.itemID == e.itemID and not sent[identity.guid] then
                local ticked = choice[identity.guid]
                if ticked == nil then ticked = unit ~= nil and (yours ~= nil or (advice.wait or 0) == 0) end
                table.insert(unit and list or unpriced, { bag = e.bag, slot = e.slot, itemID = e.itemID, count = identity.count, link = identity.link,
                    guid = identity.guid, icon = e.icon, quality = e.quality, name = e.f.name, vendor = e.f.price or 0, skipped = choice[identity.guid] == false,
                    unit = unit, total = unit and unit * identity.count, advice = advice, identity = identity,
                    character = ns.CharKey(), ticked = ticked and unit ~= nil,
                    live = last, pending = pending and unit ~= nil,
                    -- base = what your setting lists it for (awaited: not known yet); shown = the last answer
                    seen = not unit and (e.neverSeen and "never" or ns.AuctionSeen(e.itemID, e.link)) or nil, toVendor = e.sellTo ~= "ah",
                    base = base, awaited = awaited, shown = last, here = true,
                    -- (the order goes by the scans: an answer must not move the list under the mouse)
                    own = identity.count, rank = unit and ns.ListingPrice(advice, "smart", e.f.price) * identity.count })
            end
        end
    end
    together = {}
    list, unpriced = Together(list), Together(unpriced)
    table.sort(list, function(a, b)
        if a.rank ~= b.rank then return a.rank > b.rank end
        return a.guid < b.guid
    end)
    return list, unpriced
end

-- may this one be posted right now, and if not, why not (nil: yes)
function ns.AuctionCanPost(e, unit)
    if not (_G.AuctionHouseFrame and _G.AuctionHouseFrame:IsShown()) then return "The auction house is closed." end
    if InCombatLockdown() then return "Not in combat." end
    if posting then return "Waiting for the auction house." end
    if ns.IsDeleting and ns.IsDeleting() then return "Something else is moving your items." end
    if not (C_AuctionHouse and C_AuctionHouse.PostItem) then return "This client cannot post auctions." end
    if e.character ~= ns.CharKey() or e.player and e.player ~= PlayerGUID() then return "Another character." end
    for _, s in ipairs(e.stacks or { e }) do
        if not ns.SameSlot(s.identity, s.bag, s.slot) then return "The stack changed." end
        local current = ns.PlaceOf(s.bag, s.slot)
        if not current or current.itemID ~= e.itemID or current.place ~= "sell" or current.sellTo ~= "ah" then
            return "It is not for the auction house any more."
        end
    end
    if ns.OnProtectingList and select(2, pcall(ns.OnProtectingList, e.itemID, e.link, e.bag, e.slot)) ~= false then
        return "A list of yours keeps it."
    end
    if not ns.CheckedQuestInUse or ns.CheckedQuestInUse(e.bag, e.slot, e.itemID, e.name) ~= false then
        return "A quest may need it."
    end
    if not unit or unit < 1 or unit * e.count > 1e9 * 10000 then return "No price." end
    if Awaited(e.link) and not typed[e.link] then
        return ns.ScanRunning and ns.ScanRunning() and "The scan first: then the cheapest auction is looked up." or "Looking up the cheapest auction."
    end
    if unit ~= (typed[e.link] or ns.ListingPrice(e.advice, ns.db.ahPriceMode, e.vendor, ns.LivePrice(e.link))) then
        return "The price changed: look again."
    end
    return nil
end

-- the game's answer to a post: made or not (it is in the list again)
local function Answered(created)
    local p = posting
    if not p then return end
    posting, last = nil, p
    if not created then
        for _, g in ipairs(p.guids) do sent[g] = nil end
    end
    if ns.Fire then ns.Fire("auctionPosted", created) end
end

-- (a post the game never answers: free again after a while)
local function Forget(seconds)
    local mine, at = posting, posting.at
    C_Timer.After(seconds, function() if posting == mine and mine.at == at then Answered(false) end end)
end

-- the click: posts the stack at the price, the game answers with an event (or not)
function ns.AuctionPost(e, unit, duration)
    local why = ns.AuctionCanPost(e, unit)
    if why then
        if Awaited(e.link) and not typed[e.link] then ns.AuctionLookUp(e) end
        ns.Print(why)
        return false
    end
    local location = ItemLocation and ItemLocation:CreateFromBagAndSlot(e.bag, e.slot)
    if not location or (location.IsValid and not location:IsValid()) then return false end
    duration = duration or ns.ListTime(e.link)
    local commodity = Commodity(e.bag, e.slot)
    local ok, confirm, again
    ours = unit
    if commodity and C_AuctionHouse.PostCommodity then
        ok, confirm = pcall(C_AuctionHouse.PostCommodity, location, duration, e.count, unit)
        again = function() C_AuctionHouse.ConfirmPostCommodity(location, duration, e.count, unit) end
    else
        -- (the buyout is for one, also when the game makes several equal auctions: Blizzard's sell window passes it so)
        ok, confirm = pcall(C_AuctionHouse.PostItem, location, duration, e.count, nil, unit)
        again = function() C_AuctionHouse.ConfirmPostItem(location, duration, e.count, nil, unit) end
    end
    ours = nil
    if not ok then
        ns.Print("the auction could not be posted.")
        if geterrorhandler then geterrorhandler()(confirm) end
        return false
    end
    local guids = {}
    for _, g in ipairs(e.stacks or { e }) do table.insert(guids, g.guid) end
    posting = { guids = guids, guid = e.guid, itemID = e.itemID, at = GetTime(), unit = unit, count = e.count, duration = duration, stacks = e.stacks or { e } }
    if confirm == true then
        -- (the game wants a second click for this price: nothing is posted before it)
        posting.confirm, posting.name = again, e.name
        Forget(30)
    else
        for _, g in ipairs(guids) do sent[g] = true end
        Forget(6)
    end
    if ns.Fire then ns.Fire("auctionPosting") end
    return true
end

function ns.AuctionPosting() return posting ~= nil end

-- the post the game asks to be confirmed, or nil: { name, unit }
function ns.AuctionToConfirm() return posting and posting.confirm and posting or nil end

-- the game's question holds for what it was asked about: with another price, time or count it is to be posted anew
function ns.AuctionStillAsked(e)
    local p = ns.AuctionToConfirm()
    if p and p.guid == e.guid and (p.unit ~= e.unit or p.count ~= e.count or p.duration ~= ns.ListTime(e.link)) then
        posting, made = nil, nil
    end
end

function ns.AuctionConfirm()
    local p = ns.AuctionToConfirm()
    if not p then return false end
    for _, s in ipairs(p.stacks) do
        if not ns.SameSlot(s.identity, s.bag, s.slot) then
            ns.Print("The stack changed.")
            Answered(false)
            return false
        end
    end
    local again = p.confirm
    p.confirm = nil
    if not pcall(again) then
        ns.Print("the auction could not be posted.")
        Answered(false)
        return false
    end
    p.at = GetTime()
    for _, g in ipairs(p.guids) do sent[g] = true end
    Forget(6)
    if ns.Fire then ns.Fire("auctionPosting") end
    return true
end

local function DurationText(key)
    return _G["AUCTION_DURATION_" .. (({ "ONE", "TWO", "THREE" })[key] or "")] or ("Time " .. key)
end

-- how many hours one of the game's three durations is, from its own words ("2 Hours"); nil when they do not say
function ns.AuctionHours(key)
    if type(key) ~= "number" then return nil end
    return tonumber(tostring(DurationText(key)):match("^%s*(%d+)"))
end

---------------------------------------------------------------------------
-- Your auctions: every post is kept (AuctionLog.lua)
---------------------------------------------------------------------------

-- every post, by whoever: ours, your own hand's in the Sell window, another addon's
local function Posted(location, duration, count, unit, bid, commodity)
    if not (ns.Full() and ns.AuctionOn()) then return end
    made = nil
    unit = ours or unit or bid
    if type(unit) ~= "number" or unit < 1 then return end
    local ok, itemID = pcall(C_Item.GetItemID, location)
    if not ok or not itemID then return end
    local base = C_Item.GetItemInfo(itemID)
    local linked, link = pcall(function() return C_Item.GetItemLink(location) end)
    made = { itemID = itemID, base = base, name = linked and type(link) == "string" and link:match("%[(.-)%]") or base, unit = unit,
        bid = bid, count = math.max(1, tonumber(count) or 1), hours = ns.AuctionHours(duration), commodity = commodity }
    made.left = made.count
end

-- the game made an auction of it: a stack of goods is one, several equal pieces are one each
local function Made(id)
    local m = made
    if not m then return end
    ns.NoteAuction({ itemID = m.itemID, name = m.name, base = m.base, unit = m.unit, bid = m.bid, hours = m.hours,
        count = m.commodity and m.count or 1 }, id)
    m.left = m.commodity and 0 or m.left - 1
    if m.left <= 0 then made = nil end
end

local hooked = {}
local function Watch()
    local ah = C_AuctionHouse
    if not (ah and hooksecurefunc) or hooked[ah] then return end
    hooked[ah] = true
    if ah.PostItem then
        hooksecurefunc(ah, "PostItem", function(location, duration, count, bid, buyout)
            Posted(location, duration, count, buyout, bid, false)
        end)
    end
    if ah.PostCommodity then
        hooksecurefunc(ah, "PostCommodity", function(location, duration, count, unit)
            Posted(location, duration, count, unit, nil, true)
        end)
    end
end

-- the item on the cursor, as out of your bags; a second click puts it back
local function PickUp(item)
    local e = item.entry
    if not (e and e.identity) then return end
    if GetCursorInfo and GetCursorInfo() then ClearCursor() return end
    if InCombatLockdown() or not ns.SameSlot(e.identity, e.bag, e.slot) then return end
    C_Container.PickupContainerItem(e.bag, e.slot)
end

local events = CreateFrame("Frame")
for _, event in ipairs({ "AUCTION_HOUSE_AUCTION_CREATED", "AUCTION_HOUSE_CLOSED", "UI_ERROR_MESSAGE",
    "AUCTION_HOUSE_POST_ERROR", "AUCTION_HOUSE_SHOW_ERROR", "AUCTION_HOUSE_SHOW", "AUCTION_MULTISELL_FAILURE" }) do
    pcall(events.RegisterEvent, events, event)
end
events:SetScript("OnEvent", function(_, event, id, message)
    if event == "AUCTION_HOUSE_CLOSED" then choice, sent, posting, made, together, last = {}, {}, nil, nil, {}, nil return end
    if event == "AUCTION_HOUSE_SHOW" then Watch() return end
    -- (what was not made of them is still in your bags: in the list again)
    if event == "AUCTION_MULTISELL_FAILURE" then
        for _, g in ipairs(last and last.guids or {}) do sent[g] = nil end
        made = nil
        ns.Fire("auctionPosted")
        return
    end
    if event == "AUCTION_HOUSE_AUCTION_CREATED" then Made(id)
    elseif event ~= "UI_ERROR_MESSAGE" then made = nil end
    if not posting then return end
    if event == "AUCTION_HOUSE_AUCTION_CREATED" then Answered(true)
    elseif event == "AUCTION_HOUSE_POST_ERROR" or event == "AUCTION_HOUSE_SHOW_ERROR"
        or event == "UI_ERROR_MESSAGE" and GetTime() - posting.at < 2 then
        made = nil
        ns.Print("not posted" .. (type(message) == "string" and (": " .. message) or ": the auction house refused it."))
        Answered(false)
    end
end)

---------------------------------------------------------------------------
-- The auction house's companion: its list, card and settings (the window and the scan: Auction.lua)
---------------------------------------------------------------------------

-- the deposit the game asks, when it says (nil: not known)
local function Deposit(e, duration)
    if not (ItemLocation and C_AuctionHouse and C_AuctionHouse.CalculateItemDeposit) then return nil end
    local location = ItemLocation:CreateFromBagAndSlot(e.bag, e.slot)
    local ok, deposit = pcall(C_AuctionHouse.CalculateItemDeposit, location, duration, e.count)
    if ok and type(deposit) == "number" then return deposit end
    return nil
end


local OWN_DAYS = 14
local OwnDots, OwnTip

-- (owner, 2026-12-27) your own auctions of it on the chart, by what became of them; equal ones posted together are one dot
function OwnDots(e)
    local now, out = time(), {}
    local level = e.advice and e.advice.level
    for _, r in ipairs(ns.OwnAuctions(ns.PriceKey(e.itemID, e.link))) do
        local state = ns.AuctionOutcome(r, now)
        if state ~= "cancelled" and now - r.at < OWN_DAYS * 86400 then
            local same
            for _, d in ipairs(out) do
                if d.state == state and d.price == r.unit and math.abs(d.first.at - r.at) < 3600 then same = d break end
            end
            if same then
                same.n = same.n + 1
            else
                table.insert(out, { age = (now - r.at) / 86400, price = r.unit, state = state, first = r, n = 1,
                    odd = level and ns.OddPrice(r.unit, level) or false })
            end
        end
    end
    for _, d in ipairs(out) do d.words = ns.Money(d.price) .. " each\n" .. ns.OwnAuctionText(d.first, now, d.n) end
    return out
end

-- the mouse on the chart: how yours went, how long a sale took, and at what time of the day they went
function OwnTip(tip, e)
    local mine, all = ns.OwnTotals(ns.OwnAuctions(ns.PriceKey(e.itemID, e.link))), ns.OwnTotals(ns.AllOwnAuctions())
    if all.sold + all.back == 0 then
        tip:SetText("Your own auctions")
        tip:AddLine("None has a letter yet. What you post from now on is kept, and your mailbox tells what became of it.", 1, 1, 1, true)
        return
    end
    local function Part(title, t)
        if t.sold + t.back == 0 then return end
        tip:AddLine(title .. ": " .. t.sold .. " of " .. (t.sold + t.back) .. " sold"
            .. (t.minutes and ", after about " .. ns.AuctionMinutes(t.minutes) or ""), 1, 0.82, 0)
        for _, p in ipairs(t.parts) do tip:AddLine("Posted " .. p[1] .. ": " .. p[2] .. " of " .. p[3] .. " sold", 1, 1, 1) end
    end
    tip:SetText("Your own auctions")
    Part(e.name or "This item", mine)
    Part("All your items", all)
end

-- (owner, 2026-12-27: "colour the listed prices, so the chart's key and the table are one thing") each value of the card and
-- its line on the chart: one colour, also in the other windows. (Checked for telling neighbours apart, also colour blind.)
-- (owner, 2026-12-27: "now is one kind of colour") the three prices up now are one family, blue, from the cheapest (dark) to
-- the median (light); the average of the days is far from it. Yellow = what your setting lists for, white = your own price
local COLORS = { listed = { 1, 0.82, 0.2 }, usual = { 0.94, 0.34, 0.62 }, cheapest = { 0.18, 0.39, 0.88 }, now = { 0.24, 0.62, 0.91 },
    median = { 0.44, 0.88, 0.94 }, own = { 0.97, 0.95, 0.9 }, vendor = { 0.73, 0.47, 0.25 } }
local LINE_ORDER = { "listed", "usual", "cheapest", "now", "median", "own", "vendor" }

-- (owner, 2026-12-27: "stepping left and right the chart jumps: a blue line, then it goes and a yellow one") while the
-- cheapest auction is looked up, what the item was last listed for stands; one never looked up has no such line until the answer
local chartPrice = {}   -- [link] = the price your setting's line stood at

-- the values of one item, by name: e = { itemID, link, advice, vendor, shown = the auction house's last answer; base = what your
-- setting lists it for, awaited = not known yet; unit = the same in the other windows; here = at the auction house }
-- -> values, which of them your setting goes by ("mode": a price of its own, the yellow one), its name, its words
local function Values(e)
    local shown, advice = e.shown or e.live, e.advice or {}
    local listed = e.base or e.unit
    if e.awaited then listed = chartPrice[e.link] elseif listed then chartPrice[e.link] = listed end
    -- (whole copper: a value picked to list for must be found again as the same number)
    local function Whole(n) return n and Round(n) or nil end
    local v = { listed = listed, usual = Whole(advice.usual), now = Whole(advice.now), cheapest = shown and shown.price,
        median = shown and Whole(shown.median),
        vendor = (e.vendor or 0) > 0 and e.vendor or nil }
    if not e.here then return v end
    local mode = Mode(ns.db.ahPriceMode)
    local standard, name, about = "mode", mode.label, mode.about
    if mode.key == "auto" or mode.key == "now" then
        if mode.key == "now" and v.now and e.base == v.now then standard = "now"
        elseif e.base == v.usual then standard = "usual"
        else name, about = "As much as a vendor", "The vendor's price plus the auction cut." end
    end
    -- (owner, 2026-12-27: "the yellow belongs to the recommended price, not to Listed for") one line for each price: the row
    -- your setting goes by has its own colour already; what you typed has one while it is what the item is listed for
    if standard ~= "mode" then v.listed = nil end
    local yours, from = ns.TypedPrice(e.link)
    if yours and not from then v.own = yours end
    return v, standard, name, about
end

-- what each scan saw of it, for the chart, and a level line for each value
local function Chart(e)
    local days, accept = ns.AuctionDays(ns.PriceKey(e.itemID, e.link))
    local today, points = ns.AuctionToday(), {}
    local v = Values(e)
    local low, high = math.huge, 0
    local function Span(price) if price then low, high = math.min(low, price), math.max(high, price) end end
    for day, rec in pairs(days or {}) do
        local price = rec[1] or 0
        if price > 0 and today >= day and (not accept or accept(price)) then
            -- (a day that counts in no average stands apart: at the edge, dim, its price at the mouse)
            local level = e.advice and e.advice.level
            local odd = level and ns.OddPrice(price, level) or false
            table.insert(points, { age = today - day, price = price, odd = odd })
            if not odd then Span(price) end
        end
    end
    table.sort(points, function(a, b) return a.age > b.age end)
    Span(v.usual)
    -- (what a vendor pays only where it is near: far under the rest it would press the days into one line)
    if high <= 0 then v.vendor = nil end
    if v.vendor then
        local reach = math.max(high - low, high * 0.3) * VENDOR_REACH
        if v.vendor < low - reach or v.vendor > high + reach then v.vendor = nil end
    end
    local lines = {}
    for _, key in ipairs(LINE_ORDER) do
        if v[key] then table.insert(lines, { key = key, price = v[key], color = COLORS[key] }) end
    end
    return { points = points, lines = lines, core = { v.usual }, own = OwnDots(e), tip = function(tip) OwnTip(tip, e) end }
end

ns.AuctionChart = Chart   -- (the smoke test)

-- "4 sold (about 3 h), 1 not sold", in the colours of their dots on the chart; nil: none
local function OwnCounts(e)
    local n = {}
    for _, d in ipairs(OwnDots(e)) do n[d.state] = (n[d.state] or 0) + d.n end
    local minutes, parts = ns.OwnTotals(ns.OwnAuctions(ns.PriceKey(e.itemID, e.link))).minutes, {}
    for _, state in ipairs(ns.UI.OWN_ORDER) do
        local look = ns.UI.OWN_LOOKS[state]
        if n[state] then
            table.insert(parts, string.format("|cff%02x%02x%02x%d %s|r", math.floor(look[1] * 255), math.floor(look[2] * 255),
                math.floor(look[3] * 255), n[state], look[4]) .. (state == "sold" and minutes and " (about " .. ns.AuctionMinutes(minutes) .. ")" or ""))
        end
    end
    return #parts > 0 and table.concat(parts, ", ") or nil
end

-- the rows of a card, for every window: what you get for it, what it is listed for, and the market's values, each with
-- its colour. e as in Values, count; here = at the auction house, where each value can be picked to list for (owner,
-- 2026-12-27: "beside the price, a click for which value I want to post it at") -> rows, chart
-- (owner, 2026-12-27: "plain descriptions, as in the settings") what each value of the card is, under the mouse
local function About(key)
    if key == "usual" then return Mode("auto").about end
    if key == "now" then return Mode("now").about end
    if key == "listed" then return Mode(ns.db.ahPriceMode).about end
    return ({ cheapest = "The cheapest one up now.", median = "Half of what is up now costs this or less.",
        own = "The price you type." })[key]
end

local function HistoryRows(e)
    local rows, chart = {}, Chart(e)
    local v, standard, name, about = Values(e)
    local drawn = {}
    for _, l in ipairs(chart.lines) do drawn[l.key] = l.color end
    local function Add(row, key)
        if not row then return nil end
        row.under = not row.head
        if key then row.line, row.color, row.hint = key, drawn[key], About(key) end
        table.insert(rows, row)
        return row
    end
    local function Price(label, price, key) return Add(ns.UI.PriceRow(label, price, e.count), key) end
    local own = OwnCounts(e)
    -- pays = the auction house's row
    local function Get(pays)
        local from = #rows + 1
        Add({ head = "You get" })
        Add(pays)
        if (e.vendor or 0) > 0 then Price("A vendor pays", e.vendor, "vendor") end
        local duration = ns.ListTime(e.link)
        local deposit = e.here and Deposit(e, duration)
        if deposit then Add({ "Deposit, " .. DurationText(duration), ns.Money(deposit) }) end
        for i = from, #rows do rows[i].foot = true end
    end
    if not (e.here and e.unit) then
        Get(ns.UI.AuctionRow(ns.PriceKey(e.itemID, e.link), e.count))   -- (nil: no price)
        -- (nothing to choose: another window, or no price for it yet)
        if v.listed or v.usual or v.cheapest or v.median or own then Add({ head = "Market" }) end
        if v.listed then Price("Would be listed for", v.listed, "listed") end
        if v.usual then Price("Weighted average", v.usual, "usual") end
        if v.cheapest then Price("Cheapest now", v.cheapest, "cheapest") end
        if v.now then Price("Cheap average now", v.now, "now") end
        if v.median then Price("Median now", v.median, "median") end
        if own then Add({ "Your auctions", own }) end
        return rows, chart
    end
    local yours, from = ns.TypedPrice(e.link)
    -- (owner, 2026-12-27) what you get for the chosen price (the card puts it under the chart)
    local function After(count) return ns.Money(Round(e.unit * count * (1 - CUT))) end
    Get({ "Auction, after 5% cut", yours == nil and e.awaited and "..." or After(1), (yours or not e.awaited) and e.count > 1 and After(e.count) or nil })
    Add({ head = "Listed for" })
    -- the choices under it; the one your setting lists for is where a click takes your own price back
    local function Choice(key, label, price, text)
        local line = key == "mode" and "listed" or key
        local row = price and Price(label, price, line) or Add({ label, text }, line)
        if key == standard then row.radio = yours == nil else row.radio = yours ~= nil and from == key and yours == price end
        if key == "mode" then row.hint = about end
        if key == standard then row.pick = function() ns.SetListPrice(e.link, nil) end
        elseif price then row.pick = function() ns.SetListPrice(e.link, price, key) end end
    end
    if standard == "mode" then
        Choice("mode", name, not e.awaited and e.base or nil, ns.ScanRunning and ns.ScanRunning() and "After the scan" or "Looking up...")
    end
    Choice("usual", "Weighted average", v.usual)
    -- (owner, 2026-12-27) what is up now from the cheapest on; all of it stands from the start: an answer that comes must
    -- not move the others under the mouse
    local waiting = not (e.shown or failed[e.link]) and "..." or "-"
    local asks = e.shown or CanSearch()
    if asks then Choice("cheapest", "Cheapest now", v.cheapest, e.shown and "None up now" or waiting) end
    if asks or v.now then Choice("now", "Cheap average now", v.now, waiting) end
    if asks then
        Choice("median", "Median now", v.median, waiting)
    end
    -- (owner, 2026-12-27: "with the dots there could be a custom one you can edit") typing in it takes it; not taken, it holds
    -- the last price you typed, else the one the item is listed for, to start from
    local value = v.own or typedLast[e.link] or not e.awaited and e.unit or v.usual
    local mine = Price("Your own price", value, "own")
    mine.edit = { value = value, link = e.link, set = function(copper) ns.SetListPrice(e.link, copper) end }
    mine.radio = v.own ~= nil
    mine.pick = function() ns.SetListPrice(e.link, value) end
    -- how long, for this item alone
    local options = {}
    for key = 1, 3 do
        options[key] = { DurationText(key), ns.ListTime(e.link) == key, function() ns.SetListTime(e.link, key) end }
    end
    Add({ "Time", DurationText(ns.ListTime(e.link)), options = options })
    if own then Add({ "Your auctions", own }) end
    return rows, chart
end

-- the same for the windows beside a vendor, the mail and a trade: what they show of an item (view.rows, view.chart).
-- vendor = what one pays for one of it
function ns.HistoryView(e, count, vendor)
    local key = ns.PriceKey(e.itemID, e.link)
    local advice = ns.AuctionOn() and e.link and ns.AdviceFor(key, vendor)
    if not advice then
        return ns.UI.WorthRows(key, count, vendor), ns.AuctionOn() and e.link and Chart({ itemID = e.itemID, link = e.link, name = e.name, vendor = vendor }) or nil
    end
    return HistoryRows({ itemID = e.itemID, link = e.link, name = e.name, count = count, vendor = vendor or 0, advice = advice,
        unit = ns.ListingPrice(advice, ns.db.ahPriceMode, vendor) })
end

-- (owner, 2026-12-27: "only when all of it is there") does the card have all it shows: the auction house's answer, or there
-- will be none (it did not come in time, a scan runs). No longer than WAIT_CARD, and once it stood it stays: asked again a
-- minute later, the last answer holds until the new one is in
local WAIT_CARD = LIVE_TIMEOUT + 2
local looked = {}   -- the item looked at: link, at = since when, ready
local function Ready(e)
    if looked.link ~= e.link then looked = { link = e.link, at = GetTime() } end
    looked.ready = looked.ready or ns.LivePrice(e.link) ~= nil or failed[e.link] and GetTime() - failed[e.link] < LIVE_KEEP
        or not CanSearch() or ns.ScanRunning and ns.ScanRunning() or GetTime() - looked.at > WAIT_CARD
    return looked.ready and true or false
end

-- (owner, 2026-12-27: "the median says little without it: with 4 up it is worth asking, with ten thousand not") how many are up
-- now, beside the item's name
local function UpNow(e)
    local shown = e.shown
    if not (shown and shown.count) then return nil end
    local n = BreakUpLargeNumbers and BreakUpLargeNumbers(shown.count) or tostring(shown.count)
    return { text = n .. (shown.more and "+" or ""), under = "up now",
        tip = { "Up at auction now", "All pieces of this item together, yours too. The more there are, the longer a dear one waits.",
            shown.more and "At least this many: the game sent only a part of the list." or nil } }
end

local function View(item)
    local e = item.entry
    if not Ready(e) then return { loading = "Looking at the auction house..." } end
    if not e.unit then
        local rows, chart = HistoryRows(e)
        local up = e.shown and (e.shown.price and "" or " None is up now either.") or ""
        if e.seen == "never" then
            return { sub = "Not once in " .. ns.AuctionScanDays() .. " days of scans", side = UpNow(e), rows = rows, chart = chart, notes = { (e.toVendor
                and "Likely worth no more than a vendor pays." or "Rare, or nobody wants it.") .. up
                .. " To try it, drag it into the game's Sell tab with a price of your own." } }
        end
        return { sub = "No price for it yet", side = UpNow(e), rows = rows, chart = chart, notes = { (e.seen == "unknown" and "Too few scans to tell what it is worth."
            or "No scan has seen enough auctions of it.") .. up .. " Scan prices, or list it yourself." } }
    end
    local rows, chart = HistoryRows(e)
    -- (owner, 2026-12-27: no grey words for what the rows, the dots and the tooltips show) nor for a price you chose
    local text = not e.awaited and ns.LiveText(e) or nil
    if text and text:find("^The cheapest now: ") then text = false end
    if text == nil then text = e.advice.why[1] end
    local notes = text and not ns.TypedPrice(e.link) and { text } or nil
    local asked = ns.AuctionToConfirm()
    return { sub = asked and asked.guid == e.guid and "The game asks: post it at " .. ns.Money(asked.unit) .. (e.count > 1 and " each?" or "?") or ns.WaitText(e.advice), side = UpNow(e), rows = rows, notes = notes, chart = chart }
end

-- what a post goes by, in plain words: the amount, not the percent it comes from
local function LeastOver(share)
    return ns.Money(ns.AHMinGain(tonumber((GetMoney and GetMoney())) or 0, share))
end

-- the window's Settings page: how it lists
local SETTINGS_H = 146
local function SettingsView(f)
    local made = rawget(f, "settingsView")
    if made then return made end
    local v = CreateFrame("Frame", nil, f.body)
    v:SetAllPoints()
    -- (owner, 2026-12-27: "default settings", so its lines need not say default) a title, underlined as the card's sections
    local function Title(y, text)
        local title = ns.UI.Text(v, "GameFontNormal")
        title:SetPoint("TOPLEFT", 10, -y)
        title:SetText(text)
        local line = ns.UI.Divider(v)
        line:SetPoint("TOPLEFT", 10, -(y + 16))
        line:SetPoint("TOPRIGHT", -10, -(y + 16))
    end
    Title(8, "Default settings")
    local function Field(y, label, fill, text)
        local name = ns.UI.Text(v, "GameFontNormal")
        name:SetPoint("TOPLEFT", 10, -(y + 5))
        name:SetText(label)
        local d = ns.UI.Dropdown(v, 190, fill, text)
        d:SetPoint("TOPRIGHT", -10, -y)
        return d
    end
    local function ModeText() return Mode(ns.db.ahPriceMode).label end
    v.mode = Field(32, "Price", function(_, root)
        for _, m in ipairs(ns.AH_PRICE_MODES) do
            local radio = root:CreateRadio(m.label, function() return ns.db.ahPriceMode == m.key end, function()
                ns.db.ahPriceMode = m.key
                ns.Fire("settings")
            end)
            ns.PriceModeTooltip(radio, m)
        end
    end, ModeText)
    v.time = Field(60, "Listed for", function(_, root)
        for key = 1, 3 do
            root:CreateRadio(DurationText(key), function() return (ns.db.ahDuration or 1) == key end, function()
                ns.db.ahDuration = key
                ns.Fire("settings")
            end)
        end
    end, function() return DurationText(ns.db.ahDuration or 1) end)
    v.share = Field(88, "Auction over vendor by", function(_, root)
        for _, n in ipairs(ns.AH_SHARES) do
            -- (what that is with the money you have now: owner, 0.1.365)
            root:CreateRadio(LeastOver(n) .. " (" .. n .. "%)", function() return ns.AHShare() == n end, function() ns.SetAHShare(n) end)
        end
    end, function() return LeastOver(ns.AHShare()) end)
    v.tips = ns.UI.Checkbox(v)
    v.tips:SetPoint("TOPLEFT", 8, -118)
    v.tips:SetScript("OnClick", function(self)
        ns.db.showAHPrice = self:GetChecked() and true or false
        ns.Fire("settings")
    end)
    local words = ns.UI.Text(v, "GameFontHighlight")
    words:SetPoint("LEFT", v.tips, "RIGHT", 4, 0)
    words:SetText("Auction prices in tooltips")
    f.settingsView = v
    return v
end

function ns.AuctionSummary()
    local mode = Mode(ns.db.ahPriceMode)
    return { { "Price", mode.short or mode.label }, { "Listed for", DurationText(ns.db.ahDuration or 1) },
        { "Auction", LeastOver(ns.AHShare()) .. "+ over vendor price" } }
end

-- f = the companion, scan = the click on its scan button
function ns.AuctionPage(f, scan)
    local viewing = false
    -- (owner, 2026-12-27) the list only shows; an item is posted from its own page. Asked = the game wants this one confirmed
    local function Asked(item)
        local p = ns.AuctionToConfirm()
        return p ~= nil and p.guid == item.key
    end
    local function Post(item)
        if Asked(item) then ns.AuctionConfirm() return end
        ns.AuctionTick(item.key, true)
        item.entry.ticked = true
        ns.AuctionPost(item.entry, item.entry.unit)
    end
    ns.UI.SidePage(f, {
        views = "auction", rowOpens = true, line2 = true, section = "Price scan",
        height = 746,   -- (one by one has the price chart; the screen is 768 at the least)
        summary = ns.AuctionSummary,
        button = { text = "Settings", click = function()
            viewing = true
            f:Refresh()
        end },
        words = { never = "Never sell...", skipTip = "Not posted this visit; next time it is offered again." },
        tool = { text = "Scan Prices", width = 118, click = scan },
        tick = function(item, on) ns.AuctionTick(item.key, on) end,
        refresh = function() f:Refresh() end,
        view = View,
        pick = PickUp,
        one = { text = "Post", click = Post, label = function(item)
            return Asked(item) and "Confirm post" or ns.AuctionPosting() and "Posting..." or "Post"
        end },
    })
    f:HookScript("OnHide", function() looked = {} if not f.steppingAside then viewing = false end end)

    function f:Refresh()
        local queue, unpriced = ns.AuctionQueue()
        local best, now, later, unknown, never, count, total = {}, {}, {}, {}, {}, 0, 0
        local function Item(e)
            return { key = e.guid, entry = e, link = e.link, itemID = e.itemID, icon = e.icon, quality = e.quality,
                count = e.count, name = e.name }
        end
        for _, e in ipairs(queue) do
            ns.AuctionStillAsked(e)
            local item = Item(e)
            item.ticked, item.value, item.skipped = e.ticked, ns.Money(e.total), e.skipped
            local wait = e.advice.wait or 0
            -- (owner, 2026-12-27: "in the list what it is meant to go for, by the default price") one you picked yourself says so
            item.note = ns.TypedPrice(e.link) and ("Your price: " .. ns.Money(e.unit) .. (e.count > 1 and " each" or ""))
                or wait > 0 and ("Wait about " .. wait .. (wait == 1 and " day" or " days"))
                or e.count > 1 and (ns.Money(e.unit) .. " each") or nil
            -- (a time of its own is said in the list too)
            if ns.ListTime(e.link) ~= (ns.db.ahDuration or 1) then
                item.note = (item.note and item.note .. ", " or "") .. DurationText(ns.ListTime(e.link))
            end
            table.insert(wait > 0 and later or e.advice.best and best or now, item)
            if e.ticked then count, total = count + 1, total + e.total end
        end
        for _, e in ipairs(unpriced) do
            local item = Item(e)
            item.note = e.seen == "never" and (e.toVendor and "For a vendor, most likely" or "Rare, or nobody wants it")
                or e.seen == "unknown" and "Too few scans to tell" or "Not enough auctions seen yet"
            table.insert(e.seen == "never" and never or unknown, item)
        end
        if viewing then
            local v = SettingsView(f)
            v.tips:SetChecked(ns.db.showAHPrice ~= false)
            f:Cover(v, { height = SETTINGS_H + 116, fit = true, back = function() viewing = false f:Refresh() end })
        else
            f:Cover(nil)
        end
        local sections = { { title = "Best price lately", items = best }, { title = "Sell now", items = now }, { title = "Worth waiting for", items = later },
            { title = "No price yet", items = unknown }, { title = "Never seen at auction", items = never } }
        self:SetList(sections, "Nothing in your bags to sell here.")
        local list = self:View() == "all"
        if list then looked = {} end   -- (each time "Detail" is opened it waits for its prices)
        local item = not list and self:Current() or nil
        local asked = ns.AuctionToConfirm()
        self.status:SetText(asked and "The game asks about " .. (asked.name or "an item") .. ": see \"Detail\"."
            or count > 0 and (count .. " to post: " .. ns.Money(total)) or "")
        local e = item and item.entry
        -- (the item's own page shows what is up now, whatever your setting lists for)
        if e and not viewing then
            if e.pending or not ns.LivePrice(e.link) then
                ns.AuctionLookUp(e)
            else
                -- (the one the arrow goes to next is looked up ahead, so its card is there at once)
                local ahead = self:Neighbour(1)
                if ahead and not ns.LivePrice(ahead.link) then ns.AuctionLookUp(ahead.entry) end
            end
        end
        -- (also for one worth waiting for)
        if e then
            self.one:SetEnabled(Asked(item) or e.unit ~= nil and not e.pending and not ns.AuctionPosting() and Ready(e))
        end
    end

    local Soon = ns.Once(function() if f:IsVisible() then f:Refresh() end end)
    for _, event in ipairs({ "auctionPosted", "auctionPosting", "placesChanged", "settings" }) do ns.On(event, Soon) end
end
