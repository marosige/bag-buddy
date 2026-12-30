# Bag Buddy - the vision (the main rule)

Owner's brief, 0.1.213. **This overrides every older rule** in `CLAUDE.md`, `docs/design.md` and
`docs/ui.md` where they disagree. Nothing is kept for its own sake from the "sorting bag addon" Bag
Buddy started as: old settings and logic that do not serve this go.
Brought up to date 2026-12-29: where a later decision of the owner's replaced an older one, only the later one stands here.

## The idea
Bag Buddy gives the player useful defaults and concise choices without a deep settings tree. It
proposes and organizes, but the player decides when to act. Questing, raiding and crafting are the
built-in ways to pack.

It is published for other players, so it is not tailored to the owner: each player sets it up for
themselves, with few settings. The fun ways to say what you want (lists, the loot swap, the clean
up) are better than a deep settings tree.

Not a second Bagnon: no slots to lock one by one (what must stay with you is put on a list), no copy of the game's sort in Full.
Who wants that uses Bagnon.

## Three levels of one addon (owner, 2026-12-21, named again 2026-12-22)
How much Bag Buddy does is the player's choice. All three are Bag Buddy; each adds to the one before it. The player sees the
names **Make Room**, **Light** and **Full** (`ns.LEVELS`); the code's keys are older (`sidekick`, `enchanted`, `full`).
Full is the goal (owner, 2026-12-22): the middle level's name must not sound like the one to use, as "Standard" did.
- **Make Room** (with the game's bags or any bag addon; next to another bag addon it is on by itself): only the Clean Up window
  (minimap button) and the loot swap. No automatic selling, sorting or locks; you set your bags up yourself.
- **Light**: Bag Buddy runs the bags and the bank with simple lists: what stays in your bags (the list "Bag": locked, first, in your
  order), what stays in the bank and what moves there. Sorting, grey items sold at a vendor by themselves, the to-do list, auction
  prices. What is on no list sorts as the game does. The lists are empty at first; a card at their foot offers Full.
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
host's occupied area. So does every window the game has laid out beside it (owner, 0.1.380: the professions window opened
with K at the mailbox went under ours): the companion goes past them; with no room left it steps aside
(its work stops, it was not closed) and comes back when that window closes.
The companion closes and stops its work when the host closes (including Escape and leaving the NPC);
reopening the host opens it again. The settings of a place belong in its companion, behind a "Settings" button (owner, 2026-12-27:
the vendor and the auction house have one, mail and trade have none); only auto-sell and the auction prices are also in the
global settings. Use events and bounded work, not continuous polling.
Vendor, auction house, mailbox and trade are built on one page (owner, 2026-12-22, `docs/ui.md` "One page for all of them") with two
views: "List", all that goes from here, and "Detail", one item with its prices and the chart of your scans.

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
- What you carry comes from the lists, nothing else (owner, 2026-12-19/20): there is no hidden rule, and no amount, free-space or
  category page.
- **Two orders**: from the top left what you need, from the bottom right what leaves you. First what your lit Carry lists hold, in the
  order of the lists and of what is on them; then the rest by kind, a fixed order (owner, 2026-12-19: ordering is done with the
  lists). From the back: what to throw away, junk, vendor, auction, what is sent, what goes to the bank.
- **Quantity**: on a Carry list any item or filter of things that stack can be a number of stacks. The best you have fill them, the rest goes
  where another list says, else into the bank. When several lists lit for a loadout ask for the same, the larger number counts, never the sum.
- **Default lists**: every character starts with Carry lists (always with me, supplies, dungeon supplies, quest items, camping, crafting),
  a Bank list and a Sell list; `docs/lists.md` says what is on them and why. They are made once: a list the player deletes does not
  come back by itself. Settings > Lists > *Reset to defaults* makes them again.
- **Loadouts** (Questing, Dungeons & Raids, Crafting, PvP): Questing keeps 20 % of the ordinary bag slots free, Dungeons & Raids and PvP 10 % (no
  setting); Crafting, Selling and Sending keep none. The target limits what is taken out of the bank; it cannot make room when what you
  carry already fills the bags.
- **Selling and Sending** take out all that is to be sold or sent, put in what belongs in the bank, and leave the rest with you unless it
  lacks room, so you can go on questing at once.
- **What a vendor takes** never goes into the bank by plan: every pack takes it along as far as it fits.
- **Full bags or a full bank stop nothing** (owner's board, 2026-12-29): a pack moves all that has room and says how many items stay, of
  what and why. Where room is short it puts half stacks together first, and in a full bank what a vendor takes makes way for what
  belongs there. The number on an option is what a click can do; what has no room is said apart, in its tooltip.
- **Free slots on the windows' icons** (owner, 0.1.369; Settings > Your bags > Free slots, its look or none): the bag window's icon your bags
  only, Bank Buddy's icon your own bank only (its bought tabs, never the warband bank), live at the bank, grey as last seen away
  from it, none when never seen. Two looks: the game's "(27)" at the icon's foot, or Bag Buddy's bare "27" in its bottom right corner. The
  count is empty slots; its tooltip separately estimates the room after selling.
- Bag Buddy lives mostly in the bank: the usual run starts at a bank (pack), then a vendor (sell), then out.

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
- The icon: a click on it opens the window that picks both icons, Bag Buddy's and Bank Buddy's (below).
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
  slots are under the widget (below), which is always there. Each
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
  end of the bag slot row shows them), right: the pack options and your lists. The bank's
  bags under the bank, your bags under your bags, always visible.
- The icon: Bank Buddy's picture is chosen together with Bag Buddy's (the icons, below). The name
  Bank Buddy is not changeable. Bank Buddy's own picture (owner, 0.1.396: modelled on the game's
  bank icon as Bag Buddy's is on the base backpack): a wooden chest with steel bands, its lid closing over a
  heap of gold coins, and no face (owner, 2026-12-25: its eyes looked creepy small); told from Bag Buddy's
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

Open Bank Buddy from anywhere with the chest beside the backpack. At a bank
it is the live hub; leaving closes that live view. Away from the bank it shows remembered items and
editable lists: no moves. A click or a drag brings a remembered item to the mouse as at the bank, but
only a list takes it (owner, 2026-12-22): on your bags, a bag slot, another slot of the bank or the
ground it is let go with "You must be at a bank to move that item." in the game's red line. For your own bank it looks as at the bank (owner, 0.1.370): your bags in
the middle (usable; the bag window closes while they are here), the lists and the pack options on
the right (Selling and Sending need the bank; away from it a loadout's click sorts your bags), and
one search in the middle over both. That it is a memory is said left of the search (owner, 2026-12-27): a padlock and
"Your bank as you last saw it", why in its tooltip; nothing is faded.

**The pack options** (Full; owner, 0.1.421, 2026-12-18: "the feel of the talent tree, not a copy"): five small pictures with their names under
them: Questing over Dungeons & Raids, Crafting in the middle, Sending over Selling. No button: a click on an option is the pack
itself. The number at a picture says how many items are out of place for it, also away from the bank. The marked one is what
your bags were last packed for, whatever moved since: yellow when all is in order, green while something is left to move. While a
pack or a sort runs, its steps stand there like a quest log, then "Done", "Already set", "No room" or "Stopped". They are the
window's home, over the lists' tabs. The mouse on one lights what would be in your bags after it (owner, 2026-12-26: nothing is
lit until the mouse is on something).

Another character's saved view is the bank's part and their lists. The character chooser shows class icon, class-coloured name and level,
with an arrow only for other characters. Choosing an alt closes the live bank first and opens their
saved view. List editing uses the selected character. (The bank's Filters button with its gear highlighting
and the dungeon gear review are gone: owner, 2026-12-27.)

## Lists (the playful ruleset)
**Lists are the only rule system** (owner, 2026-12-19/20): what is on none of them is left where it is. Bag Buddy has no rule of its own
that the player cannot see, change or delete. `docs/lists.md` has every filter, which list decides and the default lists with their why.

On the right of Bank Buddy, a list's **kind** says what happens to its contents. Tabs down the window's edge switch between the kinds, each
with its own icon and colour, under the pack options: Carry, Bank, Send, Sell from the top. The open tab clicked again closes it.

| Kind | Does | Colour |
|---|---|---|
| **Carry** (several) | bags for lit loadouts, bank for unlit loadouts | teal |
| **Bank** (one) | into the bank at every visit | sand |
| **Send** (one per person or purpose) | mailed to chosen characters or friends | rose |
| **Sell** (one) | sold at a vendor or auction; what nobody buys is marked to throw away | gold |

There is no Keep list any more: what should be kept is on Carry or Bank, or on no list.

- **Lists** are named by the player and can group a kit or purpose, such as a crafting kit. Each looks like a small bag: its contents
  as item slots, in the order your bags get them. The mouse on a list, a group or a slot lights its items. Named lines ("+ New
  group") in Bank and Sell make them easier to read; a group of the Sell list can also say where its things go: only to a vendor, or only
  to the auction house (owner, 2026-12-27).
- **Send lists** choose one or more recipients. The mailbox offers to fill a letter, never to send it. "What they can use" on one takes
  what you would otherwise sell and its people can use; without such a list nothing is sent by itself.
- **Contents**: single items (all variants) and filters: what it is (a family, a category, a type) and, if you like, which of them (my
  level, above or below it, my professions, quest done, ...). Drop an item on a list and choose the item itself or one of its filters, from
  the narrowest to the widest, or click an empty slot and pick one. Roles are your own tags and what the gear's stats are good for (Gear,
  below). Unknown facts match nothing and cannot authorize a sale or a deletion. A saved character's lists use that character's saved
  counts and tags; missing saved counts are unknown, not zero.
- **Loadouts**: Questing, Dungeons & Raids, Crafting and PvP are built in. Only Carry lists show their loadout icons. Bank, Send and Sell apply in
  every loadout. The Bank page also shows what your Carry lists bank ("Also banked by your Carry lists"), only to look at.
- **Conflicts**: the narrower entry wins: the item itself, then type, category, family, "which of them" before "all of them". Between
  equals a lit Carry list, Send, Bank, Sell, then an unlit Carry list. An item that a quest in your log uses is never sold.
- A gear set for dungeons is a Carry list lit for Dungeons & Raids with exactly those items on it.

## Clean-up (the hook for every player, every level)
One window, a short list (not a long one):
1. quest items whose quest you finished: sure, always at the top;
2. quest items whose quest is not in your log (useful if you took it again);
3. items tied to quests you will likely never go back to (a Dalaran keepsake), and your least
   valuable things. Every former / not in log quest item can be put on a list from here.
Deleting asks once, then takes one click for each item: the game allows no more (2026-12-29).
Questie's database is a dependency: set it on CurseForge with each release (README), and check now
and then that Questie is updated for the game's interface.
Forever's Waylaid Crates (owner, MVP list) are one category, "Waylaid Crates", with "to fill" and "ready to deliver": by the
default lists the supply crates to fill wait in the bank and the others come with your quest items. A sealed crate is never a
quest leftover, even where the game calls it a quest item.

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
Like a small quest tracker, not a phone widget: a terse to-do, often empty. With nothing to say the bar says nothing; the mouse on it
still opens the list ("All set").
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
- In a battleground it never speaks of throwing away or making room; with bags not packed for PvP it warns. While you wait in a battleground
  queue, wherever you are, it asks you to pack for PvP (owner, 2026-12-28).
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
(about a fifth of a second: a pointer only passing over it opens nothing; over a second when one of the bar's lines is itself a click,
so there is time for it) grows the whole list upward over it in a slow animation (about half a second, eased at both ends; no handle: it took the amounts' room), every task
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
(owner, 0.1.398), and only a yellow line is a click of its own (owner, 0.1.412): what can be done here and now (the pack at the open
bank, the vendor's sale, the scan at the auction house), the finished quest items' Throw away (it opens Clean Up and deletes
nothing) and Bag Buddy's own requests for a game setting (below: a click is the player's yes). A click on any other line is
the list's. The narrow bar shows the two most urgent tasks with their amounts, small, on the right.
Amounts belong only where something is sold: a vendor's or the auction's line, the selling steps of a town run. On the narrow bar
a run's line says what its selling steps bring (owner, MVP list), once under way what the next step brings; the open list
keeps those amounts on the steps only. An amount is written in its two largest coins (owner, 0.1.401), in all of them where the line has
room (owner, 0.1.419). That is only how a sum is written, never what it is. The text of a line fits whole: "Sell at a vendor: 27
items" and "Sell at auction: 22 items" keep their item counts, and the price note (" (prices up)",
" (prices down)") is what a list too narrow for it drops first. In town with a bank, a run's own packing replaces the plain
"pack your bags", so the to-do never asks for two packs.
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
you must stay (the rest is the button's tooltip). Its "Settings" have the price to list for, the time, the prices in tooltips and the
least an auction must bring over a vendor, each choice with what it is with your money now ("0.05% of your money: 5s"; net of the 5% cut, at least 1 silver, and an
auction must also pay 20% more than a vendor).
What is worth waiting for is listed apart. "Detail" shows one item with every price it could be listed for and posts it; one click is one
auction (the game's rule), and there are no approvals here (owner, 2026-12-27). One the game refuses or never answers is in
the list again. The recommended price looks at the cheapest auction now: just under it when that is at or over your average, near the average
when it is not. With a deposit of next to nothing there is no hurry (owner, 2026-12-28): it asks the middle price of what is up, at most a
fifth over the cheap ones, a little less each time it comes back; on a day far over your average it sells fast instead. The item on
"Detail" is also in the game's own Sell tab, price, time and quantity both ways. A price looked up counts as today's. How your own auctions went is read from their letters.
What was never seen in at least three scans is not listed by itself: a plain thing goes to a vendor, a rare one or a recipe is yours to decide.
All of it can be switched off (Settings > Auction house), for who uses another auction addon.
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
Role tags (a right-click on an item) are stored for the selected character, not inferred from talents. The game's item-use API is not
proof that equipment can be worn and is not offered as an equipability filter. The bank has no gear filters of its own (owner,
2026-12-27): the lists have them.
Equipment is for the player to review: armor material, stats, role guesses or item-level difference
alone never make it sale or deletion material; a filter the player puts on a list does ("Gear compared to mine: not for my
roles" on Sell). Known level and learnable-skill requirements may place
it in the bank; a complete explicit class restriction can identify gear for another class. Lists and role tags name
an item type and apply to all its variants; item facts and comparisons use the exact item link.
**What gear is good for, and better or worse than mine** (owner, 2026-12-28; this replaces "No stat comparison in the
tooltips" of 2026-12-19):
- An item says which roles it suits: tank, healer, caster, melee, ranged damage. It can suit several.
- For each role of yours it is held against the best you own for that role and place, worn, in the bags or in the bank. So a
  druid's bear gear in the bank is what a tank's hood is measured by, not the cat gear worn, and nobody has to set up sets.
- A weapon is held against the weapon you use, one-handed or two-handed (owner, 2026-12-30: a mace is measured by the staff you
  have on): what you hold, unless something else you own is clearly better. Between a one-hander and a two-hander "better" and
  "worse" need half of the worth, because they fight differently; short of that it is your call.
- A tool is no gear (owner, 2026-12-30): a Mining Pick, a Skinning Knife, a Blacksmith Hammer or a fishing pole is not weighed,
  and nothing is held against it.
- The tooltip names a thing of yours once, whatever number of roles is held against it, in short lines that never wrap.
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
friend's class, level, multiple roles and professions. For an alt with explicitly selected roles (a Send list's "Goes to" menu),
otherwise sale-eligible role-tagged gear naming their class and within their remembered level can be
set aside by a Send list with "What they can use"; gear awaiting the player's own review is not sent automatically. This is not proof that
the recipient can use it. A Send list recipient may also have an explicitly entered friend
profile with a class, approximate level and several roles; it can be forgotten. Broader class
usability and gear matching remain planned rather than guessed.

## Cooperation
**Switched off, not for the first release** (owner, 2026-12-25): no "Ask for items" and no "Requests" at the mailbox, nothing accepted
counts. Filling letters for a Send list stays. How the requests work when they come back:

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
- **Always open side windows**: off by default. On, the side windows open also with nothing in them.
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
- **Your own loadouts** (Fishing, ...) beside the four built in. Maybe not wanted at all.
- **One click for a whole list**: all of it into the bank, into the bags, or dissolve it. Not MVP.
- **"Try the full experience"** in Make Room: a setup wizard. Not MVP.
