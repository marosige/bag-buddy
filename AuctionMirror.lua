--[[
Bag Buddy - the game's own Sell tab beside "Detail" (owner, 2026-12-28: "the item I open stands in the Sell tab too, my prices
and times are written there and the other way round, so the game's Create Auction can be pressed as well"). The item looked at is
put into the Sell tab, and from then on a price or a time changed on one side is changed on the other.

Left alone: another addon's page in the auction house's window, a question the game has open, the Buy and Auctions tabs (a click
on an item in our window opens the Sell tab, and so does opening on "Detail"; nothing else does), and an item you put into the Sell tab yourself (one that is in
our list is shown in "Detail"). Nothing is posted from here.

The two sides are compared, no event is followed back and forth: each value is remembered as both last had it, and the side that
differs from it is the one that changed.
]]

local ADDON, ns = ...

local EVERY, REST, HOLD, TRIES, OPENING = 0.2, 0.4, 0.5, 25, 5

local shown                       -- the item on "Detail" (ns.AuctionQueue's entry); nil: the list, the settings, a closed window
local want, click, tries = false, false, 0   -- it is to be put into the Sell tab; you asked for it with a click; how often it was tried
local opening                     -- the window just opened on "Detail": { from, till }, when the Sell tab is opened for it
local put                         -- the item both sides last had, by its GUID
local told                        -- an item of yours in the Sell tab that "Detail" was told of
local price, time = {}, {}        -- ours, theirs = the value as each side last had it; more at Both()

-- the game's sell frame while it is what you see; and whether the Sell tab may be opened. Another addon's page takes the
-- game's display mode away, covers its frames or hides the window: then neither
local function Sell()
    local ah, modes = _G.AuctionHouseFrame, _G.AuctionHouseFrameDisplayMode
    if not (ah and modes and ah.SetPostItem and ah.GetDisplayMode and ah.IsVisible and ah:IsVisible()) then return nil, false end
    if ah.GetEffectiveAlpha and (tonumber((ah:GetEffectiveAlpha())) or 1) < 0.1 then return nil, false end
    local mode, name = ah:GetDisplayMode(), nil
    for key, m in pairs(modes) do if m == mode then name = key end end
    local part = name and ah[mode[1]]
    if not (part and part:IsVisible()) then return nil, false end
    if name == "ItemSell" or name == "CommoditiesSell" then return part, true end
    return nil, not (ah.BuyDialog and ah.BuyDialog:IsShown())
end

local function Guid(location)
    if not (location and C_Item and C_Item.GetItemGUID) then return nil end
    local ok, guid = pcall(function() return location:IsValid() and C_Item.GetItemGUID(location) or nil end)
    return ok and guid or nil
end

local function Has(e, guid)
    for _, s in ipairs(guid and (e.stacks or { e }) or {}) do if s.guid == guid then return true end end
    return false
end

-- all of it, as "Post" lists it (the game starts with one stack of goods, or with one piece)
local function All(frame, e)
    local most = frame.GetMaxQuantity and tonumber((frame:GetMaxQuantity())) or 1
    if most <= 1 then return end
    frame.QuantityInput:SetQuantity(math.min(e.count, most))
    frame:UpdatePostState()
    -- (the game's own remedy: a number written as the box is shown stays scrolled out of sight)
    local box = frame.QuantityInput.InputBox
    if not (box and box.SetCursorPosition) then return end
    box:SetCursorPosition(0)
    C_Timer.After(0, function() box:SetCursorPosition(0) end)
end

-- into the Sell tab, as a drop on it does (the game looks its auctions up, which answers for "Detail" too) -> its frame, or nil
local function Put(e)
    local from
    for _, s in ipairs(e.stacks or { e }) do if ns.SameSlot(s.identity, s.bag, s.slot) then from = s break end end
    if not (from and ItemLocation) then return nil end
    local ah = _G.AuctionHouseFrame
    local ok, err = pcall(ah.SetPostItem, ah, ItemLocation:CreateFromBagAndSlot(from.bag, from.slot))
    if not ok then
        tries = TRIES   -- (not again and again)
        if geterrorhandler then geterrorhandler()(err) end
        return nil
    end
    local frame = Sell()
    if not (frame and Has(e, Guid(frame:GetItem()))) then return nil end
    ns.AuctionAsked(e, frame == ah.CommoditiesSellFrame)
    return frame
end

-- one value on both sides. at: ours, theirs = as each last had it; loose = the game may still fill it in by itself (it starts
-- with a price of its own, and takes the cheapest one's when the answer comes), so only what is typed counts as yours;
-- typing, since = a value there that has to stand still a moment; hold = until our side has drawn what was taken over.
-- busy = you are typing there. write(value) -> what stands there then, whether it is loose
local function Both(at, ours, theirs, busy, write, take)
    local now = GetTime()
    if at.theirs ~= nil and theirs ~= at.theirs then
        if busy or not at.loose or at.typing == theirs then
            if at.typing ~= theirs then at.typing, at.since = theirs, now return end
            if now - at.since < REST then return end
            if theirs > 0 then
                at.typing, at.ours, at.theirs, at.loose, at.hold = nil, theirs, theirs, nil, now + HOLD
                take(theirs)
                return
            end
            if busy then return end   -- (emptied, to type another)
        end
        at.ours, at.theirs = nil, theirs   -- (the game's own, or left empty: ours goes back)
    end
    at.typing = nil
    if ours == at.ours then at.hold = nil end
    if ours and ours ~= at.ours and not busy and now >= (at.hold or 0) then
        at.ours = ours
        at.theirs, at.loose = write(ours)
    end
end

local function Typing(frame)
    local boxes = frame.PriceInput.MoneyInputFrame
    for _, name in ipairs({ "GoldBox", "SilverBox", "CopperBox" }) do
        local box = boxes and boxes[name]
        if box and box.HasFocus and box:HasFocus() then return true end
    end
    return false
end

local function Sync(frame, e)
    local yours = ns.TypedPrice(e.link)
    local unit = (yours or not e.awaited) and e.unit or nil   -- (nil: it waits for the auction house's answer, or has no price)
    Both(price, unit, frame.PriceInput:GetAmount() or 0, Typing(frame), function(copper)
        frame.PriceInput:SetAmount(copper)
        return frame.PriceInput:GetAmount(), frame.GetDefaultPrice ~= nil and frame:GetDefaultPrice() == copper
    end, function(copper)
        ns.SetListPrice(e.link, (e.awaited or copper ~= e.base) and copper or nil)   -- (your setting's price: no price of its own)
    end)
    Both(time, ns.ListTime(e.link, e), frame:GetDuration() or 0, false, function(key)
        frame.Duration:SetDuration(key)
        local menu = frame.Duration.Dropdown
        if menu and menu.GenerateMenu then menu:GenerateMenu() end   -- (its words, as the game does it when the tab opens)
        return key, false
    end, function(key) ns.SetListTime(e.link, key) end)
end

local function Look()
    local e = shown
    if not e then return end
    -- (the game's window may still be on its way, and picks its Buy tab as it shows: a moment later, once it is seen)
    if opening then
        local now, ah = GetTime(), _G.AuctionHouseFrame
        if now < opening.from then return end
        if now < opening.till and not (ah and ah.IsVisible and ah:IsVisible()) then return end
        opening, click = nil, true
    end
    local frame, may = Sell()
    local there = frame and Guid(frame:GetItem())
    if want then
        if not frame and not (click and may) then click = false return end   -- (when the Sell tab is opened, it goes there)
        if there and there ~= put and not click and not Has(e, there) then
            want = false   -- (one of your own, and you did not ask for another)
        elseif not Has(e, there) then
            local busy = _G.AuctionHouseMultisellProgressFrame
            if busy and busy:IsShown() then return end   -- (the game is still posting several)
            tries = tries + 1
            frame = tries <= TRIES and Put(e) or nil
            if not frame then
                if tries >= TRIES then want = false end
                return
            end
        end
        if want then
            there = Guid(frame:GetItem())
            want, click, put = false, false, there
            All(frame, e)
            price, time = { theirs = frame.PriceInput:GetAmount() or 0, loose = true }, { theirs = frame:GetDuration() or 0 }
        end
    end
    if not frame then return end
    if Has(e, there) then
        told = nil
        Sync(frame, e)
    elseif there and there ~= put and there ~= told then
        told = there
        ns.Fire("auctionFollow", there)
    end
end

local watch, clock = CreateFrame("Frame"), 0
local function Watch(_, elapsed)
    clock = clock + elapsed
    if clock < EVERY then return end
    clock = 0
    Look()
end

-- the item on "Detail" now (nil: none), clicked = true: because of a click on it; "open": the window opened on it. Drawn again after every change on our side
ns.On("auctionItem", function(e, clicked)
    if not e then
        shown, want, click, opening = nil, false, false, nil
        watch:SetScript("OnUpdate", nil)
        return
    end
    -- (the same one, with some of it posted: the game took it out of its tab, the rest goes in again)
    if clicked or not shown or shown.guid ~= e.guid or shown.count ~= e.count then
        want, click, tries = true, click or clicked == true, 0
    end
    if clicked == "open" then opening = { from = GetTime() + REST, till = GetTime() + OPENING } end
    shown = e
    watch:SetScript("OnUpdate", Watch)
    Look()
end)

pcall(watch.RegisterEvent, watch, "AUCTION_HOUSE_CLOSED")
watch:SetScript("OnEvent", function()
    shown, want, click, tries, put, told, price, time, opening = nil, false, false, 0, nil, nil, {}, {}, nil
    watch:SetScript("OnUpdate", nil)
end)
