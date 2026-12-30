--[[
Bag Buddy - the widget (docs/vision.md, "The widget"; full mode). Like a small quest tracker, not a
phone widget: a terse to-do coloured by task type, often empty.
It sits left of Bag Buddy's own bag bar (below: owner, 0.1.367), which stands where the game's bag
bar stood and replaces it. Always there: "All set" when there is nothing to do.

What it says (pure ns.WidgetTasks, from the state of your bags, the remembered bank and the place):
- bags nearly full: go and sell first (more places to do it), else go to a bank and pack, else throw
  away finished quest items, else make room (Clean Up);
- finished quest items to throw away, many things to sell (when the bags are not full yet);
- items waiting for someone at a mailbox;
- in a capital, one town run for all that waits in the bank to be sold or sent: its steps with ticks, the next one on the bar
  (ns.TownRun; owner, 2026-12-29);
- in a city (resting), the auction house when its prices are old or missing.
]]

local ADDON, ns = ...

local LOW = 4                     -- free slots at or under this: the bags are nearly full
local ROOMY = 7                   -- "few free slots" is taken back only here, not at the next slot: no flicker
local MANY_TO_BANK = 8            -- this many things for the bank, bags nearly full: worth saying
local SCAN_OLD = 3 * 24 * 3600    -- an auction scan older than this is stale

-- (owner, 2026-12-22) the colour says how urgent, not what kind: red now; soon: orange-yellow (amber) when
-- the way out is near, lemon yellow when it is not; green can be done in this town; grey can wait; yellow is
-- a click or a request; sending stays pink. The quest log's colours where it has them
local COLOURS = {
    red = { 1, 0.42, 0.38 }, orange = { 1, 0.5, 0.25 }, yellow = { 1, 0.82, 0 },
    green = { 0.25, 0.75, 0.25 }, grey = { 0.6, 0.6, 0.6 },
    pink = { 1, 0.55, 0.75 }, amber = { 1, 0.67, 0 }, lemon = { 1, 0.98, 0.43 },
}
-- (owner, 2026-12-22: "a dark red is hard to read") red is our own lighter one, not the quest log's
local GAME_COLOUR = { orange = "verydifficult", yellow = "difficult",
    green = "standard", grey = "trivial" }

local function Colour(key)
    local game = GAME_COLOUR[key] and _G.QuestDifficultyColors and _G.QuestDifficultyColors[GAME_COLOUR[key]]
    if game and game.r then return game.r, game.g, game.b end
    local c = COLOURS[key] or COLOURS.yellow
    return c[1], c[2], c[3]
end

local function TaskColour(task)
    if task.doing then return "yellow" end   -- (a line that can be done here and now, by a click)
    if task.key:match("^send:") then return "pink" end
    return task.colour   -- (a town run at its mailbox step says pink itself)
end

-- (pure; owner, 0.1.398: "nothing clickable but Throw away") whether a line of the open list takes the
-- mouse: only a task that has something to do of its own, the finished quest items' Throw away (it
-- opens Clean Up; nothing is deleted by it) and Bag Buddy's requests for a game setting (a click is
-- the player's yes, docs/vision.md "The player's UI is theirs"). Every other line is the list's own:
-- a click on it keeps the list or lets it go, a drag on it moves a kept list
function ns.WidgetClickable(task)
    return task.act ~= nil or task.open ~= nil or task.decline ~= nil or task.doing ~= nil
end

-- (owner, 0.1.419: "'At the bank: pack your bags a...' is cut: something shorter, Pack for adventure?") the last
-- step of a run: back at the bank, pack the loadout you go on with. That is the player's pick: Questing,
-- Dungeons & Raids or Crafting (ns.LOADOUTS), so the text names none of them (0.1.420: "adventure" was
-- wrong for a crafter)
local LAST_STEP = "Pack for what's next"

function ns.WidgetSteps(task)
    if task.steps then return task.steps end
    if task.key:match("^send:") and task.place == "bank" then
        return { "At the bank: pack for Sending", "At the mailbox: fill a letter",
            "Review it and press Send", LAST_STEP }
    end
    return {}
end

-- (pure) whether the bags count as nearly full. was: they did a moment ago. Loot and use move the count by one
-- or two all the time, so the warning starts at LOW and ends at ROOMY
function ns.WidgetLow(free, was)
    return free <= LOW or (was == true and free < ROOMY)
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

-- (owner, 0.1.328-329: what it brings, to make it worth the walk; 0.1.401: "gold and silver, no copper;
-- with no gold, silver and copper") every amount the widget shows is its two largest coins, as white
-- numbers with the coin icons: gold and silver, else silver and copper, else copper alone. Only how it
-- is written: what it is worth is never changed. The open list's coins are 12 px, the bar's 10.
-- (owner, 0.1.419: "the copper would fit too") full: all the coins there are, which a line takes when
-- that costs it nothing (ns.WidgetAmount)
local COIN = "|TInterface\\MoneyFrame\\UI-%sIcon:12:12:2:0|t"
local SMALL_COIN = "|TInterface\\MoneyFrame\\UI-%sIcon:10:10:1:0|t"
local function Coins(copper, coin, full)
    copper = math.floor(copper or 0)
    if copper <= 0 then return "" end
    local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
    local parts = {}
    if g > 0 then table.insert(parts, g .. coin:format("Gold")) end
    if s > 0 then table.insert(parts, s .. coin:format("Silver")) end
    if c > 0 and (g == 0 or full) then table.insert(parts, c .. coin:format("Copper")) end
    return table.concat(parts, " ")
end
function ns.WidgetCoins(copper, full) return Coins(copper, COIN, full) end
function ns.WidgetSmallCoins(copper, full) return Coins(copper, SMALL_COIN, full) end

-- (pure) an amount in all its coins when the line loses nothing by it, else in its two largest as
-- before. fits(text) says whether the line, with that amount written, still shows all it showed with
-- the short one and stays inside its room. Never changes what the amount is worth
function ns.WidgetAmount(copper, small, fits)
    local coins = small and ns.WidgetSmallCoins or ns.WidgetCoins
    local short, all = coins(copper), coins(copper, true)
    if all ~= short and fits(all) then return all end
    return short
end

-- (pure) the money a line shows: only where the selling happens (a vendor's line, the auction's, a
-- run's selling steps). (owner, MVP list) The bar's line of a run says what its selling steps bring, once it is under way
-- what the step to do now brings (task.money); the open list (open) keeps it on the steps only, not twice
function ns.WidgetMoney(task, open)
    if task.stepMoney then
        if open then return 0 end
        if task.under then return task.money or 0 end
        local sum = 0
        for _, copper in pairs(task.stepMoney) do sum = sum + (copper or 0) end
        return sum
    end
    return task.money or open and task.listMoney or 0
end

local ACTION = {
    sell = "Sell", auction = "Auction", bank = "Bank",
    packed = "Bank", discard = "Review", room = "Clean",
    vendorsell = "Sell", scan = "Scan", library = "Books", librarybank = "Bank", combined = "Setup", pvp = "PvP", done = "All set",
}

function ns.WidgetFit(task, width, measure)
    local action = task.word or ACTION[task.key]   -- (word: a town run's, by its step)
    if task.key:match("^send:") then action = task.place == "bank" and "Bank" or "Send" end
    if task.key:match("^supply:") then action = "Supplies" end
    if task.doing == "pack" or task.doing == "packmail" then action = "Pack" end
    action = action or "Setup"
    -- (owner, 0.1.401: the whole line with its item count; the price note is what goes first)
    for _, text in ipairs({ task.text, task.plain or task.text, task.short or task.text, action }) do
        if measure(text) <= width then return text, text == action end
    end
    return action, true   -- (true: only the one word is left of it)
end

-- (pure; owner, 2026-12-22: "no cut-off text, rather more in the open list") a line of the open list too long for its
-- room goes on in the next line, between words. Returns the text, how many lines, and the widest of them
function ns.WidgetWrap(text, room, measure)
    local out, line, widest = {}, nil, 0
    for word in text:gmatch("%S+") do
        local longer = line and (line .. " " .. word) or word
        if line and measure(longer) > room then
            table.insert(out, line)
            widest = math.max(widest, measure(line))
            line = word
        else
            line = longer
        end
    end
    table.insert(out, line or "")
    return table.concat(out, "\n"), #out, math.max(widest, measure(line or ""))
end

-- (pure) what comes first: what is urgent, or the window you stand at; then what you can do in this town, what
-- can wait, and Bag Buddy's own requests. A grey hint never takes the bar from a red line
local RANK = { red = 1, amber = 2, lemon = 2, orange = 2, green = 3, yellow = 4, grey = 5 }
local function Rank(t, at)
    if t.doing or (at and t.place == at and t.colour ~= "grey") then return 1 end
    return t.rank or RANK[t.colour] or 4
end

-- (pure; owner, 0.1.401: "the text must fit") what a line of the open list says: the whole line while it
-- fits in the room beside its amount, else the line without its price note (task.plain). A line with
-- nothing shorter is as it is, and the game cuts it. measure(text) is the width the text takes
function ns.WidgetListText(task, room, measure)
    if task.listText and measure(task.listText) <= room then return task.listText end
    if task.plain and measure(task.text) > room then return task.plain end
    return task.text
end

-- (pure; owner, 2026-12-22: "no growing when everything already fits") whether the bar already says all the open
-- list would: every task is one of its lines (drawn: their texts), in full, and none has steps
function ns.WidgetShowsAll(tasks, drawn)
    if #tasks == 0 or #tasks > #drawn then return false end
    for i, t in ipairs(tasks) do
        if #ns.WidgetSteps(t) > 0 or drawn[i] ~= (t.listText or t.text) then return false end
    end
    return true
end

local PACKED_FOR_TOWN = { craft = "Crafting", sell = "Selling", mail = "Sending", town = "Town" }

---------------------------------------------------------------------------
-- The town run (owner, 2026-12-29: "one town run, one unpack, the player picks the tasks, state like a quest log"). When
-- something waits in the bank to be sold or sent, all of it is one task: one pack takes it out, then each place in turn, then
-- the bank again. A step is done when nothing of it is left with you or in the bank; one you leave out ("not now") is neither taken
-- out nor asked for. It is a proposal, not an order: the places can be visited in any way, and the pack at the end ends it.
---------------------------------------------------------------------------

local TOWN_PACK = { sell = "Selling", mail = "Sending", town = "Town" }   -- the packs that start one, and what each is called
local FRESH = 24 * 3600    -- prices older than this are scanned again before anything goes to auction
local KIND_PLACE = { vendor = "vendor", auction = "auction", scan = "auction", mail = "mail" }

-- whom it goes to, after a word ("" with nobody left or nobody picked)
local function Whom(word, people)
    if #people == 0 then return "" end
    return " " .. word .. " " .. (#people > 2 and #people .. " people" or table.concat(people, " and "))
end

-- (pure) the run there is to offer or under way, or nil. s: as for ns.WidgetTasks, and s.town = { choice = { kind = "in" | "out" },
-- seen = { kind = true: it was with you in this run } }, s.warband = { kind = how many of the banked lie in the warband bank }.
-- started; none = all that waits was left out by you; name; kinds[kind] = { carried, banked, on, out }; steps = { { key, text, state = "done" | "todo" | "out", pick,
-- money } }; next = the step to do now; more = what still waits in the bank after the pack; pack, leave = what a click at the bank runs
function ns.TownRun(s)
    if s.light or s.instance then return nil end
    local here, town = s.here or {}, s.town or {}
    local choice, seen = town.choice or {}, town.seen or {}
    -- (under way only where all of it can be done, a capital: at a goblin town's bank no auction house is ever suggested)
    local started = TOWN_PACK[s.packedFor] and here.bank and here.auction and true or false
    local sent, waits, people = 0, 0, {}
    for _, p in ipairs(s.send or {}) do
        local with = p.carried or p.count or 0
        sent, waits = sent + with, waits + (p.count or 0) - with
        table.insert(people, p.name)
    end
    local kinds = {
        vendor = { carried = s.sell or 0, banked = s.bankSell or 0, money = (s.sellMoney or 0) + (s.bankSellMoney or 0) },
        auction = { carried = s.sellAH or 0, banked = s.bankAH or 0, money = (s.sellAHMoney or 0) + (s.bankAHMoney or 0) },
        -- (sendCarried: with nobody picked for them yet they are in no letter, but they are with you to be sent)
        mail = { carried = math.max(sent, s.sendCarried or 0), banked = waits, people = people },
    }
    local vendor, auction, mail = kinds.vendor, kinds.auction, kinds.mail
    for kind, k in pairs(kinds) do
        -- (a pack works with one bank: what lies in the warband bank is no work left over from it)
        if started and s.warband then k.banked = math.max(0, k.banked - (s.warband[kind] or 0)) end
        k.on = k.carried + k.banked > 0 or (started and seen[kind]) or false
        k.out = false
    end
    -- nothing to be sold: a letter alone is its own line until it is under way
    if not started and not vendor.on and not auction.on then return nil end
    -- Auction prices down (known from your own scans only): the auction part waits, unless you want it or already carry it for this run.
    -- Alone it is a hint of its own, and what a vendor takes is not held back with it
    local cheap = s.ahMood == "low" and auction.on
    if cheap and not started and choice.auction ~= "in" then
        if vendor.banked + mail.banked > 0 then auction.out = true
        else vendor.on, mail.on = false, false end
    end
    -- the pack that started it did not take these out: they were not asked for
    if started and s.packedFor ~= "town" then
        for kind, k in pairs(kinds) do
            local asked = (kind == "mail") == (s.packedFor == "mail")
            if not asked and k.carried == 0 and not seen[kind] then k.out = true end
        end
    end
    local wanted, waiting, carried, anyBanked = 0, 0, 0, 0
    for kind, k in pairs(kinds) do
        if choice[kind] then k.out = choice[kind] == "out" end
        if k.on then
            anyBanked = anyBanked + k.banked
            if not k.out then wanted, waiting, carried = wanted + 1, waiting + k.banked, carried + k.carried end
        end
    end
    local function In(k) return k.on and not k.out end
    if not started then
        if anyBanked == 0 or not (here.auction or here.bank) then return nil end
        -- (what you carry sells at the open window without a trip to the bank)
        if wanted == 1 then
            for kind, k in pairs(kinds) do if In(k) and s.at == KIND_PLACE[kind] then return nil end end
        end
        if waiting == 0 then
            -- no trip to the bank for what is left: only what you left out stays listed, to be taken back
            local run = { none = true, kinds = kinds, steps = {}, waiting = anyBanked }
            for _, kind in ipairs({ "vendor", "auction", "mail" }) do
                local k = kinds[kind]
                if In(k) then k.on = false
                elseif k.on then
                    table.insert(run.steps, { key = kind, state = "out", pick = kind, money = 0,
                        text = (kind == "vendor" and "Vendor sell" or kind == "auction" and "Auction sell" or "Mailbox: a letter" .. Whom("to", people)) .. ", not now" })
                end
            end
            return run
        end
    end
    local name = started and TOWN_PACK[s.packedFor] or In(mail) and (In(vendor) or In(auction)) and "Town" or In(mail) and "Sending"
        or In(vendor) and In(auction) and "Selling" or In(vendor) and "Vendor" or "Auction"
    local run = { started = started, name = name, kinds = kinds, waiting = waiting, carried = carried,
        cheap = cheap and In(auction) and choice.auction ~= "in", steps = {} }

    local function Step(key, text, state, pick, money)
        local step = { key = key, text = text, state = state, pick = pick, money = money or 0 }
        table.insert(run.steps, step)
        return step
    end
    local function Kind(kind, text)
        local k = kinds[kind]
        if not k.on then return end
        local left = k.carried + k.banked
        local why = kind == "auction" and k.out and s.ahMood == "low" and ": prices down" or ""
        local step = Step(kind, k.out and (text .. why .. ", not now") or text,
            k.out and "out" or (started and left == 0) and "done" or "todo", kind, not k.out and k.money or 0)
        step.ready = k.carried > 0
    end
    Step("bank", "At the bank: pack for " .. name, started and "done" or "todo")
    -- (owner: "a fresh scan before auctioning") the prices decide what goes to auction and what to a vendor, so with a scan to do
    -- the auction house comes before the vendor
    local due = (s.scanWanted and (not s.scanAge or s.scanAge > FRESH)) and true or false
    local scan = In(auction) and (started and seen.scan or due and not s.scanBusy)
    if scan then
        local out = choice.scan == "out"
        local step = Step("scan", "Scan the auction house" .. (out and ", not now" or ""), out and "out" or due and "todo" or "done", "scan")
        step.ready = not s.scanBusy
        run.scan = not out   -- (nil: no scan in it)
        Kind("auction", "Auction sell")
        Kind("vendor", "Vendor sell")
    else
        Kind("vendor", "Vendor sell")
        Kind("auction", "Auction sell")
    end
    Kind("mail", "Mailbox: a letter" .. Whom("to", people))
    -- what had no room at the first pack, or was brought back into the run since
    run.more = started and waiting or 0
    if run.more > 0 then Step("more", "At the bank: take out " .. run.more .. " more", "todo").ready = s.free > 0 end
    local last = Step("last", LAST_STEP, "todo")
    last.ready = true

    if started then
        local function First(place)
            for _, step in ipairs(run.steps) do
                if step.state == "todo" and step.ready and (not place or KIND_PLACE[step.key] == place) then return step end
            end
        end
        -- at an open window what can be done there; the pack at the end only when nothing else is left (Bank Buddy's options end
        -- the run at any time)
        run.next = s.at == "bank" and run.more > 0 and s.free > 0 and run.steps[#run.steps - 1] or s.at and First(s.at) or First()
        -- all of it done, and nothing in the bank is meant for you: the run is over
        if run.next == last and s.missing == 0 then return nil end
    end
    -- what a click at the bank runs: Selling itself where that is all there is, so Bank Buddy marks it (a town run under way stays one)
    local leave = {}
    for kind, k in pairs(kinds) do if k.on and k.out then leave[kind] = true end end
    if not (leave.vendor or leave.auction) and not In(mail) and not (started and s.packedFor == "town") then
        run.pack = "sell"
    else
        run.pack, run.leave = "town", leave
    end
    return run
end

-- (pure) the run as a line of the to-do: before it starts what it is about, then the step to do now (the bar), and in the open list its
-- steps with their marks. PackHere = the pack at the open bank, as a task
local function TownTask(run, s, PackHere)
    local kinds, atBank = run.kinds, s.at == "bank"
    local task = { key = "townrun", place = "bank", steps = {}, stepMoney = {}, marks = {} }
    for i, step in ipairs(run.steps) do
        task.steps[i], task.marks[i] = step.text, { state = step.state, pick = step.pick, now = step == run.next or nil }
        if step.money > 0 then task.stepMoney[i] = step.money end
    end
    if run.none then
        task.colour, task.word = "grey", "Bank"
        task.text = "Left in the bank for now: " .. Plural(run.waiting, "item", "items")
        task.short = "Not now: " .. run.waiting
        task.tip = "You left it out of the town run. In the open list a click on its box takes it back."
        return task
    end
    local note = kinds.auction.on and not kinds.auction.out and MoodText(s.ahMood) or ""
    if not run.started then
        local n, name = run.waiting, run.name
        local near = (s.here or {}).bank or atBank
        local to = name == "Town" and "sell and send" or name == "Selling" and (run.scan and "auction and vendor" or "vendor and auction")
            or name == "Vendor" and "vendor" or name == "Auction" and "auction" or "mailbox"
        task.plain = near and ("Pack for " .. name .. ": " .. Plural(n, "item", "items"))
            or ("Bank, then " .. to .. ": " .. Plural(n + run.carried, "item", "items"))
        task.text = task.plain .. note
        task.short = near and ("Pack for " .. name .. ": " .. n) or ("Bank, then " .. to .. ": " .. n + run.carried)
        task.word, task.colour = near and "Pack" or "Bank", run.cheap and "grey" or "green"
        task.tip = "One pack takes out " .. Plural(n, "item", "items") .. (run.carried > 0 and (", with the " .. run.carried .. " you carry.") or ".")
            .. " Then each place in turn, and the bank again. In the open list a click on a step's box leaves it out."
            .. (note ~= "" and Mood(s.ahMood, s.ahSource) or "")
        -- (owner, 0.1.412) the bank is open: the line is the player's to click, it packs for the run
        if atBank then task.doing, task.colour, task.pack, task.leave = "packrun", "yellow", run.pack, run.leave end
        return task
    end
    local step, colour = run.next, "green"
    local at = s.at == KIND_PLACE[step.key]
    task.under, task.place, task.rank = true, KIND_PLACE[step.key] or "bank", 2
    if step.key == "scan" then
        task.text, task.word, task.doing = "Scan the auction house", "Scan", at and "scan" or nil
        task.tip = "First the prices: they decide what goes to auction and what a vendor takes."
    elseif step.key == "vendor" then
        local ask = s.autoSell and (s.sellAsk or 0) or kinds.vendor.carried
        local n = at and ask > 0 and ask or kinds.vendor.carried
        task.text = (at and "Vendor sell: " or "Sell at a vendor: ") .. Plural(n, "item", "items")
        task.short, task.word, task.doing = "Sell: " .. n, "Sell", at and ask > 0 and "vendorsell" or nil
        task.money, task.tip = s.sellMoney, "Any vendor will do."
    elseif step.key == "auction" then
        local n = Plural(kinds.auction.carried, "item", "items")
        task.plain = (at and "Auction sell: " or "Sell at auction: ") .. n
        task.text, task.short, task.word = task.plain .. note, "Auction: " .. n, "Auction"
        task.money, task.tip = s.sellAHMoney, "Things that sell better at auction." .. Mood(s.ahMood, s.ahSource)
    elseif step.key == "mail" then
        local n = Plural(kinds.mail.carried, "item", "items")
        task.text, colour = (at and "Fill a letter: " or "At a mailbox: ") .. n .. (#kinds.mail.people > 0 and Whom("for", kinds.mail.people) or " to send"), "pink"
        task.short, task.word = "Send: " .. n, "Send"
        task.tip = "At a mailbox, use Fill letter, then review and send it yourself."
    elseif step.key == "more" then
        task.text = atBank and ("Take out of the bank: " .. Plural(run.more, "item", "items")) or ("Back to the bank: " .. run.more .. " more to take out")
        task.short, task.word = "Bank: " .. run.more .. " more", atBank and "Pack" or "Bank"
        task.tip = "They had no room in your bags at the first pack."
        if atBank then task.doing, task.pack, task.leave = "packrun", run.pack, run.leave end
    elseif atBank then
        local pack = PackHere()
        task.text, task.short, task.doing, task.tip, task.word = pack.text, pack.short, pack.doing, pack.tip, "Pack"
        colour = pack.colour
    else
        colour = "orange"
        task.text = (run.name == "Selling" and "All sold" or run.name == "Sending" and "All sent" or "All done") .. ": pack your bags again"
        task.short, task.word = "Pack your bags again", "Pack"
        task.tip = "At the bank, click Questing or Dungeons & Raids in Bank Buddy: what you take out comes back into your bags."
    end
    task.colour = task.doing and "yellow" or colour
    -- the open list's own headline, unless the line is a click: then it says what the click does
    if not task.doing then
        local done, all = 0, 0
        for _, st in ipairs(run.steps) do
            if st.state ~= "out" then all, done = all + 1, done + (st.state == "done" and 1 or 0) end
        end
        task.listText = (run.name == "Town" and "Town run" or run.name) .. ": " .. done .. " of " .. all .. " done"
    end
    return task
end

function ns.WidgetTasks(s)
    local here = s.here or {}
    local list = {}
    local function Add(t) table.insert(list, t) end
    local full = s.free == 0
    local vendor, ah = s.sell or 0, s.sellAH or 0
    local low = s.low
    if low == nil then low = ns.WidgetLow(s.free) end
    -- (missing: what the bank holds that your lists want in your bags; nil: not known)
    local missing, bankCount = s.missing or 0, s.bank or 0
    local moves = bankCount + missing
    -- a full bank takes nothing: no trip for it, unless it has something for you
    local bankUse = moves > 0 and not s.packSettled and (missing > 0 or not s.bankFull)
    -- the pack at the open bank: the loadout in use, or (Light has no loadouts) the simple move
    local function PackHere()
        local ready = s.packReady ~= false
        local text
        if s.light then
            text = (bankCount == 0 and "Take out of the bank: " or "Move to the bank: ") .. Plural(bankCount == 0 and missing or bankCount, "item", "items")
        else
            text = (ready and s.loadout and ("Pack for " .. s.loadout) or "Pack your bags") .. ": " .. Plural(moves, "item", "items")
        end
        return { key = "bank", colour = ready and "yellow" or "green", place = "bank", doing = ready and "pack" or nil,
            text = text, short = (s.light and "Move: " or "Pack: ") .. Plural(moves, "item", "items"),
            tip = bankCount .. " go into the bank, " .. missing .. " come into your bags." }
    end
    -- (owner, 2026-12-28) in a battleground, or waiting for one wherever you are, with the bags not packed for PvP. A battleground has
    -- no bank: there it is only a warning. At the open bank a click packs. Light has no loadouts
    local toPvp = false
    if not s.light and s.packedFor ~= "pvp" then
        if s.pvp then
            Add({ key = "pvp", colour = "red", text = "Careful: not packed for PvP", short = "Not packed for PvP",
                tip = "Your bags were not packed for PvP. What you carry is what you have in here." })
        elseif s.queued and s.pvpReady == false then
            Add({ key = "pvp", colour = "orange", rank = 1, text = "Battleground queue: no Carry list for PvP", short = "No list for PvP",
                tip = "No Carry list with something on it is lit for PvP, so there is nothing to pack for it. Light one in Bank Buddy." })
        elseif s.queued then
            toPvp = true
            Add({ key = "pvp", colour = s.at == "bank" and "yellow" or "orange", rank = 1, place = "bank",
                doing = s.at == "bank" and "packpvp" or nil,
                text = "Battleground queue: pack for PvP", short = "Pack for PvP",
                tip = "You are waiting for a battleground and your bags are not packed for PvP. At a bank, click PvP in Bank Buddy." })
        end
    end
    -- (owner, 0.1.326) out of town with the bags packed for town work: the things you go out with are
    -- in the bank. (Selling and Sending leave them with you when they fit: said only when something was left behind.)
    local packed = not s.light and not toPvp and s.packedFor and PACKED_FOR_TOWN[s.packedFor]
    local left = s.packedFor == "craft" or s.missing == nil or missing > 0
    local run = ns.TownRun(s)
    local under = run and run.started
    -- whether a kind of work is the run's, so no line of its own
    local function InRun(kind) return run ~= nil and run.kinds[kind].on end
    if packed and not here.bank and left and not s.instance then
        Add({ key = "packed", colour = "red", place = "bank",
            text = "Packed for " .. packed .. ": back to a bank",
            short = "Back to a bank",
            tip = "You left town with your bags packed for " .. packed .. ". What you take out questing or into "
                .. "dungeons is in the bank: go back and pack for Questing or Dungeons & Raids." })
    end
    local items = function(n) return Plural(n, "slot holds", "slots hold") end
    -- (during a town run full bags are what the pack made of them, and the run's next step empties them)
    if low and not under then
        run = nil
        -- (owner, 2026-12-21: "in a quest area: throw the useless away, or visit a vendor soon") the ways out, what can be done
        -- here first. The bank only when much waits for it, or nothing else is left
        local ways, toSend = {}, 0
        for _, p in ipairs(s.send or {}) do toSend = toSend + (p.carried or p.count or 0) end
        -- (at the window that frees the room there is nothing to send you elsewhere for: no "make room", which
        -- at a vendor would even say to throw away what you can sell there)
        local solved = (s.at == "vendor" and vendor > 0) or (s.at == "auction" and ah > 0)
            or (s.at == "bank" and bankUse and bankCount > 0) or (s.at == "mail" and toSend > 0)
        if s.discard > 0 and not s.pvp then
            table.insert(ways, { key = "discard", open = "cleanup",
                text = "Throw away " .. Plural(s.discard, "finished quest item", "finished quest items"),
                short = "Review quest items: " .. s.discard,
                tip = "Their quests are done. Click to see them in Clean Up." })
        end
        if (s.room or 0) > 0 and not solved and not s.pvp then
            table.insert(ways, { key = "room", open = "cleanup",
                text = "Make room: throw away " .. Plural(s.room, "useless item", "useless items"),
                short = "Make room: " .. s.room,
                tip = "Bag Buddy counted " .. s.room .. " things you can do without, the cheapest first. Click to review them in Clean Up: nothing is deleted until you say so." })
        end
        -- (in a dungeon or a raid no vendor and no bank: you cannot go there now)
        if vendor > 0 and not solved and s.at ~= "vendor" and not s.instance then
            table.insert(ways, { key = "sell", place = "vendor", listMoney = s.sellMoney,
                listText = (full and "Bags full: go and sell " or "Vendor sell: few free slots, ") .. Plural(vendor, "item", "items"),
                text = full and "Bags full: go and sell" or "Vendor sell: few free slots",
                short = full and "Bags full: sell" or "Vendor: bags nearly full",
                tip = items(vendor) .. " things for a vendor. Any vendor will do." })
        end
        if ah > 0 and (s.at == "auction" or here.auction and not solved) then
            table.insert(ways, { key = "auction", place = "auction", listMoney = s.sellAHMoney,
                listText = (full and "Bags full: sell at the auction house, " or "Auction sell: few free slots, ") .. Plural(ah, "item", "items"),
                text = full and "Bags full: sell at the auction house" or "Auction sell: few free slots",
                short = full and "Bags full: auction" or "Auction: bags nearly full",
                tip = items(ah) .. " things that sell better at auction." .. Mood(s.ahMood, s.ahSource) })
        end
        if s.at == "bank" then
            if bankUse and bankCount > 0 and not toPvp then table.insert(ways, PackHere()) end
        elseif not solved and bankCount > 0 and not s.bankFull and not s.instance and (full or bankCount >= MANY_TO_BANK or #ways == 0) then
            table.insert(ways, { key = "bank", place = "bank",
                text = full and "Bags full: go to a bank" or "Go to a bank: few free slots",
                listText = (full and "Bags full: go to a bank, " or "Go to a bank: few free slots, ") .. Plural(bankCount, "item", "items") .. " for it",
                short = full and "Bags full: bank" or "Bank: bags nearly full",
                tip = items(bankCount) .. " things for the bank." })
        end
        -- what can be done here first, then the rest (the bar shows the first two, the open list all)
        local first, rest = {}, {}
        for _, w in ipairs(ways) do table.insert((w.place and here[w.place]) and first or rest, w) end
        for _, w in ipairs(rest) do table.insert(first, w) end
        ways = first
        if #ways == 0 and not solved and not s.pvp then
            ways[1] = { key = "room", text = full and "Bags full: make room" or "Make room: few free slots",
                tip = "Nothing is clearly spare. Clean Up shows what it would let go.", open = "cleanup" }
        end
        for _, w in ipairs(ways) do
            local near = not w.place or here[w.place] or s.at == w.place   -- (Clean Up is always at hand)
            if not w.doing then
                w.colour = w.key == "discard" and "yellow" or full and "red" or near and "amber" or "lemon"
                w.rank = RANK[full and "red" or "amber"]
            end
            Add(w)
        end
    else
        if s.discard > 0 and not s.pvp then
            Add({ key = "discard", colour = "yellow", open = "cleanup",
                text = "Throw away " .. Plural(s.discard, "finished quest item", "finished quest items"),
                short = "Review quest items: " .. s.discard,
                tip = "Their quests are done. Click to see them in Clean Up." })
        end
        -- (owner, 0.1.321) what waits in the bank to be sold or sent: the steps on one line. The pack takes it out, then each
        -- place in turn; what you carry goes along. (owner, 0.1.397) named by what is to be done
        local cheap = s.ahMood == "low"
        local runTask = run and TownTask(run, s, PackHere)
        -- (the run is done and a battleground waits: the pack for PvP is the one to make)
        if toPvp and under and run.next.key == "last" then runTask = nil end
        -- (owner, 0.1.361) the plain pack only when no packing for a run is asked for here: "pack your
        -- bags" (for your loadout) next to "pack for Selling" said two things at once
        local packRun = under or (run and not run.none and not run.cheap and (here.bank or s.at == "bank"))
        for _, p in ipairs(s.at ~= "mail" and not s.light and s.send or {}) do
            if (p.carried or p.count or 0) == 0 and (p.count or 0) > 0 and here.bank and not InRun("mail") then packRun = true end
        end
        if packRun and runTask then
            Add(runTask)
            runTask = nil
        elseif bankUse and here.bank and not packRun and not toPvp then
            -- (a line goes when it is done, not when the window opens: at the open bank it is the click)
            Add(s.at == "bank" and PackHere() or { key = "bank", colour = "green", place = "bank",
                text = s.light and "At the bank: move your items" or "At the bank: pack your bags",
                listText = (s.light and "At the bank: move your items" or "At the bank: pack your bags")
                    .. " (" .. (bankCount > 0 and (bankCount .. " in") or "") .. (bankCount > 0 and missing > 0 and ", " or "")
                    .. (missing > 0 and (missing .. " out") or "") .. ")",
                short = "Bank: " .. Plural(moves, "item", "items"),
                tip = bankCount .. " go into the bank, " .. missing .. " come into your bags." })
        end
        -- (a run that includes the vendor has taken the carried vendor items into its steps)
        if vendor > 0 and s.at ~= "vendor" and not InRun("vendor") and here.vendor then
            Add({ key = "sell", colour = "green", place = "vendor",
                text = "Sell at a vendor: " .. Plural(vendor, "item", "items"),
                short = "Sell: " .. Plural(vendor, "item", "items"), money = s.sellMoney,
                tip = items(vendor) .. " things for a vendor." })
        end
        if runTask then Add(runTask) end
        if not InRun("auction") and ah > 0 and (s.at == "auction" or (s.light or (s.bankAH or 0) == 0) and here.auction) then
            -- (owner, 0.1.313) whether it is a good time for it, from the scans
            local auctionText = (s.at == "auction" and "Auction sell: " or "Sell at auction: ") .. Plural(ah, "item", "items")
            Add({ key = "auction", colour = cheap and "grey" or "green", place = "auction",
                text = auctionText .. MoodText(s.ahMood), plain = auctionText,
                short = "Auction: " .. Plural(ah, "item", "items"), money = s.sellAHMoney,
                tip = items(ah) .. " things that sell better at auction." .. Mood(s.ahMood, s.ahSource) })
        end
    end
    -- (owner, 0.1.412) at an open vendor with Auto-sell off: the carried vendor items are one yellow line,
    -- and a click does what the vendor window's own button does (nothing sells by itself)
    -- With Auto-sell on only what it does not take: types you have not approved yet
    local ask = s.autoSell and (s.sellAsk or 0) or vendor
    if s.at == "vendor" and ask > 0 and not (under and run.next.key == "vendor") then
        Add({ key = "vendorsell", colour = "yellow", place = "vendor", doing = "vendorsell",
            text = "Vendor sell: " .. Plural(ask, "item", "items"), short = "Vendor sell: " .. ask,
            money = s.autoSell and s.sellAskMoney or not s.autoSell and s.sellMoney or nil, tip = items(ask) .. " things for a vendor." })
    end
    -- (owner, 0.1.348) what you carry goes at any mailbox; what is in the bank first comes out
    for _, p in ipairs(s.send or {}) do
        local carried, banked = p.carried or p.count, (p.count or 0) - (p.carried or p.count)
        if InRun("mail") and (s.at ~= "mail" or under and not run.kinds.mail.out) then
            -- (the run's own step)
        elseif carried > 0 and here.mail then
            Add({ key = "send:" .. p.name, colour = "green", place = "mail",
                text = (s.at == "mail" and "Fill a letter: " or "At a mailbox: ") .. Plural(carried, "item", "items") .. " for " .. p.name,
                short = "Send: " .. Plural(carried, "item", "items"),
                tip = "At a mailbox, use Fill letter, then review and send it yourself."
                    .. (banked > 0 and ("\n" .. Plural(banked, "more waits", "more wait") .. " in the bank: pack for Sending to send them together.") or "") })
        elseif carried == 0 and here.bank then
            -- (Light has no Sending pack: its items are taken out by hand)
            local atBank = s.at == "bank" and not s.light
            Add({ key = "send:" .. p.name, colour = atBank and "yellow" or "green", place = "bank", doing = atBank and "packmail" or nil,
                steps = s.light and { "At the bank: take them out", "At the mailbox: fill a letter", "Review it and press Send" } or nil,
                text = (atBank and "Pack for Sending: " or "Bank, then mailbox: ") .. Plural(banked, "item", "items") .. " for " .. p.name,
                short = "Bank, then send: " .. banked,
                tip = "1. At the bank: click Sending in Bank Buddy. It takes them out.\n2. At a mailbox: use Fill letter, then review and send it yourself." })
        end
    end
    -- (owner, 0.1.412) at the open auction house the suggestion is a yellow line that starts the scan (the
    -- one the companion's button starts), unless one runs or the server has not answered a scan lately
    local scanDue = s.scanWanted and (not s.scanAge or s.scanAge > SCAN_OLD)
    if scanDue and s.at == "auction" and not s.scanBusy and not (under and run.next.key == "scan") then
        Add({ key = "scan", colour = "yellow", place = "auction", doing = "scan",
            text = s.scanAge and ("Scan the auction house: " .. Days(s.scanAge) .. " old") or "Scan the auction house",
            tip = "Prices change: a new scan keeps selling right." })
    elseif scanDue and here.auction and s.at ~= "auction" and not s.scanBusy and not s.light and not (run and run.scan ~= nil) then
        -- (not while the server allows no scan; Light decides nothing by the prices, so it says it at the auction house only)
        Add({ key = "scan", colour = "grey", place = "auction",
            text = s.scanAge and ("Scan the auction house: " .. Days(s.scanAge) .. " old") or "Scan the auction house",
            tip = s.scanAge and "Prices change: a new scan keeps selling right."
                or "Bag Buddy knows no prices here yet. Use Scan Prices in the auction companion window." })
    end
    -- (owner, 0.1.350) in the librarian's city: hand in the books you carry, take out the banked ones
    local lib = s.library
    if lib and (lib.bags or 0) > 0 then
        Add({ key = "library", colour = "green", near = true,
            text = "Hand in " .. Plural(lib.bags, "library book", "library books") .. " to " .. lib.name,
            short = "Library books: " .. lib.bags,
            tip = lib.name .. " is here in " .. lib.city .. ": hand them in there." })
    end
    if lib and (lib.bank or 0) > 0 then
        Add({ key = "librarybank", colour = "green", place = "bank",
            text = "Bank, then library: " .. Plural(lib.bank, "book", "books") .. " for " .. lib.name,
            short = "Bank, then library: " .. lib.bank,
            tip = "1. At the bank: \"Take them out\" when Bag Buddy asks, then pack your bags.\n2. Hand them in to "
                .. lib.name .. " here in " .. lib.city .. "." })
    end
    -- (owner, 2026-12-21) what you carry runs short: grey as it begins to, yellow when it is nearly gone. The bank's share only in the
    -- open list
    for _, r in ipairs(s.supplies or {}) do
        -- (in a dungeon there is nothing to buy: only what is nearly gone)
        if not (s.instance and r.level == "low") then
            local text = r.level == "out" and ("Out of " .. r.label:lower()) or (r.label .. " running low: " .. r.have .. " left")
            Add({ key = "supply:" .. r.key, colour = r.level == "low" and "grey" or "orange",
                text = text, listText = text .. (r.banked > 0 and (", " .. r.banked .. " in the bank") or ""),
                short = r.level == "out" and ("Out: " .. r.label:lower()) or (r.label .. ": " .. r.have),
                tip = "Your Carry lists ask for more " .. r.label:lower() .. " than you have. Buy some" .. (r.banked > 0 and ", or take the " .. r.banked .. " from the bank." or ".") })
        end
    end
    -- (owner, 0.1.332; docs/vision.md "The player's UI is theirs") Bag Buddy's own requests: a game
    -- setting in its way, or in farewell one to put back
    for _, a in ipairs(s.instance and {} or s.asks or {}) do
        Add({ key = a.key, colour = "yellow", rank = 6, text = a.text, tip = a.tip, act = a.act, decline = a.decline })
    end
    -- the most urgent first; among equals what you can do here, else as they came
    local order = {}
    for i, t in ipairs(list) do order[t] = i end
    local function Far(t)
        if s.at and t.place == s.at then return 0 end
        return (t.near or (t.place and here[t.place])) and 1 or 2
    end
    table.sort(list, function(a, b)
        local ra, rb = Rank(a, s.at), Rank(b, s.at)
        if ra ~= rb then return ra < rb end
        if Far(a) ~= Far(b) then return Far(a) < Far(b) end
        return order[a] < order[b]
    end)
    return list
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
-- English client's; every name is in Forever's own table of zones, whether a mailbox or a vendor is there
-- is from memory of Classic). A mailbox and a vendor apart: many small camps have a vendor and no mailbox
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
        -- (some of the game's names end in a space: "Talonbranch Glade ")
        local name = f and f()
        if name and list[name:match("^%s*(.-)%s*$")] then return true end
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
    return ns.SaleValue(e, e.sellTo == "ah" and ns.AHPrice and ns.AHPrice(ns.PriceKey(e.itemID, e.link)) or nil) or 0
end

---------------------------------------------------------------------------
-- The game's settings (owner, 0.1.332; docs/vision.md "The player's UI is theirs"): Bag Buddy never
-- changes one by itself. It asks in the to-do; a click changes it and keeps the old value; right-click
-- leaves it as it is. Settings > On your screen > Farewell lists the changes again, to put back one by one.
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
    ns.Print("changed: " .. change.what .. ". Settings > On your screen > Farewell puts it back.")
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
        ns.Print("left as it is. (Settings > On your screen > Farewell forgets it too.)")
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

-- (Settings > On your screen > Farewell switched on: what was declined is forgotten too)
function ns.StartFarewell(on)
    if on then wipe(Mine("gameDeclined")) end
end

-- (owner, 2026-12-29) the town run as it stands, per character: what you left out or took back (choice), what was with you in this run
-- (seen: a step with nothing left is done, not gone), and whether steps were left at the last look (open)
local CHOICE_KEPT = 12 * 3600   -- a choice no run came of is forgotten after this

-- a pack has finished (Bank.lua). key: a loadout ends the run; "sell", "mail" or "town" starts it, or goes on with it
function ns.NoteTownPack(key, leave)
    local town = Mine("town")
    if not TOWN_PACK[key] then wipe(town) return end
    local choice = town.choice or {}
    if key == "sell" then choice.vendor, choice.auction = nil, nil elseif key == "mail" then choice.mail = nil end
    for kind in pairs(leave or {}) do choice[kind] = "out" end
    -- (one that had nothing left to do is over: this pack begins a new one)
    if not town.open then town.seen = {} end
    town.choice, town.at = choice, time()
end

-- a click on a step's box in the open list: left out, or taken back
function ns.TownPick(kind, out)
    local town = Mine("town")
    town.choice = town.choice or {}
    town.choice[kind], town.at = out and "out" or "in", time()
    ns.RefreshWidget()
end

-- what the run remembers of the state now (the widget's refresh only: ns.WidgetState reads and keeps nothing)
local function KeepTown(s)
    local town = s.town
    if not TOWN_PACK[s.packedFor] then
        if town and town.choice and time() - (town.at or 0) > CHOICE_KEPT then wipe(town) end
        return
    end
    if s.light or not (s.here.bank and s.here.auction) then return end
    town = Mine("town")
    s.town = town
    town.seen = town.seen or {}
    local run = ns.TownRun(s)
    for kind, k in pairs(run and run.kinds or {}) do if k.carried > 0 then town.seen[kind] = true end end
    if run and run.scan ~= nil then town.seen.scan = true end
    town.open = run ~= nil and run.next.key ~= "last"
end

local wasLow            -- (the bags counted as nearly full at the last look)
local lastRun, settled, settledMode   -- what a finished pack could not move is no task until there is more of it

-- the items a pack left behind (no room, or not allowed in the bank): said again only when more wait
local function Settled(moves)
    local log, mode = ns.db.runLog, ns.LoadoutMode()
    local run = log and log[#log]
    if settledMode ~= mode then settled, settledMode = nil, mode end
    if run and run ~= lastRun and lastRun ~= nil and run.ok and not run.sort
        and not TOWN_PACK[run.key] then settled = moves end
    lastRun = run or false
    if settled and moves < settled then settled = moves end
    return settled ~= nil and moves <= settled
end

-- the warband bank's bags: your packs are made with your own bank, so what waits there is no missing item of yours
local function WarbandBags()
    local shape, bags = ns.db.bankTabs and ns.db.bankTabs.warband, {}
    for _, tab in ipairs(shape and shape.tabs or {}) do bags[tab.bag] = true end
    for _, rec in ipairs(ns.db.warband or {}) do bags[rec.bag] = true end
    return bags
end

-- whether you wait for a battleground, or are asked to enter one (as the game's own queue eye reads it)
local function Queued()
    if not GetBattlefieldStatus then return false end
    local ok, yes = pcall(function()
        for i = 1, GetMaxBattlefieldID and GetMaxBattlefieldID() or 3 do
            local status = GetBattlefieldStatus(i)
            if status == "queued" or status == "confirm" then return true end
        end
        return false
    end)
    return ok and yes
end
local wasQueued = false

local function State()
    local s = { free = FreeSlots(), sell = 0, sellAH = 0, bankAH = 0, bankSell = 0, bank = 0, sendCarried = 0,
        sellMoney = 0, sellAHMoney = 0, bankAHMoney = 0, bankSellMoney = 0, discard = 0, room = 0, send = {}, at = at,
        scanWanted = ns.ScanWanted and ns.ScanWanted(), here = Here(), packedFor = ns.PackedFor and ns.PackedFor(),
        asks = ns.GameAsks(), library = ns.LibraryHere and ns.LibraryHere() }
    s.town = ns.db.town and ns.db.town[ns.CharKey()]
    s.warband = { vendor = 0, auction = 0, mail = 0 }
    s.autoSell = ns.AutoSell()
    s.light = ns.Enchanted()
    s.loadout = ns.LoadoutLabel()
    s.packReady = s.light or not (ns.PackNeedsList and ns.PackNeedsList(ns.LoadoutMode()))
    s.missing, s.sellAsk, s.sellAskMoney = 0, 0, 0
    s.low = ns.WidgetLow(s.free, wasLow)
    wasLow = s.low
    local inside, kind = false, nil
    if IsInInstance then inside, kind = IsInInstance() end
    -- (owner, 2026-12-28: "not while in a battleground") a fight against players: nothing to throw away either
    s.pvp = inside and (kind == "pvp" or kind == "arena") or false
    s.instance = inside and (kind == "party" or kind == "raid") or s.pvp
    s.queued = not s.pvp and Queued()
    s.pvpReady = not (ns.PackNeedsList and ns.PackNeedsList("pvp"))
    local bank = ns.BankFree and ns.BankFree()
    s.bankFull = bank ~= nil and bank.total > 0 and bank.free == 0
    s.scanBusy = ns.ScanRunning() or (ns.ScanWait and ns.ScanWait() > 0) or false
    local last = ns.LastAuctionScan and ns.LastAuctionScan()
    s.scanAge = last and math.max(0, time() - last) or nil
    local carried = ns.CarriedBags()
    local mine = {}
    for _, b in ipairs(carried) do mine[b] = true end
    local entries, discard = ns.DecisionSnapshot()
    local ahItems, warband = {}, WarbandBags()
    for _, e in ipairs(entries) do
        if not mine[e.bag] then
            -- the remembered bank: what waits there for the auction house, and (0.1.397) for a vendor
            if e.place == "sell" and e.sellTo == "ah" and not discard[e.itemID] then
                s.bankAH = s.bankAH + 1
                if warband[e.bag] then s.warband.auction = s.warband.auction + 1 end
                s.bankAHMoney = s.bankAHMoney + Sale(e)
                local kind = ns.PriceKey(e.itemID, e.link)
                ahItems[kind] = (ahItems[kind] or 0) + (e.count or 1)
            elseif e.place == "sell" and not discard[e.itemID] then
                s.bankSell = s.bankSell + 1
                if warband[e.bag] then s.warband.vendor = s.warband.vendor + 1 end
                s.bankSellMoney = s.bankSellMoney + Sale(e)
            elseif e.place == "bags" and not warband[e.bag] then
                s.missing = s.missing + 1
            end
        else
            if discard[e.itemID] then
                s.discard = s.discard + 1
            elseif e.place == "sell" and e.sellTo == "ah" then
                s.sellAH = s.sellAH + 1
                s.sellAHMoney = s.sellAHMoney + Sale(e)
                local kind = ns.PriceKey(e.itemID, e.link)
                ahItems[kind] = (ahItems[kind] or 0) + (e.count or 1)
            elseif e.place == "sell" then
                s.sell = s.sell + 1
                s.sellMoney = s.sellMoney + Sale(e)
                if s.autoSell and not ns.VendorApproved(e.itemID) then
                    s.sellAsk = s.sellAsk + 1
                    s.sellAskMoney = s.sellAskMoney + Sale(e)
                end
            elseif e.place == "bank" then
                s.bank = s.bank + 1
            elseif e.place == "send" then
                s.sendCarried = s.sendCarried + 1   -- (a pack leaves these with you: no work for the bank)
            end
        end
    end
    -- (owner, 2026-12-21) what you carry runs short: the supplies your Carry lists ask for in slots. One you never carried is no
    -- news when it is out
    local short, have = ns.SupplyStatus(ns.Pockets(ns.CharKey()), ns.LoadoutMode(), entries, mine)
    local seen = Mine("supplySeen")
    for key, n in pairs(have or {}) do if n > 0 then seen[key] = true end end
    s.supplies = {}
    for _, r in ipairs(short or {}) do
        if r.level ~= "out" or seen[r.key] then table.insert(s.supplies, r) end
    end
    s.packSettled = Settled(s.bank + s.missing)
    -- how many the Clean Up window would let go of to make room. Not what players would buy: that is not useless
    if s.low and ns.FindRoom then
        local ok, room = pcall(ns.FindRoom)
        local useless = 0
        for _, r in ipairs(ok and room or {}) do if (r.tier or 1) < 3 then useless = useless + 1 end end
        s.room = math.min(useless, ns.RoomWanted(ns.db.wantFree or 10, s.free, s.discard))
    end
    if (s.sellAH + s.bankAH) > 0 and ns.AuctionMood then s.ahMood, s.ahSource = ns.AuctionMood(ahItems) end
    for _, p in ipairs(ns.MailPlan(entries, ns.db.chars or {})) do
        local carried = 0
        for _, e in ipairs(p.items) do
            if mine[e.bag] then carried = carried + 1 elseif warband[e.bag] then s.warband.mail = s.warband.mail + 1 end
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
local VALUE_GAP = 6   -- between a line's text and its amount

local widget, bankButton, lines = nil, nil, {}
local Tiles   -- (below)
-- (owner, 0.1.398) a drag that began on the open list or on one of its lines is not also a click: set
-- when it starts, cleared at every press
local listDragged = false

local function Width(fs)
    local unbounded = fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth()
    return tonumber(unbounded) or tonumber((fs:GetStringWidth())) or 0
end

-- a task's line: the bar's and the open list's. (owner, 0.1.398: "no tooltip on the open list, there
-- is the point, and nothing clickable but Throw away") no tooltip at all; a line of the open list
-- takes the mouse only when it has something to do of its own (ns.WidgetClickable) and lights up
-- under the pointer then; the others take none, so a click or a drag on them is the list's
-- (owner, 0.1.412) what a yellow line does when clicked: the existing action of its place, started by
-- the player; nothing is sold, deleted or put up for auction by it
local DOING = {
    -- (a town run: Selling itself, or what you sell and send without what you left out of it)
    packrun = function(t) if ns.BankOpen() and not (ns.PackBusy and ns.PackBusy()) then ns.Pack(t.pack, nil, t.leave) end end,
    packmail = function() if ns.BankOpen() and not (ns.PackBusy and ns.PackBusy()) then ns.Pack("mail") end end,
    -- (the loadout in use, as its option in Bank Buddy; Light: as its "Move to the bank" icon)
    pack = function()
        if not ns.BankOpen() or (ns.PackBusy and ns.PackBusy()) then return end
        if ns.Enchanted() then ns.Pack("pack") else ns.PackFor(ns.LoadoutMode()) end
    end,
    packpvp = function() if ns.BankOpen() then ns.PackFor("pvp") end end,
    vendorsell = function() ns.WidgetVendorSell() end,
    scan = function() ns.ScanAuctions() end,
}
function ns.WidgetDo(what, task)
    local f = DOING[what]
    if f then f(task) end
end

local function TaskButton(parent)
    local b = CreateFrame("Button", nil, parent)
    b:SetHeight(LINE_H)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b.dash = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.dash:SetPoint("TOPLEFT", 4, 0)   -- (level with the first line of a line that goes on)
    b.dash:SetHeight(LINE_H)
    b.dash:SetText("-")
    -- (owner, 0.1.361) the amount on the line's right, small, never wrapped
    b.value = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.value:SetPoint("TOPRIGHT", 0, 0)
    b.value:SetHeight(LINE_H)
    b.value:SetJustifyH("RIGHT")
    b.value:SetWordWrap(false)
    b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.text:SetPoint("LEFT", 14, 0)
    b.text:SetPoint("RIGHT", b, "RIGHT", 0, 0)
    b.text:SetJustifyH("LEFT")
    b.text:SetWordWrap(false)
    b:SetScript("OnEnter", function(self)
        if self.task then self.text:SetTextColor(1, 1, 1) end
    end)
    b:SetScript("OnLeave", function(self)
        if self.task then self.text:SetTextColor(Colour(TaskColour(self.task))) end
    end)
    b:SetScript("OnClick", function(self, mouse)
        local t = self.task
        if not t or listDragged then return end
        -- (owner, 0.1.332) Bag Buddy's requests: a click does it, right-click leaves it as it is
        if mouse == "RightButton" then
            if t.decline then t.decline() ns.RefreshWidget() end
            return
        end
        if t.act then
            t.act()
            ns.RefreshWidget()
        elseif t.doing then
            ns.WidgetDo(t.doing, t)
            ns.RefreshWidget()
        elseif t.open == "cleanup" then
            ns.ToggleCleanup()
        end
    end)
    return b
end

-- a task on a line: its colour, its amount (shown: the tasks shown with it). The amount is its two
-- largest coins: small on the bar, the list's size in the open list
local function SetValue(b, text)
    b.value:SetText(text)
    local w = b.money > 0 and math.ceil(Width(b.value)) + 1 or 1
    b.value:SetWidth(w)
    b.text:SetPoint("RIGHT", b, "RIGHT", -w - VALUE_GAP, 0)
end

local function SetTask(b, task, shown, small)
    b.task = task
    b.money = ns.WidgetMoney(task, not small)
    b.text:SetTextColor(Colour(TaskColour(task)))
    local coins = small and ns.WidgetSmallCoins or ns.WidgetCoins
    SetValue(b, coins(b.money))
end

local function Line(i)
    local b = lines[i]
    if b then return b end
    b = TaskButton(widget)
    b:EnableMouse(false)   -- (the bar opens the list; only a line that takes a click takes the mouse: RefreshWidget)
    lines[i] = b
    if widget.KeepBar then widget.KeepBar(b) end
    return b
end

-- (owner, 0.1.367: "a bar of my own, exactly where the bags were, replacing it completely") Bag
-- Buddy's bag bar, ours from end to end, standing where the game's bag bar stands (its bottom right
-- corner, wherever Edit Mode put it). From the right: Bag Buddy's bag, Bank Buddy's, your four bags
-- and the reagent bag under the to-do. While it stands the game's bag bar has a hidden
-- parent (nothing of it shows or takes a click), and during Edit Mode it comes back so it can be
-- moved. Each light is our own: a button is lit while its own window is open, nothing else.
-- Bag Buddy's bag opens the bags as the game's backpack does, through the game's secure click
-- (a SecureActionButton "click" on the hidden backpack button: an addon's own code must never open
-- the bags, or using an item from them is blocked); nothing of that button is read or changed.
local PAD = 2      -- (the game's bagPadding)
local SLOT = 45    -- (Camelot: the backpack and the bags)
local hider, bar, bagButton
local barSlots = {}
local editing, pendingBar = false, false

-- Bag Buddy's bag window: the game's combined bag (or its backpack alone) is on screen (0.1.370: not
-- while Bank Buddy shows your bags and the window waits out of sight, BankBuddy.lua)
local function OnScreen(f)
    if f.IsVisible then return f:IsVisible() and true or false end
    return f:IsShown() == true
end

function ns.BagWindowShown()
    local combined = _G.ContainerFrameCombinedBags
    if combined and OnScreen(combined) then return true end
    local first = _G.ContainerFrame1
    return first ~= nil and OnScreen(first) and first.GetID and first:GetID() == 0 or false
end

-- (owner, 2026-12-25: B is your bags, Shift-B your bank, and closing leaves all shut) Bank Buddy's bag, with your
-- bags open, also closes them: the same secure click on the game's hidden backpack as Bag Buddy's bag (our code
-- never closes the bags; set only out of combat). With Developer Options' open together they open and close as one
-- instead. A fight clears the click as it starts (fighting): its click could close bags you opened in the fight
local function TogetherClick(fighting)
    if not bankButton or (InCombatLockdown and InCombatLockdown()) then return end
    local bags = ns.BagWindowShown()
    local bank = ns.BankBuddyShown and ns.BankBuddyShown() or false
    local linked = false
    if not fighting then
        if ns.OpenTogether and ns.OpenTogether() then
            linked = bags == bank
        else
            linked = ns.BagsOpen ~= nil and ns.BagsOpen() or false
        end
    end
    local kind = linked and "click" or nil
    if bankButton:GetAttribute("type") ~= kind then
        bankButton:SetAttribute("type", kind)
        bankButton:SetAttribute("clickbutton", linked and _G.MainMenuBarBackpackButton or nil)
    end
end

-- (Developer Options, owner 0.1.388) with both open, Bank Buddy's close button closes the bags too:
-- a secure button over it does the game's own click on the hidden backpack (our code never closes
-- the bags), then Bank Buddy closes. It sits on the window, which would lock that window in a fight:
-- only out of combat, taken off as a fight starts (there the close button closes Bank Buddy alone)
local closer
local function CloseBoth(fighting)
    if InCombatLockdown and InCombatLockdown() then return end
    local bags
    if ns.OpenTogether and ns.OpenTogether() then bags = ns.BagWindowShown() else bags = ns.BagsOpen and ns.BagsOpen() end
    local target = not fighting and bags
        and ns.BankBuddyShown and ns.BankBuddyShown() and ns.BankBuddyCloseButton and ns.BankBuddyCloseButton() or nil
    if not closer then
        if not target then return end
        closer = CreateFrame("Button", "BagBuddyCloseBoth", UIParent, "SecureActionButtonTemplate")
        closer:RegisterForClicks("LeftButtonUp", "LeftButtonDown")
        closer:SetAttribute("useOnKeyDown", false)
        closer:SetAttribute("type", "click")
        closer:SetAttribute("clickbutton", _G.MainMenuBarBackpackButton)
        closer:SetScript("PostClick", function(_, _, down)
            if not down and ns.CloseBankBuddy then ns.CloseBankBuddy() end
        end)
        -- the close button under it lights and presses as usual
        closer:SetScript("OnEnter", function(self) if self.target then self.target:LockHighlight() end end)
        closer:SetScript("OnLeave", function(self)
            if not self.target then return end
            self.target:UnlockHighlight()
            self.target:SetButtonState("NORMAL")
        end)
        closer:SetScript("OnMouseDown", function(self) if self.target then self.target:SetButtonState("PUSHED") end end)
        closer:SetScript("OnMouseUp", function(self) if self.target then self.target:SetButtonState("NORMAL") end end)
        closer:Hide()
    end
    if closer.target == target then return end
    if closer.target then
        closer.target:UnlockHighlight()
        closer.target:SetButtonState("NORMAL")
    end
    closer.target = target
    closer:Hide()
    closer:ClearAllPoints()
    closer:SetParent(target or UIParent)
    if target then
        closer:SetAllPoints(target)
        closer:SetFrameLevel(target:GetFrameLevel() + 2)
        closer:Show()
    end
end

local function Lights()
    if bagButton then bagButton.lit:SetShown(ns.BagWindowShown()) end
    if bankButton then bankButton.lit:SetShown(ns.BankBuddyShown and ns.BankBuddyShown() or false) end
    TogetherClick()
    CloseBoth()
end
ns.RefreshBankButton = Lights

-- the two launchers' pictures: the pair you picked, else ours (a close-up that fills the slot)
function ns.RefreshBarIcons()
    if bagButton then bagButton.icon:SetTexture(ns.UI.BuddyIcon("bag", "bar")) end
    if bankButton then bankButton.icon:SetTexture(ns.UI.BuddyIcon("bank", "bar")) end
end

ns.On("icons", function() ns.RefreshBarIcons() end)

local function Tip(self, title, key, line)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText(title .. (key and (" |cffffd100(" .. key .. ")|r") or ""))
    if line then GameTooltip:AddLine(line, 1, 1, 1, true) end
    GameTooltip:Show()
end

-- the free slots on Bag Buddy's bag, as on the bag window's icon (Settings > Your bags > Free slots;
-- owner, 2026-12-25: not the game's own option, and not in the tooltip)
local function FreeCount()
    if not bagButton then return end
    local shown = ns.db.showBagFree ~= false
    local free, total = ns.FreeSlots()
    bagButton.free:Set(shown and free or nil, total, true)
    -- (owner, 2026-12-25: the bank's too) your own bank's empty slots, as they are or as last seen; none when never seen
    if not bankButton then return end
    local info = shown and ns.BankFree and ns.BankFree()
    bankButton.free:Set(info and info.free or nil, info and info.total, info and info.live)
end

local function BagBuddyButton()
    local b = CreateFrame("Button", "BagBuddyBagButton", UIParent, "SecureActionButtonTemplate")
    b:SetSize(SLOT, SLOT)
    b:RegisterForClicks("AnyUp", "AnyDown")
    b:SetAttribute("useOnKeyDown", false)
    b:SetAttribute("type", "click")
    b:SetAttribute("clickbutton", _G.MainMenuBarBackpackButton)
    ns.UI.BarSlotArt(b, SLOT, SLOT, ns.UI.BAR_SLOT)
    b.free = ns.UI.FreeCount(b, b)
    b:SetScript("OnReceiveDrag", function() if CursorHasItem() and PutItemInBackpack then PutItemInBackpack() end end)
    b:SetScript("OnEnter", function(self)
        Tip(self, "Bag Buddy", ns.BagBuddyKey and ns.BagBuddyKey() or nil)
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
end

-- a secure button (Developer Options: its click may open or close the bags too, TogetherClick); Bank
-- Buddy itself opens or closes after the click, from what was open before it (the bags opening would
-- open it as well, ns.FollowBags). Like Bag Buddy's, not in our bar: a protected child would lock the bar
-- in combat
local function BankBuddyButton()
    local b = CreateFrame("Button", "BagBuddyBankButton", UIParent, "SecureActionButtonTemplate")
    b:SetSize(SLOT, SLOT)
    b:RegisterForClicks("LeftButtonUp", "LeftButtonDown")
    b:SetAttribute("useOnKeyDown", false)
    ns.UI.BarSlotArt(b, SLOT, SLOT, ns.UI.BAR_SLOT)
    b.free = ns.UI.FreeCount(b, b)
    b:SetScript("PreClick", function(self, _, down)
        if not down then
            self.wasShown = ns.BankBuddyShown and ns.BankBuddyShown() or false
            TogetherClick()   -- (bags waiting out of sight at the bank tell no one they were opened or closed)
        end
    end)
    b:SetScript("PostClick", function(self, _, down)
        if down or not ns.ToggleBankBuddy then return end
        local now = ns.BankBuddyShown and ns.BankBuddyShown() or false
        if now == self.wasShown then ns.ToggleBankBuddy() end
    end)
    b:SetScript("OnEnter", function(self)
        Tip(self, "Bank Buddy", ns.BankBuddyKey and ns.BankBuddyKey() or nil,
            ns.BankOpen() and "Your bank is open." or "View your last saved bank and edit your lists.")
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
end

-- the game's bag bar away (or back during Edit Mode). Its own layout keeps running; only its parent
local function GameBar(away)
    local game = _G.BagsBar
    if not game or (InCombatLockdown and InCombatLockdown()) then return end
    if not hider then
        hider = CreateFrame("Frame", nil, UIParent)
        hider:Hide()
    end
    if away and game:GetParent() ~= hider then
        game:SetParent(hider)
    elseif not away and game:GetParent() == hider then
        game:SetParent(UIParent)
    end
end

-- a divider between two buttons, as the game's bar draws them
local function Divider(button)
    local ok, d = pcall(CreateFrame, "Frame", nil, bar, "HorizontalDividerTemplate")
    if not ok or not d then return end
    d:SetPoint("TOP", button, "TOP", 0, 0)
    d:SetPoint("BOTTOM", button, "BOTTOM", 0, 0)
    d:SetPoint("LEFT", button, "RIGHT", -5, 0)
    button.divider = d
end

-- Forever's last micro button is the question mark. Our chest is wider than the keyring
-- it replaces. Leave room for the widest border (the open list's 8) and a small gap.
local function RoomBesideMenu()
    local menu = _G.MainMenuMicroButton or _G.MicroMenu
    if not menu or not menu:IsVisible() then return end
    local right, bottom, top = menu:GetRight(), menu:GetBottom(), menu:GetTop()
    local left, low, high = bankButton:GetLeft(), bankButton:GetBottom(), bankButton:GetTop()
    if not (right and bottom and top and left and low and high) then return end
    local scale = menu:GetEffectiveScale() / bankButton:GetEffectiveScale()
    if top * scale <= low or bottom * scale >= high then return end
    local room = math.floor(left - PAD - right * scale - 8 - PAD)
    if room > (#barSlots - 1) * PAD then return room end
end

local function FitBar()
    local count = #barSlots
    local room = count > 0 and RoomBesideMenu() or nil
    bar.widgetRoom = room
    local width = room and math.min(SLOT, (room - (count - 1) * PAD) / count) or SLOT
    if bar.slotWidth == width then return end
    bar.slotWidth = width
    for _, slot in ipairs(barSlots) do slot:SetWidth(width) end
    bar:SetSize(2 * SLOT + PAD + count * (width + PAD), SLOT)
end

local function BuildBar()
    if bar or not _G.BagsBar then return end
    if InCombatLockdown and InCombatLockdown() then pendingBar = true return end
    local game = _G.BagsBar
    bagButton = BagBuddyButton()
    bagButton:SetFrameStrata(game:GetFrameStrata() or "MEDIUM")
    bagButton:SetFrameLevel((tonumber((game:GetFrameLevel())) or 52) + 2)
    bagButton:SetPoint("BOTTOMRIGHT", game, "BOTTOMRIGHT", 0, 0)
    bar = CreateFrame("Frame", "BagBuddyBagBar", UIParent)
    bar:SetFrameStrata(game:GetFrameStrata() or "MEDIUM")
    bar:SetFrameLevel(tonumber((game:GetFrameLevel())) or 52)
    local art = bar:CreateTexture(nil, "BACKGROUND", nil, -3)
    art:SetPoint("TOPLEFT", -6, 6)
    art:SetPoint("BOTTOMRIGHT", 5, -5)
    if not ns.SetAtlas(art, "UI-HUD-ActionBar-Frame") then art:Hide() end
    bankButton = BankBuddyButton()
    bankButton:SetFrameStrata(bagButton:GetFrameStrata() or "MEDIUM")
    bankButton:SetFrameLevel(tonumber((bagButton:GetFrameLevel())) or 54)
    bankButton:SetPoint("RIGHT", bagButton, "LEFT", -PAD, 0)
    Divider(bankButton)
    local left = bankButton
    local bags = {}
    for bag = 1, (NUM_BAG_SLOTS or 4) do table.insert(bags, { bag = bag }) end
    local reagent = (Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag) or 5
    local hasReagent, reagentSlot = false, nil
    if C_Container.ContainerIDToInventoryID then
        hasReagent, reagentSlot = pcall(C_Container.ContainerIDToInventoryID, reagent)
    end
    if hasReagent and reagentSlot then table.insert(bags, { bag = reagent, style = "reagent" }) end
    for _, b in ipairs(bags) do
        local slot = ns.UI.BagSlot(bar, ns.LightBag, b.style or true)
        slot:SetPoint("RIGHT", left, "LEFT", -PAD, 0)
        slot:SetBag(b.bag)
        Divider(slot)
        table.insert(barSlots, slot)
        left = slot
    end
    bar:SetPoint("BOTTOMRIGHT", bagButton, "BOTTOMRIGHT", 0, 0)
    bar.left = left
    FitBar()
    GameBar(true)
    ns.RefreshBarIcons()
    FreeCount()
    Lights()
    for _, name in ipairs({ "ContainerFrameCombinedBags", "ContainerFrame1" }) do
        local f = _G[name]
        if f and f.HookScript then
            f:HookScript("OnShow", Lights)
            f:HookScript("OnHide", Lights)
        end
    end
    -- the game puts its bar back under the world map when that fills the screen, and back again
    -- (in combat it waits for the end of the fight: PLAYER_REGEN_ENABLED)
    for _, name in ipairs({ "ContainerFrame_SetFullScreenFrame", "ContainerFrame_ClearFullScreenFrame" }) do
        if type(_G[name]) == "function" then
            hooksecurefunc(name, function() if not editing then GameBar(true) end end)
        end
    end
    -- Edit Mode moves the game's bar (ours stands on its corner): the game's back while it is open
    local function Editing(on)
        if InCombatLockdown and InCombatLockdown() then return end
        editing = on
        GameBar(not on)
        bar:SetShown(not on)
        bagButton:SetShown(not on)
        bankButton:SetShown(not on)
        if ns.RefreshWidget then ns.RefreshWidget() end
    end
    if EventRegistry and EventRegistry.RegisterCallback then
        EventRegistry:RegisterCallback("EditMode.Enter", function() Editing(true) end, bar)
        EventRegistry:RegisterCallback("EditMode.Exit", function() Editing(false) end, bar)
    end
end

local function RefreshBar()
    if not bar then return end
    FitBar()
    for _, slot in ipairs(barSlots) do slot:SetBag(slot.bag) end
    FreeCount()
    Lights()
end

-- (owner, MVP list: "it does not cover the other bags") the to-do lies over the bar's bag slots,
-- your four bags and the reagent bag, and covers them; Bag Buddy's and Bank Buddy's bags stay beside
-- it (owner, 0.1.383: the keyring is on the bag windows' bag slot rows, not here). The bar's own frame
-- goes round it (no frame of its own here), the divider at its right end stays above it. A bag
-- dropped on it goes to the slot under it
local function Anchor(height)
    widget:ClearAllPoints()
    local first, last = barSlots[1], barSlots[#barSlots]
    if bar and first then
        widget:SetPoint("TOPLEFT", last, "TOPLEFT", 0, 0)
        widget:SetPoint("BOTTOMRIGHT", first, "BOTTOMRIGHT", 0, 0)
        widget.border:Hide()
        local level = (tonumber((widget:GetFrameLevel())) or 0) + 1
        if first.divider and first.divider.SetFrameLevel then first.divider:SetFrameLevel(level) end
    else
        widget:SetSize(WIDTH, height)
        widget:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", -60, 12)
        widget.border:Show()
    end
end

-- the bag slot under the mouse (the to-do covers them)
local function SlotUnderMouse()
    for _, slot in ipairs(barSlots) do
        if slot.IsMouseOver and slot:IsMouseOver() then return slot end
    end
end

-- (owner, 0.1.318: not the slots behind a black veil) our own background, a soft stone in the empty
-- action slot's colours (widget-back.tga, made by tools/make-widget-back.py), tiled at its own size
local BACK = "Interface\\AddOns\\BagBuddy\\widget-back.tga"
local BACK_W, BACK_H = 256, 64
local function TileOn(f)
    local w, h = tonumber((f:GetWidth())) or 0, tonumber((f:GetHeight())) or 0
    if w <= 0 or h <= 0 or not f.back then return end
    f.back:SetTexCoord(0, w / BACK_W, 0, h / BACK_H)
end
Tiles = function() TileOn(widget) end

-- the bar's look: the micro menu's own frame (Camelot MainMenuBarMicroMenu.xml) 8 px outside, an
-- opaque floor in the stone's colour (nothing behind shows through), the stone on it
local function Dress(f)
    local border = f:CreateTexture(nil, "ARTWORK", nil, -8)
    border:SetPoint("TOPLEFT", -8, 8)
    border:SetPoint("BOTTOMRIGHT", 8, -8)
    if not ns.SetAtlas(border, "UI-HUD-ActionBar-Frame") then border:SetAlpha(0) end
    f.border = border
    local floor = f:CreateTexture(nil, "BACKGROUND", nil, -4)
    floor:SetAllPoints()
    floor:SetColorTexture(40 / 255, 33 / 255, 23 / 255, 1)
    local back = f:CreateTexture(nil, "BACKGROUND", nil, -3)
    back:SetAllPoints()
    back:SetTexture(BACK, "REPEAT", "REPEAT")
    f.back = back
end

local ALL_SET = { key = "done", colour = "grey", text = "All set: nothing to do",
    tip = "Your bags are in order. Bag Buddy says here when they need something." }

-- (owner, 0.1.361: "terribly unclear and buggy") the whole list over the bar, not above it: every
-- task once, one line each with its amount on the right, its steps under it, as wide as the longest
-- line, kept on the screen; above the action bars, so none of their key labels shows through.
-- (owner, 0.1.361: the "+N" corner took the amounts' room) no handle: the mouse on the bar opens it,
-- growing up from the bar in a short animation, and shrinking back when the mouse leaves
local PAD, STEP_INDENT = 6, 26
-- (owner, 0.1.393: half as fast again as 0.1.392's 0.3, which was half as fast as 0.1.391's 0.15)
-- seconds from the bar's size to the whole list, or back
local ANIM = 0.5   -- (owner, 0.1.412: a little faster; was 0.6)
-- (owner, 0.1.391: "very instant and jumps") the list waits for the pointer to rest on the bar before
-- it grows, and for it to be gone a while before it shrinks, so passing over the bar changes nothing
-- (owner, 0.1.393: a slower movement, half the wait before it starts: 0.35 and 0.6 s before).
-- (owner, 0.1.392) a pointer that leaves while it is still growing turns it round after TURN_DELAY
local OPEN_DELAY, LEAVE_DELAY, TURN_DELAY = 0.175, 0.3, 0.05
-- (owner, 0.1.412) a yellow line on the bar can be clicked: the pointer must rest longer on the bar
-- before the list grows over it, so there is time to click.
-- (owner, 0.1.419: "no chance to click the line at the bottom ... wait longer") 0.7 was too short, and
-- it was given only to a line that does something here (doing): Throw away, yellow too and clickable,
-- had the 0.175 s and no mouse on the bar at all. Now any line on the bar that takes a click (the first
-- SHOWN tasks are the bar's lines) gets the long wait, and 1.2 s
local ACTION_DELAY = 1.2
local treeOpen
-- how open the list is: 0 = the bar's size, 1 = all of it. It moves at one speed either way along one
-- curve, so a leave (or a return) halfway turns it round from where it is, at the speed it had
local openness = 0
local fullW, fullH = 0, 0   -- the size when open, as shown now
local wantW, wantH = 0, 0   -- and as the tasks want it now (the shown one glides to it)
-- (owner, 0.1.398) a list you have moved stands where you left it, away from the bar, and there it
-- comes and goes by fading: growing and shrinking out of a bar that is somewhere else looks wrong.
-- away: it is anchored at its own place; shade: its opacity now, shadeTo: where that is going,
-- shadeTime: seconds from none to all; afterFade: what comes next once it has faded out (a list that
-- was over the bar and is on its way to its place)
local FADE, FADE_OUT = 0.25, 0.12
local away = false
local shade, shadeTo, shadeTime = 1, 1, FADE
local afterFade

-- (owner, 2026-12-29: "state like a quest log") the marks of a town run's steps, as Bank Buddy's while it packs: done (green check),
-- to do (an empty box, a click on it leaves the step out), left out (the box faint, a click takes it back). A bank step has no
-- box, there is nothing to leave out: a dash. Only the box takes the mouse; the rest of the line is the list's
local MARK_ICON = { done = "Interface\\RaidFrame\\ReadyCheck-Ready", todo = "Interface\\Buttons\\UI-CheckBox-Up", out = "Interface\\Buttons\\UI-CheckBox-Up" }
local MARK_SIZE = 16
local STEP_TEXT = { done = { 0.5, 0.5, 0.5 }, todo = { 0.8, 0.8, 0.8 }, out = { 0.4, 0.4, 0.4 }, now = { 1, 0.82, 0 } }

local function MarkButton(content)
    local b = CreateFrame("Button", nil, content)
    b:SetSize(MARK_SIZE, MARK_SIZE)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    b.dash = b:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    b.dash:SetPoint("CENTER", 0, 0)
    b.dash:SetText("-")
    b:SetHighlightTexture("Interface\\Buttons\\UI-CheckBox-Highlight", "ADD")
    if widget.tree.Keep then widget.tree.Keep(b) end
    b:SetScript("OnClick", function(self)
        if self.mark and self.mark.pick and not listDragged then ns.TownPick(self.mark.pick, self.mark.state ~= "out") end
    end)
    return b
end

local function SetMark(b, mark)
    b.mark = mark
    local boxed = mark.state == "done" or mark.pick ~= nil
    b.icon:SetShown(boxed)
    b.dash:SetShown(not boxed)
    b.icon:SetTexture(MARK_ICON[mark.state])
    b.icon:SetAlpha(mark.state == "out" and 0.35 or mark.state == "todo" and 0.7 or 1)
    b:EnableMouse(mark.pick ~= nil and mark.state ~= "done")
end

-- lays the open list out for its tasks; returns the size it wants. (owner, 0.1.400: "no scroll arrows, the
-- window grows when there are many items") it never scrolls and never hides a line: the height is all
-- the lines, whatever the screen
local function RefreshTree(tasks)
    local tree = widget.tree
    local content = tree.content
    local scale = (tonumber((widget:GetEffectiveScale())) or 1) / (tonumber((UIParent:GetEffectiveScale())) or 1)
    local right = tonumber((widget:GetRight())) or ((tonumber((UIParent:GetWidth())) or 1024) / scale)
    local barW = tonumber((widget:GetWidth())) or WIDTH
    local barH = tonumber((widget:GetHeight())) or LINE_H
    local rows, steps, stepValues, marks = tree.rows, tree.steps, tree.stepValues, tree.marks
    local room = math.max(100, right - 16)
    if bar and bar.widgetRoom then room = math.min(room, bar.widgetRoom) end
    -- the widest a line may be: the list's own padding and border come off the room
    local lineMax = room - PAD - 4 - 4
    local widest = 0
    for i, task in ipairs(tasks) do
        local b = rows[i]
        if not b then
            b = TaskButton(content)
            if tree.Keep then tree.Keep(b) end
            rows[i] = b
        end
        SetTask(b, task, tasks, false)
        b:EnableMouse(ns.WidgetClickable(task))
        -- (owner, 0.1.401: "the text must fit") the whole line beside its amount, else without its price note
        local function Measure(text)
            b.text:SetText(text)
            return Width(b.text)
        end
        local function Text()
            return ns.WidgetListText(task, lineMax - 14 - VALUE_GAP - (b.money > 0 and Width(b.value) or 0), Measure)
        end
        if b.money > 0 then
            -- (owner, 0.1.419: "the copper would fit too") all its coins when the line keeps its text and fits
            local short = Text()
            SetValue(b, ns.WidgetAmount(b.money, false, function(all)
                SetValue(b, all)
                local text = Text()
                return text == short and 14 + Measure(text) + VALUE_GAP + Width(b.value) <= lineMax
            end))
        end
        local amountW = b.money > 0 and Width(b.value) or 0
        local text, count, wide = ns.WidgetWrap(Text(), lineMax - 14 - VALUE_GAP - amountW - 1, Measure)
        b.text:SetWordWrap(true)
        b.text:SetText(text)
        b.tall = count
        b:SetHeight(count * LINE_H)
        widest = math.max(widest, 15 + wide + VALUE_GAP + amountW)
    end
    for i = #tasks + 1, #rows do rows[i]:Hide() end
    local n = 0
    for _, task in ipairs(tasks) do
        for k, step in ipairs(ns.WidgetSteps(task)) do
            n = n + 1
            local fs = steps[n]
            if not fs then
                fs = content:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
                fs:SetJustifyH("LEFT")
                fs:SetWordWrap(false)
                fs:SetHeight(LINE_H)
                steps[n] = fs
                local value = content:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                value:SetJustifyH("RIGHT")
                value:SetWordWrap(false)
                value:SetHeight(LINE_H)
                stepValues[n] = value
            end
            local mark = task.marks and task.marks[k]
            local words = mark and step or (k .. ". " .. step)   -- (a mark in place of the number)
            local colour = mark and STEP_TEXT[mark.now and "now" or mark.state] or { 0.5, 0.5, 0.5 }
            fs:SetTextColor(colour[1], colour[2], colour[3])
            fs:SetText(words)
            -- (owner, 0.1.361) a run's money on the step that sells; (0.1.419: "the copper would fit too") all
            -- its coins when the step and the amount fit the list's room
            local copper = task.stepMoney and task.stepMoney[k] or 0
            local value = stepValues[n]
            value:SetText(ns.WidgetAmount(copper, false, function(all)
                value:SetText(all)
                return STEP_INDENT + Width(fs) + VALUE_GAP + Width(value) <= lineMax
            end))
            value.copper = copper
            local text, count, wide = ns.WidgetWrap(words, lineMax - STEP_INDENT - 1
                - (copper > 0 and VALUE_GAP + Width(value) + 1 or 0), function(t) fs:SetText(t) return Width(fs) end)
            fs:SetText(text)
            fs:SetWordWrap(true)
            fs:SetHeight(count * LINE_H)
            fs.tall = count
            widest = math.max(widest, STEP_INDENT + 1 + wide + (copper > 0 and VALUE_GAP + Width(value) or 0))
        end
    end
    for i = n + 1, #steps do steps[i]:Hide() stepValues[i]:Hide() end
    local width = math.min(room, math.max(barW, math.ceil(widest) + PAD + 4 + 4))
    local inner = width - 4 - PAD
    local y, s, m = 0, 0, 0
    for i, task in ipairs(tasks) do
        local b = rows[i]
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
        b:SetWidth(inner)
        b:Show()
        y = y + b.tall * LINE_H
        for k in ipairs(ns.WidgetSteps(task)) do
            s = s + 1
            if task.marks then
                m = m + 1
                local b = marks[m] or MarkButton(content)
                marks[m] = b
                SetMark(b, task.marks[k])
                b:ClearAllPoints()
                b:SetPoint("TOPLEFT", content, "TOPLEFT", STEP_INDENT - MARK_SIZE - 3, -y)
                b:Show()
            end
            local fs, value = steps[s], stepValues[s]
            local valueW = value.copper > 0 and math.ceil(Width(value)) + 1 or 0
            value:ClearAllPoints()
            value:SetPoint("TOPRIGHT", content, "TOPLEFT", inner, -y)
            value:SetWidth(math.max(1, valueW))
            value:SetShown(valueW > 0)
            fs:ClearAllPoints()
            fs:SetPoint("TOPLEFT", content, "TOPLEFT", STEP_INDENT, -y)
            fs:SetWidth(math.max(1, inner - STEP_INDENT - (valueW > 0 and valueW + VALUE_GAP or 0)))
            fs:Show()
            y = y + fs.tall * LINE_H
        end
    end
    for i = m + 1, #marks do marks[i]:Hide() end
    -- the lines' own size; the list is as tall as they are, never shorter than the bar
    content:SetSize(inner, math.max(1, y))
    local height = math.max(barH, y + 2 * PAD)
    return width, height
end

-- (eases in and out; the same curve both ways)
local function Ease(p) return p * p * (3 - 2 * p) end

local function Place(tree)
    local barW = tonumber((widget:GetWidth())) or fullW
    local barH = tonumber((widget:GetHeight())) or fullH
    local k = Ease(openness)
    tree:SetSize(barW + (fullW - barW) * k, barH + (fullH - barH) * k)
    tree:SetAlpha(shade)
    TileOn(tree)
end

-- a change of the open size (the tasks changed while it is open) glides there, no jump
local function Glide(v, want, dt)
    local d = want - v
    if math.abs(d) < 0.5 then return want end
    return v + d * math.min(1, dt / (ANIM / 3))
end

-- nothing of a fade is left once the list is hidden
local function ResetFade(tree)
    away, shade, shadeTo, shadeTime, afterFade = false, 1, 1, FADE, nil
    tree:SetAlpha(1)
end

-- a list that has faded out is gone: all at rest, then what was to come next
local function Gone(tree)
    local after = afterFade
    tree:SetScript("OnUpdate", nil)
    ResetFade(tree)
    openness, treeOpen = 0, false
    tree:Hide()
    if after then after() end
end

local function StepTree(tree, elapsed)
    local dt = tonumber(elapsed) or ANIM
    if shade < shadeTo then
        shade = math.min(shadeTo, shade + dt / shadeTime)
    elseif shade > shadeTo then
        shade = math.max(shadeTo, shade - dt / shadeTime)
    end
    if shadeTo == 0 and shade == 0 then Gone(tree) return end
    -- one that stands at its own place is whole at once, only its opacity moves
    if away then openness = 1 end
    local target = (treeOpen or away) and 1 or 0
    if openness < target then
        openness = math.min(1, openness + dt / ANIM)
    elseif openness > target then
        openness = math.max(0, openness - dt / ANIM)
    end
    if treeOpen then fullW, fullH = Glide(fullW, wantW, dt), Glide(fullH, wantH, dt) end
    Place(tree)
    if openness ~= target or shade ~= shadeTo or (treeOpen and (fullW ~= wantW or fullH ~= wantH)) then return end
    tree:SetScript("OnUpdate", nil)
    if not treeOpen then tree:Hide() end
end

-- moves toward open or shut from where it is now: a later hover or leave takes over from there,
-- nothing stale; at rest and open at its size it has nothing to do
local function RunTree()
    local tree = widget.tree
    if treeOpen and openness == 1 and fullW == wantW and fullH == wantH and shade == shadeTo
        and tree:IsShown() == true then return end
    tree:Show()
    tree:SetScript("OnUpdate", StepTree)
    StepTree(tree, 0)
end

-- the open list for the tasks now, grown to its size
local function GrowTree()
    wantW, wantH = RefreshTree(widget.tasks or { ALL_SET })
    if widget.tree:IsShown() ~= true then openness = 0 end
    if openness == 0 then fullW, fullH = wantW, wantH end
    RunTree()
end

local function ShrinkTree()
    treeOpen = false
    if widget.tree:IsShown() ~= true then openness = 0 return end
    RunTree()
end

function ns.RefreshWidget()
    if not widget then return end
    BuildBar()
    RefreshBar()
    widget:SetShown(not editing)   -- (owner, 2026-12-25: always there while Bag Buddy runs your bags: no setting)
    local state = State()
    KeepTown(state)
    local tasks = ns.WidgetTasks(state)
    -- (owner, 2026-12-21: "no text unless it is about me right now") nothing to say: no bar, the bag slots show
    -- the bar stays (the mouse on it still opens the list, which then says all is well) but writes nothing on itself
    local quiet = #tasks == 0
    local all = quiet and { ALL_SET } or tasks
    -- (owner, 0.1.312) the bar keeps its height: the two most urgent; the mouse on it shows them all
    local shown = quiet and 0 or math.min(#tasks, SHOWN)
    Anchor(shown * LINE_H + 12)
    Tiles()
    -- (owner, 2026-12-22) from the top: one line stands where the first of two does, not in the middle
    local top = math.max(4, math.floor(((tonumber((widget:GetHeight())) or 0) - SHOWN * LINE_H) / 2))
    local inBar, drawn = {}, {}
    for i = 1, shown do inBar[i] = tasks[i] end
    for i = 1, shown do
        local t = tasks[i]
        local b = Line(i)
        SetTask(b, t, inBar, true)
        -- (owner, 0.1.419: "no chance to click the line at the bottom": Throw away is yellow and a click on
        -- it was the open list's only) every line with something to do takes the mouse on the bar too
        b:EnableMouse(ns.WidgetClickable(t))
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", widget, "TOPLEFT", 4, -top - (i - 1) * LINE_H)
        b:SetPoint("RIGHT", widget, "RIGHT", -6, 0)
        local function Measure(text)
            b.text:SetText(text)
            return Width(b.text)
        end
        local function Room()
            return math.max(0, (tonumber((widget:GetWidth())) or WIDTH) - 4 - 6 - 14
                - (b.money > 0 and (math.ceil(Width(b.value)) + 1 + VALUE_GAP) or 0) - 1)   -- (1: never on the edge)
        end
        if b.money > 0 then
            -- (owner, 0.1.419: "the copper would fit too") all its coins when the line says as much with them
            local short = ns.WidgetFit(t, Room(), Measure)
            SetValue(b, ns.WidgetAmount(b.money, true, function(all)
                SetValue(b, all)
                local text = ns.WidgetFit(t, Room(), Measure)
                return text == short and Measure(text) <= Room()
            end))
        end
        local text, word = ns.WidgetFit(t, Room(), Measure)
        drawn[i] = text
        if word and b.money > 0 then
            -- (the words before the amount: the open list has both)
            local kept = b.money
            b.money = 0
            local more, still = ns.WidgetFit(t, Room(), Measure)
            drawn[i] = false
            if still then
                b.money = kept   -- (no words gained: the amount stays)
            else
                text = more
                SetValue(b, "")
            end
        end
        b.text:SetText(text)
        b:Show()
    end
    for i = shown + 1, #lines do lines[i]:Hide() end
    widget.tasks = all
    widget.showsAll = ns.WidgetShowsAll(tasks, drawn)
    if treeOpen then GrowTree() elseif widget.OpenPinned then widget.OpenPinned() end
end

-- Settings > On your screen > Moved windows: the kept list back over the bar
-- (owner, 2026-12-19: a reset, by the Settings button or by dropping the list on the bar, also lets the list go: it closes
-- by itself, not kept any more)
function ns.ResetWidgetPosition()
    if widget and widget.ResetPlace then
        widget.ResetPlace()
    else
        ns.db.widgetPinned, ns.db.widgetPoint = false, nil
    end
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
    -- in the bag bar's strata, above its level
    local game = _G.BagsBar
    widget:SetFrameStrata(game and game.GetFrameStrata and game:GetFrameStrata() or "MEDIUM")
    widget:SetFrameLevel((game and tonumber((game:GetFrameLevel())) or 52) + 30)
    widget:Hide()
    Dress(widget)
    -- the open list: over the bar from its bottom right, in a strata above the action bars
    local tree = CreateFrame("Frame", nil, widget)
    tree:SetPoint("BOTTOMRIGHT", widget, "BOTTOMRIGHT", 0, 0)
    tree:SetSize(WIDTH, LINE_H)
    tree:SetFrameStrata("DIALOG")
    tree:SetClampedToScreen(true)
    tree:EnableMouse(true)
    tree.rows, tree.steps, tree.stepValues, tree.marks = {}, {}, {}, {}
    Dress(tree)
    -- (owner, 0.1.400: "no scroll arrows, the window grows when there are many items") the lines stand in
    -- a body that only clips them, as the list grows and shrinks: nothing in it scrolls, so it has no
    -- bar, no arrows and takes no mouse wheel. The lines start where the bar's do: 4 px in, PAD down
    local body = CreateFrame("Frame", nil, tree)
    body:SetPoint("TOPLEFT", tree, "TOPLEFT", 4, -PAD)
    body:SetPoint("BOTTOMRIGHT", tree, "BOTTOMRIGHT", -PAD, PAD)
    body:SetClipsChildren(true)
    local content = CreateFrame("Frame", nil, body)
    content:SetPoint("TOPLEFT", body, "TOPLEFT", 0, 0)
    content:SetSize(WIDTH - 2 * PAD, 1)
    tree.body, tree.content = body, content
    tree:Hide()
    widget.tree = tree
    local generation, leaveTimer, openTimer = 0, nil, nil
    local function CancelLeave()
        if leaveTimer then leaveTimer:Cancel(); leaveTimer = nil end
    end
    local function CancelOpen()
        if openTimer then openTimer:Cancel(); openTimer = nil end
    end
    -- (owner, 0.1.395, as the quest tracker) a click on the open list keeps it open and a drag moves it;
    -- a click again lets it go. Kept (db.widgetPinned) and where you left it (db.widgetPoint)
    -- (owner, 0.1.399: "the pin sits on the money, no pin icon on the window") a kept list shows no mark:
    -- it stays open and a click lets it go, that is all there is to see
    local function Pinned() return ns.db.widgetPinned == true end
    -- over the bar, or, for a kept list you have moved, where you left it (set when it opens: one that
    -- is being let go stays where it is until it has shrunk; owner, 0.1.398: until it has faded out)
    local function AnchorTree()
        local p = ns.db.widgetPoint
        tree:ClearAllPoints()
        away = Pinned() and p ~= nil
        if away then
            local k = (tonumber((UIParent:GetEffectiveScale())) or 1) / (tonumber((tree:GetEffectiveScale())) or 1)
            tree:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", p.x * k, p.y * k)
        else
            tree:SetPoint("BOTTOMRIGHT", widget, "BOTTOMRIGHT", 0, 0)
        end
    end
    local function SaveSpot()
        local scale = tonumber((tree:GetEffectiveScale())) or 1
        local parent = tonumber((UIParent:GetEffectiveScale())) or 1
        local left, top = tonumber((tree:GetLeft())), tonumber((tree:GetTop()))
        if not (left and top) then return end
        -- (UIParent's units, as the bag window's)
        ns.db.widgetPoint = { x = left * scale / parent, y = top * scale / parent }
        if tree.SetUserPlaced then pcall(tree.SetUserPlaced, tree, false) end
        AnchorTree()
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
    local LeaveTree, Clickable
    local function Stay() generation = generation + 1; CancelLeave() end
    local function OpenTree()
        Stay()
        if not treeOpen then
            treeOpen = true
            if tree:IsShown() ~= true then
                AnchorTree()
                -- (owner, 0.1.398) one that stands at its place comes up there by fading in
                if away then shade, shadeTo, shadeTime = 0, 1, FADE end
            end
        end
        GrowTree()
    end
    LeaveTree = function()
        Stay()
        local current = generation
        local function Check()
            leaveTimer = nil
            if current ~= generation or not treeOpen or Pinned() then return end
            if tree:IsMouseOver() then return end
            if Near(tree) then
                leaveTimer = C_Timer.NewTimer(0.1, Check)
            else
                ShrinkTree()
            end
        end
        -- (owner, 0.1.392) still growing: a leave turns it round at once, not after the long wait
        leaveTimer = C_Timer.NewTimer(treeOpen and openness < 1 and TURN_DELAY or LEAVE_DELAY, Check)
    end
    -- (owner, 0.1.398) keeping the list while a place of its own is remembered brings it up there: one
    -- over the bar fades out and comes up at its place; one that is at its place and is let go fades
    -- out where it is (the pointer is on it, so it does not wait for the pointer to leave)
    local function FadeOutAt(seconds, after)
        afterFade, shadeTo, shadeTime = after, 0, seconds
        RunTree()
    end
    local function SetPinned(on)
        ns.db.widgetPinned = on and true or false
        if on then
            CancelOpen()
            if away then
                -- at its place already, or on its way out and turned round
                afterFade, shadeTo, shadeTime, treeOpen = nil, 1, FADE, true
                RunTree()
            elseif ns.db.widgetPoint and tree:IsShown() == true then
                FadeOutAt(FADE_OUT, function() if Pinned() then OpenTree() end end)
            else
                OpenTree()
            end
        elseif away then
            treeOpen = false
            FadeOutAt(FADE, nil)
        else
            -- over the bar: it closes as soon as the pointer is off it (and one on its way to its place
            -- stays where it is)
            if afterFade then
                afterFade, shadeTo, shadeTime = nil, 1, FADE
                RunTree()
            end
            LeaveTree()
        end
    end
    -- the list's own area, its task lines too: a click keeps it or lets it go, a drag moves a kept one.
    -- A drag is not also a click. (A line that does something of its own keeps doing it, and its click
    -- is not the list's: TaskButton)
    local dragging = false
    -- (owner, 2026-12-19, W5) a kept list dragged onto the shut bar: the bar glows blue, and letting go there puts the list back
    -- over the bar (as Settings > On your screen > Moved windows does); letting go elsewhere keeps the new place
    local glow = widget:CreateTexture(nil, "OVERLAY")
    glow:SetPoint("TOPLEFT", widget, "TOPLEFT", -4, 4)
    glow:SetPoint("BOTTOMRIGHT", widget, "BOTTOMRIGHT", 4, -4)
    glow:SetBlendMode("ADD")
    glow:SetColorTexture(0.25, 0.55, 1, 0.35)
    glow:Hide()
    widget.resetGlow = glow
    local watch = CreateFrame("Frame")
    local function OverBar() return widget:IsMouseOver() == true end
    local function Watch(on)
        if on then
            watch:SetScript("OnUpdate", function()
                if OverBar() then glow:Show() else glow:Hide() end
            end)
        else
            watch:SetScript("OnUpdate", nil)
            glow:Hide()
        end
    end
    -- (the pointer does not open the list after a pack or a pick for Dungeons & Raids, bank or not)
    widget.QuietPick = function()
        local packed, last = ns.PackedFor and ns.PackedFor(), ns.PackedLast and ns.PackedLast()
        return packed == "raid" or last == "raid" or packed == "pvp" or last == "pvp"
    end
    -- (owner, 2026-12-19: "it must not vanish at once, my pointer is right there: show it, and close it when I take the pointer away")
    -- the place forgotten and the list let go, but a list that is showing stays showing, over the bar, until the pointer is off it
    widget.ResetPlace = function()
        ns.db.widgetPinned, ns.db.widgetPoint = false, nil
        if treeOpen or tree:IsShown() == true then
            afterFade, shade, shadeTo, shadeTime = nil, 1, 1, FADE
            AnchorTree()
            treeOpen = true
            Stay()
            GrowTree()
            LeaveTree()
        end
    end
    widget.dragWatch = watch
    Clickable = function(f, line)
        f:RegisterForDrag("LeftButton")
        f:SetScript("OnMouseDown", function() listDragged = false end)
        if not line then
            f:SetScript("OnMouseUp", function(_, button)
                if button == "LeftButton" and not listDragged then SetPinned(not Pinned()) end
            end)
        end
        f:SetScript("OnDragStart", function()
            if not Pinned() then return end
            listDragged, dragging = true, true
            tree:SetMovable(true)
            tree:StartMoving()
            Watch(true)
        end)
        f:SetScript("OnDragStop", function()
            if not dragging then return end
            dragging = false
            tree:StopMovingOrSizing()
            local reset = OverBar()
            Watch(false)
            if reset then
                ns.ResetWidgetPosition()
            else
                SaveSpot()
            end
        end)
    end
    Clickable(tree)
    widget.OpenPinned = function() if Pinned() and not treeOpen then OpenTree() end end
    -- its lines keep it open while the mouse moves over them, and click and drag as the list does
    tree.Keep = function(b)
        b:HookScript("OnEnter", Stay)
        b:HookScript("OnLeave", function() LeaveTree() end)
        Clickable(b, true)
    end
    -- the whole bar opens it (its own lines take no mouse); with an item on the cursor it stays shut,
    -- and a bag dropped on it goes to the bag slot under it
    widget:EnableMouse(true)
    widget:SetScript("OnEnter", function()
        if CursorHasItem and CursorHasItem() then return end
        -- one already showing (it is shrinking, or the pointer came back to it) stays at once
        if treeOpen or tree:IsShown() == true then OpenTree() return end
        -- (owner, 0.1.395) packed for a dungeon or a raid: the list does not jump up over a tooltip by
        -- itself; a click on the bar opens it
        -- (owner, 2026-12-19: also when the bags were only sorted for Dungeons & Raids away from the bank: it is the last one picked)
        if widget.QuietPick() then return end
        CancelOpen()
        -- (owner, 2026-12-22) the bar says it all: the pointer opens nothing (a click still does)
        if widget.showsAll then return end
        local acts = false
        for i, t in ipairs(widget.tasks or {}) do
            if i > SHOWN then break end
            if ns.WidgetClickable(t) then acts = true end
        end
        openTimer = C_Timer.NewTimer(acts and ACTION_DELAY or OPEN_DELAY, function()
            openTimer = nil
            if CursorHasItem and CursorHasItem() then return end
            OpenTree()
        end)
    end)
    widget:SetScript("OnLeave", function() CancelOpen() LeaveTree() end)
    -- (owner, 0.1.412) a line on the bar that can be done here takes the mouse: the pointer on it is the
    -- pointer on the bar (the same wait before the list grows), and a click on it does its action and
    -- is neither the bar's click nor a kept list's toggle
    widget.KeepBar = function(b)
        b:HookScript("OnEnter", function() local enter = widget:GetScript("OnEnter") if enter then enter(widget) end end)
        b:HookScript("OnLeave", function() CancelOpen() LeaveTree() end)
        b:HookScript("OnMouseDown", function() listDragged = false end)
        b:HookScript("OnClick", function() CancelOpen() end)
    end
    for _, b in ipairs(lines) do widget.KeepBar(b) end
    local function Drop()
        local slot = SlotUnderMouse()
        local put = slot and slot:GetScript("OnReceiveDrag")
        if put then put(slot) end
    end
    widget:SetScript("OnReceiveDrag", Drop)
    widget:SetScript("OnMouseUp", function(_, button)
        if CursorHasItem and CursorHasItem() then Drop() return end
        if button == "LeftButton" then
            CancelOpen()
            -- (owner, 0.1.398) a toggle: a kept list that is showing (it stands where you left it, the bar
            -- is not under it) is let go by a click on the bar, and the next click brings it up again
            -- where it was, kept; with no place of its own it opens over the bar as before
            if Pinned() and tree:IsShown() == true then
                SetPinned(false)
            elseif ns.db.widgetPoint and not Pinned() then
                SetPinned(true)
            elseif widget.QuietPick() and not (treeOpen or tree:IsShown() == true) then
                -- (owner, 2026-12-19: for a dungeon or a raid the pointer opens nothing, so the click gives the whole list, kept,
                -- movable, shut by the next click: as the pointer's open and a click on the list do after any other pack)
                SetPinned(true)
            else
                OpenTree()
            end
        end
    end)
    tree:SetScript("OnEnter", OpenTree)
    tree:SetScript("OnLeave", function() LeaveTree() end)
    tree:HookScript("OnHide", function() generation = generation + 1 CancelLeave() ResetFade(tree) end)
    widget:HookScript("OnHide", function()
        generation = generation + 1
        CancelOpen()
        CancelLeave()
        treeOpen, openness = false, 0
        tree:SetScript("OnUpdate", nil)
        ResetFade(tree)
        tree:Hide()
    end)
end

local PLACES = {
    BANKFRAME_OPENED = "bank", BANKFRAME_CLOSED = false, MERCHANT_SHOW = "vendor", MERCHANT_CLOSED = false,
    MAIL_SHOW = "mail", MAIL_CLOSED = false, AUCTION_HOUSE_SHOW = "auction", AUCTION_HOUSE_CLOSED = false,
}

---------------------------------------------------------------------------
-- Keys (owner, 0.1.374: B opens Bag Buddy, Shift-B Bank Buddy). Bindings.xml gives Bank Buddy a line
-- in the game's Key Bindings (AddOns > Bag Buddy). The player's saved bindings are never changed: a
-- key that is free or holds the game's bag command gets an override of ours (not saved, gone with
-- Bag Buddy); a key the player gave something else stays theirs, said once in chat.
---------------------------------------------------------------------------

local BAG_COMMANDS = { OPENALLBAGS = true, TOGGLEBACKPACK = true }
local BANK_COMMAND = "BAGBUDDY_BANKBUDDY"
_G.BINDING_HEADER_BAGBUDDY = "Bag Buddy"
_G.BINDING_NAME_BAGBUDDY_BANKBUDDY = "Bank Buddy"
function BagBuddy_ToggleBankBuddy() if ns.ToggleBankBuddy then ns.ToggleBankBuddy() end end

-- pure: b, shiftB = what the saved bindings do with B and Shift-B ("" or nil: nothing), own = the
-- player's own key for Bank Buddy. b: "game" (the game's bag command opens Bag Buddy's bag), "ours"
-- (free: our override), "theirs"; bank: "own", "ours" (free or a bag command), "theirs"
function ns.KeyPlan(b, shiftB, own)
    local plan = {}
    local bFree = (b or "") == ""
    local shiftFree = (shiftB or "") == ""
    plan.b = BAG_COMMANDS[b or ""] and "game" or (bFree and "ours" or "theirs")
    plan.bank = own and "own" or ((shiftFree or BAG_COMMANDS[shiftB]) and "ours" or "theirs")
    plan.bTaken, plan.shiftTaken = plan.b == "theirs" and b or nil, plan.bank == "theirs" and shiftB or nil
    return plan
end

local keyOwner, keyPlan, keysWaiting

local function ActionName(action)
    return (GetBindingName and GetBindingName(action)) or _G["BINDING_NAME_" .. action] or action
end

local function KeyNote(plan)
    if plan.bank == "theirs" then
        return string.format("Shift-B is \"%s\" in your key bindings, so it stays that. Give Bank Buddy a key in Key Bindings > AddOns > Bag Buddy.",
            ActionName(plan.shiftTaken))
    elseif plan.bank == "ours" then
        return "Shift-B opens Bank Buddy. Your saved key bindings stay as they are."
    end
end

local function ApplyKeys()
    if not (ns.Full() and SetOverrideBinding and GetBindingAction) then return end
    if InCombatLockdown() then keysWaiting = true return end
    keysWaiting = false
    local own = GetBindingKey and GetBindingKey(BANK_COMMAND) or nil
    local b, shiftB = GetBindingAction("B"), GetBindingAction("SHIFT-B")
    local plan = ns.KeyPlan(b, shiftB, own)
    -- A Shift-click on the backpack is a modified click, not B. Let the game toggle the bags
    -- directly and the same OnShow/OnHide hooks as B take care of Bank Buddy.
    local shiftForBank = plan.bank == "ours" or shiftB == BANK_COMMAND
    local shiftCommand, shiftClick, ownClick
    if ns.OpenTogether() then
        if shiftForBank then shiftCommand = plan.b == "game" and b or "TOGGLEBACKPACK" end
    else
        -- Bank Buddy's keys go through its bar button: only its secure click can close your open bags
        shiftClick = shiftForBank
        ownClick = own
    end
    plan.sig = table.concat({ plan.b, plan.bank, plan.bTaken or "", plan.shiftTaken or "", shiftCommand or "",
        shiftClick and "shift" or "", ownClick or "" }, ":")
    if keyPlan and keyPlan.sig == plan.sig then return end
    keyOwner = keyOwner or CreateFrame("Frame")
    ClearOverrideBindings(keyOwner)
    if plan.b == "ours" then SetOverrideBindingClick(keyOwner, false, "B", "BagBuddyBagButton") end
    if shiftCommand then SetOverrideBinding(keyOwner, false, "SHIFT-B", shiftCommand) end
    if shiftClick then SetOverrideBindingClick(keyOwner, false, "SHIFT-B", "BagBuddyBankButton") end
    if ownClick and not (shiftClick and ownClick == "SHIFT-B") then
        SetOverrideBindingClick(keyOwner, false, ownClick, "BagBuddyBankButton")
    end
    keyPlan = plan
    local note = KeyNote(plan)
    if note and ns.db.keyNote ~= note then
        ns.db.keyNote = note
        ns.Print(note)
    end
end

-- the key shown in the bar buttons' tooltips
function ns.BagBuddyKey()
    if keyPlan and keyPlan.b ~= "theirs" then return "B" end
    local key = GetBindingKey and (GetBindingKey("OPENALLBAGS") or GetBindingKey("TOGGLEBACKPACK"))
    return key and (GetBindingText and GetBindingText(key) or key) or nil
end

function ns.BankBuddyKey()
    if keyPlan and keyPlan.bank == "ours" then return GetBindingText and GetBindingText("SHIFT-B") or "Shift-B" end
    local key = GetBindingKey and GetBindingKey(BANK_COMMAND)
    return key and (GetBindingText and GetBindingText(key) or key) or nil
end

ns.On("loaded", function()
    if not ns.Full() then return end
    local events = CreateFrame("Frame")
    for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "UPDATE_BINDINGS", "PLAYER_REGEN_ENABLED" }) do
        pcall(events.RegisterEvent, events, event)
    end
    events:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_REGEN_ENABLED" and not keysWaiting then return end
        ApplyKeys()
    end)
    ns.On("settings", ApplyKeys)
end)

ns.On("loaded", function()
    if not ns.Full() then return end
    Create()
    local events = CreateFrame("Frame")
    for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_UPDATE_RESTING", "ZONE_CHANGED_NEW_AREA", "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "BAG_SLOT_FLAGS_UPDATED", "BAG_UPDATE_DELAYED",
        "ADDON_LOADED", "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED", "CVAR_UPDATE", "UNIT_INVENTORY_CHANGED", "BAG_CONTAINER_UPDATE",
        "UI_SCALE_CHANGED", "DISPLAY_SIZE_CHANGED",
        "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "PLAYERBANKSLOTS_CHANGED", "MERCHANT_SHOW", "MERCHANT_CLOSED", "MAIL_SHOW", "MAIL_CLOSED",
        "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "UPDATE_BATTLEFIELD_STATUS" }) do
        pcall(events.RegisterEvent, events, event)
    end
    events:SetScript("OnEvent", function(_, event)
        -- (comes again and again while you wait: only joining or leaving a queue is news)
        if event == "UPDATE_BATTLEFIELD_STATUS" then
            local queued = Queued()
            if queued == wasQueued then return end
            wasQueued = queued
        end
        -- (fires just before the combat lockdown: the last moment to change a secure button)
        if event == "PLAYER_REGEN_DISABLED" then
            TogetherClick(true)
            CloseBoth(true)
            return
        end
        local place = PLACES[event]
        if place ~= nil then at = place or nil end
        if event == "BANKFRAME_OPENED" then ns.CloseBankView() end
        -- (a bar that could not be built in combat is built now; the bag pictures and count at once)
        if event == "PLAYER_REGEN_ENABLED" then
            if pendingBar then pendingBar = false BuildBar() elseif bar and not editing then GameBar(true) end
            Lights()
        end
        if event == "BAG_UPDATE_DELAYED" or event == "CVAR_UPDATE" or event == "UNIT_INVENTORY_CHANGED"
            or event == "BAG_CONTAINER_UPDATE" then RefreshBar() end
        -- (the bank opened, closed or changed: its count, once the addon has taken it in)
        if event:find("^BANKFRAME") or event == "PLAYERBANKSLOTS_CHANGED" then C_Timer.After(0.5, FreeCount) end
        Soon()
    end)
    ns.On("placesChanged", Soon)
    ns.On("rulesChanged", Soon)
    ns.On("settings", Soon)
    ns.On("settings", Lights)
    ns.On("settings", FreeCount)
    -- (the bar at once, not 0.3 s later: the game's bar is away from the first frame)
    BuildBar()
    Soon()
end)
