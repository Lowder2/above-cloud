extends Node
## Procedurally synthesised audio so the project needs no external assets.
## Streams are generated once, lazily, and cached.

const RATE := 22050

var _cache: Dictionary = {}
var _ui_players: Array[AudioStreamPlayer] = []
var _rng := RandomNumberGenerator.new()
## Scratch PCM buffer. `AudioStreamWAV.data` is a copied property, so samples are
## written here and handed to the resource once the stream is finished.
var _buf := PackedByteArray()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func stream(sound: String) -> AudioStreamWAV:
	if not _cache.has(sound):
		var wav := _build(sound)
		wav.data = _buf
		_cache[sound] = wav
	return _cache[sound]


func play_ui(sound: String, pitch_variation: float = 0.0, volume_db: float = 0.0) -> void:
	var player := AudioStreamPlayer.new()
	player.stream = stream(sound)
	player.volume_db = volume_db
	player.pitch_scale = 1.0 + _rng.randf_range(-pitch_variation, pitch_variation)
	add_child(player)
	player.play()
	player.finished.connect(player.queue_free)
	_ui_players.append(player)


func _build(sound: String) -> AudioStreamWAV:
	_rng.seed = hash(sound)
	match sound:
		"engine":
			return _engine_loop(3.0)
		"turbine":
			return _turbine_loop(3.0)
		"afterburner":
			return _afterburner_loop(2.5)
		"wind":
			return _wind_loop(3.0)
		"drone":
			return _drone_loop(4.0)
		"gun":
			return _gun_shot()
		"missile":
			return _missile_launch()
		"explosion":
			return _explosion()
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
	return _tone(0.1, 440.0, 0.3, false)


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


func _apply_seamless_loop(samples: PackedFloat32Array, xfade_frames: int) -> PackedFloat32Array:
	var n := samples.size()
	var xf := mini(xfade_frames, n / 4)
	var out := PackedFloat32Array()
	out.resize(n - xf)
	for i in out.size():
		if i < xf:
			var w := float(i) / float(xf)
			# Equal-power crossfade so the loop seam is completely inaudible.
			out[i] = samples[i] * sin(w * PI * 0.5) + samples[n - xf + i] * cos(w * PI * 0.5)
		else:
			out[i] = samples[i]
	return out


func _engine_loop(seconds: float) -> AudioStreamWAV:
	# Realistic twin-turbofan exhaust roar: layered low rumble + broadband jet wash,
	# zero sawtooth buzz. Extra tail frames are crossfaded for a seamless loop.
	var xfade := int(RATE * 0.25)
	var total := int(RATE * seconds) + xfade
	var raw := PackedFloat32Array()
	raw.resize(total)

	# 3-pole pink-ish / brown noise filters for deep jet thrust body.
	var b0 := 0.0
	var b1 := 0.0
	var b2 := 0.0
	var hp_prev := 0.0
	var hp_in := 0.0
	var air_lp := 0.0
	var air_lp2 := 0.0

	for i in total:
		var t := float(i) / RATE
		var white := _rng.randf_range(-1.0, 1.0)

		# Deep low-end exhaust rumble (~40-180 Hz).
		b0 += (white - b0) * 0.025
		b1 += (b0 - b1) * 0.045
		b2 += (b1 - b2) * 0.085
		var rumble := b2 * 2.4

		# Mid-band rushing jet roar (soft bandpass ~220-1100 Hz).
		air_lp += (white - air_lp) * 0.22
		air_lp2 += (air_lp - air_lp2) * 0.18
		var hp := air_lp2 - hp_prev + 0.96 * hp_in
		hp_prev = air_lp2
		hp_in = hp
		var roar := hp * 0.95

		# Very subtle airframe breath modulation so the roar feels alive.
		var flutter := 0.92 + 0.08 * sin(TAU * 0.67 * t + sin(TAU * 0.21 * t))
		raw[i] = clampf((rumble + roar * 0.65) * flutter * 0.85, -1.0, 1.0)

	var looped := _apply_seamless_loop(raw, xfade)
	var wav := _wav(looped.size(), true)
	for i in looped.size():
		_put(wav, i, looped[i])
	return wav


func _turbine_loop(seconds: float) -> AudioStreamWAV:
	# Subtle high-frequency F404 compressor/fan whine layered over the roar.
	var xfade := int(RATE * 0.2)
	var total := int(RATE * seconds) + xfade
	var raw := PackedFloat32Array()
	raw.resize(total)

	# Keep frequencies exact multiples of 1/seconds for phase continuity.
	var base_freq := 1080.0
	var lp := 0.0
	var hp := 0.0
	var prev := 0.0

	for i in total:
		var t := float(i) / RATE
		var whine := sin(TAU * base_freq * t) * 0.16
		whine += sin(TAU * (base_freq * 1.498) * t) * 0.06
		whine += sin(TAU * (base_freq * 2.004) * t) * 0.045
		# Airy intake hiss around the turbine whine.
		var white := _rng.randf_range(-1.0, 1.0)
		lp += (white - lp) * 0.35
		hp = (lp - prev) * 0.92 + hp * 0.88
		prev = lp
		var mod := 0.94 + 0.06 * sin(TAU * 0.5 * t)
		raw[i] = clampf((whine + hp * 0.22) * mod, -1.0, 1.0)

	var looped := _apply_seamless_loop(raw, xfade)
	var wav := _wav(looped.size(), true)
	for i in looped.size():
		_put(wav, i, looped[i])
	return wav


func _afterburner_loop(seconds: float) -> AudioStreamWAV:
	# Heavy afterburner thunder & crackle that blends in at full thrust.
	var xfade := int(RATE * 0.2)
	var total := int(RATE * seconds) + xfade
	var raw := PackedFloat32Array()
	raw.resize(total)

	var low := 0.0
	var low2 := 0.0
	var crack := 0.0
	for i in total:
		var white := _rng.randf_range(-1.0, 1.0)
		low += (white - low) * 0.06
		low2 += (low - low2) * 0.12
		# Soft-clipped low-mid exhaust thunder.
		var thunder := tanh(low2 * 3.8) * 0.72
		# Subtle crackling high-end shock-diamond sizzle.
		var burst := white * white * signf(white)
		crack += (burst - crack) * 0.38
		var sample := thunder + crack * 0.38
		raw[i] = clampf(sample * 0.85, -1.0, 1.0)

	var looped := _apply_seamless_loop(raw, xfade)
	var wav := _wav(looped.size(), true)
	for i in looped.size():
		_put(wav, i, looped[i])
	return wav


func _wind_loop(seconds: float) -> AudioStreamWAV:
	var frames := int(RATE * seconds)
	var wav := _wav(frames, true)
	var a := 0.0
	var b := 0.0
	for i in frames:
		var t := float(i) / RATE
		var noise := _rng.randf_range(-1.0, 1.0)
		a += (noise - a) * 0.018
		b += (a - b) * 0.05
		_put(wav, i, b * (0.55 + 0.45 * sin(TAU * 0.17 * t)))
	return wav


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


func _gun_shot() -> AudioStreamWAV:
	var frames := int(RATE * 0.11)
	var wav := _wav(frames)
	var lp := 0.0
	for i in frames:
		var t := float(i) / RATE
		var env := exp(-t * 42.0)
		lp += (_rng.randf_range(-1.0, 1.0) - lp) * 0.55
		var thump := sin(TAU * 140.0 * t) * 0.5
		_put(wav, i, (lp * 0.85 + thump) * env)
	return wav


func _missile_launch() -> AudioStreamWAV:
	var frames := int(RATE * 1.1)
	var wav := _wav(frames)
	var lp := 0.0
	var phase := 0.0
	for i in frames:
		var t := float(i) / RATE
		var env := clampf(t * 24.0, 0.0, 1.0) * exp(-t * 2.4)
		var freq := 180.0 + t * 520.0
		phase += TAU * freq / RATE
		lp += (_rng.randf_range(-1.0, 1.0) - lp) * 0.25
		_put(wav, i, (sin(phase) * 0.35 + lp * 0.75) * env)
	return wav


func _explosion() -> AudioStreamWAV:
	var frames := int(RATE * 1.9)
	var wav := _wav(frames)
	var lp := 0.0
	var lp2 := 0.0
	for i in frames:
		var t := float(i) / RATE
		var env := exp(-t * 2.2) * clampf(t * 90.0, 0.0, 1.0)
		var noise := _rng.randf_range(-1.0, 1.0)
		lp += (noise - lp) * 0.12
		lp2 += (lp - lp2) * 0.05
		var boom := sin(TAU * (52.0 - t * 12.0) * t) * 0.65
		_put(wav, i, (lp2 * 1.1 + boom) * env)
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


func _ring() -> AudioStreamWAV:
	var frames := int(RATE * 0.45)
	var wav := _wav(frames)
	for i in frames:
		var t := float(i) / RATE
		var env := exp(-t * 7.0)
		_put(wav, i, (sin(TAU * 880.0 * t) * 0.2 + sin(TAU * 1320.0 * t) * 0.14) * env)
	return wav
