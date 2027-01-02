extends Node
## Captures weapon and aircraft effects from fixed viewpoints. Needs a graphical renderer.
##   godot --path . res://tests/effects.tscn -- --out=C:/some/folder --quality=3 --size=2560x1440
## --only=name1,name2 limits the views. Settings are changed for this run only and never saved.

const FLIGHT := preload("res://scenes/flight/free_flight.tscn")
const WRECK := preload("res://scripts/fx/aircraft_wreck.gd")
const CATALOG := preload("res://scripts/player/aircraft_catalog.gd")
const MODEL := preload("res://scripts/player/glb_jet_model.gd")
const EXPLOSION := preload("res://scripts/fx/explosion.gd")
const VIEWS := ["launch", "trail_side", "trail_turn", "guns", "guns_side", "high_g", "high_g_side", "high_g_mig", "high_g_swept", "surfaces", "sweep", "sweep_batch", "flares", "teams", "teams_far", "teams_vapor", "teams_batch", "glint", "wreck", "blasts", "near_miss", "hit", "hud", "hud_gun", "hud_turn", "damage_smoke", "damage_chase", "own_smoke", "own_smoke_turn", "hud_arrow", "holes", "holes_chase", "holes_side", "strikes", "attacker", "attacker_gun", "attacker_strafe", "attacker_cockpit", "attacker_brake", "bomber", "bomber_guns", "bomber_drop", "bomber_box", "carpet", "heavies_batch"]

var world: Node3D
var jet: Node3D
var camera: Camera3D
var _guests: Array[Node3D] = [] # Extra aircraft, removed before the next view.
var _out := "user://effect_shots"
var _only := PackedStringArray(VIEWS)


func _ready() -> void:
	var size := Vector2i(2560, 1440)
	var preset := -1
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--out="):
			_out = argument.trim_prefix("--out=")
		elif argument.begins_with("--quality="):
			preset = int(argument.trim_prefix("--quality="))
		elif argument.begins_with("--only="):
			_only = argument.trim_prefix("--only=").split(",")
		elif argument.begins_with("--size="):
			var parts := argument.trim_prefix("--size=").split("x")
			size = Vector2i(int(parts[0]), int(parts[1]))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_out))
	Settings.battlegrounds.free_flight = {}
	Settings.selected_aircraft = "f35a"
	Settings.prepare_capture(preset)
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
		camera.fov = 70.0
		for other in world.battle.jets.duplicate():
			other.free()
		jet.targeting.tracked = null
		for guest in _guests:
			if is_instance_valid(guest):
				guest.free()
		_guests.clear()
		world.battle.set_physics_process(true)
		if jet.aircraft_spec.id != Settings.selected_aircraft:
			jet.set_physics_process(false)
			jet.camera_rig.mode = 0
			jet.apply_aircraft(Settings.selected_aircraft)
			world.hud.hide()
		jet.model.show()
		jet.model.clear_trails()
		jet.model.clear_bullet_holes()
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
			boom.blast_scale = EXPLOSION.MISSILE_HIT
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
	return _mount("mig21bis")


func _mount(id: String, at := Vector3.ZERO) -> Node3D:
	var model: Node3D = MODEL.new()
	model.configure(CATALOG.get_by_id(id))
	model.position = at
	jet.add_child(model)
	_guests.append(model)
	return model


## Condensation and tip trails must follow the wings of an F-14A at full sweep.
func _view_high_g_swept() -> void:
	var model := _mount("f14a")
	model.set_airspeed(500.0)
	jet.model.hide()
	await _fly(0.8, func() -> void:
		_pull(model)
		_aside(Vector3(-12, 13, 16), Vector3(0, 0.5, 2.0)))


## Every airframe rolling left and pulling up with the airbrake out, above the same one at rest.
func _view_surfaces() -> void:
	jet.model.hide()
	var ids := ["f14a", "f15c", "j20", "mig29a", "typhoon", "f35a", "mig21bis"]
	for i in ids.size():
		for busy in [false, true]:
			var model := _mount(ids[i], Vector3((i - (ids.size() - 1) * 0.5) * 20.0, 0.0, 0.0 if busy else 24.0))
			model.set_airspeed(150.0)
			model.set_control_surfaces(1.0 if busy else 0.0, 1.0 if busy else 0.0, 0.0, 1.0 if busy else 0.0, 0.0, 10.0)
	camera.fov = 50.0
	await _fly(0.3, _aside.bind(Vector3(0, 62, 74), Vector3(0, 0, 13)))


## An F-14A at three airspeeds from above. Wings, tail and spoilers must stay clear of each other.
func _view_sweep() -> void:
	jet.model.hide()
	for i in 3:
		var model := _mount("f14a", Vector3((i - 1) * 19.0, 0.0, 0.0))
		model.set_airspeed([150.0, 295.0, 500.0][i])
		model.set_control_surfaces(1.0, 1.0, 0.0, 0.0, 1.0, 10.0)
	camera.fov = 45.0
	await _fly(0.3, _aside.bind(Vector3(0, 40, 40)))


## Complete aircraft in front, and behind them the way large battles draw the same airspeeds.
func _view_sweep_batch() -> void:
	jet.model.hide()
	camera.fov = 50.0
	await _fly(0.3, _aside.bind(Vector3(0, 60, 26)))
	world.battle.set_physics_process(false)
	var batch: RefCounted = world.battle._flock(CATALOG.get_by_id("f14a"))
	for i in 3:
		var speed: float = [150.0, 295.0, 500.0][i]
		var spot := Vector3((i - 1) * 21.0, 0.0, 12.0)
		_mount("f14a", spot).set_airspeed(speed)
		# Drawn at its own step time, so it has not moved yet.
		var motion := -jet.global_basis.z * speed
		batch.write(batch.take(), jet.global_transform.translated_local(spot - Vector3(0, 0, 24)), Color(), Color(motion.x, motion.y, motion.z, world.battle.now))
	batch.upload(world.battle.now)
	await RenderingServer.frame_post_draw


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


## Rows of allies on the left and enemies on the right, showing how well they stand out.
func _line_up(ranges: Array, spacing: float) -> Array:
	jet.global_position.y = 1000.0
	camera.current = true
	camera.fov = 40.0
	camera.global_position = jet.global_position + Vector3(0, 0, -200)
	camera.rotation = Vector3.ZERO
	var line := []
	for i in ranges.size():
		for side in [-1.0, 1.0]:
			var turn := Basis(Vector3.UP, side * -0.7) * Basis(Vector3.BACK, side * 0.6)
			var at: Vector3 = camera.position + Vector3(side * ranges[i] * spacing, (i - 1.0) * ranges[i] * 0.09, -ranges[i])
			var other: CharacterBody3D = world._spawn_ai(2, "f35a" if side < 0.0 else "mig21bis", Transform3D(turn, at), side > 0.0)
			other.set_physics_process(false)
			other.model.set_afterburner(i % 2)
			line.append(other)
	return line


func _view_teams() -> void:
	_line_up([60.0, 160.0, 320.0], 0.17)
	await _fly(0.3)


func _view_teams_far() -> void:
	_line_up([700.0, 1400.0, 2800.0], 0.12)
	await _fly(0.3)


## The same as teams_far, drawn the way large battles draw distant jets.
func _view_teams_batch() -> void:
	for other in _line_up([700.0, 1400.0, 2800.0], 0.12):
		other.velocity = Vector3.ZERO
		world.battle._send_far(other)
		other.model.hide()
	await _fly(0.05)


## Wings tilted from a direct reflection of the sun by 0, 3 and 8 degrees, bottom to top.
func _view_glint() -> void:
	var line := _line_up([300.0, 700.0, 1400.0], 0.12)
	for i in line.size():
		var to_eye: Vector3 = line[i].global_position.direction_to(camera.global_position)
		var mirror: Vector3 = (world.sun.global_basis.z + to_eye).normalized()
		mirror = mirror.rotated(mirror.cross(Vector3.RIGHT).normalized(), deg_to_rad([0.0, 3.0, 8.0][i / 2]))
		line[i].global_basis = Basis.looking_at(mirror.cross(Vector3.RIGHT), mirror)
	await _fly(0.3)


func _view_teams_vapor() -> void:
	var line := _line_up([500.0], 0.12)
	await _fly(1.5, func() -> void:
		for other in line:
			other.global_basis *= Basis(Vector3.RIGHT, 0.5 / 60.0)
			other.global_position -= other.global_basis.z * 220.0 / 60.0
			other.model.update_trails(0.6, 1.0, 0.6, 1.0 / 60.0))


func _view_wreck() -> void:
	# The wreck takes the model it is given. The jet gets its own back afterwards.
	var own: Node3D = jet.model
	own.hide()
	jet.model = _mig()
	jet.velocity = Vector3(150, 10, -160)
	jet.speed = 0.0
	camera.current = true
	camera.global_position = jet.global_position + Vector3(60, 20, 90)
	camera.look_at(jet.global_position + Vector3(190, -10, -160))
	WRECK.new().launch(jet)
	jet.model = own
	await _fly(1.9)


## An enemy behind fires past the player for show.
func _view_near_miss() -> void:
	_chase()
	var chaser: CharacterBody3D = world._spawn_ai(2, "mig21bis", Transform3D(Basis.IDENTITY, jet.global_position + Vector3(30, 20, 500)), true)
	chaser.set_physics_process(false)
	jet.velocity = -jet.global_basis.z * jet.speed
	await _fly(1.0, func() -> void:
		chaser.global_position -= chaser.global_basis.z * jet.speed / 60.0
		if chaser.gun._timer <= 0.0:
			chaser.gun._fire_past(jet))


## The HUD in a fight of 60 jets, near and distant ones, with one of them locked.
func _view_hud() -> void:
	await _hud_scene(1400.0)


## The same within cannon range, while firing.
func _view_hud_gun() -> void:
	await _hud_scene(620.0)
	jet.fire_gun = true
	for frame in 20:
		if jet.gun._timer <= 0.0:
			jet.gun._fire()
		await get_tree().physics_frame


## The nose symbol while the camera lags behind a hard turn.
func _view_hud_turn() -> void:
	await _hud_scene(1400.0)
	for frame in 40:
		jet.global_basis = jet.global_basis * Basis(Vector3.BACK, 0.02) * Basis(Vector3.RIGHT, 0.009)
		await get_tree().physics_frame


func _hud_scene(distance: float) -> void:
	_chase()
	world.hud.show()
	world.hud.help_time = 0.0
	var layout := RandomNumberGenerator.new()
	layout.seed = 7
	for i in 60:
		var at := Vector3(layout.randf_range(-0.7, 0.7), layout.randf_range(-0.35, 0.4), -1.0) * layout.randf_range(1200.0, 5200.0)
		if i == 0:
			at = Vector3(0.03, 0.06, -1.0) * distance
		var other: CharacterBody3D = world._spawn_ai(2, ["typhoon", "mig21bis"][i % 2], jet.global_transform * Transform3D(Basis(Vector3.UP, 0.4), at), i % 6 != 5)
		other.set_physics_process(false)
		if i == 0:
			other.take_damage(3.0)
			jet.targeting.track(other)
		elif i > 12:
			other.velocity = Vector3.ZERO
			world.battle._swap(other)
	world.battle.set_physics_process(true)
	for frame in 70:
		await get_tree().physics_frame


## Chasing a badly damaged jet, which must stay visible through its smoke.
func _view_damage_chase() -> void:
	_chase()
	world.hud.show()
	world.hud.help_time = 0.0
	var prey: CharacterBody3D = world._spawn_ai(2, "mig21bis", jet.global_transform.translated(Vector3(6, 8, -330)), true)
	prey.set_physics_process(false)
	prey.take_damage(3.0)
	jet.targeting.track(prey)
	await _fly(3.0, func() -> void:
		prey.global_position -= prey.global_basis.z * jet.speed / 60.0
		prey.velocity = -prey.global_basis.z * jet.speed
		prey._update_smoke())


## Bullet holes from rounds fired at the player from behind, close up.
func _view_holes() -> void:
	_riddle(10)
	_aside(Vector3(4.5, 3.6, 6.5), Vector3(0.0, 0.0, 1.0))
	camera.fov = 45.0
	await _fly(1.0, _aside.bind(Vector3(4.5, 3.6, 6.5), Vector3(0.0, 0.0, 1.0)))


## As the player sees them in flight.
func _view_holes_chase() -> void:
	_riddle(10)
	_chase()
	await _fly(1.0)


## On an AI jet, from the side.
func _view_holes_side() -> void:
	jet.model.hide()
	var other: CharacterBody3D = world._spawn_ai(1, "f15c", jet.global_transform, true)
	other.set_physics_process(false)
	for i in 8:
		other.show_hit(Vector3(0.0, 0.0, -2.0), Vector3(-1.0, 0.15, 0.1).normalized())
	_aside(Vector3(16.0, 5.0, 3.0))
	camera.fov = 45.0
	for i in 60:
		await get_tree().physics_frame


## The moment rounds from a pursuer arrive, seen from behind.
func _view_strikes() -> void:
	var other: CharacterBody3D = world._spawn_ai(2, "mig21bis", jet.global_transform.translated_local(Vector3(0, 0, 300)), true)
	other.set_physics_process(false)
	other.targeting.track(jet)
	jet.invulnerable = 0.0
	jet.velocity = -jet.global_basis.z * jet.speed
	_chase()
	await _fly(0.9, func() -> void:
		other.global_position -= other.global_basis.z * jet.speed / 60.0
		if other.gun._timer <= 0.0:
			other.gun._fire())


func _riddle(count: int) -> void:
	jet.model.clear_bullet_holes()
	for i in count:
		jet.show_hit(Vector3(0.0, 0.0, 6.0), Vector3.FORWARD)


## The arrow to a target behind, and missiles of every side on the radar.
func _view_hud_arrow() -> void:
	_chase()
	world.hud.show()
	world.hud.help_time = 0.0
	var spots := [Vector3(900, 500, 1500), Vector3(-300, 40, 1900), Vector3(-900, 100, -1200), Vector3(700, 0, -2600)]
	var others: Array[CharacterBody3D] = []
	for i in 4:
		var at: Vector3 = jet.global_position + spots[i]
		others.append(world._spawn_ai(2, "mig21bis", Transform3D(Basis.looking_at(jet.global_position - at), at), i != 2))
		others[i].set_physics_process(false)
	world.battle.set_physics_process(false)
	jet.targeting.track(others[0])
	for pair in [[others[1], jet], [others[2], others[3]], [jet, others[3]]]:
		pair[0].targeting._locked = true
		pair[0].targeting.track(pair[1])
		pair[0].launcher._launch()
	jet.targeting.track(others[0])
	world.hud.waypoint = jet.global_position + Vector3(-1500, 0, -2500)
	world.hud.waypoint_title = "WAYPOINT"
	await _fly(0.8)
	world.hud.waypoint = null


## The player's own smoke, which must leave the view ahead clear.
func _view_own_smoke() -> void:
	await _burn(Vector3.ZERO)


func _view_own_smoke_turn() -> void:
	await _burn(Vector3(0.55, 0.0, 0.2))


func _burn(rates: Vector3) -> void:
	_chase()
	world.hud.show()
	world.hud.help_time = 0.0
	jet.health = jet.max_health * 0.4
	await _fly(2.0, func() -> void:
		jet.global_basis = (jet.global_basis * Basis(Vector3.RIGHT, rates.x / 60.0) * Basis(Vector3.BACK, rates.z / 60.0)).orthonormalized()
		jet._update_smoke())


## Jets at 100%, 67%, 50% and 17% of their hull, near in front and a distant one of each behind.
func _view_damage_smoke() -> void:
	var line: Array[CharacterBody3D] = []
	for far in 2:
		for i in 4:
			var at := Vector3((i - 1.5) * (42.0 if far == 0 else 190.0), 0.0 if far == 0 else 60.0, 0.0 if far == 0 else -900.0)
			var other: CharacterBody3D = world._spawn_ai(2, ["f15c", "mig21bis"][i % 2], jet.global_transform.translated(at), true)
			other.set_physics_process(false)
			other.health = [6.0, 4.0, 3.0, 1.0][i]
			if far:
				world.battle._swap(other)
			line.append(other)
	world.battle.set_physics_process(false)
	jet.model.hide()
	await _fly(2.5, func() -> void:
		for other in line:
			other.global_position -= other.global_basis.z * jet.speed / 60.0
			other._update_smoke()
		_aside(Vector3(35, 22, 95), Vector3(0, 6, 0)))
	world.battle.now = 0.0


## A missile hit, a shot-down jet and a distant one in a large battle, each beside an aircraft for scale.
func _view_blasts() -> void:
	jet.model.hide()
	camera.current = true
	camera.fov = 55.0
	camera.global_position = jet.global_position + Vector3(0, 30, 520)
	camera.look_at(jet.global_position)
	var sizes := [EXPLOSION.MISSILE_HIT, EXPLOSION.PLANE]
	for i in 3:
		_mount("f35a", Vector3((i - 1) * 260.0, 0, 60))
		var at: Vector3 = jet.to_global(Vector3((i - 1) * 260.0, 0, 0))
		if i == 2:
			world.battle.draw_blast(at, EXPLOSION.PLANE)
			continue
		var boom := EXPLOSION.new()
		boom.missile_hit = i == 0
		boom.wreck_blast = i == 1
		boom.blast_scale = sizes[i]
		boom.position = at
		add_child(boom)
	jet.speed = 0.0
	await _fly(0.45)


# --- Ground attackers and bombers ---

func _attacker(at: Vector3, aim: Vector3, speed := 150.0) -> void:
	jet.apply_aircraft("a10c")
	jet.global_transform = Transform3D(Basis.looking_at(aim - at), at)
	jet.speed = speed
	jet.camera_rig.snap_to_jet()


func _view_attacker() -> void:
	_attacker(Vector3(0, 900, 5200), Vector3(0, 900, 0))
	await _fly(0.3, func() -> void:
		jet.model.spin_engines(0.7, 1.0 / 60.0)
		_aside(Vector3(-11, 4, -14), Vector3(0, 0, -1)))


func _view_attacker_gun() -> void:
	_attacker(Vector3(0, 900, 5200), Vector3(0, 900, 0))
	await _fly(0.6, func() -> void:
		_shoot()
		_aside(Vector3(-13, 2, -19), Vector3(0, 0, -7)))


## The player's own flight, with the HUD, firing at a row of tanks.
func _strafe() -> void:
	for i in 5:
		_guests.append(world._spawn_surface("tank", Vector3(100 + i * 6, 0, 1550 - i * 28), 0.0, true))
	var ground: Vector3 = _guests[1].global_position
	_attacker(ground + Vector3(0, 260, 900), ground)
	world.hud.show()
	world.hud.help_time = 0.0
	for frame in 50: # The clouds settle after the jump here.
		await get_tree().process_frame
	jet.targeting.track(_guests[1])
	jet.set_physics_process(true)
	Input.action_press("fire_gun")
	for i in 75:
		await get_tree().physics_frame
	Input.action_release("fire_gun")


func _view_attacker_strafe() -> void:
	_chase()
	await _strafe()


func _view_attacker_cockpit() -> void:
	_chase()
	jet.camera_rig.mode = 1
	await _strafe()


func _view_attacker_brake() -> void:
	_attacker(Vector3(0, 900, 5200), Vector3(0, 900, 0), 110.0)
	await _fly(0.5, func() -> void:
		jet.model.set_control_surfaces(0.5, 0.6, 0.0, 1.0, 1.0, 1.0 / 20.0)
		_aside(Vector3(9, 7, 16), Vector3(0, 0, 1)))


func _bomber(at: Vector3, hostile := true) -> CharacterBody3D:
	jet.model.hide()
	var bomber: CharacterBody3D = world._spawn_ai(2, "b29", Transform3D(Basis.IDENTITY, at), hostile)
	_guests.append(bomber)
	return bomber


func _ride(bomber: Node3D, offset: Vector3, look: Vector3) -> void:
	camera.current = true
	camera.global_position = bomber.global_position + offset
	camera.look_at(bomber.global_position + look)


func _view_bomber() -> void:
	var bomber := _bomber(Vector3(0, 1500, 4000))
	await _fly(1.0, func() -> void: _ride(bomber, Vector3(-24, 9, -30), Vector3(0, 0, 0)))


## All turrets that can see a jet fire at it.
func _view_bomber_guns() -> void:
	var bomber := _bomber(Vector3(0, 1500, 4000))
	var prey: CharacterBody3D = world._spawn_ai(2, "f35a", Transform3D(Basis.IDENTITY, Vector3(160, 1560, 4260)), false)
	prey.set_physics_process(false)
	prey.invulnerable = 0.0
	prey.health = 100000.0
	_guests.append(prey)
	await _fly(3.0, func() -> void:
		prey.global_position = bomber.global_position + Vector3(160, 50, 260)
		prey.velocity = bomber.velocity
		_ride(bomber, Vector3(-16, 13, -20), Vector3(12, 2, 20)))


func _view_bomber_drop() -> void:
	_guests.append(world._spawn_surface("depot", Vector3(100, 0, 1550), 0.0, true))
	var bomber := _bomber(Vector3(100, 1500, 5200), false)
	for i in 60 * 30:
		await get_tree().physics_frame
		if get_tree().get_nodes_in_group("bombs").size() > 9:
			break
	_ride(bomber, Vector3(-34, 6, -14), Vector3(0, -14, 12))
	await get_tree().physics_frame


## Four bombers over the same site, from behind.
func _box(depot: Node3D, height: float) -> Array:
	jet.model.hide()
	var box := []
	for pose: Transform3D in world._wing_poses(Vector2(depot.position.x, depot.position.z + 4800), 4, depot.position + Vector3.UP * height, height):
		box.append(world._spawn_ai(2, "b29", pose, false))
	_guests.append_array(box)
	return box


func _view_bomber_box() -> void:
	var depot: Node3D = world._spawn_surface("depot", Vector3(100, 0, 1550), 0.0, true)
	_guests.append(depot)
	var box := _box(depot, 800.0)
	for i in 60 * 60:
		await get_tree().physics_frame
		if get_tree().get_nodes_in_group("bombs").size() > 30:
			break
	for i in 40: # The clouds settle while the camera rides along.
		await get_tree().physics_frame
		_ride(box[0], Vector3(-70, 45, 190), Vector3(20, -20, 0))


func _view_carpet() -> void:
	var depot: Node3D = world._spawn_surface("depot", Vector3(100, 0, 1550), 0.0, true)
	_guests.append(depot)
	_box(depot, 1000.0)
	camera.current = true
	camera.global_position = depot.global_position + Vector3(430, 130, 300)
	camera.look_at(depot.global_position + Vector3(0, 40, 0))
	for i in 60 * 60:
		await get_tree().physics_frame
		if depot.dead:
			break
	await _fly(1.6)


## Near and far versions of the same aircraft, side by side.
func _view_heavies_batch() -> void:
	jet.model.hide()
	jet.global_position.y = 1000.0
	camera.current = true
	camera.fov = 20.0
	camera.global_position = jet.global_position
	camera.rotation = Vector3.ZERO
	for i in 4:
		var turn := Basis(Vector3.UP, -0.8) * Basis(Vector3.BACK, 0.5)
		var at: Vector3 = jet.global_position + Vector3((i % 2 - 0.5) * 75.0, (0.5 - i / 2) * 50.0, -260.0)
		var other: CharacterBody3D = world._spawn_ai(2, "a10c" if i < 2 else "b29", Transform3D(turn, at), true)
		other.set_physics_process(false)
		if i % 2:
			other.velocity = Vector3.ZERO
			world.battle._send_far(other)
			other.model.hide()
	await _fly(0.05)
