extends CanvasLayer
## Covers every change of scene. Files load in the background while the screen is up. The new
## scene then waits, paused, until each effect has been drawn once and the frame rate is even,
## so the first seconds of a flight no longer stutter.
##
## Headless runs have nothing to draw, so there the scene changes at once.

signal arrived

const STYLE := preload("res://scripts/ui/style.gd")
const CATALOG := preload("res://scripts/player/aircraft_catalog.gd")
const ICON := preload("res://scripts/ui/airframe_icon.gd")
const MENU := "res://scenes/ui/main_menu.tscn"
const HANGAR := "res://scenes/ui/hangar.tscn"
const BENCHMARK := "res://scenes/ui/benchmark.tscn"
const WARM_UP := "res://scripts/fx/warm_up.gd" # Loaded later, since it pulls in every effect.

const FADE := 0.22
const STEADY_FRAMES := 12 # This many frames in a row without a spike count as steady.
const LONGEST_SETTLE := 5.0 # Seconds. A slow computer may never get there.
const TIPS: Array[String] = [
	"Brake while you pull hard for a tighter High-G turn. It costs a lot of speed.",
	"Hold the target key to keep your eyes on the enemy through a turn.",
	"A hard turn can shake off a missile. Flares improve your odds.",
	"Each missile rail reloads on its own, so space out your shots.",
	"Put the gun reticle on the target, not the nose. It turns amber when rounds will hit.",
	"Dives build speed and climbs cost it. Start a fight from above.",
	"Every jet has a speed where it turns best. Fast jets turn wide.",
	"Clouds shake the jet and slow it a little.",
	"Aces dodge most missiles. Get close before you fire.",
	"In a war, call the nearest airfield on the radio to repair, rearm or change your jet.",
	"Landing gear only goes down near the airfield, at 800 km/h or less. Raise it, and your landing is off.",
	"In a war, cannon rounds and missiles barely scratch a bunker. Bombs finish it.",
]

var busy := false
var _cover := ColorRect.new()
var _title := Label.new()
var _detail := Label.new()
var _tip := Label.new()
var _bar := ProgressBar.new()
var _silhouette := Control.new()
var _goal := 0.0
## Files of the current scene, kept so that nothing has to be read again mid-flight.
var _held: Array[Resource] = []


func _ready() -> void:
	layer = 100
	process_mode = PROCESS_MODE_ALWAYS
	_build()
	_cover.hide()
	set_process(false)


func _build() -> void:
	_cover.color = STYLE.INK
	_cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_cover)
	_silhouette.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_silhouette.draw.connect(_draw_silhouette)
	_cover.add_child(_silhouette)
	var column := VBoxContainer.new()
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	column.offset_left = 112.0
	column.offset_right = -112.0
	column.offset_bottom = -64.0
	column.alignment = BoxContainer.ALIGNMENT_END
	column.add_theme_constant_override("separation", 6)
	_cover.add_child(column)
	_title.theme_type_variation = &"Title"
	_detail.custom_minimum_size.x = 760.0
	_detail.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tip.theme_type_variation = &"Caption"
	_bar.show_percentage = false
	_bar.max_value = 1.0
	_bar.step = 0.001
	_bar.custom_minimum_size.y = 4.0
	for part: Control in [_title, _detail, _gap(26), _tip, _gap(8), _bar]:
		column.add_child(part)


func _gap(height: float) -> Control:
	var gap := Control.new()
	gap.custom_minimum_size.y = height
	return gap


## The selected aircraft in outline.
func _draw_silhouette() -> void:
	var icon := ICON.new(Settings.selected_aircraft)
	var size := _silhouette.size
	var zoom := size.y * 0.74 / icon.height
	_silhouette.draw_set_transform(Vector2(size.x * 0.76, size.y * 0.08), 0.0, Vector2.ONE * zoom)
	var hull := icon.outline(0.0)
	_silhouette.draw_colored_polygon(hull, Color("0d242b"))
	hull.append(hull[0])
	_silhouette.draw_polyline(hull, STYLE.LINE, 2.0 / zoom, true)
	for line: PackedVector2Array in icon.details:
		for side in [1.0, -1.0]:
			_silhouette.draw_polyline(Transform2D(0.0, Vector2(side, 1.0), 0.0, Vector2.ZERO) * line, Color(STYLE.LINE, 0.6), 1.5 / zoom, true)


## The files of the running scene, for loading it again.
func held_files() -> Array[String]:
	var files: Array[String] = []
	for file in _held:
		files.append(file.resource_path)
	return files


func to_menu() -> void:
	Global.pick_menu_battle()
	go(MENU, "ABOVE CLOUD", "", Global.MENU_BATTLE.files(Global.menu_place, Global.menu_cast))


func to_hangar() -> void:
	go(HANGAR, "HANGAR", "", CATALOG.model_paths([Settings.selected_aircraft]))


## Measure the computer, then go to a page of the main menu.
func to_benchmark(return_to := "") -> void:
	Global.sortie = {"page": return_to}
	go(BENCHMARK, "PERFORMANCE CHECK", "A short flight over the highlands finds the settings that suit this computer.",
		CATALOG.model_paths(["f15c", "mig29a"]))


## Show the cover without fading in, for the start of the game.
func cover_now() -> void:
	if DisplayServer.get_name() != "headless":
		_cover.modulate.a = 1.0
		_cover.show()


## Change the scene behind the cover. "files" are others that the scene will need.
func go(path: String, title := "", detail := "", files: Array[String] = []) -> void:
	if DisplayServer.get_name() == "headless":
		get_tree().change_scene_to_file(path)
		return
	if busy:
		return
	busy = true
	get_tree().paused = true
	await _raise(title, detail)
	await _fetch(path, files)
	_goal = 0.72
	await get_tree().process_frame
	var packed: PackedScene = _held[0]
	get_tree().change_scene_to_packed(packed)
	await get_tree().scene_changed
	# A few steps put the aircraft and the camera in place.
	get_tree().paused = false
	for step in 3:
		await get_tree().physics_frame
	get_tree().paused = true
	_goal = 0.9
	if path != HANGAR:
		await load(WARM_UP).run(get_tree().current_scene)
	_goal = 1.0
	await _settle()
	get_tree().paused = false
	busy = false
	arrived.emit()
	var tween := create_tween()
	tween.tween_property(_cover, "modulate:a", 0.0, FADE)
	await tween.finished
	if not busy:
		_cover.hide()
		set_process(false)


func _raise(title: String, detail: String) -> void:
	_title.text = title
	_detail.text = detail
	_detail.visible = not detail.is_empty()
	_tip.text = TIPS.pick_random()
	_bar.value = 0.0
	_goal = 0.05
	_silhouette.queue_redraw()
	set_process(true)
	if not _cover.visible:
		_cover.modulate.a = 0.0
		_cover.show()
	var tween := create_tween()
	tween.tween_property(_cover, "modulate:a", 1.0, FADE)
	await tween.finished


func _fetch(path: String, files: Array[String]) -> void:
	var wanted: Array[String] = [path]
	for file in files:
		if not wanted.has(file):
			wanted.append(file)
	for file in wanted:
		ResourceLoader.load_threaded_request(file)
	var fetched: Array[Resource] = []
	for file in wanted:
		var share := []
		while ResourceLoader.load_threaded_get_status(file, share) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			_goal = maxf(_goal, 0.05 + 0.6 * (fetched.size() + float(share[0])) / wanted.size())
			await get_tree().process_frame
		fetched.append(ResourceLoader.load_threaded_get(file))
	_held = fetched


## Wait until frames take about the same time.
func _settle() -> void:
	var recent := PackedFloat32Array()
	var began := Time.get_ticks_usec()
	var last := began
	while Time.get_ticks_usec() - began < LONGEST_SETTLE * 1.0e6:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		recent.append((now - last) / 1000.0)
		last = now
		if recent.size() > STEADY_FRAMES:
			recent.remove_at(0)
			var sorted := recent.duplicate()
			sorted.sort()
			if sorted[-1] < sorted[STEADY_FRAMES / 2] * 1.6 + 4.0:
				return


func _process(delta: float) -> void:
	_bar.value = lerpf(_bar.value, _goal, 1.0 - exp(-9.0 * delta))


## Nothing behind the cover may react, such as the pause menu.
func _input(_event: InputEvent) -> void:
	if busy:
		get_viewport().set_input_as_handled()
