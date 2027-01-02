extends Sword

## Hammer (new-weapons plan Phase A stats + B4 smash): slow, huge damage and
## knockback, few swings.
##
## The swing is OVERHEAD, not Sword's alternating slash: it winds up above
## the aim (WIND_UP_DEG, the first WIND_UP_SHARE of the window), then slams
## down through it to SLAM_END_DEG below. The blade still crosses the aim on
## the way down, so the reach / can_hit model (the rest pose) holds.
##
## The SMASH: when the slam ends (SMASH_AT of the window) with the head close
## to the ground, a shockwave runs along it — every fighter standing within
## SHOCK_HALF_WIDTH either side, low enough to be on that ground, takes
## SHOCK_DAMAGE_SHARE of the damage and a pop up and away. Never the holder,
## never its teammates, never someone the blade already hit this swing; once
## per swing; nothing when the slam ends in the air (swinging level or down
## slams the ground; aiming well up doesn't).

const WIND_UP_DEG := 100.0
const WIND_UP_SHARE := 0.35
const SLAM_END_DEG := 25.0
const SMASH_AT := 0.85
## Head of the hammer in the weapon's own frame (the sprite points up).
const HEAD_LOCAL := Vector2(0.0, -18.0)
## The head must be this close above solid ground for a shockwave.
const GROUND_REACH := 48.0
const SHOCK_HALF_WIDTH := 110.0
const SHOCK_HEIGHT := 70.0
const SHOCK_DAMAGE_SHARE := 0.4
const SHOCK_KNOCKBACK_SHARE := 0.55

var _smashed: bool = false
## Fighters the shockwave of this swing hit (probes / HitFeel).
var _shock_hits: Array = []


func _init() -> void:
	super()
	weapon_name = "Hammer"


func attack() -> void:
	var was_attacking := _is_attacking
	super()
	if _is_attacking and not was_attacking:
		_smashed = false
		_shock_hits.clear()


func get_shock_hits() -> Array:
	return _shock_hits


## Overhead swing: Sword's follow transform with the wind-up + slam rotation
## in place of the alternating slash.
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
	global_position = socket_pos + offset + hand_offset.rotated(socket_rot)

	var swing := 0.0
	if _is_attacking and _data != null and _data.attack_thrust_duration > 0.0:
		var t := clampf(1.0 - (_attack_timer / _data.attack_thrust_duration), 0.0, 1.0)
		swing = swing_angle(t)
		if not _smashed and t >= SMASH_AT:
			_smashed = true
			_smash()
	global_rotation = socket_rot + _local_weapon_rotation() + swing


## The swing's rotation off the aim at window fraction `t`: up (against the
## facing) during the wind-up, then accelerating down past the aim.
func swing_angle(t: float) -> float:
	var up := -_get_holder_facing()   # aiming right, "up" is a negative turn
	var raised := up * deg_to_rad(WIND_UP_DEG)
	if t < WIND_UP_SHARE:
		var k := t / WIND_UP_SHARE
		return raised * (1.0 - (1.0 - k) * (1.0 - k))   # ease out
	var s := (t - WIND_UP_SHARE) / (1.0 - WIND_UP_SHARE)
	return lerpf(raised, -up * deg_to_rad(SLAM_END_DEG), s * s)   # ease in


## Where the hammer's head is now (world).
func head_position() -> Vector2:
	return global_transform * HEAD_LOCAL


func _smash() -> void:
	if not _has_live_holder():
		return
	var space := get_world_2d().direct_space_state
	var head := head_position()
	var ray := PhysicsRayQueryParameters2D.create(head, head + Vector2(0.0, GROUND_REACH),
			CollisionConfig.LAYER_WORLD | CollisionConfig.LAYER_ONEWAY)
	ray.exclude = [get_rid(), _holder.get_rid()]
	var ground := space.intersect_ray(ray)
	if ground.is_empty():
		return   # slammed into the air
	var floor_pos: Vector2 = ground["position"]
	var box := RectangleShape2D.new()
	box.size = Vector2(SHOCK_HALF_WIDTH * 2.0, SHOCK_HEIGHT)
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = box
	query.transform = Transform2D(0.0, floor_pos + Vector2(0.0, -SHOCK_HEIGHT * 0.5))
	query.collision_mask = CollisionConfig.LAYER_ACTORS
	query.exclude = [_holder.get_rid()]
	var seen := {}
	for hit in space.intersect_shape(query, 16):
		var body = hit["collider"]
		if not is_instance_valid(body) or seen.has(body) or body == _holder:
			continue
		seen[body] = true
		if _hit_this_swing.has(body) or TeamMember.is_same_team(_holder, body):
			continue
		var health: Node = body.get_node_or_null("Components/Health")
		if health == null:
			continue
		var side := signf(body.global_position.x - floor_pos.x)
		if side == 0.0:
			side = _get_holder_facing()
		var dir := Vector2(side, -0.7).normalized()
		if health.take_damage(_data.damage * SHOCK_DAMAGE_SHARE, _holder, dir, false):
			_shock_hits.append(body)
			if body.has_method("apply_knockback"):
				body.apply_knockback(dir * _data.knockback * SHOCK_KNOCKBACK_SHARE)
	if HitFeel:
		HitFeel.on_smash(self, floor_pos, _holder)
	if AudioManager:
		AudioManager.play_smash()
