--[[
Bag Buddy - the combined bag's layout (owner): filled from the top left (or, owner 0.1.233, from the
bottom right like the game: db.bagStart = "game"), and the reagent bag inside it: its slots under the other bags' rows,
half a row apart, and the game's own window for it (with its menu) kept out of sight. Only while Bag
Buddy runs the bags.

The slots are the game's own item buttons (ContainerFrameItemButtonTemplate). They get their bag from
their parent's ID and their slot from their own (ContainerFrameItemButtonMixin:GetBagID), both set
through SetID, so using an item from them runs the game's code untainted. Never set button.bagID, and
never open or close a bag from here.
]]

local ADDON, ns = ...

local SIZE, SPACING, GAP, COLUMNS = 37, 5, 20, 10   -- GAP: about half a row (owner)
local BELOW = 6   -- room between the reagent slots and the coin box (owner)

local combined, holder
local buttons = {}

local function Bag()
    return (Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag) or 5
end

local function Slots()
    return C_Container.GetContainerNumSlots(Bag()) or 0
end

-- how much higher the combined bag gets
function ns.ReagentHeight()
    local rows = math.ceil(Slots() / COLUMNS)
    if rows == 0 then return 0 end
    return rows * SIZE + (rows - 1) * SPACING + GAP + BELOW
end

local function Button(slot)
    local b = buttons[slot]
    if b then return b end
    b = CreateFrame("ItemButton", "BagBuddyReagentSlot" .. slot, holder, "ContainerFrameItemButtonTemplate")
    b:SetID(slot)
    -- the template shows its blue shop glow until the game's own update or a hover hides it
    if b.BattlepayItemTexture then b.BattlepayItemTexture:Hide() end
    if b.NewItemTexture then b.NewItemTexture:Hide() end
    if b.BagIndicator then b.BagIndicator:Hide() end   -- (the blue of hovering the bag)
    local empty = b:CreateTexture(nil, "BACKGROUND")
    empty:SetAllPoints()
    if not ns.SetAtlas(empty, "bags-item-slot64") then empty:SetColorTexture(0, 0, 0, 0.4) end
    buttons[slot] = b
    return b
end

local function Fill(b, slot)
    local bag = Bag()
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

-- the bag's slots from the top left, like the other bags' (below)
local function Refresh()
    if not (holder and combined:IsShown()) then return end
    local size = Slots()
    holder:SetShown(size > 0)
    local rows = math.max(1, math.ceil(size / COLUMNS))
    holder:SetHeight(rows * SIZE + (rows - 1) * SPACING)
    local game = ns.db.bagStart == "game"
    for slot = 1, size do
        local b = Button(slot)
        local i = slot - 1
        b:ClearAllPoints()
        if game then
            -- the game's way: from the bottom right, to the left, rows upwards
            b:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT",
                -(i % COLUMNS) * (SIZE + SPACING), math.floor(i / COLUMNS) * (SIZE + SPACING))
        else
            b:SetPoint("TOPLEFT", holder, "TOPLEFT",
                (i % COLUMNS) * (SIZE + SPACING), -math.floor(i / COLUMNS) * (SIZE + SPACING))
        end
        b:Show()
        Fill(b, slot)
    end
    for slot = size + 1, #buttons do buttons[slot]:Hide() end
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
    local extra = ns.ReagentHeight()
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
    end
    Refresh()
end

local function Resize()
    local extra = ns.ReagentHeight()
    if extra > 0 then combined:SetHeight(combined:GetHeight() + extra) end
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

-- the reagent bag's button on the bag bar lights its slots blue, as the others' do theirs
local function Highlight(on)
    for _, b in ipairs(buttons) do
        if b.BagIndicator then b.BagIndicator:SetShown(on) end
    end
end

function ns.SetupReagentBag(frame)
    if holder or not frame then return end
    combined = frame
    holder = CreateFrame("Frame", nil, frame)
    holder:SetID(Bag())
    holder:SetSize(COLUMNS * SIZE + (COLUMNS - 1) * SPACING, 1)
    holder:SetPoint("BOTTOMRIGHT", frame.MoneyFrame, "TOPRIGHT", 0, 4 + BELOW)

    if frame.UpdateItemLayout then hooksecurefunc(frame, "UpdateItemLayout", Layout) end
    if frame.UpdateFrameSize then hooksecurefunc(frame, "UpdateFrameSize", Resize) end
    if frame.UpdateItems then hooksecurefunc(frame, "UpdateItems", Refresh) end
    if frame.SetItemsMatchingBagHighlighted then
        hooksecurefunc(frame, "SetItemsMatchingBagHighlighted", function(_, bagID, on)
            Highlight(on and bagID == Bag())
        end)
    end
    local slot = _G.CharacterReagentBag0Slot
    if slot and slot.HookScript then
        slot:HookScript("OnEnter", function() Highlight(true) end)
        slot:HookScript("OnLeave", function() Highlight(false) end)
    end
    if frame.HookScript then
        frame:HookScript("OnShow", function()
            HideOwnWindow()
            Highlight(false)   -- (no blue until you hover the bag)
        end)
    end

    for _, event in ipairs({ "BAG_UPDATE_DELAYED", "ITEM_LOCK_CHANGED", "BAG_UPDATE_COOLDOWN",
        "INVENTORY_SEARCH_UPDATE" }) do
        pcall(holder.RegisterEvent, holder, event)
    end
    holder:SetScript("OnEvent", function() Refresh() end)
    ns.On("placesChanged", Refresh)
    ns.On("settings", Refresh)
end

ns.On("loaded", function()
    if ns.Full() and _G.ContainerFrameCombinedBags then ns.SetupReagentBag(_G.ContainerFrameCombinedBags) end
end)
