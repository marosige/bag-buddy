# Bag Buddy

Takes bag management off your hands. Bag Buddy improves the game's own bags (it does not replace them): every item gets a place - **your bags**, **the bank** or **sell** - from your class, level, professions and what you wear. One button on the bags and the bank packs by it, one button at a vendor sells. You can change any decision, for one item or a whole group, per loadout.

Made for **World of Warcraft: Forever**. Design notes: [docs/design.md](docs/design.md).

> **Status: work in progress (0.1.x), needs testing in game.**

## What it does

- **Every item has a place.** Food, drink, bandages and potions: the best ones you can use, as many stacks as your loadout says; weaker ones fill in while the best run low; far outdated ones are sold. Drink and mana potions only for mana users, rage potions for warriors and druids, bandages with First Aid. Class reagents and poisons for your class; your gathering tools (mining pick, skinning knife, fishing pole) always, at the front of the bags next to the Hearthstone and the sleeping bag; crafting tools stay in the bank until you craft; gear is sold only when it is clearly not for you (unusable, wrong stats, or far weaker than what you wear with no effect of its own), and anything you could argue about waits top left in your bags for you to check. Materials your professions use go to the bank (once you opened a profession window, only what your recipes still get skill points from). Grey items are sold.
- **The Bag Buddy window** (icon tabs down the right side; the minimap button opens *Rules*, right-clicking it the settings; `/bab` opens the tab you used last):
  - **Rules**: what Bag Buddy does with each group of items, one loadout at a time, in one sentence each (e.g. "The best 2 stacks in your bags, the rest in the bank"). Don't like a rule? Pick another on the right: keep in bags, store in the bank, sell to a vendor or at the auction house, or leave where it is, for every loadout or only this one; where there is an amount, how many stacks you carry. Click a group to see your items in it (bags and bank, as you last saw it); click an item to give it a place of its own, which beats the rule. Right-click a group to move it up or down (your bags follow). The first line is the bag space Pack Bags keeps empty. *Reset to automatic* puts every group back.
  - **Exceptions**: drop an item from your bags on the slot and choose where it goes, in every loadout. The list shows all your exceptions with a cell per loadout, to set them apart (in the bank for raids, in your bags while questing); a cell's tooltip says what Bag Buddy would do on its own, the cross puts an item back to automatic. *Keep* in Make Room and in the quest list makes an exception too: the item is not suggested again (a bank item stays in the bank).
  - **Make Room**: bags full and no vendor near? What to drop first: junk, then what you would sell, then what belongs in the bank. Nothing is ticked; with a vendor open it sells instead of deleting.
  - **Quest Items to Throw Away**: quest items you no longer need (better with the Questie addon).
  - **Settings**: marks, tooltip line, locks, the vendor's list, the minimap button, when the auction house is worth it and (hybrid classes) which gear is yours.
- **Three loadouts**, *Questing*, *Dungeons & Raids* and *Crafting*: how much you carry of each group, and (Questing and Dungeons & Raids) how much bag space to keep free, shown as slots of your bags too. *Crafting* keeps no free space and carries only what you craft with (crafting tools, materials of recipes you know that still give skill points, camp materials, recipes); everything else goes to the bank (the Hearthstone always stays with you). Switch between the search box and Pack Bags on the combined bag (separate bags: in the bag menu) or at the bank.
- **Sorting**: what you keep from the top, by group; from the bottom what goes to the bank, what you sell, the junk last. It moves everything in two rounds after merging stacks, so even a messy bag is sorted in a second or two.
- **Marks in the bags**: a yellow "!" on items a quest in your log uses, a "?" once that quest only waits to be handed in, the banker's bag on what goes to the bank, a coin on what to sell to a vendor, the auctioneer's coins on what to sell at the auction house, an anvil on craft materials you keep.
- **Camp recipes** (camp chair, first aid kit ...): their materials, and what you make those from with your own recipes, stay as *Camp materials* (in the bank until you craft; set an amount in the Rules tab to carry some) even when they give no skill points. Open your profession window once; after that Bag Buddy follows it.
- **Quest items you can throw away** (the Quest Items to Throw Away tab is sure) get a big red cross and go to the bottom right corner of the bags.
- **Plain bags with locked slots** (Settings, below Full): lock slots on the game's own bags; where something is locked the cleanup button sorts like the game does, around it, otherwise it is the game's own sort.
- **Locked slots**: bag menu > *Lock slots*, then click a slot. Nothing ever moves a locked slot.
- **Pack Bags**: the Bag Buddy button in the place of the game's cleanup button, on the bags and on the bank (*Sort Bags* while the bank is closed). With the bank open it packs (what belongs in the bank goes in, what your loadout wants comes out, both sorted); else it sorts your bags, with what goes to the bank at the bottom. What you'd sell to a vendor or throw away stays in the bank for *Dungeons & Raids*, and comes along (as far as it fits) for *Questing* and *Crafting*. The picker left of the bank's search box chooses the mode; *Selling* takes everything to sell out (auction items at the top, vendor items at the bottom) and banks the rest. After a sell run your Hearthstone, and after a sell run or a Crafting pack your camp things and active quest items, are at the top left of the bank.
- **At a vendor**: **Sell** (next to the vendor's filter) sells everything marked with a coin, after showing you the list and what you get (you can turn the list off). Or let Bag Buddy sell it as soon as you talk to a vendor (Settings tab, off at first).
- **At the auction house**: **Scan Prices** (next to your money) reads every auction in a few seconds (next to it: how far it is; keep the auction house open until it is done). Bag Buddy keeps two weeks of prices (the cheap end of what is listed, without the odd 1c auction) and from then on sells at the auction house only what fetches clearly more there than at a vendor (20% more after the auction house's cut, and more by at least 0.1% of your money, 1 silver at the least; choose the share in the Settings tab). In item tooltips the game's "Sell Price:" becomes two lines, **Vendor** and **Auction**: what a vendor pays, and what you'd get at the auction house after its 5% cut (never more than a vendor you have visited sells the item for). Both for the whole stack; hold Shift for one item. The game allows a full scan about every 15 minutes: the button counts down until the next one, and its tooltip says how old the prices are.
- **Reagent bag in the combined bag**: its slots sit under the others, no second window.
- **Your bank and characters**: click the combined bag's icon: settings, lock slots, then your bank and your other characters' bags and banks, as you last saw them, from anywhere. (With Bag Buddy running your bags this replaces the game's bag menu.)
- **What selling would bring**: one amount at the bottom left of the bags and the bank: everything Bag Buddy would sell from your bags and your bank, to the vendor or the auction house as planned (auction prices counted 20% less).
- **Your bank, anywhere**: the banker button left of the combined bag's search box (separate bags: in the bag menu) opens the bank window as you last saw it: every item in its slot, the pages, the bank's bags. Look only.
- **Three ways to use it**, and only what applies is shown in the Settings tab:
  - *Bag Buddy runs your bags* (the default): rules, marks, advice in tooltips, Pack Bags, sorting, the vendor's Sell button, the Rules tab.
  - *The game's bags with extras*: slot locks the game's sort button skips, your remembered bank, auction prices. No advice, no marks: without rules there is nothing to advise.
  - *Next to Bagnon* (or another bag addon), found by itself: Bag Buddy leaves the bags alone; a button in the settings lets it take over.
  - Always: the clean-up lists on the minimap button (quest items to throw away, make room). Auction prices in tooltips unless Auctionator or TradeSkillMaster is there: then their prices are used, nothing is scanned twice.
- **Item tooltips** of everything in your bags and bank say what to do with it (*Bag Buddy: Keep in bags*, *Keep in bank*, ...) with the reasons as bullets (can be turned off).

## Commands

| Command | Action |
| --- | --- |
| `/bab`, `/bagbuddy` | open the Bag Buddy window |
| `/bab options` | open the settings |
| `/bab lock` | lock mode: click a bag slot to lock or unlock it |
| `/bab sort [bank]` | sort the bags (or the open bank) |
| `/bab pack` | at the bank: Pack Bags |
| `/bab debug` | save a snapshot of your items for a bug report; `/reload` writes it into the saved variables file |
| `/bab sellrun` | at the bank: a sell run |
| `/bab mode` | switch to the next loadout |
| `/bab why <item>` | what Bag Buddy knows about a quest item |
| `/bab help` | list all commands |

## Install

Copy this folder into `_forever_/Interface/AddOns/` and name it `BagBuddy`, so that `BagBuddy/BagBuddy.toc` exists. Then `/reload`.

## License

MIT
