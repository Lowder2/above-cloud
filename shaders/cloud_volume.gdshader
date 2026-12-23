shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, depth_test_disabled, fog_disabled, shadows_disabled;

uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
uniform sampler3D density_texture : repeat_enable, filter_linear;
uniform vec3 tile_size;
uniform vec3 detail_offset;
uniform vec3 drift;
uniform vec2 altitude_band;
uniform vec3 sun_direction;
uniform int step_count = 32;

const float MAX_DISTANCE = 18000.0;
const float EXTINCTION = 0.020;

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

float cloud_density(vec3 point, bool detailed) {
	float height = (point.y - altitude_band.x) / (altitude_band.y - altitude_band.x);
	if (height <= 0.0 || height >= 1.0) {
		return 0.0;
	}
	vec3 uv = (point - drift) / tile_size;
	float base = texture(density_texture, uv).r;
	float top = mix(0.62, 1.0, smoothstep(0.35, 0.76, base));
	if (base <= 0.38 || height >= top) {
		return 0.0;
	}
	float profile = smoothstep(0.0, 0.20, height) * (1.0 - smoothstep(top - 0.21, top, height));
	float detail = detailed ? texture(density_texture, uv * 3.1 + detail_offset).r : 0.5;
	return smoothstep(0.44, 0.70, base - (1.0 - detail) * 0.22 + 0.06) * profile;
}

void fragment() {
	float depth = texture(scene_depth, SCREEN_UV).x;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec3 ndc = vec3(SCREEN_UV, depth) * 2.0 - 1.0;
#else
	vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, depth);
#endif
	vec4 view = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	vec3 ray = normalize(mat3(INV_VIEW_MATRIX) * view.xyz);
	vec3 eye = INV_VIEW_MATRIX[3].xyz;
	float near_t = 0.0;
	float far_t = depth > 0.0 ? min(length(view.xyz) / view.w, MAX_DISTANCE) : MAX_DISTANCE;

	if (abs(ray.y) > 0.0001) {
		vec2 slab = (altitude_band - eye.y) / ray.y;
		near_t = max(0.0, min(slab.x, slab.y));
		far_t = min(far_t, max(slab.x, slab.y));
	} else if (eye.y < altitude_band.x || eye.y > altitude_band.y) {
		discard;
	}
	if (far_t <= near_t) {
		discard;
	}

	float span = far_t - near_t;
	float transmittance = 1.0;
	vec3 scattering = vec3(0.0);
	float forward_light = pow(max(dot(ray, sun_direction), 0.0), 6.0);
	float jitter = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))));
	float spacing = smoothstep(100.0, 1800.0, near_t);
	float previous = 0.0;
	for (int i = 1; i <= 42; i++) {
		if (i > step_count || transmittance < 0.008) {
			break;
		}
		// Be most accurate near the camera or cloud entry, especially in a whiteout.
		float u = float(i) / float(step_count);
		float next = span * mix(u * u, u, spacing);
		float meters = next - previous;
		float sample_offset = mix(0.35, 0.65, fract(jitter + float(i) * 0.618034));
		float t = near_t + previous + meters * sample_offset;
		previous = next;
		vec3 point = eye + ray * t;
		float density = cloud_density(point, true);
		if (density > 0.003) {
			float shadow = cloud_density(point + sun_direction * 90.0, false) * 90.0;
			shadow += cloud_density(point + sun_direction * 300.0, false) * 210.0;
			float light = exp(-shadow * 0.012);
			float height = clamp((point.y - altitude_band.x) / (altitude_band.y - altitude_band.x), 0.0, 1.0);
			vec3 ambient = mix(vec3(0.24, 0.30, 0.38), vec3(0.43, 0.50, 0.60), height);
			vec3 lit = ambient + vec3(0.83, 0.78, 0.70) * light * (0.45 + forward_light * 0.18);
			float opacity = 1.0 - exp(-density * EXTINCTION * meters);
			scattering += lit * transmittance * opacity;
			transmittance *= 1.0 - opacity;
		}
	}
	float opacity = 1.0 - transmittance;
	ALBEDO = scattering / max(opacity, 0.0001);
	ALPHA = opacity * (1.0 - smoothstep(11000.0, MAX_DISTANCE, near_t));
}
