shader_type sky;
// Sun, moon and stars over the shared sky color. daylight.gd places them for any date and time.

#include "res://shaders/sky_color.gdshaderinc"

uniform vec3 moon_direction = vec3(0.0, -1.0, 0.0);
uniform vec3 moon_color : source_color = vec3(0.86, 0.90, 1.0);
uniform float moon_light = 0.0; // Brightness of the lit part. 0 hides the moon.
uniform float star_light = 0.0; // 0 by day, 1 in full darkness.
uniform mat3 star_basis = mat3(1.0); // Turns with the hour, the date and the latitude.

const float MOON_SIZE = 0.0105; // Radius in radians, about twice the real one.

float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

float value_noise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(mix(hash13(i), hash13(i + vec3(1, 0, 0)), f.x), mix(hash13(i + vec3(0, 1, 0)), hash13(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash13(i + vec3(0, 0, 1)), hash13(i + vec3(1, 0, 1)), f.x), mix(hash13(i + vec3(0, 1, 1)), hash13(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

// One possible star per cell of a grid on the faces of a cube.
vec3 stars(vec3 dir, float cells, float share, float width) {
	vec3 a = abs(dir);
	float face;
	vec2 uv;
	if (a.x > a.y && a.x > a.z) {
		face = dir.x > 0.0 ? 1.0 : 2.0;
		uv = dir.yz / a.x;
	} else if (a.y > a.z) {
		face = dir.y > 0.0 ? 3.0 : 4.0;
		uv = dir.xz / a.y;
	} else {
		face = dir.z > 0.0 ? 5.0 : 6.0;
		uv = dir.xy / a.z;
	}
	uv *= cells;
	vec3 cell = vec3(floor(uv), face * 57.0);
	if (hash13(cell) > share) {
		return vec3(0.0);
	}
	vec2 spot = 0.2 + 0.6 * vec2(hash13(cell + 11.0), hash13(cell + 23.0));
	vec2 off = (fract(uv) - spot) / width;
	float magnitude = hash13(cell + 37.0);
	float warmth = hash13(cell + 51.0);
	vec3 tint = mix(vec3(0.72, 0.82, 1.0), vec3(1.0, 0.86, 0.68), warmth * warmth);
	// Few stars are bright.
	return tint * exp(-dot(off, off)) * mix(0.10, 2.6, pow(magnitude, 7.0));
}

vec4 moon(vec3 dir) {
	vec3 axis = normalize(moon_direction);
	float facing = dot(dir, axis);
	if (facing < 0.99) {
		return vec4(0.0);
	}
	vec3 side = normalize(cross(vec3(0.0, 1.0, 0.0001), axis));
	vec3 top = cross(axis, side);
	vec2 at = vec2(dot(dir, side), dot(dir, top)) / MOON_SIZE;
	float d = length(at);
	float cover = 1.0 - smoothstep(0.96, 1.03, d);
	if (cover <= 0.0) {
		return vec4(0.0);
	}
	// The near side of a ball lit by the real direction of the sun, which gives the phase.
	vec3 normal = side * at.x + top * at.y - axis * sqrt(max(1.0 - d * d, 0.0));
	float lit = smoothstep(-0.05, 0.16, dot(normal, normalize(sun_direction)));
	vec3 ground = vec3(at, 3.7);
	float maria = smoothstep(0.38, 0.66, value_noise(ground * 1.9) * 0.65 + value_noise(ground * 4.3) * 0.35);
	float detail = value_noise(ground * 11.0) * 0.6 + value_noise(ground * 23.0) * 0.4;
	return vec4(moon_color * (mix(1.0, 0.52, maria) * (0.80 + 0.35 * detail) * lit + 0.012), cover);
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	vec3 col = sky_color(dir);

	if (star_light > 0.0 && !AT_CUBEMAP_PASS && dir.y > -0.05) {
		vec3 turned = star_basis * dir;
		vec3 light = stars(turned, 46.0, 0.30, 0.055) + stars(turned, 110.0, 0.34, 0.085) * 0.42;
		// The Milky Way: a ragged band of light along a great circle.
		float band = exp(-pow(dot(turned, normalize(vec3(0.42, 0.52, 0.74))) * 4.2, 2.0));
		float dust = value_noise(turned * 6.0) * 0.6 + value_noise(turned * 17.0) * 0.4;
		light += vec3(0.022, 0.026, 0.036) * band * smoothstep(0.25, 0.85, dust);
		// Thick air near the horizon swallows them.
		col += light * star_light * smoothstep(0.0, 0.28, dir.y);
	}
	if (moon_light > 0.0) {
		float facing = max(dot(dir, normalize(moon_direction)), 0.0);
		col += moon_color * moon_light * (pow(facing, 900.0) * 0.10 + pow(facing, 24.0) * 0.012);
		vec4 disc = moon(dir);
		// Its dark side hides stars but not the blue of the air in front of it.
		col = mix(col, sky_color(dir) + disc.rgb * moon_light, disc.a * smoothstep(-0.02, 0.02, dir.y));
	}
	float facing = max(dot(dir, normalize(sun_direction)), 0.0);
	col += sun_color * smoothstep(0.9994, 0.9999, facing) * 22.0 * smoothstep(-0.02, 0.01, dir.y) * sun_glare;
	COLOR = col;
}
