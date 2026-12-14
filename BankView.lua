--[[
Bag Buddy - your bank, from anywhere: a banker button on the bags (BagButton.lua) opens a window with
what the bank held when you last saw it (or holds now, when it is open). Look only. The window is
the Bag Buddy frame without tabs (docs/ui.md): the items as the bags show them, in their slots.
]]

local ADDON, ns = ...

local SIZE, GAP, PER_ROW = 37, 4, 10
local window

local function Button(i)
    local b = window.buttons[i]
    if b then return b end
    b = ns.UI.ItemIcon(window.content, SIZE)
    b:SetPoint("TOPLEFT", 2 + ((i - 1) % PER_ROW) * (SIZE + GAP), -2 - math.floor((i - 1) / PER_ROW) * (SIZE + GAP))
    -- the bags' own empty slot behind the icon
    local slot = b:CreateTexture(nil, "BACKGROUND")
    slot:SetPoint("CENTER")
    if ns.SetAtlas(slot, "bags-item-slot64") then
        slot:SetSize(SIZE + 4, SIZE + 4)
    else
        slot:SetTexture("Interface\\Buttons\\UI-EmptySlot-Disabled")
        slot:SetSize(SIZE * 1.6, SIZE * 1.6)
    end
    b.count:SetFontObject("NumberFontNormal")
    ns.UI.Tooltip(b, function(tip, self)
        if self.link then tip:SetHyperlink(self.link) else tip:SetItemByID(self.itemID) end
    end)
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
        ns.UI.SetItem(b, e.icon, e.quality or (e.f and e.f.quality), e.count)
        b:Show()
    end
    for i = #entries + 1, #window.buttons do window.buttons[i]:Hide() end
    window.content:SetHeight(math.max(1, math.ceil(#entries / PER_ROW) * (SIZE + GAP)))
    window.empty:SetShown(not list or #entries == 0)
    window.empty:SetText(list and "Your bank is empty." or "Visit your bank once to see it here.")
    window.summary:SetText(ns.BankOpen() and "Your bank, open now" or "Your bank as you last saw it")
    window.status:SetText(#entries == 1 and "1 item" or (#entries .. " items"))
end

local function Create()
    -- the list is exactly ten slots wide
    local f = ns.UI.Window("BagBuddyBankView", "Bag Buddy - Your bank", PER_ROW * (SIZE + GAP) + 48, 460)
    f:SetPoint("CENTER", -200, 0)
    ns.UI.Page(f)
    f.summary = ns.UI.Text(f.toolbar, "GameFontHighlight")
    f.summary:SetPoint("LEFT", 6, 0)
    f.buttons = {}
    f:Hide()
    return f
end

function ns.ToggleBankView()
    if not window then
        local ok, result = pcall(Create)
        if not ok then
            ns.Print("could not build the window: " .. tostring(result))
            return
        end
        window = result
    end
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
