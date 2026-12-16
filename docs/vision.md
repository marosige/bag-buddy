# Bag Buddy - the vision (the main rule)

Owner's brief, 0.1.213. **This overrides every older rule** in `CLAUDE.md`, `docs/design.md` and
`docs/ui.md` where they disagree. Nothing is kept for its own sake from the "sorting bag addon" Bag
Buddy started as: old settings and logic that do not serve this go.

## The idea
The game's bags are a 2000s car with a manual gearbox. Bagnon-like addons are the 2010s car with
driver assists: cruise control, lane keeping, a button to lock a slot. Bag Buddy is the self-driving
one: it drives, its defaults are good, and you may tweak it a little (where to park, which mode to
drive in: questing, raiding, crafting). There is no steering wheel. If you really dislike something
you say so and it does it differently, but it does not let you customise much.

It is published for other players, so it is not tailored to the owner: each player sets it up for
themselves, with few settings. The fun ways to say what you want (pockets, the loot swap, the clean
up) are better than a deep settings tree.

Not a second Bagnon: no lockable slots (in no mode: they are not part of this logic), no sort that
copies the game's. Who wants that uses Bagnon.

## Two modes
- **Sidekick mode** (owner, 0.1.222; with the game's bags or any bag addon): only the clean-up window (minimap
  button) and the loot swap. No selling, no sorting, no locks; you set your bags up yourself. A small
  "Try the full experience" button opens the setup wizard: which bag addons to turn off, and that an
  AH addon (Auctionator...) and Bag Buddy each need their own scan (we suggest the game's auction
  house with Bag Buddy's scan). Nothing else in this mode (owner): the rest is what other addons do.
- **Full mode** (Bag Buddy runs the bags and the bank). **Things happen on your press.** Full
  automation is a setting: opening the bank packs, opening the bags sorts, a vendor sells, each only
  after you have left the bags alone for a while (default 10 s; 0 to never wait, or never). Even
  without it Bag Buddy may tidy items stuck in the wrong place and suggests a throw-away when the bags
  are so full you could not loot. You may always drag items wherever you like; Bag Buddy only puts
  them in order on your press, or with full automation once you have left the bags alone.

## One brain for all your characters
Every character is scanned at login, even a level 1 one: race, class, main talent tree, professions
and their skill. From then on it is part of Bag Buddy everywhere.

**Collections and sending**: keep materials for the future in the bank (herbs, leather, gems, soul
shards, what disenchanting gives). Give a collection to another character of yours: at the bank it
moves into your bags (several runs if they are too small) and is mailed. Or at any mailbox Bag Buddy
offers "send this to X" for what you do not need and they do (split evenly when several need it).
Every other character can collect for one (all cloth for your tailor): what they loot and do not need
goes to their bank for them, until you send it.

## Packing and order
- Two orders: what you need (top left) and what you do not (bottom right). Your own category order.
- Consumables (potions, food, drink): the best you have, in N slots (1, 2, 3, 4, any).
- Loadouts (Questing, Dungeons & Raids, Crafting): each starts with at least N free slots, counting
  the vendor run every start includes. The bank keeps junk too, so you run to a vendor less: a
  pack fills empty slots with vendor trash from the bank, and a setting says how many slots stay free
  after selling it. Bag Buddy lives mostly in the bank, where it knows everything: the ideal run
  starts at a bank (pack), then a vendor (sell), then out.

## The bag window (full mode)
- Only the combined backpack. It opens bottom right above the bag icon, as in vanilla on a 4:3
  screen. Movable, but locked by default: unlock in the icon's menu (maybe a small unlock icon too).
- Header, like the macOS menu bar: the icon top left (the "apple logo"), the name **Bag Buddy** (not
  changeable: it is the addon's small advert), then a strip of icons, the X at the right end.
- Icon **left click**: the bag menu. **Right click**: always the Bag Buddy settings window.
- Each bag setting can sit in the menu, in the header strip (as an icon, a toggle or a popup), both
  or neither: the player chooses.
- The icon: Bag Buddy's (default), the game's backpack, your best bag, any bag of the game, any icon
  of the game; picked in a window like the macro icon picker (the game's own if it can be reused). (Built in 0.1.354.)
- Setting "Show bag slots" (off by default): under the reagent bag a row with your bags, exactly the
  game's bag bar (the real one if possible), to rearrange your bags.
- The key bag is always open, under the reagent bag (side by side when they fit).
- Left of the bag icon, where the game's bag bar was: the **Bag Buddy widget** (see below). Forever's
  bar (wow-ui-source `forever`, `Blizzard_MainMenuBarBagButtons/Camelot`): `MainMenuBarBackpackButton`,
  `BagSlotCluster` (the four bags), `CharacterReagentBag0Slot`, and `KeyRingButton` left of it (shown
  when `C_ActionBar.ShouldShowKeyring()`). A hunter has nothing extra there: a quiver or ammo pouch
  is a bag in one of the four slots, the ammo itself sits in the character window (`CharacterAmmoSlot`).
- The view of bags you are not carrying (other characters, bank): the header switches tabs (backpack,
  bank, guild bank: shown only, never counted, it changes too fast; Forever has guild banks, but
  the owner is in no guild, so it cannot be tested yet) and characters (the text right of
  the icon).

## Bank Buddy (full mode)
- Opening the bank opens one big **Bank Buddy** window where the game's bank is, as part of the UI.
  Left: the bank's slots, middle: your bags (reagent and key bag too), right: the pockets. The bank's
  bags under the bank, your bags under your bags, always visible.
- The icon: a matching Bank Buddy icon (default), the banker's portrait, your biggest bank bag, any
  bag of the game, any icon. The name Bank Buddy is not changeable.
- Bottom right your money in the bank's black framed box; bottom left what you would have after
  selling (maybe a better name).
- Left click on the icon: the header menu; right click: the settings. Header settings for the bank
  too (some only in the bags, some only in the bank, some in both, as is logical).

## Pockets (the playful ruleset)
Right side of Bank Buddy. A pocket's **kind** says what it is for (owner, 0.1.219): one kind takes
things out of the bank, the others put things away. Bookmark tabs switch between the kinds; each kind
has its own WoW-like icon in its own colour (to remember what it is for) and a short description at
the top of its tab.

| Kind | Does | Colour |
|---|---|---|
| **Pouch** | takes it out of the bank into your bags, for the loadouts you tick | green |
| **Stash** | puts it into the bank at every bank visit; you keep it but never carry it | blue |
| **Hoard** | collects it in the bank for later, or for another of your characters | bronze |
| **Coffer** | never sold, never thrown away; stays where it is | purple |
| **Trade Bag** | always sold (vendor or auction), even what Bag Buddy would keep | gold |

- **Pouches** are many (the tab is a list you build): kits for a loadout or a purpose, e.g. a
  leatherworking pouch for Crafting, bear tank gear for Dungeons & Raids, cat gear for Questing, a
  PvP pouch. Packing takes a pouch out for its loadouts and puts it back for the others. A maker
  helps in a few clicks: "What you wear now" (gear sets), "From a profession" (its tools and the
  materials of recipes that still give skill), or empty (custom).
- **The put-away kinds** are simpler: a list each, as is logical.
- **Hoards** have an owner (whom you collect for): your other characters fill it with what they loot
  and do not need, and a mailbox offers to send it (the one brain above).
- **Contents**: two drop slots, one for the item itself, one for its category (all leather).
- **Loadouts** (owner, 0.1.220): a loadout is the pockets switched on in it plus Bag Buddy's own
  settings (free slots, consumable slots). Questing, Dungeons & Raids and Crafting are built in; you
  can add your own (PvP, Fishing). Every kind can have many pockets. Each pocket's header carries the
  loadouts' icons: click one to light it, the pocket lives in that loadout. No other cross rules.
  A new Pouch lives in none until you tick one; the put-away kinds live in all (untick one by one).
  A Pouch not living in the loadout goes back to the bank; a put-away pocket not living in it leaves
  the item to Bag Buddy.
- **Conflicts** (living pockets only): a pocket naming the item beats one naming its category; at the
  same level a Pouch beats the put-away kinds (what you take, you carry). A Coffer only protects and
  combines with any other.
- One click: everything of a pocket into the bank, into the bags, or dissolve it. No sub-pockets: the
  loadout ticks do that job.
- In the bag view the pockets are discreet: a window beside the bags with tabs, a toggle (off by
  default).

**Pockets are the only rule system** (owner, 0.1.216): they replace the Rules tab, group rules, item
exceptions and the rule popup. Without a pocket Bag Buddy decides by itself. The consumable slot
counts and your category order stay settings: they tune Bag Buddy's own choice, they are not rules.

## Clean-up (the hook for every player, both modes)
One window, a short list (not a long one):
1. quest items whose quest you finished: sure, always at the top;
2. quest items whose quest is not in your log (useful if you took it again);
3. items tied to quests you will likely never go back to (a Dalaran keepsake), and your least
   valuable things. Every former / not in log quest item can be put into a pocket from here.
Questie's database is a dependency: set it on CurseForge with each release (README), and check now
and then that Questie is updated for the game's interface.

## Loot swap (both modes)
When the bags are full, instead of "Inventory is full": "Swap it for <your cheapest item>?" with the
reason on the item; one press throws it away and loots. With loot all (shift / auto loot): left what
the mob has, a line, right what you would throw away for it. The best choice is preselected; OK,
Cancel, or untick loot and the right side follows (loot one, throw one, skip the rest). No rules: the
player thinks there. The same logic can be used elsewhere.

## Swapping a bag (owner, 0.1.249: later; built in 0.1.335, BagSwap.lua)
Changing a bag for another is a chore: empty it, swap it, fill the new one. Bag Buddy does it for
you: drop the new bag on a bag slot (or pick "Swap this bag"), and it moves the old bag's items into
your other bags if they fit, else into the bank (with the bank open, a bank bag can be swapped the
same way), swaps the bag, then puts the items back. **It must work with only the bags** (no bank
open): when the new bag is dropped on a slot away from the bank, the old bag's items go to the
other bags as far as they fit, and Bag Buddy says what did not.

## The widget (full mode)
Like a small quest tracker, not a phone widget: a terse to-do, priority colours as the quest log (red,
yellow, green, grey), often empty. "Go to a bank and pack: few free slots", "Go and sell" (selling
first: more places to do it; the bank when the bags are full of useful things), "Scan the auction
house: it has been a while" (in a city). Bag Buddy's own requests live here too (below).

## Auction house
Bag Buddy's own scan only; no code for other AH addons. The widget says when a scan is due. Full
automation: the scan starts when you open the auction house, only when the price history is stale,
and says to keep it open. Otherwise a button: secondary, not the red call to action.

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
- **Full automation** (see "Two modes"): the bank packs, the bags sort, a vendor sells by itself
  after you have left the bags alone. Maybe not wanted at all.
- **Your own loadouts** (PvP, Fishing) beside the three built in. Maybe not wanted at all.
- **Collecting for your other characters** ("One brain"): what an alt loots and does not need goes
  to its bank for a Send list. Not MVP: the Send lists do the job meanwhile.
- **One click for a whole list**: all of it into the bank, into the bags, or dissolve it. Not MVP.
- **"Try the full experience"** in Sidekick mode: the setup wizard. Not MVP.
