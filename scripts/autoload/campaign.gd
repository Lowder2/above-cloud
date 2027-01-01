extends Node
## The mission list, the checkpoint of the mission being flown, and which missions are done.
## The checkpoint lives here because restarting reloads the whole scene. It is not saved.
##
## To test a mission from any phase:
##   godot --path . -- --mission=shakedown --phase=intercept

const MISSIONS: Array[Dictionary] = [
	{"id": "shakedown", "title": "SHAKEDOWN", "scene": "res://scenes/missions/shakedown.tscn",
		"briefing": "Join your wingman, clear two flights of fighters and leave before more arrive."},
	{"id": "live_fire", "title": "LIVE FIRE", "scene": "res://scenes/missions/live_fire.tscn",
		"briefing": "Destroy a defended supply base, sink a patrol boat and protect an allied depot."},
	{"id": "broken_wing", "title": "BROKEN WING", "scene": "res://scenes/missions/broken_wing.tscn",
		"briefing": "A damaged F-14 needs a way home. Clear the fighters and the anti-air site in its path, then bring it out."},
]
const SAVE_VERSION := 1
const CATALOG := preload("res://scripts/player/aircraft_catalog.gd")

var missions := MISSIONS.duplicate()
var save_path := "user://campaign.cfg"
## Mission, phase, score, time and objectives, or empty.
var checkpoint := {}
## Mission ID to its best score and time.
var completed := {}
## Set while a mission was entered with --phase. Finishing it then does not count.
var rehearsing := false
## The command line asked for a mission, so the menu stays closed.
var launched := false
var _read_only := false # The save comes from a newer version of the game.


func _ready() -> void:
	load_progress()
	launched = launch(OS.get_cmdline_user_args())


## Start the mission named in the command line, if there is one.
func launch(arguments: PackedStringArray) -> bool:
	var id := ""
	var phase := ""
	for argument in arguments:
		if argument.begins_with("--mission="):
			id = argument.trim_prefix("--mission=")
		elif argument.begins_with("--phase="):
			phase = argument.trim_prefix("--phase=")
	if id.is_empty():
		return false
	if get_mission(id).is_empty():
		push_error("Unknown mission '%s'. Available: %s" % [id, ", ".join(missions.map(func(mission): return mission.id))])
		return false
	# The menu has to finish loading before it can be replaced.
	get_tree().process_frame.connect(play.bind(id, phase), CONNECT_ONE_SHOT)
	return true


func get_mission(id: String) -> Dictionary:
	for mission in missions:
		if mission.id == id:
			return mission
	return {}


func play(id: String, phase := "") -> void:
	clear_checkpoint()
	if not phase.is_empty():
		rehearsing = true
		checkpoint = {"mission": id, "phase": phase, "score": 0, "time": 0.0, "objectives": []}
	get_tree().paused = false
	var mission := get_mission(id)
	# Later phases bring in other aircraft, so have all of them ready.
	Loading.go(mission.scene, mission.title, mission.briefing, CATALOG.model_paths())


func clear_checkpoint() -> void:
	checkpoint = {}
	rehearsing = false


func complete(id: String, score: int, time: float) -> void:
	if rehearsing:
		return
	var best: Dictionary = completed.get(id, {"score": score, "time": time})
	completed[id] = {"score": maxi(best.score, score), "time": minf(best.time, time)}
	_save_progress()


func load_progress() -> void:
	completed = {}
	_read_only = false
	var file := ConfigFile.new()
	if file.load(save_path) != OK:
		return
	if int(file.get_value("campaign", "version", 0)) > SAVE_VERSION:
		_read_only = true
		push_warning("Campaign progress was saved by a newer version of the game and will not be changed.")
		return
	if not file.has_section("completed"):
		return
	for id in file.get_section_keys("completed"):
		var result: Variant = file.get_value("completed", id)
		if result is Dictionary:
			completed[id] = {"score": int(result.get("score", 0)), "time": float(result.get("time", 0.0))}


func _save_progress() -> void:
	if _read_only:
		return
	var file := ConfigFile.new()
	file.set_value("campaign", "version", SAVE_VERSION)
	for id: String in completed:
		file.set_value("completed", id, completed[id])
	file.save(save_path)


## Minutes and seconds, as in 4:07.
func clock(seconds: float) -> String:
	var whole := ceili(maxf(seconds, 0.0))
	return "%d:%02d" % [whole / 60, whole % 60]
