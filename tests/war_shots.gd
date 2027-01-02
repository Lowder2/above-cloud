extends Node
## Takes pictures of Endless Warfare after some minutes of it. It needs a graphical renderer:
##
##   godot --path . --fixed-fps 30 res://tests/war_shots.tscn -- --map=farmland --war-seed=7 --after=150 --out=C:/some/folder
##
## "--airport" shows the airport at the headquarters, and the landing of the player step by step.
## "--flak" takes only pictures of flak, "--guns" only pictures of artillery in action, and "--march" stops after a group on the march.
## "--menu" takes the two pages of the menu instead, and "--measure" reports how long frames take
## over the fighting. Run that alone and without --fixed-fps.

const WORLD := preload("res://scenes/flight/endless_warfare.tscn")

var world: Node3D
var _after := 120.0
var _out := "user://"
var _camera := Camera3D.new()


func _ready() -> void:
	Settings.config_path = "user://test_settings.cfg"
	Settings.prepare_capture(2)
	get_window().size = Vector2i(1920, 1080)
	Settings.warfare_setup = {}
	for argument in OS.get_cmdline_user_args():
		for key: String in ["size", "enemy", "air"]:
			if argument.begins_with("--%s=" % key):
				Settings.warfare_setup[key] = argument.get_slice("=", 1)
		if argument.begins_with("--after="):
			_after = argument.get_slice("=", 1).to_float()
		if argument.begins_with("--out="):
			_out = argument.get_slice("=", 1)
	if "--menu" in OS.get_cmdline_user_args():
		_take_menu.call_deferred()
		return
	world = WORLD.instantiate()
	add_child(world)
	get_tree().current_scene = self
	world.daylight.clock_speed = 0.0 # Pictures show the hour that was asked for.
	_camera.far = 60000.0
	_camera.fov = 50.0
	world.add_child(_camera)
	_run.call_deferred()


var battle: Node3D:
	get: return world.battle if world else null


func _run() -> void:
	var time := 0.0
	while time < _after:
		await get_tree().physics_frame
		time += 1.0 / 60.0
		world.jet.invulnerable = INF
		if not world.jet.dead and time > 2.0: # Stay at a safe height.
			world.jet.global_position = Vector3(0.0, 3000.0, 0.0)
	if "--measure" in OS.get_cmdline_user_args():
		await _measure()
		return
	if "--airport" in OS.get_cmdline_user_args():
		await _take_airport()
		return
	if "--flak" in OS.get_cmdline_user_args():
		for shot in 2:
			for i in 1800:
				await get_tree().physics_frame
				if world.front._flak.size() > 8:
					break
			if world.front._flak.is_empty():
				break
			var mark: Vector3 = world.front._flak[-1].prey.current_position()
			# The war only shows what is near the player.
			world.jet.global_position = mark + Vector3(1500.0, 0.0, 1500.0)
			await _shoot("flak_%d" % shot, mark + (Vector3(700, -150, 700) if shot == 0 else Vector3(2800, -500, 2800)), mark, 2.5)
		get_tree().quit()
		return
	if "--guns" in OS.get_cmdline_user_args():
		for kind: String in ["howitzer", "destroyer"]:
			for i in 1800:
				await get_tree().physics_frame
				var shots: Array = world.front._flying.filter(func(shell): return shell.blast >= 0.8 and shell.until - world.battle.now > 2.0)
				var guns: Array = world.front.units.filter(func(unit): return unit.kind == kind and unit._reload > unit.arms.pause - 2.5 and is_instance_valid(unit.prey))
				if shots and guns:
					var aim: Vector3 = guns[0].prey.global_position
					var mid: Vector3 = (guns[0].global_position + aim) * 0.5
					var across: Vector3 = (aim - mid).cross(Vector3.UP).normalized()
					await _shoot("guns_" + kind, mid + across * mid.distance_to(aim) * 1.9 + Vector3.UP * 700.0, mid + Vector3.UP * 300.0, 1.5)
					break
		var hq: Vector3 = world.front.headquarters(false).position
		await _shoot("impact", hq + Vector3(700, 190, 0), hq + Vector3.UP * 60.0, 0.1)
		for i in 3:
			var spot := hq + Vector3(0, 0, (i - 1) * 190.0)
			spot.y = world.terrain.surface_height(spot.x, spot.z)
			world.front._explode(spot, 0.9, true)
		world.hud.visible = false
		for seconds: float in [0.3, 1.2, 4.0, 6.0]:
			for i in ceili(seconds * 60.0):
				await get_tree().physics_frame
			await _save("impact_%d" % roundi(seconds * 10.0))
		get_tree().quit()
		return
	# The home base, then every kind of thing close up.
	var home = world.front.headquarters(false)
	await _shoot("base", home.position + Vector3(330, 190, -420), home.position)
	var fights: Array = world.front.groups.filter(func(group): return group.state == 2 and not group.contacts.is_empty())
	fights.sort_custom(func(a, b): return a.strength > b.strength)
	for i in mini(3, fights.size()):
		var group = fights[i]
		var toward: Vector3 = (group.contacts[0].center - group.center).normalized()
		var side := toward.cross(Vector3.UP)
		await _shoot("fight%d_near" % i, group.center - toward * 130.0 + side * 60.0 + Vector3.UP * 55.0, group.center + toward * 120.0, 0.6)
		await _shoot("fight%d" % i, group.center - toward * 700.0 + side * 250.0 + Vector3.UP * 420.0, group.center + toward * 500.0, 0.6)
	var columns: Array = world.front.groups.filter(func(group): return group.state == 1 and not group.naval and group.units.size() > 4 and not group.units.any(func(unit): return unit.afloat))
	if columns:
		var column = columns[-1]
		await _shoot("march", column.center + Vector3(-260, 150, 260), column.center, 6.0)
		await _shoot("march_far", column.center + Vector3(-1500, 900, 1500), column.center, 3.0)
	if "--march" in OS.get_cmdline_user_args():
		get_tree().quit()
		return
	var ships: Array = world.front.groups.filter(func(group): return group.naval and not group.fixed)
	if ships:
		await _shoot("fleet", ships[0].center + Vector3(260, 70, 260), ships[0].center)
	var afloat: Array = world.front.units.filter(func(unit): return unit.look == "landing_craft")
	if afloat:
		await _shoot("landing", afloat[0].global_position + Vector3(70, 30, 70), afloat[0].global_position)
	# As the player sees it.
	world.jet.get_node("CameraRig").make_current()
	_camera.queue_free()
	var focus: Vector3 = fights[0].center if fights else home.position
	var from := focus + Vector3(2600.0, 900.0, 1500.0)
	await _fly(from, focus)
	await _save("hud")
	world.hud.area_map._open()
	await _fly(from, focus)
	await _save("map")
	get_tree().quit()


## Fly along the front at 900 m for 20 seconds and time every frame.
func _measure() -> void:
	var fights: Array = world.front.groups.filter(func(group): return group.state == 2)
	var focus: Vector3 = fights[0].center if fights else world.front.sectors[0].position
	await _fly(focus + Vector3(2500.0, 900.0, 0.0), focus + Vector3(0.0, 500.0, 0.0))
	var times := PackedFloat32Array()
	var physics := 0.0
	var calls := 0.0
	var last := Time.get_ticks_usec()
	var start := last
	var ticks := Engine.get_physics_frames()
	while last - start < 20_000_000:
		await get_tree().process_frame
		world.jet.invulnerable = INF
		world.jet.global_position.y = maxf(world.jet.global_position.y, 700.0)
		var now := Time.get_ticks_usec()
		times.append((now - last) / 1000.0)
		physics += Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
		calls += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		last = now
	var mean := 20000.0 / times.size()
	times.sort()
	print("VIDEO MEMORY %d MB" % (Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0))
	print("MEASURED %d units, %d fights: %.1f ms a frame (%d FPS), 99%% under %.1f ms, slowest physics step of a second %.1f ms, %.0f of 60 steps a second, %d draw calls" % [world.front.units.size(), fights.size(),
		mean, 1000.0 / mean, times[int(times.size() * 0.99)], physics / times.size(), (Engine.get_physics_frames() - ticks) / 20.0, calls / times.size()])
	get_tree().quit()


func _take_menu() -> void:
	var menu: Control = load("res://scenes/ui/main_menu.tscn").instantiate()
	get_tree().root.add_child(menu)
	get_tree().current_scene = menu
	for page: String in ["", "warfare", "warfare_ground"]:
		if page == "warfare_ground":
			menu.pages.warfare._next.pressed.emit()
		elif page:
			menu.open_page(page)
		else:
			menu.entries.warfare.grab_focus()
		for i in 60:
			await get_tree().process_frame
		await _save("menu_" + page)
	get_tree().quit()


func _take_airport() -> void:
	var jet: CharacterBody3D = world.jet
	var landing: Node = world.landing
	var airport: Node3D = world.front.airports_of(false)[0]
	print("AIRPORT %s with %d runways" % [airport.title, airport.runways])
	jet.global_position = airport.global_position + Vector3(0.0, 2500.0, 0.0)
	for id: String in ["f15c", "b29", "a10c", "f14a"]:
		airport.launch(2, id)
	await _shoot("air_high", airport.to_global(Vector3(900, 1100, 1900)), airport.to_global(Vector3(0, 0, 0)))
	await _shoot("air_low", airport.to_global(Vector3(-60, 22, 1500)), airport.to_global(Vector3(0, 0, 600)))
	var first: float = airport.PLAN.first_runway(airport.runways)
	await _shoot("air_hangars", airport.to_global(Vector3(first - 180, 30, 130)), airport.to_global(Vector3(first - 372, 4, -60)))
	var bomber: CharacterBody3D = airport.movers[1].jet
	await _shoot("air_bomber", bomber.global_position + airport.global_basis * Vector3(34, 9, 30), bomber.global_position)
	await _shoot("air_taxi", airport.to_global(Vector3(first - 110, 14, 560)), airport.to_global(Vector3(first - 190, 2, 300)))
	# The landing.
	jet.get_node("CameraRig").make_current()
	var far: Vector3 = airport.to_global(Vector3(300, 700, 5200))
	await _fly(far, airport.global_position)
	world.radio_menu.open()
	await get_tree().process_frame
	await _save("land_radio")
	world.radio_menu.close()
	landing.request()
	await _fly(far, airport.global_position)
	await _save("land_cleared")
	jet.speed = 120.0
	landing.toggle_gear()
	var x: float = airport.PLAN.runway_x(airport.runways, maxi(landing.runway, 0))
	await _fly(airport.to_global(Vector3(x, 150, 2500)), airport.to_global(Vector3(x, 0, 700)))
	await _save("land_final")
	landing._touch_down()
	jet.health = 4.0
	while landing.state != landing.State.PARKED or landing.time < 1.5:
		await get_tree().physics_frame
	await _save("land_service")
	landing.screen.change_button.pressed.emit()
	landing.screen.type_choice.chosen.emit(1)
	while jet.aircraft_spec.id != "f14a":
		await get_tree().physics_frame
	for i in 40:
		await get_tree().physics_frame
	await _save("land_change")
	landing.screen.go_button.pressed.emit()
	while landing.state != landing.State.WORKING or landing.time < 2.0:
		await get_tree().physics_frame
	await _save("land_work")
	var holder := RefCounted.new()
	airport._holders[maxi(airport.reserved(), 0)] = holder
	while not landing._watching:
		await get_tree().physics_frame
	for shot in 3:
		for i in 150:
			await get_tree().physics_frame
		await _save("land_wait%d" % shot)
		landing._watch.next()
	airport.release(holder)
	while landing.state != landing.State.READY or landing.time < 1.5:
		await get_tree().physics_frame
	await _save("land_ready")
	Input.action_press("throttle_up")
	while landing.state != landing.State.DEPARTING or landing.time < 1.0:
		await get_tree().physics_frame
	await _save("land_off")
	Input.action_release("throttle_up")
	world.hud.area_map._open()
	for i in 20:
		await get_tree().physics_frame
	await _save("land_map")
	get_tree().quit()


func _fly(from: Vector3, at: Vector3) -> void:
	world.jet.global_transform = Transform3D(Basis.looking_at(at - from), from)
	world.jet.velocity = (at - from).normalized() * 200.0
	for i in 40:
		await get_tree().physics_frame


func _shoot(title: String, from: Vector3, at: Vector3, seconds := 0.3) -> void:
	from.y = maxf(from.y, world.terrain.surface_height(from.x, from.z) + 12.0)
	_camera.global_position = from
	_camera.look_at(at)
	_camera.make_current()
	world.hud.visible = false
	for i in ceili(seconds * 60.0) + 20:
		await get_tree().physics_frame
	await _save(title)
	world.hud.visible = true


func _save(title: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_jpg("%s/%s.jpg" % [_out, title], 0.9)
	print("saved ", title)
