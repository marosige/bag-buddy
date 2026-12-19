--[[
Bag Buddy - Bank Buddy (docs/vision.md, full mode): at the bank one window (owner, 0.1.245: one thing,
grown out of the bank). The game's bank frame is made wider; its own part stays on the left (slots,
bag slots, cost; the search box over its items, Bank.lua) and ours fills the rest: in the middle
your bags (the reagent bag under them) and your bag slots in one row with the bank's; on the right
the pockets, their kinds as side tabs down the window's right edge (ours from the top, the bank's
own page tabs under them after a gap), and under them the picker (owner, 0.1.259; 0.1.421: its options
are the packs, with their names beside them, and there is no Pack Bags button). Bottom left the money
after selling (as on the bags); your money sits bottom right.
While it is open the game's own bag windows are out of sight (their parent is a hidden frame, as the
reagent bag's own window is; ReagentBag.lua), and they come back when the bank closes.
Away from the bank (owner, 0.1.370: "it should look the same as at the bank") the same middle and
right live in the saved view of your bank (BankView.lua, ns.HostBankBuddy): your bags usable in the
middle, the lists, the loadouts (a click sorts your bags there); the bank's part only shows.

The bag slots are the game's item buttons (ContainerFrameItemButtonTemplate): bag from the parent's
ID, slot from their own, so using an item runs the game's code untainted. Never set button.bagID,
never open or close a bag from here.
]]

local ADDON, ns = ...

local SIZE, SPACING, COLUMNS = 37, 4, 10
local REAGENT_GAP = 14           -- the reagent bag's rows sit a little apart (as in the bags)
local PAD = 14                   -- the middle's side margins
local BAGS_W = PAD * 2 + COLUMNS * SIZE + (COLUMNS - 1) * SPACING
local POCKETS_W = 300
local EXTRA = BAGS_W + POCKETS_W
local TOP, BOTTOM = 32, 116      -- the bags' area: under the character, above the bag slots
-- (owner, 0.1.369: "the Questing text and everything slides down, it must be higher") the picker's box,
-- bottom right, under the pockets (0.1.421: five options with their names, two columns)
local SLOT_LINE = 87             -- the bag slots' line from the bottom (the bank's own: 115 x 0.75)
local BAR = 28                   -- the bottom bar (money)

local bank, frame, mid, area, box, packArea
local BankTabsBelow
local base, wide                  -- the bank's own width (as the game sets it), and ours
local holders, buttons, bagSlots, loadouts = {}, {}, {}, {}
local away                        -- a hidden parent for the game's bag windows while we show the bags
local moved = {}                  -- the game's frames we gave that parent, and the parent they had
local liveFilters = { classes = {}, armor = {}, roles = {} }
local liveRevision = 0
local liveEpoch, visit = 0, 0
local active, original
local hosted, hooked              -- the saved view while we live in it (away from the bank); the bank's hooks
local LivePieces

local SHADOW_TOP = 22             -- (BankPanelEdgeShadowTemplate: its top corners this far down)

local function SavePoints(object, saveWidth)
    if not (active and object and object.GetNumPoints and not original.points[object]) then return end
    local saved = { points = {}, width = saveWidth and object:GetWidth() or nil }
    for i = 1, object:GetNumPoints() do saved.points[i] = { object:GetPoint(i) } end
    original.points[object] = saved
end

local function InvalidateLiveReview()
    liveRevision = liveRevision + 1
    ns.CloseDungeonReview()
end

local function ChangeLiveContext()
    liveEpoch = liveEpoch + 1
    InvalidateLiveReview()
end

function ns.RefreshBankGearMark(button, bag, slot)
    local info = ns.BankOpen() and C_Container.GetContainerItemInfo(bag, slot)
    local gear
    if info and info.itemID then
        local _, candidate = ns.BankGearMatch(info.itemID, info.hyperlink, ns.CharKey(), liveFilters)
        gear = candidate
    end
    if gear and not button.bagBuddyGearMark then
        local mark = button:CreateTexture(nil, "OVERLAY", nil, 6)
        mark:SetAllPoints()
        if not ns.SetAtlas(mark, "UI-QuestTitleHighlight") then mark:SetColorTexture(1, 0.82, 0, 0.25) end
        button.bagBuddyGearMark = mark
    end
    if button.bagBuddyGearMark then button.bagBuddyGearMark:SetShown(gear and true or false) end
end

local function LiveGearEntries()
    local entries, panel = {}, _G.BankPanel
    if not (panel and panel:IsShown() and panel.EnumerateValidItems) then return entries end
    local ok, iter, state, first = pcall(panel.EnumerateValidItems, panel)
    if not ok then return entries end
    for button in iter, state, first do
        local bag = button.GetBankTabID and button:GetBankTabID()
        local slot = button.GetContainerSlotID and button:GetContainerSlotID()
        local info = bag and slot and C_Container.GetContainerItemInfo(bag, slot)
        local gear
        if info and info.itemID then
            local _, candidate = ns.BankGearMatch(info.itemID, info.hyperlink, ns.CharKey(), liveFilters)
            gear = candidate
        end
        if gear then
            table.insert(entries, { itemID = info.itemID, link = info.hyperlink,
                icon = info.iconFileID, quality = info.quality })
        end
    end
    return entries
end

---------------------------------------------------------------------------
-- Your bags in the middle
---------------------------------------------------------------------------

local function Holder(bag)
    local h = holders[bag]
    if h then return h end
    h = CreateFrame("Frame", nil, area)
    h:SetID(bag)
    h:SetAllPoints(area)
    holders[bag] = h
    buttons[bag] = {}
    return h
end

local function Button(bag, slot)
    local list = buttons[bag]
    local b = list and list[slot]
    if b then return b end
    local holder = Holder(bag)
    b = CreateFrame("ItemButton", "BagBuddyBankBuddyBag" .. bag .. "Slot" .. slot, holder, "ContainerFrameItemButtonTemplate")
    b:SetID(slot)
    if b.BattlepayItemTexture then b.BattlepayItemTexture:Hide() end
    if b.NewItemTexture then b.NewItemTexture:Hide() end
    if b.BagIndicator then b.BagIndicator:Hide() end
    local empty = b:CreateTexture(nil, "BACKGROUND")
    empty:SetAllPoints()
    if not ns.SetAtlas(empty, "bags-item-slot64") then empty:SetColorTexture(0, 0, 0, 0.4) end
    buttons[bag][slot] = b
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

local function Reagent()
    return (Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag) or 5
end

local function KeyBag()
    return (Enum and Enum.BagIndex and Enum.BagIndex.Keyring) or _G.KEYRING_CONTAINER or -2
end

-- your bags, then (owner, 0.1.383) the keys while the keyring at the end of the bag slot row shows them
local function ShownBags()
    local list = ns.CarriedBags()
    if ns.KeyringShown() and ns.KeyringSize() > 0 then table.insert(list, KeyBag()) end
    return list
end

local function BagSize(bag)
    if bag == KeyBag() then return ns.KeyringSize() end
    return C_Container.GetContainerNumSlots(bag) or 0
end

-- the slots in reading order from the top left (as the bags start by default), the reagent bag's
-- on rows of their own under the others; everything shrinks a little when it would not fit
local function Layout()
    local row, col, y = 0, 0, 0
    local used = {}
    local reagent = Reagent()
    for _, bag in ipairs(ShownBags()) do
        -- (the reagent bag and the keys on rows of their own, a little apart)
        if bag == reagent or bag == KeyBag() then
            if col > 0 then row, col = row + 1, 0 end
            y = y + REAGENT_GAP
        end
        local size = BagSize(bag)
        used[bag] = size
        for slot = 1, size do
            local b = Button(bag, slot)
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", area, "TOPLEFT", col * (SIZE + SPACING), -(row * (SIZE + SPACING) + y))
            b:Show()
            Fill(b, bag, slot)
            col = col + 1
            if col == COLUMNS then row, col = row + 1, 0 end
        end
    end
    for bag, list in pairs(buttons) do
        for slot = (used[bag] or 0) + 1, #list do list[slot]:Hide() end
    end
    local rows = row + (col > 0 and 1 or 0)
    local height = math.max(1, rows * (SIZE + SPACING) - SPACING + y)
    area:SetSize(COLUMNS * (SIZE + SPACING) - SPACING, height)
    local room = tonumber((box:GetHeight())) or 0
    if room <= 1 then room = height end
    area:SetScale(math.min(1, room / height))
end

-- only the items (a lock, a count, a search): no new layout
local function Update()
    for bag, list in pairs(buttons) do
        for slot, b in ipairs(list) do
            if b:IsShown() then Fill(b, bag, slot) end
        end
    end
end

---------------------------------------------------------------------------
-- your bag slots under them, in one row with the bank's (to see your bags, and to swap one)
---------------------------------------------------------------------------

-- the game's blue light on a bag's slots here (the keys' too)
local function Light(which, on)
    for _, s in ipairs(buttons[which] or {}) do
        if s.BagIndicator then s.BagIndicator:SetShown(on and s:IsShown()) end
    end
end

local function BagSlot(i, bag)
    local b = bagSlots[i]
    if not b then
        b = ns.UI.BagSlot(mid, Light)
        b:SetScale(0.75)   -- (the game draws the bank's at three quarters size)
        bagSlots[i] = b
    end
    b:SetBag(bag)
    return b
end

local keySlot
local function LayoutBagSlots()
    local list = {}
    for bag = 1, (NUM_BAG_SLOTS or 4) do table.insert(list, bag) end
    table.insert(list, Reagent())
    -- (owner, 0.1.383) the keyring at the end of the row, where the game has one
    local keys = ns.UI.HasKeyring()
    local count = #list + (keys and 1 or 0)
    -- (owner, 0.1.246: no label; in one row with the bank's bag slots, centred under your bags; owner,
    -- 0.1.369: the free slots beside it: the row moves left when they would meet)
    local width = (count - 1) * 40 + SIZE * 0.75
    local freeW = tonumber((frame.free:GetStringWidth())) or 0
    local x = math.max(PAD, math.min((BAGS_W - width) / 2, BAGS_W - PAD - freeW - 12 - width))
    local function Place(b, i)
        b:ClearAllPoints()
        -- (offsets in the slot's own, three quarter, units)
        b:SetPoint("LEFT", mid, "BOTTOMLEFT", (x + (i - 1) * 40) / 0.75, SLOT_LINE / 0.75)
        b:Show()
    end
    for i, bag in ipairs(list) do Place(BagSlot(i, bag), i) end
    if keys and not keySlot then
        keySlot = ns.UI.KeyringSlot(mid, Light, KeyBag())
        keySlot:SetScale(0.75)
    end
    if keySlot then
        if keys then Place(keySlot, count) else keySlot:Hide() end
    end
    -- (the keys were laid out just before: a light the mouse on the keyring asks for goes on them now)
    if keySlot and keySlot.hover == true then keySlot:Light() end
    frame.free:ClearAllPoints()
    frame.free:SetPoint("RIGHT", mid, "BOTTOMRIGHT", -PAD, SLOT_LINE)
end

---------------------------------------------------------------------------
-- The picker (owner, 0.1.245: a nicer look; 0.1.259: bottom right, under the pockets; 0.1.261: like the
-- stance bar; 0.1.421: "an unnecessary double click"): the loadouts and the runs as five options, each the
-- stance bar's picture with its name beside it, and a click on one is the pack itself (ns.PackFor; away
-- from the bank a loadout sorts your bags). What is marked is not what was picked but what your bags were
-- last packed for, while that still holds (ns.PackedNow): none after something was moved by hand between
-- your bags and the bank. There is no Pack Bags button any more.
---------------------------------------------------------------------------

local SELL = { key = "sell", label = "Selling", icon = "Interface\\Icons\\INV_Misc_Coin_01", color = { 1, 0.82, 0.2 } }
-- (owner, 0.1.276) what you send waits in the bank; this takes it out
local MAIL = { key = "mail", label = "Sending", icon = "Interface\\Icons\\INV_Letter_15", color = { 1, 0.45, 0.7 } }
local RUNS = { sell = SELL, mail = MAIL }
-- (owner, 2026-12-18: "the main step of the addon: it must not look like Windows 98"; tiles, a bottom bar, flat rows
-- and a Dialog-framed list were tried and dropped; "the feel of the talent tree: you choose the direction, not a copy,
-- only inspiration and a few design elements") a panel in the talent window's mood: a dark panel with a thin bronze
-- edge and a tint at its top, the title left with a gold line that fades to the right, and the options as talent
-- nodes: a square picture on black, the name under it; the one your bags were packed for wears the gold rim and
-- glow of a chosen talent and a small black box with a check at its corner; one that can be picked is lit, one that
-- cannot here is dark and grey. The loadouts in a row, "At the bank" between two lines, then Selling and Sending.
local BOX_PAD = 12                     -- (inside the panel's edge)
local TITLE_H = 46                     -- (the banner and the air under it)
local CAPTION_H = 0                    -- ("At the bank" over the right column was taken off, owner 2026-12-18: the tooltips say it)
local ICON = 30                        -- (the picture: smaller than the game's own, whose node frame stays its size)
local FRAME_PAD = 9                    -- (the node frame's reach round the picture, as the game draws it)
local NAME_GAP, LABEL_H = 6, 16        -- (air between frame and name; the name: one line)
-- (owner, 2026-12-18: "Dungeons & Raids does not fit") the words under a node, where the full name is too long
local SHORT_NAME = { raid = "Dungeons" }
local LINK_MIN, LINK_MAX = 18, 26      -- (the line between two nodes of a column)
local BAND_LEFT = 90
local BANNER_H = 42   -- (the ribbon; owner, 2026-12-18: bigger, the title alone in it)
local BANNER_COLOR = ns.PACK_COLOR     -- (violet: none of the kinds' colours, teal, sand, silver, rose and gold, is)
local GOLD, WHITE, GREY = { 1, 0.82, 0 }, { 1, 1, 1 }, { 0.5, 0.5, 0.5 }
-- the talent window's own node art (Blizzard_TalentButtonArt: the Square set): the frame by state and the shadow (owner:
-- no glitter, no pulsing); a plain rim in four lines where the client lacks them. The frame is grey; the option your bags
-- were packed for is yellow when everything is in order (you may leave the bank) and green, with its moves in green, while
-- something is left to move; the others show a grey number; one not possible here has a grey picture too
local NODE_ART = { chosen = "talents-node-square-yellow", pending = "talents-node-square-green",
    ready = "talents-node-square-gray", off = "talents-node-square-gray", shadow = "talents-node-square-shadow" }
local RIM = { chosen = GOLD, pending = { 0.3, 0.8, 0.3 }, ready = { 0.5, 0.5, 0.53 }, off = { 0.3, 0.3, 0.32 } }
-- the number's colours (owner, 2026-12-18): green where the packed-for option still has moves to make, grey for the rest
local COUNT_COLOR = { pending = { 0.1, 1, 0.1 }, ready = { 0.6, 0.6, 0.6 }, off = { 0.5, 0.5, 0.5 }, chosen = { 1, 0.82, 0 } }

local function Option(l)
    local b = CreateFrame("CheckButton", nil, packArea)
    b:SetSize(120, 80)   -- (LayoutPack gives it its place and size)
    -- the node: the picture on black, the talent window's shadow and frame round it (drawn in the picture's middle)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetTexture(l.icon)
    b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    b.back = b:CreateTexture(nil, "BACKGROUND", nil, 1)
    b.back:SetColorTexture(0, 0, 0, 0.9)
    b.back:SetPoint("TOPLEFT", b.icon, "TOPLEFT", -2, 2)
    b.back:SetPoint("BOTTOMRIGHT", b.icon, "BOTTOMRIGHT", 2, -2)
    b.shadow = b:CreateTexture(nil, "BACKGROUND")
    b.shadow:SetPoint("CENTER", b.icon, "CENTER", 0, 0)
    b.hasShadow = ns.SetAtlas(b.shadow, NODE_ART.shadow, true) and true or false
    b.shadow:SetShown(b.hasShadow)
    b.frameTex = b:CreateTexture(nil, "OVERLAY")
    b.frameTex:SetPoint("CENTER", b.icon, "CENTER", 0, 0)
    b.rim = {}
    for i = 1, 4 do
        local line = b:CreateTexture(nil, "OVERLAY")
        line:SetColorTexture(1, 1, 1, 1)
        b.rim[i] = line
    end
    b.rim[1]:SetPoint("TOPLEFT", b.back, "TOPLEFT", 0, 0)
    b.rim[1]:SetPoint("TOPRIGHT", b.back, "TOPRIGHT", 0, 0)
    b.rim[2]:SetPoint("BOTTOMLEFT", b.back, "BOTTOMLEFT", 0, 0)
    b.rim[2]:SetPoint("BOTTOMRIGHT", b.back, "BOTTOMRIGHT", 0, 0)
    b.rim[3]:SetPoint("TOPLEFT", b.back, "TOPLEFT", 0, 0)
    b.rim[3]:SetPoint("BOTTOMLEFT", b.back, "BOTTOMLEFT", 0, 0)
    b.rim[4]:SetPoint("TOPRIGHT", b.back, "TOPRIGHT", 0, 0)
    b.rim[4]:SetPoint("BOTTOMRIGHT", b.back, "BOTTOMRIGHT", 0, 0)
    for i = 1, 2 do b.rim[i]:SetHeight(2) end
    for i = 3, 4 do b.rim[i]:SetWidth(2) end
    -- the hover: a faint light over the picture
    b.hover = b:CreateTexture(nil, "OVERLAY", nil, 2)
    b.hover:SetAllPoints(b.icon)
    b.hover:SetColorTexture(1, 1, 1, 0.15)
    b.hover:Hide()
    -- (owner, 2026-12-18) where a talent shows its rank, at the picture's bottom right: how many slot moves this pack
    -- needs (a bank run's weight), small and quiet, also away from the bank (counted from the bank as last seen); nothing when none
    b.count = b:CreateFontString(nil, "OVERLAY", _G.SystemFont16_Shadow_ThickOutline and "SystemFont16_Shadow_ThickOutline" or "GameFontHighlightSmall")
    b.count:SetPoint("BOTTOMRIGHT", b.icon, "BOTTOMRIGHT", 5, -4)
    b.count:Hide()
    function b:SetCount(n, away)
        self.moves, self.movesAway = n, away
        self.count:SetText(n and n > 0 and tostring(n) or "")
        self.count:SetShown(n and n > 0 and true or false)
        -- (the packed-for option's frame depends on whether it has moves left)
        if self.lookArgs then self:Look(self.lookArgs[1], self.lookArgs[2], self.lookArgs[3]) end
    end
    -- its name under the picture, whole: a click does the pack, so it must be read before it
    b.label = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    b.label:SetPoint("TOP", b.icon, "BOTTOM", 0, -(FRAME_PAD + NAME_GAP))
    b.label:SetPoint("LEFT", b, "LEFT", 2, 0)
    b.label:SetPoint("RIGHT", b, "RIGHT", -2, 0)
    b.label:SetJustifyH("CENTER")
    b.label:SetWordWrap(false)
    b.label:SetMaxLines(1)
    b.label:SetText(SHORT_NAME[l.key] or l.label)
    -- the picture's place at the top of its cell (LayoutPack)
    function b:Size()
        self.icon:ClearAllPoints()
        self.icon:SetPoint("TOP", self, "TOP", 0, -FRAME_PAD)
        self.icon:SetSize(ICON, ICON)
    end
    b:Size()
    b:SetScript("OnClick", function()
        ns.PackFor(l.key)
        ns.RefreshBankBuddyTop()   -- (a click flips the check by itself: the mark is not the click's to set)
    end)
    b:SetScript("OnEnter", function(self)
        self.hover:Show()
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(l.label)
        local atBank = ns.BankOpen()
        local need = ns.PackNeedsList and ns.PackNeedsList(l.key)
        if need then
            GameTooltip:AddLine("Nothing set up for this yet: a click opens the "
                .. ns.POCKET_KIND[need].label .. " tab.", 1, 1, 1, true)
            GameTooltip:Show()
            return
        end
        GameTooltip:AddLine((not atBank and RUNS[l.key] and "Only at the bank: it takes items out of the bank.")
            or (not atBank and ("Click to sort your bags for " .. l.label .. ". Packing between your bags and the bank needs a banker."))
            or ("Click: " .. ns.PackTooltip(l.key)), 1, 1, 1, true)
        if self.marked then
            GameTooltip:AddLine("Your bags were last packed for this.", 0.7, 0.7, 0.7, true)
        end
        if type(self.moves) == "number" and self.moves > 0 then
            GameTooltip:AddLine(string.format("%d slot moves between your bags and the bank%s.", self.moves,
                self.movesAway and ", counted from the bank as you last saw it" or ""), 0.7, 0.7, 0.7, true)
        end
        GameTooltip:Show()
    end)
    -- (motion enabled while disabled, for the tooltip of a run away from the bank)
    if b.SetMotionScriptsWhileDisabled then b:SetMotionScriptsWhileDisabled(true) end
    b:SetScript("OnLeave", function(self) self.hover:Hide(); GameTooltip:Hide() end)
    -- marked: your bags were last packed for this; usable: it can be done here; busy: a packing or a sort runs
    -- (the mark shows in full also where the option cannot be clicked: Selling is the mark you most want to
    -- see away from the bank, with its items in your bags)
    function b:Look(marked, usable, busy)
        self.marked = marked
        self.lookArgs = { marked, usable, busy }
        self:SetChecked(marked)
        local off = not usable and not marked
        -- the picture is in colour for every option that can be done here; grey where it cannot
        self.icon:SetDesaturated(off)
        self.icon:SetAlpha(off and 0.55 or 1)
        self:SetAlpha(busy and 0.6 or 1)
        local c = (marked and GOLD) or (off and GREY) or WHITE
        self.label:SetTextColor(c[1], c[2], c[3])
        -- the one your bags were packed for: yellow when nothing is left to move, green while something is; the rest grey
        local pending = marked and type(self.moves) == "number" and self.moves > 0
        local state = (pending and "pending") or (marked and "chosen") or (off and "off") or "ready"
        local framed = ns.SetAtlas(self.frameTex, NODE_ART[state], true) and true or false
        self.frameTex:SetShown(framed)
        local rank = COUNT_COLOR[state]
        self.count:SetTextColor(rank[1], rank[2], rank[3])
        local rim = RIM[state]
        for _, line in ipairs(self.rim) do
            line:SetColorTexture(rim[1], rim[2], rim[3], 1)
            line:SetShown(not framed)
        end
    end
    b.key = l.key
    return b
end

---------------------------------------------------------------------------
-- (owner, 2026-12-18: "while it packs not five dimmed buttons: say what is going on, step by step; when it is
-- done say so for a second or two, a click on it brings the list back at once") the status that takes the
-- options' place while a pack or a sort runs, and for a moment after it
---------------------------------------------------------------------------
local status, flash, seen = nil, nil, nil
local DONE_FOR = 3

-- pure: the words. st: ns.PackStatus(); o: ns.PackOutcome()
function ns.PackStatusText(st, o)
    local function What(key)
        if key == "sell" then return "Selling" end
        if key == "mail" then return "Sending" end
        return ns.LoadoutLabel(key)
    end
    if st then
        return (st.kind == "sort" and "Sorting for " or "Packing for ") .. What(st.key), nil
    end
    if o and o.ok and o.nochange then
        return "Already set", (o.sort and "Your bags are already in order for " or "Your bags are already packed for ")
            .. What(o.key or ns.LoadoutMode())
    end
    if o and o.ok then return "Done", o.key and ((o.sort and "Sorted for " or "Packed for ") .. What(o.key)) or nil end
    return "Stopped", "See the chat for why."
end

-- (owner, 2026-12-18: the four steps did not fit: the panel built three rows) all four at once, as a to-do list:
-- done (green check, grey text), in progress (yellow arrow, yellow text), to do (empty box, light grey text)
local STEP_ICON = { done = "Interface\\RaidFrame\\ReadyCheck-Ready", active = "Interface\\ChatFrame\\ChatFrameExpandArrow",
    pending = "Interface\\Buttons\\UI-CheckBox-Up" }
local STEP_COLOR = { done = { 0.5, 0.5, 0.5 }, active = { 1, 0.82, 0 }, pending = { 0.8, 0.8, 0.8 } }
local MAX_STEPS = 4
local STEP_ROW, STEP_ICON_SIZE = 24, 16

-- a colour that grows towards the top, as the kinds' banners (PocketTab's Card): clear at the foot, `top` at the head
local function FadeUp(tex, r, g, b, top)
    if tex.SetGradient and CreateColor then
        tex:SetColorTexture(1, 1, 1, 1)
        tex:SetGradient("VERTICAL", CreateColor(r, g, b, 0), CreateColor(r, g, b, top))
    else
        tex:SetColorTexture(r, g, b, top / 2)
    end
end

-- (owner, 2026-12-18: no bar, the n/total on the first step is enough; "the status filled the whole tall box: the title on
-- top, under it what it is, then the full-width list") the title as the box's own, a thin gold line under it, the words
-- under that, then the steps one under another across the box, each done (green check, grey), in progress (arrow, yellow)
-- or to do (empty box)
local function BuildStatus()
    local s = CreateFrame("Button", nil, packArea)
    s:SetAllPoints(packArea)
    s:Hide()
    s.title = packArea.title   -- (the banner's own words: "Packing for Questing", then "Done")
    s.sub = s:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    s.sub:SetPoint("TOPLEFT", s, "TOPLEFT", BOX_PAD + 6, -(TITLE_H + 2))
    s.sub:SetPoint("RIGHT", s, "RIGHT", -BOX_PAD, 0)
    s.sub:SetJustifyH("LEFT")
    s.sub:SetTextColor(0.7, 0.7, 0.7)
    s.rows = {}
    for i = 1, MAX_STEPS do
        local row = {}
        row.icon = s:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(STEP_ICON_SIZE, STEP_ICON_SIZE)
        row.icon:SetPoint("TOPLEFT", s, "TOPLEFT", BOX_PAD + 8, -(TITLE_H + 28 + (i - 1) * STEP_ROW))
        row.text = s:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        row.text:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)
        row.text:SetPoint("RIGHT", s, "RIGHT", -BOX_PAD, 0)
        row.text:SetJustifyH("LEFT")
        row.text:SetWordWrap(false)
        s.rows[i] = row
    end
    s:SetScript("OnClick", function(self)
        if flash then flash.until_ = 0 end
        ns.RefreshBankBuddyTop()
    end)
    return s
end

local function ShowSteps(steps)
    for i, row in ipairs(status.rows) do
        local step = steps and steps[i]
        row.icon:SetShown(step ~= nil)
        row.text:SetShown(step ~= nil)
        if step then
            row.icon:SetTexture(STEP_ICON[step.state])
            row.text:SetText(step.text)
            local c = STEP_COLOR[step.state]
            row.text:SetTextColor(c[1], c[2], c[3])
            -- (the empty box is padded art: a little paler, so it reads as "not yet")
            row.icon:SetAlpha(step.state == "pending" and 0.7 or 1)
        end
    end
end

-- (owner, 2026-12-18: "with no bank the broom, the sort; at an open bank something handy that packs") the picture of the
-- Packing tab: the game's bag-sorting broom while only your bags can be sorted, a box
-- (things put into it) at an open bank, where the options pack between your bags and the bank. Pure for the test.
-- (owner, 2026-12-18: the pack's flag has its words under the name, as the lists' flags do; they differ with a bank open)
function ns.PackAbout(atBank)
    if atBank then return "Brings out of the bank what you need, puts the rest in, then sorts." end
    return "Sorts your bags for what you are about to do."
end
function ns.PackLook(atBank)
    if atBank then return { icon = "Interface\\Icons\\INV_Box_01" } end
    return { atlas = "bags-button-autosort-up", icon = "Interface\\Icons\\INV_Pet_Broom" }
end
local function ApplyLook(tex, look)
    if look.atlas and ns.SetAtlas(tex, look.atlas) then return end
    tex:SetTexture(look.icon)
    tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
end
local lookAtBank
local function SetPackLook(atBank)
    atBank = atBank and true or false
    if lookAtBank == atBank then return end
    lookAtBank = atBank
    local look = ns.PackLook(atBank)
    local tab = frame and frame.pockets and frame.pockets.packTab
    if tab and tab.Icon then ApplyLook(tab.Icon, look) end
end

local function ShowOptions(on)
    packArea.optionsShown = on
    -- (owner, 2026-12-18) with no bank open the options only sort your bags
    if on and packArea.title then
        local atBank = ns.BankOpen()
        packArea.title:SetText(atBank and "Pack your bags for" or "Sort your bags for")
        if packArea.about then
            packArea.about:SetText(ns.PackAbout(atBank))
            packArea.about:SetShown(true)
        end
        packArea.title:SetTextColor(BANNER_COLOR[1], BANNER_COLOR[2], BANNER_COLOR[3])
    end
    if on then SetPackLook(ns.BankOpen()) end
    if not on and packArea.about then packArea.about:Hide() end
    for _, k in ipairs({ "caption" }) do
        if packArea[k] then packArea[k]:Hide() end
    end
    for _, b in ipairs(loadouts) do b:SetShown(on) end
    for _, link in ipairs(packArea.links or {}) do link.line:SetShown(false) end
end

-- called on every refresh and every tenth of a second while the picker shows
local function UpdateStatus(elapsed)
    if not (status and packArea) then return end
    local st = ns.PackStatus and ns.PackStatus()
    local now = GetTime()
    if st or (ns.InventoryBusy and ns.InventoryBusy()) then
        flash = nil
        status.working = true
        -- (busy with no steps to show: the moment before a run starts, or another action: keep what shows)
        if not st and status:IsShown() then return end
        local title = ns.PackStatusText(st, nil)
        if not st then title = "Working..." end
        status.title:SetText(title)
        status.title:SetTextColor(1, 0.82, 0)
        status.sub:SetText("")
        ShowSteps(st and st.steps)
        status:EnableMouse(false)
        status:Show()
        ShowOptions(false)
        return
    end
    status.working = nil
    local o = ns.PackOutcome and ns.PackOutcome()
    if o and o ~= seen and now - o.at < 2 then
        seen = o
        flash = { o = o, until_ = now + DONE_FOR }
    end
    if flash and now < flash.until_ then
        local ok = flash.o.ok
        local title, sub = ns.PackStatusText(nil, flash.o)
        status.title:SetText(title)
        if ok then status.title:SetTextColor(0.3, 0.9, 0.3) else status.title:SetTextColor(1, 0.3, 0.3) end
        status.sub:SetText(sub or "")
        local o = flash.o
        ShowSteps(ok and ns.PackSteps(o.sort and "sort" or "pack", "done", o.moved, o.moved, o.scope) or nil)
        status:EnableMouse(true)
        status:Show()
        ShowOptions(false)
        return
    end
    flash = nil
    status:Hide()
    ShowOptions(true)
end
ns.UpdatePackStatus = UpdateStatus

local PaintLinks   -- (below, where the arrows are laid out)
local Reband      -- (below: the ribbon level with the Packing tab)
function ns.RefreshBankBuddyTop()
    if not frame then return end
    -- (owner, 0.1.370) away from the bank only your bags can be sorted: the runs take items out of the bank
    local atBank = ns.BankOpen()
    local busy = ns.InventoryBusy()
    local packed = ns.PackedLast and ns.PackedLast()
    SetPackLook(atBank)
    for _, b in ipairs(loadouts) do
        local usable = atBank or not RUNS[b.key]
        b:SetEnabled(usable and not busy)
        b:Look(b.key == packed, usable, busy)
    end
    PaintLinks()
    UpdateStatus(0)
end

-- the mini talent tree (owner, 2026-12-18: "top left Questing, an arrow down to raiding; in the middle Crafting, nothing
-- under it; the right column Sending, an arrow down to Selling"): where each option stands, { column, row }, and the
-- arrows between two of them
local PACK_GRID = { quest = { 1, 1 }, raid = { 1, 2 }, craft = { 2, 1 }, mail = { 3, 1 }, sell = { 3, 2 } }
local PACK_LINKS = { { "quest", "raid" }, { "mail", "sell" } }

-- pure: the nodes in a panel w x h for the options `keys` (in PACK_GRID's places): three columns, two rows, the
-- picture of each at the top of its cell (the node frame reaching FRAME_PAD round it) with its name under it; the
-- right column's caption "At the bank" over it; the arrow's room between the rows is what the height leaves, LINK_MIN
-- to LINK_MAX; the block in the middle of what is left under the banner.
-- cells[i] = { x, y, width, height } with y from the panel's top; also links = { { x, y, y2, from, to } } (the
-- line's x, its top and bottom), caption = { x, y } (nil when the bank's column is not there),
-- height.
function ns.PackRows(w, h, keys)
    local inner = math.max(60, w - 2 * BOX_PAD)
    local cw = math.floor(inner / 3)
    local nodeH = FRAME_PAD * 2 + ICON + NAME_GAP + LABEL_H
    local avail = h - TITLE_H - BOX_PAD - CAPTION_H
    local link = math.max(LINK_MIN, math.min(LINK_MAX, avail - 2 * nodeH))
    local block = 2 * nodeH + link
    local top = TITLE_H + CAPTION_H + math.min(6, math.max(0, math.floor((avail - block) / 2)))   -- (owner: not much air at the top)
    local cells, at, caption = {}, {}, nil
    for i, key in ipairs(keys) do
        local g = PACK_GRID[key] or { 1, 1 }
        cells[i] = { x = BOX_PAD + (g[1] - 1) * cw, y = top + (g[2] - 1) * (nodeH + link), width = cw, height = nodeH }
        at[key] = cells[i]
        if key == "mail" or key == "sell" then
            caption = { x = BOX_PAD + 2 * cw + math.floor(cw / 2), y = top - CAPTION_H }
        end
    end
    local links = {}
    for _, l in ipairs(PACK_LINKS) do
        local from, to = at[l[1]], at[l[2]]
        if from and to then
            -- from under the upper node's name to the lower node's frame
            table.insert(links, { x = from.x + math.floor(from.width / 2), y = from.y + from.height - 4,
                y2 = to.y + 2, from = l[1], to = l[2] })
        end
    end
    return { cells = cells, links = links, caption = caption, height = block, link = link }
end

local function LayoutPack()
    if Reband then Reband() end
    local w, h = tonumber((packArea:GetWidth())) or 0, tonumber((packArea:GetHeight())) or 0
    if w < 100 or h < 60 then return end
    local keys = {}
    for i, b in ipairs(loadouts) do keys[i] = b.key end
    local plan = ns.PackRows(w, h, keys)
    for i, b in ipairs(loadouts) do
        local cell = plan.cells[i]
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", packArea, "TOPLEFT", cell.x, -cell.y)
        b:SetSize(cell.width, cell.height)
        b:Size()
    end
    -- the lines between the nodes of a column, on a frame above the nodes' cells
    for i, link in ipairs(packArea.links) do
        local l = plan.links[i]
        link.plan = l
        if l then
            link.line:ClearAllPoints()
            link.line:SetPoint("TOP", packArea.arrows, "TOPLEFT", l.x, -l.y)
            link.line:SetSize(2, math.max(2, l.y2 - l.y))
        end
    end
    local caption = packArea.caption
    packArea.captionWanted = plan.caption ~= nil
    if caption and plan.caption then
        caption:ClearAllPoints()
        caption:SetPoint("CENTER", packArea, "TOPLEFT", plan.caption.x, -(plan.caption.y + CAPTION_H / 2))
    end
    if packArea.optionsShown ~= false then ShowOptions(true) end
end

-- (owner, 2026-12-18: "the arrow does not fit, a plain line only") a plain line between two nodes of a column: yellow when
-- either end is the chosen one, grey else
PaintLinks = function()
    local packed = ns.PackedLast and ns.PackedLast()
    for _, link in ipairs(packArea.links or {}) do
        local l = link.plan
        local lit = l and (l.from == packed or l.to == packed)
        local c = lit and { 1, 0.82, 0.2, 0.95 } or { 0.5, 0.5, 0.53, 0.9 }
        link.line:SetColorTexture(c[1], c[2], c[3], c[4])
        link.line:SetShown(false)   -- (owner, 2026-12-18: no lines between the nodes, only the pictures)
    end
end

-- a one pixel line that is `a` strong at its top and `b` at its foot (a plain line where the client has no gradient)
local function FadeSide(tex, c, top, bottom)
    if tex.SetGradient and CreateColor then
        tex:SetColorTexture(1, 1, 1, 1)
        tex:SetGradient("VERTICAL", CreateColor(c[1], c[2], c[3], bottom), CreateColor(c[1], c[2], c[3], top))
    else
        tex:SetColorTexture(c[1], c[2], c[3], (top + bottom) / 2)
    end
end

-- the panel (owner, 2026-12-18: "the flag of the kinds turned a quarter, fading downwards; a frame along its top and
-- sides, running together with the tab's own rim as the kinds' flags do; the whole lower part has a frame too"): dark,
-- a muted violet (owner: not neon, as the kinds' soft tones) fading
-- from its top down to nothing, the words in the middle of it. The frame lines that meet the tab are laid by
-- `AttachPackFrame` once the tab exists.
local function Box()
    local c = BANNER_COLOR
    -- (owner, 2026-12-18: "a flag like Sell and Send have, fading out to the left, the words in dark violet, bigger, no
    -- description; under it the talent-like pictures on plain grey") the launcher's ribbon: clear on the left, the colour
    -- towards the tab, a line above and below; the window's black marble under it
    -- (owner, 2026-12-18: no tint of our own under the options: the black marble of the window, as under the lists)
    local banner = {}
    banner.band = packArea:CreateTexture(nil, "BACKGROUND", nil, 2)
    banner.band:SetPoint("TOPLEFT", packArea, "TOPLEFT", 0, 0)
    banner.band:SetPoint("TOPRIGHT", packArea, "TOPRIGHT", 0, 0)
    banner.band:SetHeight(BANNER_H)
    local function Band(tex, a)
        if tex.SetGradient and CreateColor then
            tex:SetColorTexture(1, 1, 1, 1)
            tex:SetGradient("HORIZONTAL", CreateColor(c[1], c[2], c[3], 0), CreateColor(c[1], c[2], c[3], a))
        else
            tex:SetColorTexture(c[1], c[2], c[3], a / 2)
        end
    end
    Band(banner.band, 0.3)
    banner.top = packArea:CreateTexture(nil, "BORDER")
    banner.top:SetHeight(1)
    banner.top:SetPoint("TOPLEFT", banner.band, "TOPLEFT")
    banner.top:SetPoint("TOPRIGHT", banner.band, "TOPRIGHT")
    Band(banner.top, 0.9)
    banner.bottom = packArea:CreateTexture(nil, "BORDER")
    banner.bottom:SetHeight(1)
    banner.bottom:SetPoint("BOTTOMLEFT", banner.band, "BOTTOMLEFT")
    banner.bottom:SetPoint("BOTTOMRIGHT", banner.band, "BOTTOMRIGHT")
    Band(banner.bottom, 0.9)
    packArea.banner = banner
    packArea.title = packArea:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    packArea.title:SetPoint("TOPLEFT", packArea, "TOPLEFT", 14, -7)
    packArea.title:SetJustifyH("LEFT")
    packArea.title:SetTextColor(c[1], c[2], c[3])
    packArea.title:SetText("Pack your bags for")
    packArea.about = packArea:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    packArea.about:SetJustifyH("LEFT")
    packArea.about:SetWordWrap(true)
    if packArea.about.SetMaxLines then packArea.about:SetMaxLines(2) end
    packArea.caption = packArea:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    packArea.caption:SetText("")
    packArea.caption:Hide()
    -- the lines between the nodes of a column, on a frame of their own above the cells
    packArea.arrows = CreateFrame("Frame", nil, packArea)
    packArea.arrows:SetAllPoints(packArea)
    packArea.arrows:SetFrameLevel(packArea:GetFrameLevel() + 1)
    packArea.links = {}
    for i = 1, #PACK_LINKS do
        packArea.links[i] = { line = packArea.arrows:CreateTexture(nil, "ARTWORK") }
        packArea.links[i].line:SetColorTexture(0.5, 0.5, 0.53, 0.9)
    end
end

-- (once the Packing tab exists) the panel's top line meets the tab's own rim, as a kind's flag does, and the right edge
-- takes up again a little below the tab (owner, 2026-12-18: no extra frame round the tab)
local function AttachPackFrame(tab)
    local banner = packArea.banner
    if not (banner and tab) then return end
    packArea.tab = tab
    -- (owner, 2026-12-18: "the same flag as Sell's and Keep's: its height, its words on the same line, ending at the window's
    -- edge") the lists' rows are centred on their tabs; the ribbon is as tall as such a row once the launcher has laid one
    -- out, else the tab's height less four; its name starts where theirs do
    local tabH = tonumber((tab:GetHeight()))
    tabH = tabH and math.min(90, math.max(40, tabH)) or 56
    local row = frame and frame.pockets and frame.pockets.kindRows and frame.pockets.kindRows[3]
    local rowH = row and tonumber((row:GetHeight()))
    local bandH = (rowH and rowH > 30 and rowH <= 90) and rowH or (tabH - 4)
    local off = math.max(0, math.floor((tabH - bandH) / 2))
    -- (pixel exact: the ribbon's middle on the tab's middle, as the real frames lie now)
    local tabTop, tabBottom, top = tonumber((tab:GetTop())), tonumber((tab:GetBottom())), tonumber((packArea:GetTop()))
    if tabTop and tabBottom and top then
        off = math.max(0, math.floor(top - (tabTop + tabBottom) / 2 - bandH / 2 + 0.5))
    end
    local x = 14
    local left, mine = row and row.name and tonumber((row.name:GetLeft())), tonumber((packArea:GetLeft()))
    if left and mine then x = math.max(4, left - mine) end
    TITLE_H = math.max(46, off + bandH + 6)
    banner.band:ClearAllPoints()
    banner.band:SetPoint("TOPLEFT", packArea, "TOPLEFT", BAND_LEFT, -off)
    banner.band:SetPoint("TOPRIGHT", packArea, "TOPRIGHT", -2, -off)   -- (packArea reaches 2 px into the tab: the window's edge)
    banner.band:SetHeight(bandH)
    packArea.title:ClearAllPoints()
    packArea.title:SetPoint("TOPLEFT", packArea, "TOPLEFT", x, -(off + 7))
    packArea.about:ClearAllPoints()
    packArea.about:SetPoint("TOPLEFT", packArea.title, "BOTTOMLEFT", 0, -3)
    packArea.about:SetWidth(math.max(60, (tonumber((packArea:GetWidth())) or 300) - x - 10))
end

Reband = function() if packArea and packArea.tab then AttachPackFrame(packArea.tab) end end

local function Picker()
    Box()
    for i, l in ipairs(ns.LOADOUTS) do loadouts[i] = Option(l) end
    table.insert(loadouts, Option(SELL))
    table.insert(loadouts, Option(MAIL))
    -- (they dim while a packing or a sort runs: nothing starts on top of it)
    ns.On("inventoryAction", function() ns.RefreshBankBuddyTop() end)
    status = BuildStatus()
    -- (owner, 2026-12-18) the slot moves each pack needs, on the nodes: planned again a second after the bags, the bank or
    -- the places changed, never while something runs, and only at the bank
    local dirty, last = true, 0
    local function Dirty() dirty = true end
    for _, event in ipairs({ "placesChanged", "inventoryAction", "rulesChanged" }) do ns.On(event, Dirty) end
    packArea:HookScript("OnShow", function() Dirty(); if Reband then Reband() end end)
    packArea:SetScript("OnUpdate", function(_, elapsed)
        UpdateStatus(elapsed)
        if dirty and GetTime() - last > 1 and packArea:IsShown() then
            dirty, last = false, GetTime()
            local counts = ns.PackMoveCounts and ns.PackMoveCounts()
            for _, b in ipairs(loadouts) do b:SetCount(counts and counts[b.key], counts and counts.away) end
        end
    end)
    frame.LayoutPack = LayoutPack
    packArea:SetScript("OnSizeChanged", LayoutPack)
    LayoutPack()
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------

local function VendorSlots()
    local n = 0
    for bag = 0, (NUM_BAG_SLOTS or 4) do
        for slot = 1, (C_Container.GetContainerNumSlots(bag) or 0) do
            local e = ns.PlaceOf(bag, slot)
            if e and e.place == "sell" and e.sellTo == "vendor" then n = n + 1 end
        end
    end
    return n
end

local function FreeText()
    local free, total = ns.FreeSlots()
    local vendor = VendorSlots()
    frame.free:SetText(string.format("|cffffd100Free:|r %d / %d", free, total))
    frame.freeHover.empty, frame.freeHover.vendor = free, vendor
    frame.freeHover:SetAllPoints(frame.free)
    -- (owner, 0.1.369) the bank's own free slots on the icon, Settings > Free slots
    if frame.bankCount and not active then frame.bankCount:Set(nil) end
    if frame.bankCount and active then
        local info = ns.BankFree()
        frame.bankCount:Set(ns.db.showBankFree ~= false and info and info.free or nil, info and info.total, info and info.live)
    end
end

-- what Pack Bags would move: worked out again, then the glows on both sides
local function Preview()
    if ns.UpdatePackPreview then ns.UpdatePackPreview() end
    if ns.RefreshMarks then ns.RefreshMarks() end
end

local function Refresh()
    if not (frame and frame:IsVisible()) then return end
    if ns.UpdatePackPreview then ns.UpdatePackPreview() end
    if ns.RefreshMarks then ns.RefreshMarks() end
    Layout()
    FreeText()
    LayoutBagSlots()   -- (after the free slots' text: the row keeps clear of it)
    frame.sell:Update()
    frame.character:RefreshCharacter(nil)
    ns.RefreshBankBuddyTop()
end

local refreshPending = false
local function QueueRefresh()
    if refreshPending or not (frame and frame:IsVisible()) then return end
    refreshPending = true
    C_Timer.After(0.2, function()
        refreshPending = false
        Refresh()
    end)
end

ns.RefreshBankBuddy = function()
    if frame and frame:IsVisible() then Update() end
end

-- (owner, 0.1.371: "both windows movable") where you left Bank Buddy: its top left in UIParent's
-- units (db.bankPoint), shared by the bank's window and the saved view; nil = where the game puts it
function ns.BankPointOf(f)
    local scale = tonumber((f:GetEffectiveScale())) or 1
    local parent = tonumber((UIParent:GetEffectiveScale())) or 1
    local left, top = tonumber((f:GetLeft())), tonumber((f:GetTop()))
    if not (left and top) then return end
    return { x = left * scale / parent, y = top * scale / parent }
end

function ns.SetBankPoint(f)
    local p = ns.db.bankPoint
    if not p then return false end
    local k = (tonumber((UIParent:GetEffectiveScale())) or 1) / (tonumber((f:GetEffectiveScale())) or 1)
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", p.x * k, p.y * k)
    return true
end

-- after the game places its bank (the panel layout sets its point when panels open or close)
local placing
local function PlaceBank()
    if placing or not active or bank.bagBuddyMoving or not ns.db.bankPoint then return end
    placing = true
    ns.SetBankPoint(bank)
    placing = false
end

function ns.ResetBankPosition()
    ns.db.bankPoint = nil
    -- the game's own place, as it had set it when the bank opened
    local saved = active and original and original.points[bank]
    if saved then
        placing = true
        bank:ClearAllPoints()
        for _, point in ipairs(saved.points) do bank:SetPoint((unpack or table.unpack)(point, 1, 5)) end
        placing = false
    end
    if ns.ResetBankViewPosition then ns.ResetBankViewPosition() end
end

-- the title drags it (a frame of ours over the bank's title bar: at the bank only)
local function DragBar(f)
    local d = CreateFrame("Frame", nil, f)
    d:SetPoint("TOPLEFT", bank, "TOPLEFT", 60, 0)
    d:SetPoint("TOPRIGHT", bank, "TOPRIGHT", -28, 0)
    d:SetHeight(22)
    d:SetFrameLevel(f:GetFrameLevel() + 15)   -- (under the eye beside the title)
    d:EnableMouse(true)
    d:RegisterForDrag("LeftButton")
    d:SetScript("OnDragStart", function()
        if InCombatLockdown() or not active then return end
        bank:SetMovable(true)
        bank.bagBuddyMoving = true
        bank:StartMoving()
    end)
    d:SetScript("OnDragStop", function()
        if not bank.bagBuddyMoving then return end
        bank:StopMovingOrSizing()
        bank.bagBuddyMoving = nil
        -- (the game's layout cache would keep it otherwise; ours is in the settings)
        if bank.SetUserPlaced then pcall(bank.SetUserPlaced, bank, false) end
        ns.db.bankPoint = ns.BankPointOf(bank)
        PlaceBank()
    end)
    return d
end

-- the bank grows by our part; the game sets its width again (switching between the bank and the
-- warband bank, a page tab), so this follows every resize (only the frame's width: the panel layout
-- keeps the game's)
-- (0.1.259: 0.1.251 read our own width back as the bank's after a page tab, and the bank's part
-- doubled) the width the game sets comes from its call; read from the frame only when it is not ours
local widening
local function Widen(given)
    if widening or not active then return end
    local w = tonumber(given) or tonumber((bank:GetWidth())) or 0
    if not wide or math.abs(w - wide) > 1 then base = w end
    if not base or base <= 0 then return end
    wide = base + EXTRA
    widening = true
    bank:SetWidth(wide)
    widening = false
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", bank, "TOPLEFT", base, 0)
    frame:SetPoint("BOTTOMRIGHT", bank, "BOTTOMRIGHT", 0, 0)
    -- the bank's own pieces that sat in its middle or on its right edge: back over its own part
    for _, region in ipairs({ bank:GetRegions() }) do
        if region.GetAtlas and region:GetAtlas() == "bank-divider" then
            SavePoints(region)
            local scale = tonumber((region:GetScale())) or 1
            region:ClearAllPoints()
            region:SetPoint("BOTTOM", bank, "BOTTOMLEFT", base / 2 / scale, 220)
        end
    end
    SavePoints(_G.BankItemSearchBox, true)
    if ns.PlaceBankSearch then ns.PlaceBankSearch(base) end
    local money = _G.BankPanel and _G.BankPanel.MoneyFrame
    if money then
        SavePoints(money)
        money:ClearAllPoints()
        money:SetPoint("BOTTOMRIGHT", bank, "BOTTOMRIGHT", -3, 3)
    end
    ns.UI.FitScreen(bank, original.scale, 80)
    PlaceBank()   -- (after the scale: the point is in the bank's own units)
end

-- the bank's own page tabs under the pockets' kinds, a gap between (owner, 0.1.247): the game hangs
-- its first one on the window's top right corner, the others on it
local TAB_GAP = 32   -- (owner, 0.1.249: ours start 16 higher, the bank's stay where they were)
BankTabsBelow = function()
    if not active then return end
    local pool = bank.bankPageTabPool
    local last = frame and frame.pockets and frame.pockets.lastTab
    if not (pool and pool.EnumerateActive and last) then return end
    -- (owner, 2026-12-18: the pages go around the pack view later; with only one page there is no pager)
    local pages = 0
    for _ in pool:EnumerateActive() do pages = pages + 1 end
    for tab in pool:EnumerateActive() do
        tab:SetShown(pages > 1)
        local _, relative = tab:GetPoint(1)
        if relative == bank then
            SavePoints(tab)
            tab:ClearAllPoints()
            tab:SetPoint("TOPLEFT", last, "BOTTOMLEFT", 0, -TAB_GAP)
        end
    end
end

-- the title: Bank Buddy (owner: not changeable); our logo in the portrait ring
local function Title()
    if not active then return end
    local text = bank.GetTitleText and bank:GetTitleText() or bank.TitleText or _G.BankFrameTitleText
    if not text then return end
    local game = text:GetText()
    if not (game == "Bank Buddy" or (game and game:find("^Bank Buddy %- "))) then
        text:SetText((not game or game == "" or game == _G.BANK) and "Bank Buddy" or ("Bank Buddy - " .. game))
    end
    -- the eye right of the words (the title is centred over the whole window)
    local eye = frame and frame.eye
    if eye then
        local w = tonumber((text:GetStringWidth())) or 80
        eye:ClearAllPoints()
        eye:SetPoint("LEFT", text, "CENTER", w / 2 + 6, 0)
    end
end

local function PortraitTexture()
    return (bank.PortraitContainer and bank.PortraitContainer.portrait) or bank.portrait
        or (bank.GetPortrait and bank:GetPortrait())
end

-- The chosen icon, or Bank Buddy's own icon.
local function Portrait()
    if not active then return end
    local icon = ns.UI.BuddyIcon("bank", "window")
    if icon and bank.SetPortraitToAsset and pcall(bank.SetPortraitToAsset, bank, icon) then return end
    local tex = PortraitTexture()
    if tex and tex.SetTexture then
        tex:SetTexture(icon or ns.UI.PORTRAIT)
        if tex.SetTexCoord then tex:SetTexCoord(0, 1, 0, 1) end
    end
end

-- (owner, 0.1.372) Bag Buddy's own icon window, opened from Bank Buddy's icon
local function PickIcon()
    ns.OpenIconPicker(bank)
end
ns.On("icons", Portrait)

-- (owner, 0.1.368: no right-click menus) a click on the icon picks the icon
local function PortraitButton(f)
    local tex = PortraitTexture()
    if not tex then return end
    local b = CreateFrame("Button", nil, f)
    b:SetAllPoints(tex)
    b:SetFrameLevel(f:GetFrameLevel() + 30)
    b:RegisterForClicks("LeftButtonUp")
    b:SetScript("OnClick", function() GameTooltip:Hide() PickIcon() end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText("Bank Buddy", 1, 1, 1)
        local line = ns.FreeSlotText("bank", ns.BankFree())
        if line then GameTooltip:AddLine(line, 1, 1, 1) end
        GameTooltip:AddLine("<Click to change the icon>", 0.1, 1, 0.1)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
end

-- (Developer Options, for testing the bag slot rows) Bag Buddy and Bank Buddy open together: the
-- game's bag window stays on screen beside Bank Buddy, and opening one opens the other where the game
-- allows it (Bag Buddy's bags only through the game's own secure click, never from our code)
function ns.OpenTogether()
    return ns.db ~= nil and ns.db.devOpenTogether == true and ns.Full() or false
end

-- the game's bag windows out of sight while the bags are here (and back afterwards)
local function HideGameBags(on)
    if on and ns.OpenTogether() then on = false end
    if on then
        if not away then
            away = CreateFrame("Frame")
            away:Hide()
        end
        local list = { _G.ContainerFrameCombinedBags }
        for i = 1, (NUM_CONTAINER_FRAMES or 13) do
            local f = _G["ContainerFrame" .. i]
            -- (the reagent bag's own window lives hidden already, ReagentBag.lua)
            if f and i ~= 6 then table.insert(list, f) end
        end
        for _, f in ipairs(list) do
            if f and f.SetParent and not moved[f] then
                moved[f] = f:GetParent() or UIParent
                f:SetParent(away)
            end
        end
    else
        for f, parent in pairs(moved) do f:SetParent(parent) end
        wipe(moved)
    end
    if ns.RefreshBankButton then ns.RefreshBankButton() end
end

local function RestoreBank()
    if not active then return end
    active = false
    widening = true
    if base then bank:SetWidth(base) end
    bank:SetScale(original.scale)
    bank:SetClampRectInsets((unpack or table.unpack)(original.clampInsets))
    bank:SetClampedToScreen(original.clamped)
    widening = false
    for object, saved in pairs(original.points) do
        object:ClearAllPoints()
        for _, point in ipairs(saved.points) do object:SetPoint((unpack or table.unpack)(point, 1, 5)) end
        if saved.width then object:SetWidth(saved.width) end
    end
    if original.sort then
        original.sort:SetAlpha(original.sortAlpha)
        original.sort:EnableMouse(original.sortMouse)
    end
    local tex = PortraitTexture()
    if tex then
        if original.portraitAtlas then
            tex:SetAtlas(original.portraitAtlas)
        else
            tex:SetTexture(original.portrait)
        end
        if original.portraitCoords then
            tex:SetTexCoord((unpack or table.unpack)(original.portraitCoords))
        end
    end
    if bank.SetTitle and original.title then bank:SetTitle(original.title) end
    if bank.SetMovable then bank:SetMovable(original.movable and true or false) end
    bank.bagBuddyMoving = nil
    original = nil
end

-- an inset like the bank's own (its border and the shadows along its edges). plain: the border only
-- (owner, 0.1.378: a shadow showed through the picker's low box)
local function Inset(parent, plain)
    local ok, inset = pcall(CreateFrame, "Frame", nil, parent, "NineSlicePanelTemplate")
    if not ok or not inset then return CreateFrame("Frame", nil, parent) end
    -- (0.1.260: the template fills its parent; the picker's inset kept that top and its icons sat at
    -- the top of the pockets) the caller anchors it
    inset:ClearAllPoints()
    if NineSliceUtil and NineSliceUtil.ApplyLayoutByName then
        pcall(NineSliceUtil.ApplyLayoutByName, inset, "InsetFrameTemplate")
    end
    if plain then return inset end
    local shadowOk, shadows = pcall(CreateFrame, "Frame", nil, inset, "BankPanelEdgeShadowTemplate")
    if shadowOk and shadows then
        -- (the template's top corners hang 22 below its top, under the bank's title: moved up so
        -- they sit 2 inside the inset's top edge, as its bottom ones sit 2 inside its bottom)
        shadows:ClearAllPoints()
        shadows:SetPoint("TOPLEFT", inset, "TOPLEFT", 0, SHADOW_TOP - 2)
        shadows:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", 0, 0)
        inset.shadows = shadows
    end
    return inset
end

function ns.BrowseBankCharacter(key)
    if not key or key == ns.CharKey() or not ns.BankOpen() then return end
    if ns.PackBusy() or ns.InventoryBusy() then ns.Print("wait for the current inventory action to finish first."); return end
    if not HideUIPanel then ns.Print("close the bank before viewing another character."); return end
    InvalidateLiveReview()
    ns.RememberBank()
    HideUIPanel(_G.BankFrame)
    if ns.BankOpen() then ns.Print("close the bank before viewing another character."); return end
    HideGameBags(false)
    ns.ShowItems(key, "char")
end

local function Create()
    local f = CreateFrame("Frame", "BagBuddyBankBuddy", bank)
    frame = f
    f:SetFrameLevel(bank:GetFrameLevel() + 2)

    -- the middle: "Your bags", the slots, your bag slots
    mid = CreateFrame("Frame", nil, f)
    mid:SetPoint("TOPLEFT", 0, 0)
    mid:SetPoint("BOTTOMLEFT", 0, 0)
    mid:SetWidth(BAGS_W)
    local character = ns.BankCharacterHeader(mid, ns.BrowseBankCharacter)
    character:SetPoint("TOPLEFT", PAD, -2)
    character:SetWidth(BAGS_W - 110)
    character:RefreshCharacter(nil)
    f.character = character
    local filters = ns.UI.Button(mid, "Filters", 72, 22)
    filters:SetPoint("TOPRIGHT", -PAD, -2)
    filters:SetScript("OnClick", function(self)
        local epoch, bankType, key = liveEpoch, ns.ActiveBankType(), ns.CharKey()
        local function Current()
            return f:IsShown() and ns.BankOpen() and liveEpoch == epoch
                and ns.ActiveBankType() == bankType and ns.CharKey() == key
        end
        ns.BankGearFilterMenu(self, liveFilters, key, function()
            InvalidateLiveReview()
            ns.RefreshMarks()
        end, function()
            local entries = LiveGearEntries()
            local revision = liveRevision
            C_Timer.After(0, function()
                local function ReviewCurrent() return Current() and revision == liveRevision end
                if ReviewCurrent() then ns.OpenLiveDungeonReview(liveFilters, entries, ReviewCurrent) end
            end)
        end, Current)
    end)
    ns.UI.Tooltip(filters, { "Gear filters", "Highlight matching gear on this bank page. Class filters match only classes listed on the item." })
    f.filters = filters
    f:HookScript("OnHide", ChangeLiveContext)
    -- (the bank bag beside the backpack is lit while it is open)
    f:HookScript("OnShow", function() if ns.RefreshBankButton then ns.RefreshBankButton() end end)
    f:HookScript("OnHide", function() if ns.RefreshBankButton then ns.RefreshBankButton() end end)
    local inset = Inset(mid)
    inset:SetPoint("TOPLEFT", 0, -21)
    inset:SetPoint("BOTTOMRIGHT", 0, BAR)
    inset:SetFrameLevel(mid:GetFrameLevel())
    -- the eye: show what Pack Bags would move
    -- (owner, 0.1.352: beside the window's title, it is about the whole window; placed by Title)
    local eye = CreateFrame("Button", nil, f)
    eye:SetSize(16, 16)
    eye:SetFrameLevel(f:GetFrameLevel() + 20)
    eye.tex = eye:CreateTexture(nil, "ARTWORK")
    eye.tex:SetAllPoints()
    eye.tex:SetTexture("Interface\\Icons\\Spell_Holy_MindVision")
    eye.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    eye:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    function eye:Paint()
        local on = ns.db.showMoves
        self.tex:SetDesaturated(not on)
        self.tex:SetAlpha(on and 1 or 0.5)
    end
    eye:SetScript("OnClick", function(self)
        ns.db.showMoves = not ns.db.showMoves
        ns.Fire("settings")
        self:GetScript("OnEnter")(self)
    end)
    eye:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Show what a pack moves")
        GameTooltip:AddLine(ns.db.showMoves and "On: a gold glow on what would go between your bags and the bank. Click: off."
            or "Off. Click: a gold glow on what would go between your bags and the bank.", 1, 1, 1, true)
        if ns.db.showMoves then
            GameTooltip:AddLine("Only planned moves glow; space or bank restrictions may leave items behind.", 1, 1, 1, true)
            local note = ns.PackPreviewNote and ns.PackPreviewNote()
            if note then GameTooltip:AddLine(note, 1, 0.6, 0.2, true) end
        end
        GameTooltip:Show()
    end)
    eye:SetScript("OnLeave", function() GameTooltip:Hide() end)
    eye:Paint()
    f.eye = eye
    f.free = mid:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.free:SetJustifyH("RIGHT")   -- (placed beside the bag slots, LayoutBagSlots)
    f.freeHover = CreateFrame("Frame", nil, mid)
    f.freeHover:SetAllPoints(f.free)
    f.freeHover:EnableMouse(true)
    f.freeHover:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Free bag slots")
        GameTooltip:AddDoubleLine("Empty", tostring(self.empty or 0), 1, 0.82, 0, 1, 1, 1)
        GameTooltip:AddDoubleLine("To sell at a vendor", tostring(self.vendor or 0), 1, 0.82, 0, 1, 1, 1)
        GameTooltip:AddDoubleLine("After selling", tostring((self.empty or 0) + (self.vendor or 0)), 1, 0.82, 0, 1, 1, 1)
        GameTooltip:Show()
    end)
    f.freeHover:SetScript("OnLeave", function() GameTooltip:Hide() end)
    box = CreateFrame("Frame", nil, mid)
    box:SetPoint("TOPLEFT", PAD, -TOP)
    box:SetPoint("BOTTOMRIGHT", -PAD, BOTTOM)
    area = CreateFrame("Frame", nil, box)
    area:SetPoint("TOP", box, "TOP", 0, 0)
    box:SetScript("OnSizeChanged", function() if f:IsVisible() then Layout() end end)
    local divider = mid:CreateTexture(nil, "ARTWORK")
    if ns.SetAtlas(divider, "bank-divider", true) then
        divider:SetScale(0.48)
        divider:SetPoint("BOTTOM", mid, "BOTTOM", 0, 220)
    end

    -- the right: the pockets, their kinds as side tabs on the window's edge
    local p = CreateFrame("Frame", nil, f)
    p:SetPoint("TOPRIGHT", 0, 0)
    p:SetPoint("BOTTOMRIGHT", 0, 0)
    p:SetWidth(POCKETS_W)
    p.width = POCKETS_W
    ns.UI.Page(p, {})
    p.toolbar:Hide()
    p.body:ClearAllPoints()
    p.body:SetPoint("TOPLEFT", 0, -21)
    p.body:SetPoint("BOTTOMRIGHT", -2, BAR + 2)   -- (0.1.291: no footer: New list is in the list)
    p.footer:ClearAllPoints()
    p.footer:SetPoint("BOTTOMLEFT", 6, BAR + 7)
    p.footer:SetPoint("BOTTOMRIGHT", -8, BAR + 7)
    -- the pack options (owner, 2026-12-18): a box from the Packing tab's top down to the column's foot, from the
    -- list's left edge to the tab, on the Home screen only (placed once the pockets have made the tab)
    packArea = CreateFrame("Frame", nil, p)
    packArea:SetFrameLevel(p:GetFrameLevel() + 20)
    Picker()
    -- (owner, 2026-12-18: "the Home screen: the kinds on top, the pack list right under them; a kind open (edit) has the
    -- whole column, the pack list gone; the tab again and it is Home again") the pockets tell which is showing
    p.onKind = function(kind) packArea:SetShown(kind == nil and p.packTab ~= nil) end
    -- (the launcher has laid its rows: the ribbon takes their height)
    p.onRows = function() if p.packTab then AttachPackFrame(p.packTab); if frame and frame.LayoutPack then frame.LayoutPack() end end end
    ns.PocketPanel(p, true, bank)
    if p.packTab then
        AttachPackFrame(p.packTab)
        packArea:SetPoint("TOPRIGHT", p.packTab, "TOPLEFT", 2, 0)
        packArea:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 2, BAR + 2)
    else
        packArea:Hide()
    end
    ns.HookPockets()
    f.pockets = p
    -- (the open kind's items get a border, PocketTab.lua; none once the bank closes)
    p:SetScript("OnHide", function() ns.SetPocketKind(nil) end)

    -- bottom left: the money after selling, as on the bags (owner, 0.1.266: no boxes, the rest in
    -- its tooltip)
    f.sell = ns.SellAllWidget(f)
    f.sell:SetPoint("BOTTOMLEFT", bank, "BOTTOMLEFT", 18, 9)
    f.sell:SetFrameLevel(f:GetFrameLevel() + 10)
    f.sell:Update()

    for _, event in ipairs({ "BAG_UPDATE_DELAYED", "ITEM_LOCK_CHANGED", "BAG_UPDATE_COOLDOWN",
        "INVENTORY_SEARCH_UPDATE", "BAG_CONTAINER_UPDATE", "PLAYERBANKSLOTS_CHANGED", "PLAYER_MONEY" }) do
        pcall(f.RegisterEvent, f, event)
    end
    f:SetScript("OnEvent", function(_, event)
        if active and (event == "BAG_UPDATE_DELAYED" or event == "BAG_CONTAINER_UPDATE" or event == "PLAYERBANKSLOTS_CHANGED") then
            ChangeLiveContext()
        end
        if event == "ITEM_LOCK_CHANGED" or event == "BAG_UPDATE_COOLDOWN" or event == "INVENTORY_SEARCH_UPDATE" then
            Update()
        elseif event == "PLAYER_MONEY" then
            f.sell:Update()
        else
            QueueRefresh()
        end
    end)
    -- (away the gear review is the saved view's: a bag change must not close it)
    ns.On("placesChanged", function()
        if f:IsVisible() then
            if active then InvalidateLiveReview() end
            QueueRefresh()
        end
    end)
    ns.On("settings", function()
        if f:IsVisible() then
            Preview()
            Update()
            FreeText()
            f.eye:Paint()
            p:RefreshPockets()
        end
    end)
    ns.On("rulesChanged", function()
        if f:IsVisible() then
            if active then InvalidateLiveReview() end
            QueueRefresh()
        end
    end)
    -- (owner, 0.1.383) the keyring at the end of the bag slot row shows or hides the keys
    ns.On("keyring", function() if f:IsVisible() then QueueRefresh() end end)
    return f
end

-- built once, at the bank or away from it (the bank's frame is always there)
local buildFailed   -- (said once: the saved view asks on every refresh)
local function Ensure()
    bank = bank or _G.BankFrame
    if frame then return true end
    if not bank or buildFailed then return false end
    local ok, err = pcall(Create)
    if not ok then
        frame, buildFailed = nil, true
        ns.Print("could not build Bank Buddy: " .. tostring(err))
        return false
    end
    return true
end

-- the parts that sit on the bank's own window (its title, icon, bottom left, the live filters): at
-- the bank only; away the saved view has its own
function LivePieces(on)
    frame.character:SetShown(on)
    frame.filters:SetShown(on)
    frame.sell:SetShown(on)
    frame.eye:SetShown(on)
    if frame.portraitButton then frame.portraitButton:SetShown(on) end
    if frame.dragBar then frame.dragBar:SetShown(on) end
    if frame.bankCount and not on then frame.bankCount:Set(nil) end
end

-- (owner, 0.1.370) away from the bank: the middle and the right in the saved view of your bank,
-- left = the width of its bank part; nil gives them back to the bank. Returns what the view lines
-- up with (nil when it cannot host).
function ns.HostBankBuddy(host, left)
    if not host then
        if not hosted then return end
        hosted = nil
        frame:Hide()
        HideGameBags(false)
        frame:SetParent(bank)
        frame:SetFrameStrata(bank:GetFrameStrata())
        frame:SetFrameLevel(bank:GetFrameLevel() + 2)
        ns.PocketTabsOn(frame.pockets, bank)
        return
    end
    if active or ns.BankOpen() or not Ensure() then return end
    if hosted ~= host then
        hosted = host
        frame:SetParent(host)
        frame:SetFrameStrata(host:GetFrameStrata())
        frame:SetFrameLevel(host:GetFrameLevel() + 2)
        frame:ClearAllPoints()
        frame:SetPoint("TOPLEFT", host, "TOPLEFT", left, 0)
        frame:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", 0, 0)
        ns.PocketTabsOn(frame.pockets, host)
        LivePieces(false)
        HideGameBags(true)
        frame:Show()
        Refresh()
        frame.pockets:RefreshPockets()
    end
    return { mid = mid, midWidth = BAGS_W, lastTab = frame.pockets.lastTab, pockets = frame.pockets }
end
ns.BANK_BUDDY_EXTRA, ns.BANK_BUDDY_PAD = EXTRA, PAD

function ns.OpenBankBuddy()
    bank = _G.BankFrame
    if not (bank and ns.BankOpen()) then return end
    if hosted and ns.CloseBankView then ns.CloseBankView() end
    if hosted then ns.HostBankBuddy(nil) end
    buildFailed = nil   -- (at the bank it tries again)
    if not Ensure() then return end
    if not hooked then
        hooked = true
        if bank.SetTitle then hooksecurefunc(bank, "SetTitle", Title) end
        -- (owner, 0.1.251: a click on a bank page tab gave the bank its own width back) whatever sets
        -- its size, ours follows
        hooksecurefunc(bank, "SetWidth", function(_, w) Widen(w) end)
        hooksecurefunc(bank, "SetSize", function(_, w) Widen(w) end)
        -- (owner, 0.1.371) where you left it, again after every place the game gives it
        hooksecurefunc(bank, "SetPoint", PlaceBank)
        if bank.RefreshPageTabs then
            hooksecurefunc(bank, "RefreshPageTabs", function() BankTabsBelow(); ChangeLiveContext() end)
        end
        local panel = _G.BankPanel
        if panel then
            for _, method in ipairs({ "GenerateItemSlotsForSelectedTab", "Reset" }) do
                if type(panel[method]) == "function" then hooksecurefunc(panel, method, ChangeLiveContext) end
            end
        end
        if EventRegistry and EventRegistry.RegisterCallback then
            for _, event in ipairs({ "BankPanelMixin.TriggerSetTabEffects", "BankPanelMixin.PageInfoChanged" }) do
                EventRegistry:RegisterCallback(event, ChangeLiveContext, frame)
            end
        end
        bank:HookScript("OnShow", function() Portrait() Title() end)
        bank:HookScript("OnHide", function()
            visit = visit + 1
            ChangeLiveContext()
            HideGameBags(false)
            RestoreBank()
        end)
        UIParent:HookScript("OnSizeChanged", function()
            if active then
                ns.UI.FitScreen(bank, original.scale, 80)
                PlaceBank()
            end
        end)
    end
    if not active then
        local sort = _G.BankPanel and _G.BankPanel.AutoSortButton
        local tex = PortraitTexture()
        local title = bank.GetTitleText and bank:GetTitleText() or bank.TitleText or _G.BankFrameTitleText
        original = { points = {}, scale = bank:GetScale(), sort = sort,
            sortAlpha = sort and sort:GetAlpha(), sortMouse = sort and sort:IsMouseEnabled(),
            portrait = tex and tex:GetTexture(), portraitAtlas = tex and tex:GetAtlas(),
            portraitCoords = tex and { tex:GetTexCoord() }, title = title and title:GetText(),
            clamped = bank:IsClampedToScreen(), clampInsets = { bank:GetClampRectInsets() } }
        active = true
        SavePoints(bank)
        bank:SetClampRectInsets(-40, 40, 0, 0)
        bank:SetClampedToScreen(true)
        original.movable = bank:IsMovable()
    end
    -- the game's sort button: Pack Bags is ours now (it stays in place, invisible and not clickable)
    local sort = _G.BankPanel and _G.BankPanel.AutoSortButton
    if sort then
        sort:SetAlpha(0)
        sort:EnableMouse(false)
    end
    Widen()
    BankTabsBelow()
    Portrait()
    if not frame.portraitDone then
        frame.portraitDone = true
        frame.portraitButton = PortraitButton(frame)
        frame.dragBar = DragBar(frame)
        local tex = PortraitTexture()
        if tex then frame.bankCount = ns.UI.FreeCount(frame, tex) end
    end
    LivePieces(true)
    Title()
    HideGameBags(true)
    frame:Show()
    Refresh()
    frame.pockets:RefreshPockets()
end

-- Bank Buddy is open: at the bank, or as you last saw it
function ns.BankBuddyShown()
    return (frame ~= nil and frame:IsVisible() == true) or (ns.BankViewShown and ns.BankViewShown()) or false
end

-- (owner, 0.1.361) the bank bag beside the backpack: Bank Buddy open or closed, at the bank the live
-- one (closing it closes the bank, as the game's own close button does), else as you last saw it
function ns.ToggleBankBuddy()
    if ns.BankOpen() then
        if frame and frame:IsVisible() and HideUIPanel then
            HideUIPanel(_G.BankFrame)
        else
            ns.CloseBankView()
            ns.OpenBankBuddy()
        end
        return
    end
    ns.ToggleBankView()
end

-- Bank Buddy closed, whichever is open: at the bank the bank (as its own close button does; not in
-- combat: the game refuses an addon showing or hiding a panel then), else the saved view
function ns.CloseBankBuddy()
    if ns.BankOpen() then
        if InCombatLockdown() then return end
        if frame and frame:IsShown() and HideUIPanel then HideUIPanel(_G.BankFrame) end
    elseif ns.CloseBankView then
        ns.CloseBankView()
    end
end

-- the close button of the Bank Buddy on screen (the bank's own at the bank), nil when none is
function ns.BankBuddyCloseButton()
    local win
    if ns.BankOpen() then
        win = frame and frame:IsVisible() and _G.BankFrame or nil
    elseif ns.BankViewShown and ns.BankViewShown() then
        win = _G.BagBuddyBankView
    end
    if not win then return nil end
    local name = win.GetName and win:GetName()
    return win.CloseButton or (name and _G[name .. "CloseButton"]) or nil
end

-- (Developer Options) the bags were opened: Bank Buddy as you last saw your bank opens beside them,
-- a frame later (after a click on Bank Buddy's own bag has opened it). At the bank the game's bank
-- and Bank Buddy are already open; never in combat (owner, 0.1.388: they close together too,
-- ns.CloseWithBags; Bank Buddy's own close button and bag close the bags with the game's click, Widget.lua)
function ns.FollowBags()
    if not ns.OpenTogether() or ns.BankOpen() or ns.BankBuddyShown() then return end
    C_Timer.After(0, function()
        if not ns.OpenTogether() or ns.BankOpen() or ns.BankBuddyShown() then return end
        if InCombatLockdown() or not (ns.BagWindowShown and ns.BagWindowShown()) then return end
        ns.ShowItems(nil, "char")
    end)
end

-- the bags are open (shown, even while the whole interface is hidden or they wait out of sight)
local function BagsOpen()
    local combined = _G.ContainerFrameCombinedBags
    if combined and combined:IsShown() then return true end
    local first = _G.ContainerFrame1
    return first ~= nil and first:IsShown() == true and first.GetID ~= nil and first:GetID() == 0
end

-- (Developer Options, owner 0.1.388) the bags were closed: Bank Buddy closes too, a frame later and
-- only when they are still shut (the saved view in combat as well, it is ours; the bank not:
-- ns.CloseBankBuddy). Nothing here opens or closes the bags, so nothing goes back and forth
function ns.CloseWithBags()
    if not ns.OpenTogether() or not ns.BankBuddyShown() then return end
    C_Timer.After(0, function()
        if not ns.OpenTogether() or BagsOpen() or not ns.BankBuddyShown() then return end
        ns.CloseBankBuddy()
    end)
end

ns.On("loaded", function()
    if not ns.Full() then return end
    for _, name in ipairs({ "ContainerFrameCombinedBags", "ContainerFrame1" }) do
        local f = _G[name]
        if f and f.HookScript then
            f:HookScript("OnShow", function() ns.FollowBags() end)
            f:HookScript("OnHide", function() ns.CloseWithBags() end)
        end
    end
    -- the setting changed while Bank Buddy shows your bags: the game's bag window back (on) or away
    ns.On("settings", function()
        if frame and frame:IsVisible() then HideGameBags(true) end
    end)
    local events = CreateFrame("Frame")
    events:RegisterEvent("BANKFRAME_OPENED")
    events:RegisterEvent("BANKFRAME_CLOSED")
    for _, event in ipairs({ "UI_SCALE_CHANGED", "DISPLAY_SIZE_CHANGED" }) do pcall(events.RegisterEvent, events, event) end
    events:SetScript("OnEvent", function(_, event)
        if event == "BANKFRAME_OPENED" then
            visit = visit + 1
            local currentVisit = visit
            ns.CloseBankView()
            -- after the game has opened its bank (and its bags)
            C_Timer.After(0, function()
                if visit == currentVisit and ns.BankOpen() then ns.OpenBankBuddy() end
            end)
        elseif event == "BANKFRAME_CLOSED" then
            visit = visit + 1
            ChangeLiveContext()
            HideGameBags(false)
            if frame then frame:Hide() end
            RestoreBank()
            -- (Developer Options) bags you had opened before the bank stay open (the game closes only
            -- the ones it opened): your bank as you last saw it beside them again
            if ns.OpenTogether() then C_Timer.After(0, ns.FollowBags) end
        elseif active then
            ns.UI.FitScreen(bank, original.scale, 80)
            PlaceBank()
        end
    end)
end)
