--[[
Bag Buddy - fields in the game's own bag menu (click the bag icon in the top left of a bag window),
the way Trainer Buddy adds its fields to the trainer's filter menu.
]]

local ADDON, ns = ...

local function Fill(dropdown, root)
    local bagFrame = dropdown and dropdown.GetParent and dropdown:GetParent()
    if not bagFrame then return end
    -- the combined bag window, or a single backpack / carried bag window (not the bank)
    local combined = bagFrame.IsCombinedBagContainer and bagFrame:IsCombinedBagContainer()
    if not combined then
        local bagID = bagFrame.GetBagID and bagFrame:GetBagID()
        -- (the game's ContainerFrame_IsHeldBag is a local function, so check the range ourselves:
        -- the backpack and the carried bags; bank, keyring and the rest are higher / lower)
        local last = NUM_TOTAL_BAG_FRAMES or ((NUM_BAG_SLOTS or 4) + 1)
        if bagID == nil or bagID < 0 or bagID > last then return end
    end

    root:CreateDivider()
    root:CreateTitle("Bag Buddy")
    root:CreateButton("Open Bag Buddy", function() ns.OpenWindow() end)
    root:CreateCheckbox("Set rules",
        function() return ns.ruleMode end,
        function() ns.SetRuleMode(not ns.ruleMode) end):SetResponse(MenuResponse.Close)
    root:CreateCheckbox("Lock slots",
        function() return ns.lockMode end,
        function() ns.SetLockMode(not ns.lockMode) end):SetResponse(MenuResponse.Close)
    root:CreateButton("Your bank", ns.ToggleBankView)
    local count = ns.LockCount()
    if count > 0 then
        root:CreateButton("Unlock all slots (" .. count .. ")", ns.UnlockAll)
    end
end

ns.On("loaded", function()
    if not ns.CanLock() then return end
    if Menu and Menu.ModifyMenu then
        Menu.ModifyMenu("MENU_CONTAINER_FRAME", Fill)            -- separate bags
        Menu.ModifyMenu("MENU_CONTAINER_FRAME_COMBINED", Fill)   -- combined bag
    end
end)
