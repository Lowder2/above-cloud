shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled;

uniform bool hot_trail = false;
uniform bool wreck_trail = false;

// Noise is anchored to path distance so the texture stays behind the rocket.
float hash(float x) {
	return fract(sin(x) * 4357.19);
}

float noise(float x) {
	return mix(hash(floor(x)), hash(floor(x) + 1.0), smoothstep(0.0, 1.0, fract(x)));
}

float smoke_noise(vec2 p) {
	float row = floor(p.x) * 37.0;
	return mix(noise(row + p.y), noise(row + 37.0 + p.y), smoothstep(0.0, 1.0, fract(p.x)));
}

void fragment() {
	float age = COLOR.a;
	float billow = noise(UV.y * 0.061) * 0.65 + noise(UV.y * 0.18) * 0.35;
	float drift = (noise(UV.y * 0.028) - 0.5) * age * 0.55;
	float radius = abs(UV.x * 2.0 - 1.0 + drift) / (0.76 + 0.24 * billow);
	float core = 1.0 - smoothstep(0.0, 0.72, radius);
	float opacity = (1.0 - smoothstep(0.08, 1.0, radius)) * (0.65 + 0.27 * billow);
	// Let the launching pilot see through the near end of the wake.
	float range_fade = smoothstep(6.0, 35.0, length(VERTEX)) * (1.0 - smoothstep(2800.0, 5800.0, length(VERTEX)));
	ALBEDO = mix(vec3(0.28, 0.31, 0.35), vec3(0.96, 0.93, 0.86), core) * (0.90 + billow * 0.16);
	float formation = smoothstep(0.0, 0.009, age);
	if (hot_trail) {
		float heat = 1.0 - smoothstep(0.0, 0.24, age);
		ALBEDO = mix(ALBEDO, vec3(3.2, 1.1, 0.16), heat);
		formation = 1.0;
	}
	if (wreck_trail) {
		vec2 p = vec2(UV.x * 4.0, UV.y * 0.28 - age * 2.0);
		float curl = smoke_noise(p) * 0.6 + smoke_noise(p * 2.6) * 0.27 + smoke_noise(p * 6.2) * 0.13;
		float soot = 0.017 + 0.14 * curl * curl + 0.08 * age;
		ALBEDO = vec3(soot, soot * 0.9, soot * 0.83);
		opacity = 1.0 - smoothstep(0.19, 0.96, radius + (curl - 0.5) * 0.92);
		range_fade = smoothstep(1.0, 8.0, length(VERTEX)) * (1.0 - smoothstep(2800.0, 5800.0, length(VERTEX)));
	}
	ALPHA = opacity * range_fade * formation * (1.0 - smoothstep(0.0, 1.0, age));
}
