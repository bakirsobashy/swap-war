extends SceneTree

## Every arena is fair, finished and fits any screen (the 2027-01 bug fixes:
## docs/godot-prompter/plans/bug-fixes-2027-01.md). Loops over ArenaDatabase,
## so a new arena is checked the day it is registered.
##
##   A. Art: no cell uses the sheet's selection-bracket sprite, and the cloud
##      tiles carry no collision in the arena's tile set.
##   B. Background: under the stains, and bigger than the camera's view on
##      4:3, 16:9, 20:9 and 32:9 screens (with room for the camera shake).
##   C. Walls: where side walls are painted, the boundary's inner faces sit on
##      them, and every gap in the floor is a hole fighters can reach, with the
##      KillZone under it; the roof closes the whole width.
##   D. Plain view: under every weapon drop point is a platform, and drop
##      points and spawn points are clear of the HUD and the touch buttons.
##   E. Live, on ArenaFlat: the weapons that always stayed on the cloud (Staff,
##      Pistol, Rifle) fall from every drop point onto a platform; its deadly
##      floor carries the spike row, without collision.
##
## `-s` discipline: runtime load() only, untyped vars, autoloads via /root.

## The sheet's tile coordinates, as painted in both tile sets.
const BRACKET := Vector2i(0, 3)
const SPIKES := Vector2i(2, 8)
const CLOUD_ROWS := 3                 # (0,0) (0,1) (0,2), two cells wide each

## Canvas sizes the expand stretch gives each screen shape (1152 x 648 base).
const VIEW_SHAPES := {
	"4:3": Vector2(1152, 864), "16:9": Vector2(1152, 648),
	"20:9": Vector2(1440, 648), "32:9": Vector2(2304, 648),
}
const PLAY_SHAPES := {
	"16:10": Vector2i(1152, 720), "16:9": Vector2i(1152, 648),
	"19.5:9": Vector2i(1404, 648), "20:9": Vector2i(1440, 648),
	"21:9": Vector2i(1512, 648),
}
## ArenaCamera never shakes further than this (world px).
const SHAKE_ROOM := 60.0
## A painted column this tall at the arena's edge is a side wall.
const WALL_MIN_CELLS := 5
## Half a weapon sprite, and a standing fighter with its hat.
const WEAPON_HALF := 32.0
const FIGHTER := Vector2(44.0, 98.0)

var _fails: int = 0
var _baker = null

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	var settings = root.get_node_or_null("/root/SettingsManager")
	var audio = root.get_node_or_null("/root/AudioManager")
	if settings == null or audio == null:
		_check(false, "autoloads present")
		quit(1)
		return
	# Properties, never the persisting setters.
	audio.sfx_enabled = false
	audio.music_enabled = false
	settings.ai_count = 3
	settings.touch_layout = {}
	settings.touch_controls_mode = 1   # ALWAYS: the buttons must be on screen
	_baker = load("res://Scripts/AI/NavBaker.gd")
	for entry in load("res://Scripts/Arena/ArenaDatabase.gd").ARENAS:
		print("\n=== %s ===" % entry["name"])
		change_scene_to_file(entry["path"])
		await _physics(30)
		_art_checks()
		_background_checks()
		_wall_checks()
		await _view_checks()
	print("\n=== Flat Arena, live drops ===")
	await _live_drop_checks()
	var verdict := "ALL PASS"
	if _fails > 0:
		verdict = "%d FAILURES" % _fails
	print("\n=== arena_probe: %s ===" % verdict)
	quit(1 if _fails > 0 else 0)

func _check(ok: bool, what: String) -> void:
	print("  %s: %s" % ["PASS" if ok else "FAIL", what])
	if not ok:
		_fails += 1

func _physics(n: int) -> void:
	for i in n:
		await physics_frame

func _layer():
	return current_scene.get_node("World/TileMapLayer")

## Solid world under / over a point (walls and tiles, never one-way slopes).
func _ray(from: Vector2, to: Vector2) -> Dictionary:
	return root.world_2d.direct_space_state.intersect_ray(
			PhysicsRayQueryParameters2D.create(from, to, 1))

# --- A ------------------------------------------------------------------------

func _art_checks() -> void:
	var layer = _layer()
	_check(layer.get_used_cells_by_id(-1, BRACKET).is_empty(),
			"A: no cell is painted with the selection-bracket sprite")
	var solid_clouds: Array = []
	for s in layer.tile_set.get_source_count():
		var source = layer.tile_set.get_source(layer.tile_set.get_source_id(s))
		for y in CLOUD_ROWS:
			var at := Vector2i(0, y)
			if source.has_tile(at) and source.get_tile_data(at, 0).get_collision_polygons_count(0) > 0:
				solid_clouds.append(at)
	_check(solid_clouds.is_empty(), "A: cloud tiles have no collision %s" % [solid_clouds])

# --- B ------------------------------------------------------------------------

func _background_checks() -> void:
	var bg = current_scene.get_node_or_null("Background")
	_check(bg != null and bg.z_index < current_scene.get_node("Stains").z_index,
			"B: it has a Background, under the stains")
	if bg == null:
		return
	var paper: Rect2 = bg.global_transform * bg.get_rect()
	var cam = current_scene.get_node("Camera2D")
	for shape in VIEW_SHAPES:
		var size: Vector2 = VIEW_SHAPES[shape] / cam.zoom
		var view := Rect2(cam.global_position - size * 0.5, size).grow(SHAKE_ROOM)
		_check(paper.encloses(view), "B: the background covers a %s screen" % shape)

# --- C ------------------------------------------------------------------------

func _wall_checks() -> void:
	var layer = _layer()
	var ts: float = layer.tile_set.tile_size.x
	var graph = _baker.bake(current_scene)
	var columns := {}        # x -> painted cells
	var floored := {}        # x -> true where the bottom row is painted
	var used: Rect2i = layer.get_used_rect()
	for cell in layer.get_used_cells():
		columns[cell.x] = int(columns.get(cell.x, 0)) + 1
		if cell.y == used.end.y - 1:
			floored[cell.x] = true
	var left: int = used.position.x
	var right: int = used.end.x - 1
	if columns[left] >= WALL_MIN_CELLS and columns[right] >= WALL_MIN_CELLS:
		_check(absf(graph.bounds_min_x - (left + 1) * ts) < 1.0
				and absf(graph.bounds_max_x - right * ts) < 1.0,
				"C: boundary walls sit on the painted ones (%d..%d)" % [graph.bounds_min_x, graph.bounds_max_x])
		var kill: Rect2 = graph.kill_rect
		for x in range(left + 1, right):
			if floored.has(x):
				continue
			# From one tile above the floor: the ledges overhead don't count.
			var mid: float = (x + 0.5) * ts
			var from := Vector2(mid, (used.end.y - 2) * ts)
			_check(mid > graph.bounds_min_x and mid < graph.bounds_max_x
					and _ray(from, Vector2(mid, kill.position.y)).is_empty()
					and kill.position.x <= x * ts and kill.end.x >= (x + 1) * ts,
					"C: the hole at x %d is open and reachable, the KillZone under it" % mid)
	var open_roof: Array = []
	var above: float = used.position.y * ts - 6.0
	for x in [graph.bounds_min_x + 4.0, 0.0, graph.bounds_max_x - 4.0]:
		if _ray(Vector2(x, above), Vector2(x, above - 2000.0)).is_empty():
			open_roof.append(x)
	_check(open_roof.is_empty(), "C: the roof closes the room from wall to wall %s" % [open_roof])

# --- D ------------------------------------------------------------------------

func _view_checks() -> void:
	var graph = _baker.bake(current_scene)
	var drops := get_nodes_in_group("weapon_spawn_points")
	var off_platform: Array = []
	for m in drops:
		var hit := _ray(m.global_position, m.global_position + Vector2(0, 2000))
		if hit.is_empty() or hit.position.y >= graph.kill_rect.position.y - 1.0:
			off_platform.append(String(m.name))
	_check(drops.size() > 0 and off_platform.is_empty(),
			"D: a platform lies under every drop point %s" % [off_platform])

	var spots := {}   # name -> world rect that has to be in plain view
	for m in drops:
		spots[String(m.name)] = Rect2(m.global_position, Vector2.ZERO).grow(WEAPON_HALF)
	for m in current_scene.get_node("World/SpawnPoints").get_children():
		var hit := _ray(m.global_position, m.global_position + Vector2(0, 2000))
		var feet: Vector2 = hit.get("position", m.global_position)
		spots[String(m.name)] = Rect2(feet - Vector2(FIGHTER.x * 0.5, FIGHTER.y), FIGHTER)
	var hud = current_scene.get_node("HUD")
	for shape in PLAY_SHAPES:
		root.size = PLAY_SHAPES[shape]
		await process_frame
		# Headless has no window, so the HUD picks its smallest phone font: put
		# the full-size one back, or the scoreboard measures 24 px too short.
		hud._row_font_size = 0
		for a in hud._rows:
			hud._apply_row_font(hud._rows[a])
		await process_frame
		await process_frame
		var covers := {}
		for id in ["ScoreCard", "TeamTimer", "GoalChip", "PauseButton"]:
			covers[id] = hud.find_child(id, true, false).get_global_rect()
		for id in ["DropButton", "JumpButton", "AttackButton"]:
			var b = hud.get_node("TouchControls").get_node("%" + id)
			covers[id] = Rect2(b.global_position, b.texture_normal.get_size() * b.scale.abs())
		var to_screen: Transform2D = current_scene.get_viewport().get_canvas_transform()
		var hidden: Array = []
		for spot in spots:
			for id in covers:
				if covers[id].intersects(to_screen * spots[spot]):
					hidden.append("%s behind %s" % [spot, id])
		_check(hidden.is_empty(), "D: %s: drops and spawns in plain view %s" % [shape, hidden])

# --- E ------------------------------------------------------------------------

func _live_drop_checks() -> void:
	# Instanced by hand: no ArenaManager, so no fighters to catch the weapons.
	var inst = load("res://Scenes/Arenas/ArenaFlat.tscn").instantiate()
	inst.get_node("WeaponSpawner").process_mode = Node.PROCESS_MODE_DISABLED
	unload_current_scene()
	root.add_child(inst)
	current_scene = inst
	await _physics(5)
	var spikes = inst.get_node_or_null("World/FloorSpikes")
	_check(spikes != null and not spikes.collision_enabled
			and spikes.get_used_cells_by_id(-1, SPIKES).size() == spikes.get_used_cells().size()
			and spikes.get_used_cells().size() > 0,
			"E: the deadly floor carries a row of spikes, without collision")

	var graph = _baker.bake(inst)
	var db = root.get_node("/root/WeaponDatabase")
	var drops := get_nodes_in_group("weapon_spawn_points")
	var stuck: Array = []
	for weapon_name in ["Staff", "Pistol", "Rifle"]:
		var falling: Array = []
		for m in drops:
			var w = db.get_scene(weapon_name).instantiate()
			w.global_position = m.global_position
			w.rotation = 0.2
			inst.add_child(w)
			falling.append(w)
		await _physics(75)
		for i in falling.size():
			var w = falling[i]
			var landed := false
			for p in graph.platforms:
				if not is_instance_valid(w):
					break
				# Well below the drop point: a solid cloud is a "platform" too.
				landed = landed or (p.y_top > drops[i].global_position.y + 100.0
						and w.global_position.x > p.x_min - 20.0
						and w.global_position.x < p.x_max + 20.0
						and absf(p.y_top - w.global_position.y) < 48.0)
			if not landed:
				stuck.append("%s from %s" % [weapon_name, drops[i].name])
			if is_instance_valid(w):
				w.queue_free()
		await _physics(2)
	_check(stuck.is_empty(), "E: Staff, Pistol and Rifle all land on a platform %s" % [stuck])
