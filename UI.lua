--[[
Bag Buddy - the building blocks of every page (docs/ui.md): the window, its three bands (toolbar,
body, footer), lists with column titles, section headers and item rows, settings rows. Only the
game's current templates and atlases; an atlas the client lacks falls back to something quiet.
]]

local ADDON, ns = ...

local UI = {}
ns.UI = UI

UI.PORTRAIT = "Interface\\AddOns\\BagBuddy\\portrait.tga"
-- (owner, 0.1.359) the logo's bag alone, clear around it, sized like the game's backpack icon
-- (tools/make-icon.py: icon/BagBuddy_backpack.svg)
UI.BACKPACK = "Interface\\AddOns\\BagBuddy\\backpack.tga"
UI.GOLD = { 1, 0.82, 0 }
-- the colour of each place (docs/ui.md: colour means something)
UI.PLACE_COLOR = { bags = "ffffffff", bank = "ff66ccff", vendor = "ffffd100", auction = "ffff9a3c",
    stay = "ff9d9d9d", junk = "ff9d9d9d" }

---------------------------------------------------------------------------
-- Small pieces
---------------------------------------------------------------------------

-- a line of text: left aligned, one line unless told otherwise
function UI.Text(parent, style, layer)
    local fs = parent:CreateFontString(nil, layer or "OVERLAY", style or "GameFontHighlight")
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(false)
    return fs
end

-- the gold divider of the Settings panel and the Professions recipe list
function UI.Divider(parent)
    local t = parent:CreateTexture(nil, "ARTWORK")
    if ns.SetAtlas(t, "Options_HorizontalDivider") then
        t:SetHeight(2)
        t:SetVertexColor(UI.GOLD[1], UI.GOLD[2], UI.GOLD[3], 0.5)
    else
        t:SetHeight(1)
        t:SetColorTexture(UI.GOLD[1], UI.GOLD[2], UI.GOLD[3], 0.2)
    end
    return t
end

-- the red panel button of the game
function UI.Button(parent, text, width, height)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width or 120, height or 22)
    b:SetText(text or "")
    return b
end

function UI.Slider(parent, width)
    local s = CreateFrame("Slider", nil, parent)
    s:SetSize(width, 16)
    s:SetOrientation("HORIZONTAL")
    s:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
    local track = s:CreateTexture(nil, "BACKGROUND")
    track:SetPoint("LEFT", 0, 0)
    track:SetPoint("RIGHT", 0, 0)
    track:SetHeight(3)
    track:SetColorTexture(0.55, 0.48, 0.3, 1)
    s:SetMinMaxValues(0, 100)
    s:SetValueStep(1)
    if s.SetObeyStepOnDrag then s:SetObeyStepOnDrag(true) end
    return s
end

-- the minimal checkbox of the Settings panel (an old client: the classic one)
function UI.Checkbox(parent)
    local ok, c = pcall(CreateFrame, "CheckButton", nil, parent, "MinimalCheckboxTemplate")
    if not ok or not c then
        c = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
        c:SetSize(24, 24)
    end
    return c
end

-- a dropdown of the game's menus
function UI.Dropdown(parent, width, fill, text)
    local ok, dd = pcall(CreateFrame, "DropdownButton", nil, parent, "WowStyle1DropdownTemplate")
    if not ok or not dd then return nil end
    dd:SetWidth(width)
    dd:SetupMenu(fill)
    if text then dd:SetSelectionText(text) end
    return dd
end

-- a tooltip on any frame: lines = { title, line, ... } or a function filling GameTooltip
function UI.Tooltip(frame, lines, anchor)
    -- (hooked: a row's highlight hooks the same scripts, SetScript would drop it)
    frame:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, anchor or "ANCHOR_RIGHT")
        if type(lines) == "function" then
            lines(GameTooltip, self)
        else
            GameTooltip:SetText(lines[1])
            for i = 2, #lines do GameTooltip:AddLine(lines[i], 1, 1, 1, true) end
        end
        GameTooltip:Show()
    end)
    frame:HookScript("OnLeave", function() GameTooltip:Hide() end)
end

-- an item's icon: quality border and stack count, like the bags' own buttons
function UI.ItemIcon(parent, size)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(size, size)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    b.border = b:CreateTexture(nil, "OVERLAY")
    b.border:SetAllPoints()
    b.border:SetTexture("Interface\\Common\\WhiteIconFrame")
    b.border:Hide()
    b.count = b:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    b.count:SetPoint("BOTTOMRIGHT", -1, 2)
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    return b
end

function UI.SetItem(b, icon, quality, count)
    b.icon:SetTexture(icon)
    local c = quality and quality >= 2 and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
    if c then
        b.border:SetVertexColor(c.r, c.g, c.b)
        b.border:Show()
    else
        b.border:Hide()
    end
    b.count:SetText(count and count > 1 and count or "")
end

-- the item's name in its quality colour
function UI.ItemName(itemID, quality, name)
    local c = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
    local hex = c and c.hex
    return hex and (hex .. name .. "|r") or name
end

-- a box to copy a link from: filled when a row is hovered, focused so Ctrl+C (Cmd+C) copies it. It
-- keeps the keyboard only while the mouse is over a row or the box (it would block walking)
function UI.CopyBox(parent, width, hint)
    local ok, box = pcall(CreateFrame, "EditBox", nil, parent, "InputBoxInstructionsTemplate")
    if not ok or not box then box = CreateFrame("EditBox", nil, parent, "InputBoxTemplate") end
    box:SetAutoFocus(false)
    box:SetSize(width, 22)   -- (as tall as the footer's button)
    box:SetFontObject("GameFontHighlightSmall")
    box.url = ""
    if box.Instructions then box.Instructions:SetText(hint) end
    -- inside the box, at its right end: which keys copy the link, then "Copied" once you did
    local mac = IsMacClient and IsMacClient()
    local keys = mac and "Cmd+C" or "Ctrl+C"
    box.copyHint = box:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    box.copyHint:SetPoint("RIGHT", -6, 0)
    box.copyHint:Hide()
    box:SetTextInsets(0, 92, 0, 0)
    local function Hint(copied)
        box.copyHint:SetText(copied and "|cff40c040Copied|r" or (keys .. " to copy"))
        box.copyHint:SetShown(box.url ~= "")
    end
    box:HookScript("OnKeyDown", function(_, key)
        local held = (mac and IsMetaKeyDown and IsMetaKeyDown()) or (IsControlKeyDown and IsControlKeyDown())
        if key == "C" and held and box.url ~= "" then
            Hint(true)
            local url = box.url
            C_Timer.After(1.5, function() if box.url == url then Hint(false) end end)
        end
    end)
    box:SetScript("OnTextChanged", function(self, byUser)
        if byUser and self:GetText() ~= self.url then
            self:SetText(self.url)
            self:HighlightText()
        end
        if self.Instructions then self.Instructions:SetShown(self:GetText() == "") end
    end)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    box:SetScript("OnEnter", function(self)
        if self.url ~= "" then
            self:SetFocus()
            self:HighlightText()
        end
    end)
    box.rows = {}
    function box:Fill(url)
        local same = self.url == url
        self.url = url
        if not same then Hint(false) end
        self:SetText(url)
        self:SetCursorPosition(0)
        self:SetFocus()
        self:HighlightText()
    end
    function box:Release()
        if self:IsMouseOver() then return end
        for _, row in ipairs(self.rows) do
            if row:IsShown() and row:IsMouseOver() then return end
        end
        self:ClearFocus()
    end
    box:SetScript("OnLeave", function(self) self:Release() end)
    return box
end

---------------------------------------------------------------------------
-- The window and its bands
---------------------------------------------------------------------------

-- the game's portrait frame with the Bag Buddy logo in the ring
function UI.Window(name, title, width, height)
    local f
    for _, template in ipairs({ "PortraitFrameTemplate", "ButtonFrameTemplate", "BasicFrameTemplateWithInset" }) do
        local ok, frame = pcall(CreateFrame, "Frame", name, UIParent, template)
        if ok and frame then
            f = frame
            break
        end
    end
    assert(f, "no window template")
    if f.SetPortraitToAsset then
        pcall(f.SetPortraitToAsset, f, UI.PORTRAIT)
    else
        local tex = (f.PortraitContainer and f.PortraitContainer.portrait) or f.portrait
        if tex and tex.SetTexture then tex:SetTexture(UI.PORTRAIT) end
    end
    f:SetSize(width, height)
    f:SetPoint("CENTER")
    f:SetFrameStrata("HIGH")
    f:SetToplevel(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    if f.SetTitle then f:SetTitle(title) elseif f.TitleText then f.TitleText:SetText(title) end
    table.insert(UISpecialFrames, name)
    f.width = width
    return f
end

-- A separate window follows its host, without changing the host's controls.
function UI.CompanionFit(screenWidth, screenHeight, left, right, width, height)
    if not (screenWidth and screenHeight and left and right and width and height)
        or width <= 0 or height <= 0 then return nil end
    local roomLeft = math.max(0, math.min(screenWidth, left))
    local roomRight = math.max(0, screenWidth - math.max(0, right))
    local onLeft = roomLeft > roomRight
    local room = onLeft and roomLeft or roomRight
    local scale = math.min(1, room / (width + 8), math.max(0, screenHeight - 16) / height)
    if scale < 0.7 then return nil end
    return onLeft, scale
end

function UI.FitScreen(frame, originalScale, extraWidth)
    local current = frame:GetScale()
    local parentScale = UIParent:GetEffectiveScale()
    local base = frame:GetEffectiveScale() / current / parentScale * originalScale
    local width = (frame:GetWidth() + (extraWidth or 0)) * base
    local height = frame:GetHeight() * base
    if width <= 0 or height <= 0 then return end
    local factor = math.min(1, math.max(1, UIParent:GetWidth() - 16) / width,
        math.max(1, UIParent:GetHeight() - 16) / height)
    local scale = originalScale * factor
    if math.abs(current - scale) > 0.0001 then frame:SetScale(scale) end
end

function UI.Companion(name, title, width, height, host, stop)
    local f = UI.Window(name, title, width, height)
    f:SetMovable(false)
    f:SetScript("OnDragStart", nil)
    f:SetScript("OnDragStop", nil)
    f:SetClampedToScreen(true)
    f:Hide()
    f:HookScript("OnHide", function() if stop then stop() end end)
    host:HookScript("OnHide", function() f:Hide() end)
    function f:SetAvoidProvider(provider)
        self.avoidProvider = provider
        self:WatchAvoid()
    end
    function f:WatchAvoid()
        local avoid = self.avoidProvider and self.avoidProvider()
        if not avoid or avoid == self.watchedAvoid then return avoid end
        self.watchedAvoid = avoid
        for _, event in ipairs({ "OnShow", "OnHide", "OnSizeChanged" }) do
            avoid:HookScript(event, function() if self:IsShown() then self:Place() end end)
        end
        return avoid
    end
    function f:Place()
        local right, left = host:GetRight(), host:GetLeft()
        local parentScale = UIParent:GetEffectiveScale()
        local hostScale = host:GetEffectiveScale() / parentScale
        local leftFrame, rightFrame = host, host
        left, right = left and left * hostScale, right and right * hostScale
        local avoid = self:WatchAvoid()
        if avoid and avoid:IsShown() then
            local scale = avoid:GetEffectiveScale() / parentScale
            local avoidLeft, avoidRight = avoid:GetLeft(), avoid:GetRight()
            if avoidLeft and (not left or avoidLeft * scale < left) then
                left, leftFrame = avoidLeft * scale, avoid
            end
            if avoidRight and (not right or avoidRight * scale > right) then
                right, rightFrame = avoidRight * scale, avoid
            end
        end
        local ownScale = self:GetScale()
        local baseScale = self:GetEffectiveScale() / ownScale / parentScale
        local onLeft, fit = UI.CompanionFit(UIParent:GetWidth(), UIParent:GetHeight(),
            left, right, self:GetWidth() * baseScale, self:GetHeight() * baseScale)
        if not fit then
            if self:IsShown() then self:Hide() end
            ns.Print("there is no room beside this window; reduce the UI scale or move the window.")
            return false
        end
        self:SetScale(fit)
        self:ClearAllPoints()
        local edge = onLeft and leftFrame or rightFrame
        local hostTop, edgeTop = host:GetTop(), edge:GetTop()
        local y = 0
        if hostTop and edgeTop then
            y = (hostTop * hostScale - edgeTop * edge:GetEffectiveScale() / parentScale) / (baseScale * fit)
        end
        if onLeft then
            self:SetPoint("TOPRIGHT", edge, "TOPLEFT", -8, y)
        else
            self:SetPoint("TOPLEFT", edge, "TOPRIGHT", 8, y)
        end
        return true
    end
    host:HookScript("OnSizeChanged", function() if f:IsShown() then f:Place() end end)
    host:HookScript("OnDragStop", function() if f:IsShown() then f:Place() end end)
    if UIParent.HookScript then
        UIParent:HookScript("OnSizeChanged", function() if f:IsShown() then f:Place() end end)
    end
    for _, event in ipairs({ "UI_SCALE_CHANGED", "DISPLAY_SIZE_CHANGED" }) do pcall(f.RegisterEvent, f, event) end
    f:HookScript("OnEvent", function() if f:IsShown() then f:Place() end end)
    return f
end

-- the scroll area: the game's thin scroll bar, a child that holds the rows
function UI.Scroll(parent, width)
    local ok, scroll = pcall(CreateFrame, "ScrollFrame", nil, parent, "ScrollFrameTemplate")
    if not ok or not scroll then scroll = CreateFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate") end
    -- the bar only when there is something to scroll
    if scroll.ScrollBar and scroll.ScrollBar.SetHideIfUnscrollable then scroll.ScrollBar:SetHideIfUnscrollable(true) end
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(width, 1)
    scroll:SetScrollChild(content)
    scroll.content = content
    return scroll
end

-- the three bands of a page (docs/ui.md). opts: columns (column titles over the list), scroll
-- (false: the body holds its own things), footer (false: no footer band)
-- sets f.toolbar, f.body, f.columns, f.scroll, f.content, f.listWidth, f.empty, f.footer, f.status
function UI.Page(f, opts)
    opts = opts or {}
    local bottom = opts.footer == false and 10 or 40
    f.toolbar = CreateFrame("Frame", nil, f)
    f.toolbar:SetPoint("TOPLEFT", 64, -27)
    f.toolbar:SetPoint("TOPRIGHT", -14, -27)
    f.toolbar:SetHeight(32)

    local ok, body = pcall(CreateFrame, "Frame", nil, f, "InsetFrameTemplate")
    if not ok or not body then body = CreateFrame("Frame", nil, f) end
    body:SetPoint("TOPLEFT", 8, -62)
    body:SetPoint("BOTTOMRIGHT", -6, bottom)
    f.body = body

    -- the list: 8 px in from the inset, room for the scroll bar on the right
    f.listWidth = f.width - 14 - 8 - 22
    local top = -6
    if opts.columns then
        f.columns = CreateFrame("Frame", nil, body)
        f.columns:SetPoint("TOPLEFT", 8, -4)
        f.columns:SetSize(f.listWidth, 22)
        local line = UI.Divider(f.columns)
        line:SetPoint("BOTTOMLEFT")
        line:SetPoint("BOTTOMRIGHT")
        top = -30
    end
    if opts.scroll ~= false then
        f.scroll = UI.Scroll(body, f.listWidth)
        f.scroll:SetPoint("TOPLEFT", 8, top)
        f.scroll:SetPoint("BOTTOMRIGHT", -22, 6)
        f.content = f.scroll.content
        f.empty = UI.Text(body, "GameFontDisable")
        f.empty:SetPoint("CENTER", f.scroll, "CENTER", 0, 0)
        f.empty:SetWidth(f.listWidth - 60)
        f.empty:SetJustifyH("CENTER")
        f.empty:SetWordWrap(true)
    end

    if opts.footer ~= false then
        f.footer = CreateFrame("Frame", nil, f)
        f.footer:SetPoint("BOTTOMLEFT", 14, 9)
        f.footer:SetPoint("BOTTOMRIGHT", -12, 9)
        f.footer:SetHeight(24)
        f.status = UI.Text(f.footer, "GameFontNormalSmall")
        f.status:SetPoint("LEFT", 0, 0)
    end
    return f
end

-- a column title, centred on x in the list (or from its left with justify "LEFT" / right "RIGHT")
function UI.ColumnTitle(f, text, x, justify)
    local fs = UI.Text(f.columns, "GameFontNormalSmall")
    if justify == "RIGHT" then
        fs:SetPoint("RIGHT", f.columns, "LEFT", x, 1)
        fs:SetJustifyH("RIGHT")
    elseif justify == "LEFT" then
        fs:SetPoint("LEFT", f.columns, "LEFT", x, 1)
    else
        fs:SetPoint("CENTER", f.columns, "LEFT", x, 1)
        fs:SetJustifyH("CENTER")
    end
    fs:SetText(text)
    return fs
end

---------------------------------------------------------------------------
-- Lists: laid out from the top, in the order given
---------------------------------------------------------------------------

-- places rows (any frames with a height) one under the other; returns the total height
function UI.Stack(content, frames)
    local y = 0
    for _, frame in ipairs(frames) do
        frame:ClearAllPoints()
        frame:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
        frame:SetPoint("TOPRIGHT", content, "TOPRIGHT", 0, -y)
        frame:Show()
        y = y + frame.height
    end
    content:SetHeight(math.max(1, y))
    return y
end

-- a pool of frames made by build(); Get(i) gives the i-th, HideFrom(n) hides the rest
function UI.Pool(build)
    local pool = { frames = {} }
    function pool:Get(i)
        if not self.frames[i] then self.frames[i] = build() end
        return self.frames[i]
    end
    function pool:HideFrom(n)
        for i = n, #self.frames do self.frames[i]:Hide() end
    end
    return pool
end

-- a section header: gold name, grey count, the gold divider under them
function UI.SectionHeader(parent)
    local h = CreateFrame("Frame", nil, parent)
    h.height = 30
    h:SetHeight(h.height)
    h.icon = h:CreateTexture(nil, "ARTWORK")
    h.icon:SetSize(16, 16)
    h.icon:SetPoint("BOTTOMLEFT", 4, 7)
    h.label = UI.Text(h, "GameFontNormal")
    h.label:SetPoint("BOTTOMLEFT", 4, 8)
    h.count = UI.Text(h, "GameFontDisableSmall")
    h.count:SetPoint("LEFT", h.label, "RIGHT", 6, 0)
    local line = UI.Divider(h)
    line:SetPoint("BOTTOMLEFT", 0, 2)
    line:SetPoint("BOTTOMRIGHT", 0, 2)
    -- icon: a file, or a function setting the texture (an atlas)
    function h:Set(text, count, icon)
        self.icon:SetShown(icon ~= nil)
        if type(icon) == "function" then icon(self.icon) elseif icon then self.icon:SetTexture(icon) end
        self.label:ClearAllPoints()
        if icon then
            self.label:SetPoint("LEFT", self.icon, "RIGHT", 6, 0)
        else
            self.label:SetPoint("BOTTOMLEFT", 4, 8)
        end
        self.label:SetText(text)
        self.count:SetText(count or "")
    end
    return h
end

-- a row: the game's row highlight while the mouse is over it or anything on it (Track)
function UI.Row(parent, height)
    local row = CreateFrame("Button", nil, parent)
    row.height = height
    row:SetHeight(height)
    row.hover = row:CreateTexture(nil, "BACKGROUND", nil, 2)
    row.hover:SetAllPoints()
    if ns.SetAtlas(row.hover, "auctionhouse-ui-row-highlight") then
        row.hover:SetBlendMode("ADD")
    else
        row.hover:SetColorTexture(1, 1, 1, 0.06)
    end
    row.hover:Hide()
    row.selected = row:CreateTexture(nil, "BACKGROUND", nil, 1)
    row.selected:SetAllPoints()
    if ns.SetAtlas(row.selected, "auctionhouse-ui-row-select") then
        row.selected:SetBlendMode("ADD")
    else
        row.selected:SetColorTexture(1, 0.82, 0, 0.08)
    end
    row.selected:Hide()
    row.onEnter, row.onLeave = {}, {}
    local function Enter()
        row.hover:Show()
        for _, fn in ipairs(row.onEnter) do fn(row) end
    end
    local function Leave()
        if row:IsMouseOver() then return end
        row.hover:Hide()
        for _, fn in ipairs(row.onLeave) do fn(row) end
    end
    function row:Track(frame)
        frame:HookScript("OnEnter", Enter)
        frame:HookScript("OnLeave", Leave)
    end
    row:SetScript("OnEnter", Enter)
    row:SetScript("OnLeave", Leave)
    return row
end

-- the row of an item list (Clean Up): opts.check (a checkbox at the left), opts.lines
-- (grey lines under the name: 1 or 2), opts.action (the text of the button at the right edge),
-- opts.width (the list's)
-- sets row.check, row.item, row.name, row.line[1..2], row.value, row.sub, row.action
function UI.ItemRow(parent, opts)
    local two = (opts.lines or 1) > 1
    local row = UI.Row(parent, two and 50 or 40)
    local x = 6
    if opts.check then
        row.check = UI.Checkbox(row)
        row.check:SetPoint("LEFT", 0, 0)
        row:Track(row.check)
        x = 32
    end
    row.item = UI.ItemIcon(row, two and 36 or 32)
    row.item:SetPoint("LEFT", x, 0)
    row:Track(row.item)

    local right = -8
    if opts.action then
        row.action = UI.Button(row, opts.action, 58, 20)
        row.action:SetPoint("RIGHT", -4, 0)
        row:Track(row.action)
        right = -70
    end
    row.value = UI.Text(row, "GameFontHighlightSmall")
    row.value:SetJustifyH("RIGHT")
    row.sub = UI.Text(row, "GameFontDisableSmall")
    row.sub:SetJustifyH("RIGHT")
    if two then
        row.value:SetPoint("BOTTOMRIGHT", row, "RIGHT", right, 2)
        row.sub:SetPoint("TOPRIGHT", row, "RIGHT", right, -3)
    else
        row.value:SetPoint("RIGHT", row, "RIGHT", right, 0)
    end

    local textX = x + (two and 36 or 32) + 10
    local textW = (opts.width or 516) - textX + right - 92
    row.name = UI.Text(row, "GameFontHighlight")
    row.name:SetPoint("TOPLEFT", row, "TOPLEFT", textX, two and -7 or -6)
    row.name:SetWidth(textW)
    row.line = {}
    local previous = row.name
    for i = 1, (opts.lines or 1) do
        local line = UI.Text(row, "GameFontDisableSmall")
        line:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", 0, -3)
        line:SetWidth(textW)
        row.line[i] = line
        previous = line
    end
    return row
end

---------------------------------------------------------------------------
-- Settings rows: icon and label on the left, the control in a column on the right
---------------------------------------------------------------------------

UI.CONTROL_X = 340

function UI.SettingRow(parent, label, icon)
    local row = CreateFrame("Frame", nil, parent)
    local textX, controlX = 34, UI.CONTROL_X
    row.height = 34
    row:SetHeight(row.height)
    row:EnableMouse(true)
    local hover = row:CreateTexture(nil, "BACKGROUND")
    hover:SetAllPoints()
    hover:SetColorTexture(1, 1, 1, 0.06)   -- (the Settings panel's own hover)
    hover:Hide()
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(18, 18)
    row.icon:SetPoint("LEFT", 8, 0)
    if icon then icon(row.icon) end
    local labelFont = "GameFontNormal"
    row.label = UI.Text(row, labelFont)
    row.label:SetPoint("LEFT", textX, 0)
    row.label:SetWidth(controlX - textX - 8)
    row.label:SetText(label)
    local function Enter() hover:Show() end
    local function Leave() if not row:IsMouseOver() then hover:Hide() end end
    row:SetScript("OnEnter", Enter)
    row:SetScript("OnLeave", Leave)
    -- a grey line under the label (the row gets taller); off = not available, the line says why
    function row:About(text, off)
        if not self.about then
            self.about = UI.Text(self, "GameFontDisableSmall")
            self.about:SetPoint("TOPLEFT", self, "TOPLEFT", textX, -24)
            self.about:SetWidth(controlX - textX - 8)
            self.label:ClearAllPoints()
            self.label:SetPoint("TOPLEFT", textX, -8)
            self.height = 44
            self:SetHeight(self.height)
        end
        self.about:SetText(text)
        self.label:SetFontObject(off and "GameFontDisable" or labelFont)
        self.icon:SetDesaturated(off and true or false)
        if self.control and self.control.SetEnabled then self.control:SetEnabled(not off) end
    end
    function row:Control(control, width)
        control:SetParent(self)
        control:ClearAllPoints()
        control:SetPoint("LEFT", self, "LEFT", controlX, 0)
        control:HookScript("OnEnter", Enter)
        control:HookScript("OnLeave", Leave)
        self.control = control
        return control
    end
    return row
end

---------------------------------------------------------------------------
-- A slot of the action bar's look (Camelot MainMenuBarBagButtons: the icon under the action bar's
-- icon mask, the bag bar's icon frame over it, the same frame added on hover and while lit).
-- w, h: its size; atlas: its frame. Sets b.icon and b.lit (the lit frame, hidden)
---------------------------------------------------------------------------

UI.BAR_SLOT = "ui-hud-actionbar-iconframe-bags"
function UI.BarSlotArt(b, w, h, atlas)
    local icon = b.icon or b:CreateTexture(nil, "BORDER")
    icon:ClearAllPoints()
    icon:SetAllPoints()
    b.icon = icon
    if b.CreateMaskTexture then
        local mask = b:CreateMaskTexture()
        if ns.SetAtlas(mask, "UI-HUD-ActionBar-IconFrame-Mask") then
            mask:SetPoint("TOPLEFT", icon, "TOPLEFT", -8, 8)
            mask:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", 8, -8)
            icon:AddMaskTexture(mask)
        end
    end
    -- (the game's: 46 wide for a 45 slot, its own width for the narrow keyring)
    local fw, fh = w >= 45 and w + 1 or w, h + 1
    local function Frame(layer, sub)
        local t = b:CreateTexture(nil, layer, nil, sub)
        t:SetPoint("TOPLEFT")
        t:SetSize(fw, fh)
        if ns.SetAtlas(t, atlas) then return t, true end
        t:ClearAllPoints()
        t:SetPoint("TOPLEFT", -w / 3, h / 3)
        t:SetPoint("BOTTOMRIGHT", w / 3, -h / 3)
        t:SetTexture("Interface\\Buttons\\UI-Quickslot2")
        return t, false
    end
    b.slotFrame = Frame("OVERLAY")
    local hover, ok = Frame("HIGHLIGHT")
    if ok then
        hover:SetBlendMode("ADD")
        hover:SetAlpha(0.4)
    else
        hover:ClearAllPoints()
        hover:SetAllPoints()
        hover:SetTexture("Interface\\Buttons\\ButtonHilight-Square")
        hover:SetBlendMode("ADD")
    end
    local lit
    lit, ok = Frame("OVERLAY", 6)
    if not ok then
        lit:ClearAllPoints()
        lit:SetAllPoints()
        lit:SetTexture("Interface\\Buttons\\CheckButtonHilight")
    end
    lit:SetBlendMode("ADD")
    lit:Hide()
    b.lit = lit
    b:HookScript("OnMouseDown", function() icon:SetVertexColor(0.75, 0.75, 0.75) end)
    b:HookScript("OnMouseUp", function() icon:SetVertexColor(1, 1, 1) end)
    return b
end

---------------------------------------------------------------------------
-- A bag slot, as on the game's bag bar (Bank Buddy's row; with bar = true Bag Buddy's bag bar):
-- the bag's picture, its tooltip; drag it away to take the bag off, drop a bag on it to put it on.
-- light(bag, on): the game's blue light on that bag's item slots while hovering. b:SetBag(bag)
---------------------------------------------------------------------------

local function InvSlot(bag)
    if C_Container and C_Container.ContainerIDToInventoryID then
        local ok, id = pcall(C_Container.ContainerIDToInventoryID, bag)
        if ok then return id end
    end
end

function UI.BagSlot(parent, light, bar)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(37, 37)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints()
    if not ns.SetAtlas(b.bg, "bank-frame-bag-slot-bg") then
        b.bg:SetTexture("Interface\\Paperdoll\\UI-PaperDoll-Slot-Bag")
    end
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    b.frame = b:CreateTexture(nil, "ARTWORK", nil, 1)
    b.frame:SetAllPoints()
    ns.SetAtlas(b.frame, "bank-frame-bag-slotframe")
    b:SetHighlightTexture("Interface\\Buttons\\CheckButtonHilight", "ADD")
    b:RegisterForDrag("LeftButton")
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if not (self.inv and GameTooltip:SetInventoryItem("player", self.inv)) then
            GameTooltip:SetText(_G.EQUIP_CONTAINER or "Equip Container")
        end
        GameTooltip:Show()
        if light and self.bag then light(self.bag, true) end
    end)
    b:SetScript("OnLeave", function(self)
        GameTooltip:Hide()
        if light and self.bag then light(self.bag, false) end
    end)
    b:SetScript("OnDragStart", function(self)
        if ns.InventoryBusy and ns.InventoryBusy() then return end
        if self.inv and PickupBagFromSlot then
            PickupBagFromSlot(self.inv)
        end
    end)
    local function Put(self)
        if not (self.inv and CursorHasItem()) then return end
        if ns.InventoryBusy and ns.InventoryBusy() then return end
        -- (owner, 0.1.335) a bag dropped on a bag that still holds items: Bag Buddy swaps it
        if ns.SwapBagOnDrop and ns.SwapBagOnDrop(self.bag, self.inv) then return end
        if PutItemInBag then PutItemInBag(self.inv) end
    end
    b:SetScript("OnReceiveDrag", Put)
    b:SetScript("OnClick", Put)
    function b:SetBag(bag)
        self.bag = bag
        self.inv = InvSlot(bag)
        local icon = self.inv and GetInventoryItemTexture and GetInventoryItemTexture("player", self.inv)
        -- (on the bar an empty slot shows the game's empty bag picture, as its own bag bar does)
        if not icon and bar then icon = self.empty end
        self.icon:SetTexture(icon)
        self.icon:SetShown(icon ~= nil)
    end
    if bar then
        b:SetSize(45, 45)
        b.bg:Hide()
        b.frame:Hide()
        local plain = b.GetHighlightTexture and b:GetHighlightTexture()
        if plain and plain.SetAlpha then plain:SetAlpha(0) end
        UI.BarSlotArt(b, 45, 45, bar == "reagent" and "UI-HUD-ActionBar-IconFrame" or UI.BAR_SLOT)
        local _, empty = nil, nil
        if GetInventorySlotInfo then
            local ok, _, texture = pcall(GetInventorySlotInfo, bar == "reagent" and "ReagentBag0Slot" or "Bag0Slot")
            if ok then empty = texture end
        end
        b.empty = empty or "Interface\\Paperdoll\\UI-PaperDoll-Slot-Bag"
    end
    return b
end

---------------------------------------------------------------------------
-- (owner, 0.1.369) a window's free slots on its icon: the game's "(27)" at the icon's foot (as its
-- combined bag shows them with a gamepad), or Bag Buddy's bare number in the icon's bottom right
-- corner, as an item's count (Settings > Free slots, db.freeStyle). c:Set(free, total, live):
-- free nil hides it; live false greys it (as last seen, not now)
---------------------------------------------------------------------------

function UI.FreeCount(parent, portrait)
    local c = CreateFrame("Frame", nil, parent)
    c:SetAllPoints(portrait)
    c:SetFrameLevel((tonumber((parent:GetFrameLevel())) or 1) + 40)
    if c.EnableMouse then c:EnableMouse(false) end
    c.text = c:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    function c:Set(free, total, live)
        self:SetShown(free ~= nil)
        if free == nil then return end
        local text = self.text
        text:ClearAllPoints()
        if ns.db.freeStyle == "buddy" then
            text:SetFontObject("NumberFontNormal")
            text:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", -2, 3)
            text:SetText(tostring(free))
        else
            text:SetFontObject("NumberFontNormalSmall")
            text:SetPoint("BOTTOM", self, "BOTTOM", 0, 5)
            text:SetText(string.format("(%d)", free))
        end
        if live == false then text:SetTextColor(0.6, 0.6, 0.6) else text:SetTextColor(1, 1, 1) end
        self.free, self.total, self.live = free, total, live
    end
    c:Hide()
    return c
end

---------------------------------------------------------------------------
-- The icon picker (owner, 0.1.354; docs/vision.md: "picked in a window like the macro icon picker,
-- the game's own if it can be reused"): the game's IconSelectorPopupFrameTemplate, as its equipment
-- manager uses it, without the name box. Our own choices come first (`extras`), then every icon of
-- the game; an item or spell dropped on it picks its icon. done(icon) gets nil for the first choice
-- (the default)
---------------------------------------------------------------------------

local picker

-- the icons Bag Buddy offers first: the logo, then what you carry and bank, then the game's bags
function UI.IconChoices(first)
    local list = { UI.PORTRAIT }
    for _, icon in ipairs(first or {}) do table.insert(list, icon) end
    for bag = 1, 5 do
        local inv = C_Container and C_Container.ContainerIDToInventoryID and C_Container.ContainerIDToInventoryID(bag)
        local icon = inv and GetInventoryItemTexture("player", inv)
        if icon then table.insert(list, icon) end
    end
    local shape = ns.db and ns.db.bankTabs and ns.CharKey and ns.db.bankTabs[ns.CharKey()]
    for _, tab in ipairs(shape and shape.tabs or {}) do
        if tab.icon then table.insert(list, tab.icon) end
    end
    for i = 7, 12 do table.insert(list, "Interface\\Icons\\INV_Misc_Bag_" .. string.format("%02d", i)) end
    return list
end

function UI.PickIcon(anchor, title, extras, current, done)
    if not (IconDataProviderMixin and CreateAndInitFromMixin) then return end
    if not picker then
        local ok, f = pcall(CreateFrame, "Frame", "BagBuddyIconPicker", UIParent, "IconSelectorPopupFrameTemplate")
        if not (ok and f) then
            ns.Print("the game's icon picker is missing here.")
            return
        end
        picker = f
        f:SetFrameStrata("DIALOG")
        f:SetToplevel(true)
        f:EnableMouse(true)
        local box = f.BorderBox
        -- no name to type: the header says what the icon is for, OK is always on
        if box.IconSelectorEditBox then box.IconSelectorEditBox:Hide() end
        f:HookScript("OnShow", function(self)
            local p = self.provider
            self.iconDataProvider = p
            self:SetIconFilter(IconSelectorPopupFrameIconFilterTypes.All)
            local getSelection = GenerateClosure(self.GetIconByIndex, self)
            local getNumSelections = GenerateClosure(self.GetNumIcons, self)
            self.IconSelector:SetSelectionsDataProvider(getSelection, getNumSelections)
            local index = self.current and self:GetIndexOfIcon(self.current) or 2
            self.IconSelector:SetSelectedIndex(index)
            self.picked = self.current or self:GetIconByIndex(2)
            box.SelectedIconArea.SelectedIconButton:SetIconTexture(self.picked)
            self.IconSelector:ScrollToSelectedIndex()
            self:SetSelectedIconText()
            box.OkayButton:Enable()
            self.IconSelector:SetSelectedCallback(function(_, icon)
                self.picked = icon
                box.SelectedIconArea.SelectedIconButton:SetIconTexture(icon)
                self:SetSelectedIconText()
            end)
        end)
        f:HookScript("OnHide", function(self)
            if self.provider then self.provider:Release() end
            self.provider, self.iconDataProvider = nil, nil
        end)
        function f:OkayButton_OnClick()
            local icon = self.picked
            -- (an item or spell dropped on it: only the button knows)
            if self:GetSelectedIndex() == nil then icon = self.BorderBox.SelectedIconArea.SelectedIconButton:GetIconTexture() end
            local first = self:GetIconByIndex(2)
            local cb = self.done
            self:Hide()
            if cb then cb(icon ~= first and icon or nil) end
        end
        tinsert(UISpecialFrames, "BagBuddyIconPicker")
    end
    picker:Hide()
    -- (Equipment: its extra icons show with "All" and "Item"; ours replace what you wear)
    local p = CreateAndInitFromMixin(IconDataProviderMixin, IconDataProviderExtraType.Equipment)
    local seen, list = {}, {}
    for _, icon in ipairs(extras) do
        if icon and not seen[icon] then
            seen[icon] = true
            table.insert(list, icon)
        end
    end
    p.extraIcons = list
    picker.provider, picker.current, picker.done = p, current, done
    picker.BorderBox.EditBoxHeaderText:SetText(title)
    -- (owner, 0.1.355: right of the bag window it ran off the screen) on the side with room
    picker:ClearAllPoints()
    picker:SetClampedToScreen(true)
    local scale = (tonumber((anchor:GetEffectiveScale())) or 1) / (tonumber((UIParent:GetEffectiveScale())) or 1)
    local right = (tonumber((anchor:GetRight())) or 0) * scale
    local left = (tonumber((anchor:GetLeft())) or 0) * scale
    local width = tonumber((picker:GetWidth())) or 525
    local screen = tonumber((UIParent:GetWidth())) or 1920
    if screen - right >= width or left < width and screen - right > left then
        picker:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 0, 0)
    else
        picker:SetPoint("TOPRIGHT", anchor, "TOPLEFT", 0, 0)
    end
    picker:Show()
end
