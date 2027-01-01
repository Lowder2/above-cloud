extends Node
## Global settings + runtime input registration.
## Keeps quality presets in one place so the sky, shadows, water and HUD
## can all react to the same quality group notification.

signal quality_changed(level: int)

const QUALITY_NAMES := ["LOW", "MEDIUM", "HIGH", "ULTRA"]
const ENDLESS := preload("res://scripts/world/endless_setup.gd")
const BATTLEGROUND := preload("res://scripts/world/battleground.gd")

var config_path := "user://settings.cfg" # Tests use a file of their own.
var quality: int = 2
var mouse_flight: bool = false
var volume: float = 0.85
var invert_pitch: bool = false
var fullscreen: bool = false
var selected_aircraft: String = "f35a"
## Where and when each mode was last flown, see battleground.gd. Empty leaves it to the stage.
var battlegrounds := {"endless": BATTLEGROUND.DEFAULTS.duplicate(), "free_flight": BATTLEGROUND.DEFAULTS.duplicate()}
var endless_setup: Dictionary = ENDLESS.DEFAULTS.duplicate(true)
## The gamepad last used, or -1 while the player is on keyboard and mouse.
var active_pad := -1
var _rumble_strength := 0.0
var _rumble_until := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_register_actions()
	_load_settings()
	apply_settings()
	call_deferred("_notify_quality")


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
	# A: cannon, B: missile, LSB/L3: flares, RSB/R3: area map, X: camera view, Y: target camera
	var bindings := {
		"ui_accept": [_btn(JOY_BUTTON_A)],
		"ui_cancel": [_btn(JOY_BUTTON_B)],
		"pitch_up": [_key(KEY_S), _key(KEY_DOWN), _axis(JOY_AXIS_LEFT_Y, 1.0), _btn(JOY_BUTTON_DPAD_DOWN)],
		"pitch_down": [_key(KEY_W), _key(KEY_UP), _axis(JOY_AXIS_LEFT_Y, -1.0), _btn(JOY_BUTTON_DPAD_UP)],
		"roll_left": [_key(KEY_A), _key(KEY_LEFT), _axis(JOY_AXIS_LEFT_X, -1.0), _btn(JOY_BUTTON_DPAD_LEFT)],
		"roll_right": [_key(KEY_D), _key(KEY_RIGHT), _axis(JOY_AXIS_LEFT_X, 1.0), _btn(JOY_BUTTON_DPAD_RIGHT)],
		"yaw_left": [_key(KEY_Q), _btn(JOY_BUTTON_LEFT_SHOULDER)],
		"yaw_right": [_key(KEY_E), _btn(JOY_BUTTON_RIGHT_SHOULDER)],
		"throttle_up": [_key(KEY_SHIFT), _axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)],
		"throttle_down": [_key(KEY_CTRL), _axis(JOY_AXIS_TRIGGER_LEFT, 1.0)],
		"fire_missile": [_mouse(MOUSE_BUTTON_LEFT), _key(KEY_SPACE), _btn(JOY_BUTTON_B)],
		"fire_gun": [_mouse(MOUSE_BUTTON_RIGHT), _key(KEY_F), _btn(JOY_BUTTON_A)],
		"drop_flares": [_key(KEY_G), _btn(JOY_BUTTON_LEFT_STICK)],
		"area_map": [_key(KEY_N), _btn(JOY_BUTTON_RIGHT_STICK)],
		"camera_toggle": [_key(KEY_C), _btn(JOY_BUTTON_X)],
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


func cycle_quality(step: int = 1) -> void:
	quality = wrapi(quality + step, 0, QUALITY_NAMES.size())
	apply_settings()
	_save_settings()
	_notify_quality()


func apply_settings() -> void:
	var window := get_window()
	if window:
		# Pair moderate MSAA with screen-space FXAA; MSAA 8X hits fillrate hard.
		window.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_2X, Viewport.MSAA_4X][quality]
		var shadow_sizes := [1024, 2048, 2048, 4096]
		RenderingServer.directional_shadow_atlas_set_size(shadow_sizes[quality], true)
	# Leave a maximized window alone when some other setting changed.
	var covers := DisplayServer.window_get_mode() in [DisplayServer.WINDOW_MODE_FULLSCREEN, DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN]
	if fullscreen != covers:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED)
	var bus := AudioServer.get_bus_index("Master")
	if bus >= 0:
		AudioServer.set_bus_volume_db(bus, linear_to_db(maxf(volume, 0.001)))
		AudioServer.set_bus_mute(bus, volume <= 0.001)


func _notify_quality() -> void:
	get_tree().call_group("quality", "on_quality_changed", quality)
	quality_changed.emit(quality)


func _load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(config_path) != OK:
		return
	quality = clampi(int(cfg.get_value("video", "quality", quality)), 0, 3)
	mouse_flight = bool(cfg.get_value("controls", "mouse_flight", mouse_flight))
	volume = clampf(float(cfg.get_value("audio", "volume", volume)), 0.0, 1.0)
	invert_pitch = bool(cfg.get_value("controls", "invert_pitch", invert_pitch))
	fullscreen = bool(cfg.get_value("video", "fullscreen", fullscreen))
	selected_aircraft = str(cfg.get_value("hangar", "selected_aircraft", selected_aircraft))
	for mode: String in battlegrounds:
		battlegrounds[mode] = BATTLEGROUND.normalize(cfg.get_value("battlegrounds", mode, {}))
	endless_setup = ENDLESS.normalize(cfg.get_value("endless", "setup", {}))


func _save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("video", "quality", quality)
	cfg.set_value("video", "fullscreen", fullscreen)
	cfg.set_value("controls", "mouse_flight", mouse_flight)
	cfg.set_value("controls", "invert_pitch", invert_pitch)
	cfg.set_value("audio", "volume", volume)
	cfg.set_value("hangar", "selected_aircraft", selected_aircraft)
	for mode: String in battlegrounds:
		cfg.set_value("battlegrounds", mode, battlegrounds[mode])
	cfg.set_value("endless", "setup", endless_setup)
	cfg.save(config_path)
