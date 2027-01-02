class_name SwapTiles
extends Node2D

## Two sets of tiles that take turns (Swap Stairs). One side is solid, the
## other is only a ghost that shows where the tiles go next. Every timed team
## swap trades them; during TeamManager's 2 s preview both sides blink.
##
## To use it, put two TileMapLayers named SideA and SideB under this node, with
## the arena's tile set. SideA is the solid one when a match starts.
##
## The bots' map follows (group "nav_tiles", read by NavBaker). Tiles that hang
## over a pit leave it when the blinking starts, so no bot is halfway across
## a bridge as it goes. Stairs stay until the swap: falling off those is safe.
##
## Compile-safety: no autoload references, so headless `-s` probes can
## instantiate scenes that contain this script.

const NavBakerScript := preload("res://Scripts/AI/NavBaker.gd")

## Look of the side that is not there yet, and how strong it gets while the
## swap is coming.
const GHOST_COLOR := Color(1.0, 0.714, 0.0, 0.45)
const GHOST_ALPHA_COMING := 0.85
## The solid side never fades below this: it still carries fighters.
const LEAVING_ALPHA_MIN := 0.4
const BLINKS_PER_SECOND := 3.0
## New tiles start this bright and settle to plain white.
const ARRIVAL_COLOR := Color(1.5, 1.3, 0.6, 1.0)
const ARRIVAL_SECONDS := 0.35

@onready var _sides: Array[TileMapLayer] = [$SideA, $SideB]

var _solid: int = 0
var _swap_coming: bool = false
var _blink_time: float = 0.0
var _arrival: Tween = null
var _nav_dirty: bool = false

func _ready() -> void:
	add_to_group("nav_tiles")
	add_to_group("match_reset")
	var teams := get_node_or_null("/root/TeamManager")
	if teams != null:
		teams.next_teams_rolled.connect(_on_next_teams_rolled)
		teams.next_teams_cleared.connect(_on_next_teams_cleared)
		teams.teams_swapped.connect(_on_teams_swapped)
	_apply_sides()

func _process(delta: float) -> void:
	if not _swap_coming:
		return
	_blink_time += delta
	# Starts at 0, so the blink grows out of the normal look.
	var wave := 0.5 - 0.5 * cos(_blink_time * TAU * BLINKS_PER_SECOND)
	_sides[_solid].modulate.a = lerpf(1.0, LEAVING_ALPHA_MIN, wave)
	_sides[1 - _solid].modulate.a = lerpf(GHOST_COLOR.a, GHOST_ALPHA_COMING, wave)

## Play Again starts on side A (ArenaManager, group "match_reset").
func reset_for_match() -> void:
	_solid = 0
	_swap_coming = false
	_apply_sides()
	_nav_changed()

## The side that is solid now: 0 = SideA, 1 = SideB.
func get_solid_side() -> int:
	return _solid

func is_swap_coming() -> bool:
	return _swap_coming

func _on_next_teams_rolled(_next_teams: Dictionary) -> void:
	_swap_coming = true
	_blink_time = 0.0
	_nav_changed()

## The preview ends with the swap itself, or without one (the round ended, or
## sudden death stopped the swaps): then the tiles stay as they are.
func _on_next_teams_cleared() -> void:
	_swap_coming = false
	_apply_sides()
	_nav_changed()

func _on_teams_swapped(_old_teams: Dictionary, _new_teams: Dictionary) -> void:
	_solid = 1 - _solid
	_apply_sides()
	_nav_changed()
	var arrived := _sides[_solid]
	arrived.modulate = ARRIVAL_COLOR
	_arrival = create_tween()
	_arrival.tween_property(arrived, "modulate", Color.WHITE, ARRIVAL_SECONDS)

func _apply_sides() -> void:
	if _arrival != null:
		_arrival.kill()
		_arrival = null
	for i in _sides.size():
		_sides[i].collision_enabled = i == _solid
		_sides[i].modulate = Color.WHITE if i == _solid else GHOST_COLOR

# --- the bots' map -----------------------------------------------------------

## Cells the bots may plan with now (NavBaker): cell -> TileData.
func get_nav_cells() -> Dictionary:
	var cells := {}
	var side := _sides[_solid]
	for cell: Vector2i in side.get_used_cells():
		if _swap_coming and _hangs_over_pit(cell):
			continue
		cells[cell] = side.get_cell_tile_data(cell)
	return cells

## True when a fall from this cell meets no other floor on the way down.
func _hangs_over_pit(cell: Vector2i) -> bool:
	var main := get_parent().get_node_or_null("TileMapLayer") as TileMapLayer
	if main == null:
		return false
	for y in range(cell.y + 1, main.get_used_rect().end.y):
		if main.get_cell_source_id(Vector2i(cell.x, y)) != -1:
			return false
	return true

## One rebuild per frame is enough: a swap sends "cleared" and "swapped".
func _nav_changed() -> void:
	if _nav_dirty:
		return
	_nav_dirty = true
	_rebuild_nav.call_deferred()

func _rebuild_nav() -> void:
	_nav_dirty = false
	if is_inside_tree():
		NavBakerScript.rebake_cached(self)
