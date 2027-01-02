extends Node
## The A-10C and the B-29. Run with --headless --fixed-fps 60 res://tests/heavies.tscn.
## Add -- --part=hull, flares, falling, gun, attack, flee, duel, bombs, squadron, boat, turrets, orders, far or rules to run one part.
## --skill=NOVICE, PILOT or ACE limits attack, flee, duel and bombs, so that they can run side by side.

const PILOT := preload("res://scripts/ai/enemy_pilot.gd")
const ATTACK_PILOT := preload("res://scripts/ai/attack_pilot.gd")
const BOMBER_PILOT := preload("res://scripts/ai/bomber_pilot.gd")
const FLIGHT := preload("res://scenes/flight/free_flight.tscn")
const CATALOG := preload("res://scripts/player/aircraft_catalog.gd")
const SETUP := preload("res://scripts/world/endless_setup.gd")
const TARGET := preload("res://scripts/weapons/target.gd")
const FLARE := preload("res://scripts/weapons/flare.gd")
const SECOND := 60
const FIELD := Vector3(100, 0, 1550) # Flat high ground in the middle of the main island.

var world: Node3D
var player: CharacterBody3D
var battle: Node3D
var failures := 0
var skills := [PILOT.Skill.NOVICE, PILOT.Skill.PILOT, PILOT.Skill.ACE]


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
	seed(1029)
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--skill="):
			skills = [PILOT.Skill[argument.trim_prefix("--skill=")]]
	Settings.battlegrounds.free_flight = {} # The island stage of the campaign.
	Settings.selected_aircraft = "a10c"
	for part: Array in [["rules", _rules], ["hull", _hull], ["flares", _flares], ["falling", _falling], ["gun", _gun], ["attack", _attack], ["flee", _flee], ["duel", _duel], ["bombs", _bombs], ["squadron", _squadron], ["boat", _boat], ["turrets", _turrets], ["orders", _orders], ["far", _far]]:
		if _wants(part[0]):
			await _load()
			await part[1].call()
	print("HEAVIES RESULT fail=", failures)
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
	player.global_position = Vector3(0, 6000, 6500)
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


func _spawn(aircraft: String, from: Vector3, to: Vector3, hostile := true, level := PILOT.Skill.PILOT) -> CharacterBody3D:
	var jet: CharacterBody3D = world._spawn_ai(level, aircraft, Transform3D(Basis.looking_at(to - from), from), hostile)
	jet._update_velocity()
	return jet


func _place(kind: String, at: Vector3, hostile := true) -> Node3D:
	return world._spawn_surface(kind, at, 0.0, hostile)


func _clear() -> void:
	battle.clear_missiles()
	for node in battle.jets.duplicate() + get_tree().get_nodes_in_group("surface") + get_tree().get_nodes_in_group("bombs"):
		node.queue_free()
	await _step(3)


func _title(level: int) -> String:
	return PILOT.Skill.find_key(level).capitalize()


# --- Parts ---

func _rules() -> void:
	_check("The player can fly the A-10C but never the B-29", CATALOG.is_playable("a10c") and CATALOG.is_playable("a10c_timber") and not CATALOG.is_playable("b29"))
	_check("The hangar does not list the B-29", CATALOG.by_type().values().all(func(paints): return paints.all(func(spec): return spec.id != "b29")))
	var saved := SETUP.normalize({"allies": [{"count": 2, "aircraft": "b29", "skill": "ACE"}], "enemies": [{"count": 3, "aircraft": "a10c", "skill": "ACE"}]})
	_check("Endless Dogfight takes the A-10C and replaces a B-29", saved.allies[0].aircraft == "f35a" and saved.enemies[0].aircraft == "a10c")
	_check("It warns about ground attack aircraft on either side and for the player", SETUP.has_attackers(saved, "f35a") and SETUP.has_attackers(SETUP.DEFAULTS, "a10c_timber")
		and not SETUP.has_attackers(SETUP.DEFAULTS, "f35a"))
	var path := Settings.config_path
	Settings.config_path = "user://heavies_test_%d.cfg" % OS.get_process_id()
	Settings.selected_aircraft = "b29"
	Settings._save_settings()
	Settings._load_settings()
	_check("A saved B-29 turns back into the default aircraft", Settings.selected_aircraft == CATALOG.DEFAULT_ID)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.config_path))
	Settings.config_path = path
	Settings.selected_aircraft = "a10c"
	var fine := true
	for i in 30:
		Global.pick_menu_battle()
		var cast: Dictionary = Global.menu_cast
		fine = fine and cast.aces.size() == 4 and (cast.aces + cast.pilots[0] + cast.pilots[1]).all(func(id): return CATALOG.tactics(id) == "fight")
		fine = fine and cast.attackers.all(func(id): return CATALOG.tactics(id) == "attack") and cast.bombers.all(func(id): return CATALOG.tactics(id) == "bomb")
	_check("Fighters, attackers and bombers keep to their places behind the main menu", fine)


func _hull() -> void:
	for row: Array in [["a10c", 4], ["f35a", 2], ["b29", 6]]:
		var jet := _spawn(row[0], Vector3(0, 3000, 0), Vector3(0, 3000, -100))
		var hits := 0
		while not jet.dead:
			jet.take_damage(3, true)
			hits += 1
		_check("An AI %s falls to missile %d of the player" % [row[0], hits], hits == row[1])
	for row: Array in [["a10c", 2.5], ["f35a", 4.0]]:
		for distant in [false, true]:
			var jet := _spawn(row[0], Vector3(0, 3000, 0), Vector3(0, 3000, -100))
			jet.set_physics_process(false)
			jet.detailed = not distant
			jet._release_flares()
			_check("A %s %s can release flares again after %.1f s" % ["distant" if distant else "complete", row[0], jet.flare_cooldown], jet.flare_cooldown == row[1])
			jet.detailed = true
	var hits := 0
	player.invulnerable = 0.0
	_check("The player's A-10C has %d hull points" % player.max_health, player.aircraft_spec.id == "a10c" and player.max_health == 30)
	player.respawns = false
	while not player.dead:
		player.take_damage(3, true)
		hits += 1
	_check("It falls to missile %d, an F-35A to the sixth" % hits, hits == 10)
	await _step(2)
	await _clear()
	# Slow flight.
	var slow := _spawn("a10c", Vector3(0, 3000, 0), Vector3(0, 3000, -100))
	slow.set_physics_process(false)
	_check("It stalls at %d m/s and an F-35A at %d" % [slow._stall_speed, CATALOG.get_by_id("f35a").flight_profile.stall_speed], slow._stall_speed < 50.0)
	slow.speed = 75.0
	slow._update_velocity()
	_check("At 75 m/s it still holds its height", is_zero_approx(slow.velocity.y) and not slow.stalling)
	slow.throttle = 0.99
	slow.pilot.power = 1.0
	slow._thrust = 1.0
	for i in 120:
		slow._handle_throttle(1.0 / 60.0)
	_check("Full power lights no afterburner", slow.afterburner_level == 0.0 and slow.model._flame_meshes.is_empty())
	_check("Its turbofans replace every jet sound", slow._engine.stream == AudioBank.stream("turbofan") and slow._turbine.stream == AudioBank.stream("turbofan_fan") and slow._flyby.sound == "turbofan_flyby")
	await _clear()


func _flares() -> void:
	for row: Array in [["f35a", 6], ["b29", 10]]:
		var jet := _spawn(row[0], Vector3(0, 3000, 0), Vector3(0, 3000, -100))
		var before := _count_flares()
		jet._release_flares()
		var first := _count_flares() - before
		await _step(5)
		var held := _count_flares() - before
		await _step(SECOND)
		_check("%s releases %d flares, two at a time" % [jet.short_name, _count_flares() - before], first == 2 and held == 2 and _count_flares() - before == row[1])
		await _step(SECOND * 4)
		_check("  and no more after that", _count_flares() == 0)
		await _clear()
	var bomber := _spawn("b29", Vector3(0, 3000, 0), Vector3(0, 3000, -100), true, PILOT.Skill.NOVICE)
	battle.launch(Transform3D(Basis.IDENTITY, Vector3(0, 3000, 2500)), 500.0, bomber)
	await _step_until(func(): return bomber.flare_cooldown > 0.0, 5.0)
	_check("Even a Novice in a bomber uses them", bomber.flare_cooldown > 0.0)
	await _clear()


func _count_flares() -> int:
	return get_tree().root.find_children("*", "MeshInstance3D", true, false).filter(func(node): return node.get_script() == FLARE and not node.is_queued_for_deletion()).size()


## Where a bomber that is shot down now would hit the ground.
func _landfall(jet: CharacterBody3D) -> Vector3:
	var from := jet.global_position
	var at := from
	for i in 4:
		var time: float = battle.time_to_fall(from.y - maxf(world.terrain.surface_height(at.x, at.z), 0.0), jet.velocity.y)
		at = from + Vector3(jet.velocity.x, 0.0, jet.velocity.z) * battle.carry(time)
	return at


func _falling() -> void:
	for distant: bool in [false, true]:
		var kind := "distant" if distant else "complete"
		for steers: bool in [false, true]:
			battle.steer_chance = 1.0 if steers else 0.0
			var jet := _spawn("b29", FIELD + Vector3(0, 1800, 2000), FIELD + Vector3(0, 1800, 0))
			var under := _landfall(jet)
			# Its own side and the other one below, and a depot off to the side.
			var own := _place("tank", under + Vector3(20, 0, 0), true)
			var other := _place("tank", under + Vector3(-20, 0, 0), false) if not steers else null
			var depot := _place("depot", under + Vector3(420, 0, -60), false)
			if distant: # Only now, since the battle would soon complete it again.
				battle._swap(jet)
			jet.take_damage(999.0, true)
			_check("A %s bomber becomes a %s wreck" % [kind, kind], (jet.wreck == null) == distant)
			var took := await _step_until(func(): return not own.alive or not depot.alive or depot.health < depot.max_health, 60.0)
			await _step(2)
			if steers:
				_check("The crew of a %s bomber steers it into a depot %d m aside in %.0f s" % [kind, 420, took], depot.health < depot.max_health and own.health == own.max_health and took > 10.0 and took < 25.0)
			else:
				_check("A %s bomber falls to the ground for %.0f s and destroys whoever is below, on both sides" % [kind, took], not own.alive and not other.alive and depot.health == depot.max_health and took > 10.0 and took < 25.0)
			await _clear()
	battle.steer_chance = battle.STEER_CHANCE
	var bomber := _spawn("b29", FIELD + Vector3(0, 1800, 2000), FIELD + Vector3(0, 1800, 0))
	_place("depot", _landfall(bomber) + Vector3(200, 0, 0), false)
	var tries := 0
	for i in 2000:
		tries += 1 if battle.last_target(bomber, bomber.velocity) else 0
	_check("%.0f %% of the crews steer" % (tries / 20.0), absf(tries / 2000.0 - 0.3) < 0.04)
	await _clear()
	# Over the sea, and a fighter for comparison.
	battle.steer_chance = 0.0
	var boat := _place("patrol_boat", Vector3(6000, 0, 5200), false)
	var diver := _spawn("b29", Vector3(6000, 900, 5200), Vector3(6000, 900, 5100))
	diver.global_position -= _landfall(diver) * Vector3(1, 0, 1) - Vector3(6000, 0, 5200)
	diver.take_damage(999.0, true)
	await _step_until(func(): return boat.health < boat.max_health, 30.0)
	_check("It hurts ships as well", boat.health < boat.max_health)
	await _clear()
	var fighter := _spawn("mig29a", FIELD + Vector3(0, 1800, 2000), FIELD + Vector3(0, 1800, 0))
	fighter.take_damage(999.0, true)
	var wreck: Node3D = fighter.wreck
	await _step(SECOND * 4)
	_check("A fighter still explodes in the air", not is_instance_valid(wreck))


func _gun() -> void:
	var gun: Node3D = player.gun
	_check("One muzzle fires everything", gun._muzzle_points.size() == 1 and gun._muzzle_points[0].position == Vector3(-0.092, -0.804, -8.113))
	player.respawns = true
	player.global_transform = Transform3D(Basis.IDENTITY, Vector3(0, 3000, 0))
	player.set_physics_process(false)
	player.fire_gun = true
	var before: int = gun.ammo
	await _step(SECOND)
	player.fire_gun = false
	_check("It fires %d rounds in a second" % (before - gun.ammo), before - gun.ammo >= 58)
	_check("Its rounds look different", get_tree().current_scene.get_children().any(func(node): return node.get("heavy") == true))
	player.repair_and_rearm()
	_check("It rearms to its own stock", gun.ammo == 4800)
	player.apply_aircraft("f15c")
	_check("Another aircraft brings its own gun back", gun._muzzle_points.size() == 2 and gun.ammo == 2400 and not gun.rules.heavy)
	before = gun.ammo
	player.fire_gun = true
	await _step(SECOND)
	player.fire_gun = false
	_check("That one fires %d rounds in a second" % (before - gun.ammo), before - gun.ammo == 15)
	player.apply_aircraft("a10c")
	# On the ground.
	var tank := _place("tank", FIELD)
	var from := FIELD + Vector3(0, 700, 900)
	player.global_transform = Transform3D(Basis.looking_at(tank.global_position - player.global_basis.z * 0.0 - from), from)
	player.fire_gun = true
	var took := await _step_until(func(): return not is_instance_valid(tank) or tank.dead, 5.0)
	player.fire_gun = false
	_check("It tears up a tank in %.1f s" % took, took < 1.8)
	await _clear()


## A base with everything on it. The attacker has to go for it on its own.
func _base(hostile: bool) -> Array:
	return [_place("tank", FIELD, hostile), _place("apc", FIELD + Vector3(130, 0, 60), hostile), _place("tank", FIELD + Vector3(-60, 0, 150), hostile)]


func _attack() -> void:
	for level: int in skills:
		for hostile: bool in [true, false]:
			var units := _base(not hostile)
			# A jet that could be fought is nearer than the base, but flies away.
			var bait := _spawn("f35a", FIELD + Vector3(2600, 2500, 3500), FIELD + Vector3(9000, 2500, 9000), not hostile)
			bait.set_physics_process(false)
			bait.invulnerable = 0.0
			bait.max_health = 100000
			var jet := _spawn("a10c", FIELD + Vector3(0, 900, 4200), FIELD + Vector3(0, 900, 0), hostile, level)
			var kinds := {}
			var bursts := 0
			var missiles := [0]
			jet.launcher.fired.connect(func(_left): missiles[0] += 1)
			var time := 0.0
			while time < 150.0 and not units.all(func(unit): return unit.dead) and not jet.dead:
				await _step(6)
				time += 0.1
				bursts += int(is_instance_valid(jet) and jet.fire_gun)
				if is_instance_valid(jet) and jet.targeting.tracked and units.any(func(unit): return unit.alive):
					kinds[jet.targeting.tracked.is_aircraft] = true
			var lost: int = units.filter(func(unit): return unit.dead).size()
			_check("%s %s destroyed %d of 3 ground targets in %.0f s with %.1f s of cannon fire and %d missiles" % ["Enemy" if hostile else "Allied", _title(level), lost, time, bursts * 0.1, missiles[0]], lost == 3 and is_instance_valid(jet) and not jet.dead)
			_check("It never looked at the jet before that", not kinds.has(true) and jet.pilot is ATTACK_PILOT)
			if level == PILOT.Skill.PILOT:
				await _step(SECOND * 3)
				_check("With nothing left on the ground it turns to the jet", jet.targeting.tracked == bait)
			await _clear()
	# Other free pilots still leave the ground alone.
	var units := _base(false)
	var jet := _spawn("f15c", FIELD + Vector3(0, 900, 4200), FIELD + Vector3(0, 900, 0))
	await _step(SECOND * 20)
	_check("An F-15C still ignores ground targets", jet.targeting.tracked == null and units.all(func(unit): return unit.health == unit.max_health))
	await _clear()


func _flee() -> void:
	for level: int in skills:
		_base(false)
		var jet := _spawn("a10c", FIELD + Vector3(0, 900, 5200), FIELD + Vector3(0, 900, 0), true, level)
		await _step(SECOND)
		_check("%s is on the way to the base" % _title(level), jet.pilot._strikes_surface() and jet.pilot.mode != PILOT.Mode.FLEE)
		var hunter := _spawn("f35a", jet.global_position + Vector3(300, 200, 1300), jet.global_position, false, PILOT.Skill.PILOT)
		hunter.pilot.hold_fire = true
		hunter.invulnerable = 0.0
		var wait := await _step_until(func(): return jet.pilot.mode == PILOT.Mode.FLEE, 4.0)
		_check("It runs %.1f s after a fighter shows up" % wait, wait < 2.0)
		var shots := 0
		var fled := 0
		var frames := 0
		while frames < SECOND * 30 and not jet.dead:
			await _step(1)
			frames += 1
			fled += int(jet.pilot.mode == PILOT.Mode.FLEE)
			shots += int(jet.targeting.tracked == hunter)
		_check("It ran for %d of 30 s, never fought back (%d) and is alive (%s)" % [fled / SECOND, shots, not jet.dead], fled > SECOND * 2 and shots == 0 and not jet.dead)
		hunter.queue_free()
		await _step(2)
		var back := await _step_until(func(): return jet.pilot.mode != PILOT.Mode.FLEE and jet.targeting.tracked != null and not jet.targeting.tracked.is_aircraft, 20.0)
		_check("Alone again, it attacks the base after %.1f s" % back, back < 5.0)
		await _clear()


func _duel() -> void:
	for level: int in skills:
		var jet := _spawn("a10c", Vector3(0, 2500, 3000), Vector3(0, 2500, 0), true, level)
		var prey := _spawn("mig21bis", Vector3(300, 2500, 0), Vector3(300, 2500, -3000), false, PILOT.Skill.NOVICE)
		prey.pilot.hold_fire = true
		prey.invulnerable = 0.0
		prey.max_health = 100000
		var tracked := 0
		var shots := 0
		var fled := false
		for i in SECOND * 60:
			await _step(1)
			if jet.dead:
				break
			tracked += int(jet.targeting.tracked == prey)
			shots += int(jet.fire_gun or jet.fire_missile)
			fled = fled or jet.pilot.mode == PILOT.Mode.FLEE
		_check("Without ground targets a %s dogfights: on target %d%% of the time, %d ticks of fire" % [_title(level), tracked / 36.0, shots], tracked > SECOND * 20 and not fled and not jet.dead)
		await _clear()


## A-10Cs follow the orders of a mission among themselves, complete and distant ones.
func _orders() -> void:
	for distant: bool in [false, true]:
		var kind := "Distant" if distant else "Complete"
		var lead := _spawn("a10c", Vector3(0, 1800, 4000), Vector3(0, 1800, 0), false)
		var wing := [_spawn("a10c", Vector3(150, 1800, 4200), Vector3(150, 1800, 0), false), _spawn("a10c_timber", Vector3(-150, 1800, 4200), Vector3(-150, 1800, 0), false)]
		if distant:
			for jet in [lead] + wing:
				battle._swap(jet)
		lead.pilot.follow_route([Vector3(0, 1800, -2000), Vector3(-2500, 1800, -2000), Vector3(-2500, 1800, 2500), Vector3(0, 1800, 2500)], 400.0, 160.0, true)
		wing[0].pilot.hold_formation(lead, Vector3(50, 0, 50))
		wing[1].pilot.hold_formation(lead, Vector3(-50, 0, 50))
		await _step(SECOND * 30)
		var far := [0.0, 0.0]
		for i in SECOND * 5:
			await _step(1)
			for side in 2:
				var place: Vector3 = lead.current_position() + lead.global_basis * Vector3(50 if side == 0 else -50, 0, 50)
				far[side] = maxf(far[side], wing[side].current_position().distance_to(place))
		_check("%s A-10Cs hold formation on their leader: within %d and %d m" % [kind, far[0], far[1]], far.max() < 90.0)
		lead.health = 1000.0
		lead.pilot._air_skill = lead.pilot._air_skill.merged({"evade": 1.0}, true)
		var spot: Vector3 = lead.current_position()
		battle.launch(Transform3D(Basis.looking_at(Vector3(300, 0, -1300)), spot + Vector3(0, 0, 1300)), 500.0, lead)
		var time := await _step_until(func(): return lead.pilot.mode == PILOT.Mode.EVADE, 3.0)
		_check("A missile interrupts the route of a %s one after %.1f s" % [kind.to_lower(), time], time < 2.0)
		await _clear()


func _bombs() -> void:
	for level: int in skills:
		for hostile: bool in [false, true]:
			var depot := _place("depot", FIELD, not hostile)
			var column := _place("tank", FIELD + Vector3(30, 0, 160), not hostile)
			var friend := _place("tank", FIELD + Vector3(-40, 0, -120), hostile)
			var bomber := _spawn("b29", FIELD + Vector3(1500, 1500, 5200), FIELD + Vector3(1500, 1500, 0), hostile, level)
			var bank := 0.0
			var bombs := {}
			var time := 0.0
			while time < 240.0 and not (depot.dead and column.dead):
				await _step(6)
				time += 0.1
				bank = maxf(bank, absf(atan2(bomber.global_basis.x.y, bomber.global_basis.y.y)))
				for bomb in get_tree().get_nodes_in_group("bombs"):
					bombs[bomb.get_instance_id()] = true
			_check("%s %s bombed a depot and a tank in %.0f s with %d bombs" % ["Enemy" if hostile else "Allied", _title(level), time, bombs.size()], depot.dead and column.dead)
			_check("It banked %d degrees at most at %d m, and its own side was not hurt" % [rad_to_deg(bank), bomber.global_position.y], bank < 0.7 and friend.health == friend.max_health and absf(bomber.global_position.y - FIELD.y - 1500) < 500.0)
			await _clear()


## Bombers that arrive together, as add_squadron() places them, stay clear of each other.
func _squadron() -> void:
	var depot := _place("depot", FIELD)
	_place("tank", FIELD + Vector3(-50, 0, 120))
	_place("tank", FIELD + Vector3(60, 0, -80))
	var bombers := []
	for pose: Transform3D in world._wing_poses(Vector2(FIELD.x + 600, FIELD.z + 5200), 4, FIELD + Vector3.UP * 1500.0, 1500.0):
		bombers.append(world._spawn_ai(PILOT.Skill.PILOT, "b29", pose, false))
	var touched := false
	var widest := 0.0
	var falling := {}
	var seconds := 0.0
	while seconds < 120.0 and not (get_tree().get_nodes_in_group("surface").all(func(unit): return not unit.alive) and bombers.all(func(one): return one.pilot.bombs_left == 0)):
		await _step(6)
		seconds += 0.1
		for bomb in get_tree().get_nodes_in_group("bombs"):
			falling[bomb.get_instance_id()] = true
		for i in 4:
			for k in i:
				var gap: float = bombers[i].global_position.distance_to(bombers[k].global_position)
				# A B-29 is 43 m wide and 9 m high.
				touched = touched or (gap < 45.0 and absf(bombers[i].global_position.y - bombers[k].global_position.y) < 10.0)
				widest = maxf(widest, gap)
	var down := get_tree().get_nodes_in_group("surface").filter(func(unit): return not unit.alive).size()
	_check("Four B-29s destroyed %d of 3 in %.0f s with %d bombs" % [down, seconds, falling.size()], depot.dead and down >= 2)
	_check("They stayed clear of each other and within %d m" % widest, not touched and widest < 700.0)
	await _clear()


func _boat() -> void:
	var boat := _place("patrol_boat", Vector3(0, 0, 5500))
	boat.follow_route([Vector3(0, 0, 4700), Vector3(900, 0, 4700)], true)
	boat.defense.rules = boat.defense.rules.merged({"range": 0.0}, true)
	var jet := _spawn("b29", Vector3(-4500, 1200, 5600), Vector3(0, 1200, 5600), false, PILOT.Skill.ACE)
	var took := await _step_until(func(): return boat.dead, 300.0)
	_check("It sinks a moving boat after %.0f s" % took, boat.dead)
	# Nothing left: it stays over the map and in the air.
	var safe := true
	for second in 120:
		await _step(SECOND)
		safe = safe and is_instance_valid(jet) and not jet.dead and not jet.out_of_bounds
	_check("With nothing left to bomb it circles over the map", safe and get_tree().get_nodes_in_group("bombs").is_empty())
	await _clear()
	var target := _place("depot", FIELD)
	target.max_health = 100000
	var leader := _spawn("b29", FIELD + Vector3(0, 1500, 6000), FIELD + Vector3(0, 1500, 0), false)
	var wing := _spawn("b29", FIELD + Vector3(110, 1500, 6090), FIELD + Vector3(110, 1500, 90), false)
	wing.pilot.hold_formation(leader, Vector3(110, 0, 90))
	await _step_until(func(): return leader.pilot.bombs_left > 0, 60.0)
	await _step(3)
	_check("A bomber in formation drops with its leader", leader.pilot.bombs_left > 0 and wing.pilot.bombs_left > 0)
	await _clear()


func _turrets() -> void:
	var bomber := _spawn("b29", Vector3(0, 3000, 0), Vector3(0, 3000, -100), false)
	bomber.set_physics_process(false)
	bomber.velocity = Vector3.ZERO
	var fired := 0
	var hit := 0
	var damage := 0.0
	for side: Vector3 in [Vector3(0, 200, -600), Vector3(0, 250, 600), Vector3(600, -250, 0), Vector3(-500, 60, 60), Vector3(0, 0, 700)]:
		var prey := _spawn("f35a", bomber.global_position + side, bomber.global_position + side * 2.0)
		prey.set_physics_process(false)
		prey.invulnerable = 0.0
		prey.max_health = 100000
		prey.velocity = Vector3.ZERO
		bomber.turrets.rounds_fired = 0
		bomber.turrets.rounds_hit = 0
		for i in SECOND * 60:
			bomber.turrets.step(1.0 / 60.0)
			if i % 20 == 0:
				await _step(1)
		await _step(SECOND)
		var aiming: Array = bomber.turrets.turrets.filter(func(turret): return turret.prey == prey).map(func(turret): return turret.rules.part)
		_check("At %s these fire: %s, %d rounds a minute" % [side, ", ".join(aiming), bomber.turrets.rounds_fired], not aiming.is_empty() and bomber.turrets.rounds_fired > 100)
		for turret in bomber.turrets.turrets:
			if turret.prey != prey:
				continue
			# The barrels of the model have to point where the gunner aims.
			var node: Node3D = bomber.model._parts[turret.rules.part.to_lower() + "_pitch"]
			var off := (-node.global_basis.z).angle_to(prey.global_position - node.global_position)
			_check("The barrels of %s point at it, %.1f degrees off" % [turret.rules.part, rad_to_deg(off)], off < 0.12)
		fired += bomber.turrets.rounds_fired
		hit += bomber.turrets.rounds_hit
		damage += prey.max_health - prey.health
		prey.queue_free()
		await _step(2)
	_check("%.1f%% of %d rounds hit" % [100.0 * hit / fired, fired], hit > fired * 0.035 and hit < fired * 0.065)
	_check("Every one of those did its damage: %.1f" % damage, absf(damage - hit * 0.5 * TARGET.DUEL_DAMAGE) < 0.8)
	var before: int = bomber.turrets.rounds_fired
	battle.cease_fire = true
	await _step(SECOND)
	_check("They hold fire in a cutscene", bomber.turrets.rounds_fired == before)
	battle.cease_fire = false
	# The whole hull can be hit, out to the wingtips and the tail.
	var at := bomber.global_position
	var ends := [Vector3(20, 1.1, 0), Vector3(-20, 1.1, 0), Vector3(0, 5, 15), Vector3(0, 0, -11)]
	_check("Rounds hit its wingtips, tail and nose", ends.all(func(spot): return TARGET.strike_point(bomber, at + spot + Vector3(0, 300, 0), at + spot - Vector3(0, 300, 0)) != null))
	await _clear()


## In a large battle most aircraft are only simulated.
func _far() -> void:
	battle.player = player
	var crowd: Array = []
	for i in 40:
		crowd.append(_spawn("f35a", player.global_position + Vector3(i * 30.0 - 600, 300, -400), player.global_position + Vector3(0, 300, -4000), false, PILOT.Skill.NOVICE))
	for jet in crowd:
		jet.pilot.hold_fire = true
		jet.pilot.follow_route([Vector3(0, 6000, 5000), Vector3(1000, 6000, 6000)], 300.0, 0.0, true)
	var depot := _place("depot", FIELD, true)
	var tank := _place("tank", FIELD + Vector3(500, 0, -500), false)
	var bomber := _spawn("b29", FIELD + Vector3(-4200, 1500, 0), FIELD + Vector3(0, 1500, 0), false)
	var attacker := _spawn("a10c", FIELD + Vector3(0, 900, -4300), FIELD + Vector3(0, 900, 0), true)
	await _step(SECOND)
	_check("Both are simulated at a distance", not bomber.detailed and not attacker.detailed)
	var fired := 0
	var time := 0.0
	while time < 200.0 and not (depot.dead and tank.dead):
		await _step(6)
		time += 0.1
		if is_instance_valid(bomber):
			fired = maxi(fired, bomber.turrets.rounds_fired)
	_check("The distant bomber destroyed the depot and the distant A-10C the tank, within %.0f s" % time, depot.dead and tank.dead)
	print("The turrets fired %d rounds" % fired)
