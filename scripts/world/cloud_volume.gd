extends MeshInstance3D
## Two drifting cloud layers, billows below and thin streaks far above them: marched at reduced resolution, accumulated over frames,
## and sampled on the CPU by the jets that fly through it.
##
## Each frame a small SubViewport marches the clouds and blends in the last frame's result.
## A smaller pair of buffers does the same for god rays, the sunlit air between the clouds.
## This node then draws both over the opaque scene, before any transparent effect.
## The shape itself lives in clouds.gdshaderinc. Keep density_at() and the constants in step.

const BOTTOM := 1350.0
const TOP := 3100.0
const WEATHER_TILE := 34000.0
const SHAPE_TILE := 5600.0
const DETAIL_TILE := 780.0
const WIND := Vector3(5.0, 0.0, 2.8)
## The high layer. See clouds.gdshaderinc.
const HIGH_BOTTOM := 8600.0
const HIGH_TOP := 9800.0
const HIGH_DENSITY := 0.045
const HIGH_WEATHER_TILE := 71000.0
const HIGH_STREAK := Vector2(27000.0, 4300.0)
const HIGH_FIBER := Vector2(6400.0, 830.0)
const HIGH_THREAD := Vector2(2300.0, 290.0)
const HIGH_WIND := Vector2(0.8725, 0.4886)
const HIGH_DRIFT := 4.0
const RENDER_LAYER := 2
const SHAPE_SIZE := 128
const DETAIL_SIZE := 64
const WEATHER_SIZE := 512

const SHADOW_SIZE := 512
const SHADOW_EXTENT := 22000.0
const SHADOW_INTERVAL := 6 # Frames between shadow map updates.
const HISTORY_WEIGHT := 0.93
const RAY_SCALE := 0.25
const RAY_ENERGY := 1.1

## Buffer scale, step length, most steps, light samples, god ray steps and steps through high
## cloud for Low to Ultra.
const QUALITY := [
	[0.34, 1.7, 56, 3, 8, 4],
	[0.5, 1.35, 72, 4, 10, 6],
	[0.5, 1.0, 96, 5, 14, 7],
	[0.6, 0.85, 120, 6, 18, 12],
]

const SCATTERED := Vector3(0.40, 0.86, 1.0)
const SCATTERED_HIGH := 0.45

static var _shape: PackedByteArray
static var _detail: PackedByteArray
static var _weather: PackedByteArray
static var _current: Node3D # The layer that owns the shader globals.

## Where the weather map starts and finishes a cloud, and how tall they get. See set_cover().
var cover := SCATTERED
## Share of the sky under high cloud, from 0 to 1.
var high := SCATTERED_HIGH
var _textures := {}
var _drift := Vector3.ZERO
var _material: ShaderMaterial
var _buffers: Array[SubViewport] = []
var _marches: Array[ShaderMaterial] = []
var _ray_buffers: Array[SubViewport] = []
var _rays: Array[ShaderMaterial] = []
var _ray_steps := 14
var _shadow_viewport: SubViewport
var _shadow_material: ShaderMaterial
var _scale := 0.5
var _frame := 0
var _settled := 0
var _last_eye := Vector3.ZERO
var _last_basis := Basis.IDENTITY
var _last_slope := Vector2.ONE
var _lit_from := Vector3.UP


func _ready() -> void:
	_load_noise()
	for global: String in _textures:
		RenderingServer.global_shader_parameter_set(global, _textures[global])
	set_cover(cover, high)
	_current = self

	for i in 2:
		var march := ShaderMaterial.new()
		march.shader = preload("res://shaders/cloud_march.gdshader")
		_marches.append(march)
		_buffers.append(_build_pass(march, Vector2i(960, 540), true))
	for i in 2:
		_marches[i].set_shader_parameter("history", _buffers[1 - i].get_texture())
	_shadow_material = ShaderMaterial.new()
	_shadow_material.shader = preload("res://shaders/cloud_shadow.gdshader")
	_shadow_material.set_shader_parameter("extent", SHADOW_EXTENT)
	_shadow_viewport = _build_pass(_shadow_material, Vector2i.ONE * SHADOW_SIZE, false)
	for i in 2:
		var rays := ShaderMaterial.new()
		rays.shader = preload("res://shaders/cloud_rays.gdshader")
		rays.set_shader_parameter("clouds", _buffers[1 - i].get_texture())
		rays.set_shader_parameter("shadow_map", _shadow_viewport.get_texture())
		rays.set_shader_parameter("shadow_extent", SHADOW_EXTENT)
		_rays.append(rays)
		_ray_buffers.append(_build_pass(rays, Vector2i(480, 270), true))
	for i in 2:
		_rays[i].set_shader_parameter("history", _ray_buffers[1 - i].get_texture())

	var quad := QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)
	mesh = quad
	layers = RENDER_LAYER
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	extra_cull_margin = 16384.0
	custom_aabb = AABB(Vector3.ONE * -1.0e5, Vector3.ONE * 2.0e5)
	_material = ShaderMaterial.new()
	_material.shader = preload("res://shaders/cloud_composite.gdshader")
	_material.render_priority = Material.RENDER_PRIORITY_MIN
	_material.set_shader_parameter("shadow_map", _shadow_viewport.get_texture())
	_material.set_shader_parameter("shadow_extent", SHADOW_EXTENT)
	material_override = _material
	RenderingServer.frame_pre_draw.connect(_render)


func _exit_tree() -> void:
	if _current == self:
		RenderingServer.global_shader_parameter_set("cloud_amount", 0.0)
		_current = null


func _load_noise() -> void:
	var shape: Image = load("res://assets/clouds/shape.png")
	var detail: Image = load("res://assets/clouds/detail.png")
	var weather: Image = load("res://assets/clouds/weather.png")
	_textures = {
		"cloud_shape": _volume_texture(shape, SHAPE_SIZE),
		"cloud_detail": _volume_texture(detail, DETAIL_SIZE),
		"cloud_weather": ImageTexture.create_from_image(weather),
	}
	_shape = _volume_bytes(shape, SHAPE_SIZE)
	_detail = _volume_bytes(detail, DETAIL_SIZE)
	_weather = weather.get_data()


static func _slices(atlas: Image, size: int) -> Array[Image]:
	var slices: Array[Image] = []
	var columns := atlas.get_width() / size
	for i in size:
		slices.append(atlas.get_region(Rect2i(i % columns * size, i / columns * size, size, size)))
	return slices


static func _volume_texture(atlas: Image, size: int) -> ImageTexture3D:
	var texture := ImageTexture3D.new()
	texture.create(atlas.get_format(), size, size, size, false, _slices(atlas, size))
	return texture


static func _volume_bytes(atlas: Image, size: int) -> PackedByteArray:
	var bytes := PackedByteArray()
	for slice in _slices(atlas, size):
		bytes.append_array(slice.get_data())
	return bytes


func _build_pass(pass_material: ShaderMaterial, size: Vector2i, hdr: bool) -> SubViewport:
	var viewport := SubViewport.new()
	viewport.size = size
	viewport.disable_3d = true
	viewport.transparent_bg = true
	viewport.use_hdr_2d = hdr
	viewport.gui_disable_input = true
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	var rect := ColorRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.material = pass_material
	viewport.add_child(rect)
	add_child(viewport)
	return viewport


func _physics_process(delta: float) -> void:
	_drift += WIND * delta
	RenderingServer.global_shader_parameter_set("cloud_drift", _drift)


## Runs just before each frame is drawn, once the camera has its final position.
func _render() -> void:
	var view := get_viewport()
	var camera := view.get_camera_3d() if view else null
	if camera == null or not is_visible_in_tree():
		return
	var screen := Vector2i(Vector2(view.get("size")) * view.scaling_3d_scale)
	var size := Vector2i((Vector2(screen) * _scale).ceil()).max(Vector2i.ONE * 8)
	if _buffers[0].size != size:
		_settled = 0
		for buffer in _buffers:
			buffer.size = size
		for buffer in _ray_buffers:
			buffer.size = Vector2i((Vector2(screen) * RAY_SCALE).ceil()).max(Vector2i.ONE * 8)

	var pose := camera.get_camera_transform()
	var projection := camera.get_camera_projection()
	var slope := Vector2(1.0 / projection.x.x, 1.0 / projection.y.y)
	_frame += 1
	var current := _frame % 2
	var march := _marches[current]
	var rays := _rays[current]
	for pass_material: ShaderMaterial in [march, rays]:
		pass_material.set_shader_parameter("eye", pose.origin)
		pass_material.set_shader_parameter("view_basis", pose.basis)
		pass_material.set_shader_parameter("view_slope", slope)
		pass_material.set_shader_parameter("last_eye", _last_eye)
		pass_material.set_shader_parameter("last_basis", _last_basis)
		pass_material.set_shader_parameter("last_slope", _last_slope)
		pass_material.set_shader_parameter("frame", float(_frame % 64))
		# Average evenly at first, then keep a running blend.
		pass_material.set_shader_parameter("history_weight", minf(float(_settled) / float(_settled + 1), HISTORY_WEIGHT))
	march.set_shader_parameter("pixel_size", Vector2.ONE / Vector2(size))
	march.set_shader_parameter("subpixel", Vector2(_halton(_frame % 16 + 1, 2), _halton(_frame % 16 + 1, 3)) - Vector2.ONE * 0.5)
	_buffers[current].render_target_update_mode = SubViewport.UPDATE_ONCE
	_material.set_shader_parameter("cloud_buffer", _buffers[current].get_texture())
	if _ray_steps > 0:
		_ray_buffers[current].render_target_update_mode = SubViewport.UPDATE_ONCE
		_material.set_shader_parameter("ray_buffer", _ray_buffers[current].get_texture())
	_last_eye = pose.origin
	_last_basis = pose.basis
	_last_slope = slope

	if _settled == 0 or _frame % SHADOW_INTERVAL == 0:
		var texel := SHADOW_EXTENT / SHADOW_SIZE
		var center := (Vector2(pose.origin.x, pose.origin.z) / texel).round() * texel
		_shadow_material.set_shader_parameter("center", center)
		_material.set_shader_parameter("shadow_center", center)
		for material in _rays:
			material.set_shader_parameter("shadow_center", center)
		_shadow_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	_settled += 1


static func _halton(index: int, base: int) -> float:
	var result := 0.0
	var fraction := 1.0
	while index > 0:
		fraction /= base
		result += fraction * (index % base)
		index /= base
	return result


## How much of the sky is cloud. The weather map holds every value from 0 to 1 equally often.
## Clouds begin where it exceeds x and are fullest above y, and z scales how tall they get.
## new_high is the share under high cloud. Without low cloud there is none of it either.
func set_cover(new_cover: Vector3, new_high: float) -> void:
	cover = new_cover
	high = new_high
	# Nothing reaches a cloudless sky, so it need not be drawn either.
	visible = cover.x < 1.0
	RenderingServer.global_shader_parameter_set("cloud_cover", cover)
	RenderingServer.global_shader_parameter_set("cloud_high", high)
	RenderingServer.global_shader_parameter_set("cloud_amount", 1.0 if visible else 0.0)
	forget_history()


## Call when the camera jumps, since old frames would smear across the new view.
func forget_history() -> void:
	_settled = 0


## direct and ambient compare the light to full day. After dark, the light comes from the moon.
func set_lighting(sun_direction: Vector3, sun_color: Color, direct := Color.WHITE, ambient := Color.WHITE) -> void:
	var toward := sun_direction.normalized()
	RenderingServer.global_shader_parameter_set("cloud_sun", toward)
	_material.set_shader_parameter("sun_color", sun_color)
	_material.set_shader_parameter("sun_light", Vector3(direct.r, direct.g, direct.b))
	_material.set_shader_parameter("sky_light", Vector3(ambient.r, ambient.g, ambient.b))
	if _lit_from.angle_to(toward) > 0.05: # A jump. A running clock only takes small steps.
		forget_history() # Old frames show the light from the other side.
	_lit_from = toward


func set_quality(level: int, with_rays := true) -> void:
	var preset: Array = QUALITY[clampi(level, 0, 3)]
	_scale = preset[0]
	for march in _marches:
		march.set_shader_parameter("stride_scale", preset[1])
		march.set_shader_parameter("max_steps", preset[2])
		march.set_shader_parameter("light_steps", preset[3])
		march.set_shader_parameter("high_steps", preset[5])
	_ray_steps = preset[4] if with_rays else 0
	for rays in _rays:
		rays.set_shader_parameter("steps", maxi(_ray_steps, 1))
	_material.set_shader_parameter("ray_energy", RAY_ENERGY if _ray_steps > 0 else 0.0)
	forget_history()


## Matches cloud_density() in clouds.gdshaderinc.
func density_at(point: Vector3) -> float:
	if point.y > TOP:
		return _high_density_at(point)
	var height := (point.y - BOTTOM) / (TOP - BOTTOM)
	if height <= 0.0 or height >= 1.0 or cover.x >= 1.0:
		return 0.0
	var p := point - _drift
	var weather := _sample_weather(p.x / WEATHER_TILE, p.z / WEATHER_TILE)
	var coverage := smoothstep(cover.x, cover.y, weather.x)
	height /= lerpf(0.30, 1.0, weather.y * coverage) * cover.z
	if coverage <= 0.0 or height >= 1.0:
		return 0.0
	var dome := coverage * (1.0 - height * height) * smoothstep(0.0, 0.07, height)
	var base := clampf((_sample_volume(_shape, SHAPE_SIZE, p / SHAPE_TILE) - 1.0 + dome * 0.95) * 1.9, 0.0, 1.0)
	if base <= 0.0:
		return 0.0
	var detail := _sample_volume(_detail, DETAIL_SIZE, p / DETAIL_TILE)
	var bite := lerpf(detail, 1.0 - detail, smoothstep(0.05, 0.35, height))
	return smoothstep(0.0, 0.34, _remap(base, bite * 0.52))


## Matches high_cloud_density().
func _high_density_at(point: Vector3) -> float:
	var height := (point.y - HIGH_BOTTOM) / (HIGH_TOP - HIGH_BOTTOM)
	if height <= 0.0 or height >= 1.0 or high <= 0.0 or cover.x >= 1.0:
		return 0.0
	var p := Vector2(point.x - _drift.x * HIGH_DRIFT, point.z - _drift.z * HIGH_DRIFT)
	var weather := _sample_weather(p.x / HIGH_WEATHER_TILE, p.y / HIGH_WEATHER_TILE)
	var coverage := smoothstep(0.82 - high, 1.32 - high, weather.x)
	if coverage <= 0.0:
		return 0.0
	var along := p.dot(HIGH_WIND) + height * 1900.0
	var across := p.dot(Vector2(-HIGH_WIND.y, HIGH_WIND.x)) + weather.y * 2600.0
	var streak := _sample_volume(_shape, SHAPE_SIZE, Vector3(along / HIGH_STREAK.x, height * 0.11, across / HIGH_STREAK.y))
	var fiber := _sample_volume(_detail, DETAIL_SIZE, Vector3(along / HIGH_FIBER.x, height * 0.35, across / HIGH_FIBER.y))
	var thread := _sample_volume(_detail, DETAIL_SIZE, Vector3(along / HIGH_THREAD.x, height * 0.9, across / HIGH_THREAD.y))
	var body := clampf(coverage + streak * 0.55 + fiber * 0.50 + thread * 0.28 - 1.18, 0.0, 1.0)
	return body * body * smoothstep(0.0, 0.4, height) * (1.0 - smoothstep(0.5, 1.0, height)) * HIGH_DENSITY


static func _remap(value: float, low: float) -> float:
	return clampf((value - low) / maxf(1.0 - low, 0.001), 0.0, 1.0)


## The samplers below match the GPU's repeat and linear filtering, with texel centers at half offsets.
static func _sample_weather(u: float, v: float) -> Vector2:
	var x := u * WEATHER_SIZE - 0.5
	var y := v * WEATHER_SIZE - 0.5
	var column := floori(x)
	var row := floori(y)
	var fx := x - column
	var fy := y - row
	var x0 := posmod(column, WEATHER_SIZE) * 3
	var x1 := posmod(column + 1, WEATHER_SIZE) * 3
	var y0 := posmod(row, WEATHER_SIZE) * WEATHER_SIZE * 3
	var y1 := posmod(row + 1, WEATHER_SIZE) * WEATHER_SIZE * 3
	return Vector2(
		lerpf(lerpf(_weather[y0 + x0], _weather[y0 + x1], fx), lerpf(_weather[y1 + x0], _weather[y1 + x1], fx), fy),
		lerpf(lerpf(_weather[y0 + x0 + 1], _weather[y0 + x1 + 1], fx), lerpf(_weather[y1 + x0 + 1], _weather[y1 + x1 + 1], fx), fy)
	) / 255.0


static func _sample_volume(data: PackedByteArray, size: int, uv: Vector3) -> float:
	var texel := uv * float(size) - Vector3.ONE * 0.5
	var cell := texel.floor()
	var f := texel - cell
	var x0 := posmod(int(cell.x), size)
	var x1 := (x0 + 1) % size
	var y := posmod(int(cell.y), size)
	var y0 := y * size
	var y1 := (y + 1) % size * size
	var z := posmod(int(cell.z), size)
	var z0 := z * size * size
	var z1 := (z + 1) % size * size * size
	var lower := lerpf(lerpf(data[z0 + y0 + x0], data[z0 + y0 + x1], f.x), lerpf(data[z0 + y1 + x0], data[z0 + y1 + x1], f.x), f.y)
	var upper := lerpf(lerpf(data[z1 + y0 + x0], data[z1 + y0 + x1], f.x), lerpf(data[z1 + y1 + x0], data[z1 + y1 + x1], f.x), f.y)
	return lerpf(lower, upper, f.z) / 255.0
