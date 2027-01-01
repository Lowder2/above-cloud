extends RefCounted
## Stand-ins made of simple shapes for every kind of surface unit that has no model yet, and the
## one mesh that the front draws for each kind, whether it comes from a file or from here.
##
## Each is a single surface with vertex colors. The nose points along -Z, and the origin lies on
## the ground or the waterline. To replace one, name a file under "model" in surface_catalog.gd.

const CATALOG := preload("res://scripts/surface/surface_catalog.gd")
const SHADER := preload("res://shaders/war_unit.gdshader")

const CONCRETE := Color(0.52, 0.51, 0.47)
const WALL := Color(0.60, 0.57, 0.49)
const ROOF := Color(0.30, 0.33, 0.33)
const STEEL := Color(0.43, 0.46, 0.48)
const HULL := Color(0.45, 0.50, 0.54)
const DECK := Color(0.27, 0.30, 0.32)
const PAINT := Color(0.44, 0.45, 0.33)
const CANVAS := Color(0.38, 0.38, 0.27)
const EARTH := Color(0.36, 0.28, 0.19)
const SAND := Color(0.62, 0.55, 0.40)
const DARK := Color(0.07, 0.07, 0.07)
const SKIN := Color(0.62, 0.47, 0.36)
const BRICK := Color(0.47, 0.30, 0.24)

const MAX_ERROR := 0.12 # Metres that a detailed model may lose when it is drawn many times.

static var _ready_made := {} # Look to its mesh.


## Collects shapes into one surface.
class Builder:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()

	func add(arrays: Array, pose: Transform3D, color: Color) -> void:
		var first := vertices.size()
		var tint := color.srgb_to_linear()
		var turn := pose.basis.inverse().transposed()
		var painted: bool = arrays[Mesh.ARRAY_COLOR] != null and not arrays[Mesh.ARRAY_COLOR].is_empty()
		for i in arrays[Mesh.ARRAY_VERTEX].size():
			vertices.append(pose * arrays[Mesh.ARRAY_VERTEX][i])
			normals.append((turn * arrays[Mesh.ARRAY_NORMAL][i]).normalized())
			colors.append(tint * arrays[Mesh.ARRAY_COLOR][i] if painted else tint)
		if arrays[Mesh.ARRAY_INDEX] == null:
			for i in arrays[Mesh.ARRAY_VERTEX].size():
				indices.append(first + i)
		else:
			for index in arrays[Mesh.ARRAY_INDEX]:
				indices.append(first + index)

	func shape(mesh: PrimitiveMesh, at: Vector3, color: Color, turn := Vector3.ZERO) -> void:
		add(mesh.get_mesh_arrays(), Transform3D(Basis.from_euler(turn), at), color)

	func box(size: Vector3, at: Vector3, color: Color, turn := Vector3.ZERO) -> void:
		var mesh := BoxMesh.new()
		mesh.size = size
		shape(mesh, at, color, turn)

	func tube(radius: float, height: float, at: Vector3, color: Color, turn := Vector3.ZERO, top := -1.0, sides := 10) -> void:
		var mesh := CylinderMesh.new()
		mesh.bottom_radius = radius
		mesh.top_radius = radius if top < 0.0 else top
		mesh.height = height
		mesh.radial_segments = sides
		mesh.rings = 0
		shape(mesh, at, color, turn)

	func prism(size: Vector3, at: Vector3, color: Color, turn := Vector3.ZERO, lean := 0.5) -> void:
		var mesh := PrismMesh.new()
		mesh.size = size
		mesh.left_to_right = lean
		shape(mesh, at, color, turn)

	## A flat outline seen from above, drawn up from one height to another. The lower edge can be
	## narrower, as on a ship.
	func extrude(outline: PackedVector2Array, low: float, high: float, color: Color, top_color: Color, taper := 1.0) -> void:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		var points := PackedVector3Array()
		var facing := PackedVector3Array()
		for i in outline.size():
			var a := outline[i]
			var b := outline[(i + 1) % outline.size()]
			var out := Vector3(a.y - b.y, 0.0, b.x - a.x).normalized()
			if out.dot(Vector3(a.x + b.x, 0.0, a.y + b.y)) < 0.0:
				out = -out
			var corners := [Vector3(a.x * taper, low, a.y * lerpf(taper, 1.0, 0.7)), Vector3(b.x * taper, low, b.y * lerpf(taper, 1.0, 0.7)), Vector3(b.x, high, b.y), Vector3(a.x, high, a.y)]
			var order := [0, 1, 2, 0, 2, 3]
			if (corners[1] - corners[0]).cross(corners[2] - corners[0]).dot(out) > 0.0:
				order = [0, 2, 1, 0, 3, 2] # Godot draws the clockwise side.
			for corner: int in order:
				points.append(corners[corner])
				facing.append(out)
		arrays[Mesh.ARRAY_VERTEX] = points
		arrays[Mesh.ARRAY_NORMAL] = facing
		add(arrays, Transform3D.IDENTITY, color)
		var lid := []
		lid.resize(Mesh.ARRAY_MAX)
		var top := PackedVector3Array()
		var up := PackedVector3Array()
		var triangles := Geometry2D.triangulate_polygon(outline)
		for i in range(0, triangles.size(), 3):
			var corners := [outline[triangles[i]], outline[triangles[i + 1]], outline[triangles[i + 2]]]
			if (corners[1] - corners[0]).cross(corners[2] - corners[0]) < 0.0:
				corners.reverse()
			for corner: Vector2 in corners:
				top.append(Vector3(corner.x, high, corner.y))
				up.append(Vector3.UP)
		lid[Mesh.ARRAY_VERTEX] = top
		lid[Mesh.ARRAY_NORMAL] = up
		add(lid, Transform3D.IDENTITY, top_color)

	func commit(material: Material) -> ArrayMesh:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_COLOR] = colors
		arrays[Mesh.ARRAY_INDEX] = indices
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(0, material)
		return mesh


## The mesh of a unit kind, or of one of the other looks a unit can have: truck, landing_craft,
## foxholes and berm.
static func mesh_of(look: String) -> ArrayMesh:
	if _ready_made.has(look):
		return _ready_made[look]
	var builder := Builder.new()
	var spec: Dictionary = CATALOG.KINDS.get(look, {})
	if spec.has("model"):
		_merge_model(builder, spec.model)
	else:
		_build(builder, look)
	var material := ShaderMaterial.new()
	material.shader = SHADER
	var mesh := builder.commit(material)
	_ready_made[look] = mesh
	return mesh


## The same as a node of its own, for missions that place a single unit.
static func node_of(kind: String) -> Node3D:
	var holder := Node3D.new()
	var part := MeshInstance3D.new()
	part.mesh = mesh_of(kind)
	var paint := StandardMaterial3D.new()
	paint.vertex_color_use_as_albedo = true
	paint.roughness = 0.85
	part.material_override = paint
	holder.add_child(part)
	return holder


static func _merge_model(builder: Builder, path: String) -> void:
	var root: Node3D = load(path).instantiate()
	for part: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		if part.mesh == null or part.name.to_lower().contains("waterline"):
			continue
		var pose := part.transform
		var parent := part.get_parent()
		while parent is Node3D:
			pose = parent.transform * pose
			parent = parent.get_parent()
		for surface in part.mesh.get_surface_count():
			var material := part.get_active_material(surface) as BaseMaterial3D
			builder.add(_simplify(part.mesh.surface_get_arrays(surface)), pose, material.albedo_color if material else Color.WHITE)
	root.free()


static func _simplify(source: Array) -> Array:
	if source[Mesh.ARRAY_INDEX] == null or source[Mesh.ARRAY_INDEX].size() < 600:
		return source
	if source[Mesh.ARRAY_COLOR] != null and not source[Mesh.ARRAY_COLOR].is_empty():
		return source # Painted vertices would lose their colors. Those models are simple anyway.
	var mesh := ImporterMesh.new()
	mesh.add_surface(Mesh.PRIMITIVE_TRIANGLES, source)
	mesh.generate_lods(60.0, 25.0, [])
	for level in mesh.get_surface_lod_count(0):
		if mesh.get_surface_lod_size(0, level) <= MAX_ERROR:
			source[Mesh.ARRAY_INDEX] = mesh.get_surface_lod_indices(0, level)
	# Leave out corners that no triangle uses any more.
	var used := {}
	var slim := []
	slim.resize(Mesh.ARRAY_MAX)
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	for index in source[Mesh.ARRAY_INDEX]:
		if not used.has(index):
			used[index] = vertices.size()
			vertices.append(source[Mesh.ARRAY_VERTEX][index])
			normals.append(source[Mesh.ARRAY_NORMAL][index])
		indices.append(used[index])
	slim[Mesh.ARRAY_VERTEX] = vertices
	slim[Mesh.ARRAY_NORMAL] = normals
	slim[Mesh.ARRAY_INDEX] = indices
	return slim


static func _build(b: Builder, look: String) -> void:
	match look:
		"infantry":
			_infantry(b)
		"truck":
			_truck(b)
		"howitzer":
			_howitzer(b)
		"landing_craft":
			_landing_craft(b)
		"destroyer":
			_destroyer(b)
		"bunker":
			_bunker(b)
		"trench":
			_trench(b)
		"gun_pit":
			_gun_pit(b)
		"command_post":
			_command_post(b)
		"barracks":
			_barracks(b)
		"factory":
			_factory(b)
		"platform":
			_platform(b)
		"foxholes":
			_foxholes(b)
		"berm":
			_berm(b)
		"depot":
			_depot(b)
		_:
			push_error("No placeholder for '%s'." % look)
			b.box(Vector3(4, 3, 7), Vector3(0, 1.5, 0), Color.MAGENTA)


# --- On the move ---

## Where the eight soldiers of a squad stand.
static func _places() -> Array[Vector2]:
	return [Vector2(-6, -3), Vector2(-3.4, -5), Vector2(0, -4), Vector2(3.2, -5.4), Vector2(6, -3), Vector2(-4, 1.5), Vector2(0.6, 2.6), Vector2(4.4, 1.4)]


static func _soldier(b: Builder, at: Vector3, low := 0.0) -> void:
	b.box(Vector3(0.5, 1.0, 0.36), at + Vector3(0, 0.5 - low, 0), CANVAS)
	b.box(Vector3(0.66, 0.75, 0.44), at + Vector3(0, 1.32 - low, 0), PAINT)
	b.box(Vector3(0.36, 0.36, 0.36), at + Vector3(0, 1.88 - low, 0), PAINT.darkened(0.25))
	b.box(Vector3(0.12, 0.12, 1.1), at + Vector3(0.25, 1.4 - low, -0.5), DARK)


static func _infantry(b: Builder) -> void:
	for place in _places():
		_soldier(b, Vector3(place.x, 0, place.y))


static func _truck(b: Builder) -> void:
	b.box(Vector3(2.4, 0.5, 7.2), Vector3(0, 1.0, 0), DARK)
	b.box(Vector3(2.4, 1.5, 1.9), Vector3(0, 1.95, -2.5), PAINT)
	b.box(Vector3(2.2, 0.7, 0.1), Vector3(0, 2.25, -3.46), DARK)
	b.box(Vector3(2.5, 1.9, 4.6), Vector3(0, 2.2, 1.1), CANVAS)
	for z in [-2.4, 1.2, 2.7]:
		b.tube(0.55, 2.7, Vector3(0, 0.55, z), DARK, Vector3(0, 0, PI * 0.5), -1.0, 8)


static func _howitzer(b: Builder) -> void:
	for side in [-1, 1]:
		b.box(Vector3(0.6, 1.0, 6.4), Vector3(side * 1.35, 0.55, 0), DARK)
	b.box(Vector3(2.7, 1.0, 6.6), Vector3(0, 1.3, 0), PAINT)
	b.box(Vector3(2.6, 1.3, 3.4), Vector3(0, 2.4, 1.2), PAINT.lightened(0.06))
	b.tube(0.16, 6.4, Vector3(0, 4.1, -3.1), STEEL.darkened(0.3), Vector3(-1.05, 0, 0), -1.0, 8)


static func _landing_craft(b: Builder) -> void:
	b.extrude(PackedVector2Array([Vector2(-3.4, -11), Vector2(3.4, -11), Vector2(3.6, 10), Vector2(-3.6, 10)]), -1.0, 0.7, STEEL, DECK, 0.85)
	for side in [-1, 1]:
		b.box(Vector3(0.5, 1.8, 19), Vector3(side * 3.2, 1.5, -0.5), STEEL)
	b.box(Vector3(6.4, 2.6, 0.4), Vector3(0, 1.9, -11), STEEL.darkened(0.15), Vector3(-0.25, 0, 0))
	b.box(Vector3(5.0, 2.6, 2.6), Vector3(0, 2.4, 8.2), STEEL.lightened(0.1))
	b.box(Vector3(2.6, 1.7, 6.0), Vector3(0, 1.6, -2.5), CANVAS)


static func _destroyer(b: Builder) -> void:
	var outline := PackedVector2Array([Vector2(0, -59), Vector2(3.4, -46), Vector2(6.2, -26), Vector2(7.0, 0), Vector2(6.8, 40), Vector2(5.8, 58), Vector2(-5.8, 58), Vector2(-6.8, 40), Vector2(-7.0, 0), Vector2(-6.2, -26), Vector2(-3.4, -46)])
	b.extrude(outline, -3.0, 5.2, HULL, DECK, 0.72)
	b.box(Vector3(10.5, 4.6, 34), Vector3(0, 7.4, 0), HULL.lightened(0.08))
	b.box(Vector3(9.0, 5.0, 10), Vector3(0, 11.8, -11), HULL.lightened(0.12))
	b.box(Vector3(9.2, 1.1, 0.4), Vector3(0, 13.0, -16.0), DARK)
	b.box(Vector3(5.5, 6.0, 7), Vector3(0, 12.0, 6), HULL.darkened(0.12))
	b.tube(0.45, 15, Vector3(0, 21, -7), STEEL, Vector3.ZERO, 0.15, 6)
	b.box(Vector3(5.5, 0.5, 0.8), Vector3(0, 23, -7), STEEL)
	b.box(Vector3(7.5, 4.6, 11), Vector3(0, 7.4, 27), HULL.lightened(0.05))
	b.box(Vector3(3.6, 2.4, 5.0), Vector3(0, 6.5, -34), HULL.lightened(0.05))
	b.tube(0.22, 7.5, Vector3(0, 7.3, -39.5), STEEL.darkened(0.3), Vector3(-PI * 0.47, 0, 0), -1.0, 6)
	b.box(Vector3(5.0, 0.7, 7), Vector3(0, 5.6, -24), DARK) # Launch cells.
	b.box(Vector3(9.5, 0.1, 15), Vector3(0, 5.3, 48), DECK.darkened(0.3))


# --- Standing ---

static func _bunker(b: Builder) -> void:
	# Each reaches well below the ground, so that it also fits on a slope.
	b.tube(8.6, 8.4, Vector3(0, -1.2, 0), CONCRETE, Vector3(0, PI / 8.0, 0), 6.0, 8)
	b.tube(4.2, 1.3, Vector3(0, 3.6, 0.6), CONCRETE.darkened(0.08), Vector3(0, PI / 8.0, 0), 3.4, 8)
	b.box(Vector3(8.2, 0.9, 1.6), Vector3(0, 1.9, -5.9), DARK)
	for side in [-1, 1]:
		b.box(Vector3(1.6, 0.9, 5.4), Vector3(side * 5.9, 1.9, -0.6), DARK)
	b.tube(0.16, 3.8, Vector3(0, 1.95, -7.6), STEEL.darkened(0.4), Vector3(PI * 0.5, 0, 0), -1.0, 6)
	_bank(b, 11.0, -1.15, 1.15, 1.5, 11)


## An earth wall along part of a circle, open at the back.
static func _bank(b: Builder, radius: float, from: float, to: float, height: float, parts: int) -> void:
	var length := radius * (to - from) / parts * 1.25
	for i in parts:
		var angle := lerpf(from, to, (i + 0.5) / parts)
		b.prism(Vector3(height * 2.4, height + 1.5, length), Vector3(sin(angle) * radius, (height - 1.5) * 0.5, -cos(angle) * radius), EARTH.lightened(0.05 * (i % 3)), Vector3(0, PI * 0.5 - angle, 0))


static func _trench(b: Builder) -> void:
	# A zigzag of dark floors between two banks of earth, with sandbags toward the enemy.
	var points := [Vector2(-22, 2), Vector2(-13, -3), Vector2(-4, 2), Vector2(5, -3), Vector2(14, 2), Vector2(22, -2)]
	for i in points.size() - 1:
		var a: Vector2 = points[i]
		var c: Vector2 = points[i + 1]
		var middle := (a + c) * 0.5
		var length := a.distance_to(c)
		var turn := Vector3(0, -atan2(c.y - a.y, c.x - a.x), 0)
		var side := Vector2(-(c.y - a.y), c.x - a.x).normalized()
		b.box(Vector3(length + 1.0, 1.0, 2.6), Vector3(middle.x, -0.35, middle.y), DARK, turn)
		for bank in [-1, 1]:
			var at: Vector2 = middle + side * 2.7 * bank
			b.prism(Vector3(4.0, 2.7, length + 1.4), Vector3(at.x, 0.1, at.y), EARTH.lightened(0.06 * (i % 2)), turn + Vector3(0, PI * 0.5, 0))
		var bags := middle - side * 2.3
		b.box(Vector3(length * 0.7, 0.6, 0.9), Vector3(bags.x, 1.5, bags.y), SAND, turn)
		_soldier(b, Vector3(middle.x, 0.1, middle.y))
		_soldier(b, Vector3(lerpf(a.x, c.x, 0.2), 0.1, lerpf(a.y, c.y, 0.2)))


static func _gun_pit(b: Builder) -> void:
	_bank(b, 6.0, -PI, PI, 1.5, 12)
	b.tube(2.1, 1.2, Vector3(0, 0.4, 0), STEEL.darkened(0.3), Vector3.ZERO, 1.7, 8)
	b.box(Vector3(2.0, 1.4, 2.4), Vector3(0, 1.7, 0.2), PAINT)
	for side in [-1, 1]:
		b.tube(0.11, 4.6, Vector3(side * 0.5, 3.1, -1.7), DARK, Vector3(-0.95, 0, 0), -1.0, 6)


static func _command_post(b: Builder) -> void:
	b.box(Vector3(50, 8, 44), Vector3(0, -3.8, 0), CONCRETE.darkened(0.1))
	b.extrude(PackedVector2Array([Vector2(-15, -9), Vector2(-10, -14), Vector2(10, -14), Vector2(15, -9), Vector2(15, 9), Vector2(-15, 9)]), 0.0, 7.0, CONCRETE, CONCRETE.darkened(0.15), 1.14)
	b.box(Vector3(20, 1.1, 0.8), Vector3(0, 4.4, -14.8), DARK)
	b.box(Vector3(13, 4, 9), Vector3(0, 9.0, 1), CONCRETE.lightened(0.05))
	b.box(Vector3(13.2, 1.3, 9.2), Vector3(0, 9.6, 1), DARK)
	b.tube(0.5, 22, Vector3(10, 17, 5), STEEL, Vector3.ZERO, 0.15, 6)
	for y in [14.0, 19.0, 24.0]:
		b.box(Vector3(4.5, 0.25, 0.25), Vector3(10, y, 5), STEEL)
	b.tube(3.4, 1.2, Vector3(-8, 12.4, 3), STEEL.lightened(0.2), Vector3(0.9, 0.4, 0), 0.6, 12)
	for x in [-20, 20]:
		for z in [-12, 0, 12]:
			b.prism(Vector3(6.5, 3.6, 9), Vector3(x, 1.9, z), CANVAS)


static func _barracks(b: Builder) -> void:
	b.box(Vector3(74, 8, 60), Vector3(0, -3.8, 0), CONCRETE.darkened(0.06))
	for x in [-22, 2]:
		b.tube(9.5, 26, Vector3(x, 0.2, -12), STEEL, Vector3(PI * 0.5, 0, 0), -1.0, 14)
		b.box(Vector3(14, 7, 0.4), Vector3(x, 3.6, -25.1), DARK)
	for z in [10, 20]:
		b.box(Vector3(34, 4.6, 7), Vector3(-14, 2.4, z), WALL)
		b.prism(Vector3(8.2, 2.6, 35), Vector3(-14, 6.0, z), ROOF, Vector3(0, PI * 0.5, 0))
	b.box(Vector3(5, 12, 5), Vector3(24, 6, 2), WALL)
	b.tube(4.6, 3.0, Vector3(24, 13.4, 2), DARK, Vector3.ZERO, 5.2, 8)
	b.tube(5.0, 0.6, Vector3(24, 15.2, 2), ROOF, Vector3.ZERO, 3.0, 8)
	for x in [16, 24, 32]:
		b.tube(3.0, 5.5, Vector3(x, 2.8, 21), WALL.lightened(0.15), Vector3.ZERO, -1.0, 12)


static func _factory(b: Builder) -> void:
	b.box(Vector3(70, 8, 56), Vector3(0, -3.8, 0), CONCRETE.darkened(0.15))
	b.box(Vector3(44, 9, 34), Vector3(-9, 4.6, -6), BRICK)
	for i in 5:
		# A saw-tooth roof with windows to one side.
		b.prism(Vector3(8.6, 4.0, 34), Vector3(-26.6 + i * 8.8, 11.1, -6), ROOF, Vector3.ZERO, 0.02)
	for x in [-24, -12, 0]:
		b.box(Vector3(7, 5.6, 0.4), Vector3(x, 3.0, -23.2), DARK)
	for z in [-16, -5]:
		b.tube(1.9, 27, Vector3(20, 13.5, z), BRICK.lightened(0.08), Vector3.ZERO, 1.3, 10)
	b.box(Vector3(15, 7, 18), Vector3(24, 3.6, 10), WALL)
	b.box(Vector3(15.6, 0.6, 18.6), Vector3(24, 7.3, 10), ROOF)
	for x in [-24, -14, -4]:
		b.tube(4.0, 7.0, Vector3(x, 3.5, 18), STEEL.lightened(0.12), Vector3.ZERO, -1.0, 12)
	b.box(Vector3(30, 0.8, 0.8), Vector3(-10, 8.0, 18), STEEL)


static func _platform(b: Builder) -> void:
	for x in [-17, 17]:
		for z in [-17, 17]:
			b.tube(2.6, 34, Vector3(x, 3, z), SAND.darkened(0.25), Vector3.ZERO, 2.2, 8)
	b.box(Vector3(46, 4, 46), Vector3(0, 21, 0), STEEL)
	b.box(Vector3(20, 8, 15), Vector3(-10, 27, 11), WALL)
	b.box(Vector3(14, 6, 12), Vector3(12, 26, -10), HULL)
	b.tube(1.6, 24, Vector3(2, 35, 2), STEEL.lightened(0.1), Vector3.ZERO, 0.4, 4)
	b.tube(8.5, 0.8, Vector3(-14, 31.6, 13), DECK, Vector3.ZERO, -1.0, 14)
	b.box(Vector3(1.0, 1.0, 26), Vector3(16, 33, -14), BRICK.lightened(0.2), Vector3(0.4, 0.5, 0))
	for corner in [Vector3(-20, 24, -20), Vector3(20, 24, 20)]:
		b.tube(2.0, 2.0, corner, PAINT, Vector3.ZERO, -1.0, 8)
		b.tube(0.15, 5.0, corner + Vector3(0, 2.6, -1.2), DARK, Vector3(-0.9, 0, 0), -1.0, 6)


static func _depot(b: Builder) -> void:
	b.box(Vector3(26, 8, 46), Vector3(0, -3.7, 0), CONCRETE)
	for z in [-11.0, 10.0]:
		b.box(Vector3(15, 6.5, 19), Vector3(-3.5, 3.4, z), WALL)
		b.prism(Vector3(16.4, 3.4, 20.2), Vector3(-3.5, 8.35, z), ROOF)
		for x in [-7.5, 0.5]:
			b.box(Vector3(5.5, 4.6, 0.3), Vector3(x, 2.6, z - 9.55), DARK)
	for z in [-13.0, -5.5]:
		b.tube(3.0, 6.4, Vector3(8.4, 3.5, z), WALL.lightened(0.3), Vector3.ZERO, -1.0, 14)
	b.box(Vector3(6.5, 4.2, 12), Vector3(8.2, 2.4, 9), WALL)


# --- Earthworks of dug-in units ---

static func _foxholes(b: Builder) -> void:
	for place in _places():
		b.tube(1.0, 0.5, Vector3(place.x, 0.0, place.y), DARK, Vector3.ZERO, -1.0, 8)
		b.prism(Vector3(1.7, 1.5, 2.6), Vector3(place.x, 0.15, place.y - 1.35), EARTH, Vector3(0, PI * 0.5, 0))
		b.prism(Vector3(1.4, 1.1, 2.0), Vector3(place.x - 1.25, 0.05, place.y - 0.2), EARTH.lightened(0.06))
	# A bank that joins them into one position.
	for i in 5:
		b.prism(Vector3(2.4, 2.0, 4.2), Vector3(-7.6 + i * 3.8, 0.1, -7.4 + absf(i - 2.0) * 0.9), EARTH.lightened(0.04 * (i % 2)), Vector3(0, PI * 0.5, 0))


static func _berm(b: Builder) -> void:
	_bank(b, 5.6, -2.1, 2.1, 1.7, 11)
	b.box(Vector3(6.0, 0.5, 9.0), Vector3(0, -0.18, 0.5), EARTH.darkened(0.35))
