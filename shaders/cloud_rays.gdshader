shader_type canvas_item;
// God rays: follows each view ray through the hazy air and finds how much of it the sun reaches.
// Red is the sunlit share of the haze, green is how far the ray went in km.
// cloud_composite.gdshader turns that into light, cut short where a surface is closer.
render_mode unshaded, blend_disabled;

#include "res://shaders/clouds.gdshaderinc"
#include "res://shaders/cloud_shadow_map.gdshaderinc"

uniform sampler2D history : repeat_disable, filter_linear;
uniform sampler2D clouds : repeat_disable, filter_linear; // Last frame's march.
uniform vec3 eye;
uniform mat3 view_basis;
uniform vec2 view_slope;
uniform vec3 last_eye;
uniform mat3 last_basis;
uniform vec2 last_slope;
uniform float frame;
uniform float history_weight;
uniform int steps = 16;

vec2 reproject(vec3 ray, float distance_m) {
	vec3 local = (eye + ray * distance_m - last_eye) * last_basis;
	if (local.z >= -0.001) {
		return vec2(-1.0);
	}
	vec2 ndc = local.xy / (-local.z * last_slope);
	return vec2(ndc.x, -ndc.y) * 0.5 + 0.5;
}

void fragment() {
	vec2 ndc = UV * 2.0 - 1.0;
	vec3 ray = normalize(view_basis * vec3(ndc.x * view_slope.x, -ndc.y * view_slope.y, -1.0));
	float near = cloud_haze_start(eye, ray);
	float far = CLOUD_RAY_RANGE;
	// The air above the layer is always sunlit, and the sea ends every ray that points down.
	if (ray.y > 0.0) {
		far = min(far, max(CLOUD_TOP - eye.y, 0.0) / max(ray.y, 0.00001));
	} else {
		far = min(far, max(eye.y, 0.0) / max(-ray.y, 0.00001));
	}
	// Stop at the cloud, which hides the air behind it.
	vec4 cloud = textureLod(clouds, clamp(reproject(ray, CLOUD_RAY_RANGE), 0.0, 1.0), 0.0);
	float opacity = 1.0 - cloud.a;
	if (opacity > 0.01) {
		far = mix(far, min(far, cloud.b * 1000.0 / opacity), opacity);
	}
	far = max(far, near + 1.0);

	float dither = fract(texelFetch(cloud_weather, ivec2(FRAGCOORD.xy) % 64, 0).b + frame * 0.618034);
	float stride = (far - near) / float(steps);
	float lit = 0.0;
	float total = 0.0;
	for (int i = 0; i < steps; i++) {
		float t = near + stride * (float(i) + dither);
		vec3 point = eye + ray * t;
		float haze = exp(-t * CLOUD_HAZE);
		float sun = point.y < CLOUD_BOTTOM ? cloud_shadow(point) : cloud_sunlight_steps(point, 4, dither);
		lit += haze * smoothstep(0.08, 0.75, sun); // Firmer edges, or neighboring shafts melt together.
		total += haze;
	}
	vec2 current = vec2(lit / max(total, 0.0001), far * 0.001);

	vec2 last_uv = reproject(ray, near + (far - near) * 0.4);
	float weight = history_weight;
	if (any(lessThan(last_uv, vec2(0.0))) || any(greaterThan(last_uv, vec2(1.0)))) {
		weight = 0.0;
	}
	COLOR = vec4(mix(current, textureLod(history, last_uv, 0.0).rg, weight), 0.0, 1.0);
}
