class_name CreditsPanel
extends PanelContainer

## Credits card (full-game plan 6.4.13), opened from the main menu's "credits"
## link. First the people and packs behind the game (CREDITS), then the Godot
## Engine licence and its third-party notices, which Godot asks every shipped
## game to include (read from the engine itself, so they never go stale).
## Built into labels on first open. Scrolls with the mouse wheel, a touch drag,
## or ui_up / ui_down (arrow keys, D-pad, left stick); B / Esc / the back
## arrow return to the main screen (MainMenu handles those).

signal back_requested

## The game's own credits. Sources confirmed by the developer (2026-11-30).
const CREDITS: Array[Dictionary] = [
	{"heading": "a game by", "lines": ["bakirsobashy"]},
	{"heading": "art", "lines": [
		"Kenney (kenney.nl), CC0:",
		"Scribble Platformer, the weapon sprites, the Splat Pack and the Notebook Doodle UI kit",
	]},
	{"heading": "sound effects", "lines": ["Kenney (kenney.nl), CC0"]},
	{"heading": "music", "lines": [
		"Music by Eric Matyas, www.soundimage.org",
		"Pixel City Cruising · Street Chaos · Street Mayhem · Desert Mayhem",
	]},
	{"heading": "fonts", "lines": [
		"Patrick Hand by Patrick Wagesreiter",
		"Cabin Sketch by The Cabin Project Authors",
		"both under the SIL Open Font License 1.1",
	]},
	{"heading": "engine", "lines": ["Made with Godot Engine (godotengine.org)"]},
]
const SCROLL_STEP := 64.0
const LICENSE_FONT_SIZE := 16
## Space above every heading but the first.
const HEADING_GAP := 12.0

@onready var _scroll: ScrollContainer = %Scroll
@onready var _body: VBoxContainer = %Body
@onready var _back: Button = %CreditsBackBtn

var _built := false

func _ready() -> void:
	_back.pressed.connect(_on_back_pressed)
	visibility_changed.connect(_on_visibility_changed)

## First control for keyboard/gamepad focus (MenuFocus).
func get_default_focus() -> Control:
	return _back

## For probes: every line on the card, joined (builds it if needed).
func get_text() -> String:
	_build()
	var parts: PackedStringArray = []
	for child in _body.get_children():
		if child is Label:
			parts.append((child as Label).text)
	return "\n".join(parts)

func get_scroll() -> ScrollContainer:
	return _scroll

func _on_visibility_changed() -> void:
	if visible:
		_build()
		_scroll.scroll_vertical = 0

func _on_back_pressed() -> void:
	if AudioManager:
		AudioManager.play_ui_click()
	back_requested.emit()

## Keys / D-pad scroll the card (nothing on it is focusable but the back arrow).
func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	var step := 0.0
	if event.is_action_pressed("ui_down", true):
		step = SCROLL_STEP
	elif event.is_action_pressed("ui_up", true):
		step = -SCROLL_STEP
	if step != 0.0:
		_scroll.scroll_vertical = int(_scroll.scroll_vertical + step)
		get_viewport().set_input_as_handled()

func _build() -> void:
	if _built or _body == null:
		return
	_built = true
	for entry in CREDITS:
		_add_label(entry["heading"], &"SubHeaderLabel")
		for line: String in entry["lines"]:
			_add_label(line, &"RowLabel")
	_add_label("Godot Engine licence", &"SubHeaderLabel")
	_add_label(Engine.get_license_text(), &"HintLabel", LICENSE_FONT_SIZE)
	_add_label("Godot Engine third-party notices", &"SubHeaderLabel")
	_add_label(_third_party_notices(), &"HintLabel", LICENSE_FONT_SIZE)

func _add_label(text: String, variation: StringName, font_size: int = 0) -> void:
	if variation == &"SubHeaderLabel" and _body.get_child_count() > 0:
		var gap := Control.new()
		gap.custom_minimum_size = Vector2(0, HEADING_GAP)
		gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_body.add_child(gap)
	var label := Label.new()
	label.text = text
	label.theme_type_variation = variation
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if font_size > 0:
		label.add_theme_font_size_override("font_size", font_size)
	_body.add_child(label)

## Every third-party component in the engine build (copyright lines and
## licence), then the full text of each licence they use.
static func _third_party_notices() -> String:
	var out: PackedStringArray = []
	for component in Engine.get_copyright_info():
		out.append("%s" % component.get("name", ""))
		for part in component.get("parts", []):
			for line in part.get("copyright", []):
				out.append("  © %s" % line)
			out.append("  licence: %s" % part.get("license", ""))
	var licenses: Dictionary = Engine.get_license_info()
	for license_name in licenses:
		out.append("")
		out.append("— %s —" % license_name)
		out.append(String(licenses[license_name]))
	return "\n".join(out)
