extends SceneTree

## Every MELEE weapon in the registry, checked the same way (new-weapons plan
## Phase A: docs/godot-prompter/plans/new-weapons.md). Loops over
## WeaponDatabase.get_names(), so a weapon added later is covered without
## touching this file.
##
##   1. Wiring: the scene's script names itself after its registry key (so
##      it finds its stats), durability starts full, the sprite is the card
##      art at scale 1, a HandSocket and a HitBox shape exist.
##   2. Reach comes from its hitbox and is sane (60..300 px); can_hit says
##      yes just inside it and no just past it.
##   3. One swing at the edge of reach lands exactly one hit (damage or crit)
##      and costs one durability.
##   4. The roster makes sense: Dagger < Sword < Longsword in reach, the Pole
##      out-reaches every other melee weapon, Hammer and Pole shove hardest.
##
## Rig (as melee_swing_probe): ArenaHazards instanced manually, swap timer
## stopped, AI off, holder and dummy frozen, dummy's pickup disabled, huge
## dummy health. `-s` discipline: runtime load() only, untyped vars,
## autoloads via /root paths.

const CRIT_MULT := 1.5   # MeleeWeapon.CRITICAL_MULTIPLIER
const PARK := Vector2(-650.0, 78.0)

var _fails: int = 0

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	var inst = load("res://Scenes/Arenas/ArenaHazards.tscn").instantiate()
	var spawner = inst.get_node_or_null("WeaponSpawner")
	if spawner:
		spawner.process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(inst)
	current_scene = inst
	await _physics(2)
	var tm = root.get_node_or_null("/root/TeamManager")
	if tm:
		tm._swap_timer.stop()
	var audio = root.get_node_or_null("/root/AudioManager")
	if audio:
		audio.sfx_enabled = false
	for w in get_nodes_in_group("weapons"):
		w.queue_free()
	await _physics(2)
	await _probe(inst)
	var verdict := "ALL PASS"
	if _fails > 0:
		verdict = "%d FAILURES" % _fails
	print("\n=== weapon_roster_probe: %s ===" % verdict)
	quit(1 if _fails > 0 else 0)

func _check(ok: bool, what: String) -> void:
	print("  %s: %s" % ["PASS" if ok else "FAIL", what])
	if not ok:
		_fails += 1

func _physics(n: int) -> void:
	for i in n:
		await physics_frame

func _spawn(inst, pos: Vector2, team: int):
	var actor = load("res://Scenes/actor.tscn").instantiate()
	actor.get_node("AIController").is_ai = false
	actor.get_node("Components/Health").max_health = 10000.0
	actor.position = pos
	inst.get_node("Actors").add_child(actor)
	actor.get_node("Components/TeamMember").team_id = team
	actor.freeze = true
	return actor

func _hp(actor) -> float:
	return float(actor.get_node("Components/Health").current_health)

func _probe(inst) -> void:
	var db = root.get_node_or_null("/root/WeaponDatabase")
	_check(db != null, "WeaponDatabase autoload present")
	if db == null:
		return
	var holder = _spawn(inst, Vector2(-400.0, 78.0), 0)
	var dummy = _spawn(inst, PARK, 1)
	dummy.get_node("PickupArea").set_deferred("monitoring", false)
	dummy.get_node("WeaponHolder").set_physics_process(false)
	await _physics(4)
	var reach := {}
	var knock := {}
	for weapon_name in db.get_names():
		var data = db.get_data(weapon_name)
		if data.category != "melee":
			continue
		print("\n--- %s ---" % weapon_name)
		var w = db.get_scene(weapon_name).instantiate()
		_check(w.weapon_name == weapon_name, "1: the scene's script names itself '%s' (got '%s')" % [weapon_name, w.weapon_name])
		inst.add_child(w)
		w.global_position = holder.global_position + Vector2(0, -300)
		await _physics(2)
		var sprite = w.get_node_or_null("Visuals/Sprite2D")
		var hit_shape = w.get_node_or_null("HitBox/HitBoxShape")
		_check(w._data == data and w.current_durability == data.durability, "1: stats loaded, durability full (%d)" % w.current_durability)
		_check(sprite != null and sprite.texture == data.texture and sprite.scale == Vector2.ONE,
				"1: the sprite is the card art, at scale 1")
		_check(w.get_node_or_null("Visuals/HandSocket") != null and hit_shape != null and hit_shape.shape != null,
				"1: HandSocket and HitBox shape present")
		holder.get_node("WeaponHolder")._equip_weapon(w)
		await _physics(20)   # the socket settles on its aim (east)
		var dir: Vector2 = (w.global_position - holder.global_position).normalized()
		var r: float = w.get_attack_range()
		reach[weapon_name] = r
		knock[weapon_name] = data.knockback
		_check(r > 60.0 and r < 300.0, "2: reach comes from the hitbox (%.0f px)" % r)
		dummy.global_position = holder.global_position + dir * (r - 8.0)
		await _physics(2)
		_check(w.can_hit(dummy), "2: can_hit just inside reach")
		dummy.global_position = holder.global_position + dir * (r + 12.0)
		await _physics(2)
		_check(not w.can_hit(dummy), "2: can't hit just past reach")
		dummy.global_position = holder.global_position + dir * (r - 10.0)
		await _physics(2)
		var hp0 := _hp(dummy)
		var dur0: int = w.current_durability
		w._attack_cooldown_timer = 0.0
		w.attack()
		await _physics(40)
		var drop := hp0 - _hp(dummy)
		var one_hit: bool = absf(drop - data.damage) < 0.01 or absf(drop - data.damage * CRIT_MULT) < 0.01
		_check(one_hit and w.current_durability == dur0 - 1,
				"3: one swing at the edge of reach lands one hit (%.1f dmg, durability %d -> %d)" % [drop, dur0, w.current_durability])
		dummy.global_position = PARK
		holder.get_node("WeaponHolder").drop_weapon(false)
		await _physics(3)
		w.queue_free()
		await _physics(3)

	print("\n--- 4: the roster ---")
	if reach.has("Dagger") and reach.has("Sword") and reach.has("Longsword"):
		_check(reach["Dagger"] < reach["Sword"] and reach["Sword"] < reach["Longsword"],
				"4: Dagger < Sword < Longsword in reach (%.0f / %.0f / %.0f)" % [reach["Dagger"], reach["Sword"], reach["Longsword"]])
	if reach.has("Pole"):
		var longest := true
		for k in reach:
			if k != "Pole" and reach[k] >= reach["Pole"]:
				longest = false
		_check(longest, "4: the Pole out-reaches every other melee weapon (%.0f px)" % reach["Pole"])
	if knock.has("Hammer") and knock.has("Pole") and knock.has("Sword"):
		_check(knock["Hammer"] > knock["Sword"] and knock["Pole"] > knock["Sword"],
				"4: Hammer and Pole shove harder than the Sword")
