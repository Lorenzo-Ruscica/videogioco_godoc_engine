class_name DiegeticAudioSynth
extends RefCounted

const SAMPLE_RATE: int = 22050

static var _dynamo_crank_stream: AudioStreamWAV
static var _radio_static_stream: AudioStreamWAV
static var _ptt_squelch_stream: AudioStreamWAV
static var _ptt_cutoff_stream: AudioStreamWAV
static var _switch_click_stream: AudioStreamWAV
static var _entity_drone_stream: AudioStreamWAV
static var _cable_gnaw_stream: AudioStreamWAV
static var _overload_whine_stream: AudioStreamWAV
static var _overload_blast_stream: AudioStreamWAV
static var _parasite_mimic_stream: AudioStreamWAV


static func get_dynamo_crank_loop() -> AudioStreamWAV:
	if _dynamo_crank_stream != null:
		return _dynamo_crank_stream
	var duration: float = 0.36
	var count: int = int(duration * float(SAMPLE_RATE))
	var data := PackedByteArray()
	data.resize(count * 2)
	var ratchet_period: int = int(0.06 * float(SAMPLE_RATE))
	for i: int in range(count):
		var t: float = float(i) / float(SAMPLE_RATE)
		var motor: float = sin(TAU * 135.0 * t) * 0.20 + sin(TAU * 270.0 * t) * 0.14
		var phase_in_tooth: int = i % maxi(ratchet_period, 1)
		var click_env: float = exp(-float(phase_in_tooth) / 110.0)
		var noise_val: float = sin(float(i) * 1.731 + cos(float(i) * 0.417)) * 0.42
		var sample: float = clampf(motor + noise_val * click_env, -0.9, 0.9)
		data.encode_s16(i * 2, int(sample * 32767.0))

	_dynamo_crank_stream = _build_wav(data, true, count)
	return _dynamo_crank_stream


static func get_radio_static_loop() -> AudioStreamWAV:
	if _radio_static_stream != null:
		return _radio_static_stream
	var duration: float = 0.60
	var count: int = int(duration * float(SAMPLE_RATE))
	var data := PackedByteArray()
	data.resize(count * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 40499
	var lp: float = 0.0
	for i: int in range(count):
		var t: float = float(i) / float(SAMPLE_RATE)
		var white: float = rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, white, 0.32)
		var band: float = (white - lp) * 0.48
		var hum_50: float = sin(TAU * 50.0 * t) * 0.12 + sin(TAU * 100.0 * t) * 0.08
		var crackle: float = rng.randf_range(-0.4, 0.4) if rng.randf() < 0.025 else 0.0
		var sample: float = clampf(band + hum_50 + crackle, -0.88, 0.88)
		data.encode_s16(i * 2, int(sample * 32767.0))

	_radio_static_stream = _build_wav(data, true, count)
	return _radio_static_stream


static func get_ptt_squelch(is_cutoff: bool = false) -> AudioStreamWAV:
	if is_cutoff and _ptt_cutoff_stream != null:
		return _ptt_cutoff_stream
	if not is_cutoff and _ptt_squelch_stream != null:
		return _ptt_squelch_stream

	var duration: float = 0.16 if is_cutoff else 0.08
	var count: int = int(duration * float(SAMPLE_RATE))
	var data := PackedByteArray()
	data.resize(count * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 8191 if is_cutoff else 2053
	for i: int in range(count):
		var t: float = float(i) / float(SAMPLE_RATE)
		var frac: float = float(i) / float(maxi(count, 1))
		var env: float = (1.0 - frac) * exp(-frac * 3.5)
		var tone_freq: float = 420.0 if is_cutoff else 1280.0
		var tone: float = sin(TAU * tone_freq * t) * 0.30
		var burst: float = rng.randf_range(-0.55, 0.55)
		var sample: float = clampf((tone + burst) * env, -0.9, 0.9)
		data.encode_s16(i * 2, int(sample * 32767.0))

	var wav: AudioStreamWAV = _build_wav(data, false, 0)
	if is_cutoff:
		_ptt_cutoff_stream = wav
	else:
		_ptt_squelch_stream = wav
	return wav


static func get_switch_click() -> AudioStreamWAV:
	if _switch_click_stream != null:
		return _switch_click_stream
	var duration: float = 0.04
	var count: int = int(duration * float(SAMPLE_RATE))
	var data := PackedByteArray()
	data.resize(count * 2)
	for i: int in range(count):
		var t: float = float(i) / float(SAMPLE_RATE)
		var frac: float = float(i) / float(maxi(count, 1))
		var env: float = exp(-frac * 9.0)
		var sample: float = clampf((sin(TAU * 920.0 * t) * 0.45 + sin(TAU * 1840.0 * t) * 0.25) * env, -0.85, 0.85)
		data.encode_s16(i * 2, int(sample * 32767.0))

	_switch_click_stream = _build_wav(data, false, 0)
	return _switch_click_stream


static func get_entity_static_drone() -> AudioStreamWAV:
	if _entity_drone_stream != null:
		return _entity_drone_stream
	var duration: float = 0.72
	var count: int = int(duration * float(SAMPLE_RATE))
	var data := PackedByteArray()
	data.resize(count * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 6613
	var lp: float = 0.0
	for i: int in range(count):
		var t: float = float(i) / float(SAMPLE_RATE)
		var white: float = rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, white, 0.14)
		var sub_hum: float = sin(TAU * 62.0 * t) * 0.34 + sin(TAU * 124.0 * t + sin(t * 9.0) * 1.2) * 0.22
		var hiss: float = (white - lp) * 0.26 * (0.65 + 0.35 * sin(TAU * 5.0 * t))
		var sample: float = clampf(sub_hum + hiss, -0.9, 0.9)
		data.encode_s16(i * 2, int(sample * 32767.0))

	_entity_drone_stream = _build_wav(data, true, count)
	return _entity_drone_stream


static func get_cable_gnaw_loop() -> AudioStreamWAV:
	if _cable_gnaw_stream != null:
		return _cable_gnaw_stream
	var duration: float = 0.44
	var count: int = int(duration * float(SAMPLE_RATE))
	var data := PackedByteArray()
	data.resize(count * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 9921
	var snap_period: int = int(0.09 * float(SAMPLE_RATE))
	for i: int in range(count):
		var t: float = float(i) / float(SAMPLE_RATE)
		var phase_i: int = i % maxi(snap_period, 1)
		var snap_env: float = exp(-float(phase_i) / 140.0)
		var arc: float = rng.randf_range(-0.7, 0.7) * snap_env
		var crunch: float = (sin(TAU * 210.0 * t) + sin(TAU * 335.0 * t)) * 0.22 * snap_env
		var sample: float = clampf(arc + crunch, -0.92, 0.92)
		data.encode_s16(i * 2, int(sample * 32767.0))

	_cable_gnaw_stream = _build_wav(data, true, count)
	return _cable_gnaw_stream


static func get_overload_whine_loop() -> AudioStreamWAV:
	if _overload_whine_stream != null:
		return _overload_whine_stream
	var duration: float = 0.40
	var count: int = int(duration * float(SAMPLE_RATE))
	var data := PackedByteArray()
	data.resize(count * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3137
	for i: int in range(count):
		var t: float = float(i) / float(SAMPLE_RATE)
		var freq: float = 340.0 + sin(TAU * 7.5 * t) * 90.0
		var buzz: float = sin(TAU * freq * t) * 0.35 + sin(TAU * freq * 2.0 * t) * 0.22
		var crackle: float = rng.randf_range(-0.4, 0.4) if rng.randf() < 0.08 else 0.0
		var sample: float = clampf(buzz + crackle, -0.92, 0.92)
		data.encode_s16(i * 2, int(sample * 32767.0))

	_overload_whine_stream = _build_wav(data, true, count)
	return _overload_whine_stream


static func get_overload_blast() -> AudioStreamWAV:
	if _overload_blast_stream != null:
		return _overload_blast_stream
	var duration: float = 0.48
	var count: int = int(duration * float(SAMPLE_RATE))
	var data := PackedByteArray()
	data.resize(count * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7741
	for i: int in range(count):
		var t: float = float(i) / float(SAMPLE_RATE)
		var frac: float = float(i) / float(maxi(count, 1))
		var env: float = exp(-frac * 6.5)
		var boom: float = sin(TAU * lerpf(180.0, 42.0, frac) * t) * 0.55
		var arc_burst: float = rng.randf_range(-0.85, 0.85)
		var sample: float = clampf((boom + arc_burst * 0.7) * env, -0.96, 0.96)
		data.encode_s16(i * 2, int(sample * 32767.0))

	_overload_blast_stream = _build_wav(data, false, 0)
	return _overload_blast_stream


static func get_parasite_mimic_clip() -> AudioStreamWAV:
	if _parasite_mimic_stream != null:
		return _parasite_mimic_stream
	var duration: float = 0.95
	var count: int = int(duration * float(SAMPLE_RATE))
	var data := PackedByteArray()
	data.resize(count * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5507
	for i: int in range(count):
		var t: float = float(i) / float(SAMPLE_RATE)
		var frac: float = float(i) / float(maxi(count, 1))
		var env: float = sin(PI * clampf(frac, 0.0, 1.0))
		# Garbled synthetic vocal-formant lure framed by faint radio crackle
		var syllable_gate: float = clampf(0.4 + 0.65 * sin(TAU * 4.2 * t), 0.0, 1.0)
		var pitch: float = 155.0 + 48.0 * sin(TAU * 2.1 * t)
		var f1: float = sin(TAU * (480.0 + 180.0 * sin(TAU * 3.1 * t)) * t)
		var f2: float = sin(TAU * (820.0 + 210.0 * cos(TAU * 2.7 * t)) * t)
		var voice_carrier: float = sin(TAU * pitch * t) * (0.45 * f1 + 0.30 * f2)
		var static_grit: float = rng.randf_range(-0.24, 0.24)
		var sample: float = clampf((voice_carrier * syllable_gate + static_grit) * env, -0.9, 0.9)
		data.encode_s16(i * 2, int(sample * 32767.0))

	_parasite_mimic_stream = _build_wav(data, false, 0)
	return _parasite_mimic_stream


static func _build_wav(data: PackedByteArray, looping: bool, loop_end_sample: int) -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.data = data
	if looping:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = loop_end_sample
	return wav
