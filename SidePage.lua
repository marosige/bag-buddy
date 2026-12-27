--[[
Bag Buddy - the page of a companion, the same at every place (vendor, auction house, mailbox, trade), from the top:
  head     one live line about the place, the place's own tool (the scan, a request) and the gear: this place's settings
  list     what goes from here, in sections; a tick = it goes, a click on a row = look at it
  card     the one you look at: what its tooltip says written out, why it goes, what it brings, and what else to do with it
  footer   what the ticks come to, and beside it the one main button
The window is as tall as its list and never shrinks during a visit, the card keeps its height: nothing moves under the mouse. With
nothing to list it is small.
]]

local ADDON, ns = ...
local UI = ns.UI

UI.SIDE_W, UI.SIDE_H, UI.SIDE_SMALL = 404, 660, 150
UI.SIDE_ONE = 426           -- one by one: a window only as tall as one card needs
local CARD_H, ROW_H, PAD, FOOT = 270, 40, 10, 40
local TEXT_X = 70          -- a row's text, right of its tick and icon
local TOP = 62             -- the body's top, under the head line
local LINK_H = 26          -- the Wowhead link's line over the footer (a page with two views)
local SECTION_EXTRA = 56   -- how much lower a page with a section of its own starts its list (opts.section)
local SUMMARY_H = 68       -- the place's settings in three short lines (opts.summary)
local LINE_H = 30          -- the views' own line, where the head line has a text of the place (opts.line2)
-- what a page with two views calls its two ways out; a place overrides them (opts.words)
local WORDS = {
    never = "Never sell...", neverName = "Never sell", neverTip = "Pick the list it belongs to instead: it is not offered here again.",
    skipTip = "Not sold this visit; next time it is offered again.", take = "Sell it after all", add = "Sell",
}
local MAX_LINES = 14       -- lines of a tooltip read at most
local PRICE_H, NOTE_GAP = 16, 2

-- (pure-ish) the lines of an item's tooltip after its name: { { text, r, g, b }, ... }
function ns.TooltipTextLines(link, itemID)
    local out = {}
    local get = C_TooltipInfo and (link and C_TooltipInfo.GetHyperlink or itemID and C_TooltipInfo.GetItemByID)
    if not get then return out end
    local ok, data = pcall(get, link or itemID)
    if not (ok and type(data) == "table" and data.lines) then return out end
    if TooltipUtil and TooltipUtil.SurfaceArgs then pcall(TooltipUtil.SurfaceArgs, data) end
    for i, line in ipairs(data.lines) do
        if i > 1 and #out < MAX_LINES then
            if TooltipUtil and TooltipUtil.SurfaceArgs then pcall(TooltipUtil.SurfaceArgs, line) end
            local left, right = line.leftText, line.rightText
            if type(left) == "string" and left ~= "" then
                local text = (type(right) == "string" and right ~= "") and (left .. "   " .. right) or left
                local c = line.leftColor
                table.insert(out, { text = text, r = c and c.r or 1, g = c and c.g or 1, b = c and c.b or 1 })
            end
        end
    end
    return out
end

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

-- a price of the card: of one, and of all of it when there are more
function UI.PriceRow(label, each, count)
    return { label, ns.Money(each), count > 1 and ns.Money(each * count) or nil }
end

-- the auction house beside "A vendor pays": the number vendor or auction is decided by, as on the tooltip
function UI.AuctionRow(itemID, count)
    local each = ns.AuctionOn() and ns.AuctionPays(itemID)
    if not each then return nil end
    return { "Auction pays", ns.Money(each), count > 1 and ns.Money(ns.AuctionPays(itemID, count)) or nil }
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
-- notes = { grey lines } }. The buttons keep the foot, the notes and prices lie on them, the tooltip fills what is left and is
-- cut where it no longer fits (all of it is on the icon)
-- (owner, 2026-12-25) a shift-click on an item does what it does in your bags: the game puts its link where you are
-- typing (the auction house's search, the chat line). true = the click was that
local function Linked(link)
    return link and IsModifiedClick and IsModifiedClick() and HandleModifiedItemClick
        and HandleModifiedItemClick(link) and true or false
end

local CHART_H, CHART_LEFT = 128, 80
-- what became of an auction of yours: its colour and its word
local OWN_LOOKS = { sold = { 0.25, 0.9, 0.3, "sold" }, back = { 1, 0.27, 0.2, "not sold" }, part = { 1, 0.6, 0.1, "partly" },
    out = { 0.55, 0.75, 1, "listed" }, unknown = { 0.6, 0.6, 0.6, "no letter yet" } }
local OWN_ORDER = { "sold", "part", "back", "out", "unknown" }

-- (owner, 2026-12-26) what each scan saw of an item: a dot per day at its price, older to the left, with level lines
-- across (the average, what it would be listed for). data = { points = { { age (days), price, odd = far off the rest: kept at
-- the edge, so the others can be told apart } }, own = your auctions { { age, price, odd, state = a key of OWN_LOOKS, words } },
-- tip = function(tooltip) for the mouse on the chart, lines =
-- { { label, price, color } } }
local function PriceChart(parent, width)
    local c = CreateFrame("Frame", nil, parent)
    c:SetSize(width, CHART_H)
    local back = c:CreateTexture(nil, "BACKGROUND")
    back:SetPoint("TOPLEFT", CHART_LEFT, -14)
    back:SetPoint("BOTTOMRIGHT", 0, 12)
    back:SetColorTexture(0, 0, 0, 0.35)
    local function Words(point, x, y)
        local t = UI.Text(c, "GameFontDisableSmall")
        t:SetPoint(point, c, "TOPLEFT", x, -y)
        return t
    end
    c.high, c.low = Words("TOPRIGHT", CHART_LEFT - 4, 14), Words("BOTTOMRIGHT", CHART_LEFT - 4, CHART_H - 12)
    c.first, c.last = Words("TOPLEFT", CHART_LEFT, CHART_H - 10), Words("TOPRIGHT", width, CHART_H - 10)
    c.legend = Words("TOPLEFT", CHART_LEFT, 0)
    c.dots = UI.Pool(function()
        local d = CreateFrame("Frame", nil, c)
        d:SetSize(9, 9)
        d.tex = d:CreateTexture(nil, "OVERLAY")
        d.tex:SetPoint("CENTER")
        d.tex:SetSize(5, 5)
        d.tex:SetColorTexture(1, 1, 1, 1)
        d:EnableMouse(true)
        UI.Tooltip(d, function(tip) tip:SetText(d.words or "", 1, 1, 1) end)
        return d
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
    c.mine = Words("TOP", (CHART_LEFT + width) / 2, CHART_H - 10)
    c:EnableMouse(true)
    UI.Tooltip(c, function(tip)
        if not c.tip then return false end
        c.tip(tip)
    end)
    c.levels, c.joins = {}, {}

    local function Ago(age) return age == 0 and "today" or age == 1 and "yesterday" or (age .. " days ago") end

    function c:Set(data)
        local points, lines = data.points or {}, data.lines or {}
        local low, high, oldest, newest = math.huge, 0, 0, math.huge
        for _, p in ipairs(points) do
            if not p.odd then low, high = math.min(low, p.price), math.max(high, p.price) end
            oldest, newest = math.max(oldest, p.age), math.min(newest, p.age)
        end
        for _, p in ipairs(data.own or {}) do
            if not p.odd then low, high = math.min(low, p.price), math.max(high, p.price) end
            oldest, newest = math.max(oldest, p.age), math.min(newest, p.age)
        end
        for _, l in ipairs(lines) do low, high = math.min(low, l.price), math.max(high, l.price) end
        for _, price in pairs(data.range or {}) do low, high = math.min(low, price), math.max(high, price) end
        if high <= 0 then self:Hide() return end
        local pad = math.max((high - low) * 0.12, high * 0.05)
        low, high = math.max(0, low - pad), high + pad
        local plotW, plotH = width - CHART_LEFT - 12, CHART_H - 14 - 12 - 8
        local function X(age) return CHART_LEFT + 6 + (oldest > newest and (oldest - age) / (oldest - newest) or 0.5) * plotW end
        local function Y(price)
            return 16 + (1 - math.max(0, math.min(1, (price - low) / (high - low)))) * plotH
        end
        self.high:SetText(ns.Money(math.floor(high)))
        self.low:SetText(ns.Money(math.floor(low)))
        local all = #points + #(data.own or {})
        self.first:SetText(all > 1 and Ago(math.floor(oldest)) or "")
        self.last:SetText(all > 0 and Ago(math.floor(newest)) or "No scans yet")
        local legend = {}
        for i, l in ipairs(lines) do
            local t = self.levels[i] or self:CreateTexture(nil, "ARTWORK")
            self.levels[i] = t
            t:ClearAllPoints()
            t:SetPoint("LEFT", self, "TOPLEFT", CHART_LEFT, -Y(l.price))
            t:SetSize(width - CHART_LEFT, 1)
            t:SetColorTexture(l.color[1], l.color[2], l.color[3], 0.9)
            t:Show()
            table.insert(legend, string.format("|cff%02x%02x%02x- %s|r", math.floor(l.color[1] * 255), math.floor(l.color[2] * 255),
                math.floor(l.color[3] * 255), l.label))
        end
        for i = #lines + 1, #self.levels do self.levels[i]:Hide() end
        self.legend:SetText(table.concat(legend, "   "))
        for i, p in ipairs(points) do
            local d = self.dots:Get(i)
            d.words = ns.Money(p.price) .. ", " .. Ago(p.age) .. (p.odd and " (far off the other days: not counted)" or "")
            d.tex:SetVertexColor(p.odd and 0.5 or 1, p.odd and 0.5 or 1, p.odd and 0.5 or 1)
            d:ClearAllPoints()
            d:SetPoint("CENTER", self, "TOPLEFT", X(p.age), -Y(p.price))
            d:Show()
        end
        self.dots:HideFrom(#points + 1)
        -- your own auctions over them, larger, in the colour of what became of them
        local placed, shown = {}, {}
        for i, p in ipairs(data.own or {}) do
            local d, look = self.own:Get(i), OWN_LOOKS[p.state] or OWN_LOOKS.unknown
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
            shown[p.state] = true
            d.words = p.words
            d.tex:SetVertexColor(look[1], look[2], look[3])
            d:ClearAllPoints()
            d:SetPoint("CENTER", self, "TOPLEFT", x, -y)
            d:Show()
        end
        self.own:HideFrom(#(data.own or {}) + 1)
        local names = {}
        for _, state in ipairs(OWN_ORDER) do
            local look = OWN_LOOKS[state]
            if shown[state] then
                table.insert(names, string.format("|cff%02x%02x%02x%s|r", math.floor(look[1] * 255), math.floor(look[2] * 255),
                    math.floor(look[3] * 255), look[4]))
            end
        end
        self.mine:SetText(#names > 0 and "Yours: " .. table.concat(names, ", ") or "")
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

local function Card(parent, width, height)
    local card = Inset(parent)
    card:SetSize(width, height)
    local textW = width - 2 * PAD
    card.item = UI.ItemIcon(card, 36)
    card.item:SetPoint("TOPLEFT", PAD, -PAD)
    UI.Tooltip(card.item, function(tip)
        if not card.link then return false end
        tip:SetHyperlink(card.link)
    end)
    card.charted, card.chart = false, false
    local function Pick() if card.pick and card.shows then card.pick(card.shows) end end
    card.item:SetScript("OnClick", function() if not Linked(card.link) then Pick() end end)
    if card.item.RegisterForDrag then card.item:RegisterForDrag("LeftButton") end
    card.item:SetScript("OnDragStart", Pick)
    card.name = UI.Text(card, "GameFontNormalLarge")
    card.name:SetPoint("TOPLEFT", card.item, "TOPRIGHT", 8, -1)
    card.name:SetWidth(textW - 44)
    card.sub = UI.Text(card, "GameFontDisableSmall")
    card.sub:SetPoint("TOPLEFT", card.name, "BOTTOMLEFT", 0, -4)
    card.sub:SetWidth(textW - 44)
    card.line = UI.Divider(card)
    card.line:SetWidth(textW)
    card.each = UI.Text(card, "GameFontDisableSmall")
    card.all = UI.Text(card, "GameFontDisableSmall")
    card.each:SetJustifyH("RIGHT")
    card.all:SetJustifyH("RIGHT")
    card.lines, card.rows, card.notes = {}, {}, {}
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

    function card:Set(item, view)
        for _, fs in ipairs(self.lines) do fs:Hide() end
        for _, r in ipairs(self.rows) do r.label:Hide() r.each:Hide() r.all:Hide() end
        for _, fs in ipairs(self.notes) do fs:Hide() end
        self.link, self.shows = item.link, item
        UI.SetItem(self.item, item.icon, item.quality, item.count)
        self.name:SetText(UI.NameOf(item))
        self.sub:SetText(view.sub or "")
        -- from the foot up: the buttons, the notes, the prices
        local y = height - 8 - 22 - 8
        if self.chart then self.chart:Hide() end
        if view.chart and self.charted then
            self.chart = self.chart or PriceChart(self, textW)
            self.chart:Set(view.chart)
            y = y - CHART_H
            self.chart:ClearAllPoints()
            self.chart:SetPoint("TOPLEFT", self, "TOPLEFT", PAD, -y)
            y = y - 6
        end
        local notes, noteH = view.notes or {}, {}
        for i, text in ipairs(notes) do
            local fs = self.notes[i] or UI.Text(self, "GameFontDisableSmall")
            self.notes[i] = fs
            noteH[i] = Fit(fs, text)
            y = y - noteH[i] - NOTE_GAP
        end
        local noteY = y
        local rows, stack = view.rows or {}, false
        for _, row in ipairs(rows) do stack = stack or row[3] ~= nil end
        y = y - PRICE_H * #rows - (#rows > 0 and 4 or 0)
        local rowY = y
        if stack then y = y - 13 end
        self.each:SetShown(stack)
        self.all:SetShown(stack)
        if stack then
            self.each:SetText("Each")
            self.all:SetText("All " .. (item.count or ""))
            At(self.each, "TOPRIGHT", eachX, y)
            At(self.all, "TOPRIGHT", -PAD, y)
        end
        y = y - 7
        self.line:ClearAllPoints()
        self.line:SetPoint("TOPLEFT", self, "TOPLEFT", PAD, -y)
        self.line:SetShown(#rows + #notes > 0)
        local limit = y - 3
        for i, row in ipairs(rows) do
            local r = self.rows[i]
            if not r then
                r = { label = UI.Text(self, "GameFontNormalSmall"), each = UI.Text(self, "GameFontHighlightSmall"),
                    all = UI.Text(self, "GameFontHighlightSmall") }
                r.each:SetJustifyH("RIGHT")
                r.all:SetJustifyH("RIGHT")
                self.rows[i] = r
            end
            r.label:SetText(row[1])
            At(r.label, "TOPLEFT", PAD, rowY)
            -- (one of it, or words: at the right edge; a stack: each and all of it, one under the other to compare)
            if row[3] then
                r.each:SetText(row[2])
                At(r.each, "TOPRIGHT", eachX, rowY)
            end
            r.all:SetText(row[3] or row[2])
            At(r.all, "TOPRIGHT", -PAD, rowY)
            rowY = rowY + PRICE_H
        end
        for i in ipairs(notes) do
            At(self.notes[i], "TOPLEFT", PAD, noteY)
            noteY = noteY + noteH[i] + NOTE_GAP
        end
        y = PAD + 36 + 8
        for i, l in ipairs(ns.TooltipTextLines(item.link, item.itemID)) do
            local fs = self.lines[i] or UI.Text(self, "GameFontHighlightSmall")
            self.lines[i] = fs
            local h = Fit(fs, l.text)
            if y + h > limit then break end
            fs:SetTextColor(l.r, l.g, l.b)
            At(fs, "TOPLEFT", PAD, y)
            y = y + h + 1
        end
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
-- forget(itemID), top = room left above the list; note(value) = a grey line under the name, edit(button, itemID) = an Edit button.
-- v:Fill() -> how many
function UI.ApprovedList(window, opts)
    local v = CreateFrame("Frame", nil, window.body)
    v:SetAllPoints()
    local top = opts.top or 8
    v.scroll = UI.Scroll(v, UI.SIDE_W - 46)
    v.scroll:SetPoint("TOPLEFT", 8, -top)
    v.scroll:SetPoint("BOTTOMRIGHT", -24, 6)
    v.none = UI.Text(v, "GameFontDisable")
    v.none:SetPoint("TOP", 0, -(top + 20))
    v.none:SetText("Nothing approved yet.")
    v.rows = UI.Pool(function()
        local row = UI.Row(v.scroll.content, 36)
        row.item = UI.ItemIcon(row, 28)
        row.item:SetPoint("LEFT", 4, 0)
        row.item:EnableMouse(false)
        row.name = UI.Text(row, "GameFontHighlight")
        row.name:SetPoint("LEFT", 40, 0)
        row.name:SetWidth(UI.SIDE_W - 46 - 70 - 44 - (opts.edit and 54 or 0))
        row.name:SetWordWrap(false)
        if opts.note then
            row.name:ClearAllPoints()
            row.name:SetPoint("TOPLEFT", 40, -5)
            row.note = UI.Text(row, "GameFontDisableSmall")
            row.note:SetPoint("BOTTOMLEFT", 40, 5)
        end
        row.drop = UI.Button(row, "Forget", 60, 18)
        row.drop:SetPoint("RIGHT", -6, 0)
        row.drop:SetScript("OnClick", function() if row.itemID then opts.forget(row.itemID) end end)
        row:Track(row.drop)
        if opts.edit then
            row.edit = UI.Button(row, "Edit", 50, 18)
            row.edit:SetPoint("RIGHT", row.drop, "LEFT", -4, 0)
            row.edit:SetScript("OnClick", function(self) if row.itemID then opts.edit(self, row.itemID) end end)
            row:Track(row.edit)
            UI.Tooltip(row.edit, { "Change the price", "The least it may go for without a review: a price of your scans or their average." })
        end
        UI.Tooltip(row.drop, { "Take the approval back", "It is to be reviewed again." })
        UI.Tooltip(row, function(tip, self)
            if not self.link then return false end
            tip:SetHyperlink(self.link)
        end)
        return row
    end)

    function v:Fill()
        local list = {}
        for itemID, value in pairs(opts.get() or {}) do
            local name, link, quality, _, _, _, _, _, _, icon = C_Item.GetItemInfo(itemID)
            -- (an item not in your bags may not be loaded yet: its icon is known at once, the rest is asked for)
            if not name then
                ns.AwaitItem(itemID)
                if C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(itemID) end
            end
            table.insert(list, { itemID = itemID, value = value, name = name, link = link or "item:" .. itemID, quality = quality,
                icon = icon or (C_Item.GetItemIconByID and C_Item.GetItemIconByID(itemID)) })
        end
        table.sort(list, function(a, b) return (a.name or tostring(a.itemID)) < (b.name or tostring(b.itemID)) end)
        local frames = {}
        for i, item in ipairs(list) do
            local row = self.rows:Get(i)
            row.itemID, row.link = item.itemID, item.link
            UI.SetItem(row.item, item.icon, item.quality, 1)
            row.name:SetText(item.name and UI.NameOf(item) or "Loading...")
            if opts.note then row.note:SetText(opts.note(item.value)) end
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
--   summary  with a section: function() -> the place's settings in short lines (three at most), beside the button that changes them
--   height   the window's height, where UI.SIDE_H is not enough
--   words    WORDS above; showCurrent: the list view lights the row the main button acts on
-- f:SetList(sections, empty): sections = { { title, items } }, an item = { key, link, itemID, icon, quality, count, name,
-- note (grey, under the name), value (at the right), ticked (nil: cannot go) }; f:Current(), f:Look(key), f:SetMain(text, on),
-- f:Cover(view, { main, back, height }) (another view in place of the list and the card, with its own buttons; under: room below its box; nil: none)
function UI.SidePage(f, opts)
    -- a part of the head, as a section of the settings: its title, what it says, the game's gold line under it
    -- (owner, 2026-12-25: two gold-rimmed boxes under each other read as two alerts)
    local function Box(parent, y)
        local box = CreateFrame("Frame", nil, parent)
        local line = UI.Divider(box)
        line:SetPoint("BOTTOMLEFT", 6, 0)
        line:SetPoint("BOTTOMRIGHT", -6, 0)
        box:SetPoint("TOPLEFT", 8, y)
        box:SetPoint("TOPRIGHT", -8, y)
        box:SetHeight(SECTION_EXTRA)
        return box
    end
    UI.Page(f)
    local at, key, items, cover = 1, nil, {}, nil   -- (the row looked at: its place in the list, whose it is)
    local seen   -- (the one last scrolled to)
    local listH = 0
    local order, orders = {}, 0   -- (one by one: each key's place, given when it is first seen)
    local cardW = UI.SIDE_W - 14
    local sectionH = opts.section and SECTION_EXTRA or 0
    local summaryH = opts.summary and SUMMARY_H + 4 or 0
    local tall = opts.height or UI.SIDE_H
    local reviewH = opts.section and opts.views and 20 or 0   -- (the title over the tabs)
    local reviewTitle
    local extraH = (opts.line2 and LINE_H or 0) + sectionH + summaryH + reviewH
    -- (a view over the page starts under the live part: the tabs and the summary are not for it)
    local coverTop = TOP + sectionH
    local TOP, ONE = TOP + extraH, math.min(UI.SIDE_ONE + extraH, tall)
    if opts.height then ONE = tall end   -- (the chart needs the room)
    if opts.height and f.SetClampedToScreen then f:SetClampedToScreen(true) end
    local words = setmetatable(opts.words or {}, { __index = WORDS })

    -- (owner, 2026-12-27: "quite good, but not the real thing yet") the bank's stone under the head, as in Bank Buddy
    local stone = UI.Stone(f)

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
            f.tool:SetPoint("RIGHT", box, "RIGHT", -8, 0)
        end
        f.head:SetParent(box)
        f.head:ClearAllPoints()
        f.head:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -3)
        f.head:SetPoint("RIGHT", f.tool or box, f.tool and "LEFT" or "RIGHT", -8, 0)
        f.head:SetJustifyH("LEFT")
        if f.head.SetFontObject and _G.GameFontHighlightSmall then f.head:SetFontObject(_G.GameFontHighlightSmall) end
    end

    -- the card, and the list's inset ending over it
    f.card = Card(f, cardW, CARD_H)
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

    function f:View()
        if not opts.views then return nil end
        return ns.db.pageView and ns.db.pageView[opts.views] == "one" and "one" or "all"
    end

    function f:SetView(view)
        ns.db.pageView = ns.db.pageView or {}
        ns.db.pageView[opts.views] = view
        seen = nil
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
        f.single = Card(f, cardW, ONE - TOP - FOOT - LINK_H)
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
            line:SetPoint("TOPLEFT", opts.section and 14 or 64, opts.section and -117 - summaryH or -56 - summaryH)
            line:SetPoint("TOPRIGHT", -14, opts.section and -117 - summaryH or -56 - summaryH)
            line:SetHeight(LINE_H)
        end
        if opts.button then
            f.extra = UI.Button(opts.summary and f or line, opts.button.text, 80, 22)
            if opts.summary then
                -- (owner, 2026-12-25: beside the portrait it was crammed and small: a part of its own, like the scan's,
                -- with what the place does by your settings and the button that changes them)
                local box = Box(f, -60 - (opts.section and SECTION_EXTRA + 4 or 0))
                box:SetHeight(SUMMARY_H)
                f.settingsBox = box
                local title = UI.Text(box, "GameFontNormal")
                title:SetPoint("TOPLEFT", 10, -8)
                title:SetText("Your settings")
                f.extra:SetParent(box)
                f.extra:SetPoint("RIGHT", box, "RIGHT", -8, 0)
                f.summary = UI.Text(box, "GameFontHighlightSmall")
                f.summary:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -3)
                f.summary:SetPoint("RIGHT", f.extra, "LEFT", -6, 0)
                f.summary:SetJustifyH("LEFT")
                f.summary:SetWordWrap(true)
                if f.summary.SetMaxLines then f.summary:SetMaxLines(3) end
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
        end
        f.tabs = {
            all = UI.ViewTab(f, "List", function() f:SetView("all") end),
            one = UI.ViewTab(f, "One by one", function() f:SetView("one") end),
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
        -- (one by one: always to the next, also when nothing is ticked any more)
        local after = f:View() == "one" and Other(1)
        opts.tick(item, false)
        -- (one by one its equal stacks go with it: the same card again would look like a skip that did not work)
        if after then
            for _, twin in ipairs(items) do if twin.ticked and Same(twin, item) then opts.tick(twin, false) end end
        end
        key = after and after.key or nil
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
        -- (owner, 2026-12-27) over the price, what you once approved it for; the buttons take its place under the mouse
        row.over = UI.Text(row, "GameFontDisableSmall")
        row.over:SetJustifyH("RIGHT")
        row.over:SetPoint("TOPRIGHT", -6, -6)
        if opts.rowOpens then
            -- (owner, 2026-12-27: no buttons on a row here: a click goes to the item's own page)
            row.showButtons = function()
                local over = row.overText and (tonumber((row.over:GetStringWidth())) or 90) + 8 or 0
                row.name:SetWidth(f.listWidth - TEXT_X + 24 - 6 - over)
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
            row.over:SetShown(not on)
            -- (the name gives way to them, nothing else)
            local over = row.overText and (tonumber((row.over:GetStringWidth())) or 90) + 8 or 0
            row.name:SetWidth(f.listWidth - TEXT_X + 24 - 6 - (on and 128 or over))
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
            key = Other(by).key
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
        local row = UI.Row(f.content, ROW_H)
        row.check = UI.Checkbox(row)
        row.check:SetPoint("LEFT", 0, 0)
        row:Track(row.check)
        row.item = UI.ItemIcon(row, 32)
        row.item:SetPoint("LEFT", 30, 0)
        row.item:EnableMouse(false)
        row.name = UI.Text(row, "GameFontHighlight")
        row.name:SetPoint("TOPLEFT", TEXT_X, -6)
        row.name:SetWidth(f.listWidth - TEXT_X - 6)
        row.value = UI.Text(row, "GameFontHighlightSmall")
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
        if row.drop then
            row.drop:SetText(item.ticked and "Skip" or words.add)
            row.overText = item.over
            row.over:SetText(item.over or "")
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
        row.selected:SetShown(item == items[at] and (f:View() ~= "all" or opts.showCurrent == true))
    end

    -- the one looked at is in sight when it moves on (its section's name too, going up)
    local function InSight(top)
        local view = tonumber((f.scroll:GetHeight())) or 0
        local offset = tonumber((f.scroll:GetVerticalScroll())) or 0
        if view < 2 * ROW_H then return end
        if top < offset then
            f.scroll:SetVerticalScroll(math.max(0, top - 30))
        elseif top + ROW_H > offset + view then
            f.scroll:SetVerticalScroll(top + ROW_H - view)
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
                    if item == items[at] then top = #frames * ROW_H - h * (ROW_H - head.height) end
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
                self.skip:SetText(one and "Skip for now" or "Skip")
                self.skip:SetWidth(one and 100 or 70)
                if opts.one and opts.one.label then
                    self.one:SetText(opts.one.label(current))
                    self.one:SetWidth(112)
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
            self.skip:SetEnabled(one and select(2, self:Position()) > 1 or current.ticked and true or false)
            if opts.one then self.one:SetEnabled(current.ticked ~= nil) end
        end
        self:Size()
    end

    -- (owner, 2026-12-27) a short list left most of the window black: as tall as what it lists, one card at least. It only
    -- grows during a visit, so nothing jumps under the mouse while things are sold or sent
    local visitH = 0
    local function ListHeight()
        local need = TOP + 12 + listH + (opts.foot and opts.foot + 2 or 0) + FOOT + LINK_H
        visitH = math.max(visitH, math.min(tall, math.max(ONE, need)))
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
            if reviewTitle then reviewTitle:SetShown(view and true or false) end
            for _, b in ipairs({ self.prev, self.next, self.place }) do b:SetShown(view == "one") end
            self.single:SetShown(view == "one")
            self.body:SetShown(view ~= "one")
            self.main:SetShown(view ~= "one" or not opts.one)
            if opts.button then self.extra:SetShown(not cover) end   -- (also with nothing to list)
            if opts.summary then
                -- (owner, 2026-12-27: over the settings themselves it only said them twice)
                self.settingsBox:SetShown(not cover)
                self.summary:SetText(opts.summary())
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
        local h = small and UI.SIDE_SMALL + sectionH + summaryH + reviewH or #items == 0 and cover.height and cover.height + sectionH or view == "one" and ONE or view == "all" and ListHeight() or tall
        if self.tall ~= h then
            self.tall = h
            self:SetHeight(h)
            if self:IsShown() then self:Place() end
        end
    end

    -- before SetList, which lays the page out
    function f:Cover(view, clicks)
        if cover and cover.frame ~= view then cover.frame:Hide() end
        cover = view and { frame = view, main = clicks.main, back = clicks.back, height = clicks.height, under = clicks.under } or nil
        if view then view:Show() end
    end

    -- a new visit starts at the top
    f:HookScript("OnHide", function()
        if f.link and f.link.ClearFocus then f.link:ClearFocus() end
        if not f.steppingAside then at, key, visitH, order, orders = 1, nil, 0, {}, 0 end
    end)
    return f
end
