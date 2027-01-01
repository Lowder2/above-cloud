shader_type spatial;
// Clods of earth or spray: soft, ragged puffs that take the light of the day.
render_mode blend_mix, cull_disabled, depth_draw_never, shadows_disabled, specular_disabled;

#include "res://shaders/clouds.gdshaderinc"

uniform vec3 tint = vec3(0.3, 0.235, 0.165);

varying flat float veil;
varying flat float seed;

void vertex() {
	veil = cloud_veil(CAMERA_POSITION_WORLD, MODEL_MATRIX[3].xyz);
	seed = fract(float(INSTANCE_ID) * 0.618) * 30.0;
	VERTEX.xy *= length(MODEL_MATRIX[0].xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	NORMAL = (inverse(MODELVIEW_MATRIX) * (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0))).xyz; // Lit like flat ground.
}

float grain(vec2 p) {
	return fract(sin(dot(p, vec2(41.3, 289.1))) * 43758.5);
}

float billow(vec2 p) {
	vec2 i = floor(p);
	vec2 f = smoothstep(vec2(0.0), vec2(1.0), fract(p));
	return mix(mix(grain(i), grain(i + vec2(1, 0)), f.x), mix(grain(i + vec2(0, 1)), grain(i + vec2(1)), f.x), f.y);
}

void fragment() {
	vec2 uv = UV * 2.0 - 1.0;
	float noise = billow(uv * 3.0 + seed) * 0.6 + billow(uv * 8.0 + seed) * 0.4;
	float edge = length(uv) + (1.0 - noise) * 0.55;
	ALBEDO = tint * (0.6 + 0.8 * noise);
	ROUGHNESS = 1.0;
	ALPHA = (1.0 - smoothstep(0.45, 1.0, edge)) * COLOR.a * veil;
}
