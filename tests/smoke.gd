extends Node
## Integration smoke test that drives the flight scene with scripted input.
## To run: temporarily add `Smoke="*res://tests/smoke.gd"` to [autoload] in
## project.godot, then:
##   godot --path . --quit-after 1500 res://scenes/flight/free_flight.tscn
## Every line must read "SMOKE PASS" and the last line "SMOKE RESULT fail=0".

var _fail := 0


func _ready() -> void:
	_run.call_deferred()


func _step(frames: int) -> void:
	for i in frames:
		await get_tree().physics_frame


func _check(label: String, condition: bool, detail := "") -> void:
	if condition:
		print("SMOKE PASS  ", label, "  ", detail)
	else:
		_fail += 1
		print("SMOKE FAIL  ", label, "  ", detail)


func _run() -> void:
	var world: Node = null
	for i in 120:
		await get_tree().process_frame
		world = get_tree().current_scene
		if world != null and world.get("jet") != null:
			break
	if world == null or world.get("jet") == null:
		print("SMOKE FAIL  no flight scene")
		return

	await _step(20)
	var jet: Node3D = world.jet
	var gun: Node3D = jet.get_node("Gun")
	var launcher: Node3D = jet.get_node("Launcher")
	var targeting: Node = jet.get_node("Targeting")

	_check("jet scripted", jet.has_method("get_speed_kph"))
	_check("camera resolved", jet.get_node("CameraRig").jet == jet)
	_check("gun resolved", gun.jet == jet)
	_check("launcher resolved", launcher.jet == jet)
	_check("targeting resolved", targeting.jet == jet)

	# Firing consumes cannon ammunition.
	var ammo_before: int = gun.ammo
	for i in 6:
		gun._fire()
	await _step(2)
	_check("cannon fires", gun.ammo < ammo_before, "ammo %d -> %d" % [ammo_before, gun.ammo])

	# Gate pass scoring.
	var ring: Node3D = world.rings[0]
	jet.global_position = ring.global_position
	await _step(4)
	_check("gate registers", ring.is_passed and Global.rings_passed >= 1, "passed %d" % Global.rings_passed)
	_check("gate scores", Global.score >= 250, "score %d" % Global.score)

	# Lock on and fire a missile at a drone.
	var drones := get_tree().get_nodes_in_group("targets")
	_check("drones exist", drones.size() > 0, "count %d" % drones.size())
	if drones.size() > 0:
		var drone: Node3D = drones[0]
		jet.global_position = drone.global_position + Vector3(0.0, 0.0, 320.0)
		jet.speed = 240.0
		jet.look_at(drone.global_position, Vector3.UP)
		await _step(60)
		_check("target acquired", targeting.tracked == drone, str(targeting.tracked))
		launcher._launch()
		await _step(180)
		_check("missile fired", launcher.ammo < launcher.max_ammo, "ammo %d" % launcher.ammo)
		_check("drone destroyed", not is_instance_valid(drone) or drone.get("alive") == false, str(is_instance_valid(drone)))

	# Crash and automatic respawn.
	jet.global_position = Vector3(0.0, 1.0, 0.0)
	await _step(4)
	_check("crash detected", jet.dead)
	await _step(240)
	_check("auto respawn", not jet.dead, "y %.0f" % jet.global_position.y)

	await _check_gun_during_target_cam(jet, gun, targeting)
	print("SMOKE RESULT fail=", _fail)


func _check_gun_during_target_cam(jet: Node3D, gun: Node3D, targeting: Node) -> void:
	var camera: Camera3D = jet.get_node("CameraRig")
	var saved_transform := jet.global_transform
	jet.set_physics_process(false)
	targeting.set_physics_process(false)
	jet.global_transform = Transform3D(Basis.IDENTITY, Vector3(0.0, 3200.0, 0.0))

	var drone := preload("res://scripts/world/target_drone.gd").new()
	drone.max_health = 10
	drone.position = jet.global_position + Vector3(50.0, 0.0, 320.0)
	get_tree().current_scene.add_child(drone)
	drone.set_physics_process(false)
	targeting.tracked = drone

	Input.action_press("target_cam")
	await _step(30)
	var camera_to_target := camera.global_position.direction_to(drone.global_position)
	_check("target camera turns toward a rear target", (-camera.global_basis.z).dot(camera_to_target) > 0.99)
	var aim: Dictionary = gun.get_aim_ray()
	_check("cannon stays nose-aligned during target camera hold", aim.direction.is_equal_approx(-jet.global_basis.z))
	gun._fire()
	await _step(15)
	_check("cannon misses the padlocked target behind the jet", drone.health == drone.max_health)

	drone.global_position = jet.global_position + Vector3(0.0, 0.0, 2.0)
	await _step(2)
	var health_before: int = drone.health
	gun._fire()
	await _step(15)
	_check("cannon hit radius excludes a target just behind the jet", drone.health == health_before)

	drone.global_position = jet.global_position + Vector3(0.0, 0.0, -320.0)
	await _step(2)
	health_before = drone.health
	gun._fire()
	await _step(15)
	_check("cannon hits a target ahead during target camera hold", drone.health == health_before - 1)

	Input.action_release("target_cam")
	targeting.tracked = null
	drone.queue_free()
	jet.global_transform = saved_transform
	targeting.set_physics_process(true)
	jet.set_physics_process(true)
