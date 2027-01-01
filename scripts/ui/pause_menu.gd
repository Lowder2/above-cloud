extends CanvasLayer
## In-flight pause and settings overlay.

signal resumed

const PAGE := preload("res://scripts/ui/menu_page.gd")
const SETTINGS_LIST := preload("res://scripts/ui/settings_list.gd")
const CONTROLS_LIST := preload("res://scripts/ui/controls_list.gd")
const CATALOG := preload("res://scripts/player/aircraft_catalog.gd")

var mode_name: String
var in_mission := false
var locked := false # Set once a mission has ended, when its report takes over.

var _page := PAGE.new()
var _continue_button: Button
var _retry_button: Button
var _restart_button: Button


func _ready() -> void:
	layer = 30
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	visible = false


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause") and not locked:
		get_viewport().set_input_as_handled()
		if get_tree().paused:
			resume()
		else:
			pause()


func pause() -> void:
	visible = true
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	AudioBank.play_ui("click")
	_refresh_labels()
	_continue_button.grab_focus.call_deferred()


func resume() -> void:
	visible = false
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	resumed.emit()


func _build() -> void:
	add_child(_page)
	var body := _page._build_page("PAUSED", "%s with the %s" % [mode_name.capitalize(), CATALOG.get_by_id(Settings.selected_aircraft).name], 0.88)
	var columns := _page._line(body, 32)
	var choices := _page._stack(columns, 4)
	choices.custom_minimum_size.x = 400
	_continue_button = _page._entry(choices, "CONTINUE", resume)
	_retry_button = _page._entry(choices, "RETRY FROM CHECKPOINT", _retry)
	_restart_button = _page._entry(choices, "RESTART FLIGHT", _restart)
	_page._entry(choices, "MAIN MENU", _to_menu)
	_page._entry(choices, "QUIT TO DESKTOP", get_tree().quit)
	for part: Array in [["GAME", SETTINGS_LIST.new()], ["CONTROLS", CONTROLS_LIST.new()]]:
		var panel := _page._panel(columns, 16)
		panel.get_parent().size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		_page._label(panel, part[0], &"Heading")
		panel.add_child(part[1])


func _refresh_labels() -> void:
	_retry_button.visible = in_mission and not Campaign.checkpoint.is_empty()
	_restart_button.text = "RESTART MISSION" if in_mission else "RESTART FLIGHT"


func _restart() -> void:
	Campaign.clear_checkpoint()
	_retry()


func _retry() -> void:
	get_tree().paused = false
	var world := get_tree().current_scene
	var mission := Campaign.get_mission(world.mission_id) if in_mission else {}
	Loading.go(world.scene_file_path, mission.get("title", mode_name.to_upper()), mission.get("briefing", ""), Loading.held_files())


func _to_menu() -> void:
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Loading.to_menu()
