extends SceneTree

## Throwing (new-weapons plan B1: docs/godot-prompter/plans/new-weapons.md).
## Drop_Weapon throws the held weapon along the aim; any weapon hurts on a
## fast hit; the Throwing Axe is built for it and the AI throws it.
##
##   A. Release: throw_weapon leaves the thrower unarmed; the weapon flies
##      along the aim at THROW_SPEED, spinning, can't be picked up mid-throw,
##      keeps the thrower out (collision exception) and leaves a trail.
##   B. Impact: a thrown Sword hits an enemy for its full throw damage (or a
##      crit), credited to the thrower, costs one durability, ends the throw;
##      the thrower's collision exception is gone afterwards.
##   C. Damage curve: nothing below THROW_MIN_DAMAGE_SPEED, scaled between,
##      full at THROW_FULL_DAMAGE_SPEED, capped at THROW_DAMAGE_CAP (a
##      Hammer crit) — no one-shot throws.
##   D. Teammates: a throw through an ally deals nothing and ends the throw.
##   E. A thrown kill scores for the thrower.
##   F. Throwing Axe: built for it — faster and harder than its swing.
##   G. The player's Drop_Weapon input throws; a death still drops gently.
##   H. AI: holding the Throwing Axe with an enemy in a clear lane out of
##      swing reach, it throws; holding a Sword it never does.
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
	var tm = root.get_node_or_null("/root/TeamManager")
	tm._swap_timer.stop()
	var audio = root.get_node_or_null("/root/AudioManager")
	if audio:
		audio.sfx_enabled = false
	db = root.get_node_or_null("/root/WeaponDatabase")
	for w in get_nodes_in_group("weapons"):
		w.queue_free()
	await _physics(2)
	await _probe(inst, tm)
	var verdict := "ALL PASS"
	if _fails > 0:
		verdict = "%d FAILURES" % _fails
	print("\n=== throw_probe: %s ===" % verdict)
	quit(1 if _fails > 0 else 0)

func _check(ok: bool, what: String) -> void:
	print("  %s: %s" % ["PASS" if ok else "FAIL", what])
	if not ok:
		_fails += 1

func _physics(n: int) -> void:
	for i in n:
		await physics_frame

## AI off (unless `ai`), frozen unless `live`, huge health unless `hp`.
func _spawn(inst, pos: Vector2, team: int, frozen: bool, hp: float = 10000.0, ai: bool = false):
	var actor = load("res://Scenes/actor.tscn").instantiate()
	actor.get_node("AIController").is_ai = ai
	actor.get_node("Components/Health").max_health = hp
	actor.position = pos
	inst.get_node("Actors").add_child(actor)
	actor.get_node("Components/TeamMember").team_id = team
	actor.freeze = frozen
	return actor

func _disarm_pickup(actor) -> void:
	actor.get_node("PickupArea").set_deferred("monitoring", false)
	actor.get_node("WeaponHolder").set_physics_process(false)

func _equip(inst, actor, weapon_name: String):
	var w = db.get_scene(weapon_name).instantiate()
	inst.add_child(w)
	w.global_position = actor.global_position + Vector2(0, -300)
	await _physics(2)
	actor.get_node("WeaponHolder")._equip_weapon(w)
	await _physics(12)   # the socket settles on its aim (east)
	return w

func _hp(actor) -> float:
	return float(actor.get_node("Components/Health").current_health)

## Physics-step until `cond` holds or `frames` pass.
func _until(cond: Callable, frames: int) -> bool:
	for i in frames:
		await physics_frame
		if cond.call():
			return true
	return false

func _probe(inst, tm) -> void:
	var effects = inst.get_node("Effects")
	var thrower = _spawn(inst, Vector2(-450.0, 78.0), 0, true)
	var holder = thrower.get_node("WeaponHolder")
	var enemy = _spawn(inst, Vector2(-250.0, 78.0), 1, true)
	_disarm_pickup(enemy)
	await _physics(4)

	print("\n=== A: release ===")
	var sword = await _equip(inst, thrower, "Sword")
	var trails_before: int = 0
	for c in effects.get_children():
		if c.has_method("get_sample_count"):
			trails_before += 1
	var dur0: int = sword.current_durability
	enemy.global_position = Vector2(-600.0, 78.0)   # out of the way for A
	holder.throw_weapon()
	_check(holder.current_weapon == null and not sword.is_held(), "A: the thrower lets go")
	_check(sword.is_thrown() and not sword.can_be_picked_up(), "A: the weapon is mid-throw and can't be picked up")
	_check(sword.get_collision_exceptions().has(thrower), "A: the thrower is kept out while it flies")
	await _physics(2)
	_check(sword.linear_velocity.x > sword.THROW_SPEED * 0.8 and absf(sword.angular_velocity) > 5.0,
			"A: it flies along the aim, spinning (%.0f px/s, %.1f rad/s)" % [sword.linear_velocity.x, sword.angular_velocity])
	var trails_now: int = 0
	for c in effects.get_children():
		if c.has_method("get_sample_count"):
			trails_now += 1
	_check(trails_now > trails_before, "A: it leaves a trail")
	await _until(func(): return not sword.is_thrown(), 180)
	_check(not sword.is_thrown() and not sword.get_collision_exceptions().has(thrower),
			"A: the throw ends (a wall / the floor) and the thrower is no longer excluded")
	sword.queue_free()
	await _physics(3)

	print("\n=== B: impact ===")
	enemy.global_position = Vector2(-300.0, 70.0)
	await _physics(2)
	var s2 = await _equip(inst, thrower, "Sword")
	var dmg: float = db.get_data("Sword").get_throw_damage()
	var hp0 := _hp(enemy)
	dur0 = s2.current_durability
	holder.throw_weapon()
	await _until(func(): return _hp(enemy) < hp0, 60)
	var drop := hp0 - _hp(enemy)
	_check(absf(drop - dmg) < 0.5 or absf(drop - dmg * CRIT) < 0.5,
			"B: a full-speed thrown Sword hits for its throw damage (%.1f, expected %.0f or %.0f)" % [drop, dmg, dmg * CRIT])
	_check(enemy.get_node("WeaponHolder").get_last_attacker() == thrower, "B: the hit is credited to the thrower")
	await _physics(3)
	_check(not s2.is_thrown() and s2.current_durability == dur0 - 1, "B: one hit ends the throw and costs one durability")
	_check(not s2.get_collision_exceptions().has(thrower), "B: the thrower is no longer excluded")
	s2.queue_free()
	await _physics(3)

	print("\n=== C: damage curve ===")
	var probe_w = db.get_scene("Hammer").instantiate()
	inst.add_child(probe_w)
	await _physics(1)
	var h_dmg: float = db.get_data("Hammer").get_throw_damage()
	var minv: float = probe_w.THROW_MIN_DAMAGE_SPEED
	var fullv: float = probe_w.THROW_FULL_DAMAGE_SPEED
	_check(probe_w.throw_damage_at(minv - 1.0) == 0.0, "C: nothing below the minimum impact speed")
	var mid: float = probe_w.throw_damage_at((minv + fullv) * 0.5)
	_check(mid > h_dmg * probe_w.THROW_MIN_DAMAGE_SHARE and mid < h_dmg, "C: scaled in between (%.1f)" % mid)
	_check(is_equal_approx(probe_w.throw_damage_at(fullv), h_dmg), "C: full damage at full speed")
	_check(is_equal_approx(probe_w.throw_damage_at(fullv, true), probe_w.THROW_DAMAGE_CAP),
			"C: a Hammer crit (%.0f) is capped at %.0f" % [h_dmg * CRIT, probe_w.THROW_DAMAGE_CAP])
	probe_w.queue_free()

	print("\n=== D: teammates ===")
	var ally = _spawn(inst, Vector2(-330.0, 70.0), 0, true)
	_disarm_pickup(ally)
	enemy.global_position = Vector2(-600.0, 78.0)
	await _physics(3)
	var s3 = await _equip(inst, thrower, "Sword")
	var ally_hp := _hp(ally)
	holder.throw_weapon()
	var hit_ally: bool = await _until(func(): return not s3.is_thrown(), 60)
	_check(hit_ally and _hp(ally) == ally_hp, "D: a throw through an ally deals nothing and ends")
	s3.queue_free()
	ally.queue_free()
	await _physics(3)

	print("\n=== E: kills score ===")
	var sm = root.get_node_or_null("/root/ScoreManager")
	var weak = _spawn(inst, Vector2(-300.0, 70.0), 2, true, 10.0)
	_disarm_pickup(weak)
	await _physics(4)
	var score0: int = sm.get_score(thrower) if sm else 0
	var s4 = await _equip(inst, thrower, "Sword")
	holder.throw_weapon()
	await _until(func(): return weak.get_node("Components/Health").is_dead(), 60)
	_check(weak.get_node("Components/Health").is_dead() and sm != null and sm.get_score(thrower) == score0 + 1,
			"E: a thrown kill scores for the thrower")
	s4.queue_free()
	weak.queue_free()
	await _physics(3)

	print("\n=== F: Throwing Axe ===")
	var axe_data = db.get_data("Throwing Axe")
	_check(axe_data != null and axe_data.prefers_throw and axe_data.get_throw_damage() > axe_data.damage * 3.0
			and axe_data.throw_speed_mult > 1.0, "F: built to be thrown: throw damage %.0f vs swing %.0f, %.2fx speed"
			% [axe_data.get_throw_damage(), axe_data.damage, axe_data.throw_speed_mult])
	enemy.global_position = Vector2(-300.0, 70.0)
	await _physics(2)
	var axe = await _equip(inst, thrower, "Throwing Axe")
	_check(axe.prefers_throw(), "F: the weapon reports prefers_throw")
	hp0 = _hp(enemy)
	holder.throw_weapon()
	await _physics(2)
	_check(axe.linear_velocity.length() > axe.THROW_SPEED * 1.1, "F: it flies faster (%.0f px/s)" % axe.linear_velocity.length())
	await _until(func(): return _hp(enemy) < hp0, 60)
	var adrop := hp0 - _hp(enemy)
	_check(absf(adrop - axe_data.get_throw_damage()) < 0.5 or absf(adrop - axe.THROW_DAMAGE_CAP) < 0.5,
			"F: and hits for its throw damage (%.1f)" % adrop)
	axe.queue_free()
	await _physics(3)

	print("\n=== G: input + gentle drops ===")
	var player = _spawn(inst, Vector2(-450.0, 78.0) + Vector2(0, -120), 3, false)
	player.is_player = true
	player.get_node("AIController").is_ai = false
	await _physics(30)
	var ps = await _equip(inst, player, "Dagger")
	Input.action_press("Drop_Weapon")
	await _physics(3)
	Input.action_release("Drop_Weapon")
	await _physics(1)
	_check(player.get_node("WeaponHolder").current_weapon == null and ps.is_thrown(),
			"G: the player's Drop_Weapon throws")
	await _until(func(): return not ps.is_thrown(), 180)
	ps.queue_free()
	await _physics(3)
	var ds = await _equip(inst, thrower, "Sword")
	thrower.get_node("Components/Health").die()
	await _physics(2)
	_check(not ds.is_held() and not ds.is_thrown(), "G: a death still drops gently (no throw)")
	await create_timer(1.8).timeout   # respawn
	ds.queue_free()
	player.queue_free()
	await _physics(3)

	print("\n=== H: AI ===")
	enemy.global_position = Vector2(-150.0, 70.0)
	var ai = _spawn(inst, Vector2(-430.0, 78.0), 2, false, 10000.0, true)
	await _physics(30)
	var ai_axe = await _equip(inst, ai, "Throwing Axe")
	var threw: bool = await _until(func(): return ai.get_node("WeaponHolder").current_weapon == null, 240)
	_check(threw, "H: an AI with a Throwing Axe throws it at an enemy in a clear lane")
	if is_instance_valid(ai_axe):
		ai_axe.queue_free()
	await _physics(3)
	for w in get_nodes_in_group("weapons"):
		w.queue_free()
	await _physics(3)
	ai.global_position = Vector2(-430.0, 70.0)
	enemy.global_position = Vector2(-150.0, 70.0)
	var ai_sword = await _equip(inst, ai, "Sword")
	var kept: bool = not await _until(func(): return ai_sword.is_thrown(), 180)
	_check(kept, "H: an AI with a Sword never throws it")
