# Bag Buddy board

The one place for what is going on: the active topic, what waits for the owner's test, the backlog.
Kept current by the AI in every session (owner, 0.1.422): update it in the same commit as the change,
and at the start of a session read it first. It holds only what is open: the active topic and the
backlog; closed topics are removed (owner, 2026-12-19: no history here, no list of what to test; a
bug the owner finds goes in as a backlog item). Long-term design is in `docs/vision.md`.

Rules that bind every session (from the earlier sessions, owner):
- One active topic until the owner has tried it in the game and approved it. New requests go to the
  backlog, not into the work. When nothing is active, offer the next topic as a menu.
- No push, merge, branch change or git config change without an explicit ask. Never stage the 22
  mode-only files (file permission changes: `Bindings.xml`, `Cooperation.lua`, `DebugView.lua`,
  `Gear.lua`, `Trade.lua`, the `.tga` and `icon/` files, `tools/*.py`); stage explicit files only.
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

Nothing is in development. The owner picks the next backlog topic.

## Backlog

Grouped by what has to be worked on (owner, 2026-12-19). The order of the groups is a first guess; the
owner decides what comes next. "Decision:" marks what the owner has to say before work can start.

### 1. Packing engine
Pack Bags, Selling, Sending and the sort: the logic itself.
- **Pack logic rework.** It must work with full bags, a full bank and everything full at once: no stop, no
  wrong number, a clear note about what stays. Known: a 68/68 bank stopped a Dungeons pack with "26 items
  still need moving"; vendor items now never go into the bank by plan and fill the bags from the back. The
  same case should be checked for every option, also away from the bank.
- **Selling parks an item although bag room was left (open question).** Selling puts the least important
  carried item into the bank when its count of stacks to take out is larger than the empty slots, but the
  stacks can merge with partial stacks in the bags and special bags' empty slots may not take an item.
  Needs a `/bab debug` right before and right after a Selling at the bank to see the numbers.
- **Counts that look wrong (unconfirmed).** After a Crafting pack and one herb put back into the bank the
  count said 2 where one move back is enough (a swap pair counted as two? a stale count?); a pack's "Move
  items" read 2/2 and then 3/3 (the plan grows between rounds). Needs a run with `/bab debug` after.
- **Sort mark gaps.** A move with the other bank than the pack's, stacks reordered by hand (owner
  question: is a hand-reordered stack a mess?), a changed Carry list or rule clearing the mark, Selling
  staying marked after everything is sold, a lasting "already right" mark on an option.

### 2. Packages, lists and rules
What the Carry / Bank / Keep / Send / Sell lists hold and how they are made.
- **Lists: creating and working.** Go through how lists are made and how they work, and in that decide how
  a deleted default package comes back (where the control lives, one by one or all, who may). The
  "Re-add default packages" button is hidden for now (`READD_VISIBLE` in `PocketTab.lua`; the menu and
  `ns.AddDefaultPackages` stay built).
- **Decision: packages still open.** (a) Camp package (Hearthstone + camping bag): Judge carries them in
  every loadout, a Carry list not lit in Crafting would bank them; light Crafting too, or take the
  Hearthstone out of Crafting? (b) profession and gathering packages (contents to check); (c) quantity of
  one item (camping chair 1 slot; only categories have numbers now); (d) a Bank / Keep / Send / Sell list
  that names a category decides before a Carry slot: keep or let the slot win? (e) free bag space and
  which package fits.
- **MVP package rules not built.** Send gets one recipient per list; one item type goes to one recipient;
  smaller bags collected for alts only if worse than the smallest worn bag, unknown size is flagged; a
  pre-made list for a not-yet-existing alt is offered to a new character with the same name; a
  player-started "take out this package" button (not for Keep, not away from the bank, never partial,
  shows the space needed); equal-detail exclusive conflicts are flagged when the rule is made; when Carry
  lists do not fit, Pack Bags asks which packages to take (default: the most slots filled, then the
  Hearthstone / camp combination, then more whole packages); a recipe picker for Crafting when space is
  short (valid for that pack only, asks to open the profession window when recipe data is missing).
- **Gear rules and filters.** The owner will go through them and raise what is wrong (nothing is decided
  by material, stats or item level; level and skill requirements and complete class restrictions only).

### 3. The widget
The to-do beside the bag bar. Texts are reviewed once, just before the release (see 8).
- **State logic.** The bank step is ticked only after a full pack for selling; a half pack or leaving the
  bank early is not "done"; a started run keeps its state. Loot from quests or dungeons is not a mess. No
  forced selling run without a real space shortage; in a dungeon or raid no vendor suggestion, instead the
  space low-value junk would free, opening the throw-away list. Threshold by research, not by guess.
- **One city run (design).** In place of separate Pack for Selling / Sending / throw away: a shared city
  run, one unpack from the bank, the player picks all or some tasks, state kept like a quest log. A fresh
  scan before auctioning; a "later is better" hint with the expected gold difference only from real,
  sufficient price history; the player may sell now. Sending may be postponed. Do not remove the existing
  separate actions on "might be superfluous". Auction sell has no action yet (undecided).
- **W1. Wording.** The few-slots line says "Go and sell: few free slots"; it should say "Vendor sell: few
  free slots".
- **W2. Colour by urgency.** The few-slots line is lemon yellow when no vendor is near (e.g. the minimap
  says Mulgore), orange-yellow when a vendor is here (a city, a camp or village with a vendor such as Camp
  Taurajo or the Crossroads). Many to-do lines are yellow (throw away, game-setting requests, clickable
  actions, this one): go through all the to-do colours and colour them by importance.
- **W3. Alignment.** The line in the bar sits vertically centred; the owner wants it at the top (confirm
  the exact wording when it is worked on).
- **W4. No growing on mouseover when it all fits.** If the list holds no more than the bar already shows,
  the mouse over the bar must not grow it. Clicking still keeps it open and movable; a pinned list opens
  at its own place.

### 4. Bank Buddy window
- **Decision: free row and junk threshold.** `Free: n / m` level with the bank's `Cost` line; the real Free
  stays large on the right, to its left smaller framed numbers without totals: the most free slots a
  correct pack gives (Bag Buddy icon), after vendor sales (vendor icon), after throwing away worthless
  junk. A junk threshold setting as a share of the player's money (like the auction one; example 0.05%);
  default and limit open. Never auto-delete. Earlier layout requests conflict: clear them first.
- **Decision: opening the two windows.** The normal opening logic of Bag Buddy and Bank Buddy is still to
  be talked through. Possible bug, unverified: "Interface action failed" in combat at the bank with the
  Bank Buddy button or Shift-B.
- **Decision: bag and bank bar, left end.** The default WoW bag icon always there, not movable. The owner
  does not remember the exact idea; do not guess.
- **Filter detail view in the rustic look.** The filter view's header and details (the open kind's lists,
  rows, hover) get the same leather / aged-gold look as the pack screen's flags.
- **Layout and pages, later.** The filters above the pack box will need more room, so the layout may be
  reworked (the pack options are the addon's main step: keep them prominent). The bank's pages will be
  arranged around the pack view; for now a pager shows only when there is more than one page.

### 5. Bag icons
- **Automatic "Your bags" icon.** By default the best / largest equipped bag, refreshed on change, the
  bank's from the bank bags, independent of each other; right click on the bar picks a bag, first entry
  is "automatic" (shows what it would pick), `Reset to best` after a custom pick. Ranking only by facts the
  game gives (no made-up item level). Open: the icon of a character with no bag yet, and the old icon
  choices not carrying over.
- **Own icons' look.** Too light and cartoonish next to the game's bar; darker, matching the game's icons,
  keep the eyes and the recognisable design.

### 6. Auction scan
- **No flicker while a scan runs.** The coin marks on the bag items flickered and "After selling" kept
  changing during a scan. Refresh the prices, marks and the sum only when the scan ends (finished or
  stopped).
- **The scan's progress somewhere else.** A scan took over 2 minutes and stood long at single percents
  between 50% and 80%. The status should not sit on the Scan Prices button (the button can just be
  disabled) but elsewhere in the auction window; candidate: the "Auction prices" companion's status line
  (`ns.ScanStatus()`). Why it stands long at a percent (reading versus pricing stage) is not looked into.

### 7. Safety and tooling
- **Safety review of the in-game actions:** loot swap, trade, vendor, bag swap.
- **Debug export:** six gaps it lists itself (`coverage.notExported`); not complete.
- **The shared AI base repository (`ai-project-seed`):** rules for focused backlog handling, the AFK / Mac
  display rule and the Developer Options template were committed locally; its push failed with a 403
  (access). The template waits for Bag Buddy's debug feature to settle. Not touched from here.

### 8. Just before the release
- **The widget's texts, a serious review.** Not earlier, many functions can still change. The checklist is
  `docs/before-release.md` section 8: every line in a city, outside a town, in a small village, with every
  use case.

## How to keep this board

- A new request: add it to the group it belongs to, else a new group; say so in chat in one line.
- The owner's approval in the game: remove the entry here (and its notes in `docs/before-release.md`).
  Closed topics are not kept.
- Update the active topic when it changes hands (end of session included).
