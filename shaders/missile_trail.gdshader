shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled;

// Noise is anchored to path distance so the texture stays behind the rocket.
float hash(float x) {
	return fract(sin(x) * 4357.19);
}

float noise(float x) {
	return mix(hash(floor(x)), hash(floor(x) + 1.0), smoothstep(0.0, 1.0, fract(x)));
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
	ALPHA = opacity * range_fade * formation * (1.0 - smoothstep(0.0, 1.0, age));
}
