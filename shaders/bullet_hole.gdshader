shader_type spatial;
// A cannon hit on an airframe: a ragged hole, torn bare metal around it, and soot that the
// airflow draws out aft, which is up in the mark.
render_mode blend_mix, depth_draw_never, cull_back, diffuse_burley, specular_schlick_ggx, shadows_disabled;

const vec2 FADE = vec2(180.0, 320.0); // Metres from the camera, where a mark is below a pixel.

varying flat vec2 seed;

void vertex() {
	seed = INSTANCE_CUSTOM.xy;
	// Slightly nearer along the line of sight, so that the paint never shows through from afar.
	vec4 view = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	view.xyz *= 0.9985;
	POSITION = PROJECTION_MATRIX * view;
}

float ragged(float angle, float sharp) {
	float phase = seed.x * 40.0;
	return 1.0 + sharp * (0.5 * sin(angle * 3.0 + phase) + 0.35 * sin(angle * 5.0 - phase * 1.7) + 0.3 * sin(angle * 9.0 + phase * 2.3));
}

void fragment() {
	vec2 at = vec2(UV.x, 1.0 - UV.y) * 2.0 - 1.0;
	float radius = length(at);
	float angle = atan(at.y, at.x);
	float soft = fwidth(radius) + 0.01;
	float edge = mix(0.20, 0.28, seed.y) * ragged(angle, 0.22);
	float torn = edge + 0.065 * ragged(angle * 2.0 + 1.0, 0.7);
	float hole = 1.0 - smoothstep(edge - soft, edge + soft, radius);
	float metal = (1.0 - smoothstep(torn - soft, torn + soft, radius)) * (1.0 - hole);
	// Soot: a halo, and a streak aft.
	float halo = pow(max(1.0 - radius / 0.8, 0.0), 1.4) * 1.5;
	float streak = smoothstep(0.0, 0.25, at.y) * (1.0 - smoothstep(0.3, 1.0, at.y)) * (1.0 - smoothstep(0.08, 0.34, abs(at.x))) * 0.7;
	float soot = min(max(halo, streak), 0.85);

	ALBEDO = mix(mix(vec3(0.025, 0.022, 0.02), vec3(0.20, 0.195, 0.19), metal), vec3(0.004), hole);
	METALLIC = metal * 0.5;
	ROUGHNESS = mix(0.95, 0.5, metal);
	SPECULAR = 0.5 * (1.0 - hole);
	// The metal is bent inward.
	vec2 slope = radius > 0.001 ? at / radius : vec2(0.0);
	NORMAL = normalize(NORMAL - (TANGENT * slope.x + BINORMAL * slope.y) * metal * 0.8);
	ALPHA = max(max(hole, metal), soot) * (1.0 - smoothstep(FADE.x, FADE.y, length(VERTEX)));
}
