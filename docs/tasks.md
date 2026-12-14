# Task package (owner, 2026-12-14) - working list

Each step: smoke test, bump `## Version:` in the TOC, commit (`0.1.x: ...`), push to main. Tick it here.
No compatibility / migration code (not released, the owner is the only user). UI text is English.
When all are ticked, delete this file and the auto-continue cron job.

- [ ] 1. Remove the game-sort logic: the "Blizzard" preset, the wrapping of the game's sort functions, the
      Sort order settings subpage. First write it down in `docs/blizzard-sort.md` (the logic, and the order
      observed in the Forever client, dated, from `tools/fixtures/blizzard-order.txt`). Keep the in-group
      ordering Bag Buddy itself needs.
- [ ] 2. Marks: own delete icon (big, readable, clearly "delete"; replaces the small red X); active quest
      items get a yellow "?" (the game puts "!" on "This item begins a quest"); items that will go to the
      bank get a bank / money bag mark (like the minimap's Banker tracking icon).
- [ ] 3. Pack Bags: one button with the Bag Buddy icon replaces the game's cleanup button on the bags and
      on the bank. Bank open: full pack of bags and bank; closed: sorts the bags (bank items at the
      bottom). In Selling mode the button still says / is "Pack Bags" (no "Sell Run" label). Sell and
      Crafting runs put Hearthstone, camp(fire) things, active quest items etc. into the bank, top left.
      (Keep: auction items at the top, vendor items at the bottom.)
- [ ] 4. Vendor: the Sell button opens a confirmation window listing everything that will be sold (item
      tooltips, the money you get). Option to turn that window off (on by default).
- [ ] 5. Money at the bottom left of the bags and the bank (the game shows yours bottom right): "what you
      would have", always two values: bags only, and bags + (remembered) bank. Vendor prices 100%,
      auction prices -20% for safety.
- [ ] 6. Items tab: a table, item on the left, one column per loadout (Questing, Dungeons & Raids,
      Crafting); no loadout switcher at the top. Each cell shows with an icon (hover tooltip) whether it
      is automatic and what it does, or manual and what it is set to. So choices are per loadout. Group
      order can be changed here too (replaces the sort-order settings). All settings live in the Bag Buddy
      window; no Blizzard settings page; drop stale settings.
- [ ] 7. Windows: forever-style icon side tabs (like the professions / spellbook tabs) instead of the text
      tabs at the bottom. A "Bank" view on the bags that shows the remembered bank.
- [ ] 8. Another bag addon installed (e.g. Bagnon): on first load ask which to use: full Bag Buddy (disable
      the other one, reload) or the other addon + only Bag Buddy's Quest Items / throw-away list (Make
      Room) window. The Items tab only shows in full mode, where Bag Buddy is the only bag addon.
- [ ] 9. README / design.md / CLAUDE.md up to date.

Owner was only wondering (do not act, tell him a recommendation at the end): whether locked bag slots
are still needed now that Pack Bags arranges everything.

## Notes for whoever continues (step 1 not started in code)
- Sort.lua: `CLASS_ORDER` is dead once "blizzard" is gone (ApplyPlaces overwrites classRank); `Less` stays.
  The `C_Container.SortBags` wrapping at the bottom goes with step 3 (our button replaces the broom).
- tools/smoke-test.py to adjust: the locked-slot sort uses `SetSortPreset("blizzard")`; the fixture test
  "same order as the game's sort"; "custom order" and "sort order page" tests.
