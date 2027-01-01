shader_type spatial;
// Wingtip vortices and exhaust haze. A tight core inside a fainter, broken sleeve.
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled;

#include "res://shaders/clouds.gdshaderinc"

varying float veil;
varying vec3 world;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	veil = cloud_veil(CAMERA_POSITION_WORLD, world);
}

void fragment() {
	float noise = textureLod(cloud_detail, world / 21.0, 0.0).r * 0.6 + textureLod(cloud_detail, world.zxy / 64.0, 0.0).r * 0.4;
	float edge = abs(UV.x * 2.0 - 1.0);
	float core = exp(-edge * edge * 14.0);
	float sleeve = (1.0 - smoothstep(0.1, 1.0, edge)) * smoothstep(0.25, 0.75, noise);
	ALBEDO = COLOR.rgb * (air_sun * 0.55 + air_sky * 0.45) * mix(0.78, 1.0, core);
	ALPHA = clamp(COLOR.a * (core * smoothstep(0.15, 0.7, noise) + sleeve * 0.55), 0.0, 1.0) * veil;
}
