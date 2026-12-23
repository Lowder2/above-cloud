extends Node3D
## Reusable one-shot explosion: fireball, smoke, debris, flash light and boom.

@export var blast_scale := 1.0

var _soft_shader := preload("res://shaders/soft_particle.gdshader")
var _key_light: OmniLight3D


func _ready() -> void:
	_build_particles(true, 0.65, 34.0, 1.8, 7.0, Color(1.0, 0.62, 0.20), 2.0)
	_build_particles(false, 2.8, 9.0, 5.0, 11.0, Color(0.16, 0.16, 0.17), 1.0, Vector3.UP * 0.4 + Vector3(0, 1.2, 0))
	_build_debris()

	_key_light = OmniLight3D.new()
	_key_light.light_color = Color(1.0, 0.62, 0.24)
	_key_light.light_energy = 14.0 * blast_scale
	_key_light.omni_range = 90.0 * blast_scale
	_key_light.shadow_enabled = true
	add_child(_key_light)
	var tween := create_tween()
	tween.tween_property(_key_light, "light_energy", 0.0, 0.65).set_ease(Tween.EASE_OUT)

	var boom := AudioStreamPlayer3D.new()
	boom.stream = AudioBank.stream("explosion")
	boom.unit_size = 55.0
	boom.max_distance = 3000.0
	boom.volume_db = 4.0
	boom.pitch_scale = randf_range(0.85, 1.1)
	add_child(boom)
	boom.play()

	await get_tree().create_timer(3.6 * blast_scale).timeout
	queue_free()


func _build_particles(fire: bool, lifetime: float, speed: float, scale_min: float, scale_max: float, tint: Color, weight: float, direction := Vector3.UP) -> void:
	var particles := GPUParticles3D.new()
	particles.amount = int((30 if fire else 22) * clampf(blast_scale, 0.5, 2.5))
	particles.lifetime = lifetime
	particles.one_shot = true
	particles.explosiveness = 1.0
	particles.emitting = true
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	particles.visibility_aabb = AABB(Vector3.ONE * -90.0 * blast_scale, Vector3.ONE * 180.0 * blast_scale)

	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	process.emission_sphere_radius = 1.2 * blast_scale
	process.direction = direction
	process.spread = 180.0
	process.initial_velocity_min = speed * 0.35
	process.initial_velocity_max = speed
	process.gravity = Vector3(0, -6.0 if fire else 1.4, 0)
	process.scale_min = scale_min
	process.scale_max = scale_max
	process.damping_min = 1.5
	process.damping_max = 4.0
	process.color = tint
	var ramp := GradientTexture1D.new()
	ramp.gradient = _fade_ramp()
	process.color_ramp = ramp
	if not fire:
		process.turbulence_enabled = true
		process.turbulence_noise_strength = 1.6
	particles.process_material = process

	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * 2.0
	var material := ShaderMaterial.new()
	material.shader = _soft_shader
	material.set_shader_parameter("tint", tint)
	quad.material = material
	particles.draw_pass_1 = quad
	add_child(particles)


func _fade_ramp() -> Gradient:
	var gradient := Gradient.new()
	gradient.set_color(0, Color(1, 1, 1, 1))
	gradient.set_color(1, Color(1, 1, 1, 0))
	return gradient


func _build_debris() -> void:
	var debris := GPUParticles3D.new()
	debris.amount = int(16 * blast_scale)
	debris.lifetime = 2.0
	debris.one_shot = true
	debris.explosiveness = 0.9
	debris.emitting = true
	debris.visibility_aabb = AABB(Vector3.ONE * -120.0, Vector3.ONE * 240.0)

	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	process.emission_sphere_radius = 1.0
	process.direction = Vector3.UP
	process.spread = 180.0
	process.initial_velocity_min = 14.0
	process.initial_velocity_max = 42.0
	process.gravity = Vector3(0, -26.0, 0)
	process.angular_velocity_min = -340.0
	process.angular_velocity_max = 340.0
	process.scale_min = 0.25
	process.scale_max = 1.0
	debris.process_material = process

	var box := BoxMesh.new()
	box.size = Vector3.ONE * 0.7
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.12, 0.13, 0.14)
	material.metallic = 0.8
	material.roughness = 0.4
	box.material = material
	debris.draw_pass_1 = box
	add_child(debris)
