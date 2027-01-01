shader_type spatial;
// Shells of ground and naval guns, as short glowing streaks. Each instance is one shot and never
// changes after it was fired. COLOR holds its tint and time of flight, and INSTANCE_CUSTOM its
// velocity and when it left.
render_mode unshaded, depth_draw_never, cull_disabled, shadows_disabled, blend_add;

#include "res://shaders/battle_motion.gdshaderinc"
#include "res://shaders/clouds.gdshaderinc"

const float TRAIL = 0.055; // Seconds of flight that the streak covers.

void vertex() {
	float age = battle_time - INSTANCE_CUSTOM.w;
	vec3 motion = INSTANCE_CUSTOM.xyz;
	float speed = max(length(motion), 1.0);
	vec3 forward = motion / speed;
	bool flying = age >= 0.0 && age < COLOR.a && length(motion) > 1.0;
	vec3 center = MODEL_MATRIX[3].xyz + motion * (age - min(TRAIL, age) * VERTEX.z);
	vec3 eye = CAMERA_POSITION_WORLD - center;
	vec3 side = normalize(cross(forward, eye) + vec3(0.0001));
	float width = max(0.28, length(eye) * 0.0011);
	vec3 world = center + side * VERTEX.x * width;
	VERTEX = (VIEW_MATRIX * vec4(world, 1.0)).xyz;
	POSITION = flying ? PROJECTION_MATRIX * vec4(VERTEX, 1.0) : vec4(2.0, 2.0, 2.0, 1.0);
	float veil = flying ? cloud_veil(CAMERA_POSITION_WORLD, world) : 0.0;
	COLOR = vec4(COLOR.rgb, veil);
}

void fragment() {
	ALBEDO = COLOR.rgb * 4.0;
	ALPHA = COLOR.a;
}
