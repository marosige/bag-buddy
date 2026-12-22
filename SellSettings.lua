--[[
Bag Buddy - the settings of selling, on the Sell page of Bank Buddy: one page for the vendor, one for the auction house. Each
a short column: a name, its control, a grey line of what it means.
]]

local ADDON, ns = ...

local PAD = 10

-- a column of fields in a frame: Field(label, about) returns the y to put the control at; Done() sets the height
local function Page(parent, width)
    local f = CreateFrame("Frame", nil, parent)
    f:SetWidth(width)
    f.y = PAD
    f.items = {}
    function f:Field(label, about, control, controlHeight)
        local name = ns.UI.Text(self, "GameFontNormal")
        name:SetPoint("TOPLEFT", PAD, -self.y)
        name:SetText(label)
        self.y = self.y + 20
        if control then
            control:SetPoint("TOPLEFT", self, "TOPLEFT", PAD, -self.y)
            self.y = self.y + (controlHeight or 26) + 4
        end
        if about then
            local note = ns.UI.Text(self, "GameFontDisableSmall")
            note:SetPoint("TOPLEFT", PAD, -self.y)
            note:SetWidth(width - 2 * PAD)
            note:SetWordWrap(true)
            note:SetText(about)
            self.y = self.y + math.max(12, tonumber((note:GetStringHeight())) or 12) + 4
            table.insert(self.items, note)
        end
        self.y = self.y + 12
    end
    function f:Done()
        self.height = self.y + PAD
        self:SetHeight(self.height)
    end
    return f
end

local function Radios(parent, width, list, get, set)
    return ns.UI.Dropdown(parent, width, function(_, root)
        for _, m in ipairs(list) do
            root:CreateRadio(m.label, function() return get() == m.key end, function() set(m.key) end)
        end
    end, function()
        for _, m in ipairs(list) do if m.key == get() then return m.label end end
    end)
end

function ns.VendorSettingsPage(parent, width)
    local f = Page(parent, width)
    local auto = ns.UI.Checkbox(f)
    auto:SetChecked(ns.db.autoSell)
    auto:SetScript("OnClick", function(self)
        ns.db.autoSell = self:GetChecked() and true or false
        ns.Fire("settings")
    end)
    f:Field("Sell approved items when a vendor opens",
        "Only items you approved before, and only while they are still marked for a vendor. Anything new waits for your click.", auto)
    local count = ns.UI.Text(f, "GameFontHighlight")
    local forget = ns.UI.Button(f, "Forget them all", 130, 22)
    forget:SetScript("OnClick", function()
        local key = ns.VendorApprovalKey and ns.VendorApprovalKey()
        if key and ns.db.vendorApproved then ns.db.vendorApproved[key] = {} end
        ns.Fire("settings")
        ns.RefreshPockets()
    end)
    function f:Update()
        auto:SetChecked(ns.db.autoSell)
        local n = ns.VendorApprovedCount and ns.VendorApprovedCount() or 0
        count:SetText(n .. (n == 1 and " item type approved" or " item types approved") .. " for this character")
        forget:SetEnabled(n > 0)
    end
    f:Field("Approved items", "The window at a vendor asks once for each kind of item; what you approve there is listed here.")
    count:SetPoint("TOPLEFT", PAD, -(f.y - 12))
    forget:SetPoint("TOPLEFT", PAD, -(f.y + 8))
    f.y = f.y + 40
    f:Done()
    f:Update()
    return f
end

function ns.AuctionSettingsPage(parent, width)
    local f = Page(parent, width)
    local on = ns.UI.Checkbox(f)
    on:SetChecked(ns.db.auctionOn ~= false)
    on:SetScript("OnClick", function(self)
        ns.db.auctionOn = self:GetChecked() and true or false
        ns.Fire("settings")
        ns.Fire("rulesChanged")
    end)
    f:Field("Use Bag Buddy for the auction house",
        "Off: no auction window, no scan, no auction prices, and every item for sale is simply for sale. For another auction addon.", on)

    local mode = Radios(f, width - 2 * PAD - 8, ns.AH_PRICE_MODES,
        function() return ns.db.ahPriceMode end,
        function(key) ns.db.ahPriceMode = key ns.Fire("settings") end)
    f:Field("List for", "Smart price: the usual price, moved by how crowded the market is, never under a vendor. The others follow the usual price.", mode)

    local durations = {}
    for i, word in ipairs({ "ONE", "TWO", "THREE" }) do
        durations[i] = { key = i, label = _G["AUCTION_DURATION_" .. word] or ("Time " .. i) }
    end
    local time = Radios(f, width - 2 * PAD - 8, durations,
        function() return ns.db.ahDuration or 1 end,
        function(key) ns.db.ahDuration = key ns.Fire("settings") end)
    f:Field("Listed for", "How long an auction runs. The shortest is the quickest to try again.", time)

    local share = ns.UI.Dropdown(f, width - 2 * PAD - 8, function(_, root)
        for _, n in ipairs(ns.AH_SHARES) do
            root:CreateRadio(n .. "% of your money", function() return ns.AHShare() == n end, function() ns.SetAHShare(n) end)
        end
    end, function() return ns.AHShare() .. "% of your money" end)
    f:Field("Minimum extra auction profit", ns.AUCTION_TEXT and ns.AUCTION_TEXT.shareNote, share)

    local prices = ns.UI.Checkbox(f)
    prices:SetChecked(ns.db.showAHPrice ~= false)
    prices:SetScript("OnClick", function(self)
        ns.db.showAHPrice = self:GetChecked() and true or false
        ns.Fire("settings")
    end)
    f:Field("Auction prices in tooltips", "The Vendor and Auction lines on items. Needs the auction house in use.", prices)

    local count = ns.UI.Text(f, "GameFontHighlight")
    local forget = ns.UI.Button(f, "Forget them all", 130, 22)
    forget:SetScript("OnClick", function()
        ns.AuctionForgetAll()
        ns.RefreshPockets()
    end)
    f:Field("Approved items", "The window at the auction house asks once for each kind of item; what you approve there is listed here.")
    count:SetPoint("TOPLEFT", PAD, -(f.y - 12))
    forget:SetPoint("TOPLEFT", PAD, -(f.y + 8))
    f.y = f.y + 40
    function f:Update()
        on:SetChecked(ns.db.auctionOn ~= false)
        prices:SetChecked(ns.db.showAHPrice ~= false)
        local n = ns.AuctionApprovedCount and ns.AuctionApprovedCount() or 0
        count:SetText(n .. (n == 1 and " item type approved" or " item types approved") .. " for this character")
        forget:SetEnabled(n > 0)
    end
    f:Done()
    f:Update()
    return f
end
