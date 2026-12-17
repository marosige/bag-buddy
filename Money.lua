--[[
Bag Buddy - what selling would bring (owner): one amount at the bottom left of the bags and the bank
(the game shows your money bottom right): the money you would have after selling everything, that is
your money plus everything Bag Buddy would sell from your bags and your bank (as you last saw it),
each to the vendor or the auction house as planned. Vendor prices in full, auction prices 20% less,
to be safe. The tooltip says how much is where. Each character's money and sales are saved
(db.purse), for the remembered view of another character.
]]

local ADDON, ns = ...

local AH_SAFETY = 0.8
ns.SALE_AH_SAFETY = AH_SAFETY   -- (recorded by the debug export)

-- what selling this entry would bring (0: not something Bag Buddy would sell)
function ns.SaleValue(e, ahPrice)
    local count = e.count or 1
    local vendor = (e.f.price or 0) * count
    if e.sellTo == "vendor" then return vendor end
    if e.sellTo == "ah" then
        return ahPrice and math.floor(ahPrice * count * AH_SAFETY) or vendor
    end
    return 0
end

local cache, cacheSource
ns.On("placesChanged", function() cache, cacheSource = nil, nil end)

-- what selling would bring: in all, from the bags, from the bank
function ns.Worth()
    local entries = ns.DecisionSnapshot()
    if not cache or cacheSource ~= entries then
        local carried = ns.CarriedBags()
        local mine = {}
        for _, b in ipairs(carried) do mine[b] = true end
        local bags, bank = 0, 0
        local parts = { bags = { vendor = 0, ah = 0 }, bank = { vendor = 0, ah = 0 } }
        for _, e in ipairs(entries) do
            local v = ns.SaleValue(e, ns.AHPrice and ns.AHPrice(e.itemID))
            local where = mine[e.bag] and "bags" or "bank"
            if where == "bags" then bags = bags + v else bank = bank + v end
            if v > 0 then
                local to = e.sellTo == "ah" and "ah" or "vendor"
                parts[where][to] = parts[where][to] + v
            end
        end
        cache = { bags = bags, bank = bank, parts = parts }
        cacheSource = entries
    end
    return cache.bags + cache.bank, cache.bags, cache.bank
end

-- what selling would bring, split: { bags = { vendor, ah }, bank = { vendor, ah } }
function ns.WorthParts()
    ns.Worth()
    return cache.parts
end

-- every way to sell (owner, 0.1.245: Bank Buddy's bottom bar has the room): the money you would
-- have after selling everything, after only the bags, only the bank, only at a vendor, only at auction
function ns.SellOptions()
    local money = GetMoney and GetMoney() or 0
    local p = ns.WorthParts()
    local bv, ba, kv, ka = p.bags.vendor, p.bags.ah, p.bank.vendor, p.bank.ah
    return {
        { key = "all", label = "After selling", money = money + bv + ba + kv + ka, all = true },
        { key = "bags", label = "Only the bags", money = money + bv + ba },
        { key = "bank", label = "Only the bank", money = money + kv + ka },
        { key = "vendor", label = "Only at a vendor", money = money + bv + kv },
        { key = "ah", label = "Only at auction", money = money + ba + ka },
    }
end

-- your money and sales as they are now, saved for your other characters to see
local function Save()
    if not (ns.db and ns.Full()) then return end
    local _, bags, bank = ns.Worth()
    ns.db.purse = ns.db.purse or {}
    ns.db.purse[ns.CharKey()] = { money = GetMoney and GetMoney() or 0, bags = bags, bank = bank }
end

-- a character's money, what selling from their bags and from their bank would bring (key: nil =
-- yours, live). Another one's: as saved when you last played them, nil if never
function ns.Purse(key)
    if not key or key == ns.CharKey() then
        local _, bags, bank = ns.Worth()
        return GetMoney and GetMoney() or 0, bags, bank
    end
    local p = ns.db.purse and ns.db.purse[key]
    if p then return p.money, p.bags, p.bank end
end

---------------------------------------------------------------------------
-- The amount on the game's windows
---------------------------------------------------------------------------

local shown = {}

-- (owner, 0.1.294) on the bags only what is in the bags; at the bank everything
local function Fill(w)
    local money, bags, bank = ns.Purse(w.key)
    if w.bagsOnly then bank = 0 end
    w.text:SetText(money and ("|cff808080After selling:|r " .. ns.Money(money + bags + bank)) or "")
    local width = w.text:GetStringWidth()
    w:SetWidth(type(width) == "number" and math.max(1, width) or 200)
end

local function Tooltip(self)
    local money, bags, bank = ns.Purse(self.key)
    if not money then return end
    GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
    local only = self.bagsOnly
    GameTooltip:SetText(only and "After selling what is in your bags" or "After selling everything")
    GameTooltip:AddDoubleLine("From the bags", ns.Money(bags), 1, 0.82, 0, 1, 1, 1)
    if not only then GameTooltip:AddDoubleLine("From the bank", ns.Money(bank), 1, 0.82, 0, 1, 1, 1) end
    if not self.key or self.key == ns.CharKey() then
        -- (owner, 0.1.266: Bank Buddy's bar of every way to sell is in here now)
        local p = ns.WorthParts()
        local kv, ka = only and 0 or p.bank.vendor, only and 0 or p.bank.ah
        GameTooltip:AddLine(" ")
        GameTooltip:AddDoubleLine("At a vendor", ns.Money(p.bags.vendor + kv), 1, 0.82, 0, 1, 1, 1)
        GameTooltip:AddDoubleLine("At auction", ns.Money(p.bags.ah + ka), 1, 0.82, 0, 1, 1, 1)
    end
    GameTooltip:AddLine("Auction prices counted 20% less.", 0.5, 0.5, 0.5)
    GameTooltip:Show()
end

-- over the game's coin box, which would hide it (it showed only its tooltip)
local function Raise(w, over)
    local level = over and over.GetFrameLevel and over:GetFrameLevel()
    if type(level) == "number" then w:SetFrameLevel(level + 5) end
end

local function Widget(parent)
    local w = CreateFrame("Frame", nil, parent)
    w:SetSize(200, 16)
    w:EnableMouse(true)
    w.text = w:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    w.text:SetPoint("LEFT")
    w:SetScript("OnEnter", Tooltip)
    w:SetScript("OnLeave", function() GameTooltip:Hide() end)
    table.insert(shown, w)
    return w
end

-- the same amount on a window of ours (the remembered view): set .key and call :Update()
function ns.SellAllWidget(parent)
    local w = Widget(parent)
    w.Update = Fill
    return w
end

local function OnBagWindow(frame)
    local combined = frame == _G.ContainerFrameCombinedBags
    if not combined and not (frame.GetBagID and frame:GetBagID() == 0) then
        if frame.bagBuddyWorth then frame.bagBuddyWorth:Hide() end
        return
    end
    local w = frame.bagBuddyWorth
    if not w then
        w = Widget(frame)
        w.bagsOnly = true
        frame.bagBuddyWorth = w
        if combined and frame.MoneyFrame then
            w:SetPoint("LEFT", frame.MoneyFrame, "LEFT", 10, 0)
        else
            -- the single backpack is too narrow for both: under it
            w:SetPoint("TOPRIGHT", frame, "BOTTOMRIGHT", -4, -2)
        end
    end
    Raise(w, frame.MoneyFrame)
    w:Show()
    Fill(w)
end

-- (the bank: Bank Buddy shows the same amount, BankBuddy.lua)

local function Refresh()
    for _, w in ipairs(shown) do
        if w:IsShown() then Fill(w) end
    end
end

local waiting
local function SaveSoon()
    if waiting then return end
    waiting = true
    C_Timer.After(2, function()
        waiting = false
        Save()
    end)
end

ns.On("loaded", function()
    if not ns.Full() then return end
    local function Watch(frame)
        if frame and frame.HookScript then frame:HookScript("OnShow", OnBagWindow) end
    end
    Watch(_G.ContainerFrameCombinedBags)
    for i = 1, (NUM_CONTAINER_FRAMES or 13) do Watch(_G["ContainerFrame" .. i]) end
    ns.On("placesChanged", function()
        Refresh()
        SaveSoon()
    end)
    local events = CreateFrame("Frame")
    events:RegisterEvent("PLAYER_MONEY")
    events:RegisterEvent("PLAYER_ENTERING_WORLD")
    events:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_ENTERING_WORLD" then return SaveSoon() end
        if event == "PLAYER_MONEY" then
            SaveSoon()
            return Refresh()
        end
    end)
end)
