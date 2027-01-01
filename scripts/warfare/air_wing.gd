extends RefCounted
## The flights of one side in Endless Warfare. Each is replaced some time after its last jet is
## lost, so the sky stays busy with few jets at a time.
##
## Fighters patrol over the sector that is being fought for, attackers go for ground units there,
## and bombers for bunkers, factories and bases.

const SQUADRON := preload("res://scripts/warfare/patrol_squadron.gd")
const PILOT := preload("res://scripts/ai/enemy_pilot.gd")

const START_BEHIND := 9000.0 # Metres behind the headquarters where flights come in.
const EDGE := 1200.0
const HEIGHTS := {"fighter": 2400.0, "attacker": 1100.0, "bomber": 3600.0}
const WAITS := {"fighter": Vector2(45.0, 75.0), "attacker": Vector2(60.0, 100.0), "bomber": Vector2(110.0, 170.0)}
const STRIKE_RANGE := 6500.0 # Attackers pick their own targets from here on.
const IDLE := 12.0 # Seconds without anything to attack before they move on.
const SQUAD_STEP := 0.25

const TARGET_VALUES := {"bunker": 1.5, "factory": 1.3, "barracks": 1.1, "command_post": 1.0, "platform": 1.2, "destroyer": 1.2, "trench": 0.7}


class Flight:
	var role: String
	var aircraft: Array # IDs, one for each jet.
	var level: int
	var jets: Array[CharacterBody3D] = []
	var squad: SQUADRON # Of fighters only.
	var wait := 0.0
	var goal: RefCounted # The sector that attackers go to.
	var idle := 0.0
	var prey: Node3D # Of bombers. May be gone.
	var flown := false


var front: Node3D
var world: Node3D
var is_enemy: bool
var flights: Array[Flight] = []
var _squad_in := 0.0
var _think_in := 0.0


func _init(owner: Node3D, hostile: bool) -> void:
	front = owner
	world = owner.world
	is_enemy = hostile


func add_flight(role: String, aircraft: Array, level: int, wait := 0.0) -> void:
	var flight := Flight.new()
	flight.role = role
	flight.aircraft = aircraft
	flight.level = level
	flight.wait = wait
	flights.append(flight)


## The jets of one role that are in the air.
func flying(role: String) -> Array[CharacterBody3D]:
	var found: Array[CharacterBody3D] = []
	for flight in flights:
		if flight.role == role:
			found.append_array(flight.jets.filter(_flies))
	return found


static func _flies(jet: Variant) -> bool:
	return is_instance_valid(jet) and not jet.dead


## "rivals" is the wing of the other side.
func step(delta: float, rivals: RefCounted) -> void:
	if not front.running:
		return
	_squad_in -= delta
	if _squad_in <= 0.0:
		_squad_in = SQUAD_STEP
		var hostile: Array = rivals._squads()
		for flight in flights:
			if flight.squad and not flight.jets.is_empty():
				flight.squad.step(SQUAD_STEP, hostile, [], world.jet)
	_think_in -= delta
	if _think_in > 0.0:
		return
	_think_in = 1.0
	for flight in flights:
		flight.jets = flight.jets.filter(_flies)
		if flight.jets.is_empty():
			if flight.flown:
				flight.flown = false
				flight.squad = null
				flight.wait = randf_range(WAITS[flight.role].x, WAITS[flight.role].y)
			flight.wait -= 1.0
			if flight.wait <= 0.0:
				_launch(flight)
			continue
		match flight.role:
			"fighter":
				flight.squad.station = _station()
			"attacker":
				_guide_attackers(flight)
			"bomber":
				_guide_bombers(flight)


func _squads() -> Array:
	return flights.filter(func(flight): return flight.squad != null and not flight.squad.is_lost()).map(func(flight): return flight.squad)


func _launch(flight: Flight) -> void:
	var home: Vector2 = front.headquarters(is_enemy).at
	var aim := _station()
	var away := (home - Vector2(aim.x, aim.z)).normalized()
	var start: Vector2 = world.stage.within(home + away.rotated(randf_range(-0.5, 0.5)) * START_BEHIND, EDGE)
	var poses: Array[Transform3D] = world._wing_poses(start, flight.aircraft.size(), aim, HEIGHTS[flight.role])
	if flight.role == "fighter":
		flight.squad = SQUADRON.new(world.WING_FORMATION)
		flight.squad.station = aim
	for i in poses.size():
		var jet: CharacterBody3D = world._spawn_ai(flight.level, flight.aircraft[i], poses[i], is_enemy)
		flight.jets.append(jet)
		if flight.squad:
			flight.squad.add(jet)
	flight.flown = true
	flight.goal = null
	flight.prey = null
	world.flight_launched(flight.role, is_enemy, flight.jets)


## Over the sector that is being fought for, a little to this side of it.
func _station() -> Vector3:
	var at: Vector3 = _contested().position
	var home: Vector3 = front.headquarters(is_enemy).position
	at += (home - at).normalized() * minf(1500.0, home.distance_to(at))
	return Vector3(at.x, at.y + HEIGHTS.fighter, at.z)


## An own sector under attack comes first, then the one the army wants.
func _contested() -> RefCounted:
	for sector: RefCounted in front.sectors_of(is_enemy):
		if sector.contested:
			return sector
	var wanted: Dictionary = front.commanders[is_enemy].focus
	for naval: bool in [false, true]:
		if wanted.get(naval) and wanted[naval].is_enemy != is_enemy:
			return wanted[naval]
	for sector: RefCounted in front.sectors_of(is_enemy):
		if sector.is_front():
			return sector
	return front.headquarters(is_enemy)


# --- Attackers ---

func _guide_attackers(flight: Flight) -> void:
	var leader := flight.jets[0]
	if flight.goal == null:
		flight.goal = _contested()
		flight.idle = 0.0
		var at: Vector3 = flight.goal.position
		leader.pilot.follow_route([Vector3(at.x, at.y + HEIGHTS.attacker, at.z)], STRIKE_RANGE * 0.9)
		for i in range(1, flight.jets.size()):
			flight.jets[i].pilot.hold_formation(leader, Vector3(110.0 * i, 20.0, 90.0 * i))
		return
	if leader.pilot.order == leader.pilot.Order.FOLLOW_ROUTE and leader.global_position.distance_to(flight.goal.position) > STRIKE_RANGE:
		return
	var busy := false
	for jet in flight.jets:
		if jet.pilot.order != jet.pilot.Order.FREE:
			jet.pilot.go_free()
		busy = busy or is_instance_valid(jet.pilot.ground)
	flight.idle = 0.0 if busy else flight.idle + 1.0
	if flight.idle > IDLE:
		flight.goal = null


# --- Bombers ---

func _guide_bombers(flight: Flight) -> void:
	var leader := flight.jets[0]
	for i in range(1, flight.jets.size()):
		var pilot = flight.jets[i].pilot
		if pilot.order != pilot.Order.FORMATION or not is_same(pilot.subject, leader):
			pilot.hold_formation(leader, pilot.BOX[(i - 1) % pilot.BOX.size()])
	if is_instance_valid(flight.prey) and flight.prey.alive and flight.prey.is_enemy != is_enemy:
		if leader.pilot.order != leader.pilot.Order.ATTACK:
			leader.pilot.attack(flight.prey)
		return
	flight.prey = _bomb_target(leader.global_position)
	if flight.prey:
		leader.pilot.attack(flight.prey)


## The building or ship most worth a carpet. Near the fighting they count more, because that is
## where they help the army.
func _bomb_target(from: Vector3) -> Node3D:
	var fight: Vector3 = _contested().position
	var best: Node3D
	var most := 0.0
	for unit: Node3D in front.units:
		if unit.is_enemy == is_enemy or not unit.alive or not TARGET_VALUES.has(unit.kind):
			continue
		var score: float = TARGET_VALUES[unit.kind] / (1.0 + unit.global_position.distance_to(fight) / 5000.0) / (1.0 + unit.global_position.distance_to(from) / 30000.0)
		if score > most:
			most = score
			best = unit
	return best


## Everybody leaves, before the next operation.
func disband() -> void:
	for flight in flights:
		for jet in flight.jets:
			if _flies(jet):
				world._drop_contact(jet)
				jet.queue_free()
		flight.jets.clear()
		flight.squad = null
		flight.goal = null
		flight.flown = false
		flight.wait = randf_range(2.0, 10.0)
