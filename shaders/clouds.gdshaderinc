// The shape of both cloud layers, shared by the march, its shadows and every effect that
// can fly into it. cloud_volume.gd sets the globals and repeats cloud_density() on the CPU.
global uniform sampler3D cloud_shape : repeat_enable, filter_linear;
global uniform sampler3D cloud_detail : repeat_enable, filter_linear;
global uniform sampler2D cloud_weather : repeat_enable, filter_linear;
global uniform vec3 cloud_drift;
global uniform vec3 cloud_sun; // Unit vector towards the sun.
global uniform float cloud_amount; // 0 when the scene has no clouds.
global uniform vec3 cloud_cover; // Where the weather map starts and finishes a cloud, and how tall they get.
global uniform float cloud_high; // Share of the sky under high cloud.
global uniform vec3 air_sun; // Direct light and sky light compared to full day, for smoke and vapor.
global uniform vec3 air_sky;

const float CLOUD_BOTTOM = 1350.0;
const float CLOUD_TOP = 3100.0;
const float CLOUD_WEATHER_TILE = 34000.0;
const float CLOUD_SHAPE_TILE = 5600.0;
const float CLOUD_DETAIL_TILE = 780.0;
const float CLOUD_RANGE = 36000.0; // Nothing is drawn beyond this, seen from below the tops.
const float CLOUD_RANGE_ALOFT = 60000.0; // From high up the eye reaches farther, over shorter paths through the layer.
const float CLOUD_EXTINCTION = 0.034; // Per meter at full density.
// The second layer: thin streaks of ice, far above the first.
const float HIGH_BOTTOM = 8600.0;
const float HIGH_TOP = 9800.0;
const float HIGH_RANGE = 90000.0;
const float HIGH_DENSITY = 0.045; // Of the thickest streaks, compared to low cloud.
const float HIGH_WEATHER_TILE = 71000.0;
const vec2 HIGH_STREAK = vec2(27000.0, 4300.0); // Size of the noise along the wind and across it.
const vec2 HIGH_FIBER = vec2(6400.0, 830.0);
const vec2 HIGH_THREAD = vec2(2300.0, 290.0);
const vec2 HIGH_WIND = vec2(0.8725, 0.4886); // The direction of WIND in cloud_volume.gd.
const float HIGH_DRIFT = 4.0; // How much faster the wind is up there.
const float CLOUD_RAY_RANGE = 15000.0; // How far god rays are followed.
const float CLOUD_HAZE = 0.00030; // Share of light the lit air scatters per meter.

float cloud_remap(float value, float low) {
	return clamp((value - low) / max(1.0 - low, 0.001), 0.0, 1.0);
}

// Billows before their edges are eroded. height runs from 0 at the base to 1 at this cloud's top.
// offset is in shape voxels. Varying it per frame hides the creases between them.
float cloud_base(vec3 point, vec3 offset, out float height) {
	height = (point.y - CLOUD_BOTTOM) / (CLOUD_TOP - CLOUD_BOTTOM);
	if (height <= 0.0 || height >= 1.0) {
		return 0.0;
	}
	vec3 p = point - cloud_drift;
	vec2 weather = textureLod(cloud_weather, p.xz / CLOUD_WEATHER_TILE, 0.0).rg;
	float coverage = smoothstep(cloud_cover.x, cloud_cover.y, weather.r) * cloud_amount;
	height /= mix(0.30, 1.0, weather.g * coverage) * cloud_cover.z;
	if (coverage <= 0.0 || height >= 1.0) {
		return 0.0;
	}
	// Flat bases and domed tops: the higher the point, the denser the billow must be.
	float dome = coverage * (1.0 - height * height) * smoothstep(0.0, 0.07, height);
	float shape = textureLod(cloud_shape, p / CLOUD_SHAPE_TILE + offset / 128.0, 0.0).r;
	return clamp((shape - 1.0 + dome * 0.95) * 1.9, 0.0, 1.0);
}

// fine adds a second, smaller octave for clouds close to the camera.
float cloud_erode(vec3 point, float base, float height, float strength, float fine) {
	vec3 uv = (point - cloud_drift) / CLOUD_DETAIL_TILE;
	float detail = textureLod(cloud_detail, uv, 0.0).r;
	if (fine > 0.0) {
		detail = clamp(detail + (textureLod(cloud_detail, uv.zxy * 4.7, 0.0).r - 0.5) * 0.55 * fine, 0.0, 1.0);
	}
	// Wisps hang below, cauliflower bulges on top.
	float bite = mix(detail, 1.0 - detail, smoothstep(0.05, 0.35, height));
	return cloud_remap(base, bite * 0.52 * strength);
}

// Streaks along the wind that trail behind as they sink. No part of them is thick.
float high_cloud_density(vec3 point) {
	float height = (point.y - HIGH_BOTTOM) / (HIGH_TOP - HIGH_BOTTOM);
	if (height <= 0.0 || height >= 1.0 || cloud_high <= 0.0) {
		return 0.0;
	}
	vec2 p = point.xz - cloud_drift.xz * HIGH_DRIFT;
	vec2 weather = textureLod(cloud_weather, p / HIGH_WEATHER_TILE, 0.0).rg;
	float coverage = smoothstep(0.82 - cloud_high, 1.32 - cloud_high, weather.r) * cloud_amount;
	if (coverage <= 0.0) {
		return 0.0;
	}
	float along = dot(p, HIGH_WIND) + height * 1900.0;
	float across = dot(p, vec2(-HIGH_WIND.y, HIGH_WIND.x)) + weather.g * 2600.0;
	// Three sizes of noise add up to the cloud. The finer ones are skipped where they cannot fill it.
	float body = coverage - 1.18;
	body += textureLod(cloud_shape, vec3(along / HIGH_STREAK.x, height * 0.11, across / HIGH_STREAK.y), 0.0).r * 0.55;
	if (body <= -0.78) {
		return 0.0;
	}
	body += textureLod(cloud_detail, vec3(along / HIGH_FIBER.x, height * 0.35, across / HIGH_FIBER.y), 0.0).r * 0.50;
	if (body <= -0.28) {
		return 0.0;
	}
	body += textureLod(cloud_detail, vec3(along / HIGH_THREAD.x, height * 0.9, across / HIGH_THREAD.y), 0.0).r * 0.28;
	body = clamp(body, 0.0, 1.0);
	return body * body * smoothstep(0.0, 0.4, height) * (1.0 - smoothstep(0.5, 1.0, height)) * HIGH_DENSITY;
}

float low_cloud_density(vec3 point) {
	float height;
	float base = cloud_base(point, vec3(0.0), height);
	if (base <= 0.0) {
		return 0.0;
	}
	return smoothstep(0.0, 0.34, cloud_erode(point, base, height, 1.0, 0.0));
}

// Both layers.
float cloud_density(vec3 point) {
	return point.y > CLOUD_TOP ? high_cloud_density(point) : low_cloud_density(point);
}

// How far low cloud is drawn.
float cloud_range(float eye_height) {
	return mix(CLOUD_RANGE, CLOUD_RANGE_ALOFT, smoothstep(CLOUD_TOP, 10000.0, eye_height));
}

vec2 cloud_span(vec3 eye, vec3 ray, vec2 heights, float range) {
	float slope = abs(ray.y) < 0.00001 ? 0.00001 : ray.y;
	vec2 hits = (heights - eye.y) / slope;
	return clamp(vec2(min(hits.x, hits.y), max(hits.x, hits.y)), 0.0, range);
}

// Distances at which a ray enters and leaves the low layer. Empty when y <= x.
vec2 cloud_slab(vec3 eye, vec3 ray) {
	return cloud_span(eye, ray, vec2(CLOUD_BOTTOM, CLOUD_TOP), cloud_range(eye.y));
}

// The same for the high layer.
vec2 high_cloud_slab(vec3 eye, vec3 ray) {
	return cloud_span(eye, ray, vec2(HIGH_BOTTOM, HIGH_TOP), HIGH_RANGE);
}

// Where a ray enters the hazy air that god rays cross: at the camera, or at the top of the layer.
float cloud_haze_start(vec3 eye, vec3 ray) {
	if (eye.y <= CLOUD_TOP) {
		return 0.0;
	}
	return ray.y < 0.0 ? min((eye.y - CLOUD_TOP) / max(-ray.y, 0.00001), CLOUD_RAY_RANGE) : CLOUD_RAY_RANGE;
}

// Direct sun left at a point after the cloud above it. dither shifts the samples within their steps.
float cloud_sunlight_steps(vec3 point, int steps, float dither) {
	vec2 slab = cloud_slab(point, cloud_sun);
	if (cloud_amount <= 0.0 || slab.y <= slab.x) {
		return 1.0;
	}
	float stride = (slab.y - slab.x) / float(steps);
	float depth = 0.0;
	for (int i = 0; i < steps; i++) {
		float height;
		depth += smoothstep(0.0, 0.45, cloud_base(point + cloud_sun * (slab.x + stride * (float(i) + dither)), vec3(0.0), height));
	}
	return exp(-depth * stride * CLOUD_EXTINCTION * 0.22);
}

// Use it sparingly.
float cloud_sunlight(vec3 point) {
	return cloud_sunlight_steps(point, 8, 0.5);
}

// Light that survives between two points. Cheap enough to call per vertex.
float cloud_veil(vec3 eye, vec3 point) {
	vec3 path = point - eye;
	float far = length(path);
	vec3 ray = path / max(far, 0.001);
	if (cloud_amount <= 0.0) {
		return 1.0;
	}
	float depth = 0.0;
	vec2 slab = cloud_slab(eye, ray);
	slab.y = min(slab.y, far);
	if (slab.y > slab.x) {
		const int STEPS = 10;
		float stride = (slab.y - slab.x) / float(STEPS);
		for (int i = 0; i < STEPS; i++) {
			depth += low_cloud_density(eye + ray * (slab.x + stride * (float(i) + 0.5))) * stride;
		}
	}
	slab = high_cloud_slab(eye, ray);
	slab.y = min(slab.y, far);
	if (slab.y > slab.x) {
		const int HIGH_STEPS = 5;
		float stride = (slab.y - slab.x) / float(HIGH_STEPS);
		for (int i = 0; i < HIGH_STEPS; i++) {
			depth += high_cloud_density(eye + ray * (slab.x + stride * (float(i) + 0.5))) * stride;
		}
	}
	return exp(-depth * CLOUD_EXTINCTION);
}
