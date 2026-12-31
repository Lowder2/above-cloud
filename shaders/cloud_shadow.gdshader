shader_type canvas_item;
// Sunlight that reaches the underside of the cloud layer, seen along the sun's rays.
render_mode unshaded, blend_disabled;

#include "res://shaders/clouds.gdshaderinc"

uniform vec2 center;
uniform float extent;

void fragment() {
	vec2 ground = center + (UV - 0.5) * extent;
	vec3 point = vec3(ground.x, CLOUD_BOTTOM, ground.y);
	const int STEPS = 16;
	float rise = (CLOUD_TOP - CLOUD_BOTTOM) / float(STEPS);
	vec3 stride = cloud_sun * (rise / max(cloud_sun.y, 0.1));
	float depth = 0.0;
	for (int i = 0; i < STEPS; i++) {
		float height;
		depth += smoothstep(0.0, 0.45, cloud_base(point + stride * (float(i) + 0.5), vec3(0.0), height));
	}
	COLOR = vec4(vec3(exp(-depth * length(stride) * CLOUD_EXTINCTION * 0.22)), 1.0);
}
