# Bag Buddy

Your bags, the way you wanted them. Bag Buddy improves the game's own bags (it does not replace them): lock items to fixed slots so sorting leaves them alone, and free bag space with one click by dropping the least valuable items.

Made for **World of Warcraft: Forever**.

> **Status: early work in progress (0.1.x).** Locking slots and the sort around them work; *Make room* is coming.

## Planned features

- **Locked slots** (works now): click the bag icon of a bag window, choose **Lock slots**, then click the slots you want to keep: a small lock appears. The fields sit in the game's own bag menu, like Trainer Buddy's *Hidden* in the trainer's filters. Locks are saved per character.
- **Junk coin**: grey items a vendor buys get a gold coin in their corner, all the time (can be turned off in the settings).
- **Mine / not mine, loadouts, packing** ([docs/loadouts.md](docs/loadouts.md), new, needs testing in game): in *Bag Buddy order* what you use lies from the top, what is not yours from the bottom. Two loadouts (*Questing*, *Raid night*) say how much of each you carry. The bank's **Pack** button drops off the rest, tops up, sorts, or sets up a sell run.
- **Sort order** (*Settings > AddOns > Bag Buddy > Sort order*), three presets: *Blizzard order*; *Bag Buddy order* (Hearthstone, camping gear, then food, drink, bandages and potions of the strongest you can use, quest items, gear, the rest; what is not yours goes down by the junk); *Custom order*, your own order of the groups. Junk always goes to the very end.
- **Sort that respects locks** (works now): the game's cleanup button sorts as usual when nothing is locked and the order is Blizzard's; with locked slots Bag Buddy sorts the rest itself (merges stacks, junk last, in Blizzard's order or yours) and never touches a locked slot. Bags you set to *Ignore this bag > Cleanup* are skipped too, and a bag you assigned an item type to (Equipment, Consumables, Profession Goods, Junk, Quest Items, Reagents) gets those items first. It prints how long it took.
- **Review unneeded items** (works now, bag menu > *Review unneeded items...* or `/bab clean`): lists quest items you no longer need, with the reason (*Done: <quest name>*, or *Leftover quest item* for what an abandoned quest left behind) and the vendor value, and deletes the ones you tick after a confirmation. It never lists an item a quest in your log names or needs (with the Questie addon it also knows the tools and objective items of every quest in your log). Each row shows the quest with its levels, its zone and whether it is done; hover a row and press Ctrl+C (Cmd+C) to copy its Wowhead link. The window also opens from the **minimap button** (works with any bag addon). Nothing is deleted on its own.
- **Bag button**: next to the game's cleanup (sort) button on the bag window sits a Bag Buddy button that opens the review. The two windows (*Quest items* and *Make room*) are joined by tabs.
- **Bank** (works now, needs testing in game): the bank window gets a **Deposit** button that stores your crafting materials (cloth, leather, ore, herbs, enchanting ... pick the categories in the settings or with a right-click on the button). *Pick mode* (right-click the button, or `/bab pick`) lets you click items in your bags to put them on an *always* or *never* deposit list. Locked slots work in the bank too, and sorting the bank (the game's cleanup button, or right-click > *Sort this bank*) leaves them alone.
- **Make room** (works now, bag menu > *Make room...*, the minimap button or `/bab room`): a list of what to drop first when the bags are full and there is no vendor. Order: junk, outdated consumables, gear you can't use (red in its tooltip), gear that is not an item-level upgrade over what you wear, then the least valuable per bag slot (a stack counts as one slot: one 5c item goes before 20 items worth 3c each). Gear that could be an upgrade comes last. Nothing is ticked; with a vendor window open the button sells the ticked items instead of deleting them. The window shows your free slots now and after, and what the ticked items would fetch at a vendor. Quest items, keys, bags, reagents, ammo, epics, the Hearthstone, locked slots and items you told *Keep* are never listed.

## Commands

| Command | Action |
| --- | --- |
| `/bab`, `/bagbuddy` | open the settings |
| `/bab lock` | lock mode on / off: click a bag slot to lock or unlock it |
| `/bab bank` | bank open: store your crafting materials |
| `/bab pick` | pick mode for the bank's always / never lists |
| `/bab room` | what to drop first when the bags are full |
| `/bab clean` | review and delete items you most likely don't need any more |
| `/bab sort` | sort the bags around your locked slots |
| `/bab help` | list all commands |

## Install

Copy this folder into `_forever_/Interface/AddOns/` and name it `BagBuddy`, so that `BagBuddy/BagBuddy.toc` exists. Then `/reload`.

## License

MIT
