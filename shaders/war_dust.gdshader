shader_type spatial;
// Dust behind ground vehicles, powder on snow, and the fountains where heavy shells land. Each instance is one puff and never changes after
// it was raised. COLOR is its tint, and INSTANCE_CUSTOM when it was raised, its size, a seed
// and how fast it rises: 0 for dust, more for earth and water, less than 0 for lasting smoke,
// and between -1 and 0 for flak.
render_mode unshaded, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled; // The haze would paint distant smoke blue.

#include "res://shaders/battle_motion.gdshaderinc"
#include "res://shaders/clouds.gdshaderinc"

const float LIFE = 10.0; // Matches DUST_LIFE in front.gd.
const vec3 WIND = vec3(1.3, 0.55, 0.5);

varying flat float seed;
varying flat float density;
varying flat float thick; // 1 for smoke.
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
	float rise = INSTANCE_CUSTOM.w;
	bool smokes = rise < 0.0;
	bool flak = smokes && rise > -1.0;
	float life = rise > 0.0 ? LIFE * 0.6 : flak ? LIFE * 0.9 : smokes ? LIFE * 2.2 : LIFE;
	float drag = smokes ? 0.16 : 1.6;
	float age = battle_time - INSTANCE_CUSTOM.x;
	float progress = age / life;
	bool visible = INSTANCE_CUSTOM.y > 0.0 && progress >= 0.0 && progress < 1.0;
	seed = INSTANCE_CUSTOM.z * 30.0;
	float radius = INSTANCE_CUSTOM.y * (flak ? 0.55 + 0.45 * (1.0 - exp(-9.0 * progress)) : mix(0.3, 1.0, sqrt(clamp(progress, 0.0, 1.0))));
	vec3 center = MODEL_MATRIX[3].xyz + WIND * age + vec3(0.0, radius * 0.35 + abs(rise) * (1.0 - exp(-drag * age)) / drag, 0.0);
	vec4 view = VIEW_MATRIX * vec4(center, 1.0);
	float gap = length(view.xyz);
	view.xy += VERTEX.xy * radius;
	VERTEX = view.xyz;
	vec4 clip = PROJECTION_MATRIX * view;
	// Count as closer than it is, so that the ground does not cut the puff off in a line.
	vec4 front = PROJECTION_MATRIX * vec4(view.xyz * (1.0 - min(radius / max(gap, 1.0), 0.5)), 1.0);
	clip.z = front.z / front.w * clip.w;
	density = visible ? (flak ? 1.0 : smoothstep(0.0, 0.06, progress)) * (smokes ? 1.0 - smoothstep(0.3, 1.0, progress) : pow(1.0 - progress, 1.4)) * smoothstep(8.0, 45.0, gap)
			* cloud_veil(CAMERA_POSITION_WORLD, center) : 0.0;
	thick = smokes ? 1.0 : 0.0;
	light = air_sun * 0.6 + air_sky * 0.4;
	POSITION = visible ? clip : vec4(2.0, 2.0, 2.0, 1.0);
}

void fragment() {
	vec2 uv = UV * 2.0 - 1.0;
	float noise = billow(uv * 2.4 + seed) * 0.65 + billow(uv * 6.0 + seed) * 0.35;
	// Smoke is lit from above and billows more.
	float shade = mix(0.75 + 0.5 * noise, 0.35 + 1.1 * noise - 0.35 * uv.y, thick);
	ALBEDO = COLOR.rgb * light * shade;
	ALPHA = (1.0 - smoothstep(mix(0.25, 0.5, thick), 1.0, length(uv) + (1.0 - noise) * 0.45)) * mix(0.85, 0.97, thick) * density;
}
