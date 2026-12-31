extends ColorRect
## Edit a private copy until Deploy. One row represents a flight of identical jets.

signal cancelled
signal deployed(setup: Dictionary)

const SETUP := preload("res://scripts/world/endless_setup.gd")
const CATALOG := preload("res://scripts/player/aircraft_catalog.gd")
const ORANGE := Color("ff904d")
const CYAN := Color("62e5ed")
const RED := Color("ff8273")
const AMBER := Color("ffcc88")
const HEAVY_BATTLE := 1000  # AI jets. See "Large battles" in the project guide.
const HOLD_DELAY := 0.4
const MUTED := Color("a2bfbd")
const FIELD := Color("193239")
const LINE := Color("355157")

var _draft: Dictionary
var _models := {}
var _teams := {}
var _player: Label
var _growth: CheckBox
var _summary: Label
var _balance: Label
var _performance: Label
var _player_id: String
var _held: Button
var _held_step: Callable
var _held_for := 0.0
var _deploy: Button


func _ready() -> void:
	hide()
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	color = Color(0.01, 0.035, 0.05, 0.61)
	for model in CATALOG.get_all():
		_models[model.id] = model.name

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	var frame := _box(Color("07161b"), LINE, 34, 30)
	frame.border_width_top = 3
	panel.add_theme_stylebox_override("panel", frame)
	center.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 22)
	panel.add_child(column)

	var header := _line(column)
	var titles := VBoxContainer.new()
	header.add_child(titles)
	_label(titles, "FLIGHT SETUP   //   2 OF 2", 15, ORANGE)
	_label(titles, "ENDLESS DOGFIGHT", 36)
	_player = _label(header, "", 18, CYAN)
	_player.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_player.size_flags_horizontal = SIZE_EXPAND_FILL
	_player.clip_text = true

	var teams := _line(column, 22)
	_build_team(teams, "allies", "ALLIED AI", CYAN)
	_build_team(teams, "enemies", "ENEMY AI", RED)

	var rules := _line(column, 22)
	_growth = CheckBox.new()
	_growth.text = "Add 1 enemy every 5 rounds"
	_growth.toggled.connect(func(enabled: bool):
		_draft.grow = enabled
		_update_summary())
	rules.add_child(_growth)
	_label(rules, "Progressive skill starts at Novice and adds Pilot at round 11 and Ace at round 31.", 16, MUTED)
	var advice := _line(column)
	_balance = _label(advice, "", 18)
	_performance = _label(advice, "OVER %d JETS MAY RUN SLOWLY" % HEAVY_BATTLE, 16, AMBER)
	_performance.size_flags_horizontal = SIZE_EXPAND_FILL
	_performance.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	column.add_child(HSeparator.new())

	var actions := _line(column, 14)
	_button(actions, "CANCEL", func(): cancelled.emit(), 128)
	_button(actions, "RESET DEFAULTS", func(): _load_setup(SETUP.DEFAULTS), 182)
	_summary = _label(actions, "", 18)
	_summary.size_flags_horizontal = SIZE_EXPAND_FILL
	_summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_deploy = _button(actions, "DEPLOY", func(): deployed.emit(_draft.duplicate(true)), 216)
	_deploy.custom_minimum_size.y = 52
	_deploy.add_theme_font_size_override("font_size", 19)
	_deploy.add_theme_stylebox_override("normal", _box(Color("b74914"), ORANGE))
	_deploy.add_theme_stylebox_override("hover", _box(Color("da591c"), ORANGE))


func open(player_id: String) -> void:
	_player_id = player_id
	_player.text = "YOU   /   " + _models[player_id]
	show()
	_load_setup(Settings.endless_setup)
	_deploy.call_deferred("grab_focus")


func _load_setup(setup: Dictionary) -> void:
	_draft = SETUP.normalize(setup)
	_growth.set_pressed_no_signal(_draft.grow)
	for side in _teams:
		_rebuild(side)


func _build_team(parent: Control, side: String, title: String, accent: Color) -> void:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(594, 374)
	var style := _box(Color("0c2026"), accent, 18, 18)
	style.set_border_width_all(0)
	style.border_width_top = 3
	panel.add_theme_stylebox_override("panel", style)
	parent.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 14)
	panel.add_child(column)
	var header := _line(column)
	_label(header, title, 22, accent)
	var tally := _label(header, "", 17, accent)
	tally.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	tally.size_flags_horizontal = SIZE_EXPAND_FILL
	var labels := _line(column)
	_label(labels, "COUNT", 14, MUTED).custom_minimum_size.x = 120
	_label(labels, "AIRCRAFT", 14, MUTED).custom_minimum_size.x = 202
	_label(labels, "PILOT SKILL", 14, MUTED)
	var scroll := ScrollContainer.new()
	scroll.follow_focus = true
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	column.add_child(scroll)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 10)
	scroll.add_child(rows)
	var add := _button(column, "+   ADD FLIGHT", _add_flight.bind(side), 0)
	add.add_theme_color_override("font_color", accent)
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
		_label(rows, "Flying solo. Add a flight for support.", 16, MUTED)
		if focus_index >= 0:
			_teams[side].add.call_deferred("grab_focus")
	for i in flights.size():
		var flight: Dictionary = flights[i]
		var row := _line(rows)
		var quantity := _line(row, 0)
		var minus := _repeat_button(quantity, "-", _adjust.bind(side, i, -1))
		var number := _count_field(quantity, side, i)
		var plus := _repeat_button(quantity, "+", _adjust.bind(side, i, 1))
		var aircraft := _choice(row, _models, flight, "aircraft", 202)
		var skill := _choice(row, SETUP.skills(hostile), flight, "skill", 146)
		var remove := _button(row, "×", _remove_flight.bind(side, i), 38)
		remove.tooltip_text = "Remove flight"
		remove.disabled = hostile and flights.size() == 1
		_teams[side].controls.append({
			"minus": minus, "number": number, "plus": plus,
			"aircraft": aircraft, "skill": skill, "remove": remove,
		})
		if i == mini(focus_index, flights.size() - 1):
			_focus_row.call_deferred(aircraft)
	_refresh_counts(side)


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
	field.custom_minimum_size = Vector2(56, 42)
	field.alignment = HORIZONTAL_ALIGNMENT_CENTER
	field.max_length = 5
	field.select_all_on_focus = true
	field.context_menu_enabled = false
	field.tooltip_text = "Type a number of jets"
	field.add_theme_font_size_override("font_size", 17)
	field.add_theme_constant_override("minimum_character_width", 0)
	field.add_theme_stylebox_override("normal", _box(Color.TRANSPARENT, Color.TRANSPARENT, 2))
	field.add_theme_stylebox_override("focus", _box(FIELD, Color("ffcc88"), 2))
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
	var button := _button(parent, title, step, 32)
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
	team.tally.text = "%d JET%s" % [count, "" if count == 1 else "S"]
	for i in flights.size():
		var controls: Dictionary = team.controls[i]
		if not controls.number.has_focus():
			controls.number.text = str(flights[i].count)
		controls.minus.disabled = flights[i].count == 1
	_update_summary()


func _update_summary() -> void:
	var allies := SETUP.total(_draft.allies)
	var enemies := SETUP.total(_draft.enemies)
	var when := "ROUND 1" if _draft.grow else "EVERY ROUND"
	var friendly := "YOU" if allies == 0 else "YOU + %d %s" % [allies, "ALLY" if allies == 1 else "ALLIES"]
	var hostile := "%d %s" % [enemies, "ENEMY" if enemies == 1 else "ENEMIES"]
	_summary.text = "%s     /     %s     vs     %s" % [when, friendly, hostile]
	_performance.visible = allies + enemies > HEAVY_BATTLE
	_update_balance()


func _update_balance() -> void:
	# Advice only. Any matchup can deploy.
	var ratio := SETUP.balance(_draft, _player_id)
	var verdict := "BALANCED MATCHUP   /   Both sides are close in strength."
	var tint := CYAN
	if ratio >= 3.0:
		verdict = "WARNING: SEVERELY OUTMATCHED   /   Enemies are about %.1fx stronger. Expect to be overwhelmed." % ratio
		tint = RED
	elif ratio >= 1.5:
		verdict = "WARNING: OUTMATCHED   /   Enemies are about %.1fx stronger. Expect a hard fight." % ratio
		tint = AMBER
	elif ratio <= 0.5:
		verdict = "WARNING: ONE-SIDED   /   Your side is about %.1fx stronger. Expect little challenge." % (1.0 / ratio)
		tint = AMBER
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
	_style_button(parent, button, width)
	return button


func _button(parent: Control, title: String, callback: Callable, width: int) -> Button:
	var button := Button.new()
	button.text = title
	button.pressed.connect(func():
		AudioBank.play_ui("click")
		callback.call())
	_style_button(parent, button, width)
	return button


func _style_button(parent: Control, button: Button, width: int) -> void:
	button.custom_minimum_size = Vector2(width, 42)
	button.add_theme_stylebox_override("normal", _box(FIELD, LINE))
	button.add_theme_stylebox_override("hover", _box(Color("244852"), MUTED))
	button.add_theme_stylebox_override("disabled", _box(Color("10262c"), Color("223c42")))
	var focus := _box(Color.TRANSPARENT, Color("ffcc88"))
	focus.set_border_width_all(2)
	button.add_theme_stylebox_override("focus", focus)
	parent.add_child(button)


func _box(bg: Color, border: Color, x := 8, y := 4) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(1)
	style.set_corner_radius_all(3)
	style.content_margin_left = x
	style.content_margin_right = x
	style.content_margin_top = y
	style.content_margin_bottom = y
	return style


func _line(parent: Control, gap := 8) -> HBoxContainer:
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", gap)
	parent.add_child(line)
	return line


func _label(parent: Control, title: String, size_px: int, tint := Color.WHITE) -> Label:
	var label := Label.new()
	label.text = title
	label.add_theme_font_size_override("font_size", size_px)
	label.add_theme_color_override("font_color", tint)
	parent.add_child(label)
	return label
