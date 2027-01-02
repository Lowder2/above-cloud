extends Camera3D
## Chase / cockpit camera with spring smoothing, FOV kick, shake and
## terrain avoidance. Driven by the jet's flight state.

@export var jet: Node3D
@export var chase_distance := 16.5
@export var chase_height := 3.6
@export var cockpit_offset := Vector3(0.0, 0.95, -5.1)

## With the nose this far off the flight path, in radians, the chase view starts to stay with the
## path, and it does so in full. That is what makes a cobra visible from behind.
const PATH_VIEW := Vector2(0.17, 0.7)
const HIT_TILT := Vector3(0.085, 0.06, 0.055) # Radians at full strength.

var mode := 0
var _shake := 0.0
var _shake_time := 0.0
var _cam_pos := Vector3.ZERO
var _cam_basis := Basis.IDENTITY
var _cam_offset := Vector3(0.0, 4.5, 16.5)
var _look_angles := Vector2.ZERO
var _target_blend := 0.0
var _target_cam_hold := 0.0
## The target key has done something else. It is ignored until it is released.
var target_key_used := false
var _padlock_basis := Basis.IDENTITY
var _crash_time := 0.0


func _ready() -> void:
	token_resolve()
	top_level = true
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	snap_to_jet()


## Take the resting place behind the jet at once.
func snap_to_jet() -> void:
	_cam_offset = Vector3(0.0, chase_height, chase_distance)
	_cam_basis = jet.global_basis.orthonormalized()
	_cam_pos = jet.global_position + _cam_basis * _cam_offset
	global_transform = Transform3D(_cam_basis, _cam_pos)


func token_resolve() -> void:
	if jet == null:
		jet = get_parent() as Node3D


func toggle_mode() -> void:
	mode = 1 - mode
	shake(0.4)


func apply_aircraft_offsets(new_cockpit_offset: Vector3, new_chase_height: float, new_chase_distance: float) -> void:
	cockpit_offset = new_cockpit_offset
	chase_height = new_chase_height
	chase_distance = new_chase_distance
	if mode == 0:
		_cam_offset = Vector3(0.0, chase_height, chase_distance)
		if jet != null and is_instance_valid(jet):
			snap_to_jet()


func shake(amount: float) -> void:
	_shake = maxf(_shake, amount)


func _physics_process(delta: float) -> void:
	_shake = move_toward(_shake, 0.0, delta * 2.6)
	_shake_time += delta * 26.0

	if jet == null or not is_instance_valid(jet):
		return

	if jet.dead:
		_orbit_crash(delta)
		return
	_crash_time = 0.0

	var speed_ratio: float = jet.get_speed_ratio()
	var ab: float = jet.afterburner_level
	var target_fov := 72.0

	var target_basis: Basis = jet.global_basis.orthonormalized()
	var weight := 1.0 - exp(-10.0 * delta)
	_cam_basis = _cam_basis.slerp(_view_of_path(target_basis), weight).orthonormalized()

	# Ace Combat Y (Triangle) / Tab:
	# - Short press (tap): switch to the target the plane is currently looking at.
	# - Hold (>= 0.22s): padlock the camera onto the tracked target.
	const HOLD_THRESHOLD := 0.22
	var targeting: Node = jet.get_node_or_null("Targeting")
	var pressing_target_cam := Input.is_action_pressed("target_cam")
	if target_key_used:
		target_key_used = pressing_target_cam
		pressing_target_cam = false
		_target_cam_hold = 0.0
	if pressing_target_cam:
		_target_cam_hold += delta
	elif _target_cam_hold > 0.0:
		if _target_cam_hold < HOLD_THRESHOLD and targeting != null and targeting.has_method("select_target_in_view"):
			targeting.select_target_in_view()
		_target_cam_hold = 0.0

	var tracked: Node3D = null
	if targeting != null and is_instance_valid(targeting.tracked) and targeting.tracked.get("alive") != false:
		tracked = targeting.tracked
	var holding_target_cam := tracked != null and pressing_target_cam and _target_cam_hold >= HOLD_THRESHOLD
	_target_blend = move_toward(_target_blend, 1.0 if holding_target_cam else 0.0, delta * 9.0)

	# Ace Combat right-stick free look (springs back when released).
	var look_in := Vector2(
		Input.get_axis("look_left", "look_right"),
		Input.get_axis("look_up", "look_down")
	)
	var look_target := Vector2(-look_in.x * 1.45, -look_in.y * 0.85)
	_look_angles = _look_angles.lerp(look_target, 1.0 - exp(-9.0 * delta))
	var look_rot := Basis.from_euler(Vector3(_look_angles.y, _look_angles.x, 0.0))

	var normal_basis := (_cam_basis * look_rot).orthonormalized()
	if mode == 1:
		normal_basis = (target_basis * look_rot).orthonormalized()

	if holding_target_cam and tracked != null:
		var pivot: Vector3 = jet.global_position
		var to_target: Vector3 = tracked.current_position() - pivot
		if to_target.length_squared() > 1.0:
			var dir := to_target.normalized()
			var up_hint: Vector3 = jet.global_basis.y
			if absf(dir.dot(up_hint)) > 0.98:
				up_hint = -jet.global_basis.z if absf(dir.dot(-jet.global_basis.z)) < 0.95 else jet.global_basis.x
			_padlock_basis = Basis.looking_at(dir, up_hint).orthonormalized()

	var blend_smooth := smoothstep(0.0, 1.0, _target_blend)
	var final_basis := normal_basis.slerp(_padlock_basis, blend_smooth).orthonormalized()

	if mode == 0:
		# Track the offset using the final basis so holding Y keeps the jet
		# framed in the foreground while snapping rapidly onto the target.
		_cam_offset = _cam_offset.lerp(Vector3(0.0, chase_height, chase_distance), 1.0 - exp(-5.0 * delta))
		_cam_pos = _avoid_terrain(jet.global_position + final_basis * _cam_offset)
		target_fov = 64.0 + speed_ratio * 10.0 + ab * 6.0
	else:
		# Just ahead of the canopy glass, above the nose: lock directly to the jet.
		_cam_offset = _cam_offset.lerp(cockpit_offset, 1.0 - exp(-12.0 * delta))
		_cam_basis = target_basis
		_cam_pos = jet.global_position + target_basis * _cam_offset
		target_fov = 74.0 + speed_ratio * 6.0

	var g: float = jet.get_g_load()
	var shake_amp := _shake * 0.14 + maxf(g - 3.5, 0.0) * 0.002 + ab * 0.008
	var jitter := Vector3(sin(_shake_time * 1.7), cos(_shake_time * 2.3), sin(_shake_time * 0.9)) * shake_amp

	# Hits buffet the whole view, which reads far more clearly than moving the camera.
	var jolt := Basis.from_euler(jet.hit_buffet() * HIT_TILT)
	global_transform = Transform3D(final_basis * jolt, _cam_pos + final_basis * jitter)
	fov = lerpf(fov, clampf(target_fov + speed_ratio * 6.0, 55.0, 100.0), 1.0 - exp(-4.0 * delta))


func _view_of_path(attitude: Basis) -> Basis:
	if jet.aoa < PATH_VIEW.x:
		return attitude
	var nose := -attitude.z
	var axis: Vector3 = nose.cross(jet.course())
	axis = axis.normalized() if axis.length() > 0.001 else attitude.x
	return attitude.rotated(axis, jet.aoa * smoothstep(PATH_VIEW.x, PATH_VIEW.y, jet.aoa))


func _avoid_terrain(desired: Vector3) -> Vector3:
	var space := get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(jet.global_position, desired, 1, [jet.get_rid()])
	var hit := space.intersect_ray(query)
	var result := desired
	if not hit.is_empty():
		result = hit.position + Vector3.UP * 1.1
	result.y = maxf(result.y, 2.0)
	return result


func _orbit_crash(delta: float) -> void:
	_crash_time += delta
	var center: Vector3 = jet.global_position + Vector3.UP * 2.0
	# Start broadside to the original heading, then pull back to frame the blast.
	var nose := -jet.global_basis.z
	var angle := atan2(nose.x, -nose.z) - 0.38 + _crash_time * 0.32
	var distance := lerpf(34.0, 68.0, smoothstep(0.6, 3.0, _crash_time))
	var offset := Vector3(cos(angle), 0.32, sin(angle)) * distance
	_cam_pos = _avoid_terrain(center + offset)
	_cam_basis = Basis.looking_at(center - _cam_pos, Vector3.UP)
	global_transform = Transform3D(_cam_basis, _cam_pos)
	fov = lerpf(fov, 62.0, delta * 2.0)
