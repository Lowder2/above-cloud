extends Node
## How the player comes back to an airport in Endless Warfare: the request by radio, the clearance,
## the landing gear, the touchdown, the choice of service at the base, and the way back into the air.
##
## The world calls step() in every physics step.

enum State {
	NONE,
	WAITING, # Asked, and the only runway is in use.
	CLEARED,
	ROLLING, # Touched down. The view fades out.
	PARKED, # Choosing what to do.
	WORKING, # Behind the dark screen, until the work is done and the runway is free.
	READY, # On the runway, waiting for the throttle.
	DEPARTING, # In the air again, until the gear comes up by itself.
}

const PLAN := preload("res://scripts/warfare/airfield_plan.gd")
const SCREEN := preload("res://scripts/ui/service_screen.gd")
const CATALOG := preload("res://scripts/player/aircraft_catalog.gd")
const RADIO := preload("res://scripts/missions/radio.gd")
const FIGHT_CAMERA := preload("res://scripts/warfare/fight_camera.gd")

const GEAR_RANGE := 8000.0 # Of the airport, to lower the gear.
const LOST_RANGE := 13000.0 # Whoever flies this far away with the gear down has changed their mind.
const CLEARANCE_TIME := 240.0 # Seconds to get the gear down.
const RUNWAY_MARGIN := 10.0 # Metres beside the runway that still count.
const TOUCH_HEIGHT := 1.0
const HARDEST := 30.0 # Metres per second downward.
const LEVEL := 0.82 # Cosine of the steepest bank.
const ALONG := 0.86 # And of the angle to the runway. Either direction will do.
## The cockpit asks for the gear this close to the field and this low over it, and warns of a descent
## that is nearly too hard, and of one that will miss the runway, this many seconds before the ground.
const GEAR_CHECK := Vector2(4500.0, 500.0)
const SINK_WARNING := 22.0
const LAST_CHANCE := 4.0
const FADE_WAIT := 0.8 # Seconds on the runway before the view fades.
const FADE := 0.9
const WORK_TIME := 2.2
const CUT := 0.35 # Seconds to fade to the fight that the player watches during a wait, and back.
## The gear comes up by itself this many seconds after the take-off, once the jet is this much faster
## than it has to be without its flaps, and at the latest after the second time.
const GEAR_UP := Vector2(1.8, 7.0)
const SAFE_SPEED := 1.15
const ORBIT := Vector3(0.9, 4.2, 19.0) # Angle at the start, height and distance of the camera.
## The hint about the radio shows this long, and again after a while, if the jet needs service.
const HINT_TIME := 9.0
const HINT_GAP := 50.0
const FIRST_HINT := 30.0 # This one comes in any case, so that the player knows of the radio.
const WORN := 0.6 # Share of the hull or stock that is worth a hint.


## Straight on along the runway, slower and slower.
class RollOut:
	var jet: CharacterBody3D
	var course: Vector3
	var height: float

	func drive(delta: float) -> void:
		jet.throttle = 0.1
		jet.afterburner_level = 0.0
		jet.speed = move_toward(jet.speed, 34.0, 18.0 * delta)
		jet.velocity = course * jet.speed
		jet.global_basis = jet.global_basis.slerp(Basis.looking_at(course), 1.0 - exp(-4.0 * delta)).orthonormalized()
		jet.global_position += jet.velocity * delta
		jet.global_position.y = move_toward(jet.global_position.y, height, 6.0 * delta)


class Parked:
	var jet: CharacterBody3D

	func drive(_delta: float) -> void:
		jet.throttle = 0.0
		jet.afterburner_level = 0.0
		jet.speed = 0.0
		jet.velocity = Vector3.ZERO


## The player has the throttle and lifts off by pulling, or at the latest before the end.
class TakeOff:
	var jet: CharacterBody3D
	var course: Vector3
	var start: Vector3
	var lift_speed: float
	var room: float # Metres of runway.
	var airborne := false

	func drive(delta: float) -> void:
		jet._read_controls(delta)
		var pull: float = jet._pitch_cmd
		var thrust: float = jet._thrust
		var brake: float = jet._brake
		jet._let_go()
		jet._thrust = thrust
		jet._handle_throttle(delta)
		var gone := jet.global_position.distance_to(start)
		if gone > room * 0.5 and jet.speed > 5.0:
			thrust = 1.0 # Too late to stop.
		if thrust > 0.05:
			jet.speed += clampf(jet._accel_rate * 0.62, 12.0, 24.0) * thrust * delta
		else:
			jet.speed = move_toward(jet.speed, 0.0, (3.0 + 12.0 * brake) * delta)
		jet.velocity = course * jet.speed
		jet.global_position += jet.velocity * delta
		if jet.speed >= lift_speed and (pull > 0.25 or jet.speed > lift_speed * 1.3 or gone > room * 0.8):
			airborne = true


var world: Node3D
var jet: CharacterBody3D
var state := State.NONE
var airport: Node3D
var runway := -1
var time := 0.0 # Seconds in this state.
## Which end the player lands from: 1 for the usual one and -1 for the other.
var side := 1.0
## Shown in small letters while there is a reason to call the tower.
var hint := ""
var screen := SCREEN.new()

var _camera := Camera3D.new()
var _watch := FIGHT_CAMERA.new()
var _watching := false
var _hint_left := 0.0
var _hint_in := FIRST_HINT
var _introduced := false
var _gear_was_down := false
var _loading := "" # Model file of an aircraft that the player is looking at.
var _wanted := ""
var _special := 0
var _angle := 0.0


func _init(owner_world: Node3D) -> void:
	world = owner_world
	jet = owner_world.jet


func _ready() -> void:
	add_child(screen)
	screen.chosen.connect(_on_chosen)
	screen.looked_at.connect(_look_at_aircraft)
	_camera.far = 400000.0
	_camera.near = 0.2
	_camera.fov = 48.0
	add_child(_camera)
	_watch.far = _camera.far
	_watch.near = _camera.near
	_watch.battle = world.battle
	add_child(_watch)
	world.pause_menu.resumed.connect(func():
		if state == State.PARKED:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			screen.take_focus())


func _unhandled_input(event: InputEvent) -> void:
	if not _watching:
		return
	if event is InputEventMouseMotion:
		_watch.look(event.relative)
	elif event.is_action_pressed("target_cam"):
		_watch.next()


## Whether the jet is on the ground or about to leave it, where the player cannot do anything else.
func is_busy() -> bool:
	return state in [State.ROLLING, State.PARKED, State.WORKING, State.READY]


## Whether the player is on the way down.
func is_landing() -> bool:
	return state in [State.WAITING, State.CLEARED]


func _enter(next: State) -> void:
	state = next
	time = 0.0


func _tower(id: String, text: String) -> void:
	var from: String = "%s TOWER" % airport.sector.title if airport and airport.sector else "OVERWATCH"
	world.radio.say("tower_" + id, {"from": from, "text": text, "side": RADIO.Side.COMMAND, "priority": RADIO.Priority.URGENT})


# --- On the radio ---

## Ask the nearest airport for a runway, or call it off.
func request() -> void:
	if is_landing():
		cancel("Understood, landing cancelled. Call again when you need us.")
		return
	if is_busy() or jet.dead:
		return
	if airport:
		airport.release(jet)
	airport = world.front.nearest_airport(false, jet.global_position)
	if airport == null:
		_tower("none", "No airfield is open right now. Stay in the air and try again later.")
		return
	_enter(State.WAITING)
	_hint_left = 0.0
	if not _ask():
		_tower("wait", "Our runway is in use. Hold near the field, we will call you.")
		world.hud.show_message("RUNWAY IN USE\nSTAND BY", 3.0)


func _ask() -> bool:
	runway = airport.claim_for_player()
	if runway < 0:
		return false
	_enter(State.CLEARED)
	_gear_was_down = jet.gear_down
	_tower("clear", "You are cleared to land on runway %d. Gear down near the field, at 800 or less." % (runway + 1))
	world.hud.show_message("CLEARED TO LAND\nRUNWAY %d, %s" % [runway + 1, airport.title], 4.0)
	return true


func cancel(reason: String) -> void:
	_tower("cancel", reason)
	world.hud.show_message("LANDING CANCELLED", 2.5)
	_let_go()


## The tower forgets about the player. The gear comes up too, since it would only slow the jet down.
func _let_go() -> void:
	if not jet.dead:
		jet.set_gear(false)
	if is_instance_valid(airport):
		airport.release(jet)
	airport = null
	runway = -1
	_enter(State.NONE)


# --- The gear ---

## Returns why it did not move, or nothing.
func toggle_gear() -> String:
	if is_busy() or jet.dead:
		return ""
	if jet.gear_down:
		jet.set_gear(false)
		if state == State.CLEARED:
			cancel("You have raised your gear. Your clearance is cancelled, request landing again.")
		elif state == State.DEPARTING:
			_let_go()
		return ""
	var refusal := gear_refusal(true)
	if refusal:
		AudioBank.play_ui("beep", 0.0, -8.0)
		world.hud.show_message(refusal, 2.5)
	else:
		jet.set_gear(true)
		_gear_was_down = true
	return refusal


## Why the gear has to stay up for now, or nothing.
func gear_refusal(announce := false) -> String:
	if state != State.CLEARED:
		if announce:
			world.hud.cockpit_feedback.post("gear_locked")
		return "GEAR LOCKED\nREQUEST LANDING FIRST"
	if jet.global_position.distance_to(airport.global_position) > GEAR_RANGE:
		if announce:
			world.hud.cockpit_feedback.post("gear_locked")
		return "GEAR LOCKED\nTOO FAR FROM THE AIRFIELD"
	if jet.speed > jet.GEAR_SPEED + 0.5:
		if announce:
			world.hud.cockpit_feedback.post("reduce_speed")
		return "GEAR LOCKED\nSLOW DOWN TO 800 KM/H"
	return ""


# --- Steps ---

func step(delta: float) -> void:
	time += delta
	if jet.dead:
		if state != State.NONE:
			reset()
		return
	_consider_hint(delta)
	if is_landing() and not world.front.running: # The operation is over.
		_let_go()
	match state:
		State.WAITING:
			if _is_closed():
				world.hud.cockpit_feedback.post("wave_off")
				cancel("The enemy is at the field. We are closed, land somewhere else.")
			else:
				_ask()
		State.CLEARED:
			_come_in()
		State.ROLLING:
			screen.darkness = clampf((time - FADE_WAIT) / FADE, 0.0, 1.0)
			if time > FADE_WAIT + FADE + 0.15:
				_park()
		State.PARKED:
			screen.darkness = clampf(1.0 - time / FADE, 0.0, 1.0)
			_show_around(delta)
		State.WORKING:
			_work(delta)
		State.READY:
			screen.darkness = clampf(1.0 - (time - 0.15) / FADE, 0.0, 1.0)
			if jet.run.airborne:
				_lift_off()
		State.DEPARTING:
			var safe: bool = jet.speed > jet.aircraft_spec.flight_profile.stall_speed * SAFE_SPEED
			if (time > GEAR_UP.x and safe) or time > GEAR_UP.y:
				_let_go()


func _is_closed() -> bool:
	return not airport.is_open() or airport.is_enemy


func _come_in() -> void:
	var here: Vector3 = airport.to_local(jet.global_position)
	if absf(here.z) > PLAN.RUNWAY_END * 0.6:
		side = signf(here.z)
	var distance: float = here.length()
	_warn(here)
	if _is_closed():
		world.hud.cockpit_feedback.post("wave_off")
		cancel("The enemy is at the field. Break off and land somewhere else.")
	elif time > CLEARANCE_TIME and not jet.gear_down:
		cancel("You did not show up, so we need the runway back. Call again when you are close.")
	elif jet.gear_down and distance > LOST_RANGE:
		cancel("You are leaving the field. Your clearance is cancelled.")
	elif jet.gear_down and _touches(here):
		_touch_down()


## What the cockpit says on the way down.
func _warn(here: Vector3) -> void:
	var voice: Node = world.hud.cockpit_feedback
	var way: Vector3 = jet.velocity * airport.global_basis
	if not jet.gear_down:
		if here.length() < GEAR_CHECK.x and here.y < GEAR_CHECK.y and here.z * way.z < 0.0 and _is_along():
			voice.post("check_gear")
		return
	if way.y > -1.0 or here.y > GEAR_CHECK.y or here.length() > GEAR_CHECK.x:
		return
	var left: float = (here.y + jet.model.wheel_height()) / -way.y
	var spot := here + way * left
	if left < LAST_CHANCE and not (_is_over_runway(spot.x) and absf(spot.z) < PLAN.TAXIWAY_END and _is_along() and _is_level()):
		voice.post("wave_off")
	elif way.y < -SINK_WARNING and left < LAST_CHANCE * 2.0:
		voice.post("sink_rate")


func _is_over_runway(x: float) -> bool:
	for i: int in airport.runways:
		if absf(x - PLAN.runway_x(airport.runways, i)) < PLAN.RUNWAY_HALF + RUNWAY_MARGIN:
			return true
	return false


func _is_along() -> bool:
	var heading: Vector3 = (-jet.global_basis.z * Vector3(1.0, 0.0, 1.0)).normalized()
	return absf(heading.dot(airport.global_basis.z)) > ALONG


func _is_level() -> bool:
	return jet.global_basis.y.y > LEVEL


## Whether the wheels meet a runway in a way they can take.
func _touches(here: Vector3) -> bool:
	if here.y + jet.model.wheel_height() > TOUCH_HEIGHT or here.y < 0.0 or absf(here.z) > PLAN.TAXIWAY_END:
		return false
	return _is_over_runway(here.x) and -jet.velocity.y < HARDEST and _is_level() and _is_along()


func _touch_down() -> void:
	_enter(State.ROLLING)
	var roll := RollOut.new()
	roll.jet = jet
	roll.course = airport.global_basis.z * signf(-jet.global_basis.z.dot(airport.global_basis.z))
	roll.height = airport.global_position.y - jet.model.wheel_height()
	jet.run = roll
	jet.invulnerable = INF
	jet.add_camera_shake(0.5)
	Settings.rumble(0.5, 0.3, 0.25)
	AudioBank.play_ui("touchdown", 0.04, -2.0)
	world.hud.area_map.hide()
	_tower("down", "Touchdown. Welcome back. The crew is waiting for you.")


func _place(at: Vector3, yaw: float) -> void:
	jet.global_transform = airport.global_transform * Transform3D(Basis(Vector3.UP, yaw), at - Vector3.UP * jet.model.wheel_height())
	jet.speed = 0.0
	jet.velocity = Vector3.ZERO


func _park() -> void:
	_enter(State.PARKED)
	airport.release(jet) # Others may use the runway meanwhile.
	var still := Parked.new()
	still.jet = jet
	jet.run = still
	_place(PLAN.STAND + Vector3(PLAN.first_runway(airport.runways), 0.0, 0.0), -PI * 0.5)
	jet.model.clear_trails()
	_angle = ORBIT.x
	_show_around(0.0)
	_camera.make_current()
	_settle_view()
	world.hud.hide()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	screen.open(airport.title, jet)


## The view has jumped.
func _settle_view() -> void:
	world.clouds.forget_history()
	world.grading.settle()


func _show_around(delta: float) -> void:
	_angle += delta * 0.07
	var size: float = jet.aircraft_spec.chase_distance / 16.5
	var middle: Vector3 = jet.global_position + Vector3.UP * 0.6
	_camera.global_position = middle + (jet.global_basis * Basis(Vector3.UP, PI + _angle)) * Vector3(0.0, 0.0, ORBIT.z * size) + Vector3.UP * (ORBIT.y - 0.6)
	# The jet stands right of the middle, beside the menu.
	_camera.look_at(middle)
	_camera.rotate_object_local(Vector3.UP, 0.17)
	if _loading and ResourceLoader.load_threaded_get_status(_loading) != ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		var loaded := _loading
		ResourceLoader.load_threaded_get(_loading)
		_loading = ""
		if CATALOG.get_by_id(_wanted).model_path == loaded:
			_change_to(_wanted)
		else: # The player has moved on to another one meanwhile.
			_look_at_aircraft(_wanted)


## Roll another aircraft onto the stand. Its model loads in the background.
func _look_at_aircraft(id: String) -> void:
	_wanted = id
	if _loading.is_empty():
		_loading = CATALOG.get_by_id(id).model_path
		ResourceLoader.load_threaded_request(_loading)


func _change_to(id: String) -> void:
	if jet.aircraft_spec.id != id:
		jet.change_aircraft(id)
		_place(PLAN.STAND + Vector3(PLAN.first_runway(airport.runways), 0.0, 0.0), -PI * 0.5)


func _on_chosen(aircraft_id: String, special: int) -> void:
	if state != State.PARKED:
		return
	_wanted = aircraft_id
	_special = special
	_enter(State.WORKING)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _work(delta: float) -> void:
	if _watching:
		_wait_for_runway(delta)
		return
	screen.darkness = clampf(time / FADE, 0.0, 1.0)
	var done := (time - FADE) / WORK_TIME
	if done < 0.0:
		_show_around(0.0)
		return
	if _wanted:
		if _loading:
			ResourceLoader.load_threaded_get(_loading)
			_loading = ""
		_change_to(_wanted)
		_wanted = ""
		Settings.selected_aircraft = jet.aircraft_spec.id
		Settings._save_settings()
		jet.special_selected = false
		jet.special.mount_rules(CATALOG.specials(jet.aircraft_spec)[_special])
		jet.repair_and_rearm()
		screen.close()
	if done < 1.0:
		screen.show_work("REPAIRING AND REARMING", done)
		return
	runway = airport.claim_for_player()
	if runway < 0:
		_watching = true
		screen.show_work("", 0.0)
		screen.show_wait(true)
		_watch.start(airport.to_global(PLAN.STAND + Vector3(PLAN.first_runway(airport.runways), 0.0, 0.0)))
		_settle_view()
		return
	_line_up()


## Another jet is on the runway. The player watches the fight nearby until it is free.
func _wait_for_runway(delta: float) -> void:
	_watch.step(delta)
	if runway < 0:
		runway = airport.claim_for_player()
	screen.darkness = move_toward(screen.darkness, 0.0 if runway < 0 else 1.0, delta / CUT)
	if runway >= 0 and screen.darkness == 1.0:
		_stop_watching()
		_line_up()


func _stop_watching() -> void:
	_watching = false
	_watch.stop()
	screen.show_wait(false)


func _line_up() -> void:
	_enter(State.READY)
	screen.show_work("", 0.0)
	_place(Vector3(PLAN.runway_x(airport.runways, runway), 0.0, PLAN.LINE_UP), 0.0)
	jet.throttle = 0.0
	jet.model.clear_trails()
	var roll := TakeOff.new()
	roll.jet = jet
	roll.course = -airport.global_basis.z
	roll.start = jet.global_position
	roll.room = PLAN.LINE_UP + PLAN.RUNWAY_END
	roll.lift_speed = jet.aircraft_spec.flight_profile.stall_speed * 1.06
	jet.run = roll
	var rig: Camera3D = jet.get_node("CameraRig")
	rig.make_current()
	rig.snap_to_jet()
	_settle_view()
	world.hud.show()
	_tower("go", "You are good as new. Runway %d is yours, take off when ready." % (runway + 1))


func _lift_off() -> void:
	jet.run = null
	jet.invulnerable = 4.0
	jet.global_basis = Basis.looking_at(-airport.global_basis.z + Vector3.UP * 0.13)
	jet.global_position.y += 0.5
	jet._gun_safe = true
	_enter(State.DEPARTING)


## Forget everything, wherever the player is. The world puts the jet back into the air.
func reset() -> void:
	if is_busy():
		jet.run = null
		jet.invulnerable = 0.0
		_stop_watching()
		screen.close()
		screen.show_work("", 0.0)
		screen.darkness = 0.0
		world.hud.show()
		jet.get_node("CameraRig").make_current()
	_wanted = ""
	_let_go()


# --- What the HUD shows ---

## The place to touch down, on the side that the player comes from.
func aim_point() -> Vector3:
	return airport.to_global(Vector3(PLAN.runway_x(airport.runways, maxi(runway, 0)), 0.0, PLAN.TOUCHDOWN * side))


## Points to fly through on the way down, farthest last.
func glide_path() -> PackedVector3Array:
	var points := PackedVector3Array()
	var x := PLAN.runway_x(airport.runways, maxi(runway, 0))
	for i in range(1, 9):
		var before := i * 450.0
		points.append(airport.to_global(Vector3(x, before * PLAN.GLIDE, (PLAN.TOUCHDOWN + before) * side)))
	return points


func runway_outline() -> PackedVector3Array:
	var x := PLAN.runway_x(airport.runways, maxi(runway, 0))
	var points := PackedVector3Array()
	for corner: Vector2 in [Vector2(-1, 1), Vector2(1, 1), Vector2(1, -1), Vector2(-1, -1), Vector2(-1, 1)]:
		points.append(airport.to_global(Vector3(x + corner.x * PLAN.RUNWAY_HALF, 0.3, corner.y * PLAN.RUNWAY_END)))
	return points


func needs_service() -> bool:
	return jet.health < jet.max_health * WORN or jet.gun.ammo < jet.gun.rules.rounds * 0.25 or jet.special.ammo <= jet.special.rules.rounds * 0.25


func _consider_hint(delta: float) -> void:
	hint = ""
	if state != State.NONE:
		return
	_hint_in -= delta
	if _hint_in <= 0.0 and (needs_service() or not _introduced):
		_introduced = true
		_hint_in = HINT_GAP
		_hint_left = HINT_TIME
	_hint_left -= delta
	if _hint_left <= 0.0:
		return
	var near: Node3D = world.front.nearest_airport(false, jet.global_position)
	if near:
		hint = "%s   Radio: request landing at %s, %.0f km" % ["D-pad down" if Settings.active_pad >= 0 else "B", near.title.capitalize(),
			maxf(near.position.distance_to(jet.global_position) * 0.001, 1.0)]
