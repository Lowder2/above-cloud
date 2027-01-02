extends Node
## Special weapons, the AoA limiter, and the pilots that came with them: Veteran and Devil.
## Run with --headless --fixed-fps 60 res://tests/specials.tscn.
## --level=VETERAN limits attackers, chase and ranks to one skill, so that they can run side by side.
## Add -- --part=input, limiter, path, weapons, rockets, bombs, ai, attackers, stunts, chase, far or ranks to run one part.

const PILOT := preload("res://scripts/ai/enemy_pilot.gd")
const STUNTS := preload("res://scripts/ai/stunts.gd")
const FLIGHT := preload("res://scenes/flight/free_flight.tscn")
const CATALOG := preload("res://scripts/player/aircraft_catalog.gd")
const SETUP := preload("res://scripts/world/endless_setup.gd")
const SECOND := 60
const DELTA := 1.0 / SECOND
const FIELD := Vector3(100, 0, 1550) # Flat high ground in the middle of the main island.
const TYPES := ["a10c", "f14a", "f15c", "f35a", "j20", "mig21bis", "mig29a", "typhoon"]
const WINGBREAKERS := ["f15c", "f35a", "j20", "mig29a", "typhoon"] # Nobody else, unless asked for.
const HELD := ["pitch_up", "pitch_down", "throttle_up", "throttle_down", "limiter_off", "fire_missile", "respawn"]

var world: Node3D
var player: CharacterBody3D
var battle: Node3D
var failures := 0
var levels: Array = PILOT.PROFILES.keys()


func _ready() -> void:
	_run.call_deferred()


func _check(label: String, success: bool) -> void:
	if not success:
		failures += 1
	print("PASS " if success else "FAIL ", label)


func _wants(part: String) -> bool:
	var args := Array(OS.get_cmdline_user_args())
	return not args.any(func(arg): return arg.begins_with("--part=")) or args.has("--part=" + part)


func _run() -> void:
	var start := 4711
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--seed="):
			start = argument.trim_prefix("--seed=").to_int()
		elif argument.begins_with("--level="):
			levels = [PILOT.Skill[argument.trim_prefix("--level=")]]
	seed(start)
	Settings.battlegrounds.free_flight = {} # The island stage of the campaign.
	Settings.selected_aircraft = "f35a"
	Settings.invert_pitch = false
	Settings.mouse_flight = false
	for part: Array in [["input", _inputs], ["limiter", _limiter], ["path", _path], ["weapons", _weapons], ["rockets", _rockets], ["bombs", _bombs], ["ai", _ai], ["attackers", _attackers], ["stunts", _stunts], ["chase", _chase], ["far", _far], ["ranks", _ranks]]:
		if _wants(part[0]):
			await _load()
			await part[1].call()
			_release()
	print("SPECIALS RESULT fail=", failures)
	get_tree().quit(1 if failures else 0)


func _load() -> void:
	if world:
		world.queue_free()
		await _step(2)
	world = FLIGHT.instantiate()
	add_child(world)
	player = world.jet
	battle = world.battle
	player.invulnerable = INF
	for balloon in get_tree().get_nodes_in_group("targets"):
		balloon.queue_free()
	await _step(2)


func _step(frames: int) -> void:
	for frame in frames:
		await get_tree().physics_frame


func _step_until(done: Callable, seconds: float) -> float:
	var frames := 0
	while not done.call() and frames < seconds * SECOND:
		await _step(1)
		frames += 1
	return frames / float(SECOND)


func _release() -> void:
	for action in HELD:
		Input.action_release(action)


func _place_player(at: Vector3, speed := 230.0, to := Vector3.FORWARD) -> void:
	player.global_transform = Transform3D(Basis.looking_at(to), at)
	player.speed = speed
	player.throttle = 0.5
	player.afterburner_level = 0.0
	player.aoa = 0.0
	player.limiter_off = false
	player.stalling = false
	player._limiter_ready = true
	player._pitch_vel = 0.0
	player._roll_vel = 0.0
	player._yaw_vel = 0.0
	player._update_velocity()


func _spawn(aircraft: String, from: Vector3, to: Vector3, hostile := true, level := PILOT.Skill.PILOT) -> CharacterBody3D:
	var jet: CharacterBody3D = world._spawn_ai(level, aircraft, Transform3D(Basis.looking_at(to - from), from), hostile)
	jet._update_velocity()
	return jet


## Something to shoot at that flies straight and never dies.
func _dummy(at: Vector3, heading := Vector3.FORWARD, speed := 200.0, hostile := true) -> CharacterBody3D:
	var jet := _spawn("f35a", at, at + heading, hostile, PILOT.Skill.NOVICE)
	jet.pilot.hold_fire = true
	jet.pilot.follow_route([at + heading * 60000.0 * 0.05], 200.0, speed)
	jet.max_health = 1000.0
	jet.speed = speed
	return jet


func _clear() -> void:
	battle.clear_missiles()
	for node in battle.jets.duplicate() + get_tree().get_nodes_in_group("surface") + get_tree().get_nodes_in_group("bombs") + get_tree().get_nodes_in_group("rockets"):
		node.queue_free()
	await _step(3)


func _press(event: InputEvent) -> void:
	event.pressed = true
	Input.parse_input_event(event)
	await _step(2)
	event = event.duplicate()
	event.pressed = false
	Input.parse_input_event(event)
	await _step(2)


# --- Parts ---

func _inputs() -> void:
	_check("X switches weapons and no longer moves the camera", InputMap.action_has_event("switch_weapon", Settings._btn(JOY_BUTTON_X)) and not InputMap.action_has_event("camera_toggle", Settings._btn(JOY_BUTTON_X)))
	_check("Select changes the camera", InputMap.action_has_event("camera_toggle", Settings._btn(JOY_BUTTON_BACK)))
	_check("The keyboard has both, and a key for the limiter", InputMap.action_has_event("switch_weapon", Settings._key(KEY_X)) and InputMap.action_has_event("camera_toggle", Settings._key(KEY_C)) and InputMap.action_has_event("limiter_off", Settings._key(KEY_V)))
	var taken := {}
	var clashes := []
	for action in InputMap.get_actions():
		if action.begins_with("ui_") or action == "respawn":
			continue
		for event in InputMap.action_get_events(action):
			var id := event.as_text()
			if taken.has(id) and event is InputEventKey:
				clashes.append("%s: %s and %s" % [id, taken[id], action])
			taken[id] = action
	_check("No key does two things %s" % [clashes], clashes.is_empty())
	_place_player(Vector3(0, 3000, 0))
	await _switching()
	var mode: int = player.camera_rig.mode
	await _press(Settings._btn(JOY_BUTTON_BACK))
	_check("Select switches between chase and cockpit in flight", player.camera_rig.mode != mode and not player.dead)
	mode = player.camera_rig.mode
	player.invulnerable = 0.0
	player.take_damage(1000.0)
	await _step(5)
	_check("The player is down", player.dead)
	await _press(Settings._btn(JOY_BUTTON_BACK))
	_check("After a crash the same button respawns and leaves the camera alone", not player.dead and player.camera_rig.mode == mode)
	_check("It flies on with standard missiles selected", not player.special_selected)


## One button fires whichever of the two is selected.
func _switching() -> void:
	var special: Node3D = player.special
	_check("A flight starts with standard missiles", not player.special_selected)
	_dummy(Vector3(0, 3000, -1500))
	await _step(SECOND * 2)
	_check("The special weapon does not look for targets until it is selected", special.marks.is_empty())
	var standard: int = player.launcher.ammo
	await _press(Settings._btn(JOY_BUTTON_B))
	_check("B fires a standard missile", player.launcher.ammo == standard - 1 and special.ammo == special.rules.rounds)
	await _press(Settings._btn(JOY_BUTTON_X))
	_check("X selects the special weapon and fires nothing", player.special_selected and special.ammo == special.rules.rounds and player.launcher.ammo == standard - 1)
	await _step_until(func(): return not special.locks().is_empty(), 4.0)
	await _press(Settings._btn(JOY_BUTTON_B))
	_check("Now B fires it, and no standard missile", special.ammo == special.rules.rounds - 1 and player.launcher.ammo == standard - 1)
	await _press(Settings._btn(JOY_BUTTON_X))
	_check("X again goes back, and its locks are gone", not player.special_selected and special.marks.is_empty())
	await _press(Settings._btn(JOY_BUTTON_B))
	_check("B fires a standard missile again", player.launcher.ammo == standard - 2 and special.ammo == special.rules.rounds - 1)
	await _press(Settings._key(KEY_X))
	_check("The X key switches too", player.special_selected)
	player.special_selected = false
	await _clear()


## Turn hard by 90 degrees, wings vertical, and measure it. Without the limiter, let go once the
## nose is there.
func _quarter_turn(limiter: bool) -> Dictionary:
	_place_player(Vector3(0, 5000, 0), player._corner_speed + 20.0)
	player.global_basis = player.global_basis.rotated(Vector3.FORWARD, PI * 0.5)
	var start: Vector3 = -player.global_basis.z
	Input.action_press("pitch_up")
	Input.action_press("limiter_off" if limiter else "throttle_down")
	var nose := 0.0
	var path := 0.0
	var time := 0.0
	while path == 0.0 and time < 8.0:
		await _step(1)
		time += DELTA
		if nose == 0.0 and start.angle_to(-player.global_basis.z) > PI * 0.5:
			nose = time
			if limiter:
				_release()
		if start.angle_to(player.course()) > PI * 0.5:
			path = time
	_release()
	return {"nose": nose, "path": path, "speed": player.speed}


func _limiter() -> void:
	var rates := {}
	for id: String in TYPES:
		rates[id] = CATALOG.get_by_id(id).flight_profile.post_stall
	_check("The J-20 swings its nose as fast as the MiG-29A", rates.j20 == rates.mig29a)
	_check("Five types can do a Wingbreak and no other: %s" % rates,
		CATALOG.get_all().all(func(entry): return CATALOG.can_wingbreak(entry.id) == (entry.id.get_slice("_", 0) in WINGBREAKERS)))
	_check("None of them is as quick as a master", rates.values().all(func(rate): return rate < CATALOG.POST_STALL_MASTER))
	_check("American jets are more modest than the Typhoon, the MiG-29A and the J-20",
		["f15c", "f35a"].all(func(id): return rates[id] < [rates.typhoon, rates.mig29a, rates.j20].min()))
	for id: String in WINGBREAKERS:
		player.apply_aircraft(id)
		var entry: float = player._corner_speed + 20.0
		var normal := await _quarter_turn(false)
		var post := await _quarter_turn(true)
		_check("%s turns 90 degrees from %d m/s. High-G: nose and path %.2f s, %d m/s left. Limiter off: nose %.2f s, path %.2f s, %d m/s left" % [id, entry, normal.path, normal.speed, post.nose, post.path, post.speed],
			post.nose > 0.0 and post.path > 0.0 and post.nose < normal.nose * 0.55 and post.path < normal.path * 0.9 and (entry - post.speed) / post.path > (entry - normal.speed) / normal.path)
	player.apply_aircraft("f35a")
	# The others cannot.
	for id: String in TYPES.filter(func(type): return type not in WINGBREAKERS):
		player.apply_aircraft(id)
		var turned := []
		var widest := 0.0
		for off in [false, true]:
			_place_player(Vector3(0, 5000, 0), player._corner_speed)
			if off:
				Input.action_press("limiter_off")
			Input.action_press("pitch_up")
			for i in SECOND:
				await _step(1)
				widest = maxf(widest, player.aoa)
			turned.append((-player.global_basis.z).angle_to(Vector3.FORWARD))
			_release()
		Input.action_press("throttle_up")
		Input.action_press("throttle_down")
		await _step(5)
		_check("%s cannot do it: %d degrees in a second, and %d with the button. Both triggers still brake" % [id, rad_to_deg(turned[0]), rad_to_deg(turned[1])],
			widest == 0.0 and absf(turned[0] - turned[1]) < 0.01 and not player.limiter_off and player._brake > 0.5)
		_release()
		var devil := _spawn(id, Vector3(0, 3500, 0), Vector3(0, 3500, -100), true, PILOT.Skill.DEVIL)
		_check("  and no Devil flies it, but an Ace", devil.pilot.skill == PILOT.Skill.ACE and devil.pilot.stunts == null)
		await _clear()
	player.apply_aircraft("f35a")
	# Without the button, nothing has changed.
	_place_player(Vector3(0, 5000, 0))
	Input.action_press("pitch_up")
	await _step(SECOND)
	_check("With the limiter on, the nose never leaves the path", player.aoa == 0.0 and (-player.global_basis.z).angle_to(player.course()) == 0.0)
	_release()
	# Only a pull swings the nose.
	for id: String in TYPES:
		player.apply_aircraft(id)
		for action: String in ["pitch_down", "yaw_left"]:
			var turned := []
			var widest := 0.0
			for off in [false, true]:
				_place_player(Vector3(0, 5000, 0), player._corner_speed)
				if off:
					Input.action_press("limiter_off")
				Input.action_press(action)
				await _step(SECOND)
				turned.append((-player.global_basis.z).angle_to(Vector3.FORWARD))
				widest = maxf(widest, player.aoa)
				_release()
				Input.action_release(action)
			_check("%s, %s for a second: %d degrees, and %d without the limiter, %d off the path" % [id, action, rad_to_deg(turned[0]), rad_to_deg(turned[1]), rad_to_deg(widest)], turned[1] < turned[0] * 1.35 and widest < 0.15)
	player.apply_aircraft("f35a")
	# Both triggers.
	_place_player(Vector3(0, 5000, 0))
	Input.action_press("throttle_up")
	Input.action_press("throttle_down")
	await _step(5)
	_check("Throttle and airbrake together turn it off, and do not brake", player.limiter_off and player._brake == 0.0)
	Input.action_release("throttle_down")
	await _step(2)
	_check("Letting go turns it back on", not player.limiter_off)
	_release()
	# Held for too long.
	_place_player(Vector3(0, 5000, 0), 200.0)
	Input.action_press("limiter_off")
	Input.action_press("pitch_up")
	var held := await _step_until(func(): return not player.limiter_off and player.speed < 100.0, 12.0)
	_check("Held on, it runs out of speed after %.1f s and %d m/s, and stalls" % [held, player.speed], held > 1.5 and held < 8.0 and player.speed < player._stall_speed)
	Input.action_release("pitch_up")
	await _step(3)
	_check("It cannot be turned off in the stall", player.stalling and not player.limiter_off)
	Input.action_release("limiter_off")
	Input.action_press("throttle_up")
	var back := await _step_until(func(): return not player.stalling and player.aoa == 0.0, 10.0)
	_check("It recovers within %.1f s, %d m lower" % [back, 5000.0 - player.global_position.y], back < 6.0 and not player.dead)
	_release()


## A cobra and a full flip by hand.
func _path() -> void:
	_place_player(Vector3(0, 5000, 0), 220.0)
	var start := player.global_position
	Input.action_press("limiter_off")
	Input.action_press("pitch_up")
	await _step_until(func(): return player.aoa > 1.45, 3.0)
	Input.action_release("pitch_up")
	Input.action_press("pitch_down")
	var steepest := 0.0
	var moved := 0.0
	while moved < 4.0 and player.pitch_aoa() > 0.15:
		await _step(1)
		moved += DELTA
		steepest = maxf(steepest, player.aoa)
	var lowest := 0.0
	for i in SECOND / 2:
		await _step(1)
		lowest = minf(lowest, player.pitch_aoa())
	_release()
	Input.action_press("throttle_up")
	await _step(SECOND)
	_release()
	var rise := player.global_position.y - start.y
	_check("A cobra by hand: nose at %d degrees and back after %.1f s, %d m higher, at %d m/s" % [rad_to_deg(steepest), moved, rise, player.speed], steepest > 1.5 and moved < 2.5 and absf(rise) < 260.0 and player.speed < 190.0)
	_check("Pushing on, the nose stops at the path, %d degrees below it" % -rad_to_deg(lowest), lowest > -0.15)
	_check("It flies on in the same direction, %d degrees off" % rad_to_deg(player.course().angle_to(Vector3.FORWARD)), player.course().dot(Vector3.FORWARD) > 0.8 and player.aoa == 0.0)
	# What others predict of it has to follow the path, not the nose.
	_place_player(Vector3(0, 5000, 0), 220.0)
	Input.action_press("limiter_off")
	Input.action_press("pitch_up")
	await _step(40)
	var ahead: Vector3 = player.global_position + player.path_ahead(0.25)
	await _step(15)
	_check("Its path can be predicted: %.1f m off after a quarter second" % ahead.distance_to(player.global_position), ahead.distance_to(player.global_position) < 6.0)
	_release()


## The doors of the J-20 open for each kind of missile, and close again. In degrees.
func _bay() -> void:
	player.apply_aircraft("j20")
	_place_player(Vector3(0, 5000, 7000), 230.0)
	var door := func(part: String) -> float:
		var model: Node3D = player.model
		var turn: Basis = model._rests[part].basis.inverse() * model._parts[part].basis
		return rad_to_deg(atan2(turn.y.z, turn.y.y))
	_dummy(Vector3(0, 5000, 5200))
	for special in [false, true]:
		player.special_selected = special
		if special:
			await _step_until(func(): return not player.special.locks().is_empty(), 4.0)
		var closed: float = door.call("bay_main_r")
		Input.action_press("fire_missile")
		await _step(2)
		Input.action_release("fire_missile")
		await _step(12)
		var open := [door.call("bay_main_l"), door.call("bay_main_r")]
		await _step(SECOND * 2)
		_check("The bay of a J-20 opens for %s: %d and %d degrees, and closes again" % [player.special.rules.name if special else "a standard missile", open[0], open[1]],
			absf(closed) < 0.1 and open[0] < -80.0 and open[1] > 80.0 and absf(door.call("bay_main_l")) < 0.1 and absf(door.call("bay_main_r")) < 0.1)
	await _clear()


func _weapons() -> void:
	var codes := {}
	for id: String in TYPES:
		player.apply_aircraft(id)
		codes[player.special.rules.code] = true
		var own := CATALOG.get_by_id(id)
		_check("%s carries the %s (%s), %d rounds" % [own.short_name, player.special.rules.name, player.special.rules.code, player.special.ammo], player.special.rules.name != "" and player.special.ammo > 0)
	_check("All are different, except that the F-35A and the J-20 both bring a 4AAM", codes.size() == TYPES.size() - 1 and CATALOG.special(CATALOG.get_by_id("j20")).code == "4AAM")
	_check("Another paint scheme has the same", CATALOG.special(CATALOG.get_by_id("f14a_sundown")).code == "LAAM")
	for row: Array in [["f35a", 1800.0, 4], ["j20", 1800.0, 4], ["f14a", 7500.0, 2], ["f15c", 3800.0, 1], ["mig29a", 1300.0, 1], ["typhoon", 4200.0, 1]]:
		player.apply_aircraft(row[0])
		_place_player(Vector3(0, 5000, 7000), 230.0)
		var special: Node3D = player.special
		player.special_selected = true
		Input.action_press("fire_missile")
		await _step(3)
		Input.action_release("fire_missile")
		_check("%s: without a lock nothing leaves, and the HUD says so" % special.rules.code, special.ammo == special.rules.rounds and special.refusal == "NO LOCK" and get_tree().get_nodes_in_group("missiles").is_empty())
		var prey := []
		for i in 5:
			prey.append(_dummy(Vector3((i - 2) * 90.0, 5000 + i * 10, 7000 - row[1])))
		await _step_until(func(): return special.locks().size() >= row[2], 4.0)
		_check("%s locks %d of 5 targets at %d m" % [special.rules.code, special.locks().size(), row[1]], special.locks().size() == row[2])
		Input.action_press("fire_missile")
		await _step(3)
		Input.action_release("fire_missile")
		await _step(SECOND)
		var flying := get_tree().get_nodes_in_group("missiles")
		var chased := {}
		for missile in flying:
			if missile.target:
				chased[missile.target] = true
		_check("%s fires %d, each at a target of its own" % [special.rules.code, flying.size()], flying.size() == row[2] and chased.size() == row[2] and special.ammo == special.rules.rounds - row[2])
		await _step_until(func(): return get_tree().get_nodes_in_group("missiles").is_empty(), 15.0)
		var hits: int = prey.filter(func(jet): return jet.health < jet.max_health).size()
		var damage: float = prey.map(func(jet): return jet.max_health - jet.health).max()
		_check("%s: %d of %d strike jets that fly straight, for %.1f damage" % [special.rules.code, hits, row[2], damage], hits >= row[2] and is_equal_approx(damage, special.rules.damage))
		await _clear()
	await _bay()
	# The Sparrow needs the nose on the target.
	player.apply_aircraft("f15c")
	_check("Another aircraft starts with standard missiles", not player.special_selected)
	player.special_selected = true
	_place_player(Vector3(0, 5000, 7000), 230.0)
	var target := _dummy(Vector3(0, 5000, 3000))
	await _step_until(func(): return not player.special.locks().is_empty(), 3.0)
	Input.action_press("fire_missile")
	await _step(2)
	Input.action_release("fire_missile")
	await _step(20)
	_check("A Sparrow in the air asks to hold the target", player.special.is_guiding())
	target.global_position += Vector3(900, 0, 0)
	player.set_physics_process(false)
	player.global_basis = Basis.looking_at(Vector3.LEFT)
	await _step_until(func(): return get_tree().get_nodes_in_group("missiles").is_empty(), 12.0)
	_check("Turned away from the target, it misses", target.health == target.max_health)
	player.set_physics_process(true)
	await _clear()
	# Reloading and rearming.
	player.apply_aircraft("typhoon")
	player.special_selected = true
	player.special._reloads.fill(3.0)
	Input.action_press("fire_missile")
	await _step(3)
	Input.action_release("fire_missile")
	_check("Empty rails refuse", player.special.refusal == "RELOADING" and not player.special.can_fire())
	player.special.ammo = 0
	player.repair_and_rearm()
	_check("Rearming fills the stock and the rails", player.special.ammo == player.special.rules.rounds and player.special.can_fire())


func _rockets() -> void:
	player.apply_aircraft("mig21bis")
	player.special_selected = true
	_place_player(Vector3(0, 5000, 3000), 200.0)
	var prey := _dummy(Vector3(0, 5000, 2200))
	await _step(10)
	Input.action_press("fire_missile")
	await _step(2)
	Input.action_release("fire_missile")
	await _step_until(func(): return player.special.ammo == 464, 2.0)
	_check("One press fires 16 rockets", player.special.ammo == 464 and not player.special.can_fire())
	await _step(SECOND * 2)
	var harm: float = prey.max_health - prey.health
	_check("Fired from behind they do %.1f damage" % harm, harm >= 6.0)
	await _clear()
	var tank: Node3D = world._spawn_surface("tank", FIELD, 0.0, true)
	var from := FIELD + Vector3(0, 700, 1100)
	_place_player(from, 180.0, tank.aim_point() - from)
	await _step_until(func(): return player.special.can_fire(), 8.0)
	_place_player(from, 180.0, tank.aim_point() - from)
	Input.action_press("fire_missile")
	await _step(2)
	Input.action_release("fire_missile")
	await _step(SECOND * 2)
	_check("A salvo destroys a tank", tank.dead)
	player.global_position = Vector3(0, 6000, 0)
	await _clear()


func _bombs() -> void:
	player.apply_aircraft("a10c")
	player.special_selected = true
	var tank: Node3D = world._spawn_surface("tank", FIELD, 0.0, true)
	_place_player(FIELD + Vector3(0, 700, 2600), 170.0)
	await _step_until(func(): return player.special.impact_point().z < FIELD.z + 20.0, 20.0)
	var predicted: Vector3 = player.special.impact_point()
	Input.action_press("fire_missile")
	await _step(2)
	Input.action_release("fire_missile")
	var bombs := {}
	var nearest := INF
	for i in SECOND * 20:
		await _step(1)
		for bomb in get_tree().get_nodes_in_group("bombs"):
			bombs[bomb.get_instance_id()] = true
			nearest = minf(nearest, bomb.global_position.distance_to(predicted))
	_check("One press drops a single bomb, and the next is ready", bombs.size() == 1 and player.special.ammo == player.special.rules.rounds - 1)
	_check("It lands %.1f m from the mark" % nearest, nearest < 12.0)
	_check("It destroys the tank", tank.dead)
	await _clear()


## AI jets leave their special weapons alone, except for bombs.
func _ai() -> void:
	for id: String in TYPES:
		var jet := _spawn(id, Vector3(0, 4000, 0), Vector3(0, 4000, -100))
		_check("An AI %s has %s" % [id, "its bombs" if jet.special else "no special weapon"], (jet.special != null) == (id == "a10c"))
	await _clear()
	var bomber := _spawn("b29", Vector3(0, 4000, 0), Vector3(0, 4000, -100))
	var striker := _spawn("a10c", Vector3(0, 4500, 0), Vector3(0, 4500, -100))
	_check("An AI pilot drops four bombs at a time", striker.special.salvo == 4)
	_check("A B-29 keeps its own bomb bay, and its limiter", bomber.special == null and bomber._post_stall == 0.0)
	await _clear()
	# In a fight against other jets an A-10 keeps its bombs.
	var attacker := _spawn("a10c", Vector3(0, 3000, 2000), Vector3(0, 3000, 0), true, PILOT.Skill.ACE)
	_dummy(Vector3(0, 3000, 0), Vector3.FORWARD, 150.0, false)
	var rounds := [0]
	attacker.special.fired.connect(func(_left): rounds[0] += 1)
	await _step(SECOND * 20)
	_check("An A-10 never bombs a jet", rounds[0] == 0 and attacker.targeting.tracked != null)
	await _clear()


func _attackers() -> void:
	player.global_position = Vector3(0, 6000, 6500)
	for level: int in levels.filter(func(one): return one <= PILOT.best_for("a10c")):
		await _bomb_runs(level, false)
	if levels.has(PILOT.Skill.ACE):
		player.global_position = Vector3(0, 6000, 30000)
		await _fill_sky()
		await _bomb_runs(PILOT.Skill.ACE, true)


## Enough jets around the player that any other one is only simulated.
func _fill_sky() -> void:
	for i in 40:
		var at := player.global_position + Vector3(i * 30.0 - 600, 300, -400)
		var jet := _spawn("f35a", at, at + Vector3.FORWARD, false, PILOT.Skill.NOVICE)
		jet.pilot.hold_fire = true
		jet.pilot.follow_route([player.global_position, player.global_position + Vector3(1000, 0, 1000)], 300.0, 0.0, true)


func _bomb_runs(level: int, distant: bool) -> void:
	var depot: Node3D = world._spawn_surface("depot", FIELD, 0.0, false)
	depot.max_health = 2000.0
	var jet := _spawn("a10c", FIELD + Vector3(0, 900, -3500), FIELD + Vector3(0, 900, 0), true, level)
	var drops := [0]
	jet.special.fired.connect(func(_left): drops[0] += 1)
	var near := 0
	var seen := {}
	var far_ticks := 0
	var ground: float = battle.terrain.surface_height(FIELD.x, FIELD.z)
	for i in SECOND * 60:
		await _step(1)
		far_ticks += int(not jet.detailed)
		for bomb in get_tree().get_nodes_in_group("bombs"):
			if bomb.global_position.y < ground + 25.0 and not seen.has(bomb.get_instance_id()):
				seen[bomb.get_instance_id()] = true
				near += int(Vector2(bomb.global_position.x - FIELD.x, bomb.global_position.z - FIELD.z).length() < 90.0)
	_check("%s %s dropped %d bombs in a minute, %d of %d close to the target" % ["Distant" if distant else "Complete", PILOT.Skill.find_key(level), drops[0], near, seen.size()],
		drops[0] >= 4 and near >= seen.size() * 0.7 and not jet.dead and (far_ticks > SECOND * 50) == distant)
	await _clear()


## Each maneuver by itself, watched from outside.
func _stunts() -> void:
	player.global_position = Vector3(0, 6000, 6500)
	# "master" is an F-35A with the quickest nose the catalog allows for.
	for id: String in WINGBREAKERS + ["master"]:
		for move: int in [STUNTS.Move.COBRA, STUNTS.Move.KULBIT, STUNTS.Move.J_TURN, STUNTS.Move.HOOK]:
			var jet := _spawn(id if id != "master" else "f35a", Vector3(0, 3500, 0), Vector3(0, 3500, -100), true, PILOT.Skill.DEVIL)
			if id == "master":
				jet.aircraft_spec = jet.aircraft_spec.duplicate(true)
				jet.aircraft_spec.flight_profile.post_stall = CATALOG.POST_STALL_MASTER
				jet._post_stall = CATALOG.POST_STALL_MASTER
			jet.speed = 220.0
			jet._update_velocity()
			var at := {STUNTS.Move.COBRA: Vector3(20, 0, 400), STUNTS.Move.KULBIT: Vector3(0, 0, 400), STUNTS.Move.J_TURN: Vector3(100, 0, 1200), STUNTS.Move.HOOK: Vector3(600, 0, -150)}
			var prey := _dummy(Vector3(0, 3500, 0) + at[move], Vector3.FORWARD if move != STUNTS.Move.J_TURN else Vector3.BACK, 190.0, false)
			jet.targeting.track(prey)
			jet.pilot._stunt_in = 1000.0
			await _step(12)
			jet.pilot.act = PILOT.Act.NONE
			jet.pilot.stunts.begin(move)
			var start: Vector3 = jet.course()
			var height := jet.global_position.y
			var entry: float = jet.speed
			var steepest := 0.0
			var spun := 0.0
			var least := INF
			var aimed := INF
			var time := 0.0
			while time < 8.0 and jet.pilot.stunts.move != STUNTS.Move.NONE:
				await _step(1)
				time += DELTA
				steepest = maxf(steepest, jet.aoa)
				spun += jet.turn_rates().x * DELTA
				least = minf(least, jet.speed)
				aimed = minf(aimed, (-jet.global_basis.z).angle_to(prey.global_position - jet.global_position))
			if move == STUNTS.Move.J_TURN:
				await _step(SECOND) # The path follows the nose around.
			var turned := start.angle_to(jet.course())
			var title := "%s %s: %.1f s, nose %d deg off the path, pitched %d deg, path turned %d deg, %d to %d m/s, %+d m, nose to target %d deg" % [id, STUNTS.Move.find_key(move), time, rad_to_deg(steepest), rad_to_deg(spun), rad_to_deg(turned), entry, least, jet.global_position.y - height, rad_to_deg(aimed)]
			var good: bool = time < 6.0 and not jet.dead and absf(jet.global_position.y - height) < 420.0
			match move:
				STUNTS.Move.COBRA:
					good = good and steepest > 1.55 and steepest < 2.6 and turned < 0.9 and least < entry * 0.8
				STUNTS.Move.KULBIT:
					good = good and steepest > 2.6 and spun > TAU * 0.85 and turned < 0.9 and least < entry * 0.75
				STUNTS.Move.J_TURN:
					good = good and aimed < 0.3 and turned > 1.4
				STUNTS.Move.HOOK:
					good = good and aimed < 0.15 and steepest > 0.5
			_check(title, good)
			await _clear()


## Left to itself, a Devil uses all of it. Nobody else does.
func _chase() -> void:
	player.global_position = Vector3(0, 9000, 6500)
	for level: int in levels:
		var pairs := []
		for side in 6:
			var spot := Vector3(-2600 + (side % 3) * 2600, 3500, -2600 + (side / 3) * 4200)
			var jet := _spawn((WINGBREAKERS + ["f35a"])[side], spot, spot + Vector3.FORWARD, true, level)
			var rival := _spawn("f35a", spot + Vector3(0, 0, 700), spot, false, PILOT.Skill.ACE)
			for one in [jet, rival]:
				one.max_health = 2000.0
			jet.pilot.attack(rival)
			rival.pilot.attack(jet)
			pairs.append([jet, rival])
		var broken := 0
		var pushed := 0.0
		for i in SECOND * 45:
			await _step(1)
			for pair: Array in pairs:
				broken += int(is_instance_valid(pair[0]) and pair[0].aoa > 0.0)
				if is_instance_valid(pair[0]) and pair[0].limiter_off and pair[0].pitch_aoa() < -0.1 and pair[0].pitch_aoa() > -PI * 0.5:
					pushed = maxf(pushed, -pair[0].turn_rates().x)
		var flown := {}
		for pair: Array in pairs:
			if is_instance_valid(pair[0]) and pair[0].pilot.stunts:
				for move: int in pair[0].pilot.stunts.flown:
					var title: String = STUNTS.Move.find_key(move)
					flown[title] = flown.get(title, 0) + pair[0].pilot.stunts.flown[move]
		_check("All six jets of a %s stay in the air" % PILOT.Skill.find_key(level), pairs.all(func(pair): return is_instance_valid(pair[0]) and not pair[0].dead))
		if level == PILOT.Skill.DEVIL:
			_check("Six Devils flew all four maneuvers in 45 s: %s" % flown, flown.size() == 4)
			_check("None of them throws its nose down below its path: %d deg/s at most" % rad_to_deg(pushed), pushed < 0.6)
		else:
			_check("%s never turns the limiter off" % PILOT.Skill.find_key(level), broken == 0)
		await _clear()


## Distant jets run the same flight model in longer steps.
func _far() -> void:
	player.global_position = Vector3(0, 6000, 6500)
	await _fill_sky()
	var jet := _spawn("mig29a", Vector3(0, 3500, 0), Vector3(0, 3500, -100), true, PILOT.Skill.DEVIL)
	var prey := _dummy(Vector3(0, 3500, 400), Vector3.FORWARD, 190.0, false)
	jet.speed = 220.0
	await _step(10)
	jet.targeting.track(prey)
	jet.pilot._stunt_in = 1000.0
	await _step(6)
	jet.pilot.act = PILOT.Act.NONE
	jet.pilot.stunts.begin(STUNTS.Move.KULBIT)
	var steepest := 0.0
	var time := 0.0
	while time < 8.0 and jet.pilot.stunts.move != STUNTS.Move.NONE:
		await _step(1)
		time += DELTA
		steepest = maxf(steepest, jet.aoa)
	_check("A distant jet flips as well: %d degrees in %.1f s, at %d m/s" % [rad_to_deg(steepest), time, jet.speed], not jet.detailed and steepest > 2.4 and time < 6.0 and not jet.dead)
	jet.keep_detailed = true
	await _step(SECOND)
	_check("It comes close again in one piece", jet.detailed and is_instance_valid(jet) and not jet.dead and is_finite(jet.speed))
	await _clear()


## Who wins when two of them meet, in the same aircraft and from equal positions.
func _ranks() -> void:
	player.global_position = Vector3(0, 9000, 6500)
	var ranks: Array = PILOT.PROFILES.keys()
	_check("Veteran stands between Pilot and Ace, and Devil above them", ranks == [PILOT.Skill.NOVICE, PILOT.Skill.PILOT, PILOT.Skill.VETERAN, PILOT.Skill.ACE, PILOT.Skill.DEVIL] and PILOT.Skill.VETERAN > PILOT.Skill.PILOT and PILOT.Skill.DEVIL > PILOT.Skill.ACE)
	_check("Endless Dogfight offers both by name", SETUP.skills(true).get("VETERAN") == "Veteran" and SETUP.skills(false).get("DEVIL") == "Devil")
	var rising := true
	for key in ["threat", "evade", "lead", "gun_range", "burst"]:
		for i in range(1, ranks.size()):
			rising = rising and PILOT.PROFILES[ranks[i]][key] > PILOT.PROFILES[ranks[i - 1]][key]
	for key in ["reaction", "missile_delay", "salvo_gap", "gun_pause", "ally_priority", "break_time"]:
		for i in range(1, ranks.size()):
			rising = rising and PILOT.PROFILES[ranks[i]][key] < PILOT.PROFILES[ranks[i - 1]][key]
	_check("Every rank is better than the last in all that matters", rising)
	for pair: Array in [[PILOT.Skill.VETERAN, PILOT.Skill.PILOT], [PILOT.Skill.ACE, PILOT.Skill.VETERAN], [PILOT.Skill.DEVIL, PILOT.Skill.ACE]]:
		if levels.has(pair[0]):
			await _duels(pair[0], pair[1])


## Eight duels at once, far apart, several times over. Counts the damage each rank does.
func _duels(better: int, worse: int) -> void:
	var dealt := 0.0
	var taken := 0.0
	for flight in 3:
		var pairs := []
		for i in 8:
			var spot := Vector3(-3500.0 + (i % 4) * 2300.0, 3000.0 + (i % 2) * 1500.0, -3500.0 + (i / 4) * 6000.0)
			var id: String = ["f35a", "f15c", "mig29a", "typhoon"][i % 4]
			var one := _spawn(id, spot + Vector3(0, 0, 900), spot, i % 2 == 0, better)
			var two := _spawn(id, spot - Vector3(0, 0, 900), spot, i % 2 == 1, worse)
			for jet in [one, two]:
				jet.max_health = 5000.0
				jet.pilot.breaks_off = false
			one.pilot.attack(two)
			two.pilot.attack(one)
			pairs.append([one, two])
		await _step(SECOND * 60)
		for pair: Array in pairs:
			for side in 2:
				if is_instance_valid(pair[side]):
					if side == 0:
						taken += 5000.0 - pair[side].health
					else:
						dealt += 5000.0 - pair[side].health
		await _clear()
	# A Devil is only about a tenth better than an Ace, which takes a dozen seeds to show.
	var least := 0.5 if better == PILOT.Skill.DEVIL else 1.0
	_check("%s against %s: %.0f damage dealt and %.0f taken, %.0f%%" % [PILOT.Skill.find_key(better), PILOT.Skill.find_key(worse), dealt, taken, 100.0 * dealt / maxf(taken, 1.0)], dealt > taken * least)
