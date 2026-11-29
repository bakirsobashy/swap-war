extends SceneTree

## Soak test for leaks and runaway accumulation (perf pass, full-game plan
## 5.3). A live ArenaHazards match — the player plus 3 AIs, every weapon,
## no win — fast-forwarded (Engine.time_scale) through SOAK_GAME_SECONDS of
## fighting, sampled every frame:
##
##   - the weapon scenes are loaded before the first wave (the perf pass moved
##     the ~220 ms load off "GO!")
##   - no orphan nodes ever (a node removed from the tree but never freed)
##   - Effects never holds more than MAX_EFFECTS children (every effect frees
##     itself), projectiles stay under MAX_PROJECTILES, live weapons never
##     exceed the spawner's cap
##   - every OTHER node — the tree minus Effects, Stains (kept by design,
##     capped), weapons, projectiles and AudioManager's one-shot players —
##     stays flat: nothing grows over the match
##   - the match was busy enough to mean something (kills happened)
##
## Timings are not checked (machine-dependent): Tools/perf_bench.gd measures
## those. `-s` discipline: runtime load() only, untyped vars, /root paths.

const SOAK_GAME_SECONDS := 60.0
const TIME_SCALE := 4.0
const MAX_EFFECTS := 80
const MAX_PROJECTILES := 30
## "Other" nodes may wobble this much (an actor dying hides, the HUD
## rebuilds a row...) but must not trend upward.
const OTHER_NODES_SLACK := 12

var _fails: int = 0

func _init() -> void:
	call_deferred("_run")

func _check(ok: bool, what: String) -> void:
	print("  %s: %s" % ["PASS" if ok else "FAIL", what])
	if not ok:
		_fails += 1

func _descendants(n: Node) -> int:
	var c := 1
	for ch in n.get_children():
		c += _descendants(ch)
	return c

func _run() -> void:
	var settings = root.get_node("/root/SettingsManager")
	var db = root.get_node("/root/WeaponDatabase")
	var audio = root.get_node_or_null("/root/AudioManager")
	if audio:
		audio.sfx_enabled = false
	# Properties only — never the persisting setters.
	settings.ai_count = 3
	settings.win_mode = 0
	settings.score_target = 9999
	settings.disabled_weapons = PackedStringArray()

	change_scene_to_file("res://Scenes/Arenas/ArenaHazards.tscn")
	for i in 3:
		await process_frame
	print("\n=== soak: setup ===")
	var warmed := true
	for n in db.get_names():
		warmed = warmed and db._scenes.has(n)
	_check(warmed, "every weapon scene is loaded with the arena, before the first wave")

	await create_timer(4.0).timeout   # countdown -> PLAYING
	Engine.time_scale = TIME_SCALE
	var effects = current_scene.get_node("Effects")
	var stains = current_scene.get_node("Stains")
	var spawner_script = load("res://Scripts/Weapons/WeaponSpawner.gd")
	var cap: int = spawner_script.MAX_ACTIVE_WEAPONS
	var orphans_max := 0
	var fx_max := 0
	var proj_max := 0
	var weapons_max := 0
	var others: Array = []
	var end := Time.get_ticks_msec() + int(SOAK_GAME_SECONDS / TIME_SCALE * 1000.0)
	while Time.get_ticks_msec() < end:
		await process_frame
		orphans_max = maxi(orphans_max, int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)))
		fx_max = maxi(fx_max, effects.get_child_count())
		var projectiles: Array = get_nodes_in_group("projectiles")
		var weapons: Array = get_nodes_in_group("weapons")
		proj_max = maxi(proj_max, projectiles.size())
		weapons_max = maxi(weapons_max, weapons.size())
		var counted := _descendants(effects) + _descendants(stains)
		for w in weapons:
			counted += _descendants(w)
		for p in projectiles:
			counted += _descendants(p)
		if audio:
			counted += audio.get_child_count()
		others.append(int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)) - counted)
	Engine.time_scale = 1.0

	print("\n=== soak: %.0f s of fighting ===" % SOAK_GAME_SECONDS)
	_check(orphans_max == 0, "no orphan nodes (peak %d)" % orphans_max)
	_check(fx_max <= MAX_EFFECTS, "Effects stays bounded (peak %d children)" % fx_max)
	_check(proj_max <= MAX_PROJECTILES, "projectiles stay bounded (peak %d)" % proj_max)
	_check(weapons_max <= cap, "live weapons never pass the spawner's cap (peak %d / %d)" % [weapons_max, cap])
	var lo: int = others.min() if not others.is_empty() else 0
	var hi: int = others.max() if not others.is_empty() else 0
	var first_q: Array = others.slice(0, maxi(others.size() / 4, 1))
	var last_q: Array = others.slice(others.size() * 3 / 4)
	var first_avg := 0.0
	for v in first_q:
		first_avg += v
	first_avg /= maxf(first_q.size(), 1)
	var last_avg := 0.0
	for v in last_q:
		last_avg += v
	last_avg /= maxf(last_q.size(), 1)
	_check(last_avg - first_avg <= OTHER_NODES_SLACK,
			"every other node stays flat (first quarter %.0f, last quarter %.0f, range %d..%d)" % [first_avg, last_avg, lo, hi])
	var sm = root.get_node_or_null("/root/ScoreManager")
	var kills := 0
	if sm:
		for a in sm._scores.keys():
			kills += int(sm._scores[a])
	_check(kills >= 3, "the match was busy (%d kills)" % kills)

	var verdict := "ALL PASS"
	if _fails > 0:
		verdict = "%d FAILURES" % _fails
	print("\n=== match_soak_probe: %s ===" % verdict)
	quit(1 if _fails > 0 else 0)
