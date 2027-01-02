shader_type spatial;
// Shells of ground and naval guns, as glowing streaks. Each instance is one shot and never changes
// after it was fired. COLOR holds its tint and time of flight, and INSTANCE_CUSTOM its velocity and
// when it left. The scale of the instance is 1 plus how fast it falls, which is 0 for direct fire.
// Those of artillery fly in a high arc with a long trail.
render_mode unshaded, depth_draw_never, cull_disabled, shadows_disabled, blend_mix, fog_disabled;

#include "res://shaders/battle_motion.gdshaderinc"
#include "res://shaders/clouds.gdshaderinc"

const float TRAIL = 0.055; // Seconds of flight that the streak covers.
const float ARC_TRAIL = 1.6;

varying float fade;
varying float across;
varying flat float glow; // 1 for an arc. Its color has to show against a bright sky.

void vertex() {
	float age = battle_time - INSTANCE_CUSTOM.w;
	vec3 motion = INSTANCE_CUSTOM.xyz;
	float fall = length(MODEL_MATRIX[0].xyz) - 1.0;
	bool arcs = fall > 0.01;
	float time = COLOR.a;
	float trail = arcs ? ARC_TRAIL : TRAIL;
	// The trail of an arc burns out after the shell has landed.
	bool flying = age >= 0.0 && age < time + (arcs ? trail : 0.0) && length(motion) > 1.0;
	float at = clamp(age - trail * VERTEX.z, 0.0, time);
	vec3 center = MODEL_MATRIX[3].xyz + motion * at + vec3(0.0, arcs ? 0.5 * fall * at * (time - at) : 0.0, 0.0);
	vec3 forward = normalize(motion + vec3(0.0, arcs ? fall * (0.5 * time - at) : 0.0, 0.0));
	vec3 eye = CAMERA_POSITION_WORLD - center;
	vec3 side = normalize(cross(forward, eye) + vec3(0.0001));
	float width = arcs ? max(1.2, length(eye) * 0.0026) * (1.0 - 0.75 * VERTEX.z) : max(0.28, length(eye) * 0.0011);
	vec3 world = center + side * VERTEX.x * width;
	across = VERTEX.x;
	glow = arcs ? 1.0 : 0.0;
	fade = arcs ? pow(1.0 - VERTEX.z, 1.3) : 1.0;
	VERTEX = (VIEW_MATRIX * vec4(world, 1.0)).xyz;
	POSITION = flying ? PROJECTION_MATRIX * vec4(VERTEX, 1.0) : vec4(2.0, 2.0, 2.0, 1.0);
	float veil = flying ? cloud_veil(CAMERA_POSITION_WORLD, world) : 0.0;
	COLOR = vec4(COLOR.rgb, veil);
}

void fragment() {
	float core = pow(1.0 - abs(across), 2.0) * fade;
	vec3 hot = COLOR.rgb * COLOR.rgb * 2.2 + vec3(2.6, 2.3, 1.8) * core;
	ALBEDO = mix(COLOR.rgb * 4.0, hot, glow);
	ALPHA = COLOR.a * fade * mix(1.0, 1.0 - smoothstep(0.3, 1.0, abs(across)), glow);
}
