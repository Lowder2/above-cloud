extends Node3D
## Draws the ground as far as the eye can see. One flat patch of cells is drawn many times:
## at full detail around the view and in cells twice as large at every doubling of the
## distance. terrain.gdshaderinc lifts the vertices, so nothing is built or uploaded in flight.

const CELLS := 32 # Along each side of a patch. terrain.gd keeps the bounds of these too.
const REACH := 72000.0 # Only the sea goes on beyond this, and haze hides the difference.
## A patch is replaced by four smaller ones within this many of its own sides. The shader
## relies on it, and below 2.4 the sizes would no longer meet without gaps.
const SPLIT := 2.5
const MOVE := 96.0 # Metres the view travels before the patches are chosen again.
const SHADED_LEVELS := 1 # Larger patches lie beyond the range of shadows.
## The sea is opaque, so ground this far below the deepest wave trough is never drawn.
const HIDDEN := -8.0

var material: ShaderMaterial

var _size: float # Side of the smallest patch.
var _half: float # Of the land.
var _levels: Array[PackedVector2Array] = [] # Lowest and highest point of every patch, finest first.
var _sides := PackedInt32Array() # Patches along the land at each level.
var _mirrored := false
var _mesh := _patch()
var _drawn := {} # Level and place of a patch to its node.
var _spare: Array[MeshInstance3D] = []
var _eye := Vector2.INF


## bounds holds the lowest and highest point of every smallest patch, row by row.
func setup(side: float, bounds: PackedVector2Array, mirrored: bool, ground: ShaderMaterial) -> void:
	material = ground
	_half = side * 0.5
	_mirrored = mirrored
	_size = side / roundi(sqrt(bounds.size()))
	set_bounds(bounds)


## Again after the heights have changed.
func set_bounds(bounds: PackedVector2Array) -> void:
	_levels.clear()
	_sides.clear()
	_eye = Vector2.INF
	for patch: MeshInstance3D in _drawn.values():
		patch.hide()
		_spare.append(patch)
	_drawn.clear()
	var count := roundi(sqrt(bounds.size()))
	_levels.append(bounds)
	_sides.append(count)
	while count > 1:
		var finer := _levels[-1]
		var coarse := PackedVector2Array()
		for z in count / 2:
			for x in count / 2:
				var i := (z * count + x) * 2
				var a := finer[i]
				var b := finer[i + 1]
				var c := finer[i + count]
				var d := finer[i + count + 1]
				coarse.append(Vector2(minf(minf(a.x, b.x), minf(c.x, d.x)), maxf(maxf(a.y, b.y), maxf(c.y, d.y))))
		count /= 2
		_levels.append(coarse)
		_sides.append(count)


func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera:
		follow(camera.global_position)


## Choose the patches for a view from here.
func follow(eye: Vector3) -> void:
	var at := Vector2(eye.x, eye.z)
	if at.distance_squared_to(_eye) < MOVE * MOVE:
		return
	_eye = at
	material.set_shader_parameter("view_center", at)
	var wanted := {}
	var top := _levels.size() - 1
	var around := ceili((REACH + maxf(absf(at.x), absf(at.y))) / (_half * 2.0) - 0.5) if _mirrored else 0
	for z in range(-around, around + 1):
		for x in range(-around, around + 1):
			_choose(top, x, z, wanted)
	for key: Vector3i in _drawn.keys():
		if not wanted.has(key):
			_drawn[key].hide()
			_spare.append(_drawn[key])
			_drawn.erase(key)
	for key: Vector3i in wanted:
		if not _drawn.has(key):
			_drawn[key] = _place(key, wanted[key])


func _choose(level: int, x: int, z: int, wanted: Dictionary) -> void:
	var size := _size * (1 << level)
	var from := Vector2(x, z) * size - Vector2(_half, _half)
	var distance := _eye.distance_to(_eye.clamp(from, from + Vector2(size, size)))
	if distance > REACH:
		return
	var side := _sides[level]
	var bounds := _levels[level][_mirror(z, side) * side + _mirror(x, side)]
	if bounds.y < HIDDEN:
		return
	if level > 0 and distance < size * SPLIT:
		for quarter in 4:
			_choose(level - 1, x * 2 + quarter % 2, z * 2 + quarter / 2, wanted)
	else:
		wanted[Vector3i(level, x, z)] = bounds


static func _mirror(i: int, side: int) -> int:
	i = posmod(i, side * 2)
	return i if i < side else side * 2 - 1 - i


func _place(key: Vector3i, bounds: Vector2) -> MeshInstance3D:
	var patch: MeshInstance3D
	if _spare.is_empty():
		patch = MeshInstance3D.new()
		patch.mesh = _mesh
		patch.material_override = material
		add_child(patch)
	else:
		patch = _spare.pop_back()
		patch.show()
	var size := _size * (1 << key.x)
	var cell := size / CELLS
	patch.transform = Transform3D(Basis.from_scale(Vector3(cell, 1.0, cell)), Vector3(key.y * size - _half, 0.0, key.z * size - _half))
	patch.custom_aabb = AABB(Vector3(0.0, bounds.x - 2.0, 0.0), Vector3(CELLS, bounds.y - bounds.x + 4.0, CELLS))
	patch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if key.x < SHADED_LEVELS else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return patch


## Cells are 1 wide here. Both triangles of each split it the same way as the solid ground.
static func _patch() -> ArrayMesh:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	for z in CELLS + 1:
		for x in CELLS + 1:
			vertices.append(Vector3(x, 0.0, z))
			normals.append(Vector3.UP)
	for z in CELLS:
		for x in CELLS:
			var a := z * (CELLS + 1) + x
			var c := a + CELLS + 1
			indices.append_array([a, a + 1, c, a + 1, c + 1, c])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
