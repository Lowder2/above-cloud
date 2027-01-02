extends CharacterBody3D
## Arcade flight model: bank-to-turn, energy bleed, afterburner, stall sink,
## automatic recovery and generous respawns. All pilots fly this same model.

signal crashed(position: Vector3, impact_speed: float)
signal respawned
signal state_changed
signal weapon_switched
signal gear_moved(down: bool)

const EXPLOSION := preload("res://scripts/fx/explosion.gd")
const WRECK := preload("res://scripts/fx/aircraft_wreck.gd")
const TRAIL := preload("res://scripts/fx/missile_trail.gd")
const AIRCRAFT_CATALOG := preload("res://scripts/player/aircraft_catalog.gd")
const GLB_JET_MODEL := preload("res://scripts/player/glb_jet_model.gd")
const AI_PILOT := preload("res://scripts/ai/enemy_pilot.gd")
const FLARE := preload("res://scripts/weapons/flare.gd")
const FLYBY := preload("res://scripts/fx/flyby.gd")
const TURRETS := preload("res://scripts/weapons/turrets.gd")
const SPECIAL := preload("res://scripts/weapons/special_weapon.gd")
const TARGET := preload("res://scripts/weapons/target.gd")
const SPARK := preload("res://scripts/fx/spark.gd")
const STAGE := preload("res://scripts/world/stage.gd")
## The player's aircraft takes this many times the damage of the same aircraft with an AI pilot.
## "health" in the catalog holds the hull points for AI pilots.
const PLAYER_TOUGHNESS := 3.0
## Size of the player's hull for cannon rounds, missile fuses and collisions. AI jets use 1.
const PLAYER_HITBOX := 0.8
const SPEED_MIN := 48.0
const SPEED_IDLE := 166.67  # 600 km/h Ace Combat idle cruise speed.
const STALL_SPEED := 88.0
const STALL_RECOVER_SPEED := 102.0
const SPEED_MAX := 372.0
const SPEED_AB := 505.0
const SINK_SPEED := 120.0 # Below this a jet sinks even in level flight.
## Pushing the nose down turns slower than pulling it up, and only pulling allows High-G.
const PITCH_DOWN_RATE := 0.6
const SMOKE_HEALTH := 0.5 # Jets trail black smoke at this share of their hull or less.
const HOMING_RATE := 0.35 # How hard the edge of the map turns jets back, in radians per second.
const BODY_VAPOR_SPEED_START := 150.0
const BODY_VAPOR_SPEED_FULL := 240.0
const BODY_VAPOR_G_START := 7.0
const BODY_VAPOR_G_FULL := 12.5
const TIP_VAPOR_SPEED_START := 130.0
const TIP_VAPOR_SPEED_FULL := 210.0
const TIP_VAPOR_G_START := 5.0
const TIP_VAPOR_G_FULL := 9.0
const AI_TIP_VAPOR_G := Vector2(3.2, 6.5) # Start and full.
const MAX_CLOUD_SPEED_LOSS := 0.03
# Moderate arcade energy model. Pull along the flight path is about 2.5 g.
const GRAVITY_PULL := 24.0
const THRUST_FADE := 110.0 # Air resistance eats into thrust this far below top speed.
const DIVE_SPEED_LIMIT := 1.12 # Of the afterburner speed.
## Without the AoA limiter the nose swings at "post_stall" radians per second, from the flight
## profile, and leaves the flight path behind. The rates here are shares of that one.
const POST_STALL_TURN := 0.37 # How fast the path follows the nose at most, see _wing_pull().
const POST_STALL_BITE := 0.53 # And how quickly that builds up, per second.
const POST_STALL_CATCH_UP := 0.57 # And once the limiter is back on.
const POST_STALL_YAW := 0.55
const POST_STALL_RAISED := Vector2(0.15, 0.4) # How far off the path the nose has to be to yaw that fast.
const POST_STALL_ONSET := 3.2 # Per second.
const POST_STALL_FAST := 0.5 # What is left of the nose rate at top speed.
const POST_STALL_DRAG := 0.45 # Share of the speed lost per second while flying broadside.
const LIMITER_FLOOR := 0.72 # Of the stall speed, where the limiter comes back on by itself.
## With the gear down a jet cannot fly faster, and the gear only comes out at this speed or less.
const GEAR_SPEED := 800.0 / 3.6
const ALARM_DB := -12.0 # At the edge of the map and the ceiling.
const STALL_HORN_DB := 1.0
const GEAR_DRAG := 20.0 # Metres per second lost each second above it.
const FLAPS := 0.74 # They come out with the gear, and multiply the speeds at which the jet stalls and sinks.
const LIMITER_TRIGGERS := 0.55 # Holding throttle and airbrake beyond this turns it off.
## Jets turn and roll the same at any height. Only the thrust weakens a little.
const THIN_AIR_START := 6000.0
const THIN_AIR_THRUST_LOSS := 0.15 # At the ceiling.
## Above the ceiling the nose is pushed down, in radians per second, and harder with every meter.
const CEILING_PUSH := 0.22
const CEILING_PUSH_RISE := 0.0015
# A hit buffets the view, which dies away quickly, and knocks the visible airframe,
# which swings back like the heavy object it is.
const CANNON_BUFFET := 0.45
const CANNON_BUFFET_FADE := 0.09 # Seconds to fall to a third.
const MISSILE_BUFFET := 1.0
const MISSILE_BUFFET_FADE := 0.34
const CANNON_KNOCK := 0.16 # Radians per second.
const MISSILE_KNOCK := 1.5
const KNOCK_AXES := Vector3(0.45, 0.35, 1.0)
const KNOCK_STIFFNESS := 190.0
const KNOCK_DAMPING := 13.0

# What target.gd asks for, along with health, velocity and the functions below.
const is_aircraft := true
const needs_lock := true
var hitbox := PLAYER_HITBOX
var hull: Array[AABB] = []
var reach := TARGET.JET_REACH

var stage: STAGE # Set by the world before the jet enters the tree.
var model: Node3D
var wreck: WRECK
## Set by the world for every AI jet. Distant jets in a large battle run the same
## pilot and flight model through far_step(), without a model, audio or physics body.
var battle: Node3D
var _effects_time := 0.0 # Since the last time a jet far from the view moved its rudders.
var detailed := true
var keep_detailed := false # For story aircraft, which stay complete at any distance.
var inbound := {}
var far_slot := -1
var far_time := 0.0
var aircraft_spec: Dictionary = {}
var turrets: TURRETS # Of a bomber only.
var special: SPECIAL # Of the player, and of AI jets that carry bombs.
var _exhaust := Vector3.ZERO # Middle of the nozzles, in local space.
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
var _sink_speed := SINK_SPEED
var _has_afterburner := true
var _pitch_rate := 0.56
var _roll_rate := 1.40
var _yaw_rate := 0.15
var _pitch_accel := 1.7
var _roll_accel := 3.6
var _yaw_accel := 0.70
var _corner_speed := 200.0
var _turn_curve_min := 0.64
var _high_g_bonus := 0.50
var _high_g_drag_mult := 1.0
var _g_drag := 2.1
var _accel_rate := 34.0
var _ab_accel_bonus := 56.0
var _throttle_up_rate := 0.65
var _throttle_down_rate := 0.55
var _ab_spool_rate := 2.4
var _stall_authority := 0.34
var _stall_nose_drop := 0.42
var _post_stall := 0.0 # Without it the limiter stays on.

var speed := 260.0
var throttle := 0.68
var afterburner_level := 0.0
var g_load := 1.0
var dead := false
var alive: bool:
	get: return not dead
var max_health := AIRCRAFT_CATALOG.AI_HEALTH * PLAYER_TOUGHNESS: # Setting it also repairs the jet.
	set(value):
		max_health = value
		health = value
var short_name: String:
	get: return aircraft_spec.short_name
var health := max_health # Enemy cannon rounds take fractions of a point.
var pilot: AI_PILOT
## Flies the player's jet during a cutscene. Never set "pilot" for that, since it marks AI jets.
var autopilot: AI_PILOT:
	set(value):
		autopilot = value
		aoa = 0.0
		_mouse_stick = Vector2.ZERO
		_gun_safe = true
var is_enemy := false
var target_group: StringName = &"targets"
var weapon_mask := 1 | 8
var fire_gun := false
var fire_past := false # Harmless rounds past the player, see the pilot.
var fire_missile := false
var fire_special := false
## The missile button of the player fires the special weapon instead of a standard missile.
var special_selected := false
var drop_flares := false
var flare_cooldown := 0.0
var _pairs_left := 0 # Of the burst of flares under way.
var _next_pair := 0.0
var _thrust := 0.0
var _brake := 0.0
var invulnerable := 0.0
var mouse_flight := false
var spawn_transform := Transform3D.IDENTITY
var respawns := true # Missions turn this off and treat a crash as a failure.
var out_of_bounds := false
var too_high := false
var _homing_side := 0.0
var stalling := false
var cloud_volume: Node3D
var cloud_density := 0.0
var _cloud_buffet_time := 0.0
var _stall_time := 0.0
## The nose may leave the flight path for now.
var limiter_off := false
## Between the nose and the flight path, in radians. Exactly 0 in normal flight.
var aoa := 0.0
var _limiter_cmd := false
var _limiter_ready := true # False after a stall, until the jet has recovered from it.
var _course := Vector3.FORWARD # The flight path while aoa is above 0.
var _path_rate := 0.0 # How fast it turns toward the nose, in radians per second.
var _path_turn := Vector3.ZERO # How the path turns then: an axis as long as the rate.

var _pitch_vel := 0.0
var _roll_vel := 0.0
var _yaw_vel := 0.0
var _pitch_cmd := 0.0
var _roll_cmd := 0.0
var _yaw_cmd := 0.0
var _mouse_stick := Vector2.ZERO
var _gun_safe := false # Until the trigger is released, so skipping a cutscene never fires.
var _respawn_left := 0.0
## Whatever moves the jet in place of its pilot and the flight model while it lands, taxies or takes
## off: an object with drive(delta), such as ground_run.gd. Others leave such a jet alone.
var run: RefCounted
var gear_down := false
var _smoke_source: Node3D # Where a badly damaged jet burns.
var _engine: AudioStreamPlayer3D
var _turbine: AudioStreamPlayer3D
var _afterburner: AudioStreamPlayer3D
var _wind: AudioStreamPlayer3D
var _alarm: AudioStreamPlayer
var _flare_sound: AudioStreamPlayer3D
var _flyby: FLYBY
var _buffet := 0.0
var _buffet_fade := 1.0
var _buffet_time := 0.0
var _kick := Vector3.ZERO # Direction the last hit threw the view.
var _knock := Vector3.ZERO
var _knock_speed := Vector3.ZERO
var _buffet_noise := FastNoiseLite.new()
var _hit_rng := RandomNumberGenerator.new() # Keeps effects out of the gameplay rolls.


func configure_ai(skill: int, aircraft_id: String, terrain: Node3D, hostile: bool) -> void:
	# Called before entering the tree, so only the player owns a camera and probe.
	pilot = AIRCRAFT_CATALOG.pilot_for(aircraft_id).new(skill, aircraft_id, terrain)
	is_enemy = hostile
	hitbox = 1.0
	max_health = AIRCRAFT_CATALOG.hull_points(aircraft_id)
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
	launcher.fired.connect(_open_bay)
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
	if not pilot: # A mission may have changed that of an AI jet by now.
		max_health = AIRCRAFT_CATALOG.hull_points(spec.id) * PLAYER_TOUGHNESS
	_has_afterburner = spec.get("afterburner", true)
	_exhaust = AIRCRAFT_CATALOG.exhaust_center(spec)
	hull = AIRCRAFT_CATALOG.hull_boxes(spec, hitbox)
	reach = TARGET.LARGEST_REACH if spec.has("turrets") else TARGET.JET_REACH

	if detailed:
		_mount_model(spec)

	# Sync collision hull bounds for the active airframe.
	var col_node := get_node_or_null("Collision") as CollisionShape3D
	if col_node != null and col_node.shape is BoxShape3D:
		var box := col_node.shape.duplicate() as BoxShape3D
		box.size = spec.get("collision_size", box.size) * hitbox
		col_node.shape = box
		col_node.position = spec.get("collision_offset", Vector3.ZERO)

	# Sync camera offsets so cockpit/chase views frame each airframe cleanly.
	if camera_rig != null and camera_rig.has_method("apply_aircraft_offsets"):
		camera_rig.apply_aircraft_offsets(
			spec.get("cockpit_offset", Vector3(0.0, 0.95, -5.1)),
			float(spec.get("chase_height", 3.6)),
			float(spec.get("chase_distance", 16.5))
		)

	if gun != null:
		gun.mount(spec)
	if special == null and (pilot == null or spec.get("special", {}).get("kind") == "bomb"):
		special = SPECIAL.new(self)
		special.fired.connect(_open_bay)
		add_child(special)
	special_selected = false
	if special:
		special.mount(spec)
	if spec.has("turrets") and turrets == null:
		turrets = TURRETS.new(self, spec.turrets)
		add_child(turrets)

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
		var glb_wrapper: Node3D = battle.take_model(spec.id, pilot == null) if battle else null
		if glb_wrapper == null:
			glb_wrapper = GLB_JET_MODEL.new()
			glb_wrapper.configure(spec)
		glb_wrapper.name = "JetModel"
		add_child(glb_wrapper)
		move_child(glb_wrapper, clampi(child_idx, 0, get_child_count() - 1))
		model = glb_wrapper
	else:
		model = old_model
	model.lower_gear(gear_down)
	model.set_airspeed(speed)
	if pilot:
		model.set_team(1.0 if is_enemy else 0.0)


func _open_bay(_left: int) -> void:
	if is_instance_valid(model): # Distant jets have none.
		model.open_bay()


func _apply_flight_profile(profile: Dictionary) -> void:
	_speed_min = float(profile.get("speed_min", SPEED_MIN))
	_speed_idle = float(profile.get("speed_idle", SPEED_IDLE))
	_stall_speed = float(profile.get("stall_speed", STALL_SPEED))
	_stall_recover_speed = float(profile.get("stall_recover_speed", STALL_RECOVER_SPEED))
	_speed_max = float(profile.get("speed_max", SPEED_MAX))
	_speed_ab = float(profile.get("speed_ab", SPEED_AB))
	_sink_speed = float(profile.get("sink_speed", SINK_SPEED))
	_pitch_rate = float(profile.get("pitch_rate", 0.56))
	_roll_rate = float(profile.get("roll_rate", 1.40))
	_yaw_rate = float(profile.get("yaw_rate", 0.15))
	_pitch_accel = float(profile.get("pitch_accel", 1.7))
	_roll_accel = float(profile.get("roll_accel", 3.6))
	_yaw_accel = float(profile.get("yaw_accel", 0.70))
	_corner_speed = float(profile.get("corner_speed", 200.0))
	_turn_curve_min = float(profile.get("turn_curve_min", 0.64))
	_high_g_bonus = float(profile.get("high_g_bonus", 0.50))
	_high_g_drag_mult = float(profile.get("high_g_drag_mult", 1.0))
	_g_drag = float(profile.get("g_drag", 2.1))
	_accel_rate = float(profile.get("accel_rate", 34.0))
	_ab_accel_bonus = float(profile.get("ab_accel_bonus", 56.0))
	_throttle_up_rate = float(profile.get("throttle_up_rate", 0.65))
	_throttle_down_rate = float(profile.get("throttle_down_rate", 0.55))
	_ab_spool_rate = float(profile.get("ab_spool_rate", 2.4))
	_stall_authority = float(profile.get("stall_authority", 0.34))
	_stall_nose_drop = float(profile.get("stall_nose_drop", 0.42))
	_post_stall = float(profile.get("post_stall", 0.0))
	if gear_down:
		_stall_speed *= FLAPS
		_stall_recover_speed *= FLAPS
		_sink_speed *= FLAPS
	speed = clampf(speed, _speed_min, _speed_ab)


func _set_active(active: bool) -> void:
	# Disabling the branch also takes its body out of the physics world.
	process_mode = PROCESS_MODE_INHERIT if active else PROCESS_MODE_DISABLED


## Wheels and flaps. Who may lower them, and when, is up to the mode.
func set_gear(down: bool) -> void:
	if gear_down == down:
		return
	gear_down = down
	var kept := speed # The profile keeps it above that of slow flight, but the jet may stand.
	_apply_flight_profile(aircraft_spec.get("flight_profile", {}))
	speed = kept
	if is_instance_valid(model):
		model.lower_gear(down)
		if not pilot:
			AudioBank.play_ui("gear", 0.03, -5.0)
	gear_moved.emit(down)


## Another aircraft for the player, between two flights.
func change_aircraft(aircraft_id: String) -> void:
	if aircraft_spec.get("id") == aircraft_id:
		return
	apply_aircraft(aircraft_id)
	for sound in [_engine, _turbine, _afterburner, _wind, _alarm, _flare_sound]:
		sound.queue_free()
	_build_audio()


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
	if turrets:
		turrets.cease_fire()
	model.clear_trails()
	model.clear_bullet_holes()
	model.close_bay()
	model.set_afterburner(0.0)
	remove_child(model)
	battle.return_model(aircraft_spec.id, model)
	model = null


func _build_audio() -> void:
	var sounds := AIRCRAFT_CATALOG.sounds(aircraft_spec)
	_engine = AudioStreamPlayer3D.new()
	_engine.bus = &"SFX"
	_engine.stream = AudioBank.stream(sounds.engine)
	# Other aircraft need to carry over the player's own engine.
	_engine.unit_size = 80.0 if pilot else 32.0
	_engine.max_distance = 2200.0
	_engine.volume_db = -11.0
	_engine.max_db = 3.0 if pilot else -1.0
	add_child(_engine)
	_engine.play()

	_turbine = AudioStreamPlayer3D.new()
	_turbine.bus = &"SFX"
	_turbine.stream = AudioBank.stream(sounds.turbine)
	_turbine.unit_size = 24.0
	_turbine.max_distance = 900.0
	_turbine.volume_db = -18.0
	add_child(_turbine)
	_turbine.play()

	_afterburner = AudioStreamPlayer3D.new()
	_afterburner.bus = &"SFX"
	_afterburner.stream = AudioBank.stream("afterburner")
	_afterburner.unit_size = 100.0 if pilot else 40.0
	_afterburner.max_distance = 2600.0
	_afterburner.volume_db = -60.0
	_afterburner.max_db = 3.0 if pilot else 0.0
	add_child(_afterburner)
	_afterburner.play()

	_wind = AudioStreamPlayer3D.new()
	_wind.bus = &"SFX"
	_wind.stream = AudioBank.stream("wind")
	_wind.unit_size = 40.0
	_wind.max_distance = 500.0
	_wind.volume_db = -28.0
	add_child(_wind)
	_wind.play()

	_alarm = AudioStreamPlayer.new()
	_alarm.bus = &"SFX"
	_alarm.stream = AudioBank.stream("alarm")
	_alarm.volume_db = ALARM_DB
	add_child(_alarm)

	_flare_sound = AudioStreamPlayer3D.new()
	_flare_sound.bus = &"SFX"
	_flare_sound.stream = AudioBank.stream("flares")
	_flare_sound.unit_size = 30.0
	_flare_sound.max_distance = 900.0
	add_child(_flare_sound)

	if pilot:
		# A slow aircraft still has to be heard as it passes.
		_flyby = FLYBY.new(sounds.flyby, 0.55, 220.0, minf(140.0, _speed_max * 0.5))
		add_child(_flyby)


func _unhandled_input(event: InputEvent) -> void:
	if autopilot:
		return
	# The same button respawns after a crash.
	if event.is_action_pressed("camera_toggle") and not dead:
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
		if not respawns:
			return
		_respawn_left -= delta
		if _respawn_left <= 0.0 or Input.is_action_just_pressed("respawn"):
			respawn()
		return

	if is_instance_valid(cloud_volume):
		cloud_density = move_toward(cloud_density, cloud_volume.density_at(global_position), delta * 2.5)
	flare_cooldown = maxf(flare_cooldown - delta, 0.0)
	_finish_burst(delta)
	if run:
		_ride(delta)
		_update_effects(delta)
		_update_smoke()
		return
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
	if turrets:
		turrets.step(delta)
	_update_effects(delta)
	_update_smoke()


func _ride(delta: float) -> void:
	_let_go()
	run.drive(delta)


## Hands off the stick and every trigger.
func _let_go() -> void:
	fire_gun = false
	fire_past = false
	fire_missile = false
	fire_special = false
	drop_flares = false
	_pitch_cmd = 0.0
	_roll_cmd = 0.0
	_yaw_cmd = 0.0
	_pitch_vel = 0.0
	_roll_vel = 0.0
	_yaw_vel = 0.0
	_thrust = 0.0
	_brake = 0.0
	aoa = 0.0
	stalling = false
	g_load = 1.0


## One simulation step for a distant jet. Finish the motion that was drawn since the
## last step, then let the pilot choose the next one, so its path never jumps.
func far_step(delta: float) -> void:
	invulnerable = maxf(invulnerable - delta, 0.0)
	flare_cooldown = maxf(flare_cooldown - delta, 0.0)
	_finish_burst(delta)
	if run:
		_ride(delta)
		_update_smoke()
		return
	var point := global_position + velocity * delta
	global_transform = Transform3D(_turned_basis(delta), point)
	if point.y < 2.2 or (point.y < battle.summit and point.y < battle.terrain.clearance_height(point.x, point.z)):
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
	if special:
		special._physics_process(delta)
	if turrets:
		turrets.step(delta)
	if drop_flares and is_zero_approx(flare_cooldown):
		_release_flares()
	_update_smoke()


## Distant jets move between steps. Use this for anything the player sees or aims at.
func current_position() -> Vector3:
	return global_position if detailed else global_position + velocity * (battle.now - far_time)


## Missiles chase the heat of the exhaust.
func aim_point() -> Vector3:
	return current_position() + global_basis * _exhaust


## How far the jet will move in the given time if it holds its current turn.
func path_ahead(time: float) -> Vector3:
	if velocity.is_zero_approx():
		return Vector3.ZERO
	# While the nose is off the path, its rates say nothing about where the jet goes.
	var turn := _path_turn if aoa > 0.0 else (global_basis * turn_rates()).slide(velocity.normalized())
	var half := turn.length() * time * 0.5
	if half < 0.001:
		return velocity * time
	return velocity.rotated(turn.normalized(), half) * time * sin(half) / half


func turn_rates() -> Vector3:
	return Vector3(_pitch_vel, _yaw_vel, _roll_vel)


## How far the nose points above the flight path, from -PI to PI as seen by the pilot.
func pitch_aoa() -> float:
	if aoa == 0.0:
		return 0.0
	var path := _course * global_basis # In the jet's space.
	return atan2(-path.y, -path.z)


## Which way the jet flies, without the sink of a slow one.
func course() -> Vector3:
	return _course if aoa > 0.0 else -global_basis.z


func _update_velocity() -> void:
	var forward := course()
	var sink := 0.0
	if stalling:
		var stall_depth := clampf((_stall_recover_speed - speed) / maxf(_stall_recover_speed - _speed_min, 1.0), 0.15, 1.0)
		sink = 28.0 + stall_depth * 52.0
	elif speed < _sink_speed:
		sink = (_sink_speed - speed) * 0.25
	velocity = forward * speed + Vector3.DOWN * sink


func _read_controls(delta: float) -> void:
	var stick: Vector3
	var flown_by := pilot if pilot else autopilot
	if flown_by:
		flown_by.update(self, delta)
		stick = flown_by.stick
		_thrust = clampf(flown_by.power, 0.0, 1.0)
		_brake = clampf(-flown_by.power, 0.0, 1.0)
		fire_gun = flown_by.fire_gun
		fire_past = flown_by.fire_past and pilot != null
		fire_missile = flown_by.fire_missile
		fire_special = flown_by.fire_special and pilot != null
		_limiter_cmd = flown_by.limiter_off
		drop_flares = flown_by.drop_flares
	else:
		stick.x = Input.get_axis("pitch_down", "pitch_up") + _mouse_stick.y
		stick.y = Input.get_axis("yaw_right", "yaw_left")
		stick.z = Input.get_axis("roll_right", "roll_left") - _mouse_stick.x
		if Settings.invert_pitch:
			stick.x = -stick.x
		_mouse_stick = _mouse_stick.move_toward(Vector2.ZERO, delta * 1.5)
		_thrust = Input.get_action_strength("throttle_up")
		_brake = Input.get_action_strength("throttle_down")
		# Both at once are no airbrake but the grip that lets the nose go.
		var gripped := _post_stall > 0.0 and _thrust > LIMITER_TRIGGERS and _brake > LIMITER_TRIGGERS
		_limiter_cmd = gripped or Input.is_action_pressed("limiter_off")
		if gripped:
			_brake = 0.0
		fire_gun = Input.is_action_pressed("fire_gun")
		if _gun_safe:
			_gun_safe = fire_gun
			fire_gun = false
		if Input.is_action_just_pressed("switch_weapon"):
			special_selected = not special_selected
			AudioBank.play_ui("click")
			weapon_switched.emit()
		var launch := Input.is_action_just_pressed("fire_missile")
		fire_missile = launch and not special_selected
		fire_special = launch and special_selected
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
	var ab_target := up if (throttle >= 0.985 and up > 0.85 and _has_afterburner) else 0.0
	afterburner_level = move_toward(afterburner_level, ab_target, delta * _ab_spool_rate)


## The limiter stays on in a stall. Turned off in time, the jet can fly slower than that.
func _update_limiter() -> void:
	if stalling or (limiter_off and speed < _stall_speed * LIMITER_FLOOR):
		_limiter_ready = false
	elif speed >= _stall_recover_speed:
		_limiter_ready = true
	limiter_off = _limiter_cmd and _limiter_ready and _post_stall > 0.0


func _update_turn_rates(delta: float) -> void:
	_update_limiter()
	# Stall state with hysteresis so recovery feels deliberate and crisp.
	if not stalling and speed < _stall_speed and not limiter_off:
		stalling = true
	elif stalling and speed >= _stall_recover_speed:
		stalling = false
		_stall_time = 0.0

	# Ace Combat-style arcade handling parameterized per aircraft:
	# - Best, sharpest pitch/turn rate is at lower combat/corner speed.
	# - Holding airbrake while pulling up triggers a High-G Turn: sharper turn, heavy speed bleed.
	# - Pushing the nose down is slower and has no High-G Turn, so roll first and pull.
	# - High speed widens the turn and stiffens pitch slightly.
	# - Near/in stall, controls turn heavy and mushy.
	# - Without the AoA limiter the nose swings far faster than the jet can turn, but only up. A
	#   push brings a raised nose back to the path as quickly, and below it is an ordinary one. The
	#   rudder gains its speed once a pull has raised the nose.
	var high_g_factor := _brake * clampf(_pitch_cmd * 1.25, 0.0, 1.0)
	if stalling or limiter_off:
		high_g_factor = 0.0
	var turn_curve := lerpf(1.0, _turn_curve_min, smoothstep(_corner_speed, _speed_ab, speed))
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
	if _pitch_cmd < 0.0:
		pitch_target *= PITCH_DOWN_RATE
	var roll_target := _roll_cmd * _roll_rate * roll_curve
	var yaw_target := _yaw_cmd * _yaw_rate * turn_curve
	var pitch_accel := _pitch_accel * 0.54 if stalling else _pitch_accel
	var yaw_accel := _yaw_accel * 0.58 if stalling else _yaw_accel
	if limiter_off:
		var nose_rate := _post_stall * lerpf(1.0, POST_STALL_FAST, smoothstep(_corner_speed * 1.2, _speed_ab, speed))
		if _pitch_cmd >= 0.0:
			pitch_target = _pitch_cmd * nose_rate
		else:
			# Halfway through a flip the nose is still above the path. It slows down in time to stop there.
			var raised := maxf(wrapf(pitch_aoa(), -PI * 0.5, PI * 1.5), 0.0)
			pitch_target = minf(pitch_target, maxf(_pitch_cmd * nose_rate, -sqrt(2.0 * _post_stall * POST_STALL_ONSET * raised)))
		yaw_target = lerpf(yaw_target, _yaw_cmd * nose_rate * POST_STALL_YAW, smoothstep(POST_STALL_RAISED.x, POST_STALL_RAISED.y, aoa))
		roll_target = _roll_cmd * _roll_rate
	if limiter_off or aoa > 0.0: # Also to catch the nose again.
		pitch_accel = _post_stall * POST_STALL_ONSET
		yaw_accel = pitch_accel * POST_STALL_YAW

	_pitch_vel = move_toward(_pitch_vel, pitch_target, pitch_accel * delta)
	_roll_vel = move_toward(_roll_vel, roll_target, (_roll_accel * 0.49 if stalling else _roll_accel) * delta)
	_yaw_vel = move_toward(_yaw_vel, yaw_target, yaw_accel * delta)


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
	out_of_bounds = stage.edge_distance(flat) < 0.0
	too_high = position_now.y > stage.ceiling
	if out_of_bounds:
		pose = pose.rotated(Vector3.UP, _homing_turn(Vector2(-pose.z.x, -pose.z.z), stage.center - flat) * HOMING_RATE * delta)
	if too_high:
		pose = _nose_down(pose, (CEILING_PUSH + (position_now.y - stage.ceiling) * CEILING_PUSH_RISE) * delta)
	return pose


## Which way to turn at the edge of the map, and how hard, from -1 to 1.
func _homing_turn(heading: Vector2, home: Vector2) -> float:
	var error := heading.angle_to(home)
	if absf(error) < PI * 0.5:
		return -sin(error)
	# Facing away. Around 180 degrees both ways are equally short, so stay with the first choice.
	if _homing_side == 0.0 or absf(error) < deg_to_rad(150.0):
		_homing_side = -signf(error)
	return _homing_side


func _nose_down(pose: Basis, angle: float) -> Basis:
	var axis := (-pose.z).cross(Vector3.DOWN)
	if axis.length_squared() <= 0.001 and pose.z.y < 0.0:
		axis = -pose.x # Straight up, every way is down. Tip over forward.
	return pose.rotated(axis.normalized(), angle) if axis.length_squared() > 0.001 else pose


## How well the wing still turns the flight path with the nose this far off it. It bites at small
## angles, lets go on the way to 90 degrees and pushes the other way beyond. That is why a jet can
## flip over completely and fly on as before, while a short pull turns it harder than any other.
static func _wing_pull(angle: float) -> float:
	return clampf(angle / 0.3, 0.0, 1.0) * clampf((1.45 - angle) / 0.9, -0.3, 1.0) * clampf((PI - angle) / 0.3, 0.0, 1.0)


## Without the limiter the flight path lags behind the nose. Back on, it brings them together.
func _follow_nose(delta: float) -> void:
	var nose := -global_basis.z
	if aoa == 0.0 and not limiter_off:
		return
	if aoa == 0.0:
		_path_rate = absf(_pitch_vel)
		_course = -(global_basis * Basis.from_euler(-turn_rates() * delta)).z.normalized()
	var angle := _course.angle_to(nose)
	var axis := _course.cross(nose)
	axis = axis.normalized() if axis.length() > 0.0001 else global_basis.x
	if limiter_off:
		_path_rate = move_toward(_path_rate, _post_stall * POST_STALL_TURN * _wing_pull(angle), _post_stall * POST_STALL_BITE * delta)
	else:
		_path_rate = move_toward(_path_rate, _post_stall * POST_STALL_CATCH_UP, _post_stall * POST_STALL_BITE * 4.0 * delta)
	var turn := minf(_path_rate * delta, angle)
	_course = _course.rotated(axis, turn).normalized()
	_path_turn = axis * turn / maxf(delta, 0.0001)
	aoa = angle - turn
	if not limiter_off and aoa < 0.002:
		aoa = 0.0


func _handle_energy(delta: float) -> void:
	_follow_nose(delta)
	var speed_before := speed
	var forward := course()
	var bank := atan2(global_basis.x.y, global_basis.y.y)
	var pull := _path_turn.length() if aoa > 0.0 else absf(_pitch_vel)
	g_load = 1.0 + pull * speed * 0.075 + absf(bank) * 0.55 * clampf(speed / 220.0, 0.0, 1.0)

	# Idle/airbrake can drop well below stall speed so stalls are reachable,
	# while releasing both triggers settles smoothly to the aircraft's idle cruise.
	var braking := _brake
	var target_speed := 42.0 + throttle * (_speed_max - 42.0) + afterburner_level * (_speed_ab - _speed_max)
	target_speed *= 1.0 - cloud_density * MAX_CLOUD_SPEED_LOSS
	if global_position.y > stage.ceiling:
		target_speed *= 0.82
	if gear_down:
		target_speed = minf(target_speed, GEAR_SPEED)
	var rate: float
	if target_speed < speed and braking > 0.05:
		# Aerodynamic airbrake drag: stronger at high speed, smoothly tapers off as you slow down.
		rate = (14.0 + maxf(speed - 75.0, 0.0) * 0.13) * maxf(braking, 0.35)
	elif target_speed < speed:
		# Drag builds with the excess, so a dive holds extra speed for a while.
		rate = 4.0 + (speed - target_speed) * 0.17
	else:
		# Thrust fades near top speed and in thin air, where a climb can outweigh it.
		rate = _accel_rate + afterburner_level * _ab_accel_bonus
		rate *= 1.0 - THIN_AIR_THRUST_LOSS * smoothstep(THIN_AIR_START, stage.ceiling, global_position.y)
		rate *= clampf((target_speed - speed) / THRUST_FADE, 0.06, 1.0)
		if aoa > 0.0:
			rate *= maxf(cos(aoa), 0.0) # The engines push where the nose points.
	speed = move_toward(speed, target_speed, rate * delta)

	# Gravity slows a climb and speeds up a dive. Hard turns add G induced drag.
	# High-G turns (holding airbrake while pulling hard) bleed substantial extra airspeed.
	var high_g_drag := 0.0
	if not stalling and not limiter_off and braking > 0.05:
		high_g_drag = braking * maxf(_pitch_cmd, 0.0) * (24.0 + speed * 0.14) * _high_g_drag_mult
	speed -= forward.y * GRAVITY_PULL * delta
	speed -= maxf(g_load - 1.0, 0.0) * _g_drag * delta
	speed -= high_g_drag * delta
	if aoa > 0.0:
		speed *= exp(-POST_STALL_DRAG * sin(aoa) * sin(aoa) * delta)
	if gear_down and speed > GEAR_SPEED: # Not even a dive is faster.
		speed = maxf(speed_before - GEAR_DRAG * delta, GEAR_SPEED)
	speed = clampf(speed, _speed_min, _speed_ab * DIVE_SPEED_LIMIT)


func _update_effects(delta: float) -> void:
	_effects_time += delta
	# Nobody sees the rudders and nozzles of a jet far away. In turns, so that the work is spread.
	if pilot and battle.vapor_level(self) <= 0.0 and (Engine.get_physics_frames() + get_instance_id()) % 3 != 0:
		return
	delta = _effects_time
	_effects_time = 0.0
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
	if not pilot:
		_rock_airframe(delta)
	var slow_ratio := clampf((_sink_speed + 30.0 - speed) / 80.0, 0.0, 1.0)
	model.set_airspeed(speed, delta)
	model.spin_engines(throttle, delta)
	model.move_bay(delta)
	model.set_control_surfaces(_pitch_cmd, _roll_cmd, _yaw_cmd, _brake, slow_ratio, delta)
	var vapor: float = battle.vapor_level(self) if pilot else 1.0
	if vapor <= 0.0:
		model.clear_trails()
		return
	# Wingtip vortices appear before the broader condensation over the wings. Damp air near cloud helps both.
	var damp_g := g_load + cloud_density * 3.0
	var lex_vapor := smoothstep(BODY_VAPOR_SPEED_START, BODY_VAPOR_SPEED_FULL, speed) \
		* smoothstep(BODY_VAPOR_G_START, BODY_VAPOR_G_FULL, damp_g)
	# Other jets show theirs sooner, which makes a turning fight easier to read.
	var tip_g := AI_TIP_VAPOR_G if pilot else Vector2(TIP_VAPOR_G_START, TIP_VAPOR_G_FULL)
	var tip_vapor := smoothstep(TIP_VAPOR_SPEED_START, TIP_VAPOR_SPEED_FULL, speed) \
		* smoothstep(tip_g.x, tip_g.y, damp_g) * vapor
	if aoa > 0.0:
		# Broadside to the air, the whole wing is wrapped in vapor.
		var broadside := smoothstep(0.2, 0.7, absf(sin(aoa))) * smoothstep(55.0, 120.0, speed)
		lex_vapor = maxf(lex_vapor, broadside)
		tip_vapor = maxf(tip_vapor, broadside * vapor)
	var exhaust_level := lerpf(0.25, 1.0, afterburner_level)
	model.update_trails(lex_vapor, tip_vapor, exhaust_level, delta)
	if pilot:
		return
	var sound := AudioBank.stream("cockpit/tones/stall_horn" if stalling else "alarm")
	if _alarm.stream != sound: # Setting it stops the other one.
		_alarm.stream = sound
		_alarm.volume_db = STALL_HORN_DB if stalling else ALARM_DB
	if (out_of_bounds or too_high or stalling) and not _alarm.playing:
		_alarm.play()
	elif not out_of_bounds and not too_high and not stalling and _alarm.playing:
		_alarm.stop()
	var buffet := (0.38 if stalling else 0.0) + cloud_density * 0.26 + absf(sin(aoa)) * 0.3
	add_camera_shake((g_load - 1.0) * 0.002 + afterburner_level * 0.02 + buffet)


## Black smoke shows that a jet has lost half its hull.
func _update_smoke() -> void:
	var smoking := _smoke_source != null
	var burning: bool = not dead and health <= max_health * SMOKE_HEALTH and battle.shows_smoke(self, smoking)
	if burning == smoking:
		return
	if smoking:
		_smoke_source.queue_free() # The trail disperses by itself.
		_smoke_source = null
		return
	_smoke_source = Node3D.new()
	_smoke_source.position = aircraft_spec.get("smoke_offset", Vector3(1.1, 0.35, 2.6))
	if get_instance_id() % 2 == 0:
		_smoke_source.position.x *= -1.0
	_smoke_source.add_to_group("damage_smoke")
	add_child(_smoke_source)
	var smoke := TRAIL.new()
	smoke.kind = TRAIL.Kind.DAMAGE if pilot else TRAIL.Kind.OWN_DAMAGE
	smoke.source = _smoke_source
	get_parent().add_child(smoke)


## A burst of several pairs, one shortly after the other.
func _release_flares() -> void:
	flare_cooldown = aircraft_spec.get("flare_gap", AIRCRAFT_CATALOG.FLARE_GAP)
	_pairs_left = aircraft_spec.get("flare_pairs", AIRCRAFT_CATALOG.FLARE_PAIRS) - 1
	_next_pair = AIRCRAFT_CATALOG.FLARE_PAIR_GAP
	var pair := _eject_pair()
	# Roll once per tracking missile for the whole burst, never once per pair or frame.
	for missile in inbound.keys():
		if randf() < missile.flare_chance:
			missile.target = pair.pick_random() if detailed else null


func _finish_burst(delta: float) -> void:
	if _pairs_left == 0:
		return
	_next_pair -= delta
	while _pairs_left > 0 and _next_pair <= 0.0:
		_pairs_left -= 1
		_next_pair += AIRCRAFT_CATALOG.FLARE_PAIR_GAP
		_eject_pair()


## Distant jets only flash.
func _eject_pair() -> Array[Node3D]:
	var pair: Array[Node3D] = []
	if not detailed:
		battle.add_flash(current_position(), 5.0)
		return pair
	_flare_sound.play()
	for side in [-1.0, 1.0]:
		var flare := FLARE.new()
		flare.position = to_global(Vector3(side * 1.8, -0.6, 1.0))
		flare.velocity = velocity + global_basis * Vector3(side * 68.0, -10.0, 0.0)
		get_tree().current_scene.add_child(flare)
		pair.append(flare)
	return pair


## Whether it is a bomber, which falls to the ground in one piece.
func is_heavy() -> bool:
	return aircraft_spec.get("tactics", "") == "bomb"


func missile_inbound() -> bool:
	return not inbound.is_empty()


func take_damage(amount: float, missile_hit := false) -> bool:
	if dead or invulnerable > 0.0 or amount <= 0:
		return false
	health = maxf(health - amount, 0.0)
	if not pilot:
		_feel_hit(missile_hit)
	elif detailed and not missile_hit and health > 0:
		AudioBank.play_at("hull_hit", global_position, 60.0, 0.0, self)
	if health == 0:
		_crash()
	return true


## Splinters of flak. "share" is the part of the whole hull that they cost, far too little to be heard.
func take_flak(share: float) -> void:
	if dead or invulnerable > 0.0:
		return
	health = maxf(health - max_health * share, 0.0)
	if health == 0:
		_crash()


## A bullet hole and sparks where a cannon round struck. The point is in the jet's space.
func show_hit(at: Vector3, course: Vector3) -> void:
	var spark := SPARK.new()
	spark.riding = true
	spark.position = model.add_bullet_hole(at, course * global_basis)
	add_child(spark)


## The player hears, sees and feels every hit on their own aircraft.
func _feel_hit(missile_hit: bool) -> void:
	var strength := MISSILE_BUFFET if missile_hit else CANNON_BUFFET
	if strength >= _buffet:
		_buffet = strength
		_buffet_fade = MISSILE_BUFFET_FADE if missile_hit else CANNON_BUFFET_FADE
	var push := Vector3(_hit_rng.randf_range(-1.0, 1.0), _hit_rng.randf_range(-1.0, 1.0),
		[-1.0, 1.0][_hit_rng.randi() % 2] * _hit_rng.randf_range(0.7, 1.0))
	_kick = push
	_knock_speed += push * KNOCK_AXES * (MISSILE_KNOCK if missile_hit else CANNON_KNOCK)
	if missile_hit:
		add_camera_shake(1.3)
		AudioBank.play_ui("airframe_crunch", 0.04, 3.0)
		Settings.rumble(1.0, 1.0, 0.7)
	else:
		add_camera_shake(0.45)
		AudioBank.play_ui("armor_strike", 0.06, 1.0)
		Settings.rumble(0.8, 0.55, 0.16)


## Irregular shaking of the view after a hit, roughly within 1 on each axis.
func hit_buffet() -> Vector3:
	if _buffet == 0.0:
		return Vector3.ZERO
	var at := _buffet_time * 1500.0 # About 15 changes a second at the default noise frequency.
	var noise := Vector3(_buffet_noise.get_noise_2d(at, 0.0), _buffet_noise.get_noise_2d(at, 500.0),
		_buffet_noise.get_noise_2d(at, 1000.0))
	return (noise * 1.4 + _kick * 0.6) * _buffet


## Only the visible aircraft moves. Its flight path and aim stay true.
func _rock_airframe(delta: float) -> void:
	_buffet_time += delta
	_buffet *= exp(-delta / _buffet_fade)
	if _buffet < 0.02:
		_buffet = 0.0
	_knock_speed += (-_knock * KNOCK_STIFFNESS - _knock_speed * KNOCK_DAMPING) * delta
	_knock += _knock_speed * delta
	if _knock.length() < 0.0002 and _knock_speed.length() < 0.004:
		_knock = Vector3.ZERO
		_knock_speed = Vector3.ZERO
	# The cockpit view sits just above the nose, which must not swing into it.
	var amount := 1.0 if camera_rig.mode == 0 else 0.3
	model.basis = Basis.from_euler((_knock + hit_buffet() * 0.012) * amount)


func _crash() -> void:
	if dead:
		return
	dead = true
	fire_missile = false
	fire_special = false
	fire_gun = false
	fire_past = false
	drop_flares = false
	_pairs_left = 0
	_update_smoke()
	set_deferred("collision_layer", 0)
	var impact_speed := speed
	afterburner_level = 0.0
	if not detailed:
		battle.shoot_down(self)
		crashed.emit(global_position, impact_speed)
		return
	model.set_afterburner(0.0)
	model.clear_trails()
	if turrets:
		turrets.cease_fire()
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
		boom.blast_scale = EXPLOSION.CRASH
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
	run = null
	set_gear(false)
	special_selected = false
	flare_cooldown = 0.0
	_pairs_left = 0
	collision_layer = 2
	_pitch_vel = 0.0
	_roll_vel = 0.0
	_yaw_vel = 0.0
	stalling = false
	limiter_off = false
	_limiter_ready = true
	aoa = 0.0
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
	_buffet = 0.0
	_knock = Vector3.ZERO
	_knock_speed = Vector3.ZERO
	if not is_instance_valid(model):
		_mount_model(aircraft_spec)
	model.lower_gear(false)
	model.close_bay()
	model.set_airspeed(speed)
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
	if is_instance_valid(model):
		model.clear_bullet_holes()
	gun.refill()
	launcher.refill()
	if special:
		special.refill()


## Each round of a heavy cannon slows the aircraft a little, but never to a stall.
func recoil(amount: float) -> void:
	speed = maxf(speed - amount, minf(speed, _stall_recover_speed + 20.0))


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
