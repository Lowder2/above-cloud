extends Node
## Run with --headless --fixed-fps 60 res://tests/enemy_ai.tscn.

const SETUP := preload("res://scripts/world/endless_setup.gd")
const PILOT := preload("res://scripts/ai/enemy_pilot.gd")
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


func _step(frames: int) -> void:
	for frame in frames:
		await get_tree().physics_frame


func _run() -> void:
	var original_aircraft := Settings.selected_aircraft
	var original_setup := Settings.endless_setup
	Settings.selected_aircraft = "f35a"
	Settings.endless_setup = SETUP.normalize({})
	world = FLIGHT.instantiate()
	add_child(world)
	player = world.jet
	await _step(2)
	var practice_targets := get_tree().get_nodes_in_group("targets")
	_check("Free Flight has nine gates and twelve stationary targets", world.rings.size() == 9 and practice_targets.size() == 12 and practice_targets.all(func(target): return target is StaticBody3D))
	_radar_bounds()
	await _missile_exhaust()
	await _last_missile()
	await _countermeasures()
	for level in [PILOT.Difficulty.NOVICE, PILOT.Difficulty.PILOT, PILOT.Difficulty.ACE]:
		await _opening_pass(level)
		await _gun_pass(level)
	for id in ["mig21bis", "f35a"]:
		await _dive(id, PILOT.Difficulty.PILOT)
		await _dive(id, PILOT.Difficulty.ACE)
	await _dive("mig21bis", PILOT.Difficulty.NOVICE)
	await _lost_lock()
	await _defensive_break()
	await _wrecks()
	await _combat_sounds()
	await _player_attack()
	await _player_damage()
	await _salvo_warning()
	await _team_targeting()
	await _team_combat()
	world.queue_free()
	await _step(2)
	# Keep the runner under the root while the deployment buttons replace the active scene.
	get_tree().current_scene = null
	await _deployment()
	await _custom_deployment()
	Settings.selected_aircraft = original_aircraft
	Settings.endless_setup = original_setup
	Settings._save_settings()
	print("ENEMY AI RESULT fail=", failures)
	get_tree().quit(1 if failures else 0)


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
	_check("Missile indicators empty on launch", player.launcher.readiness() == 0.0)
	var missile := get_tree().get_first_node_in_group("missiles") as Area3D
	var trail: MeshInstance3D = missile._trail
	var motor: AudioStreamPlayer3D = missile._motor
	var boost_length: float = missile._plume.scale.z
	var nozzle: Vector3 = missile.global_position + missile.global_basis.z * missile.NOZZLE_Z
	_check("Trail starts at launch nozzle", (trail.global_position + trail._samples[0].center).is_equal_approx(nozzle))
	_check("Ignition and looping flight motor are separate", motor.stream != player.launcher._sfx.stream and motor.stream.loop_mode == AudioStreamWAV.LOOP_FORWARD)
	await _step(16)
	_check("Indicators refill during the firing delay", absf(player.launcher.readiness() - 0.5) < 0.05)
	await _step(89)
	_check("Missile ready after firing delay", player.launcher.readiness() == 1.0)
	var path: Array = trail._samples
	var tail: Vector3 = trail.global_position + path.back().center
	nozzle = missile.global_position + missile.global_basis.z * missile.NOZZLE_Z
	_check("Trail follows nozzle at maximum speed", missile.speed == missile.MAX_SPEED and tail.is_equal_approx(nozzle))
	_check("One continuous strip with bounded history", trail.mesh.get_surface_count() == 1 and path.size() > 2 and path.size() <= ceili(60 * trail.LIFETIME) + 1)
	_check("Sustained flame and motor after boost", missile._plume.scale.z < boost_length and missile._plume.scale.z > 0.0 and motor.playing)
	missile.life = 0.01
	await _step(3)
	_check("Smoke outlasts the motor and missile", not is_instance_valid(motor) and not is_instance_valid(missile) and is_instance_valid(trail))
	await _step(90)
	_check("Spent trail clears itself", not is_instance_valid(trail))
	player.set_physics_process(true)


func _last_missile() -> void:
	var launcher: Node3D = player.launcher
	launcher.ammo = 1
	# The exhaust check fired from the first of the four alternating rails.
	_check("Last store is on the next firing rail", launcher.rail_loaded(1) and not launcher.rail_loaded(0) and not launcher.rail_loaded(2) and not launcher.rail_loaded(3))
	launcher._launch()
	_check("Last missile starts magazine reload", launcher.reloading and launcher.readiness() == 0.0)
	get_tree().get_first_node_in_group("missiles").life = 0.01
	await _step(150)
	_check("Reload indicators use the longer magazine timer", absf(launcher.readiness() - 0.5) < 0.01)
	await _step(152)
	_check("Reload restores all stores", launcher.ammo == launcher.max_ammo and launcher.readiness() == 1.0 and not launcher.reloading)


func _spawn(level: int, aircraft: String) -> CharacterBody3D:
	player.respawn()
	player.invulnerable = 0.0
	var position := Vector3(1050.0, 930.0, 2450.0)
	var pose := Transform3D(Basis.looking_at(player.position - position), position)
	opponent = world._spawn_enemy(level, aircraft, pose)
	player.targeting.track(opponent)
	return opponent


func _clear_fight() -> void:
	if is_instance_valid(opponent):
		opponent.queue_free()
	for missile in get_tree().get_nodes_in_group("missiles"):
		missile.queue_free()
	await _step(2)


func _countermeasures() -> void:
	var enemy := _spawn(PILOT.Difficulty.PILOT, "mig21bis")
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
	var rsb := InputEventJoypadButton.new()
	rsb.button_index = JOY_BUTTON_RIGHT_STICK
	rsb.pressed = true
	_check("RSB releases flares without switching cameras", rsb.is_action("drop_flares") and not rsb.is_action("camera_toggle"))
	_check("X switches camera", InputMap.action_has_event("camera_toggle", Settings._btn(JOY_BUTTON_X)))
	player.set_physics_process(true)
	# Rolls 0.734 and 0.946, including the decoy selection on the first success.
	seed(6)
	Input.parse_input_event(rsb)
	Input.flush_buffered_events()
	await _step(2)
	_check("One RSB press starts a four-second cooldown", absf(player.flare_cooldown - 4.0) < 0.04 and player.camera_rig.mode == 0)
	var decoy: Node3D = salvo[0].target
	_check("90% diversion rolls independently for each inbound", player.FLARE_DIVERSION_CHANCE == 0.9 and decoy is FLARE and salvo[1].target == player)
	_check("Remaining threat keeps alarm active", player.missile_inbound() and world.hud._missile_alarm.playing)
	var start: Vector3 = salvo[0].direction
	await _step(25)
	_check("Diverted missile steers away while failed roll stays locked", salvo[0].direction.angle_to(start) > 0.01 and salvo[1].target == player)
	rsb.pressed = false
	Input.parse_input_event(rsb)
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
	var name_of_level: String = PILOT.Difficulty.keys()[level]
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
	var expected: float = [0.0, 4.5, 1.85, 0.85][level]
	_check("%s launch %.2fs after lock" % [name_of_level, wait_time], lock_frame >= 0 and absf(wait_time - expected) < 0.05)
	_check("Warning and real missile", player.missile_inbound() and enemy.targeting.tracked == player)
	# Isolate missile damage from any follow-up gun burst during the merge.
	enemy.gun.set_physics_process(false)
	await _step(155)
	if level == PILOT.Difficulty.NOVICE:
		_check("Late crossing shot misses", not player.missile_inbound() and player.health == player.max_health)
	else:
		_check("Missile damages player once", player.health == player.max_health - 3)
	await _clear_fight()


func _gun_pass(level: int) -> void:
	var enemy := _spawn(level, "f35a")
	player.position = Vector3(0, 1600, 1500)
	enemy.position = player.position + Vector3.BACK * 375.0
	enemy.basis = Basis.IDENTITY
	await _step(100)
	var rounds: int = enemy.gun.MAX_AMMO - enemy.gun.ammo
	var minimum: int = [0, 1, 5, 8][level]
	var maximum: int = [0, 2, 7, 12][level]
	_check("%s fired %d rounds" % [PILOT.Difficulty.keys()[level], rounds], rounds >= minimum and rounds <= maximum)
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
	if level == PILOT.Difficulty.NOVICE:
		_check("Late novice pullout crashes without awarding a kill", not is_instance_valid(enemy) and Global.score == before)
	else:
		_check("%s %s recovers by steering" % [id, PILOT.Difficulty.keys()[level]], is_instance_valid(enemy) and climbed and enemy.invulnerable == 0)
	await _clear_fight()


func _lost_lock() -> void:
	var enemy := _spawn(PILOT.Difficulty.PILOT, "mig21bis")
	player.position = Vector3(0, 1800, 1800)
	enemy.position = player.position + Vector3.BACK * 1600.0
	enemy.basis = Basis.IDENTITY
	await _step(122)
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
	await _step(70)
	_check("Cover interrupts lock and launch", not enemy.targeting.has_firing_lock() and enemy.launcher.ammo == enemy.launcher.max_ammo)
	wall.queue_free()
	await _step(85)
	_check("Pilot must wait again after reacquiring", enemy.targeting.has_firing_lock() and not player.missile_inbound())
	await _clear_fight()


func _defensive_break() -> void:
	var enemy := _spawn(PILOT.Difficulty.ACE, "f35a")
	player.position = Vector3(0, 1800, 1800)
	enemy.position = player.position + Vector3.FORWARD * 1500.0
	enemy.basis = Basis(Vector3.UP, PI)
	await _step(45)
	Input.action_press("fire_missile")
	await _step(2)
	Input.action_release("fire_missile")
	await _step(8)
	_check("Ace reacts to the player's launch without mirroring input", enemy.pilot.mode == PILOT.Mode.EXTEND and enemy.launcher.ammo == enemy.launcher.max_ammo)
	_check("Ace responds with its own flares", enemy.flare_cooldown > 3.8 and player.flare_cooldown == 0.0)
	await _step(98)
	_check("Ace quickly resumes pursuit", enemy.pilot.mode == PILOT.Mode.PURSUE)
	await _clear_fight()


func _wreck_blasts() -> Array:
	return world.get_children().filter(func(node): return node is EXPLOSION and node.wreck_blast)


func _wrecks() -> void:
	var enemy := _spawn(PILOT.Difficulty.PILOT, "mig21bis")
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
	await _step(ceili(remaining * 60.0) - 1)
	_check("Wreck remains intact until the timer expires", is_instance_valid(wreck) and _wreck_blasts().is_empty())
	await _step(2)
	var blasts := _wreck_blasts()
	_check("Timed airburst explodes once above ground without extra points", not is_instance_valid(wreck) and blasts.size() == 1 and blasts[0].position.y > 2700 and Global.score == before + 500)

	for land in [true, false]:
		var site := Vector3(0, 0, 1500) if land else Vector3(6000, 0, 5200)
		var floor_y: float = maxf(world.terrain.sample_height(site.x, site.z), 0.0)
		var ally: CharacterBody3D = world._spawn_ally(PILOT.Difficulty.NOVICE, "f35a", Transform3D(Basis.IDENTITY, site + Vector3.UP * (floor_y + 40.0)))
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
	var enemy := _spawn(PILOT.Difficulty.PILOT, "mig21bis")
	enemy.set_physics_process(false)
	enemy.position = player.position + Vector3.FORWARD * 350.0
	await _step(2)
	player.gun._fire()
	_check("Cannon burst sounds while firing", player.gun._burst.playing and _voices("hull_hit").size() == 1)
	await _step(12)
	_check("Cannon burst ends when the trigger is released", not player.gun._burst.playing)
	for i in 5:
		player.gun._fire()
	_check("Gun kill is heard at once and follows the wreck", _voices("airframe_kill").size() == 1 and _voices("airframe_kill")[0].get_parent() == enemy.wreck)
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
		var passing := _spawn(PILOT.Difficulty.PILOT, "f35a")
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
	var enemy := _spawn(PILOT.Difficulty.ACE, "mig21bis_field")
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
	var enemy := _spawn(PILOT.Difficulty.ACE, "f35a")
	player.set_physics_process(false)
	enemy.set_physics_process(false)
	player.position = Vector3(0, 1800, 1800)
	enemy.position = player.position + Vector3.BACK * 550.0
	enemy.basis = Basis.IDENTITY
	await _step(55)
	_check("Full player hull starts at zero damage", player.health == 18 and world.hud.damage_percent() == 0)
	for hit in range(1, 7):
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


func _salvo_warning() -> void:
	var enemy := _spawn(PILOT.Difficulty.PILOT, "mig21bis")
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
	await _step(3)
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
	for level in [PILOT.Difficulty.NOVICE, PILOT.Difficulty.PILOT, PILOT.Difficulty.ACE]:
		var ally := world._spawn_ally(level, "f35a", Transform3D(Basis.IDENTITY, start)) as CharacterBody3D
		var near_jet := world._spawn_enemy(level, "mig21bis", Transform3D(Basis.IDENTITY, start + Vector3.BACK * 500)) as CharacterBody3D
		var far_jet := world._spawn_enemy(level, "mig21bis", Transform3D(Basis.IDENTITY, start + Vector3.FORWARD * 2000)) as CharacterBody3D
		var tier: String = PILOT.Difficulty.keys()[level]
		_check("%s ally uses the shared pilot and airframe" % tier, ally.pilot.difficulty == level and ally._pitch_rate == player._pitch_rate and ally.max_health == near_jet.max_health)
		var ally_picks := 0
		var near_picks := 0
		for i in 1000:
			if near_jet.targeting._find_target() == ally:
				ally_picks += 1
			if ally.targeting._find_target() == near_jet:
				near_picks += 1
		var expected: int = [0, 800, 500, 200][level]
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
	var ally := world._spawn_ally(PILOT.Difficulty.PILOT, "f35a", Transform3D(Basis.IDENTITY, start)) as CharacterBody3D
	var enemy := world._spawn_enemy(PILOT.Difficulty.PILOT, "mig21bis", Transform3D(Basis(Vector3.UP, PI), start + Vector3.FORWARD * 600)) as CharacterBody3D
	# The ally is directly between the player and the enemy.
	player.targeting.track(enemy)
	player.targeting.track(ally)
	player.gun._fire()
	_check("Player can fire through the ally but cannot select it", ally.health == 6 and enemy.health == 5 and player.targeting.tracked == enemy)
	await _step(4)
	_check("AI jets acquire and fire on each other", ally.targeting.tracked == enemy and enemy.targeting.tracked == ally and ally.health == 5 and enemy.health == 4)
	for aircraft in [ally, enemy]:
		aircraft.set_physics_process(false)
		aircraft.fire_gun = false
	await _step(45)
	_check("Opposing pilots hold independent firing locks", ally.targeting.has_firing_lock() and enemy.targeting.has_firing_lock())
	enemy.launcher._launch()
	ally.launcher._launch()
	_check("Missile warnings follow the selected aircraft", ally.missile_inbound() and enemy.missile_inbound() and not player.missile_inbound())
	player._release_flares()
	_check("Player flares leave missiles tracking other jets alone", ally.missile_inbound() and enemy.missile_inbound())
	await _step(75)
	_check("Both missiles damage the opposing side", ally.health == 2 and enemy.health == 1 and player.health == player.max_health)
	var before := Global.score
	ally.gun._fire()
	_check("Wingman immediately releases the destroyed MiG and lock", ally.targeting.tracked == null and ally.targeting.lock_strength == 0.0)
	ally.set_physics_process(true)
	await _step(15)
	_check("Ally kill scores once and ignores practice balloons", Global.score == before + 500 and not is_instance_valid(enemy) and ally.targeting.tracked == null)
	ally.queue_free()
	player.set_physics_process(true)
	await _step(2)


func _deployment() -> void:
	get_tree().change_scene_to_file(MENU)
	await get_tree().scene_changed
	await _step(2)
	var menu := get_tree().current_scene
	menu._deploy_button.pressed.emit()
	await _step(2)
	_check("Hangar offers both flight modes and defaults to Free Flight", menu._mode_selector.item_count == 2 and menu._mode_selector.get_item_text(menu._mode_selector.selected) == "FREE FLIGHT")
	menu._hangar_buttons["mig21bis_field"].pressed.emit()
	menu._mode_selector.select(1)
	menu._mode_selector.item_selected.emit(1)
	menu._hangar_deploy_button.pressed.emit()
	await _step(2)
	var editor = menu._endless_menu
	_check("Endless opens setup with Deploy focused", editor.visible and editor._deploy.has_focus() and not menu._hangar_panel.visible)
	var allies: Dictionary = editor._teams.allies
	for i in 20:
		allies.add.pressed.emit()
	await _step(4)
	_check("Rosters keep growing past 12 jets and focus the new flight",
		SETUP.total(editor._draft.allies) == 21 and not allies.add.disabled and not allies.controls[0].plus.disabled and allies.controls.back().aircraft.has_focus())
	allies.controls.back().remove.pressed.emit()
	await _step(3)
	_check("Removing a flight updates the roster", SETUP.total(editor._draft.allies) == 20)
	editor.cancelled.emit()
	await _step(2)
	_check("Cancel restores hangar without saving edits", menu._hangar_deploy_button.has_focus() and not editor.visible and Settings.endless_setup.allies.size() == 1)
	menu._hangar_deploy_button.pressed.emit()
	await _step(2)
	editor._deploy.pressed.emit()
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
	menu._deploy_button.pressed.emit()
	await _step(2)
	menu._hangar_deploy_button.pressed.emit()
	await get_tree().scene_changed
	world = get_tree().current_scene
	var practice_targets := get_tree().get_nodes_in_group("targets")
	_check("Free Flight has no wingman", get_tree().get_nodes_in_group("allies").is_empty())
	_check("Free Flight deployment after dogfight brings back only solo practice", world.mode_name == "Free Flight" and world.hud.objective_status == "GATES 0/9" and practice_targets.size() == 12 and practice_targets.all(func(target): return target is StaticBody3D))
	var balloon := practice_targets[0]
	world.jet.targeting.track(balloon)
	balloon.take_damage(balloon.max_health, true)
	var replacement: Node3D = world.jet.targeting.tracked
	_check("Destroying a practice balloon selects another immediately", replacement is StaticBody3D and replacement != balloon and replacement.alive)


func _levels(wave: int) -> Array:
	return world._wave_roster(wave).map(func(slot): return slot.level)


func _wave_progression() -> void:
	player.set_physics_process(false)
	var ally: CharacterBody3D = world.allies[0]
	_check("One Pilot wingman joins the player", get_tree().get_nodes_in_group("allies") == [ally] and ally.pilot.difficulty == PILOT.Difficulty.PILOT and Global.jet == player and ally.camera_rig == null)
	var bandits := get_tree().get_nodes_in_group("targets")
	_check("Round one fields only four Novice MiGs", world.round_number == 1 and bandits.size() == 4 and Global.rings_total == 0 and bandits.all(func(bandit): return bandit.aircraft_spec.id == "mig21bis" and bandit.pilot.difficulty == PILOT.Difficulty.NOVICE))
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
		safe_ingress = safe_ingress and Vector2(bandit.position.x, bandit.position.z).length() < player.WORLD_RADIUS and bandit.position.y < player.CEILING and (-bandit.basis.z).dot(offset.normalized()) > 0.97
	_check("Edge-of-map waves arrive in bounds and face the player", safe_ingress)

	_check("Wave size increases by one after each five completions", world._wave_roster(5).size() == 4 and world._wave_roster(6).size() == 5 and _levels(11).size() == 6)
	_check("Pilot enters in round 11 and Ace enters in round 31", _levels(10).count(PILOT.Difficulty.NOVICE) == 5 and _levels(11).count(PILOT.Difficulty.PILOT) == 1 and not _levels(30).has(PILOT.Difficulty.ACE) and _levels(31).count(PILOT.Difficulty.ACE) == 1)
	var late_roster: Array = _levels(100)
	_check("Later rounds keep a mix of all three difficulties", late_roster.size() == 23 and late_roster.has(PILOT.Difficulty.NOVICE) and late_roster.has(PILOT.Difficulty.PILOT) and late_roster.has(PILOT.Difficulty.ACE))

	world.round_number = 19
	for bandit in get_tree().get_nodes_in_group("targets"):
		bandit.take_damage(bandit.max_health, true)
	await _step(220)
	var milestone_bandits := get_tree().get_nodes_in_group("targets")
	_check("Round 20 deploys a seven-ship squadron", world.round_number == 20 and milestone_bandits.size() == 7)
	_check("Next wave replaces the lost wingman once", get_tree().get_nodes_in_group("allies") == [world.allies[0]] and world.allies[0].pilot.difficulty == PILOT.Difficulty.PILOT)
	world.allies[0].health = 1
	_check("Resupply waits until round 20 is cleared", player.health == 7 and player.gun.ammo == 12 and player.launcher.ammo == 9)
	player.launcher.reloading = true
	player.launcher._reload_left = 5.0
	var position := player.position
	for bandit in milestone_bandits:
		bandit.take_damage(bandit.max_health, true)
	_check("Clearing round 20 repairs and rearms in flight", player.position == position and player.health == player.max_health and player.gun.ammo == player.gun.MAX_AMMO and player.launcher.ammo == player.launcher.max_ammo and not player.launcher.reloading)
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
			in_bounds = in_bounds and Vector2(pose.origin.x, pose.origin.z).length() < player.WORLD_RADIUS - 450.0 and pose.origin.y < player.CEILING - 300.0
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
	_balance_estimate()
	world.get_node("PauseMenu")._to_menu()
	await get_tree().scene_changed
	var menu := get_tree().current_scene
	menu._open_hangar()
	menu._mode_selector.select(1)
	menu._hangar_deploy_button.pressed.emit()
	await _step(2)
	var editor = menu._endless_menu
	var blue: Dictionary = editor._teams.allies
	var red: Dictionary = editor._teams.enemies
	_check("All registered aircraft and active pilot profiles are offered",
		blue.controls[0].aircraft.item_count == SETUP.CATALOG.get_all().size()
		and blue.controls[0].skill.item_count == PILOT.PROFILES.size()
		and red.controls[0].skill.item_count == PILOT.PROFILES.size() + 1)
	_check("Small battles show no performance note", not editor._performance.visible)
	for i in 36:
		red.controls[0].plus.pressed.emit()
	_check("Lopsided matchups warn but can still deploy", editor._balance.text.contains("SEVERELY OUTMATCHED") and not editor._deploy.disabled)
	red.controls[0].number.text_changed.emit("1200")
	_check("Typed counts apply and huge battles show a performance note", SETUP.total(editor._draft.enemies) == 1200 and editor._performance.visible)
	red.controls[0].number.text_changed.emit("4")
	_check("Warning clears with the default matchup", editor._balance.text.begins_with("BALANCED"))
	_choose(red.controls[0].skill, "ACE")
	_check("Changing skill updates the warning", editor._balance.text.contains("OUTMATCHED"))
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
	await get_tree().scene_changed
	world = get_tree().current_scene
	var bandits := get_tree().get_nodes_in_group("targets")
	var novices := bandits.filter(func(b): return b.aircraft_spec.id == "mig21bis" and b.pilot.difficulty == PILOT.Difficulty.NOVICE)
	var pilots := bandits.filter(func(b): return b.aircraft_spec.id == "f35a" and b.pilot.difficulty == PILOT.Difficulty.PILOT)
	_check("Mixed enemy models and skill levels deploy together", bandits.size() == 4 and novices.size() == 3 and pilots.size() == 1)
	var survivor: CharacterBody3D = world.allies[0]
	var lost: CharacterBody3D = world.allies[2]
	_check("Three allies occupy distinct slots with the requested pilots", world.allies.size() == 3 and survivor.position != world.allies[1].position and lost.aircraft_spec.id == "mig21bis_field" and lost.pilot.difficulty == PILOT.Difficulty.ACE)
	_check("Fixed flights keep size and skill in later rounds", _levels(100).size() == 4 and _levels(100).count(PILOT.Difficulty.NOVICE) == 3)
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
		and replacement.aircraft_spec.id == "mig21bis_field" and replacement.pilot.difficulty == PILOT.Difficulty.ACE
		and world.enemies_remaining == 4)
	Settings.endless_setup = {}
	Settings._load_settings()
	world.get_node("PauseMenu")._restart()
	await get_tree().scene_changed
	world = get_tree().current_scene
	_check("Saved custom setup survives reload and restart", world.round_number == 1 and world.allies.size() == 3 and world.allies[2].pilot.difficulty == PILOT.Difficulty.ACE and world._wave_roster(6).size() == 4)
	Settings.endless_setup = SETUP.normalize({"allies": [], "enemies": [{"count": 1, "aircraft": "f35a", "skill": "ACE"}]})
	world.get_node("PauseMenu")._restart()
	await get_tree().scene_changed
	world = get_tree().current_scene
	_check("Solo dogfight spawns one hostile and no allies", world.enemies_remaining == 1 and get_tree().get_nodes_in_group("allies").is_empty() and world.jet.targeting.tracked.aircraft_spec.id == "f35a")
	_check("Growth reinforces the selected flight", _levels(6) == [PILOT.Difficulty.ACE, PILOT.Difficulty.ACE])
	_squad_spawns()
