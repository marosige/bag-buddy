--[[
Bag Buddy - the card of the item being looked at in a sale window (vendor and auction house alike): its icon and name, what
its tooltip says written out in the window (no hovering to read it), and the prices and notes under it. Only shows.
]]

local ADDON, ns = ...

local MAX_LINES = 14
local PAD = 8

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

-- fixed: the card's height stays this, whatever the item says (owner, 2026-12-21: "the list must not jump under it"): the
-- prices and notes sit at its foot, the tooltip fills what is left above them and is cut where it no longer fits
function ns.SellCard(parent, width, fixed)
    local card = CreateFrame("Frame", nil, parent)
    card:SetWidth(width)
    card.fixedH = fixed or false
    if fixed and card.SetClipsChildren then card:SetClipsChildren(true) end
    card.back = card:CreateTexture(nil, "BACKGROUND")
    card.back:SetAllPoints()
    card.back:SetColorTexture(0, 0, 0, 0.28)
    card.item = ns.UI.ItemIcon(card, 40)
    card.item:SetPoint("TOPLEFT", PAD, -PAD)
    card.item:EnableMouse(false)
    card.name = ns.UI.Text(card, "GameFontNormalLarge")
    card.name:SetPoint("TOPLEFT", card.item, "TOPRIGHT", 8, -2)
    card.name:SetWidth(width - 40 - 3 * PAD)
    card.sub = ns.UI.Text(card, "GameFontDisableSmall")
    card.sub:SetPoint("TOPLEFT", card.name, "BOTTOMLEFT", 0, -3)
    card.sub:SetWidth(width - 40 - 3 * PAD)
    card.lines, card.rows, card.notes = {}, {}, {}
    card.line = ns.UI.Divider(card)
    card.empty = ns.UI.Text(card, "GameFontDisable")
    card.empty:SetPoint("CENTER")
    card.empty:Hide()

    local function Fit(fs, text, font, w)
        fs:SetFontObject(font)
        fs:SetWidth(w)
        fs:SetWordWrap(true)
        fs:SetText(text)
        return math.max(12, tonumber((fs:GetStringHeight())) or 12)
    end

    -- item = { link, icon, quality, count, name } (nil: nothing to show, say `empty`); rows = { { label, text }, ... };
    -- notes = { text, ... } in grey. Returns the card's height
    function card:Set(item, rows, notes, empty)
        for _, fs in ipairs(self.lines) do fs:Hide() end
        for _, r in ipairs(self.rows) do r.label:Hide() r.text:Hide() end
        for _, fs in ipairs(self.notes) do fs:Hide() end
        if not item then
            self.item:Hide() self.name:Hide() self.sub:Hide() self.line:Hide()
            self.empty:SetText(empty or "")
            self.empty:Show()
            local h = self.fixedH or 60
            self:SetHeight(h)
            self.height = h
            return h
        end
        self.empty:Hide()
        self.item:Show() self.name:Show() self.sub:Show() self.line:Show()
        ns.UI.SetItem(self.item, item.icon, item.quality, item.count)
        self.name:SetText(ns.UI.ItemName(item.itemID, item.quality, item.name or "?"))
        self.sub:SetText(item.count and item.count > 1 and ("Stack of " .. item.count) or "")
        local y = PAD + 40 + 6
        local textW = width - 2 * PAD
        -- with a fixed height the prices and the notes are measured first: they keep the foot
        local footH = 0
        if self.fixedH then
            footH = 8 + 17 * #(rows or {}) + PAD
            for i, text in ipairs(notes or {}) do
                local fs = self.notes[i]
                if not fs then
                    fs = ns.UI.Text(self, "GameFontDisableSmall")
                    self.notes[i] = fs
                end
                footH = footH + Fit(fs, text, "GameFontDisableSmall", textW) + 2
            end
        end
        local limit = self.fixedH and (self.fixedH - footH - 5) or math.huge
        for i, l in ipairs(ns.TooltipTextLines(item.link, item.itemID)) do
            local fs = self.lines[i]
            if not fs then
                fs = ns.UI.Text(self, "GameFontHighlightSmall")
                self.lines[i] = fs
            end
            local h = Fit(fs, l.text, "GameFontHighlightSmall", textW)
            if y + h > limit then break end
            fs:SetTextColor(l.r, l.g, l.b)
            fs:ClearAllPoints()
            fs:SetPoint("TOPLEFT", self, "TOPLEFT", PAD, -y)
            fs:Show()
            y = y + h + 1
        end
        y = self.fixedH and (self.fixedH - footH) or (y + 5)
        self.line:ClearAllPoints()
        self.line:SetPoint("TOPLEFT", self, "TOPLEFT", PAD, -y)
        self.line:SetWidth(textW)
        y = y + 8
        for i, row in ipairs(rows or {}) do
            local r = self.rows[i]
            if not r then
                r = { label = ns.UI.Text(self, "GameFontNormalSmall"), text = ns.UI.Text(self, "GameFontHighlight") }
                r.text:SetJustifyH("RIGHT")
                self.rows[i] = r
            end
            r.label:ClearAllPoints()
            r.label:SetPoint("TOPLEFT", self, "TOPLEFT", PAD, -y)
            r.label:SetText(row[1])
            r.label:Show()
            r.text:ClearAllPoints()
            r.text:SetPoint("TOPRIGHT", self, "TOPRIGHT", -PAD, -(y - 1))
            r.text:SetText(row[2])
            r.text:Show()
            y = y + 17
        end
        for i, text in ipairs(notes or {}) do
            local fs = self.notes[i]
            if not fs then
                fs = ns.UI.Text(self, "GameFontDisableSmall")
                self.notes[i] = fs
            end
            local h = Fit(fs, text, "GameFontDisableSmall", textW)
            fs:ClearAllPoints()
            fs:SetPoint("TOPLEFT", self, "TOPLEFT", PAD, -(y + 2))
            fs:Show()
            y = y + h + 2
        end
        y = self.fixedH or (y + PAD)
        self:SetHeight(y)
        self.height = y
        return y
    end
    return card
end
