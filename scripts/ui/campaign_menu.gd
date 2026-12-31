extends "res://scripts/ui/menu_panel.gd"
## The list of missions.

signal cancelled
signal chosen(mission_id: String)

var buttons: Array[Button] = []
var _list: VBoxContainer


func _ready() -> void:
	hide()
	var column := _build_frame()
	var titles := VBoxContainer.new()
	column.add_child(titles)
	_label(titles, "MISSION SELECT   //   2 OF 2", 15, ORANGE)
	_label(titles, "CAMPAIGN", 36)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(820, 340)
	scroll.follow_focus = true
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 20)
	scroll.add_child(_list)
	column.add_child(HSeparator.new())
	_button(_line(column), "CANCEL", func(): cancelled.emit(), 128)


func open() -> void:
	for child in _list.get_children():
		_list.remove_child(child)
		child.queue_free()
	buttons.clear()
	for i in Campaign.missions.size():
		var mission: Dictionary = Campaign.missions[i]
		var entry := VBoxContainer.new()
		_list.add_child(entry)
		var row := _line(entry, 18)
		var button := _button(row, "%02d   %s" % [i + 1, mission.title], func(): chosen.emit(mission.id), 420)
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		buttons.append(button)
		var best: Dictionary = Campaign.completed.get(mission.id, {})
		_label(row, "NOT FLOWN" if best.is_empty() else "COMPLETE   %05d   %s" % [best.score, Campaign.clock(best.time)], 16,
			MUTED if best.is_empty() else CYAN)
		_label(entry, mission.briefing, 16, MUTED)
	show()
	buttons[0].call_deferred("grab_focus")
