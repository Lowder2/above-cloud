extends Node
## Run with --headless --fixed-fps 60 res://tests/enemy_ai.tscn.
## Add -- --part=airframes, combat, teams, turning, chase, overshoot, melee, acts, menu or modes to run one part.
## The preset moves of newer jets have a part each: acts_f14a, acts_f15c, acts_j20,
## acts_mig29a and acts_typhoon.

const CATALOG := preload("res://scripts/player/aircraft_catalog.gd")
const ICON := preload("res://scripts/ui/airframe_icon.gd")
const SETUP := preload("res://scripts/world/endless_setup.gd")
const PILOT := preload("res://scripts/ai/enemy_pilot.gd")
const STUNTS := preload("res://scripts/ai/stunts.gd")
const TARGET := preload("res://scripts/weapons/target.gd")
const MISSILE := preload("res://scripts/weapons/missile.gd")
const TRACER := preload("res://scripts/fx/tracer.gd")
const MODEL := preload("res://scripts/player/glb_jet_model.gd")
const FLARE := preload("res://scripts/weapons/flare.gd")
const EXPLOSION := preload("res://scripts/fx/explosion.gd")
const FLIGHT := preload("res://scenes/flight/free_flight.tscn")
const MENU := "res://scenes/ui/main_menu.tscn"

var world: Node3D
var player: CharacterBody3D
var opponent: CharacterBody3D
var failures := 0


func _ready() -> void:
	_run.call_deferred()


func _check(label: String, success: bool) -> void:
	if not success:
		failures += 1
	print("PASS " if success else "FAIL ", label)


func _wants(part: String) -> bool:
	var args := OS.get_cmdline_user_args()
	return args.is_empty() or args.has("--part=" + part)


func _step(frames: int) -> void:
	for frame in frames:
		await get_tree().physics_frame


func _run() -> void:
	# Never touch the player's own settings. Parts may run side by side.
	Settings.config_path = "user://enemy_ai_test_%d.cfg" % OS.get_process_id()
	Settings.battlegrounds.free_flight = {} # The island stage of the campaign.
	Settings.selected_aircraft = "f35a"
	Settings.endless_setup = SETUP.normalize({})
	if _wants("airframes"):
		await _free_flight(_airframes)
	if _wants("combat"):
		await _free_flight(_combat)
	if _wants("teams"):
		await _free_flight(_teams)
	if _wants("turning"):
		await _free_flight(_pull_to_turn)
	if _wants("chase"):
		await _free_flight(_chases)
	if _wants("overshoot"):
		await _free_flight(_overshoots)
	if _wants("melee"):
		await _free_flight(_melees)
	if _wants("acts"):
		await _free_flight(_acts)
	for id: String in ["f14a", "f15c", "j20", "mig29a", "typhoon"]:
		if _wants("acts_" + id):
			await _free_flight(_twin_acts.bind(id))
	if _wants("menu"):
		get_tree().current_scene = null
		await _backdrop()
	if _wants("modes"):
		# Keep the runner under the root while the deployment buttons replace the active scene.
		get_tree().current_scene = null
		await _deployment()
		await _custom_deployment()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.config_path))
	print("ENEMY AI RESULT fail=", failures)
	get_tree().quit(1 if failures else 0)


func _free_flight(checks: Callable) -> void:
	world = FLIGHT.instantiate()
	add_child(world)
	player = world.jet
	await _step(2)
	await checks.call()
	world.queue_free()
	await _step(2)


## Every aircraft in the hangar, and the moving parts of the newer ones.
func _airframes() -> void:
	player.set_physics_process(false)
	var ids := CATALOG.get_all().map(func(model): return model.id)
	_check("There are sixteen aircraft with unique IDs", ids.size() == 16 and ids.all(func(id): return ids.count(id) == 1))
	for id: String in ids:
		player.apply_aircraft(id)
		var spec: Dictionary = player.aircraft_spec
		var nozzles: Array = player.model._resolve_exhaust_positions()
		var matched: bool = nozzles.size() == spec.exhaust_offsets.size() \
			and nozzles.all(func(at): return spec.exhaust_offsets.any(func(offset): return offset.distance_to(at) < 0.01))
		_check("%s loads with its nozzles where the catalog says" % id, player.model.is_loaded() and matched)
		var icon := ICON.new(id)
		var drawable := true
		for step in 13:
			var shape: PackedVector2Array = icon.outline(deg_to_rad(step * 4.0))
			drawable = drawable and not Geometry2D.triangulate_polygon(shape).is_empty()
			for damage in [0.05, 0.3, 0.55, 0.8, 0.95]:
				for part in world.hud._filled_region(shape, icon.height, damage):
					drawable = drawable and not Geometry2D.triangulate_polygon(part).is_empty()
		_check("%s has a damage display that always draws" % id, drawable)
		var model: Node3D = player.model
		var shaded: bool = not model._painted.is_empty()
		for part: MeshInstance3D in model._painted:
			for surface in part.mesh.get_surface_count():
				var paint := part.mesh.surface_get_material(surface) as StandardMaterial3D
				if model._is_paint(paint):
					shaded = shaded and paint.ao_enabled and paint.ao_on_uv2 and part.mesh.surface_get_arrays(surface)[Mesh.ARRAY_TEX_UV2] != null
		_check("%s has baked occlusion on all its paint" % id, shaded)
		var distant: Array = world.battle.FAR_MESH.build(spec).surface_get_arrays(0)
		_check("%s is light enough to draw in hundreds" % id, distant[Mesh.ARRAY_INDEX].size() / 3 < (5500 if CATALOG.is_playable(id) else 6500))
		if not CATALOG.is_playable(id):
			continue # Nobody sees it on the ground.
		_check("%s has landing gear and flies with it closed away" % id, model.has_gear() and model._gear_up != null and not model._gear_down.visible and model._gear_up.visible)
		if model.has_gear():
			var legs: Array = model.wheel_contacts()
			# The nose leg of an A-10C stands beside its cannon, a little off the middle.
			var nose_legs := legs.filter(func(contact): return absf(contact.get_center().x) < (0.4 if id.begins_with("a10c") else 0.1))
			_check("%s stands on a nose leg and two main legs" % id, legs.size() == 3 and nose_legs.size() == 1 and legs.all(func(contact): return contact == nose_legs[0] or contact.position.y > nose_legs[0].end.y))
			var far: PackedVector3Array = distant[Mesh.ARRAY_VERTEX]
			_check("%s shows no wheels when drawn far away" % id, Array(far).all(func(vertex): return vertex.y > model.wheel_height() - model._model_root.position.y + 0.2))
	for id: String in ["f14a_sundown", "f15c_redline", "j20_eclipse", "mig29a_splinter", "typhoon_kestrel", "a10c_timber"]:
		var painted := CATALOG.get_by_id(id)
		var plain := CATALOG.get_by_id(id.get_slice("_", 0))
		_check("%s differs from its base only in paint" % id, painted.model_path != plain.model_path
			and painted.flight_profile == plain.flight_profile and painted.collision_size == plain.collision_size and painted.role == plain.role)
	_landing_gear()
	_moving_parts()
	await _swing_wings()
	player.apply_aircraft("f35a")
	player.set_physics_process(true)


## How far a part has turned from rest around its hinge, in degrees. Positive lowers the trailing edge.
func _turned(part: String) -> float:
	var turn: Basis = player.model._rests[part].basis.inverse() * player.model._parts[part].basis
	return rad_to_deg(atan2(turn.y.z, turn.y.y))


func _moving_parts() -> void:
	for id in ["typhoon", "j20"]:
		player.apply_aircraft(id)
		player.model.set_control_surfaces(1.0, 0.0, 0.0, 1.0, 0.0, 10.0)
		_check("%s foreplanes and elevons work together to pitch up" % id, _turned("canard_l") > 10.0 and _turned("canard_r") > 10.0 and _turned("elevoninner_l") < -10.0 and _turned("elevonouter_r") < -8.0)
		player.model.set_control_surfaces(0.0, 1.0, 0.0, 0.0, 0.0, 10.0)
		_check("%s rolling left lowers the right elevons and raises the left ones" % id, _turned("elevonouter_r") > 10.0 and _turned("elevonouter_l") < -10.0 and absf(_turned("canard_l")) < 0.1)
	player.model.set_control_surfaces(0.0, 0.0, 1.0, 0.0, 0.0, 10.0)
	_check("Both fins of a J-20 turn to yaw", _turned("rudder_l") < -20.0 and _turned("rudder_r") < -20.0)
	for id in ["f14a", "f15c", "typhoon"]:
		player.apply_aircraft(id)
		player.model.set_control_surfaces(0.0, 0.0, 0.0, 1.0, 0.0, 10.0)
		_check("%s opens its airbrake upward from the front hinge" % id, _turned("airbrake") < -40.0)
	player.apply_aircraft("a10c")
	player.model.set_control_surfaces(0.0, 0.0, 0.0, 1.0, 0.0, 10.0)
	_check("The ailerons of an A-10C open up and down as an airbrake", _turned("upper_l") < -40.0 and _turned("lower_l") > 40.0 and _turned("upper_r") < -40.0 and absf(_turned("rudder_l")) < 0.1)
	player.model.set_control_surfaces(0.0, 1.0, 0.0, 0.0, 0.0, 10.0)
	_check("Closed, both halves roll it together", _turned("upper_r") > 15.0 and _turned("lower_r") > 15.0 and _turned("upper_l") < -15.0 and absf(_turned("stabilator_l")) < 0.1)
	var model: Node3D = player.model
	player.apply_aircraft("b29")
	var blade: Basis = player.model._parts.prop_l_inner.basis
	player.model.spin_engines(1.0, 0.02)
	_check("The propellers of a B-29 turn", not blade.is_equal_approx(player.model._parts.prop_l_inner.basis) and model != player.model)


func _swing_wings() -> void:
	player.apply_aircraft("f14a")
	var model: Node3D = player.model
	var full := deg_to_rad(48.0)
	model.set_airspeed(170.0)
	_check("Wings are spread at cruise speed", model.sweep() == 0.0)
	model.set_control_surfaces(0.0, 1.0, 0.0, 0.0, 1.0, 10.0)
	_check("Spread wings use flaps, and spoilers on the dropping wing only", _turned("flap_l") > 20.0 and _turned("spoiler_l") < -35.0 and absf(_turned("spoiler_r")) < 0.1)
	model.set_control_surfaces(1.0, 0.0, 0.0, 0.0, 0.0, 10.0)
	_check("The tail has its full travel", _turned("stabilator_l") < -21.0)
	var spread_tip: Vector3 = model._tip_anchor

	# Accelerate at once to full speed and watch the wings follow.
	var fastest := 0.0
	var furthest := 0.0
	var steady := true
	var seconds := 0.0
	while absf(model.sweep() - full) > 0.001 and seconds < 10.0:
		var before: float = model.sweep()
		model.set_airspeed(500.0, 1.0 / 60.0)
		seconds += 1.0 / 60.0
		steady = steady and model.sweep() > before
		fastest = maxf(fastest, (model.sweep() - before) * 60.0)
	for i in 120:
		model.set_airspeed(500.0, 1.0 / 60.0)
		furthest = maxf(furthest, model.sweep())
	_check("Wings sweep back smoothly in %.1f s without overshooting" % seconds, steady and seconds > 3.0 and seconds < 6.0 and fastest <= model.SWEEP_RATE + 0.001 and furthest < full + 0.002)
	var tip: Vector3 = model._tip_anchor
	_check("Wingtip vapor follows the wing: %s to %s" % [spread_tip, tip], tip.x < spread_tip.x - 3.0 and tip.z > spread_tip.z + 3.0
		and (model._wing_vapor.material_override as ShaderMaterial).get_shader_parameter("tip") == tip)
	var left: Node3D = model._parts.wing_l
	var right: Node3D = model._parts.wing_r
	_check("Both wings mirror each other", (left.basis * Vector3.LEFT).is_equal_approx((right.basis * Vector3.RIGHT) * Vector3(-1, 1, 1)) and (right.basis * Vector3.RIGHT).z > 0.7)
	model.set_control_surfaces(1.0, 1.0, 0.0, 1.0, 1.0, 10.0)
	_check("Swept wings lock flaps and spoilers and limit the tail", absf(_turned("flap_l")) < 0.1 and absf(_turned("spoiler_l")) < 0.1 and absf(_turned("stabilator_l")) < 9.1 and absf(_turned("stabilator_r")) < 9.1)

	# The real flight loop drives them too.
	player.respawn()
	_check("A respawned jet has its wings set for its speed", is_equal_approx(player.model.sweep(), CATALOG.wing_sweep(player.aircraft_spec, player.speed)))
	player.position = Vector3(0, 3000, 1800)
	player.set_physics_process(true)
	Input.action_press("throttle_up")
	await _step(60 * 9)
	Input.action_release("throttle_up")
	var fast: float = player.model.sweep()
	Input.action_press("throttle_down")
	await _step(60 * 7)
	Input.action_release("throttle_down")
	_check("In flight they go back at full power and forward under the airbrake: %d then %d deg" % [rad_to_deg(fast), rad_to_deg(player.model.sweep())], fast > full * 0.9 and player.model.sweep() < full * 0.1)
	player.set_physics_process(false)

	# Distant jets bend the same mesh in a shader.
	var mesh: ArrayMesh = world.battle.FAR_MESH.build(player.aircraft_spec)
	var arrays := mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var sides: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
	var marked := sides.size() == points.size()
	var widest := 0.0
	for i in sides.size():
		marked = marked and (sides[i].x == 0.0 or signf(points[i].x) == sides[i].x)
		if sides[i].x == 0.0:
			widest = maxf(widest, absf(points[i].x))
	var hinge: Vector3 = (mesh.surface_get_material(0) as ShaderMaterial).get_shader_parameter("wing_hinge")
	_check("Distant jets sweep only their wings, around the same hinge", marked and sides.has(Vector2(1, 0)) and sides.has(Vector2(-1, 0)) and widest < 5.2 and hinge.is_equal_approx(right.position))


func _combat() -> void:
	var practice_targets := get_tree().get_nodes_in_group("targets")
	_check("Free Flight has nine gates and twelve stationary targets", world.rings.size() == 9 and practice_targets.size() == 12 and practice_targets.all(func(target): return target is StaticBody3D))
	_radar_bounds()
	_handling()
	await _missile_exhaust()
	await _missile_rails()
	await _countermeasures()
	for level in PILOT.PROFILES:
		await _opening_pass(level)
		await _gun_pass(level)
	for id in ["mig21bis", "f35a"]:
		await _dive(id, PILOT.Skill.PILOT)
		await _dive(id, PILOT.Skill.ACE)
	await _dive("mig21bis", PILOT.Skill.NOVICE)
	await _lost_lock()
	await _defensive_break()
	await _idle_novices()
	await _edge_dive()


func _teams() -> void:
	await _wrecks()
	await _combat_sounds()
	await _player_attack()
	await _player_damage()
	await _hit_feedback()
	await _damage_smoke()
	await _sights()
	await _finding()
	await _salvo_warning()
	await _team_targeting()
	await _team_combat()
	await _gun_sight()
	await _player_advantage()
	await _missile_evasion()
	await _outturning_missiles()
	await _hunter_limit()


## Fly the player's controller by hand at a fixed attitude and height.
func _hold(altitude: float, start_speed: float, climb: float, pitch: float, boost: float, seconds: float) -> float:
	player.global_transform = Transform3D(Basis(Vector3.RIGHT, deg_to_rad(climb)), Vector3(0, altitude, 0))
	player.speed = start_speed
	player.throttle = 1.0
	player.afterburner_level = 0.0
	player._pitch_vel = 0.0
	player._pitch_cmd = pitch
	player._roll_cmd = 0.0
	player._thrust = boost
	player._brake = 0.0
	for i in roundi(seconds * 60.0):
		player._handle_throttle(1.0 / 60.0)
		player._update_turn_rates(1.0 / 60.0)
		player._handle_energy(1.0 / 60.0)
	return player.speed


## The turn rate after half a second of full stick and airbrake.
func _high_g(pitch: float) -> float:
	_hold(1000.0, 200.0, 0.0, pitch, 0.0, 0.0)
	player._brake = 1.0
	for i in 30:
		player._update_turn_rates(1.0 / 60.0)
	return absf(player._pitch_vel)


func _handling() -> void:
	var pose := player.global_transform
	var turns := {}
	for id in ["mig21bis", "f35a", "f14a", "f15c", "mig29a", "typhoon", "j20"]:
		player.apply_aircraft(id)
		_hold(1000.0, 200.0, 0.0, 1.0, 0.6, 0.7)
		turns[id] = rad_to_deg(player._pitch_vel)
		_hold(1000.0, 450.0, 0.0, 1.0, 1.0, 0.7)
		_hold(1000.0, 200.0, 0.0, -1.0, 0.6, 0.7)
		_check("%s turns 40%% slower nose down" % id, absf(rad_to_deg(player._pitch_vel) + turns[id] * 0.6) < 1.0)
		var tight := [_high_g(1.0), _high_g(-1.0)]
		_check("%s has a High-G turn only when pulling up" % id, tight[0] > deg_to_rad(turns[id]) * 1.2 and tight[1] < deg_to_rad(turns[id]) * 0.65)
		_hold(1000.0, 450.0, 0.0, 1.0, 1.0, 0.7)
		_check("%s turns wider at high speed" % id, rad_to_deg(player._pitch_vel) < turns[id] * 0.8)
		var level := _hold(1000.0, 200.0, 0.0, 0.0, 1.0, 15.0)
		var climb := _hold(1000.0, 200.0, 80.0, 0.0, 1.0, 15.0)
		var dive := _hold(1000.0, 200.0, -80.0, 0.0, 1.0, 15.0)
		_check("%s climbs slower and dives faster than level: %d, %d, %d" % [id, climb, dive, level], climb < level * 0.96 and climb > level * 0.85 and dive > level * 1.08 and dive < level * 1.13)
		var top: float = player.stage.ceiling - 100.0
		var gains := [_hold(1000.0, 200.0, 0.0, 0.0, 1.0, 2.5) - 200.0, _hold(top * 0.5, 200.0, 0.0, 0.0, 1.0, 2.5) - 200.0, _hold(top, 200.0, 0.0, 0.0, 1.0, 2.5) - 200.0]
		_check("%s accelerates a little slower near the ceiling only: %d, %d, %d" % ([id] + gains), gains[1] == gains[0] and gains[2] < gains[0] * 0.95 and gains[2] > gains[0] * 0.8)
		var climbs := [_hold(1000.0, 250.0, 80.0, 0.0, 1.0, 15.0), _hold(top, 250.0, 80.0, 0.0, 1.0, 15.0)]
		_check("%s still climbs there at %d of %d m/s" % [id, climbs[1], climbs[0]], climbs[1] > climbs[0] * 0.9)
		var turned: Array[float] = []
		for height: float in [1000.0, top]:
			_hold(height, 250.0, 0.0, 1.0, 0.6, 0.7)
			turned.append(player._pitch_vel)
		_check("%s turns as well up high" % id, absf(turned[1] - turned[0]) < 0.01)
	_check("Turn rates stay near Ace Combat 7: %d and %d deg/s" % [turns.f35a, turns.mig21bis], absf(turns.f35a - 32.0) < 2.0 and absf(turns.mig21bis - 28.0) < 2.0)
	_check("Newer jets turn between the MiG-21 and the F-35A: %s" % turns, ["mig29a", "f15c", "f14a", "typhoon"].all(func(id): return turns[id] > turns.mig21bis and turns[id] < turns.f35a))
	_check("The J-20 turns slightly better than the F-35A: %.1f and %.1f deg/s" % [turns.j20, turns.f35a], turns.j20 > turns.f35a and turns.j20 < turns.f35a * 1.05)
	player.apply_aircraft("f35a")
	player.global_transform = pose
	player.respawn()


func _radar_bounds() -> void:
	var scope := Rect2(92, 724, 304, 304)
	var center := scope.position + Vector2(152, 192)
	var ahead := Vector2(0, -150)
	_check("Forward contacts retain their range", world.hud._radar_position(center, scope, ahead) == center + ahead)
	for offset in [Vector2(0, 250), Vector2(250, -80), Vector2(-220, 140), Vector2(0, -280)]:
		var pos: Vector2 = world.hud._radar_position(center, scope, offset)
		_check("Radar edge preserves bearing %s" % offset, scope.grow(-10).has_point(pos) and center.direction_to(pos).is_equal_approx(offset.normalized()))


func _missile_exhaust() -> void:
	player.set_physics_process(false)
	player.position = Vector3(0, 3500, 3200)
	player.targeting.track(null)
	player.launcher._launch()
	_check("Only the fired rail empties", player.launcher.readiness(0) == 0.0 and player.launcher.rail_loaded(1) and player.launcher.can_fire())
	var missile := get_tree().get_first_node_in_group("missiles") as Area3D
	var trail: MultiMeshInstance3D = missile._trail
	var motor: AudioStreamPlayer3D = missile._motor
	var boost_length: float = missile._plume.scale.z
	var nozzle: Vector3 = missile.global_position + missile.global_basis.z * missile.NOZZLE_Z
	_check("Trail starts at launch nozzle", trail.global_position.is_equal_approx(nozzle))
	_check("Ignition and looping flight motor are separate", motor.stream != player.launcher._sfx.stream and motor.stream.loop_mode == AudioStreamWAV.LOOP_FORWARD)
	await _step(90)
	_check("Rail is half reloaded after 1.5 seconds", absf(player.launcher.readiness(0) - 0.5) < 0.02)
	await _step(15)
	nozzle = missile.global_position + missile.global_basis.z * missile.NOZZLE_Z
	_check("Trail follows nozzle at maximum speed", missile.speed == missile.MAX_SPEED and trail.head.is_equal_approx(nozzle))
	_check("Smoke reaches the nozzle within a fixed budget", trail._emitted > 100 and trail._emitted <= trail.multimesh.instance_count and trail._anchor.distance_to(trail.head - trail.global_position) <= trail.SPACING)
	_check("Sustained flame and motor after boost", missile._plume.scale.z < boost_length and missile._plume.scale.z > 0.0 and motor.playing)
	missile.life = 0.01
	await _step(3)
	_check("Smoke outlasts the motor and missile", not is_instance_valid(motor) and not is_instance_valid(missile) and is_instance_valid(trail))
	await _step(ceili(60 * trail.LIFETIME) + 4)
	_check("Spent trail clears itself", not is_instance_valid(trail))
	player.set_physics_process(true)


func _missile_rails() -> void:
	var launcher: Node3D = player.launcher
	launcher.refill()
	_check("Two missiles are ready to fire", launcher.hardpoints.size() == 2 and launcher.loaded_count() == 2)
	launcher._launch()
	await _step(60)
	launcher._launch()
	launcher._launch()
	_check("A third shot waits for a reload", launcher.ammo == launcher.max_ammo - 2 and not launcher.can_fire())
	await _step(122)
	_check("Each rail reloads on its own three-second timer", launcher.loaded_count() == 1 and absf(launcher.readiness(0) + launcher.readiness(1) - 1.0 - 122.0 / 180.0) < 0.02)
	await _step(60)
	_check("Both rails reload", launcher.loaded_count() == 2)
	launcher.ammo = 2
	launcher._launch()
	await _step(200)
	_check("No spare round leaves the fired rail empty", launcher.ammo == 1 and launcher.loaded_count() == 1)
	launcher._launch()
	await _step(182)
	_check("Spending the last missile brings a fresh stock", launcher.ammo == launcher.max_ammo and launcher.can_fire())
	await _clear_fight()


func _spawn(level: int, aircraft: String) -> CharacterBody3D:
	player.respawn()
	player.invulnerable = 0.0
	var position := Vector3(1050.0, 930.0, 2450.0)
	var pose := Transform3D(Basis.looking_at(player.position - position), position)
	opponent = world._spawn_enemy(level, aircraft, pose)
	opponent.pilot._act_in = INF # Preset moves would interrupt timed fights.
	player.targeting.track(opponent)
	return opponent


func _clear_fight() -> void:
	if is_instance_valid(opponent):
		opponent.queue_free()
	for missile in get_tree().get_nodes_in_group("missiles"):
		missile.queue_free()
	for round_left in _rounds_in_flight():
		round_left.queue_free()
	await _step(2)


func _rounds_in_flight() -> Array:
	return get_tree().current_scene.get_children().filter(func(node): return node is TRACER)


func _countermeasures() -> void:
	var enemy := _spawn(PILOT.Skill.PILOT, "mig21bis")
	player.set_physics_process(false)
	enemy.set_physics_process(false)
	player.position = Vector3(0, 3000, 1800)
	enemy.position = player.position + Vector3.BACK * 1050.0
	enemy.basis = Basis.IDENTITY
	await _step(55)
	enemy.launcher._launch()
	await _step(35)
	enemy.launcher._launch()
	await _step(2)
	var salvo := get_tree().get_nodes_in_group("missiles")
	var lsb := InputEventJoypadButton.new()
	lsb.button_index = JOY_BUTTON_LEFT_STICK
	lsb.pressed = true
	_check("LSB releases flares without switching cameras", lsb.is_action("drop_flares") and not lsb.is_action("camera_toggle"))
	_check("Select switches camera", InputMap.action_has_event("camera_toggle", Settings._btn(JOY_BUTTON_BACK)))
	player.set_physics_process(true)
	# Rolls 0.734 and 0.946, including the decoy selection on the first success.
	seed(6)
	Input.parse_input_event(lsb)
	Input.flush_buffered_events()
	await _step(2)
	_check("One LSB press starts a four-second cooldown", absf(player.flare_cooldown - 4.0) < 0.04 and player.camera_rig.mode == 0)
	var decoy: Node3D = salvo[0].target
	_check("90% diversion rolls independently for each inbound", salvo[1].flare_chance == 0.9 and decoy is FLARE and salvo[1].target == player)
	_check("Remaining threat keeps alarm active", player.missile_inbound() and world.hud._missile_alarm.playing)
	var start: Vector3 = salvo[0].direction
	await _step(25)
	_check("Diverted missile steers away while failed roll stays locked", salvo[0].direction.angle_to(start) > 0.01 and salvo[1].target == player)
	lsb.pressed = false
	Input.parse_input_event(lsb)
	Input.flush_buffered_events()
	await _step(1)
	Input.action_press("drop_flares")
	await _step(100)
	_check("Cooldown blocks another burst and only one missile hits", player.flare_cooldown < 2.0 and player.health == player.max_health - 3 and not player.missile_inbound())
	# The injected input can arrive on either of the first two physics ticks.
	var remaining_frames := roundi(player.flare_cooldown * 60.0)
	await _step(remaining_frames - 1)
	_check("Flares still cooling one tick before four seconds", is_equal_approx(player.flare_cooldown, 1.0 / 60.0))
	await _step(1)
	_check("Holding the control cannot repeat a burst after four seconds", is_zero_approx(player.flare_cooldown) and not is_instance_valid(decoy))
	Input.action_release("drop_flares")
	await _step(1)
	Input.action_press("drop_flares")
	await _step(2)
	Input.action_release("drop_flares")
	_check("Fresh press releases again after cooldown", player.flare_cooldown > 3.9)
	enemy.launcher._launch()
	await _step(12)
	_check("A later launch ignores flares still burning", player.missile_inbound())
	player.respawn()
	_check("Respawn restores flares", player.flare_cooldown == 0.0)
	await _clear_fight()


func _opening_pass(level: int) -> void:
	var enemy := _spawn(level, "mig21bis")
	var name_of_level: String = PILOT.Skill.keys()[level]
	if level == PILOT.Skill.NOVICE:
		# Too slow to launch before it is too close, unless it follows.
		player.position = Vector3(0, 1800, 1800)
		player.basis = Basis.IDENTITY
		enemy.position = player.position + Vector3.BACK * 2300.0
		enemy.basis = Basis.IDENTITY
	_check("Player retains camera and registry", Global.registry == player and Global.jet == player and get_viewport().get_camera_3d() == player.camera_rig)
	_check("Independent MiG profile", enemy.aircraft_spec.id == "mig21bis" and enemy._pitch_rate < player._pitch_rate)
	var lock_frame := -1
	var launch_frame := -1
	for frame in 550:
		await _step(1)
		if enemy.targeting.lock_strength == 1.0 and lock_frame < 0:
			lock_frame = frame
		if enemy.launcher.ammo < enemy.launcher.max_ammo:
			launch_frame = frame
			break
	var wait_time := (launch_frame - lock_frame) / 60.0
	var expected: float = {"NOVICE": 4.5, "PILOT": 1.85, "VETERAN": 1.35, "ACE": 0.85, "DEVIL": 0.81}[name_of_level] * 0.7
	_check("%s launch %.2fs after lock" % [name_of_level, wait_time], lock_frame >= 0 and absf(wait_time - expected) < 0.05)
	_check("Warning and real missile", player.missile_inbound() and enemy.targeting.tracked == player)
	# Isolate missile damage from the gun, which may have fired before the launch too.
	enemy.gun.set_physics_process(false)
	for round_left in _rounds_in_flight():
		round_left.queue_free()
	var health: float = player.health
	await _step(155)
	# These cross more than ten meters from the exhaust, too wide for the fuse.
	if level != PILOT.Skill.NOVICE:
		_check("Front-quarter crossing shot misses", not player.missile_inbound() and player.health == health)
	await _clear_fight()


func _gun_pass(level: int) -> void:
	var enemy := _spawn(level, "f35a")
	player.position = Vector3(0, 1600, 1500)
	enemy.position = player.position + Vector3.BACK * 375.0
	enemy.basis = Basis.IDENTITY
	enemy.targeting.track(player)
	enemy.pilot._attacks_left = 3
	await _step(100)
	var rounds: int = enemy.gun.max_ammo - enemy.gun.ammo
	var tier: String = PILOT.Skill.keys()[level]
	var limits: Vector2i = {"NOVICE": Vector2i(1, 2), "PILOT": Vector2i(5, 7), "VETERAN": Vector2i(6, 10), "ACE": Vector2i(8, 12), "DEVIL": Vector2i(8, 14)}[tier]
	_check("%s fired %d rounds" % [tier, rounds], rounds >= limits.x and rounds <= limits.y)
	_check("Nose-aligned hits damage only the other jet", player.health < player.max_health and enemy.health == enemy.max_health)
	await _clear_fight()


func _dive(id: String, level: int) -> void:
	var enemy := _spawn(level, id)
	player.position = Vector3(0, 330, 1400)
	enemy.position = Vector3(0, 560, 2800)
	enemy.basis = Basis(Vector3.RIGHT, -0.9)
	enemy.speed = 320.0
	enemy.throttle = 0.95
	var before := Global.score
	var climbed := false
	for frame in 200:
		await _step(1)
		if not is_instance_valid(enemy):
			break
		if enemy.velocity.y > 50.0:
			climbed = true
	if level == PILOT.Skill.NOVICE:
		_check("Late novice pullout crashes without awarding a kill", not is_instance_valid(enemy) and Global.score == before)
	else:
		_check("%s %s recovers by steering" % [id, PILOT.Skill.keys()[level]], is_instance_valid(enemy) and climbed and enemy.invulnerable == 0)
	await _clear_fight()


## The same dive as above, with nobody to fight.
func _idle_novices() -> void:
	var jets := []
	for id in ["f14a", "f15c", "f35a", "j20", "mig21bis", "mig29a", "typhoon"]:
		var pose := Transform3D(Basis(Vector3.RIGHT, -0.9), Vector3(jets.size() * 80.0 - 200.0, 560, 2800))
		var jet: CharacterBody3D = world._spawn_ally(PILOT.Skill.NOVICE, id, pose)
		jet.pilot._act_in = INF
		jet.speed = 320.0
		jet.throttle = 0.95
		jets.append(jet)
	await _step(200)
	_check("Novices with nobody to fight pull out of a dive", jets.all(func(jet): return is_instance_valid(jet) and not jet.dead and jet.velocity.y > -20.0))
	for jet in jets:
		if is_instance_valid(jet):
			jet.queue_free()
	await _clear_fight()


## A Novice in a fight dives for show, crosses the edge of the map and has to turn back.
func _edge_dive() -> void:
	var enemy := _spawn(PILOT.Skill.NOVICE, "mig21bis")
	player.invulnerable = 0.0
	player.position = Vector3(1500, 1400, -4600)
	enemy.position = Vector3(0, 1400, -6100)
	enemy.basis = Basis(Vector3.RIGHT, -0.9)
	enemy.speed = 300.0
	enemy.pilot.hold_fire = true
	enemy.targeting.track(player)
	enemy.pilot._begin_act(enemy, PILOT.Act.DIVE)
	enemy.pilot._act_left = 20.0
	var interrupted := false
	player.set_physics_process(false)
	for frame in 60 * 12:
		await _step(1)
		if not is_instance_valid(enemy) or enemy.dead:
			break
		interrupted = interrupted or (enemy.pilot.act == PILOT.Act.NONE and enemy.velocity.y < -100.0)
	_check("A Novice whose dive is cut short still pulls out", interrupted and is_instance_valid(enemy) and not enemy.dead)
	player.set_physics_process(true)
	await _clear_fight()


func _lost_lock() -> void:
	var enemy := _spawn(PILOT.Skill.PILOT, "mig21bis")
	player.position = Vector3(0, 1800, 1800)
	enemy.position = player.position + Vector3.BACK * 1600.0
	enemy.basis = Basis.IDENTITY
	await _step(85)
	_check("Pilot waits even with a full lock", enemy.targeting.has_firing_lock() and not player.missile_inbound())
	# Put solid cover across the line of sight before the firing delay expires.
	var wall := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(500, 500, 10)
	collision.shape = box
	wall.add_child(collision)
	wall.position = enemy.position.lerp(player.position, 0.5)
	add_child(wall)
	await _step(50)
	_check("Cover interrupts lock and launch", not enemy.targeting.has_firing_lock() and enemy.launcher.ammo == enemy.launcher.max_ammo)
	wall.queue_free()
	await _step(60)
	_check("Pilot must wait again after reacquiring", enemy.targeting.has_firing_lock() and not player.missile_inbound())
	await _clear_fight()


func _defensive_break() -> void:
	var enemy := _spawn(PILOT.Skill.ACE, "f35a")
	player.position = Vector3(0, 1800, 1800)
	enemy.position = player.position + Vector3.FORWARD * 1500.0
	enemy.basis = Basis(Vector3.UP, PI)
	enemy.pilot._skill = _evasion(PILOT.Skill.ACE, 1.0)
	await _step(45)
	Input.action_press("fire_missile")
	await _step(2)
	Input.action_release("fire_missile")
	await _step(8)
	_check("Ace reacts to the player's launch without mirroring input", enemy.pilot.mode == PILOT.Mode.EVADE and enemy.launcher.ammo == enemy.launcher.max_ammo)
	_check("Ace responds with its own flares", enemy.flare_cooldown > 3.8 and player.flare_cooldown == 0.0)
	for frame in 300:
		if not enemy.missile_inbound():
			break
		await _step(1)
	await _step(90)
	_check("Ace resumes the fight once the missile is gone", not enemy.missile_inbound() and enemy.pilot.mode in [PILOT.Mode.PURSUE, PILOT.Mode.EXTEND])
	await _clear_fight()


func _wreck_blasts() -> Array:
	return world.get_children().filter(func(node): return node is EXPLOSION and node.wreck_blast)


func _wrecks() -> void:
	var enemy := _spawn(PILOT.Skill.PILOT, "mig21bis")
	var start := Vector3(300, 2800, 1600)
	enemy.position = start
	enemy.velocity = Vector3(185, 0, -75)
	var pose := enemy.global_transform
	var model: Node3D = enemy.model
	var before := Global.score
	enemy.take_damage(enemy.health)
	var wreck: Node3D = enemy.wreck
	var delay: float = wreck.time_left
	_check("Lethal gun damage transfers the visible model and pose", model.get_parent() == wreck and model.is_visible_in_tree() and wreck.global_transform.is_equal_approx(pose))
	_check("Wreck inherits actual velocity and a delayed explosion", wreck.velocity == Vector3(185, 0, -75) and delay >= 2.25 and delay <= 3.0 and _wreck_blasts().is_empty())
	_check("Wreck cannot be targeted or score twice", not wreck.is_in_group("targets") and player.targeting.tracked != enemy and not enemy.take_damage(1) and Global.score == before + 500)
	await _step(30)
	_check("Airframe rolls and falls while carrying momentum", not is_instance_valid(enemy) and wreck.position.x > start.x + 80.0 and wreck.position.z < start.z - 30.0 and wreck.position.y < start.y and not wreck.basis.is_equal_approx(pose.basis))
	var pause := world.get_node("PauseMenu")
	var frozen := wreck.global_transform
	var remaining: float = wreck.time_left
	pause.pause()
	await _step(8)
	_check("Pause freezes wreck and timer", wreck.global_transform == frozen and wreck.time_left == remaining)
	pause.resume()
	# A timer that ends exactly on a frame can round either way.
	await _step(ceili(remaining * 60.0 - 0.01) - 1)
	_check("Wreck remains intact until the timer expires", is_instance_valid(wreck) and _wreck_blasts().is_empty())
	await _step(2)
	var blasts := _wreck_blasts()
	_check("Timed airburst explodes once above ground without extra points", not is_instance_valid(wreck) and blasts.size() == 1 and blasts[0].position.y > 2700 and Global.score == before + 500)

	for land in [true, false]:
		var site := Vector3(0, 0, 1500) if land else Vector3(6000, 0, 5200)
		var floor_y: float = maxf(world.terrain.sample_height(site.x, site.z), 0.0)
		var ally: CharacterBody3D = world._spawn_ally(PILOT.Skill.NOVICE, "f35a", Transform3D(Basis.IDENTITY, site + Vector3.UP * (floor_y + 40.0)))
		ally.velocity = Vector3.DOWN * 340.0
		ally.take_damage(ally.health, true)
		var falling: Node3D = ally.wreck
		var count := _wreck_blasts().size()
		await _step(14)
		blasts = _wreck_blasts()
		var at_surface: bool = blasts.size() == count + 1 and absf(blasts.back().position.y - floor_y) < 3.0
		_check("Early %s impact ends the wreck at the surface" % ("terrain" if land else "water"), not is_instance_valid(falling) and at_surface and Global.score == before + 500)
	await _clear_fight()


func _voices(sound: String) -> Array:
	return AudioBank._voices.filter(func(voice): return is_instance_valid(voice) and not voice.is_queued_for_deletion() and voice.stream == AudioBank.stream(sound))


func _hush() -> void:
	for voice in AudioBank._voices:
		if is_instance_valid(voice):
			voice.queue_free()
	AudioBank._voices.clear()
	AudioBank._last_rapid.clear()


func _combat_sounds() -> void:
	player.set_physics_process(false)
	for loop in ["engine", "turbine", "afterburner", "wind", "gun", "missile_motor", "wreck_fall"]:
		var stream: AudioStreamWAV = AudioBank.stream(loop)
		_check("%s loops over its whole length" % loop, stream.loop_mode == AudioStreamWAV.LOOP_FORWARD and stream.loop_begin == 0 and absf(stream.loop_end - stream.get_length() * stream.mix_rate) < 3.0)

	_hush()
	var enemy := _spawn(PILOT.Skill.PILOT, "mig21bis")
	enemy.set_physics_process(false)
	enemy.position = player.position + Vector3.FORWARD * 350.0
	await _step(2)
	player.gun._fire()
	_check("Cannon burst sounds before the round arrives", player.gun._burst.playing and _voices("hull_hit").is_empty())
	await _step(14)
	_check("Round is heard striking the hull", _voices("hull_hit").size() == 1)
	_check("Cannon burst ends when the trigger is released", not player.gun._burst.playing)
	for i in 5:
		player.gun._fire()
	await _step(14)
	_check("Gun kill is heard at once and follows the wreck", _voices("airframe_kill").size() == 1 and _voices("airframe_kill")[0].get_parent().get_script() == player.WRECK)
	await _clear_fight()

	for land in [true, false]:
		_hush()
		var site := Vector3(0, 0, 1500) if land else Vector3(6000, 0, 5200)
		var floor_y: float = maxf(world.terrain.sample_height(site.x, site.z), 0.0)
		var sound := "ground_impact" if land else "water_impact"
		var missile: Area3D = preload("res://scenes/weapons/missile.tscn").instantiate()
		missile.collision_mask = 9
		missile.position = site + Vector3.UP * (floor_y + 260.0)
		missile.direction = Vector3.DOWN
		get_tree().current_scene.add_child(missile)
		await _step(60)
		_check("Missile striking %s plays its own impact at the surface" % ("land" if land else "water"), not is_instance_valid(missile) and _voices(sound).size() == 1 and absf(_voices(sound)[0].global_position.y - floor_y) < 3.0)

	for close in [true, false]:
		_hush()
		var passing := _spawn(PILOT.Skill.PILOT, "f35a")
		passing.set_physics_process(false)
		await _step(40) # Let the camera settle after the respawn.
		var camera := get_viewport().get_camera_3d()
		passing.position = camera.global_position + Vector3(60.0 if close else 600.0, 0.0, -400.0)
		var approaching := 0.0
		for i in 160:
			passing.position += Vector3.BACK * 300.0 / 60.0
			passing._flyby.update(Vector3.BACK * 300.0, 1.0 / 60.0)
			if i == 40:
				approaching = passing._flyby.doppler
			await _step(1)
		if close:
			_check("Close pass plays one flyby", _voices("jet_flyby").size() == 1)
			_check("Doppler falls as a jet passes", approaching > 1.1 and passing._flyby.doppler < 0.9)
		else:
			_check("Distant pass stays quiet", _voices("jet_flyby").is_empty())
		await _clear_fight()
	player.set_physics_process(true)
	await _clear_fight()


func _player_attack() -> void:
	var enemy := _spawn(PILOT.Skill.ACE, "mig21bis_field")
	player.position = Vector3(0, 1800, 1800)
	enemy.position = player.position + Vector3.FORWARD * 1000.0
	enemy.basis = Basis.IDENTITY
	player.set_physics_process(false)
	enemy.set_physics_process(false)
	await _step(55)
	_check("Player can lock field MiG", player.targeting.tracked == enemy and player.targeting.has_firing_lock())
	player.launcher._launch()
	_check("Opponent receives the same warning", enemy.missile_inbound())
	await _step(95)
	_check("One missile leaves half enemy health", enemy.health == 3 and enemy.max_health == 6)
	_check("First hit confirmed on HUD", world.hud._missile_hit and world.hud._result_time > 0.0)
	var before := Global.score
	var airframe: Node3D = enemy.model
	player.launcher._launch()
	await _step(95)
	# The sensor may already have picked up a nearby practice balloon.
	_check("Second missile destroys enemy and scores once", not is_instance_valid(enemy) and Global.score == before + 500)
	_check("Lethal missile leaves the MiG visible after combat removal", is_instance_valid(airframe) and airframe.is_visible_in_tree())
	_check("Sensor releases destroyed jet", not is_instance_valid(player.targeting.tracked) or player.targeting.tracked is StaticBody3D)
	player.launcher._launch()
	var miss := get_tree().get_first_node_in_group("missiles")
	miss.life = 0.01
	await _step(3)
	_check("Expiry without damage reports miss", not world.hud._missile_hit and world.hud._result_time > 0.0)
	player.set_physics_process(true)
	await _clear_fight()


func _player_damage() -> void:
	var enemy := _spawn(PILOT.Skill.ACE, "f35a")
	player.set_physics_process(false)
	enemy.set_physics_process(false)
	player.position = Vector3(0, 1800, 1800)
	enemy.position = player.position + Vector3.BACK * 550.0
	enemy.basis = Basis.IDENTITY
	await _step(55)
	_check("Full player hull starts at zero damage", player.health == 18 and world.hud.damage_percent() == 0)
	for hit in range(1, 7):
		enemy.launcher.refill()
		enemy.launcher._launch()
		await _step(4)
		_check("Inbound missile %d sounds warning" % hit, world.hud._missile_alarm.playing)
		await _step(65)
		_check("Alarm stops after impact", not world.hud._missile_alarm.playing)
		_check("Damage gauge after hit %d" % hit, world.hud.damage_percent() == roundi(hit * 100.0 / 6))
		_check("Sixth missile is lethal, hit %d" % hit, player.dead == (hit == 6) and player.health == 18 - hit * 3)
	player.set_physics_process(true)
	await _step(215)
	_check("Combat death respawns with fresh hull", not player.dead and player.health == player.max_health and world.hud.damage_percent() == 0)
	_check("Spawn protection rejects missile damage", not player.take_damage(3, true) and player.health == 18)
	await _clear_fight()


## Smoke tells the player that a jet has lost half its hull, since the HUD no longer does.
func _damage_smoke() -> void:
	var enemy := _spawn(PILOT.Skill.PILOT, "f15c")
	for jet: CharacterBody3D in [player, enemy]:
		jet.set_physics_process(false)
	var burning := func() -> int:
		enemy._update_smoke()
		player._update_smoke()
		return get_tree().get_node_count_in_group("damage_smoke")
	enemy.health = 3.1
	_check("A jet with more than half its hull does not smoke", burning.call() == 0)
	enemy.take_damage(0.1)
	_check("At half its hull it does", burning.call() == 1 and enemy._smoke_source != null)
	world.battle._swap(enemy)
	_check("A distant jet near the view keeps smoking", burning.call() == 1)
	enemy.global_position = player.global_position + Vector3(0, 0, 5000)
	burning.call()
	world.battle._tick = 0 # Every twelfth tick makes a lone jet complete again.
	await _step(1)
	_check("One far away stops", burning.call() == 0)
	enemy.global_position = player.global_position + Vector3(0, 0, 900)
	_check("And starts again when it returns", burning.call() == 1)
	world.battle._swap(enemy)
	enemy.health = enemy.max_health
	burning.call()
	await _step(1)
	_check("Repairs put it out", burning.call() == 0)
	player.health = player.max_health * 0.5 + 0.1
	_check("The player's jet does not smoke above half its hull", burning.call() == 0)
	player.health = player.max_health * 0.5
	_check("At half it does", burning.call() == 1 and player._smoke_source != null)
	player.repair_and_rearm()
	burning.call()
	await _step(1)
	_check("A resupply puts that out", burning.call() == 0)
	player.health = 1.0
	burning.call()
	player.take_damage(1.0)
	await _step(1)
	_check("So does losing the aircraft", player.dead and player._smoke_source == null and get_tree().get_node_count_in_group("damage_smoke") == 0)
	player.respawn()
	player.invulnerable = 0.0
	enemy.health = 1.0
	burning.call()
	enemy.take_damage(1.0)
	await _step(1)
	_check("A jet shot down leaves the smoke to its wreck", get_tree().get_node_count_in_group("damage_smoke") == 0)
	player.set_physics_process(true)
	await _clear_fight()


## The W follows the nose, and the gun sight jumps with every round.
func _sights() -> void:
	player.respawn()
	player.set_physics_process(false)
	await _step(60)
	var hud: CanvasLayer = world.hud
	var view: Vector2 = hud.canvas.size
	_check("The W is in the center when the camera looks along the nose", hud._nose_point(view).distance_to(view * 0.5) < 3.0)
	player.rotate_object_local(Vector3.RIGHT, 0.1)
	_check("It moves with the nose before the camera follows", hud._nose_point(view).y < view.y * 0.5 - 30.0)
	player.rotate_y(PI)
	_check("It is hidden when the camera looks the other way", hud._nose_point(view) == Vector2.INF)
	hud._gun_kick = Vector2.ZERO
	player.gun.refill()
	_check("Rearming leaves the gun sight still", hud._gun_kick == Vector2.ZERO)
	player.fire_gun = true
	player.gun._fire()
	_check("A round makes it jump", hud._gun_kick.length() > 3.0)
	player.fire_gun = false
	await get_tree().create_timer(0.5).timeout
	_check("Then it settles", hud._gun_kick.length() < 0.1)
	player.respawn()
	player.set_physics_process(true)
	await _step(2)


## The arrow to a target out of view, and every missile on the radar.
func _finding() -> void:
	var enemy := _spawn(PILOT.Skill.PILOT, "f15c")
	for jet: CharacterBody3D in [player, enemy]:
		jet.set_physics_process(false)
	player.global_transform = Transform3D(Basis.IDENTITY, Vector3(0, 2000, 1800))
	await _step(60)
	var hud: CanvasLayer = world.hud
	var view: Vector2 = hud.canvas.size
	for spot: Array in [["ahead", Vector3(0, 0, -900), Vector2.ZERO], ["to the right", Vector3(900, 0, 0), Vector2.RIGHT], ["behind and to the left", Vector3(-900, 0, 900), Vector2.LEFT],
			["below", Vector3(0, -900, 0), Vector2.DOWN], ["right behind", Vector3(0, 0, 900), Vector2.UP]]:
		enemy.global_position = player.global_position + spot[1]
		player.targeting.track(enemy)
		_check("The arrow fits a target %s" % spot[0], hud._turn_direction(view).is_equal_approx(spot[2]))
	player.rotate_object_local(Vector3.BACK, PI * 0.5)
	enemy.global_position = player.global_position + Vector3(900, 0, 900)
	_check("It allows for the bank: pull to turn right", absf(hud._turn_direction(view).y) > 0.99)
	player.targeting.track(null)
	_check("Without a target there is none", hud._turn_direction(view) == Vector2.ZERO)

	player.global_transform = Transform3D(Basis.IDENTITY, Vector3(0, 2000, 1800))
	var center: Vector2 = hud.RADAR_CENTER
	var shown := func() -> PackedVector2Array: return hud._missile_strokes(hud._to_scope(0.0))
	_check("An empty sky has no missiles on the radar", shown.call().is_empty())
	enemy.global_transform = Transform3D(Basis.IDENTITY, player.global_position + Vector3(0, 0, 1000))
	enemy.launcher.refill()
	enemy.launcher._launch()
	player.launcher._launch()
	var marks: PackedVector2Array = shown.call()
	_check("An enemy missile and the player's own are on the radar", marks.size() == 4 and Array(marks).any(func(point): return absf(point.y - center.y - 50.0) < 8.0) and range(0, 4, 2).all(func(i): return marks[i].direction_to(marks[i + 1]).is_equal_approx(Vector2.UP)))
	world.battle.clear_missiles()
	await _step(1)
	world.battle.launch(Transform3D(Basis.IDENTITY, player.global_position + Vector3(1000, 0, 0)), 500.0, enemy)
	_check("So is one between distant jets", shown.call().size() == 2 and ((shown.call()[0] + shown.call()[1]) * 0.5).distance_to(center + Vector2(50, 0)) < 1.0)
	world.battle.clear_missiles()
	for target: Node3D in [player, enemy]:
		world.battle.launch(Transform3D(Basis.IDENTITY, player.global_position + Vector3(0, 0, 3000)), 500.0, target)
	_check("Beyond the scope, only one that chases the player shows, at the edge", shown.call().size() == 2 and hud.RADAR_SCOPE.has_point(shown.call()[1]))
	world.battle.clear_missiles()
	player.set_physics_process(true)
	await _clear_fight()


func _hit_feedback() -> void:
	var enemy := _spawn(PILOT.Skill.PILOT, "mig21bis")
	enemy.set_physics_process(false)
	enemy.position = player.position + Vector3.UP * 2000.0
	player.position = Vector3(0, 3000, 1800)
	await _step(30)
	var camera: Camera3D = player.camera_rig
	Settings.active_pad = 0
	player._hit_rng.seed = 1 # The push is random, and seed() does not reach it.
	var peaks := {}
	for missile_hit in [false, true]:
		Settings._rumble_until = 0
		player.take_damage(3 if missile_hit else 0.75, missile_hit)
		var peak := Vector2.ZERO
		var glitch := 0.0
		var shift := 0.0
		for frame in 90:
			await _step(1)
			var steady: Vector3 = player.global_basis.z
			peak.x = maxf(peak.x, rad_to_deg(steady.angle_to(camera.global_basis.z)))
			peak.y = maxf(peak.y, rad_to_deg(player.model.basis.get_rotation_quaternion().get_angle()))
			glitch = maxf(glitch, world.hud._glitch)
			shift = maxf(shift, world.hud._glass.position.length())
			if frame == 5:
				_check("Gamepad rumbles for %s" % ("a missile" if missile_hit else "a round"), is_equal_approx(Settings._rumble_strength, 2.0 if missile_hit else 1.35))
		peaks[missile_hit] = peak
		_check("%s hit glitches and shakes the HUD (%.2f, %.0f px), then it recovers" % ["Missile" if missile_hit else "Cannon", glitch, shift],
			glitch > (0.8 if missile_hit else 0.2) and shift > 0.0 and world.hud._glitch == 0.0 and world.hud._glass.position == Vector2.ZERO and world.hud._glass.material == null)
		_check("Airframe settles after the hit", player.model.basis.is_equal_approx(Basis.IDENTITY) and player.hit_buffet() == Vector3.ZERO)
	_check("Cannon hits visibly shake view and airframe: %.1f and %.1f deg" % [peaks[false].x, peaks[false].y], peaks[false].x > 0.5 and peaks[false].y > 0.2)
	_check("Missile hits shake them harder without flapping: %.1f and %.1f deg" % [peaks[true].x, peaks[true].y], peaks[true].x > peaks[false].x * 1.5 and peaks[true].y > 2.0 and peaks[true].y < 6.0)
	Settings.rumble(1.0, 1.0, 5.0)
	Settings.rumble(0.8, 0.55, 0.16)
	_check("A cannon hit does not cut missile rumble short", Settings._rumble_strength == 2.0)
	Settings.active_pad = -1
	Settings._rumble_until = 0
	Settings.rumble(0.8, 0.55, 0.16)
	_check("No rumble while flying with the keyboard", Settings._rumble_strength == 2.0)
	await _clear_fight()


func _salvo_warning() -> void:
	var enemy := _spawn(PILOT.Skill.PILOT, "mig21bis")
	player.position = Vector3(0, 1800, 1800)
	enemy.position = player.position + Vector3.BACK * 1300.0
	enemy.basis = Basis.IDENTITY
	enemy.set_physics_process(false)
	player.set_physics_process(false)
	await _step(55)
	enemy.launcher._launch()
	await _step(35)
	enemy.launcher._launch()
	await _step(2)
	var missiles := get_tree().get_nodes_in_group("missiles")
	var alarm: AudioStreamPlayer = world.hud._missile_alarm
	_check("Overlapping threats share one looping alarm", missiles.size() == 2 and alarm.playing and alarm.stream.loop_mode == AudioStreamWAV.LOOP_FORWARD)
	missiles[0].target = null
	await _step(2)
	_check("Alarm continues while one missile tracks", alarm.playing)
	missiles[1].target = null
	await _step(2)
	_check("Breaking both tracks silences alarm before expiry", not alarm.playing and not world.hud._inbound)
	# Preserve cannon kill and scoring coverage independently of missile lethality.
	var before := Global.score
	enemy.position = player.position + Vector3.FORWARD * 350.0
	await _step(2)
	for i in 6:
		player.gun._fire()
	await _step(16)
	_check("Gun kill still scores once", not is_instance_valid(enemy) and Global.score == before + 500)
	player.set_physics_process(true)
	await _clear_fight()


func _team_targeting() -> void:
	seed(31285)
	player.set_physics_process(false)
	player.respawn()
	player.invulnerable = 0.0
	var start := Vector3(0, 3000, 0)
	player.position = start + Vector3.RIGHT * 1000
	for level in PILOT.PROFILES:
		var ally := world._spawn_ally(level, "f35a", Transform3D(Basis.IDENTITY, start)) as CharacterBody3D
		var near_jet := world._spawn_enemy(level, "mig21bis", Transform3D(Basis.IDENTITY, start + Vector3.BACK * 500)) as CharacterBody3D
		var far_jet := world._spawn_enemy(level, "mig21bis", Transform3D(Basis.IDENTITY, start + Vector3.FORWARD * 2000)) as CharacterBody3D
		var tier: String = PILOT.Skill.keys()[level]
		_check("%s ally uses the shared pilot and airframe" % tier, ally.pilot.skill == level and ally._pitch_rate == player._pitch_rate and ally.max_health == near_jet.max_health)
		var ally_picks := 0
		var near_picks := 0
		for i in 1000:
			if near_jet.targeting._find_target() == ally:
				ally_picks += 1
			if ally.targeting._find_target() == near_jet:
				near_picks += 1
		var expected: int = {"NOVICE": 800, "PILOT": 500, "VETERAN": 350, "ACE": 200, "DEVIL": 190}[tier]
		_check("%s enemy chose ally %d/1000 times" % [tier, ally_picks], absi(ally_picks - expected) < 50)
		_check("%s ally chose closer enemy %d/1000 times" % [tier, near_picks], absi(near_picks - 800) < 50)
		player.invulnerable = 1.0
		_check("Protected player leaves only the ally eligible", near_jet.targeting._find_target() == ally)
		player.invulnerable = 0.0
		ally.queue_free()
		_check("Losing the ally leaves only the player eligible", near_jet.targeting._find_target() == player)
		near_jet.queue_free()
		far_jet.queue_free()
		await _step(2)
	player.set_physics_process(true)


func _team_combat() -> void:
	player.set_physics_process(false)
	player.position = Vector3(0, 3000, 450)
	var start := Vector3(0, 3000, 0)
	var ally := world._spawn_ally(PILOT.Skill.PILOT, "f35a", Transform3D(Basis.IDENTITY, start)) as CharacterBody3D
	var enemy := world._spawn_enemy(PILOT.Skill.PILOT, "mig21bis", Transform3D(Basis(Vector3.UP, PI), start + Vector3.FORWARD * 600)) as CharacterBody3D
	# The ally is directly between the player and the enemy.
	player.targeting.track(enemy)
	player.targeting.track(ally)
	for aircraft in [ally, enemy]:
		aircraft.set_physics_process(false)
	player.gun._fire()
	await _step(38)
	_check("Player can fire through the ally but cannot select it", ally.health == 6 and enemy.health == 5 and player.targeting.tracked == enemy)
	for aircraft in [ally, enemy]:
		aircraft.set_physics_process(true)
	await _step(4)
	for aircraft in [ally, enemy]:
		aircraft.set_physics_process(false)
		aircraft.fire_gun = false
	await _step(25) # The rounds take a third of a second.
	_check("AI jets acquire and fire on each other", ally.targeting.tracked == enemy and enemy.targeting.tracked == ally and is_equal_approx(ally.health, 5.7) and is_equal_approx(enemy.health, 4.6))
	await _step(45)
	_check("Opposing pilots hold independent firing locks", ally.targeting.has_firing_lock() and enemy.targeting.has_firing_lock())
	enemy.launcher._launch()
	ally.launcher._launch()
	_check("Missile warnings follow the selected aircraft", ally.missile_inbound() and enemy.missile_inbound() and not player.missile_inbound())
	player._release_flares()
	_check("Player flares leave missiles tracking other jets alone", ally.missile_inbound() and enemy.missile_inbound())
	await _step(75)
	_check("Both missiles damage the opposing side", is_equal_approx(ally.health, 4.2) and is_equal_approx(enemy.health, 3.1) and player.health == player.max_health)
	var before := Global.score
	enemy.health = 0.3
	ally.gun._fire()
	while not _rounds_in_flight().is_empty():
		await _step(1)
	_check("Wingman immediately releases the destroyed MiG and lock", ally.targeting.tracked == null and ally.targeting.lock_strength == 0.0)
	ally.set_physics_process(true)
	await _step(15)
	_check("Ally kill scores once and ignores practice balloons", Global.score == before + 500 and not is_instance_valid(enemy) and ally.targeting.tracked == null)
	ally.queue_free()
	player.set_physics_process(true)
	await _step(2)


func _evasion(level: int, chance: float) -> Dictionary:
	var skill: Dictionary = PILOT.PROFILES[level].duplicate()
	skill.evade = chance
	return skill


func _gun_sight() -> void:
	player.set_physics_process(false)
	for turn_rate in [0.0, 0.6]:
		var label := "turning" if turn_rate > 0.0 else "straight"
		for lead in [true, false]:
			var enemy := _spawn(PILOT.Skill.PILOT, "mig21bis")
			enemy.set_physics_process(false)
			player.position = Vector3(0, 3000, 1800)
			enemy.position = player.position + Vector3(-60, 40, -900)
			# Crossing left to right, banked into a turn toward the player.
			enemy.basis = Basis.looking_at(Vector3.RIGHT, Vector3.BACK)
			enemy.velocity = Vector3.RIGHT * 260.0
			enemy._pitch_vel = turn_rate
			var ahead: Vector3 = enemy.path_ahead(0.5) if lead else Vector3.ZERO
			player.look_at(enemy.position + ahead)
			var sight: Vector3 = player.gun.predict_impact(enemy)
			var offset := sight.distance_to(enemy.position)
			var depth: Vector3 = player.gun.get_aim_ray().direction * 16.0
			var on_target: bool = TARGET.strike_point(enemy, sight - depth, sight + depth) != null
			player.gun._fire()
			for frame in 45:
				enemy.position += enemy.velocity / 60.0
				enemy.velocity = enemy.velocity.rotated(enemy.global_basis.x, turn_rate / 60.0)
				enemy.basis = enemy.basis * Basis(Vector3.RIGHT, turn_rate / 60.0)
				await _step(1)
			var hit: bool = enemy.health < enemy.max_health
			_check("%s target: sight %s and the round %s" % [label.capitalize(), "on target" if on_target else "%d m off" % offset, "hits" if hit else "misses"], hit == lead and on_target == lead)
			await _clear_fight()
	player.set_physics_process(true)


func _player_advantage() -> void:
	var enemy := _spawn(PILOT.Skill.ACE, "f35a")
	player.set_physics_process(false)
	enemy.set_physics_process(false)
	player.position = Vector3(0, 3000, 1800)
	enemy.position = player.position + Vector3.FORWARD * 1200.0
	enemy.basis = Basis(Vector3.UP, PI)
	await _step(50)
	player.launcher._launch()
	enemy.launcher._launch()
	var mine: Area3D = enemy.inbound.keys()[0]
	var theirs: Area3D = player.inbound.keys()[0]
	_check("Player missiles keep full homing, AI missiles lose 20%", mine.air_turn_rate == 0.72 and is_equal_approx(theirs.air_turn_rate, 0.72 * 0.8))
	_check("Player missiles resist flares nine times out of ten", mine.flare_chance == 0.1 and theirs.flare_chance == 0.9)
	_check("Player missiles have a 30% larger hitbox, enemy missiles 20% smaller", mine.hit_scale == 1.3 and theirs.hit_scale == 0.8)
	seed(77)
	var diverted := 0
	for i in 200:
		mine.target = enemy
		enemy._release_flares()
		if mine.target != enemy:
			diverted += 1
	_check("Enemy flares diverted %d of 200 rolls" % diverted, diverted > 6 and diverted < 36)
	await _clear_fight()
	for flare in world.get_children().filter(func(node): return node is FLARE):
		flare.queue_free()

	var shooter := _spawn(PILOT.Skill.PILOT, "mig21bis")
	shooter.set_physics_process(false)
	player.position = Vector3(0, 3000, 1800)
	shooter.position = player.position + Vector3.BACK * 300.0
	shooter.basis = Basis.IDENTITY
	await _step(2)
	for i in 5:
		shooter.gun._fire()
	_check("Enemy rounds do no damage before they arrive", player.health == player.max_health)
	await _step(12)
	_check("Five enemy cannon hits cost three points", is_equal_approx(player.health, player.max_health - 3))
	_check("And leave five bullet holes", _holes_on(player) == 5)
	player.repair_and_rearm()
	_check("Which a repair removes", _holes_on(player) == 0)
	await _hitbox(shooter)
	player.set_physics_process(true)
	await _clear_fight()


## The player's hull is a fifth smaller than that of an AI jet. Rounds fired for show never touch it.
func _hitbox(shooter: CharacterBody3D) -> void:
	var boxes := CATALOG.hull_boxes(player.aircraft_spec)
	_check("The player's hitbox is 20% smaller", range(boxes.size()).all(func(i): return player.hull[i].size.is_equal_approx(boxes[i].size * 0.8)) and shooter.hitbox == 1.0
		and is_equal_approx(shooter.launcher.MISSILE_RULES.fuse_radius(player), shooter.launcher.MISSILE_RULES.fuse_radius(shooter) * 0.8)
		and player.get_node("Collision").shape.size.is_equal_approx(player.aircraft_spec.collision_size * 0.8))
	# The F-35 flies level, seen from behind and from above.
	for aim: Array in [[Vector3.ZERO, true], [Vector3(0, 1.4, 0), true], [Vector3(3.5, 0, 0), true], [Vector3(0, 4.0, 0), false], [Vector3(0, -3.0, 0), false], [Vector3(3.5, 3.0, 0), false], [Vector3(7.5, 0, 0), false]]:
		for above in [false, true]:
			var at: Vector3 = aim[0] if not above else Vector3(aim[0].x, 0, aim[0].y)
			if above and aim[0].y != 0.0:
				continue # Along the body, where it would hit.
			var from: Vector3 = player.position + at + (Vector3.UP if above else Vector3.BACK) * 300.0
			var hit: bool = TARGET.strike_point(player, from, from + (Vector3.DOWN if above else Vector3.FORWARD) * 600.0) != null
			_check("A round %s m off the middle from %s %s" % [at, "above" if above else "behind", "hits" if aim[1] else "misses"], hit == aim[1])
	var nose: Vector3 = player.position + Vector3(4.0, 0.0, -5.0)
	_check("Beside the nose there is nothing to hit", TARGET.strike_point(player, nose + Vector3.UP * 100.0, nose + Vector3.DOWN * 100.0) == null)
	player.health = player.max_health
	shooter.position = player.position + Vector3.BACK * 300.0
	var ammo: int = shooter.gun.ammo
	for i in 60:
		shooter.gun._fire_past(player)
	await _step(20)
	_check("Near misses cost neither hull nor ammunition", player.health == player.max_health and shooter.gun.ammo == ammo)


func _holes_on(jet: CharacterBody3D) -> int:
	return jet.model._holes.values().reduce(func(sum, holes): return sum + holes.multimesh.visible_instance_count, 0)


## The hull boxes fit the aircraft as it is drawn: they cover it, and hardly reach beyond it.
func _hull_fit() -> void:
	for id in ["f14a", "f15c", "f35a", "j20", "mig21bis", "mig29a", "typhoon", "a10c", "b29"]:
		var model := MODEL.new()
		model.configure(CATALOG.get_by_id(id))
		add_child(model)
		var boxes := CATALOG.hull_boxes(model.aircraft_spec)
		var total := 0
		var outside := 0
		for part in model._painted:
			# Swing wings are half swept in the boxes.
			if (model._gear_down and model._gear_down.is_ancestor_of(part)) or (id == "f14a" and (model._parts.wing_l.is_ancestor_of(part) or model._parts.wing_r.is_ancestor_of(part) or part in [model._parts.wing_l, model._parts.wing_r])):
				continue
			var pose: Transform3D = model._local_transform_to_self(part)
			for point in part.mesh.get_faces():
				point = pose * point
				total += 1
				outside += int(not boxes.any(func(box): return box.grow(TARGET.GRAZE).has_point(point)))
		var empty := 0
		for box in boxes:
			for i in 40:
				var at := box.position + box.size * Vector3((i % 5 + 0.5) / 5.0, 0.5, (i / 5 + 0.5) / 8.0)
				var seen := [Vector3.UP, Vector3.RIGHT].any(func(way): return not model._find_paint(at + way * 9.0, at - way * 9.0).is_empty())
				empty += int(not seen)
		_check("The %s fits its hull boxes: %.2f%% of it outside, %.0f%% of them empty" % [id, 100.0 * outside / total, 100.0 * empty / (boxes.size() * 40)], outside < total * 0.01 and empty < boxes.size() * 40 * 0.25)
		var marked := 0
		for i in 60:
			var course := Vector3.FORWARD.rotated(Vector3.UP, i * 0.1).rotated(Vector3.RIGHT, (i % 7 - 3) * 0.2)
			var entry := Vector3(0, 0, -1) - course * 8.0
			var place := model.add_bullet_hole(entry, course)
			marked += int(place != entry)
		_check("Hits leave a hole on the %s: %d of 60" % [id, marked], marked >= 54)
		model.queue_free()


func _missile_evasion() -> void:
	seed(909)
	for level in PILOT.PROFILES:
		var enemy := _spawn(level, "mig21bis")
		enemy.set_physics_process(false)
		var tier: String = PILOT.Skill.keys()[level]
		var evaded := 0
		for i in 400:
			var missile := battle_missile(enemy)
			enemy.pilot._notice_missiles(enemy)
			enemy.pilot._notice_missiles(enemy)
			evaded += enemy.pilot._threats.size()
			enemy.pilot._threats.clear()
			missile.target = null
			enemy.pilot._notice_missiles(enemy)
		var expected: int = {"NOVICE": 0, "PILOT": 200, "VETERAN": 260, "ACE": 320, "DEVIL": 336}[tier]
		_check("%s dodged %d of 400 missiles" % [tier, evaded], absi(evaded - expected) <= (0 if expected == 0 else 40))
		if level == PILOT.Skill.NOVICE:
			enemy.set_physics_process(true)
			var missile := battle_missile(enemy)
			await _step(60)
			_check("Novice never dodges or releases flares", enemy.missile_inbound() and enemy.flare_cooldown == 0.0 and enemy.pilot.mode != PILOT.Mode.EVADE)
			missile.target = null
		await _clear_fight()


## Missiles chase the exhaust, so a hard turn drags most of them past the tail.
func _outturning_missiles() -> void:
	var hits := {}
	for turning in [false, true]:
		player.respawn()
		player.invulnerable = 0.0
		player.global_transform = Transform3D(Basis(Vector3.BACK, PI * 0.48 if turning else 0.0), Vector3(0, 2500, 0))
		player.speed = 480.0
		var nozzle: Vector3 = player.to_local(player.aim_point())
		_check("Missiles aim at the exhaust", nozzle.distance_to(player.aircraft_spec.exhaust_offsets[0]) < 0.01)
		var volley := []
		for bearing in [-30.0, 0.0, 30.0]:
			for distance in [600.0, 1000.0, 1500.0, 2100.0]:
				var missile: Area3D = preload("res://scenes/weapons/missile.tscn").instantiate()
				var behind := Vector3.BACK.rotated(Vector3.UP, deg_to_rad(bearing))
				missile.target_group = &"friendlies"
				missile.collision_mask = 3
				missile.hit_scale = missile.ENEMY_HIT_SCALE
				missile.position = player.global_position + behind * distance
				missile.direction = -behind
				missile.speed = 395.0
				missile.target = player
				missile.resolved.connect(func(hit): volley.append(hit))
				world.add_child(missile)
		var held := ["throttle_down", "pitch_up"] if turning else ["throttle_up"]
		for action in held:
			Input.action_press(action)
		for frame in 560:
			player.health = player.max_health
			await _step(1)
		for action in held:
			Input.action_release(action)
		hits[turning] = volley.count(true)
		_check("Every missile finished its run", volley.size() == 12)
	_check("Missiles from behind hit %d of 12 flying straight and %d of 12 in a hard turn" % [hits[false], hits[true]], hits[false] == 12 and hits[true] <= 5)
	player.respawn()
	await _step(2)


## A tracking missile without a node, so nothing hits during the check.
func battle_missile(target: CharacterBody3D) -> RefCounted:
	var missile = world.battle.FarMissile.new()
	missile.direction = Vector3.FORWARD
	missile.target = target
	return missile


func _hunter_limit() -> void:
	seed(5150)
	player.respawn()
	player.set_physics_process(false)
	player.position = Vector3(0, 3000, 1800)
	player.invulnerable = 0.0
	var squad: Array[CharacterBody3D] = []
	var levels := [PILOT.Skill.NOVICE, PILOT.Skill.PILOT, PILOT.Skill.ACE]
	for level in levels:
		for i in 4:
			var spot := player.position + Vector3(squad.size() * 150.0 - 900.0, 0.0, -2600.0)
			var bandit: CharacterBody3D = world._spawn_enemy(level, "mig21bis", Transform3D(Basis(Vector3.UP, PI), spot))
			bandit.gun.set_physics_process(false)
			bandit.launcher.set_physics_process(false)
			squad.append(bandit)
		await _step(30)
	var hunters := squad.filter(func(jet): return jet.targeting.tracked == player)
	var skills := hunters.map(func(jet): return jet.pilot.skill)
	_check("Two of twelve enemies chase the player, best pilots first", hunters.size() == 2 and skills.count(PILOT.Skill.ACE) == 2)
	_check("Hunter list matches the actual pursuers", world.battle.hunters.size() == 2 and hunters.all(func(jet): return world.battle.hunters.has(jet)))
	var most := 0
	for frame in 1200:
		await _step(1)
		most = maxi(most, squad.filter(func(jet): return is_instance_valid(jet) and jet.targeting.tracked == player).size())
	var waiting := squad.filter(func(jet): return is_instance_valid(jet) and jet.targeting.tracked == null)
	var ranges := waiting.map(func(jet): return roundi(jet.position.distance_to(player.position)))
	_check("Never more than two hunters in 20 seconds", most == 2)
	_check("The others circle nearby at %s m" % str(ranges), waiting.size() >= 4 and ranges.all(func(distance): return distance > 700 and distance < 4500))
	var ally: CharacterBody3D = world._spawn_ally(PILOT.Skill.PILOT, "f35a", Transform3D(Basis.IDENTITY, player.position + Vector3.UP * 300.0))
	ally.set_physics_process(false)
	await _step(20)
	_check("Waiting enemies turn on an available ally", waiting.all(func(jet): return jet.targeting.tracked == ally))
	ally.queue_free()
	var ace: CharacterBody3D = world.battle.hunters.filter(func(jet): return jet.pilot.skill == PILOT.Skill.ACE)[0]
	ace.take_damage(ace.health)
	await _step(20)
	_check("A waiting enemy takes the place of a lost hunter", world.battle.hunters.size() == 2)
	for jet in squad:
		if is_instance_valid(jet):
			jet.queue_free()
	player.set_physics_process(true)
	await _step(2)


func _chases() -> void:
	seed(4242)
	for level in [PILOT.Skill.NOVICE, PILOT.Skill.PILOT, PILOT.Skill.ACE, PILOT.Skill.DEVIL]:
		await _chase(level)


## Eight jets in a dogfight of their own. Hard turns are pulled, whatever lies below.
func _pull_to_turn() -> void:
	seed(4242)
	player.set_physics_process(false)
	player.invulnerable = INF
	player.position = Vector3(5500, 3500, 0)
	var jets: Array[CharacterBody3D] = []
	var launches := []
	var beyond := {}
	for i in 8:
		var at := Vector3((i - 4) * 120.0, 1700.0 + i * 60.0, 900.0 if i % 2 else -900.0)
		var pose := Transform3D(Basis(Vector3.UP, 0.0 if i % 2 else PI), at)
		jets.append(world._spawn_ai([PILOT.Skill.PILOT, PILOT.Skill.ACE][i / 4], ["f35a", "mig21bis", "f15c", "typhoon"][i / 2], pose, i % 2 == 0))
		jets[i].health = 100000.0
		var jet := jets[i]
		jet.launcher.fired.connect(func(_left): launches.append(roundi(jet.position.distance_to(jet.targeting.tracked.position))))
	var pulled := 0
	var pushed := 0
	var shots := 0
	for frame in 60 * 45:
		await _step(1)
		for jet in jets:
			if not is_instance_valid(jet) or jet.dead:
				continue
			shots += int(jet.fire_gun or jet.fire_missile)
			var limits: Dictionary = jet.aircraft_spec.flight_profile
			var rates: Vector3 = jet.turn_rates().abs()
			if rates.x > limits.pitch_rate * (1.0 + limits.high_g_bonus) + 0.001 or rates.y > limits.yaw_rate * (1.0 + limits.high_g_bonus) + 0.001 \
					or rates.z > limits.roll_rate * 1.04 + 0.001 or jet.speed > limits.speed_ab * jet.DIVE_SPEED_LIMIT + 0.1:
				beyond[jet.aircraft_spec.id] = [rates, jet.speed]
			pulled += int(jet.turn_rates().x > 0.12)
			pushed += int(jet.turn_rates().x < -0.12)
	_check("AI jets turn by pulling: %.1f%% of hard turning is pushed" % (100.0 * pushed / (pushed + pulled)), pushed < (pushed + pulled) * 0.12)
	_check("They still get to shoot: %d frames of fire" % shots, shots > 60)
	_check("None of them exceeds the limits of its aircraft: %s" % beyond, beyond.is_empty())
	_check("They share the player's seeker range and reload", jets.all(func(jet): return jet.targeting.max_range == player.targeting.max_range and jet.launcher.reload_time == player.launcher.reload_time))
	for distant in [false, true]:
		var gun: Node3D = jets[0].gun
		jets[0].set_physics_process(false)
		jets[0].fire_gun = true
		gun.ammo = 1
		gun._timer = 0.0
		if distant:
			gun.far_fire(0.01)
		else:
			gun._fire()
		_check("The cannon of a %s AI jet never runs out" % ("distant" if distant else "complete"), gun.ammo == gun.max_ammo)
	jets[0].fire_gun = false
	_check("They launch missiles at each other from afar too: %s m" % [launches], not launches.is_empty() and launches.min() >= MISSILE.AI_MIN_RANGE)
	_check("And all eight stay in the air", jets.all(func(jet): return is_instance_valid(jet) and not jet.dead))
	for jet in jets:
		if is_instance_valid(jet):
			jet.queue_free()
	await _step(2)
	player.set_physics_process(true)


## Two enemies after a player who flies wide circles.
func _chase(level: int) -> void:
	player.respawn()
	player.set_physics_process(false)
	player.invulnerable = 0.0
	player.health = 100000.0
	player.position = Vector3(0, 2200, 1500)
	player.basis = Basis.IDENTITY
	var jets: Array[CharacterBody3D] = []
	for i in 2:
		jets.append(world._spawn_enemy(level, "f15c", Transform3D(Basis.IDENTITY, player.position + Vector3(i * 200.0 - 100.0, 0, 1100))))
	var shots := []
	for jet in jets:
		jet.launcher.fired.connect(func(_left): shots.append(roundi(jet.position.distance_to(player.position))))
	var streak := [0, 0]
	var breaks := [] # Attacks made before each one.
	var left := [0, 0]
	var past := 0
	var unsafe := 0
	var quiet := 0 # Frames since anybody last fired for real. Rounds take half a second at most.
	for frame in 60 * 60:
		player.basis = Basis(Vector3.UP, frame / 60.0 * 0.12)
		player.velocity = -player.basis.z * 230.0
		player.position += player.velocity / 60.0
		player._yaw_vel = 0.12
		var before: float = player.health
		var calm: bool = player.inbound.is_empty() and get_tree().get_nodes_in_group("missiles").is_empty()
		await _step(1)
		for i in 2:
			var jet := jets[i]
			if not is_instance_valid(jet) or jet.dead:
				continue
			var now: int = jet.pilot._attacks_left
			if now > left[i] or (left[i] <= 0 and jet.pilot.mode in [PILOT.Mode.EXTEND, PILOT.Mode.SHOW]):
				if streak[i] > 0:
					breaks.append(streak[i])
				streak[i] = 0
			elif now < left[i]:
				streak[i] += left[i] - now
			left[i] = now
			past += int(jet.fire_past)
			unsafe += int(jet.fire_past and jet.fire_gun)
		quiet = quiet + 1 if jets.all(func(jet): return is_instance_valid(jet) and not jet.fire_gun) else 0
		if player.health < before and quiet > 40 and calm:
			unsafe += 1
	var tier: String = PILOT.Skill.keys()[level]
	print("INFO %s pair did %.1f damage in a minute, attacks before each break: %s, %d frames of near misses" % [tier, 100000.0 - player.health, breaks, past])
	_check("%s enemies break off after one to three attacks" % tier, (level == PILOT.Skill.NOVICE or not breaks.is_empty()) and breaks.all(func(count): return count >= 1 and count <= 3))
	if level == PILOT.Skill.DEVIL:
		_check("DEVIL missiles come from any distance: %s m" % [shots], shots.any(func(distance): return distance < MISSILE.AI_MIN_RANGE))
	else:
		_check("%s missiles leave time to dodge, fired from %s m" % [tier, shots], shots.all(func(distance): return distance >= MISSILE.AI_MIN_RANGE))
	_check("%s enemies send harmless bursts past the player" % tier, past > 20 and unsafe == 0)
	for jet in jets:
		if is_instance_valid(jet):
			jet.queue_free()
	for missile in get_tree().get_nodes_in_group("missiles"):
		missile.queue_free()
	player.set_physics_process(true)
	await _step(2)


## An enemy close behind a slow player comes in too fast and shoots past.
func _overshoots() -> void:
	seed(7007)
	player.set_physics_process(false)
	await _overshoot_odds()
	for level in PILOT.PROFILES:
		await _overshoot(level, "f35a", 0.0)
		await _overshoot(level, "f35a", 0.12)
	await _overshoot(PILOT.Skill.PILOT, "a10c", 0.0)
	for id: String in ["f14a", "f15c", "j20", "mig21bis", "mig29a", "typhoon"]:
		await _overshoot(PILOT.Skill.ACE, id, -0.12)
		if CATALOG.can_wingbreak(id):
			await _overshoot(PILOT.Skill.DEVIL, id, 0.0)
			await _overshoot(PILOT.Skill.DEVIL, id, 0.12)
	await _failed_cobra()
	await _slow_chase()
	player.set_physics_process(true)


## Fly the player by hand for one step, in a steady turn.
func _cruise(speed: float, turn: float) -> void:
	player._yaw_vel = turn
	player.speed = speed
	player.velocity = -player.basis.z * speed
	player.position += player.velocity / 60.0
	player.basis = player.basis.rotated(Vector3.UP, turn / 60.0)
	await _step(1)


func _spawn_behind(level: int, id: String, gap: float, speed: float) -> CharacterBody3D:
	var enemy := _spawn(level, id)
	player.health = 100000.0
	player.position = Vector3(0, 2500, 3000)
	player.basis = Basis.IDENTITY
	enemy.global_transform = Transform3D(Basis.IDENTITY, player.position + Vector3(15, 0, gap))
	enemy.speed = speed
	enemy.targeting.track(player)
	enemy.pilot._extend_left = 0.0
	return enemy


func _overshoot_odds() -> void:
	var enemy := _spawn_behind(PILOT.Skill.ACE, "f35a", 450.0, 200.0)
	enemy.pilot._overshoot_in = INF
	await _cruise(190.0, 0.0)
	await _cruise(190.0, 0.0)
	var count := func(speed: float) -> int:
		player.velocity = Vector3.FORWARD * speed
		var tempted := 0
		for i in 400:
			enemy.pilot._overshoot_in = 0.0
			tempted += int(enemy.pilot._tempted_to_overshoot(enemy))
		return tempted
	var slow: int = count.call(190.0)
	_check("Behind a player at 684 km/h it goes for it %d times in 400" % slow, absi(slow - 140) < 40)
	_check("Never behind one at 790 km/h", count.call(220.0) == 0)
	enemy.pilot.breaks_off = false
	_check("Nor when a mission keeps it in the chase", count.call(190.0) == 0)
	await _clear_fight()


func _overshoot(level: int, id: String, turn: float) -> void:
	var enemy := _spawn_behind(level, id, 450.0, 200.0)
	await _cruise(165.0, turn)
	enemy.pilot._begin_act(enemy, PILOT.Act.OVERSHOOT)
	var nearest := INF
	var passed := -1.0
	var burner := 0.0
	var reared := false
	var behind := -1.0
	var fired := false
	for frame in 60 * 15:
		await _cruise(165.0, turn)
		var time := frame / 60.0
		var offset := enemy.global_position - player.global_position
		var ahead := offset.dot(-player.basis.z)
		nearest = minf(nearest, offset.length())
		if passed < 0.0:
			fired = fired or enemy.fire_gun or enemy.fire_missile
			if ahead > 0.0:
				passed = time
			continue
		burner = maxf(burner, enemy.afterburner_level)
		reared = reared or enemy.aoa > 1.4
		if behind < 0.0 and ahead < -20.0:
			behind = time - passed
		if time > passed + 5.0:
			break
	var title := "%s %s %s" % [PILOT.Skill.keys()[level], id, "past a turning player" if turn else "past a player"]
	var close := nearest > 18.0 and nearest < (70.0 if turn else 40.0)
	if level == PILOT.Skill.DEVIL:
		_check("%s: %d m away after %.1f s, then a cobra and back behind in %.1f s" % [title, nearest, passed, behind], close and passed > 0.0 and reared and behind > 0.0 and not fired)
	else:
		_check("%s: %d m away after %.1f s, then off at full throttle" % [title, nearest, passed], close and passed > 0.0 and not reared and behind < 0.0 and not fired and (burner > 0.9 or id == "a10c"))
	await _clear_fight()


## A cobra only works on a chaser who cannot slow down.
func _failed_cobra() -> void:
	for speed: float in [95.0, 210.0]:
		var enemy := _spawn_behind(PILOT.Skill.DEVIL, "f35a", -100.0, 230.0)
		enemy.pilot._overshoot_in = INF
		await _cruise(speed, 0.0)
		enemy.pilot.stunts.begin(STUNTS.Move.COBRA)
		while enemy.pilot.stunts.move != STUNTS.Move.NONE:
			await _cruise(speed, 0.0)
		await _cruise(speed, 0.0)
		var ran: bool = enemy.pilot.act == PILOT.Act.SPRINT
		var gap := (enemy.global_position - player.global_position).dot(Vector3.FORWARD)
		if speed < 100.0:
			for frame in 180:
				await _cruise(speed, 0.0)
			_check("A Devil still %d m in front after its cobra runs at full throttle" % gap, ran and enemy.afterburner_level > 0.9 and enemy.speed > 230.0)
		else:
			_check("One whose chaser flies past stays in the fight, %d m in front" % gap, not ran)
		await _clear_fight()


func _melees() -> void:
	player.set_physics_process(false)
	for level in [PILOT.Skill.PILOT, PILOT.Skill.VETERAN, PILOT.Skill.ACE]:
		seed(level)
		await _melee(level)


## Eight against eight, among themselves. Counts who slows down and who flies past whom.
func _melee(level: int) -> void:
	player.position = Vector3(0, 9000, 9000)
	player.velocity = Vector3.ZERO
	player.invulnerable = INF
	var jets := []
	for i in 16:
		var hostile := i % 2 == 0
		var at := Vector3((i / 2) * 500.0 - 1750.0, 3000, -900.0 if hostile else 900.0)
		var jet: CharacterBody3D = world._spawn_ai(level, ["f35a", "f15c", "mig29a", "typhoon"][i / 2 % 4], Transform3D(Basis(Vector3.UP, PI if hostile else 0.0), at), hostile)
		jet.max_health = 5000.0
		jets.append(jet)
	var was := {}
	var slowed := 0
	var begun := 0
	var passed := 0
	var nearest := INF
	var turned := 0
	for frame in 60 * 60:
		await _step(1)
		for jet in jets:
			var pilot: RefCounted = jet.pilot
			var before: Array = was.get(jet, [PILOT.Act.NONE, null])
			slowed += int(pilot.act == PILOT.Act.SLOW and before[0] != PILOT.Act.SLOW)
			begun += int(pilot.act == PILOT.Act.OVERSHOOT and before[0] != PILOT.Act.OVERSHOOT)
			if pilot.act == PILOT.Act.OVERSHOOT:
				nearest = minf(nearest, jet.global_position.distance_to(pilot._passing.global_position))
			elif before[0] == PILOT.Act.OVERSHOOT and is_instance_valid(before[1]):
				var other: CharacterBody3D = before[1]
				if (jet.global_position - other.global_position).dot(other.velocity) > 0.0:
					passed += 1
					turned += int(other.targeting.tracked == jet)
			was[jet] = [pilot.act, pilot._passing]
	_check("%s: in a minute of 8 against 8, %d slowed down, %d of %d overshot, %d of those became the target, %d m at the closest" % [PILOT.Skill.keys()[level], slowed, passed, begun, turned, nearest],
		passed >= 1 and turned >= 1 and nearest > 8.0 and jets.all(func(jet): return not jet.dead))
	for jet in jets:
		jet.queue_free()
	await _step(3)


## Left to themselves for a minute and a half.
func _slow_chase() -> void:
	var total := 0
	for level in [PILOT.Skill.NOVICE, PILOT.Skill.ACE, PILOT.Skill.DEVIL]:
		var enemy := _spawn_behind(level, "f35a", 700.0, 200.0)
		var passes := 0
		var before := PILOT.Act.NONE
		var nearest := INF
		for frame in 60 * 90:
			await _cruise(185.0, 0.06)
			if enemy.pilot.act == PILOT.Act.OVERSHOOT:
				nearest = minf(nearest, enemy.global_position.distance_to(player.global_position))
				passes += int(before != PILOT.Act.OVERSHOOT)
			before = enemy.pilot.act
		_check("%s behind a slow player overshot %d times in 90 s, %d m away at the closest" % [PILOT.Skill.keys()[level], passes, nearest if passes else 0], passes < 8 and nearest > 15.0 and not enemy.dead)
		total += passes
		await _clear_fight()
	_check("They do it now and then", total >= 2)


func _acts() -> void:
	seed(1717)
	player.set_physics_process(false)
	await _fly_acts(["f35a", "mig21bis"])
	await _act_timing()
	await _braking()
	_hull_fit()
	for level in [PILOT.Skill.NOVICE, PILOT.Skill.PILOT, PILOT.Skill.ACE]:
		for id: String in ["f35a", "mig21bis"]:
			for mode: int in [PILOT.Mode.PURSUE, PILOT.Mode.EXTEND, PILOT.Mode.SHOW]:
				await _roll_upright(id, level, mode)
	player.set_physics_process(true)


## Starts upside down with nowhere to turn to: behind a target, leaving a fight or cruising.
func _roll_upright(id: String, level: int, mode: int) -> void:
	var enemy := _spawn(level, id)
	enemy.global_transform = Transform3D(Basis(Vector3.BACK, PI), Vector3(-2500, 2500, 2500))
	enemy.speed = 260.0
	var pilot: PILOT = enemy.pilot
	pilot.hold_fire = true
	pilot._commit_left = INF
	player.velocity = Vector3.FORWARD * 260.0
	player.position = enemy.position + Vector3.FORWARD * 1400.0
	await _step(1)
	if mode == PILOT.Mode.EXTEND:
		pilot._extend_heading = Vector3.FORWARD
		pilot._extend_left = 10.0
	elif mode == PILOT.Mode.SHOW:
		pilot._begin_act(enemy, PILOT.Act.CRUISE)
		pilot._act_left = 10.0
	var upright_after := 0.0
	var steady := true
	for frame in 60 * 6:
		player.position += player.velocity / 60.0
		await _step(1)
		steady = steady and pilot.mode == mode
		if enemy.basis.y.y < 0.95:
			upright_after = (frame + 1) / 60.0
	_check("%s %s flying straight in %s is upright after %.1f s and stays so" % [id, PILOT.Skill.keys()[level], PILOT.Mode.keys()[mode], upright_after], steady and upright_after < 3.0)
	await _clear_fight()


## Faster jets need more room to pull out of a dive.
func _twin_acts(id: String) -> void:
	seed(1717)
	await _dive(id, PILOT.Skill.PILOT)
	await _dive(id, PILOT.Skill.ACE)
	player.set_physics_process(false)
	await _fly_acts([id])
	player.set_physics_process(true)


## Every rank flies every preset move in each of these aircraft.
func _fly_acts(ids: Array) -> void:
	for id: String in ids:
		for level in [PILOT.Skill.NOVICE, PILOT.Skill.PILOT, PILOT.Skill.ACE]:
			for act: int in PILOT.Act.values():
				if act not in [PILOT.Act.NONE, PILOT.Act.OVERSHOOT, PILOT.Act.SLOW]:
					await _fly_act(id, level, act)


func _fly_act(id: String, level: int, act: int) -> void:
	var enemy := _spawn(level, id)
	enemy.gun.set_physics_process(false)
	enemy.launcher.set_physics_process(false)
	enemy.global_transform = Transform3D(Basis.IDENTITY, Vector3(-2500, 1500, 2500))
	enemy.speed = 260.0
	await _step(2)
	var pilot: PILOT = enemy.pilot
	pilot._begin_act(enemy, act)
	var steepest := Vector2.ZERO # Lowest and highest nose angle in degrees.
	var fastest := 0.0
	var slowest := INF
	var lowest := INF
	var rolled := 0.0
	var stalled := false
	var armed := false
	var seconds := 0.0
	while is_instance_valid(enemy) and pilot.act == act and seconds < 40.0:
		await _step(1)
		if not is_instance_valid(enemy):
			break
		seconds += 1.0 / 60.0
		var nose := rad_to_deg(asin(clampf(-enemy.basis.z.y, -1.0, 1.0)))
		steepest = Vector2(minf(steepest.x, nose), maxf(steepest.y, nose))
		fastest = maxf(fastest, enemy.speed)
		slowest = minf(slowest, enemy.speed)
		lowest = minf(lowest, enemy.position.y - pilot._floor_below(enemy))
		rolled += rad_to_deg(enemy.turn_rates().z) / 60.0
		stalled = stalled or enemy.stalling
		armed = armed or (pilot.mode == PILOT.Mode.SHOW and (enemy.fire_gun or enemy.fire_missile))
	var good := is_instance_valid(enemy) and not stalled and not armed
	if good:
		var profile: Dictionary = enemy.aircraft_spec.flight_profile
		match act:
			PILOT.Act.CLIMB:
				good = steepest.y > 60.0
			PILOT.Act.DIVE:
				good = steepest.x < -45.0 and lowest > 150.0
			PILOT.Act.ROLL:
				good = absf(rolled) > 300.0
			PILOT.Act.LOW:
				good = lowest < pilot._skill.low_height * 1.6 and lowest > pilot._skill.low_height * 0.7
			PILOT.Act.SPRINT:
				good = fastest > profile.speed_max
			PILOT.Act.BRAKE:
				good = slowest < profile.stall_speed + 30.0
			PILOT.Act.CRUISE:
				good = seconds > 0.9 and seconds < 1.6 and steepest.x > -8.0 and steepest.y < 8.0
	_check("%s %s flies %s: %.1f s, nose %d to %d deg, %d to %d m/s, %d m above ground, rolled %d deg" % [id,
		PILOT.Skill.keys()[level], PILOT.Act.keys()[act], seconds, steepest.x, steepest.y, slowest, fastest, lowest, rolled], good)
	await _clear_fight()


func _act_timing() -> void:
	var enemy := _spawn(PILOT.Skill.PILOT, "f35a")
	player.position = Vector3(0, 1800, 1800)
	enemy.position = player.position + Vector3.BACK * 2200.0
	enemy.basis = Basis.IDENTITY
	enemy.launcher.set_physics_process(false)
	await _step(40)
	enemy.pilot._salvo_left = 0.0
	enemy.pilot._act_in = 0.0
	await _step(20)
	_check("A pilot with a missile shot does not break off for a preset move", enemy.pilot.act == PILOT.Act.NONE and enemy.pilot.mode == PILOT.Mode.PURSUE)
	enemy.pilot._salvo_left = 10.0
	await _step(2)
	_check("The move starts once the shot is gone", enemy.pilot.act != PILOT.Act.NONE and enemy.pilot.mode == PILOT.Mode.SHOW)
	enemy.pilot._skill = _evasion(PILOT.Skill.PILOT, 1.0)
	enemy.flare_cooldown = 10.0 # A flare would divert the missile first.
	var missile := battle_missile(enemy)
	await _step(25)
	_check("Dodging a missile cancels a preset move", enemy.pilot.act == PILOT.Act.NONE and enemy.pilot.mode == PILOT.Mode.EVADE)
	missile.target = null
	await _clear_fight()


func _braking() -> void:
	for level in [PILOT.Skill.NOVICE, PILOT.Skill.PILOT, PILOT.Skill.ACE]:
		var enemy := _spawn(level, "mig21bis")
		enemy.set_physics_process(false)
		var braked := 0
		for i in 400:
			var missile := battle_missile(enemy)
			enemy.pilot._notice_missiles(enemy)
			enemy.pilot._notice_missiles(enemy)
			braked += 1 if enemy.pilot.act == PILOT.Act.BRAKE else 0
			enemy.pilot.act = PILOT.Act.NONE
			enemy.pilot._threats.clear()
			missile.target = null
			enemy.pilot._notice_missiles(enemy)
		var skill: Dictionary = PILOT.PROFILES[level]
		var expected: float = 400.0 * (1.0 - skill.evade) * skill.brake
		_check("%s braked for %d of 400 missiles" % [PILOT.Skill.keys()[level], braked], braked > 0 and absf(braked - expected) <= 35.0)
		await _clear_fight()


func _deployment() -> void:
	get_tree().change_scene_to_file(MENU)
	await get_tree().scene_changed
	await _step(2)
	var menu := get_tree().current_scene
	_check("The menu lists every way to fly and starts on the campaign", menu.entries.keys() == ["campaign", "endless", "warfare", "free_flight", "hangar", "settings", "quit"] and menu.entries.campaign.has_focus())
	var cast: Dictionary = Global.menu_cast
	_check("Four different Devils dogfight behind it, and two Aces attack", menu.sky.aces().size() == 6
		and cast.aces.map(func(id): return CATALOG.get_by_id(id).model_path.get_base_dir()).all(func(folder): return cast.aces.filter(func(id): return CATALOG.get_by_id(id).model_path.get_base_dir() == folder).size() == 1))
	menu.entries.endless.pressed.emit()
	await _step(2)
	var editor = menu.pages.endless
	_check("Endless opens its setup with the way on focused", editor.visible and editor._deploy.has_focus() and not menu._front.visible)
	var allies: Dictionary = editor._teams.allies
	for i in 20:
		allies.add.pressed.emit()
	await _step(4)
	_check("Rosters keep growing past 12 jets and focus the new flight",
		SETUP.total(editor._draft.allies) == 21 and not allies.add.disabled and not allies.controls[0].plus.disabled and allies.controls.back().aircraft.has_focus())
	allies.controls.back().remove.pressed.emit()
	await _step(3)
	_check("Removing a flight updates the roster", SETUP.total(editor._draft.allies) == 20)
	editor.closed.emit()
	await _step(2)
	_check("Back returns to the menu without saving edits", menu.entries.endless.has_focus() and not editor.visible and Settings.endless_setup.allies.size() == 1)
	menu.entries.endless.pressed.emit()
	await _step(2)
	editor._deploy.pressed.emit()
	await _step(2)
	menu.pages.endless_ground.next_button.pressed.emit()
	await get_tree().scene_changed
	await _step(2)
	var hangar := get_tree().current_scene
	_check("The hangar follows, ready for take-off", hangar.go_button.text == "TAKE OFF" and hangar.go_button.has_focus())
	await _hangar(hangar)
	hangar.choose("mig21bis_field")
	Settings.battlegrounds.endless = {} # The small island stage, where a fight starts at once.
	hangar.go_button.pressed.emit()
	await get_tree().scene_changed
	world = get_tree().current_scene
	player = world.jet
	_check("Deploy opens Endless Dogfight with the selected aircraft", world.mode_name == "Endless Dogfight" and player.aircraft_spec.id == "mig21bis_field")
	await _wave_progression()

	world.get_node("PauseMenu")._restart()
	await get_tree().scene_changed
	world = get_tree().current_scene
	_check("Restart resets the dogfight and preserves player aircraft", world.round_number == 1 and world.enemies_remaining == 4 and Global.score == 0 and world.jet.aircraft_spec.id == "mig21bis_field")
	_check("Restart deploys one fresh wingman", get_tree().get_nodes_in_group("allies") == [world.allies[0]])

	world.get_node("PauseMenu")._to_menu()
	await get_tree().scene_changed
	await _step(2)
	menu = get_tree().current_scene
	menu.entries.free_flight.pressed.emit()
	await _step(2)
	var page = menu.pages.free_flight
	page.maps.highlands.pressed.emit()
	page.presets[2].pressed.emit()
	var chosen: Dictionary = page.draft.duplicate()
	page.next_button.pressed.emit()
	await get_tree().scene_changed
	await _step(2)
	get_tree().current_scene.go_button.pressed.emit()
	await get_tree().scene_changed
	world = get_tree().current_scene
	_check("Free Flight starts over the chosen map, at the chosen time", world.stage.title == "Highlands" and is_equal_approx(world.daylight.hour(), chosen.hour) and world.cloud_cover == chosen.clouds)
	var practice_targets := get_tree().get_nodes_in_group("targets")
	_check("Free Flight has no wingman", get_tree().get_nodes_in_group("allies").is_empty())
	_check("Free Flight deployment after dogfight brings back only solo practice", world.mode_name == "Free Flight" and world.hud.objective_status == "GATES 0/9" and practice_targets.size() == 12 and practice_targets.all(func(target): return target is StaticBody3D))
	var balloon := practice_targets[0]
	world.jet.targeting.track(balloon)
	balloon.take_damage(balloon.max_health, true)
	var replacement: Node3D = world.jet.targeting.tracked
	_check("Destroying a practice balloon selects another immediately", replacement is StaticBody3D and replacement != balloon and replacement.alive)


## Real AI jets fight while the camera follows one of them from below.
func _backdrop() -> void:
	get_tree().change_scene_to_file(MENU)
	await get_tree().scene_changed
	var sky: Node3D = get_tree().current_scene.sky
	_check("The followed jet has a target from the start", sky.prey_of(sky.focus) != null)
	_check("The camera follows six jets, and every Devil can do a Wingbreak", sky.aces().size() == 6 and sky.aces().all(func(ace): return CATALOG.can_wingbreak(ace.aircraft_spec.id) == (ace.pilot.skill == PILOT.Skill.DEVIL)))
	_check("Two Devils in fighters and an Ace in an attacker on each side, free to fire", sky.aces().all(func(ace): return ace.pilot.order == PILOT.Order.FREE and not ace.pilot.hold_fire)
		and [true, false].all(func(side): return _flying(sky, side, PILOT.Skill.DEVIL, "fight") == 2 and _flying(sky, side, PILOT.Skill.ACE, "attack") == 1) and not sky.battle.cease_fire)
	var menu := get_tree().current_scene
	_check("The list is there at first", menu._front.modulate.a == 1.0 and not menu._away)
	_check("No marker of the HUD shows on distant jets", not sky.battle.far.is_empty() and sky.battle._flocks.values().all(func(batch): return batch.materials.all(func(material): return material.get_shader_parameter("shown") == false)))
	_check("Ten Pilots and a bomber on each side", sky.battle.jets.size() == 28
		and [true, false].all(func(side): return _flying(sky, side, PILOT.Skill.PILOT, "fight") == 10 and _flying(sky, side, PILOT.Skill.PILOT, "bomb") == 1))
	_check("Two groups on each side fight below", sky.armies.front.groups.size() == 4 and sky.armies.front.groups.filter(func(group): return group.is_enemy).size() == 2)
	var seen := await _film(sky, 30.0)
	_check("Left alone, it makes way for the battle", menu._away and menu._front.modulate.a == 0.0)
	var drift := InputEventJoypadMotion.new()
	drift.axis_value = 0.1
	get_viewport().push_input(drift)
	_check("  and a drifting stick does not bring it back", menu._away)
	var press := InputEventKey.new()
	press.keycode = KEY_ENTER
	press.pressed = true
	get_viewport().push_input(press)
	await _step(30)
	_check("  but any key does, without pressing an entry", not menu._away and menu._front.visible and menu._front.modulate.a == 1.0
		and menu.pages.values().all(func(page): return not page.visible) and menu.entries.campaign.has_focus())
	# Buttons react when the key is let go.
	for pressed: bool in [false, true, false]:
		press = press.duplicate()
		press.pressed = pressed
		get_viewport().push_input(press)
	_check("  which the next press does", menu.pages.campaign.visible)
	menu.pages.campaign.closed.emit()
	_check("It keeps a target %d%% of the time, and the four shoot for %d frames" % [seen.engaged * 100.0, seen.shots], seen.engaged > 0.8 and seen.shots > 0)
	_check("The camera only follows Devils and Aces, with the jet in the picture, and stays below those that fight jets", seen.aces and seen.framed > 0.97)
	# A steep climb may still carry it into the lowest one for a second.
	_check("No cloud covers it: %.1f%% of the time" % (seen.clouded * 100.0), seen.clouded < 0.05)
	_check("The camera never cuts", seen.turn < 3.0 and seen.step < 60.0)
	while sky._is_lost() or sky._glide < 1.0:
		await _step(1)
	var lost: CharacterBody3D = sky.focus
	lost.take_damage(lost.max_health)
	seen = await _film(sky, 14.0)
	# In such a battle the next one may just have been lost as well.
	for i in 600:
		if sky._is_lost():
			await _step(1)
	_check("After the followed jet is shot down the camera glides to another", is_instance_valid(sky.focus) and not sky.focus.dead and seen.turn < 3.0 and seen.step < 60.0)
	_check("The armies shoot at each other", seen.armies.size() == 2)
	_check("Everybody stays together", sky.battle.jets.all(func(jet): return Vector2(jet.position.x - sky.place.x, jet.position.z - sky.place.z).length() < 9500.0))
	_check("Replacements arrive out of sight", seen.entered > 0 and seen.entered_in_view == 0)
	# Leaving while a replacement is due must not cause an error.
	while sky._is_lost():
		await _step(1)
	sky.focus.take_damage(sky.focus.max_health)
	await _step(4)
	get_tree().current_scene.process_mode = PROCESS_MODE_DISABLED
	get_tree().current_scene.queue_free()
	get_tree().current_scene = null
	await _step(4)


func _flying(sky: Node3D, hostile: bool, skill: int, tactics: String) -> int:
	return sky.battle.jets.filter(func(jet): return jet.is_enemy == hostile and jet.pilot.skill == skill and CATALOG.tactics(jet.aircraft_spec.id) == tactics).size()


func _film(sky: Node3D, seconds: float) -> Dictionary:
	var known: Array = sky.aces().map(func(ace): return ace.get_instance_id())
	var camera: Camera3D = sky.camera
	var pose := camera.global_transform
	var seen := {"shots": 0, "turn": 0.0, "step": 0.0, "entered": 0, "entered_in_view": 0, "aces": true, "armies": {}}
	var engaged := 0
	var framed := 0
	var clouded := 0
	var settled := 0
	for tick in roundi(seconds * 60.0):
		await _step(1)
		seen.turn = maxf(seen.turn, pose.basis.get_rotation_quaternion().angle_to(camera.global_basis.get_rotation_quaternion()) * 60.0)
		seen.step = maxf(seen.step, pose.origin.distance_to(camera.global_position))
		pose = camera.global_transform
		for unit in sky.armies.front.units:
			if is_instance_valid(unit.prey):
				seen.armies[unit.is_enemy] = true
		for ace in sky.aces():
			if not known.has(ace.get_instance_id()):
				known.append(ace.get_instance_id())
				seen.entered += 1
				seen.entered_in_view += 1 if camera.is_position_in_frustum(ace.global_position) else 0
		if sky._is_lost() or sky._glide < 1.0:
			continue
		var at: Vector3 = sky.focus.global_position
		settled += 1
		engaged += 1 if sky.prey_of(sky.focus) else 0
		seen.aces = seen.aces and sky.focus.pilot.skill >= PILOT.Skill.ACE
		# Over a target on the ground the camera looks down.
		var strikes: bool = CATALOG.tactics(sky.focus.aircraft_spec.id) == "attack"
		framed += 1 if camera.is_position_in_frustum(at) and (strikes or camera.global_position.y < at.y) else 0
		clouded += 1 if sky.clouds.density_at(at) > 0.05 else 0
		# One jet may find no shot for a while, but somebody always does.
		seen.shots += 1 if sky.aces().any(func(ace): return ace.fire_gun or ace.fire_missile) else 0
	seen.engaged = engaged / maxf(settled, 1.0)
	seen.framed = framed / maxf(settled, 1.0)
	seen.clouded = clouded / maxf(settled, 1.0)
	return seen


func _hangar(hangar: Control) -> void:
	_check("It lists every type once", hangar.type_buttons.size() == CATALOG.by_type().size())
	var complete := true
	for spec: Dictionary in CATALOG.get_all().filter(func(entry): return CATALOG.is_playable(entry.id)):
		hangar.choose(spec.id)
		await _step(1)
		complete = complete and Settings.selected_aircraft == spec.id and hangar.paint_buttons[spec.id].button_pressed and hangar.type_buttons[spec.model_path.get_base_dir()].button_pressed and not spec.features.is_empty()
	_check("Every aircraft and paint scheme can be shown and is saved at once", complete)
	hangar.choose("mig29a")
	await _step(40)
	var bar: ProgressBar = hangar._bars.post_stall
	_check("The hangar rates it beyond the stall: %d of 100" % bar.value, absf(bar.value - CATALOG.post_stall_rating(CATALOG.get_by_id("mig29a"))) <= 1.0)
	var sortie := Global.sortie
	for row: Array in [["endless_dogfight", "a10c", true], ["endless_dogfight", "f35a", false], ["free_flight", "a10c", false]]:
		Global.sortie = {"scene": "res://scenes/flight/%s.tscn" % row[0]}
		hangar.choose(row[1])
		_check("%s %s a warning about dogfights in %s" % [row[1], "brings" if row[2] else "needs no", row[0]], hangar._warning.visible == row[2])
	Global.sortie = sortie
	hangar.choose("f14a_sundown")
	hangar._confirm(CATALOG.get_by_id("f35a").model_path.get_base_dir())
	hangar._confirm(CATALOG.get_by_id("f14a").model_path.get_base_dir())
	_check("Each type remembers its paint scheme", Settings.selected_aircraft == "f14a_sundown")


func _landing_gear() -> void:
	var model: Node3D = player.model
	model.lower_gear(true)
	_check("Lowering the gear swaps the closed doors for the wheels", model._gear_down.visible and not model._gear_up.visible)
	model.lower_gear(false)
	_check("Raising it swaps them back", not model._gear_down.visible and model._gear_up.visible)


func _levels(wave: int) -> Array:
	return world._wave_roster(wave).map(func(slot): return slot.level)


func _wave_progression() -> void:
	player.set_physics_process(false)
	var ally: CharacterBody3D = world.allies[0]
	_check("One Pilot wingman joins the player", get_tree().get_nodes_in_group("allies") == [ally] and ally.pilot.skill == PILOT.Skill.PILOT and Global.jet == player and ally.camera_rig == null)
	var bandits := get_tree().get_nodes_in_group("targets")
	_check("Round one fields only four Novice MiGs", world.round_number == 1 and bandits.size() == 4 and Global.rings_total == 0 and bandits.all(func(bandit): return bandit.aircraft_spec.id == "mig21bis" and bandit.pilot.skill == PILOT.Skill.NOVICE))
	_check("Dogfight HUD tracks round and remaining aircraft", world.hud.objective_status == "ROUND 1   HOSTILES 4" and player.targeting.tracked == bandits[0])
	var starting_ranges: Array[float] = []
	for bandit in bandits:
		starting_ranges.append(player.position.distance_to(bandit.position))
	await _step(45)
	var closing := true
	for i in bandits.size():
		closing = closing and player.position.distance_to(bandits[i].position) < starting_ranges[i] - 80.0
	_check("All four MiGs approach the player", closing)
	_check("Wingman pursues a MiG", bandits.has(ally.targeting.tracked) and ally.pilot.mode == PILOT.Mode.PURSUE)
	ally.set_physics_process(false)

	for bandit in bandits:
		bandit.set_physics_process(false)
	bandits[0].position = player.position + Vector3.FORWARD * 1600.0
	bandits[1].position = player.position + Vector3.BACK * 2800.0
	bandits[2].position = player.position + Vector3(-650.0, 0.0, -2900.0)
	bandits[3].position = player.position + Vector3(180.0, 0.0, -2800.0)
	player.targeting.track(bandits[0])
	_check("Manual target selection still cycles off the best contact", player.targeting.select_target_in_view() == bandits[3])
	player.targeting.track(bandits[0])
	await _step(45)
	_check("Original target has a full seeker lock before destruction", player.targeting.has_firing_lock())

	player.health = 7
	player.gun.ammo = 12
	player.launcher.ammo = 9
	bandits[2].take_damage(bandits[2].max_health, true)
	_check("Destroying an unselected MiG preserves the selected target and lock", player.targeting.tracked == bandits[0] and player.targeting.has_firing_lock())
	bandits[0].take_damage(bandits[0].max_health, true)
	_check("Destroying the selected MiG immediately selects the best remaining radar contact", player.targeting.tracked == bandits[3])
	_check("Replacement selection starts with a fresh seeker lock", player.targeting.lock_strength == 0.0 and not player.targeting.has_firing_lock())
	bandits[3].take_damage(bandits[3].max_health, true)
	_check("The last surviving MiG is selected even behind the player", player.targeting.tracked == bandits[1])
	await _step(2)
	_check("A surviving MiG holds the round open", world.round_number == 1 and world.enemies_remaining == 1 and Global.score == 1500)
	bandits[1]._crash()
	_check("Losing the last target clears the selection immediately", player.targeting.tracked == null)
	await _step(2)
	_check("A terrain loss clears the last contact without kill points", world.enemies_remaining == 0 and Global.score == 1500 and get_tree().get_nodes_in_group("targets").is_empty())
	var pause := world.get_node("PauseMenu")
	var remaining_break: float = world._next_wave_in
	pause.pause()
	await _step(8)
	_check("Pausing holds the wave intermission", is_equal_approx(world._next_wave_in, remaining_break))
	pause.resume()

	player.position = Vector3(6500, 4250, 0)
	player.basis = Basis.looking_at(Vector3.RIGHT)
	await _step(220)
	_check("The next squadron arrives without resupplying an ordinary round", world.round_number == 2 and world.enemies_remaining == 4 and player.health == 7 and player.gun.ammo == 12 and player.launcher.ammo == 9)
	_check("A surviving wingman carries over without duplicates", get_tree().get_nodes_in_group("allies") == [ally])
	var pursuer := get_tree().get_first_node_in_group("targets")
	pursuer.targeting.track(ally)
	ally.take_damage(ally.max_health, true)
	_check("Enemy releases the lost wingman before the next flight tick", pursuer.targeting.tracked == null)
	await _step(15)
	_check("Wingman loss preserves score and hostiles, pursuer switches to player", not is_instance_valid(ally) and Global.score == 1500 and world.enemies_remaining == 4 and pursuer.targeting.tracked == player)
	var safe_ingress := true
	for bandit in get_tree().get_nodes_in_group("targets"):
		var offset: Vector3 = player.position - bandit.position
		safe_ingress = safe_ingress and world.stage.edge_distance(Vector2(bandit.position.x, bandit.position.z)) > 0.0 and bandit.position.y < world.stage.ceiling and (-bandit.basis.z).dot(offset.normalized()) > 0.97
	_check("Edge-of-map waves arrive in bounds and face the player", safe_ingress)

	_check("Wave size increases by one after each five completions", world._wave_roster(5).size() == 4 and world._wave_roster(6).size() == 5 and _levels(11).size() == 6)
	_check("Pilot enters in round 11 and Ace enters in round 31", _levels(10).count(PILOT.Skill.NOVICE) == 5 and _levels(11).count(PILOT.Skill.PILOT) == 1 and not _levels(30).has(PILOT.Skill.ACE) and _levels(31).count(PILOT.Skill.ACE) == 1)
	var late_roster: Array = _levels(100)
	_check("Later rounds keep a mix of all three difficulties", late_roster.size() == 23 and late_roster.has(PILOT.Skill.NOVICE) and late_roster.has(PILOT.Skill.PILOT) and late_roster.has(PILOT.Skill.ACE))

	world.round_number = 19
	for bandit in get_tree().get_nodes_in_group("targets"):
		bandit.take_damage(bandit.max_health, true)
	await _step(220)
	var milestone_bandits := get_tree().get_nodes_in_group("targets")
	_check("Round 20 deploys a seven-ship squadron", world.round_number == 20 and milestone_bandits.size() == 7)
	_check("Next wave replaces the lost wingman once", get_tree().get_nodes_in_group("allies") == [world.allies[0]] and world.allies[0].pilot.skill == PILOT.Skill.PILOT)
	world.allies[0].health = 1
	_check("Resupply waits until round 20 is cleared", player.health == 7 and player.gun.ammo == 12 and player.launcher.ammo == 9)
	player.launcher._reloads.fill(2.0)
	var position := player.position
	for bandit in milestone_bandits:
		bandit.take_damage(bandit.max_health, true)
	_check("Clearing round 20 repairs and rearms in flight", player.position == position and player.health == player.max_health and player.gun.ammo == player.gun.max_ammo and player.launcher.ammo == player.launcher.max_ammo and player.launcher.loaded_count() == 2)
	_check("Round 20 service includes the surviving wingman", world.allies[0].health == world.allies[0].max_health)
	await _step(220)
	_check("Round 21 continues with eight MiGs", world.round_number == 21 and world.enemies_remaining == 8)
	player.set_physics_process(true)
	player.take_damage(player.max_health, true)
	await _step(20)
	var wreck: Node3D = player.wreck
	_check("Crash camera follows the falling player", player.camera_rig.is_position_in_frustum(wreck.global_position) and player.global_position.is_equal_approx(wreck.global_position))
	player.respawn()
	_check("Manual respawn leaves the old wreck independent", is_instance_valid(wreck) and player.model.get_parent() == player and player.model.is_visible_in_tree() and player.wreck == null)
	_check("Sandbox respawn preserves the active wave", world.round_number == 21 and world.enemies_remaining == 8 and player.health == player.max_health)


func _choose(button: OptionButton, id: String) -> void:
	for index in button.item_count:
		if button.get_item_metadata(index) == id:
			button.select(index)
			button.item_selected.emit(index)
			return
	_check("Menu choice available: " + id, false)


func _balance_estimate() -> void:
	var even := SETUP.balance(SETUP.DEFAULTS, "f35a")
	var swarm := SETUP.DEFAULTS.duplicate(true)
	swarm.enemies[0].count = 40
	var aces := SETUP.DEFAULTS.duplicate(true)
	aces.enemies[0].skill = "ACE"
	_check("Default matchup rates as balanced", even > 0.5 and even < 1.5)
	_check("Balance scales with enemy count and skill", is_equal_approx(SETUP.balance(swarm, "f35a"), even * 10.0) and is_equal_approx(SETUP.balance(aces, "f35a"), even * 3.0))


func _squad_spawns() -> void:
	player = world.jet
	player.set_physics_process(false)
	var formed := true
	var in_bounds := true
	var clear := true
	var separate := true
	var leaders := {}
	for sample in 40:
		# Alternate the opening position with the map edge, facing outward.
		player.position = Vector3(0, 640, 5820) if sample % 2 == 0 else Vector3(6500, 4250, 0)
		var origin := Vector2(player.position.x, player.position.z)
		var poses: Array[Transform3D] = world._squad_poses(42, origin, -origin.normalized(), deg_to_rad(60.0), world.ENEMY_RANGE, player.position)
		formed = formed and poses.size() == 42
		leaders[poses[0].origin] = true
		for i in poses.size():
			var pose := poses[i]
			var lead := poses[i - i % 4]
			var slot: Vector2 = world.WING_FORMATION[i % 4]
			formed = formed and is_equal_approx(pose.origin.y, lead.origin.y) and pose.basis.is_equal_approx(lead.basis) and absf(pose.origin.distance_to(lead.origin) - slot.length()) < 0.1
			in_bounds = in_bounds and world.stage.edge_distance(Vector2(pose.origin.x, pose.origin.z)) > 450.0 and pose.origin.y < world.stage.ceiling - 300.0
			clear = clear and pose.origin.y > world.terrain.sample_height(pose.origin.x, pose.origin.z) + 300.0 and pose.origin.distance_to(player.position) > 2300.0
			if i % 4 == 0:
				for other in range(0, i, 4):
					separate = separate and pose.origin.distance_to(poses[other].origin) > 100.0
	_check("Waves form four-ship wings plus one smaller squad", formed)
	_check("Squads start inside the combat area", in_bounds)
	_check("Squads start clear of terrain and the player", clear)
	_check("Squad leaders keep apart", separate)
	_check("Squad positions change every time", leaders.size() == 40)
	player.set_physics_process(true)


func _custom_deployment() -> void:
	var invalid := SETUP.normalize({"allies": [], "enemies": [{"count": -1}, null], "grow": "no"})
	_check("Invalid enemy data falls back to defaults and solo remains valid", invalid.allies.is_empty() and invalid.enemies == SETUP.DEFAULTS.enemies and invalid.grow)
	var stale := SETUP.normalize({"allies": [{"aircraft": "gone", "skill": "OFF", "count": 999}]})
	_check("Removed models and unusable skills are repaired without capping the count", stale.allies[0].aircraft == "f35a" and stale.allies[0].skill == "PILOT" and SETUP.total(stale.allies) == 999)
	var devils := SETUP.normalize({"allies": [{"aircraft": "a10c", "skill": "DEVIL", "count": 1}], "enemies": [{"aircraft": "mig21bis", "skill": "DEVIL", "count": 1}, {"aircraft": "mig29a", "skill": "DEVIL", "count": 1}]})
	_check("Saved Devils in aircraft without a Wingbreak become Aces", devils.allies[0].skill == "ACE" and devils.enemies[0].skill == "ACE" and devils.enemies[1].skill == "DEVIL")
	_balance_estimate()
	world.get_node("PauseMenu")._to_menu()
	await get_tree().scene_changed
	var menu := get_tree().current_scene
	menu.open_page("endless")
	await _step(2)
	var editor = menu.pages.endless
	var blue: Dictionary = editor._teams.allies
	var red: Dictionary = editor._teams.enemies
	_check("All registered aircraft and active pilot profiles are offered",
		blue.controls[0].aircraft.item_count == SETUP.CATALOG.get_all().filter(SETUP.offers).size()
		and blue.controls[0].skill.item_count == PILOT.PROFILES.size()
		and red.controls[0].skill.item_count == PILOT.PROFILES.size() + 1)
	var can_pick := func(key: String) -> bool:
		var skill: OptionButton = red.controls[0].skill
		return range(skill.item_count).any(func(index): return skill.get_item_metadata(index) == key and not skill.is_item_disabled(index))
	_check("No Devil flies a MiG-21, but anybody else does", not can_pick.call("DEVIL") and ["progressive", "NOVICE", "PILOT", "VETERAN", "ACE"].all(can_pick))
	_choose(red.controls[0].aircraft, "j20")
	_check("  while one flies a J-20", can_pick.call("DEVIL"))
	_choose(red.controls[0].skill, "DEVIL")
	_choose(red.controls[0].aircraft, "f14a")
	_check("  and hands over to an Ace if the aircraft changes", editor._draft.enemies[0].skill == "ACE" and red.controls[0].skill.get_selected_metadata() == "ACE" and not can_pick.call("DEVIL"))
	_choose(red.controls[0].skill, "progressive")
	_check("Small battles show no performance note", not editor._performance.visible)
	_choose(red.controls[0].aircraft, "a10c")
	_check("An A-10C can be chosen, with a warning", editor._attackers.visible and editor._draft.enemies[0].aircraft == "a10c")
	_check("A B-29 cannot be chosen", range(red.controls[0].aircraft.item_count).all(func(index): return red.controls[0].aircraft.get_item_metadata(index) != "b29"))
	_choose(red.controls[0].aircraft, "mig21bis")
	_check("Fighters need no such warning", not editor._attackers.visible)
	for i in 36:
		red.controls[0].plus.pressed.emit()
	_check("Lopsided matchups warn but can still deploy", editor._balance.text.begins_with("Severely outmatched") and not editor._deploy.disabled)
	red.controls[0].number.text_changed.emit("1200")
	_check("Typed counts apply and huge battles show a performance note", SETUP.total(editor._draft.enemies) == 1200 and editor._performance.visible)
	red.controls[0].number.text_changed.emit("4")
	_check("Warning clears with the default matchup", editor._balance.text.contains("close in strength"))
	_choose(red.controls[0].skill, "ACE")
	_check("Changing skill updates the warning", editor._balance.text.containsn("outmatched"))
	_check("Final enemy flight cannot be deleted", red.controls[0].remove.disabled)
	blue.controls[0].remove.pressed.emit()
	await _step(2)
	_check("Allied list can be empty", blue.controls.is_empty() and blue.add.has_focus())
	blue.add.pressed.emit()
	blue.controls[0].plus.pressed.emit()
	blue.add.pressed.emit()
	_choose(blue.controls[1].aircraft, "mig21bis_field")
	_choose(blue.controls[1].skill, "ACE")
	red.controls[0].minus.pressed.emit()
	_choose(red.controls[0].skill, "NOVICE")
	red.add.pressed.emit()
	_choose(red.controls[1].aircraft, "f35a")
	_choose(red.controls[1].skill, "PILOT")
	editor._growth.button_pressed = false
	await _step(3)
	editor._deploy.pressed.emit()
	await _step(2)
	menu.pages.endless_ground.next_button.pressed.emit()
	await get_tree().scene_changed
	await _step(2)
	Settings.battlegrounds.endless = {}
	get_tree().current_scene.go_button.pressed.emit()
	await get_tree().scene_changed
	world = get_tree().current_scene
	var bandits := get_tree().get_nodes_in_group("targets")
	var novices := bandits.filter(func(b): return b.aircraft_spec.id == "mig21bis" and b.pilot.skill == PILOT.Skill.NOVICE)
	var pilots := bandits.filter(func(b): return b.aircraft_spec.id == "f35a" and b.pilot.skill == PILOT.Skill.PILOT)
	_check("Mixed enemy models and skill levels deploy together", bandits.size() == 4 and novices.size() == 3 and pilots.size() == 1)
	var survivor: CharacterBody3D = world.allies[0]
	var lost: CharacterBody3D = world.allies[2]
	_check("Three allies occupy distinct slots with the requested pilots", world.allies.size() == 3 and survivor.position != world.allies[1].position and lost.aircraft_spec.id == "mig21bis_field" and lost.pilot.skill == PILOT.Skill.ACE)
	_check("Fixed flights keep size and skill in later rounds", _levels(100).size() == 4 and _levels(100).count(PILOT.Skill.NOVICE) == 3)
	lost._crash()
	await _step(2)
	_check("Losing one ally leaves the enemy count unchanged", world.enemies_remaining == 4 and get_tree().get_nodes_in_group("allies").size() == 2)
	world.round_number = 20
	for ally in get_tree().get_nodes_in_group("allies"):
		ally.health = 1
	for bandit in bandits:
		bandit._crash()
	_check("Service reaches all surviving allies", survivor.health == survivor.max_health and world.allies[1].health == world.allies[1].max_health)
	await _step(220)
	var replacement: CharacterBody3D = world.allies[2]
	_check("Next wave replaces only missing allied slots with matching aircraft and pilots",
		world.allies[0] == survivor and get_tree().get_nodes_in_group("allies").size() == 3
		and replacement.aircraft_spec.id == "mig21bis_field" and replacement.pilot.skill == PILOT.Skill.ACE
		and world.enemies_remaining == 4)
	Settings.endless_setup = {}
	Settings._load_settings()
	world.get_node("PauseMenu")._restart()
	await get_tree().scene_changed
	world = get_tree().current_scene
	_check("Saved custom setup survives reload and restart", world.round_number == 1 and world.allies.size() == 3 and world.allies[2].pilot.skill == PILOT.Skill.ACE and world._wave_roster(6).size() == 4)
	Settings.endless_setup = SETUP.normalize({"allies": [], "enemies": [{"count": 1, "aircraft": "f35a", "skill": "ACE"}]})
	world.get_node("PauseMenu")._restart()
	await get_tree().scene_changed
	world = get_tree().current_scene
	_check("Solo dogfight spawns one hostile and no allies", world.enemies_remaining == 1 and get_tree().get_nodes_in_group("allies").is_empty() and world.jet.targeting.tracked.aircraft_spec.id == "f35a")
	_check("Growth reinforces the selected flight", _levels(6) == [PILOT.Skill.ACE, PILOT.Skill.ACE])
	_squad_spawns()
