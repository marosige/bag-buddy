# Wowhead re-check (WoW Forever)

Data in the addon that comes from Wowhead's **Forever** database and that a patch can change. The owner asks for a
re-check now and then; this file says what to read, how, and what to do with it. Last full check: **2026-12-20**.

Forever is its own game version: always read **`https://www.wowhead.com/forever/...`** (the item tooltip endpoint is
`https://nether.wowhead.com/tooltip/<item|spell>/<id>?dataEnv=16`). The `/classic/` pages are a different list (Classic Era):
use them only as a cross-check, never as the data. Other files of `docs/` and the code say "Wowhead dataEnv=16": that is this.

## 1. Material skill ranges (`MaterialSkills.lua`)

`ns.MATERIAL_SKILLS[itemID] = { [skill line] = { from, to } }`: for each crafting material, in which recipes of which
profession it is a reagent, from the lowest skill such a recipe is learned at to the highest skill at which it still gives a
skill point (the recipe's grey number). `ns.MaterialFit` (Rules.lua) uses it: a profession of yours whose skill is under `to`
makes the material "mine" (also when the recipe is taught by an item or a drop and is not in your profession window yet);
when every profession of yours that uses it is at `to` or above, "No skill points from it any more.". The date is in
`ns.MATERIAL_SKILLS_DATE`.

Skill lines: 164 Blacksmithing, 165 Leatherworking, 171 Alchemy, 185 Cooking, 186 Mining (smelting), 197 Tailoring,
202 Engineering, 129 First Aid, 333 Enchanting.

### How to read it again
1. Open `https://www.wowhead.com/forever/item=3372` (any Forever page) in the built-in browser. Plain scripts get a 403: the
   browser's own session is needed.
2. For each of these pages fetch the page text from the browser and read the `var listviewspells = [...]` array in it
   (the keys `quality:` / `popularity:` have no quotes: quote them before `JSON.parse`):
   `/forever/spells/professions/alchemy`, `.../blacksmithing`, `.../enchanting`, `.../engineering`, `.../leatherworking`,
   `.../tailoring`, `.../mining`, `/forever/spells/secondary-skills/cooking`, `.../first-aid`.
3. A row with `reagents` and `colors` is a recipe: `skill[0]` = skill line, `learnedat` = from, `colors[3]` = the grey number
   (to), `reagents` = `[[itemID, count], ...]`. For every reagent keep, per skill line, the lowest `learnedat` and the highest
   `colors[3]`. Count each recipe once (it can be on two pages).
4. Compare with `MaterialSkills.lua` (list the items whose entries differ, items that are new, items that are gone) and write
   the new table with the same layout and the new date. Read the diff before you commit it: a patch (a new phase, a new
   recipe) changes a few lines, not hundreds; if hundreds changed, the page layout probably did, not the game.
5. Spot-check a few items against their own page (Forever item page, "Reagent for" tab): Leaded Vial 3372, Linen Cloth 2589,
   Heavy Leather 4234, Thorium Bar 12359.
6. Run `python3 tools/smoke-test.py`, commit as `chore(data): ...` with the date.

Not in the data: recipes the Forever database does not carry (a recipe that exists in Classic Era but not in Forever is
simply not on its list; the old healing potion recipes are an example), and what a vendor or the auction house sells.

## 2. Verified Forever item ids (`Rules.lua`)

`KIND`, `CLASS_ITEMS`, `ns.WAYLAID`, camping and tool ids, quest-related ids and the other id lists in `Rules.lua` carry their
Forever check in comments. After a patch:
- run the tooltip endpoint over each id list (`https://nether.wowhead.com/tooltip/item/<id>?dataEnv=16`): a 404 means the id
  is not in Forever (any more);
- for the id ranges that grow with a phase (the Waylaid Crates 248549 / 248682-248713 / 248765-248779, camp objects
  279936-279993) read the next ids too;
- Library books, supply crates and the other tooltip phrases ("A fine addition to any library...", "Fill the crate with") are
  read from the item tooltip: check one item of each kind.

## 3. What to say afterwards
Say what changed (items, ranges, ids), what was only re-confirmed, and what could not be read (a page that did not load).
Do not claim the game agrees: the data is Wowhead's, and the game is the owner's to test.
