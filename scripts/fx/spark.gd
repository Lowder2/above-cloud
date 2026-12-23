extends Node3D
## Short lived bullet impact sparks.

static var _shared_material: ShaderMaterial


func _ready() -> void:
	var particles := GPUParticles3D.new()
	particles.amount = 10
	particles.lifetime = 0.45
	particles.one_shot = true
	particles.explosiveness = 1.0
	particles.emitting = true
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var process := ParticleProcessMaterial.new()
	process.direction = Vector3.UP
	process.spread = 70.0
	process.initial_velocity_min = 6.0
	process.initial_velocity_max = 22.0
	process.gravity = Vector3(0, -18.0, 0)
	process.scale_min = 0.35
	process.scale_max = 0.9
	process.damping_min = 3.0
	process.damping_max = 6.0
	particles.process_material = process

	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * 0.6
	if _shared_material == null:
		_shared_material = ShaderMaterial.new()
		_shared_material.shader = preload("res://shaders/soft_particle.gdshader")
		_shared_material.set_shader_parameter("tint", Color(1.0, 0.75, 0.3))
	quad.material = _shared_material
	particles.draw_pass_1 = quad
	add_child(particles)

	var light := OmniLight3D.new()
	light.light_energy = 1.6
	light.light_color = Color(1.0, 0.7, 0.3)
	light.omni_range = 8.0
	add_child(light)

	await get_tree().create_timer(0.8).timeout
	queue_free()
