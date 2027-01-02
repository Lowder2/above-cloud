shader_type spatial;
// Fixed-size team marker over a distant jet, matching the HUD's colors and shapes.
render_mode unshaded, depth_test_disabled, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

#include "res://shaders/battle_motion.gdshaderinc"

uniform float marker_range = 6500.0;
uniform bool shown = true;

varying flat float enemy;
varying flat float strength;

void vertex() {
	float age = battle_time - INSTANCE_CUSTOM.w;
	vec3 center = MODEL_MATRIX[3].xyz + battle_travel(INSTANCE_CUSTOM.xyz, age, COLOR.w);
	float range = distance(center, CAMERA_POSITION_WORLD);
	enemy = COLOR.w;
	strength = 0.9 - 0.55 * smoothstep(1500.0, marker_range, range);
	vec4 clip = PROJECTION_MATRIX * VIEW_MATRIX * vec4(center, 1.0);
	float pixels = mix(9.0, 4.5, clamp(range / marker_range, 0.0, 1.0)) * VIEWPORT_SIZE.y / 1080.0;
	clip.xy += VERTEX.xy * 4.0 * pixels / VIEWPORT_SIZE * clip.w;
	bool hidden = !shown || COLOR.w > 1.5 || range > marker_range || length(MODEL_MATRIX[0].xyz) < 0.5;
	POSITION = hidden ? vec4(2.0, 2.0, 2.0, 1.0) : clip;
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float box = step(0.74, max(abs(p.x), abs(p.y)));
	float chevron = step(abs(p.y + 0.5 - abs(p.x)), 0.24);
	ALBEDO = enemy > 0.5 ? vec3(0.10, 0.72, 0.17) : vec3(0.13, 0.74, 1.0);
	ALPHA = strength * (enemy > 0.5 ? box : chevron);
}
