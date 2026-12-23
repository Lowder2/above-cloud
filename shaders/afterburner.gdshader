shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;

uniform float ab_level : hint_range(0.0, 1.0) = 0.0;
uniform float phase_offset = 0.0;

uniform vec3 core_color : source_color = vec3(1.0, 0.94, 0.78);
uniform vec3 inner_color : source_color = vec3(0.55, 0.78, 1.0);
uniform vec3 outer_color : source_color = vec3(1.0, 0.42, 0.08);
uniform float intensity = 2.6;

varying float v_along;
varying float v_angle;

float hash(float n) {
	return fract(sin(n) * 43758.5453123);
}

void vertex() {
	// UV.y = 0 at nozzle exit, 1 at tail tip on our open-ended plume cone.
	v_along = clamp(1.0 - UV.y, 0.0, 1.0);
	v_angle = UV.x * TAU;

	// Subtle high-frequency turbulence flutter strongest near the tail tip.
	float t = TIME * 42.0 + phase_offset;
	float wobble = sin(t + v_along * 14.0) * 0.045 + sin(t * 1.73 - v_along * 9.0) * 0.025;
	float spread = v_along * v_along;
	VERTEX.x += wobble * spread * (0.4 + ab_level * 0.9);
	VERTEX.z += cos(t * 1.19 + v_along * 11.0) * 0.04 * spread * (0.4 + ab_level * 0.9);
}

void fragment() {
	float t = TIME;
	float flicker = 0.88 + 0.12 * sin(t * 53.0 + phase_offset) * cos(t * 31.0 - phase_offset * 0.7);

	// Soft Fresnel edge fade so the plume never shows hard geometric cone edges.
	float ndotv = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float edge_fade = pow(ndotv, 1.45);

	// Fade gently right out of the nozzle lip and taper softly to zero at the tail.
	float start_fade = smoothstep(0.0, 0.08, v_along);
	float end_fade = pow(1.0 - smoothstep(0.06, 1.0, v_along), 1.55);
	float envelope = start_fade * end_fade * edge_fade;

	// Crisp Mach / shock diamond nodes repeating down the plume.
	float diamond_wave = 0.5 + 0.5 * sin(v_along * 26.0 - t * 38.0 + phase_offset);
	float diamonds = pow(diamond_wave, 4.5) * (1.0 - smoothstep(0.15, 0.85, v_along));
	// Concentrate diamonds slightly closer to the nozzle exit.
	float core_heat = exp(-v_along * 3.4) * pow(ndotv, 2.2);

	// Color transition: hot blue-white core -> white-amber shock diamonds -> orange outer sheath.
	vec3 col = mix(outer_color, inner_color, clamp(core_heat * 1.35 + (1.0 - v_along) * 0.35, 0.0, 1.0));
	col = mix(col, core_color, clamp(core_heat * 0.9 + diamonds * 0.95, 0.0, 1.0));

	float energy = (envelope * 1.1 + diamonds * envelope * 1.85 + core_heat * start_fade * 1.2) * intensity * flicker * ab_level;
	ALBEDO = col * energy;
	ALPHA = clamp(energy * 0.55, 0.0, 1.0);
}
