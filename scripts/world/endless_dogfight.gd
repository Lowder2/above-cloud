extends "res://scripts/world/flight_world.gd"
## Each defeated squadron brings in the next configured wave.

const SETUP := preload("res://scripts/world/endless_setup.gd")
const SQUADRON := preload("res://scripts/ai/squadron.gd")
const WAVE_BREAK := 3.5
const SERVICE_INTERVAL := 20
const INGRESS_DISTANCE := 3100.0
const INGRESS_MARGIN := 2050.0
const ARRIVALS_PER_TICK := 24 # Spread large waves out so they do not stall a frame.
# Distance from the player to each squad's leader.
const ENEMY_RANGE := Vector2(2600.0, 4200.0)
const ALLY_RANGE := Vector2(450.0, 1400.0)
## On wide maps the first squad arrives from about 10 km and the rest are spread out behind it,
## so they join the fight one after another.
const WIDE_RANGE := Vector2(10000.0, 50000.0)
const WIDE_FIRST := 14000.0 # The farthest the first squad starts.
const WIDE_SPREAD := 70.0 # Degrees to either side of the nose.
const SQUAD_GAP := 6000.0 # Kept between squads that start far away, if there is room.
## Allied squads that start beside the player and stay there, out of few or many.
const GUARDS := Vector2i(1, 2)
const MANY_SQUADS := 4
const LOOK_TICKS := 15 # Between two steps of the same squadron.

var round_number := 0
var enemies_remaining := 0
var allies: Array[CharacterBody3D] = []
var _setup: Dictionary
var _allied_slots: Array[Dictionary]
var _next_wave_in := 0.0
var _arrivals: Array[Callable] = []
## Squadrons by side. Only wide maps have them. Elsewhere a fight starts at once.
var _hostile_squads: Array[SQUADRON] = []
var _allied_squads: Array[SQUADRON] = []
var _tick := 0


func _ready() -> void:
	_use_battleground(Settings.battlegrounds.endless)
	day_minutes = BATTLEGROUND.day_minutes(Settings.battlegrounds.endless)
	super()


func _start_mode() -> void:
	_setup = SETUP.normalize(Settings.endless_setup)
	_allied_slots = SETUP.roster(_setup.allies)
	allies.resize(_allied_slots.size())
	enemy_lost.connect(_on_bandit_lost)
	_spawn_wave()


func _physics_process(delta: float) -> void:
	for i in mini(_arrivals.size(), ARRIVALS_PER_TICK):
		_arrivals.pop_front().call()
	if _arrivals.is_empty():
		_step_squads()
	if enemies_remaining > 0 or jet.dead:
		return
	_next_wave_in -= delta
	if _next_wave_in <= 0.0:
		_spawn_wave()


func _wave_roster(wave: int) -> Array[Dictionary]:
	var extra := floori((wave - 1) / 5.0) if _setup.grow else 0
	return SETUP.roster(_setup.enemies, extra, wave)


## Survivors fly on. Replacements arrive together in fresh squads.
func _lost_allies() -> Array[int]:
	var missing: Array[int] = []
	for i in allies.size():
		if not is_instance_valid(allies[i]) or allies[i].dead:
			missing.append(i)
	return missing


func _reinforce_allies(origin: Vector2, forward: Vector2, center: Vector2) -> void:
	var missing := _lost_allies()
	var ahead := Vector3(center.x, jet.global_position.y, center.y)
	var poses := _squad_poses(missing.size(), origin, forward, PI, ALLY_RANGE, ahead)
	for i in missing.size():
		var slot := _allied_slots[missing[i]]
		_arrive(func(): allies[missing[i]] = _spawn_ally(slot.level, slot.aircraft, poses[i]), i)


func _arrive(spawn: Callable, index: int) -> void:
	if index < ARRIVALS_PER_TICK:
		spawn.call()
	else:
		_arrivals.append(spawn)


func _spawn_wave() -> void:
	round_number += 1
	var roster := _wave_roster(round_number)
	roster.shuffle()
	enemies_remaining = roster.size()

	var player_position := jet.global_position
	var origin := Vector2(player_position.x, player_position.z)
	var forward := Vector2(-jet.global_basis.z.x, -jet.global_basis.z.z).normalized()
	if forward.is_zero_approx():
		forward = Vector2.UP
	# When the player is heading out of bounds, bring the squadron in from over the map.
	if stage.edge_distance(origin + forward * INGRESS_DISTANCE) < INGRESS_MARGIN:
		forward = -origin.normalized()
	var center := stage.within(origin + forward * INGRESS_DISTANCE, INGRESS_MARGIN)
	var nearest := 0.0
	if stage.wide:
		nearest = _deploy_squadrons(roster, origin, forward, center)
	else:
		_reinforce_allies(origin, forward, center)
		var poses := _squad_poses(roster.size(), origin, forward, deg_to_rad(60.0), ENEMY_RANGE, player_position)
		for i in roster.size():
			_arrive(_spawn_enemy.bind(roster[i].level, roster[i].aircraft, poses[i]), i)
	jet.targeting.track(get_tree().get_first_node_in_group("targets"))
	_update_round_status()
	var contact := "HOSTILE" if enemies_remaining == 1 else "HOSTILES"
	var message := "ROUND %d\n%d %s INBOUND" % [round_number, enemies_remaining, contact]
	if stage.wide:
		message += "  //  %d KM" % roundi(nearest * 0.001)
	hud.show_message(message, 3.0)


## Spread both sides over the map. Guards start beside the player and other allies anywhere 10 to
## 50 km away. Enemy squads start at growing distances, and every other one is after an allied
## squad instead of the player. Returns how far the first has to come.
func _deploy_squadrons(roster: Array[Dictionary], origin: Vector2, forward: Vector2, center: Vector2) -> float:
	_hostile_squads.clear()
	_allied_squads = _allied_squads.filter(func(squad): return not squad.is_lost())
	var height := jet.global_position.y
	var hostile_spots := _distant_spots(ceili(roster.size() / float(WING_FORMATION.size())), origin)

	var missing := _lost_allies()
	var fresh := ceili(missing.size() / float(WING_FORMATION.size()))
	var guards := GUARDS.y if fresh + _allied_squads.size() >= MANY_SQUADS else GUARDS.x
	guards = clampi(guards - _allied_squads.filter(func(squad): return squad.guards).size(), 0, fresh)
	var guard_jets := mini(guards * WING_FORMATION.size(), missing.size())
	var poses := _squad_poses(guard_jets, origin, forward, PI, ALLY_RANGE, Vector3(center.x, height, center.y))
	var taken := hostile_spots.duplicate()
	for squad in fresh - guards:
		var spot := _free_airspace(taken, origin, randf_range(WIDE_RANGE.x, WIDE_RANGE.y), PI)
		taken.append(spot)
		var facing := hostile_spots[0]
		for other in hostile_spots:
			if other.distance_to(spot) < facing.distance_to(spot):
				facing = other
		poses.append_array(_distant_wing(spot, missing.size() - poses.size(), Vector3(facing.x, height, facing.y)))
	for first in range(0, missing.size(), WING_FORMATION.size()):
		var squad := SQUADRON.new(WING_FORMATION)
		squad.guards = first < guard_jets
		squad.center = poses[first].origin
		_allied_squads.append(squad)
		var seats := missing.slice(first, first + WING_FORMATION.size())
		seats.sort_custom(func(a, b): return _slower(_allied_slots[a], _allied_slots[b]))
		for i in seats.size():
			var slot := _allied_slots[seats[i]]
			_arrive(func():
				allies[seats[i]] = _spawn_ally(slot.level, slot.aircraft, poses[first + i])
				squad.add(allies[seats[i]]), first + i)

	var quarries := _allied_squads.filter(func(squad): return not squad.guards)
	for index in hostile_spots.size():
		var squad := SQUADRON.new(WING_FORMATION)
		_hostile_squads.append(squad)
		var aim := jet.global_position
		squad.center = Vector3(hostile_spots[index].x, height, hostile_spots[index].y)
		if index % 2 == 1 and not quarries.is_empty():
			squad.quarry = squad.pick_rival(quarries, _hostile_squads, squad.center)
			aim = squad.quarry.center
		var first := index * WING_FORMATION.size()
		var wing := _distant_wing(hostile_spots[index], roster.size() - first, aim)
		var seats := roster.slice(first, first + wing.size())
		seats.sort_custom(_slower)
		for i in wing.size():
			_arrive(func(): squad.add(_spawn_enemy(seats[i].level, seats[i].aircraft, wing[i])), first + i)
	return _hostile_squads[0].center.distance_to(jet.global_position)


## The slowest jet of a squadron leads it.
func _slower(a: Dictionary, b: Dictionary) -> bool:
	return SQUADRON.top_speed(SETUP.CATALOG.get_by_id(a.aircraft)) < SQUADRON.top_speed(SETUP.CATALOG.get_by_id(b.aircraft))


func _distant_wing(spot: Vector2, count: int, aim: Vector3) -> Array[Transform3D]:
	return _wing_poses(spot, count, aim, jet.global_position.y + randf_range(-100.0, 900.0))


## Where enemy squads start, at growing distances, nearest first.
func _distant_spots(squads: int, origin: Vector2) -> Array[Vector2]:
	var spots: Array[Vector2] = []
	for squad in squads:
		var distance := randf_range(WIDE_RANGE.x, WIDE_FIRST)
		if squad > 0:
			distance = lerpf(WIDE_FIRST, WIDE_RANGE.y, (squad - randf()) / (squads - 1))
		spots.append(_free_airspace(spots, origin, distance, deg_to_rad(WIDE_SPREAD)))
	return spots


## Clear of the squads that start elsewhere, or as far from them as a few tries allow.
func _free_airspace(taken: Array[Vector2], origin: Vector2, distance: float, spread: float) -> Vector2:
	var best := Vector2.ZERO
	var best_gap := -1.0
	for attempt in 6:
		var point := _distant_airspace(origin, distance, spread)
		var gap := INF
		for other in taken:
			gap = minf(gap, point.distance_to(other))
		if gap > best_gap:
			best = point
			best_gap = gap
		if gap > SQUAD_GAP:
			break
	return best


## A point on the map this far from the player, within the spread to either side of the nose if
## there is room. Near the edge, where little of that circle is left, a squad may come from any
## side or start somewhat closer.
func _distant_airspace(origin: Vector2, distance: float, spread: float) -> Vector2:
	var nose := Vector2(-jet.global_basis.z.x, -jet.global_basis.z.z)
	var bearing := nose.angle() if nose.length() > 0.01 else -PI * 0.5
	for attempt in 40:
		var side := spread if attempt < 16 else PI
		var point := origin + Vector2.from_angle(bearing + randf_range(-side, side)) * distance
		if stage.edge_distance(point) > SPAWN_MARGIN:
			return point
		if attempt > 24:
			distance = maxf(distance * 0.94, WIDE_RANGE.x)
	# Straight over the middle there is always room.
	return origin - origin.normalized() * minf(distance, stage.half_width - SPAWN_MARGIN)


## Each squadron looks around four times a second, a few of them in each tick.
func _step_squads() -> void:
	_tick += 1
	var delta := LOOK_TICKS * get_physics_process_delta_time()
	for sides: Array in [[_hostile_squads, _allied_squads], [_allied_squads, _hostile_squads]]:
		for i in range(_tick % LOOK_TICKS, sides[0].size(), LOOK_TICKS):
			sides[0][i].step(delta, sides[1], sides[0], jet)


func _on_bandit_lost(_bandit: CharacterBody3D, shot_down: bool) -> void:
	enemies_remaining -= 1
	_update_round_status()
	if enemies_remaining > 0:
		hud.show_message("BANDIT DOWN  +500" if shot_down else "BANDIT CRASHED", 1.5)
		return

	_next_wave_in = WAVE_BREAK
	var message := "ROUND %d CLEARED" % round_number
	if round_number % SERVICE_INTERVAL == 0 and not jet.dead:
		jet.repair_and_rearm()
		for ally in allies:
			if is_instance_valid(ally) and not ally.dead:
				ally.repair_and_rearm()
		message += "\nHULL REPAIRED  //  AMMO REPLENISHED"
	elif not jet.dead:
		jet.special.refill() # Its stock is small, and the next service is many rounds away.
	hud.show_message(message, WAVE_BREAK)


func _update_round_status() -> void:
	hud.objective_status = "ROUND %d   HOSTILES %d" % [round_number, enemies_remaining]
