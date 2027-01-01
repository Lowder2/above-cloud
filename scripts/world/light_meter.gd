extends CompositorEffect
## Measures how bright the 3D view is, before the HUD, for color_grading.gd. The engine's own auto
## exposure needs the Forward+ renderer. The result arrives a few frames late, so nothing waits.

const SHADER := preload("res://shaders/light_meter.glsl")
const DARKEST := 0.002

## Base 2 logarithm of the average luminance. Only valid once readings is above 0.
var level := 0.0
var readings := 0

var _device := RenderingServer.get_rendering_device()
var _shader := RID()
var _pipeline := RID()
var _sampler := RID()
var _buffer := RID()
var _waiting := false


func _init() -> void:
	effect_callback_type = EFFECT_CALLBACK_TYPE_POST_TRANSPARENT
	if _device == null:
		enabled = false
		return
	_shader = _device.shader_create_from_spirv(SHADER.get_spirv())
	_pipeline = _device.compute_pipeline_create(_shader)
	_sampler = _device.sampler_create(RDSamplerState.new())
	_buffer = _device.storage_buffer_create(4)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _device:
		for rid: RID in [_shader, _sampler, _buffer]: # The pipeline goes with its shader.
			if rid.is_valid():
				_device.free_rid(rid)


func _render_callback(_type: int, data: RenderData) -> void:
	var buffers := data.get_render_scene_buffers() as RenderSceneBuffersRD
	if _waiting or buffers == null or not _pipeline.is_valid():
		return
	var scene := buffers.get_color_texture()
	if not scene.is_valid():
		return
	var source := RDUniform.new()
	source.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
	source.binding = 0
	source.add_id(_sampler)
	source.add_id(scene)
	var target := RDUniform.new()
	target.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
	target.binding = 1
	target.add_id(_buffer)
	var halved := _device.texture_get_format(scene).format == RenderingDevice.DATA_FORMAT_A2B10G10R10_UNORM_PACK32
	var params := PackedFloat32Array([2.0 if halved else 1.0, DARKEST, 0.0, 0.0]).to_byte_array()
	var list := _device.compute_list_begin()
	_device.compute_list_bind_compute_pipeline(list, _pipeline)
	_device.compute_list_bind_uniform_set(list, UniformSetCacheRD.get_cache(_shader, 0, [source, target]), 0)
	_device.compute_list_set_push_constant(list, params, params.size())
	_device.compute_list_dispatch(list, 1, 1, 1)
	_device.compute_list_end()
	_waiting = _device.buffer_get_data_async(_buffer, _on_read) == OK


func _on_read(bytes: PackedByteArray) -> void:
	_waiting = false
	var value := bytes.decode_float(0) if bytes.size() >= 4 else NAN
	if is_finite(value):
		level = value
		readings += 1
