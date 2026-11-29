extends SceneTree

## Team symbols (colour-blind support, full-game plan 6.1.1; plan
## docs/godot-prompter/plans/team-symbols.md). A live ArenaFlat match with
## 3 AIs (AI switched off so nobody wanders, swap timer driven by hand).
##
##   A. The table: one shape per team colour, all different, named; every
##      outline is a real polygon centred on the origin and about as big as
##      the circle; unknown teams draw nothing; enabled() follows the setting.
##   B. Every fighter wears its team's symbol on the belly: a TeamBadge child
##      of the body sprite (shares the hit-flash material), below the face and
##      inside the body for every shape.
##   C. The HUD scoreboard dot draws each fighter's team symbol.
##   D. The swap preview names the next team by shape: every AI chip and the
##      player's arrow (ActorMarker), and the HUD swap timer (player's team).
##   E. After the swap: badges and dots show the new teams, and every swap
##      ring takes its fighter's new shape.
##   F. Team Symbols off: badges hidden, dots plain circles, no preview
##      symbols, plain rings; back on restores the badges. The Settings row
##      mirrors the setting and the factory default is on.
##
## `-s` discipline: runtime load() only, untyped vars, autoloads via /root.
## The setting is set as a property (never the persisting setter); the
## redraw signal is emitted by hand.

var _fails: int = 0
var tm = null
var am = null
var settings = null
var TS = null

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	tm = root.get_node_or_null("/root/TeamManager")
	am = root.get_node_or_null("/root/ArenaManager")
	settings = root.get_node_or_null("/root/SettingsManager")
	var audio = root.get_node_or_null("/root/AudioManager")
	_check(tm != null and am != null and settings != null, "autoloads present")
	if tm == null or am == null or settings == null:
		quit(1)
		return
	if audio:
		audio.sfx_enabled = false
	settings.ai_count = 3          # properties, never the persisting setters
	settings.win_mode = 0
	var symbols_were: bool = settings.team_symbols_enabled
	settings.team_symbols_enabled = true
	TS = load("res://Scripts/Components/TeamSymbols.gd")
	await _probe()
	settings.team_symbols_enabled = symbols_were
	var verdict := "ALL PASS"
	if _fails > 0:
		verdict = "%d FAILURES" % _fails
	print("\n=== team_symbol_probe: %s ===" % verdict)
	quit(1 if _fails > 0 else 0)

func _check(ok: bool, what: String) -> void:
	print("  %s: %s" % ["PASS" if ok else "FAIL", what])
	if not ok:
		_fails += 1

func _actors() -> Array:
	var out: Array = []
	for a in current_scene.get_node("Actors").get_children():
		if not a.is_queued_for_deletion():
			out.append(a)
	return out

func _badge(actor):
	return actor.get_node("VisualBody").get_team_badge()

## Process frames until `cond` holds or `seconds` of wall time pass.
func _wait_for(cond: Callable, seconds: float) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < end:
		if cond.call():
			return true
		await process_frame
	return cond.call()

func _probe() -> void:
	print("\n=== A: the symbol table ===")
	var palette = load("res://Scripts/Components/TeamPalette.gd")
	var teams: int = palette.COLORS.size()
	var shapes := {}
	var names := {}
	for t in teams:
		shapes[TS.shape(t)] = true
		names[TS.shape_name(t)] = true
	_check(TS.SHAPES.size() == teams and shapes.size() == teams and not shapes.has(-1),
			"A: one distinct shape per team colour (%d teams)" % teams)
	_check(names.size() == teams and not names.has(""), "A: every shape has its own name (%s)" % [names.keys()])
	var geometry_ok := true
	var detail := ""
	for t in teams:
		var pts: PackedVector2Array = TS.points(t, 10.0)
		var box := Rect2(pts[0], Vector2.ZERO) if pts.size() > 0 else Rect2()
		for p in pts:
			box = box.expand(p)
		var c := box.get_center()
		var ok := pts.size() >= 3 and c.length() < 0.5 \
				and box.size.x >= 15.0 and box.size.x <= 25.0 and box.size.y >= 15.0 and box.size.y <= 25.0
		if not ok:
			geometry_ok = false
			detail += " %s:%s" % [TS.shape_name(t), box]
	_check(geometry_ok, "A: every outline is a polygon centred on the origin, 1.5-2.5x the radius across%s" % detail)
	_check(TS.shape(-1) == -1 and TS.shape(teams) == -1 and TS.points(teams, 10.0).is_empty(),
			"A: an unknown team has no shape")
	settings.team_symbols_enabled = false
	var off_reads: bool = TS.enabled()
	settings.team_symbols_enabled = true
	_check(not off_reads and TS.enabled(), "A: enabled() follows the Team Symbols setting")

	print("\n=== B: the belly badge ===")
	change_scene_to_file("res://Scenes/Arenas/ArenaFlat.tscn")
	for i in 8:
		await process_frame
	tm._swap_timer.stop()
	var actors := _actors()
	var player = null
	for a in actors:
		if a.is_player:
			player = a
		a.get_node("AIController").is_ai = false
	await process_frame
	var all_badged := actors.size() == 4
	var bad := ""
	for a in actors:
		var b = _badge(a)
		var want: int = TS.shape(tm.get_team(a))
		if b == null or not b.is_visible_in_tree() or b.get_drawn_shape() != want:
			all_badged = false
			bad += " %s" % a.name
	_check(all_badged, "B: every fighter wears its team's symbol%s" % bad)
	var a0 = actors[0]
	var sprite = a0.get_node("VisualBody/Sprite2D")
	var b0 = _badge(a0)
	_check(b0 != null and b0.get_parent() == sprite and b0.use_parent_material and sprite.material != null,
			"B: the badge is a child of the body sprite and shares its hit-flash material")
	# Inside the 64 px body (local +29 = its bottom edge) and below the mouth
	# (local +2), for every shape.
	var top := INF
	var bottom := -INF
	for t in teams:
		for p in TS.points(t, b0.RADIUS):
			top = minf(top, b0.OFFSET.y + p.y)
			bottom = maxf(bottom, b0.OFFSET.y + p.y)
	_check(top >= 2.0 and bottom <= 29.0, "B: every shape sits on the belly (%.1f to %.1f px)" % [top, bottom])

	print("\n=== C: HUD scoreboard ===")
	var hud = current_scene.get_node_or_null("HUD")
	await process_frame
	var dots_ok := hud != null
	for a in actors:
		var entry = hud._rows.get(a, {}) if hud else {}
		dots_ok = dots_ok and not entry.is_empty() and entry["dot"].get_drawn_shape() == TS.shape(tm.get_team(a))
	_check(dots_ok, "C: each scoreboard dot draws its fighter's team symbol")

	print("\n=== D: swap preview ===")
	tm._swap_timer.start(1.5)           # inside PREVIEW_LEAD: TeamManager rolls now
	var rolled: bool = await _wait_for(func(): return not tm._next_teams.is_empty(), 2.0)
	await process_frame
	var next: Dictionary = tm._next_teams.duplicate()
	var markers_ok := rolled
	for a in actors:
		markers_ok = markers_ok and a.get_node("ActorMarker").get_preview_symbol() == TS.shape(int(next.get(a, -1)))
	_check(markers_ok, "D: every overhead preview (AI chips + the player's arrow) shows the next team's shape")
	var timer = hud._team_timer if hud else null
	_check(timer != null and player != null and timer.get_preview_symbol() == TS.shape(int(next.get(player, -1))),
			"D: the HUD swap timer shows the player's next shape")

	print("\n=== E: after the swap ===")
	var effects = current_scene.get_node("Effects")
	var fx_before: Array = effects.get_children()
	var swapped: bool = await _wait_for(func(): return tm._next_teams.is_empty(), 3.0)
	tm._swap_timer.stop()
	await process_frame
	var applied := swapped
	for a in actors:
		applied = applied and tm.get_team(a) == int(next.get(a, -1))
	_check(applied, "E: the swap applied the previewed teams")
	var after_ok := true
	for a in actors:
		var want: int = TS.shape(tm.get_team(a))
		after_ok = after_ok and _badge(a).get_drawn_shape() == want \
				and hud._rows[a]["dot"].get_drawn_shape() == want
	_check(after_ok, "E: badges and scoreboard dots show the new teams")
	var rings := 0
	var rings_ok := true
	for c in effects.get_children():
		if fx_before.has(c) or not c.has_method("get_drawn_shape") or not c.has_method("get_target"):
			continue
		var target = c.get_target()
		if target == null:
			continue
		rings += 1
		rings_ok = rings_ok and c.get_drawn_shape() == TS.shape(tm.get_team(target))
	_check(rings >= 1 and rings_ok, "E: every swap ring takes its fighter's new shape (%d rings)" % rings)

	print("\n=== F: Team Symbols off ===")
	tm._swap_timer.start(1.5)
	await _wait_for(func(): return not tm._next_teams.is_empty(), 2.0)
	await process_frame
	settings.team_symbols_enabled = false
	settings.setting_changed.emit()
	await process_frame
	var hidden := true
	var plain_dots := true
	var no_preview := true
	for a in actors:
		hidden = hidden and not _badge(a).visible and _badge(a).get_drawn_shape() == -1
		plain_dots = plain_dots and hud._rows[a]["dot"].get_drawn_shape() == -1
		no_preview = no_preview and a.get_node("ActorMarker").get_preview_symbol() == -1
	no_preview = no_preview and timer.get_preview_symbol() == -1
	_check(hidden, "F: off -> no belly badges")
	_check(plain_dots, "F: off -> scoreboard dots are plain circles")
	_check(no_preview, "F: off -> the preview shows colour only (chips, arrow, timer)")
	var ring = load("res://Scripts/FX/PaintRing.gd").spawn(effects, a0, Color.RED, 10.0, 40.0, 4.0, 0.5, 1)
	_check(ring.get_drawn_shape() == -1, "F: off -> swap rings are plain rings")
	tm._swap_timer.stop()
	settings.team_symbols_enabled = true
	settings.setting_changed.emit()
	await process_frame
	var back := true
	for a in actors:
		back = back and _badge(a).visible and _badge(a).get_drawn_shape() == TS.shape(tm.get_team(a))
	_check(back, "F: back on -> every badge returns")

	var panel = load("res://Scenes/UI/SettingsPanel.tscn").instantiate()
	root.add_child(panel)
	await process_frame
	settings.team_symbols_enabled = false
	panel.refresh()
	var row_off: bool = not panel.team_symbols_check.button_pressed
	settings.team_symbols_enabled = true
	panel.refresh()
	_check(row_off and panel.team_symbols_check.button_pressed, "F: the Settings Team Symbols row mirrors the setting")
	_check(settings.SETTINGS_DEFAULTS.get("team_symbols_enabled") == true, "F: Team Symbols defaults on")
	panel.queue_free()
	await process_frame
