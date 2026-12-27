--[[
Bag Buddy - the building blocks of every page (docs/ui.md): the window, its three bands (toolbar,
body, footer), lists with column titles, section headers and item rows, settings rows. Only the
game's current templates and atlases; an atlas the client lacks falls back to something quiet.
]]

local ADDON, ns = ...

local UI = {}
ns.UI = UI

UI.PORTRAIT = "Interface\\AddOns\\BagBuddy\\portrait.tga"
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

-- the bank window's own stone, tiled (nil where the client lacks it): the bank and the windows beside the game's are one family
function UI.Stone(parent, sub)
    local t = parent:CreateTexture(nil, "BACKGROUND", nil, sub or 0)
    if not ns.SetAtlas(t, "bank-frame-background") then t:Hide() return nil end
    t:SetHorizTile(true)
    t:SetVertTile(true)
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
            -- (a function that answers false has nothing to say here)
            if lines(GameTooltip, self) == false then GameTooltip:Hide() return end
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
    if type(box.Instructions) == "table" then box.Instructions:SetText(hint) end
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
        if type(self.Instructions) == "table" then self.Instructions:SetShown(self:GetText() == "") end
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
    f.toolbar:SetPoint("TOPLEFT", 64, -27)   -- (under the title bar, beside the portrait)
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

-- a part of the settings page: the big white title of the game's own settings lists (SettingsListSectionHeaderTemplate)
function UI.Heading(parent)
    local h = CreateFrame("Frame", nil, parent)
    h.height = 45
    h:SetHeight(h.height)
    h.label = UI.Text(h, "GameFontHighlightLarge")
    h.label:SetPoint("TOPLEFT", 7, -16)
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

UI.CONTROL_X = 420   -- (left of it the label and its grey line: about 60 letters)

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

---------------------------------------------------------------------------
-- The item slots of your bags that are ours to make (Bank Buddy's "Your bags", the reagent bag's and
-- the keys' under the combined bag): the game's own item button, filled as the game fills its own.
-- Its bag comes from its parent's ID, its slot from its own (never set button.bagID, ReagentBag.lua).
-- (owner, 2026-12-22: "every slot the same background as the game's bag") an empty slot of the game's
-- combined bag shows the bag it lies in, its icon as a grey shade (ContainerFrameItemButtonMixin,
-- Camelot's ContainerFrame.lua); the button asks its window whether to, and ours have no such window
---------------------------------------------------------------------------

function UI.BagItemButton(name, holder, slot)
    local b = CreateFrame("ItemButton", name, holder, "ContainerFrameItemButtonTemplate")
    b:SetID(slot)
    -- the template shows its blue shop glow until the game's own update or a hover hides it
    if b.BattlepayItemTexture then b.BattlepayItemTexture:Hide() end
    if b.NewItemTexture then b.NewItemTexture:Hide() end
    if b.BagIndicator then b.BagIndicator:Hide() end   -- (the blue of hovering the bag)
    if b.EmptyBagIcon and b.SyncAppearanceWithHasItem then
        b.ShouldUseBagIconForEmptySlot = function() return true end
    else
        local empty = b:CreateTexture(nil, "BACKGROUND")
        empty:SetAllPoints()
        if not ns.SetAtlas(empty, "bags-item-slot64") then empty:SetColorTexture(0, 0, 0, 0.4) end
    end
    return b
end

function UI.FillBagItemButton(b, bag, slot)
    local info = C_Container.GetContainerItemInfo(bag, slot)
    local icon = info and info.iconFileID
    if b.SetHasItem then b:SetHasItem(icon) end
    if SetItemButtonTexture then SetItemButtonTexture(b, icon) end
    if b.EmptyBagIcon and b.SyncAppearanceWithHasItem then b:SyncAppearanceWithHasItem() end
    if SetItemButtonQuality then SetItemButtonQuality(b, info and info.quality, info and info.hyperlink) end
    if SetItemButtonCount then SetItemButtonCount(b, info and info.stackCount or 0) end
    if SetItemButtonDesaturated then SetItemButtonDesaturated(b, info and info.isLocked) end
    if ns.UpdateQuestOverlay then ns.UpdateQuestOverlay(b, bag, slot) end
    if b.UpdateCooldown then b:UpdateCooldown(icon) end
    if b.SetMatchesSearch then b:SetMatchesSearch(not (info and info.isFiltered)) end
    if ns.RefreshOneButton then ns.RefreshOneButton(b) end
end

-- The same empty look on a slot that has no such method (the bank's own buttons, the saved view's
-- slots). bg: the slot's background, picture: its bag's icon (nil: an item lies in it, or no bag is
-- known). Returns whether it is drawn: the caller keeps its own background otherwise
UI.BACKPACK_SLOT = "Interface\\Icons\\ui-hud-actionbar-bag"   -- (the game's picture for the backpack's slots)
function UI.EmptyBagLook(b, bg, picture)
    local shade = rawget(b, "bagBuddyShade")
    local on = picture ~= nil and ns.SetAtlas(bg, "bags-item-slot-blank")
    if on and not shade then
        shade = b:CreateTexture(nil, "BORDER")
        shade:SetAllPoints()
        b.bagBuddyShade = shade
    end
    if on then
        shade:SetTexture(picture)
        local c = _G.EMPTY_BAG_SLOT_EFFECT_COLOR
        if c and c.GetRGBA then shade:SetVertexColor(c:GetRGBA()) else shade:SetVertexColor(0.5, 0.5, 0.5, 0.35) end
        if shade.SetDesaturation then shade:SetDesaturation(1) end
    end
    if shade then shade:SetShown(on) end
    return on
end

---------------------------------------------------------------------------
-- A bag slot, as on the game's bag bar (Bank Buddy's row; with bar = true Bag Buddy's bag bar):
-- the bag's picture, its tooltip; drag it away, or (owner, 2026-12-22; not on the bar) click it, to take
-- the bag off as any item of your bags, drop a bag on it to put it on.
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
    local function Lift(self)
        if ns.InventoryBusy and ns.InventoryBusy() then return end
        if self.inv and PickupBagFromSlot then
            if ns.BagLifted then ns.BagLifted(self.inv) end   -- (BagSwap.lua: taking a full bag off)
            PickupBagFromSlot(self.inv)
        end
    end
    b:SetScript("OnDragStart", Lift)
    -- returns whether there was something at the mouse to put here
    b.answersHeld = true
    local function Put(self)
        if ns.RefuseHeld and ns.RefuseHeld() then return true end   -- (an item of the saved bank: only a list takes it)
        if not CursorHasItem() then return false end
        if not self.inv or (ns.InventoryBusy and ns.InventoryBusy()) then return true end
        -- (owner, 0.1.335) a bag dropped on a bag that still holds items: Bag Buddy swaps it
        if ns.SwapBagOnDrop and ns.SwapBagOnDrop(self.bag, self.inv) then return true end
        if PutItemInBag then PutItemInBag(self.inv) end
        return true
    end
    b:SetScript("OnReceiveDrag", Put)
    b:SetScript("OnClick", function(self)
        if not Put(self) and not bar then Lift(self) end
    end)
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
-- keys under your bags (hidden at first), a key on the cursor goes in; lit while they show.
-- (owner, 0.1.403) light(bag, on), as for a bag slot, gives the keys' slots the game's blue light
-- while the mouse is on this slot and the keys show (hidden keys: nothing lights)
---------------------------------------------------------------------------

function UI.HasKeyring()
    return C_ActionBar ~= nil and C_ActionBar.ShouldShowKeyring ~= nil and C_ActionBar.ShouldShowKeyring() == true
end

function UI.KeyringSlot(parent, light, bag)
    local b = CreateFrame("Button", nil, parent)
    -- (owner, 2026-12-21: the game's own key ring, as its bag bar draws it, wiki forever branch Camelot/MainMenuBarBagButtons:
    -- a 33 x 45 slot, the picture ui-hud-actionbar-keyring on the small slot and the small icon frame; so 27 wide at our 37 high)
    b:SetSize(27, 37)
    b.hover = false
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints()
    if not ns.SetAtlas(b.bg, "UI-HUD-ActionBar-IconFrame-Slot-Small") then
        b.bg:SetColorTexture(0.05, 0.05, 0.05, 0.8)
    end
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetPoint("TOPLEFT", 2, -2)
    b.icon:SetPoint("BOTTOMRIGHT", -2, 2)
    b.icon:SetTexture("Interface\\Icons\\ui-hud-actionbar-keyring")
    b.frame = b:CreateTexture(nil, "ARTWORK", nil, 1)
    b.frame:SetAllPoints()
    if not ns.SetAtlas(b.frame, "UI-HUD-ActionBar-IconFrame-Small") then b.frame:Hide() end
    b.lit = b:CreateTexture(nil, "OVERLAY")
    b.lit:SetAllPoints()
    b.lit:SetTexture("Interface\\Buttons\\CheckButtonHilight")
    b.lit:SetBlendMode("ADD")
    b.lit:Hide()
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    b:RegisterForClicks("LeftButtonUp")
    b.answersHeld = true
    local function Put()
        if ns.RefuseHeld and ns.RefuseHeld() then return true end
        if CursorHasItem() and PutKeyInKeyRing then PutKeyInKeyRing() return true end
    end
    b:SetScript("OnReceiveDrag", Put)
    b:SetScript("OnClick", function()
        if Put() then return end
        if ns.ToggleKeyring then ns.ToggleKeyring() end
    end)
    function b:Light()
        if not (light and bag) then return end
        local mouseOn = self.hover == true
        local keysShown = ns.KeyringShown()
        light(bag, mouseOn and keysShown)
    end
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(_G.KEYRING or "Keyring")
        GameTooltip:AddLine(ns.KeyringShown() and "Click to hide your keys." or "Click to show your keys under your bags.",
            1, 1, 1, true)
        GameTooltip:Show()
        self.hover = true
        self:Light()
    end)
    b:SetScript("OnLeave", function(self)
        GameTooltip:Hide()
        self.hover = false
        self:Light()
    end)
    -- (hidden under the mouse, its leave may not come: the light would stay on the keys)
    b:SetScript("OnHide", function(self)
        if self.hover ~= true then return end
        self.hover = false
        self:Light()
    end)
    -- a click that shows or hides the keys while the mouse stays here: the light follows
    function b:Refresh()
        self.lit:SetShown(ns.KeyringShown and ns.KeyringShown() or false)
        if self.hover == true then self:Light() end
    end
    ns.On("keyring", function() b:Refresh() end)
    b:Refresh()
    return b
end

---------------------------------------------------------------------------
-- (owner, 0.1.369) a window's free slots on its icon: the game's "(27)" at the icon's foot (as its
-- combined bag shows them with a gamepad), or Bag Buddy's bare number in the icon's bottom right
-- corner, as an item's count (Settings > Your bags > Free slots, db.freeStyle). c:Set(free, total, live):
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
            text:SetFontObject("NumberFontNormal")   -- (owner, 2026-12-25: the small one read smaller than the game's)
            text:SetPoint("BOTTOM", self, "BOTTOM", 0, 5)
            text:SetText(string.format("(%d)", free))
        end
        -- (owner, 2026-12-25) white away from the bank too: it cannot change while you are not there
        text:SetTextColor(1, 1, 1)
        self.free, self.total, self.live = free, total, live
    end
    c:Hide()
    return c
end

---------------------------------------------------------------------------
-- Bag Buddy's two icons (owner, 0.1.372; reworked in 0.1.402): Bag Buddy's and Bank Buddy's pictures
-- are chosen together, as a pair, in one window that a click on either one's icon opens. Three
-- styles: Bag Buddy (our own pair), Blizzard (the game's own backpack and bank chest) and Your bags
-- (a bag of yours for each: one in your bag slots for Bag Buddy, one of your extra bank bags for
-- Bank Buddy; the game's backpack / pouch when there is none). Nothing is kept until Okay: Cancel,
-- Escape or the close button leave both as they were.
-- db.iconStyle: nil (ours) | "blizzard" | "bags"; db.iconBag, db.iconBank: the picture picked for
-- each in Your bags, kept as picked (a bag taken off later does not change it)
---------------------------------------------------------------------------

-- the close-ups for the bag bar (tools/make-textures.py): each fills the whole slot like a game icon
UI.BAG_BAR_ICON = "Interface\\AddOns\\BagBuddy\\bagbuddy-bar.tga"
UI.BANK_BAR_ICON = "Interface\\AddOns\\BagBuddy\\bankbuddy-bar.tga"
-- Bank Buddy's own chest (tools/make-bank-chest.py), clear around it like the backpack in the logo
UI.BANK_ICON = "Interface\\AddOns\\BagBuddy\\bankbuddy.tga"
-- the game's own: its backpack, its character bank's tab picture (Camelot's BankFrame.xml,
-- iconTexture1; the second is the one the game falls back to) and a small pouch for Your bags
-- before you have a bank bag
UI.BLIZZARD_BAG = "Interface\\Buttons\\Button-Backpack-Up"
UI.BLIZZARD_POUCH = "Interface\\Icons\\INV_Misc_Bag_09"
local BLIZZARD_BANK = { "Interface\\Icons\\INV_SideTab_Bank_c60", "Interface\\Icons\\ACHIEVEMENT_GUILDPERK_MOBILEBANKING" }

UI.BUDDY_ICONS = {
    { key = "bag", name = "Bag Buddy", field = "iconBag" },
    { key = "bank", name = "Bank Buddy", field = "iconBank" },
}

UI.ICON_STYLES = {
    { id = "own", name = "Bag Buddy", about = "Our own backpack and chest." },
    { id = "blizzard", name = "Blizzard", about = "The game's own backpack and bank chest." },
    { id = "bags", name = "Your bags", about = "A bag of yours for each: click one below." },
}

-- the game's picture for the one (a file the client lacks gives way to the next)
function UI.BlizzardIcon(key)
    if key ~= "bank" then return UI.BLIZZARD_BAG end
    for i, icon in ipairs(BLIZZARD_BANK) do
        if i == #BLIZZARD_BANK or not GetFileIDFromPath or GetFileIDFromPath(icon) then return icon end
    end
end

-- what Your bags wears for the one until a bag is picked (and when there is none to pick)
function UI.BagFallback(key)
    if key == "bank" then return UI.BLIZZARD_POUCH end
    return UI.BLIZZARD_BAG
end

-- Which picture one of them wears. key: "bag" or "bank"; style: "own", "blizzard" or "bags"; pick: what
-- Your bags keeps for that one. surface "bar": the launcher on the bag bar (our own: a close-up that
-- fills the slot); else the window's portrait (our own: the whole picture)
function UI.IconOf(key, style, pick, surface)
    local bar = surface == "bar"
    if style == "blizzard" then return UI.BlizzardIcon(key) end
    if style == "bags" then return pick or UI.BagFallback(key) end
    if key == "bank" then return bar and UI.BANK_BAR_ICON or UI.BANK_ICON end
    return bar and UI.BAG_BAR_ICON or UI.PORTRAIT
end

-- the picture it wears now, from what db keeps
function UI.BuddyIcon(key, surface)
    local db = ns.db or {}
    local pick = db.iconBag
    if key == "bank" then pick = db.iconBank end
    return UI.IconOf(key, db.iconStyle or "own", pick, surface)
end

-- the pictures of the bags in your bag slots as they are now (the backpack has no picture of its own)
local function CarriedIcons()
    local icons = {}
    for _, bag in ipairs(ns.CarriedBags()) do
        if bag > 0 then
            local ok, icon = pcall(function()
                return GetInventoryItemTexture("player", C_Container.ContainerIDToInventoryID(bag))
            end)
            if ok and icon then table.insert(icons, icon) end
        end
    end
    return icons
end

-- The pictures Your bags offers for one of them, each once: the bags in your bag slots for Bag Buddy,
-- your extra bank bags as the bank last showed them for Bank Buddy; the game's backpack / pouch when
-- there is none. The first is what it starts with.
function UI.BagChoices(key)
    local list, seen = {}, {}
    local function Add(icon, label)
        if icon and not seen[icon] then
            seen[icon] = true
            table.insert(list, { icon = icon, label = label })
        end
    end
    if key == "bank" then
        local shape = ns.db and ns.db.bankTabs and ns.CharKey and ns.db.bankTabs[ns.CharKey()]
        -- (the first tab is the bank itself)
        for i, tab in ipairs(shape and shape.tabs or {}) do
            if i > 1 then Add(tab.icon, "One of your bank bags") end
        end
    else
        for _, icon in ipairs(CarriedIcons()) do Add(icon, "One of your bags") end
    end
    if #list == 0 then
        local none = "The game's backpack: there is no bag in your bag slots yet"
        if key == "bank" then none = "The game's pouch: you have no bank bag yet" end
        Add(UI.BagFallback(key), none)
    end
    return list
end

-- the window: the game's inset under the title, the three cards, then the two columns of bags
local TILE, TILE_GAP, PER_ROW = 36, 6, 4
local COLUMN = PER_ROW * TILE + (PER_ROW - 1) * TILE_GAP
local WIDTH, COLUMN_GAP, BODY_TOP, FOOTER = 396, 12, 62, 40
-- (inside the inset: 8 px from the window's left, 6 from its right)
local PAD = (WIDTH - 8 - 6 - (2 * COLUMN + COLUMN_GAP)) / 2
local CARD_GAP, CARD_H, CARD_ICON = 6, 74, 34
local CARD_W = (2 * COLUMN + COLUMN_GAP - 2 * CARD_GAP) / 3
local CARDS_Y = 10
local HINT_Y = CARDS_Y + CARD_H + 8
local HEAD_Y = HINT_Y + 28
local TILES_Y = HEAD_Y + 22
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

-- a slot's dark background, with the lit frame over it when `lit`
local function SlotBack(b, lit)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints()
    if not ns.SetAtlas(b.bg, "bags-item-slot64") then b.bg:SetColorTexture(0, 0, 0, 0.5) end
    if not lit then return end
    b.check = b:CreateTexture(nil, "OVERLAY")
    b.check:SetAllPoints()
    b.check:SetTexture("Interface\\Buttons\\CheckButtonHilight")
    b.check:SetBlendMode("ADD")
    b.check:Hide()
end

local function BuildBuddyPicker()
    local f = UI.Window("BagBuddyIcons", "Bag Buddy icons", WIDTH, 300)
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f.pending = {}
    f.cards = {}
    local ok, body = pcall(CreateFrame, "Frame", nil, f, "InsetFrameTemplate")
    if not ok or not body then body = CreateFrame("Frame", nil, f) end
    body:SetPoint("TOPLEFT", 8, -BODY_TOP)
    body:SetPoint("BOTTOMRIGHT", -6, FOOTER)
    f.body = body
    -- the three styles, each showing its pair; the one picked is lit
    for i, style in ipairs(UI.ICON_STYLES) do
        local card = CreateFrame("Button", nil, body)
        card:SetSize(CARD_W, CARD_H)
        card:SetPoint("TOPLEFT", body, "TOPLEFT", PAD + (i - 1) * (CARD_W + CARD_GAP), -CARDS_Y)
        card.back = card:CreateTexture(nil, "BACKGROUND")
        card.back:SetAllPoints()
        card.back:SetColorTexture(0, 0, 0, 0.3)
        card.glow = card:CreateTexture(nil, "ARTWORK")
        card.glow:SetAllPoints()
        card.glow:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
        card.glow:SetBlendMode("ADD")
        card.glow:Hide()
        for k, t in ipairs(UI.BUDDY_ICONS) do
            local slot = CreateFrame("Frame", nil, card)
            slot:SetSize(CARD_ICON, CARD_ICON)
            slot:SetPoint("TOP", card, "TOP", (k == 1 and -1 or 1) * (CARD_ICON / 2 + 3), -8)
            slot.icon = slot:CreateTexture(nil, "ARTWORK")
            slot.icon:SetAllPoints()
            SlotBack(slot)
            card[t.key] = slot
        end
        card.name = UI.Text(card, "GameFontNormal")
        card.name:SetPoint("BOTTOM", card, "BOTTOM", 0, 8)
        card.name:SetJustifyH("CENTER")
        card.name:SetText(style.name)
        card:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
        card:SetScript("OnClick", function()
            f.pending.style = style.id
            f:Paint()
        end)
        card.id = style.id
        f.cards[i] = card
    end
    f.hint = UI.Text(body, "GameFontHighlightSmall")
    f.hint:SetPoint("TOPLEFT", body, "TOPLEFT", PAD, -HINT_Y)
    f.hint:SetPoint("RIGHT", body, "RIGHT", -PAD, 0)
    f.hint:SetJustifyH("CENTER")
    -- Your bags: one column each, the bags of yours to pick from (again at every opening: they change)
    f.heads = {}
    for i, t in ipairs(UI.BUDDY_ICONS) do
        local head = UI.Text(body, "GameFontNormal")
        head:SetPoint("TOPLEFT", body, "TOPLEFT", PAD + (i - 1) * (COLUMN + COLUMN_GAP), -HEAD_Y)
        head:SetText(t.name)
        f.heads[t.key] = head
    end
    f.tilePool = UI.Pool(function()
        local b = CreateFrame("Button", nil, body)
        b:SetSize(TILE, TILE)
        b.icon = b:CreateTexture(nil, "ARTWORK")
        b.icon:SetAllPoints()
        SlotBack(b, true)
        b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
        b:SetScript("OnClick", function(self)
            f.pending[self.column] = self.pick
            f.pending.style = "bags"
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
        local n, rows = 0, 1
        for column, t in ipairs(UI.BUDDY_ICONS) do
            local choices = UI.BagChoices(t.key)
            -- what is kept stays if it is still one of them, else the first
            local kept = false
            for _, choice in ipairs(choices) do
                if choice.icon == self.pending[t.key] then kept = true end
            end
            if not kept then self.pending[t.key] = choices[1].icon end
            for k, choice in ipairs(choices) do
                n = n + 1
                local b = self.tilePool:Get(n)
                local col, row = (k - 1) % PER_ROW, math.floor((k - 1) / PER_ROW)
                b:ClearAllPoints()
                b:SetPoint("TOPLEFT", self.body, "TOPLEFT", PAD + (column - 1) * (COLUMN + COLUMN_GAP) + col * (TILE + TILE_GAP),
                    -(TILES_Y + row * (TILE + TILE_GAP)))
                b.icon:SetTexture(choice.icon)
                b.pick, b.label, b.column = choice.icon, choice.label, t.key
                b:Show()
                table.insert(self.tiles, b)
                rows = math.max(rows, row + 1)
            end
        end
        self.tilePool:HideFrom(n + 1)
        self:SetHeight(BODY_TOP + TILES_Y + rows * (TILE + TILE_GAP) - TILE_GAP + 12 + FOOTER)
    end
    -- the bottom: Cancel / Okay
    local okay = UI.Button(f, _G.OKAY or "Okay", 90, 22)
    f.okay = okay
    okay:SetPoint("BOTTOMRIGHT", -16, 14)
    okay:SetScript("OnClick", function()
        local db, pending = ns.db, f.pending
        db.iconStyle = pending.style ~= "own" and pending.style or nil
        -- (the picks are only kept while they are what is worn)
        if pending.style == "bags" then db.iconBag, db.iconBank = pending.bag, pending.bank end
        f:Hide()
        ns.Fire("icons")
    end)
    local cancel = UI.Button(f, _G.CANCEL or "Cancel", 90, 22)
    f.cancel = cancel
    cancel:SetPoint("RIGHT", okay, "LEFT", -6, 0)
    cancel:SetScript("OnClick", function() f:Hide() end)
    function f:Paint()
        local pending = self.pending
        for _, card in ipairs(self.cards) do
            for _, t in ipairs(UI.BUDDY_ICONS) do
                card[t.key].icon:SetTexture(UI.IconOf(t.key, card.id, pending[t.key], "bar"))
            end
            card.glow:SetShown(card.id == pending.style)
        end
        for _, style in ipairs(UI.ICON_STYLES) do
            if style.id == pending.style then self.hint:SetText(style.about) end
        end
        -- (the columns count only while Your bags is the style; a click on a bag makes it so)
        local active = pending.style == "bags"
        for _, b in ipairs(self.tiles) do
            b.check:SetShown(active and pending[b.column] == b.pick)
            b:SetAlpha(active and 1 or 0.6)
        end
        for _, head in pairs(self.heads) do head:SetAlpha(active and 1 or 0.6) end
    end
    f:Hide()
    return f
end

-- anchor: the window it was opened from
function ns.OpenIconPicker(anchor)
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
    local db = ns.db
    local style = db.iconStyle
    f.pending = { style = (style == "blizzard" or style == "bags") and style or "own", bag = db.iconBag, bank = db.iconBank }
    f:Fill()
    Beside(f, anchor)
    f:Show()
    f:Paint()
end
