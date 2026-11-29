extends CanvasLayer

## Rows that don't apply right now (the unused match limit) fade.
const INACTIVE_TINT := Color(1, 1, 1, 0.4)
## AIStepper item 0 is "1 bot".
const AI_COUNT_MIN := 1

@onready var main_panel: Control = %MainPanel
@onready var options_panel: PanelContainer = %OptionsPanel
@onready var help_panel: PanelContainer = %HelpPanel
@onready var settings_panel: SettingsPanel = %SettingsPanel
@onready var weapons_panel: WeaponsPanel = %WeaponsPanel
@onready var credits_panel: CreditsPanel = %CreditsPanel
@onready var weapons_btn: Button = %WeaponsBtn
@onready var touch_layout_editor: Control = %TouchLayoutEditor

@onready var ai_stepper: Stepper = %AIStepper
@onready var arena_stepper: Stepper = %ArenaStepper
@onready var mode_stepper: Stepper = %ModeStepper
@onready var score_label: Label = %ScoreLabel
@onready var score_row: Control = %ScoreRow
@onready var score_slider: HSlider = %ScoreSlider
@onready var score_value: Label = %ScoreValue
@onready var duration_label: Label = %DurationLabel
@onready var duration_row: Control = %DurationRow
@onready var duration_slider: HSlider = %DurationSlider
@onready var duration_value: Label = %DurationValue

@onready var corner_sound: Button = %CornerSound
@onready var corner_music: Button = %CornerMusic
@onready var quit_btn: Button = %QuitBtn

## First control focused by a keyboard/gamepad navigation press, per panel.
@onready var _default_focus: Dictionary = {
	main_panel: %PlayBtn,
	options_panel: %StartMatchBtn,
	help_panel: %HelpBackBtn,
	settings_panel: settings_panel.get_default_focus(),
	weapons_panel: weapons_panel.get_default_focus(),
	credits_panel: credits_panel.get_default_focus(),
}

var _ai_count := 3
var _win_mode := SettingsManager.WinMode.SCORE_TARGET
var _score_target := 10
var _match_duration := 120.0
var _arena_index := 0
## Weapons switched off in CHOOSE WEAPONS; saved with START MATCH.
var _disabled_weapons := PackedStringArray()

func _ready() -> void:
	if SettingsManager:
		_ai_count = SettingsManager.ai_count
		_win_mode = SettingsManager.win_mode
		_score_target = SettingsManager.score_target
		_match_duration = SettingsManager.match_duration_seconds
		_arena_index = _path_to_index(SettingsManager.selected_arena_path)
		_disabled_weapons = SettingsManager.disabled_weapons.duplicate()

	_populate_arena_options()
	_update_options_ui()
	_update_settings_ui()
	quit_btn.visible = _can_quit()
	_show_panel(main_panel)
	credits_panel.back_requested.connect(_on_back_pressed)
	if AudioManager:
		AudioManager.play_menu_music()

## A browser tab can't close itself and iOS apps never quit themselves, so
## Quit only shows on desktop and Android.
func _can_quit() -> bool:
	return not (OS.has_feature("web") or OS.has_feature("ios"))

func _input(event: InputEvent) -> void:
	MenuFocus.note_input(event)

func _unhandled_input(event: InputEvent) -> void:
	if touch_layout_editor.visible:
		return
	# B / Esc steps back out of a panel (never quits from the main screen —
	# only Android's Back does that).
	if event.is_action_pressed("ui_cancel") and not main_panel.visible:
		go_back()
		get_viewport().set_input_as_handled()
		return
	for panel: Control in _default_focus:
		if panel.visible:
			MenuFocus.focus_on_nav(event, _default_focus[panel])
			return

## Android's Back steps out one level: layout editor -> Settings, any panel ->
## the main screen, and the main screen quits (the platform's root behaviour).
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and is_node_ready():
		go_back()

func go_back() -> void:
	if touch_layout_editor.visible:
		_on_touch_editor_closed()
	elif weapons_panel.visible:
		_on_weapons_back()
	elif not main_panel.visible:
		_on_back_pressed()
	else:
		get_tree().quit()

func _show_panel(panel: Control) -> void:
	main_panel.visible = false
	options_panel.visible = false
	help_panel.visible = false
	settings_panel.visible = false
	weapons_panel.visible = false
	credits_panel.visible = false
	touch_layout_editor.visible = false
	panel.visible = true
	# Drop focus left on a now-hidden button: the next nav press re-seeds it,
	# or, for a keys/gamepad player, the new panel's default takes it now.
	MenuFocus.refocus(get_viewport(), _default_focus.get(panel))

func _on_play_pressed() -> void:
	_show_panel(options_panel)
	_update_options_ui()

func _on_how_to_play_pressed() -> void:
	_show_panel(help_panel)

## The "credits" link in the main screen's corner.
func _on_credits_pressed() -> void:
	_show_panel(credits_panel)

func _on_settings_pressed() -> void:
	_show_panel(settings_panel)
	_update_settings_ui()

func _on_customize_touch_pressed() -> void:
	# The panel's visibility_changed runs the editor's enter lifecycle.
	_show_panel(touch_layout_editor)

func _on_touch_editor_closed() -> void:
	# Editor BACK returns to SETTINGS (the plain back button goes to main).
	_show_panel(settings_panel)

func _on_quit_pressed() -> void:
	get_tree().quit()

func _on_back_pressed() -> void:
	_show_panel(main_panel)

func _on_start_match_pressed() -> void:
	if SettingsManager:
		SettingsManager.set_match_options(_ai_count, _win_mode, _score_target, _match_duration)
		SettingsManager.set_disabled_weapons(_disabled_weapons)
		SettingsManager.set_arena_path(ArenaDatabase.get_arena_path_by_index(_arena_index))
	get_tree().change_scene_to_file(SettingsManager.selected_arena_path)

func _on_weapons_pressed() -> void:
	weapons_panel.set_disabled(_disabled_weapons)
	_show_panel(weapons_panel)

## Weapons panel BACK (arrow / Android Back) returns to Match Options.
func _on_weapons_back() -> void:
	_show_panel(options_panel)
	_update_options_ui()

func _on_weapons_changed() -> void:
	_disabled_weapons = weapons_panel.get_disabled()
	_update_options_ui()

## Match Options DEFAULTS: factory match values (saved with START MATCH).
func _on_options_defaults_pressed() -> void:
	if SettingsManager:
		_ai_count = SettingsManager.MATCH_DEFAULTS["ai_count"]
		_win_mode = SettingsManager.MATCH_DEFAULTS["win_mode"]
		_score_target = SettingsManager.MATCH_DEFAULTS["score_target"]
		_match_duration = SettingsManager.MATCH_DEFAULTS["match_duration_seconds"]
	_arena_index = ArenaDatabase.get_default_index()
	_disabled_weapons = PackedStringArray()
	_update_options_ui()

func _on_ai_stepper_changed(index: int) -> void:
	_ai_count = index + AI_COUNT_MIN
	_update_options_ui()

func _on_score_slider_changed(value: float) -> void:
	_score_target = int(value)
	_update_options_ui()

func _on_duration_slider_changed(value: float) -> void:
	_match_duration = value
	_update_options_ui()

func _on_mode_option_changed(index: int) -> void:
	_win_mode = index as SettingsManager.WinMode
	_update_options_ui()

func _on_arena_option_changed(index: int) -> void:
	_arena_index = index
	_update_options_ui()

## Main-screen corner mute buttons: same toggles as the Settings rows
## (SettingsPanel emits audio_changed, which re-syncs these icons).
func _on_sfx_toggle_pressed() -> void:
	settings_panel.toggle_sound()

func _on_music_toggle_pressed() -> void:
	settings_panel.toggle_music()

func _update_options_ui() -> void:
	ai_stepper.set_selected_no_signal(_ai_count - AI_COUNT_MIN)
	arena_stepper.set_selected_no_signal(_arena_index)
	mode_stepper.set_selected_no_signal(_win_mode)
	score_slider.set_value_no_signal(_score_target)
	score_value.text = str(_score_target)
	duration_slider.set_value_no_signal(_match_duration)
	duration_value.text = "%d:%02d" % [floori(_match_duration / 60.0), int(_match_duration) % 60]
	# Only one limit ends a match (ArenaManager: the score target in
	# SCORE_TARGET, the timer in TIMED_SCORE), so grey out the other.
	var by_score := _win_mode == SettingsManager.WinMode.SCORE_TARGET
	_set_row_active(score_label, score_row, score_slider, by_score)
	_set_row_active(duration_label, duration_row, duration_slider, not by_score)
	# The panel filters unknown names and never allows "all off".
	weapons_panel.set_disabled(_disabled_weapons)
	_disabled_weapons = weapons_panel.get_disabled()
	weapons_btn.text = "%d / %d  ›" % [weapons_panel.get_enabled_count(), weapons_panel.get_total_count()]

func _set_row_active(label: Control, row: Control, slider: Slider, active: bool) -> void:
	var tint := Color.WHITE if active else INACTIVE_TINT
	label.modulate = tint
	row.modulate = tint
	slider.editable = active

func _populate_arena_options() -> void:
	arena_stepper.items = PackedStringArray(ArenaDatabase.get_arena_names())
	arena_stepper.set_selected_no_signal(_arena_index)

func _path_to_index(path: String) -> int:
	for i in range(ArenaDatabase.ARENAS.size()):
		if ArenaDatabase.ARENAS[i]["path"] == path:
			return i
	return ArenaDatabase.get_default_index()

func _update_settings_ui() -> void:
	settings_panel.refresh()
	_refresh_corner_icons()

func _refresh_corner_icons() -> void:
	if not SettingsManager:
		return
	corner_sound.icon = SettingsPanel.sound_icon(SettingsManager.sfx_enabled)
	corner_music.icon = SettingsPanel.music_icon(SettingsManager.music_enabled)

func _play_click() -> void:
	if AudioManager:
		AudioManager.play_ui_click()
