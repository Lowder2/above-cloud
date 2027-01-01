// Two sprites per jet that never shrink below a few pixels: the glow of the engine and
// the flash of a wing catching the sun. The quads sit at z = 0 and z = 1.
#include "res://shaders/clouds.gdshaderinc"
#include "res://shaders/jet_presence.gdshaderinc"

uniform vec3 exhaust = vec3(0.0, 0.0, 6.0);

const float REACH = 6500.0;
const float GLOW_RADIUS = 1.1; // Metres.
const float GLOW_PIXELS = 6.5; // On a 1080p screen, halo included.
const float GLINT_RADIUS = 7.0;
const float GLINT_PIXELS = 20.0;

// Returns the corner in view space and the strength. pose turns the jet's space to the world.
vec4 spark_corner(vec3 corner, mat3 pose, vec3 center, float burner, vec3 eye, mat4 view_matrix, mat4 projection) {
	bool glint = corner.z > 0.5;
	vec3 point = center + pose * (glint ? vec3(0.0) : exhaust);
	vec3 to_eye = eye - point;
	float range = max(length(to_eye), 0.1);
	to_eye /= range;
	float pixel = 2.0 * range / (abs(projection[1][1]) * 1080.0);
	float size;
	float strength = 1.0 - smoothstep(REACH * 0.8, REACH, range);
	if (glint) {
		// Mirror flash off the flat of the wings, a few degrees wide.
		float aligned = abs(dot(normalize(pose[1]), normalize(cloud_sun + to_eye)));
		strength *= smoothstep(0.9925, 0.9992, aligned) * smoothstep(120.0, 450.0, range);
		size = max(GLINT_RADIUS, pixel * GLINT_PIXELS);
		if (strength > 0.0) {
			strength *= mix(0.55, 1.0, cloud_sunlight(point)) * min(dot(air_sun, vec3(0.333)), 1.0); // Dimmer under cloud, never gone.
		}
		point += to_eye * min(9.0, range * 0.5); // Clear of the hull.
	} else {
		// Up close the real plume takes over. From ahead the airframe hides most of it.
		float behind = smoothstep(-0.5, 0.8, dot(normalize(pose[2]), to_eye));
		strength *= smoothstep(180.0, 800.0, range) * mix(0.35, 1.0, behind) * mix(0.45, 1.0, burner);
		size = max(GLOW_RADIUS, pixel * GLOW_PIXELS);
	}
	if (strength > 0.0) {
		strength *= cloud_veil(eye, point);
	}
	if (strength <= 0.003) {
		return vec4(0.0, 0.0, 1.0, 0.0); // Behind the camera.
	}
	return vec4((view_matrix * vec4(point, 1.0)).xyz + vec3(corner.xy * size, 0.0), strength);
}

// Premultiplied color and cover.
vec4 spark_color(vec2 at, float glint, float strength, float team) {
	float d = length(at);
	if (glint > 0.5) {
		vec2 a = abs(at);
		float star = pow(max(1.0 - a.x, 0.0), 3.0) * exp(-a.y * 26.0) + pow(max(1.0 - a.y, 0.0), 3.0) * exp(-a.x * 26.0);
		float core = exp(-d * d * 60.0);
		return vec4(vec3(5.0, 4.4, 3.4) * (core + star * 0.5), clamp(core + star * 0.4, 0.0, 1.0)) * strength;
	}
	// A hot core like any engine, in a halo that tells the teams apart.
	float core = 1.0 - smoothstep(0.10, 0.28, d);
	float halo = pow(max(1.0 - d, 0.0), 2.4);
	return vec4(vec3(5.0, 3.0, 1.2) * core + team_color(team) * 1.7 * halo, max(core, halo * 0.8)) * strength;
}
