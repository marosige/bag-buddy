# Bag Buddy UI principles

Every Bag Buddy page follows these. The building blocks are in `UI.lua` (`ns.UI`); a page that
needs something new adds it there instead of drawing its own.

## 1. The game's current UI, nothing of our own

Bag Buddy looks like a window Blizzard shipped with the Dragonflight-era UI: the Professions
window, the Auction House, the Settings panel. Only their templates and atlases are used:
`PortraitFrameTemplate`, `InsetFrameTemplate`, `ScrollFrameTemplate` (the thin modern scroll bar),
the minimal checkbox (`checkbox-minimal`), `WowStyle1DropdownTemplate`, `SearchBoxTemplate`, the
red panel button, the Auction House row highlight (`auctionhouse-ui-row-highlight` / `-select`), the
gold divider of Settings and Professions (`Options_HorizontalDivider`). No hand-drawn stripes,
boxes or frames, no 2004 widgets (`UICheckButtonTemplate`, `UIPanelScrollFrameTemplate`,
`BasicFrameTemplateWithInset`). An atlas the client lacks falls back to something quiet
(`ns.SetAtlas`), never to a bright colour.

## 2. One window, one shape

The Clean Up window is 560 x 600, with no tabs (owner, 0.1.406: Settings is not a tab of it). Every
page has the same three bands, built by `ns.UI.Page`:

| Band | Where | What goes in |
|---|---|---|
| **Toolbar** | right of the portrait, under the title | the page's controls (search, drop slot) or one live line about the page (free slots, how many found) |
| **Body** | one inset panel, the rest of the window | optional column titles, then the scrolling list |
| **Footer** | under the inset | status or a helper field on the left, **one** main action on the right |

A page that only shows things has no footer button. Small windows (the vendor's sell list, the first-run
window) use the same frame, portrait and bands. **The settings** are a page in the game's own options
(Options > AddOns > Bag Buddy, a canvas of its Settings panel, owner, 0.1.406) and have no bands: they are
laid out as the game's own settings lists, the title over a gold divider and one list under it that follows
the width the panel gives it. **One thing scrolls, the whole page** (owner, 2026-12-22): never a list
beneath a part of the page that stands still. One exception: **your bank** copies the
game's own bank window (its background, slots, page tabs and bag slots), so it reads as the bank.

The vendor, mailbox, auction house and trade keep their own controls untouched. Their separate companion
uses `UI.Companion`, aligns beside its host on the side with room, stays on screen and hides with the
host. It fits the available screen space and follows host resizing. At the mailbox, the open-letter
window is part of the occupied area, as is every window the game has laid out (its panel slots,
`GetUIPanel`, again after each `UpdateUIPanelPositions`); without room it steps aside and comes back; request review replaces the recipient view, with Back to return.
Closing a companion stops its work. Controls relevant to that place live there, not again in
global settings.

**One page for all of them** (owner, 2026-12-22; `UI.SidePage`, `SidePage.lua`): vendor, auction house, mailbox and trade are the
same window, 404 wide and as tall as its list (660 at most, the auction house 690), on the bank's stone, so what you learn at one works at the next. A new companion is built from it, never drawn by itself.

| Part | What it is | Vendor | Auction house | Mailbox | Trade |
|---|---|---|---|---|---|
| **Head** | one live line about the place | how many to review, junk, approved before | how old the prices are, a scan's progress | how many items for how many people | whom, and that you accept yourself |
| **Tool** | the place's one extra action, if any | | Scan Prices | Ask for items / Review request | |
| **Gear** | the settings of the place, a menu | no gear: a "Settings" button, a page with auto-sell and the approved items | price rule, time, least profit, tooltip prices | requests | |
| **List** | what goes from here, in sections by what you decide about; a tick = it goes | new kinds / approved before | best price lately / sell now / worth waiting for / no price yet | a section for each person | the partner's items |
| **Card** | the one you look at (its tooltip is on icon and name): prices each and all, why, the scans' chart; Put on a list, Skip | and Sell this | what it would be listed for, deposit, whether to wait | | |
| **Footer** | what the ticks come to; the one main button, always at the same place | Sell N items | none: posted from "Detail", one a click (the game's rule) | Fill letter | Fill trade |

- **Two views** (owner, 2026-12-25; `opts.views`, all four; `line2`: the radios on their own line where the head has a text), on radio buttons: after "Review:", "List" = the list alone, no ticks:
  the row under the mouse shows "never sell" and "skip for now" (those go to a section at the foot, with "take back"), the
  main button takes the rest; a box over the footer holds the item's Wowhead page to copy; "One by one" = one item in a card in a 400 high window, with Never sell..., Skip for now and
  Sell (& approve), its place between two arrows in the footer, no list, no ticks. Below is the page without them.
- A click on a row looks at it, a right-click opens the lists menu, the tick decides. Skip takes the tick off and shows the next one.
  Ticks and skips last for the visit.
- The window and the card keep their height, so nothing moves under the mouse; the main button grows to the left only.
- With nothing to list the window is small (150 px): the head and one line (the vendor's is not shown at all).
- Another view (asking for items) takes the place of the list and the card, with Back at the left of the footer.
- Two companions have another shape but the same bands and rows: the request review (`UI.Page`, 404 wide) and the loot swap
  (pairs in two columns, 480 wide).

**The card and its chart** (owner, 2026-12-27; the "Detail" view of all four): the card's rows are the chart's key. A row and its line
have one colour, a small bar beside the row; the text stays white. The mouse on a row lights its line. The chart has no legend
and no words of its own; one price a scanned day and the average make its scale, a line far outside stands beyond a break ("/////"). A
row with a dot is a price to list for. No item description on the card (its tooltip is on icon and name) and no grey note for what a row, a
dot or a tooltip shows. The auction house's card is shown only when its prices are in.

The lists scroll within the available screen height. A letter and a trade say which items go now and which in the next one;
request permissions identify the sender and purpose and expose every requested material.

## 3. Say it once, briefly

- No paragraphs on a page. The tab's name and at most one line say what the page is for.
- Reasons, sources and the rest go into tooltips. A row has a name and at most two grey lines.
- An empty list says, in one centred line, what would appear there.
- English, sentence case, the game's words ("Store in the bank", "Sell to a vendor").

## 4. Lists look the same everywhere

- **Column titles**: small gold text, a gold divider under them. A list you tick has a "select all"
  checkbox there instead of buttons.
- **Section headers**: gold name, grey count, gold divider (like the Professions recipe list).
- **Item rows**: no stripes; the game's row highlight on hover. Left to right: checkbox (if the list
  is ticked), icon with its quality border and stack count, name in its quality colour with the grey
  lines under it, values right-aligned in a column, the row's one action at the right edge.
- Rows are 40 px (50 px with two grey lines); icons 32 px (36 px in 50 px rows).

## 5. Type and colour

- Three styles: `GameFontNormal` (gold) for titles and labels, `GameFontHighlight` (white) for names
  and values, `GameFontDisableSmall` (grey) for everything secondary. `GameFontNormalLarge` only for
  a page's single big title.
- Colour means something or is not used: item quality; places (bags white, bank blue, vendor gold,
  auction orange, junk grey); green for "better after". No decorative colour codes.

## 6. Spacing

An 8 px grid: 12 px from the frame edge to the inset, 8 px inside it, 8 px between controls. Columns
line up between pages: the icon column, the name column, the value column.

## 7. Controls

- Settings rows are the game's Settings rows: icon and label on the left, the control (checkbox or
  dropdown) in a column on the right, a soft highlight under the whole row on hover.
- Every icon-only button has a tooltip; everything clickable has a hover highlight.
- A change that needs a reload never reloads by itself: "Reload to apply" shows in the settings beside the
  page's title (where the game's lists have Defaults), with what it will start.

# Settings audit

The page, from the top (`Options.lua`): **How much should Bag Buddy do?**, three cards side by side (`ns.LEVELS`: Make Room,
Light, Full), each with what it is and what it adds to the one before, the one that is on glowing with a tick; a line under
them only next to another bag addon. Then **Settings for <level>**, only the rows that level has, in five sections: Your bags
(where they start, free slots, bag slots), Your items (marks, tooltip advice), Your gear (in tooltips, your roles), Lists (best supply, clear or reset), Auction house
(on or off, prices in tooltips), On your screen (to-do list, minimap button, moved windows, Farewell). Then **Developer Options**.
Things that belong together are one row: free slots are one dropdown (Blizzard's look, Bag Buddy's, not shown), the windows
you moved one menu that puts each back by itself. A row's grey line has 60 letters at most.

Keep the level, bag layout, item marks, tooltip advice, widget, minimap button
and reversible game-setting requests global because they affect several views or the whole addon.
The free-slot counter and putting the moved windows back are the owner's explicit exceptions (0.1.368-371).
The slot amounts are per character and are set on the lists, never in Settings. Bank preview and list marks use the bank's eyes;
the bag slots are under the widget on Bag Buddy's bag bar; the bag window and Bank Buddy show them in a
row with the keyring at its end (the bag window's row: Settings > Your bags > "Bag slots", on by
default, owner 0.1.383); there is no bag menu or
header strip (0.1.368). Settings > On your screen > Moved windows puts a moved bag window back. Their saved values are unchanged. Vendor
selling and auction options live only in their companion windows; no duplicate global controls.
Developer Options sit last in Settings (0.1.384; closed at first, its header opens it, 0.1.385): the "Open both windows together" test toggle (they close together too, 0.1.388) and
three button rows (Debug export, Last export, List calculations). The export window is a normal
Page (prompts in copyable text boxes, Reload and Cancel in the footer); List calculations is the one
wider window (940 x 600): a tree inset on the left with Locate and "Compact folders" over it, tabs,
an info inset and a result list on the right.
Live and saved Bank Buddy share the character header. Selecting
another character closes the live bank first; only the remembered view is editable for that character.
With no tab open (0.1.408), the launcher's ribbons, one per kind and level with its tab, lead to compact lists. Each list has a full-width drop area; its choice menu
names the item type and distinguishes known matches, nonmatches and unknown gear facts. Bound long
list names and counts away from controls and expose their full text on hover.
