# Verse mechanics

These are five examples of game logic from my Fortnite maps, all in Verse. In Infinite Pillars, what happens when two players need to respawn at the same time? In Escape Prison, how do you show players their odds before they trade five characters for one?

Start with `LuckyBlockCore.verse` for the respawn queue or `fuse_machine_ui.verse` for the odds calculation.

| File | Used in | Where to start |
|---|---|---|
| [`LuckyBlockCore.verse`](LuckyBlockCore.verse) | Infinite Pillars | [Spawner ownership between matches](LuckyBlockCore.verse#L287) |
| [`character_manager_component.verse`](character_manager_component.verse) | Escape Prison for Brainrots and my other brainrot maps | [Keeping new spawns during queue cleanup](character_manager_component.verse#L1611) |
| [`fuse_machine_ui.verse`](fuse_machine_ui.verse) | Escape Prison for Brainrots | [How a tier’s odds are split among characters](fuse_machine_ui.verse#L175) |
| [`GunGame.verse`](GunGame.verse) | Winter Gun Game and 13 other gun game maps | [Player state on respawn](GunGame.verse#L105) |
| [`spawn_manager.verse`](spawn_manager.verse) | Escape Prison for Brainrots | [Offline earnings cap](spawn_manager.verse#L230) |

## LuckyBlockCore.verse

![Infinite Pillars, with the counter for the next item](images/lucky_block_timer.gif)

The core of Infinite Pillars, my newest map. Every player gets their own pillar, respawns on it after each death and receives a random item on a fixed timer, with no rounds or lobby. The file handles players joining and leaving mid-match, spreads players out so they don't share a pillar, takes respawns in turns so they don't all happen at the same moment, and keeps the on-screen counters (players left, time until the next item) up to date.

## character_manager_component.verse

![A new character unlocked in Escape Prison for Brainrots](images/character_collection.gif)

The main system behind my brainrot maps, including Escape Prison for Brainrots. It spawns collectible characters into prison cells across the map, rolls which collection each zone shows and refreshes it on a timer, guarantees spawns in VIP slots, switches collections during live events, and sends NPCs to chase players who enter a zone. Spawns and clean-ups go through a queue so the server isn't overloaded when many happen at once. It has grown a lot since the first version in April 2026.

## fuse_machine_ui.verse

![The fuse machine in Escape Prison for Brainrots](images/fuse_machine.gif)

A fuse machine where the player puts in 5 characters and gets 1 back. The rarity of the result is a weighted random roll centred on the average rarity of the five inputs, the inputs' collections affect which collection the result comes from, and a luck boost shifts the odds. The screen shows every possible outcome with its chance before the player confirms, and the fuse runs on a timer that can be skipped. The probability maths sits in separate functions, so the whole machine can be tuned through a few constants.

## GunGame.verse

![Winter Gun Game](images/gun_game.gif)

The engine behind my gun game maps, including Winter Gun Game, which peaked at 66,671 players at once. Each elimination moves the player to the next weapon, killstreaks unlock super powers and a nuke, and players who finish every weapon can prestige to the next rank. It also builds each player's on-screen UI and cleans up when they leave. I reused and adapted it in 14 different maps.

## spawn_manager.verse

Handles everything that happens when a player joins, rejoins, respawns or leaves, from loading their save and setting up their base to showing offline earnings, auto-saving and cleaning up afterwards. It also contains the fix for a real bug. When a returning player rejoined quickly, their save sometimes had not loaded yet, so the game treated them as a new player and the first auto-save wiped their progress. The fix waits for the save to load before deciding whether the player is new. The full story of that bug is in [escape-prison-postmortem](https://github.com/artur-piatkevich/escape-prison-postmortem).

## Note

These files are taken out of full map projects and were added here in October 2026. They depend on devices, widgets and assets placed in each map, so they will not compile on their own. Only my own code is here, without any of the game's assets.
