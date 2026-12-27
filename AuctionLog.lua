--[[
Bag Buddy - your own auctions (owner, 2026-12-27): what was posted, when, for how long and at what price (by our button, by
your own hand in the game's Sell window or by another addon), and what came of it. The auction house says that in its
letters: read here as soon as the mailbox lists them, by their header and invoice only. No letter is opened (it would count
as read), taken or deleted.

BagBuddyDB.auctionLog[character] = { list = { auction }, letters = { [subject] = { when it runs out, ... } } }
an auction = { id, itemID, name, base (the name without "of the Bear"), unit (copper for one), bid, count, at (time posted),
  hours (nil: not known), market, sold (how many went), back (how many came back), soldAt (about when), due (sold, its money
  letter still to come), cancelled }
]]

local ADDON, ns = ...

local KEEP = 30 * 86400          -- how long an auction is kept
local LEARN = 14 * 86400         -- how long it says something about the price (as the scans)
local LETTER_DAYS = 30           -- an auction house letter lies in the mailbox this long: what is left of it says when it came
local MONEY_DELAY = 3600         -- the money of a sale comes an hour after it
local SAME_LETTER = 900          -- two looks at one letter agree on when it runs out, within this
local TOGETHER = 3600            -- posted within an hour at one price: one try, not twenty
local NEAR = 0.02                -- prices this close are one price

---------------------------------------------------------------------------
-- What is kept
---------------------------------------------------------------------------

local index   -- [itemID] = your auctions of it here, the latest first (nil: to be made again)

local function Log(key)
    ns.db.auctionLog = ns.db.auctionLog or {}
    local log = ns.db.auctionLog[key]
    if not log then
        log = { list = {}, letters = {} }
        ns.db.auctionLog[key] = log
    end
    return log
end

local function Market()
    if ns.AtNeutralAuctions and ns.AtNeutralAuctions() then return "Neutral" end
    return ns.AuctionKey and ns.AuctionKey() or nil
end

local function Prune(log, now)
    local list = {}
    for _, r in ipairs(log.list) do if now - r.at < KEEP then table.insert(list, r) end end
    log.list = list
    for subject, times in pairs(log.letters) do
        local left = {}
        for _, t in ipairs(times) do if t > now then table.insert(left, t) end end
        log.letters[subject] = #left > 0 and left or nil
    end
end

-- an auction was made: post = { itemID, name, base, unit, bid, count, hours }, id = the game's number for it
function ns.NoteAuction(post, id)
    local now = time()
    local log = Log(ns.CharKey())
    Prune(log, now)
    table.insert(log.list, { id = id, itemID = post.itemID, name = post.name, base = post.base, unit = post.unit, bid = post.bid,
        count = post.count, at = now, hours = post.hours, market = Market(), sold = 0, back = 0 })
    index = nil
end

local function Left(r) return r.cancelled and 0 or r.count - r.sold - r.back end

function ns.AuctionCancelled(id)
    if type(id) ~= "number" then return end
    for _, r in ipairs(Log(ns.CharKey()).list) do
        if r.id == id and Left(r) > 0 then r.cancelled, index = true, nil end
    end
end

-- (pure) what became of one: "sold", "back", "part" (some of it went, the rest came back), "out" (still listed),
-- "unknown" (its time is up, no letter of it seen yet) or "cancelled"
function ns.AuctionOutcome(r, now)
    if r.cancelled then return "cancelled" end
    if Left(r) <= 0 then return r.back == 0 and "sold" or r.sold == 0 and "back" or "part" end
    if not r.hours or now < r.at + r.hours * 3600 then return "out" end
    return "unknown"
end

---------------------------------------------------------------------------
-- The letters
---------------------------------------------------------------------------

-- (pure) the letters not counted yet. A letter has no number of its own: it is known by its subject and when it runs out,
-- and of equal ones as many are new as there are more of them than before
function ns.NewLetters(log, letters, now)
    local fresh, used = {}, {}
    for _, l in ipairs(letters) do
        local ends = now + l.daysLeft * 86400
        local known = log.letters[l.subject] or {}
        used[l.subject] = used[l.subject] or {}
        local best, off
        for i, t in ipairs(known) do
            local d = math.abs(t - ends)
            if not used[l.subject][i] and d <= SAME_LETTER and (not off or d < off) then best, off = i, d end
        end
        if not best then
            table.insert(known, ends)
            best = #known
            log.letters[l.subject] = known
            table.insert(fresh, l)
        end
        used[l.subject][best] = true
    end
    return fresh
end

local function Named(r, name) return name ~= nil and (r.name == name or r.base == name) end

-- about when it was sold, from when its money came; nil when that cannot be
local function SoldAt(r, l, now)
    local came = now - (LETTER_DAYS - l.daysLeft) * 86400 - MONEY_DELAY
    if came < r.at - 60 or came > r.at + (r.hours or 48) * 3600 + 600 then return nil end
    return math.max(r.at, math.floor(came))
end

-- (pure) counts one letter on the auction it is about, the oldest that fits; true when there is one.
-- l = { kind = "sold" | "pending" (sold, the money comes in an hour) | "back" | "cancelled", subject, daysLeft, name, itemID,
-- count, total (what was paid for all of it), money (what is in the letter: where the game gives no invoice) }
function ns.CountLetter(list, l, now)
    local function First(fits)
        local best
        for _, r in ipairs(list) do if fits(r) and (not best or r.at < best.at) then best = r end end
        return best
    end
    if l.kind == "sold" or l.kind == "pending" then
        local count, total = l.count, l.total
        local function Paid(r)
            if not Named(r, l.name) then return false end
            if total then
                return math.abs(r.unit * count - total) <= count or r.bid ~= nil and total >= r.bid and total < r.unit * count
            end
            -- (no invoice: the price less the cut, with some deposit)
            local whole = r.unit * r.count
            return l.money ~= nil and l.money >= whole * 0.94 and l.money <= whole * 1.3
        end
        if l.kind == "sold" then
            -- (counted already when the sale was announced: this is only its money)
            local r = First(function(r) return (r.due or 0) >= (count or r.count) and Paid(r) end)
            if r then
                r.due = r.due - (count or r.count)
                if r.due <= 0 then r.due = nil end
                r.soldAt = SoldAt(r, l, now) or r.soldAt
                return true
            end
        end
        local r = First(function(r) return Left(r) >= (count or r.count) and Paid(r) end)
        if not r then return false end
        count = count or r.count
        r.sold = r.sold + count
        if l.kind == "pending" then
            r.due = (r.due or 0) + count
        else
            r.soldAt = SoldAt(r, l, now)
        end
        return true
    end
    if not l.itemID or (l.count or 0) < 1 then return false end
    if l.kind == "cancelled" then
        local r = First(function(r) return r.itemID == l.itemID and r.cancelled == true end)
            or First(function(r) return r.itemID == l.itemID and Left(r) == l.count end)
        if r then r.cancelled = "letter" end
        return r ~= nil
    end
    local function Over(r) return r.itemID == l.itemID and (not r.hours or now >= r.at + r.hours * 3600 - 60) end
    local r = First(function(r) return Over(r) and Left(r) == l.count end)
    if not r then
        -- (fewer came back than were out: the rest was sold. Only where one auction can be meant)
        local n = 0
        r = First(function(r)
            local fits = Over(r) and Left(r) > l.count
            if fits then n = n + 1 end
            return fits
        end)
        if n ~= 1 then return false end
        r.sold = r.sold + Left(r) - l.count
    end
    r.back = r.back + l.count
    return true
end

-- the game's subject line ("Auction expired: %s") as a pattern
local function Pattern(global, english)
    local text = type(_G[global]) == "string" and _G[global] or english
    text = text:gsub("%%%d?%$?s", "\1"):gsub("%%%d?%$?d", "\2")
    text = text:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")
    return "^" .. text:gsub("\1", "(.+)"):gsub("\2", "%%d+") .. "$"
end

-- what the auction house's letters in the mailbox say; reads headers, invoices and attachments, opens none
local function Letters()
    local out = {}
    if not (GetInboxNumItems and GetInboxHeaderInfo) then return out end
    local sold = Pattern("AUCTION_SOLD_MAIL_SUBJECT", "Auction successful: %s")
    local expired = Pattern("AUCTION_EXPIRED_MAIL_SUBJECT", "Auction expired: %s")
    local removed = Pattern("AUCTION_REMOVED_MAIL_SUBJECT", "Auction cancelled: %s")
    for i = 1, GetInboxNumItems() or 0 do
        local _, _, _, subject, money, cod, daysLeft, _, _, returned, _, canReply = GetInboxHeaderInfo(i)
        if type(subject) == "string" and type(daysLeft) == "number" and not returned and not canReply and (cod or 0) == 0 then
            local l = { subject = subject, daysLeft = daysLeft }
            local kind, name, bid, count, _
            if GetInboxInvoiceInfo then kind, name, _, bid, _, _, _, _, _, _, count = GetInboxInvoiceInfo(i) end
            if kind == "seller" or kind == "seller_temp_invoice" then
                -- (bid is what was paid for all of it, as the game's own letter divides it)
                if name and type(bid) == "number" and bid > 0 then
                    l.kind, l.name, l.total = kind == "seller" and "sold" or "pending", name, bid
                    l.count = math.max(1, tonumber(count) or 1)
                end
            elseif not kind and subject:match(sold) and (money or 0) > 0 then
                l.kind, l.name, l.money = "sold", subject:match(sold):gsub(" %(%d+%)$", ""), money
            elseif not kind and (subject:match(expired) or subject:match(removed)) then
                local n, itemID = 0, nil
                for a = 1, _G.ATTACHMENTS_MAX_RECEIVE or 16 do
                    local _, id, _, stack = GetInboxItem(i, a)
                    if id and (not itemID or id == itemID) then itemID, n = id, n + (stack or 1) end
                end
                if itemID then
                    l.kind, l.itemID, l.count = subject:match(expired) and "back" or "cancelled", itemID, n
                end
            end
            if l.kind then table.insert(out, l) end
        end
    end
    return out
end

function ns.ReadAuctionLetters()
    if not (ns.Full() and ns.AuctionOn()) then return 0 end
    local letters = Letters()
    if #letters == 0 then return 0 end
    local now, n = time(), 0
    local log = Log(ns.CharKey())
    Prune(log, now)
    for _, l in ipairs(ns.NewLetters(log, letters, now)) do
        if ns.CountLetter(log.list, l, now) then n = n + 1 end
    end
    if n > 0 then
        index = nil
        ns.Fire("auctionPosted")
    end
    return n
end

local events = CreateFrame("Frame")
for _, event in ipairs({ "MAIL_INBOX_UPDATE", "AUCTION_CANCELED" }) do pcall(events.RegisterEvent, events, event) end
events:SetScript("OnEvent", function(_, event, id)
    if not ns.db then return end
    if event == "AUCTION_CANCELED" then ns.AuctionCancelled(id) else ns.ReadAuctionLetters() end
end)

---------------------------------------------------------------------------
-- What they say
---------------------------------------------------------------------------

-- your auctions of an item at this auction house, of all your characters, the latest first
function ns.OwnAuctions(itemID)
    if not index then
        index = {}
        local market = ns.AuctionKey and ns.AuctionKey()
        for _, log in pairs(ns.db.auctionLog or {}) do
            for _, r in ipairs(log.list or {}) do
                if r.market == market and r.itemID then
                    index[r.itemID] = index[r.itemID] or {}
                    table.insert(index[r.itemID], r)
                end
            end
        end
        for _, list in pairs(index) do table.sort(list, function(a, b) return a.at > b.at end) end
    end
    -- (a price key with a name, ns.PriceKey: yours of that very kind only)
    local id, name = itemID, nil
    if ns.PriceItem then id, name = ns.PriceItem(itemID) end
    if not name then return index[id] or {} end
    local out = {}
    for _, r in ipairs(index[id] or {}) do
        if r.name == name then table.insert(out, r) end
    end
    return out
end
ns.On("loaded", function() index = nil end)

-- (pure) what they teach: failed = the lowest price it came back at, with no later sale at that price or more; sold = the
-- highest price it went at, with nothing come back at that price or less since. list = the latest first
function ns.OwnEvidence(list, now)
    local tries = {}
    for i = #list, 1, -1 do
        local r = list[i]
        if now - r.at < LEARN and r.sold + r.back > 0 then
            local t = tries[#tries]
            if not (t and r.at - t.at < TOGETHER and math.abs(r.unit - t.unit) <= t.unit * NEAR) then
                t = { at = r.at, unit = r.unit, sold = 0, back = 0 }
                table.insert(tries, t)
            end
            t.sold, t.back = t.sold + r.sold, t.back + r.back
        end
    end
    local out = {}
    for _, t in ipairs(tries) do
        if t.sold >= t.back then
            if not out.sold or t.unit > out.sold then out.sold = t.unit end
            if out.failed and t.unit >= out.failed * (1 - NEAR) then out.failed = nil end
        else
            if not out.failed or t.unit < out.failed then out.failed = t.unit end
            if out.sold and out.sold >= t.unit * (1 - NEAR) then out.sold = nil end
        end
    end
    return out
end

-- the parts of a day, by the hour it was posted (your computer's clock)
local PARTS = { { "Night (0-6)", 0 }, { "Morning (6-12)", 6 }, { "Afternoon (12-18)", 12 }, { "Evening (18-24)", 18 } }

-- (pure but for the clock) how many went: { sold, back, minutes = the middle time a sale took, parts = { { name, sold, all } } }
function ns.OwnTotals(list)
    local out, waits, parts = { sold = 0, back = 0, parts = {} }, {}, {}
    for _, r in ipairs(list) do
        if r.sold + r.back > 0 then
            out.sold, out.back = out.sold + r.sold, out.back + r.back
            if r.soldAt then table.insert(waits, r.soldAt - r.at) end
            local p = math.floor((tonumber(date("%H", r.at)) or 0) / 6) + 1
            parts[p] = parts[p] or { 0, 0 }
            parts[p][1], parts[p][2] = parts[p][1] + r.sold, parts[p][2] + r.sold + r.back
        end
    end
    table.sort(waits)
    if #waits > 0 then out.minutes = math.floor(waits[math.floor((#waits + 1) / 2)] / 60 + 0.5) end
    for i, part in ipairs(PARTS) do
        if parts[i] then table.insert(out.parts, { part[1], parts[i][1], parts[i][2] }) end
    end
    return out
end

-- every auction of yours that is kept, for the totals over all items
function ns.AllOwnAuctions()
    local out = {}
    for _, log in pairs(ns.db.auctionLog or {}) do
        for _, r in ipairs(log.list or {}) do table.insert(out, r) end
    end
    return out
end

local function Minutes(m)
    if m < 90 then return math.max(1, m) .. " min" end
    return math.floor(m / 60 + 0.5) .. " hours"
end
ns.AuctionMinutes = Minutes

-- one in words: "Posted 26 Dec 18:20, up to 20:20: sold after about 40 min"
function ns.OwnAuctionText(r, now, howMany)
    local text = (howMany and howMany > 1 and howMany .. " auctions, posted " or "Posted ") .. date("%d %b %H:%M", r.at)
    if r.hours then text = text .. ", up to " .. date("%H:%M", r.at + r.hours * 3600) end
    local outcome = ns.AuctionOutcome(r, now)
    if outcome == "sold" then
        return text .. ": sold" .. (r.soldAt and " after about " .. Minutes(math.floor((r.soldAt - r.at) / 60 + 0.5)) or "")
    elseif outcome == "part" then return text .. ": " .. r.sold .. " of " .. r.count .. " sold, the rest came back"
    elseif outcome == "back" then return text .. ": not sold"
    elseif outcome == "out" then return text .. ": still listed" .. (r.sold > 0 and ", " .. r.sold .. " of " .. r.count .. " sold" or "") end
    return text .. ": over, its letter not seen yet"
end
