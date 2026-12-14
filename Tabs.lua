--[[
Bag Buddy - the Bag Buddy window is windows of the same size joined by icon tabs down the right side,
like the game's own side tabs: Packing, Exceptions, Make Room, Quest Items to Throw Away, Settings. A tab hides this
window and opens the other one in the same place; the minimap button opens Packing, the bag button
Quest Items to Throw Away or Make Room.
]]

local ADDON, ns = ...

local TABS = {
    { key = "items", text = "Packing", window = "BagBuddyItemsWindow" },
    { key = "exceptions", text = "Exceptions", window = "BagBuddyExceptionsWindow" },
    { key = "room", text = "Make Room", window = "BagBuddyRoomWindow" },
    { key = "quest", text = "Quest Items to Throw Away", window = "BagBuddyCleanupWindow" },
    { key = "settings", text = "Settings", window = "BagBuddySettingsWindow" },
}

local last = "items"

local function Open(key)
    if (key == "items" or key == "exceptions") and not ns.Full() then key = "room" end
    last = key
    if key == "room" then
        ns.OpenRoom()
    elseif key == "quest" then
        ns.OpenCleanup()
    elseif key == "settings" then
        ns.OpenSettings()
    elseif key == "exceptions" then
        ns.OpenExceptions()
    else
        ns.OpenItems()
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

-- the bag button: Quest Items to Throw Away when there is something to throw away, else Make Room
function ns.OpenBest()
    local ok, list = pcall(ns.FindUnneeded)
    ns.OpenWindow(ok and #list > 0 and "quest" or "room")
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

local ICONS = { items = "Interface\\Icons\\INV_Misc_Bag_08", exceptions = "Interface\\Icons\\INV_Scroll_03", room = "Interface\\Icons\\INV_Crate_01",
    quest = "Interface\\Icons\\INV_Misc_Book_09", settings = "Interface\\Icons\\Trade_Engineering" }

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
        -- Packing and Exceptions only where Bag Buddy runs the bags
        if (t.key ~= "items" and t.key ~= "exceptions") or ns.Full() then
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

-- the game's portrait frame, 560 x 600, with the Bag Buddy logo in the portrait ring
local PORTRAIT = "Interface\\AddOns\\BagBuddy\\portrait.tga"
function ns.CreateWindow(name, title, tab)
    local f
    for _, template in ipairs({ "PortraitFrameTemplate", "ButtonFrameTemplate", "BasicFrameTemplateWithInset" }) do
        local ok, frame = pcall(CreateFrame, "Frame", name, UIParent, template)
        if ok and frame then
            f = frame
            break
        end
    end
    assert(f, "no window template")
    if f.SetPortraitToAsset then
        pcall(f.SetPortraitToAsset, f, PORTRAIT)
    else
        local tex = (f.PortraitContainer and f.PortraitContainer.portrait) or f.portrait
        if tex and tex.SetTexture then tex:SetTexture(PORTRAIT) end
    end
    f:SetSize(560, 600)
    f:SetPoint("CENTER")
    f:SetFrameStrata("HIGH")
    f:SetToplevel(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    -- "Bag Buddy - Make Room": the tab's name after the addon's
    for _, t in ipairs(TABS) do
        if t.key == tab then title = title .. " - " .. t.text end
    end
    if f.SetTitle then f:SetTitle(title) elseif f.TitleText then f.TitleText:SetText(title) end
    table.insert(UISpecialFrames, name)
    ns.AddTabs(f, tab)
    return f
end
