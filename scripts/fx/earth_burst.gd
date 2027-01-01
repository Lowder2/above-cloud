extends Node3D
## A fountain of earth or spray where the rounds of a heavy cannon walk over the surface.

const RISE := 1.1 # Seconds.

static var _process: ParticleProcessMaterial
static var _quads: Array[QuadMesh] = []


func _ready() -> void:
	if _process == null:
		_prepare()
	var dirt := GPUParticles3D.new()
	dirt.amount = 14
	dirt.lifetime = RISE
	dirt.one_shot = true
	dirt.explosiveness = 0.94
	dirt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	dirt.visibility_aabb = AABB(Vector3(-12, -4, -12), Vector3(24, 30, 24))
	dirt.process_material = _process
	dirt.draw_pass_1 = _quads[0 if global_position.y > 0.5 else 1]
	dirt.emitting = true
	add_child(dirt)
	await get_tree().create_timer(RISE + 0.3, false).timeout
	queue_free()


static func _prepare() -> void:
	_process = ParticleProcessMaterial.new()
	_process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	_process.emission_sphere_radius = 1.2
	_process.direction = Vector3.UP
	_process.spread = 24.0
	_process.initial_velocity_min = 7.0
	_process.initial_velocity_max = 21.0
	_process.gravity = Vector3(0.0, -18.0, 0.0)
	_process.scale_min = 2.0
	_process.scale_max = 4.6
	var growth := CurveTexture.new()
	growth.curve = Curve.new()
	growth.curve.add_point(Vector2(0.0, 0.35))
	growth.curve.add_point(Vector2(1.0, 1.0))
	_process.scale_curve = growth
	var fade := GradientTexture1D.new()
	fade.gradient = Gradient.new()
	fade.gradient.set_color(0, Color(1.0, 1.0, 1.0, 0.85))
	fade.gradient.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	_process.color_ramp = fade
	for tint: Color in [Color(0.30, 0.235, 0.165), Color(0.80, 0.86, 0.90)]:
		var material := ShaderMaterial.new()
		material.shader = preload("res://shaders/earth_burst.gdshader")
		material.set_shader_parameter("tint", Vector3(tint.r, tint.g, tint.b))
		material.render_priority = 101
		var quad := QuadMesh.new()
		quad.material = material
		_quads.append(quad)
