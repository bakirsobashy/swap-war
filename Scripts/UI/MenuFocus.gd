class_name MenuFocus

## Keyboard/gamepad focus for the menus without a permanent focus ring: nothing
## is focused until the first navigation press, which focuses `target`. Mouse and
## touch players therefore never see the dashed focus outline on open.
##
## Menus also remember which kind of device the player is driving them with
## (note_input from their _input): once keys or a gamepad are in use, a panel
## switch focuses the new panel's default control instead of dropping focus,
## so a gamepad player never has to "wake" every panel with the D-pad.

const NAV_ACTIONS: Array[StringName] = [
	&"ui_up", &"ui_down", &"ui_left", &"ui_right", &"ui_focus_next", &"ui_focus_prev",
]
## A stick has to move this far to count as menu navigation (rest drift).
const STICK_THRESHOLD := 0.5

## True while the player drives the menus with keys or a gamepad, false after
## a mouse click or a touch. Shared by every menu, kept across scenes.
static var _nav_device := false

## Call from `_unhandled_input`. Focuses `target` (and consumes the event) when
## `event` is a navigation press and nothing in the viewport has focus yet.
static func focus_on_nav(event: InputEvent, target: Control) -> void:
	if target == null or not target.is_visible_in_tree():
		return
	var viewport := target.get_viewport()
	if viewport.gui_get_focus_owner() != null:
		return
	for action in NAV_ACTIONS:
		if event.is_action_pressed(action):
			target.grab_focus()
			viewport.set_input_as_handled()
			return

## Call from a menu's `_input` with every event.
static func note_input(event: InputEvent) -> void:
	if event is InputEventKey or event is InputEventJoypadButton:
		if event.is_pressed():
			_nav_device = true
	elif event is InputEventJoypadMotion:
		if absf((event as InputEventJoypadMotion).axis_value) >= STICK_THRESHOLD:
			_nav_device = true
	elif event is InputEventMouseButton or event is InputEventScreenTouch:
		if event.is_pressed():
			_nav_device = false

static func is_nav_device() -> bool:
	return _nav_device

## For probes: forget the device (back to the mouse/touch default).
static func reset_nav_device() -> void:
	_nav_device = false

## After a panel switch: drop the focus left on a now-hidden control and, for
## a keys/gamepad player, focus `target` (the new panel's default) instead.
static func refocus(viewport: Viewport, target: Control) -> void:
	var focused := viewport.gui_get_focus_owner()
	if focused:
		focused.release_focus()
	if _nav_device and target != null and target.is_visible_in_tree():
		target.grab_focus()
