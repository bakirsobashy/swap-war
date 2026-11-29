class_name Projectile
extends Area2D

## Tracer: a tapered streak trailing the shot in the shooter's team colour
## over an ink line, growing to TRACER_LENGTH as it leaves the muzzle — who
## is shooting at you reads from the colour.
const TRACER_LENGTH := 70.0
const TRACER_WIDTH := 5.0
const TRACER_INK_EXTRA := 3.0

## A projectile with its own art (the Bow's arrow) draws at this scale.
const CUSTOM_ART_SCALE := 0.75

var _data: WeaponData = null
var _source: Node = null
var _velocity: Vector2 = Vector2.ZERO
var _life_timer: float = 0.0
var _travelled: float = 0.0
var _tracer: Line2D = null
var _tracer_ink: Line2D = null
## Gravity (px/s²) pulling the shot down — arrows arc; bolts fly straight.
var _gravity: float = 0.0
## Damage / knockback multiplier (a bow's draw).
var _power: float = 1.0

@onready var _sprite: Sprite2D = $Sprite2D


## speed_scale / power: a charged weapon's draw (1 = a gun's full shot).
func start(pos: Vector2, dir: Vector2, data: WeaponData, source: Node,
		speed_scale: float = 1.0, power: float = 1.0) -> void:
	global_position = pos
	_data = data
	_source = source
	_velocity = dir.normalized() * data.projectile_speed * speed_scale
	_life_timer = data.projectile_lifetime
	_gravity = data.projectile_gravity
	_power = power
	rotation = _velocity.angle()
	_travelled = 0.0
	if data.projectile_texture and _sprite:
		_sprite.texture = data.projectile_texture
		_sprite.scale = Vector2.ONE * CUSTOM_ART_SCALE
	if data.projectile_tint_team and _sprite:
		_sprite.modulate = _shooter_color()
	if data.projectile_radius > 0.0:
		# A round hit area (the Staff's orb). Its own shape: the scene's box
		# is shared by every bolt.
		var cs := get_node_or_null("CollisionShape2D") as CollisionShape2D
		if cs:
			var circle := CircleShape2D.new()
			circle.radius = data.projectile_radius
			cs.shape = circle
			cs.position = Vector2.ZERO
	_make_tracer(_shooter_color())
	_update_tracer()


func get_velocity() -> Vector2:
	return _velocity


func get_power() -> float:
	return _power


## Hit radius when round (the Staff's orb), else 0.
func get_hit_radius() -> float:
	var cs := get_node_or_null("CollisionShape2D") as CollisionShape2D
	if cs == null:
		return 0.0
	var circle := cs.shape as CircleShape2D
	return circle.radius if circle else 0.0


func get_tracer() -> Line2D:
	return _tracer


func _shooter_color() -> Color:
	if is_instance_valid(_source):
		var team := _source.get_node_or_null("Components/TeamMember") as TeamMember
		if team:
			return TeamPalette.color(team.team_id)
	return Color.WHITE


## Two Line2Ds in the projectile's own frame (it flies along +x): ink under
## colour, both fading in from the tail and tapering toward it.
func _make_tracer(color: Color) -> void:
	if _tracer:
		_tracer.default_color = color
		_tracer.gradient = _fade(color)
		return
	_tracer_ink = _streak(TRACER_WIDTH + TRACER_INK_EXTRA, TeamPalette.INK)
	_tracer = _streak(TRACER_WIDTH, color)
	_tracer.name = "Tracer"


func _streak(width: float, color: Color) -> Line2D:
	var line := Line2D.new()
	line.width = width
	line.default_color = color
	line.gradient = _fade(color)
	var taper := Curve.new()
	taper.add_point(Vector2(0.0, 0.15))
	taper.add_point(Vector2(1.0, 1.0))
	line.width_curve = taper
	line.begin_cap_mode = Line2D.LINE_CAP_ROUND
	line.end_cap_mode = Line2D.LINE_CAP_ROUND
	line.z_index = 19   # under the shot sprite (20)
	line.points = PackedVector2Array([Vector2.ZERO, Vector2.ZERO])
	add_child(line)
	return line


static func _fade(color: Color) -> Gradient:
	var g := Gradient.new()
	var clear := color
	clear.a = 0.0
	g.set_color(0, clear)
	g.set_color(1, color)
	return g


func _update_tracer() -> void:
	var length := minf(_travelled, TRACER_LENGTH)
	for line in [_tracer_ink, _tracer]:
		if line:
			line.points = PackedVector2Array([Vector2(-length, 0.0), Vector2.ZERO])


func _ready() -> void:
	add_to_group("projectiles")   # ArenaManager clears these on Play Again
	body_entered.connect(_on_body_entered)


func _physics_process(delta: float) -> void:
	if _gravity != 0.0:
		_velocity.y += _gravity * delta
		rotation = _velocity.angle()   # an arrow points where it flies
	position += _velocity * delta
	_travelled += _velocity.length() * delta
	_update_tracer()
	_life_timer -= delta
	if _life_timer <= 0.0:
		queue_free()


func _on_body_entered(body: Node) -> void:
	# The shooter can be freed mid-flight (Play Again despawns actors); a
	# freed source can't be team-checked or credited, so the shot just ends.
	if not is_instance_valid(_source):
		queue_free()
		return
	if body == _source:
		return

	# Collide with teammates but do not damage them.
	if TeamMember.is_same_team(_source, body):
		return

	# A landed hit sounds from HitFeel.on_hit (inside take_damage); a wall, or
	# a target that can't take it (dead / respawn-invulnerable), gets the
	# quieter thud — the old shared hit sound made "did I hit?" ambiguous.
	var landed := false
	var health := body.get_node_or_null("Components/Health") as Health
	if health:
		var final_damage := _data.damage * _power
		var is_critical := randf() < _data.critical_chance
		if is_critical:
			final_damage *= 1.5
		landed = health.take_damage(final_damage, _source, _velocity.normalized(), is_critical)
		if landed:
			_apply_knockback(body)
	if not landed and AudioManager:
		AudioManager.play_wall_hit("is_player" in _source and bool(_source.is_player))

	queue_free()


func _apply_knockback(body: Node) -> void:
	var other_body := body as RigidBody2D
	if not other_body:
		return
	var dir := _velocity.normalized()
	if other_body.has_method("apply_knockback"):
		other_body.apply_knockback(dir * _data.knockback * _power)
	else:
		other_body.apply_central_impulse(dir * _data.knockback * _power)
