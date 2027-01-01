shader_type spatial;
// A house or barn. Alpha is 0 on the roof. Each one gets its own plaster and tiles from where it stands.
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://shaders/planted.gdshaderinc"

varying vec3 tint;
varying float wall;

void vertex() {
	vec2 place = planted(MODEL_MATRIX[3].xyz, CAMERA_POSITION_WORLD);
	VERTEX = VERTEX * place.y + vec3(0.0, place.x / length(MODEL_MATRIX[1].xyz), 0.0);
	float luck = fract(MODEL_MATRIX[3].x * 0.137 + MODEL_MATRIX[3].z * 0.271);
	float other = fract(luck * 17.0);
	vec3 plaster = mix(vec3(0.62, 0.57, 0.47), vec3(0.50, 0.36, 0.25), step(0.72, luck));
	vec3 tiles = mix(vec3(0.33, 0.105, 0.055), vec3(0.11, 0.10, 0.105), step(0.66, other));
	wall = COLOR.a;
	tint = mix(tiles, plaster, COLOR.a) * mix(0.82, 1.15, fract(luck * 53.0));
}

void fragment() {
	ALBEDO = tint;
	ROUGHNESS = mix(0.75, 0.9, wall);
	SPECULAR = 0.25;
}
