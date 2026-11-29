extends Node2D

## Team-swap screen-edge glow (team-swap VFX), the PLAYER's swap only: a band
## along the edges of the camera's view in the player's NEW team colour that
## flares and fades, so "you are blue now" registers without looking for your
## arrow. World-space (under Effects, tracking the camera every frame) so it
## draws under the HUD and the floating numbers, and Play Again's Effects
## sweep clears it. Drawn by one ColorRect + inline shader: no textures.

const SHADER_CODE := """
shader_type canvas_item;
uniform vec4 tint : source_color = vec4(1.0);
uniform float intensity = 1.0;
uniform vec2 rect_size = vec2(1152.0, 648.0);
uniform float band = 120.0;   // world units, same space as rect_size

void fragment() {
	vec2 px = UV * rect_size;
	vec2 far = rect_size - px;
	float edge = min(min(px.x, far.x), min(px.y, far.y));
	float a = 1.0 - smoothstep(0.0, band, edge);
	COLOR = vec4(tint.rgb, tint.a * a * a * intensity);
}
"""

## Band width in SCREEN px (divided by zoom, like the camera shake).
const BAND_SCREEN_PX := 90.0
## Peak alpha at the very edge.
const PEAK_ALPHA := 0.55

static var _shader: Shader = null

var intensity: float = 1.0:
	set(value):
		intensity = value
		if _material:
			_material.set_shader_parameter("intensity", value)

var _rect: ColorRect = null
var _material: ShaderMaterial = null

static func spawn(effects: Node, tint: Color, hold: float, fade: float) -> Node2D:
	var v = load("res://Scripts/FX/SwapVignette.gd").new()
	v.setup(tint)
	effects.add_child(v)
	v._follow_camera()
	var t: Tween = v.create_tween()
	t.tween_interval(hold)
	t.tween_property(v, "intensity", 0.0, fade).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	t.tween_callback(v.queue_free)
	return v

func setup(tint: Color) -> void:
	name = "SwapVignette"
	z_index = 90   # over the world, under the damage numbers / chips (100)
	if _shader == null:
		_shader = Shader.new()
		_shader.code = SHADER_CODE
	_material = ShaderMaterial.new()
	_material.shader = _shader
	var c := tint
	c.a = PEAK_ALPHA
	_material.set_shader_parameter("tint", c)
	_material.set_shader_parameter("intensity", intensity)
	_rect = ColorRect.new()
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rect.material = _material
	add_child(_rect)

func get_tint() -> Color:
	return _material.get_shader_parameter("tint") if _material else Color.TRANSPARENT

func _process(_delta: float) -> void:
	_follow_camera()

## Cover exactly the camera's visible rect (shake offset included).
func _follow_camera() -> void:
	if not is_inside_tree() or _rect == null:
		return
	var cam := get_viewport().get_camera_2d()
	if cam == null:
		return
	var zoom := maxf(cam.zoom.x, 0.01)
	var size: Vector2 = cam.get_viewport_rect().size / cam.zoom
	global_position = cam.get_screen_center_position()
	_rect.position = -size * 0.5
	_rect.size = size
	_material.set_shader_parameter("rect_size", size)
	_material.set_shader_parameter("band", BAND_SCREEN_PX / zoom)
