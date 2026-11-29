extends SceneTree

## Performance benchmark (full-game plan 5.3) — a TOOL, not a pass/fail
## probe (timings depend on the machine): a live ArenaHazards match with AIs
## fighting for SECONDS, sampling the engine's Performance monitors every
## frame and printing a summary.
##
##   godot --headless --path . -s Tools/perf_bench.gd -- [seconds] [mode] [extra_ais]
##
##   mode: "all" (default: every weapon), "bows" (only the Bow spawns — the
##         AI's arc checks), "melee" (melee only), "guns" (Pistol + Rifle
##         only); "vfx_off", or any of them + "+vfx_off", switches HitFeel
##         off (the VFX's share)
##   extra_ais: AIs added on top of the match's 3 (a bigger-match stress).
##
## Windowed (drop --headless) it also reports draw calls. Results go to
## stdout; compare runs on the same machine only. The player stands idle
## (nobody presses keys), so the AIs fight each other and the player.
## `-s` discipline: runtime load() only, untyped vars, /root autoload paths.

var seconds := 30.0
var mode := "all"
var extra_ais := 0

var _proc: Array = []
var _phys: Array = []
var _nodes_peak := 0
var _orphans_peak := 0
var _effects_peak := 0
var _projectiles_peak := 0
var _draw_peak := 0
var _frames := 0
var _nodes_start := 0
var _objects_start := 0

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		seconds = float(args[0])
	if args.size() > 1:
		mode = String(args[1])
	if args.size() > 2:
		extra_ais = int(args[2])
	call_deferred("_run")

func _run() -> void:
	var settings = root.get_node("/root/SettingsManager")
	var db = root.get_node("/root/WeaponDatabase")
	var hf = root.get_node("/root/HitFeel")
	var audio = root.get_node_or_null("/root/AudioManager")
	if audio:
		audio.sfx_enabled = false
	settings.ai_count = 3
	settings.win_mode = 0
	settings.score_target = 9999
	var keep: Array = []
	var weapons_mode := mode.trim_suffix("+vfx_off")
	match weapons_mode:
		"bows":
			keep = ["Bow"]
		"melee":
			for n in db.get_names():
				if db.get_data(n).category == "melee":
					keep.append(n)
		"guns":
			keep = ["Pistol", "Rifle"]
		"noweapons", "empty":
			keep = ["__none__"]   # nothing spawns: bodies + AI only
	if weapons_mode == "empty":
		settings.ai_count = 0     # the player alone: the arena's own cost
	var disabled := PackedStringArray()
	if not keep.is_empty():
		for n in db.get_names():
			if not keep.has(n):
				disabled.append(n)
	settings.disabled_weapons = disabled
	hf.enabled = not mode.ends_with("vfx_off")

	change_scene_to_file("res://Scenes/Arenas/ArenaHazards.tscn")
	for i in 10:
		await process_frame
	for i in extra_ais:
		var ai = load("res://Scenes/actor.tscn").instantiate()
		ai.name = "Extra%d" % i
		ai.position = Vector2(-500.0 + i * 120.0, -100.0)
		current_scene.get_node("Actors").add_child(ai)
	await create_timer(4.0).timeout   # countdown -> PLAYING
	var prof = load("res://Tools/_prof.gd") if ResourceLoader.exists("res://Tools/_prof.gd") else null
	if prof:
		prof.reset()
	_nodes_start = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	_objects_start = int(Performance.get_monitor(Performance.OBJECT_COUNT))
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	var effects = current_scene.get_node("Effects")
	# Wall-clock frame times: the Performance TIME_* monitors are not
	# trustworthy headless (a bare arena read 144 ms "process" at 126 fps).
	var last := Time.get_ticks_usec()
	# Spike attribution: what changed on each frame (effects / weapons /
	# projectiles / nodes deltas, a team swap, a death).
	var tm = root.get_node("/root/TeamManager")
	var swapped := [false]
	tm.teams_swapped.connect(func(_o, _n): swapped[0] = true)
	var died := [0]
	for a in current_scene.get_node("Actors").get_children():
		var h = a.get_node_or_null("Components/Health")
		if h:
			h.died.connect(func(): died[0] += 1)
	var prev_fx: int = effects.get_child_count()
	var prev_w: int = get_nodes_in_group("weapons").size()
	var prev_nodes: int = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	var spikes: Array = []
	while Time.get_ticks_msec() < end:
		await process_frame
		var now := Time.get_ticks_usec()
		_frames += 1
		var ms := (now - last) / 1000.0
		_proc.append(ms)
		last = now
		var fx: int = effects.get_child_count()
		var w: int = get_nodes_in_group("weapons").size()
		var nodes: int = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
		spikes.append({"ms": ms, "fx": fx - prev_fx, "weapons": w - prev_w, "nodes": nodes - prev_nodes,
				"swap": swapped[0], "deaths": died[0]})
		prev_fx = fx
		prev_w = w
		prev_nodes = nodes
		swapped[0] = false
		died[0] = 0
		_nodes_peak = maxi(_nodes_peak, int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)))
		_orphans_peak = maxi(_orphans_peak, int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)))
		_effects_peak = maxi(_effects_peak, effects.get_child_count())
		_projectiles_peak = maxi(_projectiles_peak, get_nodes_in_group("projectiles").size())
		_draw_peak = maxi(_draw_peak, int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
	spikes.sort_custom(func(a, b): return a["ms"] > b["ms"])
	print("worst frames (ms | effects+ weapons+ nodes+ swap deaths):")
	for s in spikes.slice(0, 8):
		print("  %6.2f | fx %+d  weapons %+d  nodes %+d  swap %s  deaths %d" % [s["ms"], s["fx"], s["weapons"], s["nodes"], s["swap"], s["deaths"]])
	var sm = root.get_node_or_null("/root/ScoreManager")
	var kills := 0
	if sm:
		for a in sm._scores.keys():
			kills += int(sm._scores[a])
	print("\n=== perf_bench: mode=%s seconds=%.0f fighters=%d ===" % [mode, seconds, 4 + extra_ais])
	print("frames %d (%.0f fps avg)" % [_frames, _frames / seconds])
	print("frame ms (wall)  avg %.3f  p95 %.3f  p99 %.3f  max %.3f" % [_avg(_proc), _pct(_proc, 0.95), _pct(_proc, 0.99), _max(_proc)])
	print("nodes start %d  peak %d  end %d  | orphans peak %d" % [_nodes_start, _nodes_peak,
			int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)), _orphans_peak])
	print("objects start %d  end %d" % [_objects_start, int(Performance.get_monitor(Performance.OBJECT_COUNT))])
	print("effects children peak %d  | projectiles peak %d  | draw calls peak %d" % [_effects_peak, _projectiles_peak, _draw_peak])
	print("kills %d" % kills)
	if prof:
		var keys: Array = prof.totals.keys()
		keys.sort_custom(func(a, b): return prof.totals[a] > prof.totals[b])
		for k in keys:
			print("  %-16s %7.3f ms/frame  %6.1f us/call  (%d calls)" % [k, prof.totals[k] / 1000.0 / maxf(_frames, 1),
					float(prof.totals[k]) / maxf(prof.counts[k], 1), prof.counts[k]])
	settings.disabled_weapons = PackedStringArray()
	hf.enabled = true
	quit(0)

func _avg(a: Array) -> float:
	var s := 0.0
	for v in a:
		s += v
	return s / maxf(a.size(), 1)

func _max(a: Array) -> float:
	var m := 0.0
	for v in a:
		m = maxf(m, v)
	return m

func _pct(a: Array, p: float) -> float:
	if a.is_empty():
		return 0.0
	var s := a.duplicate()
	s.sort()
	return s[clampi(int(s.size() * p), 0, s.size() - 1)]
