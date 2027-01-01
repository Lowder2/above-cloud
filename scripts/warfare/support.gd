extends RefCounted
## Calls for support from the allied army. Each is about a place, and is done when the danger there
## is gone. The player picks which one the marker shows.

signal called(call: Call)
signal closed(call: Call, done: bool, helped: bool)

const MOST := 4
const LOOK_TIME := 1.0
const PINNED := 7.0 # Seconds a group is stuck before it calls.
const LASTS := 170.0
const QUIET := 45.0 # Seconds before the same group or sector calls again.
const RELIEVED := 0.5 # Share of the hostile strength that has to go.
const HELP_RANGE := 9000.0 # The player counts as helping within this.
const BOMBER_RANGE := 16000.0
const URGENCY := {"defend": 3.0, "intercept": 2.5, "air": 2.0, "bunker": 1.5}
const TITLES := {"defend": "DEFEND", "intercept": "BOMBERS", "air": "AIR SUPPORT", "bunker": "BUNKER"}
const REWARDS := {"defend": 1000, "intercept": 800, "air": 700, "bunker": 800}


class Call:
	var kind: String
	var title: String # For the marker.
	var caller: String
	var sector: RefCounted
	var group: RefCounted
	var target: Node3D # May be gone.
	var bombers: Array = []
	var at := Vector3.ZERO
	var since := 0.0
	var danger := 0.0 # Hostile strength when it was made.
	var helped := false


var front: Node3D
var world: Node3D
var calls: Array[Call] = []
var selected: Call

var _look_in := 0.0
var _last := {} # When each caller was last heard.


func _init(owner: Node3D) -> void:
	front = owner
	world = owner.world


func step(delta: float) -> void:
	_look_in -= delta
	if _look_in > 0.0 or not front.running:
		return
	_look_in = LOOK_TIME
	for call in calls.duplicate():
		_follow_up(call)
	if calls.size() < MOST:
		_listen()
	if selected == null and not calls.is_empty():
		selected = _most_urgent()


func next() -> void:
	if calls.is_empty():
		return
	selected = calls[(calls.find(selected) + 1) % calls.size()]


func clear() -> void:
	calls.clear()
	selected = null
	_last.clear()


func _most_urgent() -> Call:
	var here: Vector3 = world.jet.global_position
	var best := calls[0]
	var most := -INF
	for call in calls:
		var score: float = URGENCY[call.kind] - here.distance_to(call.at) / 15000.0
		if score > most:
			most = score
			best = call
	return best


# --- New calls ---

func _listen() -> void:
	for sector: RefCounted in front.sectors_of(false):
		if sector.contested:
			var danger := _danger(sector.position, sector.naval)
			if danger > sector.garrison.strength + _friends(sector.position, sector.naval):
				_call("defend", sector.title, sector, null, sector.position, danger)
	for group: RefCounted in front.groups:
		if group.is_enemy or group.fixed or group.pinned < PINNED or group.contacts.is_empty():
			continue
		var bunker := _bunker_near(group)
		if bunker and group.attacking:
			var call := _call("bunker", group.title, group.sector, group, bunker.global_position, 0.0)
			if call:
				call.target = bunker
		else:
			_call("air", group.title, group.sector, group, group.contacts[0].center, _danger(group.center, group.naval))
	var bombers: Array = world.wings[true].flying("bomber").filter(func(jet):
		return front.sectors_of(false).any(func(sector): return sector.position.distance_to(jet.global_position) < BOMBER_RANGE))
	if not bombers.is_empty():
		var call := _call("intercept", "OVERWATCH", null, null, bombers[0].global_position, 0.0)
		if call:
			call.bombers = bombers


func _call(kind: String, caller: String, sector: RefCounted, group: RefCounted, at: Vector3, danger: float) -> Call:
	var now: float = front.battle.now
	if calls.size() >= MOST or now - _last.get(caller, -INF) < QUIET or calls.any(func(other): return other.caller == caller \
			or (other.kind != "intercept" and kind != "intercept" and other.at.distance_to(at) < 1200.0)):
		return null
	_last[caller] = now
	var call := Call.new()
	call.kind = kind
	call.title = TITLES[kind]
	call.caller = caller
	call.sector = sector
	call.group = group
	call.at = at
	call.since = now
	call.danger = danger
	calls.append(call)
	called.emit(call)
	return call


func _danger(at: Vector3, naval: bool) -> float:
	return _strength(at, naval, true)


func _friends(at: Vector3, naval: bool) -> float:
	var sum := 0.0
	for group: RefCounted in front.groups:
		if not group.is_enemy and not group.fixed and group.naval == naval and group.center.distance_to(at) < 2400.0:
			sum += group.strength
	return sum


func _strength(at: Vector3, naval: bool, hostile: bool) -> float:
	var sum := 0.0
	for group: RefCounted in front.groups:
		if group.is_enemy == hostile and group.naval == naval and group.center.distance_to(at) < 2400.0:
			sum += group.strength
	return sum


func _bunker_near(group: RefCounted) -> Node3D:
	for foe: RefCounted in group.contacts:
		for unit: Node3D in foe.units:
			if unit.kind == "bunker" and unit.alive:
				return unit
	return null


# --- Open calls ---

func _follow_up(call: Call) -> void:
	var now: float = front.battle.now
	var here: Vector3 = world.jet.global_position
	if not world.jet.dead and here.distance_to(call.at) < HELP_RANGE:
		call.helped = true
	if now - call.since > LASTS:
		_close(call, false)
		return
	match call.kind:
		"bunker":
			if not is_instance_valid(call.target) or not call.target.alive or not call.target.is_enemy:
				_close(call, true)
			elif call.group.is_lost():
				_close(call, false)
		"intercept":
			call.bombers = call.bombers.filter(func(jet): return is_instance_valid(jet) and not jet.dead)
			if call.bombers.is_empty():
				_close(call, true)
			else:
				call.at = call.bombers[0].current_position()
		"defend":
			if call.sector.is_enemy:
				_close(call, false)
			elif not call.sector.contested or _danger(call.at, call.sector.naval) < call.danger * RELIEVED:
				_close(call, true)
		"air":
			if call.group.is_lost():
				_close(call, false)
			elif _danger(call.group.center, call.group.naval) < call.danger * RELIEVED:
				_close(call, true)
			elif not call.group.contacts.is_empty():
				call.at = call.group.contacts[0].center


func _close(call: Call, done: bool) -> void:
	calls.erase(call)
	_last[call.caller] = front.battle.now
	if selected == call:
		selected = null if calls.is_empty() else _most_urgent()
	closed.emit(call, done, call.helped)
	call.sector = null
	call.group = null
