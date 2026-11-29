extends Node2D

## Team-swap ring (team-swap VFX): an ink-outlined ring in the fighter's NEW
## team colour that expands out of the body and fades, riding along with the
## fighter (held weakly — it can die or be freed mid-ring). Drawn in code so
## the stroke stays the same width as it grows. Lives in the arena's Effects
## node, so Play Again's sweep clears it. With the Settings "Team Symbols"
## toggle on (colour-blind support), the ring takes the new team's
## TeamSymbols shape: an expanding triangle, square or diamond (circle = the
## plain ring).

const INK_EXTRA := 4.0   # ink stroke = colour stroke + this

var radius: float = 0.0
var width: float = 6.0
var color: Color = Color.WHITE
## The new team (its symbol's shape), -1 = a plain ring.
var team_id: int = -1

var _target: WeakRef = null

## from_r -> to_r over `seconds`, fading out over the second half.
static func spawn(effects: Node, actor: Node2D, ring_color: Color, from_r: float, to_r: float,
		stroke: float, seconds: float, team: int = -1) -> Node2D:
	var ring = load("res://Scripts/FX/PaintRing.gd").new()
	ring.name = "PaintRing"
	ring.color = ring_color
	ring.team_id = team
	ring.radius = from_r
	ring.width = stroke
	ring.z_index = 6   # over actors and tiles, under weapons (10)
	ring._target = weakref(actor)
	effects.add_child(ring)
	ring.global_position = actor.global_position
	var t: Tween = ring.create_tween().set_parallel(true)
	t.tween_property(ring, "radius", to_r, seconds).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	t.tween_property(ring, "modulate:a", 0.0, seconds * 0.5).set_delay(seconds * 0.5)
	t.chain().tween_callback(ring.queue_free)
	return ring

func get_target():
	return _target.get_ref() if _target else null

func _process(_delta: float) -> void:
	var actor = get_target()
	if is_instance_valid(actor) and actor.is_inside_tree() and actor.visible:
		global_position = actor.global_position
	queue_redraw()

## For probes: the shape drawn (TeamSymbols.Shape), -1 for the plain ring.
func get_drawn_shape() -> int:
	return TeamSymbols.shape(team_id) if TeamSymbols.enabled() else -1

func _draw() -> void:
	var s := get_drawn_shape()
	if s > TeamSymbols.Shape.CIRCLE:
		var pts := TeamSymbols.points(team_id, radius)
		TeamSymbols.draw_outline(self, pts, TeamPalette.INK, width + INK_EXTRA)
		TeamSymbols.draw_outline(self, pts, color, width)
		return
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, 48, TeamPalette.INK, width + INK_EXTRA, true)
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, 48, color, width, true)
