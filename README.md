# Bag Buddy

Takes bag management off your hands: your bags know what to carry, what to bank, what to sell and what to throw away, and one click does
it. It looks and feels like the game's own bags. Nothing is sent, auctioned or deleted without your click;
all that is ever sold by itself is grey junk (in Light) or the kinds of items you approved for it.

Made for **World of Warcraft: Forever**. Where it is going: [docs/vision.md](docs/vision.md).

> **Status: work in progress (0.1.x), needs testing in game.**

## As much as you want: three levels

Pick one in Options > AddOns > Bag Buddy; each adds to the one before.

- **Make Room**: your bags stay the game's, or another bag addon's (Bagnon and the like: found by itself). You get the Clean Up window on
  the minimap button and the loot swap.
- **Light**: Bag Buddy runs your bags and bank with two simple lists, what stays in your bags and what goes to the bank. One-click sorting, a small
  to-do list, auction prices. Grey items are sold by themselves when you open a vendor.
- **Full** (the default): packing for questing, dungeons and crafting, selling and sending, vendor or auction by price, detailed lists.

## Your lists decide

What goes where is written on lists you can see and change. What is on none of them is left where it is: there is no hidden rule.

- **Carry**: in your bags for the loadouts you light (Questing, Dungeons & Raids, Crafting, PvP), in the bank for the others.
- **Bank**: into the bank at every visit.
- **Send**: mailed to one of your characters or a friend.
- **Sell**: at a vendor or at auction; what nobody buys is marked to throw away.

A list holds single items and filters: *Healing potions*, *Leather armor*, *First Aid recipes*, and if you like which of them: *my level*,
*above my level*, *not my professions*, *quest done*, ... The narrower one decides: *First Aid recipes* on Bank and *Recipes* on Sell keeps the First
Aid ones and sells the rest. On a Carry list anything that stacks can be a number of stacks: the best you have fill them.

You start with ready-made lists: what is always with you, supplies, quest items, camping, crafting, what you will grow into, what you
outgrew. Change or delete anything on them; Settings > Lists puts them back. All filters and the default lists: [docs/lists.md](docs/lists.md).

## At the bank: Bank Buddy

One window: the bank, your bags beside it, your lists on the right.

- **One click packs**: *Questing*, *Dungeons & Raids* or *Crafting* puts away what belongs in the bank, takes out what you carry for it and sorts
  both. *Selling* and *Sending* take out what you sell or send. The number on an option says how many items are out of place.
- **Full bags or a full bank are no problem**: things swap places, half stacks are put together, and the chat says what had no room and why.
- **Put the mouse on** an option or a list, and its items light up.
- **From anywhere**: Shift-B (or the chest beside your backpack) shows your bank as you last saw it, and your other characters' bags and banks. Nothing
  moves out of it, but you can edit your lists there.

## The to-do list

A small line in the place of your bag slots says what is worth doing here and now; the mouse on it opens the whole list. Empty is good.

In a capital it plans **one town run** for all that waits in your bank to be sold or sent: one click at the bank takes it all out, then the list
is a checklist: auction prices, auction house, vendor, mailbox, bank again. It ticks off what is done, and you can leave a step out.

## Making room

- **Clean Up**: what you can throw away or sell, the surest first: quest items of quests you finished, of quests you are not on, then your cheapest things
  until as many bag slots are free as you want. Deleting asks once, then takes one click for each item: the game allows no more.
- **Loot swap**: your bags are full and the mob has something better. A small window beside the loot shows what you would throw away for it, never
  anything you keep and nothing rare. Each click does one swap.
- **Swap a bag** by dropping the new one on the old one's slot, even when that one is full: its items move over by themselves if they fit.

## Selling and sending

- **At a vendor**: a window beside the vendor's lists what your lists sell. The game's own buttons stay as they are. *Auto-sell* is off at first
  and sells only kinds of items you approved before.
- **At the auction house**: *Scan Prices* reads every auction, then you can walk on while the prices are worked out. Bag Buddy keeps two weeks of them,
  says what to list an item for and whether it pays to wait, and posts one auction for each click. An item goes to the auction house only when that pays
  clearly more than a vendor. It remembers how your own auctions went.
- **At the mailbox**: what is meant for someone is listed by person. *Fill letter* adds the name and the items; you press Send.
- **Trading**: the same for the one you trade with. You accept the trade yourself.
- **For your other characters**: a Send list with *What they can use* sends a character of yours the recipes, the materials and the class items
  you would otherwise sell.

It has its own auction prices only. If you use another auction addon, switch this part off in the settings.

## In your bags

- **Small marks**: a coin (vendor), a gavel (auction), the banker's bag (bank), a letter (send), a trash can (throw away), "!" and "?" for quests in your
  log.
- **Tooltips** say what to do with an item and why, and what a vendor or an auction would bring.
- **Gear**: what a weapon or armor is good for (tank, healer, caster, melee, ranged), and whether it is better or worse than the best you own for
  each role you play, also in the bank. Said only when it is clear; the choice is yours, and there is no score.
- **Sort Bags** beside the search box: what your lists carry first, in their order; what leaves your bags last.
- The reagent bag, your keys and your bag slots are in the same window.

The marks, the tooltips' lines and the bag slots can be switched off in the settings.

## Commands

| Command | Action |
| --- | --- |
| `/bab`, `/bagbuddy` | open the Clean Up window (also: the minimap button) |
| `/bab options` | open the settings (also: right-click the minimap button) |
| `/bab sort [bank]` | sort the bags (or the open bank) |
| `/bab pack` | at the bank: pack for your loadout |
| `/bab sellrun` | at the bank: pack for Selling |
| `/bab mode` | the next loadout |
| `/bab parked` | list what Selling put away for a while, and where it is |
| `/bab why <item>` | what Bag Buddy knows about a quest item |
| `/bab scancheck` | at the auction house: test the price scan without asking the server |
| `/bab debug` | export Bag Buddy's data and calculations for a bug report (then `/reload`) |
| `/bab help` | list all commands |

Keys: B opens your bags, Shift-B your bank. A key you gave something else stays yours; Bank Buddy has its own line in the game's Key Bindings.

## Install

Copy this folder into `_forever_/Interface/AddOns/` and name it `BagBuddy`, so that `BagBuddy/BagBuddy.toc` exists, and start the game again.

[Questie](https://www.curseforge.com/wow/addons/questie) is optional but worth it: with its quest database Clean Up knows for sure which quest items you
no longer need; without it the list is shorter.

## License

MIT
