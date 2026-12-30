# The lists and their filters

Owner, 2026-12-19/20: the lists are the rules. What is on no list is left where it is; Bag Buddy has no rule of its own
that a player cannot see, change or delete. This page says which filters there are, how two of them are weighed against
each other, and what the default lists hold and why. Code: `Filters.lua` (the filters), `Rules.lua` (what an item is),
`Pockets.lua` (the lists), `PocketTab.lua` (their window).

## A filter

A filter says **what it is**, and if you like **which of them**: "Healing potions", "Healing potions: my level".

What it is comes in three widths, so one click takes the right amount:

| Width | Examples |
|---|---|
| Family | Potions, elixirs and scrolls; Weapons and armor; Materials |
| Category | Healing potions, Mana potions, Bandages, Armor, Recipes, Herbs |
| Type | Leather armor, Cloaks, Polearms, First Aid recipes, Mage items |

| Family | Categories | Which of them |
|---|---|---|
| Food and drink | Food, Drink | my level / below / above / not for me |
| Potions, elixirs and scrolls | Healing potions, Healthstones and runes, Mana, Rage and energy, Elixirs and flasks, Scrolls, Other potions | my level / below / above / not for me |
| Bandages and cures | Bandages, Antidotes and cures | by First Aid skill / level |
| Combat supplies | Sharpening stones and oils, Explosives, Gadgets, Armor kits and scopes, Arrows and bullets | my level / below / above / not for me |
| Quest items and deliveries | Green Hills of Stranglethorn, Shredder Operating Manual (the pages, the chapters bound from them, the book), Quest items, Craftsman's Writs, Waylaid Crates, Library books | active / not in my log / quest done; to fill / ready to deliver |
| Battlegrounds | Marks of Honor, Warsong Gulch, Arathi Basin, Alterac Valley and Darkspear Islands items (their own food and bandages; Alterac Valley's turn-ins) | |
| Class items | Class reagents and poisons, and a type per class ("Mage items": the tooltip says "Classes: ...") | my class / other classes |
| Camping (one category, no fits) | Campfires and camp things: fires, chair, tent, sleeping bag | a thing to use, not a material |
| Tools | Gathering tools, Crafting tools, Fishing lures | my professions / not my professions |
| Weapons and armor | Weapons, Armor; types: cloth, leather, mail, plate, shields, cloaks, jewelry, held items, shirts, each weapon type | my level / below / above / not for me |
| Recipes | Recipes; a type per profession | I can learn now / can't learn yet / already known / not my professions |
| Materials | Cloth, Leather, Ore and bars, Herbs, Meat and fish, Elemental, Enchanting, Engineering parts, Gems, Vials and dyes | my professions / not my professions |
| Everything else | Bags and quivers (bigger than mine / as big / smaller / not for me: quivers and ammo pouches of a non-hunter), Things to open, Lockboxes, Keys, Mounts and pets, Other things, Junk | |

Weapons and armor also go by their stats (owner, 2026-12-28; `Gear.lua`), as types:

| Type | Which of them |
|---|---|
| Tank gear, Healer gear, Caster gear, Melee gear, Ranged gear: what its stats are good for, one item can be in several; a role you tagged it with yourself goes before the stats | my level / below / above / not for me |
| Gear compared to mine: held against the best you own for the role and the place, worn, in the bags or in the bank | better (for one of your roles) / about as good (or it cannot be said) / worse (for all of them) / not for my roles (or your class) |

Your roles are all your class can play until you change them (Settings > Your gear > Your roles). To sell the good gear that
is not for you: "Gear compared to mine: not for my roles" on the Sell list. An item whose stats are not known, or while
something of yours for that place is not read yet, matches none of them and is not sold. What you put on a Sell or Send list
by hand is on its way out: nothing is compared with it. For another character of yours only "not for my roles" can be known.

The numbers behind "my level" (`ns.FILTER_RULES`): supplies count as small more than 15 levels below you, gear more than
10, bandages 75 skill points. Gear that names no level goes by its item level. The best supply of each kind you own (the highest level, for bandages the highest skill) is always "my level",
even when it is far below you, so a list asking for "my level" always finds something and the Sell list never sells the
last good one. If a Carry list asks for more slots than "my level" can fill, the best of the same kind below you fills
the rest (two slots of bandages: one Mageweave, one Heavy Silk). Settings > Lists > "Best supply is mine" (on at first) turns both off. "Not for me": your class or professions
cannot use it. A fact that is not loaded yet matches nothing, and nothing is sold on half the facts.

Checked against the client's item tables (build 1.60.1.71542): about 4,400 obtainable items, 94 of them in "Other things"
(fishing trophies, toys, fireworks).

## Quantity

On a Carry list every item and every filter of things that stack can be a number of stacks: "2 stacks of Leaded Vials".
The best ones fill it ("of each" where every item is its own thing, like elixirs). The rest goes where another list says,
else into the bank. Two lit lists asking for the same filter: the larger number, not the sum.

## Which list decides

1. The narrower entry: the item itself, then type, category, family; "which of them" before "all of them".
2. Between equals: a Carry list lit for the loadout, Send, Bank, Sell, a Carry list that is not lit (bank).
3. "All of it" before a number.
4. The order of the lists, which is also the order of the bags.

So "Recipes" on Sell and "First Aid recipes" on Bank keeps First Aid and sells the rest, in any order.

A quest item that a quest in your log uses is never sold or thrown away, whatever list it is on. What is on the Sell list
and nobody buys (old quest items) is marked to throw away; deleting is still your click and a confirmation.

## The default lists, and why

What players of this game do, read from guides and from what people set up in bag addons: keep the few things you always
need in front, carry the best of each supply and no more, bank what you grow into, sell what you outgrew.

| List | Holds | Why |
|---|---|---|
| Carry: Always with me (every loadout, PvP too) | Hearthstone, sleeping bag, class reagents of your class (1 stack of each), ammunition (hunter), gathering tools of your professions | Never worth leaving behind. A mining pick without Mining is no use, so only your own tools |
| Carry: Supplies (Questing, Dungeons, PvP) | Food 1 stack, drink 1 (mana users), bandages 2, healing potions 2, healthstones, mana or rage / energy potions 2; all "my level" | One stack lasts a trip; small ones are sold, big ones wait |
| Carry: Dungeon supplies (Dungeons) | Healing 4, mana / rage 4, drink 2, 1 stack of each elixir and of each stone or oil, 2 stacks of each class reagent; "my level" | More of it where you use it up; elixirs are wasted on questing |
| Carry: Battleground supplies (PvP) | Swiftness Potion 1 stack, the bound Free Action Potion 1, each battleground's food and bandages | Nothing dear: you die a lot. No explosives: an engineer uses them while questing too |
| Carry: Quest items (every loadout but PvP) | Active ones | Only what the quests in your log use |
| Carry: Camping (every loadout but PvP) | Campfires and camp things | The fire and what stands around it |
| Carry: Crafting (Crafting) | Crafting tools and materials of your professions (vials, dyes and the like have a slot of their own) | In the bank while you do not craft |
| Bank | Potions, food, bandages, gear above your level; recipes you cannot learn yet; library books; Waylaid Crates to fill; Marks of Honor and battleground items | You will use them later |
| Sell, the first goes furthest back | Junk; quest items whose quest is done; food, potions, bandages below your level; drink (no mana); potions not for you; recipes you know or cannot learn; weapons and armor not for you, other classes' items; bags no bigger than yours; materials of no profession of yours | What used to be hidden rules ("Far below your level") are entries you can take off |

Not on a default list, so left where they are: gear of your level and below (no addon should sell gear without a word), quest items not in your log, keys, pets, lockboxes, writs, other things. Drop them on Sell if you want them sold.

A Send list made for one of your own characters starts with "What they can use".

## Groups in the Bank and Sell lists

Only to see your rules better: "+ New group" under the list puts a named line into it. What follows the line, up to the
next one, is in the group; a slot's menu has "Move to group", the plus of a group adds into it, dragging a slot across
a line changes its group. A group changes nothing in what the list does, with one exception: a group of the Sell list can
say where its things sell, two pictures on its line (both lit: where it pays; one: only there). The tooltip of an item says which group it is
in ("On your Bank list, in the group "Crafting later": ..."). Taking a group away keeps what is in it.

## The signs

The round badge in a slot's corner and in the menus: yellow gem = yours, orange up = above you / can't learn yet, green down = below
you / known (one colour system for a level, as in the owner's other addon), red slashed circle = not for you. Gear's "above my level" is only what your class can wear at all (a druid: leather and cloth, never mail or plate); the
rest is "not for me". There is no grey or red level: far below
is "below", far above is "above".

## The pictures of supplies

A supply category shows the picture of the item a level 1 character knows (`ns.FIRST_ITEM`): Minor Healing Potion for
healing and for potions, Minor Mana Potion, Elixir of Minor Fortitude for elixirs and flasks, Tough Jerky for food,
Refreshing Spring Water for drink, Linen Bandage for bandages. The game's own icon of that item; the drawn one stays
where the client has none.

## Quest items

"This Item Begins a Quest" is a quest item before its quest is taken (category Quest items). The default Quest items list
holds the quests you are on first, then all quest items and deliveries (writs, crates, what begins a quest). A finished
quest's item still goes to the Sell list (narrower), and Clean Up lists only what the lists let go.

The default Bank list comes in groups too (Supplies for later, Gear for later, Recipes for later, Books and crates).
The default Sell list comes in groups (Junk and finished quests, Food and drink, Potions, Bandages and cures, Recipes, Gear and the rest) so it can
be read at a glance; the groups change nothing in what the list does. "+ New group" sits right under the list, over
"Also banked by your Carry lists" on the Bank page.
