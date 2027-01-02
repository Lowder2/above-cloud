extends RefCounted
## Half a dozen or so units that march, fight and dig in together. The commander tells a group where to
## go and whether to attack. How it gets there, when it stops to fight and when it digs in by
## itself is decided here.
##
## The garrison of a sector is a group too, one that never moves.

enum State { HOLD, MARCH, FIGHT }

## Some land groups also get an anti-air gun, see ESCORTED in front.gd.
const KINDS := {
	"armor": {"title": "ARMOR", "units": ["tank", "tank", "tank", "tank", "apc", "apc"], "cost": 120.0, "wedge": true},
	"infantry": {"title": "INFANTRY", "units": ["infantry", "infantry", "infantry", "infantry", "infantry", "apc", "apc"], "cost": 90.0},
	"artillery": {"title": "ARTILLERY", "units": ["howitzer", "howitzer", "howitzer"], "cost": 100.0, "stays_back": true, "sight": 7000.0},
	"flotilla": {"title": "FLOTILLA", "units": ["destroyer", "patrol_boat", "patrol_boat", "patrol_boat"], "cost": 170.0, "naval": true, "sight": 6500.0, "gap": 190.0},
	"garrison": {"title": "GARRISON", "units": [], "cost": 0.0},
}

## How far away hostiles count as in contact, for vehicles and for ships.
const SIGHT := 1900.0
const SEA_SIGHT := 3200.0
const HOLD_ON := 1.25 # A fight goes on up to this much farther away than it started.
const FIRST_BOUND := 2.0 # Seconds until the first move of an attack.
const MARCH_PACE := 34.0 # Metres per second.
const SHIP_PACE := 24.0
const ATTACK_PACE := 16.0
const COLUMN_GAP := 24.0
const FILE_OFFSET := 0.8 # Groups march in two staggered files, this share of their gap beside the way...
const LOOSE := 0.3 # ...and up to this much farther out or in, so that they do not look drawn with a ruler.
const WEDGE := 0.6 # How far each unit of an attacking wedge hangs back, as a share of the gap between them.
const LINE_GAP := 42.0
const SECOND_RANK := 90.0
const SUPPORTS := ["aa", "apc"] # Stand behind the others.
## A group goes on with an attack while it is at least this strong, compared to the enemy. The
## second is for groups that are part of a push.
const BOLD := 0.85
const DARING := 0.4
const BOUND := 130.0 # Metres that an attack moves forward at a time...
const BOUND_TIME := 7.0 # ...and the seconds between two such moves.
const CLOSEST := 380.0 # It stops this far from the enemy.
const SEA_SCALE := 2.5 # Ships keep this much more distance and move this much farther at a time.
const CALM := 4.0 # Seconds without contact before it goes on.
const DIG_AFTER := 9.0 # Seconds of holding before it digs in.
const PINNED_DIG := 5.0 # The same when an attack is stuck.
const HELP_RANGE := 2200.0 # Friends this close count toward its strength.

var front: Node3D
var kind: String
var rules: Dictionary
var title: String
var is_enemy: bool
var naval: bool
var units: Array[Node3D] = []
var state := State.HOLD
var sector: RefCounted # Where it is, or is going.
var attacking := false
var fixed := false
var daring := false # Part of a push, see commander.gd.
var contacts: Array[RefCounted] = [] # Hostile groups in sight, nearest first.
var center := Vector3.ZERO
var drift := Vector3.ZERO # How its center moves, and when that was measured.
var measured := 0.0
var strength := 0.0
var full_strength := 0.0
var threat := 0.0 # Strength of its contacts.
var backing := 0.0 # Its own strength with that of its friends nearby.
var pinned := 0.0 # Seconds for which an attack has been stuck.
var heading := 0.0 # Yaw toward the enemy, or along the way.
var reach := 0.0 # From its center to the farthest unit.

var _way: Curve2D
var _length := 0.0
var _along := 0.0
var _spot := Vector2.ZERO # The middle of its line.
var _calm := 0.0
var _held := 0.0
var _bound_in := 0.0


func _init(owner: Node3D, group_kind: String, hostile: bool, name := "") -> void:
	front = owner
	kind = group_kind
	rules = KINDS[kind]
	is_enemy = hostile
	naval = rules.get("naval", false)
	fixed = kind == "garrison"
	title = name


func add(unit: Node3D) -> void:
	unit.group = self
	units.append(unit)
	full_strength += unit.spec.worth
	_measure()


func lose(unit: Node3D) -> void:
	units.erase(unit)
	_measure()


func is_lost() -> bool:
	return units.is_empty()


## Squads only sit in their trucks while nobody shoots.
func rides() -> bool:
	return state == State.MARCH


## Whether any of its units is dug in, for the HUD.
func is_dug_in() -> bool:
	return units.any(func(unit): return unit.dug > 0.5)


## The middle of it now, for markers. "center" is half a second old at times.
func current_center() -> Vector3:
	return center + drift * (front.battle.now - measured)


func place_2d() -> Vector2:
	return Vector2(center.x, center.z)


# --- Orders from the commander ---

func go_to(new_sector: RefCounted, attack: bool) -> void:
	if fixed or (sector == new_sector and attacking == attack and state != State.HOLD):
		return
	sector = new_sector
	attacking = attack
	pinned = 0.0
	if state != State.FIGHT:
		_set_out()


## Start where the units stand.
func settle(at: Vector2, yaw: float) -> void:
	_spot = at
	heading = yaw
	state = State.HOLD
	_line_up()


func _set_out() -> void:
	var target: Vector2 = sector.stand_point(self)
	var from := place_2d()
	if from.distance_to(target) < 200.0:
		_hold(target)
		return
	_way = front.map.find_way(from, target, naval)
	if _way == null:
		_hold(from)
		return
	_length = _way.get_baked_length()
	_along = 0.0
	state = State.MARCH
	for unit in units:
		unit.digging = false


func _hold(at: Vector2) -> void:
	state = State.HOLD
	_spot = at
	_held = 0.0
	if sector:
		heading = front.yaw_to_enemy(sector, is_enemy)
	_line_up()


# --- Steps ---

func step(delta: float) -> void:
	if units.is_empty():
		return
	_measure()
	_look_around()
	if fixed:
		return
	match state:
		State.MARCH:
			_march(delta)
		State.FIGHT:
			_fight(delta)
		State.HOLD:
			_stand_guard(delta)


func _measure() -> void:
	center = Vector3.ZERO
	drift = Vector3.ZERO
	measured = front.battle.now
	strength = 0.0
	reach = 0.0
	for unit in units:
		center += unit.current_position() / units.size()
		drift += unit.velocity / units.size()
		strength += unit.value()
	for unit in units:
		reach = maxf(reach, center.distance_to(unit.global_position))


func _look_around() -> void:
	contacts.clear()
	threat = 0.0
	backing = strength
	var engage := _engage_range()
	var sight: float = rules.get("sight", engage * HOLD_ON)
	var gaps := {}
	for other: RefCounted in front.groups:
		if other == self or other.is_lost():
			continue
		var gap: float = center.distance_to(other.center)
		if other.is_enemy == is_enemy:
			if gap < HELP_RANGE and other.naval == naval:
				backing += other.strength
		elif gap < sight + other.reach:
			contacts.append(other)
			gaps[other] = gap
			if other.naval == naval and gap < engage * 1.4 + other.reach:
				threat += other.strength * (1.35 if other.fixed or other.is_dug_in() else 1.0)
	contacts.sort_custom(func(a, b): return gaps[a] < gaps[b])


func _engage_range() -> float:
	return SEA_SIGHT if naval else SIGHT


## The nearest hostile group that this one has to deal with, or null. Ships and vehicles shoot at
## each other in passing, but do not stop for it.
func _opponent() -> RefCounted:
	var engage := _engage_range() * (HOLD_ON if state == State.FIGHT else 1.0)
	for foe in contacts:
		if foe.naval == naval and center.distance_to(foe.center) < engage + foe.reach:
			return foe
	return null


func _march(delta: float) -> void:
	var foe := _opponent()
	if foe and not rules.get("stays_back", false):
		state = State.FIGHT
		_calm = 0.0
		_bound_in = FIRST_BOUND
		_face(foe)
		_spot = place_2d()
		_line_up()
		return
	var pace := SHIP_PACE if naval else MARCH_PACE
	# Wait for stragglers.
	var lag := 0.0
	var gap: float = rules.get("gap", COLUMN_GAP)
	for i in units.size():
		var place := _file_place(i, _along - i * gap, gap)
		lag = maxf(lag, place.distance_to(Vector2(units[i].global_position.x, units[i].global_position.z)))
	if lag < 260.0 or _along == 0.0:
		_along = minf(_along + pace * delta, _length)
	for i in units.size():
		var unit := units[i]
		var at := _along - i * gap
		unit.goal = _file_place(i, maxf(at, 0.0) + pace * 1.5, gap)
		var behind: float = Vector2(unit.global_position.x, unit.global_position.z).distance_to(_file_place(i, at, gap))
		unit.pace = pace * clampf(0.75 + behind / 90.0, 0.8, 1.6)
		unit.digging = false
	var ahead := _way.sample_baked(minf(_along + 60.0, _length)) - _way.sample_baked(_along)
	if ahead.length() > 1.0:
		heading = atan2(-ahead.x, -ahead.y)
	if _along >= _length:
		_hold(_way.sample_baked(_length))


## Where a unit belongs on the march: left or right of the way in turns, or on it where that is blocked.
func _file_place(index: int, at: float, gap: float) -> Vector2:
	at = clampf(at, 0.0, _length)
	var place := _way.sample_baked(at)
	var along := _way.sample_baked(minf(at + 20.0, _length)) - _way.sample_baked(maxf(at - 20.0, 0.0))
	var out := gap * FILE_OFFSET * (1.0 + LOOSE * sin(index * 2.4)) * (1.0 if index % 2 else -1.0)
	var beside := place + along.normalized().orthogonal() * out
	return beside if front.map.is_open(beside, naval) else place


func _fight(delta: float) -> void:
	var foe := _opponent()
	if foe == null:
		_calm += delta
		if _calm > CALM:
			pinned = 0.0
			if sector:
				_set_out()
			else:
				_hold(place_2d())
		return
	_calm = 0.0
	_bound_in -= delta
	var gap: float = center.distance_to(foe.center)
	var scale := SEA_SCALE if naval else 1.0
	if attacking and backing >= threat * (DARING if daring else BOLD):
		pinned = maxf(pinned - delta, 0.0)
		if _bound_in <= 0.0 and gap > CLOSEST * scale:
			_bound_in = BOUND_TIME
			_face(foe)
			var toward: Vector2 = (foe.place_2d() - _spot).normalized()
			_spot = front.map.open_spot(_spot + toward * minf(BOUND * scale, gap - CLOSEST * scale + 30.0), naval)
			_line_up()
			for unit in units:
				unit.digging = false
	else:
		pinned += delta
		if pinned > PINNED_DIG:
			_dig_in()


func _stand_guard(delta: float) -> void:
	_held += delta
	if not contacts.is_empty() and not rules.get("stays_back", false):
		pinned = pinned + delta if threat * BOLD > backing else 0.0
	else:
		pinned = 0.0
	if _held > DIG_AFTER:
		_dig_in()


func _dig_in() -> void:
	for unit in units:
		unit.digging = true


func _face(foe: RefCounted) -> void:
	var offset: Vector2 = foe.place_2d() - place_2d()
	heading = atan2(-offset.x, -offset.y)


## Side by side across the way to the enemy, with the supporting units behind. Armor attacks in a wedge.
func _line_up() -> void:
	var right := Vector2(cos(heading), -sin(heading))
	var back := Vector2(sin(heading), cos(heading))
	var gap: float = rules.get("gap", LINE_GAP)
	var first := []
	var second := []
	for unit in units:
		(second if unit.kind in SUPPORTS else first).append(unit)
	var wedge: bool = rules.get("wedge", false) and attacking and state == State.FIGHT
	for rank in 2:
		var row: Array = [first, second][rank]
		for i in row.size():
			var unit: Node3D = row[i]
			var beside := i - (row.size() - 1) * 0.5
			var behind := absf(beside) * gap * WEDGE if wedge and rank == 0 else 26.0 * (i % 2)
			var offset := right * beside * gap * (1.0 + rank * 0.4) + back * (rank * SECOND_RANK + behind)
			var at := _spot + offset
			for share: float in [0.6, 0.3, 0.0]:
				if front.map.is_open(at, naval):
					break
				at = _spot + offset * share
			unit.goal = at
			unit.pace = SHIP_PACE if naval else ATTACK_PACE if state == State.FIGHT else MARCH_PACE
			unit.facing = heading
