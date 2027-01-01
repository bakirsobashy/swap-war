# Bug fixes, January 2027 (as built, 2027-01-02)

Twelve bugs found in a full review of `release-prep`, fixed in the game's existing look: every new pixel comes from the tile sheet and the paper background the game already had. The lighting and scenery ideas from the same review were turned down and are not here.

| # | What you saw | Cause | Fix | Checked by |
|---|---|---|---|---|
| 1 | Weapons landed on ArenaFlat's clouds and stayed there | The three cloud tiles had a solid square in both tile sets | Collision removed from the cloud tiles (`resourses/arenas.tres`, ArenaBase's tile set) | `arena_probe` A, E |
| 2 | Fighters in Pit and Hazards stopped at thin air, 164 px and 228 px before the drawn walls | Both inherited ArenaBase's side walls | LeftWall / RightWall / TopWall moved onto the painted columns, which also opens the drawn hole on each side of the floor | `arena_probe` C, `nav_bake_probe` |
| 3 | After a pause, a thrown weapon did no damage, a kill went uncredited, a fighter respawned behind the menu | Those timers read the real clock, which runs on behind the pause menu | `MatchClock` autoload; pausable respawn timer | `match_clock_probe` B–E |
| 4 | Pit and Hazards had no background, and ground drawn as corner brackets | Painted with the sheet's selection-bracket sprite | Brick floor, pillar walls, and the paper background in every arena | `arena_probe` A, B |
| 5 | ArenaFlat's deadly floor looked like ordinary ground | Same tile as safe ground | A row of the tile sheet's own spikes on it | `arena_probe` E |
| 6 | Dark bars at the sides on tall phones (ArenaFlat) | Background and floor ended inside a 20:9 view | Both now run past a 32:9 screen's edges | `arena_probe` B |
| 7 | Weapons dropped behind the scoreboard, swap timer and goal chip (ArenaFlat) | Drop points too high and too far left | All three at y -190, clear of the HUD from 16:10 to 21:9 | `arena_probe` D |
| 8 | Bots ran for weapons and position during 3-2-1 | Nothing held the fighters | Move, jump, drop-through, attack and throw wait for GO!; aiming and turning around don't | `match_clock_probe` A |
| 9 | "YOU WINS!" on the end screen | The title was always `<name> WINS!` | `ArenaManager.win_title()` | `menu_probe` |
| 10 | Hats stayed solid while the body blinked after a respawn | The hat is the body sprite's sibling, so it never got the fade | `Actor_Body` copies the body sprite's alpha to the hat | `hat_probe` |
| 11 | One spawn point was under the JUMP and DROP buttons (ArenaFlat, 16:9 phones) | SpawnD at x 840 | Moved to x 690 | `arena_probe` D |
| 12 | The README described an older game | Written before the new weapons, throwing, swing-only damage and gamepad support | Facts and both arena pictures brought up to date | — |

## Which clock to use

- **`MatchClock.now_msec()`** for anything a player would call game time: throw length, pickup delay, kill credit, how long an AI ignores a weapon it couldn't reach. It stands still while the tree is paused.
- **`Time.get_ticks_msec()`** only where the real clock is the point: which input device was used last, and the hit-stop, which must end on time even though it slows the game down.
- **`create_timer(seconds, false)`** for an awaited gameplay delay. The default, `true`, keeps counting through a pause.

## Before GO!

`ArenaManager.is_countdown()` gates the shared input getters in `Actor-Movement`, so the player and the bots obey the same rule. Aim and facing read the raw stick, so a phone or gamepad player can still turn around. Bots skip their whole pipeline meanwhile: otherwise the route executor would read three seconds of standing still as being stuck and start blocking edges. Test rigs that add fighters to a scene without starting a match aren't affected.

## Rules for a new arena

`arena_probe` loops over every registered arena, so a new one is held to these from the day it's registered:

- No bracket tiles (sheet tile 0,3), and no collision on the cloud tiles.
- The boundary walls' inner faces sit on the painted walls. An arena wider or narrower than ArenaBase has to override LeftWall, RightWall and TopWall.
- Every gap painted in the floor is one fighters can fall through, with the KillZone under it.
- Drop points have a platform below them, and drop and spawn points are clear of the HUD and the touch buttons on screens from 16:10 to 21:9.

The background needs nothing: it's in ArenaBase.

## Left open

- **The Pit's layout** is still the jam arena's (audit #17). Its two side holes do work now.
- **ArenaFlat's floor spikes** are one node, `World/FloorSpikes`. To mark the floor some other way, delete it and its check in `arena_probe` (section E); nothing else depends on it.
- Checked with the web renderer and headless runs on Linux, not on a phone or with the desktop renderer.
