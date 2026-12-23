shader_type sky;
render_mode use_half_res_pass;

uniform vec3 sun_direction = vec3(0.42, 0.46, -0.78);
uniform vec3 sun_color : source_color = vec3(1.0, 0.88, 0.72);
uniform vec3 zenith_color : source_color = vec3(0.16, 0.34, 0.66);
uniform vec3 horizon_color : source_color = vec3(0.68, 0.78, 0.88);
uniform vec3 haze_color : source_color = vec3(0.60, 0.70, 0.82);
uniform vec3 shadow_color : source_color = vec3(0.44, 0.50, 0.60);
uniform bool render_clouds = true;
uniform float cloud_coverage : hint_range(0.0, 1.0) = 0.52;
uniform float cloud_density : hint_range(0.0, 2.0) = 1.0;
uniform float cloud_bottom = 1350.0;
uniform float cloud_top = 3100.0;
uniform int cloud_steps : hint_range(8, 48) = 24;
uniform float wind_speed = 1.0;
uniform vec3 eye_position = vec3(0.0, 640.0, 0.0);
uniform float cloud_max_distance = 26000.0;

float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

float vnoise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float n000 = hash13(i);
	float n100 = hash13(i + vec3(1.0, 0.0, 0.0));
	float n010 = hash13(i + vec3(0.0, 1.0, 0.0));
	float n110 = hash13(i + vec3(1.0, 1.0, 0.0));
	float n001 = hash13(i + vec3(0.0, 0.0, 1.0));
	float n101 = hash13(i + vec3(1.0, 0.0, 1.0));
	float n011 = hash13(i + vec3(0.0, 1.0, 1.0));
	float n111 = hash13(i + vec3(1.0, 1.0, 1.0));
	return mix(mix(mix(n000, n100, f.x), mix(n010, n110, f.x), f.y),
			mix(mix(n001, n101, f.x), mix(n011, n111, f.x), f.y), f.z);
}

float fbm(vec3 p) {
	float value = 0.0;
	float amplitude = 0.5;
	for (int i = 0; i < 4; i++) {
		value += amplitude * vnoise(p);
		p = p * 2.03 + vec3(17.1, 9.2, 23.7);
		amplitude *= 0.5;
	}
	return value;
}

float fbm2(vec3 p) {
	float value = 0.0;
	float amplitude = 0.5;
	for (int i = 0; i < 2; i++) {
		value += amplitude * vnoise(p);
		p = p * 2.11 + vec3(11.7, 5.3, 19.1);
		amplitude *= 0.5;
	}
	return value;
}

float cloud_field(vec3 p) {
	if (p.y < cloud_bottom || p.y > cloud_top) {
		return 0.0;
	}
	float height_t = (p.y - cloud_bottom) / (cloud_top - cloud_bottom);
	vec3 wind = vec3(TIME * 3.1 * wind_speed, 0.0, TIME * 1.7 * wind_speed);
	float base = fbm((p + wind) * 0.00125);
	float detail = fbm2((p - wind * 1.4) * 0.0042);
	float coverage_cut = 1.0 - cloud_coverage;
	float shape = smoothstep(coverage_cut + 0.10, coverage_cut + 0.30, base + detail * 0.24);
	float profile = smoothstep(0.0, 0.16, height_t) * (1.0 - smoothstep(0.80, 1.0, height_t));
	return clamp(shape * profile * cloud_density, 0.0, 1.0);
}

// Fast soft self-shadowing: 2 steps using coarse noise only (massive speedup with similar look).
float cloud_shadow_sample(vec3 p) {
	if (p.y < cloud_bottom || p.y > cloud_top) {
		return 0.0;
	}
	float height_t = (p.y - cloud_bottom) / (cloud_top - cloud_bottom);
	vec3 wind = vec3(TIME * 3.1 * wind_speed, 0.0, TIME * 1.7 * wind_speed);
	float base = fbm2((p + wind) * 0.00125) * 1.33;
	float coverage_cut = 1.0 - cloud_coverage;
	float shape = smoothstep(coverage_cut + 0.08, coverage_cut + 0.32, base);
	float profile = smoothstep(0.0, 0.16, height_t) * (1.0 - smoothstep(0.80, 1.0, height_t));
	return clamp(shape * profile * cloud_density, 0.0, 1.0);
}

float sun_light(vec3 p, vec3 sun_dir) {
	float density = cloud_shadow_sample(p + sun_dir * 160.0) * 160.0;
	density += cloud_shadow_sample(p + sun_dir * 460.0) * 300.0;
	return exp(-density * 0.0020);
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	float up = dir.y;

	vec3 col = mix(horizon_color, zenith_color, pow(clamp(up, 0.0, 1.0), 0.52));
	col = mix(col, haze_color, smoothstep(0.06, -0.22, up));

	float sun_dot = max(dot(dir, normalize(sun_direction)), 0.0);
	col += sun_color * pow(sun_dot, 5.0) * 0.16;
	col += sun_color * smoothstep(0.9994, 0.9999, sun_dot) * 22.0;

	// Intersect the view ray with the cloud slab around the actual camera,
	// so the deck holds up while climbing, diving or flying inside it.
	float t_near = 0.0;
	float t_far = -1.0;
	if (abs(dir.y) < 0.0015) {
		if (eye_position.y > cloud_bottom && eye_position.y < cloud_top) {
			t_far = cloud_max_distance;
		}
	} else {
		float t_bottom = (cloud_bottom - eye_position.y) / dir.y;
		float t_top = (cloud_top - eye_position.y) / dir.y;
		t_near = max(min(t_bottom, t_top), 0.0);
		t_far = max(t_bottom, t_top);
	}

	if (render_clouds && t_far > t_near) {
		float span = min(t_far - t_near, cloud_max_distance);
		float step_size = max(span / float(cloud_steps), 55.0);
		float dither = hash13(dir * 137.1) * step_size * 0.75;
		float t = t_near + dither;
		float end_t = t_near + span;
		float transmittance = 1.0;
		vec3 scattered = vec3(0.0);
		vec3 sun_dir = normalize(sun_direction);
		for (int i = 0; i < 48; i++) {
			if (i >= cloud_steps || t >= end_t) {
				break;
			}
			vec3 p = eye_position + dir * t;
			float density = cloud_field(p);
			if (density > 0.008) {
				float light = sun_light(p, sun_dir);
				float powder = 1.0 - exp(-density * 10.0);
				vec3 lit = mix(shadow_color, sun_color, light);
				float height_t = clamp((p.y - cloud_bottom) / (cloud_top - cloud_bottom), 0.0, 1.0);
				lit += sun_color * light * height_t * 0.35;
				lit += zenith_color * 0.15;
				scattered += lit * density * transmittance * step_size * 0.0022 * powder;
				transmittance *= exp(-density * step_size * 0.0042);
				if (transmittance < 0.02) {
					break;
				}
			}
			t += step_size;
			step_size *= 1.15;
		}
		// The distance `reach` fade handles grazing/horizon artifacts; the old
		// horizon smoothstep zeroed every downward view (up < edge0 => 0).
		float reach = clamp(1.0 - smoothstep(cloud_max_distance * 0.45, cloud_max_distance, t_near + span * 0.5), 0.0, 1.0);
		float blend = clamp(1.0 - transmittance, 0.0, 1.0) * reach;
		col = mix(col, scattered + col * transmittance, blend);
	}
	COLOR = col;
}
