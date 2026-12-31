extends GPUParticles3D
## Dark smoke rising from a destroyed surface unit. It thins out after a while.

const BURN_TIME := 45.0

var width := 4.0


func _ready() -> void:
	amount = 60
	lifetime = 9.0
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	visibility_aabb = AABB(Vector3(-90, -10, -90), Vector3(180, 220, 180))
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	process.emission_sphere_radius = width * 0.35
	process.direction = Vector3(0.25, 1.0, 0.1)
	process.spread = 9.0
	process.initial_velocity_min = 7.0
	process.initial_velocity_max = 12.0
	process.gravity = Vector3(1.1, 0.5, 0.4)
	process.scale_min = width * 0.8
	process.scale_max = width * 1.4
	var growth := CurveTexture.new()
	growth.curve = Curve.new()
	growth.curve.add_point(Vector2(0.0, 0.35))
	growth.curve.add_point(Vector2(1.0, 1.0))
	process.scale_curve = growth
	var ramp := GradientTexture1D.new()
	ramp.gradient = Gradient.new()
	ramp.gradient.set_color(0, Color(0.30, 0.10, 0.03, 0.0))
	ramp.gradient.set_color(1, Color(0.20, 0.19, 0.18, 0.0))
	ramp.gradient.add_point(0.06, Color(0.10, 0.05, 0.03, 0.8))
	ramp.gradient.add_point(0.45, Color(0.06, 0.055, 0.05, 0.55))
	process.color_ramp = ramp
	process_material = process
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * 2.0
	var material := ShaderMaterial.new()
	material.shader = preload("res://shaders/blast.gdshader")
	material.render_priority = 101
	quad.material = material
	draw_pass_1 = quad
	await get_tree().create_timer(BURN_TIME, false).timeout
	emitting = false
