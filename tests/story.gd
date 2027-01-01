extends Node
## Run with --headless --fixed-fps 60 res://tests/story.tscn.
## Add -- --part=radio, scene, skip, trouble or crowd to run one part.
## tests/missions/film.gd is the mission used here.

const RADIO := preload("res://scripts/missions/radio.gd")
const PILOT := preload("res://scripts/ai/enemy_pilot.gd")
const FILM := {"id": "film", "title": "FILM", "scene": "res://tests/missions/film.tscn", "briefing": "A test."}

var save_file := "user://campaign_test_%d.cfg" % OS.get_process_id() # Parts may run side by side.
var world: Node3D
var player: CharacterBody3D
var failures := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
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
	seed(4004)
	Settings.selected_aircraft = "f35a" # The saved choice would change the fights.
	get_tree().current_scene = null
	Campaign.save_path = save_file # Never touch the player's own progress.
	Campaign.missions.append(FILM)
	for part: Array in [["radio", _radio], ["scene", _scene], ["skip", _skip], ["trouble", _trouble], ["crowd", _crowd]]:
		if _wants(part[0]):
			await part[1].call()
	print("STORY RESULT fail=", failures)
	get_tree().quit(1 if failures else 0)


func _play(phase: String) -> void:
	Campaign.play("film", phase)
	await get_tree().scene_changed
	world = get_tree().current_scene
	player = world.jet
	await _step(2)


func _level(bus: String) -> float:
	return AudioServer.get_bus_volume_db(AudioServer.get_bus_index(bus))


# --- Radio ---

func _radio() -> void:
	await _play("quiet")
	var radio: RADIO = world.radio
	var heard := []
	var ended := []
	radio.line_changed.connect(func(line): heard.append(line.id if line else ""))
	var speak := func(id: String) -> void: world.say(id).finished.connect(func(): ended.append(id))
	_check("Sounds are sorted onto three buses", ["Music", "Voice", "SFX"].all(func(bus): return AudioServer.get_bus_send(AudioServer.get_bus_index(bus)) == &"Master") and player._engine.bus == &"SFX" and radio._voice.bus == &"Voice")

	world.hud.show_message("KEEP THIS", 9.0)
	speak.call("plain")
	speak.call("second")
	await _step(30)
	var panel: PanelContainer = world.get_children().filter(func(node): return node.get("_speaker") != null)[0]._panel
	_check("A line shows with its speaker", radio.on_air.id == "plain" and panel.is_visible_in_tree() and panel.get_child(0).get_child(0).text == "ONE")
	_check("The gameplay message stays free", world.hud.message == "KEEP THIS")
	_check("Music drops under a line", _level("Music") < -4.0 and _level("Music") >= RADIO.DUCK_DB)
	world.pause_menu.pause()
	var before: float = radio._spoken
	await _step(90)
	_check("Lines stop while paused", radio.on_air.id == "plain" and radio._spoken == before)
	world.pause_menu.resume()
	await _step(60 * 3)
	_check("Lines play in order, each once: %s" % [heard], heard == ["plain", "second", ""] and ended == ["plain", "second"])
	_check("Music comes back afterwards", _level("Music") == 0.0 and not panel.visible)

	heard.clear()
	ended.clear()
	speak.call("plain")
	speak.call("second")
	await _step(30)
	speak.call("urgent")
	await _step(2)
	_check("An urgent line cuts in", radio.on_air.id == "urgent")
	await _step(60 * 5)
	_check("The interrupted line starts over: %s" % [heard], heard == ["plain", "urgent", "plain", "second", ""] and ended == ["urgent", "plain", "second"])

	heard.clear()
	ended.clear()
	speak.call("chatter")
	speak.call("chatter")
	speak.call("chatter")
	await _step(20)
	speak.call("urgent")
	await _step(60 * 3)
	_check("Repeated chatter is dropped, and so is chatter cut short: %s" % [heard], heard == ["chatter", "urgent", ""] and ended.count("chatter") == 3)
	heard.clear()
	ended.clear()
	for id in ["gossip", "plain", "second", "plain", "second"]:
		speak.call(id)
	await _step(60 * 7)
	_check("Chatter that waited too long is never said: %s" % [heard], not heard.has("gossip") and heard.size() == 5 and ended.has("gossip"))

	heard.clear()
	ended.clear()
	speak.call("plain")
	speak.call("second")
	await _step(30)
	radio.clear()
	speak.call("urgent")
	await _step(60 * 3)
	_check("Clearing the radio drops old lines but still ends them: %s" % [heard], heard == ["plain", "", "urgent", ""] and ended.size() == 3)

	heard.clear()
	speak.call("missing")
	await _step(5)
	_check("A line without its recording still shows", radio.on_air.id == "missing" and not radio._voice.playing)
	await _step(60)
	speak.call("voiced")
	await _step(5)
	_check("A recording plays and holds the line until it ends", radio._voice.stream != null and radio.on_air.seconds >= radio.on_air.voice.get_length())
	var text: String = world.LINES.plain.text
	var translation := Translation.new()
	translation.locale = TranslationServer.get_locale()
	translation.add_message(text, "Translated.")
	TranslationServer.add_translation(translation)
	_check("Lines are translated", world.say("plain").text == "Translated.")
	TranslationServer.remove_translation(translation)


# --- Cutscenes ---

func _scene() -> void:
	await _play("fight")
	await _step(60 * 4)
	var rig: Camera3D = player.camera_rig
	var clock: float = world._time_left
	var elapsed: float = world.elapsed
	player.targeting.track(get_tree().get_nodes_in_group("targets")[0])
	var target: Node3D = player.targeting.tracked
	for enemy in get_tree().get_nodes_in_group("targets").slice(0, 2):
		enemy.launcher._launch()
		get_tree().get_nodes_in_group("missiles").back().target = player
	player.launcher._launch()
	await _step(1)
	_check("Missiles are in the air before the scene", player.missile_inbound() and world.battle.cease_fire == false)
	player.invulnerable = 0.5
	Input.action_press("fire_gun")
	Input.action_press("roll_left")
	var scene: Node = world.film()
	await _step(4)
	var pilot: PILOT = player.autopilot
	_check("The scene has its own camera and hides the HUD", get_viewport().get_camera_3d() == scene.camera and not world.hud.visible)
	_check("Missiles are gone and the player is safe", not player.missile_inbound() and get_tree().get_nodes_in_group("missiles").all(func(missile): return missile.is_queued_for_deletion()) and not player.take_damage(99))
	_check("The jet is still the player's, under an autopilot", pilot != null and player.pilot == null and player.camera_rig == rig)
	var heading: Vector3 = -player.global_basis.z
	var rig_mode: int = rig.mode
	Input.parse_input_event(_key(KEY_C))
	var shots := 0
	for i in 60:
		await _step(1)
		shots += world.battle.jets.filter(func(jet): return jet.fire_gun or jet.fire_missile).size() + int(player.fire_gun or player.fire_missile)
	_check("The player's controls do nothing", (-player.global_basis.z).angle_to(heading) < 0.1 and rig.mode == rig_mode)
	_check("The player keeps their target", player.targeting.tracked == target or not is_instance_valid(target))
	_check("Triggers go on, but the clocks wait", world.log == ["cue"] and world._time_left == clock - 1.0 / 60.0 and is_equal_approx(world.elapsed, elapsed + 1.0 / 60.0))
	var subject: Vector3 = player.global_position
	_check("The first shot films the player", scene.shot == 0 and scene.camera.global_position.distance_to(subject) < 80.0 and _sees(scene.camera, subject))
	world.clouds._settled = 50
	for i in 120:
		if scene.shot == 1:
			break
		await _step(1)
	var actor: CharacterBody3D = world.unit("actor")
	_check("The second shot films a jet far away", actor.position.distance_to(player.position) > 3000.0 and scene.camera.global_position.distance_to(actor.position) < 80.0 and _sees(scene.camera, actor.position))
	_check("The sea and the clouds follow the cut at once", _sea_offset(scene.camera) < 170.0 and world.clouds._settled < 3)
	await _step(100)
	world.pause_menu.pause()
	var place: Transform3D = scene.camera.global_transform
	var tick: int = scene._tick
	await _step(60)
	_check("The scene stops while paused", scene.camera.global_transform == place and scene._tick == tick)
	world.pause_menu.resume()
	await _step(120)
	_check("The last shot turns with its subject", scene.shot == 2 and _sees(scene.camera, actor.position))
	while world.cutscene:
		shots += world.battle.jets.filter(func(jet): return jet.fire_gun or jet.fire_missile).size()
		await _step(1)
	_check("Nobody fired during the scene", shots == 0)
	_check("Everything is given back", get_viewport().get_camera_3d() == rig and rig.is_physics_processing() and world.hud.visible and player.autopilot == null and player.invulnerable <= 0.5 and not world.battle.cease_fire and world.battle.viewer == null and world.ocean.jet == player and _sea_offset(player) < 170.0)
	_check("The view returns behind the jet", rig.global_position.distance_to(player.global_position) < 30.0)
	await _step(3)
	_check("A trigger held since before the scene stays silent", not player.fire_gun)
	Input.action_release("fire_gun")
	await _step(2)
	Input.action_press("fire_gun")
	await _step(2)
	_check("The next press fires", player.fire_gun)
	Input.action_release("fire_gun")
	Input.action_release("roll_left")
	_check("The end was signaled once", world.log == ["cue", "finished"])
	await _step(2)
	_check("The scene leaves nothing behind", not is_instance_valid(scene))


func _key(code: Key) -> InputEventKey:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = true
	return event


func _sees(camera: Camera3D, point: Vector3) -> bool:
	return (-camera.global_basis.z).angle_to(point - camera.global_position) < 0.15


func _sea_offset(node: Node3D) -> float:
	return Vector2(world.ocean.position.x - node.global_position.x, world.ocean.position.z - node.global_position.z).length()


## Everything that could differ between watching a scene and skipping it.
func _state() -> Array:
	var state := [world.log.duplicate(), world.phase_time, world.elapsed, world._time_left, Global.score, world.ocean.position,
		world.hud.visible, player.camera_rig.current, world.battle._tick, world.battle.now, world.clouds._drift,
		world.radio.on_air.id if world.radio.on_air else "", world.radio._spoken, world.radio._clock, world.radio.queue.map(func(line): return line.id)]
	for jet: CharacterBody3D in world.battle.jets + [player]:
		state.append([world.battle.jets.find(jet), jet.global_transform, jet.velocity, jet.speed, jet.throttle, jet.health, jet.invulnerable, jet.detailed, jet.gun.ammo, jet.launcher.ammo,
			jet.targeting.lock_strength, world.battle.jets.find(jet.targeting.tracked), jet.pilot.mode if jet.pilot else -1, jet.pilot.order if jet.pilot else -1, jet.pilot._act_in if jet.pilot else 0.0])
	return state


## Fly the same fight up to the scene, then watch it or skip it. Returns the world as the
## scene ends and one second later.
func _showing(skip_at: int) -> Dictionary:
	seed(77)
	await _play("fight")
	await _step(60 * 5)
	var scene: Node = world.film()
	var result := {"frames": 0}
	scene.finished.connect(func(): result.end = _state())
	var start := Engine.get_process_frames()
	if skip_at >= 0:
		await _step(skip_at)
		scene.skip()
		result.hidden = scene._cover.color.a == 1.0 and world.pause_menu.locked and AudioServer.is_bus_mute(AudioServer.get_bus_index("SFX"))
	while world.cutscene:
		await _step(1)
	result.frames = Engine.get_process_frames() - start
	result.normal = Engine.time_scale == 1.0 and Engine.physics_ticks_per_second == 60 and not AudioServer.is_bus_mute(AudioServer.get_bus_index("SFX")) and not world.pause_menu.locked
	await _step(60)
	result.later = _state()
	result.dice = randi()
	return result


func _skip() -> void:
	var watched := await _showing(-1)
	var again := await _showing(-1)
	_check("The same fight plays out the same twice", watched.end == again.end and watched.later == again.later)
	for skip_at: int in [2, 100, 340]:
		var skipped := await _showing(skip_at)
		for part in ["end", "later"]:
			for i in watched[part].size():
				if watched[part][i] != skipped[part][i]:
					print("INFO %s differs: %s  /  %s" % [part, watched[part][i], skipped[part][i]])
		_check("Skipping after %d steps ends in the same world" % skip_at, watched.end == skipped.end)
		_check("It is still the same a second later", watched.later == skipped.later and watched.dice == skipped.dice)
		_check("The rest runs unseen and unheard, in %d frames instead of %d" % [skipped.frames, watched.frames], skipped.hidden and (skip_at > 300 or skipped.frames < watched.frames / 2))
		_check("Normal speed and sound return", skipped.normal)
	# Hold the button for real.
	await _play("fight")
	Input.action_press("ui_accept")
	await _step(3)
	var scene: Node = world.film()
	await _step(90)
	_check("A button held since before the scene does not skip it", not scene.skipping)
	Input.action_release("ui_accept")
	await _step(2)
	Input.action_press("ui_accept")
	await _step(20)
	_check("A short press does not skip", not scene.skipping and scene.playing)
	await _step(40)
	Input.action_release("ui_accept")
	_check("Holding it skips", world.cutscene == null or scene.skipping)
	await _step(400)
	_check("The black screen clears", not is_instance_valid(scene) and Engine.time_scale == 1.0)


## Scenes that end in unusual ways.
func _trouble() -> void:
	for skipping in [false, true]:
		var how := "a skipped" if skipping else "a"
		await _play("fight")
		var scene: Node = world.film()
		await _step(30)
		if skipping:
			scene.skip()
			await _step(3)
		player._crash()
		await _step(2)
		_check("A crash during %s scene fails the mission and restores the view" % how, world.state == world.State.FAILED and world.cutscene == null and world.hud.visible and player.camera_rig.current and player.autopilot == null and not world.battle.cease_fire and Engine.time_scale == 1.0 and world.pause_menu.locked)

		await _play("fight")
		scene = world.film()
		await _step(30)
		if skipping:
			scene.skip()
			await _step(3)
		world.next_phase()
		await _step(60)
		_check("Ending the phase ends %s scene, without its signal" % how, world.phase == "after" and world.cutscene == null and not is_instance_valid(scene) and world.log.find("finished") < 0 and player.camera_rig.current and Engine.time_scale == 1.0)

		await _play("fight")
		scene = world.film()
		await _step(30)
		if skipping:
			scene.skip()
			await _step(3)
		world.pause_menu._retry()
		await get_tree().scene_changed
		world = get_tree().current_scene
		player = world.jet
		await _step(5)
		_check("Restarting during %s scene starts clean" % how, world.cutscene == null and world.hud.visible and player.camera_rig.current and Engine.time_scale == 1.0 and Engine.physics_ticks_per_second == 60 and not AudioServer.is_bus_mute(AudioServer.get_bus_index("SFX")))
	await _play("fight")
	world.film()
	await _step(150)
	world.unit("actor").queue_free()
	await _step(60 * 5)
	_check("A scene survives losing its subject", world.cutscene == null and world.log.has("finished"))


## In a large battle, jets near the camera must be complete as soon as the shot starts.
func _crowd() -> void:
	await _play("fight")
	var pack: Array = world.add_squadron(24, PILOT.Difficulty.PILOT, "mig21bis", Vector3(-4900, 1500, -2500), Vector3(-4900, 1500, 3000))
	for i in 2:
		world.add_squadron(24, PILOT.Difficulty.PILOT, "mig21bis", Vector3(3000 + i * 900, 1500, 3000), Vector3(3000, 1500, 0))
	await _step(90)
	_check("Jets far from the player are distant", world.battle.is_large() and pack.filter(func(jet): return is_instance_valid(jet) and jet.detailed).size() < 5)
	var scene: Node = world.film()
	while scene.shot < 1:
		await _step(1)
	var near: Array = world.battle.jets.duplicate()
	var eye: Vector3 = scene.camera.global_position
	near.sort_custom(func(a, b): return a.global_position.distance_squared_to(eye) < b.global_position.distance_squared_to(eye))
	_check("The cut makes the nearest ones complete at once", near.slice(0, 20).all(func(jet): return jet.detailed) and _sees(scene.camera, world.unit("actor").position))
	while world.cutscene:
		await _step(1)
	eye = player.global_position
	near = world.battle.jets.duplicate()
	near.sort_custom(func(a, b): return a.global_position.distance_squared_to(eye) < b.global_position.distance_squared_to(eye))
	_check("Afterwards it is the jets around the player again", near.slice(0, 20).all(func(jet): return jet.detailed))
