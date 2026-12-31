extends Node3D
## Procedural archipelago. Height sampling is shared by scattering and
## gameplay so drones/rings sit on real ground.

const SIZE := 13600.0
const RESOLUTION := 256
const CHUNKS_PER_AXIS := 8
const TREE_CHUNKS := 4

const ISLANDS := [
	{"center": Vector2(0, 1500), "radius": 2850.0, "peak": 390.0},
	{"center": Vector2(-4300, -2350), "radius": 2050.0, "peak": 270.0},
	{"center": Vector2(3950, -3550), "radius": 2550.0, "peak": 340.0},
	{"center": Vector2(1550, -6100), "radius": 980.0, "peak": 135.0},
	{"center": Vector2(-1200, 5300), "radius": 1200.0, "peak": 165.0},
]

var _macro := FastNoiseLite.new()
var _ridge := FastNoiseLite.new()
var _detail := FastNoiseLite.new()
var _coast := FastNoiseLite.new()
## No ground rises above this height, so higher aircraft can skip terrain checks.
var summit := 0.0


func _ready() -> void:
	_seed_noises()
	_build()


func _seed_noises() -> void:
	_macro.seed = 1337
	_macro.frequency = 0.00022
	_macro.fractal_type = FastNoiseLite.FRACTAL_FBM
	_macro.fractal_octaves = 4
	_macro.fractal_lacunarity = 2.0
	_macro.fractal_gain = 0.48

	_ridge.seed = 906
	_ridge.frequency = 0.00042
	_ridge.fractal_type = FastNoiseLite.FRACTAL_FBM
	_ridge.fractal_octaves = 3
	_ridge.fractal_lacunarity = 2.0
	_ridge.fractal_gain = 0.42

	_detail.seed = 77
	_detail.frequency = 0.0016
	_detail.fractal_type = FastNoiseLite.FRACTAL_FBM
	_detail.fractal_octaves = 2

	_coast.seed = 404
	_coast.frequency = 0.00035
	_coast.fractal_type = FastNoiseLite.FRACTAL_FBM
	_coast.fractal_octaves = 2


func sample_height(x: float, z: float) -> float:
	var warp := _coast.get_noise_2d(x, z) * 0.20
	var macro := _macro.get_noise_2d(x, z) * 0.5 + 0.5
	# Soft rolling hills with broad, flatter island plateaus rather than tall cones.
	var ridge := smoothstep(0.0, 1.0, 1.0 - absf(_ridge.get_noise_2d(x, z)))
	var detail := _detail.get_noise_2d(x, z) * 0.5 + 0.5
	var height := 0.0
	for island: Dictionary in ISLANDS:
		var center: Vector2 = island.center
		var radius: float = island.radius * (1.0 + warp)
		var distance := Vector2(x, z).distance_to(center) / radius
		if distance >= 1.0:
			continue
		# Broad coastal plain transitioning smoothly to gentle rounded summits.
		var mask := smoothstep(1.0, 0.08, distance)
		mask = pow(mask, 0.95)
		var relief := macro * 0.62 + ridge * 0.30 + detail * 0.08
		# Gently compress high peaks so summits flatten into natural highland ridges.
		var plateau := relief / (1.0 + relief * 0.38)
		var peak: float = island.peak
		height += plateau * 1.28 * peak * mask
	height += macro * 26.0 - 52.0
	# Smooth seabed drop-off below sea level.
	height = lerpf(height, -65.0, smoothstep(6.0, -28.0, height) * 0.45)
	return height


func _build() -> void:
	var step := SIZE / RESOLUTION
	var half := SIZE * 0.5
	var stride := RESOLUTION + 1
	var heights := PackedFloat32Array()
	heights.resize(stride * stride)

	for zi in stride:
		for xi in stride:
			heights[zi * stride + xi] = sample_height(-half + xi * step, -half + zi * step)
			summit = maxf(summit, heights[zi * stride + xi])
	summit += 25.0 # Allow for peaks between samples.

	var material := ShaderMaterial.new()
	material.shader = preload("res://shaders/terrain.gdshader")

	var chunk_res := RESOLUTION / CHUNKS_PER_AXIS
	var collision_faces := PackedVector3Array()
	collision_faces.resize(RESOLUTION * RESOLUTION * 6)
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
					c_uvs[ci] = Vector2(float(gx) / RESOLUTION, float(gz) / RESOLUTION)
					var h_l := heights[gz * stride + maxi(gx - 1, 0)]
					var h_r := heights[gz * stride + mini(gx + 1, RESOLUTION)]
					var h_b := heights[maxi(gz - 1, 0) * stride + gx]
					var h_f := heights[mini(gz + 1, RESOLUTION) * stride + gx]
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
	rng.seed = 20261221
	var buckets: Array[Array] = []
	buckets.resize(TREE_CHUNKS * TREE_CHUNKS)
	for b in buckets.size():
		buckets[b] = []

	var half := SIZE * 0.5
	var bucket_size := SIZE / TREE_CHUNKS
	var placed := 0
	var attempts := 0
	while placed < 2600 and attempts < 40000:
		attempts += 1
		var x := rng.randf_range(-6400.0, 6400.0)
		var z := rng.randf_range(-6400.0, 6400.0)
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
