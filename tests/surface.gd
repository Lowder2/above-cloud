extends Node
## Run with --headless --fixed-fps 60 res://tests/surface.tscn.
## Add -- --part=units, player, water, strike, defense, battle or mission to run one part.

const PILOT := preload("res://scripts/ai/enemy_pilot.gd")
const FLIGHT := preload("res://scenes/flight/free_flight.tscn")
const CATALOG := preload("res://scripts/surface/surface_catalog.gd")
const TARGET := preload("res://scripts/weapons/target.gd")
const MISSILE := preload("res://scripts/weapons/missile.gd")
const MISSILE_SCENE := preload("res://scenes/weapons/missile.tscn")
const AIRFRAMES := ["f14a", "f15c", "f35a", "mig21bis", "mig29a", "typhoon"]
const SECOND := 60
const FIELD := Vector3(100, 0, 1550) # Flat high ground in the middle of the main island.
const SEA := Vector3(0, 0, 5500)

var world: Node3D
var player: CharacterBody3D
var battle: Node3D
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


func _run() -> void:
	seed(5505)
	Settings.selected_aircraft = "f35a" # The saved choice would change the fights.
	Settings.battlegrounds.free_flight = {} # The island stage of the campaign.
	for part: Array in [["units", _units], ["player", _player], ["water", _water], ["strike", _strike], ["defense", _defense], ["battle", _battle]]:
		if _wants(part[0]):
			await _load()
			await part[1].call()
	if _wants("mission"):
		await _mission()
	print("SURFACE RESULT fail=", failures)
	get_tree().quit(1 if failures else 0)


func _load() -> void:
	if world:
		world.queue_free()
		await _step(2)
	world = FLIGHT.instantiate()
	add_child(world)
	player = world.jet
	battle = world.battle
	player.set_physics_process(false)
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


func _place(kind: String, at: Vector3, hostile := true, compass := 0.0) -> Node3D:
	return world._spawn_surface(kind, at, compass, hostile)


func _spawn(aircraft: String, from: Vector3, to: Vector3, hostile := true, level := PILOT.Skill.PILOT) -> CharacterBody3D:
	var jet: CharacterBody3D = world._spawn_ai(level, aircraft, Transform3D(Basis.looking_at(to - from), from), hostile)
	jet._update_velocity()
	return jet


## Hold the player still at a point, aimed at another one.
func _hold_player(from: Vector3, to: Vector3) -> void:
	player.global_transform = Transform3D(Basis.looking_at(to - from), from)
	player.velocity = Vector3.ZERO
	player.targeting.track(null)


func _clear_away(units: Array) -> void:
	for unit in units:
		if is_instance_valid(unit):
			unit.queue_free()
	battle.clear_missiles()
	await _step(2)


## An ownerless missile next to a target.
func _shoot(from: Vector3, at: Vector3, target: Node3D, group := &"targets") -> Area3D:
	var missile: MISSILE = MISSILE_SCENE.instantiate()
	missile.target_group = group
	missile.collision_mask = 1 | (8 if group == &"targets" else 2)
	missile.position = from
	missile.direction = from.direction_to(at)
	missile.speed = 600.0
	missile.target = target
	world.add_child(missile)
	return missile


# --- Parts ---

func _units() -> void:
	var needed := ["alive", "dead", "invulnerable", "health", "max_health", "velocity", "is_aircraft", "needs_lock", "short_name"]
	var calls := ["current_position", "aim_point", "take_damage"]
	var lost := []
	world.surface_lost.connect(func(unit): lost.append(unit.kind))
	for kind: String in CATALOG.KINDS:
		var naval: bool = CATALOG.get_spec(kind).naval
		var unit := _place(kind, SEA if naval else FIELD)
		var enemy := _spawn("f35a", Vector3(0, 2500, 0), Vector3(0, 2500, -100))
		_check("%s offers what a jet does" % kind, [unit, enemy].all(func(target):
			return needed.all(func(field): return target.get(field) != null) and calls.all(func(name): return target.has_method(name))))
		var bottom: Vector3 = unit.model.global_position
		var ground: float = 0.0 if naval else world.terrain.surface_height(bottom.x, bottom.z)
		_check("%s stands on the surface: %.2f m" % [kind, bottom.y - ground], absf(bottom.y - ground) < 1.2)
		var spec: Dictionary = unit.spec
		_check("%s is covered by its hull line" % kind, spec.half_length + spec.hit_radius >= spec.size.z * 0.5 and spec.hit_radius >= spec.size.x * 0.5)
		_check("%s takes fractions of a point" % kind, unit.take_damage(0.75) and is_equal_approx(unit.health, spec.health - 0.75))
		var score := Global.score
		unit.take_damage(99.0)
		await _step(2)
		_check("%s is destroyed once" % kind, unit.dead and not unit.alive and not unit.take_damage(1.0) and lost == [kind] and Global.score == score + spec.score)
		_check("%s leaves a wreck nobody can target or hit" % kind, not unit.is_in_group("targets") and unit.collision_layer == 0 and unit.model.visible)
		lost.clear()
		await _clear_away([unit, enemy])
	var friend := _place("depot", FIELD, false)
	friend.max_health = 40.0
	_check("Friendly units count as allies", friend.is_in_group("friendlies") and friend.is_in_group("allies") and not friend.is_in_group("targets") and friend.health == 40.0)
	var before := Global.score
	friend.take_damage(99.0)
	_check("Losing one gives no points", Global.score == before)
	await _clear_away([friend])

	# Hills are steep and seldom flat, so a drive shows whether the wheels stay down.
	var tank := _place("tank", Vector3(200, 0, 2600))
	var arrived := []
	tank.route_finished.connect(func(): arrived.append(true))
	tank.follow_route([Vector3(320, 0, 2520), Vector3(300, 0, 2380)])
	var float_height := [0.0]
	var time := await _step_until(func():
		var spot: Vector3 = tank.global_position
		float_height[0] = maxf(float_height[0], absf(spot.y - world.terrain.surface_height(spot.x, spot.z) - tank.spec.size.y * 0.5))
		return not arrived.is_empty(), 40.0)
	_check("A tank drives its route: %.0f s" % time, arrived.size() == 1 and Vector2(tank.position.x - 300, tank.position.z - 2380).length() < 40.0)
	_check("It hugs the ground: %.2f m off" % float_height[0], float_height[0] < 1.0)
	await _step(6 * SECOND)
	_check("Then it stops", tank.velocity.is_zero_approx() or tank._speed == 0.0)
	var boat := _place("patrol_boat", SEA)
	boat.follow_route([SEA + Vector3(0, 0, -300), SEA + Vector3(300, 0, -300)], true)
	await _step(40 * SECOND)
	_check("A boat sails at sea level and turns", is_equal_approx(boat.position.y, boat.spec.size.y * 0.5) and boat.global_basis.z.x < -0.7 and boat.position.x > 40.0)
	print("INFO two placement errors are expected here")
	_place("tank", SEA)
	_place("patrol_boat", FIELD)
	await _clear_away(get_tree().get_nodes_in_group("surface"))


func _player() -> void:
	var tank := _place("tank", FIELD)
	var aim: Vector3 = tank.aim_point()
	_hold_player(aim + Vector3(0, 700, 1700), aim)
	player.targeting.track(tank)
	player.fire_missile = true
	await _step(3)
	var missile := get_tree().get_first_node_in_group("missiles")
	_check("A missile without a full lock flies blind", missile != null and missile.target == null)
	player.fire_missile = false
	battle.clear_missiles()
	await _step_until(player.targeting.has_firing_lock, 3.0)
	player.launcher.refill()
	player.launcher._cooldown = 0.0
	player.fire_missile = true
	await _step(2)
	player.fire_missile = false
	missile = get_tree().get_first_node_in_group("missiles")
	_check("With one it follows the target", player.targeting.has_firing_lock() and missile != null and missile.target == tank)
	await _step_until(func(): return get_tree().get_node_count_in_group("missiles") == 0, 8.0)
	_check("It hits for 3 points", is_equal_approx(tank.health, 3.0))
	tank.take_damage(99.0)
	await _step(1)
	_check("The sensor lets go of a wreck", player.targeting.tracked == null)

	for kind: String in ["apc", "depot", "patrol_boat"]:
		var unit := _place(kind, SEA if kind == "patrol_boat" else FIELD + Vector3(300, 0, 150), true, 90.0)
		aim = unit.aim_point()
		_hold_player(aim + Vector3(0, 260, 800), aim)
		player.gun.refill()
		player.fire_gun = true
		var time := await _step_until(func(): return unit.dead, 5.0)
		player.fire_gun = false
		_check("The cannon destroys the %s: %.1f s" % [kind, time], unit.dead)
		await _step(SECOND)
		await _clear_away([unit])

	# The ship lies across the line of fire, so both shots pass far from its middle.
	var boat := _place("patrol_boat", SEA, true, 90.0)
	for side in [1.0, -1.0]:
		var end: Vector3 = boat.global_position + Vector3(11.0 * side, 0, 0)
		var health: float = boat.health
		_hold_player(end + Vector3(0, 200, 600), end)
		player.fire_gun = true
		await _step(8)
		player.fire_gun = false
		await _step(40)
		_check("Rounds hit the %s of a ship" % ("stern" if side < 0 else "bow"), boat.health < health)
	boat.health = 9.0
	_shoot(boat.global_position + Vector3(12, 200, 0), boat.global_position + Vector3(12, 0, 0), null)
	await _step(30)
	_check("So does a missile", boat.health == 6.0)
	_shoot(boat.global_position + Vector3(70, 200, 0), boat.global_position + Vector3(70, 0, 0), null)
	await _step(30)
	_check("One that lands far off does not", boat.health == 6.0)
	await _clear_away([boat])

	var group: Array = [_place("apc", FIELD), _place("apc", FIELD + Vector3(12, 0, 0)), _place("apc", FIELD + Vector3(80, 0, 0))]
	_shoot(group[0].global_position + Vector3(0, 80, 20), group[0].global_position, group[0])
	await _step(SECOND)
	_check("The blast takes what stands beside the target", group[0].dead and group[1].dead and group[2].alive)
	_check("The HUD marks surface units", world.hud._contacts("targets").has(group[2]))
	await _clear_away(group)

	var hall := _place("depot", FIELD)
	var careless := _spawn("f35a", hall.global_position + Vector3(0, 0, 300), hall.global_position)
	careless.set_physics_process(false) # Flown by hand, so nobody pulls up.
	var crashed := [false]
	for frame in 2 * SECOND:
		if not crashed[0]:
			careless.velocity = -careless.global_basis.z * careless.speed
			careless.move_and_slide()
			if careless.get_slide_collision_count() > 0:
				crashed[0] = careless.get_slide_collision(0).get_collider() == hall
		await get_tree().physics_frame
	_check("Buildings are solid", crashed[0])
	await _clear_away([hall, careless])


## A missile that goes under before it is armed bursts on the sea, not on the seabed.
func _water() -> void:
	for height in [25.0, 40.0, 300.0]:
		player.global_transform = Transform3D(Basis(Vector3.RIGHT, -1.2), SEA + Vector3(6200, height, -2000))
		player.fire_missile = true
		await _step(1)
		player.fire_missile = false
		var missile := get_tree().get_first_node_in_group("missiles")
		var burst := [INF]
		missile.resolved.connect(func(_hit): burst[0] = missile.global_position.y)
		await _step_until(func(): return burst[0] != INF, 4.0)
		_check("Fired at the sea from %d m, a missile bursts at %.1f m" % [height, burst[0]], absf(burst[0]) < 0.5)
		await _step(120)


## Orders are the only thing that sends a pilot after a surface unit.
func _strike() -> void:
	var idle_target := _place("depot", FIELD)
	var idle: Array[CharacterBody3D] = []
	for i in 4:
		idle.append(_spawn("f15c", FIELD + Vector3(i * 60, 900, 2000), FIELD + Vector3(0, 900, 0), false))
		if i % 2:
			battle._swap(idle[i])
	var chosen := []
	battle.set_physics_process(false)
	for i in 10 * SECOND / 3:
		await _far_steps(3)
		for jet in idle:
			if is_instance_valid(jet) and is_instance_valid(jet.targeting.tracked):
				chosen.append(jet.targeting.tracked)
	_check("Free pilots leave surface units alone", chosen.is_empty() and idle_target.health == idle_target.max_health)
	await _clear_away(idle + [idle_target])

	var launches := []
	for level: PILOT.Skill in [PILOT.Skill.NOVICE, PILOT.Skill.PILOT, PILOT.Skill.ACE]:
		# Every airframe, complete and distant, has a target of its own.
		var jets: Array[CharacterBody3D] = []
		var targets := []
		var ended := []
		var lowest := INF
		var lost := 0
		var took := {}
		for i in 12:
			var spot := FIELD + Vector3((i % 4) * 160 - 240, 0, (i / 4) * 160 - 160)
			targets.append(_place("tank", spot))
			var jet := _spawn(AIRFRAMES[i / 2], spot + Vector3(0, 900, 5000).rotated(Vector3.UP, i * TAU / 12.0), spot + Vector3(0, 900, 0), false, level)
			if i % 2:
				battle._swap(jet)
			jet.pilot.attack(targets[i])
			jet.launcher.fired.connect(func(_left): launches.append(roundi(jet.global_position.distance_to(targets[i].global_position))))
			jet.pilot.order_finished.connect(func(order): ended.append(order))
			jets.append(jet)
		var seconds := 0.0
		while seconds < 150.0 and took.size() < 12:
			await _far_steps(6)
			seconds += 0.1
			for i in 12:
				if targets[i].dead and not took.has(i):
					took[i] = roundi(seconds)
				if not is_instance_valid(jets[i]) or jets[i].dead:
					lost += int(targets[i].alive)
				# Afterwards they are free, and free novices may do as they please.
				elif jets[i].pilot.order == PILOT.Order.ATTACK or jets[i].pilot._diving:
					var spot: Vector3 = jets[i].current_position()
					lowest = minf(lowest, spot.y - maxf(world.terrain.clearance_height(spot.x, spot.z), 0.0))
		await _far_steps(12)
		var name: String = PILOT.Skill.find_key(level).to_lower()
		_check("Every %s destroys a tank, complete or distant: %s s" % [name, took.values()], took.size() == 12)
		_check("None of them comes close to the ground: %.0f m" % lowest, lost == 0 and lowest > 100.0)
		_check("Their orders end", ended.size() == 12 and ended.count(PILOT.Order.ATTACK) == 12)
		await _clear_away(jets + targets)

	_check("They launch from afar: %s m at the closest of %d" % [launches.min(), launches.size()], launches.size() >= 36 and launches.min() >= MISSILE.AI_MIN_RANGE)

	# A wingman can also guard a building.
	var home := _place("depot", FIELD, false)
	var guard := _spawn("f15c", FIELD + Vector3(0, 900, 3000), FIELD + Vector3(0, 900, 0), false)
	guard.pilot._orbit_radius = 2000.0 # The widest circles are too far out to see the raider in time.
	guard.pilot.escort(home)
	await _step(25 * SECOND)
	var away: float = Vector2(guard.position.x - home.position.x, guard.position.z - home.position.z).length()
	_check("An escort circles a building: %.0f m away" % away, guard.alive and guard.pilot.order == PILOT.Order.ESCORT and away < 3500.0)
	var raider := _spawn("mig21bis", FIELD + Vector3(1500, 1000, 0), FIELD + Vector3(0, 900, 0))
	raider.pilot.attack(home)
	raider.invulnerable = INF
	await _step(1)
	raider.invulnerable = 0.0
	await _step_until(func(): return guard.targeting.tracked == raider, 5.0)
	_check("And engages whoever attacks it", guard.targeting.tracked == raider)
	await _clear_away([home, guard, raider])


## Stepped here, because a small battle would make distant jets complete.
func _far_steps(frames: int) -> void:
	for frame in frames:
		await get_tree().physics_frame
		battle.now += 1.0 / SECOND
		battle._tick += 1
		battle._step_far()
		battle._step_missiles()


func _defense() -> void:
	battle.set_physics_process(false)
	for kind: String in ["aa", "sam", "patrol_boat"]:
		for setup: Array in [[true, false], [true, true], [false, false], [false, true]]:
			var hostile: bool = setup[0]
			var distant: bool = setup[1]
			var spot := SEA if kind == "patrol_boat" else FIELD
			var unit := _place(kind, spot, hostile)
			var crew: Array[CharacterBody3D] = []
			# Straight past the site, without fighting or dodging.
			for i in 4:
				var from := spot + Vector3(200 - i * 100, 0, 4000 if kind == "sam" else 2600)
				from.y = unit.position.y + (900.0 if kind == "sam" else 450.0)
				var jet := _spawn("f35a", from, from + Vector3(0, 0, -100), not hostile, PILOT.Skill.NOVICE)
				jet.pilot.follow_route([from + Vector3(0, 0, -8000 if kind == "sam" else -6000)])
				jet.pilot._skill = jet.pilot._skill.duplicate()
				jet.pilot._skill.brake = 0.0
				if distant:
					battle._swap(jet)
				crew.append(jet)
			var friend := _spawn("f35a", unit.position + Vector3(300, 600, 1200), unit.position + Vector3(300, 600, 0), hostile)
			friend.pilot.hold_fire = true
			battle.cease_fire = true
			await _far_steps(SECOND)
			_check("%s respects a cease-fire" % kind, unit.defense.target == null and unit.defense._rounds.is_empty())
			battle.cease_fire = false
			# Long enough for a launcher to fire again once the jets have passed.
			await _far_steps((27 if kind == "sam" else 16) * SECOND)
			var damage := crew.map(func(jet): return 6.0 - (jet.health if is_instance_valid(jet) else 0.0))
			_check("%s %s hits %s jets: %s" % ["Hostile" if hostile else "Allied", kind, "distant" if distant else "complete", damage], damage.any(func(lost): return lost > 0.0))
			_check("Never its own side", friend.health == 6.0)
			await _clear_away(crew + [unit, friend])

	# A hill hides an attacker who stays low.
	var sam := _place("sam", Vector3(-400, 0, 2400))
	player.invulnerable = 0.0
	player.health = 1000000.0
	_hold_player(Vector3(-400, sam.position.y + 40.0, 300), Vector3(-400, sam.position.y, -1000))
	await _far_steps(4 * SECOND)
	_check("It cannot see through a hill", sam.defense.target == null)
	_hold_player(Vector3(-400, 900, 300), Vector3(-400, 900, -1000))
	await _far_steps(4 * SECOND)
	_check("Above the hill it launches, and the player is warned", sam.defense.target == player and player.missile_inbound())
	_hold_player(sam.position + Vector3(0, 700, 1200), sam.position)
	await _far_steps(5)
	_check("It holds fire when the player is too close to dodge", sam.defense.target == null)
	_hold_player(Vector3(-400, 900, 300), Vector3(-400, 900, -1000))
	await _far_steps(SECOND)
	_check("And aims again farther out", sam.defense.target == player)
	player.invulnerable = 2.0
	await _far_steps(5)
	_check("It spares a jet that has just respawned", sam.defense.target == null)
	sam.take_damage(99.0)
	player.invulnerable = 0.0
	battle.clear_missiles()
	await _far_steps(4 * SECOND)
	_check("A destroyed launcher stays silent", not player.missile_inbound())
	player.invulnerable = INF
	var boat := _place("patrol_boat", SEA)
	var prey := _spawn("f35a", SEA + Vector3(700, 500, 0), SEA + Vector3(700, 500, -100), false)
	prey.set_physics_process(false)
	await _far_steps(2 * SECOND)
	var muzzle: Node3D = boat.defense._muzzle
	var line: Vector3 = boat.defense._pitch.global_position.direction_to(prey.position)
	_check("The deck gun turns to its target", rad_to_deg((-muzzle.global_basis.z).angle_to(line)) < 12.0)
	await _clear_away([boat, prey, sam])


## Everything again with most jets far away.
func _battle() -> void:
	player.position = Vector3(5500, 1500, 0)
	for i in 50:
		var jet := _spawn("mig21bis", Vector3(i * 40 - 800, 3400, -4000), Vector3(0, 3400, -9000), i < 25)
		jet.pilot.hold_fire = true
		jet.pilot.follow_route([Vector3(-3000, 3400, -4000), Vector3(3000, 3400, -4000)], 300.0, 0.0, true)
		jet.keep_detailed = i % 2 == 0
	await _step(30)
	_check("Most jets are distant", battle.is_large() and battle.far.size() >= 18)
	var home := _place("depot", FIELD, false)
	var base := _place("depot", Vector3(-4400, 0, -1950))
	await _step(10) # The HUD looks for them ten times a second.
	var contacts: Array = world.hud._contacts("targets")
	_check("Surface units stay on the HUD and radar", contacts.has(base) and world.hud._contacts("allies").has(home) and not contacts.has(home))

	var missile_target := _place("tank", FIELD + Vector3(400, 0, 0))
	battle.launch(Transform3D(Basis.looking_at(Vector3(0, -500, -1500)), missile_target.position + Vector3(0, 500, 1500)), 400.0, missile_target)
	await _step(5 * SECOND)
	_check("A distant missile damages a tank", missile_target.health == 3.0)
	var far_ship := _place("patrol_boat", SEA)
	far_ship.follow_route([SEA + Vector3(0, 0, -800)])
	battle.launch(Transform3D(Basis.looking_at(Vector3(-1500, -300, 0)), SEA + Vector3(1500, 300, 0)), 400.0, far_ship)
	await _step(5 * SECOND)
	_check("And a moving ship", far_ship.health == 6.0)

	# Distant raiders against the building, distant allies against the other one.
	var raiders: Array[CharacterBody3D] = []
	var seen_far := [false]
	for i in 6:
		raiders.append(_spawn("mig21bis", FIELD + Vector3(i * 80 - 200, 1000, -3800), FIELD + Vector3(0, 900, 0), true))
		raiders[i].pilot.attack(home)
	var bombers: Array[CharacterBody3D] = []
	for i in 6:
		bombers.append(_spawn("f15c", base.position + Vector3(i * 80 - 200, 900, 3800), base.position + Vector3(0, 900, 0), false))
		bombers[i].pilot.attack(base)
	var time := await _step_until(func():
		seen_far[0] = seen_far[0] or (raiders + bombers).any(func(jet): return is_instance_valid(jet) and not jet.detailed)
		return home.dead and base.dead, 90.0)
	_check("Distant jets of both sides destroy their buildings: %.0f s" % time, home.dead and base.dead and seen_far[0])
	var target := _place("aa", FIELD + Vector3(-200, 0, 100))
	_hold_player(target.position + Vector3(0, 700, 1700), target.position)
	player.targeting.track(target)
	await _step_until(player.targeting.has_firing_lock, 3.0)
	player.fire_missile = true
	await _step(2)
	player.fire_missile = false
	await _step_until(func(): return target.dead, 8.0)
	_check("The player destroys a site in a large battle", target.dead)


## The example mission. Its depot can be lost, and defended.
func _mission() -> void:
	if world:
		world.queue_free()
		await _step(2)
	var save_file := "user://campaign_surface_%d.cfg" % OS.get_process_id()
	get_tree().current_scene = null
	Campaign.save_path = save_file
	Campaign.completed = {}
	await _play("live_fire")
	_check("Live Fire starts at the base", world.phase == "strike" and get_tree().get_nodes_in_group("surface").size() == 5)
	await _step(SECOND)
	_check("The wingman goes for the gun", world.unit("wingman").pilot.subject == world.unit("aa"))
	world.unit("sam").take_damage(99.0)
	await _step(2)
	world.unit("depot").take_damage(99.0)
	await _step(2)
	_check("Losing the depot ends the first phase", world.phase == "boat" and not world.is_open("depot") and world.unit("depot") == null)
	world.unit("boat").take_damage(99.0)
	await _step(2)
	_check("Then comes the raid", world.phase == "defend" and world.unit("home").health == world.DEPOT_HULL)

	# Leave the raiders alone. The depot's own gun sometimes stops all four.
	world.unit("home_aa").take_damage(99.0)
	player.set_physics_process(false)
	player.position = Vector3(-5000, 2500, 3000)
	world.unit("wingman").pilot.follow_route([Vector3(-5000, 2500, 3000)], 300.0, 0.0, true)
	var time := await _step_until(func(): return world.state != world.State.RUNNING, 200.0)
	_check("An undefended depot is lost after %.0f s" % time, world.state == world.State.FAILED and world.failure_text == "THE DEPOT WAS LOST")
	_check("That leaves enough time to stop them", time > 45.0)
	await _play("live_fire", "defend")
	await _step(5 * SECOND)
	for jet in get_tree().get_nodes_in_group("targets").filter(func(node): return node.is_aircraft):
		jet.take_damage(99)
	await _step(3)
	_check("Stopping the raiders wins the mission", world.state == world.State.COMPLETE)
	if FileAccess.file_exists(save_file):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(save_file))


func _play(id: String, phase := "") -> void:
	Campaign.play(id, phase)
	await get_tree().scene_changed
	world = get_tree().current_scene
	player = world.jet
	player.invulnerable = INF
	await _step(2)
