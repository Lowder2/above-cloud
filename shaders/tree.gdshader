shader_type spatial;
// Any tree. The color darkens towards the trunk, which stands in for shadows between branches.
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://shaders/planted.gdshaderinc"

uniform float snow_line = 100000.0; // Trees above it carry snow.
uniform vec3 snow_color : source_color = vec3(0.88, 0.91, 0.95);

varying float hue;
varying float snow;

void vertex() {
	hue = fract(MODEL_MATRIX[3].x * 0.137 + MODEL_MATRIX[3].z * 0.271);
	vec2 place = planted(MODEL_MATRIX[3].xyz, CAMERA_POSITION_WORLD);
	snow = smoothstep(snow_line, snow_line + 160.0, place.x + hue * 90.0);
	VERTEX = VERTEX * place.y + vec3(0.0, (place.x - 0.4) / length(MODEL_MATRIX[1].xyz), 0.0);
}

void fragment() {
	ALBEDO = COLOR.rgb * mix(vec3(0.78, 0.86, 0.80), vec3(1.30, 1.16, 0.95), hue);
	float up = (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).y;
	ALBEDO = mix(ALBEDO, snow_color, snow * smoothstep(0.1, 0.55, up) * smoothstep(0.4, 0.95, COLOR.a) * 0.8);
	ROUGHNESS = 0.9;
	SPECULAR = 0.2;
	AO = COLOR.a;
	AO_LIGHT_AFFECT = 0.5;
}
