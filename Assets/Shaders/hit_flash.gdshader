shader_type canvas_item;

// Hit flash (hit-and-kill-feel plan §3): mixes the sprite toward flash_color
// by `flash` (0 = untouched, 1 = flat colour), keeping the texture's alpha
// times modulate alpha, so the invulnerability flicker still reads through it.
// Driven per actor by Actor_Body.gd on a per-instance ShaderMaterial.

uniform float flash : hint_range(0.0, 1.0) = 0.0;
uniform vec4 flash_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);

void fragment() {
	// COLOR arrives as texture * vertex colour (modulate included).
	COLOR.rgb = mix(COLOR.rgb, flash_color.rgb, flash);
}
