shader_type spatial;
// Additive light for tracers, muzzle flashes and shards. Fades behind cloud.
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

#include "res://shaders/clouds.gdshaderinc"

uniform vec4 tint : source_color = vec4(1.0);

varying flat float veil;

void vertex() {
	veil = cloud_veil(CAMERA_POSITION_WORLD, MODEL_MATRIX[3].xyz);
}

void fragment() {
	ALBEDO = tint.rgb * COLOR.rgb;
	ALPHA = tint.a * COLOR.a * veil;
}
