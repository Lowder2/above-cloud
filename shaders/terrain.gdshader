shader_type spatial;
// Meadow, forest, rock and sand from scanned aerial photos, over gullies and ridges that only
// exist in the lighting. relief.png holds those, and where water would gather.
render_mode diffuse_burley, specular_schlick_ggx;

uniform sampler2DArray ground_color : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray ground_surface : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D relief : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 snow_color : source_color = vec3(0.92, 0.94, 0.97);
uniform float snow_line = 520.0;
uniform float snow_blend = 120.0;

const float MEADOW = 0.0;
const float FOREST = 1.0;
const float ROCK = 2.0;
const float SAND = 3.0;
// Metres that one tile of each layer covers.
const vec4 TILE = vec4(90.0, 60.0, 50.0, 30.0);
const float FAR_SCALE = 0.173; // The same pictures again, larger, where the first would repeat too often.
const float RELIEF_TILE = 1600.0;
const mat2 TURN = mat2(vec2(0.819, 0.574), vec2(-0.574, 0.819));

varying vec3 world_pos;
varying vec3 world_normal;

struct Ground {
	vec3 color;
	vec2 bump;
	float rough;
	float shade;
	float total;
};

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = (MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz;
}

// Matches forest_cover() in terrain.gd, which plants the trees.
float forest_cover(vec2 at, float height, float steep) {
	float patch = textureLod(relief, at / 5300.0, 1.0).b * 0.6 + textureLod(relief, at.yx / 1730.0 + 0.3, 1.0).b * 0.4;
	return smoothstep(0.46, 0.56, patch) * smoothstep(9.0, 18.0, height) * (1.0 - smoothstep(0.30, 0.46, steep));
}

// Layers with the higher surface win, so stones poke out of the grass instead of fading in.
void add_layer(inout Ground sum, float layer, float weight, vec2 at, vec2 along, vec2 across, float distant) {
	if (weight < 0.01) {
		return;
	}
	float tile = TILE[int(layer)];
	vec4 color = vec4(0.0);
	vec4 surface = vec4(0.0);
	if (distant < 1.0) {
		vec3 uv = vec3(at / tile, layer);
		color = textureGrad(ground_color, uv, along / tile, across / tile) * (1.0 - distant);
		surface = textureGrad(ground_surface, uv, along / tile, across / tile) * (1.0 - distant);
	}
	if (distant > 0.0) {
		float scale = FAR_SCALE / tile;
		vec3 uv = vec3(TURN * at * scale, layer);
		vec2 du = TURN * along * scale;
		vec2 dv = TURN * across * scale;
		color += textureGrad(ground_color, uv, du, dv) * distant;
		vec4 far = textureGrad(ground_surface, uv, du, dv);
		far.rg = ((far.rg - 0.5) * vec2(1.0, -1.0) * TURN) * vec2(1.0, -1.0) + 0.5;
		surface += far * distant;
	}
	float share = weight * weight * (0.15 + color.a);
	sum.color += color.rgb * share;
	sum.bump += (surface.rg * 2.0 - 1.0) * share;
	sum.rough += surface.b * share;
	sum.shade += surface.a * share;
	sum.total += share;
}

void fragment() {
	vec2 at = world_pos.xz;
	vec2 along = dFdx(at);
	vec2 across = dFdy(at);
	float height = world_pos.y;
	float range = length(VERTEX);

	// Gullies and spurs, gentler on the coastal plain.
	vec4 hills = texture(relief, at / RELIEF_TILE);
	vec4 folds = texture(relief, (TURN * at) / 430.0);
	float rugged = smoothstep(6.0, 70.0, height);
	vec2 carved = (hills.rg * 2.0 - 1.0) * mix(0.18, 0.62, rugged) + (folds.rg * 2.0 - 1.0) * TURN * mix(0.08, 0.26, rugged);
	vec3 base = normalize(world_normal);
	vec2 slope = -base.xz / max(base.y, 0.2) + carved;
	float steep = length(slope);

	float patch = texture(relief, at / 3700.0 + 0.17).b;
	float wet = hills.a * rugged;
	float sand = 1.0 - smoothstep(2.5, 6.0 + (folds.b - 0.5) * 7.0 + patch * 3.0, height);
	float rock = smoothstep(0.36, 0.62, steep + (folds.b - 0.5) * 0.22) * (1.0 - sand);
	float forest = forest_cover(at, height, length(base.xz) / max(base.y, 0.2)) * (1.0 - rock) * (1.0 - sand);
	float meadow = max(1.0 - sand - rock - forest, 0.0);

	Ground ground = Ground(vec3(0.0), vec2(0.0), 0.0, 0.0, 0.0001);
	float distant = smoothstep(350.0, 2600.0, range);
	add_layer(ground, MEADOW, meadow, at, along, across, distant);
	add_layer(ground, FOREST, forest, at, along, across, distant * 0.55);
	add_layer(ground, ROCK, rock, at, along, across, distant * 0.8);
	add_layer(ground, SAND, sand, at, along, across, distant);
	vec3 color = ground.color / ground.total;
	color = mix(color, vec3(dot(color, vec3(0.3, 0.6, 0.1))) * vec3(1.02, 1.0, 0.94), 0.22 * (1.0 - sand));
	vec2 bump = ground.bump / ground.total;
	float shade = ground.shade / ground.total;

	// Dry ridges and lush hollows, so no two hillsides share one green.
	float lush = clamp(patch * 0.9 + wet * 0.5 - (hills.b - 0.5) * 0.7, 0.0, 1.0);
	color *= mix(vec3(1.0), mix(vec3(1.42, 1.16, 0.92), vec3(0.72, 0.86, 0.74), lush), meadow);
	color *= mix(1.0, mix(0.78, 1.22, patch), forest);
	color *= mix(1.0, 0.80 + 0.4 * folds.b, 0.7 * (1.0 - sand));
	// Waves keep the lowest sand dark and smooth.
	float soaked = 1.0 - smoothstep(0.6, 2.6, height);
	color *= mix(1.0, 0.56, soaked);

	float snow = smoothstep(snow_line, snow_line + snow_blend, height + patch * 80.0) * smoothstep(0.75, 0.4, steep);
	color = mix(color, snow_color, snow);

	vec3 normal = normalize(vec3(-slope.x, 1.0, -slope.y) + vec3(bump.x, 0.0, -bump.y) * mix(0.9, 0.3, snow));
	NORMAL = normalize((VIEW_MATRIX * vec4(normal, 0.0)).xyz);
	ALBEDO = color;
	ROUGHNESS = mix(mix(max(ground.rough / ground.total, 0.6), 0.42, soaked), 0.7, snow);
	SPECULAR = mix(0.22, 0.45, soaked);
	// Hollows see less of the sky.
	AO = shade * mix(1.0, 0.62 + 0.5 * hills.b, rugged);
	AO_LIGHT_AFFECT = 0.35;
}
