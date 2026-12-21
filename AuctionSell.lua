--[[
Bag Buddy - selling at the auction house. The prices (pure): from the days kept by the scans, what an auction is worth,
what to list it for, and whether it pays to wait. The posting itself is the player's click: the game asks one click for
every auction, so the window offers the next item with its price filled in and posts it when you press the button.
Nothing is posted, cancelled or bought by itself.
]]

local ADDON, ns = ...

local HALF_LIFE = 3           -- days (as the scans' own estimate)
local CUT = 0.05              -- what the auction house keeps
local PRESSURE = 0.25         -- how much of a crowded or an empty market the price follows (an exponent)
local PRESSURE_MIN, PRESSURE_MAX = 0.92, 1.12
local CAP_OVER_TODAY = 1.10   -- never more than a tenth over the cheap end of today's market
local CAP_OVER_USUAL = 1.50
local WAIT_GAP, WAIT_DONE, WAIT_MAX = 0.12, 0.05, 7   -- a price this far under the usual one is worth waiting for, until it is this close, days at most

ns.AH_PRICE_MODES = {
    { key = "smart", label = "Smart price", about = "Bag Buddy's own: the usual price, moved by how crowded the market is now, never over what today's cheapest asks by much, never under what a vendor pays." },
    { key = "auto", label = "The usual price", about = "What the scans say it usually sells for, as the tooltip shows it." },
    { key = "plus5", label = "5% over the usual", about = "A little above the usual price: slower, a little more." },
    { key = "plus10", label = "10% over the usual", about = "Well above the usual price: for what you can wait for." },
}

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
-- -> { usual, now, smart, supply, usualSupply, wait = days or 0, waitPrice, why = { lines }, days = how many days count } or nil
function ns.PriceAdvice(days, today, accept, vendor)
    if not days then return nil end
    local estimate = ns.EstimatePrice(days, today, accept, true)
    if not estimate then return nil end
    local prices, supplies, now, nowSupply = {}, {}, nil, nil
    local counted = 0
    for day, rec in pairs(days) do
        local age = today - day
        if age >= 0 and (rec[1] or 0) > 0 and (not accept or accept(rec[1])) then
            counted = counted + 1
            local w = 0.5 ^ (age / HALF_LIFE)
            if age == 0 then now, nowSupply = rec[1], rec[2] end
            if age > 0 then
                table.insert(prices, { p = rec[1], w = w })
                if rec[2] then table.insert(supplies, { p = rec[2], w = w }) end
            end
        end
    end
    local usual = Median(prices) or estimate
    local usualSupply = Median(supplies)
    local out = { usual = usual, estimate = estimate, now = now, supply = nowSupply, usualSupply = usualSupply, days = counted, why = {} }

    -- the smart price: the estimate, moved by the crowd (twice the usual number of auctions: a little less, half of them: a
    -- little more), held near what today's cheap end asks and never under what a vendor pays after the cut
    local smart, why = estimate, out.why
    if nowSupply and usualSupply and usualSupply > 0 and nowSupply > 0 then
        local ratio = math.max(0.25, math.min(4, nowSupply / usualSupply))
        local factor = math.max(PRESSURE_MIN, math.min(PRESSURE_MAX, (1 / ratio) ^ PRESSURE))
        if factor ~= 1 then
            smart = smart * factor
            table.insert(why, ratio > 1 and string.format("%.0f%% more auctions than usual: a little lower.", (ratio - 1) * 100)
                or string.format("%.0f%% fewer auctions than usual: a little higher.", (1 - ratio) * 100))
        end
    end
    if now and smart > now * CAP_OVER_TODAY then
        smart = now * CAP_OVER_TODAY
        table.insert(why, "Today's cheapest asks less: held near it.")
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

    -- whether to wait: today's cheap end well under the usual one is likely to come back; half the gap closes in a half-life
    out.wait, out.waitPrice = 0, nil
    if now and counted >= 3 and usual > 0 then
        local gap = (usual - now) / usual
        if gap >= WAIT_GAP then
            local d = math.ceil(HALF_LIFE * math.log(gap / WAIT_DONE) / math.log(2))
            out.wait = math.max(1, math.min(WAIT_MAX, d))
            out.waitPrice = Round(usual * (1 - WAIT_DONE))
            table.insert(why, string.format("Today's price is %.0f%% under the usual one.", gap * 100))
        elseif gap <= -WAIT_GAP then
            table.insert(why, string.format("Today's price is %.0f%% over the usual one: a good day to sell.", -gap * 100))
        end
    end
    if counted < 3 then table.insert(why, "Only " .. counted .. " day" .. (counted == 1 and "" or "s") .. " of scans: a rough price.") end
    return out
end

-- (pure) what to list one for: mode "smart" | "auto" | "plus5" | "plus10"; never under what a vendor pays after the cut
function ns.ListingPrice(advice, mode, vendor)
    if not advice then return nil end
    local price
    if mode == "plus5" then price = advice.estimate * 1.05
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
        return "Wait about " .. advice.wait .. (advice.wait == 1 and " day" or " days") .. ": the usual " .. ns.Money(advice.waitPrice)
    end
    return "Sell now"
end

---------------------------------------------------------------------------
-- What there is to post, and the post
---------------------------------------------------------------------------

local skipped, posting = {}, nil     -- skipped: this visit; posting: the one sent, waiting for the game's answer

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

function ns.AuctionSkip(guid) skipped[guid] = true end
function ns.AuctionUnskipAll() skipped = {} end

-- the stacks of your bags decided for the auction house that have a price, the most valuable first
function ns.AuctionQueue()
    local list = {}
    for _, e in ipairs(ns.EvaluateCarried()) do
        if e.place == "sell" and e.sellTo == "ah" then
            local advice = ns.AdviceFor(e.itemID, e.f.price)
            local unit = ns.ListingPrice(advice, ns.db.ahPriceMode, e.f.price)
            local identity = unit and ns.SlotIdentity(e.bag, e.slot)
            if unit and identity and identity.itemID == e.itemID then
                table.insert(list, { bag = e.bag, slot = e.slot, itemID = e.itemID, count = identity.count, link = identity.link,
                    guid = identity.guid, icon = e.icon, quality = e.quality, name = e.f.name, vendor = e.f.price or 0,
                    unit = unit, total = unit * identity.count, advice = advice, identity = identity,
                    character = ns.CharKey(), skipped = skipped[identity.guid] or nil })
            end
        end
    end
    table.sort(list, function(a, b)
        if a.total ~= b.total then return a.total > b.total end
        return a.guid < b.guid
    end)
    return list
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
    return nil
end

-- the click: posts the stack at the price, the game answers with an event (or not)
function ns.AuctionPost(e, unit, duration)
    local why = ns.AuctionCanPost(e, unit)
    if why then ns.Print(why) return false end
    local location = ItemLocation and ItemLocation:CreateFromBagAndSlot(e.bag, e.slot)
    if not location or (location.IsValid and not location:IsValid()) then return false end
    duration = duration or ns.db.ahDuration or 1
    local commodity = false
    if C_AuctionHouse.GetItemCommodityStatus and Enum and Enum.ItemCommodityStatus then
        local ok, status = pcall(C_AuctionHouse.GetItemCommodityStatus, location)
        commodity = ok and status == Enum.ItemCommodityStatus.Item
    end
    local ok, err
    if commodity and C_AuctionHouse.PostCommodity then
        ok, err = pcall(C_AuctionHouse.PostCommodity, location, duration, e.count, unit)
    else
        ok, err = pcall(C_AuctionHouse.PostItem, location, duration, e.count, nil, unit * e.count)
    end
    if not ok then
        ns.Print("the auction could not be posted.")
        if geterrorhandler then geterrorhandler()(err) end
        return false
    end
    posting = { guid = e.guid, itemID = e.itemID, at = GetTime(), approve = not ns.AuctionApproved(e.itemID) }
    ns.AuctionUnskipAll()
    skipped[e.guid] = true
    -- (a post the game never answers: free again after a few seconds)
    local sent = posting
    C_Timer.After(6, function() if posting == sent then Answered(false) end end)
    if ns.Fire then ns.Fire("auctionPosting") end
    return true
end

function ns.AuctionPosting() return posting ~= nil end

local function Answered(created)
    local p = posting
    if not p then return end
    posting = nil
    if created and p.approve then
        local a = Approvals()
        if a then a[p.itemID] = true end
    end
    if ns.Fire then ns.Fire("auctionPosted", created) end
end

local events = CreateFrame("Frame")
for _, event in ipairs({ "AUCTION_HOUSE_AUCTION_CREATED", "AUCTION_HOUSE_CLOSED", "UI_ERROR_MESSAGE" }) do
    pcall(events.RegisterEvent, events, event)
end
events:SetScript("OnEvent", function(_, event)
    if not posting then return end
    if event == "AUCTION_HOUSE_AUCTION_CREATED" then Answered(true)
    elseif event == "AUCTION_HOUSE_CLOSED" then posting = nil skipped = {}
    elseif event == "UI_ERROR_MESSAGE" and GetTime() - posting.at < 2 then Answered(false) end
end)

---------------------------------------------------------------------------
-- The sale section of the auction house's companion
---------------------------------------------------------------------------

local ROW_H, SHOWN = 30, 6

-- the deposit the game asks, when it says (nil: not known)
local function Deposit(e, duration)
    if not (ItemLocation and C_AuctionHouse and C_AuctionHouse.CalculateItemDeposit) then return nil end
    local location = ItemLocation:CreateFromBagAndSlot(e.bag, e.slot)
    local ok, deposit = pcall(C_AuctionHouse.CalculateItemDeposit, location, duration, e.count)
    if ok and type(deposit) == "number" then return deposit end
    return nil
end

function ns.BuildAuctionSale(window, anchor, width)
    local s = CreateFrame("Frame", nil, window)
    s:SetWidth(width)
    s:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -10)
    s.title = ns.UI.Text(s, "GameFontNormal")
    s.title:SetPoint("TOPLEFT", 0, 0)
    s.sum = ns.UI.Text(s, "GameFontHighlightSmall")
    s.sum:SetJustifyH("LEFT")
    s.card = ns.SellCard(s, width, 330)
    s.card:SetPoint("TOPLEFT", s.title, "BOTTOMLEFT", 0, -6)
    s.post = ns.UI.Button(s, "Post", 210, 24)
    s.skip = ns.UI.Button(s, "Skip", 60, 24)
    s.keep = ns.UI.Button(s, "Put on a list", 106, 24)
    s.skip:SetPoint("LEFT", s.post, "RIGHT", 4, 0)
    s.keep:SetPoint("LEFT", s.skip, "RIGHT", 4, 0)
    s.sum:SetPoint("TOPLEFT", s.post, "BOTTOMLEFT", 2, -6)
    s.queue = CreateFrame("Frame", nil, s)
    s.queue:SetWidth(width)
    s.rows = ns.UI.Pool(function()
        local row = ns.UI.Row(s.queue, ROW_H)
        row.item = ns.UI.ItemIcon(row, 22)
        row.item:SetPoint("LEFT", 4, 0)
        row.item:EnableMouse(false)
        row.value = ns.UI.Text(row, "GameFontHighlightSmall")
        row.value:SetPoint("RIGHT", -6, 0)
        row.value:SetJustifyH("RIGHT")
        row.name = ns.UI.Text(row, "GameFontHighlightSmall")
        row.name:SetPoint("LEFT", row.item, "RIGHT", 6, 0)
        row.name:SetPoint("RIGHT", row.value, "LEFT", -6, 0)
        row:SetScript("OnClick", function(self)
            if self.entry then s.pick = self.entry.guid s:Refresh() end
        end)
        -- (owner, 2026-12-21: the items have a tooltip here)
        ns.UI.Tooltip(row, function(tip, self)
            local link = self.entry and self.entry.link
            if link then tip:SetHyperlink(link) end
        end)
        return row
    end)
    s.more = ns.UI.Text(s.queue, "GameFontDisableSmall")

    function s:Current(queue)
        for _, e in ipairs(queue) do if e.guid == self.pick and not e.skipped then return e end end
        for _, e in ipairs(queue) do if not e.skipped then return e end end
    end

    function s:Refresh()
        if not self:IsVisible() and not self.measure then return end
        local queue = ns.AuctionQueue()
        local total, left = 0, 0
        for _, e in ipairs(queue) do
            if not e.skipped then total, left = total + e.total, left + 1 end
        end
        self.title:SetText("Sell")
        self.sum:SetText(#queue == 0 and "" or (left .. " to post: about " .. ns.Money(total)))
        local cur = self:Current(queue)
        self.cur = cur
        local y = 0
        if cur then
            local a = cur.advice
            local duration = ns.db.ahDuration or 1
            local deposit = Deposit(cur, duration)
            local durationText = _G["AUCTION_DURATION_" .. ({ "ONE", "TWO", "THREE" })[duration]]
            local mode = ns.AH_PRICE_MODES[1]
            for _, m in ipairs(ns.AH_PRICE_MODES) do if m.key == ns.db.ahPriceMode then mode = m end end
            local rows = {
                { "Auction price, usual", ns.Money(a.usual) .. (cur.count > 1 and " each" or "") },
                { "Auction price, now", a.now and (ns.Money(a.now) .. (cur.count > 1 and " each" or "")) or "not in today's scan" },
                { "Vendor", cur.vendor > 0 and (ns.Money(cur.vendor) .. (cur.count > 1 and " each" or "")) or "does not buy it" },
                { mode.label .. " lists it for", ns.Money(cur.unit) .. (cur.count > 1 and " each" or "") },
                { "All of it", ns.Money(cur.total) },
            }
            if deposit then table.insert(rows, { "Deposit", ns.Money(deposit) }) end
            table.insert(rows, { "Waiting", ns.WaitText(a) })
            local notes = {}
            for _, line in ipairs(a.why) do table.insert(notes, line) end
            table.insert(notes, "Listed for " .. (durationText or "the shortest time") .. ". Change the price rule and the time in Bank Buddy, Sell, Auction.")
            y = self.card:Set(cur, rows, notes)
            local new = not ns.AuctionApproved(cur.itemID)
            self.post:SetText((new and "Approve & post for " or "Post for ") .. ns.Money(cur.total):gsub("|T.-|t", ""))
            self.post:SetEnabled(ns.AuctionCanPost(cur, cur.unit) == nil)
        else
            y = self.card:Set(nil, nil, nil, #queue == 0 and "Nothing in your bags to sell here yet." or "All skipped for now.")
            self.post:SetText("Post")
            self.post:SetEnabled(false)
        end
        self.skip:SetEnabled(cur ~= nil)
        self.keep:SetEnabled(cur ~= nil)
        self.card:ClearAllPoints()
        self.card:SetPoint("TOPLEFT", self.title, "BOTTOMLEFT", 0, -6)
        y = y + 22
        self.post:ClearAllPoints()
        self.post:SetPoint("TOPLEFT", self, "TOPLEFT", 0, -(y + 6))
        y = y + 6 + 24 + 6 + 14 + 8
        self.queue:ClearAllPoints()
        self.queue:SetPoint("TOPLEFT", self, "TOPLEFT", 0, -y)
        local frames = {}
        for i = 1, math.min(#queue, SHOWN) do
            local e, row = queue[i], self.rows:Get(i)
            row.entry = e
            row.selected:SetShown(cur == e)
            ns.UI.SetItem(row.item, e.icon, e.quality, e.count)
            row.name:SetText((e.skipped and "|cff888888" or "") .. (e.link or e.name or "?") .. (e.skipped and "|r" or ""))
            row.value:SetText(e.skipped and "skipped" or ns.Money(e.total))
            table.insert(frames, row)
        end
        self.rows:HideFrom(#frames + 1)
        local h = ns.UI.Stack(self.queue, frames)
        if #queue > SHOWN then
            self.more:ClearAllPoints()
            self.more:SetPoint("TOPLEFT", self.queue, "TOPLEFT", 6, -(h + 4))
            self.more:SetText("and " .. (#queue - SHOWN) .. " more")
            self.more:Show()
            h = h + 20
        else
            self.more:Hide()
        end
        self.queue:SetHeight(math.max(1, h))
        self.height = y + h + 22 + 4
        self:SetHeight(self.height)
        if self.onSize then self.onSize(self.height) end
    end

    s.post:SetScript("OnClick", function()
        local cur = s.cur
        if not cur then return end
        if ns.AuctionPost(cur, cur.unit) then s.post:SetEnabled(false) end
    end)
    s.skip:SetScript("OnClick", function()
        if s.cur then ns.AuctionSkip(s.cur.guid) s:Refresh() end
    end)
    s.keep:SetScript("OnClick", function(self)
        local cur = s.cur
        if cur and ns.PocketMenu then ns.PocketMenu(self, cur.itemID, ns.CharKey(), function() return true end, cur.link) end
    end)
    local Soon = ns.Once(function() if s:IsVisible() then s:Refresh() end end)
    ns.On("auctionPosted", Soon)
    ns.On("auctionPosting", Soon)
    ns.On("placesChanged", Soon)
    ns.On("settings", Soon)
    s:SetScript("OnShow", function() s:Refresh() end)
    return s
end
