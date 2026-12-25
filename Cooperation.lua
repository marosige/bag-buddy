-- Mail requests are plain data. The player chooses what to send and what to accept.
local ADDON, ns = ...

-- (owner, 0.1.375) one letter asks for everything chosen: the notice, then the header on a line of
-- its own and one request per line. (owner, 0.1.379: not released yet, so one format, v1, and no
-- code for older letters until a release)
local SUBJECT = "Bag Buddy - Item Transfer Request"
local NOTICE = "This is an automatic item transfer request from the Bag Buddy addon."
local HEADER = "Bag Buddy request v1"
local MAX_BODY = 500      -- (the game's letter body takes 500 letters)
local MAX_RECORDS = 16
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

-- one request: "gear CLASS level role" or "profession id:rank materials" ("-" not scanned, "0" none).
-- (owner, 0.1.379: "gear|DRUID|35ank") words apart by spaces, never "|": the game's text reads "|t",
-- "|r", "|h", "|c" as its own codes, and the letter lost the "t" of tank
local function ParseRecord(data)
    data = data:match("^%s*(.-)%s*$")
    local class, level, role = data:match("^gear (%u+) (%d+) (%l+)$")
    if class then
        local known = false
        for _, token in ipairs(ns.CLASS_TOKENS) do if token == class then known = true break end end
        level = tonumber(level)
        if not known or not level or level < 1 or level > 999 or not ROLES[role] then return nil end
        return { purpose = "gear:" .. role, class = class, level = level, role = role }
    end
    local id, rank, encoded = data:match("^profession (%d+):(%d+) ([%d,%-]+)$")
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

-- (owner, 2026-12-25: not for the first release, docs/board.md) asking for items by letter, and reviewing such a
-- letter, are switched off: no button leads to them and nothing accepted before counts
ns.REQUESTS = ns.TEST_REQUESTS or false

-- every request in a letter, in its order: the lines under the header. Text above the header is not
-- read; one line not understood (or asked twice) makes the whole letter invalid
function ns.ParseCooperationRequests(text)
    if type(text) ~= "string" or #text > MAX_BODY then return nil end
    text = text:gsub("\r\n", "\n")
    local rest
    if text:sub(1, #HEADER + 1) == HEADER .. "\n" then
        rest = text:sub(#HEADER + 2)
    else
        local at = text:find("\n" .. HEADER .. "\n", 1, true)
        if not at then return nil end
        rest = text:sub(at + #HEADER + 2)
    end
    rest = rest:gsub("%s+$", "")
    local records, seen = {}, {}
    for line in (rest .. "\n"):gmatch("(.-)\n") do
        local record = ParseRecord(line)
        if not record or seen[record.purpose] then return nil end
        seen[record.purpose] = true
        table.insert(records, record)
        if #records > MAX_RECORDS then return nil end
    end
    if #records == 0 then return nil end
    return records
end

local function GearRecord(role)
    local _, class = UnitClass("player")
    local level = UnitLevel("player")
    if not class or not level or not ROLES[role] then return nil end
    return "gear " .. class .. " " .. level .. " " .. role
end

local function ProfessionRecord(id)
    local p = ns.Professions()[id]
    if not (PROFESSIONS[id] and p and type(p.rank) == "number") then return nil end
    local known = ns.db.profMats and ns.db.profMats[ns.CharKey()]
    local materials = known and p.name and known[p.name]
    local ids = {}
    for item, needed in pairs(materials or {}) do
        if needed == true then table.insert(ids, item) end
    end
    table.sort(ids)
    local encoded = materials and (#ids > 0 and table.concat(ids, ",") or "0") or "-"
    return "profession " .. id .. ":" .. p.rank .. " " .. encoded, materials ~= nil, #ids
end

-- what you can ask for: { roles = { {key, label} }, professions = { {id, name, rank, scanned, count} } }
function ns.CooperationChoices()
    local result = { roles = {}, professions = {} }
    for _, role in ipairs(ROLE_ORDER) do table.insert(result.roles, { key = role, label = ROLES[role] }) end
    for id, p in pairs(ns.Professions()) do
        if PROFESSIONS[id] then
            local _, scanned, count = ProfessionRecord(id)
            table.insert(result.professions, { id = id, name = PROFESSIONS[id], rank = p.rank, scanned = scanned, count = count })
        end
    end
    table.sort(result.professions, function(a, b) return a.name < b.name end)
    return result
end

-- the body asking for all of choices = { roles = { [role] = true }, professions = { [id] = true } }:
-- text and its requests, or nil and why
function ns.CooperationRequestText(choices)
    local lines = {}
    for _, role in ipairs(ROLE_ORDER) do
        if choices.roles and choices.roles[role] then
            local record = GearRecord(role)
            if not record then return nil, "your class or level is not known yet; try again in a moment." end
            table.insert(lines, record)
        end
    end
    local ids = {}
    for id, on in pairs(choices.professions or {}) do if on then table.insert(ids, id) end end
    table.sort(ids, function(a, b) return (PROFESSIONS[a] or "") < (PROFESSIONS[b] or "") end)
    for _, id in ipairs(ids) do
        local record = ProfessionRecord(id)
        if not record then return nil, "a chosen profession is not known on this character." end
        table.insert(lines, record)
    end
    if #lines == 0 then return nil, "choose what to ask for first." end
    local text = NOTICE .. "\n\n" .. HEADER .. "\n" .. table.concat(lines, "\n")
    if #text > MAX_BODY then return nil, "that is too much for one letter; ask for fewer professions." end
    if text:find("|", 1, true) then return nil, "the request could not be written." end   -- (the game's codes)
    local parsed = ns.ParseCooperationRequests(text)
    if not parsed or #parsed ~= #lines then return nil, "the request could not be written." end
    return text, parsed
end

local function Restore(before)
    pcall(SendMailNameEditBox.SetText, SendMailNameEditBox, before[1])
    pcall(SendMailSubjectEditBox.SetText, SendMailSubjectEditBox, before[2])
    pcall(SendMailBodyEditBox.SetText, SendMailBodyEditBox, before[3])
end

-- (owner, 0.1.375) the player's click fills a letter with the requests: the game's Send Mail page
-- opened, recipient, subject and body set (what was typed there is replaced, as asked). Never sent,
-- never on a reply, and never with money, COD, attachments or an item on the cursor. -> true when ready
function ns.PrepareCooperationRequest(choices, recipient)
    local text, records = ns.CooperationRequestText(choices or {})
    if not text then
        ns.Print(records)
        return false
    end
    if type(recipient) ~= "string" or recipient == "" then
        ns.Print("choose whom to ask first.")
        return false
    end
    if not (MailFrame and MailFrame:IsShown()) then
        ns.Print("open a mailbox first.")
        return false
    end
    if not ns.CursorEmpty() then
        ns.Print("put the item on your cursor away first; the letter was not changed.")
        return false
    end
    if SendMailFrame and not SendMailFrame:IsShown() and _G.MailFrameTab2 then _G.MailFrameTab2:Click() end
    if not (SendMailFrame and SendMailFrame:IsShown() and SendMailNameEditBox and SendMailSubjectEditBox
        and SendMailBodyEditBox) then
        ns.Print("the Send Mail page could not be opened; the letter was not changed.")
        return false
    end
    local free, why = false, "the letter cannot be checked."
    if ns.MailDraftFree then free, why = ns.MailDraftFree() end
    if not free then
        ns.Print(why .. " The letter was not changed.")
        return false
    end
    local before = { SendMailNameEditBox:GetText(), SendMailSubjectEditBox:GetText(), SendMailBodyEditBox:GetText() }
    SendMailNameEditBox:SetText(recipient)
    SendMailSubjectEditBox:SetText(SUBJECT)
    SendMailBodyEditBox:SetText(text)
    if SendMailNameEditBox:GetText() ~= recipient or SendMailSubjectEditBox:GetText() ~= SUBJECT
        or SendMailBodyEditBox:GetText() ~= text then
        Restore(before)
        ns.Print("the request did not fit in the letter; the letter is as it was.")
        return false
    end
    ns.Print(string.format("the request to %s is ready (%d request%s): review it and press Send.",
        recipient, #records, #records == 1 and "" or "s"))
    return true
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
    if type(sender) ~= "string" or sender == "" or subject ~= SUBJECT or not canReply
        or isGM or (money or 0) ~= 0 or (cod or 0) ~= 0 or (items or 0) ~= 0 then return nil end
    local records = ns.ParseCooperationRequests(text)
    if not records then return nil end
    local player = PlayerGUID()
    if not player then return nil end
    return { sender = sender, text = text, records = records, id = id, character = ns.CharKey(), player = player }
end

-- the open letter is a request you could review
function ns.RequestOpen() return ns.REQUESTS and CurrentRequest() ~= nil or false end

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
    if not ns.REQUESTS then return result end   -- (switched off: nothing accepted counts either)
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

local function Labels(records)
    local labels = {}
    for _, data in ipairs(records) do table.insert(labels, PurposeLabel(data)) end
    return table.concat(labels, ", ")
end

-- a short name for the review's line: "Tank gear", "First Aid 150"
local function ShortLabel(data)
    if data.role then return ROLES[data.role] .. " gear" end
    return (PROFESSIONS[data.profession] or "Unknown profession") .. " " .. data.rank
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
    for _, data in ipairs(view.records) do
        if Find(view.player, view.sender, data.purpose) ~= view.previous[data.purpose] then return false end
    end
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
    local store = Store()
    store[view.sender] = store[view.sender] or {}
    local updates = review.updates:GetChecked() and true or nil
    for _, record in ipairs(view.records) do
        local data = Copy(record)
        data.allowUpdates = data.profession and updates or nil
        store[view.sender][data.purpose] = data
    end
    review.view = nil
    review.returnToMail = true
    review:Hide()
    ns.MarkDirty()
    ns.Fire("rulesChanged")
    ns.Print((view.request and "request accepted for " or "permission saved for ")
        .. view.sender .. " (" .. Labels(view.records) .. ").")
end

local function Forget(view)
    local purpose = view.records[1].purpose
    if view.request or not Current(view) or not view.previous[purpose] then
        ns.Print("the permission changed; nothing was removed.")
        return
    end
    local store = Store()
    local selected = store[view.sender]
    selected[purpose] = nil
    if not next(selected) then store[view.sender] = nil end
    review.view = nil
    review.returnToMail = true
    review:Hide()
    ns.MarkDirty()
    ns.Fire("rulesChanged")
    ns.Print("request permission removed for " .. view.sender .. " (" .. PurposeLabel(view.records[1]) .. ").")
end

local function CreateReview()
    local ui = ns.UI
    local f = ui.Companion("BagBuddyRequestReview", "Bag Buddy - Request", ui.SIDE_W, 400, MailFrame)
    f:SetAvoidProvider(function() return _G.OpenMailFrame end)
    f:SetClampedToScreen(true)
    f:Hide()
    f:HookScript("OnHide", function()
        -- (stepped aside for a window of the game: the same review comes back)
        if f.steppingAside then return end
        f.view = nil
        local returnToMail = f.returnToMail
        f.returnToMail = nil
        if ns.FinishMailRequest then ns.FinishMailRequest(returnToMail) end
    end)
    ui.Page(f)
    f.intro = ui.Text(f.toolbar, "GameFontNormal")
    f.intro:SetAllPoints()
    f.intro:SetWordWrap(true)
    f.introHit = CreateFrame("Frame", nil, f)
    f.introHit:SetAllPoints(f.intro)
    f.introHit:EnableMouse(true)
    f.introHit:SetScript("OnEnter", function(self)
        local view = f.view
        if not view then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(view.sender)
        for _, data in ipairs(view.records) do GameTooltip:AddLine(Description(data), 1, 1, 1, true) end
        GameTooltip:Show()
    end)
    f.introHit:SetScript("OnLeave", function() GameTooltip:Hide() end)
    f.scroll:ClearAllPoints()
    f.scroll:SetPoint("TOPLEFT", 8, -6)
    f.scroll:SetPoint("BOTTOMRIGHT", -22, 38)
    f.scroll:EnableMouseWheel(true)
    f.scroll:SetScript("OnMouseWheel", function(self, delta)
        local offset = (tonumber((self:GetVerticalScroll())) or 0) - delta * 36
        local range = tonumber((self:GetVerticalScrollRange())) or 0
        self:SetVerticalScroll(math.max(0, math.min(range, offset)))
    end)
    f.lines = {}
    f.updates = ui.Checkbox(f.body)
    f.updates:SetPoint("BOTTOMLEFT", 6, 4)
    f.updateLabel = ui.Text(f.body, "GameFontHighlightSmall")
    f.updateLabel:SetPoint("LEFT", f.updates, "RIGHT", 3, 0)
    f.updateLabel:SetWidth(ui.SIDE_W - 62)
    f.updateLabel:SetWordWrap(true)
    f.close = ui.Button(f.footer, _G.BACK or "Back", 80, 22)
    f.close:SetPoint("LEFT", 0, 0)
    f.apply = ui.Button(f.footer, "Accept", 120, 22)
    f.apply:SetPoint("RIGHT", 0, 0)
    f.forget = ui.Button(f.footer, "Forget", 90, 22)
    f.forget:SetPoint("RIGHT", f.apply, "LEFT", -4, 0)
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
    local records = view.records
    local scale = (tonumber((review:GetEffectiveScale())) or 1) / (tonumber((UIParent:GetEffectiveScale())) or 1)
    local height = ((tonumber((UIParent:GetHeight())) or 600) - 16) / scale
    review:SetHeight(math.min(500, height))
    local labels, professions, allowed = {}, 0, 0
    for _, data in ipairs(records) do
        table.insert(labels, ShortLabel(data))
        if data.profession then
            professions = professions + 1
            local previous = view.previous[data.purpose]
            if previous and previous.allowUpdates == true then allowed = allowed + 1 end
        end
    end
    review.intro:SetText(#records == 1 and (view.sender .. " - " .. Description(records[1]))
        or (view.sender .. " asks for: " .. table.concat(labels, ", ")))
    review.updates:SetShown(professions > 0)
    review.updateLabel:SetShown(professions > 0)
    review.updates:SetChecked(professions > 0 and allowed == professions)
    review.updateLabel:SetText(professions > 1 and "Allow future updates for these professions"
        or "Allow future updates for this profession")
    local update = professions == #records and allowed == professions
    review.apply:SetText(view.request and (update and "Apply update" or "Accept") or "Save")
    review.apply:SetScript("OnClick", function() Apply(view) end)
    review.forget:SetShown(not view.request)
    review.forget:SetScript("OnClick", function() Forget(view) end)
    local texts = {}
    for _, data in ipairs(records) do
        if #records > 1 then table.insert(texts, "|cffffd100" .. ShortLabel(data) .. "|r") end
        if data.profession then
            if not data.materials then
                table.insert(texts, "Materials not scanned.")
            else
                local items = {}
                for id in pairs(data.materials) do
                    local getInfo = C_Item and C_Item.GetItemInfo or GetItemInfo
                    local ok, name = false, nil
                    if getInfo then ok, name = pcall(getInfo, id) end
                    table.insert(items, (ok and name or "Unknown") .. " (item " .. id .. ")")
                end
                table.sort(items)
                if #items == 0 then table.insert(items, "No requested materials.") end
                for _, line in ipairs(items) do table.insert(texts, line) end
            end
        else
            table.insert(texts, "Gear for " .. Description(data) .. ". Check usability yourself.")
        end
    end
    if not review:Place() then
        review.view, review.waiting = nil, nil   -- (not shown: nothing to come back to)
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
        line:SetWidth(ns.UI.SIDE_W - 52)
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
    local previous = {}
    for _, data in ipairs(request.records) do
        previous[data.purpose] = Find(request.player, request.sender, data.purpose)
    end
    ShowReview({ character=request.character, player=request.player, sender=request.sender, request=request,
        records=request.records, previous=previous })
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
                    ShowReview({ character=character, player=player, sender=who, records={ expected },
                        previous={ [what] = expected } })
                end)
            end
        end
        if not any then root:CreateTitle("None") end
    end)
end
