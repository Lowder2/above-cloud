shader_type spatial;
// The flame of a large gun. A quad turned to the camera around the barrel, which points along
// the local -Z. The flame stands in front of the origin and grows with the scale of the node.
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled, skip_vertex_transform;

#include "res://shaders/clouds.gdshaderinc"

uniform float reach = 4.0; // Metres from the muzzle to the tip.
uniform float radius = 0.6;
uniform vec3 core_color = vec3(4.2, 2.9, 1.3);
uniform vec3 flame_color = vec3(2.0, 0.72, 0.14);
uniform float near_fade = 12.0; // Closer to the eye than this it thins out, or it would blind the cockpit.

varying flat vec3 size; // Radius, projected reach, visibility.
varying vec2 at;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 cell = floor(p);
	vec2 f = smoothstep(0.0, 1.0, fract(p));
	return mix(mix(hash(cell), hash(cell + vec2(1.0, 0.0)), f.x), mix(hash(cell + vec2(0.0, 1.0)), hash(cell + vec2(1.0, 1.0)), f.x), f.y);
}

void vertex() {
	vec3 eye = CAMERA_POSITION_WORLD;
	vec3 muzzle = MODEL_MATRIX[3].xyz;
	float grown = length(MODEL_MATRIX[2].xyz);
	vec3 axis = -MODEL_MATRIX[2].xyz / grown;
	vec3 view = muzzle + axis * reach * grown * 0.5 - eye;
	float range = max(length(view), 0.1);
	view /= range;
	vec3 across = cross(axis, view);
	across = length(across) < 0.001 ? INV_VIEW_MATRIX[0].xyz : normalize(across);
	vec3 along = cross(view, across);
	along *= dot(axis, along) < 0.0 ? -1.0 : 1.0;
	float wide = radius * length(MODEL_MATRIX[0].xyz);
	size = vec3(wide, reach * grown * dot(axis, along), cloud_veil(eye, muzzle) * mix(0.16, 1.0, smoothstep(near_fade * 0.35, near_fade, range)));
	at = vec2(VERTEX.x * wide * 1.5, mix(-wide * 1.5, size.y + wide * 1.5, VERTEX.y * 0.5 + 0.5));
	VERTEX = (VIEW_MATRIX * vec4(muzzle + across * at.x + along * at.y, 1.0)).xyz;
}

void fragment() {
	float side_on = smoothstep(0.5, 3.0, size.y / size.x); // Seen from ahead or behind it is a round glow.
	float t = clamp(at.y / max(size.y, 0.01), 0.0, 1.0);
	float past = max(max(-at.y, at.y - size.y), 0.0);
	float width = mix(1.0, mix(0.45, 1.0, smoothstep(0.0, 0.3, t)) * (1.0 - 0.65 * t), side_on);
	float d = length(vec2(at.x, past)) / (size.x * width);
	// A new shape many times a second.
	float beat = floor(TIME * 48.0);
	d += (noise(vec2(at.x * 4.0, at.y * 2.2) / size.x * 0.5 + beat * 17.3) - 0.45) * 0.75;
	float core = 1.0 - smoothstep(0.0, 0.5, d);
	float flame = pow(clamp(1.0 - d, 0.0, 1.0), 1.6);
	float fade = mix(0.7, 1.0 - smoothstep(0.25, 1.0, t), side_on);
	ALBEDO = (core_color * core * fade + flame_color * flame) * mix(fade, 1.0, 0.25);
	ALPHA = size.z;
}
