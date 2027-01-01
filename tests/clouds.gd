extends Node
## Captures the cloud layer from fixed viewpoints and reports GPU time for each.
## Also checks that jets feel the same clouds the shader draws.
##   godot --path . res://tests/clouds.tscn -- --out=C:/some/folder --quality=3 --size=2560x1440
## Optional: --only=name1,name2 limits the views. "menu" is the main menu.
## Settings are changed for this run only and never saved.

const FLIGHT := preload("res://scenes/flight/free_flight.tscn")

## Name, position, pitch, yaw, roll, speed in m/s.
const VIEWS := [
	["spawn", Vector3(0, 640, 5820), 0.0, 0.0, 0.0, 0.0],
	["below", Vector3(300, 1000, 3000), 20.0, 0.0, 6.0, 0.0],
	["level_with_bases", Vector3(300, 1300, 3000), 3.0, 60.0, 0.0, 0.0],
	["inside", Vector3(-200, 1980, 1200), 2.0, 24.0, -4.0, 0.0],
	["above", Vector3(0, 3380, 1500), -17.0, 0.0, -6.0, 0.0],
	["above_level", Vector3(0, 3000, 1500), 0.0, 130.0, 0.0, 0.0],
	["into_sun", Vector3(0, 2400, 1500), 24.0, 218.0, 0.0, 0.0],
	["rays_low", Vector3(300, 700, 3000), 14.0, 218.0, 0.0, 0.0],
	["rays_side", Vector3(-1500, 500, 5200), 8.0, 128.0, 0.0, 0.0],
	["rays_moving", Vector3(-2500, 900, 1000), 16.0, 200.0, 0.0, 300.0],
	["down", Vector3(600, 3650, 900), -74.0, 0.0, 0.0, 0.0],
	["shadows", Vector3(-1500, 900, 5200), -14.0, 0.0, 0.0, 0.0],
	["moving", Vector3(300, 1900, 3000), 2.0, 24.0, 0.0, 300.0],
	["cockpit", Vector3(300, 1900, 3000), 2.0, 24.0, 0.0, 0.0],
]

var _out := "user://cloud_shots"
var _only := PackedStringArray()
var _size := Vector2i(2560, 1440)


func _ready() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--out="):
			_out = argument.trim_prefix("--out=")
		elif argument.begins_with("--quality="):
			Settings.quality = clampi(int(argument.trim_prefix("--quality=")), 0, 3)
		elif argument.begins_with("--only="):
			_only = argument.trim_prefix("--only=").split(",")
		elif argument.begins_with("--size="):
			var parts := argument.trim_prefix("--size=").split("x")
			_size = Vector2i(int(parts[0]), int(parts[1]))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_out))
	Settings.fullscreen = false
	Settings.battlegrounds.free_flight = {}
	Settings.apply_settings()
	get_window().borderless = true
	get_window().size = _size
	get_window().position = Vector2i.ZERO
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	_run.call_deferred()


func _run() -> void:
	var world: Node3D = FLIGHT.instantiate()
	add_child(world)
	await get_tree().physics_frame
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	world.hud.hide()
	var jet: Node3D = world.jet
	jet.set_physics_process(false)
	jet.afterburner_level = 1.0
	jet.model.set_afterburner(1.0)
	for cover: String in world.BATTLEGROUND.CLOUDS:
		world.set_clouds(cover)
		await _check_density(world.clouds, cover)
	world.set_clouds("scattered")
	for view: Array in VIEWS:
		if not _only.is_empty() and view[0] not in _only:
			continue
		jet.global_position = view[1]
		jet.global_rotation_degrees = Vector3(view[2], view[3], view[4])
		if view[0] == "cockpit":
			jet.get_node("CameraRig").toggle_mode()
		await _settle(jet, view[5])
		await _capture(view[0])
	world.queue_free()
	if _only.is_empty() or "menu" in _only:
		var menu: Node = load("res://scenes/ui/main_menu.tscn").instantiate()
		add_child(menu)
		for i in 100:
			await get_tree().process_frame
		await _capture("menu")
		menu.queue_free()
	await get_tree().process_frame
	get_tree().quit()


func _check_density(clouds: Node3D, cover: String) -> void:
	const SIZE := 64
	const ORIGIN := Vector3(-7000.0, 1300.0, -2500.0)
	const EXTENT := Vector2(14000.0, 1850.0)
	clouds.set_physics_process(false) # Hold the drift still while reading back.
	var viewport := SubViewport.new()
	viewport.size = Vector2i.ONE * SIZE
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var rect := ColorRect.new()
	rect.size = Vector2.ONE * SIZE
	var material := ShaderMaterial.new()
	material.shader = preload("res://tests/cloud_probe.gdshader")
	material.set_shader_parameter("origin", ORIGIN)
	material.set_shader_parameter("extent", EXTENT)
	rect.material = material
	viewport.add_child(rect)
	add_child(viewport)
	for i in 3:
		await RenderingServer.frame_post_draw
	var image := viewport.get_texture().get_image()
	var worst := 0.0
	var filled := 0
	for y in SIZE:
		for x in SIZE:
			var u := (x + 0.5) / SIZE
			var v := (y + 0.5) / SIZE
			var felt: float = clouds.density_at(ORIGIN + Vector3(u * EXTENT.x, v * EXTENT.y, u * EXTENT.x * 0.37))
			worst = maxf(worst, absf(felt - image.get_pixel(x, y).r))
			filled += int(felt > 0.1)
	viewport.queue_free()
	clouds.set_physics_process(true)
	var passed := worst < 0.06 and (filled == 0 if cover == "clear" else filled > 60)
	print("CLOUDS %s %s: density matches shader, worst difference %.3f, %d of %d points in cloud" % ["PASS" if passed else "FAIL", cover, worst, filled, SIZE * SIZE])


func _settle(jet: Node3D, speed: float) -> void:
	for i in 45:
		await get_tree().physics_frame
		jet.global_position -= jet.global_basis.z * speed * get_physics_process_delta_time()


func _capture(shot: String) -> void:
	var viewports: Array[RID] = [get_viewport().get_viewport_rid()]
	for child: Node in find_children("*", "SubViewport", true, false):
		viewports.append(child.get_viewport_rid())
	for viewport in viewports:
		RenderingServer.viewport_set_measure_render_time(viewport, true)
	var gpu := 0.0
	var frames := 40
	for i in 8:
		await RenderingServer.frame_post_draw
	var began := Time.get_ticks_usec()
	for i in frames:
		await RenderingServer.frame_post_draw
		for viewport in viewports:
			gpu += RenderingServer.viewport_get_measured_render_time_gpu(viewport)
	var frame_ms := (Time.get_ticks_usec() - began) / 1000.0 / frames
	print("CLOUDS %-18s gpu %.2f ms  frame %.2f ms" % [shot, gpu / frames, frame_ms])
	get_viewport().get_texture().get_image().save_png(ProjectSettings.globalize_path(_out).path_join(shot + ".png"))
