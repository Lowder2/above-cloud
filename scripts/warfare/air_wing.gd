extends RefCounted
## The flights of one side in Endless Warfare. Each is replaced some time after its last jet is
## lost, so the sky stays busy with few jets at a time.
##
## Fighters patrol over the sector that is being fought for, attackers go for ground units there,
## and bombers for bunkers, factories and bases.
##
## The general hires the pilots for each flight, see commander.gd. Who lands gets the price back,
## since the pilot can fly again.
##
## Two more fighters escort each flight of bombers, and a Novice guards each group of the army. They
## cost nothing.
##
## Most flights can come in at once, already in the air over an own sector that is far from the
## player. Bombers, Aces and Devils have to take off from an airport, one by one, and circle over it
## until all of them are up. In an
## emergency the general sends them off as they are. Any other flight may start there as well, and
## all of them come back to land after a while.

const SQUADRON := preload("res://scripts/warfare/patrol_squadron.gd")
const PILOT := preload("res://scripts/ai/enemy_pilot.gd")

const SPAWN_FAR := 12000.0 # Metres from the player at least, where flights come in...
const SPAWN_CLEAR := 4500.0 # ...and from hostile jets.
const SPAWN_BEHIND := 1200.0 # On the own side of a sector.
const ESCORT_PLACES := [Vector3(-260.0, 120.0, 60.0), Vector3(260.0, 160.0, 100.0)] # Beside the bombers: right, up and back.
const ESCORT_WAIT := Vector2(20.0, 35.0) # Seconds until a lost escort is replaced.
const GUARD_WAIT := Vector2(70.0, 110.0) # The same for the guard of a group.
const GUARD_HEIGHT := 900.0
const EDGE := 1200.0
const HEIGHTS := {"fighter": 2400.0, "attacker": 1100.0, "bomber": 3600.0}
const WAITS := {"fighter": Vector2(45.0, 75.0), "attacker": Vector2(60.0, 100.0), "bomber": Vector2(110.0, 170.0)}
const STRIKE_RANGE := 6500.0 # Attackers pick their own targets from here on.
const IDLE := 12.0 # Seconds without anything to attack before they move on.
const SQUAD_STEP := 0.25

const TARGET_VALUES := {"bunker": 1.5, "factory": 1.3, "barracks": 1.1, "command_post": 1.0, "platform": 1.2, "destroyer": 1.2, "trench": 0.7}

## Share of the other flights that take off from an airport instead of coming in from elsewhere.
const HOME_START := 0.3
const GATHER_HEIGHT := 950.0 # Above the airport, where a squadron circles until it is complete.
const GATHER_HALF := 2300.0 # Half the side of the square that it flies.
const GATHERED := 2600.0 # Metres from the leader that count as there.
const GATHER_LIMIT := 420.0 # Seconds. Nobody waits longer for the last ones.
## Seconds in the air before a flight goes home, and how long it takes to turn it around.
const SORTIES := {"fighter": Vector2(320.0, 480.0), "attacker": Vector2(300.0, 460.0), "bomber": Vector2(320.0, 460.0)}
const TURNAROUND := Vector2(8.0, 20.0)
## Share of the usual wait for flights that come from an airport, since taking off takes long.
const HOME_WAIT := 0.25
const HOLDING_RADIUS := 800.0
const LANDING_LIMIT := 300.0 # Seconds. Whoever has not landed by then goes back to the front.

const MAKE_UP := Vector2(35.0, 60.0) # Seconds until a flight gets new jets for those it has lost.
const SAVING := 40.0 # Seconds that the general leaves a flight out to save up for the pilots it wants.
const NOVICE_WAIT := 0.4 # Share of the usual wait, since Novices are never hard to find.
const MOST_RETURNING := 2
const COVER_TIME := 100.0 # Seconds that a flight stays with the player.
const ATTACK_TIME := 90.0
const CALLSIGNS := {"fighter": "RAVEN", "attacker": "MALLET", "bomber": "ATLAS"}

## WAITING   Nobody is there.
## GATHERING Some are still on the ground, or circling above the airport.
## FLYING    They do their job.
## RETURNING On the way home, landing or taxiing.
enum State { WAITING, GATHERING, FLYING, RETURNING }


class Flight:
	var role: String
	var aircraft: Array # IDs, one for each jet that it can have.
	var crew: Array = [] # The ones it has this time.
	var skill := PILOT.Skill.OFF # Of its pilots. OFF until the general has decided.
	var hired := true # Or its pilots are given, and cost nothing.
	var title: String
	var state := State.WAITING
	var jets: Array[CharacterBody3D] = []
	var squad: SQUADRON # Of fighters only.
	var wait := 0.0
	var from_home := false # Takes off from an airport, if there is time.
	var goal: RefCounted # The sector that attackers go to.
	var idle := 0.0
	var prey: Node3D # Of bombers. May be gone.
	var airport: Node3D # Where it starts or lands.
	var hangar: Array = [] # IDs that have not left theirs yet.
	var clock := 0.0 # Seconds in this state.
	var sortie := 0.0 # Seconds left until it goes home.
	var landed := 0 # Jets that are back in a hangar.
	var cover := 0.0 # Seconds left at the side of the player.
	var mark: Node3D # What the player wants gone. May be.
	var mark_time := 0.0
	var escorts: Array[CharacterBody3D] = [] # Of bombers.
	var escort_wait := 0.0

	## Whether only an airport can send it.
	func is_heavy() -> bool:
		return role == "bomber" or skill >= PILOT.Skill.ACE


var front: Node3D
var world: Node3D
var is_enemy: bool
var flights: Array[Flight] = []
var guards_army := true # Off in some tests.
var _guards := {} # Group of the army to the jet that guards it.
var _guard_waits := {} # Group to seconds until it gets one.
var _spares: Array[CharacterBody3D] = [] # Guards of groups that are lost.
var _squad_in := 0.0
var _think_in := 0.0


func _init(owner: Node3D, hostile: bool) -> void:
	front = owner
	world = owner.world
	is_enemy = hostile


## The general chooses the pilots, unless "skill" is given.
func add_flight(role: String, aircraft: Array, wait := 0.0, skill := PILOT.Skill.OFF) -> void:
	var flight := Flight.new()
	flight.role = role
	flight.aircraft = aircraft
	flight.crew = aircraft
	flight.skill = skill
	flight.hired = skill == PILOT.Skill.OFF
	flight.wait = wait
	flight.title = "%s %d" % [CALLSIGNS[role], flights.filter(func(other): return other.role == role).size() + 1]
	flights.append(flight)


## The jets of one role that are in the air, without those that are landing or taking off.
func flying(role: String) -> Array[CharacterBody3D]:
	var found: Array[CharacterBody3D] = []
	for flight in flights:
		if flight.role == role:
			found.append_array(flight.jets.filter(func(jet): return _flies(jet) and _is_up(jet)))
	return found


## Escorts and guards, which belong to no squadron.
func loners() -> Array:
	var found: Array = _guards.values() + _spares
	for flight in flights:
		found.append_array(flight.escorts)
	return found.filter(_flies)


static func _flies(jet: Variant) -> bool:
	return is_instance_valid(jet) and not jet.dead and not jet.is_queued_for_deletion()


static func _is_up(jet: CharacterBody3D) -> bool:
	return jet.run == null


## "rivals" is the wing of the other side.
func step(delta: float, rivals: RefCounted) -> void:
	if not front.running:
		return
	_squad_in -= delta
	if _squad_in <= 0.0:
		_squad_in = SQUAD_STEP
		var hostile: Array = rivals._squads()
		var strays: Array = rivals.loners()
		for flight in flights:
			if flight.squad and not flight.squad.is_lost() and not flight.squad.members.is_empty() and flight.mark_time <= 0.0:
				flight.squad.strays = strays
				flight.squad.step(SQUAD_STEP, hostile, [], world.jet)
	_think_in -= delta
	if _think_in > 0.0:
		return
	_think_in = 1.0
	for flight in flights:
		flight.jets = flight.jets.filter(_flies)
		flight.clock += 1.0
		match flight.state:
			State.WAITING:
				flight.wait -= 1.0
				if flight.wait <= 0.0:
					_launch(flight)
			State.GATHERING:
				_gather(flight)
			State.FLYING:
				_lead(flight)
			State.RETURNING:
				_bring_home(flight)
		if flight.role == "bomber":
			_escort(flight)
	if guards_army:
		_guard_groups()


func _enter(flight: Flight, state: State) -> void:
	flight.state = state
	flight.clock = 0.0


func _squads() -> Array:
	return flights.filter(func(flight): return flight.squad != null and not flight.squad.is_lost() and not flight.squad.members.is_empty()) \
		.map(func(flight): return flight.squad)


## Until the next one takes its place.
func _stand_down(flight: Flight, wait: Vector2) -> void:
	_enter(flight, State.WAITING)
	flight.squad = null
	flight.goal = null
	flight.prey = null
	flight.mark = null
	flight.mark_time = 0.0
	flight.cover = 0.0
	flight.airport = null
	flight.hangar.clear()
	flight.landed = 0
	flight.escort_wait = 0.0
	if flight.hired:
		flight.skill = front.commanders[is_enemy].choose_skill(flight.role, flight.aircraft[0], _is_pressed())
	flight.from_home = flight.is_heavy() or randf() < HOME_START
	flight.wait = randf_range(wait.x, wait.y) * (HOME_WAIT if flight.from_home and wait != TURNAROUND else _pace(flight))


func _pace(flight: Flight) -> float:
	return NOVICE_WAIT if flight.hired and flight.skill == PILOT.Skill.NOVICE else 1.0


func _launch(flight: Flight) -> void:
	var haste: bool = front.commanders[is_enemy].needs_haste()
	var airport: Node3D = _start_airport()
	if flight.hired and not _hire(flight, airport != null):
		return
	if airport and (flight.is_heavy() or (not haste and flight.from_home)):
		_start_from(flight, airport)
	elif not flight.is_heavy():
		_call_in(flight)
	# Otherwise it stays in its hangars until an airport is open.


## Whether the general needs jets now rather than good ones.
func _is_pressed() -> bool:
	if front.commanders[is_enemy].needs_haste():
		return true
	return flying("fighter").size() * 2 < world.wings[not is_enemy].flying("fighter").size()


## Returns whether the general has found pilots for a flight and paid for them.
func _hire(flight: Flight, has_airport: bool) -> bool:
	if flight.role == "bomber" and not has_airport:
		return false
	var general: RefCounted = front.commanders[is_enemy]
	var pressed := _is_pressed()
	if flight.skill == PILOT.Skill.OFF or (flight.role != "bomber" and flight.is_heavy() and (pressed or not has_airport)):
		flight.skill = general.choose_skill(flight.role, flight.aircraft[0], pressed or not has_airport)
	var deal: Dictionary = general.hire(flight.role, flight.skill, flight.aircraft.size(), pressed or -flight.wait > SAVING)
	if deal.is_empty():
		return false
	flight.skill = deal.skill
	flight.crew = flight.aircraft.slice(0, deal.jets)
	return true


## The open airport with the most runways for jets, and of those the one nearest to the front.
func _start_airport() -> Node3D:
	var fight: Vector3 = _contested().position
	var open: Array = front.airports_of(is_enemy).filter(func(airport): return airport.is_open())
	var score := func(airport): return maxi(airport.runways - 1, 1) * 6000.0 - airport.position.distance_to(fight)
	return open.reduce(func(best, airport): return airport if best == null or score.call(airport) > score.call(best) else best, null)


## Where jets come in: over an own sector as close to a place as possible, but never close to the
## player or to hostile jets.
func _entry(to: Vector3) -> Vector2:
	var target := Vector2(to.x, to.z)
	var eye := Vector2(world.jet.global_position.x, world.jet.global_position.z)
	var home: Vector2 = front.headquarters(is_enemy).at
	var back: Vector2 = (home - front.headquarters(not is_enemy).at).normalized()
	var best := home
	var least := INF
	for sector: RefCounted in front.sectors_of(is_enemy):
		var at: Vector2 = world.stage.within(sector.at + back.rotated(randf_range(-0.8, 0.8)) * SPAWN_BEHIND, EDGE)
		if not sector.contested and at.distance_to(target) < least and _is_clear(at, eye):
			least = at.distance_to(target)
			best = at
	if least < INF:
		return best
	for i in 16: # The player is too close to all of them.
		var at: Vector2 = world.stage.within(eye + Vector2.from_angle(TAU * i / 16.0) * SPAWN_FAR * 1.1, EDGE)
		var cost := at.distance_to(home) + (0.0 if at.distance_to(eye) >= SPAWN_FAR else 100000.0)
		if cost < least:
			least = cost
			best = at
	return best


func _is_clear(at: Vector2, eye: Vector2) -> bool:
	return at.distance_to(eye) >= SPAWN_FAR and not world.battle.jets.any(func(jet): return jet.is_enemy != is_enemy \
		and Vector2(jet.global_position.x, jet.global_position.z).distance_to(at) < SPAWN_CLEAR)


## Next to a friend if that is far enough from the player.
func _entry_beside(friend: Vector3) -> Vector2:
	var at: Vector2 = world.stage.within(Vector2(friend.x, friend.z) + Vector2.from_angle(randf() * TAU) * SPAWN_BEHIND, EDGE)
	return at if _is_clear(at, Vector2(world.jet.global_position.x, world.jet.global_position.z)) else _entry(friend)


## Level poses over a place, headed for another.
func _poses(at: Vector2, count: int, aim: Vector3, height: float) -> Array[Transform3D]:
	var toward := Vector2(aim.x, aim.z) - at
	if toward.length() < 100.0:
		toward = front.headquarters(not is_enemy).at - at
	toward = at + toward.normalized() * 10000.0
	var level: float = maxf(world.terrain.surface_height(at.x, at.y), 0.0) + height
	return world._wing_poses(at, count, Vector3(toward.x, level, toward.y), level)


## Out of nowhere, in formation and already in the air.
func _call_in(flight: Flight) -> void:
	_bring_in(flight, flight.crew)
	_set_out(flight)


func _bring_in(flight: Flight, aircraft: Array) -> void:
	var aim := _station()
	var poses := _poses(_entry(aim), aircraft.size(), aim, HEIGHTS[flight.role])
	for i in poses.size():
		_join(flight, world._spawn_ai(flight.skill, aircraft[i], poses[i], is_enemy), aim)
		_rise(flight, flight.jets[-1])


func _join(flight: Flight, jet: CharacterBody3D, aim: Vector3) -> void:
	flight.jets.append(jet)
	if flight.role == "fighter" and flight.squad == null:
		flight.squad = SQUADRON.new(world.WING_FORMATION)
		flight.squad.station = aim


## A jet that is in the air takes its place.
func _rise(flight: Flight, jet: CharacterBody3D) -> void:
	if flight.squad and not flight.squad.members.has(jet):
		flight.squad.add(jet)


func _set_out(flight: Flight) -> void:
	_enter(flight, State.FLYING)
	flight.goal = null
	flight.prey = null
	flight.wait = randf_range(MAKE_UP.x, MAKE_UP.y) * _pace(flight)
	flight.sortie = randf_range(SORTIES[flight.role].x, SORTIES[flight.role].y)
	if flight.squad:
		flight.squad.station = _station()
	world.flight_launched(flight, is_enemy)


# --- From an airport ---

## Airports change hands with their sector.
func _may_use(airport: Node3D) -> bool:
	return airport.is_open() and airport.is_enemy == is_enemy


func _start_from(flight: Flight, airport: Node3D) -> void:
	_enter(flight, State.GATHERING)
	flight.airport = airport
	flight.hangar = flight.crew.duplicate()
	_gather(flight)


func _gather_point(flight: Flight) -> Vector3:
	return flight.airport.position + Vector3.UP * (GATHER_HEIGHT + (500.0 if flight.role == "bomber" else 0.0))


## Jets leave their hangars, take off and circle above the airport. The flight departs when all
## of them are there, or when the general cannot wait.
func _gather(flight: Flight) -> void:
	var airport := flight.airport
	while not flight.hangar.is_empty() and _may_use(airport) and airport.has_room():
		_join(flight, airport.launch(flight.skill, flight.hangar.pop_front()), _gather_point(flight))
	if flight.jets.is_empty() and (flight.hangar.is_empty() or not _may_use(airport)):
		_stand_down(flight, WAITS[flight.role])
		return
	var up := flight.jets.filter(_is_up)
	if up.is_empty():
		return
	for jet: CharacterBody3D in up:
		_rise(flight, jet)
	var leader: CharacterBody3D = up[0]
	if flight.squad == null:
		_circle(flight, up)
	if not _may_use(airport):
		flight.hangar.clear() # Whoever is not out yet is lost with it.
	var complete: bool = flight.hangar.is_empty() and up.size() == flight.jets.size() \
		and up.all(func(jet): return jet.global_position.distance_to(leader.global_position) < GATHERED)
	var hurried: bool = front.commanders[is_enemy].needs_haste()
	if complete or hurried or flight.clock > GATHER_LIMIT:
		if not complete:
			flight.hangar.clear() # Those on their way out follow as soon as they are up.
			if hurried and flight.is_heavy():
				world.flight_hurried(flight, is_enemy)
		_set_out(flight)


func _circle(flight: Flight, up: Array) -> void:
	var leader: CharacterBody3D = up[0]
	if leader.pilot.order != leader.pilot.Order.FOLLOW_ROUTE:
		var middle := _gather_point(flight)
		var box := []
		for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
			box.append(middle + Vector3(corner.x, 0.0, corner.y) * GATHER_HALF)
		leader.pilot.follow_route(box, 900.0, 0.0, true)
	_follow_leader(flight, up)


func _follow_leader(flight: Flight, up: Array) -> void:
	for i in range(1, up.size()):
		var pilot = up[i].pilot
		if pilot.order != pilot.Order.FORMATION or not is_same(pilot.subject, up[0]):
			pilot.hold_formation(up[0], pilot.BOX[(i - 1) % pilot.BOX.size()] if flight.role == "bomber" else Vector3(110.0 * i, 20.0, 90.0 * i))


# --- At work ---

func _lead(flight: Flight) -> void:
	if flight.jets.is_empty():
		_stand_down(flight, WAITS[flight.role])
		return
	var up := flight.jets.filter(_is_up)
	if up.is_empty():
		return
	for jet: CharacterBody3D in up: # Latecomers.
		_rise(flight, jet)
	flight.sortie -= 1.0
	flight.cover -= 1.0
	_reinforce(flight)
	if flight.mark_time > 0.0:
		_attack_mark(flight, up)
		return
	if flight.sortie <= 0.0 and flight.cover <= 0.0 and up.size() == flight.jets.size() and not _is_busy(flight) \
			and flights.filter(func(other): return other.state == State.RETURNING).size() < MOST_RETURNING: # A few at a time, to keep the sky busy.
		var airport: Node3D = front.nearest_airport(is_enemy, up[0].global_position)
		if airport:
			_send_home(flight, airport)
			return
	match flight.role:
		"fighter":
			flight.squad.station = world.jet.global_position + Vector3.UP * 150.0 if flight.cover > 0.0 and not world.jet.dead else _station()
		"attacker":
			_guide_attackers(flight, up)
		"bomber":
			_guide_bombers(flight, up)


## The general makes up for losses out of nowhere as well, except among Aces, Devils and bombers.
func _reinforce(flight: Flight) -> void:
	if flight.is_heavy() or flight.jets.size() >= flight.crew.size():
		flight.wait = randf_range(MAKE_UP.x, MAKE_UP.y) * _pace(flight)
		return
	flight.wait -= 1.0
	if flight.wait <= 0.0 and (not flight.hired or front.commanders[is_enemy].pay(flight.role, flight.skill, flight.crew.size() - flight.jets.size())):
		_bring_in(flight, flight.crew.slice(flight.jets.size()))
		flight.sortie = maxf(flight.sortie, SORTIES[flight.role].x * 0.5)


func _is_busy(flight: Flight) -> bool:
	match flight.role:
		"fighter":
			return not flight.squad.formed
		"bomber": # Not in the middle of a run.
			return is_instance_valid(flight.prey) and flight.jets[0].global_position.distance_to(flight.prey.global_position) < 6000.0
	return false


# --- Homeward ---

func _send_home(flight: Flight, airport: Node3D) -> void:
	_enter(flight, State.RETURNING)
	flight.airport = airport
	flight.squad = null # From now on, each flies alone.
	flight.goal = null
	flight.prey = null
	flight.landed = 0
	for jet in flight.jets:
		_approach(jet, airport)


func _approach(jet: CharacterBody3D, airport: Node3D) -> void:
	jet.pilot.follow_route(airport.holding(), HOLDING_RADIUS, 0.0, true)


func _bring_home(flight: Flight) -> void:
	var airport := flight.airport
	if flight.jets.is_empty(): # Landed or lost.
		_stand_down(flight, TURNAROUND if flight.landed > 0 else WAITS[flight.role])
		return
	var up := flight.jets.filter(_is_up)
	if up.is_empty():
		return
	if not _may_use(airport) or flight.clock > LANDING_LIMIT:
		var other: Node3D = front.nearest_airport(is_enemy, up[0].global_position)
		if other and other != airport:
			_send_home(flight, other)
		else:
			if flight.role == "fighter":
				flight.squad = SQUADRON.new(world.WING_FORMATION)
				for jet: CharacterBody3D in up:
					flight.squad.add(jet)
			_set_out(flight)
		return
	for jet: CharacterBody3D in up:
		if jet.pilot.order != jet.pilot.Order.FOLLOW_ROUTE:
			_approach(jet, airport)


## Called in every physics step, since jets pass the entry to the runway quickly.
func land_jets() -> void:
	for flight in flights:
		if flight.state != State.RETURNING or not _may_use(flight.airport):
			continue
		for jet in flight.jets:
			if _flies(jet) and _is_up(jet) and flight.airport.accept(jet):
				flight.airport.movers[-1].finished.connect(func(_run): _on_parked(flight))
				break


func _on_parked(flight: Flight) -> void:
	flight.landed += 1
	if flight.hired:
		front.commanders[is_enemy].refund(front.COMMANDER.price(flight.role, flight.skill))


# --- Wishes of the player ---

## The nearest flight of these roles that has somebody in the air and nothing better to do.
func _nearest(roles: Array, to: Vector3) -> Flight:
	var best: Flight
	var least := INF
	for flight in flights:
		if not roles.has(flight.role) or flight.state != State.FLYING:
			continue
		for jet in flight.jets:
			if _flies(jet) and _is_up(jet) and jet.global_position.distance_to(to) < least:
				least = jet.global_position.distance_to(to)
				best = flight
	return best


## Fighters come to the player and stay for a while. Returns the flight or null.
func ask_for_cover() -> Flight:
	var flight := _nearest(["fighter"], world.jet.global_position)
	if flight:
		flight.mark = null
		flight.mark_time = 0.0
		flight.cover = COVER_TIME
		flight.squad.station = world.jet.global_position
	return flight


## The flight that suits a target best goes after it. Returns it or null.
func ask_to_attack(target: Node3D) -> Flight:
	var flight: Flight
	if target.is_aircraft:
		flight = _nearest(["fighter"], target.global_position)
	else:
		flight = _nearest(["attacker"], target.global_position)
		if flight == null:
			flight = _nearest(["fighter"], target.global_position)
	if flight:
		flight.mark = target
		flight.mark_time = ATTACK_TIME
		flight.cover = 0.0
		flight.goal = null
	return flight


func _attack_mark(flight: Flight, up: Array) -> void:
	flight.mark_time -= 1.0
	if flight.mark_time <= 0.0 or not is_instance_valid(flight.mark) or not flight.mark.alive or flight.mark.is_enemy == is_enemy:
		flight.mark = null
		flight.mark_time = 0.0
		for jet: CharacterBody3D in up:
			jet.pilot.go_free()
		if flight.squad:
			flight.squad.formed = false # It forms up again by itself.
		return
	for jet: CharacterBody3D in up:
		if jet.pilot.order != jet.pilot.Order.ATTACK or not is_same(jet.pilot.subject, flight.mark):
			jet.pilot.attack(flight.mark)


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

func _guide_attackers(flight: Flight, up: Array) -> void:
	var leader: CharacterBody3D = up[0]
	if flight.goal == null:
		flight.goal = _contested()
		flight.idle = 0.0
		var at: Vector3 = flight.goal.position
		leader.pilot.follow_route([Vector3(at.x, at.y + HEIGHTS.attacker, at.z)], STRIKE_RANGE * 0.9)
		_follow_leader(flight, up)
		return
	if leader.pilot.order == leader.pilot.Order.FOLLOW_ROUTE and leader.global_position.distance_to(flight.goal.position) > STRIKE_RANGE:
		return
	var busy := false
	for jet: CharacterBody3D in up:
		if jet.pilot.order != jet.pilot.Order.FREE:
			jet.pilot.go_free()
		busy = busy or is_instance_valid(jet.pilot.ground)
	flight.idle = 0.0 if busy else flight.idle + 1.0
	if flight.idle > IDLE:
		flight.goal = null


# --- Bombers ---

func _guide_bombers(flight: Flight, up: Array) -> void:
	var leader: CharacterBody3D = up[0]
	_follow_leader(flight, up)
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


## Two fighters stay with the bombers while any of them is in the air, and are replaced when they
## are lost. Without bombers they fight on their own until the next ones take off.
func _escort(flight: Flight) -> void:
	flight.escorts = flight.escorts.filter(_flies)
	var up := flight.jets.filter(func(jet): return _flies(jet) and _is_up(jet))
	if up.is_empty():
		for jet in flight.escorts:
			if jet.pilot.order == jet.pilot.Order.ESCORT:
				jet.pilot.go_free()
		return
	var leader: CharacterBody3D = up[0]
	var missing := ESCORT_PLACES.size() - flight.escorts.size()
	if missing == 0:
		flight.escort_wait = randf_range(ESCORT_WAIT.x, ESCORT_WAIT.y)
	else:
		flight.escort_wait -= 1.0
		if flight.escort_wait <= 0.0:
			var aircraft: String = world.SETUP.GUARDS[is_enemy]
			var skill: int = front.commanders[is_enemy].choose_skill("fighter", aircraft, true)
			var at := leader.global_position
			for pose in _poses(_entry_beside(at), missing, at, HEIGHTS.bomber):
				flight.escorts.append(world._spawn_ai(skill, aircraft, pose, is_enemy))
	for i in flight.escorts.size():
		var pilot = flight.escorts[i].pilot
		if pilot.order != pilot.Order.ESCORT or not is_same(pilot.subject, leader):
			pilot.escort(leader, ESCORT_PLACES[i])


# --- Guards of the army ---

## A Novice circles over each group on the move. One comes in at a time.
func _guard_groups() -> void:
	for group: RefCounted in _guards.keys():
		if not _flies(_guards[group]):
			_guard_waits[group] = randf_range(GUARD_WAIT.x, GUARD_WAIT.y)
			_guards.erase(group)
		elif group.is_lost():
			_spares.append(_guards[group])
			_guards.erase(group)
	for group: RefCounted in _guard_waits.keys():
		if group.is_lost():
			_guard_waits.erase(group)
	_spares = _spares.filter(_flies)
	var sent := false
	for group: RefCounted in front.groups:
		if group.is_enemy != is_enemy or group.fixed or group.is_lost():
			continue
		if not _guards.has(group):
			if not _spares.is_empty():
				_spares.sort_custom(func(a, b): return a.global_position.distance_to(group.center) > b.global_position.distance_to(group.center))
				_guards[group] = _spares.pop_back()
			else:
				_guard_waits[group] = _guard_waits.get(group, 0.0) - 1.0
				if sent or _guard_waits[group] > 0.0:
					continue
				sent = true
				_guard_waits.erase(group)
				var pose: Transform3D = _poses(_entry_beside(group.center), 1, group.center, GUARD_HEIGHT)[0]
				_guards[group] = world._spawn_ai(PILOT.Skill.NOVICE, world.SETUP.GUARDS[is_enemy], pose, is_enemy)
		var pilot = _guards[group].pilot
		if pilot.order != pilot.Order.ESCORT or not is_instance_valid(pilot.subject) or not group.units.has(pilot.subject):
			pilot.escort(group.units[0])


## Everybody leaves, before the next operation.
func disband() -> void:
	for flight in flights:
		for jet in flight.jets:
			if _flies(jet):
				world.dismiss(jet)
		flight.jets.clear()
		_stand_down(flight, Vector2(2.0, 10.0))
	for jet: CharacterBody3D in loners():
		world.dismiss(jet)
	for flight in flights:
		flight.escorts.clear()
	_guards.clear()
	_guard_waits.clear()
	_spares.clear()
