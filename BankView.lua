--[[
Bag Buddy - your bank, from anywhere: a banker button on the bags (BagButton.lua) opens a window with what the
bank held when you last saw it (or holds now, when it is open). Look only.
]]

local ADDON, ns = ...

local SIZE, GAP, PER_ROW = 36, 4, 10
local window

local function Button(i)
    local b = window.buttons[i]
    if b then return b end
    b = CreateFrame("Button", nil, window.content)
    b:SetSize(SIZE, SIZE)
    b:SetPoint("TOPLEFT", ((i - 1) % PER_ROW) * (SIZE + GAP), -math.floor((i - 1) / PER_ROW) * (SIZE + GAP))
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    b.count = b:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    b.count:SetPoint("BOTTOMRIGHT", -2, 2)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if self.link then GameTooltip:SetHyperlink(self.link) else GameTooltip:SetItemByID(self.itemID) end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    window.buttons[i] = b
    return b
end

local function Fill()
    ns.RememberBank()
    local list = ns.RememberedBank()
    local entries = {}
    for _, e in ipairs(list or {}) do table.insert(entries, e) end
    ns.Decide(entries, ns.Context())
    ns.SortAsBags(entries, function(e) return e end, ns.DiscardSet())
    for i, e in ipairs(entries) do
        local b = Button(i)
        b.link, b.itemID = e.link, e.itemID
        b.icon:SetTexture(e.icon)
        b.count:SetText(e.count > 1 and e.count or "")
        b:Show()
    end
    for i = #entries + 1, #window.buttons do window.buttons[i]:Hide() end
    window.content:SetHeight(math.max(1, math.ceil(#entries / PER_ROW) * (SIZE + GAP)))
    window.empty:SetText(list and (#entries == 0 and "Your bank is empty." or "") or "Visit your bank once to see it here.")
end

local function Create()
    local ok, f = pcall(CreateFrame, "Frame", "BagBuddyBankView", UIParent, "BasicFrameTemplateWithInset")
    if not ok then f = CreateFrame("Frame", "BagBuddyBankView", UIParent) end
    f:SetSize(PER_ROW * (SIZE + GAP) + 44, 420)
    f:SetPoint("CENTER", -200, 0)
    f:SetFrameStrata("HIGH")
    f:SetToplevel(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    if f.TitleText then f.TitleText:SetText("Your bank") end
    table.insert(UISpecialFrames, "BagBuddyBankView")
    local scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 10, -30)
    scroll:SetPoint("BOTTOMRIGHT", -30, 10)
    f.content = CreateFrame("Frame", nil, scroll)
    f.content:SetSize(PER_ROW * (SIZE + GAP), 1)
    scroll:SetScrollChild(f.content)
    f.empty = f:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    f.empty:SetPoint("CENTER")
    f.buttons = {}
    f:Hide()
    return f
end

function ns.ToggleBankView()
    window = window or Create()
    if window:IsShown() then
        window:Hide()
    else
        window:Show()
        Fill()
    end
end

ns.On("placesChanged", function()
    if window and window:IsShown() then Fill() end
end)
