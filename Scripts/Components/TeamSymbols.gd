class_name TeamSymbols

## Team symbols (colour-blind support, full-game plan 6.1.1, plan
## `docs/godot-prompter/plans/team-symbols.md`): one shape per team, indexed
## by team id like TeamPalette.COLORS, so a team reads by shape as well as by
## colour. Red/green is the most common colour-blind confusion, and the game
## asks "who's on my team now?" every 10 s.
##
## Drawn wherever colour says which team a fighter is on: the fighter's belly
## badge (TeamBadge), the swap preview (ActorMarker, TeamTimer), the
## scoreboard dot (TeamDot) and the swap ring (PaintRing). Everything is
## drawn in code: crisp at any zoom, no textures.
##
## The Settings "Team Symbols" row switches them (SettingsManager
## .team_symbols_enabled, default on); every surface reads enabled() live.

enum Shape { CIRCLE, TRIANGLE, SQUARE, DIAMOND }

## Team id -> shape. No star (the scoreboard leader and the post-round winner
## already wear one) and no down-pointing triangle (the player's arrow).
const SHAPES: Array[int] = [Shape.CIRCLE, Shape.TRIANGLE, Shape.SQUARE, Shape.DIAMOND]
const NAMES: Array[String] = ["circle", "triangle", "square", "diamond"]
const CIRCLE_SEGMENTS := 32

## The Settings toggle (true when there's no SettingsManager, e.g. a bare
## scene run).
static func enabled() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return true
	var settings := tree.root.get_node_or_null("SettingsManager")
	if settings == null:
		return true
	var value: Variant = settings.get("team_symbols_enabled")
	return value == null or bool(value)

## The team's shape (a Shape value), -1 for an unknown team.
static func shape(team_id: int) -> int:
	if team_id < 0 or team_id >= SHAPES.size():
		return -1
	return SHAPES[team_id]

static func shape_name(team_id: int) -> String:
	var s := shape(team_id)
	return NAMES[s] if s >= 0 else ""

## The team's outline as a closed polygon (no repeated first point) centred
## on the origin. `radius` is the visual size: every shape is scaled to look
## about as big as a circle of that radius, and the triangle is centred on
## its bounding box, not its centroid, so it doesn't sit high.
static func points(team_id: int, radius: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	match shape(team_id):
		Shape.CIRCLE:
			for i in CIRCLE_SEGMENTS:
				var a := TAU * float(i) / float(CIRCLE_SEGMENTS)
				pts.append(Vector2(cos(a), sin(a)) * radius)
		Shape.TRIANGLE:
			var r := radius * 1.2
			pts.append(Vector2(0.0, -0.75 * r))
			pts.append(Vector2(0.866 * r, 0.75 * r))
			pts.append(Vector2(-0.866 * r, 0.75 * r))
		Shape.SQUARE:
			var h := radius * 0.85
			pts.append(Vector2(-h, -h))
			pts.append(Vector2(h, -h))
			pts.append(Vector2(h, h))
			pts.append(Vector2(-h, h))
		Shape.DIAMOND:
			# Taller than wide, so it never reads as a turned square.
			var w := radius * 0.85
			var t := radius * 1.15
			pts.append(Vector2(0.0, -t))
			pts.append(Vector2(w, 0.0))
			pts.append(Vector2(0.0, t))
			pts.append(Vector2(-w, 0.0))
	return pts

## The team's symbol on `canvas`: `fill` inside an `ink` outline of
## `ink_width` (0 = no outline). Nothing for an unknown team.
static func draw(canvas: CanvasItem, team_id: int, center: Vector2, radius: float,
		fill: Color, ink: Color = TeamPalette.INK, ink_width: float = 2.0) -> void:
	var s := shape(team_id)
	if s < 0:
		return
	if s == Shape.CIRCLE:
		canvas.draw_circle(center, radius, fill, true, -1.0, true)
		if ink_width > 0.0:
			canvas.draw_circle(center, radius, ink, false, ink_width, true)
		return
	var pts := points(team_id, radius)
	for i in pts.size():
		pts[i] += center
	canvas.draw_colored_polygon(pts, fill)
	if ink_width > 0.0:
		draw_outline(canvas, pts, ink, ink_width)

## A closed outline through `pts` with round joints (draw_polyline leaves
## notches at sharp corners when it's thick).
static func draw_outline(canvas: CanvasItem, pts: PackedVector2Array, color: Color, width: float) -> void:
	var n := pts.size()
	for i in n:
		canvas.draw_line(pts[i], pts[(i + 1) % n], color, width, true)
	for p in pts:
		canvas.draw_circle(p, width * 0.5, color, true, -1.0, true)
