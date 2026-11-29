# Team symbols (2026-11-30)

This is full-game plan 6.1.1: colour-blind support. Teams were told apart by colour alone (green, red, purple, yellow), and the game asks "who's on my team now?" every 10 s. Red/green is the most common colour-blind confusion, so each team now has a shape as well as a colour.

## Decision (Open Decision 6)

**On by default, with a Settings toggle.** The "Team Symbols" row sits under Screen Shake in the shared Settings card (main menu and pause menu). Turning it off gives the colour-only look back. The DEFAULTS button turns it back on.

## The symbols

`Scripts/Components/TeamSymbols.gd` is the table, indexed by team id like `TeamPalette.COLORS`:

| team | colour | shape |
|---|---|---|
| 0 | green | circle |
| 1 | red | triangle (pointing up) |
| 2 | purple | square |
| 3 | yellow | diamond (taller than wide) |

- **No star:** the scoreboard leader and the post-round winner already wear one.
- **No down-pointing triangle:** that's the player's arrow.
- **The diamond is taller than wide,** so it never reads as a turned square.
- **Every shape is scaled to look about as big as the circle,** and the triangle is centred on its bounding box, so it doesn't sit high.
- **Drawn in code** (`TeamSymbols.draw`, `points`, `draw_outline`): crisp at any zoom, no textures. Outlines use round joints, because a thick `draw_polyline` notches at sharp corners.

## Where they show

| surface | what it draws |
|---|---|
| Fighter (`Scripts/UI/TeamBadge.gd`) | A paper-white, ink-outlined symbol on the belly, under the face. It's a child of `VisualBody/Sprite2D`, created by `Actor_Body._ready`, so it leans, squashes, flickers and hit-flashes (`use_parent_material`) with the body. `TeamMember._update_visuals` sets its team on every change. |
| Scoreboard dot (`TeamDot`) | The team's symbol in its colour, in place of the circle. HUD sets `team_id` with the colour. |
| Swap preview (`ActorMarker`) | An AI's chip becomes the next team's shape. The player's arrow keeps its colour fill and carries the shape just above. |
| Swap timer (`TeamTimer`) | The player's next shape on the disc's lower-left edge, opposite the "SWAP!" tag, during the preview. |
| Swap ring (`PaintRing`) | The ring takes the new team's shape: an expanding triangle, square or diamond. Green keeps the plain circle. HitFeel passes the new team. |

Not changed:
- **Post-round rows:** they show no team colour; teams changed all match, and the hat names the fighter.
- **The swap vignette:** the player's own ring now carries the shape.
- **Shooter-coloured trails, tracers and the "+1" chip:** decoration, not team identity.

## Live toggle

`SettingsManager.team_symbols_enabled` (persisted under `[ui]`). `TeamSymbols.enabled()` reads it live.
- `set_team_symbols_enabled` emits `setting_changed`. The badges and the scoreboard dots, which only redraw on a change, connect to it, so a toggle in the pause menu shows at once behind the dim.
- The marker, timer and ring redraw every frame, so they read it live.

## Guard

`Tools/team_symbol_probe.gd` (in both runners) checks:
- **The table:** one distinct named shape per colour; every outline is centred, sized like the circle, and real.
- **Badges, scoreboard dots, the preview (chips, arrow, timer) and the swap rings** all draw the right team's shape in a live match, before and after a swap.
- **With the setting off,** every surface falls back to colour only.
- **The Settings row** mirrors the setting, and the factory default is on.

## Known limits

At the placeholder arenas' ~0.54× camera zoom, the belly badge is about 9 screen px. That's readable, but small. The follow camera planned with the final arenas (4.1) will make it bigger. The badge can't grow much on the 64 px body without touching the face or the outline.
