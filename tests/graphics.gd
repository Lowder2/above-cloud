extends Node
## Run with --headless --fixed-fps 60 res://tests/graphics.tscn.
## Covers presets, saving, the resolutions on offer, the settings page, what the options change in
## a flight, and the advice of the performance check. Without --headless it also moves the window.

const GRAPHICS := preload("res://scripts/world/graphics.gd")
const SETTINGS := preload("res://scripts/autoload/settings.gd")
const LIST := preload("res://scripts/ui/settings_list.gd")
const BENCHMARK := preload("res://scripts/ui/benchmark.gd")
const FLIGHT := preload("res://scenes/flight/free_flight.tscn")

var failures := 0


func _ready() -> void:
	Settings.config_path = "user://graphics_test_%d.cfg" % OS.get_process_id()
	Settings.prepare_capture() # Not with what the player chose.
	_run.call_deferred()


func _check(label: String, success: bool) -> void:
	if not success:
		failures += 1
	print("PASS " if success else "FAIL ", label)


func _run() -> void:
	_presets()
	_saving()
	_resolutions()
	_advice()
	await _page()
	await _flight()
	if DisplayServer.get_name() != "headless":
		await _window()
	if FileAccess.file_exists(Settings.config_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.config_path))
	print("GRAPHICS RESULT fail=", failures)
	get_tree().quit(1 if failures else 0)


func _presets() -> void:
	var complete := GRAPHICS.OPTIONS.values().all(func(option):
		return option.presets.size() == 4 and option.presets.all(func(choice): return choice >= 0 and choice < option.choices.size()))
	_check("Every option has a choice for every preset", complete)
	_check("Presets are recognized", range(4).all(func(level): return GRAPHICS.preset_of(GRAPHICS.preset(level)) == level))
	_check("No option gets cheaper from Low to Ultra", GRAPHICS.OPTIONS.values().all(func(option): return range(3).all(func(i): return option.presets[i] <= option.presets[i + 1])))
	var own := GRAPHICS.preset(2)
	own.clouds = 0
	_check("Changing one option makes it the player's own", GRAPHICS.preset_of(own) == -1 and GRAPHICS.preset_name(own) == "CUSTOM")
	_check("Broken choices are repaired", GRAPHICS.normalize({"clouds": 99, "shadows": "much", "trees": -3, "other": 1}, 1) == GRAPHICS.preset(1).merged({"clouds": 3, "trees": 0}, true))


func _write(values: Dictionary) -> Node:
	var file := ConfigFile.new()
	for key: String in values:
		file.set_value(key.get_slice("/", 0), key.get_slice("/", 1), values[key])
	file.save(Settings.config_path)
	var read := SETTINGS.new()
	read.config_path = Settings.config_path
	read._load_settings()
	return read


func _saving() -> void:
	var read := _write({"video/quality": 3, "video/fullscreen": true})
	_check("An older save keeps its quality and fullscreen", GRAPHICS.preset_of(read.graphics) == 3 and read.display_mode == SETTINGS.Display.BORDERLESS and not read.first_start)
	read.free()
	read = _write({"video/quality": 0, "video/fullscreen": false})
	_check("or its window", GRAPHICS.preset_of(read.graphics) == 0 and read.display_mode == SETTINGS.Display.WINDOWED)
	read.graphics.clouds = 2
	read.resolution = Vector2i(1600, 900)
	read.render_scale = 0.75
	read.vsync = false
	read.frame_limit = 144
	read.monitor = 1
	read._save_settings()
	var again := SETTINGS.new()
	again.config_path = Settings.config_path
	again._load_settings()
	_check("Everything is saved and read", ["graphics", "display_mode", "resolution", "render_scale", "vsync", "frame_limit", "monitor", "brightness"].all(func(key): return again.get(key) == read.get(key)))
	again.config_path = "user://nothing_here.cfg"
	again._load_settings()
	_check("Without a save it is the first start", again.first_start)
	again.free()
	read.free()


func _resolutions() -> void:
	var full := SETTINGS.fitting_resolutions(Vector2i(2560, 1440), Vector2i(2560, 1400), false)
	_check("A 1440p monitor offers 720p up to its own size", full[0] == Vector2i(1280, 720) and full[-1] == Vector2i(2560, 1440) and full.has(Vector2i(1920, 1080)))
	var window := SETTINGS.fitting_resolutions(Vector2i(2560, 1440), Vector2i(2560, 1400), true)
	_check("but no window as large as the screen", window[-1] == Vector2i(1920, 1080))
	for screen: Vector2i in [Vector2i(1920, 1200), Vector2i(3440, 1440), Vector2i(1366, 768), Vector2i(3000, 2000), Vector2i(1080, 1920), Vector2i(800, 600)]:
		var sizes := SETTINGS.fitting_resolutions(screen, screen - Vector2i(0, 48), false)
		var frames := SETTINGS.fitting_resolutions(screen, screen - Vector2i(0, 48), true)
		_check("%d × %d has %s" % [screen.x, screen.y, sizes.size()], sizes[-1] == screen and frames.size() > 0 and frames[-1].x < screen.x
			and sizes.all(func(size): return absf(size.aspect() / screen.aspect() - 1.0) < 0.02 and size.x <= screen.x))


func _advice() -> void:
	_check("A fast computer gets Ultra", BENCHMARK.advise({3: 200.0, 2: 260.0, 1: 300.0, 0: 400.0}) == {"preset": 3, "render_scale": 1.0, "rate": 200.0})
	_check("The highest preset with room to spare wins", BENCHMARK.advise({3: 62.0, 2: 90.0, 1: 110.0, 0: 160.0}).preset == 2)
	# As measured on an Intel UHD at 1440p, where 67% then ran at 63.
	var slow: Dictionary = BENCHMARK.advise({3: 17.0, 2: 25.0, 1: 27.0, 0: 41.4}, 90.8)
	_check("A slow one gets Low and a smaller picture: %d%% at %d FPS" % [slow.render_scale * 100.0, slow.rate], slow.preset == 0 and slow.render_scale == 0.67 and absf(slow.rate - 65.0) < 6.0)
	_check("down to half the size", BENCHMARK.advise({3: 2.0, 2: 3.0, 1: 4.0, 0: 5.0}, 9.0).render_scale == 0.5)
	_check("Where the processor is the limit, a smaller picture is no cure", BENCHMARK.advise({3: 65.0, 2: 66.0, 1: 66.0, 0: 67.0}, 67.0).render_scale == 1.0)


func _press(action: StringName) -> void:
	for down in [true, false]:
		var event := InputEventAction.new()
		event.action = action
		event.pressed = down
		Input.parse_input_event(event)
		Input.flush_buffered_events()
	await get_tree().process_frame


func _page() -> void:
	Settings.graphics = GRAPHICS.preset(2)
	var list := LIST.new()
	add_child(list)
	list.show_tab(1)
	await get_tree().process_frame
	_check("One tab is open at a time", list.tabs.filter(func(tab): return tab.button_pressed).size() == 1 and list._pages.filter(func(page): return page.visible).size() == 1)
	list.choices.clouds.grab_focus()
	await _press(&"ui_right")
	_check("Right chooses the next one and keeps the focus", Settings.graphics.clouds == 3 and list.choices.clouds.text == "ULTRA" and list.choices.clouds.has_focus())
	_check("The preset turns into your own", list.choices.preset.text == "CUSTOM")
	await _press(&"ui_right")
	_check("The last one stays", Settings.graphics.clouds == 3)
	await _press(&"ui_left")
	_check("Going back restores the preset", list.choices.preset.text == "HIGH")
	list.choices.glow.grab_focus()
	await _press(&"ui_accept")
	await _press(&"ui_accept")
	_check("Accept goes around", Settings.graphics.glow == 1)
	list.choices.preset.chosen.emit(0)
	_check("A preset sets all options", Settings.graphics == GRAPHICS.preset(0) and list.choices.clouds.text == "LOW")
	_check("The choice is saved", FileAccess.file_exists(Settings.config_path))
	list.choices.frame_limit.chosen.emit(1)
	_check("The limit holds", Engine.max_fps == 60)
	Settings.frame_limit = 0
	Settings.apply_settings()
	list.queue_free()


func _flight() -> void:
	Settings.battlegrounds.free_flight = {}
	Settings.graphics = GRAPHICS.preset(2)
	var world: Node3D = FLIGHT.instantiate()
	add_child(world)
	for i in 4:
		await get_tree().process_frame
	get_tree().paused = true # As from the pause menu.
	var trees: Node3D = world.terrain.scenery
	var usual: float = trees._layers[1].reach
	var drawn: int = trees._layers[1].drawn.size()
	Settings.graphics = {"smoothing": 0, "filtering": 0, "shadows": 0, "clouds": 0, "rays": 0, "trees": 0, "distance": 0, "glow": 0, "blur": 0}
	Settings.brightness = 1.2
	Settings.apply_settings()
	Settings.notify_graphics()
	_check("Shadows, glow and sun shafts turn off in flight", not world.sun.shadow_enabled and not world.environment.glow_enabled and world.clouds._ray_steps == 0)
	_check("Trees move closer, also while paused", trees._layers[1].reach < usual * 0.6 and trees._layers[1].drawn.size() < drawn)
	_check("The picture gets brighter", is_equal_approx(world.environment.adjustment_brightness, 1.2))
	_check("The window drops its smoothing", get_window().msaa_3d == Viewport.MSAA_DISABLED and get_window().screen_space_aa == Viewport.SCREEN_SPACE_AA_DISABLED)
	Settings.brightness = 1.0
	Settings.graphics = GRAPHICS.preset(2)
	Settings.apply_settings()
	Settings.notify_graphics()
	_check("and all of it comes back", world.sun.shadow_enabled and world.environment.glow_enabled and world.clouds._ray_steps > 0 and trees._layers[1].reach == usual and trees._layers[1].drawn.size() == drawn)
	get_tree().paused = false
	world.queue_free()
	await get_tree().process_frame


# --- With a window ---

func _window() -> void:
	var window := get_window()
	for screen in DisplayServer.get_screen_count():
		var size := DisplayServer.screen_get_size(screen)
		Settings.monitor = screen
		Settings.resolution = Vector2i.ZERO
		Settings.display_mode = Settings.Display.BORDERLESS
		await _settle()
		_check("Fullscreen covers monitor %d, %s: %s" % [screen + 1, size, window.size], window.current_screen == screen and window.size == size and is_equal_approx(window.scaling_3d_scale, 1.0))
		Settings.resolution = Settings.resolutions()[0]
		await _settle()
		_check("A lower resolution draws %s and keeps the window" % Settings.view_size(), window.size == size and absi(Settings.view_size().y - Settings.resolution.y) <= 1)
		Settings.display_mode = Settings.Display.WINDOWED
		await _settle()
		_check("The window gets that size", window.mode == Window.MODE_WINDOWED and window.size == Settings.resolution and window.current_screen == screen and is_equal_approx(window.scaling_3d_scale, 1.0))
		window.position += Vector2i(30, 20)
		await _settle()
		var at := window.position
		Settings.volume = 0.5
		await _settle()
		_check("and stays where it was put", window.position == at)
	Settings.display_mode = Settings.Display.EXCLUSIVE
	await _settle()
	_check("Exclusive fullscreen works", window.mode == Window.MODE_EXCLUSIVE_FULLSCREEN)
	for on: bool in [true, false]:
		Settings.vsync = on
		await _settle()
		_check("V-Sync turns %s" % ("on" if on else "off"), (DisplayServer.window_get_vsync_mode() != DisplayServer.VSYNC_DISABLED) == on)


func _settle() -> void:
	Settings.apply_settings()
	for i in 20:
		await get_tree().process_frame
