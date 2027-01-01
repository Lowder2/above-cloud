extends MeshInstance3D
## The open sea: rings around the player, dense nearby and wide far away, that reach past the
## horizon. ocean.gdshader shapes the waves in world space, so the rings can follow freely.

const RADIUS := 400000.0 # From the ceiling, a shorter sea would end below the horizon.
const SPOKES := 144
const FIRST_RING := 5.0
const GROWTH := 1.055 # Each ring is this much wider than the last.

@export var jet: Node3D # What to follow.
var material := ShaderMaterial.new()


func _init() -> void:
	mesh = _rings()
	material.shader = preload("res://shaders/ocean.gdshader")
	material.set_shader_parameter("waves", preload("res://assets/ocean/waves.png"))
	material_override = material
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	extra_cull_margin = 4.0


## Steepness of the waves, and the colors of deep water and of the ground below.
func set_water(state: float, color: Color, bed: Color) -> void:
	material.set_shader_parameter("sea_state", state)
	material.set_shader_parameter("water_color", color)
	material.set_shader_parameter("sand_color", bed)


## The sky's colors, and direct and sky light compared to day.
func set_lighting(sky: Dictionary, direct: Color, ambient: Color, fill := 1.0) -> void:
	for uniform: String in sky:
		material.set_shader_parameter(uniform, sky[uniform])
	var glow := (Color(0.36, 0.42, 0.50) * ambient + Color(0.12, 0.11, 0.09) * direct).linear_to_srgb()
	material.set_shader_parameter("cloud_color", Color(glow.r, glow.g, glow.b))
	material.set_shader_parameter("sky_light", (Color(0.45, 0.57, 0.75) * ambient * fill).linear_to_srgb())


func _physics_process(_delta: float) -> void:
	recenter()


func recenter() -> void:
	if is_instance_valid(jet):
		global_position = Vector3(jet.global_position.x, global_position.y, jet.global_position.z)


static func _rings() -> ArrayMesh:
	var vertices := PackedVector3Array([Vector3.ZERO])
	var indices := PackedInt32Array()
	var radius := FIRST_RING
	var ring := 0
	while true:
		for spoke in SPOKES:
			var angle := TAU * (spoke + 0.5 * (ring % 2)) / SPOKES
			vertices.append(Vector3(cos(angle) * radius, 0.0, sin(angle) * radius))
		var first := 1 + ring * SPOKES
		for spoke in SPOKES:
			var next := (spoke + 1) % SPOKES
			if ring == 0:
				indices.append_array([0, first + spoke, first + next])
				continue
			var inner := first - SPOKES
			# Every other ring is turned by half a step, which keeps the triangles even.
			if ring % 2 == 1:
				indices.append_array([inner + spoke, first + spoke, inner + next, inner + next, first + spoke, first + next])
			else:
				indices.append_array([inner + spoke, first + spoke, first + next, inner + spoke, first + next, inner + next])
		if radius >= RADIUS:
			break
		radius = minf(radius * GROWTH, RADIUS)
		ring += 1
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_INDEX] = indices
	var rings := ArrayMesh.new()
	rings.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return rings
