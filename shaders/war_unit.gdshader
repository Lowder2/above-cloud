shader_type spatial;
// Ground and naval units in Endless Warfare, one batch per kind. COLOR is the paint of the mesh
// times that of the unit. INSTANCE_CUSTOM holds its velocity and the time of its last step.
render_mode cull_back;

#include "res://shaders/battle_motion.gdshaderinc"

void vertex() {
	float age = clamp(battle_time - INSTANCE_CUSTOM.w, 0.0, 1.0);
	VERTEX += inverse(mat3(MODEL_MATRIX)) * INSTANCE_CUSTOM.xyz * age;
}

void fragment() {
	ALBEDO = COLOR.rgb;
	METALLIC = 0.05;
	ROUGHNESS = 0.82;
}
