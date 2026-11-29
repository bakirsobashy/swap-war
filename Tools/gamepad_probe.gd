extends SceneTree

## Gamepad support (full-game plan 6.2.4). Joypad events are fed through
## Input.parse_input_event (they dispatch headless, unlike touch).
##
##   A. Input map: every gameplay action has a gamepad binding, the right
##      stick drives the Aim_* actions, Attack keeps its mouse button, the
##      ui_* menu actions have Godot's built-in pad bindings.
##   B. Pad events drive the actions: A/LB/D-pad up jump, RT/X attack, RB/Y
##      throw, the left stick moves (analog, deadzone) and only drops through
##      a platform past half travel, the right stick aims.
##   C. Live ArenaFlat: the right stick aims (and turns) the player; released
##      unarmed, aim follows the move stick; a gun holds its last aim; moving
##      the mouse hands aim back to the cursor; Auto Attack fires a gun while
##      the right stick is deflected; the trigger fires while an idle cursor
##      rests on the HUD pause button, a mouse click there still doesn't.
##   D. Pause: Start opens it with Resume focused; B steps back (Settings ->
##      pause card -> resume); Esc still toggles exactly once per press.
##   E. Main menu: the first D-pad press focuses PLAY, A presses it and the
##      next panel arrives focused, B steps back with focus kept, B on the
##      main screen does nothing (no quit); a mouse click returns to the
##      no-focus-ring behaviour.
##
## `-s` discipline: runtime load() only, untyped game objects, autoloads via
## /root, settings set as properties (never the persisting setters).

const A := 0
const B := 1
const X := 2
const Y := 3
const START := 6
const LB := 9
const RB := 10
const DPAD_UP := 11
const DPAD_DOWN := 12
const LEFT_X := 0
const LEFT_Y := 1
const RIGHT_X := 2
const RIGHT_Y := 3
const TRIGGER_RIGHT := 5

var _fails := 0
var tm = null
var settings = null
var MenuFocus = null

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	tm = root.get_node_or_null("/root/TeamManager")
	settings = root.get_node_or_null("/root/SettingsManager")
	var audio = root.get_node_or_null("/root/AudioManager")
	_check(tm != null and settings != null, "autoloads present")
	if tm == null or settings == null:
		quit(1)
		return
	if audio:
		audio.sfx_enabled = false
	settings.ai_count = 3
	settings.win_mode = 0
	var auto_was: bool = settings.auto_attack_enabled
	settings.auto_attack_enabled = false
	MenuFocus = load("res://Scripts/UI/MenuFocus.gd")
	_input_map_checks()
	await _action_checks()
	await _arena_checks()
	await _menu_checks()
	_release_all()
	settings.auto_attack_enabled = auto_was
	paused = false
	var verdict := "ALL PASS"
	if _fails > 0:
		verdict = "%d FAILURES" % _fails
	print("\n=== gamepad_probe: %s ===" % verdict)
	quit(1 if _fails > 0 else 0)

func _check(ok: bool, what: String) -> void:
	print("  %s: %s" % ["PASS" if ok else "FAIL", what])
	if not ok:
		_fails += 1

func _frames(n: int) -> void:
	for i in n:
		await process_frame

## Real milliseconds, so device timestamps (ms) strictly order.
func _real(ms: int) -> void:
	var end := Time.get_ticks_msec() + ms
	while Time.get_ticks_msec() < end:
		await process_frame

func _button(index: int, pressed: bool) -> void:
	var e := InputEventJoypadButton.new()
	e.device = 0
	e.button_index = index
	e.pressed = pressed
	e.pressure = 1.0 if pressed else 0.0
	Input.parse_input_event(e)

func _axis(axis: int, value: float) -> void:
	var e := InputEventJoypadMotion.new()
	e.device = 0
	e.axis = axis
	e.axis_value = value
	Input.parse_input_event(e)

## Press, let it register, release, let that register.
func _tap(index: int) -> void:
	_button(index, true)
	await _frames(2)
	_button(index, false)
	await _frames(2)

func _key(code: int, pressed: bool) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.pressed = pressed
	Input.parse_input_event(e)

func _mouse_move(pos: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.position = pos
	e.global_position = pos
	Input.parse_input_event(e)

func _mouse_button(pos: Vector2, pressed: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.position = pos
	e.global_position = pos
	e.pressed = pressed
	e.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	Input.parse_input_event(e)

func _release_all() -> void:
	for axis in [LEFT_X, LEFT_Y, RIGHT_X, RIGHT_Y, TRIGGER_RIGHT]:
		_axis(axis, 0.0)
	for b in [A, B, X, Y, START, LB, RB, DPAD_UP, DPAD_DOWN]:
		_button(b, false)

func _has_pad_event(action: String) -> bool:
	for e in InputMap.action_get_events(action):
		if e is InputEventJoypadButton or e is InputEventJoypadMotion:
			return true
	return false

func _input_map_checks() -> void:
	print("\n=== A: input map ===")
	var missing: Array = []
	for action in ["Move_Left", "Move_Right", "Move_Down", "Jump", "Attack", "Drop_Weapon", "Pause",
			"Aim_Left", "Aim_Right", "Aim_Up", "Aim_Down"]:
		if not InputMap.has_action(action) or not _has_pad_event(action):
			missing.append(action)
	_check(missing.is_empty(), "A: every gameplay action has a gamepad binding %s" % [missing])
	var right_stick := true
	for action in ["Aim_Left", "Aim_Right", "Aim_Up", "Aim_Down"]:
		for e in InputMap.action_get_events(action):
			right_stick = right_stick and e is InputEventJoypadMotion and (e.axis == RIGHT_X or e.axis == RIGHT_Y)
	_check(right_stick, "A: the Aim_* actions are the right stick")
	var mouse_attack := false
	for e in InputMap.action_get_events("Attack"):
		if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
			mouse_attack = true
	_check(mouse_attack, "A: Attack keeps the left mouse button")
	var ui_missing: Array = []
	for action in ["ui_accept", "ui_cancel", "ui_up", "ui_down", "ui_left", "ui_right"]:
		if not _has_pad_event(action):
			ui_missing.append(action)
	_check(ui_missing.is_empty(), "A: the ui_* menu actions have gamepad bindings %s" % [ui_missing])

func _action_checks() -> void:
	print("\n=== B: pad events drive the actions ===")
	var jump_ok := true
	for b in [A, LB, DPAD_UP]:
		_button(b, true)
		await _frames(2)
		jump_ok = jump_ok and Input.is_action_pressed("Jump")
		_button(b, false)
		await _frames(2)
		jump_ok = jump_ok and not Input.is_action_pressed("Jump")
	_check(jump_ok, "B: A, LB and D-pad up jump")
	_axis(TRIGGER_RIGHT, 1.0)
	await _frames(2)
	var rt: bool = Input.is_action_pressed("Attack")
	_axis(TRIGGER_RIGHT, 0.0)
	await _frames(2)
	_button(X, true)
	await _frames(2)
	var x: bool = Input.is_action_pressed("Attack")
	_button(X, false)
	await _frames(2)
	_check(rt and x and not Input.is_action_pressed("Attack"), "B: the right trigger and X attack")
	var throw_ok := true
	for b in [RB, Y]:
		_button(b, true)
		await _frames(2)
		throw_ok = throw_ok and Input.is_action_pressed("Drop_Weapon")
		_button(b, false)
		await _frames(2)
	_check(throw_ok and not Input.is_action_pressed("Drop_Weapon"), "B: RB and Y throw")
	_axis(LEFT_X, -0.8)
	await _frames(2)
	var left: float = Input.get_axis("Move_Left", "Move_Right")
	_axis(LEFT_X, 0.1)
	await _frames(2)
	var rest: float = Input.get_axis("Move_Left", "Move_Right")
	_axis(LEFT_X, 0.0)
	_check(left < -0.6 and left > -1.0 and rest == 0.0,
			"B: the left stick moves analog, nothing inside the deadzone (%.2f / %.2f)" % [left, rest])
	_axis(LEFT_Y, 0.35)
	await _frames(2)
	var half: bool = Input.is_action_pressed("Move_Down")
	_axis(LEFT_Y, 0.85)
	await _frames(2)
	var full: bool = Input.is_action_pressed("Move_Down")
	_axis(LEFT_Y, 0.0)
	await _frames(2)
	_check(not half and full, "B: drop-through only past half stick travel")
	_axis(RIGHT_X, 0.0)
	_axis(RIGHT_Y, -1.0)
	await _frames(2)
	var aim: Vector2 = Input.get_vector("Aim_Left", "Aim_Right", "Aim_Up", "Aim_Down")
	_axis(RIGHT_Y, 0.0)
	await _frames(2)
	_check(aim.distance_to(Vector2.UP) < 0.05, "B: the right stick aims (%s)" % aim)

func _arena_checks() -> void:
	print("\n=== C: live match ===")
	change_scene_to_file("res://Scenes/Arenas/ArenaFlat.tscn")
	await _frames(8)
	tm._swap_timer.stop()
	var player = null
	for a in current_scene.get_node("Actors").get_children():
		if a.is_player:
			player = a
		else:
			a.get_node("AIController").is_ai = false
	_check(player != null, "C: the player spawned")
	if player == null:
		return
	# Keep floor weapons out of the player's hands until the gun test.
	player.get_node("PickupArea").monitoring = false

	_axis(RIGHT_X, -0.7)
	_axis(RIGHT_Y, -0.7)
	await _frames(3)
	var want := Vector2(-1.0, -1.0).normalized()
	_check(player.aim_direction.distance_to(want) < 0.05 and player.facing_direction < 0.0,
			"C: the right stick aims and turns the player (%s)" % player.aim_direction)
	_axis(RIGHT_X, 0.0)
	_axis(RIGHT_Y, 0.0)
	_axis(LEFT_X, 1.0)
	await _frames(3)
	_check(player.aim_direction.distance_to(Vector2.RIGHT) < 0.05,
			"C: unarmed, a released right stick hands aim to the move stick (%s)" % player.aim_direction)
	_axis(LEFT_X, 0.0)
	await _real(20)

	_mouse_move(Vector2(100, 100))
	await _frames(3)
	var to_cursor: Vector2 = (player.get_global_mouse_position() - player.global_position).normalized()
	_check(not player._is_pad_input_recent() and player.aim_direction.distance_to(to_cursor) < 0.05,
			"C: moving the mouse hands aim back to the cursor")
	await _real(20)

	var db = root.get_node("/root/WeaponDatabase")
	var gun = db.get_scene("Pistol").instantiate()
	current_scene.add_child(gun)
	gun.global_position = player.global_position
	player.get_node("WeaponHolder")._equip_weapon(gun)
	await _frames(2)
	_axis(RIGHT_X, 1.0)
	await _frames(3)
	_axis(RIGHT_X, 0.0)
	_axis(LEFT_X, -1.0)
	await _frames(3)
	_check(player.aim_direction.distance_to(Vector2.RIGHT) < 0.05,
			"C: with a gun, a released right stick holds its aim while moving away (%s)" % player.aim_direction)
	_axis(LEFT_X, 0.0)

	settings.auto_attack_enabled = true
	_axis(RIGHT_X, 1.0)
	await _frames(2)
	var fires: bool = player._get_attack_input()
	_axis(RIGHT_X, 0.0)
	await _frames(2)
	var stops: bool = not player._get_attack_input()
	settings.auto_attack_enabled = false
	_check(fires and stops, "C: Auto Attack fires a gun while the right stick is deflected, not after")

	# The HUD pause-button gate. Headless can't make the GUI hover (the root
	# window only tracks it after a real OS mouse-enter), so this drives the
	# gate's pure half, _is_ui_click(pointer_over_ui).
	_axis(TRIGGER_RIGHT, 1.0)
	await _frames(2)
	var trigger_fires: bool = Input.is_action_pressed("Attack") and not player._is_ui_click(true)
	_axis(TRIGGER_RIGHT, 0.0)
	await _frames(2)
	_check(trigger_fires, "C: the trigger fires while an idle cursor rests on the pause button")
	var spot := Vector2(40, 600)          # bare arena: no Control under it
	_mouse_button(spot, true)
	await _frames(2)
	var click_blocked: bool = player._is_ui_click(true) and not player._is_ui_click(false)
	_mouse_button(spot, false)
	await _frames(2)
	_check(click_blocked and not paused, "C: a mouse click over the pause button still never attacks")

	print("\n=== D: pause ===")
	var pause = current_scene.get_node("PauseMenu")
	await _tap(START)
	_check(paused and pause.visible and root.gui_get_focus_owner() == pause.resume_btn,
			"D: Start pauses, with Resume focused")
	pause._on_settings_pressed()
	await _frames(2)
	_check(root.gui_get_focus_owner() == pause.settings_panel.get_default_focus(),
			"D: the Settings card opens focused")
	await _tap(B)
	_check(paused and pause.panel.visible and not pause.settings_panel.visible
			and root.gui_get_focus_owner() == pause.resume_btn,
			"D: B steps back to the pause card, Resume focused")
	await _tap(B)
	_check(not paused and not pause.visible and root.gui_get_focus_owner() == null,
			"D: B on the pause card resumes (no focus left behind)")
	_key(KEY_ESCAPE, true)
	await _frames(2)
	_key(KEY_ESCAPE, false)
	await _frames(2)
	var esc_open: bool = paused
	_key(KEY_ESCAPE, true)
	await _frames(2)
	_key(KEY_ESCAPE, false)
	await _frames(2)
	_check(esc_open and not paused, "D: Esc still opens and closes the pause menu once per press")
	if paused:
		pause.visible = false
		paused = false

func _menu_checks() -> void:
	print("\n=== E: main menu ===")
	paused = false
	change_scene_to_file("res://Scenes/UI/MainMenu.tscn")
	await _frames(4)
	MenuFocus.reset_nav_device()
	var menu = current_scene
	menu._show_panel(menu.main_panel)
	await _frames(1)
	_check(root.gui_get_focus_owner() == null, "E: nothing focused on open")
	await _tap(DPAD_DOWN)
	var focus = root.gui_get_focus_owner()
	_check(focus != null and focus.name == "PlayBtn", "E: the first D-pad press focuses PLAY")
	await _tap(A)
	focus = root.gui_get_focus_owner()
	_check(menu.options_panel.visible and focus != null and focus.name == "StartMatchBtn",
			"E: A presses PLAY and Match Options arrive focused")
	await _tap(B)
	focus = root.gui_get_focus_owner()
	_check(menu.main_panel.visible and focus != null and focus.name == "PlayBtn",
			"E: B steps back to the main screen, PLAY focused")
	await _tap(B)
	_check(menu.main_panel.visible and current_scene == menu, "E: B on the main screen does nothing (no quit)")
	_mouse_button(Vector2(5, 5), true)
	await _frames(1)
	_mouse_button(Vector2(5, 5), false)
	await _frames(1)
	menu._on_settings_pressed()
	await _frames(1)
	_check(menu.settings_panel.visible and root.gui_get_focus_owner() == null,
			"E: after a mouse click, panels open without a focus ring")
	_key(KEY_ESCAPE, true)
	await _frames(2)
	_key(KEY_ESCAPE, false)
	await _frames(2)
	_check(menu.main_panel.visible, "E: Esc steps back out of a panel too")
