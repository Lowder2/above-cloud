shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;

#include "res://shaders/clouds.gdshaderinc"

uniform vec3 gate_color : source_color = vec3(0.20, 0.85, 1.0);
uniform vec3 passed_color : source_color = vec3(0.35, 1.0, 0.55);
uniform float pulse_speed = 2.5;
uniform float passed = 0.0;

varying float veil;

void vertex() {
	veil = cloud_veil(CAMERA_POSITION_WORLD, (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz);
}

void fragment() {
	float band = 0.55 + 0.45 * sin(UV.x * 46.0 - TIME * pulse_speed);
	float edge = smoothstep(0.5, 0.0, abs(UV.y - 0.5) * 2.0);
	vec3 col = mix(gate_color, passed_color, passed);
	ALBEDO = col * (0.35 + band * 1.4);
	ALPHA = col.r > 0.0 ? (0.55 + band * 0.35) * veil : 0.0;
}
