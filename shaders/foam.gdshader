shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled;
// A patch of foam lying flat on the sea. The particle color sets its tint and opacity.

#include "res://shaders/clouds.gdshaderinc"

varying flat float veil;
varying flat vec2 origin;

void vertex() {
	origin = MODEL_MATRIX[3].xz;
	veil = cloud_veil(CAMERA_POSITION_WORLD, MODEL_MATRIX[3].xyz);
}

void fragment() {
	vec2 uv = UV * 2.0 - 1.0;
	// Ragged edges that differ between patches.
	float angle = atan(uv.y, uv.x);
	float edge = length(uv) + 0.10 * sin(angle * 3.0 + origin.x * 1.7) + 0.07 * sin(angle * 7.0 + origin.y * 2.3);
	ALBEDO = COLOR.rgb * (air_sun * 0.55 + air_sky * 0.45);
	ALPHA = (1.0 - smoothstep(0.15, 0.95, edge)) * COLOR.a * veil;
}
