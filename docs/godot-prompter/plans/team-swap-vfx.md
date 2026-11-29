# Team-swap VFX (as built, 2026-11-29)

The swap is the game's core mechanic, but until now the swap itself showed only a 0.15 s overbright flash on each body (`TeamMember`) and a sound. The 2 s colour preview (`ActorMarker`, the HUD's "SWAP!" tag) builds up to it. This makes the moment itself land: you can see who changed, from what to what, and which colour you are now.

## What plays

**Trigger:** `TeamManager.teams_swapped(old_teams, new_teams)` is a new signal emitted by `_on_swap_timeout` only. The match-start `randomize_teams()` roll plays nothing; the countdown has its own moment. `HitFeel.on_team_swap` is the entry point: same autoload, same `TUNING` table, same `enabled` master switch as the hit and kill feel.

**Every fighter whose colour changed:**
- **Paint ring** (`Scripts/FX/PaintRing.gd`). It's drawn in code with `draw_arc`, so the stroke keeps its width as the ring grows: an ink stroke under a stroke in the **new** colour. It grows from radius 22 to 78 over 0.4 s with TRANS_CUBIC ease-out and fades over the second half. It rides along with the fighter, held by a weakref.
- **Old paint shed** (`ImpactFX.swap_shed`): 12 droplets in the **old** colour, sprayed all round with gravity. Together with the ring, it reads as "was red, now blue".
- **Squash pop:** `Actor_Body.punch(Vector2.ZERO, 0.8)`, a squash with no kick and no white flash. The white flash stays a hit signal.

**The player** always gets their ring, even when they keep their colour. It is bigger: radius 130, width 9, lasting 0.55 s. On top of that:
- **Screen-edge glow** (`Scripts/FX/SwapVignette.gd`): a band along the edges of the camera's view in the player's **new** colour. The band is 90 screen px wide (divided by zoom) with 0.55 alpha at the edge. It holds 0.12 s, then fades over 0.5 s.
  - It is a world-space `Node2D` under `Effects` that tracks the camera every frame, so it covers exactly the visible rect including the shake offset, and Play Again's Effects sweep clears it.
  - It sits at z 90: under the damage numbers and "+1" chips (100), and under the HUD, which is a CanvasLayer.
  - It is one `ColorRect` with an inline shader; no textures.
- **Camera kick** of 0.3 trauma. It obeys the Settings "Screen Shake" toggle.
- When the player keeps their colour, there's no shed and no squash, because nothing changed.

**Skipped:** an AI that keeps its colour, and dead (hidden) fighters. A dead fighter's new colour shows when it respawns.

## Tuning

All the numbers are in `HitFeel.TUNING` under the `swap_*` keys and `shake_swap`.

## Testing

`Tools/swap_fx_probe.gd` drives swaps exactly the way a live one runs: it seeds TeamManager's preview and fires `_on_swap_timeout`. It checks:
- rings in the new colour for changed fighters only, plus the player
- the shed in the old colours
- the squash pop with no white flash
- exactly one glow, in the player's colour, covering the camera view, under z 100
- the camera kick, and no kick with Screen Shake off
- the player's ring being the big one
- rings riding along, and everything freeing itself
- the player-keeps-colour case
- dead fighters skipped
- nothing on the match-start roll or with the master switch off

## Not done / ideas

- The 0.15 s overbright modulate flash in `TeamMember._flash_team_change` still runs on every team change, the swap included. It now sits under the squash pop. It could move to the hit-flash shader tinted in the new colour if it ever clashes.
- An ally highlight (briefly linking the player to their new teammates) was considered. The shared colour plus the glow already says it.
