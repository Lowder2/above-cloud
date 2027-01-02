extends Node3D
## Visual airframe only. The combat jet gives up its model at the moment of defeat.
##
## A fighter explodes in the air after a few seconds. A bomber falls all the way down, where it hurts
## whatever it lands on, and some crews steer for a target with the last of their strength.

const EXPLOSION := preload("res://scripts/fx/explosion.gd")
const TRAIL := preload("res://scripts/fx/missile_trail.gd")
const TARGET := preload("res://scripts/weapons/target.gd")
const MIN_DELAY := 2.25
const MAX_DELAY := 3.0
const STEER_PUSH := 30.0 # Metres per second squared, sideways, of a crew that still steers.

var velocity: Vector3
var time_left := randf_range(MIN_DELAY, MAX_DELAY)
var _roll_rate: float
var _spin: float
var _size := 1.0
var _battle: Node3D # Only of a bomber.
var _prey: Node3D # What its crew steers for. May be gone.
var _mark := Vector3.INF # Where that is, or was.


func launch(jet: CharacterBody3D) -> void:
	process_physics_priority = -1 # Move before the crash camera follows the wreck.
	jet.get_parent().add_child(self)
	global_transform = jet.global_transform
	velocity = jet.velocity if not jet.velocity.is_zero_approx() else -global_basis.z * jet.speed
	_roll_rate = jet._roll_vel
	var side: float = signf(_roll_rate) if absf(_roll_rate) > 0.2 else [-1.0, 1.0].pick_random()
	_spin = side * randf_range(0.75, 1.8)
	jet.model.reparent(self)
	jet.model.set_team(-1.0) # Out of the fight, so it no longer stands out.

	var fire := _build_fire()
	fire.position = jet.aircraft_spec.get("smoke_offset", Vector3(1.25, 0.4, 2.8)) * Vector3(-side, 1.0, 1.0)
	_size = jet.reach / TARGET.JET_REACH
	if _size > 1.0: # A bomber is too heavy to tumble like a fighter.
		_spin *= 0.3
	if jet.is_heavy():
		_battle = jet.battle
		time_left = INF
		_prey = _battle.last_target(jet, velocity)
		if _prey:
			_mark = _prey.global_position
	add_child(fire)
	var smoke := TRAIL.new()
	smoke.source = fire
	smoke.kind = TRAIL.Kind.WRECK
	get_parent().add_child(smoke)

	AudioBank.play_at("airframe_kill", global_position, 700.0, 5.0, self)
	var burning := AudioStreamPlayer3D.new()
	burning.bus = &"SFX"
	burning.stream = AudioBank.stream("wreck_fall")
	burning.unit_size = 70.0
	burning.max_distance = 1800.0
	add_child(burning)
	burning.play()


func _physics_process(delta: float) -> void:
	var step := minf(delta, time_left)
	time_left -= step
	var start := global_position
	var previous_velocity := velocity
	if _mark != Vector3.INF:
		_steer(step)
	var drag := exp(-0.16 * step)
	velocity *= Vector3(drag, 1.0 if _battle else drag, drag) # A bomber plummets, see _falling() in air_battle.gd.
	velocity += Vector3.DOWN * 9.81 * step
	var end := start + (previous_velocity + velocity) * (0.5 * step)

	# The sea is a visual surface. Clip the sweep there so the seabed cannot win.
	var water := end.y <= 0.0
	if water:
		end = start.lerp(end, clampf(start.y / maxf(start.y - end.y, 0.001), 0.0, 1.0))
		end.y = 0.0
	elif _battle: # It may fall where the ground has no body.
		var floor_y: float = _battle.terrain.surface_height(end.x, end.z)
		if end.y <= floor_y:
			global_position = Vector3(end.x, floor_y, end.z)
			_explode(EXPLOSION.Surface.GROUND)
			return
	var query := PhysicsRayQueryParameters3D.create(start, end, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	global_position = hit.position if not hit.is_empty() else end
	if not hit.is_empty():
		_explode(EXPLOSION.Surface.GROUND)
		return
	if water or is_zero_approx(time_left):
		_explode(EXPLOSION.Surface.WATER if water else EXPLOSION.Surface.AIR)
		return

	if _mark != Vector3.INF: # In a dive, under what control is left.
		_roll_rate = move_toward(_roll_rate, 0.0, 1.2 * step)
		rotate_object_local(Vector3.BACK, _roll_rate * step)
		var nose := -global_basis.z
		var turn := nose.cross(velocity.normalized())
		if turn.length_squared() > 0.0001:
			global_basis = global_basis.rotated(turn.normalized(), minf(nose.angle_to(velocity), 0.35 * step)).orthonormalized()
		return
	# Bank into the damaged side and let the nose drop independently of the roll.
	_roll_rate = move_toward(_roll_rate, _spin, 1.8 * step)
	rotate_object_local(Vector3.BACK, _roll_rate * step)
	var down_axis := (-global_basis.z).cross(Vector3.DOWN)
	if down_axis.length_squared() > 0.0001:
		global_basis = global_basis.rotated(down_axis.normalized(), 0.19 * down_axis.length() * step)


## Keep the point of impact on the target for as long as there is height left.
func _steer(step: float) -> void:
	if is_instance_valid(_prey):
		_mark = _prey.global_position
	var left: float = _battle.time_to_fall(global_position.y - _mark.y, velocity.y)
	if left < 0.3:
		return
	var wanted: Vector3 = (_mark - global_position) / _battle.carry(left)
	velocity = velocity.move_toward(Vector3(wanted.x, velocity.y, wanted.z), STEER_PUSH * step)


func _explode(surface: EXPLOSION.Surface) -> void:
	var boom := EXPLOSION.new()
	boom.surface = surface
	boom.position = position
	boom.blast_scale = EXPLOSION.PLANE * _size
	boom.wreck_blast = true
	get_parent().add_child(boom)
	if _battle:
		_battle.crash_heavy(global_position)
	queue_free()


func _build_fire() -> GPUParticles3D:
	var fire := GPUParticles3D.new()
	fire.amount = 36
	fire.lifetime = 0.28
	fire.preprocess = 0.12
	fire.local_coords = true
	fire.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fire.visibility_aabb = AABB(Vector3(-5, -5, -5), Vector3(10, 10, 25))
	var process := ParticleProcessMaterial.new()
	process.direction = Vector3.BACK
	process.spread = 11.0
	process.initial_velocity_min = 21.0
	process.initial_velocity_max = 40.0
	process.gravity = Vector3.ZERO
	process.scale_min = 1.2
	process.scale_max = 2.4
	var ramp := GradientTexture1D.new()
	ramp.gradient = Gradient.new()
	ramp.gradient.set_color(0, Color(1.0, 0.76, 0.24))
	ramp.gradient.set_color(1, Color(0.15, 0.02, 0.005, 0.0))
	ramp.gradient.add_point(0.45, Color(1.0, 0.16, 0.012, 0.86))
	process.color_ramp = ramp
	fire.process_material = process
	var flame := ShaderMaterial.new()
	flame.shader = preload("res://shaders/blast.gdshader")
	flame.render_priority = 102
	flame.set_shader_parameter("brightness", 3.2)
	var quad := QuadMesh.new()
	quad.material = flame
	fire.draw_pass_1 = quad
	return fire
