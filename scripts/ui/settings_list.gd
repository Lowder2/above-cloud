extends HBoxContainer
## Everything a player can change, in tabs, for the settings page and the pause menu. The column
## on the right explains the option in focus and shows what the computer makes of it all.

## Leaves for the performance check. Only offered where nothing is lost by that.
signal check_requested

const STYLE := preload("res://scripts/ui/style.gd")
const CHOICE := preload("res://scripts/ui/choice_button.gd")
const CONTROLS_LIST := preload("res://scripts/ui/controls_list.gd")
const GRAPHICS := preload("res://scripts/world/graphics.gd")
const TABS: Array[String] = ["DISPLAY", "GRAPHICS", "GAME", "CONTROLS"]
const DISPLAY_MODES: Array[String] = ["WINDOW", "FULLSCREEN", "EXCLUSIVE FULLSCREEN"]
const BRIGHTNESS := Vector2(0.7, 0.05) # The darkest, and each step from there up to 1.3.
const SIZE := Vector2(1180, 630) # Keeps the page still when the tab changes.

var can_check := false # Set before this enters the tree.
var tabs: Array[Button] = []
var choices := {} # Option ID to its button.
var volume := HSlider.new()
var check_button: Button
var _pages: Array[Control] = []
var _readers := {} # Option ID to what returns its names, the current one and a title.
var _grid: GridContainer # Filled at the moment.
var _side := VBoxContainer.new()
var _hint_title: Label
var _hint: Label
var _computer: Label
var _monitor_row: Array[Control] = []
var _until_reading := 0.0


func _ready() -> void:
	add_theme_constant_override("separation", 48)
	custom_minimum_size = SIZE
	var main := VBoxContainer.new()
	main.add_theme_constant_override("separation", 20)
	main.size_flags_horizontal = SIZE_EXPAND_FILL
	main.size_flags_stretch_ratio = 1.5
	add_child(main)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	main.add_child(row)
	var group := ButtonGroup.new()
	for i in TABS.size():
		var tab := Button.new()
		tab.text = TABS[i]
		tab.theme_type_variation = &"Entry"
		tab.toggle_mode = true
		tab.button_group = group
		tab.add_theme_font_size_override("font_size", 24)
		tab.pressed.connect(func():
			AudioBank.play_ui("click")
			show_tab(i))
		row.add_child(tab)
		tabs.append(tab)
	for build: Callable in [_build_display, _build_graphics, _build_game]:
		_grid = GridContainer.new()
		_grid.columns = 2
		_grid.add_theme_constant_override("h_separation", 24)
		_grid.add_theme_constant_override("v_separation", 8)
		main.add_child(_grid)
		_pages.append(_grid)
		build.call()
	var controls := CONTROLS_LIST.new()
	main.add_child(controls)
	_pages.append(controls)
	_build_side()
	Settings.graphics_changed.connect(refresh)
	visibility_changed.connect(refresh)
	show_tab(0)
	refresh()


func show_tab(index: int) -> void:
	for i in _pages.size():
		tabs[i].set_pressed_no_signal(i == index)
		_pages[i].visible = i == index
	_side.visible = index < 3 # The controls need the room.
	_explain("", "")


func open() -> void:
	tabs[0].grab_focus.call_deferred()
	show_tab(0)


# --- Options ---

func _build_display() -> void:
	_add("mode", "DISPLAY MODE", "Fullscreen lets you switch to other programs at once. Exclusive fullscreen can react a little faster.",
		func(): return [DISPLAY_MODES, Settings.display_mode],
		func(to): Settings.display_mode = to)
	_add("monitor", "MONITOR", "The screen that shows the game.",
		func(): return [_monitors(), Settings.current_monitor()],
		func(to):
			Settings.monitor = to
			Settings.resolution = Vector2i.ZERO) # It may have another shape.
	_monitor_row.assign(_grid.get_children().slice(-2))
	_add("resolution", "RESOLUTION", "Found on your monitor. Lower ones run faster. In fullscreen the instruments and menus stay sharp at any of them.",
		func(): return [_resolution_names(), Settings.resolutions().find(Settings.current_resolution())],
		func(to):
			var sizes := Settings.resolutions()
			# The full size follows the monitor, should another one take its place.
			var full: bool = Settings.display_mode != Settings.Display.WINDOWED and to == sizes.size() - 1
			Settings.resolution = Vector2i.ZERO if full else sizes[to])
	_add("render_scale", "RENDER SCALE", "Draws the world smaller or larger than the resolution. Below 100% is faster and softer. Above it is the best anti-aliasing there is, and the most expensive.",
		func(): return [_percent(Settings.RENDER_SCALES), _nearest(Settings.RENDER_SCALES, Settings.render_scale)],
		func(to): Settings.render_scale = Settings.RENDER_SCALES[to])
	_add_switch("vsync", "V-SYNC", "Waits for the monitor before each new picture. This stops the image from tearing and keeps the computer quieter. Off reacts a little faster.")
	_add("frame_limit", "FRAME RATE LIMIT", "Holds the game to this many pictures per second, for less heat and noise. Your monitor can show %d." % Settings.refresh_rate(),
		func(): return [_limit_names(), Settings.frame_limits().find(Settings.frame_limit)],
		func(to): Settings.frame_limit = Settings.frame_limits()[to])
	_add("brightness", "BRIGHTNESS", "Of the world, not of the instruments.",
		func(): return [_percent(_brightness_steps()), _nearest(_brightness_steps(), Settings.brightness)],
		func(to): Settings.brightness = _brightness_steps()[to])
	_add_switch("show_fps", "SHOW FPS", "Pictures per second, in the top right corner of the flight view.")


func _build_graphics() -> void:
	_add("preset", "PRESET", "Sets everything up to depth of field at once. Change any of it and the preset becomes your own.",
		func(): return [GRAPHICS.PRESET_NAMES, GRAPHICS.preset_of(Settings.graphics), GRAPHICS.preset_name(Settings.graphics)],
		func(to): Settings.graphics = GRAPHICS.preset(to))
	for id: String in GRAPHICS.OPTIONS:
		var option: Dictionary = GRAPHICS.OPTIONS[id]
		_add(id, option.name, option.text,
			func(): return [option.choices, Settings.graphics[id]],
			func(to): Settings.graphics[id] = to)
	_add_switch("auto_exposure", "AUTO EXPOSURE", "Adapts to dark and bright views as an eye does.")


func _build_game() -> void:
	_add_switch("mouse_flight", "MOUSE FLIGHT", "Steer with the mouse. M switches it in flight.")
	_add_switch("invert_pitch", "INVERT PITCH", "Swaps up and down on the stick, the mouse and the keys.")
	_name_row("VOLUME")
	volume.max_value = 1.0
	volume.step = 0.05
	volume.custom_minimum_size = Vector2(250, 42)
	volume.size_flags_horizontal = SIZE_EXPAND_FILL
	volume.value_changed.connect(func(value: float):
		Settings.volume = value
		_apply())
	volume.focus_entered.connect(_explain.bind("VOLUME", "Of everything you hear."))
	_grid.add_child(volume)


## "read" returns the names of all choices and the number of the current one, and may add a title
## to show instead of its name. "write" stores another.
func _add(id: String, title: String, text: String, read: Callable, write: Callable) -> void:
	_name_row(title)
	var button := CHOICE.new()
	button.chosen.connect(func(to: int):
		write.call(to)
		_apply())
	button.focus_entered.connect(_explain.bind(title, text))
	button.mouse_entered.connect(_explain.bind(title, text))
	_grid.add_child(button)
	choices[id] = button
	_readers[id] = read


## An option that is on or off and has the same name in Settings.
func _add_switch(id: String, title: String, text: String) -> void:
	_add(id, title, text, func(): return [GRAPHICS.SWITCH, int(Settings.get(id))], func(to):
		Settings.set(id, to > 0)
		# The jet in flight keeps its own switch, which the M key changes too.
		if id == "mouse_flight" and is_instance_valid(Global.jet):
			Global.jet.mouse_flight = Settings.mouse_flight)


func _name_row(title: String) -> void:
	var label := Label.new()
	label.text = title
	label.theme_type_variation = &"Caption"
	label.custom_minimum_size.x = 210
	_grid.add_child(label)


func _apply() -> void:
	Settings.change_graphics() # Ends in refresh().


func refresh() -> void:
	for control in _monitor_row:
		control.visible = DisplayServer.get_screen_count() > 1
	for id: String in choices:
		var state: Array = _readers[id].call()
		var names: Array[String] = []
		names.assign(state[0])
		choices[id].display(names, state[1], state[2] if state.size() > 2 else "")
	volume.set_value_no_signal(Settings.volume)
	_until_reading = 0.0


func _monitors() -> Array[String]:
	var names: Array[String] = []
	for i in DisplayServer.get_screen_count():
		var size := DisplayServer.screen_get_size(i)
		names.append("%d   %d × %d" % [i + 1, size.x, size.y])
	return names


func _resolution_names() -> Array[String]:
	var names: Array[String] = []
	for size in Settings.resolutions():
		names.append("%d × %d" % [size.x, size.y])
	return names


func _limit_names() -> Array[String]:
	var names: Array[String] = []
	for limit in Settings.frame_limits():
		names.append("%d FPS" % limit if limit > 0 else "NONE")
	return names


func _brightness_steps() -> Array[float]:
	var steps: Array[float] = []
	for i in 13:
		steps.append(BRIGHTNESS.x + BRIGHTNESS.y * i)
	return steps


static func _percent(values: Array[float]) -> Array[String]:
	var names: Array[String] = []
	for value in values:
		names.append("%d%%" % roundi(value * 100.0))
	return names


static func _nearest(values: Array[float], value: float) -> int:
	var best := 0
	for i in values.size():
		if absf(values[i] - value) < absf(values[best] - value):
			best = i
	return best


# --- Right column ---

func _build_side() -> void:
	_side.add_theme_constant_override("separation", 10)
	_side.size_flags_horizontal = SIZE_EXPAND_FILL
	add_child(_side)
	_hint_title = _text(&"Heading")
	_hint = _text()
	_hint.size_flags_vertical = SIZE_EXPAND_FILL
	_text(&"Caption").text = "YOUR COMPUTER"
	_computer = _text()
	if can_check:
		check_button = Button.new()
		check_button.text = "CHECK PERFORMANCE"
		check_button.pressed.connect(func():
			AudioBank.play_ui("click")
			check_requested.emit())
		check_button.focus_entered.connect(_explain.bind("PERFORMANCE CHECK", "Flies over the highlands for about fifteen seconds, measures every preset and suggests the best one for this computer."))
		_side.add_child(check_button)


func _text(kind := &"") -> Label:
	var label := Label.new()
	label.theme_type_variation = kind
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size.x = 300
	_side.add_child(label)
	return label


func _explain(title: String, text: String) -> void:
	_hint_title.text = title
	_hint.text = text


func _process(delta: float) -> void:
	_until_reading -= delta
	if _until_reading > 0.0 or not is_visible_in_tree():
		return
	_until_reading = 0.5
	var view := Settings.view_size()
	_computer.text = "%s\n%s\nDrawing %d × %d at %d FPS" % [RenderingServer.get_video_adapter_name(), OS.get_processor_name(), view.x, view.y, Engine.get_frames_per_second()]
