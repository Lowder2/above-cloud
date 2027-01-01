extends "res://scripts/world/flight_world.gd"
## Measures how fast this computer draws the game at every preset, and suggests one. It is the
## highest that reaches GOAL with room to spare. When not even Low does, it also measures a
## smaller picture and suggests the largest that reaches GOAL. The player has the last word.
##
## The scene is a hard one: forest, snow, cloud and eight jets, from fixed cameras.

const PAGE := preload("res://scripts/ui/menu_page.gd")
const GRAPHICS := preload("res://scripts/world/graphics.gd")
const ACE := preload("res://scripts/ai/enemy_pilot.gd").Difficulty.ACE
const HIGHLANDS := "res://stages/highlands.tres"
const JETS: Array[String] = ["f15c", "mig29a"]

const GOAL := 60.0 # Frames per second.
const HEADROOM := 1.25 # Large fights and explosions need more than this scene.
const LEAST_HEADROOM := 1.05 # Enough where every bit of sharpness counts.
const WARM_UP := 1.2 # Seconds. Graphics cards save power until there is work to do.
const SETTLE := 0.4 # After each change of the preset or the view.
const MEASURE := 1.0
## Position, pitch and yaw in degrees.
const VIEWS := [
	[Vector3(900, 420, 2200), -6.0, 330.0],
	[Vector3(-1000, 1100, 3000), -10.0, 310.0],
]

## Page of the main menu to return to.
var return_to := ""
var camera := Camera3D.new()
## Frames per second of each preset.
var results := {}
var advice := {}
var finished := false
var buttons: Array[Button] = []

var _center := CharacterBody3D.new()
var _page := PAGE.new()
var _body: VBoxContainer
var _status: Label
var _bar := ProgressBar.new()
var _before := {}


func _ready() -> void:
	return_to = Global.sortie.get("page", "")
	Global.sortie = {}
	stage = load(HIGHLANDS)
	seed(1) # The same flight every time.
	super()
	randomize()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_before = {"graphics": Settings.graphics, "render_scale": Settings.render_scale}
	_run.call_deferred()


func _exit_tree() -> void:
	super()
	if not finished:
		_restore()


## There is no player. The jets circle in front of the camera and hold their fire.
func _build_jet() -> void:
	Global.jet = null
	_center.position = VIEWS[0][0]
	_center.process_mode = PROCESS_MODE_DISABLED
	add_child(_center)
	battle = AIR_BATTLE.new()
	battle.player = _center
	battle.viewer = camera
	battle.terrain = terrain
	battle.cease_fire = true
	add_child(battle)
	ocean.jet = camera


func _build_audio() -> void:
	pass


func _build_ui() -> void:
	camera.near = 0.5
	camera.far = 70000.0
	camera.fov = 72.0
	add_child(camera)
	camera.current = true
	_look(0)
	var layer := CanvasLayer.new()
	add_child(layer)
	layer.add_child(_page)
	_body = _page._build_page("PERFORMANCE CHECK", RenderingServer.get_video_adapter_name(), 0.55)
	_status = _page._label(_body, "", &"Heading")
	_bar.show_percentage = false
	_bar.max_value = 1.0
	_bar.step = 0.001
	_bar.custom_minimum_size = Vector2(620, 6)
	_bar.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_body.add_child(_bar)
	_page._button(_page.back_actions, "SKIP", _leave, 150)


func _start_mode() -> void:
	var ahead := Vector3(300, 900, 1200)
	for side in 2:
		for i in 4:
			var at := ahead + Vector3(150.0 * i, 60.0 * i, 500.0 * (side * 2 - 1))
			at.y = maxf(at.y, terrain.clearance_height(at.x, at.z) + 360.0)
			_spawn_ai(ACE, JETS[side], Transform3D(Basis.looking_at(Vector3.RIGHT), at), side == 0, true)


func _look(view: int) -> void:
	var at: Vector3 = VIEWS[view][0]
	at.y += terrain.sample_height(at.x, at.z) if at.y < 1000.0 else 0.0
	camera.position = at
	camera.rotation_degrees = Vector3(VIEWS[view][1], VIEWS[view][2], 0.0)
	clouds.forget_history()
	grading.settle()


# --- Measuring ---

func _run() -> void:
	if Loading.busy:
		await Loading.arrived
	_use(GRAPHICS.Preset.ULTRA)
	_status.text = "WARMING UP"
	await _wait(WARM_UP)
	if finished:
		return
	for level: int in range(GRAPHICS.PRESET_NAMES.size() - 1, -1, -1):
		_use(level)
		_status.text = "MEASURING  " + GRAPHICS.PRESET_NAMES[level]
		results[level] = await _rate()
		if finished: # Skipped meanwhile.
			return
	var smallest := 0.0
	if results[GRAPHICS.Preset.LOW] < GOAL * HEADROOM:
		_use(GRAPHICS.Preset.LOW, Settings.RENDER_SCALES[0])
		_status.text = "MEASURING  A SMALLER PICTURE"
		smallest = await _rate()
		if finished:
			return
	finished = true
	_restore()
	advice = advise(results, smallest)
	_show_results()


## Frames per second in the harder of the views.
func _rate() -> float:
	var worst := 0.0
	for view in VIEWS.size():
		_look(view)
		await _wait(SETTLE)
		worst = maxf(worst, await _frame_time(MEASURE))
		_bar.value += 1.0 / (GRAPHICS.PRESET_NAMES.size() * VIEWS.size())
	return 1000.0 / worst


## As fast as the computer can, at the resolution the player has.
func _use(level: int, render_scale := 1.0) -> void:
	Settings.graphics = GRAPHICS.preset(level)
	Settings.render_scale = render_scale
	Settings.apply_settings()
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	Settings.notify_graphics()


func _restore() -> void:
	Settings.graphics = _before.graphics
	Settings.render_scale = _before.render_scale
	Settings.apply_settings()
	if is_inside_tree():
		Settings.notify_graphics()


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


## Milliseconds of an average frame. Without the slowest tenth, since other programs cause those.
func _frame_time(seconds: float) -> float:
	var times := PackedFloat32Array()
	var began := Time.get_ticks_usec()
	var last := began
	while times.size() < 10 or last - began < seconds * 1.0e6:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		times.append((now - last) / 1000.0)
		last = now
	times.sort()
	times.resize(ceili(times.size() * 0.9))
	var sum := 0.0
	for time in times:
		sum += time
	return sum / times.size()


## The preset and the render scale that suit these frame rates, and the rate to expect. "smallest"
## is the one of Low at the lowest render scale.
static func advise(rates: Dictionary, smallest := 0.0) -> Dictionary:
	for level: int in [GRAPHICS.Preset.ULTRA, GRAPHICS.Preset.HIGH, GRAPHICS.Preset.MEDIUM, GRAPHICS.Preset.LOW]:
		if rates[level] >= GOAL * HEADROOM:
			return {"preset": level, "render_scale": 1.0, "rate": rates[level]}
	# One part of the time grows with the number of pixels, the square of the scale. The rest stays.
	var lowest := Settings.RENDER_SCALES[0]
	var full: float = 1000.0 / rates[GRAPHICS.Preset.LOW]
	var least := minf(1000.0 / maxf(smallest, 0.001), full)
	var best := {"preset": GRAPHICS.Preset.LOW, "render_scale": lowest, "rate": 1000.0 / least}
	for scale in Settings.RENDER_SCALES:
		var time := lerpf(least, full, (scale * scale - lowest * lowest) / (1.0 - lowest * lowest))
		if scale <= 1.0 and time <= 1000.0 / (GOAL * LEAST_HEADROOM):
			best.render_scale = scale
			best.rate = 1000.0 / time
	return best


# --- Results ---

func _show_results() -> void:
	_status.hide()
	_bar.hide()
	_page.color.a = 0.8
	var size := Settings.current_resolution()
	_page.subtitle_label.text = "%s at %d × %d" % [RenderingServer.get_video_adapter_name(), size.x, size.y]
	var panel := _page._panel(_body, 6)
	panel.get_parent().size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	panel.custom_minimum_size.x = 760
	for level: int in [GRAPHICS.Preset.ULTRA, GRAPHICS.Preset.HIGH, GRAPHICS.Preset.MEDIUM, GRAPHICS.Preset.LOW]:
		var row := _page._line(panel, 24)
		var button := _page._entry(row, GRAPHICS.PRESET_NAMES[level], _choose.bind(level))
		button.custom_minimum_size.x = 260
		buttons.append(button)
		var rate := _page._label(row, "%d FPS" % roundi(results[level]), &"Heading")
		rate.custom_minimum_size.x = 140
		rate.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		if level == advice.preset:
			var extra := ""
			if advice.render_scale < 1.0:
				extra = " with a render scale of %d%%, for about %d FPS" % [roundi(advice.render_scale * 100.0), roundi(advice.rate)]
			_page._label(row, "Recommended" + extra, &"", _page.STYLE.CYAN)
			button.grab_focus.call_deferred()
	var limit := ""
	if Settings.vsync and Settings.refresh_rate() > 0:
		limit = " With V-Sync on, you will see no more than the %d of your monitor." % Settings.refresh_rate()
	var note := _page._paragraph(_body, "Measured in a demanding scene. The recommendation aims for %d FPS, also in large battles. A lower preset gives you more frames per second.%s" % [GOAL, limit], &"Caption")
	note.custom_minimum_size.x = 760
	note.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_page.back_actions.get_child(0).text = "KEEP MY SETTINGS"


func _choose(level: int) -> void:
	Settings.graphics = GRAPHICS.preset(level)
	Settings.render_scale = advice.render_scale if level == advice.preset else 1.0
	_leave()


func _leave() -> void:
	if not finished:
		_restore()
		finished = true
	Settings.change_graphics() # Saves, so the first start does not ask again.
	Global.sortie = {"page": return_to}
	Loading.to_menu()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()
		_leave()
