extends GridContainer
## What every key and button does. The bindings themselves are in settings.gd.

const ROWS := [
	["Pitch and roll", "W S  A D  or arrows", "Left stick"],
	["Yaw", "Q  E", "LB  RB"],
	["Throttle and airbrake", "Shift  Ctrl", "RT  LT"],
	["Fire selected missile", "Space or left click", "B"],
	["Fire cannon", "F or right click", "A"],
	["Switch to special weapon and back", "X or middle click", "X"],
	["AoA limiter off, while held", "V, or Shift and Ctrl", "RT and LT"],
	["Release flares", "G", "Left stick click"],
	["Show or hide the map", "N", "Right stick click"],
	["Switch target, hold to look", "Tab", "Y"],
	["Next call for support", "T", "Y on the map"],
	["Radio in Endless Warfare", "B", "D-pad down"],
	["Landing gear, once cleared to land", "H", "D-pad up"],
	["Chase or cockpit view", "C", "Select"],
	["Look around", "", "Right stick"],
	["Mouse flight on or off", "M", ""],
	["Respawn after a crash", "R", "Select"],
	["Pause", "Esc", "Start"],
]


func _ready() -> void:
	columns = 3
	add_theme_constant_override("h_separation", 30)
	add_theme_constant_override("v_separation", 9)
	for heading: String in ["", "KEYBOARD AND MOUSE", "GAMEPAD"]:
		_cell(heading, &"Caption")
	for row: Array in ROWS:
		_cell(row[0], &"Caption")
		_cell(row[1])
		_cell(row[2])


func _cell(text: String, kind := &"") -> void:
	var label := Label.new()
	label.text = text
	label.theme_type_variation = kind
	add_child(label)
