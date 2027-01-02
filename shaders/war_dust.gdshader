shader_type spatial;
// Dust behind ground vehicles, or powder on snow. Each instance is one puff and never changes after
// it was raised. COLOR is its tint, and INSTANCE_CUSTOM when it was raised, its size and a seed.
render_mode unshaded, depth_draw_never, cull_disabled, shadows_disabled;

#include "res://shaders/battle_motion.gdshaderinc"
#include "res://shaders/clouds.gdshaderinc"

const float LIFE = 10.0; // Matches DUST_LIFE in front.gd.
const vec3 WIND = vec3(1.3, 0.55, 0.5);

varying flat float seed;
varying flat float density;
varying flat vec3 light;

float grain(vec2 p) {
	return fract(sin(dot(p, vec2(41.3, 289.1))) * 43758.5);
}

float billow(vec2 p) {
	vec2 i = floor(p);
	vec2 f = smoothstep(vec2(0.0), vec2(1.0), fract(p));
	return mix(mix(grain(i), grain(i + vec2(1, 0)), f.x), mix(grain(i + vec2(0, 1)), grain(i + vec2(1)), f.x), f.y);
}

void vertex() {
	float progress = (battle_time - INSTANCE_CUSTOM.x) / LIFE;
	bool visible = INSTANCE_CUSTOM.y > 0.0 && progress >= 0.0 && progress < 1.0;
	seed = INSTANCE_CUSTOM.z * 30.0;
	float radius = INSTANCE_CUSTOM.y * mix(0.3, 1.0, sqrt(clamp(progress, 0.0, 1.0)));
	vec3 center = MODEL_MATRIX[3].xyz + WIND * progress * LIFE + vec3(0.0, radius * 0.35, 0.0);
	vec4 view = VIEW_MATRIX * vec4(center, 1.0);
	float gap = length(view.xyz);
	view.xy += VERTEX.xy * radius;
	VERTEX = view.xyz;
	vec4 clip = PROJECTION_MATRIX * view;
	// Count as closer than it is, so that the ground does not cut the puff off in a line.
	vec4 front = PROJECTION_MATRIX * vec4(view.xyz * (1.0 - min(radius / max(gap, 1.0), 0.5)), 1.0);
	clip.z = front.z / front.w * clip.w;
	density = visible ? smoothstep(0.0, 0.06, progress) * pow(1.0 - progress, 1.4) * smoothstep(8.0, 45.0, gap)
			* cloud_veil(CAMERA_POSITION_WORLD, center) : 0.0;
	light = air_sun * 0.6 + air_sky * 0.4;
	POSITION = visible ? clip : vec4(2.0, 2.0, 2.0, 1.0);
}

void fragment() {
	vec2 uv = UV * 2.0 - 1.0;
	float noise = billow(uv * 2.4 + seed) * 0.65 + billow(uv * 6.0 + seed) * 0.35;
	ALBEDO = COLOR.rgb * light * (0.75 + 0.5 * noise);
	ALPHA = (1.0 - smoothstep(0.25, 1.0, length(uv) + (1.0 - noise) * 0.45)) * 0.85 * density;
}
