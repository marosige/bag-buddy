# Bag Buddy - project notes (for Claude sessions)

WoW addon for **WoW Forever** (Blizzard's "Camelot" client: Classic Era content on the modern engine, `## Interface: 16001`).
It runs the game's own bags and bank by lists the player can see, for casual players. The owner writes Hungarian in chat;
**everything in the addon, its code comments, docs and commits is English.**

These notes say what is true today (rewritten 2026-12-29). The history of how it got here is in git: `git show 2161126:CLAUDE.md`.
When something changes, change its line here; do not add a paragraph that supersedes another one.

## Where things are written
| File | What | When |
|---|---|---|
| `docs/board.md` | what to test in the game (T1, T2, ...), what the owner has to decide (D1, ...), the active topic, the backlog | read first in every session, keep current in the same commit |
| `docs/vision.md` | what Bag Buddy is and does: **the main rule**, it overrides these notes where they disagree | before changing what the player sees |
| `docs/lists.md` | every filter, which list decides, the default lists and why | before touching lists, filters, decisions |
| `docs/ui.md` | how every page is built and looks | before any window |
| `docs/before-release.md` | the owner's in-game tests; section 0 is the short route, section 7 the AFK list | add what only the game can settle |
| `docs/wowhead-check.md` | how to read Wowhead's Forever data again | when a patch changes it |
| `docs/design.md`, `docs/filters.md`, `docs/blizzard-sort.md` | older designs: only their item data and the notes on the game's own sort are current | for reference |

When the owner decides something new, `docs/vision.md` gets the new decision in the place of the old one, not beside it.

## How to work (owner)
Normally, one active topic:
- One bug or change at a time, until the owner has tried it in the game and approved it. No parallel fixes, no side trips.
- A new request or observation goes into the backlog, not into the work: added to the topic it belongs to, else as a new one.
- When nothing is in development, offer the next backlog topic, or another to pick: a menu, on the phone a short text. Check the code and
  `git log` first, so nothing already built is offered. The owner decides.
- Answers to the owner: short, in Hungarian. Never claim something was verified in the game: nobody but the owner can.

AFK mode, only when the owner says they are away:
- The requested topics may be prepared in parallel, each on its own branch in its own work folder, until a topic needs the owner's test, the
  limit they set is reached or the list ends. Nothing is merged or pushed while they are away unless they said so.
- Branch and folder names are neutral and say the topic: no employer, brand, abbreviation or account-derived name; if an
  automatic name has one, rename it before the first commit, or stop and say so.
- The app's active work folder and other work stay where they are: never move, reset or overwrite them. A work folder stays outside
  the game's `Interface/AddOns`, which the game scans.
- On the owner's Mac: the display may sleep, the machine stays awake until the work and its report are done, then it may sleep. Never
  force sleep while another app works.
- Each finished topic goes on the review list (`docs/before-release.md` section 7) in the same commit: branch, what changed, the concrete
  in-game test, status. On return they are shown and tested one at a time; what is not approved stays on its branch.

Git:
- The repo root IS the addon folder: the owner `git pull`s it into `Interface/AddOns/BagBuddy`.
- No push, merge, branch change or git config change without the owner's word; to `main` only when they say so, never a force push. Stage
  explicit files only.
- Branches `feat/<topic>` or `fix/<topic>` (or the one the session was given). Conventional Commits, no trailers, no version numbers.
- The TOC `## Version:` changes only on `main` at a release, when the owner says so. `0.1.x` numbers in comments and docs name old commits.
- `make-zip.sh` builds the CurseForge zip into `dist/` (ignored). A new game file goes into its `FILES` list. Do not hand the owner zips.
- Never write a workplace, brand, abbreviation or account-derived name, or the SavedVariables account path, into files, commits,
  branch names or replies.
- Sibling addons with the same conventions: `marosige/trainer-buddy`, `marosige/macro-buddy`, `marosige/TankBuddy`.
- License MIT. The addon is not released: no legacy code, no migrations, nothing that recognises or converts older saved data.

## Rules that never bend
**The player's things**
- Nothing is deleted, sold, sent, posted or accepted without the player's click. The one exception: vendor auto-sell, switched on by the
  player and only for item types this character approved before (in Light: the grey junk).
- **Deleting and posting work only inside a click, one for each click** (`DeleteCursorItem`, `C_AuctionHouse.PostItem` / `PostCommodity`: the
  game's hardware-event rule). Never from an `OnUpdate`, a timer or an event, never a queue. The smoke test refuses anything else.
- Never guess: an unknown fact is nil, matches no filter and protects from Sell and from deletion. Never invent a price. Do not lower a
  safety or evidence threshold to make something work.
- An item that a quest in your log uses is never sold or thrown away, whatever list it is on. Loot and quest items gained on the way are not a mess.
- No hidden rule: what an item gets, a player can see on a list, change and delete. What is on no list stays where it is.
- One thing moves items at a time (`ns.AcquireInventoryAction` / `ns.ReleaseInventoryAction`); a run checks each stack by its identity, stops
  on an uncertain outcome and never clears a cursor the player filled.

**The game's UI**
- **Never assign a global of the game**, not even `StaticPopupDialogs = StaticPopupDialogs or {}`: that once blocked the Hearthstone. Only add
  keys to its tables. To find taint: `/console taintLog 1`, reproduce, read `_forever_/Logs/taint.log`.
- **Never open or close bags from addon code**: item use is then blocked. Only a secure button that clicks the game's hidden backpack button does.
- Never set `button.bagID` on an item button: bag from the parent's `SetID`, slot from its own.
- The game's sort and bag buttons are never replaced or wrapped: hidden (alpha 0, no mouse) with ours beside or over them. Post-hooks only.
- At vendors, mailboxes, auction houses and trades the game's window stays untouched; ours is a companion beside it.
- Never change a game setting or a saved key binding by itself. The widget asks, a click is the yes, the old value is kept
  (`db.gameChanges`), Settings > Farewell walks it back.
- Protected things (secure buttons, panels, `BankFrame`) only out of combat: check `InCombatLockdown`, redo at `PLAYER_REGEN_ENABLED`.
- No code for other auction addons; next to another bag addon only the Make Room level runs.

**The look**
- It must look like Blizzard made it: the game's own templates and atlases, everything built from `UI.lua` / `SidePage.lua`. Every atlas goes
  through `ns.SetAtlas` with a fallback. No needless extras, no AI slop, few settings, few tooltips; say a thing once, briefly.
- Words the player sees: Carry, Bank, Send, Sell, "list"; Make Room, Light, Full; "auction", never "AH". A Settings row's grey line has 60
  letters at most (tested).

## Names: the code against the screen
| Code | Screen |
|---|---|
| pocket | a list |
| level keys `sidekick`, `enchanted`, `full` (`ns.LEVELS`) | Make Room, Light, Full |
| loadout keys `quest`, `raid`, `craft`, `pvp` (`ns.LOADOUTS`) | Questing, Dungeons & Raids, Crafting, PvP |
| pack actions `pack`, `sell`, `mail`, `town` | a loadout's pack, Selling, Sending, the town run |
| places `bags`, `bank`, `send`, `sell` (with `sellTo` = `vendor` / `ah`), `stay` | keep in bags / in bank / send to / sell / leave where it is |

`ns.Level()` is the level; `ns.Mode()` has two values (Light counts as `full`), `ns.Full()` = Bag Buddy runs the bags, `ns.Enchanted()` =
Light, `ns.SimpleLists()` = Light's lists. New UI must ask one of them.

## How an item gets its place
1. `ns.Facts` (Rules.lua) reads what the game says of an item (cached; tooltip lines through `C_TooltipInfo`, exact link).
2. `ns.Judge(e, ctx)` (pure) says **what it is**: a category (`ns.GROUPS` key) and why. `ns.Context(mode)` = the character in a loadout.
3. `Filters.lua` says whether a filter takes it. A filter's key is `<what>` or `<what>@<which>`: what = a family (`parent:<id>`, `ns.FAMILIES`), a
   category or a type (`subclass:c:s`, `for_<CLASS>`, `role:<role>`, `mygear`, ...); which = a fit (`ns.FIT_SETS`), its numbers in `ns.FILTER_RULES`.
4. `ns.Decide` (pure) hands all entries to `ns.ApplyLists` (Pockets.lua): `ns.PocketHits` finds the lists that take it, narrower first, then lit
   Carry, Send, Bank, Sell, unlit Carry, then "all of it" before an amount, then the lists' order. Amounts (`p.amounts`) are stacks; the
   larger demand of the lit lists counts, the rest goes to the next list, else the bank.
5. `SellTo` (Rules.lua) picks vendor or auction: bound and grey to a vendor; an auction when, after the 5 % cut (`ns.AuctionPays`), it pays 20 %
   more and a share of your money (`db.ahShare`, `ns.AHMinGain`) more; without a price by kind (materials, recipes, green gear to auction). Never
   seen at auction in 3 full scans = a vendor, a rare one or a recipe is the player's to decide. A group of the Sell list can say where.
- `ns.PlaceOf(bag, slot)` = the place, always fresh: **what acts asks this**. `ns.ShownPlace` = the same, decided once a frame: **what draws asks this**.
- An item's tooltip on any frame of ours (a parent named `BagBuddy...`) has the bag's lines, for an item of yours; not for worn bags or another character's.
- The bags are decided together with the open bank, else with the bank as last seen (`ns.RememberedBank`, `db.bank`, `db.warband`,
  `db.bankTabs` for its shape), so every view says the same.
- What a list cannot sell and nobody buys (finished quest items) is `e.discard`: a trash can, last in the bags; deleting is a click.
- Lists are kept per character in `db.pockets[charKey]`, each level's own set in `db.listSets`. An alt's lists use that alt's saved
  counts, tags and level, never the active character's; missing counts are unknown, not zero.
- Defaults: `ns.DEFAULT_PACKAGES`, `ns.DEFAULT_SINGLES`; Settings > Lists > Reset (`ns.ResetLists`). Light starts empty (`ENCHANTED_PACKAGES`).
- Marks of Honor and each battleground's own items are categories (`ns.BG_ITEMS`, the family "Battlegrounds"), judged before any quest rule and
  never finished-quest leftovers. The default Bank list has them; "Battleground supplies" is a Carry list lit in PvP only.
- A quest series with many items (Green Hills, Shredder Manual) is one entry in `ns.QUEST_SERIES`, judged before any quest rule. Waylaid
  Crates (`ns.WAYLAID`) and library books are categories too; in the librarian's city `ns.CheckLibrary` asks once per visit.
- Camp recipes' materials count as your professions' (`ns.CampMats`), also when the recipe gives no skill point.
- A Send list with the filter `use` ("What they can use") takes what the Sell list would sell and its people can use (`ns.SendTo`: recipes, materials,
  class items, lockboxes for a rogue, gear by role tag): never bound, quest or grey items. Without such a list nothing is sent by itself.

## Speed: keep it so
- Item-data events count only for an item Bag Buddy read or waits for (`ns.ForgetFacts(itemID)`, `ns.AwaitItem`). `ns.Once(fn)` = once on the next
  frame, for handlers of event storms. No polling.
- `ns.ApplyLists` prepares the lists' filters once (`Ready`).
- A pack sends up to `BATCH` 12 moves together, each checked on its own, and goes on when all have arrived. A sort is a merge round and two
  rounds of swaps, however messy the bags are. Item moves need the server: wait for the slots, never assume.
- While an auction scan runs (`ns.ScanRunning`) the marks and sums stay as they were; one refresh when it ends.

## File by file
Each file's own head comment says what it does; its comments carry the owner's reasons with dates. Beyond that:

**BagBuddy.lua** saved variables (`ns.DEFAULTS`), the event bus (`ns.On` / `ns.Fire`: `rulesChanged`, `placesChanged`, `settings`, `icons`, ...), slash
commands. **Companion.lua** the levels. Between Light and Full it switches at once, to or from Make Room after a reload.

**UI.lua** windows, rows, item slots (`UI.BagItemButton`, `UI.FillBagItemButton`), the icon pair (`UI.IconOf`, `UI.BuddyIcon` are the only place that
turns `db.iconStyle` / `iconBag` / `iconBank` into a picture), `UI.Companion` (beside a game window, past every panel the game laid out; without
room it steps aside and comes back).

**SidePage.lua** the one page of vendor, auction house, mailbox and trade (`docs/ui.md`, "One page for all of them"); two views, List and Detail.
What a place lists and does stays in its file. A new companion is built from it. Only the auction house's has the look of the game's Sell tab
(`opts.look = "auction"`, 460 wide). Settings > Side windows: each opens as you left it, always List or always Detail (`db.pageStart`).

**Pockets.lua, Filters.lua, PocketTab.lua** the lists, their filters, their window (Bank Buddy's right side). Each list is a card with its contents as
slots; groups in Bank and Sell are headings, a Sell group can say vendor or auction only (`ns.SectionOnly`). A remembered bank item at the mouse is ours, not the game's cursor
(`ns.HoldItem`, `ns.HeldItem`, `ns.DropHeld`): only a list takes it.

**Marks.lua** the small mark top left (coin, gavel, banker, backpack, letter, trash can, "!" in progress, "?" to hand in), the light under the mouse
(`ns.Spotlight`: nothing is lit until the mouse is on a pack option, list or slot) and the game's own quest border on our buttons.

**Sort.lua, SortOrder.lua** from the top: what lit Carry lists hold, in their order, then the rest by group (`ns.SORT_GROUPS`: fixed). From the back:
throw-aways, junk, vendor, auction, what is sent, what goes to the bank. Bags the game is told to ignore are left alone; the reagent bag takes
reagents only. Light keeps the game's order for what is on no list. A parked stack is never merged.

**Bank.lua** the packs. `STEPS`: stacks put together where room is short, swaps, then the run's two phases, round after round until nothing moves.
- Lack of room is no error: the run ends well and says how many stay, of what and why (`ns.PackLeftLines`). A stop is only for what cannot be verified.
- A changed list during a run starts it over (`ns.PackAgain`), never an error.
- What a vendor takes is never put into the bank by plan; it is taken along when it fits, and makes way in a full bank or full bags.
- Selling and Sending bank what belongs in the bank; what you would keep with you waits unless there is no room. What Selling puts away from
  "leave where it is" is remembered (`db.parked`, exact stacks) and the next pack brings it back; `/bab parked` lists it.
- `ns.PackPlan` plans what a click would do, read only: the numbers on the options, their tooltips and the debug export come from it.
- The marked option is what the bags were last packed for (`ns.PackedLast`). A click on an option is the pack itself; no other button.

**BankBuddy.lua, BankView.lua** the game's bank window made wider with your bags and the lists beside it, and the same window from memory away from the
bank (padlock, nothing moves out of it). One search over both. Every change to the bank's window is undone when it closes. B = your bags, Shift-B =
your bank; one closes the other.

**BagWindow.lua, BagButton.lua, ReagentBag.lua** the game's combined bag dressed as Bag Buddy: icon, title to drag, gear, Sort Bags, Clean Up, the
reagent bag, keys and bag slots under it. Slots from the top left (`db.bagStart`).

**BagSwap.lua** a bag dropped on a full one, or a full one taken off. The game refuses it and takes the bag back before our hooks see it, so
`ns.BagLifted` remembers the bag lifted last and the game's error (`ERR_BAG_IN_BAG`) starts the run: **never remove that again**. A bag slot with no bag
has a nil family.

**Cleanup.lua, MakeRoom.lua, Loot.lua** what to throw away. Clean Up asks once, the yes deletes the first, "Delete next (N)" one more for each click. The loot
swap does one pair for each click and values the loot and what is thrown away alike (vendor, or auction after the cut, by the exact name).

**Merchant.lua** sells the listed stacks on a click, the cheapest first so the dearest can be bought back; approvals per character
(`db.vendorApproved`), auto-sell. **Money.lua** "After selling:".

**Auction.lua** the scan: asks once (`ReplicateItems`, the server answers every 15 minutes), only the first `REPLICATE_ITEM_LIST_UPDATE` is the answer; reads
twice and keeps only what reads the same; then you can leave, the prices are worked out in the background and saved at once. 14 days, per faction
and ruleset (`ns.AuctionKey`). "... of the Tiger" gear has its own price: always go through `ns.PriceKey(itemID, link)`. A looked-up price
counts as today's (`ns.KeepLookedUpPrice`). A day's record is `{ price, auctions near it, low = cheapest, up = pieces up }`; `low` / `up` nil = not known. Neutral auction houses are kept apart and never priced from. `/bab scancheck` tests without the server.
**AuctionSell.lua** what to list it for (`ns.PriceAdvice`, `ns.RecommendedPrice`, `ns.ListingPrice`; modes in `ns.AH_PRICE_MODES`), the page, and the card
with its chart for every companion (`ns.HistoryView`; `docs/ui.md`, "The card and its chart"). The recommended price (pure, with the reason in `ns.PriceWhy`):
- A day's deposit is next to nothing (`advice.long`): no hurry. The middle price of what is up, at most a fifth over the cheap ones (`ASK`), never under
  your average, a step lower each time it came back. Not on a day over 10 % above your average (`HIGH`): such prices fall back, so sold fast. Measured on 7
  scans: a little over the cheapest paid worst, a fifth over 3-5 % better than selling at once.
- Only the 8-hour deposit is small (`advice.patient`): your average on a cheap day, else the cheap average.
- Else 1 copper under the cheapest, unless that is under your average, far over it, or only a few are cheaper (`ns.FewCheaper`). At most 20 up at under half
  your average (`THIN`): your average. Never over what a vendor sells it for (`ns.VendorCap`).
- The recommended time (`ns.RecommendedTime`) goes by the deposit against the gain; never 8 hours from 22:00 to 04:00.
- Once asked about on this visit, an item's tooltip says the price it is listed for (`ns.ListedUnit`); vendor or auction is decided by the scans alone.
**AuctionMirror.lua** the item on "Detail" in the game's own Sell tab, price, time and quantity both ways. It leaves alone another addon's page, a question
of the game's, a tab you picked and an item you put there yourself; it never posts.
**AuctionLog.lua** what became of your own auctions, read from the letters' headers and invoices; never opens a letter (that marks it read).
`db.auctionOn` off = no scan, no window, no auction price anywhere.

**Mail.lua, Trade.lua** fill a letter or a trade on a click, never over a draft, a reply, money or a cursor item. **Cooperation.lua** requests by mail are
switched off (`ns.REQUESTS = false`, not for the first release); in letters never write `|`, the game reads it as its own codes.

**Gear.lua** what gear is good for and whether it beats the best you own for that role and place. "Better" / "worse" only when clear in two views (`CLEAR`);
an effect in words or a set never loses. No score, no talents. The weights are our own coarse numbers: never copy an addon's or a guide's table (Pawn
and RatingBuster have licences that forbid it).

**Widget.lua** our bag bar in the place of the game's (built only out of combat, away during Edit Mode) and the to-do over its bag slots. The texts and
their order are pure (`ns.WidgetTasks`), so test them there. Rules (`docs/vision.md` "The widget"): empty is the goal; the most urgent
first; at an open window only what to do there; no "...". In a battleground nothing about throwing away or making room; bags not packed for
PvP are a red warning there, and a call to the bank while you queue (`s.pvp`, `s.queued` from `GetBattlefieldStatus`, `s.pvpReady`). The town run is `ns.TownRun` (pure), its choices in `db.town`: it never posts, sells or sends.
Keys are overrides, never saved bindings (`ns.KeyPlan`).

**Options.lua** the settings page: `SETTINGS` (one entry per row), `SECTIONS`. **Minimap.lua** left Clean Up, right settings.

**Debug.lua, DebugView.lua** the export and the reader for whoever checks the calculations; one `CATALOG`. It reads only, calls the real functions and
says itself what it does not hold; every new saved table belongs to one of its sources.

**MaterialSkills.lua, Notes.lua** data: skill ranges from Wowhead's Forever pages, hand-written item notes.

## The Forever client
- Many old globals are missing (`_G.GetSpellInfo`, `GetActionText`, ...) and `GetCoinTextureString` throws: use `C_Container`, `C_Item`, `C_Spell`, `ns.Money`.
- `UnitName` returns name, **surname**: use `ns.FullName()` and `ns.CharKey()`. `GetRealmName()` is empty: `ns.Ruleset()`.
- Forever is `WOW_PROJECT_ID == WOW_PROJECT_CAMELOT`. Its items and zones are Classic Era's, its windows Mainline's (ScrollBox loot window, tabbed bank).
- Tooltip stats and requirements are read with the client's own strings; library books, supply crates and town names only in English.
- An auction row's `buyoutAmount` is for one, not for its `quantity`.
- The bank is `BankFrame` + `BankPanel`, its tabs are bags (`C_Bank.FetchPurchasedBankTabData(type)[i].ID`), character and warband (`Enum.BankType.Account`).
- An addon is on for a character only when `C_AddOns.GetAddOnEnableState(name, UnitGUID("player"))` says All.
- `ContainerFrameItemButtonTemplate` shows `BattlepayItemTexture` at first: hide it on our own buttons.
- A new or changed texture needs a full game restart, not `/reload`.

**Look things up instead of guessing**: the client's interface source is Gethe/wow-ui-source, branch `forever` (functions, events with
their fields, templates, frame members). The client's tables are on `wago.tools/db2/<Table>/csv?build=<build>`: `UiTextureAtlasMember` (which pictures
exist; the names there may end in `-2x` or `-c60`, the plain name works), `GlobalStrings`, `AreaTable` (some zone names end in a space), `UiMap`.
Whether something is refused in combat, and how it looks, only the game tells.

## Checking a change
- `python3 tools/smoke-test.py [seed]` runs the real files against a mock of the game (needs `lupa`; about 5 seconds). Run it with two or three
  seeds before every commit; add a test with every change of logic. Keep logic in pure functions so that it can be tested.
- It also guards the code: calls that delete, sell, post, send or move are allowed only in the files listed in `GUARDED`; no global of the game
  assigned; one name, one function; no old widgets outside `UI.lua`. `make-zip.sh` checks that the zip has every file the addon loads.
- `luacheck *.lua`: no errors (it warns about the game's globals).
- The owner also has Bagnon installed: with it on, only Make Room runs, so it is off when testing Light or Full.
- Textures come from `tools/make-*.py` (Pillow, numpy).
- What only the game can show goes into `docs/before-release.md` as a concrete step, with a T line on the board's list.

## Decided against: do not bring back
Copying the game's sort or its presets; a window to order the groups; a Keep list; a "Pack Bags" button beside the options; a menu
or right-click on the bag icons; tabs between Clean Up and Settings; gear filters and the gear review in the bank; approvals at the auction house;
a second search box; tooltips or a scroll bar on the widget; notes that repeat what a row or a dot shows; "Sidekick", "Enchanted Bag" and
"Standard" as names; item scores.
