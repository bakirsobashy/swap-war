extends SceneTree

## The Bow (new-weapons plan B2: docs/godot-prompter/plans/new-weapons.md):
## hold Attack to draw, let go to loose an arrow that arcs under gravity.
##
##   A. Wiring: registered ranged + charged, arrows have their own art and
##      gravity.
##   B. Draw: holding the trigger draws (drawn sprite), the draw ratio tracks
##      held time, caps at 1, and a full draw glints once at the arrow tip.
##   C. Loosing: a full draw flies at projectile_speed with full power; a
##      quick tap still fires, slower (MIN_SPEED_SHARE) and weaker
##      (min_draw_share); every arrow costs one durability; the cooldown
##      blocks an instant redraw.
##   D. Arrows fall and point where they fly; a full-draw arrow hits for the
##      bow's damage (or a crit), credited to the archer.
##   E. Cancel: cancel_draw and dropping the bow mid-draw fire nothing.
##   F. The player: holding Attack draws, letting go looses.
##   G. AI: the low-arc solution lands on a flat target; with the enemy out
##      of reach it never looses (no hopeless lobs); an AI archer hits a
##      frozen enemy at two distances.
##
## Rig: ArenaHazards instanced manually, swap timer stopped, spawner off,
## stray weapons purged. `-s` discipline: runtime load() only, untyped vars,
## autoloads via /root paths.

const CRIT := 1.5
var _fails: int = 0
var db = null

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	var inst = load("res://Scenes/Arenas/ArenaHazards.tscn").instantiate()
	inst.get_node("WeaponSpawner").process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(inst)
	current_scene = inst
	await _physics(2)
	root.get_node("/root/TeamManager")._swap_timer.stop()
	var audio = root.get_node_or_null("/root/AudioManager")
	if audio:
		audio.sfx_enabled = false
	db = root.get_node("/root/WeaponDatabase")
	for w in get_nodes_in_group("weapons"):
		w.queue_free()
	await _physics(2)
	await _probe(inst)
	var verdict := "ALL PASS"
	if _fails > 0:
		verdict = "%d FAILURES" % _fails
	print("\n=== bow_probe: %s ===" % verdict)
	quit(1 if _fails > 0 else 0)

func _check(ok: bool, what: String) -> void:
	print("  %s: %s" % ["PASS" if ok else "FAIL", what])
	if not ok:
		_fails += 1

func _physics(n: int) -> void:
	for i in n:
		await physics_frame

func _spawn(inst, pos: Vector2, team: int, frozen: bool, ai: bool = false):
	var actor = load("res://Scenes/actor.tscn").instantiate()
	actor.get_node("AIController").is_ai = ai
	actor.get_node("Components/Health").max_health = 10000.0
	actor.position = pos
	inst.get_node("Actors").add_child(actor)
	actor.get_node("Components/TeamMember").team_id = team
	actor.freeze = frozen
	actor.get_node("PickupArea").set_deferred("monitoring", false)
	return actor

func _equip(inst, actor):
	var w = db.get_scene("Bow").instantiate()
	inst.add_child(w)
	w.global_position = actor.global_position + Vector2(0, -300)
	await _physics(2)
	actor.get_node("WeaponHolder")._equip_weapon(w)
	await _physics(12)
	return w

func _arrows() -> Array:
	var out: Array = []
	for p in get_nodes_in_group("projectiles"):
		if not p.is_queued_for_deletion():
			out.append(p)
	return out

func _new_arrow(before: Array):
	for p in _arrows():
		if not before.has(p):
			return p
	return null

## Hold the trigger for `frames` physics ticks (a frozen holder never runs
## Actor-Movement, so the probe drives the bow directly).
func _hold(bow, frames: int) -> void:
	for i in frames:
		bow.set_trigger(true)
		await physics_frame

func _hp(actor) -> float:
	return float(actor.get_node("Components/Health").current_health)

func _glints(effects, before: Array) -> int:
	var n := 0
	for c in effects.get_children():
		if not before.has(c) and c.get_child_count() == 2 and c.get_child(0) is Polygon2D \
				and c.get_child(0).polygon.size() == 8:
			n += 1
	return n

func _probe(inst) -> void:
	var effects = inst.get_node("Effects")
	var data = db.get_data("Bow")
	print("\n=== A: wiring ===")
	_check(data != null and data.category == "ranged" and data.is_charged() and data.draw_time > 0.0,
			"A: the Bow is a charged ranged weapon")
	_check(data.projectile_texture != null and data.projectile_gravity > 0.0, "A: its arrows have their own art and fall")

	var archer = _spawn(inst, Vector2(-560.0, 78.0), 0, true)
	var bow = await _equip(inst, archer)
	print("\n=== B: draw ===")
	var fx0: Array = effects.get_children()
	await _hold(bow, 24)   # 0.4 s of an 0.8 s draw
	_check(bow.is_drawing() and bow._sprite.texture == bow.DRAWN_TEXTURE, "B: holding draws (drawn sprite)")
	var r_half: float = bow.get_draw_ratio()
	_check(absf(r_half - 0.5) < 0.1, "B: the draw tracks held time (%.2f after 0.4 s)" % r_half)
	await _hold(bow, 40)
	_check(is_equal_approx(bow.get_draw_ratio(), 1.0), "B: a full draw caps at 1")
	_check(_glints(effects, fx0) == 1, "B: a full draw glints once at the arrow tip")

	print("\n=== C: loosing ===")
	var before := _arrows()
	var dur0: int = bow.current_durability
	bow.set_trigger(false)
	_check(not bow.is_drawing() and bow._sprite.texture != bow.DRAWN_TEXTURE, "C: letting go looses (rest sprite back)")
	await _physics(2)
	var full = _new_arrow(before)
	_check(full != null and full._sprite.texture == data.projectile_texture, "C: an arrow flies, with arrow art")
	if full:
		_check(absf(full.get_velocity().length() - data.projectile_speed) < 40.0 and is_equal_approx(full.get_power(), 1.0),
				"C: a full draw flies at projectile_speed with full power (%.0f px/s)" % full.get_velocity().length())
		# Flight, while it's still in the air (it hits a wall soon after).
		var vy0: float = full.get_velocity().y
		await _physics(4)
		_check(is_instance_valid(full) and full.get_velocity().y > vy0 + 40.0,
				"D: arrows fall (vy %.0f -> %.0f)" % [vy0, full.get_velocity().y if is_instance_valid(full) else 0.0])
		_check(is_instance_valid(full) and absf(wrapf(full.rotation - full.get_velocity().angle(), -PI, PI)) < 0.01,
				"D: and point where they fly")
	_check(bow.current_durability == dur0 - 1, "C: one arrow, one durability")
	bow.set_trigger(true)
	_check(not bow.is_drawing(), "C: the cooldown blocks an instant redraw")
	await _physics(24)
	before = _arrows()
	await _hold(bow, 1)
	bow.set_trigger(false)
	await _physics(2)
	var tap = _new_arrow(before)
	_check(tap != null, "C: a quick tap still fires")
	if tap:
		var spd: float = tap.get_velocity().length()
		_check(spd < data.projectile_speed * 0.55 and tap.get_power() < data.min_draw_share + 0.05,
				"C: slower and weaker (%.0f px/s, power %.2f)" % [spd, tap.get_power()])

	print("\n=== D: hit ===")
	await _physics(30)
	var target = _spawn(inst, Vector2(-330.0, 70.0), 1, true)
	await _physics(4)
	var hp0 := _hp(target)
	await _hold(bow, 50)
	bow.set_trigger(false)
	for i in 60:
		await physics_frame
		if _hp(target) < hp0:
			break
	var drop := hp0 - _hp(target)
	_check(absf(drop - data.damage) < 0.5 or absf(drop - data.damage * CRIT) < 0.5,
			"D: a full-draw arrow hits for the bow's damage (%.1f)" % drop)
	_check(target.get_node("WeaponHolder").get_last_attacker() == archer, "D: credited to the archer")
	target.global_position = Vector2(-650.0, -400.0)

	print("\n=== E: cancel ===")
	await _physics(24)
	before = _arrows()
	await _hold(bow, 20)
	bow.cancel_draw()
	bow.set_trigger(false)
	await _physics(3)
	_check(_new_arrow(before) == null and not bow.is_drawing(), "E: cancel_draw fires nothing")
	await _hold(bow, 20)
	archer.get_node("WeaponHolder").drop_weapon(false)
	await _physics(3)
	_check(_new_arrow(before) == null and not bow.is_drawing() and bow._sprite.texture != bow.DRAWN_TEXTURE,
			"E: dropping the bow mid-draw fires nothing and un-draws it")
	bow.queue_free()
	await _physics(3)

	print("\n=== F: the player ===")
	var player = _spawn(inst, Vector2(-450.0, -40.0), 2, false)
	player.is_player = true
	await _physics(40)
	var pbow = await _equip(inst, player)
	before = _arrows()
	Input.action_press("Attack")
	await _physics(30)
	_check(pbow.is_drawing(), "F: holding Attack draws")
	Input.action_release("Attack")
	await _physics(3)
	_check(not pbow.is_drawing() and _new_arrow(before) != null, "F: letting go looses an arrow")
	player.queue_free()
	await _physics(3)

	print("\n=== G: AI ===")
	var ctl = load("res://Scripts/Components/AIController.gd")
	var dir: Vector2 = ctl.ballistic_dir(Vector2(500.0, 0.0), 1100.0, 900.0)
	var t: float = 500.0 / (1100.0 * dir.x)
	var y_at: float = 1100.0 * dir.y * t + 0.5 * 900.0 * t * t
	_check(absf(y_at) < 2.0 and dir.y < 0.0, "G: the low-arc solution lands on a flat target (%.1f px off)" % y_at)
	_check(ctl.ballistic_dir(Vector2(5000.0, 0.0), 400.0, 900.0) == Vector2.ZERO, "G: out of reach -> no solution")

	for w in get_nodes_in_group("weapons"):
		w.queue_free()
	var ai = _spawn(inst, Vector2(-560.0, 78.0), 3, false, true)
	await _physics(30)
	var abow = await _equip(inst, ai)
	abow.current_durability = 99
	# The only enemy far out of reach (2000 px straight up): no shot can land,
	# so no arrow — the hopeless 45° lob used to pass the arc check.
	target.global_position = Vector2(-650.0, -2000.0)
	await _physics(30)
	before = _arrows()
	await _physics(120)
	_check(_new_arrow(before) == null, "G: with the enemy out of reach the AI never looses")
	for d in [260.0, 470.0]:
		target.global_position = Vector2(ai.global_position.x + d, 70.0)
		await _physics(3)
		var h0 := _hp(target)
		var hit := false
		for i in 420:
			await physics_frame
			if _hp(target) < h0:
				hit = true
				break
			# Keep the range: the AI may kite; follow it with the target.
			if i % 60 == 0:
				target.global_position = Vector2(clampf(ai.global_position.x + d, -600.0, 200.0), 70.0)
		_check(hit, "G: an AI archer hits a frozen enemy ~%.0f px away" % d)
