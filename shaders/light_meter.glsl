#[compute]
#version 450
// Averages the brightness of the view on a grid of 48 x 32 points. The average is logarithmic, so
// the sun or an explosion counts for little more than its size on the screen.
layout(local_size_x = 8, local_size_y = 8) in;

const ivec2 POINTS = ivec2(6, 4); // For each of the 64 invocations.

layout(set = 0, binding = 0) uniform sampler2D scene;
layout(set = 0, binding = 1, std430) restrict writeonly buffer Reading {
	float average; // Base 2 logarithm of the luminance.
};

layout(push_constant, std430) uniform Params {
	float scale; // The Mobile renderer stores half the light.
	float darkest; // Luminance below which all counts the same.
	vec2 unused;
};

shared vec2 sums[64];

void main() {
	vec2 sum = vec2(0.0);
	for (int y = 0; y < POINTS.y; y++) {
		for (int x = 0; x < POINTS.x; x++) {
			vec2 uv = (vec2(gl_LocalInvocationID.xy) + (vec2(x, y) + 0.5) / vec2(POINTS)) / 8.0;
			vec3 light = textureLod(scene, uv, 0.0).rgb * scale;
			vec2 off = (uv - 0.5) * 2.0;
			float weight = mix(1.0, 0.25, clamp(dot(off, off), 0.0, 1.0)); // The middle counts most.
			sum += vec2(log2(max(dot(light, vec3(0.2126, 0.7152, 0.0722)), darkest)), 1.0) * weight;
		}
	}
	sums[gl_LocalInvocationIndex] = sum;
	barrier();
	if (gl_LocalInvocationIndex == 0) {
		vec2 total = vec2(0.0);
		for (int i = 0; i < 64; i++) {
			total += sums[i];
		}
		average = total.x / total.y;
	}
}
