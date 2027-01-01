// The cloud layer's shape, shared by the march, its shadows and every effect that
// can fly into it. cloud_volume.gd sets the globals and repeats cloud_density() on the CPU.
global uniform sampler3D cloud_shape : repeat_enable, filter_linear;
global uniform sampler3D cloud_detail : repeat_enable, filter_linear;
global uniform sampler2D cloud_weather : repeat_enable, filter_linear;
global uniform vec3 cloud_drift;
global uniform vec3 cloud_sun; // Unit vector towards the sun.
global uniform float cloud_amount; // 0 when the scene has no clouds.
global uniform vec3 cloud_cover; // Where the weather map starts and finishes a cloud, and how tall they get.
global uniform vec3 air_sun; // Direct light and sky light compared to full day, for smoke and vapor.
global uniform vec3 air_sky;

const float CLOUD_BOTTOM = 1350.0;
const float CLOUD_TOP = 3100.0;
const float CLOUD_WEATHER_TILE = 34000.0;
const float CLOUD_SHAPE_TILE = 5600.0;
const float CLOUD_DETAIL_TILE = 780.0;
const float CLOUD_RANGE = 36000.0; // Nothing is drawn beyond this.
const float CLOUD_EXTINCTION = 0.034; // Per meter at full density.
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

float cloud_density(vec3 point) {
	float height;
	float base = cloud_base(point, vec3(0.0), height);
	if (base <= 0.0) {
		return 0.0;
	}
	return smoothstep(0.0, 0.34, cloud_erode(point, base, height, 1.0, 0.0));
}

// Distances at which a ray enters and leaves the layer. Empty when y <= x.
vec2 cloud_slab(vec3 eye, vec3 ray) {
	float slope = abs(ray.y) < 0.00001 ? 0.00001 : ray.y;
	vec2 hits = (vec2(CLOUD_BOTTOM, CLOUD_TOP) - eye.y) / slope;
	return clamp(vec2(min(hits.x, hits.y), max(hits.x, hits.y)), 0.0, CLOUD_RANGE);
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
	vec2 slab = cloud_slab(eye, ray);
	slab.y = min(slab.y, far);
	if (cloud_amount <= 0.0 || slab.y <= slab.x) {
		return 1.0;
	}
	const int STEPS = 10;
	float stride = (slab.y - slab.x) / float(STEPS);
	float depth = 0.0;
	for (int i = 0; i < STEPS; i++) {
		depth += cloud_density(eye + ray * (slab.x + stride * (float(i) + 0.5)));
	}
	return exp(-depth * stride * CLOUD_EXTINCTION);
}
