-- Vendor companion: the game's merchant window and its buttons remain untouched.
local ADDON, ns = ...

local window, host, windowHost
local shown = {}
local selection, blocked = {}, {}
local visit, visitOpen = 0, false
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

-- may a vendor get it: what is decided for one, and what no scan ever saw, which only your own click sells
-- (owner, 2026-12-27: also listed here when it is too rare to be sent to a vendor)
local function ForVendor(e)
    return e.place == "sell" and (e.sellTo == "vendor" or e.neverSeen == true and e.sellTo == "ah") or false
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
        if e.requireVendor and not ForVendor(current) then return false end
    end
    return true
end

-- (owner, 2026-12-21) Light sells grey items by itself at a vendor, no approval needed for those; the rest of the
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
    if not current or current.itemID ~= e.itemID or not ForVendor(current) or e.auto and current.sellTo ~= "vendor" then return false end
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
        if ForVendor(e) and (e.f.price or 0) > 0 then
            table.insert(list, { entry = e, input = { bag = e.bag, slot = e.slot, itemID = e.itemID,
                count = e.count, link = e.link, icon = e.icon, quality = e.quality,
                name = e.f.name, value = e.f.price * e.count, reason = e.reason } })
        end
    end
    return list
end

local function ToSell()
    local list, unavailable = {}, 0
    for _, c in ipairs(SaleCandidates()) do
        local snap = ns.VendorSnapshot(c.input)
        if snap then
            snap.requireVendor, snap.reason = true, c.input.reason
            snap.neverSeen, snap.rare = c.entry.neverSeen, c.entry.sellTo ~= "vendor"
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
    return { open = true, rows = rows, looking = window:Current() and window:Current().itemID or nil }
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

-- a kind no longer approved is not ticked either
local function Unapprove(itemID)
    blocked[itemID] = true
    for _, e in ipairs(shown) do if e.itemID == itemID then selection[e.guid] = false end end
end

local Render
local viewing = false   -- the gear's page: the items you approved, in place of the list

function ns.VendorForget(itemID)
    local approvals = Approvals()
    if not (approvals and approvals[itemID]) then return end
    approvals[itemID] = nil
    Unapprove(itemID)
    if window then Render(shown) end
end

function ns.VendorForgetAll()
    local approvals, player = Approvals(), PlayerGUID()
    if not (approvals and player) then
        ns.Print("the current character could not be identified; approvals were not changed.")
        return
    end
    for itemID in pairs(approvals) do blocked[itemID] = true end
    for _, e in ipairs(shown) do Unapprove(e.itemID) end
    ns.db.vendorApproved[player] = {}
    if window then Render(shown) end
end

-- why it is here, without what every row of this window shares: the filter (the category); full (the card has the room):
-- its group on your Sell list before it
function ns.VendorWhy(reason, full)
    local first = ns.ReasonLines(reason)[1]
    if not first then return nil end
    local group, rest = first:match('^On your Sell list.-, in the group "(.-)"(.*)$')
    if group then
        local filter = rest:match("^: (.-)%.?$")
        if not filter then return group end
        return full and (group .. " \194\183 " .. filter) or filter
    end
    return first:match("^On your Sell list[^:]-: (.-)%.?$") or first
end

---------------------------------------------------------------------------
-- The gear's page: the items you approved, each can be taken back
---------------------------------------------------------------------------

local function ApprovalsView()
    local made = rawget(window, "approvals")
    if made then return made end
    local v = ns.UI.ApprovedList(window, { get = Approvals, forget = function(itemID) ns.VendorForget(itemID) end })
    -- the setting on its own line under the list's box, not one of the list
    if not ns.Enchanted() then   -- (Light always does)
        v.auto = ns.UI.Checkbox(window)
        v.auto:SetPoint("BOTTOMLEFT", 12, 40)
        v.auto:SetScript("OnClick", function(self)
            ns.db.autoSell = self:GetChecked() and true or false
            ns.Fire("settings")
        end)
        v.words = ns.UI.Text(window, "GameFontHighlight")
        v.words:SetPoint("LEFT", v.auto, "RIGHT", 4, 0)
        v.words:SetText("Auto-sell already approved items")
        -- (a click on the words ticks it too)
        v.auto:SetHitRectInsets(0, -((tonumber((v.words:GetStringWidth())) or 200) + 6), 0, 0)
        ns.UI.Tooltip(v.auto, { "Auto-sell already approved items", "When a vendor opens, what is approved and still marked for a vendor is sold." })
    end
    window.approvals = v
    return v
end

-- shows the page; returns how many are approved
local function ShowApprovals()
    local v = ApprovalsView()
    if v.auto then v.auto:SetChecked(ns.db.autoSell and true or false) end
    local n = v:Fill()
    window:Cover(v, { main = function() ns.VendorForgetAll() end, under = v.auto and 30 or 0,
        back = function() viewing = false Render(shown) end })
    return n
end

-- the list, by what you still have to decide: kinds you never sold first, then those you approved; the dearest on top
Render = function(list)
    -- to review; never seen at auction; the game's grey items, nothing to review; approved before
    local new, never, junk, known = {}, {}, {}, {}
    local worth, selected = 0, 0
    for _, e in ipairs(list) do
        local approved = ns.VendorApproved(e.itemID)
        -- (never seen at auction: not ticked by itself, its own page has the button)
        local open = e.neverSeen and not approved
        if selection[e.guid] == nil then e.selected = not blocked[e.itemID] and not open else e.selected = selection[e.guid] end
        table.insert(approved and known or e.quality == 0 and junk or open and never or new, { key = e.guid, entry = e, link = e.link, itemID = e.itemID, icon = e.icon,
            quality = e.quality, count = e.count, name = e.name, value = ns.Money(e.value), ticked = e.selected and true or false,
            skipped = not e.selected and not (open and selection[e.guid] == nil and not blocked[e.itemID]), note = e.quality ~= 0 and ns.VendorWhy(e.reason) or "" })   -- (under "Junk" the heading says it)
        if e.selected then selected, worth = selected + 1, worth + e.value end
    end
    local function Dearest(a, b)
        if a.entry.value ~= b.entry.value then return a.entry.value > b.entry.value end
        if a.entry.bag ~= b.entry.bag then return a.entry.bag < b.entry.bag end
        return a.entry.slot < b.entry.slot
    end
    table.sort(new, Dearest)
    table.sort(never, Dearest)
    table.sort(junk, Dearest)
    table.sort(known, Dearest)
    shown = {}
    for _, part in ipairs({ new, never, junk, known }) do for _, item in ipairs(part) do table.insert(shown, item.entry) end end
    local approved = 0
    if viewing then approved = ShowApprovals() else window:Cover(nil) end
    local made = rawget(window, "approvals")
    if made and made.auto then
        made.auto:SetShown(viewing)
        made.words:SetShown(viewing)
    end
    local parts = {}
    for _, p in ipairs({ { #new, "to review" }, { #never, "never at auction" }, { #junk, "junk" }, { #known, "approved before" } }) do
        if p[1] > 0 then table.insert(parts, p[1] .. " " .. p[2]) end
    end
    window.head:SetText(viewing and "Approved items: " .. approved or table.concat(parts, ", "))
    window.tool:SetShown(not viewing)   -- (on that page "Back" leads out, under the list)
    window:SetList({ { title = "To review", items = new }, { title = "Never seen at auction", items = never },
        { title = "Junk (grey items)", items = junk },
        { title = "Approved before", items = known } }, "Nothing to sell.")
    -- under the list, beside the button: what they are worth, nothing else
    window.totalText = "You get " .. ns.Money(worth)
    window.status:SetText(window.totalText)
    local busy = ns.IsDeleting()
    local new = false
    for _, e in ipairs(shown) do
        if e.selected and e.quality ~= 0 and not ns.VendorApproved(e.itemID) then new = true break end
    end
    window:SetMain(busy and "Selling..." or (new and "Sell & approve " or "Sell ") .. selected .. (selected == 1 and " item" or " items"),
        selected > 0 and not busy)
    -- (owner, 2026-12-27) under "Detail": all that needs no more looking at, in one click
    if window:View() == "one" then
        local n = #ns.ApprovedForSale()
        window:SetMain(busy and "Selling..." or "Sell approved" .. (n > 0 and " (" .. n .. ")" or ""), n > 0 and not busy)
    end
    if viewing then window:SetMain("Forget all", approved > 0) end
    if busy then window.one:SetEnabled(false) end
end

-- what the card says of a stack. (owner, 2026-12-27: "whether I sell it to the vendor, that matters") with all the auction
-- "Detail" tells of it, where the scans have seen it: what there is to skip the sale for
local function View(item)
    local e = item.entry
    local rows, chart = ns.HistoryView(e, e.count, math.floor(e.value / math.max(e.count, 1)))
    return { sub = item.skipped and "Skipped for now" or e.neverSeen and not ns.VendorApproved(e.itemID)
            and ("Not once in " .. ns.AuctionScanDays() .. " days of scans" .. (e.rare and ": rare?" or "")) or ns.VendorApproved(e.itemID) and "You approved this kind before" or e.quality == 0 and "Junk: a grey item"
            or "To review: selling it approves this kind",
        rows = rows, notes = { ns.VendorWhy(e.reason, true) },
        chart = chart,
        -- (owner, 2026-12-27) taken back where it is said: the kind is to review again
        undo = ns.VendorApproved(e.itemID) and { text = "Remove approval", click = function() ns.VendorForget(e.itemID) end } or nil }
end

-- each stack is checked again before it goes; the dearest go last, so they are among the 12 a vendor sells back
local function Sell(list)
    if not ns.MerchantOpen() or ns.IsDeleting() then return end
    if InCombatLockdown() then
        ns.Print("you can't sell in combat.")
        return
    end
    for _, e in ipairs(list) do
        if not ns.VendorMatches(e) then
            ns.Print("the list changed; review it again.")
            return
        end
    end
    for _, e in ipairs(list) do e.approvalPending = not ns.VendorApproved(e.itemID) end
    ns.DeleteEntries(list, "sell")
    if window then Render(shown) end
end

-- what is ticked and needs no review: an approved kind, or junk
function ns.ApprovedForSale()
    local list = {}
    for _, e in ipairs(shown) do
        if e.selected and (e.quality == 0 or ns.VendorApproved(e.itemID)) then table.insert(list, e) end
    end
    return list
end

-- the window's main button: everything ticked; approved = only what needs no review
function ns.SellShown(approved)
    local list = {}
    if approved then list = ns.ApprovedForSale() else
        for _, e in ipairs(shown) do if e.selected then table.insert(list, e) end end
    end
    table.sort(list, function(a, b)
        if a.value ~= b.value then return a.value < b.value end
        if a.bag ~= b.bag then return a.bag < b.bag end
        return a.slot < b.slot
    end)
    Sell(list)
end

local function Create()
    local f = ns.UI.Companion("BagBuddySellWindow", "Bag Buddy - Vendor", ns.UI.SIDE_W, ns.UI.SIDE_H, host, function()
        if ns.StopSelling then ns.StopSelling() end
    end)
    window = f
    ns.UI.SidePage(f, {
        views = "vendor", rowOpens = true, line2 = true, oneHeight = ns.AuctionOn() and 660 or nil,
        tool = { text = "Settings", width = 80, click = function()
            viewing = not viewing
            Render(shown)
        end },
        tick = function(item, on)
            selection[item.key] = on
            if on then blocked[item.itemID] = nil end
        end,
        refresh = function() Render(shown) end,
        view = View,
        main = function() ns.SellShown(window:View() == "one") end,
        oneMain = true, undoSkip = true,
        one = { text = "Sell", label = function(item)
            return (item.entry.quality == 0 or ns.VendorApproved(item.itemID)) and "Sell" or "Sell & approve"
        end, click = function(item)
            selection[item.key], blocked[item.itemID] = true, nil
            item.entry.selected = true
            Sell({ item.entry })
        end },
    })
    ns.UI.Tooltip(f.main, { "Sell the list",
        "Each stack is checked once more before it goes. A new kind is approved for this character once its sale is confirmed.",
        "Under \"Detail\" it sells only the approved ones and junk." })
    ns.UI.Tooltip(f.one, { "Sell", "Sells only the one shown here, now.", "Approve: this kind is one you agreed to sell." })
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
    -- (a rare thing no scan ever saw is listed, but opens no window alone)
    local reason = window and window:IsShown() and #list > 0
    for _, e in ipairs(list) do reason = reason or not e.rare end
    if not reason and not ns.db.devAlwaysCompanions then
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
            if not window.steppingAside then viewing = false end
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
        -- (one by one shows one stack: the whole of what would go is not on screen)
        if window:View() == "one" then window:SetView("all") return end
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
            viewing = false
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

-- (the data of an approved item arrived)
ns.On("placesChanged", function()
    if viewing and window and window:IsShown() then Render(shown) end
end)

ns.On("itemsChanged", function()
    if not (window and ns.MerchantOpen()) then return end
    if not ns.Full() then Hide() return end
    local list = ToSell()
    if window:IsShown() then
        if #list == 0 and not ns.db.devAlwaysCompanions then Hide() else Render(list) end
    elseif (#list > 0 or ns.db.devAlwaysCompanions) and not dismissed and visitOpen then
        Show(list)
    end
end)
