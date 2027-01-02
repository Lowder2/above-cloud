extends "res://scripts/world/flight_world.gd"
## The backdrop of the main menu: a real battle on one of the four maps, in any weather and at any
## time of day, see menu_battle.gd. On each side fly two Devils in fighters, an Ace in an A-10C,
## ten Pilots and a bomber, and two groups fight on the ground or at sea, see menu_armies.gd.
##
## The camera only flies with the Devils and the Aces, with one at a time, from below and behind, in
## line with its target. It never cuts. When that jet is lost or has nobody to fight, the camera glides
## over to another one. The fight stays under the lowest cloud, so clouds frame it but do not hide it.

const SETUP := preload("res://scripts/world/menu_battle.gd")
const ARMIES := preload("res://scripts/world/menu_armies.gd")
const SKILL := preload("res://scripts/ai/enemy_pilot.gd").Skill
const HALF_WIDTH := 6000.0 # Of the part of the map that they fight over.
const RADAR := 6800.0
const MOST_DETAILED := 8 # Six of them are the Devils and the Aces. The menu has to run smoothly everywhere.
## Pilots turn back 300 m below it, but a steep climb carries them far past that. The lowest cloud
## starts at 1350 m.
const CEILING := 1100.0
const FIGHT_HEIGHT := 700.0
const CLOUD_COVER := 0.35 # Share of the sky around the fight, roughly.
const CHASE_GAP := Vector2(750.0, 1150.0) # Between hunter and prey at the start.
const PILOT_RANGE := 2300.0 # From the middle to where the many others start.
const ATTACKER_RANGE := 2100.0
const BOMBER_RANGE := 3600.0
const CROSSING := Vector2(0.7, 1.3) # Radians off that line for both, so that nobody has a shot at once.

const REPLACEMENT_DELAY := 2.0
const ENTRY_RANGE := Vector2(1300.0, 1700.0) # From the camera to a new jet.
const PILOT_ENTRY_RANGE := Vector2(1600.0, 3000.0)
const BOMBER_ENTRY_RANGE := Vector2(2600.0, 3600.0)
const ENTRY_ANGLE := 1.9 # Radians from the middle of the picture, at least.

const DISTANCE := 50.0
const FOV := 44.0
const RISE := Vector2(0.24, 0.85) # The least and the most the camera looks up at the jet, in radians.
const STRIKE_RISE := Vector2(-0.34, 0.85) # The same when its target is on the ground.
const UNDERCUT := 0.15 # How much farther below than the line from the target, in radians.
const SWING := Vector2(0.7, 0.45) # Fastest turn around the jet, sideways and up, in radians per second.
const LEAN := 0.4 # How far the view leans from the jet toward its target.
const LAG := 5.0 # The lower, the more the jet moves in the picture as it turns.

const MOURNING := 1.7 # Seconds to stay with a falling wreck.
const PATIENCE := 1.2 # Seconds without a target before the camera looks for another jet.
const FAR_FIGHT := 1700.0 # A target farther away than this does not count as a fight.
const FAR_STRIKE := 3000.0 # The same for one on the ground.
const GLIDE := Vector2(2.4, 6.0) # Seconds to move over to another jet.
const GLIDE_SPEED := 600.0 # Metres per second on average, on top of the shortest glide.
const GLIDE_TURN := 0.75 # Radians per second on average.
const FASTEST_TURN := 1.9 # Radians per second, for a jet that passes close to the camera.
const EARLY_TURN := 1.25 # The view arrives this much sooner than the camera.

var camera := Camera3D.new()
var place := Vector3.ZERO
var armies := ARMIES.new()
## The jet the camera follows. Freed shortly after it is lost.
var focus: CharacterBody3D
## Where the fight sits in the picture, from -1 at the left edge to 1 at the right one.
var offset := 0.0

var _center := Bystander.new()
var _previewing := false
var _map := {} # Its entry in MAPS of battleground.gd.
## The own sky, to return to after a preview.
var _own_clouds := ""
var _own_hour := 0.0
var _waiting: Array[Dictionary] = [] # Replacements, oldest first.
var _anchor := Vector3.ZERO # The followed point, a little behind the jet's own movement.
var _motion := Vector3.ZERO
var _bearing := Vector2.ZERO # From the camera to the jet, as yaw and pitch.
var _view := Vector2.ZERO
var _shift := 0.0
var _idle := 0.0
var _lost_for := 0.0
## The glide to another jet starts from here and carries on with the speed it had.
var _glide := 1.0
var _glide_time := 1.0
var _from := Vector3.ZERO
var _from_motion := Vector3.ZERO
var _from_view := Vector2.ZERO
var _last_position := Vector3.ZERO


## Stands where the player would be. Nobody can see or fight it.
class Bystander extends CharacterBody3D:
	const dead := true
	const targeting := {"tracked": null}


func _ready() -> void:
	if Global.menu_place.is_empty():
		Global.pick_menu_battle()
	_use_battleground(Global.menu_place)
	_map = BATTLEGROUND.MAPS.values().filter(func(map): return map.stage == stage.resource_path)[0]
	_own_clouds = cloud_cover
	stage = stage.duplicate()
	stage.ceiling = CEILING
	stage.half_width = HALF_WIDTH
	stage.radar_range = RADAR
	process_physics_priority = 3 # Film the jets after they have moved.
	super()
	_own_hour = daylight.hour()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## Show the sky of another place and time over this one.
func preview(choice: Dictionary, over: Resource) -> void:
	_previewing = true
	_show_sky(choice.clouds, over, Vector3i(BATTLEGROUND.YEAR, choice.month, choice.day), choice.hour)


func end_preview() -> void:
	if _previewing:
		_previewing = false
		_show_sky(_own_clouds, load(_map.stage), _date, _own_hour)


func _show_sky(cover: String, over: Resource, date: Vector3i, at_hour: float) -> void:
	stage.latitude = over.latitude
	stage.longitude = over.longitude
	if cover != cloud_cover:
		set_clouds(cover)
	set_look(over.look)
	daylight.set_date(date.x, date.y, date.z, at_hour)


## There is no player. Pilots without a target circle the middle of the fight instead.
func _build_jet() -> void:
	Global.jet = null
	_center.process_mode = PROCESS_MODE_DISABLED
	add_child(_center)
	battle = AIR_BATTLE.new()
	battle.player = _center
	battle.viewer = camera
	battle.most_detailed = MOST_DETAILED
	battle.shows_markers = false
	battle.terrain = terrain
	add_child(battle)
	ocean.jet = camera
	armies.setup(self)
	var spot := armies.find_place(_map.war, _cloudiness_error)
	place = Vector3(spot.x, FIGHT_HEIGHT, spot.y)
	stage.center = spot
	stage.return_point = place
	_center.position = place
	add_child(armies)


func _build_ui() -> void:
	camera.near = 0.5
	camera.far = 70000.0
	camera.fov = FOV
	add_child(camera)
	camera.current = true


func _build_audio() -> void:
	super()
	_ambience.volume_db = -40.0


## How far a place is from a good mix of cloud and blue sky.
func _cloudiness_error(spot: Vector2) -> float:
	var cloudy := 0
	for i in 30:
		var around := spot + Vector2.from_angle(i * 2.4) * 450.0 * sqrt(i)
		if clouds.density_at(Vector3(around.x, 1750.0, around.y)) > 0.1:
			cloudy += 1
	return absf(cloudy / 30.0 - CLOUD_COVER)


## Two chases side by side, one led by each team, and everybody else coming in from their own side.
## From here on the pilots decide.
func _start_mode() -> void:
	var cast: Dictionary = Global.menu_cast
	aircraft_lost.connect(_on_aircraft_lost)
	var heading := Vector3.FORWARD.rotated(Vector3.UP, randf() * TAU)
	var across := heading.cross(Vector3.UP) * 260.0
	var ids: Array = cast.aces
	for side in 2:
		var middle := place + across * (side * 2 - 1)
		var along := heading if side == 0 else -heading
		var half := along * randf_range(CHASE_GAP.x, CHASE_GAP.y) * 0.5
		var prey := _enter(SKILL.DEVIL, ids[side * 2], side == 0, middle + half, _off_course(along))
		var hunter := _enter(SKILL.DEVIL, ids[side * 2 + 1], side == 1, middle - half, _off_course(along))
		hunter.targeting.track(prey)
		if side == 0:
			focus = hunter
	armies.deploy()
	for side in 2:
		var hostile := side == 1
		var toward := heading if hostile else -heading
		_enter(SKILL.ACE, cast.attackers[side], hostile, place - toward * ATTACKER_RANGE + across * 2.0, toward)
		_enter_pilots(cast.pilots[side], hostile, toward)
		_enter(SKILL.PILOT, cast.bombers[side], hostile, place - toward * BOMBER_RANGE - across * 3.0, toward)
	_anchor = focus.global_position
	_motion = focus.velocity
	_bearing = _wanted_bearing(_heading_to_prey())
	_film(0.0)
	clouds.forget_history()


## In formations, each of one type.
func _enter_pilots(types: Array, hostile: bool, toward: Vector3) -> void:
	var left := SETUP.PILOTS
	var wing := 0
	while left > 0:
		var at := place - toward * (PILOT_RANGE + 250.0 * wing) + toward.cross(Vector3.UP) * (wing - 1) * 900.0
		var poses := _wing_poses(Vector2(at.x, at.z), left, place, FIGHT_HEIGHT + randf_range(-60.0, 180.0))
		for pose in poses:
			_spawn_ai(SKILL.PILOT, types[wing % types.size()], pose, hostile)._update_velocity()
		left -= poses.size()
		wing += 1


func _off_course(heading: Vector3) -> Vector3:
	return heading.rotated(Vector3.UP, randf_range(CROSSING.x, CROSSING.y) * [-1.0, 1.0].pick_random())


func _enter(skill: int, aircraft_id: String, hostile: bool, at: Vector3, heading: Vector3) -> CharacterBody3D:
	at.y = maxf(at.y, terrain.clearance_height(at.x, at.z) + 360.0)
	# The camera needs the complete model of whoever it may follow at any time.
	var jet := _spawn_ai(skill, aircraft_id, Transform3D(Basis.looking_at(heading), at), hostile, skill >= SKILL.ACE)
	jet._update_velocity()
	return jet


func _on_aircraft_lost(jet: CharacterBody3D, _shot_down: bool) -> void:
	_waiting.append({"id": jet.aircraft_spec.id, "skill": jet.pilot.skill, "hostile": jet.is_enemy, "left": REPLACEMENT_DELAY})


## A unit of the armies is gone, see front.gd.
func surface_unit_destroyed(unit: Node3D) -> void:
	_drop_contact(unit)
	surface_lost.emit(unit)


## Whether the camera may show something at a place, unless it is too far away to notice.
func sees(at: Vector3, limit: float) -> bool:
	return camera.position.distance_to(at) < limit and (_glide < 1.0 or camera.is_position_in_frustum(at))


## A glide may end up looking anywhere, so nobody enters before the camera has settled.
func _send_replacements(delta: float) -> void:
	for entry in _waiting:
		entry.left -= delta
	if _waiting.is_empty() or _waiting[0].left > 0.0 or _glide < 1.0 or (_is_lost() and not aces().is_empty()):
		return
	var entry: Dictionary = _waiting.pop_front()
	var distance := ENTRY_RANGE if entry.skill >= SKILL.ACE else BOMBER_ENTRY_RANGE if SETUP.CATALOG.tactics(entry.id) == "bomb" else PILOT_ENTRY_RANGE
	var at := _hidden_entry(distance)
	# Devils and Aces head for the camera, and everybody else for the middle of the battle.
	var goal := _anchor if entry.skill >= SKILL.ACE else place
	_enter(entry.skill, entry.id, entry.hostile, at, (goal - at).slide(Vector3.UP).normalized())


## A point well behind the camera and inside the map.
func _hidden_entry(distance: Vector2) -> Vector3:
	var ahead := -camera.global_basis.z
	var back := -ahead.slide(Vector3.UP).normalized()
	var best := Vector3.ZERO
	var least := INF
	for attempt in 16:
		var at := camera.position + back.rotated(Vector3.UP, randf_range(-1.0, 1.0)) * randf_range(distance.x, distance.y)
		at.y = clampf(FIGHT_HEIGHT + randf_range(-100.0, 200.0), terrain.clearance_height(at.x, at.z) + 360.0, CEILING - 350.0)
		var outside := -stage.edge_distance(Vector2(at.x, at.z))
		if ahead.angle_to(at - camera.position) > ENTRY_ANGLE and outside < least:
			best = at
			least = outside
			if outside < -900.0:
				break
	return best if least < INF else camera.position + back * distance.y + Vector3.UP * 200.0


## The Devils and the Aces, whom the camera follows.
func aces() -> Array[CharacterBody3D]:
	return battle.jets.filter(func(jet): return not jet.dead and jet.pilot.skill >= SKILL.ACE)


func _is_lost() -> bool:
	return not is_instance_valid(focus) or focus.dead


## The jet or the unit on the ground that it is after, or null.
func prey_of(ace: CharacterBody3D) -> Node3D:
	var prey: Variant = ace.targeting.tracked
	return prey if is_instance_valid(prey) and not prey.dead else null


func _in_fight(ace: CharacterBody3D) -> bool:
	var prey := prey_of(ace)
	return prey != null and ace.global_position.distance_to(prey.global_position) < (FAR_FIGHT if prey.is_aircraft else FAR_STRIKE)


# --- Following ---

func _physics_process(delta: float) -> void:
	_shift = lerpf(_shift, offset, 1.0 - exp(-2.5 * delta))
	if _is_lost():
		_follow_wreck(delta)
	else:
		_lost_for = 0.0
		_motion = focus.velocity
		_anchor = (_anchor + _motion * delta).lerp(focus.global_position, 1.0 - exp(-LAG * delta))
		_idle = 0.0 if _in_fight(focus) else _idle + delta
		if _idle > PATIENCE and _glide >= 1.0:
			_move_on(true)
	_film(delta)
	_send_replacements(delta)


func _follow_wreck(delta: float) -> void:
	_lost_for += delta
	_motion = _motion * exp(-0.16 * delta) + Vector3.DOWN * 9.81 * delta
	_anchor += _motion * delta
	if _lost_for > MOURNING:
		_move_on(false)


## Glide to the jet with the best fight, if there is one.
func _move_on(only_to_fight: bool) -> void:
	var best: CharacterBody3D
	var best_score := -INF
	for ace in aces():
		if ace == focus or (only_to_fight and not _in_fight(ace)):
			continue
		var score := _rate(ace)
		if score > best_score:
			best_score = score
			best = ace
	if best == null:
		return
	focus = best
	_idle = 0.0
	_from = camera.position
	_from_motion = (camera.position - _last_position) * Engine.physics_ticks_per_second
	_from_view = _view
	_glide = 0.0
	_anchor = best.global_position
	_motion = best.velocity
	# Come straight in, and turn toward the target from there.
	_bearing = _angles(_anchor - _from)
	var turn := absf(wrapf(_bearing.x - _from_view.x, -PI, PI))
	_glide_time = clampf(maxf(1.6 + _from.distance_to(_anchor) / GLIDE_SPEED, turn / GLIDE_TURN), GLIDE.x, GLIDE.y)
	var rise := _rise()
	_bearing.y = clampf(_bearing.y, rise.x, rise.y)


## Close behind a target it can shoot at, near the camera and not skimming the ground.
func _rate(ace: CharacterBody3D) -> float:
	var at := ace.global_position
	var score := -at.distance_to(camera.position) * 0.8 + minf(at.y - 350.0, 0.0) * 3.0
	var prey := prey_of(ace)
	if prey == null:
		return score - 5000.0
	var gap := prey.global_position - at
	if not prey.is_aircraft: # An attack run starts from far away, and always goes down.
		return score - gap.length() * 0.5 - (-ace.global_basis.z).angle_to(gap) * 500.0
	return score - gap.length() - (-ace.global_basis.z).angle_to(gap) * 500.0 + minf(gap.normalized().y + 0.2, 0.0) * 1500.0


# --- Framing ---

func _angles(direction: Vector3) -> Vector2:
	return Vector2(atan2(-direction.x, -direction.z), asin(clampf(direction.normalized().y, -1.0, 1.0)))


func _direction(angles: Vector2) -> Vector3:
	return Basis.from_euler(Vector3(angles.y, angles.x, 0.0)) * Vector3.FORWARD


func _heading_to_prey() -> Vector3:
	var prey := prey_of(focus)
	return prey.global_position - focus.global_position if prey else _motion


## How far down and up the camera may look at the followed jet.
func _rise() -> Vector2:
	var prey := prey_of(focus)
	return STRIKE_RISE if prey and not prey.is_aircraft else RISE


func _wanted_bearing(heading: Vector3) -> Vector2:
	var wanted := _angles(heading)
	var rise := _rise()
	wanted.y = clampf(wanted.y + UNDERCUT, rise.x, rise.y)
	return wanted


func _film(delta: float) -> void:
	_glide = minf(_glide + delta / _glide_time, 1.0)
	if not _is_lost():
		var heading := _heading_to_prey()
		var wanted := _wanted_bearing(heading)
		# A target passing close by would whip the camera around.
		var ease := delta * smoothstep(40.0, 220.0, heading.length()) * smoothstep(0.5, 1.0, _glide)
		_bearing.x += clampf(wrapf(wanted.x - _bearing.x, -PI, PI) * 1.6, -SWING.x, SWING.x) * ease
		_bearing.y += clampf((wanted.y - _bearing.y) * 1.6, -SWING.y, SWING.y) * ease

	var goal := _above_ground(_anchor - _direction(_bearing) * DISTANCE)
	_from += _from_motion * delta
	_from_motion *= exp(-0.5 * delta)
	_last_position = camera.position
	camera.position = _above_ground(_from.lerp(goal, _smoother(_glide)))

	var look := _angles(_anchor - camera.position)
	if not _is_lost() and prey_of(focus):
		var prey_look := _angles(prey_of(focus).global_position - camera.position)
		var lean := Vector2(wrapf(prey_look.x - look.x, -PI, PI), prey_look.y - look.y)
		# Lean toward a target near the jet in the picture, and let go of one far to the side.
		look += (lean * LEAN).limit_length(deg_to_rad(FOV) * 0.26) * (1.0 - smoothstep(0.7, 1.6, lean.length()))
	var turned := _smoother(minf(_glide * EARLY_TURN, 1.0))
	look = Vector2(_from_view.x + wrapf(look.x - _from_view.x, -PI, PI) * turned, lerpf(_from_view.y, look.y, turned))
	# Even out what the limits above leave uneven.
	var follow := 1.0 - exp(-9.0 * delta) if delta > 0.0 else 1.0
	var turn := Vector2(wrapf(look.x - _view.x, -PI, PI), look.y - _view.y) * follow
	_view += turn.limit_length(FASTEST_TURN * delta) if delta > 0.0 else turn

	var shape := get_viewport().get_visible_rect().size
	var half_width := atan(tan(deg_to_rad(camera.fov * 0.5)) * shape.x / maxf(shape.y, 1.0))
	camera.basis = Basis.from_euler(Vector3(_view.y, _view.x + _shift * half_width / cos(_view.y), 0.0))


func _above_ground(at: Vector3) -> Vector3:
	at.y = maxf(at.y, maxf(terrain.clearance_height(at.x, at.z), 0.0) + 8.0)
	return at


func _smoother(x: float) -> float:
	return x * x * x * (x * (x * 6.0 - 15.0) + 10.0)
