extends MeshInstance3D
## A glowing cannon round. Only for show: whoever fires it works out the hit.

const SHADER := preload("res://shaders/tracer.gdshader")
const BOUNDS := AABB(Vector3.ONE * -16.0, Vector3.ONE * 32.0)

static var _quad: QuadMesh
static var _glow: ShaderMaterial


## Add it to the scene, then call this.
func fly(start: Vector3, dir: Vector3, distance: float, flight_time: float) -> void:
	if _quad == null:
		_quad = QuadMesh.new()
		_quad.size = Vector2.ONE * 2.0
		_glow = ShaderMaterial.new()
		_glow.shader = SHADER
	mesh = _quad
	material_override = _glow
	custom_aabb = BOUNDS
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	global_position = start
	look_at(start + dir, Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.98 else Vector3.BACK)
	var tween := create_tween()
	tween.tween_property(self, "global_position", start + dir * distance, flight_time)
	tween.tween_callback(queue_free)
