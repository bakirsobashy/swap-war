extends SceneTree

## Stairs, planks and edges, what the newer maps are full of
## (docs/godot-prompter/plans/new-maps.md).
##
##   A. Stairs, fighters: one that stopped on a step stays there, and walks on
##      up from a standstill, on stairs that rise either way.
##   B. Stairs, weapons: dropped over a stair that hangs over a pit they land on
##      it and slide to its foot instead of falling through.
##   C. Edge reflex: a bot that slides toward a pit brakes; too late for that, it
##      jumps for the next island. And only stairs hold a body: one that hangs
##      over the corner of a ledge still slips off.
##   D. A bot whose plan turns round in the middle of a leap lands first.
##   E. Gaps with spikes in them: a full-speed run-up takes off, both ways,
##      without a scratch.
##   F. A bot knocked into sunken spikes climbs out over their wall, alive.
##   G. Planks: Down drops a fighter through them, from below it comes up through
##      them, bots use them as a way down, weapons lie on them and a hammer
##      slammed onto them sends its shockwave.
##
## `-s` discipline: runtime load() only, untyped vars, autoloads via /root.

var _fails: int = 0
var _baker = null
var inst = null
var graph = null

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	var audio = root.get_node_or_null("/root/AudioManager")
	var teams = root.get_node_or_null("/root/TeamManager")
	_check(audio != null and teams != null, "autoloads present")
	if audio == null or teams == null:
		quit(1)
		return
	audio.sfx_enabled = false
	audio.music_enabled = false
	teams._swap_timer.stop()
	_baker = load("res://Scripts/AI/NavBaker.gd")
	await _stairs()
	await _reflex()
	await _leap()
	await _run_ups()
	await _sunken_spikes()
	await _planks()
	var verdict := "ALL PASS"
	if _fails > 0:
		verdict = "%d FAILURES" % _fails
	print("\n=== stairs_edges_probe: %s ===" % verdict)
	quit(1 if _fails > 0 else 0)

func _check(ok: bool, what: String) -> void:
	print("  %s: %s" % ["PASS" if ok else "FAIL", what])
	if not ok:
		_fails += 1

func _physics(n: int) -> void:
	for i in n:
		await physics_frame

## Instanced by hand: no ArenaManager, so no match and no other fighters.
func _open(arena: String) -> void:
	if inst != null:
		current_scene = null
		inst.queue_free()
		await _physics(2)
	print("\n=== %s ===" % arena)
	inst = load("res://Scenes/Arenas/%s.tscn" % arena).instantiate()
	inst.get_node("WeaponSpawner").process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(inst)
	current_scene = inst
	await _physics(2)
	graph = _baker.get_cached(inst)

## A bot with its decisions switched off: the probe gives the orders.
func _puppet(feet: Vector2):
	var actor = load("res://Scenes/actor.tscn").instantiate()
	actor.get_node("AIController").is_ai = true
	actor.position = feet - Vector2(0, 32)
	inst.get_node("Actors").add_child(actor)
	actor.get_node("AIController").machine.current_state = null
	await _physics(30)
	return actor

func _push(actor, velocity: Vector2) -> void:
	PhysicsServer2D.body_set_state(actor.get_rid(), PhysicsServer2D.BODY_STATE_LINEAR_VELOCITY, velocity)

## RigidBody2D ignores a plain position write inside a physics frame.
func _place(actor, feet: Vector2) -> void:
	PhysicsServer2D.body_set_state(actor.get_rid(), PhysicsServer2D.BODY_STATE_TRANSFORM,
			Transform2D(0.0, feet - Vector2(0, 32)))
	_push(actor, Vector2.ZERO)
	await _physics(20)

func _is_dead(actor) -> bool:
	return actor.get_node("Components/Health").is_dead()

func _platform_under(actor):
	var id: int = graph.platform_below(actor.position)
	return graph.platforms[id] if id >= 0 else null

# --- A, B -----------------------------------------------------------------------

func _stairs() -> void:
	await _open("ArenaRing")
	# The steps of the two lower flights: one rises to the left, one to the right.
	var flights := {-1.0: [], 1.0: []}
	for p in graph.platforms:
		if p.ascend != 0 and p.y_top >= 0.0:
			flights[signf(p.ascend)].append(p)
	for up in flights:
		var steps: Array = flights[up]
		steps.sort_custom(func(a, b): return a.y_top > b.y_top)
		_check(steps.size() == 4, "A: a flight of four steps that rises %s" % ["left" if up < 0.0 else "right"])
		if steps.size() != 4:
			continue
		var actor = await _puppet(Vector2(steps[1].center(), steps[1].y_top + 31.0))
		var ctl = actor.get_node("AIController")
		ctl.set_physics_process(false)
		ctl.move_direction = 0.0
		var at: Vector2 = actor.position
		await _physics(60)
		_check(actor.is_grounded() and actor.position.distance_to(at) < 6.0,
				"A: a fighter stands still on a step (%.1f px in a second)" % actor.position.distance_to(at))
		ctl.move_direction = up
		var ticks := 0
		while ticks < 150 and actor.position.y > steps[3].y_top - 28.0:
			await physics_frame
			ticks += 1
		_check(ticks < 150, "A: and walks on up from a standstill, %.1f s to the top" % (ticks / 60.0))
		actor.queue_free()

	var lost: Array = []
	var step = flights[1.0][2]
	for weapon_name in ["Sword", "Pole", "Hammer", "Pistol"]:
		var weapon = root.get_node("/root/WeaponDatabase").get_scene(weapon_name).instantiate()
		weapon.position = Vector2(step.center(), step.y_top - 60.0)
		inst.add_child(weapon)
		await _physics(150)
		var under: int = graph.platform_below(weapon.position) if is_instance_valid(weapon) else -1
		if under < 0 or graph.platforms[under].y_top - weapon.position.y > 40.0:
			lost.append(weapon_name)
		if is_instance_valid(weapon):
			weapon.queue_free()
	_check(lost.is_empty(), "B: weapons dropped on a stair over a pit stay in play %s" % [lost])

# --- C, D -----------------------------------------------------------------------

func _reflex() -> void:
	await _open("ArenaSteppingStones")
	# The outermost island on the left, and the one after it.
	var near = graph.platforms[graph.platform_below(inst.get_node("World/SpawnPoints/SpawnA").position)]
	var bot = await _puppet(Vector2(near.center(), near.y_top))
	for side in [-1.0, 1.0]:
		var edge: float = near.x_max if side > 0.0 else near.x_min
		# Friction alone would stop it right on the edge.
		await _place(bot, Vector2(edge - side * 36.0, near.y_top))
		_push(bot, Vector2(side * 290.0, 0.0))
		await _physics(60)
		var left: float = (edge - bot.position.x) * side
		_check(bot.is_grounded() and left >= 6.0,
				"C: shoved toward the pit, a bot brakes (%d px from the edge)" % left)
	await _place(bot, Vector2(near.x_max - 25.0, near.y_top))
	_push(bot, Vector2(290.0, 0.0))
	await _physics(75)
	var under = _platform_under(bot)
	_check(bot.is_grounded() and under != null and under.x_min > near.x_max and not _is_dead(bot),
			"C: too late to brake, it jumps to the next island")
	bot.get_node("AIController").set_physics_process(false)
	bot.get_node("AIController").move_direction = 0.0
	await _place(bot, Vector2(near.x_max + 12.0, near.y_top - 6.0))
	await _physics(40)
	_check(bot.position.y > near.y_top + 30.0, "C: hanging over a ledge's corner it slips off")
	bot.queue_free()

func _leap() -> void:
	var near = graph.platforms[graph.platform_below(inst.get_node("World/SpawnPoints/SpawnA").position)]
	var far = graph.platforms[graph.platform_below(inst.get_node("World/SpawnPoints/SpawnB").position)]
	var bot = await _puppet(Vector2(near.x_min + 40.0, near.y_top))
	var ctl = bot.get_node("AIController")
	ctl.nav_to(Vector2(far.center(), far.y_top))
	var ticks := 0
	while ticks < 300 and not (bot.position.x > near.x_max and not bot.is_grounded()):
		await physics_frame
		ticks += 1
	# In the air over the pit: now it has to go back.
	ctl.nav_cancel()
	ctl.nav_to(Vector2(near.x_min + 40.0, near.y_top))
	var landed_far := false
	while ticks < 900 and not ctl.nav_arrived() and not _is_dead(bot):
		await physics_frame
		ticks += 1
		landed_far = landed_far or (bot.is_grounded() and far.contains_x(bot.position.x))
	_check(landed_far and ctl.nav_arrived() and near.contains_x(bot.position.x),
			"D: called back in the middle of a leap it lands first, then returns")

# --- E --------------------------------------------------------------------------

func _run_ups() -> void:
	await _open("ArenaHotFloor")
	var trips := 0
	var hurt := 0
	var bot = null
	for p in graph.platforms:
		if not p.hazardous:
			continue
		# The floors on either side of these spikes.
		var left = null
		var right = null
		for q in graph.platforms:
			if q.hazardous or absf(q.y_top - p.y_top) > 100.0:
				continue
			if absf(q.x_max - p.x_min) < 2.0:
				left = q
			if absf(q.x_min - p.x_max) < 2.0:
				right = q
		if left == null or right == null:
			continue
		for way in [[left, right], [right, left]]:
			bot = await _puppet(Vector2(way[0].center(), way[0].y_top))
			var ctl = bot.get_node("AIController")
			var health = bot.get_node("Components/Health")
			ctl.nav_to(Vector2(way[1].center(), way[1].y_top))
			var ticks := 0
			while ticks < 480 and not ctl.nav_arrived() and not health.is_dead():
				await physics_frame
				ticks += 1
			trips += 1 if ctl.nav_arrived() else 0
			hurt += 1 if health.current_health < health.max_health else 0
			bot.queue_free()
			await _physics(2)
	_check(trips == 6 and hurt == 0, "E: over every strip of spikes, both ways (%d of 6 trips, %d hurt)" % [trips, hurt])

# --- F --------------------------------------------------------------------------

func _sunken_spikes() -> void:
	await _open("ArenaBowl")
	var spikes = null
	for p in graph.platforms:
		if p.hazardous:
			spikes = p
	_check(spikes != null, "F: The Bowl has its spikes")
	if spikes == null:
		return
	for x in [spikes.x_min + 24.0, spikes.center(), spikes.x_max - 24.0]:
		var bot = load("res://Scenes/actor.tscn").instantiate()
		bot.get_node("AIController").is_ai = true
		bot.position = Vector2(x, spikes.y_top - 40.0)
		inst.get_node("Actors").add_child(bot)
		bot.get_node("AIController").machine.current_state = null
		var ticks := 0
		await _physics(20)
		while ticks < 180 and not _is_dead(bot):
			var under = _platform_under(bot)
			if bot.is_grounded() and under != null and not under.hazardous:
				break
			await physics_frame
			ticks += 1
		_check(ticks < 180 and not _is_dead(bot),
				"F: out of the spikes in %.1f s with %d health" % [ticks / 60.0, bot.get_node("Components/Health").current_health])
		bot.queue_free()
		await _physics(2)

# --- G --------------------------------------------------------------------------

func _planks() -> void:
	await _open("ArenaRing")
	var planks = null
	for p in graph.platforms:
		if p.kind == &"one_way" and p.ascend == 0:
			planks = p
	_check(planks != null, "G: The Ring has its hanging planks")
	if planks == null:
		return
	# From a little above, like a spawn point: put down exactly on a one-way
	# tile, a body counts as inside it and falls through.
	var actor = await _puppet(Vector2(planks.center(), planks.y_top - 6.0))
	var ctl = actor.get_node("AIController")
	ctl.set_physics_process(false)
	_check(_stands_on(actor, planks.y_top), "G: a fighter stands on them")
	# Near an end and over a seam the tile used to throw it back up on top.
	var thrown_back: Array = []
	for x in [planks.x_min + 20.0, planks.center(), planks.x_max - 20.0]:
		await _place(actor, Vector2(x, planks.y_top - 6.0))
		await _press_down(actor)
		if not actor.is_grounded() or actor.position.y < planks.y_top + 100.0:
			thrown_back.append(int(x))
	_check(thrown_back.is_empty() and not _is_dead(actor),
			"G: Down drops it through, onto the floor below %s" % [thrown_back])
	var bottom_step = null
	for p in graph.platforms:
		if p.ascend != 0 and graph.solid_cells.has(p.cells[0] + Vector2i.DOWN):
			bottom_step = p
	await _place(actor, Vector2(bottom_step.center(), bottom_step.y_top + 20.0))
	var stood := _stands_on(actor, bottom_step.y_top + 31.0, 12.0)
	await _press_down(actor)
	_check(stood and _stands_on(actor, bottom_step.y_top + graph.tile_size),
			"G: and off the bottom step of a stair onto the floor behind it")
	PhysicsServer2D.body_set_state(actor.get_rid(), PhysicsServer2D.BODY_STATE_TRANSFORM,
			Transform2D(0.0, Vector2(planks.center(), planks.y_top + 60.0)))
	_push(actor, Vector2(0.0, -620.0))
	await _physics(90)
	_check(_stands_on(actor, planks.y_top), "G: from below it comes up through them and lands on top")

	var floor_below = graph.platforms[graph.platform_below(Vector2(planks.center(), planks.y_top + 60.0))]
	ctl.set_physics_process(true)
	ctl.nav_to(Vector2(floor_below.center(), floor_below.y_top))
	var dropped := false
	var ticks := 0
	while ticks < 300 and not ctl.nav_arrived():
		await physics_frame
		ticks += 1
		dropped = dropped or ctl.wants_drop
	_check(ctl.nav_arrived() and dropped, "G: a bot takes them as a way down")
	actor.queue_free()

	var db = root.get_node("/root/WeaponDatabase")
	var sword = db.get_scene("Sword").instantiate()
	sword.position = Vector2(planks.center(), planks.y_top - 80.0)
	inst.add_child(sword)
	await _physics(120)
	_check(absf(planks.y_top - sword.position.y) < 40.0, "G: a weapon lies on them")
	sword.queue_free()

	# Swinger and enemy on the planks, the enemy out of the swing's reach.
	var smasher = await _fighter(Vector2(planks.x_min + 70.0, planks.y_top - 32.0), 0)
	var enemy = await _fighter(Vector2(planks.x_min + 220.0, planks.y_top - 32.0), 1)
	var hammer = db.get_scene("Hammer").instantiate()
	inst.add_child(hammer)
	smasher.get_node("WeaponHolder")._equip_weapon(hammer)
	await _physics(12)
	hammer.attack()
	await _physics(60)
	_check(hammer.get_shock_hits().has(enemy), "G: a hammer slammed onto them sends its shockwave")

func _stands_on(actor, surface_y: float, slack: float = 4.0) -> bool:
	return actor.is_grounded() and absf(actor.position.y + 31.0 - surface_y) < slack

func _press_down(actor) -> void:
	var ctl = actor.get_node("AIController")
	ctl.wants_drop = true
	await _physics(2)
	ctl.wants_drop = false
	await _physics(70)

## A frozen body of a team, for the hammer.
func _fighter(at: Vector2, team: int):
	var actor = load("res://Scenes/actor.tscn").instantiate()
	actor.get_node("AIController").is_ai = false
	actor.get_node("PickupArea").monitoring = false
	actor.position = at
	inst.get_node("Actors").add_child(actor)
	actor.get_node("Components/TeamMember").team_id = team
	actor.freeze = true
	await _physics(2)
	return actor
