extends RefCounted
## A pilot only observes the sensor and aircraft, then moves the stick and triggers.
## All distances in metres, times in seconds, control inputs in [-1, 1].

enum Difficulty { OFF, NOVICE, PILOT, ACE }
enum Mode { SEARCH, PURSUE, EXTEND, RECOVER }

const PROFILES := {
	Difficulty.NOVICE: {
		"threat": 1.0, "ally_priority": 0.80,
		"reaction": 0.85, "lead": 0.0, "authority": 0.52, "closure": 35.0,
		"break_angle": 42.0, "break_time": 5.5, "commit": 5.0,
		"missile_delay": 4.5, "salvo_gap": 12.0,
		"gun_range": 420.0, "burst": 0.12, "gun_pause": 6.5,
	},
	Difficulty.PILOT: {
		"threat": 2.0, "ally_priority": 0.50,
		"reaction": 0.32, "lead": 0.38, "authority": 0.85, "closure": 85.0,
		"break_angle": 83.0, "break_time": 2.8, "commit": 7.0,
		"missile_delay": 1.85, "salvo_gap": 6.5,
		"gun_range": 790.0, "burst": 0.32, "gun_pause": 1.25,
	},
	Difficulty.ACE: {
		"threat": 3.0, "ally_priority": 0.20,
		"reaction": 0.16, "lead": 0.80, "authority": 1.0, "closure": 135.0,
		"break_angle": 110.0, "break_time": 1.4, "commit": 8.0,
		"missile_delay": 0.85, "salvo_gap": 4.8,
		"gun_range": 875.0, "burst": 0.38, "gun_pause": 0.90,
	},
}

var stick := Vector3.ZERO
var power := 0.0
var fire_gun := false
var fire_missile := false
var drop_flares := false
var mode := Mode.SEARCH
var difficulty: Difficulty
var aircraft_id: String
var ally_priority: float:
	get: return _skill.ally_priority

var _terrain: Node3D
var _skill: Dictionary
var _sample_in := 0.0
var _age := INF
var _contact := Vector3.ZERO
var _motion := Vector3.ZERO
var _extend_heading := Vector3.ZERO
var _extend_left := 0.0
var _commit_left := 0.0
var _warned := false
var _lock_time := 0.0
var _salvo_left := 0.0
var _burst_left := 0.0
var _pause_left := 0.0


func _init(level: Difficulty, aircraft: String, terrain: Node3D) -> void:
	difficulty = level
	_skill = PROFILES[level]
	aircraft_id = aircraft
	_terrain = terrain


func on_target_changed(_target: Node3D) -> void:
	# Discard the old sighting and firing solution, keeping weapon cooldowns.
	_age = INF
	_sample_in = 0.0
	_lock_time = 0.0
	_burst_left = 0.0
	_extend_left = 0.0
	_commit_left = 0.0


func update(jet: CharacterBody3D, delta: float) -> void:
	fire_gun = false
	fire_missile = false
	drop_flares = false
	_commit_left -= delta
	_extend_left -= delta
	_salvo_left -= delta
	_burst_left -= delta
	_pause_left -= delta
	_sample_in -= delta
	_age += delta
	# The inbound warning works even without an offensive target.
	var sampling := _sample_in <= 0.0
	var evade := false
	if sampling:
		_sample_in = _skill.reaction
		drop_flares = jet.missile_inbound()
		evade = drop_flares and not _warned
		_warned = drop_flares

	# The flight controller ticks before its sensor can discard a freed contact.
	var target: Variant = jet.targeting.tracked
	if not is_instance_valid(target) or target.dead or target.invulnerable > 0.0:
		_age = INF
		_extend_left = 0.0
	elif sampling:
		if jet.targeting.has_line_of_sight(target):
			_contact = target.global_position
			_motion = target.velocity
			_age = 0.0
		elif _age > 2.5:
			jet.targeting.track(null)

	var profile: Dictionary = jet.aircraft_spec.flight_profile
	var cruise: float = profile.corner_speed + 60.0
	var heading := -jet.global_basis.z
	var home := Vector3(0.0, 950.0, 0.0) - jet.global_position
	var direction := home.normalized()
	var desired_speed := cruise
	var recovering := _needs_pullout(jet, profile)
	var returning: bool = Vector2(jet.position.x, jet.position.z).length() > jet.WORLD_RADIUS - 450.0 or jet.position.y > jet.CEILING - 300.0
	if recovering:
		mode = Mode.RECOVER
		_extend_left = 0.0
		var flat := Vector3(heading.x, 0.0, heading.z).normalized()
		direction = (flat + Vector3.UP * 0.85).normalized()
	elif returning or _age > 2.5:
		mode = Mode.SEARCH
		_extend_left = 0.0
	elif _extend_left > 0.0:
		mode = Mode.EXTEND
		direction = _extend_heading
		desired_speed = profile.speed_max
	else:
		# Estimate from the last visible sample. A novice follows stale positions.
		var offset := _contact - jet.global_position
		if difficulty != Difficulty.NOVICE:
			offset += _motion * _age
		var distance := offset.length()
		var angle := rad_to_deg(heading.angle_to(offset))
		var overshoot := distance < maxf(100.0, jet.speed * 0.55)
		var struggling: bool = angle > _skill.break_angle and distance < 1250.0
		var timid := difficulty == Difficulty.NOVICE and distance < 340.0
		if evade or (_commit_left <= 0.0 and (overshoot or struggling or timid)):
			mode = Mode.EXTEND
			_extend_left = _skill.break_time
			_commit_left = _extend_left + _skill.commit
			# Keep the exit course fixed, opening space before turning back in.
			_extend_heading = Vector3(heading.x, 0.23, heading.z).normalized()
			if evade and difficulty != Difficulty.NOVICE:
				# Break in the current pitch plane to spend as little time rolling as possible.
				_extend_heading = jet.global_basis.y
				if _extend_heading.y < 0.0:
					_extend_heading = -_extend_heading
			direction = _extend_heading
			desired_speed = profile.speed_max
		else:
			mode = Mode.PURSUE
			# Cut across a turn, then transition to direct aim for the hitscan gun.
			var intercept := minf(distance / maxf(jet.speed, 150.0), 2.6)
			var lead: float = _skill.lead * intercept * smoothstep(3.0, 42.0, angle)
			direction = (offset + _motion * lead).normalized()
			# Match the bearing rate at gun range. Without this, proportional
			# steering settles behind a crossing target throughout a turn.
			if difficulty != Difficulty.NOVICE and distance < _skill.gun_range and angle < 20.0:
				var lateral := (_motion - jet.velocity).slide(offset.normalized())
				var response := 0.38 if difficulty == Difficulty.ACE else 0.34
				var aim := (offset + lateral * response).normalized()
				direction = aim.lerp(direction, smoothstep(6.0, 20.0, angle)).normalized()
			var closure: float = clampf((distance - 420.0) * 0.3, -70.0, _skill.closure)
			desired_speed = lerpf(_motion.length() + closure, profile.corner_speed, smoothstep(20.0, 85.0, angle))

	_steer(jet, direction, desired_speed, profile)
	if mode == Mode.PURSUE and _age <= _skill.reaction:
		_engage(jet, delta)
	else:
		_lock_time = 0.0
		_burst_left = 0.0


func _needs_pullout(jet: CharacterBody3D, profile: Dictionary) -> bool:
	var pos := jet.global_position
	var forward := -jet.global_basis.z
	if difficulty == Difficulty.NOVICE:
		return pos.y < 24.0 and forward.y < 0.0

	# Allow time to roll and arrest the descent. The slower-turning MiG must
	# start earlier, especially at high speed. Check the sea and upcoming ridges.
	var descent := maxf(-forward.y, 0.0)
	var rate: float = profile.pitch_rate * profile.turn_curve_min
	var radius: float = jet.speed / rate
	var arc_drop := radius * (1.0 - sqrt(maxf(0.0, 1.0 - descent * descent)))
	var buffer: float = 105.0 + jet.speed * (0.35 + descent * (0.5 + 1.2 / profile.roll_rate))
	if mode == Mode.RECOVER:
		buffer += 90.0
	if pos.y >= _terrain.summit + buffer + arc_drop:
		return false
	var floor_y := 0.0
	for i in 7:
		var point: Vector3 = pos + forward * jet.speed * 0.5 * i
		floor_y = maxf(floor_y, _terrain.sample_height(point.x, point.z))
	return pos.y < floor_y + buffer + arc_drop


func _steer(jet: CharacterBody3D, direction: Vector3, desired_speed: float, profile: Dictionary) -> void:
	# Resolve the aim into local axes. Bank to put the contact in the pitch
	# plane, using the nearer of positive and negative pitch to avoid long rolls.
	var aim := jet.global_basis.inverse() * direction
	var angle := Vector3.FORWARD.angle_to(aim)
	var bank := wrapf(atan2(-aim.x, aim.y), -PI * 0.5, PI * 0.5)
	var turn := Vector2(aim.x, aim.y).normalized()
	if turn.is_zero_approx() and aim.z > 0.0:
		turn.y = 1.0
	var limit: float = 1.0 if mode == Mode.RECOVER else _skill.authority
	stick.x = clampf(turn.y * angle * 2.5 / profile.pitch_rate, -limit, limit)
	stick.y = clampf(-turn.x * angle * 3.0 / profile.yaw_rate, -limit, limit)
	stick.z = clampf(bank * 2.4 / profile.roll_rate, -limit, limit) * smoothstep(0.07, 0.45, angle)

	# Brake into tight turns, then preserve enough energy to stay above stall.
	var safe_speed: float = profile.stall_speed + 55.0
	desired_speed = maxf(desired_speed, safe_speed)
	power = 0.0
	if jet.speed < safe_speed or jet.stalling:
		power = 1.0
	elif angle > 0.55 and jet.speed > profile.corner_speed + 25.0 and difficulty != Difficulty.NOVICE:
		power = -1.0
	elif jet.speed < desired_speed - 8.0:
		power = 1.0
	elif jet.speed > desired_speed + 20.0:
		power = -0.65


func _engage(jet: CharacterBody3D, delta: float) -> void:
	var offset := _contact - jet.global_position
	if difficulty != Difficulty.NOVICE:
		offset += _motion * _age
	var distance := offset.length()
	if distance > 280.0 and jet.targeting.has_firing_lock():
		_lock_time += delta
		if _lock_time >= _skill.missile_delay and _salvo_left <= 0.0 and not jet.launcher.reloading:
			fire_missile = true
			_salvo_left = _skill.salvo_gap
			_lock_time = 0.0
	else:
		_lock_time = 0.0

	var forward := -jet.global_basis.z
	var aligned := forward.dot(offset) > 0.0 and forward.cross(offset).length() < 12.0
	if distance < _skill.gun_range and aligned:
		if _pause_left <= 0.0:
			_burst_left = _skill.burst
			_pause_left = _burst_left + _skill.gun_pause
		fire_gun = _burst_left > 0.0
