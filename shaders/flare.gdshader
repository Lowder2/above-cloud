shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

#include "res://shaders/clouds.gdshaderinc"

varying flat float veil;

void vertex() {
	veil = cloud_veil(CAMERA_POSITION_WORLD, MODEL_MATRIX[3].xyz);
	// Keep a distant opponent's flares visible as small points of light.
	float distance_m = length(MODELVIEW_MATRIX[3].xyz);
	float size = clamp(3.0 + distance_m * 0.016, 3.0, 36.0);
	VERTEX.xy *= size * length(MODEL_MATRIX[0].xyz);
	MODELVIEW_MATRIX = mat4(vec4(1,0,0,0), vec4(0,1,0,0), vec4(0,0,1,0), MODELVIEW_MATRIX[3]);
}

void fragment() {
	float r = length(UV * 2.0 - 1.0);
	float core = 1.0 - smoothstep(0.05, 0.25, r);
	float halo = pow(max(1.0 - r, 0.0), 3.0);
	ALBEDO = vec3(3.2, 2.6, 1.7) * core + vec3(1.8, 0.48, 0.05) * halo;
	ALPHA = (0.92 + 0.08 * sin(TIME * 47.0)) * veil;
}
