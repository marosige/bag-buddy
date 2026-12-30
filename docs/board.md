# Bag Buddy board

The one place for what is going on: the active topic, what waits for the owner's test, the backlog.
Kept current by the AI in every session (owner, 0.1.422): update it in the same commit as the change,
and at the start of a session read it first. It holds only what is open: what to test, what to decide, the
active topic and the backlog; closed topics are removed (owner, 2026-12-19: no history here; a bug the owner
finds goes in as a backlog item). Long-term design is in `docs/vision.md`.

## To test in the game

Everything that is built and that the owner has not approved in the game yet (owner, 2026-12-30: all of it here, so that none gets
lost between sessions). All of it is on `main`; outside the game it went through the smoke test only. The most important first. In brackets:
the section of `docs/before-release.md` with the exact steps; "stop N" = its short route (section 0), half an hour with one character.

**Before:** pull, close the game and start it again (new files and pictures), level Full, Settings > Your gear > Your roles,
`/console scriptErrors 1`. **Something wrong:** the number, a screenshot, `/bab debug`, Reload in its window.
**Right:** say "T5 is good": its line goes, with its text below and its steps in `docs/before-release.md`. A session that finishes something
adds its line here in the same commit, with the next free number; numbers are not used again.

What moves or deletes your things:
- [ ] **T1 Deleting, one for each click.** Clean Up: tick two worthless things, "Delete (2)", yes: the first goes, "Delete next (1)" takes the
  second. "Blocked", or nothing goes: stop and tell. (stop 2; 2)
- [ ] **T2 Packing with full bags and a full bank.** Questing: one click moves all that has room, no red "Stopped", the rest is named in
  the chat; the same click again says "Already set" or "No room". (stop 3; 6i)
- [ ] **T3 The town run.** At a capital's bank "Pack for Town" on the bar takes out all you sell and send; the steps get their checks; the
  last one packs for the road. (stops 4-6; 6j)
- [ ] **T4 The loot swap.** Bags full while looting: "Delete and loot" does one pair for each click, and never throws away what is worth more.
  (stop 8; 2, 3)
- [ ] **T5 In a fight.** Minimap button right-clicked, Shift-B at an open bank: a chat line, no "Interface action failed". (stop 9; 6k)
- [ ] **T6 Packs that are disturbed.** Change a list, loot, or walk away in the middle: no loss, no "could not be confirmed"; what Selling put
  away comes back with the next pack (`/bab parked`). (2)
- [ ] **T7 A full bag taken off or replaced.** Its things go into the other bags; with too little room nothing moves. (6d)

Auction house:
- [ ] **T8 The scan.** Fast, no stutter; after "you can leave" the prices come while you walk away. (stop 5; 2)
- [ ] **T9 The game's Sell tab in step.** The item on "Detail" is in it, with price, time and quantity, both ways; the Hearthstone works
  afterwards. (6l)
- [ ] **T10 Recommended price and time.** Sensible for a cheap material, a few cheap ones, an item that came back; never 8 hours at
  night. (6l, 6f, end of 6m)
- [ ] **T11 "Detail" and its chart.** Each price has its line, a click lists for it, your own price, a time for one item, nothing jumps or
  overlaps; the grey line under the name says why. (6f, end of 6m)
- [ ] **T12 Your own auctions.** Posted ones are on the chart; after the mailbox green (sold) or red (came back), letters stay unread. (6f)
- [ ] **T13 The auction list.** Equal stacks are one row and one post, "Best price lately", "Never seen at auction", "of the ..." kinds
  with a price of their own. (6f)
- [ ] **T14 Auction off** (Settings): no window, no scan, no auction price anywhere. (6b)
- [ ] **T15 Scans per ruleset.** Needs a character on another ruleset. (4)

Vendor, mailbox, trade:
- [ ] **T16 The vendor window.** What is new, what is approved and what a button sells is clear; "Sell approved", "Remove approval", "Undo skip",
  auto-sell. (stop 6; 2, 6b, 6f)
- [ ] **T17 Mailbox and trade.** "Fill letter" / "Fill trade" fill the right things and never touch a draft. (stop 6; 2, 6f)
- [ ] **T18 All side windows.** Beside the game's window, past the professions window; Settings > Side windows: always List or Detail; none opens
  with nothing to do. (2, 6f, 6l)

Gear:
- [ ] **T19 The gear tooltip, look again** (repaired 2026-12-30). A Mining Pick has no "Good for"; a one-hander with the staff on says "Yours,
  worn: Striking Staff" once, in short lines. (stop 1; 6h)
- [ ] **T20 The gear filters.** "Gear compared to mine: not for my roles" on the Sell list, gear by role on any list. (6h)

Bags, bank, lists:
- [ ] **T21 The lists.** Quantity, move to, take off, dragging, groups, send lists, Reset to defaults; Sort Bags follows their order. (6n;
  Waylaid Crates: end of 2)
- [ ] **T22 PvP and battlegrounds.** The sixth option, the warnings in a queue and in a battleground, Marks of Honor in the bank. Old lists need
  Settings > Lists > Reset to defaults. (6m)
- [ ] **T23 Bank Buddy.** One search over bank and bags, the narrower bank part, nothing cut off, the game's own window back as it was. (6f, 3)
- [ ] **T24 The saved bank.** Shift-B away from a bank: at the left, padlock, search; an item of it can be put on a list. (stop 7; 3, 6d)
- [ ] **T25 B and Shift-B.** One closes the other, closing leaves all shut; after reload and in a fight too. (2, 3)
- [ ] **T26 Slots, bag window, bag bar.** Empty slots show their bag, the bag slots' row, the free count, moved windows stay. (6d, 3)
- [ ] **T27 Highlight on hover.** Only what the mouse is on lights; off in Settings. (6f)
- [ ] **T28 Clean Up's two views.** "To list...", "Keep", "Delete" on a row; one by one; Make Room remembers its ticks. (2)
- [ ] **T29 Icons.** Bank Buddy's chest without a face, the darker backpack, the icon window. (3)
- [ ] **T30 One answer everywhere.** Tooltip, mark, pack, sort, vendor and widget say the same of an item, also after a reload. (5)

Widget, settings:
- [ ] **T31 The widget's lines and colours.** The right thing at the right place, most urgent first, quiet while questing. (6g, 6c, 3)
- [ ] **T32 Settings and the three levels.** One scrolling page; Light and Full at once, Make Room after a reload, each with its own lists. (6e)
- [ ] **T33 Light.** Its simple lists, "Move to bank", its sort. (6n, 6e)
- [ ] **T34 Developer Options.** Debug export, List calculations. (6)

## To decide (owner)

Asked and not answered yet, or to be decided after trying. A session does not decide these itself.
- **D1 One option in Bank Buddy instead of Selling and Sending:** decided how (owner, 2026-12-31; backlog 4), not started: the owner tests
  first and says when. Proposal still to confirm: with things to send and nothing to sell its name is "Mail".
- **D2 The town run:** is the auction house before the vendor right on a scan day; is a day the right age for a new scan; should "Auction sell"
  get a click of its own. (After T3.)
- **D3 Left town still packed for Selling:** from how many auction goods on is that a warning, and how urgent. (Backlog 4.)
- **D4 The widget's thresholds:** few free slots at 4, over at 7; supplies grey under 40 %, orange at 20 %. (After T31.)
- **D5 Outgrown gear on the default Sell list?** Now left alone. (After T19.)
- **D6 Gear to your other characters by its stats?** Now only by your own role tags. (After T19, T20.)
- **D7 Where do vendor items go at the bank without a sell run?** The owner's note was unclear.
- **D8 The junk threshold, and the left end of the bag bar.** (Backlog 5.)

## Rules

These bind every session (from the earlier sessions, owner):
- One active topic until the owner has tried it in the game and approved it. New requests go to the
  backlog, not into the work. When nothing is active, offer the next topic as a menu.
- No push, merge, branch change or git config change without an explicit ask. Stage explicit files
  only. (`core.fileMode` is false in the owner's checkout since 2026-12-19, so permission changes
  no longer show; a fresh clone does not have that.)
- Never claim in-game verification. Never invent prices. Do not lower safety or evidence thresholds.
- Never write a workplace, brand, abbreviation or account-derived name into files, commits, branch
  names or replies (also not the names of automatically named branches or work folders). Never print
  the SavedVariables account path.
- No Co-authored-by trailer in commits (owner's earlier instruction; confirm if in doubt).
- Quest and loot items gained on the way are not "irregular". Nothing is deleted, sold, sent or
  auctioned without the player's click.
- Versions: the TOC version changes only on `main` at a release. Topic branches are `feat/<topic>` or
  `fix/<topic>`; commit messages are Conventional Commits; no version numbers in either (owner, 2026-12-18).
  The `0.1.x` numbers in this board are the old commits' names; new rows name the topic or branch.
- Everything in the addon and its docs is English; the owner writes Hungarian in chat.

## Active topic

**None in development** (2026-12-30). All that is built is on `main`, no topic branch is open. The next topic is D1, when the owner says so;
what the owner finds while testing goes first.

## What waits for the test, in detail

The background of the list on top, topic by topic.

**The widget's texts and colours** (T31; owner, 2026-12-22, started from the phone; on `main`). Its real lines were drawn for every
situation. Fixed: at the window that frees the room it says what to do there (was "Bags full: make room"), "Vendor sell: few free
slots" (W1), the bar keeps "Sell at auction: N items" without the price note, the library books you carry come first. Chosen and
built: colours by urgency with a light red (W2), lines at the top (W3), no growing when the bar says it all (W4). Then when it says
what, in Full and in Light (owner, 2026-12-22): the order of urgency, Light's own lines, the pack as a click at the bank, nothing about
a full bank or what a pack left behind, no vendor or bank in a dungeon, no blinking at the edge, no "..." (`docs/vision.md` "The
widget"). Tests: `docs/before-release.md` 6g.

**Checked against the game's own files** (T1, T4; 2026-12-29, while the owner was away; on `main`). Every function, event, window part,
picture, text and city number the addon uses was looked up in Forever's own interface source and data tables. Found and repaired:
- **Deleting would have been blocked.** The game deletes only inside a click, one item for each click; Clean Up and the loot swap did it
  from a timer, several for one click. Now: asked once, the yes deletes the first, "Delete next (N)" one more for each click; the loot
  swap does one pair for each click.
- The loot swap measured the loot by its auction price but what it threw away by the vendor's only, and "of the ..." items by their
  number: it could tick a good green for a worse one. Both are measured alike now, by their own names.
- The trash can on throw-away items is not among Forever's pictures (a red cross stood there): now the one of the game's delete button.
- Two camps with a vendor were never recognised (their names end in a space in the game); a spell you learn did not refresh what you can use.
Not to be seen in files, only in the game: whether something is refused while fighting, and how it all looks. **To do, owner:** stops 2
and 8 of the short route.

**No "Interface action failed" in a fight** (T5; 2026-12-29, made while the owner was on the phone; the backlog's "possible" one at the bank was
real). The game refuses an addon opening or closing its panels in combat. Three places asked it all the same: Shift-B or the bank's bag on the bar at an
open bank, choosing another character there, and opening the settings (that call is marked as restricted in the game's own
documentation, without saying when). Now a chat line says it. **To do, owner:**
`docs/before-release.md` 6k.

**The town run** (T3; 2026-12-29, made while the owner was away; on `main`). Selling, auctioning and sending
in one: one click at the bank takes all of it out, then the list by your bags is a checklist (scan, auction house, vendor, mailbox, bank
again) with a check for what is done and a box to leave a step out ("not now"). The bar says the next step. Design: `docs/vision.md`
"The town run". Tried on random bags and banks outside the game only. **To do, owner: try it in the game**, `docs/before-release.md`
6j. Open, to decide after using it: is the auction house before the vendor right on a scan day; is a day the right age for a new scan; should
Bank Buddy get an option for it (it marks none after this pack); "Auction sell" still has no click of its own.

**Packing with full bags and a full bank** (T2; 2026-12-29, made while the owner was on the phone; on `main`). A full side stops nothing any more: a pack moves all that has room, then says how many items stay, of what and why. In a
full bank the things a vendor takes make way for what belongs there; where room is short, half stacks are put together first,
also from the bags onto the bank's; one click does it all. The number on an option is what a click can do, its tooltip says how many more
have no room. Also found: Selling put useful things into the bank beside empty bag slots, because it counted the slots a loadout
keeps free as full. Tried on thousands of random full bags and banks outside the game, nothing in it yet. **To do, owner: test it in
the game**, `docs/before-release.md` 6i.

**Gear: what it is good for, better or worse than mine** (T19, T20; owner, 2026-12-28; on `main`). The tooltip names the roles an item
suits (tank, healer, caster, melee, ranged) and holds it against the best you own for each role of yours, also in the bank;
"better" / "worse" only when it is clear. New filters: gear by role, and "Gear compared to mine" with "not for my roles" for the
Sell list. Settings > Your gear: on or off, your roles. Design: `docs/vision.md` "Gear", `docs/lists.md`. **To do, owner: test
it in the game** (nothing of it was tried there yet), step by step in `docs/before-release.md` 6h; first pick your roles in
Settings > Your gear, and restart the game after the pull. Open, to decide after using it: sending gear to your other characters
by its stats (now only by your own role tags).
First try (owner, 2026-12-30, a Mining Pick with a staff on): held against a Skinning Knife, twice, never against the staff, and oddly wrapped.
Repaired: tools are no gear, a weapon is held against the one you use whatever its hands, each thing of yours is named once, short lines.
**To do, owner: look again**, the second line of 6h.

**The auction window with the game's Sell tab** (T9, T10; 2026-12-28; on `main`):
- Recommended price: with a tiny deposit it waits for more (the middle price of what is up, a fifth over the cheap ones at most;
  not on a day far over your average); a few pieces up far under your
  average are passed over. Recommended time: no 8 hours at night.
- The item on "Detail" is also in the game's Sell tab, price, time and quantity filled, both ways; another addon's page is left
  alone. A new file: restart the game.
- The auction window looks like the game's Sell tab (wider); the other side windows are unchanged.
- Settings > Side windows: each window opens as left, or always List / Detail.
Tests: `docs/before-release.md` 6l.

**PvP and battlegrounds** (T22; 2026-12-28; on `main`):
- A sixth pack option, "PvP": your supplies, the Swiftness Potion, the bound Free Action Potion and each battleground's own
  food and bandages. No elixirs, oils or explosives.
- Marks of Honor and the battleground items have their own categories ("Battlegrounds") and are on the default Bank list.
- Lists you already have do not get them: Settings > Lists > Reset to defaults, or add them by hand.
- A Swiftness Potion now waits in the bank while you quest (it is on the PvP list only).
- The widget warns in a battleground when your bags are not packed for PvP, and while you queue for one it asks you to pack.
- Card: the grey line under the name says why on mouse-over; "Add to list to avoid auction"; Post is as wide as Skip.
Tests: `docs/before-release.md` 6m.

**One search in Bank Buddy, the saved bank's look, the side windows** (T10-T13, T16-T18, T23, T24, T27; 2026-12-26/27; on `main`):
- Side windows: underlined head sections, "List" / "Detail" tabs on a darker ground,
  "Remove approval" and "Sell approved" on the vendor's "Detail", no buttons on the vendor list's rows, a group of the
  Sell list can say vendor only or auction only, a "Best price lately" section, your own price on the auction's "Detail". Each
  price on the card has its line's colour on the chart and can be clicked to list for it, the last one is your own price; the item's description is only its tooltip, the chart has its
  room, and a price very far off stands over a "/////" break; "Cheap average now" is a "List for" setting too; the vendor, mail and trade windows have the same card. What no scan ever saw has a section of its own.
- Scan prices of "of the ..." kinds are kept apart (by whole name); they need a new scan.
- One search in the middle of a band over the bank and your bags, at the bank and away. The saved bank says so with a padlock
  and "Your bank as you last saw it" left of the search. The bank's part is narrower (check at a banker: nothing cut off or
  overlapping at its left edge, the bag slots row, and after closing the bank).
- Shift-B opens the saved bank on the left again, where a banker's window stands, unless you dragged it (owner, 2026-12-27: it opened
  some 500 to the right, "Nothing moved"). It had kept the place the bank last had at a banker.
- The bank's Filters button is gone, with its gear highlighting and the dungeon gear review; the roles of your characters
  moved to the Send list's "Goes to" menu.
- Side windows: "Default settings" is short (auction: three lines and a button; vendor: a button), the bank's stone behind
  the head, no summary over the auction's own settings, auto-sell also on the Settings page ("Vendor"), banded section names, as tall as the list. Row buttons top right, a price chart one by one.
- Only what the mouse is on lights: a list's banner, a list's card, a slot, a pack option. Settings > Your items >
  "Highlight on hover" turns it off; while something is lit, no item has a quality or quest frame of its own.
- Vendor, mailbox and trade do not open with nothing to do; Developer Options > "Always open side windows".
- Auction: no approvals any more (owner, 2026-12-27): "Post" only on "Detail"; the list says what each is meant to go for at the default price. No
  auto-posting: the game wants a click for each auction. "Detail" says how many are for sale now, beside the name.
- Auction: the chart shows each scan's cheapest price (a faint line down from its dot) and how many were up (grey bars at the
  foot); "for sale now" says many or few against the days before. Only from new scans on; the recommended price does not use it yet.
- Auction: one odd scan (a schematic at 1g 28s among days at 15s) no longer becomes the usual price: the days are measured
  against the middle one of the last five scans; the chart keeps such a day at its edge, grey, "not counted".
- Your own auctions: every post is kept (also by hand in the Sell window), the mailbox says what sold, on the chart in green and
  red; the recommended price goes 5% under a price that came back, 5% over one that sold with no other there. Auctions posted
  before this are not known. A new file: the game is to be started again, a reload is not enough.
- What you look up at the auction house (also in the game's own window) is kept as today's price of that item, one a day. The
  vendor, auction, mail and trade pages are a little wider.
- The cards show "Auction pays", the price vendor or auction is decided by; the chart no longer jumps while the cheapest is looked up.
- Auction list: equal items (stacks or two of the same sword) are one row and one post. A list row opens "One by one" (no buttons on it).
- Your own price: the card's icon (or a row, dragged) picks the item up for the game's Sell window.
- Recommended price: 1 copper under the cheapest auction there is now, when that is not under the average (owner: it took
  the price down needlessly).
- One by one: the arrows and "Skip for now" take equal stacks of an item as one, and the order holds for the visit.
- Auction: the average is a true "Weighted average" with today in it (recent days count more); the price modes of that
  name list at exactly that number.
- A recipe you learned keeps its materials "mine" (the vial); the default Crafting list takes your professions' materials.
Tests: `docs/before-release.md`. Auction posting was tried by the owner and works.

**Clean Up and the bar's bag** (T26, T28; owner, 2026-12-25; on `main`). Clean Up has the two views and two row buttons in Full and
Light, remembered ticks in Make Room; no Keep button. The bar's bag shows the free slots on its icon (the Free slots setting),
not in its tooltip. Tests: `docs/before-release.md`.

**B is the bags, Shift-B the bank** (T25; owner, 2026-12-25; on `main`). One window at a time, closing leaves all shut; the
Make Room card says what it does. Tests: `docs/before-release.md`.

**Bank Buddy's chest has no face** (T29; owner, 2026-12-25; on `main`): picked over smiling and dot eyes. New textures:
restart the game, then look at the bar and the windows' round icon.

**The companion windows, one design** (T16-T18; owner, 2026-12-22; on `main`, pushed at once). Built, nothing tried in the game; the tests are
in `docs/before-release.md` 6f, the design in `docs/ui.md` ("One page for all of them"):
- Vendor, auction house, mailbox and trade are one page (`SidePage.lua`): a line and a gear on top, a list with ticks, a card about the
  item you look at, one main button. The request review and the loot swap have the same bands and rows.
- New: the button on "Detail" sells or posts the one you look at; auctions worth waiting for start unticked; mail and trade items can be left out one by
  one; an empty window is small.
- Repaired on the way: an auction the game never answered blocked every later post, and each post brought the skipped items back.

**The settings page and the three levels' names** (T32, T33; owner, 2026-12-22; on `main`, pushed at once). Built, nothing tried in the game;
the tests are in `docs/before-release.md` 6e:
- The page scrolls as a whole: how much Bag Buddy does (three cards with what each can do), the settings of the level picked,
  Developer Options.
- The levels are named Make Room (only the Clean Up window and the loot swap), Light and Full (owner, 2026-12-22); Light was Enchanted
  Bag, then "Standard" for a day (owner: people would use that, the goal is Full). The names are in one place, `ns.LEVELS`.
- Light now shows the auction settings too: its scan and tooltip prices run there and could not be turned off.
- Repaired on the way: Full > Make Room > Light kept Full's lists; next to another bag addon every level took over as Full.

**Slots, bags and the saved bank** (T7, T24, T26; owner, 2026-12-22; on `main`, pushed at once as the owner asked for these). Built, nothing tried
in the game; the tests are in `docs/before-release.md` 6d:
- Every empty slot has the game's look: the icon of the bag it lies in as a shade (your bags, reagent bag, keys, bank, saved bank).
- A click on a bag slot in the windows lifts the bag, as a drag does; the bag bar still wants a drag.
- A full bag can be taken off or replaced again (broken since 0.1.360: the game takes the bag back before Bag Buddy saw the drop).
- An item of the saved bank comes to the mouse away from a banker, for the lists only; anywhere else a red line says a bank is needed.

**Where the rest stands** (2026-12-22; T6, T8, T14, T31). Approved by the owner: the three levels, the
quest series categories, the safety review and the debug export gaps (a bug ticket comes for anything wrong). Built and **not yet
tried in the game:** the price advice (posting works), the Auction switch, the quiet
widget (empty bar opens its list; supplies grey under 40 %, orange at 20 %), the free count on the bag's icon, the darker icons with
Bank Buddy's new chest (a new texture needs a game restart), and "no old logic, speed" (fast auction scan, 12 checked moves at once,
decisions once a frame: `docs/before-release.md`, section 2). Next: the owner tries them and says what is wrong.

**Dumb MVP: the lists are the rules** (T21; owner, 2026-12-19; on `main`). "A dumb MVP, and
build the filter logic from there": nothing built in that the player cannot see on a list.
- **Carry** lists (several, in an order; lit for Questing, Dungeons & Raids, Crafting, PvP): the order of the lists and of what
  is on them is the order of the bags.
- **A list looks like a small bag** (owner, 2026-12-20: the rows looked "like a Windows 98 menu"): a card, its name on
  top, its contents as item slots in the order of the bags. A category is a pile, its number of bag slots in the corner.
  Drag a slot to reorder it or onto another list, drag a list's title to move the list; a click on a slot: how many,
  move to, take off. An empty slot takes an item, a click on it picks a category. A click
  on the title folds, the gear (or a right click) renames, moves, deletes. "New list" under the last one.
- **Bank**, **Sell**: one plain list each, no title. **Send**: a list per person ("Send to someone new...", "Choose who").
- **The filters** (owner, 2026-12-20; `docs/lists.md`): what it is (family, category, type) and which of them (my level /
  below / above, my professions, my class, active / old quest items...), how many stacks of any item or filter, the
  narrower entry decides. No hidden rule: what is on no list is left where it is. The default lists and why they hold
  what they hold are in `docs/lists.md` too. Settings > Lists > "Reset to defaults" makes them again.
- Quest items whose quest is done are on the Sell list: marked to throw away, until you move one, or all, to the Bank list.
- Bank Buddy's home: the Packing tab on top, its header made like an open list's heading, the pictures under it with no
  backing; the kinds' tabs and flags under it after a gap. Not verified in game.
- Groups (named lines) in the Bank and Sell lists, a drop line between slots instead of a lit slot, the fit badges in the
  menus, "Quantity" for how many. Not verified in game.
- The header of a tab has no picture any more (the tab beside it has it): its name, one line, its colour at the edge.
- The back of the bags, from the back: junk to a vendor, junk for the auction house, what is sent, the bank.
- Open: when going to the bank without a sell run, where do vendor items go (owner's note unclear).
- Open: whether gear below your level (outgrown gear) belongs on the default Sell list. Now: left alone, the player drops it there. Owner,
  2026-12-29: it stays so for now; decide after trying "better or worse than mine" in the game (`docs/before-release.md` 6h).
Not verified in game: all of it, above all the menus (submenus with ticks and radio buttons, their tooltips), the small
pictures in the slots' corner, "Requires <profession>" read from tooltips, `GetItemSubClassInfo` for the weapon types.
The old single filter list (`feat/filters`, never accepted) is deleted.
After the MVP (backlog, one at a time): the game's own sort for the unlisted.

## Backlog

### 1. Filters as the only model (the big first topic, design first)
Owner's idea: today two logics sort the bags (an order of items, and the addon deciding each item's
category, overridden by filters). Make the filters the single source of truth.
- **One model.** A few understandable default filters (not many: too many overwhelm the player), all
  visible in the filter view, editable and deletable. With zero filters, and every place emptied, the game
  behaves as without Bag Buddy: icons and the bank are there, nothing is moved or fixed automatically.
- **The order of the filters is the sort order**, changed in the filter view (e.g. Hearthstone always at the
  top: put it in the top filter). Items can be moved inside a filter too (health potions, then mana
  potions), and filters among themselves.
- **Item facts first.** What the addon knows of an item must be reworked: stop guessing, use only what the
  game gives. Think through every kind of item, its categories and how they are filtered, including
  level and gear relative to the player: a chest vs a leather chest; low-gear, low-level, high-level and
  own-level leather chest; all covered together, cleverly.
- **The filter UI is redesigned.** Today every category waits with a big drop icon, which makes the lists
  far too long. A better UX is left to the AI to design; the owner tests and refines.
- **Folds in** (old group 2, packages, lists and rules): lists creating and working, how a deleted default
  package returns, the open package decisions (Camp, profession and gathering packages, quantity of one
  item, category-vs-Carry-slot precedence, free bag space), the MVP package rules not built, gear rules
  and filters. Decisions are made again under the new model, not before it.
- **Next step:** the owner tries the lists and filters in the game (T20, T21); what is left of this topic is decided
  then. (`docs/filters.md` is the rejected rule builder's design.)

### 2. Companion windows (built; T16-T18)
- **Rule (owner, 2026-12-19):** the game's own windows at vendor, auction house, trade and mailbox are not
  changed. Only the bag and the bank (our own look, the addon is built on them) are the exception;
  everything else is a separate window beside the game's.

- **The vendor window is hard to read (owner, 2026-12-24, seen in game).** It does not say what the ticked "New: your click
  approves them" line is, whether "Approve & sell" takes everything ticked (both sections), or whether "Sell this" approves
  that kind too. The texts and the small top line are rewritten ("Sell & approve N items", "Sell approved"; T16).
- **Two views in every companion window** (owner, 2026-12-25), two tabs that are almost two separate UIs:
  go through the list, or one item at a time. The list with a card under it and two sell buttons misleads. Vendor, auction
  house, mailbox and trade are built alike (`SidePage.lua`), so it concerns all of them. Built for all four
  (vendor, auction house, mailbox, trade; 2026-12-25), not tried in the game.

### 3. Packing engine (bugs stay valid, the rest waits for 1)
- **Counts that look wrong (unconfirmed).** A swap pair counted as two, a "Move items" 2/2 then 3/3. Needs
  a run with `/bab debug` after.

- **A sort can leave an ordinary item in a bag assigned to quest items while there is room elsewhere** (found 2026-12-30 by the smoke test with
  seed 53, `python3 tools/smoke-test.py 53`; not new). Nothing is lost, only the place is wrong; not looked into yet.

### 4. The widget (after 1)
- **The thresholds** (few free slots at 4, over again at 7; supplies grey under 40 %, orange at 20 %; 8 items for the bank): guesses, to
  tune after trying. (The rest of the state logic is in the town run.)
- **Left town still packed for Selling, nothing said** (owner, 2026-12-27). Packed for Selling in Thunder Bluff, used the
  Hearthstone, and the widget did not say the bags were still packed for Selling. All the questing things may have fitted, so
  nothing needed was left behind; but a lot of auction goods came along, and that alone deserves at least a warning. In the code: "Packed for
  Selling: back to a bank" is said only when something of yours was left in the bank (`left` in `ns.WidgetTasks`).
  To decide: from how many auction goods on, and how urgent it looks.

- **One option in Bank Buddy instead of Selling and Sending** (owner, 2026-12-30: "Pack for Town can only be started from the widget, there is
  no button for it at the bank"). The next topic, once the owner has tested.
  - The name says what the click does (owner, 2026-12-31: "Town" is not clear to everyone, and many never send anything): **"Sell"** when no Send
    list has a person picked, or there is nothing to send them; **"Sell & Mail"** when there is. The same option in the same place.
  - "To send" counts your bags and the bank, away from the bank as last seen. What is on a Send list with nobody picked is not
    "to send": the pack leaves it where it is.
  - The widget, the pack's status line and the warnings use the same names, so "Town", "Selling" and "Sending" go there too.
  - Outside a capital it works as well: it takes out what you sell and send together, without the list of steps.
  - A step can still be left out in the widget's list.
  - Where: `SELL`, `MAIL`, `PACK_GRID`, `ns.PackStatusText` in `BankBuddy.lua`; `TOWN_PACK`, `PACKED_FOR_TOWN`, `ns.TownRun` in `Widget.lua` (a run
    in a capital only); the action `town` in `Bank.lua` (it exists; `ns.PackMoveCount` does not know it yet). `docs/vision.md` names the two
    options in several places: change them with it.

### 5. Bank Buddy window (after 1)
- **Decision: junk threshold** (what counts as worthless, as a share of your money; never auto-delete).
- **Decision: bag and bank bar, left end** (default WoW bag icon, not movable; do not guess).
- **Filter detail view in the rustic look** (folds into the filter UI of topic 1).
- **Layout and pages, later.**

### 6. Bag icons
- **Automatic "Your bags" icon** (best or largest bag, "automatic" and `Reset to best`, facts from the game
  only; open: a character with no bag, old choices).

### 7. Auction scan and selling (owner, 2026-12-21; on `main`)
- **Built, not verified in game:** the auction window shows the usual and today's auction price, the vendor price, what it would be
  listed for (the choices of `ns.AH_PRICE_MODES`), the deposit and how long to wait. The Auction switch in Settings.
  The vendor window stays away when there is nothing to sell.
- The Sell page has no Vendor / Auction tabs any more (owner, 2026-12-27): those settings are in the vendor and auction
  windows and on the Settings page.
- **Open:** (posting works, tried by the owner) whether one Post click per auction is smooth enough (bulk selling, if the game has it, is not used).
- **A scan stood long at single percents between 50% and 80%** (over 2 minutes): that was the pricing, at the auction
  house. It runs after the reading, away from it; closed once the owner has seen it.

### 8. Safety and tooling
- **Debug export:** closed three of its six gaps (the runs as they ended, the vendor window's ticks, the
  last loot swap over a reload); left open on purpose: the single auctions, Questie's own data, other characters' decisions.
- **Wowhead re-check now and then (owner):** `docs/wowhead-check.md` says how; `MaterialSkills.lua` (material skill ranges, Forever) is from 2026-12-20. Not verified in game: the lists' materials fit.
- **`ai-project-seed`:** push failed with a 403; waits for the debug feature to settle; not touched here.

### 9. Just before the release
- **The widget's texts, a serious review** (`docs/before-release.md` section 8).

### 10. Asking for items by mail (later, not MVP; owner, 2026-12-25: wants it in the future)
- "Ask for items" (a request letter for gear and materials), reviewing a received request and the accepted
  requests. Built (`Cooperation.lua`, `Mail.lua`), switched off with `ns.REQUESTS = false`; never tried in the game.

### 11. The recommended price and time, the rest of it (owner, 2026-12-25)
- After some days of scans that counted the pieces (since 2026-12-27): many up against the usual -> just under the cheapest; few up ->
  hold the average (`ns.UsualSupply`, `ns.SupplyNow`; they only show for now).
- "Later is better": waiting for a better price is measured on 7 scans only; measure again with more of them.
- Recommended time: with 10-20 closed auctions of yours, by how long yours took to sell. None was in the saved file on 2026-12-27:
  check after the next posts that they are recorded.

### 12. Approvals at the auction house (maybe later; owner, 2026-12-27)
- Taken out: every item was looked at one by one or posted at the recommended price anyway. If they come back, think first
  about what they are for. They were a least price for each kind (commit `fd1a64b` has a first version).

## How to keep this board

- A new request: add it to the group it belongs to, else a new group; say so in chat in one line.
- Something finished: its line in "To test in the game", its text under "in detail", its steps in `docs/before-release.md`.
- The owner's approval in the game: remove all three. A question the owner answered: out of "To decide", into `docs/vision.md`.
  Closed topics are not kept.
- Update the active topic when it changes hands (end of session included).
