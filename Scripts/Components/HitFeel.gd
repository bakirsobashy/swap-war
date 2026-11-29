extends Node

## Hit & kill feel (docs/godot-prompter/plans/hit-and-kill-feel.md).
##
## Health calls on_hit for every landed hit and on_kill for every death; this
## fans out to the victim's reaction (white flash + kick/squash on its
## VisualBody, droplet spray, impact star — every hit, phase 2), hit-stop (a
## global Engine.time_scale freeze), the arena camera's shake, the death pop
## + droplet burst (ImpactFX), the persistent kill stain (the arena's Stains
## layer) and the hit sound (phase 3: crit / AI-vs-AI aware, voice-capped in
## AudioManager). ScoreManager.point_scored pops the killer's "+1" chip, and
## TeamManager.teams_swapped plays the swap moment (paint rings, the old
## colour shed, the player's screen-edge glow). The camera shake obeys the
## Settings "Screen Shake" toggle (ArenaCamera).
## TUNING is the single table of feel numbers.
##
## Hit-stop and shake are for the PLAYER's fights only: 3-7 AIs hit each
## other constantly, and a freeze the player didn't cause reads as lag (and
## slows the swap clock). AI-vs-AI kills still pop, splat and stain.

const ImpactFX := preload("res://Scripts/FX/ImpactFX.gd")
const KillChip := preload("res://Scripts/FX/KillChip.gd")
const PaintRing := preload("res://Scripts/FX/PaintRing.gd")
const SwapVignette := preload("res://Scripts/FX/SwapVignette.gd")

const TUNING: Dictionary = {
	# Hit-stop: REAL milliseconds spent at hitstop_scale.
	"hitstop_scale": 0.05,
	"hitstop_player_hit_ms": 45,       # the player lands a hit
	"hitstop_player_hurt_ms": 60,      # the player gets hit
	"hitstop_crit_bonus_ms": 25,
	"hitstop_player_kill_ms": 120,     # the player kills or dies
	# Camera shake trauma (0..1) added per event; the camera shakes by trauma².
	"shake_player_hit": 0.2,
	"shake_player_hurt": 0.35,
	"shake_crit_bonus": 0.15,
	"shake_kill": 0.15,                # an AI kill on screen
	"shake_player_kill": 0.55,
	# Stain lands this far along the blow, so the paint sits where it sprays.
	"stain_offset": 12.0,
	# Off-map deaths splash this far inside the camera's visible edge.
	"edge_splash_margin": 24.0,
	# Phase 2 — every landed hit (AI-vs-AI too: these cost nothing global).
	# Victim punch strength (1 = KICK_PX / SQUASH in Actor_Body.gd).
	"punch_strength": 1.0,
	"crit_punch_strength": 1.5,
	# Victim-colour droplets sprayed along the blow.
	"hit_drops": 8,
	"crit_drops": 16,
	# Impact star at the contact point: radius (world px) and scaled seconds.
	"star_radius": 22.0,
	"crit_star_radius": 34.0,
	"star_seconds": 0.06,
	"crit_star_seconds": 0.1,
	# The contact point sits this far back from the victim's centre, toward
	# where the blow came from.
	"contact_inset": 18.0,
	# Team swap (TeamManager.teams_swapped) — every fighter whose colour
	# changed: a ring in the new colour, the old colour shed as droplets and a
	# squash pop. The player always gets the big ring (even keeping their
	# colour), the screen-edge glow in their new colour and a camera kick.
	"swap_ring_from": 22.0,
	"swap_ring_to": 78.0,
	"swap_ring_width": 6.0,
	"swap_ring_seconds": 0.4,
	"swap_player_ring_to": 130.0,
	"swap_player_ring_width": 9.0,
	"swap_player_ring_seconds": 0.55,
	"swap_shed_drops": 12,
	"swap_squash": 0.8,
	"swap_vignette_hold": 0.12,
	"swap_vignette_fade": 0.5,
	"shake_swap": 0.3,
}

## Master switch for everything here (pops, stains, shake, hit-stop).
var enabled: bool = true
## Hit-stop alone. Defaults OFF under the headless display server: the probes
## count physics ticks (hit pacing, swing cadence, live matches), and a
## player-involved freeze would shift them. hit_feel_probe turns it back on.
var hitstop_enabled: bool = true

## Real-clock end of the current freeze (Time.get_ticks_msec); 0 = none.
var _hitstop_until_msec: int = 0

func _ready() -> void:
	# ALWAYS: the restore below must run while the tree is paused.
	process_mode = Node.PROCESS_MODE_ALWAYS
	if DisplayServer.get_name() == "headless":
		hitstop_enabled = false
	get_tree().scene_changed.connect(end_hitstop)
	if ScoreManager:
		ScoreManager.point_scored.connect(on_point_scored)
	if TeamManager:
		TeamManager.teams_swapped.connect(on_team_swap)

func _process(_delta: float) -> void:
	if _hitstop_until_msec == 0:
		return
	# Real clock, checked every frame: a pause or the post-round screen during
	# a freeze must never leave the game crawling — time_scale slows the
	# menus' tweens too.
	if get_tree().paused or Time.get_ticks_msec() >= _hitstop_until_msec:
		end_hitstop()

## color: the victim's team colour at the hit (tints the droplets).
func on_hit(victim: Node, attacker, _amount: float, dir: Vector2, is_critical: bool,
		color: Color = Color.WHITE) -> void:
	if not enabled:
		return
	_hit_visuals(victim, dir, is_critical, color)
	var player_hurt := _is_player(victim)
	var involves_player := player_hurt or _is_player(attacker)
	if AudioManager:
		AudioManager.play_hit(is_critical, involves_player)
	if not involves_player:
		return
	var ms: int = TUNING["hitstop_player_hurt_ms"] if player_hurt else TUNING["hitstop_player_hit_ms"]
	var trauma: float = TUNING["shake_player_hurt"] if player_hurt else TUNING["shake_player_hit"]
	if is_critical:
		ms += int(TUNING["hitstop_crit_bonus_ms"])
		trauma += float(TUNING["shake_crit_bonus"])
	hitstop(ms)
	shake(trauma)

## Phase 2 victim reaction, on every landed hit: the white flash and the
## kick + squash on the visual body, the droplet spray along the blow and the
## impact star at the contact point. Crits get more of each.
func _hit_visuals(victim: Node, dir: Vector2, is_critical: bool, color: Color) -> void:
	var victim_2d := victim as Node2D
	if victim_2d == null or not victim_2d.is_inside_tree():
		return
	var blow := dir.normalized() if not dir.is_zero_approx() else Vector2.UP
	var body := victim_2d.get_node_or_null("VisualBody")
	if body and body.has_method("punch"):
		body.flash()
		body.punch(blow, TUNING["crit_punch_strength"] if is_critical else TUNING["punch_strength"])
	var scene := victim_2d.get_tree().current_scene
	if scene == null:
		return
	var effects := scene.get_node_or_null("Effects")
	if effects == null:
		return
	var center := victim_2d.global_position
	ImpactFX.hit_spray(effects, center, blow, color,
			int(TUNING["crit_drops"] if is_critical else TUNING["hit_drops"]))
	ImpactFX.impact_star(effects, center - blow * float(TUNING["contact_inset"]),
			float(TUNING["crit_star_radius"] if is_critical else TUNING["star_radius"]),
			float(TUNING["crit_star_seconds"] if is_critical else TUNING["star_seconds"]))

## off_map: the KillZone death plane — no pop and no stain, just a splash at
## the edge of the camera's view so the kill still lands.
func on_kill(victim: Node2D, killer, dir: Vector2, color: Color, off_map: bool) -> void:
	if not enabled or not victim.is_inside_tree():
		return
	var scene := victim.get_tree().current_scene
	if scene == null:
		return
	if _is_player(victim) or _is_player(killer):
		hitstop(TUNING["hitstop_player_kill_ms"])
		shake(TUNING["shake_player_kill"])
	else:
		shake(TUNING["shake_kill"])

	var effects := scene.get_node_or_null("Effects")
	if off_map:
		if effects:
			ImpactFX.edge_splash(effects, _point_in_view(scene, victim.global_position), color)
		return
	var spray := dir.normalized() if not dir.is_zero_approx() else Vector2.UP
	if effects:
		ImpactFX.death_pop(effects, victim)
		ImpactFX.kill_burst(effects, victim.global_position, spray, color)
	var stains := scene.get_node_or_null("Stains")
	if stains and stains.has_method("add_stain"):
		stains.add_stain(victim.global_position + spray * float(TUNING["stain_offset"]), color, spray)

## Kill confirmation (phase 3): a "+1" chip over whoever just scored, in their
## team colour — bigger for the player. Driven by ScoreManager.point_scored, so
## it appears exactly when a point is credited (never on a team kill, a
## self-kill or a hazard death with no attacker).
func on_point_scored(actor: Node, amount: int) -> void:
	var killer := actor as Node2D
	if not enabled or killer == null or not is_instance_valid(killer) or not killer.is_inside_tree():
		return
	var scene := killer.get_tree().current_scene
	if scene == null:
		return
	var effects := scene.get_node_or_null("Effects")
	if effects == null:
		return
	var team = killer.get_node_or_null("Components/TeamMember")
	var color: Color = TeamPalette.color(team.team_id) if team else Color.WHITE
	KillChip.spawn(effects, killer, color, _is_player(killer), amount)

## The swap moment (team-swap VFX). Fires on timed swaps only, never on the
## match-start roll. Dead (hidden) fighters are skipped; their new colour
## shows when they respawn.
func on_team_swap(old_teams: Dictionary, new_teams: Dictionary) -> void:
	if not enabled:
		return
	for actor in new_teams:
		if not is_instance_valid(actor):
			continue
		var fighter := actor as Node2D
		if fighter == null or not fighter.is_inside_tree() or not fighter.visible:
			continue
		var to: int = new_teams[actor]
		var from: int = old_teams.get(actor, -1)
		var is_player := _is_player(fighter)
		if from == to and not is_player:
			continue
		_swap_visuals(fighter, from, to, is_player)

func _swap_visuals(fighter: Node2D, from: int, to: int, is_player: bool) -> void:
	var scene := fighter.get_tree().current_scene
	if scene == null:
		return
	var effects := scene.get_node_or_null("Effects")
	if effects == null:
		return
	var new_color := TeamPalette.color(to)
	var changed := from != to
	PaintRing.spawn(effects, fighter, new_color, float(TUNING["swap_ring_from"]),
			float(TUNING["swap_player_ring_to"] if is_player else TUNING["swap_ring_to"]),
			float(TUNING["swap_player_ring_width"] if is_player else TUNING["swap_ring_width"]),
			float(TUNING["swap_player_ring_seconds"] if is_player else TUNING["swap_ring_seconds"]))
	if changed:
		if from >= 0:
			ImpactFX.swap_shed(effects, fighter.global_position, TeamPalette.color(from), int(TUNING["swap_shed_drops"]))
		var body := fighter.get_node_or_null("VisualBody")
		if body and body.has_method("punch"):
			body.punch(Vector2.ZERO, TUNING["swap_squash"])
	if is_player:
		SwapVignette.spawn(effects, new_color, float(TUNING["swap_vignette_hold"]), float(TUNING["swap_vignette_fade"]))
		shake(TUNING["shake_swap"])

## Freeze the game for `ms` real milliseconds. Overlapping freezes extend to
## the latest end, never add up.
func hitstop(ms: int) -> void:
	if not enabled or not hitstop_enabled or ms <= 0 or get_tree().paused:
		return
	_hitstop_until_msec = maxi(_hitstop_until_msec, Time.get_ticks_msec() + ms)
	Engine.time_scale = TUNING["hitstop_scale"]

func end_hitstop() -> void:
	_hitstop_until_msec = 0
	Engine.time_scale = 1.0

func is_hitstopped() -> bool:
	return _hitstop_until_msec != 0

func shake(trauma: float) -> void:
	if not enabled or trauma <= 0.0:
		return
	var cam := get_tree().get_first_node_in_group("arena_camera")
	if cam and cam.has_method("add_trauma"):
		cam.add_trauma(trauma)

## Untyped: a killer can be a freed actor (Play Again mid-attribution window).
func _is_player(node) -> bool:
	return is_instance_valid(node) and "is_player" in node and bool(node.is_player)

## `pos` clamped inside the active camera's visible rect (inset by a margin).
func _point_in_view(scene: Node, pos: Vector2) -> Vector2:
	var cam := scene.get_viewport().get_camera_2d()
	if cam == null:
		return pos
	var half: Vector2 = cam.get_viewport_rect().size / cam.zoom * 0.5
	var center := cam.get_screen_center_position()
	var m: float = TUNING["edge_splash_margin"]
	return Vector2(
			clampf(pos.x, center.x - half.x + m, center.x + half.x - m),
			clampf(pos.y, center.y - half.y + m, center.y + half.y - m))
