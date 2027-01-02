extends "res://scripts/ui/menu_page.gd"
## Edit a private copy until the player moves on to the battleground. One row represents a flight of identical jets.

signal closed
signal chosen(sortie: Dictionary)

const SETUP := preload("res://scripts/world/endless_setup.gd")
const CATALOG := preload("res://scripts/player/aircraft_catalog.gd")
const SCENE := "res://scenes/flight/endless_dogfight.tscn"
const HEAVY_BATTLE := 1000  # AI jets. See "Large battles" in the project guide.
const HOLD_DELAY := 0.4

var _draft: Dictionary
var _models := {}
var _teams := {}
var _growth: CheckBox
var _summary: Label
var _balance: Label
var _performance: Label
var _attackers: Label
var _player_id: String
var _held: Button
var _held_step: Callable
var _held_for := 0.0
var _deploy: Button


func _ready() -> void:
	hide()
	for model in CATALOG.get_all().filter(SETUP.offers):
		_models[model.id] = model.name
	var column := _build_page("ENDLESS DOGFIGHT", "Set up both sides, then choose where to fight.")

	var teams := _line(column, 24)
	teams.size_flags_vertical = SIZE_EXPAND_FILL
	_build_team(teams, "allies", "ALLIES", STYLE.CYAN)
	_build_team(teams, "enemies", "ENEMIES", STYLE.RED)

	var rules := _line(column, 30)
	_growth = CheckBox.new()
	_growth.text = "Add 1 enemy every 5 rounds"
	_growth.toggled.connect(func(enabled: bool):
		_draft.grow = enabled
		_update_summary())
	rules.add_child(_growth)
	_label(rules, "Progressive skill starts at Novice, adds Pilots from round 11 and Aces from round 31. Devils only fly aircraft with a Wingbreak.", &"Caption")
	var advice := _line(column, 30)
	_summary = _label(advice, "")
	_balance = _label(advice, "")
	_performance = _label(advice, "More than %d jets may run slowly." % HEAVY_BATTLE, &"", STYLE.AMBER)
	_attackers = _label(column, SETUP.ATTACKER_WARNING, &"", STYLE.AMBER)

	_button(back_actions, "BACK", closed.emit, 150)
	_button(back_actions, "RESET DEFAULTS", func(): _load_setup(SETUP.DEFAULTS))
	_deploy = _button(next_actions, "CHOOSE BATTLEGROUND", _continue, 320, &"Primary")


func open() -> void:
	_player_id = CATALOG.get_by_id(Settings.selected_aircraft).id
	show()
	_load_setup(Settings.endless_setup)
	_deploy.grab_focus.call_deferred()


func _continue() -> void:
	Settings.endless_setup = _draft.duplicate(true)
	Settings._save_settings()
	var aircraft := []
	for flight: Dictionary in _draft.allies + _draft.enemies:
		aircraft.append(flight.aircraft)
	chosen.emit({"scene": SCENE, "title": "ENDLESS DOGFIGHT", "detail": _summary.text, "aircraft": aircraft})


func _load_setup(setup: Dictionary) -> void:
	_draft = SETUP.normalize(setup)
	_growth.set_pressed_no_signal(_draft.grow)
	for side in _teams:
		_rebuild(side)


func _build_team(parent: Control, side: String, title: String, accent: Color) -> void:
	var column := _panel(parent)
	column.get_parent().size_flags_horizontal = SIZE_EXPAND_FILL
	var header := _line(column)
	_label(header, title, &"Heading", accent).size_flags_horizontal = SIZE_EXPAND_FILL
	var tally := _label(header, "", &"Heading", accent)
	var labels := _line(column)
	_label(labels, "Count", &"Caption").custom_minimum_size.x = 168
	_label(labels, "Aircraft", &"Caption").size_flags_horizontal = SIZE_EXPAND_FILL
	_label(labels, "Pilot skill", &"Caption").custom_minimum_size.x = 232
	var scroll := ScrollContainer.new()
	scroll.follow_focus = true
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	column.add_child(scroll)
	var rows := _stack(scroll, 10)
	rows.size_flags_horizontal = SIZE_EXPAND_FILL
	var add := _button(column, "ADD FLIGHT", _add_flight.bind(side))
	_teams[side] = {"rows": rows, "add": add, "tally": tally}


func _add_flight(side: String) -> void:
	var flight: Dictionary = SETUP.DEFAULTS[side][0].duplicate()
	flight.count = 1
	if not _models.has(flight.aircraft):
		flight.aircraft = _models.keys()[0]
	_draft[side].append(flight)
	_rebuild(side, _draft[side].size() - 1)


func _remove_flight(side: String, index: int) -> void:
	_draft[side].remove_at(index)
	_rebuild(side, index)


func _rebuild(side: String, focus_index := -1) -> void:
	var rows: VBoxContainer = _teams[side].rows
	for child in rows.get_children():
		rows.remove_child(child)
		child.queue_free()
	var flights: Array = _draft[side]
	_teams[side].controls = []
	var hostile := side == "enemies"
	if flights.is_empty():
		_label(rows, "Flying solo. Add a flight for support.", &"Caption")
		if focus_index >= 0:
			_teams[side].add.call_deferred("grab_focus")
	for i in flights.size():
		var flight: Dictionary = flights[i]
		var row := _line(rows)
		var quantity := _line(row, 0)
		var minus := _repeat_button(quantity, "-", _adjust.bind(side, i, -1))
		var number := _count_field(quantity, side, i)
		var plus := _repeat_button(quantity, "+", _adjust.bind(side, i, 1))
		var aircraft := _choice(row, _models, flight, "aircraft", 0)
		aircraft.size_flags_horizontal = SIZE_EXPAND_FILL
		var skill := _choice(row, SETUP.skills(hostile), flight, "skill", 170)
		_offer_pilots(skill, flight)
		aircraft.item_selected.connect(func(_index: int):
			_offer_pilots(skill, flight)
			_update_balance())
		var remove := _button(row, "×", _remove_flight.bind(side, i), 46)
		remove.tooltip_text = "Remove flight"
		remove.disabled = hostile and flights.size() == 1
		_teams[side].controls.append({
			"minus": minus, "number": number, "plus": plus,
			"aircraft": aircraft, "skill": skill, "remove": remove,
		})
		if i == mini(focus_index, flights.size() - 1):
			_focus_row.call_deferred(aircraft)
	_refresh_counts(side)


## Gray out the pilots who do not fly the aircraft of a flight.
func _offer_pilots(skill: OptionButton, flight: Dictionary) -> void:
	SETUP.settle_pilot(flight)
	for i in skill.item_count:
		var id: String = skill.get_item_metadata(i)
		skill.set_item_disabled(i, not SETUP.flies(id, flight.aircraft))
		if id == flight.skill:
			skill.select(i)


func _focus_row(aircraft: OptionButton) -> void:
	# ScrollContainer needs the new row's final position before following focus.
	await get_tree().process_frame
	if is_instance_valid(aircraft) and aircraft.is_visible_in_tree():
		aircraft.grab_focus()


func _adjust(side: String, index: int, delta: int) -> void:
	_draft[side][index].count = maxi(_draft[side][index].count + delta, 1)
	_refresh_counts(side)


func _count_field(parent: Control, side: String, index: int) -> LineEdit:
	var field := LineEdit.new()
	field.custom_minimum_size = Vector2(64, 42)
	field.alignment = HORIZONTAL_ALIGNMENT_CENTER
	field.max_length = 5
	field.select_all_on_focus = true
	field.context_menu_enabled = false
	field.tooltip_text = "Type a number of jets"
	field.add_theme_constant_override("minimum_character_width", 0)
	field.text_changed.connect(func(text: String):
		if text.to_int() > 0:
			_draft[side][index].count = text.to_int()
			_refresh_counts(side))
	field.text_submitted.connect(func(_text: String): field.release_focus())
	field.focus_exited.connect(func(): field.text = str(_draft[side][index].count))
	parent.add_child(field)
	return field


## Repeats faster the longer it is held, so large flights are quick to set up.
func _repeat_button(parent: Control, title: String, step: Callable) -> Button:
	var button := _button(parent, title, step, 46)
	button.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	button.button_down.connect(func():
		_held = button
		_held_step = step
		_held_for = 0.0)
	return button


func _process(delta: float) -> void:
	if not is_instance_valid(_held) or not _held.button_pressed or _held.disabled:
		_held = null
		return
	_held_for += delta
	if _held_for > HOLD_DELAY:
		for i in 1 if _held_for < 1.5 else (3 if _held_for < 3.0 else 10):
			_held_step.call()


func _refresh_counts(side: String) -> void:
	var team: Dictionary = _teams[side]
	var flights: Array = _draft[side]
	var count := SETUP.total(flights)
	team.tally.text = "%d" % count
	for i in flights.size():
		var controls: Dictionary = team.controls[i]
		if not controls.number.has_focus():
			controls.number.text = str(flights[i].count)
		controls.minus.disabled = flights[i].count == 1
	_update_summary()


func _update_summary() -> void:
	var allies := SETUP.total(_draft.allies)
	var enemies := SETUP.total(_draft.enemies)
	var when := "Round 1" if _draft.grow else "Every round"
	var friendly := "you" if allies == 0 else "you and %d %s" % [allies, "ally" if allies == 1 else "allies"]
	var hostile := "%d %s" % [enemies, "enemy" if enemies == 1 else "enemies"]
	_summary.text = "%s: %s against %s." % [when, friendly, hostile]
	_performance.visible = allies + enemies > HEAVY_BATTLE
	_update_balance()


func _update_balance() -> void:
	# Advice only. Any matchup can be flown.
	var ratio := SETUP.balance(_draft, _player_id)
	var verdict := "Both sides are close in strength."
	var tint := STYLE.CYAN
	if ratio >= 3.0:
		verdict = "Severely outmatched. Enemies are about %.1fx stronger." % ratio
		tint = STYLE.RED
	elif ratio >= 1.5:
		verdict = "Outmatched. Enemies are about %.1fx stronger." % ratio
		tint = STYLE.AMBER
	elif ratio <= 0.5:
		verdict = "One-sided. Your side is about %.1fx stronger." % (1.0 / ratio)
		tint = STYLE.AMBER
	_attackers.visible = SETUP.has_attackers(_draft, _player_id)
	_balance.text = verdict
	_balance.add_theme_color_override("font_color", tint)


func _choice(parent: Control, choices: Dictionary, flight: Dictionary, key: String, width: int) -> OptionButton:
	var button := OptionButton.new()
	button.fit_to_longest_item = false
	button.clip_text = true
	button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	for id in choices:
		button.add_item(choices[id])
		button.set_item_metadata(button.item_count - 1, id)
		if id == flight[key]:
			button.select(button.item_count - 1)
	button.item_selected.connect(func(index: int):
		flight[key] = button.get_item_metadata(index)
		_update_balance())
	button.custom_minimum_size.x = width
	parent.add_child(button)
	return button
