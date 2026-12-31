extends MeshInstance3D
## A burning decoy flies independently of the aircraft that released it.

const TRAIL := preload("res://scripts/fx/missile_trail.gd")
const BURN_TIME := 2.5

const is_aircraft := false

var velocity: Vector3
var alive: bool:
	get: return not is_queued_for_deletion()
var _age := 0.0


func _ready() -> void:
	top_level = true
	var glow := ShaderMaterial.new()
	glow.shader = preload("res://shaders/flare.gdshader")
	glow.render_priority = 103
	mesh = QuadMesh.new()
	material_override = glow
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var trail := TRAIL.new()
	trail.source = self
	trail.kind = TRAIL.Kind.FLARE
	get_tree().current_scene.add_child(trail)


func aim_point() -> Vector3:
	return global_position


func _physics_process(delta: float) -> void:
	_age += delta
	if _age >= BURN_TIME:
		queue_free()
		return
	velocity *= exp(-1.35 * delta)
	velocity += Vector3.DOWN * 9.81 * delta
	global_position += velocity * delta
	scale = Vector3.ONE * (1.0 - smoothstep(BURN_TIME - 0.4, BURN_TIME, _age))
