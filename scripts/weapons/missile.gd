extends Area3D
## Fire-and-forget air-to-air missile with limited homing, smoke trail and
## proximity fuse.

const EXPLOSION := preload("res://scripts/fx/explosion.gd")
const MAX_SPEED := 920.0
const ACCEL := 620.0
const PROXIMITY_RADIUS := 15.0
const AIR_COMBAT_TURN_RATE := 0.72

var target: Node3D
var target_group: StringName = &"targets"
var direction := Vector3.FORWARD
var speed := 340.0
var life := 9.0
var _armed := false
var _flight_time := 0.0
var _trail: GPUParticles3D


func _ready() -> void:
	collision_layer = 4
	_build_body()
	body_entered.connect(_on_body_entered)
	await get_tree().create_timer(0.14).timeout
	_armed = true


func _build_body() -> void:
	var collision := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 1.5
	collision.shape = sphere
	add_child(collision)

	var tube := MeshInstance3D.new()
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = 0.10
	cylinder.bottom_radius = 0.13
	cylinder.height = 3.6
	cylinder.radial_segments = 10
	tube.mesh = cylinder
	tube.rotation_degrees.x = 90.0
	var body_material := StandardMaterial3D.new()
	body_material.albedo_color = Color(0.78, 0.79, 0.80)
	body_material.metallic = 0.45
	body_material.roughness = 0.42
	tube.material_override = body_material
	add_child(tube)

	var nose := MeshInstance3D.new()
	var cone := CylinderMesh.new()
	cone.top_radius = 0.015
	cone.bottom_radius = 0.1
	cone.height = 0.7
	var nose_material := StandardMaterial3D.new()
	nose_material.albedo_color = Color(0.2, 0.23, 0.26)
	nose_material.metallic = 0.8
	nose_material.roughness = 0.3
	nose.mesh = cone
	nose.position = Vector3(0, 0, -2.05)
	nose.rotation_degrees.x = 90.0
	nose.material_override = nose_material
	add_child(nose)

	var fins := MeshInstance3D.new()
	var fin_mesh := BoxMesh.new()
	fin_mesh.size = Vector3(1.0, 0.05, 0.65)
	fins.mesh = fin_mesh
	fins.position = Vector3(0, 0, 1.35)
	fins.material_override = body_material
	add_child(fins)
	var fin2 := fins.duplicate() as MeshInstance3D
	fin2.rotation_degrees.z = 90.0
	add_child(fin2)

	var glow := MeshInstance3D.new()
	var glow_mesh := CylinderMesh.new()
	glow_mesh.top_radius = 0.02
	glow_mesh.bottom_radius = 0.13
	glow_mesh.height = 1.8
	glow.mesh = glow_mesh
	glow.position = Vector3(0, 0, 2.9)
	glow.rotation_degrees.x = -90.0
	var glow_material := StandardMaterial3D.new()
	glow_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glow_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	glow_material.albedo_color = Color(1.0, 0.62, 0.28, 0.9)
	glow.material_override = glow_material
	add_child(glow)

	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.65, 0.3)
	light.light_energy = 2.2
	light.omni_range = 7.0
	light.position = Vector3(0, 0, 2.4)
	add_child(light)

	_build_trail()

	var motor := AudioStreamPlayer3D.new()
	motor.stream = AudioBank.stream("missile")
	motor.unit_size = 30.0
	motor.max_distance = 1200.0
	motor.volume_db = -2.0
	motor.pitch_scale = randf_range(0.9, 1.1)
	add_child(motor)
	motor.play()


func _build_trail() -> void:
	_trail = GPUParticles3D.new()
	_trail.amount = 60
	_trail.lifetime = 1.35
	_trail.local_coords = false
	_trail.emitting = true
	_trail.visibility_aabb = AABB(Vector3.ONE * -140.0, Vector3.ONE * 280.0)
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	process.emission_sphere_radius = 0.22
	process.direction = Vector3(0, 0, 1)
	process.spread = 12.0
	process.initial_velocity_min = 3.0
	process.initial_velocity_max = 9.0
	process.gravity = Vector3(0, 0.6, 0)
	process.scale_min = 0.7
	process.scale_max = 2.6
	process.damping_min = 1.0
	process.damping_max = 2.5
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1.0, 0.85, 0.5, 0.85))
	ramp.set_color(1, Color(0.75, 0.78, 0.82, 0.0))
	var ramp_texture := GradientTexture1D.new()
	ramp_texture.gradient = ramp
	process.color_ramp = ramp_texture
	_trail.process_material = process
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * 1.7
	var material := ShaderMaterial.new()
	material.shader = preload("res://shaders/soft_particle.gdshader")
	material.set_shader_parameter("tint", Color(0.92, 0.8, 0.6))
	quad.material = material
	_trail.draw_pass_1 = quad
	_trail.position = Vector3(0, 0, 2.2)
	add_child(_trail)


func _physics_process(delta: float) -> void:
	if not is_inside_tree():
		return
	life -= delta
	_flight_time += delta
	if life <= 0.0:
		_detonate()
		return

	# Ace Combat missile profile: strong rail kick, rapid rocket boost up to ~Mach 2.7.
	var boost := ACCEL * (1.25 if _flight_time < 0.85 else 0.7)
	speed = minf(speed + boost * delta, MAX_SPEED)

	var previous := global_position
	if is_instance_valid(target) and target.get("alive") != false:
		var to_target: Vector3 = target.global_position - global_position
		var dist := to_target.length()
		if dist < PROXIMITY_RADIUS:
			_detonate()
			return
		var desired := to_target.normalized()
		# Slightly wider steering right after launch, full high-G homing once clear.
		var turn_gain := 0.45 if _flight_time < 0.16 else 1.0
		# A hard break can defeat a shot against either jet. Keep the existing
		# practice seeker for balloons and drop a jet that passes the missile.
		var turn_rate := AIR_COMBAT_TURN_RATE if target is CharacterBody3D else 4.2
		var max_turn := turn_rate * turn_gain * delta
		var angle := direction.angle_to(desired)
		if target is CharacterBody3D and angle > PI * 0.5:
			target = null
		elif angle > 0.0001:
			direction = direction.slerp(desired, clampf(max_turn / angle, 0.0, 1.0)).normalized()
	else:
		target = null

	global_position += direction * speed * delta
	var up_hint := Vector3.UP if absf(direction.dot(Vector3.UP)) < 0.97 else Vector3.BACK
	look_at(global_position + direction, up_hint)

	# Continuous segment proximity check so fast missiles never tunnel past targets.
	if is_instance_valid(target) and target.get("alive") != false:
		var closest := Geometry3D.get_closest_point_to_segment(target.global_position, previous, global_position)
		if closest.distance_to(target.global_position) < PROXIMITY_RADIUS:
			global_position = closest
			_detonate()
			return

	if _armed:
		var space := get_world_3d().direct_space_state
		var query := PhysicsRayQueryParameters3D.create(previous, global_position, collision_mask, [get_rid()])
		var hit := space.intersect_ray(query)
		if not hit.is_empty():
			global_position = hit.position
			_detonate()


func _on_body_entered(_body: Node3D) -> void:
	if _armed:
		_detonate()


func _detonate() -> void:
	if not is_inside_tree() or is_queued_for_deletion():
		return
	set_physics_process(false)
	_trail.emitting = false
	var boom: Node3D = EXPLOSION.new()
	boom.set("blast_scale", 0.85)
	get_tree().current_scene.add_child(boom)
	boom.global_position = global_position

	for node in get_tree().get_nodes_in_group(target_group):
		if is_instance_valid(node) and node.global_position.distance_to(global_position) < 19.0:
			if node.has_method("take_damage"):
				node.take_damage(3)
	queue_free()
