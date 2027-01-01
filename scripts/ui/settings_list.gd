extends GridContainer
## The settings a player can change, for the settings page and the pause menu.

const SWITCHES := {"fullscreen": "FULLSCREEN", "mouse_flight": "MOUSE FLIGHT", "invert_pitch": "INVERT PITCH"}

var quality: Button
var switches := {}
var volume := HSlider.new()


func _ready() -> void:
	columns = 2
	add_theme_constant_override("h_separation", 24)
	add_theme_constant_override("v_separation", 12)
	quality = _button("GRAPHICS QUALITY", Settings.cycle_quality)
	for key: String in SWITCHES:
		switches[key] = _button(SWITCHES[key], _flip.bind(key))
	_name_row("VOLUME")
	volume.max_value = 1.0
	volume.step = 0.05
	volume.custom_minimum_size = Vector2(200, 44)
	volume.size_flags_horizontal = SIZE_EXPAND_FILL
	volume.value_changed.connect(_set_volume)
	add_child(volume)
	Settings.quality_changed.connect(func(_level): refresh())
	visibility_changed.connect(refresh)
	refresh()


func _name_row(title: String) -> void:
	var label := Label.new()
	label.text = title
	label.theme_type_variation = &"Caption"
	label.custom_minimum_size.x = 190
	add_child(label)


func _button(title: String, callback: Callable) -> Button:
	_name_row(title)
	var button := Button.new()
	button.custom_minimum_size.x = 200
	button.size_flags_horizontal = SIZE_EXPAND_FILL
	button.pressed.connect(func():
		AudioBank.play_ui("click")
		callback.call()
		refresh())
	add_child(button)
	return button


func _flip(key: String) -> void:
	Settings.set(key, not Settings.get(key))
	# The jet in flight keeps its own switch, which the M key changes too.
	if key == "mouse_flight" and is_instance_valid(Global.jet):
		Global.jet.mouse_flight = Settings.mouse_flight
	Settings.apply_settings()
	Settings._save_settings()


func _set_volume(value: float) -> void:
	Settings.volume = value
	Settings.apply_settings()
	Settings._save_settings()


func refresh() -> void:
	quality.text = Settings.QUALITY_NAMES[Settings.quality]
	for key: String in switches:
		switches[key].text = "ON" if Settings.get(key) else "OFF"
	volume.set_value_no_signal(Settings.volume)
