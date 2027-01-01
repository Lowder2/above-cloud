shader_type spatial;
// Condensation in a hard turn: a torn sheet over both wings and a vortex off each wing root.
// Marched inside a box in the jet's own space, with +Z aft. glb_jet_model.gd sets the wing.
render_mode unshaded, blend_premul_alpha, cull_front, depth_draw_never, depth_test_disabled, shadows_disabled, fog_disabled;

#include "res://shaders/clouds.gdshaderinc"

uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
uniform vec3 root; // Where the wing leaves the body, on the right side.
uniform vec3 tip;
uniform vec3 box_from;
uniform vec3 box_to;
uniform float level = 0.0;
uniform float flow = 0.0; // Meters of air passed, for the noise.

const int STEPS = 22;

varying vec3 at;
varying flat vec3 eye;
varying flat vec3 sun;
varying flat vec2 light; // Sun after clouds, visibility through cloud.

void vertex() {
	at = VERTEX;
	mat3 to_local = transpose(mat3(MODEL_MATRIX)); // The jet is never scaled in flight.
	eye = to_local * (CAMERA_POSITION_WORLD - MODEL_MATRIX[3].xyz);
	sun = to_local * cloud_sun;
	light = vec2(cloud_sunlight(MODEL_MATRIX[3].xyz), cloud_veil(CAMERA_POSITION_WORLD, MODEL_MATRIX[3].xyz));
}

float vapor(vec3 p, out float height) {
	float x = abs(p.x);
	float span = (x - root.x * 0.55) / (tip.x - root.x * 0.55);
	// Low pressure forms the sheet just behind the leading edge and it tears up past the wing.
	float behind = p.z - mix(root.z, tip.z, span) + 0.5;
	float reach = mix(7.6, 3.4, clamp(span, 0.0, 1.0)) * mix(0.6, 1.0, level);
	float deep = mix(1.9, 0.8, clamp(span, 0.0, 1.0)) * smoothstep(0.0, 1.6, behind) * mix(0.55, 1.0, level);
	height = (p.y - mix(root.y, tip.y, span)) / max(deep, 0.05);
	float sheet = smoothstep(-0.05, 0.12, span) * (1.0 - smoothstep(0.80, 1.04, span))
			* smoothstep(0.0, 0.8, behind) * (1.0 - smoothstep(0.35, 1.0, behind / reach))
			* smoothstep(-0.25, 0.15, height) * (1.0 - smoothstep(0.35, 1.0, height));
	// The root vortex starts ahead of the wing, then swells and lifts as it trails off.
	float run = p.z - root.z + 2.4;
	float width = 0.22 + 0.075 * max(run, 0.0);
	vec2 off = vec2(x - root.x - 0.05 * run, p.y - root.y - 0.18 - 0.06 * run) / width;
	float vortex = exp(-dot(off, off) * 1.6) * smoothstep(0.0, 1.5, run) * (1.0 - smoothstep(6.0, 12.5, run)) * 1.15;
	return max(sheet, vortex);
}

void fragment() {
	vec3 ray = normalize(at - eye);
	vec3 a = (box_from - eye) / ray;
	vec3 b = (box_to - eye) / ray;
	vec3 lo = min(a, b);
	vec3 hi = max(a, b);
	float start = max(max(lo.x, max(lo.y, lo.z)), 0.3);
	float end = min(hi.x, min(hi.y, hi.z));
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
	float dither = texelFetch(cloud_weather, ivec2(FRAGCOORD.xy) % 64, 0).b;
	float glow = 0.55 + 0.45 * pow(max(dot(ray, sun), 0.0), 4.0);
	vec3 color = vec3(0.0);
	float clear = 1.0;
	for (int i = 0; i < STEPS; i++) {
		vec3 p = eye + ray * (start + stride * (float(i) + dither));
		float height;
		float shape = vapor(p, height);
		if (shape <= 0.01) {
			continue;
		}
		// Streaks run with the airflow. Slow gusts make the whole cloud pulse.
		vec3 air = p - vec3(0.0, 0.0, flow);
		float noise = textureLod(cloud_detail, air * vec3(1.0, 1.0, 0.42) / 8.5, 0.0).r * 0.62
				+ textureLod(cloud_detail, air.zxy * vec3(0.55, 1.0, 1.0) / 3.1, 0.0).r * 0.38;
		float gust = textureLod(cloud_shape, vec3(p.x * 0.01, 0.37, air.z / 70.0), 0.0).r;
		float density = smoothstep(0.0, 0.55, shape * mix(0.75, 1.15, gust) * (0.35 + 0.85 * level) - (1.0 - noise) * mix(0.75, 0.46, level));
		float absorbed = clear * (1.0 - exp(-density * 2.5 * stride));
		float lit = clamp(0.45 + 0.4 * height + (noise - 0.5) * 0.8, 0.0, 1.0);
		color += (vec3(1.0, 0.95, 0.88) * air_sun * light.x * lit * glow + vec3(0.36, 0.44, 0.55) * air_sky * (0.6 + 0.4 * lit)) * absorbed;
		clear -= absorbed;
	}
	float shown = light.y * 0.86;
	ALBEDO = color * shown;
	ALPHA = (1.0 - clear) * shown;
}
