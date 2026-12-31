shader_type canvas_item;
// A jolted HUD projector: the picture tears sideways, ghosts, flickers and loses lines.
// Only runs in the moments after a hit.
render_mode unshaded;

uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear;
uniform float strength = 0.0;
uniform float frame = 0.0; // Changes a few dozen times a second to redraw the fault.

float roll(vec2 p) {
	p = fract(p * vec2(0.1031, 0.1137));
	p += dot(p, p.yx + 33.33);
	return fract((p.x + p.y) * p.x * 97.31);
}

vec4 picture(vec2 uv) {
	return textureLod(screen_texture, uv, 0.0);
}

void fragment() {
	float unit = 1.0 / (SCREEN_PIXEL_SIZE.y * 1080.0); // Same look at every resolution.
	float line = floor(FRAGCOORD.y / unit);
	float band = floor((line + 200.0 * roll(vec2(frame, 3.0))) / 46.0);
	float strip = floor(line / 5.0);

	// Wide bands slip a little. A few thin strips inside them slip much further.
	float slip = (roll(vec2(band, frame)) - 0.5) * step(1.0 - 0.75 * strength, roll(vec2(band, frame + 17.0))) * 70.0;
	slip += (roll(vec2(strip, frame + 5.0)) - 0.5) * step(1.0 - 0.22 * strength, roll(vec2(strip, frame + 29.0))) * 190.0;
	vec2 uv = SCREEN_UV + vec2(slip * strength * unit * SCREEN_PIXEL_SIZE.x, 0.0);

	vec4 color = picture(uv);
	color += picture(uv - vec2(9.0 * strength * unit * SCREEN_PIXEL_SIZE.x, 0.0)) * 0.45 * strength * (1.0 - color.a);
	if (color.a > 0.0001) {
		color.rgb /= color.a;
	}
	float lost = step(1.0 - 0.30 * strength, roll(vec2(strip, frame + 41.0)));
	float flicker = 1.0 - 0.75 * strength * roll(vec2(frame, 71.0));
	color.a *= flicker * (1.0 - 0.85 * lost);
	COLOR = color;
}
