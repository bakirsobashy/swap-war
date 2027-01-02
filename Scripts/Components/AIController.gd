class_name AIController
extends Node

## 2.0 — decision layer on baked-graph navigation (plan step 5).
##
## Per-tick flow: respawn detect -> reset virtual inputs -> sensors ->
## state machine (states set nav goals / direct inputs) -> NavExecutor
## (overwrites move/jump/drop while a goal is active) -> hazard-escape
## override (top priority) -> publish aim + facing intent.
##
## The virtual-input surface consumed by Actor-Movement is unchanged plus one
## optional member: `facing_intent` (Actor-Movement reads it with an `in`
## guard, so the player path and probe bodies without it are unaffected).

const Sensors = preload("res://Scripts/AI/Sensors.gd")
const StateMachine = preload("res://Scripts/AI/StateMachine.gd")
const IdleState = preload("res://Scripts/AI/States/IdleState.gd")
const PatrolState = preload("res://Scripts/AI/States/PatrolState.gd")
const SeekWeaponState = preload("res://Scripts/AI/States/SeekWeaponState.gd")
const ApproachEnemyState = preload("res://Scripts/AI/States/ApproachEnemyState.gd")
const AttackState = preload("res://Scripts/AI/States/AttackState.gd")
const RetreatState = preload("res://Scripts/AI/States/RetreatState.gd")
const AIDifficultyScript = preload("res://Scripts/AI/AIDifficulty.gd")
const NavBakerScript := preload("res://Scripts/AI/NavBaker.gd")
const NavExecutorScript := preload("res://Scripts/AI/NavExecutor.gd")

## While the executor is moving toward a destination fresher than this, a
## nav_to call is a no-op — per-tick replanning would reset the executor's
## stuck/backoff ladders every tick (they need seconds of continuity to
## ever fire). 96px is the plan's "destination moved materially" threshold.
const NAV_REPLAN_DIST := 96.0

## Ranged fire gate (~16 degrees): the GUN must point at the enemy, not just
## the aim intent — the gun turns gradually after the aim, and shots fired
## mid-swing went behind the AI after a swap flipped its target.
const FIRE_DOT_GATE := 0.96
## A ranged AI whose fire lane stayed blocked this long moves to find one
## (one ray clipping a tile corner is not a blocked lane).
const LOS_BLOCKED_TIME := 0.4
## Direct-steer ledge guard (safe_move): stop-line slack before a lethal or
## hazardous edge, plus the friction coast per px/s of speed (ground friction
## 0.88/tick at 60 tps carries ~0.12 s of travel, plus one tick of input lag).
const LEDGE_SLACK := 10.0
const LEDGE_COAST := 0.14
## Edge reflex (_mind_the_edge). Above COAST_SPEED letting go brakes harder than
## pushing back (friction takes a share of the speed every tick), coasting
## COAST_SECONDS x the speed it sheds; below it pushing back does (EDGE_BRAKE,
## px/s², measured ~1300). Slower than EDGE_CALM the body stops by itself.
## Too late for all that, it jumps: LEAP_SECONDS in the air, for a floor at most
## LEAP_RISE above or LEAP_DROP below this one, landing LEAP_INSET in from its end.
const EDGE_CALM := 40.0
const COAST_SPEED := 165.0
const COAST_SECONDS := 0.122
const EDGE_BRAKE := 1200.0
const LEAP_SECONDS := 0.8
const LEAP_RISE := 40.0
const LEAP_DROP := 260.0
const LEAP_INSET := 31.0
## A threat this far above/below us can be passed under or over freely
## (is_past_threat).
const CROSS_LEVEL_BAND := 128.0
## A throw-built weapon is thrown at enemies this close (and out of swing
## reach); it also sets the AI's Attack reach while holding one.
const THROW_RANGE := 360.0
## Bow (new-weapons plan B2): the draw the AI aims for grows with distance —
## full at BOW_FULL_DRAW_DIST, never under BOW_MIN_DRAW (a too-short draw is
## raised until the arrow can reach at all).
const BOW_FULL_DRAW_DIST := 650.0
const BOW_MIN_DRAW := 0.4
## Arc clearance check: trajectory sample step and horizon (s); a world hit
## closer than ARC_HIT_SLACK to the target still counts as reaching it.
const ARC_STEP := 0.05
const ARC_MAX_TIME := 2.0
const ARC_HIT_SLACK := 30.0
## The arc must cross the target's x within this many px of its height.
const ARC_REACH_SLACK := 40.0

# Virtual inputs read by Actor-Movement.gd
var move_direction: float = 0.0
var wants_jump: bool = false
var wants_attack: bool = false
var wants_drop: bool = false
## Throw the held weapon (Actor-Movement reads it with an `in` guard, as the
## player's Drop_Weapon). Only a weapon built to be thrown is (throw_ready).
var wants_throw: bool = false
## Bow: AttackState sets this the tick it means to loose a drawn arrow (by
## letting go of wants_attack). Any other let-go of a draw — a state change,
## the hazard escape — cancels the draw instead of wasting the arrow.
var bow_release_ok: bool = false
## Per-tick bow memo (bow_draw_target / bow_aim / the arc check).
var _bow_memo: Dictionary = {}
var _bow_memo_frame: int = -1
var _bow_memo_enemy: Node2D = null
var _arc_ray: PhysicsRayQueryParameters2D = null
var aim_direction: Vector2 = Vector2.RIGHT
## Body facing the decision layer wants (Actor-Movement ranks it above both
## move input and the velocity fallback). 0 = no intent: movement governs.
var facing_intent: float = 0.0

@export var is_ai: bool = true
## Tuning profile applied in _ready (AIDifficulty holds the table; the table
## wins over editor-set values — one source of tuning truth).
@export var difficulty: StringName = &"normal"

@export_group("Sensing")
@export var reaction_time: float = 0.25
@export var target_switch_cooldown: float = 0.5
@export var swap_reaction_time: float = 0.35
@export var aim_error_deg: float = 10.0

@export_group("Combat")
@export var attack_range: float = 80.0
@export var retreat_health_ratio: float = 0.3
@export var retreat_range: float = 120.0
@export var retreat_safe_distance: float = 250.0
@export var ai_attack_enabled: bool = true
@export var ranged_preference_bonus: float = 150.0

@export_group("Navigation")
## Baked-graph navigation kill-switch (the plan's one-window emergency
## rollback: set false and the states fall back to direct steering).
@export var nav_enabled: bool = true
@export var jump_risk_weight: float = 1.0
@export var patrol_hop_interval: float = 2.5

var actor: RigidBody2D = null
var weapon_holder: WeaponHolder = null
var health: Health = null
var team_member: TeamMember = null

var sensors: Sensors = null
var machine: StateMachine = null
var nav_executor: NavExecutorScript = null

var _nav_scene: Node = null
var _was_dead: bool = false
var _nav_plan_pos := Vector2(INF, INF)
## Seconds an armed AI must fight before it may retreat again. Set when a
## Retreat times out: nothing heals, so a low-HP AI used to flee forever.
var retreat_lockout: float = 0.0
var _escape_blocked: float = 0.0   # seconds of pushing against a wall while escaping spikes
var _escape_hop_dir: float = 0.0   # hopping over that wall, this way (0 = not)
var _leap_x: float = NAN           # jumped for a floor across a pit, to land here (NAN = not)


func _ready() -> void:
	actor = get_parent() as RigidBody2D

	# Players are controlled by human input, not this controller.
	if actor and "is_player" in actor and actor.is_player:
		is_ai = false

	AIDifficultyScript.apply(self, difficulty)
	_cache_components()
	sensors = Sensors.new(self)
	machine = StateMachine.new(self)
	nav_executor = NavExecutorScript.new()
	nav_executor.setup(self, actor)
	nav_executor.set_risk_weight(jump_risk_weight)
	_register_states()
	_connect_events()

	machine.transition_to("Idle")


func _physics_process(delta: float) -> void:
	if not is_ai or not actor:
		return

	# Before "GO!" the actor is held (Actor-Movement), so don't plan either:
	# the executor would read three seconds of standing still as being stuck.
	if ArenaManager and ArenaManager.is_countdown():
		return

	# Detect respawn: Health disables process_mode on death and restores it later.
	if _was_dead and actor.process_mode != Node.PROCESS_MODE_DISABLED:
		_was_dead = false
		_escape_hop_dir = 0.0
		_leap_x = NAN
		sensors.invalidate_targets()
		machine.transition_to("Idle")
		_nav_plan_pos = Vector2(INF, INF)
		if nav_executor != null:
			nav_executor.on_respawn()

	if retreat_lockout > 0.0:
		retreat_lockout -= delta

	# Reset one-shot inputs each tick; states will set them.
	move_direction = 0.0
	wants_jump = false
	wants_attack = false
	wants_drop = false
	wants_throw = false
	bow_release_ok = false

	sensors.update(delta)
	# Team-swap reaction window: the machine HOLDS its state with every
	# decision input silent until the sensors re-acquire. Running it here
	# tore the fight down (no enemy -> Idle -> a random Patrol hop) even when
	# the swap kept the same enemy. A live nav goal still finishes its move —
	# a jump cut off mid-air would land short (into the spikes).
	if not sensors.in_swap_window():
		machine.physics_update(delta)
	# The executor runs AFTER the decision machine and overwrites the movement
	# inputs while a nav goal is active — clean attribution, one owner.
	if nav_enabled and nav_executor != null:
		nav_executor.update(delta)

	# Hazard escape outranks every decision: standing in spikes means the
	# current plan already failed — run the graph's escape direction, keep
	# every other input silent, and make the executor re-plan from wherever
	# we end up.
	if sensors.in_hazard and sensors.hazard_escape_dir != 0.0:
		if nav_executor != null:
			nav_executor.notify_hazard()
		_escape(sensors.hazard_escape_dir, delta)
	elif _escape_hop_dir != 0.0:
		# On the way out of the spikes: no other plan may turn it back in.
		if actor.is_grounded():
			_escape_hop_dir = 0.0
		else:
			_escape(_escape_hop_dir, 0.0)
	else:
		_mind_the_edge()

	# A draw nobody chose to loose this tick is cancelled, not fired.
	if charged_armed() and not wants_attack and not bow_release_ok:
		var bow = weapon_holder.current_weapon
		if bow.is_drawing():
			bow.cancel_draw()

	_publish_facing()
	_publish_aim()


## Out of the spikes this way, every other input silent. Sunken spikes have
## walls: pushing against one gets nowhere, so hop over it (only once landed:
## a jump on the way down comes out too low).
func _escape(dir: float, delta: float) -> void:
	move_direction = dir
	_escape_blocked = _escape_blocked + delta if absf(actor.linear_velocity.x) < 30.0 else 0.0
	wants_jump = delta > 0.0 and _escape_blocked > 0.1 and actor.linear_velocity.y < 30.0
	if wants_jump:
		_escape_hop_dir = dir
	wants_drop = false
	wants_attack = false
	wants_throw = false
	bow_release_ok = false


## The last word next to a pit or spikes. A body sliding toward the edge — it
## was shoved, or its plan changed there — brakes; too late for that, it jumps
## for a floor on the far side. The route's own moves over an edge (run-ups,
## steps down) are left alone.
func _mind_the_edge() -> void:
	if not is_nan(_leap_x):
		if not actor.is_grounded():
			move_direction = clampf((_leap_x - actor.global_position.x) / 64.0, -1.0, 1.0)
			wants_drop = false
			return
		_leap_x = NAN
	if wants_jump or wants_drop or not actor.is_grounded():
		return
	var velocity: float = actor.linear_velocity.x - actor.get_ground_speed_x()
	var side := signf(velocity)
	var speed := absf(velocity)
	if speed < EDGE_CALM or (nav_executor != null and nav_executor.is_crossing_edge(side)):
		return
	var edge := _deadly_edge(side)
	if is_nan(edge) or _is_wall_past(edge, side):
		return
	var room := (edge - actor.global_position.x) * side
	var push := minf(speed, COAST_SPEED)
	var stop := (speed - push) * COAST_SECONDS + push * push / (2.0 * EDGE_BRAKE)
	if stop < room - LEDGE_SLACK:
		return
	move_direction = 0.0 if speed > COAST_SPEED else -side
	if stop > room:
		_leap_x = _floor_across(edge, side, speed)
		if not is_nan(_leap_x):
			move_direction = side
			wants_jump = true


## The nearest floor a jump at this speed reaches past the edge: where to come
## down on it, or NAN.
func _floor_across(edge: float, side: float, speed: float) -> float:
	var graph = nav_graph()
	var here = graph.platforms[sensors.current_platform_id]
	var reach := speed * LEAP_SECONDS
	var land := NAN
	for p in graph.platforms:
		if p == here or p.hazardous \
				or p.y_top < here.y_top - LEAP_RISE or p.y_top > here.y_top + LEAP_DROP:
			continue
		var near: float = p.x_min if side > 0.0 else p.x_max
		var gap := (near - edge) * side
		if gap >= 0.0 and gap < reach:
			reach = gap
			land = near + side * minf(LEAP_INSET, p.width() * 0.5)
	return land


## A wall or a step up right behind the edge: the body stops there by itself.
func _is_wall_past(edge: float, side: float) -> bool:
	var graph = nav_graph()
	var x := edge + side * 8.0
	if x < graph.bounds_min_x or x > graph.bounds_max_x:
		return true
	var chest := Vector2(x, graph.platforms[sensors.current_platform_id].y_top - 31.0)
	var cell := Vector2i((chest / graph.tile_size).floor())
	return graph.solid_cells.has(cell) or graph.one_way_cells.has(cell)


func _cache_components() -> void:
	weapon_holder = actor.get_node_or_null("WeaponHolder") as WeaponHolder
	health = actor.get_node_or_null("Components/Health") as Health
	team_member = actor.get_node_or_null("Components/TeamMember") as TeamMember

	if health:
		health.died.connect(_on_actor_died)


func _register_states() -> void:
	machine.register("Idle", IdleState.new())
	machine.register("Patrol", PatrolState.new())
	machine.register("SeekWeapon", SeekWeaponState.new())
	machine.register("ApproachEnemy", ApproachEnemyState.new())
	machine.register("Attack", AttackState.new())
	machine.register("Retreat", RetreatState.new())


func _connect_events() -> void:
	if TeamManager:
		TeamManager.team_changed.connect(_on_team_changed)


# --- shared blackboard helpers (states + this controller) -----------------------

func is_armed() -> bool:
	return weapon_holder != null and weapon_holder.is_holding_weapon()


func is_ranged_armed() -> bool:
	if not is_armed():
		return false
	var weapon = weapon_holder.current_weapon
	return is_instance_valid(weapon) and weapon.is_ranged()


## The fire lane to the enemy has stayed blocked: waiting in place never
## ends, so a ranged AI has to move until it finds one.
func los_blocked() -> bool:
	return sensors.no_los_time >= LOS_BLOCKED_TIME


## Ranged trigger: a clear lane AND the gun's muzzle on target. A charged
## weapon (the Bow) has its own: a clear ARC and the bow on the arc's aim.
func ranged_shot_ready(enemy: Node2D) -> bool:
	if charged_armed():
		return bow_shot_ready(enemy)
	if not sensors.has_los_to_enemy or not is_ranged_armed():
		return false
	var to_enemy: Vector2 = (enemy.global_position - actor.global_position).normalized()
	return weapon_holder.current_weapon.get_fire_direction().dot(to_enemy) > FIRE_DOT_GATE


## Melee trigger: a swing launched now would land — the enemy inside the
## swing's reach, the blade (which turns gradually after the aim) on it, and
## the body facing it (MeleeWeapon.can_hit). Only swings deal damage, so a
## swing at nothing just burns the cooldown.
func melee_swing_ready(enemy: Node2D) -> bool:
	if not is_armed() or is_ranged_armed():
		return false
	return weapon_holder.current_weapon.can_hit(enemy)


## Holding a charged weapon (the Bow): draw by holding wants_attack.
func charged_armed() -> bool:
	if not is_armed():
		return false
	var weapon = weapon_holder.current_weapon
	return is_instance_valid(weapon) and weapon.has_method("set_trigger")


## Launch direction for a shot at `to` (relative) at `speed` under gravity
## `g`: the LOW arc. Vector2.ZERO when the target is out of reach.
static func ballistic_dir(to: Vector2, speed: float, g: float) -> Vector2:
	var x := absf(to.x)
	if x < 1.0 or g <= 0.0:
		return to.normalized()
	var y := -to.y   # up is positive
	var v2 := speed * speed
	var disc := v2 * v2 - g * (g * x * x + 2.0 * y * v2)
	if disc < 0.0:
		return Vector2.ZERO
	var theta := atan2(v2 - sqrt(disc), g * x)
	return Vector2(signf(to.x) * cos(theta), -sin(theta))


func _bow_gravity() -> float:
	var data = weapon_holder.current_weapon._data
	return float(data.projectile_gravity) if data else 0.0


func _bow_speed(ratio: float) -> float:
	var bow = weapon_holder.current_weapon
	return float(bow._data.projectile_speed) * float(bow.speed_share(ratio))


## The draw (0..1) to loose at `enemy`: grows with distance, and is raised
## until the arrow can reach at all. Memoized per physics tick (perf pass:
## AttackState, the fire gate and the aim all ask several times a tick).
func bow_draw_target(enemy: Node2D) -> float:
	if _bow_memo_valid(enemy) and _bow_memo.has("draw"):
		return _bow_memo["draw"]
	var to: Vector2 = enemy.global_position - actor.global_position
	var r := clampf(to.length() / BOW_FULL_DRAW_DIST, BOW_MIN_DRAW, 1.0)
	var g := _bow_gravity()
	while r < 1.0 and ballistic_dir(to, _bow_speed(r), g) == Vector2.ZERO:
		r = minf(r + 0.1, 1.0)
	_bow_memo["draw"] = r
	return r


## Where the bow should point to land an arrow on `enemy` at its draw
## target (a 45° lob toward it when even a full draw can't reach).
func bow_aim(enemy: Node2D) -> Vector2:
	if _bow_memo_valid(enemy) and _bow_memo.has("aim"):
		return _bow_memo["aim"]
	var to: Vector2 = enemy.global_position - actor.global_position
	var dir := ballistic_dir(to, _bow_speed(bow_draw_target(enemy)), _bow_gravity())
	if dir == Vector2.ZERO:
		dir = Vector2(signf(to.x) if to.x != 0.0 else 1.0, -1.0).normalized()
	_bow_memo["aim"] = dir
	return dir


## Bow trigger: the bow on the arc's aim and the arc itself clear of terrain
## all the way to the enemy (a straight lane says nothing about a lob). The
## arc check (up to ~40 raycasts) runs at most once per tick.
func bow_shot_ready(enemy: Node2D) -> bool:
	if not charged_armed() or enemy == null or not is_instance_valid(enemy):
		return false
	var bow = weapon_holder.current_weapon
	var desired := bow_aim(enemy)
	if bow.get_fire_direction().dot(desired) < FIRE_DOT_GATE:
		return false
	if _bow_memo_valid(enemy) and _bow_memo.has("arc"):
		return _bow_memo["arc"]
	var muzzle := bow.get_node_or_null("Visuals/Muzzle") as Node2D
	var from: Vector2 = muzzle.global_position if muzzle else actor.global_position
	var clear := arc_clear(from, desired * _bow_speed(bow_draw_target(enemy)), _bow_gravity(), enemy.global_position)
	_bow_memo["arc"] = clear
	return clear


## The bow memo holds this physics tick's answers for one enemy; a new tick
## or another enemy starts it over.
func _bow_memo_valid(enemy: Node2D) -> bool:
	var frame := Engine.get_physics_frames()
	if frame != _bow_memo_frame or enemy != _bow_memo_enemy:
		_bow_memo.clear()
		_bow_memo_frame = frame
		_bow_memo_enemy = enemy
		return false
	return true


## Sample the trajectory from `from` at `velocity` under gravity `g` and
## ray-check each step against the solid world: true when the arc crosses
## the target's x within ARC_REACH_SLACK of its height (or hits terrain
## right at the target) without touching terrain first. Crossing the x far
## above or below — a hopeless 45° lob at an enemy out of reach — is false.
func arc_clear(from: Vector2, velocity: Vector2, g: float, target: Vector2) -> bool:
	var side := signf(target.x - from.x)
	if side == 0.0:
		return false   # straight up/down: not a bow shot
	var space := actor.get_world_2d().direct_space_state
	# One query object for every step (perf pass: it used to allocate ~40).
	if _arc_ray == null:
		_arc_ray = PhysicsRayQueryParameters2D.new()
		_arc_ray.collision_mask = 1
	_arc_ray.exclude = [actor.get_rid()]
	var p := from
	var v := velocity
	var t := 0.0
	while t < ARC_MAX_TIME:
		var next := p + v * ARC_STEP + Vector2(0.0, 0.5 * g * ARC_STEP * ARC_STEP)
		v.y += g * ARC_STEP
		_arc_ray.from = p
		_arc_ray.to = next
		var hit := space.intersect_ray(_arc_ray)
		if not hit.is_empty():
			return (hit["position"] as Vector2).distance_to(target) < ARC_HIT_SLACK
		if (next.x - target.x) * side >= 0.0:
			# Height where the arc crosses the target's x (linear between samples).
			var f := clampf((target.x - p.x) / (next.x - p.x), 0.0, 1.0) if next.x != p.x else 1.0
			var y_cross := lerpf(p.y, next.y, f)
			return absf(y_cross - target.y) < ARC_REACH_SLACK
		p = next
		t += ARC_STEP
	return false


## Holding a weapon built to be thrown (the Throwing Axe).
func throw_armed() -> bool:
	if not is_armed():
		return false
	var weapon = weapon_holder.current_weapon
	return is_instance_valid(weapon) and weapon.has_method("prefers_throw") and weapon.prefers_throw()


## Throw trigger (new-weapons plan B1): a throw-built weapon, the enemy
## within THROW_RANGE but out of swing reach (up close the swing is the
## better move — the throw leaves us unarmed), a clear lane (the same
## 20 px LOS lane guns fire through), and the body facing it.
func throw_ready(enemy: Node2D) -> bool:
	if not throw_armed() or not sensors.has_los_to_enemy:
		return false
	var d: float = actor.global_position.distance_to(enemy.global_position)
	if d > THROW_RANGE or weapon_holder.current_weapon.can_hit(enemy):
		return false
	var dx: float = enemy.global_position.x - actor.global_position.x
	return absf(dx) < 4.0 or signf(dx) == signf(actor.facing_direction)


## The trigger for whatever we hold: the gun's lane + muzzle gate, or the
## blade's can-hit gate.
func attack_ready(enemy: Node2D) -> bool:
	if is_ranged_armed():
		return ranged_shot_ready(enemy)
	return melee_swing_ready(enemy)


## Crossing rule (Retreat refuges, unarmed Patrol hops): standing at world x
## means getting PAST `threat` — through its weapon — when it stands at our
## level and x lies on its far side.
func is_past_threat(threat: Node2D, x: float) -> bool:
	var me: Vector2 = actor.global_position
	var t: Vector2 = threat.global_position
	if absf(t.y - me.y) > CROSS_LEVEL_BAND:
		return false
	var side := signf(me.x - t.x)
	return side != 0.0 and signf(x - t.x) != side


## Direct-steer guard for the states' own move writes (kiting, the retreat
## fallback, no-route charges): `dir`, unless that step carries the body off
## its platform into nothing (the KillZone) or onto a hazard — then 0, early
## enough that the friction coast still stops short. Nav routes never need
## this: the graph only links safe landings.
func safe_move(dir: float) -> float:
	if dir == 0.0 or not actor.is_grounded():
		return dir
	var side := signf(dir)
	var edge := _deadly_edge(side)
	if is_nan(edge):
		return dir
	var coast: float = maxf(0.0, actor.linear_velocity.x * side) * LEDGE_COAST
	if (edge - actor.global_position.x) * side > LEDGE_SLACK + coast:
		return dir
	return 0.0


## Where the floor under the actor ends on this side, if a step past it ends in
## the KillZone or on spikes; NAN when that side is safe (or the actor isn't
## standing on the graph).
func _deadly_edge(side: float) -> float:
	var graph = nav_graph()
	var here: int = sensors.current_platform_id
	if graph == null or here < 0 or here >= graph.platforms.size():
		return NAN
	var P = graph.platforms[here]
	if not P.contains_x(actor.global_position.x):
		return NAN
	var edge: float = P.x_max if side > 0.0 else P.x_min
	# What the body lands on past the edge: a walkable neighbour or a safe
	# drop is fine; nothing at all is the KillZone. (A step or wall rising
	# past the edge reads as nothing too — harmless, it blocks the body.)
	var beyond: int = graph.platform_below(Vector2(edge + side * 8.0, P.y_top - 4.0))
	if beyond < 0:
		return edge
	# Spikes reach the capsule's side before its center.
	if bool(graph.platforms[beyond].hazardous):
		return edge - side * nav_executor.capsule_radius()
	return NAN


## Armed low-HP retreat trigger, respecting the post-retreat lockout.
func should_retreat(dist: float) -> bool:
	return retreat_lockout <= 0.0 and health_ratio() <= retreat_health_ratio \
			and dist <= retreat_range


func health_ratio() -> float:
	if health == null or health.max_health <= 0.0:
		return 1.0
	return health.current_health / health.max_health


## Effective attack reach with the current weapon (bare attack_range while
## unarmed between picks). Melee reports the swing's real reach — a spear
## fights from ~190 px, a sword from ~100 — so reach, stand-off and the
## Attack hand-over all scale with the weapon.
func attack_reach() -> float:
	var reach := attack_range
	if weapon_holder and weapon_holder.is_holding_weapon() and weapon_holder.current_weapon:
		reach = maxf(reach, weapon_holder.current_weapon.get_attack_range())
	# A throw-built weapon fights from throwing distance (Attack throws it).
	if throw_armed():
		reach = maxf(reach, THROW_RANGE)
	return reach


## Where this AI wants to STAND in a fight: melee edges in at 75% of reach,
## ranged holds 65% of the weapon's effective range (clamped — kiting room).
func combat_standoff() -> float:
	if weapon_holder and weapon_holder.is_holding_weapon() and weapon_holder.current_weapon \
			and weapon_holder.current_weapon.is_ranged():
		return clampf(weapon_holder.current_weapon.get_attack_range() * 0.65, 120.0, 400.0)
	return attack_reach() * 0.75


# --- publishing ------------------------------------------------------------------

## Facing intent: an armed AI with a live enemy always faces it — approach,
## exchange, or retreat with cover-fire (the ranged weapon render flips on
## facing, and melee keeps its eyes on the target through knockback: the old
## velocity fallback flipped facing on every hit). Actor-Movement ranks the
## intent above move input, so backing off or retreating never turns the
## AI's back. Unarmed states leave the intent 0 and movement governs.
func _publish_facing() -> void:
	facing_intent = 0.0
	if not is_armed():
		return
	var enemy: Node2D = sensors.nearest_enemy
	if enemy == null or not sensors.is_valid_target(enemy):
		return
	var dx: float = enemy.global_position.x - actor.global_position.x
	if dx != 0.0:
		facing_intent = signf(dx)
	elif "facing_direction" in actor:
		facing_intent = signf(actor.facing_direction)


func _publish_aim() -> void:
	aim_direction = sensors.aim_direction
	# A bow lobs: aim along the ballistic arc for the draw we'll loose at,
	# rotating the sensors' aim (it carries the deliberate aim error).
	if charged_armed() and sensors.nearest_enemy and is_instance_valid(sensors.nearest_enemy):
		var to_enemy: Vector2 = sensors.nearest_enemy.global_position - actor.global_position
		if to_enemy.length() > 1.0:
			var arc := bow_aim(sensors.nearest_enemy)
			aim_direction = aim_direction.rotated(wrapf(arc.angle() - to_enemy.angle(), -PI, PI))
		return
	# A throw falls under gravity: aim above the enemy by about what the
	# weapon drops on its way there (flight time at the launch speed, less
	# the launch's own upward bias).
	if throw_armed() and sensors.nearest_enemy and is_instance_valid(sensors.nearest_enemy):
		var to: Vector2 = sensors.nearest_enemy.global_position - actor.global_position
		var speed: float = WeaponBase.THROW_SPEED
		var data = weapon_holder.current_weapon._data
		if data:
			speed *= data.throw_speed_mult
		var t: float = to.length() / maxf(speed, 1.0)
		var drop: float = 0.5 * float(ProjectSettings.get_setting("physics/2d/default_gravity", 980.0)) * t * t \
				- WeaponBase.THROW_LIFT * t
		if drop > 0.0 and to.length() > 1.0:
			# Rotate the sensors' aim (it carries the deliberate aim error)
			# by the correction, rather than replacing it.
			var correction: float = (to + Vector2(0.0, -drop)).angle() - to.angle()
			aim_direction = aim_direction.rotated(wrapf(correction, -PI, PI))


# --- events ----------------------------------------------------------------------

## Team swap: NO state is torn down (no flinch). The sensors forget the
## enemy NOW (it may be an ally) and re-acquire after the reaction window;
## _physics_process holds the machine until then, and the executor re-plans
## so a route toward the old enemy is re-considered.
func _on_team_changed(_teams: Dictionary) -> void:
	sensors.invalidate_enemy()
	sensors.force_refresh_after(swap_reaction_time)
	if nav_executor != null:
		nav_executor.replan_soon()


func _on_actor_died() -> void:
	_was_dead = true


# --- baked-graph navigation API (states call these) -------------------------------

## Plan a nav goal at world position `pos`. Returns &"ok" or &"no_route".
## Active-goal throttle: while the executor is already moving toward a
## fresh-enough destination this is a no-op returning &"ok". The goal
## refreshes when the destination moved >96px or the previous goal ended
## (arrived / failed / cancelled) — see NAV_REPLAN_DIST.
func nav_to(pos: Vector2) -> StringName:
	if not nav_enabled or nav_executor == null:
		return &"no_route"
	if not _ensure_nav_graph():
		return &"no_route"
	if nav_executor.status() == &"moving" \
			and pos.distance_to(_nav_plan_pos) <= NAV_REPLAN_DIST:
		return &"ok"
	var rc := nav_executor.plan_to(pos)
	if rc == &"ok":
		_nav_plan_pos = pos
	return rc


func nav_cancel() -> void:
	_nav_plan_pos = Vector2(INF, INF)
	if nav_executor != null:
		nav_executor.cancel()


func nav_arrived() -> bool:
	return nav_executor != null and nav_executor.status() == &"arrived"


func nav_failed() -> bool:
	return nav_executor != null and nav_executor.status() == &"failed"


func has_nav_graph() -> bool:
	return nav_executor != null and nav_executor.has_graph()


## The baked graph (shared per arena), for state-side platform data — Retreat
## refuge scoring, Patrol hop picking, Sensors localization. Null when no
## scene graph is available (probe mode).
func nav_graph() -> RefCounted:
	if nav_executor == null:
		return null
	if not _ensure_nav_graph():
		return null
	return nav_executor.graph()


## Graph for the current scene, baked once and cached on the scene node —
## one graph per arena, shared by every AI in it. A null current_scene (probe
## mode before wiring) just yields no graph rather than crashing.
func _ensure_nav_graph() -> bool:
	if get_tree() == null or get_tree().current_scene == null:
		return false
	var scene: Node = get_tree().current_scene
	if scene != _nav_scene or not nav_executor.has_graph():
		_nav_scene = scene
		nav_executor.set_graph(NavBakerScript.get_cached(scene))
	return nav_executor.has_graph()
