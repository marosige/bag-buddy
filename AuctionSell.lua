--[[
Bag Buddy - selling at the auction house. The prices (pure): from the days kept by the scans, what an auction is worth,
what to list it for, and whether it pays to wait. The posting itself is the player's click: the game asks one click for
every auction, so the window offers the next item with its price filled in and posts it when you press the button.
Nothing is posted, cancelled or bought by itself.
]]

local ADDON, ns = ...

local HALF_LIFE = 3           -- days (as the scans' own estimate)
local CUT = 0.05              -- what the auction house keeps
local CAP_OVER_TODAY = 1.10   -- over today's cheap end only as far as the average says, and at most a tenth
local CAP_OVER_USUAL = 1.50
local WAIT_GAP, WAIT_DONE, WAIT_MAX = 0.12, 0.05, 7   -- a price this far under the usual one is worth waiting for, until it is this close, days at most

ns.AH_PRICE_MODES = {
    { key = "smart", label = "Recommended price", about = "The average price, not far over today's." },
    { key = "cheapest", label = "Just under the cheapest", short = "Under cheapest", about = "1 copper under the cheapest auction there is now, looked up before you post. Never under what a vendor pays." },
    { key = "auto", label = "Average price", about = "What it has sold for in your scans." },
    { key = "plus5", label = "Average +5%", about = "A little dearer: slower to sell." },
    { key = "plus10", label = "Average +10%", about = "Dearer: slower to sell." },
    { key = "plus25", label = "Average +25%", about = "Much dearer: for what can wait." },
}

local function Mode(key)
    for _, m in ipairs(ns.AH_PRICE_MODES) do if m.key == key then return m end end
    return ns.AH_PRICE_MODES[1]
end

local function Round(n) return math.floor(n + 0.5) end

-- the weighted median of { p, w } (heavier weight to the recent)
local function Median(pts)
    if #pts == 0 then return nil end
    table.sort(pts, function(a, b) return a.p < b.p end)
    local sum = 0
    for _, q in ipairs(pts) do sum = sum + q.w end
    local acc = 0
    for _, q in ipairs(pts) do
        acc = acc + q.w
        if acc >= sum / 2 then return q.p end
    end
    return pts[#pts].p
end

-- (pure) what the days kept say of one item. days = { [day] = { unit price, auctions, evidence } }, today = the day number,
-- accept(price) = a price that counts (nil: all), vendor = what a vendor pays for one (the lowest you will list under)
-- -> { usual, now, smart, wait = days or 0, waitPrice, why = { lines }, days = how many days count } or nil
function ns.PriceAdvice(days, today, accept, vendor)
    if not days then return nil end
    local estimate = ns.EstimatePrice(days, today, accept, true)
    if not estimate then return nil end
    local prices, now = {}, nil
    local counted = 0
    for day, rec in pairs(days) do
        local age = today - day
        if age >= 0 and (rec[1] or 0) > 0 and (not accept or accept(rec[1])) then
            counted = counted + 1
            local w = 0.5 ^ (age / HALF_LIFE)
            if age == 0 then now = rec[1] end
            if age > 0 then table.insert(prices, { p = rec[1], w = w }) end
        end
    end
    local usual = Median(prices) or estimate
    local out = { usual = usual, estimate = estimate, now = now, days = counted, why = {} }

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
    if now and counted >= 3 and usual > 0 then
        local gap = (usual - now) / usual
        if gap >= WAIT_GAP then
            local d = math.ceil(HALF_LIFE * math.log(gap / WAIT_DONE) / math.log(2))
            out.wait = math.max(1, math.min(WAIT_MAX, d))
            out.waitPrice = Round(usual * (1 - WAIT_DONE))
            table.insert(why, string.format("Today's price is %.0f%% under the average.", gap * 100))
        elseif gap <= -WAIT_GAP then
            table.insert(why, string.format("Today's price is %.0f%% over the average: a good day to sell.", -gap * 100))
        end
    end
    if counted < 3 then table.insert(why, "Only " .. counted .. " day" .. (counted == 1 and "" or "s") .. " of scans: a rough price.") end
    return out
end

-- (pure) what to list one for: a key of ns.AH_PRICE_MODES; never under what a vendor pays after the cut.
-- live = what was looked up for "cheapest": { price = the cheapest now or nil when there is none, own = it is yours };
-- without one the recommended price stands in (nothing is posted at it: ns.AuctionCanPost)
function ns.ListingPrice(advice, mode, vendor, live)
    if not advice then return nil end
    local price
    if mode == "cheapest" then
        if live and live.price then price = live.own and live.price or live.price - 1
        elseif live then price = advice.estimate
        else price = advice.smart end
    elseif mode == "plus25" then price = advice.estimate * 1.25
    elseif mode == "plus5" then price = advice.estimate * 1.05
    elseif mode == "plus10" then price = advice.estimate * 1.10
    elseif mode == "auto" then price = advice.estimate
    else price = advice.smart end
    price = Round(price)
    if vendor and vendor > 0 then price = math.max(price, math.ceil(vendor / (1 - CUT))) end
    return math.max(1, price)
end

function ns.AdviceFor(itemID, vendor)
    local days, accept = ns.AuctionDays(itemID)
    if not days then return nil end
    return ns.PriceAdvice(days, ns.AuctionToday(), accept, vendor)
end

-- "Wait 3 days: about 1g 20s" / "Sell now"
function ns.WaitText(advice)
    if not advice then return "No scans of it yet" end
    if (advice.wait or 0) > 0 then
        return "Wait about " .. advice.wait .. (advice.wait == 1 and " day" or " days") .. ": the average " .. ns.Money(advice.waitPrice)
    end
    return "Sell now"
end

---------------------------------------------------------------------------
-- What there is to post, and the post
---------------------------------------------------------------------------

-- for this visit: choice[guid] = your own tick (nil: the advice decides), sent[guid] = posted already;
-- posting = the one sent, waiting for the game's answer
local choice, sent, posting = {}, {}, nil

local function PlayerGUID()
    local ok, guid = pcall(UnitGUID, "player")
    return ok and type(guid) == "string" and guid ~= "" and guid or nil
end

local function Approvals()
    local key = PlayerGUID()
    if not key then return nil end
    ns.db.ahApproved = ns.db.ahApproved or {}
    ns.db.ahApproved[key] = ns.db.ahApproved[key] or {}
    return ns.db.ahApproved[key]
end

function ns.AuctionApproved(itemID)
    local a = Approvals()
    return a and a[itemID] == true or false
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

function ns.AuctionTick(guid, on) choice[guid] = on and true or false end

---------------------------------------------------------------------------
-- The cheapest auction now (mode "cheapest"): one search for the item looked at, kept a minute
---------------------------------------------------------------------------

local LIVE_KEEP, LIVE_TIMEOUT, LIVE_AGAIN = 60, 5, 10
local live, failed, asking = {}, {}, nil   -- [link] = { price, own, at }; [link] = when a search went unanswered

local function Cheapest()
    return ns.db.ahPriceMode == "cheapest"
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
    local ah = C_AuctionHouse
    if not (ah and ah.SendSearchQuery and ah.GetItemKeyFromItem and ItemLocation) then return false end
    if ah.IsThrottledMessageSystemReady and not ah.IsThrottledMessageSystemReady() then
        C_Timer.After(0.5, function() ns.Fire("auctionPosted") end)
        return false
    end
    local location = ItemLocation:CreateFromBagAndSlot(e.bag, e.slot)
    local ok, itemKey = pcall(ah.GetItemKeyFromItem, location)
    if not ok or not itemKey then return false end
    local order = Enum and Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Buyout
    local mine = { link = e.link, itemID = e.itemID, key = itemKey }
    asking = mine
    if not pcall(ah.SendSearchQuery, itemKey, order and { { sortOrder = order, reverseSort = false } } or {}, false) then
        asking = nil
        return false
    end
    C_Timer.After(LIVE_TIMEOUT, function()
        if asking ~= mine then return end
        asking = nil
        failed[mine.link] = GetTime()
        ns.Fire("auctionPosted")
    end)
    return true
end

local function Found(commodity, what)
    local a = asking
    if not a then return end
    local ah, price, own = C_AuctionHouse, nil, false
    if commodity then
        if what ~= a.itemID then return end
        local r = (ah.GetNumCommoditySearchResults(a.itemID) or 0) > 0 and ah.GetCommoditySearchResultInfo(a.itemID, 1)
        if r then price, own = r.unitPrice, r.containsOwnerItem and true or false end
    else
        if type(what) == "table" and what.itemID ~= a.itemID then return end
        for i = 1, ah.GetNumItemSearchResults(a.key) or 0 do
            local r = ah.GetItemSearchResultInfo(a.key, i)
            local each = r and r.buyoutAmount and math.floor(r.buyoutAmount / math.max(1, r.quantity or 1))
            if each and (not price or each < price) then price, own = each, r.containsOwnerItem and true or false end
        end
    end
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

-- what a price came from, for the tooltip on its choice in the settings; e = the item looked at (or nil)
function ns.PriceExplain(key, e)
    if key ~= "smart" and key ~= "auto" then return nil end
    local advice = e and e.advice
    if not advice then
        return { key == "smart" and "The average price of your scans, at most a little over today's."
            or "From your scans: recent days count more, odd days are left out." }
    end
    local average = "From " .. advice.days .. (advice.days == 1 and " day" or " days")
        .. " of scans: recent days count more, odd days are left out."
    if key == "auto" then
        return { (e.name or "This item") .. ": " .. ns.Money(ns.ListingPrice(advice, "auto", e.vendor)) .. " each", average }
    end
    local lines = { (e.name or "This item") .. ": " .. ns.Money(ns.ListingPrice(advice, "smart", e.vendor)) .. " each",
        "Starts from the average: " .. ns.Money(math.floor(advice.estimate + 0.5)), average }
    for _, line in ipairs(advice.calc or {}) do table.insert(lines, line) end
    if #(advice.calc or {}) == 0 then table.insert(lines, "Nothing moves it today.") end
    return lines
end

function ns.PriceModeTooltip(radio, mode, current)
    if type(radio) ~= "table" or not radio.SetTooltip then return end
    radio:SetTooltip(function(tip)
        tip:SetText(mode.label)
        for _, line in ipairs(ns.PriceExplain(mode.key, current and current()) or { mode.about }) do
            tip:AddLine(line, 1, 1, 1, true)
        end
    end)
end

-- the stacks of your bags decided for the auction house, the most valuable first; the ones no scan has a price for apart.
-- ticked = it goes: your tick, else what is not worth waiting for
function ns.AuctionQueue()
    local list, unpriced = {}, {}
    for _, e in ipairs(ns.EvaluateCarried()) do
        if e.place == "sell" and e.sellTo == "ah" then
            local advice = ns.AdviceFor(e.itemID, e.f.price)
            local found = Cheapest() and ns.LivePrice(e.link) or nil
            local unit = ns.ListingPrice(advice, ns.db.ahPriceMode, e.f.price, found)
            local identity = ns.SlotIdentity(e.bag, e.slot)
            if identity and identity.itemID == e.itemID and not sent[identity.guid] then
                local ticked = choice[identity.guid]
                if ticked == nil then ticked = unit ~= nil and (advice.wait or 0) == 0 end
                table.insert(unit and list or unpriced, { bag = e.bag, slot = e.slot, itemID = e.itemID, count = identity.count, link = identity.link,
                    guid = identity.guid, icon = e.icon, quality = e.quality, name = e.f.name, vendor = e.f.price or 0, skipped = choice[identity.guid] == false,
                    unit = unit, total = unit and unit * identity.count, advice = advice, identity = identity,
                    character = ns.CharKey(), ticked = ticked and unit ~= nil,
                    live = found, pending = Cheapest() and unit ~= nil and not found })
            end
        end
    end
    table.sort(list, function(a, b)
        if a.total ~= b.total then return a.total > b.total end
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
    if not ns.SameSlot(e.identity, e.bag, e.slot) then return "The stack changed." end
    local current = ns.PlaceOf(e.bag, e.slot)
    if not current or current.itemID ~= e.itemID or current.place ~= "sell" or current.sellTo ~= "ah" then
        return "It is not for the auction house any more."
    end
    if ns.OnProtectingList and select(2, pcall(ns.OnProtectingList, e.itemID, e.link, e.bag, e.slot)) ~= false then
        return "A list of yours keeps it."
    end
    if not ns.CheckedQuestInUse or ns.CheckedQuestInUse(e.bag, e.slot, e.itemID, e.name) ~= false then
        return "A quest may need it."
    end
    if not unit or unit < 1 or unit * e.count > 1e9 * 10000 then return "No price." end
    if Cheapest() then
        local found = ns.LivePrice(e.link)
        if not found then return "Looking up the cheapest auction." end
        if unit ~= ns.ListingPrice(e.advice, "cheapest", e.vendor, found) then return "The price changed: look again." end
    end
    return nil
end

-- the game's answer to a post: made (its kind is approved from now on) or not (it is in the list again)
local function Answered(created)
    local p = posting
    if not p then return end
    posting = nil
    if created and p.approve then
        local a = Approvals()
        if a then a[p.itemID] = true end
    end
    if not created then sent[p.guid] = nil end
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
        if Cheapest() and not ns.LivePrice(e.link) then ns.AuctionLookUp(e) end
        ns.Print(why)
        return false
    end
    local location = ItemLocation and ItemLocation:CreateFromBagAndSlot(e.bag, e.slot)
    if not location or (location.IsValid and not location:IsValid()) then return false end
    duration = duration or ns.db.ahDuration or 1
    local commodity = false
    if C_AuctionHouse.GetItemCommodityStatus then
        -- (Blizzard's API documentation: Unknown = 0, Item = 1, Commodity = 2; it was read the other way round, so a
        -- stacking item was posted as a single one and refused)
        local kinds = Enum and Enum.ItemCommodityStatus
        local ok, status = pcall(C_AuctionHouse.GetItemCommodityStatus, location)
        commodity = ok and status == (kinds and kinds.Commodity or 2)
    end
    local ok, confirm, again
    if commodity and C_AuctionHouse.PostCommodity then
        ok, confirm = pcall(C_AuctionHouse.PostCommodity, location, duration, e.count, unit)
        again = function() C_AuctionHouse.ConfirmPostCommodity(location, duration, e.count, unit) end
    else
        ok, confirm = pcall(C_AuctionHouse.PostItem, location, duration, e.count, nil, unit * e.count)
        again = function() C_AuctionHouse.ConfirmPostItem(location, duration, e.count, nil, unit * e.count) end
    end
    if not ok then
        ns.Print("the auction could not be posted.")
        if geterrorhandler then geterrorhandler()(confirm) end
        return false
    end
    posting = { guid = e.guid, itemID = e.itemID, at = GetTime(), approve = not ns.AuctionApproved(e.itemID) }
    if confirm == true then
        -- (the game wants a second click for this price: nothing is posted before it)
        posting.confirm, posting.name, posting.unit = again, e.name, unit
        Forget(30)
    else
        sent[e.guid] = true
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
    sent[p.guid] = true
    Forget(6)
    if ns.Fire then ns.Fire("auctionPosting") end
    return true
end

local events = CreateFrame("Frame")
for _, event in ipairs({ "AUCTION_HOUSE_AUCTION_CREATED", "AUCTION_HOUSE_CLOSED", "UI_ERROR_MESSAGE",
    "AUCTION_HOUSE_POST_ERROR", "AUCTION_HOUSE_SHOW_ERROR" }) do
    pcall(events.RegisterEvent, events, event)
end
events:SetScript("OnEvent", function(_, event, _, message)
    if event == "AUCTION_HOUSE_CLOSED" then choice, sent, posting = {}, {}, nil return end
    if not posting then return end
    if event == "AUCTION_HOUSE_AUCTION_CREATED" then Answered(true)
    elseif event == "AUCTION_HOUSE_POST_ERROR" or event == "AUCTION_HOUSE_SHOW_ERROR"
        or event == "UI_ERROR_MESSAGE" and GetTime() - posting.at < 2 then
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

local function DurationText(key)
    return _G["AUCTION_DURATION_" .. ({ "ONE", "TWO", "THREE" })[key]] or ("Time " .. key)
end

local function View(item)
    local e, rows = item.entry, {}
    local function Price(label, each) table.insert(rows, ns.UI.PriceRow(label, each, e.count)) end
    if e.vendor > 0 then Price("A vendor pays", e.vendor) end
    if not e.unit then
        return { sub = "No price for it yet", rows = rows, notes = { "No scan has seen enough auctions of it. Scan prices, or list it yourself." } }
    end
    Price("Average price", e.advice.usual)
    if e.advice.now then Price("Today", e.advice.now) end
    if e.pending then
        table.insert(rows, { "Listed for", "Looking up..." })
    else
        Price("Listed for", e.unit)
    end
    local duration = ns.db.ahDuration or 1
    local deposit = Deposit(e, duration)
    if deposit then table.insert(rows, { "Deposit, " .. DurationText(duration), ns.Money(deposit) }) end
    local first = e.live and (not e.live.price and "No auction of it now: the average price."
        or e.live.own and "The cheapest one is yours: the same price." or ("The cheapest now: " .. ns.Money(e.live.price) .. " each."))
    return { sub = ns.WaitText(e.advice), rows = rows, notes = { first or e.advice.why[1], first and e.advice.why[1] or e.advice.why[2] } }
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
    local function Looked()
        local item = f:Current()
        return item and item.entry
    end
    v.mode = Field(8, "List for", function(_, root)
        for _, m in ipairs(ns.AH_PRICE_MODES) do
            local radio = root:CreateRadio(m.label, function() return ns.db.ahPriceMode == m.key end, function()
                ns.db.ahPriceMode = m.key
                ns.Fire("settings")
            end)
            ns.PriceModeTooltip(radio, m, Looked)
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
    return "List for: " .. (mode.short or mode.label) .. ", " .. DurationText(ns.db.ahDuration or 1)
        .. "\nAuction: " .. LeastOver(ns.AHShare()) .. "+ over vendor price"
end

-- f = the companion, scan = the click on its scan button
function ns.AuctionPage(f, scan)
    local viewing = false
    local function Post(item)
        if ns.AuctionToConfirm() then ns.AuctionConfirm() return end
        ns.AuctionTick(item.key, true)
        item.entry.ticked = true
        ns.AuctionPost(item.entry, item.entry.unit)
    end
    ns.UI.SidePage(f, {
        views = "auction", line2 = true, section = "Price scan", showCurrent = true,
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
        one = { text = "Post", click = Post, label = function(item)
            return ns.AuctionToConfirm() and "Confirm post" or ns.AuctionApproved(item.itemID) and "Post" or "Post & approve"
        end },
        main = function()
            if ns.AuctionToConfirm() then ns.AuctionConfirm() return end
            local item = f:Current()
            if item and item.ticked then ns.AuctionPost(item.entry, item.entry.unit) end
        end,
    })
    f:HookScript("OnHide", function() if not f.steppingAside then viewing = false end end)
    ns.UI.Tooltip(f.main, { "Post the one shown",
        "One click makes one auction (the game wants a click for each) and shows the next. A new kind is approved for this character once its auction is made." })

    function f:Refresh()
        local queue, unpriced = ns.AuctionQueue()
        local now, later, unknown, count, total = {}, {}, {}, 0, 0
        local function Item(e)
            return { key = e.guid, entry = e, link = e.link, itemID = e.itemID, icon = e.icon, quality = e.quality,
                count = e.count, name = e.name }
        end
        for _, e in ipairs(queue) do
            local item = Item(e)
            item.ticked, item.value, item.skipped = e.ticked, ns.Money(e.total), e.skipped
            local wait = e.advice.wait or 0
            item.note = wait > 0 and ("Wait about " .. wait .. (wait == 1 and " day" or " days"))
                or e.count > 1 and (ns.Money(e.unit) .. " each") or nil
            table.insert(wait > 0 and later or now, item)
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
        self:SetList({ { title = "Sell now", items = now }, { title = "Worth waiting for", items = later },
            { title = "No price yet", items = unknown } }, "Nothing in your bags to sell here.")
        local item = self:Current()
        self.status:SetText(item and item.ticked == false and "Tick it to post it."
            or count > 0 and (count .. " to post: " .. ns.Money(total)) or "")
        local e = item and item.entry
        if e and e.pending and not viewing then ns.AuctionLookUp(e) end
        local busy = ns.AuctionPosting()
        local asked = ns.AuctionToConfirm()
        self:SetMain(asked and "Confirm post" or busy and "Posting..." or e and not ns.AuctionApproved(e.itemID) and "Post & approve"
            or "Post", asked ~= nil or e and item.ticked and ns.AuctionCanPost(e, e.unit) == nil)
        if asked then
            self.status:SetText("The game asks: " .. (asked.name or "it") .. " at " .. ns.Money(asked.unit) .. " each?")
        end
        if viewing then self:SetMain("Forget all", approved > 0) end
        -- (one by one: the card's Post, also for one worth waiting for)
        if self:View() == "one" and e then self.one:SetEnabled(asked ~= nil or e.unit ~= nil and not e.pending and not busy) end
    end

    local Soon = ns.Once(function() if f:IsVisible() then f:Refresh() end end)
    for _, event in ipairs({ "auctionPosted", "auctionPosting", "placesChanged", "settings" }) do ns.On(event, Soon) end
end
