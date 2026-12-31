// Shared by everything in air_battle.gd that moves between simulation steps.
uniform float battle_time;

// Same order as _turned_basis() in the flight model: pitch, roll, then yaw.
mat3 battle_spin(vec3 a) {
	vec3 c = cos(a);
	vec3 s = sin(a);
	mat3 pitch = mat3(vec3(1.0, 0.0, 0.0), vec3(0.0, c.x, s.x), vec3(0.0, -s.x, c.x));
	mat3 yaw = mat3(vec3(c.y, 0.0, -s.y), vec3(0.0, 1.0, 0.0), vec3(s.y, 0.0, c.y));
	mat3 roll = mat3(vec3(c.z, s.z, 0.0), vec3(-s.z, c.z, 0.0), vec3(0.0, 0.0, 1.0));
	return pitch * roll * yaw;
}

// state is 0 for allies, 1 for enemies and 2 + fall time for wrecks. A lit afterburner
// adds up to BURNER to the first two, which air_battle.gd writes.
const float BURNER = 0.4;

float battle_burner(float state) {
	return clamp((state - step(0.5, state)) / BURNER, 0.0, 1.0);
}

vec3 battle_travel(vec3 motion, float age, float state) {
	if (state < 1.5) {
		return motion * age;
	}
	return motion * ((1.0 - exp(-0.16 * age)) / 0.16) + vec3(0.0, -4.905 * age * age, 0.0);
}
