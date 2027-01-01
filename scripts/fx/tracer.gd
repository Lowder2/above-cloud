extends MeshInstance3D
## A glowing cannon round. Whoever fires it works out whether it hits. One that does can follow
## its target and do the damage on arrival, so nothing is hurt before it is seen to be hit.

const SHADER := preload("res://shaders/tracer.gdshader")
const TARGET := preload("res://scripts/weapons/target.gd")
const ROUND_SPEED := 1800.0 # Of every cannon on a jet.
const BOUNDS := AABB(Vector3.ONE * -16.0, Vector3.ONE * 32.0)

static var _quad: QuadMesh
static var _glow: ShaderMaterial
static var _heavy_glow: ShaderMaterial

## From the gun of an A-10: shorter and redder, and it never reaches back past the muzzle. Set it before the round flies.
var heavy := false
var _start: Vector3
var _prey: Variant # May be gone before the round arrives.
var _spot: Vector3 # Where it lands, in the space of its prey.
var _damage := 0.0
var _time := 1.0
var _left := 0.0
var _shown := 0.0


## Add it to the scene, then call this.
func fly(start: Vector3, dir: Vector3, distance: float, flight_time: float) -> void:
	set_process(false)
	set_physics_process(false)
	_light_up()
	global_position = start
	look_at(start + dir, Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.98 else Vector3.BACK)
	var tween := create_tween()
	tween.tween_property(self, "global_position", start + dir * distance, flight_time)
	tween.tween_callback(queue_free)


## Or this, for a round that will land at a point in the space of its prey.
func chase(start: Vector3, prey: Node3D, spot: Vector3, damage: float, flight_time: float) -> void:
	_light_up()
	_start = start
	_prey = prey
	_spot = spot
	_damage = damage
	_time = flight_time
	_left = flight_time
	global_position = start
	_process(0.0)


func _physics_process(delta: float) -> void:
	_left -= delta
	if not is_instance_valid(_prey) or not _prey.alive:
		var ahead := -global_basis.z
		fly(global_position, ahead, 1500.0, 1500.0 / ROUND_SPEED)
	elif _left <= 0.0:
		set_physics_process(false)
		queue_free()
		TARGET.land_round(_prey, _damage, _spot, -global_basis.z)


## On a straight line to where the prey will be, as far as anybody can tell by now.
func _process(delta: float) -> void:
	_shown = minf(_shown + delta, _time)
	if not is_instance_valid(_prey):
		return
	var end: Vector3 = lead(_prey, _time - _shown) + _prey.global_basis * _spot
	global_position = _start.lerp(end, _shown / _time)
	var dir := _start.direction_to(end)
	look_at(global_position + dir, Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.98 else Vector3.BACK)


## The middle of a target after this many seconds, if it holds its turn.
static func lead(prey: Node3D, time: float) -> Vector3:
	return prey.current_position() + (prey.path_ahead(time) if prey.is_aircraft else prey.velocity * time)


func _light_up() -> void:
	if _quad == null:
		_quad = QuadMesh.new()
		_quad.size = Vector2.ONE * 2.0
		_glow = ShaderMaterial.new()
		_glow.shader = SHADER
		_heavy_glow = ShaderMaterial.new()
		_heavy_glow.shader = SHADER
		_heavy_glow.set_shader_parameter("half_length", 4.5)
		_heavy_glow.set_shader_parameter("ahead", 5.0)
		_heavy_glow.set_shader_parameter("core_radius", 0.15)
		_heavy_glow.set_shader_parameter("core_color", Vector3(5.0, 2.1, 0.6))
		_heavy_glow.set_shader_parameter("halo_color", Vector3(1.3, 0.3, 0.05))
	mesh = _quad
	material_override = _heavy_glow if heavy else _glow
	custom_aabb = BOUNDS
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
