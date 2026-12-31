shader_type spatial;
// One billboard per explosion. INSTANCE_CUSTOM is start time, size, kind and seed.
// Kind 0 is a fireball that turns to smoke. Kind 1 is a flare flash.
render_mode unshaded, depth_draw_never, cull_disabled, shadows_disabled;

#include "res://shaders/battle_motion.gdshaderinc"
#include "res://shaders/clouds.gdshaderinc"

const float LIFE = 2.4;

varying flat vec3 state; // Progress, kind, seed.
varying flat float veil;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = smoothstep(0.0, 1.0, fract(p));
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0)), f.x), f.y);
}

void vertex() {
	float age = battle_time - INSTANCE_CUSTOM.x;
	float progress = age / (INSTANCE_CUSTOM.z > 0.5 ? 1.1 : LIFE);
	state = vec3(progress, INSTANCE_CUSTOM.zw);
	float radius = INSTANCE_CUSTOM.z > 0.5 ? INSTANCE_CUSTOM.y * (1.0 - progress)
			: INSTANCE_CUSTOM.y * mix(9.0, 27.0, 1.0 - exp(-5.0 * progress));
	vec3 center = MODEL_MATRIX[3].xyz + vec3(0.0, progress * 5.0, 0.0);
	vec4 view = VIEW_MATRIX * vec4(center, 1.0);
	view.xy += VERTEX.xy * radius;
	VERTEX = view.xyz;
	bool visible = INSTANCE_CUSTOM.y > 0.0 && progress >= 0.0 && progress < 1.0;
	veil = visible ? cloud_veil(CAMERA_POSITION_WORLD, center) : 0.0;
	POSITION = visible ? PROJECTION_MATRIX * view : vec4(2.0, 2.0, 2.0, 1.0);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float radial = length(p);
	if (state.y > 0.5) {
		ALBEDO = vec3(5.0, 3.6, 1.8);
		ALPHA = pow(max(0.0, 1.0 - radial), 2.0) * veil;
	} else {
		float billow = noise(p * 2.6 + state.z * 40.0) * 0.6 + noise(p * 6.0 - state.z * 23.0) * 0.4;
		float body = 1.0 - smoothstep(0.35, 1.0, radial + (billow - 0.5) * 0.7);
		float heat = (1.0 - smoothstep(0.0, 0.32, state.x)) * (0.5 + billow);
		ALBEDO = mix(vec3(0.10, 0.095, 0.09), mix(vec3(1.4, 0.25, 0.03), vec3(4.5, 2.8, 1.1), heat), clamp(heat * 1.3, 0.0, 1.0));
		ALPHA = body * mix(0.62, 0.95, heat) * (1.0 - smoothstep(0.35, 1.0, state.x)) * veil;
	}
}
