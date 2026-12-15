# Bag Buddy

Takes bag management off your hands. Bag Buddy improves the game's own bags (it does not replace them): every item gets a place - **your bags**, **the bank** or **sell** - from your class, level, professions and what you wear. One button on the bags and the bank packs by it, one button at a vendor sells.

Made for **World of Warcraft: Forever**. Where it is going: [docs/vision.md](docs/vision.md) (a rework is under way: pockets will be the way to tell Bag Buddy what you want).

> **Status: work in progress (0.1.x), needs testing in game.**

## What it does

- **Every item has a place.** Food, drink, bandages and potions: the best ones you can use, as many stacks as your loadout says; weaker ones fill in while the best run low; far outdated ones are sold. Drink and mana potions only for mana users, rage potions for warriors and druids, bandages with First Aid. Class reagents and poisons for your class; your gathering tools (mining pick, skinning knife, fishing pole) always, at the front of the bags next to the Hearthstone and the sleeping bag; crafting tools stay in the bank until you craft; gear is sold only when it is clearly not for you (unusable, wrong stats, or far weaker than what you wear with no effect of its own), and anything you could argue about waits top left in your bags for you to check. Materials your professions use go to the bank (once you opened a profession window, only what your recipes still get skill points from). Grey items are sold.
- **The Bag Buddy window** (icon tabs down the right side; the minimap button opens Clean Up, right-clicking it the settings; `/bab` opens the tab you used last):
  - **Clean Up**: what you can throw away, in three short sections: quest items of quests you finished (ticked: sure), quest items of quests that are not in your log, and what you probably don't need (story items, quest items no quest is known for). If that doesn't free as many bag slots as you want (top right, 10 at first), your cheapest things fill the list up to it; *Keep* one and the next takes its place. The buttons say the money: *Delete* what you lose (after a confirmation); with a vendor open, *Sell* what you get, and *Delete* only takes what no vendor buys. *Keep*: the item goes into your Coffers' "Other" pocket: it stays where it is and is never sold or suggested again. Needs the Questie addon for the quest sections to be sure.
  - **Send to**: what you would sell, but another of your characters can use (materials for their recipes, recipes of their profession), says *Send to <name>* in its tooltip and gets a letter mark. At a mailbox a small window lists whom you have things for; *Fill letter* puts their name and items on a letter, you press Send.
  - **Bank Buddy** (when Bag Buddy runs your bags): at the bank, one big window: the bank on the left, your bags in the middle, your pockets on the right (their kinds as tabs on the right edge) with the loadout picker and Pack Bags under them. A gold glow shows what Pack Bags would move between your bags and the bank (the eye beside "Your bags" turns it off). Bottom left: your money after selling, as on your bags (its tooltip splits it).
  - **Rules** (at the bank, in Bank Buddy): lists that tell Bag Buddy where things go, item by item or a whole category. **Carry** takes things out of the bank for the loadouts you tick (its *...* menu adds the gear you are wearing), **Bank** puts them into the bank, **Send** marks them with a letter for one of your characters or a friend (picked when you make the list), **Keep** keeps them from ever being sold or thrown away, **Sell** always sells them. Drop an item on a list (or on its category slot), light the loadouts it is on for. Every kind has an *Other* list that is always there. Without a list Bag Buddy decides by itself. With no kind open, the rules side shows what each kind does and how much it holds. Right-click an item in Clean Up to put it on a list. At the bank, the items on the kind you open get a ring in its colour (the eye turns it off).
  - **Packing** (when Bag Buddy runs your bags): per loadout the free bag space and how many slots of food, drink, potions... you carry; the category order.
  - **Settings**: who runs your bags, marks, tooltip line, the vendor's list, the minimap button, when the auction house is worth it and (hybrid classes) which gear is yours.
- **Three loadouts**, *Questing*, *Dungeons & Raids* and *Crafting*: how much you carry of each group, and (Questing and Dungeons & Raids) how much bag space to keep free, shown as slots of your bags too. *Crafting* keeps no free space and carries only what you craft with (crafting tools, materials of recipes you know that still give skill points, camp materials, recipes); everything else goes to the bank (the Hearthstone always stays with you). Switch between the search box and Pack Bags on the combined bag (separate bags: in the bag menu) or at the bank.
- **Sorting**: what you keep from the top, by group; from the bottom what goes to the bank, what you sell, the junk last. It moves everything in two rounds after merging stacks, so even a messy bag is sorted in a second or two.
- **Marks in the bags**: a yellow "!" on items a quest in your log uses, a "?" once that quest only waits to be handed in, the banker's bag on what goes to the bank, a coin on what to sell to a vendor, a gavel on what to sell at the auction house, and in the bank a backpack on what Pack Bags would take out.
- **Camp recipes** (camp chair, first aid kit ...): their materials, and what you make those from with your own recipes, stay as *Camp materials* (in the bank until you craft; set an amount in the Packing tab to carry some) even when they give no skill points. Open your profession window once; after that Bag Buddy follows it.
- **Quest items you can throw away** (the Clean Up window is sure) get a big red cross and go to the bottom right corner of the bags.
- **Pack Bags**: the Bag Buddy button in the place of the game's cleanup button, on the bags and on the bank (*Sort Bags* while the bank is closed). With the bank open it packs (what belongs in the bank goes in, what your loadout wants comes out, both sorted); else it sorts your bags, with what goes to the bank at the bottom. What you'd sell to a vendor or throw away stays in the bank for *Dungeons & Raids*, and comes along (as far as it fits) for *Questing* and *Crafting*. The picker next to the bank's search box, or a right-click on the button, chooses the mode; *Selling* takes everything to sell out (auction items at the top, vendor items at the bottom) and banks the rest. After a sell run your Hearthstone, and after a sell run or a Crafting pack your camp things and active quest items, are at the top left of the bank.
- **At a vendor**: the game's **Sell All Junk Items** button sells everything Bag Buddy marked with a coin (its tooltip says what you get; bottom left: *You get:*), after showing you the list and what you get (you can turn the list off). Or let Bag Buddy sell it as soon as you talk to a vendor (Settings tab, off at first).
- **At the auction house**: **Scan Prices** (next to your money) reads every auction in a few seconds (next to it: how far it is; keep the auction house open until it is done). Bag Buddy keeps two weeks of prices (the cheap end of what is listed, without the odd 1c auction) and from then on sells at the auction house only what fetches clearly more there than at a vendor (20% more after the auction house's cut, and more by at least 0.1% of your money, 1 silver at the least; choose the share in the Settings tab). In item tooltips the game's "Sell Price:" becomes two lines, **Vendor** and **Auction**: what a vendor pays, and what you'd get at the auction house after its 5% cut (never more than a vendor you have visited sells the item for). Both for the whole stack; hold Shift for one item. The game allows a full scan about every 15 minutes: the button counts down until the next one, and its tooltip says how old the prices are.
- **Reagent bag in the combined bag**: its slots sit under the others, no second window.
- **Where your bags start**: from the top left (Bag Buddy's, the Hearthstone in the corner) or from the bottom right like the game (Settings > Your bags).
- **Your bank and characters**: click the combined bag's icon: settings, then your bank and your other characters' bags and banks, as you last saw them, from anywhere. (With Bag Buddy running your bags this replaces the game's bag menu.)
- **What selling would bring**: one amount at the bottom left of the bags and the bank: the money you would have after selling everything Bag Buddy would sell from your bags and your bank, to the vendor or the auction house as planned (auction prices counted 20% less). Hover it to see how much is where.
- **Two modes**, and only what applies is shown in the Settings tab:
  - *Bag Buddy runs your bags* (the default): marks, advice in tooltips, Pack Bags, sorting, the vendor's Sell button, auction prices.
  - *Sidekick*, next to the game's bags or another bag addon (Bagnon and the like, found by itself): only the Clean Up window on the minimap button and the loot swap. A button in the settings lets Bag Buddy take over.
  - Bag Buddy uses its own auction scan only; an auction addon (Auctionator ...) needs its own scan.
- **Loot swap**: when the loot window has something your bags have no room for, a small window beside it offers a swap: what you loot on the left, what you would throw away for it on the right (your cheapest things: quest items you surely don't need, junk, then what you would sell; never what you keep, nothing rare). The worthwhile swaps are ticked; untick one and the rest follows. *Swap* throws away and loots; *Cancel* leaves it until the next loot window. Works in both modes.
- **Item tooltips** of everything in your bags and bank say what to do with it (*Bag Buddy: Keep in bags*, *Keep in bank*, ...) with the reasons as bullets (can be turned off).

## Commands

| Command | Action |
| --- | --- |
| `/bab`, `/bagbuddy` | open the Bag Buddy window |
| `/bab options` | open the settings |
| `/bab sort [bank]` | sort the bags (or the open bank) |
| `/bab pack` | at the bank: Pack Bags |
| `/bab debug` | save a snapshot of your items for a bug report; `/reload` writes it into the saved variables file |
| `/bab sellrun` | at the bank: a sell run |
| `/bab mode` | switch to the next loadout |
| `/bab why <item>` | what Bag Buddy knows about a quest item |
| `/bab help` | list all commands |

## Install

Needs the [Questie](https://www.curseforge.com/wow/addons/questie) addon for a sure Clean Up list (its quest database); without it the list is shorter and less certain.

Copy this folder into `_forever_/Interface/AddOns/` and name it `BagBuddy`, so that `BagBuddy/BagBuddy.toc` exists. Then `/reload`.

## License

MIT
