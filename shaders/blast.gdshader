shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

#include "res://shaders/clouds.gdshaderinc"

uniform float brightness = 1.0;
uniform vec2 fade_range = vec2(3000.0, 6200.0); // Metres from the camera.

varying flat float veil;

void vertex() {
	veil = cloud_veil(CAMERA_POSITION_WORLD, MODEL_MATRIX[3].xyz);
	// Billboarding replaces the transform, so preserve the explosion's particle size.
	VERTEX.xy *= length(MODEL_MATRIX[0].xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
}

float grain(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float billow(vec2 p) {
	vec2 i = floor(p);
	vec2 f = smoothstep(vec2(0.0), vec2(1.0), fract(p));
	return mix(mix(grain(i), grain(i + vec2(1,0)), f.x),
		mix(grain(i + vec2(0,1)), grain(i + vec2(1)), f.x), f.y);
}

void fragment() {
	vec2 uv = UV * 2.0 - 1.0;
	float noise = billow(uv * 4.0) * 0.7 + billow(uv * 11.0) * 0.3;
	float edge = length(uv) + (1.0 - noise) * 0.34;
	float fade = 1.0 - smoothstep(fade_range.x, fade_range.y, length(VERTEX));
	ALBEDO = brightness * COLOR.rgb * (0.55 + noise);
	// A blast around the camera must not cover the whole screen.
	fade *= smoothstep(4.0, 26.0, length(VERTEX));
	ALPHA = (1.0 - smoothstep(0.24, 1.0, edge)) * COLOR.a * fade * veil;
}
