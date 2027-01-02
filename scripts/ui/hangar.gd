extends "res://scripts/ui/menu_page.gd"
## Choosing the aircraft. Opened with a sortie, it ends in take-off. Opened from the main menu,
## it only changes the selection. The choice is saved at once.

const STAGE := preload("res://scripts/world/hangar_stage.gd")
const CATALOG := preload("res://scripts/player/aircraft_catalog.gd")
const ENDLESS := preload("res://scripts/world/endless_setup.gd")
const ENDLESS_SCENE := "res://scenes/flight/endless_dogfight.tscn"
const STATS := {"speed": "Speed", "agility": "Agility", "accel": "Acceleration", "stability": "Stability", "post_stall": "Post-stall"}
const BROWSE_DELAY := 0.16 # Seconds, so that running down the list skips the jets between.

var stage := STAGE.new()
var go_button: Button
var type_buttons := {} # Model folder to its button.
var paint_buttons := {} # Aircraft ID to its button, for the current type.
var _types := CATALOG.by_type()
var _last_paint := {} # Model folder to the ID last chosen there.
var _name: Label
var _role: Label
var _description: Label
var _warning: Label
var _special: Label
var _bars := {}
var _paints: HBoxContainer
var _paint_title: Label
var _shot_title: Label
var _shot_text: Label
var _dark := ColorRect.new()
var _browse_left := 0.0
var _browse_type := ""


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().paused = false
	add_child(stage)
	_dark.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_dark.color = STYLE.INK
	_dark.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_dark)
	_build_header_shade()
	var flying := not Global.sortie.is_empty()
	var body := _build_page("HANGAR", "Choose your aircraft for %s." % Global.sortie.title.capitalize() if flying else "Choose the aircraft you fly.", 0.0)
	var columns := _line(body, 0)
	columns.size_flags_vertical = SIZE_EXPAND_FILL
	_build_list(columns)
	_build_caption(columns)
	_build_details(columns)
	_button(back_actions, "BACK", Loading.to_menu, 150)
	go_button = _button(next_actions, "TAKE OFF" if flying else "DONE", Global.launch_sortie if flying else Loading.to_menu, 260, &"Primary")
	stage.shot_changed.connect(_caption)
	choose(CATALOG.get_by_id(Settings.selected_aircraft).id)
	go_button.grab_focus.call_deferred()


## The title may stand in front of the bright door.
func _build_header_shade() -> void:
	var fade := GradientTexture2D.new()
	fade.gradient = Gradient.new()
	fade.gradient.set_color(0, Color(STYLE.INK, 0.9))
	fade.gradient.set_color(1, Color(STYLE.INK, 0.0))
	fade.fill_to = Vector2(0, 1)
	var shade := TextureRect.new()
	shade.texture = fade
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.mouse_filter = MOUSE_FILTER_IGNORE
	shade.anchor_right = 1.0
	shade.anchor_bottom = 0.32
	add_child(shade)


func _build_list(parent: Control) -> void:
	var list := _panel(parent, 4)
	list.custom_minimum_size.x = 330
	list.get_parent().size_flags_vertical = SIZE_SHRINK_CENTER
	var group := ButtonGroup.new()
	for folder: String in _types:
		var plain: Dictionary = _types[folder][0]
		var button := _button(list, plain.name, _confirm.bind(folder), 0, &"Entry")
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.toggle_mode = true
		button.button_group = group
		button.focus_entered.connect(_browse.bind(folder))
		type_buttons[folder] = button


func _build_caption(parent: Control) -> void:
	var middle := _stack(parent, 0)
	middle.size_flags_horizontal = SIZE_EXPAND_FILL
	middle.alignment = BoxContainer.ALIGNMENT_END
	var box := _panel(middle, 0)
	box.get_parent().size_flags_horizontal = SIZE_SHRINK_CENTER
	_shot_title = _label(box, "", &"Heading")
	_shot_text = _label(box, "")
	for label: Label in [_shot_title, _shot_text]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


func _build_details(parent: Control) -> void:
	var details := _panel(parent, 14)
	details.custom_minimum_size.x = 380
	details.get_parent().size_flags_vertical = SIZE_SHRINK_CENTER
	_name = _label(details, "", &"Heading")
	_name.add_theme_font_size_override("font_size", 40)
	_role = _paragraph(details, "", &"Caption")
	_description = _paragraph(details, "")
	_special = _paragraph(details, "")
	_warning = _paragraph(details, ENDLESS.ATTACKER_WARNING)
	_warning.add_theme_color_override("font_color", STYLE.AMBER)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 20)
	grid.add_theme_constant_override("v_separation", 6)
	details.add_child(grid)
	for stat: String in STATS:
		_label(grid, STATS[stat], &"Caption").custom_minimum_size.x = 120
		var bar := ProgressBar.new()
		bar.show_percentage = false
		bar.custom_minimum_size.y = 6
		bar.size_flags_horizontal = SIZE_EXPAND_FILL
		bar.size_flags_vertical = SIZE_SHRINK_CENTER
		grid.add_child(bar)
		_bars[stat] = bar
	_paint_title = _label(details, "Paint scheme", &"Caption")
	_paints = _line(details, 8)


## Focus alone shows an aircraft once it rests for a moment.
func _browse(folder: String) -> void:
	_browse_type = folder
	_browse_left = BROWSE_DELAY


func _confirm(folder: String) -> void:
	_show_type(folder)
	go_button.grab_focus()


func _show_type(folder: String) -> void:
	_browse_left = 0.0
	if CATALOG.get_by_id(Settings.selected_aircraft).model_path.get_base_dir() != folder:
		choose(_last_paint.get(folder, _types[folder][0].id))


func choose(id: String) -> void:
	var spec := CATALOG.get_by_id(id)
	var folder: String = spec.model_path.get_base_dir()
	if Settings.selected_aircraft != id:
		Settings.selected_aircraft = id
		Settings._save_settings()
	_last_paint[folder] = id
	type_buttons[folder].set_pressed_no_signal(true)
	stage.show_aircraft(id)
	_name.text = spec.name
	_role.text = "%s. %s." % [spec.role.capitalize(), spec.flight_profile.handling_label.replace("  •  ", ", ").capitalize()]
	_description.text = spec.description
	var weapon := CATALOG.special(spec)
	_special.text = "Special weapon: %s. %s" % [weapon.name, weapon.text]
	_warning.visible = Global.sortie.get("scene", "") == ENDLESS_SCENE and CATALOG.tactics(id) == "attack"
	for stat: String in _bars:
		var rating := CATALOG.post_stall_rating(spec) if stat == "post_stall" else float(spec.flight_profile.stats[stat])
		create_tween().tween_property(_bars[stat], "value", rating, 0.35).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_list_paints(folder, id)


func _list_paints(folder: String, chosen: String) -> void:
	var schemes: Array = _types[folder]
	if not paint_buttons.has(chosen):
		for button in _paints.get_children():
			_paints.remove_child(button)
			button.queue_free()
		paint_buttons.clear()
		var group := ButtonGroup.new()
		for spec: Dictionary in schemes:
			# What the file name adds to the plain model, such as Redline.
			var extra: String = spec.model_path.get_file().get_basename().trim_prefix(schemes[0].model_path.get_file().get_basename())
			var button := _button(_paints, extra.trim_prefix("_").to_upper() if extra else "STANDARD", choose.bind(spec.id), 150, &"Entry")
			button.add_theme_font_size_override("font_size", 22)
			button.toggle_mode = true
			button.button_group = group
			paint_buttons[spec.id] = button
	paint_buttons[chosen].set_pressed_no_signal(true)
	_paint_title.visible = schemes.size() > 1
	_paints.visible = schemes.size() > 1


func _caption(title: String, text: String) -> void:
	_shot_title.text = title
	_shot_text.text = text


func _process(delta: float) -> void:
	_dark.color.a = stage.darkness
	if _browse_left > 0.0:
		_browse_left -= delta
		if _browse_left <= 0.0:
			_show_type(_browse_type)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause"):
		AudioBank.play_ui("click")
		Loading.to_menu()
