// The airfields of Endless Warfare. terrain.gd levels the ground for them and sets these uniforms,
// see level(). The ground is paved here instead of with a mesh, which would flicker from afar.
// airfield_plan.gd has the same measures.
uniform int airfield_count = 0;
uniform vec4 airfield_place[8]; // Middle along X and Z, then cosine and sine of its heading.
uniform vec4 airfield_shape[8]; // Half its width and length, how many runways, and where the first one lies.

const float RUNWAY_HALF = 30.0;
const float RUNWAY_GAP = 190.0;
const float RUNWAY_END = 1000.0;
const float TAXIWAY_BESIDE = 170.0; // To the left of the first runway.
const float TAXIWAY_HALF = 14.0;
const float TAXIWAY_END = 1045.0;
const vec2 APRON_ACROSS = vec2(-345.0, -180.0); // From the first runway.
const vec2 APRON_ALONG = vec2(-330.0, 400.0);

vec2 airfield_local(vec2 at, int i) {
	vec2 away = at - airfield_place[i].xy;
	return vec2(away.x * airfield_place[i].z - away.y * airfield_place[i].w, away.x * airfield_place[i].w + away.y * airfield_place[i].z);
}

// How far inside an airfield a place is, in metres. Below 0 outside, and "field" is -1 then.
float airfield_depth(vec2 at, vec2 spare, out int field) {
	field = -1;
	float best = -1.0e6;
	for (int i = 0; i < airfield_count; i++) {
		vec2 gap = airfield_shape[i].xy + spare - abs(airfield_local(at, i));
		float depth = min(gap.x, gap.y);
		if (depth > best) {
			best = depth;
			field = depth > 0.0 ? i : -1;
		}
	}
	return best;
}

float airfield_box(vec2 p, vec2 middle, vec2 half_size, float pixel) {
	vec2 gap = half_size - abs(p - middle);
	vec2 share = clamp(gap / pixel + 0.5, 0.0, 1.0) * min(half_size * 2.0 / pixel, 1.0);
	return share.x * share.y;
}

// The paving at a place on an airfield, and in alpha how much of the ground it covers.
vec4 airfield_paving(vec2 p, int field, float pixel, float grain) {
	vec4 shape = airfield_shape[field];
	float taxiway = shape.w - TAXIWAY_BESIDE;
	float last = shape.w + (shape.z - 1.0) * RUNWAY_GAP;
	float taxi = airfield_box(p, vec2(taxiway, 0.0), vec2(TAXIWAY_HALF, TAXIWAY_END + TAXIWAY_HALF), pixel);
	vec2 ends = vec2((taxiway + last) * 0.5, TAXIWAY_END);
	taxi = max(taxi, airfield_box(vec2(p.x, abs(p.y)), ends, vec2((last - taxiway) * 0.5 + TAXIWAY_HALF, TAXIWAY_HALF), pixel));
	float apron = airfield_box(p, vec2(shape.w + (APRON_ACROSS.x + APRON_ACROSS.y) * 0.5, (APRON_ALONG.x + APRON_ALONG.y) * 0.5),
			vec2(APRON_ACROSS.y - APRON_ACROSS.x, APRON_ALONG.y - APRON_ALONG.x) * 0.5, pixel);
	// Slabs of concrete on the apron.
	vec2 joint = abs(fract(p / 12.0) - 0.5) * 12.0;
	float seam = smoothstep(5.85, 5.95, max(joint.x, joint.y)) * (1.0 - smoothstep(0.2, 0.8, pixel));
	vec3 color = mix(vec3(0.105, 0.108, 0.108), vec3(0.235, 0.230, 0.215) * (1.0 - 0.35 * seam), apron);
	float cover = max(taxi, apron);
	// Yellow lines to follow on the taxiways.
	float guide = airfield_box(p, vec2(taxiway, 0.0), vec2(0.25, TAXIWAY_END), pixel);
	guide = max(guide, airfield_box(vec2(p.x, abs(p.y)), ends, vec2((last - taxiway) * 0.5, 0.25), pixel));
	color = mix(color, vec3(0.52, 0.34, 0.03), guide);

	float nearest = clamp(floor((p.x - shape.w) / RUNWAY_GAP + 0.5), 0.0, shape.z - 1.0);
	vec2 q = vec2(p.x - shape.w - nearest * RUNWAY_GAP, p.y);
	float runway = airfield_box(q, vec2(0.0), vec2(RUNWAY_HALF, TAXIWAY_END + TAXIWAY_HALF), pixel);
	if (runway > 0.0) {
		float side = abs(q.x);
		float end = RUNWAY_END - abs(q.y); // Metres to the nearer end.
		float worn = exp(-pow((abs(end - 330.0) - 20.0) / 150.0, 2.0)) * exp(-side * side / 90.0); // Rubber of many landings.
		vec3 tar = vec3(0.060, 0.062, 0.065) * mix(1.0, 0.45, worn);
		float paint = airfield_box(vec2(side, q.y), vec2(RUNWAY_HALF - 2.0, 0.0), vec2(0.5, RUNWAY_END), pixel);
		float dash = abs(fract(q.y / 60.0) - 0.5) * 60.0;
		paint = max(paint, airfield_box(vec2(side, dash), vec2(0.0), vec2(0.45, 15.0), pixel) * step(90.0, end));
		// The bars at the threshold, and the two blocks to aim for.
		float bar = abs(fract(side / 5.4) - 0.5) * 5.4;
		paint = max(paint, airfield_box(vec2(bar, end), vec2(0.0, 32.0), vec2(1.5, 17.0), pixel) * step(1.0, side) * step(side, RUNWAY_HALF - 4.0));
		paint = max(paint, airfield_box(vec2(side, end), vec2(9.0, 300.0), vec2(3.2, 26.0), pixel));
		tar = mix(tar, vec3(0.62), paint * 0.92);
		color = mix(color, tar, runway);
		cover = max(cover, runway);
	}
	return vec4(color * mix(0.86, 1.14, grain), cover);
}
