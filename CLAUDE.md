# Bag Buddy - project notes (for Claude sessions)

WoW addon for **WoW Forever** (Blizzard's "Camelot" client: Classic-Era-origin content on the modern Midnight engine, `## Interface: 16001`). Improves the game's own bags; does NOT replace them (the owner also has Bagnon installed: disable it when testing).
Owner writes Hungarian in chat; **everything in the addon (UI, chat output, code comments, README) is English.**

## Conventions (same as the sibling addons)
- Siblings: `marosige/trainer-buddy` (the finished reference), `marosige/macro-buddy` (most active; read its `CLAUDE.md`), `marosige/TankBuddy`. Slash: `/bab`, `/bagbuddy`. Chat prefix `|cff66ccffBag Buddy|r: `.
- Repo root IS the addon folder (the owner `git pull`s into `Interface/AddOns/BagBuddy`). Push straight to `main`. Versions are 0.x.y: bump y in the TOC `## Version:` with every commit and start the commit message with it (`0.1.1: ...`); the owner decides when x goes up.
- `make-zip.sh` builds the CurseForge zip into `dist/` (ignored). New game files go into its `FILES` list. Don't hand the owner zips - he pulls.
- **It must look like Blizzard made it.** The game's own art (atlases; look in Gethe/wow-ui-source, branch `forever`), Blizzard's own settings list (`Settings.RegisterVerticalLayoutCategory`, see `Options.lua`). Few settings, no needless tooltips. Every atlas goes through a helper that falls back to a plain colour when the client lacks it.
- License MIT. No legacy code / migrations: the addon is not released.
- No game access here: the owner tests in game. Add a lupa smoke test (`tools/smoke-test.py`, mock of the WoW API) like Macro Buddy has once there is logic worth testing.

## Planned features (owner's wishes)
1. **Lock slots** so the sort leaves them alone: pin Hearthstone etc. to a fixed slot (what Bagnon does, but on the Blizzard bags). DONE in 0.1.1: `Locks.lua` (lock mode = click catchers over the item buttons, marks, `BagBuddyDB.pins[Name-Realm]["bag:slot"] = itemID or 0`) and `BagMenu.lua` (fields added to the game's bag menu with `Menu.ModifyMenu("MENU_CONTAINER_FRAME")`, like Trainer Buddy's `MENU_TRAINER_FILTER`). **Owner's rule: new fields go into the game's own menus / settings, not into windows of ours.** Forever's bag code = `Blizzard_UIPanels_Game/Mainline/ContainerFrame.lua` + `Camelot/ContainerFrame.lua` (wow-ui-source, branch `forever`); we hook each frame's `UpdateItems` (instances: `ContainerFrameCombinedBags`, `ContainerFrame1..13`), never replace methods (taint).
2. **Sort that respects locks.** DONE in 0.1.6 (`Sort.lua`, pure planner `ns.PlanSort` + runner; `C_Container.SortBags` is wrapped: locks -> ours, else the game's; `BagItemAutoSortButton` calls it; `python3 tools/smoke-test.py [seed]` runs the real Lua against a mock bag API). Design notes (original plan): Blizzard's `C_Container.SortBags` cannot skip a slot, so: no locks -> call the game's sort; locks -> own sort via `C_Container.PickupContainerItem` swaps. Compute the target layout first and do the minimum number of swaps; run independent swaps in the same frame (a locked item only blocks its own slots); merge stacks first. Print the measured time at the end while developing (expected 2-6 s for a messy 100-slot bag).
3. **Make room**: "I need N free slots" -> list the least valuable items by `sellPrice * count` (junk / grey first, then lowest value), show a preview, drop after confirmation. First version: mark for / sell at the vendor instead of deleting (no irreversible loss). Never touch quest items, locked slots, or items on a protected list. Vendor price is not the real value (recipes, reagents may be 0): the preview and protected list are the safety net.

## Forever / Midnight API notes
- `_G.GetSpellInfo`, `GetActionText`, `MAX_*_MACROS` are missing in this engine; assume other old globals may be too: prefer `C_Container`, `C_Item`, `C_Spell` namespaces and verify in game.
- Forever detection: `WOW_PROJECT_CAMELOT ~= nil and WOW_PROJECT_ID == WOW_PROJECT_CAMELOT`.
- The combined bag frame is `ContainerFrameCombinedBags` (verify in game; Forever may differ). Item buttons come from the container frames: hook their update, don't replace them.
- Moving items needs a round trip to the server per move: wait for `ITEM_LOCK_CHANGED` / `BAG_UPDATE_DELAYED` before assuming a slot changed. Not allowed in combat-restricted situations: check `InCombatLockdown` where in doubt.

## Sorter - open questions (verify in game)
- Does `PickupContainerItem(a); PickupContainerItem(b); (CursorHasItem -> PickupContainerItem(a))` work in one frame? (the mock assumes the cursor updates at once; BankStack does the same). If not, split the three calls over frames.
- Passes wait for `BAG_UPDATE_DELAYED` and no locked slot; the chat line prints moves and seconds: if it is slow, try a cursor chain along a whole cycle in one frame (one pickup, many put-downs) instead of one swap per pass.
- Replacing `C_Container.SortBags` is a taint risk only for the cleanup button's own call; if the game complains, hook the button's OnClick instead.
- Sort order is simple (junk last, class, subclass, quality, name); armor / weapons are not ordered by slot or item level yet.

## Review unneeded items (step 0 of Make room, 0.1.8)
`Cleanup.lua`: `ns.JudgeItem` (pure, tested in the smoke test) + `ns.FindUnneeded` + a review window (PortraitFrameTemplate / ButtonFrameTemplate fallbacks, plain rows in a UIPanelScrollFrame) + deletion one item per 0.25 s (`PickupContainerItem` + `DeleteCursorItem`, only if the slot still holds the same itemID) after a `StaticPopup` confirmation. Facts: the game's `GetContainerItemQuestInfo` (isQuestItem / questID / isActive) and, when installed, Questie's item DB (`QuestieLoader:ImportModule("QuestieDB").QueryItemSingle(id, "startQuest" | "relatedQuests")`) + `C_QuestLog.IsQuestFlaggedCompleted`. Confidence high / medium / low, only high pre-ticked. Not verified in game: window look, Questie keys on Forever's DB, `DeleteCursorItem` on quest items. Ideas: more categories (low-level gear vs Pawn, unused recipes, Make room by vendor value).

## Review window redesign (0.1.21)
PortraitFrameTemplate with the addon icon in the portrait ring; rows = icon, item name, quest + (Lvl a - b) from Questie `requiredLevel`/`requiredMaxLevel`, zone, status marker (done / not in log). No confidence labels in the UI (only the pre-ticking uses it); uncertain rows (confidence not high) get a "double-check on Wowhead" line, unknown data is left out. Hovering a row fills a read-only EditBox with the Wowhead ITEM URL (always the item: its comments say whether it can be thrown away) and focuses it for Ctrl+C (focus released when the mouse leaves rows/box). `Minimap.lua`: minimap button (left = review, right = settings, drag), setting `showMinimapButton`. Not verified in game: portrait/icon look, Questie level keys, the settings-page button (`CreateSettingsButtonInitializer`).
