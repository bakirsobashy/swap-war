extends SceneTree

## Gameplay time stops with the pause, and nobody moves before GO! (the
## 2027-01 bug fixes: docs/godot-prompter/plans/bug-fixes-2027-01.md). Live
## ArenaFlat, paused for real seconds.
##
##   A. Countdown: with Move_Right held and Jump tapped, the player and the AIs
##      stay where they spawned until GO!, though the move stick still turns
##      the player around; then the player runs.
##   B. MatchClock counts play and stands still while the tree is paused.
##   C. A Sword thrown just before a pause longer than a throw lasts (1.6 s)
##      still hurts the enemy it reaches afterwards.
##   D. Kill credit outlives a pause, and still runs out in play.
##   E. A fighter killed just before a pause stays down until play resumes.
##
## `-s` discipline: runtime load() only, untyped vars, autoloads via /root.

var _fails: int = 0
var clock = null
var am = null
var tm = null

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	clock = root.get_node_or_null("/root/MatchClock")
	am = root.get_node_or_null("/root/ArenaManager")
	tm = root.get_node_or_null("/root/TeamManager")
	var settings = root.get_node_or_null("/root/SettingsManager")
	var audio = root.get_node_or_null("/root/AudioManager")
	_check(clock != null and am != null and tm != null and settings != null, "autoloads present")
	if clock == null or am == null or tm == null or settings == null:
		quit(1)
		return
	if audio:
		audio.sfx_enabled = false
		audio.music_enabled = false
	settings.ai_count = 3          # properties, never the persisting setters
	settings.win_mode = 0
	settings.score_target = 9999
	settings.auto_attack_enabled = false
	change_scene_to_file("res://Scenes/Arenas/ArenaFlat.tscn")
	await _countdown_checks()
	await _pause_checks()
	var verdict := "ALL PASS"
	if _fails > 0:
		verdict = "%d FAILURES" % _fails
	print("\n=== match_clock_probe: %s ===" % verdict)
	quit(1 if _fails > 0 else 0)

func _check(ok: bool, what: String) -> void:
	print("  %s: %s" % ["PASS" if ok else "FAIL", what])
	if not ok:
		_fails += 1

func _physics(n: int) -> void:
	for i in n:
		await physics_frame

## Pause the tree for `seconds` on the real clock.
func _pause(seconds: float) -> void:
	paused = true
	await create_timer(seconds, true).timeout
	paused = false

## RigidBody2D ignores a plain position write inside a physics frame.
func _place(body, pos: Vector2) -> void:
	PhysicsServer2D.body_set_state(body.get_rid(), PhysicsServer2D.BODY_STATE_TRANSFORM, Transform2D(0.0, pos))
	PhysicsServer2D.body_set_state(body.get_rid(), PhysicsServer2D.BODY_STATE_LINEAR_VELOCITY, Vector2.ZERO)
	await _physics(2)

func _countdown_checks() -> void:
	print("\n=== A: the countdown ===")
	for i in 10:                   # until ArenaManager has spawned everyone
		await process_frame
	var fighters := get_nodes_in_group("actors")
	var player = null
	var start := {}
	for a in fighters:
		start[a] = a.global_position.x
		if a.is_player:
			player = a
	_check(fighters.size() == 4 and player != null and am.is_countdown(), "A: four fighters wait for GO!")
	_stick(-1.0)
	await _physics(4)
	var turned_left: bool = player.facing_direction < 0.0
	_stick(1.0)
	await _physics(4)
	_check(turned_left and player.facing_direction > 0.0, "A: the move stick still turns the player around")
	_stick(0.0)
	await _physics(4)              # or the stick's release lands on the next press
	Input.action_press("Move_Right")
	var drift := 0.0
	var ticks := 0
	while am.is_countdown() and ticks < 400:
		if ticks % 20 == 0:
			Input.action_press("Jump")
		elif ticks % 20 == 10:
			Input.action_release("Jump")
		await physics_frame
		ticks += 1
		for a in fighters:
			drift = maxf(drift, absf(a.global_position.x - start[a]))
	Input.action_release("Jump")
	_check(ticks > 100 and ticks < 400 and drift < 2.0,
			"A: nobody moved in the %.1f s before GO! (%.1f px)" % [ticks / 60.0, drift])
	await _physics(20)
	_check(player.global_position.x > start[player] + 10.0, "A: after GO! the player runs")
	Input.action_release("Move_Right")

## The gamepad's left stick, as a real input event (it marks stick input as
## the newest, which decides where the aim comes from).
func _stick(x: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.axis = JOY_AXIS_LEFT_X
	event.axis_value = x
	Input.parse_input_event(event)

func _pause_checks() -> void:
	tm._swap_timer.stop()
	var spawner = current_scene.get_node("WeaponSpawner")
	spawner.set_process(false)
	var player = null
	var foe = null
	for a in get_nodes_in_group("actors"):
		if a.is_player:
			player = a
		else:
			a.get_node("AIController").is_ai = false
			a.get_node("AIController").move_direction = 0.0
			if foe == null:
				foe = a
			else:                  # out of the way, on the far platform
				await _place(a, Vector2(-800, -33))
	for w in get_nodes_in_group("weapons"):
		w.queue_free()
	tm.set_team(player, 0)
	tm.set_team(foe, 1)
	await _physics(2)

	print("\n=== B: the clock ===")
	var t0: int = clock.now_msec()
	await _physics(30)
	var played: int = clock.now_msec() - t0
	_check(absi(played - 500) < 60, "B: it counts play (%d ms in 30 ticks)" % played)
	paused = true
	await process_frame
	var t1: int = clock.now_msec()
	await create_timer(0.4, true).timeout
	_check(clock.now_msec() == t1, "B: it stands still while paused")
	paused = false

	print("\n=== C: a throw across a pause ===")
	var health = foe.get_node("Components/Health")
	health.current_health = 100.0
	health._invulnerability_timer = 0.0
	await _place(player, Vector2(450, -33))
	await _place(foe, Vector2(780, -33))
	var sword = root.get_node("/root/WeaponDatabase").get_scene("Sword").instantiate()
	current_scene.add_child(sword)
	await physics_frame
	var holder = player.get_node("WeaponHolder")
	holder._equip_weapon(sword)
	await _physics(10)
	sword.throw(Vector2.RIGHT)
	holder.current_weapon = null
	await _physics(6)
	_check(sword.is_thrown(), "C: the throw is live when the game pauses")
	await _pause(1.9)
	await _physics(60)
	_check(health.current_health < 100.0,
			"C: it still hurts after the pause (enemy at %.0f)" % health.current_health)
	if is_instance_valid(sword):
		for a in [player, foe]:    # whoever walked over it lets go first
			if a.get_node("WeaponHolder").current_weapon == sword:
				a.get_node("WeaponHolder").drop_weapon(false)
		sword.queue_free()

	print("\n=== D: kill credit across a pause ===")
	var foe_holder = foe.get_node("WeaponHolder")
	foe_holder.record_attacker(player)
	# Nearly out of time, so a short pause is enough to tell the clocks apart.
	foe_holder.last_attacker_time -= foe_holder.ATTRIBUTION_WINDOW - 0.3
	await _pause(0.8)
	_check(foe_holder.get_last_attacker() == player, "D: the attacker keeps the credit")
	await _physics(30)
	_check(foe_holder.get_last_attacker() == null, "D: and loses it once the window has been played")

	print("\n=== E: a respawn across a pause ===")
	health._invulnerability_timer = 0.0
	health.take_damage(9999.0, player, Vector2.RIGHT)
	await _physics(2)
	_check(health.is_dead() and not foe.visible, "E: the fighter is down")
	await _pause(2.0)
	_check(health.is_dead() and not foe.visible, "E: still down after a 2 s pause")
	await create_timer(1.8).timeout
	_check(not health.is_dead() and foe.visible, "E: and back once 1.5 s have been played")
