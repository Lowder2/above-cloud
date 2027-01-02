extends RefCounted
## Moves an AI jet along the ways of an airfield, in place of its pilot and the flight model: from
## a hangar to the runway and into the air, or from the air to the runway and into a hangar.
##
## The jet calls drive() in every step while this is its "run". airport.gd hands out the runways.

signal finished(run: RefCounted)

enum Phase { TAXI_OUT, WAIT, LINE_UP, TAKE_OFF, APPROACH, TAXI_IN, OVER }

const PLAN := preload("res://scripts/warfare/airfield_plan.gd")
const TAXI_SPEED := 22.0 # Metres per second. Brisk, so that there is something to see.
const CORNER_SPEED := 10.0
const ROLL_SPEED := 46.0 # Along the runway after landing, until the jet has to turn off.
const TAXI_PUSH := 5.0
const TAXI_BRAKE := 7.0
const AIR_BRAKE := 6.0
const ROTATE := 1.12 # Times the stall speed, for taking off. Landing jets touch down at the same.
const SPACE := 48.0 # Metres behind another jet.
const THERE := 0.05 # Metres from the end of a way on the ground.
const MOST_BANK := 1.05

var airport: Node3D
var jet: CharacterBody3D
var phase := Phase.TAXI_OUT
var runway := -1
var hangar := -1
var waited := 0.0 # For a runway.
var _way: Curve3D
var _length := 0.0
var _along := 0.0
var _wheels := 2.0 # The height of the jet above the ground.
var _measured: Node3D # The model that this is for. Distant jets have none.
var _touch_speed := 95.0
var _push := 10.0
var _rolled := 0.0 # Metres of a take-off on the ground.


func _init(base: Node3D, aircraft: CharacterBody3D) -> void:
	airport = base
	jet = aircraft
	var profile: Dictionary = jet.aircraft_spec.flight_profile
	_touch_speed = profile.stall_speed * ROTATE
	_push = clampf(profile.accel_rate * 0.33, 4.5, 12.0)
	_rolled = _touch_speed * _touch_speed / (2.0 * _push)
	_measure_wheels()


func _measure_wheels() -> void:
	if is_instance_valid(jet.model) and jet.model != _measured:
		_measured = jet.model
		jet.model.lower_gear(true) # It may not have its wheels yet.
		_wheels = -jet.model.wheel_height()
		if phase == Phase.TAKE_OFF:
			jet.model.lower_gear(jet.gear_down)


## Start inside a hangar.
func depart(from: int) -> void:
	hangar = from
	phase = Phase.TAXI_OUT
	_take(PLAN.way_out(airport.runways, hangar))
	jet.speed = 0.0
	jet.run = self
	jet.set_gear(true)
	_place(1.0)


## Start in the air. The runway and the hangar are this jet's already.
func arrive() -> void:
	phase = Phase.APPROACH
	var into: Transform3D = airport.global_transform.affine_inverse()
	var here: Vector3 = into * jet.global_position - Vector3.UP * _wheels
	_take(PLAN.approach(airport.runways, runway, here, into.basis * -jet.global_basis.z))
	jet.run = self


func on_ground() -> bool:
	return phase not in [Phase.APPROACH, Phase.OVER] and (phase != Phase.TAKE_OFF or _along < _rolled)


## Whether others on the taxiway have to mind this jet.
func is_taxiing() -> bool:
	return phase in [Phase.TAXI_OUT, Phase.WAIT, Phase.LINE_UP] or (phase == Phase.TAXI_IN and _left_runway())


func _left_runway() -> bool:
	return _along > PLAN.TOUCHDOWN + PLAN.TAXIWAY_END - PLAN.CORNER


func _take(way: Curve3D) -> void:
	_way = way
	_length = way.get_baked_length()
	_along = 0.0


func drive(delta: float) -> void:
	_measure_wheels() # It may have been a distant jet until now.
	var wanted := 0.0
	var push := TAXI_PUSH
	var brake := TAXI_BRAKE
	jet.throttle = 0.16
	match phase:
		Phase.TAXI_OUT, Phase.LINE_UP:
			wanted = _taxi_speed()
			if _along >= _length - THERE:
				_next()
		Phase.WAIT:
			waited += delta
			runway = airport.claim(self)
			if runway >= 0:
				phase = Phase.LINE_UP
				_take(PLAN.line_up(airport.runways, runway))
				airport.leave_hangar(self)
		Phase.TAKE_OFF:
			var burner: bool = jet.aircraft_spec.get("afterburner", true)
			jet.throttle = 1.0
			jet.afterburner_level = move_toward(jet.afterburner_level, 1.0 if burner else 0.0, delta)
			wanted = minf(_touch_speed * 2.0, jet.aircraft_spec.flight_profile.speed_max * 0.8)
			push = _push
			if _along > _rolled + 450.0:
				jet.set_gear(false)
				airport.release(self)
			if _along >= _length - 2.0:
				_leave()
				return
		Phase.APPROACH:
			jet.throttle = 0.4
			jet.afterburner_level = 0.0
			wanted = sqrt(_touch_speed * _touch_speed + 2.0 * AIR_BRAKE * maxf(_length - _along - 60.0, 0.0))
			wanted = minf(wanted, maxf(jet.speed, _touch_speed * 2.2))
			push = 14.0
			brake = 24.0
			if _length - _along < 4200.0:
				jet.set_gear(true)
			if _along >= _length - THERE:
				phase = Phase.TAXI_IN
				_take(PLAN.way_in(airport.runways, runway, hangar))
				if jet.detailed:
					AudioBank.play_at("touchdown", jet.global_position, 90.0, -4.0)
		Phase.TAXI_IN:
			var turn_off := PLAN.TOUCHDOWN + PLAN.TAXIWAY_END - PLAN.CORNER
			if not _left_runway():
				wanted = minf(ROLL_SPEED, sqrt(CORNER_SPEED * CORNER_SPEED + 8.0 * maxf(turn_off - _along, 0.0)))
			else:
				airport.release(self)
				wanted = _taxi_speed()
			if _along >= _length - THERE:
				_end()
				return
	jet.speed = move_toward(jet.speed, wanted, (push if wanted > jet.speed else brake) * delta)
	_along = minf(_along + jet.speed * delta, _length)
	_place(1.0 - exp(-5.0 * delta))


## Slow in corners, and behind others.
func _taxi_speed() -> float:
	var turn := _heading(_along).angle_to(_heading(minf(_along + 24.0, _length)))
	var wanted := CORNER_SPEED if turn > 0.2 else TAXI_SPEED
	wanted = minf(wanted, sqrt(8.0 * airport.room_ahead(self, SPACE)))
	return minf(wanted, sqrt(4.0 * maxf(_length - _along, 0.25)))


func _next() -> void:
	if phase == Phase.TAXI_OUT:
		phase = Phase.WAIT
		waited = 0.0
	else:
		phase = Phase.TAKE_OFF
		_take(PLAN.departure(airport.runways, runway, _rolled))


## The pilot takes over in the air.
func _leave() -> void:
	airport.release(self)
	phase = Phase.OVER
	jet.run = null
	finished.emit(self)


## In the hangar.
func _end() -> void:
	phase = Phase.OVER
	jet.speed = 0.0
	jet.velocity = Vector3.ZERO
	finished.emit(self)


func _heading(along: float) -> Vector3:
	var from := clampf(along - 2.0, 0.0, _length - 4.0)
	return (_way.sample_baked(from + 4.0) - _way.sample_baked(from)).normalized()


func _place(weight: float) -> void:
	var heading := _heading(_along)
	var pose := Basis.looking_at(heading)
	if not on_ground():
		var reach := maxf(jet.speed * 0.6, 20.0)
		var ahead := _heading(_along + reach)
		var turn := Vector2(heading.x, heading.z).angle_to(Vector2(ahead.x, ahead.z))
		pose *= Basis(Vector3.BACK, clampf(-atan(turn / reach * jet.speed * jet.speed / 9.8), -MOST_BANK, MOST_BANK))
		if phase == Phase.APPROACH:
			pose *= Basis(Vector3.RIGHT, 0.05 + 0.07 * smoothstep(500.0, 100.0, _length - _along))
		else:
			pose *= Basis(Vector3.RIGHT, 0.06)
	var frame: Basis = airport.global_basis
	jet.global_basis = jet.global_basis.orthonormalized().slerp((frame * pose).orthonormalized(), weight).orthonormalized()
	jet.global_position = airport.to_global(_way.sample_baked(_along) + Vector3.UP * _wheels)
	jet.velocity = frame * heading * jet.speed
