extends RefCounted
## A pilot only observes the sensor and aircraft, then moves the stick and triggers.
## All distances in metres, times in seconds, control inputs in [-1, 1].

enum Difficulty { OFF, NOVICE, PILOT, ACE }
enum Mode { SEARCH, PURSUE, EXTEND, RECOVER, EVADE, SHOW }
## Preset moves flown for spectacle. They hold fire and never replace a dodge or a pullout.
enum Act { NONE, CLIMB, DIVE, ROLL, LOW, SPRINT, BRAKE, CRUISE }

## "evade" is the chance to break off and dodge, rolled once for each inbound missile.
## "brake" is the chance to slow almost to a stall instead, rolled when the pilot does not dodge.
## "acts" holds the odds of each preset move and "act_gap" the seconds between them.
## "rolls" is the most full rolls in a row. "low_height" and "low_time" shape a low pass.
const PROFILES := {
	Difficulty.NOVICE: {
		"threat": 1.0, "ally_priority": 0.80, "evade": 0.0,
		"reaction": 0.85, "lead": 0.0, "authority": 0.52, "closure": 35.0,
		"break_angle": 42.0, "break_time": 5.5, "commit": 5.0,
		"missile_delay": 4.5, "salvo_gap": 12.0,
		"gun_range": 420.0, "burst": 0.12, "gun_pause": 6.5,
		"brake": 0.6, "brake_hold": 2.0, "act_gap": Vector2(8.0, 14.0),
		"rolls": 1, "low_height": 140.0, "low_time": Vector2(4.0, 6.0),
		"acts": {Act.CRUISE: 4.0, Act.ROLL: 3.0, Act.SPRINT: 2.0, Act.CLIMB: 1.5, Act.DIVE: 1.0, Act.LOW: 1.0},
	},
	Difficulty.PILOT: {
		"threat": 2.0, "ally_priority": 0.50, "evade": 0.5,
		"reaction": 0.32, "lead": 0.38, "authority": 0.85, "closure": 85.0,
		"break_angle": 83.0, "break_time": 2.8, "commit": 7.0,
		"missile_delay": 1.85, "salvo_gap": 6.5,
		"gun_range": 790.0, "burst": 0.32, "gun_pause": 1.25,
		"brake": 0.25, "brake_hold": 1.0, "act_gap": Vector2(14.0, 24.0),
		"rolls": 2, "low_height": 95.0, "low_time": Vector2(6.0, 9.0),
		"acts": {Act.CRUISE: 1.5, Act.ROLL: 2.0, Act.SPRINT: 2.0, Act.CLIMB: 2.5, Act.DIVE: 2.0, Act.LOW: 2.0},
	},
	Difficulty.ACE: {
		"threat": 3.0, "ally_priority": 0.20, "evade": 0.8,
		"reaction": 0.16, "lead": 0.80, "authority": 1.0, "closure": 135.0,
		"break_angle": 110.0, "break_time": 1.4, "commit": 8.0,
		"missile_delay": 0.85, "salvo_gap": 4.8,
		"gun_range": 875.0, "burst": 0.38, "gun_pause": 0.90,
		"brake": 0.3, "brake_hold": 0.6, "act_gap": Vector2(18.0, 30.0),
		"rolls": 2, "low_height": 60.0, "low_time": Vector2(8.0, 12.0),
		"acts": {Act.CRUISE: 0.5, Act.ROLL: 2.0, Act.SPRINT: 1.5, Act.CLIMB: 3.0, Act.DIVE: 3.0, Act.LOW: 3.0},
	},
}

const ACT_LEAD := Vector2(0.8, 1.4) # Straight flight before a climb, dive or roll.
const CLIMB_TIME := Vector2(3.0, 5.0)
const DIVE_TIME := Vector2(3.0, 5.0)
const DIVE_ROOM := 700.0 # Needed above the highest summit.
const SPRINT_TIME := Vector2(5.0, 8.0)
const CRUISE_TIME := Vector2(2.0, 3.0)
const BRAKE_LIMIT := 7.0 # Seconds to slow down before giving up.
const STALL_MARGIN := 17.0 # The nose starts to drop below this.
const OBSTACLE_WARNING := 5.0 # Seconds. Objects rise more steeply than hills.

var stick := Vector3.ZERO
var power := 0.0
var fire_gun := false
var fire_missile := false
var drop_flares := false
var mode := Mode.SEARCH
var act := Act.NONE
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
var _noticed := {} # Instance IDs of inbound missiles already rolled for.
var _threats: Array = [] # Missiles being dodged, oldest first.
var _orbit_radius := randf_range(1500.0, 2500.0)
var _orbit_height := randf_range(-150.0, 450.0)
var _orbit_side: float = [-1.0, 1.0].pick_random()
var _lock_time := 0.0
var _salvo_left := 0.0
var _burst_left := 0.0
var _pause_left := 0.0
var _act_in := 0.0 # Until the next preset move.
var _act_lead := 0.0
var _act_left := 0.0
var _act_heading := Vector3.ZERO
var _act_side := 1.0
var _last_act := Act.NONE


func _init(level: Difficulty, aircraft: String, terrain: Node3D) -> void:
	difficulty = level
	_skill = PROFILES[level]
	aircraft_id = aircraft
	_terrain = terrain
	_act_in = _between(_skill.act_gap)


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
	_act_in -= delta
	# The inbound warning works even without an offensive target.
	var sampling := _sample_in <= 0.0
	if sampling:
		_sample_in = _skill.reaction
		# Novices never react to a missile.
		drop_flares = difficulty != Difficulty.NOVICE and jet.missile_inbound()
		_notice_missiles(jet)
	if not _threats.is_empty():
		_threats = _threats.filter(func(missile): return is_instance_valid(missile) and missile.target == jet)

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
	var home: Vector3 = jet.stage.return_point - jet.global_position
	var direction := home.normalized()
	var desired_speed := cruise
	var recovering := _needs_pullout(jet, profile)
	var returning: bool = Vector2(jet.position.x, jet.position.z).length() > jet.stage.radius - 450.0 or jet.position.y > jet.stage.ceiling - 300.0
	if recovering:
		mode = Mode.RECOVER
		_extend_left = 0.0
		_act_left = 0.0 # The move ends once the jet is clear of the ground.
		direction = (_flat(heading) + Vector3.UP * 0.85).normalized()
	elif not _threats.is_empty():
		mode = Mode.EVADE
		act = Act.NONE
		_extend_left = 0.0
		direction = _break_direction(jet, _threats[0].direction)
		desired_speed = profile.speed_max
	elif not returning and _performing(jet, delta):
		mode = Mode.SHOW
		_extend_left = 0.0
		direction = _act_direction(jet)
		desired_speed = _act_speed(jet, profile)
	elif returning or _age > 2.5:
		mode = Mode.SEARCH
		act = Act.NONE
		_extend_left = 0.0
		if jet.is_enemy and target == null and not returning:
			direction = _loiter_direction(jet)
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
		if _commit_left <= 0.0 and (overshoot or struggling or timid):
			mode = Mode.EXTEND
			_extend_left = _skill.break_time
			_commit_left = _extend_left + _skill.commit
			# Keep the exit course fixed, opening space before turning back in.
			_extend_heading = Vector3(heading.x, 0.23, heading.z).normalized()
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
	if mode == Mode.SHOW:
		_act_controls(jet, direction, profile)
	if mode == Mode.PURSUE and _age <= _skill.reaction:
		_engage(jet, delta)
	else:
		_lock_time = 0.0
		_burst_left = 0.0


func _notice_missiles(jet: CharacterBody3D) -> void:
	var inbound := {}
	for missile in jet.inbound:
		var id: int = missile.get_instance_id()
		inbound[id] = true
		if _noticed.has(id):
			continue
		if randf() < _skill.evade:
			_threats.append(missile)
		elif act != Act.BRAKE and randf() < _skill.brake:
			_begin_act(jet, Act.BRAKE)
	_noticed = inbound


## Whether a preset move is under way. Starts the next one when its time comes.
func _performing(jet: CharacterBody3D, delta: float) -> bool:
	if act == Act.NONE:
		if _act_in > 0.0 or _extend_left > 0.0 or _has_shot(jet):
			return false
		var choice := _pick_act(jet)
		if choice == Act.NONE:
			return false
		_begin_act(jet, choice)
	elif _act_lead > 0.0:
		_act_lead -= delta
	elif act != Act.LOW or jet.global_position.y < _floor_below(jet) + _skill.low_height * 2.0:
		# A low pass is timed from the bottom of its descent.
		_act_left -= delta
	if act == Act.BRAKE and jet.speed < _slow_speed(jet) + 10.0:
		_act_left = minf(_act_left, _skill.brake_hold)
	# Level off before handing back, since a Novice in a dive may never pull out.
	if _act_left > 0.0 or jet.global_basis.z.y > 0.12:
		return true
	act = Act.NONE
	_act_in = _between(_skill.act_gap)
	return false


func _begin_act(jet: CharacterBody3D, choice: Act) -> void:
	act = choice
	_act_heading = _flat(-jet.global_basis.z)
	_act_lead = _between(ACT_LEAD) if choice in [Act.CLIMB, Act.DIVE, Act.ROLL] else 0.0
	_act_side = [-1.0, 1.0].pick_random()
	match choice:
		Act.CLIMB:
			_act_left = _between(CLIMB_TIME)
		Act.DIVE:
			_act_left = _between(DIVE_TIME)
		Act.ROLL:
			# Allow a moment for the roll to build up.
			_act_left = randi_range(1, _skill.rolls) * TAU / jet.aircraft_spec.flight_profile.roll_rate + 0.3
		Act.LOW:
			_act_left = _between(_skill.low_time)
		Act.SPRINT:
			_act_left = _between(SPRINT_TIME)
			# Leave the fight behind, or blow straight through it when it lies ahead.
			var away := _flat(jet.global_position - _contact)
			if away.dot(_act_heading) > 0.0:
				_act_heading = away
		Act.BRAKE:
			_act_left = BRAKE_LIMIT
		Act.CRUISE:
			_act_left = _between(CRUISE_TIME)
	if choice != Act.BRAKE:
		_last_act = choice


func _pick_act(jet: CharacterBody3D) -> Act:
	if absf(jet.global_basis.z.y) > 0.5 or jet.stalling:
		return Act.NONE
	var height := jet.global_position.y
	var odds: Dictionary = _skill.acts.duplicate()
	odds.erase(_last_act)
	if height > jet.stage.ceiling - 1400.0:
		odds.erase(Act.CLIMB)
	if height < _terrain.summit + DIVE_ROOM:
		odds.erase(Act.DIVE)
	if _age > 2.5:
		odds.erase(Act.SPRINT) # No dogfight to leave.
	var roll := randf() * float(odds.values().reduce(func(sum, weight): return sum + weight, 0.0))
	for choice: Act in odds:
		roll -= odds[choice]
		if roll <= 0.0:
			return choice
	return Act.NONE


## Nobody throws away a missile shot or a target in the gun sight for show.
func _has_shot(jet: CharacterBody3D) -> bool:
	if _age > 2.5:
		return false
	if _salvo_left <= 0.0 and jet.targeting.lock_strength > 0.0:
		return true
	var offset := _contact - jet.global_position
	return offset.length() < _skill.gun_range and (-jet.global_basis.z).angle_to(offset) < 0.35


func _act_direction(jet: CharacterBody3D) -> Vector3:
	if _act_lead > 0.0 or _act_left <= 0.0:
		return _act_heading
	match act:
		Act.CLIMB:
			return (_act_heading * 0.3 + Vector3.UP).normalized()
		Act.DIVE:
			return (_act_heading * 0.5 + Vector3.DOWN).normalized()
		Act.LOW:
			return (_act_heading + Vector3.UP * _low_slope(jet)).normalized()
		Act.BRAKE:
			# Raise the nose to shed speed, then settle.
			var excess := smoothstep(0.0, 90.0, jet.speed - _slow_speed(jet))
			return (_act_heading + Vector3.UP * lerpf(0.08, 0.4, excess)).normalized()
	return _act_heading


func _act_speed(jet: CharacterBody3D, profile: Dictionary) -> float:
	match act:
		Act.CLIMB, Act.SPRINT:
			return profile.speed_ab
		Act.DIVE:
			return profile.speed_max
		Act.LOW, Act.ROLL:
			return profile.corner_speed + 90.0
	return jet.speed


func _act_controls(jet: CharacterBody3D, direction: Vector3, profile: Dictionary) -> void:
	if act == Act.BRAKE:
		power = clampf((_slow_speed(jet) - jet.speed) / 8.0, -1.0, 1.0)
	if act == Act.ROLL and _act_lead <= 0.0 and _act_left > 0.0:
		# A little back pressure opens the roll into a corkscrew.
		stick = Vector3(0.3, 0.0, _act_side)
	elif absf(direction.y) < 0.6:
		# Bring the wings level once the nose is on course.
		var tilt := atan2(jet.global_basis.x.y, jet.global_basis.y.y)
		var settled := 1.0 - smoothstep(0.07, 0.45, (-jet.global_basis.z).angle_to(direction))
		stick.z = clampf(stick.z - tilt * 2.0 / profile.roll_rate * settled, -1.0, 1.0)


func _slow_speed(jet: CharacterBody3D) -> float:
	return jet.aircraft_spec.flight_profile.stall_speed + STALL_MARGIN


## The gentlest path that clears everything in the next few seconds at the chosen height.
func _low_slope(jet: CharacterBody3D) -> float:
	var pos := jet.global_position
	var slope := -0.8
	for i in range(1, 8):
		var reach := maxf(jet.speed, 100.0) * 0.35 * i
		var point := pos + _act_heading * reach
		var ground: float = maxf(_terrain.safe_height(point.x, point.z), 0.0)
		slope = maxf(slope, (ground + _skill.low_height - pos.y) / reach)
	return minf(slope, 1.0)


func _floor_below(jet: CharacterBody3D) -> float:
	return maxf(_terrain.clearance_height(jet.global_position.x, jet.global_position.z), 0.0)


func _flat(heading: Vector3) -> Vector3:
	return Vector3(heading.x, 0.0, heading.z).normalized()


func _between(limits: Vector2) -> float:
	return randf_range(limits.x, limits.y)


## Turn across the missile's path, where it has to steer hardest to follow.
func _break_direction(jet: CharacterBody3D, incoming: Vector3) -> Vector3:
	var across := (-jet.global_basis.z).slide(incoming)
	if across.length() < 0.4:
		# Break in the current pitch plane to spend as little time rolling as possible.
		across = jet.global_basis.y.slide(incoming)
		if across.y < 0.0:
			across = -across
	return across.normalized()


## Circle near the player while waiting for a place among the hunters or an ally to fight.
func _loiter_direction(jet: CharacterBody3D) -> Vector3:
	var center: Vector3 = jet.battle.player.global_position
	var outward := Vector3(jet.global_position.x - center.x, 0.0, jet.global_position.z - center.z)
	var error := outward.length() / _orbit_radius - 1.0
	outward = outward.normalized()
	var direction := (outward.cross(Vector3.UP) * _orbit_side - outward * clampf(error * 2.0, -2.0, 2.0)).normalized()
	var height := clampf(center.y + _orbit_height, _terrain.summit + 150.0, jet.stage.ceiling - 450.0)
	direction.y = clampf((height - jet.global_position.y) / 800.0, -0.35, 0.35)
	return direction.normalized()


func _needs_pullout(jet: CharacterBody3D, profile: Dictionary) -> bool:
	var pos := jet.global_position
	var forward := -jet.global_basis.z
	var obstacle: float = _terrain.obstacle_ahead(pos, forward * jet.speed * OBSTACLE_WARNING)
	if act == Act.LOW and _act_left > 0.0 and obstacle < pos.y:
		return false # The low pass follows the terrain by itself.
	# Preset moves are rehearsed, so even a Novice starts their pullout in time.
	if difficulty == Difficulty.NOVICE and act == Act.NONE:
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
	var floor_y := maxf(obstacle, 0.0)
	for i in 7:
		var point: Vector3 = pos + forward * jet.speed * 0.5 * i
		floor_y = maxf(floor_y, _terrain.safe_height(point.x, point.z))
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
	var limit: float = 1.0 if mode in [Mode.RECOVER, Mode.SHOW] else _skill.authority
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
		if _lock_time >= _skill.missile_delay and _salvo_left <= 0.0 and jet.launcher.can_fire():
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
