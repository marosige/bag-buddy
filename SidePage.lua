--[[
Bag Buddy - the page of a companion, the same at every place (vendor, auction house, mailbox, trade), from the top:
  head     one live line about the place, the place's own tool (the scan, a request) and the gear: this place's settings
  list     what goes from here, in sections; a tick = it goes, a click on a row = look at it
  card     the one you look at: why it goes, what it brings, the scans' chart (its description is its tooltip: the mouse on it)
  footer   what the ticks come to, and beside it the one main button
The window is as tall as its list and never shrinks during a visit, the card keeps its height: nothing moves under the mouse. With
nothing to list it is small.
]]

local ADDON, ns = ...
local UI = ns.UI

UI.SIDE_W, UI.SIDE_H, UI.SIDE_SMALL = 404, 660, 150
UI.SIDE_ONE = 426           -- the least height of a list
local CARD_ONLY = 336       -- one by one with no chart: a window only as tall as one card needs
local CARD_H, ROW_H, PAD, FOOT = 270, 40, 10, 40
local TEXT_X = 70          -- a row's text, right of its tick and icon
local TOP = 62             -- the body's top, under the head line
local LINK_H = 26          -- the Wowhead link's line over the footer (a page with two views)
local SECTION_EXTRA = 62   -- how much lower a page with a section of its own starts its list (opts.section)
local SUMMARY_H = 74       -- the place's settings in three short lines (opts.summary)
local SPLIT_H = 80         -- two boxes side by side: a title with its button, three lines under them
local LINE_H = 30          -- the views' own line, where the head line has a text of the place (opts.line2)
-- what a page with two views calls its two ways out; a place overrides them (opts.words)
local WORDS = {
    never = "Never sell...", neverName = "Put on a list",
    neverTip = "Keep or bank it, and it is not offered again; or say it sells only at a vendor or only at auction.",
    skipTip = "Not sold this visit; next time it is offered again.", take = "Sell it after all", add = "Sell",
}
local PRICE_H, STRONG_H, NOTE_GAP = 15, 20, 2   -- a card's row, and the one that has the price to type

local function Inset(f)
    local ok, inset = pcall(CreateFrame, "Frame", nil, f, "InsetFrameTemplate")
    if not ok or not inset then inset = CreateFrame("Frame", nil, f) end
    return inset
end

-- "Dreadmist Robe" in its quality colour (a link in a list reads "[Dreadmist Robe]")
function UI.NameOf(item)
    local name = item.name or (type(item.link) == "string" and item.link:match("%[(.-)%]"))
    return name and UI.ItemName(item.itemID, item.quality, name) or item.link or tostring(item.itemID or "?")
end

---------------------------------------------------------------------------
-- The card
---------------------------------------------------------------------------

---------------------------------------------------------------------------
-- The auction house's look (opts.look = "auction"; owner, 2026-12-28: beside the game's Sell tab "the two designs are
-- worlds apart"): its own art, taken from Blizzard_AuctionHouseUI. The other windows keep theirs
---------------------------------------------------------------------------

UI.AUCTION_W = 460   -- (wider than the other windows: as much room as the Sell tab's left side and a half)

-- the dark painted ground of a part of the auction house, over all of a frame; nil where the client lacks it
local function Ground(frame, atlas)
    local t = frame:CreateTexture(nil, "BACKGROUND", nil, 1)
    if not ns.SetAtlas(t, atlas) then t:Hide() return nil end
    t:SetPoint("TOPLEFT", 3, -3)
    t:SetPoint("BOTTOMRIGHT", -3, 3)
    return t
end

-- every other line lighter, as in the game's lists
local function Stripe(frame)
    local t = frame:CreateTexture(nil, "BACKGROUND", nil, 3)
    if not ns.SetAtlas(t, "auctionhouse-rowstripe-1") then t:SetColorTexture(1, 1, 1, 0.05) end
    return t
end

-- the little tab the Sell tab's title stands on ("Create Auction"), behind a title of ours -> { left, middle, right }
local function SellTab(parent)
    local parts = {}
    for i, name in ipairs({ "left", "middle", "right" }) do
        local t = parent:CreateTexture(nil, "BORDER")
        if not ns.SetAtlas(t, "auctionhouse-selltab-" .. name) then t:SetColorTexture(0, 0, 0, 0.4) end
        t:SetSize(9, 21)
        parts[i] = t
    end
    parts[2]:SetPoint("TOPLEFT", parts[1], "TOPRIGHT", 0, 0)
    parts[3]:SetPoint("TOPLEFT", parts[2], "TOPRIGHT", 0, 0)
    return parts
end

-- the corners of an icon rounded, as the auction house's own
local function Round(b)
    pcall(function()
        local mask = b:CreateMaskTexture()
        mask:SetTexture("Interface\\Common\\common-iconmask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        mask:SetAllPoints(b.icon)
        b.icon:AddMaskTexture(mask)
    end)
end

local function Font(fs, name) if fs.SetFontObject and _G[name] then fs:SetFontObject(_G[name]) end end

-- a price of the card: of one, and of all of it when there are more
function UI.PriceRow(label, each, count)
    return { label, ns.Money(each), count > 1 and ns.Money(each * count) or nil }
end

-- the auction house beside "A vendor pays": the number vendor or auction is decided by, as on the tooltip
function UI.AuctionRow(itemID, count)
    local each = ns.AuctionOn() and ns.AuctionPays(itemID)
    if not each then return nil end
    return { "Auction estimate, after 5% cut", ns.Money(each), count > 1 and ns.Money(ns.AuctionPays(itemID, count)) or nil }
end

-- what an item is worth: both prices the same way (owner, 2026-12-21: "two values you cannot compare")
function UI.WorthRows(itemID, count, vendor)
    local rows = {}
    if vendor and vendor > 0 then table.insert(rows, UI.PriceRow("A vendor pays", vendor, count)) end
    table.insert(rows, UI.AuctionRow(itemID, count))   -- (nil: no price)
    return rows
end

-- width = the card's, height = always this. card:Set(item, view): item = { link, itemID, icon, quality, count, name };
-- view = { sub = the grey line under the name, rows = { { label, each, all }, ... } (money as text; all: only for a stack),
-- notes = { grey lines } }. (owner, 2026-12-27: "not the item's info after all, that is in the tooltip; give the room to the
-- auction stats") from the top down: the item, the rows, the notes, and the chart takes what is left over the buttons
-- (owner, 2026-12-25) a shift-click on an item does what it does in your bags: the game puts its link where you are
-- typing (the auction house's search, the chat line). true = the click was that
local function Linked(link)
    return link and IsModifiedClick and IsModifiedClick() and HandleModifiedItemClick
        and HandleModifiedItemClick(link) and true or false
end

-- "1,240"
function UI.Number(n) return BreakUpLargeNumbers and BreakUpLargeNumbers(n) or tostring(n) end

local CHART_LEFT, CHART_LEAST = 80, 60
local MID_APART = 30   -- the least room between two prices up the chart's side
local STRIP, STRIP_GAP, STRIP_FROM = 16, 5, 90   -- the pieces up each day, at the chart's foot; a chart lower than that goes without
local DASH = 14   -- lines at one height take turns, a piece each
-- a price stands beyond a break when with it the scale would span more than FAR times what the scans span, and more than
-- FAR_LEAST of the highest (owner, 2026-12-27: Wool Cloth's cheapest, a quarter under, pressed the days into the top)
local FAR, FAR_LEAST = 2, 0.15
local BREAK = 26  -- the break: the far lines, and the hatch between them and the scale

-- (pure; owner, 2026-12-27: "with the median very far off the chart below cannot be read") the scale of the chart: core = the
-- prices it must show well, extra = the others, let in while they are near. -> low, high, far = { [index in extra] = "above" |
-- "below" }; nil: nothing to show. lows = prices under them that only stretch it down while there is room (none is far)
function UI.ChartScale(core, extra, lows)
    local low, high, far, rest = math.huge, 0, {}, {}
    for _, p in ipairs(core) do low, high = math.min(low, p), math.max(high, p) end
    if high <= 0 then
        for _, p in ipairs(extra) do low = math.min(low, p) end
        if low == math.huge then return nil end
        high = low
    end
    for i, p in ipairs(extra) do table.insert(rest, { i, p, p > high and p - high or low - p }) end
    table.sort(rest, function(a, b) return a[3] < b[3] end)
    local room = math.max((high - low) * FAR, high * FAR_LEAST)
    for _, r in ipairs(rest) do
        local l, h = math.min(low, r[2]), math.max(high, r[2])
        if h - l <= room then low, high = l, h else far[r[1]] = r[2] > high and "above" or "below" end
    end
    -- (a price beyond the break below is out of that room, so none of these comes under it)
    for _, p in ipairs(lows or {}) do if high - p <= room then low = math.min(low, p) end end
    return low, high, far
end

-- "/////": the prices between are left out
local function Hatch(parent, width)
    local h = CreateFrame("Frame", nil, parent)
    h:SetSize(width, 8)
    local back = h:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints()
    back:SetColorTexture(0.6, 0.6, 0.6, 0.12)
    for x = 0, width - 7, 7 do
        pcall(function()
            local line = h:CreateLine(nil, "ARTWORK")
            line:SetThickness(1)
            line:SetColorTexture(0.6, 0.6, 0.6, 0.7)
            line:SetStartPoint("BOTTOMLEFT", h, x, 0)
            line:SetEndPoint("BOTTOMLEFT", h, x + 6, 8)
        end)
    end
    h:Hide()
    return h
end

-- what became of an auction of yours: its colour and its word
UI.OWN_LOOKS = { sold = { 0.25, 0.9, 0.3, "sold" }, back = { 1, 0.27, 0.2, "not sold" }, part = { 1, 0.6, 0.1, "partly" },
    out = { 1, 0.82, 0.2, "listed" }, unknown = { 0.6, 0.6, 0.6, "no letter yet" } }
UI.OWN_ORDER = { "sold", "part", "back", "out", "unknown" }

local function Ago(age) return age == 0 and "today" or age == 1 and "yesterday" or (age .. " days ago") end

-- (owner, 2026-12-27: "each scan's price is shown, but is that the lowest? and how many were there?") the mouse on a day: what
-- its scan saw, by the names the card has for them
local function DayTip(tip, p)
    if not p then return end
    tip:SetText((Ago(p.age):gsub("^%l", string.upper)))
    tip:AddDoubleLine("Cheap average", ns.Money(p.price), 1, 1, 1, 1, 1, 1)
    if p.low then tip:AddDoubleLine("Cheapest", ns.Money(p.low), 1, 1, 1, 1, 1, 1) end
    if p.pieces then tip:AddDoubleLine("Items for sale", UI.Number(p.pieces), 1, 1, 1, 1, 1, 1) end
    if p.odd then tip:AddLine("Far off the other days: not counted.", 1, 1, 1, true) end
end

-- (owner, 2026-12-26) what each scan saw of an item: a dot per day at its price, older to the left, with level lines
-- across (the average, what it would be listed for). data = { points = { { age (days), price, odd = far off the rest: kept at
-- the edge, so the others can be told apart, low = the cheapest that day (a faint line down to it), pieces = how many were up
-- (a grey bar at the foot) } }, own = your auctions { { age, price, odd, state = a key of UI.OWN_LOOKS, words } },
-- tip = function(tooltip) for the mouse on the chart, lines =
-- { { key, price, color } }: what each is stands in the card's rows, in the same colour; c:Light(key) brings one out;
-- core = more prices the scale is made for;
-- none = what it says with nothing to show }
local function PriceChart(parent, width)
    local c = CreateFrame("Frame", nil, parent)
    c:SetSize(width, CHART_LEAST)
    local back = c:CreateTexture(nil, "BACKGROUND")
    back:SetPoint("TOPLEFT", CHART_LEFT, 0)
    back:SetPoint("BOTTOMRIGHT", 0, 12)
    back:SetColorTexture(0, 0, 0, 0.35)
    local function Words() return UI.Text(c, "GameFontDisableSmall") end
    c.high, c.low, c.above, c.below, c.first, c.last = Words(), Words(), Words(), Words(), Words(), Words()
    c.most = Words()
    -- (owner, 2026-12-28: "taller, so I get more values from it") prices between the top and the foot, each with a faint line
    c.mids = UI.Pool(function()
        local m = { words = Words(), line = c:CreateTexture(nil, "BORDER") }
        m.line:SetColorTexture(1, 1, 1, 0.08)
        m.line:SetHeight(1)
        return m
    end)
    c.none = Words()
    c.none:SetPoint("CENTER", back, "CENTER", 0, 0)
    c.gaps = { above = Hatch(c, width - CHART_LEFT), below = Hatch(c, width - CHART_LEFT) }
    c.dots = UI.Pool(function()
        local d = CreateFrame("Frame", nil, c)
        d:SetSize(9, 9)
        if d.SetFrameLevel then d:SetFrameLevel((tonumber((c:GetFrameLevel())) or 1) + 3) end
        d.tex = d:CreateTexture(nil, "OVERLAY")
        d.tex:SetPoint("CENTER")
        d.tex:SetSize(5, 5)
        d.tex:SetColorTexture(1, 1, 1, 1)
        d:EnableMouse(true)
        UI.Tooltip(d, function(tip) DayTip(tip, d.point) end)
        return d
    end)
    c.tails = UI.Pool(function()
        local t = c:CreateTexture(nil, "ARTWORK")
        t:SetColorTexture(1, 1, 1, 0.35)
        t:SetWidth(1)
        return t
    end)
    -- (as high as the strip, so a low bar is as easy to hit)
    c.bars = UI.Pool(function()
        local b = CreateFrame("Frame", nil, c)
        b.tex = b:CreateTexture(nil, "ARTWORK")
        b.tex:SetPoint("BOTTOMLEFT")
        b.tex:SetPoint("BOTTOMRIGHT")
        b.tex:SetColorTexture(0.6, 0.6, 0.6, 0.6)
        b:EnableMouse(true)
        UI.Tooltip(b, function(tip) DayTip(tip, b.point) end)
        return b
    end)
    c.own = UI.Pool(function()
        local d = CreateFrame("Frame", nil, c)
        d:SetSize(11, 11)
        if d.SetFrameLevel then d:SetFrameLevel((tonumber((c:GetFrameLevel())) or 1) + 5) end
        local rim = d:CreateTexture(nil, "ARTWORK")
        rim:SetPoint("CENTER")
        rim:SetSize(9, 9)
        rim:SetColorTexture(0, 0, 0, 1)
        d.tex = d:CreateTexture(nil, "OVERLAY")
        d.tex:SetPoint("CENTER")
        d.tex:SetSize(7, 7)
        d.tex:SetColorTexture(1, 1, 1, 1)
        d:EnableMouse(true)
        UI.Tooltip(d, function(tip) tip:SetText(d.words or "", 1, 1, 1) end)
        return d
    end)
    c:EnableMouse(true)
    UI.Tooltip(c, function(tip)
        if not c.tip then return false end
        c.tip(tip)
        if c.broken then tip:AddLine("/////  The prices between are left out.", 0.7, 0.7, 0.7, true) end
    end)
    c.levels, c.joins = {}, {}

    -- (owner, 2026-12-27: "over a line, its row white and the rest grey, to read what it is; dashed: all of them") a strip
    -- over each height of the lines, under the dots; onHover(keys or nil) = the card's rows
    c.hits = UI.Pool(function()
        local h = CreateFrame("Frame", nil, c)
        if h.SetFrameLevel then h:SetFrameLevel((tonumber((c:GetFrameLevel())) or 1) + 1) end
        h:EnableMouse(true)
        local function Over(keys)
            c:Light(keys)
            if c.onHover then c.onHover(keys) end
        end
        h:SetScript("OnEnter", function(self) Over(self.keys) end)
        h:SetScript("OnLeave", function() Over(nil) end)
        return h
    end)

    -- the lines under the mouse, or nil
    function c:Over()
        for _, h in ipairs(self.hits.frames) do
            if h:IsShown() and h.IsMouseOver and h:IsMouseOver() == true then return h.keys end
        end
        return nil
    end

    -- some lines brought out, the others behind them: a key, or a set of keys (nil: all alike)
    function c:Light(key)
        for i = 1, self.drawn or 0 do
            local t = self.levels[i]
            local on
            if type(key) == "table" then on = key[t.key] == true else on = key ~= nil and t.key == key end
            t:SetHeight(on and 4 or 2)
            t:SetAlpha((key == nil or on) and 1 or 0.25)
        end
    end

    function c:Set(data, tall)
        self:SetSize(width, tall)
        local points, lines, own = data.points or {}, data.lines or {}, data.own or {}
        local core, extra, oldest, newest = {}, {}, 0, math.huge
        for _, p in ipairs(points) do
            if not p.odd then table.insert(core, p.price) end
            oldest, newest = math.max(oldest, p.age), math.min(newest, p.age)
        end
        for _, price in ipairs(data.core or {}) do table.insert(core, price) end
        for _, l in ipairs(lines) do table.insert(extra, l.price) end
        for _, p in ipairs(own) do
            if not p.odd then table.insert(extra, p.price) end
            oldest, newest = math.max(oldest, p.age), math.min(newest, p.age)
        end
        local lows, most = {}, 0
        for _, p in ipairs(points) do
            if p.low and not p.odd then table.insert(lows, p.low) end
            most = math.max(most, p.pieces or 0)
        end
        local low, high, far = UI.ChartScale(core, extra, lows)
        self.none:SetText(low and "" or data.none or "No scan has seen it yet")
        if not low then low, high, far, points, lines, own = 0, 0, {}, {}, {}, {} end
        local empty = high <= 0
        -- the lines beyond a break, the outermost first
        local out = { above = {}, below = {} }
        for i, l in ipairs(lines) do if far[i] then table.insert(out[far[i]], l) end end
        table.sort(out.above, function(a, b) return a.price > b.price end)
        table.sort(out.below, function(a, b) return a.price < b.price end)
        self.broken = #out.above + #out.below > 0
        local strip = not empty and most > 0 and tall >= STRIP_FROM and STRIP or 0
        local bottom = tall - 12 - (strip > 0 and strip + STRIP_GAP or 0)   -- (the prices' foot, over the pieces and the days)
        local head = #out.above > 0 and BREAK or 0
        local foot = #out.below > 0 and BREAK or 0
        local pad = math.max((high - low) * 0.12, high * 0.05)
        low, high = math.max(0, low - pad), high + (head > 0 and math.max((high - low) * 0.04, high * 0.01) or pad)
        local plotW, plotH = width - CHART_LEFT - 12, bottom - 8 - head - foot
        local function X(age) return CHART_LEFT + 6 + (oldest > newest and (oldest - age) / (oldest - newest) or 0.5) * plotW end
        local function Y(price)
            return head + 4 + (1 - math.max(0, math.min(1, (price - low) / (high - low)))) * plotH
        end
        local function Say(fs, text, point, x, y)
            fs:SetText(text)
            fs:ClearAllPoints()
            fs:SetPoint(point, self, "TOPLEFT", x, -y)
        end
        -- as many as have room, a label's height and a little more apart
        local mids = self.grid and not empty and math.max(0, math.min(4, math.floor(plotH / MID_APART) - 1)) or 0
        for i = 1, mids do
            local price = low + (high - low) * i / (mids + 1)
            local m = self.mids:Get(i)
            Say(m.words, ns.Money(math.floor(price + 0.5)), "RIGHT", CHART_LEFT - 4, Y(price))
            m.line:ClearAllPoints()
            m.line:SetPoint("LEFT", self, "TOPLEFT", CHART_LEFT, -Y(price))
            m.line:SetWidth(width - CHART_LEFT)
            m.words:Show()
            m.line:Show()
        end
        for i = mids + 1, #self.mids.frames do
            self.mids.frames[i].words:Hide()
            self.mids.frames[i].line:Hide()
        end
        self.gridded = mids
        local all = #points + #own
        local function Ends(list) return list[1] and ns.Money(list[1].price) or "" end
        Say(self.high, empty and "" or ns.Money(math.floor(high)), "TOPRIGHT", CHART_LEFT - 4, head)
        Say(self.low, empty and "" or ns.Money(math.floor(low)), "BOTTOMRIGHT", CHART_LEFT - 4, bottom - foot)
        Say(self.above, Ends(out.above), "TOPRIGHT", CHART_LEFT - 4, 0)
        Say(self.below, Ends(out.below), "BOTTOMRIGHT", CHART_LEFT - 4, bottom)
        Say(self.first, all > 1 and Ago(math.floor(oldest)) or "", "TOPLEFT", CHART_LEFT, tall - 10)
        Say(self.last, all > 0 and Ago(math.floor(newest)) or empty and "" or "No scans yet", "TOPRIGHT", width, tall - 10)
        -- (owner, 2026-12-27: "two lines on top of each other looked broken") those at one height share one line, in turns
        local groups = {}
        local function Place(l, y)
            local into
            for _, g in ipairs(groups) do if math.abs(g.y - y) < 3 then into = g break end end
            if not into then into = { y = y } table.insert(groups, into) end
            table.insert(into, l)
        end
        for i, l in ipairs(lines) do if not far[i] then Place(l, Y(l.price)) end end
        for side, list in pairs(out) do
            local step, last = 0, nil
            for _, l in ipairs(list) do
                if last and l.price ~= last then step = math.min(step + 1, 2) end
                last = l.price
                Place(l, side == "above" and 5 + step * 5 or bottom - 5 - step * 5)
            end
        end
        -- (owner, 2026-12-27: "the same gap over and under the /////") the hatch stands halfway between the far line nearest to
        -- it and the highest (at the foot: lowest) of the rest
        for side, gap in pairs(self.gaps) do
            gap:SetShown(#out[side] > 0)
            if #out[side] > 0 then
                local down = side == "above"
                local pick, other = down and math.max or math.min, down and math.min or math.max
                local beyond, near = nil, nil
                local function Near(price) near = near and other(near, Y(price)) or Y(price) end
                for i, l in ipairs(lines) do if not far[i] then Near(l.price) end end
                for _, p in ipairs(points) do if not p.odd then Near(p.price) end end
                for _, g in ipairs(groups) do
                    if (down and g.y < head) or (not down and g.y > bottom - foot) then beyond = beyond and pick(beyond, g.y) or g.y end
                end
                near = near or (down and head + 4 or bottom - foot - 4)
                gap.middle = (beyond + near) / 2
                gap:ClearAllPoints()
                gap:SetPoint("LEFT", self, "TOPLEFT", CHART_LEFT, -gap.middle)
            end
        end
        local n, whole = 0, width - CHART_LEFT
        for _, g in ipairs(groups) do
            local step = #g > 1 and DASH or whole
            for i = 0, math.ceil(whole / step) - 1 do
                local l = g[i % #g + 1]
                n = n + 1
                local t = self.levels[n] or self:CreateTexture(nil, "ARTWORK")
                self.levels[n] = t
                t.key = l.key
                t:ClearAllPoints()
                t:SetPoint("LEFT", self, "TOPLEFT", CHART_LEFT + i * step, -g.y)
                t:SetWidth(math.min(step, whole - i * step))
                t:SetColorTexture(l.color[1], l.color[2], l.color[3], 0.9)
                t:Show()
            end
        end
        self.drawn = n
        for i, g in ipairs(groups) do
            local h = self.hits:Get(i)
            h.keys = {}
            for _, l in ipairs(g) do h.keys[l.key] = true end
            h:ClearAllPoints()
            h:SetSize(whole, 7)
            h:SetPoint("LEFT", self, "TOPLEFT", CHART_LEFT, -g.y)
            h:Show()
        end
        self.hits:HideFrom(#groups + 1)
        for i = n + 1, #self.levels do self.levels[i]:Hide() end
        self:Light(nil)
        for i, p in ipairs(points) do
            local d = self.dots:Get(i)
            d.point = p
            d.tex:SetVertexColor(p.odd and 0.5 or 1, p.odd and 0.5 or 1, p.odd and 0.5 or 1)
            d:ClearAllPoints()
            d:SetPoint("CENTER", self, "TOPLEFT", X(p.age), -Y(p.price))
            d:Show()
        end
        self.dots:HideFrom(#points + 1)
        -- from each day's price down to its cheapest one (one far under the scale: down to the foot)
        local tails = 0
        for _, p in ipairs(points) do
            local y, to = Y(p.price), p.low and not p.odd and Y(p.low)
            if to and to - y >= 1 then
                tails = tails + 1
                local t = self.tails:Get(tails)
                t:SetHeight(to - y)
                t:ClearAllPoints()
                t:SetPoint("TOP", self, "TOPLEFT", X(p.age), -y)
                t:Show()
            end
        end
        self.tails:HideFrom(tails + 1)
        -- how many were up, against the fullest day; its number stands at the left, as the prices do
        local bars, wide = 0, math.max(3, math.min(10, plotW / math.max(1, oldest - newest) - 2))
        for _, p in ipairs(points) do
            if strip > 0 and p.pieces then
                bars = bars + 1
                local b = self.bars:Get(bars)
                b.point = p
                b:SetSize(wide, strip)
                b.tex:SetHeight(math.max(1, p.pieces / most * strip))
                b:ClearAllPoints()
                b:SetPoint("BOTTOM", self, "TOPLEFT", X(p.age), -(tall - 12))
                b:Show()
            end
        end
        self.bars:HideFrom(bars + 1)
        Say(self.most, strip > 0 and UI.Number(most) .. " items" or "", "RIGHT", CHART_LEFT - 4, tall - 12 - strip / 2)
        -- your own auctions over them, larger, in the colour of what became of them
        local placed = {}
        for i, p in ipairs(own) do
            local d, look = self.own:Get(i), UI.OWN_LOOKS[p.state] or UI.OWN_LOOKS.unknown
            local x, y = X(p.age), Y(p.price)
            local function Taken()
                for _, q in ipairs(placed) do if math.abs(q[1] - x) < 8 and math.abs(q[2] - y) < 8 then return true end end
            end
            local step = 0
            while Taken() and step < 12 do
                step = step + 1
                x = x - 8
                if x < CHART_LEFT + 4 then x = CHART_LEFT + 6 + plotW break end
            end
            table.insert(placed, { x, y })
            d.words = p.words
            d.tex:SetVertexColor(look[1], look[2], look[3])
            d:ClearAllPoints()
            d:SetPoint("CENTER", self, "TOPLEFT", x, -y)
            d:Show()
        end
        self.own:HideFrom(#own + 1)
        self.tip = data.tip
        -- (the dots joined, where the client draws lines)
        for i = 1, math.max(#points - 1, #self.joins) do
            pcall(function()
                local a, b = points[i], points[i + 1]
                local line = self.joins[i]
                if not b then if line then line:Hide() end return end
                if not line then
                    line = self:CreateLine(nil, "ARTWORK")
                    self.joins[i] = line
                    line:SetThickness(1)
                    line:SetColorTexture(1, 1, 1, 0.45)
                end
                line:SetStartPoint("TOPLEFT", self, X(a.age), -Y(a.price))
                line:SetEndPoint("TOPLEFT", self, X(b.age), -Y(b.price))
                line:Show()
            end)
        end
        self:Show()
    end
    return c
end

-- (owner, 2026-12-27: "a darker ground for the list and the detail") black over the window's stone, inside its own frame
local function Darken(frame)
    local t = frame:CreateTexture(nil, "BACKGROUND", nil, 2)
    t:SetPoint("TOPLEFT", 3, -3)
    t:SetPoint("BOTTOMRIGHT", -3, 3)
    t:SetColorTexture(0, 0, 0, 0.6)
    return t
end

-- your own price, typed: gold, silver, copper, as the game's sell tab takes it. Each keystroke counts, so the button
-- beside never posts what you no longer see
local function MoneyBoxes(parent)
    local m = CreateFrame("Frame", nil, parent)
    m:SetSize(132, STRONG_H - 2)
    m.boxes = {}
    local x = 0
    for i, coin in ipairs({ { "Gold", 34 }, { "Silver", 22 }, { "Copper", 22 } }) do
        local box = CreateFrame("EditBox", nil, m, "InputBoxTemplate")
        box:SetSize(coin[2], STRONG_H - 2)
        box:SetPoint("LEFT", x + 6, 0)
        box:SetAutoFocus(false)
        box:SetNumeric(true)
        box:SetMaxLetters(i == 1 and 6 or 2)
        box:SetFontObject("GameFontHighlightSmall")
        box:SetJustifyH("RIGHT")
        local icon = m:CreateTexture(nil, "ARTWORK")
        icon:SetSize(11, 11)
        icon:SetPoint("LEFT", box, "RIGHT", 2, 0)
        icon:SetTexture("Interface\\MoneyFrame\\UI-" .. coin[1] .. "Icon")
        x = x + 6 + coin[2] + 16
        box:SetScript("OnEditFocusGained", function(self) m.focused = true self:HighlightText() end)
        box:SetScript("OnEditFocusLost", function(self)
            m.focused = false
            self:HighlightText(0, 0)
            if m.edit then m:Fill(m.edit) end
        end)
        box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
        box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
        box:SetScript("OnTabPressed", function() m.boxes[i % 3 + 1]:SetFocus() end)
        box:SetScript("OnTextChanged", function(_, user)
            if not (user and m.set) then return end
            local function N(n) return tonumber((m.boxes[n]:GetText())) or 0 end
            local copper = N(1) * 10000 + N(2) * 100 + N(3)
            m.set(copper > 0 and copper or nil)   -- (emptied: no price of your own)
        end)
        m.boxes[i] = box
    end
    function m:Fill(edit)
        -- (not over what you are typing; another item takes the cursor away)
        if self.link ~= edit.link and self.focused then
            for _, box in ipairs(self.boxes) do box:ClearFocus() end
        end
        self.link, self.set, self.edit = edit.link, edit.set, edit
        if self.focused then return end
        local v = edit.value or 0
        self.boxes[1]:SetText(tostring(math.floor(v / 10000)))
        self.boxes[2]:SetText(tostring(math.floor(v / 100) % 100))
        self.boxes[3]:SetText(tostring(v % 100))
    end
    m:SetScript("OnHide", function(self)
        for _, box in ipairs(self.boxes) do box:ClearFocus() end
    end)
    return m
end

-- (owner, 2026-12-27: "the loading jumps about; show it only when all of it is there") the game's turning circle with a
-- line under it, in place of the rows and the chart. It comes in after a moment, so a quick answer shows none
local function Loader(parent)
    local l = CreateFrame("Frame", nil, parent)
    l:SetSize(200, 70)
    l:SetPoint("CENTER", parent, "CENTER", 0, 0)
    local circle = l:CreateTexture(nil, "ARTWORK")
    circle:SetSize(44, 44)
    circle:SetPoint("TOP", 0, 0)
    circle:SetTexture("Interface\\COMMON\\StreamCircle")
    l.text = UI.Text(l, "GameFontDisable")
    l.text:SetPoint("TOP", circle, "BOTTOM", 0, -6)
    l:SetScript("OnShow", function(self) self.time = 0 self:SetAlpha(0) end)
    l:SetScript("OnUpdate", function(self, elapsed)
        self.time = (self.time or 0) + elapsed
        self:SetAlpha(math.max(0, math.min(1, (self.time - 0.25) / 0.2)))
        circle:SetRotation(-self.time * 2.5)
    end)
    l:Hide()
    return l
end

-- the recommended choice (owner, 2026-12-28: no ring of our own): the radio button's own ring is gold, the others' stay as
-- the game draws them
local function Recommend(radio, on)
    local ring = radio.GetNormalTexture and radio:GetNormalTexture()
    if not ring then return end
    ring:SetDesaturated(on)
    ring:SetVertexColor(1, on and 0.82 or 1, on and 0 or 1)
end

-- a few choices on one line, from the right edge: Fill({ { text, on, click, mark, tip = { title, text } }, ... });
-- mark = the recommended one
local function Options(parent)
    local o = CreateFrame("Frame", nil, parent)
    o:SetSize(10, 16)
    o.buttons = {}
    function o:Fill(list)
        local right = 0
        for i = #list, 1, -1 do
            local b = self.buttons[i]
            if not b then
                b = CreateFrame("Button", nil, self)
                local ok, radio = pcall(CreateFrame, "CheckButton", nil, b, "UIRadioButtonTemplate")
                b.radio = ok and radio or UI.Checkbox(b)
                b.radio:SetSize(14, 14)
                b.radio:EnableMouse(false)
                b.radio:SetPoint("LEFT", 0, 0)
                b.words = UI.Text(b, "GameFontHighlightSmall")
                b.words:SetPoint("LEFT", b.radio, "RIGHT", 3, 0)
                b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
                b:SetScript("OnClick", function(self) self.click() end)
                UI.Tooltip(b, function(tip)
                    if not b.why then return false end
                    tip:SetText(b.why[1])
                    tip:AddLine(b.why[2], 1, 1, 1, true)
                end)
                self.buttons[i] = b
            end
            b.why = list[i].tip
            b.recommended = list[i].mark == true
            Recommend(b.radio, b.recommended)
            b.words:SetText(list[i][1])
            b.radio:SetChecked(list[i][2])
            b.click = list[i][3]
            local w = 17 + math.ceil(tonumber((b.words:GetStringWidth())) or 45) + 2
            b:SetSize(w, 16)
            b:ClearAllPoints()
            b:SetPoint("RIGHT", self, "RIGHT", -right, 0)
            b:Show()
            right = right + w + 8
        end
        for i = #list + 1, #self.buttons do self.buttons[i]:Hide() end
        self:SetWidth(math.max(10, right - 8))
    end
    return o
end

local function Card(parent, width, height, look)
    local card = Inset(parent)
    if not (look and Ground(card, "auctionhouse-background-sell-left")) then Darken(card) end
    card:SetSize(width, height)
    local textW = width - 2 * PAD
    local ICON = look and 46 or 36
    card.item = UI.ItemIcon(card, ICON)
    card.item:SetPoint("TOPLEFT", PAD + (look and 4 or 0), -(PAD + (look and 2 or 0)))
    if look then
        Round(card.item)
        -- (the frame the Sell tab's item stands in)
        local header = card:CreateTexture(nil, "BORDER")
        if ns.SetAtlas(header, "auctionhouse-itemheaderframe") then
            header:SetPoint("TOPLEFT", 4, -4)
            header:SetSize(width - 8, ICON + 16)
        else
            header:Hide()
        end
    end
    local function Shown(tip)
        if not card.link then return false end
        tip:SetHyperlink(card.link)
    end
    UI.Tooltip(card.item, Shown)
    card.charted, card.chart = false, false
    local function Pick() if card.pick and card.shows then card.pick(card.shows) end end
    card.item:SetScript("OnClick", function() if not Linked(card.link) then Pick() end end)
    if card.item.RegisterForDrag then card.item:RegisterForDrag("LeftButton") end
    card.item:SetScript("OnDragStart", Pick)
    card.name = UI.Text(card, "GameFontNormalLarge")
    if look then Font(card.name, "SystemFont_Shadow_Large") end
    card.name:SetPoint("TOPLEFT", card.item, "TOPRIGHT", look and 12 or 8, look and -5 or -1)
    card.name:SetWidth(textW - 44)
    -- (what the item is: its tooltip, on the name too)
    card.over = CreateFrame("Button", nil, card)
    card.over:SetPoint("TOPLEFT", card.name, "TOPLEFT", 0, 1)
    card.over:SetSize(textW - 44, 18)
    card.over:SetScript("OnClick", function() Linked(card.link) end)
    UI.Tooltip(card.over, Shown)
    card.sub = UI.Text(card, "GameFontDisableSmall")
    card.sub:SetPoint("TOPLEFT", card.name, "BOTTOMLEFT", 0, -4)
    card.sub:SetWidth(textW - 44)
    -- (the grey line says why, under the mouse: view.subTip)
    card.subOver = CreateFrame("Frame", nil, card)
    card.subOver:SetAllPoints(card.sub)
    card.subOver:EnableMouse(true)
    UI.Tooltip(card.subOver, function(tip)
        local view = card.view
        if not (view and view.subTip) then return false end
        tip:SetText(view.sub)
        tip:AddLine(view.subTip, 1, 1, 1)
    end)
    card.line = UI.Divider(card)
    card.line:SetWidth(textW)
    card.line:SetPoint("TOPLEFT", card, "TOPLEFT", PAD, -(PAD + ICON + (look and 12 or 8)))
    if look then card.line:SetAlpha(0) end   -- (the header's frame ends there)
    card.each = UI.Text(card, "GameFontDisableSmall")
    card.all = UI.Text(card, "GameFontDisableSmall")
    card.each:SetJustifyH("RIGHT")
    card.all:SetJustifyH("RIGHT")
    card.rows, card.notes = {}, {}
    local ROW = height >= 480 and 18 or PRICE_H   -- (a window with the room gives its rows more of it)
    local eachX = -(PAD + 110)   -- the "each" column's right edge

    local function Fit(fs, text)
        fs:SetWidth(textW)
        fs:SetWordWrap(true)
        fs:SetText(text)
        return math.max(12, tonumber((fs:GetStringHeight())) or 12)
    end

    local function At(fs, point, x, y)
        fs:ClearAllPoints()
        fs:SetPoint(point, card, point, x, -y)
        fs:Show()
    end

    -- the rows of those lines white, the rest grey (nil: as they were)
    function card:Highlight(keys)
        for _, r in ipairs(self.rows) do
            local row = r.data
            -- (owner, 2026-12-27: "do not filter the You get part": it stays as it is, it is not what the lines are read by)
            if row and not row.foot then
                local lit = keys and row.line and keys[row.line] and true or false
                local function Tone(fs, yellow)
                    if keys and not lit then fs:SetTextColor(0.45, 0.45, 0.45)
                    elseif yellow and not keys then fs:SetTextColor(1, 0.82, 0)
                    else fs:SetTextColor(1, 1, 1) end
                    fs:SetAlpha(keys and not lit and 0.7 or 1)
                end
                r.tone = keys and (lit and "lit" or "dim") or nil
                Tone(r.label, not row.under)
                Tone(r.each)
                Tone(r.all)
                if row.edit and rawget(self, "money") then
                    self.money:SetAlpha(keys and (lit and 1 or 0.35) or row.radio == false and 0.6 or 1)
                end
                if row.options and rawget(self, "options") then self.options:SetAlpha(keys and 0.35 or 1) end
            end
        end
    end

    function card:Set(item, view)
        for _, r in ipairs(self.rows) do
            r.label:Hide() r.each:Hide() r.all:Hide()
            r.data = nil
            for _, part in ipairs({ "pick", "swatch", "radio", "rule", "stripe" }) do if r[part] then r[part]:Hide() end end
            for _, t in ipairs(r.tab or {}) do t:Hide() end
        end
        local edited, options = false, false
        for _, fs in ipairs(self.notes) do fs:Hide() end
        self.link, self.shows = item.link, item
        UI.SetItem(self.item, item.icon, item.quality, item.count)
        self.name:SetText(UI.NameOf(item))
        self.sub:SetText(view.sub or "")
        self.view = view
        -- view.side = { text, under, tip = { title, line, ... } }: at the right edge, set as the name and the grey line under it
        -- are (owner, 2026-12-27); both give way to it
        local side = rawget(self, "side")
        if view.side and not side then
            side = CreateFrame("Frame", nil, self)
            side:SetPoint("TOPRIGHT", self, "TOPRIGHT", -PAD, -(PAD + 1))
            side:EnableMouse(true)
            side.words = UI.Text(side, "GameFontHighlightLarge")
            side.words:SetPoint("TOPRIGHT", 0, 0)
            side.under = UI.Text(side, "GameFontDisableSmall")
            side.under:SetPoint("TOPRIGHT", side.words, "BOTTOMRIGHT", 0, -4)
            UI.Tooltip(side, function(tip)
                if not side.tip then return false end
                tip:SetText(side.tip[1])
                for i = 2, #side.tip do tip:AddLine(side.tip[i], 1, 1, 1, true) end
            end)
            self.side = side
        end
        local nameW = textW - 44
        if side then
            side:SetShown(view.side ~= nil)
            if view.side then
                side.tip = view.side.tip
                side.words:SetText(view.side.text)
                side.under:SetText(view.side.under or "")
                local w = math.ceil(math.max(tonumber((side.words:GetStringWidth())) or 60, tonumber((side.under:GetStringWidth())) or 40))
                side:SetSize(w, 34)
                nameW = nameW - w - 10
            end
        end
        self.name:SetWidth(nameW)
        self.sub:SetWidth(nameW)
        self.over:SetSize(nameW, 18)
        -- view.loading = what it waits for: nothing else of it is shown until all of it is there
        if view.loading and not rawget(self, "loader") then self.loader = Loader(self) end
        if rawget(self, "loader") then
            self.loader:SetShown(view.loading ~= nil)
            if view.loading then self.loader.text:SetText(view.loading) end
        end
        -- view.undo = { text, click }: a small button on the grey line, to take back what it says
        if view.undo and not rawget(self, "undo") then
            self.undo = UI.Button(self, view.undo.text, 118, 18)
            self.undo:SetPoint("TOPRIGHT", self, "TOPRIGHT", -PAD, -(PAD + 20))
        end
        if rawget(self, "undo") then
            self.undo:SetShown(view.undo ~= nil)
            if view.undo then self.undo:SetScript("OnClick", view.undo.click) end
        end
        local rows, notes, stack = view.rows or {}, view.notes or {}, false
        -- (owner, 2026-12-27: a section's title is underlined here too, as everywhere) a head is taller by its line
        local function High(row) return row.head and ROW + (look and 10 or 6) or row.edit and STRONG_H or ROW end
        for _, row in ipairs(rows) do stack = stack or row[3] ~= nil end
        self.line:SetShown(#rows + #notes > 0 and not (rows[1] and rows[1].head))   -- (a section has its own line)
        local rowY = PAD + ICON + 8 + 7 + (look and 4 or 0)
        local lines = 0   -- (of a section, for the stripes)
        -- (owner, 2026-12-27: "You get under the chart") row.foot: at the card's foot, under the chart
        local charted = view.chart and self.charted
        local footH = 0
        for _, row in ipairs(rows) do if charted and row.foot then footH = footH + High(row) end end
        local footY = height - 8 - 22 - 8 - footH
        -- the columns' names: on the first group's own line, else over the rows
        self.each:SetShown(stack)
        self.all:SetShown(stack)
        if stack then
            self.each:SetText("Each")
            self.all:SetText("All " .. (item.count or ""))
            At(self.each, "TOPRIGHT", eachX, rowY)
            At(self.all, "TOPRIGHT", -PAD, rowY)
            local first
            for _, row in ipairs(rows) do if not (charted and row.foot) then first = row break end end
            if not (first and first.head) then rowY = rowY + 13 end
        end
        for i, row in ipairs(rows) do
            local r = self.rows[i]
            if not r then
                r = { label = UI.Text(self, "GameFontNormalSmall"), each = UI.Text(self, "GameFontHighlightSmall"),
                    all = UI.Text(self, "GameFontHighlightSmall") }
                r.each:SetJustifyH("RIGHT")
                r.all:SetJustifyH("RIGHT")
                self.rows[i] = r
            end
            -- (owner, 2026-12-27: "a lot of values that do not say much") a page may group them: row.head = a group's title,
            -- row.under = a line of that group (white, set in)
            Font(r.label, look and (row.head and "GameFontNormalSmall" or row.under and "GameFontHighlight" or "GameFontNormal")
                or row.under and "GameFontHighlightSmall" or "GameFontNormalSmall")
            if look then
                Font(r.each, "GameFontHighlight")
                Font(r.all, "GameFontHighlight")
            end
            r.label:SetText(row.head or row[1])
            -- row.color = its line on the chart, a bar of that colour before it; row.radio = one of the choices (true: the one taken)
            r.data = row
            local h = High(row)
            local top = charted and row.foot and footY or rowY
            local textY = top + (row.head and 0 or math.floor((h - PRICE_H) / 2))
            lines = row.head and 0 or lines + 1
            if look and not row.head and lines % 2 == 1 then
                r.stripe = r.stripe or Stripe(self)
                r.stripe:ClearAllPoints()
                r.stripe:SetPoint("TOPLEFT", self, "TOPLEFT", 4, -top)
                r.stripe:SetSize(width - 8, h)
                r.stripe:Show()
            end
            if row.head and look then
                -- (the Sell tab's own title tab, on a gold line across the card)
                r.tab = r.tab or SellTab(self)
                r.tab[1]:ClearAllPoints()
                r.tab[1]:SetPoint("TOPLEFT", self, "TOPLEFT", PAD + 4, -(top + h - 22))
                r.tab[2]:SetWidth(math.max(20, math.ceil(tonumber((r.label:GetStringWidth())) or 60) + 8))
                for _, t in ipairs(r.tab) do t:Show() end
                textY = top + h - 18
            end
            if row.head then
                r.rule = r.rule or UI.Divider(self)
                r.rule:ClearAllPoints()
                r.rule:SetPoint("TOPLEFT", self, "TOPLEFT", PAD, -(top + (look and h - 2 or PRICE_H)))
                r.rule:SetPoint("TOPRIGHT", self, "TOPRIGHT", -PAD, -(top + (look and h - 2 or PRICE_H)))
                r.rule:Show()
            end
            if row.color and self.charted then
                r.swatch = r.swatch or self:CreateTexture(nil, "ARTWORK")
                r.swatch:SetSize(5, 10)
                r.swatch:SetColorTexture(row.color[1], row.color[2], row.color[3], 1)
                r.swatch:ClearAllPoints()
                r.swatch:SetPoint("TOPLEFT", self, "TOPLEFT", PAD, -textY)
                r.swatch:Show()
            end
            local choice = row.radio ~= nil and self.charted
            if choice then
                if not r.radio then
                    local ok, b = pcall(CreateFrame, "CheckButton", nil, self, "UIRadioButtonTemplate")
                    r.radio = ok and b or UI.Checkbox(self)
                    r.radio:SetSize(14, 14)
                    r.radio:EnableMouse(false)   -- (the whole line is clicked)
                end
                r.radio:ClearAllPoints()
                r.radio:SetPoint("TOPLEFT", self, "TOPLEFT", PAD + 9, -(textY - 1))
                r.radio:SetChecked(row.radio)
                r.radio:SetAlpha(row.pick and 1 or 0.4)
                r.radio:Show()
            end
            At(r.label, "TOPLEFT", PAD + (row.head and look and 17 or 0) + ((row.under or row.color) and 9 or 0) + (choice and 18 or 0), textY)
            -- (one of it, or words: at the right edge; a stack: each and all of it, one under the other to compare)
            if row[3] then
                r.each:SetText(row[2])
                At(r.each, "TOPRIGHT", eachX, textY)
            end
            r.all:SetText(row[3] or row[2] or "")
            At(r.all, "TOPRIGHT", -PAD, textY)
            -- row.edit = { value, link, set(copper or nil) }: the price of one is typed in its place
            if row.edit and self.charted then
                edited = true
                local m = rawget(self, "money") or MoneyBoxes(self)
                self.money = m
                m:ClearAllPoints()
                m:SetPoint("TOPRIGHT", self, "TOPRIGHT", row[3] and eachX or -PAD, -(top - 1))
                m:SetAlpha(row.radio == false and 0.6 or 1)
                m:Fill(row.edit)
                m:Show()
                if row[3] then r.each:Hide() else r.all:Hide() end
            end
            -- row.options = { { text, on, click }, ... }: one of a few, in place of the value
            if row.options and self.charted then
                options = true
                self.options = rawget(self, "options") or Options(self)
                self.options:Fill(row.options)
                self.options:ClearAllPoints()
                self.options:SetPoint("TOPRIGHT", self, "TOPRIGHT", -PAD, -(top + math.floor((h - 16) / 2)))
                self.options:Show()
                r.all:Hide()
            end
            -- row.pick(): a click on the line (row.hint: what the value is); row.line: its line on the chart comes out under the mouse
            if (row.pick or row.color) and self.charted then
                if not r.pick then
                    local b = CreateFrame("Button", nil, self)
                    r.pick = b
                    b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
                    b:SetScript("OnClick", function()
                        local now = r.row
                        if not (now and now.pick) then return end
                        now.pick()
                        if now.edit then self.money.boxes[1]:SetFocus() end
                    end)
                    b:HookScript("OnEnter", function() if self.chart and r.row and r.row.color then self.chart:Light(r.row.line) end end)
                    b:HookScript("OnLeave", function() if self.chart then self.chart:Light(nil) end end)
                    UI.Tooltip(b, function(tip)
                        if not (r.row and r.row.hint) then return false end
                        tip:SetText(r.row[1])
                        tip:AddLine(r.row.hint, 1, 1, 1, true)
                    end)
                end
                r.row = row
                r.pick:ClearAllPoints()
                -- (beside the boxes, not over them)
                r.pick:SetSize(textW - (row.edit and 134 + (row[3] and 110 or 0) or 0), h)
                r.pick:SetPoint("TOPLEFT", self, "TOPLEFT", PAD, -top)
                r.pick:Show()
            end
            if charted and row.foot then footY = footY + h else rowY = rowY + h end
        end
        if not edited and rawget(self, "money") then self.money:Hide() end
        if not options and rawget(self, "options") then self.options:Hide() end
        local y = rowY + (#notes > 0 and 4 or 0)
        for i, text in ipairs(notes) do
            local fs = self.notes[i] or UI.Text(self, "GameFontDisableSmall")
            self.notes[i] = fs
            local h = Fit(fs, text)
            At(fs, "TOPLEFT", PAD, y)
            y = y + h + NOTE_GAP
        end
        if self.chart and not charted then self.chart:Hide() end
        if view.chart and self.charted then
            self.chart = self.chart or PriceChart(self, textW)
            self.chart.grid = look and true or false
            self.chart.onHover = function(keys) self:Highlight(keys) end
            -- (a line's room for a note that comes with the auction house's answer: the chart stays as it is)
            y = math.max(y, rowY + 4 + 12 + NOTE_GAP) + 6
            self.chart:Set(view.chart, math.max(CHART_LEAST, height - 8 - 22 - 8 - (footH > 0 and footH + 10 or 0) - y))
            self.chart:ClearAllPoints()
            self.chart:SetPoint("TOPLEFT", self, "TOPLEFT", PAD, -y)
        end
        -- (drawn again under the mouse: the line it is on stays brought out)
        local over = charted and self.chart:Over() or nil
        if over then self.chart:Light(over) end
        self:Highlight(over)
    end
    return card
end

---------------------------------------------------------------------------
-- The page
---------------------------------------------------------------------------

-- one of the two views, as the game's radio button with its words beside it (a click on the words picks it too)
function UI.ViewChoice(parent, text, click)
    local ok, b = pcall(CreateFrame, "CheckButton", nil, parent, "UIRadioButtonTemplate")
    if not ok or not b then b = UI.Checkbox(parent) end
    b:SetSize(16, 16)
    b.words = UI.Text(parent, "GameFontHighlight")
    b.words:SetPoint("LEFT", b, "RIGHT", 4, 0)
    b.words:SetText(text)
    b:SetHitRectInsets(0, -((tonumber((b.words:GetStringWidth())) or 70) + 6), 0, 0)
    b:SetScript("OnClick", click)
    return b
end

-- one of the two views as the game's own tab, standing on the list (owner, 2026-12-25: the small radios after
-- "Review:" got lost among all the rest); a plain button where the client lacks the template
function UI.ViewTab(parent, text, click)
    local ok, b = pcall(CreateFrame, "Button", nil, parent, "PanelTopTabButtonTemplate")
    local plain = not ok or not b
    if plain then b = UI.Button(parent, text, 90, 22) else b:SetText(text) end
    b:SetScript("OnClick", click)
    if not plain and PanelTemplates_TabResize then pcall(PanelTemplates_TabResize, b, 8, nil, 90) end
    function b:Pick(on)
        local set = on and PanelTemplates_SelectTab or PanelTemplates_DeselectTab
        if not plain and set then set(self) else self:SetEnabled(not on) end
        self.picked = on and true or false
    end
    return b
end

-- the game's gear button (the quest log's): the settings of a window
function UI.Gear(parent, name)
    local g = CreateFrame("Button", name, parent)
    local tex, hover = g:CreateTexture(nil, "ARTWORK"), g:CreateTexture(nil, "HIGHLIGHT")
    if ns.SetAtlas(tex, "questlog-icon-setting", true) and ns.SetAtlas(hover, "questlog-icon-setting", true) then
        g:SetSize(15, 16)
        hover:SetBlendMode("ADD")
        hover:SetAlpha(0.4)
    else
        g:SetSize(16, 16)
        tex:SetTexture("Interface\\Buttons\\UI-OptionsButton")
        tex:SetAllPoints()
        hover:SetTexture("Interface\\Buttons\\UI-Common-MouseHilight")
        hover:SetBlendMode("ADD")
        hover:SetAllPoints()
    end
    tex:SetPoint("CENTER")
    hover:SetPoint("CENTER")
    return g
end

-- the kinds you approved, listed inside a companion's body, each with its own way back. opts: get() -> { [itemID] = true },
-- forget(itemID). v:Fill() -> how many
function UI.ApprovedList(window, opts)
    local v = CreateFrame("Frame", nil, window.body)
    v:SetAllPoints()
    v.scroll = UI.Scroll(v, UI.SIDE_W - 46)
    v.scroll:SetPoint("TOPLEFT", 8, -8)
    v.scroll:SetPoint("BOTTOMRIGHT", -24, 6)
    v.none = UI.Text(v, "GameFontDisable")
    v.none:SetPoint("TOP", 0, -28)
    v.none:SetText("Nothing approved yet.")
    v.rows = UI.Pool(function()
        local row = UI.Row(v.scroll.content, 36)
        row.item = UI.ItemIcon(row, 28)
        row.item:SetPoint("LEFT", 4, 0)
        row.item:EnableMouse(false)
        row.name = UI.Text(row, "GameFontHighlight")
        row.name:SetPoint("LEFT", 40, 0)
        row.name:SetWidth(UI.SIDE_W - 46 - 70 - 44)
        row.name:SetWordWrap(false)
        row.drop = UI.Button(row, "Forget", 60, 18)
        row.drop:SetPoint("RIGHT", -6, 0)
        row.drop:SetScript("OnClick", function() if row.itemID then opts.forget(row.itemID) end end)
        row:Track(row.drop)
        UI.Tooltip(row.drop, { "Take the approval back", "It is to be reviewed again." })
        UI.Tooltip(row, function(tip, self)
            if not self.link then return false end
            tip:SetHyperlink(self.link)
        end)
        return row
    end)

    function v:Fill()
        local list = {}
        for itemID in pairs(opts.get() or {}) do
            local name, link, quality, _, _, _, _, _, _, icon = C_Item.GetItemInfo(itemID)
            -- (an item not in your bags may not be loaded yet: its icon is known at once, the rest is asked for)
            if not name then
                ns.AwaitItem(itemID)
                if C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(itemID) end
            end
            table.insert(list, { itemID = itemID, name = name, link = link or "item:" .. itemID, quality = quality,
                icon = icon or (C_Item.GetItemIconByID and C_Item.GetItemIconByID(itemID)) })
        end
        table.sort(list, function(a, b) return (a.name or tostring(a.itemID)) < (b.name or tostring(b.itemID)) end)
        local frames = {}
        for i, item in ipairs(list) do
            local row = self.rows:Get(i)
            row.itemID, row.link = item.itemID, item.link
            UI.SetItem(row.item, item.icon, item.quality, 1)
            row.name:SetText(item.name and UI.NameOf(item) or "Loading...")
            table.insert(frames, row)
        end
        self.rows:HideFrom(#list + 1)
        UI.Stack(self.scroll.content, frames)
        self.none:SetShown(#list == 0)
        return #list
    end
    return v
end

-- f = a UI.Companion of UI.SIDE_W x UI.SIDE_H. opts:
--   tool     { text, width, click(button) }: the place's own button in the head
--   menu     function(root): fills the gear's menu; menuText = the gear's tooltip (no menu: no gear)
--   tick     function(item, on): remembers a tick; refresh() = read everything again
--   view     function(item): what the card says of it (Card's view)
--   main     function(): the main button's click
--   pick     function(item): puts it on the cursor (the card's icon: a click or a drag; a row: a drag)
--   one      { text, click(item) }: a button in the card for this item alone
--   foot     room under the list for the place's own controls (f.foot)
--   views    a key: the page has two views, picked on the head line (kept in db.pageView[key]): "all" (after "Review:", the choice "List") = the list alone, the ticks and the
--            main button; "one" = one item in a card with its own buttons, in a lower window (UI.SIDE_ONE), no list, no ticks. f:View(), f:SetView(view),
--            f:Position() = the place of the one looked at, and how many there are. Such a page has no ticks and no gear; an item
--            with skipped = true stands under "Skipped for now" at the foot of the list
--   rowOpens with views: the list's rows have no buttons of their own, a click shows that item one by one
--   line2    the views on a line of their own under the head; button { text, click(button) } at its right end
--   section  a title: the head text and the tool stand in a framed part of their own at the top, the list under it
--   summary  with a section: function() -> the place's settings, { { name, value }, ... } (three at most), beside the button that
--            changes them
--   look     "auction": the auction house's own art (rounded icons, striped lines, the Sell tab's titles)
--   height   the window's height, where UI.SIDE_H is not enough
--   words    WORDS above
-- f.chosen = true: the item shown is there because of a click (the page's refresh takes it back)
-- f:SetList(sections, empty): sections = { { title, items } }, an item = { key, link, itemID, icon, quality, count, name,
-- note (grey, under the name), value (at the right), ticked (nil: cannot go) }; f:Current(), f:Look(key), f:SetMain(text, on),
-- f:Cover(view, { main, back, height }) (another view in place of the list and the card, with its own buttons; under: room below its box; nil: none)
function UI.SidePage(f, opts)
    -- a part of the head, as a section of the settings: its title, what it says, the game's gold line under it
    -- (owner, 2026-12-25: two gold-rimmed boxes under each other read as two alerts)
    local function Box(parent, y)
        local box
        if split then
            box = Inset(parent)
            Darken(box)
        else
            box = CreateFrame("Frame", nil, parent)
            -- (owner, 2026-12-27: no gold lines between the parts: each part's title is underlined, as a section's header)
            local line = UI.Divider(box)
            line:SetPoint("TOPLEFT", 8, -24)
            line:SetPoint("TOPRIGHT", -8, -24)
        end
        box:SetPoint("TOPLEFT", 8, y)
        box:SetPoint("TOPRIGHT", -8, y)
        box:SetHeight(split and SPLIT_H or SECTION_EXTRA)
        return box
    end
    UI.Page(f)
    if not (look and Ground(f.body, "auctionhouse-background-sell-right")) then Darken(f.body) end
    local at, key, items, cover = 1, nil, {}, nil   -- (the row looked at: its place in the list, whose it is)
    local seen   -- (the one last scrolled to)
    local listH = 0
    local order, orders = {}, 0   -- (one by one: each key's place, given when it is first seen)
    local look = opts.look
    local width = opts.look and UI.AUCTION_W or UI.SIDE_W
    local cardW = width - 14
    local rowH = look and 44 or ROW_H
    local sectionH = opts.section and SECTION_EXTRA or 0
    local summaryH = opts.summary and SUMMARY_H + 4 or 0
    local tall = opts.height or UI.SIDE_H
    -- (owner, 2026-12-28: in the auction's look the scan and the settings stand side by side, each in a black box of its
    -- own, its grey frame being what parts them)
    local split = opts.look and opts.section and opts.summary and true or false
    local HALF = split and math.floor((width - 14 - 4) / 2) or nil
    if split then sectionH, summaryH = SPLIT_H + 4, 0 end
    -- (the title over the tabs; the auction look goes without, its rows are taller and the screen is not)
    local reviewH = opts.section and opts.views and not opts.look and 26 or 0
    local reviewTitle
    local extraH = (opts.line2 and LINE_H or 0) + sectionH + summaryH + reviewH
    -- (a view over the page starts under the live part: the tabs and the summary are not for it)
    local coverTop = TOP + sectionH
    local TOP, ONE = TOP + extraH, math.min(UI.SIDE_ONE + extraH, tall)
    if opts.height then ONE = tall end   -- (the chart needs the room)
    local least = ONE   -- (the list's own least height)
    if not opts.height then ONE = math.min(opts.oneHeight or CARD_ONLY + extraH, tall) end   -- (one by one only: a chart needs room there)
    if opts.height and f.SetClampedToScreen then f:SetClampedToScreen(true) end
    local words = setmetatable(opts.words or {}, { __index = WORDS })

    -- (owner, 2026-12-27: "quite good, but not the real thing yet") the bank's stone under the head, as in Bank Buddy
    local stone = not look and UI.Stone(f) or nil   -- (the auction house's own window stands on the game's marble)

    -- the head
    -- the gear sits in the title bar, left of the close button, as on the bag window
    f.gear = UI.Gear(f)
    if f.CloseButton then
        f.gear:SetPoint("RIGHT", f.CloseButton, "LEFT", -2, 0)
    else
        f.gear:SetPoint("TOPRIGHT", -28, -5)
    end
    local title = type(f.TitleContainer) == "table" and f.TitleContainer or f
    f.gear:SetFrameLevel((tonumber((title:GetFrameLevel())) or 1) + 6)
    f.gear:SetScript("OnClick", function(self)
        if GameTooltip.Hide then GameTooltip:Hide() end
        if MenuUtil and MenuUtil.CreateContextMenu then
            MenuUtil.CreateContextMenu(self, function(_, root) opts.menu(root) end)
        end
    end)
    UI.Tooltip(f.gear, { opts.menuText or (_G.SETTINGS or "Settings") })
    f.gear:SetShown(opts.menu ~= nil and not opts.views)
    local right
    if opts.tool then
        f.tool = UI.Button(f.toolbar, opts.tool.text, opts.tool.width or 100, 22)
        f.tool:SetPoint("RIGHT", right or f.toolbar, right and "LEFT" or "RIGHT", right and -8 or 0, 0)
        right = f.tool
        f.tool:SetScript("OnClick", opts.tool.click)
    end
    f.head = UI.Text(f.toolbar, "GameFontHighlight")
    f.head:SetPoint("LEFT", 2, 0)
    f.head:SetPoint("RIGHT", right or f.toolbar, right and "LEFT" or "RIGHT", -8, 0)
    f.head:SetWordWrap(true)
    if f.head.SetMaxLines then f.head:SetMaxLines(2) end
    if opts.section then
        -- (owner, 2026-12-25: the scan is an important part, not a line beside the rest: a section of its own at the
        -- top, the selling under it)
        -- (owner, 2026-12-25: in the list's deep black frame it read as more list) the game's gold-rimmed box, warmer
        -- (owner, 2026-12-25) under the portrait, the window's whole width
        local box = Box(f, -60)
        f.section = box
        local title = UI.Text(box, "GameFontNormal")
        title:SetPoint("TOPLEFT", 10, -8)
        title:SetText(opts.section)
        if f.tool then
            f.tool:SetParent(box)
            f.tool:ClearAllPoints()
            -- (owner, 2026-12-27: the button ran into the section's line) under the line, level with the text
            f.tool:SetPoint("TOPRIGHT", box, "TOPRIGHT", split and -6 or -8, split and -5 or -29)
            if split then f.tool:SetWidth(100) end
        end
        f.head:SetParent(box)
        f.head:ClearAllPoints()
        f.head:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -9)
        if split then
            -- (the button stands by the title: the line under them has the box's width)
            f.head:SetPoint("RIGHT", box, "RIGHT", -8, 0)
        else
            f.head:SetPoint("RIGHT", f.tool or box, f.tool and "LEFT" or "RIGHT", -8, 0)
        end
        f.head:SetJustifyH("LEFT")
        if f.head.SetFontObject and _G.GameFontHighlightSmall then f.head:SetFontObject(_G.GameFontHighlightSmall) end
    end

    -- the card, and the list's inset ending over it
    f.card = Card(f, cardW, CARD_H, look)
    f.card:SetPoint("BOTTOMLEFT", 8, FOOT)
    local function Lay(bottom, card)
        f.body:ClearAllPoints()
        f.body:SetPoint("TOPLEFT", 8, -(cover and coverTop or TOP))
        f.body:SetPoint("BOTTOMRIGHT", -6, bottom)
        f.card:SetShown(card)
    end
    if opts.foot then
        f.foot = CreateFrame("Frame", nil, f.body)
        f.foot:SetPoint("BOTTOMLEFT", 8, 4)
        f.foot:SetPoint("BOTTOMRIGHT", -8, 4)
        f.foot:SetHeight(opts.foot)
        f.scroll:ClearAllPoints()
        f.scroll:SetPoint("TOPLEFT", 8, -6)
        f.scroll:SetPoint("BOTTOMRIGHT", -22, opts.foot + 8)
    end

    -- the footer: the main button at its right end, the status in what is left
    f.main = UI.Button(f.footer, "", 120, 22)
    f.main:SetPoint("RIGHT", 0, 0)
    f.main:SetScript("OnClick", function() if cover and cover.main then cover.main() elseif opts.main then opts.main() end end)
    f.back = UI.Button(f.footer, _G.BACK or "Back", 80, 22)
    f.back:SetPoint("LEFT", 0, 0)
    f.back:Hide()
    f.back:SetScript("OnClick", function() if cover and cover.back then cover.back() end end)
    f.status:SetPoint("RIGHT", f.main, "LEFT", -8, 0)
    f.status:SetJustifyH("LEFT")
    f.status:SetWordWrap(true)

    if not opts.main then f.main:SetWidth(1) end   -- (a page that only shows its list: the status has the line)
    function f:SetMain(text, on)
        self.main:SetText(text)
        self.main:SetEnabled(on and true or false)
        -- (it grows to the left: its right end, where you click, stays)
        local w = tonumber((self.main.GetTextWidth and self.main:GetTextWidth())) or 0
        self.main:SetWidth(math.max(120, math.min(236, math.ceil(w) + 28)))
    end

    -- the card's own buttons
    f.keep = UI.Button(f.card, "Put on a list", 106, 22)
    f.keep:SetPoint("BOTTOMLEFT", PAD, 8)
    UI.Tooltip(f.keep, opts.views and { words.neverName, words.neverTip }
        or { "Put on a list", "The lists decide where it goes from now on." })
    f.skip = UI.Button(f.card, "Skip", 70, 22)
    UI.Tooltip(f.skip, opts.views and { "Skip for now", words.skipTip }
        or { "Skip", "Takes its tick off and shows the next one." })
    if opts.one then
        f.one = UI.Button(f.card, opts.one.text, 90, 22)
        f.one:SetPoint("BOTTOMRIGHT", -PAD, 8)
        f.skip:SetPoint("RIGHT", f.one, "LEFT", -4, 0)
        f.one:SetScript("OnClick", function() local item = f:Current() if item then opts.one.click(item) end end)
    else
        f.skip:SetPoint("BOTTOMRIGHT", -PAD, 8)
    end
    -- the card's buttons go with the card that shows
    local function Buttons(card)
        f.keep:SetParent(card)
        f.keep:ClearAllPoints()
        f.keep:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", PAD, 8)
        f.skip:SetParent(card)
        f.skip:ClearAllPoints()
        if opts.one then
            f.one:SetParent(card)
            f.one:ClearAllPoints()
            f.one:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -PAD, 8)
            f.skip:SetPoint("RIGHT", f.one, "LEFT", -4, 0)
        else
            f.skip:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -PAD, 8)
        end
    end

    -- (owner, 2026-12-28) a visit opens as you left it last, or always with the view your setting names
    -- (Settings > Side windows, db.pageStart[key]: "all" | "one"; none: as last left)
    local visit   -- (the view picked since it opened)
    function f:View()
        if not opts.views then return nil end
        local view = ns.db.pageStart and ns.db.pageStart[opts.views]
        if view == "all" or view == "one" then view = visit or view
        else view = ns.db.pageView and ns.db.pageView[opts.views] end
        return view == "one" and "one" or "all"
    end

    function f:SetView(view)
        ns.db.pageView = ns.db.pageView or {}
        ns.db.pageView[opts.views], visit = view, view
        seen, self.chosen = nil, true
        opts.refresh()
    end

    -- (owner, 2026-12-27: "sometimes the arrow takes two clicks") two equal stacks of an item have the same card, so stepping
    -- from one to the other looked like nothing happened: one by one they are one place
    local function Same(a, b)
        return a == b or a.itemID ~= nil and a.itemID == b.itemID and a.link == b.link and (a.count or 1) == (b.count or 1)
    end
    -- the next one with another card, by = 1 or -1 (itself when there is none)
    local function Other(by)
        for step = 1, #items - 1 do
            local item = items[(at - 1 + by * step) % #items + 1]
            if not Same(item, items[at]) then return item end
        end
        return items[at]
    end
    -- the place of the one looked at, how many places there are, and how many stacks stand at this one
    function f:Position()
        local firsts, place, twins = {}, 1, 0
        for _, item in ipairs(items) do
            local found
            for i, first in ipairs(firsts) do if Same(first, item) then found = i break end end
            if not found then table.insert(firsts, item) found = #firsts end
            if items[at] and Same(item, items[at]) then place, twins = found, twins + 1 end
        end
        return place, #firsts, twins
    end

    if opts.views then
        f.single = Card(f, cardW, ONE - TOP - FOOT - LINK_H, look)
        f.single.pick = opts.pick
        f.single.charted = true
        f.single:SetPoint("BOTTOMLEFT", 8, FOOT + LINK_H)
        -- the item's Wowhead page, to copy: the row under the mouse, or the one in the card
        local copy = IsMacClient and IsMacClient() and "Cmd+C" or "Ctrl+C"
        f.link = UI.CopyBox(f, cardW - 16, "Point at an item: " .. copy .. " copies its Wowhead link")
        f.link:SetPoint("BOTTOMLEFT", 18, FOOT)
        -- the two views as tabs on the list's top; a line of their own for them where the head line has a text
        local line = f.toolbar
        if opts.line2 then
            line = CreateFrame("Frame", nil, f)
            local down = split and -61 - sectionH or opts.section and -61 - SECTION_EXTRA - summaryH or -56 - summaryH
            line:SetPoint("TOPLEFT", opts.section and 14 or 64, down)
            line:SetPoint("TOPRIGHT", -14, down)
            line:SetHeight(LINE_H)
        end
        if opts.button then
            f.extra = UI.Button(opts.summary and f or line, opts.button.text, 80, 22)
            if opts.summary then
                -- (owner, 2026-12-25: beside the portrait it was crammed and small: a part of its own, like the scan's,
                -- with what the place does by your settings and the button that changes them)
                local box = Box(f, -60 - (opts.section and not split and SECTION_EXTRA + 4 or 0))
                if not split then box:SetHeight(SUMMARY_H) end
                if split then
                    box:ClearAllPoints()
                    box:SetPoint("TOPRIGHT", f, "TOPRIGHT", -6, -60)
                    box:SetWidth(HALF)
                    f.section:ClearAllPoints()
                    f.section:SetPoint("TOPLEFT", f, "TOPLEFT", 8, -60)
                    f.section:SetWidth(HALF)
                end
                f.settingsBox = box
                local title = UI.Text(box, "GameFontNormal")
                title:SetPoint("TOPLEFT", 10, -8)
                title:SetText("Default settings")
                f.extra:SetParent(box)
                f.extra:SetPoint("TOPRIGHT", box, "TOPRIGHT", split and -6 or -8, split and -5 or -29)
                -- (owner, 2026-12-27: "a tab between the two, the settings in one column") the names in gold, the values in
                -- white under each other, as far in as the longest name wants
                f.summary = {}
                for i = 1, 3 do
                    local line = { name = UI.Text(box, "GameFontNormalSmall"), value = UI.Text(box, "GameFontHighlightSmall") }
                    line.name:SetPoint("TOPLEFT", 10, -(29 + (i - 1) * 13))
                    f.summary[i] = line
                end
                function f.summary:Fill(list)
                    local wide = 0
                    for i, line in ipairs(self) do
                        line.name:SetText(list[i] and list[i][1] or "")
                        line.value:SetText(list[i] and list[i][2] or "")
                        wide = math.max(wide, tonumber((line.name:GetStringWidth())) or 0)
                    end
                    local x = 10 + math.ceil(wide) + (split and 10 or 16)
                    for i, line in ipairs(self) do
                        line.value:ClearAllPoints()
                        line.value:SetPoint("TOPLEFT", x, -(29 + (i - 1) * 13))
                        line.value:SetWidth(split and HALF - x - 6 or width - 28 - 94 - x)   -- (up to the button)
                    end
                end
            else
                f.extra:SetPoint("RIGHT", 0, 0)
            end
            f.extra:SetScript("OnClick", opts.button.click)
        end
        if reviewH > 0 then
            -- (owner, 2026-12-25: the third part of the head has its name too)
            reviewTitle = UI.Text(f, "GameFontNormal")
            reviewTitle:SetPoint("TOPLEFT", 18, -60 - (opts.section and sectionH + 4 or 0) - summaryH - 2)
            reviewTitle:SetText("Review")
            f.reviewLine = UI.Divider(f)
            f.reviewLine:SetPoint("TOPLEFT", reviewTitle, "BOTTOMLEFT", 0, -4)
            f.reviewLine:SetPoint("RIGHT", f, "RIGHT", -16, 0)
        end
        f.tabs = {
            all = UI.ViewTab(f, "List", function() f:SetView("all") end),
            one = UI.ViewTab(f, "Detail", function() f:SetView("one") end),
        }
        -- (their foot on the list's top edge, clear of the portrait; "one by one" has its card there)
        f.tabs.all:SetPoint("BOTTOMLEFT", f, "TOPLEFT", opts.section and 18 or 66, -TOP - 1)
        f.tabs.one:SetPoint("LEFT", f.tabs.all, "RIGHT", 2, 0)
    end

    local function Page(item)
        return item and item.itemID and (ns.WowheadURL(item.itemID):gsub("#comments$", "")) or ""
    end

    local function Lists(owner, item)
        if item and ns.PocketMenu then ns.PocketMenu(owner, item.itemID, ns.CharKey(), function() return true end, item.link) end
    end
    f.keep:SetScript("OnClick", function(self) Lists(self, f:Current()) end)

    function f:Current() return items[at] end
    -- the one an arrow goes to: 1 = the next, -1 = the one before (nil: there is no other)
    function f:Neighbour(by)
        local item = items[at] and Other(by)
        return item ~= items[at] and item or nil
    end
    -- look at one: by its key; nothing: wherever the next one that goes is
    function f:Look(wanted) key = wanted end

    -- the next one that goes, from here down, then from the top; else the one at this place
    local function Settle()
        if key then
            for i, item in ipairs(items) do if item.key == key then at = i return end end
        end
        at = math.max(1, math.min(at, #items))
        for step = 0, #items - 1 do
            local i = (at + step - 1) % #items + 1
            if items[i].ticked then at = i break end
        end
        key = items[at] and items[at].key
    end

    f.skip:SetScript("OnClick", function()
        local item = f:Current()
        if not item then return end
        if opts.undoSkip and item.ticked == false and item.skipped ~= false then
            opts.tick(item, true)
            key = item.key
            opts.refresh()
            return
        end
        -- (one by one: always to the next, also when nothing is ticked any more)
        local after = f:View() == "one" and Other(1)
        opts.tick(item, false)
        -- (one by one its equal stacks go with it: the same card again would look like a skip that did not work)
        if after then
            for _, twin in ipairs(items) do if twin.ticked and Same(twin, item) then opts.tick(twin, false) end end
        end
        key = after and after.key or nil
        f.chosen = after and true or nil
        opts.refresh()
    end)

    -- a small button of a row, shown only under the mouse: thirty of them at once would be noise
    -- (owner, 2026-12-26: words, at the row's top right, where nothing else stands: the price and the note stay)
    local function RowButton(row, text, width, x, click)
        local b = UI.Button(row, text, width, 18)
        b:SetPoint("TOPRIGHT", x, -3)
        b:SetScript("OnClick", click)
        b:Hide()
        row:Track(b)
        return b
    end

    -- (a page with two views has no ticks: two buttons on the row under the mouse)
    local function RowButtons(row)
        row.check:Hide()
        row.item:SetPoint("LEFT", 6, 0)
        row.name:SetPoint("TOPLEFT", TEXT_X - 24, -6)
        row.name:SetWidth(f.listWidth - TEXT_X + 24 - 6)
        row.note:SetPoint("BOTTOMLEFT", TEXT_X - 24, 6)
        if opts.rowOpens then
            -- (owner, 2026-12-27: no buttons on a row here: a click goes to the item's own page)
            row.showButtons = function()
                row.name:SetWidth(f.listWidth - TEXT_X + 24 - 6)
                row.name:SetWordWrap(false)
            end
            if f.link.rows then
                table.insert(f.link.rows, row)
                row:HookScript("OnEnter", function() if row.entry then f.link:Fill(Page(row.entry)) end end)
                row:HookScript("OnLeave", function() f.link:Release() end)
            end
            return
        end
        row.drop = RowButton(row, "Skip", 52, -4, function()
            if not row.entry then return end
            opts.tick(row.entry, not row.entry.ticked)
            opts.refresh()
        end)
        row.list = RowButton(row, "To list...", 70, -58, function(self)
            if row.entry then Lists(self, row.entry) end
        end)
        UI.Tooltip(row.drop, function(tip)
            if not row.entry then return false end
            tip:SetText(row.entry.ticked and "Skip for now" or words.take, 1, 1, 1)
        end)
        UI.Tooltip(row.list, { words.neverName, words.neverTip })
        local function Show(on)
            row.drop:SetShown(on and row.entry ~= nil and row.entry.ticked ~= nil)
            row.list:SetShown(on)
            -- (the name gives way to them, nothing else)
            row.name:SetWidth(f.listWidth - TEXT_X + 24 - 6 - (on and 128 or 0))
            row.name:SetWordWrap(false)
        end
        row.showButtons = Show
        if f.link.rows then
            table.insert(f.link.rows, row)
            row:HookScript("OnEnter", function() if row.entry then f.link:Fill(Page(row.entry)) end end)
            row:HookScript("OnLeave", function() f.link:Release() end)
        end
        if type(row.onEnter) == "table" then
            table.insert(row.onEnter, function() Show(true) end)
            table.insert(row.onLeave, function() Show(false) end)
        end
    end

    -- one by one: back and on without deciding, the place between the two
    if opts.views then
        local function Turn(by)
            if #items == 0 then return end
            key, f.chosen = Other(by).key, true
            opts.refresh()
        end
        local function Arrow(name, x, by)
            local b = CreateFrame("Button", nil, f.footer)
            b:SetSize(28, 28)
            b:SetPoint("CENTER", x + (opts.one and 0 or -60), 0)
            local art = "Interface\\Buttons\\UI-SpellbookIcon-" .. name .. "Page-"
            b:SetNormalTexture(art .. "Up")
            b:SetPushedTexture(art .. "Down")
            b:SetDisabledTexture(art .. "Disabled")
            b:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
            b:SetScript("OnClick", function() Turn(by) end)
            return b
        end
        f.prev, f.next = Arrow("Prev", -52, -1), Arrow("Next", 52, 1)
        f.place = UI.Text(f.footer, "GameFontNormalSmall")
        f.place:SetPoint("CENTER", opts.one and 0 or -60, 0)
    end

    f.rows = UI.Pool(function()
        local row = UI.Row(f.content, rowH)
        row.check = UI.Checkbox(row)
        row.check:SetPoint("LEFT", 0, 0)
        row:Track(row.check)
        row.item = UI.ItemIcon(row, look and 34 or 32)
        row.item:SetPoint("LEFT", 30, 0)
        if look then
            Round(row.item)
            row.stripe = Stripe(row)
            row.stripe:SetAllPoints()
        end
        row.item:EnableMouse(false)
        row.name = UI.Text(row, "GameFontHighlight")
        row.name:SetPoint("TOPLEFT", TEXT_X, -6)
        row.name:SetWidth(f.listWidth - TEXT_X - 6)
        row.value = UI.Text(row, look and "GameFontHighlight" or "GameFontHighlightSmall")
        row.value:SetJustifyH("RIGHT")
        row.value:SetPoint("BOTTOMRIGHT", -6, 6)
        row.note = UI.Text(row, "GameFontDisableSmall")
        row.note:SetPoint("BOTTOMLEFT", TEXT_X, 6)
        row.note:SetPoint("BOTTOMRIGHT", row.value, "BOTTOMLEFT", -6, 0)
        row.check:SetScript("OnClick", function(self)
            if not row.entry then return end
            opts.tick(row.entry, self:GetChecked() and true or false)
            opts.refresh()
        end)
        if row.RegisterForClicks then row:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
        row:SetScript("OnClick", function(self, button)
            if not self.entry or Linked(self.entry.link) then return end
            key = self.entry.key
            if opts.rowOpens and button ~= "RightButton" then f:SetView("one") return end
            opts.refresh()
            if button == "RightButton" then Lists(self, self.entry) end
        end)
        UI.Tooltip(row, function(tip, self)
            if not (self.entry and self.entry.link) then return false end
            tip:SetHyperlink(self.entry.link)
        end)
        if opts.views then RowButtons(row) end
        -- (dragged off the list as out of a bag; a click still only looks at it)
        if opts.pick then
            if row.RegisterForDrag then row:RegisterForDrag("LeftButton") end
            row:SetScript("OnDragStart", function(self) if self.entry then opts.pick(self.entry) end end)
        end
        return row
    end)
    -- a section's name, with a tick for all of it over the rows' own
    f.sections = UI.Pool(function()
        local h = UI.SectionHeader(f.content)
        -- (a warm band that runs out to the right, as the lists' names have in Bank Buddy)
        local band = h:CreateTexture(nil, "BACKGROUND")
        band:SetPoint("TOPLEFT", 0, -4)
        band:SetPoint("BOTTOMRIGHT", 0, 3)
        band:SetColorTexture(1, 1, 1, 1)
        if band.SetGradient and CreateColor then
            local r, g, b = UI.GOLD[1], UI.GOLD[2], UI.GOLD[3]
            band:SetGradient("HORIZONTAL", CreateColor(r, g, b, 0.16), CreateColor(r, g, b, 0))
        else
            band:Hide()
        end
        h.check = UI.Checkbox(h)
        h.check:SetPoint("BOTTOMLEFT", 0, 1)
        h.check:SetScript("OnClick", function(self)
            local on = self:GetChecked() and true or false
            for _, item in ipairs(h.items or {}) do
                if item.ticked ~= nil then opts.tick(item, on) end
            end
            opts.refresh()
        end)
        return h
    end)

    local function FillRow(row, item)
        row.entry = item
        row.check:SetShown(item.ticked ~= nil and not opts.views)
        row.check:SetChecked(item.ticked and true or false)
        if rawget(row, "drop") then
            row.drop:SetText(item.ticked and "Skip" or words.add)
        end
        UI.SetItem(row.item, item.icon, item.quality, item.count)
        row.name:SetText(UI.NameOf(item))
        row.note:SetText(item.note or "")
        row.value:SetText(item.value or "")
        local alpha = item.ticked and 1 or 0.5
        row.item:SetAlpha(alpha)
        row.name:SetAlpha(alpha)
        row.value:SetAlpha(alpha)
        if opts.views then row.showButtons(row.IsMouseOver and row:IsMouseOver() and true or false) end
        -- (owner, 2026-12-27) in a list with a "Detail" no row stays lit: only the one under the mouse
        row.selected:SetShown(item == items[at] and f:View() ~= "all")
    end

    -- the one looked at is in sight when it moves on (its section's name too, going up)
    local function InSight(top)
        local view = tonumber((f.scroll:GetHeight())) or 0
        local offset = tonumber((f.scroll:GetVerticalScroll())) or 0
        if view < 2 * rowH then return end
        if top < offset then
            f.scroll:SetVerticalScroll(math.max(0, top - 30))
        elseif top + rowH > offset + view then
            f.scroll:SetVerticalScroll(top + rowH - view)
        end
    end

    function f:SetList(sections, empty)
        -- in the list, what you skipped goes to the foot, so what the button takes stands together
        if self:View() == "all" then
            local kept, skipped = {}, {}
            for _, s in ipairs(sections) do
                local stay = {}
                for _, item in ipairs(s.items) do table.insert(item.skipped and skipped or stay, item) end
                table.insert(kept, { title = s.title, items = stay })
            end
            table.insert(kept, { title = "Skipped for now", items = skipped })
            sections = kept
        end
        items = {}
        for _, s in ipairs(sections) do
            for _, item in ipairs(s.items) do table.insert(items, item) end
        end
        -- one by one the order holds for the visit: a price found on the way would move the cards under the arrows
        if self:View() == "one" then
            for _, item in ipairs(items) do
                if not order[item.key] then orders = orders + 1 order[item.key] = orders end
            end
            table.sort(items, function(a, b) return order[a.key] < order[b.key] end)
        else
            order, orders = {}, 0
        end
        Settle()
        local frames, r, h, top = {}, 0, 0, nil
        for _, s in ipairs(sections) do
            if #s.items > 0 then
                h = h + 1
                local head = self.sections:Get(h)
                local on, can = 0, 0
                for _, item in ipairs(s.items) do
                    if item.ticked ~= nil then can = can + 1 end
                    if item.ticked then on = on + 1 end
                end
                head.items = s.items
                head:Set(s.title, #s.items)
                head.label:ClearAllPoints()
                -- (no tick for a whole section on a page with two views: the owner did not want it)
                head.label:SetPoint("BOTTOMLEFT", opts.views and 4 or 32, 8)
                head.check:SetShown(can > 0 and not opts.views)
                head.check:SetChecked(can > 0 and on == can)
                table.insert(frames, head)
                for _, item in ipairs(s.items) do
                    r = r + 1
                    local row = self.rows:Get(r)
                    FillRow(row, item)
                    if look then row.stripe:SetShown(r % 2 == 1) end
                    if item == items[at] then top = #frames * rowH - h * (rowH - head.height) end
                    table.insert(frames, row)
                end
            end
        end
        self.rows:HideFrom(r + 1)
        self.sections:HideFrom(h + 1)
        listH = UI.Stack(self.content, frames)
        if top and key ~= seen then InSight(top) end
        seen = key
        self.empty:SetText(empty or "")
        self.empty:SetShown(#items == 0 and not cover)
        local current, one = items[at], self:View() == "one"
        if current then
            local card = one and self.single or self.card
            if opts.views then Buttons(card) end
            card:Set(current, opts.view(current))
            if opts.views then
                self.keep:SetText(words.never)
                -- (as wide as its words; the auction window's is longer)
                local kw = tonumber((self.keep.GetTextWidth and self.keep:GetTextWidth())) or 0
                self.keep:SetWidth(math.max(106, math.ceil(kw) + 24))
                self.skip:SetText(one and "Skip for now" or "Skip")
                self.skip:SetWidth(one and 100 or 70)
                if opts.one and opts.one.label then
                    self.one:SetText(opts.one.label(current))
                    self.one:SetWidth(look and 100 or 112)   -- (as Skip for now; it was huge)
                end
                local place, places, twins = self:Position()
                self.place:SetText(place .. " of " .. places)
                self.prev:SetEnabled(places > 1)
                self.next:SetEnabled(places > 1)
                if one and twins > 1 then
                    local sub = card.sub:GetText()
                    card.sub:SetText((type(sub) == "string" and sub ~= "" and sub .. ", " or "") .. twins .. " stacks like this")
                end
            end
            if one and self.link.url ~= Page(current) then
                self.link.url = Page(current)
                self.link:SetText(self.link.url)
            end
            -- (no buttons on the rows: the same button takes a skip back)
            local undo = opts.undoSkip and current.ticked == false and current.skipped ~= false
            if opts.undoSkip then self.skip:SetText(undo and "Undo skip" or "Skip") end
            self.skip:SetEnabled((undo or one and select(2, self:Position()) > 1 or current.ticked) and true or false)
            if opts.one then self.one:SetEnabled(current.ticked ~= nil) end
        end
        self:Size()
    end

    -- (owner, 2026-12-27) a short list left most of the window black: as tall as what it lists, one card at least. It only
    -- grows during a visit, so nothing jumps under the mouse while things are sold or sent
    local visitH = 0
    local function ListHeight()
        local need = TOP + 12 + listH + (opts.foot and opts.foot + 2 or 0) + FOOT + LINK_H
        visitH = math.max(visitH, math.min(tall, math.max(least, need)))
        return visitH
    end

    -- small with nothing to list; a view over the page has all of it
    function f:Size()
        local small = #items == 0 and not cover
        local view = not small and not cover and self:View()
        Lay(small and 8 or view == "all" and FOOT + LINK_H or cover and FOOT + (cover.under or 0) or FOOT + CARD_H + 4,
            not small and not cover and not view)
        if opts.views then
            for name, tab in pairs(self.tabs) do
                tab:SetShown(view and true or false)
                tab:Pick(name == view)
            end
            if reviewTitle then
                reviewTitle:SetShown(view and true or false)
                f.reviewLine:SetShown(view and true or false)
            end
            for _, b in ipairs({ self.prev, self.next, self.place }) do b:SetShown(view == "one") end
            self.single:SetShown(view == "one")
            self.body:SetShown(view ~= "one")
            -- (a view over the page without a main button of its own has only Back)
            self.main:SetShown(cover and cover.main ~= nil or not cover and opts.main ~= nil and (view ~= "one" or not opts.one or opts.oneMain == true))
            if opts.button then self.extra:SetShown(not cover) end   -- (also with nothing to list)
            if opts.summary then
                -- (owner, 2026-12-27: over the settings themselves it only said them twice)
                self.settingsBox:SetShown(not cover)
                self.summary:Fill(opts.summary())
                -- (with the settings' own box away, the scan's has the whole width)
                if split then self.section:SetWidth(cover and width - 14 or HALF) end
            end
            self.link:SetShown(view and true or false)
        end
        if stone then
            stone:ClearAllPoints()
            stone:SetPoint("TOPLEFT", 2, -21)
            stone:SetPoint("BOTTOMRIGHT", -2, small and 3 or FOOT - 2)
        end
        self.scroll:SetShown(not cover)
        self.footer:SetShown(not small)
        self.back:SetShown(cover ~= nil)
        self.status:SetShown(not cover and view ~= "one")
        if opts.foot then self.foot:SetShown(not small and not cover) end
        local h = small and UI.SIDE_SMALL + sectionH + summaryH + reviewH or cover and cover.height and (cover.fit or #items == 0) and cover.height + sectionH or view == "one" and ONE or view == "all" and ListHeight() or tall
        if self.tall ~= h then
            self.tall = h
            self:SetHeight(h)
            if self:IsShown() then self:Place() end
        end
    end

    -- before SetList, which lays the page out
    function f:Cover(view, clicks)
        if cover and cover.frame ~= view then cover.frame:Hide() end
        cover = view and { frame = view, main = clicks.main, back = clicks.back, height = clicks.height, fit = clicks.fit, under = clicks.under } or nil
        if view then view:Show() end
    end

    -- a new visit starts at the top
    f:HookScript("OnHide", function()
        if f.link and f.link.ClearFocus then f.link:ClearFocus() end
        if not f.steppingAside then at, key, visitH, order, orders, visit = 1, nil, 0, {}, 0, nil end
    end)
    return f
end
