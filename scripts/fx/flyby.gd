extends Node3D
## Doppler shift for whatever carries it, and a rush of air as it passes the camera.

const TOP_SPEED := 500.0 # Beyond this a faster pass adds no more pitch shift.
const COOLDOWN := 2.5

var sound: String
var lead: float ## Seconds from the start of the sound to its peak.
var pass_range: float
var min_speed: float ## Slower passes, such as a wingman drifting by, stay quiet.
## Multiply engine pitch by this. Above 1 while approaching and below 1 while leaving.
var doppler := 1.0
var _cooldown := 0.0


func _init(sound_name: String, peak_time: float, distance: float, speed: float) -> void:
	sound = sound_name
	lead = peak_time
	pass_range = distance
	min_speed = speed


func update(velocity: Vector3, delta: float) -> void:
	_cooldown -= delta
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	# The camera's own motion jumps on view changes, so use the aircraft it follows.
	var listener: Node3D = Global.jet
	var ear_velocity: Vector3 = listener.velocity if is_instance_valid(listener) else Vector3.ZERO
	var offset := global_position - camera.global_position
	var motion := velocity - ear_velocity
	var closing := clampf(-motion.dot(offset.normalized()), -TOP_SPEED, TOP_SPEED)
	doppler = lerpf(doppler, pow(2.0, closing / 1100.0), 1.0 - exp(-delta * 14.0))

	if _cooldown > 0.0 or motion.length() < min_speed:
		return
	var time_to_pass := -offset.dot(motion) / motion.length_squared()
	if time_to_pass <= 0.0 or time_to_pass > lead:
		return
	var miss := (offset + motion * time_to_pass).length()
	if miss < pass_range:
		_cooldown = COOLDOWN
		AudioBank.play_at(sound, global_position, pass_range * 0.45, -3.0, self)
