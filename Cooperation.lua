-- Mail requests are plain data. The player chooses what to send and what to accept.
local ADDON, ns = ...

local SUBJECT = "Bag Buddy request"
local PREFIX = "Bag Buddy request v1\n"
local PROFESSIONS = {
    [171] = "Alchemy", [164] = "Blacksmithing", [333] = "Enchanting", [202] = "Engineering",
    [182] = "Herbalism", [165] = "Leatherworking", [186] = "Mining", [393] = "Skinning",
    [197] = "Tailoring", [129] = "First Aid", [356] = "Fishing", [185] = "Cooking",
}
local ROLES, ROLE_ORDER = {}, {}
for _, role in ipairs(ns.GEAR_ROLES) do
    ROLES[role.key] = role.label
    table.insert(ROLE_ORDER, role.key)
end

function ns.ParseCooperationRequest(text)
    if type(text) ~= "string" or #text > 500 or text:sub(1, #PREFIX) ~= PREFIX then return nil end
    local data = text:sub(#PREFIX + 1)
    local class, level, role = data:match("^gear|([A-Z]+)|(%d+)|([a-z]+)$")
    if class then
        local known = false
        for _, token in ipairs(ns.CLASS_TOKENS) do if token == class then known = true break end end
        level = tonumber(level)
        if not known or not level or level < 1 or level > 999 or not ROLES[role] then return nil end
        return { purpose = "gear:" .. role, class = class, level = level, role = role }
    end
    local id, rank, encoded = data:match("^profession|(%d+):(%d+)|([%d,%-]+)$")
    id, rank = tonumber(id), tonumber(rank)
    if not (id and PROFESSIONS[id] and rank and rank <= 9999) then return nil end
    local materials
    if encoded ~= "-" then
        materials = {}
        if encoded ~= "0" then
            local count = 0
            for entry in (encoded .. ","):gmatch("(.-),") do
                local item = tonumber(entry)
                if not item or item < 1 or item > 99999999 or materials[item] then return nil end
                materials[item], count = true, count + 1
                if count > 64 then return nil end
            end
        end
    end
    return { purpose = "profession:" .. id, profession = id, rank = rank, materials = materials }
end

local function RequestText(purpose, choice)
    if purpose == "gear" then
        local _, class = UnitClass("player")
        local level = UnitLevel("player")
        if not class or not level or not ROLES[choice] then return nil end
        return PREFIX .. "gear|" .. class .. "|" .. level .. "|" .. choice
    elseif purpose == "profession" then
        local p = ns.Professions()[choice]
        if not (PROFESSIONS[choice] and p and type(p.rank) == "number") then return nil end
        local known = ns.db.profMats and ns.db.profMats[ns.CharKey()]
        local materials = known and p.name and known[p.name]
        local ids = {}
        for id, needed in pairs(materials or {}) do
            if needed == true then table.insert(ids, id) end
        end
        table.sort(ids)
        local encoded = materials and (#ids > 0 and table.concat(ids, ",") or "0") or "-"
        return PREFIX .. "profession|" .. choice .. ":" .. p.rank .. "|" .. encoded
    end
end

function ns.PrepareCooperationRequest(purpose, choice)
    local text = RequestText(purpose, choice)
    if not text or not ns.ParseCooperationRequest(text) then
        ns.Print("the requested information is unavailable or too large for one letter.")
        return
    end
    if not (MailFrame and MailFrame:IsShown() and SendMailFrame and SendMailFrame:IsShown()
        and SendMailNameEditBox and SendMailSubjectEditBox and SendMailBodyEditBox
        and HasSendMailItem) then
        ns.Print("open a new letter and enter the recipient first.")
        return
    end
    local name = SendMailNameEditBox:GetText()
    if name == "" or not (ns.MailDraftSafe and ns.MailDraftSafe(name, false)) then
        ns.Print("use an addressed, empty letter without money, COD or attachments for the request.")
        return
    end
    SendMailSubjectEditBox:SetText(SUBJECT)
    SendMailBodyEditBox:SetText(text)
    if SendMailSubjectEditBox:GetText() ~= SUBJECT or SendMailBodyEditBox:GetText() ~= text then
        ns.Print("the request did not fit in the letter; review the draft.")
        return
    end
    ns.Print("the request is ready to review; press Send yourself.")
end

local function PlayerGUID()
    if not UnitGUID then return nil end
    local ok, guid = pcall(UnitGUID, "player")
    if ok and type(guid) == "string" and guid ~= "" then return guid end
    return nil
end

local function CurrentRequest()
    if not (MailFrame and MailFrame:IsShown() and OpenMailFrame and OpenMailFrame:IsShown()
        and InboxFrame and GetInboxNumItems and GetInboxHeaderInfo and GetInboxText) then return nil end
    local id = InboxFrame.openMailID
    local count = GetInboxNumItems()
    if type(id) ~= "number" or id % 1 ~= 0 or type(count) ~= "number" or id < 1 or id > count then return nil end
    local _, _, sender, subject, money, cod, _, items, _, _, _, canReply, isGM = GetInboxHeaderInfo(id)
    local text = GetInboxText(id)
    if type(sender) ~= "string" or sender == "" or subject ~= SUBJECT or not canReply or isGM
        or (money or 0) ~= 0 or (cod or 0) ~= 0 or (items or 0) ~= 0 then return nil end
    local parsed = ns.ParseCooperationRequest(text)
    if not parsed then return nil end
    local player = PlayerGUID()
    if not player then return nil end
    return { sender = sender, text = text, data = parsed, id = id, character = ns.CharKey(), player = player }
end

local function Store()
    local key = PlayerGUID()
    if not key then return nil end
    ns.db.cooperation = ns.db.cooperation or {}
    ns.db.cooperation[key] = ns.db.cooperation[key] or {}
    return ns.db.cooperation[key]
end

local function Description(data)
    if data.role then return data.class .. ", level " .. data.level .. ", " .. ROLES[data.role] end
    return (PROFESSIONS[data.profession] or "Unknown profession") .. " " .. data.rank
end

function ns.CooperationTargets()
    local result = {}
    local player = PlayerGUID()
    local store = player and ns.db.cooperation and ns.db.cooperation[player] or {}
    for sender, purposes in pairs(store) do
        local materials, gear = {}, {}
        for _, data in pairs(purposes) do
            if data.profession and PROFESSIONS[data.profession] and data.materials then
                materials[PROFESSIONS[data.profession]] = data.materials
            elseif data.role and ROLES[data.role] then
                gear[data.role] = { class = data.class, level = data.level }
            end
        end
        if next(materials) or next(gear) then
            table.insert(result, { key = sender, name = sender, mats = materials, gear = gear, requested = true })
        end
    end
    return result
end

local function PurposeLabel(data)
    return data.role and ("gear: " .. ROLES[data.role]) or (PROFESSIONS[data.profession] or "unknown profession")
end

function ns.AskCooperationGear(owner)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then
        ns.Print("the role menu is unavailable.")
        return
    end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle("Ask for gear for")
        for _, role in ipairs(ROLE_ORDER) do
            local chosen = role
            root:CreateButton(ROLES[role], function() ns.PrepareCooperationRequest("gear", chosen) end)
        end
    end)
end

function ns.AskCooperationProfession(owner)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then
        ns.Print("the profession menu is unavailable.")
        return
    end
    local choices = {}
    for id, p in pairs(ns.Professions()) do
        if PROFESSIONS[id] then table.insert(choices, { id = id, name = PROFESSIONS[id], rank = p.rank }) end
    end
    table.sort(choices, function(a, b) return a.name < b.name end)
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle("Ask for help with")
        for _, choice in ipairs(choices) do
            local id = choice.id
            root:CreateButton(choice.name .. " " .. (choice.rank or 0), function()
                ns.PrepareCooperationRequest("profession", id)
            end)
        end
        if #choices == 0 then root:CreateTitle("No known professions") end
    end)
end

local review, hookedMail

local function Find(character, sender, purpose)
    local all = ns.db.cooperation
    local byCharacter = all and all[character]
    local bySender = byCharacter and byCharacter[sender]
    return bySender and bySender[purpose]
end

local function Current(view)
    if not (MailFrame and MailFrame:IsShown() and review and review:IsShown()
        and review.view == view and ns.CharKey() == view.character and PlayerGUID() == view.player) then return false end
    if Find(view.player, view.sender, view.purpose) ~= view.previous then return false end
    if not view.request then return true end
    local current = CurrentRequest()
    return current and current.id == view.request.id and current.sender == view.request.sender
        and current.text == view.request.text and current.character == view.character and current.player == view.player
end

local function Copy(data)
    local copy = {}
    for key, value in pairs(data) do copy[key] = value end
    return copy
end

local function Apply(view)
    if not Current(view) then
        ns.Print("the request or permission changed; nothing was saved.")
        return
    end
    local data = Copy(view.request and view.request.data or view.previous)
    data.allowUpdates = data.profession and review.updates:GetChecked() and true or nil
    local store = Store()
    store[view.sender] = store[view.sender] or {}
    store[view.sender][view.purpose] = data
    review.view = nil
    review.returnToMail = true
    review:Hide()
    ns.MarkDirty()
    ns.Fire("rulesChanged")
    ns.Print((view.request and "request accepted for " or "permission saved for ")
        .. view.sender .. " (" .. PurposeLabel(data) .. ").")
end

local function Forget(view)
    if not Current(view) or not view.previous then
        ns.Print("the permission changed; nothing was removed.")
        return
    end
    local store = Store()
    local selected = store[view.sender]
    selected[view.purpose] = nil
    if not next(selected) then store[view.sender] = nil end
    review.view = nil
    review.returnToMail = true
    review:Hide()
    ns.MarkDirty()
    ns.Fire("rulesChanged")
    ns.Print("request permission removed for " .. view.sender .. " (" .. PurposeLabel(view.previous) .. ").")
end

local function CreateReview()
    local ui = ns.UI
    local f = ui.Companion("BagBuddyRequestReview", "Review request", 420, 400, MailFrame)
    f:SetAvoidProvider(function() return _G.OpenMailFrame end)
    f:SetClampedToScreen(true)
    f:Hide()
    f:HookScript("OnHide", function()
        f.view = nil
        local returnToMail = f.returnToMail
        f.returnToMail = nil
        if ns.FinishMailRequest then ns.FinishMailRequest(returnToMail) end
    end)
    f.intro = ui.Text(f, "GameFontNormal")
    f.intro:SetPoint("TOPLEFT", 18, -40)
    f.intro:SetPoint("RIGHT", -18, 0)
    f.intro:SetHeight(32)
    f.intro:SetWordWrap(true)
    f.introHit = CreateFrame("Frame", nil, f)
    f.introHit:SetAllPoints(f.intro)
    f.introHit:EnableMouse(true)
    f.introHit:SetScript("OnEnter", function(self)
        local view = f.view
        if not view then return end
        local data = view.request and view.request.data or view.previous
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(view.sender)
        GameTooltip:AddLine(Description(data), 1, 1, 1, true)
        GameTooltip:Show()
    end)
    f.introHit:SetScript("OnLeave", function() GameTooltip:Hide() end)
    f.scroll = ui.Scroll(f, 378)
    f.scroll:SetPoint("TOPLEFT", 14, -78)
    f.scroll:SetPoint("BOTTOMRIGHT", -28, 94)
    f.scroll:EnableMouseWheel(true)
    f.scroll:SetScript("OnMouseWheel", function(self, delta)
        local offset = (tonumber((self:GetVerticalScroll())) or 0) - delta * 36
        local range = tonumber((self:GetVerticalScrollRange())) or 0
        self:SetVerticalScroll(math.max(0, math.min(range, offset)))
    end)
    f.lines = {}
    f.updates = ui.Checkbox(f)
    f.updates:SetPoint("BOTTOMLEFT", 16, 43)
    f.updateLabel = ui.Text(f, "GameFontHighlightSmall")
    f.updateLabel:SetPoint("LEFT", f.updates, "RIGHT", 3, 0)
    f.updateLabel:SetPoint("RIGHT", -16, 0)
    f.updateLabel:SetWordWrap(true)
    f.apply = ui.Button(f, "Accept", 120, 22)
    f.apply:SetPoint("BOTTOMLEFT", 14, 12)
    f.forget = ui.Button(f, "Forget", 120, 22)
    f.forget:SetPoint("BOTTOM", 0, 12)
    f.close = ui.Button(f, "Back", 120, 22)
    f.close:SetPoint("BOTTOMRIGHT", -14, 12)
    f.close:SetScript("OnClick", function() f.returnToMail = true; f:Hide() end)
    return f
end

local function ShowReview(view)
    if not (MailFrame and MailFrame:IsShown()) then
        ns.Print("open a mailbox to review requests.")
        return
    end
    if not review then
        local ok, result = pcall(CreateReview)
        if not ok then
            ns.Print("could not build the request review: " .. tostring(result))
            return
        end
        review = result
    end
    if MailFrame and MailFrame ~= hookedMail and MailFrame.HookScript then
        hookedMail = MailFrame
        MailFrame:HookScript("OnHide", function() if review then review:Hide() end end)
    end
    review.view = view
    local data = view.request and view.request.data or view.previous
    local scale = (tonumber((review:GetEffectiveScale())) or 1) / (tonumber((UIParent:GetEffectiveScale())) or 1)
    local height = ((tonumber((UIParent:GetHeight())) or 600) - 16) / scale
    review:SetHeight(math.min(500, height))
    review.intro:SetText(view.sender .. " - " .. Description(data))
    review.updates:SetShown(data.profession ~= nil)
    review.updateLabel:SetShown(data.profession ~= nil)
    review.updates:SetChecked(view.previous and view.previous.allowUpdates == true or false)
    review.updateLabel:SetText("Allow future updates for this profession")
    review.apply:SetText(view.request and (view.previous and view.previous.allowUpdates and "Apply update" or "Accept") or "Save")
    review.apply:SetScript("OnClick", function() Apply(view) end)
    review.forget:SetShown(not view.request)
    review.forget:SetScript("OnClick", function() Forget(view) end)
    local texts = {}
    if data.profession then
        if not data.materials then
            table.insert(texts, "Materials not scanned.")
        else
            for id in pairs(data.materials) do
                local getInfo = C_Item and C_Item.GetItemInfo or GetItemInfo
                local ok, name = false, nil
                if getInfo then ok, name = pcall(getInfo, id) end
                table.insert(texts, (ok and name or "Unknown") .. " (item " .. id .. ")")
            end
            table.sort(texts)
            if #texts == 0 then table.insert(texts, "No requested materials.") end
        end
    else
        table.insert(texts, "Gear for " .. Description(data) .. ". Check usability yourself.")
    end
    if not review:Place() then
        review.view = nil
        return
    end
    if ns.SuspendMailForRequest and not ns.SuspendMailForRequest() then return end
    review:Show()
    local y = 6
    for i, text in ipairs(texts) do
        local line = review.lines[i] or review.scroll.content:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        review.lines[i] = line
        line:ClearAllPoints()
        line:SetPoint("TOPLEFT", review.scroll.content, "TOPLEFT", 4, -y)
        line:SetWidth(370)
        line:SetHeight(0)
        line:SetWordWrap(true)
        line:SetNonSpaceWrap(true)
        line:SetJustifyH("LEFT")
        line:SetText(text)
        line:Show()
        local lineHeight = math.max(18, tonumber((line:GetStringHeight())) or 18)
        line:SetHeight(lineHeight)
        y = y + lineHeight
    end
    for i = #texts + 1, #review.lines do review.lines[i]:Hide() end
    review.scroll.content:SetHeight(y + 6)
    review.scroll:SetVerticalScroll(0)
end

function ns.ReviewCooperationRequest()
    local request = CurrentRequest()
    if not request then
        ns.Print("open a valid request letter from a player first.")
        return
    end
    local purpose = request.data.purpose
    ShowReview({ character=request.character, player=request.player, sender=request.sender, purpose=purpose, request=request,
        previous=Find(request.player, request.sender, purpose) })
end

function ns.CooperationPermissions(owner)
    local store, character, player = Store(), ns.CharKey(), PlayerGUID()
    if not (store and player) then
        ns.Print("the current character could not be identified; permissions are unavailable.")
        return
    end
    if not (MenuUtil and MenuUtil.CreateContextMenu) then
        ns.Print("the permissions menu is unavailable.")
        return
    end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle("Accepted requests")
        local any = false
        for sender, purposes in pairs(store) do
            for purpose, data in pairs(purposes) do
                any = true
                local who, what, expected = sender, purpose, data
                root:CreateButton(who .. " - " .. PurposeLabel(data), function()
                    if ns.CharKey() ~= character or PlayerGUID() ~= player or Find(player, who, what) ~= expected then
                        ns.Print("the permission changed; open the list again.")
                        return
                    end
                    ShowReview({ character=character, player=player, sender=who, purpose=what, previous=expected })
                end)
            end
        end
        if not any then root:CreateTitle("None") end
    end)
end
