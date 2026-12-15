--[[
Bag Buddy - at the mailbox (owner, 0.1.271): what goes to another character (Send to: a Send list of
yours, or one of your characters who uses it, Rules.lua) is listed by whom in a small window beside
the mail frame. A click fills in a letter: the name, and as many of their items as one letter takes.
You press the game's Send yourself; then the next letter.
Full mode only. Never sends mail by itself.
]]

local ADDON, ns = ...

local STEP = 0.1          -- seconds between two items put on the letter
local ROW_H = 40
local WIDTH = 300

---------------------------------------------------------------------------
-- The plan (pure, tested in the smoke test)
---------------------------------------------------------------------------

-- the name a letter goes to: a character of yours by their name only (the same realm, no surname),
-- a friend as you typed it
function ns.MailName(key, chars)
    local c = chars and chars[key]
    if not c then return key end
    if c.short then return c.short end
    local name = c.name or key:match("^(.-)%-") or key
    return name:match("^(%S+)") or name
end

-- what to send, by whom: { { to, name, display, items = { entries } } }, the most items first
function ns.MailPlan(entries, chars)
    local by, list = {}, {}
    for _, e in ipairs(entries) do
        if e.place == "send" and e.sendTo and not e.bound then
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

local window, plan, queue
local ticker

local function BagEntries()
    local list = {}
    for _, bag in ipairs(ns.CarriedBags()) do
        for slot = 1, (C_Container.GetContainerNumSlots(bag) or 0) do
            local e = ns.PlaceOf(bag, slot)
            if e then table.insert(list, e) end
        end
    end
    return list
end

local function FreeAttachments()
    local n = 0
    for i = 1, (ATTACHMENTS_MAX_SEND or 12) do
        if not (HasSendMailItem and HasSendMailItem(i)) then n = n + 1 end
    end
    return n
end

local function StopFilling()
    if ticker then ticker:Cancel() end
    ticker, queue = nil, nil
end

local function Next()
    local e = queue and table.remove(queue, 1)
    if not e or not (MailFrame and MailFrame:IsShown()) or InCombatLockdown() then return StopFilling() end
    local info = C_Container.GetContainerItemInfo(e.bag, e.slot)
    -- (still the same item, and not on a letter already: an attached item is locked)
    if not info or info.itemID ~= e.itemID or info.isLocked then return end
    ClearCursor()
    C_Container.PickupContainerItem(e.bag, e.slot)
    if ClickSendMailItemButton then ClickSendMailItemButton() end
    if CursorHasItem() then
        -- (the letter is full, or the item cannot be mailed)
        ClearCursor()
        StopFilling()
    end
end

local function Fill(g)
    if InCombatLockdown() or CursorHasItem() then return end
    StopFilling()
    -- the game's Send Mail page
    if SendMailFrame and not SendMailFrame:IsShown() and _G.MailFrameTab2 then _G.MailFrameTab2:Click() end
    if not (SendMailFrame and SendMailFrame:IsShown()) then return end
    if SendMailNameEditBox then SendMailNameEditBox:SetText(g.name) end
    queue = {}
    local room = FreeAttachments()
    for _, e in ipairs(g.items) do
        if #queue >= room then break end
        table.insert(queue, e)
    end
    local more = #g.items - #queue
    ticker = C_Timer.NewTicker(STEP, Next, #queue + 1)
    ns.Print(string.format("a letter to %s with %d item%s: press Send.%s", g.display, #queue, #queue == 1 and "" or "s",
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
    row.fill:SetScript("OnClick", function() if row.group then Fill(row.group) end end)
    ns.UI.Tooltip(row.fill, { "Fill letter", "Their name and their items on a new letter. You press Send." })
    -- the items, in the tooltip of the row
    row:SetScript("OnEnter", function(self)
        if not self.group then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Send to " .. self.group.display)
        for _, e in ipairs(self.group.items) do
            GameTooltip:AddLine((e.link or "?") .. ((e.count or 1) > 1 and (" x" .. e.count) or ""), 1, 1, 1)
        end
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return row
end

local function Create()
    window = ns.UI.Window("BagBuddyMail", "Send", WIDTH, 120)
    window.body = CreateFrame("Frame", nil, window)
    window.body:SetPoint("TOPLEFT", 12, -64)
    window.body:SetPoint("RIGHT", -12, 0)
    window.body:SetHeight(1)
    window.intro = ns.UI.Text(window, "GameFontHighlightSmall")
    window.intro:SetPoint("TOPLEFT", 64, -34)
    window.intro:SetPoint("RIGHT", -16, 0)
    window.intro:SetWordWrap(true)
    window.intro:SetText("For your other characters and friends. A click fills in the letter; you press Send.")
    window.rows = {}
end

function ns.RefreshMail()
    if not (ns.Full() and MailFrame and MailFrame:IsShown()) then
        if window then window:Hide() end
        return
    end
    plan = ns.MailPlan(BagEntries(), ns.db.chars)
    if #plan == 0 then
        if window then window:Hide() end
        return
    end
    if not window then
        local ok, err = pcall(Create)
        if not ok then
            window = nil
            ns.Print("could not build the mail window: " .. tostring(err))
            return
        end
    end
    for i, g in ipairs(plan) do
        local row = window.rows[i] or Row(i)
        window.rows[i] = row
        row.group = g
        row.name:SetText(g.display)
        row.count:SetText(#g.items == 1 and "1 item" or (#g.items .. " items"))
        row:Show()
    end
    for i = #plan + 1, #window.rows do window.rows[i]:Hide() end
    window:SetHeight(64 + #plan * ROW_H + 16)
    window:ClearAllPoints()
    window:SetPoint("TOPLEFT", MailFrame, "TOPRIGHT", 8, 0)
    window:Show()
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
            StopFilling()
            if window then window:Hide() end
        elseif event == "MAIL_SHOW" then
            -- (owner, 0.1.282: it stayed open after the mailbox closed) closes with the mail frame
            -- itself, whatever closed it (MailFrame may load only now)
            if MailFrame and not hooked then
                hooked = true
                MailFrame:HookScript("OnHide", function()
                    StopFilling()
                    if window then window:Hide() end
                end)
            end
            -- (after the game has opened its mail frame)
            C_Timer.After(0, ns.RefreshMail)
        elseif window and window:IsShown() or event == "MAIL_SEND_SUCCESS" then
            C_Timer.After(0.2, ns.RefreshMail)
        end
    end)
    ns.On("placesChanged", function() if window and window:IsShown() then ns.RefreshMail() end end)
end)
