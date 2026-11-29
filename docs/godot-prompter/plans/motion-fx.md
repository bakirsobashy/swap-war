# Landing dust, jump puffs and weapon trails (as built, 2026-11-29)

These are movement and attack effects that make the fighters feel physical and make it readable who is attacking you. They run through `HitFeel` (same `TUNING` table, same `enabled` switch) except the bullet tracer, which belongs to `Projectile` itself.

## Landing dust and jump puffs

- **Fall speed.** `Actor-Movement` tracks `_air_fall_speed`, the fastest downward speed over the whole airtime. The landing tick has already lost most of the fall speed to the contact, so it can't be read at the moment of landing.
  - On landing it calls `HitFeel.on_land(actor, fall_speed)`; on take-off it calls `HitFeel.on_jump(actor)`.
  - `Health._respawn` resets the tracked speed, so a KillZone death's fall never shows up as a hard landing at the spawn point.
- **Dust** (`ImpactFX.dust`): two `CPUParticles2D` puffs in the UI kit's paper colour (`DUST_COLOR`), one each way along the floor, at the feet (+30 px).
  - The puffs have heavy damping, drift slightly upward, shrink along a curve and fade out.
  - Strength runs 0..1 from `dust_min_fall_speed` (320 px/s) to `dust_hard_fall_speed` (750 px/s). Strength scales the speed, the size, and the count from 3 to 7 per side.
- **What plays when:**
  - **Below 320 px/s:** nothing. That covers stepping down a stair or a slope hop.
  - **A full jump:** lands at about 430 px/s, so it makes a small puff.
  - **About 290 px of free fall or more:** reaches the hard landing. On top of the dust, `Actor_Body.punch(Vector2.DOWN, 0.7)` squashes the body and kicks it down by about what the squash lifts, so the feet stay planted.
- **Jump puff:** the same dust at strength 0.2, 2 puffs per side.

## Melee swing trail

- `MeleeWeapon.attack()` calls `HitFeel.on_swing(weapon, holder)`, which starts one `Scripts/FX/SwingTrail.gd` per swing in `Effects`.
- **Shape:** a paper-white ribbon swept by the blade.
  - Each frame of the swing samples the blade's tip and a point 30% of the way from the hand.
  - The tip is the HitBox point farthest from the HandSocket, plus a 12 px overshoot so the ribbon shows around the blade sprite instead of under it.
  - The tip edge is drawn in the **swinger's team colour**.
  - Samples drop off after `trail_seconds` (0.16 s, about one whole swing). The node frees itself once the swing has ended and the ribbon is empty.
- **Drawing:** one `draw_primitive` quad per sample pair, with no triangulation. The sword's out-and-back arc folds the ribbon over itself, and a triangulated polygon would fail on that.
- **Coverage:** works for every melee weapon from its HitBox alone. A sword sweeps an arc; a spear or fork thrust leaves a streak.
- **Limitation:** the sword's whole slash is only 45° (`slash_arc_degrees`), so its trail is a modest swish at the tip. A stylized crescent covering the swing area would read bigger, if wanted.

## Bullet tracer

- `Projectile` draws two `Line2D` children in its own frame, since it flies along +x: an ink line under a line in the **shooter's team colour**.
- Both fade in from a transparent tail and taper toward it. They grow out of the muzzle up to `TRACER_LENGTH` (70 px).
- They draw at z 19, under the shot sprite (20). They go when the shot does.

## Testing

`Tools/motion_fx_probe.gd` checks:
- a real hard landing (dropped from about 400 px): dust to both sides at the feet, the big cloud, and the squash
- a normal jump's landing: smaller dust, no squash
- a tiny step-down: nothing
- the take-off puff
- the sword trail: edged in the swinger's colour, sampling the moving blade tip, then freeing itself
- a spear thrust trail
- the tracer: in the shooter's colour, growing from the muzzle and capping at `TRACER_LENGTH`
- the respawn forgetting the fatal fall
- nothing with the master switch off
