extends Node
## Run with --headless --fixed-fps 60 res://tests/orders.tscn.
## Add -- --part=route, tower, dodge, formation, escort, attack or limits to run one part.
## Every order is flown by all six airframes, each as a complete and as a distant jet.

const PILOT := preload("res://scripts/ai/enemy_pilot.gd")
const FLIGHT := preload("res://scenes/flight/free_flight.tscn")
const STRAIT := preload("res://tests/stages/strait.tscn")
const AIRFRAMES := ["f14a", "f15c", "f35a", "mig21bis", "mig29a", "typhoon"]
const SECOND := 60

var world: Node3D
var player: CharacterBody3D
var battle: Node3D
var failures := 0
var crew: Array[Seat] = []


## One jet under orders and what it did.
class Seat:
	var jet: CharacterBody3D
	var title: String
	var ended := [] # Orders that finished by themselves.
	var modes := {}
	var acted := false
	var shots := 0
	var lowest := INF # Least height above the ground.
	var visited := 0
	var fought := {} # Names of everything it tracked.

	func flying() -> bool:
		return is_instance_valid(jet) and not jet.dead


func _ready() -> void:
	_run.call_deferred()


func _check(label: String, success: bool) -> void:
	if not success:
		failures += 1
	print("PASS " if success else "FAIL ", label)


## Check every seat and name the ones that fail.
func _check_all(label: String, test: Callable) -> void:
	var failed := crew.filter(func(seat): return not (seat.flying() and test.call(seat))).map(func(seat): return seat.title)
	_check(label + ("" if failed.is_empty() else "  NOT: " + ", ".join(failed)), not crew.is_empty() and failed.is_empty())


func _wants(part: String) -> bool:
	var args := OS.get_cmdline_user_args()
	return args.is_empty() or args.has("--part=" + part)


func _run() -> void:
	seed(3303)
	Settings.selected_aircraft = "f35a" # The saved choice would change the fights.
	Settings.battlegrounds.free_flight = {} # The island stage of the campaign.
	for part: Array in [["route", _route], ["tower", _tower], ["dodge", _dodge], ["formation", _formation],
			["escort", _escort], ["attack", _attack], ["limits", _limits]]:
		if _wants(part[0]):
			await _load(STRAIT if part[0] == "tower" else FLIGHT)
			await part[1].call()
	print("ORDERS RESULT fail=", failures)
	get_tree().quit(1 if failures else 0)


func _load(scene: PackedScene) -> void:
	if world:
		world.queue_free()
		await get_tree().physics_frame
		await get_tree().physics_frame
	world = scene.instantiate()
	add_child(world)
	player = world.jet
	battle = world.battle
	player.set_physics_process(false)
	player.invulnerable = INF
	# Stepped here instead, because a small battle would make distant jets complete.
	battle.set_physics_process(false)


func _step(frames: int) -> void:
	for frame in frames:
		await get_tree().physics_frame
		battle.now += 1.0 / 60.0
		battle._tick += 1
		battle._step_far()
		battle._step_missiles()
		for seat in crew:
			_watch(seat)


func _watch(seat: Seat) -> void:
	if not seat.flying():
		return
	var jet := seat.jet
	var spot: Vector3 = jet.current_position()
	seat.modes[jet.pilot.mode] = true
	seat.acted = seat.acted or jet.pilot.act != PILOT.Act.NONE
	seat.shots += int(jet.fire_gun or jet.fire_missile)
	seat.lowest = minf(seat.lowest, spot.y - maxf(world.terrain.clearance_height(spot.x, spot.z), 0.0))
	if is_instance_valid(jet.targeting.tracked):
		seat.fought[String(jet.targeting.tracked.name)] = true


func _spawn(aircraft: String, pose: Transform3D, distant := false, hostile := false, level := PILOT.Difficulty.PILOT) -> CharacterBody3D:
	var jet: CharacterBody3D = world._spawn_ai(level, aircraft, pose, hostile)
	jet._update_velocity()
	if distant:
		battle._swap(jet)
	return jet


## All airframes, complete and distant, in the same place. Jets do not collide.
func _muster(pose: Transform3D, hostile := false, level := PILOT.Difficulty.PILOT) -> void:
	for aircraft: String in AIRFRAMES:
		for distant in [false, true]:
			var seat := Seat.new()
			seat.jet = _spawn(aircraft, pose, distant, hostile, level)
			seat.title = ("distant " if distant else "complete ") + aircraft
			var ended := seat.ended
			seat.jet.pilot.order_finished.connect(func(order): ended.append(order))
			crew.append(seat)


func _dismiss() -> void:
	for seat in crew:
		if is_instance_valid(seat.jet):
			seat.jet.queue_free()
	crew.clear()
	await _step(2)


func _facing(from: Vector3, to: Vector3) -> Transform3D:
	return Transform3D(Basis.looking_at(to - from), from)


func _all_ended() -> bool:
	return crew.all(func(seat): return not seat.flying() or not seat.ended.is_empty())


func _step_until(done: Callable, seconds: int) -> float:
	var frames := 0
	while not done.call() and frames < seconds * SECOND:
		await _step(6)
		frames += 6
	return frames / 60.0


# --- Parts ---

func _summit() -> Vector3:
	var best := Vector3.ZERO
	for x in range(-4000, 4001, 100):
		for z in range(-4000, 4001, 100):
			var height: float = world.terrain.sample_height(x, z)
			if height > best.y:
				best = Vector3(x, height, z)
	return best


func _route() -> void:
	var peak := _summit()
	print("INFO highest ground %d m at %s" % [peak.y, peak])
	for level in [PILOT.Difficulty.NOVICE, PILOT.Difficulty.PILOT, PILOT.Difficulty.ACE]:
		# The points are low on both sides of the highest hill, with a sharp turn after it.
		var south := peak + Vector3(0, 60 - peak.y, 1700)
		var points: Array[Vector3] = [peak + Vector3(0, 60 - peak.y, -1500), peak + Vector3(1500, 60 - peak.y, -600), south]
		_muster(_facing(south + Vector3(0, 300, 900), peak + Vector3(0, 360 - peak.y, 0)), false, level)
		for seat in crew:
			seat.jet.pilot.follow_route(points)
		var tier: String = PILOT.Difficulty.keys()[level]
		var time := await _step_until(_all_ended, 90)
		print("INFO %s route took %.0f s, lowest pass %d m" % [tier, time, crew.map(func(seat): return seat.lowest).min()])
		_check_all("%s flies the whole route and signals once" % tier, func(seat): return seat.ended == [PILOT.Order.FOLLOW_ROUTE])
		_check_all("%s stays clear of the hill" % tier, func(seat): return seat.lowest > 60.0)
		_check_all("%s flies no preset moves on the way" % tier, func(seat): return not seat.modes.has(PILOT.Mode.SHOW))
		_check_all("%s is free afterwards" % tier, func(seat): return seat.jet.pilot.order == PILOT.Order.FREE)
		await _dismiss()

	# A loop with a set speed, next to an enemy that must be left alone.
	var bandit := _spawn("mig21bis", _facing(Vector3(600, 1500, 0), Vector3(0, 1500, 0)), false, true)
	bandit.set_physics_process(false)
	_muster(_facing(Vector3(0, 1500, 2000), Vector3(0, 1500, 0)))
	var loop: Array[Vector3] = [Vector3(0, 1500, -1000), Vector3(-2000, 1500, -1000), Vector3(-2000, 1500, 1000), Vector3(0, 1500, 1000)]
	for seat in crew:
		seat.jet.pilot.follow_route(loop, 300.0, 230.0, true)
	var laps := {}
	var last := {}
	for i in 900:
		await _step(6)
		for seat in crew:
			var leg: int = seat.jet.pilot._leg
			if leg < last.get(seat, 0):
				laps[seat] = laps.get(seat, 0) + 1
			last[seat] = leg
		if crew.all(func(seat): return laps.get(seat, 0) >= 2):
			break
	_check_all("Loops go around again without finishing", func(seat): return laps.get(seat, 0) >= 2 and seat.ended.is_empty())
	_check_all("A route ignores enemies", func(seat): return seat.shots == 0 and seat.fought.is_empty())
	var fastest := {}
	for i in 60:
		await _step(6)
		for seat in crew:
			fastest[seat] = maxf(fastest.get(seat, 0.0), seat.jet.speed)
	_check_all("Routes keep the set speed: %s" % str(fastest.values().map(roundi)), func(seat): return absf(fastest[seat] - 230.0) < 35.0)
	# Switching between complete and distant keeps the order.
	for seat in crew:
		battle._swap(seat.jet)
	await _step(SECOND)
	_check_all("Orders survive a change of detail", func(seat): return seat.jet.pilot.order == PILOT.Order.FOLLOW_ROUTE and seat.jet.pilot.mode == PILOT.Mode.ORDER)
	bandit.queue_free()
	await _dismiss()


## A solid tower 310 m high stands on the course.
func _tower() -> void:
	for level in [PILOT.Difficulty.NOVICE, PILOT.Difficulty.PILOT]:
		_muster(Transform3D(Basis.IDENTITY, Vector3(0, 280, 2600)), false, level)
		for seat in crew:
			seat.jet.pilot.follow_route([Vector3(0, 60, -1800)])
		await _step_until(_all_ended, 40)
		_check_all("%s clears a tower on the route" % PILOT.Difficulty.keys()[level], func(seat): return seat.ended.size() == 1 and seat.lowest > 20.0)
		await _dismiss()


func _dodge() -> void:
	_muster(_facing(Vector3(-3000, 1500, 0), Vector3(0, 1500, 0)))
	for seat in crew:
		seat.jet.health = 1000.0
		seat.jet.pilot._skill = seat.jet.pilot._skill.duplicate()
		seat.jet.pilot._skill.evade = 1.0
		seat.jet.pilot.follow_route([Vector3(3000, 1500, 0), Vector3(3000, 1500, -2500)])
	await _step(5 * SECOND)
	_check_all("Everyone is on course before the shot", func(seat): return seat.jet.pilot.mode == PILOT.Mode.ORDER)
	for seat in crew:
		var spot: Vector3 = seat.jet.current_position()
		battle.launch(_facing(spot + Vector3(0, 0, 1300), spot + Vector3(300, 0, 0)), 500.0, seat.jet)
	await _step(SECOND)
	_check_all("A missile interrupts the route", func(seat): return seat.modes.has(PILOT.Mode.EVADE) and seat.jet.pilot.order == PILOT.Order.FOLLOW_ROUTE)
	await _step(10 * SECOND)
	_check_all("The route resumes once the missile is gone", func(seat): return seat.jet.pilot.mode == PILOT.Mode.ORDER or not seat.ended.is_empty())
	await _step_until(_all_ended, 60)
	_check_all("The route is still completed", func(seat): return seat.ended == [PILOT.Order.FOLLOW_ROUTE])
	await _dismiss()


## Distance from the assigned position, in metres.
func _drift(seat: Seat, leader: CharacterBody3D) -> float:
	var course := Vector3(leader.velocity.x, 0.0, leader.velocity.z).normalized()
	return seat.jet.current_position().distance_to(leader.current_position() + Basis.looking_at(course) * seat.jet.pilot._offset)


func _formation() -> void:
	var leader := _spawn("f35a", _facing(Vector3(0, 1500, 4500), Vector3(0, 1500, 0)))
	leader.pilot.follow_route([Vector3(0, 1500, -4500), Vector3(-3000, 900, -3500), Vector3(-3000, 900, 5000)])
	_muster(_facing(Vector3(900, 1700, 5800), Vector3(0, 1500, 0)))
	for i in crew.size():
		crew[i].jet.pilot.hold_formation(leader, Vector3((40 + i * 12) * (1 if i % 2 else -1), 5, 40 + i * 12))
	var bandit := _spawn("mig21bis", _facing(Vector3(1000, 1500, -500), Vector3(0, 1500, 0)), false, true)
	bandit.set_physics_process(false)
	await _step(22 * SECOND)
	var worst := {}
	for i in 90:
		await _step(6)
		for seat in crew:
			worst[seat] = maxf(worst.get(seat, 0.0), _drift(seat, leader))
	_check_all("Wingmen catch up and hold their place: %s m" % str(worst.values().map(roundi)), func(seat): return worst[seat] < 50.0)
	await _step_until(func(): return leader.pilot._leg == 2, 40)
	await _step(12 * SECOND)
	worst.clear()
	for i in 40:
		await _step(6)
		for seat in crew:
			worst[seat] = maxf(worst.get(seat, 0.0), _drift(seat, leader))
	_check_all("They are back in place after the leader turns: %s m" % str(worst.values().map(roundi)), func(seat): return worst[seat] < 80.0)
	_check_all("They neither fight nor show off", func(seat): return seat.fought.is_empty() and seat.shots == 0 and not seat.acted)
	leader.take_damage(leader.health)
	await _step(SECOND)
	_check_all("Losing the leader ends the order", func(seat): return seat.ended == [PILOT.Order.FORMATION] and seat.jet.pilot.order == PILOT.Order.FREE)
	bandit.queue_free()
	await _dismiss()


func _all_shot() -> bool:
	return crew.all(func(seat): return seat.shots > 0)


func _escort() -> void:
	var unit := _spawn("f35a", _facing(Vector3(0, 1500, 3000), Vector3(0, 1500, 0)))
	unit.name = "Charge"
	unit.pilot.follow_route([Vector3(0, 1500, -2500), Vector3(-1500, 1500, -2500), Vector3(-1500, 1500, 2500), Vector3(0, 1500, 2500)], 400.0, 230.0, true)
	_muster(_facing(Vector3(100, 1550, 3300), Vector3(0, 1500, 0)))
	for seat in crew:
		seat.jet.pilot.escort(unit)
	var bandit := _spawn("mig21bis", _facing(Vector3(0, 1500, -4500), Vector3(0, 1500, 0)), false, true)
	bandit.name = "Bandit"
	bandit.health = 100000.0
	bandit.set_physics_process(false)
	await _step(4 * SECOND)
	_check_all("Escorts ignore a hostile far from their unit", func(seat): return seat.fought.is_empty() and _drift(seat, unit) < 400.0)
	# Bring it into reach, flying past the unit.
	bandit.global_position = unit.global_position + Vector3(1500, 200, -1200)
	bandit._update_velocity()
	bandit.set_physics_process(true)
	bandit.pilot.follow_route([Vector3(3000, 1700, 0), Vector3(1500, 1700, 1500), Vector3(1500, 1700, -1500)], 400.0, 230.0, true)
	await _step(25 * SECOND)
	await _step_until(_all_shot, 60) # Too close for a missile, they have to line up the cannon.
	_check_all("Escorts engage a hostile near their unit", func(seat): return seat.fought.has("Bandit") and seat.modes.has(PILOT.Mode.PURSUE))
	_check_all("They shoot at it", func(seat): return seat.shots > 0)
	_check_all("They fly no preset moves", func(seat): return not seat.acted)
	# It runs far away instead of being shot down.
	bandit.set_physics_process(false)
	bandit.global_position = Vector3(6000, 1500, 0) if unit.global_position.x < 0.0 else Vector3(-6000, 1500, 0)
	await _step(20 * SECOND)
	var drift := crew.map(func(seat): return roundi(_drift(seat, unit)) if seat.flying() else -1)
	_check_all("Escorts return to their unit: %s m" % str(drift), func(seat): return not is_instance_valid(seat.jet.targeting.tracked) and seat.jet.pilot.mode == PILOT.Mode.ORDER and _drift(seat, unit) < 300.0)
	unit.take_damage(unit.health)
	await _step(SECOND)
	_check_all("Losing the unit ends the order", func(seat): return seat.ended == [PILOT.Order.ESCORT])
	bandit.queue_free()
	await _dismiss()


func _attack() -> void:
	var prey := _spawn("mig21bis", _facing(Vector3(0, 1600, -3500), Vector3(0, 1600, 0)), false, true)
	prey.name = "Prey"
	prey.health = 100000.0
	prey.pilot.follow_route([Vector3(2000, 1600, -2000), Vector3(-2000, 1600, -2000)], 400.0, 220.0, true)
	var decoy := _spawn("mig21bis", _facing(Vector3(0, 1500, 2500), Vector3(0, 1500, 0)), false, true)
	decoy.name = "Decoy"
	decoy.health = 100000.0
	decoy.set_physics_process(false)
	_muster(_facing(Vector3(200, 1500, 4500), Vector3(0, 1500, 0)))
	for seat in crew:
		seat.jet.pilot.attack(prey)
	await _step(45 * SECOND)
	await _step_until(_all_shot, 60)
	_check_all("Attackers fight only their target", func(seat): return seat.fought.keys() == ["Prey"])
	_check_all("They shoot at it", func(seat): return seat.shots > 0)
	_check_all("They keep the order throughout", func(seat): return seat.ended.is_empty() and seat.jet.pilot.order == PILOT.Order.ATTACK)
	for seat in crew:
		seat.jet.pilot.hold_fire = true
	await _step(6) # Distant jets only think every few ticks.
	for seat in crew:
		seat.shots = 0
	await _step(15 * SECOND)
	_check_all("Holding fire stops the shooting but not the chase", func(seat): return seat.shots == 0 and seat.jet.pilot.order == PILOT.Order.ATTACK)
	prey.invulnerable = 0.0
	prey.take_damage(prey.health)
	await _step(SECOND)
	_check_all("Destroying the target ends the order", func(seat): return seat.ended == [PILOT.Order.ATTACK] and seat.jet.pilot.order == PILOT.Order.FREE)
	decoy.queue_free()
	await _dismiss()


func _limits() -> void:
	await _hunters()
	await _story_aircraft()
	var pilot: PILOT = _spawn("f35a", Transform3D(Basis.IDENTITY, Vector3(0, 1500, 0))).pilot
	print("INFO two route errors are expected here")
	pilot.follow_route([Vector3(9000, 1000, 0), Vector3(0, 20, 0)])
	_check("Points off the map are moved to where jets can fly", is_equal_approx(pilot._route[0].x, world.stage.half_width - PILOT.EDGE_MARGIN))
	_check("Points inside a hill are raised above it", pilot._route[1].y >= world.terrain.sample_height(0, 0) + 200.0)
	pilot.go_free()
	pilot.follow_route([])
	_check("An empty route is refused", pilot.order == PILOT.Order.FREE)


## The limit on jets chasing the player covers ordered attacks too.
func _hunters() -> void:
	player.position = Vector3(0, 2500, 0)
	player.invulnerable = 0.0
	player.health = 1000000
	var pose := _facing(Vector3(0, 2500, -2500), Vector3(0, 2500, 0))
	var aces: Array[CharacterBody3D] = []
	for i in 2:
		aces.append(_spawn("mig21bis", pose, false, true, PILOT.Difficulty.ACE))
	await _step(30)
	_check("Two aces choose the player by themselves", battle.hunters.size() == 2 and aces.all(func(jet): return battle.hunters.has(jet)))
	var sent: Array[CharacterBody3D] = []
	var most := 0
	for i in 8:
		var jet := _spawn("mig21bis", pose, i % 2 == 1, true, PILOT.Difficulty.NOVICE)
		jet.pilot.attack(player)
		sent.append(jet)
	for i in 100:
		await _step(3)
		most = maxi(most, battle.jets.filter(func(jet): return jet.targeting.tracked == player).size())
	_check("Never more than two chase the player: %d" % most, most == 2)
	var chasing := sent.filter(func(jet): return jet.targeting.tracked == player)
	_check("Ordered novices replace aces who chose the player", chasing.size() == 2)
	var waiting := sent.filter(func(jet): return jet.targeting.tracked == null)
	_check("The rest wait with their order", waiting.size() == 6 and waiting.all(func(jet): return jet.pilot.order == PILOT.Order.ATTACK and jet.pilot.mode == PILOT.Mode.ORDER))
	chasing[0].take_damage(chasing[0].health)
	await _step(SECOND)
	_check("One of them takes a free place", battle.hunters.size() == 2 and waiting.filter(func(jet): return jet.targeting.tracked == player).size() == 1)
	for jet in aces + sent:
		if is_instance_valid(jet):
			jet.queue_free()
	player.invulnerable = INF
	await _step(2)


func _story_aircraft() -> void:
	battle.set_physics_process(true)
	for i in 40:
		_spawn("mig21bis", Transform3D(Basis.IDENTITY, Vector3(i * 40 - 800, 3000, 0)), false, true).pilot.hold_fire = true
	var story: CharacterBody3D = world._spawn_ai(PILOT.Difficulty.PILOT, "f35a", Transform3D(Basis.IDENTITY, Vector3(0, 1500, 5500)), false, true)
	var extra: CharacterBody3D = world._spawn_ai(PILOT.Difficulty.PILOT, "f35a", Transform3D(Basis.IDENTITY, Vector3(300, 1500, 5500)), false)
	_check("Story aircraft start complete in a large battle", story.detailed and not extra.detailed)
	player.position = Vector3(0, 3000, -5000)
	story.invulnerable = INF
	extra.invulnerable = INF
	for i in 5:
		battle._sort_by_distance()
	_check("They stay complete far from the player", story.detailed and story.model != null and not extra.detailed)
	extra.keep_detailed = true
	battle._sort_by_distance()
	for i in 30:
		await get_tree().physics_frame
	_check("Marking a distant jet makes it complete", extra.detailed and extra.model != null)
	for jet: CharacterBody3D in battle.jets.duplicate():
		jet.queue_free()
	await get_tree().physics_frame
	await get_tree().physics_frame
	battle.set_physics_process(false)
