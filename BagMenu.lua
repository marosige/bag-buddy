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
        if bagID == nil or not (ContainerFrame_IsHeldBag and ContainerFrame_IsHeldBag(bagID)) then return end
    end

    root:CreateDivider()
    root:CreateTitle("Bag Buddy")

    root:CreateCheckbox("Lock slots (click a slot to lock it)",
        function() return ns.lockMode end,
        function() ns.SetLockMode(not ns.lockMode) end):SetResponse(MenuResponse.Close)

    root:CreateCheckbox("Show lock marks",
        function() return ns.db.showLocks end,
        function()
            ns.db.showLocks = not ns.db.showLocks
            ns.Fire("settings")
        end):SetResponse(MenuResponse.Close)

    local count = ns.LockCount()
    if count > 0 then
        root:CreateButton("Unlock all slots (" .. count .. ")", ns.UnlockAll)
    end
end

ns.On("loaded", function()
    if Menu and Menu.ModifyMenu then
        Menu.ModifyMenu("MENU_CONTAINER_FRAME", Fill)            -- separate bags
        Menu.ModifyMenu("MENU_CONTAINER_FRAME_COMBINED", Fill)   -- combined bag
    end
end)
