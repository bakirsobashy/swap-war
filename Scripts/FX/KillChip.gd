extends Node2D

## "+1" kill confirmation (hit-and-kill-feel plan §7, phase 3): pops above the
## killer in the killer's team colour (Cabin Sketch, ink outline), rides along
## with them while it rises, then fades and frees. Bigger when the player
## scored. Lives in the arena's Effects node, so Play Again's sweep clears it;
## the killer is held weakly (it can die or be freed mid-chip).

const FONT := preload("res://Assets/ui/ui-2.0/scribble_ui/fonts/CabinSketch-Bold.ttf")

## Start height above the killer's centre: clear of the hat (top ~-48), the
## health bar (-70) and the player's arrow (-84, drawn up to ~-102).
const OFFSET_Y := -132.0
const RISE_PX := 34.0
const LIFETIME := 0.9
## The last part of the lifetime fades out.
const FADE_FRACTION := 0.4
const POP_SCALE := 1.7
const POP_SECONDS := 0.16
## World units — the arena camera zooms out to ~0.54×.
const FONT_SIZE := 50
const PLAYER_FONT_SIZE := 72
const OUTLINE_SIZE := 12

var _target: WeakRef = null
var _age: float = 0.0
var _big: bool = false
var _label: Label = null

## Spawn a chip over `killer` in `effects`. big: the player scored.
static func spawn(effects: Node, killer: Node2D, color: Color, big: bool, amount: int = 1) -> Node2D:
	var chip = load("res://Scripts/FX/KillChip.gd").new()
	chip.setup(killer, color, big, amount)
	effects.add_child(chip)
	chip.global_position = killer.global_position + Vector2(0.0, OFFSET_Y)
	return chip

func setup(killer: Node2D, color: Color, big: bool, amount: int) -> void:
	name = "KillChip"
	z_index = 100   # with the damage numbers
	_target = weakref(killer)
	_big = big
	var settings := LabelSettings.new()
	settings.font = FONT
	settings.font_size = PLAYER_FONT_SIZE if big else FONT_SIZE
	settings.font_color = color
	settings.outline_size = OUTLINE_SIZE
	settings.outline_color = TeamPalette.INK
	_label = Label.new()
	_label.label_settings = settings
	_label.text = "+%d" % amount
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.size = Vector2(180.0, 110.0)
	_label.position = -_label.size * 0.5
	add_child(_label)

func _ready() -> void:
	scale = Vector2.ONE * POP_SCALE
	create_tween().tween_property(self, "scale", Vector2.ONE, POP_SECONDS) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func is_big() -> bool:
	return _big

func get_text() -> String:
	return _label.text if _label else ""

func get_color() -> Color:
	return _label.label_settings.font_color if _label else Color.WHITE

func _process(delta: float) -> void:
	_age += delta
	var t := clampf(_age / LIFETIME, 0.0, 1.0)
	var rise := RISE_PX * (1.0 - (1.0 - t) * (1.0 - t))   # ease-out
	# Ride along with a live, visible killer; otherwise stay where it is.
	var killer = _target.get_ref() if _target else null
	if is_instance_valid(killer) and killer.is_inside_tree() and killer.visible:
		global_position = killer.global_position + Vector2(0.0, OFFSET_Y - rise)
	var fade_start := 1.0 - FADE_FRACTION
	modulate.a = 1.0 if t < fade_start else clampf((1.0 - t) / FADE_FRACTION, 0.0, 1.0)
	if t >= 1.0:
		queue_free()
