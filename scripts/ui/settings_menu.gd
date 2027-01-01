extends "res://scripts/ui/menu_page.gd"
## Settings and controls.

signal closed

const SETTINGS_LIST := preload("res://scripts/ui/settings_list.gd")
const CONTROLS_LIST := preload("res://scripts/ui/controls_list.gd")

var list := SETTINGS_LIST.new()


func _ready() -> void:
	hide()
	var columns := _line(_build_page("SETTINGS", "Changes apply at once and are saved."), 32)
	for part: Array in [["GAME", list], ["CONTROLS", CONTROLS_LIST.new()]]:
		var column := _panel(columns, 16)
		column.get_parent().size_flags_vertical = SIZE_SHRINK_BEGIN
		_label(column, part[0], &"Heading")
		column.add_child(part[1])
	_button(back_actions, "BACK", closed.emit, 150)


func open() -> void:
	show()
	list.quality.grab_focus.call_deferred()
