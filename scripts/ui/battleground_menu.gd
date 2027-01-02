extends "res://scripts/ui/menu_page.gd"
## Where and when to fly: a map, and either one of the presets or a date, an hour and a cloud
## cover of your own. The sky behind the menu follows every choice. Each mode has a page of its
## own, which remembers what was flown last.

signal closed
signal chosen(sortie: Dictionary)
## The sky to show behind the page.
signal previewed(choice: Dictionary, stage: Resource)

const GROUND := preload("res://scripts/world/battleground.gd")
const EPHEMERIS := preload("res://scripts/world/ephemeris.gd")
const PICTURES := "res://assets/ui/maps/%s.webp"
const SHADE := 0.45 # Lets the sky through.
const PICTURE_HEIGHT := 196.0

var mode := "free_flight" # Key in Settings.battlegrounds.
## What the hangar launches, without the place.
var sortie := {}
var maps := {} # Map ID to its button.
var presets: Array[Button] = []
var month := OptionButton.new()
var day := OptionButton.new()
var hour := HSlider.new()
var clouds := OptionButton.new()
var cycle: CheckBox # Only the endless modes have it.
var next_button: Button
var draft := {}
var _time: Label
var _light: Label


func _ready() -> void:
	hide()
	var body := _build_page("", " ", SHADE)
	var cards := _line(_panel(body), 10)
	var group := ButtonGroup.new()
	for id: String in GROUND.MAPS:
		maps[id] = _build_card(cards, id, group)

	var lower := _line(body, 16)
	lower.size_flags_vertical = SIZE_EXPAND_FILL
	_build_presets(lower)
	_build_details(lower)
	_button(back_actions, "BACK", closed.emit, 150)
	next_button = _button(next_actions, "CHOOSE AIRCRAFT", _continue, 320, &"Primary")


func _build_card(parent: Control, id: String, group: ButtonGroup) -> Button:
	var map: Dictionary = GROUND.MAPS[id]
	var card := _button(parent, "", _change.bind({"map": id}), 0, &"Entry")
	card.toggle_mode = true
	card.button_group = group
	card.size_flags_horizontal = SIZE_EXPAND_FILL
	card.custom_minimum_size.y = PICTURE_HEIGHT + 92.0
	var column := _stack(card, 2)
	column.set_anchors_and_offsets_preset(PRESET_FULL_RECT, PRESET_MODE_MINSIZE, 10)
	var picture := TextureRect.new()
	picture.texture = load(PICTURES % id)
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	picture.custom_minimum_size.y = PICTURE_HEIGHT
	picture.mouse_filter = MOUSE_FILTER_IGNORE
	column.add_child(picture)
	_label(column, map.name.to_upper(), &"Heading")
	var text: String = GROUND.WARS[map.war] if mode == "warfare" else map.text
	_follow_focus(card, [column.get_child(1), _label(column, text, &"Caption")])
	return card


func _build_presets(parent: Control) -> void:
	var column := _panel(parent, 12)
	column.get_parent().size_flags_horizontal = SIZE_EXPAND_FILL
	_label(column, "CONDITIONS", &"Heading")
	var grid := GridContainer.new()
	grid.columns = 3
	grid.size_flags_vertical = SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	column.add_child(grid)
	for preset: Dictionary in GROUND.PRESETS:
		var conditions := {"month": preset.month, "day": preset.day, "hour": preset.hour, "clouds": preset.clouds}
		var button := _button(grid, "", _change.bind(conditions), 0, &"Entry")
		button.toggle_mode = true
		button.size_flags_horizontal = SIZE_EXPAND_FILL
		button.size_flags_vertical = SIZE_EXPAND_FILL
		button.custom_minimum_size.y = 72
		var text := _stack(button, 0)
		text.set_anchors_and_offsets_preset(PRESET_FULL_RECT, PRESET_MODE_MINSIZE, 10)
		text.alignment = BoxContainer.ALIGNMENT_CENTER
		_follow_focus(button, [_label(text, preset.name), _label(text, "%s, %s" % [GROUND.clock(preset.hour), GROUND.CLOUDS[preset.clouds].text], &"Caption")])
		presets.append(button)


func _build_details(parent: Control) -> void:
	var column := _panel(parent, 14)
	column.get_parent().custom_minimum_size.x = 620
	_label(column, "DATE, TIME AND CLOUDS", &"Heading")
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 24)
	grid.add_theme_constant_override("v_separation", 14)
	column.add_child(grid)

	_label(grid, "Date", &"Caption").custom_minimum_size.x = 80
	var dates := _line(grid, 10)
	dates.size_flags_horizontal = SIZE_EXPAND_FILL
	for name: String in GROUND.MONTHS:
		month.add_item(name)
	month.size_flags_horizontal = SIZE_EXPAND_FILL
	month.item_selected.connect(func(index: int): _change({"month": index + 1}))
	dates.add_child(month)
	day.custom_minimum_size.x = 110
	day.item_selected.connect(func(index: int): _change({"day": index + 1}))
	dates.add_child(day)

	_label(grid, "Time", &"Caption")
	var times := _line(grid, 16)
	hour.max_value = 23.9
	hour.step = 0.1
	hour.size_flags_horizontal = SIZE_EXPAND_FILL
	hour.custom_minimum_size.y = 44
	hour.value_changed.connect(func(value: float): _change({"hour": value}))
	times.add_child(hour)
	_time = _label(times, "", &"Heading")
	_time.custom_minimum_size.x = 84

	_label(grid, "Clouds", &"Caption")
	for id: String in GROUND.CLOUDS:
		clouds.add_item(GROUND.CLOUDS[id].name)
		clouds.set_item_metadata(clouds.item_count - 1, id)
	clouds.size_flags_horizontal = SIZE_EXPAND_FILL
	clouds.item_selected.connect(func(index: int): _change({"clouds": clouds.get_item_metadata(index)}))
	grid.add_child(clouds)
	if mode != "free_flight":
		_label(grid, "Cycle", &"Caption")
		cycle = CheckBox.new()
		cycle.text = "Day and night pass, 24 hours in %d minutes" % roundi(GROUND.DAY_MINUTES)
		cycle.toggled.connect(func(enabled: bool): _change({"cycle": enabled}))
		grid.add_child(cycle)
	column.add_child(HSeparator.new())
	_light = _paragraph(column, "")


## Labels inside a button keep their own colors, which would not show on the orange of the focus.
func _follow_focus(button: Button, labels: Array) -> void:
	var tint := func(focused: bool) -> void:
		for label: Label in labels:
			if focused:
				label.add_theme_color_override("font_color", STYLE.INK)
			else:
				label.remove_theme_color_override("font_color")
	button.focus_entered.connect(tint.bind(true))
	button.focus_exited.connect(tint.bind(false))


func open() -> void:
	title_label.text = sortie.title
	subtitle_label.text = sortie.detail
	draft = GROUND.normalize(Settings.battlegrounds[mode])
	_refresh()
	show()
	next_button.grab_focus.call_deferred()


func _change(what: Dictionary) -> void:
	draft = GROUND.normalize(draft.merged(what, true))
	_refresh()


func _refresh() -> void:
	for id: String in maps:
		maps[id].set_pressed_no_signal(id == draft.map)
	var preset := GROUND.preset_of(draft)
	for i in presets.size():
		presets[i].set_pressed_no_signal(i == preset)
	month.select(draft.month - 1)
	if day.item_count != GROUND.days_in(draft.month):
		day.clear()
		for number in GROUND.days_in(draft.month):
			day.add_item(str(number + 1))
	day.select(draft.day - 1)
	hour.set_value_no_signal(draft.hour)
	_time.text = GROUND.clock(draft.hour)
	for i in clouds.item_count:
		if clouds.get_item_metadata(i) == draft.clouds:
			clouds.select(i)
	if cycle:
		cycle.set_pressed_no_signal(draft.cycle)
	var stage: Resource = load(GROUND.MAPS[draft.map].stage)
	_light.text = _describe_light(stage)
	previewed.emit(draft, stage)


## What the date and time come to on this map.
func _describe_light(stage: Resource) -> String:
	var moment := EPHEMERIS.day_number(GROUND.YEAR, draft.month, draft.day, draft.hour - stage.longitude / 15.0)
	var sun := _height(EPHEMERIS.sun_direction(moment, stage.latitude, stage.longitude))
	if sun > 24.0:
		return "Full daylight. The sun is %d° up." % roundi(sun)
	if sun > 0.0:
		return "%s. The sun is %d° up and casts long shadows." % ["Morning" if draft.hour < 12.0 else "Evening", maxi(roundi(sun), 1)]
	if sun > -12.0:
		return "%s. The sun is below the horizon." % ("Dawn" if draft.hour < 12.0 else "Dusk")
	var moon := _height(EPHEMERIS.moon_direction(moment, stage.latitude, stage.longitude))
	var lit := roundi(EPHEMERIS.moon_phase(moment) * 100.0)
	if moon < 2.0 or lit < 5:
		return "Night without a moon. Very dark."
	return "Night. The moon is %d° up and %d%% lit." % [roundi(moon), lit]


static func _height(direction: Vector3) -> float:
	return rad_to_deg(asin(clampf(direction.y, -1.0, 1.0)))


func _continue() -> void:
	Settings.battlegrounds[mode] = draft.duplicate()
	Settings._save_settings()
	chosen.emit(sortie.merged({"place": GROUND.summary(draft), "files": [GROUND.MAPS[draft.map].stage]}, true))
