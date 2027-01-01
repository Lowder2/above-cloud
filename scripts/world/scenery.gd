extends Node3D
## Trees and houses around the view. Flat squares of them are laid out once and moved along with
## the view, and planted.gdshaderinc sets each one down on the ground or hides it. Any amount of
## land costs the same this way.

const TERRAIN := preload("res://scripts/world/terrain.gd")
const SQUARE := 1024.0 # A twelfth of the 12 km after which the fields repeat.
const FIELD_SQUARES := 12
const MOVE := 128.0 # Metres the view travels before the squares are chosen again.
const TREE_DETAIL := 1200.0 # Simpler trees take over from here.
const TREE_RANGE := 4200.0
## Share of both distances at the Low to Ultra setting for trees.
const TREE_SHARE: Array[float] = [0.5, 0.75, 1.0, 1.35]
const HOUSE_RANGE := 8000.0
## Kinds of field_spots, as in stages/source/bake.py.
enum Spot {TREE, HOUSE, BARN}
enum Ground {WILD, WILD_BETWEEN_FIELDS, FIELDS}

var terrain: TERRAIN

var _layers: Array[Layer] = []
var _eye := Vector2.INF


## The same kind of thing everywhere, up to one distance.
class Layer:
	var squares: Array[MultiMesh] = [] # In rows, repeated across the land.
	var material: ShaderMaterial
	var between: Vector2 # Distances at the High setting.
	var reach: float
	var scales: bool # With the setting for trees.
	var turned: bool # Turn each square another way, so that the repetition does not show.
	var drawn := {} # Place of a square to its node.
	var spare: Array[MultiMeshInstance3D] = []


func _ready() -> void:
	var stage := terrain.stage
	var rng := RandomNumberGenerator.new()
	rng.seed = stage.tree_seed
	if stage.trees > 0:
		var spots: Array[Transform3D] = []
		for i in roundi(stage.trees * SQUARE * SQUARE * 0.000001):
			spots.append(_grown(rng, Vector2(rng.randf(), rng.randf()) * SQUARE))
		_add_trees([spots], Ground.WILD_BETWEEN_FIELDS if stage.fields else Ground.WILD)
	if stage.field_spots:
		_add_fields(rng)
	add_to_group("graphics")
	on_graphics_changed()


func on_graphics_changed() -> void:
	for layer in _layers:
		var between := layer.between * (TREE_SHARE[Settings.graphics.trees] if layer.scales else 1.0)
		layer.reach = between.y
		layer.material.set_shader_parameter("visible_range", between)
	_eye = Vector2.INF # Choose the squares again, also while the game is paused.
	_process(0.0)


func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera:
		follow(camera.global_position)


static func _grown(rng: RandomNumberGenerator, at: Vector2) -> Transform3D:
	var size := rng.randf_range(0.8, 1.7)
	var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(size, size * rng.randf_range(0.85, 1.25), size))
	return Transform3D(basis, Vector3(at.x, 0.0, at.y))


## The trees and buildings of the fields, whose places are baked with them.
func _add_fields(rng: RandomNumberGenerator) -> void:
	var rows := TERRAIN.metres(terrain.stage.field_spots)
	var kinds := [[], [], []]
	for kind: Array in kinds:
		for i in FIELD_SQUARES * FIELD_SQUARES:
			kind.append([] as Array[Transform3D])
	for i in range(0, rows.size(), 4):
		var at := Vector2(rows[i], rows[i + 1])
		var square := Vector2i(at / SQUARE)
		at -= square * SQUARE
		var spot := _grown(rng, at)
		if rows[i + 3] != Spot.TREE:
			var size := Vector3(rng.randf_range(0.85, 1.25), rng.randf_range(0.9, 1.15), rng.randf_range(0.9, 1.5))
			spot.basis = Basis(Vector3.UP, -rows[i + 2] + rng.randf_range(-0.06, 0.06)) * Basis.from_scale(size)
		kinds[rows[i + 3]][square.y * FIELD_SQUARES + square.x].append(spot)
	_add_trees(kinds[Spot.TREE], Ground.FIELDS)
	var shader := preload("res://shaders/house.gdshader")
	_add_layer(kinds[Spot.HOUSE], _house_mesh(Vector3(9.0, 5.2, 11.0), 3.6), shader, Ground.FIELDS, Vector2(0.0, HOUSE_RANGE))
	_add_layer(kinds[Spot.BARN], _house_mesh(Vector3(16.0, 6.5, 34.0), 4.5), shader, Ground.FIELDS, Vector2(0.0, HOUSE_RANGE))


func _add_trees(squares: Array, ground: Ground) -> void:
	var broad := terrain.stage.broadleaf
	var shader := preload("res://shaders/tree.gdshader")
	_add_layer(squares, _broadleaf_mesh(7) if broad else _tree_mesh(7), shader, ground, Vector2(0.0, TREE_DETAIL), true)
	_add_layer(squares, _broadleaf_mesh(4) if broad else _tree_mesh(4), shader, ground, Vector2(TREE_DETAIL, TREE_RANGE), true)


func _add_layer(squares: Array, mesh: Mesh, shader: Shader, ground: Ground, between: Vector2, scales := false) -> void:
	var layer := Layer.new()
	layer.between = between
	layer.scales = scales
	layer.turned = ground != Ground.FIELDS
	layer.material = ShaderMaterial.new()
	layer.material.shader = shader
	layer.material.set_shader_parameter("ground_kind", ground)
	layer.material.set_shader_parameter("snow_line", terrain.stage.snow_line)
	terrain.share_heights(layer.material)
	terrain.share_forest(layer.material)
	for spots: Array in squares:
		var copies := MultiMesh.new()
		copies.transform_format = MultiMesh.TRANSFORM_3D
		copies.mesh = mesh
		copies.instance_count = spots.size()
		for i in spots.size():
			# Around the middle of the square, so that it can turn.
			copies.set_instance_transform(i, spots[i].translated(Vector3(SQUARE, 0.0, SQUARE) * -0.5))
		layer.squares.append(copies)
	_layers.append(layer)


## Choose the squares for a view from here.
func follow(eye: Vector3) -> void:
	var at := Vector2(eye.x, eye.z)
	if at.distance_squared_to(_eye) < MOVE * MOVE:
		return
	_eye = at
	for layer in _layers:
		var reach := layer.reach + MOVE
		for place: Vector2i in layer.drawn.keys():
			if _distance(place) > reach:
				layer.drawn[place].hide()
				layer.spare.append(layer.drawn[place])
				layer.drawn.erase(place)
		var from := Vector2i(((at - Vector2(reach, reach)) / SQUARE).floor())
		var to := Vector2i(((at + Vector2(reach, reach)) / SQUARE).floor())
		for z in range(from.y, to.y + 1):
			for x in range(from.x, to.x + 1):
				var place := Vector2i(x, z)
				if not layer.drawn.has(place) and _distance(place) <= reach:
					_place(layer, place)


func _distance(place: Vector2i) -> float:
	var from := Vector2(place) * SQUARE
	return _eye.distance_to(_eye.clamp(from, from + Vector2(SQUARE, SQUARE)))


func _place(layer: Layer, place: Vector2i) -> void:
	var side := roundi(sqrt(layer.squares.size()))
	var copies := layer.squares[posmod(place.y, side) * side + posmod(place.x, side)]
	var from := Vector2(place) * SQUARE
	var bounds := terrain.bounds_within(from, from + Vector2(SQUARE, SQUARE))
	if copies.instance_count == 0 or bounds.y < 7.0:
		return
	var visual: MultiMeshInstance3D
	if layer.spare.is_empty():
		visual = MultiMeshInstance3D.new()
		visual.material_override = layer.material
		visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(visual)
	else:
		visual = layer.spare.pop_back()
		visual.show()
	visual.multimesh = copies
	var turn := posmod(hash(place), 4) * PI * 0.5 if layer.turned else 0.0
	visual.transform = Transform3D(Basis(Vector3.UP, turn), Vector3(from.x + SQUARE * 0.5, 0.0, from.y + SQUARE * 0.5))
	var half := SQUARE * 0.5 + 25.0
	visual.custom_aabb = AABB(Vector3(-half, bounds.x - 5.0, -half), Vector3(half * 2.0, bounds.y - bounds.x + 30.0, half * 2.0))
	layer.drawn[place] = visual


## Walls under a gabled roof, which has an alpha of 0. The ridge runs along Z.
static func _house_mesh(size: Vector3, roof: float) -> ArrayMesh:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var x := size.x * 0.5
	var z := size.z * 0.5
	const SUNK := -2.0 # Below ground, for slopes.
	var add := func(points: Array, color: Color) -> void:
		var normal: Vector3 = (points[1] - points[0]).cross(points[2] - points[0]).normalized()
		for i in range(2, points.size()):
			for point: Vector3 in [points[0], points[i], points[i - 1]]:
				vertices.append(point)
				normals.append(normal)
				colors.append(color)
	for side: float in [1.0, -1.0]:
		add.call([Vector3(x * side, SUNK, -z * side), Vector3(x * side, size.y, -z * side), Vector3(x * side, size.y, z * side), Vector3(x * side, SUNK, z * side)], Color.WHITE)
		add.call([Vector3(x * side, SUNK, z * side), Vector3(x * side, size.y, z * side), Vector3(0.0, size.y + roof, z * side), Vector3(-x * side, size.y, z * side), Vector3(-x * side, SUNK, z * side)], Color.WHITE)
		add.call([Vector3(x * 1.12 * side, size.y - roof * 0.12, -z * 1.06 * side), Vector3(0.0, size.y + roof, -z * 1.06 * side), Vector3(0.0, size.y + roof, z * 1.06 * side), Vector3(x * 1.12 * side, size.y - roof * 0.12, z * 1.06 * side)], Color(1, 1, 1, 0))
	return _mesh(vertices, normals, colors)


## A short trunk under a lumpy crown.
static func _broadleaf_mesh(sides: int) -> ArrayMesh:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	# Radius and height of each ring from the ground up, then how open it is to the sky.
	var rings := [[0.35, 0.0, 0.4], [0.28, 2.0, 0.3], [2.5, 2.3, 0.35], [3.5, 4.3, 0.75], [3.0, 6.5, 1.0], [1.5, 8.2, 1.0], [0.0, 8.7, 1.0]]
	for ring in rings.size() - 1:
		for side in sides:
			for corner: Array in [[0, 0], [0, 1], [1, 0], [0, 1], [1, 1], [1, 0]]:
				var place: int = ring + corner[0]
				var around: int = (side + corner[1]) % sides
				var angle := TAU * around / sides + place * 0.3
				var radius: float = rings[place][0] * (1.0 + (0.16 * sin(around * 2.4 + place * 1.9) if place > 1 else 0.0))
				var at := Vector3(cos(angle) * radius, rings[place][1], sin(angle) * radius)
				vertices.append(at)
				normals.append(Vector3(at.x, 0.3, at.z).normalized() if place < 2 else ((at - Vector3(0.0, 4.6, 0.0)) * Vector3(1.0, 1.2, 1.0) + Vector3.UP * 0.8).normalized())
				var open: float = rings[place][2]
				var leaves := Color(0.040, 0.066, 0.020) * lerpf(0.45, 1.15, open)
				colors.append(Color(0.06, 0.045, 0.03, open) if place < 2 else Color(leaves.r, leaves.g, leaves.b, open))
	return _mesh(vertices, normals, colors)


## A trunk under three skirts of branches, in one mesh. Alpha is how open a spot is to the sky.
static func _tree_mesh(sides: int) -> ArrayMesh:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	# Bottom radius and height, top radius and height, then the colors there.
	var parts := [
		[0.34, 0.0, 0.24, 1.8, Color(0.075, 0.052, 0.034, 0.5), Color(0.055, 0.040, 0.028, 0.3)],
		[2.05, 1.3, 0.55, 4.5, Color(0.026, 0.043, 0.019, 0.95), Color(0.008, 0.015, 0.007, 0.35)],
		[1.60, 3.5, 0.35, 6.6, Color(0.029, 0.048, 0.021, 1.0), Color(0.010, 0.018, 0.008, 0.45)],
		[1.05, 5.7, 0.0, 9.0, Color(0.033, 0.054, 0.023, 1.0), Color(0.040, 0.064, 0.027, 1.0)],
	]
	for part: Array in parts:
		var rise: float = (part[0] - part[2]) / (part[3] - part[1])
		for side in sides:
			var from := TAU * side / sides
			var to := TAU * (side + 1) / sides
			var corners := [[from, 0], [to, 0], [from, 1], [to, 0], [to, 1], [from, 1]]
			for corner: Array in corners.slice(0, 3) if part[2] == 0.0 else corners:
				var out := Vector3(cos(corner[0]), 0.0, sin(corner[0]))
				vertices.append(out * part[corner[1] * 2] + Vector3.UP * part[corner[1] * 2 + 1])
				normals.append((out + Vector3.UP * (rise + 0.25)).normalized())
				colors.append(part[4 + corner[1]])
	return _mesh(vertices, normals, colors)


static func _mesh(vertices: PackedVector3Array, normals: PackedVector3Array, colors: PackedColorArray) -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
