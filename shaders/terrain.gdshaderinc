// Meadow, forest, rock and sand from scanned aerial photos, over gullies and ridges that only
// exist in the lighting. relief.png holds those, and where water would gather.
// Used by terrain.gdshader and, with FARMLAND defined, by farmland.gdshader.
//
// The mesh is one flat grid, drawn in many sizes by ground_mesh.gd. The vertices take their
// height from the map, and the lighting its slopes, so neither depends on the size of the cells.
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://shaders/forest.gdshaderinc"
#include "res://shaders/airfield.gdshaderinc"

uniform sampler2DArray ground_color : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray ground_surface : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 snow_color : source_color = vec3(0.86, 0.89, 0.94);
uniform float snow_line = 520.0;
uniform float snow_blend = 120.0;
uniform vec2 snow_slope = vec2(0.40, 0.75); // Snow thins out between these slopes.
uniform vec2 view_center; // What ground_mesh.gd chose the sizes for.
uniform float beach = 1.0; // 0 for shores of grass and stone.
#ifdef FARMLAND
// See stages/source/bake.py. The first two are the same picture. Directions and kinds must not blend.
uniform sampler2D fields : filter_linear, repeat_enable;
uniform sampler2D field_marks : filter_nearest, repeat_enable;
uniform sampler2D field_colors : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
#endif

const float MEADOW = 0.0;
const float FOREST = 1.0;
const float ROCK = 2.0;
const float SAND = 3.0;
// Metres that one tile of each layer covers.
const vec4 TILE = vec4(90.0, 60.0, 50.0, 30.0);
const float FAR_SCALE = 0.173; // The same pictures again, larger, where the first would repeat too often.
const float RELIEF_TILE = 1600.0;
const float MERGE_REACH = 160.0; // Cells. Matches SPLIT in ground_mesh.gd.
#ifdef FARMLAND
const float FIELD_TILE = 12288.0;
const float FIELD_STEPS = 63.75; // Metres that the distances in fields.png span.
const vec2 FARMED_HEIGHT = vec2(12.0, 14.0); // Lower ground belongs to the river.
const vec2 FARMED_SLOPE = vec2(0.09, 0.13); // Steeper ground is wild.
#endif
const mat2 TURN = mat2(vec2(0.819, 0.574), vec2(-0.574, 0.819));

varying vec3 world_pos;

struct Ground {
	vec3 color;
	vec2 bump;
	float rough;
	float shade;
	float total;
};

void vertex() {
	float cell = MODEL_MATRIX[0].x;
	vec2 at = MODEL_MATRIX[3].xz + VERTEX.xz * cell;
	// Every other vertex slides onto its neighbor until the grid matches the next larger one.
	// This is complete where that one begins, so no gap opens and nothing jumps.
	float merge = clamp((distance(at, view_center) / (cell * MERGE_REACH) - 0.8) / 0.2, 0.0, 1.0);
	VERTEX.xz -= fract(VERTEX.xz * 0.5) * 2.0 * merge;
	at = MODEL_MATRIX[3].xz + VERTEX.xz * cell;
	VERTEX.y = land_height(at);
	world_pos = vec3(at.x, VERTEX.y, at.y);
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
	float pixel = sqrt(max(length(along) * length(across), 0.000001));
	vec2 base = land_slope(at, pixel);
	vec2 slope = base + carved;
	float steep = length(slope);
	float base_steep = length(base);

	float patch = texture(relief, at / 3700.0 + 0.17).b;
	float wet = hills.a * rugged;
	float sand = beach - beach * smoothstep(2.5, 6.0 + (folds.b - 0.5) * 7.0 + patch * 3.0, height);
	float rock = smoothstep(0.36, 0.62, steep + (folds.b - 0.5) * 0.22) * (1.0 - sand);
	float forest = forest_cover(at, height, base_steep);
	int field = -1;
	float mown = airfield_count > 0 ? smoothstep(0.0, 30.0, airfield_depth(at, vec2(0.0), field)) : 0.0;
	sand *= 1.0 - mown;
#ifdef FARMLAND
	vec2 field_uv = at / FIELD_TILE;
	float farmed = smoothstep(FARMED_HEIGHT.x, FARMED_HEIGHT.y, height) * (1.0 - smoothstep(FARMED_SLOPE.x, FARMED_SLOPE.y, base_steep));
	farmed *= 1.0 - mown;
	vec4 marks = textureLod(field_marks, field_uv, 0.0);
	float wooded = step(0.5, marks.a) * step(marks.a, 0.8);
	forest = mix(forest, wooded, farmed);
	rock *= 1.0 - farmed;
#endif
	rock *= 1.0 - mown;
	forest *= (1.0 - rock) * (1.0 - sand) * (1.0 - mown);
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
#ifdef FARMLAND
	if (farmed > 0.0) {
		vec3 crop = texture(field_colors, field_uv).rgb;
		// Ground scans give the crops some texture.
		float grain = dot(ground.color / ground.total, vec3(0.3, 0.6, 0.1)) / 0.072;
		crop *= mix(1.0, clamp(grain, 0.45, 1.7), 0.45 * (1.0 - forest));
		crop *= 0.88 + 0.24 * patch;

		// Rows, wheel tracks and the broad bands a machine leaves.
		float turned = marks.r * PI;
		vec2 over = vec2(-sin(turned), cos(turned));
		float row = dot(at, over);
		float blur = abs(dot(over, along)) + abs(dot(over, across));
		float tended = (1.0 - wooded) * step(marks.a, 0.9);
		crop *= 1.0 + 0.16 * sin(row * TAU / 3.2) * (1.0 - smoothstep(0.5, 1.6, blur)) * tended;
		crop *= 1.0 - 0.28 * smoothstep(0.9, 0.5, abs(abs(fract(row / 24.0) - 0.5) * 24.0 - 1.1)) * (1.0 - smoothstep(0.3, 1.2, blur)) * tended;
		crop *= 1.0 + 0.07 * smoothstep(-0.25, 0.25, sin(row * PI / 24.0)) * (1.0 - smoothstep(6.0, 20.0, blur)) * tended;

		// Crisp borders up close. The colors hold them for the view from afar.
		float close = 1.0 - smoothstep(2.0, 6.0, pixel);
		if (close > 0.0) {
			vec2 gaps = texture(fields, field_uv).gb * FIELD_STEPS;
			float hedged = step(0.2, marks.a) * step(marks.a, 0.5);
			vec3 verge = mix(vec3(0.070, 0.095, 0.030), vec3(0.016, 0.028, 0.009), hedged) * mix(1.0, grain, 0.4);
			crop = mix(crop, verge, smoothstep(pixel, -pixel, gaps.x - mix(1.9, 3.0, hedged) - (folds.b - 0.5) * 1.6) * close * (1.0 - wooded));
			crop = mix(crop, vec3(0.072, 0.090, 0.034), smoothstep(pixel, -pixel, gaps.y - 6.0) * close);
			crop = mix(crop, vec3(0.155, 0.148, 0.135), smoothstep(pixel, -pixel, gaps.y - 3.4) * close);
		}
		color = mix(color, crop, farmed * (1.0 - forest * 0.8));
		bump *= 1.0 - 0.6 * farmed;
		slope = mix(slope, base, farmed * 0.85 * (1.0 - forest));
	}
#endif
	// Waves keep the lowest sand dark and smooth.
	float soaked = 1.0 - smoothstep(0.6, 2.6, height);
	color *= mix(1.0, 0.56, soaked);

	float snow = smoothstep(snow_line, snow_line + snow_blend, height + patch * 80.0) * (1.0 - smoothstep(snow_slope.x, snow_slope.y, steep)) * (1.0 - 0.82 * forest);
	// Wind leaves drifts and hollows, and the ground shows through a little.
	float drift = 0.84 + 0.16 * folds.b + 0.14 * (patch - 0.5) - 0.10 * wet;
	drift *= mix(1.0, clamp(dot(color, vec3(0.3, 0.6, 0.1)) / 0.08, 0.6, 1.3), 0.16);
	color = mix(color, snow_color * snow_color * vec3(drift * 0.96, drift * 0.98, drift), snow);

	float paved = 0.0;
	if (field >= 0) {
		vec4 paving = airfield_paving(airfield_local(at, field), field, max(pixel, 0.02), clamp(shade * 0.6 + folds.b * 0.4, 0.0, 1.0));
		paved = paving.a;
		color = mix(color, paving.rgb, paved);
		slope = mix(slope, base, max(paved, mown * 0.8));
		bump *= 1.0 - 0.85 * paved;
		snow *= 1.0 - paved;
	}

	vec3 normal = normalize(vec3(-slope.x, 1.0, -slope.y) + vec3(bump.x, 0.0, -bump.y) * mix(0.9, 0.45, snow));
	NORMAL = normalize((VIEW_MATRIX * vec4(normal, 0.0)).xyz);
	ALBEDO = color;
	ROUGHNESS = mix(mix(max(ground.rough / ground.total, 0.6), 0.42, soaked), 0.7, snow);
	ROUGHNESS = mix(ROUGHNESS, 0.78, paved);
	SPECULAR = mix(0.22, 0.45, soaked);
	// Hollows see less of the sky.
	AO = shade * mix(1.0, 0.62 + 0.5 * hills.b, rugged);
	AO_LIGHT_AFFECT = 0.35;
}
