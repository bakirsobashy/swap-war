extends SceneTree

## Every arena can be walked: each platform is reached from every other one
## with easy moves only (docs/godot-prompter/plans/new-maps.md). Loops over
## ArenaDatabase, so a new arena is checked the day it is registered.
##
##   A. Map: with walks, drops, the raft, jumps over at most two tiles and steps
##      of at most one, every platform can be reached and left, never over a
##      hazard. Switching tiles are judged on both sides. The three first arenas
##      are older than these rules: any jump the bots can make counts there, and
##      they may keep sky ledges that nothing leads to.
##   B. Such a platform lies under every spawn point and weapon drop point.
##   C. Physics: one bot tours WALK_LEGS platforms of each arena with the game's
##      own route executor, fast-forwarded: it always arrives and never falls.
##
## `-s` discipline: runtime load() only, untyped vars, autoloads via /root.

## Arenas from before the layout rules.
const OLD_ARENAS := ["flat", "pit", "hazards"]
const EASY_GAP_TILES := 2.0
const EASY_RISE_TILES := 1.0
const SLACK := 8.0                     # px on top of the tile counts
const STEP_TILES := 2.0                # sideways reach of a one-tile step up

const WALK_LEGS := 8
const LEG_SECONDS := 25.0              # game time; a leg takes about 4
const FAST_FORWARD := 8

var _fails: int = 0
var _baker = null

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
	teams._swap_timer.stop()           # the sides are switched by hand below
	_baker = load("res://Scripts/AI/NavBaker.gd")
	for entry in load("res://Scripts/Arena/ArenaDatabase.gd").ARENAS:
		await _arena(entry)
	var verdict := "ALL PASS"
	if _fails > 0:
		verdict = "%d FAILURES" % _fails
	print("\n=== map_reach_probe: %s ===" % verdict)
	quit(1 if _fails > 0 else 0)

func _check(ok: bool, what: String) -> void:
	print("  %s: %s" % ["PASS" if ok else "FAIL", what])
	if not ok:
		_fails += 1

func _physics(n: int) -> void:
	for i in n:
		await physics_frame

func _arena(entry: Dictionary) -> void:
	print("\n=== %s ===" % entry["name"])
	# Instanced by hand: no ArenaManager, so no match and no other fighters.
	var inst = load(entry["path"]).instantiate()
	inst.get_node("WeaponSpawner").process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(inst)
	current_scene = inst
	await _physics(2)
	var graph = _baker.get_cached(inst)
	var switching = inst.get_node_or_null("World/SwapTiles")
	if switching == null:
		_map_checks(inst, graph, entry["id"], "")
		await _walk(inst, graph, "")
	else:
		_map_checks(inst, graph, entry["id"], " (side A)")
		await _walk(inst, graph, " (side A)")
		switching._on_teams_swapped({}, {})
		await _physics(2)
		_map_checks(inst, graph, entry["id"], " (side B)")
		await _walk(inst, graph, " (side B)")
	current_scene = null
	inst.queue_free()
	await _physics(2)

# --- A, B -----------------------------------------------------------------------

func _map_checks(inst, graph, id: String, side: String) -> void:
	var forward := {}
	var back := {}
	for from in graph.edges_by_from:
		for e in graph.edges_by_from[from]:
			if graph.platforms[e.from_id].hazardous or graph.platforms[e.to_id].hazardous:
				continue
			if id in OLD_ARENAS or _is_easy(graph, e):
				forward.get_or_add(e.from_id, []).append(e.to_id)
				back.get_or_add(e.to_id, []).append(e.from_id)
	var spawns: Array = inst.get_node("World/SpawnPoints").get_children()
	var start: int = graph.platform_below(spawns[0].global_position)
	var reached := _flood(start, forward)
	var leaving := _flood(start, back)
	var lost: Array = []
	var count := 0
	for p in graph.platforms:
		if p.hazardous:
			continue
		count += 1
		if reached.has(p.id) and leaving.has(p.id):
			continue
		if id in OLD_ARENAS and not back.has(p.id):
			continue                   # a sky ledge
		lost.append("[%d..%d]@%d" % [p.x_min, p.x_max, p.y_top])
	_check(lost.is_empty(), "A: all %d platforms are reached and left with easy moves%s %s" % [count, side, lost])
	var mixed: Array = []
	for p in graph.platforms:
		for c in p.cells:
			if graph.one_way_cells.get(c) != graph.one_way_cells.get(p.cells[0]):
				mixed.append(c)
	_check(mixed.is_empty(), "A: planks are platforms of their own beside floor and stairs%s %s" % [side, mixed])

	var bad_spawns: Array = []
	for m in spawns:
		var p: int = graph.platform_below(m.global_position)
		if p < 0 or not reached.has(p):
			bad_spawns.append(String(m.name))
	_check(bad_spawns.is_empty(), "B: fighters start on reachable ground%s %s" % [side, bad_spawns])
	var bad_drops: Array = []
	for m in inst.get_node("World/WeaponSpawnPoints").get_children():
		var p: int = graph.platform_below(m.global_position)
		if p < 0 or not (reached.has(p) or id in OLD_ARENAS):
			bad_drops.append(String(m.name))
	_check(bad_drops.is_empty(), "B: weapons drop onto reachable ground%s %s" % [side, bad_drops])

func _is_easy(graph, e) -> bool:
	var a = graph.platforms[e.from_id]
	var b = graph.platforms[e.to_id]
	var ts: float = graph.tile_size
	match String(e.type):
		"jump_across":
			return maxf(b.x_min - a.x_max, a.x_min - b.x_max) <= EASY_GAP_TILES * ts + SLACK
		"jump_up":
			return a.y_top - b.y_top <= EASY_RISE_TILES * ts + SLACK \
					and absf(e.land_x - e.launch_x) <= STEP_TILES * ts + 2.0 * SLACK
	return true                        # walks, drops, getting on and off the raft

func _flood(start: int, links: Dictionary) -> Dictionary:
	var seen := {start: true}
	var open := [start]
	while not open.is_empty():
		for next in links.get(open.pop_back(), []):
			if not seen.has(next):
				seen[next] = true
				open.append(next)
	return seen

# --- C --------------------------------------------------------------------------

func _walk(inst, graph, side: String) -> void:
	seed(7)
	var actor = load("res://Scenes/actor.tscn").instantiate()
	var ctl = actor.get_node("AIController")
	ctl.is_ai = true
	ctl.nav_enabled = true
	actor.position = inst.get_node("World/SpawnPoints").get_child(0).global_position
	inst.get_node("Actors").add_child(actor)
	ctl.machine.current_state = null   # no decisions: the probe gives the orders
	var health = actor.get_node("Components/Health")
	await _physics(20)
	var goals: Array = []
	for p in graph.platforms:
		if not p.hazardous and p.width() >= graph.tile_size - 1.0 \
				and graph.has_path(graph.platform_below(actor.global_position), p.id):
			goals.append(p)
	goals.shuffle()
	goals = goals.slice(0, WALK_LEGS)

	# More ticks a second, each still 1/60 s of game time: time_scale alone
	# would stretch the ticks and drop fighters through the floor.
	Engine.time_scale = FAST_FORWARD
	Engine.physics_ticks_per_second = 60 * FAST_FORWARD
	Engine.max_physics_steps_per_frame = 2 * FAST_FORWARD
	var trouble: Array = []
	for p in goals:
		ctl.nav_cancel()
		var ticks := 0
		while ticks < LEG_SECONDS * 60.0 and not health.is_dead() and not ctl.nav_arrived():
			if ticks % 20 == 0:        # the raft moves, so ask again and again
				ctl.nav_to(Vector2(p.center(), p.y_top - 31.0))
			await physics_frame
			ticks += 1
		if not ctl.nav_arrived():
			trouble.append("%s to [%d..%d]@%d from %s" % ["fell on the way" if health.is_dead()
					else "never arrived", p.x_min, p.x_max, p.y_top, actor.global_position.round()])
			break
		health.current_health = health.max_health
	Engine.time_scale = 1.0
	Engine.physics_ticks_per_second = 60
	Engine.max_physics_steps_per_frame = 8
	_check(trouble.is_empty(), "C: a bot walks to %d platforms%s %s" % [goals.size(), side, trouble])
	actor.queue_free()
	await _physics(2)
