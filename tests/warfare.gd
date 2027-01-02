extends Node
## Run with --headless --fixed-fps 60 res://tests/warfare.tscn.
## Add -- --part=maps, units, defenses, digging, capture, operation, support, air, entry, escorts, guards, losses, hiring, airports, traffic,
## traffic_bomber, traffic_attacker, crowd, gather, landing, service, radio, player or menu to run one part.
##
## war_watch.gd plays whole wars to judge the balance, and war_shots.gd takes pictures.

const WARFARE := preload("res://scenes/flight/endless_warfare.tscn")
const SETUP := preload("res://scripts/world/warfare_setup.gd")
const GROUND := preload("res://scripts/world/battleground.gd")
const WAR_MAP := preload("res://scripts/warfare/war_map.gd")
const MODELS := preload("res://scripts/warfare/placeholder_models.gd")
const CATALOG := preload("res://scripts/surface/surface_catalog.gd")
const SUPPORT := preload("res://scripts/warfare/support.gd")
const PLAN := preload("res://scripts/warfare/airfield_plan.gd")
const RUN := preload("res://scripts/warfare/ground_run.gd")
const PILOT := preload("res://scripts/ai/enemy_pilot.gd")
const AIRCRAFT := preload("res://scripts/player/aircraft_catalog.gd")
const TERRAIN := preload("res://scripts/world/terrain.gd")
const MENU := "res://scenes/ui/main_menu.tscn"
const SECOND := 60

var world: Node3D
var front: Node3D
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
	seed(7117)
	Settings.config_path = "user://test_settings.cfg"
	Settings.selected_aircraft = "f35a"
	for part: Array in [["maps", _maps], ["units", _units], ["defenses", _defenses], ["digging", _digging], ["capture", _capture], ["operation", _operation],
			["support", _support], ["air", _air], ["entry", _entry], ["escorts", _escorts], ["guards", _guards], ["losses", _losses], ["hiring", _hiring], ["airports", _airports], ["traffic", _traffic], ["traffic_bomber", _traffic_bomber], ["traffic_attacker", _traffic_attacker], ["crowd", _crowd], ["gather", _gather], ["landing", _landing],
			["service", _service], ["radio", _radio], ["player", _player], ["menu", _menu]]:
		if _wants(part[0]):
			await part[1].call()
			await _unload()
	print("WARFARE RESULT fail=", failures)
	get_tree().quit(1 if failures else 0)


func _step(frames: int) -> void:
	for frame in frames:
		await get_tree().physics_frame


func _step_until(done: Callable, seconds: float) -> float:
	var frames := 0
	while not done.call() and frames < seconds * SECOND:
		await _step(1)
		frames += 1
	return frames / float(SECOND)


func _load(map: String, setup := {}) -> void:
	await _unload()
	Settings.battlegrounds.warfare = GROUND.normalize({"map": map})
	Settings.warfare_setup = SETUP.normalize({"size": "small", "air": "low"}.merged(setup, true))
	world = WARFARE.instantiate()
	add_child(world)
	front = world.front
	world.jet.invulnerable = INF
	world.jet.set_physics_process(false)
	await _step(2)


func _unload() -> void:
	if world:
		for child in get_children(): # Bombs and effects included.
			child.queue_free()
		world = null
		front = null
		await _step(3)


## Nobody moves unless the test says so: no jets, no groups and no supply.
func _peace() -> void:
	for side: bool in world.wings:
		world.wings[side].disband()
		world.wings[side].flights.clear()
		world.wings[side].guards_army = false
		front.commanders[side].supply = 0.0
		front.commanders[side].income = 0.0
	for group in front.groups.duplicate():
		if not group.fixed:
			for unit in group.units.duplicate():
				unit.take_shell(9999.0)
	await _step(3)


func _sector(hostile: bool, kind: String) -> RefCounted:
	for sector in front.sectors:
		if sector.is_enemy == hostile and sector.kind == kind:
			return sector
	return null


func _fell(units: Array) -> void:
	for unit in units.duplicate():
		unit.take_shell(9999.0)


# --- Parts ---

func _maps() -> void:
	for id: String in GROUND.MAPS:
		var terrain := TERRAIN.new()
		terrain.stage = load(GROUND.MAPS[id].stage)
		add_child(terrain)
		await _step(1)
		var map := WAR_MAP.new(terrain)
		var rules := SETUP.rules(SETUP.DEFAULTS, 1, id)
		var fewest := 99
		var placed := true
		var fair := true
		var linked := true
		var reachable := true
		var counts := {}
		var fields_ok := true
		var apart := true
		var closest := INF
		for war_seed in 6:
			map.lay_out(rules.land, rules.sea, war_seed)
			fewest = mini(fewest, map.sites.size())
			var hostile := map.sites.filter(func(site): return site.hostile).size()
			fair = fair and absi(hostile * 2 - map.sites.size()) <= 2
			for side: bool in [false, true]:
				fields_ok = fields_ok and map.airfields.any(func(field): return map.sites[field.site].hostile == side and map.sites[field.site].kind in ["headquarters", "harbor"])
			for field in map.airfields:
				counts[field.runways] = true
				for other in map.airfields:
					apart = apart and (other == field or other.at.distance_to(field.at) >= WAR_MAP.AIRFIELD_GAPS[-1])
					closest = minf(closest, INF if other == field else other.at.distance_to(field.at))
				for site in map.sites:
					var place: Vector2 = ((site.at - field.at) as Vector2).rotated(field.yaw).abs() - PLAN.half_size(field.runways)
					apart = apart and place.max(Vector2.ZERO).length() > 650.0
			for naval: bool in [false, true]:
				var own: Array[int] = []
				for i in map.sites.size():
					if map.sites[i].naval == naval:
						own.append(i)
				if own.is_empty():
					continue
				linked = linked and map._is_connected(own)
				for i in own:
					var site = map.sites[i]
					var ground: float = terrain.surface_height(site.at.x, site.at.y)
					placed = placed and (ground < -5.0 if naval else ground > 0.0) and absf(site.at.x) <= WAR_MAP.AREA.x + 200.0
					for other in site.links:
						reachable = reachable and map.find_way(site.at, map.sites[other].at, naval) != null
		_check("%s always has room for %d sectors, at least %d" % [GROUND.MAPS[id].name, rules.land + rules.sea, fewest], fewest >= 7)
		_check("  on dry or open ground, shared fairly, connected and within reach", placed and fair and linked and reachable)
		_check("  airfields are spread out, never closer than %.1f km" % (closest * 0.001), closest > (10000.0 if id == "farmland" else 4500.0))
		_check("  both headquarters have an airfield, clear of sectors and other airfields, with %s runways" % str(counts.keys()), fields_ok and apart and counts.keys().all(func(count): return count >= 1 and count <= 4))
		var most := SETUP.rules(SETUP.DEFAULTS.merged({"size": "huge"}, true), 1, id)
		fewest = 99
		linked = true
		for war_seed in 6:
			map.lay_out(most.land, most.sea, war_seed)
			fewest = mini(fewest, map.sites.size())
			for naval: bool in [false, true]:
				var own: Array[int] = []
				own.assign(range(map.sites.size()).filter(func(i): return map.sites[i].naval == naval))
				linked = linked and (own.is_empty() or map._is_connected(own))
				fields_ok = fields_ok and [false, true].all(func(side): return map.airfields.any(func(field): return map.sites[field.site].hostile == side))
		_check("  huge armies fight over %d, at least %d" % [most.land + most.sea, fewest], fewest >= (7 if id == "highlands" else most.land + most.sea) and most.land + most.sea <= WAR_MAP.NAMES.size() and linked and fields_ok)
		map.lay_out(rules.land, rules.sea, 3)
		var print_of := func(): return [map.sites.map(func(site): return [site.at, site.kind, site.hostile]), map.airfields.map(func(field): return [field.at, field.yaw, field.runways])]
		var first: Array = print_of.call()
		map.lay_out(rules.land, rules.sea, 3)
		_check("  the same seed gives the same front", first == print_of.call())
		_level_ground(terrain, map)
		terrain.queue_free()
		await _step(1)


## The ground under the airfields, and the ways of jets over the land around them.
func _level_ground(terrain: Node3D, map: RefCounted) -> void:
	var spots: Array[Vector2] = []
	for i in 300:
		spots.append(Vector2(randf_range(-12000, 12000), randf_range(-12000, 12000)))
	var before := spots.map(func(at): return terrain.surface_height(at.x, at.y))
	var fields: Array = map.airfields.filter(func(field): return not field.naval)
	terrain.level(fields.map(func(field): return field.ground()))
	var level := true
	var clear := 1.0e6
	for field in map.airfields:
		var half := PLAN.half_size(field.runways)
		for i in 300:
			var at: Vector2 = field.at + (Vector2(randf_range(-1, 1), randf_range(-1, 1)) * half).rotated(-field.yaw)
			level = level and (field.naval or absf(terrain.surface_height(at.x, at.y) - field.height) < 0.01)
			level = level and (not field.naval or terrain.surface_height(at.x, at.y) < -8.0)
		var frame := Transform3D(Basis(Vector3.UP, field.yaw), Vector3(field.at.x, field.height, field.at.y))
		for runway: int in field.runways:
			var ways := [PLAN.departure(field.runways, runway, 450.0), PLAN.approach(field.runways, runway, PLAN.holding(field.runways, runway)[-1], Vector3.FORWARD)]
			for way: Curve3D in ways:
				for along in range(0, int(way.get_baked_length()), 60):
					var at: Vector3 = frame * way.sample_baked(along)
					if at.y > field.height + 25.0:
						clear = minf(clear, at.y - maxf(terrain.surface_height(at.x, at.z), 0.0))
	_check("  the ground under every airfield is level, and jets clear the land on their way by %d m" % clear, level and clear > 15.0)
	terrain.level([])
	_check("  and it can be put back", range(spots.size()).all(func(i): return terrain.surface_height(spots[i].x, spots[i].y) == before[i]))


func _units() -> void:
	var complete := true
	var heaviest := 0
	for kind: String in CATALOG.KINDS:
		var mesh := MODELS.mesh_of(kind)
		complete = complete and mesh.get_surface_count() == 1 and mesh.surface_get_format(0) & Mesh.ARRAY_FORMAT_COLOR
		heaviest = maxi(heaviest, mesh.get_faces().size() / 3)
	_check("Every kind has a model of one surface with colors, %d triangles at most" % heaviest, complete and heaviest < 9000)

	await _load("farmland")
	await _peace()
	var home: RefCounted = front.headquarters(false)
	var far: RefCounted = front.headquarters(true)
	# What kills a bunker. 1.0 is a round of the cannon, and the others are those of the real weapons.
	var bunker: Node3D = front._raise("bunker", true, far.at + Vector2(400, 400), 0.0)
	for round in 60:
		bunker.take_damage(1.0)
	_check("60 cannon rounds leave a bunker standing", bunker.alive and bunker.health > bunker.max_health * 0.6)
	var missile_kills := 0
	while bunker.alive and missile_kills < 50:
		bunker.take_damage(preload("res://scripts/weapons/missile.gd").DAMAGE, true)
		missile_kills += 1
	_check("It takes several missiles, %d after that" % missile_kills, missile_kills >= 3)
	var other: Node3D = front._raise("bunker", true, far.at + Vector2(400, -400), 0.0)
	other.take_bomb(other.max_health * 0.99)
	var close_call: bool = other.alive
	other.take_bomb(1.0)
	_check("Bombs do all of their damage", close_call and not other.alive)

	Global.score = 0
	var tank: Node3D = front._raise("tank", true, far.at + Vector2(600, 0), 0.0)
	tank.take_shell(99.0)
	var unpaid: bool = Global.score == 0 and not tank.alive
	tank = front._raise("tank", true, far.at + Vector2(600, 60), 0.0)
	tank.take_damage(99.0, true)
	_check("Only what falls from the air scores", unpaid and Global.score == tank.spec.score)
	_check("A wreck is no target any more", not tank.is_in_group("targets") and not front.units.has(tank))

	# Digging in does not help against missiles.
	var needed := {}
	for kind: String in ["tank", "apc", "aa", "sam", "gun_pit", "howitzer", "infantry"]:
		var prey: Node3D = front._raise(kind, true, far.at + Vector2(700, 0), 0.0)
		prey.dug = 1.0
		needed[kind] = 0
		while prey.alive and needed[kind] < 9:
			prey.take_damage(preload("res://scripts/weapons/missile.gd").DAMAGE, true)
			needed[kind] += 1
	_check("Two missiles destroy a tank and one any other vehicle, dug in or not: %s" % needed, needed.tank == 2 and needed.keys().all(func(kind): return kind == "tank" or needed[kind] == 1))

	# The same weapons tell sides apart after a unit changes hands.
	var post: Node3D = front._raise("gun_pit", true, home.at + Vector2(500, 0), 0.0)
	post.change_side(false)
	_check("A captured gun fights for the other side", post.is_in_group("friendlies") and post.is_in_group("allies") and not post.is_in_group("targets")
		and post.target_group == &"targets" and post.collision_layer & 2 and not post.collision_layer & 8)

	# Two tanks that face each other on open ground.
	var duel := [front.raise_group("armor", false, home.at + Vector2(1500, 0), 0.0), front.raise_group("armor", true, home.at + Vector2(1500, -900), PI)]
	for group in duel:
		group.sector = home
	await _step_until(func(): return duel.any(func(group): return group.strength < group.full_strength * 0.5), 120.0)
	_check("Groups in sight of each other fight", duel.any(func(group): return group.strength < group.full_strength * 0.5))

	# What the player looks at moves evenly, near or far. The war steps distant units 6 times a second.
	for group in duel:
		_fell(group.units)
	await _step(2)
	var runner: RefCounted = front.raise_group("armor", false, home.at, 0.0)
	runner.go_to(far, false)
	await _step(SECOND * 4)
	for near: bool in [true, false]:
		world.jet.global_position = runner.center + Vector3(0.0, 500.0, 0.0 if near else 6000.0)
		await _step(front.NEAR_TICKS + 1)
		var leader: Node3D = runner.units[0]
		var jolt := 0.0
		var turn := 0.0
		var raw := 0.0
		var before: Vector3 = leader.current_position()
		var old := leader.global_position
		var heading := leader.global_rotation.y
		for i in 90:
			await _step(1)
			var even: Vector3 = leader.velocity / SECOND
			jolt = maxf(jolt, (leader.current_position() - before - even).length())
			raw = maxf(raw, leader.global_position.distance_to(old))
			turn = maxf(turn, absf(angle_difference(heading, leader.global_rotation.y)))
			before = leader.current_position()
			old = leader.global_position
			heading = leader.global_rotation.y
		_check("A %s tank moves evenly (off by %.2f m at most, its body by %.2f m, turns by %.3f at a time)" % ["near" if near else "distant", jolt, raw, turn],
			jolt < 0.5 and leader.velocity.length() > 5.0 and (not near or (raw < 1.2 and turn < 0.03)))

	# A howitzer fires in a high arc, and its shell throws up earth.
	var gun: Node3D = front._raise("howitzer", false, home.at, 0.0)
	var mark: Node3D = front._raise("depot", true, home.at + Vector2(0, -3000), 0.0)
	world.jet.global_position = gun.global_position + Vector3(0.0, 800.0, 0.0)
	front._flying.clear()
	front.fire(gun, mark, gun.arms, true)
	var written: int = front._next_shell * 20
	_check("The shell of a howitzer flies in an arc", front._shells._data[written] > 2.0 and front._flying.size() == 1)
	var puffs: int = front._next_plume
	front._explode(mark.global_position, gun.arms.blast, true)
	_check("  and throws up earth and smoke", posmod(front._next_plume - puffs, front.PLUME_SLOTS) == front.SPLASH_PUFFS + front.SMOKE_PUFFS)

	# Flak around a hostile AI jet. It costs next to nothing, and stays away from the player.
	var site: Node3D = front._raise("gun_pit", false, home.at + Vector2(600, 0), 0.0)
	var flier: CharacterBody3D = world._spawn_ai(PILOT.Skill.NOVICE, "mig29a", Transform3D(Basis.IDENTITY, site.global_position + Vector3.UP * 1500.0), true)
	flier.set_physics_process(false)
	front.set_physics_process(false)
	_check("A gun finds the hostile jet above it", front._flak_target(site) == flier)
	flier.invulnerable = 0.0
	for near: bool in [false, true]:
		world.jet.global_position = flier.global_position + Vector3(80.0 if near else 2000.0, 0.0, 0.0)
		flier.health = flier.max_health
		front._flak.clear()
		for i in 10:
			front._flak.append({"prey": flier, "aside": Vector3(0.0, 30.0 if i < 5 else 100.0, 0.0), "until": 0.0})
		var shown: int = front._next_plume
		front._burst_flak()
		var lost: float = 1.0 - flier.health / flier.max_health
		if near:
			_check("  but not right beside the player", lost == 0.0 and front._next_plume == shown)
		else:
			_check("  and five close bursts of ten cost it %.2f%%" % (lost * 100.0), absf(lost - 0.005) < 0.0001 and posmod(front._next_plume - shown, front.PLUME_SLOTS) == 10)
	front.set_physics_process(true)
	world.dismiss(flier)

	# Across the water.
	await _load("archipelago")
	await _peace()
	var water := Vector2.ZERO
	var from: Vector2 = front.headquarters(false).at
	for i in 400:
		var at := from + Vector2.from_angle(i * 0.7) * (500.0 + i * 20.0)
		if world.terrain.surface_height(at.x, at.y) < -8.0:
			water = at
			break
	var army: RefCounted = front.raise_group("infantry", false, from, 0.0)
	var boats: int = army.units.filter(func(unit): return unit.look == "landing_craft").size()
	_check("Infantry on foot has no boats ashore", boats == 0)
	var craft: Node3D = front._raise("tank", false, water, 0.0)
	_check("A tank on the water is a landing craft", craft.look == "landing_craft" and craft.afloat and absf(craft.global_position.y - craft.spec.size.y * 0.5) < 0.1)
	army.go_to(front.headquarters(true), false)
	await _step(20)
	_check("Squads on the march ride in trucks", army.units.filter(func(unit): return unit.kind == "infantry").all(func(unit): return unit.look == "truck"))
	await _step(25 * SECOND)
	var sides := {-1.0: 0, 1.0: 0}
	for unit in army.units:
		var at := Vector2(unit.global_position.x, unit.global_position.z)
		var near: float = army._way.get_closest_offset(at)
		var along: Vector2 = army._way.sample_baked(near + 20.0) - army._way.sample_baked(maxf(near - 20.0, 0.0))
		var out: float = along.normalized().orthogonal().dot(at - army._way.sample_baked(near))
		if absf(out) > 8.0:
			sides[signf(out)] += 1
	_check("A group marches in two files (%d and %d)" % [sides[-1.0], sides[1.0]], sides[-1.0] >= 2 and sides[1.0] >= 2)
	var armor: RefCounted = front.raise_group("armor", false, from, 0.0)
	armor.attacking = true
	armor.state = armor.State.FIGHT
	armor._line_up()
	var tanks: Array = armor.units.filter(func(unit): return unit.kind == "tank").map(func(unit): return unit.goal.y)
	var raised := 0
	for slot in front.DUST_SLOTS:
		raised += 1 if front._dust._data[slot * 20 + 17] > 0.0 else 0
	_check("Vehicles on the march raise dust (%d puffs)" % raised, raised > 10 or world.battle._eye().distance_to(army.center) > front.DUST_RANGE)
	_check("Armor attacks in a wedge", tanks[1] < tanks[0] - 10.0 and tanks[2] < tanks[3] - 10.0)


## Few groups have an anti-air gun, and few guns go for the player at a time.
func _defenses() -> void:
	await _load("farmland")
	await _peace()
	var guns := func(group): return group.units.filter(func(unit): return unit.defense != null).size()
	var army := []
	for i in 8:
		army.append(front.raise_group(["armor", "infantry", "artillery"][i % 3], true, front.headquarters(true).at, 0.0))
	_check("Two of eight groups have an anti-air gun", army.filter(func(group): return guns.call(group) == 1).size() == 2 and army.all(func(group): return guns.call(group) <= 1))
	for group in army.filter(func(group): return guns.call(group) == 1).slice(0, 1):
		_fell(group.units.filter(func(unit): return unit.kind == "aa"))
	army.append(front.raise_group("armor", true, front.headquarters(true).at, 0.0))
	_check("  and the next group replaces a lost one", guns.call(army[-1]) == 1)
	for group in army:
		_fell(group.units)
	await _step(3)

	var player: CharacterBody3D = world.jet
	player.max_health = 1.0e6
	var spot: Vector3 = front.headquarters(true).position + Vector3(9000.0, 0.0, 0.0)
	var site := []
	for i in 5:
		site.append(front._raise("aa", true, Vector2(spot.x + i * 60.0, spot.z), 0.0))
		site.append(front._raise("sam", true, Vector2(spot.x + i * 60.0, spot.z + 1800.0), 0.0))
	var after := func(units: Array, kind: String): return units.filter(func(unit): return is_instance_valid(unit) and unit.kind == kind and unit.defense.target == player).size()
	player.global_position = Vector3(spot.x + 120.0, spot.y + 900.0, spot.z)
	player.velocity = Vector3.ZERO
	player.invulnerable = 0.0
	await _step(SECOND * 2)
	_check("Two guns and one launcher of ten go for the player at a time", after.call(site, "aa") == 2 and after.call(site, "sam") == 1)
	var gunner: Node3D = site.filter(func(unit): return unit.kind == "aa" and unit.defense.target == player)[0]
	gunner.take_shell(999.0)
	await _step(SECOND)
	_check("  and another takes over when one is gone", after.call(site, "aa") == 2)
	_check("They take longer to aim at the player, and aim worse", gunner.defense._rules_for(player).spread > gunner.defense.rules.spread * 2.0 and gunner.defense._rules_for(player).delay > gunner.defense.rules.delay)
	var home: RefCounted = front.headquarters(true)
	player.global_position = home.position + Vector3(0.0, 2200.0, 0.0)
	await _step(SECOND * 2)
	_check("A headquarters uses all it has", after.call(home.buildings, "sam") == 2)
	player.invulnerable = INF
	await _step(SECOND)
	_check("Nobody is after a jet that cannot be hurt", get_tree().get_node_count_in_group(&"guns_on_player") + get_tree().get_node_count_in_group(&"launchers_on_player") == 0)


func _digging() -> void:
	await _load("farmland")
	await _peace()
	var home: RefCounted = front.headquarters(false)
	var group: RefCounted = front.raise_group("infantry", false, home.at, 0.0)
	group.sector = home
	group._hold(home.stand_point(group))
	front.commanders[false].army = 0
	var squad: Node3D = group.units[0]
	var took := await _step_until(func(): return group.units.all(func(unit): return unit.dug == 1.0), 90.0)
	_check("A group on guard digs in by itself, in %.0f s" % took, group.is_dug_in() and took < 89.0)
	_check("The earthworks can be seen", squad._works >= 0 and squad._works_look == "foxholes")
	var before: float = squad.health
	squad.take_shell(1.0)
	var sheltered: float = before - squad.health
	squad.dug = 0.0
	before = squad.health
	squad.take_shell(1.0)
	_check("That halves the damage", is_equal_approx(sheltered, (before - squad.health) * 0.5))
	squad.dug = 1.0
	var works: int = front._works.size()
	var spot: Vector3 = squad.global_position
	var target: RefCounted = home.links[0]
	group.go_to(target, false)
	_check("Marching off needs an order only", group.state == group.State.MARCH)
	await _step(SECOND * 8)
	_check("They leave their holes behind", squad.dug == 0.0 and front._works.size() > works and squad.global_position.distance_to(spot) > 40.0)

	# Outnumbered in an attack, a group stops and digs in where it is.
	var enemy: RefCounted = front.headquarters(true)
	var at: Vector2 = enemy.at + Vector2(0.0, 1900.0)
	var few: RefCounted = front.raise_group("armor", false, front.map.open_spot(at, false), 0.0)
	for unit in few.units:
		unit.max_health = 400.0 # It has to last.
	_fell(few.units.slice(4))
	few.sector = enemy
	few.attacking = true
	few.state = few.State.MARCH
	few._set_out()
	took = await _step_until(func(): return few.units.any(func(unit): return unit.dug > 0.9), 100.0)
	_check("An attack that is stuck digs in, after %.0f s" % took, few.pinned > 0.0 and few.is_dug_in())


func _capture() -> void:
	await _load("farmland")
	await _peace()
	var target: RefCounted
	for sector in front.sectors:
		if sector.is_enemy and sector.kind == "factory":
			target = sector
	var fallen := []
	front.sector_captured.connect(func(sector): fallen.append(sector))
	_check("An enemy factory pays as long as it stands", target.factory_runs())
	var rate: float = front.commanders[true].rate()
	front.commanders[true].income = 1.0
	rate = front.commanders[true].rate()
	target.buildings[0].take_bomb(999.0)
	_check("Bombing it costs the enemy supply", not target.factory_runs() and front.commanders[true].rate() < rate - 0.3)
	front.commanders[true].income = 0.0
	var camp := _sector(true, "base")
	var raised: bool = camp.raises_troops()
	camp.buildings[0].take_bomb(999.0)
	_check("A bombed base raises no groups", raised and not camp.raises_troops())

	var group: RefCounted = front.raise_group("armor", false, target.at + Vector2(0, 250), 0.0)
	for unit in group.units:
		unit.max_health = 900.0
	group.sector = target
	group.attacking = true
	await _step(SECOND * 5)
	_check("A garrison keeps it from falling", target.contested and target.progress == 0.0 and not target.garrison.is_lost())
	front.set_physics_process(false) # Or the commander would send it elsewhere.
	_fell(target.garrison.units)
	var depot: Node3D = target.buildings[1]
	var took := 0.0
	while target.is_enemy and took < 60.0:
		target.step(0.5)
		took += 0.5
	_check("Without one it falls in %.0f s" % took, took > 15.0 and took < 40.0 and fallen == [target])
	_check("What still stands goes over with it", depot.alive and not depot.is_enemy and depot.is_in_group("allies"))
	_check("It is no place to raise troops yet, and has no garrison", target.garrison.is_lost() and not target.garrison.is_enemy)
	target._rebuild_in = 0.0
	target.step(0.5)
	_check("Ruins are rebuilt for the new owner, the factory first", target.factory_runs() and not target.buildings[0].is_enemy)
	for i in 10:
		target._rebuild_in = 0.0
		target.step(0.5)
	await _step(3)
	_check("So are its guns", not target.garrison.is_lost() and target.buildings.all(func(unit): return is_instance_valid(unit) and unit.alive))

	# No army takes the headquarters while the enemy still holds most of the map.
	var general: RefCounted = front.commanders[false]
	_check("The headquarters is safe while the enemy holds the map", not general._may_storm(false))
	for sector in front.sectors:
		sector.is_enemy = sector == front.headquarters(true)
	_check("Once the rest has fallen it can be stormed", general._may_storm(false))


func _operation() -> void:
	await _load("ocean", {"size": "medium"})
	_check("The ocean has fleets only", front.sectors.all(func(sector): return sector.naval) and front.groups.all(func(group): return group.naval))
	var boats: int = front.units.size()
	var batches := {}
	_check("An operation starts with %d units at sea" % boats, boats > 15)
	await _step(SECOND * 2)
	var base: RefCounted = front.headquarters(true)
	base.progress = 1.0
	_fell(base.garrison.units)
	var group: RefCounted = front.raise_group("flotilla", false, base.at + Vector2(0, 500), 0.0)
	group.sector = base
	await _step_until(func(): return not front.running, 10.0)
	_check("Taking the headquarters wins the operation", world._won and world.interlude > 0.0 and world.hud.message.begins_with("OPERATION 1 WON"))
	await _step(1)
	_check("Every jet has left", world.wings.values().all(func(wing): return wing.flights.all(func(flight): return flight.jets.is_empty())))
	var income: float = front.commanders[true].income
	await _step_until(func(): return front.running, 15.0)
	_check("The next one begins with a stronger enemy", world.operation == 2 and front.commanders[true].income > income)
	await _step(2)
	var drawn := 0
	for look: String in front._batches:
		var batch = front._batches[look]
		batches[look] = batch
	drawn = front.units.size()
	_check("Nothing of the first is left", get_tree().get_nodes_in_group("surface").size() == drawn and front.losses[false] == 0
		and front.get_children().filter(func(node): return node.get_script() == front.AIRPORT).size() == front.airports.size())

	front.headquarters(false).progress = 1.0
	_fell(front.headquarters(false).garrison.units)
	front.raise_group("flotilla", true, front.headquarters(false).at + Vector2(0, -500), 0.0)
	for other in front.groups.duplicate():
		if not other.is_enemy and not other.fixed:
			_fell(other.units)
	await _step_until(func(): return not front.running, 10.0)
	await _step_until(func(): return front.running, 15.0)
	_check("A lost one starts over", not world._won and world.operation == 2)


func _support() -> void:
	await _load("farmland")
	await _peace()
	var support: RefCounted = world.support
	support.clear()
	var calls := []
	var ends := []
	support.called.connect(func(call): calls.append(call))
	support.closed.connect(func(call, done, helped): ends.append([call, done, helped]))
	var enemy: RefCounted = _sector(true, "strongpoint")
	if enemy == null:
		enemy = front.headquarters(true)
	var away: Vector2 = (front.headquarters(false).at - enemy.at).normalized()
	var group: RefCounted = front.raise_group("armor", false, front.map.open_spot(enemy.at + away * 2600.0, false), 0.0)
	for unit in group.units:
		unit.max_health = 900.0
	var foes: RefCounted = front.raise_group("armor", true, front.map.open_spot(enemy.at + away * 1500.0, false), 0.0)
	for unit in foes.units:
		unit.max_health = 900.0
	group.sector = enemy
	group.attacking = true
	group.pinned = 30.0
	group._look_around()
	support._look_in = 0.0
	support._listen()
	_check("A group that is stuck calls for support", calls.size() == 1 and calls[0].group == group and calls[0].kind in ["air", "bunker"])
	support.step(1.0)
	_check("Without a choice of the player the most urgent call is shown", support.selected == calls[0])
	await _step(2)
	_check("The HUD leads there", world.hud.waypoint != null and world.hud.waypoint_title.contains(group.title))
	_check("The radio passes it on", world.radio.queue.size() + (1 if world.radio.busy() else 0) > 0 if world.radio.has_method("busy") else true)
	support._listen()
	_check("One caller does not call twice", calls.size() == 1)

	var home: RefCounted = front.headquarters(false)
	support._call("defend", home.title, home, null, home.position, 10.0)
	support.next()
	var second: RefCounted = support.selected
	support.next()
	_check("The next call can be chosen, and the first again", second != calls[0] and support.selected == calls[0])
	home.contested = false
	support._follow_up(second)
	_check("A call ends when the danger has passed", ends.size() == 1 and ends[0][1] and not support.calls.has(second))

	world.jet.global_position = calls[0].at + Vector3.UP * 900.0
	Global.score = 0
	if calls[0].kind == "bunker":
		calls[0].target.take_bomb(999.0)
		Global.score = 0
	else:
		_fell(foes.units)
		_fell(enemy.garrison.units)
		group._look_around()
	support._follow_up(calls[0])
	_check("Helping out is rewarded", ends.size() == 2 and ends[1][1] and ends[1][2] and Global.score == SUPPORT.REWARDS[calls[0].kind])
	var late: RefCounted = support._call("air", "TEST", home, group, home.position, 100.0)
	late.since = -1000.0
	support._follow_up(late)
	_check("A call that nobody answers runs out", ends.size() == 3 and not ends[2][1])


func _air() -> void:
	await _load("farmland", {"air": "normal"})
	_check("Every aircraft to choose at an airport is ready", AIRCRAFT.get_all().all(func(spec): return spec.get("ai_only", false) or world.battle._models.has(spec.id)))
	var used: Node3D = world.battle.take_model("f14a", true)
	used.set_team(1.0)
	world.battle.return_model("f14a", used)
	_check("The player gets no model in the colors of a team", used != world.battle.take_model("f14a", true))
	var types: Array = SETUP.aircraft(world.setup)
	_check("Every aircraft of the war is ready before the first one flies", types.size() > 3 and types.all(func(id): return world.battle._flocks.has(id) and world.battle._models.has(id)))
	for side: bool in world.wings:
		world.wings[side].disband()
		for flight in world.wings[side].flights:
			flight.hired = false
			flight.skill = PILOT.Skill.PILOT
			flight.crew = flight.aircraft
			if flight.is_heavy():
				flight.wait = 0.0
			else:
				world.wings[side]._call_in(flight)
	await _step(SECOND * 3)
	var wings: Dictionary = world.wings
	_check("The general calls fighters and attackers of both sides out of nowhere", [false, true].all(func(side): return ["fighter", "attacker"].all(func(role): return not wings[side].flying(role).is_empty())))
	_check("Bombers have to come from an airport", [false, true].all(func(side): return wings[side].flying("bomber").is_empty() \
		and wings[side].flights.any(func(flight): return flight.role == "bomber" and flight.state == wings[side].State.GATHERING and not flight.jets.is_empty())))
	_check("  no flight is larger than a formation", SETUP.FLIGHTS.values().all(func(sides): return sides.values().all(func(list): return list.all(func(flight): return flight[2] <= world.WING_FORMATION.size()))))
	_check("  both sides can have as many, and more at every setting", SETUP.FLIGHTS.values().map(func(flights): return [false, true].map(func(side): return flights[side].reduce(func(jets, flight): return jets + flight[2], 0))) == [[12, 12], [18, 18], [24, 24]])
	var away: RefCounted = wings[true].flights.filter(func(flight): return flight.role == "bomber")[0]
	_skip_take_off(wings[true], away)
	await _step(SECOND * 2)
	var bombers: RefCounted = wings[true].flights.filter(func(flight): return flight.role == "bomber")[0]
	_check("Bombers go for a building of the other side", is_instance_valid(bombers.prey) and not bombers.prey.is_enemy and bombers.prey.spec.speed == 0.0)
	var fighters: RefCounted = wings[false].flights.filter(func(flight): return flight.role == "fighter")[0]
	_check("Fighters keep their station over the front", fighters.squad.station.distance_to(front.headquarters(false).position) > 1000.0
		and fighters.jets[0].pilot.order == fighters.jets[0].pilot.Order.FOLLOW_ROUTE)
	for jet in fighters.jets.duplicate():
		jet.queue_free()
	await _step(SECOND * 2)
	_check("A lost flight is replaced after a while", fighters.jets.is_empty() and fighters.wait > 40.0 * (wings[false].HOME_WAIT if fighters.from_home else 1.0))
	wings[false]._call_in(fighters)
	await _step(SECOND * 2)
	_check("  far from the player", fighters.jets.size() == fighters.crew.size() and fighters.jets[0].global_position.distance_to(world.jet.global_position) > wings[false].SPAWN_FAR * 0.95)

	# A bomber that reaches its target flattens it.
	var target: Node3D = bombers.prey
	var leader: CharacterBody3D = bombers.jets[0]
	for side: bool in wings:
		for flight in wings[side].flights.duplicate():
			if flight != bombers:
				for jet in flight.jets:
					jet.queue_free()
				wings[side].flights.erase(flight)
	for unit in front.units: # Nobody shoots back.
		if unit.defense:
			unit.defense.set_physics_process(false)
	var at: Vector3 = target.global_position
	var start := at + Vector3(0.0, 2600.0, -7000.0)
	for i in bombers.jets.size():
		bombers.jets[i].global_transform = Transform3D(Basis.looking_at(Vector3.BACK), start + Vector3(70.0 * i, 0.0, -80.0 * i))
		bombers.jets[i].invulnerable = INF
	leader.pilot.attack(target)
	var took := await _step_until(func(): return not is_instance_valid(target) or not target.alive, 190.0) # Time for a second run.
	_check("A bomber flight destroys what it aims for, in %.0f s" % took, took < 189.0)


## Put a flight that is on the ground into the air, with everybody there.
func _skip_take_off(wing: RefCounted, flight: RefCounted) -> void:
	for airport in front.airports_of(wing.is_enemy):
		for run in airport.movers.duplicate():
			if flight.jets.has(run.jet):
				airport._forget(run)
	var at: Vector3 = front.headquarters(wing.is_enemy).position
	while not flight.hangar.is_empty():
		flight.jets.append(world._spawn_ai(flight.skill, flight.hangar.pop_front(), Transform3D(Basis.IDENTITY, at), wing.is_enemy))
	for i in flight.jets.size():
		var jet: CharacterBody3D = flight.jets[i]
		jet.run = null
		jet.set_gear(false)
		jet.global_transform = Transform3D(Basis.looking_at(Vector3.BACK if wing.is_enemy else Vector3.FORWARD), at + Vector3(90.0 * i, 2600.0, 90.0 * i))
		jet.speed = minf(200.0, jet._speed_max)


## An airport with this many runways in place of the one at the headquarters.
func _airport(hostile: bool, runways: int) -> Node3D:
	var old: Node3D = front.airports_of(hostile).filter(func(airport): return airport.sector == front.headquarters(hostile))[0]
	var field := WAR_MAP.Airfield.new()
	field.at = Vector2(old.position.x, old.position.z)
	field.height = old.position.y
	field.yaw = old.rotation.y
	field.runways = runways
	var airport: Node3D = front.AIRPORT.new()
	airport.setup(front, old.sector, field)
	front.airports[front.airports.find(old)] = airport
	old.close()
	front.add_child(airport)
	airport._guest_in = INF
	return airport


func _quiet() -> void:
	for airport in front.airports:
		airport._guest_in = INF
	for unit in front.units:
		if unit.defense:
			unit.defense.set_physics_process(false)


## Where jets come in, for a player who is anywhere.
func _entry() -> void:
	await _load("farmland", {"size": "large"})
	await _peace()
	_quiet()
	for side: bool in world.wings:
		var wing: RefCounted = world.wings[side]
		var least := INF
		var over := 0
		var tries := 0
		var inside := true
		for sector in front.sectors:
			world.jet.global_position = sector.position + Vector3(400.0, 1500.0, 0.0)
			for aim in front.sectors:
				var at: Vector2 = wing._entry(aim.position)
				tries += 1
				least = minf(least, at.distance_to(Vector2(world.jet.global_position.x, world.jet.global_position.z)))
				over += 1 if front.sectors_of(side).any(func(own): return own.at.distance_to(at) < 2500.0) else 0
				inside = inside and world.stage.edge_distance(at) >= 1000.0
		_check("%s jets come in %.1f km from the player at least, and inside the map" % ["Enemy" if side else "Allied", least * 0.001], least >= wing.SPAWN_FAR - 1.0 and inside)
		_check("  over an own sector in %d of %d cases" % [over, tries], over > tries * 0.7)
	# Nobody appears beside a hostile jet.
	world.jet.global_position = front.headquarters(true).position + Vector3.UP * 2000.0
	var wing: RefCounted = world.wings[false]
	var first: Vector2 = wing._entry(front.headquarters(true).position)
	world._spawn_ai(PILOT.Skill.PILOT, "mig29a", Transform3D(Basis.IDENTITY, Vector3(first.x, 2500.0, first.y)), true)
	var second: Vector2 = wing._entry(front.headquarters(true).position)
	_check("They keep away from hostile jets too", second.distance_to(first) > wing.SPAWN_CLEAR - 2000.0)


func _escorts() -> void:
	await _load("farmland")
	await _peace()
	_quiet()
	var wing: RefCounted = world.wings[false]
	wing.add_flight("bomber", ["b29", "b29"], 0.0, PILOT.Skill.PILOT)
	wing.add_flight("bomber", ["b29"], 0.0, PILOT.Skill.PILOT)
	wing._launch(wing.flights[0])
	wing._launch(wing.flights[1])
	await _step(SECOND)
	_check("Bombers on the ground have no escort yet", wing.flights.all(func(flight): return flight.escorts.is_empty()))
	for flight in wing.flights:
		_skip_take_off(wing, flight)
	await _step(SECOND * 2)
	_check("A pair of bombers and a single one both get two fighters once they fly", wing.flights.all(func(flight): return flight.escorts.size() == 2 and flight.escorts.all(func(jet): return jet.pilot.skill > PILOT.Skill.OFF and not jet.is_heavy())))
	var flight: RefCounted = wing.flights[0]
	var gap := func() -> float: return flight.escorts.reduce(func(most, jet): return maxf(most, jet.global_position.distance_to(flight.jets[0].global_position)), 0.0)
	var took := await _step_until(func(): return gap.call() < 1200.0, 150.0)
	_check("  who are beside them after %.0f s" % took, took < 150.0)
	var widest := 0.0
	var slow := false
	for i in 40:
		await _step(SECOND / 2)
		widest = maxf(widest, gap.call())
		slow = slow or flight.escorts.any(func(jet): return jet.stalling)
	_check("  stay within %d m, and never stall at the pace of a bomber" % widest, widest < 1800.0 and not slow)
	var foe: CharacterBody3D = world._spawn_ai(PILOT.Skill.PILOT, "mig29a", Transform3D(Basis.IDENTITY, flight.jets[0].global_position + Vector3(0.0, 200.0, 1900.0)), true)
	foe.pilot.attack(flight.jets[0])
	took = await _step_until(func(): return flight.escorts.any(func(jet): return jet.targeting.tracked == foe), 20.0)
	_check("  turn on a fighter that attacks the bombers after %.0f s" % took, took < 20.0)
	foe.queue_free()
	await _step(3)
	flight.escorts[0].invulnerable = 0.0
	flight.escorts[0].take_damage(99.0)
	took = await _step_until(func(): return flight.escorts.size() == 2 and flight.escorts.all(func(jet): return wing._flies(jet)), 60.0)
	_check("  and a lost one is replaced after %.0f s" % took, took > 5.0 and took < 45.0)
	for jet in flight.jets.duplicate():
		jet.queue_free()
	await _step(SECOND * 2)
	_check("Without bombers they fight on their own", flight.escorts.size() == 2 and flight.escorts.all(func(jet): return jet.pilot.order == PILOT.Order.FREE))
	wing.disband()
	await _step(3)
	_check("They leave with everybody else", world.battle.jets.is_empty())


func _guards() -> void:
	await _load("farmland", {"size": "medium"})
	for side: bool in world.wings:
		world.wings[side].disband()
		world.wings[side].flights.clear()
		front.commanders[side].income = 0.0
		front.commanders[side].supply = 0.0
	_quiet()
	var wing: RefCounted = world.wings[false]
	var mine := func() -> Array: return front.groups.filter(func(group): return not group.fixed and not group.is_enemy)
	var took := await _step_until(func(): return mine.call().all(func(group): return wing._flies(wing._guards.get(group))), 40.0)
	_check("Each of %d allied groups has a guard after %.0f s" % [mine.call().size(), took], took < 40.0)
	_check("  a Novice, and no other jet", world.battle.jets.all(func(jet): return jet.pilot.skill == PILOT.Skill.NOVICE) and wing._guards.size() == mine.call().size())
	_check("  while garrisons have none", wing._guards.keys().all(func(group): return not group.fixed))
	world.wings[true].guards_army = false
	world.wings[true].disband()
	took = await _step_until(func(): return wing._guards.keys().all(func(group): return wing._guards[group].global_position.distance_to(group.center) < 4200.0), 90.0)
	_check("All are with their groups %.0f s later" % took, took < 90.0)
	var groups: Array = mine.call()
	var orphan: CharacterBody3D = wing._guards[groups[0]]
	for unit in groups[0].units.duplicate():
		unit.take_shell(9999.0)
	wing._guards[groups[1]].take_damage(99.0)
	wing._guards[groups[1]].invulnerable = 0.0
	wing._guards[groups[1]].take_damage(99.0)
	await _step(SECOND * 3)
	_check("The guard of a lost group takes over another that has lost its own", wing._guards.get(groups[1]) == orphan and not wing._guards.has(groups[0]))
	wing._guards[groups[1]].invulnerable = 0.0
	wing._guards[groups[1]].take_damage(99.0)
	await _step(SECOND * 3)
	_check("A lost one is not replaced at once", not wing._guards.has(groups[1]))
	took = await _step_until(func(): return groups[1].is_lost() or wing._guards.has(groups[1]), 120.0)
	_check("  but after %.0f s" % took, wing._guards.has(groups[1]) and took > 50.0)


func _losses() -> void:
	await _load("farmland")
	await _peace()
	_quiet()
	var wing: RefCounted = world.wings[false]
	wing.add_flight("fighter", ["f15c", "f15c", "f15c"], 0.0, PILOT.Skill.PILOT)
	wing.add_flight("fighter", ["f15c", "f15c", "f15c"], 0.0, PILOT.Skill.ACE)
	for flight in wing.flights:
		wing._call_in(flight)
		await _step(2)
		flight.jets[2].invulnerable = 0.0
		flight.jets[2].take_damage(99.0)
	await _step(SECOND * 3)
	_check("Two are left of each flight", wing.flights.all(func(flight): return flight.jets.size() == 2))
	var took := await _step_until(func(): return wing.flights[0].jets.size() == 3, 80.0)
	_check("The general makes up for the loss out of nowhere after %.0f s" % took, wing.flights[0].jets.size() == 3 and took > 20.0 and wing.flights[0].squad.members.size() == 3)
	_check("  but not among Aces", wing.flights[1].jets.size() == 2)
	# Jets that leave are nobody's target any more.
	var enemy: CharacterBody3D = world._spawn_ai(PILOT.Skill.PILOT, "mig29a", Transform3D(Basis.IDENTITY, world.jet.global_position + Vector3(0, 0, -2000)), true)
	await _step(2)
	world.jet.targeting.track(enemy)
	world.dismiss(enemy)
	_check("A jet that parks is no longer anybody's target", world.jet.targeting.tracked == null or world.jet.targeting.tracked != enemy)


## Of the pilots that a general wants, how many have each skill.
func _wishes(general: RefCounted, role: String, hurry: bool, aircraft := "mig29a") -> Dictionary:
	var counts := {}
	for skill: int in general.PRICES:
		counts[skill] = 0
	for i in 2000:
		counts[general.choose_skill(role, aircraft, hurry)] += 1
	return counts


func _hiring() -> void:
	const SKILL := PILOT.Skill
	await _load("farmland")
	await _peace()
	_quiet()
	var general: RefCounted = front.commanders[true]
	var wing: RefCounted = world.wings[true]
	_check("Better pilots cost more, and fly in smaller flights", range(SKILL.NOVICE, SKILL.DEVIL).all(func(skill): return general.PRICES[skill] < general.PRICES[skill + 1] and general.flight_size(skill, 5) >= general.flight_size(skill + 1, 5))
		and general.flight_size(SKILL.NOVICE, 5) == 5 and general.flight_size(SKILL.DEVIL, 5) == 2)
	general.air_supply = 100.0
	general.taste = 0.0
	var crowd := _wishes(general, "fighter", false)
	general.taste = 1.0
	var elite := _wishes(general, "fighter", false)
	_check("One general spams Novices, and another wants Aces and Devils", crowd[SKILL.NOVICE] > 900 and crowd[SKILL.ACE] + crowd[SKILL.DEVIL] < 200 and elite[SKILL.ACE] + elite[SKILL.DEVIL] > 800 and elite[SKILL.NOVICE] < 300)
	_check("  and all five skills are possible for both", crowd.values().all(func(count): return count > 0) and elite.values().all(func(count): return count > 0))
	var hurried := _wishes(general, "fighter", true)
	_check("In a hurry nobody waits for Aces and Devils", hurried[SKILL.ACE] + hurried[SKILL.DEVIL] == 0 and hurried[SKILL.NOVICE] > elite[SKILL.NOVICE])
	_check("Bombers get no Aces", _wishes(general, "bomber", false, "b29")[SKILL.ACE] == 0)
	var old := _wishes(general, "fighter", false, "mig21bis")
	_check("MiG-21s get Aces but no Devils", old[SKILL.DEVIL] == 0 and old[SKILL.ACE] > 0)

	general.air_supply = 100.0
	_check("It saves up for the pilots it wants", general.hire("fighter", SKILL.DEVIL, 5, false).is_empty() and general.air_supply == 100.0)
	var deal: Dictionary = general.hire("fighter", SKILL.DEVIL, 5, true)
	_check("  or takes the best it can pay for", deal == {"skill": SKILL.ACE, "jets": 2} and general.air_supply == 0.0)
	general.air_supply = 25.0
	deal = general.hire("fighter", SKILL.PILOT, 5, true)
	_check("  down to two Novices", deal == {"skill": SKILL.NOVICE, "jets": 2} and general.air_supply == 5.0)
	_check("  or nobody", general.hire("fighter", SKILL.PILOT, 5, true).is_empty() and general.air_supply == 5.0)
	var rate: float = general.air_rate()
	var factory: RefCounted = front.sectors_of(true).filter(func(sector): return sector.factory_runs())[0]
	factory.is_enemy = false
	_check("Sectors and factories pay for pilots", general.air_rate() < rate - 0.1 and front.commanders[false].air_rate() > rate)
	factory.is_enemy = true
	_check("A stronger enemy can afford better ones, and more with every operation", SETUP.rules(SETUP.normalize({"enemy": "hard"}), 1, "farmland").air[true] > SETUP.rules(SETUP.DEFAULTS, 1, "farmland").air[true] * 1.2 and SETUP.rules(SETUP.DEFAULTS, 3, "farmland").air[true] > SETUP.rules(SETUP.DEFAULTS, 1, "farmland").air[true]
		and SETUP.rules(SETUP.DEFAULTS, 3, "farmland").air[false] == SETUP.rules(SETUP.DEFAULTS, 1, "farmland").air[false])

	# Flights that somebody pays for.
	general.air_supply = 300.0
	wing.add_flight("fighter", ["mig29a", "mig29a", "mig29a", "mig29a"])
	var flight: RefCounted = wing.flights[0]
	flight.skill = SKILL.NOVICE
	flight.from_home = false
	wing._launch(flight)
	_check("Four Novices come out of nowhere at once, for 40", flight.jets.size() == 4 and flight.state == wing.State.FLYING and flight.jets.all(func(jet): return jet.pilot.skill == SKILL.NOVICE) and general.air_supply == 260.0)
	wing.add_flight("fighter", ["mig29a", "mig29a", "mig29a", "mig29a"])
	var devils: RefCounted = wing.flights[1]
	devils.skill = SKILL.DEVIL
	wing._launch(devils)
	_check("Two Devils cost 150 and start at an airport", devils.jets.size() == 2 and devils.state == wing.State.GATHERING and devils.jets.all(func(jet): return jet.pilot.skill == SKILL.DEVIL and jet.run != null) and general.air_supply == 110.0)
	wing._on_parked(devils)
	_check("Whoever lands is paid back", general.air_supply == 185.0)
	flight.jets[0].invulnerable = 0.0
	flight.jets[0].take_damage(99.0)
	flight.jets.remove_at(0)
	general.air_supply = 0.0
	flight.wait = 0.0
	wing._reinforce(flight)
	_check("Without a budget nobody makes up for losses", flight.jets.size() == 3)
	general.air_supply = 10.0
	wing._reinforce(flight)
	_check("  and otherwise it costs the price of one", flight.jets.size() == 4 and general.air_supply == 0.0)
	wing.add_flight("attacker", ["a10c", "a10c"])
	wing._launch(wing.flights[2])
	_check("A flight that nobody can pay for waits", wing.flights[2].jets.is_empty() and wing.flights[2].state == wing.State.WAITING)


func _airports() -> void:
	await _load("farmland")
	await _peace()
	_quiet()
	_check("Airports belong to the side that holds their sector", front.airports.size() >= 2 and front.airports.all(func(airport): return airport.is_enemy == airport.sector.is_enemy))
	var base: RefCounted = front.airports[0].sector
	var was: bool = base.is_enemy
	base.is_enemy = not was
	_check("  and change hands with it", front.airports_of(not was).has(front.airports[0]))
	base.is_enemy = was
	base.contested = true
	_check("  and are closed while the enemy is there", not front.airports[0].is_open())
	base.contested = false
	for runways in range(1, 5):
		var airport := _airport(false, runways)
		var granted := 0
		for i in 5:
			var run := RUN.new(airport, world._spawn_ai(2, "f15c", Transform3D(Basis.IDENTITY, Vector3(0, 4000 + i * 200, 0)), false))
			granted += 1 if airport.claim(run) >= 0 else 0
			run.jet.queue_free()
		var mine: int = airport.claim_for_player()
		if runways == 1:
			_check("A single runway is shared, so the player has to wait for it", granted == 1 and mine == -1 and airport.player_waits)
			airport._holders.fill(null)
			var run := RUN.new(airport, world._spawn_ai(2, "f15c", Transform3D(Basis.IDENTITY, Vector3(0, 4000, 0)), false))
			_check("  but is next", airport.claim(run) == -1 and airport.claim_for_player() == 0 and airport.claim(run) == -1)
			airport.release(world.jet)
			_check("  and gives it back", airport.claim(run) == 0)
			run.jet.queue_free()
		else:
			_check("Of %d runways, AI jets use %d and one is always free for the player" % [runways, granted], granted == runways - 1 and mine == runways - 1)
		airport._holders.fill(null)
		await _step(2)


func _traffic() -> void:
	await _round_trip("f15c", 1)


func _traffic_bomber() -> void:
	await _round_trip("b29", 2)


func _traffic_attacker() -> void:
	await _round_trip("a10c", 1)


## From a hangar into the air and back.
func _round_trip(id: String, runways: int) -> void:
	await _load("farmland")
	await _peace()
	_quiet()
	var airport := _airport(false, runways)
	await _step(2)
	var jet: CharacterBody3D = airport.launch(PILOT.Skill.PILOT, id)
	var run: RefCounted = airport.movers[0]
	await _step(5)
	var wheels: float = jet.global_position.y + jet.model.wheel_height() - airport.global_position.y
	_check("%s starts to roll from a stand" % jet.short_name, jet.speed < 1.0)
	_check("%s stands in its hangar on its wheels" % jet.short_name, jet.gear_down and absf(wheels) < 0.05 and airport.to_local(jet.global_position).distance_to(PLAN.hangar(airport.runways, 0)) < 12.0)
	var seen := {}
	var on_paving := true
	var steady := true
	var last: Vector3 = jet.global_position
	var took := 0.0
	while jet.run and took < 200.0:
		seen[run.phase] = true
		if run.on_ground() and run.phase != run.Phase.TAKE_OFF:
			on_paving = on_paving and absf(jet.global_position.y + jet.model.wheel_height() - airport.global_position.y) < 0.05
		await _step(1)
		took += 1.0 / SECOND
		steady = steady and is_instance_valid(jet) and jet.global_position.distance_to(last) < maxf(jet.speed, 5.0) / SECOND * 1.6
		last = jet.global_position
	_check("  it taxies to the runway, lines up and takes off in %.0f s" % took, seen.size() == 4 and on_paving and steady and jet.run == null and not jet.dead)
	_check("  and is %d m up at %d km/h with its gear in" % [jet.global_position.y - airport.global_position.y, jet.get_speed_kph()], jet.global_position.y - airport.global_position.y > 150.0
		and not jet.gear_down and jet.speed > jet._stall_speed * 1.3)
	_check("  the runway is free again", airport.holder(0) == null and airport.movers.is_empty() and airport.has_room())
	await _step(SECOND * 12)
	_check("  its pilot flies on", is_instance_valid(jet) and not jet.dead and not jet.stalling)

	jet.pilot.follow_route(airport.holding(), 800.0, 0.0, true)
	took = await _step_until(func(): return not is_instance_valid(jet) or jet.dead or airport.accept(jet), 260.0)
	_check("  it comes back and gets the runway after %.0f s" % took, is_instance_valid(jet) and jet.run != null and airport.holder(0) == jet.run)
	run = jet.run
	seen = {}
	var touched := INF
	steady = true
	last = jet.global_position
	took = 0.0
	while is_instance_valid(jet) and took < 220.0:
		if run.phase == run.Phase.TAXI_IN and touched == INF:
			touched = jet.speed
		steady = steady and jet.global_position.distance_to(last) < maxf(jet.speed, 5.0) / SECOND * 1.6
		last = jet.global_position
		await _step(1)
		took += 1.0 / SECOND
	_check("  lands at %d km/h and taxies into a hangar in %.0f s" % [touched * 3.6, took], steady and touched < run._touch_speed * 1.15 and airport.housed == 1 and airport.holder(0) == null)


## Many at once, a loss on the ground, and visitors.
func _crowd() -> void:
	await _load("farmland")
	await _peace()
	_quiet()
	var airport := _airport(true, 3)
	await _step(2)
	for i in 6:
		airport.launch(PILOT.Skill.PILOT, "mig29a")
	_check("Six hangars are full with six jets", not airport.has_room() and airport.launch(PILOT.Skill.PILOT, "mig29a") == null)
	var closest := INF
	var jets: Array = airport.movers.map(func(run): return run.jet)
	var both := false
	var took := 0.0
	while not airport.movers.is_empty() and took < 260.0:
		both = both or (airport.holder(0) != null and airport.holder(1) != null)
		for a in airport.movers:
			for b in airport.movers:
				if a != b and a.is_taxiing() and b.is_taxiing():
					var gap: float = a.jet.global_position.distance_to(b.jet.global_position)
					closest = minf(closest, gap)
		_check_quietly(airport.holder(2) == null, "the player's runway was used")
		await _step(6)
		took += 0.1
	_check("All take off one after another in %.0f s, on both runways for them" % took, both and airport.movers.is_empty() and jets.all(func(jet): return is_instance_valid(jet) and not jet.dead))
	_check("  and never come closer than %d m on the taxiway" % closest, closest > 30.0)
	# One that is shot on the ground.
	for jet in jets:
		jet.queue_free()
	var victim: CharacterBody3D = airport.launch(PILOT.Skill.PILOT, "mig29a")
	await _step(SECOND * 6)
	victim.take_damage(99.0)
	await _step(SECOND)
	_check("A jet can be destroyed on the taxiway, which clears the way", airport.movers.is_empty() and airport.has_room() and airport.holder(0) == null)
	# Visitors for a player who watches.
	airport = _airport(false, 2)
	world.jet.global_position = airport.global_position + Vector3(0.0, 900.0, 0.0)
	airport._guest_in = 0.0
	await _step(3)
	for i in 6:
		airport._guest_in = 0.0
		await _step(3)
	_check("While the player is near, others land or take off", not airport.movers.is_empty() and airport.movers.size() <= airport.GUEST_MOVERS)


func _check_quietly(fine: bool, complaint: String) -> void:
	if not fine:
		_check(complaint, false)


func _gather() -> void:
	await _load("farmland")
	await _peace()
	_quiet()
	var wing: RefCounted = world.wings[true]
	wing.add_flight("fighter", ["mig29a", "mig29a", "mig29a"], 0.0, PILOT.Skill.ACE)
	wing.add_flight("bomber", ["b29", "b29"], 0.0, PILOT.Skill.PILOT)
	wing.add_flight("fighter", ["mig29a"], 0.0, PILOT.Skill.PILOT)
	var aces: RefCounted = wing.flights[0]
	_check("Aces, Devils and bombers need an airport, others do not", aces.is_heavy() and wing.flights[1].is_heavy() and not wing.flights[2].is_heavy())
	wing.flights.resize(1)
	for airport in front.airports_of(true):
		airport.sector.contested = true
	wing._launch(aces)
	_check("Without an open one they stay on the ground", aces.state == wing.State.WAITING and aces.jets.is_empty())
	for airport in front.airports_of(true):
		airport.sector.contested = false
	wing._launch(aces)
	_check("They start in their hangars", aces.state == wing.State.GATHERING and aces.jets.size() == 3 and aces.jets.all(func(jet): return jet.run != null))
	await _step_until(func(): return wing.flying("fighter").size() == 1, 200.0)
	await _step(SECOND * 8)
	var first: CharacterBody3D = wing.flying("fighter")[0]
	_check("The first one up waits for the others", aces.state == wing.State.GATHERING)
	var farthest := 0.0
	var took := 0.0
	while aces.state == wing.State.GATHERING and took < 300.0:
		farthest = maxf(farthest, Vector2(first.global_position.x - aces.airport.position.x, first.global_position.z - aces.airport.position.z).length())
		await _step(6)
		took += 0.1
	_check("  circling within %.1f km of the airport" % (farthest * 0.001), farthest < 7500.0)
	_check("They leave together, %.0f s later" % took, aces.state == wing.State.FLYING and aces.jets.size() == 3 and aces.squad.members.size() == 3
		and aces.jets.all(func(jet): return jet.run == null and jet.global_position.distance_to(aces.jets[0].global_position) < 2700.0))
	# Home again.
	aces.sortie = 0.0
	await _step_until(func(): return aces.state == wing.State.RETURNING, 20.0)
	_check("After a while in the air they go home", aces.state == wing.State.RETURNING and aces.squad == null)
	took = await _step_until(func(): return aces.state == wing.State.WAITING, 420.0)
	_check("  land one by one within %.0f s, and get ready for the next sortie" % took, aces.state == wing.State.WAITING and aces.wait <= wing.TURNAROUND.y and aces.jets.is_empty())

	# The general cannot wait.
	wing._launch(aces)
	await _step_until(func(): return wing.flying("fighter").size() == 1, 200.0)
	var general: RefCounted = front.commanders[true]
	_check("The general is in no hurry by itself", not general.needs_haste())
	general._push_until = INF
	await _step(SECOND * 2)
	_check("  but sends them off early if it has to", general.needs_haste() and aces.state == wing.State.FLYING and wing.flying("fighter").size() < 3)
	took = await _step_until(func(): return wing.flying("fighter").size() == 3 and aces.squad.members.size() == 3, 150.0)
	_check("  and the rest follow", aces.squad.members.size() == 3)
	general._push_until = -INF
	front.headquarters(true).contested = true
	_check("An enemy in the headquarters is reason enough", general.needs_haste())
	front.headquarters(true).contested = false


func _press_pad(button: JoyButton) -> void:
	for down: bool in [true, false]:
		var event := InputEventJoypadButton.new()
		event.button_index = button
		event.pressed = down
		Input.parse_input_event(event)
		Input.flush_buffered_events()
		await _step(2)


## Put the jet somewhere seen from an airport, flying along the runway.
func _on_final(airport: Node3D, at: Vector3, speed: float, turned := false) -> void:
	var jet: CharacterBody3D = world.jet
	jet.global_transform = airport.global_transform * Transform3D(Basis(Vector3.UP, PI if turned else 0.0), at)
	jet.speed = speed
	jet._update_velocity()


func _landing() -> void:
	await _load("farmland")
	await _peace()
	_quiet()
	var jet: CharacterBody3D = world.jet
	var landing: Node = world.landing
	for action: String in ["pitch_up", "pitch_down", "roll_left", "roll_right"]:
		_check_quietly(not InputMap.action_get_events(action).any(func(event): return event is InputEventJoypadButton), "the D-pad still steers")
	_check("The D-pad has the radio below and the gear above", InputMap.action_has_event("radio_menu", Settings._btn(JOY_BUTTON_DPAD_DOWN)) and InputMap.action_has_event("landing_gear", Settings._btn(JOY_BUTTON_DPAD_UP)))
	var airport := _airport(false, 3)
	for other in front.airports_of(false).duplicate():
		if other != airport:
			front.airports.erase(other)
			other.close()
	await _step(2)
	_on_final(airport, Vector3(0.0, 800.0, 20000.0), 200.0)
	await _press_pad(JOY_BUTTON_DPAD_UP)
	_check("Without clearance the gear stays up", not jet.gear_down and world.hud.message.contains("REQUEST LANDING"))
	await _press_pad(JOY_BUTTON_DPAD_DOWN)
	_check("D-pad down opens the radio", world.radio_menu.is_open)
	await _press_pad(JOY_BUTTON_DPAD_UP)
	_check("  where up asks for a runway, and gets the free one", not world.radio_menu.is_open and landing.state == landing.State.CLEARED and landing.runway == 2 and airport.holder(2) == jet)
	await _step(2)
	_check("The HUD leads to it", world.hud.waypoint != null and world.hud.waypoint.distance_to(landing.aim_point()) < 1.0 and world.hud.waypoint_title.begins_with("RUNWAY 3"))
	await _press_pad(JOY_BUTTON_DPAD_UP)
	_check("Far from the airfield the gear stays up", not jet.gear_down and world.hud.message.contains("TOO FAR"))
	_on_final(airport, Vector3(0.0, 500.0, 5000.0), 260.0)
	await _press_pad(JOY_BUTTON_DPAD_UP)
	_check("  and above 800 km/h too", not jet.gear_down and world.hud.message.contains("800"))
	jet.speed = 800.0 / 3.6
	await _press_pad(JOY_BUTTON_DPAD_UP)
	_check("At 800 km/h it comes down", jet.gear_down and jet.model._gear_down.visible and landing.state == landing.State.CLEARED)
	await _press_pad(JOY_BUTTON_DPAD_UP)
	_check("Raising it cancels the landing", not jet.gear_down and landing.state == landing.State.NONE and airport.holder(2) == null)
	await _press_pad(JOY_BUTTON_DPAD_UP)
	_check("  and it stays up until the next request", not jet.gear_down)
	landing.request()
	landing.toggle_gear()
	_check("  after which it works again", jet.gear_down)

	# As fast as it goes, and then as steep.
	jet.set_physics_process(true)
	_on_final(airport, Vector3(0.0, 3500.0, 7000.0), 210.0)
	Input.action_press("throttle_up")
	await _step(SECOND * 6)
	var level_speed: float = jet.speed
	jet.global_basis = Basis.looking_at(Vector3(0.0, -1.0, -0.6))
	await _step(SECOND * 3)
	Input.action_release("throttle_up")
	_check("With the gear down no jet passes 800 km/h, with full throttle (%d) or in a dive (%d)" % [level_speed * 3.6, jet.speed * 3.6], level_speed > 215.0 and level_speed < 222.5 and jet.speed < 222.5)
	_check("Flaps let it fly slower", jet._stall_speed < jet.aircraft_spec.flight_profile.stall_speed * 0.8)

	# Touching down for real, from either side.
	for turned: bool in [false, true]:
		var way := -1.0 if turned else 1.0
		if landing.state != landing.State.CLEARED:
			landing.request()
		_on_final(airport, Vector3(PLAN.runway_x(3, 2), 40.0, 900.0 * way), 110.0, turned)
		if not jet.gear_down:
			landing.toggle_gear()
		jet.health = 3.0
		jet.invulnerable = 0.0
		jet.global_basis = jet.global_basis * Basis(Vector3.RIGHT, -0.08)
		var took := await _step_until(func(): return landing.state == landing.State.ROLLING or jet.dead, 15.0)
		_check("The jet touches down %s after %.0f s" % ["from the other side" if turned else "on its runway", took], landing.state == landing.State.ROLLING and not jet.dead)
		await _step_until(func(): return landing.state == landing.State.PARKED, 4.0)
		_check("  the view fades out, and the jet stands at the base", landing.state == landing.State.PARKED and jet.speed == 0.0 and not world.hud.visible and landing.screen.is_open())
		await _step(SECOND * 2)
		_check("  the view is back, and nothing is repaired before the choice", landing.screen.darkness == 0.0 and jet.health == 3.0 and airport.holder(2) == null)
		landing.screen.service_button.pressed.emit()
		await _step(SECOND * 2)
		_check("  it fades out again for the repairs", landing.state == landing.State.WORKING and landing.screen.darkness == 1.0)
		await _step_until(func(): return landing.state == landing.State.READY, 5.0)
		await _step(SECOND * 2)
		var here: Vector3 = airport.to_local(jet.global_position)
		_check("  and the jet is ready on the runway, repaired and rearmed", landing.state == landing.State.READY and landing.screen.darkness == 0.0 and jet.health == jet.max_health and world.hud.visible
			and absf(here.x - PLAN.runway_x(3, 2)) < 1.0 and absf(here.z - PLAN.LINE_UP) < 1.0 and jet.speed == 0.0 and airport.holder(2) == jet)
		Input.action_press("throttle_up")
		took = await _step_until(func(): return landing.state == landing.State.DEPARTING, 20.0)
		_check("  full throttle takes it into the air in %.0f s" % took, landing.state == landing.State.DEPARTING and jet.gear_down)
		if turned:
			await _press_pad(JOY_BUTTON_DPAD_UP)
			_check("  the player may raise the gear at once", not jet.gear_down and landing.state == landing.State.NONE)
		await _step(SECOND * 3)
		Input.action_release("throttle_up")
		_check("  the jet climbs away", jet.run == null and not jet.dead and jet.get_altitude_m() > airport.position.y + 10.0)
		_check("  with its gear up by itself, and the runway is free", not jet.gear_down and landing.state == landing.State.NONE and airport.holder(2) == null)

	# What goes wrong.
	landing.request()
	_on_final(airport, Vector3(PLAN.runway_x(3, 2), 30.0, 600.0), 110.0)
	jet.invulnerable = 0.0
	jet.global_basis = jet.global_basis * Basis(Vector3.RIGHT, -0.2)
	await _step_until(func(): return jet.dead, 6.0)
	_check("Without the gear a landing is a crash", jet.dead)
	await _step(2)
	_check("  which gives the runway back", landing.state == landing.State.NONE and airport.holder(2) == null)
	jet.respawn()
	jet.set_physics_process(false)
	jet.invulnerable = INF
	landing.request()
	jet.set_gear(true)
	airport.sector.contested = true
	await _step(2)
	_check("An airport under attack cancels the landing, and the gear comes up", landing.state == landing.State.NONE and not jet.gear_down)
	landing.request()
	_check("  and with all of them closed there is no clearance", landing.state == landing.State.NONE)
	airport.sector.contested = false

	# A single runway.
	airport = _airport(false, 1)
	await _step(2)
	var user: CharacterBody3D = airport.launch(PILOT.Skill.PILOT, "f15c")
	await _step_until(func(): return airport.holder(0) != null, 120.0)
	landing.request()
	_check("With one runway in use the player has to wait", landing.state == landing.State.WAITING and airport.player_waits)
	await _step(2)
	_check("  and the HUD says so", world.hud.waypoint_title.begins_with("HOLD"))
	var took := await _step_until(func(): return landing.state == landing.State.CLEARED, 90.0)
	_check("  until it is free, %.0f s later" % took, landing.state == landing.State.CLEARED and airport.holder(0) == jet and not user.dead)
	# The operation ends while the player is at the base.
	landing._touch_down()
	await _step_until(func(): return landing.state == landing.State.PARKED, 4.0)
	var spot: Vector3 = jet.global_position
	world._on_decided(true)
	front.running = false
	world.interlude = 0.1
	await _step(SECOND)
	_check("The next operation starts in the air, wherever the player was", landing.state == landing.State.NONE and jet.run == null and not landing.screen.is_open() and landing.screen.darkness == 0.0
		and world.hud.visible and jet.global_position.distance_to(spot) > 300.0 and not jet.gear_down and front.running)


func _service() -> void:
	var complete := true
	var most := 0
	for schemes: Array in AIRCRAFT.by_type().values():
		for spec: Dictionary in schemes:
			var list := AIRCRAFT.specials(spec)
			var names := {}
			for rules in list:
				names[rules.name] = true
				complete = complete and rules.has_all(AIRCRAFT.SPECIAL.keys()) and rules.rounds > 0 and not rules.text.is_empty()
			complete = complete and list.size() == 3 and names.size() == 3 and list[0].code == AIRCRAFT.special(spec).code
			most = maxi(most, list.size())
	_check("Every aircraft has %d special weapons to choose from, its own first" % most, complete)
	await _load("farmland")
	await _peace()
	_quiet()
	var jet: CharacterBody3D = world.jet
	var landing: Node = world.landing
	var airport := _airport(false, 2)
	await _step(2)
	jet.set_physics_process(true)
	landing.airport = airport
	landing.runway = airport.claim_for_player()
	_on_final(airport, Vector3(PLAN.runway_x(2, 1), 3.0, 500.0), 100.0)
	jet.set_gear(true)
	landing._touch_down()
	await _step_until(func(): return landing.state == landing.State.PARKED, 4.0)
	await _step(SECOND * 2)
	var screen: CanvasLayer = landing.screen
	_check("The first choice is repair and rearm", screen.service_button.has_focus() and not screen._change.visible)
	screen.change_button.pressed.emit()
	await _step(2)
	_check("The second opens the list of aircraft", screen._change.visible and screen.type_choice.has_focus() and screen.type_choice.text == "F-35A" and screen.type_choice.choices.size() == 8)
	screen.type_choice.chosen.emit(screen.type_choice.choices.find("F-14A"))
	await _step_until(func(): return jet.aircraft_spec.id == "f14a", 120.0) # Loading takes real time.
	_check("The chosen one rolls onto the stand", jet.aircraft_spec.id == "f14a" and jet.gear_down and absf(jet.global_position.y + jet.model.wheel_height() - airport.global_position.y) < 0.05 and jet.speed == 0.0)
	screen.paint_choice.chosen.emit(1)
	await _step_until(func(): return jet.aircraft_spec.id == "f14a_sundown", 120.0)
	_check("  in either paint", jet.aircraft_spec.id == "f14a_sundown")
	screen._close_change()
	await _step_until(func(): return jet.aircraft_spec.id == "f35a", 120.0)
	_check("Going back brings the old one back", jet.aircraft_spec.id == "f35a" and Settings.selected_aircraft == "f35a")
	screen.change_button.pressed.emit()
	screen.type_choice.chosen.emit(screen.type_choice.choices.find("A-10C"))
	screen.weapon_choice.chosen.emit(1)
	_check("The weapons are those of the chosen aircraft", screen.weapon_choice.text == "HYDRA 70 ROCKETS")
	var other := RefCounted.new() # Somebody else on the runway.
	airport._holders[maxi(airport.reserved(), 0)] = other
	var fighters := []
	for side: bool in [false, true]:
		fighters.append(world._spawn_ai(PILOT.Skill.ACE, "mig29a" if side else "f15c", Transform3D(Basis.IDENTITY, airport.global_position + Vector3(2500.0 if side else 1500.0, 1500.0, 0.0)), side))
	screen.go_button.pressed.emit()
	await _step_until(func(): return landing._watching, 8.0)
	await _step(SECOND)
	var watch: Camera3D = landing._watch
	_check("With the runway in use the player watches a fight nearby", landing._watching and watch.current and screen.darkness == 0.0 and screen._wait.visible and fighters.has(watch.subject)
		and watch.is_position_in_frustum(watch.subject.current_position()))
	var first: CharacterBody3D = watch.subject
	watch.next()
	_check("  can go on to another jet", watch.subject != first and fighters.has(watch.subject))
	var before := watch.rotation.y
	watch.look(Vector2(4000.0, 0.0))
	await _step(2)
	_check("  and look around", absf(angle_difference(before, watch.rotation.y)) > 0.3)
	airport.release(other)
	await _step_until(func(): return landing.state == landing.State.READY, 8.0)
	_check("  until it is free", not landing._watching and not watch.current and not screen._wait.visible and world.hud.visible)
	for fighter in fighters:
		if is_instance_valid(fighter):
			world.dismiss(fighter)
	_check("The player goes on in it, with that weapon and full stocks", jet.aircraft_spec.id == "a10c" and jet.special.rules.code == "RKT" and jet.special.ammo == 560 and jet.health == jet.max_health
		and jet.max_health == 30.0 and Settings.selected_aircraft == "a10c")
	Input.action_press("throttle_up")
	await _step_until(func(): return landing.state == landing.State.DEPARTING, 20.0)
	await _step(SECOND * 4)
	Input.action_release("throttle_up")
	_check("  and it flies", not jet.dead and not jet.stalling and jet.global_position.y > airport.position.y + 15.0)
	jet.respawn()
	_check("A crash later changes neither", jet.aircraft_spec.id == "a10c" and jet.special.rules.code == "RKT" and not jet.gear_down)
	Settings.selected_aircraft = "f35a"


func _radio() -> void:
	await _load("farmland")
	await _peace()
	_quiet()
	var jet: CharacterBody3D = world.jet
	var wing: RefCounted = world.wings[false]
	wing.add_flight("fighter", ["f15c", "f15c"], 0.0, PILOT.Skill.PILOT)
	wing.add_flight("attacker", ["a10c"], 0.0, PILOT.Skill.PILOT)
	for flight in wing.flights:
		wing._call_in(flight)
	var fighters: RefCounted = wing.flights[0]
	await _step(3)
	world.radio.clear()
	jet.global_position = Vector3(6000.0, 2500.0, 3000.0)
	await _press_pad(JOY_BUTTON_DPAD_DOWN)
	await _press_pad(JOY_BUTTON_DPAD_LEFT)
	await _step(SECOND * 2)
	_check("Left on the radio calls fighters to the player", fighters.cover > 90.0 and fighters.squad.station.distance_to(jet.global_position) < 200.0 and world.radio.on_air != null and world.radio.on_air.speaker == fighters.title)
	var far: float = fighters.jets[0].global_position.distance_to(jet.global_position)
	await _step(SECOND * 15)
	_check("  and they come", fighters.jets[0].global_position.distance_to(jet.global_position) < far - 1500.0)
	var bandit: CharacterBody3D = world._spawn_ai(PILOT.Skill.NOVICE, "mig21bis", Transform3D(Basis.IDENTITY, jet.global_position + Vector3(0, 300, -5000)), true)
	await _step(2)
	jet.targeting.tracked = bandit
	world.radio_call("attack")
	await _step(SECOND * 2)
	_check("Right sends them after the target of the player", fighters.mark == bandit and fighters.jets.all(func(other): return other.pilot.order == PILOT.Order.ATTACK and other.pilot.subject == bandit))
	bandit.take_damage(99.0)
	await _step(SECOND * 2)
	_check("  until it is gone", fighters.mark == null and fighters.jets.all(func(other): return other.pilot.order != PILOT.Order.ATTACK))
	var tank: Node3D = front._raise("tank", true, front.headquarters(true).at + Vector2(900, 0), 0.0)
	await _step(1)
	jet.targeting.tracked = tank
	world.radio_call("attack")
	_check("Ground targets are for the attackers", wing.flights[1].mark == tank)
	await _press_pad(JOY_BUTTON_DPAD_DOWN)
	await _press_pad(JOY_BUTTON_DPAD_DOWN)
	_check("Down closes the radio again", not world.radio_menu.is_open)
	await _press_pad(JOY_BUTTON_DPAD_DOWN)
	await _step(SECOND * 8)
	_check("  and so does waiting", not world.radio_menu.is_open)
	var key := InputEventKey.new()
	key.physical_keycode = KEY_B
	key.pressed = true
	Input.parse_input_event(key)
	Input.flush_buffered_events()
	await _step(2)
	_check("B opens it on the keyboard", world.radio_menu.is_open and world.radio_menu._title("land").begins_with("REQUEST LANDING"))
	world.radio_menu.close()
	# The hint.
	world.landing._hint_in = 100.0
	world.landing._hint_left = 0.0
	await _step(2)
	world.landing._hint_in = 0.0
	await _step(2)
	_check("The player hears of the airfields once", world.landing.hint.contains("request landing at"))
	world.landing._hint_left = 0.0
	world.landing._hint_in = 0.0
	await _step(5)
	_check("  but is not told to land again without a reason", world.landing.hint.is_empty())
	jet.health = jet.max_health * 0.3
	world.landing._hint_in = 0.0
	await _step(2)
	_check("A worn jet gets a hint to call the nearest airfield", world.landing.hint.contains("request landing at"))
	await _step(SECOND * 10)
	_check("  which goes away by itself", world.landing.hint.is_empty())


func _player() -> void:
	await _load("highlands")
	var jet: CharacterBody3D = world.jet
	var home: RefCounted = front.headquarters(false)
	var toward: Vector3 = front.headquarters(true).position - jet.global_position
	_check("The player starts behind the own headquarters, facing the enemy", Vector2(jet.global_position.x, jet.global_position.z).distance_to(home.at) < 4000.0
		and (-jet.global_basis.z).angle_to(Vector3(toward.x, 0.0, toward.z)) < 0.35)
	_check("  well above the ground", jet.global_position.y > world.terrain.clearance_height(jet.global_position.x, jet.global_position.z) + 500.0)
	# Hundreds of units must not get in the way of finding a jet.
	_check("Distant ground units are left to their groups", world.hud.area_map.contacts().all(func(contact): return contact[3].is_aircraft))
	var enemy: RefCounted = front.headquarters(true)
	jet.global_transform = Transform3D(Basis.looking_at(Vector3.FORWARD), enemy.position + Vector3(0.0, 700.0, 2200.0))
	var pick: Node3D = jet.targeting._best_radar_contact()
	_check("The target key finds ground units nearby", pick != null and not pick.is_aircraft)
	jet.global_position += Vector3(0.0, 0.0, 9000.0)
	pick = jet.targeting._best_radar_contact()
	_check("  and passes over those far away", pick == null or pick.is_aircraft or pick.global_position.distance_to(jet.global_position) < jet.targeting.MASSED_RANGE)
	world.hud.area_map._open()
	await _step(20)
	_check("The map shows the front up close", world.hud.area_map.visible and world.hud.area_map._span() < world.stage.half_width)


func _menu() -> void:
	Settings.warfare_setup = SETUP.normalize({})
	get_tree().current_scene = null
	var menu: Control = load(MENU).instantiate()
	get_tree().root.add_child(menu)
	get_tree().current_scene = menu
	await _step(3)
	_check("Endless Warfare stands in the menu after Endless Dogfight", menu.entries.keys().find("warfare") == menu.entries.keys().find("endless") + 1)
	menu.entries.warfare.pressed.emit()
	await _step(2)
	var page: Control = menu.pages.warfare
	_check("It opens its own page", page.visible and page._next.has_focus() and page.choices.size() == SETUP.OPTIONS.size())
	_check("Difficulty is a work in progress, and the skill of pilots is not up for choice", page.choices.difficulty.text == "Elite (WIP)" and page.choices.difficulty.choices.size() == 1 and not SETUP.OPTIONS.has("skill"))
	_check("  which old settings do not break", SETUP.normalize({"skill": "DEVIL", "size": "small"}) == SETUP.DEFAULTS.merged({"size": "small"}, true))
	page.choices.size._step(1)
	_check("The arrows change the size of the armies", page._draft.size == "large" and page.choices.size.text == "Large")
	page._next.pressed.emit()
	await _step(2)
	var ground: Control = menu.pages.warfare_ground
	_check("Then comes the battleground", ground.visible and not page.visible and Settings.warfare_setup.size == "large")
	_check("  with who fights where", ground.maps.ocean.get_child(0).get_child(2).text == GROUND.WARS.sea)
	_check("The sortie has everything to launch", ground.sortie.scene == WARFARE.resource_path and ground.sortie.aircraft.has("b29") and not ground.sortie.detail.is_empty())
	_check("Broken settings fall back to the defaults", SETUP.normalize({"size": "gigantic", "air": 4}) == SETUP.DEFAULTS and SETUP.normalize(null) == SETUP.DEFAULTS)
	menu.queue_free()
	await _step(2)
