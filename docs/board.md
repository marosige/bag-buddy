# Bag Buddy board

The one place for what is going on: the active topic, what waits for the owner's test, the backlog.
Kept current by the AI in every session (owner, 0.1.422): update it in the same commit as the change,
and at the start of a session read it first. Test steps live in `docs/before-release.md` section 7
(AFK 1-17); long-term design in `docs/vision.md`. Nothing here is verified in game unless it says so.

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
- Quest and loot items gained on the way are not "irregular". Nothing is deleted, sold, sent or
  auctioned without the player's click.
- No Co-authored-by trailer in commits (owner's earlier instruction; confirm if in doubt).
- Versions: the TOC version changes only on `main` at a release. Topic branches are `feat/<topic>` or
  `fix/<topic>`; commit messages are Conventional Commits; no version numbers in either (owner, 2026-12-18).
  The `0.1.x` numbers in this board are the old commits' names; new rows name the topic or branch.
- Everything in the addon and its docs is English; the owner writes Hungarian in chat.

## Active topic

**Test round (owner, 2026-12-19): the waiting topics, one at a time, in the order of the table below, each tested and perfected before the next.** Done: **1, the widget list** (approved; fixes merged: no hover-open after a Dungeons & Raids pick, a click on the bar gives the kept list there, drag the list onto the bar to reset its place with a blue glow, a reset also lets it go). Done: **2, the selling run named by what it sells** (approved by the owner; the wording of every widget line is reviewed once, just before the release: W6). Done: **3, the icon pair** (accepted for now; the open questions (a) a new character's icon and (b) the old icon choices are not answered, they go with backlog 7 and 8). Done: **4, the keyring's blue light** (approved 2026-12-19). Done: **5, the bank bag's blue light** (approved 2026-12-19; fixed on `fix/bank-bag-light`: the saved view's light is made as the game's bank button makes it). Done: **6, the missing auction price and 14, the scan that never saved** (approved 2026-12-19). Done: **7, settings in the game's options** (approved 2026-12-19; the game's own menu comes back on close, that is Blizzard's behaviour). Done: **8, the kinds' banners** (approved 2026-12-19). Done: **9, Bank Buddy tabs, default packages, Carry slots** (approved 2026-12-19). Done: **10, gear comparison: removed instead** (approved and merged 2026-12-19: no Item stats in tooltips at all; the rules and filters for gear are reviewed later, the owner will raise them then). Done: **11, the debug export's coverage** (2026-12-19: the owner exported at the bank and at a vendor with `/bab debug`, Claude read the file: every calculation present, no errors, no gaps; the bank run planned 5 runs / 45 moves, the vendor window listed 26 stacks and sold nothing; not checked: that the gold glow slots equal the plan's moves, that needed the owner's eyes). Done: **12, the widget's yellow action lines** (approved 2026-12-19). Done: **13, the parked stack** (approved 2026-12-19: the pack runs through, the Tourniquet came back; the tidy move of a lone parked stack is merged but untested in the game, the owner reports it as a bug if it fails; open: why Selling parked an item with free room, needs a `/bab debug` right before and after a Selling). Done: **15, the quest "!" in Bank Buddy's bags** (approved 2026-12-19). Done: **16, the widget review round** (approved 2026-12-19). The test round is finished: all 17 waiting topics are approved or closed. Now: nothing is in development; the owner picks the next backlog topic (the price shows; the owner tried aligning silver and copper in the tooltip, did not like it, and dropped it: the tooltip stays as it was) (`docs/before-release.md` section 7, "AFK 4", `/reload`). Fixes go on a `fix/<topic>` branch per topic and are merged only after the owner's approval.

## Waiting for the owner's game test

All on local `main`, one commit per topic, nothing pushed. Test in this order, one at a time, answer
"ok" or what is wrong before the next (details: `docs/before-release.md` section 7):

| # | Topic | Version | Needs |
|---|---|---|---|
| 1 | ~~Widget list~~ approved and merged 2026-12-19 | 0.1.395-0.1.401 | done |
| 2 | ~~Selling run named by what it sells~~ approved 2026-12-19 | 0.1.397 | done |
| 3 | ~~Icon pair in three styles~~ accepted for now 2026-12-19 (questions go with backlog 7 and 8) | 0.1.396, 0.1.402 | done |
| 4 | ~~Keyring's blue light~~ approved 2026-12-19 | 0.1.403 | done |
| 5 | ~~A bank bag lights its places~~ approved 2026-12-19 | 0.1.404 | done |
| 6 | ~~Missing auction price in the tooltip~~ approved 2026-12-19 | 0.1.405 | done |
| 7 | ~~Settings in the game's options~~ approved 2026-12-19 | 0.1.406 | done |
| 8 | ~~Kinds' header banner~~ approved 2026-12-19 | 0.1.407 | done |
| 9 | ~~Bank Buddy tabs, default packages, slots on Carry lists~~ approved 2026-12-19 | 0.1.408 | done |
| 10 | ~~Gear comparison~~ removed, merged 2026-12-19 | 0.1.409 | done |
| 11 | ~~Debug export coverage~~ checked from the files 2026-12-19 | 0.1.410 | done |
| 12 | ~~Widget's yellow action lines~~ approved 2026-12-19 | 0.1.412 | done |
| 13 | ~~Parked stack that stopped every pack~~ approved 2026-12-19 (tidy move untested) | 0.1.413-0.1.415 | done |
| 14 | ~~Scan that never saved~~ approved 2026-12-19 | 0.1.416-0.1.417 | done |
| 15 | ~~Quest "!" in Bank Buddy's bags~~ approved 2026-12-19 | 0.1.418 | done |
| 16 | ~~Widget review: wait, bottom line, copper, last step~~ approved 2026-12-19 | 0.1.419-0.1.420 | done |
| 17 | Pack options: one click packs, the mark; round two, merged (status steps, empty list opens its tab, quest-log stop fix) | 0.1.421 + branch | `/reload` |

Also untested: 0.1.382 (run price on the widget lines, Waylaid Crate category), 0.1.383 (bag-slot row
with the keyring), the rest of section 6 (Developer Options). Approved already: 0.1.389, 0.1.390,
0.1.391-0.1.393. Settings/Clean Up split: the owner said it works (0.1.406 still to be formally
approved in the list above).

## Backlog

Order is the first guess; the owner decides what comes next.

### Needs a decision first
1. **Free row and junk threshold (Bank Buddy).** `Free: n / m` level with the bank's `Cost` line; the
   real Free stays large on the right, to its left smaller framed numbers without totals: the most
   free slots a correct pack gives (Bag Buddy icon), after vendor sales (vendor icon), after throwing
   away worthless junk. A `throw suggest junk threshold` setting as a share of the player's money (like
   the auction one; example 0.05%); default and limit open. Never auto-delete. Earlier layout requests
   conflict: clear them first.
2. **Bag and bank bar, left end.** The default WoW bag icon always there, not movable. Owner does not
   remember the exact idea; do not guess.
3. **Packages still open** (`docs/before-release.md` AFK 9, `docs/vision.md`): (a) Camp package
   (Hearthstone + camping bag): Judge carries them in every loadout, a Carry list not lit in Crafting
   would bank them; light Crafting too, or take the Hearthstone out of Crafting? (b) profession and
   gathering packages (contents to check); (c) quantity of one item (camping chair 1 slot; only
   categories have numbers now); (d) a Bank/Keep/Send/Sell list that names a category decides before a
   Carry slot: keep or let the slot win? (e) free bag space / which package fits.
4. **Opening the two windows.** Normal opening logic of Bag Buddy and Bank Buddy still to be talked
   through. Possible bug, unverified: "Interface action failed" in combat at the bank with the Bank
   Buddy button or Shift-B.

### Design directions
5. **One city run.** In place of separate Pack for Selling / Sending / throw away: a shared city run,
   one unpack from the bank, the player picks all or some tasks, state kept like a quest log. A fresh
   scan before auctioning; a "later is better" hint with the expected gold difference only from real,
   sufficient price history; the player may sell now. Sending may be postponed. Do not remove the
   existing separate actions on "might be superfluous". Auction sell has no action yet (undecided).
6. **Widget state logic.** The bank step is ticked only after a full pack for selling; a half pack
   or leaving the bank early is not "done"; a started run keeps its state. Loot from quests or
   dungeons is not a mess. No forced selling run without a real space shortage; in a dungeon or raid
   no vendor suggestion, instead the space low-value junk would free, opening the throw-away list.
   Threshold by research, not by guess.
7. **Your bags icon, automatic.** By default the best / largest equipped bag, refreshed on change, the
   bank's from the bank bags, independent of each other; right click on the bar picks a bag, first
   entry is "automatic" (shows what it would pick), `Reset to best` after a custom pick. Ranking only
   by facts the game gives (no made-up item level).
8. **Own icons' look.** The owner's latest review: too light and cartoonish next to the game's bar;
   darker, matching the game's icons, keep the eyes and the recognisable design. Check against what
   0.1.402 delivered before starting.
9. **MVP package rules not built** (from the earlier coordinator session's notes, summarised here because they are not in the repo):
   Send gets one recipient per list; one item type goes to one recipient; smaller bags collected for
   alts only if worse than the smallest worn bag, unknown size is flagged; a pre-made list for a
   not-yet-existing alt is offered to a new character with the same name; a player-started "take out
   this package" button (not for Keep, not away from the bank, never partial, shows the space needed);
   equal-detail exclusive conflicts are flagged when the rule is made; when Carry lists do not fit,
   Pack Bags asks which packages to take (default: the most slots filled, then the Hearthstone/camp
   combination, then more whole packages); a recipe picker for Crafting when space is short (valid
   for that pack only, asks to open the profession window when recipe data is missing).

### Lists (the kinds): creating and working, and getting a default package back (owner, 2026-12-18)
- The "Re-add default packages" button is out of the Home screen for now (`READD_VISIBLE` in `PocketTab.lua`;
  the menu and `ns.AddDefaultPackages` stay built and tested, never shown).
- Task: go through how lists are created and how they work (Carry, Bank, Keep, Send, Sell), and in that
  decide how a deleted default package is added again (where the control lives, one by one or all, who may).

### Widget: the owner's list (2026-12-18, for when the widget is worked on; screenshot: "Go and sell: few free slots" on the bar)
Write down only; nothing started. They belong together with item 6 (widget state logic).
- **W1. Wording.** With few free slots and nothing else to do the line says "Go and sell: few free slots";
  it should say "Vendor sell: few free slots".
- **W2. Colour by urgency, not only by line.** The few-slots line is lemon yellow when no vendor is near
  (e.g. the minimap says Mulgore), orange-yellow when a vendor is here (a city, a camp or village with a
  vendor such as Camp Taurajo or the Crossroads: now is the time; otherwise it is not so urgent). The
  owner then noticed that many to-do lines are yellow (throw away, the game-setting requests, the
  clickable actions, this one): go through all the to-do colours and colour them by importance.
- **W3. Alignment.** The line in the bar sat vertically centred; the owner wants it at the top, not
  centred (to confirm the exact wording of this when it is worked on).
- **W4. No growing on mouseover when it all fits.** If the list holds no more than the bar already
  shows, the mouse over the bar must not grow it. Clicking still keeps it open and it stays movable;
  where the list is pinned it opens where it belongs (at its own place).

- **W5. (done, approved, merged) Drag the list back onto the bar to reset it (owner, 2026-12-19, found while testing the widget list).** Take the kept, moved list and drag it onto the shut two-line widget: the widget shows a blue glow (a selection glow) to say that letting go resets the list's place (as Settings > Windows > To-do list > Reset does), so the Settings page is not needed for it. Releasing elsewhere keeps the new place. Built: `widget.resetGlow`, `widget.dragWatch` in Widget.lua (a blue glow while the pointer is on the bar during the drag).

- **W6. The widget's texts, a serious review (owner, 2026-12-19): just before the release, not earlier** (many functions can still change). The checklist is `docs/before-release.md` section 8: every line in a city, outside a town, in a small village, with every use case. Not started.

### Auction scan: how it looks while it runs (owner, 2026-12-19, seen in the test of topic 6)
- **A1. No flicker while a scan runs.** In the bags the coin marks on the items flickered and "After selling" kept changing during the scan. Wanted: refresh the prices, marks and the sum only when the scan ends (finished or stopped), not while it runs.
- **A2. The scan's progress somewhere else.** The scan took over 2 minutes and stood long at single percents between 50% and 80%. Wanted: the status not on the Scan Prices button's text (the button can just be disabled), but elsewhere in the auction window. The owner brought the idea from when the button was the only place. Candidate: the "Auction prices" companion's status line (`ns.ScanStatus()`). Why it stands at a percent for long (reading versus pricing stage) is not looked into yet.
Not started.

### Later: Bank Buddy pages
- Owner (2026-12-18): the bank's pages will be arranged around Bank Buddy's pack view; for now a pager shows only
  when there is more than one page (the owner has one). Design when the owner picks it up.

### Later: Bank Buddy layout
- Owner (2026-12-18): the filters above the pack box will need more room, so the Bank Buddy layout may be
  reworked; the Packing tab and its rows may move with it. The pack options are the addon's main
  step: keep them prominent in any rework.

### Known bugs and safety work
10. **Sorting stops** with "packing stopped: the character's item decisions changed (your quest log
    changed)". Likely cause found (2026-12-18, not proven in game): the quest-log print included each
    objective's n/m, and packing moves quest items, so each move changed it. Fixed on `fix/pack-options`
    (`ns.ObjectiveShape`); the stop line now shows where the prints differed. Waiting for the owner's test.
    Also found in the owner's test (error "a bag's capacity or family could not be read", Bank.lua:311): a pack
    read the family of a bag slot with no bag in it (no slots, no family); the sort skips such a slot, the
    pack now does too, and the message names the bag. Waiting for the owner's test.
    **Second sight at it (owner's screenshot, 2026-12-18, a pack at the bank):** the chat showed, in order,
    "packing stopped: 23 items still need moving, check space and bank restrictions", "2 into the bank, 7
    into your bags.", "packing stopped: 26 items still need moving; check space and bank restrictions", and
    then "packing stopped: the character's item decisions changed (your quest log changed: was
    "quest3:57517:Supply and Demand4:true1:128:# Large River Croc", now "quest3:57517:Supply and
    Demand5:false1:128:# Large River Croc")". Read the prints as the fingerprint writes them (length:text):
    the objective text is the same, and what changed is the quest's completion flag, `4:true` to
    `5:false`. So the quest "Supply and Demand" was ready to hand in and became not complete while the pack
    moved its quest item (Large River Croc) from the bags into the bank: the game's `IsComplete` follows what the
    bags hold. The `ObjectiveShape` fix (n/m) does not cover this. **Fixed on `fix/pack-options` (waiting for the owner's test):** `ns.QuestFingerprint(true)` (Bank.lua, Sort.lua) leaves the completion flag out; the marks (Rules.lua) keep the full print. Ideas that were weighed: leave the
    completion flag out of the fingerprint a pack compares (it changes with the pack's own moves); or compare
    it only for quests whose items the pack does not move; the Clean Up verdicts stay computed from the live flag.
    The stop line now says what is left ("N items still need moving (a from your bags: Food 3, ...; b from the bank: ...)"), so the next report tells why (not fixed: cause unknown). Also: the two "items still need moving" stops (23, then 26 left) show a pack that cannot finish; with
    the quest stop that may be one cause or a second one: check space and the bank's restrictions.
11. **Safety review of the in-game actions:** loot swap, trade, vendor, bag swap. Not started.
12. **Debug export:** six gaps it lists itself (`coverage.notExported`). Not complete.
13. **Sort mark gaps:** a move with the other bank than the pack's, stacks reordered by hand (see
    owner question (a)).

13d. (done, merged) **Pack option tooltip: the numbers by direction (owner, 2026-12-19):** the tooltip of a pack option says "N items to move" and then, on two lines, how many come from the bank into the bags and how many go from the bags into the bank ("x from bank to bag", "y from bag to bank"). The count is `plan.misplaced` (`ns.PackMoveCounts`, Bank.lua); the tooltip line is in `BankBuddy.lua` (`Option`, the `OnEnter`). Belongs with the pack options; not started.
13c. **Filter detail view in the rustic look (owner, 2026-12-18):** the filter view's header and details (the open kind's lists, rows, hover) get the same leather / aged-gold look (the pack screen's flags have it, approved by the owner), optimised in its own task. Not started.
13a. **Pack logic rework (owner, 2026-12-18):** the owner will rework the packing logic. It must work with full bags, a full bank and everything full at once: no stop, no wrong number, a clear note about what stays. Known so far: a 68/68 bank stopped a Dungeons pack with "26 items still need moving" (vendor items, quest items, bags); vendor items now never go into the bank by plan and fill the bags from the back (branch `fix/pack-options`); the same case should be tested for every option, away from the bank too. Not started.

### Other repositories and rules
14. The shared AI base repository (`ai-project-seed`): the rules for focused backlog handling, the
    AFK / Mac display rule and the Developer Options template were committed locally; its push failed
    with a 403 (access). The Developer Options template waits for Bag Buddy's debug feature to settle.
    Not touched from here.

## How to keep this board

- A new request: add to the topic it belongs to, else a new backlog entry; say so in chat in one line.
- A commit that finishes a topic: move it to "Waiting for the owner's game test" in the same commit,
  with its `before-release.md` entry.
- The owner's approval in the game: remove the row here and its AFK entry there.
- Update the active topic when it changes hands (end of session included).

- **Investigate (owner, 2026-12-18, pack options):** after a Crafting pack and one herb put back into the bank the count said 2 where one move back is enough (a swap pair counted as two? a stale count?); and a pack's "Move items" read 2/2 and then 3/3 while it ran (the plan grows between rounds). Both unconfirmed; needs a run in the game with `/bab debug` after.
