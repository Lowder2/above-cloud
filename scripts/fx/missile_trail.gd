extends MultiMeshInstance3D
## Volumetric smoke behind a missile, flare, wreck or damaged jet. The scene owns the smoke
## so it can finish dispersing after its source disappears.
##
## Each puff covers a stretch of the path and is written once. smoke_trail.gdshader
## grows, drifts, lights and fades it from there, so old smoke costs no script time.

const LIFETIME := 6.0
const SMOKE_SHADER := preload("res://shaders/smoke_trail.gdshader")
## Longest stretch of path one puff covers.
const SPACING := 8.0

enum Kind { MISSILE, FLARE, WRECK, DAMAGE, OWN_DAMAGE }

var source: Node3D
var nozzle_z := 0.0
var kind := Kind.MISSILE
var top_speed := 920.0 # Of a missile. Sets how many puffs there is room for.
var lifetime := LIFETIME
## Where the source last emitted smoke, in world space.
var head := Vector3.ZERO
var _spacing := SPACING
var _drift := 2.2
var _anchor := Vector3.ZERO
var _anchor_time := 0.0
var _emitted := 0
var _time := 0.0
var _last_smoke := 0.0
var _bounds := AABB()
var _smoke := ShaderMaterial.new()
## Smoke must not disturb the global random stream, which decides gameplay rolls.
var _random := RandomNumberGenerator.new()

static var _quad: QuadMesh


func _ready() -> void:
	top_level = true
	process_physics_priority = 1 # Sample after guidance and movement.
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_smoke.shader = SMOKE_SHADER
	_smoke.render_priority = 101
	var fastest := top_speed
	match kind:
		Kind.FLARE:
			lifetime = 1.5
			fastest = 330.0
			_spacing = 2.4
			_drift = 0.8
			_smoke.set_shader_parameter("radius", Vector2(0.35, 2.6))
			_smoke.set_shader_parameter("rise", 1.5)
			_smoke.set_shader_parameter("thickness", 1.3)
			_smoke.set_shader_parameter("heat_time", 0.10)
			_smoke.set_shader_parameter("near_fade", Vector2(3.0, 22.0))
		Kind.WRECK:
			lifetime = 3.6
			fastest = 520.0
			_spacing = 4.5
			_drift = 3.0
			_smoke.set_shader_parameter("radius", Vector2(1.5, 11.0))
			_smoke.set_shader_parameter("rise", 16.0)
			_smoke.set_shader_parameter("thickness", 2.6)
			_smoke.set_shader_parameter("albedo", Vector3(0.085, 0.078, 0.072))
			_smoke.set_shader_parameter("heat_time", 0.05)
			_smoke.set_shader_parameter("near_fade", Vector2(2.0, 14.0))
		Kind.DAMAGE, Kind.OWN_DAMAGE:
			lifetime = 2.6
			fastest = 650.0
			_spacing = 5.5
			_drift = 1.2
			_smoke.set_shader_parameter("radius", Vector2(0.7, 4.6))
			_smoke.set_shader_parameter("rise", 6.0)
			_smoke.set_shader_parameter("thickness", 1.5)
			_smoke.set_shader_parameter("albedo", Vector3(0.05, 0.047, 0.045))
			_smoke.set_shader_parameter("heat_time", 0.0)
			_smoke.set_shader_parameter("near_fade", Vector2(4.0, 30.0))
			if kind == Kind.OWN_DAMAGE:
				# A thin stream that passes under the chase camera and is gone before it gets there.
				_smoke.set_shader_parameter("radius", Vector2(0.3, 4.6))
				_smoke.set_shader_parameter("near_fade", Vector2(2.5, 13.0))
	_smoke.set_shader_parameter("lifetime", lifetime)
	material_override = _smoke

	if _quad == null:
		_quad = QuadMesh.new()
		_quad.size = Vector2.ONE * 2.0
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_custom_data = true
	multimesh.mesh = _quad
	# Room for every puff alive at top speed, and at least one per physics step.
	var step := 1.0 / Engine.physics_ticks_per_second
	var per_step := ceilf(fastest * step / _spacing)
	multimesh.instance_count = ceili(lifetime / step * per_step) + 2
	var empty := PackedFloat32Array()
	empty.resize(multimesh.instance_count * 16)
	multimesh.buffer = empty

	head = _nozzle()
	global_transform = Transform3D(Basis.IDENTITY, head)


func _nozzle() -> Vector3:
	return source.global_position + source.global_basis.z * nozzle_z


func _physics_process(delta: float) -> void:
	_time += delta
	if is_instance_valid(source) and not source.is_queued_for_deletion():
		_extend()
	elif _time - _last_smoke >= lifetime:
		queue_free()


func _process(_delta: float) -> void:
	_smoke.set_shader_parameter("now", _time)


## Stretch the newest puff to the nozzle, starting others as it fills up.
func _extend() -> void:
	head = _nozzle()
	var target := head - global_position
	var path := target - _anchor
	if path.length() < 0.01:
		return
	_last_smoke = _time
	var pieces := ceili(path.length() / _spacing)
	var began := _anchor
	var began_time := _anchor_time
	for i in pieces:
		var weight := float(i + 1) / pieces
		var finish := began.lerp(target, weight)
		_place_puff(_anchor, finish, lerpf(began_time, _time, weight))
		if i < pieces - 1 or path.length() > _spacing * 0.5:
			_emitted += 1
			_anchor = finish
			_anchor_time = lerpf(began_time, _time, weight)
	_bounds = _bounds.expand(target)
	custom_aabb = _bounds.grow(32.0)


func _place_puff(from: Vector3, to: Vector3, born: float) -> void:
	var slot := slot_of(_emitted)
	# Seeded per puff, so the newest one keeps its drift while it stretches.
	_random.seed = hash(get_instance_id() + _emitted)
	var random := Vector3(_random.randfn(), _random.randfn(), _random.randfn()) * _drift
	multimesh.set_instance_transform(slot, Transform3D(Basis((to - from) * 0.5, random, Vector3.ZERO), (from + to) * 0.5))
	multimesh.set_instance_custom_data(slot, Color(born, _random.randf(), 0.0, 0.0))


## Newer puffs take lower slots. They draw first, behind older smoke, when chasing the source.
func slot_of(puff: int) -> int:
	return multimesh.instance_count - 1 - puff % multimesh.instance_count
