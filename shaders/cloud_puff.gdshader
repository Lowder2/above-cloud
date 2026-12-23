shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled;

instance uniform float puff_seed = 0.0;
instance uniform float puff_size = 1.0;
uniform vec3 bright_color : source_color = vec3(1.0, 1.0, 1.0);
uniform vec3 shade_color : source_color = vec3(0.55, 0.61, 0.70);
uniform vec3 haze_color : source_color = vec3(0.68, 0.78, 0.88);
uniform float opacity : hint_range(0.0, 1.0) = 0.62;
uniform vec3 sun_direction = vec3(0.42, 0.46, -0.78);

varying vec3 world_pos;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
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
	for (int i = 0; i < 3; i++) {
		v += amp * vnoise(p);
		p *= 2.11;
		amp *= 0.5;
	}
	return v;
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	float size = puff_size * length(MODEL_MATRIX[0].xyz);
	VERTEX.x *= size;
	VERTEX.y *= size;
}

void fragment() {
	vec2 uv = UV * 2.0 - 1.0;
	float r = length(uv);
	float n = fbm2(uv * 2.6 + puff_seed * 19.0);
	float alpha = smoothstep(1.0, 0.22, r + n * 0.22) * n;
	// Fake volume: sun-facing side brightens, top of the card catches light,
	// and distant cards dissolve into the haze so they meet the raymarched sky.
	float sun_side = clamp(dot(normalize(sun_direction), vec3(-uv.x * 0.6, uv.y * 0.8, 0.35)) * 0.5 + 0.5, 0.0, 1.0);
	vec3 albedo = mix(shade_color, bright_color, clamp(0.28 + n * 0.6 + sun_side * 0.42 + (uv.y + 1.0) * 0.12, 0.0, 1.0));
	float dist = length(VERTEX);
	float haze = 1.0 - exp(-dist * 4.2e-5);
	albedo = mix(albedo, haze_color, haze * 0.8);
	ALBEDO = albedo;
	ALPHA = clamp(alpha * opacity * mix(1.0, 0.55, haze), 0.0, 1.0);
}
