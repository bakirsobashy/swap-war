extends Node2D

## The fighter's team symbol (TeamSymbols): a paper-white, ink-outlined shape
## on the belly, under the face. Actor_Body creates it as a child of the body
## Sprite2D, so it leans, squashes, flickers (invulnerability) and flashes
## (shared hit-flash material) with the body; TeamMember sets the team on
## every swap. Hidden while the Settings "Team Symbols" toggle is off.

## Sprite-local, in world px: the 64 px body's belly sits below the mouth.
const OFFSET := Vector2(0.0, 14.0)
const RADIUS := 9.0
const INK_WIDTH := 2.5
const PAPER := Color(1.0, 0.996, 0.973)

var team_id: int = -1

func _ready() -> void:
	name = "TeamBadge"
	position = OFFSET
	# Same material as the body: the hit flash whitens it with the body.
	use_parent_material = true
	var settings := get_node_or_null("/root/SettingsManager")
	if settings and settings.has_signal("setting_changed"):
		settings.setting_changed.connect(_refresh)
	_refresh()

func set_team(id: int) -> void:
	if id == team_id:
		return
	team_id = id
	_refresh()

## For probes: the shape on the belly right now (TeamSymbols.Shape), -1 when
## nothing is drawn.
func get_drawn_shape() -> int:
	return TeamSymbols.shape(team_id) if visible else -1

func _refresh() -> void:
	visible = TeamSymbols.enabled() and TeamSymbols.shape(team_id) >= 0
	queue_redraw()

func _draw() -> void:
	TeamSymbols.draw(self, team_id, Vector2.ZERO, RADIUS, PAPER, TeamPalette.INK, INK_WIDTH)
