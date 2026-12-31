extends Node3D
## Builds the ground of a stage, from its islands or its heightmap. Height sampling is
## shared by scattering and gameplay so drones/rings sit on real ground.

const STAGE := preload("res://scripts/world/stage.gd")
const OBSTACLES := preload("res://scripts/world/obstacle_map.gd")

const CHUNKS_PER_AXIS := 8
const TREE_CHUNKS := 4

const SEABED := -65.0

var stage: STAGE
var _macro := FastNoiseLite.new()
var _ridge := FastNoiseLite.new()
var _detail := FastNoiseLite.new()
var _coast := FastNoiseLite.new()
var _obstacles: OBSTACLES # Null when the stage has no solid objects.
var _map := PackedFloat32Array() # Heights at the mesh corners, for heightmap stages only.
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

	var material := ShaderMaterial.new()
	material.shader = preload("res://shaders/terrain.gdshader")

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
			var c_uvs := PackedVector2Array()
			var c_indices := PackedInt32Array()
			c_verts.resize(c_stride * c_stride)
			c_norms.resize(c_stride * c_stride)
			c_uvs.resize(c_stride * c_stride)
			c_indices.resize(chunk_res * chunk_res * 6)

			for lz in c_stride:
				var gz := z0 + lz
				for lx in c_stride:
					var gx := x0 + lx
					var ci := lz * c_stride + lx
					var x := -half + gx * step
					var z := -half + gz * step
					var h := heights[gz * stride + gx]
					c_verts[ci] = Vector3(x, h, z)
					c_uvs[ci] = Vector2(float(gx) / resolution, float(gz) / resolution)
					var h_l := heights[gz * stride + maxi(gx - 1, 0)]
					var h_r := heights[gz * stride + mini(gx + 1, resolution)]
					var h_b := heights[maxi(gz - 1, 0) * stride + gx]
					var h_f := heights[mini(gz + 1, resolution) * stride + gx]
					c_norms[ci] = Vector3(h_l - h_r, step * 2.0, h_b - h_f).normalized()

			var ii := 0
			for lz in chunk_res:
				for lx in chunk_res:
					var i := lz * c_stride + lx
					# Clockwise winding when viewed from +Y (Godot 4 front-face convention).
					var a := i
					var b := i + 1
					var c := i + c_stride
					var d := i + c_stride + 1
					c_indices[ii] = a
					c_indices[ii + 1] = b
					c_indices[ii + 2] = c
					c_indices[ii + 3] = b
					c_indices[ii + 4] = d
					c_indices[ii + 5] = c
					collision_faces[face_idx] = c_verts[a]
					collision_faces[face_idx + 1] = c_verts[b]
					collision_faces[face_idx + 2] = c_verts[c]
					collision_faces[face_idx + 3] = c_verts[b]
					collision_faces[face_idx + 4] = c_verts[d]
					collision_faces[face_idx + 5] = c_verts[c]
					ii += 6
					face_idx += 6

			var arrays: Array = []
			arrays.resize(Mesh.ARRAY_MAX)
			arrays[Mesh.ARRAY_VERTEX] = c_verts
			arrays[Mesh.ARRAY_NORMAL] = c_norms
			arrays[Mesh.ARRAY_TEX_UV] = c_uvs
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


func _scatter_trees() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = stage.tree_seed
	var buckets: Array[Array] = []
	buckets.resize(TREE_CHUNKS * TREE_CHUNKS)
	for b in buckets.size():
		buckets[b] = []

	var half := stage.terrain_size * 0.5
	var bucket_size := stage.terrain_size / TREE_CHUNKS
	var placed := 0
	var attempts := 0
	while placed < stage.tree_count and attempts < 40000:
		attempts += 1
		var x := rng.randf_range(-stage.tree_area, stage.tree_area)
		var z := rng.randf_range(-stage.tree_area, stage.tree_area)
		var y := sample_height(x, z)
		if y < 7.0 or y > 720.0:
			continue
		var slope := absf(sample_height(x + 12.0, z) - y) + absf(sample_height(x, z + 12.0) - y)
		if slope > 8.5:
			continue
		var scale := rng.randf_range(1.1, 2.6)
		var basis := Basis.IDENTITY.rotated(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * scale)
		var bx := clampi(int((x + half) / bucket_size), 0, TREE_CHUNKS - 1)
		var bz := clampi(int((z + half) / bucket_size), 0, TREE_CHUNKS - 1)
		buckets[bz * TREE_CHUNKS + bx].append(Transform3D(basis, Vector3(x, y - 0.4, z)))
		placed += 1

	var trunk_mesh := CylinderMesh.new()
	trunk_mesh.top_radius = 0.22
	trunk_mesh.bottom_radius = 0.4
	trunk_mesh.height = 3.2
	var trunk_material := StandardMaterial3D.new()
	trunk_material.albedo_color = Color(0.20, 0.15, 0.10)
	trunk_material.roughness = 0.95

	var cone_mesh := CylinderMesh.new()
	cone_mesh.top_radius = 0.02
	cone_mesh.bottom_radius = 2.0
	cone_mesh.height = 7.5
	cone_mesh.radial_segments = 7
	var leaf_material := StandardMaterial3D.new()
	leaf_material.albedo_color = Color(0.12, 0.26, 0.14)
	leaf_material.roughness = 0.9

	# Build one MultiMesh pair per non-empty bucket with distance culling.
	for b in buckets.size():
		var placements: Array = buckets[b]
		if placements.is_empty():
			continue

		var trunk_multimesh := MultiMesh.new()
		trunk_multimesh.transform_format = MultiMesh.TRANSFORM_3D
		trunk_multimesh.mesh = trunk_mesh
		trunk_multimesh.instance_count = placements.size()
		for i in placements.size():
			trunk_multimesh.set_instance_transform(i, placements[i])
		var trunk_visual := MultiMeshInstance3D.new()
		trunk_visual.multimesh = trunk_multimesh
		trunk_visual.material_override = trunk_material
		trunk_visual.visibility_range_end = 2800.0
		trunk_visual.visibility_range_end_margin = 350.0
		trunk_visual.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		trunk_visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(trunk_visual)

		var leaf_multimesh := MultiMesh.new()
		leaf_multimesh.transform_format = MultiMesh.TRANSFORM_3D
		leaf_multimesh.mesh = cone_mesh
		leaf_multimesh.instance_count = placements.size()
		for i in placements.size():
			var t: Transform3D = placements[i]
			t.origin += Vector3(0, 4.4, 0)
			leaf_multimesh.set_instance_transform(i, t)
		var leaf_visual := MultiMeshInstance3D.new()
		leaf_visual.multimesh = leaf_multimesh
		leaf_visual.material_override = leaf_material
		leaf_visual.visibility_range_end = 2800.0
		leaf_visual.visibility_range_end_margin = 350.0
		leaf_visual.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		leaf_visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(leaf_visual)
