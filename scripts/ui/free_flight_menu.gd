extends "res://scripts/ui/menu_page.gd"
## What Free Flight offers, and the time of day to fly it at.

signal closed
signal chosen(sortie: Dictionary)

const SCENE := "res://scenes/flight/free_flight.tscn"
## Hours of the day. Below 0 the stage keeps its own daylight.
const TIMES := [["DAY", -1.0], ["SUNRISE", 5.6], ["SUNSET", 18.5], ["NIGHT", 22.5]]
const FACTS := [
	["Gates", "Nine, over the whole island chain. 250 points each."],
	["Balloons", "Twelve to practice missiles and the cannon on. 100 points each."],
	["Enemies", "None. After a crash you start again at once."],
]

var times: Array[Button] = []
var next_button: Button


func _ready() -> void:
	hide()
	var body := _build_page("FREE FLIGHT", "Learn to fly, try an aircraft or enjoy the view.")
	var details := _panel(body, 18)
	details.get_parent().size_flags_horizontal = SIZE_SHRINK_BEGIN
	details.get_parent().custom_minimum_size.x = 900
	_label(details, "THE COURSE", &"Heading")
	var facts := GridContainer.new()
	facts.columns = 2
	facts.add_theme_constant_override("h_separation", 40)
	facts.add_theme_constant_override("v_separation", 10)
	details.add_child(facts)
	for fact: Array in FACTS:
		_label(facts, fact[0], &"Caption").custom_minimum_size.x = 130
		_label(facts, fact[1])
	details.add_child(HSeparator.new())
	_label(details, "TIME OF DAY", &"Heading")
	var row := _line(details, 10)
	var group := ButtonGroup.new()
	for time: Array in TIMES:
		var button := _button(row, time[0], _choose_time.bind(time[1]), 170, &"Entry")
		button.add_theme_font_size_override("font_size", 24)
		button.toggle_mode = true
		button.button_group = group
		times.append(button)
	_button(back_actions, "BACK", closed.emit, 150)
	next_button = _button(next_actions, "CHOOSE AIRCRAFT", _continue, 320, &"Primary")


func open() -> void:
	for i in TIMES.size():
		times[i].set_pressed_no_signal(is_equal_approx(TIMES[i][1], Settings.free_flight_hour))
	show()
	next_button.grab_focus.call_deferred()


func _choose_time(hour: float) -> void:
	Settings.free_flight_hour = hour
	Settings._save_settings()


func _continue() -> void:
	chosen.emit({"scene": SCENE, "title": "FREE FLIGHT", "detail": "Nine gates and twelve balloons. No hostiles.", "aircraft": []})
