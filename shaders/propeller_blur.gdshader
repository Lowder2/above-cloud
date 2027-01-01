shader_type spatial;
// The disc of a turning propeller: smeared blades with colored tips, on a quad across the shaft.
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

uniform vec3 blade_color : source_color = vec3(0.16, 0.17, 0.19);
uniform vec3 tip_color : source_color = vec3(0.75, 0.6, 0.18);
uniform float strength = 0.34;

void fragment() {
	vec2 at = UV * 2.0 - 1.0;
	float r = length(at);
	float smear = 0.62 + 0.38 * cos(atan(at.y, at.x) * 4.0);
	float disc = smoothstep(0.1, 0.2, r) * (1.0 - smoothstep(0.965, 1.0, r));
	float tip = smoothstep(0.91, 0.94, r);
	ALBEDO = mix(blade_color, tip_color, tip);
	// Blades cover less of a wide circle than of a narrow one.
	ALPHA = disc * smear * strength * mix(1.25, 0.65, r);
}
