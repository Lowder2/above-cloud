extends RefCounted
## Merges an imported aircraft into one light mesh for distant drawing. Any model in the
## catalog works.

const CATALOG := preload("res://scripts/player/aircraft_catalog.gd")
const MAX_ERROR := 0.9 # Metres of deviation. Hardly more than a pixel from 1 km away.
const SKIPPED := ["cockpit", "flightdeck", "chase_target", "fan_", "_pitch"] # Inside, or too small to see.


static func build(spec: Dictionary) -> ArrayMesh:
	var root: Node3D = load(spec.model_path).instantiate()
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var wings := PackedVector2Array() # U is 1 on the right swing wing and -1 on the left one.
	var hinge := Vector3.ZERO
	var indices := PackedInt32Array()
	var paint: StandardMaterial3D
	var most_triangles := 0
	for part: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		var label := part.name.to_lower()
		if part.mesh == null or _is_lowered_gear(part, root) or SKIPPED.any(func(skip): return label.contains(skip)):
			continue
		var pose := part.transform
		var wing := _wing_side(part)
		if wing > 0.0 and label == "wing_r":
			hinge = part.position
		var parent := part.get_parent()
		while parent != root and parent is Node3D:
			pose = parent.transform * pose
			parent = parent.get_parent()
		if parent == root:
			pose = root.transform * pose
		for surface in part.mesh.get_surface_count():
			var source := _simplify(part.mesh.surface_get_arrays(surface))
			var lod: PackedInt32Array = source[Mesh.ARRAY_INDEX]
			var material := part.mesh.surface_get_material(surface) as StandardMaterial3D
			if material != null and material.albedo_texture != null and lod.size() > most_triangles:
				most_triangles = lod.size()
				paint = material
			# A negative U marks parts the shader fills with dark glass.
			var glass := label.contains("canopy") or label.contains("glass") or label.contains("glazing")
			var remap := {}
			for index in lod:
				if not remap.has(index):
					remap[index] = vertices.size()
					vertices.append(pose * source[Mesh.ARRAY_VERTEX][index])
					normals.append((pose.basis * source[Mesh.ARRAY_NORMAL][index]).normalized())
					var mapped: bool = source[Mesh.ARRAY_TEX_UV] != null and not glass
					wings.append(Vector2(wing, 0.0))
					uvs.append(source[Mesh.ARRAY_TEX_UV][index] if mapped else Vector2(-10.0, 0.0))
				indices.append(remap[index])
	root.free()

	var mesh := ArrayMesh.new()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	if spec.has("wing_sweep"):
		arrays[Mesh.ARRAY_TEX_UV2] = wings
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var body := ShaderMaterial.new()
	body.shader = preload("res://shaders/far_jet.gdshader")
	if paint != null:
		body.set_shader_parameter("paint", paint.albedo_texture)
		body.set_shader_parameter("tint", paint.albedo_color)
	if spec.has("wing_sweep"):
		body.set_shader_parameter("wing_hinge", hinge)
		body.set_shader_parameter("wing_sweep", Vector3(spec.wing_sweep.from, spec.wing_sweep.to, deg_to_rad(spec.wing_sweep.angle)))
	mesh.surface_set_material(0, body)

	# The team marker shares the instance data, so it costs no extra updates.
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, QuadMesh.new().get_mesh_arrays())
	var marker := ShaderMaterial.new()
	marker.shader = preload("res://shaders/far_marker.gdshader")
	marker.render_priority = 120
	mesh.surface_set_material(1, marker)

	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, spark_arrays())
	var spark := ShaderMaterial.new()
	spark.shader = preload("res://shaders/far_jet_spark.gdshader")
	spark.set_shader_parameter("exhaust", CATALOG.exhaust_center(spec))
	spark.render_priority = 102
	mesh.surface_set_material(2, spark)
	return mesh


## One quad for the engine glow at z = 0 and one for the sun glint at z = 1.
static func spark_arrays() -> Array:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	var corners := PackedVector3Array()
	for z in 2:
		for corner in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
			corners.append(Vector3(corner.x, corner.y, z))
	arrays[Mesh.ARRAY_VERTEX] = corners
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3, 4, 5, 6, 4, 6, 7])
	return arrays


static func _is_lowered_gear(part: Node, root: Node) -> bool:
	while part != root:
		if part.name.to_lower() == "gear_down":
			return true
		part = part.get_parent()
	return false


## Flaps and spoilers are children of the wing and sweep with it.
static func _wing_side(part: Node) -> float:
	while part != null:
		match part.name.to_lower():
			"wing_r":
				return 1.0
			"wing_l":
				return -1.0
		part = part.get_parent()
	return 0.0


## The coarsest version within MAX_ERROR. The LODs made on import keep every seam of the
## occlusion layout, which is not drawn here, so without it a jet takes half the triangles.
static func _simplify(source: Array) -> Array:
	source[Mesh.ARRAY_TEX_UV2] = null
	source[Mesh.ARRAY_TANGENT] = null
	var welder := SurfaceTool.new()
	welder.create_from_arrays(source)
	welder.index()
	source = welder.commit_to_arrays()
	var mesh := ImporterMesh.new()
	mesh.add_surface(Mesh.PRIMITIVE_TRIANGLES, source)
	mesh.generate_lods(60.0, 25.0, [])
	for level in mesh.get_surface_lod_count(0):
		if mesh.get_surface_lod_size(0, level) <= MAX_ERROR:
			source[Mesh.ARRAY_INDEX] = mesh.get_surface_lod_indices(0, level)
	return source
