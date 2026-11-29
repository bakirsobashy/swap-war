extends SceneTree

## The Staff (new-weapons plan B3) and the Hammer smash (B4):
## docs/godot-prompter/plans/new-weapons.md.
##
##   A. Staff: a slow, straight, round orb with the orb art, tinted in the
##      caster's colour, flying projectile_speed for projectile_lifetime;
##      it hits for the staff's damage with a big shove; gun bolts are
##      unchanged (thin box, untinted); an AI caster hits an enemy in range.
##   B. Hammer swing: overhead — it winds up above the aim, then slams down
##      through it to below; the blade still lands a normal hit in reach.
##   C. Smash: the slam on the ground sends a shockwave — an enemy beside it
##      (out of swing reach) takes SHOCK_DAMAGE_SHARE of the damage once and
##      is popped away; a teammate, a far enemy and the swinger take nothing;
##      a blade-hit victim isn't hit twice; ground dust; the player's smash
##      kicks the camera; a slam in mid-air sends nothing.
##
## Rig: ArenaHazards instanced manually (floor top y 128, west of the spike
## strip), swap timer stopped, spawner off, stray weapons purged.
## `-s` discipline: runtime load() only, untyped vars, autoloads via /root.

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
	await _staff(inst)
	await _hammer(inst)
	var verdict := "ALL PASS"
	if _fails > 0:
		verdict = "%d FAILURES" % _fails
	print("\n=== staff_hammer_probe: %s ===" % verdict)
	quit(1 if _fails > 0 else 0)

func _check(ok: bool, what: String) -> void:
	print("  %s: %s" % ["PASS" if ok else "FAIL", what])
	if not ok:
		_fails += 1

func _physics(n: int) -> void:
	for i in n:
		await physics_frame

func _palette(team: int) -> Color:
	return load("res://Scripts/Components/TeamPalette.gd").color(team)

func _spawn(inst, pos: Vector2, team: int, frozen: bool, ai: bool = false):
	var actor = load("res://Scenes/actor.tscn").instantiate()
	actor.get_node("AIController").is_ai = ai
	actor.get_node("Components/Health").max_health = 10000.0
	actor.position = pos
	actor.get_node("PickupArea").monitoring = false
	inst.get_node("Actors").add_child(actor)
	actor.get_node("Components/TeamMember").team_id = team
	actor.freeze = frozen
	return actor

func _equip(inst, actor, weapon_name: String):
	var w = db.get_scene(weapon_name).instantiate()
	inst.add_child(w)
	w.global_position = actor.global_position + Vector2(0, -300)
	await _physics(2)
	actor.get_node("WeaponHolder")._equip_weapon(w)
	await _physics(12)
	w.current_durability = 99
	return w

func _hp(actor) -> float:
	return float(actor.get_node("Components/Health").current_health)

func _new_projectile(before: Array):
	for p in get_nodes_in_group("projectiles"):
		if not before.has(p) and not p.is_queued_for_deletion():
			return p
	return null

func _staff(inst) -> void:
	print("\n=== A: Staff ===")
	var data = db.get_data("Staff")
	_check(data != null and data.category == "ranged" and data.projectile_texture != null
			and data.projectile_radius > 0.0 and data.projectile_tint_team and data.projectile_gravity == 0.0,
			"A: a ranged weapon with a round, team-tinted orb that flies straight")
	var caster = _spawn(inst, Vector2(-560.0, 78.0), 2, true)
	var staff = await _equip(inst, caster, "Staff")
	var before: Array = get_nodes_in_group("projectiles")
	staff.attack()
	await _physics(2)
	var orb = _new_projectile(before)
	_check(orb != null and orb._sprite.texture == data.projectile_texture, "A: it casts an orb with the orb art")
	if orb:
		_check(orb._sprite.modulate.is_equal_approx(_palette(2)), "A: tinted in the caster's colour")
		_check(is_equal_approx(orb.get_hit_radius(), data.projectile_radius), "A: with a round hit area (r %.0f)" % orb.get_hit_radius())
		_check(absf(orb.get_velocity().length() - data.projectile_speed) < 5.0 and orb.get_velocity().y == 0.0,
				"A: slow and straight (%.0f px/s)" % orb.get_velocity().length())
	var target = _spawn(inst, Vector2(-400.0, 70.0), 1, true)
	await _physics(60)
	var hp0 := _hp(target)
	staff._fire_cooldown_timer = 0.0
	staff.attack()
	for i in 90:
		await physics_frame
		if _hp(target) < hp0:
			break
	var drop := hp0 - _hp(target)
	_check(absf(drop - data.damage) < 0.5 or absf(drop - data.damage * CRIT) < 0.5,
			"A: the orb hits for the staff's damage (%.1f)" % drop)
	# Gun bolts unchanged.
	var pistol_bolt = load("res://Scenes/Weapons/Projectile.tscn").instantiate()
	inst.add_child(pistol_bolt)
	pistol_bolt.start(Vector2(-560.0, -300.0), Vector2.RIGHT, db.get_data("Pistol"), caster)
	_check(pistol_bolt.get_hit_radius() == 0.0 and pistol_bolt._sprite.modulate == Color.WHITE,
			"A: a pistol bolt keeps its thin box, untinted")
	pistol_bolt.queue_free()
	caster.queue_free()
	await _physics(3)
	# An AI caster.
	for w in get_nodes_in_group("weapons"):
		w.queue_free()
	var ai = _spawn(inst, Vector2(-560.0, 78.0), 3, false, true)
	await _physics(30)
	var astaff = await _equip(inst, ai, "Staff")
	target.global_position = Vector2(ai.global_position.x + 200.0, 70.0)
	hp0 = _hp(target)
	var hit := false
	for i in 420:
		await physics_frame
		if _hp(target) < hp0:
			hit = true
			break
		if i % 60 == 0:
			target.global_position = Vector2(clampf(ai.global_position.x + 200.0, -600.0, 200.0), 70.0)
	_check(hit, "A: an AI caster hits an enemy in range")
	ai.queue_free()
	target.queue_free()
	if is_instance_valid(astaff):
		astaff.queue_free()
	await _physics(3)

## The hammer's turn off the aim, in the holder's frame (positive = down
## for a right-facing holder).
func _swing_rel(hammer, holder) -> float:
	var sock = holder.get_node("WeaponSocket")
	return wrapf(hammer.global_rotation - (sock.global_rotation + hammer._local_weapon_rotation()), -PI, PI)

func _hammer(inst) -> void:
	print("\n=== B: Hammer swing ===")
	var effects = inst.get_node("Effects")
	var smasher = _spawn(inst, Vector2(-470.0, 78.0), 0, false)
	await _physics(40)            # land on the floor
	smasher.freeze = true
	var hammer = await _equip(inst, smasher, "Hammer")
	var data = db.get_data("Hammer")
	hammer._attack_cooldown_timer = 0.0
	hammer.attack()
	var lowest := 0.0
	var highest := 0.0
	var raised_frame := -1
	var frames := int(ceil(data.attack_thrust_duration * 60.0)) + 4
	for i in frames:
		await physics_frame
		var a := _swing_rel(hammer, smasher)
		if a < lowest:
			lowest = a
			raised_frame = i
		highest = maxf(highest, a)
	_check(lowest < deg_to_rad(-70.0), "B: it winds up overhead (%.0f deg above the aim)" % rad_to_deg(-lowest))
	_check(highest > deg_to_rad(10.0) and raised_frame < frames / 2,
			"B: then slams down past the aim (%.0f deg below)" % rad_to_deg(highest))
	await _physics(70)   # cooldown

	print("\n=== C: smash ===")
	var reach: float = hammer.get_attack_range()
	var beside = _spawn(inst, Vector2(smasher.global_position.x + 150.0, 70.0), 1, true)
	var far = _spawn(inst, Vector2(smasher.global_position.x + 320.0, 70.0), 1, true)
	var ally = _spawn(inst, Vector2(smasher.global_position.x - 45.0, 70.0), 0, true)
	await _physics(4)
	_check(150.0 > reach, "C: setup — the enemy beside it is out of swing reach (%.0f px)" % reach)
	# The swinger stays a (silent) AI body: a player aims at the mouse, which
	# sits at the screen origin headless and would lift the slam off the floor.
	var hp_b := _hp(beside)
	var hp_f := _hp(far)
	var hp_a := _hp(ally)
	var hp_s := _hp(smasher)
	var fx0: Array = effects.get_children()
	hammer._attack_cooldown_timer = 0.0
	hammer.attack()
	await _physics(frames + 6)
	var shock: float = data.damage * hammer.SHOCK_DAMAGE_SHARE
	_check(absf((hp_b - _hp(beside)) - shock) < 0.5, "C: the enemy beside it takes the shockwave once (%.1f)" % (hp_b - _hp(beside)))
	_check(hammer.get_shock_hits().has(beside), "C: and is listed as a shock hit")
	_check(_hp(far) == hp_f and _hp(ally) == hp_a and _hp(smasher) == hp_s,
			"C: a far enemy, a teammate and the swinger take nothing")
	var dust := 0
	for c in effects.get_children():
		if not fx0.has(c) and c is CPUParticles2D and absf(c.global_position.y - 128.0) < 6.0:
			dust += 1
	_check(dust >= 2, "C: dust bursts along the ground (%d emitters)" % dust)
	# The camera kick is for the player's smash only (HitFeel.on_smash).
	var settings = root.get_node_or_null("/root/SettingsManager")
	if settings:
		settings.screen_shake_enabled = true
	var cam = inst.get_node("Camera2D")
	var hf = root.get_node("/root/HitFeel")
	cam.trauma = 0.0
	hf.on_smash(hammer, Vector2(smasher.global_position.x + 60.0, 128.0), smasher)
	var ai_kick: float = cam.trauma
	smasher.is_player = true
	hf.on_smash(hammer, Vector2(smasher.global_position.x + 60.0, 128.0), smasher)
	smasher.is_player = false
	_check(ai_kick == 0.0 and float(cam.trauma) > 0.0, "C: only the player's smash kicks the camera")
	far.queue_free()
	ally.queue_free()
	await _physics(70)

	# Blade victim: in swing reach — the blade lands, the shockwave skips it.
	beside.global_position = Vector2(smasher.global_position.x + reach - 12.0, 70.0)
	await _physics(3)
	hp_b = _hp(beside)
	hammer._attack_cooldown_timer = 0.0
	hammer.attack()
	await _physics(frames + 6)
	var d := hp_b - _hp(beside)
	_check(absf(d - data.damage) < 0.5 or absf(d - data.damage * CRIT) < 0.5,
			"C: a blade-hit victim takes the blade only, not the shockwave too (%.1f)" % d)
	await _physics(70)

	# Mid-air slam: nothing.
	smasher.global_position = Vector2(-470.0, -260.0)
	beside.global_position = Vector2(-470.0 + 150.0, -268.0)
	await _physics(4)
	hp_b = _hp(beside)
	hammer._attack_cooldown_timer = 0.0
	hammer.attack()
	await _physics(frames + 6)
	_check(hammer.get_shock_hits().is_empty() and _hp(beside) == hp_b, "C: a slam in mid-air sends no shockwave")
