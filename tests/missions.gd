extends Node
## Run with --headless --fixed-fps 60 res://tests/missions.tscn.
## Add -- --part=flow, failures, progress, shakedown or readout to run one part.
## tests/missions/drill.gd is the small mission most checks fly.

const MENU := "res://scenes/ui/main_menu.tscn"
const OBJECTIVE := preload("res://scripts/missions/objective.gd")
const TRIGGER := preload("res://scripts/missions/trigger.gd")
const DRILL := {"id": "drill", "title": "DRILL", "scene": "res://tests/missions/drill.tscn", "briefing": "A test."}

var save_file := "user://campaign_test_%d.cfg" % OS.get_process_id() # Parts may run side by side.
var world: Node3D
var player: CharacterBody3D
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
	seed(6060)
	get_tree().current_scene = null
	# Never touch the player's own progress or settings.
	Settings.config_path = save_file.replace("campaign", "settings")
	Campaign.save_path = save_file
	_erase_save()
	Campaign.load_progress()
	Campaign.missions.append(DRILL)
	if _wants("flow"):
		await _flow()
	if _wants("failures"):
		await _failures()
	if _wants("progress"):
		await _progress()
	if _wants("shakedown"):
		await _shakedown()
	if _wants("readout"):
		await _readout()
	_erase_save()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.config_path))
	print("MISSIONS RESULT fail=", failures)
	get_tree().quit(1 if failures else 0)


func _erase_save() -> void:
	if FileAccess.file_exists(save_file):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(save_file))


func _arrived() -> void:
	await get_tree().scene_changed
	world = get_tree().current_scene
	player = world.jet
	await _step(2)


func _play(id: String, phase := "") -> void:
	Campaign.play(id, phase)
	await _arrived()


func _state(id: String) -> int:
	return world._objective(id).state


func _count(group: String) -> int:
	return get_tree().get_nodes_in_group(group).size()


func _shoot_down(group: String, leave := 0) -> void:
	var jets := get_tree().get_nodes_in_group(group)
	for jet in jets.slice(leave):
		jet.invulnerable = 0.0
		jet.take_damage(99)


## The whole drill, from the first phase to a win.
func _flow() -> void:
	await _play("drill")
	_check("A mission starts at its first phase", world.phase == "approach" and player.position.distance_to(world.START) < 100.0 and not player.respawns)
	_check("It takes its title from the mission list", world.mode_name == "DRILL")
	await _step(2)
	_check("The HUD lists the objectives and the way", world.hud.objectives.size() == 2 and world.hud.waypoint == Vector3(0, 900, 0) and world.hud.waypoint_title == "AREA")
	world.pause_menu.pause()
	await _step(60)
	_check("Triggers wait while paused", world.log.is_empty() and world.pause_menu._restart_button.text == "RESTART MISSION" and not world.pause_menu._retry_button.visible)
	world.pause_menu.resume()
	await _step(100)
	_check("A timer fires once, or at every interval if it repeats: %s" % [world.log], world.log.count("timer") == 1 and world.log.count("tick") == 3)

	var old: Array = world.triggers.duplicate()
	player.position = Vector3(250, 1500, 250)
	var before := player.position
	await _step(3)
	_check("Entering an area starts the next phase", world.phase == "escort" and _state("approach") == OBJECTIVE.State.COMPLETE)
	_check("The player flies on without being moved", player.position.distance_to(before) < 40.0)
	_check("The old phase leaves no triggers or marker", old.all(func(trigger): return not trigger.active) and world.triggers.size() == 5 and world.hud.waypoint == null)
	_check("The HUD drops finished objectives and keeps open ones", world.hud.objectives.map(func(objective): return objective.id) == ["spare", "escort"])
	_check("Reaching the phase saved a checkpoint", Campaign.checkpoint.phase == "escort" and Campaign.checkpoint.objectives.size() == 2)
	await _step(60)
	_check("Old repeating timers stay silent", world.log.count("tick") == 3)

	var transport: CharacterBody3D = world.unit("transport")
	var bandits := get_tree().get_nodes_in_group("targets")
	_check("Squadrons of six arrive in two wings, clear of the ground", bandits.size() == 6 and bandits.all(func(jet): return jet.position.y > world.terrain.sample_height(jet.position.x, jet.position.z) + 200.0))
	_hold_still()
	transport.invulnerable = 0.0
	transport.position = Vector3(3000, 900, 50)
	await _step(2)
	_check("A unit reaching a point is noticed once", world.log.count("reached") == 1)
	_check("The HUD names the unit to protect", world.hud.guarded.size() == 1 and world.hud.guarded[0].title == "TRANSPORT" and world.hud.guarded[0].flash == 0.0)
	transport.take_damage(2)
	await _step(2)
	_check("Light damage does not count as badly hurt", not world.log.has("hurt"))
	_check("The HUD shows the hit", world.hud.guarded[0].health == transport.health and world.hud.guarded[0].flash > 0.0)
	transport.take_damage(2)
	await _step(2)
	_check("Falling below half its hull does", world.log.count("hurt") == 1)
	var lost := []
	world.aircraft_lost.connect(func(jet, shot_down): lost.append([jet.is_enemy, shot_down]))
	_shoot_down("targets", 3)
	await _step(2)
	_check("Losses are reported with their side", lost == [[true, true], [true, true], [true, true]])
	_check("Three of six left is not yet thinned out", not world.log.has("thinned"))
	_shoot_down("targets", 2)
	await _step(2)
	_check("Two left can call for reinforcements", world.log.has("thinned") and world.phase == "escort")
	_shoot_down("targets")
	await _step(2)
	_check("Destroying the group ends the phase", world.phase == "race" and _state("escort") == OBJECTIVE.State.COMPLETE and Global.score == 3000)
	_check("The checkpoint holds score, time and objectives", Campaign.checkpoint.score == 3000 and absf(Campaign.checkpoint.time - world.elapsed) < 0.1 and Campaign.checkpoint.objectives.size() == 3)
	_check("A unit may survive into the next phase", world.unit("transport") == transport)
	_check("It is not marked for protection there", world.hud.guarded.is_empty())
	_check("The race is on the clock", world.hud.time_left > 2.5 and world.hud.time_left < 3.0)

	var listeners: int = world.called.get_connections().size()
	world.called.emit(7, "any arguments")
	await _step(2)
	_check("A signal can drive the mission", listeners == 1 and world.state == world.State.COMPLETE)
	_check("Winning completes what was needed and misses the rest", _state("race") == OBJECTIVE.State.COMPLETE and _state("spare") == OBJECTIVE.State.FAILED)
	_check("Nothing listens or runs after the end", world.triggers.is_empty() and world.called.get_connections().is_empty())
	player.take_damage(99)
	world.fail(world.Failure.PLAYER_LOST)
	_check("A won mission cannot be lost", not player.dead and world.state == world.State.COMPLETE)
	await _report("MISSION COMPLETE")
	_check("A win offers no checkpoint", world.report.retry_button == null and world.report.menu_button.has_focus())
	_check("The result is saved", Campaign.completed.drill.score == 3000)


## Keep the jets where the test puts them.
func _hold_still() -> void:
	player.set_physics_process(false)
	for jet in world.battle.jets:
		jet.process_mode = Node.PROCESS_MODE_DISABLED


func _report(title: String) -> void:
	await _step(60 * 3 + 5)
	_check("The report opens over a paused world: " + title, world.report.visible and get_tree().paused
		and world.report.find_children("*", "Label", true, false).any(func(label): return label.text == title))
	_check("Its buttons ignore the first moment", world.report.restart_button.disabled)
	await get_tree().create_timer(0.8).timeout
	_check("Then they work", not world.report.restart_button.disabled)
	var escape := InputEventAction.new()
	escape.action = "pause"
	escape.pressed = true
	world.pause_menu._unhandled_input(escape)
	_check("The pause key cannot resume an ended mission", get_tree().paused and not world.pause_menu.visible)


## Every way to lose, each followed by a retry.
func _failures() -> void:
	await _play("drill")
	player.set_physics_process(true)
	player.invulnerable = 0.0
	player.take_damage(99)
	await _step(2)
	_check("Losing the aircraft fails the mission", world.state == world.State.FAILED and world.failure_text == "YOUR AIRCRAFT WAS LOST")
	Input.action_press("respawn")
	await _step(60 * 3 + 5)
	Input.action_release("respawn")
	_check("The aircraft does not come back by itself or on request", player.dead)
	await get_tree().create_timer(0.8).timeout
	_check("Without a checkpoint the report offers a restart", world.report.retry_button == null and world.report.restart_button.has_focus())
	world.report.restart_button.pressed.emit()
	await _arrived()
	_check("Restarting begins again", world.phase == "approach" and not player.dead and not get_tree().paused and world.state == world.State.RUNNING)

	# Give up the optional objective, then lose the escort from the second phase.
	await _step(30)
	world.complete_objective("spare")
	Global.score = 250
	player.position = Vector3(0, 900, 100)
	await _step(3)
	var saved: Dictionary = Campaign.checkpoint.duplicate(true)
	await _step(60)
	_shoot_down("targets", 4)
	world.unit("transport").invulnerable = 0.0
	world.unit("transport").take_damage(99)
	await _step(2)
	_check("Losing a protected unit fails the mission", world.state == world.State.FAILED and world.failure_text == "TRANSPORT WAS LOST" and Global.score == 1250)
	await _report("MISSION FAILED")
	_check("The report puts the checkpoint first", world.report.retry_button.has_focus())
	var old_world := world
	world.report.retry_button.pressed.emit()
	await _arrived()
	_check("Retrying returns to the phase with its score and time", world.phase == "escort" and Global.score == 250 and world.elapsed < saved.time + 0.2 and not get_tree().paused)
	_check("It remembers optional objectives", _state("spare") == OBJECTIVE.State.COMPLETE and _state("approach") == OBJECTIVE.State.COMPLETE and world.is_open("escort"))
	_check("It places the player itself", player.position.distance_to(Vector3(0, 900, 0)) < 100.0 and not player.dead)
	_check("No units or triggers are left over", not is_instance_valid(old_world) and _count("targets") == 6 and _count("allies") == 1
		and world.battle.jets.size() == 7 and world.triggers.size() == 5 and world.log.is_empty())
	world.pause_menu.pause()
	_check("The pause menu offers the checkpoint too", world.pause_menu._retry_button.visible)
	await _step(1)
	world.pause_menu._retry()
	await _arrived()
	_check("Retrying twice changes nothing", world.phase == "escort" and _count("targets") == 6 and Campaign.checkpoint.score == 250)

	await _play("drill", "race")
	_check("A mission can start at any phase", world.phase == "race" and world.objectives.size() == 1 and _count("targets") == 0)
	await _step(60 * 2)
	_check("Time is still running", world.state == world.State.RUNNING)
	await _step(70)
	_check("Running out of time fails the mission", world.state == world.State.FAILED and world.failure_text == "TIME EXPIRED")

	get_tree().paused = true
	await _play("drill")
	_check("A mission never starts paused", not get_tree().paused)
	player.set_physics_process(false)
	player.position = Vector3(0, 900, 6900)
	player.out_of_bounds = true
	await _step(60 * 10)
	_check("Leaving the map starts a countdown: %.1f s" % world.hud.area_time, world.state == world.State.RUNNING and absf(world.hud.area_time - 5.0) < 0.2)
	player.out_of_bounds = false
	await _step(3)
	_check("Coming back stops it", world.hud.area_time == INF)
	player.out_of_bounds = true
	await _step(60 * 14)
	_check("Leaving again gives the full time again", world.state == world.State.RUNNING)
	await _step(70)
	_check("Staying away fails the mission", world.state == world.State.FAILED and world.failure_text == "YOU LEFT THE MISSION AREA")


## The save file, the command line and the menu.
func _progress() -> void:
	_erase_save() # The parts before this one finish the drill too.
	Campaign.load_progress()
	Campaign.clear_checkpoint()
	Campaign.complete("drill", 500, 90.0)
	Campaign.complete("drill", 300, 60.0)
	Campaign.load_progress()
	_check("The best score and time survive a reload", Campaign.completed == {"drill": {"score": 500, "time": 60.0}})
	var file := ConfigFile.new()
	file.load(save_file)
	_check("The save has a version and its own file", file.get_value("campaign", "version") == 1 and save_file != Settings.config_path and Campaign.MISSIONS.size() == Campaign.missions.size() - 1)
	file.set_value("campaign", "version", 99)
	file.save(save_file)
	Campaign.load_progress()
	Campaign.complete("drill", 900, 1.0)
	file.load(save_file)
	_check("A save from a newer version is left alone", file.get_value("completed", "drill").score == 500 and file.get_value("campaign", "version") == 99)
	_erase_save()
	Campaign.load_progress()
	_check("A missing save starts empty", Campaign.completed.is_empty())
	_check("Times read as minutes and seconds", Campaign.clock(0.0) == "0:00" and Campaign.clock(59.2) == "1:00" and Campaign.clock(247.0) == "4:07")

	_check("Other command lines start no mission", not Campaign.launch(["--part=flow"]))
	_check("The command line starts a mission", Campaign.launch(["--mission=drill", "--phase=race"]))
	await _arrived()
	_check("At the requested phase", world.phase == "race" and world.mission_id == "drill")
	world.called.emit(1, "")
	await _step(2)
	_check("Such a rehearsal does not count as flown", world.state == world.State.COMPLETE and Campaign.completed.is_empty())

	var saved_quality := Settings.quality
	Settings.quality = 0
	get_tree().change_scene_to_file(MENU)
	await get_tree().scene_changed
	await _step(2)
	var menu := get_tree().current_scene
	var options = menu.pages.settings.find_children("*", "", true, false).filter(func(node): return node.get("quality") is Button)[0]
	_check("The settings open with the saved quality", options.quality.text == "LOW")
	Settings.quality = saved_quality
	Settings._notify_quality()
	_check("It follows a change of quality", options.quality.text == Settings.QUALITY_NAMES[saved_quality])
	Campaign.clear_checkpoint()
	Campaign.complete("shakedown", 1500, 130.0)
	menu.entries.campaign.pressed.emit()
	await _step(2)
	var list = menu.pages.campaign
	_check("The campaign opens a list of missions", list.visible and not menu._front.visible and list.buttons.size() == Campaign.missions.size())
	_check("The next mission to fly is in focus", list.buttons[1].has_focus())
	list.buttons[0].grab_focus()
	_check("The list shows what is done", list.find_children("*", "Label", true, false).any(func(label): return label.text == "Complete     Best score 01500     Best time 2:10"))
	list.closed.emit()
	await _step(2)
	_check("Back returns to the menu", menu._front.visible and menu.entries.campaign.has_focus() and not list.visible)
	menu.entries.campaign.pressed.emit()
	await _step(2)
	list.buttons[0].pressed.emit()
	await get_tree().scene_changed
	await _step(2)
	var hangar := get_tree().current_scene
	hangar.choose("typhoon")
	var aircraft := "typhoon"
	hangar.go_button.pressed.emit()
	await _arrived()
	_check("Choosing a mission starts it in the selected aircraft", world.mission_id == "shakedown" and world.phase == "ingress" and player.aircraft_spec.id == aircraft)
	world.pause_menu._to_menu()
	await get_tree().scene_changed


## The position readout that debug builds have.
func _readout() -> void:
	await _play("drill")
	player.set_physics_process(false)
	var readout: CanvasLayer = world.find_children("*", "CanvasLayer", true, false).filter(func(node): return node.has_method("as_code"))[0]
	_check("The readout is hidden at first", not readout.visible and not readout.is_physics_processing())
	_press(KEY_F3)
	await _step(2)
	_check("F3 shows it", readout.visible and not readout._label.text.is_empty())
	var rig: Camera3D = player.camera_rig
	rig.set_physics_process(false)
	rig.set_process(false)
	player.global_transform = Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(-1200, 900, 700))
	var spot := Vector3(400, 0, 1300) # On the main island.
	spot.y = world.terrain.surface_height(spot.x, spot.z)
	rig.look_at_from_position(spot + Vector3(-700, 600, 300), spot)
	await _step(2)
	var aim: Variant = readout.aimed_at()
	_check("It finds the ground in the middle of the view: %s" % aim, aim != null and aim.distance_to(spot) < 3.0)
	var code: PackedStringArray = readout.as_code().split("\n")
	_check("The code can be pasted: %s" % code, code.size() == 2 and code[0] == "Vector3(-1200, 900, 700), 90.0 # The jet" and code[1].begins_with("Vector3(%d, 0, %d) # Aimed at: %d m high" % [roundi(aim.x), roundi(aim.z), roundi(world.terrain.surface_height(aim.x, aim.z))]))
	rig.look_at_from_position(Vector3(0, 500, 6500), Vector3(0, 0, 6600))
	await _step(2)
	_check("It reports the sea", readout.aimed_at().is_equal_approx(Vector3(0, 0, 6600)) and readout._label.text.contains("sea, "))
	rig.look_at_from_position(Vector3(0, 500, 6500), Vector3(0, 900, 6600))
	await _step(2)
	_check("And the sky", readout.aimed_at() == null and readout.as_code().count("\n") == 0)
	get_tree().paused = true
	_press(KEY_F3)
	await _step(1)
	_check("It also works while paused", not readout.visible)


func _press(key: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.pressed = true
	get_viewport().push_input(event)


func _skip_scene() -> void:
	world.cutscene.skip()
	while world.cutscene:
		await _step(1)


## The mission in the menu, played through by moving the player and shooting for them.
func _shakedown() -> void:
	await _play("shakedown")
	player.invulnerable = INF
	_check("Shakedown starts with a wingman", world.unit("wingman") != null and world.is_open("wingman"))
	_check("It opens with a scene and a radio call", world.cutscene != null and world.cutscene.playing)
	await _skip_scene()
	_check("The rest of the opening call follows the scene", world.radio.on_air != null)
	await _step(60)
	var pilot: RefCounted = world.unit("wingman").pilot
	_check("The wingman flies in formation", pilot.order == pilot.Order.FORMATION and _count("allies") == 1 and world.unit("wingman").position.distance_to(player.position) < 200.0)
	var heard := []
	pilot.follow_route([player.position + Vector3(50, 0, -500)])
	world.on_signal(pilot.order_finished, func(): heard.append(true))
	await _step(180)
	_check("A finished route can drive the mission", heard.size() == 1 and pilot.order == pilot.Order.FREE)
	world.on_signal(pilot.order_finished, func(): heard.append(true))
	player.position = world.RENDEZVOUS
	await _step(3)
	_check("Each phase gives its own orders, and old listeners are gone", pilot.order == pilot.Order.ESCORT and pilot.subject == player and pilot.order_finished.get_connections().is_empty())
	_check("The first flight has two bandits", world.phase == "intercept" and _count("targets") == 2)
	_shoot_down("targets", 1)
	await _step(3)
	_check("Reinforcements arrive before the first flight is gone", _count("targets") == 3)
	_check("A scene shows them coming, with an urgent call", world.cutscene != null and world.radio.on_air.id == "reinforcements")
	await _skip_scene()
	player.invulnerable = INF
	var wingman: CharacterBody3D = world.unit("wingman")
	wingman.invulnerable = 0.0
	wingman.take_damage(99)
	await _step(3)
	_check("Losing the wingman only fails the optional objective", world.state == world.State.RUNNING and _state("wingman") == OBJECTIVE.State.FAILED)
	_shoot_down("targets")
	await _step(3)
	_check("Clearing both flights opens the way out", world.phase == "egress" and world.hud.time_left < 76.0)
	world.pause_menu._retry()
	await _arrived()
	_check("A lost wingman stays lost after a retry", world.phase == "egress" and _count("allies") == 0 and _state("wingman") == OBJECTIVE.State.FAILED)
	player.position = world.EXIT
	await _step(3)
	_check("Reaching the exit wins", world.state == world.State.COMPLETE and Campaign.completed.has("shakedown"))
	for phase in ["ingress", "intercept", "egress"]:
		await _play("shakedown", phase)
		await _step(60 * 5)
		_check("Shakedown can start at " + phase, world.phase == phase and world.state == world.State.RUNNING and world.unit("wingman") != null)
