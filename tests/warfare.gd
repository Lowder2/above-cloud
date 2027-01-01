extends Node
## Run with --headless --fixed-fps 60 res://tests/warfare.tscn.
## Add -- --part=maps, units, digging, capture, operation, support, air, player or menu to run one part.
##
## war_watch.gd plays whole wars to judge the balance, and war_shots.gd takes pictures.

const WARFARE := preload("res://scenes/flight/endless_warfare.tscn")
const SETUP := preload("res://scripts/world/warfare_setup.gd")
const GROUND := preload("res://scripts/world/battleground.gd")
const WAR_MAP := preload("res://scripts/warfare/war_map.gd")
const MODELS := preload("res://scripts/warfare/placeholder_models.gd")
const CATALOG := preload("res://scripts/surface/surface_catalog.gd")
const SUPPORT := preload("res://scripts/warfare/support.gd")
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
	for part: Array in [["maps", _maps], ["units", _units], ["digging", _digging], ["capture", _capture], ["operation", _operation],
			["support", _support], ["air", _air], ["player", _player], ["menu", _menu]]:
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
		for war_seed in 6:
			map.lay_out(rules.land, rules.sea, war_seed)
			fewest = mini(fewest, map.sites.size())
			var hostile := map.sites.filter(func(site): return site.hostile).size()
			fair = fair and absi(hostile * 2 - map.sites.size()) <= 2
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
		map.lay_out(rules.land, rules.sea, 3)
		var first := map.sites.map(func(site): return [site.at, site.kind, site.hostile])
		map.lay_out(rules.land, rules.sea, 3)
		_check("  the same seed gives the same front", first == map.sites.map(func(site): return [site.at, site.kind, site.hostile]))
		terrain.queue_free()
		await _step(1)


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
	_check("Nothing of the first is left", get_tree().get_nodes_in_group("surface").size() == drawn and front.losses[false] == 0)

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
	for side: bool in world.wings:
		for flight in world.wings[side].flights:
			flight.wait = 0.0
	await _step(SECOND * 3)
	var wings: Dictionary = world.wings
	_check("Both sides fly fighters, attackers and bombers", [false, true].all(func(side): return ["fighter", "attacker", "bomber"].all(func(role): return not wings[side].flying(role).is_empty())))
	var count: int = world.get_children().filter(func(node): return node is CharacterBody3D).size() - 1
	_check("%d jets at once are few enough to fly in detail" % count, count <= 24)
	_check("  at every setting", SETUP.FLIGHTS.values().all(func(flights): return [false, true].reduce(func(sum, side): return sum + flights[side].reduce(func(jets, flight): return jets + flight[2], 0), 0) <= 24))
	var bombers: RefCounted = wings[true].flights.filter(func(flight): return flight.role == "bomber")[0]
	_check("Bombers go for a building of the other side", is_instance_valid(bombers.prey) and not bombers.prey.is_enemy and bombers.prey.spec.speed == 0.0)
	var fighters: RefCounted = wings[false].flights.filter(func(flight): return flight.role == "fighter")[0]
	_check("Fighters keep their station over the front", fighters.squad.station.distance_to(front.headquarters(false).position) > 1000.0
		and fighters.jets[0].pilot.order == fighters.jets[0].pilot.Order.FOLLOW_ROUTE)
	for jet in fighters.jets.duplicate():
		jet.queue_free()
	await _step(SECOND * 2)
	_check("A lost flight is replaced after a while", fighters.jets.is_empty() and fighters.wait > 40.0)
	fighters.wait = 0.0
	await _step(SECOND * 2)
	_check("  from behind the own headquarters", fighters.jets.size() == 3 and fighters.jets[0].global_position.z > front.headquarters(false).at.y)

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


func _player() -> void:
	await _load("highlands")
	var jet: CharacterBody3D = world.jet
	var home: RefCounted = front.headquarters(false)
	var toward: Vector3 = front.headquarters(true).position - jet.global_position
	_check("The player starts behind the own headquarters, facing the enemy", Vector2(jet.global_position.x, jet.global_position.z).distance_to(home.at) < 4000.0
		and (-jet.global_basis.z).angle_to(Vector3(toward.x, 0.0, toward.z)) < 0.35)
	_check("  well above the ground", jet.global_position.y > world.terrain.clearance_height(jet.global_position.x, jet.global_position.z) + 500.0)
	world._service_in = 0.0
	jet.invulnerable = 0.0
	jet.health = 1.0
	jet.global_position = home.position + Vector3.UP * 3000.0
	world._serve_player()
	var high: bool = jet.health == 1.0
	jet.global_position = home.position + Vector3.UP * 600.0
	home.contested = true
	world._serve_player()
	var contested: bool = jet.health == 1.0
	home.contested = false
	world._serve_player()
	_check("A low pass over a quiet base repairs the jet", high and contested and jet.health == jet.max_health)
	jet.health = 1.0
	world._serve_player()
	_check("  but not twice in a row", jet.health == 1.0)
	jet.invulnerable = INF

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
