extends CanvasLayer
## In-flight pause and settings overlay.

signal resumed

var mode_name: String
var in_mission := false
var locked := false # Set once a mission has ended, when its report takes over.

var _root: Control
var _continue_button: Button
var _retry_button: Button
var _restart_button: Button
var _quality_button: Button
var _fullscreen_button: Button
var _mouse_button: Button
var _volume: HSlider


func _ready() -> void:
	layer = 30
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	visible = false


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause") and not locked:
		get_viewport().set_input_as_handled()
		if get_tree().paused:
			resume()
		else:
			pause()


func pause() -> void:
	visible = true
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	AudioBank.play_ui("click")
	_refresh_labels()
	if _continue_button:
		_continue_button.call_deferred("grab_focus")


func resume() -> void:
	visible = false
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	resumed.emit()


func _build() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)

	var shade := ColorRect.new()
	shade.color = Color(0.01, 0.03, 0.035, 0.72)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(shade)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(center)

	var panel := PanelContainer.new()
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.035, 0.055, 0.06, 0.96)
	panel_style.border_color = Color(0.35, 0.85, 0.6, 0.55)
	panel_style.set_border_width_all(1)
	panel_style.set_corner_radius_all(6)
	panel_style.content_margin_left = 40.0
	panel_style.content_margin_right = 40.0
	panel_style.content_margin_top = 28.0
	panel_style.content_margin_bottom = 28.0
	panel.add_theme_stylebox_override("panel", panel_style)
	center.add_child(panel)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	column.custom_minimum_size = Vector2(380.0, 0.0)
	panel.add_child(column)

	var title := Label.new()
	title.text = "PAUSED"
	title.add_theme_font_size_override("font_size", 34)
	title.add_theme_color_override("font_color", Color(0.85, 1.0, 0.9))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(title)

	var subtitle := Label.new()
	var aircraft_catalog := preload("res://scripts/player/aircraft_catalog.gd")
	var active_aircraft := aircraft_catalog.get_by_id(Settings.selected_aircraft)
	subtitle.text = "%s  //  %s" % [mode_name.to_upper(), active_aircraft.get("short_name", "F-35A")]
	subtitle.add_theme_font_size_override("font_size", 12)
	subtitle.add_theme_color_override("font_color", Color(0.55, 0.75, 0.65))
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(subtitle)
	column.add_child(HSeparator.new())

	_continue_button = _button(column, "CONTINUE FLIGHT", resume)
	_quality_button = _button(column, "QUALITY: HIGH", func(): Settings.cycle_quality(1))
	_mouse_button = _button(column, "MOUSE FLIGHT: OFF", _toggle_mouse)
	_fullscreen_button = _button(column, "FULLSCREEN: OFF", _toggle_fullscreen)

	var volume_row := HBoxContainer.new()
	var volume_label := Label.new()
	volume_label.text = "VOLUME"
	volume_label.add_theme_font_size_override("font_size", 12)
	volume_label.custom_minimum_size = Vector2(110.0, 0.0)
	volume_row.add_child(volume_label)
	_volume = HSlider.new()
	_volume.min_value = 0.0
	_volume.max_value = 1.0
	_volume.step = 0.05
	_volume.value = Settings.volume
	_volume.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_volume.value_changed.connect(func(v: float): Settings.volume = v; Settings.apply_settings(); Settings._save_settings())
	volume_row.add_child(_volume)
	column.add_child(volume_row)
	column.add_child(HSeparator.new())

	_retry_button = _button(column, "RETRY FROM CHECKPOINT", _retry)
	_restart_button = _button(column, "RESTART FLIGHT", _restart)
	_button(column, "MAIN MENU", _to_menu)
	_button(column, "QUIT TO DESKTOP", func(): get_tree().quit())

	var hint := Label.new()
	hint.text = "W/S pitch  A/D roll  Q/E rudder  SHIFT throttle  SPACE missile  RMB cannon  G/RSB flares  C/X camera"
	hint.add_theme_font_size_override("font_size", 10)
	hint.add_theme_color_override("font_color", Color(0.5, 0.68, 0.6))
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.custom_minimum_size = Vector2(380.0, 0.0)
	column.add_child(hint)
	_refresh_labels()


func _button(parent: Node, text: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(0, 38)
	button.add_theme_font_size_override("font_size", 14)
	button.pressed.connect(func():
		AudioBank.play_ui("click")
		callback.call()
		_refresh_labels())
	parent.add_child(button)
	return button


func _toggle_mouse() -> void:
	Settings.mouse_flight = not Settings.mouse_flight
	var jet: Node3D = Global.jet
	if is_instance_valid(jet):
		jet.set("mouse_flight", Settings.mouse_flight)
	Settings._save_settings()
	_refresh_labels()


func _toggle_fullscreen() -> void:
	Settings.fullscreen = not Settings.fullscreen
	Settings.apply_settings()
	Settings._save_settings()
	_refresh_labels()


func _refresh_labels() -> void:
	if _quality_button == null or _fullscreen_button == null or _mouse_button == null:
		return
	_quality_button.text = "QUALITY: %s" % Settings.QUALITY_NAMES[Settings.quality]
	_mouse_button.text = "MOUSE FLIGHT: %s" % ("ON" if Settings.mouse_flight else "OFF")
	_fullscreen_button.text = "FULLSCREEN: %s" % ("ON" if Settings.fullscreen else "OFF")
	if _volume:
		_volume.value = Settings.volume
	if _restart_button:
		_retry_button.visible = in_mission and not Campaign.checkpoint.is_empty()
		_restart_button.text = "RESTART MISSION" if in_mission else "RESTART FLIGHT"


func _restart() -> void:
	Campaign.clear_checkpoint()
	_retry()


func _retry() -> void:
	get_tree().paused = false
	get_tree().reload_current_scene()


func _to_menu() -> void:
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().change_scene_to_file("res://scenes/ui/main_menu.tscn")
