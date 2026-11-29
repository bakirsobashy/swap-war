extends Node

## The weapon registry: every archetype's stats, scene and card art, in one
## place. Weapon scenes read their stats by name; WeaponSpawner spawns from
## get_scene(); the CHOOSE WEAPONS panel lists get_names(). Adding a weapon =
## one _register() entry (plus its scene).

## Stats shown on the weapon cards, in card order (keys for get_stat()).
const CARD_STATS: Array[StringName] = [
	&"damage", &"attack_speed", &"critical_chance", &"durability", &"knockback", &"range",
]

var _data: Dictionary = {}       # String -> WeaponData
var _order: Array[String] = []   # registration order (card + spawn order)
var _scene_paths: Dictionary = {} # String -> scene path
var _scenes: Dictionary = {}     # String -> PackedScene (loaded on first use)


func _ready() -> void:
	_register_all()


func get_data(name: String) -> WeaponData:
	return _data.get(name, null)


## Every registered weapon name, in registration order.
func get_names() -> Array[String]:
	return _order.duplicate()


func get_scene(name: String) -> PackedScene:
	if not _scenes.has(name) and _scene_paths.has(name):
		_scenes[name] = load(_scene_paths[name]) as PackedScene
	return _scenes.get(name, null)


## Card art (the weapon's own sprite texture).
func get_icon(name: String) -> Texture2D:
	var d := get_data(name)
	return d.texture if d else null


## Reach in px: melee = thrust distance, ranged = projectile travel.
func get_range(name: String) -> float:
	var d := get_data(name)
	if d == null:
		return 0.0
	if d.category == "ranged":
		return d.projectile_speed * d.projectile_lifetime
	return d.attack_thrust_distance


## One CARD_STATS value: damage, attack_speed (attacks/s), critical_chance
## (0..1), durability (hits), knockback, range (px).
func get_stat(name: String, stat: StringName) -> float:
	var d := get_data(name)
	if d == null:
		return 0.0
	match stat:
		&"damage": return d.damage
		&"attack_speed": return 1.0 / d.attack_cooldown if d.attack_cooldown > 0.0 else 0.0
		&"critical_chance": return d.critical_chance
		&"durability": return float(d.durability)
		&"knockback": return d.knockback
		&"range": return get_range(name)
	return 0.0


## Best value of a stat (the cards' bars scale to it) — across all weapons,
## or only one category ("melee" / "ranged") when given.
func get_stat_max(stat: StringName, category: String = "") -> float:
	var best := 0.0
	for name in _order:
		if not category.is_empty() and get_data(name).category != category:
			continue
		best = maxf(best, get_stat(name, stat))
	return best


func _register_all() -> void:
	# Melee: Sword
	_register({
		"weapon_name": "Sword",
		"scene": "res://Scenes/Weapons/Sword.tscn",
		"icon": "res://Assets/PNG/Default/item_sword.png",
		"category": "melee",
		"damage": 22.0,
		"attack_cooldown": 0.5,
		"critical_chance": 0.10,
		"durability": 20,
		"knockback": 400.0,
		"attack_thrust_distance": 32.0,
		"attack_thrust_duration": 0.20,
		"slash_arc_degrees": 45.0,
		"follow_offset": Vector2(24.0, -4.0),
	})

	# Melee: Spear
	_register({
		"weapon_name": "Spear",
		"scene": "res://Scenes/Weapons/Spear.tscn",
		"icon": "res://Assets/PNG/Default/item_spear.png",
		"category": "melee",
		"damage": 20.0,
		"attack_cooldown": 0.6,
		"critical_chance": 0.15,
		"durability": 15,
		"knockback": 350.0,
		"attack_thrust_distance": 48.0,
		"attack_thrust_duration": 0.18,
		"follow_offset": Vector2(30.0, -4.0),
	})

	# Melee: Fork
	_register({
		"weapon_name": "Fork",
		"scene": "res://Scenes/Weapons/Fork.tscn",
		"icon": "res://Assets/PNG/Default/item_rod.png",
		"category": "melee",
		"damage": 17.0,
		"attack_cooldown": 0.4,
		"critical_chance": 0.12,
		"durability": 12,
		"knockback": 320.0,
		"attack_thrust_distance": 40.0,
		"attack_thrust_duration": 0.16,
		"follow_offset": Vector2(28.0, -4.0),
	})

	# --- New weapon pack, Phase A (docs/godot-prompter/plans/new-weapons.md).
	# Registry-only: Sword's slash or Spear's thrust with new art and stats.
	# Starting numbers, relative to the Sword; the balance pass tunes them.
	# attack_thrust_distance is the card's Range for melee (and the Pole's
	# real thrust); reach in play comes from each HitBox.

	# Melee: Dagger — quick, short, weak, lasts.
	_register({
		"weapon_name": "Dagger",
		"scene": "res://Scenes/Weapons/Dagger.tscn",
		"icon": "res://Assets/PNG/Weapons/weapon_dagger.png",
		"category": "melee",
		"damage": 10.0,
		"attack_cooldown": 0.25,
		"critical_chance": 0.15,
		"durability": 30,
		"knockback": 180.0,
		"attack_thrust_distance": 22.0,
		"attack_thrust_duration": 0.12,
		"slash_arc_degrees": 35.0,
		"follow_offset": Vector2(20.0, -4.0),
	})

	# Melee: Longsword — slower, heavier, longer, a wider arc.
	_register({
		"weapon_name": "Longsword",
		"scene": "res://Scenes/Weapons/Longsword.tscn",
		"icon": "res://Assets/PNG/Weapons/weapon_longsword.png",
		"category": "melee",
		"damage": 30.0,
		"attack_cooldown": 0.75,
		"critical_chance": 0.10,
		"durability": 16,
		"knockback": 520.0,
		"attack_thrust_distance": 44.0,
		"attack_thrust_duration": 0.26,
		"slash_arc_degrees": 70.0,
		"follow_offset": Vector2(26.0, -4.0),
	})

	# Melee: Axe — hits hard, crits often, wears out fast.
	_register({
		"weapon_name": "Axe",
		"scene": "res://Scenes/Weapons/Axe.tscn",
		"icon": "res://Assets/PNG/Weapons/weapon_axe.png",
		"category": "melee",
		"damage": 28.0,
		"attack_cooldown": 0.7,
		"critical_chance": 0.20,
		"durability": 12,
		"knockback": 480.0,
		"attack_thrust_distance": 34.0,
		"attack_thrust_duration": 0.24,
		"slash_arc_degrees": 60.0,
		"follow_offset": Vector2(24.0, -4.0),
	})

	# Melee: Hammer — slow, huge damage and knockback, few swings.
	_register({
		"weapon_name": "Hammer",
		"scene": "res://Scenes/Weapons/Hammer.tscn",
		"icon": "res://Assets/PNG/Weapons/weapon_hammer.png",
		"category": "melee",
		"damage": 34.0,
		"attack_cooldown": 0.95,
		"critical_chance": 0.05,
		"durability": 8,
		"knockback": 800.0,
		"attack_thrust_distance": 36.0,
		"attack_thrust_duration": 0.30,
		"slash_arc_degrees": 90.0,
		"follow_offset": Vector2(24.0, -4.0),
	})

	# Melee: Pole — the shove stick: a long thrust that barely hurts and
	# knocks people a long way (into the spikes, off a ledge).
	_register({
		"weapon_name": "Pole",
		"scene": "res://Scenes/Weapons/Pole.tscn",
		"icon": "res://Assets/PNG/Weapons/weapon_pole.png",
		"category": "melee",
		"damage": 8.0,
		"attack_cooldown": 0.5,
		"critical_chance": 0.0,
		"durability": 25,
		"knockback": 700.0,
		"attack_thrust_distance": 56.0,
		"attack_thrust_duration": 0.20,
		"follow_offset": Vector2(30.0, -4.0),
	})

	# Melee: Throwing Axe (new-weapons plan B1) — built to be thrown: a weak
	# swing, a strong fast throw (any weapon can be thrown; this one is made
	# for it, and the AI throws it from range).
	_register({
		"weapon_name": "Throwing Axe",
		"scene": "res://Scenes/Weapons/ThrowingAxe.tscn",
		"icon": "res://Assets/PNG/Weapons/weapon_axe_blades.png",
		"category": "melee",
		"damage": 9.0,
		"attack_cooldown": 0.5,
		"critical_chance": 0.15,
		"durability": 10,
		"knockback": 300.0,
		"attack_thrust_distance": 30.0,
		"attack_thrust_duration": 0.2,
		"slash_arc_degrees": 50.0,
		"follow_offset": Vector2(22.0, -4.0),
		"throw_damage": 36.0,
		"throw_speed_mult": 1.25,
		"prefers_throw": true,
	})

	# Ranged: Bow (new-weapons plan B2) — charged: hold to draw, release to
	# loose an arrow that arcs under gravity. damage / speed are a FULL draw;
	# a quick tap fires at min_draw_share damage. Durability = arrows.
	_register({
		"weapon_name": "Bow",
		"scene": "res://Scenes/Weapons/Bow.tscn",
		"icon": "res://Assets/PNG/Weapons/weapon_bow_drawn.png",
		"category": "ranged",
		"damage": 30.0,
		"attack_cooldown": 0.3,
		"critical_chance": 0.15,
		"durability": 12,
		"knockback": 320.0,
		"attack_thrust_distance": 0.0,
		"attack_thrust_duration": 0.0,
		"projectile_speed": 1100.0,
		"projectile_lifetime": 1.3,
		"follow_offset": Vector2(16.0, -4.0),
		"projectile_texture": "res://Assets/PNG/Weapons/weapon_arrow.png",
		"projectile_gravity": 900.0,
		"draw_time": 0.8,
		"min_draw_share": 0.3,
	})

	# Ranged: Staff (new-weapons plan B3) — a magic orb: slow, big, short
	# range, hard shove. Few charges. The orb is tinted in the caster's
	# colour.
	_register({
		"weapon_name": "Staff",
		"scene": "res://Scenes/Weapons/Staff.tscn",
		"icon": "res://Assets/PNG/Weapons/weapon_staff.png",
		"category": "ranged",
		"damage": 24.0,
		"attack_cooldown": 0.9,
		"critical_chance": 0.10,
		"durability": 8,
		"knockback": 700.0,
		"attack_thrust_distance": 0.0,
		"attack_thrust_duration": 0.0,
		"projectile_speed": 380.0,
		"projectile_lifetime": 0.9,
		"follow_offset": Vector2(20.0, -4.0),
		"projectile_texture": "res://Assets/PNG/Weapons/staff_orb.png",
		"projectile_radius": 13.0,
		"projectile_tint_team": true,
	})

	# Ranged: Pistol
	_register({
		"weapon_name": "Pistol",
		"scene": "res://Scenes/Weapons/Pistol.tscn",
		"icon": "res://Assets/PNG/Default/item_gun.png",
		"category": "ranged",
		"damage": 15.0,
		"attack_cooldown": 0.35,
		"critical_chance": 0.08,
		"durability": 10,
		"knockback": 150.0,
		"attack_thrust_distance": 0.0,
		"attack_thrust_duration": 0.0,
		"projectile_speed": 550.0,
		"projectile_lifetime": 1.0,
		"follow_offset": Vector2(18.0, -4.0),
	})

	# Ranged: Rifle
	_register({
		"weapon_name": "Rifle",
		"scene": "res://Scenes/Weapons/Rifle.tscn",
		"icon": "res://Assets/PNG/Default/item_blaster.png",
		"category": "ranged",
		"damage": 22.0,
		"attack_cooldown": 0.25,
		"critical_chance": 0.12,
		"durability": 18,
		"knockback": 200.0,
		"attack_thrust_distance": 0.0,
		"attack_thrust_duration": 0.0,
		"projectile_speed": 900.0,
		"projectile_lifetime": 1.0,
		"follow_offset": Vector2(22.0, -4.0),
	})


func _register(values: Dictionary) -> void:
	var d := WeaponData.new()
	d.weapon_name = values["weapon_name"]
	d.category = values["category"]
	d.damage = values["damage"]
	d.attack_cooldown = values["attack_cooldown"]
	d.critical_chance = values["critical_chance"]
	d.durability = values["durability"]
	d.knockback = values["knockback"]
	d.attack_thrust_distance = values["attack_thrust_distance"]
	d.attack_thrust_duration = values["attack_thrust_duration"]
	if values.has("slash_arc_degrees"):
		d.slash_arc_degrees = values["slash_arc_degrees"]
	if values.has("projectile_speed"):
		d.projectile_speed = values["projectile_speed"]
		d.projectile_lifetime = values["projectile_lifetime"]
	if values.has("follow_offset"):
		d.follow_offset = values["follow_offset"]
	if values.has("throw_damage"):
		d.throw_damage = values["throw_damage"]
	if values.has("throw_speed_mult"):
		d.throw_speed_mult = values["throw_speed_mult"]
	if values.has("prefers_throw"):
		d.prefers_throw = values["prefers_throw"]
	if values.has("projectile_texture"):
		d.projectile_texture = load(values["projectile_texture"]) as Texture2D
	if values.has("projectile_gravity"):
		d.projectile_gravity = values["projectile_gravity"]
	if values.has("projectile_radius"):
		d.projectile_radius = values["projectile_radius"]
	if values.has("projectile_tint_team"):
		d.projectile_tint_team = values["projectile_tint_team"]
	if values.has("draw_time"):
		d.draw_time = values["draw_time"]
	if values.has("min_draw_share"):
		d.min_draw_share = values["min_draw_share"]
	d.texture = load(values["icon"]) as Texture2D
	_data[d.weapon_name] = d
	_order.append(d.weapon_name)
	_scene_paths[d.weapon_name] = values["scene"]
