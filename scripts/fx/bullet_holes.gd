extends MultiMeshInstance3D
## Bullet holes on one part of an airframe. They move with it, and the oldest makes way when
## there are too many. Decals would not do, since the Mobile renderer allows few per mesh.

const SHADER := preload("res://shaders/bullet_hole.gdshader")
const MAX_HOLES := 24
const SIZE := Vector2(0.75, 1.15) # Width of the whole mark. The hole is about a third of it.
const LIFT := 0.012 # Off the paint, in metres.

static var _quad: QuadMesh

var _next := 0


func _init() -> void:
	if _quad == null:
		_quad = QuadMesh.new()
		_quad.size = Vector2.ONE
		var material := ShaderMaterial.new()
		material.shader = SHADER
		_quad.material = material
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_custom_data = true
	multimesh.mesh = _quad
	multimesh.instance_count = MAX_HOLES
	multimesh.visible_instance_count = 0
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## The place is in the aircraft's space, and "into" leads from there to that of this part.
func add(into: Transform3D, at: Vector3, normal: Vector3, rng: RandomNumberGenerator) -> void:
	var up := Vector3.BACK if absf(normal.z) < 0.9 else Vector3.UP
	# The top of the mark points aft, where the airflow draws out the soot.
	var pose := Basis.looking_at(-normal, up).scaled_local(Vector3.ONE * rng.randf_range(SIZE.x, SIZE.y))
	multimesh.set_instance_transform(_next, into * Transform3D(pose, at + normal * LIFT))
	multimesh.set_instance_custom_data(_next, Color(rng.randf(), rng.randf(), 0.0, 0.0))
	_next = (_next + 1) % MAX_HOLES
	multimesh.visible_instance_count = mini(multimesh.visible_instance_count + 1, MAX_HOLES)


func clear() -> void:
	_next = 0
	multimesh.visible_instance_count = 0
