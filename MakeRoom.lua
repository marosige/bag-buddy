--[[
Bag Buddy - "Make room": a list of what to throw away first when the bags are full and there is no
vendor around (a dungeon run). Nothing is ticked, you choose; deleting is for good, after a confirmation.

The order (what goes first), then cheapest bag slot first inside each group:
  1 Junk              grey items
  2 Outdated          consumables whose level requirement is far below your level (cheap)
  3 Can't use         gear the tooltip shows in red (armor type or weapon you can't use, wrong class ...)
  4 Not an upgrade    gear whose item level is not above what you wear in that slot
  5 Low value         everything else that sells for something
  6 Could be upgrade  gear above what you wear (or for an empty slot): last, so you think twice
A slot counts for the vendor value of the WHOLE stack: one item worth 5c goes before a stack of 20 worth
3c each, because the stack makes more money per slot.
Never listed: quest items, keys, bags, reagents, ammo, glyphs, pets, the Hearthstone, other misc items,
epic gear, items that can't be sold (their worth is unknown), locked slots, items you told "Keep".
]]

local ADDON, ns = ...

local TIER_COLOR = { "ff9d9d9d", "ffffd100", "ffff9a3c", "ffffd100", "ffffffff", "ffff6060" }
local NEVER_CLASS = {
    [1] = true,   -- container
    [5] = true,   -- reagent
    [6] = true,   -- projectile (ammo)
    [12] = true,  -- quest
    [13] = true,  -- key
    [16] = true,  -- glyph
    [17] = true,  -- battle pet
    [18] = true,  -- WoW token
}
local NOT_GEAR = { INVTYPE_BAG = true, INVTYPE_AMMO = true, INVTYPE_TABARD = true, INVTYPE_BODY = true, INVTYPE_QUIVER = true, [""] = true }
local HEARTHSTONE = 6948
local OUTDATED_GAP = 15   -- a consumable that needs a level this far below yours

---------------------------------------------------------------------------
-- The verdict on one item (pure)
-- it = { itemID, count, quality, sell (one item, copper), classID, equipLoc, ilvl, minLevel,
--        equippedIlvl (what you wear in that slot; nil = an empty slot), unusable (red tooltip text) },
-- ctx = { level }
-- Returns { tier, reason } or nil.
---------------------------------------------------------------------------
function ns.JudgeRoom(it, ctx)
    if NEVER_CLASS[it.classID] or it.itemID == HEARTHSTONE then return nil end
    if it.quality == 0 then
        return { tier = 1, reason = "Junk: grey items are only good for the vendor." }
    end
    if it.quality >= 4 or it.classID == 15 then return nil end
    if (it.sell or 0) <= 0 then return nil end   -- can't be sold: we can't tell what it is worth

    local gear = (it.classID == 2 or it.classID == 4) and not NOT_GEAR[it.equipLoc or ""]
    if gear and it.unusable then
        return { tier = 3, reason = "You can't use it: " .. it.unusable .. "." }
    end
    if gear and it.ilvl then
        if it.equippedIlvl and it.ilvl <= it.equippedIlvl then
            return { tier = 4, reason = string.format("Not an upgrade: item level %d, you wear %d in this slot.", it.ilvl, it.equippedIlvl) }
        end
        return { tier = 6, reason = it.equippedIlvl
            and string.format("Could be an upgrade: item level %d, you wear %d in this slot.", it.ilvl, it.equippedIlvl)
            or string.format("Could be an upgrade: item level %d, the slot is empty.", it.ilvl) }
    end
    if it.classID == 0 and (it.minLevel or 0) > 0 and it.minLevel + OUTDATED_GAP <= (ctx.level or 1) then
        return { tier = 2, reason = string.format("Outdated: needs level %d, you are %d.", it.minLevel, ctx.level) }
    end
    return { tier = 5, reason = "Low value for the space it takes." }
end

-- the order of the list: group, then the value of the whole slot, then item level
function ns.RoomLess(a, b)
    if a.tier ~= b.tier then return a.tier < b.tier end
    if a.value ~= b.value then return a.value < b.value end
    if (a.ilvl or 0) ~= (b.ilvl or 0) then return (a.ilvl or 0) < (b.ilvl or 0) end
    if a.bag ~= b.bag then return a.bag < b.bag end
    return a.slot < b.slot
end

---------------------------------------------------------------------------
-- Facts from the game
---------------------------------------------------------------------------

local SLOTS = {
    INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_CHEST = { 5 }, INVTYPE_ROBE = { 5 },
    INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 }, INVTYPE_FEET = { 8 }, INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 },
    INVTYPE_FINGER = { 11, 12 }, INVTYPE_TRINKET = { 13, 14 }, INVTYPE_CLOAK = { 15 },
    INVTYPE_WEAPON = { 16, 17 }, INVTYPE_2HWEAPON = { 16 }, INVTYPE_WEAPONMAINHAND = { 16 },
    INVTYPE_WEAPONOFFHAND = { 17 }, INVTYPE_SHIELD = { 17 }, INVTYPE_HOLDABLE = { 17 },
    INVTYPE_RANGED = { 18 }, INVTYPE_RANGEDRIGHT = { 18 }, INVTYPE_THROWN = { 18 }, INVTYPE_RELIC = { 18 },
}

local function ItemLevel(link)
    local level = C_Item.GetDetailedItemLevelInfo and C_Item.GetDetailedItemLevelInfo(link)
    if not level then level = select(4, C_Item.GetItemInfo(link)) end
    return type(level) == "number" and level > 0 and level or nil
end

-- the lowest item level you wear in the slots this item goes to; nil when one of them is empty
local function EquippedIlvl(equipLoc)
    local slots = SLOTS[equipLoc]
    if not slots then return nil end
    local lowest
    for _, slot in ipairs(slots) do
        local link = GetInventoryItemLink("player", slot)
        local level = link and ItemLevel(link)
        if not level then return nil end
        lowest = lowest and math.min(lowest, level) or level
    end
    return lowest
end

-- The first red line of the item's tooltip that is not a level requirement: what the game itself shows
-- as "you can't use this" (armor type, weapon type, other class ...). A level requirement means "not yet".
local function UnusableText(bag, slot)
    if not (C_TooltipInfo and C_TooltipInfo.GetBagItem) then return nil end
    local ok, data = pcall(C_TooltipInfo.GetBagItem, bag, slot)
    if not ok or not data then return nil end
    if TooltipUtil and TooltipUtil.SurfaceArgs then pcall(TooltipUtil.SurfaceArgs, data) end
    local levelPrefix = ITEM_MIN_LEVEL and ITEM_MIN_LEVEL:match("^(.-)%%") or "Requires Level"
    local function Red(c) return c and c.r and c.r > 0.9 and c.g < 0.3 and c.b < 0.3 end
    for i, line in ipairs(data.lines or {}) do
        if i > 1 then
            if TooltipUtil and TooltipUtil.SurfaceArgs then pcall(TooltipUtil.SurfaceArgs, line) end
            for _, side in ipairs({ { line.leftText, line.leftColor }, { line.rightText, line.rightColor } }) do
                local text = side[1]
                if type(text) == "string" and text ~= "" and Red(side[2]) and not text:find(levelPrefix, 1, true) then
                    return text
                end
            end
        end
    end
    return nil
end

ns.UnusableText, ns.EquippedIlvl = UnusableText, EquippedIlvl

-- free and total slots in the carried bags
function ns.FreeSlots()
    local free, total = 0, 0
    for bag = 0, (NUM_BAG_SLOTS or 4) do
        local n = C_Container.GetContainerNumSlots(bag) or 0
        total = total + n
        if n > 0 then free = free + (C_Container.GetContainerNumFreeSlots(bag) or 0) end
    end
    return free, total
end

function ns.FindRoom()
    local list = {}
    local keep = ns.db and ns.db.keep or {}
    local ctx = { level = UnitLevel("player") }
    for bag = 0, (NUM_BAG_SLOTS or 4) do
        for slot = 1, (C_Container.GetContainerNumSlots(bag) or 0) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            local note = info and info.itemID and ns.NOTES and ns.NOTES[info.itemID]
            if info and info.itemID and not ns.IsLocked(bag, slot) and not keep[info.itemID]
                and not (note and note.verdict == "keep") then
                local link = info.hyperlink or ("item:" .. info.itemID)
                local _, _, quality, _, minLevel, itemType, subType, _, equipLoc, _, sell, classID = C_Item.GetItemInfo(link)
                if classID then
                    local count = info.stackCount or 1
                    local it = {
                        itemID = info.itemID, count = count, quality = info.quality or quality or 1,
                        sell = sell or 0, classID = classID, equipLoc = equipLoc or "",
                        minLevel = minLevel, ilvl = ItemLevel(link),
                    }
                    if SLOTS[it.equipLoc] and (classID == 2 or classID == 4) then
                        it.unusable = UnusableText(bag, slot)
                    end
                    if it.ilvl and SLOTS[it.equipLoc] then it.equippedIlvl = EquippedIlvl(it.equipLoc) end
                    local verdict = ns.JudgeRoom(it, ctx)
                    if verdict then
                        local facts = {}
                        if it.ilvl and SLOTS[it.equipLoc] then table.insert(facts, "Item level " .. it.ilvl) end
                        local qname = _G["ITEM_QUALITY" .. it.quality .. "_DESC"]
                        if qname then table.insert(facts, qname) end
                        if type(subType) == "string" and subType ~= "" then
                            table.insert(facts, subType)
                        elseif type(itemType) == "string" then
                            table.insert(facts, itemType)
                        end
                        if info.isBound then
                            table.insert(facts, ITEM_SOULBOUND or "Soulbound")
                        elseif SLOTS[it.equipLoc] and it.quality >= 2 then
                            table.insert(facts, "Not soulbound: you could sell it to a player")
                        end
                        table.insert(list, {
                            tier = verdict.tier, reason = verdict.reason, meta = table.concat(facts, "  -  "),
                            bag = bag, slot = slot, itemID = info.itemID, link = link,
                            icon = info.iconFileID, count = count, sell = it.sell, value = it.sell * count,
                            ilvl = it.ilvl, note = note and note.note,
                            source = ns.ItemSource(info.itemID),
                        })
                    end
                end
            end
        end
    end
    table.sort(list, ns.RoomLess)
    return list
end

---------------------------------------------------------------------------
-- The window (same look as the review of unneeded items)
---------------------------------------------------------------------------

local ROW_H, ROW_W = 88, 494
local BUYBACK_SLOTS = 12
local TEXT_W = 300
local ICON_PATH = "Interface\\AddOns\\BagBuddy\\portrait.tga"   -- zoomed out for the round frame
local INTRO = "What to drop first, in this order: junk, outdated consumables, gear you can't use, gear that is not an upgrade, then the least valuable per bag slot. Nothing is ticked: you choose."
local window, rows, entries = nil, {}, {}
local checked = {}   -- "bag:slot:itemID" -> true

local function Key(e) return e.bag .. ":" .. e.slot .. ":" .. e.itemID end

local function CheckedEntries()
    local out = {}
    for _, e in ipairs(entries) do
        if checked[Key(e)] then table.insert(out, e) end
    end
    return out
end

local function Summary()
    local chosen = CheckedEntries()
    local worth = 0
    for _, e in ipairs(chosen) do worth = worth + e.value end
    local free, total = ns.FreeSlots()
    local text = string.format("Free slots: %d of %d", free, total)
    if #chosen > 0 then
        text = text .. string.format("  >  |cff40c040%d|r after dropping the %d ticked", free + #chosen, #chosen)
        if worth > 0 then text = text .. "  (" .. ns.Money(worth) .. " at a vendor)" end
    end
    return text, #chosen
end

local function UpdateButton()
    if not window then return end
    local text, n = Summary()
    window.summary:SetText(text)
    window.delete:SetText((ns.MerchantOpen() and "Sell selected (" or "Delete selected (") .. n .. ")")
    window.delete:SetEnabled(n > 0 and not ns.IsDeleting())
end

local function ShowLink(e)
    local box = window and window.link
    if not (box and e) then return end
    box.url = "https://www.wowhead.com/classic/item=" .. e.itemID
    box:SetText(box.url)
    box:SetCursorPosition(0)
    box:SetFocus()
    box:HighlightText()
end

local function ReleaseLink()
    local box = window and window.link
    if not box or box:IsMouseOver() then return end
    for _, row in ipairs(rows) do
        if row:IsShown() and row:IsMouseOver() then return end
    end
    box:ClearFocus()
end

local function Row(i)
    if rows[i] then return rows[i] end
    local row = CreateFrame("Frame", nil, window.content)
    row:SetHeight(ROW_H)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    row:SetPoint("TOPRIGHT", 0, -(i - 1) * ROW_H)
    row:EnableMouse(true)

    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    row.bg:SetColorTexture(1, 1, 1, i % 2 == 0 and 0.05 or 0)
    row.hover = row:CreateTexture(nil, "BACKGROUND", nil, 1)
    row.hover:SetAllPoints()
    row.hover:SetColorTexture(1, 0.82, 0, 0.10)
    row.hover:Hide()
    local line = row:CreateTexture(nil, "BORDER")
    line:SetColorTexture(0.5, 0.45, 0.3, 0.35)
    line:SetPoint("BOTTOMLEFT")
    line:SetPoint("BOTTOMRIGHT")
    line:SetHeight(1)

    local check = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
    check:SetSize(26, 26)
    check:SetPoint("LEFT", 4, 0)
    check:SetScript("OnClick", function(self)
        local e = row.entry
        if e then checked[Key(e)] = self:GetChecked() and true or nil end
        UpdateButton()
    end)
    row.check = check
    -- a click anywhere on the row ticks it (the Keep button takes its own clicks)
    row:SetScript("OnMouseUp", function(self, mouse)
        if mouse == "LeftButton" and self:IsMouseOver() then check:Click() end
    end)

    local icon = CreateFrame("Button", nil, row)
    icon:SetSize(40, 40)
    icon:SetPoint("LEFT", check, "RIGHT", 4, 0)
    icon.tex = icon:CreateTexture(nil, "ARTWORK")
    icon.tex:SetAllPoints()
    icon.tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    icon.count = icon:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    icon.count:SetPoint("BOTTOMRIGHT", -2, 2)
    icon:SetScript("OnEnter", function(self)
        local e = row.entry
        if not e then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetBagItem(e.bag, e.slot)
        GameTooltip:Show()
    end)
    icon:SetScript("OnLeave", function() GameTooltip:Hide() end)
    icon:SetScript("OnClick", function() check:Click() end)
    row.icon = icon

    row.price = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.price:SetPoint("TOPRIGHT", row, "TOPRIGHT", -8, -8)
    row.price:SetJustifyH("RIGHT")

    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.name:SetPoint("TOPLEFT", icon, "TOPRIGHT", 10, -1)
    row.name:SetWidth(TEXT_W)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)

    row.details = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.details:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -4)
    row.details:SetWidth(TEXT_W)
    row.details:SetJustifyH("LEFT")
    row.details:SetJustifyV("TOP")
    row.details:SetSpacing(2)

    local keepBtn = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    keepBtn:SetSize(56, 20)
    keepBtn:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -8, 7)
    keepBtn:SetText("Keep")
    keepBtn:SetScript("OnClick", function()
        local e = row.entry
        if e then
            ns.db.keep[e.itemID] = true
            ns.Fire("itemsChanged")
        end
    end)
    row.keepBtn = keepBtn

    local function Enter()
        row.hover:Show()
        ShowLink(row.entry)
    end
    local function Leave()
        if row:IsMouseOver() then return end
        row.hover:Hide()
        ReleaseLink()
    end
    for _, region in ipairs({ row, check, icon, keepBtn }) do
        region:HookScript("OnEnter", Enter)
        region:HookScript("OnLeave", Leave)
    end

    rows[i] = row
    return row
end

local function Fill(row, e)
    row.entry = e
    row.icon.tex:SetTexture(e.icon)
    row.icon.count:SetText(e.count > 1 and e.count or "")
    row.name:SetText(e.link or ("item " .. e.itemID))
    if e.value > 0 then
        local text = ns.Money(e.value)
        if e.count > 1 then text = text .. "\n|cff808080" .. ns.Money(e.sell) .. " each|r" end
        row.price:SetText(text)
    else
        row.price:SetText("|cff808080no vendor value|r")
    end
    local lines = { "|c" .. TIER_COLOR[e.tier] .. (e.note or e.reason) .. "|r" }
    if e.meta ~= "" then table.insert(lines, "|cffa0a0a0" .. e.meta .. "|r") end
    if e.source then table.insert(lines, e.source) end   -- who drops it and where (Questie)
    row.details:SetText(table.concat(lines, "\n"))
    row.check:SetChecked(checked[Key(e)] and true or false)
    row:Show()
end

function ns.RefreshRoom()
    if not (window and window:IsShown()) then return end
    entries = ns.FindRoom()
    local fresh = {}
    for _, e in ipairs(entries) do
        local k = Key(e)
        if checked[k] then fresh[k] = true end   -- nothing is ticked on its own
    end
    checked = fresh
    for i, e in ipairs(entries) do Fill(Row(i), e) end
    for i = #entries + 1, #rows do rows[i]:Hide() end
    window.content:SetHeight(math.max(1, #entries * ROW_H))
    window.empty:SetShown(#entries == 0)
    if #entries == 0 then window.empty:SetText("Nothing to suggest: no junk, and nothing of little value.") end
    UpdateButton()
end

local function CreateWindow()
    local f
    for _, template in ipairs({ "PortraitFrameTemplate", "ButtonFrameTemplate", "BasicFrameTemplateWithInset" }) do
        local ok, frame = pcall(CreateFrame, "Frame", "BagBuddyRoomWindow", UIParent, template)
        if ok and frame then f = frame break end
    end
    assert(f, "no window template")
    if f.SetPortraitToAsset then
        pcall(f.SetPortraitToAsset, f, ICON_PATH)
    else
        local tex = (f.PortraitContainer and f.PortraitContainer.portrait) or f.portrait
        if tex and tex.SetTexture then tex:SetTexture(ICON_PATH) end
    end
    f:SetSize(560, 600)
    f:SetPoint("CENTER")
    f:SetFrameStrata("HIGH")
    f:SetToplevel(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    local title = "Bag Buddy - Make Room"
    if f.SetTitle then f:SetTitle(title) elseif f.TitleText then f.TitleText:SetText(title) end
    table.insert(UISpecialFrames, "BagBuddyRoomWindow")
    ns.AddTabs(f, "room")

    local intro = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    intro:SetPoint("TOPLEFT", 74, -28)
    intro:SetPoint("RIGHT", f, "RIGHT", -16, 0)
    intro:SetJustifyH("LEFT")
    intro:SetText(INTRO)

    local inset = f.Inset
    if inset then
        inset:ClearAllPoints()
        inset:SetPoint("TOPLEFT", 8, -70)
        inset:SetPoint("BOTTOMRIGHT", -6, 124)
    end
    local scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
    if inset then
        scroll:SetPoint("TOPLEFT", inset, "TOPLEFT", 2, -3)
        scroll:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -24, 3)
    else
        scroll:SetPoint("TOPLEFT", 14, -74)
        scroll:SetPoint("BOTTOMRIGHT", -34, 128)
    end
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(ROW_W, 1)
    scroll:SetScrollChild(content)
    f.content = content

    f.empty = f:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    f.empty:SetPoint("CENTER", scroll, "CENTER", 0, 0)

    -- free slots now / after, and what the ticked items would fetch at a vendor
    f.summary = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.summary:SetPoint("BOTTOMLEFT", 16, 100)
    f.summary:SetPoint("RIGHT", f, "RIGHT", -16, 0)
    f.summary:SetJustifyH("LEFT")

    local hint = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hint:SetPoint("BOTTOMLEFT", 16, 80)
    hint:SetText((IsMacClient and IsMacClient() and "Hover an item, then press Cmd+C" or "Hover an item, then press Ctrl+C")
        .. " to copy its Wowhead link (the comments tell what it is good for).")
    local link = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
    link:SetAutoFocus(false)
    link:SetSize(500, 22)
    link:SetPoint("BOTTOMLEFT", 22, 52)
    link:SetFontObject("ChatFontNormal")
    link.url = ""
    link:SetScript("OnTextChanged", function(self, byUser)
        if byUser and self.url and self:GetText() ~= self.url then
            self:SetText(self.url)
            self:HighlightText()
        end
    end)
    link:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    link:SetScript("OnEnter", function(self) self:SetFocus(); self:HighlightText() end)
    link:SetScript("OnLeave", ReleaseLink)
    f.link = link

    local del = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    del:SetSize(190, 26)
    del:SetPoint("BOTTOM", 0, 14)
    del:SetScript("OnClick", function()
        local n = #CheckedEntries()
        if n == 0 then return end
        if ns.MerchantOpen() then
            -- the vendor gives back only the last 12 sales: ask when more than that would go
            local sellable = 0
            for _, e in ipairs(CheckedEntries()) do
                if e.value > 0 then sellable = sellable + 1 end
            end
            if sellable > BUYBACK_SLOTS then
                StaticPopup_Show("BAGBUDDY_SELL_ROOM", sellable)
            else
                ns.DeleteEntries(CheckedEntries(), "sell")
            end
        else
            StaticPopup_Show("BAGBUDDY_DELETE_ROOM", n)
        end
    end)
    f.delete = del

    local function SelectAll(on)
        checked = {}
        if on then
            for _, e in ipairs(entries) do checked[Key(e)] = true end
        end
        ns.RefreshRoom()
    end
    local all = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    all:SetSize(100, 22)
    all:SetPoint("BOTTOMLEFT", 16, 16)
    all:SetText("Select all")
    all:SetScript("OnClick", function() SelectAll(true) end)
    local none = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    none:SetSize(100, 22)
    none:SetPoint("BOTTOMRIGHT", -16, 16)
    none:SetText("Select none")
    none:SetScript("OnClick", function() SelectAll(false) end)

    f:SetScript("OnShow", function() ns.RefreshRoom() end)
    f:SetScript("OnHide", function() link:ClearFocus() end)
    f:RegisterEvent("BAG_UPDATE_DELAYED")
    f:RegisterEvent("MERCHANT_SHOW")
    f:RegisterEvent("MERCHANT_CLOSED")
    f:SetScript("OnEvent", function() ns.RefreshRoom() end)
    return f
end

StaticPopupDialogs["BAGBUDDY_DELETE_ROOM"] = {
    text = "Delete %d items for good? They can't be restored.",
    button1 = DELETE or "Delete",
    button2 = CANCEL or "Cancel",
    timeout = 0,
    whileDead = false,
    hideOnEscape = true,
    OnAccept = function() ns.DeleteEntries(CheckedEntries()) end,
}

StaticPopupDialogs["BAGBUDDY_SELL_ROOM"] = {
    text = "Sell %d items? The vendor can only give back the last 12.",
    button1 = "Sell",
    button2 = CANCEL or "Cancel",
    timeout = 0,
    whileDead = false,
    hideOnEscape = true,
    OnAccept = function() ns.DeleteEntries(CheckedEntries(), "sell") end,
}

function ns.OpenRoom()
    if not window then
        local ok, result = pcall(CreateWindow)
        if not ok then
            ns.Print("could not build the window: " .. tostring(result))
            return
        end
        window = result
    end
    if window:IsShown() then ns.RefreshRoom() else window:Show() end
end

ns.On("itemsChanged", function() ns.RefreshRoom() end)
