shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform vec3 deep_color : source_color = vec3(0.015, 0.075, 0.145);
uniform vec3 shallow_color : source_color = vec3(0.045, 0.21, 0.28);
uniform vec3 foam_color : source_color = vec3(0.76, 0.84, 0.88);
uniform vec3 sky_tint : source_color = vec3(0.46, 0.62, 0.80);
uniform vec3 haze_color : source_color = vec3(0.60, 0.70, 0.82);
uniform float haze_density = 1.45e-4;
uniform float wave_height = 0.85;
uniform float wave_speed = 0.65;

varying vec3 world_pos;
varying vec3 world_normal;
varying float swell_crest;

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	vec3 p3 = fract(vec3(i.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	float a = fract((p3.x + p3.y) * p3.z);
	p3 = fract(vec3((i + vec2(1.0, 0.0)).xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	float b = fract((p3.x + p3.y) * p3.z);
	p3 = fract(vec3((i + vec2(0.0, 1.0)).xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	float c = fract((p3.x + p3.y) * p3.z);
	p3 = fract(vec3((i + vec2(1.0, 1.0)).xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	float d = fract((p3.x + p3.y) * p3.z);
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

// Broad, gentle Gerstner swell well above the vertex spacing (87.5m) to avoid aliasing.
float wave_swell(vec2 pos, float t, vec2 dir, float amp, float wavelength, inout vec2 grad) {
	dir = normalize(dir);
	float k = TAU / wavelength;
	float c = sqrt(9.81 / k);
	float phase = k * (dot(dir, pos) - c * t * wave_speed);
	grad += dir * (amp * k * cos(phase));
	return amp * sin(phase);
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec2 p = world_pos.xz;
	float t = TIME;
	vec2 grad = vec2(0.0);
	float h = 0.0;
	h += wave_swell(p, t, vec2(0.86, 0.51), 1.45, 420.0, grad);
	h += wave_swell(p, t, vec2(-0.42, 0.91), 0.95, 290.0, grad);
	h += wave_swell(p, t, vec2(0.68, -0.73), 0.55, 200.0, grad);

	VERTEX.y += h * wave_height;
	world_normal = normalize(vec3(-grad.x * wave_height, 1.0, -grad.y * wave_height));
	swell_crest = clamp(h * 0.25 + 0.5, 0.0, 1.0);
}

void fragment() {
	float dist = length(VERTEX);
	// Fade micro-ripples out with distance so the horizon stays calm and shimmer-free.
	float detail_fade = 1.0 - smoothstep(250.0, 2800.0, dist);
	float t = TIME;

	// Two gentle, cross-drifting ripple layers computed in world XZ.
	vec2 uv_a = world_pos.xz * 0.022 + vec2(t * 0.08, t * 0.05);
	vec2 uv_b = world_pos.xz * 0.041 + vec2(-t * 0.06, t * 0.09);
	float eps = 0.35;

	float na0 = vnoise(uv_a);
	float nax = vnoise(uv_a + vec2(eps, 0.0));
	float naz = vnoise(uv_a + vec2(0.0, eps));

	float nb0 = vnoise(uv_b);
	float nbx = vnoise(uv_b + vec2(eps, 0.0));
	float nbz = vnoise(uv_b + vec2(0.0, eps));

	vec2 ripple_grad = (vec2(na0 - nax, na0 - naz) * 0.20 + vec2(nb0 - nbx, nb0 - nbz) * 0.12) * detail_fade;
	vec3 n_world = normalize(world_normal + vec3(ripple_grad.x, 0.0, ripple_grad.y));

	// Convert world-space normal properly into view space so reflections never twist with camera roll/pitch.
	NORMAL = normalize((VIEW_MATRIX * vec4(n_world, 0.0)).xyz);

	float ndotv = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float fresnel = pow(1.0 - ndotv, 4.0);

	float patch = vnoise(world_pos.xz * 0.0045 + vec2(t * 0.015, -t * 0.01));
	vec3 water = mix(deep_color, shallow_color, clamp(0.18 + patch * 0.25 + swell_crest * 0.18, 0.0, 1.0));

	// Gentle sky reflection instead of harsh mirror/chrome gloss.
	float refl = clamp(0.08 + fresnel * 0.54, 0.0, 0.62);
	water = mix(water, sky_tint, refl);

	// Very subtle whitecap hint only on broad sunlit swell crests nearby.
	float foam = smoothstep(0.84, 0.98, swell_crest * 0.72 + patch * 0.28) * detail_fade * 0.32;
	water = mix(water, foam_color, foam);

	// Smooth horizon haze blend matching the sky fog.
	float haze = 1.0 - exp(-dist * haze_density);
	ALBEDO = mix(water, haze_color, haze);

	// Controlled roughness: softly reflective up close, matte toward the horizon to eliminate glare/aliasing.
	ROUGHNESS = mix(mix(0.26, 0.62, foam), 0.78, haze);
	METALLIC = 0.0;
	SPECULAR = mix(0.42, 0.18, haze);
}
