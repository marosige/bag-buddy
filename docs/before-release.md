# Before the release

The owner's checklist for the big test at the end (owner, 0.1.340). Each item needs the game.

## Auction scans per ruleset (0.1.338)
Auction scans are kept per faction and ruleset (`ns.AuctionKey()`, Auction.lua), shared by every
character there. Forever gives an empty realm name, so the ruleset falls back to
`C_GameRules.GetCurrentGameModeRecordID()`. Not known yet: whether that differs between rulesets
(PvE, PvP, ...).

To check: on two characters on two different rulesets, type `/bab debug`, then `/reload`. The
`debug.character` part of `SavedVariables/BagBuddy.lua` holds `auctionKey`, `realm`,
`normalizedRealm`, `gameMode`, `gameModeRecord` and `foreverPreset`. Whichever of these differs
between the two characters is the one to key the scans by.

First reading (0.1.341, Munchies, Horde): `realm` and `normalizedRealm` empty, `gameMode` 1,
`gameModeRecord` 15, `foreverPreset` 1, so `auctionKey` = "Horde mode 15". A character on another
ruleset is still needed.

## Every place that decides must agree (owner, 0.1.345)
An item's fate (bags, bank, sell to a vendor or at auction, send, leave) is decided in several
places. Each runs `ns.Decide` on its own list, and the answer depends on what else is on that list:
"one of your best" holds only against the items decided with it. 0.1.343 and 0.1.344 fixed two of
them (the tooltip said "Keep in bags" of a bandage Selling sold; the sort put that bandage with the
keepers). Go through all of them with the same items and check they agree:

| Where | File | Decides with |
|---|---|---|
| Pack Bags, Selling, Sending | Bank.lua `Read` | bags + open bank |
| Marks, tooltips (`ns.PlaceOf`) | Rules.lua `Rebuild` | bags + open bank, else the remembered bank |
| The sort | Sort.lua `ApplyPlaces` / `OtherSide` | its side + the other (bank open or remembered) |
| "After selling" money | Money.lua | bags + remembered bank |
| The widget | Widget.lua `State` | bags + remembered bank |
| The remembered bank view | BankView.lua | bags + remembered bank |
| `/bab debug` | Debug.lua | bags + remembered bank, every loadout |
| The vendor's Sell button and list | Merchant.lua `ns.EvaluateCarried` | bags + remembered bank (0.1.349) |
| Make Room, Clean Up's room list, the loot swap | MakeRoom.lua `ns.FindRoom` | bags + remembered bank (0.1.349) |

The last two decided without the bank until 0.1.349 (the vendor kept the bandage the tooltip said to
sell). Also check: the loadout (`ns.Context(mode)`) is the same everywhere, and the
open bank's verdicts match the remembered bank's after a `/reload`.
