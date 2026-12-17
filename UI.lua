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

-- (the debug export) a block of text to copy, in an inset with the game's thin scroll bar: read only,
-- a click selects all of it for Ctrl+C (Cmd+C), "Copied" once you did. It keeps the keyboard only
-- while the mouse is over it. box:SetCopyText(text)
function UI.CopyText(parent, width, height)
    local ok, holder = pcall(CreateFrame, "Frame", nil, parent, "InsetFrameTemplate")
    if not ok or not holder then holder = CreateFrame("Frame", nil, parent) end
    holder:SetSize(width, height)
    local scroll = UI.Scroll(holder, width - 34)
    scroll:SetPoint("TOPLEFT", 8, -6)
    scroll:SetPoint("BOTTOMRIGHT", -26, 18)
    local box = CreateFrame("EditBox", nil, scroll)
    box:SetMultiLine(true)
    box:SetAutoFocus(false)
    box:SetFontObject("GameFontHighlightSmall")
    box:SetWidth(width - 34)
    box:SetHeight(height)
    scroll:SetScrollChild(box)
    scroll.content = box
    holder.box, holder.text = box, ""
    local mac = IsMacClient and IsMacClient()
    local hint = holder:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hint:SetPoint("BOTTOMRIGHT", -8, 5)
    local function Hint(copied)
        hint:SetText(copied and "|cff40c040Copied|r" or ((mac and "Cmd+C" or "Ctrl+C") .. " to copy"))
    end
    Hint(false)
    local function Select()
        box:SetFocus()
        box:HighlightText()
    end
    box:SetScript("OnTextChanged", function(self, byUser)
        if byUser and self:GetText() ~= holder.text then
            self:SetText(holder.text)
            self:HighlightText()
        end
    end)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    box:SetScript("OnMouseUp", Select)
    box:HookScript("OnKeyDown", function(_, key)
        local held = (mac and IsMetaKeyDown and IsMetaKeyDown()) or (IsControlKeyDown and IsControlKeyDown())
        if key == "C" and held then
            Hint(true)
            local text = holder.text
            C_Timer.After(1.5, function() if holder.text == text then Hint(false) end end)
        end
    end)
    holder:EnableMouse(true)
    holder:SetScript("OnMouseUp", Select)
    local function Release()
        if not holder:IsMouseOver() then box:ClearFocus() end
    end
    box:SetScript("OnLeave", Release)
    holder:SetScript("OnLeave", Release)
    holder:HookScript("OnHide", function() box:ClearFocus() end)
    function holder:SetCopyText(text)
        self.text = text or ""
        box:SetText(self.text)
        box:SetCursorPosition(0)
        Hint(false)
    end
    return holder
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

-- (owner, 0.1.380: the professions window opened with K at the mailbox went where the game puts its
-- next window, right of the mail, under ours) the windows the game has laid out (its panel slots),
-- with the one it is placing now (positioned before it is shown)
local PANEL_AREAS = { "left", "center", "right", "doublewide", "fullscreen" }
local companions, placing = {}, nil
function UI.OpenPanels()
    local list = {}
    if type(GetUIPanel) ~= "function" then return list end
    for _, area in ipairs(PANEL_AREAS) do
        local ok, panel = pcall(GetUIPanel, area)
        if ok and type(panel) == "table" and panel.GetLeft and (panel == placing or panel:IsShown()) then
            table.insert(list, panel)
        end
    end
    return list
end

-- every companion looks again after the game has placed its windows (one opened or closed)
local function PanelsChanged(current)
    placing = current
    for _, f in ipairs(companions) do pcall(f.Recheck, f) end
    placing = nil
    -- (once more when the new window is shown)
    if C_Timer and C_Timer.After then
        C_Timer.After(0, function() for _, f in ipairs(companions) do pcall(f.Recheck, f) end end)
    end
end
if type(UpdateUIPanelPositions) == "function" and hooksecurefunc then
    hooksecurefunc("UpdateUIPanelPositions", PanelsChanged)
end
UI.PanelsChanged = PanelsChanged

function UI.Companion(name, title, width, height, host, stop)
    local f = UI.Window(name, title, width, height)
    f:SetMovable(false)
    f:SetScript("OnDragStart", nil)
    f:SetScript("OnDragStop", nil)
    f:SetClampedToScreen(true)
    f:Hide()
    -- stop(aside): aside = it stepped aside for a window of the game (its work stops, but it was not
    -- closed: it comes back when there is room)
    f:HookScript("OnHide", function()
        if f.steppingAside then
            if stop then stop(true) end
            return
        end
        f.waiting = nil
        if stop then stop() end
    end)
    -- (the host closing stops it, shown or stepped aside)
    host:HookScript("OnHide", function()
        local aside = f.waiting and not f:IsShown()
        f.waiting = nil
        if aside then
            if stop then stop() end
        else
            f:Hide()
        end
    end)
    table.insert(companions, f)
    function f:SetAvoidProvider(provider)
        self.avoidProvider = provider
        self:WatchAvoid()
    end
    function f:WatchAvoid()
        local avoid = self.avoidProvider and self.avoidProvider()
        if not avoid or avoid == self.watchedAvoid then return avoid end
        self.watchedAvoid = avoid
        for _, event in ipairs({ "OnShow", "OnHide", "OnSizeChanged" }) do
            avoid:HookScript(event, function() self:Recheck() end)
        end
        return avoid
    end
    -- placed again when shown; back when it stepped aside and there is room again (onRoom: the
    -- owner's refresh, which shows it)
    function f:Recheck()
        if self:IsShown() then
            self:Place()
        elseif self.waiting and host:IsShown() then
            if self.onRoom then
                self.waiting = nil
                self.onRoom()
            elseif self:Place() then
                self.waiting = nil
                self:Show()
            end
        end
    end
    function f:Place()
        local right, left = host:GetRight(), host:GetLeft()
        local parentScale = UIParent:GetEffectiveScale()
        local hostScale = host:GetEffectiveScale() / parentScale
        local leftFrame, rightFrame = host, host
        left, right = left and left * hostScale, right and right * hostScale
        local beside = UI.OpenPanels()
        local avoid = self:WatchAvoid()
        if avoid and avoid:IsShown() then table.insert(beside, avoid) end
        local others = false
        for _, other in ipairs(beside) do
            if other ~= host and other ~= self then
                local scale = other:GetEffectiveScale() / parentScale
                local otherLeft, otherRight = other:GetLeft(), other:GetRight()
                if otherLeft and otherRight then
                    others = true
                    if not left or otherLeft * scale < left then left, leftFrame = otherLeft * scale, other end
                    if not right or otherRight * scale > right then right, rightFrame = otherRight * scale, other end
                end
            end
        end
        local ownScale = self:GetScale()
        local baseScale = self:GetEffectiveScale() / ownScale / parentScale
        local onLeft, fit = UI.CompanionFit(UIParent:GetWidth(), UIParent:GetHeight(),
            left, right, self:GetWidth() * baseScale, self:GetHeight() * baseScale)
        if not fit then
            -- (no room while another window of the game is open: back when it closes)
            self.waiting = true
            if self:IsShown() then
                self.steppingAside = true
                self:Hide()
                self.steppingAside = nil
            end
            if not others then
                ns.Print("there is no room beside this window; reduce the UI scale or move the window.")
            end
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
    host:HookScript("OnSizeChanged", function() f:Recheck() end)
    host:HookScript("OnDragStop", function() f:Recheck() end)
    if UIParent.HookScript then
        UIParent:HookScript("OnSizeChanged", function() f:Recheck() end)
    end
    for _, event in ipairs({ "UI_SCALE_CHANGED", "DISPLAY_SIZE_CHANGED" }) do pcall(f.RegisterEvent, f, event) end
    f:HookScript("OnEvent", function() f:Recheck() end)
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

-- opts.stacked (a narrow column, Bank Buddy's Packing tab): the label, its grey line and the control
-- under one another, wrapped; row:Fit(width) lays them out
function UI.SettingRow(parent, label, icon, opts)
    local stacked = opts and opts.stacked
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
    if stacked then row.icon:SetPoint("TOPLEFT", 8, -6) else row.icon:SetPoint("LEFT", 8, 0) end
    if icon then icon(row.icon) end
    local labelFont = "GameFontNormal"
    row.label = UI.Text(row, labelFont)
    if stacked then
        row.label:SetPoint("TOPLEFT", textX, -8)
        row.label:SetWordWrap(true)
    else
        row.label:SetPoint("LEFT", textX, 0)
        row.label:SetWidth(controlX - textX - 8)
    end
    row.label:SetText(label)
    local function Enter() hover:Show() end
    local function Leave() if not row:IsMouseOver() then hover:Hide() end end
    row:SetScript("OnEnter", Enter)
    row:SetScript("OnLeave", Leave)
    -- a grey line under the label (the row gets taller); off = not available, the line says why
    function row:About(text, off)
        if not self.about then
            self.about = UI.Text(self, "GameFontDisableSmall")
            if stacked then
                self.about:SetWordWrap(true)
                self.about:SetPoint("TOPLEFT", self.label, "BOTTOMLEFT", 0, -2)
            else
                self.about:SetPoint("TOPLEFT", self, "TOPLEFT", textX, -24)
                self.about:SetWidth(controlX - textX - 8)
                self.label:ClearAllPoints()
                self.label:SetPoint("TOPLEFT", textX, -8)
                self.height = 44
                self:SetHeight(self.height)
            end
        end
        self.about:SetText(text)
        self.label:SetFontObject(off and "GameFontDisable" or labelFont)
        self.icon:SetDesaturated(off and true or false)
        if self.control and self.control.SetEnabled then self.control:SetEnabled(not off) end
    end
    function row:Control(control, width)
        control:SetParent(self)
        control:ClearAllPoints()
        if stacked then
            control:SetPoint("TOPLEFT", self, "TOPLEFT", textX, -30)
        else
            control:SetPoint("LEFT", self, "LEFT", controlX, 0)
        end
        control:HookScript("OnEnter", Enter)
        control:HookScript("OnLeave", Leave)
        self.control = control
        return control
    end
    -- (stacked) the texts wrapped to the column, the control under them, the row as tall as all of it
    function row:Fit(width)
        local w = math.max(60, (tonumber(width) or 256) - textX - 8)
        self.label:SetWidth(w)
        local h = 8 + (tonumber((self.label:GetStringHeight())) or 14)
        if self.about and self.about:IsShown() and (self.about:GetText() or "") ~= "" then
            self.about:SetWidth(w)
            h = h + 2 + (tonumber((self.about:GetStringHeight())) or 12)
        end
        if self.control then
            self.control:ClearAllPoints()
            self.control:SetPoint("TOPLEFT", self, "TOPLEFT", textX, -(h + 4))
            h = h + 4 + (tonumber((self.control:GetHeight())) or 22)
        end
        self.height = math.ceil(h + 8)
        self:SetHeight(self.height)
        return self.height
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
    -- Keep the game's one-pixel overhang when the bag slots fit a narrower bar.
    local extraWidth = w >= 45 and 1 or 0
    local function Frame(layer, sub)
        local t = b:CreateTexture(nil, layer, nil, sub)
        t:SetPoint("TOPLEFT")
        t:SetPoint("BOTTOMRIGHT", extraWidth, -1)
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

-- the picture on a bar slot: a game icon fills the slot as the game's do; our own art (owner, 0.1.373:
-- the backpack and the chest, clear around them) sits inset on the slot's dark background, clear of
-- the frame. own: true for our art
UI.BAR_INSET = 4
function UI.SetBarIcon(b, texture, own)
    local icon = b.icon
    icon:SetTexture(texture)
    icon:ClearAllPoints()
    if own then
        icon:SetPoint("TOPLEFT", UI.BAR_INSET, -UI.BAR_INSET)
        icon:SetPoint("BOTTOMRIGHT", -UI.BAR_INSET, UI.BAR_INSET)
    else
        icon:SetAllPoints()
    end
    if own and not b.iconBack then
        local back = b:CreateTexture(nil, "BACKGROUND")
        back:SetAllPoints()
        if not ns.SetAtlas(back, "UI-HUD-ActionBar-IconFrame-Background") then back:SetColorTexture(0.05, 0.05, 0.06, 1) end
        b.iconBack = back
    end
    if b.iconBack then b.iconBack:SetShown(own and true or false) end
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
-- (owner, 0.1.383: "on this bag row the keyring, not beside the widget") the keyring at the end of a
-- bag slot row (the bag window's, Bank Buddy's), in the bag slots' look: a click shows or hides your
-- keys under your bags (hidden at first), a key on the cursor goes in; lit while they show
---------------------------------------------------------------------------

function UI.HasKeyring()
    return C_ActionBar ~= nil and C_ActionBar.ShouldShowKeyring ~= nil and C_ActionBar.ShouldShowKeyring() == true
end

function UI.KeyringSlot(parent)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(37, 37)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints()
    if not ns.SetAtlas(b.bg, "bank-frame-bag-slot-bg") then
        b.bg:SetTexture("Interface\\Paperdoll\\UI-PaperDoll-Slot-Bag")
    end
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    b.icon:SetTexture("Interface\\Icons\\INV_Misc_Key_14")
    b.frame = b:CreateTexture(nil, "ARTWORK", nil, 1)
    b.frame:SetAllPoints()
    ns.SetAtlas(b.frame, "bank-frame-bag-slotframe")
    b.lit = b:CreateTexture(nil, "OVERLAY")
    b.lit:SetAllPoints()
    b.lit:SetTexture("Interface\\Buttons\\CheckButtonHilight")
    b.lit:SetBlendMode("ADD")
    b.lit:Hide()
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    b:RegisterForClicks("LeftButtonUp")
    local function Put()
        if CursorHasItem() and PutKeyInKeyRing then PutKeyInKeyRing() return true end
    end
    b:SetScript("OnReceiveDrag", Put)
    b:SetScript("OnClick", function()
        if Put() then return end
        if ns.ToggleKeyring then ns.ToggleKeyring() end
    end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(_G.KEYRING or "Keyring")
        GameTooltip:AddLine(ns.KeyringShown() and "Click to hide your keys." or "Click to show your keys under your bags.",
            1, 1, 1, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    function b:Refresh() self.lit:SetShown(ns.KeyringShown and ns.KeyringShown() or false) end
    ns.On("keyring", function() b:Refresh() end)
    b:Refresh()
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
-- The game's icon picker (owner, 0.1.354; 0.1.372: behind "All WoW icons..." of our own window
-- below): its IconSelectorPopupFrameTemplate, as its equipment manager uses it, without the name
-- box. Our choices come first (`extras`), then every icon of the game; an item or spell dropped on
-- it picks its icon. done(icon) gets nil for the first choice
---------------------------------------------------------------------------

local picker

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

---------------------------------------------------------------------------
-- Bag Buddy's own icon window (owner, 0.1.372: "custom built, the addon's icons first, All WoW
-- icons opens the macro picker"; 0.1.396: four ways to choose): both icons in one place, whichever
-- window it was opened from. At the top the two (a click picks which one changes); under them
-- "Style" (Default: our own picture; Blizzard: the game's own backpack / bank picture; Largest
-- bag: the picture of your biggest bag at that place, following your bags) and "Transmog" (any
-- bag's picture); "All WoW icons..." opens the game's picker above (UI.PickIcon) for the one
-- picked. Nothing is kept until Okay: Cancel, Escape or the close button leave both as they were.
---------------------------------------------------------------------------

-- (0.1.396) Bank Buddy's own chest (tools/make-bank-icon.py), clear around it like the backpack
UI.BANK_ICON = "Interface\\AddOns\\BagBuddy\\bankbuddy.tga"
-- the game's own: its backpack, and its character bank's tab picture (Camelot's BankFrame.xml,
-- iconTexture1; the second is the one the game falls back to)
UI.BLIZZARD_BAG = "Interface\\Buttons\\Button-Backpack-Up"
local BLIZZARD_BANK = { "Interface\\Icons\\INV_SideTab_Bank_c60", "Interface\\Icons\\ACHIEVEMENT_GUILDPERK_MOBILEBANKING" }

UI.BUDDY_ICONS = {
    { key = "bag", name = "Bag Buddy", field = "bagIcon", default = UI.PORTRAIT },
    { key = "bank", name = "Bank Buddy", field = "bankIcon", default = UI.BANK_ICON },
}

local function Target(key)
    for _, t in ipairs(UI.BUDDY_ICONS) do if t.key == key then return t end end
end

-- the game's picture for the one (a file the client lacks gives way to the next)
function UI.BlizzardIcon(key)
    if key ~= "bank" then return UI.BLIZZARD_BAG end
    for i, icon in ipairs(BLIZZARD_BANK) do
        if i == #BLIZZARD_BANK or not GetFileIDFromPath or GetFileIDFromPath(icon) then return icon end
    end
end

-- the biggest bag in a list of { size, icon, link } (the first of equals); nil when none has a picture
function UI.BiggestBag(tabs)
    local best
    for _, tab in ipairs(tabs or {}) do
        local size = tonumber(tab.size) or 0
        if tab.icon and size > 0 and (not best or size > best.size) then
            best = { size = size, icon = tab.icon, link = tab.link }
        end
    end
    return best
end

-- your bags 1-4 and the reagent bag as they are now (the backpack has no picture of its own)
local function CarriedBags()
    local tabs = {}
    local reagent = (Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag) or 5
    for bag = 1, (NUM_BAG_SLOTS or 4) + 1 do
        local id = bag <= (NUM_BAG_SLOTS or 4) and bag or reagent
        local ok, size, icon, link = pcall(function()
            local inv = C_Container.ContainerIDToInventoryID(id)
            return C_Container.GetContainerNumSlots(id), GetInventoryItemTexture("player", inv), GetInventoryItemLink("player", inv)
        end)
        if ok then table.insert(tabs, { size = size, icon = icon, link = link }) end
    end
    return tabs
end

-- the biggest bag at that place: the bags you carry, or the bank's bags as the bank last showed them
function UI.LargestBag(key)
    if key == "bank" then
        local shape = ns.db and ns.db.bankTabs and ns.CharKey and ns.db.bankTabs[ns.CharKey()]
        return UI.BiggestBag(shape and shape.tabs)
    end
    return UI.BiggestBag(CarriedBags())
end

-- Which picture one of them wears (owner, 0.1.396). `pick` is what db.bagIcon / db.bankIcon keep:
-- nil = our own, "blizzard" = the game's own backpack / bank picture, "largest" = the picture of the
-- biggest bag at that place (the game's until you have one), else a picture's path. surface "bar":
-- the launcher on the bag bar (our backpack alone, clear around it); else the window's portrait
function UI.IconFor(key, pick, surface)
    if pick == "largest" then
        local best = UI.LargestBag(key)
        if best then return best.icon end
        pick = "blizzard"
    end
    if pick == "blizzard" then return UI.BlizzardIcon(key) end
    if pick and not (key == "bag" and pick == UI.PORTRAIT) then return pick end
    if key == "bank" then return UI.BANK_ICON end
    return surface == "bar" and UI.BACKPACK or UI.PORTRAIT
end

function UI.BuddyIcon(key, surface)
    local t = Target(key)
    return UI.IconFor(key, ns.db and ns.db[t.field], surface)
end

-- a picture that follows your bags: tell every window when it changed (after bag and bank changes)
local followed = {}
function UI.WatchIcons()
    local changed = false
    for _, t in ipairs(UI.BUDDY_ICONS) do
        local now = ns.db and ns.db[t.field] == "largest" and UI.BuddyIcon(t.key, "bar") or nil
        if now ~= followed[t.key] then
            followed[t.key] = now
            changed = true
        end
    end
    if changed then ns.Fire("icons") end
end
ns.On("icons", function()
    for _, t in ipairs(UI.BUDDY_ICONS) do
        followed[t.key] = ns.db and ns.db[t.field] == "largest" and UI.BuddyIcon(t.key, "bar") or nil
    end
end)

-- what is kept for a pick: nil for the one's own default
function UI.IconToKeep(key, icon)
    local t = Target(key)
    if not t or icon == nil or icon == t.default then return nil end
    return icon
end

local function Same(a, b) return (a or false) == (b or false) end

-- the sections of the window for one of them: { title, { {keep, icon, label}, ... } }
-- Style: the three ways a picture follows (own, the game's, the biggest bag); Transmog: any bag's
-- picture, each once
function UI.BuddyIconSections(key)
    key = Target(key) and key or "bag"
    local ownName = key == "bank" and "Bank Buddy's own chest" or "Bag Buddy's own backpack"
    local game = key == "bank" and "The game's own bank picture" or "The game's own backpack"
    local best = UI.LargestBag(key)
    local biggest = best and string.format("Your biggest %s: %d slots", key == "bank" and "bank bag" or "bag", best.size)
        or string.format("Your biggest %s: none yet, the game's picture until then", key == "bank" and "bank bag" or "bag")
    local style = {
        { keep = nil, icon = UI.IconFor(key, nil, "bar"), label = "Default: " .. ownName },
        { keep = "blizzard", icon = UI.BlizzardIcon(key), label = "Blizzard: " .. game },
        { keep = "largest", icon = UI.IconFor(key, "largest", "bar"), label = biggest },
    }
    -- (the first two are above already)
    local seen, transmog = { [style[1].icon] = true, [style[2].icon] = true }, {}
    local function Add(icon, label)
        if icon and not seen[icon] then
            seen[icon] = true
            table.insert(transmog, { keep = icon, icon = icon, label = label })
        end
    end
    Add(UI.BACKPACK, "Bag Buddy's own backpack")
    Add(UI.BANK_ICON, "Bank Buddy's own chest")
    Add(UI.BLIZZARD_BAG, "The game's backpack")
    for _, tab in ipairs(CarriedBags()) do Add(tab.icon, "One of your bags") end
    local me = ns.CharKey and ns.CharKey()
    local function Remembered(source, label)
        local shape = ns.db and ns.db[source] and ns.db[source][me]
        for _, tab in ipairs(shape and shape.tabs or {}) do Add(tab.icon, label) end
    end
    Remembered("bankTabs", "One of your bank bags")
    -- (any bag of your other characters, kept as the bank and bags were last seen, a few at most)
    local others = {}
    for _, source in ipairs({ "bagTabs", "bankTabs" }) do
        for who, shape in pairs(ns.db and ns.db[source] or {}) do
            if who ~= me and who ~= "warband" then
                for _, tab in ipairs(shape.tabs or {}) do if tab.icon then table.insert(others, tab.icon) end end
            end
        end
    end
    table.sort(others)
    for i = 1, math.min(#others, 24) do Add(others[i], "A bag of another character") end
    for i = 7, 16 do
        local icon = "Interface\\Icons\\INV_Misc_Bag_" .. string.format("%02d", i)
        if not GetFileIDFromPath or GetFileIDFromPath(icon) then Add(icon, "A bag of the game") end
    end
    return { { "Style", style }, { "Transmog", transmog } }
end

local TILE, TILE_GAP, PER_ROW = 36, 6, 8
local buddyPicker

local function Beside(f, anchor)
    f:ClearAllPoints()
    if not anchor then
        f:SetPoint("CENTER")
        return
    end
    local scale = (tonumber((anchor:GetEffectiveScale())) or 1) / (tonumber((UIParent:GetEffectiveScale())) or 1)
    local right = (tonumber((anchor:GetRight())) or 0) * scale
    local left = (tonumber((anchor:GetLeft())) or 0) * scale
    local width = tonumber((f:GetWidth())) or 360
    local screen = tonumber((UIParent:GetWidth())) or 1920
    if screen - right >= width or left < width and screen - right > left then
        f:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 0, 0)
    else
        f:SetPoint("TOPRIGHT", anchor, "TOPLEFT", 0, 0)
    end
end

local function SlotBack(b)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints()
    if not ns.SetAtlas(b.bg, "bags-item-slot64") then b.bg:SetColorTexture(0, 0, 0, 0.5) end
    b.check = b:CreateTexture(nil, "OVERLAY")
    b.check:SetAllPoints()
    b.check:SetTexture("Interface\\Buttons\\CheckButtonHilight")
    b.check:SetBlendMode("ADD")
    b.check:Hide()
end

local function BuildBuddyPicker()
    local width = 24 + PER_ROW * TILE + (PER_ROW - 1) * TILE_GAP + 24
    local f = UI.Window("BagBuddyIcons", "Bag Buddy icons", width, 470)
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f.pending = {}
    f.targets = {}
    -- the two at the top: what each would look like, the one picked lit
    for i, t in ipairs(UI.BUDDY_ICONS) do
        local b = CreateFrame("Button", nil, f)
        b:SetSize(52, 52)
        b:SetPoint("TOP", f, "TOP", (i == 1 and -1 or 1) * 70, -34)
        b.icon = b:CreateTexture(nil, "ARTWORK")
        b.icon:SetAllPoints()
        SlotBack(b)
        b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
        b.name = UI.Text(b, "GameFontNormal")
        b.name:SetPoint("TOP", b, "BOTTOM", 0, -4)
        b.name:SetJustifyH("CENTER")
        b.name:SetText(t.name)
        b:SetScript("OnClick", function()
            f.target = t.key
            f:Fill()
            f:Paint()
        end)
        b.key = t.key
        f.targets[i] = b
    end
    f.hint = UI.Text(f, "GameFontHighlightSmall")
    f.hint:SetPoint("TOP", f, "TOP", 0, -108)
    f.hint:SetJustifyH("CENTER")
    -- the pictures, in sections (again at every opening: the bags you carry change)
    f.headers = UI.Pool(function() return UI.SectionHeader(f) end)
    f.tilePool = UI.Pool(function()
        local b = CreateFrame("Button", nil, f)
        b:SetSize(TILE, TILE)
        b.icon = b:CreateTexture(nil, "ARTWORK")
        b.icon:SetAllPoints()
        SlotBack(b)
        b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
        b:SetScript("OnClick", function(self)
            f.pending[f.target] = self.keep or nil
            f:Paint()
        end)
        b:SetScript("OnEnter", function(self)
            if not self.label then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            -- (owner, 0.1.377: the game's own order is r, g, b, alpha, wrap; a wrap in alpha's place threw)
            GameTooltip:SetText(self.label, 1, 1, 1, 1, true)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        return b
    end)
    function f:Fill()
        self.tiles = {}
        local y, n = -122, 0
        local sections = UI.BuddyIconSections(self.target)
        for i, section in ipairs(sections) do
            local h = self.headers:Get(i)
            h:ClearAllPoints()
            h:SetPoint("TOPLEFT", self, "TOPLEFT", 20, y)
            h:SetPoint("RIGHT", self, "RIGHT", -20, 0)
            h:Set(section[1])
            h:Show()
            y = y - h.height - 6
            for k, entry in ipairs(section[2]) do
                n = n + 1
                local b = self.tilePool:Get(n)
                local col, row = (k - 1) % PER_ROW, math.floor((k - 1) / PER_ROW)
                b:ClearAllPoints()
                b:SetPoint("TOPLEFT", self, "TOPLEFT", 24 + col * (TILE + TILE_GAP), y - row * (TILE + TILE_GAP))
                b.icon:SetTexture(entry.icon)
                -- (false = our own default: kept as nothing)
                b.keep, b.label = entry.keep or false, entry.label
                b:Show()
                table.insert(self.tiles, b)
            end
            y = y - math.ceil(#section[2] / PER_ROW) * (TILE + TILE_GAP) - 6
        end
        self.tilePool:HideFrom(n + 1)
        self.headers:HideFrom(#sections + 1)
        self:SetHeight(-y + 50)
    end
    -- the bottom: every icon of the game, then Cancel / Okay
    local all = UI.Button(f, "All WoW icons...", 130, 22)
    f.all = all
    all:SetPoint("BOTTOMLEFT", 16, 14)
    all:SetScript("OnClick", function()
        local t = Target(f.target)
        local extras = { UI.IconFor(t.key, f.pending[t.key], "bar") }
        for _, section in ipairs(UI.BuddyIconSections(t.key)) do
            for _, entry in ipairs(section[2]) do table.insert(extras, entry.icon) end
        end
        -- (the game's picker: its first choice means the default; here the one shown now)
        UI.PickIcon(f, t.name .. "'s icon", extras, nil, function(icon)
            if not f:IsShown() or icon == nil then return end
            f.pending[t.key] = UI.IconToKeep(t.key, icon)
            f:Paint()
        end)
    end)
    local okay = UI.Button(f, _G.OKAY or "Okay", 90, 22)
    f.okay = okay
    okay:SetPoint("BOTTOMRIGHT", -16, 14)
    okay:SetScript("OnClick", function()
        for _, t in ipairs(UI.BUDDY_ICONS) do ns.db[t.field] = f.pending[t.key] end
        f:Hide()
        ns.Fire("icons")
    end)
    local cancel = UI.Button(f, _G.CANCEL or "Cancel", 90, 22)
    f.cancel = cancel
    cancel:SetPoint("RIGHT", okay, "LEFT", -6, 0)
    cancel:SetScript("OnClick", function() f:Hide() end)
    f:HookScript("OnHide", function()
        if picker and picker:IsShown() then picker:Hide() end
    end)
    function f:Paint()
        local t = Target(self.target)
        for _, b in ipairs(self.targets) do
            b.icon:SetTexture(UI.IconFor(b.key, self.pending[b.key], "bar"))
            b.check:SetShown(b.key == self.target)
        end
        local shown = self.pending[t.key]
        for _, b in ipairs(self.tiles) do b.check:SetShown(Same(b.keep, shown)) end
        self.hint:SetText("Pick a picture for " .. t.name .. ".")
    end
    f:Hide()
    return f
end

-- key: "bag" or "bank", the one to change first; anchor: the window it was opened from
function ns.OpenIconPicker(key, anchor)
    if not buddyPicker then
        local ok, f = pcall(BuildBuddyPicker)
        if not ok then
            ns.Print("could not build the icon window: " .. tostring(f))
            return
        end
        buddyPicker = f
    end
    local f = buddyPicker
    f:Hide()
    for _, t in ipairs(UI.BUDDY_ICONS) do f.pending[t.key] = ns.db[t.field] end
    f.target = Target(key) and key or "bag"
    f:Fill()
    Beside(f, anchor)
    f:Show()
    f:Paint()
end
