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
            local facts = {}
            local qname = _G["ITEM_QUALITY" .. e.quality .. "_DESC"]
            if qname and e.quality ~= 1 then table.insert(facts, qname) end
            if (f.classID == 2 or f.classID == 4) and (f.ilvl or 0) > 0 then table.insert(facts, "Item level " .. f.ilvl) end
            if e.bound then table.insert(facts, ITEM_SOULBOUND or "Soulbound") end
            table.insert(list, {
                tier = tier, group = e.group, reason = e.reason, meta = table.concat(facts, "  -  "), quality = e.quality,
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
-- The page (docs/ui.md): toolbar = free slots now and after, body = a section per group, footer =
-- the Wowhead link box and Delete / Sell
---------------------------------------------------------------------------

local BUYBACK_SLOTS = 12
local TIER_NAME = { "Junk", "Sell to a vendor", "Sell at the auction house", "Store in the bank" }
local function JunkIcon(t)
    if not ns.SetAtlas(t, "bags-junkcoin") then t:SetTexture("Interface\\MoneyFrame\\UI-CopperIcon") end
end
local TIER_ICON = { JunkIcon, ns.PLACE_ICON.vendor, ns.PLACE_ICON.auction, ns.PLACE_ICON.bank }
local window, entries = nil, {}
local checked = {}   -- "bag:slot:itemID" -> true

local function Key(e) return e.bag .. ":" .. e.slot .. ":" .. e.itemID end

local function CheckedEntries()
    local out = {}
    for _, e in ipairs(entries) do
        if checked[Key(e)] then table.insert(out, e) end
    end
    return out
end

-- free slots now -> after dropping the ticked ones, and what they would fetch at a vendor
local function Summary()
    local chosen = CheckedEntries()
    local worth = 0
    for _, e in ipairs(chosen) do worth = worth + e.value end
    local free, total = ns.FreeSlots()
    local text = string.format("Free slots: %d/%d", free, total)
    if #chosen > 0 then
        text = text .. string.format("  |cff9d9d9d->|r  |cff40c040%d/%d|r", free + #chosen, total)
        if worth > 0 then text = text .. "   |cff9d9d9d" .. ns.Money(worth) .. " at a vendor|r" end
    end
    return text, #chosen
end

local function UpdateButton()
    if not window then return end
    local text, n = Summary()
    window.summary:SetText(text)
    window.delete:SetText((ns.MerchantOpen() and "Sell (" or "Delete (") .. n .. ")")
    window.delete:SetEnabled(n > 0 and not ns.IsDeleting())
    window.all:SetChecked(#entries > 0 and n == #entries)
end

local function Row()
    local row = ns.UI.ItemRow(window.content, { check = true, lines = 2, action = "Keep", width = window.listWidth })
    table.insert(window.link.rows, row)
    row.check:SetScript("OnClick", function(self)
        local e = row.entry
        if e then checked[Key(e)] = self:GetChecked() and true or nil end
        UpdateButton()
    end)
    -- a click anywhere on the row ticks it (the Keep button takes its own clicks)
    row:SetScript("OnClick", function() row.check:Click() end)
    row.item:SetScript("OnClick", function() row.check:Click() end)
    ns.UI.Tooltip(row.item, function(tip)
        local e = row.entry
        if not e then return end
        tip:SetBagItem(e.bag, e.slot)
        if row.more then tip:AddLine(row.more, 1, 0.82, 0, true) end
    end)
    -- Keep: an exception, so it is not suggested again; a bank item stays in the bank
    row.action:SetScript("OnClick", function()
        local e = row.entry
        if e then ns.SetItemPlace(e.itemID, ns.RoomTier(e) == 4 and "bank" or "bags") end
    end)
    ns.UI.Tooltip(row.action, function(tip)
        local e = row.entry
        tip:SetText("Keep")
        tip:AddLine((e and ns.RoomTier(e) == 4) and "It stays in the bank and isn't suggested again."
            or "It stays in your bags and isn't suggested again.", 1, 1, 1, true)
        tip:AddLine("Undo it on the Exceptions tab.", 0.6, 0.6, 0.6, true)
    end)
    -- hovering the row puts its Wowhead link in the box at the bottom
    table.insert(row.onEnter, function() if row.entry then window.link:Fill(ns.WowheadURL(row.entry.itemID)) end end)
    table.insert(row.onLeave, function() window.link:Release() end)
    return row
end

local function Fill(row, e)
    row.entry = e
    ns.UI.SetItem(row.item, e.icon, e.quality, e.count)
    row.name:SetText(e.link or ("item " .. e.itemID))
    row.value:SetText(e.value > 0 and ns.Money(e.value) or "|cff808080no value|r")
    row.sub:SetText(e.value > 0 and e.count > 1 and (ns.Money(e.sell) .. " each") or "")
    local reason = e.reason or ""
    row.line[1]:SetText(e.meta)
    row.line[2]:SetText(reason)
    -- the tooltip: the whole line, and who drops it and where (Questie)
    row.more = (e.meta ~= "" and (e.meta .. "\n") or "") .. reason .. (e.source and ("\n" .. e.source) or "")
    row.check:SetChecked(checked[Key(e)] and true or false)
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
    -- a section per group, its items under it (the list is sorted by group)
    local frames, counts, nHeader, nRow, tier = {}, {}, 0, 0, nil
    for _, e in ipairs(entries) do counts[e.tier] = (counts[e.tier] or 0) + 1 end
    for _, e in ipairs(entries) do
        if e.tier ~= tier then
            tier = e.tier
            nHeader = nHeader + 1
            local h = window.headers:Get(nHeader)
            h:Set(TIER_NAME[tier], counts[tier], TIER_ICON[tier])
            table.insert(frames, h)
        end
        nRow = nRow + 1
        local row = window.rows:Get(nRow)
        Fill(row, e)
        table.insert(frames, row)
    end
    window.headers:HideFrom(nHeader + 1)
    window.rows:HideFrom(nRow + 1)
    ns.UI.Stack(window.content, frames)
    window.empty:SetShown(#entries == 0)
    window.empty:SetText("Nothing to suggest: everything in your bags is something you keep.")
    UpdateButton()
end

local function CreateWindow()
    local f = ns.CreateWindow("BagBuddyRoomWindow", "Bag Buddy", "room", { columns = true })
    window = f
    f.rows = ns.UI.Pool(Row)
    f.headers = ns.UI.Pool(function() return ns.UI.SectionHeader(f.content) end)

    f.summary = ns.UI.Text(f.toolbar, "GameFontHighlight")
    f.summary:SetPoint("LEFT", 6, 0)

    -- the columns: tick all, the item, what it fetches
    f.all = ns.UI.Checkbox(f.columns)
    f.all:SetPoint("LEFT", 0, 0)
    f.all:SetScale(0.85)
    f.all:SetScript("OnClick", function(self)
        checked = {}
        if self:GetChecked() then
            for _, e in ipairs(entries) do checked[Key(e)] = true end
        end
        ns.RefreshRoom()
    end)
    ns.UI.Tooltip(f.all, { "Select all" })
    ns.UI.ColumnTitle(f, "Item", 78, "LEFT")
    ns.UI.ColumnTitle(f, "Vendor value", f.listWidth - 70, "RIGHT")

    -- Wowhead link of the hovered row, to copy (the comments tell what an item is good for)
    local copy = (IsMacClient and IsMacClient()) and "Cmd+C" or "Ctrl+C"
    f.link = ns.UI.CopyBox(f.footer, 250, "Hover an item, then " .. copy .. " copies its Wowhead link")
    f.link:SetPoint("LEFT", 6, 0)

    local del = ns.UI.Button(f.footer, "Delete (0)", 140, 22)
    del:SetPoint("RIGHT", 0, 0)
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

    f:SetScript("OnShow", function() ns.RefreshRoom() end)
    f:SetScript("OnHide", function() f.link:ClearFocus() end)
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
            window = nil
            ns.Print("could not build the window: " .. tostring(result))
            return
        end
    end
    if window:IsShown() then ns.RefreshRoom() else window:Show() end
end

ns.On("itemsChanged", function() ns.RefreshRoom() end)
ns.On("placesChanged", function() ns.RefreshRoom() end)
