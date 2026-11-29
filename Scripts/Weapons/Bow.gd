extends RangedWeapon

## Bow (new-weapons plan B2): a charged ranged weapon. Hold Attack to draw
## (the sprite swaps to the drawn bow with the arrow nocked), release to
## loose an arrow whose speed and damage scale with the draw:
##   - a quick tap still fires: MIN_SPEED_SHARE of projectile_speed and
##     WeaponData.min_draw_share of the damage / knockback;
##   - a full draw (WeaponData.draw_time) flies at projectile_speed for full
##     damage, and announces itself with a glint at the arrow tip.
## Arrows fall (projectile_gravity) and point where they fly. Durability =
## arrows. Actor-Movement drives it with set_trigger(held) every tick
## instead of attack() on the press; the AI holds wants_attack to draw and
## cancels a draw it doesn't mean to loose (cancel_draw).

const DRAWN_TEXTURE := preload("res://Assets/PNG/Weapons/weapon_bow_drawn.png")
const MIN_SPEED_SHARE := 0.45

var _drawing: bool = false
var _draw: float = 0.0
var _full_announced: bool = false
var _rest_texture: Texture2D = null
var _sprite: Sprite2D = null


func _init() -> void:
	weapon_name = "Bow"


func _ready() -> void:
	super()
	_sprite = get_node_or_null("Visuals/Sprite2D") as Sprite2D
	if _sprite:
		_rest_texture = _sprite.texture


func is_charged() -> bool:
	return true


func is_drawing() -> bool:
	return _drawing


## 0..1 of a full draw (0 while not drawing).
func get_draw_ratio() -> float:
	if not _drawing or _data == null:
		return 0.0
	return clampf(_draw / maxf(_data.draw_time, 0.001), 0.0, 1.0)


## Speed share a release at `ratio` flies at.
func speed_share(ratio: float) -> float:
	return lerpf(MIN_SPEED_SHARE, 1.0, clampf(ratio, 0.0, 1.0))


## Damage / knockback share a release at `ratio` deals.
func power_share(ratio: float) -> float:
	var min_share: float = _data.min_draw_share if _data else 0.3
	return lerpf(min_share, 1.0, clampf(ratio, 0.0, 1.0))


## A press-only caller (the legacy attack() path) holds the trigger for one
## tick; Actor-Movement uses set_trigger directly.
func attack() -> void:
	set_trigger(true)


## The trigger's held state, every tick: pressed starts / keeps a draw,
## letting go of a draw looses the arrow.
func set_trigger(pressed: bool) -> void:
	if pressed:
		if _drawing:
			return
		if not _holder or is_broken() or _fire_cooldown_timer > 0.0:
			return
		_drawing = true
		_draw = 0.0
		_full_announced = false
		_show_drawn(true)
		if AudioManager:
			AudioManager.play_bow_draw()
	elif _drawing:
		_release()


## Drop a draw without firing (the AI changing its mind, the bow leaving the
## hand).
func cancel_draw() -> void:
	if not _drawing:
		return
	_drawing = false
	_draw = 0.0
	_show_drawn(false)


func _physics_process(delta: float) -> void:
	if not _has_live_holder():
		cancel_draw()
		return
	super(delta)
	if _drawing and _data:
		_draw = minf(_draw + delta, _data.draw_time)
		if not _full_announced and _draw >= _data.draw_time:
			_full_announced = true
			if HitFeel:
				HitFeel.on_full_draw(self)


func _release() -> void:
	var ratio := get_draw_ratio()
	_drawing = false
	_draw = 0.0
	_show_drawn(false)
	_fire_cooldown_timer = _data.attack_cooldown
	_fire_arrow(speed_share(ratio), power_share(ratio))
	_lose_durability(1)


func _fire_arrow(speed_scale: float, power: float) -> void:
	var projectile := preload("res://Scenes/Weapons/Projectile.tscn").instantiate() as Projectile
	var muzzle := get_node_or_null("Visuals/Muzzle") as Marker2D
	var spawn_pos := muzzle.global_position if muzzle else global_position
	# Deferred like the guns: no Area2D added inside _integrate_forces.
	call_deferred("_spawn_arrow_deferred", projectile, spawn_pos, get_fire_direction(), _holder, speed_scale, power)


func _spawn_arrow_deferred(projectile: Projectile, spawn_pos: Vector2, dir: Vector2, source: Node,
		speed_scale: float, power: float) -> void:
	if not is_instance_valid(projectile):
		return
	var root: Node = get_tree().current_scene if is_inside_tree() else null
	if root == null:
		projectile.free()
		return
	root.add_child(projectile)
	projectile.start(spawn_pos, dir, _data, source, speed_scale, power)
	if AudioManager:
		AudioManager.play_bow_release()


func _show_drawn(drawn: bool) -> void:
	if _sprite:
		_sprite.texture = DRAWN_TEXTURE if drawn else _rest_texture
