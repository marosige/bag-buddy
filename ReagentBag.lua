--[[
Bag Buddy - the combined bag's layout (owner): filled from the top left (or, owner 0.1.233, from the
bottom right like the game: db.bagStart = "game"), and under the other bags' rows, half a row apart
(docs/vision.md, the bag window): the reagent bag, the key bag under it while the keyring shows it
(side by side when both fit in a row), then (owner, 0.1.383: Settings > Your bags > "Bag slots",
on by default) your bags' slots in a row as Bank Buddy shows them, the keyring at its end. The game's
own window for the reagent bag (with its menu) is kept out of sight. Only while Bag Buddy runs the
bags.

The slots are the game's own item buttons (ContainerFrameItemButtonTemplate). They get their bag from
their parent's ID and their slot from their own (ContainerFrameItemButtonMixin:GetBagID), both set
through SetID, so using an item from them runs the game's code untainted. Never set button.bagID, and
never open or close a bag from here.
]]

local ADDON, ns = ...

local SIZE, SPACING, GAP, COLUMNS = 37, 5, 20, 10   -- GAP: about half a row (owner)
local BELOW = 6      -- room between the last row and the coin box (owner)
local BETWEEN = 10   -- between the reagent bag, the key bag and the bag slots
local SLOT_SCALE = 0.75   -- the bag slots, as Bank Buddy shows them
local DIVIDER_H = 20      -- (owner, 0.1.305: as in Bank Buddy) the bank's divider line above the bag slots

local combined, grid
-- the height ours adds to the combined bag right now: the game's slots are that much higher
local applied = 0
-- how far each of the game's slots was moved for the top left start (to undo it)
local moved = setmetatable({}, { __mode = "k" })
local laidStart
local holders = {}   -- by bag id: the frame (SetID(bag)) and its item buttons
local slotButtons, keySlot = {}, nil

local function ReagentBag()
    return (Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag) or 5
end

local function KeyBag()
    return (Enum and Enum.BagIndex and Enum.BagIndex.Keyring) or _G.KEYRING_CONTAINER or -2
end

-- the keyring's slots, where the game has one (shown or not)
function ns.KeyringSize()
    if not ns.UI.HasKeyring() then return 0 end
    local n = GetKeyRingSize and GetKeyRingSize()
    return tonumber(n) or C_Container.GetContainerNumSlots(KeyBag()) or 0
end

-- (owner, 0.1.383) the bag slots under your bags, Settings > Your bags > "Bag slots" (on by default)
local function SlotsOn() return ns.db.showBagSlots ~= false end

local function Slots(bag)
    if bag == KeyBag() then
        -- (vision: under the reagent bag) shown and hidden by the keyring at the end of the bag slot
        -- row (hidden at first): only with that row on
        if not (ns.db.showKeyring and SlotsOn()) then return 0 end
        return ns.KeyringSize()
    end
    return C_Container.GetContainerNumSlots(bag) or 0
end

-- your bags that can be swapped, as on the game's bag bar
local function SwapBags()
    local list = {}
    for bag = 1, (NUM_BAG_SLOTS or 4) do table.insert(list, bag) end
    table.insert(list, ReagentBag())
    return list
end

local function Height(slots)
    local rows = math.ceil(slots / COLUMNS)
    return rows * SIZE + (rows - 1) * SPACING
end

-- (pure) the parts under your bags' rows, from the top: the reagent bag, the key bag under it (side
-- by side when both fit in one row), the bag slot row (slots: its buttons, 0 = off). Each: kind, top,
-- height, cols, right (the key bag beside the reagent bag sits at the right end); and the height of
-- them all
function ns.BagSections(reagent, keys, slots)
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
    if (slots or 0) > 0 then
        Add({ kind = "slots", height = DIVIDER_H + math.floor(SIZE * SLOT_SCALE + 0.5), cols = COLUMNS })
    end
    return list, y
end

local function Sections()
    local slots = SlotsOn() and (#SwapBags() + (ns.UI.HasKeyring() and 1 or 0)) or 0
    return ns.BagSections(Slots(ReagentBag()), Slots(KeyBag()), slots)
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
    if ns.UpdateQuestOverlay then ns.UpdateQuestOverlay(b, bag, slot) end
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

-- your bags' slots as Bank Buddy shows them: the bank's divider line, the slots centred under it,
-- the keyring at the end of the row
local divider
local function Divider()
    if divider ~= nil then return divider end
    divider = grid:CreateTexture(nil, "ARTWORK")
    if ns.SetAtlas(divider, "bank-divider", true) then
        local w = tonumber((divider:GetWidth())) or 0
        local full = COLUMNS * SIZE + (COLUMNS - 1) * SPACING
        divider:SetScale(w > 0 and math.min(0.48, full / w) or 0.48)
    else
        divider:SetColorTexture(1, 0.82, 0, 0.25)
        divider:SetHeight(1)
        divider.plain = true
    end
    return divider
end

local function FillSlots(part)
    local d = Divider()
    d:SetShown(part ~= nil)
    if part then
        local y = -(part.top + DIVIDER_H / 2)
        d:ClearAllPoints()
        if d.plain then
            d:SetPoint("LEFT", grid, "TOPLEFT", 20, y)
            d:SetPoint("RIGHT", grid, "TOPRIGHT", -20, y)
        else
            d:SetPoint("CENTER", grid, "TOP", 0, y / (tonumber((d:GetScale())) or 1))
        end
    end
    local bags = SwapBags()
    local keys = ns.UI.HasKeyring()
    local count = #bags + (keys and 1 or 0)
    -- (40 apart on screen, as in Bank Buddy; offsets in the slot's own, smaller, units)
    local step = 40 / SLOT_SCALE
    local function Place(b, i)
        b:ClearAllPoints()
        b:SetPoint("TOP", grid, "TOP", (i - (count + 1) / 2) * step, -(part.top + DIVIDER_H) / SLOT_SCALE)
    end
    for i, bag in ipairs(bags) do
        local b = slotButtons[i]
        if not b then
            b = ns.UI.BagSlot(grid, LightAll)
            b:SetScale(SLOT_SCALE)
            slotButtons[i] = b
        end
        b:SetShown(part ~= nil)
        if part then
            b:SetBag(bag)
            Place(b, i)
        end
    end
    if keys and not keySlot then
        keySlot = ns.UI.KeyringSlot(grid, LightAll, KeyBag())
        keySlot:SetScale(SLOT_SCALE)
    end
    if keySlot then
        keySlot:SetShown(part ~= nil and keys)
        if part and keys then Place(keySlot, count) end
    end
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
    FillSlots(by.slots)
end

-- for the bag slots (the bag window's, Bank Buddy's, the bar's): a bag's blue light; the keyring's
-- part shown or not (the keyring at the end of a bag slot row)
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
    local RefreshSoon = ns.Once(Refresh)
    grid:SetScript("OnEvent", function() RefreshSoon() end)
    ns.On("placesChanged", Refresh)
    ns.On("settings", function() Restart() Refresh() end)
end

ns.On("loaded", function()
    if ns.Full() and _G.ContainerFrameCombinedBags then ns.SetupReagentBag(_G.ContainerFrameCombinedBags) end
end)
