shader_type spatial;
render_mode unshaded, blend_premul_alpha, cull_back, depth_draw_never, shadows_disabled, fog_disabled;

#include "res://shaders/clouds.gdshaderinc"

uniform float ab_level : hint_range(0.0, 1.0) = 0.0;
uniform float phase_offset = 0.0;
uniform vec3 plume_tint = vec3(1.0);

const int PLUME_STEPS = 32;
const vec3 PLUME_BOUNDS = vec3(1.0, 1.0, 0.5);

varying vec3 local_position;
varying vec3 local_eye;
varying flat float veil;

void vertex() {
	local_position = VERTEX;
	local_eye = (inverse(MODELVIEW_MATRIX) * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	veil = cloud_veil(CAMERA_POSITION_WORLD, MODEL_MATRIX[3].xyz);
}

void fragment() {
	// The front face supplies the entry point. Find where the ray leaves the box.
	vec3 ray = normalize(local_position - local_eye);
	vec3 ray_sign = mix(vec3(-1.0), vec3(1.0), step(vec3(0.0), ray));
	vec3 exit_distances = (PLUME_BOUNDS * ray_sign - local_position)
			/ (ray_sign * max(abs(ray), vec3(0.00001)));
	float travel = max(0.0, min(exit_distances.x, min(exit_distances.y, exit_distances.z)));
	float step_length = travel / float(PLUME_STEPS);
	vec3 sample_pos = local_position + ray * step_length * 0.5;

	float plume_length = mix(0.30, 1.0, ab_level);
	float flicker = 0.94 + 0.06 * sin(TIME * 31.0 + phase_offset);
	vec3 glow = vec3(0.0);
	float body = 0.0;

	for (int i = 0; i < PLUME_STEPS; i++) {
		float distance_from_nozzle = sample_pos.z + PLUME_BOUNDS.z;
		float along = clamp(distance_from_nozzle / plume_length, 0.0, 1.0);
		// Keep the root on the nozzle, swell just outside it, then narrow into the wake.
		float radius = 0.72 + 0.14 * smoothstep(0.0, 0.13, along);
		radius -= 0.50 * smoothstep(0.13, 1.0, along);
		float turbulence = along * along * 0.055;
		float phase = TIME * 26.0 + phase_offset - along * 11.0;
		vec2 center = vec2(sin(phase), cos(phase * 0.83)) * turbulence;
		float radial = length(sample_pos.xy - center) / radius;

		float density = max(0.0, 1.0 - radial * radial);
		density *= density;
		density *= 1.0 - smoothstep(0.48, 1.0, along);

		// Stationary shock cells brighten the core without breaking up the plume.
		float cell = 1.0 - 2.0 * abs(fract(distance_from_nozzle * 4.2) - 0.5);
		float cell_radius = mix(0.12, 0.73, cell);
		float shock = (1.0 - smoothstep(cell_radius * 0.35, cell_radius, radial))
				* cell * (1.0 - along);
		float near_nozzle = 1.0 - smoothstep(0.02, 0.38, along);
		vec3 outer = mix(vec3(1.0, 0.27, 0.05), vec3(0.50, 0.70, 1.0), near_nozzle);
		vec3 hot = mix(vec3(1.0, 0.74, 0.42), vec3(0.86, 0.93, 1.0), near_nozzle);
		glow += mix(outer, hot, shock) * density * (0.65 + 1.25 * shock);
		body += density;
		sample_pos += ray * step_length;
	}

	vec3 radiance = glow * step_length * ab_level * flicker * 3.2;
	if (max(radiance.r, max(radiance.g, radiance.b)) < 0.001) {
		discard;
	}
	ALBEDO = radiance * plume_tint * veil;
	// Hide part of the background, or the flame washes out against bright cloud.
	ALPHA = (1.0 - exp(-body * step_length * 2.6)) * 0.72 * ab_level * veil;
}
