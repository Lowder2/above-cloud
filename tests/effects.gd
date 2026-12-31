extends Node
## Captures weapon and aircraft effects from fixed viewpoints. Needs a graphical renderer.
##   godot --path . res://tests/effects.tscn -- --out=C:/some/folder --quality=3 --size=2560x1440
## --only=name1,name2 limits the views. Settings are changed for this run only and never saved.

const FLIGHT := preload("res://scenes/flight/free_flight.tscn")
const WRECK := preload("res://scripts/fx/aircraft_wreck.gd")
const CATALOG := preload("res://scripts/player/aircraft_catalog.gd")
const MODEL := preload("res://scripts/player/glb_jet_model.gd")
const VIEWS := ["launch", "trail_side", "trail_turn", "guns", "guns_side", "high_g", "high_g_side", "high_g_mig", "flares", "wreck", "hit"]

var world: Node3D
var jet: Node3D
var camera: Camera3D
var _out := "user://effect_shots"
var _only := PackedStringArray(VIEWS)


func _ready() -> void:
	var size := Vector2i(2560, 1440)
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--out="):
			_out = argument.trim_prefix("--out=")
		elif argument.begins_with("--quality="):
			Settings.quality = clampi(int(argument.trim_prefix("--quality=")), 0, 3)
		elif argument.begins_with("--only="):
			_only = argument.trim_prefix("--only=").split(",")
		elif argument.begins_with("--size="):
			var parts := argument.trim_prefix("--size=").split("x")
			size = Vector2i(int(parts[0]), int(parts[1]))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_out))
	Settings.fullscreen = false
	Settings.selected_aircraft = "f35a"
	Settings.apply_settings()
	get_window().borderless = true
	get_window().size = size
	get_window().position = Vector2i.ZERO
	_run.call_deferred()


func _run() -> void:
	world = FLIGHT.instantiate()
	add_child(world)
	await get_tree().physics_frame
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	world.hud.hide()
	jet = world.jet
	jet.set_physics_process(false)
	camera = Camera3D.new()
	camera.far = 24000.0
	camera.fov = 70.0
	add_child(camera)
	for view in _only:
		jet.global_transform = Transform3D(Basis.IDENTITY, Vector3(0, 900, 5200))
		jet.speed = 250.0
		jet.model.clear_trails()
		jet.model.set_afterburner(0.0)
		await call("_view_" + view)
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(ProjectSettings.globalize_path(_out).path_join(view + ".png"))
		print("EFFECTS ", view)
	get_tree().quit()


func _fly(seconds: float, each := Callable()) -> void:
	for i in int(seconds * 60.0):
		await get_tree().physics_frame
		jet.global_position -= jet.global_basis.z * jet.speed / 60.0
		if each.is_valid():
			each.call()


func _chase() -> void:
	jet.get_node("CameraRig").current = true


func _aside(offset: Vector3, look := Vector3.ZERO) -> void:
	camera.current = true
	camera.global_position = jet.global_transform * offset
	camera.look_at(jet.global_transform * look, jet.global_basis.y)


## Hits on the player must never leave or flash a white screen.
func _view_hit() -> void:
	_chase()
	world.hud.show()
	jet.set_physics_process(true)
	jet.invulnerable = 0.0
	var usual := await _white_share()
	var worst := 0.0
	for missile in [false, true]:
		jet.take_damage(3 if missile else 0.75, missile)
		if missile:
			# From behind, a warhead goes off right beside the chase camera.
			var boom := preload("res://scripts/fx/explosion.gd").new()
			boom.missile_hit = true
			boom.blast_scale = 2.0
			boom.position = jet.global_position + jet.global_basis.z * 13.0
			add_child(boom)
		for frame in 110:
			worst = maxf(worst, await _white_share())
	print("%s Hits never white out the view: %d%% white at worst, %d%% before" % ["PASS" if worst < usual + 0.25 else "FAIL", worst * 100.0, usual * 100.0])
	world.hud.hide()
	jet.set_physics_process(false)


func _white_share() -> float:
	await RenderingServer.frame_post_draw
	var frame := get_viewport().get_texture().get_image()
	frame.resize(64, 36, Image.INTERPOLATE_BILINEAR)
	var white := 0
	for i in 64 * 36:
		var color := frame.get_pixel(i % 64, i / 64)
		white += int(minf(color.r, minf(color.g, color.b)) > 0.93)
	return white / (64.0 * 36.0)


func _view_launch() -> void:
	_chase()
	await _fly(0.7)
	jet.launcher._launch()
	await _fly(1.1)


func _view_trail_side() -> void:
	camera.current = true
	camera.global_position = jet.global_position + Vector3(230, 40, -420)
	camera.look_at(jet.global_position + Vector3(0, 0, -560))
	jet.launcher._launch()
	jet.speed = 0.0
	await _fly(1.3)


func _view_trail_turn() -> void:
	# A hard climbing turn, seen after the missile has gone.
	var lure := Node3D.new()
	add_child(lure)
	lure.global_position = jet.global_position + Vector3(900, 700, -900)
	jet.launcher._launch()
	var missile: Node3D = get_tree().get_nodes_in_group("missiles").back()
	missile.target = lure
	camera.current = true
	camera.global_position = jet.global_position + Vector3(-60, -60, 160)
	camera.look_at(jet.global_position + Vector3(330, 230, -500))
	jet.speed = 0.0
	await _fly(2.2)


func _shoot() -> void:
	if jet.gun._timer <= 0.0:
		jet.gun._fire()


func _view_guns() -> void:
	_chase()
	await _fly(1.0, _shoot)


func _view_guns_side() -> void:
	await _fly(0.8, func() -> void:
		_shoot()
		_aside(Vector3(70, 14, -30), Vector3(0, 0, -95)))


func _pull(model: Node3D) -> void:
	jet.global_basis *= Basis(Vector3.RIGHT, 0.95 / 60.0)
	model.set_control_surfaces(1.0, 0.0, 0.0, 0.0, 0.0, 1.0 / 60.0)
	model.update_trails(1.0, 1.0, 0.6, 1.0 / 60.0)


func _view_high_g() -> void:
	jet.rotate_z(-1.1)
	_chase()
	await _fly(1.0, _pull.bind(jet.model))


func _view_high_g_side() -> void:
	jet.rotate_z(-1.1)
	await _fly(0.8, func() -> void:
		_pull(jet.model)
		_aside(Vector3(15, 9, 5), Vector3(0, 0.5, 2.0)))


func _mig() -> Node3D:
	var model: Node3D = MODEL.new()
	model.configure(CATALOG.get_by_id("mig21bis"))
	jet.add_child(model)
	return model


func _view_high_g_mig() -> void:
	var model := _mig()
	jet.model.hide()
	await _fly(0.8, func() -> void:
		_pull(model)
		_aside(Vector3(-9, 8, 13), Vector3(0, 0.5, 1.0)))


func _view_flares() -> void:
	jet.velocity = -jet.global_basis.z * jet.speed
	jet._release_flares()
	await _fly(0.7, _aside.bind(Vector3(18, 22, 130), Vector3(0, -4, 40)))


func _view_wreck() -> void:
	# The wreck takes the jet's model, so run this view last.
	jet.model.hide()
	jet.model = _mig()
	jet.velocity = Vector3(150, 10, -160)
	jet.speed = 0.0
	camera.current = true
	camera.global_position = jet.global_position + Vector3(60, 20, 90)
	camera.look_at(jet.global_position + Vector3(190, -10, -160))
	WRECK.new().launch(jet)
	await _fly(1.9)
