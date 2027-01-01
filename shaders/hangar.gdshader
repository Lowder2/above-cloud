shader_type spatial;
// Every large surface of the hangar. Patterns come from world positions, so the boxes it is
// built from need no textures.

uniform vec3 paint : source_color = vec3(0.3);
uniform float gloss = 0.3; // Roughness.
uniform int kind = 0; // 0 floor, 1 ribbed wall, 2 plain steel.
uniform int wheel_count = 0;
uniform vec4 wheels[4]; // Where tyres touch the floor: middle and half size, along x and z.
uniform sampler2D relief : hint_default_white, repeat_enable, filter_linear_mipmap_anisotropic;

varying vec3 at;
varying vec3 facing;

void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	facing = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

float stripe(float x, float middle, float half_width) {
	float soft = fwidth(x);
	return 1.0 - smoothstep(half_width - soft, half_width + soft, abs(x - middle));
}

void fragment() {
	vec3 color = paint;
	float open = 1.0; // Less next to a tyre, where no lamp reaches.
	float rough = gloss;
	if (kind == 0 && facing.y > 0.5) {
		vec2 p = at.xz;
		float wear = texture(relief, p / 23.0).r * 0.6 + texture(relief, p.yx / 7.3).g * 0.4;
		color *= mix(0.78, 1.12, wear);
		rough = mix(gloss * 0.65, gloss * 1.7, wear);
		// Joints between the slabs.
		vec2 slab = abs(fract(p / 6.0 + 0.5) - 0.5) * 6.0;
		color *= 1.0 - 0.45 * (1.0 - smoothstep(0.015, 0.035, min(slab.x, slab.y)));
		// Taxi line and the box around the parking place.
		float box = max(stripe(abs(p.x), 9.6, 0.09) * step(abs(p.y), 12.09), stripe(abs(p.y), 12.0, 0.09) * step(abs(p.x), 9.69));
		float taxi = stripe(p.x, 0.0, 0.10) * step(p.y, -4.0);
		float worn = smoothstep(0.12, 0.5, wear);
		color = mix(color, vec3(0.62, 0.36, 0.03), max(taxi, 0.0) * worn * 0.9);
		color = mix(color, vec3(0.50, 0.50, 0.48), box * worn * 0.75);
		// The jet and the walls keep light from the floor.
		float under = 1.0 - smoothstep(0.5, 1.15, length(p / vec2(5.0, 9.0)));
		AO = 1.0 - 0.5 * under;
		AO *= smoothstep(-0.5, 5.0, 21.0 - abs(p.x));
		for (int i = 0; i < wheel_count; i++) {
			float gap = length(max(abs(p - wheels[i].xy) - wheels[i].zw, 0.0));
			open *= 1.0 - 0.9 * exp(-gap * 14.0) - 0.1 * exp(-gap * 3.0);
		}
		color *= open;
	} else if (kind == 1) {
		float across = abs(facing.x) > 0.5 ? at.z : at.x;
		float rib = sin(across * 9.0);
		color *= 0.86 + 0.14 * smoothstep(-0.7, 0.5, rib);
		// A darker band of paint along the bottom takes the knocks.
		color = mix(color, vec3(0.035, 0.05, 0.057), 1.0 - smoothstep(2.58, 2.62, at.y));
		color = mix(color, vec3(0.50, 0.19, 0.03), stripe(at.y, 2.66, 0.05));
		AO = smoothstep(-1.5, 3.0, at.y);
	}
	ALBEDO = color;
	ROUGHNESS = clamp(rough, 0.05, 1.0);
	METALLIC = kind == 2 ? 0.5 : 0.0;
	SPECULAR = 0.5 * open;
}
