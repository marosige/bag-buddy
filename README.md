# Bag Buddy

Your bags, the way you wanted them. Bag Buddy improves the game's own bags (it does not replace them): lock items to fixed slots so sorting leaves them alone, and free bag space with one click by dropping the least valuable items.

Made for **World of Warcraft: Forever**.

> **Status: early work in progress (0.1.0).** Only the skeleton exists so far: the settings page and `/bab`. The features below are planned.

## Planned features

- **Locked slots**: pin your Hearthstone and other favourites to a slot; the sort skips locked slots and keeps those items where you put them. Drawn in the game's own style.
- **Sort that respects locks**: the game's own sort when nothing is locked, Bag Buddy's own sort when something is.
- **Make room**: need N free slots? Bag Buddy lists the least valuable items (by vendor price, junk first) and drops them after you confirm. Quest items and locked slots are never touched.

## Commands

| Command | Action |
| --- | --- |
| `/bab`, `/bagbuddy` | open the settings |
| `/bab help` | list all commands |

## Install

Copy this folder into `_forever_/Interface/AddOns/` and name it `BagBuddy`, so that `BagBuddy/BagBuddy.toc` exists. Then `/reload`.

## License

MIT
