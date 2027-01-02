extends SceneTree

## The moving parts of the maps (docs/godot-prompter/plans/new-maps.md):
## Ferry's raft (MovingPlatform) and Swap Stairs' tiles (SwapTiles), in live
## matches.
##
##   A. Raft, match flow: it waits at its start until GO!, then leaves; the
##      pause stops it; Play Again brings it back to the start.
##   B. Raft, riding: a fighter that stands still and a weapon stay on it over a
##      whole crossing, and a jump straight up comes back down on it.
##   C. Raft, bots: with the bridge above taken away it is the only way over the
##      water, and a bot waits for it, rides it and gets off on the far shore.
##   D. Tiles: side A is solid and side B a ghost; the 2 s preview only
##      announces; the timed swap trades them, collision and look.
##   E. Tiles, bots' map: it is the same graph with new platforms after the
##      swap, and the bridge leaves it as soon as its end is announced.
##   F. A fighter on stairs that go away comes down on the floor below, alive;
##      a swap that is called off changes nothing; Play Again starts on side A.
##
## `-s` discipline: runtime load() only, untyped vars, autoloads via /root.

var _fails: int = 0
var am = null
var tm = null

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	am = root.get_node_or_null("/root/ArenaManager")
	tm = root.get_node_or_null("/root/TeamManager")
	var settings = root.get_node_or_null("/root/SettingsManager")
	var audio = root.get_node_or_null("/root/AudioManager")
	_check(am != null and tm != null and settings != null and audio != null, "autoloads present")
	if am == null or tm == null or settings == null or audio == null:
		quit(1)
		return
	audio.sfx_enabled = false
	audio.music_enabled = false
	settings.ai_count = 1              # properties, never the persisting setters
	settings.win_mode = 0
	settings.score_target = 9999
	await _raft_match()
	await _raft_ride()
	await _raft_bot()
	await _swap_tiles()
	var verdict := "ALL PASS"
	if _fails > 0:
		verdict = "%d FAILURES" % _fails
	print("\n=== moving_parts_probe: %s ===" % verdict)
	quit(1 if _fails > 0 else 0)

func _check(ok: bool, what: String) -> void:
	print("  %s: %s" % ["PASS" if ok else "FAIL", what])
	if not ok:
		_fails += 1

func _physics(n: int) -> void:
	for i in n:
		await physics_frame

## More ticks a second, each still 1/60 s of game time.
func _fast_forward(times: int) -> void:
	Engine.time_scale = times
	Engine.physics_ticks_per_second = 60 * times
	Engine.max_physics_steps_per_frame = maxi(8, 2 * times)

## RigidBody2D ignores a plain position write inside a physics frame.
func _place(body, pos: Vector2) -> void:
	PhysicsServer2D.body_set_state(body.get_rid(), PhysicsServer2D.BODY_STATE_TRANSFORM, Transform2D(0.0, pos))
	PhysicsServer2D.body_set_state(body.get_rid(), PhysicsServer2D.BODY_STATE_LINEAR_VELOCITY, Vector2.ZERO)
	await _physics(2)

## ArenaManager starts a match in every arena that becomes the current scene,
## also in one the probe opens by hand, unless it is deaf to it.
func _set_matches(on: bool) -> void:
	if on and not scene_changed.is_connected(am._on_scene_changed):
		scene_changed.connect(am._on_scene_changed)
	elif not on and scene_changed.is_connected(am._on_scene_changed):
		scene_changed.disconnect(am._on_scene_changed)
		am._state = am.MatchState.IDLE

func _open(inst) -> void:
	inst.get_node("WeaponSpawner").process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(inst)
	current_scene = inst

func _close(inst) -> void:
	current_scene = null
	inst.queue_free()
	await _physics(2)

## A bot with its decisions switched off: the probe gives the orders.
func _puppet(inst, pos: Vector2):
	var actor = load("res://Scenes/actor.tscn").instantiate()
	actor.get_node("AIController").is_ai = true
	actor.position = pos
	inst.get_node("Actors").add_child(actor)
	actor.get_node("AIController").machine.current_state = null
	return actor

# --- A ------------------------------------------------------------------------

func _raft_match() -> void:
	print("\n=== A: the raft in a match ===")
	change_scene_to_file("res://Scenes/Arenas/ArenaFerry.tscn")
	for i in 10:
		await process_frame
	var raft = current_scene.get_node("World/Raft")
	var start: Vector2 = raft.position
	var held := true
	while am.is_countdown():
		await physics_frame
		held = held and raft.position == start
	_check(held, "A: the raft waits at its start until GO!")
	await _physics(int(raft.wait_seconds * 60.0) + 60)
	_check(raft.position.x > start.x + 20.0, "A: then it leaves (%d px after its wait)" % (raft.position.x - start.x))
	paused = true
	var at: Vector2 = raft.position
	await create_timer(0.5, true).timeout
	_check(raft.position == at, "A: the pause stops it")
	paused = false
	am.restart_match()
	await _physics(3)
	_check(raft.position == start and raft.seconds_to_dock(0) == 0.0, "A: Play Again brings it back to the start")

# --- B ------------------------------------------------------------------------

func _raft_ride() -> void:
	print("\n=== B: riding it ===")
	_set_matches(false)
	unload_current_scene()
	await _physics(2)
	var inst = load("res://Scenes/Arenas/ArenaFerry.tscn").instantiate()
	_open(inst)
	_check(get_nodes_in_group("actors").is_empty(), "B: the arena is empty")
	var raft = inst.get_node("World/Raft")
	var rider = _puppet(inst, raft.position + Vector2(-20, -66))
	rider.get_node("AIController").nav_enabled = false
	var sword = root.get_node("/root/WeaponDatabase").get_scene("Sword").instantiate()
	sword.position = raft.position + Vector2(30, -60)
	sword.rotation = PI * 0.5          # lying down, or it still topples on the way
	rider.get_node("PickupArea").monitoring = false
	inst.add_child(sword)
	await _physics(60)
	var rider_at: float = rider.position.x - raft.position.x
	var sword_at: float = sword.position.x - raft.position.x
	var far: float = raft.position.x + raft.travel.x
	var worst := 0.0
	var ticks := 0
	while raft.position.x < far - 1.0 and ticks < 900:
		await physics_frame
		ticks += 1
		worst = maxf(worst, absf(rider.position.x - raft.position.x - rider_at))
	_check(absf(raft.position.x - far) < 2.0, "B: the raft crosses in %.1f s" % (ticks / 60.0))
	_check(worst < 30.0, "B: a fighter standing still is carried along (slips %d px)" % worst)
	_check(absf(sword.position.x - raft.position.x) < 93.0
			and absf(sword.position.x - raft.position.x - sword_at) < 45.0,
			"B: a weapon is carried along (slips %d px)" % absf(sword.position.x - raft.position.x - sword_at))
	# On the way back, at full speed: straight up, no steering.
	while absf(raft.get_speed_x()) < raft.speed - 1.0:
		await physics_frame
	var ctl = rider.get_node("AIController")
	var from: float = rider.position.x - raft.position.x
	ctl.set_physics_process(false)
	ctl.wants_jump = true
	await _physics(2)
	ctl.wants_jump = false
	await _physics(4)
	var flew: bool = not rider.is_grounded()
	while not rider.is_grounded() and rider.position.y < 400.0:
		await physics_frame
	await _physics(5)
	_check(flew and rider.is_grounded() and absf(rider.position.x - raft.position.x - from) < 30.0,
			"B: a jump straight up comes back down on the moving raft (%d px off)" % (rider.position.x - raft.position.x - from))
	await _close(inst)

# --- C ------------------------------------------------------------------------

func _raft_bot() -> void:
	print("\n=== C: a bot takes it ===")
	var inst = load("res://Scenes/Arenas/ArenaFerry.tscn").instantiate()
	# No bridge: only the raft leads across.
	var layer = inst.get_node("World/TileMapLayer")
	for cell in layer.get_used_cells():
		if cell.y < 4 and layer.get_cell_atlas_coords(cell) == Vector2i(5, 4):
			layer.erase_cell(cell)
	_open(inst)
	var bot = _puppet(inst, inst.get_node("World/SpawnPoints/SpawnA").position)
	var ctl = bot.get_node("AIController")
	var raft = inst.get_node("World/Raft")
	await _physics(20)
	_fast_forward(8)
	var goal: Vector2 = inst.get_node("World/SpawnPoints/SpawnD").position
	var rode := 0
	var ticks := 0
	while ticks < 60 * 45 and not ctl.nav_arrived() and not bot.get_node("Components/Health").is_dead():
		if ticks % 20 == 0:
			ctl.nav_to(goal)
		await physics_frame
		ticks += 1
		if bot.is_grounded() and absf(bot.position.x - raft.position.x) < 93.0 and absf(raft.get_speed_x()) > 100.0:
			rode += 1
	_fast_forward(1)
	_check(ctl.nav_arrived() and bot.position.x > 500.0,
			"C: it reaches the far shore in %.1f s (x %d)" % [ticks / 60.0, bot.position.x])
	_check(rode > 120, "C: riding the raft (%.1f s on it)" % (rode / 60.0))
	await _close(inst)

# --- D, E, F --------------------------------------------------------------------

func _swap_tiles() -> void:
	print("\n=== D-F: Swap Stairs ===")
	_set_matches(true)
	change_scene_to_file("res://Scenes/Arenas/ArenaSwapStairs.tscn")
	for i in 10:
		await process_frame
	while am.is_countdown():
		await physics_frame
	tm._swap_timer.stop()              # from here the probe starts every swap
	await process_frame
	await process_frame
	for w in get_nodes_in_group("weapons"):
		w.queue_free()
	current_scene.get_node("WeaponSpawner").process_mode = Node.PROCESS_MODE_DISABLED
	for a in get_nodes_in_group("actors"):
		a.get_node("AIController").is_ai = false   # nobody moves
		a.get_node("Components/Health").invulnerability_duration = 0.0
	var tiles = current_scene.get_node("World/SwapTiles")
	var sides: Array = [tiles.get_node("SideA"), tiles.get_node("SideB")]
	var stair_a: Vector2 = _middle(sides[0], Vector2i(2, 10))
	var stair_b: Vector2 = _middle(sides[1], Vector2i(2, 10))
	var bridge: Vector2 = _middle(sides[1], Vector2i(5, 4))
	var baker = load("res://Scripts/AI/NavBaker.gd")
	var graph = baker.get_cached(current_scene)
	_check(tiles.get_solid_side() == 0 and _is_solid(stair_a) and not _is_solid(stair_b) and not _is_solid(bridge),
			"D: a match starts on side A, side B is only drawn")
	_check(sides[0].modulate == Color.WHITE and sides[1].modulate.a < 0.6, "D: and side B is drawn as a ghost")
	_check(_on_map(graph, stair_a) and not _on_map(graph, stair_b) and not _on_map(graph, bridge),
			"E: the bots' map has side A's stairs only")

	# The player waits on the stairs that are about to go, the other one is out
	# of the way. (A real swap: the timer runs out as in play.)
	var fighters := get_nodes_in_group("actors")
	var player = fighters[0]
	await _place(fighters[1], current_scene.get_node("World/SpawnPoints/SpawnD").global_position)
	await _place(player, stair_a + Vector2(0, -50))
	await _physics(30)
	_check(player.is_grounded() and player.position.y < stair_a.y + 10.0, "D: side A carries a fighter")
	tm._swap_timer.start(2.4)
	while not tiles.is_swap_coming():
		await physics_frame
	var blinked := false
	while tiles.is_swap_coming():
		await process_frame
		blinked = blinked or sides[0].modulate.a < 0.7
		if tiles.is_swap_coming() and not _is_solid(stair_a):
			_check(false, "D: side A must stay solid until the swap")
			break
	tm._swap_timer.stop()
	await _physics(2)
	_check(blinked, "D: the preview blinks and changes nothing yet")
	_check(tiles.get_solid_side() == 1 and not _is_solid(stair_a) and _is_solid(stair_b) and _is_solid(bridge),
			"D: the timed swap trades the sides")
	_check(baker.get_cached(current_scene) == graph, "E: the bots keep the same map object")
	_check(not _on_map(graph, stair_a) and _on_map(graph, stair_b) and _on_map(graph, bridge),
			"E: and it shows side B now")
	await _physics(90)
	_check(player.is_grounded() and player.position.y > stair_a.y + 60.0
			and not player.get_node("Components/Health").is_dead(),
			"F: the fighter on the old stairs comes down on the floor below, alive")
	_check(sides[1].modulate == Color.WHITE, "D: side B has settled to its normal look")

	# The next swap is announced, then called off (sudden death, end of round).
	tm._swap_timer.start(2.2)
	while not tiles.is_swap_coming():
		await physics_frame
	await _physics(3)
	_check(_is_solid(bridge) and not _on_map(graph, bridge) and _on_map(graph, stair_b),
			"E: the bridge leaves the bots' map while it still carries fighters; the stairs stay")
	tm._swap_timer.stop()
	await _physics(5)
	_check(not tiles.is_swap_coming() and tiles.get_solid_side() == 1 and _is_solid(bridge) and _on_map(graph, bridge),
			"F: a swap that is called off changes nothing")
	am.restart_match()
	await _physics(3)
	_check(tiles.get_solid_side() == 0 and _is_solid(stair_a) and not _is_solid(bridge) and _on_map(graph, stair_a),
			"F: Play Again starts on side A")

## The middle of one of the layer's tiles of this kind, in world px.
func _middle(layer, atlas: Vector2i) -> Vector2:
	var cells: Array = layer.get_used_cells_by_id(-1, atlas)
	cells.sort()
	return layer.to_global(layer.map_to_local(cells[cells.size() / 2]))

## Something carries a body here (world or one-way layer).
func _is_solid(at: Vector2) -> bool:
	var ray := PhysicsRayQueryParameters2D.create(at + Vector2(0, -45), at + Vector2(0, 29), 1 | 4)
	return not root.world_2d.direct_space_state.intersect_ray(ray).is_empty()

## The bots' map has a platform whose surface runs through this tile.
func _on_map(graph, at: Vector2) -> bool:
	for p in graph.platforms:
		if p.contains_x(at.x) and absf(p.y_top - at.y) <= graph.tile_size * 0.5 + 1.0:
			return true
	return false
