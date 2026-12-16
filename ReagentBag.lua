--[[
Bag Buddy - the combined bag's layout (owner): filled from the top left (or, owner 0.1.233, from the
bottom right like the game: db.bagStart = "game"), and under the other bags' rows, half a row apart
(docs/vision.md, the bag window): the reagent bag, and the key bag under it while the keyring button
on Bag Buddy's bag bar shows it (side by side when both fit in a row). Your bags' slots are on that
bar (owner, 0.1.367: always). The game's own window for the reagent bag (with its menu) is kept out
of sight. Only while Bag Buddy runs the bags.

The slots are the game's own item buttons (ContainerFrameItemButtonTemplate). They get their bag from
their parent's ID and their slot from their own (ContainerFrameItemButtonMixin:GetBagID), both set
through SetID, so using an item from them runs the game's code untainted. Never set button.bagID, and
never open or close a bag from here.
]]

local ADDON, ns = ...

local SIZE, SPACING, GAP, COLUMNS = 37, 5, 20, 10   -- GAP: about half a row (owner)
local BELOW = 6      -- room between the last row and the coin box (owner)
local BETWEEN = 10   -- between the reagent bag and the key bag

local combined, grid
-- the height ours adds to the combined bag right now: the game's slots are that much higher
local applied = 0
-- how far each of the game's slots was moved for the top left start (to undo it)
local moved = setmetatable({}, { __mode = "k" })
local laidStart
local holders = {}   -- by bag id: the frame (SetID(bag)) and its item buttons

local function ReagentBag()
    return (Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag) or 5
end

local function KeyBag()
    return (Enum and Enum.BagIndex and Enum.BagIndex.Keyring) or _G.KEYRING_CONTAINER or -2
end

local function Slots(bag)
    if bag == KeyBag() then
        -- (vision: under the reagent bag; owner, 0.1.367: shown and hidden by the bar's keyring
        -- button, hidden at first) only where the game has one
        if not ns.db.showKeyring then return 0 end
        if not (C_ActionBar and C_ActionBar.ShouldShowKeyring and C_ActionBar.ShouldShowKeyring()) then return 0 end
        local n = GetKeyRingSize and GetKeyRingSize()
        return tonumber(n) or C_Container.GetContainerNumSlots(bag) or 0
    end
    return C_Container.GetContainerNumSlots(bag) or 0
end

local function Height(slots)
    local rows = math.ceil(slots / COLUMNS)
    return rows * SIZE + (rows - 1) * SPACING
end

-- (pure) the parts under your bags' rows, from the top: the reagent bag, the key bag under it (side
-- by side when both fit in one row). Each: kind, top, height, cols, right (the key bag beside the
-- reagent bag sits at the right end); and the height of them all
function ns.BagSections(reagent, keys)
    local list, y = {}, 0
    local function Add(part)
        if #list > 0 and part.top == nil then y = y + BETWEEN end
        part.top = part.top or y
        table.insert(list, part)
        y = math.max(y, part.top + part.height)
    end
    local side = reagent > 0 and keys > 0 and reagent + keys <= COLUMNS - 1
    if reagent > 0 then
        Add({ kind = "reagent", height = Height(reagent), cols = side and reagent or COLUMNS })
    end
    if keys > 0 then
        Add({ kind = "keys", height = Height(keys), cols = side and keys or COLUMNS, right = side,
            top = side and 0 or nil })
    end
    return list, y
end

local function Sections()
    return ns.BagSections(Slots(ReagentBag()), Slots(KeyBag()))
end

-- how much higher the combined bag gets
function ns.ReagentHeight()
    local _, height = Sections()
    if height == 0 then return 0 end
    return height + GAP + BELOW
end

local function Holder(bag)
    local h = holders[bag]
    if h then return h end
    h = { frame = CreateFrame("Frame", nil, grid), buttons = {} }
    h.frame:SetID(bag)
    holders[bag] = h
    return h
end

local function Button(h, slot)
    local b = h.buttons[slot]
    if b then return b end
    local name = h.frame:GetID() == ReagentBag() and "BagBuddyReagentSlot" or "BagBuddyKeySlot"
    b = CreateFrame("ItemButton", name .. slot, h.frame, "ContainerFrameItemButtonTemplate")
    b:SetID(slot)
    -- the template shows its blue shop glow until the game's own update or a hover hides it
    if b.BattlepayItemTexture then b.BattlepayItemTexture:Hide() end
    if b.NewItemTexture then b.NewItemTexture:Hide() end
    if b.BagIndicator then b.BagIndicator:Hide() end   -- (the blue of hovering the bag)
    local empty = b:CreateTexture(nil, "BACKGROUND")
    empty:SetAllPoints()
    if not ns.SetAtlas(empty, "bags-item-slot64") then empty:SetColorTexture(0, 0, 0, 0.4) end
    h.buttons[slot] = b
    return b
end

local function Fill(b, bag, slot)
    local info = C_Container.GetContainerItemInfo(bag, slot)
    local icon = info and info.iconFileID
    if b.SetHasItem then b:SetHasItem(icon) end
    if SetItemButtonTexture then SetItemButtonTexture(b, icon) end
    if SetItemButtonQuality then SetItemButtonQuality(b, info and info.quality, info and info.hyperlink) end
    if SetItemButtonCount then SetItemButtonCount(b, info and info.stackCount or 0) end
    if SetItemButtonDesaturated then SetItemButtonDesaturated(b, info and info.isLocked) end
    if b.UpdateCooldown then b:UpdateCooldown(icon) end
    if b.SetMatchesSearch then b:SetMatchesSearch(not (info and info.isFiltered)) end
    if ns.RefreshOneButton then ns.RefreshOneButton(b) end
end

-- the game's blue light on a bag's slots: the combined bag's, and ours
local function Highlight(bag, on)
    for id, h in pairs(holders) do
        for _, b in ipairs(h.buttons) do
            if b.BagIndicator then b.BagIndicator:SetShown(on and id == bag and b:IsShown()) end
        end
    end
end

local function LightAll(bag, on)
    Highlight(bag, on)
    if combined and combined.EnumerateValidItems then
        for _, item in combined:EnumerateValidItems() do
            local id = item.GetBagID and item:GetBagID()
            if item.BagIndicator and id == bag then item.BagIndicator:SetShown(on) end
        end
    end
end

-- one bag's slots in its part, from the top left like the other bags' (or the game's way)
local function FillPart(bag, part)
    local h = Holder(bag)
    local size = Slots(bag)
    h.frame:SetShown(part ~= nil and size > 0)
    if not (part and size > 0) then return end
    local width = part.cols * SIZE + (part.cols - 1) * SPACING
    h.frame:SetSize(width, part.height)
    h.frame:ClearAllPoints()
    h.frame:SetPoint(part.right and "TOPRIGHT" or "TOPLEFT", grid, part.right and "TOPRIGHT" or "TOPLEFT", 0, -part.top)
    local game = ns.db.bagStart == "game"
    local cols = part.cols
    for slot = 1, size do
        local b = Button(h, slot)
        local i = slot - 1
        b:ClearAllPoints()
        if game then
            -- the game's way: from the bottom right, to the left, rows upwards
            b:SetPoint("BOTTOMRIGHT", h.frame, "BOTTOMRIGHT",
                -(i % cols) * (SIZE + SPACING), math.floor(i / cols) * (SIZE + SPACING))
        else
            b:SetPoint("TOPLEFT", h.frame, "TOPLEFT",
                (i % cols) * (SIZE + SPACING), -math.floor(i / cols) * (SIZE + SPACING))
        end
        b:Show()
        Fill(b, bag, slot)
    end
    for slot = size + 1, #h.buttons do h.buttons[slot]:Hide() end
end

-- the game's slots up (or down) by dy: they are anchored to the bag's bottom
local function MoveItems(dy)
    if dy == 0 or not combined.EnumerateValidItems then return end
    for _, item in combined:EnumerateValidItems() do
        if item.AdjustPointsOffset then item:AdjustPointsOffset(0, dy) end
    end
end

-- (owner, 0.1.298: the key bag shown, or known only later, made our rows taller while the bag was
-- open: they slid into its slots) the bag grows with them, its slots move up
local function Grow()
    local extra = ns.ReagentHeight()
    if extra == applied then return end
    combined:SetHeight((tonumber((combined:GetHeight())) or 0) + extra - applied)
    MoveItems(extra - applied)
    applied = extra
end

local function Refresh()
    if not (grid and combined:IsShown()) then return end
    Grow()
    local parts, height = Sections()
    grid:SetHeight(math.max(1, height))
    local by = {}
    for _, p in ipairs(parts) do by[p.kind] = p end
    FillPart(ReagentBag(), by.reagent)
    FillPart(KeyBag(), by.keys)
end

-- (owner, 0.1.367) for Bag Buddy's bag bar: a bag's blue light, and the keyring's part shown or not
ns.LightBag = function(bag, on) LightAll(bag, on) end
function ns.KeyringShown() return ns.db.showKeyring == true end
function ns.ToggleKeyring()
    ns.db.showKeyring = not ns.KeyringShown()
    Refresh()
    ns.Fire("keyring")
end

-- The game fills the combined bag from the bottom right, so its first row is the short one. Ours
-- fills from the top left (owner: the Hearthstone in the top left corner, the last row ends short),
-- in the same reading order. From the slots' offsets as the game placed them (x to the left, y up):
-- how far each one moves
function ns.TopLeftOffsets(points)
    local step, maxX, minY = SIZE + SPACING, nil, nil
    for _, p in ipairs(points) do
        maxX = math.max(maxX or p.x, p.x)
        minY = math.min(minY or p.y, p.y)
    end
    local count, moves = #points, {}
    local rows = math.ceil(count / COLUMNS)
    for i, p in ipairs(points) do
        local col = math.floor((maxX - p.x) / step + 0.5)   -- from the right
        local row = math.floor((p.y - minY) / step + 0.5)   -- from the bottom
        local k = count - 1 - (row * COLUMNS + col)         -- its place in reading order
        local dx = (k % COLUMNS - (COLUMNS - 1 - col)) * step
        local dy = -(math.floor(k / COLUMNS) - (rows - 1 - row)) * step
        moves[i] = { x = dx, y = dy }
    end
    return moves
end

-- after the game has laid out the bags' slots: from the top left, and up to make room for ours
local function Layout()
    if not combined.EnumerateValidItems then return Refresh() end
    local extra = applied   -- (the height as it is now: Refresh grows it if that changed)
    local items, points = {}, {}
    local gamepad = InputUtil and InputUtil.IsGamepadUIEnabled and InputUtil.IsGamepadUIEnabled()
    for _, item in combined:EnumerateValidItems() do
        local _, _, _, x, y
        if item.GetPoint then _, _, _, x, y = item:GetPoint(1) end
        if x and y then
            table.insert(items, item)
            table.insert(points, { x = x, y = y })
        end
    end
    local moves = (gamepad or ns.db.bagStart == "game") and {} or ns.TopLeftOffsets(points)
    for i, item in ipairs(items) do
        local move = moves[i] or { x = 0, y = 0 }
        if item.AdjustPointsOffset then item:AdjustPointsOffset(move.x, move.y + extra) end
        moved[item] = move
    end
    laidStart = ns.db.bagStart
    Refresh()
end

-- (owner, 0.1.299: switching the start left the open bag as it was) the slots move to the other
-- start at once: what was moved for the top left is undone, then moved again if it is still wanted
local function Restart()
    if laidStart == ns.db.bagStart then return end
    if not (combined and combined:IsShown() and combined.EnumerateValidItems) then return end
    local items, points = {}, {}
    for _, item in combined:EnumerateValidItems() do
        local m = moved[item]
        if m and item.AdjustPointsOffset then item:AdjustPointsOffset(-m.x, -m.y) end
        moved[item] = nil
        local _, _, _, x, y
        if item.GetPoint then _, _, _, x, y = item:GetPoint(1) end
        if x and y then
            table.insert(items, item)
            table.insert(points, { x = x, y = y })
        end
    end
    local gamepad = InputUtil and InputUtil.IsGamepadUIEnabled and InputUtil.IsGamepadUIEnabled()
    local moves = (gamepad or ns.db.bagStart == "game") and {} or ns.TopLeftOffsets(points)
    for i, item in ipairs(items) do
        local move = moves[i] or { x = 0, y = 0 }
        if item.AdjustPointsOffset then item:AdjustPointsOffset(move.x, move.y) end
        moved[item] = move
    end
    laidStart = ns.db.bagStart
end

-- after the game has set the bag's height (its own, without ours)
local function Resize()
    local extra = ns.ReagentHeight()
    if extra > 0 then combined:SetHeight(combined:GetHeight() + extra) end
    -- the slots are still where the last layout put them, for the height ours had then
    MoveItems(extra - applied)
    applied = extra
end

-- the game's own window for the reagent bag (with its menu): out of sight, its slots are in ours.
-- It still opens and closes as the game wants; only its parent is a hidden frame
local away
local function HideOwnWindow()
    local window = _G.ContainerFrame6
    if not (window and window.SetParent) then return end
    if not away then
        away = CreateFrame("Frame")
        away:Hide()
    end
    window:SetParent(away)
end

function ns.SetupReagentBag(frame)
    if grid or not frame then return end
    combined = frame
    grid = CreateFrame("Frame", nil, frame)
    grid:SetSize(COLUMNS * SIZE + (COLUMNS - 1) * SPACING, 1)
    grid:SetPoint("BOTTOMRIGHT", frame.MoneyFrame, "TOPRIGHT", 0, 4 + BELOW)

    if frame.UpdateItemLayout then hooksecurefunc(frame, "UpdateItemLayout", Layout) end
    if frame.UpdateFrameSize then hooksecurefunc(frame, "UpdateFrameSize", Resize) end
    if frame.UpdateItems then hooksecurefunc(frame, "UpdateItems", Refresh) end
    if frame.SetItemsMatchingBagHighlighted then
        hooksecurefunc(frame, "SetItemsMatchingBagHighlighted", function(_, bagID, on)
            Highlight(bagID, on)
        end)
    end
    if frame.HookScript then
        frame:HookScript("OnShow", function()
            HideOwnWindow()
            Highlight(nil, false)   -- (no blue until you hover the bag)
        end)
    end

    for _, event in ipairs({ "BAG_UPDATE_DELAYED", "ITEM_LOCK_CHANGED", "BAG_UPDATE_COOLDOWN",
        "INVENTORY_SEARCH_UPDATE", "BAG_CONTAINER_UPDATE", "UNIT_INVENTORY_CHANGED" }) do
        pcall(grid.RegisterEvent, grid, event)
    end
    grid:SetScript("OnEvent", function() Refresh() end)
    ns.On("placesChanged", Refresh)
    ns.On("settings", function() Restart() Refresh() end)
end

ns.On("loaded", function()
    if ns.Full() and _G.ContainerFrameCombinedBags then ns.SetupReagentBag(_G.ContainerFrameCombinedBags) end
end)
