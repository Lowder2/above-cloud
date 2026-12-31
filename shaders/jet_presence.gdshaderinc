// Makes AI jets readable at range. Shared by complete and distant jets, so nothing
// changes when one becomes the other. Teams are 0 for allies and 1 for enemies.
const vec3 ALLY_RIM = vec3(0.08, 0.60, 1.0);
const vec3 ENEMY_RIM = vec3(1.0, 0.15, 0.04);
const float RIM_NEAR = 0.05; // Close up, the paint should speak for itself.
const float RIM_FAR = 0.85;
const vec2 RIM_RANGE = vec2(250.0, 1100.0);

const float FOG_DENSITY = 0.00019; // Matches flight_world.gd.
const float FOG_SHARE = 0.4; // Of the haze the scenery gets at the same range.
const vec3 FOG_TINT = vec3(0.39, 0.55, 0.77);

vec3 team_color(float team) {
	return mix(ALLY_RIM, ENEMY_RIM, step(0.5, team));
}

vec3 jet_rim(vec3 normal, vec3 view, float range, float team) {
	float away = smoothstep(RIM_RANGE.x, RIM_RANGE.y, range);
	// The edge widens with range, until a jet a few pixels wide is mostly rim.
	float edge = pow(1.0 - abs(dot(normal, view)), mix(3.5, 1.4, away));
	return team_color(team) * edge * mix(RIM_NEAR, RIM_FAR, away);
}

vec4 jet_fog(float range) {
	return vec4(FOG_TINT, (1.0 - exp(-range * FOG_DENSITY)) * FOG_SHARE);
}
