extends "res://scripts/ai/enemy_pilot.gd"
## The pilot of a ground attack aircraft such as the A-10C. Ground and naval units always come
## first: while there is one in reach, this pilot fights nothing else and runs from fighters that
## come close. Without one it dogfights like everybody else, as well as the aircraft allows.
##
## On its way over a target it also drops its bombs, as soon as they would land there. They are the
## only special weapon that an AI jet uses.
##
## Orders work as for other pilots. During an attack on a surface unit it also runs from fighters.

const GROUND_REACH := 8000.0 # Hostile surface units this close are attacked.
const KEEP_REACH := 1.15 # Share of that at which a chosen one is given up again.
const LOOK_TIME := 0.6
const CROWD := 0.6 # Each other attacker on a unit makes it look this much farther away.
const SAFE_SHARE := 1.5 # Of the range at which a fighter is noticed, where it is shaken off.
const CHASE_ANGLE := 0.45 # A fighter with its nose this close to the aircraft is after it.
const BREAK_RANGE := 950.0 # Closer than this, running straight would only make an easy target.
const JINK_TIME := 2.1
const BOMB_RANGE := 1600.0 # Of the target along the ground, to start watching where bombs would land.
const BOMB_MARGIN := 24.0 # How close to the target that has to be.

## What the skills do differently while there are ground targets.
##
## notice      How close a fighter comes before the pilot runs from it, in metres.
## flee, calm  Seconds to run, and how long the pilot attacks again before running once more.
##             A Novice mostly runs, and an Ace hardly lets go of a target.
## jink        How hard it weaves with a fighter on its tail, in radians.
## low         Whether it hides close to the ground while running.
## hunts       Looks for guns and launchers first, which makes the rest safe.
## gun_range, burst and gun_pause replace those of a dogfight. This gun is made for it.
## bomb_gap    Seconds between two bomb runs at least.
## bomb_error  How far the bombs stray to either side, in metres.
const ATTACK_PROFILES := {
	Difficulty.NOVICE: {
		"notice": 1500.0, "flee": 11.0, "calm": 6.0, "jink": 0.5, "low": false, "hunts": false,
		"gun_range": 900.0, "burst": 0.45, "gun_pause": 2.2, "bomb_gap": 26.0, "bomb_error": 34.0,
	},
	Difficulty.PILOT: {
		"notice": 2000.0, "flee": 7.0, "calm": 11.0, "jink": 0.95, "low": true, "hunts": false,
		"gun_range": 1300.0, "burst": 0.8, "gun_pause": 0.9, "bomb_gap": 18.0, "bomb_error": 20.0,
	},
	Difficulty.VETERAN: {
		"notice": 2150.0, "flee": 5.8, "calm": 13.5, "jink": 1.1, "low": true, "hunts": true,
		"gun_range": 1450.0, "burst": 1.0, "gun_pause": 0.7, "bomb_gap": 15.0, "bomb_error": 15.0,
	},
	Difficulty.ACE: {
		"notice": 2300.0, "flee": 4.5, "calm": 16.0, "jink": 1.25, "low": true, "hunts": true,
		"gun_range": 1600.0, "burst": 1.2, "gun_pause": 0.5, "bomb_gap": 12.0, "bomb_error": 11.0,
	},
	Difficulty.DEVIL: {
		"notice": 2415.0, "flee": 4.3, "calm": 16.8, "jink": 1.3, "low": true, "hunts": true,
		"gun_range": 1680.0, "burst": 1.26, "gun_pause": 0.475, "bomb_gap": 11.4, "bomb_error": 10.0,
	},
}

var ground: Node3D # The surface unit it chose. May be gone.
var chaser: Node3D # The fighter it runs from. May be gone.

var _rules: Dictionary
var _air_skill: Dictionary
var _ground_skill: Dictionary
var _look_in := 0.0
var _flee_left := 0.0
var _calm_left := 0.0
var _jink_in := 0.0
var _jink_side := 1.0
var _bombs_in := 0.0


func _init(level: Difficulty, aircraft: String, terrain: Node3D) -> void:
	super(level, aircraft, terrain)
	_rules = ATTACK_PROFILES[level]
	_air_skill = _skill
	_ground_skill = _rules.merged(_skill)


func update(jet: CharacterBody3D, delta: float) -> void:
	_look_in -= delta
	_flee_left -= delta
	_calm_left -= delta
	_jink_in -= delta
	_bombs_in -= delta
	if _look_in <= 0.0:
		_look_in = LOOK_TIME
		if order == Order.FREE:
			_choose_ground(jet)
		else:
			ground = null
		_watch_fighters(jet)
	var striking := _strikes_surface()
	_skill = _ground_skill if striking else _air_skill
	if striking and act != Act.NONE:
		act = Act.NONE
		_act_left = 0.0
	super(jet, delta)
	if striking and jet.special and _bombs_in <= 0.0 and not hold_fire and not jet.battle.cease_fire and _over_target(jet):
		fire_special = true
		_bombs_in = _rules.bomb_gap
		jet.special.scatter = _rules.bomb_error


## Whether the middle one of the bombs, dropped from here, would land on the target.
func _over_target(jet: CharacterBody3D) -> bool:
	var prey := _surface_prey()
	if prey == null or not jet.special.can_fire() or _flat_distance(jet, prey) > BOMB_RANGE:
		return false
	var at: Vector3 = jet.special.impact_point()
	var along := _flat(jet.velocity)
	var rules: Dictionary = jet.special.rules
	at += along * jet.speed * rules.interval * (rules.salvo - 1) * 0.5
	var fall := at.distance_to(jet.global_position) / maxf(jet.speed, 1.0)
	return Vector2(at.x - prey.global_position.x - prey.velocity.x * fall, at.z - prey.global_position.z - prey.velocity.z * fall).length() < BOMB_MARGIN


func own_target(jet: CharacterBody3D) -> Node3D:
	if _surface_prey() == null:
		_choose_ground(jet) # Look for the next one at once, before any jet.
	return _surface_prey()


func may_fight(jet: CharacterBody3D, contact: Node3D) -> bool:
	if order != Order.FREE:
		return super(jet, contact)
	var prey := _surface_prey()
	return contact == prey if prey else contact.is_aircraft


func _surface_prey() -> Node3D:
	if order != Order.FREE:
		return super()
	return ground if is_instance_valid(ground) and ground.alive else null


func _choose_ground(jet: CharacterBody3D) -> void:
	var limit := minf(GROUND_REACH, jet.targeting.persist_range * 0.95)
	if is_instance_valid(ground) and ground.alive and _flat_distance(jet, ground) < minf(limit * KEEP_REACH, jet.targeting.persist_range):
		return
	ground = null
	var taken := {}
	for friend in jet.battle.jets:
		if friend != jet and friend.is_enemy == jet.is_enemy and "ground" in friend.pilot and is_instance_valid(friend.pilot.ground):
			taken[friend.pilot.ground] = taken.get(friend.pilot.ground, 0) + 1
	var least := INF
	for unit in jet.get_tree().get_nodes_in_group(&"surface"):
		if not unit.alive or unit.is_enemy == jet.is_enemy or unit.invulnerable > 0.0:
			continue
		var distance := _flat_distance(jet, unit)
		if distance > limit:
			continue
		var cost: float = distance * (1.0 + CROWD * taken.get(unit, 0))
		if _rules.hunts and unit.defense:
			cost *= 0.45
		if cost < least:
			least = cost
			ground = unit


func _flat_distance(jet: CharacterBody3D, unit: Node3D) -> float:
	var offset: Vector3 = unit.global_position - jet.global_position
	return Vector2(offset.x, offset.z).length()


# --- Running from fighters ---

func _watch_fighters(jet: CharacterBody3D) -> void:
	if _flee_left > 0.0:
		# Back to work as soon as it is shaken off.
		if not is_instance_valid(chaser) or chaser.dead or jet.global_position.distance_to(chaser.current_position()) > _rules.notice * SAFE_SHARE:
			_end_flight()
		return
	if chaser:
		_end_flight()
	if _calm_left > 0.0 or not _strikes_surface():
		return
	chaser = _find_chaser(jet)
	if chaser:
		_flee_left = _rules.flee
		_jink_in = 0.0


func _end_flight() -> void:
	chaser = null
	_flee_left = 0.0
	_calm_left = _rules.calm
	_strike_away = false


## The nearest hostile jet that is after this one.
func _find_chaser(jet: CharacterBody3D) -> Node3D:
	var nearest: Node3D
	var least: float = _rules.notice
	for node in jet.get_tree().get_nodes_in_group(jet.target_group):
		if not node.is_aircraft or node.dead or node.run:
			continue
		var offset: Vector3 = jet.global_position - node.current_position()
		if offset.length() >= least:
			continue
		if is_same(node.targeting.tracked, jet) or (-node.global_basis.z).angle_to(offset) < CHASE_ANGLE:
			nearest = node
			least = offset.length()
	return nearest


func _flees() -> bool:
	return _flee_left > 0.0 and is_instance_valid(chaser) and _strikes_surface()


func _flee_course(jet: CharacterBody3D, _profile: Dictionary) -> Vector3:
	var offset: Vector3 = jet.global_position - chaser.current_position()
	var away := _flat(offset)
	if not away:
		away = _flat(-jet.global_basis.z)
	if _jink_in <= 0.0:
		_jink_in = JINK_TIME * randf_range(0.7, 1.3)
		_jink_side = -_jink_side
	var hard := 1.0 if offset.length() < BREAK_RANGE else 0.35
	var course := away.rotated(Vector3.UP, _jink_side * _rules.jink * hard)
	var height: float = _skill.low_height * 1.6 if _rules.low else ORDER_CLEARANCE
	course.y = clampf(_slope_over(jet, course, height, 0.9), -0.35 if _rules.low else 0.0, 0.7)
	return course.normalized()
