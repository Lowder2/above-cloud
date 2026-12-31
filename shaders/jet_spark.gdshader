shader_type spatial;
// Engine glow and sun glint of a complete AI jet.
render_mode unshaded, blend_premul_alpha, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled, skip_vertex_transform;

#include "res://shaders/jet_spark.gdshaderinc"

instance uniform float burner = 0.0;
instance uniform float team = 0.0;

varying vec3 corner;
varying flat float strength;

void vertex() {
	corner = VERTEX;
	vec4 placed = spark_corner(corner, mat3(MODEL_MATRIX), MODEL_MATRIX[3].xyz, burner, CAMERA_POSITION_WORLD, VIEW_MATRIX, PROJECTION_MATRIX);
	VERTEX = placed.xyz;
	strength = placed.w;
}

void fragment() {
	vec4 color = spark_color(corner.xy, corner.z, strength, team);
	ALBEDO = color.rgb;
	ALPHA = color.a;
}
