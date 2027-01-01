extends Node3D
## Builds the ground of a stage, from its islands or its heightmap. Height sampling is
## shared by scattering and gameplay so drones/rings sit on real ground.

const STAGE := preload("res://scripts/world/stage.gd")
const OBSTACLES := preload("res://scripts/world/obstacle_map.gd")

const CHUNKS_PER_AXIS := 8
const TREE_CHUNKS := 8

const SEABED := -65.0
## The sea is opaque, so ground this far below the deepest wave trough is never drawn.
const HIDDEN := -8.0

var stage: STAGE
var _macro := FastNoiseLite.new()
var _ridge := FastNoiseLite.new()
var _detail := FastNoiseLite.new()
var _coast := FastNoiseLite.new()
var _obstacles: OBSTACLES # Null when the stage has no solid objects.
var _map := PackedFloat32Array() # Heights at the mesh corners, for heightmap stages only.
var _corners := PackedFloat32Array() # The same once the mesh is built, for every stage.
var _relief: Image
## No ground or solid object rises above this height, so higher aircraft can skip terrain checks.
var summit := 0.0


func _ready() -> void:
	if stage.heightmap:
		_load_heightmap()
	else:
		_seed_noises()
	_build()
	if stage.objects:
		_place_objects()


func _seed_noises() -> void:
	_macro.seed = stage.macro_seed
	_macro.frequency = 0.00022
	_macro.fractal_type = FastNoiseLite.FRACTAL_FBM
	_macro.fractal_octaves = 4
	_macro.fractal_lacunarity = 2.0
	_macro.fractal_gain = 0.48

	_ridge.seed = stage.ridge_seed
	_ridge.frequency = 0.00042
	_ridge.fractal_type = FastNoiseLite.FRACTAL_FBM
	_ridge.fractal_octaves = 3
	_ridge.fractal_lacunarity = 2.0
	_ridge.fractal_gain = 0.42

	_detail.seed = stage.detail_seed
	_detail.frequency = 0.0016
	_detail.fractal_type = FastNoiseLite.FRACTAL_FBM
	_detail.fractal_octaves = 2

	_coast.seed = stage.coast_seed
	_coast.frequency = 0.00035
	_coast.fractal_type = FastNoiseLite.FRACTAL_FBM
	_coast.fractal_octaves = 2


## Read the image at the mesh corners, so that everything else can work from those.
func _load_heightmap() -> void:
	var image := stage.heightmap
	var stride := stage.resolution + 1
	var limit := image.get_size() - Vector2i.ONE
	_map.resize(stride * stride)
	for zi in stride:
		for xi in stride:
			var at := Vector2(xi, zi) / stage.resolution * Vector2(limit)
			var corner := Vector2i(at)
			var next := (corner + Vector2i.ONE).min(limit)
			var f := at - Vector2(corner)
			var value := lerpf(
				lerpf(image.get_pixel(corner.x, corner.y).r, image.get_pixel(next.x, corner.y).r, f.x),
				lerpf(image.get_pixel(corner.x, next.y).r, image.get_pixel(next.x, next.y).r, f.x), f.y)
			_map[zi * stride + xi] = lerpf(stage.heightmap_low, stage.heightmap_high, value)


func _place_objects() -> void:
	var objects := stage.objects.instantiate()
	add_child(objects)
	_obstacles = OBSTACLES.new()
	_obstacles.add_all(objects)
	summit = maxf(summit, _obstacles.summit)


## The ground, or the top of a solid object standing on it.
func clearance_height(x: float, z: float) -> float:
	var height := sample_height(x, z)
	return maxf(height, _obstacles.top_at(x, z)) if _obstacles else height


## The same for a pilot, who also keeps some distance from the sides of objects.
func safe_height(x: float, z: float) -> float:
	var height := sample_height(x, z)
	return maxf(height, _obstacles.top_at(x, z, true)) if _obstacles else height


## The top of the highest solid object in the way, or -INF. Ignores the ground.
func obstacle_ahead(from: Vector3, motion: Vector3) -> float:
	return _obstacles.top_along(from, motion) if _obstacles else -INF


## The ground itself, without objects.
func sample_height(x: float, z: float) -> float:
	return _island_height(x, z) if _map.is_empty() else _map_height(x, z)


## The ground exactly as drawn. On islands sample_height() is faster, but up to 2 m off.
func surface_height(x: float, z: float) -> float:
	return _map_height(x, z)


## Follows the same two flat triangles per cell as the mesh.
func _map_height(x: float, z: float) -> float:
	var at := (Vector2(x, z) / stage.terrain_size + Vector2(0.5, 0.5)) * stage.resolution
	if at.x < 0.0 or at.y < 0.0 or at.x >= stage.resolution or at.y >= stage.resolution:
		return SEABED
	var cell := Vector2i(at)
	var f := at - Vector2(cell)
	var east := _corner_height(cell.x + 1, cell.y)
	var south := _corner_height(cell.x, cell.y + 1)
	if f.x + f.y <= 1.0:
		var near := _corner_height(cell.x, cell.y)
		return near + (east - near) * f.x + (south - near) * f.y
	var far := _corner_height(cell.x + 1, cell.y + 1)
	return far + (south - far) * (1.0 - f.x) + (east - far) * (1.0 - f.y)


func _corner_height(xi: int, zi: int) -> float:
	if not _corners.is_empty():
		return _corners[zi * (stage.resolution + 1) + xi]
	if not _map.is_empty():
		return _map[zi * (stage.resolution + 1) + xi]
	var step := stage.terrain_size / stage.resolution
	var half := stage.terrain_size * 0.5
	return _island_height(-half + xi * step, -half + zi * step)


func _island_height(x: float, z: float) -> float:
	var warp := _coast.get_noise_2d(x, z) * 0.20
	var macro := _macro.get_noise_2d(x, z) * 0.5 + 0.5
	# Soft rolling hills with broad, flatter island plateaus rather than tall cones.
	var ridge := smoothstep(0.0, 1.0, 1.0 - absf(_ridge.get_noise_2d(x, z)))
	var detail := _detail.get_noise_2d(x, z) * 0.5 + 0.5
	var height := 0.0
	for island in stage.islands:
		var radius := island.radius * (1.0 + warp)
		var distance := Vector2(x, z).distance_to(island.center) / radius
		if distance >= 1.0:
			continue
		# Broad coastal plain transitioning smoothly to gentle rounded summits.
		var mask := smoothstep(1.0, 0.08, distance)
		mask = pow(mask, 0.95)
		var relief := macro * 0.62 + ridge * 0.30 + detail * 0.08
		# Gently compress high peaks so summits flatten into natural highland ridges.
		var plateau := relief / (1.0 + relief * 0.38)
		height += plateau * 1.28 * island.peak * mask
	height += macro * 26.0 - 52.0
	# Smooth seabed drop-off below sea level.
	height = lerpf(height, SEABED, smoothstep(6.0, -28.0, height) * 0.45)
	return height


## Heights at the corners of the mesh, for the coast in ocean.gdshader.
func height_texture() -> ImageTexture:
	var side := stage.resolution + 1
	return ImageTexture.create_from_image(Image.create_from_data(side, side, false, Image.FORMAT_RF, _corners.to_byte_array()))


func _build() -> void:
	var resolution := stage.resolution
	var step := stage.terrain_size / resolution
	var half := stage.terrain_size * 0.5
	var stride := resolution + 1
	var heights := PackedFloat32Array()
	heights.resize(stride * stride)

	for zi in stride:
		for xi in stride:
			heights[zi * stride + xi] = _corner_height(xi, zi)
			summit = maxf(summit, heights[zi * stride + xi])
	summit += 25.0 # Allow for peaks between samples.
	_corners = heights

	var material := ShaderMaterial.new()
	material.shader = preload("res://shaders/terrain.gdshader")
	material.set_shader_parameter("ground_color", preload("res://assets/terrain/ground_color.webp"))
	material.set_shader_parameter("ground_surface", preload("res://assets/terrain/ground_surface.webp"))
	material.set_shader_parameter("relief", preload("res://assets/terrain/relief.png"))

	var chunk_res := resolution / CHUNKS_PER_AXIS
	var collision_faces := PackedVector3Array()
	collision_faces.resize(resolution * resolution * 6)
	var face_idx := 0

	# Split terrain into 8x8 chunks so Godot frustum-culls chunks outside camera view
	# in both the main pass and directional shadow passes.
	for cz in CHUNKS_PER_AXIS:
		for cx in CHUNKS_PER_AXIS:
			var x0 := cx * chunk_res
			var z0 := cz * chunk_res
			var c_stride := chunk_res + 1
			var c_verts := PackedVector3Array()
			var c_norms := PackedVector3Array()
			var c_indices := PackedInt32Array()
			c_verts.resize(c_stride * c_stride)
			c_norms.resize(c_stride * c_stride)

			for lz in c_stride:
				var gz := z0 + lz
				for lx in c_stride:
					var gx := x0 + lx
					var ci := lz * c_stride + lx
					var x := -half + gx * step
					var z := -half + gz * step
					var h := heights[gz * stride + gx]
					c_verts[ci] = Vector3(x, h, z)
					var h_l := heights[gz * stride + maxi(gx - 1, 0)]
					var h_r := heights[gz * stride + mini(gx + 1, resolution)]
					var h_b := heights[maxi(gz - 1, 0) * stride + gx]
					var h_f := heights[mini(gz + 1, resolution) * stride + gx]
					c_norms[ci] = Vector3(h_l - h_r, step * 2.0, h_b - h_f).normalized()

			for lz in chunk_res:
				for lx in chunk_res:
					var i := lz * c_stride + lx
					# Clockwise winding when viewed from +Y (Godot 4 front-face convention).
					var a := i
					var b := i + 1
					var c := i + c_stride
					var d := i + c_stride + 1
					# The seabed stays solid but is only drawn where it could show.
					if maxf(maxf(c_verts[a].y, c_verts[b].y), maxf(c_verts[c].y, c_verts[d].y)) > HIDDEN:
						c_indices.append_array([a, b, c, b, d, c])
					collision_faces[face_idx] = c_verts[a]
					collision_faces[face_idx + 1] = c_verts[b]
					collision_faces[face_idx + 2] = c_verts[c]
					collision_faces[face_idx + 3] = c_verts[b]
					collision_faces[face_idx + 4] = c_verts[d]
					collision_faces[face_idx + 5] = c_verts[c]
					face_idx += 6

			if c_indices.is_empty():
				continue
			var arrays: Array = []
			arrays.resize(Mesh.ARRAY_MAX)
			arrays[Mesh.ARRAY_VERTEX] = c_verts
			arrays[Mesh.ARRAY_NORMAL] = c_norms
			arrays[Mesh.ARRAY_INDEX] = c_indices

			var mesh := ArrayMesh.new()
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			var visual := MeshInstance3D.new()
			visual.mesh = mesh
			visual.material_override = material
			visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			visual.extra_cull_margin = 4.0
			add_child(visual)

	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	var collision := CollisionShape3D.new()
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(collision_faces)
	collision.shape = shape
	body.add_child(collision)
	add_child(body)

	_scatter_trees()


## A share of the forest from 0 to 1. Matches forest_cover() in terrain.gdshader.
func forest_cover(x: float, z: float, height: float, steep: float) -> float:
	var cover := smoothstep(9.0, 18.0, height) * (1.0 - smoothstep(0.30, 0.46, steep))
	if cover <= 0.0:
		return 0.0
	return cover * smoothstep(0.46, 0.56, _relief_at(x / 5300.0, z / 5300.0) * 0.6 + _relief_at(z / 1730.0 + 0.3, x / 1730.0 + 0.3) * 0.4)


func _relief_at(u: float, v: float) -> float:
	var size := _relief.get_size()
	var at := Vector2(u, v) * Vector2(size) - Vector2(0.5, 0.5)
	var cell := Vector2i(at.floor())
	var f := at - Vector2(cell)
	var x0 := posmod(cell.x, size.x)
	var y0 := posmod(cell.y, size.y)
	var x1 := (x0 + 1) % size.x
	var y1 := (y0 + 1) % size.y
	return lerpf(lerpf(_relief.get_pixel(x0, y0).b, _relief.get_pixel(x1, y0).b, f.x),
		lerpf(_relief.get_pixel(x0, y1).b, _relief.get_pixel(x1, y1).b, f.x), f.y)


func _scatter_trees() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = stage.tree_seed
	var buckets: Array[Array] = []
	buckets.resize(TREE_CHUNKS * TREE_CHUNKS)
	for b in buckets.size():
		buckets[b] = []

	# Drawing from the cells above the beach wastes no attempts on the sea.
	var resolution := stage.resolution
	var step := stage.terrain_size / resolution
	var half := stage.terrain_size * 0.5
	var land := PackedInt32Array()
	for zi in resolution:
		for xi in resolution:
			var middle := Vector2(xi + 0.5, zi + 0.5) * step - Vector2(half, half)
			if _corners[zi * (resolution + 1) + xi] > 7.0 and maxf(absf(middle.x), absf(middle.y)) < stage.tree_area:
				land.append(zi * resolution + xi)
	if land.is_empty():
		return
	_relief = preload("res://assets/terrain/relief.png").get_image()
	var bucket_size := stage.terrain_size / TREE_CHUNKS
	var placed := 0
	for attempt in stage.tree_count * 8:
		if placed >= stage.tree_count:
			break
		var cell := land[rng.randi_range(0, land.size() - 1)]
		var x := (cell % resolution + rng.randf()) * step - half
		var z := (cell / resolution + rng.randf()) * step - half
		var y := surface_height(x, z)
		if y < 7.0 or y > 720.0:
			continue
		var steep := Vector2(surface_height(x + 12.0, z) - y, surface_height(x, z + 12.0) - y).length() / 12.0
		# A few stand alone in the meadows.
		if steep > 0.5 or rng.randf() > maxf(forest_cover(x, z, y, steep), 0.05):
			continue
		var size := rng.randf_range(0.8, 1.7)
		var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(size, size * rng.randf_range(0.85, 1.25), size))
		var bx := clampi(int((x + half) / bucket_size), 0, TREE_CHUNKS - 1)
		var bz := clampi(int((z + half) / bucket_size), 0, TREE_CHUNKS - 1)
		buckets[bz * TREE_CHUNKS + bx].append(Transform3D(basis, Vector3(x, y - 0.4, z)))
		placed += 1

	var tree := _tree_mesh()
	var material := ShaderMaterial.new()
	material.shader = preload("res://shaders/tree.gdshader")
	for placements in buckets:
		if placements.is_empty():
			continue
		var trees := MultiMesh.new()
		trees.transform_format = MultiMesh.TRANSFORM_3D
		trees.mesh = tree
		trees.instance_count = placements.size()
		for i in placements.size():
			trees.set_instance_transform(i, placements[i])
		var visual := MultiMeshInstance3D.new()
		visual.multimesh = trees
		visual.material_override = material
		visual.visibility_range_end = 2800.0
		visual.visibility_range_end_margin = 350.0
		visual.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(visual)


## A trunk under three skirts of branches, in one mesh. Alpha is how open a spot is to the sky.
static func _tree_mesh() -> ArrayMesh:
	const SIDES := 7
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
		for side in SIDES:
			var from := TAU * side / SIDES
			var to := TAU * (side + 1) / SIDES
			var corners := [[from, 0], [to, 0], [from, 1], [to, 0], [to, 1], [from, 1]]
			for corner: Array in corners.slice(0, 3) if part[2] == 0.0 else corners:
				var out := Vector3(cos(corner[0]), 0.0, sin(corner[0]))
				vertices.append(out * part[corner[1] * 2] + Vector3.UP * part[corner[1] * 2 + 1])
				normals.append((out + Vector3.UP * (rise + 0.25)).normalized())
				colors.append(part[4 + corner[1]])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
