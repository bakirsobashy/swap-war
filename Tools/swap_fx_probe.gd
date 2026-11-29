extends SceneTree

## Headless probe for the team-swap VFX
## (docs/godot-prompter/plans/team-swap-vfx.md). ArenaHazards with four
## hand-placed actors (AI off), the swap timer stopped; swaps are driven by
## seeding TeamManager's preview and firing its timeout, exactly the path a
## live swap takes.
##
##   A. A timed swap — every fighter whose colour changed gets a ring in its
##      new colour that rides along with it, sheds its OLD colour as droplets
##      and squash-pops; an unchanged AI gets nothing; a dead (hidden) fighter
##      is skipped; the player's ring is the big one; the player's screen-edge
##      glow covers the camera's view in the new colour; the camera kicks;
##      everything frees itself.
##   B. The player keeping their colour still gets the ring and the glow, but
##      no shed and no squash.
##   C. Screen Shake off -> no kick (the rest still plays).
##   D. The match-start roll (randomize_teams) plays nothing; HitFeel's
##      master switch silences the swap moment.
##
## `-s` discipline: runtime load() only, untyped vars, no game-class
## annotations, autoloads via guarded /root paths.

var _fails: int = 0
var tm = null
var hf = null

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	tm = root.get_node_or_null("/root/TeamManager")
	hf = root.get_node_or_null("/root/HitFeel")
	_check(tm != null and hf != null, "TeamManager + HitFeel autoloads present")
	if tm == null or hf == null:
		quit(1)
		return
	_check(tm.has_signal("teams_swapped"), "TeamManager has the teams_swapped signal")
	tm._swap_timer.stop()
	var audio = root.get_node_or_null("/root/AudioManager")
	if audio:
		audio.sfx_enabled = false
	await _probe()
	hf.enabled = true
	var verdict := "ALL PASS"
	if _fails > 0:
		verdict = "%d FAILURES" % _fails
	print("\n=== swap_fx_probe: %s ===" % verdict)
	quit(1 if _fails > 0 else 0)

func _check(ok: bool, what: String) -> void:
	print("  %s: %s" % ["PASS" if ok else "FAIL", what])
	if not ok:
		_fails += 1

func _real(seconds: float) -> void:
	await create_timer(seconds, true, false, true).timeout
	await process_frame

func _palette(team: int) -> Color:
	return load("res://Scripts/Components/TeamPalette.gd").color(team)

func _spawn(inst, x: float, team: int, is_player: bool):
	var actor = load("res://Scenes/actor.tscn").instantiate()
	actor.get_node("AIController").is_ai = false
	if is_player:
		actor.is_player = true
	actor.position = Vector2(x, 78.0)
	inst.get_node("Actors").add_child(actor)
	actor.get_node("Components/TeamMember").team_id = team
	return actor

## Every registered actor's team pinned (ours from `wanted`, any others kept).
func _swap(wanted: Dictionary) -> void:
	var next: Dictionary = {}
	for a in tm._teams.keys():
		next[a] = wanted.get(a, tm.get_team(a))
	tm._next_teams = next
	tm._on_swap_timeout()

func _set_teams(wanted: Dictionary) -> void:
	for a in wanted:
		tm.set_team(a, wanted[a])

func _rings(effects) -> Array:
	var out: Array = []
	for c in effects.get_children():
		if c.has_method("get_target") and not c.is_queued_for_deletion():
			out.append(c)
	return out

func _ring_for(effects, actor):
	for r in _rings(effects):
		if r.get_target() == actor:
			return r
	return null

func _vignettes(effects) -> Array:
	var out: Array = []
	for c in effects.get_children():
		if c.has_method("get_tint") and not c.is_queued_for_deletion():
			out.append(c)
	return out

## Shed bursts (the full-circle spread) added since index `from`.
func _sheds(effects, from: int) -> Array:
	var out: Array = []
	for i in range(from, effects.get_child_count()):
		var c = effects.get_child(i)
		if c is CPUParticles2D and is_equal_approx(c.spread, 180.0):
			out.append(c)
	return out

func _probe() -> void:
	var inst = load("res://Scenes/Arenas/ArenaHazards.tscn").instantiate()
	root.add_child(inst)
	current_scene = inst
	await physics_frame
	await physics_frame
	tm._swap_timer.stop()
	var effects = inst.get_node("Effects")
	var cam = inst.get_node("Camera2D")
	var player = _spawn(inst, -420.0, 0, true)
	var ai1 = _spawn(inst, -320.0, 2, false)
	var ai2 = _spawn(inst, -220.0, 3, false)
	var ai3 = _spawn(inst, -120.0, 1, false)
	for i in 10:
		await physics_frame
	var settings = root.get_node_or_null("/root/SettingsManager")
	var shake_was = settings.screen_shake_enabled if settings else true
	if settings:
		settings.screen_shake_enabled = true

	print("\n=== A: a timed swap ===")
	_set_teams({player: 0, ai1: 2, ai2: 3, ai3: 1})
	await process_frame
	ai3.get_node("Components/Health").die()
	_check(not ai3.visible, "A: ai3 is dead (hidden) before the swap")
	var swapped := [false]
	var on_swapped = func(_old, _new): swapped[0] = true
	tm.teams_swapped.connect(on_swapped)
	cam.trauma = 0.0
	var n0: int = effects.get_child_count()
	_swap({player: 1, ai1: 3, ai2: 3, ai3: 0})
	tm.teams_swapped.disconnect(on_swapped)
	_check(swapped[0], "A: the timed swap emits teams_swapped")
	var pr = _ring_for(effects, player)
	var r1 = _ring_for(effects, ai1)
	_check(pr != null and pr.color.is_equal_approx(_palette(1)), "A: the player gets a ring in their NEW colour")
	_check(r1 != null and r1.color.is_equal_approx(_palette(3)), "A: a changed AI gets a ring in its new colour")
	_check(_ring_for(effects, ai2) == null, "A: an AI keeping its colour gets no ring")
	_check(_ring_for(effects, ai3) == null, "A: a dead (hidden) fighter is skipped")
	var sheds := _sheds(effects, n0)
	var shed_colors: Array = []
	for s in sheds:
		shed_colors.append(s.color)
	_check(sheds.size() == 2 and shed_colors.has(_palette(0)) and shed_colors.has(_palette(2)),
			"A: the changed fighters shed their OLD colours (%d bursts)" % sheds.size())
	var pbody = player.get_node("VisualBody")
	_check(pbody.scale.x > 1.05 and ai1.get_node("VisualBody").scale.x > 1.05
			and ai2.get_node("VisualBody").scale == Vector2.ONE,
			"A: changed fighters squash-pop, the unchanged one doesn't")
	_check(pbody.get_flash_amount() == 0.0, "A: the swap pop doesn't white-flash (that's a hit)")
	var vigs := _vignettes(effects)
	_check(vigs.size() == 1, "A: exactly one screen-edge glow (the player's)")
	if vigs.size() == 1:
		var tint: Color = vigs[0].get_tint()
		_check(Color(tint.r, tint.g, tint.b).is_equal_approx(_palette(1)), "A: the glow is the player's new colour")
		var view: Vector2 = cam.get_viewport_rect().size / cam.zoom
		var rect = vigs[0].get_child(0)
		_check(rect.size.is_equal_approx(view) and vigs[0].global_position.distance_to(cam.get_screen_center_position()) < 1.0,
				"A: the glow covers the camera's view (%s vs %s)" % [rect.size, view])
		_check(vigs[0].z_index < 100, "A: the glow draws under the damage numbers / chips")
	_check(float(cam.trauma) > 0.0, "A: the player's swap kicks the camera (%.2f)" % float(cam.trauma))
	await _real(0.25)
	if pr and r1 and is_instance_valid(pr) and is_instance_valid(r1):
		_check(pr.radius > r1.radius + 10.0, "A: the player's ring is the big one (%.0f vs %.0f)" % [pr.radius, r1.radius])
		ai1.global_position += Vector2(90.0, 0.0)
		await process_frame
		await process_frame
		_check(r1.global_position.distance_to(ai1.global_position) < 1.0, "A: the ring rides along with its fighter")
	await _real(0.8)
	_check(_rings(effects).is_empty() and _vignettes(effects).is_empty(), "A: rings and the glow free themselves")
	_check(pbody.scale == Vector2.ONE, "A: the squash springs back")

	print("\n=== B: the player keeps their colour ===")
	await _real(1.0)    # ai3 respawns
	n0 = effects.get_child_count()
	_swap({player: 1, ai1: 0, ai2: 2, ai3: 3})
	pr = _ring_for(effects, player)
	_check(pr != null and pr.color.is_equal_approx(_palette(1)), "B: the player still gets their ring")
	_check(_vignettes(effects).size() == 1, "B: and the glow")
	var player_shed := false
	for s in _sheds(effects, n0):
		if s.global_position.distance_to(player.global_position) < 30.0:
			player_shed = true
	_check(not player_shed and pbody.scale == Vector2.ONE, "B: but no shed and no squash (nothing changed)")
	_check(_ring_for(effects, ai1) != null and _ring_for(effects, ai2) != null and _ring_for(effects, ai3) != null,
			"B: every changed AI rings (ai3 respawned)")
	await _real(0.8)

	print("\n=== C: Screen Shake off ===")
	if settings:
		settings.screen_shake_enabled = false
		cam.trauma = 0.0
		_swap({player: 2, ai1: 1, ai2: 0, ai3: 2})
		_check(float(cam.trauma) == 0.0 and _ring_for(effects, player) != null,
				"C: no camera kick, the ring still plays")
		settings.screen_shake_enabled = shake_was
		await _real(0.8)

	print("\n=== D: no swap moment ===")
	tm.randomize_teams()
	_check(_rings(effects).is_empty() and _vignettes(effects).is_empty(), "D: the match-start roll plays nothing")
	hf.enabled = false
	_swap({player: 3, ai1: 2, ai2: 1, ai3: 0})
	_check(_rings(effects).is_empty() and _vignettes(effects).is_empty(), "D: master switch off -> nothing")
	hf.enabled = true

	inst.queue_free()
	await physics_frame
