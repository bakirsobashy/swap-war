extends Control

## Scoreboard team marker (Notebook Doodle): the team's symbol (TeamSymbols)
## in its colour with an ink outline, or a plain circle while the Settings
## "Team Symbols" toggle is off. Drawn in code so it stays crisp and redraws
## on every swap.

const OUTLINE_WIDTH := 2.0
## Symbol size inside the 18 px slot (the triangle and diamond reach past
## the circle's radius).
const SYMBOL_RADIUS := 7.5

var color: Color = Color.WHITE:
	set(value):
		color = value
		queue_redraw()

## The team the colour belongs to (-1 = unknown: circle).
var team_id: int = -1:
	set(value):
		team_id = value
		queue_redraw()

func _init() -> void:
	custom_minimum_size = Vector2(18, 18)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_vertical = Control.SIZE_SHRINK_CENTER

func _ready() -> void:
	var settings := get_node_or_null("/root/SettingsManager")
	if settings and settings.has_signal("setting_changed"):
		settings.setting_changed.connect(queue_redraw)

## For probes: the shape drawn (TeamSymbols.Shape), -1 for the plain circle.
func get_drawn_shape() -> int:
	return TeamSymbols.shape(team_id) if TeamSymbols.enabled() else -1

func _draw() -> void:
	var center := size * 0.5
	if get_drawn_shape() >= 0:
		TeamSymbols.draw(self, team_id, center, SYMBOL_RADIUS, color, TeamPalette.INK, OUTLINE_WIDTH)
		return
	var radius := minf(size.x, size.y) * 0.5 - OUTLINE_WIDTH * 0.5
	draw_circle(center, radius, color, true, -1.0, true)
	draw_circle(center, radius, TeamPalette.INK, false, OUTLINE_WIDTH, true)
