# Spike-strip sparks (as built, 2026-11-29)

Touching the spikes should look like what it is: metal biting. Before this, a spike hit looked like any other hit: a white flash, droplets in the victim's colour and a star. Nothing marked the hazard itself.

## What plays

`HitFeel.on_hazard_contact(hazard, at_x, amount)` is the one entry point. It uses the same `TUNING` table (`spark_*`, `hazard_flash*`) and the same `enabled` switch.

- **Sparks** (`ImpactFX.sparks`): hot streaks from a procedural 4×14 soft-ended texture, laid along their flight (`particle_flag_align_y`).
  - They fan up ±70° from the **spike tips under the contact**: the hazard rect's top edge, with x clamped 4 px inside its ends (`HitFeel.spark_point`).
  - They fly at 240–480 px/s under 900 gravity, cool from white-yellow through the team yellow (#FFB600) to nothing, and shrink over 0.32 s.
  - They are wide and fast on purpose, so they clear the victim's silhouette, which is flashing white from the same hit, within a few frames.
- **Flash-star:** a quick 0.14 s `ImpactFX.glint` at the contact point.
- **The hazard flashes:** its `Visual` child goes to 1.7× brightness and fades back to white over 0.15 s.

**Who triggers it:**
- **A fighter on the spikes.** `HazardArea` sparks on every damage tick, 12 sparks per tick, at the fighter's x. That includes blocked ticks while respawn-invulnerable: touching is enough. `HazardArea` is kept free of autoload references for the `-s` probes, so it reaches HitFeel through a guarded `/root/HitFeel` lookup.
- **A weapon landing on the spikes.** `HitFeel.on_weapon_landed` checks whether the contact point is inside a hazard's rect, grown by 6 px. If so, the weapon gets 7 sparks **instead of** the dust puff.
  - This needed no change to the strip's collision mask: weapons aren't damageable, and the landing hook already reports the contact point.

## Testing

`Tools/hazard_fx_probe.gd` runs on ArenaHazards' SpikeStrip and checks:
- sparks from the spike tips under the fighter, the flash-star, and the strip flashing then fading back to exactly white
- sparks again on every tick, including a blocked invulnerable tick with no damage
- none for a fighter beside the strip
- a weapon on the strip sparking and puffing no dust; one beside it puffing dust with no sparks
- master switch off: no sparks, while the damage still lands

Spark bursts are counted as they appear over physics frames. Headless engine time outruns the wall clock, so by the end of a wall-clock wait the early bursts have already freed themselves.
