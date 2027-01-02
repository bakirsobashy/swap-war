@tool
class_name MovingPlatform
extends AnimatableBody2D

## A platform that travels between its place in the scene and `travel` further
## on, and waits at both ends (Ferry's raft). Put it where it starts, set
## `travel`, and it runs by itself.
##
##   - RIDING: weapons are carried by friction. Fighters are carried by
##     Actor-Movement, which measures friction and top speed against the
##     ground they stand on.
##   - MATCH: it waits at the start until "GO!", stops with the pause, and
##     goes back to the start for Play Again (group "match_reset").
##   - NAV: group "nav_movers". NavBaker turns it into a platform whose edges
##     move with it (NavGraph.sync_mover) and links it to the floor beside its
##     two stops, so bots wait for it, ride it and get off.
##
## @tool only so that exports keep the values an arena sets on its instance
## (see CLAUDE.md); nothing runs in the editor.
##
## Compile-safety: no autoload references, so headless `-s` probes can
## instantiate scenes that contain this script.

const NavBakerScript := preload("res://Scripts/AI/NavBaker.gd")

## The far end, measured from where the platform starts.
@export var travel: Vector2 = Vector2(400.0, 0.0)
## Cruising speed (px/s).
@export var speed: float = 160.0
## How gently it starts and stops (px/s²).
@export var acceleration: float = 240.0
## Seconds it waits at each end.
@export var wait_seconds: float = 1.5

## Distance from the start along `travel`, and the speed it moves at now.
var _distance: float = 0.0
var _current_speed: float = 0.0
## +1 on the way out, -1 on the way back.
var _heading: float = 1.0
var _wait_left: float = 0.0
var _start: Vector2 = Vector2.ZERO
var _graph: RefCounted = null

func _ready() -> void:
	if Engine.is_editor_hint():
		set_physics_process(false)
		return
	add_to_group("nav_movers")
	add_to_group("match_reset")
	# The body reports its real velocity to whatever stands on it.
	sync_to_physics = true
	_start = position
	_wait_left = wait_seconds

func _physics_process(delta: float) -> void:
	if not _is_countdown():
		_advance(delta)
		position = _start + travel.normalized() * _distance
	_sync_nav()

## Play Again: back to the start (ArenaManager, group "match_reset").
func reset_for_match() -> void:
	_distance = 0.0
	_current_speed = 0.0
	_heading = 1.0
	_wait_left = wait_seconds
	position = _start

func _advance(delta: float) -> void:
	if _wait_left > 0.0:
		_wait_left -= delta
		return
	var left := _distance_left()
	# Slow down in time to stop at the end.
	var allowed := minf(speed, sqrt(2.0 * acceleration * left))
	_current_speed = minf(_current_speed + acceleration * delta, allowed)
	# The floor keeps the last fraction of a pixel from taking forever.
	var step := maxf(_current_speed * delta, 0.25)
	if step >= left:
		_distance = travel.length() if _heading > 0.0 else 0.0
		_current_speed = 0.0
		_heading = -_heading
		_wait_left = wait_seconds
		return
	_distance += step * _heading

func _distance_left() -> float:
	return travel.length() - _distance if _heading > 0.0 else _distance

func _is_countdown() -> bool:
	var manager := get_node_or_null("/root/ArenaManager")
	return manager != null and manager.is_countdown()

# --- what the bots need to know ----------------------------------------------

## Waiting at stop `dock` (0 = the start, 1 = the far end) for at least
## `seconds` more — time enough to walk on or off.
func is_docked(dock: int, seconds: float = 0.0) -> bool:
	return _wait_left > seconds and _waiting_at() == dock

## How fast it moves sideways now (px/s, signed).
func get_speed_x() -> float:
	return _current_speed * _heading * travel.normalized().x

## Seconds from now until someone who gets to `dock` in `after` seconds can
## step on: the first stay there that still lasts `at_least` once they arrive.
func seconds_to_dock(dock: int, at_least: float = 0.0, after: float = 0.0) -> float:
	var stay_from := 0.0
	var stay_until := maxf(_wait_left, 0.0)
	if _wait_left <= 0.0 or _waiting_at() != dock:
		var next := 1 if _heading > 0.0 else 0
		stay_from = stay_until + _seconds_for(_distance_left())
		if next != dock:
			stay_from += ride_seconds()
		stay_until = stay_from + wait_seconds
	# A full stay is `wait_seconds` long, so this ends with the next one at the
	# latest (the one going on now may be nearly over).
	var needed := minf(at_least, wait_seconds)
	while stay_until - maxf(stay_from, after) < needed:
		stay_until += 2.0 * ride_seconds()
		stay_from = stay_until - wait_seconds
	return maxf(stay_from, after)

## One wait plus one crossing.
func ride_seconds() -> float:
	return wait_seconds + _seconds_for(travel.length())

func _seconds_for(distance: float) -> float:
	return distance / maxf(speed, 1.0) + speed / maxf(acceleration, 1.0)

## The stop it stands at while waiting. It has turned round already, so the
## heading points away from it.
func _waiting_at() -> int:
	return 0 if _heading > 0.0 else 1

## Its walkable top, now (the same contract as HazardArea's).
func get_nav_rect() -> Rect2:
	var shape := get_node_or_null("CollisionShape2D") as CollisionShape2D
	if shape == null or not (shape.shape is RectangleShape2D):
		return Rect2()
	return NavBakerScript.shape_world_rect(shape)

## The same top at its two stops: [start, far end].
func get_dock_rects() -> Array[Rect2]:
	var at_start := get_nav_rect()
	at_start.position -= travel.normalized() * _distance
	return [at_start, Rect2(at_start.position + travel, at_start.size)]

func _sync_nav() -> void:
	if _graph == null:
		_graph = NavBakerScript.find_cached(self)
	if _graph != null:
		_graph.sync_mover(self)
