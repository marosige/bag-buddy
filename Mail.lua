--[[
Bag Buddy - at the mailbox (owner, 0.1.271): what goes to another character (Send to: a Send list of
yours, or one of your characters who uses it, Rules.lua) is listed by whom in a small window beside
the mail frame. A click fills in a letter: the name, and as many of their items as one letter takes.
You press the game's Send yourself; then the next letter.
Full mode only. Never sends mail by itself.
]]

local ADDON, ns = ...

local STEP = 0.1          -- seconds between checks while filling a letter
local CONFIRM_TIMEOUT = 3
local ROW_H = 40
local WIDTH = 300

---------------------------------------------------------------------------
-- The plan (pure, tested in the smoke test)
---------------------------------------------------------------------------

-- the name a letter goes to: a character of yours by their name only (the same realm, no surname),
-- a friend as you typed it
function ns.MailName(key, chars)
    if type(key) ~= "string" or key == "" then return nil end
    local c = chars and chars[key]
    if not c then
        if not key:find("[%s%-]") then
            local matches = 0
            for otherKey, other in pairs(chars or {}) do
                local name = other.name or otherKey:match("^(.-)%-") or otherKey
                local short = other.short or name:match("^(%S+)") or name
                if key:lower() == short:lower() then matches = matches + 1 end
            end
            if matches > 1 then return nil end
        end
        return key
    end
    local name = c.name or key:match("^(.-)%-") or key
    local short = c.short or name:match("^(%S+)") or name
    for otherKey, other in pairs(chars) do
        if otherKey ~= key then
            local otherName = other.name or otherKey:match("^(.-)%-") or otherKey
            local otherShort = other.short or otherName:match("^(%S+)") or otherName
            if short:lower() == otherShort:lower() then return nil end
        end
    end
    return short
end

-- what to send, by whom: { { to, name, display, items = { entries } } }, the most items first
function ns.MailPlan(entries, chars)
    local by, list = {}, {}
    for _, e in ipairs(entries) do
        if e.place == "send" and e.sendTo and not e.bound and not e.locked then
            local g = by[e.sendTo]
            if not g then
                g = { to = e.sendTo, name = ns.MailName(e.sendTo, chars), display = e.sendName or e.sendTo, items = {} }
                by[e.sendTo] = g
                table.insert(list, g)
            end
            table.insert(g.items, e)
        end
    end
    table.sort(list, function(a, b)
        if #a.items ~= #b.items then return #a.items > #b.items end
        return a.display < b.display
    end)
    return list
end

---------------------------------------------------------------------------
-- Filling in the letter
---------------------------------------------------------------------------

local window, plan, run, reviewKey
-- (owner, 0.1.375) the request view: whom, and what is ticked (for this visit)
local asking, askOpen = { roles = {}, professions = {} }, false
local askView
local suppressed, refreshPending, reviewActive = false, nil, false
local visit = 0
local hooked, hookedPage, issuing = false, nil, false

local function DraftFieldsSafe(name, filling)
    if not (SendMailNameEditBox and SendMailSubjectEditBox and SendMailBodyEditBox and SendMailMoney
        and SendMailCODButton and SendMailCODButton.GetChecked and MoneyInputFrame_GetCopper
        and HasSendMailItem and SendMailFrame) then return false end
    local mode, replyID = SendMailFrame.sendMode, SendMailFrame.replyMailID
    if mode == "reply" or (mode ~= "send" and type(replyID) == "number") then return false end
    local subject = SendMailSubjectEditBox:GetText()
    local generated = filling and SendMailFrame.previousItem and subject == SendMailFrame.previousItem
    if SendMailNameEditBox:GetText() ~= name or SendMailBodyEditBox:GetText() ~= ""
        or (subject ~= "" and not generated) or MoneyInputFrame_GetCopper(SendMailMoney) ~= 0
        or SendMailCODButton:GetChecked() then return false end
    return true
end

local function Attachments(expected, pending)
    if not (HasSendMailItem and GetSendMailItem and GetSendMailItemLink) then return "changed" end
    local waiting = false
    for i = 1, (ATTACHMENTS_MAX_SEND or 12) do
        local want = expected[i] or (pending and pending.slot == i and pending.item)
        if HasSendMailItem(i) then
            if not want then return "changed" end
            local _, id, _, count = GetSendMailItem(i)
            local link = GetSendMailItemLink(i)
            if not (id and count and link) then
                if pending and pending.slot == i then waiting = true else return "changed" end
            elseif id ~= want.itemID or count ~= want.count or link ~= want.link then
                return "changed"
            end
        elseif want then
            if pending and pending.slot == i then waiting = true else return "changed" end
        end
    end
    return waiting and "waiting" or "ready"
end

function ns.MailDraftSafe(name, filling, expected)
    if not DraftFieldsSafe(name, filling) then return false end
    if filling then return expected ~= nil and Attachments(expected) == "ready" end
    for i = 1, (ATTACHMENTS_MAX_SEND or 12) do if HasSendMailItem(i) then return false end end
    return true
end

-- (owner, 0.1.375) a letter a request may be written on (its name, subject and body are replaced):
-- not a reply, no money, no COD, no attachments -> true, or false and why
function ns.MailDraftFree()
    if not (SendMailFrame and SendMailMoney and SendMailCODButton and SendMailCODButton.GetChecked
        and MoneyInputFrame_GetCopper and HasSendMailItem) then return false, "The letter cannot be checked." end
    local mode, replyID = SendMailFrame.sendMode, SendMailFrame.replyMailID
    if mode == "reply" or (mode ~= "send" and type(replyID) == "number") then
        return false, "This letter is a reply: start a new letter for the request."
    end
    if MoneyInputFrame_GetCopper(SendMailMoney) ~= 0 or SendMailCODButton:GetChecked() then
        return false, "Take the money and COD off the letter first."
    end
    for i = 1, (ATTACHMENTS_MAX_SEND or 12) do
        if HasSendMailItem(i) then return false, "Take the attachments off the letter first." end
    end
    return true
end

local function BagEntries()
    local list = {}
    for _, bag in ipairs(ns.CarriedBags()) do
        for slot = 1, (C_Container.GetContainerNumSlots(bag) or 0) do
            local e = ns.PlaceOf(bag, slot)
            local info = C_Container.GetContainerItemInfo(bag, slot)
            local snap = e and e.place == "send" and ns.VendorSnapshot(e)
            if e and info and info.itemID == e.itemID and not info.isLocked and snap then
                local copy = {}
                for k, v in pairs(e) do copy[k] = v end
                copy.locked, copy.snapshot = false, snap
                table.insert(list, copy)
            end
        end
    end
    return list
end

-- (the debug export) the letters Fill letter would make now: the plan the mailbox window shows (your
-- carried items marked Send whose stack can still be identified), whom each is addressed to and what
-- goes in the first letter (up to `cap` items; the next letter is planned again after you send). Read only
function ns.MailLetters()
    local cap = ATTACHMENTS_MAX_SEND or 12
    local out = { cap = cap, people = {} }
    for _, g in ipairs(ns.MailPlan(BagEntries(), ns.db.chars)) do
        local first = math.min(#g.items, cap)
        local items = {}
        for i, e in ipairs(g.items) do
            table.insert(items, { bag = e.bag, slot = e.slot, itemID = e.itemID, count = e.count, link = e.link, inFirstLetter = i <= cap })
        end
        table.insert(out.people, { to = g.to, name = g.name, display = g.display,
            addressable = g.name ~= nil and ns.MailName(g.to, ns.db.chars) == g.name,
            first = first, more = #g.items - first, items = items })
    end
    return out
end

local function FreeAttachment()
    for i = 1, (ATTACHMENTS_MAX_SEND or 12) do
        if not HasSendMailItem(i) then return i end
    end
end

local function StopFilling(expected)
    if expected and run ~= expected then return end
    local old = run
    run = nil
    local ok, err = true, nil
    if old and old.ticker then ok, err = pcall(old.ticker.Cancel, old.ticker) end
    if old then ns.ReleaseInventoryAction(old.actionToken) end
    if not ok then
        ns.Print("the mail timer could not be cancelled; check the letter.")
        if geterrorhandler then pcall(geterrorhandler(), err) end
    end
end

local function EnsureHook()
    if hooked then return true end
    if not (hooksecurefunc and type(ClickSendMailItemButton) == "function") then return false end
    local ok = pcall(hooksecurefunc, "ClickSendMailItemButton", function()
        if run and issuing ~= run then
            ns.Print("the letter's attachments changed; filling stopped.")
            StopFilling()
        end
    end)
    hooked = ok
    return ok
end

local function Next(active)
    if run ~= active then return end
    local available = MailFrame and MailFrame:IsShown() and SendMailFrame and SendMailFrame:IsShown()
        and not InCombatLockdown() and ns.CursorEmpty()
    if run ~= active then return end
    if not available then return StopFilling(active) end
    local draftSafe = DraftFieldsSafe(active.recipient, true)
    if run ~= active then return end
    if not draftSafe then
        ns.Print("the letter changed; filling stopped.")
        return StopFilling(active)
    end
    local addressed = ns.MailName(active.recipientKey, ns.db.chars) == active.recipient
    if run ~= active then return end
    if not addressed then
        ns.Print("the recipient is no longer unambiguous; filling stopped.")
        return StopFilling(active)
    end
    local status = Attachments(active.expected, active.pending)
    if run ~= active then return end
    if status == "changed" then
        ns.Print("the letter's attachments changed; filling stopped.")
        return StopFilling(active)
    elseif status == "waiting" then
        if active.pending and GetTime() >= active.pending.deadline then
            ns.Print("an attachment could not be confirmed; filling stopped.")
            StopFilling(active)
        end
        return
    end
    if active.pending then
        active.expected[active.pending.slot] = active.pending.item
        active.pending = nil
    end
    local e = table.remove(active.queue, 1)
    if not e then return StopFilling(active) end
    local slot = FreeAttachment()
    if run ~= active then return end
    if not slot then return StopFilling(active) end
    local current = ns.PlaceOf(e.bag, e.slot)
    local safe = ns.VendorMatches(e.snapshot) and current and current.place == "send"
        and current.sendTo == active.recipientKey and not current.bound and not current.locked
    if run ~= active then return end
    if not safe then
        ns.Print("a mail item changed or is no longer for this person; filling stopped.")
        return StopFilling(active)
    end
    if run ~= active then return end
    C_Container.PickupContainerItem(e.bag, e.slot)
    if run ~= active then return end
    local picked = ns.CursorFromSlot(e.snapshot, e.bag, e.slot)
    if run ~= active then return end
    if not picked then
        ns.Print("the mail pickup could not be verified; filling stopped. Check your cursor.")
        return StopFilling(active)
    end
    if run ~= active then return end
    active.pending = {slot=slot, item=e.snapshot, deadline=GetTime() + CONFIRM_TIMEOUT}
    issuing = active
    local ok = pcall(ClickSendMailItemButton)
    if issuing == active then issuing = nil end
    if run ~= active then return end
    if not ok or not ns.CursorEmpty() then
        ns.Print("the attachment could not be placed; filling stopped. Check your cursor.")
        return StopFilling(active)
    end
end

local function Fill(g)
    if InCombatLockdown() or not ns.CursorEmpty() then return end
    if not g.name or ns.MailName(g.to, ns.db.chars) ~= g.name then
        ns.Print("the recipient's address is ambiguous; fill the letter yourself.")
        return
    end
    StopFilling()
    -- the game's Send Mail page
    if SendMailFrame and not SendMailFrame:IsShown() and _G.MailFrameTab2 then _G.MailFrameTab2:Click() end
    if not (SendMailFrame and SendMailFrame:IsShown()) then return end
    if not SendMailNameEditBox then return end
    local existingName = SendMailNameEditBox:GetText()
    if (existingName ~= "" and existingName ~= g.name) or not ns.MailDraftSafe(existingName, false) then
        ns.Print("use an empty letter for this recipient; the current draft was not changed.")
        return
    end
    if not (EnsureHook() and GetSendMailItem and GetSendMailItemLink) then
        ns.Print("attachment verification is unavailable; the letter was not changed.")
        return
    end
    if hookedPage ~= SendMailFrame then
        if not SendMailFrame.HookScript then
            ns.Print("the mail page cannot be monitored; the letter was not changed.")
            return
        end
        SendMailFrame:HookScript("OnHide", function() StopFilling() end)
        hookedPage = SendMailFrame
    end
    local actionToken = ns.AcquireInventoryAction("filling a letter")
    if not actionToken then return end
    local active = {recipient=g.name, recipientKey=g.to, queue={}, expected={}, actionToken=actionToken}
    local adding = math.min(#g.items, ATTACHMENTS_MAX_SEND or 12)
    for i = 1, adding do table.insert(active.queue, g.items[i]) end
    local more = #g.items - adding
    run = active
    local named, nameError = pcall(SendMailNameEditBox.SetText, SendMailNameEditBox, g.name)
    if not named or run ~= active then
        StopFilling(active)
        if not named then ns.Print("the recipient could not be set; filling stopped.") end
        if not named and geterrorhandler then geterrorhandler()(nameError) end
        return
    end
    local ok, ticker = pcall(C_Timer.NewTicker, STEP, function()
        local ran, err = pcall(Next, active)
        if not ran then
            if run == active then
                StopFilling(active)
                ns.Print("letter filling failed; check the letter and cursor.")
            end
            if geterrorhandler then geterrorhandler()(err) end
        end
    end)
    if not ok or not ticker then
        StopFilling(active)
        ns.Print("letter filling could not start; check the recipient.")
        if not ok and geterrorhandler then geterrorhandler()(ticker) end
        return
    end
    if run ~= active then ticker:Cancel(); return end
    active.ticker = ticker
    ns.Print(string.format("filling a letter to %s with up to %d item%s: press Send.%s", g.display, adding, adding == 1 and "" or "s",
        more > 0 and string.format(" %d more go in the next one.", more) or ""))
end

---------------------------------------------------------------------------
-- The window beside the mail frame
---------------------------------------------------------------------------

local function Row(i)
    local row = ns.UI.Row(window.body, ROW_H)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    row:SetPoint("RIGHT")
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(28, 28)
    row.icon:SetPoint("LEFT", 4, 0)
    row.icon:SetTexture("Interface\\Icons\\INV_Letter_15")
    row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    row.name = ns.UI.Text(row, "GameFontNormal")
    row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 8, -1)
    row.count = ns.UI.Text(row, "GameFontHighlightSmall")
    row.count:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -3)
    row.fill = ns.UI.Button(row, "Fill letter", 96, 22)
    row.fill:SetPoint("RIGHT", -4, 0)
    row.name:SetPoint("RIGHT", row.fill, "LEFT", -8, 0)
    row.name:SetWordWrap(false)
    row.fill:SetScript("OnClick", function() if row.group then Fill(row.group) end end)
    ns.UI.Tooltip(row.fill, { "Fill letter", "Their name and their items on a new letter. You press Send." })
    -- the items, in the tooltip of the row
    row:SetScript("OnEnter", function(self)
        if not self.group then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Send to " .. self.group.display)
        GameTooltip:AddLine("Click to review this letter and later letters.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row:SetScript("OnClick", function(self)
        if self.group then reviewKey = self.group.to; ns.RefreshMail() end
    end)
    return row
end

local function ItemRow(i)
    local row = ns.UI.Row(window.body, ROW_H)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    row:SetPoint("RIGHT")
    row.name = ns.UI.Text(row, "GameFontHighlightSmall")
    row.name:SetPoint("TOPLEFT", 6, -4)
    row.name:SetPoint("RIGHT", -4, 0)
    row.name:SetWordWrap(false)
    row.section = ns.UI.Text(row, "GameFontDisableSmall")
    row.section:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -3)
    row:SetScript("OnEnter", function(self)
        if not (self.item and self.item.link) then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetHyperlink(self.item.link)
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return row
end

local function Create()
    window = ns.UI.Companion("BagBuddyMail", "Send", WIDTH, 120, MailFrame, function(aside)
        StopFilling()
        if not aside and not reviewActive and MailFrame and MailFrame:IsShown() then suppressed = true end
    end)
    window:SetAvoidProvider(function() return _G.OpenMailFrame end)
    -- (owner, 0.1.380) back beside the mail when the window it made room for closes
    window.onRoom = function() ns.RefreshMail() end
    window.scroll = ns.UI.Scroll(window, WIDTH - 44)
    window.scroll:SetPoint("TOPLEFT", 12, -64)
    window.scroll:SetPoint("BOTTOMRIGHT", -28, 72)
    window.scroll:EnableMouseWheel(true)
    window.scroll:SetScript("OnMouseWheel", function(self, delta)
        local offset = (tonumber((self:GetVerticalScroll())) or 0) - delta * ROW_H
        local range = tonumber((self:GetVerticalScrollRange())) or 0
        self:SetVerticalScroll(math.max(0, math.min(range, offset)))
    end)
    window.body = window.scroll.content
    window.intro = ns.UI.Text(window, "GameFontHighlightSmall")
    window.intro:SetPoint("TOPLEFT", 64, -34)
    window.intro:SetPoint("RIGHT", -16, 0)
    window.intro:SetWordWrap(false)
    window.intro:SetText("Fill a letter for your characters and friends; you press Send.")
    window.introHit = CreateFrame("Frame", nil, window)
    window.introHit:SetAllPoints(window.intro)
    window.introHit:EnableMouse(true)
    ns.UI.Tooltip(window.introHit, function(tip)
        tip:SetText(window.reviewGroup and ("Review for " .. window.reviewGroup.display)
            or "Fill a letter for your characters and friends; you press Send.")
    end)
    local ask = ns.UI.Button(window, "Ask for items", WIDTH - 24, 22)
    ask:SetPoint("BOTTOMLEFT", 12, 38)
    ask:SetScript("OnClick", function()
        askOpen = true
        reviewKey = nil
        ns.RefreshMail()
    end)
    ns.UI.Tooltip(ask, { "Ask for items", "Ask one of your characters or a friend for gear for your roles and materials for your professions, all in one letter. You press Send." })
    local review = ns.UI.Button(window, "Review request", 128, 22)
    review:SetPoint("BOTTOMLEFT", 12, 10)
    review:SetScript("OnClick", ns.ReviewCooperationRequest)
    ns.UI.Tooltip(review, { "Review request", "Open a request letter first. Nothing is accepted until you confirm." })
    local permissions = ns.UI.Button(window, "Accepted requests", 128, 22)
    permissions:SetPoint("BOTTOMRIGHT", -12, 10)
    permissions:SetScript("OnClick", function(self) ns.CooperationPermissions(self) end)
    ns.UI.Tooltip(permissions, { "Accepted requests", "View and forget requests by sender and purpose." })
    window.controls = {ask, review, permissions}
    window.back = ns.UI.Button(window, "Back", 128, 22)
    window.back:SetPoint("BOTTOMLEFT", 12, 10)
    window.back:SetScript("OnClick", function() reviewKey = nil; askOpen = false; ns.RefreshMail() end)
    window.fill = ns.UI.Button(window, "Fill letter", 128, 22)
    window.fill:SetPoint("BOTTOMRIGHT", -12, 10)
    window.fill:SetScript("OnClick", function() if window.reviewGroup then Fill(window.reviewGroup) end end)
    ns.UI.Tooltip(window.fill, { "Fill letter", "Fill only this letter's items. Review it and press Send yourself." })
    window.askFill = ns.UI.Button(window, "Fill request", 128, 22)
    window.askFill:SetPoint("BOTTOMRIGHT", -12, 10)
    window.askFill:SetScript("OnClick", function() ns.FillMailRequest() end)
    ns.UI.Tooltip(window.askFill, { "Fill request", "Opens a new letter with whom you chose and everything ticked; what the letter said before is replaced. Review it and press Send yourself." })
    window.rows, window.itemRows = {}, {}
end

---------------------------------------------------------------------------
-- The request view (owner, 0.1.375): whom, then ticks for gear and professions; one letter
---------------------------------------------------------------------------

local ASK_ROW = 24

local function AskAddress()
    return asking.to and ns.MailName(asking.to, ns.db.chars) or nil
end

local function AskTick(parent)
    local row = ns.UI.Row(parent, ASK_ROW)
    row.check = ns.UI.Checkbox(row)
    row.check:SetPoint("LEFT", 2, 0)
    row:Track(row.check)
    row.label = ns.UI.Text(row, "GameFontHighlight")
    row.label:SetPoint("LEFT", row.check, "RIGHT", 4, 0)
    row.note = ns.UI.Text(row, "GameFontDisableSmall")
    row.note:SetPoint("LEFT", row.label, "RIGHT", 6, 0)
    row.note:SetPoint("RIGHT", -4, 0)
    row.note:SetWordWrap(false)
    local function Toggle()
        if not row.set then return end
        row.set[row.key] = not row.set[row.key] or nil
        row.check:SetChecked(row.set[row.key] == true)
        ns.RefreshMail()
    end
    row:SetScript("OnClick", Toggle)
    row.check:SetScript("OnClick", Toggle)
    return row
end

local function BuildAsk()
    local f = CreateFrame("Frame", nil, window.body)
    f:SetPoint("TOPLEFT")
    f:SetPoint("RIGHT")
    f.toLabel = ns.UI.Text(f, "GameFontNormal")
    f.toLabel:SetPoint("TOPLEFT", 6, -8)
    f.toLabel:SetText("To:")
    f.to = ns.UI.Button(f, "Choose...", 190, 22)
    f.to:SetPoint("TOPLEFT", 40, -3)
    f.to:SetScript("OnClick", function(self)
        ns.AskRecipient(self, function(key)
            if not (askOpen and window and window:IsShown()) then return end
            asking.to = key
            ns.RefreshMail()
        end)
    end)
    ns.UI.Tooltip(f.to, { "Ask whom", "One of your characters or a friend; the letter goes to them." })
    f.gear = ns.UI.SectionHeader(f)
    f.gear:Set("Gear for your roles")
    f.professions = ns.UI.SectionHeader(f)
    f.professions:Set("Materials for your professions")
    f.none = ns.UI.Text(f, "GameFontDisableSmall")
    f.none:SetText("No professions on this character.")
    f.roleRows, f.profRows = {}, {}
    return f
end

local function RefreshAsk()
    askView = askView or BuildAsk()
    local f = askView
    local choices = ns.CooperationChoices()
    f.to:SetText(asking.to and ns.RecipientText(asking.to, true) or "Choose...")
    local y = 30
    local function Place(frame, height)
        frame:ClearAllPoints()
        frame:SetPoint("TOPLEFT", 0, -y)
        frame:SetPoint("RIGHT")
        y = y + height
    end
    Place(f.gear, f.gear.height)
    for i, role in ipairs(choices.roles) do
        local row = f.roleRows[i] or AskTick(f)
        f.roleRows[i], row.set, row.key = row, asking.roles, role.key
        row.label:SetText(role.label .. " gear")
        row.note:SetText("")
        row.check:SetChecked(asking.roles[role.key] == true)
        Place(row, ASK_ROW)
        row:Show()
    end
    Place(f.professions, f.professions.height)
    local known = {}
    for i, p in ipairs(choices.professions) do
        known[p.id] = true
        local row = f.profRows[i] or AskTick(f)
        f.profRows[i], row.set, row.key = row, asking.professions, p.id
        row.label:SetText(p.name .. " " .. (p.rank or 0))
        row.note:SetText(not p.scanned and "materials not scanned yet"
            or (p.count == 1 and "1 material" or (p.count .. " materials")))
        row.check:SetChecked(asking.professions[p.id] == true)
        Place(row, ASK_ROW)
        row:Show()
    end
    for i = #choices.professions + 1, #f.profRows do f.profRows[i]:Hide() end
    -- (a profession you no longer have is not asked for)
    for id in pairs(asking.professions) do if not known[id] then asking.professions[id] = nil end end
    f.none:SetShown(#choices.professions == 0)
    if #choices.professions == 0 then
        f.none:ClearAllPoints()
        f.none:SetPoint("TOPLEFT", 6, -(y + 4))
        y = y + ASK_ROW
    end
    f:SetHeight(y)
    f:Show()
    local any = next(asking.roles) ~= nil or next(asking.professions) ~= nil
    window.askFill:SetEnabled(any and AskAddress() ~= nil)
    return y
end

-- the "Fill request" click: the letter with everything ticked, to whom you chose
function ns.FillMailRequest()
    if not askOpen then return false end
    if not asking.to then
        ns.Print("choose whom to ask first.")
        return false
    end
    local address = AskAddress()
    if not address then
        ns.Print("two of your characters share that name; type it on the letter yourself.")
        return false
    end
    StopFilling()
    local ok = ns.PrepareCooperationRequest({ roles = asking.roles, professions = asking.professions }, address)
    ns.RefreshMail()
    return ok
end

function ns.RefreshMail()
    if not (ns.Full() and MailFrame and MailFrame:IsShown()) then
        if window then window:Hide() end
        return
    end
    if suppressed or reviewActive then return end
    plan = ns.MailPlan(BagEntries(), ns.db.chars)
    if not window then
        local ok, err = pcall(Create)
        if not ok then
            window = nil
            ns.Print("could not build the mail window: " .. tostring(err))
            return
        end
    end
    local group
    for _, g in ipairs(plan) do if g.to == reviewKey then group = g; break end end
    if reviewKey and not group then reviewKey = nil end
    if askOpen then group = nil end
    window.reviewGroup = group
    window.intro:SetText(askOpen and "Ask for items, all in one letter; you press Send."
        or group and ("Review for " .. group.display)
        or "Fill a letter for your characters and friends; you press Send.")
    for _, control in ipairs(window.controls) do control:SetShown(not group and not askOpen) end
    window.back:SetShown(group ~= nil or askOpen)
    window.fill:SetShown(group ~= nil)
    window.askFill:SetShown(askOpen)
    if askView then askView:SetShown(askOpen) end
    local askHeight
    if askOpen then
        for _, row in ipairs(window.rows) do row:Hide() end
        for _, row in ipairs(window.itemRows) do row:Hide() end
        askHeight = RefreshAsk()
    elseif group then
        for _, row in ipairs(window.rows) do row:Hide() end
        for i, e in ipairs(group.items) do
            local row = window.itemRows[i] or ItemRow(i)
            window.itemRows[i], row.item = row, e
            row.name:SetText((e.link or e.f.name or "?") .. ((e.count or 1) > 1 and (" x" .. e.count) or ""))
            row.section:SetText(i <= (ATTACHMENTS_MAX_SEND or 12) and "This letter" or "Later letter")
            row:Show()
        end
        for i = #group.items + 1, #window.itemRows do window.itemRows[i]:Hide() end
    else
        for _, row in ipairs(window.itemRows) do row:Hide() end
        for i, g in ipairs(plan) do
            local row = window.rows[i] or Row(i)
            window.rows[i] = row
            row.group = g
            row.name:SetText(g.display)
            local now = math.min(#g.items, ATTACHMENTS_MAX_SEND or 12)
            local later = #g.items - now
            row.count:SetText(now .. " now" .. (later > 0 and (", " .. later .. " later") or ""))
            row:Show()
        end
        for i = #plan + 1, #window.rows do window.rows[i]:Hide() end
    end
    local count = group and #group.items or #plan
    local height = askHeight or count * ROW_H
    window.body:SetHeight(math.max(1, height))
    local scale = (tonumber((window:GetEffectiveScale())) or 1) / (tonumber((UIParent:GetEffectiveScale())) or 1)
    local available = ((tonumber((UIParent:GetHeight())) or 600) - 16) / scale
    window:SetHeight(math.min(available, math.max(174, 64 + height + 70)))
    if window:Place() then window:Show() end
end

function ns.SuspendMailForRequest()
    if not (MailFrame and MailFrame:IsShown()) then return false end
    reviewActive = true
    StopFilling()
    if window then window:Hide() end
    return true
end

function ns.FinishMailRequest(returnToMail)
    if not reviewActive then return end
    reviewActive = false
    if returnToMail and MailFrame and MailFrame:IsShown() and not suppressed then
        ns.RefreshMail()
    else
        suppressed = true
    end
end

local function Soon()
    if refreshPending then return end
    local pending = {}
    refreshPending = pending
    local currentVisit = visit
    C_Timer.After(0.2, function()
        if refreshPending ~= pending then return end
        refreshPending = nil
        if currentVisit == visit and window and window:IsShown() and MailFrame and MailFrame:IsShown()
            and not suppressed and not reviewActive then
            ns.RefreshMail()
        end
    end)
end

ns.On("loaded", function()
    if not ns.Full() then return end
    local hooked = false
    local events = CreateFrame("Frame")
    for _, event in ipairs({ "MAIL_SHOW", "MAIL_CLOSED", "BAG_UPDATE_DELAYED", "MAIL_SEND_SUCCESS" }) do
        pcall(events.RegisterEvent, events, event)
    end
    events:SetScript("OnEvent", function(_, event)
        if event == "MAIL_CLOSED" then
            visit = visit + 1
            refreshPending = nil
            reviewActive = false
            StopFilling()
            reviewKey = nil
            askOpen, asking = false, { roles = {}, professions = {} }
            if window then window:Hide() end
        elseif event == "MAIL_SEND_SUCCESS" then
            StopFilling()
            Soon()
        elseif event == "MAIL_SHOW" then
            visit = visit + 1
            refreshPending = nil
            local currentVisit = visit
            suppressed = false
            -- (owner, 0.1.282: it stayed open after the mailbox closed) closes with the mail frame
            -- itself, whatever closed it (MailFrame may load only now)
            if MailFrame and not hooked then
                hooked = true
                MailFrame:HookScript("OnHide", function()
                    visit = visit + 1
                    refreshPending = nil
                    reviewActive = false
                    StopFilling()
                    if window then window:Hide() end
                end)
            end
            -- (after the game has opened its mail frame)
            C_Timer.After(0, function()
                if currentVisit == visit and MailFrame and MailFrame:IsShown() then ns.RefreshMail() end
            end)
        elseif window and window:IsShown() and MailFrame and MailFrame:IsShown() then
            Soon()
        end
    end)
    ns.On("placesChanged", function()
        if window and window:IsShown() and MailFrame and MailFrame:IsShown() then Soon() end
    end)
end)
