shader_type canvas_item;
// Draws cloud_density() on a grid so clouds.gd can compare it with density_at().
render_mode unshaded, blend_disabled;

#include "res://shaders/clouds.gdshaderinc"

uniform vec3 origin;
uniform vec2 extent;

void fragment() {
	COLOR = vec4(vec3(cloud_density(origin + vec3(UV.x * extent.x, UV.y * extent.y, UV.x * extent.x * 0.37))), 1.0);
}
