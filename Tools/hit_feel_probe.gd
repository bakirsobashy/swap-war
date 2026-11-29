extends SceneTree

## Headless probe for hit & kill feel, phase 1
## (docs/godot-prompter/plans/hit-and-kill-feel.md).
##
##   A. Wiring — HitFeel autoload present (hit-stop off by default under
##      headless), ArenaBase carries the Stains layer (z -1) and a camera that
##      takes shake trauma, ArenaFlat's Background draws under the stains.
##   B. Hit-stop — the player's hits (dealt or taken) freeze time and restore
##      it to exactly 1.0 on the real clock; AI-vs-AI hits never touch it;
##      overlapping freezes extend to the latest end, never add up; a pause
##      mid-freeze restores at once and blocks new ones; the master switch
##      silences everything.
##   C. Shake — the player's hit adds camera trauma, AI-vs-AI hits don't, the
##      offset moves while shaking and decays back to exactly zero.
##   D. Stains — a damage kill adds exactly one stain near the death spot in
##      the victim's death-time colour; it survives the respawn and a team
##      change; the player's kill freezes time; an off-map (KillZone) death
##      adds no stain and splashes inside the view; the cap retires the
##      oldest; ArenaManager's Play Again sweep clears them.
##   E. Plumbing + pop — a projectile hands its flight direction to Health;
##      a kill spawns the white death pop and a droplet burst along the blow.
##   F. Hit polish (phase 2) — every hit (AI-vs-AI too) flashes the body full
##      white through its own hit-flash material (modulate untouched), kicks
##      it along the blow and squashes it, then springs back to exactly rest;
##      victim-colour droplets spray in a cone along the blow (the old yellow
##      particles are gone); an ink-outlined star pops on the side the blow
##      came from and frees itself; a crit squashes harder, sprays more, pops
##      a bigger star and a bigger "N!" number; clear_reaction resets; the
##      master switch silences it all.
##   G. Confirmation (phase 3) — the Screen Shake setting off keeps the
##      camera still (and stops a shake in flight); HitFeel plays the hit
##      sound once per hit (AI-vs-AI quieter, crits from the crit set); a
##      credited kill pops a "+1" chip in the killer's colour (big for the
##      player) that rides along with the killer and frees itself; the
##      scorer's scoreboard row bumps and settles, a score reset doesn't.
##
## `-s` discipline: runtime load() only, untyped vars, no game-class
## annotations, autoloads via guarded /root paths. Wall-clock waits use
## timers that ignore time_scale (hit-stop scales it).

var _fails: int = 0
var hf = null

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	hf = root.get_node_or_null("/root/HitFeel")
	_check(hf != null, "A: HitFeel autoload present")
	if hf == null:
		quit(1)
		return
	_check(not bool(hf.hitstop_enabled), "A: hit-stop defaults off under headless (timing probes)")
	# Teams must stay put for the colour checks.
	var team_manager = root.get_node_or_null("/root/TeamManager")
	if team_manager:
		for ch in team_manager.get_children():
			if ch is Timer:
				ch.stop()

	await _probe()

	hf.end_hitstop()
	hf.hitstop_enabled = false
	hf.enabled = true
	var verdict := "ALL PASS"
	if _fails > 0:
		verdict = "%d FAILURES" % _fails
	print("\n=== hit_feel_probe: %s ===" % verdict)
	quit(1 if _fails > 0 else 0)

func _check(ok: bool, what: String) -> void:
	print("  %s: %s" % ["PASS" if ok else "FAIL", what])
	if not ok:
		_fails += 1

## Wait on the REAL clock (Time.get_ticks_msec), the one HitFeel's restore
## uses. A SceneTreeTimer, even with ignore_time_scale, counts frame deltas,
## and headless frame deltas don't track the wall clock while time is
## scaled: a "0.25 s" wait once returned 3 ms after the hit, mid-freeze.
## One extra frame after the deadline so HitFeel's per-frame check has run.
func _real(seconds: float) -> void:
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < end:
		await process_frame
	await process_frame

## AI off (never a second brain in a probe); team AFTER add_child (the
## team-change flash needs the tree), as in auto_attack_probe.
func _spawn(inst, x: float, team: int, is_player: bool):
	var actor = load("res://Scenes/actor.tscn").instantiate()
	actor.get_node("AIController").is_ai = false
	if is_player:
		actor.is_player = true
	actor.position = Vector2(x, 78.0)
	inst.get_node("Actors").add_child(actor)
	actor.get_node("Components/TeamMember").team_id = team
	return actor

func _closest_team(c: Color) -> int:
	var colors = load("res://Scripts/Components/TeamPalette.gd").COLORS
	var best := -1
	var best_d := INF
	for i in colors.size():
		var k: Color = colors[i]
		var d := Vector3(c.r - k.r, c.g - k.g, c.b - k.b).length()
		if d < best_d:
			best_d = d
			best = i
	return best

func _in_view(cam, pos: Vector2) -> bool:
	var half: Vector2 = cam.get_viewport_rect().size / cam.zoom * 0.5
	var c: Vector2 = cam.get_screen_center_position()
	return Rect2(c - half, half * 2.0).has_point(pos)

## Effects children added since index `from`, sorted into the hit's parts.
func _new_fx(effects, from: int) -> Dictionary:
	var out := {"spray": null, "star": null, "number": null, "yellow": false}
	for i in range(from, effects.get_child_count()):
		var c = effects.get_child(i)
		if c is CPUParticles2D:
			out["spray"] = c
			if c.color.is_equal_approx(Color.YELLOW):
				out["yellow"] = true
		elif c.has_method("is_crit"):
			out["number"] = c
		elif c.get_child_count() > 0 and c.get_child(0) is Polygon2D:
			out["star"] = c
	return out

func _star_radius(star) -> float:
	var r := 0.0
	if star != null:
		for p in star.get_child(0).polygon:
			r = maxf(r, p.length())
	return r

func _phase2(inst, effects, ai1, ai2, a1h) -> void:
	print("\n=== F: hit polish (phase 2) ===")
	hf.end_hitstop()
	var body1 = ai1.get_node("VisualBody")
	var spr1 = ai1.get_node("VisualBody/Sprite2D")
	var mat = spr1.material
	_check(mat is ShaderMaterial and mat.shader != null and mat.shader.resource_path.ends_with("hit_flash.gdshader"),
			"F: the body sprite carries the hit-flash shader")
	_check(ai2.get_node("VisualBody/Sprite2D").material != mat, "F: the flash material is per actor")
	await _real(0.5)
	_check(float(body1.get_flash_amount()) == 0.0 and body1.scale == Vector2.ONE,
			"F: at rest: no flash, no squash")

	# --- a normal AI-vs-AI hit from the left (blow points right) ---
	var n0: int = effects.get_child_count()
	var pos0: Vector2 = body1.position
	var color1: Color = a1h._team_color()
	a1h.take_damage(5.0, ai2, Vector2.RIGHT)
	_check(float(body1.get_flash_amount()) == 1.0, "F: a hit flashes the body full white at once (AI-vs-AI too)")
	var m: Color = spr1.modulate
	_check(m.r == 1.0 and m.g == 1.0 and m.b == 1.0, "F: the flash leaves the sprite's modulate alone (%s)" % m)
	var squash_normal: float = body1.scale.x
	_check(body1.scale.x > 1.05 and body1.scale.y < 0.95, "F: the hit squashes the body (%s)" % body1.scale)
	_check((body1.position - pos0).x > 4.0, "F: the body kicks along the blow (%.1f px)" % (body1.position - pos0).x)
	var fx := _new_fx(effects, n0)
	var spray = fx["spray"]
	var star = fx["star"]
	var number = fx["number"]
	_check(not bool(fx["yellow"]), "F: the old yellow hit particles are gone")
	_check(spray != null and spray.direction.dot(Vector2.RIGHT) > 0.99 and is_equal_approx(spray.spread, 35.0),
			"F: droplets spray in a cone along the blow")
	_check(spray != null and spray.color.is_equal_approx(color1) and spray.amount == int(hf.TUNING["hit_drops"]),
			"F: the spray is the victim's colour, hit_drops strong")
	_check(star != null and (star.global_position - ai1.global_position).dot(Vector2.RIGHT) < -10.0,
			"F: the impact star sits on the side the blow came from")
	_check(number != null and not number.is_crit() and not String(number.get_text()).ends_with("!"),
			"F: a normal hit's number has no '!'")
	var normal_star_r := _star_radius(star)
	var star_ref = weakref(star) if star != null else null
	await _real(0.5)
	_check(star_ref != null and star_ref.get_ref() == null, "F: the impact star frees itself")
	_check(float(body1.get_flash_amount()) == 0.0 and body1.scale == Vector2.ONE and not body1.is_reacting(),
			"F: flash and squash spring back to exactly rest")

	# --- a crit from the right ---
	n0 = effects.get_child_count()
	a1h.take_damage(5.0, ai2, Vector2.LEFT, true)
	_check(body1.scale.x > squash_normal + 0.03, "F: a crit squashes harder (%.2f vs %.2f)" % [body1.scale.x, squash_normal])
	fx = _new_fx(effects, n0)
	spray = fx["spray"]
	star = fx["star"]
	number = fx["number"]
	_check(spray != null and spray.amount == int(hf.TUNING["crit_drops"]) and spray.amount > int(hf.TUNING["hit_drops"])
			and spray.direction.dot(Vector2.LEFT) > 0.99, "F: a crit sprays more droplets, along its blow")
	_check(_star_radius(star) > normal_star_r + 4.0,
			"F: a crit pops a bigger star (%.0f vs %.0f)" % [_star_radius(star), normal_star_r])
	_check(number != null and number.is_crit() and String(number.get_text()).ends_with("!"),
			"F: a crit's number reads 'N!'")
	await _real(0.3)
	_check(number != null and is_instance_valid(number) and number.scale.x > 1.2,
			"F: a crit's number rests bigger (%.2f)" % (number.scale.x if is_instance_valid(number) else 0.0))

	# --- reset + master switch ---
	body1.flash()
	body1.punch(Vector2.UP, 1.0)
	body1.clear_reaction()
	_check(float(body1.get_flash_amount()) == 0.0 and body1.scale == Vector2.ONE and not body1.is_reacting(),
			"F: clear_reaction drops a reaction in flight (respawn path)")
	await _real(0.3)
	hf.enabled = false
	n0 = effects.get_child_count()
	a1h.take_damage(5.0, ai2, Vector2.RIGHT)
	fx = _new_fx(effects, n0)
	_check(float(body1.get_flash_amount()) == 0.0 and body1.scale == Vector2.ONE and fx["spray"] == null and fx["star"] == null,
			"F: master switch off -> no flash, punch, spray or star")
	hf.enabled = true

func _clear_voices(audio) -> void:
	for p in audio.get_hit_voices():
		p.stop()
		p.queue_free()
	audio.get_hit_voices()

## Phase 3: HitFeel.on_hit plays the hit through AudioManager's voices.
func _hit_audio(player, enemy, ai2, eh, a1h) -> void:
	print("\n=== G: hit audio ===")
	var audio = root.get_node_or_null("/root/AudioManager")
	if audio == null:
		_check(false, "G: AudioManager autoload present")
		return
	var sfx_was: bool = audio.sfx_enabled
	audio.sfx_enabled = true
	var gain: float = audio.LIBRARY[&"hit"]["gain_db"]
	_clear_voices(audio)
	a1h.take_damage(5.0, ai2, Vector2.RIGHT)
	var v = audio.get_hit_voices()
	_check(v.size() == 1 and is_equal_approx(v[0].volume_db, gain + audio.AI_HIT_GAIN_DB),
			"G: an AI-vs-AI hit sounds once, quieter")
	_clear_voices(audio)
	eh.take_damage(5.0, player, Vector2.LEFT, true)
	hf.end_hitstop()
	v = audio.get_hit_voices()
	_check(v.size() == 1 and audio._library_clips[&"crit"].has(v[0].stream),
			"G: the player's crit sounds once, from the crit set")
	_clear_voices(audio)
	audio.sfx_enabled = sfx_was
	await process_frame

## Newest "+1" kill chip in Effects (null if none).
func _find_chip(effects):
	for i in range(effects.get_child_count() - 1, -1, -1):
		var c = effects.get_child(i)
		if c.has_method("is_big") and not c.is_queued_for_deletion():
			return c
	return null

func _probe() -> void:
	print("\n=== A: wiring ===")
	var flat = load("res://Scenes/Arenas/ArenaFlat.tscn").instantiate()
	var bg = flat.get_node_or_null("Background")
	var flat_stains = flat.get_node_or_null("Stains")
	_check(bg != null and flat_stains != null and int(bg.z_index) < int(flat_stains.z_index),
			"A: ArenaFlat's Background draws under the stains")
	flat.free()

	# ArenaHazards: live actors provably rest on its floor (top y = 128);
	# everyone spawns WEST of the spike strip [288,352].
	var inst = load("res://Scenes/Arenas/ArenaHazards.tscn").instantiate()
	root.add_child(inst)
	current_scene = inst
	await physics_frame
	await physics_frame
	var stains = inst.get_node_or_null("Stains")
	var cam = inst.get_node_or_null("Camera2D")
	var effects = inst.get_node("Effects")
	_check(stains != null and stains.has_method("add_stain") and int(stains.z_index) == -1,
			"A: arena has the Stains layer at z -1")
	_check(cam != null and cam.has_method("add_trauma") and cam.is_in_group("arena_camera"),
			"A: arena camera takes shake trauma")
	if stains == null or cam == null:
		inst.queue_free()
		return

	var player = _spawn(inst, -400.0, 0, true)
	var enemy = _spawn(inst, -300.0, 1, false)
	var ai1 = _spawn(inst, -200.0, 2, false)
	var ai2 = _spawn(inst, -100.0, 3, false)
	for i in 10:
		await physics_frame
	var ph = player.get_node("Components/Health")
	var eh = enemy.get_node("Components/Health")
	var a1h = ai1.get_node("Components/Health")
	var a2h = ai2.get_node("Components/Health")

	print("\n=== E: plumbing ===")
	var data = load("res://Scripts/Weapons/WeaponData.gd").new()
	data.damage = 1.0
	data.knockback = 0.0
	data.critical_chance = 0.0
	var proj = load("res://Scenes/Weapons/Projectile.tscn").instantiate()
	inst.add_child(proj)
	proj.start(Vector2(-500.0, -200.0), Vector2(1.0, -1.0), data, ai2)
	proj._on_body_entered(enemy)
	_check(eh._last_hit_dir.is_equal_approx(Vector2(1.0, -1.0).normalized()),
			"E: a projectile hands its flight direction to Health (got %s)" % eh._last_hit_dir)

	print("\n=== B: hit-stop ===")
	hf.hitstop_enabled = true
	a1h.take_damage(5.0, ai2, Vector2.RIGHT)
	_check(Engine.time_scale == 1.0 and not hf.is_hitstopped(), "B: an AI-vs-AI hit leaves time alone")
	eh.take_damage(5.0, player, Vector2.LEFT)
	_check(Engine.time_scale < 0.1 and hf.is_hitstopped(),
			"B: the player's hit freezes time (scale %.2f)" % Engine.time_scale)
	await _real(0.25)
	_check(Engine.time_scale == 1.0 and not hf.is_hitstopped(),
			"B: time restored to exactly 1.0 after the freeze (scale %.2f, %d ms left)"
			% [Engine.time_scale, maxi(int(hf._hitstop_until_msec) - Time.get_ticks_msec(), 0)])
	ph.take_damage(5.0, enemy, Vector2.RIGHT)
	_check(hf.is_hitstopped(), "B: the player getting hit freezes time")
	hf.end_hitstop()

	hf.hitstop(100)
	var first_end := int(hf._hitstop_until_msec)
	hf.hitstop(20)
	_check(int(hf._hitstop_until_msec) == first_end, "B: a shorter overlapping freeze never adds up")
	hf.hitstop(400)
	_check(int(hf._hitstop_until_msec) > first_end, "B: a longer overlapping freeze extends to the latest end")
	paused = true
	await process_frame
	await process_frame
	_check(Engine.time_scale == 1.0 and not hf.is_hitstopped(), "B: pausing mid-freeze restores time at once")
	hf.hitstop(100)
	_check(not hf.is_hitstopped(), "B: no freeze starts while paused")
	paused = false

	hf.enabled = false
	eh.take_damage(5.0, player, Vector2.LEFT)
	_check(not hf.is_hitstopped(), "B: master switch off -> no freeze")
	hf.enabled = true

	print("\n=== C: shake ===")
	await _real(0.8)
	_check(float(cam.trauma) == 0.0 and cam.offset == Vector2.ZERO, "C: earlier shake decayed to exactly zero")
	a1h.take_damage(5.0, ai2, Vector2.RIGHT)
	_check(float(cam.trauma) == 0.0, "C: AI-vs-AI hits don't shake")
	eh.take_damage(5.0, player, Vector2.LEFT)
	_check(float(cam.trauma) > 0.0, "C: the player's hit adds trauma (%.2f)" % float(cam.trauma))
	hf.end_hitstop()
	var moved := false
	for i in 30:
		await process_frame
		if cam.offset != Vector2.ZERO:
			moved = true
	_check(moved, "C: the camera offset moves while shaking")
	await _real(1.0)
	_check(float(cam.trauma) == 0.0 and cam.offset == Vector2.ZERO, "C: shake decays back to exactly zero offset")

	# Screen Shake setting (phase 3) — set the property, never the setter.
	var settings = root.get_node_or_null("/root/SettingsManager")
	if settings:
		var shake_was: bool = settings.screen_shake_enabled
		settings.screen_shake_enabled = false
		eh.take_damage(5.0, player, Vector2.LEFT)
		hf.end_hitstop()
		await process_frame
		_check(float(cam.trauma) == 0.0 and cam.offset == Vector2.ZERO, "G: Screen Shake off -> the player's hit never moves the camera")
		settings.screen_shake_enabled = true
		eh.take_damage(5.0, player, Vector2.LEFT)
		hf.end_hitstop()
		var had_trauma := float(cam.trauma) > 0.0
		settings.screen_shake_enabled = false
		await process_frame
		_check(had_trauma and float(cam.trauma) == 0.0 and cam.offset == Vector2.ZERO,
				"G: switching Screen Shake off mid-shake stops it at once")
		settings.screen_shake_enabled = shake_was
	else:
		_check(false, "G: SettingsManager autoload present")

	await _phase2(inst, effects, ai1, ai2, a1h)
	await _hit_audio(player, enemy, ai2, eh, a1h)

	print("\n=== D: stains ===")
	var before: int = stains.get_stains().size()
	var victim_color: Color = a1h._team_color()
	var death_pos: Vector2 = ai1.global_position
	a1h.take_damage(999.0, ai2, Vector2.RIGHT)
	_check(bool(a1h.is_dead()), "D: the AI died")
	var list = stains.get_stains()
	_check(list.size() == before + 1, "D: a damage kill adds exactly one stain (%d -> %d)" % [before, list.size()])
	var stain = list[list.size() - 1] if list.size() > 0 else null
	if stain:
		_check(stain.global_position.distance_to(death_pos) < 40.0,
				"D: stain sits at the death spot (%.0f px off)" % stain.global_position.distance_to(death_pos))
		_check(stain.modulate.is_equal_approx(stains.stain_color(victim_color)) and _closest_team(stain.modulate) == 2,
				"D: stain is the victim's death-time colour")

	var pop_found := false
	var burst_found := false
	for e in effects.get_children():
		if e is Sprite2D and e.material != null:
			pop_found = true
		# spread 80 = the kill burst (the per-hit spray is a 35° cone).
		if e is CPUParticles2D and e.direction.dot(Vector2.RIGHT) > 0.99 and is_equal_approx(e.spread, 80.0):
			burst_found = true
	_check(pop_found, "E: the kill spawns the white death pop in Effects")
	_check(burst_found, "E: the droplet burst sprays along the blow")

	var colors = load("res://Scripts/Components/TeamPalette.gd").COLORS
	var chip = _find_chip(effects)
	_check(chip != null and chip.get_text() == "+1" and not chip.is_big() and chip.get_color().is_equal_approx(colors[3]),
			"G: an AI's kill pops a small '+1' in the killer's colour")
	var chip_ref = weakref(chip) if chip != null else null

	if stain:
		var tint: Color = stain.modulate
		await _real(1.8)              # respawn wait is 1.5 s
		_check(not bool(a1h.is_dead()), "D: the victim respawned")
		ai1.get_node("Components/TeamMember").team_id = 0
		await process_frame
		_check(is_instance_valid(stain) and stains.get_stains().has(stain) and stain.modulate.is_equal_approx(tint),
				"D: the stain keeps its colour through the respawn and a team change")
	_check(chip_ref != null and chip_ref.get_ref() == null, "G: the '+1' chip frees itself")

	before = stains.get_stains().size()
	var hud = inst.get_node_or_null("HUD")
	var row = hud._rows[player]["row"] if hud and hud._rows.has(player) else null
	_check(row != null and row.scale == Vector2.ONE, "G: the player's scoreboard row rests at scale 1")
	eh.take_damage(999.0, player, Vector2.LEFT)
	_check(hf.is_hitstopped() and stains.get_stains().size() == before + 1,
			"D: the player's kill freezes time and stains")
	var pchip = _find_chip(effects)
	_check(pchip != null and pchip.is_big() and pchip.get_text() == "+1" and pchip.get_color().is_equal_approx(colors[0]),
			"G: the player's kill pops a big '+1' in the player's colour")
	_check(row != null and row.scale.x > 1.05, "G: the scorer's scoreboard row bumps (%.2f)" % (row.scale.x if row else 0.0))
	if pchip:
		player.global_position += Vector2(120.0, 0.0)
		await process_frame
		await process_frame
		_check(absf(pchip.global_position.x - player.global_position.x) < 2.0,
				"G: the chip rides along with the killer")
	await _real(0.3)
	_check(Engine.time_scale == 1.0, "D: time restored after the kill freeze")
	await _real(0.5)
	_check(row != null and row.scale == Vector2.ONE, "G: the bumped row settles back to scale 1")
	var sm = root.get_node_or_null("/root/ScoreManager")
	if sm and row:
		sm.reset_scores()
		_check(row.scale == Vector2.ONE, "G: a score reset never bumps")

	before = stains.get_stains().size()
	ai2.global_position = Vector2(-100.0, 5000.0)   # far below the view
	a2h.die(true)
	_check(stains.get_stains().size() == before, "D: an off-map death leaves no stain")
	var splash = effects.get_child(effects.get_child_count() - 1)
	_check(splash is CPUParticles2D and _in_view(cam, splash.global_position),
			"D: an off-map death splashes inside the view (at %s)" % splash.global_position)

	var cap := int(stains.max_stains)
	var oldest = stains.get_stains()[0]
	for i in cap + 5:
		stains.add_stain(Vector2(-600.0 + i, -100.0), Color.WHITE, Vector2.ZERO)
	var after = stains.get_stains()
	_check(after.size() == cap and not after.has(oldest), "D: the cap holds at %d and retires the oldest first" % cap)

	var am = root.get_node_or_null("/root/ArenaManager")
	_check(am != null, "D: ArenaManager autoload present")
	if am:
		am._clear_match_leftovers()
		await process_frame
		await process_frame
		_check(stains.get_stains().size() == 0 and stains.get_child_count() == 0,
				"D: the Play Again sweep clears every stain")

	inst.queue_free()
	await physics_frame
