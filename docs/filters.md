# Filters as the only model (design, backlog topic 1)

Status: **rejected** (owner, 2026-12-19: the rule builder was too hard to see through). Kept for its thoughts;
what is built instead is in `docs/lists.md`.

Owner's brief: today two logics place and order the items. Bag Buddy decides each item's category and
place by itself (`ns.Judge`, `ns.GROUPS`), the lists override it (`Pockets.lua`), and a separate
category order sorts the bags (`SortOrder.lua`, `db.groupOrder`). Settings live in two places. Make the
**filters** the single source of truth:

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

## 0. Principles (owner)

- **Out of the box it is great.** Someone installs Bag Buddy and touches nothing: the bags are tidy at
  once, in the game's own order, with a small starter kit at the top (Hearthstone, sleeping bag ...).
  Then they can say "I want the Hearthstone first" or "3 slots of the weaker potions when questing".
- **One step smarter than the game and Bagnon, not ten.** The game's bags sort; Bagnon lets you lock a
  slot for an item. Bag Buddy says *what* goes where by filters, which is one idea smarter than locking
  slots. It must stay simple: no deep settings tree, no rule language.
- **Defaults are generous but not overdone.** A default filter may name items the player does not have
  yet (the sleeping bag on Forever: most players get one). An item that is not there simply matches
  nothing; the player deletes what they do not want.
- **Selling must be right from the start:** what is junk, what goes to a vendor, what goes to the
  auction house are default filters, not hidden logic.
- **Nothing is lost by experimenting:** the defaults can be restored in full or in part, without
  wiping the player's own filters (section 4.5).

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

The engines that move items (`Bank.lua` Pack, `Sort.lua`) keep their job: they still read `e.place`,
`e.reason`, `e.sellTo`, `e.sendTo` and a sort rank. Only who decides changes: the filters instead of
`ns.Judge` + `ns.GROUPS` + pockets + `db.groupOrder`.

---

## 2. Facts: only what the game gives

### 2.1 Item facts (no character needed)

| Fact | Source | Notes |
|---|---|---|
| item id, name, icon, quality | `C_Item.GetItemInfo` / `GetItemInfoInstant` | |
| class and subclass ("Armor > Leather", "Consumable > Potion") | `GetItemInfoInstant` | shown with the game's own names (`C_Item.GetItemClassInfo`, `GetItemSubClassInfo`) |
| equip slot ("Chest", "Two-Hand") | `equipLoc`, `_G[equipLoc]` for the name | |
| item level | `C_Item.GetDetailedItemLevelInfo(link)` | per link (variants differ) |
| required level | `GetItemInfo` 5th return, red line on the tooltip | a "known" flag: unknown is not 0 |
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

These make "a low-level leather chest" possible. Each is computed from the item's facts and the
character's (the active one, or the list owner's saved profile for another character; missing saved
data is unknown, never zero).

| Relative fact | Values | From |
|---|---|---|
| **Level** (required level vs yours) | above yours · your level · below · far below · none | required level, `UnitLevel` |
| **Gear** (item level vs what you wear in that slot) | higher · about the same · lower · slot empty · not gear | item level, worn item levels (`ns.EquippedIlvl`, the two-hander rule kept) |
| **Class** | yours · another class only · any | classes allowed |
| **Skill** | you can use it · skill too low · profession missing · none needed | required skill, `GetProfessions` |
| **Weapon skill** | known · learnable at a trainer · not for your class | the red weapon type on the tooltip, `WEAPONS` (verified list) |
| **Profession use** | your recipes use it (skill points left) · only recipes you have not learned · none of yours · not scanned yet | `db.profMats` from the profession window |
| **Known** | already known · not known · n/a | tooltip |
| **Quest** | active · ready to turn in · finished or not in your log · not a quest item | `ns.QuestInUse`, Clean Up's facts |
| **Bag** | bigger than your smallest bag · as big · smaller · special bag | bag size, your bags |

The bands of **Level** and **Gear** are not hidden constants: they are part of the condition and shown
in it ("your level: within 5", "far below: 15 or more", "about the same: within 10 item levels"), with
those defaults, editable in the condition. This replaces `OUTDATED` and the gear proximity rule.

### 2.3 What is removed as guessing

| Today | Why it goes | Instead |
|---|---|---|
| `Kind` matching use spells by name (`Has(spellName, refNames.heal)`) | a name match is a guess | the subclass (Food & Drink, Potion, Elixir, Flask, Scroll, Bandage) and the verified spell id tables (`HEALING`, `MANA`, `RAGE`, `ENERGY`); an unmatched potion is "Potion", not "healing" |
| food vs drink by the drink spell's name | guess | the verified drink spell id; else "Food & Drink" as one |
| `MAT_USERS`: which professions use a trade goods subclass | a guess (elemental "used by all crafting") | **Profession use** from the scanned recipes only; not scanned = unknown, shown as such |
| `CLASS_ITEMS`, "quivers and ammo are the hunter's" | hand-made list | kept only as a verified list (Wowhead Forever ids, as today), named "class reagents (Bag Buddy's list)" |
| Judge's fixed places ("A fishing pole, and you don't fish" -> sell) | a verdict, not a fact | the fact stays ("tool for a profession you don't have"); what happens is a filter's choice |
| `CRAFT_GROUPS`, Crafting banking everything else | a hidden rule | a Carry filter lit for Crafting |
| Sell to vendor or auction "by kind" with no prices ("things like it sell well") | a guess | no auction price = vendor; the tooltip says "no auction price yet" |

The verified id lists (Hearthstone, camp items, gathering and crafting tools, Waylaid Crates, potion
spells) stay: checked game data with their source, not inference.

### 2.4 Text read from tooltips

Library books, supply crates and lockboxes are found by English tooltip text. They stay (no API for
them) but are marked in the code as English-only facts; on another client language the fact is
unknown, never a wrong yes.

---

## 3. Conditions: one system of axes

A filter's match is a set of **conditions**. Inside one axis the values are alternatives (OR: "Cloth or
Leather"); different axes must all hold (AND: "Leather" and "Chest" and "below your level").

| Axis | Example values | Notes |
|---|---|---|
| **Item** | one or more exact items (all variants) | |
| **Type** | the game's class / subclass tree: Armor > Leather, Consumable > Potion, Trade Goods > Herb | the game's names; a class takes all its subclasses |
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
| **Price** | vendor price below a share of your money; auction pays more than a vendor (by the scan) | `ns.AHMinGain`'s share idea |
| **Bag Buddy's lists** | Hearthstone, camp items, gathering tools, crafting tools, class reagents, Waylaid Crates, library books, lockboxes | the verified lists of 2.3, as named sets |
| **Role** | tagged Tank / Healer / Melee / Ranged by you | player tags, unchanged |

Unknown never matches (unknown facts are not positive matches and never authorise a sale or a
deletion). A filter shows how many items it holds now and how many it cannot judge yet ("3 not loaded",
"open your profession window once").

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
{ id, name, kind = "carry" | "bank" | "keep" | "send" | "sell" | "order",
  entries = { ordered: an item, or a set of conditions, each with an optional amount },
  loadouts = { quest, raid, craft }, sellTo = "best" | "vendor" | "auction", to = { recipients },
  fromBack = bool, order = "game" | "entries", default = id, defaultVersion = n }
```

- **kind** keeps the five kinds the player knows (Carry, Bank, Keep, Send, Sell, with their colours and
  pictures) and adds **Order**: only the item's position in the bags; never moved between the bags and
  the bank. Order is what puts the Hearthstone top left without any other rule, and what sorts
  everything else in the game's order (4.4).
- **loadouts**: Carry is in the bags for the lit loadouts and in the bank for the others (as today).
  Bank, Keep, Send, Sell and Order count in every loadout.
- **entries**: a filter's contents are an ordered list, each an item or a set of conditions ("Healing
  potions", "Mana potions"). The filter matches when any entry matches; the entries' order is the order
  inside the filter.
- **sellTo** (Sell only): *best price* (the auction house when the scan says it pays more by the
  margin, `SellTo` as today; no price = vendor), *vendor* or *auction*.

### 4.2 Amounts: slots, best or weakest (owner)

A Carry entry can carry an **amount in bag slots, per loadout** (not a count of items): "1 slot of
food", "1 slot of drink", "2 slots of healing potions". Two choices per entry:

- **How many slots** in each lit loadout: all of it, or 1, 2, 3, 4, 6 slots (as `ns.POCKET_AMOUNTS`).
  Stacks of one item count as merged (ceil(count / stack size)), as today.
- **Which ones: the best or the weakest.** *Best* = highest item level, then required level, then
  skill (today's order). *Weakest* = the same order reversed, so you burn the old potions while
  questing and keep the good ones for the raid: e.g. "Healing potions: Questing 2 slots, weakest;
  Dungeons 4 slots, best".

What the amount does not take (the third slot of potions when two are wanted) passes on to the next
filter that matches; if none does, it waits in the bank (as "spare" today). The selling of outdated
supplies is no longer a hidden rule: a Sell filter with Level = far below does it, visibly.

### 4.3 First match wins

An item belongs to the **first filter from the top** that matches it. That filter gives its place, its
reason ("Filter 'Supplies': one of your best 2 slots of healing potions") and its position. This
replaces the specificity rules (item beats category, a living Carry beats the put-away kinds): the
player sees and sets the priority by the order itself.

Two exceptions, both for safety:

- **Keep protects from anywhere.** An item matched by any Keep filter is never sold or thrown away,
  whatever filter owns it (as the Coffer does today). Its place comes from the first filter.
- **An amount passes the rest on** (4.2).

A filter that can never get an item because one above it takes it says so in the filter view ("Taken
by 'Supplies' above: move up?"); when something is added to a filter that a filter above already owns,
the view says so at once.

### 4.4 Sort order

- The filter list is the sort order: the first filter's items first (top left), then the next.
- Inside a filter: the entries' order; inside an entry, the **game's order** (`Less` in `Sort.lua`,
  recorded in `docs/blizzard-sort.md`: item class, then slot, item level, quality, item id, stack).
- **From the back:** filters under one divider in the list fill from the bottom right, in their list
  order (vendor items, junk). This keeps "what you need top left, what you don't bottom right" with one
  idea instead of tiers.
- **"Everything else" is a default filter**: kind Order, matches every item, last above the divider,
  sorted in the game's order. So out of the box the whole bag is tidy like the game's own sort, with
  the starter kit first. Deleting it means: items no filter matches stay where they are.
- With **zero filters** a sort does nothing, a pack does nothing, the tooltip says nothing.

### 4.5 Default filters

Made once per character, visible, editable, deletable. Six, plus the selling three:

| # | Name | Matches | Kind |
|---|---|---|---|
| 1 | Starter kit | Hearthstone; sleeping bag and the camp items of Bag Buddy's list (even if not owned yet); gathering tools of your professions | Carry, all loadouts |
| 2 | Supplies | entries: Food (1 slot), Drink (1 slot, mana users), Healing potions (Questing 2 weakest / Dungeons 4 best), Mana, rage or energy potions (same), Bandages (2 slots, with First Aid) | Carry, Questing and Dungeons |
| 3 | Quest items | Quest = active, ready | Order |
| 4 | Crafting | Profession = used by your recipes; crafting tools of your professions | Carry in Crafting (bank otherwise) |
| 5 | Can't learn yet | Level = above yours; Skill = too low | Bank |
| 6 | Everything else | every item | Order, the game's order |
| — | *from the back* | | |
| 7 | Auction | Profession = none of yours, or Known = already known (recipes), or Class = another class only; not gear; and the scan says the auction pays more | Sell, auction |
| 8 | Vendor | the same, where the auction does not pay more or there is no price | Sell, vendor |
| 9 | Junk | Quality = Poor | Sell, vendor |

Selling stays safe as today: nothing is sold without the player's click and the per-character approval
of each item type (vendor auto-sell only when turned on, only for approved types). Gear gets no default
Sell filter (vision: gear is for the player to review). Everything else the old Judge decided (outdated
supplies, small bags, items for other classes as gear) is a **suggested filter** in the "New filter"
menu, one click to add.

### 4.6 Restore defaults: in full or in part (owner)

The player may wander around and then want the defaults back without losing their own work. Each default
filter keeps its `default` id and a fingerprint of how it was made, so Bag Buddy knows its state:

- **as made** (untouched), **changed** (the player edited it), **deleted**.

"Restore defaults" (in the filter view's menu) opens a short window listing the defaults with their
state, each with a tick:

- a deleted one ticked: it comes back, at its default place among its default neighbours;
- a changed one ticked: it is put back as made (its edits go; the window says what changes);
- untouched ones: nothing to do, shown greyed;
- **the player's own filters are never touched, moved or deleted.**

Buttons: *Restore ticked*, *Restore all defaults* (every default as made, own filters kept),
*Start over* (everything as on a fresh install, own filters deleted too; asks once more).

---

## 5. The filter view (UI)

Where: Bank Buddy's right side, where the kinds' tabs and lists are today. The five tabs go: one order
cannot be split across tabs. The kinds stay as each filter's colour and picture.

```
 [+ New filter v]  [Restore defaults]               [Show: All v]
 ----------------------------------------------------------------
 = | [backpack] Starter kit           Carry  Q D C        3 items
 = | [backpack] Supplies              Carry  Q D          9 items
 v |   Food 1 . Drink 1 . Healing Q2 weak / D4 best . Mana ... . Bandages 2
 = | [lock]     Quest items           Order               7 items
 = | [backpack] Crafting              Carry  C           14 items
 = | [banker]   Can't learn yet           Bank               12 items
 = | [lines]    Everything else       Order              40 items
 ---------------------- from the back ------------------------------
 = | [gavel]    Auction               Sell                6 items
 = | [coin]     Vendor                Sell                8 items
 = | [coin]     Junk                  Sell                5 items
```

- **One row per filter** (`UI.Row`): drag handle, the kind's picture and colour stripe, the name, what
  it does with its loadouts, how many items it holds now (bags and bank). No drop slot per category.
  Rows are dragged to reorder; the "from the back" divider is dragged too.
- **A click opens the filter in place** (one open at a time): its entries as chips in a line (a
  condition entry reads "Leather . Chest . below your level", an amount "Q2 weak / D4 best"), items as
  a wrapping row of small icons (24 px, quality border); entries drag to reorder, a small x removes.
  Under them the action in one line: kind, loadouts, amounts, Sell's vendor / auction / best price,
  Send's recipients.
- **Adding:** an item dropped anywhere on a filter's row or open body asks once, with a short menu from
  the item's facts, narrowest first, at most five, only known facts: "This item", "Leather chests",
  "Leather chests below your level", "All Leather armor". The same menu on right-click of an item in
  the bags or bank: "Add to filter > ...". "+ condition" in an open filter adds an axis from a menu.
- **Preview:** the mouse on a filter row lights its items in the bags and the bank (the marks of
  `Marks.lua`), the others dim. The item tooltip says which filter owns it and why, one line.
- **Show** narrows the view to one kind for long lists; it never changes the order.
- Look: the game's art (`UI.lua` widgets, the rustic flag look of the pack screen for the header); no
  new kind of control.

The category order window (Settings > Your bags > Category order) goes: the filter list is the order.

---

## 6. What changes in the code

| Goes | Becomes |
|---|---|
| `ns.Judge`, `ns.GROUPS` as places, `ns.SORT_GROUPS`, `CRAFT_GROUPS`, `MAT_USERS` | `ns.Facts` + relative facts (`ns.Relation(f, char)`), `Conditions.lua` (pure) |
| `Pockets.lua` verdict (`PocketVerdict`, `ApplyPockets`, specificity) | `Filters.lua`: store, defaults, restore, `ns.FilterVerdict(filters, e, ctx)` first match, Keep protection, amounts best / weakest (pure) |
| `ns.Decide`'s own rules and pools | `ns.Decide` = facts -> filters -> amounts -> `SellTo` / `SendTo` (kept); unmatched = `stay`, no reason, no move |
| `SortOrder.lua`, `db.groupOrder`, the Category Order window | the filter order -> rank in `Sort.lua`, the game's `Less` inside, "from the back" -> the reverse tier |
| `PocketTab.lua` tabs, launcher, drop slots | `FilterView.lua` (section 5) |
| `db.pockets` | `db.filters[charKey]` (schema bump; no migration: the addon is not released) |

Stays: the pack and sort engines, the widget, Clean Up (its own window) and the loot swap (they read
places; their candidates come from Sell filters and junk), the auction scan and `SellTo`, Send and
cooperation, the marks, the safety rules of selling.

Every pure part gets smoke tests (`tools/smoke-test.py`): each fact and relation, each axis, first
match, Keep protection, amounts (slots, best and weakest, pass-on), "zero filters moves nothing",
"Everything else" sorts like the game, sort ranks from the filter order, the default filters on made-up
bags, restore (deleted comes back, changed resets, own filters untouched).

---

## 7. Decisions taken (owner, 2026-12-19)

1. Items no filter matches stay in their slots; the default "Everything else" filter sorts them like
   the game, so out of the box everything is tidy.
2. First match wins, with the "taken by a filter above" note.
3. The defaults of 4.5, the starter kit naming items the player may not have yet.
4. Clean Up stays its own window.
5. The kinds' tabs go: one ordered list with a "Show" chooser.
6. Amounts in bag slots per loadout, best or weakest.
7. Restore defaults in full or in part, the player's own filters kept.

---

## 8. For the owner's test (copy into `docs/before-release.md` when built)

- Fresh install (Start over): the bags sort like the game's own sort, the starter kit first, junk at
  the end from the back.
- Delete every filter: open the bags, sort, open the bank, pack: nothing moves, no tooltip line.
- Supplies: Questing carries 2 slots of the weakest healing potions, Dungeons 4 slots of the best.
- Move "Quest items" above "Supplies": the bags sort in the new order.
- Make "Low-level leather chests" (Type, Slot, Level = far below) -> Sell; a leather chest of your level
  is not in it.
- An item a filter above already owns: the view says so.
- Change "Supplies", delete "Junk", add an own filter; Restore defaults with only Junk ticked: Junk is
  back, Supplies keeps the change, the own filter is untouched.
- Selling: vendor and auction items split by the scan; nothing sold without a click.

---

## 9. How the owner reviews it (owner: "I am visual")

- Everything is built on **one new branch** (`feat/filters`, or the branch the session is given), from
  `main` as it is now (`e363002`). Nothing is merged before the owner has seen it in the game.
- **Going back** to today is always possible: `main` is not touched; not merging the branch, or
  switching the AddOns folder back to `main` (`git checkout main`), brings back the addon as it is now.
- When the branch is ready, the developer says so in one message with: what to pull, what to look at
  first, the in-game checks of section 8. Then the owner and the AI talk it through and refine.

---

## 10. Brief for the developer (paste: "Build docs/filters.md, section 10")

Build this design completely, in this order, on one branch, then report. Rules:

- Read `CLAUDE.md`, `docs/board.md` and this file first. This file overrides `docs/vision.md`'s
  "Lists" and "Packing and order" where they disagree.
- One branch (`feat/filters` or the session's branch) from `main` `e363002`. Conventional Commits, no
  version numbers, no TOC version change, stage explicit files only (never the mode-only files listed
  on the board). Push only to that branch.
- No game access: never claim anything works in game; mark new UI "not verified in game".
- Everything in the addon is English. Atlases through the fallback helpers. Every window from `UI.lua`.
- `tools/smoke-test.py` must pass after every step; add the tests of section 6 as you go.

Steps (commit after each):

1. **Facts and relations** (2): rework `ns.Facts`, add `ns.Relation`; remove the guessing of 2.3;
   the debug export lists facts and relations per item.
2. **Conditions and the filter engine** (3, 4.1-4.3): `Conditions.lua`, `Filters.lua`, `ns.Decide` on
   top. Keep the old Judge only until step 4.
3. **Sort from the filter order** (4.4): ranks, the game's `Less` inside, from the back, unfiltered
   items stay, zero filters = no moves.
4. **Defaults and restore** (4.5, 4.6), suggested filters; remove the old Judge places, pockets,
   `SortOrder.lua` and the Category Order window; schema bump.
5. **The filter view** (5) in Bank Buddy, item right-click "Add to filter", tooltip line, preview.
6. **Docs:** `docs/vision.md` (Lists, Packing and order), `CLAUDE.md` (the rule descriptions this
   replaces), `docs/before-release.md` (section 8), `docs/board.md` (the topic waits for the owner's
   test).

Done when: all six steps are committed and pushed to the branch, the smoke test passes, and a short
report says what to pull, what changed in the player's eyes, what is not verified in game, and what
was left open (with why).
