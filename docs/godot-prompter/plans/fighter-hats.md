# Fighter hats (as built, 2026-11-29)

This is roadmap Phase 6.1.2: a fighter identity that survives swaps. A fighter's colour belongs to its team and changes every 10 s. Before hats, every fighter had the same round body, so you couldn't follow "the one who just betrayed me" through a swap. A hat is the one thing about a fighter that never changes.

## Art

There are four white, ink-outlined hats in `Assets/PNG/hats/`, in the same doodle style as the fighters and weapons:

| id | Name | File | Sits |
|----|------|------|------|
| 0 | Hat | `item_hat.png` | brim on the head |
| 1 | Top Hat | `item_hatTop.png` | brim on the head |
| 2 | Helmet | `item_helmet.png` | wraps the head, side flaps |
| 3 | Modern Helmet | `item_helmetModern.png` | wraps the head, visor |

They're **never team-tinted**. The hat stays white, so it reads the same against all four team colours and carries no team meaning.

## How it works

- **`Scripts/Components/Hats.gd`** is the table: texture, plus a per-hat y position so a brim sits on the head and a helmet wraps it. All hats are scaled 0.8 on the 64 px body. It also has `deal(n)`, which gives distinct ids in random order and only repeats once every hat is taken. It has no `class_name` and gets preloaded where it's used.
- **`Actor_Body.set_hat(id)`** adds a `Hat` Sprite2D on `VisualBody`, after the body sprite so it draws on top.
  - Being on `VisualBody`, it leans, lags, squashes and kicks with the body.
  - It **shares the body's hit-flash material**, so it flashes white with the body.
  - It mirrors with the body's facing, synced each physics tick.
  - `get_hat_id()`, `get_hat_sprite()` and `get_hat_texture()` are the read side.
- **`ArenaManager._assign_hats()`** runs in `_spawn_actors`, after naming and **before** registering with TeamManager, because the HUD builds each scoreboard row as soon as an actor registers.
  - Hats are kept by fighter name in `_hats_by_name` for the whole session, so YOU, Zack, Mark and John wear the same hats through every Play Again.
  - Newcomers are dealt the hats nobody in the match wears yet, so all 4 fighters (1 + 3 AI) always differ.
- **Kills knock the hat off.** `HitFeel.on_kill` → `_hat_fly_off` tumbles a copy of the hat along the blow, using `Shatter` with one piece (which now allows `pieces = 1`), over 0.9 s with a push of 140 px/s.
  - Off-map deaths skip it, like the pop and the stain.
  - The real hat comes back with the respawn, because the node never left.
- **Scoreboard and end screen:** a hat icon sits between the team dot and the name.
  - HUD: 26 px icon, refreshed in `_update_row`.
  - `PostRoundMenu`: 34 px icon, a `Hat` node in each row.
- **Overhead layout moved up to clear the hats** (`actor.tscn`):
  - `HealthBar2D`: -55 → **-70**
  - `ActorMarker` (the player's arrow): -68 → **-84**
  - `KillChip.OFFSET_Y`: -120 → **-132**

## Testing

`Tools/hat_probe.gd` runs a live ArenaFlat match with 3 AIs and checks:
- the table: 4 hats, all load, and a deal of 4 is distinct
- every fighter wears a hat, all different
- the hat is on VisualBody above the body, shares the flash material and mirrors with facing
- **every hat's opaque top clears the health bar**, which guards the layout
- the HUD rows show each fighter's hat
- a swap leaves every hat where it was
- a kill tumbles the victim's own hat, and the respawn wears it again
- Play Again keeps each hat by name
- the post-round row shows the hat

## Next

- **Pick your hat:** a hat picker in the main menu, saved in `SettingsManager`, with the player's choice winning over the deal.
- **More hats** are table entries. With more than 4, a bigger match (6.2.6) stays distinct.
- Unlockable hats are the natural progression hook for 6.4.11, which is a scope decision.
