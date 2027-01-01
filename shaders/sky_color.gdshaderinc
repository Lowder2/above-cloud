// The clear sky without sun, moon or stars. The skybox draws it and the sea mirrors it.
// daylight.gd sets the same values on both.
uniform vec3 zenith_color : source_color = vec3(0.16, 0.34, 0.66);
uniform vec3 horizon_color : source_color = vec3(0.68, 0.78, 0.88);
uniform vec3 haze_color : source_color = vec3(0.60, 0.70, 0.82);
uniform vec3 glow_color : source_color = vec3(0.0); // Band of light on the horizon where the sun rises or sets.
uniform vec3 sun_direction = vec3(0.42, 0.46, -0.78);
uniform vec3 sun_color : source_color = vec3(1.0, 0.88, 0.72);
uniform float sun_glare = 1.0; // 0 once the sun is down.

vec3 sky_color(vec3 dir) {
	vec3 col = mix(horizon_color, zenith_color, pow(clamp(dir.y, 0.0, 1.0), 0.52));
	col = mix(col, haze_color, smoothstep(0.06, -0.22, dir.y));
	float toward = dot(normalize(dir.xz + vec2(0.00001)), normalize(sun_direction.xz + vec2(0.00001))) * 0.5 + 0.5;
	col += glow_color * toward * toward * toward * exp(-abs(dir.y) * 5.5);
	float facing = max(dot(dir, normalize(sun_direction)), 0.0);
	return col + sun_color * (facing * facing * facing * facing * facing * 0.16 * sun_glare);
}
