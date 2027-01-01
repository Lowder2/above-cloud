extends Node3D
## The ground of a stage, from its islands or its heightmap. Everything works from one grid of
## heights: ground_mesh.gd draws it, scenery.gd plants it, physics collides with it, and the
## functions here read it for pilots, weapons and placing things.

const STAGE := preload("res://scripts/world/stage.gd")
const OBSTACLES := preload("res://scripts/world/obstacle_map.gd")
const GROUND_MESH := preload("res://scripts/world/ground_mesh.gd")
const SCENERY := preload("res://scripts/world/scenery.gd")

const SEABED := -65.0 # As in height_map.gdshaderinc.
const SPARE_HEIGHT := 25.0 # Islands can rise this much between the corners of the grid.
const MAX_AIRFIELDS := 8 # As in airfield.gdshaderinc.

var stage: STAGE
var ground: GROUND_MESH
var scenery: SCENERY
var _macro := FastNoiseLite.new()
var _ridge := FastNoiseLite.new()
var _detail := FastNoiseLite.new()
var _coast := FastNoiseLite.new()
var _obstacles: OBSTACLES # Null when the stage has no solid objects.
var _corners := PackedFloat32Array() # Heights at the corners of the grid.
var _bounds := PackedVector2Array() # Lowest and highest point of every patch of GROUND_MESH.CELLS.
var _tops := PackedFloat32Array() # Highest point of every patch and those around it.
var _patches := 0 # Along each side.
var _heights: ImageTexture
var _shape: HeightMapShape3D
var _natural := {} # Corner to its height before level() changed it.
var _materials: Array[ShaderMaterial] = [] # Everything that reads the heights.
## No ground or solid object rises above this height, so higher aircraft can skip terrain checks.
var summit := 0.0


func _ready() -> void:
	if stage.heightmap:
		_load_heightmap()
	else:
		_seed_noises()
		_sample_islands()
	_measure()
	_make_solid()
	if stage.objects:
		_place_objects()
	_draw()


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


## An image of heights as plain numbers, row by row.
static func metres(image: Image) -> PackedFloat32Array:
	if image.get_format() != Image.FORMAT_RF:
		image = image.duplicate()
		image.convert(Image.FORMAT_RF)
	return image.get_data().to_float32_array()


## Read the image at the corners of the grid.
func _load_heightmap() -> void:
	var image := stage.heightmap
	var stride := stage.resolution + 1
	if image.get_width() == stride and stage.heightmap_low == 0.0 and stage.heightmap_high == 1.0:
		_corners = metres(image)
		return
	var limit := image.get_size() - Vector2i.ONE
	_corners.resize(stride * stride)
	for zi in stride:
		for xi in stride:
			var at := Vector2(xi, zi) / stage.resolution * Vector2(limit)
			var corner := Vector2i(at)
			var next := (corner + Vector2i.ONE).min(limit)
			var f := at - Vector2(corner)
			var value := lerpf(
				lerpf(image.get_pixel(corner.x, corner.y).r, image.get_pixel(next.x, corner.y).r, f.x),
				lerpf(image.get_pixel(corner.x, next.y).r, image.get_pixel(next.x, next.y).r, f.x), f.y)
			_corners[zi * stride + xi] = lerpf(stage.heightmap_low, stage.heightmap_high, value)


func _sample_islands() -> void:
	var stride := stage.resolution + 1
	var step := stage.terrain_size / stage.resolution
	var half := stage.terrain_size * 0.5
	_corners.resize(stride * stride)
	for zi in stride:
		for xi in stride:
			_corners[zi * stride + xi] = _island_height(-half + xi * step, -half + zi * step)


## Find the lowest and highest point of every patch, with all threads, since wide maps have
## four million corners.
func _measure() -> void:
	_patches = stage.resolution / GROUND_MESH.CELLS
	var rows: Array[PackedVector2Array] = []
	rows.resize(_patches)
	var task := WorkerThreadPool.add_group_task(func(row: int) -> void: rows[row] = _measure_row(row), _patches, -1, true)
	WorkerThreadPool.wait_for_group_task_completion(task)
	for row in rows:
		_bounds.append_array(row)
	_find_tops()


func _find_tops() -> void:
	_tops.clear()
	summit = _obstacles.summit if _obstacles else 0.0
	for z in _patches:
		for x in _patches:
			var top := -INF
			for side in 9:
				var near := Vector2i(clampi(x + side % 3 - 1, 0, _patches - 1), clampi(z + side / 3 - 1, 0, _patches - 1))
				top = maxf(top, _bounds[near.y * _patches + near.x].y)
			_tops.append(maxf(top, 0.0) + SPARE_HEIGHT)
			summit = maxf(summit, _tops[-1])


func _measure_row(row: int) -> PackedVector2Array:
	const CELLS := GROUND_MESH.CELLS
	var found := PackedVector2Array()
	var stride := stage.resolution + 1
	for x in _patches:
		var low := INF
		var high := -INF
		for zi in range(row * CELLS, (row + 1) * CELLS + 1):
			var from := zi * stride + x * CELLS
			for height in _corners.slice(from, from + CELLS + 1):
				if height < low:
					low = height
				if height > high:
					high = height
		found.append(Vector2(low, high))
	return found


func _make_solid() -> void:
	var stride := stage.resolution + 1
	var step := stage.terrain_size / stage.resolution
	_shape = HeightMapShape3D.new()
	_shape.map_width = stride
	_shape.map_depth = stride
	_shape.map_data = _corners
	var collision := CollisionShape3D.new()
	collision.shape = _shape
	collision.scale = Vector3(step, 1.0, step)
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	body.add_child(collision)
	add_child(body)


func _height_image() -> Image:
	var stride := stage.resolution + 1
	var image := Image.create_from_data(stride, stride, false, Image.FORMAT_RF, _corners.to_byte_array())
	image.generate_mipmaps()
	return image


## Make level ground for airfields, in place of those before. Each needs "at", "yaw", "half" (its
## width and length, halved), "height", "blend" (metres of slope around it), "runways" and "first",
## see airfield_plan.gd. An empty list restores the land. This takes about a quarter of a second.
func level(airfields: Array) -> void:
	assert(airfields.size() <= MAX_AIRFIELDS)
	if airfields.is_empty() and _natural.is_empty():
		return
	var stride := stage.resolution + 1
	var cell := stage.terrain_size / stage.resolution
	var middle := stage.terrain_size * 0.5
	var changed := _natural.keys()
	for corner: int in _natural:
		_corners[corner] = _natural[corner]
	_natural.clear()
	var places: Array[Vector4] = []
	var shapes: Array[Vector4] = []
	for field: Dictionary in airfields:
		var flat: Vector2 = field.half + Vector2.ONE * cell * 1.5 # So that whole cells are level.
		var reach: float = flat.length() + field.blend
		var from := Vector2i(((field.at + Vector2.ONE * (middle - reach)) / cell).ceil()).maxi(0)
		var to := Vector2i(((field.at + Vector2.ONE * (middle + reach)) / cell).floor()).mini(stride - 1)
		for z in range(from.y, to.y + 1):
			for x in range(from.x, to.x + 1):
				var place: Vector2 = (Vector2(x, z) * cell - Vector2.ONE * middle - field.at).rotated(field.yaw)
				var outside: float = (place.abs() - flat).max(Vector2.ZERO).length()
				if outside >= field.blend:
					continue
				var corner := z * stride + x
				_natural[corner] = _corners[corner]
				_corners[corner] = lerpf(field.height, _corners[corner], smoothstep(0.0, 1.0, outside / field.blend))
				changed.append(corner)
		places.append(Vector4(field.at.x, field.at.y, cos(field.yaw), sin(field.yaw)))
		shapes.append(Vector4(field.half.x, field.half.y, field.runways, field.first))
	var rows := {}
	for corner: int in changed:
		# A corner on the edge of a patch belongs to both.
		for row: int in [corner / stride / GROUND_MESH.CELLS, (corner / stride - 1) / GROUND_MESH.CELLS]:
			rows[clampi(row, 0, _patches - 1)] = true
	for row: int in rows:
		var found := _measure_row(row)
		for x in _patches:
			_bounds[row * _patches + x] = found[x]
	_find_tops()
	_shape.map_data = _corners
	_heights.update(_height_image())
	ground.set_bounds(_bounds)
	places.resize(MAX_AIRFIELDS)
	shapes.resize(MAX_AIRFIELDS)
	for material in _materials:
		material.set_shader_parameter("airfield_place", places)
		material.set_shader_parameter("airfield_shape", shapes)
		material.set_shader_parameter("airfield_count", airfields.size())


func _draw() -> void:
	_heights = ImageTexture.create_from_image(_height_image())
	ground = GROUND_MESH.new()
	ground.setup(stage.terrain_size, _bounds, stage.mirrored, _ground_material())
	add_child(ground)
	scenery = SCENERY.new()
	scenery.terrain = self
	add_child(scenery)
	# Without waiting for the first frame, so the loading screen covers it.
	ground.follow(stage.spawn)
	scenery.follow(stage.spawn)


## Let a material with height_map.gdshaderinc know the ground.
func share_heights(material: ShaderMaterial) -> void:
	_materials.append(material)
	material.set_shader_parameter("height_map", _heights)
	material.set_shader_parameter("height_grid", Vector3(stage.terrain_size, stage.resolution + 1, float(stage.mirrored)))


## The same for forest.gdshaderinc.
func share_forest(material: ShaderMaterial) -> void:
	material.set_shader_parameter("relief", preload("res://assets/terrain/relief.png"))
	material.set_shader_parameter("forest_slope", stage.forest_slope)
	material.set_shader_parameter("tree_line", stage.tree_line)


func _ground_material() -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = preload("res://shaders/farmland.gdshader") if stage.fields else preload("res://shaders/terrain.gdshader")
	share_heights(material)
	share_forest(material)
	material.set_shader_parameter("ground_color", preload("res://assets/terrain/ground_color.webp"))
	material.set_shader_parameter("ground_surface", preload("res://assets/terrain/ground_surface.webp"))
	for property: String in ["snow_line", "snow_blend", "snow_slope"]:
		material.set_shader_parameter(property, stage.get(property))
	material.set_shader_parameter("beach", float(stage.beaches))
	if stage.fields:
		material.set_shader_parameter("fields", stage.fields)
		material.set_shader_parameter("field_marks", stage.fields)
		material.set_shader_parameter("field_colors", stage.field_colors)
	return material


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


## No ground or solid object within about 2 km rises above this.
func summit_near(x: float, z: float) -> float:
	var at := (_within(Vector2(x, z)) / stage.terrain_size * _patches).clampf(0.0, _patches - 1.0)
	var top := _tops[int(at.y) * _patches + int(at.x)]
	return maxf(top, _obstacles.summit) if _obstacles else top


## The lowest and highest ground in a rectangle, rounded outwards to whole patches.
func bounds_within(from: Vector2, to: Vector2) -> Vector2:
	var size := stage.terrain_size / _patches
	var found := Vector2(SEABED, SEABED)
	var first := true
	for z in range(floori(from.y / size + _patches * 0.5), floori(to.y / size + _patches * 0.5) + 1):
		for x in range(floori(from.x / size + _patches * 0.5), floori(to.x / size + _patches * 0.5) + 1):
			var patch := Vector2(SEABED, SEABED)
			if stage.mirrored:
				patch = _bounds[GROUND_MESH._mirror(z, _patches) * _patches + GROUND_MESH._mirror(x, _patches)]
			elif x >= 0 and z >= 0 and x < _patches and z < _patches:
				patch = _bounds[z * _patches + x]
			found = patch if first else Vector2(minf(found.x, patch.x), maxf(found.y, patch.y))
			first = false
	return found


## Metres from the northwest corner. Matches land_uv() in height_map.gdshaderinc.
func _within(at: Vector2) -> Vector2:
	var side := stage.terrain_size
	at += Vector2(side, side) * 0.5
	if stage.mirrored:
		at.x = side - absf(fposmod(at.x, side * 2.0) - side)
		at.y = side - absf(fposmod(at.y, side * 2.0) - side)
	return at


## The ground itself, without objects.
func sample_height(x: float, z: float) -> float:
	return surface_height(x, z) if stage.heightmap else _island_height(x, z)


## The ground exactly as it is solid and as it is drawn nearby: two flat triangles per cell.
## On islands sample_height() is the smooth function behind it, up to 2 m off.
func surface_height(x: float, z: float) -> float:
	var resolution := stage.resolution
	var at := _within(Vector2(x, z)) / stage.terrain_size * resolution
	if at.x < 0.0 or at.y < 0.0 or at.x > resolution or at.y > resolution:
		return SEABED
	var cell := Vector2i(at).min(Vector2i(resolution - 1, resolution - 1))
	var f := at - Vector2(cell)
	var i := cell.y * (resolution + 1) + cell.x
	var east := _corners[i + 1]
	var south := _corners[i + resolution + 1]
	if f.x + f.y <= 1.0:
		var near := _corners[i]
		return near + (east - near) * f.x + (south - near) * f.y
	var far := _corners[i + resolution + 2]
	return far + (south - far) * (1.0 - f.x) + (east - far) * (1.0 - f.y)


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
