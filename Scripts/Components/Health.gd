class_name Health
extends Node

const FloatingNumberScene := preload("res://Scenes/UI/FloatingNumber.tscn")
## Seconds of play between a death and the respawn.
const RESPAWN_SECONDS := 1.5

@export var max_health: float = 100.0
@export var invulnerability_duration: float = 1.5

signal health_changed(current: float, max_health: float)
signal died()

var current_health: float = max_health
var _is_dead: bool = false
var _invulnerability_timer: float = 0.0
var _flash_timer: float = 0.0
var _flash_visible: bool = true
var _original_modulate: Color = Color.WHITE
## World direction of the latest landed hit (unit, or zero): aims the kill
## burst and the stain. Reset on respawn.
var _last_hit_dir: Vector2 = Vector2.ZERO

@onready var _actor: RigidBody2D = get_parent().get_parent()
@onready var _health_bar: HealthBar2D = _actor.get_node_or_null("HealthBar2D") as HealthBar2D
@onready var _sprite: Sprite2D = _actor.get_node_or_null("VisualBody/Sprite2D") as Sprite2D

func _ready() -> void:
	# NOT in "actors": only the actor body belongs there (Health in the group
	# made direct arena runs register 8 actors / scoreboard rows).
	current_health = max_health
	health_changed.connect(_on_health_changed)
	died.connect(_on_actor_died)
	if _health_bar:
		_health_bar.set_color(_team_color())
		_update_bar()

## Returns true when the hit landed. Callers skip knockback / durability on
## false (dead, or respawn-invulnerable) — those used to apply regardless.
## hit_dir (the knockback direction) and is_critical feed HitFeel.
func take_damage(amount: float, attacker: Node = null, hit_dir: Vector2 = Vector2.ZERO,
		is_critical: bool = false) -> bool:
	if _is_dead:
		return false
	if _invulnerability_timer > 0.0:
		return false
	current_health -= amount
	current_health = clamp(current_health, 0.0, max_health)
	_last_hit_dir = hit_dir.normalized()
	health_changed.emit(current_health, max_health)
	_spawn_floating_number(amount, is_critical)

	if attacker:
		_record_attacker(attacker)
	# The flash, kick/squash, droplets and impact star all live in HitFeel.
	if HitFeel:
		HitFeel.on_hit(_actor, attacker, amount, _last_hit_dir, is_critical, _team_color())

	if current_health <= 0.0:
		die()
	return true

## Public dead-check for AI targeting and hazards — duck-typed callers (the
## sensors, the state layer) read this instead of the private _is_dead.
func is_dead() -> bool:
	return _is_dead

func _spawn_floating_number(amount: float, is_critical: bool = false) -> void:
	var effects := _actor.get_tree().current_scene.get_node_or_null("Effects")
	if not effects:
		return
	var label := FloatingNumberScene.instantiate() as FloatingNumber
	label.global_position = _actor.global_position + Vector2(randf_range(-10.0, 10.0), -50.0)
	effects.add_child(label)
	label.start(amount, _team_color(), Vector2.UP, is_critical)

func _on_health_changed(current: float, max_health: float) -> void:
	_update_bar(current, max_health)

func _update_bar(current := current_health, max := max_health) -> void:
	if _health_bar:
		_health_bar.update_value(current, max)

func _on_actor_died() -> void:
	_update_bar(0.0, max_health)

## Untyped: the attribution can point at an actor freed since (Play Again).
func _last_attacker():
	var holder := _actor.get_node_or_null("WeaponHolder") as WeaponHolder
	return holder.get_last_attacker() if holder else null

func _record_attacker(attacker: Node) -> void:
	var holder := _actor.get_node_or_null("WeaponHolder") as WeaponHolder
	if holder:
		holder.record_attacker(attacker)

func _process(delta: float) -> void:
	if _invulnerability_timer > 0.0:
		_invulnerability_timer -= delta
		_flash_timer -= delta
		if _flash_timer <= 0.0:
			_flash_timer = 0.1
			_flash_visible = not _flash_visible
			if _sprite:
				_sprite.modulate.a = 0.4 if not _flash_visible else _original_modulate.a
	elif _sprite and _sprite.modulate.a != _original_modulate.a:
		_sprite.modulate.a = _original_modulate.a

## off_map: the KillZone death plane. HitFeel skips the pop and the stain
## (nothing to see where they fell) and splashes at the view's edge instead.
func die(off_map: bool = false) -> void:
	if _is_dead:
		return
	_is_dead = true
	died.emit()

	if AudioManager:
		AudioManager.play_death()
	# Before the hide below: the death pop copies the visible body.
	if HitFeel:
		HitFeel.on_kill(_actor, _last_attacker(), _last_hit_dir, _team_color(), off_map)

	_actor.process_mode = Node.PROCESS_MODE_DISABLED
	_actor.visible = false
	_actor.set_deferred("collision_layer", 0)
	_actor.set_deferred("collision_mask", 0)

	var holder = _actor.get_node_or_null("WeaponHolder")
	if holder and holder.current_weapon:
		holder.drop_weapon(false)  # No auto-pickup: the actor is dead.

	# process_always off: the wait stops with the pause, or a fighter killed
	# just before it came back to life behind the menu.
	await _actor.get_tree().create_timer(RESPAWN_SECONDS, false).timeout
	# If this death ended the round, stay down instead of popping back at a
	# spawn point behind the post-round menu.
	if ArenaManager and ArenaManager.has_method("is_match_over") and ArenaManager.is_match_over():
		return
	_respawn()

## Re-tint the floating bar to the current team (TeamMember calls this on
## every team change — the bar used to stay at its spawn-time green).
func refresh_bar_color() -> void:
	if _health_bar:
		_health_bar.set_color(_team_color())

func _team_color() -> Color:
	var team_member := _actor.get_node_or_null("Components/TeamMember") as TeamMember
	if not team_member:
		return Color.WHITE
	return TeamPalette.color(team_member.team_id)

func _respawn() -> void:
	var spawn_points_node = _actor.get_tree().current_scene.get_node_or_null("World/SpawnPoints")
	var spawn_points: Array[Node] = []
	if spawn_points_node:
		spawn_points = spawn_points_node.get_children().filter(func(n): return n is Marker2D)

	var chosen := Vector2.ZERO
	if spawn_points.size() > 0:
		chosen = (spawn_points.pick_random() as Marker2D).global_position

	_actor.global_position = chosen
	# The visual body froze mid-reaction when the actor was disabled at death.
	var visual := _actor.get_node_or_null("VisualBody")
	if visual and visual.has_method("clear_reaction"):
		visual.clear_reaction()
	# The body kept its death velocity while disabled (a KillZone fall
	# respawned at ~900 px/s downward) — start the new life at rest.
	_actor.linear_velocity = Vector2.ZERO
	_actor.angular_velocity = 0.0
	# ...and forget the fall that killed it: the respawn drop would otherwise
	# land with the old fall speed (a hard-landing dust burst at the spawn).
	if "_air_fall_speed" in _actor:
		_actor._air_fall_speed = 0.0
	# ...and the raft it was riding, or it would drift off with it again.
	if "_ground_speed_x" in _actor:
		_actor._ground_speed_x = 0.0
	current_health = max_health
	_is_dead = false
	_last_hit_dir = Vector2.ZERO

	var holder := _actor.get_node_or_null("WeaponHolder") as WeaponHolder
	if holder:
		holder.clear_attacker()

	_actor.set_deferred("collision_layer", 2)
	_actor.set_deferred("collision_mask", 5)
	_actor.visible = true
	_actor.process_mode = Node.PROCESS_MODE_INHERIT
	_invulnerability_timer = invulnerability_duration
	_original_modulate = _sprite.modulate if _sprite else Color.WHITE
	health_changed.emit(current_health, max_health)
