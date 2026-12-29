--[[
Bag Buddy - the Developer Options' windows (Debug.lua holds what they show).

"Debug export": after an export, where it is and whether it is on disk yet (the game writes it when
you reload or log out: Reload asks the game for one, Cancel only closes this window and keeps the
export), and the three prompts to copy for whoever checks it.

"List calculations": a reader like an editor. Left, a tree of the calculations and data sources;
above it Locate (the open tab's entry shown in the tree: its folders opened, no other closed) and
Compact folders (a folder holding only one folder shares its row, "a/b/c"; on at first). Right, a tab
per entry you open: its input, its decision (the rule and the code that applies it) and its result,
worked out when the tab is first shown (Refresh works it out again); a data source it reads opens in
a tab of its own. Nothing runs while the window is shut.
]]

local ADDON, ns = ...
local UI = ns.UI

local function Height(fs, least)
    return math.max(least or 12, math.ceil(tonumber((fs:GetStringHeight())) or 12))
end

-- (owner, 0.1.385: the export opened under the settings, now the game's options panel, of the same strata)
-- in front of the window it was opened from: the click there has just raised that one; also when it was
-- open already, behind it
local function Front(f)
    f:Show()
    if f.Raise then f:Raise() end
end

---------------------------------------------------------------------------
-- The export window
---------------------------------------------------------------------------

local exportWindow
local PROMPT_H = 104

local function BuildExport()
    local f = UI.Window("BagBuddyDebugExport", "Bag Buddy - Debug export", 560, 640)
    UI.Page(f, {})
    f.toolbar.text = UI.Text(f.toolbar, "GameFontHighlight")
    f.toolbar.text:SetPoint("LEFT", 6, 0)
    f.toolbar.text:SetText("Your data and Bag Buddy's calculations, to check")
    local width = f.listWidth

    local head = CreateFrame("Frame", nil, f.content)
    head.state = UI.Text(head, "GameFontHighlight")
    head.state:SetPoint("TOPLEFT", 4, -8)
    head.state:SetWidth(width - 8)
    head.state:SetWordWrap(true)
    head.fileLabel = UI.Text(head, "GameFontNormalSmall")
    head.fileLabel:SetText("File")
    head.file = UI.CopyBox(head, width - 56, "")
    head.key = UI.Text(head, "GameFontDisableSmall")
    head.counts = UI.Text(head, "GameFontHighlightSmall")
    head.counts:SetWidth(width - 8)
    head.counts:SetWordWrap(true)

    -- each prompt: its title (gold, wrapped: "Check the calculations and fix the bugs" whole), the gold
    -- line, a short white line saying what it is for, the text to copy
    local blocks = { head }
    f.prompts = {}
    for i = 1, 3 do
        local block = CreateFrame("Frame", nil, f.content)
        block.title = UI.Text(block, "GameFontNormal")
        block.title:SetPoint("TOPLEFT", 4, -10)
        block.title:SetWidth(width - 8)
        block.title:SetWordWrap(true)
        block.line = UI.Divider(block)
        block.about = UI.Text(block, "GameFontHighlight")
        block.about:SetWidth(width - 8)
        block.about:SetWordWrap(true)
        block.box = UI.CopyText(block, width - 8, PROMPT_H)
        table.insert(blocks, block)
        f.prompts[i] = block
    end

    -- the footer: Reload (the game writes the export to disk) and Cancel (only closes this window)
    f.reload = UI.Button(f.footer, _G.RELOADUI or "Reload", 120, 22)
    f.reload:SetPoint("RIGHT", 0, 0)
    f.reload:SetScript("OnClick", function() ReloadUI() end)
    f.cancel = UI.Button(f.footer, _G.CANCEL or "Cancel", 120, 22)
    f.cancel:SetScript("OnClick", function() f:Hide() end)

    function f:Fill(dump, state)
        local pending = state == "pending"
        local lines = {}
        if pending then
            table.insert(lines, "Prepared at " .. tostring(dump.made) .. ". It is not on disk yet: the game writes it when you "
                .. "reload or log out. Reload does it now; Cancel keeps it for later.")
        else
            table.insert(lines, "Made " .. tostring(dump.made) .. ", and on disk: read back from the file at this login.")
        end
        if dump.usedCurrentData then
            local gaps = {}
            for _, g in ipairs(dump.gaps or {}) do table.insert(gaps, g.what) end
            table.insert(lines, "|cffffd100Exported with the data as it was:|r " .. table.concat(gaps, " "))
        end
        head.state:SetText(table.concat(lines, "\n\n"))
        local y = 8 + Height(head.state) + 12
        head.fileLabel:ClearAllPoints()
        head.fileLabel:SetPoint("TOPLEFT", 4, -(y + 5))
        head.file:ClearAllPoints()
        head.file:SetPoint("TOPLEFT", 46, -y)
        head.file.url = dump.file or ns.DEBUG_FILE
        head.file:SetText(head.file.url)
        head.file:SetCursorPosition(0)
        y = y + 26
        head.key:ClearAllPoints()
        head.key:SetPoint("TOPLEFT", 46, -y)
        head.key:SetText("Under " .. tostring(dump.key or ns.DEBUG_KEY) .. ", next to the rest of Bag Buddy's saved data. Nothing leaves your computer.")
        y = y + 18
        local items, calcs, sources = 0, 0, 0
        for _ in pairs(dump.items or {}) do items = items + 1 end
        for _ in pairs(dump.calculations or {}) do calcs = calcs + 1 end
        for _ in pairs(dump.sources or {}) do sources = sources + 1 end
        local missing = {}
        for _, n in ipairs(dump.coverage and dump.coverage.notExported or {}) do table.insert(missing, n.what) end
        local text = string.format("%d items, %d calculations, %d data sources. Size in the file: %s.", items, calcs,
            sources, ns.DebugSizeText(dump.size))
        if #(dump.errors or {}) > 0 then
            text = text .. " |cffff4040Could not export: " .. table.concat(dump.errors, "; ") .. "|r"
        end
        if #missing > 0 then text = text .. "\n|cff808080Not in it: " .. table.concat(missing, ", ") .. ".|r" end
        head.counts:ClearAllPoints()
        head.counts:SetPoint("TOPLEFT", 4, -y)
        head.counts:SetText(text)
        y = y + Height(head.counts) + 8
        head.height = y
        head:SetHeight(y)

        for i, p in ipairs(ns.DebugPrompts(dump)) do
            local block = self.prompts[i]
            block.key = p.key
            block.title:SetText(p.title)
            local top = 10 + Height(block.title, 14)
            block.line:ClearAllPoints()
            block.line:SetPoint("TOPLEFT", 0, -(top + 3))
            block.line:SetPoint("TOPRIGHT", 0, -(top + 3))
            block.about:SetText(p.about)
            block.about:ClearAllPoints()
            block.about:SetPoint("TOPLEFT", 4, -(top + 10))
            top = top + 10 + Height(block.about, 14) + 6
            block.box:ClearAllPoints()
            block.box:SetPoint("TOPLEFT", 4, -top)
            block.box:SetCopyText(p.text)
            block.height = top + PROMPT_H + 6
            block:SetHeight(block.height)
        end
        UI.Stack(self.content, blocks)

        self.reload:SetShown(pending)
        self.cancel:ClearAllPoints()
        if pending then
            self.cancel:SetPoint("RIGHT", self.reload, "LEFT", -8, 0)
            self.cancel:SetText(_G.CANCEL or "Cancel")
        else
            self.cancel:SetPoint("RIGHT", 0, 0)
            self.cancel:SetText(_G.CLOSE or "Close")
        end
        self.status:SetText("")
    end
    -- (made shown: hidden now, so that opening it shows and raises it, the first time too)
    f:Hide()
    return f
end

function ns.ShowDebugExport()
    local dump, state = ns.DebugLast()
    if not dump then
        ns.Print("no debug export yet: Settings > Developer Options > Debug export.")
        return
    end
    if not exportWindow then
        local ok, result = pcall(BuildExport)
        if not ok then
            ns.Print("could not build the export window: " .. tostring(result))
            return
        end
        exportWindow = result
    end
    exportWindow:Fill(dump, state)
    Front(exportWindow)
end

---------------------------------------------------------------------------
-- List calculations
---------------------------------------------------------------------------

local calcWindow
local WIDTH, HEIGHT = 940, 600
local TREE_W, TREE_ROW, ROW_H, INFO_H = 260, 18, 18, 200
local MAX_COLUMNS = 8

local function Arrow(tex, open)
    if not ns.SetAtlas(tex, open and "Options_ListExpand_Right_Expanded" or "Options_ListExpand_Right") then
        tex:SetTexture(open and "Interface\\Buttons\\UI-MinusButton-Up" or "Interface\\Buttons\\UI-PlusButton-Up")
    end
end

local function Inset(parent)
    local ok, frame = pcall(CreateFrame, "Frame", nil, parent, "InsetFrameTemplate")
    if not ok or not frame then frame = CreateFrame("Frame", nil, parent) end
    return frame
end

-- a value as the window shows it
local function Cell(value, kind)
    if value == nil or value == "" then return "" end
    if kind == "money" and type(value) == "number" then return ns.Money(value) end
    if type(value) == "boolean" then return value and "yes" or "no" end
    if type(value) == "table" then
        local n = 0
        for _ in pairs(value) do n = n + 1 end
        return n .. (n == 1 and " entry" or " entries")
    end
    return tostring(value)
end

local function ItemText(itemID)
    local name, _, quality = C_Item.GetItemInfo(itemID)
    local icon = C_Item.GetItemInfoInstant and select(5, C_Item.GetItemInfoInstant(itemID))
    return name and UI.ItemName(itemID, quality, name) or ("item " .. tostring(itemID)), icon
end

local function BuildCalc()
    local f = UI.Window("BagBuddyCalculations", "Bag Buddy - Calculations", WIDTH, HEIGHT)
    local catalog = ns.DebugCatalog()
    local state = { expanded = ns.CalcFolders(catalog), compact = true, tabs = {}, active = nil }
    f.state = state
    local Render, RenderTree, UpdateRows

    -- over the tree: Locate and Compact folders
    local locate = UI.Button(f, "Locate", 90, 22)
    locate:SetPoint("TOPLEFT", 64, -32)
    UI.Tooltip(locate, { "Locate", "Shows the open tab's entry in the tree: its folders open, the others stay as they are." })
    local compact = UI.Checkbox(f)
    compact:SetPoint("LEFT", locate, "RIGHT", 10, 0)
    compact:SetChecked(true)
    local compactLabel = UI.Text(f, "GameFontHighlightSmall")
    compactLabel:SetPoint("LEFT", compact, "RIGHT", 2, 0)
    compactLabel:SetText("Compact folders")
    UI.Tooltip(compact, { "Compact folders", "A folder holding only one folder shares its row: a/b/c." })
    f.locate, f.compact = locate, compact

    -- the tree
    local left = Inset(f)
    left:SetPoint("TOPLEFT", 8, -62)
    left:SetPoint("BOTTOMLEFT", 8, 8)
    left:SetWidth(TREE_W)
    local tree = UI.Scroll(left, TREE_W - 30)
    tree:SetPoint("TOPLEFT", 4, -4)
    tree:SetPoint("BOTTOMRIGHT", -22, 4)
    f.tree = tree
    local treeRows = UI.Pool(function()
        local row = UI.Row(tree.content, TREE_ROW)
        row.arrow = row:CreateTexture(nil, "ARTWORK")
        row.arrow:SetSize(12, 12)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(14, 14)
        row.label = UI.Text(row, "GameFontHighlightSmall")
        row.label:SetPoint("RIGHT", -2, 0)
        row:SetScript("OnClick", function(self)
            if self.node.folder then
                state.expanded[self.node.key] = not self.node.open or nil
                RenderTree()
            else
                f:OpenTab(self.node.id)
            end
        end)
        UI.Tooltip(row, function(tip, self)
            local node = self.node
            if not node or node.folder then
                tip:SetText(node and node.label or "")
                return
            end
            tip:SetText(node.entry.title)
            tip:AddLine(node.entry.about, 1, 1, 1, true)
            tip:AddLine(node.entry.code, 0.6, 0.6, 0.6, true)
        end)
        return row
    end)
    local treeList = {}

    function RenderTree()
        treeList = ns.CalcTree(catalog, state.expanded, state.compact)
        local activeID = state.tabs[state.active] and state.tabs[state.active].id
        local frames = {}
        for i, node in ipairs(treeList) do
            local row = treeRows:Get(i)
            row.node = node
            local x = 4 + node.depth * 12
            row.arrow:ClearAllPoints()
            row.arrow:SetPoint("LEFT", x, 0)
            row.icon:ClearAllPoints()
            row.label:ClearAllPoints()
            row.label:SetPoint("RIGHT", -2, 0)
            if node.folder then
                Arrow(row.arrow, node.open)
                row.arrow:Show()
                row.icon:Hide()
                row.label:SetPoint("LEFT", row.arrow, "RIGHT", 4, 0)
                row.label:SetFontObject("GameFontNormalSmall")
            else
                row.arrow:Hide()
                row.icon:SetTexture(node.entry.icon)
                row.icon:SetPoint("LEFT", x + 14, 0)
                row.icon:Show()
                row.label:SetPoint("LEFT", row.icon, "RIGHT", 4, 0)
                row.label:SetFontObject("GameFontHighlightSmall")
            end
            row.label:SetText(node.label)
            row.selected:SetShown(node.id ~= nil and node.id == activeID)
            table.insert(frames, row)
        end
        treeRows:HideFrom(#treeList + 1)
        UI.Stack(tree.content, frames)
    end

    compact:SetScript("OnClick", function(self)
        state.compact = self:GetChecked() and true or false
        RenderTree()
    end)
    locate:SetScript("OnClick", function()
        local tab = state.tabs[state.active]
        if not tab then return end
        local index = ns.CalcReveal(catalog, tab.id, state.expanded, state.compact)
        RenderTree()
        if index then
            local view = tonumber((tree:GetHeight())) or 300
            local range = math.max(0, #treeList * TREE_ROW - view)
            tree:SetVerticalScroll(math.max(0, math.min(range, (index - 1) * TREE_ROW - view / 2)))
        end
    end)

    -- the right side: the tabs, the entry's input and decision, its result
    local rightX = 8 + TREE_W + 8
    local strip = CreateFrame("Frame", nil, f)
    strip:SetPoint("TOPLEFT", rightX, -34)
    strip:SetPoint("TOPRIGHT", -100, -34)
    strip:SetHeight(24)
    local refresh = UI.Button(f, "Refresh", 84, 22)
    refresh:SetPoint("TOPRIGHT", -10, -34)
    UI.Tooltip(refresh, { "Refresh", "Works the open tab out again from the game as it is now." })
    f.refresh = refresh
    local tabButtons = UI.Pool(function()
        local b = CreateFrame("Button", nil, strip)
        b:SetHeight(24)
        b.back = b:CreateTexture(nil, "BACKGROUND")
        b.back:SetAllPoints()
        b.line = b:CreateTexture(nil, "ARTWORK")
        b.line:SetPoint("TOPLEFT")
        b.line:SetPoint("TOPRIGHT")
        b.line:SetHeight(2)
        b.line:SetColorTexture(UI.GOLD[1], UI.GOLD[2], UI.GOLD[3], 1)
        b.icon = b:CreateTexture(nil, "ARTWORK")
        b.icon:SetSize(14, 14)
        b.icon:SetPoint("LEFT", 6, 0)
        b.text = UI.Text(b, "GameFontHighlightSmall")
        b.text:SetPoint("LEFT", b.icon, "RIGHT", 4, 0)
        b.text:SetPoint("RIGHT", -20, 0)
        b.close = CreateFrame("Button", nil, b)
        b.close:SetSize(14, 14)
        b.close:SetPoint("RIGHT", -4, 0)
        local x = b.close:CreateTexture(nil, "ARTWORK")
        x:SetAllPoints()
        if not ns.SetAtlas(x, "uitools-icon-close") then x:SetTexture("Interface\\Buttons\\UI-StopButton") end
        b.close:SetScript("OnClick", function() f:CloseTab(b.index) end)
        b:SetScript("OnClick", function(self) f:ShowTab(self.index) end)
        UI.Tooltip(b, function(tip, self)
            local def = ns.DebugEntry(state.tabs[self.index] and state.tabs[self.index].id)
            tip:SetText(def and def.title or "")
            if def then tip:AddLine(def.code, 0.6, 0.6, 0.6, true) end
        end)
        return b
    end)

    local info = Inset(f)
    info:SetPoint("TOPLEFT", rightX, -62)
    info:SetPoint("TOPRIGHT", -6, -62)
    info:SetHeight(INFO_H)
    local infoW = WIDTH - rightX - 6
    info.icon = info:CreateTexture(nil, "ARTWORK")
    info.icon:SetSize(30, 30)
    info.icon:SetPoint("TOPLEFT", 10, -8)
    info.title = UI.Text(info, "GameFontNormalLarge")
    info.title:SetPoint("TOPLEFT", info.icon, "TOPRIGHT", 8, -1)
    info.kind = UI.Text(info, "GameFontDisableSmall")
    info.kind:SetPoint("LEFT", info.title, "RIGHT", 8, 0)
    info.code = UI.Text(info, "GameFontDisableSmall")
    info.code:SetPoint("TOPLEFT", info.title, "BOTTOMLEFT", 0, -3)
    info.code:SetWidth(infoW - 60)
    local half = math.floor((infoW - 30) / 2)
    info.inputHead = UI.Text(info, "GameFontNormalSmall")
    info.inputHead:SetPoint("TOPLEFT", 10, -48)
    info.input = UI.Text(info, "GameFontHighlightSmall")
    info.input:SetPoint("TOPLEFT", info.inputHead, "BOTTOMLEFT", 0, -4)
    info.input:SetWidth(half)
    info.input:SetWordWrap(true)
    info.input:SetJustifyV("TOP")
    info.input:SetHeight(INFO_H - 70)
    info.decisionHead = UI.Text(info, "GameFontNormalSmall")
    info.decisionHead:SetPoint("TOPLEFT", 20 + half, -48)
    info.decision = UI.Text(info, "GameFontHighlightSmall")
    info.decision:SetPoint("TOPLEFT", info.decisionHead, "BOTTOMLEFT", 0, -4)
    info.decision:SetWidth(half)
    info.decision:SetWordWrap(true)
    info.decision:SetJustifyV("TOP")
    info.readsHead = UI.Text(info, "GameFontNormalSmall")
    info.readsHead:SetText("Reads")
    info.empty = UI.Text(info, "GameFontDisable")
    info.empty:SetPoint("CENTER")
    info.empty:SetText("Open a calculation or a data source on the left.")
    f.info = info
    local links = UI.Pool(function()
        local b = CreateFrame("Button", nil, info)
        b:SetHeight(16)
        b.text = UI.Text(b, "GameFontHighlightSmall")
        b.text:SetPoint("LEFT")
        b.text:SetTextColor(0.4, 0.75, 1)
        b:SetScript("OnClick", function(self) f:OpenTab(self.id) end)
        b:SetScript("OnEnter", function(self) self.text:SetTextColor(1, 1, 1) end)
        b:SetScript("OnLeave", function(self) self.text:SetTextColor(0.4, 0.75, 1) end)
        return b
    end)

    local result = Inset(f)
    result:SetPoint("TOPLEFT", rightX, -62 - INFO_H - 6)
    result:SetPoint("BOTTOMRIGHT", -6, 8)
    result.head = UI.Text(result, "GameFontNormalSmall")
    result.head:SetPoint("TOPLEFT", 10, -8)
    result.count = UI.Text(result, "GameFontDisableSmall")
    result.count:SetPoint("LEFT", result.head, "RIGHT", 6, 0)
    local listW = infoW - 34
    local columns = CreateFrame("Frame", nil, result)
    columns:SetPoint("TOPLEFT", 8, -24)
    columns:SetSize(listW, 18)
    local line = UI.Divider(columns)
    line:SetPoint("BOTTOMLEFT")
    line:SetPoint("BOTTOMRIGHT")
    columns.titles = {}
    for i = 1, MAX_COLUMNS do
        columns.titles[i] = UI.Text(columns, "GameFontNormalSmall")
    end
    local list = UI.Scroll(result, listW)
    list:SetPoint("TOPLEFT", 8, -46)
    list:SetPoint("BOTTOMRIGHT", -22, 6)
    result.empty = UI.Text(result, "GameFontDisable")
    result.empty:SetPoint("CENTER", list, "CENTER")
    f.list = list
    local shown = { rows = {}, columns = {} }
    local cellX = {}

    local rowPool = UI.Pool(function()
        local row = UI.Row(list.content, ROW_H)
        row.cells = {}
        for i = 1, MAX_COLUMNS do
            row.cells[i] = UI.Text(row, "GameFontHighlightSmall")
        end
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(14, 14)
        UI.Tooltip(row, function(tip, self)
            local data = shown.rows[self.index]
            if not data then return end
            local itemDone = false
            for _, col in ipairs(shown.columns) do
                if col.kind == "item" and type(data[col.key]) == "number" and tip.SetItemByID then
                    tip:SetItemByID(data[col.key])
                    tip:AddLine(" ")
                    itemDone = true
                    break
                end
            end
            if not itemDone then tip:SetText(Cell(data[shown.columns[1] and shown.columns[1].key], shown.columns[1] and shown.columns[1].kind)) end
            for _, col in ipairs(shown.columns) do
                if col.kind ~= "item" then
                    local text = Cell(data[col.key], col.kind)
                    if text ~= "" then tip:AddLine("|cffffd100" .. col.label .. ":|r " .. text, 1, 1, 1, true) end
                end
            end
        end)
        return row
    end)

    -- only the rows in sight are drawn (a list can hold thousands)
    function UpdateRows()
        local rows = shown.rows
        list.content:SetHeight(math.max(1, #rows * ROW_H))
        local offset = tonumber((list:GetVerticalScroll())) or 0
        local first = math.floor(offset / ROW_H) + 1
        local count = math.ceil((tonumber((list:GetHeight())) or 300) / ROW_H) + 1
        for i = 1, count do
            local index = first + i - 1
            local row = rowPool:Get(i)
            local data = rows[index]
            if data then
                row.index = index
                row:ClearAllPoints()
                row:SetPoint("TOPLEFT", list.content, "TOPLEFT", 0, -(index - 1) * ROW_H)
                row:SetPoint("TOPRIGHT", list.content, "TOPRIGHT", 0, -(index - 1) * ROW_H)
                row.icon:Hide()
                for c = 1, MAX_COLUMNS do
                    local col, fs = shown.columns[c], row.cells[c]
                    fs:ClearAllPoints()
                    if col then
                        local x, w = cellX[c][1], cellX[c][2]
                        local value = data[col.key]
                        if col.kind == "item" and type(value) == "number" then
                            local text, icon = ItemText(value)
                            row.icon:SetTexture(icon)
                            row.icon:ClearAllPoints()
                            row.icon:SetPoint("LEFT", x, 0)
                            row.icon:Show()
                            fs:SetPoint("LEFT", x + 18, 0)
                            fs:SetWidth(math.max(10, w - 22))
                            fs:SetText(text)
                        else
                            fs:SetPoint("LEFT", x, 0)
                            fs:SetWidth(math.max(10, w - 6))
                            fs:SetText(Cell(value, col.kind))
                        end
                        fs:Show()
                    else
                        fs:Hide()
                    end
                end
                row:Show()
            else
                row:Hide()
            end
        end
        rowPool:HideFrom(count + 1)
    end
    list:HookScript("OnVerticalScroll", function() UpdateRows() end)
    list:EnableMouseWheel(true)
    list:SetScript("OnMouseWheel", function(self, delta)
        local range = math.max(0, #shown.rows * ROW_H - (tonumber((self:GetHeight())) or 0))
        local offset = (tonumber((self:GetVerticalScroll())) or 0) - delta * ROW_H * 3
        self:SetVerticalScroll(math.max(0, math.min(range, offset)))
    end)

    local function Columns(cols)
        local total = 0
        for i = 1, math.min(#cols, MAX_COLUMNS) do total = total + (cols[i].width or 1) end
        local x = 4
        for i = 1, MAX_COLUMNS do
            local col, title = cols[i], columns.titles[i]
            title:ClearAllPoints()
            if col then
                local w = math.floor((listW - 8) * (col.width or 1) / math.max(total, 1))
                cellX[i] = { x, w }
                title:SetPoint("BOTTOMLEFT", columns, "BOTTOMLEFT", x, 4)
                title:SetWidth(math.max(10, w - 6))
                title:SetText(col.label)
                title:Show()
                x = x + w
            else
                title:Hide()
            end
        end
    end

    local function Lines(summary)
        local out = {}
        for _, pair in ipairs(summary or {}) do
            table.insert(out, "|cffa0a0a0" .. tostring(pair[1]) .. ":|r " .. Cell(pair[2], pair[3]))
        end
        return out
    end

    function Render()
        local tab = state.tabs[state.active]
        -- the tabs
        local stripW = WIDTH - rightX - 100
        local tabW = math.min(180, math.floor(stripW / math.max(1, #state.tabs)))
        for i, t in ipairs(state.tabs) do
            local b = tabButtons:Get(i)
            local def = ns.DebugEntry(t.id)
            b.index = i
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", strip, "TOPLEFT", (i - 1) * tabW, 0)
            b:SetWidth(tabW - 2)
            b.icon:SetTexture(def and def.icon)
            b.text:SetText(def and def.title or t.id)
            local on = i == state.active
            b.back:SetColorTexture(on and 0.22 or 0.08, on and 0.22 or 0.08, on and 0.22 or 0.08, on and 1 or 0.9)
            b.line:SetShown(on)
            b.text:SetFontObject(on and "GameFontHighlightSmall" or "GameFontDisableSmall")
            b:Show()
        end
        tabButtons:HideFrom(#state.tabs + 1)
        refresh:SetEnabled(tab ~= nil)

        local parts = { info.icon, info.title, info.kind, info.code, info.inputHead, info.input, info.decisionHead,
            info.decision, info.readsHead, result.head, result.count }
        for _, p in ipairs(parts) do p:SetShown(tab ~= nil) end
        info.empty:SetShown(tab == nil)
        links:HideFrom(1)
        if not tab then
            shown.rows, shown.columns = {}, {}
            Columns({})
            result.empty:SetText("")
            UpdateRows()
            RenderTree()
            return
        end
        local def = ns.DebugEntry(tab.id)
        if not tab.result then tab.result = ns.DebugRun(tab.id) or { error = "not in the catalogue" } end
        local r = tab.result
        local source = def.kind == "source"
        info.icon:SetTexture(def.icon)
        info.title:SetText(def.title)
        info.kind:SetText(source and "Data source" or "Calculation")
        info.code:SetText(def.code)
        info.inputHead:SetText(source and "What it holds" or "Input")
        info.decisionHead:SetText(source and "How it is kept" or "Decision")
        local input = Lines(r.summary)
        if r.freshness then
            table.insert(input, 1, "|cffa0a0a0Fresh:|r " .. (r.freshness.when and (r.freshness.what .. ", " .. r.freshness.when
                .. (r.freshness.age and (" (" .. r.freshness.age .. " ago)") or "")) or (r.freshness.what .. ": never")))
        end
        if r.error then table.insert(input, 1, "|cffff4040Could not be worked out: " .. r.error .. "|r") end
        for _, note in ipairs(r.notes or {}) do table.insert(input, "|cffa0a0a0" .. note .. "|r") end
        info.input:SetText(table.concat(input, "\n"))
        info.decision:SetText(def.about)
        -- what it reads: each opens in a tab of its own
        local uses = def.uses or {}
        info.readsHead:ClearAllPoints()
        info.readsHead:SetShown(#uses > 0)
        if #uses > 0 then
            local top = 48 + 16 + math.min(Height(info.decision), INFO_H - 104) + 8
            info.readsHead:SetPoint("TOPLEFT", info.decisionHead, "TOPLEFT", 0, -(top - 48))
            local x, y = 0, top + 14
            for i, id in ipairs(uses) do
                local target = ns.DebugEntry(id)
                local b = links:Get(i)
                b.id = id
                b.text:SetText((target and target.title or id) .. (i < #uses and "," or ""))
                local w = (tonumber((b.text:GetStringWidth())) or 60) + 6
                if x > 0 and x + w > half then x, y = 0, y + 16 end
                b:ClearAllPoints()
                b:SetPoint("TOPLEFT", info, "TOPLEFT", 20 + half + x, -y)
                b:SetWidth(w)
                b:Show()
                x = x + w
            end
            links:HideFrom(#uses + 1)
        end

        result.head:SetText(source and "Contents" or "Result")
        shown.rows, shown.columns = r.rows or {}, r.columns or {}
        result.count:SetText(#shown.rows .. (#shown.rows == 1 and " row" or " rows"))
        Columns(shown.columns)
        result.empty:SetText(#shown.rows == 0 and (r.error and "" or "Nothing here now.") or "")
        list:SetVerticalScroll(0)
        UpdateRows()
        RenderTree()
    end

    function f:OpenTab(id)
        if not ns.DebugEntry(id) then return end
        for i, t in ipairs(state.tabs) do
            if t.id == id then return self:ShowTab(i) end
        end
        table.insert(state.tabs, { id = id })
        self:ShowTab(#state.tabs)
    end
    function f:ShowTab(i)
        state.active = state.tabs[i] and i or nil
        Render()
    end
    function f:CloseTab(i)
        if not state.tabs[i] then return end
        table.remove(state.tabs, i)
        if state.active and state.active >= i then state.active = math.max(1, state.active - 1) end
        if #state.tabs == 0 then state.active = nil end
        Render()
    end
    refresh:SetScript("OnClick", function()
        local tab = state.tabs[state.active]
        if tab then
            tab.result = nil
            Render()
        end
    end)

    -- (the game loads item names as they are asked for: the rows in sight again then, only while open)
    local pending = false
    f:SetScript("OnEvent", function()
        if pending then return end
        pending = true
        C_Timer.After(0.2, function()
            pending = false
            if f:IsShown() then UpdateRows() end
        end)
    end)
    f:HookScript("OnShow", function(self)
        pcall(self.RegisterEvent, self, "GET_ITEM_INFO_RECEIVED")
        -- (worked out again from the game as it is now)
        for _, t in ipairs(state.tabs) do t.result = nil end
        Render()
    end)
    f:HookScript("OnHide", function(self)
        pcall(self.UnregisterEvent, self, "GET_ITEM_INFO_RECEIVED")
    end)
    f.Render, f.RenderTree = Render, RenderTree
    -- (made shown: hidden now, so that opening it runs OnShow, the first time too)
    f:Hide()
    return f
end

function ns.OpenCalculations(id)
    if not calcWindow then
        local ok, result = pcall(BuildCalc)
        if not ok then
            ns.Print("could not build the calculations window: " .. tostring(result))
            return
        end
        calcWindow = result
    end
    Front(calcWindow)
    if id then calcWindow:OpenTab(id) end
    return calcWindow
end
