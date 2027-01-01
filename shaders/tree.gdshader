shader_type spatial;
// A conifer. The color darkens towards the trunk, which stands in for shadows between branches.
render_mode diffuse_burley, specular_schlick_ggx;

varying float hue;

void vertex() {
	hue = fract(MODEL_MATRIX[3].x * 0.137 + MODEL_MATRIX[3].z * 0.271);
}

void fragment() {
	ALBEDO = COLOR.rgb * mix(vec3(0.78, 0.86, 0.80), vec3(1.30, 1.16, 0.95), hue);
	ROUGHNESS = 0.9;
	SPECULAR = 0.2;
	AO = COLOR.a;
	AO_LIGHT_AFFECT = 0.5;
}
