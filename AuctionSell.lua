--[[
Bag Buddy - selling at the auction house. The prices (pure): from the days kept by the scans, what an auction is worth,
what to list it for, and whether it pays to wait. The posting itself is the player's click: the game asks one click for
every auction, so the window offers the next item with its price filled in and posts it when you press the button.
Nothing is posted, cancelled or bought by itself.
]]

local ADDON, ns = ...

local HALF_LIFE = 3           -- days (as the scans' own estimate)
local CUT = 0.05              -- what the auction house keeps
local HOLD = 1.2            -- seconds the button rests between the last approved one and the first that is not
local CHART_APART = 0.05    -- the chart draws the average beside "Listed for" only when they are this far apart
local CHART_SAME = 0.01     -- closer than this the approved price and "Listed for" are one line
local CAP_OVER_TODAY = 1.10   -- over today's cheap end only as far as the average says, and at most a tenth
local CAP_OVER_USUAL = 1.50
local WAIT_GAP, WAIT_DONE, WAIT_MAX = 0.12, 0.05, 7   -- a price this far under the usual one is worth waiting for, until it is this close, days at most

-- (owner, 2026-12-27: "make these simpler, the difference of the first two does not come through") a short line or two each
ns.AH_PRICE_MODES = {
    { key = "smart", label = "Recommended price", about = "Price now above average: 1 copper under.\nPrice now below average: about the average, at most 10% over today's." },
    { key = "cheapest", label = "Just under the cheapest", short = "Under cheapest", about = "1 copper under the cheapest now." },
    { key = "auto", label = "Weighted average", about = "The average of your scans." },
    { key = "plus5", label = "Weighted average +5%", about = "The average and 5%." },
    { key = "plus10", label = "Weighted average +10%", about = "The average and 10%." },
    { key = "plus25", label = "Weighted average +25%", about = "The average and 25%." },
}

local function Mode(key)
    for _, m in ipairs(ns.AH_PRICE_MODES) do if m.key == key then return m end end
    return ns.AH_PRICE_MODES[1]
end

local function Round(n) return math.floor(n + 0.5) end

-- (pure) what the days kept say of one item. days = { [day] = { unit price, auctions, evidence } }, today = the day number,
-- accept(price) = a price that counts (nil: all), vendor = what a vendor pays for one (the lowest you will list under)
-- -> { usual, now, smart, wait = days or 0, waitPrice, why = { lines }, days = how many days count } or nil
function ns.PriceAdvice(days, today, accept, vendor)
    if not days then return nil end
    local estimate = ns.EstimatePrice(days, today, accept, true)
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
    if counted < 3 then table.insert(why, "Only " .. counted .. " day" .. (counted == 1 and "" or "s") .. " of scans: a rough price.") end
    return out
end

-- (pure; owner, 2026-12-27: "do I not take the price down needlessly, would 1 copper under it not do?") the recommended
-- price with the cheapest auction there is now: at the average or over it, 1 copper under that one; under the average it is
-- not followed down, over double the average it is not believed: then the price from the scans stands (advice.smart).
-- (owner, 2026-12-27: "use this knowledge cleverly") where it is not the cheapest anyway, your own auctions move it
-- (advice.own, ns.OwnEvidence): under the price it came back at by a STEP, with a cheaper one there never under that one nor
-- FOLLOW of the average; with none near, a STEP over what it was sold at. At most REACH from the scans' price.
-- -> price, how: "under" | "own" (the cheapest is yours: the same) | "low" | "high" | "none" (no auction) | nil (not looked up),
--    learned: "failed" | "sold" | nil
local STEP, REACH, FOLLOW, NEAR = 0.05, 0.15, 0.75, 0.02
function ns.RecommendedPrice(advice, live)
    if not live then return advice.smart, nil end
    local price, how = advice.smart, not live.price and "none" or live.price < advice.usual and "low"
        or live.price > advice.usual * 2 and "high" or nil
    if not how then
        if live.own then return live.price, "own" end
        return live.price - 1, "under"
    end
    local own = advice.own or {}
    local function Failed(at) return own.failed ~= nil and at >= own.failed * (1 - NEAR) end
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
    return "Sell now"
end

---------------------------------------------------------------------------
-- What there is to post, and the post
---------------------------------------------------------------------------

-- for this visit: choice[guid] = your own tick (nil: the advice decides), sent[guid] = posted already;
-- posting = the one sent, waiting for the game's answer
local choice, sent, posting = {}, {}, nil
local last            -- the post answered last (several equal auctions can still fail after the first)
local together = {}   -- [guid] = the guids of the stacks that stand in one row with it
-- made = the post on its way, whoever made it (ns.NoteAuction, once the game says it is there); manual = one you made in the
-- game's own Sell window: { itemID, unit }; ours = the price for one while the call being made is our own
local made, manual, ours = nil, nil, nil

local function PlayerGUID()
    local ok, guid = pcall(UnitGUID, "player")
    return ok and type(guid) == "string" and guid ~= "" and guid or nil
end

-- (owner, 2026-12-27) an approval is a price: { [itemID] = the least for one, in copper }. At it or over it a post needs no
-- second thought, under it the item is to be approved again (an approval without a price counts for nothing)
local function Approvals()
    local key = PlayerGUID()
    if not key then return nil end
    ns.db.ahApproved = ns.db.ahApproved or {}
    ns.db.ahApproved[key] = ns.db.ahApproved[key] or {}
    local a = ns.db.ahApproved[key]
    for itemID, price in pairs(a) do if type(price) ~= "number" then a[itemID] = nil end end
    return a
end

-- the least you agreed to post one for, or nil
function ns.AuctionApprovedPrice(itemID)
    local a = Approvals()
    return a and a[itemID] or nil
end

-- may one go for this price without asking again
function ns.AuctionApproved(itemID, unit)
    local price = ns.AuctionApprovedPrice(itemID)
    return price ~= nil and unit ~= nil and unit >= price
end

function ns.AuctionApprove(itemID, price)
    local a = Approvals()
    if not a or type(itemID) ~= "number" or type(price) ~= "number" or price < 1 then return false end
    a[itemID] = Round(price)
    return true
end

-- (pure) the prices to choose an approval from, each once: what it would be listed for, the average, then what each scan saw,
-- the latest first, without the days that count in no average. -> { { label, price }, ... }
function ns.ApprovalChoices(advice, days, today, accept)
    local out, seen = {}, {}
    local function Add(label, price)
        price = price and Round(price)
        if not price or price < 1 or seen[price] then return end
        seen[price] = true
        table.insert(out, { label = label, price = price })
    end
    if advice then
        Add("Weighted average", advice.usual)
    end
    local ages = {}
    for day, rec in pairs(days or {}) do
        if today >= day and (rec[1] or 0) > 0 and (not accept or accept(rec[1]))
            and not (advice and advice.level and ns.OddPrice(rec[1], advice.level)) then table.insert(ages, today - day) end
    end
    table.sort(ages)
    for _, age in ipairs(ages) do
        Add(age == 0 and "Today" or age == 1 and "Yesterday" or age .. " days ago", days[today - age][1])
    end
    return out
end

function ns.AuctionApprovedCount()
    local n = 0
    for _ in pairs(Approvals() or {}) do n = n + 1 end
    return n
end

function ns.AuctionForget(itemID)
    local a = Approvals()
    if a then a[itemID] = nil end
end

function ns.AuctionForgetAll()
    local key = PlayerGUID()
    if key and ns.db.ahApproved then ns.db.ahApproved[key] = {} end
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
    asking, failed[a.link] = nil, nil
    live[a.link] = { price = price, own = own, at = GetTime() }
    ns.Fire("auctionPosted")
end

local searches = CreateFrame("Frame")
for _, event in ipairs({ "COMMODITY_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_UPDATED", "AUCTION_HOUSE_CLOSED" }) do
    pcall(searches.RegisterEvent, searches, event)
end
searches:SetScript("OnEvent", function(_, event, what)
    if event == "AUCTION_HOUSE_CLOSED" then live, failed, asking = {}, {}, nil return end
    Found(event == "COMMODITY_SEARCH_RESULTS_UPDATED", what)
end)

-- what the cheapest auction now did to the price, in a line (nil: not looked up)
function ns.LiveText(e)
    local found = e.live
    if not found then return nil end
    if not found.price then return "No auction of it now: the price from your scans." end
    local money = ns.Money(found.price)
    if Mode(ns.db.ahPriceMode).key == "smart" then
        local _, how = ns.RecommendedPrice(e.advice, found)
        if how == "low" then return "The cheapest now is " .. money .. ": under the average, not followed all the way." end
        if how == "high" then return "The cheapest now is " .. money .. ": far over the average, not followed." end
    end
    if found.own then return "The cheapest one is yours: the same price." end
    return "The cheapest now: " .. money .. " each."
end

-- what your own auctions did to it, or what they say of the price shown (nil: nothing)
function ns.OwnText(e)
    local own = e.advice and e.advice.own
    if not own or not e.live or Mode(ns.db.ahPriceMode).key ~= "smart" then return nil end
    local _, how, learned = ns.RecommendedPrice(e.advice, e.live)
    if learned == "failed" then return "Yours did not sell at " .. ns.Money(own.failed) .. ": lower this time." end
    if learned == "sold" then return "Yours sold at " .. ns.Money(own.sold) .. ": a little more this time." end
    if (how == "under" or how == "own") and own.failed and e.unit >= own.failed * (1 - NEAR) and (ns.db.ahDuration or 1) == 1 then
        return "Yours came back at " .. ns.Money(own.failed) .. ": a longer time may do more than a lower price."
    end
    return nil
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
        if e.place == "sell" and e.sellTo == "ah" then
            local advice = ns.AdviceFor(e.itemID, e.f.price)
            local found = ns.LivePrice(e.link)
            local pending = Awaited(e.link)
            -- (the cheapest one is at your average or over it: the advice of the morning's scan to wait is out of date)
            if found and Mode(ns.db.ahPriceMode).key == "smart" then
                local _, how = ns.RecommendedPrice(advice, found)
                if how == "under" or how == "own" or how == "high" then advice.wait = 0 end
            end
            local unit = ns.ListingPrice(advice, ns.db.ahPriceMode, e.f.price, found)
            local identity = ns.SlotIdentity(e.bag, e.slot)
            if identity and identity.itemID == e.itemID and not sent[identity.guid] then
                local ticked = choice[identity.guid]
                -- (at the price you approved, or over it, there is nothing to wait for)
                -- (owner: only "Post" where a lower price was approved) while the cheapest is looked up its own price is not
                -- known: an approved item stands with the approved ones until the answer says otherwise
                local approved = ns.AuctionApproved(e.itemID, unit) or pending and unit ~= nil and ns.AuctionApprovedPrice(e.itemID) ~= nil
                if ticked == nil then ticked = unit ~= nil and (approved or (advice.wait or 0) == 0) end
                table.insert(unit and list or unpriced, { bag = e.bag, slot = e.slot, itemID = e.itemID, count = identity.count, link = identity.link,
                    guid = identity.guid, icon = e.icon, quality = e.quality, name = e.f.name, vendor = e.f.price or 0, skipped = choice[identity.guid] == false,
                    unit = unit, total = unit and unit * identity.count, advice = advice, identity = identity,
                    character = ns.CharKey(), ticked = ticked and unit ~= nil, approved = approved,
                    live = found, pending = pending and unit ~= nil,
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
    if Awaited(e.link) then
        return ns.ScanRunning and ns.ScanRunning() and "The scan first: then the cheapest auction is looked up." or "Looking up the cheapest auction."
    end
    if unit ~= ns.ListingPrice(e.advice, ns.db.ahPriceMode, e.vendor, ns.LivePrice(e.link)) then return "The price changed: look again." end
    return nil
end

-- the game's answer to a post: made (its kind is approved from now on, at this price or more) or not (it is in the list again)
local function Answered(created)
    local p = posting
    if not p then return end
    posting, last = nil, p
    if created and p.approve then ns.AuctionApprove(p.itemID, p.unit) end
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
        if Awaited(e.link) then ns.AuctionLookUp(e) end
        ns.Print(why)
        return false
    end
    local location = ItemLocation and ItemLocation:CreateFromBagAndSlot(e.bag, e.slot)
    if not location or (location.IsValid and not location:IsValid()) then return false end
    duration = duration or ns.db.ahDuration or 1
    local commodity = Commodity(e.bag, e.slot)
    local ok, confirm, again
    manual, ours = nil, unit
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
    posting = { guids = guids, guid = e.guid, itemID = e.itemID, at = GetTime(), unit = unit,
        approve = not ns.AuctionApproved(e.itemID, unit) }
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

function ns.AuctionConfirm()
    local p = ns.AuctionToConfirm()
    if not p then return false end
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
-- (owner, 2026-12-27) a price of your own: you pick the item up, post it in the game's Sell window, and are asked
-- whether that is the least for it from now on
---------------------------------------------------------------------------

StaticPopupDialogs["BAGBUDDY_APPROVE_PRICE"] = {
    text = "Posted %s for %s each. Approve it at that price or more?",
    button1 = "Approve",
    button2 = "No",
    OnAccept = function(_, data) if data then ns.AuctionApprove(data.itemID, data.unit) ns.Fire("auctionPosted") end end,
    timeout = 0,
    whileDead = false,
    hideOnEscape = true,
    preferredIndex = 3,
}

-- every post, by whoever: ours, your own hand's in the Sell window, another addon's
local function Posted(location, duration, count, unit, bid, commodity)
    if not (ns.Full() and ns.AuctionOn()) then return end
    made, manual = nil, nil
    unit = ours or unit or bid
    if type(unit) ~= "number" or unit < 1 then return end
    local ok, itemID = pcall(C_Item.GetItemID, location)
    if not ok or not itemID then return end
    local base = C_Item.GetItemInfo(itemID)
    local linked, link = pcall(function() return C_Item.GetItemLink(location) end)
    made = { itemID = itemID, base = base, name = linked and type(link) == "string" and link:match("%[(.-)%]") or base, unit = unit,
        bid = bid, count = math.max(1, tonumber(count) or 1), hours = ns.AuctionHours(duration), commodity = commodity }
    made.left = made.count
    if not ours then manual = { itemID = itemID, unit = unit } end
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

local function Ask(p)
    if ns.AuctionApprovedPrice(p.itemID) == p.unit then return end
    local name, link = C_Item.GetItemInfo(p.itemID)
    StaticPopup_Show("BAGBUDDY_APPROVE_PRICE", link or name or "the item", ns.Money(p.unit), p)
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
    if event == "AUCTION_HOUSE_CLOSED" then choice, sent, posting, manual, made, together, last = {}, {}, nil, nil, nil, {}, nil return end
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
    if not posting then
        if manual and event == "AUCTION_HOUSE_AUCTION_CREATED" then Ask(manual) end
        if event ~= "UI_ERROR_MESSAGE" then manual = nil end
        return
    end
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
    for _, r in ipairs(ns.OwnAuctions(e.itemID)) do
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
    local mine, all = ns.OwnTotals(ns.OwnAuctions(e.itemID)), ns.OwnTotals(ns.AllOwnAuctions())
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

-- what each scan saw of it, for the chart, with the two prices it is measured against
-- (owner, 2026-12-27: "stepping left and right the chart jumps: a blue line, then it goes and a yellow one") while the
-- cheapest auction is looked up, what the item was last listed for stands; one never looked up has no line until the answer
local chartPrice = {}   -- [link] = the price its "Listed for" line stood at

local function Chart(e)
    local days, accept = ns.AuctionDays(e.itemID)
    if not days then return nil end
    local today, points = ns.AuctionToday(), {}
    for day, rec in pairs(days) do
        local price = rec[1] or 0
        if price > 0 and today >= day and (not accept or accept(price)) then
            -- (a day that counts in no average stands apart: at the edge, dim, its price at the mouse)
            local level = e.advice and e.advice.level
            table.insert(points, { age = today - day, price = price, odd = level and ns.OddPrice(price, level) or false })
        end
    end
    table.sort(points, function(a, b) return a.age > b.age end)
    -- (owner, 2026-12-27) one line, what you would list for; the average beside it only when the two say something
    -- different (two lines on top of each other looked broken)
    local lines = {}
    local usual = e.advice and e.advice.usual
    if not e.pending and e.unit then chartPrice[e.link] = e.unit end
    local listed
    if e.pending then listed = chartPrice[e.link] else listed = e.unit end
    local waiting = e.pending and not listed
    if usual and not waiting and (not listed or math.abs(listed - usual) >= usual * CHART_APART) then
        table.insert(lines, { label = "Weighted average", price = usual, color = { 0.4, 0.75, 1 } })
    end
    -- the least you approved; where it is what you would list for, one line says both
    local approved = not waiting and ns.AuctionApprovedPrice(e.itemID)
    local same = approved and listed and math.abs(listed - approved) < listed * CHART_SAME
    if listed then
        table.insert(lines, { label = same and "Listed for, as approved" or "Listed for", price = listed, color = { 1, 0.82, 0.2 } })
    end
    if approved and not same then table.insert(lines, { label = "Approved", price = approved, color = { 0.35, 0.9, 0.4 } }) end
    -- (the scale keeps room for the two prices, drawn or not: the dots stay where they are when the answer comes)
    return { points = points, lines = lines, range = { usual, listed or e.unit }, own = OwnDots(e), tip = function(tip) OwnTip(tip, e) end }
end

ns.AuctionChart = Chart   -- (the smoke test)

local function View(item)
    local e, rows = item.entry, {}
    local function Price(label, each) table.insert(rows, ns.UI.PriceRow(label, each, e.count)) end
    if e.vendor > 0 then Price("A vendor pays", e.vendor) end
    table.insert(rows, ns.UI.AuctionRow(e.itemID, e.count))   -- (nil: no price)
    if not e.unit then
        return { sub = "No price for it yet", rows = rows, notes = { "No scan has seen enough auctions of it. Scan prices, or list it yourself." } }
    end
    Price("Weighted average", e.advice.usual)
    if e.advice.now then Price("Today", e.advice.now) end
    if e.pending then
        table.insert(rows, { "Listed for", ns.ScanRunning and ns.ScanRunning() and "After the scan" or "Looking up..." })
    else
        Price("Listed for", e.unit)
    end
    local duration = ns.db.ahDuration or 1
    local deposit = Deposit(e, duration)
    if deposit then table.insert(rows, { "Deposit, " .. DurationText(duration), ns.Money(deposit) }) end
    local mine = ns.OwnTotals(ns.OwnAuctions(e.itemID))
    if mine.sold + mine.back > 0 then
        table.insert(rows, { "Your auctions", mine.sold .. " of " .. (mine.sold + mine.back) .. " sold"
            .. (mine.minutes and ", in about " .. ns.AuctionMinutes(mine.minutes) or "") })
    end
    local first = not e.pending and ns.LiveText(e)
    local notes, approved = {}, ns.AuctionApprovedPrice(e.itemID)
    if approved and not e.pending then
        table.insert(notes, e.approved and "You approved it at " .. ns.Money(approved) .. " or more."
            or "Under the " .. ns.Money(approved) .. " you approved: a post approves the lower price.")
    end
    table.insert(notes, first or e.advice.why[1])
    if not e.pending then table.insert(notes, ns.OwnText(e)) end
    return { sub = ns.WaitText(e.advice), rows = rows, notes = notes, chart = Chart(e) }
end

-- what a post goes by, in plain words: the amount, not the percent it comes from
local function LeastOver(share)
    return ns.Money(ns.AHMinGain(tonumber((GetMoney and GetMoney())) or 0, share))
end

-- the window's Settings page: how it lists, then the kinds you approved
local function SettingsView(f)
    local made = rawget(f, "settingsView")
    if made then return made end
    local v = ns.UI.ApprovedList(f, { top = 150, get = Approvals, forget = function(itemID)
        ns.AuctionForget(itemID)
        f:Refresh()
    end, note = function(price) return ns.Money(price) .. " or more" end,
    -- the least it may go for, chosen again from the prices there were
    edit = function(button, itemID)
        if not (MenuUtil and MenuUtil.CreateContextMenu) then return end
        local days, accept = ns.AuctionDays(itemID)
        local choices = ns.ApprovalChoices(ns.AdviceFor(itemID, select(11, C_Item.GetItemInfo(itemID))), days, ns.AuctionToday(), accept)
        MenuUtil.CreateContextMenu(button, function(_, root)
            root:CreateTitle("Approve it from")
            for _, c in ipairs(choices) do
                root:CreateRadio(c.label .. ": " .. ns.Money(c.price), function() return ns.AuctionApprovedPrice(itemID) == c.price end,
                    function()
                        -- (taken back meanwhile: a menu left open does not bring it back)
                        if ns.AuctionApprovedPrice(itemID) and ns.AuctionApprove(itemID, c.price) then f:Refresh() end
                    end)
            end
            if #choices == 0 then root:CreateTitle("No scan has a price of it.") end
        end)
    end })
    local function Field(y, label, fill, text)
        local name = ns.UI.Text(v, "GameFontNormal")
        name:SetPoint("TOPLEFT", 10, -(y + 5))
        name:SetText(label)
        local d = ns.UI.Dropdown(v, 190, fill, text)
        d:SetPoint("TOPRIGHT", -10, -y)
        return d
    end
    local function ModeText() return Mode(ns.db.ahPriceMode).label end
    v.mode = Field(8, "List for", function(_, root)
        for _, m in ipairs(ns.AH_PRICE_MODES) do
            local radio = root:CreateRadio(m.label, function() return ns.db.ahPriceMode == m.key end, function()
                ns.db.ahPriceMode = m.key
                ns.Fire("settings")
            end)
            ns.PriceModeTooltip(radio, m)
        end
    end, ModeText)
    v.time = Field(36, "Listed for", function(_, root)
        for key = 1, 3 do
            root:CreateRadio(DurationText(key), function() return (ns.db.ahDuration or 1) == key end, function()
                ns.db.ahDuration = key
                ns.Fire("settings")
            end)
        end
    end, function() return DurationText(ns.db.ahDuration or 1) end)
    v.share = Field(64, "Auction over vendor by", function(_, root)
        for _, n in ipairs(ns.AH_SHARES) do
            -- (what that is with the money you have now: owner, 0.1.365)
            root:CreateRadio(LeastOver(n) .. " (" .. n .. "%)", function() return ns.AHShare() == n end, function() ns.SetAHShare(n) end)
        end
    end, function() return LeastOver(ns.AHShare()) end)
    v.tips = ns.UI.Checkbox(v)
    v.tips:SetPoint("TOPLEFT", 8, -94)
    v.tips:SetScript("OnClick", function(self)
        ns.db.showAHPrice = self:GetChecked() and true or false
        ns.Fire("settings")
    end)
    local words = ns.UI.Text(v, "GameFontHighlight")
    words:SetPoint("LEFT", v.tips, "RIGHT", 4, 0)
    words:SetText("Auction prices in tooltips")
    local title = ns.UI.Text(v, "GameFontNormal")
    title:SetPoint("TOPLEFT", 10, -128)
    title:SetText("Approved items")
    f.settingsView = v
    return v
end

function ns.AuctionSummary()
    local mode = Mode(ns.db.ahPriceMode)
    return "List for: " .. (mode.short or mode.label) .. "\nListed for: " .. DurationText(ns.db.ahDuration or 1)
        .. "\nAuction: " .. LeastOver(ns.AHShare()) .. "+ over vendor price"
end

-- f = the companion, scan = the click on its scan button
function ns.AuctionPage(f, scan)
    local viewing = false
    -- (clicking through the approved ones must not run on into approving one you have not looked at: a pause before it)
    local ran, held, waited = false, 0, nil   -- (waited: one that looked approved until its price was looked up)
    local function Send(e)
        ran = e.approved == true
        return ns.AuctionPost(e, e.unit)
    end
    local function Post(item)
        if ns.AuctionToConfirm() then ns.AuctionConfirm() return end
        ns.AuctionTick(item.key, true)
        item.entry.ticked = true
        Send(item.entry)
    end
    ns.UI.SidePage(f, {
        views = "auction", rowOpens = true, line2 = true, section = "Price scan", showCurrent = true,
        height = 718,   -- (one by one has the price chart)
        summary = ns.AuctionSummary,
        button = { text = "Settings", click = function()
            viewing = true
            f:Refresh()
        end },
        words = { never = "Never sell...", skipTip = "Not posted this visit; next time it is offered again.", take = "Post it too", add = "Post" },
        tool = { text = "Scan Prices", width = 118, click = scan },
        tick = function(item, on) ns.AuctionTick(item.key, on) end,
        refresh = function() f:Refresh() end,
        view = View,
        pick = PickUp,
        one = { text = "Post", click = Post, label = function(item)
            return ns.AuctionToConfirm() and "Confirm post" or item.entry.approved and "Post" or "Post & approve"
        end },
        main = function()
            if ns.AuctionToConfirm() then ns.AuctionConfirm() return end
            local item = f:Current()
            if item and item.ticked then Send(item.entry) end
        end,
    })
    f:HookScript("OnHide", function() if not f.steppingAside then viewing = false end end)
    ns.UI.Tooltip(f.main, { "Post the one shown",
        "One click makes one auction (the game wants a click for each) and shows the next; the approved ones go first.",
        "Its price is approved once the auction is made: at that price or more it needs no review again, for less it does." })

    function f:Refresh()
        local queue, unpriced = ns.AuctionQueue()
        local known, now, later, unknown, count, total = {}, {}, {}, {}, 0, 0
        local function Item(e)
            return { key = e.guid, entry = e, link = e.link, itemID = e.itemID, icon = e.icon, quality = e.quality,
                count = e.count, name = e.name }
        end
        for _, e in ipairs(queue) do
            local item = Item(e)
            item.ticked, item.value, item.skipped = e.ticked, ns.Money(e.total), e.skipped
            local wait = e.advice.wait or 0
            -- (for as many as the price under it is for; orange: it would go for less now)
            local least = ns.AuctionApprovedPrice(e.itemID)
            item.over = least and (((e.approved or e.pending) and "|cff66cc66" or "|cffff9933")
                .. "Approved " .. ns.Money(least * e.count) .. "|r") or nil
            item.note = wait > 0 and not e.approved and ("Wait about " .. wait .. (wait == 1 and " day" or " days"))
                or e.count > 1 and (ns.Money(e.unit) .. " each") or nil
            table.insert(e.approved and known or wait > 0 and later or now, item)
            if e.ticked then count, total = count + 1, total + e.total end
        end
        for _, e in ipairs(unpriced) do
            local item = Item(e)
            item.note = "Not enough auctions seen yet"
            table.insert(unknown, item)
        end
        local approved = 0
        if viewing then
            local v = SettingsView(f)
            v.tips:SetChecked(ns.db.showAHPrice ~= false)
            approved = v:Fill()
            f:Cover(v, { main = function() ns.AuctionForgetAll() f:Refresh() end, back = function() viewing = false f:Refresh() end })
        else
            f:Cover(nil)
        end
        -- the approved ones first, so the button takes them click after click; one by one is for looking: there they come last
        local sections = { { title = "Sell now", items = now }, { title = "Worth waiting for", items = later },
            { title = "No price yet", items = unknown } }
        table.insert(sections, self:View() == "one" and #sections + 1 or 1, { title = "Approved, at your price or more", items = known })
        self:SetList(sections, "Nothing in your bags to sell here.")
        local item = self:Current()
        self.status:SetText(item and item.ticked == false and "Tick it to post it."
            or count > 0 and (count .. " to post: " .. ns.Money(total)) or "")
        local e = item and item.entry
        if e and e.pending and not viewing then ns.AuctionLookUp(e) end
        local busy = ns.AuctionPosting()
        local asked = ns.AuctionToConfirm()
        -- (not before its price is known: whether it is approved goes by that)
        if e and e.pending and e.approved then waited = e.guid end
        if not busy and e and not e.pending and (ran or waited == e.guid) then
            ran, waited = false, nil
            if not e.approved then
                held = GetTime() + HOLD
                C_Timer.After(HOLD, function() if f:IsVisible() then f:Refresh() end end)
            end
        end
        local hold = GetTime() < held and not (e and e.approved)
        self:SetMain(asked and "Confirm post" or busy and "Posting..." or e and not e.approved and "Post & approve"
            or "Post", asked ~= nil or not hold and e and item.ticked and ns.AuctionCanPost(e, e.unit) == nil)
        if asked then
            self.status:SetText("The game asks: " .. (asked.name or "it") .. " at " .. ns.Money(asked.unit) .. " each?")
        end
        if viewing then self:SetMain("Forget all", approved > 0) end
        -- (one by one: the card's Post, also for one worth waiting for)
        if self:View() == "one" and e then self.one:SetEnabled(asked ~= nil or e.unit ~= nil and not e.pending and not busy and not hold) end
    end

    local Soon = ns.Once(function() if f:IsVisible() then f:Refresh() end end)
    for _, event in ipairs({ "auctionPosted", "auctionPosting", "placesChanged", "settings" }) do ns.On(event, Soon) end
end
