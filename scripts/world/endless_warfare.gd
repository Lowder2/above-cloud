extends "res://scripts/world/flight_world.gd"
## Two armies fight over the map while the player flies for one of them. This owns operations, the
## air wings, calls for support, the radio and the score. front.gd runs the war on the ground.
##
## To try one: godot --path . res://scenes/flight/endless_warfare.tscn -- --map=farmland --war-seed=7

const SETUP := preload("res://scripts/world/warfare_setup.gd")
const AIRCRAFT := preload("res://scripts/player/aircraft_catalog.gd")
const FRONT := preload("res://scripts/warfare/front.gd")
const AIR_WING := preload("res://scripts/warfare/air_wing.gd")
const SUPPORT := preload("res://scripts/warfare/support.gd")
const OVERLAY := preload("res://scripts/ui/war_overlay.gd")
const RADIO := preload("res://scripts/missions/radio.gd")
const LANDING := preload("res://scripts/warfare/landing.gd")
const RADIO_MENU := preload("res://scripts/ui/radio_menu.gd")
const SUBTITLES := preload("res://scripts/ui/subtitles.gd")

const INTERLUDE := 12.0 # Seconds between two operations.
const START_HEIGHT := 1100.0
const START_BEHIND := 2500.0 # Metres behind the headquarters.
const CAPTURE_SCORE := 1000
const VICTORY_SCORE := 5000

var setup: Dictionary
var front: FRONT
var wings := {} # By side: false for allied and true for enemy.
var support: SUPPORT
var overlay: OVERLAY
var landing: LANDING
var radio_menu: RADIO_MENU
var radio := RADIO.new()
var operation := 1
## Seconds until the next operation, while there is none.
var interlude := 0.0

var _map := ""
var _won := false


func _ready() -> void:
	_use_battleground(Settings.battlegrounds.warfare)
	day_minutes = BATTLEGROUND.day_minutes(Settings.battlegrounds.warfare)
	super()


func _start_mode() -> void:
	setup = SETUP.normalize(Settings.warfare_setup)
	for id: String in BATTLEGROUND.MAPS:
		if stage.resource_path == BATTLEGROUND.MAPS[id].stage:
			_map = id
	battle.prepare(SETUP.aircraft(setup))
	# The player can change to any of these at an airport.
	battle.stock(AIRCRAFT.get_all().map(func(spec): return spec.id).filter(AIRCRAFT.is_playable))
	front = FRONT.new()
	front.setup(self)
	add_child(front)
	for side: bool in [false, true]:
		wings[side] = AIR_WING.new(front, side)
		var delay := 0.0
		for flight: Array in SETUP.FLIGHTS[setup.air][side]:
			var ids := []
			for i: int in flight[2]:
				ids.append(flight[1])
			wings[side].add_flight(flight[0], ids, delay + (35.0 if flight[0] == "bomber" else 0.0))
			delay += 6.0
	support = SUPPORT.new(front)
	support.called.connect(_on_call)
	support.closed.connect(_on_call_closed)
	front.sector_captured.connect(_on_sector_captured)
	front.decided.connect(_on_decided)
	front.group_lost.connect(_on_group_lost)
	var subtitles := SUBTITLES.new()
	add_child(subtitles)
	add_child(radio)
	radio.line_changed.connect(subtitles.show_line)
	overlay = OVERLAY.new()
	overlay.world = self
	overlay.hud = hud
	hud.canvas.add_child(overlay)
	landing = LANDING.new(self)
	add_child(landing)
	radio_menu = RADIO_MENU.new()
	radio_menu.world = self
	radio_menu.hud = hud
	hud.canvas.add_child(radio_menu)
	_begin_operation()


func _begin_operation() -> void:
	var war_seed := randi()
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--war-seed="):
			war_seed = argument.trim_prefix("--war-seed=").to_int() + operation - 1
	front.begin(SETUP.rules(setup, operation, _map), war_seed)
	_place_player()
	hud.show_message("OPERATION %d\nTAKE THE ENEMY %s AT %s" % [operation, front.headquarters(true).TITLES[front.headquarters(true).kind], front.headquarters(true).title], 6.0)
	_say("command", "OVERWATCH", "Operation %d is under way. Our forces are moving on %s. Keep the sky clear and help them where you can." % [operation, _focus_name(false)], RADIO.Side.COMMAND)
	_update_status()


func _focus_name(hostile: bool) -> String:
	front.commanders[hostile].step(0.0) # So that it has one.
	for naval: bool in [false, true]:
		var sector: RefCounted = front.commanders[hostile].focus.get(naval)
		if sector:
			return sector.title.capitalize()
	return "the enemy"


## Over the own headquarters, headed for the enemy's.
func _place_player() -> void:
	var home: Vector2 = front.headquarters(false).at
	var far: Vector2 = front.headquarters(true).at
	var at := stage.within(home + (home - far).normalized() * START_BEHIND, SPAWN_MARGIN)
	var height: float = maxf(maxf(terrain.clearance_height(at.x, at.y), 0.0) + START_HEIGHT, jet.spawn_transform.origin.y)
	jet.spawn_transform = Transform3D(Basis.looking_at(Vector3(far.x - at.x, 0.0, far.y - at.y)), Vector3(at.x, height, at.y))
	if not jet.dead:
		jet.respawn()


func _physics_process(delta: float) -> void:
	landing.step(delta)
	if interlude > 0.0:
		interlude -= delta
		if interlude <= 0.0:
			if _won:
				operation += 1
			landing.reset()
			front.clear()
			_begin_operation()
		return
	for side: bool in [false, true]:
		wings[side].step(delta, wings[not side])
		wings[side].land_jets()
	support.step(delta)
	hud.waypoint = support.selected.at if support.selected else null
	hud.waypoint_title = "%s  %s" % [support.selected.caller, support.selected.title] if support.selected else ""
	if landing.is_landing():
		hud.waypoint = landing.aim_point()
		hud.waypoint_title = "RUNWAY %d  %s" % [landing.runway + 1, landing.airport.sector.title] if landing.runway >= 0 else "HOLD  %s" % landing.airport.sector.title
	elif landing.is_busy():
		hud.waypoint = null
	if Engine.get_physics_frames() % 30 == 0:
		_update_status()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("landing_gear"):
		landing.toggle_gear()
		return
	var on_map: bool = hud.area_map.visible and event is InputEventJoypadButton and event.is_action_pressed("target_cam")
	if on_map:
		jet.get_node("CameraRig").target_key_used = true
	if on_map or event.is_action_pressed("next_call"):
		support.next()
		AudioBank.play_ui("click", 0.04, -6.0)


## The player calls the own side, see radio_menu.gd.
func radio_call(call: String) -> void:
	match call:
		"land":
			landing.request()
		"cover":
			var flight: RefCounted = wings[false].ask_for_cover()
			if flight:
				_answer(flight.title, ["On our way. We will keep them off you.", "Copy, coming to you.", "Hang on, we have your back."].pick_random())
			else:
				_answer("OVERWATCH", "No fighters are available right now.")
		"attack":
			var target: Variant = jet.targeting.tracked
			if not is_instance_valid(target) or not target.alive:
				_answer("OVERWATCH", "We do not know your target. Select one first.")
				return
			var flight: RefCounted = wings[false].ask_to_attack(target)
			if flight:
				_answer(flight.title, ["Copy, going after your target.", "We see it. Engaging.", "Understood, it is as good as gone."].pick_random())
			else:
				_answer("OVERWATCH", "Nobody is free to attack right now.")


func _answer(from: String, text: String) -> void:
	radio.say("answer", {"from": from, "text": text, "side": RADIO.Side.ALLY, "priority": RADIO.Priority.URGENT})


## An aircraft for a visitor of an airport.
func visitor(hostile: bool) -> String:
	var ids := []
	for flight: Array in SETUP.FLIGHTS[setup.air][hostile]:
		if flight[0] != "bomber":
			ids.append(flight[1])
	return ids.pick_random()


func _update_status() -> void:
	hud.objective_status = "OPERATION %d   SECTORS %d : %d" % [operation, front.sectors_of(false).size(), front.sectors_of(true).size()]


# --- Events ---

## Like every jet, a ground unit only counts when it was destroyed from the air, by anyone.
func surface_unit_destroyed(unit: Node3D) -> void:
	_drop_contact(unit)
	if unit.is_enemy and unit.struck_from_air:
		Global.score += unit.spec.score
	surface_lost.emit(unit)


func flight_launched(flight: RefCounted, hostile: bool) -> void:
	if flight.role == "bomber" and not hostile:
		_say("bombers", flight.title, "Atlas flight inbound with a full load and two fighters beside us. Keep an eye on us.", RADIO.Side.ALLY)
	elif flight.role == "fighter" and flight.is_heavy():
		var rank: String = SETUP.PILOT.Skill.find_key(flight.skill).capitalize()
		if hostile:
			_say("enemy_aces", "OVERWATCH", "Enemy %ss are in the air. Stay sharp, they are the best their general can pay for." % rank, RADIO.Side.COMMAND)
		else:
			_say("own_aces", "OVERWATCH", "%s is in the air, flown by %ss. Good to have them with us." % [flight.title.capitalize(), rank], RADIO.Side.COMMAND)


## The general does not wait until a squadron is complete.
func flight_hurried(flight: RefCounted, hostile: bool) -> void:
	if not hostile:
		_say("hurry", "OVERWATCH", "%s, there is no time to form up. Move out with what you have!" % flight.title.capitalize(), RADIO.Side.COMMAND)


func _on_sector_captured(sector: RefCounted) -> void:
	_update_status()
	var name: String = sector.title.capitalize()
	if sector.is_enemy:
		hud.show_message("%s LOST" % sector.title, 3.0)
		_say("lost_%s" % sector.title, "OVERWATCH", "We have lost %s. The enemy holds it now." % name, RADIO.Side.COMMAND)
	else:
		Global.score += CAPTURE_SCORE
		hud.show_message("%s CAPTURED  +%d" % [sector.title, CAPTURE_SCORE], 3.0)
		_say("taken_%s" % sector.title, "OVERWATCH", "%s is ours. Good work, everyone." % name, RADIO.Side.COMMAND)


func _on_decided(won: bool) -> void:
	_won = won
	interlude = INTERLUDE
	support.clear()
	hud.waypoint = null
	for side: bool in wings:
		wings[side].disband()
	radio.clear()
	if won:
		Global.score += VICTORY_SCORE
		hud.show_message("OPERATION %d WON  +%d" % [operation, VICTORY_SCORE], INTERLUDE)
		_say("won", "OVERWATCH", "Their headquarters has fallen. That decides it. Regroup for the next operation.", RADIO.Side.COMMAND)
	else:
		hud.show_message("OPERATION %d LOST\nREGROUPING" % operation, INTERLUDE)
		_say("defeat", "OVERWATCH", "Our headquarters is gone. Fall back, all units. We will try this again.", RADIO.Side.COMMAND)


func _on_group_lost(group: RefCounted) -> void:
	if not group.is_enemy:
		_say("wiped_%s" % group.title, "OVERWATCH", "We have lost contact with %s." % group.title.capitalize(), RADIO.Side.COMMAND, RADIO.Priority.CHATTER)


func _on_call(call: RefCounted) -> void:
	var where: String = call.sector.title.capitalize() if call.sector else ""
	var caller: String = call.caller
	var text := ""
	match call.kind:
		"air":
			text = "We are outgunned near %s and digging in. Requesting air support!" % where
		"bunker":
			text = "A bunker at %s has us stuck. We need bombs on it!" % where
		"defend":
			caller = "%s GARRISON" % call.caller
			text = "%s is under attack! We cannot hold this alone!" % where
		"intercept":
			text = "Enemy bombers are heading for our lines. Take them down before they drop."
	_say("call_%s" % call.kind, caller, text, RADIO.Side.COMMAND if call.kind == "intercept" else RADIO.Side.ALLY)


func _on_call_closed(call: RefCounted, done: bool, helped: bool) -> void:
	if not (done and helped):
		return
	var reward: int = SUPPORT.REWARDS[call.kind]
	Global.score += reward
	hud.show_message("SUPPORT DELIVERED  +%d" % reward, 2.5)
	_say("thanks", call.caller, ["That did it. Thanks for the help up there!", "Good hits! We are moving again.", "We owe you one."].pick_random(), RADIO.Side.ALLY, RADIO.Priority.CHATTER)


func _say(id: String, from: String, text: String, side: RADIO.Side, priority := RADIO.Priority.NORMAL) -> void:
	if radio.queue.size() > 2: # Old news by the time it would be heard.
		return
	radio.say(id, {"from": from, "text": text, "side": side, "priority": priority})
