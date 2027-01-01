shader_type canvas_item;
// Marches the clouds into a small buffer and blends it with the reprojected last frame.
// Red is sunlight, green is skylight, blue is distance in km weighted by opacity,
// alpha is transmittance. cloud_composite.gdshader adds the colors.
render_mode unshaded, blend_disabled;

#include "res://shaders/clouds.gdshaderinc"

const float FADE_START = 0.61; // Share of the range at which low cloud begins to fade out.

const float SEARCH = 2.3; // Clear air is crossed in steps this much longer.

uniform sampler2D history : repeat_disable, filter_linear;
uniform vec3 eye;
uniform mat3 view_basis;
uniform vec2 view_slope; // Tangent of half the field of view, per axis.
uniform vec3 last_eye;
uniform mat3 last_basis;
uniform vec2 last_slope;
uniform vec2 pixel_size;
uniform vec2 subpixel; // Moves the sample within a pixel each frame.
uniform float frame;
uniform float history_weight;
uniform float stride_scale = 1.0;
uniform int max_steps = 96;
uniform int light_steps = 5;
uniform int high_steps = 12;

float henyey(float cosine, float g) {
	float g2 = g * g;
	return (1.0 - g2) / pow(1.0 + g2 - 2.0 * g * cosine, 1.5);
}

// Optical depth from a point towards the sun, sampled more widely further away.
float sun_depth(vec3 point, float dither, float blur) {
	float depth = 0.0;
	float near = 0.0;
	float far = 45.0;
	for (int i = 0; i < light_steps; i++) {
		float height;
		float base = cloud_base(point + cloud_sun * mix(near, far, dither), (fract(dither * vec3(23.0, 7.0, 41.0) + float(i) * 0.618034) - 0.5) * blur, height);
		depth += smoothstep(0.0, 0.45, base) * (far - near);
		near = far;
		far *= 2.3;
	}
	return depth * CLOUD_EXTINCTION;
}

vec4 march_low(vec3 ray, float dither) {
	vec2 slab = cloud_slab(eye, ray);
	if (slab.y <= slab.x) {
		return vec4(0.0, 0.0, 0.0, 1.0);
	}
	float cosine = dot(ray, cloud_sun);
	// Forward peak for the silver lining, a weak back lobe, then broader lobes for
	// light that has scattered several times.
	float phase_1 = mix(henyey(cosine, -0.22), henyey(cosine, 0.72), 0.55);
	float phase_2 = mix(henyey(cosine, -0.10), henyey(cosine, 0.35), 0.55);

	vec3 light = vec3(0.0); // Sun, sky, weighted distance.
	float transmittance = 1.0;
	float t = slab.x;
	bool searching = true;
	int misses = 0;
	float stride = (34.0 + t * 0.017) * stride_scale;
	t += stride * SEARCH * dither; // Cover the whole search step, or thin cloud shows up as streaks.
	for (int i = 0; i < max_steps; i++) {
		if (t >= slab.y || transmittance < 0.01) {
			break;
		}
		stride = (34.0 + t * 0.017) * stride_scale;
		vec3 point = eye + ray * t;
		float blur = smoothstep(600.0, 3000.0, t); // Up close it would only add grain.
		float height;
		float base = cloud_base(point, (fract(dither * vec3(17.0, 1.0, 31.0) + float(i) * 0.618034) - 0.5) * blur, height);
		if (base <= 0.0) {
			misses++;
			searching = searching || misses > 3;
			t += searching ? stride * SEARCH : stride;
			continue;
		}
		misses = 0;
		if (searching) {
			// Back up to the edge we stepped over.
			searching = false;
			t = max(t - stride * (SEARCH - 1.0), slab.x);
			continue;
		}
		float density = smoothstep(0.0, 0.34, cloud_erode(point, base, height,
				1.0 - smoothstep(9000.0, 20000.0, t), 1.0 - smoothstep(1500.0, 5000.0, t)));
		if (density > 0.002) {
			float depth = sun_depth(point, fract(dither + float(i) * 0.618034), blur);
			float sun = phase_1 * exp(-depth) + phase_2 * 0.52 * exp(-depth * 0.28) + 0.27 * exp(-depth * 0.06);
			// Thin edges have not gathered much scattered light yet, which outlines the billows.
			sun *= mix(1.0, 1.0 - exp(-density * 3.2 - depth), 0.55);
			float altitude = clamp((point.y - CLOUD_BOTTOM) / (CLOUD_TOP - CLOUD_BOTTOM), 0.0, 1.0);
			float sky = mix(0.56, 1.0, sqrt(altitude)) * mix(1.0, 0.58, density);
			float absorbed = transmittance * (1.0 - exp(-density * CLOUD_EXTINCTION * stride));
			light += vec3(sun, sky, t * 0.001) * absorbed;
			transmittance -= absorbed;
		}
		t += stride;
	}
	// Close the last 1% so thick cloud is fully opaque.
	float opacity = clamp((1.0 - transmittance) / 0.99, 0.0, 1.0);
	float distance_km = light.z / max(1.0 - transmittance, 0.0001);
	float range_km = cloud_range(eye.y) * 0.001;
	float fade = 1.0 - smoothstep(FADE_START * range_km, range_km, distance_km);
	return vec4(light * fade, 1.0 - opacity * fade);
}

// Streaks are wide and thin, so a few steps that grow with the distance will do. They light evenly
// enough to guess the cloud towards the sun from the height.
vec4 march_high(vec3 ray, vec2 slab, float dither) {
	float cosine = dot(ray, cloud_sun);
	float phase_1 = min(mix(henyey(cosine, -0.22), henyey(cosine, 0.72), 0.55), 3.0); // Or the sun would white out half the view.
	float phase_2 = mix(henyey(cosine, -0.10), henyey(cosine, 0.35), 0.55);
	const float NEAR = 500.0;
	float growth = pow((slab.y + NEAR) / (slab.x + NEAR), 1.0 / float(high_steps));
	float from = slab.x;
	vec3 light = vec3(0.0);
	float transmittance = 1.0;
	for (int i = 0; i < high_steps; i++) {
		float stride = (from + NEAR) * (growth - 1.0);
		float t = from + stride * dither;
		from += stride;
		vec3 point = eye + ray * t;
		float density = high_cloud_density(point);
		if (density <= 0.0) {
			continue;
		}
		float depth = density * CLOUD_EXTINCTION * (HIGH_TOP - point.y) * 0.5 / max(cloud_sun.y, 0.2);
		float sun = phase_1 * exp(-depth) + phase_2 * 0.52 * exp(-depth * 0.28) + 0.30 * exp(-depth * 0.06);
		float absorbed = transmittance * (1.0 - exp(-density * CLOUD_EXTINCTION * stride));
		absorbed *= 1.0 - smoothstep(HIGH_RANGE * 0.5, HIGH_RANGE, t);
		light += vec3(sun, 0.85, t * 0.001) * absorbed;
		transmittance -= absorbed;
	}
	return vec4(light, transmittance);
}

vec4 over(vec4 front, vec4 back) {
	return vec4(front.rgb + back.rgb * front.a, front.a * back.a);
}

vec4 march(vec3 ray, float dither) {
	vec4 low = march_low(ray, dither);
	vec2 slab = high_cloud_slab(eye, ray);
	bool above = eye.y > CLOUD_TOP; // Then high cloud comes first, if a ray meets both.
	if (slab.y <= slab.x || cloud_high * cloud_amount <= 0.0 || (!above && low.a < 0.01)) {
		return low;
	}
	vec4 high = march_high(ray, slab, dither);
	return above ? over(high, low) : over(low, high);
}

vec2 reproject(vec3 ray, float distance_m) {
	vec3 local = (eye + ray * distance_m - last_eye) * last_basis;
	if (local.z >= -0.001) {
		return vec2(-1.0);
	}
	vec2 ndc = local.xy / (-local.z * last_slope);
	return vec2(ndc.x, -ndc.y) * 0.5 + 0.5;
}

void fragment() {
	vec2 ndc = (UV + subpixel * pixel_size) * 2.0 - 1.0;
	vec3 ray = normalize(view_basis * vec3(ndc.x * view_slope.x, -ndc.y * view_slope.y, -1.0));
	// The weather map carries blue noise in its blue channel.
	float dither = fract(texelFetch(cloud_weather, ivec2(FRAGCOORD.xy) % 64, 0).b + frame * 0.618034);
	vec4 current = march(ray, dither);

	// Move the pixel center, not the jittered sample, so the picture stays put.
	ndc = UV * 2.0 - 1.0;
	ray = normalize(view_basis * vec3(ndc.x * view_slope.x, -ndc.y * view_slope.y, -1.0));
	float opacity = 1.0 - current.a;
	float weight = history_weight;
	float distance_m = CLOUD_RANGE;
	if (opacity > 0.02) {
		distance_m = current.b / opacity * 1000.0;
	} else {
		// Clear sample: follow whatever cloud was here instead.
		vec4 before = textureLod(history, clamp(reproject(ray, CLOUD_RANGE), 0.0, 1.0), 0.0);
		if (before.a < 0.98) {
			distance_m = before.b / (1.0 - before.a) * 1000.0;
		}
	}
	vec2 last_uv = reproject(ray, max(distance_m, 1.0));
	if (any(lessThan(last_uv, vec2(0.0))) || any(greaterThan(last_uv, vec2(1.0)))) {
		weight = 0.0;
	}
	// Close cloud changes quickly as it streams past the camera.
	weight *= mix(0.82, 1.0, smoothstep(100.0, 900.0, distance_m));
	COLOR = mix(current, textureLod(history, last_uv, 0.0), weight);
}
