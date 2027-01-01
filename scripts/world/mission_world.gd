extends "res://scripts/world/flight_world.gd"
## Runs one mission as an ordered list of phases. Each mission extends this script.
##
## _phases() maps phase names to the functions that start them. Such a function sets up
## everything its phase needs, because a checkpoint or --phase can enter it directly:
## where the player starts, objectives, units and triggers. A trigger then calls
## next_phase(). Finishing the last phase completes the mission.

signal phase_started(phase_name: String)
signal mission_ended(won: bool)

enum State { RUNNING, COMPLETE, FAILED }
enum Failure { PLAYER_LOST, UNIT_LOST, TIME_EXPIRED, LEFT_AREA }

const TRIGGER := preload("res://scripts/missions/trigger.gd")
const OBJECTIVE := preload("res://scripts/missions/objective.gd")
const RADIO := preload("res://scripts/missions/radio.gd")
const SUBTITLES := preload("res://scripts/ui/subtitles.gd")
const CUTSCENE := preload("res://scripts/missions/cutscene.gd")
const REPORT := preload("res://scripts/ui/mission_report.gd")
const Skill := preload("res://scripts/ai/enemy_pilot.gd").Difficulty
const FAILURES := {
	Failure.PLAYER_LOST: "YOUR AIRCRAFT WAS LOST",
	Failure.UNIT_LOST: "A PROTECTED UNIT WAS LOST",
	Failure.TIME_EXPIRED: "TIME EXPIRED",
	Failure.LEFT_AREA: "YOU LEFT THE MISSION AREA",
}
const AREA_GRACE := 15.0 # Seconds allowed beyond the edge of the map.
const REPORT_DELAY := 3.0 # Lets the last kill or crash play out.
const WING_GAP := 500.0 # Between the four-ship wings of a larger squadron.

@export var mission_id: String

var state := State.RUNNING
var phase := ""
var phase_time := 0.0
var elapsed := 0.0
var failure_text := ""
var objectives: Array[OBJECTIVE] = []
var triggers: Array[TRIGGER] = []
var report: REPORT
var radio := RADIO.new()
var cutscene: CUTSCENE # The one playing, if any.
var _units := {} # Named jets and surface units, which may be gone.
var _direct := true # The current phase was not reached from the one before.
var _time_left := INF
var _outside := 0.0
var _report_in := REPORT_DELAY


func _phases() -> Dictionary:
	return {}


## Everything said on the radio, by ID. See radio.gd for the fields.
func _lines() -> Dictionary:
	return {}


func _build_ui() -> void:
	mode_name = Campaign.get_mission(mission_id).get("title", mode_name)
	super()
	pause_menu.in_mission = true
	var subtitles := SUBTITLES.new()
	add_child(subtitles)
	add_child(radio)
	radio.line_changed.connect(subtitles.show_line)
	var layer := CanvasLayer.new()
	layer.layer = 31 # Above the pause menu.
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(layer)
	report = REPORT.new()
	layer.add_child(report)


func _start_mode() -> void:
	jet.respawns = false
	jet.crashed.connect(func(_position, _impact): fail(Failure.PLAYER_LOST))
	aircraft_lost.connect(_on_aircraft_lost)
	surface_lost.connect(_on_surface_lost)
	var names := _phases().keys()
	var first: String = names[0]
	var saved: Dictionary = Campaign.checkpoint
	if saved.get("mission", "") == mission_id:
		if names.has(saved.phase):
			first = saved.phase
			Global.score = saved.score
			elapsed = saved.time
			for data: Dictionary in saved.objectives:
				objectives.append(OBJECTIVE.restore(data))
		else:
			push_error("Mission '%s' has no phase '%s'. Available: %s" % [mission_id, saved.phase, ", ".join(names)])
			Campaign.clear_checkpoint()
	enter_phase(first)


# --- Flow ---

func enter_phase(phase_name: String) -> void:
	if state != State.RUNNING:
		return
	_end_phase()
	phase = phase_name
	phase_time = 0.0
	_phases()[phase_name].call()
	_direct = false
	phase_started.emit(phase_name)


func next_phase() -> void:
	var names := _phases().keys()
	var index := names.find(phase) + 1
	if index < names.size():
		enter_phase(names[index])
	else:
		_finish(State.COMPLETE)


func fail(reason: Failure, detail := "") -> void:
	if state != State.RUNNING:
		return
	failure_text = detail if detail else FAILURES[reason]
	_finish(State.FAILED)


## Retrying returns to the start of this phase. Call it first in the phase's function.
## Aircraft are not stored, so the phase places them again.
func save_checkpoint() -> void:
	Campaign.checkpoint = {"mission": mission_id, "phase": phase, "score": Global.score, "time": elapsed,
		"objectives": objectives.map(func(objective): return objective.save())}
	if not _direct:
		hud.show_message("CHECKPOINT", 2.0)


func _end_phase() -> void:
	if cutscene:
		cutscene.stop()
	for trigger in triggers:
		trigger.stop()
	triggers.clear()
	_time_left = INF
	hud.guarded.clear()
	mark()
	for objective in objectives:
		objective.listed = objective.state == OBJECTIVE.State.ACTIVE


func _finish(result: State) -> void:
	if state != State.RUNNING:
		return
	_end_phase()
	state = result
	for objective in objectives:
		if objective.state == OBJECTIVE.State.ACTIVE:
			# Whatever was not needed for the win was missed.
			objective.state = OBJECTIVE.State.COMPLETE if result == State.COMPLETE and not objective.optional else OBJECTIVE.State.FAILED
	hud.time_left = INF
	hud.area_time = INF
	pause_menu.locked = true
	if not jet.dead:
		jet.invulnerable = INF
	if result == State.COMPLETE:
		Campaign.complete(mission_id, Global.score, elapsed)
		hud.show_message("MISSION COMPLETE", REPORT_DELAY + 1.0)
	else:
		hud.show_message("MISSION FAILED\n" + failure_text, REPORT_DELAY + 1.0)
	mission_ended.emit(result == State.COMPLETE)


func _physics_process(delta: float) -> void:
	if state != State.RUNNING:
		_report_in -= delta
		if _report_in <= 0.0 and not report.visible:
			get_tree().paused = true
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			report.open(self)
		return
	phase_time += delta
	# A callback may end the phase, which stops the rest of its triggers.
	for trigger: TRIGGER in triggers.duplicate():
		trigger.poll()
	if state != State.RUNNING:
		return
	triggers = triggers.filter(func(trigger): return trigger.active)
	hud.objectives = objectives.filter(func(objective): return objective.listed)
	if cutscene:
		return # The clocks wait.
	elapsed += delta
	_time_left -= delta
	_outside = _outside + delta if jet.out_of_bounds else 0.0
	hud.time_left = _time_left
	hud.area_time = AREA_GRACE - _outside if jet.out_of_bounds else INF
	if _time_left <= 0.0:
		fail(Failure.TIME_EXPIRED)
	elif _outside >= AREA_GRACE:
		fail(Failure.LEFT_AREA)


func _on_aircraft_lost(aircraft: CharacterBody3D, shot_down: bool) -> void:
	# The mission's own messages come first.
	if state != State.RUNNING or hud.message_time > 0.0:
		return
	if aircraft.is_enemy:
		hud.show_message("BANDIT DOWN  +500" if shot_down else "BANDIT CRASHED", 1.5)
	else:
		hud.show_message("ALLY LOST", 2.0)


func _on_surface_lost(target: SURFACE_UNIT) -> void:
	if state != State.RUNNING or hud.message_time > 0.0:
		return
	if target.is_enemy:
		hud.show_message("%s DESTROYED  +%d" % [target.short_name, target.spec.score], 1.5)
	else:
		hud.show_message("%s LOST" % target.short_name, 2.0)


# --- Objectives ---

## Adding an objective that already exists keeps its state, so every phase can list the
## ones it depends on.
func add_objective(id: String, text: String, optional := false) -> void:
	var objective := _objective(id)
	if objective == null:
		objective = OBJECTIVE.new()
		objective.id = id
		objective.text = text
		objective.optional = optional
		objectives.append(objective)
	objective.listed = true


func complete_objective(id: String) -> void:
	_settle(id, OBJECTIVE.State.COMPLETE)


## Only marks the objective. Call fail() to end the mission.
func fail_objective(id: String) -> void:
	_settle(id, OBJECTIVE.State.FAILED)


func is_open(id: String) -> bool:
	var objective := _objective(id)
	return objective != null and objective.state == OBJECTIVE.State.ACTIVE


func has_failed(id: String) -> bool:
	var objective := _objective(id)
	return objective != null and objective.state == OBJECTIVE.State.FAILED


func _settle(id: String, result: OBJECTIVE.State) -> void:
	if is_open(id):
		_objective(id).state = result
		if result == OBJECTIVE.State.COMPLETE:
			AudioBank.play_ui("ring", 0.03, -4.0)


func _objective(id: String) -> OBJECTIVE:
	for objective in objectives:
		if objective.id == id:
			return objective
	return null


# --- Mood ---

## Fade to another color grading and exposure, or back to the mission's own without one. A phase
## that is entered directly starts with it. Looks do not survive a retry, so every phase that
## needs one calls this, as with units.
func change_look(new_look: LOOK = null, seconds := 3.0) -> void:
	set_look(new_look, 0.0 if _direct else seconds)


# --- Units ---

## Place the player, but only when this phase is entered directly.
func start_player(position: Vector3, heading := 0.0) -> void:
	if not _direct:
		return
	jet.spawn_transform = Transform3D(Basis(Vector3.UP, -deg_to_rad(heading)), position)
	jet.respawn()


## A jet known by name, which stays complete at any distance. One that is still flying is
## returned as it is, with the orders it had.
func add_unit(id: String, skill: Skill, aircraft: String, pose: Transform3D, hostile := false) -> CharacterBody3D:
	if unit(id) == null:
		_units[id] = _spawn_ai(skill, aircraft, pose, hostile, true)
	return _units[id]


## A building, vehicle or ship known by name. See surface_catalog.gd for the kinds.
func add_surface(id: String, kind: String, position: Vector3, compass := 0.0, hostile := true) -> SURFACE_UNIT:
	if unit(id) == null:
		_units[id] = _spawn_surface(kind, position, compass, hostile)
	return _units[id]


## The named unit, or null once it is lost. Use this in callbacks instead of keeping the unit.
func unit(id: String) -> Node3D:
	var found: Variant = _units.get(id)
	return found if is_instance_valid(found) and found.alive else null


## A position relative to the player, on the same course.
func beside_player(offset: Vector3) -> Transform3D:
	return jet.global_transform.orthonormalized().translated_local(offset)


## A squadron in wings of four, headed for a point. It starts well clear of the ground.
func add_squadron(count: int, skill: Skill, aircraft: String, position: Vector3, aim: Vector3, hostile := true) -> Array[CharacterBody3D]:
	var squadron: Array[CharacterBody3D] = []
	var leader := Vector2(position.x, position.z)
	var back := (leader - Vector2(aim.x, aim.z)).normalized()
	while squadron.size() < count:
		for pose in _wing_poses(leader, count - squadron.size(), aim, position.y):
			squadron.append(_spawn_ai(skill, aircraft, pose, hostile))
		leader += back * WING_GAP
	return squadron


# --- Story ---

## Queue a radio line. Wait for its end with on_signal(say("id").finished, ...).
func say(id: String) -> RADIO.Line:
	return radio.say(id, _lines()[id])


## Starts with the next step. The mission's clocks wait, but triggers and on_timer() go on,
## so they can time events to the scene. It ends early if the phase does.
func play_cutscene(scene: CUTSCENE) -> CUTSCENE:
	if cutscene:
		cutscene.stop()
	cutscene = scene
	scene.world = self
	add_child(scene)
	return scene


# --- Triggers. All of them end with the phase. ---

## The player is within a horizontal distance of a point, at any height.
func on_area(center: Vector3, radius: float, callback: Callable) -> TRIGGER:
	return _add_trigger(func(): return Vector2(jet.global_position.x - center.x, jet.global_position.z - center.z).length() < radius, callback)


## A unit is within a distance of a point.
func on_reached(who: Node3D, point: Vector3, radius: float, callback: Callable) -> TRIGGER:
	var held := [who] # A lambda may not hold a jet directly, since the jet can be freed.
	return _add_trigger(func(): return _alive(held[0]) and held[0].current_position().distance_to(point) < radius, callback)


## Some time after now. If it repeats, it fires at that interval.
func on_timer(seconds: float, callback: Callable) -> TRIGGER:
	var due := [phase_time + seconds]
	return _add_trigger(func():
		if phase_time < due[0]:
			return false
		due[0] += seconds
		return true, callback)


## Every unit in a group is gone, or all but "left" of them.
func on_destroyed(group: Array, callback: Callable, left := 0) -> TRIGGER:
	var held := group.duplicate()
	return _add_trigger(func(): return held.filter(_alive).size() <= left, callback)


## A unit is still there with less than this share of its hull. One that dies in a single
## blow never gets here, so watch for its loss too.
func on_health_below(who: Node3D, share: float, callback: Callable) -> TRIGGER:
	var held := [who]
	return _add_trigger(func(): return _alive(held[0]) and held[0].health < held[0].max_health * share, callback)


## Any other signal, such as the end of a radio line.
func on_signal(source: Signal, callback: Callable) -> TRIGGER:
	var trigger := _add_trigger(Callable(), callback)
	trigger.listen(source)
	return trigger


func _add_trigger(condition: Callable, callback: Callable) -> TRIGGER:
	var trigger := TRIGGER.new(condition)
	trigger.fired.connect(callback)
	triggers.append(trigger)
	return trigger


static func _alive(who: Variant) -> bool:
	return is_instance_valid(who) and who.alive


# --- Conditions of the current phase ---

## Losing this unit fails the mission. The HUD shows its name and hull.
func protect(who: Node3D, title: String) -> void:
	hud.guard(who, title.trim_prefix("the ").to_upper())
	on_destroyed([who], func(): fail(Failure.UNIT_LOST, title.to_upper() + " WAS LOST"))


func limit_time(seconds: float) -> void:
	_time_left = seconds


## Show a point on the HUD and radar, or nothing.
func mark(point: Variant = null, title := "") -> void:
	hud.waypoint = point
	hud.waypoint_title = title
