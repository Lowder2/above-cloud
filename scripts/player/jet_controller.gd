extends CharacterBody3D
## Arcade flight model: bank-to-turn, energy bleed, afterburner, stall sink,
## automatic recovery and generous respawns. All pilots fly this same model.

signal crashed(position: Vector3, impact_speed: float)
signal respawned
signal state_changed

const EXPLOSION := preload("res://scripts/fx/explosion.gd")
const WRECK := preload("res://scripts/fx/aircraft_wreck.gd")
const AIRCRAFT_CATALOG := preload("res://scripts/player/aircraft_catalog.gd")
const GLB_JET_MODEL := preload("res://scripts/player/glb_jet_model.gd")
const AI_PILOT := preload("res://scripts/ai/enemy_pilot.gd")
const FLARE := preload("res://scripts/weapons/flare.gd")
const FLYBY := preload("res://scripts/fx/flyby.gd")
const FLARE_COOLDOWN := 4.0
const FLARE_DIVERSION_CHANCE := 0.90
const PLAYER_HEALTH := 18
const AI_HEALTH := 6
const SPEED_MIN := 48.0
const SPEED_IDLE := 166.67  # 600 km/h Ace Combat idle cruise speed.
const STALL_SPEED := 88.0
const STALL_RECOVER_SPEED := 102.0
const SPEED_MAX := 372.0
const SPEED_AB := 505.0
const CEILING := 4300.0
const WORLD_RADIUS := 6800.0
const BODY_VAPOR_SPEED_START := 150.0
const BODY_VAPOR_SPEED_FULL := 240.0
const BODY_VAPOR_G_START := 7.0
const BODY_VAPOR_G_FULL := 12.5
const TIP_VAPOR_SPEED_START := 130.0
const TIP_VAPOR_SPEED_FULL := 210.0
const TIP_VAPOR_G_START := 5.0
const TIP_VAPOR_G_FULL := 9.0
const MAX_CLOUD_SPEED_LOSS := 0.03

var model: Node3D
var wreck: WRECK
## Set by the world for every AI jet. Distant jets in a large battle run the same
## pilot and flight model through far_step(), without a model, audio or physics body.
var battle: Node3D
var detailed := true
var inbound := {}
var far_slot := -1
var far_time := 0.0
var aircraft_spec: Dictionary = {}
@onready var camera_rig: Camera3D = get_node_or_null("CameraRig")
@onready var gun: Node3D = $Gun
@onready var launcher: Node3D = $Launcher
@onready var targeting: Node = $Targeting

# Per-aircraft flight performance parameters (defaults match F-35A handling).
var _speed_min := SPEED_MIN
var _speed_idle := SPEED_IDLE
var _stall_speed := STALL_SPEED
var _stall_recover_speed := STALL_RECOVER_SPEED
var _speed_max := SPEED_MAX
var _speed_ab := SPEED_AB
var _pitch_rate := 0.92
var _roll_rate := 1.95
var _yaw_rate := 0.30
var _pitch_accel := 2.6
var _roll_accel := 4.5
var _yaw_accel := 1.2
var _corner_speed := 165.0
var _turn_curve_max := 1.14
var _turn_curve_min := 0.72
var _high_g_bonus := 0.45
var _high_g_drag_mult := 1.0
var _g_drag := 2.1
var _accel_rate := 44.0
var _ab_accel_bonus := 92.0
var _throttle_up_rate := 0.65
var _throttle_down_rate := 0.55
var _ab_spool_rate := 2.4
var _stall_authority := 0.34
var _stall_nose_drop := 0.42

var speed := 260.0
var throttle := 0.68
var afterburner_level := 0.0
var g_load := 1.0
var dead := false
var alive: bool:
	get: return not dead
var max_health: int:
	get: return AI_HEALTH if pilot else PLAYER_HEALTH
var health := PLAYER_HEALTH
var pilot: AI_PILOT
var is_enemy := false
var target_group: StringName = &"targets"
var weapon_mask := 1 | 8
var fire_gun := false
var fire_missile := false
var drop_flares := false
var flare_cooldown := 0.0
var _thrust := 0.0
var _brake := 0.0
var invulnerable := 0.0
var mouse_flight := false
var spawn_transform := Transform3D.IDENTITY
var out_of_bounds := false
var too_high := false
var stalling := false
var cloud_volume: Node3D
var cloud_density := 0.0
var _cloud_buffet_time := 0.0
var _stall_time := 0.0

var _pitch_vel := 0.0
var _roll_vel := 0.0
var _yaw_vel := 0.0
var _pitch_cmd := 0.0
var _roll_cmd := 0.0
var _yaw_cmd := 0.0
var _mouse_stick := Vector2.ZERO
var _respawn_left := 0.0
var _engine: AudioStreamPlayer3D
var _turbine: AudioStreamPlayer3D
var _afterburner: AudioStreamPlayer3D
var _wind: AudioStreamPlayer3D
var _alarm: AudioStreamPlayer
var _flare_sound: AudioStreamPlayer3D
var _flyby: FLYBY


func configure_ai(difficulty: int, aircraft_id: String, terrain: Node3D, hostile: bool) -> void:
	# Called before entering the tree, so only the player owns a camera and probe.
	pilot = AI_PILOT.new(difficulty, aircraft_id, terrain)
	is_enemy = hostile
	health = max_health
	if is_enemy:
		target_group = &"friendlies"
		weapon_mask = 1 | 2
	$CameraRig.free()
	$ReflectionProbe.free()


func _ready() -> void:
	collision_layer = 8 if is_enemy else 2
	collision_mask = 1
	motion_mode = MOTION_MODE_FLOATING
	floor_snap_length = 0.0
	up_direction = Vector3.UP
	add_to_group("targets" if is_enemy else "friendlies")
	if not is_enemy:
		add_to_group("allies" if pilot else "player_jet")
	if pilot:
		targeting.target_changed.connect(pilot.on_target_changed)
	apply_aircraft(pilot.aircraft_id if pilot else Settings.selected_aircraft)
	if detailed:
		_build_audio()
	else:
		_set_active(false)
	set_process_unhandled_input(pilot == null)
	if not pilot:
		mouse_flight = Settings.mouse_flight
		Global.registry = self


func apply_aircraft(aircraft_id: String) -> void:
	var spec := AIRCRAFT_CATALOG.get_by_id(aircraft_id)
	if spec.is_empty():
		return
	aircraft_spec = spec

	if detailed:
		_mount_model(spec)

	# Sync collision hull bounds for the active airframe.
	var col_node := get_node_or_null("Collision") as CollisionShape3D
	if col_node != null and col_node.shape is BoxShape3D:
		var box := col_node.shape.duplicate() as BoxShape3D
		box.size = spec.get("collision_size", box.size)
		col_node.shape = box
		col_node.position = spec.get("collision_offset", Vector3.ZERO)

	# Sync camera offsets so cockpit/chase views frame each airframe cleanly.
	if camera_rig != null and camera_rig.has_method("apply_aircraft_offsets"):
		camera_rig.apply_aircraft_offsets(
			spec.get("cockpit_offset", Vector3(0.0, 0.95, -5.1)),
			float(spec.get("chase_height", 3.6)),
			float(spec.get("chase_distance", 16.5))
		)

	# Sync gun muzzles.
	if gun != null:
		var muzzles: Array = spec.get("muzzle_offsets", [])
		var markers := gun.get_children().filter(func(c): return c is Marker3D)
		for i in mini(markers.size(), muzzles.size()):
			markers[i].position = muzzles[i]

	# Sync missile hardpoints.
	if launcher != null:
		var hardpoints: Array = spec.get("hardpoint_offsets", [])
		var points: Array[Marker3D] = launcher.hardpoints
		for i in mini(points.size(), hardpoints.size()):
			points[i].position = hardpoints[i]

	_apply_flight_profile(spec.get("flight_profile", {}))


func _mount_model(spec: Dictionary) -> void:
	var old_model := get_node_or_null("JetModel")
	var child_idx := 1
	if old_model != null:
		child_idx = old_model.get_index()

	var need_replace := true
	if old_model != null and old_model.get_script() == GLB_JET_MODEL:
		var cur_spec: Variant = old_model.get("aircraft_spec")
		if cur_spec is Dictionary and cur_spec.get("id", "") == spec.id:
			need_replace = false

	if need_replace:
		if old_model != null:
			remove_child(old_model)
			old_model.queue_free()
		var glb_wrapper: Node3D = battle.take_model(spec.id) if battle else null
		if glb_wrapper == null:
			glb_wrapper = GLB_JET_MODEL.new()
			glb_wrapper.configure(spec)
		glb_wrapper.name = "JetModel"
		add_child(glb_wrapper)
		move_child(glb_wrapper, clampi(child_idx, 0, get_child_count() - 1))
		model = glb_wrapper
	else:
		model = old_model


func _apply_flight_profile(profile: Dictionary) -> void:
	_speed_min = float(profile.get("speed_min", SPEED_MIN))
	_speed_idle = float(profile.get("speed_idle", SPEED_IDLE))
	_stall_speed = float(profile.get("stall_speed", STALL_SPEED))
	_stall_recover_speed = float(profile.get("stall_recover_speed", STALL_RECOVER_SPEED))
	_speed_max = float(profile.get("speed_max", SPEED_MAX))
	_speed_ab = float(profile.get("speed_ab", SPEED_AB))
	_pitch_rate = float(profile.get("pitch_rate", 0.92))
	_roll_rate = float(profile.get("roll_rate", 1.95))
	_yaw_rate = float(profile.get("yaw_rate", 0.30))
	_pitch_accel = float(profile.get("pitch_accel", 2.6))
	_roll_accel = float(profile.get("roll_accel", 4.5))
	_yaw_accel = float(profile.get("yaw_accel", 1.2))
	_corner_speed = float(profile.get("corner_speed", 165.0))
	_turn_curve_max = float(profile.get("turn_curve_max", 1.14))
	_turn_curve_min = float(profile.get("turn_curve_min", 0.72))
	_high_g_bonus = float(profile.get("high_g_bonus", 0.45))
	_high_g_drag_mult = float(profile.get("high_g_drag_mult", 1.0))
	_g_drag = float(profile.get("g_drag", 2.1))
	_accel_rate = float(profile.get("accel_rate", 44.0))
	_ab_accel_bonus = float(profile.get("ab_accel_bonus", 92.0))
	_throttle_up_rate = float(profile.get("throttle_up_rate", 0.65))
	_throttle_down_rate = float(profile.get("throttle_down_rate", 0.55))
	_ab_spool_rate = float(profile.get("ab_spool_rate", 2.4))
	_stall_authority = float(profile.get("stall_authority", 0.34))
	_stall_nose_drop = float(profile.get("stall_nose_drop", 0.42))
	speed = clampf(speed, _speed_min, _speed_ab)


func _set_active(active: bool) -> void:
	# Disabling the branch also takes its body out of the physics world.
	process_mode = PROCESS_MODE_INHERIT if active else PROCESS_MODE_DISABLED


## Swap between a complete aircraft and one the battle simulates and draws in bulk.
func set_detailed(value: bool) -> void:
	if detailed == value:
		return
	detailed = value
	_set_active(value)
	if value:
		_mount_model(aircraft_spec)
		gun.build_effects()
		_build_audio()
		return
	for sound in [_engine, _turbine, _afterburner, _wind, _alarm, _flare_sound, _flyby]:
		if sound:
			sound.queue_free()
	gun.cease_fire()
	model.clear_trails()
	model.set_afterburner(0.0)
	remove_child(model)
	battle.return_model(aircraft_spec.id, model)
	model = null


func _build_audio() -> void:
	_engine = AudioStreamPlayer3D.new()
	_engine.stream = AudioBank.stream("engine")
	# Other aircraft need to carry over the player's own engine.
	_engine.unit_size = 80.0 if pilot else 32.0
	_engine.max_distance = 2200.0
	_engine.volume_db = -11.0
	_engine.max_db = 3.0 if pilot else -1.0
	add_child(_engine)
	_engine.play()

	_turbine = AudioStreamPlayer3D.new()
	_turbine.stream = AudioBank.stream("turbine")
	_turbine.unit_size = 24.0
	_turbine.max_distance = 900.0
	_turbine.volume_db = -18.0
	add_child(_turbine)
	_turbine.play()

	_afterburner = AudioStreamPlayer3D.new()
	_afterburner.stream = AudioBank.stream("afterburner")
	_afterburner.unit_size = 100.0 if pilot else 40.0
	_afterburner.max_distance = 2600.0
	_afterburner.volume_db = -60.0
	_afterburner.max_db = 3.0 if pilot else 0.0
	add_child(_afterburner)
	_afterburner.play()

	_wind = AudioStreamPlayer3D.new()
	_wind.stream = AudioBank.stream("wind")
	_wind.unit_size = 40.0
	_wind.max_distance = 500.0
	_wind.volume_db = -28.0
	add_child(_wind)
	_wind.play()

	_alarm = AudioStreamPlayer.new()
	_alarm.stream = AudioBank.stream("alarm")
	_alarm.volume_db = -12.0
	add_child(_alarm)

	_flare_sound = AudioStreamPlayer3D.new()
	_flare_sound.stream = AudioBank.stream("flares")
	_flare_sound.unit_size = 30.0
	_flare_sound.max_distance = 900.0
	add_child(_flare_sound)

	if pilot:
		_flyby = FLYBY.new("jet_flyby", 0.55, 220.0, 140.0)
		add_child(_flyby)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("camera_toggle"):
		camera_rig.toggle_mode()
	elif event.is_action_pressed("toggle_mouse_flight"):
		mouse_flight = not mouse_flight
		Settings.mouse_flight = mouse_flight
		Settings._save_settings()
		AudioBank.play_ui("click")
	elif event is InputEventMouseMotion and mouse_flight and not dead:
		_mouse_stick.x += event.relative.x * 0.055
		_mouse_stick.y -= event.relative.y * 0.055
		_mouse_stick = _mouse_stick.limit_length(1.0)


func _physics_process(delta: float) -> void:
	invulnerable = maxf(invulnerable - delta, 0.0)

	if dead:
		if pilot:
			return
		if is_instance_valid(wreck):
			global_position = wreck.global_position
		_respawn_left -= delta
		if _respawn_left <= 0.0 or Input.is_action_just_pressed("respawn"):
			respawn()
		return

	if is_instance_valid(cloud_volume):
		cloud_density = move_toward(cloud_density, cloud_volume.density_at(global_position), delta * 2.5)
	flare_cooldown = maxf(flare_cooldown - delta, 0.0)
	_read_controls(delta)
	_handle_throttle(delta)
	_update_turn_rates(delta)
	global_basis = _turned_basis(delta)
	_handle_energy(delta)
	_update_velocity()
	move_and_slide()

	if invulnerable <= 0.0:
		if get_slide_collision_count() > 0 and speed > 26.0:
			_crash()
			return
		if global_position.y < 2.2:
			_crash()
			return

	if drop_flares and is_zero_approx(flare_cooldown):
		_release_flares()
	_update_effects(delta)


## One simulation step for a distant jet. Finish the motion that was drawn since the
## last step, then let the pilot choose the next one, so its path never jumps.
func far_step(delta: float) -> void:
	invulnerable = maxf(invulnerable - delta, 0.0)
	flare_cooldown = maxf(flare_cooldown - delta, 0.0)
	var point := global_position + velocity * delta
	global_transform = Transform3D(_turned_basis(delta), point)
	if point.y < 2.2 or (point.y < battle.summit and point.y < battle.terrain.sample_height(point.x, point.z)):
		_crash()
		return
	targeting._physics_process(delta)
	_read_controls(delta)
	_handle_throttle(delta)
	_update_turn_rates(delta)
	_handle_energy(delta)
	_update_velocity()
	launcher._physics_process(delta)
	gun.far_fire(delta)
	if drop_flares and is_zero_approx(flare_cooldown):
		_release_flares()


## Distant jets move between steps. Use this for anything the player sees or aims at.
func current_position() -> Vector3:
	return global_position if detailed else global_position + velocity * (battle.now - far_time)


func turn_rates() -> Vector3:
	return Vector3(_pitch_vel, _yaw_vel, _roll_vel)


func _update_velocity() -> void:
	var forward := -global_basis.z
	var sink := 0.0
	if stalling:
		var stall_depth := clampf((_stall_recover_speed - speed) / maxf(_stall_recover_speed - _speed_min, 1.0), 0.15, 1.0)
		sink = 28.0 + stall_depth * 52.0
	elif speed < 120.0:
		sink = clampf(120.0 - speed, 0.0, 120.0) * 0.25
	velocity = forward * speed + Vector3.DOWN * sink


func _read_controls(delta: float) -> void:
	var stick: Vector3
	if pilot:
		pilot.update(self, delta)
		stick = pilot.stick
		_thrust = clampf(pilot.power, 0.0, 1.0)
		_brake = clampf(-pilot.power, 0.0, 1.0)
		fire_gun = pilot.fire_gun
		fire_missile = pilot.fire_missile
		drop_flares = pilot.drop_flares
	else:
		stick.x = Input.get_axis("pitch_down", "pitch_up") + _mouse_stick.y
		stick.y = Input.get_axis("yaw_right", "yaw_left")
		stick.z = Input.get_axis("roll_right", "roll_left") - _mouse_stick.x
		if Settings.invert_pitch:
			stick.x = -stick.x
		_mouse_stick = _mouse_stick.move_toward(Vector2.ZERO, delta * 1.5)
		_thrust = Input.get_action_strength("throttle_up")
		_brake = Input.get_action_strength("throttle_down")
		fire_gun = Input.is_action_pressed("fire_gun")
		fire_missile = Input.is_action_just_pressed("fire_missile")
		drop_flares = Input.is_action_just_pressed("drop_flares")
	_pitch_cmd = clampf(stick.x, -1.0, 1.0)
	_roll_cmd = clampf(stick.z, -1.0, 1.0)
	_yaw_cmd = clampf(stick.y, -1.0, 1.0)


func _handle_throttle(delta: float) -> void:
	# Ace Combat throttle: release both triggers/keys to return to idle cruise.
	var up := _thrust
	var down := _brake
	var idle_throttle := (_speed_idle - 42.0) / maxf(_speed_max - 42.0, 1.0)
	if up > 0.05 and up >= down:
		throttle = minf(throttle + delta * _throttle_up_rate * up, 1.0)
	elif down > 0.05:
		throttle = maxf(throttle - delta * _throttle_down_rate * down, 0.0)
	else:
		throttle = move_toward(throttle, idle_throttle, delta * 0.45)
	var ab_target := up if (throttle >= 0.985 and up > 0.85) else 0.0
	afterburner_level = move_toward(afterburner_level, ab_target, delta * _ab_spool_rate)


func _update_turn_rates(delta: float) -> void:
	# Stall state with hysteresis so recovery feels deliberate and crisp.
	if not stalling and speed < _stall_speed:
		stalling = true
	elif stalling and speed >= _stall_recover_speed:
		stalling = false
		_stall_time = 0.0

	# Ace Combat-style arcade handling parameterized per aircraft:
	# - Best, sharpest pitch/turn rate is at lower combat/corner speed.
	# - Holding airbrake while turning triggers a High-G Turn: sharper turn, heavy speed bleed.
	# - High speed widens the turn and stiffens pitch slightly.
	# - Near/in stall, controls turn heavy and mushy.
	var high_g_factor := _brake * clampf(absf(_pitch_cmd) * 1.25, 0.0, 1.0)
	if stalling:
		high_g_factor = 0.0
	var turn_curve := clampf(_turn_curve_max - maxf(speed - _corner_speed, 0.0) / 820.0, _turn_curve_min, _turn_curve_max)
	turn_curve *= (1.0 + high_g_factor * _high_g_bonus)
	var roll_curve := clampf(0.88 + (speed / 450.0) * 0.16, 0.85, 1.04)
	if stalling:
		turn_curve *= _stall_authority
		roll_curve *= _stall_authority
	elif speed < (_stall_speed + 32.0):
		var low_t := clampf((speed - _stall_speed) / 32.0, 0.0, 1.0)
		turn_curve *= lerpf(0.62, 1.0, low_t)
		roll_curve *= lerpf(0.65, 1.0, low_t)

	var pitch_target := _pitch_cmd * _pitch_rate * turn_curve
	var roll_target := _roll_cmd * _roll_rate * roll_curve
	var yaw_target := _yaw_cmd * _yaw_rate * turn_curve

	_pitch_vel = move_toward(_pitch_vel, pitch_target, (_pitch_accel * 0.54 if stalling else _pitch_accel) * delta)
	_roll_vel = move_toward(_roll_vel, roll_target, (_roll_accel * 0.49 if stalling else _roll_accel) * delta)
	_yaw_vel = move_toward(_yaw_vel, yaw_target, (_yaw_accel * 0.58 if stalling else _yaw_accel) * delta)


func _turned_basis(delta: float) -> Basis:
	# Ace Combat / true local-axis attitude control:
	# - Pitch rotates around the jet's own right axis (+X), so banking right
	#   and pulling up turns right naturally and loops have no gimbal lock.
	# - Roll rotates around the jet's own longitudinal axis (+Z); no auto-level.
	# - Yaw rotates around the jet's own up axis (+Y) independently.
	var pose := global_basis
	pose *= Basis(Vector3.RIGHT, _pitch_vel * delta) * Basis(Vector3.BACK, _roll_vel * delta) * Basis(Vector3.UP, _yaw_vel * delta)

	if cloud_density > 0.0:
		_cloud_buffet_time += delta
		var chop := sin(_cloud_buffet_time * 7.0) + 0.45 * sin(_cloud_buffet_time * 13.0)
		pose *= Basis(Vector3.BACK, chop * cloud_density * 0.060 * delta)

	# Stall nose-drop and gentle wing buffet so the jet pitches down to recover speed.
	if stalling:
		_stall_time += delta
		var stall_depth := clampf((_stall_recover_speed - speed) / maxf(_stall_recover_speed - _speed_min, 1.0), 0.2, 1.0)
		pose = _nose_down(pose, (_stall_nose_drop + stall_depth * 0.65) * delta)
		# Subtle alternating wing rock / buffet while stalled.
		pose *= Basis(Vector3.BACK, sin(_stall_time * 5.2) * 0.22 * stall_depth * delta)
	elif speed < (_stall_speed + 17.0):
		pose = _nose_down(pose, ((_stall_speed + 17.0) - speed) * 0.004 * delta)

	# Re-orthonormalize basis to prevent floating-point drift over long flights.
	pose = pose.orthonormalized()

	var position_now := global_position
	var flat := Vector2(position_now.x, position_now.z)
	out_of_bounds = flat.length() > WORLD_RADIUS
	too_high = position_now.y > CEILING
	if out_of_bounds:
		var heading := Vector2(-pose.z.x, -pose.z.z).normalized()
		var cross := heading.cross(-flat.normalized())
		pose = pose.rotated(Vector3.UP, -clampf(cross, -1.0, 1.0) * 0.35 * delta)
	if too_high:
		pose = pose.rotated(pose.x.normalized(), -0.22 * delta)
	return pose


func _nose_down(pose: Basis, angle: float) -> Basis:
	var axis := (-pose.z).cross(Vector3.DOWN)
	return pose.rotated(axis.normalized(), angle) if axis.length_squared() > 0.001 else pose


func _handle_energy(delta: float) -> void:
	var forward := -global_basis.z
	var bank := atan2(global_basis.x.y, global_basis.y.y)
	g_load = 1.0 + absf(_pitch_vel) * speed * 0.052 + absf(bank) * 0.55 * clampf(speed / 220.0, 0.0, 1.0)

	# Idle/airbrake can drop well below stall speed so stalls are reachable,
	# while releasing both triggers settles smoothly to the aircraft's idle cruise.
	var braking := _brake
	var target_speed := 42.0 + throttle * (_speed_max - 42.0) + afterburner_level * (_speed_ab - _speed_max)
	target_speed *= 1.0 - cloud_density * MAX_CLOUD_SPEED_LOSS
	if global_position.y > CEILING:
		target_speed *= 0.82
	var rate: float
	if target_speed < speed and braking > 0.05:
		# Aerodynamic airbrake drag: stronger at high speed, smoothly tapers off as you slow down.
		rate = (14.0 + maxf(speed - 75.0, 0.0) * 0.13) * maxf(braking, 0.35)
	elif target_speed < speed:
		# Gentle natural coast-down when returning to idle cruise.
		rate = 14.0 + maxf(speed - target_speed, 0.0) * 0.08
	else:
		rate = _accel_rate + afterburner_level * _ab_accel_bonus
	speed = move_toward(speed, target_speed, rate * delta)

	# Gravity along the nose (stronger bleed on steep climbs) and G induced drag.
	# High-G turns (holding airbrake while pitching hard) bleed substantial extra airspeed.
	var high_g_drag := 0.0
	if not stalling and braking > 0.05:
		high_g_drag = braking * absf(_pitch_cmd) * (24.0 + speed * 0.14) * _high_g_drag_mult
	speed -= forward.y * 9.81 * 2.15 * delta
	speed -= maxf(g_load - 1.0, 0.0) * _g_drag * delta
	speed -= high_g_drag * delta
	speed = clampf(speed, _speed_min, _speed_ab)


func _update_effects(delta: float) -> void:
	var speed_norm := clampf(speed / _speed_ab, 0.0, 1.0)
	var doppler := 1.0
	if _flyby:
		_flyby.update(velocity, delta)
		doppler = _flyby.doppler
	_engine.pitch_scale = doppler * (0.68 + throttle * 0.52 + afterburner_level * 0.18)
	var engine_gain := 5.0 if pilot else 0.0
	_engine.volume_db = engine_gain + lerpf(-17.0, -9.0, clampf(throttle * 0.8 + afterburner_level * 0.25, 0.0, 1.0))
	_turbine.pitch_scale = doppler * (0.62 + throttle * 0.72 + speed_norm * 0.22)
	_turbine.volume_db = lerpf(-27.0, -15.0, clampf(throttle, 0.0, 1.0))
	_afterburner.pitch_scale = doppler * (0.85 + afterburner_level * 0.28)
	_afterburner.volume_db = lerpf(-60.0, -8.0, clampf(afterburner_level, 0.0, 1.0))
	_wind.volume_db = lerpf(-36.0, -18.0, speed_norm)
	_wind.pitch_scale = 0.8 + clampf(speed / _speed_max, 0.0, 1.4) * 0.35
	model.set_afterburner(afterburner_level)
	var slow_ratio := clampf((150.0 - speed) / 80.0, 0.0, 1.0)
	model.set_control_surfaces(_pitch_cmd, _roll_cmd, _yaw_cmd, _brake, slow_ratio, delta)
	if pilot and not battle.shows_vapor(self):
		model.clear_trails()
		return
	# Wingtip vortices appear before the broader condensation over the wings. Damp air near cloud helps both.
	var damp_g := g_load + cloud_density * 3.0
	var lex_vapor := smoothstep(BODY_VAPOR_SPEED_START, BODY_VAPOR_SPEED_FULL, speed) \
		* smoothstep(BODY_VAPOR_G_START, BODY_VAPOR_G_FULL, damp_g)
	var tip_vapor := smoothstep(TIP_VAPOR_SPEED_START, TIP_VAPOR_SPEED_FULL, speed) \
		* smoothstep(TIP_VAPOR_G_START, TIP_VAPOR_G_FULL, damp_g)
	var exhaust_level := lerpf(0.25, 1.0, afterburner_level)
	model.update_trails(lex_vapor, tip_vapor, exhaust_level, delta)
	if pilot:
		return
	if (out_of_bounds or too_high or stalling) and not _alarm.playing:
		_alarm.play()
	elif not out_of_bounds and not too_high and not stalling and _alarm.playing:
		_alarm.stop()
	var buffet := (0.38 if stalling else 0.0) + cloud_density * 0.26
	add_camera_shake((g_load - 1.0) * 0.002 + afterburner_level * 0.02 + buffet)


func _release_flares() -> void:
	flare_cooldown = FLARE_COOLDOWN
	if not detailed:
		battle.add_flash(global_position, 5.0)
		for missile in inbound.keys():
			if randf() < FLARE_DIVERSION_CHANCE:
				missile.target = null
		return
	_flare_sound.play()
	var pair: Array[Node3D] = []
	for side in [-1.0, 1.0]:
		var flare := FLARE.new()
		flare.position = to_global(Vector3(side * 1.8, -0.6, 1.0))
		flare.velocity = velocity + global_basis * Vector3(side * 68.0, -10.0, 0.0)
		get_tree().current_scene.add_child(flare)
		pair.append(flare)

	# Roll once per tracking missile for the whole pair, never once per frame.
	for missile in inbound.keys():
		if randf() < FLARE_DIVERSION_CHANCE:
			missile.target = pair.pick_random()


func missile_inbound() -> bool:
	return not inbound.is_empty()


func take_damage(amount: int, missile_hit := false) -> bool:
	if dead or invulnerable > 0.0 or amount <= 0:
		return false
	health = maxi(health - amount, 0)
	add_camera_shake(0.35 * amount)
	if detailed and not missile_hit and health > 0:
		AudioBank.play_at("hull_hit", global_position, 60.0, 0.0, self)
	if health == 0:
		_crash()
	return true


func _crash() -> void:
	if dead:
		return
	dead = true
	fire_missile = false
	fire_gun = false
	drop_flares = false
	set_deferred("collision_layer", 0)
	var impact_speed := speed
	afterburner_level = 0.0
	if not detailed:
		battle.shoot_down(self)
		crashed.emit(global_position, impact_speed)
		return
	model.set_afterburner(0.0)
	model.clear_trails()
	_engine.stop()
	_turbine.stop()
	_afterburner.stop()
	_wind.stop()

	if health == 0:
		# Preserve the pose and momentum before retiring the combat controller.
		wreck = WRECK.new()
		wreck.launch(self)
		model = null
	else:
		model.visible = false
		var boom := EXPLOSION.new()
		boom.blast_scale = 1.7
		boom.surface = EXPLOSION.Surface.GROUND if global_position.y >= 2.2 else EXPLOSION.Surface.WATER
		# The blast picks its sound position on entering the tree.
		boom.position = global_position
		get_tree().current_scene.add_child(boom)
	speed = 0.0
	velocity = Vector3.ZERO
	add_camera_shake(2.2)
	_alarm.stop()
	_respawn_left = 3.4
	crashed.emit(global_position, impact_speed)


func respawn() -> void:
	dead = false
	flare_cooldown = 0.0
	collision_layer = 2
	_pitch_vel = 0.0
	_roll_vel = 0.0
	_yaw_vel = 0.0
	stalling = false
	cloud_density = 0.0
	_cloud_buffet_time = 0.0
	_stall_time = 0.0
	global_transform = spawn_transform
	rotation.z = 0.0
	speed = minf(250.0, _speed_max)
	throttle = 0.7
	velocity = Vector3.ZERO
	invulnerable = 2.0
	wreck = null
	if not is_instance_valid(model):
		_mount_model(aircraft_spec)
	model.visible = true
	_engine.play()
	_turbine.play()
	_afterburner.play()
	_wind.play()
	_mouse_stick = Vector2.ZERO
	repair_and_rearm()
	AudioBank.play_ui("lock", 0.0, -6.0)
	respawned.emit()
	state_changed.emit()


func repair_and_rearm() -> void:
	health = max_health
	gun.refill()
	launcher.refill()


func add_camera_shake(amount: float) -> void:
	if camera_rig:
		camera_rig.shake(amount)


func get_speed_ratio() -> float:
	return clampf(speed / _speed_ab, 0.0, 1.0)


func get_g_load() -> float:
	return g_load


func get_altitude_m() -> float:
	return global_position.y


func get_speed_kph() -> float:
	return speed * 3.6


func get_heading_degrees() -> float:
	var forward := -global_basis.z
	return fposmod(rad_to_deg(atan2(forward.x, -forward.z)), 360.0)
