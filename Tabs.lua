--[[
Bag Buddy - the Bag Buddy window is four windows of the same size joined by tabs along the bottom,
the way the game's own windows have them: Items, Make Room, Quest Items. A tab hides this window and
opens the other one in the same place; the minimap button opens Items, the bag button Quest Items or Make Room.
]]

local ADDON, ns = ...

local TABS = {
    { key = "items", text = "Items", window = "BagBuddyItemsWindow" },
    { key = "room", text = "Make Room", window = "BagBuddyRoomWindow" },
    { key = "quest", text = "Quest Items", window = "BagBuddyCleanupWindow" },
    { key = "settings", text = "Settings", window = "BagBuddySettingsWindow" },
}

local last = "items"

local function Open(key)
    last = key
    if key == "room" then
        ns.OpenRoom()
    elseif key == "quest" then
        ns.OpenCleanup()
    elseif key == "settings" then
        ns.OpenSettings()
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

-- the bag button: Quest Items when there is something to throw away, else Make Room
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

-- adds the tab row to a window; `active` is the key of the tab this window is
function ns.AddTabs(f, active)
    local previous, classic
    for i, t in ipairs(TABS) do
        local tab
        for _, template in ipairs({ "PanelTabButtonTemplate", "CharacterFrameTabButtonTemplate" }) do
            local ok, button = pcall(CreateFrame, "Button", nil, f, template)
            if ok and button then
                tab = button
                classic = template ~= "PanelTabButtonTemplate"
                break
            end
        end
        if not tab then return end
        tab:SetID(i)
        tab:SetText(t.text)
        if previous then
            tab:SetPoint("LEFT", previous, "RIGHT", classic and -16 or 3, 0)
        else
            tab:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 12, 2)
        end
        pcall(PanelTemplates_TabResize, tab, 0)
        if t.key == active then
            pcall(PanelTemplates_SelectTab, tab)
        else
            pcall(PanelTemplates_DeselectTab, tab)
        end
        tab:SetScript("OnClick", function()
            if t.key ~= active then ns.SwitchTab(f, t.key) end
        end)
        previous = tab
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
    if f.SetTitle then f:SetTitle(title) elseif f.TitleText then f.TitleText:SetText(title) end
    table.insert(UISpecialFrames, name)
    ns.AddTabs(f, tab)
    return f
end
