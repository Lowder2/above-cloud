extends Node
## Global settings + runtime input registration.
## Nodes in the "graphics" group are told with on_graphics_changed() when the player changes how
## the game looks, and read their own options from "graphics".

signal graphics_changed

enum Display {WINDOWED, BORDERLESS, EXCLUSIVE}

const GRAPHICS := preload("res://scripts/world/graphics.gd")
## Offered as far as they fit the monitor and have its shape.
const RESOLUTIONS: Array[Vector2i] = [
	Vector2i(1280, 720), Vector2i(1366, 768), Vector2i(1600, 900), Vector2i(1920, 1080), Vector2i(2560, 1440), Vector2i(3200, 1800), Vector2i(3840, 2160),
	Vector2i(1280, 800), Vector2i(1440, 900), Vector2i(1680, 1050), Vector2i(1920, 1200), Vector2i(2560, 1600), Vector2i(2880, 1800),
	Vector2i(1920, 1280), Vector2i(2160, 1440), Vector2i(2256, 1504), Vector2i(2736, 1824),
	Vector2i(1024, 768), Vector2i(1280, 960), Vector2i(1600, 1200),
	Vector2i(2560, 1080), Vector2i(3440, 1440), Vector2i(3840, 1600), Vector2i(5120, 2160),
	Vector2i(2560, 720), Vector2i(3840, 1080), Vector2i(5120, 1440),
]
const RENDER_SCALES: Array[float] = [0.5, 0.67, 0.75, 0.85, 1.0, 1.25, 1.5]
const FRAME_LIMITS: Array[int] = [30, 60, 90, 120, 144, 165, 240]
const ENDLESS := preload("res://scripts/world/endless_setup.gd")
const WARFARE := preload("res://scripts/world/warfare_setup.gd")
const BATTLEGROUND := preload("res://scripts/world/battleground.gd")
const CATALOG := preload("res://scripts/player/aircraft_catalog.gd")

var config_path := "user://settings.cfg" # Tests use a file of their own.
## What each option in graphics.gd is set to.
var graphics := GRAPHICS.preset(GRAPHICS.Preset.HIGH)
var display_mode := Display.BORDERLESS
var monitor := -1 # -1 stays on the one the window is on.
## Zero follows the monitor. A window gets this size. In fullscreen the 3D view is drawn at this
## size and stretched, and the HUD and the menus stay sharp.
var resolution := Vector2i.ZERO
var render_scale := 1.0 # On top of the resolution.
var vsync := true
var frame_limit := 0 # Frames per second, or 0 for none.
var brightness := 1.0
var auto_exposure := true
var show_fps := true
## Nothing has been saved yet, so the computer has not been measured either.
var first_start := false
var mouse_flight: bool = false
var volume: float = 0.85
var invert_pitch: bool = false
var selected_aircraft: String = "f35a"
## Where and when each mode was last flown, see battleground.gd. Empty leaves it to the stage.
var battlegrounds := {"endless": BATTLEGROUND.DEFAULTS.duplicate(), "free_flight": BATTLEGROUND.DEFAULTS.duplicate(), "warfare": BATTLEGROUND.DEFAULTS.duplicate()}
var endless_setup: Dictionary = ENDLESS.DEFAULTS.duplicate(true)
var warfare_setup: Dictionary = WARFARE.DEFAULTS.duplicate()
## The gamepad last used, or -1 while the player is on keyboard and mouse.
var active_pad := -1
var _shown := [] # The display settings in effect.
var _rumble_strength := 0.0
var _rumble_until := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_register_actions()
	_load_settings()
	apply_settings()
	notify_graphics.call_deferred()


func _input(event: InputEvent) -> void:
	if event is InputEventJoypadButton or (event is InputEventJoypadMotion and absf(event.axis_value) > 0.3):
		active_pad = event.device
	elif event is InputEventKey or event is InputEventMouseButton:
		active_pad = -1


## Shake the gamepad in use. A lighter rumble never cuts a stronger one short.
func rumble(weak: float, strong: float, seconds: float) -> void:
	var now := Time.get_ticks_msec()
	if active_pad < 0 or (now < _rumble_until and weak + strong < _rumble_strength):
		return
	_rumble_strength = weak + strong
	_rumble_until = now + roundi(seconds * 1000.0)
	Input.start_joy_vibration(active_pad, weak, strong, seconds)


func _register_actions() -> void:
	# Keyboard + Ace Combat-style gamepad (Xbox / PlayStation equivalent):
	# Left Stick: pitch (pull down = climb, push up = dive) & roll
	# LB/RB (L1/R1): yaw left / right
	# LT/RT (L2/R2): analog airbrake / throttle & afterburner
	# LT and RT together (L2+R2): AoA limiter off, read in jet_controller.gd
	# A: cannon, B: selected missile, X: switch between missiles and special weapon, Y: target camera, LSB/L3: flares, RSB/R3: area map
	# D-pad down: radio to the team, D-pad up: landing gear. While the radio menu is open, the D-pad chooses, see radio_menu.gd
	# Select/View: camera view, or respawn after a crash
	var bindings := {
		"ui_accept": [_btn(JOY_BUTTON_A)],
		"ui_cancel": [_btn(JOY_BUTTON_B)],
		"pitch_up": [_key(KEY_S), _key(KEY_DOWN), _axis(JOY_AXIS_LEFT_Y, 1.0)],
		"pitch_down": [_key(KEY_W), _key(KEY_UP), _axis(JOY_AXIS_LEFT_Y, -1.0)],
		"roll_left": [_key(KEY_A), _key(KEY_LEFT), _axis(JOY_AXIS_LEFT_X, -1.0)],
		"roll_right": [_key(KEY_D), _key(KEY_RIGHT), _axis(JOY_AXIS_LEFT_X, 1.0)],
		"yaw_left": [_key(KEY_Q), _btn(JOY_BUTTON_LEFT_SHOULDER)],
		"yaw_right": [_key(KEY_E), _btn(JOY_BUTTON_RIGHT_SHOULDER)],
		"throttle_up": [_key(KEY_SHIFT), _axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)],
		"throttle_down": [_key(KEY_CTRL), _axis(JOY_AXIS_TRIGGER_LEFT, 1.0)],
		"fire_missile": [_mouse(MOUSE_BUTTON_LEFT), _key(KEY_SPACE), _btn(JOY_BUTTON_B)],
		"fire_gun": [_mouse(MOUSE_BUTTON_RIGHT), _key(KEY_F), _btn(JOY_BUTTON_A)],
		"drop_flares": [_key(KEY_G), _btn(JOY_BUTTON_LEFT_STICK)],
		"area_map": [_key(KEY_N), _btn(JOY_BUTTON_RIGHT_STICK)],
		"next_call": [_key(KEY_T)],
		"radio_menu": [_key(KEY_B), _btn(JOY_BUTTON_DPAD_DOWN)],
		"landing_gear": [_key(KEY_H), _btn(JOY_BUTTON_DPAD_UP)],
		"switch_weapon": [_mouse(MOUSE_BUTTON_MIDDLE), _key(KEY_X), _btn(JOY_BUTTON_X)],
		"limiter_off": [_key(KEY_V)],
		"camera_toggle": [_key(KEY_C), _btn(JOY_BUTTON_BACK)],
		"target_cam": [_btn(JOY_BUTTON_Y), _key(KEY_TAB)],
		"look_left": [_axis(JOY_AXIS_RIGHT_X, -1.0)],
		"look_right": [_axis(JOY_AXIS_RIGHT_X, 1.0)],
		"look_up": [_axis(JOY_AXIS_RIGHT_Y, -1.0)],
		"look_down": [_axis(JOY_AXIS_RIGHT_Y, 1.0)],
		"respawn": [_key(KEY_R), _btn(JOY_BUTTON_BACK)],
		"pause": [_key(KEY_ESCAPE), _btn(JOY_BUTTON_START)],
		"toggle_mouse_flight": [_key(KEY_M)],
	}
	for action: String in bindings:
		if not InputMap.has_action(action):
			InputMap.add_action(action, 0.18)
		for event: InputEvent in bindings[action]:
			InputMap.action_add_event(action, event)


func _key(code: Key) -> InputEventKey:
	var ev := InputEventKey.new()
	ev.physical_keycode = code
	return ev


func _mouse(button: MouseButton) -> InputEventMouseButton:
	var ev := InputEventMouseButton.new()
	ev.button_index = button
	return ev


func _btn(button: JoyButton) -> InputEventJoypadButton:
	var ev := InputEventJoypadButton.new()
	ev.button_index = button
	return ev


func _axis(axis: JoyAxis, value: float) -> InputEventJoypadMotion:
	var ev := InputEventJoypadMotion.new()
	ev.axis = axis
	ev.axis_value = value
	return ev


func apply_settings() -> void:
	_apply_display()
	_apply_graphics()
	var bus := AudioServer.get_bus_index("Master")
	if bus >= 0:
		AudioServer.set_bus_volume_db(bus, linear_to_db(maxf(volume, 0.001)))
		AudioServer.set_bus_mute(bus, volume <= 0.001)


## Apply, save and tell everyone who draws something.
func change_graphics() -> void:
	apply_settings()
	_save_settings()
	notify_graphics()


func notify_graphics() -> void:
	get_tree().call_group("graphics", "on_graphics_changed")
	graphics_changed.emit()


## For tests that take pictures or measure. Nothing the player chose gets in the way or is saved.
func prepare_capture(preset := -1) -> void:
	if preset >= 0:
		graphics = GRAPHICS.preset(preset)
	display_mode = Display.WINDOWED
	render_scale = 1.0
	vsync = false
	frame_limit = 0
	brightness = 1.0
	auto_exposure = true
	apply_settings()


func _apply_graphics() -> void:
	var window := get_window()
	# Pair MSAA with screen-space FXAA, which also smooths what MSAA leaves out.
	window.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X, Viewport.MSAA_8X][graphics.smoothing]
	window.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if graphics.smoothing > 0 else Viewport.SCREEN_SPACE_AA_DISABLED
	window.anisotropic_filtering_level = graphics.filtering
	window.scaling_3d_scale = clampf(view_scale(), 0.25, 2.0)
	RenderingServer.directional_shadow_atlas_set_size([1024, 1024, 2048, 2048, 4096][graphics.shadows], true)


# --- Display ---

## Only touches the window when one of its settings has changed, so that it stays where the
## player has put it.
func _apply_display() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = frame_limit
	var wanted := [display_mode, monitor, resolution if display_mode == Display.WINDOWED else Vector2i.ZERO]
	if wanted == _shown or DisplayServer.get_name() == "headless":
		return
	_shown = wanted
	var window := get_window()
	var screen := current_monitor()
	if window.current_screen != screen:
		window.mode = Window.MODE_WINDOWED # A fullscreen window does not move.
		window.current_screen = screen
	match display_mode:
		Display.BORDERLESS:
			window.mode = Window.MODE_FULLSCREEN
		Display.EXCLUSIVE:
			window.mode = Window.MODE_EXCLUSIVE_FULLSCREEN
		_:
			window.mode = Window.MODE_WINDOWED
			window.size = current_resolution()
			var space := DisplayServer.screen_get_usable_rect(screen)
			window.position = space.position + (space.size - window.size) / 2


func current_monitor() -> int:
	return monitor if monitor >= 0 and monitor < DisplayServer.get_screen_count() else get_window().current_screen


## The sizes to choose from on this monitor, smallest first. Fullscreen offers its own shape only,
## and a window has to leave room for its frame.
func resolutions() -> Array[Vector2i]:
	return fitting_resolutions(DisplayServer.screen_get_size(current_monitor()), DisplayServer.screen_get_usable_rect(current_monitor()).size, display_mode == Display.WINDOWED)


static func fitting_resolutions(screen: Vector2i, space: Vector2i, windowed: bool) -> Array[Vector2i]:
	var fitting: Array[Vector2i] = []
	for size in RESOLUTIONS:
		var same_shape := absf(size.aspect() / screen.aspect() - 1.0) < 0.02
		if same_shape and (size.x < space.x and size.y < space.y if windowed else size.x < screen.x and size.y < screen.y):
			fitting.append(size)
	if not windowed:
		fitting.append(screen)
	elif fitting.is_empty():
		fitting.append(Vector2i(Vector2(screen) * 0.5))
	fitting.sort_custom(func(a, b): return a.y < b.y)
	return fitting


## The chosen size, or the largest one while it is not among those that fit.
func current_resolution() -> Vector2i:
	var fitting := resolutions()
	return resolution if fitting.has(resolution) else fitting[-1]


## Size of the 3D view compared to the window.
func view_scale() -> float:
	if display_mode == Display.WINDOWED:
		return render_scale
	return render_scale * current_resolution().y / maxf(DisplayServer.screen_get_size(current_monitor()).y, 1.0)


func view_size() -> Vector2i:
	return Vector2i((Vector2(get_window().size) * get_window().scaling_3d_scale).round())


func refresh_rate() -> int:
	return roundi(maxf(DisplayServer.screen_get_refresh_rate(current_monitor()), 0.0))


## The usual limits and the refresh rate of the monitor. 0 is none.
func frame_limits() -> Array[int]:
	var limits := FRAME_LIMITS.duplicate()
	for extra in [refresh_rate(), frame_limit]:
		if extra > 0 and not limits.has(extra):
			limits.append(extra)
	limits.sort()
	limits.append(0)
	return limits


func _load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(config_path) != OK:
		first_start = true
		return
	# Saves from before there were single options hold a quality from 0 to 3 and a fullscreen switch.
	var old_quality := clampi(int(cfg.get_value("video", "quality", GRAPHICS.Preset.HIGH)), 0, 3)
	var saved := {}
	for id: String in GRAPHICS.OPTIONS:
		if cfg.has_section_key("graphics", id):
			saved[id] = cfg.get_value("graphics", id)
	graphics = GRAPHICS.normalize(saved, old_quality)
	var old_mode := Display.BORDERLESS if cfg.get_value("video", "fullscreen", false) else Display.WINDOWED
	display_mode = clampi(int(cfg.get_value("video", "mode", old_mode)), 0, 2) as Display
	monitor = int(cfg.get_value("video", "monitor", monitor))
	var size: Variant = cfg.get_value("video", "resolution", resolution)
	resolution = size if size is Vector2i else Vector2i.ZERO
	render_scale = clampf(float(cfg.get_value("video", "render_scale", render_scale)), RENDER_SCALES[0], RENDER_SCALES[-1])
	vsync = bool(cfg.get_value("video", "vsync", vsync))
	frame_limit = maxi(int(cfg.get_value("video", "frame_limit", frame_limit)), 0)
	brightness = clampf(float(cfg.get_value("video", "brightness", brightness)), 0.7, 1.3)
	auto_exposure = bool(cfg.get_value("video", "auto_exposure", auto_exposure))
	show_fps = bool(cfg.get_value("video", "show_fps", show_fps))
	mouse_flight = bool(cfg.get_value("controls", "mouse_flight", mouse_flight))
	volume = clampf(float(cfg.get_value("audio", "volume", volume)), 0.0, 1.0)
	invert_pitch = bool(cfg.get_value("controls", "invert_pitch", invert_pitch))
	selected_aircraft = str(cfg.get_value("hangar", "selected_aircraft", selected_aircraft))
	if not CATALOG.is_playable(selected_aircraft):
		selected_aircraft = CATALOG.DEFAULT_ID
	for mode: String in battlegrounds:
		battlegrounds[mode] = BATTLEGROUND.normalize(cfg.get_value("battlegrounds", mode, {}))
	endless_setup = ENDLESS.normalize(cfg.get_value("endless", "setup", {}))
	warfare_setup = WARFARE.normalize(cfg.get_value("warfare", "setup", {}))


func _save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("video", "mode", display_mode)
	for key: String in ["monitor", "resolution", "render_scale", "vsync", "frame_limit", "brightness", "auto_exposure", "show_fps"]:
		cfg.set_value("video", key, get(key))
	for id: String in graphics:
		cfg.set_value("graphics", id, graphics[id])
	cfg.set_value("controls", "mouse_flight", mouse_flight)
	cfg.set_value("controls", "invert_pitch", invert_pitch)
	cfg.set_value("audio", "volume", volume)
	cfg.set_value("hangar", "selected_aircraft", selected_aircraft)
	for mode: String in battlegrounds:
		cfg.set_value("battlegrounds", mode, battlegrounds[mode])
	cfg.set_value("endless", "setup", endless_setup)
	cfg.set_value("warfare", "setup", warfare_setup)
	cfg.save(config_path)
	first_start = false
