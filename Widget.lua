--[[
Bag Buddy - the widget (docs/vision.md, "The widget"; full mode). Like a small quest tracker, not a
phone widget: a terse to-do coloured by task type, often empty.
It sits left of the game's backpack button, where the bag slots were: with the widget on, the game's
four bag slots, the reagent bag's and the keyring's are out of sight and take no clicks (owner,
0.1.306: only the backpack; your bags are in the bag window's "Show bag slots"). Always there: "All
set" when there is nothing to do.

What it says (pure ns.WidgetTasks, from the state of your bags, the remembered bank and the place):
- bags nearly full: go and sell first (more places to do it), else go to a bank and pack, else throw
  away finished quest items, else make room (Clean Up);
- finished quest items to throw away, many things to sell (when the bags are not full yet);
- items waiting for someone at a mailbox;
- in a city (resting), the auction house when its prices are old or missing.
]]

local ADDON, ns = ...

local LOW = 4                     -- free slots at or under this: the bags are nearly full
local MANY_TO_SELL = 10           -- this many vendor slots: worth a trip even with room
local SCAN_OLD = 3 * 24 * 3600    -- an auction scan older than this is stale

-- the quest log's colours, by how urgent
local COLOURS = {
    red = { 1, 0.1, 0.1 }, orange = { 1, 0.5, 0.25 }, yellow = { 1, 0.82, 0 },
    green = { 0.25, 0.75, 0.25 }, grey = { 0.6, 0.6, 0.6 },
    pink = { 1, 0.55, 0.75 }, blue = { 0.45, 0.75, 1 },
}
local GAME_COLOUR = { red = "impossible", orange = "verydifficult", yellow = "difficult",
    green = "standard", grey = "trivial" }

local function Colour(key)
    local game = _G.QuestDifficultyColors and _G.QuestDifficultyColors[GAME_COLOUR[key]]
    if game and game.r then return game.r, game.g, game.b end
    local c = COLOURS[key] or COLOURS.yellow
    return c[1], c[2], c[3]
end

local function TaskColour(task)
    if task.key:match("^send:") then return "pink" end
    if task.key == "bank" or task.key == "packed" or task.key == "repack" then return "blue" end
    if task.key == "sell" or task.key == "auction" or task.key == "auctionrun" then return "orange" end
    return task.colour
end

function ns.WidgetSteps(task)
    if task.key == "auctionrun" then
        return { "At the bank: pack for Selling", "At the auction house: sell the items",
            "At the bank: pack your bags again" }
    end
    if task.key:match("^send:") and task.place == "bank" then
        return { "At the bank: pack for Sending", "At the mailbox: fill a letter",
            "Review it and press Send", "At the bank: pack your bags again" }
    end
    return {}
end

local function Days(seconds)
    local days = math.floor(seconds / 86400)
    return days == 1 and "a day" or (days .. " days")
end

local function Plural(n, one, many)
    return n .. " " .. (n == 1 and one or many)
end

-- (pure) the to-do from what is known. s: free, sell (slots for a vendor in the bags), sellAH (for
-- the auction house), bank (slots in the bags that belong in the bank), discard (finished quest item
-- slots), send = { {name, count} }, scanAge (seconds, nil = never), scanWanted, here = { bank, vendor,
-- mail, auction = true: there is one here }, at = the window open now ("bank" | "vendor" | "mail" |
-- "auction" | nil). Each task: key, text, colour, tip, place (where it is done, nil = anywhere), open
-- (a window to open on a click). (owner, 0.1.313) What you can do here comes first.
-- (owner, 0.1.321) the price note: from today's scan when there is one, else from the trend of the
-- scans before (a fresh scan says it for sure)
local function Mood(mood, source)
    if not mood then return "" end
    if source == "today" then
        if mood == "high" then return "\nToday's scan: they sell for more than usual, a good day for it." end
        if mood == "low" then return "\nToday's scan: they sell for less than usual. Waiting a few days may pay." end
        return "\nToday's scan: prices as usual."
    end
    if mood == "high" then return "\nThe last scans: prices are going up. A fresh scan tells for sure." end
    if mood == "low" then return "\nThe last scans: prices are going down. A fresh scan tells for sure." end
    return "\nThe last scans: prices as usual. A fresh scan tells for sure."
end

local function MoodText(mood)
    return mood == "high" and " (prices up)" or mood == "low" and " (prices down)" or ""
end

-- (owner, 0.1.328-329: what it brings, to make it worth the walk) the two largest coins at the end,
-- white numbers with the coin icons
local COIN = "|TInterface\\MoneyFrame\\UI-%sIcon:12:12:2:0|t"
local function Coins(copper)
    copper = math.floor(copper or 0)
    if copper <= 0 then return "" end
    local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
    local parts = {}
    if g > 0 then table.insert(parts, g .. COIN:format("Gold")) end
    if s > 0 and #parts < 2 then table.insert(parts, s .. COIN:format("Silver")) end
    if c > 0 and #parts < 2 and g == 0 then table.insert(parts, c .. COIN:format("Copper")) end
    return "  |cffffffff" .. table.concat(parts, " ") .. "|r"
end
ns.WidgetCoins = Coins

local function FullCoins(copper)
    if not copper or copper <= 0 then return "" end
    return "  |cffffffff" .. ns.Money(copper) .. "|r"
end

local ACTION = {
    sell = "Sell", auction = "Auction", auctionrun = "Bank", bank = "Bank",
    packed = "Bank", repack = "Pack", discard = "Review", room = "Clean",
    scan = "Scan", library = "Books", librarybank = "Bank", combined = "Setup", done = "All set",
}

function ns.WidgetFit(task, width, measure)
    local action = ACTION[task.key]
    if task.key:match("^send:") then action = task.place == "bank" and "Bank" or "Send" end
    if task.key == "auctionrun" and task.short and task.short:match("^Pack") then action = "Pack" end
    action = action or "Setup"
    for _, text in ipairs({ task.text, task.short or task.text, action }) do
        if measure(text) <= width then return text end
    end
    return action
end

local PACKED_FOR_TOWN = { craft = "Crafting", sell = "Selling", mail = "Sending" }

function ns.WidgetTasks(s)
    local here = s.here or {}
    local list = {}
    local function Add(t) table.insert(list, t) end
    local full = s.free == 0
    local vendor, ah = s.sell or 0, s.sellAH or 0
    -- (owner, 0.1.326) out of town with the bags packed for town work: the things you go out with are
    -- in the bank
    local packed = s.packedFor and PACKED_FOR_TOWN[s.packedFor]
    if packed and not here.bank then
        Add({ key = "packed", colour = "red", place = "bank",
            text = "Packed for " .. packed .. ": back to a bank",
            short = "Back to a bank",
            tip = "You left town with your bags packed for " .. packed .. ". What you take out questing or into "
                .. "dungeons is in the bank: go back and pack for Questing or Dungeons & Raids." })
    elseif (s.packedFor == "sell" and vendor + ah == 0) or (s.packedFor == "mail" and (s.sendCarried or 0) == 0) then
        -- (owner, 0.1.326) the selling or sending is done: the bags are still packed for it
        local what = s.packedFor == "sell" and "All sold" or "All sent"
        Add({ key = "repack", colour = "orange", place = "bank",
            text = what .. ": pack your bags again",
            short = "Pack your bags again",
            tip = "Your bags are still packed for " .. packed .. ". At the bank, pick Questing or Dungeons & Raids "
                .. "and press Pack Bags: what you take out comes back into your bags." })
    end
    local items = function(n) return Plural(n, "slot holds", "slots hold") end
    if s.free <= LOW then
        -- one way out: the first you can take here, else sell, the auction house, the bank, throw away
        local ways = {}
        if vendor > 0 and s.at ~= "vendor" then
            table.insert(ways, { key = "sell", place = "vendor",
                text = full and "Bags full: go and sell" or "Go and sell: few free slots",
                short = full and "Bags full: sell" or "Sell: bags nearly full",
                tip = items(vendor) .. " things for a vendor. Any vendor will do." })
        end
        if ah > 0 and s.at ~= "auction" then
            table.insert(ways, { key = "auction", place = "auction",
                text = full and "Bags full: sell at the auction house" or "Sell at the auction house: few free slots",
                short = full and "Bags full: auction" or "Auction: bags nearly full",
                tip = items(ah) .. " things that sell better at auction." .. Mood(s.ahMood, s.ahSource) })
        end
        if s.bank > 0 and s.at ~= "bank" then
            table.insert(ways, { key = "bank", place = "bank",
                text = full and "Bags full: go to a bank" or "Go to a bank and pack: few free slots",
                short = full and "Bags full: bank" or "Bank: bags nearly full",
                tip = items(s.bank) .. " things for the bank. Pack Bags puts them away." })
        end
        if s.discard > 0 then
            table.insert(ways, { key = "discard", open = "cleanup",
                text = "Throw away " .. Plural(s.discard, "finished quest item", "finished quest items"),
                short = "Review quest items: " .. s.discard,
                tip = "Their quests are done. Click to see them in Clean Up." })
        end
        local pick
        for _, w in ipairs(ways) do
            if w.place and here[w.place] then pick = w break end
        end
        pick = pick or ways[1] or { key = "room", open = "cleanup",
            text = full and "Bags full: make room" or "Make room: few free slots",
            tip = "Nothing is clearly spare. Click to see what Clean Up would let go." }
        pick.colour = full and "red" or "orange"
        Add(pick)
    else
        if s.discard > 0 then
            Add({ key = "discard", colour = "yellow", open = "cleanup",
                text = "Throw away " .. Plural(s.discard, "finished quest item", "finished quest items"),
                short = "Review quest items: " .. s.discard,
                tip = "Their quests are done. Click to see them in Clean Up." })
        end
        if s.bank > 0 and here.bank and s.at ~= "bank" then
            Add({ key = "bank", colour = "green", place = "bank", text = "At the bank: pack your bags",
                tip = items(s.bank) .. " things for the bank. Pack Bags puts them away and takes out what you carry." })
        end
        if vendor > 0 and s.at ~= "vendor" and (here.vendor or vendor >= MANY_TO_SELL) then
            Add({ key = "sell", colour = "green", place = "vendor",
                text = here.vendor and "Sell at a vendor: " .. Plural(vendor, "item", "items") or "Sell at the next vendor",
                short = "Sell: " .. Plural(vendor, "item", "items"), value = FullCoins(s.sellMoney),
                tip = items(vendor) .. " things for a vendor." })
        end
        -- (owner, 0.1.321) what waits in the bank for the auction house: two steps, one line. Pack
        -- Bags' Sell Run takes it out, then the auction house; what you carry goes along
        local banked = s.bankAH or 0
        local low = s.ahMood == "low"
        if banked > 0 and s.at ~= "auction" and (here.auction or here.bank or banked >= MANY_TO_SELL) then
            local all = banked + ah
            Add({ key = "auctionrun", colour = low and "grey" or "green", place = "bank",
                text = (s.at == "bank" and "Pack for Selling: " or "Bank, then auction: ")
                    .. Plural(all, "item", "items") .. MoodText(s.ahMood),
                short = (s.at == "bank" and "Pack for Selling: " or "Bank, then auction: ") .. all,
                value = FullCoins((s.sellAHMoney or 0) + (s.bankAHMoney or 0)),
                tip = "1. At the bank: pick Selling and press Pack Bags. It takes out "
                    .. Plural(banked, "item", "items") .. " for the auction house.\n2. At the auction house: sell them"
                    .. (ah > 0 and (" and the " .. ah .. " you carry.") or ".") .. Mood(s.ahMood, s.ahSource) })
        elseif ah > 0 and here.auction and s.at ~= "auction" then
            -- (owner, 0.1.313) whether it is a good time for it, from the scans
            Add({ key = "auction", colour = low and "grey" or "green", place = "auction",
                text = "Sell at auction: " .. Plural(ah, "item", "items") .. MoodText(s.ahMood),
                short = "Auction: " .. Plural(ah, "item", "items"), value = FullCoins(s.sellAHMoney),
                tip = items(ah) .. " things that sell better at auction." .. Mood(s.ahMood, s.ahSource) })
        end
    end
    if s.at ~= "mail" then
        -- (owner, 0.1.348) what you carry goes at any mailbox; what is in the bank first comes out
        for _, p in ipairs(s.send or {}) do
            local carried, banked = p.carried or p.count, (p.count or 0) - (p.carried or p.count)
            if carried > 0 then
                Add({ key = "send:" .. p.name, colour = "green", place = "mail",
                    text = "At a mailbox: " .. Plural(carried, "item", "items") .. " for " .. p.name,
                    short = "Send: " .. Plural(carried, "item", "items"),
                    tip = "At a mailbox, use Fill letter, then review and send it yourself."
                        .. (banked > 0 and ("\n" .. Plural(banked, "more waits", "more wait") .. " in the bank: pack for Sending to send them together.") or "") })
            else
                Add({ key = "send:" .. p.name, colour = "green", place = "bank",
                    text = "Bank, then mailbox: " .. Plural(banked, "item", "items") .. " for " .. p.name,
                    short = "Bank, then send: " .. banked,
                    tip = "1. At the bank: pick Sending and press Pack Bags. It takes them out.\n2. At a mailbox: use Fill letter, then review and send it yourself." })
            end
        end
    end
    if s.scanWanted and here.auction and s.at ~= "auction" and (not s.scanAge or s.scanAge > SCAN_OLD) then
        Add({ key = "scan", colour = "grey", place = "auction",
            text = s.scanAge and ("Scan the auction house: " .. Days(s.scanAge) .. " old") or "Scan the auction house",
            tip = s.scanAge and "Prices change: a new scan keeps selling right."
                or "Bag Buddy knows no prices here yet. Use Scan Prices in the auction companion window." })
    end
    -- (owner, 0.1.350) in the librarian's city: hand in the books you carry, take out the banked ones
    local lib = s.library
    if lib and (lib.bags or 0) > 0 then
        Add({ key = "library", colour = "green",
            text = "Hand in " .. Plural(lib.bags, "library book", "library books") .. " to " .. lib.name,
            short = "Library books: " .. lib.bags,
            tip = lib.name .. " is here in " .. lib.city .. ": hand them in there." })
    end
    if lib and (lib.bank or 0) > 0 then
        Add({ key = "librarybank", colour = "green", place = "bank",
            text = "Bank, then library: " .. Plural(lib.bank, "book", "books") .. " for " .. lib.name,
            short = "Bank, then library: " .. lib.bank,
            tip = "1. At the bank: \"Take them out\" when Bag Buddy asks, then Pack Bags.\n2. Hand them in to "
                .. lib.name .. " here in " .. lib.city .. "." })
    end
    -- (owner, 0.1.332; docs/vision.md "The player's UI is theirs") Bag Buddy's own requests: a game
    -- setting in its way, or in farewell one to put back
    for _, a in ipairs(s.asks or {}) do
        Add({ key = a.key, colour = "yellow", text = a.text, tip = a.tip, act = a.act, decline = a.decline })
    end
    -- what you can do here first, else as they came (the most urgent first)
    local now, later = {}, {}
    for _, t in ipairs(list) do
        table.insert((t.place and here[t.place]) and now or later, t)
    end
    for _, t in ipairs(later) do table.insert(now, t) end
    return now
end

---------------------------------------------------------------------------
-- What is known now
---------------------------------------------------------------------------

local at

local function FreeSlots()
    local free = 0
    for bag = 0, (NUM_BAG_SLOTS or 4) do
        local n, family = C_Container.GetContainerNumFreeSlots(bag)
        if (family or 0) == 0 then free = free + (n or 0) end
    end
    return free
end

-- (owner, 0.1.313) what is here: a capital has a bank, an auction house, mailboxes and vendors; the
-- window open now is here too. (How near an NPC is, the game does not tell; resting says nothing on
-- Forever: owner, 0.1.314, a sleeping bag rests you anywhere)
local CAPITALS = { [1453] = true, [1454] = true, [1455] = true, [1456] = true, [1457] = true, [1458] = true }

local function InCapital()
    local id = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    for _ = 1, 4 do
        if not id then return false end
        if CAPITALS[id] then return true end
        local info = C_Map.GetMapInfo and C_Map.GetMapInfo(id)
        id = info and info.parentMapID
    end
    return false
end

-- (owner, 0.1.317) towns outside the capitals, by the subzone or minimap name the game shows (the
-- English client's; from memory of Classic, not checked on Forever). A mailbox and a vendor apart:
-- many small camps have a vendor and no mailbox
local MAIL_TOWNS = {}
for _, name in ipairs({
    -- Alliance
    "Goldshire", "Kharanos", "Thelsamar", "Menethil Harbor", "Lakeshire", "Darkshire", "Sentinel Hill",
    "Southshore", "Refuge Pointe", "Aerie Peak", "Dolanaar", "Auberdine", "Astranaar", "Theramore Isle",
    "Nijel's Point", "Feathermoon Stronghold",
    -- Horde
    "Razor Hill", "Bloodhoof Village", "The Crossroads", "Camp Taurajo", "Sun Rock Retreat",
    "Splintertree Post", "Freewind Post", "Shadowprey Village", "Camp Mojache", "Brackenwall Village",
    "Brill", "The Sepulcher", "Tarren Mill", "Hammerfall", "Kargath", "Stonard", "Grom'gol Base Camp",
    -- everyone
    "Booty Bay", "Ratchet", "Gadgetzan", "Everlook", "Cenarion Hold", "Light's Hope Chapel", "Thorium Point",
}) do MAIL_TOWNS[name] = true end

local VENDOR_TOWNS = {}
for name in pairs(MAIL_TOWNS) do VENDOR_TOWNS[name] = true end
for _, name in ipairs({
    -- starting areas
    "Northshire Valley", "Northshire Abbey", "Coldridge Valley", "Anvilmar", "Shadowglen", "Aldrassil",
    "Valley of Trials", "Camp Narache", "Deathknell",
    -- Alliance camps
    "Stonetalon Peak", "Thalanaar", "Talrendis Point", "Forest Song", "Chillwind Camp",
    "Nethergarde Keep", "Morgan's Vigil", "Rut'theran Village",
    -- Horde camps
    "Sen'jin Village", "Zoram'gar Outpost", "Malaka'jin", "Valormok", "Bloodvenom Post",
    "Revantusk Village", "Flame Crest",
    -- everyone
    "Marshal's Refuge", "Talonbranch Glade", "Steamwheedle Port",
}) do VENDOR_TOWNS[name] = true end

local function TownHas(list)
    for _, f in ipairs({ GetSubZoneText, GetMinimapZoneText }) do
        local name = f and f()
        if name and list[name] then return true end
    end
    return false
end

local function Here()
    local here = {}
    if InCapital() then
        here.bank, here.auction, here.mail, here.vendor = true, true, true, true
    else
        here.mail, here.vendor = TownHas(MAIL_TOWNS), TownHas(VENDOR_TOWNS)
    end
    if at then here[at] = true end
    return here
end

-- what selling it brings (as "After selling" counts it)
local function Sale(e)
    if not (ns.SaleValue and e.f) then return 0 end
    return ns.SaleValue(e, e.sellTo == "ah" and ns.AHPrice and ns.AHPrice(e.itemID) or nil) or 0
end

---------------------------------------------------------------------------
-- The game's settings (owner, 0.1.332; docs/vision.md "The player's UI is theirs"): Bag Buddy never
-- changes one by itself. It asks in the to-do; a click changes it and keeps the old value; right-click
-- leaves it as it is. Settings > Other > Farewell lists the changes again, to put back one by one.
-- Only the game's C_Container calls: nothing of the game's UI code runs from here
---------------------------------------------------------------------------

local function Mine(name)
    local db = ns.db
    db[name] = db[name] or {}
    local key = ns.CharKey()
    db[name][key] = db[name][key] or {}
    return db[name][key]
end

local function BagName(bag)
    if bag == 0 then return _G.BACKPACK_TOOLTIP or "Backpack" end
    local name = C_Container.GetBagName and C_Container.GetBagName(bag)
    return name or ("bag " .. bag)
end

local function IgnoreGet(bag)
    if bag == 0 then
        return C_Container.GetBackpackAutosortDisabled and C_Container.GetBackpackAutosortDisabled() or false
    end
    local flag = Enum.BagSlotFlags and Enum.BagSlotFlags.DisableAutoSort
    return flag and C_Container.GetBagSlotFlag and C_Container.GetBagSlotFlag(bag, flag) or false
end

local function IgnoreSet(bag, on)
    if bag == 0 then
        if C_Container.SetBackpackAutosortDisabled then C_Container.SetBackpackAutosortDisabled(on) end
    elseif Enum.BagSlotFlags and C_Container.SetBagSlotFlag then
        C_Container.SetBagSlotFlag(bag, Enum.BagSlotFlags.DisableAutoSort, on)
    end
end

-- the bag's "Assign to" ticks: { {flag, label} }
local ASSIGN = { "ClassEquipment", "ClassConsumables", "ClassProfessionGoods", "ClassJunk", "ClassQuestItems", "ClassReagents" }
local ASSIGN_LABEL = { ClassEquipment = "Equipment", ClassConsumables = "Consumables",
    ClassProfessionGoods = "Trade Goods", ClassJunk = "Junk", ClassQuestItems = "Quest Items", ClassReagents = "Reagents" }

local function Assigned(bag)
    local list = {}
    if bag == 0 or not (Enum.BagSlotFlags and C_Container.GetBagSlotFlag) then return list end
    for _, name in ipairs(ASSIGN) do
        local flag = Enum.BagSlotFlags[name]
        if flag and C_Container.GetBagSlotFlag(bag, flag) then
            local label = _G.BAG_FILTER_LABELS and _G.BAG_FILTER_LABELS[flag] or ASSIGN_LABEL[name]
            table.insert(list, { name = name, label = label })
        end
    end
    return list
end

local function AssignSet(bag, names, on)
    if not (Enum.BagSlotFlags and C_Container.SetBagSlotFlag) then return end
    for _, name in ipairs(names) do
        local flag = Enum.BagSlotFlags[name]
        if flag then C_Container.SetBagSlotFlag(bag, flag, on) end
    end
end

local function Changed(key, change)
    Mine("gameChanges")[key] = change
    ns.Print("changed: " .. change.what .. ". Settings > Other > Farewell puts it back.")
end

-- put one change back
local function PutBack(key)
    local changes = Mine("gameChanges")
    local c = changes[key]
    if not c then return end
    if c.kind == "ignore" then IgnoreSet(c.bag, true)
    elseif c.kind == "assign" then AssignSet(c.bag, c.flags, true) end
    changes[key] = nil
    ns.Print("put back: " .. c.what .. ".")
    if not next(changes) and ns.db.farewell then
        ns.db.farewell = false
        ns.Print("farewell: the game's settings are as they were before Bag Buddy.")
        ns.Fire("settings")
    end
end

function ns.GameChanges()
    return Mine("gameChanges")
end

-- what Bag Buddy asks for now: { key, text, tip, act, decline }
function ns.GameAsks()
    local list = {}
    if not (ns.db and ns.Full and ns.Full()) then return list end
    if ns.db.farewell then
        for key, c in pairs(Mine("gameChanges")) do
            table.insert(list, { key = "back:" .. key, text = "Put back: " .. c.what,
                tip = "Farewell: as it was before Bag Buddy changed it. Click to put it back.",
                act = function() PutBack(key) end })
        end
        table.sort(list, function(a, b) return a.key < b.key end)
        return list
    end
    local declined = Mine("gameDeclined")
    local function Decline(key) return function()
        declined[key] = true
        ns.Print("left as it is. (Settings > Other > Farewell forgets it too.)")
    end end
    for _, bag in ipairs(ns.CarriedBags()) do
        local name = BagName(bag)
        local ignoreKey = "ignore:" .. bag
        if not declined[ignoreKey] and IgnoreGet(bag) then
            table.insert(list, { key = ignoreKey, text = "Let Bag Buddy sort your " .. name,
                tip = "The game's bag menu says to ignore it when cleaning up, so Bag Buddy leaves it alone. "
                    .. "Click: Bag Buddy sorts and packs it too. Right-click: leave it as it is.",
                act = function()
                    IgnoreSet(bag, false)
                    Changed(ignoreKey, { kind = "ignore", bag = bag, what = "\"Ignore\" on your " .. name })
                end, decline = Decline(ignoreKey) })
        end
        local key = "assign:" .. bag
        local assigned = Assigned(bag)
        if not declined[key] and #assigned > 0 then
            local labels, names = {}, {}
            for _, a in ipairs(assigned) do table.insert(labels, a.label) table.insert(names, a.name) end
            table.insert(list, { key = key, text = "Let Bag Buddy fill your " .. name,
                tip = "It is assigned to " .. table.concat(labels, ", ") .. " in the game's bag menu: the game puts "
                    .. "only that into it. Click: Bag Buddy places everything. Right-click: leave it as it is.",
                act = function()
                    AssignSet(bag, names, false)
                    Changed(key, { kind = "assign", bag = bag, flags = names,
                        what = "\"Assign to " .. table.concat(labels, ", ") .. "\" on your " .. name })
                end, decline = Decline(key) })
        end
    end
    -- the combined backpack: the game's own handler must set it (from here it would run tainted)
    local combined = C_CVar and C_CVar.GetCVarBool and C_CVar.GetCVarBool("combinedBags")
    if combined == false and not declined.combined then
        table.insert(list, { key = "combined", text = "Use the combined backpack",
            tip = "Bag Buddy dresses the game's combined backpack. Open a bag, click its picture and pick "
                .. (_G.BAG_COMMAND_CONVERT_TO_COMBINED or "Convert to combined bag") .. ". Right-click: leave it as it is.",
            decline = Decline("combined") })
    end
    return list
end

-- (Settings > Other > Farewell switched on: what was declined is forgotten too)
function ns.StartFarewell(on)
    if on then wipe(Mine("gameDeclined")) end
end

local function State()
    local s = { free = FreeSlots(), sell = 0, sellAH = 0, bankAH = 0, bank = 0, sendCarried = 0,
        sellMoney = 0, sellAHMoney = 0, bankAHMoney = 0, discard = 0, send = {}, at = at,
        scanWanted = ns.ScanWanted and ns.ScanWanted(), here = Here(), packedFor = ns.PackedFor and ns.PackedFor(),
        asks = ns.GameAsks(), library = ns.LibraryHere and ns.LibraryHere() }
    local last = ns.LastAuctionScan and ns.LastAuctionScan()
    s.scanAge = last and math.max(0, time() - last) or nil
    local carried = ns.CarriedBags()
    local mine = {}
    for _, b in ipairs(carried) do mine[b] = true end
    local entries, discard = ns.DecisionSnapshot()
    local ahItems = {}
    for _, e in ipairs(entries) do
        if not mine[e.bag] then
            -- the remembered bank: what waits there for the auction house
            if e.place == "sell" and e.sellTo == "ah" and not discard[e.itemID] then
                s.bankAH = s.bankAH + 1
                s.bankAHMoney = s.bankAHMoney + Sale(e)
                ahItems[e.itemID] = (ahItems[e.itemID] or 0) + (e.count or 1)
            end
        else
            if discard[e.itemID] then
                s.discard = s.discard + 1
            elseif e.place == "sell" and e.sellTo == "ah" then
                s.sellAH = s.sellAH + 1
                s.sellAHMoney = s.sellAHMoney + Sale(e)
                ahItems[e.itemID] = (ahItems[e.itemID] or 0) + (e.count or 1)
            elseif e.place == "sell" then
                s.sell = s.sell + 1
                s.sellMoney = s.sellMoney + Sale(e)
            elseif e.place == "bank" or e.place == "send" then
                s.bank = s.bank + 1
                if e.place == "send" then s.sendCarried = s.sendCarried + 1 end
            end
        end
    end
    if (s.sellAH + s.bankAH) > 0 and ns.AuctionMood then s.ahMood, s.ahSource = ns.AuctionMood(ahItems) end
    for _, p in ipairs(ns.MailPlan(entries, ns.db.chars or {})) do
        local carried = 0
        for _, e in ipairs(p.items) do
            if mine[e.bag] then carried = carried + 1 end
        end
        table.insert(s.send, { name = p.name, count = #p.items, carried = carried })
    end
    return s
end

ns.WidgetState = State   -- (for the smoke test and /bab debug)

---------------------------------------------------------------------------
-- The frame
---------------------------------------------------------------------------

local LINE_H, WIDTH = 16, 240
local SHOWN = 2   -- lines that fit in the bar

-- (owner, 0.1.316: the lines got smaller and smaller) the tooltip's lines keep the font another
-- tooltip left on them: every line after the title in the tooltip's own
local function EvenLines()
    local font = _G.GameTooltipText
    if not font then return end
    for i = 2, (tonumber((GameTooltip:NumLines())) or 0) do
        local line = _G["GameTooltipTextLeft" .. i]
        if line and line.SetFontObject then line:SetFontObject(font) end
    end
end

local widget, bankButton, lines = nil, nil, {}
local Tiles   -- (below)

local function Line(i)
    local b = lines[i]
    if b then return b end
    b = CreateFrame("Button", nil, widget)
    b:SetHeight(LINE_H)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b.dash = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.dash:SetPoint("LEFT", 4, 0)
    b.dash:SetText("-")
    b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.text:SetPoint("LEFT", 14, 0)
    b.text:SetPoint("RIGHT", 0, 0)
    b.text:SetJustifyH("LEFT")
    b.text:SetWordWrap(false)
    b:SetScript("OnEnter", function(self)
        if not self.task then return end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(self.task.text .. (self.task.value or ""), Colour(TaskColour(self.task)))
        GameTooltip:AddLine(self.task.tip, 1, 1, 1, true)
        EvenLines()
        GameTooltip:Show()
        self.text:SetTextColor(1, 1, 1)
    end)
    b:SetScript("OnLeave", function(self)
        GameTooltip:Hide()
        if self.task then self.text:SetTextColor(Colour(TaskColour(self.task))) end
    end)
    b:SetScript("OnClick", function(self, mouse)
        local t = self.task
        if not t then return end
        -- (owner, 0.1.332) Bag Buddy's requests: a click does it, right-click leaves it as it is
        if mouse == "RightButton" then
            if t.decline then t.decline() ns.RefreshWidget() end
            return
        end
        if t.act then
            t.act()
            GameTooltip:Hide()
            ns.RefreshWidget()
        elseif t.open then
            ns.OpenWindow(t.open)
        end
    end)
    lines[i] = b
    return b
end

-- the game's bag slots beside the backpack (not the backpack): out of sight and not clickable while
-- the widget is on. Only their alpha and mouse, and the bar's frame art around the backpack alone:
-- nothing of the game's is replaced, its layout runs as before
local function SlotButtons()
    local list = {}
    for i = 0, 3 do
        local b = _G["CharacterBag" .. i .. "Slot"]
        if b then table.insert(list, b) end
    end
    for _, name in ipairs({ "CharacterReagentBag0Slot", "KeyRingButton", "BagBarExpandToggle" }) do
        if _G[name] then table.insert(list, _G[name]) end
    end
    return list
end

local function BankButton()
    if bankButton or not _G.MainMenuBarBackpackButton then return end
    bankButton = CreateFrame("Button", "BagBuddyBankButton", _G.MainMenuBarBackpackButton)
    bankButton:SetSize(30, 30)
    bankButton.active = bankButton:CreateTexture(nil, "BACKGROUND")
    bankButton.active:SetPoint("TOPLEFT", -3, 3)
    bankButton.active:SetPoint("BOTTOMRIGHT", 3, -3)
    bankButton.active:SetColorTexture(1, 0.82, 0, 0.7)
    bankButton.active:Hide()
    bankButton:SetNormalTexture("Interface\\AddOns\\BagBuddy\\bankbuddy.tga")
    bankButton:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    bankButton:SetScript("OnClick", function()
        if ns.BankOpen() then
            ns.CloseBankView()
            ns.OpenBankBuddy()
        else
            ns.ToggleBankView()
        end
    end)
    bankButton:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Bank Buddy")
        GameTooltip:AddLine(ns.BankOpen() and "Your bank is open." or "View your last saved bank and edit your lists.",
            1, 1, 1, true)
        GameTooltip:Show()
    end)
    bankButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function AnchorBankButton(widgetOn)
    BankButton()
    if not bankButton then return end
    local anchor = _G.MainMenuBarBackpackButton
    if not widgetOn then
        local left = anchor:GetLeft()
        for _, b in ipairs(SlotButtons()) do
            local x = b:IsShown() and b:GetLeft()
            if x and (not left or x < left) then anchor, left = b, x end
        end
    end
    bankButton:ClearAllPoints()
    bankButton:SetPoint("RIGHT", anchor, "LEFT", -2, 0)
    bankButton:SetAlpha(ns.BankOpen() and 1 or 0.8)
    bankButton.active:SetShown(ns.BankOpen())
end

local hidden

local function Dividers(alpha)
    local bar = _G.BagsBar
    for _, key in ipairs({ "HorizontalDividersPool", "VerticalDividersPool" }) do
        local pool = bar and bar[key]
        if pool and pool.EnumerateActive then
            for divider in pool:EnumerateActive() do divider:SetAlpha(alpha) end
        end
    end
end

local function GameSlots(hide)
    if hide == hidden then return end
    hidden = hide
    for _, b in ipairs(SlotButtons()) do
        b:SetAlpha(hide and 0 or 1)
        b:EnableMouse(not hide)
    end
    Dividers(hide and 0 or 1)
    -- (owner, 0.1.308) the bag bar's frame around the backpack alone: the widget is a bar of its own
    local bar, backpack = _G.BagsBar, _G.MainMenuBarBackpackButton
    local art = bar and bar.BorderArt
    if art and backpack then
        local around = hide and backpack or bar
        art:ClearAllPoints()
        art:SetPoint("TOPLEFT", around, "TOPLEFT", -6, 6)
        art:SetPoint("BOTTOMRIGHT", around, "BOTTOMRIGHT", 5, -5)
    end
end

-- where the hidden slots were: from the leftmost one to the backpack (nil: not known)
local function SlotsLeft()
    local left
    for _, b in ipairs(SlotButtons()) do
        local x = b:IsShown() and tonumber((b:GetLeft()))
        if x then left = math.min(left or x, x) end
    end
    return left
end

-- (owner, 0.1.307-308: a bar of its own, as if Blizzard had put it there) where the hidden slots
-- were, from the leftmost of them to the backpack, a gap between the two frames, bottoms level, as
-- tall as the backpack or more
-- (owner, 0.1.311: 16 left the first bag slot's edge in sight, and its light when the bags open)
-- our frame reaches 8 px outside: right up to the backpack, over the bag bar's frame there
local GAP = 8
local function Anchor(height)
    widget:ClearAllPoints()
    local backpack = bankButton or _G.MainMenuBarBackpackButton
    local width = WIDTH
    if backpack and backpack:IsVisible() then
        local right = tonumber((backpack:GetLeft()))
        local left = SlotsLeft()
        if left and right then width = math.max(100, right - left - GAP) end
        local h = tonumber((backpack:GetHeight())) or 0
        widget:SetSize(width, math.max(height, h))
        widget:SetPoint("BOTTOMRIGHT", backpack, "BOTTOMLEFT", -GAP, 0)
    else
        widget:SetSize(width, height)
        widget:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", -60, 12)
    end
end

-- (owner, 0.1.318: not the slots behind a black veil) our own background, a soft stone in the empty
-- action slot's colours (widget-back.tga, made by tools/make-widget-back.py), tiled at its own size
local BACK = "Interface\\AddOns\\BagBuddy\\widget-back.tga"
local BACK_W, BACK_H = 256, 64
Tiles = function()
    local w, h = tonumber((widget:GetWidth())) or 0, tonumber((widget:GetHeight())) or 0
    if w <= 0 or h <= 0 or not widget.back then return end
    widget.back:SetTexCoord(0, w / BACK_W, 0, h / BACK_H)
end

local ALL_SET = { key = "done", colour = "grey", text = "All set: nothing to do",
    tip = "Your bags are in order. Bag Buddy says here when they need something." }

local function RefreshTree(tasks)
    local tree = widget.tree
    local content = tree.scroll.content
    local width = math.max(1, (tonumber((widget:GetWidth())) or WIDTH) - 24)
    tree:SetWidth(width + 24)
    content:SetWidth(width)
    local top = tonumber((widget:GetTop())) or 0
    local scale = (tonumber((widget:GetEffectiveScale())) or 1) / (tonumber((UIParent:GetEffectiveScale())) or 1)
    local screenHeight = tonumber((UIParent:GetHeight())) or 600
    local room = math.max(1, (screenHeight - top * scale - 8) / scale)
    local n = 0
    local y = 8
    local function Add(text, colour, indent)
        n = n + 1
        local line = tree.lines[n]
        if not line then
            line = content:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            line:SetJustifyH("LEFT")
            line:SetJustifyV("TOP")
            line:SetWordWrap(true)
            line:SetNonSpaceWrap(true)
            tree.lines[n] = line
        end
        line:ClearAllPoints()
        line:SetPoint("TOPLEFT", content, "TOPLEFT", 4 + indent, -y)
        line:SetWidth(math.max(1, width - indent - 8))
        line:SetHeight(0)
        line:SetText(text)
        line:SetTextColor(Colour(colour))
        line:Show()
        local height = math.max(LINE_H, tonumber((line:GetStringHeight())) or LINE_H)
        line:SetHeight(height)
        y = y + height
    end
    for _, task in ipairs(tasks) do
        Add("- " .. task.text .. (task.value or ""), TaskColour(task), 0)
        for i, step in ipairs(ns.WidgetSteps(task)) do Add(i .. ". " .. step, "grey", 12) end
    end
    for i = n + 1, #tree.lines do tree.lines[i]:Hide() end
    content:SetHeight(y + 8)
    tree:SetHeight(math.min(room, y + 16))
end

function ns.RefreshWidget()
    if not widget then return end
    local on = ns.db.showWidget ~= false
    GameSlots(on)
    AnchorBankButton(on)
    widget:SetShown(on)
    if not on then return end
    local tasks = ns.WidgetTasks(State())
    if #tasks == 0 then tasks = { ALL_SET } end
    -- (owner, 0.1.312) the bar keeps its height: the two most urgent, then a grey "+N" bottom right
    -- for the rest (its tooltip lists every task, owner 0.1.313)
    local shown = math.min(#tasks, SHOWN)
    Anchor(shown * LINE_H + 12)
    Tiles()
    local top = math.floor(((tonumber((widget:GetHeight())) or 0) - shown * LINE_H) / 2)
    local rest = {}
    for i = shown + 1, #tasks do table.insert(rest, tasks[i]) end
    for i = 1, shown do
        local t = tasks[i]
        local b = Line(i)
        b.task = t
        b.text:SetTextColor(Colour(TaskColour(t)))
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", widget, "TOPLEFT", 4, -top - (i - 1) * LINE_H)
        b:SetPoint("RIGHT", widget, "RIGHT", i == shown and -30 or -4, 0)
        local width = math.max(0, (tonumber((widget:GetWidth())) or WIDTH) - 4 - (i == shown and 30 or 4) - 14)
        local function Measure(text)
            b.text:SetText(text)
            local unbounded = b.text.GetUnboundedStringWidth and b.text:GetUnboundedStringWidth()
            return tonumber(unbounded) or tonumber((b.text:GetStringWidth())) or math.huge
        end
        b.text:SetText(ns.WidgetFit(t, width, Measure))
        b:Show()
    end
    for i = shown + 1, #lines do lines[i]:Hide() end
    widget.more.text:SetText(#rest > 0 and ("+" .. #rest) or "^")
    widget.more:Show()
    widget.tasks = tasks
    if widget.tree:IsShown() then RefreshTree(tasks) end
end

local pending
local function Soon()
    if pending then return end
    pending = true
    C_Timer.After(0.3, function()
        pending = nil
        local ok, err = pcall(ns.RefreshWidget)
        if not ok then ns.Print("widget: " .. tostring(err)) end
    end)
end

local function Create()
    widget = CreateFrame("Frame", "BagBuddyWidget", UIParent)
    widget:SetSize(WIDTH, LINE_H)
    -- over the bag bar (its strata, above its level)
    local bar = _G.BagsBar
    widget:SetFrameStrata(bar and bar.GetFrameStrata and bar:GetFrameStrata() or "MEDIUM")
    widget:SetFrameLevel((bar and tonumber((bar:GetFrameLevel())) or 52) + 30)
    widget:Hide()
    -- (owner, 0.1.308) the micro menu's own frame and background (Camelot MainMenuBarMicroMenu.xml):
    -- the action bar frame around it, the icon frame background behind; above the bag bar, so
    -- nothing of it shows through
    local border = widget:CreateTexture(nil, "ARTWORK", nil, -8)
    border:SetPoint("TOPLEFT", -8, 8)
    border:SetPoint("BOTTOMRIGHT", 8, -8)
    if not ns.SetAtlas(border, "UI-HUD-ActionBar-Frame") then border:Hide() end
    local tree = CreateFrame("Frame", nil, widget)
    tree:SetPoint("BOTTOMRIGHT", widget, "TOPRIGHT", 0, 0)
    tree:SetWidth(WIDTH)
    tree:SetFrameStrata(widget:GetFrameStrata())
    tree:SetFrameLevel((tonumber((widget:GetFrameLevel())) or 60) + 10)
    tree:EnableMouse(true)
    tree.lines = {}
    local treeBack = tree:CreateTexture(nil, "BACKGROUND")
    treeBack:SetAllPoints()
    treeBack:SetColorTexture(0.08, 0.07, 0.05, 0.98)
    tree:Hide()
    widget.tree = tree
    local more = CreateFrame("Button", nil, widget)
    more:SetSize(26, LINE_H)
    more:SetPoint("BOTTOMRIGHT", -2, 3)
    more:SetFrameLevel((tonumber((widget:GetFrameLevel())) or 60) + 2)
    more.text = more:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    more.text:SetPoint("RIGHT", -2, 0)
    local generation, leaveTimer = 0, nil
    local function CancelLeave()
        if leaveTimer then leaveTimer:Cancel(); leaveTimer = nil end
    end
    local function Near(f)
        if not GetCursorPosition then return false end
        local x, y = GetCursorPosition()
        local scale = tonumber((f:GetEffectiveScale())) or 1
        local left, right = tonumber((f:GetLeft())), tonumber((f:GetRight()))
        local bottom, top = tonumber((f:GetBottom())), tonumber((f:GetTop()))
        if not (x and y and scale > 0 and left and right and bottom and top) then return false end
        x, y = x / scale, y / scale
        return x >= left - 3 and x <= right + 3 and y >= bottom - 3 and y <= top + 3
    end
    local LeaveTree
    local function OpenTree()
        generation = generation + 1
        CancelLeave()
        local wasShown = tree:IsShown()
        if not tree.scroll then
            tree.scroll = ns.UI.Scroll(tree, WIDTH - 24)
            tree.scroll:SetPoint("TOPLEFT", 4, -4)
            tree.scroll:SetPoint("BOTTOMRIGHT", -18, 4)
            tree.scroll:EnableMouseWheel(true)
            tree.scroll:SetScript("OnMouseWheel", function(self, delta)
                local offset = (tonumber((self:GetVerticalScroll())) or 0) - delta * 36
                local range = tonumber((self:GetVerticalScrollRange())) or 0
                self:SetVerticalScroll(math.max(0, math.min(range, offset)))
            end)
            tree.scroll:SetScript("OnEnter", function() generation = generation + 1; CancelLeave() end)
            tree.scroll:SetScript("OnLeave", function() LeaveTree() end)
        end
        tree:Show()
        RefreshTree(widget.tasks or { ALL_SET })
        if not wasShown then tree.scroll:SetVerticalScroll(0) end
    end
    LeaveTree = function()
        generation = generation + 1
        CancelLeave()
        local current = generation
        local function Check()
            leaveTimer = nil
            if current ~= generation or not tree:IsShown() then return end
            if widget:IsMouseOver() or tree:IsMouseOver() then return end
            if Near(widget) or Near(tree) then
                leaveTimer = C_Timer.NewTimer(0.1, Check)
            else
                tree:Hide()
            end
        end
        leaveTimer = C_Timer.NewTimer(0.25, Check)
    end
    more:SetScript("OnEnter", OpenTree)
    more:SetScript("OnLeave", LeaveTree)
    tree:SetScript("OnEnter", OpenTree)
    tree:SetScript("OnLeave", LeaveTree)
    tree:HookScript("OnHide", function() generation = generation + 1 CancelLeave() end)
    widget:EnableMouse(true)
    widget:HookScript("OnLeave", LeaveTree)
    widget:HookScript("OnHide", function() generation = generation + 1 CancelLeave() tree:Hide() end)
    widget.more = more
    -- an opaque floor in the stone's colour (the bar must not show through), the stone on it
    local floor = widget:CreateTexture(nil, "BACKGROUND", nil, -4)
    floor:SetAllPoints()
    floor:SetColorTexture(40 / 255, 33 / 255, 23 / 255, 1)
    local back = widget:CreateTexture(nil, "BACKGROUND", nil, -3)
    back:SetAllPoints()
    back:SetTexture(BACK, "REPEAT", "REPEAT")
    widget.back = back
end

local PLACES = {
    BANKFRAME_OPENED = "bank", BANKFRAME_CLOSED = false, MERCHANT_SHOW = "vendor", MERCHANT_CLOSED = false,
    MAIL_SHOW = "mail", MAIL_CLOSED = false, AUCTION_HOUSE_SHOW = "auction", AUCTION_HOUSE_CLOSED = false,
}

ns.On("loaded", function()
    if not ns.Full() then return end
    Create()
    local events = CreateFrame("Frame")
    for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_UPDATE_RESTING", "ZONE_CHANGED_NEW_AREA", "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "BAG_SLOT_FLAGS_UPDATED", "BAG_UPDATE_DELAYED",
        "ADDON_LOADED",
        "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "MERCHANT_SHOW", "MERCHANT_CLOSED", "MAIL_SHOW", "MAIL_CLOSED",
        "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED" }) do
        pcall(events.RegisterEvent, events, event)
    end
    events:SetScript("OnEvent", function(_, event)
        local place = PLACES[event]
        if place ~= nil then at = place or nil end
        if event == "BANKFRAME_OPENED" then ns.CloseBankView() end
        Soon()
    end)
    ns.On("placesChanged", Soon)
    ns.On("rulesChanged", Soon)
    ns.On("settings", Soon)
    -- the game lays its bar out again (edit mode, a new bag): its dividers come back
    local bar = _G.BagsBar
    if bar and bar.UpdateDividers then
        hooksecurefunc(bar, "UpdateDividers", function() if hidden then Dividers(0) end end)
    end
    Soon()
end)
