--[[
Bag Buddy - the page of a companion, the same at every place (vendor, auction house, mailbox, trade), from the top:
  head     one live line about the place, the place's own tool (the scan, a request) and the gear: this place's settings
  list     what goes from here, in sections; a tick = it goes, a click on a row = look at it
  card     the one you look at: what its tooltip says written out, why it goes, what it brings, and what else to do with it
  footer   what the ticks come to, and beside it the one main button
The window keeps its height and the card its own, so nothing moves under the mouse. With nothing to list the window is small.
]]

local ADDON, ns = ...
local UI = ns.UI

UI.SIDE_W, UI.SIDE_H, UI.SIDE_SMALL = 380, 660, 150
local CARD_H, ROW_H, PAD, FOOT = 270, 40, 10, 40
local TEXT_X = 70          -- a row's text, right of its tick and icon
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

-- what an item is worth: both prices the same way (owner, 2026-12-21: "two values you cannot compare")
function UI.WorthRows(itemID, count, vendor)
    local rows = {}
    if vendor and vendor > 0 then table.insert(rows, UI.PriceRow("A vendor pays", vendor, count)) end
    local auction = ns.AuctionOn() and ns.AHPrice(itemID)
    if auction then table.insert(rows, UI.PriceRow("Auction, usual", auction, count)) end
    return rows
end

-- width = the card's, height = always this. card:Set(item, view): item = { link, itemID, icon, quality, count, name };
-- view = { sub = the grey line under the name, rows = { { label, each, all }, ... } (money as text; all: only for a stack),
-- notes = { grey lines } }. The buttons keep the foot, the notes and prices lie on them, the tooltip fills what is left and is
-- cut where it no longer fits (all of it is on the icon)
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
        self.link = item.link
        UI.SetItem(self.item, item.icon, item.quality, item.count)
        self.name:SetText(UI.NameOf(item))
        self.sub:SetText(view.sub or "")
        -- from the foot up: the buttons, the notes, the prices
        local y = height - 8 - 22 - 8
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

-- f = a UI.Companion of UI.SIDE_W x UI.SIDE_H. opts:
--   tool     { text, width, click(button) }: the place's own button in the head
--   menu     function(root): fills the gear's menu; menuText = the gear's tooltip
--   tick     function(item, on): remembers a tick; refresh() = read everything again
--   view     function(item): what the card says of it (Card's view)
--   main     function(): the main button's click
--   one      { text, click(item) }: a button in the card for this item alone
--   foot     room under the list for the place's own controls (f.foot)
-- f:SetList(sections, empty): sections = { { title, items } }, an item = { key, link, itemID, icon, quality, count, name,
-- note (grey, under the name), value (at the right), ticked (nil: cannot go) }; f:Current(), f:Look(key), f:SetMain(text, on),
-- f:Cover(view, { main, back, height }) (another view in place of the list and the card, with its own buttons; nil: none)
function UI.SidePage(f, opts)
    UI.Page(f)
    local at, key, items, cover = 1, nil, {}, nil   -- (the row looked at: its place in the list, whose it is)
    local seen   -- (the one last scrolled to)
    local cardW = UI.SIDE_W - 14

    -- the head
    f.gear = UI.Gear(f.toolbar)
    f.gear:SetPoint("RIGHT", -2, 0)
    f.gear:SetScript("OnClick", function(self)
        GameTooltip:Hide()
        if MenuUtil and MenuUtil.CreateContextMenu then
            MenuUtil.CreateContextMenu(self, function(_, root) opts.menu(root) end)
        end
    end)
    UI.Tooltip(f.gear, { opts.menuText or (_G.SETTINGS or "Settings") })
    f.gear:SetShown(opts.menu ~= nil)
    local right = opts.menu and f.gear or nil
    if opts.tool then
        f.tool = UI.Button(f.toolbar, opts.tool.text, opts.tool.width or 100, 22)
        f.tool:SetPoint("RIGHT", right or f.toolbar, right and "LEFT" or "RIGHT", right and -8 or 0, 0)
        f.tool:SetScript("OnClick", opts.tool.click)
        right = f.tool
    end
    f.head = UI.Text(f.toolbar, "GameFontHighlightSmall")
    f.head:SetPoint("LEFT", 2, 0)
    f.head:SetPoint("RIGHT", right or f.toolbar, right and "LEFT" or "RIGHT", -8, 0)
    f.head:SetWordWrap(true)
    if f.head.SetMaxLines then f.head:SetMaxLines(2) end

    -- the card, and the list's inset ending over it
    f.card = Card(f, cardW, CARD_H)
    f.card:SetPoint("BOTTOMLEFT", 8, FOOT)
    local function Lay(bottom, card)
        f.body:ClearAllPoints()
        f.body:SetPoint("TOPLEFT", 8, -62)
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
    UI.Tooltip(f.keep, { "Put on a list", "The lists decide where it goes from now on." })
    f.skip = UI.Button(f.card, "Skip", 70, 22)
    UI.Tooltip(f.skip, { "Skip", "Takes its tick off and shows the next one." })
    if opts.one then
        f.one = UI.Button(f.card, opts.one.text, 90, 22)
        f.one:SetPoint("BOTTOMRIGHT", -PAD, 8)
        f.skip:SetPoint("RIGHT", f.one, "LEFT", -4, 0)
        f.one:SetScript("OnClick", function() local item = f:Current() if item then opts.one.click(item) end end)
    else
        f.skip:SetPoint("BOTTOMRIGHT", -PAD, 8)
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
        opts.tick(item, false)
        key = nil
        opts.refresh()
    end)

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
            if not self.entry then return end
            key = self.entry.key
            opts.refresh()
            if button == "RightButton" then Lists(self, self.entry) end
        end)
        UI.Tooltip(row, function(tip, self)
            if not (self.entry and self.entry.link) then return false end
            tip:SetHyperlink(self.entry.link)
        end)
        return row
    end)
    -- a section's name, with a tick for all of it over the rows' own
    f.sections = UI.Pool(function()
        local h = UI.SectionHeader(f.content)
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
        row.check:SetShown(item.ticked ~= nil)
        row.check:SetChecked(item.ticked and true or false)
        UI.SetItem(row.item, item.icon, item.quality, item.count)
        row.name:SetText(UI.NameOf(item))
        row.note:SetText(item.note or "")
        row.value:SetText(item.value or "")
        local alpha = item.ticked and 1 or 0.5
        row.item:SetAlpha(alpha)
        row.name:SetAlpha(alpha)
        row.value:SetAlpha(alpha)
        row.selected:SetShown(item == items[at])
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
        items = {}
        for _, s in ipairs(sections) do
            for _, item in ipairs(s.items) do table.insert(items, item) end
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
                head.label:SetPoint("BOTTOMLEFT", 32, 8)
                head.check:SetShown(can > 0)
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
        UI.Stack(self.content, frames)
        if top and key ~= seen then InSight(top) end
        seen = key
        self.empty:SetText(empty or "")
        self.empty:SetShown(#items == 0 and not cover)
        local current = items[at]
        if current then
            self.card:Set(current, opts.view(current))
            self.skip:SetEnabled(current.ticked and true or false)
            if opts.one then self.one:SetEnabled(current.ticked ~= nil) end
        end
        self:Size()
    end

    -- small with nothing to list; a view over the page has all of it
    function f:Size()
        local small = #items == 0 and not cover
        Lay(small and 8 or cover and FOOT or FOOT + CARD_H + 4, not small and not cover)
        self.scroll:SetShown(not cover)
        self.footer:SetShown(not small)
        self.back:SetShown(cover ~= nil)
        self.status:SetShown(not cover)
        if opts.foot then self.foot:SetShown(not small and not cover) end
        local h = small and UI.SIDE_SMALL or #items == 0 and cover.height or UI.SIDE_H
        if self.tall ~= h then
            self.tall = h
            self:SetHeight(h)
            if self:IsShown() then self:Place() end
        end
    end

    -- before SetList, which lays the page out
    function f:Cover(view, clicks)
        if cover and cover.frame ~= view then cover.frame:Hide() end
        cover = view and { frame = view, main = clicks.main, back = clicks.back, height = clicks.height } or nil
        if view then view:Show() end
    end

    -- a new visit starts at the top
    f:HookScript("OnHide", function()
        if not f.steppingAside then at, key = 1, nil end
    end)
    return f
end
