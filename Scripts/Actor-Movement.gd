extends RigidBody2D

const WeaponBase = preload("res://Scripts/Weapons/WeaponBase.gd")

@export var run_force: float = 1200.0
@export var max_run_speed: float = 300.0
@export var jump_impulse: float = 450.0
@export var air_force_multiplier: float = 0.4
@export var ground_friction: float = 0.88
@export var air_friction: float = 0.92
@export var is_player: bool = false

@export var socket_rotate_speed: float = 4.0
@export var socket_radius: float = 6.0

var _is_grounded: bool = false
## Horizontal speed of the ground the actor stands on, or took off from: 0 on
## the arena, the raft's own speed on a moving platform. Friction and the run
## cap work against it, so standing still means standing still ON the raft, and
## a jump straight up comes back down on it.
var _ground_speed_x: float = 0.0
var _was_grounded: bool = false
var facing_direction: float = 1.0
var aim_direction: Vector2 = Vector2.RIGHT

@onready var ground_check: RayCast2D = $GroundCheck
@onready var weapon_socket: Node2D = $WeaponSocket
@onready var _body_shape: CollisionShape2D = $CollisionShape2D
@onready var _ai_controller: Node = get_node_or_null("AIController")
@onready var _weapon_holder: Node = get_node_or_null("WeaponHolder")

const ONE_WAY_LAYER: int = 3
const DROP_DURATION: float = 0.3

## Hold the last aim-stick direction after the stick is released — a ranged
## weapon keeps its firing lane while the thumb returns to jump. Flip this
## single line to make aim fall back to facing on release instead.
const TOUCH_AIM_HOLD_ON_RELEASE: bool = true

## On a 45-degree stair the run force and gravity cancel out almost exactly: a
## fighter that stopped on a step could not walk on. Pushing uphill below this
## speed (px/s) gravity is taken off, so stairs climb at a steady pace.
const STAIR_CLIMB_SPEED: float = 200.0

var _drop_timer: float = 0.0

## Ground contacts linger a tick or two after liftoff; reading them as a
## landing played the land sound right after every jump (plan 2.1.5).
const JUMP_GROUND_GRACE: float = 0.1
var _jump_grace: float = 0.0

## Knockback launch window: run-speed clamping (300 px/s) used to swallow
## every hit's impulse. While stunned the cap rises and friction is off.
const KNOCKBACK_STUN: float = 0.3
const KNOCKBACK_MAX_SPEED: float = 600.0
var _stun_timer: float = 0.0
var _pending_knockback: Vector2 = Vector2.ZERO

## Fastest downward speed since leaving the ground (px/s): the landing dust
## scales with it (HitFeel.on_land). The landing tick itself has already
## lost most of its fall speed to the contact, so it's tracked in the air.
var _air_fall_speed: float = 0.0

## The arena's touch controls layer, resolved lazily. Kept untyped so the
## duck-typed get_aim_stick_value() call needs no class_name dependency.
var _touch_controls = null
## Last aim direction the right stick produced (held on release when
## TOUCH_AIM_HOLD_ON_RELEASE is on). Zero until the stick is first used.
var _last_stick_aim: Vector2 = Vector2.ZERO

## Timestamps of the most recent REAL mouse, touch and gamepad input. Emulated
## mouse-from-touch events are excluded (they carry the emulation device id),
## so taps on menus never register as mouse activity.
var _last_mouse_msec: int = -1
var _last_touch_msec: int = 0
var _last_pad_msec: int = -1

## A stick has to move this far to count as gamepad activity (resting sticks
## drift and send tiny motion events).
const PAD_ACTIVITY_AXIS: float = 0.35

func _ready() -> void:
	add_to_group("actors")

func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		_last_touch_msec = Time.get_ticks_msec()
	elif event is InputEventMouse and event.device != InputEvent.DEVICE_ID_EMULATION:
		_last_mouse_msec = Time.get_ticks_msec()
	elif event is InputEventJoypadButton:
		_last_pad_msec = Time.get_ticks_msec()
	elif event is InputEventJoypadMotion \
			and absf((event as InputEventJoypadMotion).axis_value) >= PAD_ACTIVITY_AXIS:
		_last_pad_msec = Time.get_ticks_msec()

func _integrate_forces(state: PhysicsDirectBodyState2D) -> void:
	# Capture previous grounded state before this frame's ground check,
	# so landing detection can compare air -> ground across physics steps.
	_was_grounded = _is_grounded
	if _jump_grace > 0.0:
		_jump_grace -= state.step
	if _stun_timer > 0.0:
		_stun_timer -= state.step
	if _pending_knockback != Vector2.ZERO:
		state.apply_central_impulse(_pending_knockback)
		_pending_knockback = Vector2.ZERO
	_update_ground_state(state)
	if not _is_grounded:
		_air_fall_speed = maxf(_air_fall_speed, state.linear_velocity.y)
	_apply_run_force(state)
	_apply_jump(state)
	_apply_friction(state)
	_cap_speeds(state)
	_update_facing(state)
	_update_attack()

func _physics_process(delta: float) -> void:
	_update_drop_timer(delta)

func _process(delta: float) -> void:
	_update_aim(delta)
	_update_socket(delta)
	_update_visuals()

func _update_ground_state(state: PhysicsDirectBodyState2D) -> void:
	if _jump_grace > 0.0:
		_is_grounded = false
		return
	_is_grounded = _check_grounded_by_contacts(state)

## Weapon / projectile knockback entry point: queues the impulse for the next
## _integrate_forces and opens the stun window that lifts the speed cap.
func apply_knockback(impulse: Vector2) -> void:
	_pending_knockback += impulse
	_stun_timer = KNOCKBACK_STUN

func _check_grounded_by_contacts(state: PhysicsDirectBodyState2D) -> bool:
	# Use the passed physics body state so this is safe inside _integrate_forces.
	var up := Vector2.UP
	for i in range(state.get_contact_count()):
		var local_normal := state.get_contact_local_normal(i)
		# If a collision normal points upward relative to the actor, we are standing on something.
		if local_normal.dot(up) > 0.3:
			# Only a moving platform carries: a blade swinging by underfoot
			# is a contact too.
			_ground_speed_x = state.get_contact_collider_velocity_at_position(i).x \
					if state.get_contact_collider_object(i) is AnimatableBody2D else 0.0
			return true
	return false


## Public read-only accessor so other systems (like the AI) can check grounded state.
func is_grounded() -> bool:
	return _is_grounded

## Sideways speed of what the actor stands on: the raft's on a raft, else 0.
func get_ground_speed_x() -> float:
	return _ground_speed_x

## Nobody moves, jumps or attacks before "GO!" (players and AIs share these
## input getters, so one gate holds both). Aim and facing stay live.
func _is_held_for_countdown() -> bool:
	return ArenaManager != null and ArenaManager.is_countdown()

func _get_move_input() -> float:
	if _is_held_for_countdown():
		return 0.0
	if is_player:
		return Input.get_axis("Move_Left", "Move_Right")
	if _ai_controller and "move_direction" in _ai_controller:
		return _ai_controller.move_direction
	return 0.0

func _get_jump_input() -> bool:
	if _is_held_for_countdown():
		return false
	if is_player:
		return Input.is_action_just_pressed("Jump")
	if _ai_controller and "wants_jump" in _ai_controller:
		return _ai_controller.wants_jump
	return false

func _wants_drop_through() -> bool:
	if _is_held_for_countdown():
		return false
	if is_player:
		return Input.is_action_pressed("Move_Down")
	if _ai_controller and "wants_drop" in _ai_controller:
		return _ai_controller.wants_drop
	return false

func _is_on_one_way_slope(_state: PhysicsDirectBodyState2D) -> bool:
	# Use the downward ground ray to detect what the actor is standing on.
	# This is more reliable than contact colliders for TileMapLayer one-way tiles,
	# because the TileMapLayer node's own collision_layer is 0; the layer comes from
	# the TileSet physics layer assigned to the tile.
	if not ground_check or not ground_check.is_colliding():
		return false

	var collider := ground_check.get_collider()
	if collider is TileMapLayer:
		var tilemap := collider as TileMapLayer
		var hit_point := ground_check.get_collision_point()
		var local_point := tilemap.to_local(hit_point)
		# The 62 px tiles' shapes stick out a pixel, so on a plank the ray hits
		# just above its cell: look a little way in as well.
		for depth: float in [0.0, 2.0]:
			var cell := tilemap.local_to_map(local_point + Vector2(0.0, depth))
			var tile_data := tilemap.get_cell_tile_data(cell)
			# Physics layer 1 in the TileSet is mapped to collision layer 4 (layer 3).
			if tile_data and tile_data.get_collision_polygons_count(1) > 0:
				return true
	elif collider is CollisionObject2D:
		var obj := collider as CollisionObject2D
		if (obj.collision_layer & (1 << (ONE_WAY_LAYER - 1))) != 0:
			return true

	return false

func _start_drop_through(state: PhysicsDirectBodyState2D) -> void:
	_drop_timer = DROP_DURATION
	set_collision_mask_value(ONE_WAY_LAYER, false)
	# Give the body an immediate downward nudge so it separates from the
	# one-way platform within the same physics step the mask bit flips off.
	state.apply_central_impulse(Vector2(0.0, 80.0))

## One-way tiles catch the actor again once the time is up AND it is out of the
## tile: switched on again halfway through, they threw it back up on top.
func _update_drop_timer(delta: float) -> void:
	if _drop_timer <= 0.0:
		return
	_drop_timer -= delta
	if _drop_timer > 0.0:
		return
	if _is_inside_one_way():
		_drop_timer = delta   # look again next tick
		return
	_drop_timer = 0.0
	set_collision_mask_value(ONE_WAY_LAYER, true)

func _is_inside_one_way() -> bool:
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = _body_shape.shape
	query.transform = _body_shape.global_transform
	query.collision_mask = 1 << (ONE_WAY_LAYER - 1)
	return not get_world_2d().direct_space_state.intersect_shape(query, 1).is_empty()

## True while the real mouse hovers a clickable Control (HUD Controls ignore
## the mouse except the pause button, so only that one counts in play).
func _pointer_over_ui() -> bool:
	return get_viewport().gui_get_hovered_control() != null

## A left click on a HUD button (the pause button): Attack's mouse binding
## registers in the Input singleton even though the GUI handled the click.
## Only the mouse is gated — the gamepad trigger still fires while an idle
## cursor happens to rest over the button.
func _click_over_ui() -> bool:
	return _is_ui_click(_pointer_over_ui())

## The gate itself, split out for probes (headless can't make the GUI hover):
## only a held left mouse button over a Control counts.
func _is_ui_click(pointer_over_ui: bool) -> bool:
	return pointer_over_ui and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)

func _get_attack_input() -> bool:
	if is_player:
		# Manual input always works, in both modes — except a mouse click on a
		# HUD button (_click_over_ui).
		if Input.is_action_just_pressed("Attack") and not _click_over_ui():
			return true
		if _auto_attack_enabled() and _weapon_holder \
				and _weapon_holder.is_holding_weapon():
			var weapon := _weapon_holder.current_weapon as WeaponBase
			if weapon == null:
				return false
			if weapon.is_ranged():
				# Ranged auto-fire is for aim sticks (touch, or a gamepad's
				# right stick): fires while one is deflected past its
				# deadzone. Mouse ranged stays aim + click. Held-true every
				# tick is safe — weapons self-throttle their own cooldowns
				# (the AI's held wants_attack is the same pattern).
				return _aim_stick_deflected()
			# Melee (PC and touch): swing whenever the swing would land on a
			# hostile. No aim help — the player aims, Auto Attack only pulls
			# the trigger. Returning held-true is paced by MeleeWeapon's
			# cooldown.
			return _has_auto_attack_target(weapon)
		return false
	if _ai_controller and "wants_attack" in _ai_controller:
		return _ai_controller.wants_attack
	return false

func _apply_run_force(state: PhysicsDirectBodyState2D) -> void:
	var input_x := _get_move_input()
	if input_x == 0.0:
		return

	var force := input_x * run_force
	if not _is_grounded:
		force *= air_force_multiplier

	state.apply_force(Vector2(force, 0.0))
	# Uphill means the slope's normal leans against the push.
	if _is_grounded and absf(state.linear_velocity.x) < STAIR_CLIMB_SPEED \
			and _stair_side(state) * signf(input_x) < 0.0:
		state.apply_central_force(-state.total_gravity * mass)

## The side a stair under the actor goes down to (-1 left, +1 right), or 0 on
## level ground and in the air.
func _stair_side(state: PhysicsDirectBodyState2D) -> float:
	for i in range(state.get_contact_count()):
		var normal := state.get_contact_local_normal(i)
		if normal.y < -0.3 and absf(normal.x) > 0.3:
			return signf(normal.x)
	return 0.0

func _update_facing(state: PhysicsDirectBodyState2D) -> void:
	if is_player:
		return

	var input_x := _get_move_input()
	if _ai_controller and "facing_intent" in _ai_controller \
			and _ai_controller.facing_intent != 0.0:
		# The decision layer's intent outranks move input and physics: an
		# armed AI keeps its eyes (and gun) on the enemy while it backs off,
		# kites or retreats — move-first turned its back on every retreat —
		# and while knockback shoves it the other way (velocity-first flipped
		# facing on every hit).
		facing_direction = sign(_ai_controller.facing_intent)
	elif input_x != 0.0:
		facing_direction = input_x
	elif absf(state.linear_velocity.x - _ground_speed_x) > 10.0:
		facing_direction = signf(state.linear_velocity.x - _ground_speed_x)

func _update_aim(delta: float) -> void:
	var target_aim := _get_target_aim()
	if target_aim.is_zero_approx():
		target_aim = Vector2(facing_direction, 0.0)

	# For player, flip facing based on mouse x position.
	if is_player:
		facing_direction = sign(target_aim.x)
		if facing_direction == 0.0:
			facing_direction = 1.0

	# Smooth AI gun aim so the weapon turns toward the target gradually.
	if not is_player and _is_holding_ranged_weapon():
		aim_direction = aim_direction.slerp(target_aim.normalized(), 5.0 * delta)
	else:
		aim_direction = target_aim.normalized()


func _is_holding_ranged_weapon() -> bool:
	if not _weapon_holder:
		return false
	var weapon: WeaponBase = _weapon_holder.current_weapon
	if not weapon:
		return false
	return weapon.is_ranged()

func _auto_attack_enabled() -> bool:
	return SettingsManager != null and SettingsManager.auto_attack_enabled

## Auto Attack's melee half: true when a swing launched now would hit some
## live hostile — the weapon decides (MeleeWeapon.can_hit: inside the swing's
## reach, the blade on it, the body facing it). No LOS check — matches AI
## melee, and the blade's HitBox ignores walls too.
func _has_auto_attack_target(weapon: WeaponBase) -> bool:
	for a in get_tree().get_nodes_in_group("actors"):
		var other := a as Node2D
		if other == null or other == self:
			continue
		var health = other.get_node_or_null("Components/Health")
		if health == null or health.is_dead():
			continue
		if TeamMember.is_same_team(self, other):
			continue
		if weapon.can_hit(other):
			return true
	return false

## True when the most recent pointing input was a REAL touch (emulated mouse
## carries the emulation device id and never updates _last_mouse_msec).
func _is_touch_input_recent() -> bool:
	return DisplayServer.is_touchscreen_available() \
		and _last_touch_msec >= _last_mouse_msec

## True when the gamepad was used more recently than the mouse. Touch and pad
## both aim with a stick, so they share the stick rules in _get_target_aim.
func _is_pad_input_recent() -> bool:
	return _last_pad_msec > _last_mouse_msec

func _is_stick_input_recent() -> bool:
	return _is_touch_input_recent() or _is_pad_input_recent()

## The gamepad right stick (the Aim_* actions), zero inside its deadzone.
func _get_pad_aim() -> Vector2:
	return Input.get_vector("Aim_Left", "Aim_Right", "Aim_Up", "Aim_Down")

## Either aim stick (touch or gamepad) is deflected: Auto Attack's ranged
## auto-fire, and the Bow's held draw.
func _aim_stick_deflected() -> bool:
	if _get_pad_aim().length_squared() > 0.0:
		return true
	var tc = _get_touch_controls()
	return tc != null and tc.get_aim_stick_value().length_squared() > 0.0

## "HUD/TouchControls" resolves in every playable arena (all inherit ArenaBase
## which instances HUD). Null-safe for headless
## probes where current_scene may be null — callers guard.
func _get_touch_controls() -> Node:
	if _touch_controls != null and is_instance_valid(_touch_controls) \
			and _touch_controls.is_inside_tree():
		return _touch_controls
	_touch_controls = null
	var scene := get_tree().current_scene
	if scene != null:
		_touch_controls = scene.get_node_or_null("HUD/TouchControls")
	return _touch_controls

func _get_target_aim() -> Vector2:
	if is_player:
		# Auto Attack never steers the aim: the player aims, it only swings
		# when the blade is already on a hostile (_has_auto_attack_target).
		# 1. An aim stick — the touch one, else the gamepad's right stick:
		#    deflection steers aim AND facing (facing is derived from aim in
		#    _update_aim — twin-stick play wants both).
		var tc = _get_touch_controls()
		var stick_value: Vector2 = tc.get_aim_stick_value() if tc else Vector2.ZERO
		if stick_value.length_squared() <= 0.0:
			stick_value = _get_pad_aim()
		if stick_value.length_squared() > 0.0:
			_last_stick_aim = stick_value.normalized()
			return _last_stick_aim
		if TOUCH_AIM_HOLD_ON_RELEASE and _last_stick_aim != Vector2.ZERO \
				and _is_stick_input_recent() and _is_holding_ranged_weapon():
			# Held aim only for guns (keeps the firing lane); with melee or
			# bare hands it made you walk backwards forever.
			return _last_stick_aim
		# 2. Stick fallback (touch or gamepad): with no aim-stick input the
		#    player aims along facing — like a classic button-driven mobile
		#    platformer (mouse-from-touch emulation is disabled during play
		#    so taps never fire the mouse-bound Attack action).
		# Facing follows the move stick here — _update_facing skips the player,
		# so returning the current facing froze it (phones faced right forever).
		# Moving the real mouse hands aim straight back to the cursor.
		if _is_stick_input_recent():
			# The raw axis: _get_move_input() is silent until "GO!", and turning
			# around isn't moving.
			var move_x: float = Input.get_axis("Move_Left", "Move_Right")
			if move_x != 0.0:
				return Vector2(signf(move_x), 0.0)
			return Vector2(facing_direction, 0.0)
		var mouse_pos := get_global_mouse_position()
		return mouse_pos - global_position

	if _ai_controller and "aim_direction" in _ai_controller:
		return _ai_controller.aim_direction

	return Vector2(facing_direction, 0.0)

func _update_socket(delta: float) -> void:
	if not weapon_socket:
		return

	var target_angle := atan2(aim_direction.y, aim_direction.x)
	var current_angle := atan2(weapon_socket.position.y, weapon_socket.position.x)
	var next_angle := lerp_angle(current_angle, target_angle, socket_rotate_speed * delta)

	weapon_socket.position = Vector2(cos(next_angle), sin(next_angle)) * socket_radius
	weapon_socket.rotation = next_angle

func _update_visuals() -> void:
	$VisualBody/Sprite2D.flip_h = facing_direction < 0.0

func _apply_jump(state: PhysicsDirectBodyState2D) -> void:
	if _wants_drop_through() and _is_grounded and _is_on_one_way_slope(state):
		_start_drop_through(state)
		return

	if _get_jump_input() and _is_grounded:
		state.apply_central_impulse(Vector2(0.0, -jump_impulse))
		_is_grounded = false
		_jump_grace = JUMP_GROUND_GRACE
		_air_fall_speed = 0.0
		if AudioManager:
			AudioManager.play_jump()
		if HitFeel:
			HitFeel.on_jump(self)
	elif not _was_grounded and _is_grounded:
		# Landed this physics step (was in air last step, on ground now).
		if AudioManager:
			AudioManager.play_land()
		if HitFeel:
			HitFeel.on_land(self, _air_fall_speed)
		_air_fall_speed = 0.0

func _update_attack() -> void:
	if not _weapon_holder or _is_held_for_countdown():
		return
	if not _weapon_holder.is_holding_weapon():
		return
	# Drop_Weapon throws (new-weapons plan B1): E / the DROP touch button, or
	# the AI's wants_throw.
	if _get_drop_weapon_input():
		_weapon_holder.throw_weapon()
		return
	var weapon := _weapon_holder.current_weapon as WeaponBase
	# Charged weapons (the Bow, plan B2) take the trigger's HELD state every
	# tick: holding draws, letting go looses. Everything else fires on press.
	if weapon and weapon.has_method("set_trigger"):
		weapon.set_trigger(_get_attack_held())
		return
	if not _get_attack_input():
		return
	if weapon:
		# Let the weapon class play its own attack sound so melee/ranged can
		# handle cooldown checks and avoid doubling up with projectile spawn.
		weapon.attack()

## The attack trigger's HELD state, for charged weapons (the Bow): the
## player holds Attack (left mouse / the gamepad's right trigger or X / the
## ATTACK touch button — never a mouse click through the HUD pause button),
## or with Auto Attack keeps an aim stick deflected (touch or gamepad; the
## draw is loosed when the thumb lifts); the AI holds wants_attack.
func _get_attack_held() -> bool:
	if is_player:
		if Input.is_action_pressed("Attack") and not _click_over_ui():
			return true
		if _auto_attack_enabled():
			return _aim_stick_deflected()
		return false
	if _ai_controller and "wants_attack" in _ai_controller:
		return _ai_controller.wants_attack
	return false

func _get_drop_weapon_input() -> bool:
	if is_player:
		return Input.is_action_just_pressed("Drop_Weapon")
	if _ai_controller and "wants_throw" in _ai_controller:
		return _ai_controller.wants_throw
	return false

func _apply_friction(state: PhysicsDirectBodyState2D) -> void:
	if _stun_timer > 0.0:
		return   # let the knockback carry
	var input_x := _get_move_input()
	if input_x != 0.0:
		return

	var vel := state.linear_velocity
	var friction := ground_friction if _is_grounded else air_friction
	vel.x = _ground_speed_x + (vel.x - _ground_speed_x) * friction
	if _is_grounded and _stair_side(state) != 0.0 and _is_on_one_way_slope(state):
		# Stairs hold whoever stands still on them: friction sideways alone
		# lets gravity pull the body down the slope. (Not the corner of a
		# ledge: nothing is under the middle of the body there.)
		vel.y *= friction
		state.apply_central_force(-state.total_gravity * mass)
	state.linear_velocity = vel

func _cap_speeds(state: PhysicsDirectBodyState2D) -> void:
	var vel := state.linear_velocity
	var cap := KNOCKBACK_MAX_SPEED if _stun_timer > 0.0 else max_run_speed
	# On a moving platform the cap is how fast the actor runs along IT.
	var base := _ground_speed_x if _is_grounded else 0.0
	if absf(vel.x - base) > cap:
		vel.x = base + signf(vel.x - base) * cap
		state.linear_velocity = vel
