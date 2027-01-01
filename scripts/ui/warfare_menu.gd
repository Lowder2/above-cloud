extends "res://scripts/ui/menu_page.gd"
## Sets up Endless Warfare: how large the armies are and how strong the enemy is. The next page is
## the battleground. The options themselves are in warfare_setup.gd.

signal closed
signal chosen(sortie: Dictionary)

const SETUP := preload("res://scripts/world/warfare_setup.gd")
const CHOICE := preload("res://scripts/ui/choice_button.gd")
const SCENE := "res://scenes/flight/endless_warfare.tscn"
const BRIEFING := [
	["CONQUER", "Both armies advance from sector to sector. Ground troops capture a place once its garrison is gone, and the side that takes the enemy headquarters wins the operation."],
	["SUPPORT", "Groups under pressure dig in and call for you. Pick a call with T and help them out: tanks in the open, jets overhead, or a bunker that needs bombs."],
	["STRIKE", "Bases raise new groups and factories pay for them. Bombed ones are out of action until they are rebuilt, so hit the enemy's and guard your own."],
	["REARM", "Call the nearest airfield on the radio, with B or D-pad down, and land there. The crew repairs and rearms your jet, or gives you another one."],
]

var choices := {} # Option ID to its button.
var _draft: Dictionary
var _hint: Label
var _next: Button


func _ready() -> void:
	hide()
	var body := _build_page("ENDLESS WARFARE", "Help your army and fleet take the enemy's territory, sector by sector.")
	var columns := _line(body, 24)
	columns.size_flags_vertical = SIZE_EXPAND_FILL

	var options := _panel(columns, 18)
	options.get_parent().size_flags_horizontal = SIZE_EXPAND_FILL
	_label(options, "FORCES", &"Heading")
	for id: String in SETUP.OPTIONS:
		var option: Dictionary = SETUP.OPTIONS[id]
		var row := _line(options, 20)
		_label(row, option.name).custom_minimum_size.x = 220
		var button := CHOICE.new()
		row.add_child(button)
		button.chosen.connect(func(index: int):
			_draft[id] = option.choices.keys()[index]
			_refresh())
		button.focus_entered.connect(func(): _hint.text = option.text)
		button.mouse_entered.connect(func(): _hint.text = option.text)
		choices[id] = button
	options.add_child(HSeparator.new())
	_hint = _paragraph(options, "", &"Caption")
	_hint.custom_minimum_size.y = 62

	var briefing := _panel(columns, 6)
	briefing.get_parent().size_flags_horizontal = SIZE_EXPAND_FILL
	for entry: Array in BRIEFING:
		_label(briefing, entry[0], &"Heading")
		_paragraph(briefing, entry[1]).custom_minimum_size.y = 84

	_button(back_actions, "BACK", closed.emit, 150)
	_button(back_actions, "RESET DEFAULTS", func():
		_draft = SETUP.DEFAULTS.duplicate()
		_refresh())
	_next = _button(next_actions, "CHOOSE BATTLEGROUND", _continue, 320, &"Primary")


func open() -> void:
	_draft = SETUP.normalize(Settings.warfare_setup)
	_refresh()
	_hint.text = SETUP.summary(_draft)
	show()
	_next.grab_focus.call_deferred()


func _refresh() -> void:
	for id: String in choices:
		var names: Array[String] = []
		names.assign(SETUP.OPTIONS[id].choices.values())
		choices[id].display(names, SETUP.OPTIONS[id].choices.keys().find(_draft[id]))


func _continue() -> void:
	Settings.warfare_setup = _draft.duplicate()
	Settings._save_settings()
	chosen.emit({"scene": SCENE, "title": "ENDLESS WARFARE", "detail": SETUP.summary(_draft), "aircraft": SETUP.aircraft(_draft)})
