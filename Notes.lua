--[[
Bag Buddy - hand-written notes about items the databases can't explain.
Add your own: [itemID] = { verdict = "junk" | "keep", note = "text" }
  junk   worthless: listed in the review as high (ticked), with the note
  keep   needed for something: never listed
  (none) the normal verdict stands; the note is shown under the item
Don't write who drops it in a note: the row already shows that on its own line.
The item id is in the item's Wowhead address (wowhead.com/classic/item=3745/...) or `/bab why <item link>`.
]]

local ADDON, ns = ...

ns.NOTES = {
    -- drops from Warden Belamoore (Alterac Mountains); worth nothing (Wowhead comments)
    [3711] = { verdict = "junk", note = "Worthless: no quest uses it." },
    -- Rune of Opening: opens the Hidden Strongbox and a "TWO-SOLUTION TEST" chest in Dalaran
    [3745] = { note = "Opens the Hidden Strongbox and a chest in Dalaran. Only needed if you want those." },
}
