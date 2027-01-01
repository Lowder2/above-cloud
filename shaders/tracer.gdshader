shader_type spatial;
// A glowing round: hot core bright enough to bloom, inside a halo that works without bloom.
render_mode unshaded, blend_premul_alpha, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled, skip_vertex_transform;

#include "res://shaders/clouds.gdshaderinc"

uniform float half_length = 11.0;
uniform float core_radius = 0.34;
uniform float ahead = 0.0; // Metres from its position to its middle.
uniform vec3 core_color = vec3(9.0, 5.8, 2.2);
uniform vec3 halo_color = vec3(2.2, 0.78, 0.12);

const float HALO = 6.5; // Halo radius in core radii.

varying flat vec3 size; // Core radius, projected half length, visibility.
varying vec2 at;

void vertex() {
	vec3 eye = CAMERA_POSITION_WORLD;
	vec3 center = MODEL_MATRIX[3].xyz;
	vec3 axis = -normalize(MODEL_MATRIX[2].xyz);
	center += axis * ahead;
	vec3 view = center - eye;
	float range = max(length(view), 0.1);
	view /= range;
	vec3 across = cross(axis, view);
	across = length(across) < 0.001 ? INV_VIEW_MATRIX[0].xyz : normalize(across);
	vec3 along = cross(view, across);
	along *= dot(axis, along) < 0.0 ? -1.0 : 1.0;
	// Never thinner than a couple of pixels, or distant rounds flicker.
	float core = max(core_radius, range * 0.0011);
	// Seen end-on the round shortens to a glowing dot.
	size = vec3(core, half_length * dot(axis, along), cloud_veil(eye, center));
	at = VERTEX.xy * vec2(core * HALO, size.y + core * HALO);
	VERTEX = (VIEW_MATRIX * vec4(center + across * at.x + along * at.y, 1.0)).xyz;
}

void fragment() {
	float past_end = max(abs(at.y) - size.y, 0.0);
	float d = length(vec2(at.x, past_end)) / size.x;
	float head = mix(1.0, smoothstep(-1.0, 0.6, at.y / max(size.y, 0.01)), smoothstep(1.0, 4.0, size.y / size.x)); // Fades towards the tail.
	float core = 1.0 - smoothstep(0.55, 1.15, d);
	float halo = pow(max(1.0 - d / HALO, 0.0), 2.6);
	float shown = mix(0.12, 1.0, head) * size.z;
	ALBEDO = (core_color * core + halo_color * halo) * shown;
	// Covering part of the background keeps the color against a bright sky.
	ALPHA = max(core, halo * 0.75) * shown;
}
