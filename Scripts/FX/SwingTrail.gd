extends Node2D

## Melee swing trail: a fading paper-white ribbon swept by the blade during
## one swing, its outer (tip) edge inked in the swinger's team colour. Each
## frame of the swing samples the blade's tip and a point part-way down it;
## samples older than `life` drop off the tail, and the node frees itself
## once the swing is over and the ribbon is gone.
##
## Works for every melee weapon from its HitBox alone: the tip is the HitBox
## point farthest from the HandSocket (a sword's slash sweeps an arc, a
## spear's or fork's thrust a streak). Drawn as one quad per sample pair with
## draw_primitive — no triangulation, so the sword's out-and-back arc, which
## folds the ribbon over itself, can't produce an invalid polygon.
## Lives in the arena's Effects node; the weapon is held weakly.

const FILL := Color(1.0, 0.99, 0.95, 0.8)
const EDGE_WIDTH := 5.0
## Where the ribbon's inner edge sits between the hand (0) and the tip (1).
const BASE_FRACTION := 0.3
## The ribbon reaches this far past the blade's tip, so it shows around the
## blade sprite instead of hiding under it (a sword's slash is only 45°).
const TIP_OVERSHOOT := 12.0
## The ribbon's inner (hand-side) edge keeps this share of the fill alpha.
const INNER_ALPHA := 0.35

var life: float = 0.1
var edge_color: Color = Color.WHITE

var _weapon: WeakRef = null
var _tip_local: Vector2 = Vector2.ZERO
var _base_local: Vector2 = Vector2.ZERO
## {"tip": Vector2, "base": Vector2, "t": float (seconds since start)}
var _samples: Array = []
var _clock: float = 0.0
var _sampling: bool = true

static func start(effects: Node, weapon: Node2D, edge: Color, seconds: float) -> Node2D:
	var trail = load("res://Scripts/FX/SwingTrail.gd").new()
	trail.name = "SwingTrail"
	trail.life = seconds
	trail.edge_color = edge
	trail.z_index = 9   # just under the blade (weapons draw at 10)
	trail._weapon = weakref(weapon)
	trail._measure(weapon)
	effects.add_child(trail)
	trail._sample()
	return trail

## Tip + base in the weapon's local frame, from its HitBox shapes.
func _measure(weapon: Node2D) -> void:
	var hand := Vector2.ZERO
	var hand_socket := weapon.get_node_or_null("Visuals/HandSocket") as Node2D
	if hand_socket:
		hand = hand_socket.position
	var hit_box := weapon.get_node_or_null("HitBox") as Node2D
	var best := -1.0
	if hit_box:
		for child in hit_box.get_children():
			var shape_node := child as CollisionShape2D
			if shape_node == null or shape_node.shape == null:
				continue
			var xf := hit_box.transform * shape_node.transform
			for p in _shape_points(shape_node.shape):
				var q: Vector2 = xf * p
				var d := q.distance_to(hand)
				if d > best:
					best = d
					_tip_local = q
	if best < 0.0:
		_tip_local = hand + Vector2(0.0, -40.0)
	_base_local = hand.lerp(_tip_local, BASE_FRACTION)
	var along := (_tip_local - hand).normalized()
	_tip_local += along * TIP_OVERSHOOT

static func _shape_points(shape: Shape2D) -> PackedVector2Array:
	var convex := shape as ConvexPolygonShape2D
	if convex:
		return convex.points
	var r := shape.get_rect()
	return PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])

func get_weapon():
	return _weapon.get_ref() if _weapon else null

func is_sampling() -> bool:
	return _sampling

func get_sample_count() -> int:
	return _samples.size()

## The newest tip sample (global), for probes.
func get_last_tip() -> Vector2:
	return _samples[_samples.size() - 1]["tip"] if not _samples.is_empty() else Vector2.ZERO

func _process(delta: float) -> void:
	_clock += delta
	if _sampling:
		var weapon = get_weapon()
		if is_instance_valid(weapon) and weapon.is_inside_tree() and _active(weapon):
			_sample()
		else:
			_sampling = false
	while not _samples.is_empty() and _clock - float(_samples[0]["t"]) > life:
		_samples.pop_front()
	if not _sampling and _samples.is_empty():
		queue_free()
		return
	queue_redraw()

## Swinging, or flying as a throw (the spinning tip draws a swirl).
func _active(weapon) -> bool:
	if weapon.has_method("is_attacking") and weapon.is_attacking():
		return true
	return weapon.has_method("is_thrown") and weapon.is_thrown()

func _sample() -> void:
	var weapon = get_weapon()
	if not is_instance_valid(weapon):
		return
	var xf: Transform2D = weapon.global_transform
	_samples.append({"tip": xf * _tip_local, "base": xf * _base_local, "t": _clock})

func _draw() -> void:
	var n := _samples.size()
	if n < 2:
		return
	var inv := global_transform.affine_inverse()
	var tips := PackedVector2Array()
	var edge_colors := PackedColorArray()
	for i in n:
		var a := _alpha(i)
		var t0: Vector2 = inv * _samples[i]["tip"]
		tips.append(t0)
		var e := edge_color
		e.a *= a
		edge_colors.append(e)
		if i == 0:
			continue
		var t1: Vector2 = inv * _samples[i - 1]["tip"]
		var b0: Vector2 = inv * _samples[i]["base"]
		var b1: Vector2 = inv * _samples[i - 1]["base"]
		var fill0 := FILL
		fill0.a *= a
		var fill1 := FILL
		fill1.a *= _alpha(i - 1)
		# Inner edge fades toward the hand, so the ribbon reads as a swish
		# (fully clear read as grey on the dark arena; a third holds it white).
		var inner0 := fill0
		inner0.a *= INNER_ALPHA
		var inner1 := fill1
		inner1.a *= INNER_ALPHA
		draw_primitive(PackedVector2Array([b1, t1, t0, b0]),
				PackedColorArray([inner1, fill1, fill0, inner0]), PackedVector2Array())
	draw_polyline_colors(tips, edge_colors, EDGE_WIDTH, true)

## Newest sample = 1, fading to 0 at `life` seconds old.
func _alpha(i: int) -> float:
	var age := _clock - float(_samples[i]["t"])
	return clampf(1.0 - age / maxf(life, 0.001), 0.0, 1.0)
