# Filters as the only model (design, backlog topic 1)

Owner's brief (2026-12-19, by voice): today two logics place and order the items. Bag Buddy decides
each item's category and place by itself (`ns.Judge`, `ns.GROUPS`), the lists override it
(`Pockets.lua`), and a separate category order sorts the bags (`SortOrder.lua`, `db.groupOrder`).
Settings live in two places. Make the **filters** the single source of truth:

- A few understandable default filters, all visible in the filter view, editable and deletable. Few, so
  the player is not overwhelmed.
- **The order of the filters is the sort order.** Filters are moved in the filter view, and so are the
  entries inside a filter (health potions, then mana potions).
- **Zero filters = the game without Bag Buddy.** The icons and the windows are there, nothing is moved,
  packed or sorted automatically.
- What the addon knows of an item is reworked: no guessing, only what the game gives. Every kind of
  item is covered, including where it stands relative to the player (a chest, a leather chest, a
  low-level leather chest, one of your level, one with a lower item level than you wear).
- The filter UI is redesigned: the big drop slot per category makes lists far too long.
- The owner hands this to Claude to build as well as it can, then tests and refines it in the game.

This document is the design. It replaces the "Lists" section of `docs/vision.md` and the category order
once it is built; until then `docs/vision.md` stays the rule for the code as it is.

---

## 1. Three layers

```
Facts (the game says)  ->  Conditions (a filter asks)  ->  Filters (ordered: place + position)
```

1. **Facts**: what the game tells about an item, and about the item against the character (level,
   professions, what you wear). Read once, cached, no judgement in them.
2. **Conditions**: questions a filter asks of the facts, on separate axes ("Type is Leather armor",
   "Slot is Chest", "Required level is below yours"). Every axis answers yes, no or unknown.
3. **Filters**: an ordered list. Each filter has a name, what it matches, what happens to what it
   matches, and its place in the list. The first filter that matches an item owns it: that gives the
   item's place (bags, bank, sell, send, stay) and its position in the bags.

The engine that moves items (`Bank.lua` Pack, `Sort.lua`) does not change its job: it still reads
`e.place`, `e.reason`, `e.sellTo`, `e.sendTo` and a sort rank. Only who decides changes: the filters
instead of `ns.Judge` + `ns.GROUPS` + pockets + `db.groupOrder`.

---

## 2. Facts: only what the game gives

### 2.1 Item facts (no character needed)

| Fact | Source | Notes |
|---|---|---|
| item id, name, icon, quality | `C_Item.GetItemInfo` / `GetItemInfoInstant` | |
| class and subclass ("Armor > Leather", "Consumable > Potion") | `GetItemInfoInstant` | the game's own names (`C_Item.GetItemClassInfo`, `GetItemSubClassInfo`) are shown, not ours |
| equip slot ("Chest", "Two-Hand") | `equipLoc`, `_G[equipLoc]` for the name | |
| item level | `C_Item.GetDetailedItemLevelInfo(link)` | per link (variants differ) |
| required level | `GetItemInfo` 5th return, red line on the tooltip | "known" flag kept: unknown is not 0 |
| required skill ("Requires First Aid (150)") | tooltip, `ITEM_MIN_SKILL` | |
| classes allowed ("Classes: Mage") | tooltip, `ITEM_CLASSES_ALLOWED` | complete only when every name maps to a class |
| already known | tooltip, `ITEM_SPELL_KNOWN` | recipes, mounts, pets |
| stack size, vendor price, crafting reagent | `GetItemInfo` | |
| use spell | `C_Item.GetItemSpell` | |
| bind state, quest item, quest active | `C_Container.GetContainerItemInfo`, `GetContainerItemQuestInfo` | per stack |
| bag size and bag family | tooltip `CONTAINER_SLOTS`, `C_Item.GetItemFamily` | |
| locked (lockbox), library book, supply crate | tooltip lines | English text; see 2.4 |
| auction price | Bag Buddy's own scan (`Auction.lua`) | measured, not guessed; "none" when not scanned |

### 2.2 Facts against the character

These are what makes "a low-level leather chest" possible. Each is computed from the item's facts and
the character's (the active one, or the list owner's saved profile for another character; missing
saved data is unknown, never zero).

| Relative fact | Values | From |
|---|---|---|
| **Level** (required level vs yours) | above yours · your level · below · far below · none | required level, `UnitLevel` |
| **Gear** (item level vs what you wear in that slot) | higher · about the same · lower · slot empty · not gear | item level, worn item levels (`ns.EquippedIlvl`, the two-hander rule kept) |
| **Class** | yours · another class only · any | classes allowed |
| **Skill** | you can use it · skill too low · profession missing · none needed | required skill, `GetProfessions` |
| **Weapon skill** | known · learnable at a trainer · not for your class | the red weapon type on the tooltip, `WEAPONS` table (verified list) |
| **Profession use** | your recipes use it (skill points left) · only recipes you have not learned · none of yours · not scanned yet | `db.profMats` from the profession window |
| **Known** | already known · not known · n/a | tooltip |
| **Quest** | active · ready to turn in · finished or not in your log · not a quest item | `ns.QuestInUse`, Clean Up's facts |
| **Bag** | bigger than your smallest bag · not bigger · special bag | bag size, your bags |

The bands of **Level** and **Gear** are not hidden constants: they are part of the condition and shown
in it ("your level: within 5", "far below: 15 or more", "about the same: within 10 item levels"),
with those defaults, editable in the condition. This replaces `OUTDATED` and the gear proximity rule.

### 2.3 What is removed as guessing

| Today | Why it goes | Instead |
|---|---|---|
| `Kind` matching use spells by name (`Has(spellName, refNames.heal)`) | a name match is a guess | the subclass (Food & Drink, Potion, Elixir, Flask, Scroll, Bandage) and the verified spell id tables (`HEALING`, `MANA`, `RAGE`, `ENERGY`); an unmatched potion is "Potion", not "healing" |
| food vs drink by the drink spell's name | guess | the verified drink spell id; else "Food & Drink" as one |
| `MAT_USERS`: which professions use a trade goods subclass | a guess (elemental "used by all crafting") | **Profession use** from the scanned recipes only; not scanned = unknown, shown as such |
| `CLASS_ITEMS` and "quivers and ammo are the hunter's" | hand-made list, partly a guess | kept only as a verified list (Wowhead Forever ids, as today), shown in the condition as "class reagent (Bag Buddy's list)" |
| Judge's fixed places ("A fishing pole, and you don't fish" -> sell) | a verdict, not a fact | the facts stay ("tool for a profession you don't have"); what happens to it is a filter's choice |
| `CRAFT_GROUPS`, Crafting banking everything else | a hidden rule | a Carry filter lit for Crafting; what it does not name is not touched |
| Sell to vendor or auction "by kind" with no prices ("things like it sell well") | a guess | with no auction price: vendor; the tooltip says "no auction price yet" |

The verified id lists (Hearthstone, camp items, gathering and crafting tools, Waylaid Crates, potion
spells) stay: they are checked game data, written down with their source, not inference.

### 2.4 Text read from tooltips

Library books, supply crates and lockboxes are found by English tooltip text today. They stay (there is
no API for them) but are marked in the code as English-only facts; on another client language the fact
is unknown, never a wrong yes.

---

## 3. Conditions: one system of axes

A filter's match is a set of **conditions**. Inside one axis the values are alternatives (OR: "Cloth
or Leather"); different axes must all hold (AND: "Leather" and "Chest" and "below your level").

| Axis | Example values | Notes |
|---|---|---|
| **Item** | one or more exact items (all variants) | the old "item" rule |
| **Type** | the game's class / subclass tree: Armor > Leather, Consumable > Potion, Trade Goods > Herb | the game's names; picking a class takes all its subclasses |
| **Slot** | Chest, Feet, Two-Hand, Ranged ... | gear only |
| **Quality** | Poor, Common, Uncommon, Rare, Epic | |
| **Level** | above yours / your level / below / far below (bands editable) | 2.2 |
| **Gear** | higher / about the same / lower / slot empty | 2.2; never used by a default filter to sell |
| **Class** | for your class / for another class only | complete restrictions only |
| **Profession** | used by your recipes / only unlearned recipes / none of yours | scanned data only |
| **Skill** | usable / skill too low / profession missing | |
| **Known** | already known | |
| **Quest** | active / ready / finished or not in log | |
| **Bound** | bound / not bound | |
| **Price** | vendor price above / below a share of your money; has an auction price | the existing `ns.AHMinGain` share idea |
| **Bag Buddy's lists** | Hearthstone, camp items, gathering tools, crafting tools, class reagents, Waylaid Crates, library books, lockboxes | the verified lists of 2.3, as named sets |
| **Role** | tagged Tank / Healer / Melee / Ranged by you | player tags, unchanged |

Unknown never matches (as today: unknown facts are not positive matches and never authorise a sale or
a deletion). A filter shows how many items it holds now and how many it cannot judge yet ("3 not
loaded", "profession window not opened yet").

The owner's examples, each one filter:

- "Chest": Slot = Chest.
- "Leather chest": Type = Armor > Leather, Slot = Chest.
- "Low-level leather chest": + Level = far below.
- "Leather chest of my level": + Level = your level.
- "Low-gear leather chest": + Gear = lower.

---

## 4. Filters

### 4.1 What a filter is

```
{ id, name, what = { items = {..}, conditions = {..} }, do = "carry" | "bank" | "keep" | "send" | "sell" | "order",
  loadouts = { quest, raid, craft }, amount = nil | { quest = n, raid = n, craft = n },
  to = { recipients }, fromBack = bool, entries = { ordered sub-entries }, default = id }
```

- **do** keeps the five kinds the player knows (Carry, Bank, Keep, Send, Sell, with their colours and
  pictures) and adds **Order**: only the item's position in the bags; it is never moved between the bags
  and the bank. Order is what puts the Hearthstone top left without any other rule.
- **loadouts**: Carry is in the bags for the lit loadouts and in the bank for the others (as today). Bank,
  Keep, Send, Sell and Order count in every loadout.
- **amount** (Carry only): the best N bag slots of what it matches, per loadout ("Questing 2, Dungeons
  4"). One filter replaces the two default packages "Supplies" and "Dungeon supplies". The best
  are chosen as today (item level, required level, skill, stack); outdated ones are no longer sold by a
  hidden rule: a Sell filter with Level = far below does that, and it is visible.
- **entries**: a filter's contents are an ordered list of entries, each an item or a set of conditions
  ("Healing potions", "Mana potions"). The filter matches when any entry matches; the entries' order is
  the order inside the filter.

### 4.2 First match wins

An item belongs to the **first filter from the top** that matches it. That one filter gives its place,
its reason ("Filter 'Supplies': one of your best 2 healing potions") and its position. This replaces
the specificity rules (item beats category, a living Carry beats the put-away kinds): the player sees
and sets the priority by the order itself.

Two exceptions, both for safety:

- **Keep protects from anywhere.** An item matched by any Keep filter is never sold or thrown away,
  whatever filter owns it (as the Coffer does today). Its place comes from the first filter.
- **Carry with an amount passes the rest on.** What a Carry filter with an amount does not take (the
  third healing potion when two are wanted) goes on to the next matching filter; if none matches, it
  waits in the bank (as "spare" today).

A filter that can never get an item because one above it takes it shows that in the filter view
("Taken by 'Supplies' above: move up?"). When something is added to a filter that a filter above
already owns, the view says so at once.

### 4.3 Sort order

- The filter list is the sort order: the first filter's items first (top left), then the next.
- Inside a filter, the entries' order; inside an entry, the game's order (`Less` in `Sort.lua`:
  quality, item level, name), as today.
- **From the back:** a filter marked "from the back" fills from the bottom right, in its list order
  (what goes to the vendor, the junk). In the view this is one divider in the list: the filters under it
  fill from the back. This keeps the old "what you need top left, what you don't bottom right" with one
  idea instead of tiers.
- **Items no filter matches stay where they are.** A sort moves only filtered items and places them
  around the unfiltered ones' slots. With zero filters a sort does nothing, a pack does nothing, the
  tooltip says nothing: the game without Bag Buddy.

### 4.4 The default filters (few)

Made once per character, visible, editable, deletable; a deleted one does not come back by itself
(a "Restore default filters" item in the view's menu offers them back, never overwrites).

| # | Name | Matches | Does |
|---|---|---|---|
| 1 | Essentials | Hearthstone; camp items you can use; gathering tools of your professions | Carry, all loadouts |
| 2 | Supplies | entries: Food, Drink (mana users), Healing potions, Mana / rage / energy potions, Bandages (with First Aid) | Carry with amounts: Questing 1 / 1 / 2 / 2 / 2, Dungeons 1 / 1 / 4 / 4 / 2 |
| 3 | Quest items | Quest = active, ready | Order |
| 4 | Crafting | Profession = used by your recipes; crafting tools of your professions | Carry in Crafting (bank otherwise) |
| 5 | Not yet | Level = above yours; Skill = too low | Bank |
| 6 | Junk (from the back) | Quality = Poor | Sell |

Six, not a wall. Everything the old Judge did beyond these (selling outdated supplies, materials no
profession of yours uses, items for other classes, known recipes, small bags) becomes a **suggested
filter** in the "New filter" menu, one click to add, not on by default. Gear gets no default Sell filter
(owner, vision: gear is for the player to review).

---

## 5. The filter view (UI)

Where: Bank Buddy's right side, where the kinds' tabs and lists are today. The five tabs go: a global
order cannot be split across tabs. The kinds stay as each filter's colour and picture.

```
 [+ New filter v]                                   [Show: All v]
 ----------------------------------------------------------------
 = | [backpack] Essentials            Carry  Q D C        4 items
 = | [backpack] Supplies              Carry  Q 2/D 4      9 items
 v |   Food . Drink . Healing . Mana . Bandages
 = | [lock]     Quest items           Order               7 items
 = | [banker]   Not yet               Bank               12 items
 ---------------------- from the back ------------------------------
 = | [coin]     Junk                  Sell                5 items
```

- **One row per filter** (`UI.Row`): drag handle, the kind's picture and colour stripe, the name, what it
  does with its loadouts, the number of items it holds now (bags and bank). No drop slot per category.
  Rows are dragged to reorder; the "from the back" divider is dragged too.
- **A click opens the filter in place** (one open at a time): its entries as chips in a line (a
  condition entry reads "Leather . Chest . below your level"), items as a wrapping row of small icons
  (24 px, quality border), each entry draggable to reorder, a small x to remove. Under them: the
  action (kind, loadouts, amount per loadout, recipients for Send) as compact controls in one line.
- **Adding:** an item dropped anywhere on a filter's row (or its open body) asks once, with a short
  menu built from the item's facts: "This item", "Leather chests", "Leather chests below your
  level", "All Leather armor" (the narrowest first, at most five, only facts that are known). The same
  menu on right-click of any item in the bags or bank: "Add to filter > ...". "+ condition" in an open
  filter adds an axis from a menu.
- **Preview:** the mouse on a filter row lights its items in the bags and the bank (the marks of
  `Marks.lua`), the others dim. The item tooltip says which filter owns it and why, one line.
- **Show** narrows the view to one kind for long lists; it never changes the order.
- New filter: from the suggested filters (4.4), or empty with a name.
- Look: the game's art as everywhere (`UI.lua` widgets, the rustic flag look of the pack screen for the
  header), no new kind of control.

The category order window (Settings > Your bags > Category order) goes: the filter list is the order.

---

## 6. What changes in the code

| Goes | Becomes |
|---|---|
| `ns.Judge`, `ns.GROUPS` as places, `ns.SORT_GROUPS`, `CRAFT_GROUPS`, `MAT_USERS` | `ns.Facts` + relative facts (`ns.ItemFacts`, `ns.Relation(f, char)`), conditions (`Conditions.lua`, pure) |
| `Pockets.lua` verdict (`PocketVerdict`, `ApplyPockets`, kinds' specificity) | `Filters.lua`: store, `ns.FilterVerdict(filters, e, ctx)` first match, Keep protection, amounts (pure) |
| `ns.Decide`'s own rules and pools | `ns.Decide` = facts -> filters -> amounts -> `SellTo` / `SendTo` (kept); unmatched = `stay` with no reason |
| `SortOrder.lua`, `db.groupOrder`, the Category Order window | filter order -> rank in `Sort.lua` (`Rank`), "from the back" -> the reverse tier |
| `PocketTab.lua` tabs, launcher, drop slots | the filter view (5) |
| `db.pockets` | `db.filters[charKey]` (schema bump; no migration, the addon is not released) |

Stays as it is: the pack and sort engines, the widget, Clean Up and the loot swap (they read places;
their candidates come from Sell filters and junk), the auction scan and `SellTo`, the Send cooperation,
the marks.

Every pure part gets smoke tests (`tools/smoke-test.py`): each fact and relation, each axis, first match,
Keep protection, amount pass-on, "zero filters moves nothing", sort ranks from the filter order, the
default filters on a few made-up bags.

---

## 7. Building it (steps, one branch `feat/filters`)

1. **Facts and relations** (pure, tests). The debug export lists every fact and relation per item.
2. **Conditions and the filter engine** (pure, tests), `ns.Decide` on top of it, old Judge kept behind a
   switch until step 4 so nothing breaks in between.
3. **Sort from the filter order**, "from the back", unfiltered items stay.
4. **Default and suggested filters**; the old Judge, pockets and category order removed.
5. **The filter view.**
6. Docs: `docs/vision.md` (Lists, Packing and order), `CLAUDE.md`, `docs/before-release.md` (the in-game
   test list below).

Then the owner's test in the game.

## 8. For the owner's test (later, `docs/before-release.md`)

- Delete every filter: open the bags, sort, open the bank, pack: nothing moves, no tooltip line.
- Defaults: the Hearthstone top left, supplies counted per loadout, quest items next, junk bottom right.
- Move "Quest items" above "Supplies": the bags sort in the new order.
- Make "Low-level leather chests" (Type, Slot, Level = far below) -> Sell; a leather chest of your level
  is not in it.
- An item a filter above already owns: the view says so.

## 9. Open questions (the defaults above are used until the owner says otherwise)

1. **Unfiltered items in a sort:** stay in their slots (proposed), or go after the filtered ones in
   their current order?
2. **First match** instead of "item beats category": acceptable, with the "taken by a filter above"
   note?
3. **The default six** (4.4): too many, too few, other names?
4. **Clean Up's "throw away" quests:** stay a separate window (proposed), or become a filter kind of
   their own (never automatic, only a list)?
5. **The kinds' tabs** go (one ordered list with a "Show" chooser): acceptable?
