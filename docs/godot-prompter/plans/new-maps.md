# Ten new maps (as built, 2027-01-02)

Ten maps the developer picked from 23 drawn designs, added after the three old ones in `ArenaDatabase`. They use the game's own tile sheet, paper background and 62 px tiles. Two of them move.

| Map | Scene | What it's about |
|---|---|---|
| Showdown | `ArenaShowdown` | One flat platform in the sky |
| The Bowl | `ArenaBowl` | Stairs down to spikes in the middle, a plank over them |
| Stepping Stones | `ArenaSteppingStones` | Five islands over the void, a hill in the middle |
| The Ring | `ArenaRing` | Four flights of stairs in a loop around a hole |
| Treetops | `ArenaTreetops` | Three trees with three floors and gaps between them |
| Hot Floor | `ArenaHotFloor` | Three strips of spikes, hanging planks above |
| Sawmill | `ArenaSawmill` | Two floors, three spinning saws |
| Castle Gate | `ArenaCastleGate` | Three floors, two trenches full of water |
| Ferry | `ArenaFerry` | A raft crosses the water under a broken bridge |
| Swap Stairs | `ArenaSwapStairs` | The top stairs and the bridge change sides at every team swap |

The three match tracks are shared out over all thirteen maps.

## Layout rules

What a fighter can do: 103 px up and 275 px across in one jump at full speed. The rules keep a margin under that, and `map_reach_probe` holds every new map to them.

- Steps up are one tile high. Anything higher gets stairs.
- Gaps are at most two tiles wide, with three flat tiles before them for the run-up.
- Every platform can be reached and left again, without touching spikes or saws.
- Two flat tiles at the foot of a staircase, three if a pit follows.
- No lone ledge under a staircase over a pit, and no upper ledge that ends right above a pit's edge: fighters coming down miss the floor.
- Where the ground runs on past a side, a wall is drawn right on the boundary. A 16:9 screen ends there, but a wide phone sees further, and nobody should stop at thin air.

`arena_probe` checks the rest: background, drop and spawn points clear of the HUD and the touch buttons, the roof.

## Adding a map

1. Inherit `Scenes/Arenas/ArenaBase.tscn`, give `World/TileMapLayer` the tile set `resourses/arenas.tres` and paint it. Stairs are tile 2,10: plain for `\`, alternative 1 for `/`. Planks are 5,4 alternative 1. Both are one-way: you come up through them, and Down drops you through.
2. Move the spawn points, drop points, the three boundary walls, the KillZone and the camera (zoom = 1152 / the width in px).
3. Spikes and saws are `HazardArea` nodes under `World/Hazards`, like the ones in Hot Floor and Sawmill.
4. Add one entry to `ArenaDatabase.ARENAS`. The menu, the music and the probes pick it up from there, and the bots bake their own map of it.
5. Run `map_reach_probe` and `arena_probe`.

Only arenas go in `Scenes/Arenas/`: `ArenaManager` starts a match in any scene from that folder. Parts live in `Scenes/Props/`.

## The raft (`Scripts/Arena/MovingPlatform.gd`, `Scenes/Props/Raft.tscn`)

An `AnimatableBody2D` that travels between its place in the scene and `travel` further on, and waits `wait_seconds` at both ends. It starts moving at GO!, stops with the pause and goes back for Play Again (group `match_reset`, called by `ArenaManager._start_match`).

- **Riding.** Friction carries weapons. Fighters set their own speed each tick, so `Actor-Movement` measures friction and top speed against the ground they stand on (`_ground_speed_x`). Standing still on the raft means moving with it, and a jump straight up comes back down on it.
- **Bots.** Group `nav_movers`: the baker turns it into a platform whose edges move with it, linked to the floor at its two stops by `board` and `alight` edges. Their cost is alive. The search keeps track of when it gets where (`NavGraph.Trip`), so waiting for the raft costs what the wait will really be, and a bot takes the bridge when the raft has just left.

## The switching tiles (`Scripts/Arena/SwapTiles.gd`)

A node with two tile layers, `SideA` and `SideB`. One is solid, the other a ghost that shows where the tiles go next. They trade on `TeamManager.teams_swapped` and blink during the 2 s swap preview. A swap that never comes (sudden death, end of the round) changes nothing.

Bots' map: group `nav_tiles`; `NavBaker.rebake_cached` fills the same graph again, and the bots replan on its new revision. Tiles that hang over a pit leave their map as soon as the blinking starts, so no bot is halfway over a bridge as it goes.

## What changed for every map

**Moving**

- A fighter that had stopped on a stair couldn't walk on up (the run force and gravity cancel out on 45 degrees), and one that stood still slid down. Both fixed in `Actor-Movement` (`STAIR_CLIMB_SPEED`, `_stair_side`).
- Down sometimes threw a fighter back up onto the stair it was dropping through. Now it always works, on planks too (`Actor-Movement._update_drop_timer` waits until the body is out of the tile).
- Weapons land on stairs and planks instead of falling through (`CollisionConfig.MASK_GROUND_WEAPON`).
- A weapon whose pickup delay ended while you stood on it stayed on the ground. It's picked up now.
- A long weapon let go with its tip through a wall ended up behind the wall. It comes back to the holder's side.

**Bots**

- They know the floor under the foot of a staircase, and walk out there instead of jumping over it.
- Routes count the walking between two moves, so the near way wins.
- A full-speed run-up next to spikes used to brake in front of its own take-off point. It jumps now.
- A bot whose plan changes in the middle of a jump over a pit lands first.
- Edge reflex (`AIController._mind_the_edge`): sliding toward a pit it brakes, and if it's too late for that it jumps for the far side.
- They climb out of spikes that lie lower than the floor around them.

In three 150 s bot matches on Stepping Stones these took the falls from 120 to 75, and the ones nobody had caused from 15 to 1.

## Left open

- Checked in headless runs and with the web renderer on Linux, not on a phone or with the desktop renderer.
- Bots don't drop from Ferry's bridge onto the passing raft. They board it at the shore.
