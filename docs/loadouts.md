# Mine / not mine, loadouts and packing at the bank

The owner's idea (December 2026) and how the first version does it.

## The idea

The bags and the bank are two lists growing towards each other:

- **from the top left**: what is *mine*, what I really use;
- **from the bottom right**: what is *not mine*: surplus, things for other classes, loot to sell.

An item that is useless for questing can still be worth carrying to a raid, so what counts as
"mine" depends on the **loadout**. At the bank one button should do the packing.

## What is mine

Your own rule for an item (*item rules*: click items to cycle mine / not mine / automatic) always
wins. Without a rule:

| Item | Mine | Not mine |
|---|---|---|
| Hearthstone, keys, bags, class reagents, ammo, tools, pets, mounts | always | |
| Health potions and healthstones | strongest you can use, up to the loadout's number of stacks | the surplus, too high level |
| Mana / rage / energy potions | the same, if your class uses that power | other classes' |
| Food, drink, bandages | the same (drink only with mana) | the surplus |
| Elixirs, flasks, scrolls, weapon stones, other potions | up to the loadout's number (0 while questing) | the rest |
| Camping gear | campfire, sleeping bag, flint, wood; other camp objects up to the loadout's number | extra chairs and so on |
| Gear | you can use it, your armor type, stats fit your role, not much weaker than what you wear | the rest |
| Trade goods, gems | reagents of your recipes that still give skill | the rest |
| Recipes | you can learn them | the rest |
| Quest items and everything Bag Buddy does not recognise | always | |
| Grey items | | always |

While a number of stacks is not filled, weaker ones count too: 3 strong potions and 20 weaker ones
are both yours, because the 3 run out.

**Professions:** Bag Buddy learns what your recipes need when you open a profession window. Until
then every material counts as yours, so nothing gets sold by mistake.

## Loadouts

Two, switched in the bag menu, the bank menu, the settings or with `/bab mode`:

- **Questing** (default): 1 stack each of health, mana, food, drink, bandages; no elixirs or scrolls;
  2 of each camp object; keep 25% of the bags free.
- **Raid night**: 4 stacks of potions, 2 of food and drink, 2 of each elixir / flask / scroll / other
  potion; 1 of each camp object; keep 10% free.

Every number is a slider: *Settings > AddOns > Bag Buddy > Loadouts*.

## At the bank

The **Pack** button (left click = pack; right click = menu):

- **Pack my bags**: drop off what is not mine, top up from the bank to the loadout, sort bags and bank.
- **Drop off**: only move what is not mine into the bank.
- **Top up**: only fetch what the loadout is missing (keeps the free share free).
- **Sell run**: put everything you keep into the bank and fill the bags with what is not yours and
  can be sold. Auction house items lie from the top, vendor items from the bottom. After selling,
  **Pack my bags** gives you your bags back.

Nothing is sold or deleted by these buttons; items are only moved. Locked slots stay as they are.
A sell run never touches trade goods before your professions were learned.

## Order in the bags (Bag Buddy order)

Top: Hearthstone, camping gear, food, drink, bandages, health potions, mana / rage / energy potions,
quest items, weapons, armor, the rest. Bottom (from the end, backwards): grey junk last, before it
what is not yours and goes to a vendor, before that what is not yours and could be auctioned.

## Later ideas

- Bag Buddy sells at the vendor / prepares auctions itself.
- Own loadouts with names; per-profession or per-dungeon loadouts.
- Rules for whole groups ("all cloth is not mine").
- Spec-aware gear (Pawn weights) instead of the simple role setting.
