shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform vec3 sand_color : source_color = vec3(0.86, 0.80, 0.64);
uniform vec3 grass_color : source_color = vec3(0.24, 0.35, 0.17);
uniform vec3 moss_color : source_color = vec3(0.19, 0.27, 0.15);
uniform vec3 rock_color : source_color = vec3(0.38, 0.36, 0.33);
uniform vec3 snow_color : source_color = vec3(0.92, 0.94, 0.97);
uniform float snow_line = 520.0;
uniform float snow_blend = 120.0;

varying vec3 world_pos;
varying vec3 world_normal;
varying float slope;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash12(i);
	float b = hash12(i + vec2(1.0, 0.0));
	float c = hash12(i + vec2(0.0, 1.0));
	float d = hash12(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm2(vec2 p) {
	float v = 0.0;
	float amp = 0.5;
	for (int i = 0; i < 4; i++) {
		v += amp * vnoise2(p);
		p *= 2.07;
		amp *= 0.5;
	}
	return v;
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	slope = 1.0 - clamp(world_normal.y, 0.0, 1.0);
}

void fragment() {
	float macro = fbm2(world_pos.xz * 0.0075);
	float fine = fbm2(world_pos.xz * 0.09);

	float shore = 1.0 - smoothstep(2.0, 10.0 + macro * 6.0, world_pos.y);
	float steep = smoothstep(0.08, 0.28, slope + macro * 0.10);
	float high = smoothstep(snow_line, snow_line + snow_blend, world_pos.y + macro * 80.0);

	vec3 albedo = mix(grass_color, moss_color, macro);
	albedo = mix(albedo, rock_color, steep);
	albedo = mix(albedo, sand_color, shore);
	albedo = mix(albedo, snow_color, high * smoothstep(0.42, 0.2, slope));
	albedo *= 0.82 + fine * 0.36;

	ALBEDO = albedo;
	ROUGHNESS = mix(0.95, 0.72, shore);
	SPECULAR = 0.32;
	AO = mix(0.75, 1.0, smoothstep(0.9, 0.35, slope));
}
