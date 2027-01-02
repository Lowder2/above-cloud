extends GPUParticles3D
## Dark smoke rising from a destroyed surface unit. It thins out after a while.
##
## Some wrecks burn with a tower of smoke instead, which climbs most of a kilometre and can be seen
## from far away. raise_tower() makes one. It stands by itself, so it outlasts a ship that sinks.

const BURN_TIME := 45.0
const TOWER_TIME := 80.0
const TOWER_LIFE := 26.0 # Seconds that the smoke takes to the top.
const MAX_TOWERS := 9
const TOWER_RANGE := 14000.0 # From the view.
## The chance of a tower, by the size of the blast of a unit: buildings and ships always have one.
const SURE_BLAST := 2.0
const LEAST_BLAST := 1.2
const VEHICLE_CHANCE := 0.3

static var _towers := 0
static var _rng := RandomNumberGenerator.new()

var width := 4.0
var tower := false


static func wants_tower(blast: float) -> bool:
	return blast >= SURE_BLAST or (blast >= LEAST_BLAST and _rng.randf() < VEHICLE_CHANCE)


## Returns null if it would be too far from the view, or if enough of them are burning.
static func raise_tower(parent: Node, at: Vector3, size: float, eye: Vector3) -> Node3D:
	if _towers >= MAX_TOWERS or at.distance_to(eye) > TOWER_RANGE:
		return null
	var smoke: Node3D = new()
	smoke.tower = true
	smoke.width = size
	smoke.position = at
	parent.add_child(smoke)
	return smoke


func _enter_tree() -> void:
	if tower:
		_towers += 1


func _exit_tree() -> void:
	if tower:
		_towers -= 1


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
	if tower:
		amount = 170
		lifetime = TOWER_LIFE
		visibility_aabb = AABB(Vector3(-500, -20, -500), Vector3(1000, 1100, 1000))
		process.spread = 6.0
		process.direction = Vector3(0.12, 1.0, 0.05)
		process.initial_velocity_min = 17.0
		process.initial_velocity_max = 27.0
		process.gravity = Vector3(0.7, 0.35, 0.25)
		process.scale_min = width * 2.0
		process.scale_max = width * 3.6
		growth.curve.set_point_value(0, 0.2)
		material.set_shader_parameter("fade_range", Vector2(TOWER_RANGE * 0.7, TOWER_RANGE))
		add_child(_build_blaze())
	await get_tree().create_timer(TOWER_TIME if tower else BURN_TIME, false).timeout
	emitting = false
	if tower:
		for blaze: GPUParticles3D in get_children():
			blaze.emitting = false
		await get_tree().create_timer(TOWER_LIFE, false).timeout
		queue_free()


## Flames at the foot of a tower.
func _build_blaze() -> GPUParticles3D:
	var blaze := GPUParticles3D.new()
	blaze.amount = 44
	blaze.lifetime = 1.5
	blaze.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	blaze.visibility_aabb = AABB(Vector3(-60, -10, -60), Vector3(120, 120, 120))
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	process.emission_sphere_radius = width * 0.6
	process.direction = Vector3.UP
	process.spread = 14.0
	process.initial_velocity_min = width * 1.2
	process.initial_velocity_max = width * 2.6
	process.gravity = Vector3.ZERO
	process.scale_min = width * 0.45
	process.scale_max = width * 1.0
	var ramp := GradientTexture1D.new()
	ramp.gradient = Gradient.new()
	ramp.gradient.set_color(0, Color(1.0, 0.72, 0.22, 0.9))
	ramp.gradient.set_color(1, Color(0.12, 0.03, 0.01, 0.0))
	ramp.gradient.add_point(0.5, Color(1.0, 0.24, 0.03, 0.8))
	process.color_ramp = ramp
	blaze.process_material = process
	var flame := ShaderMaterial.new()
	flame.shader = preload("res://shaders/blast.gdshader")
	flame.render_priority = 102
	flame.set_shader_parameter("brightness", 2.6)
	flame.set_shader_parameter("fade_range", Vector2(TOWER_RANGE * 0.7, TOWER_RANGE))
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * 2.0
	quad.material = flame
	blaze.draw_pass_1 = quad
	return blaze
