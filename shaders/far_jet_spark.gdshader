shader_type spatial;
// Engine glow and sun glint of a distant jet, from the same instance data as far_jet.gdshader.
render_mode unshaded, blend_premul_alpha, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled, skip_vertex_transform;

#include "res://shaders/battle_motion.gdshaderinc"
#include "res://shaders/jet_spark.gdshaderinc"

varying vec3 corner;
varying flat float strength;
varying flat float team;

void vertex() {
	corner = VERTEX;
	team = COLOR.w;
	float age = battle_time - INSTANCE_CUSTOM.w;
	mat3 pose = mat3(MODEL_MATRIX);
	if (COLOR.w > 1.5 || length(pose[0]) < 0.5) {
		VERTEX = vec3(0.0, 0.0, 1.0); // A wreck or a free slot.
		strength = 0.0;
	} else {
		vec3 center = MODEL_MATRIX[3].xyz + battle_travel(INSTANCE_CUSTOM.xyz, age, COLOR.w);
		vec4 placed = spark_corner(corner, pose * battle_spin(COLOR.xyz * age), center, battle_burner(COLOR.w),
				CAMERA_POSITION_WORLD, VIEW_MATRIX, PROJECTION_MATRIX);
		VERTEX = placed.xyz;
		strength = placed.w;
	}
}

void fragment() {
	vec4 color = spark_color(corner.xy, corner.z, strength, team);
	ALBEDO = color.rgb;
	ALPHA = color.a;
}
