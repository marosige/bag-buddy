# Before the release

The owner's checklist for the big test at the end (owner, 0.1.340). Each item needs the game.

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
  accessible. A full vendor total is available by hovering the shortened total.
- (0.1.380, `/reload`) At the mailbox press K: the professions window opens right of the mail, the
  "Send" window moves past it (smaller if it must), never over it; close the professions window: the
  "Send" window is back beside the mail. On a narrow screen it may step aside while the professions
  window is open, with no chat line, and return after. Do the same with "Ask for items" open, with a
  letter open (Review request), at a vendor and at the auction house. Close the mailbox while the
  professions window is open: nothing of ours stays or comes back.
- With sale candidates in the bags, open the vendor and inspect the item names, counts, new/approved
  status and value without pressing a sell button. Use Forget on an approved item and Forget approvals
  on the whole list; reopening must preserve the removal for this character. Uncheck an item, change
  the bags, and verify it remains unchecked. Forget approvals must clear the visible selections and
  they must stay cleared after a refresh. With auto-sell off, no vendor sale happens on opening. If
  the list omits items, check the chat warning and GUID support.
- In the separate opt-in sale test, close and quickly reopen the vendor, close the companion before
  the delayed work starts, and try a screen too narrow for a readable companion. No old visit or
  hidden panel may sell. Only visible, previously approved items currently marked for a vendor may
  be sold automatically.
- In a separate opt-in disposable-item sale test, select a previously unapproved ordinary item and
  press Approve & sell. A confirmed sale may add its type to this character's approvals; a rejected,
  interrupted or unconfirmed first sale must not. Repeat with a changed stack, Keep protection,
  changed rules, combat, a held cursor, and by closing the vendor companion before the next stack:
  no later stack may be sold. Check another character has no inherited approval. If buyback or
  money verification is unavailable, the queue must stop and say it could not verify the sale.
- In Clean Up, inspect the deletion confirmation but cancel it. A stack without a readable item GUID
  must not be selectable. In a separate disposable-item test only, change a selected stack or put it
  on a list after opening the confirmation; confirming must not delete that stack. Separately start a
  multi-item deletion and close Clean Up, enter combat or hold another item before the next step:
  it must stop without clearing the cursor. If the game asks for confirmation, handle or cancel it
  yourself; Bag Buddy must not dismiss it or claim an unconfirmed deletion.
- At a mailbox, inspect the recipients without pressing Fill letter. In a separate explicit test,
  fill but do not send a letter, change or close the host while filling, and check that filling
  stops. Locked attachments must not occupy a planned slot or redirect the letter. With many
  recipients or long names, scroll to the end and open a recipient: the current letter and later
  items remain identifiable and the Back and Fill letter buttons stay visible on a short screen.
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
  running. The scan must stop and the original auction controls must continue to work. Reopen and
  check the server-limit display and local settings: no text cut off ("0.05% of your money" whole),
  the window as tall as its lines, the grey notes wrapped inside it, and "With your money now"
  changing when you pick another share. In a separate scan, confirm that prices appear
  only after a complete response; change market or close the window mid-scan and verify previous
  prices remain. Check faction and neutral-market separation, the ruleset and the next day. Verify
  the client provides count, buyout and item ID even when other listing information is missing, and
  that a second pass behaves as expected on Forever, and that the result event the game fires again for each item it
  fetches while the auctions are read (0.1.416) does not stop the scan: it must end with "auction house scanned: N
  auctions, M items." With many listings,
  watch responsiveness during reading, pricing, verification and saving. The mock measurements are
  not client measurements.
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
- With more matching stacks than free trade slots, check Now and Later and verify the price covers
  only Now. Include two differently priced items, and verify an unknown or inverted range makes the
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
  Try dragging a non-empty equipped bag onto an empty bag slot. If the game clears the cursor before
  Bag Buddy's drop hook, the addon cannot verify or perform the removal; report that behavior rather
  than retrying through an unrelated error. Check same-type bags with different item instances,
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
  side tabs and Filters. The whole interface should fit, including with a full bank. Open and close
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
  "N in M") and the "Re-add default packages" button under the last one. Click a tab: its page opens;
  click it again: back to the launcher; click another tab: it switches. Carry holds two lists you did
  not make, "Supplies" and "Dungeon supplies"; their category rows show the slot count small in the
  picture's corner and "N slots" in the line (a warrior or rogue has no Drink row). Click a row: All
  of it, 1, 2, 3, 4, 6; the number follows; the red X takes the row away; the row does not drag. Pack
  Bags with Questing lit keeps 2 healing potions in the bags, with Dungeons & Raids 4 (the larger of
  the two lists, never the sum), the rest in the bank; a category that is on a Bank, Keep, Send or
  Sell list is decided by that list. Delete "Dungeon supplies", open the launcher: "Re-add default
  packages" lists the defaults, ticked where you have them; the unticked one makes the list again
  with its numbers; nothing you made is deleted or changed, and a Carry list of yours called
  "Supplies" counts as the default.
- Away from a bank, click the eyed bank icon beside the backpack. The saved bank opens with the
  right-hand lists, no Pack Bags button and no way to pick up a saved item. Edit a list, close and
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
- In the saved bank, assign two roles to a gear item via right-click. Select multiple class,
  armor and role filters; matches stay bright,
  unknown and nonmatching items dim. Class filters only match classes explicitly listed on the
  item, and role tags must be isolated per character. Clear the filters and check all slots return
  to normal. Start a dungeon gear list from an item and check it belongs to the selected character,
  contains that item and lights only Dungeons & Raids; change its loadout icons and confirm they work.
  Leave a character menu or dungeon review open during an unrelated redraw: it must remain usable.
  Changing the displayed contents, character, page or filters must invalidate the old review.
- Filter a saved-bank page, choose “Review highlighted gear on this page” and inspect the item types
  and character name. Untick one, add the rest to a new or existing Carry list, and verify only those
  types were added and Dungeons & Raids is lit. Change the selection after opening the list picker:
  the old picker must not apply it. At a bank, choose Dungeons & Raids and preview Pack Bags: the
  listed banked gear should be marked to move; do not press Pack Bags during the preview-only test.
- Select an alt and choose multiple roles under Filters. With an otherwise sale-eligible item tagged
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
- Open a highlighted-gear review, then change character, page or filters, close and reopen the saved
  bank, or approach a banker. The review must close, and an earlier Carry-list picker or new-list
  name dialog must not add anything. Item stats against worn gear are shown only for the logged-in
  character, not the selected alt; no filter claims that an item is wearable.
- Inspect same-ID equipment variants with different links, stats or requirements. Their tooltips,
  class filters and item stats must reflect each variant, including after its data loads;
  item-type lists and role tags explicitly cover all variants. Check light armor, unusual stats and
  equipment ten or more item levels below your worn item: none should be marked for sale or proposed
  for deletion for those reasons. A grey item used by an active quest must remain protected.
- Item stats (0.1.366): hover bag gear with Stamina. "Item stats" must be the last part of Bag
  Buddy's lines, "vs" the item it would replace, the Stamina as "+N Health (+n Stamina)". Note the
  character sheet's Stamina tooltip ("Increases health by ..."), equip the item without any
  percentage buff or form, and check the sheet changed by exactly N. Repeat with Intellect (Mana),
  a two-hander while wearing a one-hander and an off hand, a shield while wearing a two-hander, and
  a ring with both ring slots empty. In combat the section says it shows out of combat.
  (0.1.409) Settings > Your bags > Gear comparison: off, the same hover has the Bag Buddy lines and no
  "Item stats" part (also in the saved bank, away from a bank); on again, it is back; with "Advice in
  tooltips" off and the comparison on, the stats show without the Bag Buddy lines. Hover gear with
  Spirit, and gear with Agility: the grey end line names what is not worked out (Spirit's health and
  mana regeneration, the Dodge chance Agility adds) and says that effects the game does not list as stats are not counted.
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
  Verify each deletion and loot completes before another deletion; delayed or rejected outcomes must
  stop the run, which cannot guarantee a full swap. A new loot window must not continue an old run,
  even for identical loot; moved or unreadable stacks must not count as deleted. Check bags and loot
  before retrying.
- At a bank, check that the icon opens the live Bank Buddy rather than the saved view, and that
  leaving or closing the bank closes the live view. Check the icon does not cover the game's bag
  slots with the widget on or off, including at a small screen size.
- In the live bank, check the character header's class icon, colour, level and arrow. Apply the same
  gear filters used in the saved view: matching bank-page items should glow without blocking native
  item clicks or changing search results. Review the highlighted gear and add selected types to a
  Carry list for Dungeons & Raids. Change page, bank type or filter, or close the bank with a picker
  open: the review must close and the old picker must not edit a list.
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
  Settings > Windows > To-do list > Reset puts a moved list back over the bar. Check that Sending is pink and a bank-to-auction task shows its steps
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
  it, then open the bank: the live one follows. Settings > Windows > "Bank Buddy window" > Reset:
  the bank opens where the game puts it again, the saved view in the middle. Nothing jumps while
  dragging, also when an item is looted meanwhile.
- Keys (0.1.374, after a full game restart: Bindings.xml is new): B opens Bag Buddy, Shift-B opens
  and closes Bank Buddy (at the bank it closes the bank), the chest button's tooltip says
  "(Shift-B)". One chat line says Shift-B opens Bank Buddy, then not again. Key Bindings > AddOns >
  Bag Buddy has "Bank Buddy". Give Shift-B something else there: Shift-B does that, one line says
  so; give Bank Buddy its own key: that key opens it and Shift-B is the game's again. Turn Bag Buddy
  off or to Sidekick and reload: Shift-B does what it did before, nothing saved changed. In combat
  nothing errors; a change made then applies after the fight.
- The bar's pictures (0.1.381; the chest redrawn in 0.1.396, after a full game restart: the
  texture is new): left of Bag Buddy's brown backpack, Bank Buddy's chest: blue-grey steel with gold
  bands, a heap of gold coins and the eyes in the lid; told from the backpack at a glance, also at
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
  last saw it in the same window as at the bank: the bank's part left with "View only: visit a
  banker to move items" and a lock at its top, your bags in the middle (use an item, drag one, swap
  a bag), the lists right with their tabs on the edge and the bank's pages under them, the loadouts
  and "Sort Bags" under the lists (Selling and Sending grey, their tooltip says why). An open bag
  window disappears while it shows and comes back when it closes; the Bag Buddy button is unlit
  meanwhile. Pick an alt in the character menu: the old view (bank part and their lists); pick
  yourself again: the full window. Open the bank while it is shown: the live Bank Buddy takes over.
- Free slots (0.1.369): the bag window's icon shows your bags' free slots, Bank Buddy's your own
  bank's (switch to the warband page: the number stays your bank's). Away from the bank the number
  is grey and its tooltip says "when you last saw it"; on a fresh character before any bank visit it
  is not shown. Settings > Free slots: each can be turned off; "How free slots look" switches between
  "(27)" at the icon's foot and "27" in its corner, at once in open windows. Bank Buddy at the bank:
  no "Your bags" title at the top; "Free: n / m" right of your bag slots; the loadout row and Pack
  Bags on the bag slots' line, the loadout's name above them, nothing cut off.
- The bag window (0.1.368): the name Bag Buddy top centre in the game's gold, like any bag's; no
  icons after it. The gear left of the X opens the settings. Drag the title: the window moves and
  stays after closing and a `/reload`; Settings > Windows > Reset puts it back. A click on the icon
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

## 7. After an AFK session (0.1.394)
The AFK rules are in `CLAUDE.md` ("How to work"). This is the owner's list for the return: one
entry per topic, added in the same commit as the change, each shown and tested alone; an entry goes
when the owner approves it in the game (and the topic is merged, if it was on a branch).

- **Current exception (owner, 0.1.394):** until the owner says otherwise, work during an absence
  goes straight on `main`, not on branches, so that testing is easy. Nothing is pushed. A topic that
  is not approved is changed or taken out by a new commit, in the same order. One commit per topic
  below; read each one alone.
- Approved by the owner in the game, nothing to look at again: 0.1.389 (the three Shift-B
  combinations), 0.1.390 (the widget stands clear of the question mark), 0.1.391-0.1.393 (the widget
  list's waits and the slower, reversible animation).
- No game feedback has been passed on for these, so do not take them as tested: 0.1.382 (the run
  price on the widget's lines and the Waylaid Crate category), 0.1.383 (the bag-slot row with the
  keyring in the Bag Buddy window and in Bank Buddy, none beside the widget; section 3 has the
  checks), and in 0.1.384-0.1.388 everything in section 6 except Shift-B.
- Open from earlier: the debug export's coverage gaps, narrowed in 0.1.410 to the six the export lists
  itself under `coverage.notExported`: the moves after a run's first round and what the game really did,
  the single auctions of a scan, the windows you have open and what you typed, Questie's own data, your
  other characters' item decisions, and the loot window before one was seen. The export and List
  calculations are not complete while any of them stands; do not call them so.
- **Order for the return (0.1.421).** The numbers below are not in the order they were made, so test
  in this order, one at a time, saying "ok" or what is wrong before the next: (1) AFK 1, the widget
  list, with its rounds two and three (0.1.395-0.1.401); (2) AFK 3, the selling run's names
  (0.1.397); (3) AFK 2, the icons (0.1.396, reworked 0.1.402: quit the game completely first, a
  `/reload` does not load new pictures); (4) AFK 4, the keyring's blue light (0.1.403); (5) AFK 5,
  a bank bag lights its places (0.1.404); (6) AFK 6, the tooltip's missing auction price (0.1.405:
  scan prices once first; 0.1.416: AFK 14 says what that scan must print); (7) AFK 7, the settings in the game's options (0.1.406); (8) AFK 8, the
  kinds' header banner (0.1.407); (9) AFK 9, the tabs, the default packages and the slots on the Carry
  lists (0.1.408); (10) AFK 10, the gear comparison (0.1.409); (11) AFK 11, the debug export's coverage
  (0.1.410); (12) AFK 12, the widget's actions (0.1.412); (13) AFK 13, the parked stack that stopped every pack (0.1.413, 0.1.414, 0.1.415); (14) AFK 14, the scan that never saved (0.1.416, 0.1.417; it is step 6's test, do them together); (15) AFK 15, the quest "!" on the items in Bank Buddy's bags (0.1.418); (16) AFK 16, the widget review: the wait before the list opens, the clickable bottom line, copper in the amounts, the last step's text (0.1.419, 0.1.420); (17) AFK 17, the pack options: one click starts the pack, the mark is what your bags were last packed for (0.1.421). Each is its own commit, so a topic you do not like can be taken out alone. Nothing is pushed.
- **AFK 1 - the widget list kept open and movable (0.1.395, on `main`; waiting for your test).**
  `/reload`, nothing else needed. Test: pack Questing first. Rest the pointer on the widget until the
  list opens, click it anywhere (0.1.398: a line or an empty spot): the list stays when you move
  away. Drag it elsewhere, `/reload`: it is still open, where you left it.
  Click it again: it closes when you move off. Then pack Dungeons & Raids: the
  pointer alone opens nothing, a click on the bar opens it. Settings > Windows > To-do list > Reset
  puts a moved list back over the bar. Details: section 3.
- **AFK 2 - the icons: a pair in three styles (0.1.396, reworked in 0.1.402, on `main`; waiting for
  your test).** The pictures are textures: close the game completely and start it again; `/reload`
  loads the old files. Before and after pictures: `ikon-elotte-utana.png` in the session files.
  Test, in this order: (1) the bag window's icon and Bag Buddy's button on the bar are the lighter,
  livelier backpack, and the bar's slot shows a close-up of it (the flap, the eyes, the buckle) that
  fills the slot like a game icon, as the round window icon does; Bank Buddy's slot shows a close-up
  of the chest's face and coins; the two are told apart at a glance and nothing is inset in a slot.
  (2) Click either icon: "Bag Buddy icons" opens with three cards, Bag Buddy, Blizzard and Your
  bags, each showing its pair; Bag Buddy is lit and the two columns below are dim. (3) Blizzard,
  Okay: the game's backpack and its bank chest on both windows and on the bar (the chest is the
  character bank's tab picture, `INV_SideTab_Bank_c60`, matched to your reference by eye: say if it
  is another one). (4) Your bags: the left column lists the bags in your bag slots (each picture
  once, the backpack not among them), the right one your extra bank bags as the bank last showed
  them (open the bank once so they are known); with no extra bank bag it shows the game's small
  pouch. Click a bag in each column: Your bags becomes the style and one bag is lit per column.
  Cancel (or Escape): nothing changes. Okay: the bag window, Bank Buddy (at the bank and in the
  saved view) and the bar wear the two bags, also after `/reload`. Take the bag you picked off: its
  picture stays as picked; open the window again: the first bag of the column is lit instead (a pick
  you no longer wear falls back), and only Okay changes the picture. (5) Pick Bag Buddy, Okay, then
  Your bags again: the bags you chose before are lit again. Gone, on your word: the list of all the
  game's icons, bags you do not wear, "largest bag". Open questions for you: (a) with no bag in your
  bag slots yet (a new character) Bag Buddy's side shows the game's backpack, say if it should be
  something else; (b) the earlier `bagIcon` / `bankIcon` choices are not carried over: the pair
  starts as Bag Buddy (the addon is not released).
- **AFK 3 - the selling run named by what it sells (0.1.397, on `main`; waiting for your test).**
  `/reload`, nothing else needed. The widget's bank-then-sell line is now "Pack for Selling" when a
  vendor and the auction house are both needed, "Pack for Vendor" when only a vendor is, "Pack for
  Auction" when only the auction house is (away from the bank: "Bank, then vendor and auction",
  "Bank, then vendor", "Bank, then auction"). Items that wait in the bank for a vendor count now
  too (they never showed before). Open the list: the steps are the bank, a vendor, the auction
  house (each only where it applies), the bank again, each selling step with what it may bring.
  Test: bank some auction items and some vendor items, stand in a capital: "Pack for Selling: N
  items"; the vendor line is not shown twice. Bank only vendor items: "Pack for Vendor"; only
  auction items: "Pack for Auction". At the vendor's window a vendor-only run is not shown, at the
  auction house an auction-only run is not. With auction prices down the auction part is grey
  ("Pack for Auction") and the vendor line stands on its own. Not part of this: the amount missing
  from the shut bar's "Pack for Selling" line (the next item of the list).
- **AFK 1, round two - the widget list: no tooltips, no clicks, a place of its own, a fade (0.1.398, on
  `main`; waiting for your test).** `/reload`, nothing else needed. Test, in this order: (1) rest the
  pointer on the widget until the list opens and hover its lines: no tooltip at all. (2) Click a line's
  text, a step, the empty spots: each keeps the list or lets it go; drag it by a line to move
  it. (3) With "Throw away N finished quest items" showing: a click opens Clean Up, and whether the
  list is kept does not change; nothing is deleted. (4) With one of Bag Buddy's game-setting requests showing (Let Bag
  Buddy sort / fill your bag): it still acts on a click, a right click leaves it. Your decision here:
  you said nothing but Throw away is clickable; these ask your yes before changing a game setting
  (docs/vision.md "The player's UI is theirs"), so I kept them clickable and their tooltip is gone. If
  you want them plain too, they would have to be answered somewhere else. (5) "Bags full: make room" no
  longer opens Clean Up. (6) Move the kept list, then click it: it fades out where it stands; click the
  shut widget on the bar: it fades in at that place, kept; click the bar again: it fades out; click
  it twice quickly while it fades: it turns round. `/reload`: it comes up at its place, fading in.
  Settings > Windows > To-do list > Reset: back over the bar. (7) Bank some vendor and auction
  items and stand in a capital: the steps read "Vendor sell" and "Auction sell" with their amounts,
  nothing cut off. (0.1.401: an amount no longer loses its copper only when it does not fit: every amount
  is its two largest coins, see "Widget list, round three" below.) Not changed: step 4, "At the bank:
  pack your bags again", is still cut where the list is narrow (it is not an amount, you named only
  the two sell steps); say if it should be shorter too. (0.1.419: it now reads "Pack for what's next", AFK 16.)
- **Widget list, round three (0.1.399-0.1.401, on `main`; waiting for your test).** Three commits, each
  `/reload` only, test them in this order. **1 of 3, no pin icon (0.1.399):** open the list and click
  it so it stays: nothing is drawn on it (no mark over the money any more). It must still stay when
  you move away, drag by a line or an empty spot, and a click lets it go. **2 of 3, no scrolling
  (0.1.400):** open the list when it has many lines (bank several kinds of things so there are many
  tasks and steps): there is no scroll bar, no up and down arrows, and the mouse wheel does nothing
  over it; the list is as tall as all its lines and every line shows. While it grows and shrinks the
  lines are cut at its moving edge, as before. Nothing is hidden behind a scroll, so a list taller
  than your screen could not be reached at its far end: the game only keeps the window on the screen.
  That takes some forty lines, so no rule is made for it; tell me if you want one. **3 of 3, the amounts
  (0.1.401):** carry or bank some vendor and auction items and stand in a capital, so the list has
  "Sell at a vendor: N items" and "Sell at auction: N items", and rest the pointer on the bar. Each line
  keeps its whole text with its item count, and its amount is two coins: gold and silver (no copper),
  or silver and copper when there is no gold, or copper alone. The steps of "Pack for Selling" ("Vendor
  sell", "Auction sell") show the same two coins. With auction prices up or down the auction line ends in
  " (prices up)" or " (prices down)": where the list is too narrow for that, the note is dropped first, so
  the amount stays; if a line is still cut, tell me which and how wide the list was. The shut bar: the two
  lines' small amounts are still two coins, and the "Pack for Selling" line shows the sum of its steps.
  Nothing changes in what anything is worth.
- **AFK 4 - the keyring's blue light (0.1.403, on `main`; waiting for your test).** `/reload`, nothing
  else needed. Test, in this order: (1) open the bags (Settings > Your bags > "Bag slots" on) and click
  the keyring at the end of the bag slot row so your keys show under the reagent bag; rest the pointer
  on the keyring: every key slot, the empty ones too, takes the game's blue light, as a bag slot lights
  its bag's slots; move off: the light goes. (2) With the pointer still on the keyring, click it: the
  keys hide and nothing stays lit; click again: they show and light at once. (3) With the keys hidden,
  hover the keyring: nothing lights anywhere. (4) The same in Bank Buddy, at the bank and away from it:
  its keyring (the end of its bag slot row) lights the keys on their rows in the middle. (5) Rest the
  pointer on the keyring and press B to close the bag window, then open it again: no stale light on the
  keys. Not part of this: the blue light of the bank's bag slots in the saved bank view (the next item).
- **AFK 5 - a bank bag lights its places in the saved bank (0.1.404, on `main`; waiting for your
  test).** `/reload`, nothing else needed. Test, in this order: (1) away from a banker, open the saved
  bank ("As you last saw it", "View only"); rest the pointer on a bank bag slot in the "Bag Slots:" row
  that holds a bag: that bag's slots among the bank's take the blue light, as your own bags' slots do in
  the middle; move off: the light goes. (2) A bag whose slots are on the other page lights nothing on
  this page; open that page from its side tab and rest the pointer on the bag again: they light. (3) A
  locked or empty bag slot lights nothing. (4) Another character's saved bags and bank (the character
  header's menu): the same. (5) At the banker the game's own light does this on the live bank, which I
  did not change: rest the pointer on a bank bag slot there; if its places do not light, tell me. Open
  question: the light is drawn 5 px beyond each slot with the game's `store-item-highlight` picture, a
  guess of the size the game gives it in your bags; say if it looks bigger or smaller.
- **AFK 6 - why a tooltip shows no auction price (0.1.405, on `main`; waiting for your test).**
  Finding, not a price fix: nothing in the price code is wrong. Your saved scan ("Horde mode 15",
  7,606 items) was written before the evidence marker of 0.1.360, and a day without it proves one
  auction, however many it lists. The Large Green Sack has two such days, which count as 2 auctions,
  fewer than the 3 needed, so it has no price and the tooltip says "No auction prices for it yet"
  (right, by the rules as they are). All 7,606 items are in that state; the calculation list said
  "Items priced: 7606" because it counted every scanned item. It now says "Items scanned" and
  "Items priced" apart, the second only the items that have a price. I added no fallback price.
  `/reload`. Test, in this order: (1) at the auction house press Scan Prices and let it finish (the
  server allows one about every 15 minutes). (2) Rest the pointer on the Large Green Sack: an
  "Auction:" line shows under "Vendor:" (it needs "Show auction estimates on items" in the auction
  companion, on by default, and Bag Buddy mode, not Sidekick). Try a few more items; one with fewer
  than 3 auctions in the scan has no price, as intended. (3) Settings > Developer Options > List
  calculations > Auction prices: "Items priced" is lower than "Items scanned" only by the items too
  rare to price. (4) If the sack still shows no price after a fresh scan, my reading is wrong: run
  `/bab debug`, `/reload` and tell me; the list has the sack's days, last price and auctions. (0.1.416: it
  was only half right, the fresh scan could not finish: AFK 14.)
- **AFK 7 - the settings in the game's options, Clean Up without tabs (0.1.406, on `main`; waiting for
  your test).** `/reload`, nothing else needed (no new picture). The settings are no longer a tab of
  the Bag Buddy window: they are a page of the game's own options, and the Settings tab and its side
  tabs are gone. Test, in this order: (1) Esc > Options > AddOns: "Bag Buddy" is in the list on the
  left. Click it: the page shows the logo and name, the line "Who runs your bags? Everything below
  follows it.", the Sidekick / Bag Buddy box and the same sections as the old tab (Your bags, Free
  slots, Windows, Other, Developer Options closed at first), the list scrolling inside the page.
  (2) Everything works from there: a checkbox, the two dropdowns, the Reset buttons, the Developer
  Options header, Export / Show / Open (their windows come up in front of the options), and after
  picking the other mode "Reload to apply". (3) The minimap button: left click opens Clean Up and a
  second left click closes it; right click opens the options on the Bag Buddy page, also from another
  page (a second right click leaves it open: Esc closes it). Its tooltip says "Left-click: Clean Up".
  (4) `/bab` opens and closes Clean Up; `/bab options` opens the page; so does the gear left of the
  bag window's X. The crate button beside the bag's sort button, the widget's "Throw away N finished
  quest items" line and "Clean up" in the loadout menu (away from a bank) all open Clean Up too.
  (5) Clean Up is titled "Bag Buddy - Clean Up" with nothing on its right edge.
  (6) Pick another page of the options and come back, or change something elsewhere (the bag menu's
  "Bag slots") and reopen: the page shows the current choices. If the options panel can be resized,
  the rows follow its width. The panel's Defaults button resets nothing of ours (the page has no
  defaults); tell me if it shows an error. Not verified in game: all of it, the page's size and
  place inside the panel, opening the options in combat and the export window in front of them.
- **AFK 8 - the kinds' header is a banner that fades out under it (0.1.407, on `main`; waiting for your
  test).** `/reload`, nothing else needed (no new picture). Your words: the header's background is
  good, make it a banner: "fade down from the top and so disappear, under the header". The framed card
  at the top of an open kind is gone: the kind's colour (the same dark tint and light as before) now
  hangs from the top edge, is strongest there and fades out down the line (linear, over the header's
  own height), gone at its bottom edge, with a 1 px line along the top. Test: open Bank Buddy (at the
  bank, or the saved view away from it) and click the right-hand tabs in turn, Carry, Bank, Keep,
  Send, Sell (0.1.408: the Packing tab and the Home tab are gone). Each page's top: no box, no side or
  bottom edge, the colour (teal, sand, silver, rose, gold) strongest at the top and gone before the
  first list's header; the name, the line, the + and the eye are readable and still work; the list
  header under it ("Other" ...) is not tinted. Then click the open tab again, so that no tab is open
  (the launcher): its rows are as before, ribbons running into the tabs (I left them alone: they already hang off the tabs; say if you want the same
  fade there). Tell me what to change: how fast it fades, how strong the top is, the thin line on
  top. Not verified in game: all of it; the strength is my reading of the old card's top.
- **AFK 9 - Bank Buddy's tabs, the default packages and the slots on the Carry lists (0.1.408, on
  `main`; waiting for your test).** `/reload`, nothing else needed (no new picture). Your words, from
  the tabs and packages notes: no Home or Hearthstone tab, the strip starts with Carry (Carry, Bank,
  Keep, Send, Sell); with no tab chosen the start page shows, and the active tab pressed again switches
  it off; the Packing tab is not needed; a "Re-add default packages" button that brings back the
  default packages one by one, by category or all at once, and never deletes or overwrites. What I
  built: the five tabs and the launcher (the old Home screen without its own tab and intro), the
  Packing tab and its page gone (the category order is a Settings row again, Your bags > Category
  order > Change), and, so that the default packages are real and the Packing tab has a replacement, a
  Carry list can hold a category as all of it or as 1, 2, 3, 4 or 6 slots (click the category's row;
  the number is small in the picture's corner; the larger demand of several lit lists wins, never the
  sum). Every character gets two Carry lists once: "Supplies" (lit for Questing and Dungeons & Raids:
  1 food, 1 drink for a class that uses mana, 2 bandages, 2 healing, 2 mana / rage / energy potions)
  and "Dungeon supplies" (lit for Dungeons & Raids: 4 healing, 4 power). Test, in this order: (1) Esc >
  Options > AddOns > Bag Buddy > Your bags: "Category order" with Change opens the order window, and
  there is no loadout, amount or free-space row in Settings. (2) Open Bank Buddy (at the bank, then the
  saved view away from it): the tabs read Carry, Bank, Keep, Send, Sell from the top, nothing else, the
  bank's own page tabs under Sell. With no tab open the five rows sit level with their tabs and the
  "Re-add default packages" button under the last one. (3) Click Carry: "Supplies" and "Dungeon
  supplies" (a warrior or rogue has no Drink row); click Carry again: the rows are back; click Bank,
  then Sell: each switches at once. (4) On "Supplies" click the Healing row: All of it, 1, 2, 3, 4, 6;
  pick 3: the corner number is 3 and the line says "3 slots"; the row does not drag; its red X takes it
  away. Pack at the bank with Questing, then with Dungeons & Raids: Questing keeps 3 slots of your best
  healing potions, Dungeons & Raids 4, the rest stays in the bank. (5) Delete "Dungeon supplies", back
  to the launcher: "Re-add default packages" lists both, "Supplies" ticked; click "Dungeon supplies":
  the list is back with 4 and 4; "Re-add all" now does nothing; nothing you made changed. (6) Make a
  Carry list called "Supplies" yourself on a character that never had the defaults: no second one
  appears. Open, waiting for you (nothing was guessed): (a) the Camp package (Hearthstone and camping
  bag, "for Questing and Dungeons & Raids"): Bag Buddy always carries them, in every loadout, and a
  Carry list not lit in Crafting would bank them there: lit in Crafting too, or the Hearthstone out of
  Crafting? (b) the profession and gathering packages, whose contents were marked "to be verified";
  (c) quantities for a single item ("camping chair, 1 slot"): only categories have a number; (d) a
  Bank, Keep, Send or Sell list that names a category decides before a Carry list's slots: say if the
  slots should win; (e) the free bag space and which packages to carry when they do not fit: no
  setting any more, Pack Bags keeps 20 % free for Questing and 10 % for Dungeons & Raids as before;
  (f) as your notes say, the other potions, elixirs, flasks, scrolls and camp extras (which the old
  Packing page carried some of) are in neither default list, so they go to the bank until you put them
  on a Carry list, and Dungeons & Raids carries 1 drink, not the old 2; (g) the
  by-category button of "Re-add" only shows once there is a second category (today there is one:
  Supplies). Not verified in game: all of it (the strip with five tabs, the launcher level with the
  tabs, both menus, the packing result).
- **AFK 10 - the gear comparison: checked, a switch, and what it does not work out (0.1.409, on `main`;
  waiting for your test).** `/reload`, nothing else needed. Your words (the MVP notes): the comparison
  stays and shows the effect for the character as it is now (Stamina as Health), only where the relation
  can be proven, no guessing, no build, talent or score advice, and it can be switched off in Settings.
  What I found: the code already worked the four main stats out with the game's own character-sheet
  formulas, and I checked each against the game's own source (`Camelot/PaperDollFrameStats.lua` in the
  forever branch of the UI source): Stamina is 1 Health per point for the first 20 and `UnitHPPerStamina`
  after that; Intellect is Mana the same way (15 per point after 20; none for a Warrior or Rogue) and
  spell crit from `GetSpellCritChanceFromStat`; Strength is Attack Power from `GetAttackPowerForStat`;
  Agility is Attack Power, Ranged Attack Power, crit chance and 2 Armor a point. The calls and constants
  are the sheet's own, so the numbers are unchanged. What I changed: (1) Settings > Your bags > "Gear
  comparison", on by default, under "Advice in tooltips"; it covers the bag tooltips and your own saved
  bank, and works apart from the advice (before, it only showed together with it). (2) What the sheet
  counts but gives no value per point for is named at the end of the tooltip, not left out silently:
  Spirit's health and mana regeneration and the Dodge chance Agility adds (the game's calls for them take
  no stat or amount, only your totals now). Nothing is estimated. (3) The end line now says what is
  not counted: effects the game does not list as stats (Equip effects, procs, set bonuses, percentage
  changes). Test, in this order: (1) Hover bag gear with Stamina: "Item stats" is the last
  part, "+N Health (+n Stamina)". Equip it with no percentage buff or form: the sheet's Health changed by
  exactly N. Repeat with Intellect (Mana and spell crit), Strength (Attack Power) and Agility (Attack
  Power or Ranged Attack Power, crit chance, Armor): the sheet agrees within rounding. (2) A piece with
  Spirit, and one with Agility: the grey end line says "Not worked out: ..." with exactly those, and the
  Stamina-only piece has no such sentence. (3) Settings > Your
  bags > Gear comparison off: the same hover has the Bag Buddy lines and no "Item stats"; also in the
  saved bank (your own character, away from a bank). (4) On again, with "Advice in tooltips" off: the
  stats show alone. Open, for you: (a) a Warrior's or Rogue's Intellect shows as the plain stat (the
  sheet only gives them spell crit chance); say if you want that line; (b) Strength's Block value (1 per
  20 points) is not shown: the sheet says it only for some classes and the list is in the game's text,
  which is not in the source I can read, so I did not guess; (c) talents, buffs and forms that change a
  stat by a percentage are not counted, as before. Not verified in game: all of it, above all the
  numbers against the sheet and the end line's wording.
- **AFK 11 - the debug export's coverage: the moving, selling, gear, letter and price calculations
  (0.1.410, on `main`; waiting for your test).** `/reload`, nothing else needed. Your words (the AFK
  request): close the export's coverage need, audit it again from the real code, add the inputs, outputs
  and decisions so each calculation can be repeated and checked, keep it started by you and local, and
  do not call it complete while anything is missing. What the audit found: the export held what was
  decided about each item, but not what Pack Bags, the sort, a bag swap, the loot swap, the vendor
  window, a letter or a trade, the gear tooltip, the tooltip's price lines and the Clean Up quest check
  work out from it, and not the numbers the decisions follow. What is new (all read only: each plans with
  the code the real run plans with, and moves, sells, mails or deletes nothing; the format is still
  version 1, the old entries stay): (1) each loadout's Decisions now hold the numbers the rules follow
  (`inputs.rules`: the free space each loadout keeps, how far below your level counts as outdated, the
  auction house's cut and margins) and what the context answered (`inputs.derived`: the bag slots each
  category gets, item and required levels, the level you wear in the slot, the auction price of what is
  sold); (2) Calculations > Moving: "Pack Bags, Selling and Sending" (at the bank, for each loadout, the
  Selling and the Sending run: the swaps and the two phases of the first round, each move with the side
  it leaves, the room, the share kept free and what is left after), "Sorting" (your bags, your bags in
  the Selling layout and the open bank: each group of bags with the ranks its slots are ordered by and
  the bags' Assign to flags, the first round's swaps and a cycle's second round), "Swapping a bag" (each
  bag that holds items: does it fit elsewhere, where each stack would go) and "Swapping loot for room"
  (the room your bags have, what would be offered to throw away cheapest first, and the last loot swap
  the game offered this session); (3) "Selling at a vendor" (each stack the vendor window would list:
  identified, approved type, still marked for a vendor, on a list, in a quest's use, can it be sold now,
  and whether Auto-sell is on); (4) "Tooltip prices" (the Vendor and Auction lines of each stack you hold,
  for the stack and for one item, the auction price behind them and the cut); (5) "Gear stat
  comparison" (the Item stats of each piece of gear: the slot, what is worn there, the raw changes, the
  lines, and your stats now as the character sheet gives them, with which of its formulas exist); (6)
  "Clean Up: quest evidence" (each candidate with what the game, the tooltip, your quest log and Questie
  say, and the verdict or why it is kept; your quest log as it reads it); (7) "Letters and trades" (for
  each person, what filling a letter would put in, up to 12 items, and what a trade would offer, 6 at a
  time, with the price range; two characters with the same first name cannot be addressed by it and
  say so); (8) Auction prices also holds the vendor's price and the item class the quest-item rule
  reads. What it still does not hold is `coverage.notExported`: six lines, none says complete. Test, in
  this order: (1) At the bank, with Bank Buddy's gold glow on: Settings > Developer Options > Debug
  export (Use current data if it asks), Reload, then open `BagBuddyDB.debug` in the saved variables
  file or List calculations. Under Moving, "Pack Bags, Selling and Sending" has one record for each
  loadout plus Selling and Sending, and the slots in the `moves` of the loadout you picked (the Selling
  or Sending record while that is picked) are exactly the slots that glow. Press Pack Bags: the first
  things that move are the items its first round lists (later rounds may move more). (2) Walk away
  from the bank and export again: the Pack calculation says the bank is not open and plans nothing,
  and the sort lists your bags only. (3) At a vendor, window open: "Selling at a vendor" says so and
  has a row for each stack the sell list shows; the rows the window would sell say yes under "Can sell
  now" (a type you never approved says no until you confirm its sale); the export sold nothing. (4) At
  a mailbox: "Letters and trades" names the people and items the Send window lists, up to 12 for a
  letter; nothing was filled. (5) Hover a piece of gear and a stack of something with a price: its
  "Item stats" lines are in "Gear stat comparison" and its Vendor and Auction lines are in "Tooltip
  prices" (hold Shift: the single item's); an item with no auction price has no Auction line there
  either. (6) A Clean Up candidate (a quest item of a finished quest, a story item) is in "Clean Up:
  quest evidence" with the reason that matches the Clean Up window. (7) After every export your bags,
  bank, money and the mailbox are as they were, and the auction house was not asked for anything. (8)
  The export is a local file: the game writes it only on a reload or logout, nothing is sent anywhere.
  Open, for you: the six lines of `coverage.notExported` are still open, each with its reason: the
  later rounds of a run and what the game really did (the run reads the bags again after every step),
  the single auctions of a scan (never kept), what you ticked or typed in a window, Questie's own data,
  your other characters' item decisions (they need that character as it is now) and a loot window
  before one was seen; say which of them you want and how. Not verified in game: all of it, above all
  that the planned first rounds equal what the real runs do and that the vendor, mailbox and trade
  fills match the windows.
- **AFK 12 - the widget's yellow action lines (0.1.412, on `main`; waiting for your test).** `/reload`
  is enough. Your words: the widget has no tooltip and its lines are no buttons, but a line that can
  really be done where you are is yellow and clickable. What it does: (1) at the open bank the
  "Pack for Selling" line is yellow; a click starts the same packing for the selling run as the
  Selling run in the bag button's menu. (2) At the open vendor, Auto-sell off: a yellow "Vendor sell:
  N items" line; a click does what the vendor window's Approve & sell does (the stacks are checked
  again, a new type is approved as there); with that window not on screen the click only shows it and
  sells nothing. With Auto-sell on there is no such line. (3) At the open auction house, when a scan is
  due: a yellow "Scan the auction house" line; a click starts the scan like the companion's button; no
  line while a scan runs or the server's wait is on. (4) "Auction sell" has no action: left open for
  you to decide; nothing is put up for auction. (5) On the shut bar a yellow line can be clicked: the
  list now waits 0.7 s (0.1.419: 1.2 s, AFK 16) before it opens over it when the bar has such a line (0.175 s otherwise), and
  the list grows a little faster (0.5 s, was 0.6). A click on the line does its action, and is not the
  pin toggle; Throw away and the game-setting requests stay clickable as before. The blue
  "Packed for ...: back to a bank" colour is unchanged. Test: at the bank with things to sell, hover
  the bar, click the yellow line, see the packing; at a vendor click "Vendor sell"; at the auction house
  click the scan line; check the list does not open before you can click, and still opens when you rest
  on the bar. Not verified in game: all of it, above all the click on the bar's line (the pointer
  passing between the bar and its line without flicker).
- **AFK 13 - the parked stack that stopped every pack (0.1.413-0.1.415, on `main`; an urgent blocker, waiting
  for your test).** `/reload` is enough. Your words: you cannot pack any more, it always says "packing
  stopped: a parked stack remains or cannot be identified". What was wrong: the pack's moves had run, only
  its end refused, because a record of what Selling parked no longer matched; and Bag Buddy's own bank sort
  was one cause: it merged a parked partial stack into another partial stack of the same item, so the stack
  the record names (its count) was gone and every later pack stopped (reproduced in the smoke test). What
  it does now: (1) the sorts leave a parked stack exactly where Selling put it (the other partial stacks
  still merge); (2) a stack you took out yourself, or whose rule changed (the pack takes it back as an
  ordinary item, or, on a Bank list or a vendor rule, leaves it in the bank: 0.1.414, that last one had
  still stopped every pack at its end), ends its record; (3) the stop names the stacks (three at most) and `/bab parked` lists
  every one and where it is now (in the bank as parked, in your bags, changed in the bank, in neither, or
  what could not be read, such as the warband bank or a shut bank), reading only, moving nothing; (4) a pack that moved something and then stopped
  no longer leaves the earlier "packed for" claim (the widget said "Packed for Selling" over a bank that
  held things to sell); a finished run sets it again. What it does not do: a record that is already wrong
  (one the old sort broke) still stops the pack, it is not guessed away. Test: (a) `/reload`, open the bank,
  `/bab parked`: send me the lines of a stuck one (item and status); (b) after looking, `/bab forgetparked`
  ends the tracking of all of them and moves nothing, the stacks stay in the bank; (c) a Selling run with a
  Keep item that has a second partial stack in the bank, then Pack Bags: that Keep stack comes back alone
  and the pack finishes; (d) take a parked stack out by hand, Pack Bags: it finishes; (e) put a parked Keep
  item on a Bank list, Pack Bags: it finishes and the item stays in the bank; (f) 0.1.415: a Selling
  right after a Questing pack stopped with "the character's item decisions changed" and no reason; the
  line now says what it saw in brackets (your quest log changed, you levelled up, Bag Buddy finished
  matching your items with quests, ...): if it stops again, send me the words in the brackets and what
  you had just done (a quest handed in or accepted, a level, a change of gear). Not verified in game:
  all of it (the game's stack identity, the sort skipping the parked slot in the real bank).
- **AFK 14 - the scan that never saved: it stopped on the game's own item updates (0.1.416, 0.1.417, on `main`;
  waiting for your test).** `/reload` is enough. Your words: Scan Prices finished and the Large Green Sack
  still shows no auction price. What I found in your saved file ("Horde mode 15", 7,606 items): not one
  day in it was written by the scan of 0.1.360 or later, and the last request for a scan was made about 17
  minutes before the file was saved, so a scan was asked for and nothing came of it. The cause: 0.1.360
  stopped the scan at any second result event ("auction house scan stopped: the results changed"). The game
  fires that event again for each item it has to fetch while the auctions are read (the Warcraft wiki says
  so; before 0.1.360 Bag Buddy stopped listening after the first answer), so a scan with any item the
  client had not met yet stopped in its first moments and saved nothing; the AFK 6 finding (old days count
  as one auction each) was true, but a fresh scan was the way out and that one could not finish. Now only
  the first event is the answer. A real change is still caught by the data: the number of auctions is
  checked on every batch, and the second read must match the first auction by auction; the two stops say
  "the number of auctions changed" and "the auctions changed while they were read". I added no price and
  changed no threshold (three auctions still needed). Not proven in your game: I had your saved file, not
  the chat line of that attempt; the smoke test reproduces the event after every frame (it saved nothing
  before the fix and saves now). Test: (1) `/reload`; at the auction house press Scan Prices and keep the
  window open until it ends: the chat must say "Bag Buddy: auction house scanned: N auctions, M items."
  (the server allows one scan about every 15 minutes: if it says the limit is active, wait). (2) Rest the
  pointer on the Large Green Sack: an "Auction:" line under "Vendor:". (3) If the chat says "auction
  house scan stopped: ..." instead, send me the words after "stopped:" and anything the game printed in
  red; after a `/reload` I read the saved file (nothing is invented). (4) Settings > Developer Options >
  List calculations > Auction prices: the market's last scan is now, "Items scanned" a few thousand.
  0.1.417, after your retest ("always 2 days ago"): the request time in your saved file is 87 seconds
  after 0.1.416 was made and the file was saved 50 seconds after the request, so that press most likely
  ran the old code (a game that was already running keeps the files it loaded; only a `/reload` after the
  update loads the new ones). That is my reading of two timestamps, not proof, and the chat line of that
  press is gone, so I could not see why it stopped. A new scan costs 15 minutes, so now a stop explains
  itself. (5) At the auction house type `/bab scancheck`, right after the `/reload`, also while the button
  says "Server limit": it reads the auctions the game still holds from your earlier scan the same way a
  scan does, asks the server for nothing and saves nothing, so you can repeat it at once. The chat says
  "auction house check: the N auctions the game holds (M items) read the same twice and could be saved;
  nothing was changed." (a real scan can then save them), or "auction house check stopped: ..." with the
  auction's number and the values it could not use (or "reading auction N failed", or "processing failed"
  with the error), or "the game holds no auctions right now; a scan gets them" (then only a real scan can
  tell). (6) How every scan or check ended is kept with the version that ran it: Settings > Developer
  Options > List calculations > Auction scans shows "Last scan or check tried" with the time, the version,
  the line and how far it had read (the same is in `/bab debug`). Send me that line, or the words after
  "stopped:", and I need neither your saved file nor another wait. No price is invented and three auctions
  are still needed.
- **AFK 15 - the quest "!" on the Craftsman's Writ in Bank Buddy's bags (0.1.418, on `main`; waiting
  for your test).** `/reload` is enough. Your words: in the bank the item has the big yellow "!", in the
  bag it does not, and you want the cause, not a cover. The cause: the game draws that "!" (an item that
  begins a quest you are not on) and the quest border in its own update of its own item buttons, with
  `UpdateQuestItem` and what `GetContainerItemQuestInfo` says. The bank's slots are the game's, so they
  had it. While the bank is open Bank Buddy hides the game's bag windows and shows your bags as buttons
  of its own (the reagent and key slots of the bag window are ours too); Bag Buddy filled them by hand
  and never asked the game for the "!". No rule of ours decided it, so no quest log is involved, and the
  tooltip's "This Item Begins a Quest" case is the one fixed. Now those buttons ask the same way
  (`ns.UpdateQuestOverlay`). Not proven in your game; the smoke test checks the question is asked for
  both places and for a quest you are not on. Test: (1) `/reload`; with the bank open, the Craftsman's
  Writ in Bank Buddy's "Your bags" has the big yellow "!" like in the bank. (2) A quest item for a quest
  you are on shows the yellow quest border instead; one you are not on shows the "!". (3) Take the Writ
  out of the slot (or hand it in): the "!" goes with it. (4) Type something the Writ does not match in
  the bank's search box: its "!" fades with the slot. (5) Without the bank the game's own bag shows the
  "!" as before; a key that is a quest item shows it in the bag window's key slots.
- **AFK 16 - the widget review: the wait, the bottom line, copper, the last step (0.1.419, on `main`;
  waiting for your test).** `/reload` is enough (no new picture). Your words: the list comes up too fast,
  it seemed right and then something made it fast again, there is no chance to click the bottom line;
  opening and closing by itself is good but it must wait longer. The vendor and auction amounts could show
  their copper now that the names are shorter. And step 4, "At the bank: pack your bags ...", is cut off.
  What was wrong: 0.1.412 gave the long wait, and the mouse on the bar, only to a line the game can do
  now (Pack for Selling at the bank, Vendor sell at the vendor, the auction scan). The yellow "Throw away"
  line, which you click in the picture, is a line of another kind: it had neither, so the list opened after
  0.175 s over the bottom line and the bar line took no mouse. It also explains "good, then fast": while a
  Pack for Selling line stands the wait is long, and when that line is done (the packing finished) the
  wait is the short one again. Now every line you can click (an action, Throw away, a request for a game
  setting) takes the mouse on the bar, and the list waits 1.2 s (was 0.7 s) when one of the two lines on
  the bar is such a line; with none it opens after 0.175 s as before. Copper: an amount shows its whole
  value (gold, silver and copper) when the line keeps its whole text and the amount still fits, on the
  shut bar, on the open list's lines and on its steps; when it does not fit it shows the two largest coins
  as before, and no price is made up. The last step of a run is "Pack for what's next" (back at the bank,
  pack the loadout you go on with: Questing, Dungeons & Raids or Crafting, you pick it there; 0.1.419 said
  "Pack for adventure", which is wrong for a crafter, so 0.1.420 names no goal). Not changed on
  purpose: if you leave the list and come back within about 0.8 s (the 0.3 s it waits to close plus the
  0.5 s it shrinks) it opens again at once, so the list does not flicker (0.1.392); say if that should wait
  too. Test: (1) `/reload`; make a bar with the yellow "Throw away" line (finished quest items) as one of
  its two lines, rest the pointer on the bar without moving: the list comes about 1.2 s later, and a click
  on the yellow line before it does opens Clean Up and does not open or pin the list. (2) At the open bank
  with things to sell: the yellow "Pack for Selling" line, the same wait, a click starts the packing. (3)
  A bar with no yellow line and no request: the list opens quickly (0.175 s) as before. (4) Bank some
  vendor and auction items and stand in a town: the steps and the bar's run line show the copper
  ("1 gold 40 silver 71 copper" with the coin icons) when there is room, two coins when there is not. (5)
  The 4th step reads "Pack for what's next", whole. Not verified in game: all of it, above all whether 1.2 s
  is the right wait (it is one number, `ACTION_DELAY` in Widget.lua) and how the widths fall on your screen.
- **AFK 17 - the pack options: one click starts the pack, the mark is what your bags were last packed
  for (0.1.421, on `main`; waiting for your test).** `/reload` is enough (no new picture). Your words:
  choosing a mode and then pressing the button is an unnecessary double click; every option should be the
  click that starts the pack; the marked one is the one packed last, and when the bags are changed by hand
  none is marked; the name must not appear only after a click, because a click now also sorts, so put it
  beside or below. What changed: the box bottom right under the lists has five options, Questing,
  Dungeons & Raids and Crafting in the left column, Selling and Sending in the right, each the stance
  picture with its name beside it, always visible. The name above the row and the Pack Bags / Sort Bags
  button under it are gone, and with the button its right-click menu (Clean Up stays in the bag window's
  header, on the minimap button and in `/bab`). A click on an option is the pack itself, on the same
  conditions as the button had: at the bank a loadout packs (what belongs in the bank goes in, what it
  wants comes out, both sorted) and Selling / Sending take their items out; away from the bank a loadout
  sorts your bags and becomes the loadout in use, and Selling / Sending are grey (they need the bank).
  While a pack or a sort runs all five dim and a click does nothing, not even the loadout changes (that
  would stop the run). The mark: when a pack finishes Bag Buddy keeps what the bank held at that moment,
  each item with how many of it lie there, not where; the option stays marked while the bank still holds
  exactly that. Taking something out of the bank or putting something in by hand clears the mark, and
  putting it back as it was brings it back. Loot, using things, selling and moving things around in your
  bags (a sort too) do not clear it, so what you pick up on a quest or in a dungeon is not a "mess". A
  pack made before 0.1.421 has no record, so nothing is marked until the next pack. A marked option
  stays in full colour (gold name, lit) where it cannot be clicked, for example Selling away from the
  bank. Test: (1) `/reload`, open the bank: five options with their names whole, two columns, the block
  in the middle of the box, no button under it, no name above it (say if a name is cut or it is
  crowded). (2) Click Questing: it packs at once, and when it has finished only Questing is marked. (3)
  Take one item out of the bank by hand: a moment later none is marked; put it back: Questing is marked
  again. (4) Loot or use something, sell a grey, sort the bags: the mark stays. (5) Click Selling: it
  takes out what is to sell, then Selling is marked. Close the bank, open Bank Buddy from the chest icon:
  Selling is still marked (gold) but cannot be clicked, and its tooltip says "Only at the bank". (6) Away
  from the bank click Questing: your bags sort and Questing becomes the loadout in use; the mark does not
  move (it only follows a pack). (7) While a pack runs the options are dim and clicks do nothing. (8)
  Hover an option: its name, what a click does, and "Your bags were last packed for this." on the marked
  one. What the mark can tell (looked into in 0.1.422): only what the bank holds. It is the other half
  of every move between the bags and the bank, so it changes when you, another addon or Bag Buddy's own
  library take-out make one, and it does not change for loot, use, selling, mail, deleting or any sort.
  Nothing on the bag side tells a hand from the game: its events carry no cause, and a gain is loot, a
  purchase, a letter, a trade or a withdrawal, a loss is use, a sale, a letter, a trade, a deletion or a
  deposit. Moving a stack to another slot, splitting, merging and the game's own sort change only where
  things lie, so they leave the mark; I did not call them a mess. Not seen: a move with the other bank
  than the one the pack was made at, and stacks reordered by hand. The mark also ends too soon in two
  cases: a pack at the warband bank ends with any character's change there, and banking loot by hand (what
  the pack would do) ends it. Questions I did not decide for you: (a) should reordering the stacks the
  pack left count as a mess? It can be measured exactly with each stack's GUID (loot and use never cross
  two stacks that stay), but a hand, the game's sort and another addon look the same, and how much
  reordering (one stack moved? several?) is yours to say; (b) should changing a Carry list or a rule
  after a pack clear the mark? Now it does not; (c) Selling stays marked after everything is sold, until
  the next pack (the widget then says "All sold: pack your bags again"). The
  gold glow of what a pack would move still follows the loadout in use (or the run you clicked last), not
  the option under the pointer. Not verified in game: all of it, above all the widths of the two columns
  (the box is 298 px wide; "Dungeons & Raids" needs about 100 px in the game's font) and that the
  game's check button keeps showing the mark after a click.

  **AFK 17, round two (branch `fix/pack-options`; waiting for your test).** Your words: while it packs,
  say "packing for Questing / Selling..." with a percent instead of five dimmed buttons; when done show
  "Done" for a second or two, a click brings the list back at once; Sending with no list should not just
  light up: open its tab (every pack option, when its lists are completely empty); a click that changes
  nothing (Questing then Dungeons with the same bags) should say the bags are already set. What changed:
  (1) The five options are replaced by a status while a pack or a sort runs: "Packing for <name>" (or
  "Sorting for <name>" away from the bank), the steps like a quest log (no bar, no percent: your call, the n/total is enough): Calculating (the first moment after the click), Move items (n/total), Sort your bags, Sort the bank, each done (green check, grey), in progress (arrow, yellow) or to do (empty box, light grey), all four showing at once. The total can grow when a later round adds moves. Away from the bank: Calculating, then the sort. (2) At the end "Done" (with "Packed for <name>") stays 3 s, then the options come
  back; a click on it brings them at once. A pack that found nothing to move says "Already set"; one that
  stopped says "Stopped" (the chat line says why). A sort from the bag window does the same here. (3) An
  option with nothing on its lists opens that tab and packs nothing: Sending with no Send list items opens
  Send; a loadout with no Carry list lit in it (Crafting at first) opens Carry; Selling works from the
  prices and never does this. The tooltip says so. Test: (a) bank open, click Questing: the steps one after the other, then Done, then the options; nothing jumps or flashes between the stages. (b) Click Done while it shows: the options at once.
  (c) Click Questing again with nothing changed: "Already set". (d) With no Send list click Sending: the
  Send tab opens, nothing packs. (e) Away from the bank click Questing, then Dungeons & Raids when the order
  is the same: "Already set". Also in this round: a pack no longer stops with "your quest log changed" when its own moves change a quest objective's n/m (packing moves quest items, the game counts the ones in your bags); the stop line now says where the two prints first differed. Test: Pack for Questing with a quest item in the bank, several times in a row: it should go through at once. The pack options hang on a Packing tab now (owner, 2026-12-18): the game's bag-sorting broom on the tab, in the tab's own colours (lit only while it is open), under the five kinds' tabs, where the bank's "Page 1" tab was; it is Home and lit by default. Beside it, from its top down to the bottom, a panel in the mood of the talent window: dark with a bronze edge, "Pack your bags for" on a violet banner that fades downwards, framed along its top and sides, the frame bending out round the Packing tab, a mini talent tree: Questing top left with an arrow down to Dungeons & Raids, Crafting in the middle, Sending in the right column with an arrow down to Selling ("At the bank" over it), each a square picture in the talent node frame with its name under it; the one your bags are packed for is the active talent (yellow frame, gold name), its arrow gold; the nodes use the talent window's own frames (grey frames; the packed-for option yellow when all is in order, green with its move count while something is left; no glitter, no check mark), arrows (check they show on Forever; else a plain rim and a simple arrow), and a small grey number at each picture's corner (green on the packed-for option while it has moves left): the items out of place for that option (yours that belong in the bank plus the bank's that belong with you), also away from the bank (from the bank as you last saw it, so a Selling that waits for parked stacks may read a little low); check the panel's frame meets the Packing tab's own rim (no extra lines round the tab) and the colours are soft, not neon. Open a kind and the box goes: the lists get the whole column; that kind's tab again, or the Packing tab, and Home is back. With one page the bank's page tab is gone. Look at: is the box handsome and in step with the kinds' ribbons above, does the dialog frame sit well between the list's edge and the tab, are the rows a good height, is the broom readable on the tab, does a click on the Packing tab close an open kind, is the page tab gone with one page and back with more (a second bank page or the warband bank). Not made: a lasting mark on the option for "already right" (only the flash
  says it), and a nicer element than two columns: your call, see the board.

## 8. The last review, just before the release (owner, 2026-12-19)
Not before: many functions can still change until then.
- **The widget's texts, a serious review.** Walk through every line the widget can show, in every place
  and use case: in a capital (bank, auction house, mailbox and vendor all here), outside a town, in a small
  village or camp (a vendor but no bank), at each open window (bank, vendor, auction house, mailbox), with
  full and with empty bags, after each kind of pack (Questing, Dungeons & Raids, Crafting, Selling, Sending),
  with auction prices up and down, with and without a scan. For each: is the wording right, the colour by
  urgency (board W1-W2), the amounts, what a click does, whether it should be shown at all.

