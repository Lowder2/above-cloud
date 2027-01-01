shader_type spatial;
// Lays the marched clouds, their shadows and the god rays over the opaque scene. It must draw before every
// transparent effect. Those have no depth to test, so they fade themselves with cloud_veil().
render_mode unshaded, blend_premul_alpha, cull_disabled, depth_draw_never, fog_disabled, shadows_disabled;

#include "res://shaders/clouds.gdshaderinc"
#include "res://shaders/cloud_shadow_map.gdshaderinc"

uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
uniform sampler2D cloud_buffer : repeat_disable, filter_linear;
uniform sampler2D ray_buffer : repeat_disable, filter_linear;
uniform vec3 ray_color : source_color = vec3(1.0, 0.92, 0.76);
uniform float ray_energy = 0.0; // Brightness of sunlit air. 0 turns god rays off.
uniform float ray_shade = 0.42; // How much shaded air darkens what is behind it.
uniform vec3 sun_color : source_color = vec3(1.0, 0.93, 0.83);
uniform vec3 sky_color : source_color = vec3(0.60, 0.71, 0.87);
uniform vec3 haze_color : source_color = vec3(0.66, 0.77, 0.89);
uniform vec3 sun_light = vec3(1.0); // Compared to full day.
uniform vec3 sky_light = vec3(1.0);
uniform float sun_energy = 0.62;
uniform float sky_energy = 0.62;
uniform float haze_density = 0.000034;
uniform float shadow_strength = 0.45;
uniform float shadow_haze = 0.00011;

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

float view_distance(vec2 uv, mat4 inverse_projection) {
	float depth = textureLod(scene_depth, uv, 0.0).x;
	if (depth <= 0.0) {
		return 1.0e6;
	}
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec4 view = inverse_projection * vec4(vec3(uv, depth) * 2.0 - 1.0, 1.0);
#else
	vec4 view = inverse_projection * vec4(uv * 2.0 - 1.0, depth, 1.0);
#endif
	return length(view.xyz / view.w);
}

// Fraction of direct sun reaching a surface.
float sunlight(vec3 point) {
	if (point.y >= CLOUD_TOP) {
		return 1.0;
	}
	if (point.y > CLOUD_BOTTOM) {
		// Only aircraft get this high, so the few pixels can afford their own march.
		return cloud_sunlight(point);
	}
	return cloud_shadow(point);
}

void fragment() {
	vec4 view = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, 0.5, 1.0);
	vec3 view_ray = normalize(view.xyz / view.w);
	vec3 ray = mat3(INV_VIEW_MATRIX) * view_ray;
	vec3 eye = INV_VIEW_MATRIX[3].xyz;
	vec2 pixel = 1.0 / VIEWPORT_SIZE;

	float surface = view_distance(SCREEN_UV, INV_PROJECTION_MATRIX);
	float nearest = min(surface, min(
			min(view_distance(SCREEN_UV + vec2(pixel.x, 0.0), INV_PROJECTION_MATRIX), view_distance(SCREEN_UV - vec2(pixel.x, 0.0), INV_PROJECTION_MATRIX)),
			min(view_distance(SCREEN_UV + vec2(0.0, pixel.y), INV_PROJECTION_MATRIX), view_distance(SCREEN_UV - vec2(0.0, pixel.y), INV_PROJECTION_MATRIX))));

	vec4 cloud = textureLod(cloud_buffer, SCREEN_UV, 0.0);
	float opacity = 1.0 - cloud.a;
	float cloud_distance = cloud.b * 1000.0 / max(opacity, 0.0001);
	vec2 low = cloud_slab(eye, ray);
	vec2 high = high_cloud_slab(eye, ray);
	float reach = max(low.y > low.x ? low.y : 0.0, high.y > high.x ? high.y : 0.0);

	// The buffer holds all cloud along the ray. An aircraft among it only sits behind part of that.
	float share = 1.0;
	DEPTH = 1.0;
	if (nearest < reach && opacity > 0.0) {
		float veil = cloud_veil(eye, eye + ray * nearest);
		if (veil > 0.9 && surface > nearest * 1.5) {
			// Outline pixel: fill only the MSAA samples that lie behind the aircraft.
			vec4 clip = PROJECTION_MATRIX * vec4(view_ray * nearest * 1.05, 1.0);
			DEPTH = clip.z / clip.w;
		} else if (surface < reach) {
			share = clamp((1.0 - veil) / opacity, 0.0, 1.0);
			cloud_distance = min(cloud_distance, surface);
		}
	}

	vec3 color = sun_color * sun_light * sun_energy * cloud.r + sky_color * sky_light * sky_energy * cloud.g;
	color = mix(haze_color * sky_light * opacity, color, exp(-cloud_distance * haze_density));

	float shade = 1.0;
	float sun_share = dot(sun_light, vec3(0.333));
	sun_share = min(2.0 * sun_share / (sun_share + dot(sky_light, vec3(0.333)) + 0.0001), 1.0);
	if (surface < 1.0e5 && sun_share > 0.0) {
		shade = 1.0 - (1.0 - sunlight(eye + ray * surface)) * shadow_strength * sun_share * exp(-surface * shadow_haze);
	}

	vec3 rays = vec3(0.0);
	float clear = 1.0;
	if (ray_energy > 0.0 && sun_share > 0.0) {
		vec2 air = textureLod(ray_buffer, SCREEN_UV, 0.0).rg;
		float haze = exp(-cloud_haze_start(eye, ray) * CLOUD_HAZE) - exp(-min(air.g * 1000.0, surface) * CLOUD_HAZE);
		haze = max(haze, 0.0);
		// Haze scatters mostly forwards, so shafts are brightest towards the sun.
		float cosine = dot(ray, cloud_sun);
		float phase = 0.03 + 0.36 / pow(1.36 - 1.2 * cosine, 1.5);
		// The sky and fog already hold the glow of evenly lit air, so only broken light adds much.
		rays = ray_color * sun_light * (air.r * (1.0 - 0.85 * air.r) * haze * phase * ray_energy);
		// Lit haze also covers what is behind it. Adding light alone turns blue sky lavender.
		clear = (1.0 - (1.0 - air.r) * haze * ray_shade * sun_share) * exp(-rays.r * 0.8);
	}
	ALBEDO = color * share * clear + rays;
	ALPHA = 1.0 - (1.0 - opacity * share) * shade * clear;
}
