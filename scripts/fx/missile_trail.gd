extends MeshInstance3D
## A connected, camera-facing strip in world space. The scene owns the smoke
## so it can finish dispersing after the missile, flare or wreck disappears.

const LIFETIME := 1.45
const SMOKE_SHADER := preload("res://shaders/missile_trail.gdshader")

class Sample:
	var center: Vector3
	var distance: float
	var born: float

var source: Node3D
var nozzle_z := 0.0
var lifetime := LIFETIME
var width_scale := 1.0
var hot_trail := false
var wreck_trail := false
var _samples: Array[Sample] = []
var _time := 0.0
var _strip := ImmediateMesh.new()


func _ready() -> void:
	top_level = true
	global_transform = Transform3D(Basis.IDENTITY, source.global_position)
	process_physics_priority = 1 # Sample after guidance and movement.
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mesh = _strip
	var smoke := ShaderMaterial.new()
	smoke.shader = SMOKE_SHADER
	smoke.set_shader_parameter("hot_trail", hot_trail)
	smoke.set_shader_parameter("wreck_trail", wreck_trail)
	smoke.render_priority = 101
	material_override = smoke
	_record_nozzle()


func _record_nozzle() -> void:
	var point := Sample.new()
	point.center = source.global_position + source.global_basis.z * nozzle_z - global_position
	point.born = _time
	if not _samples.is_empty():
		var last := _samples.back() as Sample
		var step := point.center.distance_to(last.center)
		if step < 0.01:
			return
		point.distance = last.distance + step
	_samples.append(point)


func _physics_process(delta: float) -> void:
	_time += delta
	while not _samples.is_empty() and _time - _samples[0].born >= lifetime:
		_samples.pop_front()
	if is_instance_valid(source) and not source.is_queued_for_deletion():
		_record_nozzle()
	elif _samples.size() < 2:
		queue_free()


func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	_strip.clear_surfaces()
	if camera == null or _samples.size() < 2:
		return
	var eye := camera.global_position - global_position
	var previous := Vector3.ZERO
	_strip.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in _samples.size():
		var point := _samples[i]
		var before := _samples[maxi(i - 1, 0)].center
		var after := _samples[mini(i + 1, _samples.size() - 1)].center
		var across := (after - before).cross(eye - point.center).normalized()
		if across.is_zero_approx():
			across = camera.global_basis.x
		# Keep the same edge order even when looking straight down the trail.
		if across.dot(previous) < 0.0:
			across = -across
		previous = across
		var age := clampf((_time - point.born) / lifetime, 0.0, 1.0)
		var center := point.center + Vector3.UP * age * age * (12.0 if wreck_trail else 1.8)
		var offset := across * (0.32 + 3.8 * sqrt(age)) * width_scale
		_strip.surface_set_color(Color(1, 1, 1, age))
		_strip.surface_set_uv(Vector2(0.0, point.distance))
		_strip.surface_add_vertex(center - offset)
		_strip.surface_set_uv(Vector2(1.0, point.distance))
		_strip.surface_add_vertex(center + offset)
	_strip.surface_end()
