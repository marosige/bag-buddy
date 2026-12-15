--[[
Bag Buddy - the widget (docs/vision.md, "The widget"; full mode). Like a small quest tracker, not a
phone widget: a terse to-do in the quest log's colours (red, orange, yellow, green, grey), often empty.
It sits left of the game's backpack button, where the bag slots were: with the widget on, the game's
four bag slots, the reagent bag's and the keyring's are out of sight and take no clicks (owner,
0.1.306: only the backpack; your bags are in the bag window's "Show bag slots"). Always there: "All
set" when there is nothing to do.

What it says (pure ns.WidgetTasks, from the state of your bags, the remembered bank and the place):
- bags nearly full: go and sell first (more places to do it), else go to a bank and pack, else throw
  away finished quest items, else make room (Clean Up);
- finished quest items to throw away, many things to sell (when the bags are not full yet);
- items waiting for someone at a mailbox;
- in a city (resting), the auction house when its prices are old or missing.
]]

local ADDON, ns = ...

local LOW = 4                     -- free slots at or under this: the bags are nearly full
local MANY_TO_SELL = 10           -- this many vendor slots: worth a trip even with room
local SCAN_OLD = 3 * 24 * 3600    -- an auction scan older than this is stale

-- the quest log's colours, by how urgent
local COLOURS = {
    red = { 1, 0.1, 0.1 }, orange = { 1, 0.5, 0.25 }, yellow = { 1, 0.82, 0 },
    green = { 0.25, 0.75, 0.25 }, grey = { 0.6, 0.6, 0.6 },
}
local GAME_COLOUR = { red = "impossible", orange = "verydifficult", yellow = "difficult",
    green = "standard", grey = "trivial" }

local function Colour(key)
    local game = _G.QuestDifficultyColors and _G.QuestDifficultyColors[GAME_COLOUR[key]]
    if game and game.r then return game.r, game.g, game.b end
    local c = COLOURS[key] or COLOURS.yellow
    return c[1], c[2], c[3]
end

local function Days(seconds)
    local days = math.floor(seconds / 86400)
    return days == 1 and "a day" or (days .. " days")
end

local function Plural(n, one, many)
    return n .. " " .. (n == 1 and one or many)
end

-- (pure) the to-do from what is known. s: free, sell (vendor or auction slots in the bags), bank
-- (slots in the bags that belong in the bank), discard (finished quest item slots), send = { {name,
-- count} }, scanAge (seconds, nil = never), scanWanted, resting, at = "bank" | "vendor" | "mail" |
-- "auction" | nil. Each task: key, text, colour, tip, open (a window to open on a click, or nil)
function ns.WidgetTasks(s)
    local list = {}
    local function Add(t) table.insert(list, t) end
    local full = s.free == 0
    if s.free <= LOW then
        if s.sell > 0 and s.at ~= "vendor" then
            Add({ key = "sell", colour = full and "red" or "orange",
                text = full and "Bags full: go and sell" or "Go and sell: few free slots",
                tip = Plural(s.sell, "slot holds", "slots hold") .. " things to sell. Any vendor will do." })
        elseif s.bank > 0 and s.at ~= "bank" then
            Add({ key = "bank", colour = full and "red" or "orange",
                text = full and "Bags full: go to a bank" or "Go to a bank and pack: few free slots",
                tip = Plural(s.bank, "slot holds", "slots hold") .. " things for the bank. Pack Bags puts them away." })
        elseif s.discard > 0 then
            Add({ key = "discard", colour = full and "red" or "orange", open = "cleanup",
                text = "Throw away " .. Plural(s.discard, "finished quest item", "finished quest items"),
                tip = "Their quests are done. Click to see them in Clean Up." })
        else
            Add({ key = "room", colour = full and "red" or "orange", open = "cleanup",
                text = full and "Bags full: make room" or "Make room: few free slots",
                tip = "Nothing is clearly spare. Click to see what Clean Up would let go." })
        end
    else
        if s.discard > 0 then
            Add({ key = "discard", colour = "yellow", open = "cleanup",
                text = "Throw away " .. Plural(s.discard, "finished quest item", "finished quest items"),
                tip = "Their quests are done. Click to see them in Clean Up." })
        end
        if s.sell >= MANY_TO_SELL and s.at ~= "vendor" then
            Add({ key = "sell", colour = "green", text = "Sell at the next vendor",
                tip = Plural(s.sell, "slot holds", "slots hold") .. " things to sell." })
        end
    end
    if s.at ~= "mail" then
        for _, p in ipairs(s.send or {}) do
            Add({ key = "send:" .. p.name, colour = "green",
                text = "At a mailbox: " .. Plural(p.count, "item", "items") .. " for " .. p.name,
                tip = "Bag Buddy fills the letter when you open a mailbox. They wait in the bank until a Send Run." })
        end
    end
    if s.scanWanted and s.resting and s.at ~= "auction" and (not s.scanAge or s.scanAge > SCAN_OLD) then
        Add({ key = "scan", colour = "grey",
            text = s.scanAge and ("Scan the auction house: " .. Days(s.scanAge) .. " old") or "Scan the auction house",
            tip = s.scanAge and "Prices change: a new scan keeps selling right."
                or "Bag Buddy knows no prices here yet. Scan Prices is beside the auction house's money." })
    end
    return list
end

---------------------------------------------------------------------------
-- What is known now
---------------------------------------------------------------------------

local at

local function FreeSlots()
    local free = 0
    for bag = 0, (NUM_BAG_SLOTS or 4) do
        local n, family = C_Container.GetContainerNumFreeSlots(bag)
        if (family or 0) == 0 then free = free + (n or 0) end
    end
    return free
end

local function State()
    local s = { free = FreeSlots(), sell = 0, bank = 0, discard = 0, send = {}, at = at,
        scanWanted = ns.ScanWanted and ns.ScanWanted(), resting = IsResting and IsResting() or false }
    local last = ns.LastAuctionScan and ns.LastAuctionScan()
    s.scanAge = last and math.max(0, time() - last) or nil
    local carried = ns.CarriedBags()
    local mine = {}
    for _, b in ipairs(carried) do mine[b] = true end
    local discard = ns.DiscardSet()
    local entries = ns.Evaluate(carried, nil, ns.RememberedBank())
    for _, e in ipairs(entries) do
        if mine[e.bag] then
            if discard[e.itemID] then
                s.discard = s.discard + 1
            elseif e.place == "sell" then
                s.sell = s.sell + 1
            elseif e.place == "bank" or e.place == "send" then
                s.bank = s.bank + 1
            end
        end
    end
    for _, p in ipairs(ns.MailPlan(entries, ns.db.chars or {})) do
        table.insert(s.send, { name = p.name, count = #p.items })
    end
    return s
end

ns.WidgetState = State   -- (for the smoke test and /bab debug)

---------------------------------------------------------------------------
-- The frame
---------------------------------------------------------------------------

local LINE_H, WIDTH = 16, 240
local SHOWN = 2   -- lines that fit in the bar

local widget, lines = nil, {}

local function Line(i)
    local b = lines[i]
    if b then return b end
    b = CreateFrame("Button", nil, widget)
    b:SetHeight(LINE_H)
    b:RegisterForClicks("LeftButtonUp")
    b.dash = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.dash:SetPoint("LEFT", 4, 0)
    b.dash:SetText("-")
    b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.text:SetPoint("LEFT", 14, 0)
    b.text:SetPoint("RIGHT", 0, 0)
    b.text:SetJustifyH("LEFT")
    b.text:SetWordWrap(false)
    b:SetScript("OnEnter", function(self)
        if not self.task then return end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(self.task.text, Colour(self.task.colour))
        GameTooltip:AddLine(self.task.tip, 1, 1, 1, true)
        GameTooltip:Show()
        self.text:SetTextColor(1, 1, 1)
    end)
    b:SetScript("OnLeave", function(self)
        GameTooltip:Hide()
        if self.task then self.text:SetTextColor(Colour(self.task.colour)) end
    end)
    b:SetScript("OnClick", function(self)
        if self.task and self.task.open then ns.OpenWindow(self.task.open) end
    end)
    lines[i] = b
    return b
end

-- the game's bag slots beside the backpack (not the backpack): out of sight and not clickable while
-- the widget is on. Only their alpha and mouse, and the bar's frame art around the backpack alone:
-- nothing of the game's is replaced, its layout runs as before
local function SlotButtons()
    local list = {}
    for i = 0, 3 do
        local b = _G["CharacterBag" .. i .. "Slot"]
        if b then table.insert(list, b) end
    end
    for _, name in ipairs({ "CharacterReagentBag0Slot", "KeyRingButton", "BagBarExpandToggle" }) do
        if _G[name] then table.insert(list, _G[name]) end
    end
    return list
end

local hidden

local function Dividers(alpha)
    local bar = _G.BagsBar
    for _, key in ipairs({ "HorizontalDividersPool", "VerticalDividersPool" }) do
        local pool = bar and bar[key]
        if pool and pool.EnumerateActive then
            for divider in pool:EnumerateActive() do divider:SetAlpha(alpha) end
        end
    end
end

local function GameSlots(hide)
    if hide == hidden then return end
    hidden = hide
    for _, b in ipairs(SlotButtons()) do
        b:SetAlpha(hide and 0 or 1)
        b:EnableMouse(not hide)
    end
    Dividers(hide and 0 or 1)
    -- (owner, 0.1.308) the bag bar's frame around the backpack alone: the widget is a bar of its own
    local bar, backpack = _G.BagsBar, _G.MainMenuBarBackpackButton
    local art = bar and bar.BorderArt
    if art and backpack then
        local around = hide and backpack or bar
        art:ClearAllPoints()
        art:SetPoint("TOPLEFT", around, "TOPLEFT", -6, 6)
        art:SetPoint("BOTTOMRIGHT", around, "BOTTOMRIGHT", 5, -5)
    end
end

-- where the hidden slots were: from the leftmost one to the backpack (nil: not known)
local function SlotsLeft()
    local left
    for _, b in ipairs(SlotButtons()) do
        local x = b:IsShown() and tonumber((b:GetLeft()))
        if x then left = math.min(left or x, x) end
    end
    return left
end

-- (owner, 0.1.307-308: a bar of its own, as if Blizzard had put it there) where the hidden slots
-- were, from the leftmost of them to the backpack, a gap between the two frames, bottoms level, as
-- tall as the backpack or more
-- (owner, 0.1.311: 16 left the first bag slot's edge in sight, and its light when the bags open)
-- our frame reaches 8 px outside: right up to the backpack, over the bag bar's frame there
local GAP = 8
local function Anchor(height)
    widget:ClearAllPoints()
    local backpack = _G.MainMenuBarBackpackButton
    local width = WIDTH
    if backpack and backpack:IsVisible() then
        local right = tonumber((backpack:GetLeft()))
        local left = SlotsLeft()
        if left and right and right - left > 120 then width = right - left - GAP end
        local h = tonumber((backpack:GetHeight())) or 0
        widget:SetSize(width, math.max(height, h))
        widget:SetPoint("BOTTOMRIGHT", backpack, "BOTTOMLEFT", -GAP, 0)
    else
        widget:SetSize(width, height)
        widget:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", -60, 12)
    end
end

local ALL_SET = { key = "done", colour = "grey", text = "All set: nothing to do",
    tip = "Your bags are in order. Bag Buddy says here when they need something." }

function ns.RefreshWidget()
    if not widget then return end
    local on = ns.db.showWidget ~= false
    GameSlots(on)
    widget:SetShown(on)
    if not on then return end
    local tasks = ns.WidgetTasks(State())
    if #tasks == 0 then tasks = { ALL_SET } end
    -- (owner, 0.1.312) the bar keeps its height: the two most urgent, then a grey "+N" bottom right
    -- for the rest (its tooltip lists them)
    local shown = math.min(#tasks, SHOWN)
    Anchor(shown * LINE_H + 12)
    local top = math.floor(((tonumber((widget:GetHeight())) or 0) - shown * LINE_H) / 2)
    local rest = {}
    for i = shown + 1, #tasks do table.insert(rest, tasks[i]) end
    for i = 1, shown do
        local t = tasks[i]
        local b = Line(i)
        b.task = t
        b.text:SetText(t.text)
        b.text:SetTextColor(Colour(t.colour))
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", widget, "TOPLEFT", 4, -top - (i - 1) * LINE_H)
        -- (the last line leaves room for the "+N")
        b:SetPoint("RIGHT", widget, "RIGHT", (i == shown and #rest > 0) and -30 or -4, 0)
        b:Show()
    end
    for i = shown + 1, #lines do lines[i]:Hide() end
    widget.more.rest = rest
    widget.more.text:SetText("+" .. #rest)
    widget.more:SetShown(#rest > 0)
end

local pending
local function Soon()
    if pending then return end
    pending = true
    C_Timer.After(0.3, function()
        pending = nil
        local ok, err = pcall(ns.RefreshWidget)
        if not ok then ns.Print("widget: " .. tostring(err)) end
    end)
end

local function Create()
    widget = CreateFrame("Frame", "BagBuddyWidget", UIParent)
    widget:SetSize(WIDTH, LINE_H)
    -- over the bag bar (its strata, above its level)
    local bar = _G.BagsBar
    widget:SetFrameStrata(bar and bar.GetFrameStrata and bar:GetFrameStrata() or "MEDIUM")
    widget:SetFrameLevel((bar and tonumber((bar:GetFrameLevel())) or 52) + 30)
    widget:Hide()
    -- (owner, 0.1.308) the micro menu's own frame and background (Camelot MainMenuBarMicroMenu.xml):
    -- the action bar frame around it, the icon frame background behind; above the bag bar, so
    -- nothing of it shows through
    local back = widget:CreateTexture(nil, "BACKGROUND", nil, -3)
    local border = widget:CreateTexture(nil, "BACKGROUND", nil, -2)
    border:SetPoint("TOPLEFT", -8, 8)
    border:SetPoint("BOTTOMRIGHT", 8, -8)
    if not ns.SetAtlas(border, "UI-HUD-ActionBar-Frame") then border:Hide() end
    if ns.SetAtlas(back, "UI-HUD-ActionBar-IconFrame-Background") then
        -- (owner, 0.1.310: the micro menu's reaches past its frame, over the bag bar's edge here)
        -- inside our own frame only
        back:SetPoint("TOPLEFT", border, "TOPLEFT", 4, -4)
        back:SetPoint("BOTTOMRIGHT", border, "BOTTOMRIGHT", -4, 4)
    else
        back:SetAllPoints()
        back:SetColorTexture(0.05, 0.05, 0.05, 1)
    end
    -- "+N": the tasks that did not fit
    local more = CreateFrame("Button", nil, widget)
    more:SetSize(26, LINE_H)
    more:SetPoint("BOTTOMRIGHT", -2, 3)
    more:SetFrameLevel((tonumber((widget:GetFrameLevel())) or 60) + 2)
    more.text = more:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    more.text:SetPoint("RIGHT", -2, 0)
    more:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
        GameTooltip:SetText("Also to do")
        for _, t in ipairs(self.rest or {}) do
            local r, g, b = Colour(t.colour)
            GameTooltip:AddLine("- " .. t.text, r, g, b, true)
        end
        GameTooltip:Show()
    end)
    more:SetScript("OnLeave", function() GameTooltip:Hide() end)
    more:Hide()
    widget.more = more
    -- an opaque floor under the art, in case its middle lets the bar through
    local floor = widget:CreateTexture(nil, "BACKGROUND", nil, -4)
    floor:SetAllPoints()
    floor:SetColorTexture(0.03, 0.03, 0.03, 1)
end

local PLACES = {
    BANKFRAME_OPENED = "bank", BANKFRAME_CLOSED = false, MERCHANT_SHOW = "vendor", MERCHANT_CLOSED = false,
    MAIL_SHOW = "mail", MAIL_CLOSED = false, AUCTION_HOUSE_SHOW = "auction", AUCTION_HOUSE_CLOSED = false,
}

ns.On("loaded", function()
    if not ns.Full() then return end
    Create()
    local events = CreateFrame("Frame")
    for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_UPDATE_RESTING", "BAG_UPDATE_DELAYED",
        "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "MERCHANT_SHOW", "MERCHANT_CLOSED", "MAIL_SHOW", "MAIL_CLOSED",
        "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED" }) do
        pcall(events.RegisterEvent, events, event)
    end
    events:SetScript("OnEvent", function(_, event)
        local place = PLACES[event]
        if place ~= nil then at = place or nil end
        Soon()
    end)
    ns.On("placesChanged", Soon)
    ns.On("rulesChanged", Soon)
    ns.On("settings", Soon)
    -- the game lays its bar out again (edit mode, a new bag): its dividers come back
    local bar = _G.BagsBar
    if bar and bar.UpdateDividers then
        hooksecurefunc(bar, "UpdateDividers", function() if hidden then Dividers(0) end end)
    end
    Soon()
end)
