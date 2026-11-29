extends RefCounted

## One-shot hit/kill effects (hit-and-kill-feel plan §4), spawned by HitFeel.
## Everything lands in the arena's Effects node, so Play Again's leftover
## sweep clears it. Nothing here keeps a reference to the actor: Health.die()
## hides it the same frame, and it can be freed during the respawn wait.

## Death pop: the white silhouette swells to POP_SCALE, then fades.
const POP_SECONDS := 0.06
const POP_FADE_SECONDS := 0.1
const POP_SCALE := 1.25
## Droplet sprite size in px (scaled per particle).
const DROP_TEXTURE_SIZE := 16
## Impact star shape (radius and lifetime come from HitFeel.TUNING).
const STAR_POINTS := 7
const STAR_INNER_RATIO := 0.45
const STAR_OUTLINE_WIDTH := 4.0

## Landing dust: the paper colour of the UI kit, slightly see-through.
const DUST_COLOR := Color(1.0, 0.98, 0.93, 0.85)

static var _white_material: ShaderMaterial = null
static var _drop_texture: Texture2D = null
static var _shrink: Curve = null
static var _spark_texture: Texture2D = null

## Hazard sparks cool from this to the team yellow (TeamPalette #FFB600).
const SPARK_HOT := Color(1.0, 0.98, 0.82, 1.0)
const SPARK_COOL := Color(1.0, 0.714, 0.0)

## A white silhouette of the victim's body at the death spot: holds through
## the kill's hit-stop (tweens run on scaled time), then swells and fades.
static func death_pop(effects: Node, actor: Node2D) -> void:
	var src := actor.get_node_or_null("VisualBody/Sprite2D") as Sprite2D
	if src == null or src.texture == null:
		return
	var pop := Sprite2D.new()
	pop.texture = src.texture
	pop.centered = src.centered
	pop.offset = src.offset
	pop.flip_h = src.flip_h
	pop.material = _white()
	pop.z_index = 5   # over tiles and actors, under weapons (10)
	effects.add_child(pop)
	pop.global_transform = src.global_transform
	var base := pop.scale
	var t := pop.create_tween().set_parallel(true)
	t.tween_property(pop, "scale", base * POP_SCALE, POP_SECONDS) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	t.tween_property(pop, "modulate:a", 0.0, POP_FADE_SECONDS).set_delay(POP_SECONDS)
	t.chain().tween_callback(pop.queue_free)

## Team-colour droplets sprayed along the killing blow, falling under gravity.
static func kill_burst(effects: Node, pos: Vector2, dir: Vector2, color: Color) -> void:
	var p := _droplets(color)
	p.amount = 26
	p.lifetime = 0.55
	p.direction = dir
	p.spread = 80.0
	p.initial_velocity_min = 140.0
	p.initial_velocity_max = 320.0
	_emit(effects, p, pos)

## Per-hit spray (phase 2): victim-colour droplets in a tight cone along the
## blow. Replaces Health's old yellow particles that always flew up.
static func hit_spray(effects: Node, pos: Vector2, dir: Vector2, color: Color, amount: int) -> CPUParticles2D:
	var p := _droplets(color)
	p.amount = maxi(amount, 1)
	p.lifetime = 0.35
	p.direction = dir
	p.spread = 35.0
	p.initial_velocity_min = 110.0
	p.initial_velocity_max = 260.0
	p.scale_amount_min = 0.2
	p.scale_amount_max = 0.55
	_emit(effects, p, pos)
	return p

## Ink-outlined white star at the contact point: pops in, holds, frees.
## Polygon2D + Line2D, so it needs no script. Runs on scaled time, so it
## holds through the hit-stop.
static func impact_star(effects: Node, pos: Vector2, radius: float, seconds: float) -> Node2D:
	var star := Node2D.new()
	star.name = "ImpactStar"
	star.z_index = 11   # over the blade that struck (weapons draw at 10)
	star.rotation = randf() * TAU
	var points := _star_points(STAR_POINTS, radius, radius * STAR_INNER_RATIO)
	var fill := Polygon2D.new()
	fill.polygon = points
	fill.color = Color.WHITE
	star.add_child(fill)
	var outline := Line2D.new()
	outline.points = points
	outline.closed = true
	outline.width = STAR_OUTLINE_WIDTH
	outline.default_color = TeamPalette.INK
	outline.joint_mode = Line2D.LINE_JOINT_ROUND
	star.add_child(outline)
	effects.add_child(star)
	star.global_position = pos
	star.scale = Vector2.ONE * 0.4
	var t := star.create_tween()
	t.tween_property(star, "scale", Vector2.ONE, seconds * 0.35) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	t.tween_interval(seconds * 0.65)
	t.tween_callback(star.queue_free)
	return star

## Star outline: alternating outer/inner radii, starting at the top.
static func _star_points(spikes: int, outer: float, inner: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in spikes * 2:
		var r := outer if i % 2 == 0 else inner
		var a := -PI * 0.5 + PI * float(i) / float(spikes)
		pts.append(Vector2(cos(a), sin(a)) * r)
	return pts

## Team swap: the OLD colour's paint flies off the body in every direction.
static func swap_shed(effects: Node, pos: Vector2, color: Color, amount: int) -> CPUParticles2D:
	var p := _droplets(color)
	p.amount = maxi(amount, 1)
	p.lifetime = 0.45
	p.direction = Vector2.UP
	p.spread = 180.0
	p.initial_velocity_min = 120.0
	p.initial_velocity_max = 240.0
	p.scale_amount_min = 0.25
	p.scale_amount_max = 0.6
	p.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 14.0
	_emit(effects, p, pos)
	return p

## Landing dust / jump puff: paper-white puffs skidding out along the floor
## to both sides from `pos` (the feet), slowing fast and shrinking away.
## strength 0..1 scales speed and size; `per_side` puffs each way.
static func dust(effects: Node, pos: Vector2, strength: float, per_side: int) -> Array:
	var out: Array = []
	var s := clampf(strength, 0.0, 1.0)
	for side: float in [-1.0, 1.0]:
		var p := CPUParticles2D.new()
		p.name = "Dust"
		p.one_shot = true
		p.explosiveness = 0.9
		p.amount = maxi(per_side, 1)
		p.lifetime = 0.3 + 0.15 * s
		p.texture = _drop()
		p.direction = Vector2(side, -0.35)
		p.spread = 14.0
		p.initial_velocity_min = 50.0 + 90.0 * s
		p.initial_velocity_max = 100.0 + 160.0 * s
		p.damping_min = 260.0
		p.damping_max = 360.0
		p.gravity = Vector2(0.0, -30.0)   # puffs drift up a touch
		p.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
		p.emission_rect_extents = Vector2(8.0, 2.0)
		p.scale_amount_min = 0.5 + 0.4 * s
		p.scale_amount_max = 0.9 + 0.7 * s
		p.scale_amount_curve = _shrink_curve()
		p.color = DUST_COLOR
		var ramp := Gradient.new()
		ramp.set_color(0, Color(1.0, 1.0, 1.0, 1.0))
		ramp.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
		p.color_ramp = ramp
		p.z_index = 4   # in front of the body's feet, under the death pop (5)
		_emit(effects, p, pos)
		out.append(p)
	return out

## Weapon sky-drop arrival: a paper-white poof all round `pos`.
static func poof(effects: Node, pos: Vector2, amount: int) -> CPUParticles2D:
	var p := CPUParticles2D.new()
	p.name = "Poof"
	p.one_shot = true
	p.explosiveness = 0.95
	p.amount = maxi(amount, 1)
	p.lifetime = 0.35
	p.texture = _drop()
	p.direction = Vector2.UP
	p.spread = 180.0
	p.initial_velocity_min = 60.0
	p.initial_velocity_max = 130.0
	p.damping_min = 220.0
	p.damping_max = 320.0
	p.gravity = Vector2.ZERO
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.1
	p.scale_amount_curve = _shrink_curve()
	p.color = DUST_COLOR
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1.0, 1.0, 1.0, 1.0))
	ramp.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	p.color_ramp = ramp
	p.z_index = 11   # over the weapon it announces
	_emit(effects, p, pos)
	return p

## Pickable-weapon twinkle: a 4-point white star with an ink outline that
## grows, turns a little and shrinks away. Polygon2D + Line2D, no script.
static func glint(effects: Node, pos: Vector2, size: float, seconds: float) -> Node2D:
	var star := Node2D.new()
	star.name = "Glint"
	star.z_index = 11   # over the weapon (10)
	var points := _star_points(4, size, size * 0.28)
	var fill := Polygon2D.new()
	fill.polygon = points
	fill.color = Color.WHITE
	star.add_child(fill)
	var outline := Line2D.new()
	outline.points = points
	outline.closed = true
	outline.width = 2.5
	outline.default_color = TeamPalette.INK
	outline.joint_mode = Line2D.LINE_JOINT_ROUND
	star.add_child(outline)
	effects.add_child(star)
	star.global_position = pos
	star.scale = Vector2.ONE * 0.05
	var t := star.create_tween()
	t.set_parallel(true)
	t.tween_property(star, "rotation", PI * 0.25, seconds)
	t.tween_property(star, "scale", Vector2.ONE, seconds * 0.4).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	t.chain().tween_property(star, "scale", Vector2.ONE * 0.05, seconds * 0.6).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	t.chain().tween_callback(star.queue_free)
	return star

## Hazard sparks: hot streaks fanning up out of `pos` (the spike tips),
## stretched along their flight (align_y), falling under gravity, cooling
## from white-yellow through the team yellow to nothing.
static func sparks(effects: Node, pos: Vector2, amount: int) -> CPUParticles2D:
	var p := CPUParticles2D.new()
	p.name = "Sparks"
	p.one_shot = true
	p.explosiveness = 1.0
	p.amount = maxi(amount, 1)
	p.lifetime = 0.32
	p.texture = _spark_tex()
	p.particle_flag_align_y = true
	p.direction = Vector2.UP
	# Wide and fast, so they clear the victim's silhouette (which is flashing
	# white from the same hit) within a few frames.
	p.spread = 70.0
	p.initial_velocity_min = 240.0
	p.initial_velocity_max = 480.0
	p.gravity = Vector2(0.0, 900.0)
	p.scale_amount_min = 1.1
	p.scale_amount_max = 1.8
	p.scale_amount_curve = _shrink_curve()
	p.color = Color.WHITE
	var ramp := Gradient.new()
	ramp.set_color(0, SPARK_HOT)
	ramp.set_color(1, Color(SPARK_COOL, 0.0))
	ramp.add_point(0.45, SPARK_COOL)
	p.color_ramp = ramp
	p.z_index = 12   # over the weapon and the glint layer
	_emit(effects, p, pos)
	return p

## A thin streak with soft ends, white (tinted by the ramp), long axis on +y
## so particle_flag_align_y lays it along the flight.
static func _spark_tex() -> Texture2D:
	if _spark_texture == null:
		var w := 4
		var h := 14
		var img := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
		img.fill(Color(1.0, 1.0, 1.0, 0.0))
		for y in h:
			var along := 1.0 - absf((y + 0.5) / h * 2.0 - 1.0)   # 0 at the ends, 1 mid
			for x in w:
				var across := 1.0 - absf((x + 0.5) / w * 2.0 - 1.0)
				var a := clampf(along * 1.6, 0.0, 1.0) * clampf(across * 1.8, 0.0, 1.0)
				if a > 0.0:
					img.set_pixel(x, y, Color(1.0, 1.0, 1.0, a))
		_spark_texture = ImageTexture.create_from_image(img)
	return _spark_texture

static func _shrink_curve() -> Curve:
	if _shrink == null:
		_shrink = Curve.new()
		_shrink.add_point(Vector2(0.0, 1.0))
		_shrink.add_point(Vector2(1.0, 0.25))
	return _shrink

## Off-map death: a fountain of droplets at the edge of the view.
static func edge_splash(effects: Node, pos: Vector2, color: Color) -> void:
	var p := _droplets(color)
	p.amount = 20
	p.lifetime = 0.6
	p.direction = Vector2.UP
	p.spread = 35.0
	p.initial_velocity_min = 220.0
	p.initial_velocity_max = 380.0
	_emit(effects, p, pos)

static func _droplets(color: Color) -> CPUParticles2D:
	var p := CPUParticles2D.new()
	p.one_shot = true
	p.explosiveness = 0.95
	p.texture = _drop()
	p.gravity = Vector2(0.0, 700.0)
	p.scale_amount_min = 0.3
	p.scale_amount_max = 0.75
	p.color = color
	# Fade out over the lifetime (the ramp multiplies `color`).
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1.0, 1.0, 1.0, 1.0))
	ramp.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	p.color_ramp = ramp
	return p

static func _emit(effects: Node, p: CPUParticles2D, pos: Vector2) -> void:
	effects.add_child(p)
	p.global_position = pos
	p.emitting = true
	# Weak capture: Effects (and the arena) can be freed before this fires —
	# same pattern as Health's flash timer.
	var p_ref: WeakRef = weakref(p)
	effects.get_tree().create_timer(p.lifetime + 0.1).timeout.connect(func() -> void:
		var node := p_ref.get_ref() as CPUParticles2D
		if node:
			node.queue_free()
	)

## Flat white with the texture's alpha (times modulate alpha, for the fade).
static func _white() -> ShaderMaterial:
	if _white_material == null:
		var shader := Shader.new()
		shader.code = "shader_type canvas_item;\nvoid fragment() {\n\tCOLOR = vec4(1.0, 1.0, 1.0, COLOR.a);\n}\n"
		_white_material = ShaderMaterial.new()
		_white_material.shader = shader
	return _white_material

## Soft-edged white disc, tinted per burst through the particle colour.
static func _drop() -> Texture2D:
	if _drop_texture == null:
		var n := DROP_TEXTURE_SIZE
		var img := Image.create_empty(n, n, false, Image.FORMAT_RGBA8)
		img.fill(Color(1.0, 1.0, 1.0, 0.0))
		var c := Vector2(n, n) * 0.5
		var r := n * 0.5 - 1.0
		for y in n:
			for x in n:
				var a := clampf(r - Vector2(x + 0.5, y + 0.5).distance_to(c) + 0.5, 0.0, 1.0)
				if a > 0.0:
					img.set_pixel(x, y, Color(1.0, 1.0, 1.0, a))
		_drop_texture = ImageTexture.create_from_image(img)
	return _drop_texture
