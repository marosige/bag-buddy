# The game's own bag sort (kept for reference)

Recorded December 2026 on the WoW Forever client. Bag Buddy used to offer it as a "Blizzard" preset and
imitated it around locked slots; that code was removed in 0.1.84 (it no longer fits the way Bag Buddy
works). Since 0.1.96 the class order is back in `Sort.lua`, for the plain bags with locked slots only.

## The logic (learned from what the game's sort did with real bags)

1. The Hearthstone first.
2. By item class, in this order: consumables (0), weapons (2), armor (4), gems (3), trade goods (7),
   ammo (6), quivers (11), recipes (9), bags (1), reagents (5), quest items (12), keys (13), misc (15).
3. Gear: by worn slot (head ... ranged; two-handers before one-handers), item level (high first), quality.
4. Everything else: subclass (high first), rare and better first, item level (high first).
5. Ties: higher item id first, then the bigger stack.
6. Grey items at the very end of the bags, backwards from the last slot.
7. The reagent bag takes crafting reagents only; a bag with "Assign to" gets those items first.

Corrected in 0.1.148 (the game's sort and ours compared on the same 74 items): consumables go by
vendor price, not item level (that was the "two level 1 scrolls" difference); in class 15 the low
subclass comes first; a fishing pole comes after the other weapons. Still unexplained: Heavy Leather
(4234, 1s 50c) before Raptor Hide (4461, 2s 8c), both item level 30 (we go by item id, high first).

## Observed order (bag|slot|itemID|class|subclass|equipLoc|quality|ilvl|reqLevel|count|sellPrice|reagent|name)

```
0|1|6948|15|0|INVTYPE_NON_EQUIP_IGNORE|1|1|0|1|0|false|Hearthstone|
0|2|264087|0|8|INVTYPE_NON_EQUIP_IGNORE|3|1|20|1|1|false|Craftsman's Writ: Fire Goggles|
0|3|279981|0|8|INVTYPE_NON_EQUIP_IGNORE|1|4|0|1|0|false|Basic Campfire Kit|
0|4|279979|0|8|INVTYPE_NON_EQUIP_IGNORE|1|4|0|1|0|false|Camp Chair|
0|5|14542|0|8|INVTYPE_NON_EQUIP_IGNORE|1|1|0|1|0|false|Kravel's Crate|
0|6|3531|0|7|INVTYPE_NON_EQUIP_IGNORE|1|1|0|18|57|false|Heavy Wool Bandage|
0|7|4592|0|5|INVTYPE_NON_EQUIP_IGNORE|1|15|5|11|1|false|Longjaw Mud Snapper|
0|8|159|0|5|INVTYPE_NON_EQUIP_IGNORE|1|5|1|2|1|false|Refreshing Spring Water|
0|9|117|0|5|INVTYPE_NON_EQUIP_IGNORE|1|5|1|2|1|false|Tough Jerky|
0|10|3013|0|4|INVTYPE_NON_EQUIP_IGNORE|1|10|1|1|25|false|Scroll of Protection|
0|11|211784|0|4|INVTYPE_NON_EQUIP_IGNORE|1|20|1|1|15|false|Scroll: WUBBA WUBBA|
0|12|1710|0|1|INVTYPE_NON_EQUIP_IGNORE|1|31|21|5|125|false|Greater Healing Potion|
0|13|1710|0|1|INVTYPE_NON_EQUIP_IGNORE|1|31|21|5|125|false|Greater Healing Potion|
0|14|1710|0|1|INVTYPE_NON_EQUIP_IGNORE|1|31|21|5|125|false|Greater Healing Potion|
0|15|1710|0|1|INVTYPE_NON_EQUIP_IGNORE|1|31|21|5|125|false|Greater Healing Potion|
0|16|1710|0|1|INVTYPE_NON_EQUIP_IGNORE|1|31|21|5|125|false|Greater Healing Potion|
0|17|1710|0|1|INVTYPE_NON_EQUIP_IGNORE|1|31|21|5|125|false|Greater Healing Potion|
0|18|1710|0|1|INVTYPE_NON_EQUIP_IGNORE|1|31|21|5|125|false|Greater Healing Potion|
0|19|1710|0|1|INVTYPE_NON_EQUIP_IGNORE|1|31|21|5|125|false|Greater Healing Potion|
0|20|1710|0|1|INVTYPE_NON_EQUIP_IGNORE|1|31|21|5|125|false|Greater Healing Potion|
1|1|1710|0|1|INVTYPE_NON_EQUIP_IGNORE|1|31|21|5|125|false|Greater Healing Potion|
1|2|1710|0|1|INVTYPE_NON_EQUIP_IGNORE|1|31|21|5|125|false|Greater Healing Potion|
1|3|1710|0|1|INVTYPE_NON_EQUIP_IGNORE|1|31|21|5|125|false|Greater Healing Potion|
1|4|1710|0|1|INVTYPE_NON_EQUIP_IGNORE|1|31|21|5|125|false|Greater Healing Potion|
1|5|1710|0|1|INVTYPE_NON_EQUIP_IGNORE|1|31|21|5|125|false|Greater Healing Potion|
1|6|929|0|1|INVTYPE_NON_EQUIP_IGNORE|1|22|12|5|75|false|Healing Potion|
1|7|929|0|1|INVTYPE_NON_EQUIP_IGNORE|1|22|12|5|75|false|Healing Potion|
1|8|929|0|1|INVTYPE_NON_EQUIP_IGNORE|1|22|12|5|75|false|Healing Potion|
1|9|929|0|1|INVTYPE_NON_EQUIP_IGNORE|1|22|12|2|75|false|Healing Potion|
1|10|118|0|1|INVTYPE_NON_EQUIP_IGNORE|1|5|1|1|5|false|Minor Healing Potion|
1|11|3192|2|8|INVTYPE_2HWEAPON|2|12|7|1|495|false|Short Bastard Sword of the Bear|
1|12|213105|2|4|INVTYPE_WEAPON|2|40|0|1|12706|false|Shawarmageddon|
2|1|7005|2|14|INVTYPE_WEAPON|1|4|1|1|2|false|Skinning Knife|
2|2|15479|4|3|INVTYPE_CHEST|2|11|6|1|179|false|Charger's Armor of the Tiger|
2|3|9777|4|2|INVTYPE_WRIST|2|19|14|1|318|false|Bandit Bracers of Shadow Protection|
2|4|255721|7|11|INVTYPE_NON_EQUIP_IGNORE|1|36|0|2|125|false|Leather Tourniquet|
2|5|268416|7|9|INVTYPE_NON_EQUIP_IGNORE|2|20|0|2|25|false|Uncommon Herb Seeds|
2|6|250185|9|5|INVTYPE_NON_EQUIP_IGNORE|1|1|1|1|0|false|Recipe: Twice-Spiced Raptor Slice|
2|7|215683|5|0|INVTYPE_NON_EQUIP_IGNORE|1|25|0|1|0|false|Geomancy: The Stone-Cold Truth|
2|8|209846|5|0|INVTYPE_NON_EQUIP_IGNORE|1|25|0|1|0|false|Secrets of the Dreamers|
2|9|283389|12|0|INVTYPE_NON_EQUIP_IGNORE|1|1|0|1|0|false|Skonk's List|
2|10|16784|12|0|INVTYPE_NON_EQUIP_IGNORE|1|1|0|3|0|false|Sapphire of Aku'Mai|
2|11|15002|12|0|INVTYPE_NON_EQUIP_IGNORE|1|1|0|1|0|false|Nimboya's Pike|
2|12|10622|12|0|INVTYPE_NON_EQUIP_IGNORE|1|1|0|1|0|false|Kadrak's Flag|
3|1|6436|12|0|INVTYPE_NON_EQUIP_IGNORE|1|1|0|1|0|false|Burning Gem|
3|2|5838|12|0|INVTYPE_NON_EQUIP_IGNORE|1|1|0|1|0|false|Kodo Skin Scroll|
3|3|3901|12|0|INVTYPE_NON_EQUIP_IGNORE|1|1|0|1|0|false|Bloodscalp Tusk|
3|4|3745|12|0|INVTYPE_NON_EQUIP_IGNORE|1|1|0|2|0|false|Rune of Opening|
3|5|3711|12|0|INVTYPE_NON_EQUIP_IGNORE|1|1|0|1|0|false|Belamoore's Research Journal|
3|6|211527|15|0|INVTYPE_NON_EQUIP_IGNORE|3|40|1|1|1717|false|Cozy Sleeping Bag|
3|7|271745|15|0|INVTYPE_NON_EQUIP_IGNORE|1|1|0|1|0|false|Bloody Map|
4|9|4775|15|0|INVTYPE_NON_EQUIP_IGNORE|0|1|0|3|28|false|Cracked Bill|
4|10|4776|15|0|INVTYPE_NON_EQUIP_IGNORE|0|1|0|2|41|false|Ruffled Feather|
4|11|2642|4|3|INVTYPE_FEET|0|9|4|1|33|false|Loose Chain Boots|
4|12|2773|2|2|INVTYPE_RANGED|0|8|3|1|39|false|Cracked Shortbow|
5|1|3372|7|11|INVTYPE_NON_EQUIP_IGNORE|1|25|0|6|10|true|Leaded Vial|
5|2|2318|7|6|INVTYPE_NON_EQUIP_IGNORE|1|10|0|1|15|true|Light Leather|
5|3|2934|7|6|INVTYPE_NON_EQUIP_IGNORE|1|5|0|1|7|true|Ruined Leather Scraps|
5|4|2589|7|5|INVTYPE_NON_EQUIP_IGNORE|1|5|0|13|13|true|Linen Cloth|
5|5|17056|15|1|INVTYPE_NON_EQUIP_IGNORE|1|1|0|1|7|true|Light Feather|
```
