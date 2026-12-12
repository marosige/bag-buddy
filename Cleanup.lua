--[[
Bag Buddy - "Review unneeded items": the first step of making room.
Lists items that are very likely useless now, with the reason, and deletes the ones you tick after
a confirmation. Nothing is ever deleted on its own.

What counts as unneeded (only quest-related items so far, a quest item you carry for ten levels):
  high   a quest uses (or started from) this item, and every such quest is already done
         (needs the Questie database, the game itself doesn't know which quests an item belongs to)
  medium like high, but other quests mentioning the item are not done (e.g. the other faction's)
  low    a quest item that no quest in your log uses (the game's own quest item mark is off)
Never listed: items a quest in your log uses, items of a quest you can still do, locked slots.
Only "high" is ticked at first.
]]

local ADDON, ns = ...

---------------------------------------------------------------------------
-- Where the facts come from (replaceable in tests)
---------------------------------------------------------------------------

local function QuestieDB()
    local loader = _G.QuestieLoader
    if not (loader and loader.ImportModule) then return nil end
    local ok, db = pcall(loader.ImportModule, loader, "QuestieDB")
    if ok and db and db.QueryItemSingle then return db end
    return nil
end

local function Query(itemID, key)
    local db = QuestieDB()
    if not db then return nil end
    local ok, value = pcall(db.QueryItemSingle, itemID, key)
    return ok and value or nil
end

ns.env = {
    hasDatabase = function() return QuestieDB() ~= nil end,
    startQuest = function(itemID) return Query(itemID, "startQuest") end,
    relatedQuests = function(itemID) return Query(itemID, "relatedQuests") end,
    isCompleted = function(q) return C_QuestLog.IsQuestFlaggedCompleted(q) and true or false end,
    isOnQuest = function(q) return C_QuestLog.IsOnQuest and C_QuestLog.IsOnQuest(q) and true or false end,
    questName = function(q) return C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(q) end,
}

---------------------------------------------------------------------------
-- The verdict on one item (pure: it = { itemID, isQuest, questID, isActive })
---------------------------------------------------------------------------

local function QuestLabel(env, q)
    return env.questName(q) or ("quest " .. q)
end

-- returns nil (keep it) or { confidence = "high" | "medium" | "low", reason = text }
function ns.JudgeItem(it, env)
    env = env or ns.env
    if it.isActive then return nil end   -- the game says a quest in your log uses it

    local quests, seen = {}, {}
    local function Add(q)
        if type(q) == "number" and not seen[q] then
            seen[q] = true
            table.insert(quests, q)
        end
    end
    Add(env.startQuest(it.itemID))
    for _, q in ipairs(env.relatedQuests(it.itemID) or {}) do Add(q) end
    if it.questID then Add(it.questID) end

    local done, pending = {}, {}
    for _, q in ipairs(quests) do
        if env.isOnQuest(q) then return nil end
        if env.isCompleted(q) then table.insert(done, q) else table.insert(pending, q) end
    end

    -- the item starts a quest you have not done: keep it
    local starts = env.startQuest(it.itemID)
    if starts and not env.isCompleted(starts) then return nil end
    if it.questID and not env.isCompleted(it.questID) then return nil end

    if #done > 0 and #pending == 0 then
        return { confidence = "high", reason = "Done: " .. QuestLabel(env, done[1]) }
    elseif #done > 0 then
        return { confidence = "medium", reason = "Done: " .. QuestLabel(env, done[1]) .. " (other quests with it are not)" }
    elseif #pending > 0 then
        return nil   -- only quests you have not done mention it: it may still be needed
    elseif it.isQuest then
        return { confidence = "low", reason = "No quest in your log uses it" }
    end
    return nil
end

local RANK = { high = 1, medium = 2, low = 3 }

-- Scans the carried bags; returns the list, best verdicts first.
function ns.FindUnneeded()
    local list = {}
    for bag = 0, (NUM_BAG_SLOTS or 4) do
        for slot = 1, (C_Container.GetContainerNumSlots(bag) or 0) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.itemID and not ns.IsLocked(bag, slot) then
                local q = C_Container.GetContainerItemQuestInfo and C_Container.GetContainerItemQuestInfo(bag, slot) or {}
                local classID = C_Item.GetItemInfoInstant and select(6, C_Item.GetItemInfoInstant(info.itemID))
                local isQuest = classID == 12 or q.isQuestItem or false
                local starts = ns.env.startQuest(info.itemID)
                if isQuest or starts then
                    local verdict = ns.JudgeItem({
                        itemID = info.itemID, isQuest = isQuest,
                        questID = q.questID, isActive = q.isActive,
                    })
                    if verdict then
                        table.insert(list, {
                            bag = bag, slot = slot, itemID = info.itemID, link = info.hyperlink,
                            icon = info.iconFileID, count = info.stackCount or 1, quality = info.quality or 1,
                            confidence = verdict.confidence, reason = verdict.reason,
                        })
                    end
                end
            end
        end
    end
    table.sort(list, function(a, b)
        if a.confidence ~= b.confidence then return RANK[a.confidence] < RANK[b.confidence] end
        if a.bag ~= b.bag then return a.bag < b.bag end
        return a.slot < b.slot
    end)
    return list
end

---------------------------------------------------------------------------
-- Deleting (one item at a time, only what is still there)
---------------------------------------------------------------------------

local deleter = CreateFrame("Frame")
local queue, deleted = nil, 0

local function DeleteStep()
    if not queue then return end
    local e = table.remove(queue, 1)
    if not e then
        deleter:SetScript("OnUpdate", nil)
        ns.Print(string.format("deleted %d item%s.", deleted, deleted == 1 and "" or "s"))
        queue = nil
        ns.RefreshCleanup()
        return
    end
    -- the bags may have changed since the list was made: delete only what is still in that slot
    local info = C_Container.GetContainerItemInfo(e.bag, e.slot)
    if info and info.itemID == e.itemID and not info.isLocked and not CursorHasItem() then
        C_Container.PickupContainerItem(e.bag, e.slot)
        if CursorHasItem() then
            DeleteCursorItem()
            deleted = deleted + 1
        end
    end
end

function ns.DeleteEntries(entries)
    if queue or #entries == 0 then return end
    if InCombatLockdown() then
        ns.Print("you can't do this in combat.")
        return
    end
    queue, deleted = {}, 0
    for _, e in ipairs(entries) do table.insert(queue, e) end
    local acc = 0
    deleter:SetScript("OnUpdate", function(self, elapsed)
        acc = acc + elapsed
        if acc < 0.25 then return end
        acc = 0
        DeleteStep()
    end)
end

---------------------------------------------------------------------------
-- The review window
---------------------------------------------------------------------------

local ROW_H, ROWS_SHOWN = 40, 9
local window, rows, entries = nil, {}, {}
local checked = {}   -- "bag:slot:itemID" -> true

local function Key(e) return e.bag .. ":" .. e.slot .. ":" .. e.itemID end

local function CheckedEntries()
    local out = {}
    for _, e in ipairs(entries) do
        if checked[Key(e)] then table.insert(out, e) end
    end
    return out
end

local function UpdateButton()
    if not window then return end
    local n = #CheckedEntries()
    window.delete:SetText("Delete selected (" .. n .. ")")
    window.delete:SetEnabled(n > 0 and not queue)
end

local function Row(i)
    if rows[i] then return rows[i] end
    local row = CreateFrame("Frame", nil, window.content)
    row:SetSize(window.content:GetWidth(), ROW_H)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)

    local check = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
    check:SetSize(26, 26)
    check:SetPoint("LEFT", 2, 0)
    check:SetScript("OnClick", function(self)
        local e = row.entry
        if e then checked[Key(e)] = self:GetChecked() and true or nil end
        UpdateButton()
    end)
    row.check = check

    local icon = CreateFrame("Button", nil, row)
    icon:SetSize(32, 32)
    icon:SetPoint("LEFT", check, "RIGHT", 4, 0)
    icon.tex = icon:CreateTexture(nil, "ARTWORK")
    icon.tex:SetAllPoints()
    icon:SetScript("OnEnter", function(self)
        local e = row.entry
        if not e then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetBagItem(e.bag, e.slot)
        GameTooltip:Show()
    end)
    icon:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row.icon = icon

    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.name:SetPoint("TOPLEFT", icon, "TOPRIGHT", 8, -2)
    row.name:SetPoint("RIGHT", row, "RIGHT", -4, 0)
    row.name:SetJustifyH("LEFT")
    row.reason = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.reason:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -2)
    row.reason:SetPoint("RIGHT", row, "RIGHT", -4, 0)
    row.reason:SetJustifyH("LEFT")

    rows[i] = row
    return row
end

local COLOR = { high = "|cff40c040", medium = "|cffffd100", low = "|cffa0a0a0" }

function ns.RefreshCleanup()
    if not (window and window:IsShown()) then return end
    entries = ns.FindUnneeded()
    local fresh = {}
    for _, e in ipairs(entries) do
        local k = Key(e)
        if checked[k] ~= nil then
            fresh[k] = true
        elseif e.confidence == "high" and not window.touched then
            fresh[k] = true
        end
    end
    checked = fresh
    for i, e in ipairs(entries) do
        local row = Row(i)
        row.entry = e
        row.icon.tex:SetTexture(e.icon)
        row.name:SetText(e.link or ("item " .. e.itemID))
        row.reason:SetText(COLOR[e.confidence] .. e.confidence:gsub("^%l", string.upper) .. "|r  " .. e.reason)
        row.check:SetChecked(checked[Key(e)] and true or false)
        row:Show()
    end
    for i = #entries + 1, #rows do rows[i]:Hide() end
    window.content:SetHeight(math.max(1, #entries * ROW_H))
    window.empty:SetShown(#entries == 0)
    if #entries == 0 then
        window.empty:SetText(ns.env.hasDatabase()
            and "Nothing to review: no unneeded quest items found."
            or "Nothing to review. (Install Questie for a much better list.)")
    end
    UpdateButton()
end

local function CreateWindow()
    local f
    for _, template in ipairs({ "PortraitFrameTemplate", "ButtonFrameTemplate", "BasicFrameTemplateWithInset" }) do
        local ok, frame = pcall(CreateFrame, "Frame", "BagBuddyCleanupWindow", UIParent, template)
        if ok and frame then f = frame break end
    end
    assert(f, "no window template")
    if ButtonFrameTemplate_HidePortrait then pcall(ButtonFrameTemplate_HidePortrait, f) end
    f:SetSize(420, 480)
    f:SetPoint("CENTER")
    f:SetFrameStrata("HIGH")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    if f.SetTitle then f:SetTitle("Unneeded items") elseif f.TitleText then f.TitleText:SetText("Unneeded items") end
    table.insert(UISpecialFrames, "BagBuddyCleanupWindow")

    local intro = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    intro:SetPoint("TOPLEFT", 16, -34)
    intro:SetPoint("RIGHT", f, "RIGHT", -16, 0)
    intro:SetJustifyH("LEFT")
    intro:SetText("Items you most likely don't need any more. Tick what to delete: they are gone for good.")

    local scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 14, -80)
    scroll:SetPoint("BOTTOMRIGHT", -34, 52)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(360, 1)
    scroll:SetScrollChild(content)
    f.content = content

    f.empty = f:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    f.empty:SetPoint("CENTER", scroll, "CENTER", 0, 0)

    local del = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    del:SetSize(190, 26)
    del:SetPoint("BOTTOM", 0, 16)
    del:SetScript("OnClick", function()
        local n = #CheckedEntries()
        if n > 0 then StaticPopup_Show("BAGBUDDY_DELETE", n) end
    end)
    f.delete = del

    f:SetScript("OnShow", function() f.touched = false; ns.RefreshCleanup() end)
    f:RegisterEvent("BAG_UPDATE_DELAYED")
    f:SetScript("OnEvent", function() ns.RefreshCleanup() end)
    return f
end

StaticPopupDialogs["BAGBUDDY_DELETE"] = {
    text = "Delete %d items for good? They can't be restored.",
    button1 = DELETE or "Delete",
    button2 = CANCEL or "Cancel",
    timeout = 0,
    whileDead = false,
    hideOnEscape = true,
    OnAccept = function()
        ns.DeleteEntries(CheckedEntries())
    end,
}

function ns.OpenCleanup()
    if not window then
        local ok, result = pcall(CreateWindow)
        if not ok then
            ns.Print("could not build the window: " .. tostring(result))
            return
        end
        window = result
    end
    if window:IsShown() then
        ns.RefreshCleanup()
    else
        window:Show()
    end
end
