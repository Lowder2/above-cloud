// Sets copies of a tree or a house down on the ground. scenery.gd streams them in flat squares
// around the view, and this raises each one or leaves it out.
#include "res://shaders/forest.gdshaderinc"
#include "res://shaders/airfield.gdshaderinc"

uniform int ground_kind = 0; // 0 for wild land, 1 for wild land between fields, 2 for the fields themselves.
uniform vec2 visible_range = vec2(0.0, 2800.0); // Distance from the view. They shrink away at its end.

// As in terrain.gdshaderinc.
const float PLANTED_HEIGHT = 13.0;
const float PLANTED_SLOPE = 0.11;
const vec2 AIRFIELD_CLEARING = vec2(40.0, 260.0); // Beside an airfield and beyond the ends of its runways.

// The height of the ground and the size to draw at, which is 0 where nothing stands.
vec2 planted(vec3 place, vec3 eye) {
	float range = distance(place.xz, eye.xz);
	if (range < visible_range.x || range >= visible_range.y) {
		return vec2(0.0);
	}
	int field;
	if (airfield_count > 0 && airfield_depth(place.xz, AIRFIELD_CLEARING, field) > 0.0) {
		return vec2(0.0);
	}
	float height = land_height(place.xz);
	float steep = length(vec2(land_height(place.xz + vec2(12.0, 0.0)), land_height(place.xz + vec2(0.0, 12.0))) - height) / 12.0;
	bool farmed = height > PLANTED_HEIGHT && steep < PLANTED_SLOPE;
	if (ground_kind == 2) {
		if (!farmed) {
			return vec2(0.0);
		}
	} else {
		float luck = fract(sin(dot(floor(place.xz), vec2(12.9898, 78.233))) * 43758.5453);
		// A few stand alone in the meadows.
		if (height < 7.0 || height > tree_line || steep > forest_slope.y + 0.04 || (ground_kind == 1 && farmed)
				|| luck > max(forest_cover(place.xz, height, steep), 0.05)) {
			return vec2(0.0);
		}
	}
	return vec2(height, 1.0 - smoothstep(0.86, 1.0, range / visible_range.y));
}
