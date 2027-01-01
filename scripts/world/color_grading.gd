extends Node
## Gives the picture its look (look.gd): the color table that the engine applies last, and an
## exposure that adapts to the view like an eye. The HUD is drawn later and keeps its colors.
##
## set_look() changes the look at once or over some seconds, also in the middle of another change.

const LOOK := preload("res://scripts/world/look.gd")
const LIGHT_METER := preload("res://scripts/world/light_meter.gd")
const MIXER := preload("res://shaders/lut_mix.glsl")

const TABLE_SIZE := 48 # Cells along each side of the table on screen.
const COMPENSATION := 0.55 # Share of a difference in brightness that is evened out. Snow stays bright.
const TO_BRIGHT := 2.2 # How fast the eye gets used to brighter and darker views, per second.
const TO_DARK := 0.9
const SNAP_TIME := 0.3 # Seconds after a jump of the camera in which exposure follows at once.
const STRENGTH_STEP := 0.004

## The average luminance of an ordinary view by day, which needs no correction.
const ORDINARY := 0.14
## Share of the adaptation left at night. More light would show bands, and less would hide the ground.
const NIGHT_SHARE := 0.3

var environment: Environment
var look := LOOK.new()
## Off leaves the exposure at what the look and the hour ask for.
var auto_exposure := true
## How far the eye has adapted, in stops.
var adaptation := 0.0
var meter: LIGHT_METER

var _exposure := 1.0 # Without the look.
var _expected := log(ORDINARY) / log(2.0) # Stops of light an ordinary view has now.
var _day := 1.0 # 0 once the sun is down.

var _from := {} # The exposure settings of the look before.
var _share := 1.0 # Of the new look.
var _seconds := 0.0
var _snap := SNAP_TIME
var _mixed_share := -1.0
var _mixed_strength := -1.0

var _device := RenderingServer.get_rendering_device()
var _shader := RID()
var _pipeline := RID()
var _sampler := RID()
var _before := RID()
var _table := RID()
var _texture := Texture3DRD.new()


func _init(world_environment: WorldEnvironment) -> void:
	environment = world_environment.environment
	_exposure = environment.tonemap_exposure
	if _device == null:
		return
	meter = LIGHT_METER.new()
	world_environment.compositor = Compositor.new()
	world_environment.compositor.compositor_effects = [meter]
	_shader = _device.shader_create_from_spirv(MIXER.get_spirv())
	_pipeline = _device.compute_pipeline_create(_shader)
	var smooth := RDSamplerState.new()
	smooth.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	smooth.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	_sampler = _device.sampler_create(smooth)
	_before = _create_table()
	_table = _create_table()
	_texture.texture_rd_rid = _table


func _ready() -> void:
	add_to_group("graphics")


## Also shows a change made in the pause menu, where the eye stands still.
func on_graphics_changed() -> void:
	_apply(0.0)


func _create_table() -> RID:
	var format := RDTextureFormat.new()
	format.texture_type = RenderingDevice.TEXTURE_TYPE_3D
	format.width = TABLE_SIZE
	format.height = TABLE_SIZE
	format.depth = TABLE_SIZE
	format.format = RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT
	format.usage_bits = RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_STORAGE_BIT \
		| RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT
	return _device.texture_create(format, RDTextureView.new())


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _device:
		if environment:
			environment.adjustment_color_correction = null
		_texture.texture_rd_rid = RID()
		for rid: RID in [_shader, _sampler, _before, _table]:
			if rid.is_valid():
				_device.free_rid(rid)


## Change the look at once, or fade to it. Without one colors stay as they were rendered.
func set_look(new_look: LOOK, seconds := 0.0) -> void:
	_from = _settings()
	look = new_look if new_look else LOOK.new()
	_seconds = seconds
	_share = 0.0 if seconds > 0.0 else 1.0
	_mixed_share = -1.0
	if _device and seconds > 0.0:
		# Fade from what is on screen, which may be half way through another change.
		_device.texture_copy(_table, _before, Vector3.ZERO, Vector3.ZERO, Vector3.ONE * TABLE_SIZE, 0, 0, 0, 0)
	_apply(0.0)


## The light of the hour: the exposure it calls for, how bright an ordinary view is compared to
## full day, and how much of the day is left, from 1 to 0.
func set_light(exposure: float, brightness: float, day: float) -> void:
	_exposure = exposure
	_expected = log(ORDINARY * maxf(brightness, 0.001)) / log(2.0)
	_day = day
	_apply(0.0)


## Call when the camera jumps, so that the eye does not need to adapt to the new view.
func settle() -> void:
	_snap = SNAP_TIME


func is_fading() -> bool:
	return _share < 1.0


func _process(delta: float) -> void:
	if is_fading():
		_share = minf(_share + delta / _seconds, 1.0)
	_apply(delta)


func _apply(delta: float) -> void:
	var settings := _settings()
	_adapt(settings, delta)
	environment.tonemap_exposure = _exposure * pow(2.0, settings.exposure + adaptation)
	environment.adjustment_brightness = Settings.brightness
	_mix()


## The exposure settings on screen, which may be half way between two looks.
func _settings() -> Dictionary:
	var settings := {"exposure": look.exposure, "brighten": look.brighten, "darken": look.darken}
	if is_fading():
		for key: String in settings:
			settings[key] = lerpf(_from[key], settings[key], _eased())
	return settings


func _eased() -> float:
	return smoothstep(0.0, 1.0, _share)


func _adapt(settings: Dictionary, delta: float) -> void:
	if not auto_exposure or not Settings.auto_exposure or meter == null or meter.readings == 0:
		adaptation = 0.0
		return
	var goal := wanted_adaptation(meter.level, settings.brighten, settings.darken)
	if _snap > 0.0:
		_snap -= delta
		adaptation = goal
	else:
		adaptation = lerpf(adaptation, goal, 1.0 - exp(-delta * (TO_BRIGHT if goal < adaptation else TO_DARK)))


## Stops to add for a view of this brightness, itself in stops.
func wanted_adaptation(level: float, brighten: float, darken: float) -> float:
	return clampf((_expected - level) * COMPENSATION, -darken, brighten) * lerpf(NIGHT_SHARE, 1.0, _day)


# --- Color table ---

func _mix() -> void:
	var strength := look.strength * lerpf(look.after_dark, 1.0, _day) if look.lut else 0.0
	if _share == _mixed_share and absf(strength - _mixed_strength) < STRENGTH_STEP:
		return
	_mixed_share = _share
	_mixed_strength = strength
	environment.adjustment_enabled = true
	if _device == null: # Headless, or the Compatibility renderer.
		environment.adjustment_color_correction = look.lut
		return
	var lut := RenderingServer.texture_get_rd_texture(look.lut.get_rid()) if look.lut else _before
	var textures: Array[RDUniform] = []
	for source: RID in [_before, lut]:
		var uniform := RDUniform.new()
		uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
		uniform.binding = textures.size()
		uniform.add_id(_sampler)
		uniform.add_id(source)
		textures.append(uniform)
	var result := RDUniform.new()
	result.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
	result.binding = 2
	result.add_id(_table)
	textures.append(result)
	var params := PackedFloat32Array([_eased(), strength, 0.0, 0.0]).to_byte_array()
	var groups := ceili(TABLE_SIZE / 4.0)
	var list := _device.compute_list_begin()
	_device.compute_list_bind_compute_pipeline(list, _pipeline)
	_device.compute_list_bind_uniform_set(list, UniformSetCacheRD.get_cache(_shader, 0, textures), 0)
	_device.compute_list_set_push_constant(list, params, params.size())
	_device.compute_list_dispatch(list, groups, groups, groups)
	_device.compute_list_end()
	environment.adjustment_color_correction = _texture
