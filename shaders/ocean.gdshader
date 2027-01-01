shader_type spatial;
// Deep blue open sea. waves.png holds a looping, physically moving patch of it, used at four
// sizes from ripples to swell. Its mipmaps smooth waves too small to see, and the roughness
// takes over for them, so the horizon stays calm without shimmering.
//
// The sea mirrors sky_color() directly. That costs less than the sky's reflection map and
// follows every time of day.
render_mode specular_schlick_ggx, ambient_light_disabled;

#include "res://shaders/sky_color.gdshaderinc"
#include "res://shaders/clouds.gdshaderinc"

uniform sampler2DArray waves : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D shore_map : filter_linear, repeat_disable; // Height of the ground.
uniform vec2 shore_size = vec2(0.0); // Side of the ground in metres and samples along it. 0 for open sea.
uniform vec3 water_color : source_color = vec3(0.020, 0.105, 0.195); // Light that comes back out of deep water.
uniform vec3 crest_color : source_color = vec3(0.030, 0.230, 0.290); // Through thin crests.
uniform vec3 sand_color : source_color = vec3(0.66, 0.60, 0.46);
uniform vec3 foam_color : source_color = vec3(0.86, 0.90, 0.92);
uniform vec3 cloud_color : source_color = vec3(0.62, 0.68, 0.76); // Undersides, for the reflection.
uniform vec3 sky_light : source_color = vec3(0.70, 0.78, 0.88); // From the whole sky, onto foam and into the water.
uniform float sea_state = 1.0; // Steepness of all waves.

const float FRAMES = 64.0;
const float LOOP = 16.0; // Seconds, for a tile of 100 m.
const float SLOPE_RANGE = 0.6; // As in bake.py.
const float PEAK = 1.59; // Highest wave in metres, for a tile of 100 m.
const float SLOPE_VARIANCE = 0.02;
const vec4 TILE = vec4(19.0, 83.0, 390.0, 1700.0);
const vec4 STEEP = vec4(0.95, 0.95, 0.50, 0.16);
const vec2 LIFT = vec2(0.24, 0.045); // How much the mesh follows the two longest.

varying vec3 world_pos;
varying float lift;

mat2 turn(float angle) {
	return mat2(vec2(cos(angle), sin(angle)), vec2(-sin(angle), cos(angle)));
}

// Slope, height and fold. The sizes are turned against each other to hide the tiling.
vec4 wave(vec2 at, float tile, float angle, float time) {
	mat2 frame = turn(angle);
	vec2 uv = (frame * at) / tile;
	float moment = fract(time / (LOOP * sqrt(tile / 100.0))) * FRAMES;
	float now = floor(moment);
	vec4 value = mix(texture(waves, vec3(uv, now)), texture(waves, vec3(uv, mod(now + 1.0, FRAMES))), moment - now);
	value.rg = (value.rg * 2.0 - 1.0) * SLOPE_RANGE * frame; // Multiplying from this side turns back.
	return value;
}

float wave_height(vec2 at, float tile, float angle, float time) {
	vec2 uv = (turn(angle) * at) / tile;
	float moment = fract(time / (LOOP * sqrt(tile / 100.0))) * FRAMES;
	float now = floor(moment);
	float height = mix(textureLod(waves, vec3(uv, now), 0.0).b, textureLod(waves, vec3(uv, mod(now + 1.0, FRAMES)), 0.0).b, moment - now);
	return (height * 2.0 - 1.0) * PEAK * tile / 100.0;
}

float ground_height(vec2 at) {
	if (shore_size.x <= 0.0) {
		return -65.0;
	}
	vec2 uv = at / shore_size.x + 0.5;
	if (any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)))) {
		return -65.0;
	}
	return textureLod(shore_map, (uv * (shore_size.y - 1.0) + 0.5) / shore_size.y, 0.0).r;
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// The rings widen with distance and cannot carry waves for long.
	float carry = 1.0 - smoothstep(350.0, 1500.0, length(VERTEX.xz));
	lift = 0.0;
	if (carry > 0.0) {
		lift = wave_height(world_pos.xz, TILE.z, 0.5, TIME) * LIFT.x + wave_height(world_pos.xz, TILE.w, -0.35, TIME) * LIFT.y;
		lift *= carry * sea_state * smoothstep(0.0, 9.0, -ground_height(world_pos.xz));
		VERTEX.y += lift;
	}
	NORMAL = vec3(0.0, 1.0, 0.0);
}

void fragment() {
	vec2 at = world_pos.xz;
	float range = length(VERTEX);
	vec3 eye = mat3(INV_VIEW_MATRIX) * VIEW;

	// Gusts roughen some stretches and leave others smooth, which is most of what shows from high up.
	float gust = texture(waves, vec3(at / 7300.0 + TIME * 0.0004, 5.0)).b * 0.6 + texture(waves, vec3(at.yx / 2900.0 - TIME * 0.0009, 21.0)).b * 0.4;
	gust = smoothstep(0.34, 0.66, gust);
	float wind = sea_state * mix(0.72, 1.12, gust);

	// How far each size has been smoothed away, judged by the pixel's footprint across the view.
	vec2 along = dFdx(at);
	vec2 across = dFdy(at);
	float footprint = sqrt(max(length(along) * length(across), 0.000001));
	vec4 kept = 1.0 - smoothstep(vec4(0.05), vec4(0.40), footprint / TILE);

	vec4 swell = wave(at, TILE.w, -0.35, TIME);
	vec4 long_wave = wave(at, TILE.z, 0.5, TIME);
	vec2 slope = swell.rg * STEEP.w + long_wave.rg * STEEP.z;
	vec4 short_wave = vec4(0.0);
	vec4 ripple = vec4(0.0);
	if (kept.y > 0.0) {
		short_wave = wave(at, TILE.y, 0.0, TIME);
		slope += short_wave.rg * STEEP.y;
	}
	if (kept.x > 0.0) {
		ripple = wave(at, TILE.x, -0.9, TIME);
		slope += ripple.rg * STEEP.x;
	}
	slope *= wind;
	float ground = ground_height(at);
	float depth = max(lift - ground, 0.0);
	slope *= mix(0.35, 1.0, smoothstep(0.0, 7.0, depth));

	vec3 normal = normalize(vec3(-slope.x, 1.0, -slope.y));
	float facing = dot(normal, eye);
	// Waves seen from behind are hidden by the ones in front of them.
	normal = normalize(normal + eye * max(0.04 - facing, 0.0));
	facing = max(dot(normal, eye), 0.02);
	NORMAL = normalize((VIEW_MATRIX * vec4(normal, 0.0)).xyz);

	// Slopes that no longer show still scatter the light. Glints are never sharper than the ripples below the smallest tile.
	float hidden = (0.006 + SLOPE_VARIANCE * dot(STEEP * STEEP, vec4(1.0) - kept * kept)) * wind * wind;
	float blurred = sqrt(hidden);
	ROUGHNESS = clamp(sqrt(blurred * 1.15), 0.26, 0.62);

	// Fresnel averaged over those hidden slopes. Without this the horizon would turn into a mirror.
	float fresnel = 0.02 + 0.98 * pow(1.0 - facing, 5.0 * exp(-2.69 * blurred)) / (1.0 + 22.7 * pow(blurred, 1.5));
	vec3 bounce = reflect(-eye, normal);
	bounce.y = abs(bounce.y) + blurred * 0.85;
	bounce = normalize(bounce);
	vec3 mirrored = sky_color(bounce);
	// Clouds, straight from the map that places them.
	vec2 overhead = at + bounce.xz / max(bounce.y, 0.05) * CLOUD_BOTTOM - cloud_drift.xz;
	float cloudy = smoothstep(0.40, 0.80, textureLod(cloud_weather, overhead / CLOUD_WEATHER_TILE, 0.0).r) * cloud_amount;
	mirrored = mix(mirrored, cloud_color, cloudy * 0.45 * smoothstep(0.02, 0.30, bounce.y));

	// Light inside the water: deep blue, greener where a crest is thin.
	float crest = clamp((long_wave.b - 0.5) * 1.2 + (short_wave.b - 0.5) * 1.4 * kept.y, 0.0, 1.0);
	vec3 body = mix(water_color, crest_color, crest * 0.35);
	// Shallow water shows the sand below it, red light first to go.
	vec3 clear = exp(-depth * vec3(0.62, 0.15, 0.13));
	body = mix(body, sand_color * mix(0.62, 1.0, smoothstep(0.0, 1.5, depth)), clear);

	// Whitecaps where waves fold, torn up by the ripples.
	float tear = mix(0.5, ripple.b, kept.x) * 0.6 + mix(0.5, short_wave.b, kept.y) * 0.4;
	// They come in groups, on the back of the long waves and under the strongest gusts.
	float fold = short_wave.a * 0.8 * kept.y + long_wave.a * 0.75 + (gust - 0.75) * 0.30;
	float foam = smoothstep(0.36, 0.60, fold * wind + (tear - 0.5) * 0.30) * 0.7;
	if (ground > -7.0) {
		// Breakers run up the beach and leave a white edge.
		float ragged = (short_wave.b - 0.5) * 1.6 + (long_wave.b - 0.5) * 2.0 + (ripple.b - 0.5) * 0.8;
		float line = sin(depth * 1.75 + TIME * 0.55 + ragged * 3.0);
		float surf = smoothstep(0.55, 0.95, line) * smoothstep(4.6, 1.0, depth) * smoothstep(0.30, 0.62, tear + 0.12);
		surf = max(surf, 1.0 - smoothstep(0.10, 0.55 + ragged * 0.35, depth));
		foam = max(foam, surf * 0.85);
	}
	foam *= mix(1.0, 0.35, smoothstep(1500.0, 7000.0, range));

	ALBEDO = mix(body, foam_color, foam);
	// Troughs hide behind crests, so a rough sea mirrors less than its slopes alone suggest.
	fresnel *= mix(1.0, 0.72, smoothstep(0.03, 0.14, blurred));
	EMISSION = mirrored * fresnel * (1.0 - foam) + ALBEDO * sky_light * 0.45;
	ROUGHNESS = mix(ROUGHNESS, 0.9, foam);
	SPECULAR = mix(0.354, 0.1, foam); // 2% at right angles, like water.
	METALLIC = 0.0;
}
