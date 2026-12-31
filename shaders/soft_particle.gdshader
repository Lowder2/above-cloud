shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled;

#include "res://shaders/clouds.gdshaderinc"

uniform vec3 tint : source_color = vec3(1.0, 0.95, 0.85);

varying flat float veil;

void vertex() {
	veil = cloud_veil(CAMERA_POSITION_WORLD, MODEL_MATRIX[3].xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
}

void fragment() {
	vec2 uv = UV * 2.0 - 1.0;
	float d = length(uv);
	ALBEDO = tint;
	ALPHA = smoothstep(1.0, 0.1, d) * 0.9 * veil;
}
