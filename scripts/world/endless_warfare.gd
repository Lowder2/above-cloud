extends "res://scripts/world/flight_world.gd"
## Two armies fight over the map while the player flies for one of them. This owns operations, the
## air wings, calls for support, the radio and the score. front.gd runs the war on the ground.
##
## To try one: godot --path . res://scenes/flight/endless_warfare.tscn -- --map=farmland --war-seed=7

const SETUP := preload("res://scripts/world/warfare_setup.gd")
const FRONT := preload("res://scripts/warfare/front.gd")
const AIR_WING := preload("res://scripts/warfare/air_wing.gd")
const SUPPORT := preload("res://scripts/warfare/support.gd")
const OVERLAY := preload("res://scripts/ui/war_overlay.gd")
const RADIO := preload("res://scripts/missions/radio.gd")
const SUBTITLES := preload("res://scripts/ui/subtitles.gd")

const INTERLUDE := 12.0 # Seconds between two operations.
const START_HEIGHT := 1100.0
const START_BEHIND := 2500.0 # Metres behind the headquarters.
const SERVICE_RANGE := 1500.0 # Of a base, seen from above, and below this height over it.
const SERVICE_WAIT := 45.0
const CAPTURE_SCORE := 1000
const VICTORY_SCORE := 5000

var setup: Dictionary
var front: FRONT
var wings := {} # By side: false for allied and true for enemy.
var support: SUPPORT
var overlay: OVERLAY
var radio := RADIO.new()
var operation := 1
## Seconds until the next operation, while there is none.
var interlude := 0.0

var _map := ""
var _won := false
var _service_in := 0.0


func _ready() -> void:
	_use_battleground(Settings.battlegrounds.warfare)
	super()


func _start_mode() -> void:
	setup = SETUP.normalize(Settings.warfare_setup)
	for id: String in BATTLEGROUND.MAPS:
		if stage.resource_path == BATTLEGROUND.MAPS[id].stage:
			_map = id
	front = FRONT.new()
	front.setup(self)
	add_child(front)
	for side: bool in [false, true]:
		wings[side] = AIR_WING.new(front, side)
		var level: int = front_level(side)
		var delay := 0.0
		for flight: Array in SETUP.FLIGHTS[setup.air][side]:
			var ids := []
			for i: int in flight[2]:
				ids.append(flight[1])
			wings[side].add_flight(flight[0], ids, level, delay + (35.0 if flight[0] == "bomber" else 0.0))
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
	_begin_operation()


func front_level(hostile: bool) -> int:
	return SETUP.PILOT.Difficulty[setup.skill] if hostile else SETUP.PILOT.Difficulty.PILOT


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
	_service_in -= delta
	if interlude > 0.0:
		interlude -= delta
		if interlude <= 0.0:
			if _won:
				operation += 1
			front.clear()
			_begin_operation()
		return
	for side: bool in [false, true]:
		wings[side].step(delta, wings[not side])
	support.step(delta)
	hud.waypoint = support.selected.at if support.selected else null
	hud.waypoint_title = "%s  %s" % [support.selected.caller, support.selected.title] if support.selected else ""
	_serve_player()
	if Engine.get_physics_frames() % 30 == 0:
		_update_status()


func _unhandled_input(event: InputEvent) -> void:
	var on_map: bool = hud.area_map.visible and event is InputEventJoypadButton and event.is_action_pressed("target_cam")
	if on_map:
		jet.get_node("CameraRig").target_key_used = true
	if on_map or event.is_action_pressed("next_call"):
		support.next()
		AudioBank.play_ui("click", 0.04, -6.0)


## Flying low over an own base repairs and rearms the jet.
func _serve_player() -> void:
	if jet.dead or _service_in > 0.0:
		return
	if jet.health >= jet.max_health and jet.gun.ammo > jet.gun.rules.rounds * 0.6 and jet.special.ammo >= jet.special.rules.rounds * 0.5:
		return
	var here: Vector3 = jet.global_position
	for sector: RefCounted in front.sectors_of(false):
		if sector.serves_jets() and Vector2(here.x, here.z).distance_to(sector.at) < SERVICE_RANGE and here.y - sector.position.y < SERVICE_RANGE:
			_service_in = SERVICE_WAIT
			jet.repair_and_rearm()
			hud.show_message("SERVICED BY %s\nHULL REPAIRED  //  AMMO REPLENISHED" % sector.title, 3.0)
			return


func _update_status() -> void:
	hud.objective_status = "OPERATION %d   SECTORS %d : %d" % [operation, front.sectors_of(false).size(), front.sectors_of(true).size()]


# --- Events ---

## Like every jet, a ground unit only counts when it was destroyed from the air, by anyone.
func surface_unit_destroyed(unit: Node3D) -> void:
	_drop_contact(unit)
	if unit.is_enemy and unit.struck_from_air:
		Global.score += unit.spec.score
	surface_lost.emit(unit)


func flight_launched(role: String, hostile: bool, _jets: Array) -> void:
	if role == "bomber" and not hostile:
		_say("bombers", "ATLAS 1", "Atlas flight inbound with a full load. We could use an escort.", RADIO.Side.ALLY)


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


func _on_jet_respawned() -> void:
	super()
	if overlay:
		_service_in = SERVICE_WAIT
