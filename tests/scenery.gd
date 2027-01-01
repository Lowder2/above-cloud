extends Node
## Captures the sea, the land and the sky from fixed viewpoints and reports GPU time for each.
##   godot --path . res://tests/scenery.tscn -- --out=C:/some/folder --quality=3 --size=2560x1440
## Optional: --only=name1,name2 limits the views, --hours=6.5,12,22 repeats them at those times.
## --hide=ocean,terrain,trees,clouds,shadows,probes leaves parts out, to see what each one costs.
## Settings are changed for this run only and never saved.

const FLIGHT := preload("res://scenes/flight/free_flight.tscn")

## Name, position, pitch, yaw and optionally a speed in m/s, for costs that only show in motion.
## A height below 1000 is measured from the ground or the sea.
const VIEWS := [
	["sea_low", Vector3(6200, 45, 3500), -4.0, 40.0],
	["sea_mid", Vector3(6200, 420, 3500), -12.0, 40.0],
	["sea_high", Vector3(6200, 1300, 3500), -22.0, 40.0],
	["sea_down", Vector3(6200, 900, 3500), -70.0, 40.0],
	["sea_sun", Vector3(6200, 300, 3500), -8.0, 218.0],
	["coast_low", Vector3(2900, 60, 2600), -6.0, 60.0],
	["coast_mid", Vector3(3300, 420, 3200), -14.0, 55.0],
	["coast_down", Vector3(2500, 700, 2300), -62.0, 60.0],
	["land_low", Vector3(300, 35, 1900), -4.0, 20.0],
	["land_mid", Vector3(900, 330, 3000), -14.0, 15.0],
	["land_steep", Vector3(-4300, 260, -1100), -16.0, 0.0],
	["islands", Vector3(0, 990, 5820), -10.0, 0.0],
	["islands_high", Vector3(0, 3300, 6200), -24.0, 0.0],
	["sky_up", Vector3(6200, 700, 3500), 35.0, 218.0],
	["fly_land", Vector3(700, 260, 3600), -3.0, 15.0, 300.0],
	["fly_sea", Vector3(6200, 160, 3500), -3.0, 40.0, 300.0],
]

var _out := "user://scenery_shots"
var _only := PackedStringArray()
var _hours := PackedFloat64Array()
var _hide := PackedStringArray()
var _size := Vector2i(2560, 1440)
var _world: Node3D
var _speed := 0.0


func _ready() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--out="):
			_out = argument.trim_prefix("--out=")
		elif argument.begins_with("--quality="):
			Settings.quality = clampi(int(argument.trim_prefix("--quality=")), 0, 3)
		elif argument.begins_with("--only="):
			_only = argument.trim_prefix("--only=").split(",")
		elif argument.begins_with("--hide="):
			_hide = argument.trim_prefix("--hide=").split(",")
		elif argument.begins_with("--hours="):
			_hours = argument.trim_prefix("--hours=").split_floats(",")
		elif argument.begins_with("--size="):
			var parts := argument.trim_prefix("--size=").split("x")
			_size = Vector2i(int(parts[0]), int(parts[1]))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_out))
	Settings.fullscreen = false
	Settings.free_flight_hour = -1.0
	Settings.apply_settings()
	get_window().borderless = true
	get_window().size = _size
	get_window().position = Vector2i.ZERO
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	_run.call_deferred()


func _run() -> void:
	seed(1)
	_world = FLIGHT.instantiate()
	var began := Time.get_ticks_usec()
	add_child(_world)
	print("SCENERY world built in %d ms" % ((Time.get_ticks_usec() - began) / 1000.0))
	await get_tree().physics_frame
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_world.hud.hide()
	_world.jet.set_physics_process(false)
	_world.jet.model.hide()
	get_tree().physics_frame.connect(func():
		if not is_instance_valid(_world):
			return
		_world.jet.global_position -= _world.jet.global_basis.z * _speed * get_physics_process_delta_time())
	for part in _hide:
		match part:
			"shadows": _world.sun.shadow_enabled = false
			"trees":
				for child in _world.terrain.get_children():
					child.visible = not child is MultiMeshInstance3D
			"probes":
				_world.probe.hide()
				_world.jet.get_node("ReflectionProbe").hide()
			"ocean", "terrain", "clouds": _world.get(part).hide()
			_: push_warning("Nothing called %s to hide." % part)
	if _hours.is_empty():
		await _tour("")
	for hour in _hours:
		_world.set_time(hour)
		await _tour("_%04.1f" % hour)
	_world.queue_free()
	await get_tree().process_frame
	get_tree().quit()


func _tour(suffix: String) -> void:
	for view: Array in VIEWS:
		if not _only.is_empty() and view[0] not in _only:
			continue
		var at: Vector3 = view[1]
		if at.y < 1000.0:
			at.y += maxf(_world.terrain.sample_height(at.x, at.z), 0.0)
		_speed = view[4] if view.size() > 4 else 0.0
		_world.jet.global_position = at
		_world.jet.global_rotation_degrees = Vector3(view[2], view[3], 0.0)
		for i in 60:
			await get_tree().physics_frame
		await _capture(view[0] + suffix)


func _capture(shot: String) -> void:
	var main := get_viewport().get_viewport_rid()
	var others: Array[RID] = []
	for child: Node in find_children("*", "SubViewport", true, false):
		others.append(child.get_viewport_rid())
	for viewport: RID in [main] + others:
		RenderingServer.viewport_set_measure_render_time(viewport, true)
	for i in 8:
		await RenderingServer.frame_post_draw
	var scene := 0.0
	var passes := 0.0
	var frames := 90
	var began := Time.get_ticks_usec()
	for i in frames:
		await RenderingServer.frame_post_draw
		scene += RenderingServer.viewport_get_measured_render_time_gpu(main)
		for viewport in others:
			passes += RenderingServer.viewport_get_measured_render_time_gpu(viewport)
	var frame_ms := (Time.get_ticks_usec() - began) / 1000.0 / frames
	print("SCENERY %-20s scene %.2f ms  passes %.2f ms  frame %.2f ms  draws %d  triangles %d" % [shot, scene / frames, passes / frames, frame_ms,
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)])
	get_viewport().get_texture().get_image().save_png(ProjectSettings.globalize_path(_out).path_join(shot + ".png"))
