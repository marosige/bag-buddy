--[[
Bag Buddy - the Make Room tab: what to throw away first when the bags are full and there is no vendor
around (a dungeon run). It follows where Bag Buddy says each item belongs (Rules.lua):
  1 Junk                 grey items
  2 Sell to a vendor     what you would sell anyway
  3 Sell at auction      worth more to players: think twice
  4 Store in bank        you keep it, but not in your bags
inside each, the cheapest bag slot first: a slot counts for the vendor value of the whole stack.
Never listed: what you keep in your bags, quest items (the Quest Items to Throw Away tab has them), locked slots,
and what you made an exception to keep (bags or bank). Keep makes one: a bank item stays a bank item
(it is only no longer suggested), anything else is kept in the bags.
Nothing is ticked: you choose; deleting is for good, after a confirmation. At a vendor it sells instead.
]]

local ADDON, ns = ...

local TIER_TEXT = {
    "|cff9d9d9dJunk|r",
    "|cffffd100Sell to a vendor|r",
    "|cffff9a3cSell at the auction house|r",
    "|cffffffffStore in the bank|r",
}

-- the group of an entry decided by ns.Decide, or nil when it is not listed (pure)
function ns.RoomTier(e)
    if e.quest or e.group == "quest" or e.group == "hearthstone" then return nil end
    -- your exception to keep it (even a grey item)
    if e.yours and (e.place == "bags" or e.place == "bank") then return nil end
    if e.quality == 0 then return 1 end
    if e.place == "sell" then return e.sellTo == "ah" and 3 or 2 end
    if e.place == "bank" then return 4 end
    return nil
end

-- the order of the list: group, then the value of the whole slot, then item level
function ns.RoomLess(a, b)
    if a.tier ~= b.tier then return a.tier < b.tier end
    if a.value ~= b.value then return a.value < b.value end
    if (a.ilvl or 0) ~= (b.ilvl or 0) then return (a.ilvl or 0) < (b.ilvl or 0) end
    if a.bag ~= b.bag then return a.bag < b.bag end
    return a.slot < b.slot
end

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
    for _, e in ipairs(ns.Evaluate(ns.CarriedBags())) do
        local tier = not ns.IsLocked(e.bag, e.slot) and ns.RoomTier(e)
        if tier then
            local f = e.f
            local facts = { TIER_TEXT[tier] }
            local qname = _G["ITEM_QUALITY" .. e.quality .. "_DESC"]
            if qname and e.quality ~= 1 then table.insert(facts, qname) end
            if (f.classID == 2 or f.classID == 4) and (f.ilvl or 0) > 0 then table.insert(facts, "Item level " .. f.ilvl) end
            if e.bound then table.insert(facts, ITEM_SOULBOUND or "Soulbound") end
            table.insert(list, {
                tier = tier, group = e.group, reason = e.reason, meta = table.concat(facts, "  -  "),
                bag = e.bag, slot = e.slot, itemID = e.itemID, link = e.link,
                icon = e.icon, count = e.count, sell = f.price or 0, value = (f.price or 0) * e.count,
                ilvl = f.ilvl, source = ns.ItemSource and ns.ItemSource(e.itemID),
            })
        end
    end
    table.sort(list, ns.RoomLess)
    return list
end

---------------------------------------------------------------------------
-- The window (same look as the review of unneeded items)
---------------------------------------------------------------------------

local ROW_H, ROW_W = 50, 516
local BUYBACK_SLOTS = 12
local TEXT_W = 296
local INTRO = "Bags full, and no vendor near? What to drop first: junk, then what you would sell, then what belongs in the bank. Nothing is ticked: you choose."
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
    -- now -> after dropping the ticked ones
    local text = string.format("Free slots: %d/%d", free, total)
    if #chosen > 0 then
        text = text .. string.format(" -> |cff40c040%d/%d|r", free + #chosen, total)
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
    box.url = ns.WowheadURL(e.itemID)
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
    check:SetSize(24, 24)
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
    icon:SetSize(36, 36)
    icon:SetPoint("LEFT", check, "RIGHT", 4, 0)
    icon.tex = icon:CreateTexture(nil, "ARTWORK")
    icon.tex:SetAllPoints()
    icon.tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    icon.count = icon:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    icon.count:SetPoint("BOTTOMRIGHT", -1, 1)
    icon:SetScript("OnEnter", function(self)
        local e = row.entry
        if not e then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetBagItem(e.bag, e.slot)
        -- the row is one line: all of it here
        if row.more then GameTooltip:AddLine(row.more, 1, 0.82, 0, true) end
        GameTooltip:Show()
    end)
    icon:SetScript("OnLeave", function() GameTooltip:Hide() end)
    icon:SetScript("OnClick", function() check:Click() end)
    row.icon = icon

    row.price = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.price:SetPoint("TOPRIGHT", row, "TOPRIGHT", -66, -11)
    row.price:SetJustifyH("RIGHT")
    row.each = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    row.each:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -66, 11)
    row.each:SetJustifyH("RIGHT")

    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.name:SetPoint("TOPLEFT", icon, "TOPRIGHT", 8, 3)
    row.name:SetWidth(TEXT_W)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)

    row.details = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.details:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -2)
    row.details:SetWidth(TEXT_W)
    row.details:SetJustifyH("LEFT")
    row.details:SetJustifyV("TOP")
    row.details:SetMaxLines(2)

    local keepBtn = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    keepBtn:SetSize(52, 20)
    keepBtn:SetPoint("RIGHT", row, "RIGHT", -6, 0)
    keepBtn:SetText("Keep")
    -- Keep: an exception, so it is not suggested again; a bank item stays in the bank
    keepBtn:SetScript("OnClick", function()
        local e = row.entry
        if e then ns.SetItemPlace(e.itemID, ns.RoomTier(e) == 4 and "bank" or "bags") end
    end)
    keepBtn:SetScript("OnEnter", function(self)
        local e = row.entry
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Keep")
        GameTooltip:AddLine((e and ns.RoomTier(e) == 4) and "It stays in the bank and isn't suggested again."
            or "It stays in your bags and isn't suggested again.", 1, 1, 1, true)
        GameTooltip:AddLine("Undo it on the Exceptions tab.", 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end)
    keepBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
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
    row.price:SetText(e.value > 0 and ns.Money(e.value) or "|cff808080no value|r")
    row.each:SetText(e.value > 0 and e.count > 1 and (ns.Money(e.sell) .. " each") or "")
    local reason = e.reason or ""
    row.details:SetText(e.meta .. "\n|cffa0a0a0" .. reason .. "|r")
    -- the tooltip: the whole line, and who drops it and where (Questie)
    row.more = e.meta .. "\n" .. reason .. (e.source and ("\n" .. e.source) or "")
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
    if #entries == 0 then window.empty:SetText("Nothing to suggest: everything in your bags is something you keep.") end
    UpdateButton()
end

local function CreateWindow()
    local f = ns.CreateWindow("BagBuddyRoomWindow", "Bag Buddy", "room")

    local intro = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    intro:SetPoint("TOPLEFT", 74, -38)
    intro:SetPoint("RIGHT", f, "RIGHT", -16, 0)
    intro:SetJustifyH("LEFT")
    intro:SetText(INTRO)

    local inset = f.Inset
    if inset then
        inset:ClearAllPoints()
        inset:SetPoint("TOPLEFT", 8, -80)
        inset:SetPoint("BOTTOMRIGHT", -6, 124)
    end
    local scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
    if inset then
        scroll:SetPoint("TOPLEFT", inset, "TOPLEFT", 2, -3)
        scroll:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -24, 3)
    else
        scroll:SetPoint("TOPLEFT", 14, -84)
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
ns.On("placesChanged", function() ns.RefreshRoom() end)
