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
