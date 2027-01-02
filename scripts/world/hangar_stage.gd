extends Node3D
## The hangar: a hall with one aircraft in the middle and a camera that shows what makes it
## special. The aircraft stands on its wheels when its model has landing gear (see
## glb_jet_model.gd), and on maintenance jacks when it does not.

signal shot_changed(title: String, text: String)

const MODEL := preload("res://scripts/player/glb_jet_model.gd")
const CATALOG := preload("res://scripts/player/aircraft_catalog.gd")
const COLOR_GRADING := preload("res://scripts/world/color_grading.gd")
const LOOK := preload("res://looks/hangar.tres")
const SHADER := preload("res://shaders/hangar.gdshader")
const HALL := Vector3(44.0, 13.0, 46.0)
const DOOR := Vector2(30.0, 9.5)
const JACK_HEIGHT := 1.55 # Floor to the lowest part of the airframe.
const SHOT_TIME := 7.5
const CUT_TIME := 0.32 # Of darkness around a cut, seconds.

var aircraft_id := ""
var model: MODEL
var camera := Camera3D.new()
var probe := ReflectionProbe.new()
## How dark the picture is, for the cuts. The page draws it under its text.
var darkness := 1.0
var _jacks := Node3D.new()
var _floor: ShaderMaterial
var _lamps: Array[SpotLight3D] = []
var _shots: Array[Dictionary] = []
var _shot := 0
var _shot_time := 0.0
var _time := 0.0
var _loading := ""
var _sun := DirectionalLight3D.new()


func _ready() -> void:
	add_to_group("graphics")
	_build_light()
	_build_hall()
	_build_props()
	add_child(_jacks)
	camera.near = 0.1
	camera.far = 3000.0
	var lens := CameraAttributesPractical.new()
	lens.dof_blur_far_enabled = true
	lens.dof_blur_amount = 0.06
	camera.attributes = lens
	add_child(camera)
	camera.current = true
	on_graphics_changed()


func on_graphics_changed() -> void:
	var shadows: int = Settings.graphics.shadows
	(camera.attributes as CameraAttributesPractical).dof_blur_far_enabled = Settings.graphics.blur > 0
	_sun.shadow_enabled = shadows > 1
	for lamp in _lamps:
		lamp.shadow_enabled = shadows > 2 or (shadows > 0 and lamp.position.x > 0.0) # Two sets of shadows do on slower machines.


# --- Aircraft ---

## The model loads in the background, and the one before it stays until then.
func show_aircraft(id: String) -> void:
	if id == aircraft_id and _loading.is_empty():
		return
	aircraft_id = id
	_loading = CATALOG.get_by_id(id).model_path
	ResourceLoader.load_threaded_request(_loading)


func _park(id: String) -> void:
	var spec := CATALOG.get_by_id(id)
	if model:
		model.queue_free()
	model = MODEL.new()
	model.configure(spec)
	add_child(model)
	model.set_airspeed(0.0)
	model.shut_down()
	for child in _jacks.get_children():
		child.queue_free()
	var wheels: Array[Vector4] = []
	if model.has_gear():
		model.lower_gear(true)
		model.position.y = -model.wheel_height()
		for contact in model.wheel_contacts():
			var middle := contact.get_center()
			wheels.append(Vector4(middle.x, middle.y, contact.size.x * 0.5, contact.size.y * 0.5))
	else:
		_raise_on_jacks(spec)
	# Without a shadow right at the tyres the aircraft would seem to hover.
	_floor.set_shader_parameter("wheel_count", mini(wheels.size(), 4))
	_floor.set_shader_parameter("wheels", wheels)
	_plan_shots(spec)
	# The floor mirrors the aircraft, so draw the reflections again.
	probe.position.y = 5.0 if probe.position.y != 5.0 else 5.01


func _raise_on_jacks(spec: Dictionary) -> void:
	var front: float = spec.collision_offset.z - spec.collision_size.z * 0.5
	var points: Array[Vector3] = []
	for spot: Vector2 in [Vector2(0.0, front * 0.56), Vector2(1.45, 2.2), Vector2(-1.45, 2.2)]:
		points.append(Vector3(spot.x, model.belly_height(spot.x, spot.y), spot.y))
	var lowest := minf(points[0].y, points[1].y)
	model.position.y = JACK_HEIGHT - lowest
	for point in points:
		_build_jack(Vector3(point.x, 0.0, point.z), point.y + model.position.y)


func _build_jack(at: Vector3, height: float) -> void:
	var jack := Node3D.new()
	jack.position = at
	_jacks.add_child(jack)
	var yellow := _steel(Color(0.62, 0.36, 0.03), 0.45)
	var bare := _steel(Color(0.5, 0.52, 0.54), 0.25)
	_rod(jack, Vector3(0, 0.25, 0), Vector3(0, height * 0.72, 0), 0.10, yellow)
	_rod(jack, Vector3(0, height * 0.7, 0), Vector3(0, height - 0.05, 0), 0.055, bare)
	_rod(jack, Vector3(0, height - 0.07, 0), Vector3(0, height + 0.02, 0), 0.13, bare)
	for i in 3:
		var out := Vector3.FORWARD.rotated(Vector3.UP, TAU * i / 3.0)
		_rod(jack, Vector3(0, height * 0.66, 0), out * 0.72 + Vector3.UP * 0.05, 0.035, yellow)
		_rod(jack, Vector3(0, 0.3, 0), out * 0.72 + Vector3.UP * 0.05, 0.025, yellow)
		_rod(jack, out * 0.72, out * 0.72 + Vector3.UP * 0.06, 0.11, yellow)


# --- Camera ---

## One slow move per feature. Positions are metres from the part that is shown.
func _plan_shots(spec: Dictionary) -> void:
	var lift := Vector3.UP * model.position.y
	var tip: Vector3 = spec.tip_vapor_anchor
	var nozzles := CATALOG.exhaust_center(spec)
	var nose: float = spec.collision_offset.z - spec.collision_size.z * 0.5
	var cockpit: Vector3 = spec.cockpit_offset
	var canard := model.hinge("canard_r")
	var length: float = spec.collision_size.z
	var parts := {
		"cockpit": [cockpit + Vector3(0, -0.2, 1.0), Vector3(-4.6, 1.3, -4.2), Vector3(-5.2, 1.0, -1.2), 34.0],
		"nose": [Vector3(0, 0, nose + 1.6), Vector3(3.6, -0.5, -5.6), Vector3(1.4, 0.3, -6.4), 36.0],
		"cannon": [spec.muzzle_offsets[0], Vector3(3.4, -0.35, -3.6), Vector3(-1.2, 0.1, -4.6), 34.0],
		"canards": [Vector3(canard.x + 0.28, cockpit.y - 1.1, canard.z + 0.4), Vector3(6.4, 1.6, -3.6), Vector3(6.0, 1.1, -0.6), 36.0],
		"wings": [Vector3(tip.x * 0.42, 0.0, tip.z * 0.4), Vector3(10.5, 3.9, 5.0), Vector3(12.0, 3.2, 0.5), 42.0],
		"engines": [nozzles + Vector3(0, 0.1, -0.6), Vector3(-3.4, 0.7, 6.0), Vector3(3.0, 0.3, 6.2), 36.0],
		"tail": [Vector3(0, 1.1, nozzles.z - 1.6), Vector3(7.6, 2.4, 6.4), Vector3(8.8, 1.7, 2.6), 40.0],
		"airbrake": [Vector3(0, 1.1, cockpit.z + length * 0.36), Vector3(-5.6, 3.9, 5.4), Vector3(-6.6, 3.1, 1.6), 38.0],
	}
	_shots = [{"target": Vector3(0, 0.2, 0.0) + lift, "from": Vector3(-11.5, -0.4, -length * 0.98), "to": Vector3(-16.5, 0.9, -length * 0.6),
		"fov": 52.0, "part": "", "title": spec.name, "text": spec.role.capitalize()}]
	for feature: Array in spec.features:
		var part: Array = parts[feature[0]]
		_shots.append({"target": part[0] + lift, "from": part[1], "to": part[2], "fov": part[3],
			"part": feature[0], "title": feature[1], "text": feature[2]})
	_shots.append({"target": lift, "from": Vector3(13.0, 5.4, length * 0.62), "to": Vector3(15.5, 4.2, length * 0.2), "fov": 52.0,
		"part": "", "title": spec.name, "text": spec.role.capitalize()})
	_begin_shot(0)


func _begin_shot(index: int) -> void:
	_shot = index
	_shot_time = 0.0
	shot_changed.emit(_shots[index].title, _shots[index].text)


func _process(delta: float) -> void:
	_time += delta
	if not _loading.is_empty():
		_wait_for_model(delta)
	if _shots.is_empty():
		return
	_shot_time += delta
	if _shot_time >= SHOT_TIME:
		_begin_shot((_shot + 1) % _shots.size())
	var shot := _shots[_shot]
	var at := _shot_time / SHOT_TIME
	# Steady in the middle, soft at both ends.
	var glide := lerpf(at, smoothstep(0.0, 1.0, at), 0.5)
	var target: Vector3 = shot.target
	# Swing around the part instead of cutting the corner.
	var from: Vector3 = shot.from
	var to: Vector3 = shot.to
	var spot := target + from.slerp(to, glide)
	spot.y = maxf(spot.y, 0.45)
	camera.position = spot
	camera.look_at(target)
	# Keep the aircraft the same size on a narrow window.
	var shape := get_viewport().get_visible_rect().size
	camera.fov = clampf(shot.fov * maxf((16.0 / 9.0) / (shape.x / maxf(shape.y, 1.0)), 1.0), 20.0, 75.0)
	(camera.attributes as CameraAttributesPractical).dof_blur_far_distance = spot.distance_to(target) + 11.0
	(camera.attributes as CameraAttributesPractical).dof_blur_far_transition = 16.0
	if _loading.is_empty():
		darkness = 1.0 - smoothstep(0.0, CUT_TIME, minf(_shot_time, SHOT_TIME - _shot_time))
	_move_parts(shot.part, delta)


## The parts a shot is about show what they do.
func _move_parts(part: String, delta: float) -> void:
	var beat := sin(_shot_time * 1.7)
	var check: bool = part in ["tail", "canards"]
	model.set_control_surfaces(beat if check else 0.0, sin(_shot_time * 1.1) * 0.8 if check or part == "wings" else 0.0,
		sin(_shot_time * 1.3) if part == "tail" else 0.0, 1.0 if part == "airbrake" and _shot_time > 1.2 else 0.0, 0.0, delta)
	model.set_airspeed(420.0 if part == "wings" and _shot_time > 1.0 and _shot_time < 5.0 else 0.0, delta)


func _wait_for_model(delta: float) -> void:
	darkness = move_toward(darkness, 1.0, delta * 6.0)
	if darkness < 1.0 or ResourceLoader.load_threaded_get_status(_loading) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		return
	# Hold on to it until the model has taken its own reference.
	var _scene := ResourceLoader.load_threaded_get(_loading)
	_loading = ""
	_park(aircraft_id)


# --- Hall ---

func _build_light() -> void:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var material := ShaderMaterial.new()
	material.shader = preload("res://shaders/sky.gdshader")
	material.set_shader_parameter("haze_color", Color(0.60, 0.70, 0.82))
	sky.sky_material = material
	sky.radiance_size = Sky.RADIANCE_SIZE_64
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.62, 0.74, 0.86)
	environment.ambient_light_energy = 0.65
	environment.background_energy_multiplier = 0.35
	environment.tonemap_mode = Environment.TONE_MAPPER_ACES
	environment.glow_enabled = true
	environment.glow_intensity = 0.55
	environment.glow_bloom = 0.04
	environment.glow_hdr_threshold = 1.1
	environment.adjustment_enabled = true
	environment.adjustment_contrast = 1.05
	var world := WorldEnvironment.new()
	world.environment = environment
	add_child(world)
	var grading := COLOR_GRADING.new(world)
	grading.set_look(LOOK)
	add_child(grading)

	# Low morning sun through the open door.
	_sun.rotation_degrees = Vector3(-21.0, 158.0, 0.0)
	_sun.light_color = Color(1.0, 0.86, 0.68)
	_sun.light_energy = 2.3
	_sun.shadow_enabled = true
	_sun.shadow_blur = 1.4
	_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	_sun.directional_shadow_max_distance = 75.0 # Any shorter and it would shine through the far wall.
	_sun.directional_shadow_split_1 = 0.32 # The aircraft and its shadow fit in the finer half.
	add_child(_sun)
	material.set_shader_parameter("sun_direction", _sun.global_basis.z)
	material.set_shader_parameter("sun_color", Color(1.0, 0.86, 0.7))

	for row in [-1.0, 1.0]:
		for column in [-1.0, 1.0]:
			var lamp := SpotLight3D.new()
			lamp.position = Vector3(row * 9.5, HALL.y - 1.6, column * 9.0)
			lamp.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
			lamp.light_color = Color(0.90, 0.96, 1.0)
			lamp.light_energy = 13.0
			lamp.light_size = 0.5
			lamp.spot_range = 24.0
			lamp.spot_angle = 62.0
			lamp.spot_attenuation = 0.8
			add_child(lamp)
			_lamps.append(lamp)

	probe.size = HALL + Vector3(0.5, 0.5, 0.5)
	probe.position = Vector3(0.0, 5.0, 0.0)
	probe.origin_offset = Vector3(0.0, -1.5, 0.0)
	probe.box_projection = true
	probe.interior = true
	probe.ambient_mode = ReflectionProbe.AMBIENT_DISABLED
	probe.update_mode = ReflectionProbe.UPDATE_ONCE
	probe.intensity = 1.0
	add_child(probe)


func _surface(paint: Color, gloss: float, kind: int) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = SHADER
	material.set_shader_parameter("paint", paint)
	material.set_shader_parameter("gloss", gloss)
	material.set_shader_parameter("kind", kind)
	material.set_shader_parameter("relief", preload("res://assets/terrain/relief.png"))
	return material


func _steel(paint: Color, gloss: float) -> ShaderMaterial:
	return _surface(paint, gloss, 2)


func _box(parent: Node3D, at: Vector3, size: Vector3, material: Material, turn := 0.0) -> MeshInstance3D:
	var box := BoxMesh.new()
	box.size = size
	var part := MeshInstance3D.new()
	part.mesh = box
	part.material_override = material
	part.position = at
	part.rotation_degrees.y = turn
	parent.add_child(part)
	return part


func _rod(parent: Node3D, from: Vector3, to: Vector3, radius: float, material: Material) -> void:
	var tube := CylinderMesh.new()
	tube.top_radius = radius
	tube.bottom_radius = radius
	tube.height = from.distance_to(to)
	tube.radial_segments = 16
	tube.rings = 0
	var part := MeshInstance3D.new()
	part.mesh = tube
	part.material_override = material
	part.transform = Transform3D(Basis(Quaternion(Vector3.UP, (to - from).normalized())), (from + to) * 0.5)
	parent.add_child(part)


func _build_hall() -> void:
	var half := HALL * 0.5
	var wall := _surface(Color(0.27, 0.335, 0.36), 0.62, 1)
	var roof := _steel(Color(0.085, 0.105, 0.115), 0.7)
	var frame := _steel(Color(0.13, 0.16, 0.175), 0.55)
	_floor = _surface(Color(0.185, 0.20, 0.205), 0.24, 0)
	_box(self, Vector3(0, -0.25, 0), Vector3(HALL.x, 0.5, HALL.z), _floor)
	_box(self, Vector3(0, -0.3, -half.z - 200.0), Vector3(900.0, 0.5, 400.0), _surface(Color(0.085, 0.085, 0.08), 0.8, 2))
	_box(self, Vector3(0, HALL.y + 0.25, 0), Vector3(HALL.x + 1.0, 0.5, HALL.z + 1.0), roof)
	for side in [-1.0, 1.0]:
		_box(self, Vector3(side * (half.x + 0.25), half.y, 0), Vector3(0.5, HALL.y, HALL.z), wall)
		# Beside the door, with its open leaves in front.
		var jamb := half.x - DOOR.x * 0.5
		_box(self, Vector3(side * (half.x - jamb * 0.5), half.y, -half.z - 0.25), Vector3(jamb, HALL.y, 0.5), wall)
		for leaf in 2:
			_box(self, Vector3(side * (half.x - 2.2 - leaf * 1.7), DOOR.y * 0.5, -half.z + 0.35 + leaf * 0.3), Vector3(4.2, DOOR.y, 0.22), frame)
	_box(self, Vector3(0, half.y, half.z + 0.25), Vector3(HALL.x, HALL.y, 0.5), wall)
	_box(self, Vector3(0, (HALL.y + DOOR.y) * 0.5, -half.z - 0.25), Vector3(DOOR.x, HALL.y - DOOR.y, 0.5), wall)

	# Portal frames carry the roof.
	for i in 7:
		var z := lerpf(-half.z + 1.0, half.z - 1.0, i / 6.0)
		for side in [-1.0, 1.0]:
			_box(self, Vector3(side * (half.x - 0.3), half.y, z), Vector3(0.5, HALL.y, 0.35), frame)
		for height in [HALL.y - 0.25, HALL.y - 1.35]:
			_box(self, Vector3(0, height, z), Vector3(HALL.x, 0.16, 0.2), frame)
		for brace in 14:
			var x := lerpf(-half.x, half.x, brace / 14.0)
			var width := HALL.x / 14.0
			var up := brace % 2 == 0
			_rod(self, Vector3(x, HALL.y - (1.35 if up else 0.25), z), Vector3(x + width, HALL.y - (0.25 if up else 1.35), z), 0.05, frame)

	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.albedo_color = Color(2.6, 2.9, 3.1)
	for x in [-14.0, -5.0, 5.0, 14.0]:
		for z in [-15.0, -7.5, 0.0, 7.5, 15.0]:
			_box(self, Vector3(x, HALL.y - 1.55, z), Vector3(0.9, 0.14, 4.6), frame)
			_box(self, Vector3(x, HALL.y - 1.64, z), Vector3(0.6, 0.05, 4.3), glow).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## What a ground crew leaves along the walls.
func _build_props() -> void:
	var red := _steel(Color(0.34, 0.035, 0.025), 0.4)
	var dark := _steel(Color(0.05, 0.06, 0.065), 0.5)
	var olive := _steel(Color(0.10, 0.125, 0.07), 0.75)
	var yellow := _steel(Color(0.62, 0.36, 0.03), 0.45)
	var bare := _steel(Color(0.5, 0.52, 0.54), 0.3)
	for z in [-9.0, -6.6, 11.0]:
		_tool_cabinet(Vector3(-20.6, 0, z), red, dark)
	for z in [3.0, 5.2]:
		_tool_cabinet(Vector3(20.6, 0, z), red, dark)
	for crate: Array in [[Vector3(19.4, 0, -12.5), 8.0, 1.5], [Vector3(19.8, 1.5, -12.3), -6.0, 1.1], [Vector3(19.2, 0, -9.6), 3.0, 1.2],
			[Vector3(-19.2, 0, 17.0), 12.0, 1.6], [Vector3(-16.6, 0, 19.4), -4.0, 1.3], [Vector3(14.0, 0, 20.2), 5.0, 1.5]]:
		var size: float = crate[2]
		_box(self, crate[0] + Vector3.UP * size * 0.5, Vector3(size * 1.5, size, size), olive, crate[1])
		for band in [-0.5, 0.5]:
			_box(self, crate[0] + Vector3.UP * size * 0.5 + Vector3(band * size, 0, 0).rotated(Vector3.UP, deg_to_rad(crate[1])), Vector3(0.09, size * 1.02, size * 1.02), dark, crate[1])
	for i in 5:
		var at := Vector3(-20.8, 0, 0.6 + i * 0.52)
		_rod(self, at, at + Vector3.UP * 1.5, 0.2, olive if i % 2 == 0 else bare)
		_rod(self, at + Vector3.UP * 1.5, at + Vector3.UP * 1.68, 0.07, dark)
	_boarding_ladder(Vector3(13.6, 0, -15.0), yellow)
	_missile_trolley(Vector3(-14.4, 0, 12.5), yellow, bare, dark)
	_missile_trolley(Vector3(15.0, 0, 13.0), yellow, bare, dark)


func _tool_cabinet(at: Vector3, paint: Material, trim: Material) -> void:
	_box(self, at + Vector3.UP * 0.85, Vector3(0.9, 1.4, 2.0), paint)
	_box(self, at + Vector3.UP * 1.58, Vector3(1.0, 0.07, 2.1), trim)
	for drawer in 6:
		_box(self, at + Vector3(0, 0.3 + drawer * 0.21, 0), Vector3(0.95, 0.03, 1.86), trim)
	for z in [-0.8, 0.8]:
		_box(self, at + Vector3(0, 0.09, z), Vector3(0.7, 0.18, 0.18), trim)


func _boarding_ladder(at: Vector3, paint: Material) -> void:
	for side in [-0.4, 0.4]:
		_rod(self, at + Vector3(side, 0.1, 1.5), at + Vector3(side, 3.0, 0), 0.04, paint)
		_rod(self, at + Vector3(side, 0.1, -0.9), at + Vector3(side, 3.0, 0), 0.04, paint)
	for step in 9:
		var along := step / 9.0
		var tread := at + Vector3(0, 0.1 + 2.9 * along, 1.5 * (1.0 - along))
		_rod(self, tread + Vector3.LEFT * 0.4, tread + Vector3.RIGHT * 0.4, 0.03, paint)


func _missile_trolley(at: Vector3, paint: Material, body: Material, trim: Material) -> void:
	for side in [-0.55, 0.55]:
		_rod(self, at + Vector3(side, 0.5, -1.6), at + Vector3(side, 0.5, 1.6), 0.05, paint)
		for z in [-1.3, 1.3]:
			_rod(self, at + Vector3(side - 0.08, 0.2, z), at + Vector3(side + 0.08, 0.2, z), 0.2, trim)
			_rod(self, at + Vector3(side, 0.2, z), at + Vector3(side, 0.5, z), 0.04, paint)
	for z in [-1.1, 1.1]:
		_rod(self, at + Vector3(-0.6, 0.5, z), at + Vector3(0.6, 0.5, z), 0.05, paint)
	for side in [-0.34, 0.34]:
		_rod(self, at + Vector3(side, 0.69, -1.7), at + Vector3(side, 0.69, 1.7), 0.12, body)
		_rod(self, at + Vector3(side, 0.69, -2.0), at + Vector3(side, 0.69, -1.7), 0.07, trim)
		_box(self, at + Vector3(side, 0.69, 1.4), Vector3(0.62, 0.03, 0.4), body)
		_box(self, at + Vector3(side, 0.69, 1.4), Vector3(0.03, 0.62, 0.4), body)
