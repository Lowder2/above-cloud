#[compute]
#version 450
// Fades the color table on screen from what it was toward the LUT of a look.
//
// Godot reads the table without centering on its texels, which bends even a neutral one. So each
// cell here holds the color for the exact input that Godot will read it with.
layout(local_size_x = 4, local_size_y = 4, local_size_z = 4) in;

layout(set = 0, binding = 0) uniform sampler3D before;
layout(set = 0, binding = 1) uniform sampler3D lut;
layout(set = 0, binding = 2, rgba16f) uniform restrict writeonly image3D result;

layout(push_constant, std430) uniform Params {
	float share; // Of the new look, from 0 to 1.
	float strength; // Of the LUT itself.
	vec2 unused;
};

void main() {
	ivec3 cell = ivec3(gl_GlobalInvocationID);
	ivec3 last = imageSize(result) - 1;
	vec3 color = (vec3(cell) + 0.5) / vec3(last + 1);
	// Black and white are read from the outermost cells.
	color = mix(color, vec3(0.0), equal(cell, ivec3(0)));
	color = mix(color, vec3(1.0), equal(cell, last));

	if (strength > 0.0) {
		vec3 steps = vec3(textureSize(lut, 0));
		color = mix(color, textureLod(lut, (color * (steps - 1.0) + 0.5) / steps, 0.0).rgb, strength);
	}
	if (share < 1.0) { // Nothing has been stored in the old table before the first fade.
		color = mix(texelFetch(before, cell, 0).rgb, color, share);
	}
	imageStore(result, cell, vec4(color, 1.0));
}
