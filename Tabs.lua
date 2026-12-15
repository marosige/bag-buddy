--[[
Bag Buddy - the Bag Buddy window is windows of the same size joined by icon tabs down the right side,
like the game's own side tabs: Clean Up, Pockets and Packing (only when Bag Buddy runs the bags),
Settings. A tab hides this window and opens the other one
in the same place.
]]

local ADDON, ns = ...

local TABS = {
    { key = "cleanup", text = "Clean Up", window = "BagBuddyCleanupWindow" },
    { key = "pockets", text = "Pockets", window = "BagBuddyPocketsWindow", full = true },
    { key = "packing", text = "Packing", window = "BagBuddyPackingWindow", full = true },
    { key = "settings", text = "Settings", window = "BagBuddySettingsWindow" },
}

local last = "cleanup"

local function Open(key)
    last = key
    if key == "cleanup" then
        ns.OpenCleanup()
    elseif key == "pockets" and ns.Full() then
        ns.OpenPockets()
    elseif key == "packing" and ns.Full() then
        ns.OpenPacking()
    else
        ns.OpenSettings()
    end
end

-- opens the window on a tab (default: the one you used last); a second call closes it
function ns.OpenWindow(key)
    for _, t in ipairs(TABS) do
        local w = _G[t.window]
        if w and w:IsShown() then
            if not key or key == t.key then
                w:Hide()
                return
            end
            ns.SwitchTab(w, key)
            return
        end
    end
    Open(key or last)
end

-- the minimap button and the bag button: the Clean Up window
function ns.OpenBest()
    ns.OpenWindow("cleanup")
end

function ns.SwitchTab(from, key)
    local left, top = from:GetLeft(), from:GetTop()
    from:Hide()
    Open(key)
    local entry
    for _, t in ipairs(TABS) do
        if t.key == key then entry = t end
    end
    local to = entry and _G[entry.window]
    if to and left and top then
        to:ClearAllPoints()
        to:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
    end
end

local ICONS = { cleanup = "Interface\\Icons\\INV_Crate_01", pockets = "Interface\\Icons\\INV_Misc_Bag_EnchantedMageweave",
    packing = "Interface\\Icons\\INV_Misc_Bag_10", settings = "Interface\\Icons\\Trade_Engineering" }

local function TabButton(f, entry, active)
    local ok, tab = pcall(CreateFrame, "Frame", nil, f, "LargeSideTabButtonTemplate")
    if ok and tab and tab.Icon then
        tab.tooltipText = entry.text
        tab.Icon:SetTexture(ICONS[entry.key])
        tab.Icon:SetSize(30, 30)
        tab.Icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        if tab.SetChecked then tab:SetChecked(entry.key == active) end
        tab:SetCustomOnMouseUpHandler(function(_, button)
            if button == "LeftButton" and entry.key ~= active then ns.SwitchTab(f, entry.key) end
        end)
        return tab
    end
    -- (a client without the game's side tab: a plain icon button)
    tab = CreateFrame("Button", nil, f)
    tab:SetSize(34, 34)
    tab:SetNormalTexture(ICONS[entry.key])
    tab:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    tab:SetAlpha(entry.key == active and 1 or 0.6)
    tab:SetScript("OnClick", function()
        if entry.key ~= active then ns.SwitchTab(f, entry.key) end
    end)
    tab:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(entry.text)
        GameTooltip:Show()
    end)
    tab:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return tab
end

-- adds the icon tabs down the right side of a window; `active` is the key of this window's tab
function ns.AddTabs(f, active)
    local previous
    for _, t in ipairs(TABS) do
        -- (Packing only when Bag Buddy runs the bags this session)
        if not (t.full and not ns.Full()) then
            local tab = TabButton(f, t, active)
            if previous then
                tab:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", 0, -2)
            else
                tab:SetPoint("TOPLEFT", f, "TOPRIGHT", -1, -50)
            end
            previous = tab
        end
    end
end

-- the Bag Buddy window: the game's portrait frame, 560 x 600, with the three bands of a page
-- (UI.lua, docs/ui.md); opts go to ns.UI.Page
function ns.CreateWindow(name, title, tab, opts)
    -- "Bag Buddy - Clean Up": the tab's name after the addon's
    for _, t in ipairs(TABS) do
        if t.key == tab then title = title .. " - " .. t.text end
    end
    local f = ns.UI.Window(name, title, 560, 600)
    ns.UI.Page(f, opts)
    ns.AddTabs(f, tab)
    return f
end
