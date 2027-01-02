extends Camera3D
## Watches the nearest dogfight from above an airport while the player waits for a runway. The
## player can look around, and it goes back to the fight after a while. landing.gd runs it.

const HEIGHT := 60.0
const RADIUS := 110.0 # It circles slowly over the apron...
const DRIFT := 0.05 # ...at this many radians per second.
const SIGHT := 14000.0
const IDLE_COST := 5000.0 # Metres that a jet without a target counts as farther away.
const KEEP_TIME := 9.0 # Seconds before it leaves a jet that is not fighting.
const FREE_TIME := 3.0 # Seconds without input before it goes back to the fight.
const ZOOM := Vector2(1.6, 55.0) # Field of view, far away and close.
const SHOWN := 130.0 # Metres around the jet that are in view.
const TRACK_RATE := 14.0 # Fast jets would leave such a narrow view otherwise.
const STICK_RATE := 1.6 # Radians per second.
const MOUSE_RATE := 0.0022
const STEEPEST := 1.45

var battle: Node3D
## May be gone. It stays complete while it is watched, however far away it is.
var subject: CharacterBody3D:
	set(value):
		if is_instance_valid(subject):
			subject.keep_detailed = _was_kept
		subject = value
		if subject:
			_was_kept = subject.keep_detailed
			subject.keep_detailed = true

var _was_kept := false
var _middle := Vector3.ZERO
var _angle := 0.0
var _yaw := 0.0
var _pitch := 0.1
var _free := 0.0 # Seconds for which the player still has the view.
var _kept := 0.0
var _seen := {} # Instance IDs of the jets that it has shown, so that every one gets its turn.
var _mouse := Vector2.ZERO


func start(over: Vector3) -> void:
	_middle = over
	_free = 0.0
	_mouse = Vector2.ZERO
	_seen.clear()
	subject = _find()
	_place(0.0)
	_follow(1.0)
	make_current()


func stop() -> void:
	subject = null


func step(delta: float) -> void:
	_kept += delta
	if not _can_watch(subject) or (_kept > KEEP_TIME and not _fights(subject)):
		subject = _find()
	_place(delta)
	var stick := Vector2(Input.get_axis("look_left", "look_right"), Input.get_axis("look_up", "look_down"))
	var turn := stick * STICK_RATE * delta + _mouse * MOUSE_RATE
	_mouse = Vector2.ZERO
	_free = FREE_TIME if turn.length() > 0.0001 else _free - delta
	if _free > 0.0:
		# A narrow view turns slowly, so that it stays as easy to aim.
		_yaw -= turn.x * fov / ZOOM.y
		_pitch = clampf(_pitch - turn.y * fov / ZOOM.y, -STEEPEST, STEEPEST)
		rotation = Vector3(_pitch, _yaw, 0.0)
	else:
		_follow(1.0 - exp(-TRACK_RATE * delta))


func look(motion: Vector2) -> void:
	_mouse += motion


## Go on to another jet.
func next() -> void:
	subject = _find()
	_free = 0.0


func _place(delta: float) -> void:
	_angle += DRIFT * delta
	position = _middle + Vector3(cos(_angle) * RADIUS, HEIGHT, sin(_angle) * RADIUS)


func _follow(share: float) -> void:
	var wide := ZOOM.y
	if _can_watch(subject):
		var way: Vector3 = subject.current_position() - position
		_yaw = lerp_angle(_yaw, atan2(-way.x, -way.z), share)
		_pitch = lerpf(_pitch, clampf(atan2(way.y, Vector2(way.x, way.z).length()), -STEEPEST, STEEPEST), share)
		wide = clampf(rad_to_deg(atan(SHOWN / maxf(way.length(), 1.0))), ZOOM.x, ZOOM.y)
	else: # Nobody is near. Look at the horizon.
		_pitch = lerpf(_pitch, 0.1, share)
	fov = lerpf(fov, wide, share)
	rotation = Vector3(_pitch, _yaw, 0.0)


func _can_watch(jet: Variant) -> bool:
	return is_instance_valid(jet) and not jet.dead and jet.run == null and jet.current_position().distance_to(_middle) < SIGHT


func _fights(jet: CharacterBody3D) -> bool:
	var prey: Variant = jet.targeting.tracked if jet.targeting else null
	return is_instance_valid(prey) and prey.is_aircraft


## The nearest jet that it has not shown yet, above all those that fight another one. After the last
## one it starts over.
func _find() -> CharacterBody3D:
	_kept = 0.0
	var best := _nearest_unseen()
	if best == null and not _seen.is_empty():
		_seen.clear()
		best = _nearest_unseen()
	if best:
		_seen[best.get_instance_id()] = true
	return best


func _nearest_unseen() -> CharacterBody3D:
	var best: CharacterBody3D
	var least := INF
	for jet: CharacterBody3D in battle.jets:
		if _seen.has(jet.get_instance_id()) or not _can_watch(jet):
			continue
		var cost: float = jet.current_position().distance_to(_middle) + (0.0 if _fights(jet) else IDLE_COST)
		if cost < least:
			least = cost
			best = jet
	return best
