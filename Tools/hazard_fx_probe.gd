extends SceneTree

## Headless probe for the spike-strip sparks
## (docs/godot-prompter/plans/hazard-fx.md). ArenaHazards — its SpikeStrip
## covers x 288..352 with the spike tips at y 96 — with the AI off, the swap
## timer stopped, the spawner off and stray weapons purged.
##
##   A. A fighter landing on the strip: sparks fan up from the spike tips
##      under it (not from its centre), a white flash-star marks the
##      contact, the strip's Visual flashes and fades back to exactly white.
##   B. Every damage tick sparks again — a blocked (respawn-invulnerable)
##      tick too; a fighter beside the strip never sparks.
##   C. A weapon falling onto the strip sparks instead of puffing dust; one
##      falling beside it puffs dust and doesn't spark.
##   D. HitFeel's master switch silences the sparks (the damage still lands).
##
## `-s` discipline: runtime load() only, untyped vars, no game-class
## annotations, autoloads via guarded /root paths.

const STRIP_LEFT := 288.0
const STRIP_RIGHT := 352.0
const SPIKE_TOP := 96.0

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
	print("\n=== hazard_fx_probe: %s ===" % verdict)
	quit(1 if _fails > 0 else 0)

func _check(ok: bool, what: String) -> void:
	print("  %s: %s" % ["PASS" if ok else "FAIL", what])
	if not ok:
		_fails += 1

func _physics(n: int) -> void:
	for i in n:
		await physics_frame

func _real(seconds: float) -> void:
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < end:
		await process_frame

func _new(effects, before: Array) -> Array:
	var out: Array = []
	for c in effects.get_children():
		if not before.has(c) and not c.is_queued_for_deletion():
			out.append(c)
	return out

## Spark bursts: the only particles laid along their flight.
func _sparks(nodes: Array) -> Array:
	var out: Array = []
	for c in nodes:
		if c is CPUParticles2D and c.particle_flag_align_y:
			out.append(c)
	return out

func _dust(nodes: Array) -> Array:
	var out: Array = []
	for c in nodes:
		if c is CPUParticles2D and c.color.is_equal_approx(dust_color) and not is_equal_approx(c.spread, 180.0):
			out.append(c)
	return out

## 4-point flash-stars (Polygon2D + Line2D, 8 outline points).
func _stars(nodes: Array) -> Array:
	var out: Array = []
	for c in nodes:
		if c.get_child_count() == 2 and c.get_child(0) is Polygon2D and c.get_child(0).polygon.size() == 8:
			out.append(c)
	return out

func _spawn(inst, pos: Vector2):
	var actor = load("res://Scenes/actor.tscn").instantiate()
	actor.get_node("AIController").is_ai = false
	actor.get_node("Components/Health").max_health = 10000.0
	actor.position = pos
	inst.get_node("Actors").add_child(actor)
	actor.get_node("Components/TeamMember").team_id = 1
	actor.get_node("PickupArea").set_deferred("monitoring", false)
	return actor

## Every spark burst that appears over `frames` physics steps (engine time:
## headless engine time outruns the wall clock, and a burst frees itself
## ~0.4 s after it fires, so counting at the end would miss early ones).
func _collect_sparks(effects, before: Array, frames: int) -> Array:
	var seen: Array = []
	for i in frames:
		await physics_frame
		for s in _sparks(_new(effects, before)):
			if not seen.has(s):
				seen.append(s)
	return seen

## Physics-step until a spark burst appears (returns it) or `max_frames`.
func _wait_sparks(effects, before: Array, max_frames: int) -> Array:
	for i in max_frames:
		await physics_frame
		var s := _sparks(_new(effects, before))
		if not s.is_empty():
			return s
	return []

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
	await _physics(2)
	var effects = inst.get_node("Effects")
	var strip = inst.get_node("World/Hazards/SpikeStrip")
	var visual = strip.get_node("Visual")
	var spark_hit: int = hf.TUNING["spark_hit"]

	print("\n=== A: a fighter on the spikes ===")
	var before: Array = effects.get_children()
	var victim = _spawn(inst, Vector2(330.0, 20.0))
	var sparks: Array = await _wait_sparks(effects, before, 240)
	_check(sparks.size() == 1, "A: landing on the strip sparks (%d bursts)" % sparks.size())
	if sparks.size() == 1:
		var p: Vector2 = sparks[0].global_position
		_check(is_equal_approx(p.y, SPIKE_TOP) and p.x >= STRIP_LEFT and p.x <= STRIP_RIGHT,
				"A: from the spike tips, inside the strip (%s)" % p)
		_check(absf(p.x - victim.global_position.x) < 30.0, "A: under the fighter (x %.0f vs %.0f)" % [p.x, victim.global_position.x])
		_check(sparks[0].amount == spark_hit and sparks[0].direction.dot(Vector2.UP) > 0.99,
				"A: %d sparks fanning up" % spark_hit)
		var stars := _stars(_new(effects, before))
		_check(not stars.is_empty() and stars[0].global_position.distance_to(p) < 1.0,
				"A: a flash-star marks the contact")
	_check(visual.modulate.r > 1.2, "A: the strip's Visual flashes (%.2f)" % visual.modulate.r)
	await _real(0.3)
	_check(visual.modulate == Color.WHITE, "A: and fades back to exactly white")

	print("\n=== B: ticks ===")
	# Keep the fighter on the spikes (no knockback pop; it rests inside the
	# strip's rect) and count ticks. Not frozen: a frozen body teleported into
	# an Area2D isn't picked up as overlapping right away.
	strip.knockback_impulse = Vector2.ZERO
	victim.global_position = Vector2(320.0, 90.0)
	victim.linear_velocity = Vector2.ZERO
	await _physics(30)
	before = effects.get_children()
	var ticks: int = (await _collect_sparks(effects, before, 69)).size()   # 1.15 s, interval 0.5
	_check(ticks >= 2, "B: every damage tick sparks again (%d bursts in 1.15 s)" % ticks)
	victim.get_node("Components/Health")._invulnerability_timer = 60.0
	var hp_before: float = victim.get_node("Components/Health").current_health
	before = effects.get_children()
	var blocked: int = (await _collect_sparks(effects, before, 42)).size()
	_check(blocked >= 1 and is_equal_approx(victim.get_node("Components/Health").current_health, hp_before),
			"B: a blocked (invulnerable) tick still sparks, no damage (%d bursts)" % blocked)
	victim.get_node("Components/Health")._invulnerability_timer = 0.0
	victim.global_position = Vector2(200.0, 90.0)
	victim.linear_velocity = Vector2.ZERO
	await _physics(30)
	before = effects.get_children()
	_check((await _collect_sparks(effects, before, 42)).is_empty(), "B: a fighter beside the strip never sparks")
	victim.queue_free()
	await _physics(4)

	print("\n=== C: weapons ===")
	before = effects.get_children()
	var w = load("res://Scenes/Weapons/Sword.tscn").instantiate()
	inst.add_child(w)
	w.global_position = Vector2(322.0, -150.0)
	var wsparks: Array = await _wait_sparks(effects, before, 240)
	_check(wsparks.size() == 1 and wsparks[0].amount == int(hf.TUNING["spark_weapon"]),
			"C: a weapon falling onto the strip sparks")
	_check(_dust(_new(effects, before)).is_empty(), "C: and puffs no dust there")
	await _real(0.5)
	before = effects.get_children()
	var w2 = load("res://Scenes/Weapons/Sword.tscn").instantiate()
	inst.add_child(w2)
	w2.global_position = Vector2(-150.0, -150.0)
	var landed := false
	for i in 240:
		await physics_frame
		if not _dust(_new(effects, before)).is_empty():
			landed = true
			break
	_check(landed and _sparks(_new(effects, before)).is_empty(), "C: a weapon landing beside it puffs dust, no sparks")

	print("\n=== D: master switch ===")
	hf.enabled = false
	var v2 = _spawn(inst, Vector2(320.0, 60.0))
	var hp0: float = v2.get_node("Components/Health").current_health
	before = effects.get_children()
	var silent: bool = (await _collect_sparks(effects, before, 60)).is_empty()
	_check(silent and v2.get_node("Components/Health").current_health < hp0,
			"D: master switch off -> no sparks (the damage still lands)")
	hf.enabled = true
	strip.knockback_impulse = Vector2(0.0, -260.0)

	inst.queue_free()
	await physics_frame
