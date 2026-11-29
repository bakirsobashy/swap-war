extends Node2D

## The actor's laggy visual body: velocity lag + lean, plus the hit reaction
## (hit-and-kill-feel plan §3, phase 2):
##   - flash(): a real white flash through hit_flash.gdshader (a per-actor
##     ShaderMaterial), full white for a beat, then fading out. Modulate is
##     left to the invulnerability flicker and the team-change flash.
##   - punch(): the body kicks along the blow and squashes, then springs back.
## Both apply on the call (a hit lands inside a physics tick, and a hit-stop
## starts right after it, so the impact pose must already be on screen) and
## run on scaled time, so the hit-stop holds the pose.

const FLASH_SHADER := preload("res://Assets/Shaders/hit_flash.gdshader")

## Full-white hold, then the fade back to the texture (scaled seconds).
const FLASH_HOLD_SECONDS := 0.03
const FLASH_FADE_SECONDS := 0.08
## Peak kick along the blow (px at strength 1) and the squash it springs
## back from over PUNCH_SECONDS.
const KICK_PX := 8.0
const SQUASH := Vector2(1.2, 0.85)
const PUNCH_SECONDS := 0.15
## Strength is clamped here: crits push past 1, never into a pancake.
const MAX_PUNCH_STRENGTH := 1.6

@export var position_lag: float = 10.0
@export var max_visual_offset: float = 12.0
@export var rotation_lag: float = 8.0
@export var max_lean_degrees: float = 20.0
@export var lean_responsiveness: float = 0.08

@onready var _parent: RigidBody2D = get_parent() as RigidBody2D
@onready var _sprite: Sprite2D = get_node_or_null("Sprite2D") as Sprite2D

## Velocity lag alone; the punch kick is added on top of it.
var _lag_offset: Vector2 = Vector2.ZERO
var _flash_material: ShaderMaterial = null
var _flash_left: float = 0.0
var _punch_left: float = 0.0
var _kick: Vector2 = Vector2.ZERO
var _squash: Vector2 = Vector2.ONE

func _ready() -> void:
	_lag_offset = position
	if _sprite:
		_flash_material = ShaderMaterial.new()
		_flash_material.shader = FLASH_SHADER
		_sprite.material = _flash_material

func _physics_process(delta: float) -> void:
	_update_position_lag(delta)
	_update_rotation_lag(delta)
	_flash_left = maxf(_flash_left - delta, 0.0)
	_punch_left = maxf(_punch_left - delta, 0.0)
	_apply_reaction()

## White flash: full white for FLASH_HOLD_SECONDS, then fades out.
func flash() -> void:
	_flash_left = FLASH_HOLD_SECONDS + FLASH_FADE_SECONDS
	_apply_reaction()

## Kick along `dir` (any length; zero = squash only) and squash, scaled by
## `strength` (1 = a normal hit, crits pass more).
func punch(dir: Vector2, strength: float = 1.0) -> void:
	var s := clampf(strength, 0.0, MAX_PUNCH_STRENGTH)
	_kick = dir.normalized() * KICK_PX * s
	_squash = Vector2.ONE.lerp(SQUASH, s)
	_punch_left = PUNCH_SECONDS
	_apply_reaction()

## Drop any reaction in flight (respawn: the actor was frozen mid-reaction
## while dead, and must come back clean).
func clear_reaction() -> void:
	_flash_left = 0.0
	_punch_left = 0.0
	_apply_reaction()

## 0 = untouched, 1 = flat white (for probes).
func get_flash_amount() -> float:
	if _flash_material == null:
		return 0.0
	return float(_flash_material.get_shader_parameter("flash"))

func is_reacting() -> bool:
	return _flash_left > 0.0 or _punch_left > 0.0

func _apply_reaction() -> void:
	if _flash_material:
		var amount := 1.0 if _flash_left > FLASH_FADE_SECONDS else _flash_left / FLASH_FADE_SECONDS
		_flash_material.set_shader_parameter("flash", amount)
	# Ease-out return: quick at first, settling into the rest pose.
	var t := _punch_left / PUNCH_SECONDS
	var k := t * t
	position = _lag_offset + _kick * k
	scale = Vector2.ONE.lerp(_squash, k)

func _update_position_lag(delta: float) -> void:
	var parent_velocity := _parent.linear_velocity
	var target_offset := -parent_velocity * 0.03
	target_offset.x = clamp(target_offset.x, -max_visual_offset, max_visual_offset)
	target_offset.y = clamp(target_offset.y, -max_visual_offset * 0.5, max_visual_offset * 0.5)

	_lag_offset = _lag_offset.lerp(target_offset, position_lag * delta)


func _update_rotation_lag(delta: float) -> void:
	var parent_velocity_x := _parent.linear_velocity.x
	var target_lean := -parent_velocity_x * lean_responsiveness
	target_lean = clamp(target_lean, -max_lean_degrees, max_lean_degrees)

	var target_rotation := deg_to_rad(target_lean)
	rotation = lerp_angle(rotation, target_rotation, rotation_lag * delta)
