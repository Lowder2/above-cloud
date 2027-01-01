extends Node
## Engine, weapon and impact sounds are WAV files built by assets/audio/source/synthesize.py.
## Warning tones and interface sounds are generated here once, lazily, and cached.

const RATE := 22050
## Most one-shot world sounds that can play together. A nearer sound replaces the farthest.
const MAX_VOICES := 24
## Milliseconds between repeats of cannon round sounds, so one burst cannot take every voice.
const RAPID := {"armor_strike": 70, "hull_hit": 110, "bullet_ground": 140, "bullet_pass": 90}

## Sounds with several recordings, numbered from 1, so repeated hits never sound identical.
const VARIANTS := {"armor_strike": 4}

var _cache: Dictionary = {}
var _last_variant := {}
var _voices: Array[AudioStreamPlayer3D] = []
var _last_rapid := {}
var _rng := RandomNumberGenerator.new()
## Scratch PCM buffer. `AudioStreamWAV.data` is a copied property, so samples are
## written here and handed to the resource once the stream is finished.
var _buf := PackedByteArray()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for bus: String in ["Music", "Voice", "SFX"]:
		AudioServer.add_bus()
		AudioServer.set_bus_name(AudioServer.bus_count - 1, bus)
		AudioServer.set_bus_send(AudioServer.bus_count - 1, "Master")
	# Several deep blasts can overlap the engine. Keep their sum from clipping.
	var limiter := AudioEffectHardLimiter.new()
	limiter.ceiling_db = -0.5
	AudioServer.add_bus_effect(AudioServer.get_bus_index("Master"), limiter)


func stream(sound: String) -> AudioStreamWAV:
	if not _cache.has(sound):
		var wav := _build(sound)
		if wav:
			wav.data = _buf
		else:
			wav = load("res://assets/audio/%s.wav" % sound)
		_cache[sound] = wav
	return _cache[sound]


func play_ui(sound: String, pitch_variation: float = 0.0, volume_db: float = 0.0) -> void:
	if _repeats_too_soon(sound):
		return
	var player := AudioStreamPlayer.new()
	player.bus = &"SFX"
	player.stream = stream(_pick_variant(sound))
	player.volume_db = volume_db
	player.pitch_scale = 1.0 + _rng.randf_range(-pitch_variation, pitch_variation)
	add_child(player)
	player.play()
	player.finished.connect(player.queue_free)


## Play a one-shot in the world. It holds full volume out to `reach` metres and fades beyond.
## With `carrier` it moves along with that node, otherwise it stays at the given point.
func play_at(sound: String, at: Vector3, reach: float, volume_db := 0.0, carrier: Node3D = null) -> void:
	if _repeats_too_soon(sound):
		return
	var camera := get_viewport().get_camera_3d()
	if camera == null or not _claim_voice(at, camera.global_position):
		return
	var player := AudioStreamPlayer3D.new()
	player.bus = &"SFX"
	player.stream = stream(sound)
	player.unit_size = reach
	player.max_distance = reach * 25.0
	player.volume_db = volume_db
	player.max_db = maxf(volume_db, 3.0)
	player.pitch_scale = _rng.randf_range(0.93, 1.07)
	var parent: Node = carrier if carrier else get_tree().current_scene
	parent.add_child(player)
	player.global_position = at
	player.play()
	player.finished.connect(player.queue_free)
	_voices.append(player)


func _pick_variant(sound: String) -> String:
	if not VARIANTS.has(sound):
		return sound
	# Step by a random amount that never lands on the last one again.
	var count: int = VARIANTS[sound]
	var variant: int = (_last_variant.get(sound, 0) + _rng.randi_range(1, count - 1)) % count
	_last_variant[sound] = variant
	return "%s_%d" % [sound, variant + 1]


func _repeats_too_soon(sound: String) -> bool:
	if not RAPID.has(sound):
		return false
	var now := Time.get_ticks_msec()
	if now - _last_rapid.get(sound, -1000) < RAPID[sound]:
		return true
	_last_rapid[sound] = now
	return false


func _claim_voice(at: Vector3, ear: Vector3) -> bool:
	_voices = _voices.filter(func(voice): return is_instance_valid(voice) and not voice.is_queued_for_deletion())
	if _voices.size() < MAX_VOICES:
		return true
	var farthest: AudioStreamPlayer3D = null
	var distance := at.distance_squared_to(ear)
	for voice in _voices:
		var gap := voice.global_position.distance_squared_to(ear)
		if gap > distance:
			distance = gap
			farthest = voice
	if farthest == null:
		return false
	_voices.erase(farthest)
	farthest.queue_free()
	return true


## Null means the sound is a file.
func _build(sound: String) -> AudioStreamWAV:
	_rng.seed = hash(sound)
	match sound:
		"drone":
			return _drone_loop(4.0)
		"missile_warning":
			return _missile_warning()
		"beep":
			return _tone(0.075, 1450.0, 0.32, true)
		"lock":
			return _lock_tone()
		"click":
			return _tone(0.045, 780.0, 0.28, false)
		"hit":
			return _tone(0.09, 2100.0, 0.3, false)
		"alarm":
			return _alarm()
		"ring":
			return _ring()
		"gear":
			return _gear()
		"touchdown":
			return _touchdown()
	return null


func _wav(frames: int, loop: bool = false) -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.stereo = false
	if loop:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = frames
	wav.data = PackedByteArray()
	_buf.resize(frames * 2)
	return wav


func _put(_wav: AudioStreamWAV, index: int, sample: float) -> void:
	var v := int(clampf(sample, -1.0, 1.0) * 32767.0)
	if v < 0:
		v += 65536
	_buf[index * 2] = v & 0xFF
	_buf[index * 2 + 1] = (v >> 8) & 0xFF


func _drone_loop(seconds: float) -> AudioStreamWAV:
	var frames := int(RATE * seconds)
	var wav := _wav(frames, true)
	for i in frames:
		var t := float(i) / RATE
		var swell := 0.6 + 0.4 * sin(TAU * 0.09 * t)
		var sample := sin(TAU * 55.0 * t) * 0.16
		sample += sin(TAU * 82.5 * t + sin(t * 0.6)) * 0.09
		sample += sin(TAU * 110.0 * t) * 0.05
		sample += _rng.randf_range(-0.01, 0.01)
		_put(wav, i, sample * swell)
	return wav


func _missile_warning() -> AudioStreamWAV:
	# Two descending pulses with silent gaps, distinct from the seeker and stall tones.
	var frames := int(RATE * 0.56)
	var wav := _wav(frames, true)
	for i in frames:
		var t := float(i) / RATE
		var age := t if t < 0.18 else t - 0.18
		var envelope := smoothstep(0.0, 0.006, age) * (1.0 - smoothstep(0.10, 0.135, age))
		var phase := TAU * (1180.0 - 1500.0 * age) * age
		_put(wav, i, (0.38 * sin(phase) + 0.10 * sin(phase * 2.0)) * envelope)
	return wav


func _tone(seconds: float, freq: float, volume: float, square: bool) -> AudioStreamWAV:
	var frames := int(RATE * seconds)
	var wav := _wav(frames)
	for i in frames:
		var t := float(i) / RATE
		var env := clampf(t * 400.0, 0.0, 1.0) * exp(-t * 35.0)
		var wave := sin(TAU * freq * t)
		if square:
			wave = signf(wave)
		_put(wav, i, wave * volume * env)
	return wav


func _lock_tone() -> AudioStreamWAV:
	var frames := int(RATE * 0.22)
	var wav := _wav(frames)
	var phase := 0.0
	for i in frames:
		var t := float(i) / RATE
		var freq := 900.0 + t * 2600.0
		phase += TAU * freq / RATE
		var env := sin(PI * clampf(t / 0.22, 0.0, 1.0))
		_put(wav, i, (signf(sin(phase)) * 0.22 + sin(phase) * 0.1) * env)
	return wav


func _alarm() -> AudioStreamWAV:
	var frames := int(RATE * 0.75)
	var wav := _wav(frames)
	for i in frames:
		var t := float(i) / RATE
		var gate := 1.0 if fmod(t, 0.24) < 0.13 else 0.0
		_put(wav, i, signf(sin(TAU * 760.0 * t)) * 0.2 * gate)
	return wav


## Hydraulics that whine and then lock with a thud.
func _gear() -> AudioStreamWAV:
	var frames := int(RATE * 1.25)
	var wav := _wav(frames)
	var phase := 0.0
	var air := 0.0
	for i in frames:
		var t := float(i) / RATE
		phase += TAU * (150.0 + 60.0 * smoothstep(0.0, 0.5, t)) / RATE
		air = lerpf(air, _rng.randf_range(-1.0, 1.0), 0.25)
		var motor := (sin(phase) * 0.5 + sin(phase * 2.02) * 0.3 + air * 0.5) * 0.16 * smoothstep(0.0, 0.08, t) * (1.0 - smoothstep(0.92, 0.98, t))
		var late := maxf(t - 0.96, 0.0)
		var thud := (sin(TAU * 72.0 * late) * 0.6 + air * 0.35) * exp(-late * 20.0) if t > 0.96 else 0.0
		_put(wav, i, motor + thud)
	return wav


## Tyres that chirp as they meet the runway.
func _touchdown() -> AudioStreamWAV:
	var frames := int(RATE * 0.7)
	var wav := _wav(frames)
	var air := 0.0
	for i in frames:
		var t := float(i) / RATE
		air = lerpf(air, _rng.randf_range(-1.0, 1.0), 0.45)
		var chirp := (sin(TAU * (980.0 - 420.0 * t) * t) * 0.3 + air * 0.7) * exp(-t * 11.0) * smoothstep(0.0, 0.01, t)
		_put(wav, i, chirp * 0.5 + sin(TAU * 58.0 * t) * 0.45 * exp(-t * 9.0))
	return wav


func _ring() -> AudioStreamWAV:
	var frames := int(RATE * 0.45)
	var wav := _wav(frames)
	for i in frames:
		var t := float(i) / RATE
		var env := exp(-t * 7.0)
		_put(wav, i, (sin(TAU * 880.0 * t) * 0.2 + sin(TAU * 1320.0 * t) * 0.14) * env)
	return wav
