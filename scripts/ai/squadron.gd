extends RefCounted
## Up to four jets that travel in formation, fight on their own once somebody hostile is near,
## and form up again when the sky around them is clear.
##
## The squadron only gives its pilots orders. The world calls step() a few times a second.

## A little more than 2 km, since two squadrons close in by up to 1 km between two looks.
const BREAK_RANGE := 2200.0
const REGROUP_RANGE := 5000.0
const REGROUP_TIME := 3.0 # Seconds without a hostile in that range.
const GUARD_RANGE := 10000.0 # Guards meet hostiles this close to the player.
const STRAGGLER := 900.0 # Metres behind the leader at which it slows down.
const SLOW_PACE := 0.9 # Share of the top speed without afterburner.
const BURNER_PACE := 0.88 # Of the afterburner. The rest lets the others catch up.
const CROWD := 0.5 # Each squadron already after a rival makes it look this much farther away.
const DUEL := 0.4 # One that comes for this squadron looks this much nearer, so the two meet.

var members: Array[CharacterBody3D] = [] # Leader first.
var formed := true
## Stays near the player instead of looking for a fight elsewhere.
var guards := false
## The squadron to go after, or null for the player.
var quarry: RefCounted
var center := Vector3.ZERO
var reach := 0.0 # Distance from the center to the farthest member.

var _slots: Array[Vector2]
var _clear_time := 0.0
var _arrived := false


## The places beside and behind the leader, whose own comes first. Add the slowest jet first.
func _init(slots: Array[Vector2]) -> void:
	_slots = slots


func add(jet: CharacterBody3D) -> void:
	members.append(jet)
	_arrived = true
	jet.tree_exiting.connect(_lose.bind(jet))
	_measure()
	_keep_formation(null)


func _lose(jet: CharacterBody3D) -> void:
	members.erase(jet)
	_choose_leader()
	if is_lost():
		quarry = null # Two squadrons after each other would keep each other in memory.


## False while the jets are still on their way into the world.
func is_lost() -> bool:
	return _arrived and members.is_empty()


## "rivals" are the squadrons of the other side, and "allies" all those of this side.
func step(delta: float, rivals: Array, allies: Array, player: CharacterBody3D) -> void:
	if is_lost():
		return
	_measure()
	var fighting := _under_fire() or _meets(rivals, player, BREAK_RANGE if formed else REGROUP_RANGE)
	if formed and fighting:
		_break_up()
	elif not formed:
		_clear_time = 0.0 if fighting else _clear_time + delta
		formed = _clear_time >= REGROUP_TIME
		if formed:
			_choose_leader()
	if formed:
		_keep_formation(_goal(rivals, allies, player))


## The slowest jet leads, so that the others can always keep up.
func _choose_leader() -> void:
	var slowest := 0
	for i in members.size():
		if top_speed(members[i].aircraft_spec) < top_speed(members[slowest].aircraft_spec):
			slowest = i
	if slowest > 0:
		members.push_front(members.pop_at(slowest))


static func top_speed(spec: Dictionary) -> float:
	return spec.flight_profile.speed_ab


func _measure() -> void:
	center = Vector3.ZERO
	for jet in members:
		center += jet.current_position() / members.size()
	reach = 0.0
	for jet in members:
		reach = maxf(reach, center.distance_to(jet.current_position()))


func _break_up() -> void:
	formed = false
	_clear_time = 0.0
	for jet in members:
		jet.pilot.go_free()


## Flares may have drawn a missile away since the last look.
func _under_fire() -> bool:
	return members.any(func(jet): return jet.missile_inbound() or jet.flare_cooldown > 0.0)


## Whether a hostile is this close to any member.
func _meets(rivals: Array, player: CharacterBody3D, distance: float) -> bool:
	if members[0].is_enemy and not player.dead and not player.run and _is_near(player.global_position, distance):
		return true
	for rival in rivals:
		if rival.is_lost() or center.distance_to(rival.center) > distance + reach + rival.reach:
			continue
		for jet in rival.members:
			if not jet.dead and not jet.run and _is_near(jet.current_position(), distance):
				return true
	return false


func _is_near(point: Vector3, distance: float) -> bool:
	return members.any(func(jet): return jet.current_position().distance_to(point) < distance)


## Whom to fly to.
func _goal(rivals: Array, allies: Array, player: CharacterBody3D) -> CharacterBody3D:
	if members[0].is_enemy:
		if quarry and quarry.is_lost():
			quarry = pick_rival(rivals.filter(func(rival): return not rival.guards), allies, center)
		return quarry.members[0] if quarry else player
	if guards:
		var nearest := pick_rival(rivals, [], player.global_position)
		var close: bool = nearest != null and nearest.center.distance_to(player.global_position) < GUARD_RANGE
		quarry = nearest if close else null
	elif quarry == null or quarry.is_lost():
		quarry = pick_rival(rivals, allies, center)
	return quarry.members[0] if quarry else player


## The rival nearest to a place, unless others are after it already.
func pick_rival(rivals: Array, allies: Array, from: Vector3) -> RefCounted:
	var best: RefCounted
	var least := INF
	for rival in rivals:
		if rival.is_lost():
			continue
		var chasers := allies.filter(func(ally): return ally != self and ally.quarry == rival).size()
		var distance: float = from.distance_to(rival.center) * (1.0 + CROWD * chasers) * (DUEL if rival.quarry == self else 1.0)
		if distance < least:
			best = rival
			least = distance
	return best


## Without a goal the leader flies on as it was told before.
func _keep_formation(goal: CharacterBody3D) -> void:
	var leader := members[0]
	if goal:
		leader.pilot.patrol(goal, _pace())
	for i in range(1, members.size()):
		var pilot = members[i].pilot
		if pilot.order != pilot.Order.FORMATION or not is_same(pilot.subject, leader):
			var slot := _slots[i % _slots.size()]
			pilot.hold_formation(leader, Vector3(slot.x, 0.0, slot.y))


## As fast as the slowest member can follow, or flat out alone.
func _pace() -> float:
	if members.size() == 1:
		return 0.0
	var top := INF
	var dry := INF
	var behind := 0.0
	for jet in members:
		var profile: Dictionary = jet.aircraft_spec.flight_profile
		var burner: bool = jet.aircraft_spec.get("afterburner", true)
		top = minf(top, lerpf(profile.speed_max, profile.speed_ab, BURNER_PACE) if burner else profile.speed_max * SLOW_PACE)
		dry = minf(dry, profile.speed_max)
		behind = maxf(behind, jet.current_position().distance_to(members[0].current_position()))
	return dry * SLOW_PACE if behind > STRAGGLER else top
