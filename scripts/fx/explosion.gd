extends Node3D
## Reusable one-shot explosion: fireball, smoke, debris, flash light and boom.

const BLAST_SHADER := preload("res://shaders/blast.gdshader")
# Each one lights the scene and runs several particle systems.
const MAX_ACTIVE_IN_LARGE_BATTLE := 10

## Values for blast_scale. The fireball reaches about 30 m per unit.
const PLANE := 4.6 # A falling wreck.
const CRASH := 4.0 # A jet that flew into something.
const MISSILE_HIT := 4.2
const MISSILE_MISS := 1.9
const MISSILE_KILL := 1.5 # Smaller, so that the falling wreck stays visible.
const BESIDE_CAMERA := 2.0 # The most when it goes off right next to the view.

enum Surface { AIR, GROUND, WATER }

static var _active := 0

@export var blast_scale := 1.0
var missile_hit := false
var wreck_blast := false
var surface := Surface.AIR
var _key_light: OmniLight3D
var _glare := 1.0 # Dimmed for a blast beside the camera, which would white out the view.


func _enter_tree() -> void:
	_active += 1


func _exit_tree() -> void:
	_active -= 1


func _ready() -> void:
	_play_sound()
	var battle: Node3D = get_tree().current_scene.get("battle")
	if battle and battle.is_large() and _active > MAX_ACTIVE_IN_LARGE_BATTLE:
		battle.draw_blast(global_position, blast_scale)
		queue_free()
		return
	var viewer := get_viewport().get_camera_3d()
	if viewer:
		var clear := smoothstep(25.0, 110.0, viewer.global_position.distance_to(global_position))
		_glare = lerpf(0.3, 1.0, clear)
		blast_scale = lerpf(minf(blast_scale, BESIDE_CAMERA), blast_scale, clear)
	_build_particles(true, 0.70, 49.0, 2.8, 9.0)
	_build_particles(false, 2.8, 16.0, 6.0, 12.0)
	_build_debris()
	if wreck_blast or (missile_hit and blast_scale >= 1.0):
		_build_fragments()

	_key_light = OmniLight3D.new()
	_key_light.light_color = Color(1.0, 0.62, 0.24)
	_key_light.light_energy = (42.0 if missile_hit else 14.0) * minf(blast_scale, 2.5) * _glare
	_key_light.omni_range = 90.0 * blast_scale
	# A shadow in all directions draws the land and every unit again, which took half of the time of
	# the graphics card in an attack on a group.
	_key_light.shadow_enabled = not (battle and battle.is_large())
	add_child(_key_light)
	var tween := create_tween()
	tween.tween_property(_key_light, "light_energy", 0.0, 0.55).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)

	await get_tree().create_timer(3.6, false).timeout
	queue_free()


func _play_sound() -> void:
	# These carry far enough to cut through the player's engine at seeker range.
	if surface == Surface.GROUND:
		AudioBank.play_at("ground_impact", global_position, 380.0 if wreck_blast else 300.0, 3.0)
	elif surface == Surface.WATER:
		AudioBank.play_at("water_impact", global_position, 340.0 if wreck_blast else 260.0, 3.0)
	elif missile_hit:
		AudioBank.play_at("missile_impact", global_position, 900.0, 6.0)
	else:
		AudioBank.play_at("explosion", global_position, 700.0 if wreck_blast else 200.0, 6.0 if wreck_blast else 3.0)


func _build_particles(fire: bool, lifetime: float, speed: float, scale_min: float, scale_max: float) -> void:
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
	process.direction = Vector3.UP
	process.spread = 180.0
	process.initial_velocity_min = speed * 0.35 * blast_scale
	process.initial_velocity_max = speed * blast_scale
	process.gravity = Vector3(0, -6.0 if fire else 1.4, 0)
	process.scale_min = scale_min * blast_scale
	process.scale_max = scale_max * blast_scale
	process.damping_min = 1.5
	process.damping_max = 4.0
	var ramp := GradientTexture1D.new()
	ramp.gradient = _fade_ramp(fire)
	process.color_ramp = ramp
	var growth := CurveTexture.new()
	growth.curve = Curve.new()
	growth.curve.add_point(Vector2(0.0, 0.55 if fire else 0.18))
	growth.curve.add_point(Vector2(0.32 if fire else 0.7, 1.0))
	growth.curve.add_point(Vector2(1.0, 0.45 if fire else 1.0))
	process.scale_curve = growth
	if not fire:
		process.turbulence_enabled = true
		process.turbulence_noise_strength = 1.6
	particles.process_material = process

	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * 2.0
	var material := ShaderMaterial.new()
	material.shader = BLAST_SHADER
	material.render_priority = 102 if fire else 101
	material.set_shader_parameter("brightness", 3.5 * _glare if fire else 1.0)
	quad.material = material
	particles.draw_pass_1 = quad
	add_child(particles)


func _fade_ramp(fire: bool) -> Gradient:
	var gradient := Gradient.new()
	if fire:
		gradient.set_color(0, Color(1.0, 0.95, 0.72))
		gradient.set_color(1, Color(0.09, 0.025, 0.01, 0.0))
		gradient.add_point(0.17, Color(1.0, 0.42, 0.045, 0.95))
		gradient.add_point(0.54, Color(0.86, 0.135, 0.018, 0.78))
		gradient.add_point(0.77, Color(0.48, 0.055, 0.01, 0.38))
	else:
		gradient.set_color(0, Color(0.15, 0.08, 0.04, 0.0))
		gradient.set_color(1, Color(0.23, 0.22, 0.2, 0.0))
		gradient.add_point(0.11, Color(0.045, 0.038, 0.035, 0.84))
		gradient.add_point(0.52, Color(0.12, 0.115, 0.11, 0.47))
	return gradient


func _build_fragments() -> void:
	# Hot streaks emerge beyond the fireball, falling and cooling in flight.
	var streaks := GPUParticles3D.new()
	streaks.amount = 36
	streaks.lifetime = 0.7
	streaks.explosiveness = 1.0
	streaks.one_shot = true
	var reach := maxf(blast_scale * 0.5, 1.0) # They always fly out of the fireball.
	streaks.visibility_aabb = AABB(Vector3.ONE * -145.0 * reach, Vector3.ONE * 290.0 * reach)
	streaks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var process := ParticleProcessMaterial.new()
	process.spread = 180.0
	process.initial_velocity_min = 55.0 * reach
	process.initial_velocity_max = 125.0 * reach
	process.gravity = Vector3.DOWN * 19.0
	process.particle_flag_align_y = true
	process.scale_min = 0.45
	process.scale_max = 1.0
	var ramp := GradientTexture1D.new()
	ramp.gradient = _fade_ramp(true)
	process.color_ramp = ramp
	streaks.process_material = process
	var shard := BoxMesh.new()
	shard.size = Vector3(0.7, 9.0, 0.7) * reach
	var material := ShaderMaterial.new()
	material.shader = preload("res://shaders/glow.gdshader")
	material.render_priority = 103
	material.set_shader_parameter("tint", Color(4.0 * _glare, 3.0 * _glare, 1.5 * _glare))
	shard.material = material
	streaks.draw_pass_1 = shard
	add_child(streaks)
	streaks.emitting = true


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
