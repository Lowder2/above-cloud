extends RefCounted
## A pilot only observes the sensor and aircraft, then moves the stick and triggers.
## All distances in metres, times in seconds, control inputs in [-1, 1].
##
## A mission can give orders with follow_route(), attack(), escort(), hold_formation() and
## patrol(). squadron.gd uses the last two to keep a squadron together.
## Avoiding the ground, dodging missiles and staying on the map always come first.
##
## attack_pilot.gd and bomber_pilot.gd build on this one for aircraft with other tactics. The
## aircraft catalog decides which of them a jet gets.

## An order ended by itself: the route was flown, or its subject was lost. The pilot is
## FREE again by then, so the listener can give the next order.
signal order_finished(ended: Order)

enum Skill { OFF, NOVICE, PILOT, VETERAN, ACE, DEVIL } # From worst to best.
enum Mode { SEARCH, PURSUE, EXTEND, RECOVER, EVADE, SHOW, ORDER, FLEE, STUNT }
enum Order { FREE, FOLLOW_ROUTE, ATTACK, ESCORT, FORMATION, PATROL }
## Preset moves flown for spectacle. They hold fire and never replace a dodge or a pullout.
## OVERSHOOT and SLOW are not among the random ones, see _tempted_to_overshoot().
enum Act { NONE, CLIMB, DIVE, ROLL, LOW, SPRINT, BRAKE, CRUISE, OVERSHOOT, SLOW }

## "evade" is the chance to break off and dodge, rolled once for each inbound missile.
## "brake" is the chance to slow almost to a stall instead, rolled when the pilot does not dodge.
## "break_off" is how many seconds an enemy turns away after its last attack.
## "acts" holds the odds of each preset move and "act_gap" the seconds between them.
## "rolls" is the most full rolls in a row. "low_height" is that of a low pass.
## "aim" is how far the cannon leads a target that crosses the nose.
## "stunts" are the seconds between two maneuvers of stunts.gd, for pilots who know them.
## "missile_min" is how close they still fire missiles, AI_MIN_RANGE in missile.gd without it.
const PROFILES := {
	Skill.NOVICE: {
		"threat": 1.0, "ally_priority": 0.80, "evade": 0.0,
		"reaction": 0.85, "lead": 0.0, "authority": 0.52, "closure": 35.0,
		"break_angle": 42.0, "break_time": 5.5, "commit": 5.0, "break_off": Vector2(6.0, 9.0),
		"missile_delay": 4.5, "salvo_gap": 12.0,
		"gun_range": 420.0, "burst": 0.12, "gun_pause": 6.5, "aim": 0.0,
		"brake": 0.6, "brake_hold": 2.0, "act_gap": Vector2(8.0, 14.0),
		"rolls": 1, "low_height": 140.0,
		"acts": {Act.CRUISE: 4.0, Act.ROLL: 3.0, Act.SPRINT: 2.0, Act.CLIMB: 1.5, Act.DIVE: 1.0, Act.LOW: 1.0},
	},
	Skill.PILOT: {
		"threat": 2.0, "ally_priority": 0.50, "evade": 0.5,
		"reaction": 0.32, "lead": 0.38, "authority": 0.85, "closure": 85.0,
		"break_angle": 83.0, "break_time": 2.8, "commit": 7.0, "break_off": Vector2(5.0, 7.5),
		"missile_delay": 1.85, "salvo_gap": 6.5,
		"gun_range": 790.0, "burst": 0.32, "gun_pause": 1.25, "aim": 0.34,
		"brake": 0.25, "brake_hold": 1.0, "act_gap": Vector2(14.0, 24.0),
		"rolls": 2, "low_height": 95.0,
		"acts": {Act.CRUISE: 1.5, Act.ROLL: 2.0, Act.SPRINT: 2.0, Act.CLIMB: 2.5, Act.DIVE: 2.0, Act.LOW: 2.0},
	},
	# Halfway between a Pilot and an Ace.
	Skill.VETERAN: {
		"threat": 2.5, "ally_priority": 0.35, "evade": 0.65,
		"reaction": 0.24, "lead": 0.60, "authority": 0.93, "closure": 110.0,
		"break_angle": 97.0, "break_time": 2.1, "commit": 7.5, "break_off": Vector2(4.5, 6.8),
		"missile_delay": 1.35, "salvo_gap": 5.6,
		"gun_range": 830.0, "burst": 0.35, "gun_pause": 1.05, "aim": 0.36,
		"brake": 0.28, "brake_hold": 0.8, "act_gap": Vector2(16.0, 27.0),
		"rolls": 2, "low_height": 78.0,
		"acts": {Act.CRUISE: 1.0, Act.ROLL: 2.0, Act.SPRINT: 1.75, Act.CLIMB: 2.75, Act.DIVE: 2.5, Act.LOW: 2.5},
	},
	Skill.ACE: {
		"threat": 3.0, "ally_priority": 0.20, "evade": 0.8,
		"reaction": 0.16, "lead": 0.80, "authority": 1.0, "closure": 135.0,
		"break_angle": 110.0, "break_time": 1.4, "commit": 8.0, "break_off": Vector2(4.0, 6.0),
		"missile_delay": 0.85, "salvo_gap": 4.8,
		"gun_range": 875.0, "burst": 0.38, "gun_pause": 0.90, "aim": 0.38,
		"brake": 0.3, "brake_hold": 0.6, "act_gap": Vector2(18.0, 30.0),
		"rolls": 2, "low_height": 60.0,
		"acts": {Act.CRUISE: 0.5, Act.ROLL: 2.0, Act.SPRINT: 1.5, Act.CLIMB: 3.0, Act.DIVE: 3.0, Act.LOW: 3.0},
	},
	# An Ace with every number 5% better. What sets a Devil apart are its stunts, and missiles
	# from any distance. They only fly aircraft that can do a Wingbreak, see best_for().
	Skill.DEVIL: {
		"threat": 3.15, "ally_priority": 0.19, "evade": 0.84,
		"reaction": 0.152, "lead": 0.84, "authority": 1.0, "closure": 142.0,
		"break_angle": 115.0, "break_time": 1.33, "commit": 8.4, "break_off": Vector2(3.8, 5.7),
		"missile_delay": 0.81, "salvo_gap": 4.56, "missile_min": 0.0,
		"gun_range": 919.0, "burst": 0.40, "gun_pause": 0.855, "aim": 0.40,
		"brake": 0.0, "brake_hold": 0.6, "act_gap": Vector2(18.0, 30.0),
		"rolls": 3, "low_height": 57.0,
		"acts": {Act.ROLL: 2.0, Act.SPRINT: 1.0, Act.CLIMB: 3.0, Act.DIVE: 3.0, Act.LOW: 3.0},
		"stunts": Vector2(3.5, 7.0),
	},
}

const ACT_LEAD := Vector2(0.8, 1.4) # Straight flight before a climb, dive or roll.
const CLIMB_TIME := Vector2(3.0, 5.0)
const DIVE_TIME := Vector2(3.0, 5.0)
const DIVE_ROOM := 700.0 # Needed above the highest summit around.
const CLIMB_AHEAD := 3000.0 # Metres ahead that a pilot on the way somewhere looks for high ground.
const SPRINT_TIME := Vector2(5.0, 8.0)
const CRUISE_TIME := Vector2(1.0, 1.5)
const LOW_TIME := Vector2(1.0, 2.0) # Near the ground. The way down comes on top...
const LOW_REACHED := 1.5 # ...and ends this close to it, in shares of "low_height".
const BRAKE_LIMIT := 7.0 # Seconds to slow down before giving up.
const STALL_MARGIN := 17.0 # The nose starts to drop below this.
const OBSTACLE_WARNING := 5.0 # Seconds. Objects rise more steeply than hills.

## Enemies break off after a random number of attacks. A cannon burst or a missile is one.
const ATTACKS := Vector2i(1, 3)
const BREAK_TURN := Vector2(1.6, 2.5) # Radians away from the target.
const BREAK_ACTS: Array[Act] = [Act.CLIMB, Act.DIVE, Act.SPRINT] # Moves that leave a chase.
const BREAK_ACT_CHANCE := 0.5

## A pilot close behind a slow jet sometimes comes in too fast and shoots past, close beside.
const OVERSHOOT_SPEEDS := Vector2(60.0, 200.0) # Of the other jet in m/s, up to 720 km/h.
const OVERSHOOT_RANGE := Vector2(250.0, 750.0)
const OVERSHOOT_ANGLE := 0.5 # Radians. Both fly about the same way, one behind the other.
const OVERSHOOT_CHANCE := 0.35
const OVERSHOOT_LURED_CHANCE := 0.7 # When the one ahead slows down for it.
const OVERSHOOT_BREAK_CHANCE := 0.5 # In place of another way to break off.
const OVERSHOOT_GAP := 6.0 # Seconds between two rolls for it.
const OVERSHOOT_MISS := Vector2(30.0, 7.0) # Metres to the side and above, from middle to middle.
const OVERSHOOT_CLEAR := Vector2(14.0, 25.0) # Nobody passes before they are this far to the side.
const OVERSHOOT_CLOSURE := 90.0 # How much faster it is, in m/s.
const OVERSHOOT_DEVIL_CLOSURE := 40.0 # Less at the end, so that a cobra is enough to drop back again.
const OVERSHOOT_AHEAD := 45.0
const OVERSHOOT_LEAD := 0.7 # Seconds.
const OVERSHOOT_LIMIT := 12.0 # Seconds.
## And an AI jet with somebody that close behind sometimes slows down, to let it happen.
const SLOW_CHANCE := 0.5
const SLOW_GAP := 6.0 # Seconds between two rolls for it.
const SLOW_SPEED := Vector2(150.0, 185.0)
const SLOW_TIME := Vector2(6.0, 10.0)
const COBRA_PATIENCE := 1.0 # Seconds a Devil gives a chaser to fly past after a cobra, or else it runs.

## Pilots roll until the target is above them and pull, which turns faster than pushing.
## Only a target this few radians off the nose is followed by pushing the nose down.
const PUSH_ANGLE := 0.3
const PULL_UNTIL := 0.12
const ASTERN := Vector2(2.4, 2.9) # Too far behind to be worth a roll first. Just pull.
## Outside orders and preset moves, wings are leveled in full below the first turn rate, in
## radians per second, and not at all above the second. A turn needs its bank.
const STRAIGHT := Vector2(0.04, 0.15)

## Harmless bursts past the player while an enemy chases them, for show.
const PAST_RANGE := Vector2(150.0, 1300.0)
const PAST_ANGLE := 0.3
const PAST_BURST := Vector2(0.25, 0.55)
const PAST_GAP := Vector2(1.2, 3.0)

const MISSILE := preload("res://scripts/weapons/missile.gd")
const STUNTS := preload("res://scripts/ai/stunts.gd")
const AIRCRAFT := preload("res://scripts/player/aircraft_catalog.gd")
const CHASE_RANGE := 2500.0 # Pilots fly flat out to a target farther away than this, where missiles start to lock.
const CLOSE_IN := 5000.0 # And to a place to circle beyond this.
const FLAT_OUT := 100.0 # Added to the top speed, so that the throttle stays open even in a dive.
const ALIGNED := 7.0 # Pilots fire the cannon when it points this close to the middle of the target.
const LAUNCH_MARGIN := 30.0 # Both jets fly on a little before the missile leaves.

const EDGE_MARGIN := 450.0 # Pilots turn back this far inside the map.
const CEILING_MARGIN := 300.0
const ORDER_CLEARANCE := 260.0 # Kept above the ground ahead, so a pullout is rarely needed.
const ORDER_SLOPE := 0.6 # Steepest climb or descent toward a point.
const ORDER_THROTTLE := 25.0 # Speed error, in m/s, that calls for full power.
const BURNER_MIN := 0.87 # The afterburner goes out at less power than this.
const BURNER_SLACK := 10.0 # Speeds it can only reach in turns are held this closely, in m/s.
const ROUTE_RADIUS := 300.0
const TURN_ROOM := 1.3 # Share of the tightest turn needed to reach a point beside the jet.
const STATION_RANGE := 1200.0 # Farther out, the pilot cuts ahead to catch up.
const STATION_LEAD := 2.5 # Seconds ahead of the station to aim for.
const ESCORT_REACH := 2500.0 # Hostiles this close to the protected unit are engaged.
const ESCORT_LEASH := 3500.0 # Beyond this, the escort breaks off and returns.
const ESCORT_OFFSET := Vector3(90.0, 20.0, 90.0)
## Attack runs on surface units: fly in high, dive from the range where missiles lock,
## pass over the target and open enough distance for the next run.
const STRIKE_HEIGHT := 700.0
const STRIKE_DIVE := 2400.0
const STRIKE_TURN := 2700.0
const STRIKE_BREAK := 500.0
const STRIKE_ANGLE := 1.0 # Radians off the nose at which a run is given up.
const STRIKE_AIM := 0.3 # Share of the usual wait before a missile. A dive passes the minimum range within seconds.

var stick := Vector3.ZERO
var power := 0.0
var fire_gun := false
var fire_past := false
var fire_missile := false
var fire_special := false # Only bombs, see attack_pilot.gd.
var drop_flares := false
var limiter_off := false # Of the AoA limiter.
var mode := Mode.SEARCH
var act := Act.NONE
## Change it with the functions below.
var order := Order.FREE
## Whom the order is about: the target, the protected unit or the leader. May be gone.
var subject: Node3D
## Fly as usual, but never shoot. It stays set when the order changes.
var hold_fire := false
## Whether an enemy has to break off after a few attacks. Turn it off when a mission decides that.
var breaks_off := true
var stunts: STUNTS # Of a Devil only.
var skill: Skill
var aircraft_id: String
var ally_priority: float:
	get: return _skill.ally_priority

var _terrain: Node3D
var _skill: Dictionary
var _sample_in := 0.0
var _age := INF
var _contact := Vector3.ZERO
var _motion := Vector3.ZERO
var _extend_heading := Vector3.ZERO
var _extend_left := 0.0
var _commit_left := 0.0
var _noticed := {} # Instance IDs of inbound missiles already rolled for.
var _threats: Array = [] # Missiles being dodged, oldest first.
var _orbit_radius := randf_range(1500.0, 2500.0)
var _orbit_height := randf_range(-150.0, 450.0)
var _orbit_side: float = [-1.0, 1.0].pick_random()
var _lock_time := 0.0
var _salvo_left := 0.0
var _burst_left := 0.0
var _pause_left := 0.0
var _attacks_left := randi_range(ATTACKS.x, ATTACKS.y)
var _past_left := 0.0
var _past_in := 0.0
var _pulling := false
var _rolling_over := false # Upside down on purpose, to pull toward something below.
var _act_in := 0.0 # Until the next preset move.
var _act_lead := 0.0
var _act_left := 0.0
var _act_heading := Vector3.ZERO
var _act_side := 1.0
var _last_act := Act.NONE
var _overshoot_in := 0.0 # Until the next roll for it.
var _passing: CharacterBody3D # Whom it overshoots.
var _slow_in := 0.0
var _slow_to := 0.0
var _route: Array[Vector3] = []
var _route_radius := ROUTE_RADIUS
var _route_speed := 0.0
var _route_loops := false
var _leg := 0
var _offset := Vector3.ZERO
var _pace := 0.0
var _burning := false
var _lead_heading := Vector3.FORWARD
var _strike_away := false # Leaving the target after a run.
var _stunt_in := 0.0 # Until the next maneuver without the AoA limiter.
var _diving := false # From the start of a dive until level again, even if the order or preset move ends.

static var _show_rng := RandomNumberGenerator.new() # Keeps the show out of the gameplay rolls.


## The best pilot who flies an aircraft. A Devil takes none that cannot do a Wingbreak.
static func best_for(aircraft: String) -> Skill:
	return Skill.DEVIL if AIRCRAFT.can_wingbreak(aircraft) else Skill.ACE


## Asked for a Devil in an aircraft that none would fly, an Ace comes instead.
func _init(level: Skill, aircraft: String, terrain: Node3D) -> void:
	skill = mini(level, best_for(aircraft)) as Skill
	_skill = PROFILES[skill]
	aircraft_id = aircraft
	_terrain = terrain
	_act_in = _between(_skill.act_gap)
	if _skill.has("stunts"):
		stunts = STUNTS.new()


# --- Orders ---

## Fight as in the other modes.
func go_free() -> void:
	_take_order(Order.FREE)
	_act_in = _between(_skill.act_gap)


## Fly over each point without fighting. Passing within the radius counts at any height,
## since the jet climbs over high ground on the way. Without a speed, it cruises.
func follow_route(points: Array, radius := ROUTE_RADIUS, speed := 0.0, loops := false) -> void:
	if points.is_empty():
		push_error("A route needs at least one point.")
		return
	_take_order(Order.FOLLOW_ROUTE)
	_route.clear()
	for point: Vector3 in points:
		_route.append(_reachable(point))
	_route_radius = radius
	_route_speed = speed
	_route_loops = loops
	_leg = 0


## Fight only this target until it is lost. It may be a jet or a surface unit.
func attack(target: Node3D) -> void:
	_take_order(Order.ATTACK, target)


## Fly beside a jet, or circle above a surface unit. Fight hostile jets that come near it,
## then return to it.
func escort(unit: Node3D, offset := ESCORT_OFFSET) -> void:
	_take_order(Order.ESCORT, unit)
	_offset = offset


## Hold a position relative to a jet without fighting. X is right, Y up and Z behind.
func hold_formation(leader: CharacterBody3D, offset: Vector3) -> void:
	_take_order(Order.FORMATION, leader)
	_offset = offset


## Fly to a unit from any distance without fighting. Without a pace, in m/s, it goes flat out.
## It circles a friend at cruising speed, and goes straight for a hostile. The order outlasts a
## crash of the player, who comes back.
func patrol(around: Node3D, pace := 0.0) -> void:
	if order != Order.PATROL or not is_same(subject, around):
		_take_order(Order.PATROL, around)
	_pace = pace


## Whether the order involves any fighting. If not, there is no need to look for targets.
func looks_for_targets() -> bool:
	return order in [Order.FREE, Order.ATTACK, Order.ESCORT]


## Whom a pilot without orders wants to fight, or null to pick a jet at random.
func own_target(_jet: CharacterBody3D) -> Node3D:
	return null


## Whether the order lets this pilot fight a contact.
func may_fight(jet: CharacterBody3D, contact: Node3D) -> bool:
	match order:
		Order.FREE:
			return true
		Order.ATTACK:
			return contact == subject
		Order.ESCORT:
			if not is_instance_valid(subject):
				return false
			# A shorter reach for new contacts keeps the pilot from switching back and forth.
			var limit := ESCORT_LEASH if contact == jet.targeting.tracked else ESCORT_REACH
			var center: Vector3 = subject.global_position
			return contact.global_position.distance_to(center) < limit and jet.global_position.distance_to(center) < limit
	return false


func _take_order(new_order: Order, about: Node3D = null) -> void:
	order = new_order
	subject = about
	_extend_left = 0.0
	_commit_left = 0.0
	_strike_away = false
	if not _shows_off():
		act = Act.NONE
		_act_left = 0.0


## False once the subject is gone, until the order ends on the next step.
func _has_orders() -> bool:
	return order == Order.FOLLOW_ROUTE or is_instance_valid(subject)


## Only pilots who fight other jets on their own terms fly preset moves.
func _shows_off() -> bool:
	return order in [Order.FREE, Order.ATTACK] and not _strikes_surface()


## The ground or naval unit under attack, or null.
func _surface_prey() -> Node3D:
	return subject if order == Order.ATTACK and is_instance_valid(subject) and not subject.is_aircraft else null


func _strikes_surface() -> bool:
	return _surface_prey() != null


## Whether to run from a fighter, and the way to do so.
func _flees() -> bool:
	return false


func _flee_course(jet: CharacterBody3D, _profile: Dictionary) -> Vector3:
	return -jet.global_basis.z


## Pilots never reach points beyond the edge of the map or inside a hill.
func _reachable(point: Vector3) -> Vector3:
	var flat := Vector2(point.x, point.z)
	var stage: Resource = _terrain.stage
	var top: float = stage.ceiling - CEILING_MARGIN
	if stage.edge_distance(flat) < EDGE_MARGIN or point.y > top:
		push_error("Route point %s is out of reach. Keep X and Z within %d m and stay below %d m." % [point, stage.half_width - EDGE_MARGIN, top])
		flat = stage.within(flat, EDGE_MARGIN)
	var ground: float = maxf(_terrain.safe_height(flat.x, flat.y), 0.0)
	return Vector3(flat.x, clampf(point.y, ground + ORDER_CLEARANCE, top), flat.y)


func _update_order(jet: CharacterBody3D) -> void:
	if order == Order.FREE:
		return
	if order == Order.FOLLOW_ROUTE:
		var offset := _route[_leg] - jet.global_position
		if Vector2(offset.x, offset.z).length() > _route_radius:
			return
		_leg += 1
		if _leg < _route.size():
			return
		if _route_loops:
			_leg = 0
			return
	elif is_instance_valid(subject) and (not subject.dead or (order == Order.PATROL and subject == jet.battle.player)):
		return
	var ended := order
	go_free()
	order_finished.emit(ended)


## The velocity that carries out the order when there is nobody to fight.
func _order_course(jet: CharacterBody3D, profile: Dictionary) -> Vector3:
	match order:
		Order.FOLLOW_ROUTE:
			var pace: float = _route_speed if _route_speed > 0.0 else profile.corner_speed + 60.0
			return _toward(jet, _route[_leg] - jet.global_position, profile) * pace
		Order.ATTACK:
			if subject == jet.battle.player and not jet.battle.can_hunt_player(jet):
				return _loiter_direction(jet, subject.global_position) * (profile.corner_speed + 60.0)
			return _toward(jet, subject.current_position() - jet.global_position, profile) * (profile.speed_ab + FLAT_OUT)
		Order.ESCORT:
			if not subject.is_aircraft:
				return _loiter_direction(jet, subject.current_position()) * (profile.corner_speed + 60.0)
		Order.PATROL:
			var center: Vector3 = subject.current_position()
			var pace: float = _pace if _pace > 0.0 else profile.speed_ab + FLAT_OUT
			if subject.is_enemy != jet.is_enemy:
				return _toward(jet, center - jet.global_position, profile) * pace
			if jet.global_position.distance_to(center) < CLOSE_IN:
				pace = profile.corner_speed + 60.0
			return _loiter_direction(jet, center) * pace
	return _station_course(jet, profile)


## One pass after another over a surface unit. Its position is known without seeing it.
func _strike_course(jet: CharacterBody3D, profile: Dictionary) -> Vector3:
	var offset: Vector3 = _surface_prey().aim_point() - jet.global_position
	var distance := Vector2(offset.x, offset.z).length()
	var heading := -jet.global_basis.z
	if _strike_away:
		_strike_away = distance < STRIKE_TURN
	elif distance < STRIKE_BREAK or (distance < STRIKE_DIVE and heading.angle_to(offset) > STRIKE_ANGLE):
		_strike_away = true
		_extend_heading = _flat(heading)
	mode = Mode.ORDER
	if _strike_away:
		return _toward(jet, _extend_heading * STRIKE_DIVE + Vector3.UP * (offset.y + STRIKE_HEIGHT), profile) * profile.speed_max
	if distance > STRIKE_DIVE:
		return _toward(jet, offset + Vector3.UP * STRIKE_HEIGHT, profile) * profile.speed_max
	mode = Mode.PURSUE
	_diving = true
	return offset.normalized() * (profile.corner_speed + 60.0)


## Head for a point, climbing early enough to clear the ground on the way.
func _toward(jet: CharacterBody3D, offset: Vector3, profile: Dictionary) -> Vector3:
	var flat := Vector3(offset.x, 0.0, offset.z)
	var course := flat.normalized()
	var ahead := _flat(-jet.global_basis.z)
	var side := flat.slide(ahead).normalized() if ahead else Vector3.ZERO
	var turn: float = jet.speed / (profile.pitch_rate * profile.turn_curve_min) * TURN_ROOM
	if side and flat.distance_to(side * turn) < turn:
		course = ahead # Turning now would circle the point forever. Open some distance first.
	var slope := clampf(offset.y / maxf(flat.length(), 1.0), -ORDER_SLOPE, ORDER_SLOPE)
	return (course + Vector3.UP * maxf(slope, _slope_over(jet, course, ORDER_CLEARANCE, 1.4))).normalized()


func _station_course(jet: CharacterBody3D, profile: Dictionary) -> Vector3:
	var motion: Vector3 = subject.velocity
	# Keep the last heading while the leader climbs or dives steeply.
	if Vector2(motion.x, motion.z).length() > motion.length() * 0.5:
		_lead_heading = _flat(motion)
	var station: Vector3 = subject.current_position() + Basis.looking_at(_lead_heading) * _offset
	var offset := station - jet.global_position
	var distance := offset.length()
	if distance > STATION_RANGE:
		return _toward(jet, offset + motion * minf(distance / maxf(jet.speed, 150.0), 8.0), profile) * maxf(profile.speed_max, motion.length() + 120.0)
	var aim := offset + motion * STATION_LEAD
	var course := _flat(aim)
	if course:
		var reach := Vector2(aim.x, aim.z).length()
		aim.y = maxf(aim.y, reach * _slope_over(jet, course, ORDER_CLEARANCE, 1.4))
	var behind := offset.dot(motion.normalized())
	return aim.normalized() * maxf(motion.length() + clampf(behind * 0.35, -70.0, 120.0), 1.0)


# --- Flying ---

func on_target_changed(_target: Node3D) -> void:
	# Discard the old sighting and firing solution, keeping weapon cooldowns.
	_age = INF
	_sample_in = 0.0
	_lock_time = 0.0
	_burst_left = 0.0
	_extend_left = 0.0
	_commit_left = 0.0
	_attacks_left = randi_range(ATTACKS.x, ATTACKS.y)


func update(jet: CharacterBody3D, delta: float) -> void:
	fire_gun = false
	fire_past = false
	fire_missile = false
	fire_special = false
	drop_flares = false
	limiter_off = false
	_stunt_in -= delta
	_past_left -= delta
	_past_in -= delta
	_commit_left -= delta
	_extend_left -= delta
	_salvo_left -= delta
	_burst_left -= delta
	_pause_left -= delta
	_sample_in -= delta
	_age += delta
	_act_in -= delta
	_overshoot_in -= delta
	_slow_in -= delta
	_update_order(jet)
	# The inbound warning works even without an offensive target.
	var sampling := _sample_in <= 0.0
	if sampling:
		_sample_in = _skill.reaction
		# Novices never react to a missile.
		drop_flares = skill != Skill.NOVICE and jet.missile_inbound()
		_notice_missiles(jet)
	if not _threats.is_empty():
		_threats = _threats.filter(func(missile): return is_instance_valid(missile) and missile.target == jet)

	# The flight controller ticks before its sensor can discard a freed contact.
	var target: Variant = jet.targeting.tracked
	# A cutscene's autopilot leaves the player's target alone.
	if jet.pilot != self or not is_instance_valid(target) or target.dead or target.invulnerable > 0.0:
		_age = INF
		_extend_left = 0.0
	elif sampling:
		if jet.targeting.has_line_of_sight(target):
			_contact = target.global_position
			_motion = target.velocity
			_age = 0.0
		elif _age > 2.5 and order != Order.ATTACK and not _strikes_surface():
			jet.targeting.track(null)

	var profile: Dictionary = jet.aircraft_spec.flight_profile
	var cruise: float = profile.corner_speed + 60.0
	var heading := -jet.global_basis.z
	var home: Vector3 = jet.stage.return_point - jet.global_position
	var direction := home.normalized()
	var desired_speed := cruise
	_diving = (_diving or act != Act.NONE) and (_strikes_surface() or heading.y < -0.05)
	var stunting := stunts != null and stunts.move != STUNTS.Move.NONE
	# The nose points anywhere during a stunt, so only the height and the flight path count.
	var recovering := not stunts.has_room(jet, _floor_below(jet), STUNTS.LEAST_ROOM) if stunting else _needs_pullout(jet, profile)
	var returning: bool = jet.stage.edge_distance(Vector2(jet.position.x, jet.position.z)) < EDGE_MARGIN or jet.position.y > jet.stage.ceiling - CEILING_MARGIN
	if stunts:
		if recovering or returning or not _threats.is_empty():
			stunts.stop()
			stunting = false
		elif not stunting and sampling:
			stunting = _begin_stunt(jet)
	if _attacks_left <= 0 and _burst_left <= 0.0 and not recovering and not stunting and _threats.is_empty():
		_break_off(jet)
	if sampling and not recovering and not returning and not stunting and _threats.is_empty() and _tempted_to_overshoot(jet):
		_begin_act(jet, Act.OVERSHOOT)
	if recovering:
		mode = Mode.RECOVER
		_extend_left = 0.0
		_act_left = 0.0 # The move ends once the jet is clear of the ground.
		direction = (_flat(heading) + Vector3.UP * 0.85).normalized()
	elif not _threats.is_empty():
		mode = Mode.EVADE
		act = Act.NONE
		_extend_left = 0.0
		direction = _break_direction(jet, _threats[0].direction)
		desired_speed = profile.speed_max
	elif stunting:
		mode = Mode.STUNT
	elif not returning and _shows_off() and _performing(jet, delta):
		mode = Mode.SHOW
		_extend_left = 0.0
		direction = _act_direction(jet)
		desired_speed = _act_speed(jet, profile)
	elif not returning and _flees():
		mode = Mode.FLEE
		_extend_left = 0.0
		direction = _flee_course(jet, profile)
		desired_speed = profile.speed_ab + FLAT_OUT
	elif not returning and _strikes_surface():
		_extend_left = 0.0
		var course := _strike_course(jet, profile)
		direction = course.normalized()
		desired_speed = course.length()
	elif not returning and _age > 2.5 and _has_orders():
		mode = Mode.ORDER
		_extend_left = 0.0
		var course := _order_course(jet, profile)
		direction = course.normalized()
		desired_speed = course.length()
	elif returning or _age > 2.5:
		mode = Mode.SEARCH
		act = Act.NONE
		_extend_left = 0.0
		# On a wide map allies stay with the player too. Elsewhere they wait over the middle.
		if (jet.is_enemy or jet.stage.wide) and target == null and not returning:
			direction = _loiter_direction(jet, jet.battle.player.global_position)
			if jet.global_position.distance_to(jet.battle.player.global_position) > CLOSE_IN:
				desired_speed = profile.speed_ab + FLAT_OUT
	elif _extend_left > 0.0:
		mode = Mode.EXTEND
		direction = _extend_heading
		desired_speed = profile.speed_max
	else:
		# Estimate from the last visible sample. A novice follows stale positions.
		var offset := _contact - jet.global_position
		if skill != Skill.NOVICE:
			offset += _motion * _age
		var distance := offset.length()
		var angle := rad_to_deg(heading.angle_to(offset))
		var overshoot := distance < maxf(100.0, jet.speed * 0.55)
		var struggling: bool = angle > _skill.break_angle and distance < 1250.0
		var timid := skill == Skill.NOVICE and distance < 340.0
		if _commit_left <= 0.0 and (overshoot or struggling or timid):
			mode = Mode.EXTEND
			_extend_left = _skill.break_time
			_commit_left = _extend_left + _skill.commit
			# Keep the exit course fixed, opening space before turning back in.
			_extend_heading = Vector3(heading.x, 0.23, heading.z).normalized()
			direction = _extend_heading
			desired_speed = profile.speed_max
		else:
			mode = Mode.PURSUE
			# Cut across a turn, then transition to direct aim for the hitscan gun.
			var intercept := minf(distance / maxf(jet.speed, 150.0), 2.6)
			var lead: float = _skill.lead * intercept * smoothstep(3.0, 42.0, angle)
			direction = (offset + _motion * lead).normalized()
			# Match the bearing rate at gun range. Without this, proportional
			# steering settles behind a crossing target throughout a turn.
			if skill != Skill.NOVICE and distance < _skill.gun_range and angle < 20.0:
				var lateral := (_motion - jet.velocity).slide(offset.normalized())
				var aim: Vector3 = (offset + lateral * _skill.aim).normalized()
				direction = aim.lerp(direction, smoothstep(6.0, 20.0, angle)).normalized()
			var closure: float = clampf((distance - 420.0) * 0.3, -70.0, _skill.closure)
			desired_speed = lerpf(_motion.length() + closure, profile.corner_speed, smoothstep(20.0, 85.0, angle))
			if distance > CHASE_RANGE:
				desired_speed = profile.speed_ab + FLAT_OUT

	if mode == Mode.STUNT:
		var flown := stunts.move
		stunts.fly(jet, self, _contact + _motion * minf(_age, 1.0) - jet.global_position, delta)
		if stunts.move == STUNTS.Move.NONE:
			_stunt_in = _between(_skill.stunts)
			if flown == STUNTS.Move.COBRA and _still_in_front(jet):
				_begin_act(jet, Act.SPRINT)
	else:
		_steer(jet, direction, desired_speed, profile)
	if mode == Mode.SHOW:
		_act_controls(jet, direction, profile)
	elif mode == Mode.ORDER:
		_level_wings(jet, direction, profile)
		# Ease the throttle to hold a speed, which full power and idle would only bracket.
		if absf(desired_speed - jet.speed) < ORDER_THROTTLE and not jet.stalling and jet.speed > profile.stall_speed + 55.0:
			power = _steady_power(jet, desired_speed, profile)
	elif mode in [Mode.PURSUE, Mode.EXTEND, Mode.SEARCH, Mode.FLEE]:
		var rates: Vector3 = jet.turn_rates()
		_level_wings(jet, direction, profile, 1.0 - smoothstep(STRAIGHT.x, STRAIGHT.y, Vector2(rates.x, rates.y).length()))
	var aiming := mode == Mode.PURSUE or (mode == Mode.STUNT and stunts.aims)
	if aiming and _age <= _skill.reaction and not hold_fire and not jet.battle.cease_fire:
		_engage(jet, delta)
	else:
		_lock_time = 0.0
		_burst_left = 0.0


## The power that settles at a speed. Above the top speed without afterburner, that takes the
## afterburner, which only burns at BURNER_MIN or more.
func _steady_power(jet: CharacterBody3D, wanted: float, profile: Dictionary) -> float:
	var error: float = (wanted - jet.speed) / ORDER_THROTTLE
	if wanted <= profile.speed_max or profile.speed_ab <= profile.speed_max:
		_burning = false
		return error
	var level: float = (wanted - profile.speed_max) / (profile.speed_ab - profile.speed_max)
	_burning = level >= BURNER_MIN or jet.speed < wanted + (BURNER_SLACK if _burning else -BURNER_SLACK)
	# Half power keeps the engine at full dry thrust, ready to light up again.
	return clampf(level + error, BURNER_MIN, 1.0) if _burning else 0.5


## A Devil throws its jet around whenever that helps against the one it fights.
func _begin_stunt(jet: CharacterBody3D) -> bool:
	if _stunt_in > 0.0 or _age > 1.0 or act != Act.NONE or not _shows_off() or not stunts.has_room(jet, _floor_below(jet)):
		return false
	var choice := stunts.choose(jet, _contact + _motion * _age - jet.global_position, _motion, jet.targeting.tracked)
	if choice == STUNTS.Move.NONE:
		return false
	stunts.begin(choice)
	return true


## A cobra is over. Whether the opponent is still behind and will not fly past in a moment.
func _still_in_front(jet: CharacterBody3D) -> bool:
	if _age > 1.0:
		return false
	var offset := _contact + _motion * _age - jet.global_position
	return (offset + (_motion - jet.velocity) * COBRA_PATIENCE).dot(jet.velocity) < 0.0


func _notice_missiles(jet: CharacterBody3D) -> void:
	var inbound := {}
	for missile in jet.inbound:
		var id: int = missile.get_instance_id()
		inbound[id] = true
		if _noticed.has(id):
			continue
		if randf() < _skill.evade:
			_threats.append(missile)
		elif _shows_off() and act != Act.BRAKE and randf() < _skill.brake:
			_begin_act(jet, Act.BRAKE)
	_noticed = inbound


## Leave the chase after the last attack, by turning away or with a preset move.
func _break_off(jet: CharacterBody3D) -> void:
	_attacks_left = randi_range(ATTACKS.x, ATTACKS.y)
	if _can_overshoot(jet) and randf() < OVERSHOOT_BREAK_CHANCE:
		_begin_act(jet, Act.OVERSHOOT)
		return
	var bearing := _flat(_contact - jet.global_position)
	if not bearing:
		bearing = _flat(-jet.global_basis.z)
	var away := bearing.rotated(Vector3.UP, _between(BREAK_TURN) * [-1.0, 1.0].pick_random())
	if _shows_off() and randf() < BREAK_ACT_CHANCE:
		var choice := _pick_act(jet, BREAK_ACTS)
		if choice != Act.NONE:
			_begin_act(jet, choice)
			_act_lead = 0.0
			_act_heading = away
			return
	_extend_left = _between(_skill.break_off)
	_commit_left = _extend_left + _skill.commit
	_extend_heading = (away + Vector3.UP * randf_range(0.0, 0.35)).normalized()


## The jet this one chases from close behind, or null. It may also be the player.
func _close_ahead(jet: CharacterBody3D) -> CharacterBody3D:
	var prey: Variant = jet.targeting.tracked
	if _age > 1.0 or not is_instance_valid(prey) or not prey.is_aircraft or not breaks_off or not _shows_off() or jet.battle.cease_fire:
		return null
	# One that flies under orders has to keep going, and a bomber is always slow.
	if prey.dead or (prey.pilot and not prey.pilot._shows_off()):
		return null
	var offset: Vector3 = prey.current_position() - jet.global_position
	if offset.length() < OVERSHOOT_RANGE.x or offset.length() > OVERSHOOT_RANGE.y:
		return null
	if prey.velocity.angle_to(offset) > OVERSHOOT_ANGLE or (-jet.global_basis.z).angle_to(offset) > OVERSHOOT_ANGLE:
		return null
	return prey


func _is_slow(prey: CharacterBody3D) -> bool:
	var pace := prey.velocity.length()
	return pace > OVERSHOOT_SPEEDS.x and pace < OVERSHOOT_SPEEDS.y


func _can_overshoot(jet: CharacterBody3D) -> bool:
	var prey := _close_ahead(jet)
	return prey != null and _is_slow(prey)


## Rolls for it now and then while the jet sits close behind a slow one. An AI pilot ahead that
## is too fast for it learns of its chaser here, and may slow down.
func _tempted_to_overshoot(jet: CharacterBody3D) -> bool:
	if _overshoot_in > 0.0 or _extend_left > 0.0 or act != Act.NONE:
		return false
	var prey := _close_ahead(jet)
	if prey == null:
		return false
	if not _is_slow(prey):
		if prey.pilot and prey.velocity.length() >= OVERSHOOT_SPEEDS.y:
			prey.pilot._consider_slowing(prey)
		return false
	_overshoot_in = OVERSHOOT_GAP
	return randf() < (OVERSHOOT_LURED_CHANCE if prey.pilot and prey.pilot.act == Act.SLOW else OVERSHOOT_CHANCE)


## With a chaser close behind, ease off now and then, so that it may fly past.
func _consider_slowing(jet: CharacterBody3D) -> void:
	if _slow_in > 0.0 or not breaks_off or act != Act.NONE or not mode in [Mode.PURSUE, Mode.EXTEND, Mode.SEARCH] or _flees() or _has_shot(jet):
		return
	_slow_in = SLOW_GAP
	if randf() < SLOW_CHANCE:
		_extend_left = 0.0
		_begin_act(jet, Act.SLOW)


## A chaser has just flown past. Now it is the one to chase.
func _take_chance(jet: CharacterBody3D, passer: CharacterBody3D) -> void:
	if act == Act.SLOW:
		_act_left = 0.0
	if order == Order.FREE and mode not in [Mode.EVADE, Mode.RECOVER] and may_fight(jet, passer):
		jet.targeting.track(passer)


## Along a line beside the path of the other jet. It uses the true position, to miss for sure.
func _overshoot_course(jet: CharacterBody3D) -> Vector3:
	var path := _passing.velocity.normalized()
	var beside := path.cross(Vector3.UP).normalized() * _act_side * OVERSHOOT_MISS.x + Vector3.UP * OVERSHOOT_MISS.y
	# Move straight outward from where it is, rather than cross right behind the other.
	var out: Vector3 = (jet.global_position - _passing.current_position()).slide(path)
	out.y = clampf(out.y, -OVERSHOOT_MISS.y, OVERSHOOT_MISS.y)
	if out.length() > OVERSHOOT_MISS.y:
		beside = out.normalized() * OVERSHOOT_MISS.length()
	var error: Vector3 = (_passing.current_position() + beside - jet.global_position).slide(path)
	# Fly where the other turns to, or a curve would carry the jet far outside.
	var along: Vector3 = (_passing.path_ahead(OVERSHOOT_LEAD) - _passing.path_ahead(OVERSHOOT_LEAD * 0.5)).normalized()
	return (along * maxf(jet.speed, 100.0) * 1.2 + error).normalized()


## Nobody passes before there is room beside the other jet.
func _overshoot_speed(jet: CharacterBody3D) -> float:
	var offset: Vector3 = jet.global_position - _passing.current_position()
	var path := _passing.velocity.normalized()
	var clear := smoothstep(OVERSHOOT_CLEAR.x, OVERSHOOT_CLEAR.y, offset.slide(path).length())
	var gap: float = -offset.dot(path)
	var wanted: float = _passing.speed + OVERSHOOT_CLOSURE * maxf(clear, smoothstep(200.0, 400.0, gap))
	if stunts:
		var slow: float = maxf(_passing.speed + OVERSHOOT_DEVIL_CLOSURE, stunts.flip_speed(jet) + 25.0) # Turns cost some.
		wanted = minf(wanted, lerpf(slow, wanted, smoothstep(80.0, 260.0, gap)))
	return wanted


## Once past, or when the other turns out of the way, most run on full afterburner. A Devil rears
## up into a cobra instead, and is behind the other again when it ends.
func _finish_overshoot(jet: CharacterBody3D) -> void:
	var ahead := 0.0
	if is_instance_valid(_passing) and not _passing.dead:
		var offset: Vector3 = jet.global_position - _passing.current_position()
		ahead = offset.dot(_passing.velocity.normalized())
		var missed: bool = ahead < 0.0 and (-jet.global_basis.z).angle_to(-offset) > 1.0 and offset.length() > 80.0
		if ahead < OVERSHOOT_AHEAD and not missed and _act_left > 0.0:
			if _passing.pilot and _passing.pilot.act == Act.SLOW:
				_passing.pilot._act_left = maxf(_passing.pilot._act_left, 0.5) # Let it happen.
			return
	_attacks_left = randi_range(ATTACKS.x, ATTACKS.y)
	var overtaken := _passing if ahead > 0.0 else null
	_passing = null
	if overtaken and overtaken.pilot:
		overtaken.pilot._take_chance(overtaken, jet)
	if stunts and overtaken and stunts.can_flip(jet):
		act = Act.NONE
		_act_in = _between(_skill.act_gap)
		stunts.begin(STUNTS.Move.COBRA)
		return
	_begin_act(jet, Act.SPRINT)
	_act_heading = _flat(-jet.global_basis.z)


## Whether a preset move is under way. Starts the next one when its time comes.
func _performing(jet: CharacterBody3D, delta: float) -> bool:
	if act == Act.NONE:
		if _act_in > 0.0 or _extend_left > 0.0 or _has_shot(jet):
			return false
		var choice := _pick_act(jet)
		if choice == Act.NONE:
			return false
		_begin_act(jet, choice)
	elif act == Act.OVERSHOOT:
		_act_left -= delta
		_finish_overshoot(jet)
		return act != Act.NONE
	elif _act_lead > 0.0:
		_act_lead -= delta
	elif act == Act.DIVE and jet.global_basis.z.y < 0.35:
		pass # Timed from when the nose is down, since the jet rolls onto its back first.
	elif act != Act.LOW or jet.global_position.y < _floor_below(jet) + _skill.low_height * LOW_REACHED:
		# A low pass is timed from the bottom of its descent.
		_act_left -= delta
	if act == Act.BRAKE and jet.speed < _slow_speed(jet) + 10.0:
		_act_left = minf(_act_left, _skill.brake_hold)
	# Level off before handing back, since a Novice in a dive may never pull out.
	if _act_left > 0.0 or jet.global_basis.z.y > 0.12:
		return true
	act = Act.NONE
	_act_in = _between(_skill.act_gap)
	return false


func _begin_act(jet: CharacterBody3D, choice: Act) -> void:
	act = choice
	_act_heading = _flat(-jet.global_basis.z)
	_act_lead = _between(ACT_LEAD) if choice in [Act.CLIMB, Act.DIVE, Act.ROLL] else 0.0
	_act_side = [-1.0, 1.0].pick_random()
	match choice:
		Act.CLIMB:
			_act_left = _between(CLIMB_TIME)
		Act.DIVE:
			_act_left = _between(DIVE_TIME)
		Act.ROLL:
			# Allow a moment for the roll to build up.
			_act_left = randi_range(1, _skill.rolls) * TAU / jet.aircraft_spec.flight_profile.roll_rate + 0.3
		Act.LOW:
			_act_left = _between(LOW_TIME)
		Act.SPRINT:
			_act_left = _between(SPRINT_TIME)
			# Leave the fight behind, or blow straight through it when it lies ahead.
			var away := _flat(jet.global_position - _contact)
			if away.dot(_act_heading) > 0.0:
				_act_heading = away
		Act.BRAKE:
			_act_left = BRAKE_LIMIT
		Act.CRUISE:
			_act_left = _between(CRUISE_TIME)
		Act.OVERSHOOT:
			_act_left = OVERSHOOT_LIMIT
			# Pass on the side where the jet already is.
			_passing = jet.targeting.tracked
			var beside: float = (jet.global_position - _passing.current_position()).dot(_passing.velocity.cross(Vector3.UP))
			_act_side = -1.0 if beside < 0.0 else 1.0
		Act.SLOW:
			_act_left = _between(SLOW_TIME)
			_slow_to = maxf(_between(SLOW_SPEED), jet.aircraft_spec.flight_profile.stall_speed + 55.0)
	if choice not in [Act.BRAKE, Act.OVERSHOOT, Act.SLOW]:
		_last_act = choice


func _pick_act(jet: CharacterBody3D, among: Array[Act] = []) -> Act:
	if absf(jet.global_basis.z.y) > 0.5 or jet.stalling:
		return Act.NONE
	var height := jet.global_position.y
	var odds: Dictionary = _skill.acts.duplicate()
	odds.erase(_last_act)
	if among:
		for choice: Act in _skill.acts:
			if not among.has(choice):
				odds.erase(choice)
	if height > jet.stage.ceiling - 1400.0:
		odds.erase(Act.CLIMB)
	if height < _summit(jet) + DIVE_ROOM:
		odds.erase(Act.DIVE)
	if _age > 2.5:
		odds.erase(Act.SPRINT) # No dogfight to leave.
	var roll := randf() * float(odds.values().reduce(func(sum, weight): return sum + weight, 0.0))
	for choice: Act in odds:
		roll -= odds[choice]
		if roll <= 0.0:
			return choice
	return Act.NONE


## Nobody throws away a missile shot or a target in the gun sight for show.
func _has_shot(jet: CharacterBody3D) -> bool:
	if _age > 2.5:
		return false
	if _salvo_left <= 0.0 and jet.targeting.lock_strength > 0.0 and _may_launch(jet):
		return true
	var offset := _contact - jet.global_position
	return offset.length() < _skill.gun_range and (-jet.global_basis.z).angle_to(offset) < 0.35


func _act_direction(jet: CharacterBody3D) -> Vector3:
	if _act_lead > 0.0 or _act_left <= 0.0:
		return _act_heading
	match act:
		Act.OVERSHOOT:
			return _overshoot_course(jet)
		Act.CLIMB:
			return (_act_heading * 0.3 + Vector3.UP).normalized()
		Act.DIVE:
			return (_act_heading * 0.5 + Vector3.DOWN).normalized()
		Act.LOW:
			return (_act_heading + Vector3.UP * _low_slope(jet)).normalized()
		Act.BRAKE:
			# Raise the nose to shed speed, then settle.
			var excess := smoothstep(0.0, 90.0, jet.speed - _slow_speed(jet))
			return (_act_heading + Vector3.UP * lerpf(0.08, 0.4, excess)).normalized()
	return _act_heading


func _act_speed(jet: CharacterBody3D, profile: Dictionary) -> float:
	match act:
		Act.CLIMB, Act.SPRINT:
			return profile.speed_ab
		Act.DIVE:
			return profile.speed_max
		Act.LOW, Act.ROLL:
			return profile.corner_speed + 90.0
		Act.OVERSHOOT:
			return _overshoot_speed(jet)
		Act.SLOW:
			return _slow_to
	return jet.speed


func _act_controls(jet: CharacterBody3D, direction: Vector3, profile: Dictionary) -> void:
	if act == Act.BRAKE:
		power = clampf((_slow_speed(jet) - jet.speed) / 8.0, -1.0, 1.0)
	if act == Act.ROLL and _act_lead <= 0.0 and _act_left > 0.0:
		# A little back pressure opens the roll into a corkscrew.
		stick = Vector3(0.3, 0.0, _act_side)
	else:
		_level_wings(jet, direction, profile)


## Bring the wings level once the nose is on course, so that nobody flies straight on upside down.
func _level_wings(jet: CharacterBody3D, direction: Vector3, profile: Dictionary, share := 1.0) -> void:
	if absf(direction.y) < 0.92 and not _rolling_over:
		var tilt := atan2(jet.global_basis.x.y, jet.global_basis.y.y)
		var settled := 1.0 - smoothstep(0.07, 0.45, (-jet.global_basis.z).angle_to(direction))
		stick.z = clampf(stick.z - tilt * 2.0 / profile.roll_rate * settled * share, -1.0, 1.0)


func _slow_speed(jet: CharacterBody3D) -> float:
	return jet.aircraft_spec.flight_profile.stall_speed + STALL_MARGIN


func _low_slope(jet: CharacterBody3D) -> float:
	return maxf(_slope_over(jet, _act_heading, _skill.low_height, 0.35), -0.8)


## The gentlest path that clears everything ahead by a height, looking 7 intervals ahead.
func _slope_over(jet: CharacterBody3D, course: Vector3, height: float, interval: float) -> float:
	var pos := jet.global_position
	var slope := -INF
	for i in range(1, 8):
		var reach := maxf(jet.speed, 100.0) * interval * i
		var point := pos + course * reach
		var ground: float = maxf(_terrain.safe_height(point.x, point.z), 0.0)
		slope = maxf(slope, (ground + height - pos.y) / reach)
	return minf(slope, 1.0)


## The highest ground a jet has to mind. On wide maps the summit of all may be far away.
func _summit(jet: CharacterBody3D) -> float:
	return _terrain.summit_near(jet.global_position.x, jet.global_position.z) if jet.stage.wide else _terrain.summit


func _floor_below(jet: CharacterBody3D) -> float:
	return maxf(_terrain.clearance_height(jet.global_position.x, jet.global_position.z), 0.0)


func _flat(heading: Vector3) -> Vector3:
	return Vector3(heading.x, 0.0, heading.z).normalized()


func _between(limits: Vector2) -> float:
	return randf_range(limits.x, limits.y)


## Turn across the missile's path, where it has to steer hardest to follow.
func _break_direction(jet: CharacterBody3D, incoming: Vector3) -> Vector3:
	var across := (-jet.global_basis.z).slide(incoming)
	if across.length() < 0.4:
		# Break in the current pitch plane to spend as little time rolling as possible.
		across = jet.global_basis.y.slide(incoming)
		if across.y < 0.0 and jet.global_position.y < _summit(jet) + DIVE_ROOM:
			across = -across
	return across.normalized()


## Circle around a unit being guarded, or around the player while waiting for a place among
## the hunters or an ally to fight.
func _loiter_direction(jet: CharacterBody3D, center: Vector3) -> Vector3:
	var outward := Vector3(jet.global_position.x - center.x, 0.0, jet.global_position.z - center.z)
	var error := outward.length() / _orbit_radius - 1.0
	outward = outward.normalized()
	# From afar, fly straight in instead of spiralling.
	var around := _orbit_side * minf(2.0 / maxf(error, 0.001), 1.0) if error > 0.0 else _orbit_side
	var direction := (outward.cross(Vector3.UP) * around - outward * clampf(error * 2.0, -2.0, 2.0)).normalized()
	var ahead := jet.global_position + direction * CLIMB_AHEAD
	var high := maxf(_summit(jet), _terrain.summit_near(ahead.x, ahead.z))
	var height := clampf(center.y + _orbit_height, high + 150.0, jet.stage.ceiling - 450.0)
	direction.y = clampf((height - jet.global_position.y) / 800.0, -0.35, 0.35)
	return direction.normalized()


func _needs_pullout(jet: CharacterBody3D, profile: Dictionary) -> bool:
	var pos := jet.global_position
	var forward := -jet.global_basis.z
	var obstacle: float = _terrain.obstacle_ahead(pos, forward * jet.speed * OBSTACLE_WARNING)
	if act == Act.LOW and _act_left > 0.0 and obstacle < pos.y:
		return false # The low pass follows the terrain by itself.
	# A Novice only forgets the ground while chasing someone in a fight of their own.
	var chasing := order == Order.FREE and act == Act.NONE and not _diving and _age <= 2.5 and not _strikes_surface()
	if skill == Skill.NOVICE and chasing:
		return pos.y < 24.0 and forward.y < 0.0

	# Allow time to roll and arrest the descent. The slower-turning MiG must
	# start earlier, especially at high speed. Check the sea and upcoming ridges.
	var descent := maxf(-forward.y, 0.0)
	var rate: float = profile.pitch_rate * profile.turn_curve_min
	var radius: float = jet.speed / rate
	var arc_drop := radius * (1.0 - sqrt(maxf(0.0, 1.0 - descent * descent)))
	# An inverted jet has farther to roll, but already pushes away from the ground on the way.
	var roll := maxf(1.2, absf(atan2(jet.global_basis.x.y, jet.global_basis.y.y)) * 0.7)
	var buffer: float = 105.0 + jet.speed * (0.35 + descent * (0.5 + roll / profile.roll_rate))
	if mode == Mode.RECOVER:
		buffer += 90.0
	if pos.y >= _summit(jet) + buffer + arc_drop:
		return false
	var floor_y := maxf(obstacle, 0.0)
	for i in 7:
		var point: Vector3 = pos + forward * jet.speed * 0.5 * i
		floor_y = maxf(floor_y, _terrain.safe_height(point.x, point.z))
	return pos.y < floor_y + buffer + arc_drop


func _steer(jet: CharacterBody3D, direction: Vector3, desired_speed: float, profile: Dictionary) -> void:
	# Resolve the aim into local axes. Bank to put the contact above the nose, then pull.
	# Small corrections use the nearer of pulling and pushing to avoid long rolls.
	var aim := jet.global_basis.inverse() * direction
	var angle := Vector3.FORWARD.angle_to(aim)
	var bank := atan2(-aim.x, aim.y)
	_pulling = angle > (PULL_UNTIL if _pulling else PUSH_ANGLE)
	if not _pulling:
		bank = wrapf(bank, -PI * 0.5, PI * 0.5)
	elif absf(bank) > 2.8 and bank * jet.turn_rates().z < 0.0:
		bank -= signf(bank) * TAU # Both ways are about as long, so keep rolling the same way.
	_rolling_over = _pulling and absf(bank) > PI * 0.5
	var turn := Vector2(aim.x, aim.y).normalized()
	if turn.is_zero_approx() and aim.z > 0.0:
		turn.y = 1.0
	# Hold the push while rolling, except to get away from the ground.
	if _rolling_over and mode != Mode.RECOVER:
		var astern := smoothstep(ASTERN.x, ASTERN.y, angle)
		turn.y = astern
		bank *= 1.0 - astern
	var limit: float = 1.0 if mode in [Mode.RECOVER, Mode.SHOW, Mode.ORDER] else _skill.authority
	var pitch_rate: float = profile.pitch_rate * (jet.PITCH_DOWN_RATE if turn.y < 0.0 else 1.0)
	stick.x = clampf(turn.y * angle * 2.5 / pitch_rate, -limit, limit)
	stick.y = clampf(-turn.x * angle * 3.0 / profile.yaw_rate, -limit, limit)
	# Skilled pilots roll as fast as they can, since they cannot pull until it is done.
	var roll_limit: float = limit if skill == Skill.NOVICE else 1.0
	stick.z = clampf(bank * 2.4 / profile.roll_rate, -roll_limit, roll_limit) * smoothstep(0.05, 0.3, angle)

	# Brake into tight turns, then preserve enough energy to stay above stall.
	var safe_speed: float = profile.stall_speed + 55.0
	desired_speed = maxf(desired_speed, safe_speed)
	power = 0.0
	if jet.speed < safe_speed or jet.stalling:
		power = 1.0
	elif angle > 0.55 and jet.speed > profile.corner_speed + 25.0 and skill != Skill.NOVICE:
		power = -1.0
	elif jet.speed < desired_speed - 8.0:
		power = 1.0
	elif jet.speed > desired_speed + 20.0:
		power = -0.65


func _engage(jet: CharacterBody3D, delta: float) -> void:
	if _attacks_left <= 0 and _burst_left <= 0.0:
		return # About to break off.
	var offset := _contact - jet.global_position
	if skill != Skill.NOVICE:
		offset += _motion * _age
	var distance := offset.length()
	if _may_launch(jet) and jet.targeting.has_firing_lock():
		_lock_time += delta
		var delay: float = _skill.missile_delay * (STRIKE_AIM if _strikes_surface() else 1.0) * jet.targeting.lock_pace()
		# The last burst may still be going on, but nothing new starts.
		if _attacks_left > 0 and _lock_time >= delay and _salvo_left <= 0.0 and jet.launcher.can_fire():
			fire_missile = true
			_salvo_left = _skill.salvo_gap
			_lock_time = 0.0
			_count_attack(jet)
	else:
		_lock_time = 0.0

	var forward := -jet.global_basis.z
	var aligned := forward.dot(offset) > 0.0 and forward.cross(offset).length() < ALIGNED
	if distance < _skill.gun_range and aligned:
		if _attacks_left > 0 and _pause_left <= 0.0:
			_burst_left = _skill.burst
			_pause_left = _burst_left + _skill.gun_pause
			_count_attack(jet)
		fire_gun = _burst_left > 0.0
	if not fire_gun and jet.targeting.tracked == jet.battle.player:
		_fire_for_show(distance, forward.angle_to(offset))


## Measured to where the target really is, since a Novice follows old sightings.
func _may_launch(jet: CharacterBody3D) -> bool:
	var nearest: float = _skill.get("missile_min", MISSILE.AI_MIN_RANGE)
	return nearest <= 0.0 or jet.global_position.distance_to(jet.targeting.tracked.current_position()) > nearest + LAUNCH_MARGIN


## Runs on surface units already end by leaving the target.
func _count_attack(jet: CharacterBody3D) -> void:
	if jet.is_enemy and breaks_off and not _strikes_surface():
		_attacks_left -= 1


func _fire_for_show(distance: float, angle: float) -> void:
	if distance < PAST_RANGE.x or distance > PAST_RANGE.y or angle > PAST_ANGLE:
		return
	if _past_in <= 0.0:
		_past_left = _show_rng.randf_range(PAST_BURST.x, PAST_BURST.y)
		_past_in = _past_left + _show_rng.randf_range(PAST_GAP.x, PAST_GAP.y)
	fire_past = _past_left > 0.0
