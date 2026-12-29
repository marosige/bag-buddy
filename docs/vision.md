# Bag Buddy - the vision (the main rule)

Owner's brief, 0.1.213. **This overrides every older rule** in `CLAUDE.md`, `docs/design.md` and
`docs/ui.md` where they disagree. Nothing is kept for its own sake from the "sorting bag addon" Bag
Buddy started as: old settings and logic that do not serve this go.

## The idea
Bag Buddy gives the player useful defaults and concise choices without a deep settings tree. It
proposes and organizes, but the player decides when to act. Questing, raiding and crafting are the
built-in ways to pack.

It is published for other players, so it is not tailored to the owner: each player sets it up for
themselves, with few settings. The fun ways to say what you want (pockets, the loot swap, the clean
up) are better than a deep settings tree.

Not a second Bagnon: no lockable slots (in no mode: they are not part of this logic), no sort that
copies the game's. Who wants that uses Bagnon.

## Three levels of one addon (owner, 2026-12-21, named again 2026-12-22)
How much Bag Buddy does is the player's choice. All three are Bag Buddy; each adds to the one before it. The player sees the
names **Make Room**, **Light** and **Full** (`ns.LEVELS`); the code's keys are older (`sidekick`, `enchanted`, `full`).
Full is the goal (owner, 2026-12-22): the middle level's name must not sound like the one to use, as "Standard" did.
- **Make Room** (with the game's bags or any bag addon; next to another bag addon it is on by itself): only the Clean Up window
  (minimap button) and the loot swap. No automatic selling, sorting or locks; you set your bags up yourself.
- **Light**: Bag Buddy runs the bags and the bank with simple lists: sorting, locked slots, a move to the bank, grey items sold
  at a vendor by themselves, the to-do list, auction prices.
- **Full** (the default): the detailed lists: packing for every adventure, selling and sending, auction or vendor by price.
  Packing, sorting, sending and deleting happen on your press, never automatically. Only vendor auto-sell is an exception,
  explicitly enabled and limited to items approved by this character that are still marked for the vendor.
  Unknown items are never pre-approved. A manual vendor sale first shows the exact stacks; only a
  confirmed first sale adds an item type to a revocable character-specific list. Changes, locked
  stacks, uncertain protection or an unconfirmed outcome stop the queue. Clean Up uses the same
  approval path. Never send or accept a trade automatically.

Between Light and Full the change is at once, and each keeps its own lists; to or from Make Room it takes a reload, which the player
presses. Another bag addon is only turned off after a question.

## Windows and local controls
The bags and the bank are Bag Buddy's own experiences; Bank Buddy is the main hub. The widget is
also ours. Elsewhere, including the mailbox, vendor, auction house and trade, leave the
game's window and controls untouched. Open a separate native-looking companion beside its host,
on the side with room, fitted to the screen. The mailbox's open-letter window counts as part of the
host's occupied area; request review is a reversible subview rather than a second overlapping panel.
So does every window the game has laid out beside it (owner, 0.1.380: the professions window opened
with K at the mailbox went under ours): the companion goes past them; with no room left it steps aside
(its work stops, it was not closed) and comes back when that window closes.
The companion closes and stops its work when the host closes (including Escape and leaving the NPC);
reopening the host opens it again. Settings for that place
belong in its companion, behind the gear at its top right, not duplicated in global settings. Use events and bounded work, not
continuous polling.
Vendor, auction house, mailbox and trade are built on one page (owner, 2026-12-22, `docs/ui.md` "One page for all of them"): one
line about the place, a list with ticks, a card about the item you look at, what the ticks come to and one main button.

## Where the settings are (owner, 0.1.406; the page made again 2026-12-22)
Bag Buddy's settings are one page in the game's own options, Options > AddOns > Bag Buddy. It scrolls as a whole (owner: a part
that scrolls beneath the level picker is bad UX), in this order: how much Bag Buddy does (three cards, each with what it can do),
the settings of the level picked and nothing else, Developer Options. Clean Up is a window of its own and has no tabs, so there is
no passage between the two. The minimap button's left click opens Clean Up (a second click closes it) and its right
click opens the settings; `/bab` opens Clean Up and `/bab options` the settings.

## One brain for all your characters
Every character can contribute its class, level and professions to its remembered profile. Do not
read talents. From then on the remembered information can be used by that player's characters.

**Collections and sending**: keep materials for the future in the bank. Send lists can target
characters or friends; at the mailbox, a button fills a letter and the player presses Send. Character
profiles may carry several explicitly selected roles; broader collection remains planned.
Only a suitable empty send draft may be filled; a reply or an ambiguous reply state is protected.
An explicit new send draft is not blocked by a reply identifier retained by the client.

## Packing and order
- Two orders: what you need (top left) and what you do not (bottom right). Your own category order.
- Where (owner, 0.1.408; the Packing tab of 0.1.376 is gone): the category order is a row in Settings,
  Your bags > Category order (a Change button opens its window), the same for all your characters. The
  bag slots for each consumable group are set on the Carry lists, per character (below); there is no
  loadout picker, free-space or amount page any more.
- Consumables (potions, food, drink): the best you have, in N slots. A Carry list holds a category as
  all of it or as 1, 2, 3, 4 or 6 slots (the number sits small in the category's picture; a click on
  the row changes it). When several Carry lists lit for a loadout ask for the same category, the larger
  number counts, never the sum. A slot rule is no verdict about an item: a list that names the item or
  the category outright (Bank, Keep, Send, Sell, or a Carry list with all of it) decides first.
- Default packages (owner, 0.1.408): every character starts with two Carry lists, *Supplies* (lit for
  Questing and Dungeons & Raids: 1 food, 1 drink for a class that uses mana, 2 bandages, 2 healing
  potions, 2 mana, rage or energy potions) and *Dungeon supplies* (lit for Dungeons & Raids: 4 healing
  and 4 power potions), so Questing carries 2 healing and Dungeons & Raids 4. They are made once; a list
  the player deletes does not return by itself, and nothing the player made is touched. Settings > Lists >
  *Reset to defaults* makes all the default lists again. Not made yet, waiting for the owner: the Camp package, the profession and
  gathering packages, quantities for a single item, and the free bag space.
- Loadouts (Questing, Dungeons & Raids, Crafting): Questing and Dungeons & Raids have a free-space
  target, a percentage of ordinary bag slots (20 % and 10 %, no setting in 0.1.408), for Pack Bags;
  Crafting has no such target. The target
  limits items taken from the bank, but cannot guarantee space when carried items already fill it.
  The bank's free count is actually empty slots; its tooltip separately estimates space after selling.
  Free slots on the windows' icons (owner, 0.1.369; the bag window's: Settings > Your bags > Free slots, its look or none): the bag
  window's icon your bags only, Bank Buddy's icon your own bank only (its bought tabs, never the
  warband bank), live at the bank, grey as last seen away from it, none when never seen. Two looks:
  the game's "(27)" at the icon's foot, or Bag Buddy's bare "27" in its bottom right corner.
  Full bags or a full bank stop nothing (owner's board, 2026-12-29): a pack moves all that has room and says how many items stay, of
  what and why. Where room is short it puts half stacks together first, and in a full bank what a vendor takes makes way for what
  belongs there. The number on an option is what a click can do; what has no room is said apart, in its tooltip.
  Questing and Crafting take eligible vendor items along if space permits. Bag Buddy lives mostly in
  the bank: the usual run starts at a bank (pack), then a vendor (sell), then out.

## The bag window (Light and Full)
- Only the combined backpack. It opens bottom right above the bag icon, as in vanilla on a 4:3
  screen. Movable by its title, no lock (owner, 0.1.368); Settings > On your screen > Moved windows puts it back.
- Header as the game draws a bag's (owner, 0.1.368): the icon top left, the name **Bag Buddy** top
  centre in the game's own font and colour (not changeable: it is the addon's small advert), a gear
  for the settings left of the X. No strip of icons and no menus: the loadout, Clean Up and your bank
  are Bank Buddy's and the bag bar's work.
- Beside the search box, in the place of the game's cleanup button: **Sort Bags** in the game's own
  look, Bag Buddy's sort of the bags only (bank open or not), and **Clean Up** left of it, which
  opens the Clean Up window (what you can throw away or sell to make room; nothing goes until you
  choose). The search box ends left of them.
- The icon: Bag Buddy's (default), the game's backpack, your best bag, any bag of the game, any icon
  of the game; a click on the icon picks it. (Built in 0.1.354.)
- Under your bags (owner, 0.1.383: "show them as Bank Buddy shows them"): your bags' slots in a row
  under the bank's divider line, as in Bank Buddy, the keyring at the end of the row (only where the
  game has one). Settings > Your bags > "Bag slots", on by default. Drag a bag off, drop one on, hover
  for the blue light. The keyring shows or hides your keys under the reagent bag (hidden at first); a
  key on the cursor goes in. While the keys show, hovering the keyring gives their slots the same blue
  light (owner, 0.1.403); while they are hidden it lights nothing. With the row off there is no keyring
  and no keys in the bag window.
- **Bag Buddy's bag bar** (owner, 0.1.367: "a bar of my own, exactly where the bags were, replacing it
  completely"): our own frame and buttons on the game's bag bar's corner, in its look. From the right:
  Bag Buddy's bag (opens the bags as the game's backpack does), Bank Buddy's, your four bags, the
  reagent bag (owner, 0.1.383: the keyring is on the bag windows' bag slot rows, not here). The bag
  slots are under the widget (below); with the widget off they show: drag a bag off, drop one on,
  hover for the blue light. Each
  button is lit only while its own window is open. The game's bar is gone while ours stands: under a
  hidden parent, nothing of it shows or takes a click; Edit Mode brings it back so it can be moved,
  and ours follows its corner. Ours is only built out of combat. Bag Buddy's bag is a secure button
  that clicks the game's hidden backpack button (addon code must never open bags: item use would be
  blocked); nothing of that button is changed or read. A hunter has nothing extra there: a quiver
  or ammo pouch is a bag in one of the four slots, the ammo sits in the character window.
- Over the bag slots: the **Bag Buddy widget** (see below). Shut, it lies over your four bags and
  the reagent bag and covers them (owner, MVP list); Bag Buddy's and Bank Buddy's bags stay beside
  it. Beside the game menu's question mark, only the slots under the widget narrow to fit. The
  question mark stays visible and clickable even with the list open. A bag dropped on the widget
  still goes to the slot under it; Bank Buddy has the bag slots too.
- The remembered view has pages for the selected character's bank and, when available, the
  warband bank. For another character it also has pages for their remembered bags, when available.
  The header selects the character. Guild-bank viewing is not implemented.

## Bank Buddy (Light and Full)
- Opening the bank opens one big **Bank Buddy** window where the game's bank is, as part of the UI.
  Left: the bank's slots, middle: your bags (the reagent bag, and the keys while the keyring at the
  end of the bag slot row shows them), right: the pockets. The bank's
  bags under the bank, your bags under your bags, always visible.
- The icon: Bank Buddy's picture is chosen together with Bag Buddy's (the icons, below). The name
  Bank Buddy is not changeable. Bank Buddy's own picture (owner, 0.1.396: modelled on the game's
  bank icon as Bag Buddy's is on the base backpack): a blue-grey steel chest with gold bands and a
  heap of gold coins and no face (owner, 2026-12-25: its eyes looked creepy small); told from Bag Buddy's brown
  backpack at a glance. On the bag bar both our pictures are close-ups that fill the slot as a game
  icon does (owner, 0.1.402: the backpack's flap with its eyes and buckle, the chest with its
  coins).
- Bottom right your money in the bank's black framed box; bottom left what you would have after
  selling (maybe a better name).
- Rest the pointer on one of the bank's bag slots: that bag's places in the bank take the blue light
  your own bags' places take (owner, 0.1.404). At the bank the game does it; in the saved view Bag
  Buddy does, on the page shown (a bag's places on another page, or a bag slot with no bag: nothing).
- A click on the icon picks the icon (owner, 0.1.368: no menus, no right-click), at the bank and away.
- The icons (owner, 0.1.372; the pair, 0.1.402): one Bag Buddy window for both, whichever icon was
  clicked. The style is chosen for the pair: Bag Buddy (our own backpack and chest), Blizzard (the
  game's own backpack and bank chest) or Your bags (two columns, one pick each: a bag in your bag
  slots for Bag Buddy, one of your extra bank bags for Bank Buddy; with none, the game's backpack
  and its small pouch). No list of the game's icons, no bags you do not wear, no "largest bag".
  Nothing changes until Okay; Cancel or Escape keep both.
- It moves (owner, 0.1.371: both windows movable): drag its title, at the bank or away; it opens
  where you left it, both views in the same place. Settings > On your screen > Moved windows puts it back.

Keys (owner, 0.1.374): B opens Bag Buddy, Shift-B Bank Buddy. The player's saved key bindings are
never changed: B opens Bag Buddy through the game's own bag command, and a free B, or a Shift-B that
is free or holds a bag command of the game, gets an override of ours (not saved, gone with Bag
Buddy). A key the player gave something else stays theirs; one chat line says so, and Bank Buddy
has its own line in the game's Key Bindings (AddOns > Bag Buddy).

Open Bank Buddy from anywhere with the separate, eyed bank Buddy icon beside the backpack. At a bank
it is the live hub; leaving closes that live view. Away from the bank it shows remembered items and
editable lists: no moves. A click or a drag brings a remembered item to the mouse as at the bank, but
only a list takes it (owner, 2026-12-22): on your bags, a bag slot, another slot of the bank or the
ground it is let go with "You must be at a bank to move that item." in the game's red line. For your own bank it looks as at the bank (owner, 0.1.370): your bags in
the middle (usable; the bag window closes while they are here), the lists and the pack options on
the right (Selling and Sending need the bank; away from it a loadout's click sorts your bags), and
one search in the middle over both. That it is a memory is said left of the search (owner, 2026-12-27): a padlock and
"Your bank as you last saw it", why in its tooltip; nothing is faded. The pack
options' box (owner, 0.1.421; it was a name above a row of pictures with a Pack Bags / Sort Bags
button under it, "an unnecessary double click"): the loadouts (Questing, Dungeons & Raids,
Crafting) and the runs (Selling, Sending) as five options, each its picture with its name beside it,
in two columns in the middle of the box, no button, no shadow behind it. A click on an option is the
pack itself, on the conditions the button had; while a pack or a sort runs they do nothing. The
marked one is what your bags were last packed for, whatever moved since: yellow when all is in order, green
with the number of items out of place. Another character's
saved view is the bank's part and their lists. The character chooser shows class icon, class-coloured name and level,
with an arrow only for other characters. Choosing an alt closes the live bank first and opens their
saved view. List editing uses the selected character. (The bank's Filters button with its gear highlighting
and the dungeon gear review are gone: owner, 2026-12-27.)

## Lists (the playful ruleset)
On the right of Bank Buddy, a list's **kind** says what happens to its contents. Bookmark tabs
switch between kinds; each has its own icon, colour and short description. The tabs run Carry, Bank,
Keep, Send, Sell from the top (owner, 0.1.408); there is no Home tab and no Packing tab. With no tab
open a launcher shows the kinds as ribbons level with their tabs, each with its line and how much it
holds; the open tab clicked again closes it.

| Kind | Does | Colour |
|---|---|---|
| **Carry** | bags for lit loadouts, bank for unlit loadouts | teal |
| **Bank** | bank for lit loadouts; otherwise Bag Buddy decides | sand |
| **Keep** | never sold or thrown away; stays where it is | silver |
| **Send** | collect for chosen characters or friends | rose |
| **Sell** | sell at a vendor or auction, even what Bag Buddy would keep | gold |

- **Lists** are named by the player and can group a kit or purpose, such as a crafting kit.
- **Send lists** choose one or more recipients. The mailbox offers to fill a letter, never to send it.
- **Contents**: one full-width drop target. Its menu is one system (owner, 0.1.361): item → its
  Bag Buddy category → the broader category it sits in (as the bags order them); separately, for
  gear only, the game's gear type (Polearms, Plate armor) and the factual gear filters, and the
  roles the player tagged on the item. A level that repeats another or names nothing is left out;
  a tool the game calls a weapon (a fishing pole) is no gear. For gear, choose a factual level,
  item-level proximity, explicit class restriction or player-assigned role. Unknown facts are not positive
  matches and cannot authorize deletion. Show match, nonmatch or unknown for the dropped gear's
  factual filters, and identify roles as player tags. A narrower item or subtype rule wins over a
  broader type, including when both occur on one list. A saved character's lists use that character's
  saved counts and tags; missing saved counts are unknown, not zero.
- **Loadouts**: Questing, Dungeons & Raids and Crafting are built in. Carry and Bank lists show
  their loadout icons. Send, Keep and Sell apply in every loadout.
- **Conflicts**: an item rule beats a category rule; at the same specificity, an active Carry list
  wins over put-away lists. Keep also protects the item.

Retain the launcher's ribbons and compact submenus. A dungeon gear list starts as a Carry list active
for Dungeons & Raids; its loadout icons remain editable. Review the saved-bank page's highlighted
gear, choose the item types, then add them to a new or existing Carry list for that loadout. All
copies of each chosen type follow the list. Further recipient filters are planned.

**Lists are the only rule system**: they replace group rules, item exceptions and the old rule popup.
Without a list Bag Buddy decides by itself. The consumable slot
counts and your category order stay settings: they tune Bag Buddy's own choice, they are not rules.

## Clean-up (the hook for every player, every level)
One window, a short list (not a long one):
1. quest items whose quest you finished: sure, always at the top;
2. quest items whose quest is not in your log (useful if you took it again);
3. items tied to quests you will likely never go back to (a Dalaran keepsake), and your least
   valuable things. Every former / not in log quest item can be put into a pocket from here.
Questie's database is a dependency: set it on CurseForge with each release (README), and check now
and then that Questie is updated for the game's interface.
Forever's Waylaid Crates (owner, MVP list) are one category, "Waylaid Crates": the crate before its
label is read and the sealed crates for the trade representative stay where they are, the supply
crates to fill wait in the bank. A sealed crate is never a quest leftover, even where the game calls
it a quest item.

## Loot swap (every level)
When the bags are full, a companion beside the game's loot window shows the loot and what the player
could throw away for it; the game's inventory-full warning stays. The worthwhile choices are
preselected and can be unticked. **Delete and loot** warns that deletion is permanent and the loot
may fail. It checks space and identities before each pair, then waits for the deletion and loot
outcomes before considering the next pair. The game deletes only inside a click, one item for each, so a click does one pair;
loot that has room by then follows by itself. Cancel or close either window to stop. The loot and what would be thrown away are
measured alike: what a vendor pays or the auction after the cut, the better one, by the item's own name; a bound one only by the vendor.

## Swapping a bag (owner, 0.1.249: later; built in 0.1.335, BagSwap.lua)
Drop a new bag on one of Bag Buddy's carried-bag slots to replace a non-empty bag. It first plans
space for every stack in the other bags, using the open character bank if needed. If all do not fit,
nothing moves. It then verifies each exact item and the equipped bags, swaps the bag, brings back
what it can from the bank and sorts the bags. It reports items left in the bank. Taking a non-empty
bag off (drag or click it off its slot, drop it on an empty item slot) works the same way. The game refuses
such a drop and takes the bag back before the addon sees it, so Bag Buddy goes by the game's own red
line: the same bag, back in its place, and the empty slot under the mouse (owner, 2026-12-22; it had been
lost in 0.1.360). A slot of the very bag that comes off counts too: the bag goes into another bag then.

On the bag slots in Bag Buddy's windows a click lifts the bag, as it does any item of your bags (owner,
2026-12-22); on the bag bar only a drag does.

An empty item slot shows the bag it lies in, its icon as a grey shade, as the game's combined bag does
(owner, 2026-12-22): also the reagent bag's and the keys' slots, Bank Buddy's "Your bags", the bank's slots
(the bank's own with the bank's picture) and the saved view's. The warband bank keeps the game's look.

Pack, sort, bag swapping, vendor sales, deletion, loot swapping and mail or trade filling cannot
overlap. These operations stop on uncertain identities or outcomes; they never clear a cursor the
player has picked up during a run. Their intentionally chained sorts start after the previous run
releases control.

## The widget (Light and Full)
Like a small quest tracker, not a phone widget: a terse to-do, coloured by task type, often empty.
"Go to a bank and pack: few free slots", "Go and sell" (selling
first: more places to do it; the bank when the bags are full of useful things), "Scan the auction
house: it has been a while" (in a city). Bag Buddy's own requests live here too (below).

At an open window that can free the room itself (a vendor with things to sell, the bank, the auction house,
a mailbox) it says what to do there: never where else to go, and never "make room".

When it speaks, and about what (owner, 2026-12-22: Full and Light gone through):
- The most urgent first: full bags and what you can do at the open window, then few free slots and supplies nearly gone, then what
  this town offers, then what can wait, then Bag Buddy's own requests. A line goes when its work is done, not when the window opens.
- Few free slots starts at 4 and ends only at 7, so loot and use at the edge do not make it blink.
- Only what helps: nobody is sent to a full bank, what a finished pack could not move is not asked again until there is more, and
  in a dungeon or a raid it names no vendor and no bank, and asks for no game setting.
- At the open bank the line is the pack itself, a click: "Pack for Questing: N items" in Full (the loadout in use), "Move to the
  bank: N items" or "Take out of the bank: N items" in Light.
- With Auto-sell on it is silent about what sells by itself and names only what waits for your approval.
- Light has no loadouts, no Selling and no Sending, so it never speaks of them; the scan is offered at the auction house only.
- No text is cut with "...": the bar says it shorter, in whole words (the amount goes before the words do), and the open list has
  all of it, with the counts and the money; a line too long for the screen goes on in the next.

The widget's colours say how urgent a line is (owner, 2026-12-22), not what kind: red now (full bags, or out of town
packed for town work), a light red that reads on the dark bar; few free slots: orange-yellow when the way out is near,
lemon yellow when it is not; green can be done in this town; grey can wait; yellow is a click or a request; sending
stays pink. The bar's lines start at its top. When the bar already says everything (at most two tasks, in full, no
steps) the pointer on it opens nothing; a click still does. The mouse resting on the bar for a moment
(about a fifth of a second: a pointer only passing over it opens nothing) grows the
whole list upward over it in a slow animation (about 0.6 s, eased at both ends; no handle: it took the amounts' room), every task
once with its steps, for example bank → Selling → auction → pack again; it shrinks back when the
mouse has been away for a moment (about a third of a second, with a small pointer-exit tolerance; coming
back in time keeps it open, and a list already showing stays at once). The movement is one curve at one
speed both ways: a pointer that leaves while the list is still growing turns it round at once from where it
is, and one that returns while it shrinks turns it round again, with no jump in between. As the quest
tracker's (owner, 0.1.395), a click on the open list keeps it open (owner, 0.1.398: anywhere on it, a
task line or step too): it stays when the pointer leaves, shows no mark of it (owner, 0.1.399: a pin icon sat on the
money) and can
be dragged where you want it (by any line too); a click on it again lets it go. Whether it is kept and where
it stands are saved (Settings > On your screen > Moved windows puts it back over the bar). Once
moved, it stands at its place and comes and goes by fading (a quarter of a second in, an eighth out), not by
growing out of the bar; a click on the bar lets a kept list go and the next one brings it up there again.
A list with no place of its own, or one that was only peeked at, grows over the bar and closes when the
pointer is off it. After a
Dungeons & Raids pack the pointer alone does not open the list (it would jump up over a tooltip); a click
on the bar opens it. The open list is opaque, above the action bars,
one line per task or step, as wide as its longest line and as tall as all of them (owner, 0.1.400: it grows with
the tasks; it has no scroll bar, no arrows and takes no mouse wheel, and no line is ever hidden behind a scroll). It has no tooltips
(owner, 0.1.398), and nothing in it is a click of its own except the finished quest items' Throw away (it
opens Clean Up and deletes nothing) and Bag Buddy's own requests for a game setting (below: a click is the
player's yes); a click on any other line is the list's. The narrow bar shows the two most urgent tasks with their amounts, small, on the right.
Amounts belong only where something is sold: a vendor's or the auction's line, the auction step of
a bank-then-sell run. The run is named by what is to be sold (owner, 0.1.397): "Pack for Selling"
when a vendor and the auction house are both needed (the steps: the bank, Vendor sell, Auction
sell, the bank again), "Pack for Vendor" or "Pack for Auction" when only one is. On the narrow bar
a run's line says what its selling steps bring (owner, MVP list); the open list keeps that amount
on the steps only. Every amount is its two largest coins (owner, 0.1.401): gold and silver, with no
copper beside gold; with no gold, silver and copper; copper alone only when that is all there is. That
is only how a sum is written, never what it is. The text of a line fits whole: "Sell at a vendor: 27
items" and "Sell at auction: 22 items" keep their item counts, and the price note (" (prices up)",
" (prices down)") is what a list too narrow for it drops first. In town with a bank, a run's own packing ("Pack
for Selling", Sending) replaces the plain "pack your bags", so the to-do never asks for two packs.
Beside the backpack sits Bank Buddy's bag in a slot of its own, the backpack's size and frame, lit
while Bank Buddy is open.

**The town run** (2026-12-29, made on the owner's "do as you think best"; from the backlog's "one shared town run, one unpack, the
player picks the tasks, state like a quest log"; Full only). In a capital, all that waits in the bank to be sold or sent is one task:
- **One unpack.** The bank's line is one click, "Pack for Town: 20 items": it takes out what you sell and what you send together.
- **Its steps are a checklist in the open list:** the bank, the scan when your prices are over a day old, the auction house, the vendor,
  the mailbox, the bank again. A step gets a green check when nothing of it is left. With a scan to do the auction house comes
  before the vendor, because the new prices decide what goes where; without one the vendor comes first.
- **The bar says the next step**, or at an open window what can be done there, so you can walk the town in any order.
- **You pick.** A click on a step's empty box leaves it out: it says "not now", the pack leaves its things in the bank, nothing asks
  for it, and a click on the faint box takes it back. Only the box is a click, the rest of the line is the list's.
- **Later is better, only from your own scans:** with auction prices down the auction step starts as "prices down, not now".
- **What had no room** at the first pack is a step of its own before the last one: "At the bank: take out 7 more".
- **It never presses.** Full bags on arrival come first (make room), bags full from the pack are no alarm, and a run is over with the
  pack for a loadout, or when nothing in the bank is meant for you. Selling and Sending in Bank Buddy start one too, with
  what they did not ask for left out. A letter alone, or prices down with nothing else to do, keep their own lines.
- Nothing is sold, posted or sent by it: each place's own click does that.

## Auction house
Bag Buddy's own scan only; no code for other auction addons. The widget says when a scan is due.
A button in the auction companion starts the scan and shows waiting, progress and the server limit.
The companion says what matters on the window itself: beside the button how old the prices are or how far the scan is and whether
you must stay (the rest is the button's tooltip). The gear has the prices in tooltips and the least an auction must bring over
a vendor, each choice with what it is with your money now ("0.05% of your money: 5s"; net of the 5% cut, at least 1 silver, and an
auction must also pay 20% more than a vendor).
What is worth waiting for is listed apart and not ticked by itself; the player's tick decides. One click posts one auction (the
game's rule); one the game refuses or never answers is in the list again.
Scan fast, process afterwards (owner, 2026-12-20: "you have to stand there for it"): the auctions are read
twice in a row, then the window and a chat line say you can leave, and the prices are worked out in the
background. Closing either window before that stops it. Incomplete or changed results, an unidentified
market or a market change cancel the scan without replacing saved prices. The save is atomic. Listings outside the selected price cluster and
discarded days do not count towards the minimum sample; older scans without verified filtered counts
contribute at most one listing per day. Prices are scoped to faction, ruleset and day; no automatic
auction action.

## Trade
Beside the game's trade window, show only items for the current partner. A button fills trade slots;
each pickup is checked and the link and count must be confirmed before the next item. Changed,
incomplete or unconfirmed offers stop the run, without clearing the player's cursor. The player
reviews and accepts the trade in the game. Never accept it for them. An optional requested
price can be adjusted between the vendor value (zero for an unsellable item) and the filtered auction
price. If either value is unknown for any item, or an item's auction price is below its vendor
value, do not invent a range. The price is for the items fitting now, then for the confirmed items
added by Bag Buddy, not the remaining stacks; changed prices must be reviewed before filling. It is
not automatically entered or communicated; the player tells their partner. The partner and each
displayed stack are checked again as the trade is filled.

## Gear
The live and saved bank can highlight equipment by class restrictions explicitly listed on the item, armor
material and roles assigned by the player. Each
filter accepts multiple selections; unknown data does not become a positive match. Role tags are
stored for the selected character, not inferred from talents. The game's item-use API is not proof
that equipment can be worn and is not offered as an equipability filter.
Equipment is for the player to review: armor material, stats, role guesses or item-level difference
alone never make it sale or deletion material; a filter the player puts on a list does ("Gear compared to mine: not for my
roles" on Sell). Known level and learnable-skill requirements may place
it in the bank; a complete explicit class restriction can identify gear for another class. The
optional ten-item-level proximity rule remains a filter, not an appraisal. Lists and role tags name
an item type and apply to all its variants; item facts and comparisons use the exact item link.
**What gear is good for, and better or worse than mine** (owner, 2026-12-28; this replaces "No stat comparison in the
tooltips" of 2026-12-19):
- An item says which roles it suits: tank, healer, caster, melee, ranged damage. It can suit several.
- For each role of yours it is held against the best you own for that role and place, worn, in the bags or in the bank. So a
  druid's bear gear in the bank is what a tank's hood is measured by, not the cat gear worn, and nobody has to set up sets.
- The threshold is high, because the player decides in the end: "better" or "worse" only when it is clear whether health
  counts little or a lot. Otherwise "your call" with the direction ("less damage, more health": that is also the
  difference between gear for quests and gear against players) and the stats gained and lost.
- What cannot be weighed (a use, a proc, a set) is said, and never decides against the item that has it. What is not read
  yet gets no verdict and is never sold by one.
- No score, no weights to set, no talent reading, no build advice, no PvP role, no set manager. A set for dungeons is a
  Carry list lit for Dungeons & Raids: the player puts exactly those items on it, the tooltip says what each is good for.
- It can be switched off like the auction prices (Settings > Your gear), for who uses another addon for it.
- By lists: "Tank gear", "Healer gear", ... and "Gear compared to mine: better / about as good / worse / not for my roles".
No personal story. Collection may consider an alt's or
friend's class, level, multiple roles and professions. For an alt with explicitly selected roles,
otherwise sale-eligible role-tagged gear naming their class and within their remembered level can be
set aside; gear awaiting the player's own review is not sent automatically. This is not proof that
the recipient can use it. A Send list recipient may also have an explicitly entered friend
profile with a class, approximate level and several roles; it can be forgotten. Broader class
usability and gear matching remain planned rather than guessed.

## Cooperation

Optional cooperation uses mail for gear and profession requests. The mailbox companion's "Ask for
items" (owner, 0.1.375) asks in one letter for everything ticked: gear for any of your roles (class,
level and the role) and materials for any of your professions (its rank and the materials of learned,
non-grey recipes scanned for it), to one of your characters or a friend picked there. "Fill request"
opens the game's Send Mail page itself and replaces the letter's recipient, subject ("Bag Buddy - Item
Transfer Request") and text (the notice "This is an automatic item transfer request from the Bag
Buddy addon.", then one plain-text line per request, its words apart by spaces: never "|", which
the game's text reads as its own codes (owner, 0.1.379: "|t" turned "tank" into "ank")); the player
presses Send. It never fills a
reply, nor a letter with money, COD or attachments, nor with an item on the cursor; a letter that
does not take it all is put back as it was, never half written. An opened request letter shows in
one bounded, scrollable review (one format, "v1", until the first release: no code for older
letters); nothing is accepted until the
player's click, which accepts every request of that letter. The recipient explicitly accepts each
sender and purpose, kept separately per role and profession. Accepted snapshots can be viewed and revoked independently. Future
profession updates require a new acceptance unless explicitly permitted for that character, sender and
profession; even with permission, the player opens each letter and applies its update. The permission is
revocable and does not apply to other professions or gear. Requests are never executable
mail. No message is sent or acted upon automatically, and no data outside the accepted purpose is
imported. An accepted profession request can direct its listed materials to that sender instead of
selling them. An unscanned profession shares no guessed material list. Otherwise sale-eligible gear
for an accepted role may be set aside when the player tagged that item for the role, its class restriction names the
requester's class, and its required level does not exceed their stated level. This does not claim
the recipient can use it; check usability. Broader gear matching remains planned. Several roles can be requested and approved separately;
none is inferred from talents.
Filling item mail requires a safe empty draft: never overwrite existing text, recipient,
attachments, money or COD (a request replaces the text and recipient only on the player's click, above). The mailbox review separates what fits now from later items.
A filling queue stops if the player edits its draft, the attachment set changes or a placement cannot
be confirmed, and rechecks the destination, exact stack and current rules before each attachment.

## Performance and consistency (planned audit)
Measure large-bag sorting speed, CPU cost, consistent decisions across views, and UI proportions.
Use bounded work and event-driven updates; do not trade safety for speed.

## Developer Options (owner, 0.1.384: to make debugging easier)
At the bottom of Settings, for testing and bug reports; nothing in them changes how Bag Buddy plays.
Closed at first: its header opens it, and it stays as you left it (0.1.385).
- **Open both windows together**: off by default. On, Bag Buddy's bags and Bank Buddy open together
  and stay on screen side by side (at the bank and with the saved bank), as far as the game allows:
  only the game opens or closes the bags. Linked Shift-B uses the game's bag command like B, not
  a Shift-click on a button. Closing either window closes the other where the game allows it.
  In combat the keys still toggle the bags, but Bank Buddy does not open alongside them. The saved
  view can still close with the bags; at a banker use Escape to close both in combat.
  Off, everything opens and closes as it always did.
- **Debug export**: a button. It puts into the saved variables all of Bag Buddy's saved data, every
  item it knows of, every kept auction scan day, and each calculation's real inputs and results as
  tables, with where each came from, how fresh it is and what is not in it. The calculations cover
  what Bag Buddy works out for your items: each loadout's decisions with the numbers they follow, the
  first round of Pack Bags, Selling and Sending, the sort, a bag swap and the loot swap, the vendor
  list, the gear comparison, the tooltip's prices, the Clean Up quest evidence, and what a letter or a
  trade would be filled with (0.1.410). What it does not hold is listed in the export itself, so it
  is never called complete. It only reads: nothing moves, sells, mails or deletes, no auction house
  request. When something the calculations use is missing or old, a warning says what and the step
  that helps; "Use current data" exports anyway
  (and the export says so), "I'll update the data" goes back to the game. The game writes the file
  only on a reload or logout: the window says so, with Reload and Cancel (Cancel keeps it for later),
  and how big the export will be in the file, in MB, as an estimate (the game gives no file sizes).
  Three copyable prompts for your AI agent (0.1.385): "Fresh export ready" only tells it a fresh
  export is there, as context; "Check the calculations" asks it to work the results out again
  independently and report; "Check the calculations and fix the bugs" also fixes them on a separate
  branch and stops after a few failed attempts. Bag Buddy runs no AI itself.
- **List calculations**: a reader like a code editor: a folder tree of calculations and data sources,
  tabs with what each reads, the rule it follows and its result, worked out when opened.

## The player's UI is theirs
Bag Buddy never changes a game setting by itself. It asks with a widget quest ("turn off the game's
auto sell"), and a click there sets it, at the player's request. Every such change is saved with the
old value. A farewell procedure walks back to the settings from before Bag Buddy, quest by quest and
never automatically (you may have grown to like some). The settings say where it is, and the first
setup says so too.

## Look
One look, built on the game's own UI. What we invent must look as if Blizzard had made it.

## Later: to consider after using it (owner, 0.1.352)
Not for the first release. The owner uses the addon first, then decides whether these are wanted:
- **Your own loadouts** (PvP, Fishing) beside the three built in. Maybe not wanted at all.
- **One click for a whole list**: all of it into the bank, into the bags, or dissolve it. Not MVP.
- **"Try the full experience"** in Make Room: a setup wizard. Not MVP.
