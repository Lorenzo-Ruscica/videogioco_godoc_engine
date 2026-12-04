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
static var _turbine_hum_stream: AudioStreamWAV
static var _extraction_klaxon_stream: AudioStreamWAV
static var _extraction_victory_stream: AudioStreamWAV
static var _extraction_fail_stream: AudioStreamWAV
static var _mains_50hz_hum_stream: AudioStreamWAV
static var _substation_hum_stream: AudioStreamWAV
static var _ventilation_air_stream: AudioStreamWAV
static var _lever_clunk_on_stream: AudioStreamWAV
static var _lever_clunk_off_stream: AudioStreamWAV
static var _breaker_trip_stream: AudioStreamWAV
static var _substation_on_stream: AudioStreamWAV
static var _plug_in_stream: AudioStreamWAV
static var _plug_in_hot_stream: AudioStreamWAV
static var _plug_out_stream: AudioStreamWAV
static var _fuse_in_stream: AudioStreamWAV
static var _fuse_out_stream: AudioStreamWAV
static var _arc_sizzle_stream: AudioStreamWAV
static var _footstep_metal_walk: AudioStreamWAV
static var _footstep_metal_sprint: AudioStreamWAV
static var _footstep_wet: AudioStreamWAV
static var _electric_zap_stream: AudioStreamWAV
static var _ui_hover_stream: AudioStreamWAV
static var _ui_confirm_stream: AudioStreamWAV
static var _ui_back_stream: AudioStreamWAV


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


static func get_turbine_hum_loop() -> AudioStreamWAV:
	if _turbine_hum_stream != null:
		return _turbine_hum_stream
	var duration: float = 0.80
	var count: int = int(duration * float(SAMPLE_RATE))
	var data := PackedByteArray()
	data.resize(count * 2)
	for i: int in range(count):
		var t: float = float(i) / float(SAMPLE_RATE)
		var f55: float = sin(TAU * 55.0 * t) * 0.42
		var f110: float = sin(TAU * 110.0 * t) * 0.25
		var f165: float = sin(TAU * 165.0 * t + sin(TAU * 2.5 * t) * 0.4) * 0.14
		var sample: float = clampf(f55 + f110 + f165, -0.9, 0.9)
		data.encode_s16(i * 2, int(sample * 32767.0))

	_turbine_hum_stream = _build_wav(data, true, count)
	return _turbine_hum_stream


static func get_extraction_klaxon_pulse() -> AudioStreamWAV:
	if _extraction_klaxon_stream != null:
		return _extraction_klaxon_stream
	var duration: float = 0.42
	var count: int = int(duration * float(SAMPLE_RATE))
	var data := PackedByteArray()
	data.resize(count * 2)
	for i: int in range(count):
		var t: float = float(i) / float(SAMPLE_RATE)
		var frac: float = float(i) / float(maxi(count, 1))
		var env: float = sin(PI * clampf(frac, 0.0, 1.0))
		var freq: float = 440.0 if frac < 0.5 else 330.0
		var horn: float = sin(TAU * freq * t) * 0.48 + sin(TAU * freq * 1.5 * t) * 0.22
		var sample: float = clampf(horn * env, -0.92, 0.92)
		data.encode_s16(i * 2, int(sample * 32767.0))

	_extraction_klaxon_stream = _build_wav(data, false, 0)
	return _extraction_klaxon_stream


static func get_extraction_outcome_sound(victory: bool) -> AudioStreamWAV:
	if victory and _extraction_victory_stream != null:
		return _extraction_victory_stream
	if not victory and _extraction_fail_stream != null:
		return _extraction_fail_stream

	var duration: float = 0.55
	var count: int = int(duration * float(SAMPLE_RATE))
	var data := PackedByteArray()
	data.resize(count * 2)
	for i: int in range(count):
		var t: float = float(i) / float(SAMPLE_RATE)
		var frac: float = float(i) / float(maxi(count, 1))
		var env: float = (1.0 - frac * 0.5) * sin(PI * clampf(frac, 0.0, 1.0))
		var sample: float = 0.0
		if victory:
			var step_freq: float = 440.0 if frac < 0.33 else (554.0 if frac < 0.66 else 660.0)
			sample = (sin(TAU * step_freq * t) * 0.5 + sin(TAU * 110.0 * t) * 0.25) * env
		else:
			var down_freq: float = lerpf(240.0, 52.0, frac)
			sample = (sin(TAU * down_freq * t) * 0.65 + sin(TAU * down_freq * 0.5 * t) * 0.25) * env
		data.encode_s16(i * 2, int(clampf(sample, -0.94, 0.94) * 32767.0))

	var wav: AudioStreamWAV = _build_wav(data, false, 0)
	if victory:
		_extraction_victory_stream = wav
	else:
		_extraction_fail_stream = wav
	return wav


static func get_mains_50hz_hum_loop() -> AudioStreamWAV:
	if _mains_50hz_hum_stream != null:
		return _mains_50hz_hum_stream
	var duration: float = 1.00 # 50 full cycles of 50Hz for seamless looping
	var count: int = int(duration * float(SAMPLE_RATE))
	var data := PackedByteArray()
	data.resize(count * 2)
	for i: int in range(count):
		var t: float = float(i) / float(SAMPLE_RATE)
		var f50: float = sin(TAU * 50.0 * t) * 0.48
		var f100: float = sin(TAU * 100.0 * t) * 0.28
		var f150: float = sin(TAU * 150.0 * t) * 0.14
		var f250: float = sin(TAU * 250.0 * t + sin(TAU * 4.0 * t) * 0.2) * 0.06
		var sample: float = clampf(f50 + f100 + f150 + f250, -0.92, 0.92)
		data.encode_s16(i * 2, int(sample * 32767.0))
	_mains_50hz_hum_stream = _build_wav(data, true, count)
	return _mains_50hz_hum_stream


static func get_substation_hum_loop() -> AudioStreamWAV:
	if _substation_hum_stream != null:
		return _substation_hum_stream
	var duration: float = 0.80 # 40 cycles of 50Hz
	var count: int = int(duration * float(SAMPLE_RATE))
	var data := PackedByteArray()
	data.resize(count * 2)
	for i: int in range(count):
		var t: float = float(i) / float(SAMPLE_RATE)
		var hum: float = sin(TAU * 50.0 * t) * 0.34 + sin(TAU * 100.0 * t) * 0.30 + sin(TAU * 200.0 * t) * 0.12
		data.encode_s16(i * 2, int(clampf(hum, -0.9, 0.9) * 32767.0))
	_substation_hum_stream = _build_wav(data, true, count)
	return _substation_hum_stream


static func get_ventilation_air_loop() -> AudioStreamWAV:
	if _ventilation_air_stream != null:
		return _ventilation_air_stream
	var duration: float = 1.20
	var count: int = int(duration * float(SAMPLE_RATE))
	var data := PackedByteArray()
	data.resize(count * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 19791
	var lp1: float = 0.0
	var lp2: float = 0.0
	for i: int in range(count):
		var t: float = float(i) / float(SAMPLE_RATE)
		var white: float = rng.randf_range(-1.0, 1.0)
		lp1 = lerpf(lp1, white, 0.045)
		lp2 = lerpf(lp2, lp1, 0.055)
		var drone: float = sin(TAU * 42.0 * t) * 0.12 + sin(TAU * 84.0 * t) * 0.06
		var sample: float = clampf(lp2 * 1.45 + drone, -0.85, 0.85)
		data.encode_s16(i * 2, int(sample * 32767.0))
	_ventilation_air_stream = _build_wav(data, true, count)
	return _ventilation_air_stream


static func get_heavy_lever_clunk(engaged: bool) -> AudioStreamWAV:
	if engaged and _lever_clunk_on_stream != null:
		return _lever_clunk_on_stream
	if not engaged and _lever_clunk_off_stream != null:
		return _lever_clunk_off_stream

	var duration: float = 0.18
	var count: int = int(duration * float(SAMPLE_RATE))
	var data := PackedByteArray()
	data.resize(count * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4102 if engaged else 4103
	var f_thud: float = 115.0 if engaged else 82.0
	var f_ring: float = 780.0 if engaged else 520.0
	for i: int in range(count):
		var t: float = float(i) / float(SAMPLE_RATE)
		var frac: float = float(i) / float(maxi(count, 1))
		var thud_env: float = exp(-frac * 14.0)
		var latch_env: float = exp(-absf(frac - 0.18) * 32.0)
		var thud: float = sin(TAU * lerpf(f_thud * 1.4, f_thud * 0.55, frac) * t) * 0.65 * thud_env
		var metallic: float = (sin(TAU * f_ring * t) * 0.25 + rng.randf_range(-0.35, 0.35)) * latch_env
		var sample: float = clampf(thud + metallic, -0.95, 0.95)
		data.encode_s16(i * 2, int(sample * 32767.0))

	var wav: AudioStreamWAV = _build_wav(data, false, 0)
	if engaged:
		_lever_clunk_on_stream = wav
	else:
		_lever_clunk_off_stream = wav
	return wav


static func get_breaker_trip_blackout_sound() -> AudioStreamWAV:
	if _breaker_trip_stream != null:
		return _breaker_trip_stream
	var duration: float = 0.78
	var count: int = int(duration * float(SAMPLE_RATE))
	var data := PackedByteArray()
	data.resize(count * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 8821
	var phase: float = 0.0
	for i: int in range(count):
		var frac: float = float(i) / float(maxi(count, 1))
		var clunk_env: float = exp(-frac * 18.0)
		var whine_env: float = (1.0 - frac) * exp(-frac * 1.8)
		var inst_freq: float = lerpf(190.0, 24.0, pow(frac, 0.65))
		phase += TAU * inst_freq / float(SAMPLE_RATE)
		var clunk: float = (rng.randf_range(-0.6, 0.6) + sin(phase * 0.65) * 0.4) * clunk_env
		var spin_down: float = (sin(phase) * 0.45 + sin(phase * 2.0) * 0.22) * whine_env
		var sample: float = clampf(clunk + spin_down, -0.96, 0.96)
		data.encode_s16(i * 2, int(sample * 32767.0))
	_breaker_trip_stream = _build_wav(data, false, 0)
	return _breaker_trip_stream


static func get_substation_power_on_clunk() -> AudioStreamWAV:
	if _substation_on_stream != null:
		return _substation_on_stream
	var duration: float = 0.34
	var count: int = int(duration * float(SAMPLE_RATE))
	var data := PackedByteArray()
	data.resize(count * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 6021
	for i: int in range(count):
		var t: float = float(i) / float(SAMPLE_RATE)
		var frac: float = float(i) / float(maxi(count, 1))
		var relay_hit: float = exp(-frac * 16.0) * (sin(TAU * 95.0 * t) * 0.55 + rng.randf_range(-0.3, 0.3))
		var ballast_buzz: float = smoothstep_01(frac, 0.08, 0.25) * (1.0 - frac * 0.4) * sin(TAU * 100.0 * t) * 0.28
		var sample: float = clampf(relay_hit + ballast_buzz, -0.94, 0.94)
		data.encode_s16(i * 2, int(sample * 32767.0))
	_substation_on_stream = _build_wav(data, false, 0)
	return _substation_on_stream


static func get_plug_socket_thunk(attached: bool, energized: bool = false) -> AudioStreamWAV:
	if attached and energized and _plug_in_hot_stream != null:
		return _plug_in_hot_stream
	if attached and not energized and _plug_in_stream != null:
		return _plug_in_stream
	if not attached and _plug_out_stream != null:
		return _plug_out_stream

	var duration: float = 0.14
	var count: int = int(duration * float(SAMPLE_RATE))
	var data := PackedByteArray()
	data.resize(count * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3301 if attached else 3302
	for i: int in range(count):
		var t: float = float(i) / float(SAMPLE_RATE)
		var frac: float = float(i) / float(maxi(count, 1))
		var env: float = exp(-frac * 16.0)
		var base_f: float = 145.0 if attached else 110.0
		var body: float = sin(TAU * base_f * t) * 0.50 * env
		var zap: float = (rng.randf_range(-0.45, 0.45) * exp(-frac * 9.0)) if energized else 0.0
		data.encode_s16(i * 2, int(clampf(body + zap, -0.92, 0.92) * 32767.0))

	var wav: AudioStreamWAV = _build_wav(data, false, 0)
	if attached and energized:
		_plug_in_hot_stream = wav
	elif attached:
		_plug_in_stream = wav
	else:
		_plug_out_stream = wav
	return wav


static func get_fuse_snap(inserted: bool) -> AudioStreamWAV:
	if inserted and _fuse_in_stream != null:
		return _fuse_in_stream
	if not inserted and _fuse_out_stream != null:
		return _fuse_out_stream
	var duration: float = 0.10
	var count: int = int(duration * float(SAMPLE_RATE))
	var data := PackedByteArray()
	data.resize(count * 2)
	for i: int in range(count):
		var t: float = float(i) / float(SAMPLE_RATE)
		var frac: float = float(i) / float(maxi(count, 1))
		var env: float = exp(-frac * 20.0)
		var f: float = 1280.0 if inserted else 860.0
		var snap: float = (sin(TAU * f * t) * 0.45 + sin(TAU * 260.0 * t) * 0.35) * env
		data.encode_s16(i * 2, int(clampf(snap, -0.9, 0.9) * 32767.0))
	var wav: AudioStreamWAV = _build_wav(data, false, 0)
	if inserted:
		_fuse_in_stream = wav
	else:
		_fuse_out_stream = wav
	return wav


static func get_electric_arc_sizzle_loop() -> AudioStreamWAV:
	if _arc_sizzle_stream != null:
		return _arc_sizzle_stream
	var duration: float = 0.50
	var count: int = int(duration * float(SAMPLE_RATE))
	var data := PackedByteArray()
	data.resize(count * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7711
	var lp: float = 0.0
	for i: int in range(count):
		var t: float = float(i) / float(SAMPLE_RATE)
		var white: float = rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, white, 0.35)
		var buzz_100: float = sin(TAU * 100.0 * t) * 0.22
		var crack: float = rng.randf_range(-0.65, 0.65) if rng.randf() < 0.06 else 0.0
		var sample: float = clampf((white - lp) * 0.45 + buzz_100 + crack, -0.92, 0.92)
		data.encode_s16(i * 2, int(sample * 32767.0))
	_arc_sizzle_stream = _build_wav(data, true, count)
	return _arc_sizzle_stream


static func get_boot_footstep(is_sprint: bool, on_wet: bool) -> AudioStreamWAV:
	if on_wet and _footstep_wet != null:
		return _footstep_wet
	if not on_wet and is_sprint and _footstep_metal_sprint != null:
		return _footstep_metal_sprint
	if not on_wet and not is_sprint and _footstep_metal_walk != null:
		return _footstep_metal_walk

	var duration: float = 0.14
	var count: int = int(duration * float(SAMPLE_RATE))
	var data := PackedByteArray()
	data.resize(count * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 901 if on_wet else (902 if is_sprint else 903)
	var lp: float = 0.0
	for i: int in range(count):
		var t: float = float(i) / float(SAMPLE_RATE)
		var frac: float = float(i) / float(maxi(count, 1))
		var env: float = exp(-frac * (11.0 if on_wet else 17.0))
		var white: float = rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, white, 0.25 if on_wet else 0.15)
		var thud_f: float = 68.0 if not on_wet else 92.0
		var thud: float = sin(TAU * thud_f * t) * (0.55 if is_sprint else 0.38) * exp(-frac * 20.0)
		var tex: float = ((white - lp) * 0.52 if on_wet else lp * 0.36) * env
		var sample: float = clampf(thud + tex, -0.9, 0.9)
		data.encode_s16(i * 2, int(sample * 32767.0))

	var wav: AudioStreamWAV = _build_wav(data, false, 0)
	if on_wet:
		_footstep_wet = wav
	elif is_sprint:
		_footstep_metal_sprint = wav
	else:
		_footstep_metal_walk = wav
	return wav


static func get_electric_shock_zap() -> AudioStreamWAV:
	if _electric_zap_stream != null:
		return _electric_zap_stream
	var duration: float = 0.32
	var count: int = int(duration * float(SAMPLE_RATE))
	var data := PackedByteArray()
	data.resize(count * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5151
	for i: int in range(count):
		var t: float = float(i) / float(SAMPLE_RATE)
		var frac: float = float(i) / float(maxi(count, 1))
		var env: float = exp(-frac * 6.5)
		var buzz: float = sin(TAU * 120.0 * t) * 0.42 + sin(TAU * 480.0 * t) * 0.25
		var crack: float = rng.randf_range(-0.65, 0.65)
		data.encode_s16(i * 2, int(clampf((buzz + crack * 0.65) * env, -0.95, 0.95) * 32767.0))
	_electric_zap_stream = _build_wav(data, false, 0)
	return _electric_zap_stream


static func get_ui_hover_tick() -> AudioStreamWAV:
	if _ui_hover_stream != null:
		return _ui_hover_stream
	var duration: float = 0.032
	var count: int = int(duration * float(SAMPLE_RATE))
	var data := PackedByteArray()
	data.resize(count * 2)
	for i: int in range(count):
		var t: float = float(i) / float(SAMPLE_RATE)
		var frac: float = float(i) / float(maxi(count, 1))
		var env: float = exp(-frac * 15.0)
		var sample: float = (sin(TAU * 1350.0 * t) * 0.35 + sin(TAU * 680.0 * t) * 0.25) * env
		data.encode_s16(i * 2, int(clampf(sample, -0.85, 0.85) * 32767.0))
	_ui_hover_stream = _build_wav(data, false, 0)
	return _ui_hover_stream


static func get_ui_confirm_clack(back: bool = false) -> AudioStreamWAV:
	if not back and _ui_confirm_stream != null:
		return _ui_confirm_stream
	if back and _ui_back_stream != null:
		return _ui_back_stream
	var duration: float = 0.085
	var count: int = int(duration * float(SAMPLE_RATE))
	var data := PackedByteArray()
	data.resize(count * 2)
	var f0: float = 540.0 if not back else 380.0
	var f1: float = 820.0 if not back else 260.0
	for i: int in range(count):
		var t: float = float(i) / float(SAMPLE_RATE)
		var frac: float = float(i) / float(maxi(count, 1))
		var env: float = exp(-frac * 14.0)
		var freq: float = f0 if frac < 0.35 else f1
		var thud: float = sin(TAU * 120.0 * t) * 0.30 * exp(-frac * 22.0)
		var tone: float = sin(TAU * freq * t) * 0.42 * env
		data.encode_s16(i * 2, int(clampf(thud + tone, -0.9, 0.9) * 32767.0))
	var wav: AudioStreamWAV = _build_wav(data, false, 0)
	if back:
		_ui_back_stream = wav
	else:
		_ui_confirm_stream = wav
	return wav


static func smoothstep_01(x: float, edge0: float, edge1: float) -> float:
	var t: float = clampf((x - edge0) / maxf(edge1 - edge0, 0.0001), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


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
