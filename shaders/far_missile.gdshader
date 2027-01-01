shader_type spatial;
// A straight smoke streak behind a burning motor. COLOR.x is flight time and COLOR.y the fade-out.
render_mode unshaded, depth_draw_never, cull_disabled, shadows_disabled;

#include "res://shaders/battle_motion.gdshaderinc"
#include "res://shaders/clouds.gdshaderinc"

void vertex() {
	float age = battle_time - INSTANCE_CUSTOM.w;
	vec3 motion = INSTANCE_CUSTOM.xyz;
	float speed = max(length(motion), 1.0);
	vec3 forward = motion / speed;
	float along = VERTEX.z;
	float trail = min((COLOR.x + age) * speed * 0.8, 1800.0);
	vec3 center = MODEL_MATRIX[3].xyz + motion * age - forward * trail * along;
	vec3 eye = CAMERA_POSITION_WORLD - center;
	vec3 side = normalize(cross(forward, eye) + vec3(0.0001));
	// Keep the streak about a pixel wide at long range.
	float width = max(mix(1.0, 9.0, sqrt(along)), length(eye) * 0.0008);
	vec3 world = center + side * VERTEX.x * width;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(world, 1.0);
	VERTEX = (VIEW_MATRIX * vec4(world, 1.0)).xyz;
	float live = step(0.5, length(MODEL_MATRIX[0].xyz));
	UV = vec2(VERTEX.x, along);
	float veil = live > 0.0 ? cloud_veil(CAMERA_POSITION_WORLD, world) : 0.0;
	COLOR = vec4(along, live * COLOR.y * veil, 0.0, 1.0);
}

void fragment() {
	float motor = 1.0 - smoothstep(0.0, 0.014, COLOR.x);
	ALBEDO = mix(vec3(0.46, 0.47, 0.49) * (air_sun * 0.55 + air_sky * 0.45), vec3(4.0, 2.0, 0.7), motor);
	ALPHA = COLOR.y * mix(0.42 * pow(1.0 - COLOR.x, 1.5), 1.0, motor);
}
