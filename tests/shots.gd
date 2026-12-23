extends Node
## Temporary screenshot harness for the visual pass. Register as autoload
## `Shots="*res://tests/shots.gd"`, then run either scene:
##   godot --path . --quit-after 900 res://scenes/flight/free_flight.tscn
##   godot --path . --quit-after 400
## PNGs land in res://shots/ and every save is logged with "SHOT".

const OUT_DIR := "res://shots"


func _ready() -> void:
	_run.call_deferred()


func _step(frames: int) -> void:
	for i in frames:
		await get_tree().physics_frame


func _shot(shot_name: String) -> void:
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var dir := ProjectSettings.globalize_path(OUT_DIR)
	DirAccess.make_dir_recursive_absolute(dir)
	var path := dir.path_join(shot_name + ".png")
	image.save_png(path)
	var world := get_tree().current_scene
	var debug := ""
	var camera := get_viewport().get_camera_3d()
	if camera != null:
		debug = " eye=" + str(camera.global_position)
	if world != null and world.get("jet") != null:
		var rig: Node = world.jet.get_node("CameraRig")
		debug += " mode=" + str(rig.get("mode")) + " dist=%.1f" % rig.global_position.distance_to(world.jet.global_position)
	print("SHOT ", shot_name, " ", image.get_size(), debug)


func _place(jet: Node3D, pos: Vector3, pitch_deg: float, yaw_deg := 0.0, roll_deg := 0.0) -> void:
	jet.global_position = pos
	jet.global_rotation_degrees = Vector3(pitch_deg, yaw_deg, roll_deg)
	jet.speed = 240.0


func _run() -> void:
	var world: Node = null
	for i in 120:
		await get_tree().process_frame
		world = get_tree().current_scene
		if world != null and world.get("jet") != null:
			break
	if world == null:
		print("SHOT no flight scene")
		return

	var jet: Node3D = world.jet
	await _step(55)
	await _shot("chase_spawn")

	# Under the deck, nose up: raymarched slab from below plus billboards.
	_place(jet, Vector3(300, 1120, 3000), -26.0, 0.0, 6.0)
	await _step(50)
	await _shot("clouds_below")

	# Inside the layer.
	_place(jet, Vector3(-200, 1980, 1200), 2.0, 24.0, -4.0)
	await _step(50)
	await _shot("clouds_inside")

	# Above the tops looking down the route (negative pitch = nose down).
	_place(jet, Vector3(0, 3380, 1500), -17.0, 0.0, -6.0)
	await _step(50)
	await _shot("clouds_above")

	# Straight down onto the deck: top-of-cloud structure check.
	_place(jet, Vector3(600, 3650, 900), -74.0, 0.0, 0.0)
	await _step(50)
	await _shot("deck_from_above")

	# Low over an island: jet shadow, tree shadows, terrain shading.
	var ground: float = world.terrain.sample_height(-1500.0, 1500.0)
	_place(jet, Vector3(-1500, ground + 140.0, 1500), -9.0, 0.0, 0.0)
	await _step(55)
	await _shot("low_shadow")

	# Ocean specular.
	_place(jet, Vector3(0, 430, 7350), -7.0, 0.0, 0.0)
	await _step(55)
	await _shot("ocean_carrier")

	# Cockpit view: canopy glass + frame.
	jet.get_node("CameraRig").toggle_mode()
	_place(jet, Vector3(600, 820, 4200), -6.0, -12.0, 3.0)
	await _step(55)
	await _shot("cockpit")
	jet.get_node("CameraRig").toggle_mode()

	# Menu beauty shot in the same session for one uniform pipeline check.
	get_tree().paused = false
	get_tree().change_scene_to_file("res://scenes/ui/main_menu.tscn")
	await _step(95)
	await _shot("menu")
	get_tree().quit()
