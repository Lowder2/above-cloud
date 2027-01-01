shader_type canvas_item;
// The ground of the whole stage from above, north up, for area_map.gd. Hills are lit from the
// northwest, as on paper maps, and a line follows the coast.

#include "res://shaders/height_map.gdshaderinc"

uniform float span = 90000.0; // Metres from one side of the map to the other.
uniform float limit = 45000.0; // Where the flight area ends.
uniform float pixels = 760.0;
uniform float top = 600.0; // The highest ground.

const vec3 SEA = vec3(0.008, 0.055, 0.075);
const vec3 LOW = vec3(0.050, 0.165, 0.125);
const vec3 HIGH = vec3(0.210, 0.330, 0.250);

void fragment() {
	vec2 at = (UV - 0.5) * span;
	float step_size = span / pixels;
	float cell = height_grid.x / max(height_grid.y - 1.0, 1.0);
	float height = land_height_lod(at, max(log2(step_size / cell), 0.0));
	vec2 slope = land_slope(at, step_size);
	float light = clamp(1.0 + dot(slope, vec2(1.0, 1.0)) * 2.2, 0.45, 1.7);
	vec3 land = mix(LOW, HIGH, clamp(height / top, 0.0, 1.0)) * light;
	// One pixel wide, whatever the slope.
	float shore = 1.0 - smoothstep(0.0, 1.5, abs(height) / max(length(slope) * step_size, 0.5));
	vec3 color = mix(SEA, land, step(0.0, height));
	color = mix(color, vec3(0.20, 0.46, 0.38), shore * 0.7);
	float outside = smoothstep(limit - step_size, limit + step_size, max(abs(at.x), abs(at.y)));
	COLOR = vec4(mix(color, vec3(0.006, 0.030, 0.030), outside * 0.75), 0.88);
}
