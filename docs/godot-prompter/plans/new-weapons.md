# Plan: the new weapon sprites (`Assets/new_items/`)

**Status:** all implemented 2026-11-29 (Phase A, B1 throwing, B2 Bow, B3 Staff, B4 Hammer smash); see the "as built" sections at the end. **Date:** 2026-11-29.

## What arrived

There are 14 sprites, each at 64 px (`Default (64px)/Items/`) and 128 px (`Double (128px)/Items/`). They use the same white, grey-shaded, ink-outlined doodle style as the current weapons, so they sit next to `item_sword.png` without clashing. Opaque size in the 64 px set:

| Sprite | Opaque px | Reads as |
|--------|-----------|----------|
| `weapon_dagger` | 19×41 | short blade |
| `weapon_sword` | 23×44 | short sword, smaller than today's `item_sword` (26×62) |
| `weapon_longsword` | 22×56 | long blade |
| `weapon_axe` | 25×54 | one-sided axe |
| `weapon_axe_double` | 40×54 | double-headed axe |
| `weapon_axe_blades` | 35×56 | curved double blades |
| `weapon_axe_large` | 42×56 | big battle axe |
| `weapon_hammer` | 34×57 | warhammer |
| `weapon_pole` | 12×62 | quarterstaff / pole |
| `weapon_spear` | 16×62 | spear, different art from today's `item_spear` |
| `weapon_staff` | 24×58 | ornate staff with a flame top |
| `weapon_bow` | 58×17 | unstrung / resting bow |
| `weapon_bow_arrow` | 58×45 | bow drawn with an arrow nocked |
| `weapon_arrow` | 10×44 | arrow |

**Asset hygiene:** copy only the files we use into `Assets/PNG/Weapons/`, at the 64 px size like every current weapon, and `.gdignore` or delete `Assets/new_items/`. That's the same rule as the UI kit's extras: unused PNGs still get imported and exported. Check the pack's licence file and credit it (Phase 6.4.13).

## How weapons are added today

Adding a weapon is one `_register()` entry in `Scripts/Weapons/WeaponDatabase.gd` plus a scene. Everything else picks it up automatically:
- `WeaponSpawner` spawns it, if CHOOSE WEAPONS has it on
- the CHOOSE WEAPONS card grid shows it (it already scrolls, 3 columns)
- the AI's reach, stand-off and Attack hand-over come from `MeleeWeapon.get_attack_range()`, which is derived from the HitBox
- swing trails, the break shatter, the pickup glint and the landing dust are all derived from the sprite and the HitBox

A melee scene is a copy of `Sword.tscn` (slash, `Sword.gd`) or `Spear.tscn` (thrust, `Spear.gd`). Each copy needs:
- the new texture
- `HandSocket` at the grip
- a `ConvexPolygonShape2D` traced to the sprite's opaque outline, used for both the body and the HitBox

So most of the new set costs **no new code**. Four items need a new mechanic.

## Phase A: registry-only weapons (no new code)

| Weapon | Sprite | Base | Role | Starting stats (dmg / cooldown s / crit / durability / knockback / reach) |
|--------|--------|------|------|------|
| **Dagger** | `weapon_dagger` | `Sword.gd`, 35° arc | Fast, weak, long-lasting. Roadmap 4.2. | 10 / 0.25 / 0.15 / 30 / 180 / short (small HitBox) |
| **Longsword** | `weapon_longsword` | `Sword.gd`, 70° arc | A slower, heavier sword | 30 / 0.75 / 0.10 / 16 / 520 / long |
| **Axe** | `weapon_axe` | `Sword.gd`, 60° arc | Hard-hitting, breaks fast | 28 / 0.7 / 0.20 / 12 / 480 / mid |
| **Hammer** | `weapon_hammer` | `Sword.gd`, 90° arc | Roadmap 4.2: slow, huge knockback, low durability. Phase B4 adds the smash. | 34 / 0.95 / 0.05 / 8 / 800 / mid |
| **Pole** | `weapon_pole` | `Spear.gd` thrust (56 px) | **Shove stick:** low damage, huge knockback. A tool for pushing people into the spike strip or off a ledge, which fits the hazard arenas. | 8 / 0.5 / 0.0 / 25 / 700 / longest melee |

Starting numbers are relative to today's Sword (22 / 0.5 / 0.10 / 20 / 400). The balance pass (5.4) tunes them in play.

**Per weapon, the steps are:**
1. Copy the sprite.
2. Duplicate the base scene and swap the texture.
3. Trace the polygon (the opaque rect from the import is a good first cut) and place the HandSocket.
4. Add one `_register()` entry with `icon` = the sprite.
5. Run `weapon_select_probe` (registry loads, scene and art present) and `melee_swing_probe`. Add a reach check per new weapon; the existing Spear thrust check is the template.

**Decisions:**
- **Replace or keep?** `weapon_sword` and `weapon_spear` are alternate art for weapons we already have. Recommended: keep today's Sword and Spear art, and use the new Sword art only if the Dagger and Longsword make it look like a size outlier. The same Sword and Spear names must not register twice.
- **Too many axes?** `weapon_axe_double` and `weapon_axe_large` overlap with the Axe and Hammer roles. Recommended: Axe (`weapon_axe`) is the Phase A axe, `axe_large` becomes the Phase B4 "Battle Axe" if the smash wants a second wielder, and `axe_double` is dropped or saved as a cosmetic variant.
- **Spawn mix.** Melee already outweighs guns 3:1 (`melee_weight`). Going from 3 to 8 melee weapons dilutes each one's share. That's fine, since `max_active_guns` caps guns separately, but recheck in play.

## Phase B: new mechanics

### B1. Throwing: Throwing Axe (`weapon_axe_blades`), and roadmap 4.2.1 for every weapon

Today `Drop_Weapon` (E, the DROP touch button) drops gently (`WeaponBase.drop`). The contact hook `WeaponBase._on_body_entered` is reserved for thrown damage and is a no-op.
- **Throw:** a strong impulse along the aim, with spin.
  - The weapon remembers `thrown_by` (never hits its thrower) and an `_is_thrown` window. The window ends when the weapon slows under a threshold or touches the world.
  - A contact with an actor during the window deals damage scaled by impact speed, capped so a throw can't one-shot. It goes through `Health.take_damage(..., attacker = thrown_by, hit_dir)`, so HitFeel, scoring and attribution all just work.
- **Decide: the input.** Either Drop becomes Throw when the weapon is a throwable, or a separate **throw** action with its own touch button. Recommended: a dedicated throw for throwables, so a deliberate drop is never fatal.
- **AI:** a `ThrowState`, or a branch of Attack: throw when the enemy is in the clear lane and outside melee reach, then re-arm (SeekWeapon).
- **Probe:** the thrower is never hit, damage scales with speed and stays capped, a slow drop deals nothing, the kill credit goes to the thrower, and the weapon becomes a normal pickable ground weapon afterwards.

### B2. Bow (`weapon_bow`, `weapon_bow_arrow`, `weapon_arrow`)

A charged ranged weapon whose arrows fly in an arc.
- **Draw:** hold Attack to draw. The sprite swaps from `weapon_bow` to `weapon_bow_arrow`. On release it fires an arrow whose speed and damage scale with draw time, from a minimum quick shot up to a full draw at about 0.8 s.
  - Today Attack is read as just-pressed (`Actor-Movement._get_attack_input`), so this needs held and released states. The weapon gets `attack_pressed()` / `attack_released()` alongside `attack()`.
  - Auto Attack on touch fires on aim-stick release.
- **Arrow:** a projectile with gravity. That means a `Projectile` option, or a subclass with `gravity_scale` and rotation following its velocity, plus a per-weapon projectile visual.
  - `WeaponData` gains an optional `projectile_scene` or texture, so the Pistol and Rifle keep today's bolt.
  - The tracer works as is.
  - Arrows could stick in walls and become pickup ammo. That's a stretch goal, not v1.
- **Durability:** arrows left.
- **AI:** a ballistic aim, solving the launch angle for the target's position with gravity. The fire gate checks an **arc** for clearance, not the straight 20 px lane. Draw length is chosen by distance. This is the largest AI change in the set.
- **Probe:** draw time scales speed, arrows fall, the AI's arc solution hits a static target at three distances, and quick taps still fire.

### B3. Staff (`weapon_staff`): magic bolt

A ranged weapon with a slow, large projectile, short range and big knockback, closer to a spell than a gun.
- Reuses `RangedWeapon`, plus the per-weapon projectile visual from B2: a glowing orb, drawn in code or with the flame-top colours.
- The AI is the same as for guns, with the straight lane. A slow orb trades accuracy for being dodgeable.

### B4. Hammer smash (stretch, after Phase A's Hammer stats)

An overhead swing (the arc comes down from above instead of across) plus a short ground shockwave when the swing ends near the floor. The shockwave is a small knockback area along the ground with the landing dust, scaled up.
- `Sword.gd`'s slash already handles the arc. The shockwave is a timed Area2D query.
- If the smash wants a second wielder, `weapon_axe_large` can share it as the Battle Axe.

## Order

1. **Phase A:** Dagger, Longsword, Axe, Hammer (stats), Pole. Cheap, and it more than doubles the weapon variety on day one.
2. **B1 throwing:** it's the roadmap's thrown-weapon damage anyway, it gives the Throwing Axe a reason to exist, and it makes every weapon more interesting.
3. **B2 Bow:** the biggest change, because of the input hold/release path and the ballistic AI.
4. **B3 Staff,** then **B4 smash.**

## Risks

- **Melee crowding.** With 8+ melee weapons the guns get rarer. Watch the AI's weapon-seek choices: today it doesn't prefer any weapon, so it grabs whatever is nearest.
- **AI reach.** It's derived from each HitBox, so a traced polygon that's too generous makes an AI swing from too far away. `melee_swing_probe`'s `can_hit` checks catch that per weapon.
- **Throwing on touch.** A new button means the layout editor and `layout_probe` need updating (5 controls become 6).
- **Bow input.** The hold/release path touches Auto Attack and the "Attack never fires through the HUD pause button" contract. `auto_attack_probe` must cover it.

## Phase A as built (2026-11-29)

There are five new melee weapons, registered after the Fork. The registry now holds 10 weapons: 8 melee and 2 ranged.

- **Art at in-game size.** The pack's 64 px set draws its long weapons shorter than ours: its "longsword" (56 px) is shorter than today's Sword (62), and its pole (62) much shorter than the Spear (117, on a 64×128 canvas). The final sprites were baked into `Assets/PNG/Weapons/` so **every weapon sprite stays at scale 1**, which the spawn grow-in and the probes rely on:
  - Dagger, Axe and Hammer: the 64 px versions as they are.
  - Longsword: the 128 px version resized to 80×80 (Lanczos), 73 px long.
  - Pole: the 128 px version as it is, 124 px long.
- **Scripts:** thin subclasses that only set the registry name. `Dagger.gd`, `Longsword.gd`, `Axe.gd` and `Hammer.gd` extend `Sword` (slash), and `Pole.gd` extends `Spear` (thrust). Each `_init()` calls `super()` and then sets `weapon_name`. They have no `class_name`, so there's no class-cache refresh.
- **Scenes:** copies of the Sword/Spear structure. Each one's `ConvexPolygonShape2D` (shared by the body and the HitBox) is the sprite's opaque convex hull, simplified to 5–7 points. The HandSocket sits at the grip, near the bottom like the existing weapons: Dagger y 13, Longsword 25, Axe 16, Hammer 18, Pole 30.
- **Stats:** the Phase A table above, with `attack_thrust_distance` as the card's Range (Dagger 22, Longsword 44, Axe 34, Hammer 36, Pole 56; the Pole's is its real thrust). Swing windows: Dagger 0.12 s, Longsword 0.26, Axe 0.24, Hammer 0.30, Pole 0.20. Slash arcs: Dagger 35°, Longsword 70°, Axe 60°, Hammer 90°.
- **Reach in play** comes from each HitBox (`get_attack_range`): Dagger 76 px, Axe 91, Hammer 94, Sword 98, Longsword 111, Fork 170, Spear 189, Pole 203. The AI's stand-off and Attack hand-over scale per weapon automatically.
- **Probe:** `Tools/weapon_roster_probe.gd` loops over **every** melee weapon in the registry, so a later addition is covered without editing it. It checks:
  - the script names itself after its registry key, stats load and durability starts full, the sprite is the card art at scale 1, and the HandSocket and HitBox exist
  - reach is sane, `can_hit` says yes just inside reach and no just past it, and one swing at the edge of reach lands one hit and costs one durability
  - the roster makes sense: Dagger < Sword < Longsword in reach, the Pole out-reaches every other melee weapon, and the Hammer and Pole shove harder than the Sword
- **Not done:** the Sword and Spear keep their current art, and `axe_double`, `axe_blades`, `axe_large`, the bow set, the staff and the arrow are untouched (Phase B). `Assets/new_items/` is still the untracked source folder.

## B1 throwing as built (2026-11-29)

**Decisions (2026-11-29):**
- **Drop becomes throw:** E / the DROP touch button throw along the aim. There's no gentle drop on that input any more, and no new button.
- **Every weapon** can be thrown for damage, plus a dedicated **Throwing Axe**.
- **Deaths, breaks and despawns still drop gently** (`WeaponHolder.drop_weapon` / `WeaponBase.drop`), because those aren't attacks.

**The throw:**
- `WeaponHolder.throw_weapon()` → `WeaponBase.throw(aim)`. It's the same release as a drop (the holder lets go, the 0.5 s pickup delay starts), but the weapon launches at `THROW_SPEED` (850 px/s, × `WeaponData.throw_speed_mult`) along the actor's `aim_direction`.
  - It gets a 120 px/s upward bias, 30% of the thrower's velocity and a 16 rad/s spin.
  - It leaves the hand 10 px along the aim.
  - The launch velocity is applied in a deferred call, after the physics callback, as with `drop()`.
- **While the throw is live:** the mask adds the actors layer, so actor hits register through the weapon body's `body_entered`. The thrower stays out through the collision exception the pickup already set, which is removed when the throw ends. `can_be_picked_up()` is false (so the victim doesn't grab the weapon that hit them), and `is_thrown()` is true.
- **The throw ends on any of:**
  - an actor hit (one hit per throw)
  - touching anything that isn't an actor (world, another weapon), detected in `_integrate_forces`
  - slowing under 130 px/s after a 120 ms grace
  - `THROW_MAX_SECONDS` (1.6 s)

  It's then an ordinary ground weapon.
- **Damage** (`throw_damage_at(speed, crit)`):
  - The weapon's `WeaponData.get_throw_damage()` (its `throw_damage`, or its normal damage).
  - Zero below 260 px/s, scaled from 35% up to 100% at 750 px/s, crit ×1.5, and **capped at 45**, so a throw never one-shots. A Hammer crit (51) caps.
  - The speed is the last contact-free step's (`_flight_speed`), read before the collision response slows the weapon.
  - It goes through `Health.take_damage(dmg, thrower, dir, crit)`, so HitFeel, attribution and kill scoring all work for the thrower.
  - Knockback is 70% of the weapon's. One durability per hit, so a throw can shatter a worn weapon.
  - The thrower's teammates take nothing: the throw just ends.
- **Feel:** `AudioManager.play_throw()` (the blade whoosh at pitch 0.8) and `HitFeel.on_throw`. It reuses the swing trail: `SwingTrail` keeps sampling while `is_thrown()`, so the spinning tip draws a swirl edged in the thrower's colour.

**Throwing Axe** (`weapon_axe_blades`, 64 px; `ThrowingAxe.gd extends Sword`):
- Swing: 9 damage, 0.5 s, durability 10, knockback 300.
- Throw: 36 damage at 1.25× speed (about 1060 px/s).
- `prefers_throw = true` in the registry. The new `WeaponData` fields are `throw_damage`, `throw_speed_mult` and `prefers_throw`.

**AI:**
- `AIController.wants_throw` is a new virtual input, reset each tick and silenced by the hazard escape. Actor-Movement reads it with an `in` guard as the AI's Drop_Weapon.
- `throw_ready(enemy)` needs all of:
  - holding a `prefers_throw` weapon
  - a clear 20 px LOS lane
  - the enemy within `THROW_RANGE` (360 px) but **out of swing reach** (up close the swing is better, and a throw leaves the AI unarmed)
  - the body facing the enemy
- `AttackState._melee_exchange` throws when ready. `attack_reach()` grows to `THROW_RANGE` while holding a throw-built weapon, so the AI fights from throwing distance.
- **Gravity compensation:** `_publish_aim` raises the aim by the drop over the flight time, minus the launch lift. It rotates the sensors' aim, so the deliberate aim error stays.
- After throwing, the AI is unarmed, and the usual rules (SeekWeapon) send it back for a weapon, often the same one.
- AIs never throw other weapons.

**UI:** the How to Play line for E now reads "throw weapon (aim with the mouse)". The DROP touch button keeps its action, so it throws now. Its icon still shows the drop art, and a throw icon would be a small follow-up.

**Probe:** `Tools/throw_probe.gd` checks:
- the release: unarmed, along the aim at speed, spinning, not pickable, the thrower excluded, a trail
- a full-speed Sword hit: its throw damage or a crit, credited to the thrower, one durability, ends the throw, the exclusion removed
- the damage curve: none below the minimum, scaled in between, full at full speed, the Hammer crit capped
- an ally deals nothing, and a thrown kill scores
- the Throwing Axe: faster, and its 36 damage
- the player's Drop_Weapon throws, and a death still drops gently
- an AI with a Throwing Axe throws it, and an AI with a Sword never throws

## B2 the Bow as built (2026-11-29)

**Art:** the pack draws the bow set pointing **up**. It was baked into `Assets/PNG/Weapons/` rotated 90° clockwise, so it points right like the guns, and the bow reuses the ranged path with no special rotation:
- `weapon_bow.png`: the resting bow, held vertical
- `weapon_bow_drawn.png`: the drawn bow with the arrow nocked; this is also the card icon
- `weapon_arrow.png`: the arrow, nose-first along +x

**Projectiles** (`Projectile.gd`):
- `start()` takes an optional `speed_scale` and `power`: the draw.
- `WeaponData.projectile_texture` swaps the sprite (scale 0.75), and `projectile_gravity` makes it fall.
- `rotation` follows the velocity every tick, so the arrow points where it flies, and the tracer trails it.
- Damage and knockback multiply by `power`.
- The Pistol and Rifle are unchanged: no texture, no gravity, power 1.

**Bow** (`Bow.gd extends RangedWeapon`, `Bow.tscn`):
- `WeaponData.draw_time` (0.8 s) makes it **charged**.
- `set_trigger(pressed)`, every tick:
  - pressed starts or continues a draw, if off cooldown and unbroken; the sprite swaps to the drawn bow and a creaking draw sound plays
  - letting go of a draw looses an arrow
- **A loosed arrow at draw `r`** (0..1) flies at `projectile_speed × lerp(0.45, 1, r)` (1100 px/s at full) with power `lerp(min_draw_share 0.3, 1, r)` (30 damage at full). A quick tap still fires, slower and weaker.
- A full draw glints once at the arrow tip (`HitFeel.on_full_draw`).
- After each arrow: one durability (12 arrows) and a 0.3 s cooldown. A release twang plays.
- `cancel_draw()` un-draws without firing. Losing the holder (a throw, a drop, a death) cancels any draw.
- `attack()` (the legacy press path) holds the trigger for one tick.

**Input** (`Actor-Movement`):
- A weapon with `set_trigger` gets `_get_attack_held()` every tick instead of `attack()` on the press.
- **Players:** left mouse / the ATTACK touch button held (never through the HUD pause button). With Auto Attack on touch, the aim stick deflected, so the arrow looses when the thumb lifts.
- **AI:** `wants_attack` held.

**AI** (`AIController` + `AttackState._bow_exchange`):
- **Draw target:** grows with distance (full at 650 px, at least 0.4), and is raised until a ballistic solution exists.
- **Aim:** `bow_aim(enemy)` is the **low-arc** ballistic solution for that draw's speed (`static ballistic_dir(to, speed, g)`), or a 45° lob when even a full draw can't reach. `_publish_aim` rotates the sensors' aim onto it, so the aim error stays.
- **Fire gate:** `bow_shot_ready(enemy)` needs the bow on the arc's aim (`FIRE_DOT_GATE`) and **`arc_clear`**, which samples the trajectory every 0.05 s against solid terrain. It's true only when the arc crosses the enemy's x within 40 px of its height, or meets terrain right at it. So hopeless lobs (an enemy out of reach) never fire. `ranged_shot_ready` routes charged weapons here.
- **Drawing and loosing:** AttackState draws while the shot is good, keeps holding until the draw reaches the target, then lets go on a tick the shot is still good, marked with `bow_release_ok`. Any other let-go of a draw (a state change, the hazard escape) is **cancelled** by the controller instead of wasting an arrow.
- **Known gap:** `los_blocked()` (hand the fight back to ApproachEnemy) still uses the straight 20 px lane. An arc over a low wall can be clear while the lane is blocked, and then the AI walks around anyway.

**Probe:** `Tools/bow_probe.gd` checks:
- the wiring
- the draw: the drawn sprite, the ratio tracks held time and caps at 1, and one glint at full draw
- loosing: speed and power at full draw, the quick tap slower and weaker, durability, the cooldown blocking a redraw
- flight: arrows fall and point where they fly
- a full-draw hit's damage and its credit
- `cancel_draw` and a drop mid-draw fire nothing
- the player's hold-and-release
- the AI: the ballistic solution lands on a flat target, out of reach has no solution, no arrows at an unreachable enemy, and hits on a frozen enemy at about 260 and 470 px

## B3 Staff as built (2026-11-29)

- **Art:** `weapon_staff.png`, baked rotated to point right with the flame head at the muzzle. `staff_orb.png` is generated: a white disc dimming toward the rim, with an ink outline.
- **`Staff.gd extends RangedWeapon`:** the gun path as is. Everything else comes from the registry entry:
  - stats: 24 damage, 0.9 s cooldown, 8 charges, knockback 700
  - flight: 380 px/s for 0.9 s, about 340 px
  - the orb: `projectile_texture` = the orb, `projectile_radius` 13 (a round hit area instead of the bolt's 20×7 box), `projectile_tint_team` (the orb takes the caster's colour; the ink outline stays dark under the tint)
- **`Projectile.start`** swaps in its own `CircleShape2D` when `projectile_radius > 0`, because the scene's box is shared by every bolt. Pistol and Rifle bolts are unchanged.
- **AI:** none needed. It fights with it like a gun (straight 20 px lane, muzzle gate), and the short range makes it stand closer.

## B4 Hammer smash as built (2026-11-29)

- **Overhead swing** (`Hammer.gd` overrides Sword's follow transform):
  - **wind-up:** up to 100° above the aim over the first 35% of the 0.3 s window, easing out
  - **slam:** down past the aim to 25° below, easing in
  - "Up" is against the facing (`swing_angle(t)`).
  - The blade still crosses the aim on the way down, so the reach / `can_hit` model holds. The roster probe's "one swing at the edge of reach lands one hit" passes unchanged.
- **The smash** happens once per swing, at 85% of the window, if the hammer head (`HEAD_LOCAL`) is within 48 px of solid ground below it:
  - **Shockwave:** a 220 × 70 px box along that ground hits every fighter in it for 40% of the damage (13.6), with a pop up and away (55% knockback). It never hits the swinger, its teammates, or anyone the blade already hit this swing.
  - **Feel:** `HitFeel.on_smash` makes a full-strength dust burst both ways along the ground, and a camera kick for the player's smash. `AudioManager.play_smash` is the heavy punch at pitch 0.55.
  - **Nothing happens** when the slam ends in the air. Swinging level or downward slams the ground; aiming well up doesn't.
- **AI:** unchanged. It swings on `can_hit`, and the smash is a bonus.

**Probe:** `Tools/staff_hammer_probe.gd` checks:
- **Staff:** the orb (art, team tint, round radius, slow and straight), its hit damage, pistol bolts unchanged, and an AI caster's hit.
- **Hammer:** the overhead arc (above, then past the aim).
- **Smash:**
  - an enemy beside it, out of swing reach, takes exactly the shock share once
  - a far enemy, a teammate and the swinger take nothing
  - ground dust, and the camera kick only for the player
  - a blade-hit victim isn't hit twice
  - a mid-air slam does nothing
