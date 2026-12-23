extends Node3D
## Scatters huge billboard cumulus cards so the player can actually fly
## through the cloud deck instead of only seeing the sky raymarch.

const PUFF_SHADER := preload("res://shaders/cloud_puff.gdshader")

var _material: ShaderMaterial


func _ready() -> void:
	_material = ShaderMaterial.new()
	_material.shader = PUFF_SHADER
	var rng := RandomNumberGenerator.new()
	rng.seed = 4711

	for cluster in 5:
		var center := Vector3(rng.randf_range(-2600.0, 2600.0), rng.randf_range(1250.0, 2100.0), rng.randf_range(-5200.0, 2600.0))
		for i in 26:
			var offset := Vector3(rng.randf_range(-620.0, 620.0), rng.randf_range(-210.0, 210.0), rng.randf_range(-620.0, 620.0))
			_spawn(center + offset, rng.randf_range(240.0, 520.0), rng.randf() * 100.0)

	for i in 26:
		var pos := Vector3(rng.randf_range(-3000.0, 3000.0), rng.randf_range(520.0, 860.0), rng.randf_range(-5600.0, 3200.0))
		_spawn(pos, rng.randf_range(150.0, 280.0), rng.randf() * 100.0)


func _spawn(pos: Vector3, size: float, seed_value: float) -> void:
	var puff := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	puff.mesh = quad
	puff.material_override = _material
	puff.set_instance_shader_parameter("puff_seed", seed_value)
	puff.set_instance_shader_parameter("puff_size", size)
	puff.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	puff.position = pos
	puff.custom_aabb = AABB(Vector3.ONE * -size * 0.7, Vector3.ONE * size * 1.4)
	puff.visibility_range_end = 7500.0
	puff.visibility_range_end_margin = 800.0
	puff.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	add_child(puff)


func set_sun(direction: Vector3, haze := Color(0.68, 0.78, 0.88)) -> void:
	if _material:
		_material.set_shader_parameter("sun_direction", direction.normalized())
		_material.set_shader_parameter("haze_color", haze)
