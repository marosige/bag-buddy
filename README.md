# Bag Buddy

Your bags, the way you wanted them. Bag Buddy improves the game's own bags (it does not replace them): lock items to fixed slots so sorting leaves them alone, and free bag space with one click by dropping the least valuable items.

Made for **World of Warcraft: Forever**.

> **Status: early work in progress (0.1.x).** Locking slots and the sort around them work; *Make room* is coming.

## Planned features

- **Locked slots** (works now): click the bag icon of a bag window, choose **Lock slots**, then click the slots you want to keep: a small lock appears. The fields sit in the game's own bag menu, like Trainer Buddy's *Hidden* in the trainer's filters. Locks are saved per character.
- **Sort that respects locks** (works now): the game's cleanup button sorts as usual when nothing is locked; with locked slots Bag Buddy sorts the rest itself (merges stacks, junk last) and never touches a locked slot. Bags you set to *Ignore this bag > Cleanup* are skipped too, and a bag you assigned an item type to (Equipment, Consumables, Profession Goods, Junk, Quest Items, Reagents) gets those items first. It prints how long it took.
- **Review unneeded items** (works now, bag menu > *Review unneeded items...* or `/bab clean`): lists quest items you no longer need, with the reason (e.g. *Done: <quest name>*), and deletes the ones you tick after a confirmation. With the Questie addon it knows which quests an item belongs to; without it, it only lists quest items no quest in your log uses. Nothing is deleted on its own.
- **Make room**: need N free slots? Bag Buddy lists the least valuable items (by vendor price, junk first) and drops them after you confirm. Quest items and locked slots are never touched.

## Commands

| Command | Action |
| --- | --- |
| `/bab`, `/bagbuddy` | open the settings |
| `/bab lock` | lock mode on / off: click a bag slot to lock or unlock it |
| `/bab clean` | review and delete items you most likely don't need any more |
| `/bab sort` | sort the bags around your locked slots |
| `/bab help` | list all commands |

## Install

Copy this folder into `_forever_/Interface/AddOns/` and name it `BagBuddy`, so that `BagBuddy/BagBuddy.toc` exists. Then `/reload`.

## License

MIT
