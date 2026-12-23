extends MeshInstance3D
## A single drifting density field sampled by both the cloud shader and the jet.

const BOTTOM := 1350.0
const TOP := 3100.0
const TEXTURE_SIZE := 64
const TILE_SIZE := Vector3(10600.0, 4600.0, 10600.0)
const DETAIL_OFFSET := Vector3(0.17, 0.41, 0.63)
const WIND := Vector3(5.0, 0.0, 2.8)
const RENDER_LAYER := 2

var _noise_slices: Array[PackedByteArray] = []
var _drift := Vector3.ZERO
var _material: ShaderMaterial


func _ready() -> void:
	var noise := FastNoiseLite.new()
	noise.seed = 4711
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.079
	noise.fractal_octaves = 3
	var images := noise.get_seamless_image_3d(TEXTURE_SIZE, TEXTURE_SIZE, TEXTURE_SIZE)
	for image in images:
		_noise_slices.append(image.get_data())
	var density_texture := ImageTexture3D.new()
	density_texture.create(Image.FORMAT_L8, TEXTURE_SIZE, TEXTURE_SIZE, TEXTURE_SIZE, false, images)

	var quad := QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)
	mesh = quad
	layers = RENDER_LAYER
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	extra_cull_margin = 30000.0
	_material = ShaderMaterial.new()
	_material.shader = preload("res://shaders/cloud_volume.gdshader")
	_material.render_priority = 100
	_material.set_shader_parameter("density_texture", density_texture)
	_material.set_shader_parameter("tile_size", TILE_SIZE)
	_material.set_shader_parameter("detail_offset", DETAIL_OFFSET)
	_material.set_shader_parameter("altitude_band", Vector2(BOTTOM, TOP))
	material_override = _material


func _physics_process(delta: float) -> void:
	_drift += WIND * delta
	_material.set_shader_parameter("drift", _drift)


func set_lighting(sun_direction: Vector3) -> void:
	_material.set_shader_parameter("sun_direction", sun_direction.normalized())


func set_quality(level: int) -> void:
	_material.set_shader_parameter("step_count", [18, 24, 32, 42][clampi(level, 0, 3)])


func density_at(point: Vector3) -> float:
	if point.y <= BOTTOM or point.y >= TOP:
		return 0.0
	var height := (point.y - BOTTOM) / (TOP - BOTTOM)
	var uv := (point - _drift) / TILE_SIZE
	var base := _sample_noise(uv)
	var detail := _sample_noise(uv * 3.1 + DETAIL_OFFSET)
	var top := lerpf(0.62, 1.0, smoothstep(0.35, 0.76, base))
	var profile := smoothstep(0.0, 0.20, height) * (1.0 - smoothstep(top - 0.21, top, height))
	# Match cloud_density() in the shader, including erosion along the edges.
	return smoothstep(0.44, 0.70, base - (1.0 - detail) * 0.22 + 0.06) * profile


func _sample_noise(uv: Vector3) -> float:
	# Match the GPU's repeat and linear filtering, with texel centers at half offsets.
	var texel := uv * float(TEXTURE_SIZE) - Vector3.ONE * 0.5
	var cell := texel.floor()
	var fraction := texel - cell
	var x := posmod(int(cell.x), TEXTURE_SIZE)
	var y := posmod(int(cell.y), TEXTURE_SIZE)
	var z := posmod(int(cell.z), TEXTURE_SIZE)
	var next_x := (x + 1) % TEXTURE_SIZE
	var next_y := (y + 1) % TEXTURE_SIZE
	var next_z := (z + 1) % TEXTURE_SIZE
	var i := y * TEXTURE_SIZE
	var j := next_y * TEXTURE_SIZE
	var lower := _noise_slices[z]
	var upper := _noise_slices[next_z]
	var lo := lerpf(lerpf(lower[i + x], lower[i + next_x], fraction.x),
		lerpf(lower[j + x], lower[j + next_x], fraction.x), fraction.y)
	var hi := lerpf(lerpf(upper[i + x], upper[i + next_x], fraction.x),
		lerpf(upper[j + x], upper[j + next_x], fraction.x), fraction.y)
	return lerpf(lo, hi, fraction.z) / 255.0
