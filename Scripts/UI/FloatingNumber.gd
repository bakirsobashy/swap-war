class_name FloatingNumber
extends Node2D

## Damage number (Notebook Doodle): team-coloured Patrick Hand with an ink
## outline. Pops in, floats upward in world space, then fades out and frees.
## A crit reads bigger, pops harder and gets a "!" (hit-and-kill-feel phase 2).

@export var float_speed: float = 30.0
@export var lifetime: float = 1.0
@export var pop_scale: float = 1.4
@export var pop_seconds: float = 0.15
## Crit: resting size and the size it pops in from.
@export var crit_scale: float = 1.35
@export var crit_pop_scale: float = 2.2

@onready var _label: Label = $Label

var _timer: float = 0.0
var _pending_color: Color = Color.WHITE
var _pending_text: String = ""
var _is_critical: bool = false
var _pop_tween: Tween = null

func _ready() -> void:
	# Per-instance settings: the colour is set per hit.
	_label.label_settings = _label.label_settings.duplicate()
	_label.label_settings.font_color = _pending_color
	if _pending_text != "":
		_label.text = _pending_text
	_pop()

func start(value: float, color: Color, _offset: Vector2 = Vector2.ZERO, is_critical: bool = false) -> void:
	_pending_color = color
	_is_critical = is_critical
	_pending_text = str(int(round(value))) + ("!" if is_critical else "")
	_timer = lifetime
	if not _label:
		return
	_label.text = _pending_text
	_label.label_settings.font_color = color
	# Health adds the label to the tree before start(): re-pop at crit size.
	if is_critical:
		_pop()

func is_crit() -> bool:
	return _is_critical

func get_text() -> String:
	return _label.text if _label else _pending_text

## Resting scale (crits rest bigger).
func get_rest_scale() -> float:
	return crit_scale if _is_critical else 1.0

func _pop() -> void:
	if _pop_tween and _pop_tween.is_valid():
		_pop_tween.kill()
	var rest := get_rest_scale()
	scale = Vector2.ONE * (crit_pop_scale if _is_critical else pop_scale)
	_pop_tween = create_tween()
	_pop_tween.tween_property(self, "scale", Vector2.ONE * rest, pop_seconds) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func _process(delta: float) -> void:
	if _timer <= 0.0:
		return

	position += Vector2.UP * float_speed * delta
	_timer -= delta
	# Fade the whole node so the ink outline goes with the fill.
	modulate.a = clampf(_timer / lifetime, 0.0, 1.0)

	if _timer <= 0.0:
		queue_free()
