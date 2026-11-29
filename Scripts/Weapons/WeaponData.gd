class_name WeaponData
extends Resource

## Unique weapon archetype name used as the database key.
@export var weapon_name: String = ""

## "melee" or "ranged".
@export var category: String = "melee"

## Base damage dealt per hit or per projectile.
@export var damage: float = 10.0

## Seconds between attacks / shots.
@export var attack_cooldown: float = 0.5

## 0.0..1.0 chance to deal a critical hit.
@export var critical_chance: float = 0.0

## Number of successful melee hits or ranged shots before the weapon breaks.
@export var durability: int = 10

## Physical knockback applied to RigidBody2D victims.
@export var knockback: float = 300.0

## How far the weapon thrusts forward during a melee attack.
@export var attack_thrust_distance: float = 32.0

## How long the melee attack window lasts.
@export var attack_thrust_duration: float = 0.15

## Total arc (in degrees) for sword slash visuals.
@export var slash_arc_degrees: float = 90.0

## Projectile speed for ranged weapons.
@export var projectile_speed: float = 600.0

## How long a projectile lives before despawning.
@export var projectile_lifetime: float = 1.0

## Held position offset relative to the actor's weapon socket.
@export var follow_offset: Vector2 = Vector2(24.0, -4.0)

## Display texture for the weapon when held / on the ground.
@export var texture: Texture2D = null

## Thrown (new-weapons plan B1): damage at full throw speed, before the
## speed scaling and the cap. Negative = the weapon's normal damage.
@export var throw_damage: float = -1.0

## Thrown: launch speed multiplier on WeaponBase.THROW_SPEED.
@export var throw_speed_mult: float = 1.0

## Built to be thrown (the Throwing Axe): the AI throws it from range
## instead of closing to swing.
@export var prefers_throw: bool = false

## Ranged: the projectile's art (null = the default shot) and gravity
## (px/s², 0 = a straight bolt). The Bow's arrows fall (plan B2).
@export var projectile_texture: Texture2D = null
@export var projectile_gravity: float = 0.0
## Ranged: a round hit area of this radius (px) instead of the default
## bolt's thin box (the Staff's orb, plan B3); 0 = the default.
@export var projectile_radius: float = 0.0
## Ranged: tint the projectile's art in the shooter's team colour (white
## art, ink outline — the Staff's orb).
@export var projectile_tint_team: bool = false

## Charged weapons (the Bow, plan B2): seconds to a full draw; 0 = fires on
## the press like a gun. A quick release still fires, at min_draw_share of
## the damage and MIN_SPEED_SHARE (Bow.gd) of the speed.
@export var draw_time: float = 0.0
@export var min_draw_share: float = 0.3

func is_charged() -> bool:
	return draw_time > 0.0

func get_throw_damage() -> float:
	return throw_damage if throw_damage >= 0.0 else damage
