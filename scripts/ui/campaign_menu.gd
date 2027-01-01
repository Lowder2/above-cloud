extends "res://scripts/ui/menu_page.gd"
## The list of missions, with the briefing of the one in focus beside it.

signal closed
signal chosen(sortie: Dictionary)

var buttons: Array[Button] = []
var _list: VBoxContainer
var _name: Label
var _briefing: Label
var _result: Label


func _ready() -> void:
	hide()
	var body := _build_page("CAMPAIGN", "Choose a mission, then an aircraft.")
	var columns := _line(body, 64)
	columns.size_flags_vertical = SIZE_EXPAND_FILL
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.x = 560
	scroll.follow_focus = true
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	columns.add_child(scroll)
	_list = _stack(scroll, 4)
	_list.size_flags_horizontal = SIZE_EXPAND_FILL
	var details := _panel(columns, 16)
	var panel: Control = details.get_parent()
	panel.size_flags_horizontal = SIZE_EXPAND_FILL
	panel.size_flags_vertical = SIZE_SHRINK_BEGIN
	_name = _label(details, "", &"Heading")
	_briefing = _paragraph(details, "")
	details.add_child(HSeparator.new())
	_result = _label(details, "")
	_button(back_actions, "BACK", closed.emit, 150)


func open() -> void:
	for child in _list.get_children():
		_list.remove_child(child)
		child.queue_free()
	buttons.clear()
	for i in Campaign.missions.size():
		var mission: Dictionary = Campaign.missions[i]
		var entry := _entry(_list, "%02d   %s" % [i + 1, mission.title], func():
			chosen.emit({"mission": mission.id, "title": mission.title, "detail": mission.briefing}))
		entry.focus_entered.connect(_describe.bind(mission))
		buttons.append(entry)
	show()
	# The first mission still to fly.
	var next := Campaign.missions.find_custom(func(mission): return not Campaign.completed.has(mission.id))
	_describe(Campaign.missions[maxi(next, 0)])
	buttons[maxi(next, 0)].grab_focus.call_deferred()


func _describe(mission: Dictionary) -> void:
	_name.text = mission.title
	_briefing.text = mission.briefing
	var best: Dictionary = Campaign.completed.get(mission.id, {})
	_result.text = "Not flown yet" if best.is_empty() else "Complete     Best score %05d     Best time %s" % [best.score, Campaign.clock(best.time)]
	_result.add_theme_color_override("font_color", STYLE.MUTED if best.is_empty() else STYLE.CYAN)
