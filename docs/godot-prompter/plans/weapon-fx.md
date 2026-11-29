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

## Testing

`Tools/weapon_fx_probe.gd` spawns through the real `WeaponSpawner.spawn_weapon` and checks:
- the poof where the weapon appears, the grow-in from 0.2× (read in the same frame, since headless frame deltas outrun the wall clock), and the return to exactly the rest scale
- the landing dust at the floor contact, and none for a gentle set-down
- the glint on the sprite, and none during the pickup cooldown or while held
- the pickup flash back to exactly white, and the ring in the picker's colour riding with the weapon and freeing itself
- nothing at all with the master switch off

## Not done / ideas

- Weapon **break** is still a plain vanish (`WeaponBase._break_weapon`, "placeholder break feedback"). A shatter would belong in this family.
