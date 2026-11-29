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
const SwingTrail := preload("res://Scripts/FX/SwingTrail.gd")
const Shatter := preload("res://Scripts/FX/Shatter.gd")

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
	# Movement (Actor-Movement → on_land / on_jump). Fall speeds in px/s,
	# tracked over the whole airtime. Below dust_min_fall_speed (stepping off
	# a stair, a slope hop) nothing plays; strength ramps to 1 at
	# dust_hard_fall_speed, where the body also squashes on impact.
	"dust_min_fall_speed": 320.0,
	"dust_hard_fall_speed": 750.0,   # ~290 px of free fall; a full jump lands at ~430
	"dust_per_side": 3,
	"dust_hard_per_side": 7,
	"land_squash": 0.7,
	"jump_puff_strength": 0.2,
	"jump_puff_per_side": 2,
	# Feet: this far below the actor's centre (capsule half-height 31).
	"feet_offset": 30.0,
	# Melee swing trail (MeleeWeapon.attack → on_swing): seconds a swept
	# sample stays on the ribbon — about a whole swing (0.16–0.2 s), so the
	# sword's out-and-back slash shows end to end.
	"trail_seconds": 0.16,
	# Weapons (WeaponBase / WeaponHolder / WeaponSpawner). A free weapon that
	# hits something falling faster than weapon_land_min_speed puffs dust,
	# full size at weapon_land_hard_speed (a sky drop lands at ~700).
	"weapon_land_min_speed": 260.0,
	"weapon_land_hard_speed": 700.0,
	"weapon_land_per_side": 2,
	"weapon_land_hard_per_side": 4,
	# Sky-drop arrival: the sprite grows in over this long, with a poof.
	"weapon_spawn_seconds": 0.25,
	"weapon_spawn_poof": 8,
	# Pickup: the weapon flashes this bright, fading over flash_seconds, and
	# a ring in the picker's colour pops around it.
	"pickup_flash": 2.4,
	"pickup_flash_seconds": 0.2,
	"pickup_ring_from": 8.0,
	"pickup_ring_to": 40.0,
	"pickup_ring_width": 4.0,
	"pickup_ring_seconds": 0.25,
	# Pickable glint: a twinkle every glint_min..glint_max seconds on a free,
	# resting weapon that can be picked up right now.
	"glint_min": 2.2,
	"glint_max": 3.4,
	"glint_size": 15.0,
	"glint_seconds": 0.4,
	"glint_rest_speed": 40.0,
	# Hazards (HazardArea damage ticks → on_hazard_contact; a free weapon
	# landing on a hazard → sparks instead of dust). Sparks fan up from the
	# spike tips under the contact, with a quick white flash-star there, and
	# the hazard's "Visual" flashes brighter.
	"spark_hit": 12,
	"spark_weapon": 7,
	"spark_flash_size": 14.0,
	"spark_flash_seconds": 0.14,
	"hazard_flash": 1.7,
	"hazard_flash_seconds": 0.15,
	# Spark points stay this far inside the hazard's ends.
	"spark_edge_inset": 4.0,
	# Weapon break (WeaponBase._break_weapon → on_weapon_break): the sprite
	# cut into shards that fly apart, a flash-star where it broke, a few
	# grey-paper puffs, and a camera kick when it was the player's weapon.
	"break_shards": 4,
	"break_seconds": 0.7,
	"break_star_radius": 26.0,
	"break_star_seconds": 0.09,
	"break_poof": 6,
	# Shards inherit this share of the weapon's own velocity.
	"break_inherit": 0.4,
	"shake_player_break": 0.2,
	# Hats (Phase 6.1.2): a kill knocks the victim's hat off — it tumbles
	# away along the blow (this many px/s of push on top of Shatter's pop).
	"hat_fly_seconds": 0.9,
	"hat_fly_push": 140.0,
	# Bow (plan B2): the "full draw" glint at the arrow tip.
	"full_draw_glint_size": 13.0,
	"full_draw_glint_seconds": 0.3,
	# Hammer smash (plan B4): the ground dust burst and the player's kick.
	"smash_dust_per_side": 9,
	"shake_smash": 0.35,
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
		_hat_fly_off(effects, victim, spray)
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
			float(TUNING["swap_player_ring_seconds"] if is_player else TUNING["swap_ring_seconds"]), to)
	if changed:
		if from >= 0:
			ImpactFX.swap_shed(effects, fighter.global_position, TeamPalette.color(from), int(TUNING["swap_shed_drops"]))
		var body := fighter.get_node_or_null("VisualBody")
		if body and body.has_method("punch"):
			body.punch(Vector2.ZERO, TUNING["swap_squash"])
	if is_player:
		SwapVignette.spawn(effects, new_color, float(TUNING["swap_vignette_hold"]), float(TUNING["swap_vignette_fade"]))
		shake(TUNING["shake_swap"])

## Landing dust: `fall_speed` is the fastest the actor fell this airtime.
## Soft step-downs play nothing; a hard landing squashes the body too.
func on_land(actor: Node2D, fall_speed: float) -> void:
	var min_speed: float = TUNING["dust_min_fall_speed"]
	if not enabled or fall_speed < min_speed:
		return
	var effects := _effects_for(actor)
	if effects == null:
		return
	var hard: float = TUNING["dust_hard_fall_speed"]
	var s := clampf((fall_speed - min_speed) / maxf(hard - min_speed, 1.0), 0.0, 1.0)
	var per_side := int(lerpf(float(TUNING["dust_per_side"]), float(TUNING["dust_hard_per_side"]), s))
	ImpactFX.dust(effects, _feet(actor), s, per_side)
	if s >= 1.0:
		var body := actor.get_node_or_null("VisualBody")
		if body and body.has_method("punch"):
			# Kick down by about what the squash lifts off the floor, so the
			# feet stay planted.
			body.punch(Vector2.DOWN, TUNING["land_squash"])

## A small puff at the feet on take-off.
func on_jump(actor: Node2D) -> void:
	if not enabled:
		return
	var effects := _effects_for(actor)
	if effects:
		ImpactFX.dust(effects, _feet(actor), TUNING["jump_puff_strength"], int(TUNING["jump_puff_per_side"]))

## A melee swing started: a ribbon swept by the blade, edged in the
## swinger's team colour (who is swinging at you matters in this game).
func on_swing(weapon: Node2D, holder: Node) -> void:
	if not enabled or weapon == null or not weapon.is_inside_tree():
		return
	var effects := _effects_for(weapon)
	if effects == null:
		return
	var team = holder.get_node_or_null("Components/TeamMember") if is_instance_valid(holder) else null
	var edge: Color = TeamPalette.color(team.team_id) if team else Color.WHITE
	SwingTrail.start(effects, weapon, edge, float(TUNING["trail_seconds"]))

## Sky drop: the weapon's sprite grows in from nothing with a poof (the
## sprite only — Visuals also carries the hand socket and muzzle).
func on_weapon_spawned(weapon: Node2D) -> void:
	if not enabled or not is_instance_valid(weapon) or not weapon.is_inside_tree():
		return
	var effects := _effects_for(weapon)
	if effects:
		ImpactFX.poof(effects, weapon.global_position, int(TUNING["weapon_spawn_poof"]))
	var sprite := weapon.get_node_or_null("Visuals/Sprite2D") as Node2D
	if sprite:
		var rest := sprite.scale
		sprite.scale = rest * 0.2
		sprite.create_tween().tween_property(sprite, "scale", rest, float(TUNING["weapon_spawn_seconds"])) \
				.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

## A free weapon hit something while falling at `speed` px/s; `pos` is the
## contact point.
func on_weapon_landed(weapon: Node2D, speed: float, pos: Vector2) -> void:
	var min_speed: float = TUNING["weapon_land_min_speed"]
	if not enabled or speed < min_speed:
		return
	var effects := _effects_for(weapon)
	if effects == null:
		return
	# Metal on spikes: sparks instead of dust.
	var hazard := _hazard_at(pos)
	if hazard:
		on_hazard_contact(hazard, pos.x, int(TUNING["spark_weapon"]))
		return
	var hard: float = TUNING["weapon_land_hard_speed"]
	var s := clampf((speed - min_speed) / maxf(hard - min_speed, 1.0), 0.0, 1.0)
	var per_side := int(lerpf(float(TUNING["weapon_land_per_side"]), float(TUNING["weapon_land_hard_per_side"]), s))
	ImpactFX.dust(effects, pos, s * 0.7, per_side)

## Pickup: the weapon flashes bright and a ring in the picker's colour pops
## around it (riding along with the weapon into the hand).
func on_weapon_pickup(weapon: Node2D, holder: Node) -> void:
	if not enabled or not is_instance_valid(weapon) or not weapon.is_inside_tree():
		return
	var visuals := weapon.get_node_or_null("Visuals") as CanvasItem
	if visuals:
		var bright: float = TUNING["pickup_flash"]
		visuals.modulate = Color(bright, bright, bright, 1.0)
		visuals.create_tween().tween_property(visuals, "modulate", Color.WHITE, float(TUNING["pickup_flash_seconds"]))
	var effects := _effects_for(weapon)
	if effects == null:
		return
	var team = holder.get_node_or_null("Components/TeamMember") if is_instance_valid(holder) else null
	var color: Color = TeamPalette.color(team.team_id) if team else Color.WHITE
	PaintRing.spawn(effects, weapon, color, float(TUNING["pickup_ring_from"]), float(TUNING["pickup_ring_to"]),
			float(TUNING["pickup_ring_width"]), float(TUNING["pickup_ring_seconds"]))

## A weapon wore out (WeaponBase._break_weapon, just before it frees
## itself): its sprite shatters into shards that fly apart, a flash-star
## marks the break, a few paper puffs, and the camera kicks if the player
## was holding it. `holder` may be null (it can break lying free).
func on_weapon_break(weapon: Node2D, holder) -> void:
	if not enabled or not is_instance_valid(weapon) or not weapon.is_inside_tree():
		return
	var effects := _effects_for(weapon)
	if effects == null:
		return
	var sprite := weapon.get_node_or_null("Visuals/Sprite2D") as Sprite2D
	var center := weapon.global_position
	if sprite:
		center = sprite.global_transform * sprite.get_rect().get_center()
		var push := Vector2.ZERO
		if weapon is RigidBody2D:
			push = (weapon as RigidBody2D).linear_velocity * float(TUNING["break_inherit"])
		Shatter.spawn(effects, sprite, int(TUNING["break_shards"]), float(TUNING["break_seconds"]), push)
	ImpactFX.impact_star(effects, center, float(TUNING["break_star_radius"]), float(TUNING["break_star_seconds"]))
	ImpactFX.poof(effects, center, int(TUNING["break_poof"]))
	if _is_player(holder):
		shake(TUNING["shake_player_break"])

## A twinkle on a random point of a pickable weapon's sprite.
func on_weapon_glint(weapon: Node2D) -> void:
	if not enabled or not is_instance_valid(weapon) or not weapon.is_inside_tree():
		return
	var effects := _effects_for(weapon)
	if effects == null:
		return
	var pos := weapon.global_position
	var sprite := weapon.get_node_or_null("Visuals/Sprite2D") as Sprite2D
	if sprite:
		var r := sprite.get_rect().grow(-4.0)
		pos = sprite.global_transform * Vector2(randf_range(r.position.x, r.end.x), randf_range(r.position.y, r.end.y))
	ImpactFX.glint(effects, pos, float(TUNING["glint_size"]), float(TUNING["glint_seconds"]))

## Something touched a hazard at world x `at_x`: sparks fan up from the
## hazard's top edge (the spike tips) there, a quick white flash-star marks
## the contact, and the hazard's "Visual" child flashes brighter.
## HazardArea calls this on every damage tick (blocked hits too — touching
## is enough), via a guarded /root lookup.
func on_hazard_contact(hazard: Node2D, at_x: float, amount: int) -> void:
	if not enabled or not is_instance_valid(hazard) or not hazard.is_inside_tree():
		return
	var effects := _effects_for(hazard)
	if effects == null:
		return
	var pos := spark_point(hazard, at_x)
	ImpactFX.sparks(effects, pos, amount)
	ImpactFX.glint(effects, pos, float(TUNING["spark_flash_size"]), float(TUNING["spark_flash_seconds"]))
	var visual := hazard.get_node_or_null("Visual") as CanvasItem
	if visual:
		var bright: float = TUNING["hazard_flash"]
		visual.modulate = Color(bright, bright, bright, 1.0)
		visual.create_tween().tween_property(visual, "modulate", Color.WHITE, float(TUNING["hazard_flash_seconds"]))

## The spike-tip point above world x `at_x`: the hazard rect's top edge,
## x clamped inside its ends. Falls back to the hazard's origin for a
## hazard without a rectangle shape.
func spark_point(hazard: Node2D, at_x: float) -> Vector2:
	var rect: Rect2 = hazard.get_nav_rect() if hazard.has_method("get_nav_rect") else Rect2()
	if not rect.has_area():
		return hazard.global_position
	var inset: float = TUNING["spark_edge_inset"]
	return Vector2(clampf(at_x, rect.position.x + inset, rect.end.x - inset), rect.position.y)

## The hazard whose rect (grown a few px, so a contact on its surface
## counts) holds `pos`, or null.
func _hazard_at(pos: Vector2) -> Node2D:
	for h in get_tree().get_nodes_in_group("hazards"):
		if h is Node2D and h.has_method("get_nav_rect"):
			var rect: Rect2 = h.get_nav_rect()
			if rect.has_area() and rect.grow(6.0).has_point(pos):
				return h
	return null

## Seconds until a weapon's next glint (randomised so weapons don't sync).
func next_glint_delay() -> float:
	return randf_range(float(TUNING["glint_min"]), float(TUNING["glint_max"]))

## The Hammer's smash hit the ground at `pos`: a big dust burst both ways
## along it, and a camera kick when the player swung it.
func on_smash(_weapon: Node2D, pos: Vector2, holder) -> void:
	if not enabled:
		return
	var effects := _effects_for(_weapon)
	if effects:
		ImpactFX.dust(effects, pos, 1.0, int(TUNING["smash_dust_per_side"]))
	if _is_player(holder):
		shake(TUNING["shake_smash"])

## A charged weapon reached full draw (the Bow): a glint at the arrow tip —
## "let go now".
func on_full_draw(weapon: Node2D) -> void:
	if not enabled or not is_instance_valid(weapon) or not weapon.is_inside_tree():
		return
	var effects := _effects_for(weapon)
	if effects == null:
		return
	var muzzle := weapon.get_node_or_null("Visuals/Muzzle") as Node2D
	var pos := muzzle.global_position if muzzle else weapon.global_position
	ImpactFX.glint(effects, pos, float(TUNING["full_draw_glint_size"]), float(TUNING["full_draw_glint_seconds"]))

## A thrown weapon: the swing-trail ribbon follows its spinning tip for as
## long as the throw is live (SwingTrail samples while is_thrown()), edged in
## the thrower's colour — who threw it at you reads from the colour.
func on_throw(weapon: Node2D, thrower: Node) -> void:
	on_swing(weapon, thrower)

func _effects_for(node: Node) -> Node:
	if node == null or not node.is_inside_tree():
		return null
	var scene := node.get_tree().current_scene
	return scene.get_node_or_null("Effects") if scene else null

func _feet(actor: Node2D) -> Vector2:
	return actor.global_position + Vector2(0.0, float(TUNING["feet_offset"]))

## A kill knocks the victim's hat off: a copy tumbles away along the blow
## (Shatter with one piece) while the fighter itself is hidden; the real hat
## comes back with the respawn.
func _hat_fly_off(effects: Node, victim: Node2D, spray: Vector2) -> void:
	var body := victim.get_node_or_null("VisualBody")
	if body == null or not body.has_method("get_hat_sprite"):
		return
	var hat: Sprite2D = body.get_hat_sprite()
	if hat == null or not hat.is_visible_in_tree():
		return
	Shatter.spawn(effects, hat, 1, float(TUNING["hat_fly_seconds"]), spray * float(TUNING["hat_fly_push"]))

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
