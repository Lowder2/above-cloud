extends "res://scripts/ui/menu_page.gd"
## Settings and controls.

signal closed

const SETTINGS_LIST := preload("res://scripts/ui/settings_list.gd")

var list := SETTINGS_LIST.new()


func _ready() -> void:
	hide()
	var body := _build_page("SETTINGS", "Changes apply at once and are saved.")
	list.can_check = true
	list.check_requested.connect(func(): Loading.to_benchmark("settings"))
	_panel(body).add_child(list)
	_button(back_actions, "BACK", closed.emit, 150)


func open() -> void:
	show()
	list.open()
