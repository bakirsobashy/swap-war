extends SceneTree

## Headless probe for landing dust, jump puffs and weapon trails
## (docs/godot-prompter/plans/motion-fx.md). ArenaHazards with hand-placed
## actors (AI off, driven through the AI's virtual inputs), the swap timer
## stopped, the weapon spawner off and stray weapons purged.
##
##   A. A hard landing (dropped from high up) puffs paper-white dust to both
##      sides at the feet and squashes the body; a normal jump's landing
##      puffs smaller dust without the squash; a step-down too small to
##      matter plays nothing.
##   B. A jump puffs a small cloud at the feet on take-off.
##   C. A melee swing sweeps a trail edged in the swinger's team colour that
##      follows the blade tip (away from the holder), stops sampling when
##      the swing ends and frees itself; a spear's thrust trails too.
##   D. A shot carries a tracer in the shooter's colour that grows from the
##      muzzle and caps at TRACER_LENGTH.
##   E. The respawn forgets the fatal fall; HitFeel's master switch silences
##      dust and trails.
##
## `-s` discipline: runtime load() only, untyped vars, no game-class
## annotations, autoloads via guarded /root paths.

var _fails: int = 0
var hf = null
var dust_color: Color = Color.WHITE

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	hf = root.get_node_or_null("/root/HitFeel")
	var tm = root.get_node_or_null("/root/TeamManager")
	_check(hf != null and tm != null, "HitFeel + TeamManager autoloads present")
	if hf == null or tm == null:
		quit(1)
		return
	tm._swap_timer.stop()
	var audio = root.get_node_or_null("/root/AudioManager")
	if audio:
		audio.sfx_enabled = false
	dust_color = load("res://Scripts/FX/ImpactFX.gd").DUST_COLOR
	await _probe(tm)
	hf.enabled = true
	var verdict := "ALL PASS"
	if _fails > 0:
		verdict = "%d FAILURES" % _fails
	print("\n=== motion_fx_probe: %s ===" % verdict)
	quit(1 if _fails > 0 else 0)

func _check(ok: bool, what: String) -> void:
	print("  %s: %s" % ["PASS" if ok else "FAIL", what])
	if not ok:
		_fails += 1

func _physics(n: int) -> void:
	for i in n:
		await physics_frame

func _palette(team: int) -> Color:
	return load("res://Scripts/Components/TeamPalette.gd").color(team)

func _spawn(inst, pos: Vector2, team: int):
	var actor = load("res://Scenes/actor.tscn").instantiate()
	actor.get_node("AIController").is_ai = false
	actor.position = pos
	inst.get_node("Actors").add_child(actor)
	actor.get_node("Components/TeamMember").team_id = team
	actor.get_node("PickupArea").set_deferred("monitoring", false)
	return actor

## Dust emitters in Effects that aren't in the `before` snapshot (by
## identity: older effects free themselves meanwhile, so child indices shift).
func _dust(effects, before: Array) -> Array:
	var out: Array = []
	for c in effects.get_children():
		if before.has(c):
			continue
		if c is CPUParticles2D and c.color.is_equal_approx(dust_color) and not c.is_queued_for_deletion():
			out.append(c)
	return out

func _trails(effects) -> Array:
	var out: Array = []
	for c in effects.get_children():
		if c.has_method("get_sample_count") and not c.is_queued_for_deletion():
			out.append(c)
	return out

## Physics-step until the actor is grounded (true) or `max_frames` pass.
## Tracks the fastest fall on the way down.
func _until_grounded(actor, max_frames: int) -> Dictionary:
	var peak := 0.0
	var airborne := false
	for i in max_frames:
		await physics_frame
		if not bool(actor._is_grounded):
			airborne = true
			peak = maxf(peak, actor.linear_velocity.y)
		elif airborne:
			return {"landed": true, "peak": peak}
	return {"landed": false, "peak": peak}

func _jump(actor) -> void:
	var ai = actor.get_node("AIController")
	ai.wants_jump = true
	for i in 6:
		await physics_frame
		if not bool(actor._is_grounded):
			break
	ai.wants_jump = false

func _equip(inst, actor, path: String):
	var w = load(path).instantiate()
	inst.add_child(w)
	w.global_position = actor.global_position + Vector2(0, -300)
	await _physics(2)
	actor.get_node("WeaponHolder")._equip_weapon(w)
	await _physics(3)
	w.current_durability = 99
	return w

func _probe(tm) -> void:
	var inst = load("res://Scenes/Arenas/ArenaHazards.tscn").instantiate()
	var spawner = inst.get_node_or_null("WeaponSpawner")
	if spawner:
		spawner.process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(inst)
	current_scene = inst
	await _physics(2)
	tm._swap_timer.stop()
	for w in get_nodes_in_group("weapons"):
		w.queue_free()
	var effects = inst.get_node("Effects")
	var feet: float = hf.TUNING["feet_offset"]
	var hard: float = hf.TUNING["dust_hard_fall_speed"]
	var min_speed: float = hf.TUNING["dust_min_fall_speed"]

	print("\n=== A: landings ===")
	# ~400 px above the main floor (actors rest at y ~97 on its top at 128).
	var faller = _spawn(inst, Vector2(-450.0, -300.0), 0)
	var n0: Array = effects.get_children()
	var res: Dictionary = await _until_grounded(faller, 400)
	var body = faller.get_node("VisualBody")
	print("    landed at y %.0f" % faller.global_position.y)
	_check(bool(res["landed"]) and float(res["peak"]) >= hard,
			"A: the drop lands hard (peak fall %.0f px/s, hard = %.0f)" % [float(res["peak"]), hard])
	var dust: Array = _dust(effects, n0)
	_check(dust.size() == 2, "A: the hard landing puffs dust to both sides (%d emitters)" % dust.size())
	if dust.size() == 2:
		var sides: float = dust[0].direction.x * dust[1].direction.x
		var at_feet: bool = absf(dust[0].global_position.y - (faller.global_position.y + feet)) < 12.0
		_check(sides < 0.0 and at_feet, "A: one cloud each way, at the feet")
		_check(dust[0].amount == int(hf.TUNING["dust_hard_per_side"]), "A: a hard landing is the big cloud (%d per side)" % dust[0].amount)
	_check(body.scale.x > 1.05 and body.scale.y < 0.95, "A: a hard landing squashes the body (%s)" % body.scale)
	await _physics(30)

	# A normal jump: lands above the dust threshold, below the hard one.
	await _jump(faller)
	n0 = effects.get_children()
	res = await _until_grounded(faller, 200)
	var peak: float = res["peak"]
	dust = _dust(effects, n0)
	_check(bool(res["landed"]) and peak >= min_speed and peak < hard,
			"A: a normal jump falls %.0f px/s (dust %.0f..hard %.0f)" % [peak, min_speed, hard])
	_check(dust.size() == 2 and dust[0].amount < int(hf.TUNING["dust_hard_per_side"]) and body.scale == Vector2.ONE,
			"A: its landing puffs smaller dust, no squash")
	await _physics(30)

	# A tiny step-down: airborne, but too slow to matter.
	n0 = effects.get_children()
	faller.global_position += Vector2(0.0, -6.0)
	res = await _until_grounded(faller, 120)
	_check(bool(res["landed"]) and float(res["peak"]) < min_speed and _dust(effects, n0).is_empty(),
			"A: a %.0f px/s step-down plays nothing" % float(res["peak"]))
	await _physics(20)

	print("\n=== B: jump puff ===")
	n0 = effects.get_children()
	await _jump(faller)
	dust = _dust(effects, n0)
	_check(dust.size() == 2 and dust[0].amount == int(hf.TUNING["jump_puff_per_side"]),
			"B: take-off puffs a small cloud (%d emitters)" % dust.size())
	await _until_grounded(faller, 200)
	await _physics(20)

	print("\n=== C: swing trails ===")
	tm.set_team(faller, 2)
	var sword = await _equip(inst, faller, "res://Scenes/Weapons/Sword.tscn")
	sword._attack_cooldown_timer = 0.0
	sword.attack()
	var trails: Array = _trails(effects)
	_check(trails.size() == 1 and trails[0].edge_color.is_equal_approx(_palette(2)),
			"C: a swing starts one trail edged in the swinger's colour")
	if trails.size() == 1:
		var trail = trails[0]
		var trail_ref = weakref(trail)
		var tips: Array = []
		for i in 6:
			await process_frame
			if is_instance_valid(trail):
				tips.append(trail.get_last_tip())
		var moved: bool = tips.size() >= 2 and tips[0].distance_to(tips[tips.size() - 1]) > 2.0
		_check(int(trail.get_sample_count()) >= 2 and moved, "C: the trail samples the moving blade (%d samples)" % int(trail.get_sample_count()))
		var reach: float = (tips[tips.size() - 1] - faller.global_position).length() if tips.size() > 0 else 0.0
		_check(reach > 35.0, "C: it follows the blade TIP, away from the holder (%.0f px)" % reach)
		await create_timer(0.8, true, false, true).timeout
		_check(trail_ref.get_ref() == null, "C: the trail frees itself once the swing is over")
	faller.get_node("WeaponHolder").drop_weapon(false)
	await _physics(5)
	sword.queue_free()
	var spear = await _equip(inst, faller, "res://Scenes/Weapons/Spear.tscn")
	spear._attack_cooldown_timer = 0.0
	spear.attack()
	await _physics(4)
	trails = _trails(effects)
	_check(trails.size() == 1 and int(trails[0].get_sample_count()) >= 2, "C: a spear thrust trails too")

	print("\n=== D: tracers ===")
	var data = load("res://Scripts/Weapons/WeaponData.gd").new()
	data.projectile_speed = 600.0
	data.projectile_lifetime = 3.0
	data.damage = 1.0
	var proj = load("res://Scenes/Weapons/Projectile.tscn").instantiate()
	inst.add_child(proj)
	proj.start(Vector2(-400.0, -600.0), Vector2.RIGHT, data, faller)
	var tracer = proj.get_tracer()
	var max_len: float = proj.TRACER_LENGTH
	_check(tracer != null and tracer.default_color.is_equal_approx(_palette(2)),
			"D: the shot carries a tracer in the shooter's colour")
	await _physics(3)
	var len_early: float = -tracer.points[0].x if tracer else 0.0
	_check(len_early > 0.0 and len_early < max_len, "D: the tracer grows out of the muzzle (%.0f px)" % len_early)
	await _physics(30)
	var len_late: float = -tracer.points[0].x if is_instance_valid(tracer) else 0.0
	_check(is_equal_approx(len_late, max_len), "D: and caps at TRACER_LENGTH (%.0f px)" % len_late)
	proj.queue_free()

	print("\n=== E: respawn + master switch ===")
	faller.get_node("WeaponHolder").drop_weapon(false)
	faller._air_fall_speed = 5000.0
	faller.get_node("Components/Health").die()
	for i in 200:
		await physics_frame
		if faller.visible:
			break
	_check(faller.visible and float(faller._air_fall_speed) < hard,
			"E: the respawn forgets the fatal fall (%.0f px/s)" % float(faller._air_fall_speed))
	await _until_grounded(faller, 200)
	await _physics(30)
	hf.enabled = false
	n0 = effects.get_children()
	await _jump(faller)
	await _until_grounded(faller, 200)
	for w in get_nodes_in_group("weapons"):
		w.queue_free()
	var sword2 = await _equip(inst, faller, "res://Scenes/Weapons/Sword.tscn")
	sword2._attack_cooldown_timer = 0.0
	sword2.attack()
	_check(_dust(effects, n0).is_empty() and _trails(effects).is_empty(),
			"E: master switch off -> no dust, no trail")
	hf.enabled = true

	inst.queue_free()
	await physics_frame
