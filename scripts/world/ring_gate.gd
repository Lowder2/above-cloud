extends Node3D
## Floating checkpoint gate. World tracks pass-through by distance so no
## bulky collision volume is needed.

signal passed

@export var radius := 26.0
@export var gate_material: ShaderMaterial

var is_passed := false
var _spinner: Node3D
var _visual: MeshInstance3D
var _spin := 0.0


func _ready() -> void:
	_spinner = Node3D.new()
	add_child(_spinner)

	_visual = MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = radius - 2.4
	torus.outer_radius = radius
	torus.rings = 48
	torus.ring_segments = 12
	_visual.mesh = torus
	_visual.rotation_degrees.x = 90.0
	if gate_material:
		_visual.material_override = gate_material
	_visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_spinner.add_child(_visual)

	var light := OmniLight3D.new()
	light.light_color = Color(0.2, 0.8, 1.0)
	light.light_energy = 2.0
	light.omni_range = radius * 2.2
	add_child(light)
	_spin = randf_range(-0.25, 0.25)


func _process(delta: float) -> void:
	_spinner.rotate_z(_spin * delta)


func mark_passed() -> void:
	if is_passed:
		return
	is_passed = true
	if gate_material:
		gate_material.set_shader_parameter("passed", 1.0)
	passed.emit()
