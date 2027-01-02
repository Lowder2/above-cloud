extends RefCounted
## The maneuvers of a Devil, flown with the AoA limiter off. Unlike the preset moves of
## enemy_pilot.gd these are for the fight: they make a chaser overshoot, keep the Devil behind a
## slower jet, or bring its nose to bear where no other jet can.
##
## COBRA    Rears up until it flies belly first, hangs there and drops back onto its course.
## KULBIT   Flips nose over tail once around, without leaving its course.
## J_TURN   Rears up, swings around on its tail and comes back the way it came.
## HOOK     Lies on its side and snaps the nose across the turn onto its target, guns first.

enum Move { NONE, COBRA, KULBIT, J_TURN, HOOK }
enum Step { SETTLE, PULL, HANG, RETURN }

const ROOM := 550.0 # Above the ground to start one...
const LEAST_ROOM := 220.0 # ...and to carry on.
const SPEEDS := Vector2(80.0, 260.0) # Above the stall speed.
const FLIP_SPEED := 120.0 # The least for a move that costs half of it.
const CHASED_RANGE := 950.0 # A hostile behind this close, with its nose on the jet, is a chaser.
const CHASED_ANGLE := 0.4
const BEHIND := 2.1 # Radians off the nose.
const CLOSE := 480.0 # Where a chaser or a jet ahead is about to be overshot.
const CLOSING := 12.0 # Metres per second faster than the jet ahead.
const HOOK_ANGLE := Vector2(0.4, 2.1)
const HOOK_RANGE := Vector2(160.0, 650.0)
const TURN_RANGE := Vector2(450.0, 2400.0)
const SETTLE_TIME := 0.5
const COBRA_ANGLE := 1.95
const COBRA_HANG := 0.75 # Long enough to lose the speed that puts it behind a chaser.
const J_ANGLE := 1.25
const J_TIME := 2.8
const HOOK_ROLL_TIME := 0.9
const HOOK_TIME := 1.75
const HOOK_LIMIT := 1.75 # Radians off the path, where it lets go.
const LONGEST := 6.0
const DONE := 0.16 # The nose is back on the path.

var move := Move.NONE
## The nose is on the target for now, so the pilot may shoot.
var aims := false
var flown := {} # How often each move was flown, for tests.

var _step := Step.SETTLE
var _time := 0.0 # In this step.
var _total := 0.0
var _turned := 0.0 # How far the nose has swung since the pull began.
var _last := Move.NONE


## The move that suits the situation, or NONE. The offset leads to the target.
func choose(jet: CharacterBody3D, offset: Vector3, motion: Vector3, prey: Node3D) -> Move:
	var profile: Dictionary = jet.aircraft_spec.flight_profile
	if profile.post_stall <= 0.0 or not jet._limiter_ready or jet.stalling:
		return Move.NONE
	if jet.speed < profile.stall_speed + SPEEDS.x or jet.speed > profile.stall_speed + SPEEDS.y:
		return Move.NONE
	var heading := -jet.global_basis.z
	var distance := offset.length()
	var angle := heading.angle_to(offset)
	var options: Array[Move] = []
	if absf(heading.y) < 0.55 and jet.speed > flip_speed(jet):
		var gap := _chaser_gap(jet, prey)
		if gap < CLOSE:
			options = [Move.COBRA, Move.KULBIT, Move.KULBIT]
		elif gap < CHASED_RANGE:
			options = [Move.J_TURN, Move.KULBIT]
		elif angle < 0.7 and distance < CLOSE and (jet.velocity - motion).dot(offset.normalized()) > CLOSING:
			options = [Move.KULBIT, Move.COBRA]
		elif angle > BEHIND and distance > TURN_RANGE.x and distance < TURN_RANGE.y:
			options = [Move.J_TURN]
	if options.is_empty() and angle > HOOK_ANGLE.x and angle < HOOK_ANGLE.y and distance > HOOK_RANGE.x and distance < HOOK_RANGE.y:
		options = [Move.HOOK]
	if options.size() > 1:
		options.erase(_last)
	return options.pick_random() if not options.is_empty() else Move.NONE


## Whether the jet has the speed for a cobra or a kulbit.
func can_flip(jet: CharacterBody3D) -> bool:
	return jet.aircraft_spec.flight_profile.post_stall > 0.0 and jet._limiter_ready and not jet.stalling and jet.speed > flip_speed(jet)


func flip_speed(jet: CharacterBody3D) -> float:
	return jet.aircraft_spec.flight_profile.stall_speed + FLIP_SPEED


## How close the nearest hostile behind is that points at the jet, or INF.
func _chaser_gap(jet: CharacterBody3D, prey: Node3D) -> float:
	var nearest := INF
	var rivals: Array = [prey]
	if jet.detailed: # Of a distant one, nobody would see the difference.
		rivals = jet.get_tree().get_nodes_in_group(jet.target_group)
	for rival in rivals:
		if not is_instance_valid(rival) or not rival.is_aircraft or rival.dead:
			continue
		var offset: Vector3 = rival.current_position() - jet.global_position
		var gap := offset.length()
		if gap < minf(nearest, CHASED_RANGE) and (-jet.global_basis.z).angle_to(offset) > BEHIND and (-rival.global_basis.z).angle_to(-offset) < CHASED_ANGLE:
			nearest = gap
	return nearest


func has_room(jet: CharacterBody3D, ground: float, room := ROOM) -> bool:
	# Where the path, not the nose, leads in the next two seconds.
	return jet.global_position.y + minf(jet.velocity.y, 0.0) * 2.0 > ground + room


func begin(choice: Move) -> void:
	move = choice
	flown[choice] = flown.get(choice, 0) + 1
	_last = choice
	_step = Step.SETTLE
	_time = 0.0
	_total = 0.0
	_turned = 0.0
	aims = false


func stop() -> void:
	move = Move.NONE
	aims = false


## Move the controls of the pilot. Ends by itself.
func fly(jet: CharacterBody3D, pilot: RefCounted, offset: Vector3, delta: float) -> void:
	var rate: float = jet.aircraft_spec.flight_profile.post_stall
	_time += delta
	_total += delta
	_turned += jet.turn_rates().x * delta
	aims = false
	pilot.stick = Vector3.ZERO
	pilot.power = 1.0
	pilot.limiter_off = _step != Step.SETTLE
	# Too slow: the limiter is back on by itself.
	if _total > LONGEST or (_step != Step.SETTLE and _time > 0.1 and not jet.limiter_off):
		stop()
		return
	match move:
		Move.COBRA:
			_fly_cobra(jet, pilot, rate)
		Move.KULBIT:
			_fly_kulbit(jet, pilot, rate)
		Move.J_TURN:
			_fly_j_turn(jet, pilot, offset, rate)
		Move.HOOK:
			_fly_hook(jet, pilot, offset, rate)
	if move == Move.NONE:
		pilot.limiter_off = false


func _next(step: Step) -> void:
	_step = step
	_time = 0.0


## Wings level first, unless the jet is in a steep turn. Then it rears up into the turn.
func _settle(jet: CharacterBody3D, pilot: RefCounted) -> void:
	var tilt := atan2(jet.global_basis.x.y, jet.global_basis.y.y)
	if absf(tilt) > 1.1 or absf(tilt) < 0.12 or _time > SETTLE_TIME:
		_turned = 0.0
		pilot.limiter_off = true
		_next(Step.PULL)
	else:
		pilot.stick.z = clampf(-tilt * 2.4 / jet.aircraft_spec.flight_profile.roll_rate, -1.0, 1.0)


## How far the nose still swings when the stick is let go now.
func _overswing(jet: CharacterBody3D, rate: float) -> float:
	var swing: float = jet.turn_rates().x
	return swing * absf(swing) / (2.0 * rate * jet.POST_STALL_ONSET)


## Lay the nose back onto the path.
func _return(jet: CharacterBody3D, pilot: RefCounted, rate: float) -> void:
	pilot.stick.x = clampf(-(jet.pitch_aoa() + _overswing(jet, rate)) * 3.0 / rate, -1.0, 1.0)
	if absf(jet.pitch_aoa()) < DONE or _time > 1.8:
		stop()


func _fly_cobra(jet: CharacterBody3D, pilot: RefCounted, rate: float) -> void:
	pilot.power = 0.0 if _step != Step.RETURN else 1.0
	match _step:
		Step.SETTLE:
			_settle(jet, pilot)
		Step.PULL:
			pilot.stick.x = 1.0
			if jet.aoa + _overswing(jet, rate) > COBRA_ANGLE:
				_next(Step.HANG)
		Step.HANG:
			if _time > COBRA_HANG:
				_next(Step.RETURN)
		Step.RETURN:
			_return(jet, pilot, rate)


func _fly_kulbit(jet: CharacterBody3D, pilot: RefCounted, rate: float) -> void:
	match _step:
		Step.SETTLE:
			_settle(jet, pilot)
		Step.PULL:
			pilot.stick.x = 1.0
			# The last part of the flip, where the nose comes up to the path from below.
			if _turned > PI * 1.2 and jet.pitch_aoa() < 0.0 and jet.pitch_aoa() + _overswing(jet, rate) > -0.1:
				_next(Step.RETURN)
		Step.RETURN:
			_return(jet, pilot, rate)


func _fly_j_turn(jet: CharacterBody3D, pilot: RefCounted, offset: Vector3, rate: float) -> void:
	match _step:
		Step.SETTLE:
			_settle(jet, pilot)
		Step.PULL:
			pilot.stick.x = 1.0
			if jet.aoa + _overswing(jet, rate) > J_ANGLE:
				_next(Step.RETURN)
		Step.RETURN:
			# From here on its tail, the shortest way to an upright jet that faces the target is
			# half roll and half yaw: it swings around like a door.
			var flat := Vector3(offset.x, clampf(offset.y, -offset.length() * 0.3, offset.length() * 0.3), offset.z)
			var goal := Basis.looking_at(flat.normalized())
			var error := Quaternion(jet.global_basis.orthonormalized().inverse() * goal)
			if error.w < 0.0:
				error = -error
			var turn := error.get_axis() * error.get_angle() if error.get_angle() > 0.001 else Vector3.ZERO
			pilot.stick = Vector3(clampf(turn.x * 2.5 / rate, -1.0, 1.0), clampf(turn.y * 2.5 / (rate * jet.POST_STALL_YAW), -1.0, 1.0),
				clampf(turn.z * 2.5 / jet.aircraft_spec.flight_profile.roll_rate, -1.0, 1.0))
			aims = (-jet.global_basis.z).angle_to(offset) < 0.3
			if (-jet.global_basis.z).angle_to(flat) < 0.14 or _time > J_TIME:
				stop()


func _fly_hook(jet: CharacterBody3D, pilot: RefCounted, offset: Vector3, rate: float) -> void:
	var aim := (offset * jet.global_basis).normalized() # Seen by the pilot.
	var bank := atan2(-aim.x, aim.y)
	pilot.stick.z = clampf(bank * 2.4 / jet.aircraft_spec.flight_profile.roll_rate, -1.0, 1.0)
	if _step == Step.SETTLE:
		pilot.stick.x = 0.35
		if absf(bank) < 0.25 or _time > HOOK_ROLL_TIME:
			pilot.limiter_off = true
			_next(Step.PULL)
		return
	var angle := Vector3.FORWARD.angle_to(aim)
	pilot.stick.z *= smoothstep(0.08, 0.4, angle)
	pilot.stick.x = clampf(atan2(aim.y, -aim.z) * 3.5 / rate, -1.0, 1.0)
	pilot.stick.y = clampf(-aim.x * 3.0 / (rate * jet.POST_STALL_YAW), -1.0, 1.0)
	aims = angle < 0.3
	if _time > HOOK_TIME or jet.aoa > HOOK_LIMIT:
		stop()
