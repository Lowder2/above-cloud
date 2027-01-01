shader_type spatial;
// One stretched puff of smoke per instance, marched as a small volume so the trail has depth
// from every angle. missile_trail.gd places the puffs once and everything after that happens here.
// The basis holds the puff's half axis and its drift. INSTANCE_CUSTOM is birth time and seed.
render_mode unshaded, blend_premul_alpha, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled, skip_vertex_transform;

#include "res://shaders/clouds.gdshaderinc"

uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
uniform float now;
uniform float lifetime = 4.0;
uniform vec2 radius = vec2(1.5, 16.0); // At birth and at the end.
uniform float rise = 5.0;
uniform float thickness = 3.0;
uniform vec3 albedo = vec3(0.60, 0.59, 0.58);
uniform float heat_time = 0.07; // Seconds the smoke keeps glowing.
uniform vec2 near_fade = vec2(10.0, 110.0); // Keeps the launching pilot's view clear.

const int STEPS = 5;
const vec3 SUN = vec3(1.0, 0.92, 0.80);
const vec3 SKY = vec3(0.32, 0.41, 0.54);
const vec3 HAZE = vec3(0.39, 0.55, 0.77);

varying vec3 world;
varying flat vec3 center;
varying flat vec3 axis;
varying flat vec4 shape; // Radius, half length, age, opacity.
varying flat vec2 light; // Sun after clouds, heat.

void vertex() {
	float half_length = length(MODEL_MATRIX[0].xyz);
	float seconds = now - INSTANCE_CUSTOM.x;
	float age = seconds / lifetime;
	if (half_length <= 0.0 || age < 0.0 || age >= 1.0) {
		VERTEX = vec3(0.0, 0.0, 1.0); // Behind the camera.
	} else {
		vec3 eye = CAMERA_POSITION_WORLD;
		axis = MODEL_MATRIX[0].xyz / half_length;
		float r = mix(radius.x, radius.y, pow(age, 0.45)) * mix(0.78, 1.25, INSTANCE_CUSTOM.y);
		float reach = half_length * 1.5 + r * 0.9;
		center = MODEL_MATRIX[3].xyz + MODEL_MATRIX[1].xyz * (1.0 - exp(-seconds * 1.4)) + vec3(0.0, rise * age * age, 0.0);
		float range = length(center - eye);
		vec3 view = (center - eye) / max(range, 0.01);
		vec3 across = cross(axis, view);
		across = length(across) < 0.001 ? INV_VIEW_MATRIX[0].xyz : normalize(across);
		vec3 up = cross(view, across);
		float along = dot(axis, view);
		float tall = sqrt(mix(reach * reach, r * r, along * along));
		float deep = sqrt(mix(r * r, reach * reach, along * along));
		world = center + (across * VERTEX.x * r + up * VERTEX.y * tall) * 1.1;
		// Test depth at the front of the puff. The fragment stops at whatever is inside it.
		world = eye + (world - eye) * max(range - deep, 0.6) / max(range, 0.6);
		float opacity = pow(1.0 - age, 1.15) * smoothstep(near_fade.x, near_fade.y, range) * (1.0 - smoothstep(4000.0, 7500.0, range));
		// Older puffs are wider than their spacing, so more of them overlap.
		opacity *= 2.0 * half_length / reach * cloud_veil(eye, center);
		shape = vec4(r, reach, age, opacity);
		light = vec2(cloud_sunlight(center), heat_time > 0.0 ? exp(-seconds / heat_time) : 0.0);
		VERTEX = (VIEW_MATRIX * vec4(world, 1.0)).xyz;
	}
}

// Maps the stretched puff onto a unit sphere.
vec3 unit(vec3 v) {
	return v / shape.x + axis * dot(v, axis) * (1.0 / shape.y - 1.0 / shape.x);
}

void fragment() {
	vec3 eye = CAMERA_POSITION_WORLD;
	vec3 ray = normalize(world - eye);
	vec3 from = unit(eye - center);
	vec3 heading = unit(ray);
	float a = dot(heading, heading);
	float b = dot(from, heading);
	float discriminant = b * b - a * (dot(from, from) - 1.0);
	if (discriminant <= 0.0 || shape.w <= 0.002) {
		discard;
	}
	float spread = sqrt(discriminant);
	float start = max((-b - spread) / a, 0.0);
	float end = (-b + spread) / a;
	float depth = textureLod(scene_depth, SCREEN_UV, 0.0).x;
	if (depth > 0.0) {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
		vec4 solid = INV_PROJECTION_MATRIX * vec4(vec3(SCREEN_UV, depth) * 2.0 - 1.0, 1.0);
#else
		vec4 solid = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
#endif
		end = min(end, length(solid.xyz / solid.w));
	}
	if (end <= start) {
		discard;
	}

	float stride = (end - start) / float(STEPS);
	float density_scale = thickness / shape.x * shape.w;
	float erosion = mix(0.60, 1.05, shape.z);
	vec3 sunward = normalize(unit(cloud_sun));
	float forward = pow(max(dot(ray, cloud_sun), 0.0), 5.0);
	vec3 color = vec3(0.0);
	float clear = 1.0;
	for (int i = 0; i < STEPS; i++) {
		float t = start + stride * (float(i) + 0.5);
		vec3 p = from + heading * t;
		// The noise stays put in the world, so neighboring puffs join into one body of smoke.
		vec3 grain = eye + ray * t - vec3(0.0, now * 1.3, 0.0);
		float noise = textureLod(cloud_detail, grain / 27.0, 0.0).r * 0.5 + textureLod(cloud_detail, grain.zxy / 71.0, 0.0).r * 0.5;
		float density = smoothstep(0.0, 0.5, 1.0 - dot(p, p) - (1.0 - noise) * erosion);
		float absorbed = clear * (1.0 - exp(-density * density_scale * stride));
		float lit = clamp(0.42 + 0.5 * dot(p, sunward) + (noise - 0.5) * 0.9, 0.0, 1.0);
		color += (SUN * air_sun * light.x * (lit * 0.72 + forward * 0.35) + SKY * air_sky * (0.45 + 0.4 * lit)) * absorbed;
		clear -= absorbed;
	}
	float opacity = 1.0 - clear;
	color = color * albedo + vec3(3.4, 1.15, 0.22) * light.y * opacity;
	// Scene fog ignores opacity in this blend mode and would draw a halo around every puff.
	ALBEDO = mix(HAZE * air_sky * opacity, color, exp(-start * 0.00014));
	ALPHA = opacity;
}
