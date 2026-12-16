-- A separate companion for items already designated for the current trade partner.
local ADDON, ns = ...

local window, ticker, queue, partner, partnerGUID, actionToken, pendingItem
local suppressed, generation, added = false, 0, {}
local visitName, visitGUID
local hooked, issuing
local ROW_H, STEP, TIMEOUT = 30, 0.1, 6

local function SameName(a, b)
    return type(a) == "string" and type(b) == "string" and a ~= "" and b ~= ""
        and a:lower() == b:lower()
end

function ns.TradePlan(entries, name, chars)
    local out = {}
    for _, e in ipairs(entries) do
        local known = chars and chars[e.sendTo]
        local recipient = known and known.name or e.sendTo
        local match = SameName(recipient, name)
        if not known and not ns.MailName(e.sendTo, chars) then match = false end
        if known and not SameName(e.sendTo, name) then
            for key, character in pairs(chars) do
                local short = character.short or (character.name and character.name:match("^(%S+)"))
                local recipientShort = known.short or (recipient and recipient:match("^(%S+)"))
                if key ~= e.sendTo and SameName(short, recipientShort) then match = false break end
            end
        elseif known and SameName(e.sendTo, name) then
            match = true
        end
        if e.place == "send" and e.sendTo and not e.bound and not e.locked and match then
            table.insert(out, e)
        end
    end
    return out
end

function ns.TradePriceRange(entries, auctionPrice)
    if #entries == 0 then return nil end
    local low, high = 0, 0
    for _, e in ipairs(entries) do
        local vendor = e.f and e.f.price
        local auction = auctionPrice(e.itemID)
        if not (e.f and e.f.vendorPriceKnown) or type(vendor) ~= "number" or type(auction) ~= "number"
            or vendor < 0 or auction < 0 or auction < vendor then return nil end
        local count = e.count or 1
        low, high = low + vendor * count, high + auction * count
    end
    if high < low then return nil end
    return low, high
end

local function Partner()
    local name
    if NameUtil and NameUtil.FormatUnitNameForDisplay then
        local ok, value = pcall(NameUtil.FormatUnitNameForDisplay, "NPC")
        if ok and type(value) == "string" and value ~= "" then name = value end
    end
    name = name or (GetUnitName and GetUnitName("NPC"))
    local guid = UnitGUID and UnitGUID("NPC")
    if type(guid) ~= "string" or guid == "" then guid = nil end
    if type(name) ~= "string" or name == "" then name = nil end
    return name, guid
end

local function Stop()
    local oldTicker, oldToken, oldPending = ticker, actionToken, pendingItem
    ticker, queue, partner, partnerGUID = nil, nil, nil, nil
    actionToken, pendingItem = nil, nil
    if oldPending then added[oldPending.slot] = nil end
    local ok, err = true, nil
    if oldTicker then ok, err = pcall(oldTicker.Cancel, oldTicker) end
    ns.ReleaseInventoryAction(oldToken)
    if not ok then
        ns.Print("the trade timer could not be cancelled; check the trade.")
        if geterrorhandler then pcall(geterrorhandler(), err) end
    end
    if not actionToken and window and window.fill then window.fill:SetEnabled(window.batch and #window.batch > 0) end
end

local function Offer(slot, snapshot)
    if not (GetTradePlayerItemInfo and GetTradePlayerItemLink) then return "unavailable" end
    local ok, name, _, count = pcall(GetTradePlayerItemInfo, slot)
    local linked, link = pcall(GetTradePlayerItemLink, slot)
    if not ok or not linked then return "unavailable" end
    if not name and not link and not count then return "empty" end
    if snapshot then
        if (link and link ~= snapshot.link) or (count and count ~= snapshot.count) then return "changed" end
        if type(name) == "string" and name ~= "" and link == snapshot.link and count == snapshot.count then
            return "match"
        end
    end
    return "partial"
end

local function CursorFree()
    return ns.CursorEmpty()
end

local function FreeSlots()
    local slots = {}
    if not (GetTradePlayerItemInfo and GetTradePlayerItemLink) then return nil end
    for i = 1, (MAX_TRADABLE_ITEMS or 6) do
        local state = Offer(i)
        if state == "unavailable" then return nil end
        if not added[i] and state == "empty" then table.insert(slots, i) end
    end
    return slots
end

local function Fail(message)
    added = {}
    Stop()
    ns.Print(message)
    if window and window:IsShown() then ns.RefreshTrade() end
end

local function EnsureHook()
    if hooked then return true end
    if not hooksecurefunc then return false end
    local ok = pcall(hooksecurefunc, "ClickTradeButton", function()
        if (not actionToken or issuing ~= actionToken) and (actionToken or next(added)) then
            Fail("the trade was changed manually; review it again.")
        end
    end)
    hooked = ok
    return ok
end

local function Next(token)
    if not token or token ~= actionToken then return end
    local name, guid = Partner()
    local available = queue and TradeFrame and TradeFrame:IsShown() and window and window:IsShown()
        and guid and guid == partnerGUID and SameName(name, partner)
        and not InCombatLockdown() and CursorFree()
    if token ~= actionToken then return end
    if not available then
        return Fail("trade filling stopped; check the trade and your cursor.")
    end
    for slot, record in pairs(added) do
        local changed = record.confirmed and Offer(slot, record.snapshot) ~= "match"
        if token ~= actionToken then return end
        if changed then
            return Fail("the trade offer changed; filling stopped.")
        end
    end
    if pendingItem then
        local state = Offer(pendingItem.slot, pendingItem.entry.snapshot)
        if token ~= actionToken then return end
        if state == "match" then
            added[pendingItem.slot].confirmed = true
            pendingItem = nil
            ns.RefreshTrade()
        elseif state == "changed" or state == "unavailable" or GetTime() >= pendingItem.deadline then
            return Fail("the trade item could not be confirmed; filling stopped.")
        end
        return
    end
    if #queue == 0 then
        Stop()
        return ns.RefreshTrade()
    end
    local slots = FreeSlots()
    if token ~= actionToken then return end
    local slot = slots and slots[1]
    if not slot then return Fail("the trade slots changed; filling stopped.") end
    local entry = table.remove(queue, 1)
    local e = entry.snapshot
    local current = ns.PlaceOf(e.bag, e.slot)
    local safe = ns.VendorMatches(e) and current and #ns.TradePlan({ current }, name, ns.db.chars) > 0
    if token ~= actionToken then return end
    if not safe then
        return Fail("a trade item changed or is no longer for this person; filling stopped.")
    end
    if token ~= actionToken then return end
    C_Container.PickupContainerItem(e.bag, e.slot)
    if token ~= actionToken then return end
    local picked = ns.CursorFromSlot(e, e.bag, e.slot) and Offer(slot) == "empty"
    if token ~= actionToken then return end
    if not picked then
        return Fail("the trade pickup could not be verified; check your cursor.")
    end
    if token ~= actionToken then return end
    added[slot] = { snapshot = e, low = entry.low, high = entry.high }
    pendingItem = {slot=slot, entry=entry, deadline=GetTime() + TIMEOUT}
    issuing = token
    local ok, err = pcall(ClickTradeButton, slot)
    if issuing == token then issuing = nil end
    if not ok then error(err) end
    if token ~= actionToken then return end
    if not CursorFree() then
        return Fail("the item could not be placed in the trade; check your cursor.")
    end
    ns.RefreshTrade()
end

local function Fill(entries)
    local name, guid = Partner()
    if not (TradeFrame and TradeFrame:IsShown() and name and guid and GetTradePlayerItemInfo
        and GetTradePlayerItemLink and GetCursorInfo and ClickTradeButton)
        or not SameName(name, window.partner) or guid ~= window.partnerGUID
        or InCombatLockdown() or not CursorFree() then
        ns.Print("the trade cannot be filled right now.")
        return
    end
    if not EnsureHook() then
        ns.Print("the trade cannot be monitored; filling was not started.")
        return
    end
    local slots = FreeSlots()
    if not slots or #slots < #entries or #entries == 0 then
        ns.Print("the available trade slots changed; review the list again.")
        return
    end
    local snapshots, totalLow, totalHigh, unknown = {}, 0, 0, false
    for _, e in ipairs(entries) do
        local snap = e.tradeSnapshot
        local current = snap and ns.PlaceOf(snap.bag, snap.slot)
        if not snap or not ns.VendorMatches(snap) or not current
            or #ns.TradePlan({ current }, name, ns.db.chars) == 0 then
            ns.Print("the trade list changed; review it again.")
            return
        end
        local low, high = ns.TradePriceRange({ e }, ns.AHPrice)
        if low and high then totalLow, totalHigh = totalLow + low, totalHigh + high else unknown = true end
        table.insert(snapshots, { snapshot = snap, low = low, high = high })
    end
    if unknown then totalLow, totalHigh = nil, nil end
    if totalLow ~= window.batchLow or totalHigh ~= window.batchHigh then
        ns.Print("trade prices changed; review the list again.")
        ns.RefreshTrade()
        return
    end
    Stop()
    actionToken = ns.AcquireInventoryAction("filling a trade")
    if not actionToken then return end
    local token = actionToken
    local ok, result = pcall(function()
        partner, partnerGUID, queue = name, guid, snapshots
        window.fill:SetEnabled(false)
        if token ~= actionToken then return nil end
        return C_Timer.NewTicker(STEP, function()
        local ran, err = pcall(Next, token)
        if not ran then
            if token == actionToken then Fail("trade filling failed; check the trade and your cursor.") end
            if geterrorhandler then geterrorhandler()(err) end
        end
        end)
    end)
    if not ok or not result then
        if token == actionToken then Stop() end
        ns.Print("trade filling could not start.")
        if not ok and geterrorhandler then geterrorhandler()(result) end
        return
    end
    if token ~= actionToken then result:Cancel(); return end
    ticker = result
end

local function Row()
    local row = ns.UI.Row(window.content, ROW_H)
    row.item = ns.UI.ItemIcon(row, 24)
    row.item:SetPoint("LEFT", 2, 0)
    row.name = ns.UI.Text(row, "GameFontHighlightSmall")
    row.name:SetPoint("LEFT", row.item, "RIGHT", 6, 0)
    row.name:SetPoint("RIGHT", -4, 0)
    row.name:SetWordWrap(false)
    return row
end

local function UpdatePrice()
    if not window.priceCheck:GetChecked() then
        window.priceText:SetText("Request price (optional)")
        window.slider:Hide()
    elseif window.pricePending then
        window.priceText:SetText("Waiting for trade confirmation")
        window.slider:Hide()
    elseif not window.priceLow then
        window.priceText:SetText("Price unavailable for " .. window.priceScope)
        window.slider:Hide()
    else
        local fraction = window.slider:GetValue() / 100
        local value = math.floor(window.priceLow + (window.priceHigh - window.priceLow) * fraction + 0.5)
        window.priceText:SetText(window.priceScope .. ": " .. ns.Money(value))
        window.slider:Show()
    end
end

local function Create(host)
    window = ns.UI.Companion("BagBuddyTrade", "Trade", 320, 340, host, function(aside)
        if not aside then suppressed = true end
        Stop()
    end)
    window.onRoom = function() ns.RefreshTrade() end
    ns.UI.Page(window)
    window.rows = ns.UI.Pool(Row)
    window.person = ns.UI.Text(window.toolbar, "GameFontHighlightSmall")
    window.person:SetPoint("LEFT", 4, 0)
    window.person:SetPoint("RIGHT", -4, 0)
    window.person:SetWordWrap(false)
    window.scroll:ClearAllPoints()
    window.scroll:SetPoint("TOPLEFT", 8, -6)
    window.scroll:SetPoint("BOTTOMRIGHT", -22, 56)
    window.priceCheck = ns.UI.Checkbox(window.body)
    window.priceCheck:SetPoint("BOTTOMLEFT", 6, 28)
    window.priceText = ns.UI.Text(window.body, "GameFontHighlightSmall")
    window.priceText:SetPoint("LEFT", window.priceCheck, "RIGHT", 2, 0)
    window.priceText:SetPoint("RIGHT", -8, 0)
    window.slider = ns.UI.Slider(window.body, 240)
    window.slider:SetPoint("BOTTOMLEFT", 32, 7)
    window.slider:SetValue(0)
    window.slider:SetScript("OnValueChanged", UpdatePrice)
    window.priceCheck:SetScript("OnClick", UpdatePrice)
    ns.UI.Tooltip(window.priceCheck, { "Request price", "Adjust the next batch or confirmed added items between vendor and filtered auction values. Tell your partner; nothing is sent automatically." })
    window.fill = ns.UI.Button(window.footer, "Fill trade", 110, 22)
    window.fill:SetPoint("RIGHT", 0, 0)
    window.fill:SetScript("OnClick", function() Fill(window.batch or {}) end)
    ns.UI.Tooltip(window.fill, { "Fill trade", "Add the items marked Now to free slots. You review and accept the trade." })
end

function ns.RefreshTrade()
    local name, guid = Partner()
    if suppressed then return end
    if not (ns.Full() and TradeFrame and TradeFrame:IsShown() and name and guid) then
        added, visitName, visitGUID = {}, nil, nil
        Stop()
        if window then window:Hide() end
        return
    end
    if visitGUID ~= guid or not SameName(visitName, name) then
        added, visitName, visitGUID = {}, name, guid
        Stop()
    end
    local entries = ns.TradePlan(ns.EvaluateCarried(), name, ns.db.chars)
    if not window then
        local ok, err = pcall(Create, TradeFrame)
        if not ok then
            window = nil
            ns.Print("could not build the trade window: " .. tostring(err))
            return
        end
    end
    local low, high, hasAdded, pending, unknown = 0, 0, false, false, false
    for slot, record in pairs(added) do
        local state = Offer(slot, record.snapshot)
        if ticker and (record.confirmed and state ~= "match"
            or not record.confirmed and (state == "changed" or state == "unavailable")) then
            return Fail("the trade offer changed; filling stopped.")
        end
        if record.confirmed and state == "match" then
            hasAdded = true
            if record.low and record.high then low, high = low + record.low, high + record.high else unknown = true end
        elseif record.confirmed then
            added[slot] = nil
        else
            pending = true
        end
    end
    local rows, batch = {}, {}
    local slots = FreeSlots()
    local room = slots and #slots or 0
    for _, e in ipairs(entries) do
        e.tradeSnapshot = ns.VendorSnapshot(e)
        if e.tradeSnapshot and #batch < room then table.insert(batch, e) end
    end
    local inBatch = {}
    for _, e in ipairs(batch) do inBatch[e] = true end
    for i, e in ipairs(entries) do
        local row = window.rows:Get(i)
        ns.UI.SetItem(row.item, e.icon, e.quality, e.count)
        local prefix = not e.tradeSnapshot and "Unavailable: " or inBatch[e] and "Now: " or "Later: "
        row.name:SetText(prefix .. (e.link or (e.f and e.f.name) or tostring(e.itemID)))
        table.insert(rows, row)
    end
    window.rows:HideFrom(#entries + 1)
    ns.UI.Stack(window.content, rows)
    window.empty:SetText("Nothing marked for this person.")
    window.empty:SetShown(#entries == 0)
    window.person:SetText("For " .. name)
    window.entries, window.batch, window.partner, window.partnerGUID = entries, batch, name, guid
    window.batchLow, window.batchHigh = ns.TradePriceRange(batch, ns.AHPrice)
    window.pricePending = pending
    if hasAdded or pending then
        window.priceScope = "Added by Bag Buddy"
        window.priceLow, window.priceHigh = not unknown and low or nil, not unknown and high or nil
    else
        window.priceScope = "Next " .. #batch .. " item" .. (#batch == 1 and "" or "s")
        window.priceLow, window.priceHigh = window.batchLow, window.batchHigh
    end
    UpdatePrice()
    window.fill:SetEnabled(#batch > 0 and not ticker)
    if window:Place() then window:Show() end
end

ns.On("loaded", function()
    if not ns.Full() then return end
    local pending
    local function Soon()
        if pending then return end
        pending = generation
        local scheduled = generation
        C_Timer.After(0.2, function()
            if pending == scheduled then pending = nil end
            if generation == scheduled and not suppressed then ns.RefreshTrade() end
        end)
    end
    local events = CreateFrame("Frame")
    for _, event in ipairs({ "TRADE_SHOW", "TRADE_CLOSED", "TRADE_PLAYER_ITEM_CHANGED", "BAG_UPDATE_DELAYED" }) do
        pcall(events.RegisterEvent, events, event)
    end
    events:SetScript("OnEvent", function(_, event, slot)
        if event == "TRADE_SHOW" then
            generation, pending, suppressed, added, visitName, visitGUID = generation + 1, nil, false, {}, nil, nil
            Stop()
            Soon()
        elseif event == "TRADE_CLOSED" then
            generation, pending, suppressed, added, visitName, visitGUID = generation + 1, nil, true, {}, nil, nil
            Stop()
            if window then window:Hide() end
        elseif event == "TRADE_PLAYER_ITEM_CHANGED" and next(added) then
            local changed = type(slot) ~= "number" or (added[slot] and added[slot].confirmed)
            if changed then
                Fail("the trade offer changed; review it again.")
            elseif window and window:IsShown() and not suppressed then
                Soon()
            end
        elseif window and window:IsShown() and not suppressed and TradeFrame and TradeFrame:IsShown() then
            Soon()
        end
    end)
    ns.On("placesChanged", function()
        if window and window:IsShown() and not suppressed and TradeFrame and TradeFrame:IsShown() then Soon() end
    end)
end)
