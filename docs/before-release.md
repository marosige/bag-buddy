# Before the release

The owner's checklist for the big test at the end (owner, 0.1.340). Each item needs the game.

## 0. The short route (2026-12-30): about half an hour, the most important first
What was built since the last time in the game, in the order you walk it with one character. Everything below this section is
the long list, for later; what is on it at all, numbered T1, T2, ..., stands on top of `docs/board.md`. Some old lines below name things that
are gone (a Keep list, request letters, eyes): the line with the later date holds. **When something is wrong: go on, note the stop's number, take a screenshot, and type `/bab debug` right
after it** (then Reload in its window). Red Lua errors matter most: `/console scriptErrors 1` before you start.

**Before** (3 min): pull, then close the game and start it again (new files and pictures, a reload is not enough). In Settings >
Bag Buddy the level is Full. Settings > Your gear > Your roles: tick yours.

- [ ] **1. Anywhere, the bags** (3 min). Open them, look at five weapons or armor pieces: under the prices "Good for: ..." and
  better or worse than yours. Right? Say which one is not. A Mining Pick has none; a one-hander is held against the staff you wear, named
  once. No error on opening, closing, sorting. (6h)
- [ ] **2. Clean Up: one item for each click** (3 min). Tick two worthless things, "Delete (2)", yes: the first is gone at once, the
  button says "Delete next (1)", a click deletes the second. This was changed because the game allows no more than one for each click:
  if it says "blocked" or nothing goes, stop here and tell. (section 2)
- [ ] **3. A capital's bank, bags as they are** (5 min). Bank Buddy > Questing. All that has room moves in one click, the bags are in
  order, no red "Stopped"; what has no room is in the chat. Click it again: "Already set" or "No room". (6i)
- [ ] **4. Still at the bank: the town run** (3 min). Put something to sell at a vendor, for the auction house and for a letter into
  the bank first if there is none. The bar's line "Pack for Town" (with only some of them "Pack for Selling" or the like), a click:
  all of it comes out at once. The list by the bags has its steps with boxes; a click on a box leaves it out. (6j)
- [ ] **5. The auction house** (6 min). "Scan Prices" when the list asks for it, wait for "you can leave". The list's prices look
  sensible, "Detail" has the chart, and the same item stands in the game's Sell tab with that price; post one thing. The step on the bar
  goes to the next when all is posted. (6b, 6f, 6l)
- [ ] **6. A vendor and a mailbox** (4 min). Vendor: the ticked list, "Sell N items". Mailbox: "Fill letter", then Send yourself. Each step gets
  its green check. The last line sends you back to the bank, where one click packs for the road and the run is gone. (6f, 6j)
- [ ] **7. Away from the bank: Shift-B** (2 min). The saved bank opens, the search finds something in it and in your bags; put one
  item of the bank on a list. (6d)
- [ ] **8. Later, with full bags: the loot window** (when it happens). "Bags Full" beside the loot: tick one, "Delete and loot": that one is
  deleted and the loot is in your bags; with several ticked one more for each click. (section 2)
- [ ] **9. In any fight** (when it happens). Right-click the minimap button: a chat line, no "Interface action failed". (6k)
- [ ] **10. When you go for a battleground.** Settings > Lists > Reset to defaults first (it makes the lists new, your own changes go). In the queue the
  widget asks to pack for PvP, at the bank a click does it. (6m)

## 1. Prepare for testing
- After the changes have actually landed on main, use the main version in the existing game through
  the usual update process. Back up the addon and saved variables first; preserve the player's
  settings, approvals and custom artwork. Restart the game when updated assets require it. Confirm
  Bag Buddy loads. Disable other bag addons only with the player's agreement and restore their
  previous state afterwards.
- An isolated test is optional: use a separate game copy and `_forever_` folder, with the candidate
  addon as `Interface/AddOns/BagBuddy`. Do not overwrite or link over the existing installation or
  its artwork. Fresh test settings have auto-sell off and no approvals; do not copy existing saved
  variables into that test.
- Before visiting a vendor, ensure auto-sell is already off. If its existing setting is unknown or
  enabled, do not open a vendor in full mode for the inspection; use the isolated test instead.
  Preserve the player's settings unless they explicitly choose to change them. Use ordinary items
  for inspection only: do not press Sell, Delete, Swap, Send, Accept or Pack Bags in this pass.
  Actual sales, deletion, attachment, trade and movement tests are separate, explicitly chosen
  disposable-item tests. Tests below that change approvals, lists or settings belong in the isolated
  test unless the player explicitly agrees; preserve and restore their existing choices.

## 2. Companion windows and safety
- With automatic vendor selling already off, open each host and verify its separate companion appears beside
  it, stays on screen at both edges, and leaves the game's controls unchanged. Close with the host's
  close button and Escape, and by walking away; the companion must close. Reopen each host and check
  it returns. Also close the companion alone: no operation may continue. Repeat at small screen sizes,
  different UI scales and after moving or resizing the host; controls and long values must remain
  accessible.
- (0.1.380, `/reload`) At the mailbox press K: the professions window opens right of the mail, the
  Mail window moves past it (smaller if it must), never over it; close the professions window: the
  Mail window is back beside the mail. On a narrow screen it may step aside while the professions
  window is open, with no chat line, and return after. Do the same with "Ask for items" open, with a
  letter open (Review request), at a vendor and at the auction house. Close the mailbox while the
  professions window is open: nothing of ours stays or comes back.
- With sale candidates in the bags, open the vendor and inspect the item names, counts, new/approved
  status and value without pressing a sell button. In the gear's menu forget the approval of one item, then
  all of them; reopening must preserve the removal for this character. Uncheck an item, change
  the bags, and verify it remains unchecked. Forget approvals must clear the visible selections and
  they must stay cleared after a refresh. With auto-sell off, no vendor sale happens on opening. If
  the list omits items, check the chat warning and GUID support.
- In the separate opt-in sale test, close and quickly reopen the vendor, close the companion before
  the delayed work starts, and try a screen too narrow for a readable companion. No old visit or
  hidden panel may sell. Only visible, previously approved items currently marked for a vendor may
  be sold automatically.
- In a separate opt-in disposable-item sale test, select a previously unapproved ordinary item and
  press Sell 1 item. A confirmed sale may add its type to this character's approvals; a rejected,
  interrupted or unconfirmed first sale must not. Repeat with a changed stack, Keep protection,
  changed rules, combat, a held cursor, and by closing the vendor companion before the next stack:
  no later stack may be sold. Check another character has no inherited approval. If buyback or
  money verification is unavailable, the queue must stop and say it could not verify the sale.
- Clean Up (2026-12-25). Full and Light: "Review: List / One by one"; no ticks; on a row two buttons ("To list..."
  opens the lists, "Keep" moves it under "Kept", "Delete" takes it back); "Delete (N)" leaves the skipped ones; one by
  one is a lower window with the arrows, "Keep" and "Delete" ("Sell" at a vendor). Make Room: untick one, close,
  reopen: still unticked; in Full it stands under "Kept".
- B and Shift-B (2026-12-25, away from the bank): B opens the bags, Shift-B the saved bank with the bags closed; B then
  opens the bags and the bank closes; Shift-B, Escape or the X on the bank leaves everything shut. The bank bag on the bar
  and your own Key Bindings key do the same. At a banker with bags opened before: the X and Shift-B leave all shut
  (walking away may bring those bags back). In combat the two can overlap. Make Room's card names what it does.
- At a banker (2026-12-25): the game's bag window does not flash at the bottom as the bank opens. During a pack the
  title is on two lines ("Packing for" / "Dungeons & Raids"), inside the window, above the steps.
- Selling and Sending (2026-12-25): an item with the bank mark (e.g. a fishing pole on the Bank list) goes into the bank
  even with room to spare; what stays with you stays.
- Change a list while a pack or a sort runs, and right after one, then click the option again (2026-12-25): no
  "stopped: the lists changed"; the run starts over with the new lists and finishes. "the lists keep changing" must not
  show (if it does, note what was on screen).
- The bar's bag: the free slots are on its icon, follow the Free slots setting (Blizzard, Bag Buddy, not shown) and change at
  once; its tooltip has the name and key only.
- In Clean Up, inspect the deletion confirmation but cancel it. A stack without a readable item GUID
  must not be selectable. In a separate disposable-item test only, change a selected stack or put it
  on a list after opening the confirmation; confirming must not delete that stack. The game deletes one item for
  each click (2026-12-29): with three ticked the yes deletes the first, the button says "Delete next (2)", a click deletes
  one more, without a question; one line "deleted 3 items." at the end. Between two clicks change a tick, or close Clean Up:
  you are asked again. Enter combat or hold another item before a click: nothing is deleted, the cursor is not cleared. If the game asks for confirmation, handle or cancel it
  yourself; Bag Buddy must not dismiss it or claim an unconfirmed deletion.
- At a mailbox, inspect the recipients without pressing Fill letter. In a separate explicit test,
  fill but do not send a letter, change or close the host while filling, and check that filling
  stops. Locked attachments must not occupy a planned slot or redirect the letter. With many
  recipients or long names, scroll to the end: "This letter" and "Next letter" are on every row
  and the Fill letter button stays visible on a short screen.
  Open an inbox letter: neither the recipient panel nor request review should cover the mail frame or
  the open letter. Open request review, use Back, then close it with Escape in a separate attempt;
  no other companion should reopen after Escape, and the game's letter must remain untouched.
- Requests in one letter (0.1.375, `/reload`): at a mailbox on the Inbox page click "Ask for
  items", pick whom under "To:" (one of your characters, a friend, any name), tick Tank gear, Melee
  damage gear and First Aid, then "Fill request": the Send Mail page opens by itself with that name,
  the subject "Bag Buddy - Item Transfer Request" and the notice line followed by three request
  lines. Type something on a letter first: the click replaces it. Nothing is sent. With money, COD,
  an attachment, an item on the cursor or a reply open nothing changes and one chat line says why.
  Send it to an alt, open it there and Review request: one window lists all three; close it: nothing
  accepted; Accept: all three in Accepted requests, each forgettable on its own. (0.1.379) The
  letter's lines read "Bag Buddy request v1", "gear DRUID 35 tank" (your class and level),
  "gear ... melee", "profession 129:..." with no "|" anywhere; tick all four roles once: tank, healer,
  melee and ranged each arrive whole. Letters filled before 0.1.379 are not read: fill them again. A profession
  request must contain only the chosen professions and a gear request only the chosen roles. Check
  that approving one role does not approve another. Scan a profession
  first, then verify the request lists only materials for that profession's learned, non-grey recipes.
  Accept a gear request, then tag a sellable item for that exact role: only equipment explicitly
  listing the requester's class and within their stated level should be set aside for them.
  Revoke that role and confirm it no longer matches; the displayed reason must ask you to check usability.
  Open a received request,
  cancel review, and verify it was not accepted. Accept one purpose, inspect the saved snapshot,
  then forget it and verify other senders and purposes are unaffected. Change the open letter while
  the confirmation is visible: accepting the stale confirmation must not import it. Check Forever's
  sender, subject and message APIs. Accepted profession materials may be marked to send to that
  sender; an unrelated item or profession must not be. Revocation must remove those suggestions.
  On a profession request, leave future updates unchecked and accept: a later request still needs
  acceptance. Then explicitly enable future updates for that sender and profession, open a later
  letter and verify nothing changes until Apply update is pressed. Another sender, character,
  profession or gear role must not inherit that permission. Turn it off in Accepted requests and
  verify the next letter requires acceptance again. Review a long materials list, scroll to its end,
  and verify every name or item ID is accessible. Change the open letter or close the mailbox while
  reviewing: an old action must not change the stored request.
- With a draft request, typed message, money, COD, another recipient or existing attachments, use
  Fill letter: it must leave the draft unchanged. In a separate explicit fill-only test, change the
  recipient, item stack or list rule while filling; no changed item may be attached. Edit the
  letter while filling and check that the queue stops. Add, remove or replace an attachment while
  filling: it must stop without clearing a held item or touching unrelated attachments. Change the
  mail tab or close and reopen the mailbox during filling; the old queue must not resume.
  An empty reply draft must not be filled or used for a request. After a reply, return to the inbox,
  open a new empty Send Mail draft and check that both Fill letter and preparing a request work
  separately, without sending. Repeat with an occupied subject, body, recipient, money, COD or
  attachment; those drafts must remain unchanged. Check that ambiguous short names are refused and
  a distinct explicit friend remains usable. Do not send a letter during this check.
- Start a scan at the auction house, check waiting and progress, and close the host while it is
  waiting or reading. The scan must stop and the original auction controls must continue to work.
  Scan again and leave when the chat says "N auctions read: you can leave the auction house": the
  prices must come ("auction house scanned: N auctions, M items.") while you walk away, and the game
  must stay smooth. Note how long the reading took (`/bab debug`, Auction scans: "read in", "worked
  out in"); if the game stutters while it reads, say so (`READ_MS` in Auction.lua). Reopen and
  check the server limit on the button and the gear's menu. In a separate scan, confirm that prices appear
  only after a complete response; close the window while it reads and verify previous
  prices remain. Check faction and neutral-market separation, the ruleset and the next day. Verify
  the client provides count, buyout and item ID even when other listing information is missing, and
  that a second pass behaves as expected on Forever, and that the result event the game fires again for each item it
  fetches while the auctions are read (0.1.416) does not stop the scan: it must end with "auction house scanned: N
  auctions, M items." With many listings,
  watch responsiveness during reading, pricing and saving. The mock measurements are
  not client measurements.
- Speed of packing (2026-12-20: up to 12 checked moves go out together, the next ones when all of them are
  confirmed): pack with many items to move both ways, with full bags, and at the warband bank. Nothing may
  stop with "a move could not be confirmed", "check your cursor" or "Internal bag error". Move or loot
  something in the middle: the pack stops, nothing is lost. Walk away from the bank in the middle: the same.
  Selling with full bags: each parked stack comes back with the next pack (`/bab parked`). Marks on the slots may
  lag a quarter of a second while items move and must be right when it ends.
- With a willing partner, put separate disposable items on Send lists for that partner and another
  person. Open trade without accepting: only the current partner's unlocked items should appear.
  Check the optional price against vendor and filtered auction values; without an auction price it
  must say unavailable, and it must not enter or send money. In a separate explicit test press
  Fill trade, then cancel rather than accept; close the host during filling and verify it stops.
  Verify the item GUID, partner name and trade-slot APIs on Forever, including a partner with a
  surname and any realm-qualified name; if identity is ambiguous the addon must not fill.
- In a separate fill-only test, use two disposable stacks and do not accept the trade. Verify the
  first offer's link and count are visible before the second is picked up. Change, remove or replace
  an offered stack, switch partners, close the window or hold a different cursor item: filling must
  stop, the cursor must remain untouched, and the old confirmed-offer price must disappear. If the
  client does not confirm a slot, it must time out without attempting the next item.
- With more matching stacks than free trade slots, check "This trade" and "Next trade" and verify the price covers
  only this trade. Include two differently priced items, and verify an unknown or inverted range makes the
  total unavailable. Fill without accepting: while the game confirms the slots the price must not switch to
  the remaining stacks; once confirmed it must describe only items Bag Buddy added. Change a stack
  or a price before clicking Fill and verify the old display cannot authorize the replacement. Close the
  companion alone and change bags: it must stay closed until the next trade.
- In a separate movement test with disposable, recoverable items and two carried bags, leave enough
  free slots, then drag a replacement onto Bag Buddy's bag slot. Check each original stack survives,
  the intended bag is equipped and sorting follows. Repeat away from the bank with insufficient
  room: nothing must move. With the character bank open and room only there, close it while moving:
  the run must stop and report what may remain in the bank. Hold a different item on the cursor,
  enter combat or change an item mid-run: the next move must not run or clear the cursor.
  Take a non-empty equipped bag off onto an empty item slot (6d): only the bag lifted last, back in its
  own slot, may move, and only on the game's own refusal of it. Check same-type bags with different item instances,
  special and reagent slots, and a replacement stored inside the old bag. With the other bags full,
  repeat with two empty character-bank slots: the replacement is equipped and both the old bag and
  the displaced item return when they fit. Try a replacement taken directly from the bank, and
  close the bank immediately after the swap: an interrupted run must identify the uncertain bag
  location rather than claiming completion.
- While one explicitly started inventory operation is running, try another addon operation: it must
  be refused. After completion or interruption, a new operation must be possible. Confirm that
  successful Pack Bags and bag changes can still start their intended follow-up sorts.
- In a separate disposable-item movement test, verify Forever's cursor location both when the source
  immediately empties and when it remains locked. Try a full and a partial stack of the same item,
  then different item variants. Every count must survive, and a completed sort must leave the cursor
  empty; if the client cannot prove an origin, the addon must stop and leave the cursor untouched.
- Actual vendor sales require a later explicit player decision: use disposable items and verify
  per-character approval, changed stacks, revoked approvals and opt-in auto-sell separately.

- Waylaid Crates (Forever): an unread Waylaid Crate, a supply crate ("Waylaid Crate: Journeyman Parts"
  and others) and a sealed crate must all show the category "Waylaid Crates" in Bag Buddy's tooltip
  and sort together near the books. The supply crate goes to the bank, the other two stay; the sealed
  crate must never appear in Clean Up. A Carry or Bank list for the category must take all three.

## 3. Bank Buddy and the widget
- At different UI scales and small screen sizes, inspect both live and saved banks, including their
  side tabs. The whole interface should fit, including with a full bank. Open and close
  the bank rapidly, then reopen it; the bags must not remain hidden and the game's bank width,
  search, tabs, portrait, sort control and scale must be restored on close. Check the separate bank
  icon with the widget on and off: it stays on Bag Buddy's bag bar and its active outline is visible
  at the bank. Verify the free count is actually empty slots; the hover separately shows the possible
  total after vendor sales. While a safe inventory operation runs, Pack Bags must be disabled and
  become available again after it stops.
- Tabs, default packages and slots (0.1.408; the Packing tab of 0.1.376 is gone): Settings has no
  loadout, amount or free-space rows; "Your bags" ends with "Category order" and a Change button that
  opens the Category Order window (the same order for all your characters). In Bank Buddy, at the bank
  and away, the tabs on the right edge run Carry, Bank, Keep, Send, Sell from the top: no Home tab, no
  Packing tab, and the bank's own page tabs hang under Sell, inside the screen. With no tab open the
  launcher shows the five kinds as ribbons level with their tabs (each with its line and "empty" or
  "N in M"). Click a tab: its page opens;
  click it again: back to the launcher; click another tab: it switches. Carry holds two lists you did
  not make, "Supplies" and "Dungeon supplies"; their category rows show the slot count small in the
  picture's corner and "N slots" in the line (a warrior or rogue has no Drink row). Click a row: All
  of it, 1, 2, 3, 4, 6; the number follows; the red X takes the row away; the row does not drag. Pack
  Bags with Questing lit keeps 2 healing potions in the bags, with Dungeons & Raids 4 (the larger of
  the two lists, never the sum), the rest in the bank; a category that is on a Bank, Keep, Send or
  Sell list is decided by that list.
- Away from a bank, click the eyed bank icon beside the backpack. The saved bank opens with the
  right-hand lists and no Pack Bags button. Edit a list, close and
  reopen the view and check that the edit persists. Right-click a remembered item to put it on a
  list without picking it up. Select another character if available; check their class icon,
  coloured name and level, and the absence of an arrow when there are no alts. Add and delete an
  alt's list and put a remembered item on it; switch back and verify the active character's lists
  were not changed.
- Drop items on both ends of a list's full-width target. Check the menu's sections on recipes,
  scrolls, materials and gear against their tooltips: the item, Bag Buddy category (narrow, then the
  broader one; hover the broader one for what it includes), Gear type only for gear (a Polearm:
  "All polearms"; a Fishing Pole: none, it is a gathering tool), Gear filters with matches, does
  not match or not known yet, and Your role tags only for roles tagged on that item. No line may
  repeat another (no "Weapon" next to "Weapons"). An untagged role is not inferred from stats. Choose one type, then a narrower subtype or exact item on another list
  and verify it wins. Add both a broad type and a matching gear filter to the same Carry list and
  check it wins a same-specificity Bank rule. Right-click an exact remembered item variant and
  repeat without moving it. Use an alt with different saved items and tags: counts and gear facts
  must not come from the active character. Missing saved bags or bank must show an unknown count.
- With many lists, long names and recipients, check all actions remain accessible and full names
  can be read on hover. Open rename, delete, move and new Send menus, then change character or
  close and reopen the view before confirming; old actions must not change either character's
  lists. Opening the new Send list's content choice must not cover the recipient picker.
- Hover gear in your bags and a saved piece of your own gear with another piece worn in the same
  slot. Compare the raw numbers to the game's item tooltips, including both ring or trinket slots;
  equip another item and hover again to verify the comparison updates. The view must not claim
  character-effective changes or compare an alt's items to your current equipment.
- In the saved bank, assign two roles to a gear item via right-click: role tags must be isolated per character.
  Start a dungeon gear list from an item and check it belongs to the selected character, contains that item and
  lights only Dungeons & Raids; change its loadout icons and confirm they work. Leave a character menu open during
  an unrelated redraw: it must remain usable. There is no Filters button in either bank view.
- On a Send list click whom it goes to, open "Your characters' roles" and choose two roles for an alt. With an otherwise sale-eligible item tagged
  for one role, confirm only equipment listing that alt's class and within their remembered level is
  suggested for them; equipment awaiting your review must not be sent automatically.
  Remove one role: its matches must stop without removing the other role or changing another character.
  The reason asks for a usability check, and no mail is sent by this test.
- On a Send list add a friend as recipient, open Friend gear profiles and enter a class, approximate
  level and two roles. Tag gear for one role: the pink letter and reason should appear only for a
  matching listed class and known required level. Remove that role, then forget the profile: the
  suggestion must disappear without changing another character's profiles. No mail is sent.
- Use the same friend's name on your list and an alt's Send list, with different classes, levels and
  roles. Editing and forgetting the alt's profile must not alter yours. Start entering the alt's level,
  switch lists or remove that recipient, then accept the old dialog: neither profile should change.
  The alt's recipient picker should offer your active character, but not the alt itself.
- Inspect same-ID equipment variants with different links, stats or requirements. Their tooltips,
  class restrictions must reflect each variant, including after its data loads;
  item-type lists and role tags explicitly cover all variants. Check light armor, unusual stats and
  equipment ten or more item levels below your worn item: none should be marked for sale or proposed
  for deletion for those reasons. A grey item used by an active quest must remain protected.
- (Item stats in tooltips were removed, owner 2026-12-19: nothing to test.)
- Drop gear onto a list and choose each available gear reason: required level, proximity to the
  equipped item, another listed class, and explicit role tags. Check a matching and nonmatching
  item, plus missing item or worn data: unknown facts must not become positive matches, and Clean Up
  must not propose deletion while a possible list match is unknown. The list rows must fit in the
  narrow bank panel with long names and several lists without overlapping controls.
- With full bags inspect the loot companion in both modes, including a long list on a small screen
  and with UI scaling: it must fit the screen and scroll with the mouse wheel. Close it
  with Escape or close the loot window without pressing **Delete and loot**: nothing is deleted or
  looted, and bag updates must not reopen it. The warning must say deletion is permanent and loot
  is not guaranteed. Do not accept any game confirmation during this inspection.
- Separately, only with disposable items, test selected and unticked rows and a full ordinary bag
  alongside a specialized or reagent bag. Verify a compatible existing space is used without deletion,
  and that an incompatible freed slot does not cause deletion. Change the proposed stack, protection,
  or loot before its turn: processing must stop. Check that closing the loot window interrupts a run,
  and that a game deletion/loot confirmation is left for the player, never accepted automatically.
  One click does one pair (2026-12-29: the game deletes one item for each click): with two ticked the button says "Delete and
  loot (1 of 2)", after the first the window is back with the other. Loot that has room by then is taken without a click. A green "of the
  ..." you carry for the auction house is worth its own auction price here: no tick for loot that is worth less.
  Verify each deletion and loot completes before another deletion; delayed or rejected outcomes must
  stop the run, which cannot guarantee a full swap. A new loot window must not continue an old run,
  even for identical loot; moved or unreadable stacks must not count as deleted. Check bags and loot
  before retrying.
- The bank's part is narrower than the game's (saved and at a banker). At a banker check the left edge, shadows, the bag
  slots row under it, a bank page not yet bought (its prompt), and that closing and reopening leaves the game's layout right.
- At a bank, check that the icon opens the live Bank Buddy rather than the saved view, and that
  leaving or closing the bank closes the live view. Check the icon does not cover the game's bag
  slots with the widget on or off, including at a small screen size.
- In the live bank, check the character header's class icon, colour, level and arrow.
- Choose an alt from the live header. The live bank must close before their saved view opens, with
  no live Pack Bags button or movable bank slots. Check their list edits stay on that alt; return to
  the banker to open the live bank again.
- In a separate controlled movement test, use inexpensive items and make a note of every stack and
  count. At each bank type, compare the move preview with Pack Bags, including full and special bags.
  During a later pack or bank sort, pick up an unrelated item, close the bank, change its type or
  change loadout; each run must stop without clearing the cursor or reporting completion. Verify all
  stack counts and places, and repeat with a locked item or a changed destination. If the client
  cannot provide a stack GUID, packing or sorting must stop rather than guess its identity.
- With both banks known, place better food in the other bank and compare its weaker counterpart's
  tooltip, widget and preview before running a controlled pack on each active bank type. Repeat with
  equal-strength stacks, an ignored bag and a Send list with two recipients. Only the selected,
  usable bank and eligible bags may move. Change the other bank's contents or tab access during a
  run: it must stop. Check that unavailable or partially loaded tabs do not replace the last complete
  saved bank. Verify `CanViewBank`, `CanUseBank`, tab IDs, slot counts and bank-item restrictions on
  Forever; these client behaviors are not established by the mock.
- In a controlled Selling run, park an inexpensive Keep item, then check that the next pack returns
  only that exact stack, not another stack or item variant with the same ID. Repeat after manually
  merging or changing the parked stack: it must not guess or report a complete pack, and it names the
  stack; `/bab parked` lists the parked stacks and where each is. After checking both banks,
  `/bab forgetparked` clears the tracking without moving items. With no room, rejected bank items or a
  full and partial stack of the same item on opposite sides, the preview must not promise an
  impossible exchange and packing must report items left behind, not completion.
- In the same controlled test, cause an unchanged quest-log refresh while a pack or sort is running:
  it should continue. Change an objective or complete a quest during another run: it should stop,
  leave the cursor alone and not report completion. Close the bank immediately after an item update,
  then reopen the saved bank away from the banker: its last readable contents should be preserved.
- Open the bags: under the reagent bag a divider line and your bags' slots in a row, as in Bank
  Buddy, with the keyring at its end (where the game has one), nothing overlapping the coin box. Drag
  a bag off a slot and drop one on it (an equipped bag with items is swapped); hover a slot for the
  blue light. Click the keyring: your keys show under the reagent bag and the window grows, the
  keyring lights; click again: they hide. While they show, rest the pointer on the keyring: their slots
  take the blue light (0.1.403). Drop a key on the keyring. Turn Settings > Your bags > "Bag
  slots" off: the row, the keyring and the keys go, the window shrinks; on again: back. Open Bank
  Buddy at the bank and away from it: its bag slot row also ends with the keyring; a click shows the
  keys on rows of their own under your bags in the middle, and "Free: n / m" stays clear of the row.
  The bar beside the widget has no keyring.
- With the bag bar beside the game menu, check the whole red question mark and its right border
  with the widget shut and expanded. Click the right edge of the question mark: the game menu
  must open. Repeat at another UI scale. The chest and backpack should stay the same size.
- With the widget on, check that the shut widget lies exactly over your four bags and the reagent
  bag and covers them (no slot edge shows), with Bag Buddy's and Bank Buddy's bags beside it, the bar's frame round all of it and the dividers at its ends whole. Drag a bag onto it:
  the list must not open, and the bag goes to the slot under the pointer (an equipped bag with
  items is swapped as on Bank Buddy's slots). Turn the widget off: the bag slots show again.
- Move the mouse onto the widget bar (no handle) and leave it resting there: after about a fifth of
  a second the list grows upward over the bar in a slow animation (about 0.6 s), without a jump, covering the bar so no task shows twice, opaque and above the action
  bars (no key label shows through). Every task is one line with its amount in a column of its own,
  its steps grey under it; nothing wraps or overlaps, and it stays on the screen. Sweep the pointer
  across the bar and away: nothing opens. Open it, then move the pointer off and back
  within a quarter of a second: it stays open; keep it off for a second: it shrinks (slowly, over about 0.6 s). Move the pointer off
  while it is still growing: it must turn round at once from where it is, at the same speed, and
  turn round again if you move back in while it shrinks. Move in and out
  quickly several times: it must end in the state the pointer is in (open over it, shrunk back
  after leaving with the small tolerance), never stuck half open. (0.1.395, 0.1.398, 0.1.399) Click the open
  list anywhere, a task line or a step included: it stays open when the pointer leaves (nothing is
  drawn on it: no pin icon); drag it somewhere else, by a line too (it must stay on the screen and keep
  its place after a `/reload`); click it again: it lets go. A drag must not toggle it. Once moved it
  stands at its place and comes and goes by fading, not by growing out of the bar: click it and it
  fades out where it stands (about an eighth of a second to a quarter); click the shut widget on the
  bar and it fades in again at that place, kept; click the bar once more and it fades out again; a
  click on the bar while it fades out turns it round. Hover the bar while it is gone: the list still
  peeks over the bar, and a click on it brings it to its place. With no place of its own (after
  Reset) it opens over the bar as before. No tooltip shows anywhere on the open list. A click on a
  line does nothing of its own, except the finished quest items' "Throw away N finished quest items": it
  opens the Clean Up window, deletes nothing and does not keep or let go of the list; Bag Buddy's requests for a
  game setting ("Let Bag Buddy sort your ...", "Put back ...", "Use the combined backpack") still act
  on a click and leave things alone on a right click. A click on any other line keeps the list or
  lets it go. With Dungeons & Raids as the loadout you last packed (Bank Buddy's Pack Bags) the pointer
  alone must open nothing; a click on the bar opens the list, which closes again when you leave it.
  Settings > On your screen > Moved windows > To-do list puts a moved list back over the bar. Check that Sending is pink and a bank-to-auction task shows its steps
  without selling or moving anything; its selling steps show the money, the "Pack for Selling" line
  in the open list none; on the shut bar the "Pack for Selling" line shows that amount, small. In a capital with banked auction items, the list must not also say "At the bank: pack your
  bags". With long recipient names, large prices and many tasks, the list grows taller with them: no scroll
  bar, no arrows, the mouse wheel does nothing on it, and every line shows. On the
  closed bar the two lines' small amounts must fit: gold and silver, no copper beside gold (0.1.401). In
  the "Pack for Selling" list the steps read "Vendor sell" and "Auction sell" and their amounts, the
  same two coins, fit beside them.
- Bag Buddy's bag bar (0.1.367) where the game's bag bar was: none of the game's bar shows or takes a
  click, with the to-do on and off. Bag Buddy's bag opens and closes the bags (also Shift-click for
  all bags, and the B key); an item dropped on it goes into the backpack; the free count follows the
  game's "Show free bag space". Open the bags: only Bag Buddy's bag lights up, never Bank Buddy's;
  open Bank Buddy (live and saved): only its bag lights up. Drag a bag off a bar slot and drop one
  on it; hover a slot for the blue light in the bags. No keyring on the bar (0.1.383). In Edit
  Mode the game's bar comes back and can be moved; after leaving, ours stands on its new corner.
  Open the world map full screen and close it: the game's bar must not come back. Log in or
  `/reload` in combat: the game's bar stays until the fight ends, then ours replaces it. Use an item
  from the bags after opening them from our bag: no "blocked" message (`/console taintLog 1`).

- The icon window (0.1.372; a pair in three styles, 0.1.402): click the bag window's icon: "Bag Buddy
  icons" opens beside it with three cards on top (Bag Buddy, Blizzard, Your bags), each showing its
  two pictures, the one in use lit, and a line under them saying what it is. Under the cards the
  two columns, Bag Buddy and Bank Buddy, hold the bags in your bag slots and your extra bank bags to
  pick from; hover each: what it is. Pick a card or a bag, then Cancel (or Escape): both icons as
  before. Again: pick, Okay: the bag window, Bank Buddy (at the bank and away) and both buttons on
  the bar change at once and after a `/reload`. Bank Buddy's icon at the bank and in the saved view
  opens the same window.
- Moving Bank Buddy (0.1.371): at the bank drag the title bar (not the icon, not the eye): it moves
  and stays there while other windows open beside it (the character window, a vendor); close and
  reopen the bank: same place. Away from the bank the saved view opens at the same top left; drag
  it, then open the bank: the live one follows. Settings > On your screen > Moved windows > "Bank Buddy window":
  the bank opens where the game puts it again, the saved view on the left, where a banker's window stands. Nothing jumps while
  dragging, also when an item is looted meanwhile.
- Shift-B opens on the left (2026-12-27): with "Nothing moved" in Moved windows, open the bank at a banker while the character
  window is open, close both, walk away and press Shift-B: Bank Buddy stands at the left edge, not where the bank just was.
- Keys (0.1.374, after a full game restart: Bindings.xml is new): B opens Bag Buddy, Shift-B opens
  and closes Bank Buddy (at the bank it closes the bank), the chest button's tooltip says
  "(Shift-B)". One chat line says Shift-B opens Bank Buddy, then not again. Key Bindings > AddOns >
  Bag Buddy has "Bank Buddy". Give Shift-B something else there: Shift-B does that, one line says
  so; give Bank Buddy its own key: that key opens it and Shift-B is the game's again. Turn Bag Buddy
  off or to Make Room and reload: Shift-B does what it did before, nothing saved changed. In combat
  nothing errors; a change made then applies after the fight.
- The bar's pictures (0.1.381; the chest redrawn in 0.1.396, after a full game restart: the
  texture is new): left of Bag Buddy's brown backpack, Bank Buddy's chest: blue-grey steel with gold
  bands and a heap of gold coins, no face; told from the backpack at a glance, also at
  a small UI scale. Both centred in
  their slots on the dark slot background, nothing touching the frame, the same size as the bag
  slots beside them. Pick a game icon for either one: it fills its slot as the bag slots' icons do.
  The chest in Bank Buddy's portrait, the icon window and Settings is whole, not cut off in an odd
  way.
- The loadouts' box under the lists (0.1.378), at the bank and away: the loadout's name at the top,
  the five loadout buttons level with the bag slots in the middle, "Pack Bags" (at the bank) or
  "Sort Bags" (away) under them as wide as the box, its text well inside the gold art, the gaps
  above the name and under the button the same, and no dark band or shadow behind the name or the
  buttons. Try a larger UI scale too. Hover the button: the tooltip says what it does.
- Bank Buddy away from the bank (0.1.370): the bank icon beside the backpack opens your bank as you
  last saw it in the same window as at the bank: the bank's part left, a padlock and "Your bank as
  you last saw it" left of the search (the search in the middle), your bags in the middle (use an item, drag one, swap
  a bag), the lists right with their tabs on the edge and the bank's pages under them, the loadouts
  and "Sort Bags" under the lists (Selling and Sending grey, their tooltip says why). An open bag
  window disappears while it shows and comes back when it closes; the Bag Buddy button is unlit
  meanwhile. Pick an alt in the character menu: the old view (bank part and their lists); pick
  yourself again: the full window. Open the bank while it is shown: the live Bank Buddy takes over.
- Free slots (0.1.369): the bag window's icon shows your bags' free slots, Bank Buddy's your own
  bank's (switch to the warband page: the number stays your bank's). Away from the bank the number
  is grey and its tooltip says "when you last saw it"; on a fresh character before any bank visit it
  is not shown. Settings > Your bags > Free slots: "(27)" at the bag icon's foot, "27" in its corner, or not
  shown, at once in open windows. Bank Buddy at the bank:
  no "Your bags" title at the top; "Free: n / m" right of your bag slots; the loadout row and Pack
  Bags on the bag slots' line, the loadout's name above them, nothing cut off.
- The bag window (0.1.368): the name Bag Buddy top centre in the game's gold, like any bag's; no
  icons after it. The gear left of the X opens the settings. Drag the title: the window moves and
  stays after closing and a `/reload`; Settings > On your screen > Moved windows puts it back. A click on the icon
  opens the icon picker; no right-click does anything. Sort Bags looks like the game's own button and
  sorts the bags only, also with the bank open; Clean Up opens the Clean Up window and changes
  nothing. The search box ends left of Clean Up and still filters.

## 4. Auction scans per ruleset (0.1.338)
Auction scans are kept per faction and ruleset (`ns.AuctionKey()`, Auction.lua), shared by every
character there. Forever gives an empty realm name, so the ruleset falls back to
`C_GameRules.GetCurrentGameModeRecordID()`. Not known yet: whether that differs between rulesets
(PvE, PvP, ...).

To check: on two characters on two different rulesets, type `/bab debug`, then `/reload`. The
`debug.sources["source.character"].data.character` part of `SavedVariables/BagBuddy.lua` holds `auctionKey`, `realm`,
`normalizedRealm`, `gameMode`, `gameModeRecord` and `foreverPreset`. Whichever of these differs
between the two characters is the one to key the scans by.

First reading (0.1.341, Munchies, Horde): `realm` and `normalizedRealm` empty, `gameMode` 1,
`gameModeRecord` 15, `foreverPreset` 1, so `auctionKey` = "Horde mode 15". A character on another
ruleset is still needed.

## 5. Every place that decides must agree (owner, 0.1.345)
An item's fate (bags, bank, sell to a vendor or at auction, send, leave) is decided in several
places. Each runs `ns.Decide` on its own list, and the answer depends on what else is on that list:
"one of your best" holds only against the items decided with it. 0.1.343 and 0.1.344 fixed two of
them (the tooltip said "Keep in bags" of a bandage Selling sold; the sort put that bandage with the
keepers). Go through all of them with the same items and check they agree:

| Where | File | Decides with |
|---|---|---|
| Pack Bags, Selling, Sending | Bank.lua `Read` | all bags + both banks, live when readable, otherwise remembered |
| Marks, tooltips (`ns.PlaceOf`) | Rules.lua `Rebuild` | all bags + both banks, live when readable, otherwise remembered |
| The sort | Sort.lua `ApplyPlaces` | the same decision order, including bags excluded from sorting |
| "After selling" money | Money.lua | bags + open bank, else remembered bank |
| The widget | Widget.lua `State` | bags + open bank, else remembered bank |
| The remembered bank view | BankView.lua | bags + remembered bank |
| Debug export, List calculations | Debug.lua | bags + open bank, else remembered bank (`ns.DecisionEntries`), every loadout |
| The vendor's Sell button and list | Merchant.lua `ns.EvaluateCarried` | bags + open bank, else remembered bank |
| Make Room, Clean Up's room list, the loot swap | MakeRoom.lua `ns.FindRoom` | bags + open bank, else remembered bank |

The last two decided without the bank until 0.1.349 (the vendor kept the bandage the tooltip said to
sell). Also check: the loadout (`ns.Context(mode)`) is the same everywhere, and the
open bank's verdicts match the remembered bank's after a `/reload`.

## 6. Developer Options (0.1.384)
- Settings ends with Developer Options, closed: only its header, nothing empty under it. A click on
  the header opens it (the + at its right end turns to -, its name stays at the start), another closes it; after a `/reload` and after a
  restart it is as you left it. "Open both windows together" is off: B, Shift-B and both
  bar buttons open each window alone, as before.
- Turn it on. With both shut: B opens the bags and Bank Buddy (your bank as last seen) beside them;
  Shift-B and Bank Buddy's bar button open both too. The game's bag window stays on screen beside
  Bank Buddy. At the bank: the game's bank, Bank Buddy and the bags all show.
- From both shut, try Shift-B then B, B then Shift-B, and Shift-B twice. Each first press opens
  both windows and each second press closes both. Try holding Shift through the release of B.
  Repeat with Shift-B assigned to Bank Buddy in Key Bindings; a different action must keep its key.
- They close together (0.1.388), each way once, with nothing flickering open again: B, the bag
  window's X, Escape, Bank Buddy's X (it lights and presses as usual), Bank Buddy's bar button and
  Shift-B; with the saved bank and at the bank (there the bank closes). At a mailbox: the bags it
  opened close with it and take Bank Buddy along. Bags you opened before visiting the bank stay
  open when you walk away from it, your saved bank opens beside them again.
- In combat linked Shift-B works like B: the bags can open alone and closing them still closes
  the saved bank. At a banker use Escape to close both in combat. Bank Buddy's button and X must
  not close bags you opened in the fight. After combat test that both open together again.
  A separate key for Bank Buddy other than Shift-B still toggles Bank Buddy alone.
- Debug export with something missing (no auction scan, a profession not read): the warning lists
  it with the step that helps. "I'll update the data" closes it, nothing exported; "Use current data"
  exports and the window says it used the data as it was.
- The export window opens in front of Settings (0.1.385), also when it was open behind it, and its
  buttons work. The Developer Options' grey lines are whole, not cut. The window shows "not on disk
  yet", the file and `BagBuddyDB.debug`, the counts with "Size in the file: about N MB (estimate)"
  (after the reload compare it with the growth of `BagBuddy.lua`), three prompts that copy
  with Ctrl/Cmd+C, in this order, each title whole with a white line under it: "Fresh export ready"
  (only says a fresh export is there, with the export's own time), "Check the calculations", "Check
  the calculations and fix the bugs". Cancel closes it and the Last export row stays ("on disk after a reload or
  logout"); Show opens it again. Reload reloads; afterwards the row says "on disk" and the file
  holds the export. Nothing moved, sold, mailed or deleted, no auction house request.
- List calculations: the tree, a click opens a tab, "Reads" opens a data source in a new tab, Locate
  reveals the open tab's entry without closing other folders, "Compact folders" off shows the full
  tree, Refresh works it out again, item rows show the item's tooltip. Nothing runs while it is shut.

## 6b. Selling (2026-12-21, `fix/old-logic-and-speed`)
- The auction house's window: 6f. Check a stack, a gear piece (one auction, a buyout) and a commodity; the durations are the game's
  own words; nothing posts when the item changed meanwhile.
- Bank Buddy > Sell: the tabs Sell list / Vendor / Auction; the price rule, the time, the minimum profit, the approved items and
  the Auction switch work and persist. With Auction off: no companion window, no scan, no auction price in tooltips, every item for
  sale has the plain coin mark, and the vendor window still lists what a vendor buys.
- At a vendor with nothing to sell no Bag Buddy window; with something, the window with the card and the list; close it and it stays
  closed until you leave.

## 6c. The quiet widget (2026-12-21)
- Questing far from town with roomy bags: no bar text at all, only the bag slots. Nothing about the bank or a vendor.
- Bags nearly full in the field: Throw away (yellow) and "Make room: throw away N useless items" (click opens Clean Up with the
  same N); a vendor line only when full or when it is the way out.
- A slot-asked supply (drink, food, bandages, potions) under 40 % of its slots: grey "running low"; at 20 %: orange. Check the numbers against a real stack of 20.
- In a capital: bank, vendor, auction and mailbox lines come back.

## 6d. Slots, bags and the saved bank (2026-12-22, on `main`)
- Empty slots: open the bags and compare a slot of the backpack with one of the reagent bag and the key bag, then Bank Buddy's
  "Your bags", the bank's own slots at a banker and the saved bank: each shows its bag's icon as a grey shade, none a plain
  square. Put an item in and take it out again: the shade goes and comes back. The warband bank looks as the game made it.
- In the bag window and in Bank Buddy click a bag in the row of bag slots: it is at the mouse; click its slot again: it is back.
  Click another bag slot with it: the two bags change places. On the bag bar a click lifts nothing, a drag does.
- Take off a bag with a few items in it (enough free slots elsewhere): click or drag it off its slot, drop it on an empty slot of
  your bags. The items go into the other bags, the bag into that slot (dropped on a slot of its own: into another bag), the bags
  are sorted, the game's red line does not stay. Then replace a full bag: drop a new one on its slot. With too few free slots
  nothing moves and a chat line says how many stacks do not fit.
- Away from a banker open Bank Buddy and click an item of the bank: it is at the mouse, its slot grey. Click a list's empty slot:
  the menu asks as what, as with an item of your bags. Do it again with a drag. Then drop one on your bags, on a bag slot, on
  another slot of the bank and on the ground: a red "You must be at a bank to move that item." and nothing moves. A right click
  or the same slot lets it go without a word; closing the window too. The same in another character's bank, with their lists.

## 6e. The settings page and the three levels (2026-12-22, on `main`)
- `/bab options`: the title Bag Buddy over a thin gold line, under it one list. Turn the wheel over the cards and over the rows: the
  whole page moves, the title stays. Nothing is cut off at the right, no text runs out of its card, the scroll bar reaches the end.
- The three cards Make Room, Light, Full: the one you use glows with a tick; each lists what it adds. Read them as a new player: is it
  clear which one you want?
- Click Light, then Full: at once, no reload; the heading under the cards ("Settings for Light") and its rows change, the bags and
  Bank Buddy too, and each level has its own lists again when you come back.
- Click Make Room: "Make Room starts after a reload." and "Reload to apply" at the title; click the level you had: both go. Click Make Room
  again and reload: the game's bags, the minimap button opens Clean Up. From there Light and reload: Light's own lists
  (Bag, Bank, Move to bank), not Full's; then Full: the detailed lists as you left them.
- With Bagnon on: Make Room glows, the line under the cards says Bagnon runs your bags; Light asks, Yes turns Bagnon off, reloads,
  and Light is on (not Full).
- Free slots: each of the three choices shows at once on the open bag window. Moved windows: grey "Nothing moved" at first; drag
  Bank Buddy, come back: "Put back..." has Bank Buddy window to click, the other two grey.
- The first-run window (`/run BagBuddyDB.level = nil BagBuddyDB.welcomed = nil ReloadUI()`): the same three cards, a click only
  picks, Start does it.

## 6f. The companion windows, one design (2026-12-22, on `main`)
Vendor, auction house, mailbox and trade are the same page: a line at the top, a gear, a list with ticks, a card about one item, one
main button at the bottom right.
- Each one: the first row that goes is lit and in the card. Click another row: the card shows it, nothing else changes. Take a tick
  off: the row pales, the sum at the bottom follows. The tick at a section's name takes all of it. Skip: the tick goes, the next one is
  shown. Right-click a row: the lists menu. The mouse on a row: the item's tooltip. Nothing jumps, no text runs into another, the
  tooltip in the card ends above the prices, the scroll bar reaches the last row.
- Vendor: "To review", then "Junk (grey items)", then "Approved before"; only the money is
  under the list, left of the button, nothing above the tabs; the gear is in the title bar left of the X; **Sell N items** takes all that is ticked, one by one, **Sell** only the
  one in the card. With more than 12 things the dearest go last: they are the ones the vendor's buyback still has. The gear: auto-sell (not in
  Light), forget one kind, forget all.
- Vendor, the two views: **List** has no card and no ticks: the row under the mouse shows two
  small buttons (never sell, the lists menu; skip for now, which moves it to "Skipped for now" at the foot, and back), one button sells the rest. "Settings" at the top right shows the
  approved items (auto-sell tick on top, an X takes one back, Forget all, Back; no button at the top right there; "Auto-sell already approved items" on its own line under the
  list, the tick and its words both click) in place of the list, every row with
  its picture and name, also items you no longer carry ("Loading..." only for a moment); the Sell page's
  Vendor settings only count them. The two
  buttons' own pictures (a crossed-out coin, a clock; new textures: restart the game) read at their size. Each row's grey
  line is the filter alone (nothing under "Junk"); "Review:" stands before the two radio buttons on the head line. The mouse on a row: its Wowhead item page (no #comments) is selected in the
  box over the footer, Ctrl/Cmd+C copies it; leaving the list gives the keyboard back. **One by
  one** has one item in a card, the window much lower than the list's (a gear item's long tooltip is cut, not overlapping), arrows around "3 of 10" below (no decision), "Never sell...", "Skip for now", "Sell" or "Sell & approve". The radio buttons sit on one line with "Review:" beside the portrait; the choice is kept.
- Auction house, mailbox, trade (the same look, 2026-12-25): "Review: List / One by one" on its own line under the head,
  each window keeping its own choice; no ticks, the two row buttons, "Skipped for now" at the foot. Auction: the lit row is
  the one Post takes; one by one has "Post" in the card; "Settings" = price rule, time, least profit and
  tooltips. Mail: "Requests" beside the views. Trade: the price under the list
  (list view only). Nothing overlaps on the two top lines.
- Auction window's head (2026-12-25): two lines beside the portrait say what a post goes by ("Price: ...", the time,
  "Auction: <amount>+ over vendor price"), "Settings" at their right; under them "Price scan" across the window, "Review:", the list;
  the two lines follow a change in Settings, and are not cut off; nothing overlaps, also while scanning and with nothing to list.
- Clean Up (2026-12-25): an item whose tooltip says "Throw away" (on your Sell list, nobody buys it) is under
  "Probably not needed", not selected, also when you have the free slots you want.
- Clean Up in Light / Full (2026-12-25): every row says "Will be deleted" (at a vendor "Will be sold") or "Stays";
  under the mouse "To list..." and "Keep" / "Delete" in the price's place, not over the item's name.
- Vendor, auction, mail and trade lists (2026-12-25): under the mouse "To list..." and "Skip" (or "Sell" / "Post" /
  "Send" / "Trade") where the price was, the price and the grey note hidden meanwhile; approved items: "Forget".
- Auction settings, "Price" (2026-12-25, not verified in game): hover "Recommended price" and "Weighted average": the tooltip says what
  the price of the item shown came from. "Just under the cheapest": "Looking up...", then 1 copper under the cheapest
  auction (the same when it is yours), for a gear item and a stacking one; Post works only after it; never under vendor.
- Mailbox (2026-12-25): no "Ask for items" and no "Requests" button; filling a letter works as before. The older
  request checks in this file do not apply (switched off, not MVP).
- Shift-click (2026-12-25): on the item's icon in a companion's card, and on a row of its list, with the cursor in the
  auction house's search (or the chat line): the item goes there, as from your bags; a plain click as before.
- "Recommended price" (2026-12-27): "Looking up...", then 1 copper under the cheapest auction when that is at your scans'
  average or over it (the same when it is yours); under the average, or over double of it, the price from the scans stands
  (the tooltip of "Recommended price" says so, no grey line on the card). A stacking item and a gear one. Posting click after click still goes at a good pace, the list does not
  jump around, and browsing in the game's window beside it still works. No "more / fewer auctions than usual" line.
- Free slots (2026-12-25): "Blizzard: (27)" is as large as "Bag Buddy: 27"; the bank's icon on the bar has its count too
  (white away from the bank too, none before the bank was seen; follows a deposit at the bank); "Not shown" hides both.
- To-do list (2026-12-25): no setting for it; in Light and Full it is always beside the backpack, in Make Room never.
- Posting (2026-12-25, was broken for stacking items): "Post" on a stacking item and on a piece of gear makes
  the auction; when the game asks about the price the button says "Confirm post"; a refusal says why in the chat.
- Vendor (2026-12-25): the main button says "Sell & approve N items" while something not approved yet is ticked.
- Views (2026-12-25): "List" and "One by one" are tabs on top of the list in the vendor, auction, mail and trade
  windows; check they do not cover the portrait, the head text or the scan box, and that the picked one is lit.
- Auction window's head (2026-12-25): "Price scan", then "Default settings" (three lines and the Settings button), then the
  tabs and the list; nothing cramped or cut beside the button; fits your screen in both views.
- Default "Crafting" list (2026-12-25): a new character or Settings > Reset lists has a slot "Vials, dyes and other
  materials: my professions" in it; a click on it offers "All of them" and "not my professions".
- Bank page, "Also banked by" (2026-12-25): nothing there changes anything (no fold, no loadout switch, no menu, no
  drag, no drop, no jump).
- The light under the mouse (2026-12-26; the two eyes are gone): a pack option lights what it has you carry (gold;
  never throw-aways or what goes to the bank). While
  anything is lit, no slot keeps its quest or quality frame; they are back as soon as the mouse lights
  nothing, on every page.
  On a list page: the banner under the title lights all of that kind, anywhere on a list's card (buttons too) that
  list, a slot that item or category. Settings > Your items > "Highlight on hover" (default on) turns all of it off
  and the frames come back; a kind's line on the home page or the head of an open kind lights what its lists took; a list's card or
  title all of that list; a group its own; a slot only what that slot took, not what another list took first. In your
  bags, the live bank and the saved one; gone when the mouse leaves.
- "Vials, dyes and other materials: my professions" (2026-12-25): Leaded Vial counts as yours when you know a recipe
  that takes it, grey or not (First Aid).
- Companion windows' look (2026-12-27): the bank's stone behind the head, a warm band behind each section's name, the tabs on their
  own line; auction: "Default settings" with Price, Listed for and Auction beside "Settings", names in gold, the values in a column of their own; vendor: how many to review, junk and approved
  before, beside "Settings" (auto-sell, approved items). A short list gives a low window that does not shrink while you sell. A
  row's "Skip" / "To list..." come at its top right and leave the price and note in sight.
- Auto-sell (2026-12-27): Settings > Vendor turns it on and off away from a vendor; the tick in the vendor window follows it. Full only.
- Auction window > Settings: the price scan on top, under it "Default settings", underlined, no
  summary of them; the window is only as tall as that, its one button is Back.
- Price chart (auction, vendor, mail, trade; "Detail"): a dot per day scanned, older left; a dot's tooltip says price and day.
- No approvals at the auction house (2026-12-27), and no button under its list: a click on a row opens "Detail", "Post" there posts
  it. The list says what each is meant to go for at the default price (all of it, and each), and the sum at its foot; one with
  a price or a time you picked says so ("Your price: ..."). Where the game asks to confirm a price, "Detail" says so under the name
  with that price; pick another price then: the button is "Post" again and posts the new one. Else the button reads "Confirm post", on that item's page only. No question after a post by hand in the game's Sell window. The
  vendor's approvals are as before.
- How many are up now (2026-12-27; auction "Detail"): right of the item's name, "4" with "up now" under it, set as the name and
  the grey line on the left; "100+" when the game sent only a part of
  the list. Check it against the game's own Buy tab for a stacking item with thousands and for a gear one; a long name is cut, not
  under it.
- No grey words under the prices for what is seen elsewhere (2026-12-27): nothing about yours that did not sell, a price under the
  vendor's, or a cheapest one that is not followed.
- Your own auctions (2026-12-27; a new file: quit the game and start it again): post with Bag Buddy's button and by hand in the
  game's Sell window; the chart shows each at once as "listed" (mouse on the dot: when it was posted and up to when). After the
  auction, open the mailbox (letters stay unread, nothing is taken): the dot turns green (sold, after about how long) or red (not
  sold); a stack sold in part orange. Collect the letters, open the mailbox again: nothing is counted twice. Check one sale time
  against the clock, a stack that went to several buyers, a cancelled auction (off the chart). The card's "Your auctions" counts
  them in the dots' colours, with the usual time to sell; the mouse on the chart: by the time of day, for this item and for all.
- A few cheap ones (2026-12-27; Fused Wiring): where at most 20 pieces and a tenth of what is up are cheaper than "Cheap average
  now", the recommended price is that average; once yours came back at it, 1 copper
  under the cheapest again. Check with real posts whether these sell in the time you list them for.
- The recommended price after one came back (2026-12-27): with a cheaper one there or none at all it is about 5% lower; where you are the cheapest anyway it stays 1 copper under the cheapest.
- A looked-up price is today's price (2026-12-27): look at an item (one by one, or search it in the game's Sell window): the chart's
  "today" point, "Today" and the tooltip's "Auction:" follow. Looking again adds no second point. The window is a little wider:
  the coins beside the chart stay inside it.
- "Auction estimate, after 5% cut" (2026-12-27): the vendor, mail and trade cards show it beside "A vendor pays", the same number
  as the tooltip's "Auction:": the one vendor or auction is decided by.
- "You get" at the auction house (2026-12-27): it stands under the chart; "Listed for" and "You get" are underlined as the window's other sections; "Auction, after 5% cut" follows the price you chose,
  also while you type your own, with what a vendor pays and the deposit under it.
- Stepping one by one (2026-12-27): the chart stays put: no blue line flashing by before the yellow "Listed for" one.
- A line under the mouse (2026-12-27; the card's chart): its row turns white, the others grey; on a dashed line all of its rows.
  Check the lines are easy to hit and the dots still show their own price.
- Price tooltips (2026-12-27): on the card, the mouse on a price row says what that value is, as the settings do ("Recommended
  price": "Now above average: 1 copper under. / Now below average: near the average. / A few cheap ones are passed over."). Check no line breaks in the middle.
- A row of the auction list (2026-12-27): no buttons under the mouse; a click opens "One by one" at that item (Skip for now and
  Never sell are there); a right click still offers the lists.
- Stacks together (2026-12-27): two 20s and a 15 of Heavy Leather are one row, "55"; one Post makes one auction of 55 (check
  the game really takes it from all three, and the deposit). Skip for now skips all of it.
- Two of the same sword (2026-12-27): one row with "2"; one Post makes two auctions, each at the shown price (check the price
  in "Auctions": not doubled). Cancel the game's progress bar half way: what was not posted is in the list again.
- The side windows' look (2026-12-27): each head part has its title underlined in gold, no line between the parts; the tabs
  read "List" and "Detail" and stand on a darker ground, as the list and the detail themselves. Check that nothing overlaps at
  the top of the auction window.
- The card's values are the chart's key (2026-12-27; auction "Detail"): each price has a small bar in the colour of its line on
  the chart; the mouse on a row brings that line out, the others go dim; two at one height share a line in turns (dashes). Lines:
  recommended (yellow), weighted average (pink), the three "now" prices in blues (cheapest dark, cheap average, median light),
  your own (white), and what a vendor pays when it is near (copper). Check: the colours can be told apart, nothing overlaps, the window (746 high) fits your screen.
- No item description on "Detail" (2026-12-27; all four windows): the mouse on the icon or the name shows the item's tooltip;
  the rows start right under the name and the chart takes all that is left. Check an item with every row (posted
  before, a stack): the chart is lower but readable. With no scans the chart says "No scan has seen it yet".
- Each scan's cheapest and how many were up (2026-12-27; needs a new scan, older days show their dot only): a faint line goes from
  a day's dot down to its cheapest price; grey bars at the chart's foot show how many were up, the fullest day's number at their
  left ("467 items"). The mouse on a dot or a bar names all three: "Cheap average", "Cheapest", "Items for sale". Check: the bars and the days under them
  do not touch, the chart is still high enough, today's bar fits "for sale now".
- "for sale now, many" / "for sale now, few" (2026-12-27; auction "Detail", after three days of new scans): half as many again as on most days, or
  under two thirds of it; its tooltip says how many there are on most days. Check that an item's long name still has room.
- Why this price (2026-12-27; auction "Detail", the mouse on "Recommended price"): it says why it is that very price for this item,
  with the cheapest and your average where they decide; the settings keep the general words. Check the lines break well.
- Recommended time (2026-12-27): first and the default in "Default settings" > "Listed for". On "Detail" the recommended one of the
  three times has a gold radio ring (the other two the game's), also while another is taken; the mouse on any of the three says why it is good or not. A deposit of at most 5 % of what the
  auction brings over a vendor: 24 (or 8) hours; else 2 hours; between 2 and 10 at night the grey line says "Better in the
  daytime". Check: Heavy Leather late in the evening = 2 hours, Fused Wiring = 24; that the ring takes the gold (the game's radio art); that the game's clock is the server's.
- Sold by a vendor too (2026-12-27; Ice Cold Milk): open that vendor once; the auction price then stays 1 copper under what
  the vendor sells it for, and "Recommended price" says so. Also in the tooltip's "Auction:" line.
- A book over the saved bank (2026-12-27): with Bank Buddy open away from the bank, read a book from your bags: it lies on top,
  and the game's other windows opened after Bank Buddy do too.
- Which price is good (2026-12-27): on "Detail" the mouse on each price says how many are cheaper, how far it is from your
  average, or that a vendor pays as much. Check it against the auction house's own list, and the lines' breaks.
- Item tooltips in our windows (2026-12-27): the mouse on an item in the auction, vendor, mail, trade, clean-up, loot and Bank
  Buddy windows shows the same "Vendor / Auction / Bag Buddy:" lines as in the bag, for the stack.
- A price very far off (2026-12-27; Fused Wiring's median): its line stands at the top of the chart with its price beside it, a
  grey "/////" band under it, and the other prices keep the rest of the height; the same at the foot for one far below. Check
  that the band looks right.
- The auction "Detail" loads in one go (2026-12-27): "Looking at the auction house..." with a turning circle under the item's
  name until its prices are in, then all rows and the chart at once, and nothing moves after that. The next item is looked up ahead:
  step slowly with the arrow and its card should be there at once. Without an answer the card comes after some 5 seconds.
- Old code taken out (2026-12-27): after a `/reload` your lists, the saved bank, the approved vendor items and the auction prices
  are as before; Bank Buddy at the bank and away opens without an error.
- Which price to list for (2026-12-27; auction "Detail"): the rows under "Listed for" have the game's round buttons; a click
  on a row lists for that price, the first one (or the row your setting goes by) takes it back. "Looking up..." / "..." stand
  there until the answer, no row jumps when it comes. A value you picked stays picked when it moves (look again after a minute).
- A time for one item (2026-12-27; auction "Detail"): "Time" under the prices has the game's three times; the one you pick is for
  that item only and until you leave the auction house, the others keep "Default settings" > "Listed for". Check that the three
  fit on the line, the deposit follows, the auction goes up for that time, and the list says it beside the price.
- "Cheap average now" as the default "Price" (2026-12-27; auction settings): it lists for that row's price; with no scan of today, or
  one far off the other days, for the weighted average. Check the settings view still has room for all of its lines.
- The same card at a vendor, in the mail and in a trade (2026-12-27): its rows, colours and chart where the scans have seen the
  item, with "Would be listed for" in place of the choices; an item without prices shows what a vendor pays, as before.
- The vendor list (2026-12-27): no "to list" / "Skip" on its rows; a click opens "Detail", which has both, as at the
  auction house. Mail and trade rows keep their buttons.
- "Sell approved" (2026-12-27): at the foot of the vendor's "Detail"; it sells the approved items and junk that are not
  skipped, never one still to review; greyed with none.
- A skipped item's "Detail" at the vendor (2026-12-27): "Skip" reads "Undo skip" and takes it back.
- "Remove approval" (2026-12-27): on the vendor's "Detail" beside "You approved this kind before"; the item goes back to
  "To review", unticked, and its button says "Sell & approve".
- Where it sells (2026-12-27): each group of the Sell list has two pictures, vendor and auction (both lit: where it pays).
  "Put on a list" in a "Detail" offers "Sell only at a vendor" / "Sell only at auction": the item goes to the group "Vendor
  only" / "Auction only" and leaves the other place's window at once. Check the two pictures look right.
- "Median now" (2026-12-27): half of the pieces up now are at it or under it; not there when the game gives only part of the
  auctions. Its line shows also when it is far over the scans' points (the scale makes room).
- "Best price lately" (2026-12-27): a section of the auction list above "Sell now", for an item whose price
  of today is 10% or more over its average, with no better day in the last 14 (within 2%) and three days seen; its "Detail"
  says it under the name. Check after some days of scans that what lands there is really worth it.
- A "... of the Tiger" kind of item (2026-12-27): a scan now keeps each kind's price apart, by its whole name. Before a new
  scan it has no price ("No price yet"). After one, check its average against the "Buy" tab (the game's "Sell" tab lists every
  kind of it); a kind with few auctions may stay without a price.
- "Your own price" (2026-12-27; auction "Detail"): the last choice, with gold / silver / copper boxes; typing takes it, a click on
  the row takes it and puts the cursor in, emptying the boxes goes back to your setting's price; it has a white line while it
  is taken. "Post" posts at it. Check: the boxes line up, "Post" right after typing posts the typed price, the
  cursor leaves the boxes when you step to another item.
- Never seen at auction (2026-12-27; needs three days with a full scan): a plain item of your Sell list no scan ever saw goes to
  the vendor, a rare one (blue and up) or a recipe stays with you. Both stand under "Never seen at auction" in the vendor window
  and at the foot of the auction list, ticked in neither; at the vendor its "Detail" sells it ("Sell & approve"). With fewer
  scans it says "Too few scans to tell". Check that what stands there is really never up.
- Bag slots under the bank (2026-12-27): the row and "Bag Slots:" / "Cost:" start further left, at the banker and on the
  saved bank. Check all eight slots stay left of the line to your bags, "Cost:" and the purchase button stay in place under
  the label, and nothing jumps after buying a slot or changing pages.
- One odd scan (2026-12-27): Schematic: Spellpower Goggles Xtreme no longer says "Wait about 7 days: back to 1g 21s"; its odd
  day is a grey dot at the chart's edge ("not counted" at the mouse), the other days can be told apart.
- One by one (2026-12-27): each click on an arrow shows another item; equal stacks say "2 stacks like this". If one click still
  does nothing, note the item and the "3 of 10" under the card.
- Your own price (2026-12-27): at the auction house, click the icon on the card (or drag a row of the list): the stack is on
  the cursor, a second click puts it back; drop it into the game's Sell tab, set a price and post. No question comes
  after it, and no "action blocked" message anywhere.
- One search in Bank Buddy (2026-12-27): at the bank one box in the middle over both parts; typing dims what does not match in the
  bank and in your bags; the band's edges meet the window's, the round icon is not covered; closing the bank and opening it with
  Bag Buddy off shows the game's box in its own place. Away from the bank the same box finds in the saved bank (name, type,
  kind) and in your bags. Light: the bank's brush left of it, your bags' right of it.
- The saved bank (2026-12-27): nothing is faded; the padlock and its words stand left of the search, whole, not over
  anything, also on a small screen.
- A list or a slot under the mouse lights all it keeps, the bank reserve too; lists that ask for the same thing
  (Supplies, Dungeon supplies) each light it.
- Developer Options > "Always open side windows" (off at first): vendor, mail and trade open also when empty.
- Mailbox and trade: with nothing to send or hand over no window opens. Mailbox: after the last letter is sent it closes, and comes back when
  there is something again.
- Vendor: an approved grey item is under "Approved before" and its card says you approved it.
- Auction house: with no scan "No prices yet: scan once."; Scan Prices: the seconds, then the percent, then "you can leave" (the tooltip on the
  button has the whole text). What is worth waiting for is under its own name with no tick; tick it and Post works. Post three things in a
  row: each leaves the list, the next is shown, one you skipped stays skipped. Provoke a refusal (too little money for the deposit):
  the item is in the list again. The gear: price rule, time, least profit over a vendor (with the money it is), tooltip prices.
- Mailbox: a section for each person; Fill letter fills the letter for the person whose item is in the card. Leave one out with its
  tick: the next one takes its place in "This letter". Open an ordinary letter: the button says "Ask for items"; open a request letter: "Review request".
  Ask for items takes the window over, Back brings the list back. The gear: Accepted requests.
- Trade: the partner's items, "This trade" and "Next trade"; the price tick and slider under the list as before.
- With nothing to list (auction house, mailbox, trade): a small window with one line, no empty card; it grows when something comes.
- Bags full while looting: two columns, "Loot" and "Throw away for it"; Cancel at the left, Delete and loot at the right.

## 6g. The widget's lines (2026-12-22)
- [ ] With full bags open a vendor, the bank, the auction house and a mailbox, each with something for it: the widget
  says what to do there, never "Bags full: make room".
- [ ] Few free slots away from town reads "Vendor sell: few free slots" (auction: "Auction sell: few free slots").
- [ ] In the librarian's city "Hand in ... library books" stands above the lines that need another place.
- [ ] Colours by urgency: full bags red and easy to read on the bar; few free slots orange-yellow near a vendor, lemon
  away from one; town lines green; auction prices down grey.
- [ ] A single line stands at the top of the bar. With everything already on the bar, hovering opens nothing and a
  click opens the list; with three tasks, steps or a cut line, hovering still opens it.
- [ ] Full, at the open bank: "Pack for Questing: N items" (your loadout), a click packs, and then the line is gone, also when
  something had to stay behind.
- [ ] Light, at the open bank: "Move to the bank: N items", a click moves them. Nowhere in Light: loadouts, "Pack for Selling",
  "Packed for ...", or "Scan the auction house" away from the auction house.
- [ ] The bank full: no line sends you there. In a dungeon with full bags: only what to throw away.
- [ ] Few free slots appears at 4 free and goes at 7, with no blinking between.
- [ ] Auto-sell on, at a vendor with a type you never approved: "Vendor sell: N items" with only those.
- [ ] No line ends in "...", on the bar or in the open list, also at a large UI scale; a long line goes on in the next.

## 6h. Gear: what it is good for (2026-12-28, on `main`)
- [ ] Any weapon or armor: under the prices "Good for: ..." and a line per role of yours, with the stats gained (green) and lost
  (red). Check five items against their own tooltips: no stat missing, none that is not there. Also one with "of the ..." in its name.
- [ ] (2026-12-30) A Mining Pick or a Skinning Knife: no "Good for" at all. Any one-handed weapon with your staff on: "Yours, worn: Striking
  Staff", named once, then "For you: ..." and the stats in short lines. No line breaks in the middle.
- [ ] An item with "Equip: ..." in words, "Use:" or a set: "your call", under it "An effect or a set can't be weighed.", never "worse".
- [ ] Druid: wear the cat gear, leave the bear gear in the bank. A tank's hood says "Yours, in the bank: ..." and names your bear hood.
  Also with the bank closed.
- [ ] The item you wear, on the character window: compared with the next best, not with itself.
- [ ] Rings and trinkets: against the weaker of the two. One-handed weapons with two worn: the same.
- [ ] In a fight and just after logging in: no error. A verdict may be missing until the items are loaded; later it is there.
- [ ] Settings > Your gear: "Gear in tooltips" off takes the block away; "Your roles": untick healer on a druid, healer
  leather says "Not for your roles.".
- [ ] A Sell list with "Gear compared to mine: not for my roles": a warrior's cloth with spell power gets the vendor or
  auction mark, a green for your own role does not. Nothing is sold without your click.
- [ ] Dragging a ring or a robe onto a list: the menu has "By its stats" at its foot, one line a filter.
- [ ] Say where the direction feels wrong (item, class, level, against what): the weights are coarse on purpose and in one
  place, `Gear.lua`. Developer Options > List calculations > Items > Gear shows what was read and how it was weighed.

## 6i. Packing with full bags and a full bank (2026-12-29, on `main`)
- [ ] A full bank with something for a vendor in it, full bags with things for the bank: Questing. They change places, no red
  "Stopped"; what is left is in the chat: "N items stay in your bags, the bank is full: Cloth 3, Herbs 2.".
- [ ] A full bank with a half stack of cloth, a small stack of the same cloth in your bags: Dungeons. It goes onto the bank's stack
  (nothing on the cursor, no lost piece: count it before and after).
- [ ] The same with two half stacks in the bank that make more than one full: one full, the rest stays a stack of its own.
- [ ] Right after a pack, the same option again: nothing moves, "Already set", or "No room" with how many items stay.
- [ ] The number on each option before the click, and its tooltip ("N more have no room"): is it what then moved? Also away from the bank.
- [ ] After a pack with something left: the option is yellow, and the widget does not ask for the same pack again.
- [ ] Questing with 20 % kept free: "N bag slots are kept free for what you find" reads right, and that many are free.
- [ ] Selling with a few empty bag slots: nothing useful goes into the bank while there is room for what you sell.
- [ ] The warband bank with something bound in your bags: "this bank does not take it", not a stop.
- [ ] A bag on "Ignore" in the game's bag menu: a pack does not put its half stacks together.

## 6j. The town run (2026-12-29, on `main`)
- [ ] In a capital with things to sell and to send in the bank: one line, "Pack for Town: N items", and in the open list its steps with
  boxes. No line of its own for the vendor, the auction house, the letter or the scan beside it.
- [ ] The boxes: an empty one, the green check and the faint one read well at that size, are easy to hit, and a click on one does not
  keep or close the list. A click on the step's words does (as before).
- [ ] Leave the letter out before the pack: "not now", the line becomes "Pack for Selling", its things stay in the bank. Take it back.
- [ ] At the bank click the line: what you sell and what you send come out in one go; what had to make way comes back with the next pack.
- [ ] Then the bar goes on by itself: the scan (only when your prices are over a day old), the auction house, the vendor, the mailbox. Try
  another order too: at an open window it says that window's step.
- [ ] Each step gets its check when nothing is left of it: after the last auction, the last sale, the letter sent.
- [ ] A scan that moves something from the auction house to the vendor: the vendor's step is there, or open again.
- [ ] Something you do not want to sell today: a click on its box, and the run goes on without it.
- [ ] More to take out than fits: "Back to the bank: N more to take out", and at the bank a click takes them.
- [ ] All done: "pack your bags again", at the bank "Pack for Questing: N items"; after it the run is gone. Nothing in the bank for you: gone at once.
- [ ] Leave town half way: the red "Packed for Town: back to a bank"; back in town the checks are still there, also after a reload.
- [ ] Full bags on arrival: first room is made (red lines), then the run. Full bags from the pack: no red line in town.
- [ ] Prices down: "Auction sell: prices down, not now", its things stay in the bank; a click takes it in.
- [ ] Selling clicked in Bank Buddy: the same checklist, the letter "not now".
- [ ] A goblin town's bank: no word of an auction house after the pack. Light: no run at all.

## 6k. In a fight: the settings and the bank (2026-12-29)
- [ ] In any fight, right-click the minimap button, then try `/bab options`: a chat line says you can't open the settings in combat, no "Interface action
  failed". After the fight both open them.
- [ ] When you happen to be in a fight at an open bank (a duel beside the banker does it): Shift-B and the bank's bag on the bar say "in
  combat press Escape to close the bank", and Escape closes it. Choosing another character in Bank Buddy's head says you can't do it now.

## 6l. The auction window with the game's Sell tab (2026-12-28; restart the game first: a new file)
- [ ] Open the auction house with the window on "Detail": the game goes to Sell with that item; Quantity shows all of it (the
  number is in the box, not only in Total Price), price and time match.
- [ ] Change price or time in the game's fields: "Detail" follows. Change them on "Detail": the game's fields follow, at once.
  Nothing jumps back and forth while you type.
- [ ] Post with the game's "Create Auction": the next item comes on "Detail" and in the Sell tab.
- [ ] Put an item into the Sell tab yourself: "Detail" goes to it, or your item stays if it is not in the list.
- [ ] Gear and goods both; go to Buy and Auctions (the tab stays yours); with Auctionator's tab open nothing changes.
- [ ] After the auction house: the Hearthstone and other items work (no "only available to the Blizzard UI").
- [ ] Only a few for sale, far under your average: the recommended price is your average, and the row's tooltip says why.
- [ ] Late at night the recommended time is not 8 hours.
- [ ] At the auction house an item's tooltip "Auction:" equals the card's "Auction, after 5% cut" (also after picking a price).
- [ ] Recommended price on a cheap, common material: higher than 1 copper under the cheapest; its tooltip says why.
- [ ] The new look: header and icon, striped rows, section tabs, the chart not cramped, nothing cut off at your UI scale; the
  vendor, mail and trade windows as before.
- [ ] Settings > Side windows: "Always List" and "Always Detail" per window.
- [ ] At the top two boxes side by side, their texts not cut (also while a scan runs); the chart is taller, with more prices
  up its side that do not run into each other.

## 6m. PvP and the card (2026-12-28)
- [ ] Settings > Lists > Reset to defaults: a "Battleground supplies" list, and "Battlegrounds" on the Bank list.
- [ ] Bank Buddy shows six options, PvP under Crafting; nothing is cut or overlapping, and the Carry lists' four loadout
  icons fit in their headers.
- [ ] At the bank, PvP takes out the supplies and the battleground food and bandages; the Marks of Honor stay in the bank.
- [ ] Join a battleground queue with your bags packed for anything but PvP: within a second the widget says "Battleground queue:
  pack for PvP"; at the bank a click packs and the line goes; it also goes when you leave the queue.
- [ ] The same in the middle of a town run: the queue's line stands first, and at the end it is the only pack asked for.
- [ ] Enter a battleground without packing for PvP: "Careful: not packed for PvP" in red. Packed for PvP: no line.
- [ ] In a battleground the to-do says nothing about throwing things away.
- [ ] A mark gained in a battleground is shown as "Battlegrounds", never as a finished quest item.
- [ ] Auction window: the grey line under the name explains itself on mouse-over; "Add to list to avoid auction" fits;
  Post is as wide as "Skip for now".
- [ ] The "Default settings" box's "Auction" line is not cut.
- [ ] "for sale now" never stays at "0+" (it did now and then until you stepped back and forward).
- [ ] Fused Wiring (a deposit of 1 copper): the recommended price is the median, not the cheapest; the grey line says "No
  hurry, so it asks more"; the game's Sell tab has the same price; once it comes back by mail it is a step lower.

## 6n. The lists (2026-12-20 to 25; steps written down 2026-12-30)
Use things you can spare; nothing here sells or deletes. What each filter takes is in `docs/lists.md`.
- [ ] Drop an item on a Carry list: the menu offers the item, its type and its kinds, with "All of them" and which of them (level, professions,
  class); pick one, its slot shows it, and the tooltips of your items name the list.
- [ ] Click a slot: "Quantity" (All, 1, 2, ...), "Move to" and, last, "Take it off the list". With 2 stacks a pack keeps two, the rest goes to the
  next list or the bank. Two lit lists that ask for the same: the larger number.
- [ ] Drag a slot to another place, to another list, and a list by its title: a line shows where it lands; the bags follow that order after a sort.
- [ ] The loadout icons on a Carry list: unlit for Questing, its things go to the bank with the Questing pack.
- [ ] Bank and Sell: "New group", rename it, move a slot into it, take the group away. "Send to someone new...", "Choose who", "Change".
- [ ] The narrower one decides: "Recipes" on Sell and one kind of recipe on Bank: that kind is kept, the others are for sale.
- [ ] A quest item whose quest is done is marked with a trash can, last in the bags; one that a quest in your log uses never is.
- [ ] A recipe says rightly whether you know it, can learn it, or not yet; weapons and armor say rightly whether your class can use them.
- [ ] Close the game and start it again: the lists are as you left them. Settings > Lists > Reset to defaults: the lists of `docs/lists.md`.
- [ ] Light: Bag, Bank and "Move to bank" start empty; each item has an X in its corner; a sort puts the Bag list first, then the game's own
  order, junk and what goes to the bank last. "Clear lists" empties them and leaves Full's lists alone.

## 7. After an AFK session (0.1.394)
The AFK rules are in `CLAUDE.md` ("How to work"). One entry per topic prepared while the owner is away,
added in the same commit as the change; it goes when the owner approves the topic in the game. None is
waiting now.

## 8. The last review, just before the release (owner, 2026-12-19)
Not before: many functions can still change until then.
- **The widget's texts, a serious review.** Walk through every line the widget can show, in every place
  and use case: in a capital (bank, auction house, mailbox and vendor all here), outside a town, in a small
  village or camp (a vendor but no bank), at each open window (bank, vendor, auction house, mailbox), with
  full and with empty bags, after each kind of pack (Questing, Dungeons & Raids, Crafting, Selling, Sending),
  with auction prices up and down, with and without a scan. For each: is the wording right, the colour by
  urgency (board W1-W2), the amounts, what a click does, whether it should be shown at all.

