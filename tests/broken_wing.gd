extends "res://tests/missions.gd"
## Run with --headless --fixed-fps 60 res://tests/broken_wing.tscn.
## Add -- --part=phases, retries, flown or guide to run one part.
## Flies the complete mission Broken Wing and the example in docs/MISSION_GUIDE.md.

const PILOT := preload("res://scripts/ai/enemy_pilot.gd")
const SITE_UNITS := ["aa", "sam_north", "sam_south"]


func _run() -> void:
	seed(6161)
	Settings.selected_aircraft = "f35a" # The saved choice would change the fights.
	get_tree().current_scene = null
	Campaign.save_path = save_file
	_erase_save()
	Campaign.load_progress()
	for part: Array in [["phases", _phase_by_phase], ["retries", _retries], ["flown", _flown], ["guide", _guide]]:
		if _wants(part[0]):
			await part[1].call()
	_erase_save()
	print("BROKEN WING RESULT fail=", failures)
	get_tree().quit(1 if failures else 0)


func _lose(id: String) -> void:
	world.unit(id).invulnerable = 0.0
	world.unit(id).take_damage(99)


## From start to finish, moving the player and shooting for them.
func _phase_by_phase() -> void:
	await _play("broken_wing")
	player.invulnerable = INF
	_check("The mission opens with a scene and a radio call", world.phase == "ingress" and world.cutscene.playing and world.radio.on_air.id == "start")
	await _skip_scene()
	_check("The wingman talks on the way to the marker", world.radio.queue.back().id == "chat_3" and world.hud.waypoint == world.RENDEZVOUS and world.unit("wingman").pilot.order == PILOT.Order.FORMATION)
	player.position = world.RENDEZVOUS
	await _step(3)
	_check("Four fighters wait there", world.phase == "intercept" and _count("targets") == 4)
	_check("There is no checkpoint before the fight is won", Campaign.checkpoint.is_empty())
	var first: CharacterBody3D = world.unit("wingman")
	_lose("wingman")
	await _step(3)
	_check("The loss of the wingman is announced", world.radio.on_air.id == "bandits" and world.radio.queue.any(func(line): return line.id == "two_down"))
	_shoot_down("targets")
	await _step(3)
	_check("The fight ends at a checkpoint", world.phase == "strike" and Campaign.checkpoint.phase == "strike" and Campaign.checkpoint.score == 2000)
	var wingman: CharacterBody3D = world.unit("wingman")
	_check("A replacement arrives from behind", wingman != first and player.to_local(wingman.position).z > 500.0)

	_check("The wingman attacks the site", wingman.pilot.subject == world.unit("sam_south") and _count("surface") == 3)
	_lose("sam_south")
	await _step(3)
	_check("Then they take the next launcher", wingman.pilot.subject == world.unit("sam_north"))
	_lose("aa")
	_lose("sam_north")
	await _step(3)
	_check("Clearing the site with the wingman alive meets both objectives", world.phase == "ace" and _state("site") == OBJECTIVE.State.COMPLETE and _state("wingman") == OBJECTIVE.State.COMPLETE)
	_check("A scene introduces the ace", world.cutscene.playing and world.unit("sable").pilot.difficulty == PILOT.Difficulty.ACE and world.radio.on_air.id == "heron")
	await _skip_scene()
	await _step(3)
	_check("The escort follows, at the next checkpoint", world.phase == "escort" and Campaign.checkpoint.phase == "escort" and world.unit("wingman") == wingman)
	_check("The player gets control back in level flight", absf(player.global_basis.x.y) < 0.2 and absf(player.global_basis.z.y) < 0.2)

	var heron: CharacterBody3D = world.unit("heron")
	var sable: CharacterBody3D = world.unit("sable")
	_hold_still()
	_check("The ace goes after Heron", sable.pilot.subject == heron and heron.health == world.HERON_HULL)
	_check("The HUD shows whom to protect", world.hud.guarded.size() == 1 and world.hud.guarded[0].title == "HERON 1" and world.hud.guarded[0].health == world.HERON_HULL)
	heron.take_damage(3.5)
	await _step(40)
	_check("A successful pass ends with a retreat and a call for help", sable.pilot.order == PILOT.Order.FOLLOW_ROUTE and world.radio.queue.any(func(line): return line.id == "heron_hit") or world.radio.on_air.id == "heron_hit")
	_check("The HUD shows Heron's hull", world.hud.guarded[0].health == world.HERON_HULL - 3.5)
	sable.pilot.go_free()
	sable.pilot.order_finished.emit(PILOT.Order.FOLLOW_ROUTE)
	await _step(3)
	_check("The ace returns for another", sable.pilot.subject == heron)
	sable.take_damage(12)
	await _step(3)
	_check("Hurting the ace draws them to the player", sable.pilot.subject == player)
	await _step(roundi(60 * world.SABLE_ANGER))
	_check("For a while", sable.pilot.subject == heron)
	_lose("sable")
	await _step(3)
	_check("The ace is optional", world.phase == "escort" and _state("sable") == OBJECTIVE.State.COMPLETE and world.state == world.State.RUNNING)
	heron.position = world.EXIT
	await _step(3)
	_check("Heron at the exit wins the mission", world.state == world.State.COMPLETE and Global.score == 3350 and world.objectives.all(func(objective): return objective.state == OBJECTIVE.State.COMPLETE))
	_check("Heron has the last word", world.radio.on_air.id == "home")
	await _report("MISSION COMPLETE")
	_check("The result is saved", Campaign.completed.broken_wing.score == 3350)


## Every phase can be entered directly, lost and tried again.
func _retries() -> void:
	for phase in ["ingress", "intercept", "strike", "ace", "escort"]:
		await _play("broken_wing", phase)
		player.invulnerable = INF
		await _step(60 * 3)
		_check("The mission can start at " + phase, world.phase == phase and world.state == world.State.RUNNING)

	await _play("broken_wing")
	await _skip_scene()
	player.invulnerable = 0.0
	player.take_damage(99)
	await _step(2)
	_check("The first checkpoint is not reached yet", world.state == world.State.FAILED and Campaign.checkpoint.is_empty())
	world.pause_menu._restart()
	await _arrived()
	_check("Restarting plays the opening again", world.phase == "ingress" and world.cutscene != null)
	await _skip_scene()
	player.position = world.RENDEZVOUS
	await _step(3)
	_shoot_down("targets")
	await _step(3)

	# The strike, lost with the wingman already gone.
	_lose("wingman")
	await _step(3)
	_check("Losing the wingman at the site only costs the optional objective", world.state == world.State.RUNNING and _state("wingman") == OBJECTIVE.State.FAILED)
	player.invulnerable = 0.0
	player.take_damage(99)
	await _step(2)
	world.pause_menu._retry()
	await _arrived()
	player.invulnerable = INF
	_check("Retrying the strike brings everything back", world.phase == "strike" and _count("surface") == 3 and Global.score == 2000 and world.is_open("wingman") and world.unit("wingman") != null)
	_lose("wingman")
	await _step(3)
	for id in SITE_UNITS:
		_lose(id)
	await _step(3)
	await _skip_scene()
	await _step(3)
	_check("Nobody replaces the wingman this time", world.phase == "escort" and world.unit("wingman") == null)

	# The escort, lost with the ace already down.
	_lose("sable")
	await _step(3)
	_lose("heron")
	await _step(3)
	_check("Losing Heron fails the mission", world.state == world.State.FAILED and world.failure_text == "HERON 1 WAS LOST" and world.hud.guarded.is_empty())
	world.pause_menu._retry()
	await _arrived()
	_check("Retrying the escort needs no scene", world.phase == "escort" and world.cutscene == null and world.unit("wingman") == null and Global.score == 2850)
	_check("Heron and the ace are back at full strength", world.unit("heron").health == world.HERON_HULL and world.unit("sable").health == world.SABLE_HULL and world.is_open("sable"))
	world.unit("heron").position = world.EXIT
	await _step(3)
	_check("The mission can still be won", world.state == world.State.COMPLETE and _state("sable") == OBJECTIVE.State.FAILED and _state("wingman") == OBJECTIVE.State.FAILED)


## Nobody helps or cheats. First an AI pilot flies the player's jet through the whole mission,
## retrying like a player would. Then the player does nothing while the ace hunts Heron.
func _flown() -> void:
	await _play("broken_wing")
	var tries := 1
	var visited := []
	var frames := 0
	var bot := _stand_in()
	while world.state != world.State.COMPLETE and tries < 6:
		if world.state == world.State.FAILED:
			tries += 1
			print("INFO lost in %s: %s" % [world.phase, world.failure_text])
			if Campaign.checkpoint.is_empty():
				world.pause_menu._restart()
			else:
				world.pause_menu._retry()
			await _arrived()
			bot = _stand_in()
		if not visited.has(world.phase):
			visited.append(world.phase)
		_fly_with(bot)
		await _step(1)
		frames += 1
	_check("An AI pilot wins the mission, on try %d" % tries, world.state == world.State.COMPLETE and visited == world._phases().keys())
	_check("It takes a few minutes: %s on the clock" % Campaign.clock(world.elapsed), world.elapsed > 120.0 and world.elapsed < 420.0)

	await _play("broken_wing", "ace")
	player.set_physics_process(false)
	player.position = Vector3(-5500, 3500, 3000)
	player.invulnerable = INF
	frames = 0
	while world.state == world.State.RUNNING and frames < 60 * 120:
		player.invulnerable = INF
		await _step(1)
		frames += 1
	_check("Without help, Heron is lost after %s" % Campaign.clock(frames / 60.0), world.failure_text == "HERON 1 WAS LOST")


## The example in the guide, exactly as written there.
func _guide() -> void:
	var guide := FileAccess.get_file_as_string("res://docs/MISSION_GUIDE.md")
	var folder := "user://milk_run_%d" % OS.get_process_id()
	DirAccess.make_dir_absolute(folder)
	_write(folder + "/milk_run.gd", guide.get_slice("```gdscript\n", 1).get_slice("```", 0))
	_write(folder + "/milk_run.tscn", FileAccess.get_file_as_string("res://scenes/missions/shakedown.tscn")
		.replace("res://scripts/missions/shakedown.gd", folder + "/milk_run.gd").replace('"shakedown"', '"milk_run"'))
	Campaign.missions.append({"id": "milk_run", "title": "MILK RUN", "scene": folder + "/milk_run.tscn", "briefing": ""})
	await _play("milk_run")
	_check("The example in the guide starts", world.phase == "meet" and world.mode_name == "MILK RUN")
	player.position = world.MEETING
	await _step(3)
	_check("It reaches its checkpoint", world.phase == "guard" and Campaign.checkpoint.phase == "guard" and _count("targets") == 2 and world.unit("transport").health == 18.0)
	await _step(60 * 5)
	_lose("transport")
	await _step(3)
	_check("It can be lost", world.failure_text == "THE TRANSPORT WAS LOST")
	world.pause_menu._retry()
	await _arrived()
	_shoot_down("targets")
	var frames := 0
	while world.state == world.State.RUNNING and frames < 60 * 90:
		player.invulnerable = INF
		await _step(1)
		frames += 1
	_check("It can be retried and won in %d s" % (frames / 60), world.state == world.State.COMPLETE)
	for file in ["milk_run.gd", "milk_run.tscn"]:
		DirAccess.remove_absolute(folder + "/" + file)
	DirAccess.remove_absolute(folder)


func _write(path: String, text: String) -> void:
	FileAccess.open(path, FileAccess.WRITE).store_string(text)


func _stand_in() -> PILOT:
	var bot := PILOT.new(PILOT.Difficulty.PILOT, player.aircraft_spec.id, world.terrain)
	bot._skill = bot._skill.duplicate()
	bot._skill.brake = 0.0 # No showing off.
	return bot


## Only a test may set "pilot" on the player's jet.
func _fly_with(bot: PILOT) -> void:
	player.pilot = null if world.cutscene else bot
	bot._act_in = INF
	var wanted: Node3D = null
	match world.phase:
		"ingress":
			if bot.order != PILOT.Order.FOLLOW_ROUTE:
				bot.follow_route([world.RENDEZVOUS])
			return
		"strike":
			for id in SITE_UNITS:
				wanted = wanted if wanted else world.unit(id)
		"escort":
			wanted = world.unit("sable")
	if wanted and bot.subject != wanted:
		bot.attack(wanted)
	elif wanted == null and bot.order != PILOT.Order.FREE:
		bot.go_free()
