-- Vendor companion: the game's merchant window and its buttons remain untouched.
local ADDON, ns = ...

local window, host, windowHost
local shown = {}
local selection, blocked = {}, {}
local ROW_H = 32
local visit, visitOpen = 0, false
local focus   -- the guid of the stack whose card is shown
local CARD_W = 340
local dismissed, hiding = false, false   -- you closed it yourself this visit; we hide it ourselves

local function PlayerGUID()
    if not UnitGUID then return nil end
    local ok, guid = pcall(UnitGUID, "player")
    if ok and type(guid) == "string" and guid ~= "" then return guid end
    return nil
end

local function Approvals()
    local key = PlayerGUID()
    if not key then return nil end
    ns.db.vendorApproved = ns.db.vendorApproved or {}
    ns.db.vendorApproved[key] = ns.db.vendorApproved[key] or {}
    return ns.db.vendorApproved[key]
end

-- no list of yours keeps this stack (the Sell list is no reason to keep it)
local function NotKept(itemID, link, bag, slot)
    if not ns.OnProtectingList then return false end
    local ok, kept = pcall(ns.OnProtectingList, itemID, link, bag, slot)
    return ok and kept == false
end

-- A sale is tied to the exact stack shown, not just its item ID.
function ns.VendorSnapshot(e, cleanup)
    local info = C_Container.GetContainerItemInfo(e.bag, e.slot)
    local identity = ns.SlotIdentity(e.bag, e.slot)
    local player = PlayerGUID()
    if not info or info.isLocked or not identity or identity.itemID ~= e.itemID or not player then return nil end
    local count = identity.count
    if e.count and e.count ~= count then return nil end
    if e.link and e.link ~= info.hyperlink then return nil end
    local snap = { bag = e.bag, slot = e.slot, itemID = e.itemID, count = count,
        link = info.hyperlink, icon = e.icon, quality = e.quality, name = e.name,
        value = e.value or e.sell or 0, guid = identity.guid, character = ns.CharKey(), player = player }
    if cleanup then
        local verdict = ns.PlaceOf(e.bag, e.slot)
        local note = ns.NOTES and ns.NOTES[e.itemID]
        if not verdict or not NotKept(e.itemID, info.hyperlink, e.bag, e.slot) or (note and note.verdict == "keep") then return nil end
        snap.cleanup, snap.place, snap.sellTo, snap.yours, snap.active =
            true, verdict.place, verdict.sellTo, verdict.yours, verdict.active
    end
    return snap
end

function ns.VendorMatches(e)
    if not e or e.character ~= ns.CharKey() or not e.player or e.player ~= PlayerGUID() then return false end
    local info = C_Container.GetContainerItemInfo(e.bag, e.slot)
    local same = info and not info.isLocked and ns.SameSlot(e, e.bag, e.slot)
    if not same then return false end
    if e.cleanup or e.requireVendor then
        local current = ns.PlaceOf(e.bag, e.slot)
        if not current or current.itemID ~= e.itemID then return false end
        local note = ns.NOTES and ns.NOTES[e.itemID]
        if e.cleanup and (not NotKept(e.itemID, info.hyperlink, e.bag, e.slot) or current.place ~= e.place
            or current.sellTo ~= e.sellTo or current.yours ~= e.yours
            or current.active ~= e.active or (note and note.verdict == "keep")) then return false end
        if e.requireVendor and (current.place ~= "sell" or current.sellTo ~= "vendor") then return false end
    end
    return true
end

-- the settings page of the vendor
function ns.VendorApprovalKey() return PlayerGUID() end
function ns.VendorApprovedCount()
    local n = 0
    for _ in pairs(Approvals() or {}) do n = n + 1 end
    return n
end

-- (owner, 2026-12-21) Enchanted Bag sells grey items by itself at a vendor, no approval needed for those; the rest of the
-- checks of a sale stay as they are
function ns.AutoSell()
    return ns.Full() and (ns.db.autoSell or ns.Enchanted()) and true or false
end

local function IsJunk(itemID)
    local _, _, quality = C_Item.GetItemInfo(itemID)
    return quality == 0
end

function ns.VendorApproved(itemID)
    if ns.Enchanted() and IsJunk(itemID) then return true end
    local approvals = Approvals()
    return approvals and approvals[itemID] == true or false
end

function ns.VendorCanSell(e)
    if not ns.MerchantOpen() or InCombatLockdown() or not (ns.VendorApproved(e.itemID) or e.approvalPending)
        or not ns.VendorMatches(e) then return false end
    local current = ns.PlaceOf(e.bag, e.slot)
    if not current or current.itemID ~= e.itemID or current.place ~= "sell" or current.sellTo ~= "vendor" then return false end
    if not NotKept(e.itemID, e.link, e.bag, e.slot) then return false end
    if not ns.CheckedQuestInUse or ns.CheckedQuestInUse(e.bag, e.slot, e.itemID, e.name) ~= false then return false end
    if selection[e.guid] == false then return false end
    if e.auto and not (ns.AutoSell() and ns.AutoVendorVisible(e.visit)) then return false end
    return true
end

function ns.ConfirmVendorSale(e)
    if e.approvalPending and e.character == ns.CharKey() and selection[e.guid] ~= false
        and e.player == PlayerGUID() and not blocked[e.itemID] then
        local approvals = Approvals()
        if not approvals then return end
        approvals[e.itemID] = true
        ns.MarkDirty()
    end
    e.approvalPending = nil
end

-- your carried items decided for a vendor that it pays for, each with what its snapshot is made from
local function SaleCandidates()
    local list = {}
    for _, e in ipairs(ns.EvaluateCarried()) do
        if e.place == "sell" and e.sellTo == "vendor" and (e.f.price or 0) > 0 then
            table.insert(list, { entry = e, input = { bag = e.bag, slot = e.slot, itemID = e.itemID,
                count = e.count, link = e.link, icon = e.icon, quality = e.quality,
                name = e.f.name, value = e.f.price * e.count } })
        end
    end
    return list
end

local function ToSell()
    local list, unavailable = {}, 0
    for _, c in ipairs(SaleCandidates()) do
        local snap = ns.VendorSnapshot(c.input)
        if snap then
            snap.requireVendor = true
            table.insert(list, snap)
        else
            unavailable = unavailable + 1
        end
    end
    return list, unavailable
end

-- (the debug export) what the vendor window would list from your bags now, and what each stack passes
-- before it can be sold: still the stack that was decided on, a type you approved, on no list that
-- protects it, no quest using it. Read only; a sale needs the vendor window open and no combat too
-- (the debug export, "windows you have open") what the vendor window shows now and what is ticked: read only
function ns.VendorWindowState()
    if not (window and window:IsShown()) then return { open = false } end
    local rows = {}
    for _, e in ipairs(shown or {}) do
        table.insert(rows, { itemID = e.itemID, count = e.count, value = e.value, ticked = e.selected and true or false,
            approved = ns.VendorApproved(e.itemID) and true or false })
    end
    return { open = true, rows = rows, looking = window.current and window.current.itemID or nil }
end

function ns.VendorPlan()
    local plan = { merchantOpen = ns.MerchantOpen() and true or false, inCombat = InCombatLockdown() and true or false,
        autoSell = ns.AutoSell(), items = {} }
    for _, c in ipairs(SaleCandidates()) do
        local e = c.entry
        local row = { bag = e.bag, slot = e.slot, itemID = e.itemID, count = e.count, link = e.link,
            unitPrice = e.f.price, value = c.input.value, approved = ns.VendorApproved(e.itemID) }
        local snap = ns.VendorSnapshot(c.input)
        row.identified = snap ~= nil
        if snap then
            snap.requireVendor = true
            row.unchanged = ns.VendorMatches(snap) and true or false   -- the stack is the one read and its mark still says vendor
            local listed = "unreadable"
            if ns.OnProtectingList then
                local ok, protected = pcall(ns.OnProtectingList, e.itemID, e.link, e.bag, e.slot)
                if ok and protected == false then listed = "clear" elseif ok and protected == true then listed = "protected" end
            end
            row.lists = listed
            local quest = ns.CheckedQuestInUse and ns.CheckedQuestInUse(e.bag, e.slot, e.itemID, snap.name)
            row.quest = quest == false and "clear" or (quest == nil and "unreadable" or "in use")
            row.canSell = ns.VendorCanSell(snap) and true or false
        end
        table.insert(plan.items, row)
    end
    return plan
end

local Render
local function Row()
    local row = ns.UI.Row(window.content, ROW_H)
    row.check = ns.UI.Checkbox(row)
    row.check:SetPoint("LEFT", 0, 0)
    row.check:SetScript("OnClick", function(self)
        if row.entry then
            selection[row.entry.guid] = self:GetChecked() and true or false
            if selection[row.entry.guid] then blocked[row.entry.itemID] = nil end
            Render(shown)
        end
    end)
    row.item = ns.UI.ItemIcon(row, 24)
    row.item:SetPoint("LEFT", row.check, "RIGHT", 2, 0)
    row.item:EnableMouse(false)
    row.name = ns.UI.Text(row, "GameFontHighlightSmall")
    row.name:SetPoint("LEFT", row.item, "RIGHT", 6, 0)
    row.status = ns.UI.Button(row, "Forget", 60, 20)
    row.status:SetPoint("RIGHT", -4, 0)
    row.name:SetPoint("RIGHT", row.status, "LEFT", -6, 0)
    row.name:SetWordWrap(false)
    row.status:SetScript("OnClick", function()
        if row.itemID and ns.VendorApproved(row.itemID) then
            local approvals = Approvals()
            approvals[row.itemID] = nil
            blocked[row.itemID] = true
            for _, e in ipairs(shown) do
                if e.itemID == row.itemID then selection[e.guid] = false end
            end
            Render(shown)
        end
    end)
    -- (owner, 2026-12-21) a click on a row shows it in the card
    row:SetScript("OnClick", function(self)
        if self.entry then
            focus = self.entry.guid
            Render(shown)
        end
    end)
    ns.UI.Tooltip(row, function(tip, self)
        if self.link then tip:SetHyperlink(self.link) end
    end)
    return row
end

Render = function(list)
    shown = list
    local frames, worth, new, selected = {}, 0, 0, 0
    for i, e in ipairs(list) do
        local row = window.rows:Get(i)
        if selection[e.guid] == nil then
            e.selected = not blocked[e.itemID]
        else
            e.selected = selection[e.guid]
        end
        row.link, row.itemID, row.entry = e.link, e.itemID, e
        row.check:SetChecked(e.selected)
        ns.UI.SetItem(row.item, e.icon, e.quality, e.count)
        row.name:SetText(e.link or e.name or tostring(e.itemID))
        local approved = ns.VendorApproved(e.itemID)
        row.status:SetText(approved and "Forget" or "New")
        row.status:SetEnabled(approved)
        if e.selected then
            selected = selected + 1
            if not approved then new = new + 1 end
            worth = worth + e.value
        end
        table.insert(frames, row)
    end
    window.rows:HideFrom(#list + 1)
    -- the card of the one you look at: the first, until you click another
    local current = list[1]
    for _, e in ipairs(list) do if e.guid == focus then current = e end end
    local height = 0
    if window.card then
        for _, row in ipairs(frames) do
            if type(row.selected) == "table" then row.selected:SetShown(row.entry == current) end
        end
        if current then
            local ah = ns.AuctionOn() and ns.AHPrice(current.itemID)
            -- (owner, 2026-12-21: "two values you cannot compare") both prices the same way: each and all of it
            local function Both(each)
                if current.count > 1 then
                    return ns.Money(each) .. " each, " .. ns.Money(each * current.count) .. " all"
                end
                return ns.Money(each)
            end
            local rows = { { "Vendor pays", Both(math.floor(current.value / math.max(current.count, 1))) } }
            if ah then table.insert(rows, { "Auction, usual", Both(ah) }) end
            table.insert(rows, { "Approved", ns.VendorApproved(current.itemID) and "yes, sold without asking" or "new: your click approves it" })
            height = window.card:Set(current, rows, nil)
        else
            height = window.card:Set(nil, nil, nil, "Nothing to sell.")
        end
        window.card:SetShown(#list > 0)
        for _, w in ipairs({ window.review, window.sellOne, window.skipOne, window.keepOne }) do w:SetShown(#list > 0) end
        window.current = current
        local top = 25 + height + 6 + 24 + 6 + 14 + 6
        window.scroll:ClearAllPoints()
        window.scroll:SetPoint("TOPLEFT", window.body, "TOPLEFT", 8, -top)
        window.scroll:SetPoint("BOTTOMRIGHT", window.body, "BOTTOMRIGHT", -22, 6)
    end
    ns.UI.Stack(window.content, frames)
    window.empty:SetText("Nothing to sell.")
    window.empty:SetShown(#list == 0)
    window.totalText = selected .. " items: " .. ns.Money(worth)
    window.status:SetText(window.totalText)
    window.warning:SetShown(selected > 12)
    window.sell:SetText(new > 0 and "Approve & sell" or "Sell shown")
    window.sell:SetEnabled(selected > 0 and not ns.IsDeleting())
    window.auto:SetChecked(ns.db.autoSell)
end

-- the window's Approve & sell: the ticked stacks of the list shown, each checked again before it goes
function ns.SellShown()
    if not ns.MerchantOpen() or ns.IsDeleting() then return end
    if InCombatLockdown() then
        ns.Print("you can't sell in combat.")
        return
    end
    local selected = {}
    for _, e in ipairs(shown) do
        if e.selected and not ns.VendorMatches(e) then
            ns.Print("the list changed; review it again.")
            return
        end
        if e.selected then table.insert(selected, e) end
    end
    for _, e in ipairs(selected) do e.approvalPending = not ns.VendorApproved(e.itemID) end
    ns.DeleteEntries(selected, "sell")
end

local function Create()
    local f = ns.UI.Companion("BagBuddySellWindow", "Vendor", 380, 700, host, function()
        if ns.StopSelling then ns.StopSelling() end
    end)
    window = f
    ns.UI.Page(f)
    f.rows = ns.UI.Pool(Row)
    -- the card of the item being looked at, at a fixed height, with the review buttons under it; the list follows
    local CARD_H = 250
    f.review = ns.UI.Text(f.body, "GameFontNormal")
    f.review:SetPoint("TOPLEFT", 8, -6)
    f.review:SetText("Review one by one")
    f.card = ns.SellCard(f.body, f.listWidth, CARD_H)
    f.card:SetPoint("TOPLEFT", f.body, "TOPLEFT", 8, -25)
    f.sellOne = ns.UI.Button(f.body, "Sell it", 100, 24)
    f.skipOne = ns.UI.Button(f.body, "Skip it", 100, 24)
    f.keepOne = ns.UI.Button(f.body, "Put on a list", 106, 24)
    f.sellOne:SetPoint("TOPLEFT", f.card, "BOTTOMLEFT", 0, -6)
    f.skipOne:SetPoint("LEFT", f.sellOne, "RIGHT", 4, 0)
    f.keepOne:SetPoint("LEFT", f.skipOne, "RIGHT", 4, 0)
    f.warning = ns.UI.Text(f.body, "GameFontDisableSmall")
    f.warning:SetPoint("TOPLEFT", f.sellOne, "BOTTOMLEFT", 2, -4)
    f.warning:SetText("Only the last 12 sales can be bought back.")
    -- (a choice is made on the ticks of the list: Sell it ticks the item and shows the next, Skip it unticks it)
    local function Next()
        local at
        for i, e in ipairs(shown) do if e == window.current then at = i end end
        local nextOne = at and shown[at + 1]
        if nextOne then focus = nextOne.guid end
    end
    f.sellOne:SetScript("OnClick", function()
        local e = window.current
        if not e then return end
        selection[e.guid] = true
        blocked[e.itemID] = nil
        Next()
        Render(shown)
    end)
    f.skipOne:SetScript("OnClick", function()
        local e = window.current
        if not e then return end
        selection[e.guid] = false
        Next()
        Render(shown)
    end)
    f.keepOne:SetScript("OnClick", function(self)
        local e = window.current
        if e and ns.PocketMenu then ns.PocketMenu(self, e.itemID, ns.CharKey(), function() return true end, e.link) end
    end)
    f.scroll:ClearAllPoints()
    f.scroll:SetPoint("TOPLEFT", f.body, "TOPLEFT", 8, -25)
    f.scroll:SetPoint("BOTTOMRIGHT", f.body, "BOTTOMRIGHT", -22, 6)
    f.auto = ns.UI.Checkbox(f.toolbar)
    f.auto:SetPoint("LEFT", 0, 0)
    f.autoText = ns.UI.Text(f.toolbar, "GameFontHighlightSmall")
    f.autoText:SetPoint("LEFT", f.auto, "RIGHT", 0, 0)
    f.autoText:SetText("Auto-sell approved")
    f.auto:SetScript("OnClick", function(self) ns.db.autoSell = self:GetChecked() and true or false end)
    ns.UI.Tooltip(f.auto, { "Sell approved items on vendor open", "Only items currently marked for a vendor are sold." })
    f.status:SetPoint("LEFT", 6, 0)
    f.status:SetJustifyH("LEFT")
    f.sell = ns.UI.Button(f.footer, "Approve & sell", 120, 22)
    f.sell:SetPoint("RIGHT", 0, 0)
    f.status:SetPoint("RIGHT", f.sell, "LEFT", -5, 0)
    f.status:SetWordWrap(false)
    ns.UI.Tooltip(f.sell, { "Approve and sell the items shown",
        "A new item is approved for this character only after its sale is confirmed. Auto-sell uses that list only when enabled." })
    f.sell:SetScript("OnClick", function() ns.SellShown() end)
    f.forget = ns.UI.Button(f.toolbar, "Forget approvals", 125, 22)
    f.forget:SetPoint("RIGHT", 0, 0)
    f.forget:SetScript("OnClick", function()
        local approvals, player = Approvals(), PlayerGUID()
        if not (approvals and player) then
            ns.Print("the current character could not be identified; approvals were not changed.")
            return
        end
        for itemID in pairs(approvals) do blocked[itemID] = true end
        for _, e in ipairs(shown) do blocked[e.itemID], selection[e.guid] = true, false end
        ns.db.vendorApproved[player] = {}
        Render(shown)
        ns.Print("vendor approvals cleared for this character.")
    end)
    return f
end

local function VisitVisible(expected)
    return visitOpen and visit == expected and window and windowHost == _G.MerchantFrame
        and host == windowHost and host:IsShown() and window:IsVisible()
end

function ns.AutoVendorVisible(expected)
    return VisitVisible(expected) and true or false
end

-- (owner, 2026-12-21: "in a town I buy runes, I do not want to close it every time") nothing to sell: no window; one you
-- closed stays closed for the visit
local function Hide()
    if window and window:IsShown() then
        hiding = true
        window:Hide()
        hiding = false
    end
end

local function Show(list, expected)
    host = _G.MerchantFrame
    if not (host and host:IsShown()) then return end
    if #list == 0 then
        Hide()
        return false
    end
    if dismissed then return false end
    if expected and (not visitOpen or visit ~= expected) then return false end
    if window and windowHost ~= host then
        ns.Print("the vendor window changed; reopen the vendor before selling.")
        return false
    end
    if not window then
        local ok, result = pcall(Create)
        if not ok then
            window = nil
            ns.Print("could not build the vendor window: " .. tostring(result))
            return
        end
        window = result
        windowHost = host
        window:HookScript("OnHide", function()
            if not hiding and visitOpen then dismissed = true end
        end)
    end
    Render(list)
    if expected and (not visitOpen or visit ~= expected or host ~= _G.MerchantFrame or not host:IsShown()) then return false end
    local placed = window:Place()
    if not placed then
        if not expected or (visitOpen and visit == expected) then window:Hide() end
        return false
    end
    if expected and (not visitOpen or visit ~= expected or host ~= _G.MerchantFrame or not host:IsShown()) then return false end
    window:Show()
    return expected and VisitVisible(expected) or not expected and window:IsVisible() and host:IsShown()
end

-- (owner, 0.1.412) the to-do's "Vendor sell" line, clicked at an open vendor: the same action as the
-- window's own button, and only while that window is on screen showing what would be sold; else the
-- click shows the window and sells nothing
function ns.WidgetVendorSell()
    if not ns.MerchantOpen() then return end
    if window and window:IsShown() then
        ns.SellShown()
    elseif ns.Full() then
        Show((ToSell()))
    end
end

function ns.RequestVendorSale(entries)
    if not ns.MerchantOpen() then return end
    local list, unavailable = {}, 0
    for _, e in ipairs(entries) do
        local snap = e.snapshot
        if snap then snap.requireVendor = true end
        if snap and not ns.VendorMatches(snap) then snap = nil end
        if snap and snap.value > 0 then
            table.insert(list, snap)
        else
            unavailable = unavailable + 1
        end
    end
    if unavailable > 0 then ns.Print(unavailable .. " selected items are unavailable or changed; they were not added.") end
    if #list == 0 then
        ns.Print("nothing available to sell; the items may have changed.")
        return
    end
    Show(list)
end

local function AutoSell(currentVisit)
    if not VisitVisible(currentVisit)
        or not (ns.AutoSell() and ns.MerchantOpen()) or ns.IsDeleting() then return end
    local approved = {}
    for _, e in ipairs(shown) do
        if e.selected and ns.VendorApproved(e.itemID) then
            local copy = {}
            for key, value in pairs(e) do copy[key] = value end
            copy.auto, copy.visit = true, currentVisit
            if ns.VendorCanSell(copy) then table.insert(approved, copy) end
            if not VisitVisible(currentVisit) then return end
        end
    end
    if #approved > 0 then ns.DeleteEntries(approved, "sell") end
end

local events = CreateFrame("Frame")
events:RegisterEvent("MERCHANT_SHOW")
events:RegisterEvent("MERCHANT_CLOSED")
events:SetScript("OnEvent", function(_, event)
    if not ns.db then return end
    if event == "MERCHANT_CLOSED" then
        visit, visitOpen = visit + 1, false
        local closed = visit
        if ns.StopSelling then ns.StopSelling() end
        if visit == closed and not visitOpen then
            if window then window:Hide() end
            selection, blocked = {}, {}
        end
    elseif ns.Full() and not visitOpen then
        visit, visitOpen, dismissed = visit + 1, true, false
        local currentVisit = visit
        C_Timer.After(0, function()
            if visitOpen and visit == currentVisit and ns.MerchantOpen() then
                local ok, visible = pcall(function()
                    local list, unavailable = ToSell()
                    if visit ~= currentVisit or not visitOpen then return false end
                    if unavailable > 0 then ns.Print(unavailable .. " vendor items could not be identified and were omitted.") end
                    return Show(list, currentVisit)
                end)
                if not ok then
                    if visit == currentVisit and window then window:Hide() end
                    ns.Print("the vendor window could not be shown; nothing was sold.")
                    if geterrorhandler then geterrorhandler()(visible) end
                elseif visible then
                    AutoSell(currentVisit)
                end
            end
        end)
    end
end)

ns.On("itemsChanged", function()
    if not (window and ns.MerchantOpen()) then return end
    if not ns.Full() then Hide() return end
    local list = ToSell()
    if window:IsShown() then
        if #list == 0 then Hide() else Render(list) end
    elseif #list > 0 and not dismissed and visitOpen then
        Show(list)
    end
end)
