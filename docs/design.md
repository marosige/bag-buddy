# Bag Buddy - design

> Superseded where `docs/vision.md` differs. Removed in 0.1.221: the Rules tab, group rules, item exceptions, slot locks.

For casual players: Bag Buddy takes bag management off your hands. It decides for you, explains
why in one line, and lets you change any decision for one item or a whole group. It only acts when
you press a button, and it never sells or deletes anything on its own.

## One idea: every item has a place

| Place | Meaning | Where it lies |
|---|---|---|
| **Bags** | You carry it. | Bags: from the top. Bank: from the top. |
| **Bank** | Keep it, but don't carry it. | Bags: at the bottom, until you visit the bank. Bank: from the top. |
| **Sell** | You don't need it. | Bags: at the very bottom, with a coin. Bank: from the bottom. |

Grey junk is always last; after it, in the bottom right corner, the quest items the Quest Items to Throw Away tab
is sure you can throw away (with a small red X where the coin would be). Items for
the auction house carry the auctioneer's coins there, items for a vendor the coin. Food, drink, potions, bandages and the like also have an **amount**: the
number of bag slots they get. The best ones fill them (stacks of one item count as merged); the rest
is Bank, or Sell when it is far below your level. A druid's potion slots go to mana potions first.
Defaults, Questing / Dungeons & Raids: food 1 / 1, drink 1 / 2, bandages 2 / 2, healing potions
2 / 4, mana, rage and energy potions 2 / 4, elixirs 0 / 2 of each, scrolls 1 / 1 of each, camp
objects 2 / 1 each. Crafting carries none of these.

## How Bag Buddy decides (automatic)

It knows your class, level and professions (`GetProfessions`), and what you wear.

| Group | Automatic place |
|---|---|
| Hearthstone | Bags |
| Camping (campfire kits, sleeping bag, camp objects) | Bags, up to the amount of each camp object; one you can't use (it needs a profession you lack) Sell |
| Gathering tools (mining pick, skinning knife, fishing poles) | Bags if it is your profession, else Sell. Sorted right after the Hearthstone and the sleeping bag: the front of the bags never moves |
| Food, drink, bandages, healing potions and healthstones, mana / rage / energy potions | Bags up to the amount; drink and mana potions only for mana users, rage and energy only for those classes, bandages only with First Aid |
| Elixirs, flasks, other potions, scrolls | Bank while questing; Bags up to the amount for dungeons and raids |
| Class reagents (runes, candles, shards, seeds, poisons ...) and ammo | Bags for your class, Sell for others |
| Crafting tools (blacksmith hammer, spanners, runed rods, Philosopher's Stone, Flint and Tinder for the campfire kits) | Bank, Bags in the Crafting loadout, if it is your profession; else Sell |
| Quest items | Bags (the Quest Items to Throw Away tab finds the ones you no longer need) |
| Weapons and armor | Review in Bags; Bank for a known level or skill requirement; a complete class restriction can identify gear for another class |
| Recipes | Bags if you can learn it now, Bank if your skill is too low, else Sell |
| Materials (cloth, leather, ore, herbs ...) | Bank (Bags in the Crafting loadout) if one of your professions uses it (and, once you opened its window, still gets skill points from it), else Sell |
| Reagents of your camp recipes (and what you make those from) | Camp materials: needed for crafting only, so in the bank (all in the bags in the Crafting loadout; you can set an amount to carry) |
| Crates, writs, lockboxes | Bags |
| Mounts and pets | Bags, Sell when already known |
| Everything else | Bags |
| Grey items | Sell |

Sell means a vendor or the auction house. Soulbound and grey items always go to a vendor. With
scanned prices (below) the auction house only when, after its 5% cut, it pays at least 20% more than
a vendor and, for all you have of it, more by a share of your money (0.1% by default; 0.05, 0.2, 0.5, 1
or 2% in the settings; at least 1 silver): the bar grows with your money, not your level. The reason
says it: "4s 22c more at the auction house." / "Only 4s 22c more at the auction house." / "A vendor
pays more." Your money is read with the places; a change of more than a tenth works them out again.
Without prices yet, materials, recipes, gems and tradable uncommon+ gear go to the auction house,
the rest to a vendor.

### Auction house prices

A **Scan Prices** button on the game's auction house (right of your money) reads every auction at
once (`C_AuctionHouse.ReplicateItems`, about once per 15 minutes), twice, as many per frame as fit in 25
milliseconds; under the button the percent done and that the auction house must stay open (closing it stops the
scan) until they are read. The prices are worked out after that, also away from it. Per item and
day one price: auctions under a quarter of the median are dropped (1c trolls, typos); of the rest the
cheapest 15% of the quantity (up to 30% while the price does not jump 20%), averaged by quantity,
without those 1.5 standard deviations off. 14 days are kept, per faction (Forever has one realm).
The price used (`ns.AHPrice`) is a weighted median of the days (a day 3 days old counts half), the
days within half / double of it averaged with the same weights, and a steady trend followed halfway
to tomorrow (kept within the days' range). Fewer than 3 auctions seen: no price, so no decision on
it. Tooltips show it as two lines of their own in place of the game's "Sell Price:" (name left, money right): "Vendor:" and "Auction:" (what you get after the cut), for the whole stack ("Auction x5:"), with Shift for one item;
the Rules tab's item tooltips show both.

A weapon type you have not learned but your class can (a druid and polearms) waits in the bank; learn the skill and it is reviewed like any other weapon.

Equipment is not sold or offered for deletion merely because of its armor material, stats or item-level difference. Inspect factual raw comparisons and decide yourself. The ten-level proximity rule is an optional filter.

## Three loadouts

**Questing** and **Dungeons & Raids** differ only in amounts and in how much bag space to keep free:
more potions, food, elixirs and scrolls for a raid, fewer camp objects. **Crafting** carries only
what you craft with: your crafting tools, the materials of learned recipes that are not grey, camp
materials and recipes (materials only unlearned recipes use stay in the bank). It keeps no free space. Everything
else (camp, food, potions, gathering tools; the Hearthstone stays) belongs in the bank; Pack Bags swaps it. Switch in the Bag Buddy button's right-click menu, or at the bank.

## Screens

- **Bags and bank**: one Bag Buddy button in the place of the game's cleanup button (Pack Bags). Bank
  closed: left click sorts the bags, right click has the loadouts (picking one sorts at once) and
  Make Room (Quest Items to Throw Away when there is something to throw away). Bank open: left click packs (what belongs in the bank goes in, what the
  loadout wants comes out, both sorted); right click has the loadouts (picking one packs at once) and Selling. A mode
  picker (Questing, Dungeons & Raids, Crafting, Selling) reads "Pack for: <loadout>" and sits between the bank's search box and a labelled Pack Bags button. Bottom
  left: what selling everything (bags and bank) would bring. The menu under the combined bag's icon has the settings, lock slots and
  your characters' bags and banks.
- **Bag Buddy window** (portrait frame, the game's side tabs; since 0.1.406 it is only Clean Up, no tabs, see `docs/vision.md`):
  - **Rules**: one loadout at a time; one row per group with what Bag Buddy does with it in one
    sentence, and your choice for it on the right (Automatic, a place for every loadout or only this
    one, how many stacks you carry). Click a row: your items in it (bags and bank, closed: as last
    seen, `ns.RememberBank`); click one for an exception, which beats the rule. Right-click a row:
    Move up / down (sort order). First row: the free bag space Pack Bags keeps.
  - **Exceptions**: a drop slot (drag an item from the bags, `GetCursorInfo`, then a place menu) and
    the list of exceptions with a cell per loadout ("Auto" or your place; the tooltip says what
    automatic means there) and a cross for automatic. Dropping an item sets every loadout. An
    exception beats your rule for the item's group (Rules tab).
  - **Make Room**: when the bags are full and no vendor is near: what to delete first.
  - **Quest Items to Throw Away**: quest items you no longer need.
  - **Settings**: all of them; since 0.1.406 one page in the game's own options (Options > AddOns > Bag Buddy), no longer a tab.
- **Vendor**: a button next to the game's filter sells everything marked with a coin, after a list of
  what is sold and for how much (can be turned off).
- **Item tooltips**: every item of yours says what to do with it, reasons as bullets; the quest items the
  Quest Items to Throw Away tab lists (throw away / maybe not needed), with the reason.
- **Look**: every page follows `docs/ui.md` (built from `UI.lua`).
- **Three modes** (`ns.Mode()`, owner 0.1.152: no ladder, no advice without rules): "full" (Bag
  Buddy runs the bags: rules, marks, tooltip advice, Pack Bags, sorting, vendor Sell, Rules tab),
  "game" (`db.level = "game"`: the game's bags with slot locks the game's sort skips, the remembered
  bank, AH prices), "other" (another bag addon, found by itself: nothing on the bags). Always: the
  clean-up lists (minimap button). A price addon (Auctionator API v1, TSM_API "DBMarket") gives the
  prices: no Scan Prices button, no tooltip line of ours (it shows its own).

## Sorting

One order: places, then groups (your own group order if you change it). Locked slots are never touched.
The game's own sort and the old presets are described in `blizzard-sort.md`.

Speed: the target layout is computed once; moving items into it is a permutation, and every
permutation is the product of two sets of disjoint swaps (a cycle is two reflections). So after the
stacks are merged, any mess is sorted in **two** server round trips instead of one per step.
Item facts (class, kind, tooltip checks) are cached per item and cleared when you level up or
learn a skill.

## Data

`BagBuddyDB.exceptions[itemID]` = "bags" | "bank" | "vendor" | "auction" (every loadout) or
{ [loadout] = place } (a loadout left out = automatic; nil = automatic everywhere); `loadout[quest|raid|craft]` = { free = percent } (quest and raid only);
`groupOrder` = your order of the groups; `level` = "full" | "game";
`auction[faction]` = { last = time, items = { [itemID] = { [day] = { price, auctions } } } };
`bank[Name-Realm]`, `warband` = what the bank held when last open; `profMats`, `recipes` = what your
professions use; `pins` = locked slots. When `schema` changes the settings and choices start over
and the learned data stays (no migrations before release).

## Verified game data (Wowhead, Forever data set, December 2026)

- Class reagents: Rune of Teleportation 17031, Rune of Portals 17032, Arcane Powder 17020, Light
  Feather 17056, Holy Candle 17028, Sacred Candle 17029, Symbol of Divinity 17033, Symbol of Kings
  21177, Ankh 17030, Shiny Fish Scales 17057, Fish Oil 17058, Wild Berries 17021, Wild Thornroot
  17026, Maple / Stranglethorn / Ashwood / Hornbeam / Ironwood Seed 17034-17038, Soul Shard 6265,
  Infernal Stone 5565, Demonic Figurine 16583, Flash Powder 5140, Blinding Powder 5530, Thieves'
  Tools 5060; rogue poisons (Instant I-VI, Deadly I-V, Crippling I-II, Mind-numbing I-III, Wound I-IV).
- Gathering tools: Mining Pick 2901, Skinning Knife 7005; fishing poles are weapon subclass 20.
  Crafting tools: Blacksmith Hammer 5956, Arclight Spanner 6219, Gyromatic Micro-Adjustor 10498,
  runed rods 6218 6339 11130 11145 16207, Philosopher's Stone 9149, Flint and Tinder 4471 (no
  requirement of its own; the campfire kits it makes need Cooking).
- Use spells: healing potions 439 440 441 2024 4042 17534 (+ draughts 21393 21394, Forever's
  discolored potions such as 1244863), mana 437 438 2023 11903 17530 17531 (+ 21395 21396),
  rejuvenation 2370 22729, healthstones 6262 6263 5720 5723 11732 23468, dreamless sleep 15822
  24360, rage 6612 6613 17528, energy 9512, drink 430 (others share its name), food 433 434 435
  (Forever adds "Nutritious Food"). Unknown ones are matched by the name of these spells, in the
  game's own language.
- Camping (Forever): campfire kits 279981 279961 279974, Camp Chair 279979, Camp Tent 279978,
  Cozy Sleeping Bag 211527, Scarlet Banner 278030, camp objects 279938-279990 (each needs a
  profession skill; the campfire kits need Cooking 1 / 90 / 220).
