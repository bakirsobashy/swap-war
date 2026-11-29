# Weapon drop and pickup VFX (as built, 2026-11-29)

These make weapons easy to notice:
- where a new one appears and lands
- which ones are lying around ready to grab
- the moment somebody grabs one, and who

Everything runs through `HitFeel`: same `TUNING` table (`weapon_*`, `pickup_*`, `glint_*`), same `enabled` switch.

## What plays

- **Sky drop arrival.** `WeaponSpawner.spawn_weapon` queues `HitFeel.on_weapon_spawned` right after its deferred `add_child`, so the weapon is in the tree when it runs.
  - A paper-white poof (`ImpactFX.poof`, 8 particles all round) appears where the weapon is.
  - The weapon's **sprite** grows in from 0.2× to its rest scale over 0.25 s with TRANS_BACK. Only the sprite: the `Visuals` node also carries the HandSocket and the Muzzle, so scaling it would shift the hand and the shots.
- **Landing puff.** `WeaponBase._integrate_forces` runs for free weapons only. Each physics step with no contact records the current downward speed; the first step that touches something reports it to `HitFeel.on_weapon_landed` along with the contact point.
  - Speeds below 260 px/s play nothing: resting, rolling and gentle set-downs.
  - Faster contacts get `ImpactFX.dust` at the contact point, scaling up to 700 px/s, which is about a sky drop's landing.
  - A weapon dropped off a ledge puffs the same way.
- **Pickup.** `WeaponHolder._equip_weapon` calls `HitFeel.on_weapon_pickup`.
  - The weapon's `Visuals` flash to 2.4× brightness and fade back to white over 0.2 s. Colour only, nothing that moves.
  - A `PaintRing` in the **picker's team colour** (radius 8 → 40, 0.25 s) rides along with the weapon into the hand.
- **Pickable glint.** `WeaponBase._process` counts down while the weapon is all of: free, visible, at rest (under 40 px/s) and pickable right now (`can_be_picked_up`).
  - Every 2.2–3.4 s (random, so weapons don't sync) it calls `HitFeel.on_weapon_glint`. That twinkles a 4-point white star with an ink outline (`ImpactFX.glint`) on a random point of the sprite.
  - A fresh drop still in its pickup cooldown never glints, so the glint also means "you can grab this now". Held weapons never glint.

- **Break shatter** (added later the same day). `WeaponBase._break_weapon` calls `HitFeel.on_weapon_break(weapon, holder)` and `AudioManager.play_weapon_break(involves_player)` **before** dropping and freeing, so the effect can copy the sprite while it still exists. This covers melee wear per hit and guns running dry.
  - `Scripts/FX/Shatter.gd` cuts the weapon's **own texture** into 4 region-clipped `Sprite2D` slices across its long axis. Each slice keeps the sprite's transform, flip and offset, so on the first frame the pieces line up into the whole weapon.
  - The slices fly outward from the centre at 120–260 px/s with a 160 px/s lift, plus 40% of the weapon's own velocity. They spin up to ±14 rad/s, fall under 900 gravity, and fade over the last 45% of 0.7 s.
  - Where it broke: a 7-point impact star (radius 26, 0.09 s) and a 6-particle paper poof.
  - A camera kick (0.2 trauma) when it was the player's weapon. It obeys the Screen Shake setting.
  - **Sound:** `weapon_break` is a new LIBRARY event: the metal clank at pitch 0.7 and +3 dB, so it reads as a snap rather than the drop's clatter. AI-only breaks play 6 dB quieter.

## Testing

`Tools/weapon_fx_probe.gd` spawns through the real `WeaponSpawner.spawn_weapon` and checks:
- the poof where the weapon appears, the grow-in from 0.2× (read in the same frame, since headless frame deltas outrun the wall clock), and the return to exactly the rest scale
- the landing dust at the floor contact, and none for a gentle set-down
- the glint on the sprite, and none during the pickup cooldown or while held
- the pickup flash back to exactly white, and the ring in the picker's colour riding with the weapon and freeing itself
- nothing at all with the master switch off
- **the break (section F):**
  - one shatter, with every shard a slice of the weapon's own texture
  - the slices tile the whole texture, start inside the weapon's rect, fly apart, then free
  - a flash-star and a puff where it broke
  - a camera kick for the player's weapon, but not for an AI's
  - the weapon gone and the fighter unarmed afterwards
  - with the master switch off, it still breaks, with no shatter

`audio_probe` plays `play_weapon_break` along with the other entry points.
