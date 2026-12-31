extends Control
## Cinematic main menu: the jet circles above a cloud sea while the camera
## drifts. All visuals are procedural.

const FLIGHT_MODES := [
	{"name": "FREE FLIGHT", "scene": "res://scenes/flight/free_flight.tscn"},
	{"name": "ENDLESS DOGFIGHT", "scene": "res://scenes/flight/endless_dogfight.tscn", "next": "SET UP DOGFIGHT  >"},
	{"name": "CAMPAIGN", "next": "SELECT MISSION  >"},
]
const ENDLESS_MENU := preload("res://scripts/ui/endless_menu.gd")
const CAMPAIGN_MENU := preload("res://scripts/ui/campaign_menu.gd")
const GLB_JET_MODEL := preload("res://scripts/player/glb_jet_model.gd")
const AIRCRAFT_CATALOG := preload("res://scripts/player/aircraft_catalog.gd")
const CLOUD_VOLUME := preload("res://scripts/world/cloud_volume.gd")
const ALTITUDE := 2750.0 # Level with the taller cloud tops.

var _world: Node3D
var _jet: Node3D
var _jet_scale := 2.2
var _camera: Camera3D
var _sky_material: ShaderMaterial
var _env: Environment
var _sun: DirectionalLight3D
var _clouds: CLOUD_VOLUME
var _time := 0.0
var _hangar_cam_blend := 0.0
var _controls_panel: PanelContainer
var _hangar_panel: PanelContainer
var _hangar_list: VBoxContainer
var _hangar_buttons: Dictionary = {}
var _hangar_role_label: Label
var _hangar_propulsion_label: Label
var _hangar_source_label: Label
var _hangar_desc_label: Label
var _hangar_stat_bars: Dictionary = {}
var _hangar_warning_label: Label
var _hangar_deploy_button: Button
var _mode_selector: OptionButton
var _endless_menu: ENDLESS_MENU
var _campaign_menu: CAMPAIGN_MENU
var _front_page: Control
var _aircraft_button: Button
var _badge_label: Label
var _deploy_button: Button
var _quality_label: Button
var _music: AudioStreamPlayer
var _aircraft_list: Array[Dictionary] = []
var _selected_id: String = ""


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().paused = false
	add_to_group("quality")
	_aircraft_list = AIRCRAFT_CATALOG.get_all()
	_selected_id = AIRCRAFT_CATALOG.get_by_id(Settings.selected_aircraft).id
	_build_backdrop()
	_build_ui()
	_music = AudioStreamPlayer.new()
	_music.bus = &"Music"
	_music.stream = AudioBank.stream("drone")
	_music.volume_db = -17.0
	add_child(_music)
	_music.play()
	on_quality_changed(Settings.quality)
	_intro_animation()


func _exit_tree() -> void:
	if _music:
		_music.stop()
		_music.stream = null


func _build_backdrop() -> void:
	_world = Node3D.new()
	add_child(_world)
	move_child(_world, 0)
	var world := _world

	_env = Environment.new()
	_env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	_sky_material = ShaderMaterial.new()
	_sky_material.shader = preload("res://shaders/sky.gdshader")
	_sky_material.set_shader_parameter("haze_color", Color(0.60, 0.70, 0.82))
	sky.sky_material = _sky_material
	sky.radiance_size = Sky.RADIANCE_SIZE_128
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	_env.sky = sky
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	_env.ambient_light_energy = 0.5
	_env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	_env.tonemap_mode = Environment.TONE_MAPPER_ACES
	_env.glow_enabled = true
	_env.glow_intensity = 0.7
	_env.glow_bloom = 0.12
	_env.fog_enabled = true
	_env.fog_light_color = Color(0.62, 0.72, 0.84)
	_env.fog_density = 0.00022
	_env.fog_aerial_perspective = 0.7
	_env.fog_sky_affect = 0.3
	var world_environment := WorldEnvironment.new()
	world_environment.environment = _env
	world.add_child(world_environment)

	_sun = DirectionalLight3D.new()
	_sun.rotation_degrees = Vector3(-32.0, 142.0, 0.0)
	_sun.light_color = Color(1.0, 0.82, 0.64)
	_sun.light_energy = 1.7
	_sun.shadow_enabled = true
	_sun.directional_shadow_max_distance = 800.0
	world.add_child(_sun)
	_sky_material.set_shader_parameter("sun_direction", _sun.global_basis.z.normalized())
	_sky_material.set_shader_parameter("sun_color", Color(1.0, 0.82, 0.62))

	var ocean := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(22000, 22000)
	plane.subdivide_width = 110
	plane.subdivide_depth = 110
	ocean.mesh = plane
	var ocean_material := ShaderMaterial.new()
	ocean_material.shader = preload("res://shaders/ocean.gdshader")
	ocean_material.set_shader_parameter("sky_tint", Color(0.7, 0.78, 0.88))
	ocean.material_override = ocean_material
	ocean.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ocean.position.y = -120.0
	world.add_child(ocean)

	_clouds = CLOUD_VOLUME.new()
	world.add_child(_clouds)
	_clouds.set_lighting(_sun.global_basis.z, Color(1.0, 0.86, 0.70))

	_spawn_preview_jet(_selected_id)

	var probe := ReflectionProbe.new()
	probe.size = Vector3(1700, 900, 1700)
	probe.position = Vector3(0, ALTITUDE - 70.0, 0)
	probe.update_mode = ReflectionProbe.UPDATE_ALWAYS
	probe.intensity = 0.7
	probe.box_projection = true
	probe.cull_mask &= ~CLOUD_VOLUME.RENDER_LAYER
	world.add_child(probe)

	_camera = Camera3D.new()
	_camera.fov = 58.0
	_camera.far = 24000.0
	_camera.near = 0.5
	world.add_child(_camera)
	_camera.current = true
	_camera.position = Vector3(-40, ALTITUDE - 20.0, -160)




func _build_ui() -> void:
	_front_page = Control.new()
	_front_page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_front_page)
	var gradient := Gradient.new()
	gradient.set_color(0, Color(0.01, 0.03, 0.05, 0.72))
	gradient.set_color(1, Color(0.01, 0.03, 0.05, 0.06))
	gradient.add_point(0.55, Color(0.01, 0.03, 0.05, 0.0))
	var gradient_texture := GradientTexture2D.new()
	gradient_texture.gradient = gradient
	gradient_texture.width = 4
	gradient_texture.height = 256
	gradient_texture.fill_from = Vector2(0, 0)
	gradient_texture.fill_to = Vector2(0, 1)
	var shade := TextureRect.new()
	shade.texture = gradient_texture
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_front_page.add_child(shade)

	var bottom_shade := ColorRect.new()
	bottom_shade.color = Color(0.01, 0.03, 0.04, 0.55)
	bottom_shade.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bottom_shade.offset_top = -420.0
	bottom_shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_front_page.add_child(bottom_shade)

	var title_block := VBoxContainer.new()
	title_block.position = Vector2(64, 76)
	title_block.add_theme_constant_override("separation", 4)
	_front_page.add_child(title_block)

	var title := Label.new()
	title.text = "ABOVE"
	title.add_theme_font_size_override("font_size", 104)
	title.add_theme_color_override("font_color", Color(0.94, 0.98, 0.97))
	title.add_theme_constant_override("outline_size", 14)
	title.add_theme_color_override("font_outline_color", Color(0.0, 0.02, 0.03, 0.6))
	title_block.add_child(title)

	var title2 := Label.new()
	title2.text = "CLOUD"
	title2.add_theme_font_size_override("font_size", 104)
	title2.add_theme_color_override("font_color", Color(0.98, 0.38, 0.11))
	title2.add_theme_constant_override("outline_size", 14)
	title2.add_theme_color_override("font_outline_color", Color(0.0, 0.02, 0.03, 0.6))
	title_block.add_child(title2)

	var rule := ColorRect.new()
	rule.color = Color(0.98, 0.38, 0.11, 0.9)
	rule.custom_minimum_size = Vector2(250, 3)
	rule.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	title_block.add_child(rule)

	var subtitle := Label.new()
	subtitle.text = "AIR COMBAT PROTOTYPE"
	subtitle.add_theme_font_size_override("font_size", 15)
	subtitle.add_theme_color_override("font_color", Color(0.10, 0.22, 0.28))
	subtitle.add_theme_constant_override("outline_size", 4)
	subtitle.add_theme_color_override("font_outline_color", Color(0.95, 0.98, 0.97, 0.65))
	title_block.add_child(subtitle)

	var menu := VBoxContainer.new()
	menu.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	menu.offset_left = 64.0
	menu.offset_bottom = -54.0
	menu.offset_top = -326.0
	menu.add_theme_constant_override("separation", 9)
	_front_page.add_child(menu)

	_deploy_button = _menu_button(menu, "DEPLOY", _open_hangar, true)
	_aircraft_button = _menu_button(menu, "AIRCRAFT: ...", _open_hangar)
	_menu_button(menu, "CONTROLS", _toggle_controls)
	_quality_label = _menu_button(menu, "QUALITY: HIGH", _cycle_quality)
	_menu_button(menu, "QUIT", func(): get_tree().quit())
	_deploy_button.call_deferred("grab_focus")

	var footer := Label.new()
	footer.text = "GODOT 4.8  //  MOBILE RENDERER  //  PROCEDURAL WORLD"
	footer.add_theme_font_size_override("font_size", 11)
	footer.add_theme_color_override("font_color", Color(0.55, 0.68, 0.64))
	footer.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	footer.offset_left = -460.0
	footer.offset_top = -38.0
	footer.offset_right = -40.0
	footer.offset_bottom = -18.0
	footer.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_front_page.add_child(footer)

	_badge_label = Label.new()
	_badge_label.add_theme_font_size_override("font_size", 12)
	_badge_label.add_theme_color_override("font_color", Color(0.8, 0.9, 0.86))
	_badge_label.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_badge_label.offset_left = -360.0
	_badge_label.offset_top = 44.0
	_badge_label.offset_right = -44.0
	_badge_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_front_page.add_child(_badge_label)

	_build_controls_panel()
	_build_hangar_panel()
	_endless_menu = ENDLESS_MENU.new()
	add_child(_endless_menu)
	_endless_menu.cancelled.connect(_open_hangar)
	_endless_menu.deployed.connect(func(setup: Dictionary):
		Settings.endless_setup = setup
		_start_flight())
	_campaign_menu = CAMPAIGN_MENU.new()
	add_child(_campaign_menu)
	_campaign_menu.cancelled.connect(_open_hangar)
	_campaign_menu.chosen.connect(func(mission_id: String):
		_save_aircraft()
		Campaign.play(mission_id))
	_refresh_aircraft_ui()


func _build_controls_panel() -> void:
	_controls_panel = PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.02, 0.045, 0.05, 0.94)
	style.border_color = Color(0.9, 0.4, 0.14, 0.7)
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.content_margin_left = 26.0
	style.content_margin_right = 26.0
	style.content_margin_top = 20.0
	style.content_margin_bottom = 20.0
	_controls_panel.add_theme_stylebox_override("panel", style)
	_controls_panel.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	_controls_panel.offset_left = -450.0
	_controls_panel.offset_top = -175.0
	_controls_panel.offset_right = -64.0
	_controls_panel.offset_bottom = 175.0
	_controls_panel.visible = false
	add_child(_controls_panel)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 7)
	_controls_panel.add_child(column)

	var header := Label.new()
	header.text = "CONTROLS"
	header.add_theme_font_size_override("font_size", 22)
	header.add_theme_color_override("font_color", Color(0.98, 0.5, 0.2))
	column.add_child(header)

	var lines := [
		"W / S      nose down / up (pitch)",
		"A / D      roll left / right",
		"Q / E      rudder left / right",
		"SHIFT      throttle up (afterburner)",
		"CTRL       throttle down",
		"SPACE / LMB      fire missile (locks on)",
		"RMB / F          fire cannon",
		"G          drop flares (4s cooldown)",
		"C          chase / cockpit camera",
		"M          toggle mouse flight",
		"R          respawn      ESC  pause & settings",
	]
	for line in lines:
		var label := Label.new()
		label.text = line
		label.add_theme_font_size_override("font_size", 12)
		label.add_theme_color_override("font_color", Color(0.75, 0.88, 0.83))
		column.add_child(label)

	var note := Label.new()
	note.text = "Gamepad: L-Stick pitch/roll, LB/RB yaw, LT/RT brake/throttle, A gun, B missile, X camera, Y (hold) target cam, R-Stick look, RSB (R3) flares."
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_theme_font_size_override("font_size", 11)
	note.add_theme_color_override("font_color", Color(0.55, 0.7, 0.66))
	column.add_child(note)


func _menu_button(parent: Node, text: String, callback: Callable, primary := false) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(270, 40)
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.add_theme_font_size_override("font_size", 15)
	button.add_theme_color_override("font_color", Color(0.92, 0.97, 0.95) if primary else Color(0.75, 0.87, 0.82))
	button.add_theme_color_override("font_hover_color", Color(1, 1, 1))
	button.add_theme_color_override("font_focus_color", Color(1, 1, 1))
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.03, 0.06, 0.06, 0.8) if not primary else Color(0.75, 0.26, 0.06, 0.9)
	normal.border_color = Color(0.9, 0.4, 0.14, 0.85)
	normal.border_width_left = 4
	normal.content_margin_left = 16.0
	button.add_theme_stylebox_override("normal", normal)
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color(0.13, 0.2, 0.18, 0.92) if not primary else Color(0.95, 0.38, 0.1, 0.95)
	button.add_theme_stylebox_override("hover", hover)
	var focus := hover.duplicate() as StyleBoxFlat
	focus.border_color = Color(1.0, 0.75, 0.4)
	button.add_theme_stylebox_override("focus", focus)
	button.pressed.connect(func(): AudioBank.play_ui("click"); callback.call())
	parent.add_child(button)
	return button


func _cycle_quality() -> void:
	Settings.cycle_quality(1)
	_refresh_quality()


func _refresh_quality() -> void:
	_quality_label.text = "QUALITY: %s" % Settings.QUALITY_NAMES[Settings.quality]


func _build_hangar_panel() -> void:
	_hangar_panel = PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.02, 0.045, 0.05, 0.94)
	style.border_color = Color(0.95, 0.42, 0.14, 0.8)
	style.set_border_width_all(1)
	style.border_width_left = 3
	style.set_corner_radius_all(4)
	style.content_margin_left = 26.0
	style.content_margin_right = 26.0
	style.content_margin_top = 22.0
	style.content_margin_bottom = 22.0
	_hangar_panel.add_theme_stylebox_override("panel", style)
	_hangar_panel.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	_hangar_panel.offset_left = -496.0
	_hangar_panel.offset_top = -372.0
	_hangar_panel.offset_right = -64.0
	_hangar_panel.offset_bottom = 372.0
	_hangar_panel.visible = false
	add_child(_hangar_panel)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	_hangar_panel.add_child(column)

	var header := Label.new()
	header.text = "SELECT AIRCRAFT"
	header.add_theme_font_size_override("font_size", 24)
	header.add_theme_color_override("font_color", Color(0.98, 0.5, 0.2))
	column.add_child(header)

	var sep1 := ColorRect.new()
	sep1.color = Color(0.95, 0.42, 0.14, 0.35)
	sep1.custom_minimum_size = Vector2(0, 1)
	column.add_child(sep1)

	var scroll := ScrollContainer.new()
	scroll.follow_focus = true
	scroll.custom_minimum_size = Vector2(0, 214)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(scroll)

	_hangar_list = VBoxContainer.new()
	_hangar_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hangar_list.add_theme_constant_override("separation", 8)
	scroll.add_child(_hangar_list)

	_hangar_buttons.clear()
	for entry: Dictionary in _aircraft_list:
		var id: String = entry.id
		var card := Button.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.custom_minimum_size = Vector2(0, 62)
		card.alignment = HORIZONTAL_ALIGNMENT_LEFT
		card.text = "%s\n%s" % [entry.name, entry.source_label]
		card.add_theme_font_size_override("font_size", 14)
		card.pressed.connect(func():
			AudioBank.play_ui("click")
			_select_aircraft(id))
		_hangar_list.add_child(card)
		_hangar_buttons[id] = card

	var info_box := PanelContainer.new()
	var info_style := StyleBoxFlat.new()
	info_style.bg_color = Color(0.01, 0.025, 0.03, 0.8)
	info_style.border_color = Color(0.25, 0.4, 0.38, 0.5)
	info_style.set_border_width_all(1)
	info_style.set_corner_radius_all(3)
	info_style.content_margin_left = 14.0
	info_style.content_margin_right = 14.0
	info_style.content_margin_top = 10.0
	info_style.content_margin_bottom = 10.0
	info_box.add_theme_stylebox_override("panel", info_style)
	column.add_child(info_box)

	var info_col := VBoxContainer.new()
	info_col.add_theme_constant_override("separation", 4)
	info_box.add_child(info_col)

	_hangar_role_label = Label.new()
	_hangar_role_label.add_theme_font_size_override("font_size", 12)
	_hangar_role_label.add_theme_color_override("font_color", Color(0.95, 0.98, 0.96))
	info_col.add_child(_hangar_role_label)

	_hangar_propulsion_label = Label.new()
	_hangar_propulsion_label.add_theme_font_size_override("font_size", 11)
	_hangar_propulsion_label.add_theme_color_override("font_color", Color(0.98, 0.56, 0.25))
	info_col.add_child(_hangar_propulsion_label)

	_hangar_source_label = Label.new()
	_hangar_source_label.add_theme_font_size_override("font_size", 10)
	_hangar_source_label.add_theme_color_override("font_color", Color(0.54, 0.69, 0.65))
	info_col.add_child(_hangar_source_label)

	_hangar_desc_label = Label.new()
	_hangar_desc_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hangar_desc_label.add_theme_font_size_override("font_size", 11)
	_hangar_desc_label.add_theme_color_override("font_color", Color(0.75, 0.87, 0.83))
	info_col.add_child(_hangar_desc_label)

	var stats_grid := GridContainer.new()
	stats_grid.columns = 2
	stats_grid.add_theme_constant_override("h_separation", 12)
	stats_grid.add_theme_constant_override("v_separation", 4)
	info_col.add_child(stats_grid)
	_hangar_stat_bars.clear()
	for stat_key: String in ["speed", "agility", "accel", "stability"]:
		var lbl := Label.new()
		lbl.text = stat_key.to_upper()
		lbl.custom_minimum_size = Vector2(78, 0)
		lbl.add_theme_font_size_override("font_size", 10)
		lbl.add_theme_color_override("font_color", Color(0.62, 0.76, 0.72))
		stats_grid.add_child(lbl)

		var bar := ProgressBar.new()
		bar.min_value = 0.0
		bar.max_value = 100.0
		bar.show_percentage = false
		bar.custom_minimum_size = Vector2(220, 8)
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var bg := StyleBoxFlat.new()
		bg.bg_color = Color(0.08, 0.13, 0.135, 0.9)
		bg.set_corner_radius_all(2)
		var fill := StyleBoxFlat.new()
		fill.bg_color = Color(0.96, 0.44, 0.14, 0.95)
		fill.set_corner_radius_all(2)
		bar.add_theme_stylebox_override("background", bg)
		bar.add_theme_stylebox_override("fill", fill)
		stats_grid.add_child(bar)
		_hangar_stat_bars[stat_key] = bar

	_hangar_warning_label = Label.new()
	_hangar_warning_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hangar_warning_label.add_theme_font_size_override("font_size", 11)
	_hangar_warning_label.add_theme_color_override("font_color", Color(1.0, 0.72, 0.25))
	_hangar_warning_label.visible = false
	info_col.add_child(_hangar_warning_label)

	_build_mode_selector(column)

	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 10)
	column.add_child(actions)

	_hangar_deploy_button = _menu_button(actions, "DEPLOY", _confirm_mode, true)
	_hangar_deploy_button.custom_minimum_size = Vector2(240, 44)
	_hangar_deploy_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var back_btn := _menu_button(actions, "BACK", _close_hangar, false)
	back_btn.custom_minimum_size = Vector2(105, 44)
	back_btn.alignment = HORIZONTAL_ALIGNMENT_CENTER
	var back_normal := StyleBoxFlat.new()
	back_normal.bg_color = Color(0.06, 0.1, 0.105, 0.9)
	back_normal.border_color = Color(0.35, 0.5, 0.48, 0.7)
	back_normal.set_border_width_all(1)
	back_normal.set_corner_radius_all(3)
	back_btn.add_theme_stylebox_override("normal", back_normal)
	var back_hover := back_normal.duplicate() as StyleBoxFlat
	back_hover.bg_color = Color(0.14, 0.22, 0.22, 0.96)
	back_hover.border_color = Color(0.95, 0.5, 0.2, 0.9)
	back_btn.add_theme_stylebox_override("hover", back_hover)
	back_btn.add_theme_stylebox_override("focus", back_hover)


func _build_mode_selector(column: VBoxContainer) -> void:
	var label := Label.new()
	label.text = "FLIGHT MODE"
	label.add_theme_font_size_override("font_size", 12)
	label.add_theme_color_override("font_color", Color(0.98, 0.56, 0.25))
	column.add_child(label)
	_mode_selector = OptionButton.new()
	_mode_selector.custom_minimum_size.y = 38
	_mode_selector.add_theme_font_size_override("font_size", 14)
	for mode: Dictionary in FLIGHT_MODES:
		_mode_selector.add_item(mode.name)
	_mode_selector.item_selected.connect(func(index: int):
		_hangar_deploy_button.text = FLIGHT_MODES[index].get("next", "DEPLOY"))
	column.add_child(_mode_selector)


func _confirm_mode() -> void:
	var mode: Dictionary = FLIGHT_MODES[_mode_selector.selected]
	if not mode.has("next"):
		_start_flight()
		return
	_hangar_panel.hide()
	_front_page.hide()
	if mode.has("scene"):
		_endless_menu.open(_selected_id)
	else:
		_campaign_menu.open()


func _spawn_preview_jet(aircraft_id: String) -> void:
	if _world == null:
		return
	var spec := AIRCRAFT_CATALOG.get_by_id(aircraft_id)
	var prev_pos := Vector3(180, 950, 0)
	var prev_rot := Vector3(0, 90, 0)
	if _jet != null and is_instance_valid(_jet):
		prev_pos = _jet.position
		prev_rot = _jet.rotation
		_world.remove_child(_jet)
		_jet.queue_free()
		_jet = null

	var wrapper := GLB_JET_MODEL.new()
	wrapper.configure(spec)
	_jet = wrapper
	_jet_scale = float(spec.get("menu_scale", 2.2))
	_world.add_child(_jet)
	_jet.scale = Vector3.ONE * _jet_scale
	_jet.position = prev_pos
	_jet.rotation = prev_rot
	_jet.set_afterburner(1.0)


func _select_aircraft(aircraft_id: String) -> void:
	var spec := AIRCRAFT_CATALOG.get_by_id(aircraft_id)
	if _selected_id != spec.id:
		_selected_id = spec.id
		Settings.selected_aircraft = _selected_id
		Settings._save_settings()
		_spawn_preview_jet(_selected_id)
	_refresh_aircraft_ui()


func _refresh_aircraft_ui() -> void:
	var spec := AIRCRAFT_CATALOG.get_by_id(_selected_id)
	if _aircraft_button:
		_aircraft_button.text = "AIRCRAFT: %s" % spec.get("short_name", "F-35A")
	if _badge_label:
		_badge_label.text = "AIRCRAFT: %s" % spec.get("name", "F-35A LIGHTNING II")

	for id: String in _hangar_buttons:
		var card: Button = _hangar_buttons[id]
		var selected := (id == _selected_id)
		var entry := AIRCRAFT_CATALOG.get_by_id(id)
		var prefix := "▶  " if selected else "    "
		card.text = "%s%s\n    %s" % [prefix, entry.name, entry.source_label]
		card.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0) if selected else Color(0.75, 0.86, 0.82))
		card.add_theme_color_override("font_hover_color", Color(1.0, 1.0, 1.0))
		card.add_theme_color_override("font_focus_color", Color(1.0, 1.0, 1.0))

		var normal := StyleBoxFlat.new()
		normal.bg_color = Color(0.22, 0.11, 0.06, 0.92) if selected else Color(0.03, 0.06, 0.065, 0.85)
		normal.border_color = Color(1.0, 0.48, 0.16, 1.0) if selected else Color(0.24, 0.36, 0.35, 0.55)
		normal.set_border_width_all(1)
		normal.border_width_left = 5 if selected else 2
		normal.set_corner_radius_all(3)
		normal.content_margin_left = 12.0
		normal.content_margin_right = 12.0
		normal.content_margin_top = 8.0
		normal.content_margin_bottom = 8.0
		card.add_theme_stylebox_override("normal", normal)

		var hover := normal.duplicate() as StyleBoxFlat
		hover.bg_color = Color(0.32, 0.16, 0.08, 0.96) if selected else Color(0.10, 0.17, 0.17, 0.92)
		hover.border_color = Color(1.0, 0.65, 0.3, 0.95)
		card.add_theme_stylebox_override("hover", hover)

		var focus := hover.duplicate() as StyleBoxFlat
		focus.border_color = Color(1.0, 0.82, 0.45, 1.0)
		card.add_theme_stylebox_override("focus", focus)

	if _hangar_role_label:
		_hangar_role_label.text = "%s  //  %s" % [spec.get("name", ""), spec.get("role", "")]
	var profile: Dictionary = spec.get("flight_profile", {})
	if _hangar_propulsion_label:
		var handling_text := str(profile.get("handling_label", ""))
		_hangar_propulsion_label.text = "%s  //  %s" % [str(spec.get("propulsion", "")), handling_text] if not handling_text.is_empty() else str(spec.get("propulsion", ""))
	if _hangar_source_label:
		_hangar_source_label.text = "SOURCE: %s" % str(spec.get("source_label", ""))
	if _hangar_desc_label:
		_hangar_desc_label.text = str(spec.get("description", ""))
	var stats: Dictionary = profile.get("stats", {})
	for stat_key: String in _hangar_stat_bars:
		var bar: ProgressBar = _hangar_stat_bars[stat_key]
		bar.value = float(stats.get(stat_key, 50.0))
	if _hangar_warning_label:
		var failed_glb: bool = _jet != null and _jet.has_method("is_loaded") and not bool(_jet.is_loaded())
		_hangar_warning_label.visible = failed_glb
		if failed_glb:
			_hangar_warning_label.text = "Model not imported yet. Open the project once in Godot Editor to import %s." % spec.get("model_path", "")


func _open_hangar() -> void:
	_endless_menu.hide()
	_campaign_menu.hide()
	_front_page.show()
	_controls_panel.visible = false
	_hangar_panel.visible = true
	_refresh_aircraft_ui()
	if _hangar_deploy_button:
		_hangar_deploy_button.call_deferred("grab_focus")
	# The list is longer than its box, and has no size until the panel has been laid out.
	await get_tree().process_frame
	(_hangar_list.get_parent() as ScrollContainer).ensure_control_visible(_hangar_buttons[_selected_id])


func _close_hangar() -> void:
	_hangar_panel.visible = false
	if _deploy_button:
		_deploy_button.call_deferred("grab_focus")


func _toggle_controls() -> void:
	var show := not _controls_panel.visible
	_hangar_panel.visible = false
	_controls_panel.visible = show


func _save_aircraft() -> void:
	Settings.selected_aircraft = _selected_id
	Settings._save_settings()


func _start_flight() -> void:
	_save_aircraft()
	get_tree().change_scene_to_file(FLIGHT_MODES[_mode_selector.selected].scene)


func _intro_animation() -> void:
	modulate.a = 0.0
	var tween := create_tween()
	tween.tween_property(self, "modulate:a", 1.0, 0.9)


func _unhandled_input(event: InputEvent) -> void:
	if (_endless_menu.visible or _campaign_menu.visible) and (event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause")):
		_open_hangar()
	elif event.is_action_pressed("pause"):
		if _hangar_panel.visible:
			_close_hangar()
		elif _controls_panel.visible:
			_controls_panel.visible = false


func _process(delta: float) -> void:
	_time += delta
	if _jet == null or _camera == null:
		return
	var angle := _time * 0.16
	var jet_pos := Vector3(cos(angle) * 220.0, ALTITUDE + sin(angle * 1.9) * 26.0, sin(angle) * 220.0)
	var tangent := Vector3(-sin(angle), cos(angle * 1.9) * 0.22, cos(angle)).normalized()
	_jet.position = jet_pos
	_jet.look_at(jet_pos + tangent, Vector3.UP)
	_jet.rotate_object_local(Vector3.BACK, deg_to_rad(-38.0))
	_jet.set_afterburner(1.0)
	if _jet.has_method("set_control_surfaces"):
		_jet.set_control_surfaces(0.24, -0.16, 0.0, 0.0, 0.0, delta)
		# Show swing wings through their whole range.
		_jet.set_airspeed(lerpf(150.0, 450.0, 0.5 - 0.5 * cos(_time * 0.4)), delta)

	var target_blend := 1.0 if _hangar_panel.visible or _endless_menu.visible or _campaign_menu.visible else 0.0
	_hangar_cam_blend = move_toward(_hangar_cam_blend, target_blend, delta * 2.4)
	var b := smoothstep(0.0, 1.0, _hangar_cam_blend)

	var cam_angle := angle - 1.1
	var orbit_cam := Vector3(cos(cam_angle) * 170.0, ALTITUDE - 10.0 + sin(_time * 0.21) * 18.0, sin(cam_angle) * 170.0)
	# Hero showcase angle when picking an aircraft: elevated top-3/4 framing offset so the jet sits clear of the right panel.
	var side_dir := tangent.cross(Vector3.UP).normalized()
	var showcase_cam := jet_pos + tangent * 34.0 + side_dir * 42.0 + Vector3.UP * 36.0
	var cam_right := (jet_pos - showcase_cam).cross(Vector3.UP).normalized()
	var look_target := jet_pos.lerp(jet_pos + cam_right * 14.0, b)

	_camera.position = orbit_cam.lerp(showcase_cam, b)
	_camera.fov = lerpf(58.0, 48.0, b)
	_camera.look_at(look_target, Vector3.UP)


func on_quality_changed(level: int) -> void:
	if _clouds:
		_clouds.set_quality(level)
	if _sun:
		_sun.directional_shadow_max_distance = [250.0, 500.0, 800.0, 1100.0][clampi(level, 0, 3)]
