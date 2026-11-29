extends Node2D

## Weapon break shatter (weapon FX): the weapon's own sprite cut into shards
## along its long axis (region-clipped Sprite2Ds that start exactly where
## their slice of the weapon was), flung apart and spinning, falling under
## gravity, fading over the end of their life. Lives in the arena's Effects
## node; copies everything it needs at spawn — the weapon is freed the same
## frame.

const GRAVITY := 900.0
## Shards fly out at this speed (px/s), plus an upward kick.
const SPEED_MIN := 120.0
const SPEED_MAX := 260.0
const LIFT := 160.0
## Spin (rad/s) and lifetime; the last FADE_FRACTION fades out.
const SPIN := 14.0
const FADE_FRACTION := 0.45

var life: float = 0.7

## Per shard: {"node": Sprite2D, "vel": Vector2, "spin": float}
var _shards: Array = []
var _age: float = 0.0

## `sprite`: the weapon's Sprite2D. `pieces`: shard count. `push`: extra
## velocity every shard inherits (the weapon's own motion).
static func spawn(effects: Node, sprite: Sprite2D, pieces: int, seconds: float, push: Vector2) -> Node2D:
	var fx = load("res://Scripts/FX/Shatter.gd").new()
	fx.name = "Shatter"
	fx.life = seconds
	fx.z_index = 10   # where the weapon drew
	effects.add_child(fx)
	fx._cut(sprite, maxi(pieces, 1), push)   # 1 = the whole sprite tumbles (a hat flying off)
	return fx

func get_shards() -> Array:
	var out: Array = []
	for s in _shards:
		out.append(s["node"])
	return out

## Slice the sprite's texture rect into `pieces` strips across its long
## axis; each shard keeps the sprite's transform, flip and offset, so the
## pieces line up into the whole weapon on the first frame.
func _cut(sprite: Sprite2D, pieces: int, push: Vector2) -> void:
	if sprite == null or sprite.texture == null:
		return
	var full: Rect2 = sprite.get_rect()              # local, offset + centering applied
	var src: Rect2 = sprite.region_rect if sprite.region_enabled else Rect2(Vector2.ZERO, sprite.texture.get_size())
	var along_x := full.size.x >= full.size.y
	var center: Vector2 = sprite.global_transform * full.get_center()
	for i in pieces:
		var f0 := float(i) / pieces
		var f1 := float(i + 1) / pieces
		var region := src
		var local := full
		if along_x:
			region = Rect2(src.position.x + src.size.x * f0, src.position.y, src.size.x * (f1 - f0), src.size.y)
			local = Rect2(full.position.x + full.size.x * f0, full.position.y, full.size.x * (f1 - f0), full.size.y)
		else:
			region = Rect2(src.position.x, src.position.y + src.size.y * f0, src.size.x, src.size.y * (f1 - f0))
			local = Rect2(full.position.x, full.position.y + full.size.y * f0, full.size.x, full.size.y * (f1 - f0))
		# A flipped sprite draws its texture mirrored: mirror the slice's
		# place inside the local rect to match.
		var c := local.get_center()
		if sprite.flip_h:
			c.x = full.position.x + full.end.x - c.x
		if sprite.flip_v:
			c.y = full.position.y + full.end.y - c.y
		var shard := Sprite2D.new()
		shard.texture = sprite.texture
		shard.region_enabled = true
		shard.region_rect = region
		shard.flip_h = sprite.flip_h
		shard.flip_v = sprite.flip_v
		shard.centered = true
		add_child(shard)
		shard.global_transform = sprite.global_transform * Transform2D(0.0, c)
		var out_dir := (shard.global_position - center)
		out_dir = out_dir.normalized() if out_dir.length() > 0.5 else Vector2.RIGHT.rotated(randf() * TAU)
		var vel := out_dir * randf_range(SPEED_MIN, SPEED_MAX) + Vector2(0.0, -LIFT) + push
		_shards.append({"node": shard, "vel": vel, "spin": randf_range(-SPIN, SPIN)})

func _process(delta: float) -> void:
	_age += delta
	for s in _shards:
		var node: Sprite2D = s["node"]
		s["vel"] = s["vel"] + Vector2(0.0, GRAVITY * delta)
		node.global_position += s["vel"] * delta
		node.rotation += float(s["spin"]) * delta
	var fade_start := 1.0 - FADE_FRACTION
	var t := _age / maxf(life, 0.001)
	modulate.a = 1.0 if t < fade_start else clampf((1.0 - t) / FADE_FRACTION, 0.0, 1.0)
	if t >= 1.0:
		queue_free()
