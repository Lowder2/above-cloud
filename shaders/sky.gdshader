shader_type sky;

uniform vec3 sun_direction = vec3(0.42, 0.46, -0.78);
uniform vec3 sun_color : source_color = vec3(1.0, 0.88, 0.72);
uniform vec3 zenith_color : source_color = vec3(0.16, 0.34, 0.66);
uniform vec3 horizon_color : source_color = vec3(0.68, 0.78, 0.88);
uniform vec3 haze_color : source_color = vec3(0.60, 0.70, 0.82);

void sky() {
	vec3 dir = normalize(EYEDIR);
	float up = dir.y;

	vec3 col = mix(horizon_color, zenith_color, pow(clamp(up, 0.0, 1.0), 0.52));
	col = mix(col, haze_color, smoothstep(0.06, -0.22, up));

	float sun_dot = max(dot(dir, normalize(sun_direction)), 0.0);
	col += sun_color * pow(sun_dot, 5.0) * 0.16;
	col += sun_color * smoothstep(0.9994, 0.9999, sun_dot) * 22.0;
	COLOR = col;
}
