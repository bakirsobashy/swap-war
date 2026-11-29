# Plan: the new weapon sprites (`Assets/new_items/`)

**Status:** planned, not implemented. **Date:** 2026-11-29.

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
