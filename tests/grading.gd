extends Node
## Run with --headless --fixed-fps 60 res://tests/grading.tscn.
## Covers looks, changing them during a flight and a mission, and auto exposure. Without --headless
## it also checks what the graphics card makes of them: the color table and the light meter.

const FLIGHT := preload("res://scenes/flight/free_flight.tscn")
const MISSION := preload("res://scenes/missions/shakedown.tscn")
const LOOK := preload("res://scripts/world/look.gd")
const METER := preload("res://scripts/world/light_meter.gd")
const HIGH_NOON := preload("res://looks/high_noon.tres")

var world: Node3D
var grading: Node
var failures := 0


func _ready() -> void:
	_run.call_deferred()


func _check(label: String, success: bool) -> void:
	if not success:
		failures += 1
	print("PASS " if success else "FAIL ", label)


func _run() -> void:
	_files()
	Settings.battlegrounds.free_flight = {} # Not the hour the player chose.
	Settings.brightness = 1.0
	Settings.auto_exposure = true
	world = FLIGHT.instantiate()
	add_child(world)
	world.jet.set_physics_process(false)
	grading = world.grading
	await _frames(2)
	if grading._device:
		await _table()
		await _light()
	_looks()
	await _fades()
	_exposure()
	world.queue_free()
	await _frames(2)
	await _missions()
	print("GRADING RESULT fail=", failures)
	get_tree().quit(1 if failures else 0)


func _frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame


func _look(exposure: float) -> LOOK:
	var look := LOOK.new()
	look.exposure = exposure
	return look


func _files() -> void:
	for file in ResourceLoader.list_directory("res://looks"):
		var look: LOOK = load("res://looks/" + file)
		var size := Vector3i(look.lut.get_width(), look.lut.get_height(), look.lut.get_depth())
		_check("%s has a cube as its LUT: %s" % [file, size], size.x == size.y and size.y == size.z and size.x >= 16)


func _looks() -> void:
	_check("The stage decides the look", grading.look == world.stage.look and grading.look == HIGH_NOON)
	_check("and the picture uses it", world.environment.adjustment_enabled and world.environment.adjustment_color_correction != null)
	var mine := _look(1.0)
	world.set_look(mine)
	_check("A look can change at once", grading.look == mine and not grading.is_fading() and grading._settings().exposure == 1.0)
	world.set_look()
	_check("and the stage's own can return", grading.look == HIGH_NOON)
	world.look = mine
	world.set_look()
	_check("A scene overrides its stage", grading.look == mine)
	world.look = null
	world.set_look()


func _fades() -> void:
	grading.auto_exposure = false
	world.set_look(_look(0.0))
	var start: float = world.environment.tonemap_exposure
	world.set_look(_look(1.0), 0.5)
	_check("A fade starts from the look before", is_equal_approx(world.environment.tonemap_exposure, start))
	var last := start
	var steepest := 0.0
	var turned := false
	while grading.is_fading():
		await get_tree().process_frame
		var now: float = world.environment.tonemap_exposure
		steepest = maxf(steepest, absf(now - last))
		last = now
		if not turned and grading._share > 0.5:
			turned = true
			world.set_look(_look(-1.0), 0.5)
			_check("A fade can turn around half way without a jump", is_equal_approx(world.environment.tonemap_exposure, now))
	_check("It ends at the new look", turned and is_equal_approx(last, start * 0.5))
	_check("and never jumps: %.3f at most in a frame" % steepest, steepest < start * 0.25)
	world.set_look()
	grading.auto_exposure = true


func _exposure() -> void:
	var real: METER = grading.meter
	var meter := METER.new()
	grading.meter = meter
	meter.readings = 1
	world.daylight.set_time(12.0)
	meter.level = grading._expected
	grading.settle()
	grading._process(1.0 / 60.0)
	_check("An ordinary view needs no correction", is_zero_approx(grading.adaptation))
	_follow(1.0)
	meter.level = grading._expected - 0.5
	_follow(0.4)
	var early: float = grading.adaptation
	_follow(8.0)
	_check("A dark view gets brighter, little by little: %+.2f, then %+.2f" % [early, grading.adaptation], early > 0.0 and early < grading.adaptation * 0.6 and grading.adaptation > 0.2)
	meter.level = -12.0
	_follow(20.0)
	_check("but no more than the look allows", absf(grading.adaptation - HIGH_NOON.brighten) < 0.01)
	meter.level = 0.5
	_follow(20.0)
	_check("A bright one gets darker, within its limit", absf(grading.adaptation + HIGH_NOON.darken) < 0.01)
	grading.settle()
	meter.level = -12.0
	grading._process(1.0 / 60.0)
	_check("After a jump of the camera it follows at once", is_equal_approx(grading.adaptation, HIGH_NOON.brighten))
	world.daylight.set_time(0.0)
	_follow(20.0)
	_check("At night it holds back: %+.2f" % grading.adaptation, grading.adaptation > 0.0 and grading.adaptation < 0.25)
	world.daylight.stop_following()
	grading.meter = real


func _follow(seconds: float) -> void:
	for i in roundi(seconds * 60.0):
		grading._process(1.0 / 60.0)


func _missions() -> void:
	Campaign.clear_checkpoint()
	var mission := MISSION.instantiate()
	add_child(mission)
	await _frames(2)
	var mine := _look(-0.5)
	mission._direct = false
	mission.change_look(mine, 2.0)
	_check("A mission fades to another look", mission.grading.look == mine and mission.grading.is_fading())
	mission._direct = true
	mission.change_look(mine, 2.0)
	_check("but starts with it when a phase is entered directly", not mission.grading.is_fading())
	mission.change_look()
	_check("and can return to its own", mission.grading.look == HIGH_NOON)
	mission.queue_free()
	await _frames(2)


# --- With a graphics card ---

## The color on screen for an input, read as the engine does.
func _graded(color: Color) -> Color:
	var size: int = grading.TABLE_SIZE
	var data: PackedByteArray = grading._device.texture_get_data(grading._table, 0)
	var result := Vector3.ZERO
	var at := (Vector3(color.r, color.g, color.b) * size - Vector3.ONE * 0.5).clamp(Vector3.ZERO, Vector3.ONE * (size - 1))
	var cell := Vector3i(at.floor())
	var part := at - at.floor()
	for corner in 8:
		var step := Vector3i(corner & 1, corner >> 1 & 1, corner >> 2)
		var spot := (cell + step).mini(size - 1)
		var weight := (part.x if step.x else 1.0 - part.x) * (part.y if step.y else 1.0 - part.y) * (part.z if step.z else 1.0 - part.z)
		var offset := (spot.x + (spot.y + spot.z * size) * size) * 8
		result += Vector3(data.decode_half(offset), data.decode_half(offset + 2), data.decode_half(offset + 4)) * weight
	return Color(result.x, result.y, result.z)


static func _apart(a: Color, b: Color) -> float:
	return maxf(absf(a.r - b.r), maxf(absf(a.g - b.g), absf(a.b - b.b)))


func _table() -> void:
	var colors: Array[Color] = [Color.BLACK, Color.WHITE, Color(0.5, 0.5, 0.5), Color(0.2, 0.45, 0.8), Color(0.9, 0.5, 0.1), Color(0.03, 0.05, 0.08)]
	var strip := Image.load_from_file(ProjectSettings.globalize_path("res://assets/luts/high_noon.png"))
	var steps := strip.get_height() - 1
	var worst := 0.0
	# Points that fall on the steps of the LUT, so no blending is needed to know the answer.
	for point: Vector3i in [Vector3i(0, 0, 0), Vector3i(32, 32, 32), Vector3i(8, 16, 26), Vector3i(28, 14, 4), Vector3i(16, 16, 16), Vector3i(4, 12, 24)]:
		var wanted := strip.get_pixel(point.x + point.z * (steps + 1), point.y)
		worst = maxf(worst, _apart(_graded(Color(point.x, point.y, point.z) / float(steps)), wanted))
	_check("The table on screen matches the LUT: %.4f at most apart" % worst, worst < 0.012)

	world.set_look(LOOK.new())
	worst = 0.0
	for color in colors:
		worst = maxf(worst, _apart(_graded(color), color))
	_check("Without a LUT it changes nothing: %.4f at most" % worst, worst < 0.004)

	world.set_look(HIGH_NOON, 0.4)
	while grading._share < 0.5:
		await get_tree().process_frame
	var gray := colors[2]
	var halfway := _graded(gray)
	world.set_look(LOOK.new(), 5.0)
	_check("A new fade starts from the colors on screen", _apart(halfway, _graded(gray)) < 0.002)
	world.set_look(HIGH_NOON)
	_check("and High Noon differs from both", _apart(halfway, _graded(gray)) > 0.01 and _apart(halfway, gray) > 0.01)


func _light() -> void:
	var levels: Array[float] = []
	# Flat gray in front of everything, half as bright the second time.
	var quad := MeshInstance3D.new()
	quad.mesh = QuadMesh.new()
	quad.mesh.size = Vector2.ONE * 50.0
	var gray := StandardMaterial3D.new()
	gray.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gray.disable_fog = true
	gray.no_depth_test = true
	gray.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gray.render_priority = Material.RENDER_PRIORITY_MAX
	quad.material_override = gray
	get_viewport().get_camera_3d().add_child(quad)
	quad.position.z = -2.0
	for light: float in [0.5, 0.25]:
		gray.albedo_color = Color(light, light, light).linear_to_srgb()
		await _frames(20)
		levels.append(grading.meter.level)
	quad.queue_free()
	_check("The meter reads the light of the scene: %.2f and %.2f stops" % levels, absf(levels[0] + 1.0) < 0.08 and absf(levels[1] + 2.0) < 0.08)
