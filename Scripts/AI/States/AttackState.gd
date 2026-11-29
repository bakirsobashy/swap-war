extends "res://Scripts/AI/State.gd"

## The exchange state. Core fix (audit bug: attack-once freeze): while the
## attack would land, wants_attack is HELD true every tick — the weapons
## self-throttle their own cooldowns, so a held intent IS the correct pacing.
## Both triggers gate on the weapon actually pointing at the enemy (it turns
## gradually after the aim): ranged on LOS + the gun's muzzle — firing on the
## aim intent alone sent the first shots after a target switch behind the AI
## — melee on the swing landing (MeleeWeapon.can_hit: reach, blade, facing).
## A ranged AI whose lane stays blocked hands back to ApproachEnemy to find
## one instead of waiting behind cover forever. Melee keeps contact spacing
## and steps in when the swing wouldn't land from where it stands; ranged
## kites back while firing when the enemy closes inside half the stand-off —
## never off a ledge or into a hazard (safe_move).

const MIN_TIME := 0.25           # hysteresis before chasing again (range flip-flop)
const KITE_RATIO := 0.5          # inside this fraction of the stand-off: back off
const MELEE_CROWD_RATIO := 0.3   # inside this fraction of reach: stop body-pushing
const CLOSE_IN_DEADZONE := 8.0   # enemy (nearly) straight above/below: stepping won't help


var _state_timer := 0.0


func get_name() -> String:
	return "Attack"


func enter() -> void:
	# Attack owns direct control — drop any running nav goal first.
	owner.nav_cancel()
	owner.move_direction = 0.0
	owner.wants_jump = false
	owner.wants_drop = false
	owner.wants_attack = false
	_state_timer = MIN_TIME


func physics_update(delta: float) -> String:
	_state_timer -= delta

	# Recover a weapon before continuing to fight (it may have broken mid-swing).
	var unarmed_transition := _transition_if_unarmed()
	if unarmed_transition:
		return unarmed_transition

	var enemy: Node2D = owner.sensors.nearest_enemy
	if not enemy or not owner.sensors.is_valid_target(enemy):
		return "Idle"

	var dist: float = owner.actor.global_position.distance_to(enemy.global_position)

	# Low health and enemy close: disengage.
	if owner.should_retreat(dist):
		return "Retreat"

	# Out of reach again: resume the chase (after the hysteresis window, so
	# the two states don't flip-flop on the range boundary every tick).
	if dist > owner.attack_reach():
		if _state_timer <= 0.0:
			return "ApproachEnemy"
		return ""

	# In range but no lane (terrain between us): the rifle's 720px reach made
	# this the common case — go find a shot.
	if owner.is_ranged_armed() and owner.los_blocked():
		return "ApproachEnemy"

	if not owner.ai_attack_enabled:
		return ""

	if owner.is_ranged_armed():
		_ranged_exchange(enemy, dist)
	else:
		_melee_exchange(enemy, dist)
	return ""


## Ranged duel: fire only with a clear lane and the gun on target; kite back
## when the enemy crowds inside half the stand-off distance.
func _ranged_exchange(enemy: Node2D, dist: float) -> void:
	if owner.charged_armed():
		_bow_exchange(enemy)
	elif owner.ranged_shot_ready(enemy):
		owner.wants_attack = true
	if dist < owner.combat_standoff() * KITE_RATIO:
		_kite_away(enemy)


## Bow (plan B2): start drawing when the arc is clear and the bow is on it,
## keep holding until the draw reaches the target for this distance, then
## let go on a tick the shot is still good (bow_release_ok marks it as a
## real release; any other let-go cancels the draw).
func _bow_exchange(enemy: Node2D) -> void:
	var bow = owner.weapon_holder.current_weapon
	if bow.is_drawing():
		if bow.get_draw_ratio() >= owner.bow_draw_target(enemy) and owner.bow_shot_ready(enemy):
			owner.bow_release_ok = true
		else:
			owner.wants_attack = true
	elif owner.bow_shot_ready(enemy):
		owner.wants_attack = true


## Melee exchange: swing every tick the swing would land (the weapon paces
## itself) and keep a hair of spacing so we don't body-push through the
## target. Attack is entered at the very edge of reach, where the swing can
## still miss (aim scatter, the blade's shape): step in toward the stand-off
## until it lands — standing there would never swing.
func _melee_exchange(enemy: Node2D, dist: float) -> void:
	# A throw-built weapon (the Throwing Axe) is thrown from range; it only
	# swings once the enemy is inside the swing (throw_ready says no there).
	if owner.throw_ready(enemy):
		owner.wants_throw = true
		return
	var can_swing: bool = owner.melee_swing_ready(enemy)
	if can_swing:
		owner.wants_attack = true
	if dist < owner.attack_reach() * MELEE_CROWD_RATIO:
		_kite_away(enemy)
	elif not can_swing and dist > owner.combat_standoff():
		var dx: float = enemy.global_position.x - owner.actor.global_position.x
		if absf(dx) > CLOSE_IN_DEADZONE:
			owner.move_direction = owner.safe_move(signf(dx))


func _kite_away(enemy: Node2D) -> void:
	var away: float = signf(owner.actor.global_position.x - enemy.global_position.x)
	if away == 0.0:
		away = -signf(owner.actor.facing_direction)
	owner.move_direction = owner.safe_move(away)


## Unarmed mid-exchange (weapon broke): the hub rules apply — a known weapon
## wins, a close enemy means evade, otherwise back to the hub for Patrol.
## This is also the broken-weapon fix (audit bug #4): is_armed() flips false
## the tick after _break_weapon() and we go re-arm instead of shadowboxing.
func _transition_if_unarmed() -> String:
	if owner.is_armed():
		return ""
	if owner.sensors.best_weapon != null:
		return "SeekWeapon"
	var enemy: Node2D = owner.sensors.nearest_enemy
	if enemy and owner.sensors.is_valid_target(enemy) \
			and owner.actor.global_position.distance_to(enemy.global_position) <= owner.retreat_range:
		return "Retreat"
	return "Idle"
