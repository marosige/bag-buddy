--[[
Bag Buddy - the two review windows (quest items, make room) are joined by tabs along the bottom, the
way the game's own windows have them. A tab hides this window and opens the other one in the same place.
]]

local ADDON, ns = ...

local TABS = {
    { key = "quest", text = "Quest items", window = "BagBuddyCleanupWindow" },
    { key = "room", text = "Make room", window = "BagBuddyRoomWindow" },
}

local function Open(key)
    if key == "room" then ns.OpenRoom() else ns.OpenCleanup() end
end

-- opens the window of the tab you used last (the quest items to begin with)
function ns.OpenLast()
    Open(ns.lastTab)
end

-- the minimap button: the quest items if there is something to review, otherwise make room
function ns.OpenBest()
    local key = "room"
    -- (still indexing = there are candidates, the quest tab fills itself in)
    if #ns.FindUnneeded() > 0 or ns.IsIndexing() then key = "quest" end
    for _, t in ipairs(TABS) do
        local other = t.key ~= key and _G[t.window]
        if other then other:Hide() end
    end
    Open(key)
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
