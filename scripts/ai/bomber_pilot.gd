extends "res://scripts/ai/enemy_pilot.gd"
## The pilot of a heavy bomber. It flies level, over one hostile surface unit after another, and
## lays a carpet of bombs across each. It never fights jets. Its turrets do that, see turrets.gd.
##
## Free bombers of one side that start close together fly as a box of up to four. The first one
## leads, the others keep a place beside it and drop when it does, which makes one wide carpet.
##
## It keeps the height it starts at. Orders work as for other pilots: attack() names the unit to
## bomb, and a bomber in formation drops its bombs together with a leader of the same kind.

const BOMB := preload("res://scripts/weapons/bomb.gd")
const CARPET := 24 # Bombs in one run.
const BOMB_GAP := 0.2 # Seconds between two of them.
const RELOAD := 22.0 # Seconds before the next run.
const BOMB_BAYS := [Vector3(0.0, -1.7, -3.2), Vector3(0.0, -1.7, 3.0)]
## How far the bombs stray to either side, in metres, by skill.
const SCATTER := {Skill.NOVICE: 46.0, Skill.PILOT: 30.0, Skill.VETERAN: 24.0, Skill.ACE: 18.0, Skill.DEVIL: 17.0}
const LINE_UP := 0.75 # Radians off the nose at which a target this close cannot be reached any more.
const AIM_ERROR := 70.0 # Metres beside the target at which the run is given up.
const LATE := 250.0 # Metres past the release point at which it is too late for this run.
const RUN_LENGTH := 1700.0 # Kept to line up before the first bomb falls.
const LOWEST := 600.0 # Above the target.
const TOP_MARGIN := 600.0 # Below the ceiling.
const CLEARANCE := 320.0 # Above the ground ahead.
const HOME_START := 600.0 # Metres from the edge of the map at which it turns back...
const HOME_END := 1200.0 # ...and at which it may go on.
const LOOK_TIME := 1.0
const BOX_RANGE := 900.0 # Bombers this close to each other form a box.
## Places beside and behind the leader, in metres: right, up and back. Each has a height of its
## own, because the box closes up in a turn.
const BOX := [Vector3(-75, 20, 60), Vector3(75, -20, 60), Vector3(150, 40, 120)]
const LEAD_PACE := 12.0 # Metres per second a leader holds back, so that the others can keep up.
const AHEAD := 6.0 # Seconds ahead of its place that a bomber of the box steers for.
const CROWD := 0.6 # Each other box after a unit makes it look this much farther away.

const BANK := 0.5 # Radians at most.
const SLOPE := 0.16
const STEEPEST := 0.34 # To clear the ground.

var prey: Node3D # The unit to bomb next. May be gone.
var bombs_left := 0 # Of the run under way.

var _height := NAN
var _look_in := 0.0
var _next_bomb := 0.0
var _reload_left := 0.0
var _away := false # Opening distance for the next run.
var _run_heading := Vector3.FORWARD
var _homing := false
var _bay := 0
var _lead: CharacterBody3D # May be gone.
var _place := 0 # Index in BOX, while it follows.
var _wing := {} # Places in the box of this leader, by index, to whoever holds them.
var _bomb_rng := RandomNumberGenerator.new()


func looks_for_targets() -> bool:
	return false


func may_fight(_jet: CharacterBody3D, _contact: Node3D) -> bool:
	return false


func update(jet: CharacterBody3D, delta: float) -> void:
	drop_flares = false
	_sample_in -= delta
	_look_in -= delta
	_reload_left -= delta
	_next_bomb -= delta
	if is_nan(_height):
		_height = jet.global_position.y
	_update_order(jet)
	if _sample_in <= 0.0:
		_sample_in = _skill.reaction
		drop_flares = jet.missile_inbound() # Even a Novice has a crew that looks out.
	if _look_in <= 0.0:
		_look_in = LOOK_TIME
		_join_box(jet)
		_choose_prey(jet)
	var profile: Dictionary = jet.aircraft_spec.flight_profile
	var heading := _flat(-jet.global_basis.z)
	var edge: float = jet.stage.edge_distance(Vector2(jet.global_position.x, jet.global_position.z))
	_homing = edge < (HOME_END if _homing else HOME_START)
	var course := heading
	var speed: float = profile.speed_max
	var height := _height
	mode = Mode.ORDER
	if bombs_left > 0:
		course = _run_heading
		_drop_bombs(jet)
	elif _follows():
		_homing = false
		var place := _place_in_box()
		var offset: Vector3 = place - jet.global_position
		course = _flat(offset + _lead.velocity * AHEAD)
		speed = clampf(_lead.speed + offset.dot(_flat(_lead.velocity)) * 0.08, profile.stall_recover_speed + 20.0, profile.speed_max)
		if _reload_left <= 0.0 and _lead.pilot.bombs_left > 0 and not hold_fire:
			_begin_carpet(_lead.pilot._run_heading)
	elif _homing:
		_away = false
		course = _flat(Vector3(jet.stage.center.x, 0.0, jet.stage.center.y) - jet.global_position)
	elif is_instance_valid(prey) and prey.alive:
		course = _bombing_course(jet, heading)
		height = clampf(_height, prey.global_position.y + LOWEST, maxf(jet.stage.ceiling - TOP_MARGIN, prey.global_position.y + LOWEST))
	elif order != Order.FREE and _has_orders():
		var wanted := _order_course(jet, profile)
		course = _flat(wanted)
		speed = clampf(wanted.length(), profile.stall_recover_speed + 30.0, profile.speed_max)
		if order in [Order.FORMATION, Order.ESCORT] and subject.is_aircraft:
			height = subject.current_position().y + _offset.y
		elif order == Order.FOLLOW_ROUTE:
			height = _route[_leg].y
		_join_carpet(jet, heading)
	else:
		mode = Mode.SEARCH
		course = _flat(_loiter_direction(jet, jet.stage.return_point))
	if not course:
		course = heading
	if _follows():
		height = _place_in_box().y
	elif _leads():
		speed = minf(speed, profile.speed_max - LEAD_PACE)
	_fly(jet, course, height, speed, profile)


# --- The box ---

func _follows() -> bool:
	return order == Order.FREE and is_instance_valid(_lead) and not _lead.dead and _lead.pilot.order == Order.FREE


func _leads() -> bool:
	return not _follows() and _wing.values().any(func(one): return is_instance_valid(one) and not one.dead and one.pilot._follows())


## Follow the first free bomber nearby that has a place left. Only earlier ones count, so that
## two never follow each other.
func _join_box(jet: CharacterBody3D) -> void:
	if order != Order.FREE or _follows():
		return
	_lead = null
	for other in jet.battle.jets:
		if other == jet:
			return
		if other.is_enemy != jet.is_enemy or other.dead or not "_wing" in other.pilot or other.pilot.order != Order.FREE or other.pilot._follows():
			continue
		if other.global_position.distance_to(jet.global_position) > BOX_RANGE:
			continue
		var nearest := -1
		var least := INF
		for index in BOX.size():
			var holder: Variant = other.pilot._wing.get(index)
			if is_instance_valid(holder) and not holder.dead and holder != jet and is_same(holder.pilot._lead, other):
				continue
			var gap: float = (_box_pose(other) * (BOX[index] as Vector3)).distance_to(jet.global_position)
			if gap < least:
				least = gap
				nearest = index
		if nearest >= 0:
			other.pilot._wing[nearest] = jet
			_lead = other
			_place = nearest
			_wing.clear()
			return


static func _box_pose(leader: CharacterBody3D) -> Transform3D:
	var heading := leader.velocity if leader.velocity.length_squared() > 1.0 else -leader.global_basis.z
	heading.y = 0.0
	return Transform3D(Basis.looking_at(heading), leader.global_position)


func _place_in_box() -> Vector3:
	return _box_pose(_lead) * (BOX[_place] as Vector3)


## Farther units wait until nearer ones are gone. An order to attack a surface unit comes first.
func _choose_prey(jet: CharacterBody3D) -> void:
	if order != Order.FREE:
		prey = _surface_prey()
		return
	if is_instance_valid(prey) and prey.alive:
		return
	prey = null
	var taken := {}
	for friend in jet.battle.jets:
		if friend != jet and friend.is_enemy == jet.is_enemy and "_wing" in friend.pilot and is_instance_valid(friend.pilot.prey) and not friend.pilot._follows():
			taken[friend.pilot.prey] = taken.get(friend.pilot.prey, 0) + 1
	var least := INF
	for unit in jet.get_tree().get_nodes_in_group(&"surface"):
		if not unit.alive or unit.is_enemy == jet.is_enemy or unit.invulnerable > 0.0:
			continue
		var distance: float = jet.global_position.distance_to(unit.global_position) * (1.0 + CROWD * taken.get(unit, 0))
		if distance < least:
			least = distance
			prey = unit


## Straight over the unit, from far enough away to line up. The carpet is centred on it.
func _bombing_course(jet: CharacterBody3D, heading: Vector3) -> Vector3:
	var pace := Vector2(jet.velocity.x, jet.velocity.z).length()
	var fall := BOMB.fall_time(jet.global_position.y - prey.global_position.y, jet.velocity.y)
	var aim: Vector3 = prey.current_position() + prey.velocity * fall - jet.global_position
	aim.y = 0.0
	var distance := aim.length()
	var release := pace * (fall + CARPET * BOMB_GAP * 0.5)
	if _away:
		if distance < release + RUN_LENGTH or _reload_left > 0.0 and distance < release + RUN_LENGTH * 2.0:
			return _run_heading
		_away = false
	var ahead := aim.dot(heading)
	var beside := aim.slide(heading).length()
	if heading.angle_to(aim) > LINE_UP:
		if distance < release + RUN_LENGTH * 0.5:
			_leave(heading)
	elif ahead <= release:
		if beside > AIM_ERROR or ahead < release - LATE or _reload_left > 0.0 or hold_fire or jet.battle.cease_fire:
			_leave(heading)
		else:
			_begin_carpet(heading)
	return _run_heading if _away or bombs_left > 0 else aim.normalized()


func _leave(heading: Vector3) -> void:
	_away = true
	_run_heading = heading


func _begin_carpet(heading: Vector3) -> void:
	bombs_left = CARPET
	_next_bomb = 0.0
	_reload_left = RELOAD
	_run_heading = heading
	_away = true # Once the last one is out.


## Drop with the leader.
func _join_carpet(jet: CharacterBody3D, heading: Vector3) -> void:
	if order == Order.FORMATION and _reload_left <= 0.0 and not hold_fire and not jet.battle.cease_fire \
			and "bombs_left" in subject.pilot and subject.pilot.bombs_left > 0:
		_begin_carpet(heading)


func _drop_bombs(jet: CharacterBody3D) -> void:
	if _next_bomb > 0.0:
		return
	_next_bomb = BOMB_GAP
	bombs_left -= 1
	_bay = (_bay + 1) % BOMB_BAYS.size()
	var bomb := BOMB.new()
	bomb.battle = jet.battle
	bomb.target_group = jet.target_group
	bomb.whistles = bombs_left % 5 == 0
	var pose := Transform3D(jet.global_basis, jet.current_position())
	bomb.position = pose * BOMB_BAYS[_bay]
	var fall := maxf(BOMB.fall_time(jet.global_position.y), 1.0)
	var stray: float = SCATTER[skill] / fall
	bomb.velocity = jet.velocity + pose.basis.x * _bomb_rng.randfn(0.0, stray * 0.6) + pose.basis.z * _bomb_rng.randfn(0.0, stray * 0.3)
	jet.get_tree().current_scene.add_child(bomb)


## Wide turns with little bank. The steering of a fighter would roll a bomber onto its back.
func _fly(jet: CharacterBody3D, course: Vector3, height: float, speed: float, profile: Dictionary) -> void:
	var nose := -jet.global_basis.z
	var error := _flat(nose).signed_angle_to(course, Vector3.UP)
	var tilt := atan2(jet.global_basis.x.y, jet.global_basis.y.y)
	var bank := clampf(error * 1.6, -BANK, BANK)
	var slope := clampf((height - jet.global_position.y) / 700.0, -SLOPE, SLOPE)
	slope = clampf(maxf(slope, _slope_over(jet, _flat(nose), CLEARANCE, 4.0)), -SLOPE, STEEPEST)
	# The turn and the climb as rates around the axes of the aircraft. Bank carries the turn.
	var turn: float = sin(tilt) * profile.pitch_rate + cos(tilt) * profile.yaw_rate * 0.8 * signf(error) * minf(absf(error) * 6.0, 1.0)
	turn = signf(turn) * minf(absf(turn), absf(error) * 1.2)
	var climb := clampf((asin(slope) - asin(clampf(nose.y, -1.0, 1.0))) * 0.9, -0.12, 0.12)
	var rates: Vector3 = jet.global_basis.inverse() * (Vector3.UP * turn + _flat(jet.global_basis.x) * climb)
	stick.x = clampf(rates.x / (profile.pitch_rate * (jet.PITCH_DOWN_RATE if rates.x < 0.0 else 1.0)), -1.0, 1.0)
	stick.y = clampf(rates.y / profile.yaw_rate, -1.0, 1.0)
	stick.z = clampf((bank - tilt) * 1.3 / profile.roll_rate, -1.0, 1.0)
	power = 1.0 if jet.speed < profile.stall_recover_speed + 15.0 else clampf((speed - jet.speed) / 12.0, -0.5, 1.0)
