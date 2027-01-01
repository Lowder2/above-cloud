// The height of the ground, for everything that lies on it or meets it. terrain.gd sets both
// uniforms and repeats land_height() on the CPU.
uniform sampler2D height_map : filter_linear_mipmap, repeat_disable; // One sample per corner of the finest cells.
uniform vec3 height_grid = vec3(0.0); // Side in metres, samples along it, and 1 if the land goes on in mirror image.

const float SEABED = -65.0;

vec2 land_uv(vec2 at) {
	vec2 along = at + height_grid.x * 0.5;
	if (height_grid.z > 0.5) {
		along = height_grid.x - abs(mod(along, height_grid.x * 2.0) - height_grid.x);
	}
	return (along / height_grid.x * (height_grid.y - 1.0) + 0.5) / height_grid.y;
}

float land_height_lod(vec2 at, float lod) {
	if (height_grid.x <= 0.0 || (height_grid.z < 0.5 && max(abs(at.x), abs(at.y)) > height_grid.x * 0.5)) {
		return SEABED;
	}
	return textureLod(height_map, land_uv(at), lod).r;
}

float land_height(vec2 at) {
	return land_height_lod(at, 0.0);
}

// How much the ground rises per metre along X and Z, for a view that covers this many metres.
vec2 land_slope(vec2 at, float footprint) {
	float cell = height_grid.x / (height_grid.y - 1.0);
	float lod = max(log2(footprint / cell), 0.0);
	float reach = cell * exp2(lod);
	return vec2(land_height_lod(at + vec2(reach, 0.0), lod) - land_height_lod(at - vec2(reach, 0.0), lod),
			land_height_lod(at + vec2(0.0, reach), lod) - land_height_lod(at - vec2(0.0, reach), lod)) / (reach * 2.0);
}
