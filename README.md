# Bag Buddy

Your bags, the way you wanted them. Bag Buddy improves the game's own bags (it does not replace them): lock items to fixed slots so sorting leaves them alone, and free bag space with one click by dropping the least valuable items.

Made for **World of Warcraft: Forever**.

> **Status: early work in progress (0.1.x).** Locking slots works; the sort that respects locks and *Make room* are coming.

## Planned features

- **Locked slots** (works now): click the bag icon of a bag window, choose **Lock slots**, then click the slots you want to keep: a small lock appears. The fields sit in the game's own bag menu, like Trainer Buddy's *Hidden* in the trainer's filters. Locks are saved per character.
- **Sort that respects locks**: the game's own sort when nothing is locked, Bag Buddy's own sort when something is.
- **Make room**: need N free slots? Bag Buddy lists the least valuable items (by vendor price, junk first) and drops them after you confirm. Quest items and locked slots are never touched.

## Commands

| Command | Action |
| --- | --- |
| `/bab`, `/bagbuddy` | open the settings |
| `/bab lock` | lock mode on / off: click a bag slot to lock or unlock it |
| `/bab help` | list all commands |

## Install

Copy this folder into `_forever_/Interface/AddOns/` and name it `BagBuddy`, so that `BagBuddy/BagBuddy.toc` exists. Then `/reload`.

## License

MIT
