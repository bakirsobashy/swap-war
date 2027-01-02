class_name WeaponBase
extends RigidBody2D

## The fixed stats for this weapon archetype.
var _data: WeaponData = null

## Current remaining uses. For melee this is successful hits; for ranged it is magazine shots.
var current_durability: int = 0

## Archetype name used as the key into WeaponDatabase. Subclasses must set this.
var weapon_name: String = ""

var _holder: RigidBody2D = null
## Held state, tracked explicitly: a holder freed without dropping leaves
## _holder pointing at a freed instance, and Godot 4.7.1 compares that EQUAL
## to null — so `_holder != null` reads "not held" before the release runs.
var _held: bool = false
var _socket: Node2D = null
var _target_facing: float = 1.0

## Earliest time (MatchClock msec) the weapon may be picked up again. Stamped on drop so a
## freshly dropped weapon is not instantly re-grabbed while it is still inside
## the dropper's PickupArea.
var _pickup_allowed_at_msec: int = 0

const PICKUP_DELAY_SEC := 0.5

## Landing puff (HitFeel.on_weapon_landed): the downward speed of the last
## physics step this free weapon spent touching nothing.
var _air_speed: float = 0.0
## Seconds until this weapon's next pickable glint (HitFeel.on_weapon_glint).
var _glint_timer: float = 0.0

## --- Throwing (new-weapons plan B1) -----------------------------------------
## Drop_Weapon (E / the DROP touch button) throws the held weapon along the
## aim. While the throw is live the weapon also collides with actors; the
## first one it hits (never the thrower, never the thrower's team) takes
## damage scaled by the impact speed and capped, credited to the thrower.
## The throw ends on that hit, on touching the world, when it slows down or
## after THROW_MAX_SECONDS — then it is an ordinary ground weapon again.
## Deaths, breaks and despawns still drop gently (drop()): they aren't
## attacks.
const THROW_SPEED := 850.0             # px/s along the aim (x WeaponData.throw_speed_mult)
const THROW_LIFT := 120.0              # px/s upward bias: flat throws dip less
const THROW_INHERIT := 0.3             # share of the thrower's own velocity
const THROW_SPIN := 16.0               # rad/s
const THROW_MAX_SECONDS := 1.6
## Impact speed (px/s) for any damage / for full damage.
const THROW_MIN_DAMAGE_SPEED := 260.0
const THROW_FULL_DAMAGE_SPEED := 750.0
## Below full speed the damage scales down to this share.
const THROW_MIN_DAMAGE_SHARE := 0.35
## One throw never deals more than this (crit included): no one-shot throws.
const THROW_DAMAGE_CAP := 45.0
## Thrown hits push this share of the weapon's knockback.
const THROW_KNOCKBACK_SHARE := 0.7
## The throw leaves the hand this far along the aim.
const THROW_RELEASE_OFFSET := 10.0
## The first ms of a throw can't end it for being slow (launch is deferred).
const THROW_GRACE_MSEC := 120

var _thrown: bool = false
## The thrower (untyped: it can be freed while the weapon flies).
var _thrown_by = null
var _thrown_until_msec: int = 0
## Speed of the last physics step spent touching nothing — the impact speed,
## read before the collision response slows the weapon.
var _flight_speed: float = 0.0

const GROUND_MASK: int = CollisionConfig.MASK_GROUND_WEAPON  # World + Weapons: ground weapons collide with level and each other.
const HELD_MASK: int = CollisionConfig.LAYER_WORLD | CollisionConfig.LAYER_ACTORS  # World + other actors: held weapons physically shove actors (no damage — melee hits come from the HitBox during a swing). The holder is excluded via collision exception; other weapons are never touched.
const GROUND_LAYER: int = CollisionConfig.LAYER_WEAPONS  # Layer 4 (Weapons), same as the weapon scenes.
const HELD_LAYER: int = CollisionConfig.LAYER_HELD_WEAPONS  # Layer 6 (HeldWeapons)


func _ready() -> void:
	add_to_group("weapons")
	if Engine.is_editor_hint():
		return
	_data = WeaponDatabase.get_data(weapon_name)
	if _data:
		current_durability = _data.durability
	else:
		push_error("WeaponBase: no WeaponData for '%s'" % weapon_name)

	contact_monitor = true
	max_contacts_reported = 4
	body_entered.connect(_on_body_entered)

	# Weapons that are not held should not physically block actors.
	if not is_held():
		collision_mask = GROUND_MASK

	WeaponSpawner.register_weapon()
	tree_exiting.connect(_on_tree_exiting)
	_glint_timer = HitFeel.next_glint_delay() if HitFeel else 3.0


## Landing detection for the dust puff, free weapons only: falling with no
## contact records the speed; the first step that touches something reports
## it (HitFeel filters by speed, so resting and rolling contacts stay quiet).
## While thrown it also tracks the flight speed and ends the throw on
## anything that isn't an actor (actor hits end it in _on_body_entered), on
## slowing down, or on the time cap.
func _integrate_forces(state: PhysicsDirectBodyState2D) -> void:
	if _held:
		_air_speed = 0.0
		return
	if _thrown:
		_track_throw(state)
	if state.get_contact_count() == 0:
		_air_speed = maxf(state.linear_velocity.y, 0.0)
		return
	if _air_speed > 0.0:
		var speed := _air_speed
		_air_speed = 0.0
		if HitFeel:
			HitFeel.on_weapon_landed(self, speed, state.get_contact_local_position(0))


## Pickable glint: a twinkle every few seconds while the weapon lies free,
## at rest, and can be picked up right now (never during a fresh drop's
## pickup cooldown — the glint says "grab me").
func _process(delta: float) -> void:
	if _held or not visible or not can_be_picked_up():
		return
	if linear_velocity.length() > (HitFeel.TUNING["glint_rest_speed"] if HitFeel else 40.0):
		return
	_glint_timer -= delta
	if _glint_timer <= 0.0:
		_glint_timer = HitFeel.next_glint_delay() if HitFeel else 3.0
		if HitFeel:
			HitFeel.on_weapon_glint(self)


func _on_tree_exiting() -> void:
	WeaponSpawner.unregister_weapon()


## Override in subclass.
func attack() -> void:
	push_warning("WeaponBase.attack() called on abstract weapon")


## Override in subclass.
func is_attacking() -> bool:
	return false


## Would an attack launched now hit `target`? MeleeWeapon answers it; guns
## have their own gate (AIController.ranged_shot_ready).
func can_hit(_target: Node2D) -> bool:
	return false


func is_held() -> bool:
	return _held


## Drop the weapon if currently held, then remove it from the world.
## Used by the death plane / kill zone when a weapon falls off the map.
func remove_from_world() -> void:
	if _holder:
		var holder_weapon := _holder.get_node_or_null("WeaponHolder") as WeaponHolder
		if holder_weapon and holder_weapon.current_weapon == self:
			holder_weapon.drop_weapon()
	queue_free()


func is_broken() -> bool:
	return current_durability <= 0


func is_ranged() -> bool:
	return _data != null and _data.category == "ranged"


## The range at which the AI should consider itself able to attack.
## MeleeWeapon overrides it with the swing's real reach.
func get_attack_range() -> float:
	if _data == null:
		return 0.0
	if is_ranged():
		return _data.projectile_speed * _data.projectile_lifetime * 0.8
	return _data.attack_thrust_distance


func can_be_picked_up() -> bool:
	return not _held and not _thrown and MatchClock.now_msec() >= _pickup_allowed_at_msec


## Mid-throw (can hurt whoever it hits).
func is_thrown() -> bool:
	return _thrown


## Built to be thrown (the AI throws it from range).
func prefers_throw() -> bool:
	return _data != null and _data.prefers_throw


## Throw the held weapon along `aim` (WeaponHolder.throw_weapon, from the
## Drop_Weapon input). Same release as drop() — the holder lets go, the
## pickup delay starts — but launched hard along the aim, spinning, with the
## throw window open.
func throw(aim: Vector2) -> void:
	if not _held:
		return
	var thrower := _holder
	var dir := aim.normalized() if not aim.is_zero_approx() else Vector2(_target_facing, 0.0)
	var speed := THROW_SPEED * (_data.throw_speed_mult if _data else 1.0)
	var velocity := dir * speed + Vector2(0.0, -THROW_LIFT)
	if is_instance_valid(thrower):
		velocity += thrower.linear_velocity * THROW_INHERIT
	var spin_side := signf(dir.x) if absf(dir.x) > 0.01 else _target_facing
	_held = false
	_holder = null
	_socket = null
	_pickup_allowed_at_msec = MatchClock.now_msec() + int(PICKUP_DELAY_SEC * 1000.0)
	_thrown = true
	_thrown_by = thrower
	_thrown_until_msec = MatchClock.now_msec() + int(THROW_MAX_SECONDS * 1000.0)
	_flight_speed = velocity.length()
	scale = Vector2.ONE
	gravity_scale = 1.0
	collision_layer = GROUND_LAYER
	# Thrown: actors too, so the hit registers (body_entered). The thrower is
	# kept out through the collision exception until the throw ends.
	collision_mask = GROUND_MASK | CollisionConfig.LAYER_ACTORS
	call_deferred("_do_throw", velocity, spin_side * THROW_SPIN, dir)


func _do_throw(velocity: Vector2, spin: float, dir: Vector2) -> void:
	_bring_back_through_wall(_thrown_by)
	global_position += dir * THROW_RELEASE_OFFSET
	freeze = false
	lock_rotation = false
	linear_velocity = velocity
	angular_velocity = spin


func _track_throw(state: PhysicsDirectBodyState2D) -> void:
	var speed := state.linear_velocity.length()
	if state.get_contact_count() == 0:
		_flight_speed = speed
	else:
		for i in state.get_contact_count():
			var other := state.get_contact_collider_object(i)
			if not (other is Node and _health_of(other) != null):
				call_deferred("_end_throw")   # the world (or another weapon)
				return
	# The launch velocity lands via a deferred call: give the first steps a
	# grace before "slowed down" can end the throw.
	var since := MatchClock.now_msec() - (_thrown_until_msec - int(THROW_MAX_SECONDS * 1000.0))
	if (since > THROW_GRACE_MSEC and speed < THROW_MIN_DAMAGE_SPEED * 0.5) \
			or MatchClock.now_msec() >= _thrown_until_msec:
		call_deferred("_end_throw")


## Back to an ordinary ground weapon: world-only collisions, the thrower no
## longer excluded.
func _end_throw() -> void:
	if not _thrown:
		return
	_thrown = false
	collision_mask = GROUND_MASK
	if is_instance_valid(_thrown_by):
		remove_collision_exception_with(_thrown_by)
	_thrown_by = null


## Impact damage for a thrown hit at `speed`: the weapon's throw damage,
## scaled down below full speed (none under the minimum), crit x1.5, capped.
func throw_damage_at(speed: float, is_critical: bool = false) -> float:
	if _data == null or speed < THROW_MIN_DAMAGE_SPEED:
		return 0.0
	var t := clampf((speed - THROW_MIN_DAMAGE_SPEED) / (THROW_FULL_DAMAGE_SPEED - THROW_MIN_DAMAGE_SPEED), 0.0, 1.0)
	var dmg := _data.get_throw_damage() * lerpf(THROW_MIN_DAMAGE_SHARE, 1.0, t)
	if is_critical:
		dmg *= 1.5
	return minf(dmg, THROW_DAMAGE_CAP)


## A thrown weapon striking an actor: one hit per throw, never the thrower
## or its teammates, credited to the thrower (kill + score attribution).
func _thrown_hit(body: Node) -> void:
	var thrower = _thrown_by if is_instance_valid(_thrown_by) else null
	if body == thrower:
		return
	var health := _health_of(body)
	if health == null:
		return
	call_deferred("_end_throw")
	if thrower != null and TeamMember.is_same_team(thrower, body):
		return
	var is_critical := _data != null and randf() < _data.critical_chance
	var dmg := throw_damage_at(_flight_speed, is_critical)
	if dmg <= 0.0:
		return
	var dir := linear_velocity.normalized() if linear_velocity.length() > 1.0 else Vector2(_target_facing, 0.0)
	if not health.take_damage(dmg, thrower, dir, is_critical):
		return
	if body.has_method("apply_knockback") and _data:
		body.apply_knockback(dir * _data.knockback * THROW_KNOCKBACK_SHARE)
	_lose_durability(1)


func _health_of(body) -> Node:
	if not is_instance_valid(body) or not body is Node:
		return null
	return body.get_node_or_null("Components/Health")


func pick_up(holder: RigidBody2D, socket: Node2D) -> void:
	if _held or MatchClock.now_msec() < _pickup_allowed_at_msec:
		return

	_held = true
	_holder = holder
	_socket = socket
	_target_facing = _get_holder_facing()

	add_collision_exception_with(holder)
	collision_layer = HELD_LAYER
	collision_mask = HELD_MASK

	gravity_scale = 0.0
	set_deferred("freeze_mode", RigidBody2D.FREEZE_MODE_KINEMATIC)
	set_deferred("freeze", true)
	set_deferred("lock_rotation", false)

	_update_follow_transform()


func drop() -> void:
	var throw_velocity := Vector2.ZERO
	var cached_holder := _holder
	if cached_holder:
		throw_velocity = cached_holder.linear_velocity * 0.5
		throw_velocity += Vector2(_target_facing * 100.0, -80.0)

	_held = false
	_holder = null
	_socket = null
	# Nobody (including the dropper) may re-pick this weapon until the delay
	# passes — it is still inside the dropper's PickupArea at this moment.
	_pickup_allowed_at_msec = MatchClock.now_msec() + int(PICKUP_DELAY_SEC * 1000.0)

	# Reset to a neutral dropped appearance so it doesn't keep the held orientation/scale.
	scale = Vector2.ONE
	rotation = randf_range(-0.2, 0.2)
	gravity_scale = 1.0

	# Return to ground layer/mask immediately so the weapon doesn't keep
	# interacting with actors or other held weapons for even one frame.
	collision_layer = GROUND_LAYER
	collision_mask = GROUND_MASK

	# Apply all physics-affecting changes together in one deferred call to avoid
	# one-frame state mixes (kinematic + gravity, frozen + velocity, etc.).
	call_deferred("_do_drop", cached_holder, throw_velocity)


func _do_drop(holder: RigidBody2D, throw_velocity: Vector2) -> void:
	_bring_back_through_wall(holder)
	if is_instance_valid(holder):
		remove_collision_exception_with(holder)

	# Pop the weapon a little away from the actor so it doesn't start overlapping.
	global_position += Vector2(_target_facing * 8.0, -4.0)

	collision_layer = GROUND_LAYER
	collision_mask = GROUND_MASK
	freeze = false
	lock_rotation = false
	linear_velocity = throw_velocity
	angular_velocity = _target_facing * -2.0


## A long weapon pokes through the wall its holder stands at. Let go there, it
## would land behind the wall, where nobody can fetch it.
func _bring_back_through_wall(holder) -> void:
	if not is_instance_valid(holder) or not is_inside_tree():
		return
	var ray := PhysicsRayQueryParameters2D.create(
			holder.global_position, global_position, CollisionConfig.LAYER_WORLD)
	if not get_world_2d().direct_space_state.intersect_ray(ray).is_empty():
		global_position = holder.global_position


func set_facing(facing: float) -> void:
	_target_facing = sign(facing)
	if _target_facing == 0.0:
		_target_facing = 1.0


## Marker used to place the actor's held hand on the weapon.
func get_hand_socket() -> Node2D:
	return get_node_or_null("Visuals/HandSocket")


## Rest rotation of the weapon relative to the actor's weapon socket.
func _local_weapon_rotation() -> float:
	return deg_to_rad(90.0)


## Where an attack launched right now would go (the AI's fire gate reads it).
## RangedWeapon overrides it with the muzzle, which lags the holder's aim.
func get_fire_direction() -> Vector2:
	return _get_aim_direction()


## Where the weapon is currently aiming.
func _get_aim_direction() -> Vector2:
	if _holder and "aim_direction" in _holder:
		return _holder.aim_direction
	return Vector2(_target_facing, 0.0)


## Called when the weapon body physically contacts another body. Only a
## THROWN weapon damages through it (melee uses its HitBox, only while
## swinging; a held weapon's shove deals nothing).
func _on_body_entered(body: Node) -> void:
	if _thrown:
		_thrown_hit(body)


func _physics_process(_delta: float) -> void:
	if not _has_live_holder():
		return
	_update_follow_transform()


## True while held by a holder that still exists. Every _physics_process
## override (MeleeWeapon, RangedWeapon) and any other path that touches
## _holder gates on this instead of a bare `if not _holder`.
func _has_live_holder() -> bool:
	if not _held:
		return false
	if not is_instance_valid(_holder):
		# The holder left the tree without dropping (match restart frees
		# armed actors mid-hold). Gate on _held, never on _holder: the freed
		# reference compares equal to null, so `if not _holder` returned here
		# without releasing and left an unpickable frozen phantom on the
		# field. Release before touching the freed socket.
		call_deferred("_release_from_lost_holder")
		return false
	return true


## Release to normal ground state when the holder was freed without dropping.
## Health.die drops properly; this is the abrupt-free path (restart, teardown).
## Deferred from _has_live_holder so the physics-affecting state changes apply
## outside any physics callback — same discipline as drop()'s _do_drop.
func _release_from_lost_holder() -> void:
	_held = false
	_holder = null
	_socket = null
	scale = Vector2.ONE
	rotation = 0.0
	gravity_scale = 1.0
	collision_layer = GROUND_LAYER
	collision_mask = GROUND_MASK
	freeze = false
	lock_rotation = false


func _update_follow_transform() -> void:
	if not _holder or not _socket:
		return

	var socket_pos := _socket.global_position
	var socket_rot := _socket.global_rotation

	var hand_socket := get_hand_socket()
	var hand_offset := Vector2.ZERO
	if hand_socket:
		hand_offset = -hand_socket.position.rotated(_local_weapon_rotation())

	var offset := _current_follow_offset().rotated(socket_rot)
	var target_pos := socket_pos + offset + hand_offset.rotated(socket_rot)

	global_position = target_pos
	global_rotation = socket_rot + _local_weapon_rotation()

	# Only ranged weapons flip scale when facing left; melee stays unchanged.
	if self is RangedWeapon:
		scale = Vector2(1.0,_target_facing)


## Override in subclasses to add attack offsets (thrust, slash, etc.).
func _current_follow_offset() -> Vector2:
	return _data.follow_offset if _data != null else Vector2(24.0, -4.0)


func _get_holder_facing() -> float:
	if "facing_direction" in _holder:
		return sign(_holder.facing_direction)
	return sign(_holder.linear_velocity.x) if abs(_holder.linear_velocity.x) > 10.0 else 1.0


func _lose_durability(amount: int) -> void:
	current_durability -= amount
	if current_durability <= 0:
		_break_weapon()


func _break_weapon() -> void:
	# Shatter + break sound before anything moves: the effect copies the
	# sprite where it is now, and this node frees at the end of the frame.
	var holder = _holder if _held and is_instance_valid(_holder) else null
	if HitFeel:
		HitFeel.on_weapon_break(self, holder)
	if AudioManager:
		# A free weapon breaking has no AI to blame: play it full volume.
		var involves_player: bool = holder == null or ("is_player" in holder and bool(holder.is_player))
		AudioManager.play_weapon_break(involves_player)
	if _holder:
		var holder_weapon := _holder.get_node_or_null("WeaponHolder")
		if holder_weapon:
			holder_weapon.drop_weapon()
	queue_free()
