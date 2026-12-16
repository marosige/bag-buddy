local ADDON, ns = ...

ns.GEAR_ROLES = {
    { key = "tank", label = "Tank" },
    { key = "healer", label = "Healer" },
    { key = "melee", label = "Melee damage" },
    { key = "ranged", label = "Ranged damage" },
}

ns.GEAR_POCKET_RULES = {
    { key = "gear:level", label = "Gear with required level at or below yours" },
    { key = "gear:near", label = "Gear within 10 item levels of your lowest equipped match" },
    { key = "gear:otherclass", label = "Gear explicitly restricted to other classes" },
    { key = "gear:role:tank", label = "Gear you tagged Tank" },
    { key = "gear:role:healer", label = "Gear you tagged Healer" },
    { key = "gear:role:melee", label = "Gear you tagged Melee damage" },
    { key = "gear:role:ranged", label = "Gear you tagged Ranged damage" },
}

function ns.GearPocketRuleMatches(rule, itemID, facts, ctx, link)
    if not facts or (facts.classID ~= 2 and facts.classID ~= 4) then return false end
    if not ctx then return nil end
    if rule == "gear:level" then
        local playerLevel = ctx.level
        if ctx.gearFacts then playerLevel = ctx.gearLevel end
        local required
        if ctx.RequiredLevel then
            required = link and ctx.RequiredLevel(link)
        elseif facts.reqLevelKnown then
            required = facts.reqLevel
        end
        if type(required) ~= "number" or type(playerLevel) ~= "number" then return nil end
        return required <= playerLevel
    elseif rule == "gear:near" then
        if not (link and facts.equipLoc and ctx.ItemLevel and ctx.Equipped) then return nil end
        local itemLevel, wornLevel = ctx.ItemLevel(link), ctx.Equipped(facts.equipLoc)
        if type(itemLevel) ~= "number" or type(wornLevel) ~= "number" then return nil end
        return math.abs(itemLevel - wornLevel) <= 10
    elseif rule == "gear:otherclass" then
        local playerClass = ctx.class
        if ctx.gearFacts then playerClass = ctx.gearClass end
        if not (playerClass and ns.CompleteClassRestriction(facts)) then return nil end
        for _, class in ipairs(facts.classes) do if class == playerClass then return false end end
        return true
    end
    local role = rule:match("^gear:role:([a-z]+)$")
    if role then
        local tags = ctx.gearTags and ctx.gearTags[itemID]
        return tags and tags[role] == true or false
    end
    return false
end

function ns.ProfileRoles(key)
    return ns.db.profileRoles and ns.db.profileRoles[key] or {}
end

function ns.FriendGearProfile(name, owner)
    local profiles = ns.db.friendProfiles and ns.db.friendProfiles[owner or ns.CharKey()]
    return profiles and profiles[name]
end

function ns.SetFriendGearProfile(name, field, value, owner)
    if type(name) ~= "string" or name == "" or (ns.db.chars and ns.db.chars[name]) then return false end
    if field == "class" then
        local valid = false
        for _, token in ipairs(ns.CLASS_TOKENS) do if token == value then valid = true break end end
        if not valid then return false end
    elseif field == "level" then
        if type(value) ~= "number" or value % 1 ~= 0 or value < 1 or value > 999 then return false end
    else
        return false
    end
    ns.db.friendProfiles = ns.db.friendProfiles or {}
    local key = owner or ns.CharKey()
    ns.db.friendProfiles[key] = ns.db.friendProfiles[key] or {}
    local profiles = ns.db.friendProfiles[key]
    profiles[name] = profiles[name] or { roles = {} }
    profiles[name][field] = value
    ns.Fire("rulesChanged")
    return true
end

function ns.SetFriendGearRole(name, role, on, owner)
    local profile = ns.FriendGearProfile(name, owner)
    local valid = false
    for _, r in ipairs(ns.GEAR_ROLES) do if r.key == role then valid = true break end end
    if not valid or not profile then return end
    profile.roles[role] = on and true or nil
    ns.Fire("rulesChanged")
end

function ns.ForgetFriendGearProfile(name, owner)
    local profiles = ns.db.friendProfiles and ns.db.friendProfiles[owner or ns.CharKey()]
    if profiles and profiles[name] then profiles[name] = nil ns.Fire("rulesChanged") end
end

function ns.SetProfileRole(key, role, on)
    local valid = false
    for _, r in ipairs(ns.GEAR_ROLES) do if r.key == role then valid = true break end end
    if not valid or not key or not (ns.db.chars and ns.db.chars[key]) then return end
    ns.db.profileRoles = ns.db.profileRoles or {}
    ns.db.profileRoles[key] = ns.db.profileRoles[key] or {}
    ns.db.profileRoles[key][role] = on and true or nil
    if not next(ns.db.profileRoles[key]) then ns.db.profileRoles[key] = nil end
    ns.Fire("rulesChanged")
end

function ns.GearRoleTags(itemID, key)
    local byCharacter = ns.db.gearRoles and ns.db.gearRoles[key or ns.CharKey()]
    return byCharacter and byCharacter[itemID] or {}
end

function ns.SetGearRoleTag(itemID, role, on, key)
    local valid = false
    for _, r in ipairs(ns.GEAR_ROLES) do if r.key == role then valid = true break end end
    if not valid or type(itemID) ~= "number" then return end
    key = key or ns.CharKey()
    ns.db.gearRoles = ns.db.gearRoles or {}
    ns.db.gearRoles[key] = ns.db.gearRoles[key] or {}
    local byItem = ns.db.gearRoles[key]
    byItem[itemID] = byItem[itemID] or {}
    byItem[itemID][role] = on and true or nil
    if not next(byItem[itemID]) then byItem[itemID] = nil end
    ns.Fire("gearRolesChanged")
    ns.Fire("rulesChanged")
end

function ns.GearFiltersActive(filters)
    return next(filters.classes) ~= nil or next(filters.armor) ~= nil
        or next(filters.roles) ~= nil
end

function ns.GearFilterMatches(facts, filters, roles)
    if not ns.GearFiltersActive(filters) then return true end
    if not facts or (facts.classID ~= 2 and facts.classID ~= 4) then return false end
    if next(filters.classes) then
        local found = false
        for _, class in ipairs(facts.classes or {}) do
            if filters.classes[class] then found = true break end
        end
        if not found then return false end
    end
    if next(filters.armor) and (facts.classID ~= 4 or not filters.armor[facts.subClassID]) then return false end
    if next(filters.roles) then
        local found = false
        for role in pairs(filters.roles) do if roles and roles[role] then found = true break end end
        if not found then return false end
    end
    return true
end
