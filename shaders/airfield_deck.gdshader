shader_type spatial;
// The deck of an airfield at sea, painted like those on land.
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://shaders/airfield.gdshaderinc"

varying vec3 place;
varying float top;

void vertex() {
	place = VERTEX;
	top = step(0.5, NORMAL.y);
}

void fragment() {
	vec2 panel = abs(fract(place.xz / 24.0) - 0.5) * 24.0;
	float pixel = max(sqrt(max(length(dFdx(place.xz)) * length(dFdy(place.xz)), 0.000001)), 0.02);
	float seam = smoothstep(11.7, 11.9, max(panel.x, panel.y)) * (1.0 - smoothstep(0.3, 1.2, pixel));
	float worn = fract(sin(dot(floor(place.xz / 24.0), vec2(12.9898, 78.233))) * 43758.5453);
	vec3 color = vec3(0.088, 0.100, 0.108) * mix(0.9, 1.12, worn) * (1.0 - 0.4 * seam);
	vec4 paving = airfield_paving(place.xz, 0, pixel, worn);
	color = mix(color, paving.rgb, paving.a);
	ALBEDO = mix(vec3(0.16, 0.18, 0.19), color, top);
	ROUGHNESS = 0.78;
	METALLIC = 0.05;
}
