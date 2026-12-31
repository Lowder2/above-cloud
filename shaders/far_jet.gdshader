shader_type spatial;
// Distant jets. COLOR holds turn rates and state. INSTANCE_CUSTOM holds velocity and step time.
render_mode cull_disabled;

#include "res://shaders/battle_motion.gdshaderinc"
#include "res://shaders/jet_presence.gdshaderinc"

uniform sampler2D paint : source_color, filter_linear_mipmap;
uniform vec4 tint : source_color = vec4(1.0);
uniform vec3 wing_hinge; // Of the right swing wing.
uniform vec3 wing_sweep; // Airspeeds where it starts and ends, and the full angle. See aircraft_catalog.gd.

varying flat float state;

void vertex() {
	float age = battle_time - INSTANCE_CUSTOM.w;
	state = COLOR.w;
	if (wing_sweep.z > 0.0 && UV2.x != 0.0) {
		float side = sign(UV2.x);
		float angle = -side * wing_sweep.z * smoothstep(wing_sweep.x, wing_sweep.y, length(INSTANCE_CUSTOM.xyz));
		mat2 turn = mat2(vec2(cos(angle), -sin(angle)), vec2(sin(angle), cos(angle)));
		vec2 hinge = vec2(side * wing_hinge.x, wing_hinge.z);
		VERTEX.xz = turn * (VERTEX.xz - hinge) + hinge;
		NORMAL.xz = turn * NORMAL.xz;
	}
	mat3 spin = battle_spin(COLOR.xyz * age);
	VERTEX = spin * VERTEX + transpose(mat3(MODEL_MATRIX)) * battle_travel(INSTANCE_CUSTOM.xyz, age, COLOR.w);
	NORMAL = spin * NORMAL;
	if (COLOR.w > 1.5 && age > COLOR.w - 2.0) {
		VERTEX = vec3(0.0); // Exploded.
	}
}

void fragment() {
	bool glass = UV.x < -5.0;
	ALBEDO = glass ? vec3(0.03, 0.035, 0.04) : texture(paint, UV).rgb * tint.rgb;
	METALLIC = 0.35;
	ROUGHNESS = glass ? 0.15 : 0.5;
	float range = length(VERTEX);
	if (state < 1.5) {
		EMISSION = jet_rim(normalize(NORMAL), VIEW, range, state);
	}
	FOG = jet_fog(range);
}
