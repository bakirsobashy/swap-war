extends SceneTree

## Fighter hats (roadmap Phase 6.1.2 — the identity that survives swaps;
## docs/godot-prompter/plans/fighter-hats.md). A live ArenaFlat match with
## 3 AIs (AI switched off so nobody wanders).
##
##   A. The table: 4 hats, every texture loads, a deal of 4 is distinct.
##   B. Every spawned fighter wears a hat, all different; the hat rides on
##      VisualBody above the body, shares its hit-flash material, mirrors
##      with the body's facing, and every hat clears the health bar above.
##   C. The HUD scoreboard row shows each fighter's hat.
##   D. A team swap leaves every hat where it was.
##   E. A kill knocks the hat off (a one-piece tumble of the hat's own
##      texture); the respawned fighter wears the same hat again, and it
##      blinks with the body during respawn protection.
##   F. Play Again: each fighter (by name) keeps its hat.
##   G. The post-round row shows the fighter's hat.
##
## `-s` discipline: runtime load() only, untyped vars, autoloads via /root.

var _fails: int = 0
var tm = null
var am = null
var Hats = null

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	tm = root.get_node_or_null("/root/TeamManager")
	am = root.get_node_or_null("/root/ArenaManager")
	var settings = root.get_node_or_null("/root/SettingsManager")
	var audio = root.get_node_or_null("/root/AudioManager")
	_check(tm != null and am != null and settings != null, "autoloads present")
	if tm == null or am == null or settings == null:
		quit(1)
		return
	if audio:
		audio.sfx_enabled = false
	settings.ai_count = 3          # property, never the persisting setter
	settings.win_mode = 0
	Hats = load("res://Scripts/Components/Hats.gd")
	await _probe()
	var verdict := "ALL PASS"
	if _fails > 0:
		verdict = "%d FAILURES" % _fails
	print("\n=== hat_probe: %s ===" % verdict)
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

func _actors() -> Array:
	var out: Array = []
	for a in current_scene.get_node("Actors").get_children():
		if not a.is_queued_for_deletion():
			out.append(a)
	return out

func _hat_ids(actors: Array) -> Dictionary:
	var out := {}
	for a in actors:
		out[String(a.name)] = int(a.get_node("VisualBody").get_hat_id())
	return out

func _probe() -> void:
	print("\n=== A: the hat table ===")
	_check(Hats.count() == 4, "A: four hats (%d)" % Hats.count())
	var all_load := true
	for i in Hats.count():
		all_load = all_load and Hats.texture(i) != null and not String(Hats.hat_name(i)).is_empty()
	_check(all_load, "A: every hat's texture loads")
	var dealt: Array = Hats.deal(4)
	var distinct := {}
	for id in dealt:
		distinct[id] = true
	_check(distinct.size() == 4, "A: a deal of 4 is all different (%s)" % [dealt])

	print("\n=== B: fighters wear them ===")
	change_scene_to_file("res://Scenes/Arenas/ArenaFlat.tscn")
	for i in 8:
		await process_frame
	tm._swap_timer.stop()
	var actors := _actors()
	for a in actors:
		a.get_node("AIController").is_ai = false
	var ids := _hat_ids(actors)
	var seen := {}
	var all_hatted := true
	for k in ids:
		all_hatted = all_hatted and Hats.is_valid(ids[k])
		seen[ids[k]] = true
	_check(actors.size() == 4 and all_hatted, "B: all %d fighters wear a hat (%s)" % [actors.size(), ids])
	_check(seen.size() == actors.size(), "B: no two fighters share a hat")
	var a0 = actors[0]
	var body = a0.get_node("VisualBody")
	var hat = body.get_hat_sprite()
	var body_sprite = body.get_node("Sprite2D")
	_check(hat != null and hat.get_parent() == body and hat.get_index() > body_sprite.get_index(),
			"B: the hat rides on VisualBody, drawn above the body")
	_check(hat != null and hat.material != null and hat.material == body_sprite.material,
			"B: and shares the body's hit-flash material")
	if hat:
		body_sprite.flip_h = not body_sprite.flip_h
		await _physics(2)
		_check(hat.flip_h == body_sprite.flip_h, "B: it mirrors with the body's facing")

	# Every hat must clear the health bar (bar centre -70, 16 px tall, 3 px
	# outline -> its bottom edge at -59 in actor space).
	var bar = a0.get_node("HealthBar2D")
	var bar_bottom: float = bar.position.y + 8.0 + 3.0
	var worst := -INF
	var keep: int = body.get_hat_id()
	for id in Hats.count():
		body.set_hat(id)
		var h = body.get_hat_sprite()
		# Opaque top, not the 64 px texture box: hats have transparent rows.
		var used: Rect2i = h.texture.get_image().get_used_rect()
		var top_local: float = h.position.y + (float(used.position.y) - h.texture.get_height() * 0.5) * h.scale.y
		worst = maxf(worst, bar_bottom - top_local)
	body.set_hat(keep)
	_check(worst < -2.0, "B: every hat clears the health bar (closest gap %.1f px)" % -worst)

	print("\n=== C: HUD scoreboard ===")
	var hud = current_scene.get_node_or_null("HUD")
	await process_frame
	var rows_ok := hud != null
	if hud:
		for a in actors:
			var entry = hud._rows.get(a, {})
			rows_ok = rows_ok and not entry.is_empty() and entry["hat"].texture == a.get_node("VisualBody").get_hat_texture()
	_check(rows_ok, "C: each scoreboard row shows its fighter's hat")

	print("\n=== D: swaps ===")
	var before_swap := _hat_ids(actors)
	var next := {}
	for a in tm._teams.keys():
		next[a] = (tm.get_team(a) + 1) % 4
	tm._next_teams = next
	tm._on_swap_timeout()
	await process_frame
	_check(_hat_ids(actors) == before_swap, "D: a team swap leaves every hat where it was")

	print("\n=== E: kills ===")
	var victim = actors[1]
	var killer = actors[2]
	var victim_hat: int = victim.get_node("VisualBody").get_hat_id()
	var effects = current_scene.get_node("Effects")
	var fx_before: Array = effects.get_children()
	victim.get_node("Components/Health").take_damage(9999.0, killer, Vector2.RIGHT)
	var tumble = null
	for c in effects.get_children():
		if not fx_before.has(c) and c.has_method("get_shards") and c.get_shards().size() == 1:
			tumble = c
	_check(tumble != null and tumble.get_shards()[0].texture == Hats.texture(victim_hat),
			"E: the kill knocks the victim's own hat off")
	await _real(1.8)   # respawn after 1.5 s
	_check(victim.visible and victim.get_node("VisualBody").get_hat_id() == victim_hat
			and victim.get_node("VisualBody").get_hat_sprite().is_visible_in_tree(),
			"E: the respawned fighter wears the same hat")
	# Respawn protection (1.5 s) blinks the whole fighter, hat included.
	var hat_sprite = victim.get_node("VisualBody").get_hat_sprite()
	var hat_alphas := {}
	for i in 30:
		await physics_frame
		hat_alphas[snappedf(hat_sprite.modulate.a, 0.1)] = true
	_check(hat_alphas.has(0.4) and hat_alphas.has(1.0),
			"E: the hat blinks with the body during respawn protection (%s)" % [hat_alphas.keys()])
	await _real(1.4)
	_check(is_equal_approx(hat_sprite.modulate.a, 1.0), "E: the hat is solid again once it ends")

	print("\n=== F: Play Again ===")
	var by_name := _hat_ids(actors)
	am.restart_match()
	for i in 8:
		await process_frame
	var again := _hat_ids(_actors())
	_check(again == by_name, "F: every fighter keeps its hat through Play Again (%s)" % [again])

	print("\n=== G: post-round ===")
	var post = load("res://Scenes/UI/PostRoundMenu.tscn").instantiate()
	root.add_child(post)
	await process_frame
	var someone = _actors()[0]
	var row = post._make_row(someone, 3, 1, true)
	var row_hat = row.get_node_or_null("Hat")
	_check(row_hat != null and row_hat.texture == someone.get_node("VisualBody").get_hat_texture(),
			"G: the post-round row shows the fighter's hat")
	row.free()
	post.queue_free()
	await process_frame
